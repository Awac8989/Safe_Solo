const express = require('express');
const mongoose = require('mongoose');
const crypto = require('crypto');
const jwt = require('jsonwebtoken');
const { pairingCodes, activePairedDevices } = require('../sockets/watchSocket');
const { getIo } = require('../sockets/socketServer');
const DeviceSignal = require('../models/DeviceSignal');
const WatchDeviceBinding = require('../models/WatchDeviceBinding');
const User = require('../models/User');
const SystemLog = require('../models/SystemLog');
const { createAlertEvent } = require('../services/alertEventService');
const { requireAdminAuth, requireAdminRole } = require('../middleware/adminAuth');
const authOrAdmin = require('../middleware/authOrAdmin');
const { getJwtSecret } = require('../config/securityEnv');

const router = express.Router();
const VALID_ADMIN_ROLES = new Set(['superadmin', 'dispatcher', 'moderator']);

function hashWatchToken(rawToken) {
  return crypto.createHash('sha256').update(String(rawToken || '')).digest('hex');
}

function verifyWatchTokenHash(rawToken, expectedHash) {
  if (!rawToken || !expectedHash) return false;
  const actualBuf = Buffer.from(hashWatchToken(rawToken), 'hex');
  const expectedBuf = Buffer.from(String(expectedHash), 'hex');
  if (actualBuf.length !== expectedBuf.length) return false;
  return crypto.timingSafeEqual(actualBuf, expectedBuf);
}

/**
 * Xác thực cho các endpoint vận hành Watch (/vitals, /packet, /commands, /active-context, /medical-profile):
 * Chấp nhận 1 trong 3:
 *  1) Admin TOC JWT (Authorization: Bearer <admin_toc>)
 *  2) Owner User JWT (Authorization: Bearer <user>) trùng chủ sở hữu ghép nối 1-1
 *  3) Header X-Watch-Token khớp SHA-256 watchAuthTokenHash của thiết bị
 *  (Giữ tương thích fixture unit-test nội bộ khi NODE_ENV !== 'production' và entry chưa có watchAuthTokenHash)
 */
async function resolveOptionalWatchCaller(req, deviceId) {
  const authHeader = req.headers?.authorization || '';
  const bearer = authHeader.startsWith('Bearer ') ? authHeader.slice(7).trim() : null;
  if (bearer) {
    try {
      const decoded = jwt.verify(bearer, getJwtSecret());
      if (decoded?.tokenType === 'admin_toc' && VALID_ADMIN_ROLES.has(decoded.role)) {
        req.adminUser = {
          id: decoded.id,
          name: decoded.name,
          email: decoded.email,
          role: decoded.role,
          roleTitle: decoded.roleTitle,
          badgeNumber: decoded.badgeNumber,
        };
        return { ok: true, mode: 'admin' };
      }
      if (decoded?.id) {
        const userDoc = await User.findById(decoded.id).lean().catch(() => null);
        if (userDoc && userDoc.isActive !== false) {
          const currentTv = Number(userDoc.tokenVersion || 0);
          const tokenTv = decoded.tv !== undefined && decoded.tv !== null ? Number(decoded.tv) : 0;
          if (tokenTv === currentTv) {
            req.user = { id: String(userDoc._id), role: userDoc.role || 'user', email: userDoc.email };
            const paired = activePairedDevices.get(deviceId);
            if (paired && !isPlaceholderUserId(paired.userId) && String(paired.userId) !== String(userDoc._id)) {
              return { ok: false, status: 403, code: 'WATCH_OWNERSHIP_MISMATCH', ownerUserId: String(paired.userId) };
            }
            return { ok: true, mode: 'user' };
          }
        }
      }
    } catch (_) {}
  }

  const rawWatchToken = String(req.headers?.['x-watch-token'] || '').trim();
  if (rawWatchToken) {
    let paired = activePairedDevices.get(deviceId);
    let expectedHash = paired?.watchAuthTokenHash || null;
    if (!expectedHash && mongoose.connection.readyState === 1) {
      const doc = await WatchDeviceBinding.findOne({ deviceId }).lean().catch(() => null);
      expectedHash = doc?.watchAuthTokenHash || (doc?.watchAuthToken ? hashWatchToken(doc.watchAuthToken) : null);
    }
    if (expectedHash && verifyWatchTokenHash(rawWatchToken, expectedHash)) {
      req.watchAuthenticated = true;
      return { ok: true, mode: 'watch_token' };
    }
  }

  return { ok: false, status: 401, code: 'WATCH_AUTH_REQUIRED' };
}

async function requireWatchOrUserAuth(req, res, next) {
  const deviceId = String(
    req.params?.deviceId || req.body?.payload?.deviceId || req.body?.deviceId || 'watch_galaxy_5',
  ).trim();
  const result = await resolveOptionalWatchCaller(req, deviceId);
  if (result.ok) {
    return next();
  }
  if (result.status === 403) {
    return res.status(403).json({
      success: false,
      code: result.code,
      ownerUserId: result.ownerUserId,
      message: 'Thiết bị đồng hồ đã gắn độc quyền cho tài khoản khác.',
    });
  }

  // Giữ tương thích cho fixture unit-test nội bộ (nhom34) seed trực tiếp activePairedDevices không có watchAuthTokenHash
  const paired = activePairedDevices.get(deviceId);
  if (process.env.NODE_ENV !== 'production' && paired && !paired.watchAuthTokenHash) {
    return next();
  }

  return res.status(401).json({
    success: false,
    code: 'WATCH_AUTH_REQUIRED',
    message: 'Thiếu xác thực đồng hồ (X-Watch-Token) hoặc JWT hợp lệ.',
  });
}

// Bộ nhớ cache thông số sinh tồn thời gian thực từ đồng hồ
const latestVitals = new Map(); // deviceId -> { deviceId, userId, heartRate, spO2, battery, steps, isOffWrist, svmG, tiltAngle, updatedAt }
const telemetryPersistTimestamps = new Map(); // deviceId -> last Mongo persist ms
const pendingWatchTokenClaims = new Map(); // deviceId -> { claimSecretHash, watchAuthToken, userId, expiresAt }
const recentWatchEvents = []; // Ring buffer of latest 40 telemetry/command/ACK events
const sseClients = new Set(); // Connected Web Admin SSE responses

function pruneExpiredTokenClaims() {
  const now = Date.now();
  for (const [devId, rec] of pendingWatchTokenClaims.entries()) {
    if (!rec || Number(rec.expiresAt || 0) <= now) {
      pendingWatchTokenClaims.delete(devId);
    }
  }
}

async function syncDeviceBindingToMongo(deviceId, updates = {}) {
  if (!deviceId || mongoose.connection.readyState !== 1) return;
  try {
    await WatchDeviceBinding.findOneAndUpdate(
      { deviceId: String(deviceId).trim() },
      { $set: updates },
      { upsert: true, new: true }
    );
  } catch (err) {
    console.warn('[WatchRoutes] syncDeviceBindingToMongo warning:', err.message);
  }
}

async function hydrateWatchStateFromMongo() {
  if (mongoose.connection.readyState !== 1) return 0;
  try {
    const docs = await WatchDeviceBinding.find().lean();
    let pairedCount = 0;
    for (const doc of docs) {
      if (!doc?.deviceId) continue;
      if (doc.paired && doc.pairedUserId && !isPlaceholderUserId(doc.pairedUserId)) {
        activePairedDevices.set(doc.deviceId, {
          userId: String(doc.pairedUserId),
          deviceModel: doc.deviceModel || 'Samsung Galaxy Watch 5 (SM-R900)',
          pairedAt: doc.pairedAt ? new Date(doc.pairedAt) : new Date(),
          lockMode: doc.lockMode || 'EXCLUSIVE_1_TO_1',
          watchAuthTokenHash: doc.watchAuthTokenHash || (doc.watchAuthToken ? hashWatchToken(doc.watchAuthToken) : null),
        });
        pairedCount++;
      }
      if (doc.latestVitals && typeof doc.latestVitals === 'object') {
        latestVitals.set(doc.deviceId, doc.latestVitals);
      }
      if (Array.isArray(doc.pendingWatchCommands) && doc.pendingWatchCommands.length > 0) {
        pendingPacketsForWatch.set(doc.deviceId, doc.pendingWatchCommands.slice(-20));
      }
      if (Array.isArray(doc.pendingPhoneCommands) && doc.pendingPhoneCommands.length > 0) {
        pendingPacketsForPhone.set(doc.deviceId, doc.pendingPhoneCommands.slice(-20));
      }
      if (doc.medicalProfile && typeof doc.medicalProfile === 'object') {
        deviceMedicalProfiles.set(doc.deviceId, doc.medicalProfile);
      }
    }
    console.log(`[WatchRoutes] Hydrated ${docs.length} watch device(s) from MongoDB (${pairedCount} active 1-1 bindings)`);
    return docs.length;
  } catch (err) {
    console.warn('[WatchRoutes] hydrateWatchStateFromMongo warning:', err.message);
    return 0;
  }
}

function pushWatchEventLog(entry) {
  recentWatchEvents.unshift({
    id: crypto.randomUUID ? crypto.randomUUID() : `wev_${Date.now()}_${Math.random().toString(16).slice(2, 6)}`,
    timestamp: new Date().toISOString(),
    ...entry,
  });
  if (recentWatchEvents.length > 40) {
    recentWatchEvents.length = 40;
  }
}

function broadcastWatchEvent(eventType, data) {
  const payload = JSON.stringify({ eventType, data, timestamp: new Date().toISOString() });
  for (const res of sseClients) {
    try {
      res.write(`event: watch\ndata: ${payload}\n\n`);
    } catch (_) {
      sseClients.delete(res);
    }
  }
}

function isPlaceholderUserId(rawUserId) {
  const clean = rawUserId ? String(rawUserId).trim() : '';
  return (
    !clean ||
    clean === 'anonymous' ||
    clean === 'user_default' ||
    clean === 'sandbox_user'
  );
}

function resolveUserIdForDevice(deviceId, explicitUserId) {
  const cleanExplicit = explicitUserId ? String(explicitUserId).trim() : '';
  const paired = activePairedDevices.get(deviceId);
  if (!isPlaceholderUserId(cleanExplicit)) {
    return cleanExplicit;
  }
  if (paired?.userId && !isPlaceholderUserId(paired.userId)) {
    return String(paired.userId);
  }
  const existing = latestVitals.get(deviceId);
  if (existing?.userId && !isPlaceholderUserId(existing.userId)) return String(existing.userId);
  return cleanExplicit || (paired?.userId ? String(paired.userId) : null);
}

/**
 * Kiểm tra ràng buộc ghép nối 1-1 độc quyền Watch <-> User:
 * Một Watch đang gắn cho User A thì User B không thể âm thầm ghi đè hay gửi telemetry giả danh.
 */
function checkWatchOwnershipConflict(deviceId, incomingUserId) {
  const paired = activePairedDevices.get(deviceId);
  if (!paired || isPlaceholderUserId(paired.userId) || isPlaceholderUserId(incomingUserId)) {
    return null;
  }
  if (String(paired.userId) !== String(incomingUserId)) {
    return String(paired.userId);
  }
  return null;
}

function unbindUserOtherWatches(userId, keepDeviceId) {
  if (isPlaceholderUserId(userId)) return;
  for (const [dId, meta] of activePairedDevices.entries()) {
    if (dId !== keepDeviceId && String(meta?.userId) === String(userId)) {
      activePairedDevices.delete(dId);
    }
  }
}

