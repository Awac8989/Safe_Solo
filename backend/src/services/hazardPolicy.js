const EARTH_RADIUS_METERS = 6371000;

const MAX_GPS_ACCURACY_METERS = 100;
const MAX_GPS_AGE_MS = 2 * 60 * 1000; // 2 phút
const MAX_GPS_FUTURE_SKEW_MS = 30 * 1000; // 30 giây
const DEDUP_RADIUS_METERS = 100;
const DEDUP_WINDOW_MS = 30 * 60 * 1000; // 30 phút
const DEFAULT_LIST_RADIUS_METERS = 2000;
const MIN_LIST_RADIUS_METERS = 100;
const MAX_LIST_RADIUS_METERS = 5000;
const ONLINE_LOCATION_MAX_AGE_MS = 15 * 60 * 1000; // 15 phút
const JOURNEY_CORRIDOR_CROSS_TRACK_METERS = 300;
const JOURNEY_CORRIDOR_MAX_LOOKAHEAD_METERS = 3000;
const MAX_REPORTS_PER_WINDOW = 3;
const RATE_LIMIT_WINDOW_MS = 10 * 60 * 1000; // 10 phút

const VALID_USER_ALERT_RADII = [300, 500, 1000, 2000];
const ACTIVE_HAZARD_STATUSES = ['ACTIVE', 'VERIFIED_HIGH_RISK_BLACKSPOT'];

const HAZARD_CATEGORY_POLICIES = {
  FLOOD: {
    maxPinOffsetMeters: 1000,
    defaultTtlHours: 4,
    maxTtlHours: 12,
    extendStepMinutes: 60,
    alertRadiusMeters: 1500,
  },
  FLOODING: {
    maxPinOffsetMeters: 1000,
    defaultTtlHours: 4,
    maxTtlHours: 12,
    extendStepMinutes: 60,
    alertRadiusMeters: 1500,
  },
  ACCIDENT: {
    maxPinOffsetMeters: 1000,
    defaultTtlHours: 4,
    maxTtlHours: 12,
    extendStepMinutes: 45,
    alertRadiusMeters: 1500,
  },
  ROAD_HAZARD: {
    maxPinOffsetMeters: 1000,
    defaultTtlHours: 4,
    maxTtlHours: 12,
    extendStepMinutes: 60,
    alertRadiusMeters: 500,
  },
  STORM_SURGE: {
    maxPinOffsetMeters: 1000,
    defaultTtlHours: 12,
    maxTtlHours: 36,
    extendStepMinutes: 120,
    alertRadiusMeters: 1500,
  },
  DARK_ROAD: {
    maxPinOffsetMeters: 500,
    defaultTtlHours: 6,
    maxTtlHours: 18,
    extendStepMinutes: 60,
    alertRadiusMeters: 500,
  },
  SUSPICIOUS_PERSON: {
    maxPinOffsetMeters: 500,
    defaultTtlHours: 6,
    maxTtlHours: 18,
    extendStepMinutes: 60,
    alertRadiusMeters: 500,
  },
  CRIME_HOTSPOT: {
    maxPinOffsetMeters: 500,
    defaultTtlHours: 6,
    maxTtlHours: 18,
    extendStepMinutes: 60,
    alertRadiusMeters: 500,
  },
  OTHER: {
    maxPinOffsetMeters: 500,
    defaultTtlHours: 6,
    maxTtlHours: 18,
    extendStepMinutes: 60,
    alertRadiusMeters: 500,
  },
  CRITICAL_DANGER: {
    maxPinOffsetMeters: 500,
    defaultTtlHours: 6,
    maxTtlHours: 18,
    extendStepMinutes: 60,
    alertRadiusMeters: 1500,
  },
  LANDSLIDE: {
    maxPinOffsetMeters: 500,
    defaultTtlHours: 24,
    maxTtlHours: 72,
    extendStepMinutes: 180,
    alertRadiusMeters: 1500,
  },
  ELEVATOR_COLLAPSE: {
    maxPinOffsetMeters: 500,
    defaultTtlHours: 24,
    maxTtlHours: 72,
    extendStepMinutes: 180,
    alertRadiusMeters: 1500,
  },
  WATER_SUBMERSION_RISK: {
    maxPinOffsetMeters: 500,
    defaultTtlHours: 24,
    maxTtlHours: 72,
    extendStepMinutes: 180,
    alertRadiusMeters: 1500,
  },
  MARITIME_DRIFT: {
    maxPinOffsetMeters: 500,
    defaultTtlHours: 24,
    maxTtlHours: 72,
    extendStepMinutes: 180,
    alertRadiusMeters: 1500,
  },
  MOUNTAIN_FREEZE: {
    maxPinOffsetMeters: 500,
    defaultTtlHours: 24,
    maxTtlHours: 72,
    extendStepMinutes: 180,
    alertRadiusMeters: 1500,
  },
};

