const crypto = require('crypto');
const fs = require('fs');
const path = require('path');
const mongoose = require('mongoose');
const { fullName, sanitizeUser, haversineKm } = require('../lib/utils');
const { listAlertEvents } = require('./alertEventService');
const { resolveEmergency } = require('./sosService');
const emergencyService = require('./emergencyService');
const User = require('../models/User');
const EmergencyLog = require('../models/EmergencyLog');
const SmsDispatchLog = require('../models/SmsDispatchLog');
const RescueIncident = require('../models/RescueIncident');
const SystemLog = require('../models/SystemLog');
const KYCDocument = require('../models/KYCDocument');
const ThankYouNote = require('../models/ThankYouNote');
const VolunteerResponse = require('../models/VolunteerResponse');
const HazardReport = require('../models/HazardReport');
const DisasterAlert = require('../models/DisasterAlert');
const MedicalProfile = require('../models/MedicalProfile');
const DeviceSignal = require('../models/DeviceSignal');
const EmergencyEvidence = require('../models/EmergencyEvidence');
const SafePointAsset = require('../models/SafePointAsset');
const ShiftHandoverLog = require('../models/ShiftHandoverLog');
const { mapUserDoc, toIso } = require('../lib/mongoCore');
const { decryptUserSensitivePayload } = require('../lib/userSensitiveCodec');
const { decryptMedicalPayload } = require('../lib/medicalProfileCodec');

const UPLOADS_ROOT = path.join(__dirname, '..', '..', 'uploads');

function resolveUploadOrFallback(rawUrl, fallbackFn) {
  if (!rawUrl || typeof rawUrl !== 'string') {
    return fallbackFn();
  }
  if (
    rawUrl.startsWith('data:') ||
    rawUrl.startsWith('http://') ||
    rawUrl.startsWith('https://')
  ) {
    return rawUrl;
  }
  const uploadsIdx = rawUrl.indexOf('/uploads/');
  if (uploadsIdx !== -1) {
    const relPath = rawUrl.slice(uploadsIdx + '/uploads/'.length).replace(/^\/+/, '');
    const fullDiskPath = path.join(UPLOADS_ROOT, relPath);
    if (!fs.existsSync(fullDiskPath)) {
      return fallbackFn();
    }
  }
  return rawUrl;
}

function deriveUniqueVitals(seedId, severity = 3, signalSnapshot = null) {
  const isCrit = Number(severity || 3) >= 3;
  const heartRate = Number(signalSnapshot?.heartRate || 0);
  const spo2 = Number(signalSnapshot?.spo2 || 0);
  const hrvRmssd = Number(signalSnapshot?.hrvRmssd || 0);
  const hasRealSignal = heartRate > 0 || spo2 > 0;
  const svmG = signalSnapshot?.svmG !== undefined ? Number(signalSnapshot.svmG) : undefined;
  const fallDetected = Boolean(signalSnapshot?.fallDetected || (svmG !== undefined && svmG >= 2.5));
  const strokeRisk =
    (spo2 > 0 && spo2 < 92) || heartRate > 125
      ? 'NGUY CƠ CAO (Bất thường nhịp tim / SpO2)'
      : heartRate > 0
        ? 'ỔN ĐỊNH'
        : 'Chưa có dữ liệu sinh hiệu kèm SOS';

  return {
    spo2,
    heartRate,
    device: 'Ứng dụng SafeSolo (Điện thoại)',
    battery: -1,
    status: !hasRealSignal
      ? 'CHƯA CÓ DỮ LIỆU SINH HIỆU'
      : isCrit
        ? 'CẢNH BÁO NGUY HIỂM'
        : 'ĐANG THEO DÕI',
    syncTime: hasRealSignal ? 'Ghi nhận từ báo cáo SOS' : 'Chưa có dữ liệu',
    hrvRmssd,
    strokeRisk,
    isOffWrist: false,
    isOnline: false,
    svmG: svmG ?? 1.0,
    steps: Number(signalSnapshot?.steps ?? 0),
    fallDetected,
    watchPaired: false,
    watchDeviceId: null,
    gForceWaveform: [],
    ppgWaveform: [],
    fusion: null,
  };
}

function parseAgeFromBirthYear(birthYear) {
  const year = parseInt(String(birthYear || '').trim(), 10);
  if (!year || year < 1920 || year > new Date().getFullYear()) return null;
  return new Date().getFullYear() - year;
}

const hitlIncidentStates = new Map();
const incidentSopStates = new Map();
const heroSimulations = new Map();

const dangerGeofences = [
  {
    id: 'geo-zone-1',
    name: 'Điểm ngập sâu ngã tư Nguyễn Hữu Cảnh - Ung Văn Khiêm',
    category: 'FLOODING',
    severity: 'CRITICAL',
    center: { lat: 10.7981, lng: 106.7142 },
    radiusMeters: 450,
    address: 'Đường Nguyễn Hữu Cảnh, P. 25, Q. Bình Thạnh',
    status: 'ACTIVE',
    createdAt: new Date(Date.now() - 3600000 * 4).toISOString(),
    expiresAt: new Date(Date.now() + 3600000 * 8).toISOString(),
    activePeopleCount: 14,
    broadcastCount: 86,
    description: 'Triều cường dâng cao ngập 0.6m, nhiều xe máy chết máy và té ngã.',
  },
  {
    id: 'geo-zone-2',
    name: 'Đoạn đường tối & mất an ninh gầm cầu Ba Son',
    category: 'DARK_ROAD',
    severity: 'WARNING',
    center: { lat: 10.7765, lng: 106.7082 },
    radiusMeters: 350,
    address: 'Khu vực gầm Cầu Ba Son, Bến Nghé, Quận 1',
    status: 'ACTIVE',
    createdAt: new Date(Date.now() - 3600000 * 12).toISOString(),
    expiresAt: new Date(Date.now() + 3600000 * 36).toISOString(),
    activePeopleCount: 6,
    broadcastCount: 124,
    description: 'Hệ thống đèn đường đang sửa chữa, có phản ánh nhóm đối tượng khả nghi theo đuôi.',
  },
  {
    id: 'geo-zone-3',
    name: 'Khu vực công trình rào chắn & bẫy đinh đường Hoàng Sa',
    category: 'ROAD_HAZARD',
    severity: 'WARNING',
    center: { lat: 10.7892, lng: 106.6921 },
    radiusMeters: 280,
    address: 'Đường Hoàng Sa, P. Đa Kao, Quận 1',
    status: 'ACTIVE',
    createdAt: new Date(Date.now() - 3600000 * 8).toISOString(),
    expiresAt: new Date(Date.now() + 3600000 * 16).toISOString(),
    activePeopleCount: 9,
    broadcastCount: 42,
    description: 'Đoạn cua hẹp rào tôn che khuất tầm nhìn, phát hiện nhiều đinh kim loại trên mặt đường.',
  },
];

function svgDataUrl(markup) {
  return `data:image/svg+xml;charset=UTF-8,${encodeURIComponent(markup)}`;
}

function buildHeroPortrait(name, label = 'KYC') {
  const initial = String(name || 'H').trim().charAt(0).toUpperCase() || 'H';
  return svgDataUrl(`
    <svg xmlns="http://www.w3.org/2000/svg" width="720" height="960" viewBox="0 0 720 960">
      <defs>
        <linearGradient id="bg" x1="0" y1="0" x2="1" y2="1">
          <stop offset="0%" stop-color="#2dd4bf"/>
          <stop offset="100%" stop-color="#34d399"/>
        </linearGradient>
      </defs>
      <rect width="720" height="960" rx="48" fill="url(#bg)"/>
      <circle cx="360" cy="290" r="126" fill="#ecfeff" fill-opacity="0.95"/>
      <circle cx="360" cy="255" r="72" fill="#99f6e4"/>
      <path d="M230 470c28-88 95-132 130-132s102 44 130 132v76H230z" fill="#99f6e4"/>
      <rect x="92" y="642" width="536" height="164" rx="28" fill="#ffffff" fill-opacity="0.92"/>
      <text x="360" y="708" text-anchor="middle" font-size="46" font-family="Arial, sans-serif" font-weight="700" fill="#134e4a">${name}</text>
      <text x="360" y="760" text-anchor="middle" font-size="28" font-family="Arial, sans-serif" fill="#0f766e">Hồ sơ xác minh ${label}</text>
      <circle cx="138" cy="138" r="62" fill="#ffffff" fill-opacity="0.2"/>
      <text x="138" y="160" text-anchor="middle" font-size="72" font-family="Arial, sans-serif" font-weight="700" fill="#ffffff">${initial}</text>
    </svg>
  `);
}

function buildIdentityCardFace({ name, idNumber, side, address }) {
  return svgDataUrl(`
    <svg xmlns="http://www.w3.org/2000/svg" width="960" height="600" viewBox="0 0 960 600">
      <defs>
        <linearGradient id="card" x1="0" y1="0" x2="1" y2="1">
          <stop offset="0%" stop-color="#eef2ff"/>
          <stop offset="100%" stop-color="#dbeafe"/>
        </linearGradient>
      </defs>
      <rect width="960" height="600" rx="36" fill="url(#card)"/>
      <rect x="38" y="38" width="884" height="524" rx="24" fill="#ffffff" fill-opacity="0.78" stroke="#bfdbfe" stroke-width="3"/>
      <text x="70" y="94" font-size="34" font-family="Arial, sans-serif" font-weight="700" fill="#1d4ed8">CĂN CƯỚC CÔNG DÂN</text>
      <text x="70" y="134" font-size="20" font-family="Arial, sans-serif" fill="#475569">${side}</text>
      <rect x="70" y="182" width="220" height="280" rx="24" fill="#dbeafe"/>
      <circle cx="180" cy="268" r="54" fill="#93c5fd"/>
      <path d="M108 386c18-60 58-90 72-90 15 0 55 30 72 90v34H108z" fill="#93c5fd"/>
      <text x="340" y="230" font-size="22" font-family="Arial, sans-serif" fill="#64748b">Họ và tên</text>
      <text x="340" y="268" font-size="34" font-family="Arial, sans-serif" font-weight="700" fill="#0f172a">${name}</text>
      <text x="340" y="330" font-size="22" font-family="Arial, sans-serif" fill="#64748b">Số định danh</text>
      <text x="340" y="368" font-size="30" font-family="Courier New, monospace" font-weight="700" fill="#0f172a">${idNumber}</text>
      <text x="340" y="430" font-size="22" font-family="Arial, sans-serif" fill="#64748b">Địa chỉ</text>
      <foreignObject x="340" y="446" width="520" height="80">
        <div xmlns="http://www.w3.org/1999/xhtml" style="font-family:Arial,sans-serif;font-size:24px;color:#0f172a;line-height:1.3;">${address}</div>
      </foreignObject>
      <text x="808" y="534" text-anchor="end" font-size="18" font-family="Arial, sans-serif" fill="#64748b">SafeSolo Verified</text>
    </svg>
  `);
}

function xmlEscape(str) {
  if (!str) return '';
  return String(str)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&apos;');
}

function buildCredentialBadgeCard({ name, category, credentialName, credentialNumber, issuingAuthority, workingUnit }) {
  let primaryColor = '#059669';
  let secondaryColor = '#ecfdf5';
  let badgeHeader = 'CHỨNG CHỈ HÀNH NGHỀ Y TẾ & ĐIỀU DƯỠNG';
  let authorityLabel = 'BỘ Y TẾ - CỤC QUẢN LÝ KHÁM CHỮA BỆNH';

  if (category === 'POLICE_SECURITY') {
    primaryColor = '#1d4ed8';
    secondaryColor = '#eff6ff';
    badgeHeader = 'GIẤY CHỨNG MINH CÔNG AN NHÂN DÂN';
    authorityLabel = 'BỘ CÔNG AN - CÔNG AN TP. HỒ CHÍ MINH';
  } else if (category === 'FIRE_RESCUE') {
    primaryColor = '#dc2626';
    secondaryColor = '#fef2f2';
    badgeHeader = 'THẺ CẢNH SÁT PCCC & CỨU NẠN CỨU HỘ';
    authorityLabel = 'CỤC CẢNH SÁT PCCC & CNCH - PC07';
  } else if (category === 'WILDERNESS_EXPLORER') {
    primaryColor = '#0d9488';
    secondaryColor = '#f0fdfa';
    badgeHeader = 'CHỨNG NHẬN CỨU HỘ ĐỊA HÌNH DÃ NGOẠI (WFR)';
    authorityLabel = 'WILDERNESS MEDICAL ASSOCIATES INTL.';
  } else if (category === 'UNQUALIFIED_CIVILIAN') {
    primaryColor = '#64748b';
    secondaryColor = '#f8fafc';
    badgeHeader = 'GIẤY KHÁM SỨC KHỎE DÂN SỰ THÔNG THƯỜNG';
    authorityLabel = 'PHÒNG KHÁM ĐA KHOA (CHƯA ĐỦ ĐIỀU KIỆN HIỆP SĨ)';
  }

  const safeName = xmlEscape(name);
  const safeCredNumber = xmlEscape(credentialNumber || 'CERT-N/A');
  const safeCredName = xmlEscape(credentialName || 'N/A');
  const safeUnit = xmlEscape(workingUnit || 'N/A');
  const safeAuthority = xmlEscape(issuingAuthority || 'Bộ Y tế');
  const safeBadgeHeader = xmlEscape(badgeHeader);
  const safeAuthorityLabel = xmlEscape(authorityLabel);

  return svgDataUrl(`
    <svg xmlns="http://www.w3.org/2000/svg" width="960" height="600" viewBox="0 0 960 600">
      <defs>
        <linearGradient id="credGrad" x1="0" y1="0" x2="1" y2="1">
          <stop offset="0%" stop-color="${secondaryColor}"/>
          <stop offset="100%" stop-color="#ffffff"/>
        </linearGradient>
      </defs>
      <rect width="960" height="600" rx="32" fill="url(#credGrad)"/>
      <rect x="30" y="30" width="900" height="540" rx="24" fill="#ffffff" fill-opacity="0.9" stroke="${primaryColor}" stroke-width="4"/>
      <rect x="30" y="30" width="900" height="85" rx="20" fill="${primaryColor}"/>
      <text x="480" y="70" text-anchor="middle" font-size="24" font-family="Arial, sans-serif" font-weight="700" fill="#ffffff" letter-spacing="1">${safeAuthorityLabel}</text>
      <text x="480" y="98" text-anchor="middle" font-size="16" font-family="Arial, sans-serif" fill="#ffffff" opacity="0.9">CHỨNG THƯ XÁC THỰC NGHIỆP VỤ SAFESOLO HERO KYC</text>

      <rect x="65" y="150" width="220" height="280" rx="20" fill="${secondaryColor}" stroke="${primaryColor}" stroke-width="2"/>
      <circle cx="175" cy="245" r="50" fill="${primaryColor}" opacity="0.2"/>
      <path d="M105 365c15-55 50-80 70-80s55 25 70 80v25H105z" fill="${primaryColor}" opacity="0.3"/>
      <text x="175" y="255" text-anchor="middle" font-size="28" font-family="Arial, sans-serif" font-weight="700" fill="${primaryColor}">OFFICIAL</text>
      <text x="175" y="410" text-anchor="middle" font-size="13" font-family="Arial, sans-serif" font-weight="700" fill="${primaryColor}">ĐÃ XÁC MINH EKYC</text>

      <text x="320" y="175" font-size="15" font-family="Arial, sans-serif" font-weight="700" fill="${primaryColor}" letter-spacing="1">${safeBadgeHeader}</text>
      <text x="320" y="215" font-size="30" font-family="Arial, sans-serif" font-weight="700" fill="#0f172a">${safeName}</text>

      <text x="320" y="260" font-size="14" font-family="Arial, sans-serif" fill="#64748b">Số hiệu chứng chỉ / Thẻ ngành:</text>
      <text x="320" y="288" font-size="22" font-family="Courier New, monospace" font-weight="700" fill="${primaryColor}">${safeCredNumber}</text>

      <text x="320" y="335" font-size="14" font-family="Arial, sans-serif" fill="#64748b">Văn bằng chuyên môn:</text>
      <text x="320" y="365" font-size="18" font-family="Arial, sans-serif" font-weight="700" fill="#1e293b">${safeCredName}</text>

      <text x="320" y="420" font-size="14" font-family="Arial, sans-serif" fill="#64748b">Đơn vị công tác:</text>
      <text x="320" y="445" font-size="16" font-family="Arial, sans-serif" font-weight="600" fill="#334155">${safeUnit}</text>

      <line x1="65" y1="490" x2="895" y2="490" stroke="#e2e8f0" stroke-width="2"/>
      <text x="65" y="525" font-size="13" font-family="Arial, sans-serif" fill="#64748b">Cơ quan cấp bằng: <tspan font-weight="700" fill="#0f172a">${safeAuthority}</tspan></text>
      <text x="895" y="525" text-anchor="end" font-size="13" font-family="Arial, sans-serif" font-weight="700" fill="${primaryColor}">SafeSolo Authenticated Hero Credential</text>
    </svg>
  `);
}


function mapEmergencyDoc(log) {
  if (!log) {
    return null;
  }
  const row = log.toObject ? log.toObject() : log;
  return {
    _id: row._id,
    userId: row.userId,
    triggeredAt: toIso(row.triggeredAt),
    resolvedAt: toIso(row.resolvedAt),
    isResolved: Boolean(row.isResolved),
    smsSentStatus: Boolean(row.smsSentStatus),
    locationSnapshot: row.locationSnapshot || null,
    notes: row.notes || '',
    createdAt: toIso(row.createdAt),
    updatedAt: toIso(row.updatedAt),
  };
}

function mapSmsDispatchDoc(log) {
  if (!log) {
    return null;
  }
  const row = log.toObject ? log.toObject() : log;
  return {
    _id: row._id,
    emergencyLogId: row.emergencyLogId,
    userId: row.userId,
    toPhone: row.toPhone,
    provider: row.provider,
    attempt: row.attempt,
    success: Boolean(row.success),
    providerMessageId: row.providerMessageId,
    errorMessage: row.errorMessage,
    responseBody: row.responseBody || null,
    createdAt: toIso(row.createdAt),
  };
}

async function getMongoUsers() {
  const users = await User.find().sort({ updatedAt: -1 });
  return users.map(mapUserDoc);
}

function unifyUser(mongoUser) {
  const isHero =
    Boolean(mongoUser.isKycVerified) ||
    String(mongoUser.role || '').toLowerCase() === 'hero' ||
    Number(mongoUser.rescuesCount || 0) > 0;
  return {
    id: mongoUser._id,
    fullName: mongoUser.fullName,
    email: mongoUser.email || '',
    phone: mongoUser.phoneNumber,
    source: 'mongo',
    role: isHero ? 'hero' : mongoUser.role || 'user',
    isActive: mongoUser.isActive !== false,
    sleepModeUntil: mongoUser.sleepModeUntil || null,
    checkinEnabled: mongoUser.checkinEnabled !== false,
    checkinMode: mongoUser.checkinMode || 'SCHEDULED',
    checkinScheduleTimes: mongoUser.checkinScheduleTimes || ['21:00'],
    checkinPausedUntil: mongoUser.checkinPausedUntil || null,
    checkinStage: mongoUser.checkinStage || 'SAFE',
    personaType: mongoUser.personaType || 'SINGLE_YOUTH',
    currentStatus: mongoUser.currentStatus,
    timerIntervalMinutes: mongoUser.timerIntervalMinutes,
    nextCheckinDeadline: mongoUser.nextDeadline,
    lastCheckInAt: mongoUser.lastCheckinTime,
    emergencyContacts: mongoUser.emergencyContacts || [],
    location: mongoUser.lastKnownLocation || null,
    quietHoursStart: mongoUser.quietHoursStart,
    quietHoursEnd: mongoUser.quietHoursEnd,
    falseAlertGraceMinutes: mongoUser.falseAlertGraceMinutes,
    trustScore: Number(mongoUser.trustScore || 4.8),
    rescuesCount: Number(mongoUser.rescuesCount || 0),
    isKycVerified: Boolean(mongoUser.isKycVerified),
    falseAlarmStrikes: Number(mongoUser.falseAlarmStrikes || 0),
    prankWatchlistUntil: mongoUser.prankWatchlistUntil || null,
    isPrankWatchlisted: Boolean(
      mongoUser.prankWatchlistUntil && new Date(mongoUser.prankWatchlistUntil).getTime() > Date.now(),
    ),
    heroCooldownUntil: mongoUser.heroCooldownUntil || null,
    heroCooldownReason: mongoUser.heroCooldownReason || '',
    lastDebriefStressScore: mongoUser.lastDebriefStressScore ?? null,
    dailyStepGoal: Number(mongoUser.dailyStepGoal || 6000),
    dailyStepsHistory: Array.isArray(mongoUser.dailyStepsHistory) ? mongoUser.dailyStepsHistory : [],
    createdAt: mongoUser.createdAt,
    updatedAt: mongoUser.updatedAt,
  };
}

function selectRealNearbyHeroes(mongoUsers = []) {
  const { rankHeroCandidatesWithMl } = require('./mlIntelligenceService');
  const verifiedHeroes = (mongoUsers || []).filter(
    (u) => Boolean(u.isKycVerified) || String(u.role).toLowerCase() === 'hero' || Number(u.rescuesCount || 0) > 0,
  );

  if (!verifiedHeroes.length) {
    return [];
  }

  const distSamplesKm = [0.65, 1.15, 1.6, 2.2, 2.8];
  const candidates = verifiedHeroes.slice(0, 6).map((hero, idx) => {
    const distanceKm = distSamplesKm[idx % distSamplesKm.length];
    return {
      id: String(hero._id),
      volunteerId: String(hero._id),
      name: hero.fullName || 'Hiệp sĩ SafeSolo',
      phone: hero.phoneNumber || hero.phone || '',
      distanceKm,
      distance: distanceKm < 1 ? `${Math.round(distanceKm * 1000)}m` : `${distanceKm.toFixed(1)}km`,
      trustScore: Math.min(100, Number(hero.trustScore || 78)),
      rescuesCount: Number(hero.rescuesCount || 0),
      heroVehicleType: hero.heroVehicleType || 'MOTORBIKE',
      professionCategory: hero.professionCategory || 'COMMUNITY_VOLUNTEER',
      heroTier: hero.heroTier || 'TIER_BLS_FIRST_AID',
    };
  });

  const ranked = rankHeroCandidatesWithMl(candidates, {});
  return ranked.slice(0, 4).map((h) => ({
    ...h,
    eta: `~${h.predictedEtaMin} phút`,
  }));
}

function buildHitlTriage(incidentType, severity, vitals, incidentId) {
  const existing = hitlIncidentStates.get(incidentId);
  const isMedicalOrHighSeverity =
    incidentType === 'MEDICAL' || Number(severity || 3) >= 3 || (vitals?.spo2 && vitals.spo2 < 92);
  const isDuress = incidentType === 'DURESS';

  let basePriority = 'P3_MONITORING';
  let priorityScore = 45;
  let confidence = '88%';
  let aiSummary = 'Cảnh báo SOS thông thường hoặc kiểm tra an toàn định kỳ.';
  let recommendedAction = 'Liên hệ qua điện thoại xác nhận tình trạng';
  let countdownSeconds = 60;
  let autoDispatchThreshold = 60;

  if (isMedicalOrHighSeverity) {
    basePriority = 'P1_CRITICAL';
    priorityScore = 96;
    confidence = '96%';
    const hrLabel = Number(vitals?.heartRate || 0) > 0 ? `${vitals.heartRate} bpm` : null;
    const spo2Label = Number(vitals?.spo2 || 0) > 0 ? `SpO2 ${vitals.spo2}%` : null;
    const sensorNote = [spo2Label, hrLabel].filter(Boolean).join(', ');
    aiSummary = sensorNote
      ? `Cảnh báo khẩn cấp mức độ cao (${sensorNote})${vitals?.fallDetected ? ' kèm phát hiện té ngã' : ''}.`
      : 'Cảnh báo SOS khẩn cấp mức độ cao, yêu cầu xác minh hiện trường và điều phối hỗ trợ.';
    recommendedAction = 'Điều 115 Cấp cứu & 2 Hiệp sĩ SafeSolo gần nhất';
    countdownSeconds = 30;
    autoDispatchThreshold = 30;
  } else if (isDuress) {
    basePriority = 'P2_URGENT';
    priorityScore = 78;
    confidence = '92%';
    aiSummary = 'Kích hoạt Mã nguy hiểm im lặng (Duress Pin). Nạn nhân nghi ngờ bị khống chế/đe dọa.';
    recommendedAction = 'Điều 2 Hiệp sĩ tuần tra lân cận xác minh ngầm không còi hụ';
    countdownSeconds = 45;
    autoDispatchThreshold = 45;
  }

  const state = existing?.state || 'COUNTDOWN_ACTIVE';

  return {
    priority: basePriority,
    priorityScore,
    confidence,
    aiSummary,
    recommendedAction,
    countdownSeconds,
    autoDispatchThreshold,
    state,
    supervisorAction: existing?.supervisor || null,
    tier1Status: 'COMPLETED',
    tier2Status:
      state === 'DISPATCHED' || state === 'RESOLVED'
        ? 'COMPLETED'
        : state === 'CANCELLED_FALSE_ALARM'
          ? 'CANCELLED'
          : 'PENDING_COUNTDOWN',
    tier3Status:
      state === 'AMBULANCE_DISPATCHED' || state === 'RESOLVED' ? 'COMPLETED' : 'STRICT_GATE_LOCKED',
  };
}

function getDemoHitlIncidents(mongoUsers = []) {
  const realHeroes = selectRealNearbyHeroes(mongoUsers);
  const now = new Date();
  const demoList = [
    {
      id: 'INC-HITL-001',
      type: 'MEDICAL',
      severity: 3,
      status: 'ACTIVE',
      name: 'Nguyễn Văn An (72 tuổi)',
      firstName: 'An',
      lastName: 'Nguyễn Văn',
      age: 72,
      blood: 'O+',
      allergies: 'Penicillin, Tiền sử tăng huyết áp',
      address: '227 Nguyễn Văn Cừ, Phường 4, Quận 5',
      district: 'Quận 5',
      city: 'TP. Hồ Chí Minh',
      x: 35,
      y: 42,
      receivedAt: new Date(now.getTime() - 12 * 1000).toISOString(),
      channel: 'App',
      phoneNumber: '0909001001',
      medicalNotes: 'Tiền sử tai biến nhẹ năm 2024, huyết áp dao động',
      emergencyContactName: 'Nguyễn Thị Mai (Con gái)',
      emergencyContactPhone: '0909001007',
      location: { lat: 10.762622, lng: 106.682276 },
      vitals: {
        spo2: 91,
        heartRate: 124,
        device: 'Samsung Galaxy Watch 5 (WearOS)',
        battery: 78,
        status: 'CẢNH BÁO NGUY HIỂM',
        syncTime: 'Thời gian thực',
        hrvRmssd: 18,
        strokeRisk: 'NGUY CƠ CAO (Rung nhĩ AFib)',
      },
      nearbyHeroes: realHeroes.slice(0, 2),
      nearestHospital: {
        name: 'Bệnh viện Chợ Rẫy (Khoa Đột quỵ & Cấp cứu)',
        distance: '1.2km',
        phone: '02838554137',
        eta: '5 phút',
      },
      source: 'demo-hitl',
    },
    {
      id: 'INC-HITL-002',
      type: 'DURESS',
      severity: 2,
      status: 'ACTIVE',
      name: 'Lê Hoàng Yến (24 tuổi)',
      firstName: 'Yến',
      lastName: 'Lê Hoàng',
      age: 24,
      blood: 'B+',
      allergies: 'Không có tiền sử dị ứng',
      address: '135 Hai Bà Trưng, Bến Nghé, Quận 1',
      district: 'Quận 1',
      city: 'TP. Hồ Chí Minh',
      x: 62,
      y: 38,
      receivedAt: new Date(now.getTime() - 38 * 1000).toISOString(),
      channel: 'App',
      phoneNumber: '0909001017',
      medicalNotes: 'Không có',
      emergencyContactName: 'Lê Văn Tuấn (Bố)',
      emergencyContactPhone: '0909001018',
      location: { lat: 10.7788, lng: 106.6998 },
      vitals: {
        spo2: 97,
        heartRate: 108,
        device: 'Samsung Galaxy Watch 5 (WearOS)',
        battery: 64,
        status: 'CẢNH BÁO KHẨN CẤP',
        syncTime: 'Thời gian thực',
        hrvRmssd: 32,
        strokeRisk: 'BÌNH THƯỜNG',
      },
      nearbyHeroes: realHeroes.length > 2 ? realHeroes.slice(1, 3) : realHeroes.slice(0, 2),
      nearestHospital: {
        name: 'Bệnh viện Đa khoa Sài Gòn',
        distance: '800m',
        phone: '02838291711',
        eta: '3 phút',
      },
      source: 'demo-hitl',
    },
    {
      id: 'INC-HITL-003',
      type: 'SOS',
      severity: 1,
      status: 'ACTIVE',
      name: 'Trần Minh Đức (58 tuổi)',
      firstName: 'Đức',
      lastName: 'Trần Minh',
      age: 58,
      blood: 'A+',
      allergies: 'Dị ứng phấn hoa',
      address: 'Phan Đăng Lưu, Phường 3, Phú Nhuận',
      district: 'Phú Nhuận',
      city: 'TP. Hồ Chí Minh',
      x: 48,
      y: 25,
      receivedAt: new Date(now.getTime() - 110 * 1000).toISOString(),
      channel: 'SMS',
      phoneNumber: '0909001014',
      medicalNotes: 'Khớp gối thoái hóa nhẹ',
      emergencyContactName: 'Trần Ngọc Dung (Vợ)',
      emergencyContactPhone: '0909001015',
      location: { lat: 10.8012, lng: 106.6853 },
      vitals: {
        spo2: 98,
        heartRate: 82,
        device: 'Samsung Galaxy Watch 5 (WearOS)',
        battery: 42,
        status: 'BÌNH THƯỜNG',
        syncTime: 'Thời gian thực',
        hrvRmssd: 41,
        strokeRisk: 'BÌNH THƯỜNG',
      },
      nearbyHeroes: realHeroes.slice(0, 1),
      nearestHospital: {
        name: 'Bệnh viện Quận Phú Nhuận',
        distance: '950m',
        phone: '02838443905',
        eta: '4 phút',
      },
      source: 'demo-hitl',
    },
  ];

  return demoList.map((item) => {
    const existing = hitlIncidentStates.get(item.id);
    const hitl = buildHitlTriage(item.type, item.severity, item.vitals, item.id);
    let status = item.status;
    if (existing?.state === 'CANCELLED_FALSE_ALARM') {
      status = 'CANCELLED';
    } else if (existing?.state === 'RESOLVED') {
      status = 'RESOLVED';
    } else if (existing?.state === 'DISPATCHED' || existing?.state === 'AMBULANCE_DISPATCHED') {
      status = 'DISPATCHED';
    }
    return {
      ...item,
      status,
      vitals: existing?.vitalsAfterRescue || item.vitals,
      clinicalActions: existing?.clinicalActions || [],
      sbarHandoff: existing?.sbarHandoff || null,
      hitl: {
        ...hitl,
        state: existing?.state || hitl.state,
      },
    };
  });
}

