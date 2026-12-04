const crypto = require('crypto');
const mongoose = require('mongoose');
const QRCode = require('qrcode');
const User = require('../models/User');
const { sanitizeUser, splitFullName } = require('../lib/utils');

const TG_AUTH_HMAC_SECRET =
  process.env.TELEGRAM_AUTH_HMAC_SECRET ||
  process.env.COMMS_HMAC_SECRET ||
  process.env.JWT_SECRET ||
  'safesolo-tg-qr-auth-secret-2026';

const SESSION_TTL_MS = 5 * 60 * 1000; // 5 phút cho mọi mã QR đăng nhập / liên kết
const FLOW_TTL_MS = 5 * 60 * 1000; // 5 phút cho trạng thái hội thoại trong Bot

const DEFAULT_TELEGRAM_NOTIFICATION_PREFS = Object.freeze({
  enabled: true,
  checkinReminders: true,
  medicationReminders: true,
  journeyAlerts: true,
  securityAlerts: true,
  batteryAndWatchAlerts: true,
  hazardAlerts: true,
  familyPings: true,
  officialDocuments: true,
  weeklyDigest: true,
  respectQuietHours: true,
});

// In-memory TTL stores (nhanh, single-use, tự dọn rác định kỳ)
const appQrSessions = new Map(); // sessionId -> session object
const nonceToSessionId = new Map(); // nonce -> sessionId
const botQrTokens = new Map(); // nonce -> bot QR entry
const chatFlowStates = new Map(); // chatId -> { step, data, expiresAt }

const sessionStats = {
  appQrSessionsCreated: 0,
  appQrSessionsApproved: 0,
  botQrGenerated: 0,
  botQrClaimed: 0,
  directBotLogins: 0,
};

function getBotUsername() {
  return String(process.env.TELEGRAM_BOT_USERNAME || 'SFESOLOBot').replace(/^@/, '').trim() || 'SFESOLOBot';
}

function normalizeTelegramNotificationPrefs(input = {}) {
  const src = input && typeof input.toObject === 'function' ? input.toObject() : input || {};
  const normalized = {};
  for (const key of Object.keys(DEFAULT_TELEGRAM_NOTIFICATION_PREFS)) {
    normalized[key] =
      typeof src[key] === 'boolean' ? src[key] : DEFAULT_TELEGRAM_NOTIFICATION_PREFS[key];
  }
  return normalized;
}

function signNonce(prefix, nonce, extra = '') {
  return crypto
    .createHmac('sha256', TG_AUTH_HMAC_SECRET)
    .update(`${prefix}:${nonce}:${extra}`)
    .digest('hex')
    .slice(0, 8);
}

function pruneExpired() {
  const now = Date.now();
  for (const [sid, s] of appQrSessions.entries()) {
    if (s.expiresAt <= now) {
      appQrSessions.delete(sid);
      nonceToSessionId.delete(s.nonce);
    }
  }
  for (const [nonce, entry] of botQrTokens.entries()) {
    if (entry.expiresAt <= now) {
      botQrTokens.delete(nonce);
    }
  }
  for (const [chatId, state] of chatFlowStates.entries()) {
    if (state.expiresAt <= now) {
      chatFlowStates.delete(chatId);
    }
  }
}

/**
 * Sinh ảnh PNG Mã QR 100% offline (không gọi dịch vụ ngoài, đảm bảo bảo mật token tuyệt đối).
 */
async function generateQrPngBuffer(payload, width = 380) {
  return QRCode.toBuffer(String(payload || ''), {
    type: 'png',
    width,
    margin: 2,
    errorCorrectionLevel: 'M',
    color: {
      dark: '#0f172a',
      light: '#ffffff',
    },
  });
}

/**
 * LUỒNG 1: App Mobile tạo phiên QR / Deep-Link để người dùng mở @SFESOLOBot xác nhận 1 chạm.
 */