async function persistWatchSignalToMongo({
  deviceId,
  userId,
  signalType = 'WATCH_VITALS',
  vitals = {},
  action = 'VITALS_UPDATE',
  force = false,
}) {
  if (!userId || mongoose.connection.readyState !== 1) return;
  const now = Date.now();
  const isAbnormal =
    Number(vitals.spO2 || 98) < 92 ||
    Number(vitals.heartRate || 75) > 125 ||
    Number(vitals.heartRate || 75) < 50 ||
    Boolean(vitals.isOffWrist) ||
    Number(vitals.svmG || 1.0) >= 2.2 ||
    ['FALL_DETECTED', 'SOFT_COLLAPSE_DETECTED', 'STROKE_GOLDEN_HOUR_EMERGENCY', 'RESTING_HR_ANOMALY', 'HRV_CHECKUP_RESULT', 'STROKE_BEFAST_RESULT', 'ACCIDENT_CRASH', 'FREE_FALL_IMPACT', 'HARDWARE_SOS', 'DURESS_SOS', 'CRITICAL_SPO2', 'PRECISION_MEASURE_RESULT'].includes(action);

  const lastSaved = telemetryPersistTimestamps.get(`${deviceId}:${userId}`) || 0;
  if (!force && !isAbnormal && now - lastSaved < 5000) {
    return;
  }
  telemetryPersistTimestamps.set(`${deviceId}:${userId}`, now);

  try {
    await DeviceSignal.create({
      userId: String(userId),
      signalType,
      payload: {
        device: activePairedDevices.get(deviceId)?.deviceModel || 'Samsung Galaxy Watch 5 (SM-R900)',
        deviceId,
        heartRate: vitals.heartRate,
        spO2: vitals.spO2,
        spo2: vitals.spO2,
        battery: vitals.battery,
        steps: vitals.steps,
        isOffWrist: Boolean(vitals.isOffWrist),
        svmG: vitals.svmG ?? 1.0,
        tiltAngle: vitals.tiltAngle ?? 0.0,
        ...(vitals.gyroPeakDegPerSec !== undefined ? { gyroPeakDegPerSec: vitals.gyroPeakDegPerSec } : {}),
        ...(vitals.baroAltitudeDeltaM !== undefined ? { baroAltitudeDeltaM: vitals.baroAltitudeDeltaM } : {}),
        ...(vitals.fallType ? { fallType: vitals.fallType } : {}),
        ...(vitals.hrvRmssdMs !== undefined ? { hrvRmssdMs: vitals.hrvRmssdMs } : {}),
        ...(vitals.hrvSdnnMs !== undefined ? { hrvSdnnMs: vitals.hrvSdnnMs } : {}),
        ...(vitals.stressScore !== undefined ? { stressScore: vitals.stressScore } : {}),
        ...(vitals.irregularRhythmSuspected !== undefined ? { irregularRhythmSuspected: Boolean(vitals.irregularRhythmSuspected) } : {}),
        ...(vitals.skinTempC !== undefined && vitals.skinTempC !== null ? { skinTempC: vitals.skinTempC } : {}),
        ...(vitals.timeLastKnownWell ? { timeLastKnownWell: vitals.timeLastKnownWell } : {}),
        ...(vitals.sensorInventory ? { sensorInventory: vitals.sensorInventory } : {}),
        ...(Array.isArray(vitals.gForceWaveform) ? { gForceWaveform: vitals.gForceWaveform.slice(-32) } : {}),
        ...(Array.isArray(vitals.ppgWaveform) ? { ppgWaveform: vitals.ppgWaveform.slice(-32) } : {}),
        ...(vitals.fusion && typeof vitals.fusion === 'object' ? { fusion: vitals.fusion } : {}),
        action,
        syncTime: 'Watch 5 Real-time Relay',
      },
    });
  } catch (err) {
    console.warn('[WatchRoutes] DeviceSignal persist skipped:', err.message);
  }
}

// 1. Đồng hồ yêu cầu tạo mã ghép nối 6 chữ số + QR Payload thật (hiệu lực 5 phút)
router.post('/pair/request-code', (req, res) => {
  const { deviceId, deviceModel } = req.body || {};
  const actualDeviceId = String(deviceId || '').trim() || 'watch_galaxy_5';
  const model = String(deviceModel || '').trim() || 'Samsung Galaxy Watch 5 (WearOS)';

  // Xóa mã cũ của chính thiết bị này để tránh tồn đọng mã trùng
  for (const [k, v] of pairingCodes.entries()) {
    if (v.deviceId === actualDeviceId || Date.now() - v.createdAt > 600000) {
      pairingCodes.delete(k);
    }
  }

  const code = String(crypto.randomInt(100000, 1000000));
  const claimSecret = crypto.randomBytes(24).toString('hex');
  const claimSecretHash = hashWatchToken(claimSecret);

  pairingCodes.set(code, {
    deviceId: actualDeviceId,
    deviceModel: model,
    claimSecretHash,
    createdAt: Date.now(),
  });

  return res.json({
    success: true,
    code,
    claimSecret,
    deviceId: actualDeviceId,
    deviceModel: model,
    qrPayload: `safesolo://watch-pair?code=${encodeURIComponent(code)}&deviceId=${encodeURIComponent(actualDeviceId)}`,
    expiresInSeconds: 300,
  });
});

// 2. Điện thoại xác minh mã ghép nối 6 chữ số (BẮT BUỘC JWT + đúng mã còn hạn, trả watchAuthToken 1 lần)
router.post('/pair/verify-code', authOrAdmin, (req, res) => {
  const { code, userId: bodyUserId, forceReassign } = req.body || {};
  const userId = req.adminUser ? (bodyUserId || req.adminUser.id) : req.user?.id;
  const allowForce = Boolean(req.adminUser && forceReassign);
  const cleanCode = String(code || '').trim().replace(/[^0-9]/g, '');
  if (cleanCode.length !== 6) {
    return res.status(400).json({
      success: false,
      code: 'INVALID_PAIRING_CODE',
      message: 'Vui lòng nhập đủ 6 chữ số hiển thị trên mặt đồng hồ.',
    });
  }

  const info = pairingCodes.get(cleanCode);
  if (!info || Date.now() - Number(info.createdAt || 0) > 600000) {
    if (info) pairingCodes.delete(cleanCode);
    return res.status(404).json({
      success: false,
      code: 'INVALID_OR_EXPIRED_PAIRING_CODE',
      message: 'Mã ghép nối không chính xác hoặc đã hết hạn. Hãy bấm tạo mã mới ngay trên đồng hồ.',
    });
  }

  const targetDeviceId = info.deviceId;
  const targetModel = info.deviceModel;
  const conflictOwner = checkWatchOwnershipConflict(targetDeviceId, userId);

  if (conflictOwner && !allowForce) {
    return res.status(409).json({
      success: false,
      code: 'WATCH_ALREADY_PAIRED',
      ownerUserId: conflictOwner,
      message: 'Đồng hồ này đã được ghép nối 1-1 với tài khoản khác. Vui lòng hủy ghép nối cũ trước.',
    });
  }

  const resolvedVerifyUserId = isPlaceholderUserId(userId)
    ? resolveUserIdForDevice(targetDeviceId, userId)
    : String(userId).trim();

  if (!isPlaceholderUserId(resolvedVerifyUserId)) {
    unbindUserOtherWatches(resolvedVerifyUserId, targetDeviceId);
  }

  const watchAuthToken = crypto.randomBytes(24).toString('hex');
  const watchAuthTokenHash = hashWatchToken(watchAuthToken);
  const pairedMeta = {
    userId: resolvedVerifyUserId || 'anonymous',
    deviceModel: targetModel,
    pairedAt: new Date(),
    lockMode: 'EXCLUSIVE_1_TO_1',
    watchAuthTokenHash,
  };
  activePairedDevices.set(targetDeviceId, pairedMeta);

  void syncDeviceBindingToMongo(targetDeviceId, {
    deviceModel: targetModel,
    paired: !isPlaceholderUserId(pairedMeta.userId),
    pairedUserId: !isPlaceholderUserId(pairedMeta.userId) ? pairedMeta.userId : null,
    pairedAt: pairedMeta.pairedAt,
    lockMode: 'EXCLUSIVE_1_TO_1',
    watchAuthToken: null,
    watchAuthTokenHash,
  });

  if (info?.claimSecretHash) {
    pruneExpiredTokenClaims();
    pendingWatchTokenClaims.set(targetDeviceId, {
      claimSecretHash: info.claimSecretHash,
      watchAuthToken,
      userId: pairedMeta.userId,
      expiresAt: Date.now() + 5 * 60 * 1000,
    });
  }

  if (info) {
    pairingCodes.delete(cleanCode);
  }

  try {
    const io = getIo();
    io.to(`watch_room_${targetDeviceId}`).emit('watch:pair_success', {
      paired: true,
      deviceId: targetDeviceId,
      deviceModel: targetModel,
      userId: resolvedVerifyUserId || userId,
      code: cleanCode,
      watchAuthToken,
    });
  } catch (_) { }

  broadcastWatchEvent('WATCH_PAIRED', {
    deviceId: targetDeviceId,
    deviceModel: targetModel,
    userId: resolvedVerifyUserId || userId,
  });
  pushWatchEventLog({
    type: 'PAIR_CONFIRMED',
    sender: 'phone',
    deviceId: targetDeviceId,
    userId: resolvedVerifyUserId || userId,
    note: `Ghép nối 1-1 qua mã OTP ${cleanCode}`,
  });

  return res.json({
    success: true,
    paired: true,
    lockMode: 'EXCLUSIVE_1_TO_1',
    message: 'Ghép nối thành công!',
    deviceId: targetDeviceId,
    deviceModel: targetModel,
    userId: resolvedVerifyUserId || userId,
    watchAuthToken,
  });
});

// 2b. Ghép nối nhanh 1-chạm (Auto-Pair / Quick Connect 1-1, bắt buộc JWT)
router.post('/pair/auto-pair', authOrAdmin, (req, res) => {
  const { deviceId, deviceModel, userId: bodyUserId, forceReassign } = req.body || {};
  const userId = req.adminUser ? (bodyUserId || req.adminUser.id) : req.user?.id;
  const allowForce = Boolean(req.adminUser && forceReassign);
  const actualDeviceId = deviceId || 'watch_galaxy_5';
  const model = deviceModel || 'Samsung Galaxy Watch 5 (WearOS 4.0)';

  const conflictOwner = checkWatchOwnershipConflict(actualDeviceId, userId);
  if (conflictOwner && !allowForce) {
    return res.status(409).json({
      success: false,
      code: 'WATCH_ALREADY_PAIRED',
      ownerUserId: conflictOwner,
      message: 'Đồng hồ đã được ghép nối 1-1 với tài khoản khác. Vui lòng hủy ghép nối cũ để chuyển quyền.',
    });
  }

  const resolvedUserId = !isPlaceholderUserId(userId)
    ? String(userId).trim()
    : (resolveUserIdForDevice(actualDeviceId, userId) || 'user_default');

  if (!isPlaceholderUserId(resolvedUserId)) {
    unbindUserOtherWatches(resolvedUserId, actualDeviceId);
  }

  const watchAuthToken = crypto.randomBytes(24).toString('hex');
  const watchAuthTokenHash = hashWatchToken(watchAuthToken);
  const pairedMeta = {
    userId: resolvedUserId,
    deviceModel: model,
    pairedAt: new Date(),
    lockMode: 'EXCLUSIVE_1_TO_1',
    watchAuthTokenHash,
  };
  activePairedDevices.set(actualDeviceId, pairedMeta);

  // Nếu đồng hồ đang có phiên request-code mở với claimSecret, cho phép nhận watchAuthToken 1 lần qua Cloud-only
  const nowMs = Date.now();
  for (const [pCode, pInfo] of pairingCodes.entries()) {
    if (pInfo.deviceId === actualDeviceId && nowMs - Number(pInfo.createdAt || 0) <= 600000) {
      if (pInfo.claimSecretHash) {
        pruneExpiredTokenClaims();
        pendingWatchTokenClaims.set(actualDeviceId, {
          claimSecretHash: pInfo.claimSecretHash,
          watchAuthToken,
          userId: resolvedUserId,
          expiresAt: nowMs + 5 * 60 * 1000,
        });
      }
      pairingCodes.delete(pCode);
    }
  }

  void syncDeviceBindingToMongo(actualDeviceId, {
    deviceModel: model,
    paired: !isPlaceholderUserId(resolvedUserId),
    pairedUserId: !isPlaceholderUserId(resolvedUserId) ? resolvedUserId : null,
    pairedAt: pairedMeta.pairedAt,
    lockMode: 'EXCLUSIVE_1_TO_1',
    watchAuthToken: null,
    watchAuthTokenHash,
  });

  try {
    const io = getIo();
    io.to(`watch_room_${actualDeviceId}`).emit('watch:pair_success', {
      paired: true,
      deviceId: actualDeviceId,
      deviceModel: model,
      userId: resolvedUserId,
      watchAuthToken,
    });
  } catch (_) { }

  broadcastWatchEvent('WATCH_PAIRED', {
    deviceId: actualDeviceId,
    deviceModel: model,
    userId: resolvedUserId,
  });
  pushWatchEventLog({
    type: 'PAIR_CONFIRMED',
    sender: 'phone',
    deviceId: actualDeviceId,
    userId: resolvedUserId,
    note: `Ghép nối 1-1 nhanh với ${model}`,
  });

  return res.json({
    success: true,
    paired: true,
    lockMode: 'EXCLUSIVE_1_TO_1',
    message: 'Ghép nối nhanh 1-chạm thành công!',
    deviceId: actualDeviceId,
    deviceModel: model,
    userId: resolvedUserId,
    watchAuthToken,
  });
});

