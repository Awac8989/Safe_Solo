const crypto = require('crypto');
const fs = require('fs');
const KYCDocument = require('../models/KYCDocument');
const RescueIncident = require('../models/RescueIncident');
const VolunteerResponse = require('../models/VolunteerResponse');
const User = require('../models/User');
const { haversineKm } = require('../lib/utils');
const { getHeroZeroTrustSecret } = require('../config/securityEnv');
const mlRuntime = require('../ml/mlRuntime');

// ============================================================================
// NHÓM 35 + NHÓM 60 (P0-A9) — ĐỘNG CƠ PHÒNG CHỐNG KẺ GIAN 2 CHIỀU & ZERO-TRUST
// ============================================================================

const PII_REDACTION_DELAY_MS = Number(process.env.HERO_PII_REDACT_MS || 15 * 60 * 1000);

function hashSensitiveIdentifier(value) {
  const clean = String(value || '').replace(/\s+/g, '').trim();
  if (!clean) return null;
  return crypto
    .createHmac('sha256', getHeroZeroTrustSecret())
    .update(clean.toUpperCase())
    .digest('hex');
}

function computeFileSha256(filePath) {
  if (!filePath || !fs.existsSync(filePath)) return null;
  const buf = fs.readFileSync(filePath);
  return crypto.createHash('sha256').update(buf).digest('hex');
}

function createLivenessChallenge() {
  const digits = crypto.randomInt(1000, 9999);
  const code = `SS-${digits}`;
  const poses = [
    `Giơ 2 ngón tay cạnh khuôn mặt và tờ giấy ghi mã ${code}`,
    `Cầm CCCD bên cạnh má phải kèm giấy ghi rõ mã ${code}`,
    `Chụp chân dung rõ mặt, nhìn thẳng camera kèm mã ${code}`,
  ];
  const poseInstruction = poses[crypto.randomInt(0, poses.length)];
  const issuedAt = new Date();
  const expiresAt = new Date(issuedAt.getTime() + 15 * 60 * 1000);
  return {
    code,
    poseInstruction,
    issuedAt,
    expiresAt,
    verifiedByAdmin: false,
  };
}

/**
 * KB-02: Chống giả mạo 4 lớp cho hồ sơ KYC (Trùng ảnh SHA-256, trùng CCCD hash, trùng số thẻ, hết hạn challenge)
 */