function createAppQrSession({
  mode = 'LOGIN',
  userId = null,
  deviceName = 'SafeSolo Mobile',
  deviceId = null,
  ipAddress = '127.0.0.1',
  userAgent = '',
} = {}) {
  pruneExpired();
  const normalizedMode = String(mode || 'LOGIN').toUpperCase() === 'LINK' ? 'LINK' : 'LOGIN';
  const sessionId = crypto.randomUUID();
  const nonce = crypto.randomBytes(8).toString('hex'); // 16 hex chars
  const sig = signNonce('tgauth', nonce, normalizedMode);
  const startToken = `tgauth_${nonce}_${sig}`; // 32 chars (<= 64 chars limit của Telegram /start)
  const expiresAt = Date.now() + SESSION_TTL_MS;
  const botUsername = getBotUsername();
  const deepLink = `https://t.me/${botUsername}?start=${startToken}`;

  const session = {
    sessionId,
    nonce,
    sig,
    startToken,
    mode: normalizedMode,
    requestedUserId: userId ? String(userId) : null,
    deviceName: String(deviceName || 'SafeSolo Mobile').slice(0, 120),
    deviceId: deviceId ? String(deviceId).slice(0, 120) : null,
    ipAddress: String(ipAddress || '127.0.0.1').slice(0, 64),
    userAgent: String(userAgent || '').slice(0, 200),
    status: 'PENDING', // PENDING | AWAITING_CONFIRM | APPROVED | REJECTED | EXPIRED | CONSUMED
    telegramActor: null,
    authPayload: null,
    createdAt: Date.now(),
    expiresAt,
  };

  appQrSessions.set(sessionId, session);
  nonceToSessionId.set(nonce, sessionId);
  sessionStats.appQrSessionsCreated += 1;

  return {
    sessionId,
    mode: normalizedMode,
    startToken,
    deepLink,
    qrPayload: deepLink,
    botUsername,
    ttlSeconds: Math.round(SESSION_TTL_MS / 1000),
    expiresAt: new Date(expiresAt).toISOString(),
  };
}

/**
 * Bot Telegram nhận `/start tgauth_<nonce>_<sig>` -> kiểm tra chữ ký & đánh dấu AWAITING_CONFIRM.
 */
function inspectAppStartToken(rawParam, telegramActor = {}) {
  pruneExpired();
  const clean = String(rawParam || '').trim();
  const match = /^tgauth_([a-f0-9]{16})_([a-f0-9]{8})$/i.exec(clean);
  if (!match) return { valid: false, reason: 'INVALID_FORMAT' };

  const [, nonceRaw, sigRaw] = match;
  const nonce = nonceRaw.toLowerCase();
  const sessionId = nonceToSessionId.get(nonce);
  const session = sessionId ? appQrSessions.get(sessionId) : null;
  if (!session) return { valid: false, reason: 'SESSION_NOT_FOUND_OR_EXPIRED' };

  if (Date.now() > session.expiresAt) {
    session.status = 'EXPIRED';
    return { valid: false, reason: 'SESSION_EXPIRED' };
  }
  if (session.sig.toLowerCase() !== sigRaw.toLowerCase()) {
    return { valid: false, reason: 'INVALID_SIGNATURE' };
  }
  if (!['PENDING', 'AWAITING_CONFIRM'].includes(session.status)) {
    return { valid: false, reason: `SESSION_ALREADY_${session.status}` };
  }

  session.status = 'AWAITING_CONFIRM';
  session.telegramActor = {
    chatId: String(telegramActor.chatId || ''),
    username: String(telegramActor.username || ''),
    fullName: String(telegramActor.fullName || 'Người dùng Telegram'),
  };

  return {
    valid: true,
    session,
  };
}

/**
 * Người dùng bấm [✅ Chấp nhận] trên Telegram -> hoàn tất Liên kết hoặc cấp JWT cho App Mobile.
 */