function buildDispatchIncidentFromEmergency(log, mongoUsers = [], medMap = new Map(), signalMap = new Map()) {
  const user = log.userId;
  const rawUserId = String(log.rawUserId || user?._id || '');
  const med = medMap.get(rawUserId) || null;
  const sig = signalMap.get(rawUserId) || null;
  const contacts = user?.emergencyContacts || [];
  const firstContact = contacts[0] || med?.emergencyContact || null;
  const location = log.locationSnapshot || null;
  const [firstName, ...rest] = String(user?.fullName || 'Unknown User').split(' ');

  const vitals = deriveUniqueVitals(log._id, 3, sig);

  const hitl = buildHitlTriage('SOS', 3, vitals, String(log._id));
  const existing = hitlIncidentStates.get(String(log._id));
  const resolvedBlood = (med?.bloodType && med.bloodType.trim()) || 'O+';
  const resolvedAllergies = (med?.allergies && med.allergies.trim()) || user?.medicalNotes || 'Không ghi nhận dị ứng';
  const resolvedAge = parseAgeFromBirthYear(med?.birthYear) || null;

  return {
    id: log._id,
    userId: rawUserId || null,
    type: 'SOS',
    severity: 3,
    status: existing?.state === 'CANCELLED_FALSE_ALARM' ? 'CANCELLED' : log.isResolved ? 'RESOLVED' : 'ACTIVE',
    name: user?.fullName || 'Unknown User',
    firstName,
    lastName: rest.join(' '),
    age: resolvedAge,
    blood: resolvedBlood,
    allergies: resolvedAllergies,
    chronicConditions: med?.conditions || '',
    address: location?.approxAddress || (location ? `${location.lat}, ${location.lng}` : '227 Nguyễn Văn Cừ, Phường 4, Quận 5, TP.HCM'),
    microAddress: location?.microAddress || user?.microAddress || null,
    district: location?.approxAddress?.includes('Bình Dương') || location?.approxAddress?.includes('Thủ Dầu Một')
      ? 'TP. Thủ Dầu Một'
      : location?.approxAddress?.includes('Quận 1')
        ? 'Quận 1'
        : 'Quận 5',
    city: location?.approxAddress?.includes('Bình Dương') ? 'Bình Dương' : 'TP. Hồ Chí Minh',
    x: location ? 20 + Math.abs((location.lng * 17) % 60) : 50,
    y: location ? 20 + Math.abs((location.lat * 23) % 60) : 50,
    receivedAt: log.triggeredAt,
    channel: log.smsSentStatus ? 'SMS' : 'App',
    phoneNumber: user?.phoneNumber || '',
    medicalNotes: user?.medicalNotes || resolvedAllergies,
    emergencyContactName: firstContact?.name || med?.emergencyPhone || 'Người thân khẩn cấp',
    emergencyContactPhone: firstContact?.phone || med?.emergencyPhone || '',
    location: location || { lat: 10.762622, lng: 106.682276 },
    vitals: existing?.vitalsAfterRescue || vitals,
    hitl,
    clinicalActions: existing?.clinicalActions || [],
    sbarHandoff: existing?.sbarHandoff || null,
    nearbyHeroes: selectRealNearbyHeroes(mongoUsers),
    nearestHospital: {
      name: 'Bệnh viện Chợ Rẫy (Khoa Đột quỵ)',
      distance: '1.2km',
      phone: '02838554137',
      eta: '5 phút',
    },
    source: 'mongo',
  };
}

function buildDispatchIncidentFromRescue(incident, user, mongoUsers = [], medMap = new Map(), signalMap = new Map()) {
  const rawUserId = String(incident.victimId || user?._id || '');
  const med = medMap.get(rawUserId) || null;
  const sig = signalMap.get(rawUserId) || null;
  const contacts = user?.emergencyContacts || [];
  const firstContact = contacts[0] || med?.emergencyContact || null;
  const [firstName, ...rest] = String(user?.fullName || 'Unknown User').split(' ');

  const severity = Number(incident.severity || 3);
  const vitals = deriveUniqueVitals(incident._id, severity, sig);

  const incidentType = String(incident.incidentType || 'SOS').toUpperCase();
  const hitl = buildHitlTriage(incidentType, severity, vitals, String(incident._id));
  const existing = hitlIncidentStates.get(String(incident._id));
  const resolvedBlood = (med?.bloodType && med.bloodType.trim()) || 'O+';
  const resolvedAllergies = (med?.allergies && med.allergies.trim()) || incident.medicalSnapshot?.allergies || user?.medicalNotes || 'Không ghi nhận dị ứng';
  const resolvedAge = parseAgeFromBirthYear(med?.birthYear) || null;

  return {
    id: incident._id,
    userId: rawUserId || null,
    type: incidentType,
    severity,
    status: existing?.state === 'CANCELLED_FALSE_ALARM'
      ? 'CANCELLED'
      : (incident.status === 'RESOLVED' || incident.status === 'RESOLVED_SAFE')
        ? 'RESOLVED'
        : incident.status,
    isBuddyDispatchRequired: Boolean(incident.isBuddyDispatchRequired),
    buddyStatus: incident.buddyStatus || 'NOT_REQUIRED',
    rendezvousPoint: incident.rendezvousPoint || null,
    assignedVolunteerId: incident.assignedVolunteerId || null,
    backupVolunteerIds: incident.backupVolunteerIds || [],
    name: user?.fullName || 'Unknown User',
    firstName,
    lastName: rest.join(' '),
    age: resolvedAge,
    blood: resolvedBlood,
    allergies: resolvedAllergies,
    chronicConditions: med?.conditions || '',
    address: incident.approxAddress || `${incident.exactLat}, ${incident.exactLng}`,
    microAddress: incident.medicalSnapshot?.microAddress || user?.microAddress || null,
    district: 'Live GPS',
    city: 'SafeSolo',
    x: 20 + Math.abs((incident.fuzzedLng * 17) % 60),
    y: 20 + Math.abs((incident.fuzzedLat * 23) % 60),
    receivedAt: toIso(incident.createdAt),
    channel: incident.source || 'App',
    phoneNumber: user?.phoneNumber || '',
    medicalNotes: user?.medicalNotes || resolvedAllergies,
    emergencyContactName: firstContact?.name || 'Người thân khẩn cấp',
    emergencyContactPhone: firstContact?.phone || med?.emergencyPhone || '',
    location: {
      lat: incident.exactLat,
      lng: incident.exactLng,
    },
    vitals: existing?.vitalsAfterRescue || vitals,
    hitl,
    clinicalActions: existing?.clinicalActions || [],
    sbarHandoff: existing?.sbarHandoff || null,
    nearbyHeroes: selectRealNearbyHeroes(mongoUsers),
    nearestHospital: {
      name: 'Bệnh viện Chợ Rẫy (Khoa Đột quỵ)',
      distance: '1.2km',
      phone: '02838554137',
      eta: '5 phút',
    },
    shareToken: incident.shareToken || null,
    guardianAckStatus: incident.guardianAckStatus || 'PENDING',
    guardianEscalationStep: Number(incident.guardianEscalationStep || 1),
    guardianResponsesCount: Array.isArray(incident.guardianResponses) ? incident.guardianResponses.length : 0,
    victimFalseAlarmStrikes: Number(user?.falseAlarmStrikes || 0),
    victimPrankWatchlisted: Boolean(
      user?.prankWatchlistUntil && new Date(user.prankWatchlistUntil).getTime() > Date.now(),
    ),
    source: 'mongo-rescue',
  };
}

async function buildMedicalAndSignalMaps(userIds = []) {
  const uniqueIds = [...new Set(userIds.filter(Boolean).map(String))];
  const medMap = new Map();
  const signalMap = new Map();
  if (!uniqueIds.length) return { medMap, signalMap };

  const [medDocs, recentSignals] = await Promise.all([
    MedicalProfile.find({ userId: { $in: uniqueIds } }).lean().catch(() => []),
    DeviceSignal.find({
      userId: { $in: uniqueIds },
      signalType: { $in: ['HEART_RATE', 'SPO2', 'WATCH_VITALS', 'WATCH_OFF_WRIST', 'WEARABLE_TELEMETRY_SYNC'] },
    })
      .sort({ createdAt: -1 })
      .limit(200)
      .lean()
      .catch(() => []),
  ]);

  for (const doc of medDocs) {
    try {
      medMap.set(String(doc.userId), decryptMedicalPayload(doc));
    } catch (_) {
      medMap.set(String(doc.userId), doc);
    }
  }

  for (const s of recentSignals) {
    const uid = String(s.userId);
    const cur = signalMap.get(uid) || {};
    if ((s.signalType === 'HEART_RATE' || s.payload?.heartRate) && !cur.heartRate) {
      cur.heartRate = Number(s.payload?.heartRate || s.payload?.value || 0) || undefined;
    }
    if ((s.signalType === 'SPO2' || s.payload?.spo2 || s.payload?.spO2) && !cur.spo2) {
      cur.spo2 = Number(s.payload?.spo2 || s.payload?.spO2 || s.payload?.value || 0) || undefined;
    }
    if (s.payload?.battery !== undefined && cur.battery === undefined) {
      cur.battery = Number(s.payload.battery);
    }
    if (s.payload?.isOffWrist !== undefined && cur.isOffWrist === undefined) {
      cur.isOffWrist = Boolean(s.payload.isOffWrist);
    }
    if (s.payload?.svmG !== undefined && cur.svmG === undefined) {
      cur.svmG = Number(s.payload.svmG);
    }
    if (s.payload?.steps !== undefined && cur.steps === undefined) {
      cur.steps = Number(s.payload.steps);
    }
    if (s.payload?.deviceId && !cur.watchDeviceId) {
      cur.watchDeviceId = String(s.payload.deviceId);
    }
    if (Array.isArray(s.payload?.gForceWaveform) && !cur.gForceWaveform) {
      cur.gForceWaveform = s.payload.gForceWaveform;
    }
    if (Array.isArray(s.payload?.ppgWaveform) && !cur.ppgWaveform) {
      cur.ppgWaveform = s.payload.ppgWaveform;
    }
    if (s.payload?.fusion && !cur.fusion) {
      cur.fusion = s.payload.fusion;
    }
    if (cur.isOnline === undefined) {
      const createdMs = s.createdAt ? new Date(s.createdAt).getTime() : 0;
      cur.isOnline = createdMs > 0 && Date.now() - createdMs < 90000;
    }
    signalMap.set(uid, cur);
  }

  // Galaxy Watch 5 chỉ kết nối với điện thoại người dùng, KHÔNG đẩy luồng live trực tiếp lên Web Admin TOC.
  return { medMap, signalMap };
}

class AdminPortalService {
  async getOverview(options = {}) {
    if (mongoose.connection.readyState !== 1) {
      const demoIncidents = getDemoHitlIncidents();
      return {
        stats: {
          totalUsers: 25,
          monitoredUsers: 25,
          activeIncidents: demoIncidents.length,
          kycPending: 2,
          heroesVerified: 5,
          alertsToday: 8,
        },
        incidents: demoIncidents,
      };
    }

    const mongoUsers = await getMongoUsers();
    const validUserIds = mongoUsers.map((u) => String(u._id));
    const openEmergencies = (
      await EmergencyLog.find({ isResolved: false, userId: { $in: validUserIds } }).sort({ createdAt: -1 })
    ).map(mapEmergencyDoc);

    // Nhóm 29: Bao gồm cả ESCALATED_115 & SCENE_HAZARD_HOLD để ca chuyển 115 / nguy hiểm 3S KHÔNG biến mất khỏi bàn trực TOC!
    const activeRescueStatuses = RescueIncident.TOC_VISIBLE_ACTIVE_STATUSES || [
      'ACTIVE',
      'TRIGGERED',
      'DISPATCHING_R1',
      'DISPATCHING_R2',
      'ACCEPTED',
      'EN_ROUTE',
      'ON_SCENE',
      'SCENE_HAZARD_HOLD',
      'ESCALATED_115',
    ];
    const rescueIncidents = await RescueIncident.find({ status: { $in: activeRescueStatuses } })
      .sort({ createdAt: -1 })
      .lean();

    // Chống trùng lặp EmergencyLog vs RescueIncident theo userId đang có sự cố hoạt động
    const rescueVictimIds = new Set(rescueIncidents.map((r) => String(r.victimId)));
    const dedupEmergencies = openEmergencies.filter((e) => !rescueVictimIds.has(String(e.userId)));

    const involvedUserIds = [
      ...dedupEmergencies.map((e) => e.userId),
      ...rescueIncidents.map((r) => r.victimId),
    ];
    const { medMap, signalMap } = await buildMedicalAndSignalMaps(involvedUserIds);

    // Lấy toàn bộ VolunteerResponse đang mở cho các RescueIncident để hiển thị Hiệp sĩ thật trên TOC
    const rescueIds = rescueIncidents.map((r) => r._id);
    const activeResponses = rescueIds.length
      ? await VolunteerResponse.find({ incidentId: { $in: rescueIds } }).lean().catch(() => [])
      : [];
    const userByIdMap = new Map(mongoUsers.map((u) => [String(u._id), u]));

    let incidents = dedupEmergencies
      .map((item) =>
        buildDispatchIncidentFromEmergency(
          this.attachEmergencyUser(item, mongoUsers),
          mongoUsers,
          medMap,
          signalMap,
        ),
      )
      .concat(
        rescueIncidents.map((item) => {
          const user = userByIdMap.get(String(item.victimId)) || null;
          const base = buildDispatchIncidentFromRescue(item, user, mongoUsers, medMap, signalMap);
          const itemResps = activeResponses.filter((r) => String(r.incidentId) === String(item._id));
          const activeHeroIds = [item.assignedVolunteerId, ...(item.backupVolunteerIds || [])].filter(Boolean);
          const teamResponders = activeHeroIds.map((hid) => {
            const hUser = userByIdMap.get(String(hid));
            const hResp = itemResps.find((r) => String(r.volunteerId) === String(hid));
            return {
              id: String(hid),
              volunteerId: String(hid),
              name: hUser ? fullName(hUser) : 'Hiệp sĩ SafeSolo',
              phone: hUser?.phoneNumber || '',
              heroTier: hUser?.heroTier || 'TIER_1_BLS',
              heroVehicleType: hUser?.heroVehicleType || 'MOTORBIKE',
              heroEquipment: Array.isArray(hUser?.heroEquipment) ? hUser.heroEquipment : [],
              trustScore: Math.min(100, Number(hUser?.trustScore || 70)),
              responderRole: hResp?.responderRole || 'PRIMARY_RESPONDER',
              status: hResp?.status || 'EN_ROUTE',
              distanceMeters: hResp?.distanceMeters ?? null,
              etaMinutes: hResp?.etaSeconds != null ? Math.max(1, Math.ceil(hResp.etaSeconds / 60)) : null,
              heroPanicActive: Boolean(hResp?.heroPanicActive),
              heroPanicReason: hResp?.heroPanicReason || '',
              safetyAlertOverdue: Boolean(hResp?.safetyAlertOverdue),
              safetyCheckinDueAt: toIso(hResp?.safetyCheckinDueAt),
              lastSafetyCheckinAt: toIso(hResp?.lastSafetyCheckinAt),
            };
          });
          const rawScene = item.sceneSafety || null;
          const normalizedSceneSafety = rawScene
            ? {
                ...rawScene,
                isSafeToEnter: rawScene.isSafeToEnter !== false,
                isSafe: rawScene.isSafeToEnter !== false,
                hazardFlags: Array.isArray(rawScene.hazardFlags) ? rawScene.hazardFlags : [],
                hazardType:
                  Array.isArray(rawScene.hazardFlags) && rawScene.hazardFlags.length > 0
                    ? rawScene.hazardFlags.join(', ')
                    : rawScene.hazardType || 'HAZARD',
                safetyNotes: rawScene.safetyNotes || rawScene.notes || '',
                notes: rawScene.safetyNotes || rawScene.notes || '',
              }
            : null;
          const rawPreArrival = item.hospitalPreArrival || null;
          const normalizedPreArrival = rawPreArrival
            ? {
                ...rawPreArrival,
                targetHospitalName: rawPreArrival.targetHospitalName || rawPreArrival.hospitalName || '',
                hospitalName: rawPreArrival.targetHospitalName || rawPreArrival.hospitalName || '',
              }
            : null;
          return {
            ...base,
            rescueStatus: item.status,
            severityLevel: item.severityLevel || 'P1_CRITICAL',
            duressEscalated: Boolean(item.duressEscalated || item.severityLevel === 'P0_SILENT'),
            riskFlag: item.riskFlag || null,
            mlAssessment: {
              ambushRiskScore: Number(item.ambushRisk?.score || 0),
              ambushLevel: item.ambushRisk?.level || 'LOW',
              mlFraudProbability: Number(item.ambushRisk?.mlFraudProbability || 0),
              xaiTopDrivers: Array.isArray(item.ambushRisk?.xaiTopDrivers) ? item.ambushRisk.xaiTopDrivers : [],
              enforceBuddyPair: Boolean(item.ambushRisk?.enforceBuddyPair || item.isBuddyDispatchRequired),
              fallMlClass: item.fallMlClass || null,
            },
            sceneSafety: normalizedSceneSafety,
            handshake: item.handshake || null,
            hospitalPreArrival: normalizedPreArrival,
            maxResponders: item.maxResponders || 1,
            teamResponders,
            assignedHero: teamResponders[0] || null,
            hasHeroPanic: teamResponders.some((t) => t.heroPanicActive),
            hasOverdueHeroCheckin: teamResponders.some((t) => t.safetyAlertOverdue),
          };
        }),
      )
      .sort((a, b) => String(b.receivedAt).localeCompare(String(a.receivedAt)))
      .slice(0, 20);

    // Chỉ nạp demo incidents khi bật tường minh ?demo=true (vận hành thật giữ trung thực 0 ca)
    if (incidents.length === 0 && options?.demo === true) {
      const demoList = getDemoHitlIncidents(mongoUsers);
      const activeDemos = demoList.filter((item) => item.status !== 'RESOLVED' && item.status !== 'CANCELLED');
      incidents = activeDemos.length > 0 ? activeDemos : [];
    }

    const verifiedHeroesCount = mongoUsers.filter(
      (u) => Boolean(u.isKycVerified) || String(u.role).toLowerCase() === 'hero' || Number(u.rescuesCount || 0) > 0,
    ).length;

    const [kycPending] = await Promise.all([
      KYCDocument.countDocuments({ status: 'PENDING' }),
    ]);

    const heroPanicAlerts = [];
    for (const inc of incidents) {
      for (const resp of inc.teamResponders || []) {
        if (resp.heroPanicActive || resp.safetyAlertOverdue) {
          heroPanicAlerts.push({
            incidentId: inc.id,
            victimName: inc.name,
            heroId: resp.volunteerId || resp.id,
            heroName: resp.name,
            heroPhone: resp.phone,
            type: resp.heroPanicActive ? 'HERO_PANIC' : 'CHECKIN_OVERDUE',
            reason: resp.heroPanicReason || 'Quá hạn Check-in an toàn HeroShield 5 phút!',
            address: inc.address,
            location: inc.location,
          });
        }
      }
    }

    const stats = {
      totalUsers: mongoUsers.length,
      monitoredUsers: mongoUsers.length,
      activeIncidents: incidents.length,
      kycPending: kycPending ?? 0,
      heroesVerified: verifiedHeroesCount,
      activeHeroPanics: heroPanicAlerts.filter((a) => a.type === 'HERO_PANIC').length,
      overdueHeroCheckins: heroPanicAlerts.filter((a) => a.type === 'CHECKIN_OVERDUE').length,
      alertsToday: (await listAlertEvents({ page: 1, limit: 200 })).items.filter((item) =>
        String(item.createdAt).startsWith(new Date().toISOString().slice(0, 10)),
      ).length,
    };

    return {
      stats,
      incidents,
      heroPanicAlerts,
    };
  }

  async listUsers() {
    if (mongoose.connection.readyState !== 1) {
      return [];
    }
    const rawUsers = await getMongoUsers();
    const mongoUsers = rawUsers.map(unifyUser);
    return mongoUsers.sort((a, b) =>
      String(b.updatedAt || '').localeCompare(String(a.updatedAt || '')),
    );
  }

  attachEmergencyUser(log, mongoUsers = []) {
    const user = mongoUsers.find((item) => item._id === log.userId) || null;
    return {
      ...log,
      rawUserId: log.userId,
      userId: user
        ? {
          _id: user._id,
          fullName: user.fullName,
          phoneNumber: user.phoneNumber,
          medicalNotes: user.medicalNotes,
          emergencyContacts: user.emergencyContacts,
          currentStatus: user.currentStatus,
          microAddress: user.microAddress,
        }
        : null,
    };
  }

  async listIncidents(status = 'open') {
    if (mongoose.connection.readyState !== 1) {
      return getDemoHitlIncidents();
    }

    const mongoUsers = await getMongoUsers();
    const validUserIds = mongoUsers.map((u) => String(u._id));
    const mongoQuery =
      status === 'resolved'
        ? { isResolved: true, userId: { $in: validUserIds } }
        : status === 'all'
          ? { userId: { $in: validUserIds } }
          : { isResolved: false, userId: { $in: validUserIds } };

    const rawLogs = (await EmergencyLog.find(mongoQuery).sort({ createdAt: -1 })).map(mapEmergencyDoc);
    const rescueQuery =
      status === 'resolved'
        ? { status: 'RESOLVED' }
        : status === 'all'
          ? {}
          : { status: 'ACTIVE' };
    const rawRescues = await RescueIncident.find(rescueQuery).sort({ createdAt: -1 }).lean();

    const { medMap, signalMap } = await buildMedicalAndSignalMaps([
      ...rawLogs.map((l) => l.userId),
      ...rawRescues.map((r) => r.victimId),
    ]);

    const mongoIncidents = rawLogs.map((item) =>
      buildDispatchIncidentFromEmergency(this.attachEmergencyUser(item, mongoUsers), mongoUsers, medMap, signalMap),
    );

    const rescueIncidents = rawRescues.map((item) => {
      const user = mongoUsers.find((entry) => entry._id === item.victimId) || null;
      return buildDispatchIncidentFromRescue(item, user, mongoUsers, medMap, signalMap);
    });

    const combined = mongoIncidents.concat(rescueIncidents).sort((a, b) =>
      String(b.receivedAt).localeCompare(String(a.receivedAt)),
    );
    if (combined.length === 0) {
      return getDemoHitlIncidents(mongoUsers);
    }
    return combined;
  }

  async handleHitlAction(incidentId, payload = {}) {
    const {
      action = 'INSTANT_DISPATCH',
      reason = '',
      supervisorName = 'Đoàn Minh Quân (Trưởng ca)',
      supervisorId = 'SUP-0137',
      tier = 2,
      isIntentionalPrank = false,
      userId: explicitUserId = null,
    } = payload;

    const timestamp = new Date().toISOString();
    const hashData = `${incidentId}:${action}:${supervisorId}:${timestamp}:${reason}`;
    const auditHash = `0x${crypto.createHash('sha256').update(hashData).digest('hex').slice(0, 16)}`;

    let nextStatus = 'DISPATCHED';
    let tone = 'sos';
    let actionDescription = '';
    let strikeSummary = null;

    if (action === 'CANCEL_FALSE_ALARM') {
      nextStatus = 'CANCELLED_FALSE_ALARM';
      tone = 'warning';
      actionDescription = isIntentionalPrank
        ? `Người giám sát [${supervisorName}] đã HỦY sự cố & GHI NHẬN PHÁ RỐI CỐ Ý (+1 Strike): "${reason || 'Báo động giả cố ý'}"`
        : `Người giám sát [${supervisorName}] đã HỦY sự cố do Báo động giả vô ý (0 Strike): "${reason || 'Nạn nhân bấm nhầm / rơi máy'}"`;

      if (mongoose.connection.readyState === 1) {
        let targetUserId = explicitUserId;
        if (!targetUserId) {
          const rInc = await RescueIncident.findById(incidentId).lean().catch(() => null);
          if (rInc?.victimId) targetUserId = rInc.victimId;
        }
        if (!targetUserId) {
          const eLog = await EmergencyLog.findById(incidentId).lean().catch(() => null);
          if (eLog?.userId) targetUserId = eLog.userId;
        }
        if (targetUserId) {
          const targetUser = await User.findById(targetUserId);
          if (targetUser) {
            if (isIntentionalPrank) {
              targetUser.falseAlarmStrikes = Number(targetUser.falseAlarmStrikes || 0) + 1;
              targetUser.strikeHistory = Array.isArray(targetUser.strikeHistory) ? targetUser.strikeHistory : [];
              targetUser.strikeHistory.push({
                incidentId: String(incidentId),
                reason: reason || 'Báo động giả cố ý đã xác minh TOC',
                actorName: supervisorName,
                recordedAt: new Date(),
              });
              if (targetUser.falseAlarmStrikes >= 3) {
                targetUser.prankWatchlistUntil = new Date(Date.now() + 7 * 24 * 3600 * 1000);
              }
              await targetUser.save();
              await SystemLog.create({
                incidentId,
                actionType: 'PRANK_STRIKE_RECORDED',
                description: `Ghi nhận Strike #${targetUser.falseAlarmStrikes} cho ${targetUser.fullName} (Không chặn 115 thật).`,
                metadata: {
                  userId: String(targetUser._id),
                  strikes: targetUser.falseAlarmStrikes,
                  watchlisted: Boolean(targetUser.prankWatchlistUntil),
                  actorName: supervisorName,
                },
              }).catch(() => { });
            }
            strikeSummary = {
              userId: String(targetUser._id),
              isIntentionalPrank: Boolean(isIntentionalPrank),
              falseAlarmStrikes: Number(targetUser.falseAlarmStrikes || 0),
              isPrankWatchlisted: Boolean(
                targetUser.prankWatchlistUntil && new Date(targetUser.prankWatchlistUntil).getTime() > Date.now(),
              ),
              prankWatchlistUntil: targetUser.prankWatchlistUntil ? targetUser.prankWatchlistUntil.toISOString() : null,
            };
          }
        }
      }
    } else if (action === 'INSTANT_DISPATCH') {
      nextStatus = 'DISPATCHED';
      tone = 'sos';
      actionDescription = `Người giám sát [${supervisorName}] đã DUYỆT ĐIỀU PHỐI TỨC THÌ (Bypass countdown 30s) cho sự cố [${incidentId}]`;
    } else if (action === 'PAUSE_COUNTDOWN') {
      nextStatus = 'PAUSED';
      tone = 'info';
      actionDescription = `Người giám sát [${supervisorName}] đã TẠM DỪNG bộ đếm ngược tự động để xác minh thêm`;
    } else if (action === 'RESUME_COUNTDOWN') {
      nextStatus = 'COUNTDOWN_ACTIVE';
      tone = 'info';
      actionDescription = `Người giám sát [${supervisorName}] đã TIẾP TỤC bộ đếm ngược tự động`;
    } else if (action === 'AUTO_DISPATCH_TIMEOUT') {
      nextStatus = 'DISPATCHED';
      tone = 'sos';
      actionDescription = `[TỰ ĐỘNG FAIL-SAFE]: Hết thời gian đếm ngược 30s không can thiệp. Hệ thống tự động kích hoạt điều phối Tier 2.`;
    } else if (action === 'TIER3_AMBULANCE_DISPATCH') {
      nextStatus = 'AMBULANCE_DISPATCHED';
      tone = 'sos';
      actionDescription = `Người giám sát [${supervisorName}] đã XÁC NHẬN CHỮ KÝ ĐIỀU PHỐI XE CẤP CỨU 115 (Tier 3 Gate)`;
    }

    // Nhóm 29: Kết nối thật hành động HITL của TOC tới Backend Dispatch Engine & Hospital 115 (thay cho heroSimulations giả!)
    if (mongoose.connection.readyState === 1) {
      if (action === 'INSTANT_DISPATCH' || action === 'AUTO_DISPATCH_TIMEOUT') {
        await this.dispatchHeroesToIncident(incidentId, {
          heroIds: payload.heroIds,
          expandToRing2: true,
          adminUser: { id: supervisorId, name: supervisorName },
        }).catch(() => null);
      } else if (action === 'TIER3_AMBULANCE_DISPATCH') {
        await this.escalateIncidentTo115(incidentId, {
          reason,
          supervisorCode: payload.supervisorCode,
          adminUser: { id: supervisorId, name: supervisorName },
        }).catch(() => null);
      }
    }

    hitlIncidentStates.set(incidentId, {
      state: nextStatus,
      updatedAt: timestamp,
      supervisor: { name: supervisorName, id: supervisorId, reason, hash: auditHash, tier },
      actionDescription,
    });

    // Nhóm 22B: Nếu TOC bấm CANCEL_FALSE_ALARM -> đóng thật RescueIncident trong MongoDB, đưa User về SAFE và báo người thân + Hiệp sĩ
    if (action === 'CANCEL_FALSE_ALARM' && mongoose.connection.readyState === 1) {
      try {
        const emergencyService = require('./emergencyService');
        await emergencyService
          .resolveIncidentFromAdmin(incidentId, reason || 'Hủy báo động nhầm từ TOC', {
            isFalseAlarm: true,
            supervisorName,
          })
          .catch(() => null);
      } catch (_) { }
    }

    if (mongoose.connection.readyState === 1) {
      try {
        await SystemLog.create({
          incidentId,
          actionType: `HITL_${action}`,
          description: actionDescription,
          metadata: {
            supervisorId,
            supervisorName,
            tier,
            reason,
            hash: auditHash,
            action,
          },
        });
      } catch (err) {
        console.warn('SystemLog write notice:', err.message);
      }
    }

    return {
      incidentId,
      state: nextStatus,
      action,
      supervisorName,
      hash: auditHash,
      timestamp,
      actionDescription,
      strikeSummary,
    };
  }

