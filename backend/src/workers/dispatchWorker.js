const redis = require('../config/redis');
const RescueIncident = require('../models/RescueIncident');
const VolunteerResponse = require('../models/VolunteerResponse');
const User = require('../models/User');
const radarService = require('../services/radarService');
const trustService = require('../services/trustService');
const { createAlertEvent } = require('../services/alertEventService');
const { getIo } = require('../sockets/socketServer');
const { sanitizeUser } = require('../lib/utils');
const {
  acquireLockWithToken,
  releaseLockWithToken,
  acquireLock: acquireDistributedLock,
  releaseLock: releaseDistributedLock,
} = require('../lib/distributedLock');

let workerIntervalId = null;
let isProcessing = false;

// Cấu hình thời gian (Timeouts)
const RING_1_TIMEOUT_MS = 30 * 1000; // 30 giây: Hết hạn Vòng 1 (1.2km) -> Dãn sang Vòng 2 (4.5km)
const RING_2_TIMEOUT_MS = 60 * 1000; // 60 giây: Hết hạn Vòng 2 -> Kích hoạt 115 & báo động người nhà
const WATCHDOG_TIMEOUT_MS = 90 * 1000; // 90 giây: Hiệp sĩ nhận nhưng đứng im -> Phạt & Re-dispatch

// Ngưỡng thích ứng tăng tốc cho ca nguy kịch P1_CRITICAL (CPR/AED, đột quỵ, chấn thương nặng)
const P1_RING_1_TIMEOUT_MS = 15 * 1000; // 15 giây dãn vòng nếu ca khẩn cấp chưa có ai nhận
const P1_RING_2_TIMEOUT_MS = 35 * 1000; // 35 giây kết nối 115 nếu ca khẩn cấp không tìm thấy hiệp sĩ
const P1_WATCHDOG_TIMEOUT_MS = 45 * 1000; // 45 giây phát hiện đứng im cho ca khẩn cấp

// Nhóm 66: Vòng lặp leo thang 60s khi Người thân chưa xác nhận SOS (Bước 1 -> 2 -> 3)
const GUARDIAN_ESCALATION_INTERVAL_MS = Number(process.env.GUARDIAN_ESCALATION_INTERVAL_MS || 60 * 1000);
const MAX_GUARDIAN_ESCALATION_STEP = 3;

async function acquireLock(lockKey, ttlMs = 12000, redisClient = redis) {
  return acquireDistributedLock(lockKey, ttlMs, redisClient);
}

async function releaseLock(lockKey, redisClient = redis, token = null) {
  return releaseDistributedLock(lockKey, redisClient, token);
}

