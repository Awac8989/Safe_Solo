const os = require('os');
const fs = require('fs');
const bcrypt = require('bcryptjs');
const mongoose = require('mongoose');
const User = require('../models/User');
const LiveJourney = require('../models/LiveJourney');
const SafetyTimerSession = require('../models/SafetyTimerSession');
const EmergencyLog = require('../models/EmergencyLog');
const RescueIncident = require('../models/RescueIncident');
const EmergencyEvidence = require('../models/EmergencyEvidence');
const MedicalProfile = require('../models/MedicalProfile');
const FriendConnection = require('../models/FriendConnection');
const SystemLog = require('../models/SystemLog');
const HazardReport = require('../models/HazardReport');
const KYCDocument = require('../models/KYCDocument');
const AlertEvent = require('../models/AlertEvent');
const AdminStaff = require('../models/AdminStaff');
const redisClient = require('../config/redis');
const { getIo } = require('../sockets/socketServer');
const { mapUserDoc, toIso } = require('../lib/mongoCore');
const { decryptMedicalPayload } = require('../lib/medicalProfileCodec');
const { triggerSosForUser } = require('./sosService');
const CheckInHistory = require('../models/CheckInHistory');
const {
  evaluateCheckinEscalation,
  applyActiveProofToUserDoc,
} = require('./checkinPolicyService');
const adminPortalService = require('./adminPortalService');

function httpError(status, message) {
  const err = new Error(message);
  err.status = status;
  err.statusCode = status;
  return err;
}

const ROLE_DEFAULT_TITLE = {
  superadmin: 'Quản Trị Hệ Thống (Super Admin)',
  dispatcher: 'Điều Phối Viên 115 / TOC',
  moderator: 'Kiểm Duyệt Viên KYC & Pháp Lý',
};

