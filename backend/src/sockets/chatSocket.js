const jwt = require('jsonwebtoken');
const chatService = require('../services/chatService');
const User = require('../models/User');

const VALID_SOCKET_API_KEYS = new Set([
  process.env.PUBLIC_API_KEY || 'default-public-api-key-123',
  'android-app-key-abc',
  'ios-app-key-xyz',
]);
const SOCKET_JWT_SECRET = process.env.JWT_SECRET || 'safesolo-dev-secret';

function isDevSocketUserAuthEnabled() {
  return process.env.NODE_ENV !== 'production' || process.env.ALLOW_DEV_USER_HEADER === 'true';
}

function initializeChatSocket(io) {
  // JWT / App-Key authentication middleware for sockets
  io.use(async (socket, next) => {
    try {
      // Cho phép kết nối chuyên biệt cho smartwatch đồng bộ qua SafeSolo Watch Protocol
      const authType = socket.handshake.auth?.type || socket.handshake.query?.type;
      if (authType === 'watch_sync') {
        socket.isWatchSync = true;
        return next();
      }

      const token = socket.handshake.auth?.token || socket.handshake.query?.token;
      const apiKey = socket.handshake.auth?.apiKey || socket.handshake.query?.apiKey;

      // Cho phép kênh WebRTC / Audio PTT hiện trường & Bác sĩ 115 TOC qua JWT hoặc API Key hợp lệ
      if (authType === 'webrtc_dispatch' || authType === 'webrtc_field') {
        if (token) {
          const decoded = jwt.verify(token, SOCKET_JWT_SECRET);
          socket.userId = decoded.id;
          socket.userEmail = decoded.email;
          socket.isWebRtcPeer = true;
          return next();
        }
        if (apiKey && VALID_SOCKET_API_KEYS.has(apiKey)) {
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
          isDevSocketUserAuthEnabled() &&
          (!apiKey || VALID_SOCKET_API_KEYS.has(apiKey))
        ) {
          const userDoc = await User.findById(fallbackUserId).lean().catch(() => null);
          if (userDoc && userDoc.isActive !== false) {
            socket.userId = String(userDoc._id);
            socket.userEmail = userDoc.email || '';
            return next();
          }
        }
        return next(new Error('Authentication token required'));
      }

      // Verify JWT token
      try {
        const decoded = jwt.verify(token, SOCKET_JWT_SECRET);
        socket.userId = decoded.id;
        socket.userEmail = decoded.email;
        return next();
      } catch (jwtErr) {
        if (
          fallbackUserId &&
          isDevSocketUserAuthEnabled() &&
          (!apiKey || VALID_SOCKET_API_KEYS.has(apiKey))
        ) {
          const userDoc = await User.findById(fallbackUserId).lean().catch(() => null);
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

    // Join Admin TOC room (for Web Admin monitoring)
    socket.on('join_admin_toc', () => {
      socket.join('admin_toc');
    });

    // Join incident live room (receives HERO_ACCEPTED, HERO_LOCATION_UPDATE, HERO_ARRIVED, RADAR_INCIDENT_RESOLVED)
    socket.on('incident:join', (incidentId) => {
      const cleanId = String(incidentId || '').trim();
      if (cleanId) {
        socket.join(`incident:${cleanId}`);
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
        // Check user access to room
        await chatService.checkUserAccessToRoom(socket.userId, roomId);

        // Join the room
        socket.join(roomId);
        console.log(`User ${socket.userId} joined room ${roomId}`);

        socket.emit('joined_room', { roomId, message: 'Successfully joined the chat room' });
      } catch (error) {
        socket.emit('error', { message: error.message });
      }
    });

    // Send message
    socket.on('send_message', async (data) => {
      try {
        const { roomId, messageType, content, metadata } = data;

        if (!roomId || !messageType) {
          return socket.emit('error', { message: 'Missing required fields: roomId, messageType' });
        }

        // Check user access to room
        await chatService.checkUserAccessToRoom(socket.userId, roomId);

        // Create message
        const message = await chatService.createMessage(
          roomId,
          socket.userId,
          messageType,
          content || '',
          metadata || null,
        );

        // Broadcast to room AND every participant's user:<id> room
        await chatService.broadcastMessage(io, roomId, message);

        // Also send back to sender for confirmation
        socket.emit('message_sent', message);

      } catch (error) {
        socket.emit('error', { message: error.message });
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