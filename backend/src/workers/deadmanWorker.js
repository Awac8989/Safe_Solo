const User = require('../models/User');
const SecuritySetting = require('../models/SecuritySetting');
const { triggerSosForUser } = require('../services/sosService');
const { createAlertEvent } = require('../services/alertEventService');
const { ensureAlertPolicy } = require('../services/alertPolicyService');
const { resolveGuardiansForUser } = require('../services/guardianResolverService');
const vaultService = require('../services/vaultService');
const { mapUserDoc, toIso } = require('../lib/mongoCore');
const {
  evaluateCheckinEscalation,
  deferOutOfQuietHours,
} = require('../services/checkinPolicyService');

function startDeadManWorker(io) {
  const workerInterval = Number(process.env.WORKER_INTERVAL_MS || 60000);

  setInterval(async () => {
    try {
      // 1. Kiểm tra và xử lý khẩn cấp các hành trình lộ trình quá hạn & lệch tuyến >30s không phản hồi
      try {
        const journeyService = require('../services/journeyService');
        await journeyService.checkAndEscalateOverdueJourneys(io);
        if (typeof journeyService.checkAndEscalateUnansweredAnomalies === 'function') {
          await journeyService.checkAndEscalateUnansweredAnomalies(io);
        }
      } catch (journeyErr) {
        console.warn('[DeadManWorker] Journey escalation check error:', journeyErr.message);
      }

      // 2. Chỉ quét các tài khoản ĐANG HOẠT ĐỘNG và CÓ BẬT giám sát Check-in
      const users = await User.find({
        role: { $in: ['user', 'hero'] },
        isActive: { $ne: false },
        checkinEnabled: { $ne: false },
      }).sort({ updatedAt: -1 });
      const now = new Date();

      for (const userDoc of users) {
        const user = mapUserDoc(userDoc);
        const evalRes = evaluateCheckinEscalation(user, now);
        const { stage, overdueMinutes, minutesUntilDeadline, preset } = evalRes;

        if (stage === 'DISABLED') continue;

        // Tạm nghỉ (Vacation / Sleep) -> giữ trạng thái PAUSED, không nhắc, không báo động
        if (stage === 'PAUSED') {
          if (userDoc.checkinStage !== 'PAUSED') {
            userDoc.checkinStage = 'PAUSED';
            await userDoc.save().catch(() => {});
          }
          continue;
        }

        // Giờ yên tĩnh (Quiet Hours) -> dời deadline sang sau giờ thức dậy (+30p), tuyệt đối không nổ SOS đêm
        if (stage === 'QUIET_DEFERRED') {
          if (userDoc.nextDeadline) {
            const deferred = deferOutOfQuietHours(
              new Date(userDoc.nextDeadline),
              user.quietHoursStart || preset.quietHoursStart,
              user.quietHoursEnd || preset.quietHoursEnd,
              30,
            );
            if (deferred.getTime() > new Date(userDoc.nextDeadline).getTime()) {
              userDoc.nextDeadline = deferred;
              await userDoc.save().catch(() => {});
            }
          }
          continue;
        }

        // Tài khoản bỏ app > 14 ngày -> chuyển DORMANT để không tạo rác cảnh báo trên TOC
        if (stage === 'DORMANT') {
          if (userDoc.checkinStage !== 'DORMANT') {
            userDoc.checkinStage = 'DORMANT';
            if (userDoc.currentStatus === 'WARNING' || userDoc.currentStatus === 'REMINDER') {
              userDoc.currentStatus = 'SAFE';
            }
            await userDoc.save().catch(() => {});
          }
          continue;
        }

        // Auto-wipe kiểm tra định kỳ theo SecuritySetting
        const security = await SecuritySetting.findOne({ userId: user._id });
        if (
          security?.autoWipeDays > 0 &&
          user.lastCheckinTime &&
          (!security.lastAutoWipeDueAt || new Date(security.lastAutoWipeDueAt) < new Date(user.lastCheckinTime)) &&
          now.getTime() >= new Date(user.lastCheckinTime).getTime() + security.autoWipeDays * 24 * 60 * 60 * 1000
        ) {
          security.lastAutoWipeDueAt = now;
          await security.save();
          const event = await createAlertEvent({
            userId: user._id,
            level: 'INFO',
            status: 'AUTO_WIPE_DUE',
            source: 'SYSTEM',
            title: 'Auto-wipe đến hạn',
            message: `Đã quá ${security.autoWipeDays} ngày không có check-in.`,
            metadata: { autoWipeDays: security.autoWipeDays, lastCheckinTime: user.lastCheckinTime },
          });
          io?.to(`user:${user._id}`).emit('ALERT_EVENT', event);
        }

        // TẦNG 1: REMINDER (Trước mốc 20-30p -> Chỉ nhắc người dùng, KHÔNG làm phiền người thân / TOC)
        if (
          stage === 'REMINDER' &&
          (!user.lastReminderAt ||
            !user.lastCheckinTime ||
            new Date(user.lastReminderAt) < new Date(user.lastCheckinTime))
        ) {
          userDoc.currentStatus = 'REMINDER';
          userDoc.checkinStage = 'REMINDER';
          userDoc.lastReminderAt = now;
          await userDoc.save();

          io?.to(`user:${user._id}`).emit('CHECKIN_REMINDER', {
            userId: user._id,
            fullName: user.fullName,
            nextDeadline: user.nextDeadline,
            minutesUntilDeadline,
            soundStyle: user.checkinSoundStyle || preset.defaultSoundStyle,
            voicePrompt: user.checkinVoicePrompt ?? preset.defaultVoicePrompt,
            message: 'Sắp đến mốc điểm danh an toàn',
          });
          try {
            const watchRoutes = require('../routes/watchRoutes');
            void watchRoutes.enqueueCommandForUser(
              String(user._id),
              'CHECKIN_REMINDER',
              {
                tier: 1,
                minutesUntilDeadline,
                nextDeadline: user.nextDeadline,
                message: `Còn ${minutesUntilDeadline} phút tới mốc điểm danh an toàn`,
              },
              { issuedBy: 'DeadManWorker', replaceKey: 'CHECKIN_ALARM', ttlMs: 30 * 60 * 1000 },
            );
          } catch (_) {}

          const event = await createAlertEvent({
            userId: user._id,
            level: 'LEVEL_1_REMINDER',
            status: 'REMINDER_SENT',
            source: 'SYSTEM',
            title: 'Nhắc nhở điểm danh',
            message: `Còn ${minutesUntilDeadline} phút tới mốc điểm danh an toàn.`,
            metadata: { nextDeadline: user.nextDeadline, personaType: user.personaType },
          });
          io?.to(`user:${user._id}`).emit('ALERT_EVENT', event);

          try {
            const telegramBotService = require('../services/telegramBotService');
            await telegramBotService.sendCheckinReminder(userDoc, minutesUntilDeadline);
          } catch (teleErr) {
            console.warn('[DeadManWorker] Telegram reminder error:', teleErr.message);
          }
          continue;
        }

        // TẦNG 2: WELFARE_CHECK (Quá hạn theo Persona -> Nhắc mạnh User + Gửi thẻ Hỏi thăm nhẹ tới Người bảo hộ, CHƯA nổ SOS 115)
        if (
          stage === 'WELFARE_CHECK' &&
          userDoc.checkinStage !== 'WELFARE_CHECK' &&
          userDoc.currentStatus !== 'SOS'
        ) {
          userDoc.currentStatus = 'WARNING';
          userDoc.checkinStage = 'WELFARE_CHECK';
          userDoc.lastWarningAt = now;
          userDoc.lastWelfareCheckAt = now;
          await userDoc.save();

          const welfarePayload = {
            targetUserId: String(user._id),
            fullName: user.fullName,
            phoneNumber: user.phoneNumber,
            personaType: user.personaType,
            overdueMinutes,
            lastCheckinTime: user.lastCheckinTime,
            lastActivityAt: user.lastActivityAt,
            batteryLevel: user.batteryLevel,
            location: user.lastKnownLocation,
            approxAddress: user.approxAddress,
            sentAt: toIso(now),
            message: `${user.fullName} đã quá hạn điểm danh ${overdueMinutes} phút. Vui lòng gọi hỏi thăm nhẹ xem có ổn không.`,
          };

          io?.to(`user:${user._id}`).emit('CHECKIN_WARNING', {
            userId: user._id,
            fullName: user.fullName,
            overdueMinutes,
            bypassSilent: user.checkinBypassSilentOnOverdue !== false,
            soundStyle: user.checkinSoundStyle || preset.defaultSoundStyle,
            voicePrompt: user.checkinVoicePrompt ?? preset.defaultVoicePrompt,
            message: 'Bạn đã quá hạn điểm danh, vui lòng xác nhận an toàn ngay.',
          });
          try {
            const watchRoutes = require('../routes/watchRoutes');
            void watchRoutes.enqueueCommandForUser(
              String(user._id),
              'CHECKIN_OVERDUE',
              {
                tier: 3,
                overdueMinutes,
                bypassSilent: user.checkinBypassSilentOnOverdue !== false,
                message: `Quá hạn điểm danh ${overdueMinutes} phút — xác nhận an toàn ngay!`,
              },
              { issuedBy: 'DeadManWorker', replaceKey: 'CHECKIN_ALARM', ttlMs: 30 * 60 * 1000 },
            );
          } catch (_) {}

          // Gửi thẻ Hỏi thăm nhẹ tới đúng danh sách Người bảo hộ thật (KHÔNG hú còi SOS!)
          try {
            const guardians = await resolveGuardiansForUser(user._id);
            for (const g of guardians || []) {
              if (g.userId && String(g.userId) !== String(user._id)) {
                io?.to(`user:${g.userId}`).emit('GUARDIAN_WELFARE_CHECK', welfarePayload);
              }
            }
          } catch (gErr) {
            console.warn('[DeadManWorker] Guardian welfare notify warning:', gErr.message);
          }

          const event = await createAlertEvent({
            userId: user._id,
            level: 'LEVEL_2_ALARM',
            status: 'WELFARE_CHECK_SENT',
            source: 'SYSTEM',
            title: 'Hỏi thăm người thân (Tầng 2)',
            message: `Quá hạn điểm danh ${overdueMinutes} phút (${preset.label}). Đã gửi yêu cầu hỏi thăm nhẹ tới Người bảo hộ.`,
            metadata: { overdueMinutes, personaType: user.personaType, stage: 'WELFARE_CHECK' },
          });
          io?.to(`user:${user._id}`).emit('ALERT_EVENT', event);

          try {
            const telegramBotService = require('../services/telegramBotService');
            await telegramBotService.sendCheckinWarning(userDoc, overdueMinutes);
          } catch (teleErr) {
            console.warn('[DeadManWorker] Telegram warning error:', teleErr.message);
          }
          continue;
        }

        // TẦNG 3: ESCALATED_SOS (Quá hạn sâu theo Persona -> Mở sự cố Mất liên lạc lên Web Admin TOC)
        if (
          (stage === 'ESCALATED_SOS' || stage === 'VAULT_72H') &&
          user.currentStatus !== 'SOS'
        ) {
          userDoc.checkinStage = 'ESCALATED_SOS';
          await userDoc.save().catch(() => {});
          await triggerSosForUser(io, user, {
            incidentType: 'DEADMAN_EXPIRED',
            triggerSource: 'DEADMAN_EXPIRED',
            source: 'DEADMAN_WORKER',
          });
        }

        // Level 4 escalation notice
        const policy = await ensureAlertPolicy(user._id);
        if (
          policy?.level4Enabled &&
          user.currentStatus === 'SOS' &&
          overdueMinutes >= preset.escalateSosAfterMinutes + 15 &&
          !userDoc.lastLevel4EscalationAt
        ) {
          userDoc.lastLevel4EscalationAt = now;
          await userDoc.save().catch(() => {});
          const event = await createAlertEvent({
            userId: user._id,
            level: 'LEVEL_4_RESCUE_CALL',
            status: 'RESCUE_CALL_QUEUED',
            source: 'SYSTEM',
            title: 'Quá hạn mất liên lạc nghiêm trọng',
            message: 'Đã quá ngưỡng mất liên lạc mà chưa có xác nhận an toàn, cần TOC / người thân liên hệ trực tiếp.',
            metadata: { overdueMinutes, policy },
          });
          io?.to(`user:${user._id}`).emit('ALERT_EVENT', event);
          io?.to('admin_toc').emit('ALERT_EVENT', event);
        }

        // TẦNG 4: Tự động mở Két sinh tử sau 72 giờ mất liên lạc
        if (stage === 'VAULT_72H' && !userDoc.vaultReleasedAt) {
          userDoc.vaultReleasedAt = now;
          await userDoc.save();

          const releaseResult = await vaultService.releaseVaultToGuardians(user._id);
          const vaultEvent = await createAlertEvent({
            userId: user._id,
            level: 'VAULT_72H_RELEASE',
            status: 'VAULT_UNLOCKED_SENT_TO_GUARDIANS',
            source: 'SYSTEM',
            title: 'Tự động mở Két sinh tử sau 72h mất liên lạc',
            message: `Người dùng mất liên lạc quá 72 giờ (${overdueMinutes} phút). Hệ thống đã mở Két sinh tử gửi Người bảo hộ.`,
            metadata: { overdueMinutes, releaseResult },
          });
          io?.to(`user:${user._id}`).emit('ALERT_EVENT', vaultEvent);
          io?.to('admin_toc').emit('ALERT_EVENT', vaultEvent);
        }
      }
    } catch (error) {
      // eslint-disable-next-line no-console
      console.error('DeadMan worker failed:', error.message);
    }
  }, workerInterval);

  // eslint-disable-next-line no-console
  console.log(`DeadMan worker (Nhóm 27 Smart 4-Tier Policy) started, interval=${workerInterval}ms`);
}

module.exports = { startDeadManWorker };