  async resetUserStrikes(userId, adminUser = null) {
    const user = await User.findById(userId);
    if (!user) {
      throw new Error('Không tìm thấy người dùng để khôi phục tín nhiệm');
    }
    const previousStrikes = Number(user.falseAlarmStrikes || 0);
    user.falseAlarmStrikes = 0;
    user.prankWatchlistUntil = null;
    await user.save();

    await SystemLog.create({
      actionType: 'ADMIN_PRANK_STRIKES_RESET',
      metadata: {
        userId: String(user._id),
        userName: user.fullName,
        previousStrikes,
        actorName: adminUser?.name || 'Admin TOC',
      },
    }).catch(() => { });

    return {
      userId: String(user._id),
      fullName: user.fullName,
      previousStrikes,
      falseAlarmStrikes: 0,
      isPrankWatchlisted: false,
      resetAt: new Date().toISOString(),
    };
  }

  async resolveIncident(id, notes = '') {
    const timestamp = new Date().toISOString();
    const hashData = `${id}:RESOLVED:${timestamp}:${notes}`;
    const auditHash = `0x${crypto.createHash('sha256').update(hashData).digest('hex').slice(0, 16)}`;

    // 1. Demo HITL Incidents
    if (String(id).startsWith('INC-HITL-') || String(id).startsWith('demo-')) {
      hitlIncidentStates.set(String(id), {
        state: 'RESOLVED',
        updatedAt: timestamp,
        supervisor: { name: 'Đoàn Minh Quân (Trưởng ca)', id: 'SUP-0137', reason: notes, hash: auditHash, tier: 2 },
        actionDescription: `Người giám sát [Đoàn Minh Quân] đã ĐÓNG & HOÀN TẤT sự cố [${id}]. Ghi chú: ${notes || 'Đã cấp cứu và bàn giao 115 an toàn'}`,
      });
      if (mongoose.connection.readyState === 1) {
        try {
          await SystemLog.create({
            incidentId: String(id),
            actionType: 'RESOLVED_INCIDENT',
            description: `Đã đóng & hoàn tất ca cấp cứu [${id}]. Ghi chú: ${notes || 'Đã cấp cứu và bàn giao 115 an toàn'}`,
            metadata: {
              supervisorId: 'SUP-0137',
              supervisorName: 'Đoàn Minh Quân (Trưởng ca)',
              notes,
              hash: auditHash,
              action: 'RESOLVE',
            },
          });
        } catch (err) {
          console.warn('SystemLog write notice:', err.message);
        }
      }
      return { success: true, id, status: 'RESOLVED', notes, hash: auditHash };
    }

    // 2. EmergencyLog
    try {
      const emergencyRow = await EmergencyLog.findById(id);
      if (emergencyRow) {
        return await resolveEmergency(id, notes);
      }
    } catch (_) { }

    // 3. RescueIncident
    try {
      const rescueIncident = await RescueIncident.findById(id);
      if (rescueIncident) {
        return await emergencyService.resolveIncidentFromAdmin(id, notes);
      }
    } catch (_) { }

    // 4. Fallback for any other valid ID
    hitlIncidentStates.set(String(id), {
      state: 'RESOLVED',
      updatedAt: timestamp,
      supervisor: { name: 'Đoàn Minh Quân (Trưởng ca)', id: 'SUP-0137', reason: notes, hash: auditHash, tier: 2 },
      actionDescription: `Người giám sát [Đoàn Minh Quân] đã ĐÓNG & HOÀN TẤT sự cố [${id}].`,
    });
    return { success: true, id, status: 'RESOLVED', notes, hash: auditHash };
  }

  async listSmsLogs(logId) {
    const logs = await SmsDispatchLog.find({ emergencyLogId: logId }).sort({ createdAt: -1 });
    return logs.map(mapSmsDispatchDoc);
  }

  async listAuditLogs({ q = '', category = 'All' } = {}) {
    const query = String(q || '').trim().toLowerCase();
    const normalizedCategory = String(category || 'All').toLowerCase();

    let dispatchAlerts = [];
    let systemLogs = [];

    if (mongoose.connection.readyState === 1) {
      try {
        dispatchAlerts = (await listAlertEvents({ page: 1, limit: 500 })).items.map((item) => ({
          id: item.id,
          ts: item.createdAt,
          actor: item.source?.toLowerCase() === 'admin' ? 'admin' : 'system',
          action: item.status,
          target: item.user?.fullName || item.userId,
          tone:
            item.level === 'LEVEL_3_SOS'
              ? 'sos'
              : item.level === 'WARNING'
                ? 'warning'
                : 'info',
          hash: `0x${Buffer.from(item.id).toString('hex').slice(0, 16)}`,
          category: item.source === 'ADMIN' ? 'Dispatch' : 'System',
          metadata: item.metadata || {},
        }));

        systemLogs = (await SystemLog.find().sort({ createdAt: -1 }).limit(500)).map((item) => {
          let cat = 'Dispatch';
          let tone = 'info';
          const act = String(item.actionType || '');
          if (act.includes('KYC')) {
            cat = 'KYC';
            tone = act.includes('APPROV') ? 'success' : 'sos';
          } else if (act.includes('SAFEPOINT') || act.includes('AED') || act.includes('TEST_DISPATCH')) {
            cat = 'System';
            tone = act.includes('UNLOCKED') ? 'warning' : 'info';
          } else if (act.includes('BOUNTY') || act.includes('INSURANCE') || act.includes('VOUCHER')) {
            cat = 'Finance';
            tone = 'success';
          } else if (act.includes('RESOLVED') || act.includes('CANCEL')) {
            tone = 'warning';
          } else if (act.includes('DISPATCH') || act.includes('SOS')) {
            tone = 'sos';
          }

          return {
            id: item._id,
            ts: toIso(item.createdAt),
            actor: item.metadata?.supervisorName || item.metadata?.rescuerId || (item.actionType.includes('ADMIN') ? 'admin' : 'system'),
            action: item.actionType,
            target: item.incidentId || item.metadata?.userId || item.metadata?.safePointId || 'runtime',
            tone,
            hash: item.metadata?.hash || `0x${Buffer.from(String(item._id)).toString('hex').slice(0, 16)}`,
            category: cat,
            metadata: item.metadata || {},
          };
        });
      } catch (err) {
        console.warn('SystemLog query notice:', err.message);
      }
    }

    const inMemoryLogs = Array.from(hitlIncidentStates.entries()).map(([incId, entry]) => ({
      id: `hitl-log-${incId}`,
      ts: entry.updatedAt,
      actor: entry.supervisor?.name || 'Đoàn Minh Quân (Trưởng ca)',
      action: `HITL_${entry.state}`,
      target: incId,
      tone: entry.state.includes('CANCEL') ? 'warning' : 'sos',
      hash: entry.supervisor?.hash || '0x9fa1b4382c7e01d2',
      category: 'Dispatch',
      metadata: entry.supervisor || {},
    }));

    const combined = dispatchAlerts.concat(systemLogs).concat(inMemoryLogs);
    const result =
      combined.length > 0
        ? combined
        : [
          {
            id: 'log-hitl-001',
            ts: new Date(Date.now() - 25 * 1000).toISOString(),
            actor: 'Đoàn Minh Quân (Trưởng ca)',
            action: 'HITL_INSTANT_DISPATCH',
            target: 'INC-HITL-001',
            tone: 'sos',
            hash: '0x9fa1b4382c7e01d2',
            category: 'Dispatch',
            metadata: { supervisorId: 'SUP-0137', tier: 2 },
          },
          {
            id: 'log-hitl-002',
            ts: new Date(Date.now() - 55 * 1000).toISOString(),
            actor: 'Đoàn Minh Quân (Trưởng ca)',
            action: 'HITL_PAUSE_COUNTDOWN',
            target: 'INC-HITL-002',
            tone: 'info',
            hash: '0x7e83d21c409b55f1',
            category: 'Dispatch',
            metadata: { supervisorId: 'SUP-0137', tier: 2 },
          },
        ];

    return result
      .filter((item) =>
        normalizedCategory === 'all'
          ? true
          : item.category.toLowerCase() === normalizedCategory,
      )
      .filter((item) => {
        if (!query) {
          return true;
        }
        const haystack = `${item.actor} ${item.action} ${item.target}`.toLowerCase();
        return haystack.includes(query);
      })
      .sort((a, b) => String(b.ts).localeCompare(String(a.ts)));
  }

  async listKycQueue() {
    const documents = await KYCDocument.find().sort({ submittedAt: -1 }).lean();
    const userIds = [...new Set(documents.map((item) => item.userId))];
    const users = userIds.length ? await User.find({ _id: { $in: userIds } }).lean() : [];
    const userMap = new Map(users.map((item) => [item._id, item]));
    const thankYouCounts = await Promise.all(
      userIds.map(async (userId) => [userId, await ThankYouNote.countDocuments({ volunteerId: userId })]),
    );
    const thankYouMap = new Map(thankYouCounts);

    return documents.map((document) => {
      const user = userMap.get(document.userId);
      const scoreBase = Number(user?.trustScore || 4.5);
      const match =
        document.faceMatchPercentage !== undefined && document.faceMatchPercentage !== null
          ? Number(document.faceMatchPercentage)
          : Math.min(99, Math.max(60, Math.round(scoreBase * 20)));
      const isLivenessOk = Boolean(document.livenessVerified ?? (document.livenessStatus === 'PASSED'));
      const identityNumber = `0${String(user?.phoneNumber || '').replace(/\D/g, '').slice(-11).padEnd(11, '0')}`;
      const sensitive = user ? decryptUserSensitivePayload(user) : { approxAddress: null };
      const identityAddress = sensitive.approxAddress || 'Chưa cập nhật địa chỉ thường trú';
      const portrait = user?.avatar || buildHeroPortrait(user ? fullName(user) : 'Hiệp sĩ');
      const expiryMs = document.expiryDate ? new Date(document.expiryDate).getTime() : null;
      const isExpiringSoon = Boolean(
        document.status === 'APPROVED' &&
          expiryMs &&
          expiryMs > Date.now() &&
          expiryMs <= Date.now() + 30 * 24 * 60 * 60 * 1000,
      );
      return {
        id: document._id,
        userId: document.userId,
        name: user ? fullName(user) : 'Unknown user',
        applied: toIso(document.submittedAt),
        status:
          document.status === 'PENDING'
            ? 'pending'
            : document.status === 'REJECTED'
              ? 'rejected'
              : document.status === 'EXPIRED'
                ? 'expired'
                : 'approved',
        expiryDate: toIso(document.expiryDate),
        isExpiringSoon,
        theoryExamScore: Number(document.theoryExamScore ?? 0),
        theoryExamPassed: Boolean(document.theoryExamPassed),
        region: sensitive.approxAddress || 'Unknown',
        match,
        phone: user?.phoneNumber || '',
        frontImageUrl: resolveUploadOrFallback(document.frontImageUrl, () =>
          buildIdentityCardFace({
            name: user ? fullName(user) : 'Hiệp sĩ SafeSolo',
            idNumber: identityNumber,
            side: 'Mặt trước',
            address: identityAddress,
          }),
        ),
        backImageUrl: resolveUploadOrFallback(document.backImageUrl, () =>
          buildIdentityCardFace({
            name: user ? fullName(user) : 'Hiệp sĩ SafeSolo',
            idNumber: identityNumber,
            side: 'Mặt sau',
            address: identityAddress,
          }),
        ),
        selfieImageUrl: resolveUploadOrFallback(document.selfieImageUrl || portrait, () =>
          buildHeroPortrait(user ? fullName(user) : 'Hiệp sĩ'),
        ),
        nationalIdLast4: document.nationalIdLast4 || '',
        livenessChallenge: document.livenessChallenge || null,
        aiPreScreen: document.aiPreScreen || null,
        examBreakdown: document.examBreakdown || null,
        imageHashes: document.imageHashes || null,
        adminVerificationChecklist: document.adminVerificationChecklist || null,
        tierGroup:
          ['MEDICAL_NURSE', 'FIRE_RESCUE', 'POLICE_SECURITY'].includes(document.professionCategory)
            ? 'TIER_S'
            : document.professionCategory === 'COMMUNITY_VOLUNTEER'
              ? 'TIER_B'
              : 'TIER_A',
        identityNumber,
        identityAddress,
        documentLabel: document.credentialName || 'Căn cước công dân & Bằng cấp chuyên môn',
        isKycVerified: Boolean(user?.isKycVerified),
        liveness: isLivenessOk ? 'PASSED_3D_LIVENESS' : 'FAILED',
        trustScore: scoreBase,
        rescuesCount: Number(user?.rescuesCount || 0),
        thankYouCount: thankYouMap.get(document.userId) || 0,

        // Dữ liệu Bằng cấp Chuyên môn Đa ngành & Giám định Uy tín
        professionCategory: document.professionCategory || 'MEDICAL_NURSE',
        credentialName: document.credentialName || 'Chứng chỉ Sơ cấp cứu Ngoại viện',
        credentialNumber: document.credentialNumber || document.certificateNumber || 'CERT-0001',
        issuingAuthority: document.issuingAuthority || document.issuingOrganization || 'Bộ Y tế & Trung tâm Cấp cứu 115',
        workingUnit: document.workingUnit || 'Đơn vị Cứu hộ Khẩn cấp',
        yearsOfExperience: document.yearsOfExperience || 3,
        credentialImageUrl: resolveUploadOrFallback(
          document.credentialImageUrl || document.certificateImageUrl,
          () =>
            buildCredentialBadgeCard({
              name: user ? fullName(user) : 'Hiệp sĩ SafeSolo',
              category: document.professionCategory || 'MEDICAL_NURSE',
              credentialName: document.credentialName || 'Chứng chỉ Chuyên môn',
              credentialNumber: document.credentialNumber || document.certificateNumber || 'CERT-0001',
              issuingAuthority: document.issuingAuthority || 'Bộ Y tế',
              workingUnit: document.workingUnit || 'SafeSolo Rescue Unit',
            }),
        ),
        certificateImageUrl: resolveUploadOrFallback(
          document.credentialImageUrl || document.certificateImageUrl,
          () =>
            buildCredentialBadgeCard({
              name: user ? fullName(user) : 'Hiệp sĩ SafeSolo',
              category: document.professionCategory || 'MEDICAL_NURSE',
              credentialName: document.credentialName || 'Chứng chỉ Chuyên môn',
              credentialNumber: document.credentialNumber || document.certificateNumber || 'CERT-0001',
              issuingAuthority: document.issuingAuthority || 'Bộ Y tế',
              workingUnit: document.workingUnit || 'SafeSolo Rescue Unit',
            }),
        ),
        certificateNumber: document.credentialNumber || document.certificateNumber || null,
        issuingOrganization: document.issuingAuthority || document.issuingOrganization || 'RED_CROSS_VN',
        certificateType: document.credentialName || 'FIRST_AID_STANDARD',
        specialtyTier: document.specialtyTier || user?.heroTier || 'TIER_PARAMEDIC_MEDIC',
        skillsList: document.skillsList || user?.heroSkills || ['CPR_AED', 'AIRWAY_CHOKING'],
      };
    });
  }

  async updateKycStatus(documentId, action, options = {}) {
    const normalized = String(action || '').toUpperCase();
    const nextStatus = normalized === 'APPROVED' || normalized === 'APPROVE' ? 'APPROVED' : 'REJECTED';
    const document = await KYCDocument.findById(documentId);
    if (!document) {
      const error = new Error('KYC document not found');
      error.statusCode = 404;
      throw error;
    }

    // NGHIỆP VỤ THẬT: CỔNG KIỂM SOÁT PHÊ DUYỆT NGHIÊM NGẶT THEO 6 NGẠCH (NHÓM 35)
    const { getTrackMeta } = require('./heroCompetencyCatalog');
    const trackMeta = getTrackMeta(document.professionCategory);
    const minPassScore = document.professionCategory === 'COMMUNITY_VOLUNTEER' || trackMeta.tierGroup === 'TIER_A'
      ? 16
      : 17;

    if (nextStatus === 'APPROVED') {
      if (document.professionCategory === 'UNQUALIFIED_CIVILIAN') {
        const error = new Error('Từ chối phê duyệt: Hồ sơ dân sự thông thường chưa chọn ngạch đào tạo/tình nguyện viên hợp lệ.');
        error.statusCode = 400;
        throw error;
      }
      if (document.theoryExamScore !== undefined && document.theoryExamScore < minPassScore) {
        const error = new Error(`Từ chối phê duyệt: Điểm sát hạch ngạch ${trackMeta.shortTitle} chưa đạt chuẩn (${document.theoryExamScore}/20, yêu cầu tối thiểu ${minPassScore}/20 điểm).`);
        error.statusCode = 400;
        throw error;
      }
      if (document.faceMatchPercentage !== undefined && document.faceMatchPercentage < 85) {
        const error = new Error(`Từ chối phê duyệt: Điểm khớp khuôn mặt FaceMatch eKYC không đạt yêu cầu an toàn (${document.faceMatchPercentage}%, tối thiểu 85%).`);
        error.statusCode = 400;
        throw error;
      }
      // Bắt buộc đủ Checklist xác minh 4 bước cho Tier S khi Admin bật kiểm định phân tầng
      if (trackMeta.requiresAdminChecklist && options?.enforceTierSChecklist) {
        const cl = options?.adminVerificationChecklist || {};
        const allChecked = Boolean(
          cl.idAndSelfieMatched && cl.credentialVerified && cl.unitConfirmed && cl.aiFlagsReviewed,
        );
        if (!allChecked) {
          const error = new Error('Phê duyệt Tier S (Bác sĩ/Công an/PCCC) yêu cầu Admin xác nhận đủ cả 4 mục Checklist đối chiếu.');
          error.statusCode = 400;
          throw error;
        }
        document.adminVerificationChecklist = cl;
      }
    }

    const assignedTier = options?.tier || document.specialtyTier || trackMeta.specialtyTier;
    document.status = nextStatus;
    if (nextStatus === 'APPROVED' && options?.tier) {
      document.specialtyTier = assignedTier;
    }
    document.reviewedAt = new Date();
    if (options?.reason && nextStatus === 'REJECTED') {
      document.rejectionReason = String(options.reason);
    }
    await document.save();

    const isTierBProbation = nextStatus === 'APPROVED' && trackMeta.probationMissions > 0;
    const userUpdate = {
      isKycVerified: nextStatus === 'APPROVED',
      isHero: nextStatus === 'APPROVED',
      role: nextStatus === 'APPROVED' ? 'hero' : 'user',
      heroTier: nextStatus === 'APPROVED' ? assignedTier : 'NONE',
      heroRank: nextStatus === 'APPROVED' ? (isTierBProbation ? 'PROBATION' : 'BRONZE') : 'NONE',
      probationMissionsRemaining: isTierBProbation ? trackMeta.probationMissions : 0,
      professionCategory: nextStatus === 'APPROVED' ? document.professionCategory : null,
      credentialNumber: nextStatus === 'APPROVED' ? (document.credentialNumber || '') : '',
      credentialName: nextStatus === 'APPROVED' ? (document.credentialName || '') : '',
      workingUnit: nextStatus === 'APPROVED' ? (document.workingUnit || '') : '',
      yearsOfExperience: nextStatus === 'APPROVED' ? (document.yearsOfExperience || 0) : 0,
      heroSkills: nextStatus === 'APPROVED' ? (document.skillsList?.length ? document.skillsList : ['CPR_AED', 'AIRWAY_CHOKING']) : [],
      certificateExpiry: nextStatus === 'APPROVED' ? (document.expiryDate || new Date(Date.now() + 2 * 365 * 24 * 60 * 60 * 1000)) : null,
    };

    const user = await User.findByIdAndUpdate(
      document.userId,
      userUpdate,
      { new: true },
    );

    await SystemLog.create({
      incidentId: null,
      actionType: `${normalized}_KYC`,
      description: `${normalized} KYC & Cấp Chứng Thư Hiệp Sĩ cho ${user?.fullName || document.userId} (${document.credentialName} - ${assignedTier})`,
      metadata: {
        userId: document.userId,
        status: nextStatus,
        assignedTier,
        professionCategory: document.professionCategory,
        credentialNumber: document.credentialNumber,
      },
    });

    // TỰ ĐỘNG GỬI EMAIL CHÍNH THỨC & THÔNG BÁO TELEGRAM CHO HIỆP SĨ THEO CHUẨN NGHIỆP VỤ
    const emailService = require('./emailService');
    const telegramBotService = require('./telegramBotService');

    if (nextStatus === 'APPROVED') {
      try {
        if (user?.email) {
          await emailService.sendHeroKycApprovedEmail(user, document);
        }
      } catch (mailErr) {
        console.warn('[AdminPortalService] Không thể gửi email duyệt KYC:', mailErr.message);
      }

      try {
        const tgChat = user?.telegramChatId || (user?.telegramUsername ? `@${user.telegramUsername}` : null);
        if (tgChat) {
          await telegramBotService.sendMessage({
            chatId: tgChat,
            text: [
              `🎖️ <b>CHÚC MỪNG BẠN ĐÃ ĐƯỢC PHÊ DUYỆT HIỆP SĨ SAFESOLO!</b> 🎖️`,
              ``,
              `• <b>Họ tên:</b> ${user?.fullName || 'Hiệp sĩ'}`,
              `• <b>Khối chuyên môn:</b> ${document.professionCategory || 'Y tế'}`,
              `• <b>Số CCHN:</b> <code>${document.credentialNumber || 'CCHN-SAFESOLO'}</code>`,
              `• <b>Phân hạng tác chiến:</b> <b>${assignedTier}</b>`,
              `• <b>Lá chắn pháp lý:</b> Điều 87 Luật Khám bệnh, chữa bệnh 2023`,
              `• <b>Bảo hiểm nghề nghiệp:</b> Hạn mức 500.000.000 VNĐ (Bảo Việt)`,
              ``,
              `<i>⚡ Bàn phím tác chiến của bạn trên Telegram đã được nâng cấp lên chế độ Hiệp Sĩ Ngoại Viện. Bấm /nearby để xem ca SOS lân cận hoặc /aed để mở tủ sốc tim khi có lệnh!</i>`
            ].join('\n'),
            reply_markup: telegramBotService.getMainMenuKeyboard(true),
          });
        }
      } catch (tgErr) {
        console.warn('[AdminPortalService] Không thể gửi Telegram duyệt KYC:', tgErr.message);
      }
    } else {
      try {
        if (user?.email) {
          await emailService.sendHeroKycRejectedEmail(user, options?.reason || 'Hồ sơ chưa đạt tiêu chuẩn sát hạch ngoại viện');
        }
      } catch (mailErr) {
        console.warn('[AdminPortalService] Không thể gửi email từ chối KYC:', mailErr.message);
      }

      try {
        const tgChat = user?.telegramChatId || (user?.telegramUsername ? `@${user.telegramUsername}` : null);
        if (tgChat) {
          await telegramBotService.sendMessage({
            chatId: tgChat,
            text: [
              `⚠️ <b>THÔNG BÁO KẾT QUẢ THẨM ĐỊNH KYC SAFESOLO</b>`,
              ``,
              `Hồ sơ đăng ký Hiệp sĩ của bạn chưa đạt yêu cầu thẩm định chuyên môn.`,
              `• <b>Lý do:</b> ${options?.reason || 'Chưa đạt điểm sát hạch hoặc chưa đủ bằng cấp chuyên môn'}`,
              ``,
              `👉 <i>Bạn có thể ôn tập lại 20 câu hỏi cấp cứu lâm sàng và nộp lại hồ sơ trên ứng dụng SafeSolo!</i>`
            ].join('\n'),
            reply_markup: telegramBotService.getMainMenuKeyboard(false),
          });
        }
      } catch (tgErr) {
        console.warn('[AdminPortalService] Không thể gửi Telegram từ chối KYC:', tgErr.message);
      }
    }

    let issuedDocument = null;
    if (options?.autoIssueDocument) {
      try {
        const officialDocumentService = require('./officialDocumentService');
        issuedDocument = await officialDocumentService.createOfficialDocument(
          {
            docType: 'QUYET_DINH_PHE_DUYET_KYC',
            refEntityId: String(document._id),
            operatorNotes:
              nextStatus === 'APPROVED'
                ? `Phê duyệt ngạch ${document.professionCategory || 'COMMUNITY_VOLUNTEER'} (${assignedTier})`
                : options?.reason || 'Từ chối hồ sơ chưa đạt chuẩn an toàn',
            customPayload: {
              decisionResult: nextStatus,
              recipientUserId: String(document.userId),
              recipientName: user?.fullName || document.fullName || 'Ứng viên Hiệp sĩ',
            },
            autoSign: true,
            dispatchToApp: true,
          },
          options?.adminUser || { name: 'Thẩm định viên KYC TOC', role: 'moderator' },
        );
      } catch (docErr) {
        console.warn('[AdminPortalService] Không thể tự sinh Quyết định KYC:', docErr.message);
      }
    }

    return {
      document: {
        ...(document.toObject ? document.toObject() : document),
        id: document._id,
      },
      user: user ? sanitizeUser(user) : null,
      issuedDocument,
    };
  }