async function approveAppQrSession(nonceRaw, telegramActor = {}) {
  pruneExpired();
  const nonce = String(nonceRaw || '').trim().toLowerCase();
  const sessionId = nonceToSessionId.get(nonce);
  const session = sessionId ? appQrSessions.get(sessionId) : null;
  if (!session) return { ok: false, reason: 'SESSION_NOT_FOUND_OR_EXPIRED' };
  if (Date.now() > session.expiresAt) {
    session.status = 'EXPIRED';
    return { ok: false, reason: 'SESSION_EXPIRED' };
  }
  if (session.status === 'APPROVED' || session.status === 'CONSUMED') {
    return { ok: false, reason: 'SESSION_ALREADY_APPROVED' };
  }

  const chatId = String(telegramActor.chatId || session.telegramActor?.chatId || '').trim();
  const username = String(telegramActor.username || session.telegramActor?.username || '').trim().replace(/^@/, '');
  const actorName = String(telegramActor.fullName || session.telegramActor?.fullName || 'Người dùng SafeSolo').trim();

  if (!chatId) {
    return { ok: false, reason: 'MISSING_CHAT_ID' };
  }

  let user = null;
  let jwtToken = null;
  let sessionMeta = null;

  if (mongoose.connection.readyState === 1) {
    const authService = require('./authService');

    if (session.mode === 'LINK' && session.requestedUserId) {
      user = await User.findById(session.requestedUserId);
      if (!user) return { ok: false, reason: 'USER_NOT_FOUND' };
      // Gỡ liên kết cũ trùng chatId ở tài khoản khác (nếu có) để tránh gửi nhầm người
      await User.updateMany(
        { _id: { $ne: user._id }, telegramChatId: chatId },
        { $set: { telegramChatId: null, telegramUsername: null } },
      ).catch(() => {});
      user.telegramChatId = chatId;
      if (username) user.telegramUsername = username;
      user.telegramLinkedAt = new Date();
      if (!user.telegramNotificationPrefs) {
        user.telegramNotificationPrefs = { ...DEFAULT_TELEGRAM_NOTIFICATION_PREFS };
      }
      await user.save();
    } else {
      // mode === 'LOGIN'
      user = await User.findOne({
        $or: [
          { telegramChatId: chatId },
          ...(username ? [{ telegramUsername: username }, { telegramUsername: `@${username}` }] : []),
        ],
      });

      if (!user) {
        const parts = splitFullName(actorName);
        user = await User.create({
          fullName: actorName || `Telegram User (${chatId.slice(-4)})`,
          firstName: parts.firstName || 'Telegram',
          lastName: parts.lastName || 'User',
          telegramChatId: chatId,
          telegramUsername: username || null,
          telegramLinkedAt: new Date(),
          telegramNotificationPrefs: { ...DEFAULT_TELEGRAM_NOTIFICATION_PREFS },
          authProvider: 'telegram',
          isActive: true,
          isVerified: true,
          trustScore: 5,
          role: 'user',
          timerIntervalMinutes: 24 * 60,
          lastCheckinTime: new Date(),
          nextDeadline: new Date(Date.now() + 24 * 60 * 60 * 1000),
          currentStatus: 'SAFE',
        });
        await authService.ensureSafeId(user);
        await user.save();
        await authService.ensureSecurity(user._id);
      } else {
        if (user.isActive === false) {
          return { ok: false, reason: 'ACCOUNT_DISABLED' };
        }
        user.telegramChatId = chatId;
        if (username) user.telegramUsername = username;
        if (!user.telegramLinkedAt) user.telegramLinkedAt = new Date();
        user.isVerified = true;
        user.lastLoginAt = new Date();
        await authService.ensureSafeId(user);
        await user.save();
      }

      sessionMeta = await authService.recordLoginSession(user, {
        deviceId: session.deviceId,
        deviceName: session.deviceName,
        ipAddress: session.ipAddress,
        userAgent: session.userAgent,
        authMethod: 'TELEGRAM_QR',
        trustDevice: true,
      });
      jwtToken = authService.generateToken(user);
    }

    const security = await authService.ensureSecurity(user._id);
    const sanitized = {
      ...sanitizeUser(user),
      security: authService.mergeSecurity(user, security),
    };

    session.status = 'APPROVED';
    session.authPayload = {
      mode: session.mode,
      user: sanitized,
      ...(jwtToken ? { token: jwtToken } : {}),
      ...(sessionMeta
        ? {
            sessionId: sessionMeta.sessionId,
            trustedDeviceToken: sessionMeta.trustedDeviceToken,
            isNewDevice: sessionMeta.isNewDevice,
          }
        : {}),
      telegramChatId: chatId,
      telegramUsername: username || null,
    };

    try {
      const { getIo } = require('../sockets/socketServer');
      getIo()?.to(`user:${user._id}`).emit('TELEGRAM_ACCOUNT_LINKED', {
        userId: String(user._id),
        telegramChatId: chatId,
        telegramUsername: username || null,
        mode: session.mode,
      });
    } catch (_) {}
  } else {
    // Offline unit-test mode
    session.status = 'APPROVED';
    session.authPayload = {
      mode: session.mode,
      token: session.mode === 'LOGIN' ? `test-jwt-${session.sessionId}` : null,
      user: {
        id: session.requestedUserId || `tg-user-${chatId}`,
        fullName: actorName,
        telegramChatId: chatId,
        telegramUsername: username || null,
      },
      telegramChatId: chatId,
      telegramUsername: username || null,
    };
  }

  sessionStats.appQrSessionsApproved += 1;
  return {
    ok: true,
    mode: session.mode,
    user: session.authPayload.user,
    session,
  };
}

