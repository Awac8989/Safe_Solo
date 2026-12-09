const fs = require('fs');
const path = require('path');
const multer = require('multer');
const chatService = require('../services/chatService');
const storageService = require('../services/storageService');
const { fetchLinkPreview } = require('../services/linkPreviewService');
const User = require('../models/User');

const voiceUploadDir = path.join(__dirname, '../../uploads/voices');
const imageUploadDir = path.join(__dirname, '../../uploads/chat-images');
const videoUploadDir = path.join(__dirname, '../../uploads/chat-videos');
for (const dir of [voiceUploadDir, imageUploadDir, videoUploadDir]) {
  if (!fs.existsSync(dir)) {
    fs.mkdirSync(dir, { recursive: true });
  }
}

function getIoFromReq(req) {
  try {
    return req.app.get('io') || require('../sockets/socketServer').getIo();
  } catch (_) {
    return null;
  }
}

const crypto = require('crypto');
const { validateUploadedFileMagic, removeFileQuietly } = require('../lib/fileMagicValidator');

// Configure multer for voice uploads
const ALLOWED_VOICE_EXTS = new Set(['.mp3', '.wav', '.m4a', '.aac', '.ogg', '.webm']);
const voiceStorage = multer.diskStorage({
  destination: (req, file, cb) => {
    if (!fs.existsSync(voiceUploadDir)) {
      fs.mkdirSync(voiceUploadDir, { recursive: true });
    }
    cb(null, voiceUploadDir);
  },
  filename: (req, file, cb) => {
    const ext = path.extname(file.originalname || '').toLowerCase();
    const safeExt = ALLOWED_VOICE_EXTS.has(ext) ? ext : '.m4a';
    cb(null, `voice-${crypto.randomUUID()}${safeExt}`);
  },
});

const voiceFileFilter = (req, file, cb) => {
  const allowedTypes = new Set([
    'audio/mpeg',
    'audio/mp3',
    'audio/wav',
    'audio/x-wav',
    'audio/m4a',
    'audio/x-m4a',
    'audio/mp4',
    'audio/aac',
    'audio/ogg',
    'audio/webm',
    'application/octet-stream',
  ]);
  const ext = path.extname(file.originalname || '').toLowerCase();
  const mime = String(file.mimetype || '').toLowerCase();

  if (ALLOWED_VOICE_EXTS.has(ext) && (!mime || allowedTypes.has(mime))) {
    cb(null, true);
  } else {
    cb(new Error('Invalid file type. Only MP3, WAV, M4A, AAC, OGG, WEBM audio files are allowed.'), false);
  }
};

const uploadVoiceMulter = multer({
  storage: voiceStorage,
  fileFilter: voiceFileFilter,
  limits: {
    fileSize: 8 * 1024 * 1024, // 8MB limit
  },
});

// Configure multer for chat image uploads
const ALLOWED_IMAGE_EXTS = new Set(['.jpg', '.jpeg', '.png', '.webp', '.gif', '.heic']);
const imageStorage = multer.diskStorage({
  destination: (req, file, cb) => {
    if (!fs.existsSync(imageUploadDir)) {
      fs.mkdirSync(imageUploadDir, { recursive: true });
    }
    cb(null, imageUploadDir);
  },
  filename: (req, file, cb) => {
    const ext = path.extname(file.originalname || '').toLowerCase();
    const safeExt = ALLOWED_IMAGE_EXTS.has(ext) ? ext : '.jpg';
    cb(null, `img-${crypto.randomUUID()}${safeExt}`);
  },
});

const imageFileFilter = (req, file, cb) => {
  const ext = path.extname(file.originalname || '').toLowerCase();
  const mime = String(file.mimetype || '').toLowerCase();
  if (ext === '.svg' || ext === '.html' || mime.includes('svg') || mime.includes('html')) {
    return cb(new Error('Invalid file type. SVG/HTML files are forbidden.'), false);
  }
  if (ALLOWED_IMAGE_EXTS.has(ext) && (!mime || mime.startsWith('image/') || mime === 'application/octet-stream')) {
    cb(null, true);
  } else {
    cb(new Error('Invalid file type. Only image files are allowed.'), false);
  }
};

const uploadImageMulter = multer({
  storage: imageStorage,
  fileFilter: imageFileFilter,
  limits: {
    fileSize: 10 * 1024 * 1024, // 10MB limit
  },
});

