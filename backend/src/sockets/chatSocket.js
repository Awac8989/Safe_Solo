const crypto = require('crypto');
const jwt = require('jsonwebtoken');
const mongoose = require('mongoose');
const chatService = require('../services/chatService');
const User = require('../models/User');
const RescueIncident = require('../models/RescueIncident');
const WatchDeviceBinding = require('../models/WatchDeviceBinding');
const { resolveGuardiansForUser } = require('../services/guardianResolverService');
const { getJwtSecret, isDevHeaderAuthEnabled, isProductionEnv } = require('../config/securityEnv');
const { isValidApiKey } = require('../middleware/apiKeyAuth');

const VALID_ADMIN_SOCKET_ROLES = new Set(['superadmin', 'dispatcher', 'moderator', 'admin']);

function verifyWatchTokenHashSafe(rawToken, expectedHash) {
  if (!rawToken || !expectedHash) return false;
  const actualBuf = Buffer.from(crypto.createHash('sha256').update(String(rawToken)).digest('hex'), 'hex');
  const expectedBuf = Buffer.from(String(expectedHash), 'hex');
  if (actualBuf.length !== expectedBuf.length) return false;
  return crypto.timingSafeEqual(actualBuf, expectedBuf);
}

async function verifyUserTokenVersion(decoded) {
  if (!decoded?.id) return { ok: false };
  const dbReady = mongoose.connection.readyState === 1 || User.findById !== mongoose.Model.findById;
  if (!dbReady) {
    // Nhóm 62 (P1-A9): Fail-closed khi DB ngắt kết nối trong production
    return isProductionEnv() ? { ok: false, reason: 'DB_UNAVAILABLE' } : { ok: true };
  }
  const userDoc = await Promise.resolve(User.findById(decoded.id)).catch(() => null);
  if (!userDoc || userDoc.isActive === false) return { ok: false };
  const currentTv = Number(userDoc.tokenVersion || 0);
  const tokenTv = decoded.tv !== undefined && decoded.tv !== null ? Number(decoded.tv) : 0;
  if (tokenTv !== currentTv) return { ok: false };
  if (
    decoded.sid &&
    Array.isArray(userDoc.revokedSessionIds) &&
    userDoc.revokedSessionIds.includes(decoded.sid)
  ) {
    return { ok: false, reason: 'SESSION_REVOKED' };
  }
  return { ok: true, userDoc };
}