async function screenKycSubmission({
  userId,
  nationalIdNumber = '',
  credentialNumber = '',
  frontHash = null,
  backHash = null,
  selfieHash = null,
  credentialHash = null,
  submittedChallengeCode = '',
  existingDoc = null,
}) {
  const uid = String(userId);
  const nationalIdClean = String(nationalIdNumber || '').replace(/\D+/g, '');
  const nationalIdHash = nationalIdClean.length >= 9 ? hashSensitiveIdentifier(nationalIdClean) : null;
  const nationalIdLast4 = nationalIdClean.length >= 4 ? nationalIdClean.slice(-4) : '';

  // 1. Chống nhân bản CCCD trên nhiều tài khoản
  if (nationalIdHash) {
    const dupId = await KYCDocument.findOne({
      nationalIdHash,
      userId: { $ne: uid },
      status: { $in: ['PENDING', 'APPROVED'] },
    }).lean();
    if (dupId) {
      const err = new Error('Số CCCD này đã được sử dụng cho một hồ sơ Hiệp sĩ khác (nghi vấn nhân bản tài khoản).');
      err.statusCode = 409;
      err.code = 'DUPLICATE_NATIONAL_ID';
      throw err;
    }
  }

  // 2. Chống tái sử dụng ảnh giấy tờ/bằng cấp SHA-256 giữa các tài khoản khác nhau
  const hashChecks = [];
  if (frontHash) hashChecks.push({ 'imageHashes.frontHash': frontHash });
  if (backHash) hashChecks.push({ 'imageHashes.backHash': backHash });
  if (credentialHash) hashChecks.push({ 'imageHashes.credentialHash': credentialHash });
  if (selfieHash) hashChecks.push({ 'imageHashes.selfieHash': selfieHash });

  if (hashChecks.length > 0) {
    const dupImg = await KYCDocument.findOne({
      userId: { $ne: uid },
      $or: hashChecks,
    }).lean();
    if (dupImg) {
      const err = new Error('Phát hiện ảnh giấy tờ/chứng chỉ trùng lặp (SHA-256) với tài khoản Hiệp sĩ khác — bị chặn vì nghi vấn giả mạo!');
      err.statusCode = 409;
      err.code = 'DUPLICATE_KYC_IMAGE_HASH';
      throw err;
    }
  }

  // 3. Chống trùng số chứng chỉ hành nghề / thẻ ngành
  const credClean = String(credentialNumber || '').trim();
  if (credClean && !credClean.startsWith('CERT-') && !credClean.startsWith('VOL-')) {
    const dupCert = await KYCDocument.findOne({
      credentialNumber: credClean,
      userId: { $ne: uid },
      status: { $in: ['PENDING', 'APPROVED'] },
    }).lean();
    if (dupCert) {
      const err = new Error('Số chứng chỉ hành nghề / thẻ ngành này đã được đăng ký bởi một tài khoản Hiệp sĩ khác.');
      err.statusCode = 409;
      err.code = 'DUPLICATE_CREDENTIAL_NUMBER';
      throw err;
    }
  }

  // 4. Kiểm tra Live Challenge Selfie (Nhóm 60 P0-A9: khóa bypass khi đã có active challenge nhưng bỏ trống mã)
  let challengeValid = false;
  const challengeFlags = [];
  const activeChallenge = existingDoc?.livenessChallenge;
  if (activeChallenge?.code) {
    if (!submittedChallengeCode || !String(submittedChallengeCode).trim()) {
      challengeValid = false;
      challengeFlags.push('MISSING_CHALLENGE_CODE');
    } else {
      const matches = String(submittedChallengeCode).trim().toUpperCase() === String(activeChallenge.code).toUpperCase();
      const notExpired = !activeChallenge.expiresAt || new Date(activeChallenge.expiresAt).getTime() >= Date.now();
      if (!matches) {
        challengeFlags.push('CHALLENGE_CODE_MISMATCH');
      } else if (!notExpired) {
        const err = new Error('Mã Live Challenge Selfie đã hết hạn 15 phút. Vui lòng tạo mã mới và chụp lại ảnh.');
        err.statusCode = 400;
        err.code = 'CHALLENGE_EXPIRED';
        throw err;
      } else {
        challengeValid = true;
      }
    }
  } else if (selfieHash) {
    challengeValid = true;
    challengeFlags.push('NO_LIVENESS_CHALLENGE_ISSUED');
  } else {
    challengeFlags.push('MISSING_LIVE_SELFIE');
  }

  return {
    nationalIdHash,
    nationalIdLast4,
    challengeValid,
    challengeFlags,
    imageHashes: {
      frontHash,
      backHash,
      selfieHash,
      credentialHash,
    },
  };
}

/**
 * KB-10: Động cơ Chấm điểm Rủi ro SOS & Chống Bẫy / Phục kích (0-100)
 */