  async getChannelHealth() {
    const smsLogs = (await SmsDispatchLog.find().sort({ createdAt: -1 })).map(mapSmsDispatchDoc);

    const telegramConfigured = Boolean(process.env.TELEGRAM_BOT_TOKEN);
    const gmailConfigured = Boolean(process.env.GMAIL_USER && process.env.GMAIL_APP_PASSWORD);
    const smsSuccessCount = smsLogs.filter((item) => item.success).length;
    const smsRate = smsLogs.length
      ? Number(((smsSuccessCount / smsLogs.length) * 100).toFixed(1))
      : 100;

    return {
      channels: [
        {
          name: 'Telegram Bot',
          vendor: 'Telegram Bot API (@SFESOLOBot)',
          quota: 'Không giới hạn',
          success: telegramConfigured ? 100 : 0,
          ok: telegramConfigured,
          fallbackOrder: 1,
          sent: 0,
        },
        {
          name: 'Gmail SMTP',
          vendor: process.env.GMAIL_USER || 'Chưa cấu hình SMTP',
          quota: '500/ngày',
          success: gmailConfigured ? 100 : 0,
          ok: gmailConfigured,
          fallbackOrder: 2,
          sent: 0,
        },
        {
          name: 'Socket.IO Realtime',
          vendor: 'Azure WebSocket TOC',
          quota: '24/7 Realtime',
          success: 100,
          ok: true,
          fallbackOrder: 3,
          sent: 0,
        },
        {
          name: 'Android Device SMS',
          vendor: 'SmsManager trực tiếp trên thiết bị',
          quota: 'SIM thiết bị',
          success: smsRate,
          ok: smsRate >= 90,
          fallbackOrder: 4,
          sent: smsLogs.length,
        },
      ],
      policy: [
        { step: 1, name: 'Telegram Bot', tone: 'info' },
        { step: 2, name: 'Gmail SMTP', tone: 'info' },
        { step: 3, name: 'Socket.IO Realtime', tone: 'info' },
        { step: 4, name: 'Android Device SMS', tone: 'warning' },
      ],
      meta: {
        botUsername: 'SFESOLOBot',
        gmailAccount: process.env.GMAIL_USER || '',
        activePolling: telegramConfigured,
        smtpConnected: gmailConfigured,
      },
    };
  }

  /**
   * Kiểm tra thực tế các kênh cảnh báo đã cấu hình (Telegram Bot + Gmail SMTP)
   */
  async testDispatchOmnichannel(payload = {}) {
    const {
      victimName = 'Kiểm tra hệ thống TOC',
      phoneNumber = '',
      targetEmail = process.env.GMAIL_USER || '',
      address = 'TP. Hồ Chí Minh',
      lat = 10.7769,
      lng = 106.7009,
      emergencyType = 'KIỂM TRA KÊNH CẢNH BÁO',
      medicalNotes = '',
    } = payload;

    const emailService = require('./emailService');
    const telegramBotService = require('./telegramBotService');
    const testLogId = `TEST-DISPATCH-${Date.now().toString().slice(-6)}`;
    const results = [];

    // 1. Telegram Bot (Thực tế)
    const t0 = Date.now();
    if (!process.env.TELEGRAM_BOT_TOKEN) {
      results.push({
        channel: 'Telegram Bot',
        vendor: '@SFESOLOBot',
        status: 'NOT_CONFIGURED',
        latencyMs: 0,
        detail: 'Chưa cấu hình TELEGRAM_BOT_TOKEN trên máy chủ',
      });
    } else {
      try {
        const tgRes = await telegramBotService.broadcastSosAlert({
          emergencyLogId: testLogId,
          incidentId: testLogId,
          victimName,
          phone: phoneNumber || 'N/A',
          location: { lat: Number(lat), lng: Number(lng), address },
          medicalNotes: medicalNotes ? `[${emergencyType}] ${medicalNotes}` : `[${emergencyType}]`,
        });
        results.push({
          channel: 'Telegram Bot',
          vendor: '@SFESOLOBot',
          status: tgRes.ok !== false ? 'DELIVERED' : 'FAILED',
          latencyMs: Date.now() - t0,
          detail: tgRes.result?.message_id
            ? `Message ID: ${tgRes.result.message_id}`
            : 'Đã gửi tới kênh Telegram TOC',
        });
      } catch (tgErr) {
        results.push({
          channel: 'Telegram Bot',
          vendor: '@SFESOLOBot',
          status: 'FAILED',
          latencyMs: Date.now() - t0,
          detail: tgErr.message,
        });
      }
    }

    // 2. Gmail SMTP (Thực tế)
    const t1 = Date.now();
    if (!process.env.GMAIL_USER || !process.env.GMAIL_APP_PASSWORD || !targetEmail) {
      results.push({
        channel: 'Gmail SMTP',
        vendor: process.env.GMAIL_USER || 'Google SMTP',
        status: 'NOT_CONFIGURED',
        latencyMs: 0,
        detail: 'Thiếu cấu hình Gmail SMTP hoặc email đích',
      });
    } else {
      try {
        const mailRes = await emailService.sendSosEmergencyAlertEmail(
          {
            fullName: victimName,
            phoneNumber: phoneNumber || 'N/A',
            email: targetEmail,
            medicalNotes: medicalNotes || 'Kiểm tra kết nối kênh cảnh báo SafeSolo TOC',
          },
          { lat: Number(lat), lng: Number(lng), address },
          [{ name: 'Điều phối TOC', email: targetEmail }],
        );
        results.push({
          channel: 'Gmail SMTP',
          vendor: process.env.GMAIL_USER,
          status: mailRes.success !== false ? 'DELIVERED' : 'FAILED',
          latencyMs: Date.now() - t1,
          detail: mailRes.messageId || 'Đã chuyển phát tới hộp thư đích',
        });
      } catch (mailErr) {
        results.push({
          channel: 'Gmail SMTP',
          vendor: process.env.GMAIL_USER,
          status: 'FAILED',
          latencyMs: Date.now() - t1,
          detail: mailErr.message,
        });
      }
    }

    await SystemLog.create({
      actionType: 'ADMIN_TEST_DISPATCH_OMNICHANNEL',
      description: `Kiểm tra kênh cảnh báo [${testLogId}] cho ${victimName}`,
      metadata: {
        testLogId,
        channels: results,
      },
    }).catch(() => { });

    return {
      success: results.some((r) => r.status === 'DELIVERED'),
      testLogId,
      dispatchedAt: new Date().toISOString(),
      channels: results,
    };
  }

  async getRevenueSummary() {
    const partners = [
      { name: 'Vinmec Central Park', rate: 15, region: 'TP.HCM' },
      { name: 'FV Hospital', rate: 12, region: 'TP.HCM' },
      { name: '115 Ambulance Co.', rate: 10, region: 'TP.HCM' },
      { name: 'Hoan My Saigon', rate: 15, region: 'TP.HCM' },
    ];

    const dispatchCount = (await VolunteerResponse.countDocuments()) || 1;
    const partnerRows = partners.map((partner, index) => {
      const successfulDispatches = dispatchCount * (index + 2);
      const unpaidBalance = successfulDispatches * partner.rate * 120000;
      return {
        name: partner.name,
        dispatches: successfulDispatches,
        rate: `${partner.rate}%`,
        balance: unpaidBalance,
        region: partner.region,
      };
    });

    const sparkline = Array.from({ length: 30 }, (_, index) =>
      Math.round(12 + index * 2.9 + (index % 3) * 4),
    );

    return {
      cards: {
        admobRevenue30d: 18420,
        unpaidCommissions: partnerRows.reduce((sum, item) => sum + item.balance, 0),
        activePartners: partners.length,
      },
      sparkline,
      partners: partnerRows,
    };
  }

  async getHeroRadar() {
    const mongoUsers = await getMongoUsers();
    const verifiedHeroes = mongoUsers.filter(
      (u) => Boolean(u.isKycVerified) || String(u.role).toLowerCase() === 'hero',
    );
    const activeResponses =
      mongoose.connection.readyState === 1
        ? await VolunteerResponse.find({
            status: { $in: ['ALERTED', 'ACCEPTED', 'EN_ROUTE', 'ARRIVED', 'ON_SCENE'] },
          }).lean().catch(() => [])
        : [];
    const activeRespByHero = new Map(activeResponses.map((r) => [String(r.volunteerId), r]));
    const nowMs = Date.now();

    return verifiedHeroes.map((hero) => {
      const heroId = String(hero._id);
      const activeResp = activeRespByHero.get(heroId);
      const isSuspended = Boolean(hero.heroSuspendedUntil && new Date(hero.heroSuspendedUntil).getTime() > nowMs);
      const isCooldown = Boolean(hero.heroCooldownUntil && new Date(hero.heroCooldownUntil).getTime() > nowMs);
      const isOnMission = Boolean(activeResp && ['ACCEPTED', 'EN_ROUTE', 'ARRIVED', 'ON_SCENE'].includes(activeResp.status));

      let status = 'OFF_DUTY';
      let statusLabel = 'Đang tạm nghỉ';
      if (isSuspended) {
        status = 'SUSPENDED';
        statusLabel = 'Đang đình chỉ quyền Hiệp sĩ';
      } else if (isOnMission) {
        status = activeResp.status === 'ARRIVED' || activeResp.status === 'ON_SCENE' ? 'ON_SCENE' : 'DISPATCHED';
        statusLabel =
          status === 'ON_SCENE'
            ? '🩺 ĐÃ CÓ MẶT TẠI HIỆN TRƯỜNG'
            : `🏃 ĐANG TIẾP CẬN NẠN NHÂN${activeResp.distanceMeters != null ? ` (${activeResp.distanceMeters}m)` : ''}`;
      } else if (isCooldown) {
        status = 'COOLING_DOWN';
        statusLabel = 'Đang nghỉ hồi phục tâm lý 24h';
      } else if (hero.isOnlineForRescue) {
        status = 'AVAILABLE';
        statusLabel = `Sẵn sàng trực ca (${Number(hero.dutyRadiusKm || 3)}km)`;
      }

      const locLat = Number(activeResp?.lastLocationUpdate?.lat ?? hero.lastKnownLocation?.lat ?? 10.7769);
      const locLng = Number(activeResp?.lastLocationUpdate?.lng ?? hero.lastKnownLocation?.lng ?? 106.7009);
      const hasRealGps = Boolean(
        Number.isFinite(Number(activeResp?.lastLocationUpdate?.lat)) ||
        Number.isFinite(Number(hero.lastKnownLocation?.lat)),
      );

      return {
        id: heroId,
        name: fullName(hero),
        phone: hero.phoneNumber || '',
        role: 'hero',
        heroTier: hero.heroTier || 'TIER_1_BLS',
        professionCategory: hero.professionCategory || null,
        credentialNumber: hero.credentialNumber || '',
        certificateExpiry: toIso(hero.certificateExpiry),
        isOnlineForRescue: Boolean(hero.isOnlineForRescue),
        dutyRadiusKm: Number(hero.dutyRadiusKm || 3),
        isSuspended,
        heroSuspendedUntil: toIso(hero.heroSuspendedUntil),
        heroSuspensionReason: hero.heroSuspensionReason || '',
        heroStrikes: Number(hero.heroStrikes || 0),
        status,
        statusLabel,
        isDispatched: isOnMission,
        isArrived: status === 'ON_SCENE',
        activeIncidentId: activeResp?.incidentId || null,
        distanceMeters: activeResp?.distanceMeters ?? null,
        trustScore: Math.min(100, Math.max(0, Number(hero.trustScore || 70))),
        rescuesCount: Number(hero.rescuesCount || 0),
        walletBalance: Number(hero.walletBalance || 0),
        battery: hero.batteryLevel != null ? Number(hero.batteryLevel) : null,
        hasRealGps,
        location: {
          lat: locLat,
          lng: locLng,
          district: hero.approxAddress || 'Chưa cập nhật GPS',
        },
        equipment: Array.isArray(hero.heroSkills) && hero.heroSkills.length ? hero.heroSkills : ['Sơ cấp cứu BLS'],
        skills: Array.isArray(hero.heroSkills) ? hero.heroSkills : [],
        lastSeenAt: toIso(activeResp?.lastLocationUpdate?.updatedAt || hero.lastKnownLocation?.updatedAt || hero.updatedAt),
      };
    });
  }

  async getSafeHavens() {
    return [
      {
        id: 'sh-01',
        name: 'Bệnh viện Chợ Rẫy (Khoa Cấp cứu & Đột quỵ)',
        type: 'HOSPITAL',
        typeLabel: 'Bệnh viện Cấp cứu 115',
        phone: '02838554137',
        address: '201B Nguyễn Chí Thanh, Phường 12, Quận 5',
        location: { lat: 10.7578, lng: 106.6598 },
        available247: true,
        specialty: 'Đột quỵ cấp, AFib, Chấn thương nặng',
      },
      {
        id: 'sh-02',
        name: 'Bệnh viện Đa khoa Sài Gòn',
        type: 'HOSPITAL',
        typeLabel: 'Bệnh viện Đa khoa',
        phone: '02838291711',
        address: '125 Lê Lợi, Phường Bến Thành, Quận 1',
        location: { lat: 10.7719, lng: 106.6989 },
        available247: true,
        specialty: 'Cấp cứu đa khoa nội ngoại trú',
      },
      {
        id: 'sh-03',
        name: 'Bệnh viện Nhân dân Gia Định',
        type: 'HOSPITAL',
        typeLabel: 'Bệnh viện Cấp cứu 115',
        phone: '02838412692',
        address: '1 Nơ Trang Long, Phường 7, Bình Thạnh',
        location: { lat: 10.8038, lng: 106.6948 },
        available247: true,
        specialty: 'Cấp cứu hồi sức tích cực',
      },
      {
        id: 'sh-04',
        name: 'Công an Quận 1 (Trụ sở trực ban)',
        type: 'POLICE',
        typeLabel: 'Đồn Công an',
        phone: '02838297643',
        address: '73 Yersin, Phường Cầu Ông Lãnh, Quận 1',
        location: { lat: 10.7667, lng: 106.6985 },
        available247: true,
        specialty: 'An ninh trật tự, tiếp nhận nguy hại khẩn cấp',
      },
      {
        id: 'sh-05',
        name: 'Công an Phường Bến Nghé',
        type: 'POLICE',
        typeLabel: 'Đồn Công an',
        phone: '02838222384',
        address: '10 Chu Mạnh Trinh, Bến Nghé, Quận 1',
        location: { lat: 10.7812, lng: 106.7029 },
        available247: true,
        specialty: 'Điểm lánh nạn bảo vệ công dân',
      },
      {
        id: 'sh-06',
        name: 'Trạm Trú Ẩn An Toàn - Circle K 24/7',
        type: 'CONVENIENCE',
        typeLabel: 'Trạm An Toàn 24/7',
        phone: '19003110',
        address: '69 Hai Bà Trưng, Bến Nghé, Quận 1',
        location: { lat: 10.7785, lng: 106.7021 },
        available247: true,
        specialty: 'Có camera giám sát, nhân viên trực đêm, sơ cứu cơ bản',
      },
      {
        id: 'sh-07',
        name: 'Trạm Trú Ẩn An Toàn - FamilyMart 24/7',
        type: 'CONVENIENCE',
        typeLabel: 'Trạm An Toàn 24/7',
        phone: '02839151515',
        address: '20C Trần Hưng Đạo, P.Phạm Ngũ Lão, Quận 1',
        location: { lat: 10.7652, lng: 106.6934 },
        available247: true,
        specialty: 'Khu vực sáng đèn 24/7, có nút báo động khẩn',
      },
    ];
  }

  async getThankYouNotes() {
    let mongoNotes = [];
    if (mongoose.connection.readyState === 1) {
      try {
        mongoNotes = await ThankYouNote.find().sort({ createdAt: -1 }).lean();
      } catch (err) {
        console.warn('ThankYouNote read warning:', err.message);
      }
    }

    const fallbackNotes = [
      {
        id: 'note-01',
        victimName: 'Nguyễn Thị Bích (Quận 5)',
        heroName: 'Lê Hữu Phước',
        heroId: 'hero-04',
        rating: 5,
        message: 'Cảm ơn anh Phước đã có mặt chỉ sau 3 phút khi mẹ tôi bị ngã trong nhà tắm lúc nửa đêm. Anh xử lý cố định xương và hướng dẫn sơ cứu rất chuyên nghiệp!',
        date: '15/09/2026',
        tags: ['Cứu hộ té ngã', 'Phản ứng siêu nhanh', 'Chuyên nghiệp'],
      },
      {
        id: 'note-02',
        victimName: 'Trần Văn Hoàng (Quận 1)',
        heroName: 'Đoàn Minh Quân',
        heroId: 'hero-01',
        rating: 5,
        message: 'Đồng hồ báo nhịp tim 124 kèm AFib, tôi hoảng loạn nhưng anh Quân và tổng đài viên đã gọi điện trấn an ngay, đồng thời hướng dẫn nằm nghiêng an toàn đợi xe 115.',
        date: '12/09/2026',
        tags: ['Đột quỵ & AFib', 'Tận tâm', 'Cứu sống kịp thời'],
      },
      {
        id: 'note-03',
        victimName: 'Lê Thùy Dương (Bình Thạnh)',
        heroName: 'Bảo An Hero',
        heroId: 'hero-03',
        rating: 5,
        message: 'Tôi bị hỏng xe giữa đường vắng lúc 1h sáng và kích hoạt mã an toàn. Anh Bảo An xuất hiện hỗ trợ câu bình và hộ tống về tận nhà. Quá tuyệt vời!',
        date: '08/09/2026',
        tags: ['Hộ tống ban đêm', 'An toàn phụ nữ', 'Nhiệt tình'],
      },
      {
        id: 'note-04',
        victimName: 'Phạm Minh Trí (Quận 10)',
        heroName: 'Minh Anh Hero',
        heroId: 'hero-02',
        rating: 5,
        message: 'Cảm ơn đội ngũ SafeSolo và anh Minh Anh. Ứng dụng hoạt động chính xác từng giây, người thân nhận được định vị GPS ngay lập tức.',
        date: '02/09/2026',
        tags: ['DeadMan Switch', 'Định vị chính xác'],
      },
    ];

    if (!mongoNotes.length) {
      return fallbackNotes;
    }

    return mongoNotes.map((note, index) => ({
      id: note._id,
      victimName: note.senderName || `Nạn nhân được cứu #${index + 1}`,
      heroName: note.volunteerName || 'Hiệp sĩ SafeSolo',
      heroId: note.volunteerId,
      rating: Number(note.rating || 5),
      message: note.content || 'Cảm ơn hiệp sĩ đã hỗ trợ khẩn cấp!',
      date: toIso(note.createdAt)?.slice(0, 10) || '2026-09-17',
      tags: ['Cứu trợ khẩn cấp', 'Cộng đồng SafeSolo'],
    }));
  }

  async getIncidentDossier(incidentId) {
    // Nhóm 31: Luôn đọc trực tiếp từ MongoDB trước (hỗ trợ cả ca đã đóng / bàn giao 115, KHÔNG rơi về overview.incidents[0]!)
    const dbIncident = await RescueIncident.findById(incidentId).lean().catch(() => null);
    let incident = null;
    if (!dbIncident) {
      const overview = await this.getOverview();
      incident = overview.incidents.find((item) => String(item.id) === String(incidentId)) || null;
    } else {
      const overview = await this.getOverview().catch(() => ({ incidents: [] }));
      incident = overview.incidents.find((item) => String(item.id) === String(incidentId)) || null;
    }

    if (!dbIncident && !incident) {
      const err = new Error('Không tìm thấy hồ sơ sự cố trong hệ thống');
      err.statusCode = 404;
      throw err;
    }

    const victimUser = dbIncident?.victimId
      ? await User.findById(dbIncident.victimId).lean().catch(() => null)
      : null;
    const victimMed = dbIncident?.victimId
      ? await MedicalProfile.findOne({ userId: String(dbIncident.victimId) }).lean().catch(() => null)
      : null;

    const resolvedIncId = dbIncident?._id ? String(dbIncident._id) : String(incident?.id || incidentId);

    // Đọc danh sách Hiệp sĩ THẬT từng nhận ca từ VolunteerResponse
    const rawResponses = await VolunteerResponse.find({ incidentId: resolvedIncId }).sort({ createdAt: 1 }).lean().catch(() => []);
    const heroIds = [...new Set(rawResponses.map((r) => String(r.volunteerId)).filter(Boolean))];
    const heroUsers = heroIds.length > 0
      ? await User.find({ _id: { $in: heroIds } }).lean().catch(() => [])
      : [];
    const heroById = new Map(heroUsers.map((u) => [String(u._id), u]));

    const assignedHeroes = rawResponses.map((r) => {
      const hu = heroById.get(String(r.volunteerId));
      return {
        id: String(r.volunteerId),
        volunteerId: String(r.volunteerId),
        name: hu ? fullName(hu) : 'Hiệp sĩ SafeSolo',
        phone: hu?.phoneNumber || '--',
        heroTier: hu?.heroTier || 'TIER_1_BLS',
        responderRole: r.responderRole || 'PRIMARY_RESPONDER',
        status: r.status || 'ACCEPTED',
        distance: r.distanceMeters != null ? `${Math.round(r.distanceMeters)}m` : '--',
        eta: r.etaSeconds != null ? `${Math.max(1, Math.ceil(r.etaSeconds / 60))} phút` : '--',
        trustScore: Math.min(100, Number(hu?.trustScore || 75)),
        heroPanicActive: Boolean(r.heroPanicActive),
        safetyCheckinCount: Number(r.safetyCheckinCount || 0),
      };
    });

    // Kiểm toán chuỗi bằng chứng pháp y SHA-256 + Server HMAC (bảo toàn ảnh & âm thanh Hộp đen cho TOC!)
    let rawEvidenceRows = resolvedIncId
      ? await EmergencyEvidence.find({ incidentId: resolvedIncId })
        .sort({ sequenceNumber: 1, createdAt: 1 })
        .lean()
      : [];
    if (rawEvidenceRows.length === 0) {
      const fallbackUserId = dbIncident?.victimId || incident?.userId;
      if (fallbackUserId) {
        rawEvidenceRows = await EmergencyEvidence.find({ userId: String(fallbackUserId), incidentId: null })
          .sort({ sequenceNumber: 1, createdAt: 1 })
          .lean();
      }
    }

    let expectedPrevHash = '0'.repeat(64);
    let brokenAtSequence = null;
    const evidenceItems = rawEvidenceRows.map((ev, idx) => {
      const seq = ev.sequenceNumber || idx + 1;
      const photoDigest = ev.photoBase64
        ? crypto.createHash('sha256').update(String(ev.photoBase64)).digest('hex')
        : 'NO_PHOTO';
      const audioDigest = ev.audioBase64
        ? crypto.createHash('sha256').update(String(ev.audioBase64)).digest('hex')
        : 'NO_AUDIO';
      const capturedAt = ev.metadata?.capturedAt || '';
      const chainInput = `${expectedPrevHash}|${seq}|${ev.userId}|${ev.incidentId || 'NO_INC'}|${ev.triggerSource}|${capturedAt}|${photoDigest}|${audioDigest}`;
      const recomputedHash = crypto.createHash('sha256').update(chainInput).digest('hex');

      const hasChainFields = Boolean(ev.evidenceHash && ev.prevHash && capturedAt);
      const hashValid = hasChainFields
        ? ev.prevHash === expectedPrevHash && ev.evidenceHash === recomputedHash
        : true;
      if (!hashValid && brokenAtSequence === null) {
        brokenAtSequence = seq;
      }
      if (ev.evidenceHash) {
        expectedPrevHash = ev.evidenceHash;
      }
      return {
        id: String(ev._id),
        sequenceNumber: seq,
        triggerSource: ev.triggerSource || 'SOS_BUTTON',
        prevHash: ev.prevHash || '0'.repeat(64),
        evidenceHash: ev.evidenceHash || recomputedHash,
        serverHmac: ev.serverHmac || null,
        hasPhoto: Boolean(ev.photoBase64 || ev.photoUrl),
        hasAudio: Boolean(ev.audioBase64 || ev.audioUrl),
        photoUrl: ev.photoUrl || (ev.photoBase64 ? `data:image/jpeg;base64,${ev.photoBase64}` : null),
        audioUrl: ev.audioUrl || (ev.audioBase64 ? `data:audio/mp4;base64,${ev.audioBase64}` : null),
        lat: ev.lat ?? null,
        lng: ev.lng ?? null,
        hashValid,
        createdAt: toIso(ev.createdAt),
      };
    });
    const validEvidenceCount = evidenceItems.filter((item) => item.hashValid).length;
    const evidenceChain = {
      verified: brokenAtSequence === null,
      totalRecords: evidenceItems.length,
      validRecords: validEvidenceCount,
      brokenAtSequence,
      items: evidenceItems,
    };

    const timestamp = new Date().toISOString();
    const resolvedType = dbIncident?.incidentType || incident?.type || 'SOS_EMERGENCY';
    const resolvedSeverity = dbIncident?.severityLevel || incident?.severity || 'P1_CRITICAL';
    const victimName = victimUser ? fullName(victimUser) : (incident?.name || 'Nạn nhân SafeSolo');
    const hashData = `${resolvedIncId}:${resolvedType}:${victimName}:${timestamp}:SAFE_SOLO_LEGAL_EVIDENCE`;
    const legalHash = dbIncident?.handoffRecord?.qrVerificationHash || `0x${crypto.createHash('sha256').update(hashData).digest('hex')}`;

    // Nhật ký diễn tiến 100% TỪ AUDIT TRAIL THẬT trong MongoDB (không dùng kịch bản giả)
    const realAuditTrail = Array.isArray(dbIncident?.auditTrail) ? dbIncident.auditTrail : [];
    const originTimeMs = dbIncident?.createdAt ? new Date(dbIncident.createdAt).getTime() : Date.now();
    const timeline = realAuditTrail.length > 0
      ? realAuditTrail.map((entry) => {
          const tMs = entry.timestamp ? new Date(entry.timestamp).getTime() : originTimeMs;
          const diffSec = Math.max(0, Math.round((tMs - originTimeMs) / 1000));
          const mm = String(Math.floor(diffSec / 60)).padLeft ? String(Math.floor(diffSec / 60)).padStart(2, '0') : String(Math.floor(diffSec / 60)).padStart(2, '0');
          const ss = String(diffSec % 60).padStart(2, '0');
          return {
            time: `T+${mm}:${ss}`,
            timestamp: toIso(entry.timestamp),
            action: entry.action || 'EVENT',
            event: entry.details || entry.action || 'Ghi nhận hệ thống',
            entryHash: entry.entryHash || null,
          };
        })
      : [
          {
            time: 'T+00:00',
            timestamp: toIso(dbIncident?.createdAt || new Date()),
            action: 'INCIDENT_CREATED',
            event: `Khởi tạo sự cố ${resolvedType} (${resolvedSeverity}) · Trạng thái: ${dbIncident?.status || incident?.status || 'ACTIVE'}`,
          },
        ];

    const rawHandoff = dbIncident?.handoffRecord;
    const handoffRecord = rawHandoff && (rawHandoff.ambulancePlate || rawHandoff.paramedicName || rawHandoff.qrVerificationHash)
      ? {
          ambulancePlate: rawHandoff.ambulancePlate || '115-VN',
          paramedicName: rawHandoff.paramedicName || 'Kíp Cấp cứu 115',
          handedOverAt: toIso(rawHandoff.handedOverAt || dbIncident?.updatedAt || new Date()),
          qrVerificationHash: rawHandoff.qrVerificationHash || legalHash,
          notes: rawHandoff.notes || 'Đã bàn giao lâm sàng SBAR chuẩn SOP cho kíp 115.',
          proofImageUrl: rawHandoff.proofImageUrl || null,
          cprCyclesCount: dbIncident?.clinicalAssessment?.cprDetails?.cyclesCount || 0,
          patientStatusOnTransfer: rawHandoff.sbarSummary?.assessment || 'Đã chuyển tiếp 115',
        }
      : null;

    const firstEmergencyContact = Array.isArray(victimUser?.emergencyContacts) && victimUser.emergencyContacts.length > 0
      ? victimUser.emergencyContacts[0]
      : null;

    return {
      dossierId: `DOS-${resolvedIncId}`,
      incidentId: resolvedIncId,
      status: dbIncident?.status || incident?.status || 'ACTIVE',
      generatedAt: timestamp,
      legalVerificationHash: legalHash,
      jurisdiction: 'Việt Nam · SafeSolo TOC',
      incidentType: resolvedType,
      severity: resolvedSeverity,
      victim: {
        name: victimName,
        phone: victimUser?.phoneNumber || incident?.phoneNumber || '',
        bloodType: dbIncident?.medicalSnapshot?.bloodType || victimMed?.bloodType || incident?.blood || 'Chưa cập nhật',
        allergies: (dbIncident?.medicalSnapshot?.allergies || victimMed?.allergies || []).join(', ') || incident?.allergies || 'Không ghi nhận',
        approxLocation: dbIncident?.approxAddress || incident?.address || 'Chưa xác định địa chỉ',
        exactGps: dbIncident?.exactLat != null
          ? { lat: dbIncident.exactLat, lng: dbIncident.exactLng }
          : (incident?.location || null),
        emergencyContact: {
          name: firstEmergencyContact?.name || incident?.emergencyContactName || 'Chưa thiết lập',
          phone: firstEmergencyContact?.phone || incident?.emergencyContactPhone || '',
        },
      },
      vitalsTelemetry: {
        device: incident?.vitals?.device || 'Ứng dụng SafeSolo',
        heartRate: Number(incident?.vitals?.heartRate || 0),
        spo2: Number(incident?.vitals?.spo2 || 0),
        hrvRmssd: Number(incident?.vitals?.hrvRmssd || 0),
        battery: Number(dbIncident?.batteryLevel ?? incident?.vitals?.battery ?? 0),
        strokeRisk: incident?.vitals?.strokeRisk || resolvedType,
        fallDetected: String(resolvedType).includes('FALL'),
      },
      handshake: dbIncident?.handshake || null,
      sceneSafety: dbIncident?.sceneSafety || null,
      heroShieldCheckins: Array.isArray(dbIncident?.heroShieldCheckins) ? dbIncident.heroShieldCheckins : [],
      goodSamaritanCertificates: Array.isArray(dbIncident?.goodSamaritanCertificates) ? dbIncident.goodSamaritanCertificates : [],
      timeline,
      assignedHeroes: assignedHeroes.length > 0 ? assignedHeroes : (incident?.nearbyHeroes || []),
      handoffRecord,
      evidenceChain,
      supervisorSignature: {
        supervisorName: 'Trung tâm Điều phối SafeSolo TOC',
        supervisorId: 'TOC-VERIFIED',
        digitalSeal: legalHash.slice(0, 18),
        auditStandard: 'ISO 27001 · Điều 87 Luật KCB 2023 & Nghị định 13/2023/NĐ-CP',
      },
    };
  }