class AdminRealOpsService {
  /**
   * 1. Giám sát chủ động: Hành trình đêm (LiveJourney) + Hẹn giờ an toàn (SafetyTimerSession) + Sắp/đã quá hạn Check-in
   */
  async getProactiveMonitor() {
    if (mongoose.connection.readyState !== 1) {
      return {
        summary: {
          activeJourneys: 0,
          overdueJourneys: 0,
          activeTimers: 0,
          overdueTimers: 0,
          checkinsAtRisk: 0,
        },
        journeys: [],
        safetyTimers: [],
        checkinsAtRisk: [],
      };
    }

    const now = new Date();
    const soonDeadline = new Date(now.getTime() + 60 * 60 * 1000); // sắp hết hạn trong 60 phút

    const [rawJourneys, rawTimers, rawUsers] = await Promise.all([
      LiveJourney.find({ status: { $in: ['IN_TRANSIT', 'OVERDUE_ALARM', 'ARRIVED_SAFE'] } })
        .sort({ status: -1, updatedAt: -1 })
        .limit(40)
        .lean(),
      SafetyTimerSession.find({
        status: { $in: ['ACTIVE', 'DURESS_TRIGGERED', 'OVERDUE_SOS', 'SAFE_CLOSED'] },
      })
        .sort({ updatedAt: -1 })
        .limit(40)
        .lean(),
      User.find({ isActive: { $ne: false } }).sort({ nextDeadline: 1 }).limit(300),
    ]);

    const mappedUsers = rawUsers.map(mapUserDoc);
    const userById = new Map(mappedUsers.map((u) => [String(u._id), u]));

    const missingUserIds = [
      ...rawJourneys.map((j) => String(j.userId)),
      ...rawTimers.map((t) => String(t.userId)),
    ].filter((uid) => uid && !userById.has(uid));

    if (missingUserIds.length > 0) {
      const extraUsers = await User.find({ _id: { $in: [...new Set(missingUserIds)] } });
      for (const eu of extraUsers.map(mapUserDoc)) {
        userById.set(String(eu._id), eu);
      }
    }

    const journeys = rawJourneys
      .map((j) => {
        const u = userById.get(String(j.userId));
        const expectedMs = j.expectedArrivalAt ? new Date(j.expectedArrivalAt).getTime() : 0;
        const minutesRemaining = expectedMs ? Math.round((expectedMs - now.getTime()) / 60000) : null;
        return {
          id: String(j._id),
          userId: String(j.userId),
          userName: u?.fullName || 'Người dùng SafeSolo',
          userPhone: u?.phoneNumber || '',
          destinationLabel: j.destinationLabel || 'Điểm đến an toàn',
          travelMode: j.travelMode || 'WALKING',
          rideInfo: {
            licensePlate: j.rideInfo?.licensePlate || '',
            transportProvider: j.rideInfo?.transportProvider || '',
            driverOrCompanionName: j.rideInfo?.driverOrCompanionName || '',
            vehicleColor: j.rideInfo?.vehicleColor || '',
            note: j.rideInfo?.note || '',
          },
          status: j.status,
          startedAt: toIso(j.startedAt),
          expectedArrivalAt: toIso(j.expectedArrivalAt),
          lastPingAt: toIso(j.lastPingAt),
          minutesRemaining,
          batteryLevel: j.batteryLevel ?? null,
          currentLocation:
            j.currentLat != null && j.currentLng != null
              ? { lat: Number(j.currentLat), lng: Number(j.currentLng) }
              : null,
          shareToken: j.shareToken || null,
          deviationAlertTriggered: Boolean(j.deviationAlertTriggered),
          anomalyReason: j.anomalyReason || '',
          escalatedIncidentId: j.escalatedIncidentId || null,
        };
      })
      .sort((a, b) => {
        const rank = (s) => (s === 'OVERDUE_ALARM' ? 0 : s === 'IN_TRANSIT' ? 1 : 2);
        return rank(a.status) - rank(b.status);
      });

    const safetyTimers = rawTimers
      .map((t) => {
        const u = userById.get(String(t.userId));
        const expMs = t.expiresAt ? new Date(t.expiresAt).getTime() : 0;
        const minutesRemaining = expMs ? Math.round((expMs - now.getTime()) / 60000) : null;
        return {
          id: String(t._id),
          userId: String(t.userId),
          userName: u?.fullName || 'Người dùng SafeSolo',
          userPhone: u?.phoneNumber || '',
          contextType: t.contextType || 'OTHER',
          contextNote: t.contextNote || '',
          addressLabel: t.addressLabel || '',
          location: t.lat != null && t.lng != null ? { lat: Number(t.lat), lng: Number(t.lng) } : null,
          durationMinutes: Number(t.durationMinutes || 30),
          startedAt: toIso(t.startedAt),
          expiresAt: toIso(t.expiresAt),
          closedAt: toIso(t.closedAt),
          minutesRemaining,
          status: t.status,
          escalatedIncidentId: t.escalatedIncidentId || null,
          escalatedShareToken: t.escalatedShareToken || null,
        };
      })
      .sort((a, b) => {
        const rank = (s) =>
          s === 'DURESS_TRIGGERED' || s === 'OVERDUE_SOS' ? 0 : s === 'ACTIVE' ? 1 : 2;
        return rank(a.status) - rank(b.status);
      });

    const checkinsAtRisk = mappedUsers
      .map((u) => {
        const evalRes = evaluateCheckinEscalation(u, now);
        return { u, evalRes };
      })
      .filter(({ u, evalRes }) => {
        // Loại bỏ tuyệt đối tài khoản tắt Check-in, đang Tạm nghỉ (PAUSED), Giờ yên tĩnh (QUIET_DEFERRED), hoặc DORMANT (>14 ngày)
        if (['DISABLED', 'PAUSED', 'QUIET_DEFERRED', 'DORMANT'].includes(evalRes.stage)) {
          return false;
        }
        if (['WELFARE_CHECK', 'ESCALATED_SOS', 'VAULT_72H', 'REMINDER'].includes(evalRes.stage)) {
          return true;
        }
        if (u.currentStatus === 'SOS' || u.currentStatus === 'WARNING') return true;
        if (u.nextDeadline) {
          return new Date(u.nextDeadline).getTime() <= soonDeadline.getTime();
        }
        return false;
      })
      .map(({ u, evalRes }) => {
        const dlMs = u.nextDeadline ? new Date(u.nextDeadline).getTime() : 0;
        const minutesToDeadline = dlMs ? Math.round((dlMs - now.getTime()) / 60000) : null;
        return {
          userId: String(u._id),
          fullName: u.fullName,
          phone: u.phoneNumber,
          personaType: u.personaType || 'SINGLE_YOUTH',
          personaLabel: evalRes.preset.label,
          checkinMode: u.checkinMode || 'SCHEDULED',
          checkinScheduleTimes: u.checkinScheduleTimes || evalRes.preset.scheduleTimes,
          checkinStage: evalRes.stage,
          overdueMinutes: evalRes.overdueMinutes,
          welfareThresholdMinutes: evalRes.preset.welfareCheckAfterMinutes,
          sosThresholdMinutes: evalRes.preset.escalateSosAfterMinutes,
          currentStatus: u.currentStatus,
          lastCheckInAt: u.lastCheckinTime,
          lastActivityAt: u.lastActivityAt,
          nextCheckinDeadline: u.nextDeadline,
          minutesToDeadline,
          timerIntervalMinutes: u.timerIntervalMinutes,
          emergencyContactsCount: (u.emergencyContacts || []).length,
        };
      })
      .sort((a, b) => {
        const rank = (s) =>
          s === 'ESCALATED_SOS' || s === 'VAULT_72H' ? 0 : s === 'WELFARE_CHECK' ? 1 : 2;
        const diff = rank(a.checkinStage) - rank(b.checkinStage);
        if (diff !== 0) return diff;
        return (a.minutesToDeadline ?? 9999) - (b.minutesToDeadline ?? 9999);
      })
      .slice(0, 40);

    return {
      summary: {
        activeJourneys: journeys.filter((j) => j.status === 'IN_TRANSIT').length,
        overdueJourneys: journeys.filter((j) => j.status === 'OVERDUE_ALARM' || j.deviationAlertTriggered).length,
        activeTimers: safetyTimers.filter((t) => t.status === 'ACTIVE').length,
        overdueTimers: safetyTimers.filter((t) => t.status === 'OVERDUE_SOS' || t.status === 'DURESS_TRIGGERED').length,
        checkinsAtRisk: checkinsAtRisk.length,
        welfareCheckCount: checkinsAtRisk.filter((c) => c.checkinStage === 'WELFARE_CHECK').length,
        escalatedCheckinCount: checkinsAtRisk.filter((c) => c.checkinStage === 'ESCALATED_SOS' || c.checkinStage === 'VAULT_72H').length,
      },
      journeys,
      safetyTimers,
      checkinsAtRisk,
    };
  }

