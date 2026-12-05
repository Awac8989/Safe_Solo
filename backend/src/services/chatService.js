const path = require('path');

const ChatRoom = require('../models/ChatRoom');
const Message = require('../models/Message');
const EmergencyLog = require('../models/EmergencyLog');
const RescueIncident = require('../models/RescueIncident');
const User = require('../models/User');
const { AppError } = require('../lib/errors');
const { sanitizeCrossPartyUser } = require('../lib/utils');
const { decryptMessagePayload, encryptMessagePayload } = require('../lib/sensitivePayloadCodec');
const { decryptUserSensitivePayload } = require('../lib/userSensitiveCodec');
const { resolveGuardiansForUser } = require('./guardianResolverService');
const fcmService = require('./fcmService');

function getUserLastReadAt(room, userId) {
  if (!room || !userId || !room.lastReadAtByUser) return null;
  const uid = String(userId);
  const raw =
    typeof room.lastReadAtByUser.get === 'function'
      ? room.lastReadAtByUser.get(uid)
      : room.lastReadAtByUser[uid];
  if (!raw) return null;
  const parsed = new Date(raw);
  return Number.isNaN(parsed.getTime()) ? null : parsed;
}

class ChatService {
  async getAccessibleIncidentUserIds(victimId) {
    const victim = await User.findById(victimId).lean();
    if (!victim) {
      throw new AppError('Victim not found', 404);
    }
    const guardians = await resolveGuardiansForUser(victimId);
    const guardianIds = guardians.map((g) => g.userId).filter(Boolean);

    return {
      victim,
      accessibleIds: [...new Set([String(victimId), ...guardianIds])],
    };
  }

  async ensureRoomAccess(userId, roomId, { allowReadOnly = false } = {}) {
    const room = await ChatRoom.findById(roomId);
    if (!room) {
      throw new AppError('Chat room not found', 404);
    }
    if (room.status === 'READ_ONLY' && !allowReadOnly) {
      throw new AppError('Chat room is closed', 403);
    }

    if (room.roomType === 'DIRECT' || room.roomType === 'GROUP') {
      if (!room.participantIds.includes(userId)) {
        throw new AppError('Unauthorized access to chat room', 403);
      }
      if (room.roomType === 'DIRECT' && !allowReadOnly) {
        const peerId = (room.participantIds || []).find((pid) => String(pid) !== String(userId));
        if (peerId) {
          const friendService = require('./friendService');
          await friendService.assertAcceptedFriends(userId, peerId, 'nhắn tin trực tiếp');
        }
      }
      return { room, incident: null };
    }

    if (!room.incidentId) {
      if (!room.participantIds.includes(userId)) {
        throw new AppError('Unauthorized access to chat room', 403);
      }
      return { room, incident: null };
    }

    const incident =
      (await RescueIncident.findById(room.incidentId)) ||
      (await EmergencyLog.findById(room.incidentId));
    if (!incident) {
      throw new AppError('Incident not found', 404);
    }

    const incidentUserId = incident.victimId || incident.userId;
    const { accessibleIds } = await this.getAccessibleIncidentUserIds(incidentUserId);
    const canAccess =
      accessibleIds.includes(userId) ||
      room.participantIds.includes(userId) ||
      room.responderIds.includes(userId);

    if (!canAccess) {
      throw new AppError('Unauthorized access to chat room', 403);
    }

    return { room, incident };
  }

  async checkUserAccessToRoom(userId, roomId, options = {}) {
    await this.ensureRoomAccess(userId, roomId, options);
    return true;
  }

  async createChatRoom(incidentId, options = {}) {
    let room = incidentId ? await ChatRoom.findOne({ incidentId }) : null;
    if (room) {
      return room;
    }

    const incident = incidentId
      ? (await RescueIncident.findById(incidentId).lean()) ||
        (await EmergencyLog.findById(incidentId).lean())
      : null;
    const participantIds = Array.isArray(options.participantIds) ? [...new Set(options.participantIds)] : [];
    const incidentUserId = incident?.victimId || incident?.userId;
    if (incidentUserId && !participantIds.includes(incidentUserId)) {
      participantIds.push(incidentUserId);
    }

    room = await ChatRoom.create({
      roomType: options.roomType || 'INCIDENT',
      title: options.title || '',
      incidentId: incidentId || null,
      participantIds,
      responderIds: Array.isArray(options.responderIds) ? [...new Set(options.responderIds)] : [],
      status: 'ACTIVE',
      metadata: options.metadata || null,
    });
    return room;
  }

