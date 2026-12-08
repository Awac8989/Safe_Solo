const crypto = require('crypto');
const jwt = require('jsonwebtoken');
const bcrypt = require('bcryptjs');

const User = require('../models/User');
const GuardianRelationship = require('../models/GuardianRelationship');
const EmergencyMemo = require('../models/EmergencyMemo');
const SecuritySetting = require('../models/SecuritySetting');
const MedicalProfile = require('../models/MedicalProfile');
const Vault = require('../models/Vault');
const { AppError, ensure } = require('../lib/errors');
const { normalizeEmail, sanitizeUser, fullName, splitFullName } = require('../lib/utils');
const { createAlertEvent } = require('./alertEventService');
const { hashPin, isHashedPin } = require('../lib/securityCrypto');
const { buildEncryptedUserSensitiveUpdate, decryptUserSensitivePayload } = require('../lib/userSensitiveCodec');
const { getJwtSecret, getOtpHmacSecret, getRefreshTokenSecret } = require('../config/securityEnv');
const { DOMAIN_EVENTS, emitDomainEvent } = require('../lib/domainEventBus');
const telegramBotService = require('./telegramBotService');
const emailService = require('./emailService');

const OTP_TTL_MS = 5 * 60 * 1000;
const OTP_COOLDOWN_MS = 60 * 1000;
const OTP_MAX_ATTEMPTS = 5;
const OTP_LOCK_MS = 15 * 60 * 1000;
const SAFE_ID_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

class AuthService {
  getSecret() {
    return getJwtSecret();
  }

  generateToken(user, sessionId = null) {
    return jwt.sign(
      {
        id: user.id || user._id,
        email: user.email,
        role: user.role || 'USER',
        tv: Number(user.tokenVersion || 0),
        sid: sessionId || crypto.randomUUID(),
      },
      this.getSecret(),
      {
        expiresIn: process.env.JWT_EXPIRES_IN || process.env.JWT_EXPIRE || '7d',
      },
    );
  }

  hashRefreshToken(rawToken) {
    return crypto.createHash('sha256').update(String(rawToken || '')).digest('hex');
  }

  generateRefreshToken(user, sessionId = null) {
    return jwt.sign(
      {
        id: user.id || user._id,
        sid: sessionId || crypto.randomUUID(),
        tv: Number(user.tokenVersion || 0),
        jti: crypto.randomUUID(),
        tokenType: 'user_refresh',
      },
      getRefreshTokenSecret(),
      {
        expiresIn: process.env.JWT_REFRESH_EXPIRES_IN || '30d',
      },
    );
  }

  issueRefreshTokenForUser(userDoc, sessionId, deviceName = 'Thiết bị SafeSolo') {
    const sid = sessionId || crypto.randomUUID();
    const rawRefresh = this.generateRefreshToken(userDoc, sid);
    const tokenHash = this.hashRefreshToken(rawRefresh);
    const now = new Date();
    const expiresAt = new Date(now.getTime() + 30 * 24 * 60 * 60 * 1000);
    const existing = Array.isArray(userDoc.refreshTokens) ? userDoc.refreshTokens : [];
    const pruned = existing.filter((entry) => {
      const exp = entry?.expiresAt ? new Date(entry.expiresAt).getTime() : 0;
      return exp > now.getTime();
    });
    pruned.push({
      tokenHash,
      sessionId: sid,
      deviceName: String(deviceName || 'Thiết bị SafeSolo').slice(0, 80),
      createdAt: now,
      expiresAt,
      revokedAt: null,
    });
    userDoc.refreshTokens = pruned.slice(-10);
    return rawRefresh;
  }

  disconnectSessionSockets(userId, targetSessionId) {
    if (!targetSessionId) return;
    try {
      const { getIo } = require('../sockets/socketServer');
      const io = getIo();
      if (!io) return;
      const room = io.sockets?.adapter?.rooms?.get(`user:${userId}`);
      if (!room) return;
      for (const socketId of room) {
        const s = io.sockets.sockets.get(socketId);
        if (!s) continue;
        if (s.authSessionId === targetSessionId) {
          s.disconnect(true);
        }
      }
    } catch (_) {}
  }

  disconnectUserSockets(userId, keepSessionId = null) {
    try {
      const { getIo } = require('../sockets/socketServer');
      const io = getIo();
      if (!io) return;
      const room = io.sockets?.adapter?.rooms?.get(`user:${userId}`);
      if (!room) return;
      for (const socketId of room) {
        const s = io.sockets.sockets.get(socketId);
        if (!s) continue;
        if (keepSessionId && s.authSessionId === keepSessionId) continue;
        s.disconnect(true);
      }
    } catch (_) {}
  }

  generateOTP() {
    return crypto.randomInt(100000, 1000000).toString();
  }

  hashSecret(scope, value) {
    return crypto
      .createHmac('sha256', getOtpHmacSecret())
      .update(`${scope}:${String(value || '')}`)
      .digest('hex');
  }

  verifyHashedSecret(scope, value, expectedHash) {
    if (!expectedHash || !value) return false;
    const actual = this.hashSecret(scope, value);
    const a = Buffer.from(actual, 'hex');
    const b = Buffer.from(String(expectedHash), 'hex');
    if (a.length !== b.length) return false;
    return crypto.timingSafeEqual(a, b);
  }

  maskEmail(email) {
    const clean = String(email || '').trim().toLowerCase();
    const parts = clean.split('@');
    if (parts.length !== 2) return clean;
    const [local, domain] = parts;
    if (local.length <= 2) return `${local[0] || '*'}***@${domain}`;
    return `${local.slice(0, 2)}***${local.slice(-1)}@${domain}`;
  }

  async ensureSafeId(user) {
    if (!user) return '';
    if (user.safeId && /^SS-[A-Z0-9]{6}$/.test(user.safeId)) {
      return user.safeId;
    }
    for (let attempt = 0; attempt < 12; attempt += 1) {
      const bytes = crypto.randomBytes(6);
      let suffix = '';
      for (let i = 0; i < 6; i += 1) {
        suffix += SAFE_ID_ALPHABET[bytes[i] % SAFE_ID_ALPHABET.length];
      }
      const candidate = `SS-${suffix}`;
      const exists = await User.exists({ safeId: candidate });
      if (!exists) {
        user.safeId = candidate;
        return candidate;
      }
    }
    user.safeId = `SS-${crypto.randomBytes(3).toString('hex').toUpperCase()}`;
    return user.safeId;
  }

  async recordLoginSession(user, meta = {}) {
    const currentSessionId = crypto.randomUUID();
    const devName = String(meta.deviceName || 'Thiết bị di động SafeSolo').trim().slice(0, 140);
    const devId = meta.deviceId ? String(meta.deviceId).trim().slice(0, 120) : null;
    const ipAddress = meta.ipAddress || '127.0.0.1';
    const userAgent = meta.userAgent || 'SafeSolo Mobile App';
    const authMethod = meta.authMethod || 'GMAIL_OTP';

    const existingSessions = Array.isArray(user.activeSessions) ? user.activeSessions : [];
    const isNewDevice =
      existingSessions.length > 0 &&
      !existingSessions.some(
        (s) => (devId && s.deviceId && s.deviceId === devId) || s.deviceName === devName,
      );

    user.activeSessions = [
      {
        sessionId: currentSessionId,
        deviceId: devId,
        deviceName: devName,
        authMethod,
        ipAddress,
        userAgent,
        lastActiveAt: new Date(),
        isCurrent: true,
      },
      ...existingSessions
        .filter((s) => !(devId && s.deviceId && s.deviceId === devId))
        .slice(0, 9)
        .map((s) => ({
          sessionId: s.sessionId || crypto.randomUUID(),
          deviceId: s.deviceId || null,
          deviceName: s.deviceName,
          authMethod: s.authMethod || 'PASSWORD',
          ipAddress: s.ipAddress,
          userAgent: s.userAgent,
          lastActiveAt: s.lastActiveAt,
          isCurrent: false,
        })),
    ];

    let trustedDeviceToken = null;
    if (meta.trustDevice && devId) {
      trustedDeviceToken = crypto.randomBytes(32).toString('hex');
      const tokenHash = this.hashSecret(`trusted:${user._id}:${devId}`, trustedDeviceToken);
      const existingTrusted = Array.isArray(user.trustedDevices) ? user.trustedDevices : [];
      user.trustedDevices = [
        {
          deviceId: devId,
          deviceName: devName,
          tokenHash,
          ipAddress,
          createdAt: new Date(),
          lastUsedAt: new Date(),
          revoked: false,
        },
        ...existingTrusted.filter((d) => d.deviceId !== devId).slice(0, 9),
      ];
    }

    const refreshToken = this.issueRefreshTokenForUser(user, currentSessionId, devName);
    await user.save();

    if (isNewDevice) {
      createAlertEvent({
        userId: user._id,
        level: 'INFO',
        status: 'NEW_DEVICE_LOGIN',
        source: 'SYSTEM',
        title: 'Cảnh báo đăng nhập thiết bị mới',
        message: `Phát hiện lượt đăng nhập mới qua ${authMethod} từ ${devName} (IP: ${ipAddress})`,
        metadata: { deviceName: devName, deviceId: devId, ipAddress, authMethod },
      }).catch(() => { });

      if (user.email && user.email.includes('@') && !user.email.endsWith('@safesolo.test')) {
        emailService
          .sendNewDeviceLoginAlertEmail(user.email, fullName(user), {
            deviceName: devName,
            ipAddress,
            authMethod,
          })
          .catch(() => { });
      }
    }

    return { sessionId: currentSessionId, refreshToken, trustedDeviceToken, isNewDevice };
  }