async function evaluateSosAmbushRisk(victimDoc, incidentContext = {}) {
  const now = incidentContext.now ? new Date(incidentContext.now) : new Date();
  let score = 0;
  const signals = [];

  // 1. Tài khoản mới lập (<24h) và không có người thân đã xác thực
  if (victimDoc?.createdAt) {
    const accountAgeHours = (now.getTime() - new Date(victimDoc.createdAt).getTime()) / (3600 * 1000);
    const verifiedGuardians = (victimDoc.emergencyContacts || []).filter(
      (c) => c.verificationStatus === 'VERIFIED',
    ).length;
    if (accountAgeHours < 24 && verifiedGuardians === 0) {
      score += 22;
      signals.push('NEW_BURNER_ACCOUNT_NO_GUARDIAN');
    }
  }

  // 2. Tiền sử báo giả / Watchlist
  const strikes = Number(victimDoc?.falseAlarmStrikes || 0);
  const onWatchlist =
    victimDoc?.prankWatchlistUntil && new Date(victimDoc.prankWatchlistUntil).getTime() > now.getTime();
  if (strikes >= 2) {
    score += 45;
    signals.push('REPEAT_FALSE_ALARM_WATCHLIST');
  } else if (strikes === 1 || onWatchlist) {
    score += 30;
    signals.push('PRIOR_FALSE_ALARM_OR_WATCHLIST');
  }

  // 3. Khung giờ đêm rủi ro (22:00 - 05:00 giờ VN)
  const vnHour = (now.getUTCHours() + 7) % 24;
  const isNight = incidentContext.forceNightWindow != null
    ? Boolean(incidentContext.forceNightWindow)
    : vnHour >= 22 || vnHour < 5;
  if (isNight) {
    score += 15;
    signals.push('LATE_NIGHT_WINDOW');
  }

  // 4. Sự cố thuộc nhóm nhạy cảm an ninh
  const typeUpper = String(incidentContext.incidentType || '').toUpperCase();
  if (
    typeUpper.includes('CRIME') ||
    typeUpper.includes('STALK') ||
    typeUpper.includes('ASSAULT') ||
    typeUpper.includes('ROBBERY') ||
    typeUpper.includes('UNKNOWN_DANGER') ||
    typeUpper.includes('THREAT')
  ) {
    score += 15;
    signals.push('HIGH_RISK_SECURITY_CATEGORY');
  }

  // 5. Mock GPS hoặc nhảy tọa độ phi lý (> 10km trong < 2 phút)
  if (incidentContext.isMockedLocation) {
    score += 28;
    signals.push('MOCK_GPS_DETECTED_ON_VICTIM');
  } else if (
    victimDoc?.lastKnownLocation?.lat != null &&
    victimDoc?.lastKnownLocation?.lng != null &&
    victimDoc?.lastKnownLocation?.updatedAt &&
    incidentContext.exactLat != null &&
    incidentContext.exactLng != null
  ) {
    const dtSec = (now.getTime() - new Date(victimDoc.lastKnownLocation.updatedAt).getTime()) / 1000;
    const distKm = haversineKm(
      Number(victimDoc.lastKnownLocation.lat),
      Number(victimDoc.lastKnownLocation.lng),
      Number(incidentContext.exactLat),
      Number(incidentContext.exactLng),
    );
    if (dtSec > 0 && dtSec <= 120 && distKm > 10) {
      score += 28;
      signals.push('IMPOSSIBLE_LOCATION_JUMP');
    }
  }

  // 6. Bật-Hủy SOS lặp lại trong 60 phút (Baiting pattern)
  let recentCancelledCount = 0;
  if (victimDoc?._id) {
    const oneHourAgo = new Date(now.getTime() - 60 * 60 * 1000);
    recentCancelledCount = await RescueIncident.countDocuments({
      victimId: String(victimDoc._id),
      status: { $in: ['CANCELLED_FALSE_ALARM', 'RECONCILED_TIMEOUT'] },
      createdAt: { $gte: oneHourAgo },
    }).catch(() => 0);
    if (recentCancelledCount >= 2) {
      score += 25;
      signals.push('RAPID_SOS_BAITING_PATTERN');
    }
  }

  // 7. Mâu thuẫn sinh trắc Watch (nếu có)
  const hr = Number(incidentContext.watchHeartRateBpm || 0);
  if (
    hr > 45 &&
    hr < 72 &&
    (typeUpper.includes('ASSAULT') || typeUpper.includes('ROBBERY') || typeUpper.includes('CRIME'))
  ) {
    score += 12;
    signals.push('WATCH_CALM_HR_CONFLICT');
  }

  const hardFloorScore = Math.min(100, Math.max(0, Math.round(score)));

  // 8. Nhóm 37 (ML-5): Hybrid Safety Floor + Explainable Ambush & Fraud ML Classifier (XAI)
  // Tuyệt đối không hạ thấp ngưỡng sàn an toàn từ 7 quy tắc cứng ở trên.
  const accountAgeHours = victimDoc?.createdAt
    ? Math.max(0.5, (now.getTime() - new Date(victimDoc.createdAt).getTime()) / (3600 * 1000))
    : 720;
  const verifiedContactsCount = Array.isArray(victimDoc?.emergencyContacts)
    ? victimDoc.emergencyContacts.filter((c) => c.verificationStatus === 'VERIFIED').length
    : Number(incidentContext.verifiedContactsCount ?? 1);
  const derivedCancelRate =
    incidentContext.cancelRate30d != null
      ? Number(incidentContext.cancelRate30d)
      : Math.min(1.0, strikes * 0.25 + recentCancelledCount * 0.2 + (onWatchlist ? 0.2 : 0));
  const gpsJitterAnomaly =
    incidentContext.gpsJitterAnomaly != null
      ? Number(incidentContext.gpsJitterAnomaly)
      : signals.includes('MOCK_GPS_DETECTED_ON_VICTIM') || signals.includes('IMPOSSIBLE_LOCATION_JUMP')
        ? 0.92
        : 0.08;
  const maxVelocityKmh =
    incidentContext.maxVelocityKmh != null
      ? Number(incidentContext.maxVelocityKmh)
      : signals.includes('IMPOSSIBLE_LOCATION_JUMP')
        ? 320
        : 22;

  const mlResult = mlRuntime.inferAmbushFraudWithXai({
    accountAgeHours,
    cancelRate30d: derivedCancelRate,
    isNightWindow: isNight,
    isolatedAreaScore:
      incidentContext.isolatedAreaScore ??
      (isNight && signals.includes('HIGH_RISK_SECURITY_CATEGORY') ? 0.72 : 0.22),
    gpsJitterAnomaly,
    maxVelocityKmh,
    priorColocationFlag: Boolean(incidentContext.priorColocationFlag),
    repeatPairCount30d: Number(incidentContext.repeatPairCount30d || 0),
    textBaitingScore: Number(
      incidentContext.textBaitingScore ?? (signals.includes('WATCH_CALM_HR_CONFLICT') ? 0.55 : 0.05),
    ),
    deviceSwitchCount: Number(incidentContext.deviceSwitchCount || 0),
    avgResolveSeconds: Number(
      incidentContext.avgResolveSeconds ?? (recentCancelledCount >= 2 ? 120 : 1200),
    ),
    verifiedContactsCount,
  });

  // Chỉ cho phép ML nâng điểm lên khi xác suất rõ ràng (>= 0.45) để giữ ổn định ca sạch ban ngày,
  // và tuyệt đối không bao giờ hạ thấp hơn hardFloorScore.
  const mlContributionScore = mlResult.probability >= 0.45 ? mlResult.riskScore : 0;
  const clampedScore = Math.min(100, Math.max(hardFloorScore, mlContributionScore));
  if (mlContributionScore > hardFloorScore && mlResult.probability >= 0.6) {
    signals.push('ML5_EXPLAINABLE_FRAUD_ELEVATION');
  }

  // Đọc ngưỡng động từ TocSystemPolicy (Nhóm 39) nhưng luôn giữ sàn an toàn cứng
  let buddyThreshold = 60;
  let criticalThreshold = 80;
  try {
    const tocPolicy = require('./tocPolicyService').getActivePolicySync();
    buddyThreshold = Number(tocPolicy?.settings?.ml5BuddyPairThreshold ?? 60);
    criticalThreshold = Number(tocPolicy?.settings?.ml5AmbushCriticalThreshold ?? 80);
  } catch (_e) {
    // default fallback
  }

  let level = 'LOW';
  if (clampedScore >= criticalThreshold) level = 'AMBUSH_SUSPECT';
  else if (clampedScore >= buddyThreshold) level = 'HIGH_RISK';
  else if (clampedScore >= 35) level = 'MEDIUM';

  const enforceBuddyPair = clampedScore >= buddyThreshold;
  const blockTierBSolo = clampedScore >= buddyThreshold;
  const recommendedCheckinMinutes = clampedScore >= criticalThreshold ? 3 : 5;

  return {
    score: clampedScore,
    hardFloorScore,
    mlFraudProbability: mlResult.probability,
    mlRiskScore: mlResult.riskScore,
    mlModelVersion: mlResult.modelVersion,
    xaiTopDrivers: mlResult.topRiskDrivers,
    level,
    signals,
    enforceBuddyPair,
    blockTierBSolo,
    recommendedCheckinMinutes,
    evaluatedAt: now,
  };
}