function getCategoryPolicy(category) {
  const key = String(category || 'OTHER').trim().toUpperCase();
  return HAZARD_CATEGORY_POLICIES[key] || HAZARD_CATEGORY_POLICIES.OTHER;
}

function isValidCoord(lat, lng) {
  const nLat = Number(lat);
  const nLng = Number(lng);
  if (!Number.isFinite(nLat) || !Number.isFinite(nLng)) return false;
  if (nLat < -90 || nLat > 90 || nLng < -180 || nLng > 180) return false;
  if (nLat === 0 && nLng === 0) return false;
  return true;
}

function haversineMeters(lat1, lng1, lat2, lng2) {
  const toRad = (deg) => (deg * Math.PI) / 180;
  const dLat = toRad(Number(lat2) - Number(lat1));
  const dLng = toRad(Number(lng2) - Number(lng1));
  const rLat1 = toRad(Number(lat1));
  const rLat2 = toRad(Number(lat2));
  const a =
    Math.sin(dLat / 2) * Math.sin(dLat / 2) +
    Math.cos(rLat1) * Math.cos(rLat2) * Math.sin(dLng / 2) * Math.sin(dLng / 2);
  const c = 2 * Math.atan2(Math.sqrt(a), Math.sqrt(Math.max(0, 1 - a)));
  return EARTH_RADIUS_METERS * c;
}

function normalizeUserAlertRadius(rawMeters) {
  const n = Number(rawMeters);
  if (!Number.isFinite(n)) return 500;
  let best = VALID_USER_ALERT_RADII[0];
  let bestDiff = Math.abs(n - best);
  for (const r of VALID_USER_ALERT_RADII) {
    const d = Math.abs(n - r);
    if (d < bestDiff) {
      best = r;
      bestDiff = d;
    }
  }
  return best;
}

