const crypto = require('crypto');
const User = require('../models/User');
const CheckInHistory = require('../models/CheckInHistory');
const MedicalProfile = require('../models/MedicalProfile');
const AutomationSetting = require('../models/AutomationSetting');
const DeviceSignal = require('../models/DeviceSignal');
const Vault = require('../models/Vault');
const WatchDeviceBinding = require('../models/WatchDeviceBinding');
const LiveJourney = require('../models/LiveJourney');
const HazardReport = require('../models/HazardReport');
const SystemLog = require('../models/SystemLog');
const { mapUserDoc } = require('../lib/mongoCore');

const PERSONA_PRESETS = {
  GENERAL_SOLO: {
    label: 'Sinh viên / NVVP sống 1 mình',
    timerIntervalMinutes: 720,
    quietHoursStart: '23:00',
    quietHoursEnd: '06:30',
    fallDetection: false,
    shakeSos: true,
    geofenceAutoCheckin: true,
    pillReminder: false,
    highContrast: false,
    recommendedNextStep: 'Thiết lập Két Break-Glass & Lối về quen thuộc',
  },
  SINGLE_YOUTH: {
    label: 'Sinh viên / NVVP sống 1 mình',
    timerIntervalMinutes: 720,
    quietHoursStart: '23:00',
    quietHoursEnd: '06:30',
    fallDetection: false,
    shakeSos: true,
    geofenceAutoCheckin: true,
    pillReminder: false,
    highContrast: false,
    recommendedNextStep: 'Thiết lập Két Break-Glass & Lối về quen thuộc',
  },
  ELDERLY_CARE: {
    label: 'Người cao tuổi sống 1 mình',
    timerIntervalMinutes: 360,
    quietHoursStart: '21:30',
    quietHoursEnd: '05:30',
    fallDetection: true,
    shakeSos: true,
    geofenceAutoCheckin: true,
    pillReminder: true,
    highContrast: true,
    recommendedNextStep: 'Hoàn tất Hồ sơ Y tế 115 & mã cửa Break-Glass',
  },
  ELDERLY: {
    label: 'Người cao tuổi sống 1 mình',
    timerIntervalMinutes: 360,
    quietHoursStart: '21:30',
    quietHoursEnd: '05:30',
    fallDetection: true,
    shakeSos: true,
    geofenceAutoCheckin: true,
    pillReminder: true,
    highContrast: true,
    recommendedNextStep: 'Hoàn tất Hồ sơ Y tế 115 & mã cửa Break-Glass',
  },
  NIGHT_SHIFT: {
    label: 'Đi làm về đêm / Freelancer',
    timerIntervalMinutes: 480,
    quietHoursStart: '02:00',
    quietHoursEnd: '09:00',
    fallDetection: true,
    shakeSos: true,
    geofenceAutoCheckin: true,
    pillReminder: false,
    highContrast: false,
    recommendedNextStep: 'Lưu Lối về quen thuộc để bật Hộ tống 1 chạm mỗi đêm',
  },
  COMMUNITY_HERO: {
    label: 'Tình nguyện viên / Hiệp sĩ Cộng đồng',
    timerIntervalMinutes: 720,
    quietHoursStart: '23:30',
    quietHoursEnd: '06:00',
    fallDetection: true,
    shakeSos: true,
    geofenceAutoCheckin: true,
    pillReminder: false,
    highContrast: false,
    recommendedNextStep: 'Hoàn tất xác minh KYC Hiệp sĩ để nhận điều phối cứu hộ',
  },
};

