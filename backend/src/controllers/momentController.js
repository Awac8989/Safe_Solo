const crypto = require('crypto');
const SafeMoment = require('../models/SafeMoment');
const User = require('../models/User');
const CheckInHistory = require('../models/CheckInHistory');
const fcmService = require('../services/fcmService');
const storageService = require('../services/storageService');
const chatService = require('../services/chatService');

const ALLOWED_EMOJIS = new Set(['❤️', '🔥', '🥺', '👏', '😂', '🫂', '✨']);
const ALLOWED_MOMENT_TYPES = new Set(['NORMAL_SAFE', 'SAFE_ARRIVAL', 'NEED_CHECK_IN']);

function getIoFromReq(req) {
  try {
    return req.app.get('io') || require('../sockets/socketServer').getIo();
  } catch (_) {
    return null;
  }
}

function computeStreakDays(moments) {
  if (!Array.isArray(moments) || moments.length === 0) return 0;
  const dayKeys = new Set(
    moments.map((m) => {
      const d = new Date(m.createdAt || Date.now());
      return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
    }),
  );
  let streak = 0;
  const cursor = new Date();
  for (let i = 0; i < 30; i += 1) {
    const key = `${cursor.getFullYear()}-${String(cursor.getMonth() + 1).padStart(2, '0')}-${String(cursor.getDate()).padStart(2, '0')}`;
    if (dayKeys.has(key)) {
      streak += 1;
      cursor.setDate(cursor.getDate() - 1);
    } else if (i === 0) {
      // Allow checking yesterday if today hasn't posted yet
      cursor.setDate(cursor.getDate() - 1);
    } else {
      break;
    }
  }
  return streak;
}