  async getOrCreateDirectRoom(userIdA, userIdB, { systemSosBypass = false } = {}) {
    const cleanA = String(userIdA || '').trim();
    const cleanB = String(userIdB || '').trim();
    if (!cleanA || !cleanB) {
      throw new AppError('Both participants are required for a direct room', 400);
    }
    if (cleanA === cleanB) {
      return this.getOrCreateFamilyRoom(cleanA);
    }

    const users = await User.find({ _id: { $in: [cleanA, cleanB] } }).lean();
    const userMap = new Map(users.map((u) => [String(u._id), u]));
    // Nhóm 31 P0: Chặn tạo phòng DM nếu 1 trong 2 người đã chặn nhau (blockedHeroIds)
    const userABlocked = Array.isArray(userMap.get(cleanA)?.blockedHeroIds) && userMap.get(cleanA).blockedHeroIds.includes(cleanB);
    const userBBlocked = Array.isArray(userMap.get(cleanB)?.blockedHeroIds) && userMap.get(cleanB).blockedHeroIds.includes(cleanA);
    if (userABlocked || userBBlocked) {
      throw new AppError(
        'Không thể nhắn tin vì một trong hai người đã bật chế độ chặn an toàn.',
        403,
        { code: 'BLOCKED_BY_USER', targetUserId: cleanB },
      );
    }

    // Yêu cầu kết bạn 2 chiều (FriendConnection.status === 'ACCEPTED') trước khi nhắn tin trực tiếp
    if (!systemSosBypass) {
      const friendService = require('./friendService');
      await friendService.assertAcceptedFriends(cleanA, cleanB, 'nhắn tin trực tiếp');
    }

    let room = await ChatRoom.findOne({
      roomType: 'DIRECT',
      participantIds: { $all: [cleanA, cleanB], $size: 2 },
    });

    if (!room) {
      const nameA = userMap.get(cleanA)?.fullName || 'Người dùng';
      const nameB = userMap.get(cleanB)?.fullName || 'Người thân';
      room = await ChatRoom.create({
        roomType: 'DIRECT',
        title: `${nameA} & ${nameB}`,
        incidentId: null,
        participantIds: [cleanA, cleanB],
        responderIds: [],
        status: 'ACTIVE',
      });
    } else if (room.status === 'READ_ONLY' && !systemSosBypass) {
      // Re-friended pair -> reactivate existing direct room cleanly
      room.status = 'ACTIVE';
      room.closedAt = null;
      await room.save();
    }
    return room;
  }

  async getOrCreateFamilyRoom(userId) {
    const cleanId = String(userId || '').trim();
    let room = await ChatRoom.findOne({
      roomType: 'GROUP',
      participantIds: cleanId,
      title: 'Gia đình',
    });
    if (!room) {
      room = await ChatRoom.create({
        roomType: 'GROUP',
        title: 'Gia đình',
        incidentId: null,
        participantIds: [cleanId],
        responderIds: [],
        status: 'ACTIVE',
      });
    }
    return room;
  }

  async syncIncidentRoomParticipants(incidentId, participantIds = [], responderIds = []) {
    const room = await this.createChatRoom(incidentId, { participantIds, responderIds });
    const nextParticipants = [...new Set([...(room.participantIds || []), ...participantIds, ...responderIds])];
    const nextResponders = [...new Set([...(room.responderIds || []), ...responderIds])];
    room.participantIds = nextParticipants;
    room.responderIds = nextResponders;
    await room.save();
    return room;
  }

  async addResponderToIncidentRoom(incidentId, responderId) {
    return this.syncIncidentRoomParticipants(incidentId, [], [responderId]);
  }

  async getChatRoomByIncident(incidentId) {
    const room = await ChatRoom.findOne({ incidentId });
    if (!room) {
      throw new AppError('Chat room not found', 404);
    }

    return {
      ...(room.toObject ? room.toObject() : room),
      messages: await this.getMessagesByRoomId(room._id),
    };
  }