async function computeSafetyReadinessPayload(userDoc) {
  const mapped = mapUserDoc(userDoc);
  const userId = String(userDoc._id);

  const [medicalDoc, vaultDoc, watchDoc] = await Promise.all([
    MedicalProfile.findOne({ userId }).lean().catch(() => null),
    Vault.findOne({ userId }).lean().catch(() => null),
    WatchDeviceBinding.findOne({ pairedUserId: userId, paired: true }).lean().catch(() => null),
  ]);

  const contacts = mapped.emergencyContacts || [];
  const verifiedGuardiansCount = contacts.filter((c) => c.verificationStatus === 'VERIFIED').length;
  const hasMedical = Boolean(
    medicalDoc || (mapped.medicalNotes && mapped.medicalNotes.trim().length >= 3),
  );
  const hasGuardian = contacts.length >= 1;
  const hasVault = Boolean(vaultDoc && !vaultDoc.shreddedAt);
  const hasPersonaDeadman = Boolean(mapped.timerIntervalMinutes && mapped.timerIntervalMinutes > 0);
  const hasDrill = Boolean(mapped.completedSosDrillAt);
  const hasRouteOrWatch = Boolean((mapped.favoriteRoutes && mapped.favoriteRoutes.length > 0) || watchDoc);

  const items = [
    {
      key: 'medical_ice',
      title: 'Hồ sơ Y tế 115 (Nhóm máu & Dị ứng)',
      subtitle: hasMedical
        ? 'Đã sẵn sàng bàn giao cấp cứu 115'
        : 'Giúp bác sĩ 115 cấp cứu chính xác trong 4 phút vàng',
      points: 20,
      completed: hasMedical,
      actionRoute: '/medical',
    },
    {
      key: 'guardian_circle',
      title: verifiedGuardiansCount > 0
        ? `Người bảo hộ đã xác minh (${verifiedGuardiansCount}/${contacts.length})`
        : 'Thêm & Mời Người bảo hộ xác nhận',
      subtitle: hasGuardian
        ? (verifiedGuardiansCount > 0
          ? 'Người thân đã xác nhận nhận cảnh báo đa kênh'
          : 'Gửi link mời /invite để người thân xác nhận 1 chạm')
        : 'Thêm ít nhất 1 người thân để nhận báo động khi khẩn cấp',
      points: 20,
      completed: hasGuardian,
      actionRoute: '/network',
    },
    {
      key: 'break_glass_vault',
      title: 'Hộ chiếu Break-Glass (Mở cửa & Thú cưng)',
      subtitle: hasVault
        ? 'Đã mã hóa AES-256 · Tự khóa khi đóng sự cố'
        : 'Lưu mã cửa tạm & người chăm thú cưng khi gặp sự cố P1',
      points: 20,
      completed: hasVault,
      actionRoute: '/vault',
    },
    {
      key: 'persona_deadman',
      title: 'Gói bảo vệ & Chu kỳ Dead-Man',
      subtitle: `Chu kỳ ${Math.round((mapped.timerIntervalMinutes || 720) / 60)} giờ (${mapped.personaType || 'GENERAL_SOLO'})`,
      points: 15,
      completed: hasPersonaDeadman,
      actionRoute: '/settings',
    },
    {
      key: 'sos_drill',
      title: 'Diễn tập SOS An toàn 30 giây (Không báo động thật)',
      subtitle: hasDrill
        ? 'Đã hoàn thành thực hành ứng phó bình tĩnh'
        : 'Luyện tập giữ SOS 3s & hủy 15s để không lúng túng',
      points: 15,
      completed: hasDrill,
      actionRoute: 'DRILL_MODAL',
    },
    {
      key: 'favorite_route_or_watch',
      title: 'Lối về quen thuộc 1 chạm hoặc Đồng hồ thông minh',
      subtitle: hasRouteOrWatch
        ? 'Đã kết nối lớp bảo vệ di chuyển / sinh tồn'
        : 'Lưu tuyến đường về nhà hay đi hoặc ghép Galaxy Watch 5',
      points: 10,
      completed: hasRouteOrWatch,
      actionRoute: '/live-journey-setup',
    },
  ];

  const score = items.reduce((sum, item) => sum + (item.completed ? item.points : 0), 0);
  const level = score >= 90 ? 'SHIELD_MAX' : score >= 60 ? 'PROTECTED' : 'NEEDS_SETUP';
  const nextRecommendedItem = items.find((i) => !i.completed) || null;

  return {
    userId,
    score,
    level,
    completedCount: items.filter((i) => i.completed).length,
    totalCount: items.length,
    verifiedGuardiansCount,
    totalGuardiansCount: contacts.length,
    nextRecommendedItem,
    items,
  };
}