  includeOtpPreview(otp) {
    const isAllowed = process.env.ALLOW_OTP_PREVIEW === 'true' && !emailService.isConfigured;
    return isAllowed ? { otpPreview: otp } : {};
  }

  async sendOTP(email, otp) {
    return {
      channel: 'mock-email',
      email,
      otp,
      message: `OTP for ${email}: ${otp}`,
    };
  }

  async ensureSecurity(userId) {
    let settings = await SecuritySetting.findOne({ userId });
    if (!settings) {
      settings = await SecuritySetting.create({ userId });
    }
    return settings;
  }

  mergeSecurity(user, settings) {
    return {
      stealthMode: Boolean(settings?.stealthMode),
      highContrast: Boolean(user?.highContrast),
      realPin:
        user?.realPin && !isHashedPin(user.realPin) ? user.realPin : '',
      duressPin:
        user?.duressPin && !isHashedPin(user.duressPin) ? user.duressPin : '',
      autoWipeEnabled: Number(settings?.autoWipeDays || 0) > 0,
      autoWipeDays: Number(settings?.autoWipeDays || 0),
      quietHoursStart: user?.quietHoursStart || '23:00',
      quietHoursEnd: user?.quietHoursEnd || '06:00',
      falseAlertGraceMinutes: Number(user?.falseAlertGraceMinutes || 3),
      pillReminder: Boolean(user?.pillReminder),
      pillTime: user?.pillTime || '08:00',
    };
  }

  async register(payload) {
    const rawEmail = payload.email ? normalizeEmail(payload.email) : '';
    const phone = (payload.phone || payload.phoneNumber || '').trim();
    const effectiveEmail = rawEmail || (phone ? `${phone}@safesolo.vn` : '');

    ensure(effectiveEmail || phone, 'Vui lòng cung cấp Email hoặc Số điện thoại để đăng ký');

    const existing = await User.findOne({
      $or: [
        ...(effectiveEmail ? [{ email: effectiveEmail }] : []),
        ...(phone ? [{ phoneNumber: phone }] : []),
      ],
    });

    if (existing) {
      throw new AppError('Số điện thoại hoặc Email này đã được đăng ký trong hệ sinh thái SafeSolo', 409);
    }

    let firstName = payload.firstName ? String(payload.firstName).trim() : '';
    let lastName = payload.lastName ? String(payload.lastName).trim() : '';
    if (!firstName && !lastName && payload.fullName) {
      const parts = splitFullName(payload.fullName);
      firstName = parts.firstName;
      lastName = parts.lastName;
    }
    firstName = firstName || 'Safe';
    lastName = lastName || 'Solo';
    const fullNameValue = [firstName, lastName].filter(Boolean).join(' ').trim();

    let hashedPassword = null;
    if (payload.password) {
      hashedPassword = await bcrypt.hash(String(payload.password), 10);
    }

    const emergencyContacts = [];
    if (payload.emergencyName && payload.emergencyPhone) {
      emergencyContacts.push({
        name: String(payload.emergencyName).trim(),
        phone: String(payload.emergencyPhone).trim(),
        relation: 'Người thân',
        priority: 1,
      });
    } else if (Array.isArray(payload.emergencyContacts)) {
      emergencyContacts.push(...payload.emergencyContacts);
    }

    const interval = Number(payload.timerIntervalMinutes) || 720;
    const now = new Date();

    const user = await User.create({
      fullName: fullNameValue,
      firstName,
      lastName,
      email: effectiveEmail,
      phoneNumber: phone || null,
      password: hashedPassword,
      dateOfBirth: payload.dateOfBirth ? new Date(payload.dateOfBirth) : null,
      gender: payload.gender || 'PREFER_NOT_TO_SAY',
      avatar: null,
      isActive: true,
      isVerified: true,
      isProfileSetup: true,
      profileCompletedAt: now,
      lastLoginAt: now,
      trustScore: 5,
      rescuesCount: 0,
      isKycVerified: false,
      timerIntervalMinutes: interval,
      lastCheckinTime: now,
      nextDeadline: new Date(now.getTime() + interval * 60 * 1000),
      currentStatus: 'SAFE',
      lastKnownLocation:
        payload.lat != null && payload.lng != null
          ? { lat: payload.lat, lng: payload.lng, updatedAt: now }
          : null,
      batteryLevel: payload.batteryLevel ?? null,
      role: String(payload.role || 'USER').toLowerCase() === 'admin' ? 'admin' : 'user',
      quietHoursStart: '23:00',
      quietHoursEnd: '06:00',
      falseAlertGraceMinutes: 3,
      highContrast: false,
      pillReminder: false,
      pillTime: '08:00',
      realPin: '',
      duressPin: '',
      ...buildEncryptedUserSensitiveUpdate(effectiveEmail || phone || crypto.randomUUID(), {
        approxAddress: payload.approxAddress || null,
        medicalNotes: '',
        emergencyContacts,
      }),
    });

    user.encryptedSensitive = buildEncryptedUserSensitiveUpdate(user._id, {
      approxAddress: payload.approxAddress || null,
      medicalNotes: '',
      emergencyContacts,
    }).encryptedSensitive;
    user.encryptionVersion = 1;
    user.encryptedAt = now;
    await this.ensureSafeId(user);
    await user.save();

    await this.ensureSecurity(user._id);

    const validBloodTypes = new Set(['A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-']);
    const rawBlood = String(payload.bloodType || '').trim().toUpperCase();
    const safeBloodType = validBloodTypes.has(rawBlood) ? rawBlood : 'UNKNOWN';
    const safeAllergies = String(payload.allergies || '').trim();

    try {
      await MedicalProfile.findOneAndUpdate(
        { userId: user._id },
        {
          userId: user._id,
          fullName: fullNameValue,
          emergencyPhone: emergencyContacts[0]?.phone || '',
          emergencyContact: emergencyContacts[0] || null,
          bloodType: safeBloodType,
          ...(safeAllergies ? { allergies: safeAllergies } : {}),
        },
        { upsert: true, new: true },
      );
    } catch (_) { }

    await createAlertEvent({
      userId: user._id,
      level: 'INFO',
      status: 'REGISTERED',
      source: 'USER',
      title: 'Đăng ký tài khoản',
      message: `${fullName(user)} đã hoàn tất đăng ký tài khoản SafeSolo`,
      metadata: { timerIntervalMinutes: interval },
    });

    const registerSid = crypto.randomUUID();
    const refreshToken = this.issueRefreshTokenForUser(
      user,
      registerSid,
      payload.deviceName || 'SafeSolo Mobile',
    );
    await user.save();
    const token = this.generateToken(user, registerSid);
    return {
      user: {
        ...sanitizeUser(user),
        security: this.mergeSecurity(user, await this.ensureSecurity(user._id)),
      },
      token,
      refreshToken,
      sessionId: registerSid,
      needsProfileSetup: false,
      message: 'Đăng ký tài khoản thành công! Chào mừng bạn gia nhập mạng lưới SafeSolo.',
    };
  }

  async login(email) {
    const normalizedEmail = normalizeEmail(email);
    const user = await User.findOne({ email: normalizedEmail });
    if (!user) {
      throw new AppError('User not found', 404);
    }

    ensure(user.isActive !== false, 'Account is deactivated', 403);

    const otp = this.generateOTP();
    user.otpCode = null;
    user.otpCodeHash = this.hashSecret(`otp:${user._id}`, otp);
    user.otpExpiresAt = new Date(Date.now() + OTP_TTL_MS);
    user.otpFailedAttempts = 0;
    user.otpLastSentAt = new Date();
    await user.save();

    return {
      user: {
        ...sanitizeUser(user),
        security: this.mergeSecurity(user, await this.ensureSecurity(user._id)),
      },
      ...this.includeOtpPreview(otp),
      message: 'OTP sent successfully.',
    };
  }