function validateCreationGeofence({
  pinLat,
  pinLng,
  category,
  reporterLocation,
  isAdminBroadcast = false,
  now = new Date(),
}) {
  const policy = getCategoryPolicy(category);
  if (!isValidCoord(pinLat, pinLng)) {
    return {
      ok: false,
      statusCode: 400,
      code: 'INVALID_COORDINATES',
      message: 'Tọa độ điểm hiểm họa không hợp lệ.',
      policy,
    };
  }

  if (isAdminBroadcast) {
    return { ok: true, policy, pinOffsetMeters: 0 };
  }

  if (!reporterLocation || typeof reporterLocation !== 'object') {
    return {
      ok: false,
      statusCode: 422,
      code: 'REPORTER_LOCATION_REQUIRED',
      message: 'Thiếu vị trí GPS thật của thiết bị (reporterLocation) để xác thực báo cáo.',
      policy,
    };
  }

  const rLat = Number(reporterLocation.lat);
  const rLng = Number(reporterLocation.lng);
  const accuracyMeters = Number(reporterLocation.accuracyMeters);
  const capturedDate = reporterLocation.capturedAt ? new Date(reporterLocation.capturedAt) : null;

  if (!isValidCoord(rLat, rLng) || !Number.isFinite(accuracyMeters) || !capturedDate || Number.isNaN(capturedDate.getTime())) {
    return {
      ok: false,
      statusCode: 422,
      code: 'REPORTER_LOCATION_REQUIRED',
      message: 'Dữ liệu GPS người báo (lat, lng, accuracyMeters, capturedAt) không hợp lệ.',
      policy,
    };
  }

  if (accuracyMeters < 0 || accuracyMeters > MAX_GPS_ACCURACY_METERS) {
    return {
      ok: false,
      statusCode: 422,
      code: 'GPS_ACCURACY_TOO_LOW',
      message: `Sai số GPS hiện tại (${Math.round(accuracyMeters)}m) vượt ngưỡng cho phép (${MAX_GPS_ACCURACY_METERS}m). Hãy di chuyển ra nơi thoáng để định vị chính xác hơn.`,
      policy,
    };
  }

  const nowMs = now instanceof Date ? now.getTime() : Date.now();
  const capturedMs = capturedDate.getTime();
  if (nowMs - capturedMs > MAX_GPS_AGE_MS || capturedMs - nowMs > MAX_GPS_FUTURE_SKEW_MS) {
    return {
      ok: false,
      statusCode: 422,
      code: 'GPS_LOCATION_STALE',
      message: 'Tọa độ GPS đã cũ quá 2 phút hoặc sai lệch thời gian. Vui lòng lấy lại vị trí hiện tại.',
      policy,
    };
  }

  const pinOffsetMeters = Math.round(haversineMeters(rLat, rLng, Number(pinLat), Number(pinLng)));
  if (pinOffsetMeters > policy.maxPinOffsetMeters) {
    return {
      ok: false,
      statusCode: 422,
      code: 'PIN_OUT_OF_GEOFENCE',
      message: `Điểm ghim hiểm họa cách vị trí của bạn ${pinOffsetMeters}m, vượt giới hạn cho phép (${policy.maxPinOffsetMeters}m).`,
      policy,
      pinOffsetMeters,
    };
  }

  return { ok: true, policy, pinOffsetMeters };
}

function computeDefaultExpiresAt(category, now = new Date()) {
  const policy = getCategoryPolicy(category);
  const baseMs = now instanceof Date ? now.getTime() : new Date(now).getTime();
  return new Date(baseMs + policy.defaultTtlHours * 3600 * 1000);
}

function computeExtendedExpiresAt(
  currentExpiresAt,
  createdAt,
  category,
  { fractionOfDefault = null, stepMinutes = null, now = new Date() } = {},
) {
  const policy = getCategoryPolicy(category);
  const nowMs = now instanceof Date ? now.getTime() : Date.now();
  const createdMs = createdAt ? new Date(createdAt).getTime() : nowMs;
  const maxAllowedMs = createdMs + policy.maxTtlHours * 3600 * 1000;
  const currentExpMs = currentExpiresAt ? new Date(currentExpiresAt).getTime() : nowMs;
  const baseMs = Math.max(nowMs, Number.isFinite(currentExpMs) ? currentExpMs : nowMs);

  let addMs;
  if (typeof stepMinutes === 'number' && Number.isFinite(stepMinutes) && stepMinutes > 0) {
    addMs = stepMinutes * 60 * 1000;
  } else if (typeof fractionOfDefault === 'number' && Number.isFinite(fractionOfDefault) && fractionOfDefault > 0) {
    addMs = Math.round(policy.defaultTtlHours * 3600 * 1000 * fractionOfDefault);
  } else {
    addMs = policy.extendStepMinutes * 60 * 1000;
  }

  return new Date(Math.min(maxAllowedMs, baseMs + addMs));
}

function resolveTriggerRadiusMeters(hazard = {}) {
  const policy = getCategoryPolicy(hazard.category);
  const sev = String(hazard.severity || '').toUpperCase();
  const isHighSeverity =
    sev.includes('P1') ||
    sev.includes('CRITICAL') ||
    sev.includes('HIGH') ||
    policy.alertRadiusMeters >= 1500;
  const computed = isHighSeverity ? 1500 : 500;
  if (hazard.isAdminBroadcast && Number.isFinite(Number(hazard.alertRadiusMeters)) && Number(hazard.alertRadiusMeters) > 0) {
    return Math.min(50000, Math.max(300, Math.round(Number(hazard.alertRadiusMeters))));
  }
  return computed;
}