const ALLOWED_VIDEO_EXTS = new Set(['.mp4', '.mov', '.m4v', '.webm', '.3gp']);
const videoStorage = multer.diskStorage({
  destination: (req, file, cb) => {
    if (!fs.existsSync(videoUploadDir)) {
      fs.mkdirSync(videoUploadDir, { recursive: true });
    }
    cb(null, videoUploadDir);
  },
  filename: (req, file, cb) => {
    const ext = path.extname(file.originalname || '').toLowerCase();
    const safeExt = ALLOWED_VIDEO_EXTS.has(ext) ? ext : '.mp4';
    cb(null, `vid-${crypto.randomUUID()}${safeExt}`);
  },
});

const videoFileFilter = (req, file, cb) => {
  const ext = path.extname(file.originalname || '').toLowerCase();
  const mime = String(file.mimetype || '').toLowerCase();
  if (
    ALLOWED_VIDEO_EXTS.has(ext) &&
    (!mime || mime.startsWith('video/') || mime === 'application/octet-stream')
  ) {
    cb(null, true);
  } else {
    cb(new Error('Chỉ hỗ trợ tệp video MP4, MOV, M4V, WEBM, 3GP (tối đa 30MB).'), false);
  }
};

const uploadVideoMulter = multer({
  storage: videoStorage,
  fileFilter: videoFileFilter,
  limits: {
    fileSize: 30 * 1024 * 1024, // 30MB limit
  },
});

class ChatController {
  // @desc    Send message to chat room
  // @route   POST /api/chat/:roomId/messages
  // @access  Private
  async sendMessage(req, res, next) {
    try {
      const { roomId } = req.params;
      const userId = req.user.id;
      const { messageType, content, metadata, replyToMessageId } = req.body;

      await chatService.checkUserAccessToRoom(userId, roomId);
      const message = await chatService.createMessage(
        roomId,
        userId,
        messageType,
        content || '',
        metadata || null,
        { replyToMessageId: replyToMessageId || null },
      );

      // If user sent a SAFE_CHECKIN or FAMILY_STATUS_PULSE / MEDICATION_TAKEN card, extend Dead-Man countdown!
      const cardType = String(metadata?.cardType || '').toUpperCase();
      if (
        messageType === 'SAFETY_CARD' &&
        ['SAFE_CHECKIN', 'FAMILY_STATUS_PULSE', 'MEDICATION_TAKEN'].includes(cardType)
      ) {
        await chatService._extendUserSafetyDeadline(userId);
      }

      const io = getIoFromReq(req);
      await chatService.broadcastMessage(io, roomId, message);

      res.status(201).json({
        success: true,
        data: { message },
      });
    } catch (error) {
      next(error);
    }
  }

  // @desc    Upload image message to chat room
  // @route   POST /api/chat/:roomId/upload-image
  // @access  Private
  async uploadImage(req, res, next) {
    try {
      const { roomId } = req.params;
      const userId = req.user.id;

      await chatService.checkUserAccessToRoom(userId, roomId);

      uploadImageMulter.single('image')(req, res, async (err) => {
        if (err) {
          if (err instanceof multer.MulterError && err.code === 'LIMIT_FILE_SIZE') {
            return res.status(400).json({
              success: false,
              error: 'Image too large. Maximum size is 10MB.',
            });
          }
          return res.status(400).json({
            success: false,
            error: err.message,
          });
        }

        if (!req.file) {
          return res.status(400).json({
            success: false,
            error: 'No image file provided',
          });
        }

        try {
          const magic = await validateUploadedFileMagic(req.file.path, ['image']);
          if (!magic.ok) {
            removeFileQuietly(req.file.path);
            return res.status(400).json({ success: false, code: 'INVALID_IMAGE_FILE', error: 'Tệp ảnh không hợp lệ.' });
          }
          const fileUrl = await storageService.persistUploadedFile(req.file, 'chat-images');
          const caption = String(req.body?.caption || '').trim().slice(0, 300);
          const metadata = caption ? { caption } : null;

          const message = await chatService.createMessage(
            roomId,
            userId,
            'IMAGE',
            fileUrl,
            metadata,
          );

          const io = getIoFromReq(req);
          await chatService.broadcastMessage(io, roomId, message);

          return res.status(201).json({
            success: true,
            data: {
              message,
              fileUrl,
            },
          });
        } catch (innerErr) {
          return next(innerErr);
        }
      });
    } catch (error) {
      next(error);
    }
  }