  async verifyOTP(email, otp, meta = {}) {
    const normalizedEmail = normalizeEmail(email);
    const user = await User.findOne({ email: normalizedEmail });
    if (!user) {
      throw new AppError('Không tìm thấy tài khoản tương ứng với địa chỉ Gmail này.', 404);
    }

    ensure(user.isActive !== false, 'Tài khoản đã bị vô hiệu hóa. Vui lòng liên hệ quản trị viên.', 403);

    if (user.otpLockUntil && new Date(user.otpLockUntil).getTime() > Date.now()) {
      const remainingMinutes = Math.max(
        1,
        Math.ceil((new Date(user.otpLockUntil).getTime() - Date.now()) / 60000),
      );
      throw new AppError(
        `Tài khoản đang tạm khóa xác thực OTP do nhập sai quá ${OTP_MAX_ATTEMPTS} lần. Vui lòng thử lại sau ${remainingMinutes} phút.`,
        423,
      );
    }

    ensure(
      user.otpCodeHash || user.otpCode,
      'Chưa có mã OTP hoặc mã đã hết hạn. Vui lòng yêu cầu gửi mã mới.',
      400,
    );
    ensure(
      user.otpExpiresAt && new Date(user.otpExpiresAt).getTime() >= Date.now(),
      'Mã OTP đã hết hạn (hiệu lực 5 phút). Vui lòng bấm gửi lại mã mới.',
      400,
    );

    const cleanOtp = String(otp || '').trim();
    const isMatched = user.otpCodeHash
      ? this.verifyHashedSecret(`otp:${user._id}`, cleanOtp, user.otpCodeHash)
      : String(user.otpCode) === cleanOtp;

    if (!isMatched) {
      user.otpFailedAttempts = (user.otpFailedAttempts || 0) + 1;
      if (user.otpFailedAttempts >= OTP_MAX_ATTEMPTS) {
        user.otpLockUntil = new Date(Date.now() + OTP_LOCK_MS);
        user.otpCode = null;
        user.otpCodeHash = null;
        user.otpExpiresAt = null;
        await user.save();

        createAlertEvent({
          userId: user._id,
          level: 'WARNING',
          status: 'OTP_LOCKED',
          source: 'SYSTEM',
          title: 'Tạm khóa xác thực Gmail OTP',
          message: `Tài khoản ${fullName(user)} bị khóa xác thực OTP 15 phút do nhập sai ${OTP_MAX_ATTEMPTS} lần liên tiếp`,
          metadata: { ipAddress: meta.ipAddress, deviceName: meta.deviceName },
        }).catch(() => { });

        throw new AppError(
          `Bạn đã nhập sai mã OTP ${OTP_MAX_ATTEMPTS} lần liên tiếp. Để bảo vệ tài khoản, xác thực OTP tạm khóa 15 phút.`,
          423,
        );
      }

      await user.save();
      const remaining = OTP_MAX_ATTEMPTS - user.otpFailedAttempts;
      throw new AppError(
        `Mã OTP không chính xác. Bạn còn ${remaining} lần thử trước khi tạm khóa bảo mật.`,
        401,
      );
    }

    // OTP hợp lệ -> hủy mã dùng 1 lần, cấp SafeID, ghi phiên đăng nhập + thiết bị tin cậy
    user.otpCode = null;
    user.otpCodeHash = null;
    user.otpExpiresAt = null;
    user.otpFailedAttempts = 0;
    user.otpLockUntil = null;
    user.isVerified = true;
    user.lastLoginAt = new Date();
    await this.ensureSafeId(user);

    const sessionMeta = await this.recordLoginSession(user, {
      ...meta,
      authMethod: 'GMAIL_OTP',
    });

    const security = this.mergeSecurity(user, await this.ensureSecurity(user._id));
    const sanitized = sanitizeUser(user);

    return {
      user: {
        ...sanitized,
        security,
      },
      token: this.generateToken(user, sessionMeta.sessionId),
      refreshToken: sessionMeta.refreshToken,
      sessionId: sessionMeta.sessionId,
      trustedDeviceToken: sessionMeta.trustedDeviceToken,
      isNewDevice: sessionMeta.isNewDevice,
      needsProfileSetup: !sanitized.isProfileSetup,
      message: 'Xác thực Gmail thành công!',
    };
  }

  async trustedDeviceLogin({ email, deviceId, trustedDeviceToken, deviceName, ipAddress, userAgent }) {
    const normalizedEmail = normalizeEmail(email);
    ensure(normalizedEmail, 'Vui lòng cung cấp địa chỉ Gmail');
    ensure(deviceId && trustedDeviceToken, 'Thiếu thông tin xác thực thiết bị tin cậy', 400);

    const user = await User.findOne({ email: normalizedEmail });
    if (!user) {
      throw new AppError('Tài khoản không tồn tại trong hệ thống SafeSolo', 404);
    }
    ensure(user.isActive !== false, 'Tài khoản đã bị vô hiệu hóa.', 403);

    const devices = Array.isArray(user.trustedDevices) ? user.trustedDevices : [];
    const matched = devices.find((d) => d.deviceId === deviceId && d.revoked !== true);
    if (
      !matched ||
      !this.verifyHashedSecret(`trusted:${user._id}:${deviceId}`, trustedDeviceToken, matched.tokenHash)
    ) {
      throw new AppError(
        'Phiên thiết bị tin cậy đã hết hạn hoặc bị thu hồi từ xa. Vui lòng xác thực lại bằng Gmail OTP.',
        401,
      );
    }

    matched.lastUsedAt = new Date();
    matched.ipAddress = ipAddress || matched.ipAddress;
    user.lastLoginAt = new Date();
    await this.ensureSafeId(user);

    const sessionMeta = await this.recordLoginSession(user, {
      deviceId,
      deviceName: deviceName || matched.deviceName || 'Thiết bị tin cậy',
      ipAddress,
      userAgent,
      authMethod: 'TRUSTED_BIOMETRIC',
      trustDevice: false,
    });

    const sanitizedTrusted = sanitizeUser(user);
    return {
      user: {
        ...sanitizedTrusted,
        security: this.mergeSecurity(user, await this.ensureSecurity(user._id)),
      },
      token: this.generateToken(user, sessionMeta.sessionId),
      refreshToken: sessionMeta.refreshToken,
      sessionId: sessionMeta.sessionId,
      needsProfileSetup: false,
      message: 'Đăng nhập nhanh bằng thiết bị tin cậy thành công!',
    };
  }

  async googleMock(payload) {
    if (process.env.ALLOW_DEV_GOOGLE_MOCK !== 'true') {
      throw new AppError(
        'Đăng nhập giả lập không xác thực đã bị tắt vì lý do bảo mật. Vui lòng dùng Gmail OTP 6 số hoặc Google ID Token hợp lệ.',
        403,
      );
    }
    const email = normalizeEmail(payload.email);
    ensure(email, 'Email is required');

    let user = await User.findOne({ email });
    if (!user) {
      const { firstName, lastName } = splitFullName(payload.name || 'Google User');
      user = await User.create({
        fullName: [firstName, lastName].filter(Boolean).join(' ').trim() || 'Google User',
        firstName: firstName || 'Google',
        lastName: lastName || 'User',
        email,
        phoneNumber: null,
        avatar: payload.avatar || null,
        authProvider: 'google',
        isActive: true,
        isVerified: true,
        trustScore: 5,
        rescuesCount: 0,
        isKycVerified: false,
        timerIntervalMinutes: 24 * 60,
        lastCheckinTime: new Date(),
        nextDeadline: new Date(Date.now() + 24 * 60 * 60 * 1000),
        currentStatus: 'SAFE',
        role: 'user',
        quietHoursStart: '23:00',
        quietHoursEnd: '06:00',
        falseAlertGraceMinutes: 7,
      });
      await this.ensureSafeId(user);
      await user.save();
      await this.ensureSecurity(user._id);
    } else {
      user.isVerified = true;
      user.lastLoginAt = new Date();
      await this.ensureSafeId(user);
      if (payload.avatar) {
        user.avatar = payload.avatar;
      }
      await user.save();
    }

    return {
      user: {
        ...sanitizeUser(user),
        security: this.mergeSecurity(user, await this.ensureSecurity(user._id)),
      },
      token: this.generateToken(user),
    };
  }

