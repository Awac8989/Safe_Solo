const fs = require('fs');
const path = require('path');

const MODELS_DIR = path.join(__dirname, 'models');

let cachedModels = null;

function readJsonSafe(filename) {
  const fullPath = path.join(MODELS_DIR, filename);
  if (!fs.existsSync(fullPath)) {
    return null;
  }
  return JSON.parse(fs.readFileSync(fullPath, 'utf8'));
}

function loadAllModels() {
  if (cachedModels) return cachedModels;
  cachedModels = {
    routineDrift: readJsonSafe('routine_drift_model.json'),
    dispatchEtaRanker: readJsonSafe('dispatch_eta_ranker_model.json'),
    ambushFraud: readJsonSafe('ambush_fraud_model.json'),
    benchmarkReport: readJsonSafe('ml_benchmark_report.json'),
    loadedAt: new Date().toISOString(),
  };
  return cachedModels;
}

function clampFinite(value, fallback = 0) {
  const n = Number(value);
  return Number.isFinite(n) ? n : fallback;
}

function relu(x) {
  return x > 0 ? x : 0;
}

function sigmoid(z) {
  if (z >= 35) return 1.0;
  if (z <= -35) return 0.0;
  return 1.0 / (1.0 + Math.exp(-z));
}

function denseForward(input, weightsMatrix, biasVector, applyRelu = false) {
  const outDim = biasVector.length;
  const out = new Array(outDim);
  for (let i = 0; i < outDim; i += 1) {
    let acc = biasVector[i];
    const row = weightsMatrix[i];
    for (let j = 0; j < input.length; j += 1) {
      acc += row[j] * input[j];
    }
    out[i] = applyRelu ? relu(acc) : acc;
  }
  return out;
}

/**
 * Forward pass trên MLP 2 tầng ẩn (w0 -> ReLU -> w1 -> ReLU -> w2).
 * Chuẩn hóa StandardScaler đã được gấp (fold) trực tiếp vào w0/b0 lúc xuất model từ Python.
 */
function mlpForward(rawFeatures, weights, mode = 'binary') {
  const h1 = denseForward(rawFeatures, weights.w0, weights.b0, true);
  const h2 = denseForward(h1, weights.w1, weights.b1, true);
  const out = denseForward(h2, weights.w2, weights.b2, false);

  if (mode === 'regression') {
    return out[0];
  }
  if (mode === 'softmax') {
    const maxLogit = Math.max(...out);
    const exps = out.map((v) => Math.exp(v - maxLogit));
    const sum = exps.reduce((a, b) => a + b, 0) || 1;
    return exps.map((v) => v / sum);
  }
  return sigmoid(out[0]);
}

function computeLinearXaiAttributions(rawFeatures, xaiConfig, featureNames, labelsViMap = {}) {
  if (!xaiConfig || !Array.isArray(xaiConfig.linearCoef)) {
    return [];
  }
  const { scalerMean = [], scalerScale = [], linearCoef = [] } = xaiConfig;
  const items = [];
  for (let i = 0; i < featureNames.length; i += 1) {
    const name = featureNames[i];
    const val = clampFinite(rawFeatures[i], 0);
    const mean = clampFinite(scalerMean[i], 0);
    const scale = Math.abs(clampFinite(scalerScale[i], 1)) < 1e-6 ? 1 : clampFinite(scalerScale[i], 1);
    const coef = clampFinite(linearCoef[i], 0);
    const z = (val - mean) / scale;
    const contribution = z * coef;
    items.push({
      feature: name,
      labelVi: labelsViMap[name] || name,
      value: Number(val.toFixed(3)),
      contribution: Number(contribution.toFixed(4)),
      direction: contribution >= 0 ? 'INCREASES_RISK' : 'DECREASES_RISK',
    });
  }
  return items.sort((a, b) => b.contribution - a.contribution);
}