async function processDispatchLifecycle() {
  if (isProcessing) return;
  const lockKey = 'safesolo:lock:dispatch_lifecycle';
  const lock = await acquireLockWithToken(lockKey, 12000, redis);
  if (!lock.acquired) return;
  isProcessing = true;

  try {
    const now = new Date();
    let io = null;
    try {
      io = getIo();
    } catch (_e) {
      // Socket not yet ready
    }

    // =========================================================================
    // 1. GIAI ĐOẠN DÃN BÁN KÍNH: VÒNG 1 (1.5km) -> VÒNG 2 (5.0km)
    // Bao gồm cả ca ban đêm / P1 đang chờ Hiệp sĩ thứ 2 (backupVolunteerIds rỗng)
    // =========================================================================
    const ring1Candidates = await RescueIncident.find({
      status: 'DISPATCHING_R1',
      severityLevel: { $ne: 'P0_SILENT' },
      duressEscalated: { $ne: true },
      $and: [
        {
          $or: [
            { assignedVolunteerId: null },
            { buddyStatus: 'WAITING_BUDDY', backupVolunteerIds: { $size: 0 } },
          ],
        },
        {
          $or: [
            {
              severityLevel: 'P1_CRITICAL',
              createdAt: { $lte: new Date(now.getTime() - P1_RING_1_TIMEOUT_MS) },
            },
            {
              createdAt: { $lte: new Date(now.getTime() - RING_1_TIMEOUT_MS) },
            },
          ],
        },
      ],
    });

    for (const incident of ring1Candidates) {
      try {
        // Nhóm 61 (P0-A6): Atomic CAS — tránh ghi đè ngược ACCEPTED/RESOLVED nếu Hiệp sĩ vừa nhận ca hoặc nạn nhân vừa hủy SOS
        RescueIncident.appendHashedAudit(incident, {
          action: 'DISPATCH_RING_EXPANDED',
          details: 'Mở rộng bán kính điều phối từ Vòng 1 sang Vòng 2 (5.0km)',
          metadata: {
            previousRadiusKm: 1.5,
            newRadiusKm: 5.0,
            elapsedSeconds: Math.round(
              (now.getTime() - incident.createdAt.getTime()) / 1000,
            ),
          },
        });
        const auditEntry = Array.isArray(incident.auditTrail) && incident.auditTrail.length > 0
          ? incident.auditTrail[incident.auditTrail.length - 1]
          : null;
        const ring1CasFilter = {
          _id: incident._id,
          status: 'DISPATCHING_R1',
          severityLevel: { $ne: 'P0_SILENT' },
          duressEscalated: { $ne: true },
          $or: [
            { assignedVolunteerId: null },
            { buddyStatus: 'WAITING_BUDDY', backupVolunteerIds: { $size: 0 } },
          ],
        };
        const claimed = await RescueIncident.findOneAndUpdate(
          ring1CasFilter,
          {
            $set: {
              status: 'DISPATCHING_R2',
              dispatchRadiusKm: 5.0,
              ring2StartedAt: now,
            },
            ...(auditEntry ? { $push: { auditTrail: auditEntry } } : {}),
          },
          { new: true },
        );
        if (!claimed) {
          continue;
        }

        // Tìm thêm hiệp sĩ trong bán kính mở rộng 5.0km theo năng lực chuyên môn
        const existingResponses = await VolunteerResponse.find({
          incidentId: incident._id,
        }).lean();
        const existingVolunteerIds = existingResponses.map((r) => r.volunteerId);

        const nearbyVolunteers = await radarService.findNearbyVolunteers(
          incident.exactLat,
          incident.exactLng,
          incident.victimId,
          5.0,
          {
            requiredSkillTier: incident.requiredSkillTier,
            requiredSkills: incident.requiredSkills,
            excludeVolunteerIds: existingVolunteerIds,
          },
        );

        const newCandidates = nearbyVolunteers.slice(0, 5);
        await radarService.dispatchCandidates(incident, newCandidates, {
          responderRoleOffered: incident.assignedVolunteerId
            ? 'SUPPORT_AED_GUIDE'
            : 'PRIMARY_RESPONDER',
          isRingExpanded: true,
        });

        if (io) {
          const expandPayload = {
            incidentId: incident._id,
            newRadiusKm: 5.0,
            newCandidatesCount: newCandidates.length,
          };
          io.to(`incident:${incident._id}`).emit('INCIDENT_RING_EXPANDED', expandPayload);
          io.to(`user:${incident.victimId}`).emit('INCIDENT_RING_EXPANDED', expandPayload);
          io.to('admin_toc').emit('INCIDENT_RING_EXPANDED', expandPayload);
        }

        // Nhóm 40: Tự động đẩy cảnh báo Leo thang Vòng 2 / SLA lên Telegram Chỉ huy TOC (non-blocking)
        try {
          const telegramBotService = require('../services/telegramBotService');
          telegramBotService
            .sendSlaBreachTocAlert({
              incidentId: String(incident._id),
              category: 'RING2_ESCALATION',
              title: `Ca ${incident.incidentType || 'SOS'} chưa có Hiệp sĩ Vòng 1 — đã tự động mở rộng Vòng 2 (5km, ${newCandidates.length} ứng viên mới).`,
              elapsedLabel: `${Math.round((now.getTime() - incident.createdAt.getTime()) / 1000)}s`,
            })
            .catch(() => { });
        } catch (_) { }

        console.log(
          `[DispatchWorker] Incident ${incident._id} expanded to Ring 2 (5.0km), alerted ${newCandidates.length} new heroes`,
        );
      } catch (incErr) {
        console.error(
          `[DispatchWorker] Error expanding incident ${incident._id}:`,
          incErr.message,
        );
      }
    }

    // =========================================================================
    // 2. GIAI ĐOẠN KHẨN CẤP 115: VÒNG 2 HẾT HẠN KHÔNG CÓ HIỆP SĨ
    // So sánh dựa trên ring2StartedAt (fallback createdAt) -> KHÔNG kill nhầm ca tái điều phối sau 3s!
    // =========================================================================
    const ring2Candidates = await RescueIncident.find({
      status: 'DISPATCHING_R2',
      assignedVolunteerId: null,
      severityLevel: { $ne: 'P0_SILENT' },
    });

    const ring2Timeouts = ring2Candidates.filter((incident) => {
      const clockBase = incident.ring2StartedAt || incident.createdAt;
      const elapsedMs = now.getTime() - new Date(clockBase).getTime();
      const threshold =
        incident.severityLevel === 'P1_CRITICAL'
          ? P1_RING_2_TIMEOUT_MS
          : RING_2_TIMEOUT_MS;
      return elapsedMs >= threshold;
    });

    for (const incident of ring2Timeouts) {
      try {
        // Gợi ý bệnh viện đích thật từ hospitalDispatchService TRƯỚC khi CAS để không giữ race window
        let recommendedHospital = null;
        try {
          const hospitalDispatchService = require('../services/hospitalDispatchService');
          if (typeof hospitalDispatchService.recommendDestinationHospital === 'function') {
            const rec = await hospitalDispatchService.recommendDestinationHospital({
              lat: incident.exactLat,
              lng: incident.exactLng,
              incidentType: incident.incidentType,
              severityLevel: incident.severityLevel,
            });
            recommendedHospital = rec?.recommended || rec?.hospitals?.[0] || null;
          }
        } catch (_hospErr) {
          // optional hospital lookup
        }

        RescueIncident.appendHashedAudit(incident, {
          action: 'ESCALATED_115_NO_VOLUNTEERS',
          details: 'Không có Hiệp sĩ tiếp nhận sau Vòng 2 — tự động chuyển tổng đài 115 & báo TOC',
          metadata: {
            reason: 'Không có hiệp sĩ phản hồi trong thời gian vàng',
            recommendedHospital: recommendedHospital?.name || null,
            elapsedSeconds: Math.round(
              (now.getTime() - incident.createdAt.getTime()) / 1000,
            ),
          },
        });
        const auditEntry = Array.isArray(incident.auditTrail) && incident.auditTrail.length > 0
          ? incident.auditTrail[incident.auditTrail.length - 1]
          : null;

        // Nhóm 61 (P0-A6): Atomic CAS — chỉ chuyển ESCALATED_115 nếu vẫn đang DISPATCHING_R2 và chưa có Hiệp sĩ nhận
        const claimed = await RescueIncident.findOneAndUpdate(
          {
            _id: incident._id,
            status: 'DISPATCHING_R2',
            assignedVolunteerId: null,
            severityLevel: { $ne: 'P0_SILENT' },
          },
          {
            $set: { status: 'ESCALATED_115' },
            ...(auditEntry ? { $push: { auditTrail: auditEntry } } : {}),
          },
          { new: true },
        );
        if (!claimed) {
          continue;
        }

        await createAlertEvent({
          userId: incident.victimId,
          level: 'CRITICAL',
          status: 'ESCALATED_115',
          source: 'AUTO_DISPATCH',
          title: 'Đã tự động kết nối Cấp cứu 115',
          message:
            'Không tìm thấy hiệp sĩ rảnh trong khu vực. Hệ thống tự động chuyển hồ sơ tới trung tâm cấp cứu 115 và báo động người nhà!',
          metadata: {
            incidentId: incident._id,
            recommendedHospital: recommendedHospital?.name || null,
          },
        });

        if (io) {
          const escPayload = {
            incidentId: incident._id,
            status: 'ESCALATED_115',
            recommendedHospital,
            message:
              'Đã kết nối Cấp cứu 115 tự động. Trung tâm TOC và người nhà đang theo dõi trực tiếp!',
          };
          io.to(`incident:${incident._id}`).emit('INCIDENT_ESCALATED_115', escPayload);
          io.to(`user:${incident.victimId}`).emit('INCIDENT_ESCALATED_115', escPayload);
          io.to(incident.victimId).emit('INCIDENT_ESCALATED_115', escPayload);
          io.to('admin_toc').emit('INCIDENT_ESCALATED_115', escPayload);
        }
        try {
          const watchRoutes = require('../routes/watchRoutes');
          void watchRoutes.enqueueCommandForUser(
            String(incident.victimId),
            'RESCUE_HUD_SYNC',
            {
              incidentId: String(incident._id),
              status: 'ESCALATED_115',
              recommendedHospital: recommendedHospital?.name || null,
              message: 'Đã kết nối Cấp cứu 115 tự động — xe cấp cứu đang tiếp cận!',
            },
            { issuedBy: 'DispatchWorker', replaceKey: 'RESCUE_HUD' },
          );
        } catch (_) { }

        console.log(
          `[DispatchWorker] Incident ${incident._id} escalated to 115 emergency services`,
        );
      } catch (escErr) {
        console.error(
          `[DispatchWorker] Error escalating incident ${incident._id}:`,
          escErr.message,
        );
      }
    }

    // =========================================================================
    // 3. WATCHDOG PHÁT HIỆN HIỆP SĨ ĐỨNG IM (BẢO VỆ CẢ PRIMARY & BACKUP HERO)
    // Nhóm 31: Gửi Welfare Ping 30s ("Bạn có gặp tai nạn giao thông không?") trước khi thu hồi ca!
    // =========================================================================
    const inProgressIncidents = await RescueIncident.find({
      status: { $in: ['ACCEPTED', 'EN_ROUTE'] },
      assignedVolunteerId: { $ne: null },
    });

    for (const incident of inProgressIncidents) {
      try {
        const activeHeroIds = [
          incident.assignedVolunteerId,
          ...(incident.backupVolunteerIds || []),
        ].filter(Boolean);

        for (const volunteerId of activeHeroIds) {
          const response = await VolunteerResponse.findOne({
            incidentId: incident._id,
            volunteerId,
            status: { $in: ['ACCEPTED', 'EN_ROUTE'] },
          });

          if (!response) continue;

          const lastActivityTime =
            response.lastLocationUpdate?.updatedAt ||
            (String(volunteerId) === String(incident.assignedVolunteerId)
              ? incident.telemetry?.lastHeroMovementAt
              : null) ||
            response.acceptedAt ||
            response.updatedAt ||
            response.createdAt;

          const inactiveDurationMs =
            now.getTime() - new Date(lastActivityTime).getTime();

          const effectiveWatchdogTimeout =
            incident.severityLevel === 'P1_CRITICAL'
              ? P1_WATCHDOG_TIMEOUT_MS
              : WATCHDOG_TIMEOUT_MS;

          if (inactiveDurationMs >= effectiveWatchdogTimeout) {
            // Bước 1 nhân văn: Gửi Welfare Check Ping chờ 30s đề phòng Hiệp sĩ bị tai nạn xe máy!
            if (!response.enRouteWelfarePingAt) {
              response.enRouteWelfarePingAt = now;
              await response.save();
              if (io) {
                io.to(`user:${volunteerId}`).emit('HERO_WELFARE_CHECK_PING', {
                  incidentId: incident._id,
                  message: 'Hệ thống thấy bạn dừng di chuyển — bạn có ổn không? Xác nhận trong 30 giây hoặc bấm Hủy ca an toàn.',
                  graceSeconds: 30,
                });
              }
              try {
                const watchRoutes = require('../routes/watchRoutes');
                void watchRoutes.enqueueCommandForUser(
                  String(volunteerId),
                  'HERO_WELFARE_PING',
                  {
                    incidentId: String(incident._id),
                    graceSeconds: 30,
                    message: 'Bạn dừng di chuyển — bạn có ổn không?',
                  },
                  { issuedBy: 'DispatchWorker', replaceKey: 'HERO_WELFARE_PING', ttlMs: 45000 },
                );
              } catch (_) { }
              continue;
            }

            const sincePingMs = now.getTime() - new Date(response.enRouteWelfarePingAt).getTime();
            if (sincePingMs < 30 * 1000) {
              continue;
            }

            console.warn(
              `[DispatchWorker] Watchdog alert: Hero ${volunteerId} inactive for ${Math.round(inactiveDurationMs / 1000)}s on incident ${incident._id}`,
            );

            response.status = 'ABANDONED_TIMEOUT';
            response.rejectionReason =
              'Hệ thống tự động thu hồi ca do không di chuyển và không phản hồi Welfare Ping';
            response.lastLocationUpdate = { lat: null, lng: null, updatedAt: null, speedKmh: 0 };
            await response.save();

            // Gỡ khỏi phòng chat ngay để không còn xem tin nhắn nạn nhân
            try {
              const chatService = require('../services/chatService');
              if (typeof chatService.removeResponderFromIncidentRoom === 'function') {
                await chatService.removeResponderFromIncidentRoom(incident._id, volunteerId).catch(() => null);
              }
            } catch (_) { }

            // Trừ nhẹ -10 điểm (thay vì -20 ngay lập tức) + ghi nhận audit
            await trustService.calculateAndUpdateTrustScore(volunteerId, -10);

            const isPrimary = String(incident.assignedVolunteerId) === String(volunteerId);
            if (isPrimary) {
              const remainingBackups = (incident.backupVolunteerIds || []).filter((id) => String(id) !== String(volunteerId));
              if (remainingBackups.length > 0) {
                incident.assignedVolunteerId = remainingBackups[0];
                incident.backupVolunteerIds = remainingBackups.slice(1);
                await VolunteerResponse.updateOne(
                  { incidentId: incident._id, volunteerId: remainingBackups[0] },
                  { $set: { responderRole: 'PRIMARY_RESPONDER' } },
                );
              } else {
                incident.assignedVolunteerId = null;
                incident.status = 'DISPATCHING_R2';
                incident.dispatchRadiusKm = 5.0;
                incident.ring2StartedAt = now;
              }
            } else {
              incident.backupVolunteerIds = (incident.backupVolunteerIds || []).filter((id) => String(id) !== String(volunteerId));
            }

            RescueIncident.appendHashedAudit(incident, {
              action: 'HERO_ABANDONED_TIMEOUT',
              actorId: volunteerId,
              details: `Watchdog thu hồi ca sau Welfare Ping 30s không phản hồi (tổng đứng yên ${Math.round(inactiveDurationMs / 1000)}s) và tái điều phối`,
              metadata: {
                inactiveDurationSeconds: Math.round(inactiveDurationMs / 1000),
                penalizedScore: -10,
                wasPrimary: isPrimary,
              },
            });
            await incident.save();

            if (io) {
              io.to(`user:${volunteerId}`).emit('HERO_MISSION_CANCELLED_TIMEOUT', {
                incidentId: incident._id,
                reason:
                  'Nhiệm vụ đã được chuyển sang đồng đội khác do không phản hồi kiểm tra an toàn khi dừng di chuyển.',
              });

              const reassignPayload = {
                incidentId: incident._id,
                previousVolunteerId: volunteerId,
                status: incident.status,
                message:
                  'Hiệp sĩ gặp sự cố di chuyển. Hệ thống đang tự động điều phối hiệp sĩ khác...',
              };
              io.to(`incident:${incident._id}`).emit('HERO_REASSIGNED', reassignPayload);
              io.to(`user:${incident.victimId}`).emit('HERO_REASSIGNED', reassignPayload);
              io.to('admin_toc').emit('HERO_REASSIGNED', reassignPayload);
            }

            const existingResps = await VolunteerResponse.find({ incidentId: incident._id }).lean();
            const excludeIds = existingResps
              .filter((r) => ['REJECTED', 'ABORTED_SAFE', 'ABANDONED_TIMEOUT', 'ACCEPTED', 'EN_ROUTE', 'ON_SCENE'].includes(r.status))
              .map((r) => r.volunteerId);

            const newNearbyVolunteers = await radarService.findNearbyVolunteers(
              incident.exactLat,
              incident.exactLng,
              incident.victimId,
              5.0,
              {
                requiredSkillTier: incident.requiredSkillTier,
                requiredSkills: incident.requiredSkills,
                incidentType: incident.incidentType,
                excludeVolunteerIds: [...excludeIds, volunteerId],
              },
            );
            const candidateVolunteers = newNearbyVolunteers.slice(0, 3);
            await radarService.dispatchCandidates(incident, candidateVolunteers, {
              responderRoleOffered: incident.assignedVolunteerId ? 'SUPPORT_AED_GUIDE' : 'PRIMARY_RESPONDER',
              isReassigned: true,
            });
          }
        }
      } catch (watchErr) {
        console.error(
          `[DispatchWorker] Error in watchdog for incident ${incident._id}:`,
          watchErr.message,
        );
      }
    }

    // =========================================================================
    // 3B. NHÓM 31: WATCHDOG HEROSHIELD LIVE CHECK-IN TẠI HIỆN TRƯỜNG (ON_SCENE / HAZARD HOLD)
    // =========================================================================
    try {
      const overdueCutoff = new Date(now.getTime() - 60 * 1000); // 60s grace sau hạn 5 phút
      const overdueOnScene = await VolunteerResponse.find({
        status: { $in: ['ARRIVED', 'ON_SCENE'] },
        safetyCheckinDueAt: { $ne: null, $lte: overdueCutoff },
        safetyAlertOverdue: { $ne: true },
      }).limit(25);

      for (const resp of overdueOnScene) {
        const inc = await RescueIncident.findById(resp.incidentId).lean();
        if (!inc || !RescueIncident.ACTIVE_STATUSES.includes(inc.status)) continue;

        resp.safetyAlertOverdue = true;
        await resp.save();

        const hero = await User.findById(resp.volunteerId).select('fullName phoneNumber').lean().catch(() => null);
        if (io) {
          const overduePayload = {
            incidentId: resp.incidentId,
            volunteerId: resp.volunteerId,
            heroName: hero?.fullName || 'Hiệp sĩ SafeSolo',
            heroPhone: hero?.phoneNumber || null,
            safetyCheckinDueAt: resp.safetyCheckinDueAt,
            lat: resp.lastLocationUpdate?.lat ?? inc.exactLat,
            lng: resp.lastLocationUpdate?.lng ?? inc.exactLng,
            priority: 'P0_HEROSHIELD_OVERDUE',
            message: `⚠️ CẢNH BÁO HEROSHIELD: Hiệp sĩ ${hero?.fullName || resp.volunteerId} quá hạn check-in an toàn tại hiện trường!`,
          };
          io.to('admin_toc').emit('HEROSHIELD_CHECKIN_OVERDUE', overduePayload);
          io.to(`user:${resp.volunteerId}`).emit('HEROSHIELD_CHECKIN_OVERDUE', overduePayload);
        }
        try {
          const watchRoutes = require('../routes/watchRoutes');
          void watchRoutes.enqueueCommandForUser(
            String(resp.volunteerId),
            'HEROSHIELD_CHECKIN_OVERDUE',
            {
              incidentId: String(resp.incidentId),
              safetyCheckinDueAt: resp.safetyCheckinDueAt,
              message: 'Quá hạn check-in an toàn 5 phút! Chạm xác nhận an toàn ngay.',
            },
            { issuedBy: 'HeroShield Watchdog', replaceKey: 'HEROSHIELD_DUE', ttlMs: 5 * 60 * 1000 },
          );
        } catch (_) { }
      }
    } catch (shieldErr) {
      console.error('[DispatchWorker] HeroShield on-scene watchdog error:', shieldErr.message);
    }

    // =========================================================================
    // 3C. NHÓM 31: TỰ ĐỘNG TẮT TRỰC CHỐNG KIỆT SỨC (AUTO-OFFLINE > MAX SHIFT HOURS)
    // =========================================================================
    try {
      const onlineHeroes = await User.find({
        isHero: true,
        isOnlineForRescue: true,
        shiftStartedAt: { $ne: null },
      })
        .select('_id fullName shiftStartedAt maxShiftHours')
        .limit(50);

      for (const h of onlineHeroes) {
        const maxHrs = Math.max(1, Math.min(16, Number(h.maxShiftHours || 8)));
        const elapsedHrs = (now.getTime() - new Date(h.shiftStartedAt).getTime()) / (3600 * 1000);
        if (elapsedHrs >= maxHrs) {
          const activeResp = await VolunteerResponse.findOne({
            volunteerId: h._id,
            status: { $in: ['ACCEPTED', 'EN_ROUTE', 'ARRIVED', 'ON_SCENE'] },
          }).lean();
          if (activeResp) continue; // Không tắt giữa chừng khi đang cứu người!

          h.isOnlineForRescue = false;
          h.shiftStartedAt = null;
          await h.save();
          if (io) {
            io.to(`user:${h._id}`).emit('HERO_SHIFT_AUTO_OFFLINE', {
              heroId: h._id,
              message: `Bạn đã trực liên tục ${maxHrs} giờ. Hệ thống tạm chuyển sang Ngoại tuyến để bạn nghỉ ngơi giữ sức khỏe.`,
            });
            io.to('admin_toc').emit('hero:duty_updated', {
              heroId: String(h._id),
              fullName: h.fullName,
              isOnlineForRescue: false,
              reason: 'SHIFT_LIMIT_REACHED',
              updatedAt: now.toISOString(),
            });
          }
        }
      }
    } catch (shiftErr) {
      console.error('[DispatchWorker] Shift auto-offline error:', shiftErr.message);
    }

    // =========================================================================
    // 4. WATCHDOG GIÁM SÁT THỜI GIAN THẮT GARÔ C-A-T CHỐNG HOẠI TỬ CHI (PHTLS)
    // =========================================================================
    const activeTourniquetIncidents = await RescueIncident.find({
      status: { $in: ['ACCEPTED', 'EN_ROUTE', 'ON_SCENE'] },
      'clinicalAssessment.tourniquet.isApplied': true,
      'clinicalAssessment.tourniquet.appliedAt': { $ne: null },
    });

    for (const incident of activeTourniquetIncidents) {
      try {
        const tourniquet = incident.clinicalAssessment.tourniquet;
        const appliedTime = new Date(tourniquet.appliedAt).getTime();
        const elapsedMinutes = Math.floor((now.getTime() - appliedTime) / (60 * 1000));
        const maxSafeMinutes = Number(tourniquet.maxSafeMinutes || 120);

        if (elapsedMinutes >= 90 && elapsedMinutes < maxSafeMinutes) {
          const alreadyWarned90 = incident.auditTrail.some(
            (a) => a.action === 'TOURNIQUET_ISCHEMIA_WARNING_90M',
          );
          if (!alreadyWarned90) {
            incident.auditTrail.push({
              action: 'TOURNIQUET_ISCHEMIA_WARNING_90M',
              timestamp: new Date(),
              metadata: {
                elapsedMinutes,
                limbLocation: tourniquet.limbLocation,
                remainingSafeMinutes: Math.max(0, maxSafeMinutes - elapsedMinutes),
              },
            });
            await incident.save();

            if (io) {
              io.to(`incident:${incident._id}`).emit('TOURNIQUET_ALERT', {
                incidentId: incident._id,
                alertLevel: 'WARNING_90M',
                elapsedMinutes,
                limbLocation: tourniquet.limbLocation,
                message: `CẢNH BÁO Y KHOA PHTLS: Garô tại ${tourniquet.limbLocation || 'chi'} đã thắt ${elapsedMinutes} phút. Vui lòng kiểm tra mạch ngoại vi và khẩn trương liên hệ bác sĩ 115!`,
              });
            }
            if (incident.assignedVolunteerId) {
              try {
                const watchRoutes = require('../routes/watchRoutes');
                void watchRoutes.enqueueCommandForUser(
                  String(incident.assignedVolunteerId),
                  'TOURNIQUET_ALERT',
                  {
                    incidentId: String(incident._id),
                    alertLevel: 'WARNING_90M',
                    elapsedMinutes,
                    limbLocation: tourniquet.limbLocation || 'chi',
                  },
                  { issuedBy: 'PHTLS Watchdog', replaceKey: 'TOURNIQUET_ALERT' },
                );
              } catch (_) { }
            }
          }
        } else if (elapsedMinutes >= maxSafeMinutes) {
          const alreadyAlerted120 = incident.auditTrail.some(
            (a) => a.action === 'TOURNIQUET_CRITICAL_NECROSIS_ALERT_120M',
          );
          if (!alreadyAlerted120) {
            incident.auditTrail.push({
              action: 'TOURNIQUET_CRITICAL_NECROSIS_ALERT_120M',
              timestamp: new Date(),
              metadata: {
                elapsedMinutes,
                limbLocation: tourniquet.limbLocation,
                isPastMaxSafeTime: true,
              },
            });
            await incident.save();

            if (io) {
              io.to(`incident:${incident._id}`).emit('TOURNIQUET_ALERT', {
                incidentId: incident._id,
                alertLevel: 'CRITICAL_120M',
                elapsedMinutes,
                limbLocation: tourniquet.limbLocation,
                message: `BÁO ĐỘNG ĐỎ NGUY KỊCH: Garô đã vượt quá ${maxSafeMinutes} phút! Nguy cơ hoại tử chi không hồi phục! KHÔNG tự ý tháo mở nếu không có kíp cấp cứu 115 hồi sức!`,
              });
            }
            if (incident.assignedVolunteerId) {
              try {
                const watchRoutes = require('../routes/watchRoutes');
                void watchRoutes.enqueueCommandForUser(
                  String(incident.assignedVolunteerId),
                  'TOURNIQUET_ALERT',
                  {
                    incidentId: String(incident._id),
                    alertLevel: 'CRITICAL_120M',
                    elapsedMinutes,
                    limbLocation: tourniquet.limbLocation || 'chi',
                  },
                  { issuedBy: 'PHTLS Watchdog', replaceKey: 'TOURNIQUET_ALERT' },
                );
              } catch (_) { }
            }
          }
        }
      } catch (tourniquetErr) {
        console.error(
          `[DispatchWorker] Error in tourniquet watchdog for incident ${incident._id}:`,
          tourniquetErr.message,
        );
      }
    }

    // =========================================================================
    // 5. WATCHDOG XOAY VÒNG NGƯỜI THÂN KHI CHƯA AI XÁC NHẬN (60s GUARDIAN ACK)
    // =========================================================================
    await processGuardianEscalations(now, io);
  } catch (loopError) {
    console.error('[DispatchWorker] Global loop error:', loopError.message);
  } finally {
    isProcessing = false;
    await releaseLockWithToken(lockKey, lock.token, redis);
  }
}

