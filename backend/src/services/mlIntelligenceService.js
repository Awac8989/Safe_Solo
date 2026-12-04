const User = require('../models/User');
const CheckInHistory = require('../models/CheckInHistory');
const DeviceSignal = require('../models/DeviceSignal');
const MedicalProfile = require('../models/MedicalProfile');
const mlRuntime = require('../ml/mlRuntime');
const mlDataOpsService = require('./mlDataOpsService');

function parseBirthYearToAgeBucket(birthYear) {
  const yr = Number(birthYear);
  if (!Number.isFinite(yr) || yr < 1900 || yr > 2025) return 0.25;
  const age = new Date().getFullYear() - yr;
  if (age >= 65) return 1.0;
  if (age >= 50) return 0.6;
  return 0.2;
}

/**
 * Xây dựng thông điệp 100% tiếng Việt thân thiện, ZERO thuật ngữ kỹ thuật (không dùng MLP, K-Means, Z-Score...)
 * để hiển thị trực tiếp cho người dùng sống một mình trên Mobile Home.
 */
function buildFriendlyWellnessCopy(driftResult, persona) {
  const drivers = driftResult.topDrivers || [];
  const driverTexts = drivers.map((d) => d.labelVi).filter(Boolean);

  if (driftResult.riskLevel === 'ATTENTION') {
    const primaryReason =
      driverTexts.length >= 2
        ? `${driverTexts[0]} và ${driverTexts[1].toLowerCase()}.`
        : driverTexts[0]
          ? `${driverTexts[0]}.`
          : 'Nhịp sinh hoạt mấy hôm nay có dấu hiệu mệt mỏi hơn bình thường.';
    return {
      friendlyTitle: 'Nhắc nhẹ chăm sóc sức khỏe hôm nay',
      friendlyMessage: `${primaryReason} Bạn nhớ nghỉ ngơi đầy đủ, kiểm tra lại thuốc và giữ liên lạc với người thân nhé.`,
      friendlyActions: [
        { id: 'OPEN_MEDICATION', label: 'Xem tủ thuốc' },
        { id: 'CHECK_IN_NOW', label: 'Báo bình an ngay' },
      ],
    };
  }

  if (driftResult.riskLevel === 'WATCH') {
    const primaryReason =
      driverTexts[0] ||
      'Thói quen sinh hoạt vài ngày gần đây hơi thay đổi so với nhịp bình thường của bạn.';
    return {
      friendlyTitle: 'Gợi ý nhỏ cho nhịp sinh hoạt của bạn',
      friendlyMessage: `${primaryReason}. SafeSolo gợi ý nhắc điểm danh vào ${persona.recommendedCheckinTimes.join(' & ')} cho thuận tiện hơn nhé.`,
      friendlyActions: [
        { id: 'OPEN_SCHEDULE', label: 'Xem giờ nhắc' },
        { id: 'OPEN_MEDICATION', label: 'Kiểm tra tủ thuốc' },
      ],
    };
  }

  return {
    friendlyTitle: 'Nhịp sinh hoạt tuần này rất ổn định',
    friendlyMessage: `Bạn đang duy trì tốt thói quen hàng ngày (${persona.labelVi.toLowerCase()}). Tiếp tục giữ gìn sức khỏe nhé!`,
    friendlyActions: [{ id: 'OPEN_SCHEDULE', label: 'Lịch nhắc của bạn' }],
  };
}

/**
 * Dự đoán cụm nhịp sinh hoạt (K-Means) & rủi ro suy giảm sức khỏe thầm lặng 7 ngày (ML-3)
 * cho 1 người dùng. Hỗ trợ featureOverrides để test/simulate trực tiếp không phụ thuộc DB.
 */