// ===== ML-3: K-Means Persona Clustering + 7-Day Wellness Drift Classifier =====
const DRIFT_LABELS_VI = {
  checkinDelayTrendMin: 'Mấy hôm nay bạn điểm danh muộn hơn thường lệ',
  missedCheckins7d: 'Bạn có bỏ lỡ vài lần báo bình an trong tuần qua',
  medAdherenceRate7d: 'Bạn có quên uống một số cữ thuốc trong tuần',
  stepsRatioVsBaseline: 'Số bước đi lại hàng ngày giảm so với thói quen bình thường',
  restingHrShiftBpm: 'Nhịp tim lúc nghỉ thay đổi khác so với mọi ngày',
  spo2Min7d: 'Chỉ số oxy máu đo được có lúc xuống thấp hơn bình thường',
  nocturnalWakeupsAvg: 'Giấc ngủ ban đêm bị gián đoạn nhiều hơn mọi khi',
  sleepHoursDelta: 'Thời lượng ngủ ít hơn so với thói quen bình thường',
  ageRiskBucket: 'Cần quan tâm sát sao hơn theo nhóm tuổi',
  chronicConditionCount: 'Có bệnh nền cần theo dõi đều đặn hàng ngày',
};

function inferPersonaCluster(input = {}) {
  const models = loadAllModels();
  const clustering = models.routineDrift?.clustering;
  if (!clustering) {
    return {
      clusterId: 0,
      code: 'OFFICE_STANDARD',
      labelVi: 'Nhịp sinh hoạt tiêu chuẩn',
      recommendedCheckinTimes: ['08:30', '21:30'],
      recommendedQuietHours: ['23:00', '06:30'],
      distanceToCentroid: 0,
      modelVersion: 'fallback',
    };
  }

  const raw = [
    clampFinite(input.avgWakeHour, 6.8),
    clampFinite(input.avgSleepHour, 22.5),
    clampFinite(input.nightActivityRatio, 0.12),
    clampFinite(input.dailyStepsNorm, 0.65),
    clampFinite(input.medCountPerDay, 1.0),
  ];

  const scaled = raw.map((val, i) => {
    const scale = clustering.scalerScale[i] || 1;
    return (val - clustering.scalerMean[i]) / scale;
  });

  let bestPersona = clustering.personas[0];
  let bestDist = Infinity;
  for (const persona of clustering.personas) {
    let sq = 0;
    for (let i = 0; i < scaled.length; i += 1) {
      const diff = scaled[i] - persona.centroidScaled[i];
      sq += diff * diff;
    }
    const dist = Math.sqrt(sq);
    if (dist < bestDist) {
      bestDist = dist;
      bestPersona = persona;
    }
  }

  return {
    clusterId: bestPersona.clusterId,
    code: bestPersona.code,
    labelVi: bestPersona.labelVi,
    recommendedCheckinTimes: bestPersona.recommendedCheckinTimes,
    recommendedQuietHours: bestPersona.recommendedQuietHours,
    distanceToCentroid: Number(bestDist.toFixed(3)),
    modelVersion: models.routineDrift.modelVersion,
  };
}

function inferRoutineDrift(input = {}) {
  const models = loadAllModels();
  const drift = models.routineDrift?.driftClassifier;
  const startedNs = process.hrtime.bigint();

  if (!drift || !drift.weights) {
    return {
      riskProbability: 0.1,
      riskLevel: 'STABLE',
      topDrivers: [],
      modelVersion: 'fallback',
      latencyMs: 0,
    };
  }

  const raw = [
    clampFinite(input.checkinDelayTrendMin, 0),
    clampFinite(input.missedCheckins7d, 0),
    clampFinite(input.medAdherenceRate7d, 0.92),
    clampFinite(input.stepsRatioVsBaseline, 0.95),
    clampFinite(input.restingHrShiftBpm, 0),
    clampFinite(input.spo2Min7d, 97.5),
    clampFinite(input.nocturnalWakeupsAvg, 0.6),
    clampFinite(input.sleepHoursDelta, 0),
    clampFinite(input.ageRiskBucket, 0.25),
    clampFinite(input.chronicConditionCount, 0),
  ];

  const prob = mlpForward(raw, drift.weights, 'binary');
  const attributions = computeLinearXaiAttributions(
    raw,
    drift.xaiProxy,
    drift.features,
    DRIFT_LABELS_VI,
  );
  const topDrivers = attributions.filter((a) => a.contribution > 0.15).slice(0, 3);
  const elapsedMs = Number(process.hrtime.bigint() - startedNs) / 1e6;

  let attentionThreshold = 0.65;
  let watchThreshold = 0.35;
  try {
    const tocPolicy = require('../services/tocPolicyService').getActivePolicySync();
    attentionThreshold = Number(tocPolicy?.settings?.ml3AttentionThreshold ?? 0.65);
    watchThreshold = Number(tocPolicy?.settings?.ml3WatchThreshold ?? 0.35);
  } catch (_e) {
    // default fallback
  }

  let riskLevel = 'STABLE';
  if (prob >= attentionThreshold) riskLevel = 'ATTENTION';
  else if (prob >= watchThreshold) riskLevel = 'WATCH';

  return {
    riskProbability: Number(prob.toFixed(4)),
    riskLevel,
    topDrivers,
    modelVersion: models.routineDrift.modelVersion,
    latencyMs: Number(elapsedMs.toFixed(3)),
  };
}