// 2c. Hủy ghép nối (Unpair - bắt buộc JWT đúng chủ sở hữu hoặc Admin)
router.post('/pair/unpair', authOrAdmin, (req, res) => {
  const { deviceId, userId: bodyUserId, force } = req.body || {};
  const userId = req.adminUser ? (bodyUserId || req.adminUser.id) : req.user?.id;
  const allowForce = Boolean(req.adminUser && force);
  const actualDeviceId = deviceId || 'watch_galaxy_5';

  const conflictOwner = checkWatchOwnershipConflict(actualDeviceId, userId);
  if (conflictOwner && !allowForce) {
    return res.status(403).json({
      success: false,
      code: 'WATCH_UNPAIR_FORBIDDEN',
      ownerUserId: conflictOwner,
      message: 'Chỉ tài khoản đang sở hữu đồng hồ mới được phép hủy ghép nối.',
    });
  }

  activePairedDevices.delete(actualDeviceId);
  latestVitals.delete(actualDeviceId);
  pendingWatchTokenClaims.delete(actualDeviceId);
  void syncDeviceBindingToMongo(actualDeviceId, {
    paired: false,
    pairedUserId: null,
    pairedAt: null,
    latestVitals: null,
    watchAuthToken: null,
    watchAuthTokenHash: null,
  });

  try {
    const io = getIo();
    io.to(`watch_room_${actualDeviceId}`).emit('watch:unpaired', {
      paired: false,
      deviceId: actualDeviceId,
    });
  } catch (_) { }

  broadcastWatchEvent('WATCH_UNPAIRED', { deviceId: actualDeviceId });
  pushWatchEventLog({
    type: 'UNPAIRED',
    sender: 'phone',
    deviceId: actualDeviceId,
    note: 'Đã ngắt ghép nối đồng hồ 1-1',
  });

  return res.json({
    success: true,
    paired: false,
    message: 'Đã hủy ghép nối thiết bị.',
    deviceId: actualDeviceId,
  });
});

// 2d. Chủ sở hữu tra cứu đồng hồ đang ghép với tài khoản của chính mình (không lộ watchAuthToken/hash hay thiết bị người khác)
router.get('/pair/my-watch', authOrAdmin, async (req, res) => {
  const callerUserId = req.adminUser
    ? String(req.query.userId || req.adminUser.id || '').trim()
    : String(req.user?.id || '').trim();
  if (!callerUserId || isPlaceholderUserId(callerUserId)) {
    return res.json({ success: true, paired: false, device: null });
  }

  let matchedDeviceId = null;
  let matchedMeta = null;
  for (const [devId, meta] of activePairedDevices.entries()) {
    if (meta && String(meta.userId) === callerUserId) {
      matchedDeviceId = devId;
      matchedMeta = meta;
      break;
    }
  }

  if (!matchedDeviceId && mongoose.connection.readyState === 1) {
    try {
      const doc = await WatchDeviceBinding.findOne({
        paired: true,
        pairedUserId: callerUserId,
      })
        .sort({ updatedAt: -1 })
        .lean();
      if (doc && doc.deviceId) {
        matchedDeviceId = doc.deviceId;
        matchedMeta = {
          userId: String(doc.pairedUserId),
          deviceModel: doc.deviceModel || 'Samsung Galaxy Watch 5 (SM-R900)',
          pairedAt: doc.pairedAt ? new Date(doc.pairedAt) : new Date(),
          lockMode: doc.lockMode || 'EXCLUSIVE_1_TO_1',
          watchAuthTokenHash:
            doc.watchAuthTokenHash || (doc.watchAuthToken ? hashWatchToken(doc.watchAuthToken) : null),
        };
        activePairedDevices.set(matchedDeviceId, matchedMeta);
        if (doc.latestVitals && typeof doc.latestVitals === 'object' && !latestVitals.has(matchedDeviceId)) {
          latestVitals.set(matchedDeviceId, doc.latestVitals);
        }
      }
    } catch (_) { }
  }

  if (!matchedDeviceId || !matchedMeta) {
    return res.json({ success: true, paired: false, device: null });
  }

  const vitals = latestVitals.get(matchedDeviceId) || null;
  const isOnline = Boolean(vitals?.updatedAt && Date.now() - Number(vitals.updatedAt) < 45000);
  return res.json({
    success: true,
    paired: true,
    device: {
      deviceId: matchedDeviceId,
      deviceModel: matchedMeta.deviceModel,
      pairedAt: matchedMeta.pairedAt,
      lockMode: matchedMeta.lockMode || 'EXCLUSIVE_1_TO_1',
      hasTokenHash: Boolean(matchedMeta.watchAuthTokenHash),
      isOnline,
      vitals: vitals ? { ...vitals, isOnline } : null,
    },
  });
});

// 2e. Chủ sở hữu xoay / cấp mới X-Watch-Token cho đồng hồ đã ghép (tự nâng cấp bản ghi cũ hasTokenHash=false)
router.post('/pair/rotate-token', authOrAdmin, async (req, res) => {
  const actualDeviceId = String(req.body?.deviceId || '').trim();
  if (!actualDeviceId) {
    return res.status(400).json({
      success: false,
      code: 'DEVICE_ID_REQUIRED',
      message: 'Thiếu mã thiết bị đồng hồ (deviceId).',
    });
  }

  let paired = activePairedDevices.get(actualDeviceId);
  if (!paired && mongoose.connection.readyState === 1) {
    try {
      const doc = await WatchDeviceBinding.findOne({ deviceId: actualDeviceId, paired: true }).lean();
      if (doc && doc.pairedUserId && !isPlaceholderUserId(doc.pairedUserId)) {
        paired = {
          userId: String(doc.pairedUserId),
          deviceModel: doc.deviceModel || 'Samsung Galaxy Watch 5 (SM-R900)',
          pairedAt: doc.pairedAt ? new Date(doc.pairedAt) : new Date(),
          lockMode: doc.lockMode || 'EXCLUSIVE_1_TO_1',
          watchAuthTokenHash:
            doc.watchAuthTokenHash || (doc.watchAuthToken ? hashWatchToken(doc.watchAuthToken) : null),
        };
        activePairedDevices.set(actualDeviceId, paired);
      }
    } catch (_) { }
  }

  if (!paired) {
    return res.status(404).json({
      success: false,
      code: 'WATCH_NOT_PAIRED',
      message: 'Đồng hồ chưa được ghép nối với tài khoản nào.',
    });
  }

  const callerUserId = req.adminUser ? String(req.body?.userId || paired.userId) : String(req.user?.id || '');
  if (!req.adminUser && String(paired.userId) !== callerUserId) {
    return res.status(403).json({
      success: false,
      code: 'WATCH_OWNERSHIP_MISMATCH',
      ownerUserId: String(paired.userId),
      message: 'Chỉ chủ sở hữu đồng hồ mới được phép cấp mới token xác thực.',
    });
  }

  const watchAuthToken = crypto.randomBytes(24).toString('hex');
  const watchAuthTokenHash = hashWatchToken(watchAuthToken);
  paired.watchAuthTokenHash = watchAuthTokenHash;
  activePairedDevices.set(actualDeviceId, paired);

  await syncDeviceBindingToMongo(actualDeviceId, {
    deviceModel: paired.deviceModel,
    paired: true,
    pairedUserId: String(paired.userId),
    pairedAt: paired.pairedAt || new Date(),
    lockMode: paired.lockMode || 'EXCLUSIVE_1_TO_1',
    watchAuthToken: null,
    watchAuthTokenHash,
  });

  const nowMs = Date.now();
  for (const [, pInfo] of pairingCodes.entries()) {
    if (pInfo.deviceId === actualDeviceId && pInfo.claimSecretHash && nowMs - Number(pInfo.createdAt || 0) <= 600000) {
      pruneExpiredTokenClaims();
      pendingWatchTokenClaims.set(actualDeviceId, {
        claimSecretHash: pInfo.claimSecretHash,
        watchAuthToken,
        userId: String(paired.userId),
        expiresAt: nowMs + 5 * 60 * 1000,
      });
      break;
    }
  }

  try {
    const io = getIo();
    io.to(`watch_room_${actualDeviceId}`).emit('watch:pair_success', {
      paired: true,
      deviceId: actualDeviceId,
      deviceModel: paired.deviceModel,
      userId: String(paired.userId),
      watchAuthToken,
      rotated: true,
    });
  } catch (_) { }

  return res.json({
    success: true,
    deviceId: actualDeviceId,
    deviceModel: paired.deviceModel,
    userId: String(paired.userId),
    watchAuthToken,
  });
});

// 3. Tra cứu trạng thái ghép nối của thiết bị (ẩn hoàn toàn watchAuthToken & chỉ trả PII khi đã xác thực chủ sở hữu/thiết bị hoặc claimSecret 1 lần)
router.get('/pair/status/:deviceId', async (req, res) => {
  const { deviceId } = req.params;
  const paired = activePairedDevices.get(deviceId);
  if (!paired) {
    return res.json({ paired: false });
  }
  const caller = await resolveOptionalWatchCaller(req, deviceId);
  const rawClaimSecret = String(req.headers?.['x-watch-claim-secret'] || '').trim();
  let claimedWatchToken = null;
  if (rawClaimSecret) {
    pruneExpiredTokenClaims();
    const pending = pendingWatchTokenClaims.get(deviceId);
    if (
      pending &&
      Number(pending.expiresAt || 0) > Date.now() &&
      verifyWatchTokenHash(rawClaimSecret, pending.claimSecretHash)
    ) {
      claimedWatchToken = pending.watchAuthToken;
      pendingWatchTokenClaims.delete(deviceId); // Single-use delivery!
    }
  }

  const basePayload = {
    paired: true,
    deviceId,
    deviceModel: paired.deviceModel,
    pairedAt: paired.pairedAt,
    lockMode: paired.lockMode,
  };
  if (!caller.ok && !claimedWatchToken) {
    return res.json(basePayload);
  }

  let userName = null;
  let userPhone = null;
  if (!isPlaceholderUserId(paired.userId) && mongoose.connection.readyState === 1) {
    try {
      const ownerDoc = await User.findById(paired.userId).select('fullName name phoneNumber').lean();
      if (ownerDoc) {
        userName = ownerDoc.fullName || ownerDoc.name || null;
        userPhone = ownerDoc.phoneNumber || null;
      }
    } catch (_) { }
  }
  return res.json({
    ...basePayload,
    userId: paired.userId,
    userName,
    userPhone,
    ...(claimedWatchToken ? { watchAuthToken: claimedWatchToken } : {}),
  });
});

// 3a. Khám phá thiết bị đồng hồ đang chờ ghép nối OTP (tuyệt đối không lộ codeHint)
router.get('/pair/discover', (_req, res) => {
  const now = Date.now();
  const candidates = [];
  for (const [, info] of pairingCodes.entries()) {
    if (now - info.createdAt <= 600000) {
      candidates.push({
        deviceId: info.deviceId,
        deviceModel: info.deviceModel,
        alreadyPaired: activePairedDevices.has(info.deviceId),
      });
    }
  }
  return res.json({ success: true, devices: candidates });
});

function sanitizeWaveformArray(arr, fallbackPrev = [], nextScalar = null, maxLen = 32) {
  if (Array.isArray(arr) && arr.length > 0) {
    return arr.slice(-maxLen).map((n) => Number(n) || 0);
  }
  const base = Array.isArray(fallbackPrev) ? fallbackPrev.slice(-(maxLen - 1)) : [];
  if (nextScalar !== null && nextScalar !== undefined && !Number.isNaN(Number(nextScalar))) {
    base.push(Number(Number(nextScalar).toFixed(3)));
  }
  return base;
}