function startDispatchWorker(_io) {
  if (workerIntervalId) {
    console.log('[DispatchWorker] Already running');
    return;
  }

  const intervalMs = Number(process.env.DISPATCH_WORKER_INTERVAL_MS || 3000);
  workerIntervalId = setInterval(processDispatchLifecycle, intervalMs);
  console.log(
    `[DispatchWorker] Autonomous dispatch worker started (interval=${intervalMs}ms)`,
  );
}

function stopDispatchWorker() {
  if (workerIntervalId) {
    clearInterval(workerIntervalId);
    workerIntervalId = null;
    console.log('[DispatchWorker] Stopped');
  }
}

async function escalateIncidentGuardianNow(incidentDoc, io, now = new Date()) {
  if (!incidentDoc) return false;
  const currentStep = Number(incidentDoc.guardianEscalationStep || 1);
  if (incidentDoc.guardianAckStatus !== 'PENDING' || currentStep >= MAX_GUARDIAN_ESCALATION_STEP) {
    return false;
  }

  const nextStep = currentStep + 1;
  const elapsedSeconds = Math.round(
    (now.getTime() - new Date(incidentDoc.lastGuardianEscalationAt || incidentDoc.createdAt || now).getTime()) / 1000,
  );

  // Nhóm 66: Atomic CAS chống race condition khi nhiều worker chạy hoặc Người thân vừa ACK đúng lúc
  const claimed = await RescueIncident.findOneAndUpdate(
    {
      _id: incidentDoc._id,
      guardianAckStatus: 'PENDING',
      guardianEscalationStep: currentStep,
    },
    {
      $set: {
        guardianEscalationStep: nextStep,
        lastGuardianEscalationAt: now,
      },
      $push: {
        auditTrail: {
          action: 'GUARDIAN_ACK_ESCALATED',
          actorId: 'SYSTEM_DISPATCH_WORKER',
          timestamp: now,
          metadata: {
            fromStep: currentStep,
            toStep: nextStep,
            elapsedSeconds,
          },
        },
      },
    },
    { new: true },
  );

  if (!claimed) {
    return false;
  }

  const victim = await User.findById(claimed.victimId).lean().catch(() => null);
  const covert =
    String(claimed.severityLevel || '').toUpperCase() === 'P0_SILENT' ||
    String(claimed.incidentType || '').toUpperCase().includes('DURESS');

  let guardians = [];
  try {
    const { resolveGuardiansForUser } = require('../services/guardianResolverService');
    guardians = (await resolveGuardiansForUser(claimed.victimId)) || [];
  } catch (_) {
    guardians = [];
  }

  const contacts = Array.isArray(victim?.emergencyContacts) ? victim.emergencyContacts : [];
  const backupContacts = contacts.length > 1 ? contacts.slice(1) : contacts;
  const { getPublicWebBaseUrl } = require('../services/guardianResolverService');
  const webBase = getPublicWebBaseUrl();
  const trackUrl = claimed.shareToken ? `${webBase}/track/${claimed.shareToken}` : '';
  const victimName = victim?.fullName || 'Người thân SafeSolo';

  // 1. FCM Push ưu tiên cao (CHỈ gửi tới Người bảo hộ, tôn trọng tường lửa Duress)
  try {
    const fcmService = require('../services/fcmService');
    await fcmService.sendGuardianSosPush(claimed.victimId, {
      incidentId: claimed._id,
      shareToken: claimed.shareToken,
      trackingUrl: trackUrl,
      victimName,
      victimPhone: victim?.phoneNumber || '',
      incidentType: claimed.incidentType || 'MANUAL_SOS_P1',
      severityLevel: claimed.severityLevel || (covert ? 'P0_SILENT' : 'P1_CRITICAL'),
      escalationStep: nextStep,
      isEscalation: true,
      covert,
      lat: claimed.exactLat,
      lng: claimed.exactLng,
      heartRate: victim?.lastVitals?.heartRate ?? null,
      spO2: victim?.lastVitals?.spO2 ?? null,
      battery: claimed.batteryLevel ?? victim?.batteryLevel ?? null,
      sbarOneLiner: `Bước ${nextStep}/${MAX_GUARDIAN_ESCALATION_STEP}: Chưa có người thân xác nhận SOS cho ${victimName}!`,
      triggeredAt: claimed.createdAt ? new Date(claimed.createdAt).toISOString() : now.toISOString(),
    });
  } catch (_) {}

  // 2. Failover đa kênh sang Telegram + Gmail (tuyệt đối truyền covert + victimEmail để bật Duress Firewall)
  try {
    const telegramBotService = require('../services/telegramBotService');
    if (typeof telegramBotService.sendEmergencySosAlert === 'function' && guardians.length > 0) {
      await telegramBotService.sendEmergencySosAlert({
        victim: victim || { _id: claimed.victimId, fullName: victimName },
        guardians,
        location: claimed.exactLat != null && claimed.exactLng != null
          ? { lat: claimed.exactLat, lng: claimed.exactLng }
          : null,
        trackingUrl: trackUrl,
        incidentId: claimed._id,
        shareToken: claimed.shareToken,
        incidentType: claimed.incidentType || 'MANUAL_SOS_P1',
        severityLevel: claimed.severityLevel || 'P1_CRITICAL',
        covert,
        customHeadline: `🚨 NHẮC LẶP BƯỚC ${nextStep}/${MAX_GUARDIAN_ESCALATION_STEP}: Chưa có người thân xác nhận SOS!`,
      }).catch(() => {});
    }
  } catch (_) {}

  try {
    const emailService = require('../services/emailService');
    const guardianEmails = guardians
      .map((g) => String(g?.email || '').trim())
      .filter(Boolean);
    if (guardianEmails.length > 0 && typeof emailService.sendEmergencySosEmail === 'function') {
      await emailService.sendEmergencySosEmail({
        to: guardianEmails,
        victimName,
        victimPhone: victim?.phoneNumber || '',
        victimEmail: victim?.email || '',
        location: claimed.exactLat != null && claimed.exactLng != null
          ? { lat: claimed.exactLat, lng: claimed.exactLng }
          : null,
        trackingUrl: trackUrl,
        incidentId: claimed._id,
        shareToken: claimed.shareToken,
        triggerSource: `GUARDIAN_ESCALATION_STEP_${nextStep}`,
        covert,
      }).catch(() => {});
    }
  } catch (_) {}

  // 3. SMS dự phòng xoay vòng tới danh bạ khẩn cấp
  if (backupContacts.length > 0 && victim) {
    const { sendEmergencySms } = require('../services/smsService');
    await sendEmergencySms({
      user: victim,
      contacts: backupContacts,
      location: { lat: claimed.exactLat, lng: claimed.exactLng },
      trackingUrl: trackUrl,
      customMessage: `[KHAN CAP BUOC ${nextStep}/${MAX_GUARDIAN_ESCALATION_STEP}] Chua co nguoi than xac nhan SOS cho ${victimName}. Bam ngay de xac nhan/theo doi: ${trackUrl}`,
    }).catch(() => {});
  }

  const event = await createAlertEvent({
    userId: claimed.victimId,
    level: 'CRITICAL',
    status: 'GUARDIAN_SOS_ESCALATION',
    source: 'DISPATCH_WORKER',
    title: `Bước ${nextStep}/${MAX_GUARDIAN_ESCALATION_STEP}: Chưa có Người thân xác nhận SOS`,
    message: `Hệ thống đã tự động phát lại cảnh báo đa kênh (FCM / Telegram / Gmail / SMS) tới ${guardians.length || backupContacts.length} liên hệ bảo hộ.`,
    metadata: {
      incidentId: claimed._id,
      shareToken: claimed.shareToken,
      escalationStep: nextStep,
      covert,
      skipGuardianFcmFanout: true,
    },
  }).catch(() => null);

  if (io) {
    const escPayload = {
      incidentId: claimed._id,
      shareToken: claimed.shareToken,
      victimId: claimed.victimId,
      victimName,
      guardianEscalationStep: nextStep,
      maxStep: MAX_GUARDIAN_ESCALATION_STEP,
      guardianAckStatus: 'PENDING',
      covert,
      trackingUrl: trackUrl,
      message: `Bước ${nextStep}/${MAX_GUARDIAN_ESCALATION_STEP}: Chưa có người thân xác nhận SOS cho ${victimName}!`,
      escalatedAt: now.toISOString(),
    };
    for (const g of guardians) {
      if (g?.userId && String(g.userId) !== String(claimed.victimId)) {
        io.to(`user:${g.userId}`).emit('GUARDIAN_SOS_ESCALATION', escPayload);
      }
    }
    io.to('admin_toc').emit('GUARDIAN_SOS_ESCALATION', escPayload);
    io.to('admin_toc').emit('sos:guardian_escalated', escPayload);
    io.to(`incident:${claimed._id}`).emit('GUARDIAN_SOS_ESCALATION', escPayload);
    io.to(`incident:${claimed._id}`).emit('sos:guardian_escalated', escPayload);
    // Tường lửa Duress: CHỈ báo về thiết bị nạn nhân khi KHÔNG phải covert/P0_SILENT
    if (!covert) {
      io.to(`user:${claimed.victimId}`).emit('GUARDIAN_SOS_ESCALATION', escPayload);
      io.to(`user:${claimed.victimId}`).emit('sos:guardian_escalated', escPayload);
    }
    if (event) {
      io.to('admin_toc').emit('ALERT_EVENT', event);
      if (!covert) {
        io.to(`user:${claimed.victimId}`).emit('ALERT_EVENT', event);
      }
    }
  }

  // 4. Đồng bộ trạng thái nhắc lặp người thân sang Galaxy Watch 5 (chỉ khi !covert)
  if (!covert && claimed.victimId) {
    try {
      const watchRoutes = require('../routes/watchRoutes');
      void watchRoutes.enqueueCommandForUser(
        String(claimed.victimId),
        'RESCUE_HUD_SYNC',
        {
          incidentId: String(claimed._id),
          status: claimed.status,
          guardianAckStatus: 'PENDING',
          guardianEscalationStep: nextStep,
          message: `Đang nhắc người thân lần ${nextStep}/${MAX_GUARDIAN_ESCALATION_STEP}`,
        },
        { issuedBy: 'DispatchWorker', replaceKey: 'RESCUE_HUD' },
      );
    } catch (_) {}
  }

  return true;
}

