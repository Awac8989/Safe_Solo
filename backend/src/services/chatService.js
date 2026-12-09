const path = require('path');
const mongoose = require('mongoose');

const ChatRoom = require('../models/ChatRoom');
const Message = require('../models/Message');
const MessengerNote = require('../models/MessengerNote');
const EmergencyLog = require('../models/EmergencyLog');
const RescueIncident = require('../models/RescueIncident');
const User = require('../models/User');
const { AppError } = require('../lib/errors');
const { sanitizeCrossPartyUser } = require('../lib/utils');
const { decryptMessagePayload, encryptMessagePayload } = require('../lib/sensitivePayloadCodec');
const { decryptUserSensitivePayload } = require('../lib/userSensitiveCodec');
const { resolveGuardiansForUser } = require('./guardianResolverService');
const fcmService = require('./fcmService');
const chatStreakService = require('./chatStreakService');

const ALLOWED_REACTION_EMOJIS = new Set(['❤️', '😂', '😮', '😢', '🙏', '🔥', '👍']);
const ALLOWED_CHAT_THEMES = new Set([
  'safesolo_emerald',
  'warm_sunset',
  'starry_night',
  'pine_forest',
  'family_hearth',
]);
const MAX_PINNED_MESSAGES = 5;
const EDIT_WINDOW_MS = 15 * 60 * 1000;

function normalizeVietnameseSearch(str) {
  return String(str || '')
    .toLowerCase()
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/đ/g, 'd')
    .trim();
}

