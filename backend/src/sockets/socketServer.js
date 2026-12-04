const crypto = require('crypto');
const { Server } = require('socket.io');
const { initializeChatSocket } = require('./chatSocket');
const { initializeWatchSocket } = require('./watchSocket');
const { initializeTocSocket } = require('./tocSocket');
const { resolveCorsOrigin } = require('../lib/corsConfig');
const chatService = require('../services/chatService');

let ioInstance;
// Active WebRTC rooms tracking: roomId -> Map<socketId, { peerId, role, name }>
const activeWebRtcRooms = new Map();
// Active 2-way SafeCall sessions: callId -> session
const activeSafeCalls = new Map();

async function persistCallLog(io, session, status, durationSeconds = 0) {
  if (!session) return null;
  try {
    let targetRoomId = session.roomId;
    if (!targetRoomId && session.callerId && session.calleeId) {
      const directRoom = await chatService.getOrCreateDirectRoom(
        session.callerId,
        session.calleeId,
      );
      targetRoomId = String(directRoom._id);
    }
    if (!targetRoomId) return null;

    const isVideo = String(session.callType || 'VOICE').toUpperCase() === 'VIDEO';
    const safeDuration = Math.max(0, Math.round(Number(durationSeconds || 0)));
    const mm = String(Math.floor(safeDuration / 60)).padStart(2, '0');
    const ss = String(safeDuration % 60).padStart(2, '0');
    const label =
      status === 'MISSED'
        ? isVideo
          ? 'Cuộc gọi video nhỡ'
          : 'Cuộc gọi thoại nhỡ'
        : status === 'REJECTED'
          ? 'Cuộc gọi bị từ chối'
          : `${isVideo ? 'Cuộc gọi video' : 'Cuộc gọi thoại'} · ${mm}:${ss}`;

    const message = await chatService.createMessage(
      targetRoomId,
      session.callerId || null,
      'CALL_LOG',
      label,
      {
        callId: session.callId,
        callType: isVideo ? 'VIDEO' : 'VOICE',
        status,
        durationSeconds: safeDuration,
        callerId: session.callerId,
        callerName: session.callerName,
        calleeId: session.calleeId,
        calleeName: session.calleeName,
      },
    );
    await chatService.broadcastMessage(io, targetRoomId, message);
    return message;
  } catch (err) {
    console.warn('[socketServer.persistCallLog] Failed:', err.message);
    return null;
  }
}