async function processGuardianEscalations(now = new Date(), io = null) {
  const candidates = await RescueIncident.find({
    status: { $in: ['ACTIVE', 'DISPATCHING_R1', 'DISPATCHING_R2', 'ACCEPTED', 'EN_ROUTE', 'ON_SCENE', 'ESCALATED_115'] },
    guardianAckStatus: 'PENDING',
    guardianEscalationStep: { $lt: MAX_GUARDIAN_ESCALATION_STEP },
  }).limit(30);

  let escalatedCount = 0;
  for (const incident of candidates) {
    try {
      const referenceTime = incident.lastGuardianEscalationAt || incident.createdAt;
      if (!referenceTime) continue;
      const elapsedMs = now.getTime() - new Date(referenceTime).getTime();
      if (elapsedMs < GUARDIAN_ESCALATION_INTERVAL_MS) continue;
      const didEscalate = await escalateIncidentGuardianNow(incident, io, now);
      if (didEscalate) escalatedCount += 1;
    } catch (escErr) {
      console.error(`[DispatchWorker] Guardian cascade error for ${incident._id}:`, escErr.message);
    }
  }

  // Nhóm 16A: Tự động nâng SOS P1 cho các phiên Hẹn giờ An toàn ngắn hạn (15-120p) bị quá hạn
  try {
    const safetyTimerService = require('../services/safetyTimerService');
    await safetyTimerService.processOverdueSafetyTimers();
  } catch (timerErr) {
    console.error('[DispatchWorker] SafetyTimer overdue sweep error:', timerErr.message);
  }

  return escalatedCount;
}

module.exports = {
  startDispatchWorker,
  stopDispatchWorker,
  processDispatchLifecycle,
  processGuardianEscalations,
  processGuardianAckEscalation: processGuardianEscalations,
  escalateIncidentGuardianNow,
  GUARDIAN_ESCALATION_INTERVAL_MS,
  MAX_GUARDIAN_ESCALATION_STEP,
  acquireLock,
  releaseLock,
};
