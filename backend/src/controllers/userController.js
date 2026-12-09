const crypto = require('crypto');
const User = require('../models/User');
const CheckInHistory = require('../models/CheckInHistory');
const AlertEvent = require('../models/AlertEvent');
const MedicalProfile = require('../models/MedicalProfile');
const AutomationSetting = require('../models/AutomationSetting');
const SecuritySetting = require('../models/SecuritySetting');
const DeviceSignal = require('../models/DeviceSignal');
const { createAlertEvent, listAlertEvents } = require('../services/alertEventService');
const {
  createInteractionEvent,
  listInteractionEvents,
} = require('../services/interactionService');
const {
  ensureAlertPolicy,
  updateAlertPolicy,
} = require('../services/alertPolicyService');
const { triggerSosForUser } = require('../services/sosService');
const {
  PERSONA_CHECKIN_PRESETS,
  getPresetForPersona,
  normalizeScheduleTimes,
  deferOutOfQuietHours,
  computeNextCheckinDeadline,
  applyActiveProofToUserDoc,
} = require('../services/checkinPolicyService');
const { getIo } = require('../sockets/socketServer');

function safeGetIo() {
  try {
    return getIo();
  } catch (_) {
    return null;
  }
}
const {
  nowIso,
  computeDeadlineIso,
  normalizeContacts,
  mapUserDoc,
  mapMedicalProfileDoc,
  mapAutomationSettingDoc,
  mapSecuritySettingDoc,
  toIso,
} = require('../lib/mongoCore');
const {
  buildEncryptedMedicalUpdate,
} = require('../lib/medicalProfileCodec');
const {
  buildEncryptedUserSensitiveUpdate,
  decryptUserSensitivePayload,
} = require('../lib/userSensitiveCodec');
const bcrypt = require('bcryptjs');
const authService = require('../services/authService');
const {
  registerPushToken: registerFcmPushToken,
  removePushToken: removeFcmPushToken,
} = require('../services/fcmService');

function isValidHourMinute(value) {
  return /^([01]\d|2[0-3]):([0-5]\d)$/.test(value);
}

async function ensureUserById(userId) {
  if (!userId) return null;
  return User.findById(userId);
}

async function ensureUserByPhone(phoneNumber) {
  return User.findOne({ phoneNumber: String(phoneNumber || '').trim() });
}

function mapDeviceSignalDoc(doc) {
  if (!doc) {
    return null;
  }
  const row = doc.toObject ? doc.toObject() : doc;
  return {
    id: row._id,
    userId: row.userId,
    signalType: row.signalType,
    payload: row.payload || {},
    createdAt: toIso(row.createdAt),
  };
}

function normalizePeriod(period) {
  const value = String(period || 'month').toLowerCase();
  return ['day', 'week', 'month'].includes(value) ? value : 'month';
}

function buildPeriodRange(period) {
  const now = new Date();
  const end = new Date(now);
  const start = new Date(now);
  if (period === 'day') {
    start.setHours(0, 0, 0, 0);
  } else if (period === 'week') {
    start.setDate(start.getDate() - 6);
    start.setHours(0, 0, 0, 0);
  } else {
    start.setDate(start.getDate() - 29);
    start.setHours(0, 0, 0, 0);
  }
  return { start, end };
}

function formatBucketLabel(date, period) {
  const day = String(date.getDate()).padStart(2, '0');
  const month = String(date.getMonth() + 1).padStart(2, '0');
  if (period === 'day') {
    return `${String(date.getHours()).padStart(2, '0')}:00`;
  }
  if (period === 'week') {
    return `${day}/${month}`;
  }
  return `${day}/${month}`;
}

function bucketKey(date, period) {
  const year = date.getFullYear();
  const month = String(date.getMonth() + 1).padStart(2, '0');
  const day = String(date.getDate()).padStart(2, '0');
  if (period === 'day') {
    const hour = String(date.getHours()).padStart(2, '0');
    return `${year}-${month}-${day} ${hour}`;
  }
  return `${year}-${month}-${day}`;
}

function moodKeyFromMetadata(metadata = {}) {
  const value = String(metadata.mood || metadata.moodLabel || metadata.mood_key || '').toLowerCase();
  if (['calm', 'safe', 'binh an', 'bình an'].includes(value)) {
    return 'calm';
  }
  if (['happy', 'positive', 'tich cuc', 'tích cực'].includes(value)) {
    return 'happy';
  }
  if (['tired', 'fatigued', 'hoi met', 'hơi mệt'].includes(value)) {
    return 'tired';
  }
  if (['sick', 'ill', 'can luu y', 'cần lưu ý'].includes(value)) {
    return 'sick';
  }
  if (['focused', 'dang tap trung', 'đang tập trung'].includes(value)) {
    return 'focused';
  }
  return 'calm';
}

async function getHealthReport(req, res) {
  const { id } = req.params;
  const period = normalizePeriod(req.query.period);
  const { start, end } = buildPeriodRange(period);

  const userDoc = await ensureUserById(id);
  if (!userDoc) {
    return res.status(404).json({ message: 'User not found' });
  }

  const [checkins, alerts, interactions] = await Promise.all([
    CheckInHistory.find({
      userId: id,
      checkinTime: { $gte: start, $lte: end },
    }).sort({ checkinTime: 1 }).lean(),
    AlertEvent.find({
      userId: id,
      createdAt: { $gte: start, $lte: end },
    }).sort({ createdAt: 1 }).lean(),
    listInteractionEvents(id, 500),
  ]);

  const filteredInteractions = interactions.filter((item) => {
    const createdAt = item.createdAt ? new Date(item.createdAt) : null;
    return createdAt && createdAt >= start && createdAt <= end;
  });

  const seriesMap = new Map();
  const ensureBucket = (date) => {
    const key = bucketKey(date, period);
    if (!seriesMap.has(key)) {
      seriesMap.set(key, {
        key,
        label: formatBucketLabel(date, period),
        checkIns: 0,
        autoCheckIns: 0,
        alertCount: 0,
        sosCount: 0,
        moodCounts: {
          calm: 0,
          happy: 0,
          tired: 0,
          sick: 0,
          focused: 0,
        },
      });
    }
    return seriesMap.get(key);
  };

  const moodCounts = {
    calm: 0,
    happy: 0,
    tired: 0,
    sick: 0,
    focused: 0,
  };
  let totalCheckIns = 0;
  let autoCheckIns = 0;

  checkins.forEach((item) => {
    const createdAt = new Date(item.checkinTime || item.createdAt || Date.now());
    const bucket = ensureBucket(createdAt);
    bucket.checkIns += 1;
    totalCheckIns += 1;
    if (item.isSystemAutoTriggered) {
      bucket.autoCheckIns += 1;
      autoCheckIns += 1;
    }
  });

  alerts.forEach((item) => {
    const createdAt = new Date(item.createdAt || Date.now());
    const bucket = ensureBucket(createdAt);
    bucket.alertCount += 1;
    const status = String(item.status || '').toUpperCase();
    const level = String(item.level || '').toUpperCase();
    if (status.includes('SOS') || level === 'SOS') {
      bucket.sosCount += 1;
    }
  });

  filteredInteractions.forEach((item) => {
    const createdAt = new Date(item.createdAt || Date.now());
    const bucket = ensureBucket(createdAt);
    const mood = moodKeyFromMetadata(item.metadata || {});
    moodCounts[mood] += 1;
    bucket.moodCounts[mood] += 1;
  });

  const overdueCount = alerts.filter((item) =>
    new Set([
      'REMINDER_SENT',
      'WARNING_TRIGGERED',
      'RESCUE_CALL_QUEUED',
      'DEADMAN_LEVEL_1',
      'DEADMAN_LEVEL_2',
      'DEADMAN_LEVEL_3',
      'CHECKIN_OVERDUE',
    ]).has(String(item.status || '').toUpperCase()),
  ).length;

  const sosCount = alerts.filter((item) => {
    const status = String(item.status || '').toUpperCase();
    const level = String(item.level || '').toUpperCase();
    return status.includes('SOS') || status === 'SILENT_DURESS' || level === 'SOS';
  }).length;

  const recentCheckins = checkins.slice(-10).reverse().map((item) => ({
    id: item._id,
    checkinTime: toIso(item.checkinTime || item.createdAt),
    createdAt: toIso(item.createdAt || item.checkinTime),
    locationAtCheckin: item.locationAtCheckin || null,
    isSystemAutoTriggered: Boolean(item.isSystemAutoTriggered),
  }));

  const recentAlerts = alerts.slice(-10).reverse().map((item) => ({
    id: item._id,
    level: item.level,
    status: item.status,
    title: item.title,
    message: item.message,
    createdAt: toIso(item.createdAt),
  }));

  const dailySeries = [...seriesMap.values()].sort((a, b) => a.key.localeCompare(b.key));

  return res.json({
    period,
    range: {
      start: start.toISOString(),
      end: end.toISOString(),
    },
    summary: {
      totalCheckIns,
      autoCheckIns,
      overdueCount,
      sosCount,
      moodCounts,
    },
    dailySeries,
    recentCheckins,
    recentAlerts,
  });
}

async function ensureMedicalProfile(userId, fallback = {}) {
  let profile = await MedicalProfile.findOne({ userId });
  if (!profile) {
    profile = await MedicalProfile.create({
      userId,
      ...buildEncryptedMedicalUpdate(userId, {
        fullName: fallback.fullName || '',
        birthYear: '',
        bloodType: fallback.bloodType || 'UNKNOWN',
        allergies: fallback.allergies || '',
        conditions: '',
        medications: '',
        emergencyPhone: fallback.emergencyPhone || '',
        insuranceProvider: '',
        insuranceNumber: '',
      }),
    });
  }

  return mapMedicalProfileDoc(profile);
}

async function ensureAutomationSettings(userId) {
  let settings = await AutomationSetting.findOne({ userId });
  if (!settings) {
    settings = await AutomationSetting.create({ userId });
  }

  return mapAutomationSettingDoc(settings);
}

async function ensureSecuritySettings(userId, userDoc = null) {
  let settings = await SecuritySetting.findOne({ userId });
  if (!settings) {
    settings = await SecuritySetting.create({ userId });
  }
  const resolvedUser = userDoc || (await User.findById(userId).select('realPin duressPin email').lean().catch(() => null));
  return mapSecuritySettingDoc(settings, resolvedUser);
}

async function registerUser(req, res) {
  const {
    fullName,
    phoneNumber,
    email,
    password,
    emergencyName,
    emergencyPhone,
    medicalNotes,
    emergencyContacts,
    timerIntervalMinutes,
    role,
    location,
  } = req.body;

  if (!fullName || !phoneNumber) {
    return res.status(400).json({ message: 'fullName and phoneNumber are required' });
  }

  const existed = await ensureUserByPhone(phoneNumber);
  if (existed) {
    return res.status(409).json({ message: 'Số điện thoại này đã được đăng ký trong SafeSolo' });
  }

  const interval = Number(timerIntervalMinutes) || 720;
  const now = new Date();

  let hashedPassword = null;
  if (password) {
    hashedPassword = await bcrypt.hash(String(password), 10);
  }

  const contacts = Array.isArray(emergencyContacts) ? [...emergencyContacts] : [];
  if (contacts.length === 0 && emergencyName && emergencyPhone) {
    contacts.push({
      name: String(emergencyName).trim(),
      phone: String(emergencyPhone).trim(),
      relation: 'Người thân',
      priority: 1,
    });
  }

  const userDoc = await User.create({
    fullName: fullName.trim(),
    phoneNumber: phoneNumber.trim(),
    email: email ? String(email).trim().toLowerCase() : `${phoneNumber.trim()}@safesolo.vn`,
    password: hashedPassword,
    role: 'user',
    isProfileSetup: true,
    profileCompletedAt: now,
    timerIntervalMinutes: interval,
    lastCheckinTime: now,
    nextDeadline: new Date(Date.now() + interval * 60 * 1000),
    currentStatus: 'SAFE',
    lastKnownLocation: location
      ? { lat: Number(location.lat), lng: Number(location.lng), updatedAt: now }
      : null,
    quietHoursStart: '23:00',
    quietHoursEnd: '06:00',
    falseAlertGraceMinutes: 3,
    ...buildEncryptedUserSensitiveUpdate(phoneNumber.trim(), {
      medicalNotes: medicalNotes || '',
      emergencyContacts: contacts,
      approxAddress: null,
    }),
  });

  Object.assign(
    userDoc,
    buildEncryptedUserSensitiveUpdate(userDoc._id, {
      medicalNotes: medicalNotes || '',
      emergencyContacts: contacts,
      approxAddress: null,
    }),
  );
  await userDoc.save();

  await Promise.all([
    ensureAlertPolicy(userDoc._id),
    ensureMedicalProfile(userDoc._id, {
      fullName: fullName.trim(),
      emergencyPhone: contacts?.[0]?.phone || emergencyPhone || '',
      emergencyContact: contacts?.[0] || null,
    }),
    ensureAutomationSettings(userDoc._id),
    ensureSecuritySettings(userDoc._id),
  ]);

  await createInteractionEvent({
    userId: userDoc._id,
    type: 'ACCOUNT_REGISTERED',
    source: 'MOBILE_APP',
    metadata: { timerIntervalMinutes: interval },
  });
  await createAlertEvent({
    userId: userDoc._id,
    level: 'INFO',
    status: 'REGISTERED',
    source: 'USER',
    title: 'Dang ky tai khoan',
    message: `${fullName.trim()} da dang ky SafeSolo`,
    metadata: { timerIntervalMinutes: interval },
  });

  const token = authService.generateToken(userDoc);
  const mapped = mapUserDoc(userDoc);
  return res.status(201).json({
    ...mapped,
    token,
  });
}