// ===== ML-4: Smart Hero Dispatch ETA Regressor + Acceptance Ranker =====
function inferDispatchEta(input = {}) {
  const models = loadAllModels();
  const etaModel = models.dispatchEtaRanker?.etaRegressor;
  const distKm = Math.max(0.05, clampFinite(input.haversineKm, 1.0));
  const vehicle = String(input.vehicleType || 'MOTORBIKE').toUpperCase();
  const isWalk = vehicle === 'WALK' || vehicle === 'FOOT' ? 1 : 0;
  const isCar = vehicle === 'CAR' || vehicle === 'AMBULANCE' ? 1 : 0;
  const isMotorbike = !isWalk && !isCar ? 1 : 0;

  const hour = clampFinite(input.hourOfDay, (new Date().getUTCHours() + 7) % 24);
  const angle = (2 * Math.PI * (hour % 24)) / 24;
  const isRushHour =
    input.isRushHour != null
      ? Number(Boolean(input.isRushHour))
      : (hour >= 7 && hour <= 9) || (hour >= 17 && hour <= 19)
        ? 1
        : 0;
  const isRainOrFloodNearby = Number(Boolean(input.isRainOrFloodNearby));
  const urbanDensityFactor = clampFinite(input.urbanDensityFactor, 0.65);
  const defaultSpeed = isWalk ? 4.8 : isCar ? 24.0 : 28.0;
  const heroAvgSpeedKmh = clampFinite(input.heroAvgSpeedKmh, defaultSpeed);

  if (!etaModel || !etaModel.weights) {
    const fallbackEta = Math.max(1.5, (distKm / Math.max(4, heroAvgSpeedKmh)) * 60 + 1.5);
    return {
      predictedEtaMin: Number(fallbackEta.toFixed(1)),
      modelVersion: 'fallback',
    };
  }

  const raw = [
    distKm,
    isWalk,
    isMotorbike,
    isCar,
    Math.sin(angle),
    Math.cos(angle),
    isRushHour,
    isRainOrFloodNearby,
    urbanDensityFactor,
    heroAvgSpeedKmh,
  ];
  const rawPred = mlpForward(raw, etaModel.weights, 'regression');
  const clampedEta = Math.max(1.2, Math.min(60.0, rawPred));

  return {
    predictedEtaMin: Number(clampedEta.toFixed(1)),
    modelVersion: models.dispatchEtaRanker.modelVersion,
  };
}

function inferHeroAcceptProb(input = {}) {
  const models = loadAllModels();
  const ranker = models.dispatchEtaRanker?.acceptanceRanker;
  if (!ranker || !ranker.weights) {
    return {
      acceptProbability: 0.5,
      modelVersion: 'fallback',
    };
  }

  const raw = [
    clampFinite(input.predictedEtaMin, 6.0),
    clampFinite(input.distanceKm, 1.5),
    clampFinite(input.acceptRate30d, 0.72),
    clampFinite(input.lastActiveMinutesAgo, 3.0),
    clampFinite(input.trackMatchScore, 0.7),
    clampFinite(input.nightActivityRatio, 0.3),
    clampFinite(input.missionsTodayFatigue, 0),
    clampFinite(input.trustScore360, 82),
    clampFinite(input.equipmentMatchScore, 0.7),
  ];
  const prob = mlpForward(raw, ranker.weights, 'binary');
  return {
    acceptProbability: Number(prob.toFixed(4)),
    modelVersion: models.dispatchEtaRanker.modelVersion,
  };
}