  formatPreviewText(message) {
    if (!message) return 'Bắt đầu cuộc trò chuyện an toàn';
    const type = String(message.messageType || 'TEXT').toUpperCase();
    const content = String(message.content || '').trim();
    const meta = message.metadata || {};
    switch (type) {
      case 'IMAGE':
        return meta.caption ? `📷 ${meta.caption}` : '📷 Đã gửi một ảnh';
      case 'AUDIO':
      case 'VOICE_NOTE':
        return '🎙️ Tin nhắn thoại';
      case 'MOMENT_REPLY':
        return content ? `📸 Trả lời Khoảnh khắc: ${content}` : '📸 Đã trả lời Khoảnh khắc';
      case 'SAFETY_CARD':
        if (meta.cardType === 'SAFE_CHECKIN') return '✅ Xác nhận Bình An';
        if (meta.cardType === 'SAFETY_TIMER') return '⏱️ Đã chia sẻ Hẹn giờ An toàn';
        return '📍 Đã chia sẻ vị trí & pin an toàn';
      case 'CALL_LOG': {
        const isVideo = String(meta.callType || '').toUpperCase() === 'VIDEO';
        const status = String(meta.status || 'COMPLETED').toUpperCase();
        const dur = Number(meta.durationSeconds || 0);
        const mm = String(Math.floor(dur / 60)).padStart(2, '0');
        const ss = String(dur % 60).padStart(2, '0');
        if (status === 'MISSED') return isVideo ? '📵 Cuộc gọi video nhỡ' : '📵 Cuộc gọi thoại nhỡ';
        if (status === 'REJECTED') return '📵 Cuộc gọi bị từ chối';
        return `${isVideo ? '📹 Cuộc gọi video' : '📞 Cuộc gọi thoại'} · ${mm}:${ss}`;
      }
      case 'LOCATION':
        return '📍 Đã chia sẻ vị trí';
      case 'SOCIAL_SHARE':
        return content ? `✨ Chia sẻ bài viết: ${content}` : '✨ Đã chia sẻ một bài viết';
      default:
        return content || 'Tin nhắn mới';
    }
  }

  async enrichMessage(message) {
    const sender = message.senderId ? await User.findById(message.senderId).lean() : null;
    const payload = message.toObject ? message.toObject() : message;
    const sensitive = decryptMessagePayload(payload);
    const sanitized = sender ? sanitizeCrossPartyUser(sender) : null;
    return {
      ...payload,
      id: payload._id,
      content: sensitive.content,
      metadata: sensitive.metadata,
      sender: sanitized,
      senderName: sanitized?.fullName || (payload.senderId ? 'Người thân' : 'Hệ thống'),
      senderPhone: '',
      senderAvatar: sanitized?.avatar || null,
    };
  }

  async createMessage(roomId, senderId, messageType, content, metadata = null) {
    if (senderId) {
      await this.ensureRoomAccess(senderId, roomId);
    }

    const now = new Date();
    const message = await Message.create({
      roomId,
      senderId: senderId || null,
      messageType,
      content: '',
      metadata: null,
      encryptedPayload: encryptMessagePayload({
        roomId,
        content: content || '',
        metadata: metadata || null,
      }),
      encryptionVersion: 1,
      createdAt: now,
    });

    const roomUpdate = { updatedAt: now };
    if (senderId) {
      roomUpdate[`lastReadAtByUser.${String(senderId)}`] = now;
    }
    await ChatRoom.updateOne({ _id: roomId }, { $set: roomUpdate }).catch(() => {});

    return this.enrichMessage(message);
  }

  async markRoomRead(userId, roomId) {
    const cleanUserId = String(userId || '').trim();
    await this.ensureRoomAccess(cleanUserId, roomId, { allowReadOnly: true });
    const now = new Date();
    await ChatRoom.updateOne(
      { _id: roomId },
      { $set: { [`lastReadAtByUser.${cleanUserId}`]: now } },
    );
    return {
      roomId: String(roomId),
      userId: cleanUserId,
      readAt: now.toISOString(),
      unreadCount: 0,
    };
  }