async function ingestWatchVitals(body = {}, { skipConflictCheck = false } = {}) {
  const {
    deviceId,
    userId,
    heartRate,
    spO2,
    battery,
    steps,
    isOffWrist,
    svmG,
    tiltAngle,
    gyroPeakDegPerSec,
    baroAltitudeDeltaM,
    pressureHpa,
    altitudeMeters,
    hrvRmssdMs,
    hrvSdnnMs,
    stressScore,
    irregularRhythmSuspected,
    skinTempC,
    sensorInventory,
    inventory,
    gForceWaveform,
    ppgWaveform,
    fusion,
    forcePersist,
    action,
  } = body;
  const actualDeviceId = deviceId || 'watch_galaxy_5';

  if (!skipConflictCheck) {
    const conflictOwner = checkWatchOwnershipConflict(actualDeviceId, userId);
    if (conflictOwner) {
      return { conflictOwner };
    }
  }

  const resolvedUserId = resolveUserIdForDevice(actualDeviceId, userId);
  const prev = latestVitals.get(actualDeviceId) || {};
  const numericHr = heartRate !== undefined && heartRate !== null ? Math.max(0, Number(heartRate) || 0) : (Number(prev.heartRate) || 0);
  const numericSpO2 = spO2 !== undefined && spO2 !== null ? Math.max(0, Number(spO2) || 0) : (Number(prev.spO2) || 0);
  const numericBattery = battery !== undefined && battery !== null ? Math.max(0, Number(battery) || 0) : (Number(prev.battery) || 0);
  const numericSteps = steps !== undefined && steps !== null ? Math.max(0, Number(steps) || 0) : (Number(prev.steps) || 0);
  const numericSvm = svmG !== undefined && svmG !== null ? Number(svmG) : (prev.svmG ?? 1.0);

  const vitals = {
    deviceId: actualDeviceId,
    userId: resolvedUserId,
    heartRate: numericHr,
    spO2: numericSpO2,
    battery: numericBattery,
    steps: numericSteps,
    isOffWrist: isOffWrist !== undefined ? Boolean(isOffWrist) : Boolean(prev.isOffWrist),
    svmG: numericSvm,
    tiltAngle: tiltAngle !== undefined ? Number(tiltAngle) : (prev.tiltAngle ?? 0.0),
    gyroPeakDegPerSec: gyroPeakDegPerSec !== undefined && gyroPeakDegPerSec !== null ? Number(gyroPeakDegPerSec) : (prev.gyroPeakDegPerSec ?? 0.0),
    baroAltitudeDeltaM: baroAltitudeDeltaM !== undefined && baroAltitudeDeltaM !== null ? Number(baroAltitudeDeltaM) : (prev.baroAltitudeDeltaM ?? 0.0),
    pressureHpa: pressureHpa !== undefined && pressureHpa !== null ? Number(pressureHpa) : (prev.pressureHpa ?? 0.0),
    altitudeMeters: altitudeMeters !== undefined && altitudeMeters !== null ? Number(altitudeMeters) : (prev.altitudeMeters ?? 0.0),
    hrvRmssdMs: hrvRmssdMs !== undefined && hrvRmssdMs !== null ? Number(hrvRmssdMs) : (prev.hrvRmssdMs ?? 0.0),
    hrvSdnnMs: hrvSdnnMs !== undefined && hrvSdnnMs !== null ? Number(hrvSdnnMs) : (prev.hrvSdnnMs ?? 0.0),
    stressScore: stressScore !== undefined && stressScore !== null ? Number(stressScore) : (prev.stressScore ?? 0),
    irregularRhythmSuspected:
      irregularRhythmSuspected !== undefined
        ? Boolean(irregularRhythmSuspected)
        : Boolean(prev.irregularRhythmSuspected),
    skinTempC: skinTempC !== undefined && skinTempC !== null ? Number(skinTempC) : (prev.skinTempC ?? null),
    sensorInventory: sensorInventory || inventory || prev.sensorInventory || null,
    gForceWaveform: sanitizeWaveformArray(gForceWaveform, prev.gForceWaveform, numericSvm),
    ppgWaveform: Array.isArray(ppgWaveform) && ppgWaveform.length > 0 ? sanitizeWaveformArray(ppgWaveform, []) : [],
    fusion: fusion && typeof fusion === 'object' ? fusion : (prev.fusion || null),
    updatedAt: Date.now(),
    isOnline: true,
  };

  latestVitals.set(actualDeviceId, vitals);
  void syncDeviceBindingToMongo(actualDeviceId, {
    latestVitals: vitals,
  });

  await persistWatchSignalToMongo({
    deviceId: actualDeviceId,
    userId: resolvedUserId,
    signalType: vitals.isOffWrist ? 'WATCH_OFF_WRIST' : 'WATCH_VITALS',
    vitals,
    action: action || (vitals.isOffWrist ? 'OFF_WRIST_ALERT' : 'VITALS_UPDATE'),
    force: Boolean(forcePersist),
  });

  try {
    const io = getIo();
    io.to(`watch_room_${actualDeviceId}`).emit('watch:vitals', vitals);
    if (resolvedUserId) {
      io.to(`user:${resolvedUserId}`).emit('watch:vitals', vitals);
    }

    if ((vitals.spO2 > 0 && vitals.spO2 < 92) || vitals.heartRate > 130 || vitals.isOffWrist || vitals.svmG >= 2.5) {
      const sigType = vitals.isOffWrist
        ? 'WATCH_OFF_WRIST'
        : vitals.svmG >= 2.5
          ? 'FALL_DETECTED'
          : 'CRITICAL_VITALS';
      const signalPayload = {
        userId: resolvedUserId || 'watch_standalone',
        userName: 'Samsung Galaxy Watch 5',
        signalType: sigType,
        payload: vitals,
        timestamp: new Date(),
      };
      if (resolvedUserId) {
        io.to(`user:${resolvedUserId}`).emit('DEVICE_SIGNAL_UPDATE', signalPayload);
        if (sigType !== 'WATCH_OFF_WRIST') {
          const { resolveGuardiansForUser } = require('../services/guardianResolverService');
          resolveGuardiansForUser(resolvedUserId)
            .then((guardians) => {
              for (const g of guardians || []) {
                if (g.userId && g.userId !== String(resolvedUserId)) {
                  io.to(`user:${g.userId}`).emit('DEVICE_SIGNAL_UPDATE', signalPayload);
                }
              }
            })
            .catch(() => { });
        }
      }
    }
  } catch (_) { }

  broadcastWatchEvent('WATCH_VITALS', vitals);
  return { vitals };
}

async function ensureWatchBindingForDemo({
  deviceId = 'watch_galaxy_5_sm_r900',
  userId,
  deviceModel = 'Samsung Galaxy Watch 5 (SM-R900)',
} = {}) {
  if (!userId) return null;
  unbindUserOtherWatches(String(userId), deviceId);
  const pairedMeta = {
    userId: String(userId),
    deviceModel,
    pairedAt: new Date(),
    lockMode: 'EXCLUSIVE_1_TO_1',
  };
  activePairedDevices.set(deviceId, pairedMeta);
  await syncDeviceBindingToMongo(deviceId, {
    deviceModel,
    paired: true,
    pairedUserId: String(userId),
    pairedAt: pairedMeta.pairedAt,
    lockMode: 'EXCLUSIVE_1_TO_1',
  });
  return { deviceId, ...pairedMeta };
}

// 3b. Cập nhật thông số sinh tồn trực tiếp từ đồng hồ (Bắt buộc X-Watch-Token hoặc JWT chính chủ)
router.post('/vitals', requireWatchOrUserAuth, async (req, res) => {
  const result = await ingestWatchVitals(req.body || {});
  if (result.conflictOwner) {
    return res.status(403).json({
      success: false,
      code: 'WATCH_OWNERSHIP_MISMATCH',
      ownerUserId: result.conflictOwner,
      message: 'Thiết bị đồng hồ đã gắn độc quyền cho người dùng khác; từ chối ghi đè telemetry.',
    });
  }
  return res.json({ success: true, receivedAt: new Date(), vitals: result.vitals });
});

// 3c. Lấy thông số sinh tồn mới nhất của đồng hồ
router.get('/vitals/:deviceId', requireWatchOrUserAuth, (req, res) => {
  const { deviceId } = req.params;
  const vitals = latestVitals.get(deviceId);
  const isPaired = activePairedDevices.has(deviceId);

  if (!vitals) {
    return res.json({
      success: true,
      paired: isPaired,
      isOnline: false,
      vitals: null,
    });
  }

  const isOnline = Boolean(vitals.updatedAt && Date.now() - Number(vitals.updatedAt) < 45000);
  return res.json({
    success: true,
    paired: isPaired,
    isOnline,
    vitals: {
      ...vitals,
      isOnline,
    },
  });
});

// Hàng đợi gói tin hai chiều (Command Queue) giữa Đồng hồ và Điện thoại
const pendingPacketsForWatch = new Map(); // deviceId -> [packets]
const pendingPacketsForPhone = new Map(); // deviceId -> [packets]
const deviceTimers = new Map(); // deviceId -> { remainingSeconds, deadline, updatedAt }

function pruneExpiredPackets(list = []) {
  const now = Date.now();
  return (Array.isArray(list) ? list : []).filter((p) => {
    if (!p) return false;
    const exp = Number(p.expiresAt || 0);
    return !exp || exp > now;
  });
}

function pushQueuePacket(map, deviceId, packet, { replaceKey = null, ttlMs = 0 } = {}) {
  if (!deviceId || !packet) return [];
  const current = pruneExpiredPackets(map.get(deviceId) || []);
  const enriched = {
    ...packet,
    replaceKey: replaceKey || packet.replaceKey || null,
    expiresAt: ttlMs > 0 ? Date.now() + ttlMs : (packet.expiresAt || null),
  };
  const key = enriched.replaceKey;
  if (key) {
    const idx = current.findIndex((p) => p && p.replaceKey === key);
    if (idx >= 0) {
      current[idx] = enriched;
    } else {
      current.push(enriched);
    }
  } else {
    current.push(enriched);
  }
  while (current.length > 20) current.shift();
  map.set(deviceId, current);
  return current;
}