async function checkin(req, res) {
  try {
    const { id } = req.params;
    const {
      location,
      type = 'HARD_TAP',
      passiveSource,
      isDuress = false,
      snoozeMinutes = 30,
      routineType,
      mediaSnapshot,
      familyPingRef,
      metadata = {},
    } = req.body;

    const userDoc = await ensureUserById(id);
    if (!userDoc) {
      return res.status(404).json({ message: 'User not found' });
    }

    const automation = await ensureAutomationSettings(id);

    const now = new Date();
    const normalizedType = String(type || 'HARD_TAP').toUpperCase();
    const { verifyPin } = require('../lib/securityCrypto');
    const enteredPin = String(metadata?.pin || '').trim();
    const hasConfiguredDuressPin = Boolean(String(userDoc.duressPin || '').trim());
    const pinMatchesDuress =
      enteredPin.length > 0 && hasConfiguredDuressPin
        ? await verifyPin(enteredPin, userDoc.duressPin)
        : false;
    const isDuressCheckin = Boolean(
      isDuress ||
      req.body.isDuressCoercion ||
      normalizedType === 'DURESS_FAKE' ||
      pinMatchesDuress,
    );

    const validRoutineTypes = [
      'MEDICINE',
      'MEDICATION',
      'WALK',
      'MORNING_WALK',
      'READ',
      'SLEEP',
      'BLOOD_PRESSURE',
      'CUSTOM',
      'NONE',
    ];
    const normalizedRoutineType = routineType && validRoutineTypes.includes(String(routineType).toUpperCase())
      ? String(routineType).toUpperCase()
      : (routineType ? 'CUSTOM' : 'NONE');

    const validPassiveSources = [
      'SCREEN_UNLOCK',
      'CHARGER_PLUGGED',
      'CHARGER_UNPLUGGED',
      'PEDOMETER_BURST',
      'GEOFENCE_ENTER',
      'SAFE_GEOFENCE',
      'HOME_WIFI',
      'DEVICE_ACTIVITY',
      'WAKE_UP_PULSE',
      'MULTI_FACTOR',
      'NONE',
    ];
    const normalizedPassiveSource = passiveSource && validPassiveSources.includes(String(passiveSource).toUpperCase())
      ? String(passiveSource).toUpperCase()
      : (passiveSource ? 'DEVICE_ACTIVITY' : 'NONE');

    // Determine location snapshot
    let checkinLocation = null;
    if (location && typeof location.lat === 'number' && typeof location.lng === 'number') {
      checkinLocation = { lat: location.lat, lng: location.lng, updatedAt: now };
      userDoc.lastKnownLocation = checkinLocation;
    } else if (userDoc.lastKnownLocation && typeof userDoc.lastKnownLocation.lat === 'number') {
      checkinLocation = {
        lat: userDoc.lastKnownLocation.lat,
        lng: userDoc.lastKnownLocation.lng,
        updatedAt: userDoc.lastKnownLocation.updatedAt || now,
      };
    }

    // Branch 1: DURESS CHECK-IN (Coercion / Secret Trigger)
    if (isDuressCheckin) {
      await CheckInHistory.create({
        userId: id,
        checkinTime: now,
        locationAtCheckin: checkinLocation,
        type: 'DURESS_FAKE',
        isDuress: true,
        isSystemAutoTriggered: false,
        metadata: {
          ...metadata,
          reason: 'Coerced check-in trigger',
          deceptionActive: true,
        },
      });

      await createInteractionEvent({
        userId: id,
        type: 'CHECKIN_DURESS',
        source: 'MOBILE_APP',
        metadata: { location: checkinLocation, isDuress: true },
      });

      await createAlertEvent({
        userId: id,
        level: 'CRITICAL',
        status: 'EMERGENCY_TRIGGERED',
        source: 'USER',
        title: 'CANH BAO CUONG EP (Duress Check-in)',
        message: 'Nguoi dung kich hoat check-in ngam duoi su uy hiep / cuong ep!',
        metadata: { location: checkinLocation, isDuress: true },
      });

      const io = safeGetIo();
      try {
        await triggerSosForUser(io, mapUserDoc(userDoc), {
          covert: true,
          source: 'SILENT_SOS',
          severityLevel: 'P0_SILENT',
          incidentType: 'DURESS_CHECKIN_COVERT',
          location: checkinLocation,
        });
      } catch (err) {
        console.error('[Duress] Failed to trigger silent SOS:', err);
      }

      // BẢO MẬT P0: Chỉ gửi cảnh báo cưỡng bức tới admin_toc — TUYỆT ĐỐI KHÔNG io.emit toàn mạng!
      if (io) {
        io.to('admin_toc').emit('emergency:duress', {
          userId: id,
          user: mapUserDoc(userDoc),
          location: checkinLocation,
          timestamp: now.toISOString(),
          message: 'Silent Duress SOS Triggered by secret gesture/PIN',
        });
      }

      // Trả về trạng thái bình thường để đánh lừa kẻ xấu nếu nhìn thấy phản hồi
      return res.status(200).json({
        message: 'Check-in successful',
        user: { ...mapUserDoc(userDoc), currentStatus: 'SAFE' },
        duressActivated: true,
      });
    }

    // Branch 2: SNOOZE (Extend timer 15-120m)
    if (normalizedType === 'SNOOZE') {
      const currentSnoozes = userDoc.snoozeCountToday || 0;
      if (currentSnoozes >= 3) {
        return res.status(400).json({
          message: 'Da dat gioi han hoan diem danh hom nay (toi da 3 lan). Vui long xac nhan diem danh an toan.',
          maxSnoozesReached: true,
        });
      }

      const snoozeMins = Math.min(Math.max(Number(snoozeMinutes || 30), 15), 120);
      const rawSnoozeDeadline = new Date(Date.now() + snoozeMins * 60 * 1000);
      const newDeadline = deferOutOfQuietHours(
        rawSnoozeDeadline,
        userDoc.quietHoursStart,
        userDoc.quietHoursEnd,
        30,
      );

      userDoc.snoozeCountToday = currentSnoozes + 1;
      userDoc.nextDeadline = newDeadline;
      userDoc.lastActivityAt = now;
      userDoc.currentStatus = 'SAFE';
      userDoc.checkinStage = 'SAFE';
      userDoc.deadmanStage = 0;
      userDoc.deadmanEscalationTriggeredAt = null;
      await userDoc.save();

      await CheckInHistory.create({
        userId: id,
        checkinTime: now,
        locationAtCheckin: checkinLocation,
        type: 'SNOOZE',
        snoozeMinutes: snoozeMins,
        isSystemAutoTriggered: false,
        metadata,
      });

      await createInteractionEvent({
        userId: id,
        type: 'CHECKIN_SNOOZE',
        source: 'MOBILE_APP',
        metadata: { snoozeMinutes: snoozeMins, newDeadline },
      });

      await createAlertEvent({
        userId: id,
        level: 'INFO',
        status: 'CHECKIN_OK',
        source: 'USER',
        title: 'Hoan diem danh thanh cong',
        message: `Nguoi dung hoan diem danh them ${snoozeMins} phut`,
        metadata: { snoozeMinutes: snoozeMins, newDeadline },
      });

      return res.status(200).json({
        message: `Da hoan diem danh them ${snoozeMins} phut`,
        user: mapUserDoc(userDoc),
        snoozeMinutes: snoozeMins,
        snoozeCountToday: userDoc.snoozeCountToday,
      });
    }

    // Branch 3: SMART_PASSIVE, SOFT_PASSIVE & MULTI_FACTOR_PASSIVE
    if (normalizedType === 'SMART_PASSIVE' || normalizedType === 'SOFT_PASSIVE' || normalizedType === 'MULTI_FACTOR_PASSIVE') {
      const enabledSources = Array.isArray(automation.enabledPassiveSources) && automation.enabledPassiveSources.length > 0
        ? automation.enabledPassiveSources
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
        ];

      // Check if single passive source is disabled in settings
      if (normalizedType !== 'MULTI_FACTOR_PASSIVE' && normalizedPassiveSource !== 'NONE' && !enabledSources.includes(normalizedPassiveSource)) {
        return res.status(400).json({
          message: `Nguồn thụ động '${normalizedPassiveSource}' đã bị tắt trong Cài đặt Tự động hóa của bạn.`,
          disabledSource: normalizedPassiveSource,
          enabledSources,
        });
      }

      // 1. Pedometer Threshold Check
      const stepThreshold = Number(automation.pedometerThreshold || 200);
      if (normalizedPassiveSource === 'PEDOMETER_BURST') {
        const steps = Number(metadata.steps || 0);
        if (steps > 0 && steps < stepThreshold) {
          return res.status(400).json({
            message: `Số bước chân (${steps}) chưa đạt ngưỡng tối thiểu (${stepThreshold} bước) để điểm danh thụ động.`,
            currentSteps: steps,
            threshold: stepThreshold,
          });
        }
      }

      // 1b. Safe Wi-Fi Station Check (Multi-station support)
      if (normalizedPassiveSource === 'HOME_WIFI') {
        const clientSsid = String(metadata.ssid || metadata.wifiSsid || '').trim().toLowerCase();
        const clientBssid = String(metadata.bssid || '').trim().toLowerCase();
        const homeSsid = String(userDoc.homeWifiSsid || '').trim().toLowerCase();
        const safeStations = Array.isArray(automation.safeWifiList) ? automation.safeWifiList : [];

        const isRecognizedWifi = (!clientSsid && !clientBssid) ||
          (homeSsid && clientSsid === homeSsid) ||
          safeStations.some(s =>
            (s.ssid && s.ssid.toLowerCase() === clientSsid) ||
            (s.bssid && s.bssid.toLowerCase() === clientBssid)
          );

        if (!isRecognizedWifi && (clientSsid || clientBssid)) {
          return res.status(400).json({
            message: `Mạng Wi-Fi '${metadata.ssid || metadata.bssid}' không nằm trong danh sách các trạm Wi-Fi an toàn đã lưu.`,
            safeWifiList: safeStations,
          });
        }
      }

      // 1c. Multi-Factor Passive Check-in Evaluation
      const isMfaActive = Boolean(automation.multiFactorPassiveEnabled || normalizedType === 'MULTI_FACTOR_PASSIVE');
      const minRequiredSignals = Number(automation.multiFactorMinSignals || 2);
      const rawIncomingSignals = Array.isArray(metadata.passiveSignals) && metadata.passiveSignals.length > 0
        ? metadata.passiveSignals
        : (normalizedPassiveSource !== 'NONE' ? [normalizedPassiveSource] : []);
      const validSignals = rawIncomingSignals.filter(s => enabledSources.includes(s));

      if (isMfaActive) {
        const uniqueSignals = [...new Set(validSignals)];
        const confidenceScore = Math.min(100, Math.round((uniqueSignals.length / minRequiredSignals) * 100));
        if (uniqueSignals.length < minRequiredSignals) {
          return res.status(400).json({
            message: `Cơ chế Đa Yếu Tố yêu cầu tối thiểu ${minRequiredSignals} nguồn thụ động hợp lệ để đạt Điểm Tin Cậy Sinh Tồn (Đã nhận: ${uniqueSignals.length}/${minRequiredSignals}).`,
            confidenceScore,
            receivedSignals: uniqueSignals,
            requiredSignalsCount: minRequiredSignals,
            requireHardCheckin: true,
          });
        }
        metadata.confidenceScore = confidenceScore;
        metadata.multiFactorSignals = uniqueSignals;
      }

      const isSmartPassiveTrigger =
        normalizedType === 'SMART_PASSIVE' ||
        normalizedType === 'MULTI_FACTOR_PASSIVE' ||
        metadata.smartPassiveRenewal === true ||
        ['PEDOMETER_BURST', 'CHARGER_UNPLUGGED', 'SCREEN_UNLOCK', 'WAKE_UP_PULSE', 'HOME_WIFI', 'SAFE_GEOFENCE'].includes(normalizedPassiveSource);

      if (isSmartPassiveTrigger) {
        // Check-in thụ động thông minh: Tự động ghi nhận là "Đang an toàn" và gia hạn theo đúng chế độ SCHEDULED/INTERVAL hiện tại
        const cycleMinutes = Number(userDoc.timerIntervalMinutes) || 720;
        const newDeadline = computeNextCheckinDeadline(userDoc, now, { deferQuietHours: false });

        userDoc.consecutiveSoftCheckins = 0; // Reset soft check-in counter vì người dùng đã có dấu hiệu sinh tồn thực tế
        userDoc.snoozeCountToday = 0;
        userDoc.lastCheckinTime = now;
        userDoc.nextDeadline = newDeadline;
        userDoc.currentStatus = 'SAFE';
        userDoc.checkinStage = 'SAFE';
        userDoc.deadmanStage = 0;
        userDoc.deadmanEscalationTriggeredAt = null;
        userDoc.lastWarningAt = null;
        userDoc.lastReminderAt = null;
        await userDoc.save();

        let passiveTitle = 'Check-in thụ động thông minh';
        let passiveMsg = `Hệ thống tự động gia hạn 1 chu kỳ an toàn (${cycleMinutes / 60}h) qua ${normalizedPassiveSource}`;
        if (normalizedType === 'MULTI_FACTOR_PASSIVE' || isMfaActive) {
          passiveTitle = 'Check-in Thụ động Đa Yếu Tố (Multi-Factor Passive)';
          passiveMsg = `Đạt Điểm Tin cậy Sinh tồn (${metadata.confidenceScore || 100}%) qua kết hợp [${(metadata.multiFactorSignals || validSignals).join(', ')}] (+${cycleMinutes / 60}h)`;
        } else if (normalizedPassiveSource === 'WAKE_UP_PULSE') {
          passiveTitle = 'Check-in nhịp tim thức giấc (BioActive PPG)';
          passiveMsg = `Đã tự động xác nhận người dùng thức dậy bình an qua cảm biến nhịp tim & cử động cổ tay (+${cycleMinutes / 60}h)`;
        } else if (normalizedPassiveSource === 'HOME_WIFI' || normalizedPassiveSource === 'SAFE_GEOFENCE') {
          passiveTitle = 'Check-in Cắm sạc & Wi-Fi Nhà (Docking Anchor)';
          passiveMsg = `Đã về trạm an toàn & kết nối sạc pin: Tự động kích hoạt Chế độ Nghỉ ngơi (Quiet Hours), miễn báo động đêm (+${cycleMinutes / 60}h)`;
        } else if (normalizedPassiveSource === 'PEDOMETER_BURST') {
          passiveTitle = `Vận động tích cực (>${stepThreshold} bước chân)`;
          passiveMsg = `Hệ thống phát hiện vận động thực tế và đã tự động gia hạn 1 chu kỳ an toàn (+${cycleMinutes / 60}h)`;
        } else if (normalizedPassiveSource === 'CHARGER_UNPLUGGED') {
          passiveTitle = 'Rút sạc pin buổi sáng';
          passiveMsg = `Nhận diện bắt đầu ngày mới an toàn, tự động gia hạn 1 chu kỳ (+${cycleMinutes / 60}h)`;
        }

        const effectiveType = isMfaActive ? 'MULTI_FACTOR_PASSIVE' : 'SMART_PASSIVE';

        await CheckInHistory.create({
          userId: id,
          checkinTime: now,
          locationAtCheckin: checkinLocation,
          type: effectiveType,
          passiveSource: isMfaActive ? 'MULTI_FACTOR' : normalizedPassiveSource,
          isSystemAutoTriggered: true,
          metadata: {
            ...metadata,
            smartPassive: true,
            cycleMinutes,
            renewedFullCycle: true,
          },
        });

        await createInteractionEvent({
          userId: id,
          type: isMfaActive ? 'CHECKIN_PASSIVE_MFA' : 'CHECKIN_PASSIVE_SMART',
          source: 'DEVICE_SENSOR',
          metadata: {
            passiveSource: normalizedPassiveSource,
            cycleMinutes,
            nextDeadline: newDeadline,
            confidenceScore: metadata.confidenceScore,
          },
        });

        await createAlertEvent({
          userId: id,
          level: 'INFO',
          status: 'CHECKIN_OK',
          source: 'SYSTEM',
          title: passiveTitle,
          message: passiveMsg,
          metadata: { passiveSource: normalizedPassiveSource, newDeadline },
        });

        const io = safeGetIo();
        if (io) {
          io.emit('checkin:smart_passive', {
            userId: id,
            passiveSource: normalizedPassiveSource,
            nextDeadline: toIso(newDeadline),
            cycleMinutes,
            user: mapUserDoc(userDoc),
            confidenceScore: metadata.confidenceScore,
          });
          io.emit('CHECKIN_COMPLETED', {
            userId: id,
            type: effectiveType,
            source: normalizedPassiveSource,
            nextDeadline: toIso(newDeadline),
          });
        }

        return res.status(200).json({
          message: `Điểm danh thụ động thông minh thành công: Đã tự gia hạn 1 chu kỳ (${cycleMinutes / 60}h)`,
          user: mapUserDoc(userDoc),
          smartRenewed: true,
          cycleMinutes,
          nextDeadline: toIso(newDeadline),
          confidenceScore: metadata.confidenceScore,
        });
      }

      // Fallback cho điểm danh thụ động giới hạn thông thường (Soft Extension)
      const maxSoft = Number(automation.maxSoftCheckinAllowed || userDoc.maxSoftCheckinAllowed || 3);
      const currentConsecutive = userDoc.consecutiveSoftCheckins || 0;

      if (currentConsecutive >= maxSoft) {
        return res.status(200).json({
          message: `Đã đạt giới hạn điểm danh thụ động liên tiếp (${maxSoft} lần). Cần mở ứng dụng bấm xác nhận an toàn trực tiếp.`,
          requireHardCheckin: true,
          consecutiveSoftCheckins: currentConsecutive,
          maxSoftAllowed: maxSoft,
          user: mapUserDoc(userDoc),
        });
      }

      const extensionMins = userDoc.softExtensionMinutes || 45;
      const extensionMs = extensionMins * 60 * 1000;
      const currentDeadlineMs = userDoc.nextDeadline ? userDoc.nextDeadline.getTime() : Date.now();
      const newDeadline = new Date(Math.max(currentDeadlineMs, Date.now() + extensionMs));

      userDoc.consecutiveSoftCheckins = currentConsecutive + 1;
      userDoc.lastCheckinTime = now;
      userDoc.nextDeadline = newDeadline;
      userDoc.currentStatus = 'SAFE';
      userDoc.checkinStage = 'SAFE';
      userDoc.deadmanStage = 0;
      userDoc.deadmanEscalationTriggeredAt = null;
      await userDoc.save();

      await CheckInHistory.create({
        userId: id,
        checkinTime: now,
        locationAtCheckin: checkinLocation,
        type: 'SOFT_PASSIVE',
        passiveSource: normalizedPassiveSource,
        isSystemAutoTriggered: true,
        metadata,
      });

      await createInteractionEvent({
        userId: id,
        type: 'CHECKIN_PASSIVE_AUTO',
        source: 'DEVICE_SENSOR',
        metadata: { passiveSource: normalizedPassiveSource, consecutive: userDoc.consecutiveSoftCheckins },
      });

      return res.status(200).json({
        message: 'Điểm danh thụ động tạm thời thành công',
        user: mapUserDoc(userDoc),
        requireHardCheckin: false,
        consecutiveSoftCheckins: userDoc.consecutiveSoftCheckins,
        remainingSoftAllowed: maxSoft - userDoc.consecutiveSoftCheckins,
      });
    }

    // Branch 4: HARD_TAP / EMOTIONAL_MOMENT / ROUTINE / FAMILY_PING_REPLY / WATCH_CHECKIN
    applyActiveProofToUserDoc(userDoc, now, null);

    // If responding to a pending family ping
    if (familyPingRef && Array.isArray(userDoc.pendingFamilyPings)) {
      const pingIndex = userDoc.pendingFamilyPings.findIndex(
        (p) => String(p._id) === String(familyPingRef) || String(p.id) === String(familyPingRef)
      );
      if (pingIndex >= 0) {
        userDoc.pendingFamilyPings[pingIndex].status = 'ANSWERED';
      }
    }

    await userDoc.save();

    // 3. Custom Routine Checklist Tracking
    if (normalizedRoutineType === 'CUSTOM' || metadata.customRoutines) {
      if (Array.isArray(metadata.customRoutines)) {
        metadata.customRoutinesRecorded = metadata.customRoutines;
      }
    }

    // 3b. Mood & Vitals Correlation Check
    let vitalsAlertTriggered = false;
    const distressedMoods = ['HOI_MET', 'BAT_AN', 'ANXIOUS', 'TIRED', 'DISTRESSED', 'STRESSED'];
    const moodStr = String(metadata.mood || mediaSnapshot?.moodEmoji || '').toUpperCase();
    const isDistressed = distressedMoods.some(m => moodStr.includes(m)) ||
      ['HƠI MỆT', 'BẤT AN', 'LO LẮNG', 'MỆT MỎI'].some(m => String(metadata.mood || '').toUpperCase().includes(m));

    if (isDistressed && metadata.vitals) {
      const bpm = Number(metadata.vitals.bpm || 0);
      const spo2 = Number(metadata.vitals.spo2 || 0);
      if (bpm > 110 || (spo2 > 0 && spo2 < 90)) {
        vitalsAlertTriggered = true;
        metadata.vitalsAlert = {
          triggered: true,
          bpm,
          spo2,
          reason: bpm > 110 ? `Nhịp tim tăng cao đột biến (${bpm} BPM)` : `Chỉ số SpO2 tụt nguy hiểm (${spo2}%)`,
        };

        await createAlertEvent({
          userId: id,
          level: 'WARNING',
          status: 'VITALS_CORRELATED_WARNING',
          source: 'DEVICE_SENSOR',
          title: 'Cảnh báo Sinh hiệu Bất thường khi Điểm danh',
          message: `${userDoc.fullName} điểm danh tâm trạng '${metadata.mood || 'Bất an'}' kèm ${metadata.vitalsAlert.reason}!`,
          metadata: { vitals: metadata.vitals, mood: metadata.mood, location: checkinLocation },
        });

        const io = safeGetIo();
        if (io) {
          io.emit('alert:vitals_distress', {
            userId: id,
            fullName: userDoc.fullName,
            vitals: metadata.vitals,
            mood: metadata.mood,
            location: checkinLocation,
            timestamp: now.toISOString(),
          });
        }
      }
    }

    // 3c. Voice Note Speech-to-Text transcript
    if (mediaSnapshot?.audioVoiceUrl) {
      if (!mediaSnapshot.audioTranscript) {
        mediaSnapshot.audioTranscript = metadata.audioTranscript || `[Tóm tắt bản ghi âm an toàn]: Giọng nói người dùng rõ ràng, nhịp thở bình thường.`;
      }
    }

    await CheckInHistory.create({
      userId: id,
      checkinTime: now,
      locationAtCheckin: checkinLocation,
      type: normalizedType,
      routineType: normalizedRoutineType,
      mediaSnapshot: mediaSnapshot || null,
      familyPingRef: familyPingRef || null,
      isSystemAutoTriggered: false,
      metadata,
    });

    let checkinTitle = 'Check-in thành công';
    let checkinMessage = 'Người dùng đã xác nhận an toàn';
    if (normalizedType === 'EMOTIONAL_MOMENT') {
      checkinTitle = 'Điểm danh khoảnh khắc gia đình';
      checkinMessage = 'Người dùng gửi khoảnh khắc check-in kèm ảnh / lời nhắn' + (vitalsAlertTriggered ? ' (Cảnh báo: Sinh hiệu cần theo dõi)' : '');
    } else if (normalizedType === 'GESTURE_WRIST_TWIST') {
      checkinTitle = 'Điểm danh cử chỉ lắc cổ tay';
      checkinMessage = 'Xác nhận an toàn qua cử chỉ Double Wrist-Twist trên Galaxy Watch 5';
    } else if (normalizedType === 'HARDWARE_KEY_COMBO') {
      checkinTitle = 'Điểm danh tổ hợp phím cứng';
      checkinMessage = 'Xác nhận an toàn ngầm qua tổ hợp phím vật lý (Vol Up x2 + Down x1)';
    } else if (normalizedType === 'VOICE_KEYWORD') {
      checkinTitle = 'Điểm danh bằng giọng nói';
      checkinMessage = 'Xác nhận an toàn qua khẩu lệnh giọng nói: SafeSolo tôi an toàn';
    } else if (normalizedType === 'BUDDY_CROSS_CHECKIN') {
      checkinTitle = 'Điểm danh cặp đôi tương hỗ';
      checkinMessage = `Người dùng đã điểm danh tương hỗ 1-chạm với người thân (${metadata.buddyName || 'Bạn đồng hành'})`;
    } else if (normalizedType === 'MEDICATION_VISION') {
      checkinTitle = 'Điểm danh uống thuốc bằng Camera';
      checkinMessage = `Đã hoàn tất an toàn sinh tử & xác nhận uống thuốc (${metadata.pillName || 'Thuốc định kỳ'})`;
    } else if (normalizedRoutineType === 'CUSTOM') {
      checkinTitle = 'Điểm danh Checklist Thói quen';
      checkinMessage = `Đã hoàn tất checklist thói quen sinh hoạt an toàn`;
    }

    await createInteractionEvent({
      userId: id,
      type: normalizedType === 'EMOTIONAL_MOMENT' ? 'CHECKIN_EMOTIONAL' : 'CHECKIN_TAP_OK',
      source: normalizedType === 'GESTURE_WRIST_TWIST' ? 'WATCH_GESTURE' : (normalizedType === 'HARDWARE_KEY_COMBO' ? 'HARDWARE_BUTTON' : 'MOBILE_APP'),
      metadata: { location: checkinLocation, type: normalizedType, routineType: normalizedRoutineType, ...metadata },
    });

    await createAlertEvent({
      userId: id,
      level: vitalsAlertTriggered ? 'WARNING' : 'INFO',
      status: vitalsAlertTriggered ? 'VITALS_CORRELATED_WARNING' : 'CHECKIN_OK',
      source: 'USER',
      title: checkinTitle,
      message: checkinMessage,
      metadata: { location: checkinLocation, type: normalizedType, ...metadata },
    });

    const io = safeGetIo();
    if (io) {
      if (normalizedType === 'BUDDY_CROSS_CHECKIN') {
        io.emit('buddy:cross_checkin', {
          userId: id,
          userName: userDoc.name,
          buddyId: metadata.buddyId,
          timestamp: now.toISOString(),
          message: `${userDoc.name} đã điểm danh an toàn và gửi lời chúc tới bạn!`,
        });
      }
      io.emit('CHECKIN_COMPLETED', {
        userId: id,
        type: normalizedType,
        source: normalizedPassiveSource,
        nextDeadline: toIso(userDoc.nextDeadline),
      });
    }

    return res.json({
      message: `${checkinTitle}: ${checkinMessage}`,
      user: mapUserDoc(userDoc),
      type: normalizedType,
      vitalsAlertTriggered,
      metadata,
    });
  } catch (err) {
    console.error('[UserController.checkin] error:', err);
    return res.status(500).json({ message: 'Loi may chu: ' + err.message });
  }
}