  // @desc    Upload voice message to chat room
  // @route   POST /api/chat/:roomId/upload-voice
  // @access  Private
  async uploadVoice(req, res, next) {
    try {
      const { roomId } = req.params;
      const userId = req.user.id;

      await chatService.checkUserAccessToRoom(userId, roomId);

      uploadVoiceMulter.single('voice')(req, res, async (err) => {
        if (err) {
          if (err instanceof multer.MulterError && err.code === 'LIMIT_FILE_SIZE') {
            return res.status(400).json({
              success: false,
              error: 'File too large. Maximum size is 8MB.',
            });
          }
          return res.status(400).json({
            success: false,
            error: err.message,
          });
        }

        if (!req.file) {
          return res.status(400).json({
            success: false,
            error: 'No voice file provided',
          });
        }

        try {
          const magic = await validateUploadedFileMagic(req.file.path, ['audio']);
          if (!magic.ok) {
            removeFileQuietly(req.file.path);
            return res.status(400).json({ success: false, code: 'INVALID_AUDIO_FILE', error: 'Tệp âm thanh không hợp lệ.' });
          }
          const fileUrl = await storageService.persistUploadedFile(req.file, 'voices');
          const durationSeconds = Number(req.body?.durationSeconds || 0) || null;
          const message = await chatService.createMessage(
            roomId,
            userId,
            'AUDIO',
            fileUrl,
            durationSeconds ? { durationSeconds } : null,
          );

          const io = getIoFromReq(req);
          await chatService.broadcastMessage(io, roomId, message);

          return res.status(201).json({
            success: true,
            data: {
              message,
              fileUrl,
            },
          });
        } catch (innerErr) {
          return next(innerErr);
        }
      });
    } catch (error) {
      next(error);
    }
  }

  // @desc    Get chat room messages (supports cursor pagination & aroundMessageId)
  // @route   GET /api/chat/:roomId/messages
  // @access  Private
  async getMessages(req, res, next) {
    try {
      const { roomId } = req.params;
      const userId = req.user.id;
      const { before, limit, aroundMessageId } = req.query || {};

      const page = await chatService.getMessagesPaginated(userId, roomId, {
        before: before || null,
        limit: limit ? Number(limit) : 60,
        aroundMessageId: aroundMessageId || null,
      });

      res.json({
        success: true,
        data: page,
      });
    } catch (error) {
      next(error);
    }
  }

  // @desc    Mark all messages in a chat room as read by current user
  // @route   POST /api/chat/:roomId/read
  // @access  Private
  async markRoomRead(req, res, next) {
    try {
      const { roomId } = req.params;
      const userId = req.user.id;
      const io = getIoFromReq(req);
      const result = await chatService.markRoomRead(userId, roomId, io);
      if (io && userId) {
        io.to(`user:${userId}`).emit('inbox:read', result);
      }
      res.json({
        success: true,
        data: result,
      });
    } catch (error) {
      next(error);
    }
  }

  // @desc    Get inbox (list of chat rooms with peer info + previews)
  // @route   GET /api/chat/inbox
  // @access  Private
  async getInbox(req, res, next) {
    try {
      const userId = req.user.id;
      const io = getIoFromReq(req);
      const scope = String(req.query?.scope || 'all').trim().toLowerCase();
      const rooms = await chatService.getInbox(userId, io, { scope });
      res.json({
        success: true,
        data: { rooms },
      });
    } catch (error) {
      next(error);
    }
  }

  // @desc    Get chat-able SafeSolo contacts with online status
  // @route   GET /api/chat/contacts
  // @access  Private
  async getContacts(req, res, next) {
    try {
      const userId = req.user.id;
      const io = getIoFromReq(req);
      const includeAdminDirectory = ['1', 'true', 'yes'].includes(
        String(req.query?.includeAdminDirectory || '').trim().toLowerCase(),
      );
      const contacts = await chatService.getChatContacts(userId, io, { includeAdminDirectory });
      res.json({
        success: true,
        data: { contacts },
      });
    } catch (error) {
      next(error);
    }
  }

