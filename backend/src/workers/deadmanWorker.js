const redis = require('../config/redis');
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

/**
 * Nhóm 42: Quét & gửi nhắc uống thuốc hằng ngày qua Telegram Super-Bot 3.0 kèm nút 1-chạm "✅ Đã uống"
 */
async function checkAndSendDailyMedicationReminders(now = new Date()) {
  const vnNow = new Date(now.getTime() + 7 * 60 * 60 * 1000);
  const todayKey = vnNow.toISOString().slice(0, 10);
  const currentHHmm = `${String(vnNow.getUTCHours()).padStart(2, '0')}:${String(vnNow.getUTCMinutes()).padStart(2, '0')}`;

  const users = await User.find({
    isActive: { $ne: false },
    telegramChatId: { $regex: /^-?\d+$/ },
    'dailyMedications.0': { $exists: true },
  }).select('_id fullName telegramChatId telegramNotificationPrefs quietHoursStart quietHoursEnd dailyMedications lastTelegramMedReminderKeys');

  if (!users.length) return 0;
  const telegramBotService = require('../services/telegramBotService');
  let sentCount = 0;

  for (const u of users) {
    const sentKeys = new Set(Array.isArray(u.lastTelegramMedReminderKeys) ? u.lastTelegramMedReminderKeys : []);
    let dirty = false;

    for (const med of u.dailyMedications || []) {
      const takenDates = Array.isArray(med.takenDates) ? med.takenDates : [];
      if (takenDates.includes(todayKey)) continue;

      const scheduleTimes =
        Array.isArray(med.times) && med.times.length > 0
          ? med.times
          : med.timeHHmm
            ? [med.timeHHmm]
            : [];

      if (!scheduleTimes.includes(currentHHmm)) continue;

      const medId = String(med.id || med._id || med.name);
      const reminderKey = `${todayKey}|${medId}|${currentHHmm}`;
      if (sentKeys.has(reminderKey)) continue;

      const res = await telegramBotService.sendSmartNotification(u, 'medicationReminders', {
        title: `Đến giờ uống thuốc (${currentHHmm})`,
        body: `💊 Thuốc: ${med.name}${med.dosage ? ` (${med.dosage})` : ''}\n${med.notes ? `📝 Ghi chú: ${med.notes}` : 'Hãy uống đúng liều và bấm xác nhận bên dưới để đồng bộ lên App SafeSolo!'}`,
        inlineKeyboard: [
          [
            { text: '✅ Đã uống ngay', callback_data: `tg_med:take:${medId}` },
            { text: '⏰ Nhắc lại 15p', callback_data: `tg_med:snooze:${medId}` },
          ],
        ],
        dedupKey: `tg:med:${u._id}:${reminderKey}`,
        dedupWindowMs: 120000,
      });

      if (res?.ok) {
        sentKeys.add(reminderKey);
        sentCount += 1;
        dirty = true;
      }
    }

    if (dirty) {
      // Chỉ giữ các key của hôm nay để mảng không phình to theo thời gian
      u.lastTelegramMedReminderKeys = [...sentKeys].filter((k) => k.startsWith(`${todayKey}|`)).slice(-30);
      await u.save().catch(() => {});
    }
  }
  return sentCount;
}

async function acquireLock(lockKey, ttlMs = 55000, redisClient = redis) {
  if (!redisClient) return true;
  try {
    const result = await redisClient.set(lockKey, 'locked', 'NX', 'PX', ttlMs);
    return result === 'OK';
  } catch (_err) {
    return true;
  }
}

async function releaseLock(lockKey, redisClient = redis) {
  if (!redisClient) return;
  try {
    await redisClient.del(lockKey);
  } catch (_err) {
    // ignore release errors
  }
}

function startDeadManWorker(io) {
  const workerInterval = Number(process.env.WORKER_INTERVAL_MS || 60000);

  setInterval(async () => {
    const lockKey = 'safesolo:lock:deadman_sweep';
    const lockTtlMs = Math.max(workerInterval - 5000, 15000);
    const locked = await acquireLock(lockKey, lockTtlMs);
    if (!locked) return;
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

      // 1B. Nhóm 42: Nhắc uống thuốc hằng ngày qua Telegram Super-Bot 3.0
      try {
        await checkAndSendDailyMedicationReminders(new Date());
      } catch (medErr) {
        console.warn('[DeadManWorker] Medication Telegram reminder error:', medErr.message);
      }

      // 2. Chỉ quét các tài khoản ĐANG HOẠT ĐỘNG và CÓ BẬT giám sát Check-in
      const users = await User.find({
        role: { $in: ['user', 'hero'] },
        isActive: { $ne: false },
        checkinEnabled: { $ne: false },
      }).sort({ updatedAt: -1 });
      const now = new Date();
      const userIds = users.map((u) => u._id);
      const securityDocs = userIds.length
        ? await SecuritySetting.find({ userId: { $in: userIds } })
        : [];
      const securityByUserId = new Map(securityDocs.map((s) => [String(s.userId), s]));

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

        // Auto-wipe kiểm tra định kỳ theo SecuritySetting (batch-loaded)
        const security = securityByUserId.get(String(user._id)) || null;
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
            targetName: user.fullName,
            targetPhone: user.phoneNumber,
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
          // + Đồng bộ thẻ WELFARE_CHECK vào Nhóm Chat Gia đình để cả nhà nhìn thấy và phản hồi 1 chạm
          try {
            const guardians = await resolveGuardiansForUser(user._id);
            const registeredGuardianIds = [];
            for (const g of guardians || []) {
              if (g.userId && String(g.userId) !== String(user._id)) {
                registeredGuardianIds.push(String(g.userId));
                io?.to(`user:${g.userId}`).emit('GUARDIAN_WELFARE_CHECK', welfarePayload);
              }
            }
            if (registeredGuardianIds.length > 0) {
              const chatService = require('../services/chatService');
              const familyRoom = await chatService.syncFamilyRoomParticipants(String(user._id), io);
              if (familyRoom) {
                const welfareCard = await chatService.createMessage(
                  familyRoom._id,
                  null,
                  'SAFETY_CARD',
                  welfarePayload.message,
                  {
                    cardType: 'WELFARE_CHECK',
                    targetUserId: String(user._id),
                    targetName: user.fullName,
                    targetPhone: user.phoneNumber || '',
                    overdueMinutes,
                    batteryLevel: user.batteryLevel,
                    approxAddress: user.approxAddress || '',
                    location: user.lastKnownLocation || null,
                    sentAt: toIso(now),
                    responses: [],
                  },
                );
                await chatService.broadcastMessage(io, familyRoom._id, welfareCard);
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
    } finally {
      await releaseLock(lockKey);
    }
  }, workerInterval);

  // eslint-disable-next-line no-console
  console.log(`DeadMan worker (Nhóm 27 Smart 4-Tier Policy) started, interval=${workerInterval}ms`);
}

module.exports = {
  startDeadManWorker,
  checkAndSendDailyMedicationReminders,
  acquireLock,
  releaseLock,
};