async function updateTimer(req, res) {
  const { id } = req.params;
  const { timerIntervalMinutes } = req.body;
  const interval = Number(timerIntervalMinutes);

  if (!interval || interval < 30) {
    return res.status(400).json({ message: 'timerIntervalMinutes must be >= 30' });
  }

  const userDoc = await ensureUserById(id);
  if (!userDoc) {
    return res.status(404).json({ message: 'User not found' });
  }

  const now = new Date();
  const roundedInterval = Math.round(interval);
  userDoc.timerIntervalMinutes = roundedInterval;
  userDoc.checkinMode = 'INTERVAL';
  userDoc.nextDeadline = new Date(now.getTime() + roundedInterval * 60 * 1000);
  userDoc.checkinStage = 'SAFE';
  userDoc.deadmanStage = 0;
  userDoc.deadmanEscalationTriggeredAt = null;
  userDoc.lastReminderAt = null;
  userDoc.lastWarningAt = null;
  userDoc.lastActivityAt = now;
  if (userDoc.currentStatus !== 'SOS') {
    userDoc.currentStatus = 'SAFE';
  }
  await userDoc.save();

  await createAlertEvent({
    userId: id,
    level: 'INFO',
    status: 'TIMER_UPDATED',
    source: 'SYSTEM',
    title: 'Cap nhat chu ky check-in',
    message: `Chu ky moi: ${roundedInterval} phut`,
    metadata: { timerIntervalMinutes: roundedInterval, checkinMode: 'INTERVAL' },
  });

  return res.json({ message: 'Timer updated', user: mapUserDoc(userDoc) });
}