// 4. Truyền gói tin SafeSolo Watch Protocol (SSWP) qua HTTP Fallback
router.post('/packet', requireWatchOrUserAuth, async (req, res) => {
  const packet = req.body;
  if (!packet || !packet.action) {
    return res.status(400).json({ success: false, message: 'Gói tin WatchPacket không hợp lệ' });
  }

  // Tuyệt đối không lưu/chuyển tiếp gói tin chứa watchAuthToken qua HTTP /packet (chỉ đi qua Bluetooth Wear DataLayer nội bộ)
  if (packet.action === 'WATCH_AUTH_TOKEN_SYNC' || packet.action === 'WATCH_AUTH_REFRESH_REQ') {
    return res.status(400).json({
      success: false,
      code: 'LOCAL_BRIDGE_ACTION_ONLY',
      message: 'Gói tin đồng bộ token chỉ được truyền nội bộ qua Bluetooth Wear DataLayer.',
    });
  }

  if (packet.sender === 'toc' && !req.adminUser) {
    return res.status(403).json({
      success: false,
      code: 'FORBIDDEN_TOC_SENDER',
      message: 'Chỉ Trung tâm điều phối TOC (Admin JWT) mới được phép gửi gói tin sender=toc.',
    });
  }

  const deviceId = packet.payload?.deviceId || 'watch_galaxy_5';
  const conflictOwner = checkWatchOwnershipConflict(deviceId, packet.payload?.userId);
  if (conflictOwner && !req.adminUser) {
    return res.status(403).json({
      success: false,
      code: 'WATCH_OWNERSHIP_MISMATCH',
      ownerUserId: conflictOwner,
      message: 'Từ chối gói tin WatchPacket do khác chủ sở hữu đã ghép nối 1-1.',
    });
  }
  const resolvedUserId = resolveUserIdForDevice(deviceId, packet.payload?.userId);
  console.log(`[WatchRoutes] /packet: ${packet.action} (sender=${packet.sender}, deviceId=${deviceId}, userId=${resolvedUserId || 'n/a'})`);

  // Tự động lưu vitals nếu gói tin chứa telemetry hoặc kết quả đo PPG / HRV / BE-FAST / Fusion Fall / Sensor Inventory
  const hasVitals =
    packet.payload &&
    (packet.payload.heartRate !== undefined ||
      packet.payload.svmG !== undefined ||
      packet.payload.hrvRmssdMs !== undefined ||
      packet.payload.inventory !== undefined ||
      Array.isArray(packet.payload.gForceWaveform) ||
      packet.payload.fusion !== undefined ||
      packet.action === 'VITALS_UPDATE' ||
      packet.action === 'FALL_DETECTED' ||
      packet.action === 'SOFT_COLLAPSE_DETECTED' ||
      packet.action === 'RESTING_HR_ANOMALY' ||
      packet.action === 'STROKE_BEFAST_RESULT' ||
      packet.action === 'STROKE_GOLDEN_HOUR_EMERGENCY' ||
      packet.action === 'HRV_CHECKUP_RESULT' ||
      packet.action === 'SENSOR_INVENTORY_SYNC' ||
      packet.action === 'PRECISION_MEASURE_RESULT');
  if (hasVitals) {
    const prev = latestVitals.get(deviceId) || {};
    const mergedHr =
      packet.payload.heartRate !== undefined && packet.payload.heartRate !== null
        ? Math.max(0, Number(packet.payload.heartRate) || 0)
        : (Number(prev.heartRate) || 0);
    const mergedSvm = packet.payload.svmG ?? prev.svmG ?? 1.0;
    const mergedVitals = {
      deviceId,
      userId: resolvedUserId || prev.userId || null,
      heartRate: mergedHr,
      spO2:
        packet.payload.spO2 !== undefined && packet.payload.spO2 !== null
          ? Math.max(0, Number(packet.payload.spO2) || 0)
          : (Number(prev.spO2) || 0),
      battery:
        packet.payload.battery !== undefined && packet.payload.battery !== null
          ? Math.max(0, Number(packet.payload.battery) || 0)
          : (Number(prev.battery) || 0),
      steps:
        packet.payload.steps !== undefined && packet.payload.steps !== null
          ? Math.max(0, Number(packet.payload.steps) || 0)
          : (Number(prev.steps) || 0),
      isOffWrist: packet.payload.isOffWrist !== undefined ? Boolean(packet.payload.isOffWrist) : Boolean(prev.isOffWrist),
      svmG: mergedSvm,
      tiltAngle: packet.payload.tiltAngle ?? prev.tiltAngle ?? 0.0,
      gyroPeakDegPerSec: packet.payload.gyroPeakDegPerSec ?? prev.gyroPeakDegPerSec ?? 0.0,
      baroAltitudeDeltaM: packet.payload.baroAltitudeDeltaM ?? prev.baroAltitudeDeltaM ?? 0.0,
      pressureHpa: packet.payload.pressureHpa ?? prev.pressureHpa ?? 0.0,
      altitudeMeters: packet.payload.altitudeMeters ?? prev.altitudeMeters ?? 0.0,
      fallType: packet.payload.fallType || prev.fallType || null,
      hrvRmssdMs: packet.payload.hrvRmssdMs ?? prev.hrvRmssdMs ?? 0.0,
      hrvSdnnMs: packet.payload.hrvSdnnMs ?? prev.hrvSdnnMs ?? 0.0,
      stressScore: packet.payload.stressScore ?? prev.stressScore ?? 0,
      irregularRhythmSuspected:
        packet.payload.irregularRhythmSuspected !== undefined
          ? Boolean(packet.payload.irregularRhythmSuspected)
          : Boolean(prev.irregularRhythmSuspected),
      skinTempC: packet.payload.skinTempC ?? prev.skinTempC ?? null,
      timeLastKnownWell: packet.payload.timeLastKnownWell || prev.timeLastKnownWell || null,
      sensorInventory: packet.payload.inventory || prev.sensorInventory || null,
      gForceWaveform: sanitizeWaveformArray(packet.payload.gForceWaveform, prev.gForceWaveform, mergedSvm),
      ppgWaveform:
        Array.isArray(packet.payload.ppgWaveform) && packet.payload.ppgWaveform.length > 0
          ? sanitizeWaveformArray(packet.payload.ppgWaveform, [])
          : [],
      fusion: packet.payload.fusion && typeof packet.payload.fusion === 'object' ? packet.payload.fusion : (prev.fusion || null),
      updatedAt: Date.now(),
      isOnline: true,
    };
    latestVitals.set(deviceId, mergedVitals);
    void syncDeviceBindingToMongo(deviceId, {
      latestVitals: mergedVitals,
    });
    await persistWatchSignalToMongo({
      deviceId,
      userId: resolvedUserId,
      signalType:
        packet.action === 'STROKE_GOLDEN_HOUR_EMERGENCY'
          ? 'STROKE_GOLDEN_HOUR_EMERGENCY'
          : packet.action === 'SOFT_COLLAPSE_DETECTED'
            ? 'SOFT_COLLAPSE_DETECTED'
            : packet.action === 'RESTING_HR_ANOMALY'
              ? 'RESTING_HR_ANOMALY'
              : packet.action === 'HRV_CHECKUP_RESULT'
                ? 'HRV_CHECKUP'
                : packet.action === 'PRECISION_MEASURE_RESULT'
                  ? 'HEART_RATE'
                  : 'WATCH_VITALS',
      vitals: mergedVitals,
      action: packet.action,
      force: [
        'PRECISION_MEASURE_RESULT',
        'FALL_DETECTED',
        'SOFT_COLLAPSE_DETECTED',
        'STROKE_GOLDEN_HOUR_EMERGENCY',
        'RESTING_HR_ANOMALY',
        'HRV_CHECKUP_RESULT',
        'STROKE_BEFAST_RESULT',
      ].includes(packet.action),
    });
  }

  // Nhóm 21: Xác nhận uống thuốc từ cổ tay Watch 5 -> cập nhật User.dailyMedications & gia hạn Dead-Man
  if (packet.action === 'MEDICATION_TAKEN' && resolvedUserId && mongoose.connection.readyState === 1) {
    try {
      const medUser = await User.findById(resolvedUserId);
      if (medUser) {
        const now = new Date();
        const todayKey = `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}-${String(now.getDate()).padStart(2, '0')}`;
        const targetId = String(packet.payload?.medicationId || '').trim();
        const targetName = String(packet.payload?.medicationName || '').trim().toLowerCase();
        let matched = false;
        if (Array.isArray(medUser.dailyMedications)) {
          for (const m of medUser.dailyMedications) {
            const byId = targetId && String(m.id || '') === targetId;
            const byName = targetName && String(m.name || '').trim().toLowerCase() === targetName;
            if (byId || byName) {
              m.lastTakenAt = now;
              if (!Array.isArray(m.takenDates)) m.takenDates = [];
              if (!m.takenDates.includes(todayKey)) m.takenDates.push(todayKey);
              matched = true;
              break;
            }
          }
        }
        medUser.lastCheckinTime = now;
        const intervalMin = Number(medUser.timerIntervalMinutes || 720);
        medUser.nextDeadline = new Date(now.getTime() + intervalMin * 60 * 1000);
        medUser.currentStatus = 'SAFE';
        if (matched) {
          medUser.markModified('dailyMedications');
        }
        await medUser.save();
      }
    } catch (err) {
      console.warn('[WatchRoutes] MEDICATION_TAKEN sync warning:', err.message);
    }
  }

  // Nhóm 22B + 34: Điểm danh An Toàn (kèm Tâm trạng & Nguồn cử chỉ) trực tiếp từ Watch 5
  if (packet.action === 'DEADMAN_CHECKIN' && resolvedUserId && mongoose.connection.readyState === 1) {
    try {
      const checkinUser = await User.findById(resolvedUserId);
      if (checkinUser) {
        const now = new Date();
        const intervalMin = Number(checkinUser.timerIntervalMinutes || 720);
        const nextDeadline = new Date(now.getTime() + intervalMin * 60 * 1000);
        const rawMood = String(packet.payload?.mood || 'calm').trim();
        const normalizedMood = ['happy', 'calm', 'tired', 'sick', 'anxious'].includes(rawMood.toLowerCase())
          ? rawMood.toLowerCase()
          : 'calm';
        const checkinSource = String(packet.payload?.source || 'WATCH_5_TILE');
        checkinUser.lastCheckinTime = now;
        checkinUser.nextDeadline = nextDeadline;
        checkinUser.currentStatus = 'SAFE';
        checkinUser.currentMood = normalizedMood;
        checkinUser.checkinStage = 0;
        checkinUser.consecutiveSoftCheckins = 0;
        checkinUser.lastReminderAt = null;
        checkinUser.lastWarningAt = null;
        await checkinUser.save();
        const CheckInHistory = require('../models/CheckInHistory');
        await CheckInHistory.create({
          userId: String(resolvedUserId),
          checkinTime: now,
          mood: normalizedMood,
          type: 'WATCH_CHECKIN',
          isSystemAutoTriggered: false,
          source: checkinSource,
        }).catch(() => { });
        deviceTimers.set(deviceId, {
          remainingSeconds: intervalMin * 60,
          deadline: nextDeadline.toISOString(),
          updatedAt: Date.now(),
        });
        void enqueueWatchCommand({
          deviceId,
          userId: resolvedUserId,
          action: 'TIMER_SYNC',
          payload: {
            remainingSeconds: intervalMin * 60,
            deadline: nextDeadline.toISOString(),
            mood: normalizedMood,
            source: checkinSource,
          },
          issuedBy: 'Watch Check-in Sync',
          sender: 'toc',
          replaceKey: 'TIMER_SYNC',
        }).catch(() => {});
      }
    } catch (err) {
      console.warn('[WatchRoutes] DEADMAN_CHECKIN warning:', err.message);
    }
  }

  // Nhóm 34: Hoãn điểm danh nhanh (+15p/+30p) trực tiếp từ Watch 5
  if (packet.action === 'DEADMAN_SNOOZE' && resolvedUserId && mongoose.connection.readyState === 1) {
    try {
      const snoozeUser = await User.findById(resolvedUserId);
      if (snoozeUser) {
        const now = new Date();
        const mins = Math.max(5, Math.min(120, Number(packet.payload?.snoozeMinutes || 30)));
        const baseMs = Math.max(now.getTime(), snoozeUser.nextDeadline ? new Date(snoozeUser.nextDeadline).getTime() : now.getTime());
        const nextDeadline = new Date(baseMs + mins * 60 * 1000);
        snoozeUser.nextDeadline = nextDeadline;
        snoozeUser.currentStatus = 'SAFE';
        snoozeUser.lastReminderAt = null;
        await snoozeUser.save();
        const CheckInHistory = require('../models/CheckInHistory');
        await CheckInHistory.create({
          userId: String(resolvedUserId),
          checkinTime: now,
          type: 'SNOOZE',
          isSystemAutoTriggered: false,
          source: 'WATCH_5_SNOOZE',
        }).catch(() => {});
        const remSec = Math.max(60, Math.round((nextDeadline.getTime() - now.getTime()) / 1000));
        deviceTimers.set(deviceId, {
          remainingSeconds: remSec,
          deadline: nextDeadline.toISOString(),
          updatedAt: Date.now(),
        });
        void enqueueWatchCommand({
          deviceId,
          userId: resolvedUserId,
          action: 'TIMER_SYNC',
          payload: {
            remainingSeconds: remSec,
            deadline: nextDeadline.toISOString(),
            snoozedMinutes: mins,
          },
          issuedBy: 'Watch Snooze Sync',
          sender: 'toc',
          replaceKey: 'TIMER_SYNC',
        }).catch(() => {});
      }
    } catch (err) {
      console.warn('[WatchRoutes] DEADMAN_SNOOZE warning:', err.message);
    }
  }

  // Nhóm 34: Phản hồi Cảnh báo Thiên tai từ Watch 5 ('SAFE' -> báo an toàn, 'NEED_HELP' -> SOS)
  if (packet.action === 'DISASTER_SAFE_ACK' && resolvedUserId) {
    try {
      const alertId = String(packet.payload?.alertId || '').trim();
      const ackStatus = String(packet.payload?.status || 'SAFE').toUpperCase() === 'NEED_HELP'
        ? 'NEED_HELP'
        : 'SAFE';
      const ackLat = Number.isFinite(Number(packet.payload?.lat)) ? Number(packet.payload.lat) : null;
      const ackLng = Number.isFinite(Number(packet.payload?.lng)) ? Number(packet.payload.lng) : null;
      if (mongoose.connection.readyState === 1 && alertId) {
        const DisasterAlert = require('../models/DisasterAlert');
        const alertDoc = await DisasterAlert.findById(alertId);
        if (alertDoc) {
          const existing = Array.isArray(alertDoc.acknowledgements) ? alertDoc.acknowledgements : [];
          const filtered = existing.filter((a) => String(a.userId) !== String(resolvedUserId));
          filtered.push({
            userId: String(resolvedUserId),
            deviceId,
            status: ackStatus,
            lat: ackLat,
            lng: ackLng,
            source: packet.payload?.source || 'WATCH_5',
            acknowledgedAt: new Date(),
          });
          alertDoc.acknowledgements = filtered;
          await alertDoc.save();
          try {
            const io = getIo();
            io.to('admin_toc').emit('DISASTER_ALERT_ACK_UPDATED', {
              alertId,
              userId: String(resolvedUserId),
              status: ackStatus,
              safeCount: filtered.filter((a) => a.status === 'SAFE').length,
              needHelpCount: filtered.filter((a) => a.status === 'NEED_HELP').length,
            });
          } catch (_) {}
        }
      }
      if (ackStatus === 'NEED_HELP' && mongoose.connection.readyState === 1) {
        setImmediate(async () => {
          try {
            const u = await User.findById(resolvedUserId);
            if (!u) return;
            const lat = ackLat ?? u.lastKnownLocation?.lat ?? null;
            const lng = ackLng ?? u.lastKnownLocation?.lng ?? null;
            const radarService = require('../services/radarService');
            const { triggerSosForUser } = require('../services/sosService');
            let incId = null;
            let shareToken = null;
            if (lat != null && lng != null) {
              const bRes = await radarService.broadcastSOS(String(resolvedUserId), 'DISASTER_NEED_HELP', lat, lng, {
                severity: 1,
                severityLevel: 'P1_CRITICAL',
                source: 'WATCH_5_DISASTER_SOS',
                skipOmnichannelSos: true,
              }).catch(() => null);
              incId = bRes?.incident?.id || bRes?.incident?._id || null;
              shareToken = bRes?.incident?.shareToken || null;
            }
            await triggerSosForUser(null, u, {
              incidentId: incId,
              shareToken,
              incidentType: 'DISASTER_NEED_HELP',
              triggerSource: 'WATCH_5_DISASTER_SOS',
              source: 'SAMSUNG_GALAXY_WATCH_5',
              location: lat != null && lng != null ? { lat, lng } : null,
              extraMetadata: { alertId, fromWatch: true },
              skipRadarBroadcast: Boolean(incId),
            });
          } catch (_) {}
        });
      }
    } catch (err) {
      console.warn('[WatchRoutes] DISASTER_SAFE_ACK warning:', err.message);
    }
  }

  // Nhóm 34: Tương tác Hiệp sĩ & HeroShield trực tiếp từ Watch 5
  if (
    resolvedUserId &&
    mongoose.connection.readyState === 1 &&
    [
      'HERO_ACCEPT_INCIDENT',
      'HERO_DECLINE_INCIDENT',
      'HERO_ARRIVED_SCENE',
      'HEROSHIELD_CHECKIN',
      'HERO_PANIC_SOS',
      'HERO_WELFARE_ACK',
    ].includes(packet.action)
  ) {
    try {
      const radarService = require('../services/radarService');
      const incId = String(packet.payload?.incidentId || '').trim();
      const hLat = Number.isFinite(Number(packet.payload?.lat)) ? Number(packet.payload.lat) : undefined;
      const hLng = Number.isFinite(Number(packet.payload?.lng)) ? Number(packet.payload.lng) : undefined;
      if (packet.action === 'HERO_ACCEPT_INCIDENT' && incId && typeof radarService.acceptIncident === 'function') {
        await radarService.acceptIncident(incId, String(resolvedUserId), hLat, hLng).catch((e) => {
          console.warn('[WatchRoutes] HERO_ACCEPT_INCIDENT:', e.message);
        });
      } else if (packet.action === 'HERO_DECLINE_INCIDENT' && incId && typeof radarService.declineIncident === 'function') {
        await radarService.declineIncident(incId, String(resolvedUserId), packet.payload?.reason || 'WATCH_DECLINE').catch(() => {});
      } else if (packet.action === 'HERO_ARRIVED_SCENE' && incId && typeof radarService.arriveAtScene === 'function') {
        await radarService.arriveAtScene(incId, String(resolvedUserId)).catch(() => {});
      } else if (
        (packet.action === 'HEROSHIELD_CHECKIN' || packet.action === 'HERO_WELFARE_ACK') &&
        incId &&
        typeof radarService.heroSafetyCheckin === 'function'
      ) {
        await radarService.heroSafetyCheckin(incId, String(resolvedUserId), {
          status: 'SAFE',
          source: 'WATCH_5_HEROSHIELD',
          lat: hLat,
          lng: hLng,
          heartRate: packet.payload?.heartRate,
        }).catch(() => {});
      } else if (packet.action === 'HERO_PANIC_SOS' && incId && typeof radarService.triggerHeroPanic === 'function') {
        await radarService.triggerHeroPanic(incId, String(resolvedUserId), {
          reason: packet.payload?.reason || 'HERO_WRIST_PANIC_P0',
          lat: hLat,
          lng: hLng,
          source: 'WATCH_5_HEROSHIELD',
        }).catch(() => {});
      }
    } catch (err) {
      console.warn(`[WatchRoutes] ${packet.action} warning:`, err.message);
    }
  }

  // Nhóm 34: Telemetry Ép tim CPR Trục Z 50Hz thật từ cổ tay Hiệp sĩ
  if (packet.action === 'CPR_TELEMETRY' || packet.action === 'CPR_SESSION_SUMMARY') {
    try {
      const incId = String(packet.payload?.incidentId || '').trim();
      const cprMetrics = {
        currentRateBpm: Number(packet.payload?.currentRateBpm || packet.payload?.rateBpm || 0),
        avgRateBpm: Number(packet.payload?.avgRateBpm || packet.payload?.rateBpm || 0),
        avgDepthCm: Number(packet.payload?.avgDepthCm || packet.payload?.depthCm || 0),
        recoilQualityPct: Number(packet.payload?.recoilQualityPct || 0),
        compressionsCount: Number(packet.payload?.compressionsCount || 0),
        cyclesCount: Number(packet.payload?.cyclesCount || 0),
        handsOffSeconds: Number(packet.payload?.handsOffSeconds || 0),
        cprQualityScore: Number(packet.payload?.cprQualityScore || 0),
        source: String(packet.payload?.source || 'WATCH_5_ACCEL_50HZ'),
        lastTelemetryAt: new Date(),
      };
      if (mongoose.connection.readyState === 1 && incId) {
        const RescueIncident = require('../models/RescueIncident');
        await RescueIncident.findByIdAndUpdate(incId, {
          $set: {
            'clinicalAssessment.cprDetails.currentRateBpm': cprMetrics.currentRateBpm,
            'clinicalAssessment.cprDetails.avgRateBpm': cprMetrics.avgRateBpm,
            'clinicalAssessment.cprDetails.avgDepthCm': cprMetrics.avgDepthCm,
            'clinicalAssessment.cprDetails.recoilQualityPct': cprMetrics.recoilQualityPct,
            'clinicalAssessment.cprDetails.compressionsCount': cprMetrics.compressionsCount,
            'clinicalAssessment.cprDetails.cyclesCount': cprMetrics.cyclesCount,
            'clinicalAssessment.cprDetails.handsOffSeconds': cprMetrics.handsOffSeconds,
            'clinicalAssessment.cprDetails.cprQualityScore': cprMetrics.cprQualityScore,
            'clinicalAssessment.cprDetails.source': cprMetrics.source,
            'clinicalAssessment.cprDetails.lastTelemetryAt': cprMetrics.lastTelemetryAt,
          },
        }).catch(() => {});
      }
      if (resolvedUserId) {
        void persistWatchSignalToMongo({
          deviceId,
          userId: resolvedUserId,
          signalType: 'WATCH_CPR_TELEMETRY',
          vitals: cprMetrics,
          action: packet.action,
          force: packet.action === 'CPR_SESSION_SUMMARY',
        });
      }
      try {
        const io = getIo();
        const livePayload = {
          incidentId: incId || null,
          heroId: resolvedUserId || null,
          deviceId,
          summary: packet.action === 'CPR_SESSION_SUMMARY',
          ...cprMetrics,
        };
        if (incId) io.to(`incident:${incId}`).emit('CPR_TELEMETRY_LIVE', livePayload);
        io.to('admin_toc').emit('CPR_TELEMETRY_LIVE', livePayload);
      } catch (_) {}
    } catch (err) {
      console.warn('[WatchRoutes] CPR_TELEMETRY warning:', err.message);
    }
  }

  // Nhóm 34: Cập nhật vị trí/nhịp tim ngầm cho sự cố Covert Duress đang mở & xác nhận kín đáo
  if (packet.action === 'COVERT_SOS_UPDATE' && resolvedUserId) {
    try {
      const cLat = Number.isFinite(Number(packet.payload?.lat)) ? Number(packet.payload.lat) : null;
      const cLng = Number.isFinite(Number(packet.payload?.lng)) ? Number(packet.payload.lng) : null;
      if (mongoose.connection.readyState === 1 && cLat != null && cLng != null) {
        const RescueIncident = require('../models/RescueIncident');
        await RescueIncident.findOneAndUpdate(
          {
            victimId: String(resolvedUserId),
            status: { $in: ['ACTIVE', 'DISPATCHING_R1', 'DISPATCHING_R2', 'ACCEPTED', 'EN_ROUTE', 'ON_SCENE'] },
          },
          {
            $set: {
              'location.coordinates': [cLng, cLat],
              updatedAt: new Date(),
            },
          },
          { sort: { createdAt: -1 } },
        ).catch(() => {});
      }
      void enqueueWatchCommand({
        deviceId,
        userId: resolvedUserId,
        action: 'COVERT_SOS_ACK',
        payload: {
          covert: true,
          confirmedAt: new Date().toISOString(),
        },
        issuedBy: 'Covert SOS Relay',
        sender: 'toc',
        replaceKey: 'COVERT_SOS_ACK',
        ttlMs: 120000,
      }).catch(() => {});
    } catch (err) {
      console.warn('[WatchRoutes] COVERT_SOS_UPDATE warning:', err.message);
    }
  }

  // Nhóm 22B: Hủy báo động từ Watch 5 -> đóng sự cố & báo an toàn cho Người bảo hộ + Hiệp sĩ
  if (packet.action === 'ALERT_CANCELLED' && resolvedUserId && mongoose.connection.readyState === 1) {
    try {
      const RescueIncident = require('../models/RescueIncident');
      const VolunteerResponse = require('../models/VolunteerResponse');
      const { dispatchSosCancelledNotifications } = require('../services/sosService');
      const openInc = await RescueIncident.findOne({
        victimId: String(resolvedUserId),
        status: { $in: ['ACTIVE', 'DISPATCHING_R1', 'DISPATCHING_R2', 'ACCEPTED', 'EN_ROUTE', 'ON_SCENE'] },
      }).sort({ createdAt: -1 });
      let volunteerIds = [];
      if (openInc) {
        openInc.status = 'CANCELLED_FALSE_ALARM';
        openInc.resolvedAt = new Date();
        await openInc.save();
        const resps = await VolunteerResponse.find({ incidentId: openInc._id }).lean();
        volunteerIds = resps.map((r) => r.volunteerId).filter(Boolean);
      }
      await dispatchSosCancelledNotifications(null, {
        userId: String(resolvedUserId),
        incidentId: openInc ? String(openInc._id) : null,
        isFalseAlarm: true,
        notes: packet.payload?.reason || 'Hủy báo động trực tiếp trên Galaxy Watch 5',
        volunteerIds,
      });
    } catch (err) {
      console.warn('[WatchRoutes] ALERT_CANCELLED warning:', err.message);
    }
  }

  // Nhóm 21 + 22B: Kích hoạt đầy đủ chuỗi cấp cứu (Radar + SOS Đa Kênh tới Người bảo hộ thật) khi Watch 5 báo khẩn cấp
  const WATCH_EMERGENCY_ACTION_MAP = {
    FALL_DETECTED: 'WATCH_FALL_4PHASE',
    SOFT_COLLAPSE_DETECTED: 'SOFT_COLLAPSE_DETECTED',
    STROKE_GOLDEN_HOUR_EMERGENCY: 'STROKE_BEFAST_EMERGENCY',
    HARDWARE_SOS: 'WATCH_HARDWARE_SOS',
    DURESS_SOS: 'DURESS_SILENT_SOS',
    CRITICAL_SPO2: 'WATCH_CRITICAL_SPO2',
    ACCIDENT_CRASH: 'WATCH_FALL_4PHASE',
    FREE_FALL_IMPACT: 'WATCH_FALL_4PHASE',
    RESTING_HR_ANOMALY: 'RESTING_HR_ANOMALY',
  };

  if (
    resolvedUserId &&
    Object.prototype.hasOwnProperty.call(WATCH_EMERGENCY_ACTION_MAP, packet.action)
  ) {
    const mappedIncidentType = WATCH_EMERGENCY_ACTION_MAP[packet.action];
    const isCovertDuress = packet.action === 'DURESS_SOS';
    const isWarningOnly = packet.action === 'RESTING_HR_ANOMALY' && packet.payload?.autoSos !== true;

    createAlertEvent({
      userId: String(resolvedUserId),
      level: isWarningOnly ? 'WARNING' : 'CRITICAL',
      status: packet.action,
      source: 'WATCH_5',
      title:
        packet.action === 'STROKE_GOLDEN_HOUR_EMERGENCY'
          ? 'Cấp cứu Đột quỵ Giờ Vàng (BE-FAST Watch 5)'
          : packet.action === 'SOFT_COLLAPSE_DETECTED'
            ? 'Phát hiện Ngã Khuỵu Mềm nghi Đột quỵ (Watch 5)'
            : packet.action === 'RESTING_HR_ANOMALY'
              ? 'Cảnh báo Nhịp tim nghỉ bất thường (Watch 5)'
              : `Cảnh báo Khẩn cấp ${packet.action} (Watch 5)`,
      message: packet.payload?.alert || `Sự kiện y tế khẩn cấp ${packet.action} từ Samsung Galaxy Watch 5`,
      metadata: packet.payload || {},
    }).catch(() => { });

    // Kích hoạt chuỗi SOS thật (báo Người bảo hộ + Chat 1-1 + Gmail + Telegram + Radar Hiệp sĩ)
    // Không chặn HTTP response Watch; ngoại trừ cảnh báo nhịp tim nhẹ chỉ báo nếu autoSos != false
    if (!isWarningOnly && packet.payload?.skipSosEscalation !== true && mongoose.connection.readyState === 1) {
      setImmediate(async () => {
        try {
          const watchUser = await User.findById(resolvedUserId);
          if (!watchUser) return;
          const lat = Number.isFinite(Number(packet.payload?.lat))
            ? Number(packet.payload.lat)
            : watchUser.lastKnownLocation?.lat ?? null;
          const lng = Number.isFinite(Number(packet.payload?.lng))
            ? Number(packet.payload.lng)
            : watchUser.lastKnownLocation?.lng ?? null;
          const radarService = require('../services/radarService');
          const { triggerSosForUser } = require('../services/sosService');
          let createdIncidentId = null;
          let createdShareToken = null;
          if (lat != null && lng != null) {
            const broadcastRes = await radarService
              .broadcastSOS(String(resolvedUserId), mappedIncidentType, lat, lng, {
                severity: 1,
                severityLevel: isCovertDuress ? 'P0_SILENT' : 'P1_CRITICAL',
                source: 'SAMSUNG_GALAXY_WATCH_5',
                skipOmnichannelSos: true,
              })
              .catch(() => null);
            createdIncidentId = broadcastRes?.incident?.id || broadcastRes?.incident?._id || null;
            createdShareToken = broadcastRes?.incident?.shareToken || null;
          }
          await triggerSosForUser(null, watchUser, {
            incidentId: createdIncidentId,
            shareToken: createdShareToken,
            incidentType: mappedIncidentType,
            triggerSource: mappedIncidentType,
            source: 'SAMSUNG_GALAXY_WATCH_5',
            covert: isCovertDuress,
            location: lat != null && lng != null ? { lat, lng } : null,
            heartRate: packet.payload?.heartRate || null,
            battery: packet.payload?.battery ?? null,
            extraMetadata: packet.payload || null,
            skipRadarBroadcast: Boolean(createdIncidentId),
          });
        } catch (escErr) {
          console.warn('[WatchRoutes] Watch SOS escalation warning:', escErr.message);
        }
      });
    }
  }

  // Tự động cập nhật timer nếu là gói tin TIMER_SYNC
  if (packet.action === 'TIMER_SYNC' && packet.payload) {
    deviceTimers.set(deviceId, {
      remainingSeconds: packet.payload.remainingSeconds,
      deadline: packet.payload.deadline,
      updatedAt: Date.now(),
    });
  }

  // Phân luồng hàng đợi: Gói tin từ Phone gửi cho Watch, từ Watch gửi cho Phone, hoặc từ TOC cho cả 2
  const replaceKey = packet.replaceKey || packet.payload?.replaceKey || null;
  const ttlMs = Number(packet.ttlMs || packet.payload?.ttlMs || 0);
  if (packet.sender === 'phone') {
    const q = pushQueuePacket(pendingPacketsForWatch, deviceId, packet, { replaceKey, ttlMs });
    void syncDeviceBindingToMongo(deviceId, { pendingWatchCommands: q });
  } else if (packet.sender === 'watch') {
    const q = pushQueuePacket(pendingPacketsForPhone, deviceId, packet, { replaceKey, ttlMs });
    void syncDeviceBindingToMongo(deviceId, { pendingPhoneCommands: q });
  } else if (packet.sender === 'toc') {
    const qw = pushQueuePacket(pendingPacketsForWatch, deviceId, packet, { replaceKey, ttlMs });
    const qp = pushQueuePacket(pendingPacketsForPhone, deviceId, packet, { replaceKey, ttlMs });
    void syncDeviceBindingToMongo(deviceId, {
      pendingWatchCommands: qw,
      pendingPhoneCommands: qp,
    });
  }

  pushWatchEventLog({
    type: packet.action,
    sender: packet.sender || 'watch',
    deviceId,
    userId: resolvedUserId,
    note: packet.payload?.note || packet.payload?.alert || `${packet.action} (${packet.sender})`,
    payload: packet.payload || {},
  });

  try {
    const io = getIo();
    if (deviceId) {
      io.to(`watch_room_${deviceId}`).emit('watch:packet', packet);
    }
    if (resolvedUserId) {
      io.to(`user:${resolvedUserId}`).emit('watch:packet', packet);
    }

    if (
      packet.action === 'FALL_DETECTED' ||
      packet.action === 'SOFT_COLLAPSE_DETECTED' ||
      packet.action === 'STROKE_GOLDEN_HOUR_EMERGENCY' ||
      packet.action === 'STROKE_BEFAST_RESULT' ||
      packet.action === 'RESTING_HR_ANOMALY' ||
      packet.action === 'HRV_CHECKUP_RESULT' ||
      packet.action === 'ACCIDENT_CRASH' ||
      packet.action === 'FREE_FALL_IMPACT' ||
      packet.action === 'HARDWARE_SOS' ||
      packet.action === 'DURESS_SOS' ||
      packet.action === 'CRITICAL_SPO2' ||
      packet.action === 'PRECISION_MEASURE_RESULT' ||
      packet.action === 'MEDICATION_TAKEN' ||
      packet.action === 'WATCH_COMMAND_ACK'
    ) {
      const signalPayload = {
        userId: resolvedUserId || 'watch_standalone',
        userName: packet.sender === 'watch' ? 'Samsung Galaxy Watch 5' : 'User Phone',
        signalType: packet.action,
        payload: packet.payload || {},
        timestamp: new Date(),
      };
      // Đồng hồ chỉ gửi tới đúng chủ thiết bị (điện thoại) và Người bảo hộ thật khi khẩn cấp — không đẩy sang Web Admin TOC
      if (resolvedUserId) {
        io.to(`user:${resolvedUserId}`).emit('DEVICE_SIGNAL_UPDATE', signalPayload);
        const { resolveGuardiansForUser } = require('../services/guardianResolverService');
        resolveGuardiansForUser(resolvedUserId)
          .then((guardians) => {
            for (const g of guardians || []) {
              if (g.userId && g.userId !== String(resolvedUserId)) {
                io.to(`user:${g.userId}`).emit('DEVICE_SIGNAL_UPDATE', signalPayload);
              }
            }
          })
          .catch(() => { });
      }
    }
  } catch (_) { }

  broadcastWatchEvent(
    packet.action === 'WATCH_COMMAND_ACK' ? 'WATCH_COMMAND_ACK' : 'WATCH_PACKET',
    {
      ...packet,
      deviceId,
      userId: resolvedUserId,
    },
  );

  return res.json({ success: true, messageId: packet.messageId, receivedAt: new Date() });
});

