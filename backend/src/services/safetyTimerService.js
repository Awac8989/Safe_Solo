const crypto = require('crypto');
const SafetyTimerSession = require('../models/SafetyTimerSession');
const RescueIncident = require('../models/RescueIncident');
const User = require('../models/User');
const SystemLog = require('../models/SystemLog');
const { getIo } = require('../sockets/socketServer');

function safeGetIo() {
  try {
    return getIo();
  } catch (_) {
    return null;
  }
}

const CONTEXT_LABELS = {
  VISITOR_REPAIR: 'Thợ vào sửa chữa / Khách lạ đến nhà',
  APARTMENT_VIEWING: 'Đi xem phòng trọ / Căn hộ một mình',
  FIRST_DATE: 'Gặp người mới quen / Hẹn hò',
  SOLO_HOME: 'Ở nhà một mình có dấu hiệu bất thường',
  OTHER: 'Hẹn giờ an toàn ngắn hạn',
};

class SafetyTimerService {
  _format(doc) {
    if (!doc) return null;
    const now = Date.now();
    const expMs = new Date(doc.expiresAt).getTime();
    const remainingSeconds = Math.max(0, Math.floor((expMs - now) / 1000));
    return {
      id: String(doc._id),
      userId: String(doc.userId),
      contextType: doc.contextType,
      contextLabel: CONTEXT_LABELS[doc.contextType] || CONTEXT_LABELS.OTHER,
      contextNote: doc.contextNote || '',
      addressLabel: doc.addressLabel || '',
      lat: doc.lat ?? null,
      lng: doc.lng ?? null,
      durationMinutes: Number(doc.durationMinutes || 30),
      startedAt: new Date(doc.startedAt).toISOString(),
      expiresAt: new Date(doc.expiresAt).toISOString(),
      remainingSeconds,
      status: doc.status,
      escalatedIncidentId: doc.escalatedIncidentId || null,
      escalatedShareToken: doc.escalatedShareToken || null,
      closedAt: doc.closedAt ? new Date(doc.closedAt).toISOString() : null,
    };
  }

  async getActiveSession(userId) {
    const active = await SafetyTimerSession.findOne({ userId: String(userId), status: 'ACTIVE' })
      .sort({ createdAt: -1 });
    return this._format(active);
  }

  async startSession(userId, payload = {}) {
    const cleanUserId = String(userId);
    const contextType = CONTEXT_LABELS[payload.contextType] ? payload.contextType : 'VISITOR_REPAIR';
    const durationMinutes = Math.max(1, Math.min(240, Number(payload.durationMinutes || 30)));
    const now = new Date();
    const expiresAt = payload.expiresAt
      ? new Date(payload.expiresAt)
      : new Date(now.getTime() + durationMinutes * 60 * 1000);

    // Close any previous active session cleanly
    await SafetyTimerSession.updateMany(
      { userId: cleanUserId, status: 'ACTIVE' },
      { $set: { status: 'CANCELLED', closedAt: now } },
    );

    const user = await User.findById(cleanUserId).lean().catch(() => null);
    const lat = payload.lat != null ? Number(payload.lat) : (user?.lastKnownLocation?.lat ?? 10.7769);
    const lng = payload.lng != null ? Number(payload.lng) : (user?.lastKnownLocation?.lng ?? 106.7009);

    const session = await SafetyTimerSession.create({
      userId: cleanUserId,
      contextType,
      contextNote: String(payload.contextNote || '').trim().slice(0, 240),
      addressLabel: String(payload.addressLabel || user?.approxAddress || '').trim().slice(0, 160),
      lat,
      lng,
      durationMinutes,
      startedAt: now,
      expiresAt,
      status: 'ACTIVE',
    });

    await SystemLog.create({
      actionType: 'SAFETY_TIMER_STARTED',
      metadata: {
        sessionId: session._id,
        userId: cleanUserId,
        contextType,
        contextNote: session.contextNote,
        durationMinutes,
        expiresAt: expiresAt.toISOString(),
      },
    }).catch(() => { });

    return this._format(session);
  }

  async extendSession(sessionId, userId, extraMinutes = 15) {
    const session = await SafetyTimerSession.findOne({ _id: sessionId, userId: String(userId), status: 'ACTIVE' });
    if (!session) {
      const err = new Error('Không tìm thấy phiên hẹn giờ an toàn đang hoạt động');
      err.statusCode = 404;
      throw err;
    }
    const addMs = Math.max(5, Math.min(120, Number(extraMinutes || 15))) * 60 * 1000;
    const baseMs = Math.max(Date.now(), new Date(session.expiresAt).getTime());
    session.expiresAt = new Date(baseMs + addMs);
    session.durationMinutes = Number(session.durationMinutes || 30) + Math.round(addMs / 60000);
    await session.save();
    return this._format(session);
  }