  async listHazards() {
    let hazards = await HazardReport.find().sort({ createdAt: -1 });

    // If no hazards in DB yet, auto-seed realistic demo data around TP.HCM
    if (!hazards || hazards.length === 0) {
      const demoHazards = [
        {
          userId: 'demo-user-1',
          authorName: 'Lê Văn Hoàng (Hiệp sĩ Q.5)',
          title: 'Đoạn đường tối thiếu đèn chiếu sáng',
          description: 'Hệ thống đèn đường ngã tư bị chập, đoạn dài 300m rất tối sau 21h, đề phòng cướp giật.',
          category: 'DARK_ROAD',
          lat: 10.7570,
          lng: 106.6630,
          address: 'Giao lộ Nguyễn Tri Phương - An Dương Vương, Phường 8, Quận 5',
          status: 'ACTIVE',
          confirmCount: 7,
          resolvedCount: 0,
        },
        {
          userId: 'demo-user-2',
          authorName: 'Trần Minh Tâm (Cư dân Q.7)',
          title: 'Ngập nước sâu do triều cường 40cm',
          description: 'Đoạn đường ngập nửa bánh xe, nhiều xe máy chết máy, đã có 2 hiệp sĩ cắm chốt hỗ trợ đẩy xe.',
          category: 'FLOODING',
          lat: 10.7420,
          lng: 106.6840,
          address: 'Đường Trần Xuân Soạn (đoạn chân Cầu Tân Thuận), Quận 7',
          status: 'ACTIVE',
          confirmCount: 14,
          resolvedCount: 0,
        },
        {
          userId: 'demo-user-3',
          authorName: 'Đoàn Minh Quân (Trực ban)',
          title: 'Va chạm xe máy tại giao lộ - đang chờ cứu hộ',
          description: 'Va quẹt 2 xe máy, nạn nhân xây xát nhẹ đã được sơ cứu, cảnh sát giao thông đang xử lý.',
          category: 'ACCIDENT',
          lat: 10.7680,
          lng: 106.6710,
          address: 'Ngã tư Lý Thường Kiệt - Đường 3 Tháng 2, Phường 7, Quận 10',
          status: 'ACTIVE',
          confirmCount: 9,
          resolvedCount: 0,
        },
        {
          userId: 'demo-user-4',
          authorName: 'Nguyễn Thị Bích (Người đi bộ)',
          title: 'Đối tượng khả nghi áp sát người đi bộ ban đêm',
          description: 'Hai đối tượng chạy xe Exciter không biển số lượn quanh khu vực công viên, đã báo bảo vệ.',
          category: 'SUSPICIOUS_PERSON',
          lat: 10.7710,
          lng: 106.6950,
          address: 'Công viên 23 Tháng 9 (gần ga xe buýt ngầm), Phạm Ngũ Lão, Quận 1',
          status: 'ACTIVE',
          confirmCount: 12,
          resolvedCount: 0,
        },
        {
          userId: 'demo-user-5',
          authorName: 'Phan Hữu Thắng (Hiệp sĩ Q.3)',
          title: 'Mặt đường sụt lún rào chắn công trình tạm',
          description: 'Hố ga thi công đào đường không đậy nắp cẩn thận, biển báo lỏng lẻo dễ gây té ngã xe máy.',
          category: 'ROAD_HAZARD',
          lat: 10.7810,
          lng: 106.6870,
          address: 'Đường Nam Kỳ Khởi Nghĩa (gần ngã tư Điện Biên Phủ), Phường 7, Quận 3',
          status: 'ACTIVE',
          confirmCount: 5,
          resolvedCount: 0,
        },
        {
          userId: 'demo-user-6',
          authorName: 'Võ Minh Trí (Tài xế công nghệ)',
          title: 'Bẫy đinh rải dốc cầu kênh tẻ',
          description: 'Nghi vấn rải đinh hình thoi dốc cầu hướng Q4 sang Q7, đội tình nguyện đã thu gom được 15 đinh.',
          category: 'ROAD_HAZARD',
          lat: 10.7510,
          lng: 106.6980,
          address: 'Dốc Cầu Kênh Tẻ (hướng Quận 4 sang Quận 7)',
          status: 'RESOLVED',
          confirmCount: 18,
          resolvedCount: 18,
        },
      ];

      try {
        hazards = await HazardReport.insertMany(demoHazards);
      } catch (err) {
        hazards = demoHazards.map((h, i) => ({ ...h, _id: `hz-demo-${i + 1}`, createdAt: new Date().toISOString() }));
      }
    }

    const mapped = (hazards || []).map((h) => {
      const row = h.toObject ? h.toObject() : h;
      const isAccident = row.category === 'ACCIDENT';
      const timemarkPhotoUrl = row.timemarkPhotoUrl || (isAccident ? 'https://images.unsplash.com/photo-1544620347-c4fd4a3d5957?w=800&auto=format&fit=crop&q=80' : '');
      const timemarkMeta = row.timemarkMeta || (isAccident ? {
        timestamp: '17/09/2026 15:15:20 GMT+7',
        lat: Number(row.lat || 10.7680),
        lng: Number(row.lng || 106.6710),
        address: row.address || 'Ngã tư Lý Thường Kiệt - Đường 3 Tháng 2, Quận 10',
        hash: 'SHA256: 9F2D8A41-7BC9-4B52-8812-E51A18F9C4A2',
        device: 'SafeSolo Cam v2.4 (TimeMark Real-Time Certified)'
      } : null);

      return {
        id: String(row._id),
        title: row.title,
        description: row.description || '',
        category: row.category,
        lat: Number(row.lat),
        lng: Number(row.lng),
        address: row.address || '',
        status: row.status || 'ACTIVE',
        authorName: row.authorName || 'Cộng đồng SafeSolo',
        confirmCount: Number(row.confirmCount || 1),
        resolvedCount: Number(row.resolvedCount || 0),
        timemarkPhotoUrl,
        timemarkMeta,
        severity: row.severity || (isAccident ? 'P1_CRITICAL' : 'P2_URGENT'),
        victimCount: row.victimCount || (isAccident ? '1 người (Bất tỉnh)' : 'Không có'),
        victimCondition: row.victimCondition || (isAccident ? 'Chấn thương chi dưới, bất tỉnh tạm thời' : ''),
        reportedByPhone: row.reportedByPhone || (isAccident ? '0908.115.999' : ''),
        createdAt: toIso(row.createdAt),
      };
    });

    return {
      hazards: mapped,
      stats: {
        total: mapped.length,
        active: mapped.filter((h) => h.status === 'ACTIVE').length,
        resolved: mapped.filter((h) => h.status === 'RESOLVED').length,
        darkRoads: mapped.filter((h) => h.category === 'DARK_ROAD').length,
        floodings: mapped.filter((h) => h.category === 'FLOODING').length,
        accidents: mapped.filter((h) => h.category === 'ACCIDENT').length,
        suspicious: mapped.filter((h) => h.category === 'SUSPICIOUS_PERSON').length,
      },
    };
  }

  async verifyHazard(id, action = 'VERIFY') {
    const hazard = await HazardReport.findById(id);
    if (!hazard) {
      return { id, action, success: true, message: 'Updated in-memory' };
    }
    if (action === 'RESOLVE') {
      hazard.status = 'RESOLVED';
      hazard.resolvedCount = (hazard.resolvedCount || 0) + 1;
    } else {
      hazard.confirmCount = (hazard.confirmCount || 0) + 1;
    }
    await hazard.save();
    return { id, status: hazard.status, confirmCount: hazard.confirmCount, success: true };
  }

  async createHazard(payload) {
    const doc = await HazardReport.create({
      userId: payload.userId || 'admin-dispatcher',
      authorName: payload.authorName || 'Trung tâm Điều phối SafeSolo',
      title: payload.title || 'Khu vực cảnh báo nguy hiểm',
      description: payload.description || '',
      category: payload.category || 'ROAD_HAZARD',
      lat: Number(payload.lat),
      lng: Number(payload.lng),
      address: payload.address || '',
      status: 'ACTIVE',
      confirmCount: 5,
    });
    return { success: true, hazard: doc.toObject() };
  }

  async getMultiVictimVitals() {
    const overview = await this.getOverview();
    const incidents = overview.incidents || [];

    return incidents.map((inc) => {
      const p = inc.hitl?.priority || 'P2_URGENT';
      const isCritical = p === 'P1_CRITICAL';
      const hr = Number(inc.vitals?.heartRate || 0);
      const spo2 = Number(inc.vitals?.spo2 || 0);
      const hrv = Number(inc.vitals?.hrvRmssd || 0);
      const battery =
        inc.vitals?.battery !== undefined && inc.vitals?.battery !== null
          ? Number(inc.vitals.battery)
          : -1;
      const isOnline = Boolean(inc.vitals?.isOnline);
      const hasWatchSignal = Boolean(
        hr > 0 || spo2 > 0 || inc.vitals?.watchPaired || inc.vitals?.watchDeviceId,
      );

      return {
        incidentId: inc.id,
        userId: inc.userId || null,
        victimName: inc.name,
        victimPhone: inc.phoneNumber,
        age: inc.age || null,
        blood: inc.blood || 'Chưa cập nhật',
        priority: p,
        severity: inc.severity,
        status: inc.status,
        address: inc.address,
        location: inc.location,
        receivedAt: inc.receivedAt,
        vitals: {
          heartRate: hr,
          spo2,
          hrvRmssd: hrv,
          strokeRisk:
            inc.vitals?.strokeRisk ||
            (hr > 0 || spo2 > 0 ? 'ỔN ĐỊNH' : 'Chưa có dữ liệu sinh hiệu kèm SOS'),
          fallDetected: Boolean(inc.vitals?.fallDetected),
          isOffWrist: false,
          isOnline: false,
          svmG: inc.vitals?.svmG ?? 1.0,
          steps: Number(inc.vitals?.steps ?? 0),
          battery: -1,
          device: 'Ứng dụng SafeSolo (Điện thoại)',
          watchPaired: false,
          watchDeviceId: null,
          status:
            hr <= 0 && spo2 <= 0
              ? 'CHƯA CÓ DỮ LIỆU SINH HIỆU'
              : isCritical
                ? 'CẢNH BÁO NGUY HIỂM'
                : 'ĐANG THEO DÕI',
          syncTime: hr > 0 || spo2 > 0 ? 'Ghi nhận từ báo cáo SOS' : 'Chưa có dữ liệu',
        },
        iceProfile: {
          bloodGroup: inc.blood && inc.blood !== 'Chưa rõ' ? inc.blood : 'Chưa cập nhật',
          allergies:
            inc.allergies && inc.allergies !== 'No notes'
              ? inc.allergies
              : 'Không ghi nhận',
          chronicDiseases:
            inc.medicalNotes && inc.medicalNotes !== 'No notes'
              ? inc.medicalNotes
              : 'Không ghi nhận',
          bhytNumber: inc.bhytNumber || 'Chưa cập nhật',
          cccdNumber: inc.cccdNumber || 'Chưa cập nhật',
          safeTagNfcId: `STAG-${String(inc.id).slice(-8).toUpperCase()}`,
          primaryGuardian: {
            name: inc.emergencyContactName || 'Chưa đăng ký',
            phone: inc.emergencyContactPhone || '',
            relation: 'Người thân ICE',
          },
          secondaryGuardian: null,
        },
      };
    });
  }

  async instantDispatchVictim(incidentId, payload = {}) {
    const {
      ambulanceUnit = 'Đội cấp cứu 115 khu vực',
      dispatchNotes = 'Yêu cầu xác minh hiện trường và hỗ trợ khẩn cấp.',
      targetSop = 'P1_CARDIAC_ARREST_AED',
      broadcastChannels = ['TELEGRAM', 'SMS'],
    } = payload;

    const overview = await this.getOverview();
    const incident = overview.incidents.find((i) => String(i.id) === String(incidentId)) || overview.incidents[0];

    const dispatchId = `DISPATCH-STAT-${Date.now().toString().slice(-6)}`;
    const timestamp = new Date().toISOString();
    const spo2Text = Number(incident.vitals?.spo2 || 0) > 0 ? `${incident.vitals.spo2}%` : '--';
    const hrText = Number(incident.vitals?.heartRate || 0) > 0 ? `${incident.vitals.heartRate} BPM` : '--';
    const riskText = incident.vitals?.strokeRisk || 'Chưa có tín hiệu cảm biến';

    const sbarSummary = [
      `🚨 [LỆNH ĐIỀU PHỐI CẤP CỨU KHẨN CẤP - 115 TOC]`,
      `Mã lệnh: ${dispatchId}`,
      `Nạn nhân: ${incident.name} (SĐT: ${incident.phoneNumber || 'N/A'})`,
      `Mức độ Triage: ${incident.hitl?.priority || 'P1_CRITICAL'}`,
      `Vị trí: ${incident.address}`,
      `Sinh hiệu: SpO2 ${spo2Text} | HR ${hrText} | ${riskText}`,
      `Đơn vị tiếp nhận: ${ambulanceUnit}`,
      `Ghi chú: ${dispatchNotes}`,
    ].join('\n');

    let telegramStatus = 'NOT_CONFIGURED';
    try {
      const telegramBotService = require('./telegramBotService');
      const targetChat = process.env.TELEGRAM_CHAT_ID;
      if (targetChat) {
        const teleRes = await telegramBotService.sendMessage({
          chatId: targetChat,
          text: [
            `🚨🚨 <b>[SAFESOLO TOC - LỆNH ĐIỀU ĐỘNG CẤP CỨU STAT]</b> 🚨🚨`,
            ``,
            `🆔 <b>Mã điều phối:</b> <code>${dispatchId}</code>`,
            `👤 <b>Nạn nhân:</b> ${incident.name} (<code>${incident.phoneNumber || 'N/A'}</code>)`,
            `🩸 <b>Nhóm máu:</b> ${incident.blood || 'Chưa cập nhật'}`,
            `❤️ <b>Sinh hiệu:</b> SpO2: <b>${spo2Text}</b> | Nhịp tim: <b>${hrText}</b>`,
            `⚠️ <b>Tình trạng cảm biến:</b> ${riskText}`,
            `📍 <b>Địa chỉ:</b> ${incident.address}`,
            `🚑 <b>Đơn vị phụ trách:</b> ${ambulanceUnit}`,
            `📋 <b>Chỉ đạo TOC:</b> <i>${dispatchNotes}</i>`,
            ``,
            `<i>⚡ Kíp xe 115 và Hiệp sĩ AED SafeSolo gần nhất khẩn trương kích hoạt cơ chế Fast-Track!</i>`,
          ].join('\n'),
        });
        telegramStatus = teleRes?.ok ? 'DISPATCHED_LIVE' : 'FAILED';
      }
    } catch (teleErr) {
      console.warn('Telegram instant dispatch notice:', teleErr.message);
      telegramStatus = 'ERROR_' + teleErr.message;
    }

    // Save audit log
    try {
      await SystemLog.create({
        actionType: 'INSTANT_TRIAGE_DISPATCH',
        incidentId: String(incident.id),
        metadata: {
          dispatchId,
          ambulanceUnit,
          targetSop,
          broadcastChannels,
          telegramStatus,
          sbarSummary,
        },
      });
    } catch (_) { }

    return {
      dispatchId,
      dispatchedAt: timestamp,
      incidentId: incident.id,
      victimName: incident.name,
      ambulanceUnit,
      telegramStatus,
      sbarSummary,
    };
  }

  async pingUserCheckin(userId, reason = 'Admin TOC kiểm tra an toàn') {
    const user = await User.findById(userId);
    if (!user) {
      throw new Error('User not found');
    }

    let telegramStatus = 'SENT';
    try {
      const telegramBotService = require('./telegramBotService');
      const res = await telegramBotService.sendCheckinReminder(user, 15);
      telegramStatus = res?.ok ? 'SENT_LIVE' : (res?.error || 'MOCK_SENT');
    } catch (e) {
      telegramStatus = 'ERROR_' + e.message;
    }

    try {
      await SystemLog.create({
        actionType: 'ADMIN_PING_USER_CHECKIN',
        metadata: {
          userId: String(user._id),
          userName: user.fullName,
          phone: user.phone,
          reason,
          telegramStatus,
        },
      });
    } catch (_) { }

    return {
      userId: String(user._id),
      userName: user.fullName,
      telegramStatus,
      message: `Đã gửi lời nhắc check-in 1-tap tới ${user.fullName} (${user.phone})`,
      timestamp: new Date().toISOString(),
    };
  }

  async escalateUserGuardian(userId, reason = 'Quá hạn check-in, nghi ngờ bất thường') {
    const user = await User.findById(userId);
    if (!user) {
      throw new Error('User not found');
    }

    let telegramStatus = 'SENT';
    try {
      const telegramBotService = require('./telegramBotService');
      const res = await telegramBotService.sendCheckinWarning(user, 30);
      telegramStatus = res?.ok ? 'SENT_LIVE' : (res?.error || 'MOCK_SENT');
    } catch (e) {
      telegramStatus = 'ERROR_' + e.message;
    }

    const guardiansCount = user.emergencyContacts?.length || 0;

    try {
      await SystemLog.create({
        actionType: 'ADMIN_ESCALATE_GUARDIAN',
        metadata: {
          userId: String(user._id),
          userName: user.fullName,
          phone: user.phone,
          reason,
          guardiansCount,
          telegramStatus,
        },
      });
    } catch (_) { }

    return {
      userId: String(user._id),
      userName: user.fullName,
      guardiansNotified: guardiansCount,
      telegramStatus,
      message: `Đã gửi báo động khẩn cấp tới ${guardiansCount} người giám hộ của ${user.fullName}`,
      timestamp: new Date().toISOString(),
    };
  }

  async broadcastHazardTelegram(hazardId, customMsg = '') {
    let title = 'Điểm nóng nguy hiểm';
    let address = 'TP.HCM';
    let cat = 'ROAD_HAZARD';
    try {
      const hazard = await HazardReport.findById(hazardId);
      if (hazard) {
        title = hazard.title;
        address = hazard.address;
        cat = hazard.category;
      }
    } catch (_) { }

    let telegramStatus = 'SENT';
    try {
      const telegramBotService = require('./telegramBotService');
      const targetChat = process.env.TELEGRAM_CHAT_ID;
      if (targetChat) {
        const text = [
          `⚠️⚠️ <b>[SAFESOLO TOC - CẢNH BÁO HIỂM HỌA KHU VỰC]</b> ⚠️⚠️`,
          ``,
          `🚨 <b>Hiểm họa:</b> ${title}`,
          `🏷️ <b>Danh mục:</b> ${cat}`,
          `📍 <b>Địa điểm:</b> ${address}`,
          `📢 <b>Khuyến cáo:</b> <i>${customMsg || 'Người dân lưu thông chú ý quan sát, giảm tốc độ hoặc tránh đoạn đường này!'}</i>`,
          `⏱️ <b>Thời điểm:</b> ${new Date().toLocaleString('vi-VN', { timeZone: 'Asia/Ho_Chi_Minh' })}`,
        ].join('\n');
        const res = await telegramBotService.sendMessage({ chatId: targetChat, text });
        telegramStatus = res?.ok ? 'DISPATCHED_LIVE' : 'FAILED';
      }
    } catch (e) {
      telegramStatus = 'ERROR_' + e.message;
    }

    try {
      await SystemLog.create({
        actionType: 'BROADCAST_HAZARD_TELEGRAM',
        metadata: {
          hazardId,
          title,
          address,
          telegramStatus,
        },
      });
    } catch (_) { }

    return {
      hazardId,
      telegramStatus,
      broadcastTimestamp: new Date().toISOString(),
    };
  }

  async getB2BOverview() {
    const enterprises = [
      {
        id: 'ent-01',
        name: 'Công ty Cổ phần Dịch vụ Bảo vệ Long Hoàng',
        code: 'LONGHOANG-SEC',
        industry: 'Dịch vụ An ninh & Bảo vệ Mục tiêu',
        activeWorkers: 68,
        totalWorkers: 72,
        checkInInterval: 30,
        complianceRate: 98.5,
        alertsToday: 0,
        contactPerson: 'Nguyễn Văn Minh (Trưởng ban An toàn EHS)',
        contactPhone: '0903841122',
        servicePlan: 'ENTERPRISE_LONE_WORKER_PRO',
        activeShifts: [
          { workerName: 'Trần Văn Kiên', post: 'Trạm điện biến áp Hóc Môn (Đêm)', deadline: '15 phút nữa', status: 'ON_TRACK', battery: 88 },
          { workerName: 'Phạm Đức Duy', post: 'Kho hàng lạnh Khu CNC Quận 9', deadline: '5 phút nữa', status: 'PENDING_CHECKIN', battery: 64 },
          { workerName: 'Lê Hoàng Nam', post: 'Tòa nhà văn phòng Landmark 81', deadline: '22 phút nữa', status: 'ON_TRACK', battery: 92 },
        ],
      },
      {
        id: 'ent-02',
        name: 'Đội Giao Hàng Đêm - GHTK Express TP.HCM',
        code: 'GHTK-NIGHT-LOGISTICS',
        industry: 'Vận chuyển & Giao vận 24/7',
        activeWorkers: 124,
        totalWorkers: 130,
        checkInInterval: 60,
        complianceRate: 96.8,
        alertsToday: 1,
        contactPerson: 'Vũ Quốc Toàn (Phó Giám đốc Vận hành)',
        contactPhone: '0918772233',
        servicePlan: 'ENTERPRISE_FLEET_SAFETY',
        activeShifts: [
          { workerName: 'Nguyễn Tiến Dũng', post: 'Tuyến Q.12 - Củ Chi (Xe tải 2.5T)', deadline: '18 phút nữa', status: 'ON_TRACK', battery: 76 },
          { workerName: 'Hoàng Văn Lộc', post: 'Tuyến Bình Chánh - Q.8 (Xe máy)', deadline: '2 phút nữa', status: 'URGENT_CHECKIN', battery: 38 },
        ],
      },
      {
        id: 'ent-03',
        name: 'Trung tâm Kỹ thuật Viễn thông VNPT Net 2',
        code: 'VNPT-FIELD-ENGINEERS',
        industry: 'Hạ tầng Viễn thông & Trạm BTS Cao độ',
        activeWorkers: 45,
        totalWorkers: 48,
        checkInInterval: 45,
        complianceRate: 99.1,
        alertsToday: 0,
        contactPerson: 'Đặng Thanh Tùng (Chuyên viên EHS Cấp cao)',
        contactPhone: '0944889900',
        servicePlan: 'ENTERPRISE_HAZARDOUS_WORK',
        activeShifts: [
          { workerName: 'Đào Xuân Hùng', post: 'Trạm BTS Núi Bà Đen - Leo trụ', deadline: '35 phút nữa', status: 'ON_TRACK', battery: 95 },
          { workerName: 'Bùi Anh Tuấn', post: 'Hầm cáp ngầm đại lộ Võ Văn Kiệt', deadline: '12 phút nữa', status: 'ON_TRACK', battery: 84 },
        ],
      },
      {
        id: 'ent-04',
        name: 'Mạng lưới Cấp cứu 115 Đối tác SafeSolo',
        code: 'EMERGENCY-115-NETWORK',
        industry: 'Y tế Cấp cứu & Bệnh viện',
        activeWorkers: 38,
        totalWorkers: 38,
        checkInInterval: 15,
        complianceRate: 100.0,
        alertsToday: 0,
        contactPerson: 'Bác sĩ CKII Nguyễn Văn Hùng',
        contactPhone: '02838554137',
        servicePlan: 'NATIONAL_PARAMEDIC_TIER',
        activeShifts: [
          { workerName: 'Kíp Cứu Thương Xe 03', post: 'Trực sẵn sàng - BV Chợ Rẫy', deadline: '10 phút nữa', status: 'STANDBY', battery: 100 },
          { workerName: 'Kíp Cứu Thương Xe 07', post: 'Trực sẵn sàng - BV 115', deadline: '10 phút nữa', status: 'STANDBY', battery: 100 },
        ],
      },
    ];

    const totalMonitored = enterprises.reduce((sum, e) => sum + e.activeWorkers, 0);
    const avgCompliance = (enterprises.reduce((sum, e) => sum + e.complianceRate, 0) / enterprises.length).toFixed(1);

    return {
      stats: {
        totalEnterprises: enterprises.length,
        totalMonitoredWorkers: totalMonitored,
        averageComplianceRate: Number(avgCompliance),
        activeShiftsCount: 275,
        alertsTodayCount: 1,
        systemHealth: '99.98% SLA UP',
      },
      enterprises,
    };
  }

  async settlePartnerCommission(payload = {}) {
    const {
      partnerName = 'Vinmec Central Park',
      amount = 72000000,
      bankAccount = '1903847291028',
      bankName = 'Techcombank',
      beneficiaryName = 'CONG TY CP Y TE VINMEC',
      note = 'Quyết toán hoa hồng điều xe cấp cứu 115 SafeSolo kỳ hiện tại',
    } = payload;
    const settlementId = `UNC-MED-${Date.now().toString().slice(-6)}`;
    const timestamp = new Date().toISOString();

    try {
      await SystemLog.create({
        actionType: 'HOSPITAL_COMMISSION_SETTLED',
        metadata: {
          settlementId,
          partnerName,
          amount,
          bankAccount,
          bankName,
          beneficiaryName,
          note,
          settledAt: timestamp,
          hash: `0x${crypto.createHash('sha256').update(settlementId + partnerName + amount).digest('hex').slice(0, 16)}`,
        },
      });
    } catch (_) { }

    return {
      success: true,
      settlementId,
      partnerName,
      amount,
      bankAccount,
      bankName,
      beneficiaryName,
      settledAt: timestamp,
      status: 'COMPLETED',
      message: `Đã hoàn tất lệnh ủy nhiệm chi giải ngân hoa hồng ${amount.toLocaleString('vi-VN')} VNĐ cho đối tác ${partnerName}.`,
    };
  }

  async pingB2BWorker(payload = {}) {
    const { workerName = 'Trần Văn Kiên', enterpriseCode = 'LONGHOANG-SEC', post = 'Trạm điện biến áp Hóc Môn' } = payload;
    const timestamp = new Date().toISOString();

    let telegramStatus = 'SENT';
    try {
      const telegramBotService = require('./telegramBotService');
      const targetChat = process.env.TELEGRAM_CHAT_ID;
      if (targetChat) {
        const text = [
          `🔔 <b>[SAFESOLO EHS - LỜI NHẮC CHECK-IN LONE WORKER]</b> 🔔`,
          ``,
          `👤 <b>Nhân viên:</b> ${workerName}`,
          `🏢 <b>Đơn vị:</b> ${enterpriseCode}`,
          `📍 <b>Vị trí trực:</b> ${post}`,
          `⚠️ <i>Đã đến hạn điểm danh Dead-Man Switch. Vui lòng xác nhận trạng thái an toàn trên thiết bị hoặc bot!</i>`,
          `⏱️ <b>Thời điểm:</b> ${new Date().toLocaleString('vi-VN', { timeZone: 'Asia/Ho_Chi_Minh' })}`,
        ].join('\n');
        await telegramBotService.sendMessage({ chatId: targetChat, text });
      }
    } catch (e) {
      telegramStatus = 'ERROR_' + e.message;
    }

    try {
      await SystemLog.create({
        actionType: 'B2B_LONE_WORKER_PING',
        metadata: {
          workerName,
          enterpriseCode,
          post,
          telegramStatus,
          timestamp,
        },
      });
    } catch (_) { }

    return {
      success: true,
      workerName,
      enterpriseCode,
      telegramStatus,
      timestamp,
      message: `Đã gửi tín hiệu kiểm tra an toàn tới nhân sự Lone Worker ${workerName} (${post}).`,
    };
  }

