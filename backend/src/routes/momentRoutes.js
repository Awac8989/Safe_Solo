const express = require('express');
const router = express.Router();
const crypto = require('crypto');
const multer = require('multer');
const path = require('path');
const fs = require('fs');
const momentController = require('../controllers/momentController');
const apiKeyAuth = require('../middleware/apiKeyAuth');
const auth = require('../middleware/auth');

const uploadDir = path.join(__dirname, '../../uploads');
if (!fs.existsSync(uploadDir)) {
  fs.mkdirSync(uploadDir, { recursive: true });
}

const ALLOWED_MOMENT_EXTS = new Set(['.jpg', '.jpeg', '.png', '.webp', '.gif', '.heic']);
const storage = multer.diskStorage({
  destination: function (req, file, cb) {
    cb(null, uploadDir);
  },
  filename: function (req, file, cb) {
    const ext = path.extname(file.originalname || '').toLowerCase();
    const safeExt = ALLOWED_MOMENT_EXTS.has(ext) ? ext : '.jpg';
    cb(null, `moment-${crypto.randomUUID()}${safeExt}`);
  },
});
const upload = multer({
  storage,
  limits: { fileSize: 10 * 1024 * 1024 },
  fileFilter: (_req, file, cb) => {
    const ext = path.extname(file.originalname || '').toLowerCase();
    const mime = String(file.mimetype || '').toLowerCase();
    if (ext === '.svg' || ext === '.html' || mime.includes('svg') || mime.includes('html')) {
      return cb(new Error('Định dạng tệp ảnh không được phép.'), false);
    }
    if (ALLOWED_MOMENT_EXTS.has(ext) && (!mime || mime.startsWith('image/') || mime === 'application/octet-stream')) {
      return cb(null, true);
    }
    return cb(new Error('Chỉ hỗ trợ ảnh JPG, PNG, WEBP, GIF, HEIC (tối đa 10MB).'), false);
  },
});

router.use(apiKeyAuth);
router.use(auth);
router.post('/', upload.single('photo'), momentController.createMoment);
router.get('/', momentController.getMoments);
router.post('/:id/react', momentController.reactMoment);
router.post('/:id/reply', momentController.replyMoment);
router.delete('/:id', momentController.deleteMoment);

module.exports = router;