function rejectAppQrSession(nonceRaw) {
  const nonce = String(nonceRaw || '').trim().toLowerCase();
  const sessionId = nonceToSessionId.get(nonce);
  const session = sessionId ? appQrSessions.get(sessionId) : null;
  if (!session) return { ok: false, reason: 'SESSION_NOT_FOUND' };
  session.status = 'REJECTED';
  session.authPayload = null;
  return { ok: true, session };
}

/**
 * App Mobile polling trạng thái phiên QR. Nếu APPROVED -> trả authPayload ĐÚNG 1 LẦN rồi đánh dấu CONSUMED.
 */
function pollAppQrSession(sessionId) {
  pruneExpired();
  const session = appQrSessions.get(String(sessionId || '').trim());
  if (!session) {
    return { found: false, status: 'EXPIRED' };
  }
  if (Date.now() > session.expiresAt && session.status !== 'APPROVED') {
    session.status = 'EXPIRED';
  }

  const remainingSeconds = Math.max(0, Math.ceil((session.expiresAt - Date.now()) / 1000));

  if (session.status === 'APPROVED' && session.authPayload) {
    const payload = session.authPayload;
    // Single-use token delivery: consume immediately
    session.status = 'CONSUMED';
    session.authPayload = null;
    nonceToSessionId.delete(session.nonce);
    return {
      found: true,
      status: 'APPROVED',
      mode: session.mode,
      remainingSeconds,
      data: payload,
    };
  }

  return {
    found: true,
    status: session.status,
    mode: session.mode,
    remainingSeconds,
    telegramActor: session.telegramActor
      ? { fullName: session.telegramActor.fullName, username: session.telegramActor.username }
      : null,
  };
}

/**
 * LUỒNG 2: Bot Telegram sinh mã QR PNG (`/qr`) để App Mobile mở camera quét trực tiếp!
 */
function createBotQrToken({ chatId, telegramUsername = '', telegramName = '', linkedUserId = null }) {
  pruneExpired();
  const cleanChatId = String(chatId || '').trim();
  const nonce = crypto.randomBytes(8).toString('hex');
  const sig = signNonce('tgqr', nonce, cleanChatId);
  const token = `tgqr_${nonce}_${sig}`;
  const expiresAt = Date.now() + SESSION_TTL_MS;
  const intent = linkedUserId ? 'tg-login' : 'tg-link';
  const qrPayload = `safesolo://${intent}?token=${token}`;

  botQrTokens.set(nonce, {
    nonce,
    sig,
    token,
    chatId: cleanChatId,
    telegramUsername: String(telegramUsername || '').replace(/^@/, '').trim(),
    telegramName: String(telegramName || 'Người dùng Telegram').trim(),
    linkedUserId: linkedUserId ? String(linkedUserId) : null,
    intent,
    expiresAt,
  });
  sessionStats.botQrGenerated += 1;

  return {
    token,
    qrPayload,
    intent,
    ttlSeconds: Math.round(SESSION_TTL_MS / 1000),
    expiresAt: new Date(expiresAt).toISOString(),
  };
}

function extractBotQrToken(rawInput) {
  const raw = String(rawInput || '').trim();
  if (!raw) return null;
  const direct = /tgqr_([a-f0-9]{16})_([a-f0-9]{8})/i.exec(raw);
  if (direct) {
    return {
      token: direct[0],
      nonce: direct[1].toLowerCase(),
      sig: direct[2].toLowerCase(),
    };
  }
  return null;
}