  async googleAuth(payload) {
    const idToken = payload?.idToken ? String(payload.idToken).trim() : '';
    if (!idToken) {
      throw new AppError(
        'Yêu cầu Google ID Token xác thực hợp lệ. Vui lòng đăng nhập bằng mã OTP gửi về hộp thư Gmail thật để bảo vệ tài khoản.',
        401,
      );
    }

    // Xác thực trực tiếp chữ ký Google ID Token với máy chủ Google OAuth2
    let tokenInfo = null;
    try {
      const resp = await fetch(
        `https://oauth2.googleapis.com/tokeninfo?id_token=${encodeURIComponent(idToken)}`,
        { signal: AbortSignal.timeout(8000) },
      );
      if (!resp.ok) {
        throw new AppError('Google ID Token không hợp lệ hoặc đã hết hạn.', 401);
      }
      tokenInfo = await resp.json();
    } catch (err) {
      if (err instanceof AppError) throw err;
      throw new AppError('Không thể xác minh Google ID Token lúc này. Hãy dùng đăng nhập Gmail OTP.', 503);
    }

    const expectedClientId =
      process.env.GOOGLE_WEB_CLIENT_ID || process.env.GOOGLE_CLIENT_ID || '';
    if (expectedClientId && tokenInfo.aud !== expectedClientId) {
      throw new AppError('Google ID Token không khớp ứng dụng SafeSolo.', 401);
    }
    if (String(tokenInfo.email_verified) !== 'true' || !tokenInfo.email) {
      throw new AppError('Tài khoản Google chưa xác minh địa chỉ email.', 401);
    }

    const email = normalizeEmail(tokenInfo.email);
    let user = await User.findOne({ email });
    if (!user) {
      const displayName = tokenInfo.name || email.split('@')[0];
      const { firstName, lastName } = splitFullName(displayName);
      user = await User.create({
        fullName: displayName,
        firstName: firstName || 'Gmail',
        lastName: lastName || 'User',
        email,
        googleId: tokenInfo.sub || null,
        phoneNumber: null,
        avatar: tokenInfo.picture || null,
        authProvider: 'google',
        isActive: true,
        isVerified: true,
        trustScore: 5,
        rescuesCount: 0,
        isKycVerified: false,
        timerIntervalMinutes: 24 * 60,
        lastCheckinTime: new Date(),
        nextDeadline: new Date(Date.now() + 24 * 60 * 60 * 1000),
        currentStatus: 'SAFE',
        role: 'user',
        quietHoursStart: '23:00',
        quietHoursEnd: '06:00',
        falseAlertGraceMinutes: 7,
      });
      await this.ensureSecurity(user._id);
    } else {
      ensure(user.isActive !== false, 'Tài khoản đã bị vô hiệu hóa.', 403);
      user.isVerified = true;
      user.lastLoginAt = new Date();
      if (tokenInfo.sub && !user.googleId) user.googleId = tokenInfo.sub;
      if (tokenInfo.picture && !user.avatar) user.avatar = tokenInfo.picture;
    }

    await this.ensureSafeId(user);
    const sessionMeta = await this.recordLoginSession(user, {
      deviceId: payload.deviceId || null,
      deviceName: payload.deviceName || 'SafeSolo Mobile',
      ipAddress: payload.ipAddress || '127.0.0.1',
      userAgent: payload.userAgent || '',
      authMethod: 'GOOGLE_OAUTH',
      trustDevice: Boolean(payload.trustDevice),
    });

    const sanitizedGoogle = sanitizeUser(user);
    return {
      user: {
        ...sanitizedGoogle,
        security: this.mergeSecurity(user, await this.ensureSecurity(user._id)),
      },
      token: this.generateToken(user, sessionMeta.sessionId),
      refreshToken: sessionMeta.refreshToken,
      sessionId: sessionMeta.sessionId,
      trustedDeviceToken: sessionMeta.trustedDeviceToken,
      needsProfileSetup: !sanitizedGoogle.isProfileSetup,
    };
  }

  async telegramSendOtp(identifier) {
    ensure(identifier, 'Telegram Chat ID, Phone or Email is required');
    const cleanId = String(identifier).trim();

    let user = await User.findOne({
      $or: [
        { telegramChatId: cleanId },
        { phoneNumber: cleanId },
        { email: cleanId.toLowerCase() },
        { telegramUsername: cleanId.replace(/^@/, '') },
      ],
    });

    if (user?.otpLockUntil && new Date(user.otpLockUntil).getTime() > Date.now()) {
      const mins = Math.max(1, Math.ceil((new Date(user.otpLockUntil).getTime() - Date.now()) / 60000));
      throw new AppError(`Xác thực OTP tạm khóa do nhập sai nhiều lần. Thử lại sau ${mins} phút.`, 423);
    }

    const otp = this.generateOTP();

    if (!user) {
      user = await User.create({
        fullName: `Telegram User (${cleanId})`,
        phoneNumber: cleanId.startsWith('+') || /^\d+$/.test(cleanId) ? cleanId : null,
        telegramChatId: cleanId,
        authProvider: 'telegram',
        isActive: true,
        isVerified: false,
        otpCode: null,
        otpExpiresAt: new Date(Date.now() + OTP_TTL_MS),
        otpFailedAttempts: 0,
        otpLastSentAt: new Date(),
        trustScore: 5,
        rescuesCount: 0,
        role: 'user',
        nextDeadline: new Date(Date.now() + 24 * 60 * 60 * 1000),
      });
      user.otpCodeHash = this.hashSecret(`otp:${user._id}`, otp);
      await this.ensureSafeId(user);
      await user.save();
      await this.ensureSecurity(user._id);
    } else {
      user.otpCode = null;
      user.otpCodeHash = this.hashSecret(`otp:${user._id}`, otp);
      user.otpExpiresAt = new Date(Date.now() + OTP_TTL_MS);
      user.otpFailedAttempts = 0;
      user.otpLastSentAt = new Date();
      if (!user.telegramChatId) {
        user.telegramChatId = cleanId;
      }
      await user.save();
    }

    const teleResult = await telegramBotService.sendOtp(
      user.telegramChatId || cleanId,
      otp,
      user.fullName || 'Bạn',
    );

    return {
      success: true,
      identifier: cleanId,
      expiresInSeconds: Math.floor(OTP_TTL_MS / 1000),
      cooldownSeconds: Math.floor(OTP_COOLDOWN_MS / 1000),
      ...this.includeOtpPreview(otp),
      message: 'Mã xác thực OTP đã được gửi đến Telegram của bạn.',
      telegram: teleResult,
    };
  }

  async telegramVerifyOtp(identifier, otp, meta = {}) {
    ensure(identifier, 'Identifier is required');
    ensure(otp, 'OTP code is required');
    const cleanId = String(identifier).trim();

    const user = await User.findOne({
      $or: [
        { telegramChatId: cleanId },
        { phoneNumber: cleanId },
        { email: cleanId.toLowerCase() },
        { telegramUsername: cleanId.replace(/^@/, '') },
      ],
    });

    if (!user) {
      throw new AppError('Không tìm thấy tài khoản Telegram tương ứng', 404);
    }

    if (user.otpLockUntil && new Date(user.otpLockUntil).getTime() > Date.now()) {
      const mins = Math.max(1, Math.ceil((new Date(user.otpLockUntil).getTime() - Date.now()) / 60000));
      throw new AppError(`Xác thực OTP tạm khóa. Vui lòng thử lại sau ${mins} phút.`, 423);
    }

    ensure(user.otpCodeHash || user.otpCode, 'Chưa yêu cầu mã OTP. Vui lòng gửi lại yêu cầu.', 400);
    ensure(
      user.otpExpiresAt && new Date(user.otpExpiresAt).getTime() >= Date.now(),
      'Mã OTP đã hết hạn (5 phút). Vui lòng lấy mã mới.',
      400,
    );

    const cleanOtp = String(otp).trim();
    const isMatched = user.otpCodeHash
      ? this.verifyHashedSecret(`otp:${user._id}`, cleanOtp, user.otpCodeHash)
      : String(user.otpCode).trim() === cleanOtp;

    if (!isMatched) {
      user.otpFailedAttempts = (user.otpFailedAttempts || 0) + 1;
      if (user.otpFailedAttempts >= OTP_MAX_ATTEMPTS) {
        user.otpLockUntil = new Date(Date.now() + OTP_LOCK_MS);
        user.otpCode = null;
        user.otpCodeHash = null;
        await user.save();
        throw new AppError('Nhập sai OTP quá 5 lần. Tài khoản tạm khóa xác thực OTP 15 phút.', 423);
      }
      await user.save();
      throw new AppError(
        `Mã OTP không chính xác. Còn ${OTP_MAX_ATTEMPTS - user.otpFailedAttempts} lần thử.`,
        401,
      );
    }

    user.otpCode = null;
    user.otpCodeHash = null;
    user.otpExpiresAt = null;
    user.otpFailedAttempts = 0;
    user.otpLockUntil = null;
    user.isVerified = true;
    user.lastLoginAt = new Date();
    await this.ensureSafeId(user);

    const sessionMeta = await this.recordLoginSession(user, {
      ...meta,
      authMethod: 'TELEGRAM_OTP',
    });

    const sanitizedTele = sanitizeUser(user);
    return {
      success: true,
      user: {
        ...sanitizedTele,
        security: this.mergeSecurity(user, await this.ensureSecurity(user._id)),
      },
      token: this.generateToken(user, sessionMeta.sessionId),
      refreshToken: sessionMeta.refreshToken,
      sessionId: sessionMeta.sessionId,
      trustedDeviceToken: sessionMeta.trustedDeviceToken,
      needsProfileSetup: !sanitizedTele.isProfileSetup,
      message: 'Đăng nhập qua Telegram thành công!',
    };
  }