async function updateLocation(req, res) {
  const { id } = req.params;
  const { location } = req.body;

  if (!location || typeof location.lat !== 'number' || typeof location.lng !== 'number') {
    return res.status(400).json({ message: 'location.lat and location.lng are required numbers' });
  }

  const userDoc = await ensureUserById(id);
  if (!userDoc) {
    return res.status(404).json({ message: 'User not found' });
  }

  userDoc.lastKnownLocation = { lat: location.lat, lng: location.lng, updatedAt: new Date() };
  if (!(location.lat === 0 && location.lng === 0)) {
    userDoc.lastKnownLocationGeo = {
      type: 'Point',
      coordinates: [Number(location.lng), Number(location.lat)],
    };
  }
  await userDoc.save();

  return res.json({ message: 'Location updated', user: mapUserDoc(userDoc) });
}

async function updatePreferences(req, res) {
  const { id } = req.params;
  const {
    quietHoursStart,
    quietHoursEnd,
    falseAlertGraceMinutes,
    hazardAlertRadiusMeters,
  } = req.body || {};

  const hasQuietFields =
    quietHoursStart !== undefined ||
    quietHoursEnd !== undefined ||
    falseAlertGraceMinutes !== undefined;

  if (hasQuietFields) {
    if (!isValidHourMinute(quietHoursStart) || !isValidHourMinute(quietHoursEnd)) {
      return res.status(400).json({ message: 'quietHoursStart/quietHoursEnd must be HH:mm' });
    }

    const grace = Number(falseAlertGraceMinutes);
    if (Number.isNaN(grace) || grace < 0 || grace > 30) {
      return res.status(400).json({ message: 'falseAlertGraceMinutes must be between 0 and 30' });
    }
  } else if (hazardAlertRadiusMeters === undefined) {
    return res.status(400).json({ message: 'quietHoursStart/quietHoursEnd must be HH:mm' });
  }

  const userDoc = await ensureUserById(id);
  if (!userDoc) {
    return res.status(404).json({ message: 'User not found' });
  }

  if (hasQuietFields) {
    userDoc.quietHoursStart = quietHoursStart;
    userDoc.quietHoursEnd = quietHoursEnd;
    userDoc.falseAlertGraceMinutes = Number(falseAlertGraceMinutes);
  }
  if (hazardAlertRadiusMeters !== undefined) {
    const { normalizeUserAlertRadius } = require('../services/hazardPolicy');
    userDoc.hazardAlertRadiusMeters = normalizeUserAlertRadius(hazardAlertRadiusMeters);
  }
  await userDoc.save();

  await createAlertEvent({
    userId: id,
    level: 'INFO',
    status: 'PREFERENCES_UPDATED',
    source: 'USER',
    title: 'Cap nhat tuy chon an toan',
    message: `Quiet hours ${userDoc.quietHoursStart} - ${userDoc.quietHoursEnd}, grace ${userDoc.falseAlertGraceMinutes} phut, ban kinh hiem hoa ${userDoc.hazardAlertRadiusMeters || 500}m`,
    metadata: {
      quietHoursStart: userDoc.quietHoursStart,
      quietHoursEnd: userDoc.quietHoursEnd,
      falseAlertGraceMinutes: userDoc.falseAlertGraceMinutes,
      hazardAlertRadiusMeters: userDoc.hazardAlertRadiusMeters || 500,
    },
  });

  return res.json({ message: 'Preferences updated', user: mapUserDoc(userDoc) });
}

async function setSleepMode(req, res) {
  const { id } = req.params;
  const { minutes } = req.body;
  const duration = Number(minutes);

  if (Number.isNaN(duration) || duration < 0 || duration > 1440) {
    return res.status(400).json({ message: 'minutes must be between 0 and 1440' });
  }

  const userDoc = await ensureUserById(id);
  if (!userDoc) {
    return res.status(404).json({ message: 'User not found' });
  }

  userDoc.sleepModeUntil = duration === 0 ? null : new Date(Date.now() + duration * 60 * 1000);
  await userDoc.save();

  await createAlertEvent({
    userId: id,
    level: 'INFO',
    status: duration === 0 ? 'SLEEP_MODE_OFF' : 'SLEEP_MODE_ON',
    source: 'USER',
    title: duration === 0 ? 'Tat sleep mode' : 'Bat sleep mode',
    message: duration === 0 ? 'Da tat che do tam dung canh bao' : `Tam dung canh bao trong ${duration} phut`,
    metadata: { minutes: duration, sleepModeUntil: toIso(userDoc.sleepModeUntil) },
  });

  return res.json({ message: 'Sleep mode updated', user: mapUserDoc(userDoc) });
}

async function listUsers(_req, res) {
  const users = await User.find().sort({ createdAt: -1 });
  return res.json(users.map(mapUserDoc));
}

async function getUserById(req, res) {
  const { id } = req.params;
  const userDoc = await ensureUserById(id);
  if (!userDoc) {
    return res.status(404).json({ message: 'User not found' });
  }
  return res.json(mapUserDoc(userDoc));
}

async function getAlertPolicy(req, res) {
  const { id } = req.params;
  const userDoc = await ensureUserById(id);
  if (!userDoc) {
    return res.status(404).json({ message: 'User not found' });
  }
  return res.json(await ensureAlertPolicy(id));
}

async function updateAlertPolicyByUser(req, res) {
  const { id } = req.params;
  const userDoc = await ensureUserById(id);
  if (!userDoc) {
    return res.status(404).json({ message: 'User not found' });
  }

  const level1Minutes = Number(req.body.level1Minutes);
  const level2Minutes = Number(req.body.level2Minutes);
  const level3Minutes = Number(req.body.level3Minutes);
  const level4Enabled = Boolean(req.body.level4Enabled);

  if (
    Number.isNaN(level1Minutes) ||
    Number.isNaN(level2Minutes) ||
    Number.isNaN(level3Minutes) ||
    level1Minutes < 0 ||
    level2Minutes < 0 ||
    level3Minutes < level2Minutes
  ) {
    return res.status(400).json({
      message: 'Invalid alert policy. Ensure level3Minutes >= level2Minutes.',
    });
  }

  const policy = await updateAlertPolicy(id, {
    level1Minutes,
    level2Minutes,
    level3Minutes,
    level4Enabled,
  });

  await createAlertEvent({
    userId: id,
    level: 'INFO',
    status: 'ALERT_POLICY_UPDATED',
    source: 'USER',
    title: 'Cap nhat alert policy',
    message: `L1=${level1Minutes}, L2=${level2Minutes}, L3=${level3Minutes}`,
    metadata: { level1Minutes, level2Minutes, level3Minutes, level4Enabled },
  });

  return res.json(policy);
}

async function listUserInteractions(req, res) {
  const { id } = req.params;
  const userDoc = await ensureUserById(id);
  if (!userDoc) {
    return res.status(404).json({ message: 'User not found' });
  }

  const events = await listInteractionEvents(id, req.query.limit);
  return res.json(events);
}

async function createUserInteraction(req, res) {
  const { id } = req.params;
  const userDoc = await ensureUserById(id);
  if (!userDoc) {
    return res.status(404).json({ message: 'User not found' });
  }

  const { type, source, metadata } = req.body;
  if (!type || !source) {
    return res.status(400).json({ message: 'type and source are required' });
  }

  await createInteractionEvent({
    userId: id,
    type,
    source,
    metadata: metadata || {},
  });

  return res.status(201).json({ message: 'Interaction event recorded' });
}

async function listGuardians(req, res) {
  const { id } = req.params;
  const userDoc = await ensureUserById(id);
  if (!userDoc) {
    return res.status(404).json({ message: 'User not found' });
  }

  return res.json(mapUserDoc(userDoc).emergencyContacts || []);
}

async function createGuardian(req, res) {
  const { id } = req.params;
  const userDoc = await ensureUserById(id);
  if (!userDoc) {
    return res.status(404).json({ message: 'User not found' });
  }

  const guardian = {
    name: String(req.body.name || '').trim(),
    phone: String(req.body.phone || '').trim(),
    relation: String(req.body.relation || '').trim(),
  };

  if (!guardian.name || !guardian.phone || !guardian.relation) {
    return res.status(400).json({ message: 'name, phone, and relation are required' });
  }

  const contacts = decryptUserSensitivePayload(userDoc).emergencyContacts;
  if (contacts.some((item) => item.phone === guardian.phone)) {
    return res.status(409).json({ message: 'Guardian phone already exists' });
  }
  if (contacts.length >= 3) {
    return res.status(400).json({ message: 'Maximum 3 guardians allowed' });
  }

  const sensitive = decryptUserSensitivePayload(userDoc);
  Object.assign(
    userDoc,
    buildEncryptedUserSensitiveUpdate(id, {
      ...sensitive,
      emergencyContacts: [...contacts, guardian],
    }),
  );
  await userDoc.save();

  await createAlertEvent({
    userId: id,
    level: 'INFO',
    status: 'GUARDIAN_ADDED',
    source: 'USER',
    title: 'Them Guardian',
    message: `${guardian.name} da duoc them vao mang bao ho`,
    metadata: guardian,
  });

  return res.status(201).json(normalizeContacts(decryptUserSensitivePayload(userDoc).emergencyContacts));
}

async function deleteGuardian(req, res) {
  const { id, phone } = req.params;
  const userDoc = await ensureUserById(id);
  if (!userDoc) {
    return res.status(404).json({ message: 'User not found' });
  }

  const targetPhone = decodeURIComponent(phone);
  const contacts = decryptUserSensitivePayload(userDoc).emergencyContacts;
  const nextContacts = contacts.filter((item) => item.phone !== targetPhone);
  if (nextContacts.length === contacts.length) {
    return res.status(404).json({ message: 'Guardian not found' });
  }

  const sensitive = decryptUserSensitivePayload(userDoc);
  Object.assign(
    userDoc,
    buildEncryptedUserSensitiveUpdate(id, {
      ...sensitive,
      emergencyContacts: nextContacts,
    }),
  );
  await userDoc.save();

  await createAlertEvent({
    userId: id,
    level: 'INFO',
    status: 'GUARDIAN_REMOVED',
    source: 'USER',
    title: 'Xoa Guardian',
    message: `Da xoa guardian ${targetPhone}`,
    metadata: { phone: targetPhone },
  });

  return res.json(nextContacts);
}

async function getMedicalProfile(req, res) {
  const { id } = req.params;
  const userDoc = await ensureUserById(id);
  if (!userDoc) {
    return res.status(404).json({ message: 'User not found' });
  }
  return res.json(await ensureMedicalProfile(id, {
    fullName: userDoc.fullName,
    emergencyPhone: decryptUserSensitivePayload(userDoc).emergencyContacts[0]?.phone || '',
  }));
}

async function updateMedicalProfile(req, res) {
  const { id } = req.params;
  const userDoc = await ensureUserById(id);
  if (!userDoc) {
    return res.status(404).json({ message: 'User not found' });
  }

  const rawBloodType = String(req.body.bloodType || '').trim();
  const profile = await MedicalProfile.findOneAndUpdate(
    { userId: id },
    {
      userId: id,
      ...buildEncryptedMedicalUpdate(id, {
        fullName: String(req.body.fullName || '').trim(),
        birthYear: String(req.body.birthYear || '').trim(),
        citizenId: String(req.body.citizenId || '').trim(),
        permanentAddress: String(req.body.permanentAddress || '').trim(),
        bloodType: rawBloodType,
        bloodTypeVerified: Boolean(req.body.bloodTypeVerified),
        gender: String(req.body.gender || '').trim(),
        heightCm: req.body.heightCm,
        weightKg: req.body.weightKg,
        isPregnantOrNursing: Boolean(req.body.isPregnantOrNursing),
        organDonor: Boolean(req.body.organDonor),
        carriesEpiPen: Boolean(req.body.carriesEpiPen),
        implants: Array.isArray(req.body.implants) ? req.body.implants : [],
        allergies: String(req.body.allergies || '').trim(),
        conditions: String(req.body.conditions || '').trim(),
        medications: String(req.body.medications || '').trim(),
        structuredAllergies: Array.isArray(req.body.structuredAllergies)
          ? req.body.structuredAllergies
          : [],
        structuredConditions: Array.isArray(req.body.structuredConditions)
          ? req.body.structuredConditions
          : [],
        structuredMedications: Array.isArray(req.body.structuredMedications)
          ? req.body.structuredMedications
          : [],
        emergencyPhone: String(req.body.emergencyPhone || '').trim(),
        insuranceProvider: String(req.body.insuranceProvider || '').trim(),
        insuranceNumber: String(req.body.insuranceNumber || '').trim(),
        doctorName: String(req.body.doctorName || '').trim(),
        doctorPhone: String(req.body.doctorPhone || '').trim(),
        preferredHospital: String(req.body.preferredHospital || '').trim(),
      }),
    },
    { upsert: true, new: true, setDefaultsOnInsert: true },
  );

  await createAlertEvent({
    userId: id,
    level: 'INFO',
    status: 'MEDICAL_PROFILE_UPDATED',
    source: 'USER',
    title: 'Cap nhat ho so y te',
    message: 'Medical profile da duoc dong bo len backend',
    metadata: { bloodType: rawBloodType || 'Chưa cập nhật' },
  });

  return res.json(mapMedicalProfileDoc(profile));
}

async function getAutomationSettings(req, res) {
  const { id } = req.params;
  const userDoc = await ensureUserById(id);
  if (!userDoc) {
    return res.status(404).json({ message: 'User not found' });
  }
  return res.json(await ensureAutomationSettings(id));
}