  // @desc    Get or create 1-1 DIRECT room
  // @route   POST /api/chat/direct-room
  // @access  Private
  async getOrCreateDirectRoom(req, res, next) {
    try {
      const userId = req.user.id;
      let targetUserId = String(req.body?.targetUserId || '').trim();
      const targetPhone = String(req.body?.targetPhone || '').trim();
      const targetEmail = String(req.body?.targetEmail || '').trim().toLowerCase();

      if (!targetUserId && targetPhone) {
        const digits = targetPhone.replace(/\D/g, '');
        const found = await User.findOne({
          $or: [{ phoneNumber: targetPhone }, { phoneNumber: digits }],
        }).lean();
        if (!found) {
          return res.status(404).json({
            success: false,
            error: 'Không tìm thấy tài khoản SafeSolo cho số điện thoại này',
          });
        }
        targetUserId = String(found._id);
      }

      if (!targetUserId && targetEmail) {
        const escaped = targetEmail.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
        const found =
          (await User.findOne({ email: targetEmail }).lean()) ||
          (await User.findOne({ email: new RegExp(`^${escaped}$`, 'i') }).lean());
        if (!found) {
          return res.status(404).json({
            success: false,
            error: 'Không tìm thấy tài khoản SafeSolo cho email này',
          });
        }
        targetUserId = String(found._id);
      }

      if (!targetUserId) {
        return res.status(400).json({
          success: false,
          error: 'Vui lòng cung cấp targetUserId, targetPhone hoặc targetEmail',
        });
      }

      const room = await chatService.getOrCreateDirectRoom(userId, targetUserId);
      const io = getIoFromReq(req);
      const inboxRooms = await chatService.getInbox(userId, io);
      const enriched = inboxRooms.find((r) => String(r._id) === String(room._id)) || room;

      res.json({
        success: true,
        data: { room: enriched },
      });
    } catch (error) {
      next(error);
    }
  }

  // @desc    Get or create synced family group room
  // @route   POST /api/chat/family-room
  // @access  Private
  async getOrCreateFamilyRoom(req, res, next) {
    try {
      const userId = req.user.id;
      const io = getIoFromReq(req);
      const hub = await chatService.getFamilyMessengerHub(userId, io);
      res.json({
        success: true,
        data: {
          room: hub.familyRoom,
          members: hub.members,
          memberCount: hub.memberCount,
          onlineCount: hub.onlineCount,
          peaceScore: hub.peaceScore,
        },
      });
    } catch (error) {
      next(error);
    }
  }

  // @desc    Get Family Messenger Hub (synced family group room + live members + welfare alerts)
  // @route   GET /api/chat/family-hub
  // @access  Private
  async getFamilyHub(req, res, next) {
    try {
      const userId = req.user.id;
      const io = getIoFromReq(req);
      const hub = await chatService.getFamilyMessengerHub(userId, io);
      res.json({
        success: true,
        data: hub,
      });
    } catch (error) {
      next(error);
    }
  }

  // @desc    Respond 1-tap to an interactive Family Safety Card inside chat
  // @route   POST /api/chat/family-card/:messageId/respond
  // @access  Private
  async respondToFamilyCard(req, res, next) {
    try {
      const userId = req.user.id;
      const { messageId } = req.params;
      const io = getIoFromReq(req);
      const result = await chatService.respondToFamilyCard(userId, messageId, req.body || {}, io);
      res.json({
        success: true,
        data: result,
      });
    } catch (error) {
      next(error);
    }
  }

  // ==================== NHÓM 50: SAFEMESSENGER 3.0 NEXT-GEN ====================

  async previewLink(req, res, next) {
    try {
      const url = String(req.body?.url || req.query?.url || '').trim();
      if (!url) {
        return res.status(400).json({ success: false, error: 'Vui lòng cung cấp URL cần xem trước.' });
      }
      const preview = await fetchLinkPreview(url);
      return res.json({ success: true, data: { preview } });
    } catch (error) {
      return next(error);
    }
  }

  async uploadVideo(req, res, next) {
    try {
      const { roomId } = req.params;
      const userId = req.user.id;

      await chatService.checkUserAccessToRoom(userId, roomId);

      uploadVideoMulter.single('video')(req, res, async (err) => {
        if (err) {
          if (err instanceof multer.MulterError && err.code === 'LIMIT_FILE_SIZE') {
            return res.status(400).json({
              success: false,
              error: 'Video quá lớn. Dung lượng tối đa là 30MB.',
            });
          }
          return res.status(400).json({ success: false, error: err.message });
        }
        if (!req.file) {
          return res.status(400).json({ success: false, error: 'Không có tệp video được gửi lên.' });
        }

        try {
          const magic = await validateUploadedFileMagic(req.file.path, ['video']);
          if (!magic.ok) {
            removeFileQuietly(req.file.path);
            return res.status(400).json({ success: false, code: 'INVALID_VIDEO_FILE', error: 'Tệp video không hợp lệ.' });
          }
          const fileUrl = await storageService.persistUploadedFile(req.file, 'chat-videos');
          const caption = String(req.body?.caption || '').trim().slice(0, 300);
          const durationSeconds = Number(req.body?.durationSeconds || 0) || null;
          const metadata = {
            ...(caption ? { caption } : {}),
            ...(durationSeconds ? { durationSeconds } : {}),
            fileSizeBytes: req.file.size || 0,
            mimeType: req.file.mimetype || 'video/mp4',
          };

          const message = await chatService.createMessage(
            roomId,
            userId,
            'VIDEO',
            fileUrl,
            metadata,
          );

          const io = getIoFromReq(req);
          await chatService.broadcastMessage(io, roomId, message);

          return res.status(201).json({
            success: true,
            data: { message, fileUrl },
          });
        } catch (innerErr) {
          return next(innerErr);
        }
      });
    } catch (error) {
      next(error);
    }
  }