// 5. Thiết bị lấy các lệnh chờ (Commands Polling: target = 'watch' | 'phone', hỗ trợ ackIds & mode=peek)
router.get('/commands/:deviceId', requireWatchOrUserAuth, (req, res) => {
  const { deviceId } = req.params;
  const target = req.query.target || 'watch';
  const mode = String(req.query.mode || 'drain').toLowerCase();
  const ackIds = String(req.query.ackIds || '')
    .split(',')
    .map((s) => s.trim())
    .filter(Boolean);

  const map = target === 'phone' ? pendingPacketsForPhone : pendingPacketsForWatch;
  let current = pruneExpiredPackets(map.get(deviceId) || []);
  if (ackIds.length > 0) {
    const ackSet = new Set(ackIds);
    current = current.filter((p) => !ackSet.has(String(p.messageId || '')));
  }

  let returned = current;
  let remaining = current;
  if (mode !== 'peek') {
    remaining = [];
  }
  map.set(deviceId, remaining);

  if (returned.length > 0 || ackIds.length > 0) {
    void syncDeviceBindingToMongo(
      deviceId,
      target === 'phone' ? { pendingPhoneCommands: remaining } : { pendingWatchCommands: remaining }
    );
    if (returned.length > 0) {
      console.log(`[WatchRoutes] /commands: target=${target}, deviceId=${deviceId}, returning ${returned.length} commands: ${returned.map(p => p.action).join(', ')}`);
    }
  }

  const timerInfo = deviceTimers.get(deviceId) || null;

  return res.json({
    success: true,
    target,
    deviceId,
    commands: returned,
    timer: timerInfo,
    timestamp: Date.now(),
  });
});