function initializeSocket(server) {
  ioInstance = new Server(server, {
    cors: {
      origin: resolveCorsOrigin(),
      methods: ['GET', 'POST', 'PATCH'],
    },
    maxHttpBufferSize: 5e6,
  });

  initializeChatSocket(ioInstance);
  initializeWatchSocket(ioInstance);
  initializeTocSocket(ioInstance);

  ioInstance.on('connection', (socket) => {
    console.log('Socket connected:', socket.id);

    // 1. Walkie-Talkie Push-To-Talk (PTT) & WebRTC Room Audio
    socket.on('ptt:join_channel', ({ channelId, roomId, userId, userName, role }) => {
      const target = roomId || channelId;
      if (!target) return;
      socket.join(target);
      socket.to(target).emit('ptt:member_joined', {
        userId,
        userName,
        role: role || 'member',
        socketId: socket.id,
      });
    });

    socket.on('ptt:talk_start', ({ channelId, roomId, userId, userName, role }) => {
      const target = roomId || channelId;
      if (!target) return;
      socket.to(target).emit('ptt:talk_start', {
        userId,
        userName,
        role: role || 'member',
        ts: Date.now(),
      });
    });

    socket.on('ptt:audio_chunk', ({ channelId, roomId, userId, userName, role, chunkBase64, mimeType }) => {
      const target = roomId || channelId;
      if (!target || !chunkBase64) return;
      socket.to(target).emit('ptt:audio_chunk', {
        userId,
        userName,
        role: role || 'member',
        chunkBase64,
        mimeType: mimeType || 'audio/wav',
        ts: Date.now(),
      });
    });

    socket.on('ptt:talk_end', ({ channelId, roomId, userId, userName, role, durationSeconds }) => {
      const target = roomId || channelId;
      if (!target) return;
      socket.to(target).emit('ptt:talk_end', {
        userId,
        userName,
        role: role || 'member',
        durationSeconds: durationSeconds || 0,
        ts: Date.now(),
      });
    });

    // 2. WebRTC Signaling (Doctor 115 / Web Admin <-> Field Hero Camera & Audio)
    socket.on('webrtc:join_room', ({ roomId, peerId, role, name }) => {
      if (!roomId) return;
      socket.join(roomId);
      if (!activeWebRtcRooms.has(roomId)) {
        activeWebRtcRooms.set(roomId, new Map());
      }
      const peersMap = activeWebRtcRooms.get(roomId);
      const peerInfo = {
        socketId: socket.id,
        peerId: peerId || socket.id,
        role: role || 'hero',
        name: name || 'SafeSolo Peer',
        joinedAt: Date.now(),
      };
      peersMap.set(socket.id, peerInfo);

      socket.emit('webrtc:room_peers', {
        roomId,
        peers: [...peersMap.values()].filter((p) => p.socketId !== socket.id),
      });
      socket.to(roomId).emit('webrtc:peer_joined', {
        roomId,
        ...peerInfo,
      });
    });

    socket.on('webrtc:leave_room', ({ roomId, peerId }) => {
      if (!roomId) return;
      socket.leave(roomId);
      const peersMap = activeWebRtcRooms.get(roomId);
      if (peersMap) {
        peersMap.delete(socket.id);
        if (peersMap.size === 0) activeWebRtcRooms.delete(roomId);
      }
      socket.to(roomId).emit('webrtc:peer_left', {
        roomId,
        socketId: socket.id,
        peerId: peerId || socket.id,
      });
    });

    socket.on('webrtc:offer', (payload = {}) => {
      const { roomId } = payload;
      if (!roomId) return;
      socket.to(roomId).emit('webrtc:offer', {
        ...payload,
        fromSocketId: socket.id,
        ts: Date.now(),
      });
    });

    socket.on('webrtc:answer', (payload = {}) => {
      const { roomId } = payload;
      if (!roomId) return;
      socket.to(roomId).emit('webrtc:answer', {
        ...payload,
        fromSocketId: socket.id,
        ts: Date.now(),
      });
    });

    socket.on('webrtc:ice-candidate', (payload = {}) => {
      const { roomId } = payload;
      if (!roomId) return;
      socket.to(roomId).emit('webrtc:ice-candidate', {
        ...payload,
        fromSocketId: socket.id,
      });
    });

    // Live 1-way field video frame relay (Android Hero Camera2 -> Web Admin Doctor 115)
    socket.on('webrtc:video_frame', (payload = {}) => {
      const { roomId } = payload;
      if (!roomId || !payload.frameBase64) return;
      socket.to(roomId).emit('webrtc:video_frame', {
        ...payload,
        fromSocketId: socket.id,
        relayedAt: Date.now(),
      });
    });

    // Doctor 115 / TOC real-time CPR & Tourniquet directive -> Hero A71
    socket.on('webrtc:doctor_instruction', (payload = {}) => {
      const { roomId } = payload;
      if (!roomId) return;
      ioInstance.to(roomId).emit('webrtc:doctor_instruction', {
        ...payload,
        fromSocketId: socket.id,
        ts: Date.now(),
      });
      // Nhóm 34: Chuyển tiếp chỉ đạo CPR từ Bác sĩ 115 trực tiếp xuống cổ tay Hiệp sĩ
      if (payload.heroUserId || payload.targetUserId) {
        try {
          const watchRoutes = require('../routes/watchRoutes');
          void watchRoutes.enqueueCommandForUser(
            String(payload.heroUserId || payload.targetUserId),
            'CPR_COACH_DIRECTIVE',
            {
              incidentId: payload.incidentId || roomId,
              directive: payload.instruction || payload.message || 'Giữ nhịp ép tim 110 BPM, ấn sâu 5–6 cm!',
              targetBpm: Number(payload.targetBpm || 110),
            },
            { issuedBy: 'Bác sĩ 115 Tele-FirstAid', replaceKey: 'CPR_DIRECTIVE', ttlMs: 60000 },
          );
        } catch (_) {}
      }
    });

    // 3. SafeCall 2-Way Voice & Video Calling (Galaxy A53 <-> Galaxy A71)
    socket.on('call:invite', async (payload = {}) => {
      const callerId = String(socket.userId || payload.callerId || '').trim();
      const calleeId = String(payload.calleeId || '').trim();
      if (!callerId || !calleeId) return;

      // Nhóm 31 P0: Chặn gọi nếu người nhận đã chặn người gọi trong blockedHeroIds
      try {
        const UserModel = require('../models/User');
        const calleeDoc = await UserModel.findById(calleeId).select('blockedHeroIds').lean();
        if (Array.isArray(calleeDoc?.blockedHeroIds) && calleeDoc.blockedHeroIds.includes(callerId)) {
          socket.emit('call:rejected', {
            callId: payload.callId || null,
            calleeId,
            reason: 'BLOCKED_BY_USER',
            message: 'Người nhận đã bật chế độ chặn an toàn.',
          });
          return;
        }
      } catch (_e) {
        // non-blocking
      }

      const callId = String(payload.callId || crypto.randomUUID());
      const callType = String(payload.callType || 'VOICE').toUpperCase() === 'VIDEO' ? 'VIDEO' : 'VOICE';

      // Check if callee is already busy in another active call
      for (const existing of activeSafeCalls.values()) {
        if (
          (existing.callerId === calleeId || existing.calleeId === calleeId) &&
          existing.callId !== callId
        ) {
          socket.emit('call:busy', {
            callId,
            calleeId,
            message: 'Người nhận đang trong một cuộc gọi khác',
          });
          return;
        }
      }

      const session = {
        callId,
        roomId: payload.roomId ? String(payload.roomId) : null,
        callerId,
        callerName: String(payload.callerName || 'Người thân SafeSolo'),
        callerPhone: String(payload.callerPhone || ''),
        callerSocketId: socket.id,
        calleeId,
        calleeName: String(payload.calleeName || 'Người thân SafeSolo'),
        calleePhone: String(payload.calleePhone || ''),
        calleeSocketId: null,
        callType,
        status: 'RINGING',
        startedAt: Date.now(),
        connectedAt: null,
      };
      activeSafeCalls.set(callId, session);
      socket.join(`call:${callId}`);

      const calleeRoom = ioInstance.sockets.adapter.rooms.get(`user:${calleeId}`);
      const calleeOnline = Boolean(calleeRoom && calleeRoom.size > 0);

      ioInstance.to(`user:${calleeId}`).emit('call:incoming', {
        callId,
        roomId: session.roomId,
        callerId,
        callerName: session.callerName,
        callerPhone: session.callerPhone,
        calleeId,
        calleeName: session.calleeName,
        callType,
        startedAt: session.startedAt,
      });

      socket.emit('call:ringing', {
        callId,
        roomId: session.roomId,
        calleeId,
        calleeName: session.calleeName,
        callType,
        calleeOnline,
      });
    });

    socket.on('call:accept', (payload = {}) => {
      const callId = String(payload.callId || '').trim();
      const session = activeSafeCalls.get(callId);
      if (!session) return;

      session.status = 'CONNECTED';
      session.connectedAt = Date.now();
      session.calleeSocketId = socket.id;
      socket.join(`call:${callId}`);

      const acceptPayload = {
        callId,
        roomId: session.roomId,
        callerId: session.callerId,
        calleeId: session.calleeId,
        callType: session.callType,
        connectedAt: session.connectedAt,
      };
      ioInstance.to(`call:${callId}`).emit('call:accepted', acceptPayload);
      ioInstance.to(`user:${session.callerId}`).emit('call:accepted', acceptPayload);
    });

    socket.on('call:reject', async (payload = {}) => {
      const callId = String(payload.callId || '').trim();
      const session = activeSafeCalls.get(callId);
      if (!session) return;
      activeSafeCalls.delete(callId);

      const rejectPayload = {
        callId,
        reason: payload.reason || 'REJECTED',
      };
      ioInstance.to(`call:${callId}`).emit('call:rejected', rejectPayload);
      ioInstance.to(`user:${session.callerId}`).emit('call:rejected', rejectPayload);
      ioInstance.to(`user:${session.calleeId}`).emit('call:rejected', rejectPayload);

      await persistCallLog(ioInstance, session, 'REJECTED', 0);
    });

    socket.on('call:end', async (payload = {}) => {
      const callId = String(payload.callId || '').trim();
      const session = activeSafeCalls.get(callId);
      if (!session) return;
      activeSafeCalls.delete(callId);

      const computedDuration = session.connectedAt
        ? Math.max(1, Math.round((Date.now() - session.connectedAt) / 1000))
        : 0;
      const durationSeconds = Number(payload.durationSeconds || computedDuration || 0);
      const finalStatus = session.connectedAt ? 'COMPLETED' : 'MISSED';

      const endPayload = {
        callId,
        status: finalStatus,
        durationSeconds,
        endedBy: socket.userId || null,
      };
      ioInstance.to(`call:${callId}`).emit('call:ended', endPayload);
      ioInstance.to(`user:${session.callerId}`).emit('call:ended', endPayload);
      ioInstance.to(`user:${session.calleeId}`).emit('call:ended', endPayload);

      await persistCallLog(ioInstance, session, finalStatus, durationSeconds);
    });

    socket.on('call:audio_chunk', (payload = {}) => {
      const callId = String(payload.callId || '').trim();
      if (!callId || !payload.pcmBase64) return;
      socket.to(`call:${callId}`).emit('call:audio_chunk', {
        callId,
        fromUserId: socket.userId || null,
        pcmBase64: payload.pcmBase64,
        sampleRate: payload.sampleRate || 16000,
        ts: Date.now(),
      });
    });

    socket.on('call:video_frame', (payload = {}) => {
      const callId = String(payload.callId || '').trim();
      if (!callId || !payload.frameBase64) return;
      socket.to(`call:${callId}`).emit('call:video_frame', {
        callId,
        fromUserId: socket.userId || null,
        frameBase64: payload.frameBase64,
        facing: payload.facing || 'front',
        ts: Date.now(),
      });
    });

    socket.on('call:toggle_video', (payload = {}) => {
      const callId = String(payload.callId || '').trim();
      if (!callId) return;
      socket.to(`call:${callId}`).emit('call:toggle_video', {
        callId,
        fromUserId: socket.userId || null,
        enabled: Boolean(payload.enabled),
      });
    });

    socket.on('call:sos_alert', (payload = {}) => {
      const callId = String(payload.callId || '').trim();
      if (!callId) return;
      socket.to(`call:${callId}`).emit('call:sos_alert', {
        callId,
        fromUserId: socket.userId || null,
        fromName: payload.fromName || 'Người thân',
        lat: payload.lat || null,
        lng: payload.lng || null,
        ts: Date.now(),
      });
    });

    socket.on('disconnect', async () => {
      for (const [roomId, peersMap] of activeWebRtcRooms.entries()) {
        if (peersMap.has(socket.id)) {
          const peer = peersMap.get(socket.id);
          peersMap.delete(socket.id);
          socket.to(roomId).emit('webrtc:peer_left', {
            roomId,
            socketId: socket.id,
            peerId: peer?.peerId || socket.id,
          });
          if (peersMap.size === 0) activeWebRtcRooms.delete(roomId);
        }
      }

      // Clean up any SafeCall that this socket was participating in
      for (const [callId, session] of activeSafeCalls.entries()) {
        if (session.callerSocketId === socket.id || session.calleeSocketId === socket.id) {
          activeSafeCalls.delete(callId);
          const duration = session.connectedAt
            ? Math.max(1, Math.round((Date.now() - session.connectedAt) / 1000))
            : 0;
          const finalStatus = session.connectedAt ? 'COMPLETED' : 'MISSED';
          const endPayload = {
            callId,
            status: finalStatus,
            durationSeconds: duration,
            endedBy: socket.userId || 'disconnect',
          };
          ioInstance.to(`call:${callId}`).emit('call:ended', endPayload);
          ioInstance.to(`user:${session.callerId}`).emit('call:ended', endPayload);
          ioInstance.to(`user:${session.calleeId}`).emit('call:ended', endPayload);
          await persistCallLog(ioInstance, session, finalStatus, duration);
        }
      }
      console.log('Socket disconnected:', socket.id);
    });
  });

  return ioInstance;
}

function getIo() {
  if (!ioInstance) {
    throw new Error('Socket.io has not been initialized yet');
  }
  return ioInstance;
}

module.exports = { initializeSocket, getIo };