function initializeChatSocket(io) {
  // JWT / App-Key authentication middleware for sockets
  io.use(async (socket, next) => {
    try {
      const token =
        socket.handshake.auth?.token ||
        socket.handshake.auth?.adminToken ||
        socket.handshake.query?.token ||
        socket.handshake.query?.adminToken;
      const apiKey = socket.handshake.auth?.apiKey || socket.handshake.query?.apiKey;
      const authType = socket.handshake.auth?.type || socket.handshake.query?.type;

      // Kết nối chuyên biệt cho smartwatch đồng bộ qua SafeSolo Watch Protocol:
      // Nếu không có watchAuthToken hoặc User JWT hợp lệ -> chỉ cấp chế độ pairing-only (chỉ được gọi watch:request_code).
      if (authType === 'watch_sync') {
        socket.isWatchSync = true;
        socket.isWatchPairingOnly = true;

        const watchToken = String(
          socket.handshake.auth?.watchAuthToken ||
          socket.handshake.query?.watchAuthToken ||
          socket.handshake.headers?.['x-watch-token'] ||
          '',
        ).trim();
        const deviceId = String(
          socket.handshake.auth?.deviceId || socket.handshake.query?.deviceId || '',
        ).trim();

        if (token) {
          try {
            const decoded = jwt.verify(token, getJwtSecret());
            const tvCheck = await verifyUserTokenVersion(decoded);
            if (tvCheck.ok) {
              socket.userId = String(decoded.id);
              socket.userEmail = decoded.email || '';
              socket.authSessionId = decoded.sid || null;
              socket.isWatchPairingOnly = false;
              return next();
            }
          } catch (_) {}
        }

        if (watchToken && deviceId) {
          const { activePairedDevices } = require('./watchSocket');
          let paired = activePairedDevices.get(deviceId);
          let expectedHash = paired?.watchAuthTokenHash || null;
          if (!expectedHash && mongoose.connection.readyState === 1) {
            const doc = await WatchDeviceBinding.findOne({ deviceId }).lean().catch(() => null);
            expectedHash = doc?.watchAuthTokenHash || null;
            if (doc?.pairedUserId && !paired) {
              paired = { userId: String(doc.pairedUserId), watchAuthTokenHash: expectedHash };
            }
          }
          if (expectedHash && verifyWatchTokenHashSafe(watchToken, expectedHash)) {
            socket.deviceId = deviceId;
            socket.userId = paired?.userId ? String(paired.userId) : undefined;
            socket.isWatchPairingOnly = false;
          }
        }

        return next();
      }

      // Kênh WebRTC / Audio PTT hiện trường & Bác sĩ 115 TOC: bắt buộc JWT hợp lệ (production cấm apiKey trần)
      if (authType === 'webrtc_dispatch' || authType === 'webrtc_field') {
        if (token) {
          const decoded = jwt.verify(token, getJwtSecret());
          if (decoded.tokenType === 'admin_toc' && VALID_ADMIN_SOCKET_ROLES.has(decoded.role)) {
            socket.userId = String(decoded.id);
            socket.userEmail = decoded.email || '';
            socket.isAdminToc = true;
            socket.adminRole = decoded.role;
            socket.adminName = decoded.name || 'Điều phối viên TOC';
            socket.isWebRtcPeer = true;
            return next();
          }
          const tvCheck = await verifyUserTokenVersion(decoded);
          if (!tvCheck.ok) {
            return next(new Error('Invalid or revoked WebRTC token'));
          }
          socket.userId = String(decoded.id);
          socket.userEmail = decoded.email || '';
          socket.authSessionId = decoded.sid || null;
          socket.isWebRtcPeer = true;
          return next();
        }
        if (!isProductionEnv() && apiKey && isValidApiKey(apiKey)) {
          socket.isWebRtcPeer = true;
          return next();
        }
        return next(new Error('WebRTC authentication required'));
      }

      const fallbackUserId = String(
        socket.handshake.auth?.userId || socket.handshake.query?.userId || '',
      ).trim();

      if (!token) {
        if (
          fallbackUserId &&
          isDevHeaderAuthEnabled() &&
          (!apiKey || isValidApiKey(apiKey))
        ) {
          const userDoc = await Promise.resolve(User.findById(fallbackUserId)).catch(() => null);
          if (userDoc && userDoc.isActive !== false) {
            socket.userId = String(userDoc._id);
            socket.userEmail = userDoc.email || '';
            return next();
          }
        }
        return next(new Error('Authentication token required'));
      }

      // Verify JWT token (supports both User JWT and Admin TOC JWT)
      try {
        const decoded = jwt.verify(token, getJwtSecret());
        if (decoded.tokenType === 'admin_toc' && VALID_ADMIN_SOCKET_ROLES.has(decoded.role)) {
          socket.userId = String(decoded.id);
          socket.userEmail = decoded.email || '';
          socket.isAdminToc = true;
          socket.adminRole = decoded.role;
          socket.adminName = decoded.name || 'Điều phối viên TOC';
          return next();
        }
        const tvCheck = await verifyUserTokenVersion(decoded);
        if (!tvCheck.ok) {
          return next(new Error('Token revoked or inactive user'));
        }
        socket.userId = String(decoded.id);
        socket.userEmail = decoded.email || '';
        socket.authSessionId = decoded.sid || null;
        return next();
      } catch (jwtErr) {
        if (
          fallbackUserId &&
          isDevHeaderAuthEnabled() &&
          (!apiKey || isValidApiKey(apiKey))
        ) {
          const userDoc = await Promise.resolve(User.findById(fallbackUserId)).catch(() => null);
          if (userDoc && userDoc.isActive !== false) {
            socket.userId = String(userDoc._id);
            socket.userEmail = userDoc.email || '';
            return next();
          }
        }
        throw jwtErr;
      }
    } catch (error) {
      next(new Error('Invalid authentication token'));
    }
  });

  io.on('connection', (socket) => {
    console.log(`User ${socket.userId} connected with socket ${socket.id}`);
    if (socket.userId) {
      socket.join(socket.userId);
      socket.join(`user:${socket.userId}`);
    }

    // Join Admin TOC room (BẢO MẬT P0: Chỉ cho phép phiên Admin TOC đã xác thực JWT!)
    socket.on('join_admin_toc', async () => {
      if (socket.isWatchSync) {
        return socket.emit('error', { message: 'Watch socket cannot join Admin TOC' });
      }
      let allowed = Boolean(socket.isAdminToc);
      if (!allowed && socket.userId) {
        const userDoc = await User.findById(socket.userId).select('role isActive').lean().catch(() => null);
        allowed = Boolean(userDoc && userDoc.isActive !== false && userDoc.role === 'admin');
      }
      if (!allowed) {
        return socket.emit('error', { message: 'Unauthorized: Admin TOC privileges required' });
      }
      socket.isAdminToc = true;
      socket.join('admin_toc');
      socket.emit('admin_toc_joined', { ok: true, joinedAt: new Date().toISOString() });
    });

    // Join incident live room (BẢO MẬT P0: Chỉ Nạn nhân, Hiệp sĩ được phân công, Người thân liên kết hoặc Admin TOC!)
    socket.on('incident:join', async (incidentId) => {
      const cleanId = String(incidentId || '').trim();
      if (!cleanId || socket.isWatchSync) return;
      try {
        if (socket.isAdminToc) {
          socket.join(`incident:${cleanId}`);
          return;
        }
        if (!socket.userId) {
          return socket.emit('error', { message: 'Authentication required for incident room' });
        }
        const incident = await RescueIncident.findById(cleanId)
          .select('victimId assignedVolunteerId backupVolunteerIds status')
          .lean();
        if (!incident) {
          return socket.emit('error', { message: 'Incident not found' });
        }
        const isIncidentActive = RescueIncident.ACTIVE_STATUSES.includes(incident.status);
        const isVictim = incident.victimId === socket.userId;
        const isHero =
          isIncidentActive &&
          (incident.assignedVolunteerId === socket.userId ||
            (Array.isArray(incident.backupVolunteerIds) && incident.backupVolunteerIds.includes(socket.userId)));
        let isGuardian = false;
        if (!isVictim && !isHero) {
          const guardians = await resolveGuardiansForUser(incident.victimId).catch(() => []);
          isGuardian = guardians.some((g) => g.userId === socket.userId);
        }
        if (!isVictim && !isHero && !isGuardian) {
          return socket.emit('error', { message: 'Unauthorized to join incident room' });
        }
        socket.join(`incident:${cleanId}`);
      } catch (_err) {
        socket.emit('error', { message: 'Failed to join incident room' });
      }
    });

    socket.on('incident:leave', (incidentId) => {
      const cleanId = String(incidentId || '').trim();
      if (cleanId) {
        socket.leave(`incident:${cleanId}`);
      }
    });

    // Join live journey room (Safe Ride tracking)
    socket.on('journey:join', (shareToken) => {
      const cleanToken = String(shareToken || '').trim();
      if (cleanToken) {
        socket.join(`journey_${cleanToken}`);
      }
    });

    socket.on('journey:leave', (shareToken) => {
      const cleanToken = String(shareToken || '').trim();
      if (cleanToken) {
        socket.leave(`journey_${cleanToken}`);
      }
    });

    // Join rescue room
    socket.on('join_rescue_room', async (roomId) => {
      try {
        // Check user access to room (allow read-only view for unfriended history)
        await chatService.checkUserAccessToRoom(socket.userId, roomId, { allowReadOnly: true });

        // Join the room
        socket.join(roomId);
        console.log(`User ${socket.userId} joined room ${roomId}`);

        socket.emit('joined_room', { roomId, message: 'Successfully joined the chat room' });
      } catch (error) {
        socket.emit('error', {
          message: error.message,
          code: error.details?.code || null,
          details: error.details || null,
        });
      }
    });

    // Send message
    socket.on('send_message', async (data) => {
      try {
        const { roomId, messageType, content, metadata } = data;

        if (!roomId || !messageType) {
          return socket.emit('error', { message: 'Missing required fields: roomId, messageType' });
        }

        // Check user access to room (strictly enforces mutual friendship for DIRECT rooms)
        await chatService.checkUserAccessToRoom(socket.userId, roomId);

        // Create message
        const message = await chatService.createMessage(
          roomId,
          socket.userId,
          messageType,
          content || '',
          metadata || null,
        );

        // Extend Dead-Man countdown when sending safe check-in or family status pulse card over socket
        const cardType = String(metadata?.cardType || '').toUpperCase();
        if (
          messageType === 'SAFETY_CARD' &&
          ['SAFE_CHECKIN', 'FAMILY_STATUS_PULSE', 'MEDICATION_TAKEN'].includes(cardType)
        ) {
          await chatService._extendUserSafetyDeadline(socket.userId);
        }

        // Broadcast to room AND every participant's user:<id> room
        await chatService.broadcastMessage(io, roomId, message);

        // Also send back to sender for confirmation
        socket.emit('message_sent', message);

      } catch (error) {
        socket.emit('error', {
          message: error.message,
          code: error.details?.code || null,
          details: error.details || null,
        });
      }
    });

    // Leave room
    socket.on('leave_rescue_room', (roomId) => {
      socket.leave(roomId);
      console.log(`User ${socket.userId} left room ${roomId}`);
    });

    socket.on('disconnect', () => {
      console.log(`User ${socket.userId} disconnected`);
    });
  });
}

module.exports = { initializeChatSocket };