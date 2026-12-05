const fs = require('fs');
const path = require('path');
const multer = require('multer');
const chatService = require('../services/chatService');
const storageService = require('../services/storageService');
const User = require('../models/User');

const voiceUploadDir = path.join(__dirname, '../../uploads/voices');
const imageUploadDir = path.join(__dirname, '../../uploads/chat-images');
for (const dir of [voiceUploadDir, imageUploadDir]) {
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

// Configure multer for voice uploads
const voiceStorage = multer.diskStorage({
  destination: (req, file, cb) => {
    if (!fs.existsSync(voiceUploadDir)) {
      fs.mkdirSync(voiceUploadDir, { recursive: true });
    }
    cb(null, voiceUploadDir);
  },
  filename: (req, file, cb) => {
    const uniqueSuffix = Date.now() + '-' + Math.round(Math.random() * 1e9);
    const ext = path.extname(file.originalname || '').toLowerCase() || '.m4a';
    cb(null, `voice-${uniqueSuffix}${ext}`);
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
  const allowedExtensions = new Set(['.mp3', '.wav', '.m4a', '.aac', '.ogg', '.webm']);
  const ext = path.extname(file.originalname || '').toLowerCase();

  if (allowedTypes.has(file.mimetype) || allowedExtensions.has(ext)) {
    cb(null, true);
  } else {
    cb(new Error('Invalid file type. Only MP3, WAV, M4A, AAC, OGG files are allowed.'), false);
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
const imageStorage = multer.diskStorage({
  destination: (req, file, cb) => {
    if (!fs.existsSync(imageUploadDir)) {
      fs.mkdirSync(imageUploadDir, { recursive: true });
    }
    cb(null, imageUploadDir);
  },
  filename: (req, file, cb) => {
    const uniqueSuffix = Date.now() + '-' + Math.round(Math.random() * 1e9);
    const ext = path.extname(file.originalname || '').toLowerCase() || '.jpg';
    cb(null, `img-${uniqueSuffix}${ext}`);
  },
});

const imageFileFilter = (req, file, cb) => {
  const allowedExtensions = new Set(['.jpg', '.jpeg', '.png', '.webp', '.gif', '.heic']);
  const ext = path.extname(file.originalname || '').toLowerCase();
  if ((file.mimetype && file.mimetype.startsWith('image/')) || allowedExtensions.has(ext) || file.mimetype === 'application/octet-stream') {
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

class ChatController {
  // @desc    Send message to chat room
  // @route   POST /api/chat/:roomId/messages
  // @access  Private
  async sendMessage(req, res, next) {
    try {
      const { roomId } = req.params;
      const userId = req.user.id;
      const { messageType, content, metadata } = req.body;

      await chatService.checkUserAccessToRoom(userId, roomId);
      const message = await chatService.createMessage(
        roomId,
        userId,
        messageType,
        content || '',
        metadata || null,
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

  // @desc    Get chat room messages
  // @route   GET /api/chat/:roomId/messages
  // @access  Private
  async getMessages(req, res, next) {
    try {
      const { roomId } = req.params;
      const userId = req.user.id;

      await chatService.checkUserAccessToRoom(userId, roomId, { allowReadOnly: true });
      const messages = await chatService.getMessagesByRoomId(roomId);

      res.json({
        success: true,
        data: { messages },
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
      const result = await chatService.markRoomRead(userId, roomId);
      const io = getIoFromReq(req);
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
      const rooms = await chatService.getInbox(userId, io);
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
      const contacts = await chatService.getChatContacts(userId, io);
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

      if (!targetUserId) {
        return res.status(400).json({
          success: false,
          error: 'Vui lòng cung cấp targetUserId hoặc targetPhone',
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
}

module.exports = new ChatController();