  async gmailSendOtp(email, meta = {}) {
    const normalizedEmail = normalizeEmail(email);
    ensure(normalizedEmail && /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(normalizedEmail), 'Vui lòng nhập địa chỉ Gmail hợp lệ');

    let user = await User.findOne({ email: normalizedEmail });
    let isNewUser = false;

    if (user) {
      ensure(user.isActive !== false, 'Tài khoản đã bị vô hiệu hóa. Vui lòng liên hệ quản trị viên.', 403);

      if (user.otpLockUntil && new Date(user.otpLockUntil).getTime() > Date.now()) {
        const remainingMinutes = Math.max(
          1,
          Math.ceil((new Date(user.otpLockUntil).getTime() - Date.now()) / 60000),
        );
        throw new AppError(
          `Tài khoản đang tạm khóa xác thực OTP do nhập sai quá nhiều lần. Vui lòng thử lại sau ${remainingMinutes} phút.`,
          423,
        );
      }

      if (user.otpLastSentAt) {
        const elapsedMs = Date.now() - new Date(user.otpLastSentAt).getTime();
        if (elapsedMs < OTP_COOLDOWN_MS) {
          const retryAfterSeconds = Math.max(1, Math.ceil((OTP_COOLDOWN_MS - elapsedMs) / 1000));
          const err = new AppError(
            `Vui lòng chờ ${retryAfterSeconds} giây trước khi yêu cầu gửi lại mã OTP mới.`,
            429,
          );
          err.details = { retryAfterSeconds };
          throw err;
        }
      }
    }

    const otp = this.generateOTP();
    const magicToken = crypto.randomBytes(24).toString('hex');
    const now = new Date();
    const expiresAt = new Date(now.getTime() + OTP_TTL_MS);

    if (!user) {
      isNewUser = true;
      const localPart = normalizedEmail.split('@')[0].replace(/[._-]+/g, ' ').trim();
      const prettyName = localPart
        .split(/\s+/)
        .filter(Boolean)
        .map((w) => w.charAt(0).toUpperCase() + w.slice(1))
        .join(' ') || 'Người dùng SafeSolo';
      const { firstName, lastName } = splitFullName(prettyName);
      user = await User.create({
        fullName: prettyName,
        firstName: firstName || 'Gmail',
        lastName: lastName || 'User',
        email: normalizedEmail,
        phoneNumber: null,
        authProvider: 'email',
        isActive: true,
        isVerified: false,
        otpCode: null,
        otpExpiresAt: expiresAt,
        otpFailedAttempts: 0,
        otpLastSentAt: now,
        magicLoginExpiresAt: expiresAt,
        trustScore: 5,
        role: 'user',
        nextDeadline: new Date(now.getTime() + 24 * 60 * 60 * 1000),
      });
      user.otpCodeHash = this.hashSecret(`otp:${user._id}`, otp);
      user.magicLoginTokenHash = this.hashSecret(`magic:${user._id}`, magicToken);
      await this.ensureSafeId(user);
      await user.save();
      await this.ensureSecurity(user._id);
    } else {
      user.otpCode = null;
      user.otpCodeHash = this.hashSecret(`otp:${user._id}`, otp);
      user.otpExpiresAt = expiresAt;
      user.otpFailedAttempts = 0;
      user.otpLastSentAt = now;
      user.magicLoginTokenHash = this.hashSecret(`magic:${user._id}`, magicToken);
      user.magicLoginExpiresAt = expiresAt;
      await this.ensureSafeId(user);
      await user.save();
    }

    const publicBase = (
      process.env.PUBLIC_WEB_URL ||
      (process.env.SAFESOLO_SITE_ADDRESS
        ? `https://${String(process.env.SAFESOLO_SITE_ADDRESS).replace(/^https?:\/\//, '')}`
        : 'https://safesolo-102342.eastasia.cloudapp.azure.com')
    ).replace(/\/+$/, '');
    const magicLoginUrl = `${publicBase}/api/auth/gmail-magic?email=${encodeURIComponent(normalizedEmail)}&token=${encodeURIComponent(magicToken)}`;

    const emailDelivery = await emailService.sendLoginOtpEmail(
      normalizedEmail,
      otp,
      fullName(user),
      { ...meta, magicLoginUrl },
    );

    return {
      success: true,
      email: normalizedEmail,
      maskedEmail: this.maskEmail(normalizedEmail),
      isNewUser,
      magicLinkSent: Boolean(emailDelivery?.success),
      expiresInSeconds: Math.floor(OTP_TTL_MS / 1000),
      cooldownSeconds: Math.floor(OTP_COOLDOWN_MS / 1000),
      ...this.includeOtpPreview(otp),
      message: `Đã gửi nút Đăng nhập 1 chạm & mã OTP 6 số tới ${this.maskEmail(normalizedEmail)}. Mở Gmail bấm nút xanh để vào ứng dụng ngay!`,
      emailDelivery: {
        success: Boolean(emailDelivery?.success),
        mode: emailDelivery?.mode || 'unknown',
      },
    };
  }

  getGoogleClientConfig() {
    const webClientId = String(
      process.env.GOOGLE_WEB_CLIENT_ID || process.env.GOOGLE_CLIENT_ID || '',
    ).trim();
    return {
      enabled: webClientId.length > 10 && webClientId.includes('.apps.googleusercontent.com'),
      webClientId,
    };
  }

  async verifyMagicLogin(email, magicToken, meta = {}) {
    const normalizedEmail = normalizeEmail(email);
    const cleanToken = String(magicToken || '').trim();
    ensure(normalizedEmail && cleanToken.length >= 24, 'Liên kết đăng nhập không hợp lệ.', 400);

    const user = await User.findOne({ email: normalizedEmail });
    ensure(user, 'Không tìm thấy tài khoản Gmail tương ứng.', 404);
    ensure(user.isActive !== false, 'Tài khoản đã bị vô hiệu hóa.', 403);
    ensure(
      user.magicLoginTokenHash && user.magicLoginExpiresAt,
      'Liên kết đăng nhập đã được sử dụng hoặc chưa được yêu cầu.',
      400,
    );
    ensure(
      new Date(user.magicLoginExpiresAt).getTime() >= Date.now(),
      'Liên kết đăng nhập đã hết hạn (5 phút). Vui lòng chạm lại nút Gmail trong ứng dụng.',
      400,
    );

    const matched = this.verifyHashedSecret(`magic:${user._id}`, cleanToken, user.magicLoginTokenHash);
    if (!matched) {
      throw new AppError('Liên kết đăng nhập không hợp lệ hoặc đã bị thu hồi.', 401);
    }

    // Burn single-use tokens
    user.magicLoginTokenHash = null;
    user.magicLoginExpiresAt = null;
    user.otpCode = null;
    user.otpCodeHash = null;
    user.otpExpiresAt = null;
    user.otpFailedAttempts = 0;
    user.otpLockUntil = null;
    user.isVerified = true;
    user.lastLoginAt = new Date();
    await this.ensureSafeId(user);

    const sessionMeta = await this.recordLoginSession(user, {
      ...meta,
      authMethod: 'GMAIL_MAGIC_LINK',
      trustDevice: meta.trustDevice !== false,
    });

    const sanitizedMagic = sanitizeUser(user);
    return {
      user: {
        ...sanitizedMagic,
        security: this.mergeSecurity(user, await this.ensureSecurity(user._id)),
      },
      token: this.generateToken(user, sessionMeta.sessionId),
      refreshToken: sessionMeta.refreshToken,
      sessionId: sessionMeta.sessionId,
      trustedDeviceToken: sessionMeta.trustedDeviceToken,
      isNewDevice: sessionMeta.isNewDevice,
      needsProfileSetup: !sanitizedMagic.isProfileSetup,
      message: 'Đăng nhập 1 chạm qua Gmail thành công!',
    };
  }

  async getProfile(userId) {
    const user = await User.findById(userId);
    if (!user) {
      throw new AppError('User not found', 404);
    }

    const [guardiansCount, emergencyMemos, security] = await Promise.all([
      GuardianRelationship.countDocuments({
        status: 'ACCEPTED',
        $or: [{ requesterId: userId }, { guardianId: userId }],
      }),
      EmergencyMemo.find({ victimId: userId }).sort({ createdAt: -1 }).limit(50).lean(),
      this.ensureSecurity(userId),
    ]);

    return {
      ...sanitizeUser(user),
      guardiansCount,
      emergencyMemos,
      security: this.mergeSecurity(user, security),
    };
  }