  async getRoomStreak(req, res, next) {
    try {
      const data = await chatService.getRoomStreak(req.user.id, req.params.roomId);
      res.json({ success: true, data });
    } catch (error) {
      next(error);
    }
  }

  async restoreRoomStreak(req, res, next) {
    try {
      const io = getIoFromReq(req);
      const data = await chatService.restoreRoomStreak(req.user.id, req.params.roomId, io);
      res.json({ success: true, data });
    } catch (error) {
      next(error);
    }
  }

  async getRoomHistorySummary(req, res, next) {
    try {
      const data = await chatService.getRoomHistorySummary(req.user.id, req.params.roomId);
      res.json({ success: true, data });
    } catch (error) {
      next(error);
    }
  }

  async getRoomMediaVault(req, res, next) {
    try {
      const tab = req.query?.tab || 'MEDIA';
      const data = await chatService.getRoomMediaVault(req.user.id, req.params.roomId, tab);
      res.json({ success: true, data });
    } catch (error) {
      next(error);
    }
  }

  async searchRoomMessages(req, res, next) {
    try {
      const data = await chatService.searchRoomMessages(req.user.id, req.params.roomId, {
        q: req.query?.q || '',
        date: req.query?.date || '',
      });
      res.json({ success: true, data });
    } catch (error) {
      next(error);
    }
  }

  async toggleMessageReaction(req, res, next) {
    try {
      const io = getIoFromReq(req);
      const data = await chatService.toggleMessageReaction(
        req.user.id,
        req.params.roomId,
        req.params.messageId,
        req.body?.emoji,
        io,
      );
      res.json({ success: true, data });
    } catch (error) {
      next(error);
    }
  }

  async togglePinMessage(req, res, next) {
    try {
      const io = getIoFromReq(req);
      const data = await chatService.togglePinMessage(
        req.user.id,
        req.params.roomId,
        req.params.messageId,
        io,
      );
      res.json({ success: true, data });
    } catch (error) {
      next(error);
    }
  }

  async editMessage(req, res, next) {
    try {
      const io = getIoFromReq(req);
      const data = await chatService.editMessage(
        req.user.id,
        req.params.roomId,
        req.params.messageId,
        req.body?.content,
        io,
      );
      res.json({ success: true, data });
    } catch (error) {
      next(error);
    }
  }

  async deleteMessage(req, res, next) {
    try {
      const io = getIoFromReq(req);
      const data = await chatService.deleteMessage(
        req.user.id,
        req.params.roomId,
        req.params.messageId,
        io,
      );
      res.json({ success: true, data });
    } catch (error) {
      next(error);
    }
  }

  async updateRoomTheme(req, res, next) {
    try {
      const io = getIoFromReq(req);
      const data = await chatService.updateRoomTheme(
        req.user.id,
        req.params.roomId,
        req.body?.themeId,
        io,
      );
      res.json({ success: true, data });
    } catch (error) {
      next(error);
    }
  }

  async getActiveNotes(req, res, next) {
    try {
      const notes = await chatService.getActiveNotes(req.user.id);
      res.json({ success: true, data: { notes } });
    } catch (error) {
      next(error);
    }
  }

  async upsertActiveNote(req, res, next) {
    try {
      const io = getIoFromReq(req);
      const note = await chatService.upsertActiveNote(req.user.id, req.body || {}, io);
      res.status(201).json({ success: true, data: { note } });
    } catch (error) {
      next(error);
    }
  }

  async deleteActiveNote(req, res, next) {
    try {
      const io = getIoFromReq(req);
      const result = await chatService.deleteActiveNote(req.user.id, io);
      res.json({ success: true, data: result });
    } catch (error) {
      next(error);
    }
  }
}

module.exports = new ChatController();