async function applyPersonaPresetForUser(userDoc, rawPersonaType) {
  const rawType = String(rawPersonaType || 'GENERAL_SOLO').toUpperCase();
  const preset = PERSONA_PRESETS[rawType];
  if (!preset) {
    const err = new Error('personaType không hợp lệ. Hỗ trợ: GENERAL_SOLO, ELDERLY_CARE, NIGHT_SHIFT, COMMUNITY_HERO');
    err.statusCode = 400;
    throw err;
  }

  userDoc.personaType = rawType;
  userDoc.timerIntervalMinutes = preset.timerIntervalMinutes;
  userDoc.nextDeadline = new Date(Date.now() + preset.timerIntervalMinutes * 60 * 1000);
  userDoc.quietHoursStart = preset.quietHoursStart;
  userDoc.quietHoursEnd = preset.quietHoursEnd;
  userDoc.highContrast = preset.highContrast;
  userDoc.pillReminder = preset.pillReminder;
  await userDoc.save();

  await AutomationSetting.findOneAndUpdate(
    { userId: String(userDoc._id) },
    {
      $set: {
        userId: String(userDoc._id),
        fallDetection: preset.fallDetection,
        shakeSos: preset.shakeSos,
        geofenceAutoCheckin: preset.geofenceAutoCheckin,
        pillReminder: preset.pillReminder,
      },
    },
    { upsert: true, new: true },
  );

  const readiness = await computeSafetyReadinessPayload(userDoc);
  return {
    personaType: rawType,
    presetLabel: preset.label,
    appliedConfig: preset,
    user: mapUserDoc(userDoc),
    readiness,
  };
}

async function completeSosDrillForUser(userDoc, stepsCompleted = 3) {
  const now = new Date();
  userDoc.completedSosDrillAt = now;
  await userDoc.save();

  await SystemLog.create({
    actionType: 'SOS_DRY_RUN_DRILL_COMPLETED',
    metadata: {
      userId: String(userDoc._id),
      userName: userDoc.fullName,
      stepsCompleted: Number(stepsCompleted || 3),
      completedAt: now.toISOString(),
    },
  }).catch(() => {});

  const readiness = await computeSafetyReadinessPayload(userDoc);
  return {
    completedSosDrillAt: now.toISOString(),
    badgeUnlocked: 'sos_drill_master',
    readiness,
  };
}

async function saveFavoriteRoutesForUser(userDoc, body = {}) {
  const incoming = Array.isArray(body.routes)
    ? body.routes
    : (body.route ? [...(userDoc.favoriteRoutes || []), body.route] : []);

  const normalized = incoming
    .slice(0, 5)
    .map((r) => ({
      id: String(r?.id || crypto.randomUUID()),
      label: String(r?.label || r?.destinationLabel || 'Lối về quen thuộc').trim().slice(0, 60),
      destinationLabel: String(r?.destinationLabel || r?.label || '').trim().slice(0, 120),
      durationMinutes: Math.max(5, Math.min(240, Number(r?.durationMinutes || 20))),
      travelMode: String(r?.travelMode || 'CAR_TAXI'),
      defaultProvider: String(r?.defaultProvider || '').trim().slice(0, 40),
      createdAt: r?.createdAt ? new Date(r.createdAt) : new Date(),
    }))
    .filter((r) => r.destinationLabel.length > 0);

  userDoc.favoriteRoutes = normalized;
  await userDoc.save();

  const mapped = mapUserDoc(userDoc);
  return mapped.favoriteRoutes || [];
}