/**
 * App Mobile gọi khi UniversalQrScannerScreen quét ảnh QR được Bot Telegram sinh ra.
 */
async function claimBotQrFromMobileApp({
  rawTokenOrUri,
  currentUserId = null,
  deviceName = 'SafeSolo Mobile',
  deviceId = null,
  ipAddress = '127.0.0.1',
  userAgent = '',
} = {}) {
  pruneExpired();
  const extracted = extractBotQrToken(rawTokenOrUri);
  if (!extracted) {
    const err = new Error('Mã QR Telegram không đúng định dạng SafeSolo.');
    err.statusCode = 400;
    throw err;
  }

  const entry = botQrTokens.get(extracted.nonce);
  if (!entry) {
    const err = new Error('Mã QR Telegram đã hết hạn (5 phút) hoặc đã được sử dụng. Hãy gõ /qr trên Bot để lấy mã mới.');
    err.statusCode = 400;
    throw err;
  }
  if (Date.now() > entry.expiresAt) {
    botQrTokens.delete(extracted.nonce);
    const err = new Error('Mã QR Telegram đã hết hạn. Hãy gõ /qr trên Bot để lấy mã mới.');
    err.statusCode = 400;
    throw err;
  }
  if (entry.sig.toLowerCase() !== extracted.sig.toLowerCase()) {
    const err = new Error('Chữ ký bảo mật mã QR Telegram không hợp lệ.');
    err.statusCode = 401;
    throw err;
  }

  // Single-use consumption
  botQrTokens.delete(extracted.nonce);
  sessionStats.botQrClaimed += 1;

  // Offline unit-test mode
  if (mongoose.connection.readyState !== 1) {
    const action = currentUserId ? 'LINKED' : 'LOGGED_IN';
    return {
      action,
      chatId: entry.chatId,
      telegramUsername: entry.telegramUsername || null,
      ...(action === 'LOGGED_IN' ? { token: `test-qr-jwt-${extracted.nonce}` } : {}),
      user: {
        id: currentUserId || entry.linkedUserId || `tg-${entry.chatId}`,
        fullName: entry.telegramName,
        telegramChatId: entry.chatId,
        telegramUsername: entry.telegramUsername || null,
      },
    };
  }

  const authService = require('./authService');

  // CASE A: Người dùng ĐÃ đăng nhập trên App -> Quét QR từ Bot để LIÊN KẾT tài khoản!
  if (currentUserId) {
    const user = await User.findById(currentUserId);
    if (!user) {
      const err = new Error('Không tìm thấy tài khoản hiện tại trên App.');
      err.statusCode = 404;
      throw err;
    }
    await User.updateMany(
      { _id: { $ne: user._id }, telegramChatId: entry.chatId },
      { $set: { telegramChatId: null, telegramUsername: null } },
    ).catch(() => {});

    user.telegramChatId = entry.chatId;
    if (entry.telegramUsername) user.telegramUsername = entry.telegramUsername;
    user.telegramLinkedAt = new Date();
    if (!user.telegramNotificationPrefs) {
      user.telegramNotificationPrefs = { ...DEFAULT_TELEGRAM_NOTIFICATION_PREFS };
    }
    await user.save();

    const security = await authService.ensureSecurity(user._id);
    return {
      action: 'LINKED',
      chatId: entry.chatId,
      telegramUsername: entry.telegramUsername || null,
      user: {
        ...sanitizeUser(user),
        security: authService.mergeSecurity(user, security),
      },
      message: 'Liên kết tài khoản SafeSolo với Telegram Bot thành công qua Mã QR!',
    };
  }

  // CASE B: App đang ở màn hình Đăng nhập -> Quét QR từ Bot để ĐĂNG NHẬP TRỰC TIẾP!
  let user = entry.linkedUserId
    ? await User.findById(entry.linkedUserId)
    : await User.findOne({ telegramChatId: entry.chatId });

  if (!user) {
    const parts = splitFullName(entry.telegramName);
    user = await User.create({
      fullName: entry.telegramName || `Telegram User (${entry.chatId.slice(-4)})`,
      firstName: parts.firstName || 'Telegram',
      lastName: parts.lastName || 'User',
      telegramChatId: entry.chatId,
      telegramUsername: entry.telegramUsername || null,
      telegramLinkedAt: new Date(),
      telegramNotificationPrefs: { ...DEFAULT_TELEGRAM_NOTIFICATION_PREFS },
      authProvider: 'telegram',
      isActive: true,
      isVerified: true,
      trustScore: 5,
      role: 'user',
      timerIntervalMinutes: 24 * 60,
      lastCheckinTime: new Date(),
      nextDeadline: new Date(Date.now() + 24 * 60 * 60 * 1000),
      currentStatus: 'SAFE',
    });
    await authService.ensureSafeId(user);
    await user.save();
    await authService.ensureSecurity(user._id);
  } else {
    if (user.isActive === false) {
      const err = new Error('Tài khoản đã bị vô hiệu hóa.');
      err.statusCode = 403;
      throw err;
    }
    user.telegramChatId = entry.chatId;
    if (entry.telegramUsername) user.telegramUsername = entry.telegramUsername;
    user.isVerified = true;
    user.lastLoginAt = new Date();
    await authService.ensureSafeId(user);
    await user.save();
  }

  const sessionMeta = await authService.recordLoginSession(user, {
    deviceId,
    deviceName,
    ipAddress,
    userAgent,
    authMethod: 'TELEGRAM_QR_SCAN',
    trustDevice: true,
  });
  const jwtToken = authService.generateToken(user);
  const security = await authService.ensureSecurity(user._id);

  return {
    action: 'LOGGED_IN',
    chatId: entry.chatId,
    telegramUsername: entry.telegramUsername || null,
    token: jwtToken,
    sessionId: sessionMeta.sessionId,
    trustedDeviceToken: sessionMeta.trustedDeviceToken,
    isNewDevice: sessionMeta.isNewDevice,
    user: {
      ...sanitizeUser(user),
      security: authService.mergeSecurity(user, security),
    },
    message: 'Đăng nhập SafeSolo thành công bằng Mã QR Telegram!',
  };
}