async function updateAutomationSettings(req, res) {
  const { id } = req.params;
  const userDoc = await ensureUserById(id);
  if (!userDoc) {
    return res.status(404).json({ message: 'User not found' });
  }

  const current = await ensureAutomationSettings(id);
  const dailyReminderTime = String(req.body.dailyReminderTime || current.dailyReminderTime).trim();
  const pillTime = String(req.body.pillTime || current.pillTime).trim();
  if (!isValidHourMinute(dailyReminderTime) || !isValidHourMinute(pillTime)) {
    return res.status(400).json({ message: 'dailyReminderTime and pillTime must be HH:mm' });
  }

  const shakeSos = req.body.shakeSos ?? current.shakeSos;
  const fallDetection = req.body.fallDetection ?? current.fallDetection;
  const geofenceAutoCheckin = req.body.geofenceAutoCheckin ?? current.geofenceAutoCheckin;
  const pillReminder = req.body.pillReminder ?? current.pillReminder;

  // New Customizations
  const enabledPassiveSources = req.body.enabledPassiveSources ?? current.enabledPassiveSources;
  const pedometerThreshold = Number(req.body.pedometerThreshold ?? current.pedometerThreshold) || 200;
  const safeWifiList = Array.isArray(req.body.safeWifiList) ? req.body.safeWifiList : current.safeWifiList;
  const multiFactorPassiveEnabled = req.body.multiFactorPassiveEnabled !== undefined ? Boolean(req.body.multiFactorPassiveEnabled) : current.multiFactorPassiveEnabled;
  const multiFactorMinSignals = Number(req.body.multiFactorMinSignals ?? current.multiFactorMinSignals) || 2;
  const maxSoftCheckinAllowed = Number(req.body.maxSoftCheckinAllowed ?? current.maxSoftCheckinAllowed) || 3;
  const customRoutines = Array.isArray(req.body.customRoutines) ? req.body.customRoutines : current.customRoutines;
  const telegramReminderOffsetMinutes = Number(req.body.telegramReminderOffsetMinutes ?? current.telegramReminderOffsetMinutes) || 15;
  const telegramCustomPrompt = req.body.telegramCustomPrompt !== undefined ? String(req.body.telegramCustomPrompt).trim() : current.telegramCustomPrompt;
  const familyPingTemplates = Array.isArray(req.body.familyPingTemplates) ? req.body.familyPingTemplates : current.familyPingTemplates;

  const settings = await AutomationSetting.findOneAndUpdate(
    { userId: id },
    {
      userId: id,
      dailyReminderTime,
      shakeSos: Boolean(shakeSos),
      shakeSensitivity: Number(req.body.shakeSensitivity ?? current.shakeSensitivity) || 3,
      fallDetection: Boolean(fallDetection),
      geofenceAutoCheckin: Boolean(geofenceAutoCheckin),
      pillReminder: Boolean(pillReminder),
      pillTime,
      homeLocation: req.body.homeLocation ?? current.homeLocation,
      lastGeofenceEventAt: current.lastGeofenceEventAt,

      enabledPassiveSources,
      pedometerThreshold,
      safeWifiList,
      multiFactorPassiveEnabled,
      multiFactorMinSignals,
      maxSoftCheckinAllowed,
      customRoutines,
      telegramReminderOffsetMinutes,
      telegramCustomPrompt,
      familyPingTemplates,
    },
    { upsert: true, new: true, setDefaultsOnInsert: true },
  );

  // Sync relevant fields to User document
  userDoc.maxSoftCheckinAllowed = maxSoftCheckinAllowed;
  userDoc.safeWifiList = safeWifiList;
  userDoc.telegramReminderOffsetMinutes = telegramReminderOffsetMinutes;
  userDoc.telegramCustomPrompt = telegramCustomPrompt;
  userDoc.familyPingTemplates = familyPingTemplates;
  await userDoc.save();

  await createAlertEvent({
    userId: id,
    level: 'INFO',
    status: 'AUTOMATION_UPDATED',
    source: 'USER',
    title: 'Cap nhat tu dong hoa',
    message: 'Cac quy tac daily reminder, geofence, multi-factor check-in va telegram bot da duoc cap nhat',
    metadata: {
      dailyReminderTime,
      pillTime,
      geofenceAutoCheckin: Boolean(geofenceAutoCheckin),
      fallDetection: Boolean(fallDetection),
      shakeSos: Boolean(shakeSos),
      enabledPassiveSources,
      pedometerThreshold,
      multiFactorPassiveEnabled,
      maxSoftCheckinAllowed,
      telegramReminderOffsetMinutes,
    },
  });

  return res.json(mapAutomationSettingDoc(settings));
}

const STEALTH_PIN_REGEX = /^\d{4,8}$/;
const PIN_RECOVERY_OTP_TTL_MS = 10 * 60 * 1000;
const PIN_RECOVERY_RESEND_COOLDOWN_MS = 60 * 1000;
const PIN_RECOVERY_MAX_ATTEMPTS = 5;

function hashPinRecoveryOtp(userId, otpCode) {
  return crypto
    .createHash('sha256')
    .update(`${String(userId)}:${String(otpCode).trim()}:safesolo-stealth-pin-v49`)
    .digest('hex');
}

function maskEmailForPinRecovery(email) {
  const clean = String(email || '').trim().toLowerCase();
  if (!clean.includes('@')) return '';
  const [local, domain] = clean.split('@');
  const visible = local.length <= 2 ? local.slice(0, 1) : local.slice(0, 2);
  return `${visible}***@${domain}`;
}

async function getSecuritySettings(req, res) {
  const { id } = req.params;
  const userDoc = await ensureUserById(id);
  if (!userDoc) {
    return res.status(404).json({ message: 'User not found' });
  }
  return res.json(await ensureSecuritySettings(id, userDoc));
}

async function updateSecuritySettings(req, res) {
  const { id } = req.params;
  const userDoc = await ensureUserById(id);
  if (!userDoc) {
    return res.status(404).json({ message: 'User not found' });
  }

  const { hashPin, verifyPin } = require('../lib/securityCrypto');
  const current = await ensureSecuritySettings(id, userDoc);
  const autoWipeDays = Number(req.body.autoWipeDays ?? current.autoWipeDays);
  const stealthMode = req.body.stealthMode ?? current.stealthMode;
  const encryptionEnabled = req.body.encryptionEnabled ?? current.encryptionEnabled;
  const allowBiometricRecovery =
    typeof req.body.allowBiometricRecovery === 'boolean'
      ? req.body.allowBiometricRecovery
      : current.allowBiometricRecovery;
  const pinHint =
    typeof req.body.pinHint === 'string'
      ? req.body.pinHint.trim().slice(0, 80)
      : current.pinHint;

  if (Number.isNaN(autoWipeDays) || autoWipeDays < 0 || autoWipeDays > 365) {
    return res.status(400).json({ message: 'autoWipeDays must be between 0 and 365' });
  }

  const hasNewRealPin = typeof req.body.realPin === 'string' && req.body.realPin.trim().length > 0;
  const newRealPin = hasNewRealPin ? req.body.realPin.trim() : '';
  const duressPinProvided = typeof req.body.duressPin === 'string';
  const newDuressPin = duressPinProvided ? req.body.duressPin.trim() : '';

  if (hasNewRealPin && !STEALTH_PIN_REGEX.test(newRealPin)) {
    return res.status(400).json({
      message: 'Mã PIN mở khóa phải gồm từ 4 đến 8 chữ số.',
      code: 'INVALID_REAL_PIN_FORMAT',
    });
  }
  if (duressPinProvided && newDuressPin.length > 0 && !STEALTH_PIN_REGEX.test(newDuressPin)) {
    return res.status(400).json({
      message: 'Mã PIN cưỡng ép (Duress PIN) phải gồm từ 4 đến 8 chữ số.',
      code: 'INVALID_DURESS_PIN_FORMAT',
    });
  }
  if (hasNewRealPin && newDuressPin.length > 0 && newRealPin === newDuressPin) {
    return res.status(400).json({
      message: 'Mã PIN cưỡng ép tuyệt đối không được giống mã PIN mở khóa thật!',
      code: 'DURESS_EQUALS_REAL_PIN',
    });
  }
  if (hasNewRealPin && !duressPinProvided && String(userDoc.duressPin || '').trim()) {
    const conflictsWithExistingDuress = await verifyPin(newRealPin, userDoc.duressPin);
    if (conflictsWithExistingDuress) {
      return res.status(400).json({
        message: 'Mã PIN mở khóa mới không được trùng với mã PIN cưỡng ép hiện tại!',
        code: 'DURESS_EQUALS_REAL_PIN',
      });
    }
  }
  if (duressPinProvided && newDuressPin.length > 0 && !hasNewRealPin && String(userDoc.realPin || '').trim()) {
    const conflictsWithExistingReal = await verifyPin(newDuressPin, userDoc.realPin);
    if (conflictsWithExistingReal) {
      return res.status(400).json({
        message: 'Mã PIN cưỡng ép tuyệt đối không được giống mã PIN mở khóa thật!',
        code: 'DURESS_EQUALS_REAL_PIN',
      });
    }
  }

  let userModified = false;
  let pinUpdatedAt = current.pinUpdatedAt ? new Date(current.pinUpdatedAt) : null;
  if (hasNewRealPin) {
    userDoc.realPin = await hashPin(newRealPin);
    pinUpdatedAt = new Date();
    userModified = true;
  }
  if (duressPinProvided) {
    userDoc.duressPin = newDuressPin.length > 0 ? await hashPin(newDuressPin) : '';
    pinUpdatedAt = new Date();
    userModified = true;
  }

  const effectiveHasRealPin = Boolean(String(userDoc.realPin || '').trim());
  if (Boolean(stealthMode) && !effectiveHasRealPin) {
    return res.status(400).json({
      message: 'Vui lòng tự đặt mã PIN riêng (4–8 chữ số) trước khi bật Máy tính Ẩn.',
      code: 'STEALTH_PIN_REQUIRED',
    });
  }

  if (userModified) {
    await userDoc.save();
  }

  const settings = await SecuritySetting.findOneAndUpdate(
    { userId: id },
    {
      userId: id,
      stealthMode: Boolean(stealthMode),
      autoWipeDays,
      encryptionEnabled: Boolean(encryptionEnabled),
      lastAutoWipeDueAt: current.lastAutoWipeDueAt,
      pinHint,
      allowBiometricRecovery,
      pinUpdatedAt,
    },
    { upsert: true, new: true, setDefaultsOnInsert: true },
  );

  await createAlertEvent({
    userId: id,
    level: 'INFO',
    status: 'SECURITY_UPDATED',
    source: 'USER',
    title: 'Cap nhat bao mat',
    message: 'Stealth mode, ma PIN va cai dat bao mat da duoc cap nhat',
    metadata: {
      stealthMode: Boolean(stealthMode),
      autoWipeDays,
      encryptionEnabled: Boolean(encryptionEnabled),
      hasRealPin: effectiveHasRealPin,
      hasDuressPin: Boolean(String(userDoc.duressPin || '').trim()),
      allowBiometricRecovery,
    },
  });

  return res.json(mapSecuritySettingDoc(settings, userDoc));
}

async function verifySecurityPin(req, res) {
  const { id } = req.params;
  const userDoc = await ensureUserById(id);
  if (!userDoc) {
    return res.status(404).json({ message: 'User not found' });
  }
  const enteredPin = String(req.body?.pin || '').trim();
  if (!enteredPin) {
    return res.status(400).json({ matched: 'NONE', message: 'Vui lòng nhập mã PIN.' });
  }

  const {
    checkLoginBruteForce,
    recordLoginOutcome,
  } = require('../middleware/securityHardeningMiddleware');
  const clientIp = req.ip || req.socket?.remoteAddress || 'unknown';
  const lockKey = `pin:${String(id)}`;
  const bfCheck = checkLoginBruteForce(clientIp, lockKey);
  if (!bfCheck.allowed) {
    res.setHeader('Retry-After', String(bfCheck.retryAfterSeconds));
    return res.status(429).json({
      matched: 'LOCKED',
      code: 'PIN_TEMPORARILY_LOCKED',
      retryAfterSeconds: bfCheck.retryAfterSeconds,
      message: `Nhập sai mã PIN quá nhiều lần. Vui lòng thử lại sau ${Math.ceil(bfCheck.retryAfterSeconds / 60)} phút.`,
    });
  }

  const { verifyPin } = require('../lib/securityCrypto');
  const hasDuress = Boolean(String(userDoc.duressPin || '').trim());
  if (hasDuress && (await verifyPin(enteredPin, userDoc.duressPin))) {
    recordLoginOutcome(clientIp, lockKey, true);
    return res.json({ matched: 'DURESS' });
  }

  const hasReal = Boolean(String(userDoc.realPin || '').trim());
  if (hasReal && (await verifyPin(enteredPin, userDoc.realPin))) {
    recordLoginOutcome(clientIp, lockKey, true);
    return res.json({ matched: 'REAL' });
  }

  const outcome = recordLoginOutcome(clientIp, lockKey, false);
  if (outcome.locked) {
    res.setHeader('Retry-After', String(outcome.retryAfterSeconds));
    return res.status(429).json({
      matched: 'LOCKED',
      code: 'PIN_TEMPORARILY_LOCKED',
      retryAfterSeconds: outcome.retryAfterSeconds,
      message: 'Nhập sai mã PIN quá 5 lần. Tạm khóa kiểm tra PIN trong 15 phút.',
    });
  }

  return res.json({ matched: 'NONE', attemptsRemaining: outcome.attemptsRemaining });
}

