const express = require('express');
const communityController = require('../controllers/communityController');
const { validate, communitySchemas } = require('../middleware/validation');
const auth = require('../middleware/auth');

const hazardService = require('../services/hazardService');

const router = express.Router();
router.use((req, res, next) => {
  // Allow ONLY public read-only (GET) emergency, hazard, community impact & hero directory endpoints without mandatory auth
  if (
    req.method === 'GET' &&
    (req.path.startsWith('/disaster-alerts') ||
      req.path.startsWith('/hazards') ||
      req.path === '/impact-summary' ||
      req.path.startsWith('/heroes'))
  ) {
    const header = req.headers.authorization || '';
    if (header.startsWith('Bearer ')) {
      return auth(req, res, next);
    }
    req.user = null;
    return next();
  }

  // All mutations and protected community endpoints require valid JWT authentication
  return auth(req, res, next);
});

router.get('/impact-summary', communityController.getImpactSummary);
router.get('/heroes', communityController.listHeroes);
router.patch('/heroes/duty-status', communityController.updateDutyStatus);
router.patch('/heroes/readiness', communityController.updateHeroReadiness);
router.get('/blocked-heroes', communityController.listBlockedHeroes);
router.post('/heroes/:id/block', communityController.blockHero);
router.delete('/heroes/:id/block', communityController.unblockHero);
router.get('/heroes/:id', communityController.getHeroProfile);
router.post('/heroes/:id/thank-you', validate(communitySchemas.thankYou), communityController.postThankYou);

// Disaster Alerts (Admin Broadcasts: Flooding, Landslides, Emergencies)
router.get('/disaster-alerts/active', async (req, res, next) => {
  try {
    const list = await hazardService.listActiveDisasterAlerts(req.query);
    res.json({ success: true, data: list });
  } catch (err) {
    next(err);
  }
});

// Hazard Bulletin
router.get('/hazards', async (req, res, next) => {
  try {
    const list = await hazardService.listHazards(req.query);
    res.json({ success: true, data: list });
  } catch (err) {
    next(err);
  }
});

router.post('/hazards', async (req, res, next) => {
  try {
    const userId = req.user?.id;
    if (!userId) {
      return res.status(401).json({ success: false, code: 'USER_JWT_REQUIRED', error: 'Vui lòng đăng nhập để báo cáo điểm nguy hiểm.' });
    }
    const report = await hazardService.createHazard(userId, req.body);
    if (report?.deduplicated) {
      return res.status(200).json({
        success: true,
        deduplicated: true,
        mergedIntoId: report.mergedIntoId || report.id || report._id,
        data: report,
      });
    }
    res.status(201).json({ success: true, deduplicated: false, data: report });
  } catch (err) {
    next(err);
  }
});

const crypto = require('crypto');
const multer = require('multer');
const path = require('path');
const fs = require('fs');
const storageService = require('../services/storageService');
const { signMediaPath } = require('../lib/mediaUrlSigner');
const { validateUploadedFileMagic, removeFileQuietly } = require('../lib/fileMagicValidator');

const accidentUploadDir = path.join(__dirname, '../../uploads/accidents');
if (!fs.existsSync(accidentUploadDir)) {
  fs.mkdirSync(accidentUploadDir, { recursive: true });
}

const ALLOWED_ACCIDENT_EXTS = new Set(['.jpg', '.jpeg', '.png', '.webp', '.heic']);
const accidentStorage = multer.diskStorage({
  destination: (_req, _file, cb) => cb(null, accidentUploadDir),
  filename: (_req, file, cb) => {
    const ext = path.extname(file.originalname || '').toLowerCase();
    const safeExt = ALLOWED_ACCIDENT_EXTS.has(ext) ? ext : '.jpg';
    cb(null, `accident-timemark-${crypto.randomUUID()}${safeExt}`);
  },
});
const accidentUpload = multer({
  storage: accidentStorage,
  limits: { fileSize: 10 * 1024 * 1024 },
  fileFilter: (_req, file, cb) => {
    const ext = path.extname(file.originalname || '').toLowerCase();
    const mime = String(file.mimetype || '').toLowerCase();
    if (ext === '.svg' || ext === '.html' || mime.includes('svg') || mime.includes('html')) {
      return cb(new Error('Định dạng ảnh hiện trường không được phép.'), false);
    }
    if (ALLOWED_ACCIDENT_EXTS.has(ext) && (!mime || mime.startsWith('image/') || mime === 'application/octet-stream')) {
      return cb(null, true);
    }
    return cb(new Error('Chỉ hỗ trợ ảnh hiện trường JPG, PNG, WEBP, HEIC.'), false);
  },
});