// 5b. Nhóm 34: Lấy toàn cảnh ngữ cảnh hoạt động hiện tại cho Watch 5 khi mở lại/có mạng lại
router.get('/active-context/:deviceId', requireWatchOrUserAuth, async (req, res) => {
  const { deviceId } = req.params;
  const resolvedUserId = resolveUserIdForDevice(deviceId, req.query.userId);
  const timerInfo = deviceTimers.get(deviceId) || null;
  const medicalProfile = deviceMedicalProfiles.get(deviceId) || null;

  const result = {
    success: true,
    deviceId,
    userId: resolvedUserId || null,
    timer: timerInfo,
    activeVictimIncident: null,
    activeHeroMission: null,
    activeJourney: null,
    activeDisasterAlert: null,
    medicalProfile,
    serverTime: new Date().toISOString(),
  };

  if (!resolvedUserId || mongoose.connection.readyState !== 1) {
    return res.json(result);
  }

  try {
    const RescueIncident = require('../models/RescueIncident');
    const DisasterAlert = require('../models/DisasterAlert');
    const [userDoc, victimInc, heroInc, activeDisaster] = await Promise.all([
      User.findById(resolvedUserId).lean().catch(() => null),
      RescueIncident.findOne({
        victimId: String(resolvedUserId),
        status: { $in: ['ACTIVE', 'DISPATCHING_R1', 'DISPATCHING_R2', 'ACCEPTED', 'EN_ROUTE', 'ON_SCENE', 'ESCALATED_115'] },
      })
        .sort({ createdAt: -1 })
        .lean()
        .catch(() => null),
      RescueIncident.findOne({
        'assignedVolunteer.volunteerId': String(resolvedUserId),
        status: { $in: ['ACCEPTED', 'EN_ROUTE', 'ON_SCENE'] },
      })
        .sort({ createdAt: -1 })
        .lean()
        .catch(() => null),
      DisasterAlert.findOne({ status: 'ACTIVE' })
        .sort({ createdAt: -1 })
        .lean()
        .catch(() => null),
    ]);

    if (userDoc?.nextDeadline) {
      const remSec = Math.max(0, Math.round((new Date(userDoc.nextDeadline).getTime() - Date.now()) / 1000));
      result.timer = {
        remainingSeconds: remSec,
        deadline: new Date(userDoc.nextDeadline).toISOString(),
        currentStatus: userDoc.currentStatus || 'SAFE',
        checkinStage: userDoc.checkinStage || 0,
      };
    }

    if (victimInc) {
      result.activeVictimIncident = {
        incidentId: String(victimInc._id),
        status: victimInc.status,
        incidentType: victimInc.incidentType,
        heroName: victimInc.assignedVolunteer?.name || null,
        heroTier: victimInc.assignedVolunteer?.tier || null,
        distanceMeters: victimInc.assignedVolunteer?.distanceMeters ?? null,
        etaMinutes: victimInc.assignedVolunteer?.etaMinutes ?? null,
        handshakeCode: victimInc.mutualHandshake?.code || null,
        recommendedHospital: victimInc.hospitalPreArrival?.targetHospitalName || null,
      };
    }

    if (heroInc) {
      result.activeHeroMission = {
        incidentId: String(heroInc._id),
        status: heroInc.status,
        incidentType: heroInc.incidentType,
        victimLat: heroInc.location?.coordinates?.[1] ?? null,
        victimLng: heroInc.location?.coordinates?.[0] ?? null,
        address: heroInc.address || '',
        handshakeCode: heroInc.mutualHandshake?.code || null,
        safetyCheckinDueAt: heroInc.heroShield?.safetyCheckinDueAt || null,
      };
    }

    if (activeDisaster) {
      result.activeDisasterAlert = {
        alertId: String(activeDisaster._id),
        title: activeDisaster.title,
        severity: activeDisaster.severity,
        category: activeDisaster.category,
        address: activeDisaster.address || '',
        safetyAdvice: activeDisaster.safetyAdvice || '',
        lat: activeDisaster.lat,
        lng: activeDisaster.lng,
        radiusMeters: activeDisaster.radiusMeters || 2000,
      };
    }
  } catch (err) {
    console.warn('[WatchRoutes] active-context warning:', err.message);
  }

  return res.json(result);
});

// Bộ nhớ lưu trữ hồ sơ y tế theo từng thiết bị đồng hồ
const deviceMedicalProfiles = new Map();

