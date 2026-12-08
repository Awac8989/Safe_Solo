const crypto = require('crypto');
const WatchDeviceBinding = require('../models/WatchDeviceBinding');
const mongoose = require('mongoose');

// In-memory store for 6-digit pairing codes
// code -> { deviceId, deviceModel, socketId, createdAt }
const pairingCodes = new Map();

// deviceId -> { userId, room, lastSeen, watchAuthTokenHash }
const activePairedDevices = new Map();

// Brute-force protection on watch:verify_code (5 tries / 15m per socket/user)
const verifyAttempts = new Map();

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

// Helper to clean up expired codes (10 mins TTL)
const cleanupTimer = setInterval(() => {
  const now = Date.now();
  for (const [code, info] of pairingCodes.entries()) {
    if (now - info.createdAt > 10 * 60 * 1000) {
      pairingCodes.delete(code);
    }
  }
  for (const [key, rec] of verifyAttempts.entries()) {
    if (now > rec.resetAt) verifyAttempts.delete(key);
  }
}, 60 * 1000);
if (typeof cleanupTimer.unref === 'function') cleanupTimer.unref();

function initializeWatchSocket(io) {
  io.on('connection', (socket) => {
    // 1. WATCH REQUESTS A PAIRING CODE (Shows on Watch Screen)
    socket.on('watch:request_code', (data) => {
      try {
        const deviceId = String(data?.deviceId || `watch_${socket.id.substring(0, 6)}`).trim();
        const deviceModel = String(data?.deviceModel || 'Samsung Galaxy Watch 5').trim();

        // Cryptographically secure 6-digit code
        const code = String(crypto.randomInt(100000, 1000000));
        const room = `watch_room_${deviceId}`;

        socket.deviceId = deviceId;
        socket.deviceRole = 'watch';
        socket.join(room);

        pairingCodes.set(code, {
          deviceId,
          deviceModel,
          socketId: socket.id,
          createdAt: Date.now(),
        });

        socket.emit('watch:code_created', {
          code,
          deviceId,
          deviceModel,
          expiresInSeconds: 600,
        });

        console.log(`[WatchSocket] Watch ${deviceId} generated pairing code`);
      } catch (err) {
        socket.emit('watch:error', { message: err.message });
      }
    });

    // 2. PHONE VERIFIES PAIRING CODE (BẮT BUỘC phiên đã xác thực socket.userId — cấm ghi đè từ payload client)
    socket.on('watch:verify_code', (data) => {
      try {
        if (!socket.userId || socket.isWatchPairingOnly) {
          return socket.emit('watch:pair_error', {
            code: 'AUTH_REQUIRED',
            message: 'Phiên điện thoại chưa xác thực JWT. Không thể xác minh mã ghép nối.',
          });
        }

        const attemptKey = String(socket.userId || socket.id);
        const now = Date.now();
        const rec = verifyAttempts.get(attemptKey);
        if (rec && rec.count >= 5 && now < rec.resetAt) {
          return socket.emit('watch:pair_error', {
            code: 'PAIR_RATE_LIMITED',
            message: 'Thử mã ghép nối sai quá 5 lần. Vui lòng thử lại sau 15 phút.',
          });
        }

        const { code } = data || {};
        if (!code) {
          return socket.emit('watch:pair_error', { message: 'Mã kết nối không được để trống' });
        }

        const cleanCode = String(code).trim();
        const info = pairingCodes.get(cleanCode);
        if (!info) {
          const nextCount = rec && now < rec.resetAt ? rec.count + 1 : 1;
          verifyAttempts.set(attemptKey, { count: nextCount, resetAt: now + 15 * 60 * 1000 });
          return socket.emit('watch:pair_error', { message: 'Mã kết nối không hợp lệ hoặc đã hết hạn.' });
        }

        verifyAttempts.delete(attemptKey);
        const authenticatedUserId = String(socket.userId);
        const room = `watch_room_${info.deviceId}`;
        socket.deviceId = info.deviceId;
        socket.deviceRole = 'phone';
        socket.join(room);

        const watchAuthToken = crypto.randomBytes(24).toString('hex');
        const watchAuthTokenHash = hashWatchToken(watchAuthToken);
        const pairedAt = new Date();
        activePairedDevices.set(info.deviceId, {
          userId: authenticatedUserId,
          deviceModel: info.deviceModel,
          pairedAt,
          lockMode: 'EXCLUSIVE_1_TO_1',
          watchAuthTokenHash,
        });

        if (mongoose.connection.readyState === 1) {
          WatchDeviceBinding.findOneAndUpdate(
            { deviceId: info.deviceId },
            {
              $set: {
                deviceModel: info.deviceModel,
                paired: true,
                pairedUserId: authenticatedUserId,
                pairedAt,
                lockMode: 'EXCLUSIVE_1_TO_1',
                watchAuthToken: null,
                watchAuthTokenHash,
              },
            },
            { upsert: true }
          ).catch(() => {});
        }

        // Notify both Watch and Phone in the room (one-time watchAuthToken delivery)
        io.to(room).emit('watch:pair_success', {
          paired: true,
          deviceId: info.deviceId,
          deviceModel: info.deviceModel,
          userId: authenticatedUserId,
          code: cleanCode,
          watchAuthToken,
        });

        pairingCodes.delete(cleanCode);
        console.log(`[WatchSocket] Phone paired successfully with Watch ${info.deviceId} for User ${authenticatedUserId}`);
      } catch (err) {
        socket.emit('watch:pair_error', { message: err.message });
      }
    });

    // 3. JOIN EXISTING PAIRED ROOM (Cấm ghi đè socket.userId; yêu cầu owner JWT, Admin TOC, hoặc X-Watch-Token khớp SHA-256)
    socket.on('watch:join_room', (data) => {
      const { deviceId, role, watchAuthToken } = data || {};
      const cleanDeviceId = String(deviceId || '').trim();
      if (!cleanDeviceId) return;

      const paired = activePairedDevices.get(cleanDeviceId);
      let authorized = false;

      if (socket.isAdminToc) {
        authorized = true;
      } else if (
        socket.userId &&
        !socket.isWatchPairingOnly &&
        (!paired || !paired.userId || String(paired.userId) === String(socket.userId))
      ) {
        authorized = true;
      } else if (
        watchAuthToken &&
        paired?.watchAuthTokenHash &&
        verifyWatchTokenHash(watchAuthToken, paired.watchAuthTokenHash)
      ) {
        authorized = true;
        socket.isWatchPairingOnly = false;
      }

      if (!authorized) {
        return socket.emit('watch:error', {
          code: 'WATCH_ROOM_UNAUTHORIZED',
          message: 'Không có quyền tham gia phòng đồng bộ đồng hồ này.',
        });
      }

      const room = `watch_room_${cleanDeviceId}`;
      socket.deviceId = cleanDeviceId;
      socket.deviceRole = role || 'unknown';
      socket.join(room);

      socket.emit('watch:room_joined', { room, deviceId: cleanDeviceId });
    });

    // 4. BI-DIRECTIONAL PACKET TRANSFER (SSWP Packets)
    socket.on('watch:packet', async (packet) => {
      try {
        if (!packet || !socket.deviceId || socket.isWatchPairingOnly) return;
        const room = `watch_room_${socket.deviceId}`;

        // Broadcast packet to peer in room
        socket.to(room).emit('watch:packet', packet);

        // If high-severity emergency packet, notify verified owner only
        const action = packet.action;
        if (
          action === 'FALL_DETECTED' ||
          action === 'HARDWARE_SOS' ||
          action === 'CRITICAL_SPO2'
        ) {
          const paired = activePairedDevices.get(socket.deviceId);
          const ownerUid = socket.userId || paired?.userId || null;
          const sigPayload = {
            userId: ownerUid || 'watch_standalone',
            userName: packet.sender === 'watch' ? 'Galaxy Watch 5 (WearOS)' : 'User Phone',
            signalType: action,
            payload: packet.payload || {},
            timestamp: new Date(),
          };
          if (ownerUid) {
            io.to(`user:${ownerUid}`).emit('DEVICE_SIGNAL_UPDATE', sigPayload);
          }
        }
      } catch (err) {
        console.error('[WatchSocket] Error processing watch packet:', err);
      }
    });

    // 5. PING - PONG FOR LATENCY MEASUREMENT
    socket.on('watch:ping', (data) => {
      socket.emit('watch:pong', {
        clientTimestamp: data?.timestamp || Date.now(),
        serverTimestamp: Date.now(),
      });
    });

    // 6. DISCONNECT
    socket.on('disconnect', () => {
      if (socket.deviceId) {
        const room = `watch_room_${socket.deviceId}`;
        socket.to(room).emit('watch:peer_status', {
          deviceId: socket.deviceId,
          role: socket.deviceRole,
          online: false,
        });
      }
    });
  });
}

module.exports = { initializeWatchSocket, pairingCodes, activePairedDevices };