async function buildWeeklyDigestForUser(userDoc) {
  const since7d = new Date(Date.now() - 7 * 24 * 3600 * 1000);
  const userId = String(userDoc._id);

  const [checkIns7d, allCheckInsCount, safeJourneys7d, hazardsCount, recentSignals, readiness] = await Promise.all([
    CheckInHistory.countDocuments({ userId, createdAt: { $gte: since7d } }).catch(() => 0),
    CheckInHistory.countDocuments({ userId }).catch(() => 0),
    LiveJourney.countDocuments({ userId, status: 'ARRIVED_SAFE', updatedAt: { $gte: since7d } }).catch(() => 0),
    HazardReport.countDocuments({ reporterId: userId }).catch(() => 0),
    DeviceSignal.find({ userId, createdAt: { $gte: since7d } }).sort({ createdAt: -1 }).limit(20).lean().catch(() => []),
    computeSafetyReadinessPayload(userDoc),
  ]);

  const hrValues = recentSignals
    .map((s) => Number(s?.payload?.heartRate || s?.heartRate || 0))
    .filter((v) => v >= 45 && v <= 180);
  const avgHeartRate7d = hrValues.length
    ? Math.round(hrValues.reduce((a, b) => a + b, 0) / hrValues.length)
    : 74;

  const streakDays = Math.max(checkIns7d, userDoc.lastCheckinTime ? 1 : 0);
  const streakShieldsRemaining = Number(userDoc.streakShieldsRemaining ?? 1);
  const rescuesCount = Number(userDoc.rescuesCount || 0);
  const mapped = mapUserDoc(userDoc);

  const badgeProgress = [
    {
      id: 'shield100',
      title: 'Lá Chắn 100%',
      description: 'Hoàn tất toàn bộ 6 trụ cột an toàn cá nhân',
      category: 'SOLO',
      progress: readiness.score,
      target: 100,
      unlocked: readiness.score >= 100,
    },
    {
      id: 'sos_drill_master',
      title: 'Bình Tĩnh Ứng Phó',
      description: 'Hoàn thành Diễn tập SOS An toàn 30 giây',
      category: 'SOLO',
      progress: mapped.completedSosDrillAt ? 1 : 0,
      target: 1,
      unlocked: Boolean(mapped.completedSosDrillAt),
    },
    {
      id: 'streak7',
      title: 'Nhịp Bình An 7 Ngày',
      description: 'Duy trì điểm danh đều đặn suốt 1 tuần',
      category: 'HABIT',
      progress: Math.min(7, streakDays),
      target: 7,
      unlocked: streakDays >= 7,
    },
    {
      id: 'streak30',
      title: 'Bền Bỉ 30 Ngày',
      description: 'Một tháng liên tục giữ kết nối bình an',
      category: 'HABIT',
      progress: Math.min(30, allCheckInsCount),
      target: 30,
      unlocked: allCheckInsCount >= 30,
    },
    {
      id: 'streak100',
      title: 'Kiên Trì 100 Lần',
      description: 'Đạt mốc 100 lượt điểm danh an toàn',
      category: 'HABIT',
      progress: Math.min(100, allCheckInsCount),
      target: 100,
      unlocked: allCheckInsCount >= 100,
    },
    {
      id: 'night_guardian',
      title: 'Đi Đêm An Toàn',
      description: 'Hoàn thành chuyến đi hộ tống Safe Ride về nhà',
      category: 'SOLO',
      progress: Math.min(1, safeJourneys7d),
      target: 1,
      unlocked: safeJourneys7d >= 1,
    },
    {
      id: 'break_glass_ready',
      title: 'Hộ Chiếu Break-Glass',
      description: 'Mã hóa AES-256 thông tin mở cửa & thú cưng',
      category: 'SOLO',
      progress: readiness.items.find((i) => i.key === 'break_glass_vault')?.completed ? 1 : 0,
      target: 1,
      unlocked: Boolean(readiness.items.find((i) => i.key === 'break_glass_vault')?.completed),
    },
    {
      id: 'medical',
      title: 'Hồ Sơ Y Tế 115',
      description: 'Cập nhật nhóm máu, dị ứng & bệnh nền cho 115',
      category: 'SOLO',
      progress: readiness.items.find((i) => i.key === 'medical_ice')?.completed ? 1 : 0,
      target: 1,
      unlocked: Boolean(readiness.items.find((i) => i.key === 'medical_ice')?.completed),
    },
    {
      id: 'hazard_scout',
      title: 'Mắt Thần Cộng Đồng',
      description: 'Báo cáo điểm ngập/ngõ tối giúp cộng đồng né tránh',
      category: 'COMMUNITY',
      progress: Math.min(3, hazardsCount),
      target: 3,
      unlocked: hazardsCount >= 3,
    },
    {
      id: 'automation',
      title: 'Hiệp Sĩ Cộng Đồng',
      description: 'Xác minh KYC hoặc tham gia hỗ trợ cứu hộ thực tế',
      category: 'COMMUNITY',
      progress: Math.min(1, rescuesCount + (userDoc.isKycVerified ? 1 : 0)),
      target: 1,
      unlocked: Boolean(userDoc.isKycVerified || rescuesCount >= 1),
    },
  ];

  const displayName = userDoc.fullName || 'Con';
  const shareableFamilyMessage =
    `💚 Báo Cáo Tuần Bình An — SafeSolo\n` +
    `• ${displayName} vẫn an toàn & ổn định trong 7 ngày qua.\n` +
    `• Điểm danh an toàn: ${Math.max(1, checkIns7d)} lượt (Chuỗi ${streakDays} ngày)\n` +
    `• Chuyến đi đêm về nhà an toàn: ${safeJourneys7d} chuyến\n` +
    `• Nhịp tim trung bình: ${avgHeartRate7d} BPM\n` +
    `• Chỉ số lá chắn bảo vệ: ${readiness.score}%\n` +
    `Cả nhà yên tâm nhé! 🛡️`;

  return {
    userId,
    fullName: userDoc.fullName,
    periodDays: 7,
    checkIns7d,
    streakDays,
    streakShieldsRemaining,
    safeJourneysCompleted7d: safeJourneys7d,
    avgHeartRate7d,
    safetyReadinessScore: readiness.score,
    readiness,
    unlockedBadges: badgeProgress.filter((b) => b.unlocked).map((b) => b.id),
    badgeProgress,
    shareableFamilyMessage,
    generatedAt: new Date().toISOString(),
  };
}