  /**
   * Nhắc kiểm tra an toàn cho một chuyến đi đêm đang hoạt động
   */
  async pingJourneyCheck(journeyId, actor = {}) {
    const journey = await LiveJourney.findById(journeyId).lean();
    if (!journey) {
      throw httpError(404, 'Không tìm thấy chuyến đi');
    }

    const userDoc = await User.findById(journey.userId);
    const user = userDoc ? mapUserDoc(userDoc) : null;

    try {
      const io = getIo();
      io.to(`user:${journey.userId}`).emit('JOURNEY_SAFETY_PING', {
        journeyId: String(journey._id),
        destinationLabel: journey.destinationLabel,
        message: 'Trung tâm Điều phối SafeSolo kiểm tra tình trạng chuyến đi của bạn. Vui lòng xác nhận bạn đang an toàn.',
        fromOperator: actor.name || 'Điều phối viên TOC',
        sentAt: new Date().toISOString(),
      });
    } catch (_) {}

    await SystemLog.create({
      actionType: 'ADMIN_JOURNEY_SAFETY_PING',
      userId: String(journey.userId),
      description: `${actor.name || 'Điều phối viên TOC'} đã gửi nhắc xác nhận an toàn cho chuyến đi tới ${journey.destinationLabel}`,
      metadata: {
        journeyId: String(journey._id),
        actorId: actor.id || null,
        actorName: actor.name || 'TOC',
        licensePlate: journey.rideInfo?.licensePlate || '',
      },
    }).catch(() => {});

    return {
      journeyId: String(journey._id),
      userId: String(journey.userId),
      userName: user?.fullName || 'Người dùng SafeSolo',
      message: `Đã gửi yêu cầu xác nhận an toàn tới ${user?.fullName || journey.userId}.`,
      sentAt: new Date().toISOString(),
    };
  }

  /**
   * 2. Kho lưu trữ toàn vòng đời sự cố SOS (Mở + Đã xử lý + Hủy báo nhầm)
   */
  async listIncidentHistory({ status = 'ALL', type = 'ALL', q = '', limit = 80 } = {}) {
    if (mongoose.connection.readyState !== 1) {
      return { summary: { total: 0, open: 0, resolved: 0, cancelled: 0 }, items: [] };
    }

    const safeLimit = Math.min(Math.max(Number(limit) || 80, 10), 200);
    const [rawLogs, rawRescues, rawUsers, evidenceAgg, notesAgg] = await Promise.all([
      EmergencyLog.find().sort({ createdAt: -1 }).limit(safeLimit).lean(),
      RescueIncident.find().sort({ createdAt: -1 }).limit(safeLimit).lean(),
      User.find().limit(500),
      EmergencyEvidence.aggregate([{ $group: { _id: '$incidentId', count: { $sum: 1 } } }]).catch(() => []),
      SystemLog.aggregate([
        { $match: { actionType: 'INCIDENT_OPERATOR_NOTE', incidentId: { $ne: null } } },
        { $group: { _id: '$incidentId', count: { $sum: 1 } } },
      ]).catch(() => []),
    ]);

    const userMap = new Map(rawUsers.map(mapUserDoc).map((u) => [String(u._id), u]));
    const evCountMap = new Map(evidenceAgg.map((e) => [String(e._id), Number(e.count || 0)]));
    const noteCountMap = new Map(notesAgg.map((n) => [String(n._id), Number(n.count || 0)]));

    const normalized = [];

    for (const log of rawLogs) {
      const id = String(log._id);
      const u = userMap.get(String(log.userId));
      const rawNote = String(log.resolutionNotes || '');
      const isCancelled = Boolean(log.isResolved) && /hủy|nhầm|false|cancel/i.test(rawNote);
      const normStatus = !log.isResolved ? 'OPEN' : isCancelled ? 'CANCELLED' : 'RESOLVED';
      const rawType = String(log.type || log.triggerSource || 'SOS').toUpperCase();
      const normType = rawType.includes('DURESS')
        ? 'DURESS'
        : rawType.includes('STROKE') || rawType.includes('MEDICAL') || rawType.includes('FALL')
          ? 'MEDICAL'
          : 'SOS';

      normalized.push({
        id,
        source: 'emergency_log',
        userId: String(log.userId || ''),
        victimName: u?.fullName || 'Người dùng SafeSolo',
        victimPhone: u?.phoneNumber || '',
        type: normType,
        rawType,
        status: normStatus,
        address: log.location?.address || log.address || 'Chưa có địa chỉ',
        location:
          log.location?.lat != null && log.location?.lng != null
            ? { lat: Number(log.location.lat), lng: Number(log.location.lng) }
            : null,
        createdAt: toIso(log.createdAt),
        resolvedAt: toIso(log.resolvedAt),
        resolutionNotes: rawNote,
        shareToken: log.shareToken || null,
        evidenceCount: evCountMap.get(id) || 0,
        notesCount: noteCountMap.get(id) || 0,
      });
    }

    for (const r of rawRescues) {
      const id = String(r._id);
      const u = userMap.get(String(r.victimId));
      const st = String(r.status || '').toUpperCase();
      const normStatus =
        st === 'CANCELLED' || st === 'FALSE_ALARM'
          ? 'CANCELLED'
          : st === 'RESOLVED' || st === 'COMPLETED'
            ? 'RESOLVED'
            : 'OPEN';
      const rawType = String(r.incidentType || 'SOS').toUpperCase();
      const normType = rawType.includes('DURESS')
        ? 'DURESS'
        : rawType.includes('MEDICAL') || rawType.includes('STROKE') || rawType.includes('FALL')
          ? 'MEDICAL'
          : 'SOS';

      normalized.push({
        id,
        source: 'rescue_incident',
        userId: String(r.victimId || ''),
        victimName: u?.fullName || r.victimName || 'Người dùng SafeSolo',
        victimPhone: u?.phoneNumber || r.victimPhone || '',
        type: normType,
        rawType,
        status: normStatus,
        address: r.location?.approxAddress || r.approxAddress || 'Chưa có địa chỉ',
        location:
          r.location?.lat != null && r.location?.lng != null
            ? { lat: Number(r.location.lat), lng: Number(r.location.lng) }
            : null,
        createdAt: toIso(r.createdAt),
        resolvedAt: toIso(r.resolvedAt),
        resolutionNotes: r.resolutionNotes || r.cancelReason || '',
        shareToken: r.shareToken || null,
        evidenceCount: evCountMap.get(id) || 0,
        notesCount: noteCountMap.get(id) || 0,
      });
    }

    normalized.sort((a, b) => String(b.createdAt || '').localeCompare(String(a.createdAt || '')));

    const summary = {
      total: normalized.length,
      open: normalized.filter((i) => i.status === 'OPEN').length,
      resolved: normalized.filter((i) => i.status === 'RESOLVED').length,
      cancelled: normalized.filter((i) => i.status === 'CANCELLED').length,
    };

    const statusUpper = String(status || 'ALL').toUpperCase();
    const typeUpper = String(type || 'ALL').toUpperCase();
    const queryLower = String(q || '').trim().toLowerCase();

    const filtered = normalized.filter((item) => {
      if (statusUpper !== 'ALL' && item.status !== statusUpper) return false;
      if (typeUpper !== 'ALL' && item.type !== typeUpper) return false;
      if (queryLower) {
        const hay = `${item.id} ${item.victimName} ${item.victimPhone} ${item.address} ${item.rawType} ${item.resolutionNotes}`.toLowerCase();
        if (!hay.includes(queryLower)) return false;
      }
      return true;
    });

    return {
      summary,
      items: filtered.slice(0, safeLimit),
    };
  }

