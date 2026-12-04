const RescueIncident = require('../models/RescueIncident');
const VolunteerResponse = require('../models/VolunteerResponse');
const User = require('../models/User');
const radarService = require('../services/radarService');
const trustService = require('../services/trustService');
const { createAlertEvent } = require('../services/alertEventService');
const { getIo } = require('../sockets/socketServer');
const { sanitizeUser } = require('../lib/utils');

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

async function processDispatchLifecycle() {
  if (isProcessing) return;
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
        incident.status = 'DISPATCHING_R2';
        incident.dispatchRadiusKm = 5.0;
        incident.ring2StartedAt = now;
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
        await incident.save();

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
        incident.status = 'ESCALATED_115';

        // Gợi ý bệnh viện đích thật từ hospitalDispatchService khi tự động leo thang 115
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
        await incident.save();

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
    // 3. WATCHDOG PHÁT HIỆN HIỆP SĨ ĐỨNG IM / XE HỎNG / BỎ CUỘC (> 45s P1 / > 90s P2)
    // Bỏ qua các ca SCENE_HAZARD_HOLD (Hiệp sĩ đã báo hiện trường nguy hiểm 3S)
    // =========================================================================
    const inProgressIncidents = await RescueIncident.find({
      status: { $in: ['ACCEPTED', 'EN_ROUTE'] },
      assignedVolunteerId: { $ne: null },
    });

    for (const incident of inProgressIncidents) {
      try {
        const volunteerId = incident.assignedVolunteerId;
        const response = await VolunteerResponse.findOne({
          incidentId: incident._id,
          volunteerId,
        });

        if (!response) continue;

        const lastActivityTime =
          incident.telemetry?.lastHeroMovementAt ||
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
          console.warn(
            `[DispatchWorker] Watchdog alert: Hero ${volunteerId} inactive for ${Math.round(inactiveDurationMs / 1000)}s on incident ${incident._id}`,
          );

          response.status = 'ABANDONED_TIMEOUT';
          response.rejectionReason =
            'Hệ thống tự động thu hồi ca do không di chuyển trong thời gian vàng';
          await response.save();

          // Trừ 20 điểm uy tín (thang 0-100) vì bỏ ca khẩn cấp không báo Safe Abort
          await trustService.calculateAndUpdateTrustScore(volunteerId, -20);

          // Nếu có Hiệp sĩ 2 đang tham gia -> đôn Hiệp sĩ 2 lên Chính; ngược lại mở lại Vòng 2 với ring2StartedAt = now!
          const remainingBackups = (incident.backupVolunteerIds || []).filter((id) => id !== volunteerId);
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
            incident.ring2StartedAt = now; // FIX CHÍ MẠNG: Reset đồng hồ Vòng 2 để không bị kill 3s sau!
          }

          RescueIncident.appendHashedAudit(incident, {
            action: 'HERO_ABANDONED_TIMEOUT',
            actorId: volunteerId,
            details: `Watchdog thu hồi ca do Hiệp sĩ đứng yên ${Math.round(inactiveDurationMs / 1000)}s (-20 điểm) và tái điều phối`,
            metadata: {
              inactiveDurationSeconds: Math.round(inactiveDurationMs / 1000),
              penalizedScore: -20,
            },
          });
          await incident.save();

          if (io) {
            io.to(`user:${volunteerId}`).emit('HERO_MISSION_CANCELLED_TIMEOUT', {
              incidentId: incident._id,
              reason:
                'Bạn đã bị thu hồi nhiệm vụ do không di chuyển quá thời gian quy định (-20 điểm uy tín)',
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

          // Tự động quét và bắn nhiệm vụ Tầng 1 (Socket + FCM) cho các Hiệp sĩ khác ngay lập tức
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
              excludeVolunteerIds: [...excludeIds, volunteerId],
            },
          );
          const candidateVolunteers = newNearbyVolunteers.slice(0, 3);
          await radarService.dispatchCandidates(incident, candidateVolunteers, {
            responderRoleOffered: incident.assignedVolunteerId ? 'SUPPORT_AED_GUIDE' : 'PRIMARY_RESPONDER',
            isReassigned: true,
          });
        }
      } catch (watchErr) {
        console.error(
          `[DispatchWorker] Error in watchdog for incident ${incident._id}:`,
          watchErr.message,
        );
      }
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
  if (!incidentDoc || incidentDoc.guardianAckStatus !== 'PENDING' || (incidentDoc.guardianEscalationStep || 1) >= 2) {
    return false;
  }
  const victim = await User.findById(incidentDoc.victimId).lean();
  const contacts = Array.isArray(victim?.emergencyContacts) ? victim.emergencyContacts : [];
  const backupContacts = contacts.length > 1 ? contacts.slice(1) : contacts;

  incidentDoc.guardianEscalationStep = 2;
  incidentDoc.auditTrail.push({
    action: 'GUARDIAN_UNACK_ESCALATED',
    timestamp: now,
    metadata: {
      elapsedSeconds: Math.round((now.getTime() - new Date(incidentDoc.createdAt).getTime()) / 1000),
      escalatedContactsCount: backupContacts.length,
    },
  });
  await incidentDoc.save();

  if (backupContacts.length > 0 && victim) {
    const { sendEmergencySms } = require('../services/smsService');
    const webBase = (process.env.WEB_ADMIN_PUBLIC_URL || 'http://localhost:5173').replace(/\/+$/, '');
    const trackUrl = incidentDoc.shareToken ? `${webBase}/track/${incidentDoc.shareToken}` : '';
    await sendEmergencySms({
      user: victim,
      contacts: backupContacts,
      location: { lat: incidentDoc.exactLat, lng: incidentDoc.exactLng },
      trackingUrl: trackUrl,
      customMessage: `[KHAN CAP CAP 2] Chua thay nguoi than chinh xac nhan SOS cho ${victim.fullName}. Bam ngay de xac nhan/theo doi: ${trackUrl}`,
    }).catch(() => {});
  }

  const event = await createAlertEvent({
    userId: incidentDoc.victimId,
    level: 'CRITICAL',
    status: 'GUARDIAN_UNACK_ESCALATED',
    source: 'SYSTEM',
    title: '60s chưa có Người thân xác nhận SOS',
    message: `Hệ thống đã xoay vòng gọi/SMS tới ${backupContacts.length} liên hệ dự phòng và bật ưu tiên trên TOC.`,
    metadata: { incidentId: incidentDoc._id, shareToken: incidentDoc.shareToken },
  }).catch(() => null);

  if (io) {
    io.emit('sos:guardian_escalated', {
      incidentId: incidentDoc._id,
      shareToken: incidentDoc.shareToken,
      guardianEscalationStep: 2,
    });
    if (event) io.emit('ALERT_EVENT', event);
  }
  return true;
}

async function processGuardianEscalations(now = new Date(), io = null) {
  const cutoff = new Date(now.getTime() - 60 * 1000);
  const candidates = await RescueIncident.find({
    status: { $in: ['ACTIVE', 'DISPATCHING_R1', 'DISPATCHING_R2', 'ACCEPTED', 'EN_ROUTE'] },
    guardianAckStatus: 'PENDING',
    guardianEscalationStep: { $lt: 2 },
    createdAt: { $lte: cutoff },
  }).limit(20);

  for (const incident of candidates) {
    try {
      await escalateIncidentGuardianNow(incident, io, now);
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
}

module.exports = {
  startDispatchWorker,
  stopDispatchWorker,
  processDispatchLifecycle,
  processGuardianEscalations,
  escalateIncidentGuardianNow,
};