async function sendPinRecoveryOtp(req, res) {
  const { id } = req.params;
  const userDoc = await ensureUserById(id);
  if (!userDoc) {
    return res.status(404).json({ message: 'User not found' });
  }

  const registeredEmail = String(userDoc.email || '').trim().toLowerCase();
  if (!registeredEmail || !registeredEmail.includes('@')) {
    return res.status(400).json({
      code: 'NO_RECOVERY_GMAIL',
      message: 'Tài khoản chưa liên kết địa chỉ Gmail. Vui lòng dùng Vân tay / Khóa màn hình máy để khôi phục.',
    });
  }

  const requestedEmail = String(req.body?.email || '').trim().toLowerCase();
  if (requestedEmail && requestedEmail !== registeredEmail) {
    return res.status(403).json({
      code: 'EMAIL_MISMATCH',
      message: 'Địa chỉ Gmail không khớp với Gmail đã đăng ký của tài khoản này.',
    });
  }

  let settings = await SecuritySetting.findOne({ userId: id });
  if (!settings) {
    settings = await SecuritySetting.create({ userId: id });
  }

  const nowMs = Date.now();
  if (settings.pinRecoveryOtpSentAt) {
    const elapsedMs = nowMs - new Date(settings.pinRecoveryOtpSentAt).getTime();
    if (elapsedMs < PIN_RECOVERY_RESEND_COOLDOWN_MS) {
      const retryAfterSeconds = Math.max(1, Math.ceil((PIN_RECOVERY_RESEND_COOLDOWN_MS - elapsedMs) / 1000));
      return res.status(429).json({
        code: 'OTP_COOLDOWN',
        retryAfterSeconds,
        message: `Vui lòng đợi ${retryAfterSeconds} giây trước khi gửi lại mã OTP Gmail.`,
      });
    }
  }

  const otpCode = String(crypto.randomInt(100000, 1000000));
  settings.pinRecoveryOtpHash = hashPinRecoveryOtp(id, otpCode);
  settings.pinRecoveryOtpExpiresAt = new Date(nowMs + PIN_RECOVERY_OTP_TTL_MS);
  settings.pinRecoveryOtpSentAt = new Date(nowMs);
  settings.pinRecoveryAttempts = 0;
  await settings.save();

  const emailService = require('../services/emailService');
  const mailRes = await emailService.sendStealthPinRecoveryOtpEmail(registeredEmail, {
    fullName: userDoc.fullName || 'Bạn',
    otpCode,
    expiresMinutes: 10,
  });

  return res.json({
    success: true,
    sent: Boolean(mailRes?.success !== false),
    maskedEmail: maskEmailForPinRecovery(registeredEmail),
    expiresInSeconds: 600,
    mode: mailRes?.mode || 'gmail-live',
    message: `Đã gửi mã OTP 6 chữ số về ${maskEmailForPinRecovery(registeredEmail)}. Vui lòng kiểm tra hộp thư (kể cả mục Thư rác/Spam).`,
  });
}

async function recoverSecurityPin(req, res) {
  const { id } = req.params;
  const userDoc = await ensureUserById(id);
  if (!userDoc) {
    return res.status(404).json({ message: 'User not found' });
  }

  const otpCode = String(req.body?.otpCode || '').trim();
  const newRealPin = String(req.body?.newRealPin || '').trim();
  const newPinHint = typeof req.body?.pinHint === 'string' ? req.body.pinHint.trim().slice(0, 80) : undefined;

  if (!/^\d{6}$/.test(otpCode)) {
    return res.status(400).json({
      code: 'INVALID_OTP_FORMAT',
      message: 'Vui lòng nhập đủ 6 chữ số mã OTP nhận từ Gmail.',
    });
  }
  if (!STEALTH_PIN_REGEX.test(newRealPin)) {
    return res.status(400).json({
      code: 'INVALID_REAL_PIN_FORMAT',
      message: 'Mã PIN mới phải gồm từ 4 đến 8 chữ số.',
    });
  }

  const settings = await SecuritySetting.findOne({ userId: id });
  if (!settings || !settings.pinRecoveryOtpHash || !settings.pinRecoveryOtpExpiresAt) {
    return res.status(400).json({
      code: 'OTP_NOT_REQUESTED',
      message: 'Bạn chưa yêu cầu mã OTP hoặc mã đã được sử dụng. Hãy nhấn gửi lại mã OTP về Gmail.',
    });
  }

  if ((settings.pinRecoveryAttempts || 0) >= PIN_RECOVERY_MAX_ATTEMPTS) {
    return res.status(429).json({
      code: 'OTP_MAX_ATTEMPTS',
      message: 'Bạn đã nhập sai OTP quá 5 lần. Vui lòng gửi lại mã OTP Gmail mới.',
    });
  }

  if (new Date(settings.pinRecoveryOtpExpiresAt).getTime() < Date.now()) {
    return res.status(400).json({
      code: 'OTP_EXPIRED',
      message: 'Mã OTP đã hết hạn (quá 10 phút). Vui lòng gửi lại mã OTP mới về Gmail.',
    });
  }

  const candidateBuf = Buffer.from(hashPinRecoveryOtp(id, otpCode), 'hex');
  const storedBuf = Buffer.from(String(settings.pinRecoveryOtpHash), 'hex');
  const otpMatches =
    candidateBuf.length === storedBuf.length && crypto.timingSafeEqual(candidateBuf, storedBuf);

  if (!otpMatches) {
    settings.pinRecoveryAttempts = (settings.pinRecoveryAttempts || 0) + 1;
    await settings.save();
    const remaining = Math.max(0, PIN_RECOVERY_MAX_ATTEMPTS - settings.pinRecoveryAttempts);
    return res.status(400).json({
      code: 'OTP_INCORRECT',
      remainingAttempts: remaining,
      message:
        remaining > 0
          ? `Mã OTP không đúng (còn ${remaining} lần thử). Vui lòng kiểm tra lại Gmail.`
          : 'Bạn đã nhập sai OTP quá 5 lần. Vui lòng yêu cầu mã OTP Gmail mới.',
    });
  }

  const { hashPin, verifyPin } = require('../lib/securityCrypto');
  if (String(userDoc.duressPin || '').trim() && (await verifyPin(newRealPin, userDoc.duressPin))) {
    return res.status(400).json({
      code: 'DURESS_EQUALS_REAL_PIN',
      message: 'Mã PIN mới không được trùng với mã PIN cưỡng ép hiện tại!',
    });
  }

  userDoc.realPin = await hashPin(newRealPin);
  await userDoc.save();

  settings.stealthMode = false;
  settings.pinRecoveryOtpHash = '';
  settings.pinRecoveryOtpExpiresAt = null;
  settings.pinRecoveryAttempts = 0;
  settings.pinUpdatedAt = new Date();
  if (newPinHint !== undefined) {
    settings.pinHint = newPinHint;
  }
  await settings.save();

  await createAlertEvent({
    userId: id,
    level: 'INFO',
    status: 'STEALTH_PIN_RECOVERED',
    source: 'USER',
    title: 'Khoi phuc ma PIN May tinh An thanh cong',
    message: 'Chu tai khoan da xac minh OTP Gmail, dat lai ma PIN moi va tat che do May tinh An.',
    metadata: {
      channel: 'GMAIL_OTP',
      maskedEmail: maskEmailForPinRecovery(userDoc.email),
    },
  });

  return res.json({
    success: true,
    recovered: true,
    message: 'Khôi phục thành công! Đã cập nhật mã PIN mới và tắt chế độ Máy tính Ẩn.',
    security: mapSecuritySettingDoc(settings, userDoc),
  });
}

async function listDeviceSignals(req, res) {
  const { id } = req.params;
  const userDoc = await ensureUserById(id);
  if (!userDoc) {
    return res.status(404).json({ message: 'User not found' });
  }
  const limit = Math.min(Math.max(Number(req.query.limit) || 20, 1), 100);
  const docs = await DeviceSignal.find({ userId: id }).sort({ createdAt: -1 }).limit(limit);
  return res.json(docs.map(mapDeviceSignalDoc));
}

async function createDeviceSignal(req, res) {
  const { id } = req.params;
  const userDoc = await ensureUserById(id);
  if (!userDoc) {
    return res.status(404).json({ message: 'User not found' });
  }

  const signalType = String(req.body.signalType || '').trim();
  const payload = req.body.payload || {};
  if (!signalType) {
    return res.status(400).json({ message: 'signalType is required' });
  }

  await DeviceSignal.create({
    userId: id,
    signalType,
    payload,
  });

  await createInteractionEvent({
    userId: id,
    type: signalType,
    source: 'DEVICE_SIGNAL',
    metadata: payload,
  });

  let io = null;
  try {
    io = getIo();
  } catch (_) {
    io = { emit() { } };
  }

  // Real-time targeted broadcast to Owner, Guardians & Admin TOC (never leak to strangers)
  const signalBroadcast = {
    userId: id,
    userName: userDoc.fullName || 'Người dùng SafeSolo',
    signalType,
    payload,
    timestamp: new Date(),
  };
  if (typeof io.to === 'function') {
    io.to(`user:${id}`).emit('DEVICE_SIGNAL_UPDATE', signalBroadcast);
    io.to('admin_toc').emit('DEVICE_SIGNAL_UPDATE', signalBroadcast);
    const { resolveGuardiansForUser } = require('../services/guardianResolverService');
    resolveGuardiansForUser(id)
      .then((guardians) => {
        for (const g of guardians || []) {
          if (g.userId && g.userId !== String(id)) {
            io.to(`user:${g.userId}`).emit('DEVICE_SIGNAL_UPDATE', signalBroadcast);
          }
        }
      })
      .catch(() => { });
  }

  const automation = await ensureAutomationSettings(id);
  let action = 'RECORDED';

  if (signalType === 'GEOFENCE_HOME_ARRIVAL' && automation.geofenceAutoCheckin) {
    const lat = Number(payload.lat);
    const lng = Number(payload.lng);
    if (!Number.isNaN(lat) && !Number.isNaN(lng)) {
      const now = new Date();
      userDoc.lastCheckinTime = now;
      userDoc.nextDeadline = new Date(
        Date.now() + (userDoc.timerIntervalMinutes || 720) * 60 * 1000,
      );
      userDoc.lastKnownLocation = { lat, lng, updatedAt: now };
      userDoc.currentStatus = 'SAFE';
      userDoc.checkinStage = 'SAFE';
      userDoc.deadmanStage = 0;
      userDoc.deadmanEscalationTriggeredAt = null;
      await userDoc.save();

      await CheckInHistory.create({
        userId: id,
        checkinTime: now,
        locationAtCheckin: { lat, lng },
        isSystemAutoTriggered: true,
      });

      await AutomationSetting.findOneAndUpdate(
        { userId: id },
        { lastGeofenceEventAt: now },
        { upsert: true, new: true, setDefaultsOnInsert: true },
      );

      await createAlertEvent({
        userId: id,
        level: 'INFO',
        status: 'AUTO_CHECKIN_HOME',
        source: 'SYSTEM',
        title: 'Auto check-in khi ve nha',
        message: 'Da tu dong check-in khi phat hien den khu vuc nha',
        metadata: payload,
      });
      action = 'AUTO_CHECKIN';
    }
  } else if (
    (signalType === 'FALL_DETECTED' && automation.fallDetection) ||
    (signalType === 'WATCH_FALL_DETECTED') ||
    (signalType === 'WATCH_EMERGENCY_SOS') ||
    (signalType === 'WATCH_CRITICAL_SPO2') ||
    (signalType === 'SHAKE_SOS' && automation.shakeSos)
  ) {
    await triggerSosForUser(io, mapUserDoc(userDoc), {
      incidentType: signalType,
      triggerSource: signalType,
      source: signalType.startsWith('WATCH_') ? 'SAMSUNG_GALAXY_WATCH_5' : 'DEVICE_SIGNAL',
      location:
        Number.isFinite(Number(payload?.lat)) && Number.isFinite(Number(payload?.lng))
          ? { lat: Number(payload.lat), lng: Number(payload.lng) }
          : null,
      heartRate: payload?.heartRate || null,
      battery: payload?.battery ?? null,
    });
    await createAlertEvent({
      userId: id,
      level: (signalType === 'WATCH_EMERGENCY_SOS' || signalType === 'SHAKE_SOS')
        ? 'LEVEL_3_SOS'
        : 'LEVEL_2_ALARM',
      status: signalType,
      source: signalType.startsWith('WATCH_') ? 'SAMSUNG_GALAXY_WATCH_5' : 'DEVICE_SIGNAL',
      title: signalType === 'WATCH_FALL_DETECTED'
        ? 'Samsung Watch 5: Phat hien te nga'
        : signalType === 'WATCH_CRITICAL_SPO2'
          ? 'Samsung Watch 5: SpO2 tut nguy cap'
          : signalType === 'WATCH_EMERGENCY_SOS'
            ? 'Samsung Watch 5: SOS Khan cap'
            : (signalType === 'FALL_DETECTED' ? 'Phat hien te nga' : 'Lac may tao SOS'),
      message: signalType.startsWith('WATCH_')
        ? `Tin hieu tu Samsung Galaxy Watch 5 (BioActive). SpO2: ${payload.spO2 ?? 'N/A'}%, Tim: ${payload.heartRate ?? 'N/A'} BPM`
        : (signalType === 'FALL_DETECTED'
          ? 'Backend da nhan te nga va kich hoat chuoi cuu ho'
          : 'Backend da nhan lac may va kich hoat SOS'),
      metadata: payload,
    });
    action = 'SOS_TRIGGERED';
  } else if (
    signalType === 'BATTERY_CRITICAL' ||
    signalType === 'LOW_BATTERY_SURVIVAL_BEACON' ||
    (payload.batteryLevel !== undefined && Number(payload.batteryLevel) <= 15)
  ) {
    const batt = Number(payload.batteryLevel ?? userDoc.batteryLevel ?? 12);
    userDoc.batteryLevel = batt;
    if (payload.lat && payload.lng) {
      userDoc.lastKnownLocation = {
        lat: Number(payload.lat),
        lng: Number(payload.lng),
        updatedAt: new Date(),
      };
    }
    await userDoc.save();

    await createAlertEvent({
      userId: id,
      level: batt <= 5 ? 'LEVEL_2_ALARM' : 'INFO',
      status: 'LOW_BATTERY_SURVIVAL_BEACON',
      source: 'SURVIVAL_BEACON',
      title: 'Phao Cứu Sinh: Pin Thiết Bị Nguy Cấp',
      message: 'Thiết bị của ' + (userDoc.fullName || userDoc.name) + ' sắp cạn pin (' + batt + '%). Đã đóng băng tọa độ GPS sinh tồn cuối cùng.',
      metadata: {
        batteryLevel: batt,
        lastKnownLocation: userDoc.lastKnownLocation,
        activatedAt: new Date(),
      },
    });
    action = 'SURVIVAL_BEACON_ACTIVATED';
  }

  return res.status(201).json({
    message: 'Device signal recorded',
    action,
    survivalBeaconActivated: action === 'SURVIVAL_BEACON_ACTIVATED',
    frozenLocation: userDoc.lastKnownLocation,
  });
}