  async updateProfile(userId, updateData) {
    const user = await User.findById(userId);
    if (!user) {
      throw new AppError('User not found', 404);
    }

    const fields = ['firstName', 'lastName', 'dateOfBirth', 'gender', 'avatar', 'batteryLevel'];
    for (const field of fields) {
      if (Object.prototype.hasOwnProperty.call(updateData, field)) {
        user[field] = updateData[field];
      }
    }
    if (Object.prototype.hasOwnProperty.call(updateData, 'fullName') && updateData.fullName) {
      const trimmed = String(updateData.fullName).trim();
      user.fullName = trimmed;
      const parts = splitFullName(trimmed);
      if (parts.firstName) user.firstName = parts.firstName;
      if (parts.lastName) user.lastName = parts.lastName;
    }
    const sensitivePatch = {};
    let hasSensitiveUpdate = false;
    if (Object.prototype.hasOwnProperty.call(updateData, 'approxAddress')) {
      sensitivePatch.approxAddress = updateData.approxAddress || null;
      hasSensitiveUpdate = true;
    }
    if (Array.isArray(updateData.emergencyContacts)) {
      const normalizedContacts = updateData.emergencyContacts
        .filter((c) => c && c.name && c.phone)
        .map((c) => ({
          name: String(c.name).trim(),
          phone: String(c.phone).trim(),
          relation: String(c.relation || 'Người thân').trim(),
        }));
      sensitivePatch.emergencyContacts = normalizedContacts;
      user.emergencyContacts = normalizedContacts;
      user.emergencyContactPhones = normalizedContacts.map((c) => c.phone);
      hasSensitiveUpdate = true;
    }
    if (hasSensitiveUpdate) {
      const currentSensitive = decryptUserSensitivePayload(user);
      Object.assign(
        user,
        buildEncryptedUserSensitiveUpdate(userId, {
          ...currentSensitive,
          ...sensitivePatch,
        }),
      );
    }
    let nextPhone = null;
    if (Object.prototype.hasOwnProperty.call(updateData, 'phone')) {
      nextPhone = updateData.phone ? String(updateData.phone).trim() : null;
    }
    if (Object.prototype.hasOwnProperty.call(updateData, 'phoneNumber')) {
      nextPhone = updateData.phoneNumber ? String(updateData.phoneNumber).trim() : null;
    }
    if (Object.prototype.hasOwnProperty.call(updateData, 'phone') || Object.prototype.hasOwnProperty.call(updateData, 'phoneNumber')) {
      if (nextPhone) {
        const phoneOwner = await User.findOne({ phoneNumber: nextPhone, _id: { $ne: user._id } }).select('_id').lean();
        if (phoneOwner) {
          throw new AppError('Số điện thoại này đã được liên kết với một tài khoản SafeSolo khác.', 409);
        }
      }
      user.phoneNumber = nextPhone;
    }
    if (Object.prototype.hasOwnProperty.call(updateData, 'isProfileSetup')) {
      user.isProfileSetup = Boolean(updateData.isProfileSetup);
      if (user.isProfileSetup && !user.profileCompletedAt) {
        user.profileCompletedAt = new Date();
      }
    } else if (nextPhone || (Array.isArray(updateData.emergencyContacts) && updateData.emergencyContacts.length > 0)) {
      user.isProfileSetup = true;
      if (!user.profileCompletedAt) {
        user.profileCompletedAt = new Date();
      }
    }
    if (Object.prototype.hasOwnProperty.call(updateData, 'timerIntervalMinutes') && updateData.timerIntervalMinutes) {
      const mins = Number(updateData.timerIntervalMinutes);
      if (Number.isFinite(mins) && mins >= 1) {
        user.timerIntervalMinutes = mins;
        user.nextDeadline = new Date(Date.now() + mins * 60 * 1000);
      }
    }
    if (user.firstName || user.lastName) {
      user.fullName = [user.firstName, user.lastName].filter(Boolean).join(' ').trim() || user.fullName;
    }
    await this.ensureSafeId(user);
    await user.save();
    return {
      ...sanitizeUser(user),
      security: this.mergeSecurity(user, await this.ensureSecurity(userId)),
    };
  }

  async updateSettings(userId, payload) {
    const user = await User.findById(userId);
    if (!user) {
      throw new AppError('User not found', 404);
    }
    const security = await this.ensureSecurity(userId);

    if (Object.prototype.hasOwnProperty.call(payload, 'graceHours')) {
      const graceHours = Number(payload.graceHours || 24);
      user.timerIntervalMinutes = graceHours * 60;
      user.nextDeadline = new Date(Date.now() + graceHours * 60 * 60 * 1000);
    }
    if (Object.prototype.hasOwnProperty.call(payload, 'stealthMode')) {
      security.stealthMode = Boolean(payload.stealthMode);
    }
    if (Object.prototype.hasOwnProperty.call(payload, 'highContrast')) {
      user.highContrast = Boolean(payload.highContrast);
    }
    if (Object.prototype.hasOwnProperty.call(payload, 'autoWipeEnabled')) {
      if (!payload.autoWipeEnabled) {
        security.autoWipeDays = 0;
      }
    }
    if (Object.prototype.hasOwnProperty.call(payload, 'autoWipeDays')) {
      security.autoWipeDays = Number(payload.autoWipeDays || 0);
    }
    if (Object.prototype.hasOwnProperty.call(payload, 'quietHoursStart')) {
      user.quietHoursStart = payload.quietHoursStart;
    }
    if (Object.prototype.hasOwnProperty.call(payload, 'quietHoursEnd')) {
      user.quietHoursEnd = payload.quietHoursEnd;
    }
    if (Object.prototype.hasOwnProperty.call(payload, 'falseAlertGraceMinutes')) {
      user.falseAlertGraceMinutes = Number(payload.falseAlertGraceMinutes || 0);
    }
    if (Object.prototype.hasOwnProperty.call(payload, 'pillReminder')) {
      user.pillReminder = Boolean(payload.pillReminder);
    }
    if (Object.prototype.hasOwnProperty.call(payload, 'pillTime')) {
      user.pillTime = payload.pillTime;
    }
    // Nhóm 31 P0: Cấm đặt Real PIN trùng với Duress PIN (tránh nhập nhầm làm lộ chế độ cưỡng bức!)
    const hasNewReal = Object.prototype.hasOwnProperty.call(payload, 'realPin') && String(payload.realPin || '').trim().length > 0;
    const hasNewDuress = Object.prototype.hasOwnProperty.call(payload, 'duressPin') && String(payload.duressPin || '').trim().length > 0;
    if (hasNewReal && hasNewDuress && String(payload.realPin).trim() === String(payload.duressPin).trim()) {
      throw new AppError('Mã PIN thật và Mã PIN cưỡng bức (Duress PIN) tuyệt đối không được giống nhau.', 400);
    }
    if (hasNewReal && !hasNewDuress && user.duressPin) {
      const { verifyPin } = require('../lib/securityCrypto');
      if (await verifyPin(String(payload.realPin).trim(), user.duressPin)) {
        throw new AppError('Mã PIN thật không được trùng với Mã PIN cưỡng bức hiện tại.', 400);
      }
    }
    if (hasNewDuress && !hasNewReal && user.realPin) {
      const { verifyPin } = require('../lib/securityCrypto');
      if (await verifyPin(String(payload.duressPin).trim(), user.realPin)) {
        throw new AppError('Mã PIN cưỡng bức không được trùng với Mã PIN thật hiện tại.', 400);
      }
    }
    if (Object.prototype.hasOwnProperty.call(payload, 'realPin')) {
      user.realPin = await hashPin(payload.realPin || '');
    }
    if (Object.prototype.hasOwnProperty.call(payload, 'duressPin')) {
      user.duressPin = await hashPin(payload.duressPin || '');
    }

    await Promise.all([user.save(), security.save()]);
    return {
      ...sanitizeUser(user),
      settings: {
        graceHours: Math.max(1, Math.round(Number(user.timerIntervalMinutes || 1440) / 60)),
        security: this.mergeSecurity(user, security),
      },
    };
  }

  async getBootstrap(userId) {
    const [profile, relationships] = await Promise.all([
      this.getProfile(userId),
      GuardianRelationship.find({ status: 'ACCEPTED', requesterId: userId }).lean(),
    ]);

    const guardianIds = relationships.map((item) => item.guardianId);
    const guardians = guardianIds.length ? await User.find({ _id: { $in: guardianIds } }).lean() : [];
    const guardianMap = new Map(guardians.map((item) => [item._id, sanitizeUser(item)]));

    return {
      user: profile,
      guardians: relationships
        .map((item) => ({
          relationshipId: item._id,
          escalationLevel: item.escalationLevel,
          guardianConfirmedAt: item.guardianConfirmedAt,
          user: guardianMap.get(item.guardianId) || null,
        }))
        .filter((item) => item.user),
      permissionsGranted: true,
      onboarded: true,
      security: profile.security,
    };
  }

  async deactivateAccount(userId) {
    const user = await User.findById(userId);
    if (!user) {
      throw new AppError('User not found', 404);
    }
    user.isActive = false;
    await user.save();
    return { message: 'Account deactivated successfully' };
  }

  async loginWithPassword({ identifier, password, deviceId, deviceName, trustDevice, ipAddress, userAgent }) {
    ensure(identifier && String(identifier).trim(), 'Vui lòng nhập Email, Số điện thoại hoặc Tên tài khoản');
    ensure(password, 'Vui lòng nhập mật khẩu');

    const cleanId = String(identifier).trim();
    const normalized = normalizeEmail(cleanId);

    const user = await User.findOne({
      $or: [
        { email: normalized },
        { phoneNumber: cleanId },
        { fullName: cleanId },
      ],
    });

    if (!user) {
      throw new AppError('Tài khoản không tồn tại trong hệ sinh thái SafeSolo', 404);
    }

    ensure(user.isActive !== false, 'Tài khoản đã bị vô hiệu hóa. Vui lòng liên hệ quản trị viên.', 403);

    // Kiểm tra tự động tạm khóa do Brute-force
    if (user.lockUntil && new Date(user.lockUntil).getTime() > Date.now()) {
      const remainingMinutes = Math.max(1, Math.ceil((new Date(user.lockUntil).getTime() - Date.now()) / 60000));
      throw new AppError(
        `Tài khoản đang bị tạm khóa an ninh do nhập sai mật khẩu quá 5 lần liên tiếp. Vui lòng thử lại sau ${remainingMinutes} phút hoặc dùng tính năng 'Quên mật khẩu'.`,
        423,
      );
    }

    if (!user.password) {
      throw new AppError(
        'Tài khoản này đăng nhập không mật khẩu qua Gmail OTP. Vui lòng dùng tab Gmail OTP hoặc bấm "Quên mật khẩu" để tạo mật khẩu riêng.',
        400,
      );
    }

    const isValid = await bcrypt.compare(password, user.password);

    if (!isValid) {
      user.failedLoginAttempts = (user.failedLoginAttempts || 0) + 1;
      if (user.failedLoginAttempts >= 5) {
        user.lockUntil = new Date(Date.now() + 15 * 60 * 1000);
        await user.save();
        await createAlertEvent({
          userId: user._id,
          level: 'WARNING',
          status: 'LOCKED',
          source: 'SYSTEM',
          title: 'Khóa tài khoản tạm thời',
          message: `Tài khoản ${fullName(user)} bị tạm khóa 15 phút do nhập sai mật khẩu 5 lần`,
          metadata: { ipAddress, deviceName },
        });
        throw new AppError(
          'Tài khoản đã bị tạm khóa 15 phút do nhập sai mật khẩu 5 lần liên tiếp để ngăn chặn dò quét tự động.',
          423,
        );
      }
      await user.save();
      const remaining = 5 - user.failedLoginAttempts;
      throw new AppError(
        `Mật khẩu không chính xác. Bạn còn ${remaining} lần thử trước khi tài khoản bị tạm khóa.`,
        401,
      );
    }

    // Đăng nhập thành công -> Reset brute-force counter
    user.failedLoginAttempts = 0;
    user.lockUntil = null;
    user.lastLoginAt = new Date();
    await this.ensureSafeId(user);

    const sessionMeta = await this.recordLoginSession(user, {
      deviceId,
      deviceName: deviceName || 'Thiết bị di động',
      ipAddress,
      userAgent,
      authMethod: 'PASSWORD',
      trustDevice: Boolean(trustDevice),
    });

    const token = this.generateToken(user, sessionMeta.sessionId);
    const sanitizedPwd = sanitizeUser(user);
    return {
      user: {
        ...sanitizedPwd,
        security: this.mergeSecurity(user, await this.ensureSecurity(user._id)),
      },
      token,
      refreshToken: sessionMeta.refreshToken,
      sessionId: sessionMeta.sessionId,
      trustedDeviceToken: sessionMeta.trustedDeviceToken,
      isNewDevice: sessionMeta.isNewDevice,
      needsProfileSetup: false,
      message: 'Đăng nhập thành công.',
    };
  }