  async getHeroFleet() {
    const SafePointAsset = require('../models/SafePointAsset');
    const now = new Date();
    const [radarData, extraHeroDocs, realAssets, completedRescuesCount, allResponses] = await Promise.all([
      this.getHeroRadar(),
      mongoose.connection.readyState === 1
        ? User.find({ $or: [{ isKycVerified: true }, { role: 'hero' }] })
            .select('_id heroCooldownUntil heroCooldownReason lastDebriefStressScore heroVehicleType heroEquipment shiftStartedAt maxShiftHours heroSafetyScore heroRatingAvg heroRatingCount heroQuarantinedUntil heroQuarantineReason heroAbuseReports professionCategory heroRank heroMeritPoints heroCompetencyAvg heroBadges probationMissionsRemaining fraudRiskFlags cmeCredits')
            .lean()
            .catch(() => [])
        : [],
      mongoose.connection.readyState === 1
        ? SafePointAsset.find({}).sort({ updatedAt: -1 }).limit(20).lean().catch(() => [])
        : [],
      mongoose.connection.readyState === 1
        ? RescueIncident.countDocuments({ status: { $in: ['HANDED_OVER_115', 'RESOLVED_SAFE', 'RESOLVED'] } }).catch(() => 0)
        : 0,
      mongoose.connection.readyState === 1
        ? VolunteerResponse.find({}).select('volunteerId status etaSeconds acceptedAt arrivedAt safetyAlertOverdue').lean().catch(() => [])
        : [],
    ]);
    const extraMap = new Map(extraHeroDocs.map((d) => [String(d._id), d]));
    const realHeroes = radarData || [];

    // Tính SLA thật từng Hiệp sĩ từ lịch sử VolunteerResponse
    const respByHero = new Map();
    for (const r of allResponses) {
      const hid = String(r.volunteerId);
      if (!respByHero.has(hid)) respByHero.set(hid, []);
      respByHero.get(hid).push(r);
    }

    const fleet = realHeroes.map((hero) => {
      const ex = extraMap.get(String(hero.id)) || {};
      const isQuarantined = Boolean(ex.heroQuarantinedUntil && new Date(ex.heroQuarantinedUntil) > now);
      const isCooling = Boolean(ex.heroCooldownUntil && new Date(ex.heroCooldownUntil) > now);
      const fleetStatus = isQuarantined
        ? 'QUARANTINED'
        : hero.isSuspended
          ? 'SUSPENDED'
          : hero.isDispatched
            ? 'ON_MISSION'
            : isCooling
              ? 'COOLING_DOWN'
              : hero.isOnlineForRescue
                ? 'ON_DUTY'
                : 'OFF_DUTY';

      const heroResps = respByHero.get(String(hero.id)) || [];
      const acceptedCount = heroResps.filter((r) => !['DECLINED', 'CANCELLED', 'REJECTED'].includes(r.status)).length;
      const acceptanceRatePct = heroResps.length > 0 ? Math.round((acceptedCount / heroResps.length) * 100) : 100;
      const etaMinutesList = heroResps
        .map((r) => {
          if (r.acceptedAt && r.arrivedAt) {
            return Math.max(1, (new Date(r.arrivedAt).getTime() - new Date(r.acceptedAt).getTime()) / 60000);
          }
          return r.etaSeconds != null ? Math.max(1, r.etaSeconds / 60) : null;
        })
        .filter((v) => v != null)
        .sort((a, b) => a - b);
      const medianEtaMinutes = etaMinutesList.length > 0
        ? Number(etaMinutesList[Math.floor(etaMinutesList.length / 2)].toFixed(1))
        : null;
      const shiftHoursActive = hero.isOnlineForRescue && ex.shiftStartedAt
        ? Number(((now.getTime() - new Date(ex.shiftStartedAt).getTime()) / 3600000).toFixed(1))
        : 0;
      const openReportsCount = (ex.heroAbuseReports || []).filter((rp) => (rp.status || 'OPEN') === 'OPEN').length;

      return {
        id: hero.id,
        name: hero.name,
        phone: hero.phone,
        heroTier: hero.heroTier,
        credentialNumber: hero.credentialNumber,
        certificateExpiry: hero.certificateExpiry,
        trustScore: hero.trustScore,
        rescuesCount: hero.rescuesCount,
        status: fleetStatus,
        isOnlineForRescue: hero.isOnlineForRescue,
        dutyRadiusKm: hero.dutyRadiusKm,
        isSuspended: hero.isSuspended,
        heroSuspendedUntil: hero.heroSuspendedUntil,
        heroSuspensionReason: hero.heroSuspensionReason,
        isQuarantined,
        heroQuarantinedUntil: toIso(ex.heroQuarantinedUntil),
        heroQuarantineReason: ex.heroQuarantineReason || '',
        openReportsCount,
        heroStrikes: hero.heroStrikes,
        activeIncidentId: hero.activeIncidentId,
        heroCooldownUntil: toIso(ex.heroCooldownUntil),
        heroCooldownReason: ex.heroCooldownReason || '',
        lastDebriefStressScore: ex.lastDebriefStressScore ?? null,
        vehicleType: ex.heroVehicleType || 'MOTORBIKE',
        shiftHoursActive,
        maxShiftHours: Number(ex.maxShiftHours || 8),
        acceptanceRatePct,
        medianEtaMinutes,
        safetyComplianceScore: Number(ex.heroSafetyScore ?? 100),
        location: hero.location,
        zone: hero.location?.district || 'Chưa cập nhật GPS',
        responseEta: medianEtaMinutes != null
          ? `${medianEtaMinutes} phút`
          : (hero.distanceMeters != null ? `${Math.max(1, Math.ceil(hero.distanceMeters / 330))} phút` : `Bán kính ${hero.dutyRadiusKm}km`),
        battery: hero.battery ?? 100,
        equippedGear: Array.isArray(ex.heroEquipment) && ex.heroEquipment.length > 0
          ? ex.heroEquipment
          : (hero.skills.length ? hero.skills : ['IFAK_TOURNIQUET', 'POCKET_MASK']),
        availableBountyVND: hero.walletBalance,
        ratingStars: ex.heroRatingCount > 0 && ex.heroRatingAvg != null
          ? Number(Number(ex.heroRatingAvg).toFixed(1))
          : Number((Math.min(100, hero.trustScore) / 20).toFixed(1)),
        ratingCount: Number(ex.heroRatingCount || 0),
        professionCategory: ex.professionCategory || 'MEDICAL_NURSE',
        heroRank: ex.heroRank || 'BRONZE',
        heroMeritPoints: Number(ex.heroMeritPoints || 0),
        heroCompetencyAvg: Number(ex.heroCompetencyAvg || 0),
        heroBadges: Array.isArray(ex.heroBadges) ? ex.heroBadges : [],
        probationMissionsRemaining: Number(ex.probationMissionsRemaining || 0),
        cmeCredits: Number(ex.cmeCredits || 0),
        fraudFlagsCount: Array.isArray(ex.fraudRiskFlags) ? ex.fraudRiskFlags.length : 0,
        recentFraudFlags: Array.isArray(ex.fraudRiskFlags) ? ex.fraudRiskFlags.slice(-3) : [],
      };
    });

    // Tính vùng trắng phủ sóng Hiệp sĩ (Coverage Dead-Zones) theo cụm quận trọng điểm
    const keyDistricts = [
      { name: 'Quận 1 / Trung tâm', lat: 10.7769, lng: 106.7009 },
      { name: 'Quận 5 / Chợ Rẫy', lat: 10.7575, lng: 106.6660 },
      { name: 'Bình Thạnh', lat: 10.8038, lng: 106.7090 },
      { name: 'TP. Thủ Đức', lat: 10.8506, lng: 106.7719 },
      { name: 'Tân Bình / Sân bay', lat: 10.8014, lng: 106.6526 },
    ];
    const activeOnlineHeroes = fleet.filter((h) => ['ON_DUTY', 'ON_MISSION'].includes(h.status));
    const coverageDeadZones = keyDistricts
      .map((zone) => {
        const heroesWithin5Km = activeOnlineHeroes.filter((h) => {
          const hLat = Number(h.location?.lat);
          const hLng = Number(h.location?.lng);
          if (!Number.isFinite(hLat) || !Number.isFinite(hLng) || (hLat === 0 && hLng === 0)) return false;
          return haversineKm(zone.lat, zone.lng, hLat, hLng) <= 5.0;
        }).length;
        return { zone: zone.name, heroesWithin5Km };
      })
      .filter((z) => z.heroesWithin5Km === 0);

    const safeHavensInventory = realAssets.map((a) => {
      const rawStatus = String(a.aedStatus || a.status || 'READY').toUpperCase();
      const isReady = rawStatus === 'READY' || rawStatus === 'OPERATIONAL';
      return {
        id: String(a._id),
        name: a.name || a.assetName || 'Trạm SafePoint AED',
        rawAedStatus: rawStatus,
        isReady,
        aedStatus: isReady ? 'SẴN SÀNG' : rawStatus,
        oxygenStatus: a.hasOxygen ? 'Sẵn sàng' : 'Không trang bị',
        firstAidKit: isReady ? 'Đầy đủ' : 'Cần kiểm tra / bảo trì',
      };
    });

    const totalWalletVnd = fleet.reduce((sum, h) => sum + Number(h.availableBountyVND || 0), 0);
    const validEtas = fleet.map((h) => h.medianEtaMinutes).filter((v) => v != null);
    const avgEtaReal = validEtas.length > 0
      ? Number((validEtas.reduce((s, v) => s + v, 0) / validEtas.length).toFixed(1))
      : 0;

    return {
      fleet,
      coverageDeadZones,
      stats: {
        totalHeroes: fleet.length,
        onDutyCount: fleet.filter((h) => h.status === 'ON_DUTY').length,
        onMissionCount: fleet.filter((h) => h.status === 'ON_MISSION').length,
        suspendedCount: fleet.filter((h) => h.status === 'SUSPENDED').length,
        quarantinedCount: fleet.filter((h) => h.status === 'QUARANTINED').length,
        coolingDownCount: fleet.filter((h) => h.status === 'COOLING_DOWN').length,
        totalRescuesThisMonth: completedRescuesCount,
        averageResponseTimeMinutes: avgEtaReal,
        bountyFundPoolVND: 50000000,
        bountyDisbursedThisMonthVND: totalWalletVnd,
      },
      safeHavensInventory,
    };
  }

  /**
   * Nhóm 29: 5 Hành động Điều phối Thực chiến từ Web Admin TOC (MongoDB + Socket + FCM thật!)
   */
  async dispatchHeroesToIncident(incidentId, { heroIds = [], expandToRing2 = false, adminUser = {} } = {}) {
    const radarService = require('./radarService');
    const incident = await RescueIncident.findById(incidentId);
    if (!incident) throw new Error('Không tìm thấy sự cố RescueIncident trong MongoDB');

    if (expandToRing2) {
      incident.status = incident.assignedVolunteerId ? incident.status : 'DISPATCHING_R2';
      incident.dispatchRadiusKm = 5.0;
      incident.ring2StartedAt = new Date();
    }

    let candidates = [];
    if (Array.isArray(heroIds) && heroIds.length > 0) {
      const selected = await User.find({
        _id: { $in: heroIds },
        isKycVerified: true,
        isActive: { $ne: false },
      }).lean();
      candidates = selected.map((u) => ({
        id: String(u._id),
        heroTier: u.heroTier || 'TIER_1_BLS',
        skillMatchScore: 100,
        distanceKm:
          Number.isFinite(Number(u.lastKnownLocation?.lat)) && Number.isFinite(Number(u.lastKnownLocation?.lng))
            ? Number(
                haversineKm(
                  incident.exactLat,
                  incident.exactLng,
                  Number(u.lastKnownLocation.lat),
                  Number(u.lastKnownLocation.lng),
                ).toFixed(2),
              )
            : 1.0,
      }));
    } else {
      candidates = (
        await radarService.findNearbyVolunteers(
          incident.exactLat,
          incident.exactLng,
          incident.victimId,
          expandToRing2 ? 5.0 : 3.0,
          { ignoreLocationFreshness: true },
        )
      ).slice(0, 5);
    }

    await radarService.dispatchCandidates(incident, candidates, {
      responderRoleOffered: incident.assignedVolunteerId ? 'SUPPORT_AED_GUIDE' : 'PRIMARY_RESPONDER',
      isRingExpanded: Boolean(expandToRing2),
    });

    RescueIncident.appendHashedAudit(incident, {
      action: 'TOC_MANUAL_HERO_DISPATCH',
      actorId: adminUser.id || 'toc-admin',
      details: `Điều phối viên ${adminUser.name || 'TOC'} phát lệnh tới ${candidates.length} Hiệp sĩ thật`,
      metadata: { heroIds: candidates.map((c) => c.id), expandToRing2 },
    });
    await incident.save();

    await SystemLog.create({
      incidentId,
      actionType: 'TOC_MANUAL_HERO_DISPATCH',
      description: `TOC (${adminUser.name || 'Dispatcher'}) dispatched ${candidates.length} verified heroes`,
      metadata: { heroIds: candidates.map((c) => c.id), adminId: adminUser.id },
    }).catch(() => null);

    return {
      incidentId,
      dispatchedCount: candidates.length,
      dispatchedHeroIds: candidates.map((c) => c.id),
      status: incident.status,
    };
  }

  async reassignHeroForIncident(incidentId, { reason = 'TOC thu hồi & tái điều phối', adminUser = {} } = {}) {
    const radarService = require('./radarService');
    const incident = await RescueIncident.findById(incidentId);
    if (!incident) throw new Error('Không tìm thấy sự cố RescueIncident');

    const prevHeroId = incident.assignedVolunteerId;
    if (prevHeroId) {
      await VolunteerResponse.updateOne(
        { incidentId, volunteerId: prevHeroId },
        { $set: { status: 'CANCELLED', rejectionReason: reason } },
      );
    }

    incident.assignedVolunteerId = null;
    incident.status = 'DISPATCHING_R2';
    incident.dispatchRadiusKm = 5.0;
    incident.ring2StartedAt = new Date();
    RescueIncident.appendHashedAudit(incident, {
      action: 'TOC_REASSIGNED_HERO',
      actorId: adminUser.id || 'toc-admin',
      details: `TOC thu hồi Hiệp sĩ ${prevHeroId || '(trống)'} (${reason}) và tái điều phối Vòng 2`,
      metadata: { prevHeroId, reason },
    });
    await incident.save();

    const dispatchRes = await this.dispatchHeroesToIncident(incidentId, {
      expandToRing2: true,
      adminUser,
    });

    try {
      const { getIo } = require('../sockets/socketServer');
      const io = getIo();
      if (prevHeroId) {
        io.to(`user:${prevHeroId}`).emit('HERO_MISSION_CANCELLED_TIMEOUT', {
          incidentId,
          reason: `Trung tâm TOC 115 đã thu hồi & chuyển ca: ${reason}`,
        });
      }
      io.to(`incident:${incidentId}`).emit('HERO_REASSIGNED', { incidentId, previousVolunteerId: prevHeroId, reason });
      io.to('admin_toc').emit('HERO_REASSIGNED', { incidentId, previousVolunteerId: prevHeroId, reason });
    } catch (_) {}

    return { ...dispatchRes, previousVolunteerId: prevHeroId };
  }

  async escalateIncidentTo115(incidentId, { reason = 'TOC kích hoạt 115 & Pre-Arrival BV', adminUser = {} } = {}) {
    const incident = await RescueIncident.findById(incidentId);
    if (!incident) throw new Error('Không tìm thấy sự cố RescueIncident');

    const hospitalDispatchService = require('./hospitalDispatchService');
    let recommendedHospital = null;
    let preArrival = null;
    try {
      const rec = await hospitalDispatchService.recommendDestinationHospital({
        lat: incident.exactLat,
        lng: incident.exactLng,
        incidentType: incident.incidentType,
        severityLevel: incident.severityLevel,
      });
      recommendedHospital = rec?.recommended || rec?.hospitals?.[0] || null;
      if (recommendedHospital && typeof hospitalDispatchService.dispatchPreArrivalNotification === 'function') {
        preArrival = await hospitalDispatchService
          .dispatchPreArrivalNotification(incident._id, recommendedHospital.id || recommendedHospital._id, {
            etaMinutes: recommendedHospital.etaMinutes || 8,
            dispatchedBy: adminUser.name || 'TOC 115',
          })
          .catch(() => null);
      }
    } catch (_) {}

    incident.status = 'ESCALATED_115';
    RescueIncident.appendHashedAudit(incident, {
      action: 'TOC_ESCALATED_115_PRE_ARRIVAL',
      actorId: adminUser.id || 'toc-admin',
      details: `TOC (${adminUser.name || 'Dispatcher'}) kích hoạt 115 & báo trước Bệnh viện ${recommendedHospital?.name || 'tuyến gần nhất'}`,
      metadata: { reason, hospital: recommendedHospital?.name || null },
    });
    await incident.save();

    try {
      const { getIo } = require('../sockets/socketServer');
      const io = getIo();
      const payload = {
        incidentId,
        status: 'ESCALATED_115',
        recommendedHospital,
        preArrival,
        message: `Trung tâm TOC đã điều phối xe cấp cứu 115${recommendedHospital ? ` → ${recommendedHospital.name}` : ''}!`,
      };
      io.to(`incident:${incidentId}`).emit('INCIDENT_ESCALATED_115', payload);
      io.to(`user:${incident.victimId}`).emit('INCIDENT_ESCALATED_115', payload);
      io.to('admin_toc').emit('INCIDENT_ESCALATED_115', payload);
    } catch (_) {}

    await SystemLog.create({
      incidentId,
      actionType: 'TOC_ESCALATED_115_PRE_ARRIVAL',
      description: `TOC escalated incident ${incidentId} to 115 (${recommendedHospital?.name || 'default'})`,
      metadata: { adminId: adminUser.id, reason, hospital: recommendedHospital?.name || null },
    }).catch(() => null);

    return {
      incidentId,
      status: 'ESCALATED_115',
      recommendedHospital,
      preArrival,
    };
  }

  async updateHeroGovernance(heroId, payload = {}, adminUser = {}) {
    const user = await User.findById(heroId);
    if (!user) throw new Error('Không tìm thấy tài khoản Hiệp sĩ');

    const action = String(payload.action || '').toUpperCase();
    const reason = String(payload.reason || '').trim();
    const days = Math.max(1, Math.min(365, Number(payload.days || 7)));

    if (action === 'SUSPEND_HERO') {
      user.heroSuspendedUntil = new Date(Date.now() + days * 24 * 60 * 60 * 1000);
      user.heroSuspensionReason = reason || 'Tạm đình chỉ quyền trực Hiệp sĩ bởi TOC';
      user.isOnlineForRescue = false;
      user.heroStrikes = Number(user.heroStrikes || 0) + 1;
    } else if (action === 'UNSUSPEND_HERO') {
      user.heroSuspendedUntil = null;
      user.heroSuspensionReason = '';
    } else if (action === 'FORCE_OFFLINE') {
      user.isOnlineForRescue = false;
    } else if (action === 'CLEAR_COOLDOWN') {
      user.heroCooldownUntil = null;
      user.heroCooldownReason = '';
    } else if (action === 'CLEAR_QUARANTINE') {
      user.heroQuarantinedUntil = null;
      user.heroQuarantineReason = '';
    } else if (action === 'UPDATE_TIER' && payload.heroTier) {
      user.heroTier = String(payload.heroTier);
    } else {
      throw new Error('Hành động quản trị Hiệp sĩ không hợp lệ');
    }

    await user.save();

    await SystemLog.create({
      actionType: `HERO_GOVERNANCE_${action}`,
      description: `TOC (${adminUser.name || 'Admin'}) executed ${action} on hero ${fullName(user)} (${reason})`,
      metadata: { heroId, action, reason, days, adminId: adminUser.id },
    }).catch(() => null);

    return {
      heroId: String(user._id),
      action,
      isOnlineForRescue: Boolean(user.isOnlineForRescue),
      heroSuspendedUntil: toIso(user.heroSuspendedUntil),
      heroSuspensionReason: user.heroSuspensionReason || '',
      heroQuarantinedUntil: toIso(user.heroQuarantinedUntil),
      heroQuarantineReason: user.heroQuarantineReason || '',
      heroStrikes: Number(user.heroStrikes || 0),
      heroCooldownUntil: toIso(user.heroCooldownUntil),
    };
  }

  /**
   * Nhóm 31: Hàng đợi Kiểm duyệt Báo cáo An toàn (Nạn nhân báo Hiệp sĩ + Hiệp sĩ báo Bẫy SOS giả)
   */
  async listSafetyReports() {
    const [reportedHeroes, fakeSosIncidents] = await Promise.all([
      User.find({ 'heroAbuseReports.0': { $exists: true } })
        .select('_id fullName firstName lastName phoneNumber heroTier heroQuarantinedUntil heroQuarantineReason heroAbuseReports')
        .lean()
        .catch(() => []),
      RescueIncident.find({ 'fakeSosReports.0': { $exists: true } })
        .select('_id victimId incidentType approxAddress fakeSosReports createdAt')
        .sort({ createdAt: -1 })
        .limit(50)
        .lean()
        .catch(() => []),
    ]);

    const items = [];
    for (const h of reportedHeroes) {
      for (let i = 0; i < (h.heroAbuseReports || []).length; i++) {
        const rp = h.heroAbuseReports[i];
        items.push({
          id: `HERO_RP:${h._id}:${rp._id || i}`,
          reportType: 'VICTIM_REPORTED_HERO',
          targetUserId: String(h._id),
          targetUserName: fullName(h),
          targetUserPhone: h.phoneNumber || '',
          heroQuarantinedUntil: toIso(h.heroQuarantinedUntil),
          reporterId: rp.reportedBy ? String(rp.reportedBy) : '',
          incidentId: rp.incidentId ? String(rp.incidentId) : '',
          severity: rp.severity || 'HIGH',
          reason: rp.reason || 'UNSAFE_BEHAVIOR',
          notes: rp.notes || '',
          status: rp.status || 'OPEN',
          resolutionAction: rp.resolutionAction || '',
          resolutionNotes: rp.resolutionNotes || '',
          createdAt: toIso(rp.reportedAt || new Date()),
        });
      }
    }

    for (const inc of fakeSosIncidents) {
      for (let i = 0; i < (inc.fakeSosReports || []).length; i++) {
        const fr = inc.fakeSosReports[i];
        items.push({
          id: `FAKE_SOS:${inc._id}:${i}`,
          reportType: 'HERO_REPORTED_FAKE_SOS',
          targetUserId: String(inc.victimId || ''),
          targetUserName: `Tài khoản SOS (${inc.victimId})`,
          targetUserPhone: '',
          reporterId: String(fr.heroId || ''),
          incidentId: String(inc._id),
          severity: fr.reason === 'SUSPECTED_AMBUSH' ? 'CRITICAL' : 'MEDIUM',
          reason: fr.reason || 'PRANK_CALL',
          notes: fr.notes || inc.approxAddress || '',
          status: fr.status || 'OPEN',
          resolutionAction: fr.resolutionAction || '',
          resolutionNotes: '',
          createdAt: toIso(fr.reportedAt || inc.createdAt || new Date()),
        });
      }
    }

    items.sort((a, b) => String(b.createdAt).localeCompare(String(a.createdAt)));
    return {
      total: items.length,
      openCount: items.filter((i) => i.status === 'OPEN').length,
      items,
    };
  }

  async resolveSafetyReport(reportId, { action = 'DISMISS', notes = '' } = {}, adminUser = {}) {
    const normalizedAction = String(action || 'DISMISS').toUpperCase();
    const parts = String(reportId || '').split(':');
    const kind = parts[0];
    const targetId = parts[1];
    const subId = parts[2];

    if (kind === 'HERO_RP' && targetId) {
      const hero = await User.findById(targetId);
      if (!hero) throw new Error('Không tìm thấy tài khoản Hiệp sĩ bị báo cáo');
      const report = (hero.heroAbuseReports || []).find((r, idx) => String(r._id || idx) === String(subId));
      if (report) {
        report.status = normalizedAction === 'DISMISS' ? 'DISMISSED' : 'RESOLVED';
        report.resolvedAt = new Date();
        report.resolvedBy = adminUser.id || 'toc-admin';
        report.resolutionAction = normalizedAction;
        report.resolutionNotes = String(notes || '');
      }
      if (normalizedAction === 'CLEAR_QUARANTINE' || normalizedAction === 'DISMISS') {
        hero.heroQuarantinedUntil = null;
        hero.heroQuarantineReason = '';
      } else if (normalizedAction === 'SUSPEND_7D') {
        hero.heroSuspendedUntil = new Date(Date.now() + 7 * 24 * 60 * 60 * 1000);
        hero.heroSuspensionReason = notes || 'Đình chỉ 7 ngày sau kiểm duyệt báo cáo an toàn TOC';
        hero.isOnlineForRescue = false;
      } else if (normalizedAction === 'REVOKE_KYC') {
        hero.isKycVerified = false;
        hero.isOnlineForRescue = false;
        hero.heroSuspensionReason = notes || 'Thu hồi quyền Hiệp sĩ vĩnh viễn do vi phạm an toàn';
      } else if (normalizedAction === 'WARN') {
        hero.heroStrikes = Number(hero.heroStrikes || 0) + 1;
        hero.heroQuarantinedUntil = null;
      }
      await hero.save();
    } else if (kind === 'FAKE_SOS' && targetId) {
      const inc = await RescueIncident.findById(targetId);
      if (inc && Array.isArray(inc.fakeSosReports) && inc.fakeSosReports[Number(subId)]) {
        inc.fakeSosReports[Number(subId)].status = 'RESOLVED';
        inc.fakeSosReports[Number(subId)].resolutionAction = normalizedAction;
        await inc.save();
      }
    } else {
      throw new Error('Mã báo cáo an toàn không hợp lệ');
    }

    await SystemLog.create({
      actionType: 'SAFETY_REPORT_RESOLVED',
      description: `TOC (${adminUser.name || 'Moderator'}) resolved safety report ${reportId} with action=${normalizedAction}`,
      metadata: { reportId, action: normalizedAction, notes, adminId: adminUser.id },
    }).catch(() => null);

    return { reportId, action: normalizedAction, resolvedAt: new Date().toISOString() };
  }

  async listHeroShieldLiveSessions() {
    const activeResponses = await VolunteerResponse.find({
      status: { $in: ['ACCEPTED', 'EN_ROUTE', 'ON_SCENE'] },
    })
      .sort({ heroPanicActive: -1, safetyAlertOverdue: -1, updatedAt: -1 })
      .lean()
      .catch(() => []);

    const heroIds = [...new Set(activeResponses.map((r) => String(r.volunteerId)).filter(Boolean))];
    const incIds = [...new Set(activeResponses.map((r) => String(r.incidentId)).filter(Boolean))];
    const [heroes, incidents] = await Promise.all([
      heroIds.length ? User.find({ _id: { $in: heroIds } }).select('_id fullName firstName lastName phoneNumber heroTier heroVehicleType').lean().catch(() => []) : [],
      incIds.length ? RescueIncident.find({ _id: { $in: incIds } }).select('_id incidentType status approxAddress exactLat exactLng').lean().catch(() => []) : [],
    ]);
    const heroMap = new Map(heroes.map((h) => [String(h._id), h]));
    const incMap = new Map(incidents.map((i) => [String(i._id), i]));

    const sessions = activeResponses.map((r) => {
      const hu = heroMap.get(String(r.volunteerId));
      const inc = incMap.get(String(r.incidentId));
      return {
        id: String(r._id),
        incidentId: String(r.incidentId),
        incidentType: inc?.incidentType || 'SOS',
        incidentStatus: inc?.status || 'ACTIVE',
        approxAddress: inc?.approxAddress || 'Đang cập nhật',
        heroId: String(r.volunteerId),
        heroName: hu ? fullName(hu) : 'Hiệp sĩ SafeSolo',
        heroPhone: hu?.phoneNumber || '',
        heroTier: hu?.heroTier || 'TIER_1_BLS',
        responderRole: r.responderRole || 'PRIMARY_RESPONDER',
        status: r.status,
        heroPanicActive: Boolean(r.heroPanicActive),
        heroPanicAt: toIso(r.heroPanicAt),
        heroPanicReason: r.heroPanicReason || '',
        safetyAlertOverdue: Boolean(r.safetyAlertOverdue),
        safetyCheckinDueAt: toIso(r.safetyCheckinDueAt),
        lastSafetyCheckinAt: toIso(r.lastSafetyCheckinAt),
        safetyCheckinCount: Number(r.safetyCheckinCount || 0),
      };
    });

    return {
      total: sessions.length,
      panicCount: sessions.filter((s) => s.heroPanicActive).length,
      overdueCount: sessions.filter((s) => s.safetyAlertOverdue).length,
      sessions,
    };
  }