  async broadcastMessage(io, roomId, enrichedMessage) {
    if (!roomId || !enrichedMessage) return;
    try {
      const room = await ChatRoom.findById(roomId).lean();
      const senderIdStr = enrichedMessage.senderId ? String(enrichedMessage.senderId) : '';
      const allMembers = [...new Set([
        ...(room?.participantIds || []),
        ...(room?.responderIds || []),
      ].map((id) => String(id || '').trim()).filter(Boolean))];
      const nonSenderRecipients = allMembers.filter((pid) => pid !== senderIdStr);
      const preview = this.formatPreviewText(enrichedMessage);

      if (io) {
        // Chain .to() so Socket.IO automatically deduplicates sockets in both roomId and user:<pid>
        let target = io.to(String(roomId));
        for (const pid of allMembers) {
          target = target.to(`user:${pid}`);
        }
        target.emit('new_message', enrichedMessage);

        // Notify non-sender recipients' inbox listeners for instant unread badge & preview updates
        if (nonSenderRecipients.length > 0) {
          let inboxTarget = io.to(`user:${nonSenderRecipients[0]}`);
          for (let i = 1; i < nonSenderRecipients.length; i += 1) {
            inboxTarget = inboxTarget.to(`user:${nonSenderRecipients[i]}`);
          }
          inboxTarget.emit('inbox:updated', {
            roomId: String(roomId),
            messageId: String(enrichedMessage.id || enrichedMessage._id || ''),
            senderId: senderIdStr || null,
            senderName: enrichedMessage.senderName || 'Người thân',
            preview,
            messageType: enrichedMessage.messageType || 'TEXT',
            createdAt: enrichedMessage.createdAt || new Date().toISOString(),
          });
        }
      }

      // Trigger Tier 2 FCM Push (non-blocking) for non-sender recipients when configured
      if (nonSenderRecipients.length > 0 && enrichedMessage.messageType !== 'SYSTEM') {
        void fcmService.sendChatMessagePush({
          recipientIds: nonSenderRecipients,
          roomId: String(roomId),
          messageId: String(enrichedMessage.id || enrichedMessage._id || ''),
          senderId: senderIdStr,
          senderName: enrichedMessage.senderName || 'Người thân',
          preview,
          messageType: enrichedMessage.messageType || 'TEXT',
          roomType: room?.roomType || 'DIRECT',
          roomTitle: room?.title || '',
        }).catch(() => {});
      }
    } catch (err) {
      console.error('[chatService.broadcastMessage] Error:', err.message);
    }
  }

  async broadcastSystemMessage(roomId, text, metadata = null) {
    return this.createMessage(roomId, null, 'SYSTEM', text, metadata);
  }

  async getMessagesByRoomId(roomId) {
    const messages = await Message.find({ roomId }).sort({ createdAt: 1 }).lean();
    const senderIds = [...new Set(messages.map((item) => item.senderId).filter(Boolean))];
    const senders = senderIds.length
      ? await User.find({ _id: { $in: senderIds } }).lean()
      : [];
    const senderMap = new Map(senders.map((item) => [item._id, sanitizeCrossPartyUser(item)]));

    return messages.map((message) => {
      const sanitized = message.senderId ? senderMap.get(message.senderId) || null : null;
      return {
        ...message,
        id: message._id,
        ...decryptMessagePayload(message),
        sender: sanitized,
        senderName: sanitized?.fullName || (message.senderId ? 'Thành viên SafeSolo' : 'Hệ thống'),
        senderPhone: '',
        senderAvatar: sanitized?.avatar || null,
      };
    });
  }

  /**
   * Nhóm 31: Gỡ ngay Hiệp sĩ hủy ca / bị từ chối / timeout khỏi phòng chat sự cố.
   */
  async removeResponderFromIncidentRoom(incidentId, responderId) {
    if (!incidentId || !responderId) return null;
    const rid = String(responderId);
    const room = await ChatRoom.findOne({ incidentId });
    if (!room) return null;
    room.responderIds = (room.responderIds || []).filter((id) => String(id) !== rid);
    room.participantIds = (room.participantIds || []).filter((id) => String(id) !== rid);
    await room.save();
    return room;
  }

  async closeChatRoom(incidentId) {
    const room = await ChatRoom.findOne({ incidentId });
    if (!room) {
      throw new AppError('Chat room not found for this incident', 404);
    }
    // Nhóm 31 P0: Thu hồi quyền đọc phòng chat sự cố của toàn bộ Hiệp sĩ khi ca đã đóng!
    const formerResponders = new Set((room.responderIds || []).map((id) => String(id)));
    room.responderIds = [];
    room.participantIds = (room.participantIds || []).filter((id) => !formerResponders.has(String(id)));
    room.status = 'READ_ONLY';
    room.closedAt = new Date();
    await room.save();

    await this.createMessage(
      room._id,
      null,
      'SYSTEM',
      'Chat khan cap da duoc dong vi su co da ket thuc.',
      { incidentId },
    );

    return room;
  }

  getOnlineUserIdSet(io) {
    const online = new Set();
    if (!io?.sockets?.adapter?.rooms) return online;
    for (const [roomName, sockets] of io.sockets.adapter.rooms.entries()) {
      if (typeof roomName === 'string' && roomName.startsWith('user:') && sockets && sockets.size > 0) {
        online.add(roomName.slice(5));
      }
    }
    return online;
  }