// ===== ML-5: Explainable Ambush & Fake-SOS Fraud Classifier =====
const AMBUSH_LABELS_VI = {
  accountAgeHours: 'Tài khoản mới tạo chưa có lịch sử tin cậy',
  cancelRate30d: 'Tỷ lệ bật rồi hủy SOS trong 30 ngày rất cao',
  isNightWindow: 'Phát SOS trong khung giờ đêm khuya rủi ro (22h–05h)',
  isolatedAreaScore: 'Vị trí thuộc khu vực vắng người / thiếu ánh sáng',
  gpsJitterAnomaly: 'Tín hiệu GPS biến động bất thường / nghi giả lập',
  maxVelocityKmh: 'Tốc độ di chuyển GPS nhảy vọt bất hợp lý',
  priorColocationFlag: 'Từng có dấu hiệu trùng vị trí bất thường với tài khoản khác',
  repeatPairCount30d: 'Lặp lại tương tác SOS nhiều lần trong 30 ngày (nghi cày thưởng/bẫy)',
  textBaitingScore: 'Nội dung mô tả có dấu hiệu dụ dẫn / bất nhất',
  deviceSwitchCount: 'Thay đổi nhiều thiết bị đăng nhập trong thời gian ngắn',
  avgResolveSeconds: 'Thời gian kết thúc ca trước quá ngắn bất thường',
  verifiedContactsCount: 'Chưa liên kết người thân tin cậy',
};

function inferAmbushFraudWithXai(input = {}) {
  const models = loadAllModels();
  const fraudModel = models.ambushFraud;
  const startedNs = process.hrtime.bigint();

  if (!fraudModel || !fraudModel.weights) {
    return {
      probability: 0.05,
      riskScore: 5,
      topRiskDrivers: [],
      modelVersion: 'fallback',
      latencyMs: 0,
    };
  }

  const raw = [
    clampFinite(input.accountAgeHours, 720),
    clampFinite(input.cancelRate30d, 0.08),
    Number(Boolean(input.isNightWindow)),
    clampFinite(input.isolatedAreaScore, 0.25),
    clampFinite(input.gpsJitterAnomaly, 0.1),
    clampFinite(input.maxVelocityKmh, 20),
    Number(Boolean(input.priorColocationFlag)),
    clampFinite(input.repeatPairCount30d, 0),
    clampFinite(input.textBaitingScore, 0.05),
    clampFinite(input.deviceSwitchCount, 0),
    clampFinite(input.avgResolveSeconds, 1200),
    clampFinite(input.verifiedContactsCount, 2),
  ];

  const prob = mlpForward(raw, fraudModel.weights, 'binary');
  const attributions = computeLinearXaiAttributions(
    raw,
    fraudModel.xaiAttribution,
    fraudModel.features,
    AMBUSH_LABELS_VI,
  );
  const topRiskDrivers = attributions.filter((a) => a.contribution > 0.12).slice(0, 3);
  const elapsedMs = Number(process.hrtime.bigint() - startedNs) / 1e6;

  return {
    probability: Number(prob.toFixed(4)),
    riskScore: Math.min(100, Math.max(0, Math.round(prob * 100))),
    topRiskDrivers,
    allAttributions: attributions.slice(0, 6),
    modelVersion: fraudModel.modelVersion,
    latencyMs: Number(elapsedMs.toFixed(3)),
  };
}

function getMlBenchmarkRegistry() {
  const models = loadAllModels();
  return {
    loadedAt: models.loadedAt,
    runtimeStatus: {
      ml3RoutineDriftLoaded: Boolean(models.routineDrift?.driftClassifier?.weights),
      ml4DispatchEtaLoaded: Boolean(models.dispatchEtaRanker?.etaRegressor?.weights),
      ml4DispatchRankerLoaded: Boolean(models.dispatchEtaRanker?.acceptanceRanker?.weights),
      ml5AmbushFraudLoaded: Boolean(models.ambushFraud?.weights),
      benchmarkReportLoaded: Boolean(models.benchmarkReport),
    },
    benchmarkReport: models.benchmarkReport,
  };
}

module.exports = {
  loadAllModels,
  mlpForward,
  computeLinearXaiAttributions,
  inferPersonaCluster,
  inferRoutineDrift,
  inferDispatchEta,
  inferHeroAcceptProb,
  inferAmbushFraudWithXai,
  getMlBenchmarkRegistry,
};