  async getIncidentCaseDetail(incidentId) {
    const id = String(incidentId || '').trim();
    if (!id) throw httpError(400, 'Thiếu mã sự cố');

    const [noteLogs, evidences] = await Promise.all([
      SystemLog.find({ actionType: 'INCIDENT_OPERATOR_NOTE', incidentId: id })
        .sort({ createdAt: -1 })
        .limit(50)
        .lean(),
      EmergencyEvidence.find({ incidentId: id })
        .sort({ sequenceNumber: 1, createdAt: 1 })
        .limit(30)
        .lean(),
    ]);

    return {
      incidentId: id,
      notes: noteLogs.map((n) => ({
        id: String(n._id),
        note: n.metadata?.note || n.description || '',
        category: n.metadata?.category || 'DISPATCH_NOTE',
        actorName: n.metadata?.actorName || 'Điều phối viên TOC',
        actorRole: n.metadata?.actorRole || 'dispatcher',
        badgeNumber: n.metadata?.badgeNumber || '',
        createdAt: toIso(n.createdAt),
      })),
      evidences: evidences.map((e) => ({
        id: String(e._id),
        triggerSource: e.triggerSource,
        sequenceNumber: e.sequenceNumber || 1,
        evidenceHash: e.evidenceHash || null,
        prevHash: e.prevHash || null,
        hasPhoto: Boolean(e.photoUrl || e.photoBase64),
        hasAudio: Boolean(e.audioUrl || e.audioBase64),
        photoUrl: e.photoUrl || null,
        audioUrl: e.audioUrl || null,
        lat: e.lat ?? null,
        lng: e.lng ?? null,
        createdAt: toIso(e.createdAt),
      })),
    };
  }

  async addIncidentNote(incidentId, { note = '', category = 'DISPATCH_NOTE' } = {}, actor = {}) {
    const id = String(incidentId || '').trim();
    const cleanNote = String(note || '').trim();
    if (!id) throw httpError(400, 'Thiếu mã sự cố');
    if (!cleanNote) throw httpError(400, 'Vui lòng nhập nội dung ghi chú');
    if (cleanNote.length > 1000) throw httpError(400, 'Ghi chú tối đa 1000 ký tự');

    const allowedCategories = new Set(['VERIFY_CALL', 'DISPATCH_NOTE', 'RESOLUTION_REASON', 'HANDOVER_NOTE']);
    const safeCategory = allowedCategories.has(category) ? category : 'DISPATCH_NOTE';

    const doc = await SystemLog.create({
      actionType: 'INCIDENT_OPERATOR_NOTE',
      incidentId: id,
      description: cleanNote,
      metadata: {
        note: cleanNote,
        category: safeCategory,
        actorId: actor.id || null,
        actorName: actor.name || 'Điều phối viên TOC',
        actorRole: actor.role || 'dispatcher',
        badgeNumber: actor.badgeNumber || '',
      },
    });

    return {
      id: String(doc._id),
      incidentId: id,
      note: cleanNote,
      category: safeCategory,
      actorName: actor.name || 'Điều phối viên TOC',
      actorRole: actor.role || 'dispatcher',
      badgeNumber: actor.badgeNumber || '',
      createdAt: toIso(doc.createdAt),
    };
  }