  async getChatContacts(userId, io = null) {
    const FriendConnection = require('../models/FriendConnection');
    const cleanUserId = String(userId || '').trim();
    const currentUser = await User.findById(cleanUserId).lean().catch(() => null);
    const sensitive = currentUser ? decryptUserSensitivePayload(currentUser) : { emergencyContacts: [] };
    const emergencyPhones = new Set(
      (sensitive.emergencyContacts || [])
        .map((c) => String(c?.phone || '').replace(/\D/g, ''))
        .filter(Boolean),
    );
    const onlineSet = this.getOnlineUserIdSet(io);

    // Chỉ hiển thị danh sách BẠN BÈ ĐÃ KẾT BẠN 2 CHIỀU (ACCEPTED) — không trả về người lạ
    const acceptedConns = await FriendConnection.find({
      status: 'ACCEPTED',
      $or: [{ requesterId: cleanUserId }, { recipientId: cleanUserId }],
    }).lean();
    const friendMap = new Map();
    const friendIds = [];
    for (const c of acceptedConns) {
      const otherId = String(c.requesterId === cleanUserId ? c.recipientId : c.requesterId);
      if (otherId && otherId !== cleanUserId) {
        friendMap.set(otherId, c);
        friendIds.push(otherId);
      }
    }

    if (friendIds.length === 0) {
      return [];
    }

    const friendUsers = await User.find({ _id: { $in: friendIds } }).lean();
    const nowMs = Date.now();
    const contacts = friendUsers.map((u) => {
      const id = String(u._id);
      const phone = String(u.phoneNumber || '').trim();
      const digits = phone.replace(/\D/g, '');
      const friendConn = friendMap.get(id);
      const relType = friendConn?.relationshipType || 'CLOSE_FRIEND';
      const isFavorite = Boolean(
        friendConn && Array.isArray(friendConn.favoriteByUsers) && friendConn.favoriteByUsers.includes(cleanUserId),
      );
      const isEmergencyContact = (digits && emergencyPhones.has(digits)) || relType === 'GUARDIAN_SOS';
      const isSleeping = Boolean(u.sleepModeUntil && new Date(u.sleepModeUntil).getTime() > nowMs);
      return {
        id,
        connectionId: friendConn?._id ? String(friendConn._id) : '',
        safeId: u.safeId || '',
        fullName: u.fullName || u.email || phone || 'Bạn bè SafeSolo',
        phoneNumber: phone,
        avatar: u.avatar || null,
        role: u.role || 'USER',
        relationshipType: relType,
        roleLabel: relType === 'GUARDIAN_SOS'
          ? '🛡️ Bảo hộ SOS'
          : relType === 'NEIGHBOR'
            ? '🏘️ Hàng xóm'
            : '🤝 Bạn bè',
        isFriend: true,
        canMessage: true,
        canCall: true,
        isFavorite,
        isEmergencyContact: Boolean(isEmergencyContact),
        isOnline: onlineSet.has(id),
        isSleeping,
        sleepModeUntil: u.sleepModeUntil || null,
        currentStatus: u.currentStatus || 'SAFE',
      };
    });

    contacts.sort((a, b) => {
      if (a.isFavorite !== b.isFavorite) return a.isFavorite ? -1 : 1;
      if (a.isOnline !== b.isOnline) return a.isOnline ? -1 : 1;
      if (a.isEmergencyContact !== b.isEmergencyContact) return a.isEmergencyContact ? -1 : 1;
      return a.fullName.localeCompare(b.fullName, 'vi');
    });

    return contacts;
  }