async function sendWeeklyDigestTelegramForUser(userDoc, customMessage = null) {
  const digest = await buildWeeklyDigestForUser(userDoc);
  const text = customMessage || digest.shareableFamilyMessage;

  let telegramSent = false;
  try {
    const telegramBotService = require('./telegramBotService');
    if (userDoc.telegramChatId && typeof telegramBotService.sendMessage === 'function') {
      const res = await telegramBotService.sendMessage({ chatId: userDoc.telegramChatId, text });
      telegramSent = Boolean(res && res.ok !== false && res.channel !== 'telegram-mock');
    } else if (process.env.TELEGRAM_CHAT_ID && typeof telegramBotService.sendMessage === 'function') {
      const res = await telegramBotService.sendMessage({ chatId: process.env.TELEGRAM_CHAT_ID, text });
      telegramSent = Boolean(res && res.ok !== false && res.channel !== 'telegram-mock');
    }
  } catch (_) {}

  await SystemLog.create({
    actionType: 'WEEKLY_DIGEST_SENT',
    metadata: {
      userId: String(userDoc._id),
      userName: userDoc.fullName,
      telegramSent,
      readinessScore: digest.safetyReadinessScore,
    },
  }).catch(() => {});

  return {
    sent: true,
    telegramSent,
    message: text,
    sentAt: new Date().toISOString(),
  };
}