/**
 * KB-11 (Lớp 1): Tạo & Kiểm chứng Ephemeral Handshake QR Token (HMAC-SHA256 TTL 20 phút)
 */
function generateHandshakeQrToken({ incidentId, volunteerId, handshakeCode, ttlMs = 20 * 60 * 1000 }) {
  const expiresAt = new Date(Date.now() + ttlMs);
  const expTs = expiresAt.getTime();
  const payload = `${String(incidentId)}|${String(volunteerId)}|${String(handshakeCode)}|${expTs}`;
  const sig = crypto
    .createHmac('sha256', getHeroZeroTrustSecret())
    .update(payload)
    .digest('hex')
    .slice(0, 24);
  const qrToken = `SSHS1.${expTs}.${sig}`;
  return { qrToken, qrExpiresAt: expiresAt };
}

function verifyHandshakeQrToken({ qrToken, incidentId, volunteerId, handshakeCode }) {
  const raw = String(qrToken || '').trim();
  const parts = raw.split('.');
  if (parts.length !== 3 || parts[0] !== 'SSHS1') {
    return { valid: false, reason: 'INVALID_QR_FORMAT' };
  }
  const expTs = Number(parts[1]);
  const providedSig = parts[2];
  if (!Number.isFinite(expTs) || Date.now() > expTs) {
    return { valid: false, reason: 'QR_TOKEN_EXPIRED' };
  }
  const payload = `${String(incidentId)}|${String(volunteerId)}|${String(handshakeCode)}|${expTs}`;
  const expectedSig = crypto
    .createHmac('sha256', getHeroZeroTrustSecret())
    .update(payload)
    .digest('hex')
    .slice(0, 24);
  const valid =
    providedSig.length === expectedSig.length &&
    crypto.timingSafeEqual(Buffer.from(providedSig), Buffer.from(expectedSig));
  return { valid, reason: valid ? null : 'QR_SIGNATURE_MISMATCH' };
}