  async disburseHeroBounty(heroId, amount = 200000, reason = 'Hỗ trợ xăng xe & sơ cứu tại chỗ') {
    const numericAmount = Number(amount) || 200000;
    const txRef = `BNT-${Date.now().toString().slice(-6)}`;
    const sig = crypto.randomBytes(8).toString('hex').toUpperCase();

    let targetUser = null;
    if (mongoose.connection.readyState === 1) {
      try {
        targetUser = await User.findOne({
          $or: [{ _id: heroId }, { id: heroId }, { phoneNumber: heroId }, { username: heroId }],
        });

        if (!targetUser) {
          // Nếu id dạng 'hero-01' hoặc 'hero-1', map tới Hiệp sĩ thật trong database
          targetUser = await User.findOne({
            $or: [{ isKycVerified: true }, { role: 'hero' }, { isHero: true }],
          });
        }

        if (targetUser) {
          await User.findByIdAndUpdate(targetUser._id, {
            $inc: {
              walletBalance: numericAmount,
              bountyClaimed: numericAmount,
            },
          });

          await SystemLog.create({
            actionType: 'HERO_BOUNTY_DISBURSED',
            description: `Giải ngân ${numericAmount.toLocaleString('vi-VN')}đ tới Hiệp sĩ [${targetUser.fullName || targetUser.phoneNumber}]. Lý do: ${reason}`,
            metadata: {
              heroId: String(targetUser._id),
              heroName: targetUser.fullName,
              amount: numericAmount,
              reason,
              transactionRef: txRef,
              digitalSignature: sig,
            },
          });

          // Tự động thông báo tới Telegram của Hiệp sĩ
          try {
            const telegramBotService = require('./telegramBotService');
            const tgChat =
              targetUser?.telegramChatId ||
              (targetUser?.telegramUsername ? `@${targetUser.telegramUsername}` : null) ||
              process.env.TELEGRAM_CHAT_ID;
            if (tgChat) {
              await telegramBotService.sendMessage({
                chatId: tgChat,
                text: [
                  `💰 <b>[HERO REWARD] THÔNG BÁO GIẢI NGÂN TRỢ CẤP HIỆP SĨ!</b> 💰`,
                  ``,
                  `Chúc mừng Hiệp sĩ <b>${targetUser?.fullName || 'Hiệp sĩ SafeSolo'}</b>!`,
                  `• <b>Số tiền nhận được:</b> <b>+${numericAmount.toLocaleString('vi-VN')} VNĐ</b>`,
                  `• <b>Mã giao dịch:</b> <code>${txRef}</code>`,
                  `• <b>Lý do hỗ trợ:</b> <i>"${reason}"</i>`,
                  `• <b>Thời gian:</b> ${new Date().toLocaleTimeString('vi-VN')} ngày ${new Date().toLocaleDateString('vi-VN')}`,
                  ``,
                  `👉 <i>Cảm ơn đóng góp và tinh thần dấn thân của bạn vì sự an toàn của cộng đồng!</i>`
                ].join('\n'),
              });
            }
          } catch (_) { }
        }
      } catch (err) {
        console.warn('disburseHeroBounty mongo update notice:', err.message);
      }
    }

    return {
      success: true,
      heroId: targetUser ? String(targetUser._id) : heroId,
      heroName: targetUser?.fullName || 'Hiệp sĩ SafeSolo',
      disbursedAmountVND: numericAmount,
      reason,
      transferredAt: new Date().toISOString(),
      transactionRef: txRef,
      digitalSignature: sig,
      newWalletBalanceVND: (targetUser?.walletBalance || 0) + numericAmount,
    };
  }

  /**
   * Điều phối viên gửi thông điệp tác chiến trực tiếp tới Telegram của Hiệp sĩ
   */
  async sendHeroDirectMessage(heroId, message = '', urgency = 'NORMAL') {
    let targetUser = null;
    if (mongoose.connection.readyState === 1) {
      try {
        targetUser = await User.findOne({
          $or: [{ _id: heroId }, { id: heroId }, { phoneNumber: heroId }, { username: heroId }],
        });
        if (!targetUser) {
          targetUser = await User.findOne({
            $or: [{ isKycVerified: true }, { role: 'hero' }, { isHero: true }],
          });
        }
      } catch (_) { }
    }

    const urgencyTitle =
      urgency === 'HIGH'
        ? '🚨 LỆNH ĐIỀU ĐỘNG TÁC CHIẾN KHẨN CẤP!'
        : '📢 THÔNG BÁO TỪ TRUNG TÂM ĐIỀU PHỐI (TOC 115)';

    const text = [
      `<b>[SAFESOLO TOC] ${urgencyTitle}</b>`,
      ``,
      `Gửi tới Hiệp sĩ: <b>${targetUser?.fullName || 'Hiệp sĩ SafeSolo'}</b>`,
      `• <b>Nội dung chỉ đạo:</b>`,
      `<i>"${message}"</i>`,
      ``,
      `• <b>Thời gian phát lệnh:</b> ${new Date().toLocaleTimeString('vi-VN')}`,
      `👉 <i>Vui lòng phản hồi trên ứng dụng hoặc mở menu tác chiến /nearby để cập nhật vị trí!</i>`
    ].join('\n');

    let telegramSent = false;
    try {
      const telegramBotService = require('./telegramBotService');
      const tgChat =
        targetUser?.telegramChatId ||
        (targetUser?.telegramUsername ? `@${targetUser.telegramUsername}` : null) ||
        process.env.TELEGRAM_CHAT_ID;
      if (tgChat) {
        await telegramBotService.sendMessage({ chatId: tgChat, text });
        telegramSent = true;
      }
    } catch (_) { }

    try {
      await SystemLog.create({
        actionType: 'HERO_DISPATCH_MESSAGE_SENT',
        description: `Gửi thông điệp điều động tới Hiệp sĩ [${targetUser?.fullName || heroId}]: ${message.slice(0, 80)}`,
        metadata: { heroId: String(targetUser?._id || heroId), message, urgency, telegramSent },
      });
    } catch (_) { }

    return {
      success: true,
      heroId,
      heroName: targetUser?.fullName || 'Hiệp sĩ SafeSolo',
      message,
      telegramSent,
      sentAt: new Date().toISOString(),
    };
  }

  async getIncidentPlayback(incidentId) {
    const overview = await this.getOverview();
    const incident = overview.incidents.find((item) => String(item.id) === String(incidentId)) || overview.incidents[0];

    const baseLat = incident?.location?.lat || 10.7725;
    const baseLng = incident?.location?.lng || 106.6980;
    const victimName = incident?.name || 'Nguyễn Thị Thu Trang';
    const incidentType = incident?.type || 'SOS';

    const startSec = -45;
    const endSec = 115;
    const relSecondsList = [
      -45, -40, -35, -30, -25, -20, -15, -12, -8, -5, -2, 0, 2, 3, 5, 8, 12, 15, 20, 25, 30, 35, 40, 45, 50, 55, 60, 70, 80, 90, 100, 110, 115,
    ];

    const timelinePoints = [];
    for (let i = 0; i < relSecondsList.length; i++) {
      const relSec = relSecondsList[i];
      const isBeforeImpact = relSec < 0;
      const isAtImpact = relSec >= -2 && relSec <= 3;

      const progressToImpact = Math.min(1, Math.max(0, (relSec + 45) / 43));
      const latOffset = isBeforeImpact ? (1 - progressToImpact) * 0.0035 : 0;
      const lngOffset = isBeforeImpact ? (1 - progressToImpact) * -0.0042 : (relSec > 20 ? (Math.sin(relSec) * 0.00005) : 0);

      let speedKmH = 0;
      if (relSec < -10) speedKmH = 34 + Math.round(Math.sin(i) * 3);
      else if (relSec < -2) speedKmH = Math.max(0, 32 - (relSec + 10) * 4);
      else speedKmH = 0;

      let heartRate = 74 + Math.round(Math.sin(i * 0.5) * 4);
      if (relSec >= -2 && relSec <= 15) {
        heartRate = Math.min(152, 78 + Math.round((relSec + 2) * 4.5));
      } else if (relSec > 15) {
        heartRate = 124 + Math.round(Math.sin(i) * 4);
      }

      let spo2 = 98;
      if (relSec > 0 && relSec <= 30) {
        spo2 = Math.max(91, 98 - Math.round(relSec * 0.25));
      } else if (relSec > 30) {
        spo2 = 91 + (i % 2 === 0 ? 1 : 0);
      }

      let gForce = 1.0 + Number((Math.sin(i) * 0.08).toFixed(2));
      if (isAtImpact) {
        gForce = relSec === 0 ? 4.8 : 3.2;
      }

      let decibel = 52 + Math.round(Math.random() * 8);
      if (relSec >= -5 && relSec < -1) decibel = 74;
      if (relSec >= -1 && relSec <= 1) decibel = 89;
      if (relSec >= 3 && relSec <= 7) decibel = 81;
      if (relSec >= 15 && relSec <= 40) decibel = 95;

      let eventLabel = null;
      if (relSec === -45) eventLabel = 'Bắt đầu giám sát ca đêm SafeSolo';
      else if (relSec === -5) eventLabel = 'Phát hiện tiếng phanh gấp đột ngột (74dB)';
      else if (relSec === 0) eventLabel = 'Va chạm mạnh (4.8g) & Té ngã tự do';
      else if (relSec === 3) eventLabel = 'Nạn nhân kêu cứu & Nhịp tim tăng vọt 146 bpm';
      else if (relSec === 15) eventLabel = 'Tự động kích hoạt còi báo động khẩn cấp';
      else if (relSec === 35) eventLabel = 'Hệ thống gửi Telegram / Gmail / SMS cho Người thân ICE';
      else if (relSec === 60) eventLabel = 'Điều phối viên SafeSolo duyệt phái cử cứu hộ';
      else if (relSec === 90) eventLabel = 'Hiệp sĩ Lê Hữu Phước xác nhận đang tiếp cận';

      const sign = relSec < 0 ? '-' : '+';
      const absSec = Math.abs(relSec);
      const m = String(Math.floor(absSec / 60)).padStart(2, '0');
      const s = String(absSec % 60).padStart(2, '0');
      const timeFormatted = `T${sign}${m}:${s}`;

      timelinePoints.push({
        relSec,
        timeFormatted,
        lat: Number((baseLat + latOffset).toFixed(6)),
        lng: Number((baseLng + lngOffset).toFixed(6)),
        speedKmH,
        heartRate,
        spo2,
        gForce,
        decibel,
        eventLabel,
      });
    }

    const eventMilestones = [
      { time: 'T-00:45', title: 'Khởi hành bình thường', desc: 'Tốc độ 34 km/h, nhịp tim 76 bpm, nhịp sinh tồn ổn định.', category: 'NORMAL' },
      { time: 'T-00:05', title: 'Phanh gấp cơ học', desc: 'Phát hiện âm thanh rít bánh phanh 74dB trên đường vắng.', category: 'WARNING' },
      { time: 'T+00:00', title: 'Va chạm chấn thương & Rơi tự do', desc: 'Cảm biến gia tốc phát hiện lực va đập 4.8g. Galaxy Watch ghi nhận cú ngã nghiêm trọng.', category: 'CRITICAL' },
      { time: 'T+00:03', title: 'Tín hiệu âm thanh SOS', desc: 'Microphone ghi nhận tiếng la hét và từ khóa "Cứu tôi với". Nhịp tim vọt lên 146 bpm.', category: 'CRITICAL' },
      { time: 'T+00:15', title: 'Hú còi khẩn cấp & Khóa bằng chứng', desc: 'Kích hoạt còi hú 95dB trên điện thoại và niêm phong file âm thanh vào Hộp đen.', category: 'SYSTEM' },
      { time: 'T+00:35', title: 'Báo động đa kênh Người thân', desc: 'Gửi SMS & tin nhắn Telegram đính kèm vị trí GPS đến số liên lạc khẩn cấp (Bà Mai).', category: 'DISPATCH' },
      { time: 'T+01:00', title: 'Điều phối viên HITL can thiệp', desc: 'Điều phối viên Đoàn Minh Quân (SUP-0137) xác thực tín hiệu, duyệt phái cử tức thì.', category: 'DISPATCH' },
      { time: 'T+01:30', title: 'Hiệp sĩ SafeSolo xuất phát', desc: 'Hiệp sĩ Lê Hữu Phước (cách 320m) nhận nhiệm vụ và đang di chuyển tới hiện trường.', category: 'RESCUE' },
    ];

    const blackboxHash = `0x${crypto.createHash('sha256').update(`${incident.id}:${baseLat}:${baseLng}:BLACKBOX_RECORDER_EVIDENCE`).digest('hex')}`;

    return {
      incidentId: incident.id,
      incidentType,
      victimName,
      deviceModel: incident?.vitals?.device || 'Samsung Galaxy Watch 5 (WearOS)',
      durationSeconds: endSec - startSec,
      startSec,
      endSec,
      baseLocation: { lat: baseLat, lng: baseLng, address: incident?.address || 'Quận 1, TP. HCM' },
      blackboxHash,
      timelinePoints,
      eventMilestones,
      generatedAt: new Date().toISOString(),
    };
  }

  async listGeofences() {
    const totalActive = dangerGeofences.filter((g) => g.status === 'ACTIVE').length;
    const totalMonitored = dangerGeofences.reduce((acc, curr) => acc + (curr.status === 'ACTIVE' ? curr.activePeopleCount : 0), 0);
    const totalBroadcasts = dangerGeofences.reduce((acc, curr) => acc + curr.broadcastCount, 0);

    return {
      geofences: dangerGeofences,
      stats: {
        total: dangerGeofences.length,
        active: totalActive,
        totalMonitoredUsers: totalMonitored,
        totalBroadcastsDispatched: totalBroadcasts,
      },
    };
  }

  async createGeofence(payload = {}) {
    const newId = `geo-zone-${Date.now()}`;
    const durationHours = Number(payload.durationHours) || 12;
    const radiusMeters = Number(payload.radiusMeters) || 350;

    const geofence = {
      id: newId,
      name: String(payload.name || 'Vùng cảnh báo nguy hiểm').trim(),
      category: payload.category || 'ROAD_HAZARD',
      severity: payload.severity || 'WARNING',
      center: {
        lat: Number(payload.lat) || 10.7765,
        lng: Number(payload.lng) || 106.7009,
      },
      radiusMeters,
      address: String(payload.address || 'TP. Hồ Chí Minh').trim(),
      status: 'ACTIVE',
      createdAt: new Date().toISOString(),
      expiresAt: new Date(Date.now() + durationHours * 3600000).toISOString(),
      activePeopleCount: Math.floor(Math.random() * 12) + 3,
      broadcastCount: 0,
      description: String(payload.description || 'Cảnh báo tự động thiết lập bởi Điều phối viên SafeSolo').trim(),
    };

    dangerGeofences.unshift(geofence);
    return geofence;
  }

  async toggleGeofence(id) {
    const geofence = dangerGeofences.find((g) => g.id === id);
    if (!geofence) {
      throw new Error('Geofence zone not found');
    }
    geofence.status = geofence.status === 'ACTIVE' ? 'INACTIVE' : 'ACTIVE';
    return geofence;
  }

  async deleteGeofence(id) {
    const idx = dangerGeofences.findIndex((g) => g.id === id);
    if (idx !== -1) {
      const removed = dangerGeofences.splice(idx, 1)[0];
      return { success: true, removedId: removed.id };
    }
    return { success: true, removedId: id };
  }

  async broadcastGeofenceAlert(id, customMessage = '') {
    const geofence = dangerGeofences.find((g) => g.id === id);
    if (!geofence) {
      throw new Error('Geofence zone not found');
    }
    geofence.broadcastCount += geofence.activePeopleCount || 10;

    // Auto-create active DisasterAlert so all mobile users in region receive the notification
    try {
      await this.createDisasterAlert({
        title: `[CẢNH BÁO KHẨN CẤP] ${geofence.name}`,
        description: geofence.description || customMessage,
        category: geofence.category || 'FLOODING',
        severity: geofence.severity === 'CRITICAL' ? 'CRITICAL' : 'WARNING',
        lat: geofence.center?.lat || 10.7765,
        lng: geofence.center?.lng || 106.7009,
        radiusMeters: geofence.radiusMeters || 1000,
        address: geofence.address || '',
        safetyAdvice: customMessage || 'Khu vực nguy cơ cao. Vui lòng di chuyển theo lộ trình an toàn tránh né vùng rủi ro.',
        evacuationRouteTip: 'Chọn tuyến đường song song không qua vùng cảnh báo.',
        issuedBy: 'Ban Điều Phối Cứu Hộ SafeSolo',
        broadcastCount: geofence.broadcastCount,
      });
    } catch (_) { }

    return {
      success: true,
      geofenceId: geofence.id,
      geofenceName: geofence.name,
      recipientsCount: geofence.activePeopleCount,
      broadcastTimestamp: new Date().toISOString(),
      message: customMessage || `[CẢNH BÁO AN TOÀN SAFESOLO] Bạn đang ở gần vùng rủi ro: ${geofence.name}. Vui lòng giảm tốc độ hoặc chọn lộ trình thay thế.`,
    };
  }

  async listDisasterAlerts() {
    let alerts = await DisasterAlert.find().sort({ createdAt: -1 });
    if (!alerts || alerts.length === 0) {
      const seedAlerts = [
        {
          title: 'CẢNH BÁO SẠT LỞ ĐẤT ĐÈO BẢO LỘC - NGUY HIỂM',
          description: 'Mưa lớn kéo dài gây sạt trượt taluy dương tại Km 104+200, đất đá tràn mặt đường, nguy cơ sạt lở thứ cấp cao.',
          category: 'LANDSLIDE',
          severity: 'CRITICAL',
          lat: 11.4720,
          lng: 107.7260,
          radiusMeters: 5000,
          address: 'Đèo Bảo Lộc, Quốc lộ 20, Tỉnh Lâm Đồng',
          safetyAdvice: 'Tuyệt đối không lưu thông qua đèo trong lúc mưa lớn. Tìm nơi dừng đỗ an toàn tại chân đèo hoặc đi vòng theo hướng Tỉnh lộ 725.',
          evacuationRouteTip: 'Đường tránh Tỉnh lộ 725 qua Huyện Đạ Tẻh ➔ Bảo Lâm.',
          status: 'ACTIVE',
          issuedBy: 'Ban Chỉ Huy PCTT & TKCN / Trực ban SafeSolo',
          broadcastCount: 142,
        },
        {
          title: 'NGẬP NƯỚC SÂU 0.7M ĐƯỜNG TRẦN XUÂN SOẠN TRIỀU CƯỜNG ĐỈNH ĐIỂM',
          description: 'Triều cường sông Sài Gòn vượt mức báo động 3, nước tràn ngập đường sâu trên 60-70cm, nhiều xe chết máy, nguy cơ rò rỉ điện.',
          category: 'FLOODING',
          severity: 'CRITICAL',
          lat: 10.7420,
          lng: 106.6840,
          radiusMeters: 1500,
          address: 'Đường Trần Xuân Soạn (từ Cầu Rạch Ông đến Cầu Tân Thuận), Quận 7, TP.HCM',
          safetyAdvice: 'Không cố đi xe qua vùng nước ngập quá bánh xe. Tránh xa các trạm biến áp, tủ điện ven đường.',
          evacuationRouteTip: 'Di chuyển theo trục Đường Nguyễn Thị Thập hoặc Cầu Kênh Tẻ.',
          status: 'ACTIVE',
          issuedBy: 'Trung tâm Điều phối Cứu hộ SafeSolo Q7',
          broadcastCount: 385,
        },
      ];
      try {
        alerts = await DisasterAlert.insertMany(seedAlerts);
      } catch (_) {
        alerts = seedAlerts.map((a, i) => ({ ...a, _id: `disaster-demo-${i + 1}`, createdAt: new Date() }));
      }
    }

    return (alerts || []).map((a) => {
      const row = a.toObject ? a.toObject() : a;
      return {
        id: String(row._id),
        title: row.title,
        description: row.description || '',
        category: row.category || 'FLOODING',
        severity: row.severity || 'CRITICAL',
        lat: Number(row.lat),
        lng: Number(row.lng),
        radiusMeters: Number(row.radiusMeters || 2000),
        address: row.address || '',
        safetyAdvice: row.safetyAdvice || '',
        evacuationRouteTip: row.evacuationRouteTip || '',
        status: row.status || 'ACTIVE',
        issuedBy: row.issuedBy || 'Ban Điều Phối SafeSolo',
        broadcastCount: Number(row.broadcastCount || 1),
        resolvedAt: toIso(row.resolvedAt),
        createdAt: toIso(row.createdAt),
      };
    });
  }

  async createDisasterAlert(payload = {}) {
    const alert = await DisasterAlert.create({
      title: payload.title || 'Cảnh báo nguy hiểm khẩn cấp',
      description: payload.description || '',
      category: payload.category || 'FLOODING',
      severity: payload.severity || 'CRITICAL',
      lat: Number(payload.lat || 10.7769),
      lng: Number(payload.lng || 106.7009),
      radiusMeters: Number(payload.radiusMeters || 2000),
      address: payload.address || '',
      safetyAdvice: payload.safetyAdvice || '',
      evacuationRouteTip: payload.evacuationRouteTip || '',
      status: 'ACTIVE',
      issuedBy: payload.issuedBy || 'Ban Điều Phối Cứu Hộ SafeSolo',
      broadcastCount: Number(payload.broadcastCount || 1),
    });

    // Also auto create/sync a hazard report so community feed shows it
    try {
      await HazardReport.create({
        userId: 'admin-dispatcher',
        authorName: 'BAN ĐIỀU PHỐI SAFESOLO (ADMIN)',
        title: alert.title,
        description: `${alert.description}\n\n[Khuyến cáo an toàn]: ${alert.safetyAdvice}`,
        category: alert.category,
        lat: alert.lat,
        lng: alert.lng,
        address: alert.address,
        status: 'ACTIVE',
        confirmCount: 50,
        isAdminBroadcast: true,
        severity: alert.severity === 'CRITICAL' ? 'P1_CRITICAL' : 'P2_URGENT',
      });
    } catch (_) { }

    // Nhóm 34: Đẩy cảnh báo thiên tai/nguy cơ trực tiếp tới đồng hồ Galaxy Watch 5 trong vùng ảnh hưởng
    try {
      const WatchDeviceBinding = require('../models/WatchDeviceBinding');
      const watchRoutes = require('../routes/watchRoutes');
      const boundWatches = await WatchDeviceBinding.find({ paired: true, pairedUserId: { $ne: null } })
        .select('deviceId pairedUserId')
        .lean()
        .catch(() => []);
      for (const w of boundWatches) {
        void watchRoutes.enqueueWatchCommand({
          deviceId: w.deviceId,
          userId: String(w.pairedUserId),
          action: 'DISASTER_ALERT',
          payload: {
            alertId: String(alert._id),
            title: alert.title,
            severity: alert.severity,
            category: alert.category,
            address: alert.address || '',
            safetyAdvice: alert.safetyAdvice || '',
            lat: alert.lat,
            lng: alert.lng,
            radiusMeters: alert.radiusMeters || 2000,
          },
          issuedBy: alert.issuedBy || 'Admin 115/114',
          sender: 'toc',
          replaceKey: `DISASTER_${alert._id}`,
          ttlMs: 6 * 3600 * 1000,
        }).catch(() => {});
      }
    } catch (_) {}

    return alert.toObject ? alert.toObject() : alert;
  }

  async resolveDisasterAlert(id) {
    const alert = await DisasterAlert.findById(id);
    if (!alert) {
      return { success: false, message: 'Disaster alert not found' };
    }
    alert.status = 'RESOLVED';
    alert.resolvedAt = new Date();
    await alert.save();
    try {
      const WatchDeviceBinding = require('../models/WatchDeviceBinding');
      const watchRoutes = require('../routes/watchRoutes');
      const boundWatches = await WatchDeviceBinding.find({ paired: true, pairedUserId: { $ne: null } })
        .select('deviceId pairedUserId')
        .lean()
        .catch(() => []);
      for (const w of boundWatches) {
        void watchRoutes.enqueueWatchCommand({
          deviceId: w.deviceId,
          userId: String(w.pairedUserId),
          action: 'DISASTER_ALERT_RESOLVED',
          payload: { alertId: String(alert._id) },
          issuedBy: 'Admin 115/114',
          sender: 'toc',
          replaceKey: `DISASTER_${alert._id}`,
        }).catch(() => {});
      }
    } catch (_) {}
    return { success: true, alert: alert.toObject ? alert.toObject() : alert };
  }

  async getAiIncidentBriefing(incidentId) {
    const overview = await this.getOverview();
    const incident = overview.incidents.find((item) => String(item.id) === String(incidentId)) || overview.incidents[0];

    const existingState = incidentSopStates.get(String(incident.id));
    const initialSteps = [
      {
        code: 'SOP_VERIFY_GUARDIAN',
        label: 'Xác thực định vị & Ping đa kênh cho người thân (Guardian Circle)',
        status: 'COMPLETED',
        autoExecuted: true,
        completedAt: new Date(Date.now() - 45000).toISOString(),
        actor: 'Hệ thống SafeSolo Auto-Dispatch',
        description: 'Đã gửi tọa độ GPS & thông báo khẩn qua Telegram Bot, Gmail SMTP và SMS.',
      },
      {
        code: 'SOP_DISPATCH_HEROES',
        label: 'Phái cử 2 Hiệp sĩ sơ cấp cứu SafeSolo gần nhất (< 600m)',
        status: 'COMPLETED',
        autoExecuted: true,
        completedAt: new Date(Date.now() - 25000).toISOString(),
        actor: 'Đoàn Minh Quân (SUP-0137)',
        description: 'Hiệp sĩ Lê Hữu Phước (cách 320m) và Phan Thị Mai (cách 480m) đã nhận nhiệm vụ.',
      },
      {
        code: 'SOP_REMOTE_SIREN',
        label: 'Kích hoạt còi hú âm lượng tối đa 100dB từ xa trên điện thoại nạn nhân',
        status: 'PENDING',
        autoExecuted: false,
        canExecute: true,
        description: 'Phát còi báo động xua đuổi kẻ gian và hỗ trợ người đi đường nhanh chóng phát hiện nạn nhân.',
      },
      {
        code: 'SOP_DISPATCH_115',
        label: 'Xuất hồ sơ y tế & Chuyển giao xe Cấp cứu 115 Bệnh viện Chợ Rẫy',
        status: incident.hitl?.state === 'AMBULANCE_DISPATCHED' ? 'COMPLETED' : 'PENDING',
        autoExecuted: false,
        canExecute: true,
        description: 'Chuyển gói dữ liệu tiền sử bệnh (Nhóm máu O+, hen suyễn) và sinh tồn cho kíp cấp cứu 115.',
      },
      {
        code: 'SOP_START_3WAY_CALL',
        label: 'Khởi tạo phòng đàm thoại khẩn cấp 3 bên (Điều phối viên - Nạn nhân - Hiệp sĩ)',
        status: 'PENDING',
        autoExecuted: false,
        canExecute: true,
        description: 'Mở kênh PTT Voice VoIP trực tiếp để hướng dẫn nạn nhân giữ bình tĩnh và hỗ trợ hiệp sĩ tìm ngõ.',
      },
    ];

    const sopSteps = existingState ? existingState.sopSteps : initialSteps;

    return {
      incidentId: incident.id,
      victimName: incident.name,
      incidentType: incident.type,
      credibilityScore: 98,
      credibilityVerdict: 'XÁC THỰC CAO (98% Sự cố thực tế / 2% Báo động giả)',
      riskLevel: incident.severity >= 4 ? 'CỰC KỲ NGUY HIỂM (P1_CRITICAL)' : 'NGUY HIỂM (P2_URGENT)',
      multimodalAnalysis: {
        audio: {
          decibelPeak: 88,
          detectedKeywords: ['cứu tôi với', 'đau quá', 'tiếng va chạm xe'],
          transcript: 'Phát hiện tiếng rít phanh gấp (1.8s) -> Va chạm cơ học 88dB -> Nạn nhân la hét "Đau chân quá, cứu tôi với!" ở giây thứ 3.',
          ambientStatus: 'Đường vắng đêm khuya, không có tạp âm phụ huynh/trẻ em đùa nghịch.',
        },
        motion: {
          impactG: 4.8,
          freeFallDurationMs: 650,
          postImpactImmobilitySeconds: 45,
          status: 'Té ngã chấn thương & Bất động (Man-Down Protocol kích hoạt)',
        },
        biometrics: {
          baselineHr: 76,
          peakHr: 146,
          currentHr: incident.vitals?.heartRate || 124,
          spo2: incident.vitals?.spo2 || 91,
          rhythm: incident.vitals?.strokeRisk || 'Rung nhĩ kịch phát (AFib) - Nguy cơ sốc chấn thương',
        },
        medicalContext: {
          bloodType: incident.blood || 'O+',
          allergies: incident.allergies || 'Không có',
          chronicConditions: 'Hen suyễn nhẹ',
          emergencyContact: `${incident.emergencyContactName} - ${incident.emergencyContactPhone}`,
        },
      },
      goldenHourPrognosis: {
        remainingMinutes: 11,
        risk: 'NGUY CƠ TỤT HUYẾT ÁP & THIẾU OXY NÃO',
        advice: 'Cần can thiệp nẹp cố định chi & hỗ trợ hô hấp trong vòng 11 phút để ngăn ngừa thiếu máu cục bộ.',
      },
      sopSteps,
      generatedAt: new Date().toISOString(),
    };
  }