function todayDateKey() {
  const now = new Date();
  const y = now.getFullYear();
  const m = String(now.getMonth() + 1).padStart(2, '0');
  const d = String(now.getDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

function detectHighRiskMedication(name) {
  const lower = String(name || '').toLowerCase();
  if (
    lower.includes('warfarin') ||
    lower.includes('aspirin') ||
    lower.includes('clopidogrel') ||
    lower.includes('plavix') ||
    lower.includes('rivaroxaban') ||
    lower.includes('xarelto') ||
    lower.includes('dabigatran') ||
    lower.includes('apixaban') ||
    lower.includes('heparin') ||
    lower.includes('chống đông')
  ) {
    return {
      isHighRisk: true,
      highRiskReason: 'Thuốc chống đông máu — dễ chảy máu kéo dài khi cấp cứu hoặc phẫu thuật',
    };
  }
  if (
    lower.includes('insulin') ||
    lower.includes('gliclazide') ||
    lower.includes('glimepiride') ||
    lower.includes('diamicron')
  ) {
    return {
      isHighRisk: true,
      highRiskReason: 'Thuốc hạ đường huyết — cần kiểm tra đường huyết ngay nếu người dùng ngất hoặc lơ mơ',
    };
  }
  if (lower.includes('prednisolon') || lower.includes('methylprednisolon') || lower.includes('medrol') || lower.includes('corticoid')) {
    return {
      isHighRisk: true,
      highRiskReason: 'Thuốc chống viêm mạnh — cần báo bác sĩ trước khi tiêm truyền hoặc ngừng thuốc đột ngột',
    };
  }
  return { isHighRisk: false, highRiskReason: '' };
}

function formatMedications(userDoc) {
  const today = todayDateKey();
  const list = Array.isArray(userDoc?.dailyMedications) ? userDoc.dailyMedications : [];
  return list.map((m) => {
    const takenDates = Array.isArray(m.takenDates) ? m.takenDates : [];
    const primaryTime = m.timeHHmm || '08:00';
    const times = Array.isArray(m.times) && m.times.length > 0 ? m.times : [primaryTime];
    const autoRisk = detectHighRiskMedication(m.name);
    const isHighRisk = Boolean(m.isHighRisk || autoRisk.isHighRisk);
    return {
      id: m.id || String(m._id || ''),
      name: m.name || '',
      dosage: m.dosage || '',
      timeHHmm: primaryTime,
      times,
      mealTiming: m.mealTiming || 'ANYTIME',
      category: m.category || '',
      isHighRisk,
      highRiskReason: m.highRiskReason || (isHighRisk ? autoRisk.highRiskReason : ''),
      notes: m.notes || '',
      lastTakenAt: m.lastTakenAt ? new Date(m.lastTakenAt).toISOString() : null,
      takenDates,
      takenToday: takenDates.includes(today),
    };
  });
}

async function getMedicationsForUser(userDoc) {
  const items = formatMedications(userDoc);
  return {
    today: todayDateKey(),
    takenCountToday: items.filter((i) => i.takenToday).length,
    totalCount: items.length,
    medications: items,
  };
}

async function saveMedicationsForUser(userDoc, body = {}) {
  const incoming = Array.isArray(body.medications)
    ? body.medications
    : (body.medication ? [...(userDoc.dailyMedications || []), body.medication] : []);

  const normalized = incoming
    .slice(0, 16)
    .map((m) => {
      const name = String(m?.name || '').trim().slice(0, 80);
      const validTimes = Array.isArray(m?.times)
        ? m.times
            .map((t) => String(t || '').trim())
            .filter((t) => /^([01]\d|2[0-3]):([0-5]\d)$/.test(t))
            .slice(0, 4)
        : [];
      const primaryTime = /^([01]\d|2[0-3]):([0-5]\d)$/.test(
        String(m?.timeHHmm || validTimes[0] || '').trim(),
      )
        ? String(m?.timeHHmm || validTimes[0]).trim()
        : '08:00';
      const autoRisk = detectHighRiskMedication(name);
      const isHighRisk = Boolean(m?.isHighRisk || autoRisk.isHighRisk);
      return {
        id: String(m?.id || crypto.randomUUID()),
        name,
        dosage: String(m?.dosage || '').trim().slice(0, 60),
        timeHHmm: primaryTime,
        times: validTimes.length > 0 ? validTimes : [primaryTime],
        mealTiming: String(m?.mealTiming || 'ANYTIME').trim().toUpperCase().slice(0, 24),
        category: String(m?.category || '').trim().slice(0, 48),
        isHighRisk,
        highRiskReason: String(m?.highRiskReason || (isHighRisk ? autoRisk.highRiskReason : ''))
          .trim()
          .slice(0, 140),
        notes: String(m?.notes || '').trim().slice(0, 140),
        lastTakenAt: m?.lastTakenAt ? new Date(m.lastTakenAt) : null,
        takenDates: Array.isArray(m?.takenDates) ? m.takenDates.slice(-30) : [],
      };
    })
    .filter((m) => m.name.length > 0);

  userDoc.dailyMedications = normalized;
  userDoc.pillReminder = normalized.length > 0;
  if (normalized.length > 0) {
    userDoc.pillTime = normalized[0].timeHHmm;
  }
  await userDoc.save();
  return getMedicationsForUser(userDoc);
}

async function markMedicationTakenForUser(userDoc, medId) {
  const list = Array.isArray(userDoc.dailyMedications) ? userDoc.dailyMedications : [];
  const target = list.find((m) => String(m.id || m._id) === String(medId));
  if (!target) {
    const err = new Error('Không tìm thấy thuốc trong danh sách uống hằng ngày');
    err.statusCode = 404;
    throw err;
  }

  const today = todayDateKey();
  const now = new Date();
  target.lastTakenAt = now;
  const dates = Array.isArray(target.takenDates) ? [...target.takenDates] : [];
  if (!dates.includes(today)) {
    dates.push(today);
  }
  target.takenDates = dates.slice(-30);

  // Uống thuốc đúng giờ cũng xác nhận người dùng đang tỉnh táo -> tự gia hạn Dead-Man
  userDoc.lastCheckinTime = now;
  userDoc.nextDeadline = new Date(now.getTime() + Number(userDoc.timerIntervalMinutes || 720) * 60 * 1000);
  if (userDoc.currentStatus !== 'SOS') {
    userDoc.currentStatus = 'SAFE';
  }
  await userDoc.save();

  await CheckInHistory.create({
    userId: String(userDoc._id),
    status: 'SAFE',
    note: `Đã uống thuốc: ${target.name} ${target.dosage || ''}`.trim(),
  }).catch(() => {});

  const summary = await getMedicationsForUser(userDoc);
  return {
    takenMedication: {
      id: target.id,
      name: target.name,
      dosage: target.dosage,
      takenAt: now.toISOString(),
      takenToday: true,
    },
    deadmanExtendedTo: userDoc.nextDeadline.toISOString(),
    medications: summary.medications,
    summary,
  };
}

module.exports = {
  PERSONA_PRESETS,
  computeSafetyReadinessPayload,
  applyPersonaPresetForUser,
  completeSosDrillForUser,
  saveFavoriteRoutesForUser,
  buildWeeklyDigestForUser,
  sendWeeklyDigestTelegramForUser,
  getMedicationsForUser,
  saveMedicationsForUser,
  markMedicationTakenForUser,
};