/**
 * KB-11 (Lớp 2): Phát hiện Fake GPS / Teleport (> 180 km/h) của Hiệp sĩ
 */
function detectGpsSpoofing(prevLocation, nextLat, nextLng, options = {}) {
  const isMocked = Boolean(options.isMocked);
  if (isMocked) {
    return {
      isSpoofed: true,
      reason: 'ANDROID_MOCK_LOCATION_FLAG',
      computedSpeedKmh: null,
      details: 'Thiết bị Hiệp sĩ bật cờ Mock Location (giả lập GPS)',
    };
  }

  if (
    prevLocation &&
    prevLocation.lat != null &&
    prevLocation.lng != null &&
    prevLocation.updatedAt
  ) {
    const nowMs = options.nowMs || Date.now();
    const dtSec = (nowMs - new Date(prevLocation.updatedAt).getTime()) / 1000;
    const distKm = haversineKm(
      Number(prevLocation.lat),
      Number(prevLocation.lng),
      Number(nextLat),
      Number(nextLng),
    );
    const distMeters = distKm * 1000;
    if (dtSec >= 3 && distMeters > 400) {
      const speedKmh = (distKm / dtSec) * 3600;
      if (speedKmh > 180) {
        return {
          isSpoofed: true,
          reason: 'IMPOSSIBLE_TELEPORT_VELOCITY',
          computedSpeedKmh: Math.round(speedKmh),
          details: `Phát hiện dịch chuyển bất thường ${Math.round(distMeters)}m trong ${Math.round(dtSec)}s (~${Math.round(speedKmh)} km/h)`,
        };
      }
    }
  }

  return {
    isSpoofed: false,
    reason: null,
    computedSpeedKmh: null,
    details: '',
  };
}

/**
 * KB-11 (Lớp 3): Zero-Retention PII Redaction cho Hiệp sĩ sau 15 phút đóng ca
 */
function redactIncidentPiiIfExpired(mappedIncident, requesterId, options = {}) {
  if (!mappedIncident) return mappedIncident;
  const isAdmin = Boolean(options.isAdmin);
  const isVictim = requesterId && String(mappedIncident.victimId) === String(requesterId);
  if (isAdmin || isVictim) {
    return mappedIncident;
  }

  const closedStatuses = new Set([
    'RESOLVED',
    'RESOLVED_SAFE',
    'HANDED_OVER_115',
    'CANCELLED_FALSE_ALARM',
    'RECONCILED_TIMEOUT',
  ]);
  if (!closedStatuses.has(String(mappedIncident.status || ''))) {
    return mappedIncident;
  }

  const closedAt = mappedIncident.resolvedAt
    ? new Date(mappedIncident.resolvedAt).getTime()
    : null;
  const nowMs = options.nowMs || Date.now();
  const delayMs = options.redactionDelayMs != null ? Number(options.redactionDelayMs) : PII_REDACTION_DELAY_MS;

  if (!closedAt || nowMs - closedAt < delayMs) {
    return mappedIncident;
  }

  // Tự động xóa mờ toàn bộ thông tin định danh & địa chỉ chính xác nạn nhân
  const redacted = {
    ...mappedIncident,
    piiRedacted: true,
    piiRedactedReason: 'ZERO_RETENTION_15M_POST_CLOSE',
    exactLat: mappedIncident.fuzzedLat,
    exactLng: mappedIncident.fuzzedLng,
    approxAddress: '[ĐÃ XÓA MỜ ĐỊA CHỈ CHÍNH XÁC — CHÍNH SÁCH ZERO-RETENTION]',
    microLocation: null,
    emergencyAccessPass: null,
    victimTelemetry: null,
  };

  if (redacted.victim) {
    redacted.victim = {
      id: redacted.victim.id || redacted.victim._id,
      fullName: 'Nạn nhân (Đã ẩn danh hậu ca)',
      phoneNumber: null,
      phone: null,
      avatar: null,
    };
  }
  if (redacted.medicalSnapshot) {
    redacted.medicalSnapshot = {
      bloodType: redacted.medicalSnapshot.bloodType || 'UNKNOWN',
      allergies: [],
      chronicConditions: [],
      emergencyNotes: '[ĐÃ XÓA MỜ HỒ SƠ Y TẾ HẬU CA]',
    };
  }
  return redacted;
}