/**
 * Chiếu điểm hiểm họa lên hành lang phía trước của LiveJourney (từ vị trí hiện tại → điểm đến).
 * Chỉ trả `inCorridor: true` nếu điểm nằm PHÍA TRƯỚC (alongTrackMeters >= 0),
 * trong tầm nhìn phía trước (<= min(segmentLength + 200m, maxLookaheadMeters)),
 * và độ lệch ngang tuyến đường <= maxCrossTrackMeters (mặc định 300m).
 */
function isPointInForwardJourneyCorridor({
  currentLat,
  currentLng,
  destLat,
  destLng,
  hazardLat,
  hazardLng,
  maxCrossTrackMeters = JOURNEY_CORRIDOR_CROSS_TRACK_METERS,
  maxLookaheadMeters = JOURNEY_CORRIDOR_MAX_LOOKAHEAD_METERS,
}) {
  if (
    !isValidCoord(currentLat, currentLng) ||
    !isValidCoord(destLat, destLng) ||
    !isValidCoord(hazardLat, hazardLng)
  ) {
    return { inCorridor: false, alongTrackMeters: 0, crossTrackMeters: Infinity, distanceMeters: Infinity };
  }

  const lat0Rad = (Number(currentLat) * Math.PI) / 180;
  const metersPerDegLat = 111320;
  const metersPerDegLng = 111320 * Math.cos(lat0Rad);

  const dx = (Number(destLng) - Number(currentLng)) * metersPerDegLng;
  const dy = (Number(destLat) - Number(currentLat)) * metersPerDegLat;
  const segLen = Math.hypot(dx, dy);

  const hx = (Number(hazardLng) - Number(currentLng)) * metersPerDegLng;
  const hy = (Number(hazardLat) - Number(currentLat)) * metersPerDegLat;
  const distanceMeters = Math.round(Math.hypot(hx, hy));

  if (segLen < 20) {
    return { inCorridor: false, alongTrackMeters: 0, crossTrackMeters: distanceMeters, distanceMeters };
  }

  const along = (hx * dx + hy * dy) / segLen;
  const cross = Math.abs(hx * dy - hy * dx) / segLen;
  const maxAhead = Math.min(segLen + 200, maxLookaheadMeters);
  const inCorridor = along >= 0 && along <= maxAhead && cross <= maxCrossTrackMeters;

  return {
    inCorridor,
    alongTrackMeters: Math.round(along),
    crossTrackMeters: Math.round(cross),
    distanceMeters,
  };
}

module.exports = {
  EARTH_RADIUS_METERS,
  MAX_GPS_ACCURACY_METERS,
  MAX_GPS_AGE_MS,
  MAX_GPS_FUTURE_SKEW_MS,
  DEDUP_RADIUS_METERS,
  DEDUP_WINDOW_MS,
  DEFAULT_LIST_RADIUS_METERS,
  MIN_LIST_RADIUS_METERS,
  MAX_LIST_RADIUS_METERS,
  ONLINE_LOCATION_MAX_AGE_MS,
  JOURNEY_CORRIDOR_CROSS_TRACK_METERS,
  JOURNEY_CORRIDOR_MAX_LOOKAHEAD_METERS,
  MAX_REPORTS_PER_WINDOW,
  RATE_LIMIT_WINDOW_MS,
  VALID_USER_ALERT_RADII,
  ACTIVE_HAZARD_STATUSES,
  HAZARD_CATEGORY_POLICIES,
  getCategoryPolicy,
  isValidCoord,
  haversineMeters,
  normalizeUserAlertRadius,
  validateCreationGeofence,
  computeDefaultExpiresAt,
  computeExtendedExpiresAt,
  resolveTriggerRadiusMeters,
  isPointInForwardJourneyCorridor,
};