exports.createMoment = async (req, res) => {
  try {
    const {
      userId,
      caption,
      mood,
      locationTag,
      visibility,
      momentType,
      batteryLevel,
      heartRateBpm,
      approxArea,
      lat,
      lng,
      verifiedLiveCamera,
    } = req.body || {};

    let photoUrl = null;
    if (req.file) {
      const { validateUploadedFileMagic, removeFileQuietly } = require('../lib/fileMagicValidator');
      const magic = await validateUploadedFileMagic(req.file.path, ['image']);
      if (!magic.ok) {
        removeFileQuietly(req.file.path);
        return res.status(400).json({
          success: false,
          code: 'INVALID_IMAGE_FILE',
          error: 'Tệp tải lên không phải là ảnh hợp lệ.',
        });
      }
      photoUrl = await storageService.persistUploadedFile(req.file);
    }

    const cleanUserId = String(req.user?.id || '').trim();
    if (!cleanUserId) {
      return res.status(401).json({ success: false, code: 'USER_JWT_REQUIRED', error: 'Vui lòng đăng nhập để đăng khoảnh khắc.' });
    }
    const rawType = String(momentType || 'NORMAL_SAFE').trim().toUpperCase();
    const safeMomentType = ALLOWED_MOMENT_TYPES.has(rawType) ? rawType : 'NORMAL_SAFE';

    const parsedBattery =
      batteryLevel !== undefined && batteryLevel !== null && String(batteryLevel).trim() !== ''
        ? Math.max(0, Math.min(100, Math.round(Number(batteryLevel))))
        : null;
    const parsedHr =
      heartRateBpm !== undefined && heartRateBpm !== null && String(heartRateBpm).trim() !== ''
        ? Math.max(30, Math.min(240, Math.round(Number(heartRateBpm))))
        : null;
    const parsedLat =
      lat !== undefined && lat !== null && String(lat).trim() !== '' && Number.isFinite(Number(lat))
        ? Number(lat)
        : null;
    const parsedLng =
      lng !== undefined && lng !== null && String(lng).trim() !== '' && Number.isFinite(Number(lng))
        ? Number(lng)
        : null;
    const isVerifiedLive =
      verifiedLiveCamera === true ||
      String(verifiedLiveCamera || '').toLowerCase() === 'true';

    let authorName = 'Người dùng SafeSolo';
    let avatarUrl = null;
    let deadmanExtendedTo = null;
    let autoCheckedIn = false;

    // Fix UUID lookup: SafeSolo User._id is a UUID string, NOT a 24-hex ObjectId!
    if (cleanUserId && cleanUserId !== 'anonymous' && cleanUserId !== 'guest_user') {
      const user = await User.findById(cleanUserId).catch(() => null);
      if (user) {
        authorName = user.fullName || user.email || authorName;
        avatarUrl = user.avatar || null;

        // Locket Check-in Integration: posting a live photo confirms user is safe -> extend Dead-Man
        const now = new Date();
        const intervalMin = Number(user.timerIntervalMinutes || 720);
        user.lastCheckinTime = now;
        user.nextDeadline = new Date(now.getTime() + intervalMin * 60 * 1000);
        if (user.currentStatus !== 'SOS') {
          user.currentStatus = 'SAFE';
        }
        await user.save();
        deadmanExtendedTo = user.nextDeadline.toISOString();
        autoCheckedIn = true;

        const checkinPrefix =
          safeMomentType === 'SAFE_ARRIVAL'
            ? 'Khoảnh khắc Đã về nhà an toàn'
            : safeMomentType === 'NEED_CHECK_IN'
              ? 'Khoảnh khắc Cần người thân hỏi thăm'
              : 'Khoảnh khắc bình an';

        await CheckInHistory.create({
          userId: String(user._id),
          status: 'SAFE',
          note: `${checkinPrefix}: ${String(caption || locationTag || 'Đã gửi ảnh bình an').slice(0, 120)}`,
        }).catch(() => {});
      }
    }

    const defaultCaption =
      safeMomentType === 'SAFE_ARRIVAL'
        ? 'Đã về đến nhà an toàn rồi nhé 🏠✨'
        : safeMomentType === 'NEED_CHECK_IN'
          ? 'Hôm nay hơi mệt, người thân để ý mình nhé 💛'
          : 'Tôi đang bình an cùng SafeSolo ✨';

    const moment = new SafeMoment({
      userId: cleanUserId || 'anonymous',
      authorName,
      avatarUrl,
      caption: String(caption || defaultCaption).trim().slice(0, 220),
      mood: String(mood || (safeMomentType === 'NEED_CHECK_IN' ? 'tired' : 'calm')).trim(),
      locationTag: String(locationTag || approxArea || '').trim().slice(0, 60),
      visibility: visibility === 'FAMILY_ONLY' ? 'FAMILY_ONLY' : 'ALL_GUARDIANS',
      momentType: safeMomentType,
      safetySnapshot: {
        batteryLevel: Number.isFinite(parsedBattery) ? parsedBattery : null,
        heartRateBpm: Number.isFinite(parsedHr) ? parsedHr : null,
        approxArea: String(approxArea || locationTag || '').trim().slice(0, 80),
        lat: parsedLat,
        lng: parsedLng,
        verifiedLiveCamera: isVerifiedLive,
        deadmanExtendedTo: deadmanExtendedTo ? new Date(deadmanExtendedTo) : null,
      },
      autoCheckedIn,
      photoUrl,
    });

    await moment.save();

    const payload = {
      ...moment.toObject(),
      deadmanExtendedTo,
    };

    const io = getIoFromReq(req);
    if (io) {
      const targetRoomUserIds = new Set([String(cleanUserId)]);
      try {
        if (moment.visibility === 'FAMILY_ONLY') {
          const { resolveGuardiansForUser } = require('../services/guardianResolverService');
          const guardians = await resolveGuardiansForUser(cleanUserId).catch(() => []);
          for (const g of guardians || []) {
            if (g?.userId) targetRoomUserIds.add(String(g.userId));
          }
        } else {
          const friendService = require('../services/friendService');
          const friendIds = await friendService.getAcceptedFriendIds(cleanUserId).catch(() => []);
          for (const fid of friendIds || []) targetRoomUserIds.add(String(fid));
        }
      } catch (_) {}

      for (const uid of targetRoomUserIds) {
        io.to(`user:${uid}`).emit('new_moment', payload);
        if (safeMomentType === 'NEED_CHECK_IN') {
          io.to(`user:${uid}`).emit('moment:need_checkin_alert', {
            momentId: String(moment._id),
            userId: moment.userId,
            authorName,
            caption: moment.caption,
            safetySnapshot: moment.safetySnapshot,
            createdAt: moment.createdAt,
          });
        }
      }
    }

    try {
      if (fcmService.isConfigured() && cleanUserId) {
        const pushTitle =
          safeMomentType === 'NEED_CHECK_IN'
            ? `💛 ${authorName} đang hơi mệt / cần hỏi thăm`
            : safeMomentType === 'SAFE_ARRIVAL'
              ? `🏠 ${authorName} đã về đến nhà an toàn`
              : `📸 Khoảnh khắc mới từ ${authorName}`;
        await fcmService.sendAlertFanout({
          id: moment._id.toString(),
          userId: cleanUserId,
          level: safeMomentType === 'NEED_CHECK_IN' ? 'WARNING' : 'INFO',
          status: safeMomentType === 'NEED_CHECK_IN' ? 'WARNING_TRIGGERED' : 'REMINDER',
          source: 'moment',
          title: pushTitle,
          message: moment.caption,
          metadata: {
            type: 'NEW_MOMENT',
            momentId: moment._id.toString(),
            momentType: safeMomentType,
          },
        });
      }
    } catch (pushErr) {
      console.error('[momentController] Lỗi gửi push:', pushErr);
    }

    res.status(201).json(payload);
  } catch (err) {
    console.error('[momentController.createMoment] Error:', err);
    res.status(500).json({ error: 'Lỗi server' });
  }
};

