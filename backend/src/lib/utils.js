const { mergeUserSensitivePayload } = require('./userSensitiveCodec');

function splitFullName(value) {
  const text = String(value || '').trim();
  if (!text) {
    return { firstName: '', lastName: '' };
  }

  const parts = text.split(/\s+/);
  if (parts.length === 1) {
    return { firstName: parts[0], lastName: '' };
  }

  return {
    firstName: parts.slice(0, -1).join(' '),
    lastName: parts[parts.length - 1],
  };
}

function fullName(user) {
  if (user?.fullName) {
    return String(user.fullName).trim();
  }
  return [user?.firstName, user?.lastName].filter(Boolean).join(' ').trim();
}

function normalizeEmail(email) {
  return String(email || '').trim().toLowerCase();
}

function computeIsProfileSetup(rawUser, mergedUser = null) {
  const raw = rawUser && typeof rawUser.toObject === 'function' ? rawUser.toObject() : (rawUser || {});
  const merged = mergedUser || mergeUserSensitivePayload(raw);
  if (merged.isProfileSetup === true || raw.isProfileSetup === true || merged.profileCompletedAt || raw.profileCompletedAt) {
    return true;
  }
  const phone = String(merged.phoneNumber || merged.phone || raw.phoneNumber || raw.phone || '').trim();
  const hasRealPhone = phone.replace(/\D/g, '').length >= 8;
  const hasContacts = Array.isArray(merged.emergencyContacts) && merged.emergencyContacts.length > 0;
  const hasPassword = Boolean(raw.password && String(raw.password).trim().length > 0);
  // Tài khoản đã đăng ký mật khẩu hoặc đã có SĐT thật / liên hệ khẩn cấp thì coi như đã thiết lập hồ sơ
  return Boolean(hasPassword || hasRealPhone || hasContacts);
}

function sanitizeUser(user) {
  const raw = user;
  const merged = mergeUserSensitivePayload(user);
  user = merged;
  const isProfileSetup = computeIsProfileSetup(raw, merged);
  const name = fullName(user);
  const parsedName = splitFullName(name);
  const lastKnownLocation = user.lastKnownLocation || null;
  const nextCheckinDeadline = user.nextCheckinDeadline || user.nextDeadline || null;
  const lastCheckInAt = user.lastCheckInAt || user.lastCheckinTime || null;
  const graceHours = user.graceHours || Math.max(1, Math.round(Number(user.timerIntervalMinutes || 1440) / 60));

  return {
    id: user.id || user._id,
    safeId: user.safeId || null,
    email: user.email,
    phone: user.phone || user.phoneNumber || null,
    phoneNumber: user.phoneNumber || user.phone || null,
    telegramChatId: user.telegramChatId || null,
    telegramUsername: user.telegramUsername || null,
    telegramLinkedAt: user.telegramLinkedAt || null,
    telegramNotificationPrefs: user.telegramNotificationPrefs || null,
    emergencyContacts: Array.isArray(user.emergencyContacts) ? user.emergencyContacts : [],
    firstName: user.firstName || parsedName.firstName,
    lastName: user.lastName || parsedName.lastName,
    fullName: name,
    dateOfBirth: user.dateOfBirth || null,
    gender: user.gender || null,
    avatar: user.avatar || null,
    isActive: user.isActive !== false,
    isVerified: user.isVerified !== false,
    isProfileSetup,
    profileCompletedAt: user.profileCompletedAt || null,
    isKycVerified: Boolean(user.isKycVerified),
    trustScore: Number(user.trustScore || 0),
    rescuesCount: Number(user.rescuesCount || 0),
    nextCheckinDeadline,
    lastCheckInAt,
    graceHours: Number(graceHours || 24),
    lastLat: user.lastLat ?? lastKnownLocation?.lat ?? null,
    lastLng: user.lastLng ?? lastKnownLocation?.lng ?? null,
    lastLocationTime: user.lastLocationTime || lastKnownLocation?.updatedAt || null,
    batteryLevel: user.batteryLevel ?? null,
    approxAddress: user.approxAddress || null,
    security: user.security || {},
    role: user.role || 'USER',
    isHero: Boolean(user.isHero),
    isOnlineForRescue: Boolean(user.isOnlineForRescue),
    dutyRadiusKm: Number(user.dutyRadiusKm || 3),
    heroBio: user.heroBio || '',
    heroCooldownUntil: user.heroCooldownUntil || null,
    heroCooldownReason: user.heroCooldownReason || '',
    heroTier: user.heroTier || 'NONE',
    professionCategory: user.professionCategory || null,
    credentialNumber: user.credentialNumber || '',
    credentialName: user.credentialName || '',
    workingUnit: user.workingUnit || '',
    yearsOfExperience: Number(user.yearsOfExperience || 0),
    walletBalance: Number(user.walletBalance || 0),
    bountyClaimed: Number(user.bountyClaimed || 0),
    heroSkills: user.heroSkills || [],
    heroVehicleType: user.heroVehicleType || 'MOTORBIKE',
    heroEquipment: Array.isArray(user.heroEquipment) ? user.heroEquipment : [],
    shiftStartedAt: user.shiftStartedAt || null,
    maxShiftHours: Number(user.maxShiftHours || 8),
    heroSafetyScore: Number(user.heroSafetyScore ?? 100),
    heroQuarantinedUntil: user.heroQuarantinedUntil || null,
    heroQuarantineReason: user.heroQuarantineReason || '',
    heroSuspendedUntil: user.heroSuspendedUntil || null,
    heroSuspensionReason: user.heroSuspensionReason || '',
    heroRatingAvg: Number(user.heroRatingAvg || 0),
    heroRatingCount: Number(user.heroRatingCount || 0),
    blockedHeroIds: Array.isArray(user.blockedHeroIds) ? user.blockedHeroIds : [],
    certificateExpiry: user.certificateExpiry || null,
    createdAt: user.createdAt,
    updatedAt: user.updatedAt,
  };
}