  async _escalateToSosIncident(session, { isDuress = false, reason }) {
    const user = await User.findById(session.userId);
    const now = new Date();
    const shareToken = crypto.randomBytes(8).toString('hex');
    const contextTitle = CONTEXT_LABELS[session.contextType] || CONTEXT_LABELS.OTHER;
    const noteText = session.contextNote ? ` — Ghi chú: ${session.contextNote}` : '';
    const fullDescription = isDuress
      ? `[SILENT DURESS PIN] Bị ép tắt Hẹn giờ an toàn (${contextTitle})${noteText}`
      : `[QUÁ HẠN HẸN GIỜ AN TOÀN] ${reason || contextTitle}${noteText}`;

    const { resolveRealMedicalSnapshot } = require('./guardianResolverService');
    const realMed = await resolveRealMedicalSnapshot(session.userId, user);
    const hasLatLng =
      Number.isFinite(Number(session.lat ?? user?.lastKnownLocation?.lat)) &&
      Number.isFinite(Number(session.lng ?? user?.lastKnownLocation?.lng));
    const latVal = hasLatLng ? Number(session.lat ?? user?.lastKnownLocation?.lat) : 0;
    const lngVal = hasLatLng ? Number(session.lng ?? user?.lastKnownLocation?.lng) : 0;
    const fuzzedLat = hasLatLng ? Number((latVal + 0.0012).toFixed(5)) : 0;
    const fuzzedLng = hasLatLng ? Number((lngVal + 0.0012).toFixed(5)) : 0;

    const incident = await RescueIncident.create({
      victimId: String(session.userId),
      incidentType: isDuress ? 'SILENT_DURESS_SOS' : 'SAFETY_TIMER_OVERDUE',
      severity: isDuress ? 1 : 2,
      severityLevel: isDuress ? 'P0_SILENT' : 'P1_CRITICAL',
      duressEscalated: Boolean(isDuress),
      maxResponders: isDuress ? 0 : 2,
      status: isDuress ? 'ACTIVE' : 'DISPATCHING_R1',
      source: isDuress ? 'SAFETY_TIMER_DURESS' : 'SAFETY_TIMER_OVERDUE',
      exactLat: latVal,
      exactLng: lngVal,
      fuzzedLat,
      fuzzedLng,
      approxAddress: session.addressLabel || user?.approxAddress || 'Vị trí phiên Hẹn giờ An toàn',
      description: fullDescription,
      shareToken,
      guardianAckStatus: 'PENDING',
      guardianEscalationStep: 1,
      medicalSnapshot: {
        bloodType: realMed.bloodType || 'Chưa cập nhật',
        allergies: realMed.allergies && realMed.allergies !== 'Chưa ghi nhận' ? realMed.allergies.split(',').map((s) => s.trim()).filter(Boolean) : [],
        chronicConditions: realMed.conditions && realMed.conditions !== 'Chưa ghi nhận' ? realMed.conditions.split(',').map((s) => s.trim()).filter(Boolean) : [],
        emergencyNotes: fullDescription,
      },
      auditTrail: [
        {
          action: isDuress ? 'SAFETY_TIMER_DURESS_SOS' : 'SAFETY_TIMER_OVERDUE_SOS',
          actorId: String(session.userId),
          timestamp: now,
          metadata: {
            sessionId: session._id,
            contextType: session.contextType,
            contextNote: session.contextNote,
          },
        },
      ],
    });

    if (user) {
      user.currentStatus = 'SOS';
      user.lastSosAt = now;
      await user.save();
    }

    session.status = isDuress ? 'DURESS_TRIGGERED' : 'OVERDUE_SOS';
    session.escalatedIncidentId = String(incident._id);
    session.escalatedShareToken = shareToken;
    session.closedAt = now;
    await session.save();

    await SystemLog.create({
      incidentId: String(incident._id),
      actionType: isDuress ? 'SAFETY_TIMER_DURESS_TRIGGERED' : 'SAFETY_TIMER_OVERDUE_ESCALATED',
      description: fullDescription,
      metadata: {
        sessionId: session._id,
        userId: String(session.userId),
        shareToken,
        isDuress,
      },
    }).catch(() => { });

    const io = safeGetIo();
    if (io) {
      io.to('admin_toc').emit('sos:new_incident', {
        incidentId: String(incident._id),
        victimId: String(session.userId),
        victimName: user?.fullName || 'Người dùng SafeSolo',
        isSilentDuress: Boolean(isDuress),
        description: fullDescription,
        shareToken,
      });
    }

    // Gọi trọn vẹn chuỗi báo động người bảo hộ thật (Socket đỏ + Chat 1-1 + Gmail + Telegram)
    if (user) {
      const { triggerSosForUser } = require('./sosService');
      triggerSosForUser(io, user, {
        incidentId: String(incident._id),
        shareToken,
        incidentType: isDuress ? 'DURESS_SILENT_SOS' : 'SAFETY_TIMER_OVERDUE',
        triggerSource: isDuress ? 'DURESS_PIN' : 'SAFETY_TIMER_OVERDUE',
        source: isDuress ? 'SAFETY_TIMER_DURESS' : 'SAFETY_TIMER_OVERDUE',
        severityLevel: isDuress ? 'P0_SILENT' : 'P1_CRITICAL',
        covert: Boolean(isDuress),
        location: hasLatLng ? { lat: latVal, lng: lngVal, address: incident.approxAddress } : null,
        skipRadarBroadcast: true,
        forceAllowWhileSos: true,
      }).catch(() => { });
    }

    return {
      incidentId: String(incident._id),
      shareToken,
      publicTrackPath: `/track/${shareToken}`,
      description: fullDescription,
    };
  }