exports.getMoments = async (req, res) => {
  try {
    const authorId = String(req.query.authorId || '').trim();
    const viewerId = String(req.user?.id || '').trim();
    if (!viewerId) {
      return res.status(401).json({ success: false, code: 'USER_JWT_REQUIRED', error: 'Vui lòng đăng nhập để xem khoảnh khắc.' });
    }
    const limit = Math.max(1, Math.min(60, Number(req.query.limit || 30)));
    const friendService = require('../services/friendService');
    const friendIds = await friendService.getAcceptedFriendIds(viewerId).catch(() => []);
    const allowedAuthors = new Set([viewerId, ...(friendIds || []).map(String)]);

    let filter;
    if (authorId) {
      if (!allowedAuthors.has(authorId)) {
        return res.json([]);
      }
      filter = { userId: authorId };
    } else {
      filter = { userId: { $in: Array.from(allowedAuthors) } };
    }

    const rawMoments = await SafeMoment.find(filter)
      .sort({ createdAt: -1 })
      .limit(limit)
      .lean();

    // Respect FAMILY_ONLY visibility: viewer must be author or verified guardian of author
    const moments = [];
    const guardianCache = new Map();
    for (const m of rawMoments) {
      if (m.visibility === 'FAMILY_ONLY' && String(m.userId) !== viewerId) {
        const aId = String(m.userId);
        if (!guardianCache.has(aId)) {
          const { resolveGuardiansForUser } = require('../services/guardianResolverService');
          const gs = await resolveGuardiansForUser(aId).catch(() => []);
          guardianCache.set(aId, (gs || []).some((g) => String(g.userId || '') === viewerId));
        }
        if (!guardianCache.get(aId)) continue;
      }
      moments.push(m);
    }

    const streak = computeStreakDays(moments);
    res.setHeader('X-Locket-Streak-Days', String(streak));
    res.json(moments);
  } catch (err) {
    console.error('[momentController.getMoments] Error:', err);
    res.status(500).json({ error: 'Lỗi server' });
  }
};

exports.reactMoment = async (req, res) => {
  try {
    const { id } = req.params;
    const emoji = String(req.body?.emoji || '❤️').trim();
    const userId = String(req.user?.id || '').trim();
    if (!userId) {
      return res.status(401).json({ success: false, code: 'USER_JWT_REQUIRED', error: 'Vui lòng đăng nhập để thả cảm xúc.' });
    }
    const safeEmoji = ALLOWED_EMOJIS.has(emoji) ? emoji : '❤️';

    const moment = await SafeMoment.findById(id);
    if (!moment) {
      return res.status(404).json({ success: false, error: 'Không tìm thấy khoảnh khắc Locket' });
    }

    let userName = String(req.body?.userName || '').trim();
    if (!userName && userId && userId !== 'anonymous') {
      const user = await User.findById(userId).lean().catch(() => null);
      userName = user?.fullName || 'Người thân';
    }
    if (!userName) userName = 'Người thân';

    moment.reactions.push({
      userId,
      userName,
      emoji: safeEmoji,
      createdAt: new Date(),
    });
    if (moment.reactions.length > 100) {
      moment.reactions = moment.reactions.slice(-100);
    }
    await moment.save();

    const io = getIoFromReq(req);
    if (io) {
      io.emit('moment:reacted', {
        momentId: String(moment._id),
        userId,
        userName,
        emoji: safeEmoji,
        reactions: moment.reactions,
      });
    }

    return res.json({ success: true, data: moment });
  } catch (err) {
    console.error('[momentController.reactMoment] Error:', err);
    return res.status(500).json({ success: false, error: 'Lỗi thả cảm xúc' });
  }
};