/**
 * Nhóm 31: Trả về thông tin tối thiểu an toàn khi hiển thị chéo giữa Nạn nhân ↔ Hiệp sĩ ↔ Chat.
 * Tuyệt đối KHÔNG lộ live lastLat/lastLng, phoneNumber, email, emergencyContacts, walletBalance, dateOfBirth.
 */
function sanitizeCrossPartyUser(user) {
  if (!user) return null;
  const merged = mergeUserSensitivePayload(user);
  const name = fullName(merged);
  return {
    id: merged.id || merged._id,
    fullName: name || 'Thành viên SafeSolo',
    name: name || 'Thành viên SafeSolo',
    avatar: merged.avatar || null,
    isHero: Boolean(merged.isHero),
    isKycVerified: Boolean(merged.isKycVerified),
    heroTier: merged.heroTier || 'NONE',
    professionCategory: merged.professionCategory || null,
    credentialNumber: merged.credentialNumber || '',
    workingUnit: merged.workingUnit || '',
    trustScore: Number(merged.trustScore || 0),
    heroSafetyScore: Number(merged.heroSafetyScore ?? 100),
    heroRatingAvg: Number(merged.heroRatingAvg || 0),
    heroRatingCount: Number(merged.heroRatingCount || 0),
    rescuesCount: Number(merged.rescuesCount || 0),
    heroSkills: Array.isArray(merged.heroSkills) ? merged.heroSkills : [],
    heroVehicleType: merged.heroVehicleType || 'MOTORBIKE',
    heroEquipment: Array.isArray(merged.heroEquipment) ? merged.heroEquipment : [],
    isOnlineForRescue: Boolean(merged.isOnlineForRescue),
    dutyRadiusKm: Number(merged.dutyRadiusKm || 3),
    heroBio: merged.heroBio || '',
  };
}

/**
 * Nhóm 31: Làm mờ tọa độ Tier-1 chuẩn ±150m đến ±220m trước khi Hiệp sĩ nhận ca (chống rò rỉ địa chỉ chính xác).
 */
function fuzzCoordinates(lat, lng) {
  const latDeg = 0.0016 + Math.random() * 0.0005; // ~178m - 233m
  const lngDeg = 0.0016 + Math.random() * 0.0005;
  const latSign = Math.random() < 0.5 ? -1 : 1;
  const lngSign = Math.random() < 0.5 ? -1 : 1;
  return {
    fuzzedLat: Number((lat + latSign * latDeg).toFixed(6)),
    fuzzedLng: Number((lng + lngSign * lngDeg).toFixed(6)),
  };
}

function haversineKm(lat1, lng1, lat2, lng2) {
  const toRad = (deg) => (deg * Math.PI) / 180;
  const earthRadiusKm = 6371;
  const dLat = toRad(lat2 - lat1);
  const dLng = toRad(lng2 - lng1);
  const a =
    Math.sin(dLat / 2) * Math.sin(dLat / 2) +
    Math.cos(toRad(lat1)) *
      Math.cos(toRad(lat2)) *
      Math.sin(dLng / 2) *
      Math.sin(dLng / 2);
  const c = 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
  return earthRadiusKm * c;
}

function paginate(items, limit = 20, offset = 0) {
  const safeLimit = Math.min(Math.max(Number(limit) || 20, 1), 100);
  const safeOffset = Math.max(Number(offset) || 0, 0);
  return {
    items: items.slice(safeOffset, safeOffset + safeLimit),
    pagination: {
      limit: safeLimit,
      offset: safeOffset,
      count: Math.max(items.length - safeOffset, 0),
      total: items.length,
    },
  };
}

module.exports = {
  fullName,
  splitFullName,
  normalizeEmail,
  computeIsProfileSetup,
  sanitizeUser,
  sanitizeCrossPartyUser,
  fuzzCoordinates,
  haversineKm,
  paginate,
};