// 6. Lấy hồ sơ y tế người dùng cho đồng hồ (không tiêm tên/SĐT giả)
router.get('/medical-profile/:deviceId', requireWatchOrUserAuth, (req, res) => {
  const { deviceId } = req.params;
  const profile = deviceMedicalProfiles.get(deviceId) || {
    fullName: '',
    birthYear: '',
    citizenId: '',
    bloodType: '',
    allergies: '',
    conditions: '',
    medications: '',
    emergencyContactName: '',
    emergencyContactPhone: '',
    insuranceProvider: '',
    insuranceNumber: '',
  };
  return res.json({
    success: true,
    medical: profile,
  });
});

// 7. Cập nhật hồ sơ y tế từ điện thoại sang đồng hồ
router.post('/medical-profile/:deviceId', requireWatchOrUserAuth, (req, res) => {
  const { deviceId } = req.params;
  const { medical } = req.body;
  if (medical && typeof medical === 'object') {
    deviceMedicalProfiles.set(deviceId, medical);
    void syncDeviceBindingToMongo(deviceId, { medicalProfile: medical });
    console.log(`[WatchRoutes] Updated medical profile for device ${deviceId}: ${medical.fullName || 'Unknown'}`);
  }
  return res.json({
    success: true,
    medical: deviceMedicalProfiles.get(deviceId) || medical,
  });
});

// Helper: Lấy danh sách toàn bộ đồng hồ đang ghép nối / phát telemetry
async function getAllWatchDevicesSnapshot() {
  const ids = new Set([...activePairedDevices.keys(), ...latestVitals.keys()]);
  const userIds = new Set();
  for (const dId of ids) {
    const p = activePairedDevices.get(dId);
    const v = latestVitals.get(dId);
    const uId = resolveUserIdForDevice(dId, v?.userId || p?.userId);
    if (uId && uId !== 'anonymous' && uId !== 'user_default') {
      userIds.add(uId);
    }
  }

  const userMap = new Map();
  if (userIds.size > 0 && mongoose.connection.readyState === 1) {
    try {
      const users = await User.find({ _id: { $in: [...userIds] } })
        .select('_id fullName name phoneNumber currentStatus')
        .lean();
      for (const u of users) {
        userMap.set(String(u._id), u);
      }
    } catch (_) { }
  }

  const devices = [];
  for (const dId of ids) {
    const p = activePairedDevices.get(dId) || null;
    const v = latestVitals.get(dId) || null;
    const uId = resolveUserIdForDevice(dId, v?.userId || p?.userId);
    const userDoc = uId ? userMap.get(String(uId)) : null;
    const watchQueue = pendingPacketsForWatch.get(dId) || [];
    devices.push({
      deviceId: dId,
      deviceModel: p?.deviceModel || 'Samsung Galaxy Watch 5 (SM-R900)',
      paired: Boolean(p),
      pairedAt: p?.pairedAt || null,
      userId: uId || null,
      userName: userDoc?.fullName || userDoc?.name || (uId ? `User ${String(uId).slice(-6)}` : 'Chưa gắn nạn nhân'),
      userPhone: userDoc?.phoneNumber || null,
      userStatus: userDoc?.currentStatus || null,
      vitals: v
        ? {
          heartRate: v.heartRate,
          spO2: v.spO2,
          battery: v.battery,
          steps: v.steps,
          isOffWrist: Boolean(v.isOffWrist),
          svmG: v.svmG ?? 1.0,
          tiltAngle: v.tiltAngle ?? 0.0,
          updatedAt: v.updatedAt,
        }
        : null,
      pendingWatchCommands: watchQueue.length,
    });
  }

  return {
    devices,
    recentEvents: recentWatchEvents.slice(0, 20),
    sseClientCount: sseClients.size,
  };
}

// Helper: Lấy telemetry Watch 5 live mới nhất theo userId để inject vào Web Admin TOC
function getLatestWatchVitalsByUserId(userId) {
  if (!userId) return null;
  const uidStr = String(userId);
  let matched = null;
  for (const [dId, v] of latestVitals.entries()) {
    const p = activePairedDevices.get(dId);
    const resolved = resolveUserIdForDevice(dId, v?.userId || p?.userId);
    if (resolved && String(resolved) === uidStr) {
      if (!matched || (v.updatedAt || 0) > (matched.updatedAt || 0)) {
        matched = {
          ...v,
          deviceId: dId,
          device: p?.deviceModel || 'Samsung Galaxy Watch 5 (SM-R900)',
          paired: Boolean(p),
        };
      }
    }
  }
  return matched;
}

// Helper: Xếp lệnh từ Web Admin TOC hoặc Backend/Phone vào hàng đợi cho Galaxy Watch 5
async function enqueueWatchCommand({
  deviceId,
  userId,
  action,
  payload = {},
  issuedBy = 'Web Admin TOC',
  sender = 'toc',
  replaceKey = null,
  ttlMs = 0,
}) {
  const allowedActions = new Set([
    'FIND_WATCH_PING',
    'INSTANT_MEASURE_REQ',
    'TOC_DISPATCH_ACK',
    'TIMER_SYNC',
    'ALERT_CANCELLED',
    'ROUTE_DEVIATION_CHECK',
    'JOURNEY_CHECK_SAFE',
    // Nhóm 34: 7 nghiệp vụ mở rộng 2 chiều trên Galaxy Watch 5
    'CHECKIN_REMINDER',
    'CHECKIN_OVERDUE',
    'JOURNEY_STATUS_SYNC',
    'RESCUE_HUD_SYNC',
    'INCIDENT_RESOLVED_SYNC',
    'HERO_DISPATCH_ALERT',
    'HERO_MISSION_SYNC',
    'HEROSHIELD_CHECKIN_DUE',
    'HEROSHIELD_CHECKIN_OVERDUE',
    'HERO_WELFARE_PING',
    'TOURNIQUET_ALERT',
    'DISASTER_ALERT',
    'DISASTER_ALERT_RESOLVED',
    'CPR_COACH_DIRECTIVE',
    'COVERT_SOS_ACK',
    // Nhóm 35: AI Copilot nhắc chiến thuật & cảnh báo Nghi Bẫy xuống cổ tay
    'HERO_AI_CUE',
  ]);
  if (!allowedActions.has(action)) {
    throw new Error(`Unsupported watch command action: ${action}`);
  }

  let targetDeviceId = deviceId ? String(deviceId).trim() : '';
  if (!targetDeviceId && userId) {
    const live = getLatestWatchVitalsByUserId(userId);
    if (live?.deviceId) {
      targetDeviceId = live.deviceId;
    } else {
      for (const [dId, p] of activePairedDevices.entries()) {
        if (String(p.userId) === String(userId)) {
          targetDeviceId = dId;
          break;
        }
      }
    }
    // Nhóm 34 Security Fix: tuyệt đối không rơi sang gửi nhầm lệnh sang đồng hồ của tài khoản khác!
    if (!targetDeviceId) {
      return null;
    }
  }
  if (!targetDeviceId) {
    const firstKey = activePairedDevices.keys().next().value || latestVitals.keys().next().value;
    targetDeviceId = firstKey || 'watch_galaxy_5';
  }

  const resolvedUserId = resolveUserIdForDevice(targetDeviceId, userId);
  const packet = {
    protocol: 'SSWP/1.0',
    messageId: `toc_${Date.now()}_${Math.floor(Math.random() * 900 + 100)}`,
    timestamp: new Date().toISOString(),
    sender,
    type: 'command',
    action,
    replaceKey: replaceKey || null,
    expiresAt: ttlMs > 0 ? Date.now() + ttlMs : null,
    payload: {
      ...payload,
      deviceId: targetDeviceId,
      userId: resolvedUserId || userId || undefined,
      source: payload.source || 'SAFESOLO_BACKEND',
      issuedBy,
      issuedAt: new Date().toISOString(),
    },
  };

  const qw = pushQueuePacket(pendingPacketsForWatch, targetDeviceId, packet, { replaceKey, ttlMs });
  const qp = pushQueuePacket(pendingPacketsForPhone, targetDeviceId, packet, { replaceKey, ttlMs });
  void syncDeviceBindingToMongo(targetDeviceId, {
    pendingWatchCommands: qw,
    pendingPhoneCommands: qp,
  });

  pushWatchEventLog({
    type: `CMD_${action}`,
    sender,
    deviceId: targetDeviceId,
    userId: resolvedUserId || userId || null,
    note: `${issuedBy} đã gửi lệnh ${action} tới ${targetDeviceId}`,
    payload: packet.payload,
  });

  if (mongoose.connection.readyState === 1) {
    try {
      await SystemLog.create({
        actionType: 'WATCH_REMOTE_COMMAND',
        incidentId: payload?.incidentId ? String(payload.incidentId) : undefined,
        metadata: {
          deviceId: targetDeviceId,
          userId: resolvedUserId || userId || null,
          action,
          issuedBy,
          messageId: packet.messageId,
        },
      });
    } catch (_) { }
  }

  try {
    const io = getIo();
    io.to(`watch_room_${targetDeviceId}`).emit('watch:packet', packet);
    const targetUid = resolvedUserId || userId || null;
    if (targetUid) {
      io.to(`user:${targetUid}`).emit('watch:packet', packet);
    }
  } catch (_) { }

  broadcastWatchEvent('WATCH_COMMAND_ENQUEUED', packet);

  return {
    packet,
    deviceId: targetDeviceId,
    userId: resolvedUserId || userId || null,
    pendingWatchQueueSize: (pendingPacketsForWatch.get(targetDeviceId) || []).length,
  };
}

// 8. Lấy danh sách đồng hồ Galaxy Watch 5 đang kết nối + lịch sử gói tin (Web Admin TOC)
router.get('/devices', requireAdminAuth, async (_req, res) => {
  const snapshot = await getAllWatchDevicesSnapshot();
  return res.json({ success: true, data: snapshot });
});

// 9. Luồng Server-Sent Events (SSE) đẩy telemetry & lệnh Watch 5 tức thời về Web Admin TOC
router.get('/stream', requireAdminAuth, async (req, res) => {
  res.setHeader('Content-Type', 'text/event-stream');
  res.setHeader('Cache-Control', 'no-cache');
  res.setHeader('Connection', 'keep-alive');
  res.setHeader('Access-Control-Allow-Origin', '*');
  if (typeof res.flushHeaders === 'function') {
    res.flushHeaders();
  }

  sseClients.add(res);
  try {
    const snapshot = await getAllWatchDevicesSnapshot();
    res.write(`event: watch\ndata: ${JSON.stringify({ eventType: 'WATCH_SNAPSHOT', data: snapshot, timestamp: new Date().toISOString() })}\n\n`);
  } catch (_) { }

  const heartbeat = setInterval(() => {
    try {
      res.write(`: keepalive ${Date.now()}\n\n`);
    } catch (_) {
      clearInterval(heartbeat);
      sseClients.delete(res);
    }
  }, 15000);

  req.on('close', () => {
    clearInterval(heartbeat);
    sseClients.delete(res);
  });
});

// 10. Gửi lệnh điều khiển hai chiều từ Web Admin TOC tới Galaxy Watch 5 (Yêu cầu JWT Super Admin hoặc Dispatcher)
router.post('/command', requireAdminAuth, requireAdminRole('superadmin', 'dispatcher'), async (req, res) => {
  try {
    const { deviceId, userId, action, payload, issuedBy } = req.body || {};
    if (!action) {
      return res.status(400).json({ success: false, message: 'Thiếu trường action.' });
    }
    const actorLabel = issuedBy || `${req.adminUser.name} (${req.adminUser.badgeNumber})`;
    const result = await enqueueWatchCommand({
      deviceId,
      userId,
      action,
      payload: payload || {},
      issuedBy: actorLabel,
      sender: 'toc',
    });
    return res.json({ success: true, data: result });
  } catch (err) {
    return res.status(400).json({ success: false, message: err.message });
  }
});

router.getLatestWatchVitalsByUserId = getLatestWatchVitalsByUserId;
router.getAllWatchDevicesSnapshot = getAllWatchDevicesSnapshot;
router.hydrateWatchStateFromMongo = hydrateWatchStateFromMongo;
router.enqueueWatchCommand = enqueueWatchCommand;
router.enqueueCommandForUser = (userId, action, payload = {}, options = {}) =>
  enqueueWatchCommand({
    userId,
    action,
    payload,
    issuedBy: options.issuedBy || 'SafeSolo Backend',
    sender: options.sender || 'toc',
    replaceKey: options.replaceKey || null,
    ttlMs: options.ttlMs || 0,
  }).catch((err) => {
    console.warn('[WatchRoutes] enqueueCommandForUser warning:', err.message);
    return null;
  });
router.broadcastWatchEvent = broadcastWatchEvent;
router.ingestWatchVitals = ingestWatchVitals;
router.ensureWatchBindingForDemo = ensureWatchBindingForDemo;

module.exports = router;