  /**
   * 3. Trung tâm hạ tầng Azure VPS + MongoDB + Redis + Kênh cảnh báo thực tế
   */
  async getSystemHealth() {
    const cpus = os.cpus() || [];
    const totalMemBytes = os.totalmem();
    const freeMemBytes = os.freemem();
    const usedMemBytes = Math.max(0, totalMemBytes - freeMemBytes);
    const procMem = process.memoryUsage();
    const loadAvg = os.loadavg();

    let disk = null;
    try {
      if (typeof fs.statfsSync === 'function') {
        const st = fs.statfsSync(process.cwd());
        const totalDisk = Number(st.blocks) * Number(st.bsize);
        const freeDisk = Number(st.bavail) * Number(st.bsize);
        const usedDisk = Math.max(0, totalDisk - freeDisk);
        disk = {
          totalGb: Number((totalDisk / (1024 ** 3)).toFixed(2)),
          usedGb: Number((usedDisk / (1024 ** 3)).toFixed(2)),
          freeGb: Number((freeDisk / (1024 ** 3)).toFixed(2)),
          usedPercent: totalDisk > 0 ? Number(((usedDisk / totalDisk) * 100).toFixed(1)) : 0,
        };
      }
    } catch (_) {
      disk = null;
    }

    // MongoDB stats & real collection counts
    const dbConnected = mongoose.connection.readyState === 1;
    let dbStats = null;
    let collections = [];
    if (dbConnected) {
      const [rawDbStats, cUsers, cLogs, cRescues, cJourneys, cTimers, cAlerts, cHazards, cKyc, cSysLogs, cStaff] =
        await Promise.all([
          mongoose.connection.db.stats().catch(() => null),
          User.countDocuments().catch(() => 0),
          EmergencyLog.countDocuments().catch(() => 0),
          RescueIncident.countDocuments().catch(() => 0),
          LiveJourney.countDocuments().catch(() => 0),
          SafetyTimerSession.countDocuments().catch(() => 0),
          AlertEvent.countDocuments().catch(() => 0),
          HazardReport.countDocuments().catch(() => 0),
          KYCDocument.countDocuments().catch(() => 0),
          SystemLog.countDocuments().catch(() => 0),
          AdminStaff.countDocuments().catch(() => 0),
        ]);

      if (rawDbStats) {
        dbStats = {
          dbName: rawDbStats.db || mongoose.connection.name,
          dataSizeMb: Number(((rawDbStats.dataSize || 0) / (1024 * 1024)).toFixed(2)),
          storageSizeMb: Number(((rawDbStats.storageSize || 0) / (1024 * 1024)).toFixed(2)),
          indexSizeMb: Number(((rawDbStats.indexSize || 0) / (1024 * 1024)).toFixed(2)),
          collectionsCount: Number(rawDbStats.collections || 0),
        };
      }

      collections = [
        { name: 'users', label: 'Người dùng ứng dụng', count: cUsers },
        { name: 'emergencylogs', label: 'Nhật ký SOS (EmergencyLog)', count: cLogs },
        { name: 'rescueincidents', label: 'Sự cố cứu hộ (RescueIncident)', count: cRescues },
        { name: 'livejourneys', label: 'Hành trình an toàn (LiveJourney)', count: cJourneys },
        { name: 'safetytimersessions', label: 'Hẹn giờ an toàn (SafetyTimer)', count: cTimers },
        { name: 'alertevents', label: 'Sự kiện cảnh báo (AlertEvent)', count: cAlerts },
        { name: 'hazardreports', label: 'Báo cáo hiểm họa (HazardReport)', count: cHazards },
        { name: 'kycdocuments', label: 'Hồ sơ KYC Hiệp sĩ', count: cKyc },
        { name: 'systemlogs', label: 'Nhật ký kiểm toán (SystemLog)', count: cSysLogs },
        { name: 'adminstaffs', label: 'Nhân sự trực ca TOC (MongoDB)', count: cStaff },
      ];
    }

    // Redis live ping
    const redisInfo = { configured: Boolean(redisClient), status: 'DISABLED', latencyMs: null };
    if (redisClient) {
      const t0 = Date.now();
      try {
        const pong = await redisClient.ping();
        redisInfo.status = pong === 'PONG' ? 'READY' : String(pong);
        redisInfo.latencyMs = Date.now() - t0;
      } catch (err) {
        redisInfo.status = `ERROR: ${err.message}`;
      }
    }

    // Socket.IO live connections
    let socketClients = 0;
    try {
      const io = getIo();
      socketClients = Number(io?.engine?.clientsCount || 0);
    } catch (_) {
      socketClients = 0;
    }

    const channelHealth = await adminPortalService.getChannelHealth();

    return {
      capturedAt: new Date().toISOString(),
      host: {
        hostname: os.hostname(),
        platform: `${os.type()} ${os.release()} (${os.arch()})`,
        nodeVersion: process.version,
        uptimeSeconds: Math.round(os.uptime()),
        processUptimeSeconds: Math.round(process.uptime()),
        cpuCores: cpus.length,
        cpuModel: cpus[0]?.model || 'Virtual CPU',
        loadAvg1m: Number((loadAvg[0] || 0).toFixed(2)),
        loadAvg5m: Number((loadAvg[1] || 0).toFixed(2)),
        loadAvg15m: Number((loadAvg[2] || 0).toFixed(2)),
        memoryTotalGb: Number((totalMemBytes / (1024 ** 3)).toFixed(2)),
        memoryUsedGb: Number((usedMemBytes / (1024 ** 3)).toFixed(2)),
        memoryUsedPercent: totalMemBytes > 0 ? Number(((usedMemBytes / totalMemBytes) * 100).toFixed(1)) : 0,
        processRssMb: Number((procMem.rss / (1024 * 1024)).toFixed(1)),
        processHeapUsedMb: Number((procMem.heapUsed / (1024 * 1024)).toFixed(1)),
        disk,
      },
      database: {
        connected: dbConnected,
        stats: dbStats,
        collections,
      },
      redis: redisInfo,
      realtime: {
        socketConnectedClients: socketClients,
      },
      channels: channelHealth.channels,
      channelsMeta: channelHealth.meta,
    };
  }