router.post('/hazards/accident-report', accidentUpload.single('timemark_photo'), async (req, res, next) => {
  try {
    const file = req.file;
    const body = req.body || {};
    let timemarkMeta = null;
    if (body.timemarkMeta) {
      try {
        timemarkMeta = typeof body.timemarkMeta === 'string' ? JSON.parse(body.timemarkMeta) : body.timemarkMeta;
      } catch (_) {}
    }

    const latVal = body.lat !== undefined && body.lat !== '' && !isNaN(Number(body.lat)) ? Number(body.lat) : 0;
    const lngVal = body.lng !== undefined && body.lng !== '' && !isNaN(Number(body.lng)) ? Number(body.lng) : 0;

    if (file) {
      const magic = await validateUploadedFileMagic(file.path, ['image']);
      if (!magic.ok) {
        removeFileQuietly(file.path);
        return res.status(400).json({
          success: false,
          code: 'INVALID_IMAGE_FILE',
          error: 'Ảnh hiện trường không đúng định dạng hình ảnh hợp lệ.',
        });
      }
    }

    const timemarkPhotoUrl = file
      ? await storageService.persistUploadedFile(file, 'accidents')
      : (body.imageUrl || '');

    let reporterLocation = null;
    if (body.reporterLocation) {
      try {
        reporterLocation = typeof body.reporterLocation === 'string'
          ? JSON.parse(body.reporterLocation)
          : body.reporterLocation;
      } catch (_) {}
    } else if (latVal !== 0 || lngVal !== 0) {
      reporterLocation = {
        lat: latVal,
        lng: lngVal,
        accuracyMeters: Number(body.accuracyMeters ?? 25),
        capturedAt: body.capturedAt || new Date().toISOString(),
      };
    }

    const payload = {
      title: body.title || 'Báo cáo tai nạn / cấp cứu hiện trường',
      description: body.description || body.notes || 'Có ca tai nạn / người cần cấp cứu khẩn cấp.',
      category: body.category || 'ACCIDENT',
      lat: latVal,
      lng: lngVal,
      reporterLocation,
      address: body.address || 'Hiện trường tai nạn',
      isAnonymous: body.isAnonymous === 'true' || body.isAnonymous === true,
      severity: body.severity || 'P1_CRITICAL',
      victimCount: body.victimCount || '1 người',
      victimCondition: body.victimCondition || 'Cần hỗ trợ khẩn cấp',
      reportedByPhone: body.reportedByPhone || '',
      timemarkPhotoUrl,
      timemarkMeta: timemarkMeta || {
        timestamp: new Date().toISOString(),
        lat: latVal,
        lng: lngVal,
        address: body.address || 'Hiện trường tai nạn',
      },
    };

    const report = await hazardService.createHazard(req.user.id, payload);

    const reportObj = report.toObject ? report.toObject() : { ...report };
    if (reportObj.timemarkPhotoUrl) {
      reportObj.timemarkPhotoUrl = signMediaPath(reportObj.timemarkPhotoUrl);
    }

    // Nhóm 72: Chỉ gửi thông báo giám sát đến room admin_toc (KHÔNG broadcast community:hazard_created toàn server!)
    const { getIo } = require('../sockets/socketServer');
    const io = getIo();
    if (io) {
      io.to('admin_toc').emit('admin:accident_reported', {
        accident: reportObj,
      });
    }

    res.status(reportObj.deduplicated ? 200 : 201).json({
      success: true,
      deduplicated: Boolean(reportObj.deduplicated),
      data: reportObj,
    });
  } catch (err) {
    next(err);
  }
});

router.post('/hazards/:id/verify', async (req, res, next) => {
  try {
    const userId = req.user?.id;
    if (!userId) {
      return res.status(401).json({ success: false, code: 'USER_JWT_REQUIRED', error: 'Vui lòng đăng nhập để xác nhận báo cáo.' });
    }
    const report = await hazardService.verifyHazard(req.params.id, userId, req.body?.action, {
      isAdmin: req.user?.role === 'admin',
    });
    res.json({ success: true, data: report });
  } catch (err) {
    next(err);
  }
});

router.post('/hazards/:id/confirm', async (req, res, next) => {
  try {
    const userId = req.user?.id;
    if (!userId) {
      return res.status(401).json({ success: false, code: 'USER_JWT_REQUIRED', error: 'Vui lòng đăng nhập để xác nhận báo cáo.' });
    }
    const report = await hazardService.verifyHazard(req.params.id, userId, 'STILL_ACTIVE', {
      isAdmin: req.user?.role === 'admin',
    });
    res.json({ success: true, data: report });
  } catch (err) {
    next(err);
  }
});

router.post('/hazards/:id/resolve', async (req, res, next) => {
  try {
    const userId = req.user?.id;
    if (!userId) {
      return res.status(401).json({ success: false, code: 'USER_JWT_REQUIRED', error: 'Vui lòng đăng nhập để xác nhận an toàn.' });
    }
    const report = await hazardService.verifyHazard(req.params.id, userId, 'RESOLVE', {
      isAdmin: req.user?.role === 'admin',
    });
    res.json({ success: true, data: report });
  } catch (err) {
    next(err);
  }
});

// Safe Moments Story
router.get('/moments', async (req, res, next) => {
  try {
    const moments = await hazardService.listSafeMoments(req.user.id);
    res.json({ success: true, data: moments });
  } catch (err) {
    next(err);
  }
});

router.post('/moments', async (req, res, next) => {
  try {
    const moment = await hazardService.createSafeMoment(req.user.id, req.body);
    res.status(201).json({ success: true, data: moment });
  } catch (err) {
    next(err);
  }
});

module.exports = router;