  /**
   * Xác nhận an toàn khi kết thúc phiên hẹn giờ.
   * Nếu người dùng nhập đúng Duress PIN (bị kẻ xấu ép tắt), hệ thống trả lời giả vờ đã tắt bình thường
   * nhưng ngầm kích hoạt Silent Duress SOS P1 kèm ghi chú ngữ cảnh!
   */
  async checkinSafe(sessionId, userId, payload = {}) {
    const session = await SafetyTimerSession.findOne({ _id: sessionId, userId: String(userId), status: 'ACTIVE' });
    if (!session) {
      const err = new Error('Không tìm thấy phiên hẹn giờ đang hoạt động');
      err.statusCode = 404;
      throw err;
    }

    const { verifyPin } = require('../lib/securityCrypto');
    const user = await User.findById(String(userId));
    const enteredPin = String(payload.pin || '').trim();
    const configuredDuressPin = String(user?.duressPin || '').trim();
    const forceDuress = Boolean(payload.forceDuress);
    const pinMatchesDuress =
      enteredPin.length >= 4 && configuredDuressPin.length > 0
        ? await verifyPin(enteredPin, configuredDuressPin)
        : false;
    const isDuressMatch = forceDuress || pinMatchesDuress;

    if (isDuressMatch) {
      const escalated = await this._escalateToSosIncident(session, { isDuress: true });
      return {
        session: this._format(session),
        safeConfirmed: true, // Cố tình hiển thị xanh trên màn hình để đánh lạc hướng kẻ xấu
        silentDuressActivated: true,
        escalatedIncidentId: escalated.incidentId,
        escalatedShareToken: escalated.shareToken,
      };
    }

    // Nhóm 31 P0: Nếu người dùng đã đặt Real PIN và gửi pin (hoặc yêu cầu PIN) -> bắt buộc khớp Real PIN!
    const configuredRealPin = String(user?.realPin || '').trim();
    if (configuredRealPin.length > 0 && (enteredPin.length > 0 || payload.requirePin !== false)) {
      if (enteredPin.length < 4) {
        const err = new Error('Vui lòng nhập Mã PIN an toàn để kết thúc phiên hẹn giờ.');
        err.statusCode = 400;
        throw err;
      }
      const isRealValid = await verifyPin(enteredPin, configuredRealPin);
      if (!isRealValid) {
        const err = new Error('Mã PIN an toàn không chính xác.');
        err.statusCode = 403;
        throw err;
      }
    }

    const now = new Date();
    session.status = 'SAFE_CLOSED';
    session.closedAt = now;
    await session.save();

    if (user) {
      user.lastCheckinTime = now;
      user.nextDeadline = new Date(now.getTime() + Number(user.timerIntervalMinutes || 720) * 60 * 1000);
      await user.save();
    }

    return {
      session: this._format(session),
      safeConfirmed: true,
      silentDuressActivated: false,
    };
  }

  async escalateNow(sessionId, userId, reason = '') {
    const session = await SafetyTimerSession.findOne({ _id: sessionId, userId: String(userId), status: 'ACTIVE' });
    if (!session) {
      const err = new Error('Không tìm thấy phiên hẹn giờ đang hoạt động');
      err.statusCode = 404;
      throw err;
    }
    const escalated = await this._escalateToSosIncident(session, {
      isDuress: false,
      reason: reason || 'Người dùng kích hoạt SOS trực tiếp từ phiên Hẹn giờ An toàn',
    });
    return {
      session: this._format(session),
      ...escalated,
    };
  }

  /**
   * Worker định kỳ: tự động phát SOS P1 cho mọi phiên Hẹn giờ An toàn đã quá hạn expiresAt
   */
  async processOverdueSafetyTimers() {
    const now = new Date();
    const overdueList = await SafetyTimerSession.find({
      status: 'ACTIVE',
      expiresAt: { $lte: now },
    }).limit(20);

    const results = [];
    for (const session of overdueList) {
      try {
        const escalated = await this._escalateToSosIncident(session, {
          isDuress: false,
          reason: `Quá hạn ${session.durationMinutes} phút không xác nhận an toàn`,
        });
        results.push({ sessionId: session._id, ...escalated });
      } catch (_) { }
    }
    return results;
  }
}

module.exports = new SafetyTimerService();