async function predictSoloWellnessDriftForUser(userOrId, options = {}) {
  const overrides = options.featureOverrides || null;
  let userDoc = null;
  if (typeof userOrId === 'string') {
    userDoc = await User.findById(userOrId).lean().catch(() => null);
  } else if (userOrId && typeof userOrId === 'object') {
    userDoc = userOrId;
  }

  const userId = userDoc?._id ? String(userDoc._id) : typeof userOrId === 'string' ? userOrId : 'unknown';

  let clusterFeatures = {};
  let driftFeatures = {};

  if (overrides) {
    clusterFeatures = overrides.clusterFeatures || {};
    driftFeatures = overrides.driftFeatures || {};
  } else {
    const sevenDaysAgo = new Date(Date.now() - 7 * 24 * 60 * 60 * 1000);
    const [checkins, signals, medProfile] = await Promise.all([
      CheckInHistory.find({ userId, checkinTime: { $gte: sevenDaysAgo } })
        .sort({ checkinTime: -1 })
        .limit(60)
        .lean()
        .catch(() => []),
      DeviceSignal.find({ userId, createdAt: { $gte: sevenDaysAgo } })
        .sort({ createdAt: -1 })
        .limit(60)
        .lean()
        .catch(() => []),
      MedicalProfile.findOne({ userId }).lean().catch(() => null),
    ]);

    const vnHours = checkins.map((c) => ((new Date(c.checkinTime).getUTCHours() + 7) % 24));
    const nightCount = vnHours.filter((h) => h >= 22 || h < 5).length;
    const nightRatio = vnHours.length > 0 ? nightCount / vnHours.length : 0.1;

    const meds = Array.isArray(userDoc?.dailyMedications) ? userDoc.dailyMedications : [];
    const activeMeds = meds.filter((m) => m && m.enabled !== false);
    const takenCount = activeMeds.filter((m) => Boolean(m.takenToday)).length;
    const medAdherenceRate7d = activeMeds.length > 0 ? Math.max(0.2, takenCount / activeMeds.length) : 0.95;

    const stepsToday = Number(userDoc?.dailyStepsCount || 0);
    const stepsGoal = Math.max(1000, Number(userDoc?.dailyStepsGoal || 5000));
    const dailyStepsNorm = Math.min(1.0, Math.max(0.05, stepsToday > 0 ? stepsToday / stepsGoal : 0.65));
    const stepsRatioVsBaseline = stepsToday > 0 ? Math.min(1.4, Math.max(0.25, stepsToday / (stepsGoal * 0.75))) : 0.92;

    // Phân tích tín hiệu sinh trắc từ đồng hồ/thiết bị nếu có
    let spo2Min7d = 97.5;
    let restingHrShiftBpm = 0.0;
    let nocturnalWakeupsAvg = 0.6;
    const hrValues = [];
    for (const sig of signals) {
      const p = sig.payload || {};
      const spo2 = Number(p.spo2 ?? p.currentSpo2 ?? p.oxygenSaturation);
      if (Number.isFinite(spo2) && spo2 >= 70 && spo2 <= 100) {
        spo2Min7d = Math.min(spo2Min7d, spo2);
      }
      const hr = Number(p.heartRate ?? p.currentHr ?? p.bpm);
      if (Number.isFinite(hr) && hr >= 40 && hr <= 180) {
        hrValues.push(hr);
      }
      if (sig.signalType === 'NIGHT_WAKEUP' || sig.signalType === 'SLEEP_DISTURBANCE') {
        nocturnalWakeupsAvg += 0.35;
      }
    }
    if (hrValues.length >= 2) {
      const baselineHr = Number(userDoc?.baselineHeartRate || 72);
      const avgHr = hrValues.reduce((a, b) => a + b, 0) / hrValues.length;
      restingHrShiftBpm = Math.max(-10, Math.min(25, avgHr - baselineHr));
    }

    const expectedCheckins7d = Math.max(1, Number(userDoc?.checkinFrequencyHours ? (7 * 24) / userDoc.checkinFrequencyHours : 7));
    const missedCheckins7d =
      checkins.length === 0 && userDoc?.lastCheckInAt
        ? Math.min(5, Math.max(0, Math.floor((Date.now() - new Date(userDoc.lastCheckInAt).getTime()) / (24 * 3600 * 1000)) - 1))
        : Math.max(0, Math.min(5, Math.round(expectedCheckins7d - checkins.length) > 3 ? 2 : 0));

    const checkinDelayTrendMin =
      userDoc?.status === 'OVERDUE' || userDoc?.status === 'EMERGENCY'
        ? 45
        : missedCheckins7d >= 2
          ? 28
          : 4;

    const conditions = Array.isArray(medProfile?.medicalConditions)
      ? medProfile.medicalConditions.filter(Boolean)
      : medProfile?.conditions
        ? String(medProfile.conditions).split(',').filter((s) => s.trim())
        : [];

    const ageRiskBucket = parseBirthYearToAgeBucket(medProfile?.birthYear);

    clusterFeatures = {
      avgWakeHour: nightRatio > 0.45 ? 10.2 : ageRiskBucket >= 1.0 ? 5.8 : 6.6,
      avgSleepHour: nightRatio > 0.45 ? 2.0 : ageRiskBucket >= 1.0 ? 20.8 : 22.3,
      nightActivityRatio: nightRatio,
      dailyStepsNorm,
      medCountPerDay: activeMeds.length,
    };

    driftFeatures = {
      checkinDelayTrendMin,
      missedCheckins7d,
      medAdherenceRate7d,
      stepsRatioVsBaseline,
      restingHrShiftBpm,
      spo2Min7d,
      nocturnalWakeupsAvg: Math.min(5, nocturnalWakeupsAvg),
      sleepHoursDelta: nocturnalWakeupsAvg > 1.8 ? -1.4 : -0.1,
      ageRiskBucket,
      chronicConditionCount: Math.min(5, conditions.length),
    };
  }

  const persona = mlRuntime.inferPersonaCluster(clusterFeatures);
  const driftResult = mlRuntime.inferRoutineDrift(driftFeatures);
  const friendlyCopy = buildFriendlyWellnessCopy(driftResult, persona);

  // Nhóm 38: Ghi nhận không chặn luồng vào kho MlTelemetryRecord (Feature Store)
  if (!options.skipTelemetry && userId && userId !== 'unknown') {
    mlDataOpsService.recordBackendInferenceSafe({
      modelId: 'ML3_WELLNESS_DRIFT',
      modelVersion: driftResult.modelVersion,
      sourceRuntime: 'SERVER_NODE_ML',
      entityType: 'USER',
      entityId: userId,
      userId,
      subjectName: userDoc?.fullName || '',
      rawFeatureSummary: driftFeatures,
      predictedLabel: driftResult.riskLevel,
      predictedScore: driftResult.riskProbability,
      xaiTopDrivers: driftResult.topDrivers,
      latencyMs: driftResult.latencyMs,
    });
  }

  return {
    userId,
    fullName: userDoc?.fullName || null,
    riskProbability: driftResult.riskProbability,
    riskPercent: Math.round(driftResult.riskProbability * 100),
    riskLevel: driftResult.riskLevel,
    friendlyTitle: friendlyCopy.friendlyTitle,
    friendlyMessage: friendlyCopy.friendlyMessage,
    friendlyActions: friendlyCopy.friendlyActions,
    personaCluster: {
      code: persona.code,
      labelVi: persona.labelVi,
      recommendedCheckinTimes: persona.recommendedCheckinTimes,
      recommendedQuietHours: persona.recommendedQuietHours,
    },
    topSignals: driftResult.topDrivers,
    modelVersion: driftResult.modelVersion,
    latencyMs: driftResult.latencyMs,
    evaluatedAt: new Date().toISOString(),
  };
}