exports.replyMoment = async (req, res) => {
  try {
    const { id } = req.params;
    const message = String(req.body?.message || '').trim();
    const devFallbackUserId =
      process.env.NODE_ENV !== 'production' ? (req.body?.userId || req.headers?.['x-user-id']) : '';
    const userId = String(req.user?.id || devFallbackUserId || '').trim();
    if (!userId) {
      return res.status(401).json({ success: false, code: 'USER_JWT_REQUIRED', error: 'Vui lòng đăng nhập để trả lời khoảnh khắc.' });
    }

    if (!message) {
      return res.status(400).json({ success: false, error: 'Nội dung trả lời không được để trống' });
    }

    const moment = await SafeMoment.findById(id);
    if (!moment) {
      return res.status(404).json({ success: false, error: 'Không tìm thấy khoảnh khắc Locket' });
    }

    const isRealReplier = userId && userId !== 'anonymous' && userId !== 'guest_user';
    const isRealAuthor =
      moment.userId && moment.userId !== 'anonymous' && moment.userId !== 'guest_user';

    // Bắt buộc đã kết bạn 2 chiều mới được trả lời / nhắn tin tới chủ bài đăng Khoảnh khắc
    if (isRealReplier && isRealAuthor && String(moment.userId) !== String(userId)) {
      const friendService = require('../services/friendService');
      const rel = await friendService.getRelationshipState(userId, moment.userId);
      if (rel.status !== 'ACCEPTED') {
        return res.status(403).json({
          success: false,
          code: rel.status === 'BLOCKED' ? 'BLOCKED_BY_USER' : 'FRIENDSHIP_REQUIRED',
          relationStatus: rel.status,
          error:
            rel.status === 'BLOCKED'
              ? 'Không thể trả lời vì kết nối đang bị chặn.'
              : 'Bạn cần kết bạn với người đăng trước khi trả lời và nhắn tin.',
        });
      }
    }

    let userName = String(req.body?.userName || '').trim();
    if (!userName && userId && userId !== 'anonymous') {
      const user = await User.findById(userId).lean().catch(() => null);
      userName = user?.fullName || 'Người thân';
    }
    if (!userName) userName = 'Người thân';

    const reply = {
      id: crypto.randomUUID(),
      userId,
      userName,
      message: message.slice(0, 300),
      createdAt: new Date(),
    };

    moment.replies.push(reply);
    if (moment.replies.length > 50) {
      moment.replies = moment.replies.slice(-50);
    }
    await moment.save();

    const io = getIoFromReq(req);
    if (io) {
      io.emit('moment:replied', {
        momentId: String(moment._id),
        reply,
        replies: moment.replies,
      });
    }

    // Bridge Locket Story Reply -> real 1-1 DIRECT ChatRoom (or Family Room if replying to own moment)
    let chatRoomId = null;
    let chatMessage = null;
    if (isRealReplier && isRealAuthor) {
      try {
        const room =
          moment.userId !== userId
            ? await chatService.getOrCreateDirectRoom(userId, moment.userId)
            : await chatService.getOrCreateFamilyRoom(userId);
        chatRoomId = String(room._id);
        chatMessage = await chatService.createMessage(
          chatRoomId,
          userId,
          'MOMENT_REPLY',
          reply.message,
          {
            momentId: String(moment._id),
            momentPhotoUrl: moment.photoUrl || null,
            momentCaption: moment.caption || '',
            momentAuthorId: String(moment.userId),
            momentAuthorName: moment.authorName || 'Người thân',
            momentType: moment.momentType || 'NORMAL_SAFE',
          },
        );
        await chatService.broadcastMessage(io, chatRoomId, chatMessage);
      } catch (chatErr) {
        console.warn('[momentController.replyMoment] Could not mirror reply to chat:', chatErr.message);
      }
    }

    return res.status(201).json({
      success: true,
      data: moment,
      reply,
      chatRoomId,
      chatMessage,
    });
  } catch (err) {
    console.error('[momentController.replyMoment] Error:', err);
    return res.status(500).json({ success: false, error: 'Lỗi gửi lời nhắn' });
  }
};

exports.deleteMoment = async (req, res) => {
  try {
    const { id } = req.params;
    const requesterId = String(req.user?.id || '').trim();
    if (!requesterId && !req.adminUser) {
      return res.status(401).json({ success: false, code: 'USER_JWT_REQUIRED', error: 'Vui lòng đăng nhập để xóa khoảnh khắc.' });
    }
    const moment = await SafeMoment.findById(id);
    if (!moment) {
      return res.status(404).json({ success: false, error: 'Không tìm thấy khoảnh khắc Locket' });
    }
    if (!req.adminUser && String(moment.userId || '') !== requesterId) {
      return res.status(403).json({ success: false, error: 'Chỉ chủ khoảnh khắc mới có quyền xóa' });
    }
    await SafeMoment.deleteOne({ _id: id });
    return res.json({ success: true, deletedId: id });
  } catch (err) {
    console.error('[momentController.deleteMoment] Error:', err);
    return res.status(500).json({ success: false, error: 'Lỗi xóa khoảnh khắc' });
  }
};