// ===== FSM Trạng thái hội thoại trực tiếp trên Telegram (/login, /ask) =====
function setChatFlowState(chatId, step, data = {}) {
  chatFlowStates.set(String(chatId), {
    step,
    data,
    expiresAt: Date.now() + FLOW_TTL_MS,
  });
}

function getChatFlowState(chatId) {
  const key = String(chatId);
  const st = chatFlowStates.get(key);
  if (!st) return null;
  if (Date.now() > st.expiresAt) {
    chatFlowStates.delete(key);
    return null;
  }
  return st;
}

function clearChatFlowState(chatId) {
  chatFlowStates.delete(String(chatId));
}

function recordDirectBotLoginStat() {
  sessionStats.directBotLogins += 1;
}

function getTelegramSessionStats() {
  pruneExpired();
  return {
    ...sessionStats,
    activePendingAppSessions: appQrSessions.size,
    activePendingBotQrs: botQrTokens.size,
    activeConversationFlows: chatFlowStates.size,
    botUsername: getBotUsername(),
  };
}

function resetTelegramAuthSessionsForTests() {
  appQrSessions.clear();
  nonceToSessionId.clear();
  botQrTokens.clear();
  chatFlowStates.clear();
  sessionStats.appQrSessionsCreated = 0;
  sessionStats.appQrSessionsApproved = 0;
  sessionStats.botQrGenerated = 0;
  sessionStats.botQrClaimed = 0;
  sessionStats.directBotLogins = 0;
}

module.exports = {
  DEFAULT_TELEGRAM_NOTIFICATION_PREFS,
  normalizeTelegramNotificationPrefs,
  generateQrPngBuffer,
  createAppQrSession,
  inspectAppStartToken,
  approveAppQrSession,
  rejectAppQrSession,
  pollAppQrSession,
  createBotQrToken,
  extractBotQrToken,
  claimBotQrFromMobileApp,
  setChatFlowState,
  getChatFlowState,
  clearChatFlowState,
  recordDirectBotLoginStat,
  getTelegramSessionStats,
  resetTelegramAuthSessionsForTests,
};