  /**
   * 3b. Quản trị nhân sự trực ca TOC (lưu MongoDB + nhật ký đăng nhập)
   */
  async listAdminStaff() {
    const [dbStaff, authLogs] = await Promise.all([
      mongoose.connection.readyState === 1
        ? AdminStaff.find().sort({ createdAt: -1 }).lean()
        : Promise.resolve([]),
      mongoose.connection.readyState === 1
        ? SystemLog.find({
            actionType: { $in: ['ADMIN_TOC_LOGIN_SUCCESS', 'ADMIN_TOC_LOGIN_FAILED'] },
          })
            .sort({ createdAt: -1 })
            .limit(25)
            .lean()
        : Promise.resolve([]),
    ]);

    const builtInStaff = [
      {
        id: 'admin_01',
        name: 'Đoàn Minh Quân (Chỉ Huy Trưởng)',
        email: 'admin@safesolo.vn',
        role: 'superadmin',
        roleTitle: 'Tổng Chỉ Huy Hệ Thống (Super Admin)',
        badgeNumber: 'TOC-ADMIN-01',
        isActive: true,
        source: 'builtin',
        lastLoginAt: null,
        createdAt: null,
      },
      {
        id: 'dispatch_02',
        name: 'Nguyễn Văn Hùng (Trưởng Ca 115)',
        email: 'dispatch@safesolo.vn',
        role: 'dispatcher',
        roleTitle: 'Trưởng Ca Điều Phối 115 / SOS',
        badgeNumber: 'DISPATCH-115-09',
        isActive: true,
        source: 'builtin',
        lastLoginAt: null,
        createdAt: null,
      },
      {
        id: 'mod_03',
        name: 'Lê Thị Mai (Chuyên Viên Pháp Lý & KYC)',
        email: 'moderator@safesolo.vn',
        role: 'moderator',
        roleTitle: 'Kiểm Duyệt Viên KYC & Pháp Lý',
        badgeNumber: 'MOD-KYC-22',
        isActive: true,
        source: 'builtin',
        lastLoginAt: null,
        createdAt: null,
      },
    ];

    const customStaff = dbStaff.map((s) => ({
      id: String(s._id),
      name: s.name,
      email: s.email,
      role: s.role,
      roleTitle: s.roleTitle || ROLE_DEFAULT_TITLE[s.role] || 'Nhân sự TOC',
      badgeNumber: s.badgeNumber || `TOC-${String(s._id).slice(-4).toUpperCase()}`,
      isActive: s.isActive !== false,
      source: 'mongodb',
      lastLoginAt: toIso(s.lastLoginAt),
      createdAt: toIso(s.createdAt),
    }));

    return {
      staff: [...customStaff, ...builtInStaff],
      recentAuthLogs: authLogs.map((l) => ({
        id: String(l._id),
        actionType: l.actionType,
        email: l.metadata?.email || '',
        role: l.metadata?.role || '',
        badgeNumber: l.metadata?.badgeNumber || '',
        ip: l.metadata?.ip || '',
        reason: l.metadata?.reason || '',
        createdAt: toIso(l.createdAt),
      })),
    };
  }

  async createAdminStaff(payload = {}, actor = {}) {
    const name = String(payload.name || '').trim();
    const email = String(payload.email || '').trim().toLowerCase();
    const password = String(payload.password || '');
    const role = ['superadmin', 'dispatcher', 'moderator'].includes(payload.role)
      ? payload.role
      : 'dispatcher';
    const roleTitle = String(payload.roleTitle || ROLE_DEFAULT_TITLE[role]).trim();
    const badgeNumber =
      String(payload.badgeNumber || '').trim() ||
      `TOC-${role.slice(0, 3).toUpperCase()}-${Date.now().toString().slice(-4)}`;

    if (!name || !email || password.length < 6) {
      throw httpError(400, 'Vui lòng nhập đầy đủ Họ tên, Email hợp lệ và Mật khẩu tối thiểu 6 ký tự.');
    }

    const reserved = new Set(['admin@safesolo.vn', 'dispatch@safesolo.vn', 'moderator@safesolo.vn']);
    if (reserved.has(email)) {
      throw httpError(409, 'Email này trùng với tài khoản hệ thống mặc định.');
    }

    const existing = await AdminStaff.findOne({ email }).lean();
    if (existing) {
      throw httpError(409, 'Email nhân sự này đã tồn tại trong hệ thống.');
    }

    const passwordHash = bcrypt.hashSync(password, 10);
    const created = await AdminStaff.create({
      name,
      email,
      role,
      roleTitle,
      badgeNumber,
      passwordHash,
      isActive: true,
      createdBy: actor.email || actor.name || 'superadmin',
    });

    await SystemLog.create({
      actionType: 'ADMIN_STAFF_CREATED',
      description: `${actor.name || 'Super Admin'} tạo tài khoản nhân sự TOC ${email} (${role})`,
      metadata: {
        staffId: String(created._id),
        email,
        role,
        badgeNumber,
        actorEmail: actor.email || '',
      },
    }).catch(() => {});

    return {
      id: String(created._id),
      name: created.name,
      email: created.email,
      role: created.role,
      roleTitle: created.roleTitle,
      badgeNumber: created.badgeNumber,
      isActive: created.isActive,
      source: 'mongodb',
      createdAt: toIso(created.createdAt),
    };
  }

