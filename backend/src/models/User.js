const crypto = require('crypto');
const mongoose = require('mongoose');

const EmergencyContactSchema = new mongoose.Schema(
  {
    name: { type: String, required: true, trim: true },
    phone: { type: String, required: true, trim: true },
    relation: { type: String, trim: true, default: '' },
    email: { type: String, trim: true, default: '' },
    userId: { type: String, trim: true, default: null },
    telegramChatId: { type: String, trim: true, default: null },
    verificationStatus: {
      type: String,
      enum: ['PENDING', 'VERIFIED'],
      default: 'PENDING',
    },
    verifiedAt: { type: Date, default: null },
  },
  { _id: false },
);

const LocationSchema = new mongoose.Schema(
  {
    lat: { type: Number, required: true },
    lng: { type: Number, required: true },
    updatedAt: { type: Date, default: Date.now },
  },
  { _id: false },
);

const UserSchema = new mongoose.Schema(
  {
    _id: { type: String, default: () => crypto.randomUUID() },
    safeId: {
      type: String,
      trim: true,
      uppercase: true,
      index: {
        unique: true,
        partialFilterExpression: { safeId: { $type: 'string', $gt: '' } },
      },
    },
    fullName: { type: String, required: true, trim: true },
    phoneNumber: {
      type: String,
      trim: true,
      index: {
        unique: true,
        partialFilterExpression: { phoneNumber: { $type: 'string', $gt: '' } },
      },
    },
    telegramChatId: { type: String, default: null, sparse: true, index: true },
    telegramUsername: { type: String, default: null },
    telegramLinkedAt: { type: Date, default: null },
    telegramBlockedAt: { type: Date, default: null },
    telegramBlockedReason: { type: String, default: null },
    telegramNotificationPrefs: {
      enabled: { type: Boolean, default: true },
      checkinReminders: { type: Boolean, default: true },
      medicationReminders: { type: Boolean, default: true },
      journeyAlerts: { type: Boolean, default: true },
      securityAlerts: { type: Boolean, default: true },
      batteryAndWatchAlerts: { type: Boolean, default: true },
      hazardAlerts: { type: Boolean, default: true },
      familyPings: { type: Boolean, default: true },
      officialDocuments: { type: Boolean, default: true },
      weeklyDigest: { type: Boolean, default: true },
      respectQuietHours: { type: Boolean, default: true },
    },
    lastTelegramMedReminderKeys: { type: [String], default: [] },
    googleId: { type: String, default: null, sparse: true, index: true },
    authProvider: { type: String, enum: ['phone', 'email', 'google', 'telegram'], default: 'phone' },
    role: { type: String, enum: ['user', 'admin', 'hero'], default: 'user' },
    isHero: { type: Boolean, default: false, index: true },
    walletBalance: { type: Number, default: 0 },
    bountyClaimed: { type: Number, default: 0 },
    email: { type: String, default: '', index: true },
    avatar: { type: String, default: null },
    pushTokens: { type: [String], default: [] },
    firstName: { type: String, default: '' },
    lastName: { type: String, default: '' },
    dateOfBirth: { type: Date, default: null },
    gender: { type: String, default: 'PREFER_NOT_TO_SAY' },
    isActive: { type: Boolean, default: true },
    isVerified: { type: Boolean, default: true },
    isProfileSetup: { type: Boolean, default: false },
    profileCompletedAt: { type: Date, default: null },
    isKycVerified: { type: Boolean, default: false },
    heroTier: {
      type: String,
      enum: [
        'NONE',
        'TIER_1_BLS',
        'TIER_2_PHTLS',
        'TIER_3_MEDIC',
        'TIER_PARAMEDIC_MEDIC',
        'TIER_POLICE_SECURITY',
        'TIER_FIRE_RESCUE',
        'TIER_WILDERNESS_EXPLORER',
        'TIER_BLS_FIRST_AID',
        'TIER_COMMUNITY_VOLUNTEER',
      ],
      default: 'NONE',
      index: true,
    },
    professionCategory: {
      type: String,
      enum: [
        'MEDICAL_NURSE',
        'POLICE_SECURITY',
        'FIRE_RESCUE',
        'WILDERNESS_EXPLORER',
        'RED_CROSS_FIRST_AID',
        'COMMUNITY_VOLUNTEER',
        'UNQUALIFIED_CIVILIAN',
        null,
      ],
      default: null,
      index: true,
    },
    credentialNumber: { type: String, default: '' },
    credentialName: { type: String, default: '' },
    workingUnit: { type: String, default: '' },
    yearsOfExperience: { type: Number, default: 0 },
    heroSkills: { type: [String], default: [] },
    // Nhóm 31: Trang bị & Phương tiện sẵn sàng thực tế + Giới hạn ca trực & An toàn Hiệp sĩ
    heroVehicleType: {
      type: String,
      enum: ['WALK', 'MOTORBIKE', 'CAR'],
      default: 'MOTORBIKE',
    },
    heroEquipment: {
      type: [String],
      default: ['FIRST_AID_KIT'],
    },
    shiftStartedAt: { type: Date, default: null },
    maxShiftHours: { type: Number, default: 8, min: 1, max: 16 },
    heroSafetyScore: { type: Number, default: 100, min: 0, max: 100 },
    heroRatingAvg: { type: Number, default: 0, min: 0, max: 5 },
    heroRatingCount: { type: Number, default: 0, min: 0 },
    // Nhóm 35: Cấp bậc 6 tầng, Điểm chuyên môn 360°, Huy hiệu thực chứng, Tập sự & Cờ an ninh Zero-Trust
    heroRank: {
      type: String,
      enum: ['NONE', 'PROBATION', 'BRONZE', 'SILVER', 'GOLD', 'PLATINUM', 'COMMANDER'],
      default: 'NONE',
      index: true,
    },
    heroMeritPoints: { type: Number, default: 0, min: 0 },
    heroCompetencyAvg: { type: Number, default: 0, min: 0, max: 100 },
    heroBadges: {
      type: [
        {
          code: { type: String, required: true },
          title: { type: String, required: true },
          awardedAt: { type: Date, default: Date.now },
          evidenceIncidentId: { type: String, default: null },
        },
      ],
      default: [],
    },
    probationMissionsRemaining: { type: Number, default: 0, min: 0 },
    mentoredProbationCount: { type: Number, default: 0, min: 0 },
    aiSimulationsCompleted: { type: Number, default: 0, min: 0 },
    cmeWeeklyPoints: { type: Number, default: 0, min: 0 },
    cmeWeekResetAt: { type: Date, default: null },
    fraudRiskFlags: {
      type: [
        {
          type: { type: String, required: true },
          incidentId: { type: String, default: null },
          details: { type: String, default: '' },
          detectedAt: { type: Date, default: Date.now },
        },
      ],
      default: [],
    },
    heroQuarantinedUntil: { type: Date, default: null, index: true },
    heroQuarantineReason: { type: String, default: '' },
    blockedHeroIds: { type: [String], default: [] },
    certificateExpiry: { type: Date, default: null },
    cmeCredits: { type: Number, default: 0 },
    rescuesCount: { type: Number, default: 0 },
    isOnlineForRescue: { type: Boolean, default: false, index: true },
    dutyRadiusKm: { type: Number, default: 3, min: 1, max: 15 },
    heroBio: { type: String, default: '', maxlength: 220 },
    heroCooldownUntil: { type: Date, default: null, index: true },
    heroCooldownReason: { type: String, default: '' },
    heroSuspendedUntil: { type: Date, default: null, index: true },
    heroSuspensionReason: { type: String, default: '' },
    heroStrikes: { type: Number, default: 0 },
    heroAbuseReports: {
      type: [
        {
          incidentId: { type: String, default: null },
          reportedBy: { type: String, default: null },
          reason: { type: String, default: '' },
          notes: { type: String, default: '' },
          severity: {
            type: String,
            enum: ['LOW', 'MEDIUM', 'HIGH', 'CRITICAL'],
            default: 'MEDIUM',
          },
          status: { type: String, enum: ['OPEN', 'REVIEWED', 'DISMISSED', 'ACTIONED'], default: 'OPEN' },
          resolvedBy: { type: String, default: null },
          resolutionNote: { type: String, default: '' },
          resolvedAt: { type: Date, default: null },
          createdAt: { type: Date, default: Date.now },
        },
      ],
      default: [],
    },
    lastDutyLocation: {
      type: {
        type: String,
        enum: ['Point'],
      },
      coordinates: {
        type: [Number],
        default: undefined,
      },
    },
    lastDebriefStressScore: { type: Number, default: null },
    falseAlarmStrikes: { type: Number, default: 0 },
    prankWatchlistUntil: { type: Date, default: null },
    strikeHistory: {
      type: [
        {
          incidentId: { type: String, default: null },
          reason: { type: String, default: '' },
          actorName: { type: String, default: '' },
          recordedAt: { type: Date, default: Date.now },
        },
      ],
      default: [],
    },
    otpCode: { type: String, default: null },
    otpCodeHash: { type: String, default: null },
    otpExpiresAt: { type: Date, default: null },
    otpFailedAttempts: { type: Number, default: 0 },
    otpLockUntil: { type: Date, default: null },
    otpLastSentAt: { type: Date, default: null },
    magicLoginTokenHash: { type: String, default: null },
    magicLoginExpiresAt: { type: Date, default: null },
    lastLoginAt: { type: Date, default: null },
    password: { type: String, default: null },
    failedLoginAttempts: { type: Number, default: 0 },
    lockUntil: { type: Date, default: null },
    twoFactorEnabled: { type: Boolean, default: false },
    twoFactorSecret: { type: String, default: null },
    resetPasswordToken: { type: String, default: null },
    resetPasswordExpires: { type: Date, default: null },
    tokenVersion: { type: Number, default: 0 },
    revokedSessionIds: { type: [String], default: [] },
    refreshTokens: {
      type: [
        {
          tokenHash: { type: String, required: true },
          sessionId: { type: String, required: true },
          deviceName: { type: String, default: 'Thiết bị SafeSolo' },
          createdAt: { type: Date, default: Date.now },
          expiresAt: { type: Date, required: true },
          revokedAt: { type: Date, default: null },
        },
      ],
      default: [],
    },
    trustedDevices: {
      type: [
        {
          deviceId: { type: String, required: true },
          deviceName: { type: String, default: 'Thiết bị tin cậy' },
          tokenHash: { type: String, required: true },
          ipAddress: { type: String, default: '127.0.0.1' },
          createdAt: { type: Date, default: Date.now },
          lastUsedAt: { type: Date, default: Date.now },
          revoked: { type: Boolean, default: false },
        },
      ],
      default: [],
    },
    activeSessions: {
      type: [
        {
          sessionId: { type: String, default: () => crypto.randomUUID() },
          deviceId: { type: String, default: null },
          deviceName: { type: String, default: 'Thiết bị không xác định' },
          authMethod: { type: String, default: 'PASSWORD' },
          ipAddress: { type: String, default: '127.0.0.1' },
          userAgent: { type: String, default: '' },
          lastActiveAt: { type: Date, default: Date.now },
          isCurrent: { type: Boolean, default: false },
        },
      ],
      default: [],
    },
    highContrast: { type: Boolean, default: false },
    pillReminder: { type: Boolean, default: false },
    pillTime: { type: String, default: '08:00' },
    realPin: { type: String, default: '' },
    duressPin: { type: String, default: '' },
    trustScore: { type: Number, default: 0 },
    batteryLevel: { type: Number, default: null },
    approxAddress: { type: String, default: null },
    medicalNotes: { type: String, default: '' },
    emergencyContacts: { type: [EmergencyContactSchema], default: [] },
    emergencyContactPhones: { type: [String], default: [], index: true },
    encryptedSensitive: { type: Object, default: null },
    encryptionVersion: { type: Number, default: 0 },
    encryptedAt: { type: Date, default: null },
    timerIntervalMinutes: { type: Number, default: 720, min: 1 },
    checkinEnabled: { type: Boolean, default: true, index: true },
    checkinMode: {
      type: String,
      enum: ['SCHEDULED', 'INTERVAL'],
      default: 'SCHEDULED',
    },
    checkinScheduleTimes: {
      type: [String],
      default: ['21:00'],
    },
    checkinPausedUntil: { type: Date, default: null },
    checkinPauseReason: { type: String, default: '' },
    checkinStage: {
      type: String,
      enum: ['SAFE', 'REMINDER', 'WELFARE_CHECK', 'ESCALATED_SOS', 'PAUSED', 'DORMANT'],
      default: 'SAFE',
      index: true,
    },
    lastWelfareCheckAt: { type: Date, default: null },
    welfareConfirmedBy: { type: String, default: null },
    lastActivityAt: { type: Date, default: Date.now },
    checkinSoundStyle: {
      type: String,
      enum: ['GENTLE_CHIME', 'CLASSIC_ALARM', 'PHONE_RINGTONE', 'CUSTOM_SYSTEM_RINGTONE'],
      default: 'CLASSIC_ALARM',
    },
    checkinSoundUri: { type: String, default: '' },
    checkinVoicePrompt: { type: Boolean, default: false },
    checkinBypassSilentOnOverdue: { type: Boolean, default: true },
    lastCheckinTime: { type: Date, default: Date.now },
    nextDeadline: { type: Date, required: true },
    currentStatus: {
      type: String,
      enum: ['SAFE', 'REMINDER', 'WARNING', 'SOS'],
      default: 'SAFE',
    },
    lastKnownLocation: { type: LocationSchema, default: null },
    lastKnownLocationGeo: {
      type: {
        type: String,
        enum: ['Point'],
      },
      coordinates: {
        type: [Number],
      },
    },
    hazardAlertRadiusMeters: { type: Number, default: 500, min: 300, max: 2000 },
    lastReminderAt: { type: Date, default: null },
    lastWarningAt: { type: Date, default: null },
    lastSosAt: { type: Date, default: null },
    quietHoursStart: { type: String, default: '23:00' },
    quietHoursEnd: { type: String, default: '06:00' },
    timezoneOffsetMinutes: { type: Number, default: 420 },
    sleepModeUntil: { type: Date, default: null },
    falseAlertGraceMinutes: { type: Number, default: 3, min: 0, max: 30 },
    deadmanStage: { type: Number, default: 0 },
    deadmanEscalationTriggeredAt: { type: Date, default: null },
    vaultReleasedAt: { type: Date, default: null },
    personaType: {
      type: String,
      enum: [
        'ELDERLY',
        'ELDERLY_CARE',
        'CHRONIC_ILLNESS',
        'SOLO_TRAVELER',
        'SINGLE_YOUTH',
        'GENERAL_SOLO',
        'NIGHT_SHIFT',
        'COMMUNITY_HERO',
      ],
      default: 'SINGLE_YOUTH',
    },
    completedSosDrillAt: { type: Date, default: null },
    streakShieldsRemaining: { type: Number, default: 1 },
    streakShieldResetAt: { type: Date, default: null },
    favoriteRoutes: {
      type: [
        {
          id: { type: String, default: () => crypto.randomUUID() },
          label: { type: String, trim: true, default: '' },
          destinationLabel: { type: String, trim: true, default: '' },
          durationMinutes: { type: Number, default: 20 },
          travelMode: { type: String, default: 'CAR_TAXI' },
          defaultProvider: { type: String, default: '' },
          createdAt: { type: Date, default: Date.now },
        },
      ],
      default: [],
    },
    dailyMedications: {
      type: [
        {
          id: { type: String, default: () => crypto.randomUUID() },
          name: { type: String, trim: true, required: true },
          dosage: { type: String, trim: true, default: '' },
          timeHHmm: { type: String, trim: true, default: '08:00' },
          times: { type: [String], default: [] },
          mealTiming: { type: String, trim: true, default: 'ANYTIME' },
          category: { type: String, trim: true, default: '' },
          isHighRisk: { type: Boolean, default: false },
          highRiskReason: { type: String, trim: true, default: '' },
          notes: { type: String, trim: true, default: '' },
          lastTakenAt: { type: Date, default: null },
          takenDates: { type: [String], default: [] },
        },
      ],
      default: [],
    },
    consecutiveSoftCheckins: { type: Number, default: 0 },
    maxSoftCheckinAllowed: { type: Number, default: 3 },
    softExtensionMinutes: { type: Number, default: 45 },
    snoozeCountToday: { type: Number, default: 0 },
    homeGeofence: {
      lat: { type: Number, default: null },
      lng: { type: Number, default: null },
      radiusMeters: { type: Number, default: 150 },
      isInside: { type: Boolean, default: false },
    },
    homeWifiSsid: { type: String, default: null },
    safeWifiList: {
      type: [
        {
          ssid: { type: String },
          bssid: { type: String, default: null },
          label: { type: String, default: 'Wi-Fi An Toàn' },
        },
      ],
      default: [],
    },
    telegramReminderOffsetMinutes: { type: Number, default: 15 },
    telegramCustomPrompt: { type: String, default: null },
    familyPingTemplates: {
      type: [String],
      default: [
        'Con đang lái xe, về đến nơi sẽ gọi lại.',
        'Đang làm việc, mọi thứ vẫn ổn.',
        'Đang tụ tập với bạn bè.',
        'Hơi mệt một chút, đang nằm nghỉ.',
      ],
    },
    pendingFamilyPings: {
      type: [
        {
          id: { type: String, default: () => crypto.randomUUID() },
          fromUserId: { type: String, default: '' },
          fromUserName: { type: String, default: 'Người thân' },
          fromPhone: { type: String, default: '' },
          message: { type: String, default: '' },
          status: { type: String, enum: ['PENDING', 'ANSWERED'], default: 'PENDING' },
          responseMessage: { type: String, default: '' },
          respondedAt: { type: Date, default: null },
          sentAt: { type: Date, default: Date.now },
        },
      ],
      default: [],
    },
    // Vi địa chỉ căn hộ / phòng trọ & Chỉ dẫn tiếp cận khẩn cấp
    microLocation: {
      buildingName: { type: String, default: '' },
      roomNumber: { type: String, default: '' },
      floorNumber: { type: String, default: '' },
      doorCode: { type: String, default: '' },
      landlordPhone: { type: String, default: '' },
      securityPhone: { type: String, default: '' },
      accessNotes: { type: String, default: '' },
    },
    // Chế độ Bảo vệ Người Cao Tuổi & Bệnh Nền Độc Hành (Senior Solo Living Protection)
    seniorSafety: {
      isSeniorMode: { type: Boolean, default: false },
      caregiverPhone: { type: String, default: '' },
      caregiverName: { type: String, default: '' },
      dementiaGeofence: {
        enabled: { type: Boolean, default: false },
        centerLat: { type: Number, default: 10.7769 },
        centerLng: { type: Number, default: 106.7009 },
        radiusMeters: { type: Number, default: 500 },
        isOutsideSafeZone: { type: Boolean, default: false },
        lastWanderingAlertAt: { type: Date, default: null },
      },
      criticalMedications: [
        {
          medicationName: { type: String, required: true },
          dosage: { type: String, default: '1 viên' },
          scheduleTime: { type: String, default: '08:00' },
          isCriticalLifeSupport: { type: Boolean, default: true },
          lastTakenAt: { type: Date, default: null },
          adherenceRatePercent: { type: Number, default: 100 },
          missedAlertCount: { type: Number, default: 0 },
        },
      ],
    },
    dailyStepGoal: { type: Number, default: 6000, min: 1000, max: 50000 },
    dailyStepsHistory: {
      type: [
        {
          dayKey: { type: String, required: true },
          steps: { type: Number, default: 0, min: 0 },
          distanceKm: { type: Number, default: 0 },
          calories: { type: Number, default: 0 },
          hourlyBuckets: { type: [Number], default: [] },
          source: { type: String, default: 'PHONE' },
          updatedAt: { type: Date, default: Date.now },
        },
      ],
      default: [],
    },
    dailyWaterGoalMl: { type: Number, default: 2000, min: 500, max: 6000 },
    hydrationHistory: {
      type: [
        {
          dayKey: { type: String, required: true },
          waterMl: { type: Number, default: 0, min: 0 },
          cups: { type: Number, default: 0, min: 0 },
          updatedAt: { type: Date, default: Date.now },
        },
      ],
      default: [],
    },
    sleepFeedbackHistory: {
      type: [
        {
          dayKey: { type: String, required: true },
          quality: { type: String, enum: ['GREAT', 'OK', 'TIRED'], default: 'OK' },
          hoursEstimate: { type: Number, default: 0, min: 0, max: 24 },
          note: { type: String, default: '', maxlength: 200 },
          updatedAt: { type: Date, default: Date.now },
        },
      ],
      default: [],
    },
  },
  {
    timestamps: true,
    versionKey: false,
  },
);

UserSchema.pre('validate', function syncLastKnownLocationGeo(next) {
  const loc = this.lastKnownLocation;
  if (
    loc &&
    Number.isFinite(Number(loc.lat)) &&
    Number.isFinite(Number(loc.lng)) &&
    !(Number(loc.lat) === 0 && Number(loc.lng) === 0)
  ) {
    this.lastKnownLocationGeo = {
      type: 'Point',
      coordinates: [Number(loc.lng), Number(loc.lat)],
    };
  }
  if (typeof next === 'function') next();
});

UserSchema.index({ lastDutyLocation: '2dsphere' }, { sparse: true });
UserSchema.index({ lastKnownLocationGeo: '2dsphere' }, { sparse: true });
UserSchema.index({ blockedHeroIds: 1 });

module.exports = mongoose.models.User || mongoose.model('User', UserSchema);
