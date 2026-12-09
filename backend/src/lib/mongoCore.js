const { decryptMedicalPayload } = require('./medicalProfileCodec');
const { mergeUserSensitivePayload } = require('./userSensitiveCodec');
const { computeIsProfileSetup } = require('./utils');

function nowIso() {
  return new Date().toISOString();
}

function computeDeadlineIso(minutes) {
  return new Date(Date.now() + minutes * 60 * 1000).toISOString();
}

function toIso(value) {
  if (!value) {
    return null;
  }
  const date = value instanceof Date ? value : new Date(value);
  return Number.isNaN(date.getTime()) ? null : date.toISOString();
}

function normalizeContacts(rawContacts) {
  if (!Array.isArray(rawContacts)) {
    return [];
  }

  return rawContacts
    .map((item) => ({
      name: String(item?.name || '').trim(),
      phone: String(item?.phone || '').trim(),
      relation: String(item?.relation || '').trim(),
      verificationStatus: item?.verificationStatus === 'VERIFIED' ? 'VERIFIED' : 'PENDING',
      verifiedAt: toIso(item?.verifiedAt),
    }))
    .filter((item) => item.name && item.phone && item.relation);
}

function mapUserDoc(doc) {
  if (!doc) {
    return null;
  }

  const row = mergeUserSensitivePayload(doc.toObject ? doc.toObject() : doc);
  return {
    id: row._id,
    _id: row._id,
    fullName: row.fullName,
    phoneNumber: row.phoneNumber,
    role: row.role,
    email: row.email || '',
    avatar: row.avatar || null,
    isActive: Boolean(row.isActive),
    isVerified: Boolean(row.isVerified),
    isProfileSetup: computeIsProfileSetup(doc, row),
    profileCompletedAt: toIso(row.profileCompletedAt),
    isKycVerified: Boolean(row.isKycVerified),
    trustScore: Number(row.trustScore || 0),
    rescuesCount: Number(row.rescuesCount || 0),
    falseAlarmStrikes: Number(row.falseAlarmStrikes || 0),
    prankWatchlistUntil: toIso(row.prankWatchlistUntil),
    strikeHistory: Array.isArray(row.strikeHistory) ? row.strikeHistory : [],
    isOnlineForRescue: Boolean(row.isOnlineForRescue),
    dutyRadiusKm: Number(row.dutyRadiusKm || 3),
    heroBio: row.heroBio || '',
    heroCooldownUntil: toIso(row.heroCooldownUntil),
    heroCooldownReason: row.heroCooldownReason || '',
    lastDebriefStressScore: row.lastDebriefStressScore ?? null,
    batteryLevel: row.batteryLevel ?? null,
    approxAddress: row.approxAddress || null,
    medicalNotes: row.medicalNotes || '',
    emergencyContacts: normalizeContacts(row.emergencyContacts),
    timerIntervalMinutes: row.timerIntervalMinutes,
    checkinEnabled: row.checkinEnabled !== false,
    checkinMode: row.checkinMode === 'INTERVAL' ? 'INTERVAL' : 'SCHEDULED',
    checkinScheduleTimes:
      Array.isArray(row.checkinScheduleTimes) && row.checkinScheduleTimes.length > 0
        ? row.checkinScheduleTimes
        : ['21:00'],
    checkinPausedUntil: toIso(row.checkinPausedUntil),
    checkinPauseReason: row.checkinPauseReason || '',
    checkinStage: row.checkinStage || 'SAFE',
    lastWelfareCheckAt: toIso(row.lastWelfareCheckAt),
    welfareConfirmedBy: row.welfareConfirmedBy || null,
    lastActivityAt: toIso(row.lastActivityAt || row.lastCheckinTime || row.updatedAt),
    checkinSoundStyle: row.checkinSoundStyle || 'CLASSIC_ALARM',
    checkinSoundUri: row.checkinSoundUri || '',
    checkinVoicePrompt: Boolean(row.checkinVoicePrompt),
    checkinBypassSilentOnOverdue: row.checkinBypassSilentOnOverdue !== false,
    lastCheckinTime: toIso(row.lastCheckinTime),
    nextDeadline: toIso(row.nextDeadline),
    currentStatus: row.currentStatus,
    lastKnownLocation: row.lastKnownLocation
      ? {
          lat: Number(row.lastKnownLocation.lat),
          lng: Number(row.lastKnownLocation.lng),
          updatedAt: toIso(row.lastKnownLocation.updatedAt) || toIso(new Date()),
        }
      : null,
    lastReminderAt: toIso(row.lastReminderAt),
    lastWarningAt: toIso(row.lastWarningAt),
    lastSosAt: toIso(row.lastSosAt),
    quietHoursStart: row.quietHoursStart || '23:00',
    quietHoursEnd: row.quietHoursEnd || '06:00',
    hazardAlertRadiusMeters: Number(row.hazardAlertRadiusMeters || 500),
    sleepModeUntil: toIso(row.sleepModeUntil),
    falseAlertGraceMinutes: row.falseAlertGraceMinutes ?? 3,
    personaType: row.personaType || 'GENERAL_SOLO',
    completedSosDrillAt: toIso(row.completedSosDrillAt),
    streakShieldsRemaining: Number(row.streakShieldsRemaining ?? 1),
    streakShieldResetAt: toIso(row.streakShieldResetAt),
    favoriteRoutes: Array.isArray(row.favoriteRoutes)
      ? row.favoriteRoutes.map((r) => ({
          id: r.id || String(r._id || ''),
          label: r.label || r.destinationLabel || 'Lối về quen thuộc',
          destinationLabel: r.destinationLabel || r.label || '',
          durationMinutes: Number(r.durationMinutes || 20),
          travelMode: r.travelMode || 'CAR_TAXI',
          defaultProvider: r.defaultProvider || '',
          createdAt: toIso(r.createdAt),
        }))
      : [],
    dailyMedications: Array.isArray(row.dailyMedications)
      ? row.dailyMedications.map((m) => ({
          id: m.id || String(m._id || ''),
          name: m.name || '',
          dosage: m.dosage || '',
          timeHHmm: m.timeHHmm || '08:00',
          notes: m.notes || '',
          lastTakenAt: toIso(m.lastTakenAt),
          takenDates: Array.isArray(m.takenDates) ? m.takenDates : [],
        }))
      : [],
    consecutiveSoftCheckins: Number(row.consecutiveSoftCheckins || 0),
    maxSoftCheckinAllowed: Number(row.maxSoftCheckinAllowed || 3),
    softExtensionMinutes: Number(row.softExtensionMinutes || 45),
    snoozeCountToday: Number(row.snoozeCountToday || 0),
    homeGeofence: row.homeGeofence || null,
    homeWifiSsid: row.homeWifiSsid || null,
    safeWifiList: Array.isArray(row.safeWifiList) ? row.safeWifiList : [],
    telegramReminderOffsetMinutes: Number(row.telegramReminderOffsetMinutes || 15),
    telegramCustomPrompt: row.telegramCustomPrompt || '',
    familyPingTemplates: Array.isArray(row.familyPingTemplates)
      ? row.familyPingTemplates
      : [
          'Con đang lái xe, về đến nơi sẽ gọi lại.',
          'Đang làm việc, mọi thứ vẫn ổn.',
          'Đang tụ tập với bạn bè.',
          'Hơi mệt một chút, đang nằm nghỉ.',
        ],
    pendingFamilyPings: Array.isArray(row.pendingFamilyPings)
      ? row.pendingFamilyPings.map(p => ({
          _id: p._id,
          fromName: p.fromName,
          fromPhone: p.fromPhone,
          message: p.message,
          requestedAt: toIso(p.requestedAt),
          status: p.status,
        }))
      : [],
    dailyStepGoal: Number(row.dailyStepGoal || 6000),
    dailyStepsHistory: Array.isArray(row.dailyStepsHistory)
      ? row.dailyStepsHistory
          .map((d) => ({
            dayKey: String(d.dayKey || ''),
            steps: Number(d.steps || 0),
            distanceKm: Number(d.distanceKm || 0),
            calories: Number(d.calories || 0),
            source: String(d.source || 'PHONE'),
            updatedAt: toIso(d.updatedAt),
          }))
          .filter((d) => d.dayKey)
          .sort((a, b) => b.dayKey.localeCompare(a.dayKey))
          .slice(0, 7)
      : [],
    createdAt: toIso(row.createdAt),
    updatedAt: toIso(row.updatedAt),
  };
}

