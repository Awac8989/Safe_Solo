const fs = require('fs');
const path = require('path');
const multer = require('multer');
const socialService = require('../services/socialService');
const linkPreviewService = require('../services/linkPreviewService');
const storageService = require('../services/storageService');

const socialMediaDir = path.join(__dirname, '../../uploads/social-media');
if (!fs.existsSync(socialMediaDir)) {
  fs.mkdirSync(socialMediaDir, { recursive: true });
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

const ALLOWED_MEDIA_EXTS = new Set([
  '.jpg', '.jpeg', '.png', '.webp', '.gif', '.heic',
  '.mp4', '.mov', '.webm', '.mkv',
  '.mp3', '.m4a', '.wav', '.aac', '.ogg',
]);

const mediaStorage = multer.diskStorage({
  destination: (req, file, cb) => {
    if (!fs.existsSync(socialMediaDir)) {
      fs.mkdirSync(socialMediaDir, { recursive: true });
    }
    cb(null, socialMediaDir);
  },
  filename: (req, file, cb) => {
    const ext = path.extname(file.originalname || '').toLowerCase();
    const safeExt = ALLOWED_MEDIA_EXTS.has(ext) ? ext : '.jpg';
    cb(null, `social-${crypto.randomUUID()}${safeExt}`);
  },
});

function inferMediaKind(file) {
  const mime = String(file.mimetype || '').toLowerCase();
  const ext = path.extname(file.originalname || '').toLowerCase();
  if (mime.startsWith('video/') || ['.mp4', '.mov', '.webm', '.mkv'].includes(ext)) {
    return 'VIDEO';
  }
  if (mime.startsWith('audio/') || ['.mp3', '.m4a', '.wav', '.aac', '.ogg'].includes(ext)) {
    return 'AUDIO';
  }
  return 'IMAGE';
}

const uploadSocialMediaMulter = multer({
  storage: mediaStorage,
  fileFilter: (req, file, cb) => {
    const mime = String(file.mimetype || '').toLowerCase();
    const ext = path.extname(file.originalname || '').toLowerCase();
    if (ext === '.svg' || ext === '.html' || mime.includes('svg') || mime.includes('html')) {
      return cb(new Error('Định dạng tệp bị cấm vì lý do bảo mật.'), false);
    }
    if (
      ALLOWED_MEDIA_EXTS.has(ext) &&
      (!mime ||
        mime.startsWith('image/') ||
        mime.startsWith('video/') ||
        mime.startsWith('audio/') ||
        mime === 'application/octet-stream')
    ) {
      return cb(null, true);
    }
    return cb(new Error('Định dạng tệp không được hỗ trợ. Chỉ hỗ trợ ảnh, video (MP4/MOV/WEBM) và âm thanh (MP3/M4A/WAV/AAC).'), false);
  },
  limits: {
    fileSize: 30 * 1024 * 1024, // 30MB max per media file
    files: 4,
  },
});

class SocialController {
  async listFeed(req, res, next) {
    try {
      const userId = req.user.id;
      const { scope, category, bookmarked, q, cursor, limit } = req.query;
      const data = await socialService.listFeed(userId, {
        scope: scope || 'FRIENDS',
        category: category || '',
        bookmarkedOnly: String(bookmarked || '').toLowerCase() === 'true',
        q: q || '',
        cursor: cursor || '',
        limit: Number(limit || 20),
      });
      res.json({ success: true, data });
    } catch (err) {
      next(err);
    }
  }

  async createPost(req, res, next) {
    try {
      const userId = req.user.id;
      const io = getIoFromReq(req);
      const post = await socialService.createPost(userId, req.body || {}, io);
      res.status(201).json({ success: true, data: { post } });
    } catch (err) {
      next(err);
    }
  }

  async uploadMedia(req, res, next) {
    uploadSocialMediaMulter.array('media', 4)(req, res, async (err) => {
      if (err) {
        if (err instanceof multer.MulterError && err.code === 'LIMIT_FILE_SIZE') {
          return res.status(400).json({
            success: false,
            error: 'Tệp quá lớn. Dung lượng tối đa là 30MB mỗi tệp.',
          });
        }
        return res.status(400).json({
          success: false,
          error: err.message || 'Lỗi tải tệp lên.',
        });
      }

      const files = Array.isArray(req.files) ? req.files : (req.file ? [req.file] : []);
      if (!files.length) {
        return res.status(400).json({
          success: false,
          error: 'Vui lòng chọn ít nhất một tệp ảnh, video hoặc âm thanh.',
        });
      }

      try {
        for (const file of files) {
          const magic = await validateUploadedFileMagic(file.path, ['image', 'video', 'audio']);
          if (!magic.ok) {
            for (const f of files) removeFileQuietly(f.path);
            return res.status(400).json({
              success: false,
              code: 'INVALID_MEDIA_FILE',
              error: 'Tệp đa phương tiện không đúng định dạng hợp lệ.',
            });
          }
        }
        const uploaded = [];
        for (const file of files) {
          const url = await storageService.persistUploadedFile(file, 'social-media');
          uploaded.push({
            type: inferMediaKind(file),
            url,
            mimeType: file.mimetype || '',
            sizeBytes: Number(file.size || 0),
            durationSec: Number(req.body?.durationSec || 0) || 0,
          });
        }
        return res.status(201).json({
          success: true,
          data: {
            media: uploaded,
            url: uploaded[0]?.url || null,
          },
        });
      } catch (innerErr) {
        return next(innerErr);
      }
    });
  }

  async linkPreview(req, res, next) {
    try {
      const url = String(req.body?.url || req.query?.url || '').trim();
      if (!url) {
        return res.status(400).json({
          success: false,
          error: 'Vui lòng cung cấp đường dẫn URL.',
        });
      }
      const preview = await linkPreviewService.fetchLinkPreview(url);
      return res.json({ success: true, data: { preview } });
    } catch (err) {
      return next(err);
    }
  }

  async toggleReaction(req, res, next) {
    try {
      const userId = req.user.id;
      const { postId } = req.params;
      const type = req.body?.type || 'HEART';
      const io = getIoFromReq(req);
      const post = await socialService.toggleReaction(userId, postId, type, io);
      res.json({ success: true, data: { post } });
    } catch (err) {
      next(err);
    }
  }

  async addComment(req, res, next) {
    try {
      const userId = req.user.id;
      const { postId } = req.params;
      const content = req.body?.content || '';
      const io = getIoFromReq(req);
      const data = await socialService.addComment(userId, postId, content, io);
      res.status(201).json({ success: true, data });
    } catch (err) {
      next(err);
    }
  }

  async toggleBookmark(req, res, next) {
    try {
      const userId = req.user.id;
      const { postId } = req.params;
      const post = await socialService.toggleBookmark(userId, postId);
      res.json({ success: true, data: { post } });
    } catch (err) {
      next(err);
    }
  }

  async deletePost(req, res, next) {
    try {
      const userId = req.user.id;
      const { postId } = req.params;
      const io = getIoFromReq(req);
      const data = await socialService.deletePost(userId, postId, io);
      res.json({ success: true, data });
    } catch (err) {
      next(err);
    }
  }

  async reportPost(req, res, next) {
    try {
      const userId = req.user.id;
      const { postId } = req.params;
      const reason = req.body?.reason || 'Nội dung không phù hợp';
      const data = await socialService.reportPost(userId, postId, reason);
      res.json({ success: true, data });
    } catch (err) {
      next(err);
    }
  }

  async votePoll(req, res, next) {
    try {
      const userId = req.user.id;
      const { postId } = req.params;
      const optionId = req.body?.optionId || '';
      const io = getIoFromReq(req);
      const post = await socialService.votePoll(userId, postId, optionId, io);
      res.json({ success: true, data: { post } });
    } catch (err) {
      next(err);
    }
  }

  async toggleEventRsvp(req, res, next) {
    try {
      const userId = req.user.id;
      const { postId } = req.params;
      const status = req.body?.status || 'GOING';
      const io = getIoFromReq(req);
      const post = await socialService.toggleEventRsvp(userId, postId, status, io);
      res.json({ success: true, data: { post } });
    } catch (err) {
      next(err);
    }
  }

  async repostPost(req, res, next) {
    try {
      const userId = req.user.id;
      const { postId } = req.params;
      const io = getIoFromReq(req);
      const post = await socialService.repostPost(
        userId,
        postId,
        {
          comment: req.body?.comment || '',
          visibility: req.body?.visibility || 'FRIENDS',
        },
        io,
      );
      res.status(201).json({ success: true, data: { post } });
    } catch (err) {
      next(err);
    }
  }
}

module.exports = new SocialController();