  async forgotPassword({ identifier, channel = 'auto' }) {
    ensure(identifier && String(identifier).trim(), 'Vui lòng nhập Email, Số điện thoại hoặc tài khoản Telegram để khôi phục');
    const cleanId = String(identifier).trim();
    const normalized = normalizeEmail(cleanId);

    const user = await User.findOne({
      $or: [
        { email: normalized },
        { phoneNumber: cleanId },
        { fullName: cleanId },
        { telegramChatId: cleanId },
        { telegramUsername: cleanId.replace(/^@/, '') },
      ],
    });

    if (!user) {
      throw new AppError('Không tìm thấy tài khoản tương ứng với thông tin đã nhập', 404);
    }

    const resetOtp = this.generateOTP();
    user.resetPasswordToken = this.hashSecret(`reset:${user._id}`, resetOtp);
    user.resetPasswordExpires = new Date(Date.now() + 15 * 60 * 1000); // 15 phút
    await user.save();

    await createAlertEvent({
      userId: user._id,
      level: 'INFO',
      status: 'FORGOT_PASSWORD_REQUESTED',
      source: 'USER',
      title: 'Yêu cầu khôi phục mật khẩu',
      message: `Người dùng yêu cầu mã đặt lại mật khẩu cho tài khoản ${fullName(user)}`,
      metadata: { identifier: cleanId, channel },
    });

    const dispatchedChannels = [];
    let emailResult = null;
    let teleResult = null;

    // 1. Gửi qua Gmail nếu kênh là 'email' hoặc 'auto' (hoặc người dùng nhập email)
    const targetEmail = user.email || (cleanId.includes('@') ? cleanId : null);
    if ((channel === 'email' || channel === 'auto' || cleanId.includes('@')) && targetEmail) {
      emailResult = await emailService.sendPasswordResetEmail(targetEmail, resetOtp, fullName(user));
      dispatchedChannels.push(`Gmail (${this.maskEmail(targetEmail)})`);
    }

    // 2. Gửi qua Telegram nếu kênh là 'telegram' hoặc 'auto' (hoặc người dùng nhập @username hoặc có telegramChatId)
    const targetTele = user.telegramChatId || user.telegramUsername || (cleanId.startsWith('@') || /^-?\d+$/.test(cleanId) ? cleanId : null);
    if ((channel === 'telegram' || channel === 'auto' || cleanId.startsWith('@') || /^-?\d+$/.test(cleanId)) && targetTele) {
      teleResult = await telegramBotService.sendPasswordResetCode(targetTele, resetOtp, fullName(user));
      dispatchedChannels.push(`Telegram (@${telegramBotService.botUsername})`);
    }

    let channelMsg = '';
    if (dispatchedChannels.length > 0) {
      channelMsg = `Mã xác nhận khôi phục 6 số đã được gửi qua ${dispatchedChannels.join(' và ')}.`;
    } else {
      channelMsg = 'Tài khoản chưa liên kết Gmail hoặc Telegram để nhận mã khôi phục.';
    }

    return {
      success: true,
      message: channelMsg,
      channels: dispatchedChannels,
      emailResult: emailResult ? { success: Boolean(emailResult.success), mode: emailResult.mode } : null,
      telegramResult: teleResult ? { success: Boolean(teleResult.success) } : null,
      ...(process.env.ALLOW_OTP_PREVIEW === 'true' && !emailService.isConfigured
        ? { resetCodePreview: resetOtp }
        : {}),
    };
  }

  async resetPassword({ identifier, resetCode, newPassword }) {
    ensure(identifier && String(identifier).trim(), 'Vui lòng nhập Email hoặc Số điện thoại');
    ensure(resetCode && String(resetCode).trim(), 'Vui lòng nhập mã khôi phục 6 số');
    ensure(newPassword && String(newPassword).length >= 6, 'Mật khẩu mới phải có ít nhất 6 ký tự');

    const cleanId = String(identifier).trim();
    const normalized = normalizeEmail(cleanId);

    const user = await User.findOne({
      $or: [
        { email: normalized },
        { phoneNumber: cleanId },
        { fullName: cleanId },
      ],
    });

    if (!user) {
      throw new AppError('Tài khoản không tồn tại', 404);
    }

    const lockKey = String(user._id);
    if (!this._resetOtpFailures) {
      this._resetOtpFailures = new Map();
    }
    const nowMs = Date.now();
    const failRec = this._resetOtpFailures.get(lockKey);
    if (failRec && failRec.lockedUntil && nowMs < failRec.lockedUntil) {
      throw new AppError(
        'Nhập sai mã khôi phục quá nhiều lần. Vui lòng yêu cầu mã mới sau 15 phút.',
        429,
      );
    }

    ensure(user.resetPasswordToken, 'Không có yêu cầu khôi phục mật khẩu nào đang chờ xác nhận', 400);
    ensure(
      user.resetPasswordExpires && new Date(user.resetPasswordExpires).getTime() >= nowMs,
      'Mã khôi phục đã hết hạn (quá 15 phút). Vui lòng gửi lại yêu cầu.',
      400,
    );
    const cleanCode = String(resetCode).trim();
    const isCodeValid = this.verifyHashedSecret(`reset:${user._id}`, cleanCode, user.resetPasswordToken);
    if (!isCodeValid) {
      const count = (failRec && nowMs < (failRec.windowEnd || 0) ? failRec.count : 0) + 1;
      const nextRec = {
        count,
        windowEnd: nowMs + 15 * 60 * 1000,
        lockedUntil: count >= 5 ? nowMs + 15 * 60 * 1000 : 0,
      };
      this._resetOtpFailures.set(lockKey, nextRec);
      if (count >= 5) {
        user.resetPasswordToken = null;
        user.resetPasswordExpires = null;
        await user.save().catch(() => {});
        throw new AppError(
          'Nhập sai mã khôi phục quá nhiều lần. Mã đã bị hủy, vui lòng yêu cầu mã mới sau 15 phút.',
          429,
        );
      }
      throw new AppError('Mã xác nhận khôi phục không chính xác', 400);
    }
    this._resetOtpFailures.delete(lockKey);

    user.password = await bcrypt.hash(newPassword, 10);
    user.resetPasswordToken = null;
    user.resetPasswordExpires = null;
    user.failedLoginAttempts = 0;
    user.lockUntil = null;
    user.tokenVersion = Number(user.tokenVersion || 0) + 1;
    // Thu hồi thiết bị tin cậy cũ khi đổi mật khẩu để bảo vệ tuyệt đối
    if (Array.isArray(user.trustedDevices)) {
      user.trustedDevices = user.trustedDevices.map((d) => ({
        ...d.toObject?.() || d,
        revoked: true,
      }));
    }
    await user.save();
    emitDomainEvent(DOMAIN_EVENTS.AUTH_SESSION_REVOKED, { userId: String(user._id), reason: 'LOGOUT_ALL' });
    this.disconnectUserSockets(String(user._id));

    await createAlertEvent({
      userId: user._id,
      level: 'INFO',
      status: 'PASSWORD_RESET_SUCCESS',
      source: 'USER',
      title: 'Đặt lại mật khẩu thành công',
      message: `Mật khẩu tài khoản ${fullName(user)} đã được thay đổi an toàn`,
      metadata: {},
    });

    return {
      success: true,
      message: 'Đặt lại mật khẩu thành công. Bạn có thể đăng nhập ngay với mật khẩu mới.',
    };
  }