function mapAlertPolicyDoc(doc) {
  if (!doc) {
    return null;
  }
  const row = doc.toObject ? doc.toObject() : doc;
  return {
    _id: row._id,
    userId: row.userId,
    level1Minutes: row.level1Minutes,
    level2Minutes: row.level2Minutes,
    level3Minutes: row.level3Minutes,
    level4Enabled: Boolean(row.level4Enabled),
    createdAt: toIso(row.createdAt),
    updatedAt: toIso(row.updatedAt),
  };
}

function mapMedicalProfileDoc(doc) {
  if (!doc) {
    return null;
  }
  const row = doc.toObject ? doc.toObject() : doc;
  const payload = decryptMedicalPayload(row);
  return {
    userId: row.userId,
    fullName: payload?.fullName || '',
    birthYear: payload?.birthYear || '',
    citizenId: payload?.citizenId || '',
    permanentAddress: payload?.permanentAddress || '',
    bloodType: payload?.bloodType || row.bloodType || '',
    bloodTypeVerified: Boolean(payload?.bloodTypeVerified),
    gender: payload?.gender || '',
    heightCm: payload?.heightCm ?? null,
    weightKg: payload?.weightKg ?? null,
    isPregnantOrNursing: Boolean(payload?.isPregnantOrNursing),
    organDonor: Boolean(payload?.organDonor),
    carriesEpiPen: Boolean(payload?.carriesEpiPen),
    implants: Array.isArray(payload?.implants) ? payload.implants : [],
    allergies: payload?.allergies || '',
    conditions: payload?.conditions || '',
    medications: payload?.medications || '',
    structuredAllergies: Array.isArray(payload?.structuredAllergies) ? payload.structuredAllergies : [],
    structuredConditions: Array.isArray(payload?.structuredConditions) ? payload.structuredConditions : [],
    structuredMedications: Array.isArray(payload?.structuredMedications) ? payload.structuredMedications : [],
    emergencyPhone: payload?.emergencyPhone || '',
    insuranceProvider: payload?.insuranceProvider || '',
    insuranceNumber: payload?.insuranceNumber || '',
    doctorName: payload?.doctorName || '',
    doctorPhone: payload?.doctorPhone || '',
    preferredHospital: payload?.preferredHospital || '',
    createdAt: toIso(row.createdAt),
    updatedAt: toIso(row.updatedAt),
  };
}