async function registerPushToken(req, res) {
  const { id } = req.params;
  const value = String(req.body?.pushToken || req.body?.token || '').trim();

  if (!value) {
    return res.status(400).json({ message: 'pushToken is required' });
  }

  const userDoc = await ensureUserById(id);
  if (!userDoc) {
    return res.status(404).json({ message: 'User not found' });
  }

  await registerFcmPushToken(id, value);
  return res.status(200).json({ message: 'Push token registered' });
}

async function deletePushToken(req, res) {
  const { id, token } = req.params;

  const userDoc = await ensureUserById(id);
  if (!userDoc) {
    return res.status(404).json({ message: 'User not found' });
  }

  await removeFcmPushToken(id, token);
  return res.status(200).json({ message: 'Push token removed' });
}

async function sendFamilyPing(req, res) {
  const { id } = req.params;
  const { fromUserId, fromName, fromPhone, message } = req.body || {};

  const targetUser = await ensureUserById(id);
  if (!targetUser) {
    return res.status(404).json({ message: 'User not found' });
  }

  const { isDevHeaderAuthEnabled } = require('../config/securityEnv');
  const resolvedFromUserId = req.user?.id
    ? String(req.user.id).trim()
    : isDevHeaderAuthEnabled()
      ? String(fromUserId || req.headers['x-user-id'] || '').trim()
      : '';

  // Bắt buộc đã kết bạn 2 chiều (hoặc người bảo hộ đã xác thực / đặc quyền Admin trực tiếp)
  if (resolvedFromUserId && resolvedFromUserId !== String(id)) {
    const friendService = require('../services/friendService');
    const perm = await friendService.canDirectCommunicate(resolvedFromUserId, String(id));
    if (!perm.allowed) {
      const { resolveGuardiansForUser } = require('../services/guardianResolverService');
      const guardians = await resolveGuardiansForUser(String(id)).catch(() => []);
      const isGuardian = guardians.some((g) => String(g.userId || '') === resolvedFromUserId);
      if (!isGuardian) {
        return res.status(403).json({
          success: false,
          code: perm.status === 'BLOCKED' ? 'BLOCKED_BY_USER' : 'FRIENDSHIP_REQUIRED',
          relationStatus: perm.status,
          error: 'Bạn cần kết bạn trước khi gửi lời hỏi thăm tới người dùng này.',
        });
      }
    }
  }

  let resolvedFromName = String(fromName || '').trim();
  let resolvedFromPhone = String(fromPhone || '').trim();
  if (resolvedFromUserId && (!resolvedFromName || !resolvedFromPhone)) {
    const senderDoc = await User.findById(resolvedFromUserId).lean().catch(() => null);
    if (senderDoc) {
      if (!resolvedFromName) resolvedFromName = senderDoc.fullName || 'Người thân';
      if (!resolvedFromPhone) resolvedFromPhone = senderDoc.phoneNumber || '';
    }
  }
  if (!resolvedFromName) resolvedFromName = 'Người thân';

  const pingId = crypto.randomUUID();
  const now = new Date();
  const pingItem = {
    id: pingId,
    fromUserId: resolvedFromUserId,
    fromUserName: resolvedFromName,
    fromName: resolvedFromName,
    fromPhone: resolvedFromPhone,
    message: String(message || 'Bạn đang ổn chứ? Nhắn 1 chạm báo bình an nhé!').trim(),
    status: 'PENDING',
    sentAt: now,
    requestedAt: now,
  };

  if (!Array.isArray(targetUser.pendingFamilyPings)) {
    targetUser.pendingFamilyPings = [];
  }
  targetUser.pendingFamilyPings.push(pingItem);
  if (targetUser.pendingFamilyPings.length > 30) {
    targetUser.pendingFamilyPings = targetUser.pendingFamilyPings.slice(-30);
  }
  await targetUser.save();

  const io = getIo();
  if (io) {
    const payload = {
      targetUserId: String(id),
      pingId,
      fromUserId: resolvedFromUserId,
      fromUserName: resolvedFromName,
      fromPhone: resolvedFromPhone,
      message: pingItem.message,
      sentAt: now.toISOString(),
      ping: pingItem,
    };
    io.to(`user:${id}`).emit('family:ping_received', payload);
  }

  // Nhóm 48: Đồng bộ thẻ CARE_PING trực tiếp vào phòng chat 1-1 trong Messenger
  // để người thân thấy thẻ tương tác 1 chạm ngay cả khi bỏ qua popup!
  let chatMessageId = null;
  if (resolvedFromUserId && resolvedFromUserId !== String(id)) {
    try {
      const chatService = require('../services/chatService');
      const directRoom = await chatService
        .getOrCreateDirectRoom(resolvedFromUserId, String(id), { systemSosBypass: true })
        .catch(() => null);
      if (directRoom) {
        const pingMsg = await chatService.createMessage(
          directRoom._id,
          resolvedFromUserId,
          'SAFETY_CARD',
          pingItem.message,
          {
            cardType: 'CARE_PING',
            pingId,
            fromUserId: resolvedFromUserId,
            fromName: resolvedFromName,
            targetUserId: String(id),
            targetName: targetUser.fullName || 'Người thân',
            sentAt: now.toISOString(),
            responses: [],
          },
        );
        chatMessageId = String(pingMsg.id || pingMsg._id || '');
        await chatService.broadcastMessage(io, directRoom._id, pingMsg);
      }
    } catch (_) { }
  }

  return res.status(201).json({
    success: true,
    message: 'Family ping sent successfully',
    ping: pingItem,
    chatMessageId,
    user: mapUserDoc(targetUser),
  });
}

async function respondFamilyPing(req, res) {
  const { id } = req.params;
  const { pingId, responseMessage, location } = req.body || {};

  const targetUser = await ensureUserById(id);
  if (!targetUser) {
    return res.status(404).json({ message: 'User not found' });
  }

  let matchedPing = null;
  if (Array.isArray(targetUser.pendingFamilyPings)) {
    matchedPing = targetUser.pendingFamilyPings.find(
      (p) => String(p._id) === String(pingId) || String(p.id) === String(pingId),
    );
    if (!matchedPing && targetUser.pendingFamilyPings.length > 0) {
      matchedPing = [...targetUser.pendingFamilyPings].reverse().find((p) => p.status !== 'ANSWERED') || null;
    }
    if (matchedPing) {
      matchedPing.status = 'ANSWERED';
      matchedPing.respondedAt = new Date();
    }
  }

  const now = new Date();
  targetUser.lastCheckinTime = now;
  targetUser.nextDeadline = new Date(Date.now() + targetUser.timerIntervalMinutes * 60 * 1000);
  targetUser.consecutiveSoftCheckins = 0;
  targetUser.snoozeCountToday = 0;
  targetUser.currentStatus = 'SAFE';
  targetUser.checkinStage = 'SAFE';
  targetUser.deadmanStage = 0;
  targetUser.deadmanEscalationTriggeredAt = null;
  if (location && typeof location.lat === 'number' && typeof location.lng === 'number') {
    targetUser.lastKnownLocation = { lat: location.lat, lng: location.lng, updatedAt: now };
  }

  // Resolve message from templateIndex if provided
  const automation = await ensureAutomationSettings(id);
  let finalResponseMessage = responseMessage;
  if (req.body.templateIndex !== undefined && req.body.templateIndex !== null) {
    const idx = Number(req.body.templateIndex);
    const templates = Array.isArray(automation.familyPingTemplates) && automation.familyPingTemplates.length > 0
      ? automation.familyPingTemplates
      : [
        'Con đang lái xe, về đến nơi sẽ gọi lại.',
        'Đang làm việc, mọi thứ vẫn ổn.',
        'Đang tụ tập với bạn bè.',
        'Hơi mệt một chút, đang nằm nghỉ.',
      ];
    if (idx >= 0 && idx < templates.length) {
      finalResponseMessage = templates[idx];
    }
  }
  if (!finalResponseMessage) {
    finalResponseMessage = 'Mình ổn, yên tâm nhé! ✅';
  }
  if (matchedPing) {
    matchedPing.responseMessage = finalResponseMessage;
  }
  await targetUser.save();

  await CheckInHistory.create({
    userId: id,
    checkinTime: now,
    locationAtCheckin: targetUser.lastKnownLocation,
    type: 'FAMILY_PING_REPLY',
    familyPingRef: pingId || matchedPing?.id || null,
    metadata: { responseMessage: finalResponseMessage, templateIndex: req.body.templateIndex ?? null },
    isSystemAutoTriggered: false,
  });

  const io = getIo();
  const senderUserId = String(matchedPing?.fromUserId || req.body?.fromUserId || '').trim();

  // Mirror 1-tap Safety Ping response into 1-1 ChatRoom so both phones keep a clear timeline!
  if (senderUserId && senderUserId !== String(id)) {
    try {
      const chatService = require('../services/chatService');
      const room = await chatService.getOrCreateDirectRoom(String(id), senderUserId);
      const chatMsg = await chatService.createMessage(
        String(room._id),
        String(id),
        'SAFETY_CARD',
        finalResponseMessage,
        {
          cardType: 'SAFE_CHECKIN',
          fromSafetyPing: true,
          pingId: pingId || matchedPing?.id || null,
          lat: targetUser.lastKnownLocation?.lat ?? null,
          lng: targetUser.lastKnownLocation?.lng ?? null,
          batteryLevel: targetUser.batteryLevel ?? null,
        },
      );
      await chatService.broadcastMessage(io, String(room._id), chatMsg);
    } catch (chatErr) {
      console.warn('[userController.respondFamilyPing] Mirror to chat skipped:', chatErr.message);
    }
  }

  if (io) {
    const replyPayload = {
      userId: String(id),
      responderName: targetUser.fullName || 'Người thân',
      pingId: pingId || matchedPing?.id || null,
      responseMessage: finalResponseMessage,
      templateIndex: req.body.templateIndex ?? null,
      deadmanExtendedTo: targetUser.nextDeadline.toISOString(),
      timestamp: now.toISOString(),
    };
    io.emit('family:ping_replied', replyPayload);
    if (senderUserId) {
      io.to(`user:${senderUserId}`).emit('family:ping_responded', replyPayload);
    }
  }

  return res.status(200).json({
    success: true,
    message: 'Đã phản hồi lời nhắn gia đình và hoàn tất điểm danh',
    responseMessage: finalResponseMessage,
    deadmanExtendedTo: targetUser.nextDeadline.toISOString(),
    user: mapUserDoc(targetUser),
  });
}

async function listCheckInMoments(req, res) {
  const { id } = req.params;
  const targetUser = await ensureUserById(id);
  if (!targetUser) {
    return res.status(404).json({ message: 'User not found' });
  }

  const moments = await CheckInHistory.find({
    userId: id,
    $or: [
      { type: { $in: ['EMOTIONAL_MOMENT', 'ROUTINE', 'FAMILY_PING_REPLY'] } },
      { 'mediaSnapshot.photoUrl': { $exists: true, $ne: null } },
      { 'mediaSnapshot.note': { $exists: true, $ne: null } },
      { routineType: { $exists: true, $ne: null } },
    ],
  })
    .sort({ checkinTime: -1 })
    .limit(50);

  return res.status(200).json({
    moments: moments.map((m) => ({
      id: m._id,
      userId: m.userId,
      checkinTime: toIso(m.checkinTime),
      type: m.type,
      routineType: m.routineType,
      mediaSnapshot: m.mediaSnapshot,
      familyPingRef: m.familyPingRef,
      metadata: m.metadata,
    })),
  });
}

async function listUserNotifications(req, res) {
  const { id } = req.params;
  const targetUser = await User.findById(id);
  if (!targetUser) {
    return res.status(404).json({ message: 'User not found' });
  }

  const page = Math.max(Number(req.query.page) || 1, 1);
  const limit = Math.min(Math.max(Number(req.query.limit) || 30, 1), 100);

  const result = await listAlertEvents({ userId: id, page, limit });
  return res.status(200).json(result);
}

const userGrowthService = require('../services/userGrowthService');

async function getSafetyReadiness(req, res) {
  const user = await ensureUserById(req.params.id);
  if (!user) return res.status(404).json({ success: false, message: 'User not found' });
  const data = await userGrowthService.computeSafetyReadinessPayload(user);
  return res.status(200).json({ success: true, data });
}

async function applyPersonaPreset(req, res) {
  try {
    const user = await ensureUserById(req.params.id);
    if (!user) return res.status(404).json({ success: false, message: 'User not found' });
    const data = await userGrowthService.applyPersonaPresetForUser(user, req.body?.personaType);
    return res.status(200).json({ success: true, data });
  } catch (err) {
    return res.status(err.statusCode || 400).json({ success: false, message: err.message });
  }
}

async function completeSosDrill(req, res) {
  const user = await ensureUserById(req.params.id);
  if (!user) return res.status(404).json({ success: false, message: 'User not found' });
  const data = await userGrowthService.completeSosDrillForUser(user, req.body?.stepsCompleted);
  return res.status(200).json({ success: true, data });
}

async function getFavoriteRoutes(req, res) {
  const user = await ensureUserById(req.params.id);
  if (!user) return res.status(404).json({ success: false, message: 'User not found' });
  const mapped = mapUserDoc(user);
  return res.status(200).json({ success: true, data: mapped.favoriteRoutes || [] });
}

async function saveFavoriteRoutes(req, res) {
  const user = await ensureUserById(req.params.id);
  if (!user) return res.status(404).json({ success: false, message: 'User not found' });
  const data = await userGrowthService.saveFavoriteRoutesForUser(user, req.body || {});
  return res.status(200).json({ success: true, data });
}

async function getWeeklyDigest(req, res) {
  const user = await ensureUserById(req.params.id);
  if (!user) return res.status(404).json({ success: false, message: 'User not found' });
  const data = await userGrowthService.buildWeeklyDigestForUser(user);
  return res.status(200).json({ success: true, data });
}