  async getActiveSessions(userId) {
    const user = await User.findById(userId);
    if (!user) {
      throw new AppError('User not found', 404);
    }
    let sessions = Array.isArray(user.activeSessions) ? user.activeSessions : [];
    if (sessions.length === 0) {
      sessions = [
        {
          sessionId: crypto.randomUUID(),
          deviceName: 'Thiết bị hiện tại (SafeSolo)',
          authMethod: 'GMAIL_OTP',
          ipAddress: '127.0.0.1',
          userAgent: 'SafeSolo Mobile App',
          lastActiveAt: user.lastLoginAt || new Date(),
          isCurrent: true,
        },
      ];
      user.activeSessions = sessions;
      await user.save();
    }
    return {
      sessions,
    };
  }

  async revokeOtherSessions(userId, currentSessionId, currentDeviceId = null) {
    const user = await User.findById(userId);
    if (!user) {
      throw new AppError('User not found', 404);
    }
    const keptSessionId = currentSessionId || crypto.randomUUID();
    if (Array.isArray(user.activeSessions)) {
      user.activeSessions = user.activeSessions.filter(
        (s) => s.sessionId === keptSessionId || s.isCurrent === true,
      );
    }
    if (Array.isArray(user.trustedDevices)) {
      user.trustedDevices = user.trustedDevices.map((d) => {
        const plain = typeof d.toObject === 'function' ? d.toObject() : d;
        const keep = currentDeviceId && plain.deviceId === currentDeviceId;
        return { ...plain, revoked: !keep };
      });
    }
    user.tokenVersion = Number(user.tokenVersion || 0) + 1;
    if (Array.isArray(user.refreshTokens)) {
      const now = new Date();
      user.refreshTokens = user.refreshTokens.map((entry) => {
        const plain = typeof entry.toObject === 'function' ? entry.toObject() : entry;
        return plain.sessionId === keptSessionId ? plain : { ...plain, revokedAt: plain.revokedAt || now };
      });
    }
    const newRefreshToken = this.issueRefreshTokenForUser(user, keptSessionId, 'Thiết bị hiện tại');
    await user.save();
    this.disconnectUserSockets(String(user._id), keptSessionId);
    const newToken = this.generateToken(user, keptSessionId);
    return {
      success: true,
      token: newToken,
      newToken,
      refreshToken: newRefreshToken,
      tokenVersion: user.tokenVersion,
      message: 'Đã đăng xuất và thu hồi khóa thiết bị tin cậy trên tất cả các thiết bị khác thành công.',
    };
  }

  async refreshAccessToken(rawRefreshToken, meta = {}) {
    const clean = String(rawRefreshToken || '').trim();
    if (!clean) {
      const err = new AppError('Thiếu refreshToken.', 400);
      err.code = 'REFRESH_TOKEN_MISSING';
      throw err;
    }

    let decoded;
    try {
      decoded = jwt.verify(clean, getRefreshTokenSecret());
    } catch (_err) {
      const err = new AppError('Refresh token không hợp lệ hoặc đã hết hạn.', 401);
      err.code = 'REFRESH_TOKEN_INVALID';
      throw err;
    }

    if (!decoded || decoded.tokenType !== 'user_refresh' || !decoded.id || !decoded.sid) {
      const err = new AppError('Refresh token sai phạm vi xác thực.', 401);
      err.code = 'REFRESH_TOKEN_INVALID';
      throw err;
    }

    const user = await User.findById(decoded.id);
    if (!user || user.isActive === false) {
      const err = new AppError('Tài khoản không tồn tại hoặc đã bị khóa.', 401);
      err.code = 'USER_INACTIVE';
      throw err;
    }

    const currentTv = Number(user.tokenVersion || 0);
    if (Number(decoded.tv || 0) !== currentTv) {
      const err = new AppError('Phiên đăng nhập đã bị thu hồi.', 401);
      err.code = 'TOKEN_REVOKED';
      throw err;
    }

    if (Array.isArray(user.revokedSessionIds) && user.revokedSessionIds.includes(decoded.sid)) {
      const err = new AppError('Phiên đăng nhập này đã được đăng xuất.', 401);
      err.code = 'SESSION_REVOKED';
      throw err;
    }

    const now = new Date();
    const tokenHash = this.hashRefreshToken(clean);
    const tokens = Array.isArray(user.refreshTokens) ? user.refreshTokens : [];
    const matched = tokens.find((t) => t.tokenHash === tokenHash);

    if (!matched) {
      const err = new AppError('Refresh token không khớp phiên hoạt động.', 401);
      err.code = 'REFRESH_TOKEN_INVALID';
      throw err;
    }

    if (matched.revokedAt) {
      // Phát hiện tấn công tái sử dụng refresh token -> thu hồi ngay toàn bộ session này!
      const revoked = new Set(Array.isArray(user.revokedSessionIds) ? user.revokedSessionIds : []);
      revoked.add(decoded.sid);
      user.revokedSessionIds = [...revoked].slice(-30);
      user.refreshTokens = tokens.map((entry) => {
        const plain = typeof entry.toObject === 'function' ? entry.toObject() : entry;
        return plain.sessionId === decoded.sid ? { ...plain, revokedAt: plain.revokedAt || now } : plain;
      });
      await user.save();
      emitDomainEvent(DOMAIN_EVENTS.AUTH_SESSION_REVOKED, { userId: String(user._id), sessionId: decoded.sid, reason: 'REFRESH_REUSE' });
      this.disconnectSessionSockets(String(user._id), decoded.sid);
      const err = new AppError('Refresh token đã được sử dụng — phiên đã bị thu hồi để bảo vệ tài khoản.', 401);
      err.code = 'REFRESH_TOKEN_REUSED';
      throw err;
    }

    if (matched.expiresAt && new Date(matched.expiresAt).getTime() <= now.getTime()) {
      const err = new AppError('Refresh token đã hết hạn. Vui lòng đăng nhập lại.', 401);
      err.code = 'REFRESH_TOKEN_EXPIRED';
      throw err;
    }

    // Xoay vòng (Rotate): đánh dấu token cũ đã thu hồi và cấp cặp token mới
    matched.revokedAt = now;
    const nextRefreshToken = this.issueRefreshTokenForUser(
      user,
      decoded.sid,
      meta.deviceName || matched.deviceName || 'Thiết bị SafeSolo',
    );
    await user.save();

    const nextAccessToken = this.generateToken(user, decoded.sid);
    return {
      success: true,
      token: nextAccessToken,
      refreshToken: nextRefreshToken,
      sessionId: decoded.sid,
      tokenVersion: currentTv,
    };
  }

  async logout(userId, currentSessionId = null) {
    const user = await User.findById(userId);
    if (!user) {
      throw new AppError('User not found', 404);
    }

    const now = new Date();
    if (currentSessionId) {
      // Nhóm 62 (P0-A7): Đăng xuất 1 thiết bị CHỈ thu hồi đúng sid — không tăng tokenVersion đá văng thiết bị khác!
      if (Array.isArray(user.activeSessions)) {
        user.activeSessions = user.activeSessions.filter((s) => s.sessionId !== currentSessionId);
      }
      const revoked = new Set(Array.isArray(user.revokedSessionIds) ? user.revokedSessionIds : []);
      revoked.add(currentSessionId);
      user.revokedSessionIds = [...revoked].slice(-30);
      if (Array.isArray(user.refreshTokens)) {
        user.refreshTokens = user.refreshTokens.map((entry) => {
          const plain = typeof entry.toObject === 'function' ? entry.toObject() : entry;
          return plain.sessionId === currentSessionId
            ? { ...plain, revokedAt: plain.revokedAt || now }
            : plain;
        });
      }
      await user.save();
      emitDomainEvent(DOMAIN_EVENTS.AUTH_SESSION_REVOKED, { userId: String(user._id), sessionId: currentSessionId, reason: 'LOGOUT_SINGLE' });
      this.disconnectSessionSockets(String(user._id), currentSessionId);
      return {
        success: true,
        revokedSessionId: currentSessionId,
        tokenVersion: Number(user.tokenVersion || 0),
        message: 'Đã đăng xuất an toàn và thu hồi riêng phiên hiện tại.',
      };
    }

    // Fallback: đăng xuất toàn bộ phiên khi không có currentSessionId
    user.tokenVersion = Number(user.tokenVersion || 0) + 1;
    user.activeSessions = [];
    if (Array.isArray(user.refreshTokens)) {
      user.refreshTokens = user.refreshTokens.map((entry) => {
        const plain = typeof entry.toObject === 'function' ? entry.toObject() : entry;
        return { ...plain, revokedAt: plain.revokedAt || now };
      });
    }
    await user.save();
    emitDomainEvent(DOMAIN_EVENTS.AUTH_SESSION_REVOKED, { userId: String(user._id), reason: 'LOGOUT_ALL' });
    this.disconnectUserSockets(String(user._id));
    return {
      success: true,
      tokenVersion: user.tokenVersion,
      message: 'Đã đăng xuất an toàn và thu hồi toàn bộ phiên đăng nhập.',
    };
  }
}

module.exports = new AuthService();