  async getInbox(userId, io = null) {
    const FriendConnection = require('../models/FriendConnection');
    const cleanUserId = String(userId || '').trim();
    const onlineSet = this.getOnlineUserIdSet(io);

    const [directRooms, friendConns] = await Promise.all([
      ChatRoom.find({
        roomType: { $in: ['DIRECT', 'GROUP'] },
        participantIds: cleanUserId,
      }).sort({ updatedAt: -1 }).lean(),
      FriendConnection.find({
        $or: [{ requesterId: cleanUserId }, { recipientId: cleanUserId }],
      }).lean(),
    ]);

    const relationByPeer = new Map();
    for (const c of friendConns) {
      const otherId = String(c.requesterId === cleanUserId ? c.recipientId : c.requesterId);
      if (!otherId) continue;
      let status = c.status || 'NONE';
      if (status === 'PENDING') {
        status = c.requesterId === cleanUserId ? 'PENDING_OUTGOING' : 'PENDING_INCOMING';
      }
      relationByPeer.set(otherId, {
        status,
        connectionId: String(c._id),
        relationshipType: c.relationshipType || 'CLOSE_FRIEND',
      });
    }

    const incidentInfo = await this.getAccessibleIncidentUserIds(cleanUserId).catch(() => null);
    const incidentRooms = incidentInfo
      ? await ChatRoom.find({
          roomType: 'INCIDENT',
          participantIds: { $in: [cleanUserId] },
        }).sort({ updatedAt: -1 }).lean()
      : [];

    const allRooms = [...incidentRooms, ...directRooms];
    const peerIds = new Set();
    for (const r of allRooms) {
      for (const pid of r.participantIds || []) {
        if (pid && pid !== cleanUserId) peerIds.add(pid);
      }
    }

    const peerUsers = peerIds.size
      ? await User.find({ _id: { $in: [...peerIds] } }).lean()
      : [];
    const peerMap = new Map(peerUsers.map((u) => [String(u._id), u]));

    const enrichedRooms = await Promise.all(
      allRooms.map(async (room) => {
        const lastRaw = await Message.findOne({ roomId: room._id }).sort({ createdAt: -1 }).lean();
        const lastDecoded = lastRaw
          ? { ...lastRaw, ...decryptMessagePayload(lastRaw) }
          : null;

        const isIncident = room.roomType === 'INCIDENT';
        const isDirect = room.roomType === 'DIRECT';
        const otherId = (room.participantIds || []).find((pid) => pid && pid !== cleanUserId) || null;
        const peerDoc = otherId ? peerMap.get(String(otherId)) : null;
        const rel = otherId ? relationByPeer.get(String(otherId)) : null;
        const relationStatus = isDirect ? (rel?.status || 'NONE') : 'GROUP';
        const isFriend = isDirect ? relationStatus === 'ACCEPTED' : false;
        const isRoomActive = room.status !== 'READ_ONLY';

        // Không lộ SĐT thô trên phòng sự cố INCIDENT (bảo vệ quyền riêng tư nạn nhân/Hiệp sĩ)
        const peer = peerDoc
          ? {
              id: String(peerDoc._id),
              safeId: peerDoc.safeId || '',
              fullName: peerDoc.fullName || peerDoc.phoneNumber || 'Người thân',
              phoneNumber: isIncident ? '' : (isFriend ? (peerDoc.phoneNumber || '') : ''),
              avatar: peerDoc.avatar || null,
              role: peerDoc.role || 'USER',
              isOnline: onlineSet.has(String(peerDoc._id)),
            }
          : null;

        const displayTitle =
          isDirect && peer
            ? peer.fullName
            : room.title || (isIncident ? 'Phòng Cứu Hộ SOS' : 'Gia đình');

        const lastReadAt = getUserLastReadAt(room, cleanUserId);
        const unreadFilter = {
          roomId: room._id,
          senderId: { $ne: cleanUserId },
          messageType: { $ne: 'SYSTEM' },
        };
        if (lastReadAt) {
          unreadFilter.createdAt = { $gt: lastReadAt };
        }
        const unreadCount = await Message.countDocuments(unreadFilter);

        return {
          ...room,
          id: room._id,
          displayTitle,
          peer,
          isIncidentChannel: isIncident,
          isFriend,
          relationStatus,
          friendConnectionId: rel?.connectionId || null,
          canMessage: isDirect ? (isFriend && isRoomActive) : isRoomActive,
          canCall: isDirect ? (isFriend && isRoomActive) : false,
          unreadCount,
          lastReadAt: lastReadAt ? lastReadAt.toISOString() : null,
          lastMessagePreview: this.formatPreviewText(lastDecoded),
          lastMessageType: lastDecoded?.messageType || null,
          lastMessageAt: lastDecoded?.createdAt || room.updatedAt || room.createdAt,
        };
      }),
    );

    enrichedRooms.sort((a, b) => new Date(b.lastMessageAt || 0) - new Date(a.lastMessageAt || 0));
    return enrichedRooms;
  }

  buildVoiceUrl(filename) {
    return `/uploads/voices/${path.basename(filename)}`;
  }
}

module.exports = new ChatService();
