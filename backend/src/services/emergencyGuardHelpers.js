/**
 * Nhóm 64 (P2-A2): Pure geospatial & safety escalation helpers tách gọn khỏi emergencyService/radarService
 * để dễ kiểm thử đơn vị và tái sử dụng không gây phụ thuộc vòng.
 */
function haversineDistanceKm(lat1, lng1, lat2, lng2) {
  const aLat = Number(lat1);
  const aLng = Number(lng1);
  const bLat = Number(lat2);
  const bLng = Number(lng2);
  if (![aLat, aLng, bLat, bLng].every(Number.isFinite)) return Infinity;
  const R = 6371;
  const toRad = (deg) => (deg * Math.PI) / 180;
  const dLat = toRad(bLat - aLat);
  const dLng = toRad(bLng - aLng);
  const a =
    Math.sin(dLat / 2) ** 2 +
    Math.cos(toRad(aLat)) * Math.cos(toRad(bLat)) * Math.sin(dLng / 2) ** 2;
  return R * (2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a)));
}

function isGpsLocationFreshAndAccurate(location, { maxAgeMs = 15 * 60 * 1000, maxAccuracyMeters = 350, nowMs = Date.now(), allowUndated = false } = {}) {
  if (!location || typeof location !== 'object') return false;
  const lat = Number(location.lat);
  const lng = Number(location.lng);
  if (!Number.isFinite(lat) || !Number.isFinite(lng)) return false;
  if (lat === 0 && lng === 0) return false;
  if (Math.abs(lat) > 90 || Math.abs(lng) > 180) return false;

  if (location.updatedAt) {
    const updatedMs = new Date(location.updatedAt).getTime();
    if (!Number.isFinite(updatedMs) || nowMs - updatedMs > maxAgeMs) {
      return false;
    }
  } else if (!allowUndated) {
    return false;
  }

  const acc = Number(location.accuracyMeters ?? location.accuracy);
  if (Number.isFinite(acc) && acc > maxAccuracyMeters) {
    return false;
  }

  return true;
}

function buildGeoRadiusFilter(lat, lng, radiusKm = 3) {
  const cleanLat = Number(lat);
  const cleanLng = Number(lng);
  const cleanRadius = Math.max(0.1, Number(radiusKm) || 3);
  return {
    lastDutyLocation: {
      $geoWithin: {
        $centerSphere: [[cleanLng, cleanLat], cleanRadius / 6378.1],
      },
    },
  };
}

module.exports = {
  haversineDistanceKm,
  isGpsLocationFreshAndAccurate,
  buildGeoRadiusFilter,
};
