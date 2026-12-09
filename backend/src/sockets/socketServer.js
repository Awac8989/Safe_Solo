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

function attachRedisAdapterIfAvailable(io) {
  if (!io || process.env.NODE_ENV === 'test' || !process.env.REDIS_URL) {
    return false;
  }
  if (process.env.SOCKET_REDIS_ADAPTER === 'false') {
    return false;
  }
  try {
    // eslint-disable-next-line global-require, import/no-unresolved
    const { createAdapter } = require('@socket.io/redis-adapter');
    const redisClient = require('../config/redis');
    if (!redisClient || typeof redisClient.duplicate !== 'function') {
      return false;
    }
    const pubClient = redisClient.duplicate();
    const subClient = redisClient.duplicate();
    pubClient.on('error', () => {});
    subClient.on('error', () => {});
    io.adapter(createAdapter(pubClient, subClient));
    console.log('[SafeSolo] Socket.IO Redis adapter attached.');
    return true;
  } catch (_err) {
    // Optional horizontal scale adapter; fall back cleanly to single-node memory adapter
    return false;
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

    // 1. Walkie-Talkie Push-To-Talk (PTT) & WebRTC Room Audio (Server-side namespace prefix `ptt:`)
    socket.on('ptt:join_channel', async ({ channelId, roomId, userId, userName, role } = {}) => {
      const target = String(roomId || channelId || '').trim();
      if (!target) return;
      if (socket.isWatchSync || (!socket.userId && !socket.isAdminToc && !socket.isWebRtcPeer)) {
        socket.emit('ptt:error', { code: 'UNAUTHORIZED', message: 'Vui lòng đăng nhập để sử dụng Bộ đàm PTT.' });
        return;
      }
      if (roomId && socket.userId && !String(roomId).startsWith('incident_')) {
        try {
          await chatService.checkUserAccessToRoom(socket.userId, roomId);
        } catch (err) {
          socket.emit('ptt:error', {
            code: err.details?.code || 'FRIENDSHIP_REQUIRED',
            message: err.message || 'Bạn cần kết bạn trước khi dùng Bộ đàm trong phòng này.',
          });
          return;
        }
      }
      const pttRoom = `ptt:${target}`;
      socket.join(pttRoom);
      socket.to(pttRoom).emit('ptt:member_joined', {
        userId: socket.userId || userId,
        userName,
        role: role || 'member',
        socketId: socket.id,
      });
    });

    socket.on('ptt:talk_start', ({ channelId, roomId, userId, userName, role } = {}) => {
      const target = String(roomId || channelId || '').trim();
      const pttRoom = target ? `ptt:${target}` : '';
      if (!pttRoom || !socket.rooms.has(pttRoom)) return;
      socket.to(pttRoom).emit('ptt:talk_start', {
        userId: socket.userId || userId,
        userName,
        role: role || 'member',
        ts: Date.now(),
      });
    });

    socket.on('ptt:audio_chunk', ({ channelId, roomId, userId, userName, role, chunkBase64, mimeType } = {}) => {
      const target = String(roomId || channelId || '').trim();
      const pttRoom = target ? `ptt:${target}` : '';
      if (!pttRoom || !chunkBase64 || !socket.rooms.has(pttRoom)) return;
      socket.to(pttRoom).emit('ptt:audio_chunk', {
        userId: socket.userId || userId,
        userName,
        role: role || 'member',
        chunkBase64,
        mimeType: mimeType || 'audio/wav',
        ts: Date.now(),
      });
    });

    socket.on('ptt:talk_end', ({ channelId, roomId, userId, userName, role, durationSeconds } = {}) => {
      const target = String(roomId || channelId || '').trim();
      const pttRoom = target ? `ptt:${target}` : '';
      if (!pttRoom || !socket.rooms.has(pttRoom)) return;
      socket.to(pttRoom).emit('ptt:talk_end', {
        userId: socket.userId || userId,
        userName,
        role: role || 'member',
        durationSeconds: durationSeconds || 0,
        ts: Date.now(),
      });
    });

    // 2. WebRTC Signaling (Doctor 115 / Web Admin <-> Field Hero Camera & Audio; isolated under `webrtc:` prefix)
    socket.on('webrtc:join_room', ({ roomId, peerId, role, name } = {}) => {
      const cleanRoomId = String(roomId || '').trim();
      if (!cleanRoomId) return;
      if (socket.isWatchSync || (!socket.userId && !socket.isAdminToc && !socket.isWebRtcPeer)) {
        socket.emit('webrtc:error', { code: 'UNAUTHORIZED', message: 'Phiên chưa xác thực để tham gia phòng WebRTC.' });
        return;
      }
      const scopedRoom = `webrtc:${cleanRoomId}`;
      socket.join(scopedRoom);
      if (!activeWebRtcRooms.has(cleanRoomId)) {
        activeWebRtcRooms.set(cleanRoomId, new Map());
      }
      const peersMap = activeWebRtcRooms.get(cleanRoomId);
      const peerInfo = {
        socketId: socket.id,
        peerId: peerId || socket.id,
        role: role || 'hero',
        name: name || 'SafeSolo Peer',
        joinedAt: Date.now(),
      };
      peersMap.set(socket.id, peerInfo);

      socket.emit('webrtc:room_peers', {
        roomId: cleanRoomId,
        peers: [...peersMap.values()].filter((p) => p.socketId !== socket.id),
      });
      socket.to(scopedRoom).emit('webrtc:peer_joined', {
        roomId: cleanRoomId,
        ...peerInfo,
      });
    });

    socket.on('webrtc:leave_room', ({ roomId, peerId } = {}) => {
      const cleanRoomId = String(roomId || '').trim();
      if (!cleanRoomId) return;
      const scopedRoom = `webrtc:${cleanRoomId}`;
      socket.leave(scopedRoom);
      const peersMap = activeWebRtcRooms.get(cleanRoomId);
      if (peersMap) {
        peersMap.delete(socket.id);
        if (peersMap.size === 0) activeWebRtcRooms.delete(cleanRoomId);
      }
      socket.to(scopedRoom).emit('webrtc:peer_left', {
        roomId: cleanRoomId,
        socketId: socket.id,
        peerId: peerId || socket.id,
      });
    });

    socket.on('webrtc:offer', (payload = {}) => {
      const cleanRoomId = String(payload.roomId || '').trim();
      const scopedRoom = cleanRoomId ? `webrtc:${cleanRoomId}` : '';
      if (!scopedRoom || !socket.rooms.has(scopedRoom)) return;
      socket.to(scopedRoom).emit('webrtc:offer', {
        ...payload,
        fromSocketId: socket.id,
        ts: Date.now(),
      });
    });

    socket.on('webrtc:answer', (payload = {}) => {
      const cleanRoomId = String(payload.roomId || '').trim();
      const scopedRoom = cleanRoomId ? `webrtc:${cleanRoomId}` : '';
      if (!scopedRoom || !socket.rooms.has(scopedRoom)) return;
      socket.to(scopedRoom).emit('webrtc:answer', {
        ...payload,
        fromSocketId: socket.id,
        ts: Date.now(),
      });
    });

    socket.on('webrtc:ice-candidate', (payload = {}) => {
      const cleanRoomId = String(payload.roomId || '').trim();
      const scopedRoom = cleanRoomId ? `webrtc:${cleanRoomId}` : '';
      if (!scopedRoom || !socket.rooms.has(scopedRoom)) return;
      socket.to(scopedRoom).emit('webrtc:ice-candidate', {
        ...payload,
        fromSocketId: socket.id,
      });
    });

    // Live 1-way field video frame relay (Android Hero Camera2 -> Web Admin Doctor 115)
    socket.on('webrtc:video_frame', (payload = {}) => {
      const cleanRoomId = String(payload.roomId || '').trim();
      const scopedRoom = cleanRoomId ? `webrtc:${cleanRoomId}` : '';
      if (!scopedRoom || !payload.frameBase64 || !socket.rooms.has(scopedRoom)) return;
      socket.to(scopedRoom).emit('webrtc:video_frame', {
        ...payload,
        fromSocketId: socket.id,
        relayedAt: Date.now(),
      });
    });

    // Doctor 115 / TOC real-time CPR & Tourniquet directive -> Hero (BẮT BUỘC Admin TOC hoặc Bác sĩ/Y tá KYC)
    socket.on('webrtc:doctor_instruction', async (payload = {}) => {
      const cleanRoomId = String(payload.roomId || '').trim();
      if (!cleanRoomId) return;

      let allowed = Boolean(socket.isAdminToc);
      if (!allowed && socket.userId) {
        try {
          const User = require('../models/User');
          const actor = await Promise.resolve(User.findById(socket.userId)).catch(() => null);
          allowed = Boolean(
            actor &&
              (actor.role === 'admin' ||
                actor.role === 'doctor' ||
                (actor.isKycVerified &&
                  ['TIER_3_MEDIC', 'TIER_PARAMEDIC_MEDIC', 'TIER_2_PHTLS'].includes(actor.heroTier))),
          );
        } catch (_) {
          allowed = false;
        }
      }
      if (!allowed) {
        socket.emit('webrtc:error', {
          code: 'FORBIDDEN_DOCTOR_DIRECTIVE',
          message: 'Chỉ Bác sĩ 115, Điều phối viên TOC hoặc Hiệp sĩ y tế đã xác thực mới được phát chỉ đạo lâm sàng.',
        });
        return;
      }

      const scopedRoom = `webrtc:${cleanRoomId}`;
      ioInstance.to(scopedRoom).emit('webrtc:doctor_instruction', {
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
              incidentId: payload.incidentId || cleanRoomId,
              directive: payload.instruction || payload.message || 'Giữ nhịp ép tim 110 BPM, ấn sâu 5–6 cm!',
              targetBpm: Number(payload.targetBpm || 110),
            },
            { issuedBy: 'Bác sĩ 115 Tele-FirstAid', replaceKey: 'CPR_DIRECTIVE', ttlMs: 60000 },
          );
        } catch (_) {}
      }
    });

    function isCallParticipant(session) {
      if (!session) return false;
      const uid = String(socket.userId || '').trim();
      if (uid && (uid === session.callerId || uid === session.calleeId)) return true;
      return socket.id === session.callerSocketId || socket.id === session.calleeSocketId;
    }

    // 3. SafeCall 2-Way Voice & Video Calling (Bắt buộc kết bạn 2 chiều)
    socket.on('call:invite', async (payload = {}) => {
      const callerId = String(socket.userId || '').trim();
      const calleeId = String(payload.calleeId || '').trim();
      if (!callerId || !calleeId) {
        socket.emit('call:rejected', {
          callId: payload.callId || null,
          calleeId,
          reason: 'UNAUTHORIZED',
          message: 'Vui lòng đăng nhập hợp lệ trước khi gọi điện.',
        });
        return;
      }
      if (callerId === calleeId) {
        socket.emit('call:rejected', {
          callId: payload.callId || null,
          calleeId,
          reason: 'INVALID_TARGET',
          message: 'Không thể tự gọi cho chính mình.',
        });
        return;
      }

      // Nhóm 31 P0: Chặn gọi nếu một trong hai người đã chặn nhau trong blockedHeroIds
      try {
        const UserModel = require('../models/User');
        const [callerDoc, calleeDoc] = await Promise.all([
          UserModel.findById(callerId).select('blockedHeroIds').lean(),
          UserModel.findById(calleeId).select('blockedHeroIds').lean(),
        ]);
        const blocked =
          (Array.isArray(calleeDoc?.blockedHeroIds) && calleeDoc.blockedHeroIds.includes(callerId)) ||
          (Array.isArray(callerDoc?.blockedHeroIds) && callerDoc.blockedHeroIds.includes(calleeId));
        if (blocked) {
          socket.emit('call:rejected', {
            callId: payload.callId || null,
            calleeId,
            reason: 'BLOCKED_BY_USER',
            message: 'Không thể gọi điện vì một trong hai người đã bật chế độ chặn an toàn.',
          });
          return;
        }
      } catch (_e) {
        // continue to friendship check
      }

      // Bắt buộc kết bạn 2 chiều (FriendConnection.status === 'ACCEPTED') hoặc đặc quyền Admin trực tiếp
      try {
        const friendService = require('../services/friendService');
        const perm = await friendService.canDirectCommunicate(callerId, calleeId);
        if (!perm.allowed) {
          if (perm.status === 'BLOCKED') {
            socket.emit('call:rejected', {
              callId: payload.callId || null,
              calleeId,
              reason: 'BLOCKED_BY_USER',
              relationStatus: 'BLOCKED',
              message: 'Không thể gọi điện vì kết nối giữa hai người đang bị chặn.',
            });
            return;
          }
          const msg =
            perm.status === 'PENDING_OUTGOING'
              ? 'Lời mời kết bạn đang chờ chấp nhận. Hai bạn phải là bạn bè mới có thể nghe gọi.'
              : perm.status === 'PENDING_INCOMING'
                ? 'Người này đã gửi lời mời kết bạn cho bạn. Hãy chấp nhận kết bạn trước khi gọi điện.'
                : 'Bạn cần kết bạn với người này trước khi gọi thoại hoặc gọi video.';
          socket.emit('call:rejected', {
            callId: payload.callId || null,
            calleeId,
            reason: 'FRIENDSHIP_REQUIRED',
            relationStatus: perm.status,
            connectionId: perm.connection?._id ? String(perm.connection._id) : null,
            message: msg,
          });
          return;
        }
      } catch (_err) {
        socket.emit('call:rejected', {
          callId: payload.callId || null,
          calleeId,
          reason: 'FRIENDSHIP_REQUIRED',
          message: 'Không thể xác minh trạng thái bạn bè. Vui lòng kết bạn trước khi gọi điện.',
        });
        return;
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

      // Nhóm 58 P0-3: Đẩy FCM ưu tiên cao đánh thức máy người nhận khi app bị tắt nền
      try {
        const fcmService = require('../services/fcmService');
        fcmService
          .sendIncomingCallPush(calleeId, {
            callId,
            callerId,
            callerName: session.callerName,
            callType,
            roomId: session.roomId || '',
          })
          .catch(() => {});
      } catch (_fcmErr) {
        // optional push
      }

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
      if (!session || String(socket.userId || '') !== session.calleeId) return;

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
      // Nhóm 48: Chain .to().to() để chống gửi trùng call:accepted 2 lần tới người gọi
      ioInstance.to(`call:${callId}`).to(`user:${session.callerId}`).emit('call:accepted', acceptPayload);
    });

    socket.on('call:reject', async (payload = {}) => {
      const callId = String(payload.callId || '').trim();
      const session = activeSafeCalls.get(callId);
      if (!session || !isCallParticipant(session)) return;
      activeSafeCalls.delete(callId);

      const rejectPayload = {
        callId,
        reason: payload.reason || 'REJECTED',
      };
      ioInstance
        .to(`call:${callId}`)
        .to(`user:${session.callerId}`)
        .to(`user:${session.calleeId}`)
        .emit('call:rejected', rejectPayload);

      await persistCallLog(ioInstance, session, 'REJECTED', 0);
    });

    socket.on('call:end', async (payload = {}) => {
      const callId = String(payload.callId || '').trim();
      const session = activeSafeCalls.get(callId);
      if (!session || !isCallParticipant(session)) return;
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
      ioInstance
        .to(`call:${callId}`)
        .to(`user:${session.callerId}`)
        .to(`user:${session.calleeId}`)
        .emit('call:ended', endPayload);

      await persistCallLog(ioInstance, session, finalStatus, durationSeconds);
    });

    // Nhóm 48: WebRTC Hardware HD Signaling (SDP Offer / Answer / ICE Candidate / Quality Sync)
    socket.on('call:webrtc_offer', (payload = {}) => {
      const callId = String(payload.callId || '').trim();
      const session = activeSafeCalls.get(callId);
      if (!callId || !payload.sdp || !isCallParticipant(session)) return;
      socket.to(`call:${callId}`).emit('call:webrtc_offer', {
        callId,
        fromUserId: socket.userId || null,
        sdp: payload.sdp,
        type: payload.type || 'offer',
        quality: payload.quality || 'HD',
        ts: Date.now(),
      });
    });

    socket.on('call:webrtc_answer', (payload = {}) => {
      const callId = String(payload.callId || '').trim();
      const session = activeSafeCalls.get(callId);
      if (!callId || !payload.sdp || !isCallParticipant(session)) return;
      socket.to(`call:${callId}`).emit('call:webrtc_answer', {
        callId,
        fromUserId: socket.userId || null,
        sdp: payload.sdp,
        type: payload.type || 'answer',
        quality: payload.quality || 'HD',
        ts: Date.now(),
      });
    });

    socket.on('call:webrtc_ice', (payload = {}) => {
      const callId = String(payload.callId || '').trim();
      const session = activeSafeCalls.get(callId);
      if (!callId || !payload.candidate || !isCallParticipant(session)) return;
      socket.to(`call:${callId}`).emit('call:webrtc_ice', {
        callId,
        fromUserId: socket.userId || null,
        candidate: payload.candidate,
        sdpMid: payload.sdpMid || null,
        sdpMLineIndex: payload.sdpMLineIndex ?? 0,
        ts: Date.now(),
      });
    });

    socket.on('call:quality_mode', (payload = {}) => {
      const callId = String(payload.callId || '').trim();
      const session = activeSafeCalls.get(callId);
      if (!callId || !isCallParticipant(session)) return;
      const quality = ['SD', 'HD', 'ULTRA'].includes(String(payload.quality || '').toUpperCase())
        ? String(payload.quality).toUpperCase()
        : 'HD';
      socket.to(`call:${callId}`).emit('call:quality_mode', {
        callId,
        fromUserId: socket.userId || null,
        quality,
        ts: Date.now(),
      });
    });

    socket.on('call:audio_chunk', (payload = {}) => {
      const callId = String(payload.callId || '').trim();
      const session = activeSafeCalls.get(callId);
      if (!callId || !payload.pcmBase64 || !isCallParticipant(session)) return;
      socket.volatile.to(`call:${callId}`).emit('call:audio_chunk', {
        callId,
        fromUserId: socket.userId || null,
        pcmBase64: payload.pcmBase64,
        sampleRate: payload.sampleRate || 16000,
        ts: Date.now(),
      });
    });

    socket.on('call:video_frame', (payload = {}) => {
      const callId = String(payload.callId || '').trim();
      const session = activeSafeCalls.get(callId);
      if (!callId || (!payload.frameBytes && !payload.frameBase64) || !isCallParticipant(session)) return;
      // Nhóm 48: Dùng volatile + hỗ trợ binary frameBytes để tránh dồn khung hình gây lag/mờ
      socket.volatile.to(`call:${callId}`).emit('call:video_frame', {
        callId,
        fromUserId: socket.userId || null,
        ...(payload.frameBytes ? { frameBytes: payload.frameBytes } : {}),
        ...(payload.frameBase64 ? { frameBase64: payload.frameBase64 } : {}),
        facing: payload.facing || 'front',
        quality: payload.quality || 'HD',
        width: payload.width || null,
        height: payload.height || null,
        ts: Date.now(),
      });
    });

    socket.on('call:toggle_video', (payload = {}) => {
      const callId = String(payload.callId || '').trim();
      const session = activeSafeCalls.get(callId);
      if (!callId || !isCallParticipant(session)) return;
      socket.to(`call:${callId}`).emit('call:toggle_video', {
        callId,
        fromUserId: socket.userId || null,
        enabled: Boolean(payload.enabled),
      });
    });

    socket.on('call:sos_alert', (payload = {}) => {
      const callId = String(payload.callId || '').trim();
      const session = activeSafeCalls.get(callId);
      if (!callId || !isCallParticipant(session)) return;
      socket.to(`call:${callId}`).emit('call:sos_alert', {
        callId,
        fromUserId: socket.userId || null,
        fromName: payload.fromName || 'Người thân',
        lat: payload.lat || null,
        lng: payload.lng || null,
        ts: Date.now(),
      });
    });

    // Nhóm 50: Live typing indicator in chat rooms
    socket.on('chat:typing', ({ roomId, isTyping, fullName } = {}) => {
      if (!roomId || !socket.userId) return;
      socket.to(String(roomId)).emit('chat:typing', {
        roomId: String(roomId),
        userId: String(socket.userId),
        fullName: fullName || 'Người thân',
        isTyping: Boolean(isTyping),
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

  attachRedisAdapterIfAvailable(ioInstance);

  return ioInstance;
}

function getIo() {
  if (!ioInstance) {
    throw new Error('Socket.io has not been initialized yet');
  }
  return ioInstance;
}

module.exports = { initializeSocket, getIo, attachRedisAdapterIfAvailable };