/**
 * KB-11 (Lớp 4): Cảnh báo Rình rập hậu ca (Post-Mission Loitering < 150m trong 24h)
 */
async function checkPostMissionLoitering(heroId, lat, lng, options = {}) {
  if (!heroId || lat == null || lng == null) return { loiteringDetected: false };

  const now = options.now ? new Date(options.now) : new Date();
  const cutoff24h = new Date(now.getTime() - 24 * 60 * 60 * 1000);
  const minAfterCloseMs = options.minAfterCloseMs != null ? Number(options.minAfterCloseMs) : 15 * 60 * 1000;

  // Bỏ qua nếu Hiệp sĩ đang có ca active khác
  const activeCount = await VolunteerResponse.countDocuments({
    volunteerId: String(heroId),
    status: { $in: ['ACCEPTED', 'EN_ROUTE', 'ARRIVED', 'ON_SCENE'] },
  });
  if (activeCount > 0) return { loiteringDetected: false };

  const recentClosedIncidents = await RescueIncident.find({
    $or: [{ assignedVolunteerId: String(heroId) }, { backupVolunteerIds: String(heroId) }],
    status: { $in: ['RESOLVED', 'RESOLVED_SAFE', 'HANDED_OVER_115'] },
    resolvedAt: { $gte: cutoff24h },
  })
    .select('_id victimId exactLat exactLng resolvedAt')
    .lean();

  for (const inc of recentClosedIncidents) {
    const elapsedSinceClose = now.getTime() - new Date(inc.resolvedAt).getTime();
    if (elapsedSinceClose < minAfterCloseMs) continue;

    const distMeters =
      haversineKm(Number(lat), Number(lng), Number(inc.exactLat), Number(inc.exactLng)) * 1000;
    if (distMeters <= 150) {
      // Ghi nhận báo cáo an toàn mức CRITICAL & cách ly tạm thời chờ TOC xác minh
      await User.findByIdAndUpdate(String(heroId), {
        $push: {
          heroAbuseReports: {
            incidentId: inc._id,
            reportedBy: 'SYSTEM_ZERO_TRUST_GUARD',
            reason: 'POST_MISSION_LOITERING',
            notes: `Phát hiện GPS Hiệp sĩ quay lại bán kính ${Math.round(distMeters)}m quanh địa điểm nạn nhân cũ sau khi ca đã đóng.`,
            severity: 'CRITICAL',
            status: 'OPEN',
            createdAt: now,
          },
          fraudRiskFlags: {
            type: 'POST_MISSION_LOITERING',
            incidentId: inc._id,
            details: `Quay lại cách hiện trường cũ ${Math.round(distMeters)}m`,
            detectedAt: now,
          },
        },
        $set: {
          heroQuarantinedUntil: new Date(now.getTime() + 24 * 60 * 60 * 1000),
          heroQuarantineReason: 'Tự động cách ly 24h do cảnh báo quay lại gần địa chỉ nạn nhân sau ca cứu hộ',
          isOnlineForRescue: false,
        },
      });

      return {
        loiteringDetected: true,
        incidentId: inc._id,
        victimId: inc.victimId,
        distanceMeters: Math.round(distMeters),
        severity: 'CRITICAL',
      };
    }
  }

  return { loiteringDetected: false };
}