/**
 * Danh sách Early Warning Watchlist cho Web Admin TOC:
 * Quét các người dùng sống một mình đang hoạt động và xếp hạng top người dùng có dấu hiệu suy giảm sức khỏe/thói quen 7 ngày.
 */
async function getEarlyWarningWatchlist(limit = 20) {
  const safeLimit = Math.min(50, Math.max(1, Number(limit) || 20));
  const users = await User.find({
    isActive: { $ne: false },
  })
    .select(
      '_id fullName phoneNumber status lastCheckInAt dailyMedications dailyStepsCount dailyStepsGoal baselineHeartRate checkinFrequencyHours',
    )
    .sort({ updatedAt: -1 })
    .limit(60)
    .lean()
    .catch(() => []);

  const evaluated = await Promise.all(
    users.map(async (u) => {
      const insight = await predictSoloWellnessDriftForUser(u);
      return {
        userId: String(u._id),
        fullName: u.fullName || 'Người dùng SafeSolo',
        phoneMasked: u.phoneNumber
          ? `${String(u.phoneNumber).slice(0, 3)}****${String(u.phoneNumber).slice(-3)}`
          : null,
        accountStatus: u.status || 'SAFE',
        riskProbability: insight.riskProbability,
        riskPercent: insight.riskPercent,
        riskLevel: insight.riskLevel,
        personaLabelVi: insight.personaCluster.labelVi,
        personaCode: insight.personaCluster.code,
        friendlySummary: insight.friendlyMessage,
        topSignals: insight.topSignals,
        evaluatedAt: insight.evaluatedAt,
      };
    }),
  );

  evaluated.sort((a, b) => b.riskProbability - a.riskProbability);
  const attentionCount = evaluated.filter((x) => x.riskLevel === 'ATTENTION').length;
  const watchCount = evaluated.filter((x) => x.riskLevel === 'WATCH').length;

  return {
    scannedUsers: evaluated.length,
    attentionCount,
    watchCount,
    stableCount: evaluated.length - attentionCount - watchCount,
    watchlist: evaluated.slice(0, safeLimit),
    generatedAt: new Date().toISOString(),
  };
}

/**
 * ML-4: Dự đoán ETA thực tế + Xác suất Hiệp sĩ nhận & hoàn thành ca an toàn -> xếp hạng ứng viên.
 * Tuyệt đối KHÔNG vượt qua khóa cứng Scope-of-Practice / Buddy-Pair (đã lọc trước khi gọi hàm này).
 */