function mapAutomationSettingDoc(doc) {
  if (!doc) {
    return null;
  }
  const row = doc.toObject ? doc.toObject() : doc;
  return {
    userId: row.userId,
    dailyReminderTime: row.dailyReminderTime || '08:00',
    shakeSos: Boolean(row.shakeSos),
    shakeSensitivity: row.shakeSensitivity ?? 3,
    fallDetection: Boolean(row.fallDetection),
    geofenceAutoCheckin: Boolean(row.geofenceAutoCheckin),
    pillReminder: Boolean(row.pillReminder),
    pillTime: row.pillTime || '08:00',
    homeLocation: row.homeLocation || null,
    lastGeofenceEventAt: toIso(row.lastGeofenceEventAt),

    // 1. Passive Check-in Customizations
    enabledPassiveSources: Array.isArray(row.enabledPassiveSources)
      ? row.enabledPassiveSources
      : [
          'SCREEN_UNLOCK',
          'CHARGER_PLUGGED',
          'CHARGER_UNPLUGGED',
          'PEDOMETER_BURST',
          'GEOFENCE_ENTER',
          'SAFE_GEOFENCE',
          'HOME_WIFI',
          'DEVICE_ACTIVITY',
          'WAKE_UP_PULSE',
        ],
    pedometerThreshold: Number(row.pedometerThreshold || 200),
    safeWifiList: Array.isArray(row.safeWifiList) ? row.safeWifiList : [],
    multiFactorPassiveEnabled: Boolean(row.multiFactorPassiveEnabled),
    multiFactorMinSignals: Number(row.multiFactorMinSignals || 2),
    maxSoftCheckinAllowed: Number(row.maxSoftCheckinAllowed || 3),

    // 3. Custom Routine Checklist
    customRoutines: Array.isArray(row.customRoutines) ? row.customRoutines : [],

    // 6. Telegram Bot Customizations
    telegramReminderOffsetMinutes: Number(row.telegramReminderOffsetMinutes || 15),
    telegramCustomPrompt: row.telegramCustomPrompt || '',

    // 7. Family Ping Quick-Reply Templates
    familyPingTemplates: Array.isArray(row.familyPingTemplates)
      ? row.familyPingTemplates
      : [
          'Con đang lái xe, về đến nơi sẽ gọi lại.',
          'Đang làm việc, mọi thứ vẫn ổn.',
          'Đang tụ tập với bạn bè.',
          'Hơi mệt một chút, đang nằm nghỉ.',
        ],

    createdAt: toIso(row.createdAt),
    updatedAt: toIso(row.updatedAt),
  };
}

function mapSecuritySettingDoc(doc, userDoc = null) {
  if (!doc) {
    return null;
  }
  const row = doc.toObject ? doc.toObject() : doc;
  const email = String(userDoc?.email || '').trim().toLowerCase();
  let recoveryEmailMasked = '';
  if (email.includes('@')) {
    const [local, domain] = email.split('@');
    const visible = local.length <= 2 ? local.slice(0, 1) : local.slice(0, 2);
    recoveryEmailMasked = `${visible}***@${domain}`;
  }
  return {
    userId: row.userId,
    stealthMode: Boolean(row.stealthMode),
    autoWipeDays: row.autoWipeDays ?? 0,
    encryptionEnabled: Boolean(row.encryptionEnabled),
    lastAutoWipeDueAt: toIso(row.lastAutoWipeDueAt),
    pinHint: String(row.pinHint || ''),
    allowBiometricRecovery: row.allowBiometricRecovery !== false,
    pinUpdatedAt: toIso(row.pinUpdatedAt),
    hasRealPin: userDoc ? Boolean(String(userDoc.realPin || '').trim()) : Boolean(row.pinUpdatedAt),
    hasDuressPin: userDoc ? Boolean(String(userDoc.duressPin || '').trim()) : false,
    recoveryEmailMasked,
    createdAt: toIso(row.createdAt),
    updatedAt: toIso(row.updatedAt),
  };
}

module.exports = {
  nowIso,
  computeDeadlineIso,
  normalizeContacts,
  mapUserDoc,
  mapAlertPolicyDoc,
  mapMedicalProfileDoc,
  mapAutomationSettingDoc,
  mapSecuritySettingDoc,
  toIso,
};