function getAllRoomReadReceipts(room) {
  const out = {};
  if (!room || !room.lastReadAtByUser) return out;
  if (typeof room.lastReadAtByUser.forEach === 'function') {
    room.lastReadAtByUser.forEach((val, key) => {
      const d = new Date(val);
      if (!Number.isNaN(d.getTime())) out[String(key)] = d.toISOString();
    });
  } else if (typeof room.lastReadAtByUser === 'object') {
    for (const [key, val] of Object.entries(room.lastReadAtByUser)) {
      const d = new Date(val);
      if (!Number.isNaN(d.getTime())) out[String(key)] = d.toISOString();
    }
  }
  return out;
}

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

  async _resolveFamilyMemberIds(userId) {
    const cleanId = String(userId || '').trim();
    const memberIds = new Set(cleanId ? [cleanId] : []);
    if (!cleanId) return [];

    const FriendConnection = require('../models/FriendConnection');
    const GuardianRelationship = require('../models/GuardianRelationship');

    const [friendConns, guardianRels, resolvedGuardians] = await Promise.all([
      FriendConnection.find({
        status: { $in: ['ACCEPTED', 'BLOCKED'] },
        $or: [{ requesterId: cleanId }, { recipientId: cleanId }],
      })
        .lean()
        .catch(() => []),
      GuardianRelationship.find({
        status: { $in: ['ACTIVE', 'ACCEPTED', 'VERIFIED'] },
        $or: [{ requesterId: cleanId }, { guardianId: cleanId }],
      })
        .lean()
        .catch(() => []),
      resolveGuardiansForUser(cleanId).catch(() => []),
    ]);

    const blockedIds = new Set();
    for (const conn of friendConns || []) {
      const status = String(conn?.status || '').toUpperCase();
      const reqId = conn?.requesterId ? String(conn.requesterId) : '';
      const recId = conn?.recipientId ? String(conn.recipientId) : '';
      const peerId = reqId === cleanId ? recId : reqId;
      if (!peerId || peerId === cleanId) continue;
      if (status === 'BLOCKED') {
        blockedIds.add(peerId);
      } else if (
        status === 'ACCEPTED' &&
        String(conn?.relationshipType || '').toUpperCase() === 'GUARDIAN_SOS'
      ) {
        memberIds.add(peerId);
      }
    }
    for (const rel of guardianRels || []) {
      const status = String(rel?.status || '').toUpperCase();
      if (status && !['ACTIVE', 'ACCEPTED', 'VERIFIED'].includes(status)) continue;
      if (rel.requesterId) memberIds.add(String(rel.requesterId));
      if (rel.guardianId) memberIds.add(String(rel.guardianId));
    }
    for (const g of resolvedGuardians || []) {
      const uid = g?.userId ? String(g.userId).trim() : '';
      if (!uid || uid === cleanId) continue;
      const sources = Array.isArray(g.sources)
        ? g.sources.map((s) => String(s || '').toUpperCase())
        : (g.source ? [String(g.source).toUpperCase()] : []);
      const isTrustedFriendOrRel =
        sources.includes('FRIEND_GUARDIAN_SOS') ||
        sources.includes('GUARDIAN_RELATIONSHIP');
      const isVerifiedEmergency =
        sources.includes('EMERGENCY_CONTACT') &&
        String(g.verificationStatus || '').toUpperCase() === 'VERIFIED';
      if (isTrustedFriendOrRel || isVerifiedEmergency) {
        memberIds.add(uid);
      }
    }
    for (const bid of blockedIds) {
      if (bid !== cleanId) memberIds.delete(bid);
    }

    return [...memberIds];
  }

  async _extendUserSafetyDeadline(userId, { confirmedBy = null, skipIfSos = false } = {}) {
    const cleanId = String(userId || '').trim();
    if (!cleanId) return false;
    const user = await Promise.resolve(User.findById(cleanId)).catch(() => null);
    if (!user) return false;
    const wasSos = user.currentStatus === 'SOS';
    const wasEscalated = user.checkinStage === 'ESCALATED_SOS';
    if (wasSos && skipIfSos) {
      return false;
    }
    const now = new Date();
    const { applyActiveProofToUserDoc } = require('./checkinPolicyService');
    applyActiveProofToUserDoc(user, now, confirmedBy);
    if (wasSos) {
      user.currentStatus = 'SOS';
    }
    if (wasEscalated) {
      user.checkinStage = 'ESCALATED_SOS';
    }
    if (typeof user.save === 'function') {
      await user.save().catch(() => {});
    }
    return true;
  }

  async syncFamilyRoomParticipants(userId, io = null, { removedUserId = null } = {}) {
    const cleanId = String(userId || '').trim();
    if (!cleanId) {
      throw new AppError('User ID is required for family room', 400);
    }

    const familyMemberIds = await this._resolveFamilyMemberIds(cleanId);
    // Nhóm 58 P1-5: Định danh phòng Gia đình chuẩn theo metadata.ownerId để tránh trộn nhầm 2 hộ gia đình dùng chung 1 người thân
    const existingRooms = await ChatRoom.find({
      roomType: 'GROUP',
      status: 'ACTIVE',
      participantIds: { $in: [cleanId] },
      $or: [
        { 'metadata.isFamilyCircle': true },
        { title: 'Gia đình' },
        { title: 'Gia đình SafeSolo' },
      ],
    }).sort({ updatedAt: -1 });

    // Chỉ chấp nhận phòng mà cleanId là thành viên VÀ ownerId thuộc chính gia đình cleanId (hoặc phòng legacy chưa gán ownerId),
    // tránh trộn nhầm 2 hộ gia đình không trực tiếp là GUARDIAN_SOS của nhau dù có chung 1 người thân
    const eligibleRooms = (existingRooms || []).filter(
      (r) =>
        !r.metadata?.ownerId ||
        String(r.metadata.ownerId) === cleanId ||
        familyMemberIds.includes(String(r.metadata.ownerId)),
    );

    let room = null;
    if (eligibleRooms.length > 0) {
      eligibleRooms.sort((a, b) => {
        const aOwned = String(a.metadata?.ownerId || '') === cleanId ? 1 : 0;
        const bOwned = String(b.metadata?.ownerId || '') === cleanId ? 1 : 0;
        if (bOwned !== aOwned) return bOwned - aOwned;
        const aFlag = a.metadata?.isFamilyCircle ? 1 : 0;
        const bFlag = b.metadata?.isFamilyCircle ? 1 : 0;
        const aCount = (a.participantIds || []).length;
        const bCount = (b.participantIds || []).length;
        if (bCount !== aCount) return bCount - aCount;
        if (bFlag !== aFlag) return bFlag - aFlag;
        return new Date(b.updatedAt || 0) - new Date(a.updatedAt || 0);
      });
      room = eligibleRooms[0];
    }

    if (!room) {
      room = await ChatRoom.create({
        roomType: 'GROUP',
        title: 'Gia đình SafeSolo',
        incidentId: null,
        participantIds: familyMemberIds,
        responderIds: [],
        status: 'ACTIVE',
        metadata: {
          isFamilyCircle: true,
          ownerId: cleanId,
          syncedAt: new Date().toISOString(),
        },
      });
    } else {
      const prevSet = new Set((room.participantIds || []).map((id) => String(id)));
      const merged = new Set([...prevSet, ...familyMemberIds]);
      if (removedUserId && String(removedUserId) !== cleanId) {
        const remId = String(removedUserId);
        // Remove only if removedUserId is not in resolved family members anymore
        if (!familyMemberIds.includes(remId)) {
          merged.delete(remId);
        }
      }

      const nextParticipants = [...merged];
      const changed =
        nextParticipants.length !== prevSet.size ||
        nextParticipants.some((pid) => !prevSet.has(pid)) ||
        !room.metadata?.isFamilyCircle ||
        !room.metadata?.ownerId;

      room.participantIds = nextParticipants;
      if (!room.title || room.title === 'Gia đình') {
        room.title = 'Gia đình SafeSolo';
      }
      room.metadata = {
        ...(room.metadata && typeof room.metadata === 'object' ? room.metadata : {}),
        isFamilyCircle: true,
        ownerId: room.metadata?.ownerId || cleanId,
        syncedAt: new Date().toISOString(),
      };
      if (typeof room.markModified === 'function') {
        room.markModified('metadata');
      }
      if (changed) {
        await room.save();
        if (io && nextParticipants.length > 0) {
          let target = io.to(`user:${nextParticipants[0]}`);
          for (let i = 1; i < nextParticipants.length; i += 1) {
            target = target.to(`user:${nextParticipants[i]}`);
          }
          target.emit('inbox:updated', {
            roomId: String(room._id),
            event: 'family_room_synced',
            memberCount: nextParticipants.length,
            updatedAt: new Date().toISOString(),
          });
        }
      }

      // Close legacy empty 1-person duplicate family stub rooms so inbox stays clean
      for (const dup of existingRooms.slice(1)) {
        if (String(dup._id) === String(room._id)) continue;
        if ((dup.participantIds || []).length <= 1) {
          const msgCount = await Message.countDocuments({ roomId: dup._id }).catch(() => 1);
          if (msgCount === 0) {
            await ChatRoom.deleteOne({ _id: dup._id }).catch(() => {});
          }
        }
      }
    }

    return room;
  }

  async getOrCreateFamilyRoom(userId, io = null) {
    return this.syncFamilyRoomParticipants(userId, io);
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
    if (message.isDeleted) {
      return 'Tin nhắn đã được thu hồi';
    }
    const type = String(message.messageType || 'TEXT').toUpperCase();
    const content = String(message.content || '').trim();
    const meta = message.metadata || {};
    switch (type) {
      case 'IMAGE':
        return meta.caption ? `📷 ${meta.caption}` : '📷 Đã gửi một ảnh';
      case 'VIDEO':
        return meta.caption ? `🎬 ${meta.caption}` : '🎬 Đã gửi một video';
      case 'EXTERNAL_VIDEO': {
        const site = String(meta.siteName || meta.platform || 'Video').trim();
        const title = String(meta.title || '').trim();
        return title ? `🎬 ${site}: ${title}` : `🎬 Chia sẻ video ${site}`;
      }
      case 'AUDIO':
      case 'VOICE_NOTE':
        return '🎙️ Tin nhắn thoại';
      case 'MOMENT_REPLY':
        return content ? `📸 Trả lời Khoảnh khắc: ${content}` : '📸 Đã trả lời Khoảnh khắc';
      case 'SAFETY_CARD': {
        const cardType = String(meta.cardType || '').toUpperCase();
        if (cardType === 'SAFE_CHECKIN') return '✅ Xác nhận Bình An';
        if (cardType === 'SAFETY_TIMER') return '⏱️ Đã chia sẻ Hẹn giờ An toàn';
        if (cardType === 'FAMILY_ROLLCALL') return '👋 Đã mở Điểm danh Gia đình';
        if (cardType === 'CARE_PING') {
          return content ? `💌 Hỏi thăm: ${content}` : '💌 Đã gửi lời hỏi thăm người thân';
        }
        if (cardType === 'MEDICATION_REMINDER') {
          return meta.medicationName
            ? `💊 Nhắc uống thuốc: ${meta.medicationName}`
            : '💊 Nhắc lịch uống thuốc';
        }
        if (cardType === 'MEDICATION_TAKEN') {
          return meta.medicationName
            ? `✅ Đã uống thuốc: ${meta.medicationName}`
            : '✅ Đã uống thuốc đúng giờ';
        }
        if (cardType === 'FAMILY_STATUS_PULSE') {
          return content ? `💚 ${content}` : '💚 Cập nhật trạng thái bình an';
        }
        if (cardType === 'WELFARE_CHECK') {
          return '💛 Yêu cầu hỏi thăm quá hạn check-in';
        }
        if (cardType === 'SOS_EMERGENCY_CARD') {
          return '🚨 KHẨN CẤP SOS — Cần hỗ trợ ngay!';
        }
        return '📍 Đã chia sẻ vị trí & pin an toàn';
      }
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
    const sensitive = payload.isDeleted
      ? { content: 'Tin nhắn đã được thu hồi', metadata: null }
      : decryptMessagePayload(payload);
    const sanitized = sender ? sanitizeCrossPartyUser(sender) : null;
    const reactions = Array.isArray(payload.reactions)
      ? payload.reactions.map((r) => ({
          emoji: r.emoji,
          userId: String(r.userId || ''),
          createdAt: r.createdAt || null,
        }))
      : [];
    return {
      ...payload,
      id: payload._id,
      content: sensitive.content,
      metadata: sensitive.metadata,
      replyToMessageId: payload.replyToMessageId || null,
      reactions,
      isPinned: Boolean(payload.isPinned),
      pinnedAt: payload.pinnedAt || null,
      pinnedBy: payload.pinnedBy || null,
      editedAt: payload.editedAt || null,
      isDeleted: Boolean(payload.isDeleted),
      deletedAt: payload.deletedAt || null,
      sender: sanitized,
      senderName: sanitized?.fullName || (payload.senderId ? 'Người thân' : 'Hệ thống'),
      senderPhone: '',
      senderAvatar: sanitized?.avatar || null,
    };
  }

  async createMessage(roomId, senderId, messageType, content, metadata = null, options = {}) {
    let roomDoc = null;
    if (senderId) {
      const access = await this.ensureRoomAccess(senderId, roomId);
      roomDoc = access?.room || null;
    }

    const now = new Date();
    const nextMeta = metadata && typeof metadata === 'object' ? { ...metadata } : null;
    let resolvedReplyId = options?.replyToMessageId
      ? String(options.replyToMessageId).trim()
      : (nextMeta?.replyToMessageId ? String(nextMeta.replyToMessageId).trim() : null);

    // Embed compact replySnapshot inside encryptedPayload.metadata if replying to a message in this room
    if (resolvedReplyId) {
      try {
        const orig = await Message.findOne({ _id: resolvedReplyId, roomId }).lean();
        if (orig) {
          const origDec = orig.isDeleted
            ? { content: 'Tin nhắn đã được thu hồi', metadata: null }
            : decryptMessagePayload(orig);
          const origSender = orig.senderId
            ? await User.findById(orig.senderId).lean().catch(() => null)
            : null;
          const replySnapshot = {
            id: String(orig._id),
            senderId: orig.senderId ? String(orig.senderId) : null,
            senderName: origSender?.fullName || (orig.senderId ? 'Người thân' : 'Hệ thống'),
            messageType: orig.messageType || 'TEXT',
            preview: this.formatPreviewText({ ...orig, ...origDec }).slice(0, 120),
          };
          if (nextMeta) {
            nextMeta.replySnapshot = replySnapshot;
          } else {
            metadata = { replySnapshot };
          }
        } else {
          resolvedReplyId = null;
        }
      } catch (_) {
        // Non-blocking fallback when mocked in unit tests
      }
    }

    const effectiveMeta = nextMeta || metadata || null;
    const message = await Message.create({
      roomId,
      senderId: senderId || null,
      messageType,
      content: '',
      metadata: null,
      replyToMessageId: resolvedReplyId || null,
      encryptedPayload: encryptMessagePayload({
        roomId,
        content: content || '',
        metadata: effectiveMeta,
      }),
      encryptionVersion: 1,
      createdAt: now,
    });

    const roomUpdate = { updatedAt: now };
    if (senderId) {
      roomUpdate[`lastReadAtByUser.${String(senderId)}`] = now;
    }

    // Nhóm 50: Update Chat Streak (UTC+7) automatically on real user messages
    let streakEvent = null;
    if (senderId && messageType !== 'SYSTEM') {
      try {
        const targetRoom = roomDoc || (await ChatRoom.findById(roomId).lean().catch(() => null));
        if (targetRoom && (targetRoom.roomType === 'DIRECT' || targetRoom.roomType === 'GROUP')) {
          const res = chatStreakService.recordMessageActivity(targetRoom, senderId, now);
          roomUpdate.streak = res.nextStreakObj;
          if (res.completedTodayNow || res.milestoneUnlocked > 0) {
            streakEvent = {
              roomId: String(roomId),
              streak: chatStreakService.computeStreakSnapshot(
                { ...targetRoom, streak: res.nextStreakObj },
                senderId,
                now,
              ),
              completedTodayNow: res.completedTodayNow,
              milestoneUnlocked: res.milestoneUnlocked,
            };
          }
        }
      } catch (_) {
        // Keep chat sending resilient even if room streak metadata is mocked/unavailable
      }
    }

    await ChatRoom.updateOne({ _id: roomId }, { $set: roomUpdate }).catch(() => {});

    const enriched = await this.enrichMessage(message);
    if (streakEvent) {
      enriched._streakEvent = streakEvent;
    }
    return enriched;
  }

  async markRoomRead(userId, roomId, io = null) {
    const cleanUserId = String(userId || '').trim();
    const { room } = await this.ensureRoomAccess(cleanUserId, roomId, { allowReadOnly: true });
    const now = new Date();
    await ChatRoom.updateOne(
      { _id: roomId },
      { $set: { [`lastReadAtByUser.${cleanUserId}`]: now } },
    );
    const payload = {
      roomId: String(roomId),
      userId: cleanUserId,
      readAt: now.toISOString(),
      unreadCount: 0,
    };
    if (io && room) {
      const allMembers = [...new Set([
        ...(room.participantIds || []),
        ...(room.responderIds || []),
      ].map((id) => String(id || '').trim()).filter(Boolean))];
      let target = io.to(String(roomId));
      for (const pid of allMembers) {
        if (pid !== cleanUserId) target = target.to(`user:${pid}`);
      }
      target.emit('chat:read_receipt', payload);
    }
    return payload;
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
        const streakEvent = enrichedMessage._streakEvent || null;
        if (streakEvent) {
          delete enrichedMessage._streakEvent;
        }
        target.emit('new_message', enrichedMessage);

        if (streakEvent) {
          target.emit('chat:streak_updated', streakEvent);
          if (streakEvent.milestoneUnlocked > 0) {
            const milestone = streakEvent.milestoneUnlocked;
            const meta = chatStreakService.getMilestoneMeta(milestone);
            const sysMsg = await this.createMessage(
              roomId,
              null,
              'SYSTEM',
              `${meta.tierIcon} Chúc mừng chuỗi ${milestone} ngày trò chuyện cùng nhau (${meta.milestoneLabel})!`,
              { systemEvent: 'STREAK_MILESTONE', milestone },
            ).catch(() => null);
            if (sysMsg) {
              target.emit('new_message', sysMsg);
            }
          }
        }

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
      const sensitive = message.isDeleted
        ? { content: 'Tin nhắn đã được thu hồi', metadata: null }
        : decryptMessagePayload(message);
      return {
        ...message,
        id: message._id,
        ...sensitive,
        replyToMessageId: message.replyToMessageId || null,
        reactions: Array.isArray(message.reactions) ? message.reactions : [],
        isPinned: Boolean(message.isPinned),
        pinnedAt: message.pinnedAt || null,
        pinnedBy: message.pinnedBy || null,
        editedAt: message.editedAt || null,
        isDeleted: Boolean(message.isDeleted),
        deletedAt: message.deletedAt || null,
        sender: sanitized,
        senderName: sanitized?.fullName || (message.senderId ? 'Thành viên SafeSolo' : 'Hệ thống'),
        senderPhone: '',
        senderAvatar: sanitized?.avatar || null,
      };
    });
  }

  async _enrichMessageBatch(messages) {
    if (!Array.isArray(messages) || messages.length === 0) return [];
    const senderIds = [...new Set(messages.map((item) => item.senderId).filter(Boolean))];
    const senders = senderIds.length
      ? await User.find({ _id: { $in: senderIds } }).lean()
      : [];
    const senderMap = new Map(senders.map((item) => [String(item._id), sanitizeCrossPartyUser(item)]));

    return messages.map((message) => {
      const sanitized = message.senderId ? senderMap.get(String(message.senderId)) || null : null;
      const sensitive = message.isDeleted
        ? { content: 'Tin nhắn đã được thu hồi', metadata: null }
        : decryptMessagePayload(message);
      return {
        ...message,
        id: message._id,
        ...sensitive,
        replyToMessageId: message.replyToMessageId || null,
        reactions: Array.isArray(message.reactions) ? message.reactions : [],
        isPinned: Boolean(message.isPinned),
        pinnedAt: message.pinnedAt || null,
        pinnedBy: message.pinnedBy || null,
        editedAt: message.editedAt || null,
        isDeleted: Boolean(message.isDeleted),
        deletedAt: message.deletedAt || null,
        sender: sanitized,
        senderName: sanitized?.fullName || (message.senderId ? 'Thành viên SafeSolo' : 'Hệ thống'),
        senderPhone: '',
        senderAvatar: sanitized?.avatar || null,
      };
    });
  }

  async getMessagesPaginated(userId, roomId, { before = null, limit = 50, aroundMessageId = null } = {}) {
    const { room } = await this.ensureRoomAccess(userId, roomId, { allowReadOnly: true });
    const safeLimit = Math.min(100, Math.max(10, Number(limit) || 50));
    const totalCount = await Message.countDocuments({ roomId });

    let rawMessages = [];
    let hasMore = false;

    if (aroundMessageId) {
      const anchor = await Message.findOne({ _id: aroundMessageId, roomId }).lean();
      if (anchor) {
        const half = Math.max(10, Math.floor(safeLimit / 2));
        const [older, newer] = await Promise.all([
          Message.find({ roomId, createdAt: { $lte: anchor.createdAt } })
            .sort({ createdAt: -1 })
            .limit(half + 1)
            .lean(),
          Message.find({ roomId, createdAt: { $gt: anchor.createdAt } })
            .sort({ createdAt: 1 })
            .limit(half)
            .lean(),
        ]);
        hasMore = older.length > half;
        const olderTrimmed = older.slice(0, half).reverse();
        rawMessages = [...olderTrimmed, ...newer];
      }
    }

    if (rawMessages.length === 0) {
      const filter = { roomId };
      if (before) {
        const parsedBefore = new Date(before);
        if (!Number.isNaN(parsedBefore.getTime())) {
          filter.createdAt = { $lt: parsedBefore };
        }
      }
      const fetched = await Message.find(filter)
        .sort({ createdAt: -1 })
        .limit(safeLimit + 1)
        .lean();
      hasMore = fetched.length > safeLimit;
      rawMessages = fetched.slice(0, safeLimit).reverse();
    }

    const pinnedRaw = Array.isArray(room?.pinnedMessageIds) && room.pinnedMessageIds.length > 0
      ? await Message.find({ _id: { $in: room.pinnedMessageIds }, roomId, isDeleted: { $ne: true } })
          .sort({ pinnedAt: -1, createdAt: -1 })
          .lean()
      : [];

    const [messages, pinnedMessages] = await Promise.all([
      this._enrichMessageBatch(rawMessages),
      this._enrichMessageBatch(pinnedRaw),
    ]);

    const nextBefore = messages.length > 0 && hasMore
      ? new Date(messages[0].createdAt).toISOString()
      : null;

    return {
      messages,
      hasMore,
      nextBefore,
      totalCount,
      pinnedMessages,
      themeId: room?.themeId || 'safesolo_emerald',
      streak: chatStreakService.computeStreakSnapshot(room, userId),
      readReceipts: getAllRoomReadReceipts(room),
    };
  }

  async getRoomHistorySummary(userId, roomId) {
    const { room } = await this.ensureRoomAccess(userId, roomId, { allowReadOnly: true });
    const allMsgs = await Message.find({ roomId, isDeleted: { $ne: true } })
      .sort({ createdAt: 1 })
      .lean();

    const dayMap = new Map();
    let mediaCount = 0;
    let videoCount = 0;
    let linkCount = 0;

    for (const m of allMsgs) {
      const dayKey = chatStreakService.getVietnamDayKey(m.createdAt || new Date());
      if (!dayMap.has(dayKey)) {
        dayMap.set(dayKey, {
          date: dayKey,
          count: 0,
          firstMessageId: String(m._id),
          lastMessageAt: m.createdAt,
        });
      }
      const entry = dayMap.get(dayKey);
      entry.count += 1;
      entry.lastMessageAt = m.createdAt;

      const t = String(m.messageType || '').toUpperCase();
      if (t === 'IMAGE') mediaCount += 1;
      if (t === 'VIDEO' || t === 'EXTERNAL_VIDEO') {
        videoCount += 1;
        mediaCount += 1;
      }
      if (t === 'EXTERNAL_VIDEO' || t === 'SOCIAL_SHARE') {
        linkCount += 1;
      } else if (t === 'TEXT') {
        const dec = decryptMessagePayload(m);
        if (/https?:\/\/\S+/i.test(String(dec.content || ''))) {
          linkCount += 1;
        }
      }
    }

    const timelineDays = [...dayMap.values()].sort((a, b) => b.date.localeCompare(a.date));
    const pinnedRaw = Array.isArray(room?.pinnedMessageIds) && room.pinnedMessageIds.length > 0
      ? await Message.find({ _id: { $in: room.pinnedMessageIds }, roomId, isDeleted: { $ne: true } })
          .sort({ pinnedAt: -1 })
          .lean()
      : [];
    const pinnedMessages = await this._enrichMessageBatch(pinnedRaw);

    return {
      roomId: String(roomId),
      firstMessageAt: allMsgs.length > 0 ? allMsgs[0].createdAt : room.createdAt,
      totalMessages: allMsgs.length,
      mediaCount,
      videoCount,
      linkCount,
      timelineDays,
      pinnedMessages,
      themeId: room?.themeId || 'safesolo_emerald',
      streak: chatStreakService.computeStreakSnapshot(room, userId),
    };
  }

  async getRoomMediaVault(userId, roomId, tab = 'MEDIA') {
    await this.ensureRoomAccess(userId, roomId, { allowReadOnly: true });
    const normalizedTab = String(tab || 'MEDIA').trim().toUpperCase();
    const baseFilter = { roomId, isDeleted: { $ne: true } };

    if (normalizedTab === 'MEDIA') {
      baseFilter.messageType = { $in: ['IMAGE', 'VIDEO'] };
    } else if (normalizedTab === 'VIDEO') {
      baseFilter.messageType = { $in: ['VIDEO', 'EXTERNAL_VIDEO'] };
    } else if (normalizedTab === 'FAMILY') {
      baseFilter.messageType = { $in: ['SAFETY_CARD', 'MOMENT_REPLY'] };
    } else if (normalizedTab === 'LINK') {
      baseFilter.messageType = { $in: ['EXTERNAL_VIDEO', 'SOCIAL_SHARE', 'TEXT'] };
    }

    const rows = await Message.find(baseFilter).sort({ createdAt: -1 }).limit(200).lean();
    let enriched = await this._enrichMessageBatch(rows);

    if (normalizedTab === 'LINK') {
      enriched = enriched.filter((m) => {
        const t = String(m.messageType || '').toUpperCase();
        if (t === 'EXTERNAL_VIDEO' || t === 'SOCIAL_SHARE') return true;
        return /https?:\/\/\S+/i.test(String(m.content || ''));
      });
    }

    return {
      roomId: String(roomId),
      tab: normalizedTab,
      items: enriched.slice(0, 120),
    };
  }

  async searchRoomMessages(userId, roomId, { q = '', date = '' } = {}) {
    await this.ensureRoomAccess(userId, roomId, { allowReadOnly: true });
    const cleanQ = normalizeVietnameseSearch(q);
    const cleanDate = String(date || '').trim();
    if (!cleanQ && !cleanDate) {
      return { roomId: String(roomId), results: [] };
    }

    const allRows = await Message.find({
      roomId,
      isDeleted: { $ne: true },
      messageType: { $ne: 'SYSTEM' },
    })
      .sort({ createdAt: -1 })
      .limit(500)
      .lean();

    const enriched = await this._enrichMessageBatch(allRows);
    const matched = enriched.filter((m) => {
      if (cleanDate) {
        const mDay = chatStreakService.getVietnamDayKey(m.createdAt || new Date());
        if (mDay !== cleanDate) return false;
      }
      if (cleanQ) {
        const haystack = normalizeVietnameseSearch(
          `${m.content || ''} ${m.metadata?.caption || ''} ${m.metadata?.title || ''} ${m.metadata?.siteName || ''} ${m.senderName || ''}`,
        );
        if (!haystack.includes(cleanQ)) return false;
      }
      return true;
    });

    return {
      roomId: String(roomId),
      query: q,
      date: cleanDate || null,
      results: matched.slice(0, 50),
    };
  }

  _emitToRoomAndMembers(io, room, eventName, payload) {
    if (!io || !room) return;
    const allMembers = [...new Set([
      ...(room.participantIds || []),
      ...(room.responderIds || []),
    ].map((id) => String(id || '').trim()).filter(Boolean))];
    let target = io.to(String(room._id));
    for (const pid of allMembers) {
      target = target.to(`user:${pid}`);
    }
    target.emit(eventName, payload);
  }

  async toggleMessageReaction(userId, roomId, messageId, emoji, io = null) {
    const cleanUserId = String(userId || '').trim();
    const cleanEmoji = String(emoji || '').trim();
    if (!ALLOWED_REACTION_EMOJIS.has(cleanEmoji)) {
      throw new AppError('Biểu cảm không được hỗ trợ.', 400);
    }
    const { room } = await this.ensureRoomAccess(cleanUserId, roomId);
    const message = await Message.findOne({ _id: messageId, roomId });
    if (!message || message.isDeleted) {
      throw new AppError('Không tìm thấy tin nhắn.', 404);
    }

    const existing = Array.isArray(message.reactions) ? [...message.reactions] : [];
    const idx = existing.findIndex(
      (r) => String(r.userId) === cleanUserId && String(r.emoji) === cleanEmoji,
    );
    let action = 'ADDED';
    if (idx >= 0) {
      existing.splice(idx, 1);
      action = 'REMOVED';
    } else {
      existing.push({ emoji: cleanEmoji, userId: cleanUserId, createdAt: new Date() });
    }
    message.reactions = existing;
    await message.save();

    const enriched = await this.enrichMessage(message);
    this._emitToRoomAndMembers(io, room, 'chat:message_updated', {
      roomId: String(roomId),
      messageId: String(messageId),
      message: enriched,
      updateType: 'REACTION',
    });
    return { message: enriched, action };
  }

  async togglePinMessage(userId, roomId, messageId, io = null) {
    const cleanUserId = String(userId || '').trim();
    const { room } = await this.ensureRoomAccess(cleanUserId, roomId);
    const message = await Message.findOne({ _id: messageId, roomId });
    if (!message || message.isDeleted) {
      throw new AppError('Không tìm thấy tin nhắn để ghim.', 404);
    }

    const currentPinnedIds = Array.isArray(room.pinnedMessageIds)
      ? room.pinnedMessageIds.map(String)
      : [];
    const alreadyPinned = Boolean(message.isPinned) || currentPinnedIds.includes(String(messageId));
    let nextPinnedIds;

    if (alreadyPinned) {
      message.isPinned = false;
      message.pinnedAt = null;
      message.pinnedBy = null;
      nextPinnedIds = currentPinnedIds.filter((id) => id !== String(messageId));
    } else {
      message.isPinned = true;
      message.pinnedAt = new Date();
      message.pinnedBy = cleanUserId;
      nextPinnedIds = [String(messageId), ...currentPinnedIds.filter((id) => id !== String(messageId))].slice(
        0,
        MAX_PINNED_MESSAGES,
      );
    }

    await message.save();
    room.pinnedMessageIds = nextPinnedIds;
    await ChatRoom.updateOne({ _id: roomId }, { $set: { pinnedMessageIds: nextPinnedIds } });

    const enriched = await this.enrichMessage(message);
    const pinnedDocs = nextPinnedIds.length
      ? await Message.find({ _id: { $in: nextPinnedIds }, roomId, isDeleted: { $ne: true } })
          .sort({ pinnedAt: -1 })
          .lean()
      : [];
    const pinnedMessages = await this._enrichMessageBatch(pinnedDocs);

    this._emitToRoomAndMembers(io, room, 'chat:message_updated', {
      roomId: String(roomId),
      messageId: String(messageId),
      message: enriched,
      updateType: 'PIN',
    });
    this._emitToRoomAndMembers(io, room, 'chat:pinned_updated', {
      roomId: String(roomId),
      pinnedMessages,
    });
    return { message: enriched, pinned: !alreadyPinned, pinnedMessages };
  }

  async editMessage(userId, roomId, messageId, newContent, io = null) {
    const cleanUserId = String(userId || '').trim();
    const cleanContent = String(newContent || '').trim();
    if (!cleanContent) {
      throw new AppError('Nội dung tin nhắn chỉnh sửa không được để trống.', 400);
    }
    const { room } = await this.ensureRoomAccess(cleanUserId, roomId);
    const message = await Message.findOne({ _id: messageId, roomId });
    if (!message || message.isDeleted) {
      throw new AppError('Không tìm thấy tin nhắn.', 404);
    }
    if (String(message.senderId || '') !== cleanUserId) {
      throw new AppError('Bạn chỉ có thể chỉnh sửa tin nhắn của chính mình.', 403);
    }
    if (String(message.messageType || '').toUpperCase() !== 'TEXT') {
      throw new AppError('Chỉ hỗ trợ chỉnh sửa tin nhắn văn bản.', 400);
    }
    const ageMs = Date.now() - new Date(message.createdAt || 0).getTime();
    if (ageMs > EDIT_WINDOW_MS) {
      throw new AppError('Chỉ có thể chỉnh sửa tin nhắn trong vòng 15 phút sau khi gửi.', 400);
    }

    const decoded = decryptMessagePayload(message);
    message.encryptedPayload = encryptMessagePayload({
      roomId,
      content: cleanContent.slice(0, 2000),
      metadata: decoded.metadata || null,
    });
    message.encryptionVersion = 1;
    message.editedAt = new Date();
    await message.save();

    const enriched = await this.enrichMessage(message);
    this._emitToRoomAndMembers(io, room, 'chat:message_updated', {
      roomId: String(roomId),
      messageId: String(messageId),
      message: enriched,
      updateType: 'EDIT',
    });
    return { message: enriched };
  }

  async deleteMessage(userId, roomId, messageId, io = null) {
    const cleanUserId = String(userId || '').trim();
    const { room } = await this.ensureRoomAccess(cleanUserId, roomId);
    const message = await Message.findOne({ _id: messageId, roomId });
    if (!message) {
      throw new AppError('Không tìm thấy tin nhắn.', 404);
    }
    if (String(message.senderId || '') !== cleanUserId) {
      throw new AppError('Bạn chỉ có thể thu hồi tin nhắn của chính mình.', 403);
    }

    message.content = '';
    message.metadata = null;
    message.encryptedPayload = encryptMessagePayload({
      roomId,
      content: '',
      metadata: null,
    });
    message.isDeleted = true;
    message.deletedAt = new Date();
    message.isPinned = false;
    message.reactions = [];
    await message.save();

    if (Array.isArray(room.pinnedMessageIds) && room.pinnedMessageIds.includes(String(messageId))) {
      const nextPinnedIds = room.pinnedMessageIds.filter((id) => String(id) !== String(messageId));
      await ChatRoom.updateOne({ _id: roomId }, { $set: { pinnedMessageIds: nextPinnedIds } });
    }

    const enriched = await this.enrichMessage(message);
    this._emitToRoomAndMembers(io, room, 'chat:message_updated', {
      roomId: String(roomId),
      messageId: String(messageId),
      message: enriched,
      updateType: 'DELETE',
    });
    return { message: enriched };
  }

  async updateRoomTheme(userId, roomId, themeId, io = null) {
    const cleanTheme = String(themeId || '').trim();
    if (!ALLOWED_CHAT_THEMES.has(cleanTheme)) {
      throw new AppError('Chủ đề phòng chat không hợp lệ.', 400);
    }
    const { room } = await this.ensureRoomAccess(userId, roomId);
    await ChatRoom.updateOne({ _id: roomId }, { $set: { themeId: cleanTheme } });
    this._emitToRoomAndMembers(io, room, 'chat:theme_updated', {
      roomId: String(roomId),
      themeId: cleanTheme,
      updatedBy: String(userId),
    });
    return { roomId: String(roomId), themeId: cleanTheme };
  }

  async getRoomStreak(userId, roomId) {
    const { room } = await this.ensureRoomAccess(userId, roomId, { allowReadOnly: true });
    return {
      roomId: String(roomId),
      streak: chatStreakService.computeStreakSnapshot(room, userId),
    };
  }

  async restoreRoomStreak(userId, roomId, io = null) {
    const { room } = await this.ensureRoomAccess(userId, roomId);
    const res = chatStreakService.restoreStreakWithFreeze(room);
    if (!res.ok) {
      throw new AppError(res.message, 400, { code: res.code });
    }
    await ChatRoom.updateOne({ _id: roomId }, { $set: { streak: res.nextStreakObj } });
    const snapshot = chatStreakService.computeStreakSnapshot(
      { ...(room.toObject ? room.toObject() : room), streak: res.nextStreakObj },
      userId,
    );
    this._emitToRoomAndMembers(io, room, 'chat:streak_updated', {
      roomId: String(roomId),
      streak: snapshot,
      restoredWithFreeze: true,
    });
    return { roomId: String(roomId), restored: true, streak: snapshot };
  }

  async getActiveNotes(userId) {
    const cleanUserId = String(userId || '').trim();
    const FriendConnection = require('../models/FriendConnection');
    const [conns, familyIds] = await Promise.all([
      FriendConnection.find({
        $or: [{ requesterId: cleanUserId }, { recipientId: cleanUserId }],
      })
        .lean()
        .catch(() => []),
      this._resolveFamilyMemberIds(cleanUserId).catch(() => [cleanUserId]),
    ]);

    const blockedSet = new Set();
    const allowedSet = new Set([cleanUserId, ...(familyIds || []).map(String)]);
    for (const c of conns || []) {
      const other = String(c.requesterId === cleanUserId ? c.recipientId : c.requesterId);
      if (!other) continue;
      if (c.status === 'BLOCKED') {
        blockedSet.add(other);
        allowedSet.delete(other);
      } else if (c.status === 'ACCEPTED') {
        allowedSet.add(other);
      }
    }

    const visibleIds = [...allowedSet].filter((id) => !blockedSet.has(id));
    const now = new Date();
    const notes = await MessengerNote.find({
      userId: { $in: visibleIds },
      expiresAt: { $gt: now },
    })
      .sort({ createdAt: -1 })
      .lean();

    const userDocs = notes.length
      ? await User.find({ _id: { $in: notes.map((n) => n.userId) } }).lean()
      : [];
    const userMap = new Map(userDocs.map((u) => [String(u._id), sanitizeCrossPartyUser(u)]));

    const enriched = notes.map((n) => {
      const u = userMap.get(String(n.userId));
      return {
        id: String(n._id),
        userId: String(n.userId),
        isMe: String(n.userId) === cleanUserId,
        fullName: u?.fullName || 'Người thân',
        avatar: u?.avatar || null,
        text: n.text,
        emoji: n.emoji || '✨',
        musicTitle: n.musicTitle || '',
        moodColor: n.moodColor || 'emerald',
        createdAt: n.createdAt,
        expiresAt: n.expiresAt,
      };
    });

    enriched.sort((a, b) => (a.isMe === b.isMe ? 0 : a.isMe ? -1 : 1));
    return enriched;
  }

  async upsertActiveNote(userId, { text = '', emoji = '✨', musicTitle = '', moodColor = 'emerald' } = {}, io = null) {
    const cleanUserId = String(userId || '').trim();
    const cleanText = String(text || '').trim().slice(0, 60);
    if (!cleanText) {
      throw new AppError('Vui lòng nhập nội dung ghi chú (tối đa 60 ký tự).', 400);
    }
    const now = new Date();
    const expiresAt = new Date(now.getTime() + 24 * 60 * 60 * 1000);
    const note = await MessengerNote.findOneAndUpdate(
      { userId: cleanUserId },
      {
        userId: cleanUserId,
        text: cleanText,
        emoji: String(emoji || '✨').trim().slice(0, 8),
        musicTitle: String(musicTitle || '').trim().slice(0, 80),
        moodColor: String(moodColor || 'emerald').trim().slice(0, 32),
        createdAt: now,
        expiresAt,
      },
      { upsert: true, new: true, setDefaultsOnInsert: true },
    );

    if (io) {
      io.to(`user:${cleanUserId}`).emit('chat:note_updated', { userId: cleanUserId });
    }
    return note;
  }

  async deleteActiveNote(userId, io = null) {
    const cleanUserId = String(userId || '').trim();
    await MessengerNote.deleteOne({ userId: cleanUserId });
    if (io) {
      io.to(`user:${cleanUserId}`).emit('chat:note_updated', { userId: cleanUserId, deleted: true });
    }
    return { deleted: true };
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

  async getChatContacts(userId, io = null, { includeAdminDirectory = false } = {}) {
    const FriendConnection = require('../models/FriendConnection');
    const friendService = require('./friendService');
    const cleanUserId = String(userId || '').trim();
    const currentUser = await User.findById(cleanUserId).lean().catch(() => null);
    const sensitive = currentUser ? decryptUserSensitivePayload(currentUser) : { emergencyContacts: [] };
    const emergencyPhones = new Set(
      (sensitive.emergencyContacts || [])
        .map((c) => String(c?.phone || '').replace(/\D/g, ''))
        .filter(Boolean),
    );
    const onlineSet = this.getOnlineUserIdSet(io);

    const [acceptedConns, blockedConns] = await Promise.all([
      FriendConnection.find({
        status: 'ACCEPTED',
        $or: [{ requesterId: cleanUserId }, { recipientId: cleanUserId }],
      }).lean(),
      FriendConnection.find({
        status: 'BLOCKED',
        $or: [{ requesterId: cleanUserId }, { recipientId: cleanUserId }],
      })
        .lean()
        .catch(() => []),
    ]);

    const blockedSet = new Set(
      Array.isArray(currentUser?.blockedHeroIds)
        ? currentUser.blockedHeroIds.map((id) => String(id))
        : [],
    );
    for (const bc of blockedConns || []) {
      const otherId = String(bc.requesterId === cleanUserId ? bc.recipientId : bc.requesterId);
      if (otherId) blockedSet.add(otherId);
    }

    const friendMap = new Map();
    const friendIds = [];
    for (const c of acceptedConns || []) {
      const otherId = String(c.requesterId === cleanUserId ? c.recipientId : c.requesterId);
      if (otherId && otherId !== cleanUserId && !blockedSet.has(otherId)) {
        friendMap.set(otherId, c);
        friendIds.push(otherId);
      }
    }

    const isCurrentAdmin = Boolean(
      currentUser && currentUser.isActive !== false && friendService.isAdminRole(currentUser.role),
    );

    const runSafeUserFind = async (queryObj, { sort = null, limit = null } = {}) => {
      try {
        let q = User.find(queryObj);
        if (sort && q && typeof q.sort === 'function') q = q.sort(sort);
        if (limit && q && typeof q.limit === 'function') q = q.limit(limit);
        if (q && typeof q.lean === 'function') return (await q.lean()) || [];
        return (await q) || [];
      } catch (_) {
        return [];
      }
    };

    const [friendUsers, rawExtraUsers] = await Promise.all([
      friendIds.length > 0 ? runSafeUserFind({ _id: { $in: friendIds } }) : Promise.resolve([]),
      !includeAdminDirectory
        ? Promise.resolve([])
        : isCurrentAdmin
          ? runSafeUserFind(
              { _id: { $ne: cleanUserId }, isActive: { $ne: false } },
              { sort: { updatedAt: -1 }, limit: 50 },
            )
          : runSafeUserFind(
              { _id: { $ne: cleanUserId }, role: { $in: ['admin', 'superadmin'] }, isActive: { $ne: false } },
              { limit: 10 },
            ),
    ]);

    // Double-filter in JS so both real MongoDB and lightweight unit-test stubs behave identically
    const extraDirectUsers = (rawExtraUsers || []).filter((u) => {
      if (!u) return false;
      const id = String(u._id || u.id || '').trim();
      if (!id || id === cleanUserId || friendMap.has(id) || blockedSet.has(id)) return false;
      if (u.isActive === false) return false;
      if (Array.isArray(u.blockedHeroIds) && u.blockedHeroIds.includes(cleanUserId)) return false;
      if (!isCurrentAdmin && !friendService.isAdminRole(u.role)) return false;
      return true;
    });

    if (friendUsers.length === 0 && extraDirectUsers.length === 0) {
      return [];
    }

    const nowMs = Date.now();
    const friendContacts = friendUsers.map((u) => {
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
      const isPeerAdmin = u.isActive !== false && friendService.isAdminRole(u.role);
      return {
        id,
        connectionId: friendConn?._id ? String(friendConn._id) : '',
        safeId: u.safeId || '',
        fullName: u.fullName || u.email || phone || 'Bạn bè SafeSolo',
        phoneNumber: phone,
        avatar: u.avatar || null,
        role: u.role || 'USER',
        relationshipType: relType,
        roleLabel: isPeerAdmin
          ? '🛡️ Quản trị viên'
          : relType === 'GUARDIAN_SOS'
            ? '🛡️ Bảo hộ SOS'
            : relType === 'NEIGHBOR'
              ? '🏘️ Hàng xóm'
              : '🤝 Bạn bè',
        isFriend: true,
        isAdminDirect: Boolean(isCurrentAdmin || isPeerAdmin),
        canDirectCommunicate: true,
        relationStatus: 'ACCEPTED',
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

    const directAdminContacts = extraDirectUsers.map((u) => {
      const id = String(u._id);
      const phone = String(u.phoneNumber || '').trim();
      const isPeerAdmin = u.isActive !== false && friendService.isAdminRole(u.role);
      const isPeerHero = Boolean(u.isHero || String(u.role || '').toLowerCase() === 'hero');
      const isSleeping = Boolean(u.sleepModeUntil && new Date(u.sleepModeUntil).getTime() > nowMs);
      const relType = isPeerAdmin ? 'ADMIN_SUPPORT' : isPeerHero ? 'HERO_OPS' : 'ADMIN_DIRECT';
      const roleLabel = isPeerAdmin
        ? '🛡️ Quản trị viên'
        : isPeerHero
          ? '🦸 Hiệp sĩ'
          : '👤 Người dùng';
      return {
        id,
        connectionId: '',
        safeId: u.safeId || '',
        fullName: u.fullName || u.email || phone || 'Người dùng SafeSolo',
        phoneNumber: phone,
        avatar: u.avatar || null,
        role: u.role || 'USER',
        relationshipType: relType,
        roleLabel,
        isFriend: false,
        isAdminDirect: true,
        canDirectCommunicate: true,
        relationStatus: 'ADMIN_DIRECT',
        canMessage: true,
        canCall: true,
        isFavorite: false,
        isEmergencyContact: false,
        isOnline: onlineSet.has(id),
        isSleeping,
        sleepModeUntil: u.sleepModeUntil || null,
        currentStatus: u.currentStatus || 'SAFE',
      };
    });

    const contacts = [...friendContacts, ...directAdminContacts];

    contacts.sort((a, b) => {
      if (a.isFavorite !== b.isFavorite) return a.isFavorite ? -1 : 1;
      const aAdminSupport = a.relationshipType === 'ADMIN_SUPPORT';
      const bAdminSupport = b.relationshipType === 'ADMIN_SUPPORT';
      if (aAdminSupport !== bAdminSupport) return aAdminSupport ? -1 : 1;
      if (a.isOnline !== b.isOnline) return a.isOnline ? -1 : 1;
      if (a.isEmergencyContact !== b.isEmergencyContact) return a.isEmergencyContact ? -1 : 1;
      return a.fullName.localeCompare(b.fullName, 'vi');
    });

    return contacts;
  }

  async getInbox(userId, io = null, { scope = 'all' } = {}) {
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
    const allUserIds = new Set([cleanUserId]);
    for (const r of allRooms) {
      for (const pid of r.participantIds || []) {
        if (pid) allUserIds.add(String(pid));
      }
      if (r.metadata?.ownerId) {
        allUserIds.add(String(r.metadata.ownerId));
      }
    }

    const fetchedUsers = allUserIds.size
      ? await User.find({ _id: { $in: [...allUserIds] } }).lean()
      : [];
    const peerMap = new Map(fetchedUsers.map((u) => [String(u._id), u]));
    const nowMs = Date.now();

    // Nhóm 56: Batch-aggregate last message & unread count across all rooms (2 queries instead of 2*N)
    const roomIds = allRooms.map((r) => r._id).filter(Boolean);
    const canBatchAggregate =
      roomIds.length > 0 &&
      typeof Message.aggregate === 'function' &&
      (mongoose.connection.readyState === 1 || Message.aggregate !== mongoose.Model.aggregate);

    let lastMsgByRoomId = null;
    let unreadByRoomId = null;

    if (canBatchAggregate) {
      try {
        const unreadOr = allRooms.map((room) => {
          const lr = getUserLastReadAt(room, cleanUserId);
          return lr
            ? { roomId: room._id, createdAt: { $gt: lr } }
            : { roomId: room._id };
        });

        const [lastRows, unreadRows] = await Promise.all([
          Message.aggregate([
            { $match: { roomId: { $in: roomIds } } },
            { $sort: { createdAt: -1 } },
            { $group: { _id: '$roomId', lastMsg: { $first: '$$ROOT' } } },
          ]),
          Message.aggregate([
            {
              $match: {
                senderId: { $ne: cleanUserId },
                messageType: { $ne: 'SYSTEM' },
                $or: unreadOr,
              },
            },
            { $group: { _id: '$roomId', count: { $sum: 1 } } },
          ]),
        ]);

        lastMsgByRoomId = new Map(
          (Array.isArray(lastRows) ? lastRows : []).map((row) => [String(row._id), row.lastMsg || null]),
        );
        unreadByRoomId = new Map(
          (Array.isArray(unreadRows) ? unreadRows : []).map((row) => [String(row._id), Number(row.count || 0)]),
        );
      } catch (_aggErr) {
        lastMsgByRoomId = null;
        unreadByRoomId = null;
      }
    }

    const friendService = require('./friendService');
    const meDoc = peerMap.get(cleanUserId);
    const isMeAdmin = Boolean(meDoc && meDoc.isActive !== false && friendService.isAdminRole(meDoc.role));

    const enrichedRooms = await Promise.all(
      allRooms.map(async (room) => {
        const lastRaw = lastMsgByRoomId
          ? (lastMsgByRoomId.get(String(room._id)) || null)
          : await Message.findOne({ roomId: room._id }).sort({ createdAt: -1 }).lean();
        const lastDecoded = lastRaw
          ? { ...lastRaw, ...decryptMessagePayload(lastRaw) }
          : null;

        const isIncident = room.roomType === 'INCIDENT';
        const isDirect = room.roomType === 'DIRECT';
        const isGroup = room.roomType === 'GROUP';
        const isFamilyRoom = Boolean(
          isGroup &&
            (room.metadata?.isFamilyCircle === true ||
              room.title === 'Gia đình' ||
              room.title === 'Gia đình SafeSolo'),
        );
        const otherId = (room.participantIds || []).find((pid) => pid && pid !== cleanUserId) || null;
        const peerDoc = otherId ? peerMap.get(String(otherId)) : null;
        const rel = otherId ? relationByPeer.get(String(otherId)) : null;
        const rawRelationStatus = isDirect ? (rel?.status || 'NONE') : 'GROUP';
        const isFriend = isDirect ? rawRelationStatus === 'ACCEPTED' : false;
        const isPeerAdmin = Boolean(peerDoc && peerDoc.isActive !== false && friendService.isAdminRole(peerDoc.role));
        const isBlocked = rawRelationStatus === 'BLOCKED';
        const isAdminDirect = Boolean(isDirect && !isBlocked && (isMeAdmin || isPeerAdmin));
        const canDirectCommunicate = Boolean(isDirect && (isFriend || isAdminDirect));
        const relationStatus = isAdminDirect && !isFriend ? 'ADMIN_DIRECT' : rawRelationStatus;
        const isFamilyContact = isDirect && isFriend && rel?.relationshipType === 'GUARDIAN_SOS';
        const isRoomActive = room.status !== 'READ_ONLY';

        // Không lộ SĐT thô trên phòng sự cố INCIDENT (bảo vệ quyền riêng tư nạn nhân/Hiệp sĩ)
        const peer = peerDoc
          ? {
              id: String(peerDoc._id),
              safeId: peerDoc.safeId || '',
              fullName: peerDoc.fullName || peerDoc.phoneNumber || 'Người thân',
              phoneNumber: isIncident ? '' : (canDirectCommunicate ? (peerDoc.phoneNumber || '') : ''),
              avatar: peerDoc.avatar || null,
              role: peerDoc.role || 'USER',
              isOnline: onlineSet.has(String(peerDoc._id)),
              isSleeping: Boolean(peerDoc.sleepModeUntil && new Date(peerDoc.sleepModeUntil).getTime() > nowMs),
              currentStatus: peerDoc.currentStatus || 'SAFE',
              checkinStage: peerDoc.checkinStage || 'SAFE',
              batteryLevel: typeof peerDoc.batteryLevel === 'number' ? peerDoc.batteryLevel : null,
              lastCheckinTime: peerDoc.lastCheckinTime || null,
            }
          : null;

        const participants = isGroup
          ? (room.participantIds || [])
              .map((pid) => {
                const u = peerMap.get(String(pid));
                if (!u) return null;
                const uid = String(u._id);
                const rInfo = relationByPeer.get(uid);
                return {
                  id: uid,
                  safeId: u.safeId || '',
                  fullName: u.fullName || u.phoneNumber || 'Thành viên',
                  avatar: u.avatar || null,
                  isMe: uid === cleanUserId,
                  isOnline: onlineSet.has(uid),
                  isSleeping: Boolean(u.sleepModeUntil && new Date(u.sleepModeUntil).getTime() > nowMs),
                  currentStatus: u.currentStatus || 'SAFE',
                  checkinStage: u.checkinStage || 'SAFE',
                  batteryLevel: typeof u.batteryLevel === 'number' ? u.batteryLevel : null,
                  lastCheckinTime: u.lastCheckinTime || null,
                  approxAddress: u.approxAddress || '',
                  relationshipType: uid === cleanUserId ? 'SELF' : (rInfo?.relationshipType || 'GUARDIAN_SOS'),
                };
              })
              .filter(Boolean)
          : [];

        const onlineCount = participants.filter((p) => p.isOnline).length;
        const memberCount = isGroup ? (participants.length || (room.participantIds || []).length) : (room.participantIds || []).length;

        const ownerId = room.metadata?.ownerId ? String(room.metadata.ownerId) : '';
        const ownerDoc = ownerId && ownerId !== cleanUserId ? peerMap.get(ownerId) : null;
        const familyDisplayTitle =
          isFamilyRoom && ownerDoc?.fullName
            ? `Gia đình · ${ownerDoc.fullName}`
            : room.title || 'Gia đình SafeSolo';

        const displayTitle =
          isDirect && peer
            ? peer.fullName
            : isFamilyRoom
              ? familyDisplayTitle
              : room.title || (isIncident ? 'Phòng Cứu Hộ SOS' : 'Gia đình SafeSolo');

        const isMutualFriend = Boolean(isDirect && isFriend);
        const isUnfriendedDirect = Boolean(isDirect && !isFriend);
        const chatCategory = isIncident
          ? 'SOS'
          : isFamilyRoom || isGroup
            ? 'FAMILY'
            : isDirect && isBlocked
              ? 'BLOCKED'
              : isDirect && isFriend
                ? 'FRIENDS'
                : 'UNFRIENDED';

        const lastReadAt = getUserLastReadAt(room, cleanUserId);
        let unreadCount = 0;
        if (unreadByRoomId) {
          unreadCount = unreadByRoomId.get(String(room._id)) || 0;
        } else {
          const unreadFilter = {
            roomId: room._id,
            senderId: { $ne: cleanUserId },
            messageType: { $ne: 'SYSTEM' },
          };
          if (lastReadAt) {
            unreadFilter.createdAt = { $gt: lastReadAt };
          }
          unreadCount = await Message.countDocuments(unreadFilter);
        }

        return {
          ...room,
          id: room._id,
          displayTitle,
          peer,
          participants,
          memberCount,
          onlineCount,
          isFamilyRoom,
          isFamilyContact,
          relationshipType: isDirect ? (rel?.relationshipType || 'CLOSE_FRIEND') : (isFamilyRoom ? 'GUARDIAN_SOS' : 'GROUP'),
          isIncidentChannel: isIncident,
          isFriend,
          isMutualFriend,
          isBlocked: Boolean(isDirect && isBlocked),
          isUnfriendedDirect,
          chatCategory,
          isAdminDirect,
          canDirectCommunicate,
          relationStatus,
          friendConnectionId: rel?.connectionId || null,
          canMessage: isDirect ? (canDirectCommunicate && isRoomActive) : isRoomActive,
          canCall: isDirect ? (canDirectCommunicate && isRoomActive) : false,
          unreadCount,
          lastReadAt: lastReadAt ? lastReadAt.toISOString() : null,
          lastMessagePreview: this.formatPreviewText(lastDecoded),
          lastMessageType: lastDecoded?.messageType || null,
          lastMessageAt: lastDecoded?.createdAt || room.updatedAt || room.createdAt,
          themeId: room.themeId || 'safesolo_emerald',
          pinnedCount: Array.isArray(room.pinnedMessageIds) ? room.pinnedMessageIds.length : 0,
          streak: (isDirect || isGroup)
            ? chatStreakService.computeStreakSnapshot(room, cleanUserId)
            : null,
        };
      }),
    );

    enrichedRooms.sort((a, b) => new Date(b.lastMessageAt || 0) - new Date(a.lastMessageAt || 0));
    const normalizedScope = String(scope || 'all').trim().toLowerCase();
    if (normalizedScope === 'friends') {
      return enrichedRooms.filter((r) => r.chatCategory === 'FRIENDS');
    }
    if (normalizedScope === 'family') {
      return enrichedRooms.filter(
        (r) => r.chatCategory === 'FAMILY' || (r.chatCategory === 'FRIENDS' && r.isFamilyContact),
      );
    }
    if (normalizedScope === 'sos') {
      return enrichedRooms.filter((r) => r.chatCategory === 'SOS');
    }
    if (normalizedScope === 'unfriended') {
      return enrichedRooms.filter((r) => r.chatCategory === 'UNFRIENDED');
    }
    return enrichedRooms;
  }

  async getFamilyMessengerHub(userId, io = null) {
    const cleanUserId = String(userId || '').trim();
    const familyRoomDoc = await this.syncFamilyRoomParticipants(cleanUserId, io);
    const inboxRooms = await this.getInbox(cleanUserId, io);
    const familyRoom =
      inboxRooms.find((r) => String(r._id || r.id) === String(familyRoomDoc._id)) || {
        ...(familyRoomDoc.toObject ? familyRoomDoc.toObject() : familyRoomDoc),
        id: familyRoomDoc._id,
        displayTitle: familyRoomDoc.title || 'Gia đình SafeSolo',
        isFamilyRoom: true,
        participants: [],
        memberCount: (familyRoomDoc.participantIds || []).length,
        onlineCount: 0,
        unreadCount: 0,
        canMessage: true,
        canCall: false,
      };

    // Map directRoomId per family member if one already exists
    const directRoomByPeer = new Map();
    for (const r of inboxRooms) {
      if (r.roomType === 'DIRECT' && r.peer?.id) {
        directRoomByPeer.set(String(r.peer.id), String(r._id || r.id));
      }
    }

    const participants = Array.isArray(familyRoom.participants) ? familyRoom.participants : [];
    const members = participants
      .filter((p) => !p.isMe)
      .map((p) => ({
        ...p,
        directRoomId: directRoomByPeer.get(String(p.id)) || null,
      }));

    // Calculate Family Peace Score (0-100)
    let score = 100;
    const activeWelfareAlerts = [];
    for (const m of members) {
      if (m.currentStatus === 'SOS') {
        score -= 40;
        activeWelfareAlerts.push({
          userId: m.id,
          fullName: m.fullName,
          status: 'SOS',
          checkinStage: m.checkinStage,
          batteryLevel: m.batteryLevel,
          lastCheckinTime: m.lastCheckinTime,
        });
      } else if (m.checkinStage === 'WELFARE_CHECK' || m.currentStatus === 'WARNING') {
        score -= 20;
        activeWelfareAlerts.push({
          userId: m.id,
          fullName: m.fullName,
          status: 'WARNING',
          checkinStage: m.checkinStage,
          batteryLevel: m.batteryLevel,
          lastCheckinTime: m.lastCheckinTime,
        });
      }
    }
    const peaceScore = Math.max(0, Math.min(100, score));

    return {
      familyRoom,
      members,
      memberCount: participants.length || (familyRoom.participantIds || []).length,
      onlineCount: participants.filter((p) => p.isOnline).length,
      peaceScore,
      activeWelfareAlerts,
    };
  }

  async respondToFamilyCard(userId, messageId, payload = {}, io = null) {
    const cleanUserId = String(userId || '').trim();
    const message = await Message.findById(messageId);
    if (!message) {
      throw new AppError('Không tìm thấy thẻ tương tác gia đình', 404);
    }

    const { room } = await this.ensureRoomAccess(cleanUserId, message.roomId);
    const decoded = decryptMessagePayload(message);
    const existingMeta =
      decoded.metadata && typeof decoded.metadata === 'object' ? { ...decoded.metadata } : {};

    const responder = await User.findById(cleanUserId).lean().catch(() => null);
    const responderName = responder?.fullName || 'Người thân';
    const action = String(payload.action || 'SAFE_OK').trim().toUpperCase();
    const defaultLabels = {
      SAFE_OK: 'Mình ổn ✅',
      HOME_SAFE: 'Đã về nhà 🏠',
      BUSY_CALL_LATER: 'Đang bận, gọi sau ⏰',
      MED_TAKEN: 'Đã uống thuốc xong 💊',
      MED_SNOOZE: 'Nhắc lại sau 15 phút ⏱️',
      WELFARE_CONFIRMED: 'Đã gọi xác nhận an toàn 📞',
      PING_REPLY_OK: 'Mình vẫn ổn nè 💚',
    };

    const now = new Date();
    const responseItem = {
      userId: cleanUserId,
      userName: responderName,
      userAvatar: responder?.avatar || null,
      action,
      label: String(payload.label || defaultLabels[action] || 'Đã phản hồi').trim().slice(0, 100),
      note: String(payload.note || '').trim().slice(0, 200),
      respondedAt: now.toISOString(),
    };

    const prevResponses = Array.isArray(existingMeta.responses) ? existingMeta.responses : [];
    const filtered = prevResponses.filter((r) => String(r?.userId || '') !== cleanUserId);
    filtered.push(responseItem);

    const nextMeta = {
      ...existingMeta,
      responses: filtered,
      lastRespondedAt: now.toISOString(),
      lastRespondedBy: responderName,
    };

    let welfareTargetUserId = '';
    if (action === 'WELFARE_CONFIRMED') {
      welfareTargetUserId = String(existingMeta.targetUserId || '').trim();
      if (welfareTargetUserId && welfareTargetUserId !== cleanUserId) {
        const targetGuardians = await resolveGuardiansForUser(welfareTargetUserId).catch(() => []);
        const isAuthorizedGuardian = (targetGuardians || []).some(
          (g) => String(g?.userId || '').trim() === cleanUserId,
        );
        if (!isAuthorizedGuardian) {
          throw new AppError(
            'Chỉ người bảo hộ của người thân này mới được xác nhận an toàn',
            403,
          );
        }
      }
    }

    if (action === 'MED_TAKEN') {
      nextMeta.completed = true;
      nextMeta.completedBy = responderName;
      nextMeta.completedAt = now.toISOString();
    } else if (action === 'WELFARE_CONFIRMED') {
      nextMeta.welfareResolved = true;
      nextMeta.resolvedBy = responderName;
      nextMeta.resolvedAt = now.toISOString();
    }

    message.encryptedPayload = encryptMessagePayload({
      roomId: message.roomId,
      content: decoded.content || '',
      metadata: nextMeta,
    });
    message.encryptionVersion = 1;
    await message.save();
    await ChatRoom.updateOne({ _id: message.roomId }, { $set: { updatedAt: now } }).catch(() => {});

    let safetyDeadlineExtended = false;
    if (['SAFE_OK', 'HOME_SAFE', 'PING_REPLY_OK', 'MED_TAKEN'].includes(action)) {
      safetyDeadlineExtended = await this._extendUserSafetyDeadline(cleanUserId);
    } else if (action === 'WELFARE_CONFIRMED' && welfareTargetUserId) {
      safetyDeadlineExtended = await this._extendUserSafetyDeadline(welfareTargetUserId, {
        confirmedBy: responderName,
        skipIfSos: true,
      });
      if (safetyDeadlineExtended) {
        const { createAlertEvent } = require('./alertEventService');
        await createAlertEvent({
          userId: welfareTargetUserId,
          level: 'INFO',
          status: 'CHECKIN_CONFIRMED_BY_GUARDIAN',
          source: 'GUARDIAN',
          title: 'Người thân đã xác nhận an toàn',
          message: `${responderName} đã gọi xác nhận an toàn và gia hạn chu kỳ điểm danh.`,
          metadata: {
            confirmedByUserId: cleanUserId,
            confirmedByName: responderName,
            roomId: String(room?._id || message.roomId),
            messageId: String(message._id),
          },
        }).catch(() => {});
        if (io) {
          const confirmPayload = {
            userId: welfareTargetUserId,
            confirmedByUserId: cleanUserId,
            confirmedByName: responderName,
            confirmedAt: now.toISOString(),
            roomId: String(room?._id || message.roomId),
            messageId: String(message._id),
          };
          let confirmTarget = io.to(`user:${welfareTargetUserId}`);
          if (room?._id) confirmTarget = confirmTarget.to(String(room._id));
          confirmTarget.emit('CHECKIN_CONFIRMED_BY_GUARDIAN', confirmPayload);
        }
      }
    }

    const enriched = await this.enrichMessage(message);

    if (io && room) {
      const allMembers = [...new Set([
        ...(room.participantIds || []),
        ...(room.responderIds || []),
      ].map((id) => String(id || '').trim()).filter(Boolean))];
      let target = io.to(String(room._id));
      for (const pid of allMembers) {
        target = target.to(`user:${pid}`);
      }
      target.emit('family:card_updated', {
        roomId: String(room._id),
        messageId: String(enriched.id || enriched._id),
        message: enriched,
        response: responseItem,
      });
      target.emit('inbox:updated', {
        roomId: String(room._id),
        messageId: String(enriched.id || enriched._id),
        senderId: cleanUserId,
        senderName: responderName,
        preview: `${responderName}: ${responseItem.label}`,
        messageType: 'SAFETY_CARD',
        createdAt: now.toISOString(),
      });
    }

    return {
      message: enriched,
      response: responseItem,
      safetyDeadlineExtended,
    };
  }

  buildVoiceUrl(filename) {
    return `/uploads/voices/${path.basename(filename)}`;
  }
}

module.exports = new ChatService();