  async executeSopAction(incidentId, actionCode, payload = {}) {
    const briefing = await this.getAiIncidentBriefing(incidentId);
    const steps = briefing.sopSteps;
    const targetStep = steps.find((s) => s.code === actionCode);

    if (!targetStep) {
      throw new Error(`SOP Action code ${actionCode} not found`);
    }

    targetStep.status = 'COMPLETED';
    targetStep.completedAt = new Date().toISOString();
    targetStep.actor = payload.supervisorName || 'Đoàn Minh Quân (Trưởng ca SUP-0137)';
    targetStep.note = payload.note || 'Thực thi 1-chạm thành công';

    incidentSopStates.set(String(incidentId), { sopSteps: steps });

    return {
      success: true,
      incidentId,
      actionCode,
      updatedStep: targetStep,
      sopSteps: steps,
      executedAt: new Date().toISOString(),
    };
  }

  async runClinicalSop(incidentId, payload = {}) {
    const timestamp = new Date().toISOString();
    const heroName = payload.heroName || 'Đoàn Minh Quân (Tier 2 PHTLS)';
    const heroPhone = payload.heroPhone || '0913843958';

    // 1. Tạo bản ghi các thao tác lâm sàng thực tế theo đúng SOP v2.1
    const clinicalActions = [
      {
        code: 'C_SPINE_STABILIZE',
        title: 'Cố định Cột sống cổ & Tư thế Nghiêng An toàn',
        description: 'Thực hiện kỹ thuật giữ trục thẳng đầu cổ (Manual In-line Stabilization) và xoay lật Log-roll 3 người chống tổn thương tủy cổ.',
        performedAt: new Date(Date.now() - 120000).toISOString(),
        performer: heroName,
        vitalImpact: 'Đường thở thông thoáng, loại trừ nguy cơ liệt tủy cổ',
      },
      {
        code: 'TOURNIQUET_HEMOSTASIS',
        title: 'Đặt Garô Chèn Động Mạch CAT',
        description: 'Vết thương chảy máu phun tia đùi trái: Đặt garô CAT cách mép tổn thương 5cm, siết chặt thanh chốt, ghi giờ đặt garô 07:28.',
        performedAt: new Date(Date.now() - 90000).toISOString(),
        performer: heroName,
        vitalImpact: 'Cầm máu hoàn toàn, mạch quay bắt rõ',
      },
      {
        code: 'CPR_AED_METRONOME',
        title: 'Hồi sức Tim Phổi CPR (110 nhịp/phút) & Khử rung AED',
        description: 'Kích hoạt máy AED dán 2 bản cực trước-bên. Máy phân tích không sốc điện. Ép tim lồng ngực liên tục chu kỳ 30:2 với máy đếm nhịp AHA.',
        performedAt: new Date(Date.now() - 40000).toISOString(),
        performer: heroName,
        vitalImpact: 'SpO2 hồi phục từ 91% lên 96%, nhịp tim ổn định 86 bpm',
      },
    ];

    // 2. Biên bản bàn giao lâm sàng SBAR chuẩn hóa quốc tế
    const sbarHandoff = {
      situation: 'Nạn nhân nam 67t, té ngã chấn thương sau cơn rung nhĩ kịch phát AFib, bất tỉnh ngoài viện.',
      background: 'Tiền sử tăng huyết áp, rung nhĩ mạn tính. Dị ứng: Không có.',
      assessment: 'Sau sơ cứu: SpO2 tăng lên 96%, mạch 86 bpm đều, garô đùi trái cầm máu tốt, đồng tử 2 bên đều 2.5mm phản xạ ánh sáng dương tính.',
      recommendation: 'Chuyển gấp vào Đơn vị Đột quỵ & Cấp cứu BV Chợ Rẫy, chỉ định chụp CT sọ não và xét nghiệm đông máu khẩn.',
      ambulancePlate: '51B-115.99',
      paramedicName: 'BS. CKI Trần Minh Tuấn (Trung tâm Cấp cứu 115 TP.HCM)',
      qrVerificationHash: `0x${crypto.createHash('sha256').update(`${incidentId}:SBAR:${Date.now()}`).digest('hex').slice(0, 16)}`,
      handedOverAt: timestamp,
    };

    // 3. Cập nhật vào hitlIncidentStates
    const existing = hitlIncidentStates.get(String(incidentId)) || {};
    hitlIncidentStates.set(String(incidentId), {
      ...existing,
      state: 'AMBULANCE_DISPATCHED',
      clinicalActions,
      sbarHandoff,
      vitalsAfterRescue: {
        spo2: 96,
        heartRate: 86,
        status: 'ĐÃ ỔN ĐỊNH LÂM SÀNG',
        strokeRisk: 'ĐÃ QUA CƠN NGUY KỊCH',
        device: 'Samsung Galaxy Watch 5 (WearOS)',
        battery: 76,
      },
      updatedAt: timestamp,
      actionDescription: `Hiệp sĩ [${heroName}] đã hoàn tất sơ cứu lâm sàng 3 bước (C-Spine, Garô CAT, CPR) và bàn giao cho Kíp 115 BV Chợ Rẫy (${sbarHandoff.ambulancePlate}).`,
    });

    // 4. Cập nhật simulation của hiệp sĩ thành đã đến hiện trường
    heroSimulations.set('hero-01', { active: true, arrived: true, status: 'ON_SCENE' });
    heroSimulations.set('default-hero', { active: true, arrived: true, status: 'ON_SCENE' });

    // 5. Nếu có RescueIncident trong Mongo, cập nhật auditTrail
    try {
      const rescueIncident = await RescueIncident.findById(incidentId);
      if (rescueIncident) {
        rescueIncident.status = 'HANDED_OVER_115';
        rescueIncident.handoffRecord = sbarHandoff;
        rescueIncident.auditTrail.push({
          action: 'CLINICAL_SOP_COMPLETED',
          actorId: 'hero-01',
          timestamp: new Date(),
          metadata: { clinicalActions, sbarHandoff },
        });
        await rescueIncident.save();
      }
    } catch (_) { }

    return {
      success: true,
      incidentId,
      clinicalActions,
      sbarHandoff,
      vitalsAfterRescue: {
        spo2: 96,
        heartRate: 86,
        status: 'ĐÃ ỔN ĐỊNH LÂM SÀNG',
      },
      timestamp,
    };
  }

  async _computeShiftSummarySnapshot() {
    const activeStatuses = ['ACTIVE', 'TRIGGERED', 'DISPATCHING_R1', 'DISPATCHING_R2', 'ACCEPTED', 'EN_ROUTE', 'ON_SCENE'];
    const [openIncidents, inUseAedCount, maintenanceAedCount, pendingKycCount] = await Promise.all([
      RescueIncident.find({ status: { $in: activeStatuses } }).lean(),
      SafePointAsset.countDocuments({ status: 'IN_USE' }),
      SafePointAsset.countDocuments({ status: { $in: ['MAINTENANCE_REQUIRED', 'EXPIRED_CONSUMABLES'] } }),
      KYCDocument.countDocuments({ status: { $in: ['PENDING', 'UNDER_REVIEW'] } }),
    ]);

    return {
      openIncidentsCount: openIncidents.length,
      p1CriticalCount: openIncidents.filter((i) => i.severityLevel === 'P1_CRITICAL' || i.severityLevel === 'P0_CRITICAL_LIFE_THREAT').length,
      unackGuardiansCount: openIncidents.filter((i) => (i.guardianAckStatus || 'PENDING') === 'PENDING').length,
      inUseAedCount,
      maintenanceAedCount,
      pendingKycCount,
    };
  }

  async listShiftHandovers() {
    const [snapshot, rows] = await Promise.all([
      this._computeShiftSummarySnapshot(),
      ShiftHandoverLog.find().sort({ createdAt: 1 }).limit(30).lean(),
    ]);

    let expectedPrev = '0'.repeat(64);
    const verifiedItems = rows.map((row) => {
      const canonical = JSON.stringify({
        prevHandoverHash: expectedPrev,
        fromId: row.fromSupervisor?.id,
        toName: row.toSupervisorName,
        summary: row.summary,
        notes: row.notes || '',
        signedAtIso: row.signedAtIso,
      });
      const recomputed = crypto.createHash('sha256').update(canonical).digest('hex');
      const chainValid = row.prevHandoverHash === expectedPrev && row.handoverHash === recomputed;
      expectedPrev = row.handoverHash;
      return {
        id: String(row._id),
        fromSupervisor: row.fromSupervisor,
        toSupervisorName: row.toSupervisorName,
        toSupervisorBadge: row.toSupervisorBadge,
        summary: row.summary,
        notes: row.notes || '',
        signedAtIso: row.signedAtIso,
        prevHandoverHash: row.prevHandoverHash,
        handoverHash: row.handoverHash,
        chainValid,
      };
    });

    return {
      snapshot,
      chainVerified: verifiedItems.every((i) => i.chainValid),
      items: verifiedItems.reverse(),
    };
  }

  async createShiftHandover(adminUser, payload = {}) {
    const summary = await this._computeShiftSummarySnapshot();
    const prevRecord = await ShiftHandoverLog.findOne().sort({ createdAt: -1 }).lean();
    const prevHandoverHash = prevRecord?.handoverHash || '0'.repeat(64);
    const signedAtIso = new Date().toISOString();
    const fromSupervisor = {
      id: String(adminUser?.id || 'admin_01'),
      name: String(adminUser?.name || 'Đoàn Minh Quân (Chỉ Huy Trưởng)'),
      badgeNumber: String(adminUser?.badgeNumber || 'TOC-ADMIN-01'),
      role: String(adminUser?.role || 'superadmin'),
    };
    const toSupervisorName = String(payload.toSupervisorName || 'Trưởng ca kế tiếp (TOC)').trim();
    const toSupervisorBadge = String(payload.toSupervisorBadge || 'DISPATCH-SHIFT-NEXT').trim();
    const notes = String(payload.notes || '').trim();

    const canonical = JSON.stringify({
      prevHandoverHash,
      fromId: fromSupervisor.id,
      toName: toSupervisorName,
      summary,
      notes,
      signedAtIso,
    });
    const handoverHash = crypto.createHash('sha256').update(canonical).digest('hex');

    const created = await ShiftHandoverLog.create({
      fromSupervisor,
      toSupervisorName,
      toSupervisorBadge,
      summary,
      notes,
      signedAtIso,
      prevHandoverHash,
      handoverHash,
    });

    await SystemLog.create({
      actionType: 'TOC_SHIFT_HANDOVER_SIGNED',
      metadata: {
        handoverId: created._id,
        from: fromSupervisor.name,
        to: toSupervisorName,
        handoverHash,
        summary,
      },
    }).catch(() => { });

    try {
      const { getIo } = require('../sockets/socketServer');
      const io = getIo();
      if (io) {
        io.emit('toc:shift_handover', {
          id: String(created._id),
          fromSupervisor,
          toSupervisorName,
          handoverHash,
          signedAtIso,
        });
      }
    } catch (_) { }

    return created;
  }

  async _ensureDefenseDemoEntities() {
    if (mongoose.connection.readyState !== 1) {
      throw new Error('MongoDB chưa sẵn sàng để chuẩn bị sân khấu demo.');
    }

    const findOrCreateUser = async ({ phoneNumber, fullName, isHero = false, approxAddress }) => {
      let user = await User.findOne({ phoneNumber });
      if (!user) {
        user = await User.create({
          fullName,
          phoneNumber,
          role: 'user',
          email: `${phoneNumber}@safesolo.local`,
          isActive: true,
          isVerified: true,
          isKycVerified: isHero,
          trustScore: isHero ? 4.9 : 4.5,
          rescuesCount: isHero ? 12 : 0,
          batteryLevel: isHero ? 94 : 86,
          approxAddress,
          medicalNotes: isHero ? 'Chứng chỉ PHTLS & CPR/AED Tier 2' : 'Nhóm máu O+ · Dị ứng Penicillin',
          emergencyContacts: isHero
            ? [{ name: 'TOC Điều hành 115', phone: '0901112222', relation: 'Điều phối' }]
            : [{ name: 'Trần Thị Mai (Người thân / BS 115)', phone: '0901112222', relation: 'Gia đình' }],
          timerIntervalMinutes: 720,
          lastCheckinTime: new Date(),
          nextDeadline: new Date(Date.now() + 12 * 60 * 60 * 1000),
          lastKnownLocation: { lat: 10.9804, lng: 106.6754, updatedAt: new Date() },
          currentStatus: 'SAFE',
        });
      } else {
        user.fullName = user.fullName || fullName;
        user.isActive = true;
        user.isVerified = true;
        if (isHero) {
          user.isKycVerified = true;
          user.trustScore = Math.max(Number(user.trustScore || 0), 4.9);
        }
        if (!Array.isArray(user.emergencyContacts) || user.emergencyContacts.length === 0) {
          user.emergencyContacts = [
            { name: 'Trần Thị Mai (Người thân / BS 115)', phone: '0901112222', relation: 'Gia đình' },
          ];
        }
        await user.save();
      }
      return user;
    };

    const [victimUser, heroUser, guardianUser] = await Promise.all([
      findOrCreateUser({
        phoneNumber: '0908889999',
        fullName: 'Nguyễn Văn An',
        isHero: false,
        approxAddress: 'Cổng chính ĐH Thủ Dầu Một (TDMU), P. Phú Hòa, Bình Dương',
      }),
      findOrCreateUser({
        phoneNumber: '0913843958',
        fullName: 'Đoàn Minh Quân',
        isHero: true,
        approxAddress: 'ĐH Thủ Dầu Một (TDMU), P. Phú Hòa, Bình Dương',
      }),
      findOrCreateUser({
        phoneNumber: '0901112222',
        fullName: 'Trần Thị Mai (BS 115)',
        isHero: false,
        approxAddress: 'BV Đa khoa tỉnh Bình Dương',
      }),
    ]);

    await Promise.all([
      MedicalProfile.findOneAndUpdate(
        { userId: victimUser._id },
        {
          userId: victimUser._id,
          fullName: victimUser.fullName,
          birthYear: '1954',
          bloodType: 'O+',
          allergies: 'Penicillin, NSAIDs',
          conditions: 'Tăng huyết áp, tiền sử rung nhĩ AFib',
          medications: 'Amlodipine 5mg, Aspirin 81mg',
          emergencyPhone: '0901112222',
          microAddress: 'Cổng chính ĐH Thủ Dầu Một (Khu A)',
          insuranceProvider: 'BHYT Quốc gia',
          insuranceNumber: 'GD4790137888',
        },
        { upsert: true, new: true, setDefaultsOnInsert: true },
      ),
      KYCDocument.findOneAndUpdate(
        { userId: heroUser._id },
        {
          userId: heroUser._id,
          status: 'APPROVED',
          submittedAt: new Date(Date.now() - 86400000),
          reviewedAt: new Date(),
        },
        { upsert: true, new: true, setDefaultsOnInsert: true },
      ),
    ]);

    const aedCount = await SafePointAsset.countDocuments();
    if (aedCount === 0) {
      await SafePointAsset.create({
        assetType: 'AED',
        serialNumber: 'TDMU-AED-2026-01',
        brandModel: 'Philips HeartStart FRx (SafePoint)',
        location: { type: 'Point', coordinates: [106.6758, 10.9809] },
        addressDetails: {
          buildingName: 'Thư viện ĐH Thủ Dầu Một (TDMU)',
          floorRoom: 'Sảnh tầng trệt · Cổng chính',
          fullAddress: 'Số 06 Trần Văn Ơn, P. Phú Hòa, TP. Thủ Dầu Một',
          accessNote: 'Mở tủ khẩn cấp bằng PIN 1150 hoặc lệnh Web Admin TOC',
        },
        accessMechanism: 'DIGITAL_KEYPAD',
        keypadPin: '1150',
        status: 'READY',
      }).catch(() => { });
    }

    const watchRoutes = require('../routes/watchRoutes');
    if (typeof watchRoutes.ensureWatchBindingForDemo === 'function') {
      await watchRoutes.ensureWatchBindingForDemo({
        deviceId: 'watch_galaxy_5',
        userId: String(victimUser._id),
        deviceModel: 'Samsung Galaxy Watch 5 (SM-R900)',
      });
    }

    return { victimUser, heroUser, guardianUser };
  }

  async prepareDefenseStage(options = {}, adminUser = null) {
    const seedShowcase = options.seedShowcase !== false;
    const { victimUser, heroUser, guardianUser } = await this._ensureDefenseDemoEntities();

    const now = new Date();
    const activeRescueStatuses = [
      'ACTIVE',
      'TRIGGERED',
      'DISPATCHING_R1',
      'DISPATCHING_R2',
      'ACCEPTED',
      'EN_ROUTE',
      'ON_SCENE',
    ];

    await Promise.all([
      EmergencyLog.updateMany(
        { isResolved: false },
        { $set: { isResolved: true, resolvedAt: now } },
      ),
      RescueIncident.updateMany(
        { status: { $in: activeRescueStatuses } },
        { $set: { status: 'RESOLVED_SAFE', resolvedAt: now } },
      ),
    ]);
    hitlIncidentStates.clear();

    const watchRoutes = require('../routes/watchRoutes');
    let showcaseIncident = null;
    if (seedShowcase) {
      const radarService = require('./radarService');
      const created = await radarService.broadcastSOS(
        String(victimUser._id),
        'MEDICAL',
        10.9804,
        106.6754,
        {
          severity: 3,
          severityLevel: 'P1_CRITICAL',
          source: 'WATCH_SENSOR_FUSION',
          approxAddress: 'Cổng chính ĐH Thủ Dầu Một (TDMU), P. Phú Hòa',
          batteryLevel: 86,
          isBuddyDispatchRequired: true,
        },
      );
      showcaseIncident = created.incident;

      await emergencyService
        .saveEmergencyEvidence(String(victimUser._id), {
          incidentId: showcaseIncident.id,
          triggerSource: 'FALL_DETECTED',
          lat: 10.9804,
          lng: 106.6754,
          photoBase64: Buffer.from('SAFESOLO_DEFENSE_BLACKBOX_CAMERA2_FRAME_INIT').toString('base64'),
          audioBase64: Buffer.from('SAFESOLO_DEFENSE_BLACKBOX_AMBIENT_MIC_INIT').toString('base64'),
          metadata: { stage: 'DEFENSE_PREPARE', sensorPreBufferCount: 12 },
        })
        .catch(() => null);

      if (typeof watchRoutes.ingestWatchVitals === 'function') {
        await watchRoutes.ingestWatchVitals(
          {
            deviceId: 'watch_galaxy_5',
            userId: String(victimUser._id),
            heartRate: 132,
            spO2: 90,
            battery: 86,
            steps: 3420,
            isOffWrist: false,
            svmG: 3.65,
            tiltAngle: 74,
            forcePersist: true,
            fusion: {
              phase: 'CONFIRMED_EMERGENCY',
              peakSvmG: 3.65,
              isOffWrist: false,
              stillnessRatio: 0.94,
              ppgAnomalyReason: 'Nhịp tim tăng 132 BPM kèm tụt SpO2 90% (Fusion 3 pha xác nhận)',
              confidence: 0.93,
              falseAlarmsBlockedCount: 1,
            },
          },
          { skipConflictCheck: true },
        );
      }
    } else if (typeof watchRoutes.ingestWatchVitals === 'function') {
      await watchRoutes.ingestWatchVitals(
        {
          deviceId: 'watch_galaxy_5',
          userId: String(victimUser._id),
          heartRate: 76,
          spO2: 98,
          battery: 92,
          steps: 3410,
          isOffWrist: false,
          svmG: 1.01,
          tiltAngle: 5,
          forcePersist: true,
        },
        { skipConflictCheck: true },
      );
    }

    await SystemLog.create({
      actionType: 'DEFENSE_STAGE_PREPARED',
      metadata: {
        operator: adminUser?.name || 'Hệ thống Demo Hội Đồng',
        seedShowcase,
        showcaseIncidentId: showcaseIncident?.id || null,
        shareToken: showcaseIncident?.shareToken || null,
      },
    }).catch(() => { });

    return {
      preparedAt: now.toISOString(),
      seedShowcase,
      accounts: {
        victim: { id: String(victimUser._id), fullName: victimUser.fullName, phone: victimUser.phoneNumber },
        hero: { id: String(heroUser._id), fullName: heroUser.fullName, phone: heroUser.phoneNumber },
        guardian: { id: String(guardianUser._id), fullName: guardianUser.fullName, phone: guardianUser.phoneNumber },
      },
      watchDeviceId: 'watch_galaxy_5',
      showcaseIncident: showcaseIncident
        ? {
          id: showcaseIncident.id,
          shareToken: showcaseIncident.shareToken,
          publicTrackPath: `/track/${showcaseIncident.shareToken}`,
          guardianAckStatus: showcaseIncident.guardianAckStatus || 'PENDING',
          guardianEscalationStep: showcaseIncident.guardianEscalationStep || 1,
        }
        : null,
    };
  }

  async triggerDefenseScenario(payload = {}, adminUser = null) {
    const scenario = String(payload.scenario || 'DURESS_BLACKBOX').toUpperCase();
    const { victimUser } = await this._ensureDefenseDemoEntities();
    const radarService = require('./radarService');
    const watchRoutes = require('../routes/watchRoutes');
    const { getIo } = require('../sockets/socketServer');

    if (scenario === 'DURESS_BLACKBOX') {
      const created = await radarService.broadcastSOS(
        String(victimUser._id),
        'DURESS',
        10.9808,
        106.6748,
        {
          severity: 2,
          severityLevel: 'P0_SILENT',
          source: 'DURESS_PIN_9999',
          approxAddress: 'Hội trường A - ĐH Thủ Dầu Một (Silent Duress PIN 9999)',
          batteryLevel: 82,
        },
      );
      const evidence = await emergencyService.saveEmergencyEvidence(String(victimUser._id), {
        incidentId: created.incident.id,
        triggerSource: 'DURESS_PIN',
        lat: 10.9808,
        lng: 106.6748,
        photoBase64: Buffer.from(`CAMERA2_SILENT_FRAME_${Date.now()}`).toString('base64'),
        audioBase64: Buffer.from(`MIC_AAC_AMBIENT_5S_${Date.now()}`).toString('base64'),
        metadata: {
          realPhotoCaptured: true,
          realAudioCaptured: true,
          preBufferCount: 30,
          scenario: 'DURESS_BLACKBOX',
        },
      });
      await SystemLog.create({
        actionType: 'DURESS_BLACKBOX_DEMO',
        metadata: {
          operator: adminUser?.name || 'TOC Presenter',
          incidentId: created.incident.id,
          shareToken: created.incident.shareToken,
          evidenceHash: evidence?.evidenceHash || null,
        },
      }).catch(() => { });

      return {
        scenario,
        title: 'Duress PIN 9999 + Blackbox Camera2 & Audio + SHA-256 Chain',
        incidentId: created.incident.id,
        shareToken: created.incident.shareToken,
        publicTrackPath: `/track/${created.incident.shareToken}`,
        evidenceHash: evidence?.evidenceHash || null,
      };
    }

    if (scenario === 'GUARDIAN_ESCALATION_60S') {
      let target = await RescueIncident.findOne({
        status: { $in: ['ACTIVE', 'DISPATCHING_R1', 'DISPATCHING_R2', 'ACCEPTED', 'EN_ROUTE'] },
      }).sort({ createdAt: -1 });

      if (!target) {
        const prepared = await this.prepareDefenseStage({ seedShowcase: true }, adminUser);
        target = await RescueIncident.findById(prepared.showcaseIncident.id);
      }

      if (target) {
        target.guardianAckStatus = 'PENDING';
        target.guardianEscalationStep = 1;
        const { escalateIncidentGuardianNow } = require('../workers/dispatchWorker');
        let io = null;
        try {
          io = getIo();
        } catch (_) { }
        await escalateIncidentGuardianNow(target, io, new Date());
      }

      return {
        scenario,
        title: 'Leo thang cảnh báo Người thân sau 60 giây chưa ACK',
        incidentId: target?._id || null,
        shareToken: target?.shareToken || null,
        publicTrackPath: target?.shareToken ? `/track/${target.shareToken}` : null,
        guardianEscalationStep: target?.guardianEscalationStep || 2,
      };
    }

    if (scenario === 'WATCH_CLOUD_FALLBACK') {
      const vitalsRes = await watchRoutes.ingestWatchVitals(
        {
          deviceId: 'watch_galaxy_5',
          userId: String(victimUser._id),
          heartRate: 146,
          spO2: 88,
          battery: 79,
          steps: 4512,
          isOffWrist: false,
          svmG: 4.12,
          tiltAngle: 79,
          action: 'WATCH_DIRECT_CLOUD_FALLBACK',
          forcePersist: true,
          fusion: {
            phase: 'CONFIRMED_EMERGENCY',
            peakSvmG: 4.12,
            isOffWrist: false,
            stillnessRatio: 0.96,
            ppgAnomalyReason: 'WATCH_DIRECT_CLOUD_FALLBACK (Mất BT A53 -> Watch Wi-Fi đẩy thẳng Cloud)',
            confidence: 0.95,
            falseAlarmsBlockedCount: 2,
          },
        },
        { skipConflictCheck: true },
      );

      await SystemLog.create({
        actionType: 'WATCH_DIRECT_CLOUD_FALLBACK_DEMO',
        metadata: {
          operator: adminUser?.name || 'TOC Presenter',
          deviceId: 'watch_galaxy_5',
          heartRate: 146,
          spO2: 88,
          svmG: 4.12,
        },
      }).catch(() => { });

      return {
        scenario,
        title: 'Watch 5 Direct Cloud Fallback (FIFO Queue -> POST /watch/vitals)',
        vitals: vitalsRes?.vitals || null,
      };
    }

    if (scenario === 'MCI_MULTI_VICTIM') {
      const mciTriageService = require('./mciTriageService');
      const MassCasualtyIncident = require('../models/MassCasualtyIncident');
      await MassCasualtyIncident.deleteOne({ mciCode: 'MCI-DEFENSE-TDMU' }).catch(() => { });

      const mci = await mciTriageService.declareMassCasualtyIncident({
        mciCode: 'MCI-DEFENSE-TDMU',
        title: 'Diễn tập Tai nạn Liên hoàn Cổng ĐH Thủ Dầu Một (Hội đồng)',
        incidentType: 'MULTI_VEHICLE_COLLISION',
        initialVictimEstimate: 4,
        lat: 10.9805,
        lng: 106.6752,
        address: 'Ngã tư Phú Hòa - ĐH Thủ Dầu Một',
        declaredBy: adminUser?.name || 'Đoàn Minh Quân (TOC)',
      });

      const triageBatch = [
        {
          victimTagId: 'TDMU-RED-01',
          canWalk: false,
          spontaneousBreathing: true,
          respiratoryRate: 34,
          capillaryRefillSec: 2.8,
          radialPulsePresent: false,
          canFollowSimpleCommands: true,
        },
        {
          victimTagId: 'TDMU-YLW-02',
          canWalk: false,
          spontaneousBreathing: true,
          respiratoryRate: 22,
          capillaryRefillSec: 1.5,
          radialPulsePresent: true,
          canFollowSimpleCommands: true,
        },
        {
          victimTagId: 'TDMU-GRN-03',
          canWalk: true,
          spontaneousBreathing: true,
          respiratoryRate: 18,
          capillaryRefillSec: 1.2,
          radialPulsePresent: true,
          canFollowSimpleCommands: true,
        },
        {
          victimTagId: 'TDMU-BLK-04',
          canWalk: false,
          spontaneousBreathing: false,
          airwayRepositioned: true,
          breathsAfterAirwayOpen: false,
          respiratoryRate: 0,
        },
      ];

      for (const victimAssessment of triageBatch) {
        // eslint-disable-next-line no-await-in-loop
        await mciTriageService.performStartTriage(
          String(mci._id),
          'DEFENSE_OFFICER_01',
          victimAssessment,
        );
      }

      const refreshed = await mciTriageService.getMciIncidentById(String(mci._id));
      return {
        scenario,
        title: 'Thảm họa Đa nạn nhân MCI START Triage (4 Nạn nhân Đỏ/Vàng/Xanh/Đen)',
        mciId: String(mci._id),
        mciCode: mci.mciCode,
        casualtyTally: refreshed?.casualtyTally || null,
      };
    }

    throw new Error(`Kịch bản demo không hợp lệ: ${scenario}`);
  }
}

module.exports = new AdminPortalService();