  async updateAdminStaff(staffId, payload = {}, actor = {}) {
    const id = String(staffId || '').trim();
    if (['admin_01', 'dispatch_02', 'mod_03'].includes(id)) {
      throw httpError(400, 'Không thể chỉnh sửa tài khoản hệ thống mặc định từ giao diện này.');
    }

    const staff = await AdminStaff.findById(id);
    if (!staff) {
      throw httpError(404, 'Không tìm thấy tài khoản nhân sự TOC.');
    }

    if (payload.isActive === false && actor.id && String(actor.id) === String(staff._id)) {
      throw httpError(400, 'Không thể tự khóa tài khoản đang đăng nhập của chính bạn.');
    }

    if (typeof payload.isActive === 'boolean') {
      staff.isActive = payload.isActive;
    }
    if (payload.role && ['superadmin', 'dispatcher', 'moderator'].includes(payload.role)) {
      staff.role = payload.role;
    }
    if (typeof payload.name === 'string' && payload.name.trim()) {
      staff.name = payload.name.trim();
    }
    if (typeof payload.roleTitle === 'string' && payload.roleTitle.trim()) {
      staff.roleTitle = payload.roleTitle.trim();
    }
    if (typeof payload.password === 'string' && payload.password.length >= 6) {
      staff.passwordHash = bcrypt.hashSync(payload.password, 10);
    }

    await staff.save();

    await SystemLog.create({
      actionType: 'ADMIN_STAFF_UPDATED',
      description: `${actor.name || 'Super Admin'} cập nhật nhân sự ${staff.email} (active=${staff.isActive}, role=${staff.role})`,
      metadata: {
        staffId: String(staff._id),
        email: staff.email,
        isActive: staff.isActive,
        role: staff.role,
        passwordChanged: Boolean(payload.password && payload.password.length >= 6),
        actorEmail: actor.email || '',
      },
    }).catch(() => {});

    return {
      id: String(staff._id),
      name: staff.name,
      email: staff.email,
      role: staff.role,
      roleTitle: staff.roleTitle,
      badgeNumber: staff.badgeNumber,
      isActive: staff.isActive,
      source: 'mongodb',
      lastLoginAt: toIso(staff.lastLoginAt),
    };
  }

  /**
   * 4. Hồ sơ chi tiết người dùng (MedicalProfile ICE + Vòng tròn Bảo hộ thật + Lịch sử SOS) & Khóa/Mở tài khoản
   */
  async getUserDeepProfile(userId) {
    const id = String(userId || '').trim();
    const userDoc = await User.findById(id);
    if (!userDoc) throw httpError(404, 'Không tìm thấy người dùng.');

    const user = mapUserDoc(userDoc);

    const [medDoc, friendDocs, recentSosLogs] = await Promise.all([
      MedicalProfile.findOne({ userId: id }).lean().catch(() => null),
      FriendConnection.find({
        status: 'ACCEPTED',
        $or: [{ requesterId: id }, { recipientId: id }],
      })
        .sort({ updatedAt: -1 })
        .limit(20)
        .lean()
        .catch(() => []),
      EmergencyLog.find({ userId: id }).sort({ createdAt: -1 }).limit(5).lean().catch(() => []),
    ]);

    let medical = null;
    if (medDoc) {
      try {
        const dec = decryptMedicalPayload(medDoc);
        medical = {
          bloodType: dec.bloodType || 'Chưa cập nhật',
          bloodTypeVerified: Boolean(dec.bloodTypeVerified),
          gender: dec.gender || '',
          heightCm: dec.heightCm ?? null,
          weightKg: dec.weightKg ?? null,
          bmi: dec.bmi ?? null,
          pregnancyStatus: dec.pregnancyStatus || 'NONE',
          hasEpinephrineAutoInjector: Boolean(dec.hasEpinephrineAutoInjector),
          implantedDevices: dec.implantedDevices || '',
          structuredAllergies: Array.isArray(dec.structuredAllergies) ? dec.structuredAllergies : [],
          allergies: dec.allergies || 'Không ghi nhận',
          medicalConditions: dec.medicalConditions || dec.chronicDiseases || 'Không ghi nhận',
          medications: dec.medications || '',
          emergencyNotes: dec.emergencyNotes || '',
          hospitalPreference: dec.preferredHospital || dec.hospitalPreference || '',
          primaryDoctor: dec.primaryDoctor || dec.doctor || '',
        };
      } catch (_) {
        medical = {
          bloodType: medDoc.bloodType || 'Chưa cập nhật',
          bloodTypeVerified: false,
          allergies: 'Đã mã hóa',
          medicalConditions: 'Đã mã hóa',
          medications: '',
          emergencyNotes: '',
          hospitalPreference: '',
        };
      }
    }

    const peerIds = friendDocs.map((f) =>
      String(f.requesterId) === id ? String(f.recipientId) : String(f.requesterId),
    );
    const peerDocs = peerIds.length
      ? await User.find({ _id: { $in: [...new Set(peerIds)] } })
      : [];
    const peerMap = new Map(peerDocs.map(mapUserDoc).map((p) => [String(p._id), p]));

    const guardianNetwork = friendDocs.map((f) => {
      const peerId = String(f.requesterId) === id ? String(f.recipientId) : String(f.requesterId);
      const peer = peerMap.get(peerId);
      return {
        connectionId: String(f._id),
        userId: peerId,
        fullName: peer?.fullName || 'Người dùng SafeSolo',
        phone: peer?.phoneNumber || '',
        relationshipType: f.relationshipType || 'CLOSE_FRIEND',
        connectedVia: f.connectedVia || 'SAFE_ID',
        acceptedAt: toIso(f.acceptedAt || f.createdAt),
      };
    });

    const mlIntelligenceService = require('./mlIntelligenceService');
    const officialDocumentService = require('./officialDocumentService');
    const [ml3WellnessInsight, issuedDocuments] = await Promise.all([
      mlIntelligenceService.predictSoloWellnessDriftForUser(userDoc).catch(() => null),
      officialDocumentService.listOfficialDocuments({ refEntityId: id, limit: 10 }).catch(() => []),
    ]);

    return {
      userId: id,
      isActive: user.isActive !== false,
      sleepModeUntil: user.sleepModeUntil || null,
      dailyMedications: user.dailyMedications || [],
      medicalProfile: medical,
      ml3WellnessInsight,
      issuedDocuments,
      guardianNetwork,
      recentIncidents: recentSosLogs.map((l) => ({
        id: String(l._id),
        type: l.type || 'SOS',
        isResolved: Boolean(l.isResolved),
        address: l.location?.address || 'Chưa có địa chỉ',
        resolutionNotes: l.resolutionNotes || '',
        createdAt: toIso(l.createdAt),
        resolvedAt: toIso(l.resolvedAt),
      })),
    };
  }