function scoreHeroCandidateWithMl(candidate, incidentContext = {}) {
  const distanceKm = Math.max(0.05, Number(candidate.distanceKm || 1.0));
  const vehicleType = String(candidate.heroVehicleType || candidate.vehicleType || 'MOTORBIKE').toUpperCase();
  const vnHour =
    incidentContext.hourOfDay != null
      ? Number(incidentContext.hourOfDay)
      : (new Date().getUTCHours() + 7) % 24;

  const etaRes = mlRuntime.inferDispatchEta({
    haversineKm: distanceKm,
    vehicleType,
    hourOfDay: vnHour,
    isRushHour: incidentContext.isRushHour,
    isRainOrFloodNearby: Boolean(incidentContext.isRainOrFloodNearby),
    urbanDensityFactor: incidentContext.urbanDensityFactor ?? 0.65,
    heroAvgSpeedKmh: candidate.heroAvgSpeedKmh,
  });

  const acceptRate30d =
    candidate.acceptRate30d != null
      ? Number(candidate.acceptRate30d)
      : Math.min(0.95, Math.max(0.45, 0.55 + Number(candidate.rescuesCount || 0) * 0.04));

  const lastActiveMinutesAgo =
    candidate.lastActiveMinutesAgo != null
      ? Number(candidate.lastActiveMinutesAgo)
      : candidate.lastKnownLocation?.updatedAt
        ? Math.max(0, (Date.now() - new Date(candidate.lastKnownLocation.updatedAt).getTime()) / 60000)
        : 2.5;

  const trackMatchScore =
    candidate.trackMatchScore != null
      ? Number(candidate.trackMatchScore)
      : Math.min(1.0, Math.max(0.25, (Number(candidate.skillMatchScore || 75) + Number(candidate.professionBonus || 0)) / 120));

  const equipmentMatchScore =
    candidate.equipmentMatchScore != null
      ? Number(candidate.equipmentMatchScore)
      : Math.min(1.0, Math.max(0.2, Number(candidate.equipmentScore || 65) / 100));

  const trustScore360 = Math.min(100, Math.max(0, Number(candidate.trustScore ?? candidate.trustScore360 ?? 78)));
  const nightActivityRatio =
    candidate.nightActivityRatio != null
      ? Number(candidate.nightActivityRatio)
      : vnHour >= 22 || vnHour < 5
        ? 0.45
        : 0.25;
  const missionsTodayFatigue = Math.max(0, Number(candidate.missionsTodayFatigue || 0));

  const rankRes = mlRuntime.inferHeroAcceptProb({
    predictedEtaMin: etaRes.predictedEtaMin,
    distanceKm,
    acceptRate30d,
    lastActiveMinutesAgo,
    trackMatchScore,
    nightActivityRatio,
    missionsTodayFatigue,
    trustScore360,
    equipmentMatchScore,
  });

  // Kết hợp tốc độ tiếp cận thực tế (ETA ngắn) + xác suất nhận ca thành công + khớp chuyên môn
  const etaSpeedScore = Math.max(0, Math.min(100, 100 - etaRes.predictedEtaMin * 4.2));
  const acceptScore = rankRes.acceptProbability * 100;
  const mlDispatchScore = Math.min(
    100,
    Math.max(
      1,
      Math.round(
        acceptScore * 0.48 +
          etaSpeedScore * 0.30 +
          trackMatchScore * 100 * 0.14 +
          (trustScore360 / 100) * 100 * 0.08,
      ),
    ),
  );

  const reasonParts = [`Dự kiến đến trong ~${etaRes.predictedEtaMin} phút`];
  if (rankRes.acceptProbability >= 0.65) {
    reasonParts.push('sẵn sàng nhận ca rất cao');
  } else if (rankRes.acceptProbability >= 0.4) {
    reasonParts.push('phù hợp điều phối');
  }
  if (trackMatchScore >= 0.8) {
    reasonParts.push('đúng chuyên môn sự cố');
  }

  return {
    predictedEtaMin: etaRes.predictedEtaMin,
    acceptProbability: rankRes.acceptProbability,
    mlDispatchScore,
    dispatchReasonVi: reasonParts.join(' · '),
    mlModelVersion: etaRes.modelVersion,
  };
}

function rankHeroCandidatesWithMl(candidates = [], incidentContext = {}) {
  return candidates
    .map((candidate) => {
      const mlEval = scoreHeroCandidateWithMl(candidate, incidentContext);
      return {
        ...candidate,
        ...mlEval,
      };
    })
    .sort((a, b) => b.mlDispatchScore - a.mlDispatchScore || a.predictedEtaMin - b.predictedEtaMin);
}

function scoreAmbushFraudWithXai(featureInput = {}) {
  return mlRuntime.inferAmbushFraudWithXai(featureInput);
}

function getMlRegistrySummary() {
  return mlRuntime.getMlBenchmarkRegistry();
}

module.exports = {
  predictSoloWellnessDriftForUser,
  getEarlyWarningWatchlist,
  scoreHeroCandidateWithMl,
  rankHeroCandidatesWithMl,
  scoreAmbushFraudWithXai,
  getMlRegistrySummary,
};