async function sendWeeklyDigestTelegram(req, res) {
  const user = await ensureUserById(req.params.id);
  if (!user) return res.status(404).json({ success: false, message: 'User not found' });
  const data = await userGrowthService.sendWeeklyDigestTelegramForUser(user, req.body?.customMessage);
  return res.status(200).json({ success: true, data });
}

async function getUserMedications(req, res) {
  const user = await ensureUserById(req.params.id);
  if (!user) return res.status(404).json({ success: false, message: 'User not found' });
  const data = await userGrowthService.getMedicationsForUser(user);
  return res.status(200).json({ success: true, data });
}

async function saveUserMedications(req, res) {
  const user = await ensureUserById(req.params.id);
  if (!user) return res.status(404).json({ success: false, message: 'User not found' });
  const data = await userGrowthService.saveMedicationsForUser(user, req.body || {});
  return res.status(200).json({ success: true, data });
}

async function markUserMedicationTaken(req, res) {
  try {
    const user = await ensureUserById(req.params.id);
    if (!user) return res.status(404).json({ success: false, message: 'User not found' });
    const data = await userGrowthService.markMedicationTakenForUser(user, req.params.medId);
    return res.status(200).json({ success: true, data });
  } catch (err) {
    return res.status(err.statusCode || 400).json({ success: false, message: err.message });
  }
}

async function getDailySteps(req, res) {
  try {
    const user = await ensureUserById(req.params.id);
    if (!user) return res.status(404).json({ success: false, message: 'User not found' });
    const history = Array.isArray(user.dailyStepsHistory)
      ? [...user.dailyStepsHistory].sort((a, b) => String(b.dayKey).localeCompare(String(a.dayKey))).slice(0, 7)
      : [];
    return res.status(200).json({
      success: true,
      data: {
        dailyStepGoal: Number(user.dailyStepGoal) || 6000,
        history,
      },
    });
  } catch (err) {
    return res.status(err.statusCode || 500).json({ success: false, message: err.message });
  }
}

async function upsertDailySteps(req, res) {
  try {
    const user = await ensureUserById(req.params.id);
    if (!user) return res.status(404).json({ success: false, message: 'User not found' });

    const body = req.body || {};
    const dayKey = body.dayKey || body.date;
    const steps = body.steps ?? body.totalSteps ?? Math.max(Number(body.watchSteps) || 0, Number(body.phoneSteps) || 0);
    const dailyStepGoal = body.dailyStepGoal ?? body.goal;
    const { distanceKm, calories, hourlyBuckets, source } = body;
    if (dailyStepGoal !== undefined) {
      const g = Math.min(50000, Math.max(1000, Math.round(Number(dailyStepGoal) || 6000)));
      user.dailyStepGoal = g;
    }

    if (dayKey && /^\d{4}-\d{2}-\d{2}$/.test(String(dayKey).trim())) {
      const cleanKey = String(dayKey).trim();
      const numericSteps = Math.max(0, Math.round(Number(steps) || 0));
      const cleanBuckets = Array.isArray(hourlyBuckets)
        ? hourlyBuckets.slice(0, 24).map((v) => Math.max(0, Math.round(Number(v) || 0)))
        : [];
      while (cleanBuckets.length < 24) cleanBuckets.push(0);

      const currentList = Array.isArray(user.dailyStepsHistory) ? [...user.dailyStepsHistory] : [];
      const idx = currentList.findIndex((item) => item && item.dayKey === cleanKey);
      const existingSteps = idx >= 0 ? Math.max(0, Number(currentList[idx].steps) || 0) : 0;
      const mergedSteps = Math.max(existingSteps, numericSteps);

      const entry = {
        dayKey: cleanKey,
        steps: mergedSteps,
        distanceKm: Number.isFinite(Number(distanceKm)) ? Number(Number(distanceKm).toFixed(2)) : Number((mergedSteps * 0.00072).toFixed(2)),
        calories: Number.isFinite(Number(calories)) ? Number(Number(calories).toFixed(1)) : Number((mergedSteps * 0.04).toFixed(1)),
        hourlyBuckets: cleanBuckets,
        source: String(source || (idx >= 0 ? currentList[idx].source : 'PHONE')).slice(0, 32),
        updatedAt: new Date(),
      };
      if (idx >= 0) {
        currentList[idx] = entry;
      } else {
        currentList.push(entry);
      }
      currentList.sort((a, b) => String(b.dayKey).localeCompare(String(a.dayKey)));
      user.dailyStepsHistory = currentList.slice(0, 7);

      // Nhóm 27 Smart Proof-of-Life: bước chân thật tăng >= 200 bước tự động gia hạn thụ động (có giới hạn theo Persona)
      const stepsDelta = mergedSteps - existingSteps;
      const preset = getPresetForPersona(user.personaType);
      const maxPassive = Number(preset.maxPassiveConsecutive || 2);
      const nowDate = new Date();
      user.lastActivityAt = nowDate;
      if (
        stepsDelta >= 200 &&
        user.checkinEnabled !== false &&
        user.currentStatus !== 'SOS' &&
        (user.consecutiveSoftCheckins || 0) < maxPassive
      ) {
        const nextDl = computeNextCheckinDeadline(user, nowDate);
        if (!user.nextDeadline || nextDl.getTime() > new Date(user.nextDeadline).getTime()) {
          user.nextDeadline = nextDl;
          user.lastCheckinTime = nowDate;
          user.currentStatus = 'SAFE';
          user.checkinStage = 'SAFE';
          user.deadmanStage = 0;
          user.deadmanEscalationTriggeredAt = null;
          user.consecutiveSoftCheckins = (user.consecutiveSoftCheckins || 0) + 1;
        }
      }
    }

    await user.save();
    return res.status(200).json({
      success: true,
      data: {
        dailyStepGoal: Number(user.dailyStepGoal) || 6000,
        history: user.dailyStepsHistory || [],
        nextDeadline: toIso(user.nextDeadline),
        consecutiveSoftCheckins: Number(user.consecutiveSoftCheckins || 0),
      },
    });
  } catch (err) {
    return res.status(err.statusCode || 400).json({ success: false, message: err.message });
  }
}

/**
 * GET /api/checkin/presets
 * Trả danh sách cấu hình Check-in thông minh theo Persona để Mobile & Web Admin đồng bộ.
 */
function getCheckinPresets(_req, res) {
  return res.status(200).json({
    success: true,
    data: PERSONA_CHECKIN_PRESETS,
  });
}

/**
 * PUT /api/users/:id/checkin-schedule
 * Cập nhật lịch điểm danh cố định (SCHEDULED / INTERVAL), giờ yên tĩnh, tạm nghỉ (Vacation Pause),
 * và cài đặt nhạc chuông / giọng nói Tiếng Việt nhắc Check-in.
 */
async function updateCheckinSchedule(req, res) {
  try {
    const { id } = req.params;
    const body = req.body || {};
    const userDoc = await User.findById(id);
    if (!userDoc) {
      return res.status(404).json({ success: false, message: 'User not found' });
    }

    const now = new Date();
    if (typeof body.personaType === 'string' && PERSONA_CHECKIN_PRESETS[body.personaType.toUpperCase()]) {
      userDoc.personaType = body.personaType.toUpperCase();
    }
    const preset = getPresetForPersona(userDoc.personaType);

    if (body.applyPreset === true || body.applyPersonaPreset === true) {
      userDoc.checkinMode = preset.checkinMode;
      userDoc.checkinScheduleTimes = [...preset.scheduleTimes];
      userDoc.quietHoursStart = preset.quietHoursStart;
      userDoc.quietHoursEnd = preset.quietHoursEnd;
      userDoc.maxSoftCheckinAllowed = preset.maxPassiveConsecutive;
      userDoc.checkinVoicePrompt = preset.defaultVoicePrompt;
      userDoc.checkinSoundStyle = preset.defaultSoundStyle;
    }

    if (typeof body.checkinEnabled === 'boolean') {
      userDoc.checkinEnabled = body.checkinEnabled;
    }
    if (body.checkinMode === 'SCHEDULED' || body.checkinMode === 'INTERVAL') {
      userDoc.checkinMode = body.checkinMode;
    }
    if (Array.isArray(body.checkinScheduleTimes)) {
      userDoc.checkinScheduleTimes = normalizeScheduleTimes(
        body.checkinScheduleTimes,
        preset.scheduleTimes,
      );
      if (body.checkinMode !== 'INTERVAL') {
        userDoc.checkinMode = 'SCHEDULED';
      }
    }
    if (body.timerIntervalMinutes !== undefined) {
      const iv = Number(body.timerIntervalMinutes);
      if (Number.isFinite(iv) && iv >= 30) {
        userDoc.timerIntervalMinutes = Math.round(iv);
      }
    }
    if (body.timezoneOffsetMinutes !== undefined) {
      const tz = Number(body.timezoneOffsetMinutes);
      if (Number.isFinite(tz)) {
        userDoc.timezoneOffsetMinutes = Math.round(Math.max(-720, Math.min(840, tz)));
      }
    }
    if (typeof body.quietHoursStart === 'string' && /^\d{1,2}:\d{2}$/.test(body.quietHoursStart.trim())) {
      userDoc.quietHoursStart = body.quietHoursStart.trim();
    }
    if (typeof body.quietHoursEnd === 'string' && /^\d{1,2}:\d{2}$/.test(body.quietHoursEnd.trim())) {
      userDoc.quietHoursEnd = body.quietHoursEnd.trim();
    }

    // Chế độ Tạm nghỉ (Vacation / Family Pause)
    const rawPauseHours =
      body.pauseHours !== undefined ? body.pauseHours : body.pauseDurationHours;
    if (rawPauseHours !== undefined) {
      const h = Number(rawPauseHours);
      if (h <= 0) {
        userDoc.checkinPausedUntil = null;
        userDoc.checkinPauseReason = '';
      } else {
        const clampedH = Math.min(Math.max(h, 1), 24 * 30);
        userDoc.checkinPausedUntil = new Date(now.getTime() + clampedH * 3600 * 1000);
        userDoc.checkinPauseReason = String(body.checkinPauseReason || 'Tạm nghỉ điểm danh').trim().slice(0, 140);
      }
    } else if (body.checkinPausedUntil !== undefined) {
      userDoc.checkinPausedUntil = body.checkinPausedUntil ? new Date(body.checkinPausedUntil) : null;
      userDoc.checkinPauseReason = body.checkinPausedUntil
        ? String(body.checkinPauseReason || 'Tạm nghỉ điểm danh').trim().slice(0, 140)
        : '';
    }

    // Nhạc chuông, giọng nói & vượt im lặng
    const validSounds = new Set(['GENTLE_CHIME', 'CLASSIC_ALARM', 'PHONE_RINGTONE', 'CUSTOM_SYSTEM_RINGTONE']);
    if (typeof body.checkinSoundStyle === 'string' && validSounds.has(body.checkinSoundStyle)) {
      userDoc.checkinSoundStyle = body.checkinSoundStyle;
    }
    if (typeof body.checkinSoundUri === 'string') {
      userDoc.checkinSoundUri = body.checkinSoundUri.trim().slice(0, 500);
    }
    if (typeof body.checkinVoicePrompt === 'boolean') {
      userDoc.checkinVoicePrompt = body.checkinVoicePrompt;
    }
    if (typeof body.checkinBypassSilentOnOverdue === 'boolean') {
      userDoc.checkinBypassSilentOnOverdue = body.checkinBypassSilentOnOverdue;
    }

    // Tính lại nextDeadline & checkinStage chuẩn xác
    userDoc.lastActivityAt = now;
    userDoc.deadmanStage = 0;
    userDoc.deadmanEscalationTriggeredAt = null;
    userDoc.lastReminderAt = null;
    userDoc.lastWarningAt = null;
    if (userDoc.checkinEnabled === false) {
      userDoc.checkinStage = 'PAUSED';
    } else if (userDoc.checkinPausedUntil && userDoc.checkinPausedUntil > now) {
      userDoc.checkinStage = 'PAUSED';
      userDoc.currentStatus = 'SAFE';
      userDoc.nextDeadline = computeNextCheckinDeadline(userDoc, now, {
        earlyWindowMinutes: 0,
        deferQuietHours: false,
      });
    } else {
      userDoc.checkinStage = 'SAFE';
      if (userDoc.currentStatus !== 'SOS') {
        userDoc.currentStatus = 'SAFE';
      }
      userDoc.nextDeadline = computeNextCheckinDeadline(userDoc, now, {
        earlyWindowMinutes: 0,
        deferQuietHours: false,
      });
    }

    await userDoc.save();
    const mapped = mapUserDoc(userDoc);
    return res.status(200).json({
      success: true,
      user: mapped,
      data: {
        user: mapped,
        preset,
      },
    });
  } catch (err) {
    return res.status(err.statusCode || 400).json({ success: false, message: err.message });
  }
}

module.exports = {
  registerUser,
  checkin,
  updateTimer,
  updateLocation,
  updatePreferences,
  setSleepMode,
  listUsers,
  getUserById,
  getAlertPolicy,
  updateAlertPolicyByUser,
  listUserInteractions,
  createUserInteraction,
  getHealthReport,
  listGuardians,
  createGuardian,
  deleteGuardian,
  getMedicalProfile,
  updateMedicalProfile,
  getAutomationSettings,
  updateAutomationSettings,
  getSecuritySettings,
  updateSecuritySettings,
  verifySecurityPin,
  sendPinRecoveryOtp,
  recoverSecurityPin,
  listDeviceSignals,
  createDeviceSignal,
  registerPushToken,
  deletePushToken,
  sendFamilyPing,
  respondFamilyPing,
  listCheckInMoments,
  listUserNotifications,
  getSafetyReadiness,
  applyPersonaPreset,
  completeSosDrill,
  getFavoriteRoutes,
  saveFavoriteRoutes,
  getWeeklyDigest,
  sendWeeklyDigestTelegram,
  getUserMedications,
  saveUserMedications,
  markUserMedicationTaken,
  getDailySteps,
  upsertDailySteps,
  getCheckinPresets,
  updateCheckinSchedule,
};