  async updateUserAccountStatus(userId, { isActive, reason = '' } = {}, actor = {}) {
    const id = String(userId || '').trim();
    if (typeof isActive !== 'boolean') {
      throw httpError(400, 'Thiếu trạng thái isActive (true/false).');
    }
    const userDoc = await User.findById(id);
    if (!userDoc) throw httpError(404, 'Không tìm thấy người dùng.');

    userDoc.isActive = isActive;
    await userDoc.save();

    const cleanReason = String(reason || '').trim() || (isActive ? 'Mở khóa tài khoản' : 'Tạm khóa tài khoản bởi quản trị viên TOC');

    await SystemLog.create({
      actionType: 'ADMIN_USER_ACCOUNT_STATUS_CHANGED',
      userId: id,
      description: `${actor.name || 'Quản trị viên TOC'} đã ${isActive ? 'mở khóa' : 'tạm khóa'} tài khoản ${userDoc.fullName} — Lý do: ${cleanReason}`,
      metadata: {
        userId: id,
        isActive,
        reason: cleanReason,
        actorId: actor.id || null,
        actorName: actor.name || 'TOC',
      },
    }).catch(() => {});

    return {
      userId: id,
      fullName: userDoc.fullName,
      isActive: userDoc.isActive,
      reason: cleanReason,
      updatedAt: new Date().toISOString(),
    };
  }

  /**
   * TOC gọi điện xác minh trực tiếp thấy người dùng an toàn -> đóng cảnh báo quá hạn & neo mốc kế tiếp
   */
  async adminVerifyUserSafe(userId, { note = '' } = {}, actor = {}) {
    const id = String(userId || '').trim();
    const userDoc = await User.findById(id);
    if (!userDoc) throw httpError(404, 'Không tìm thấy người dùng.');

    const now = new Date();
    const operatorName = actor.name || 'Điều phối viên TOC';
    const cleanNote = String(note || '').trim() || 'TOC đã gọi xác minh trực tiếp — Người dùng an toàn';
    const nextDeadline = applyActiveProofToUserDoc(userDoc, now, operatorName);
    await userDoc.save();

    await CheckInHistory.create({
      userId: id,
      checkinTime: now,
      type: 'ADMIN_VERIFIED_SAFE',
      note: `${operatorName}: ${cleanNote}`,
    }).catch(() => {});

    await SystemLog.create({
      actionType: 'ADMIN_VERIFY_CHECKIN_SAFE',
      userId: id,
      description: `${operatorName} xác nhận ${userDoc.fullName} an toàn — ${cleanNote}`,
      metadata: {
        userId: id,
        actorId: actor.id || null,
        actorName: operatorName,
        note: cleanNote,
        nextDeadline: toIso(nextDeadline),
      },
    }).catch(() => {});

    try {
      const io = getIo();
      io.to(`user:${id}`).emit('CHECKIN_COMPLETED', {
        userId: id,
        verifiedBy: operatorName,
        nextDeadline: toIso(nextDeadline),
      });
    } catch (_) {}

    return {
      userId: id,
      fullName: userDoc.fullName,
      currentStatus: 'SAFE',
      checkinStage: 'SAFE',
      nextDeadline: toIso(nextDeadline),
      verifiedBy: operatorName,
      note: cleanNote,
    };
  }

  /**
   * TOC gọi nhiều lần không liên lạc được -> chính thức mở sự cố SOS đẩy lên Bản đồ TOC
   */
  async adminEscalateCheckinSos(userId, { note = '' } = {}, actor = {}) {
    const id = String(userId || '').trim();
    const userDoc = await User.findById(id);
    if (!userDoc) throw httpError(404, 'Không tìm thấy người dùng.');

    const operatorName = actor.name || 'Điều phối viên TOC';
    const cleanNote = String(note || '').trim() || 'TOC gọi xác minh quá hạn Check-in không liên lạc được';
    userDoc.checkinStage = 'ESCALATED_SOS';
    await userDoc.save();

    let io = null;
    try {
      io = getIo();
    } catch (_) {}

    const sosResult = await triggerSosForUser(io, mapUserDoc(userDoc), {
      incidentType: 'DEADMAN_EXPIRED',
      triggerSource: 'ADMIN_CHECKIN_ESCALATE',
      source: 'WEB_ADMIN_TOC',
      notes: `${operatorName}: ${cleanNote}`,
    });

    await SystemLog.create({
      actionType: 'ADMIN_ESCALATE_CHECKIN_SOS',
      userId: id,
      incidentId: sosResult?.emergencyLog?._id ? String(sosResult.emergencyLog._id) : null,
      description: `${operatorName} nâng cấp quá hạn Check-in của ${userDoc.fullName} thành SOS khẩn cấp`,
      metadata: { userId: id, actorName: operatorName, note: cleanNote },
    }).catch(() => {});

    return {
      userId: id,
      fullName: userDoc.fullName,
      emergencyLogId: sosResult?.emergencyLog?._id || null,
      checkinStage: 'ESCALATED_SOS',
      note: cleanNote,
    };
  }
}

module.exports = new AdminRealOpsService();