/**
 * KB-07: Tường lửa 6 Luật Chống Cày Điểm & Thông Đồng (Anti-Collusion Firewall)
 */
async function auditRewardCollusion({
  incident,
  response,
  heroId,
  victimId,
  ratingIpHash = null,
  ratingDeviceFingerprint = null,
}) {
  let collusionRiskScore = 0;
  const collusionFlags = [];
  const now = new Date();
  const thirtyDaysAgo = new Date(now.getTime() - 30 * 24 * 60 * 60 * 1000);
  const oneDayAgo = new Date(now.getTime() - 24 * 60 * 60 * 1000);

  // Luật 1: Cặp Lặp (Cùng Hero - Victim >= 2 ca trong 30 ngày)
  if (victimId && heroId) {
    const repeatCount = await RescueIncident.countDocuments({
      _id: { $ne: incident?._id },
      victimId: String(victimId),
      $or: [{ assignedVolunteerId: String(heroId) }, { backupVolunteerIds: String(heroId) }],
      createdAt: { $gte: thirtyDaysAgo },
    });
    if (repeatCount >= 1) {
      collusionRiskScore += 45;
      collusionFlags.push('REPEAT_HERO_VICTIM_PAIR_30D');
    }
  }

  // Luật 2: Đóng ca siêu tốc (< 60 giây từ lúc nhận ca tới lúc đóng)
  if (response?.acceptedAt && incident?.resolvedAt) {
    const durationSec =
      (new Date(incident.resolvedAt).getTime() - new Date(response.acceptedAt).getTime()) / 1000;
    if (durationSec >= 0 && durationSec < 60) {
      collusionRiskScore += 35;
      collusionFlags.push('INSTANT_RESOLVE_UNDER_60S');
    }
  }

  // Luật 3: Đứng sẵn cùng 1 chỗ trước khi SOS (< 25m lúc điều phối)
  if (
    response?.initialDispatchDistanceMeters != null &&
    Number(response.initialDispatchDistanceMeters) < 25
  ) {
    collusionRiskScore += 30;
    collusionFlags.push('PRE_COLOCATED_UNDER_25M');
  }

  // Luật 4: Hoàn tất mà thiếu Handshake thật lẫn Break-Glass
  if (!incident?.handshake?.verified && !incident?.handshake?.breakGlassUnlocked) {
    collusionRiskScore += 25;
    collusionFlags.push('MISSING_HANDSHAKE_VERIFICATION');
  }

  // Luật 5: Trùng IP hoặc Device Fingerprint giữa nạn nhân và đánh giá/Hiệp sĩ
  if (
    ratingDeviceFingerprint &&
    incident?.victimRequestMeta?.deviceFingerprint &&
    ratingDeviceFingerprint === incident.victimRequestMeta.deviceFingerprint &&
    incident?.victimRequestMeta?.sharedHeroDeviceSuspect
  ) {
    collusionRiskScore += 60;
    collusionFlags.push('SHARED_DEVICE_FINGERPRINT');
  }
  if (ratingIpHash && incident?.victimRequestMeta?.heroIpHash && ratingIpHash === incident.victimRequestMeta.heroIpHash) {
    collusionRiskScore += 60;
    collusionFlags.push('SHARED_IP_ADDRESS_COLLUSION');
  }

  // Luật 6: Vượt trần 5 ca có thưởng trong 24h
  if (heroId) {
    const dailyMissions = await VolunteerResponse.countDocuments({
      volunteerId: String(heroId),
      status: 'COMPLETED',
      updatedAt: { $gte: oneDayAgo },
    });
    if (dailyMissions > 5) {
      collusionRiskScore += 30;
      collusionFlags.push('DAILY_REWARD_VELOCITY_CAP');
    }
  }

  const clamped = Math.min(100, collusionRiskScore);
  return {
    collusionRiskScore: clamped,
    collusionFlags,
    requiresEscrow: clamped >= 35,
  };
}

module.exports = {
  hashSensitiveIdentifier,
  computeFileSha256,
  createLivenessChallenge,
  screenKycSubmission,
  evaluateSosAmbushRisk,
  generateHandshakeQrToken,
  verifyHandshakeQrToken,
  detectGpsSpoofing,
  redactIncidentPiiIfExpired,
  checkPostMissionLoitering,
  auditRewardCollusion,
};
