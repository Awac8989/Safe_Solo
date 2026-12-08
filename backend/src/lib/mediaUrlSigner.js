const crypto = require('crypto');
const path = require('path');
const jwt = require('jsonwebtoken');
const { getMediaSignSecret, getJwtSecret } = require('../config/securityEnv');

const PRIVATE_UPLOAD_PREFIXES = [
  'kyc/',
  'voices/',
  'chat-images/',
  'chat-videos/',
  'evidence/',
  'blackbox/',
  'wounds/',
  'accidents/',
];

const BLOCKED_ACTIVE_EXTENSIONS = new Set([
  '.svg',
  '.svgz',
  '.html',
  '.htm',
  '.xhtml',
  '.js',
  '.mjs',
  '.cjs',
  '.xml',
]);

function normalizeUploadRelPath(urlOrRelPath) {
  let clean = String(urlOrRelPath || '').trim();
  const qIdx = clean.indexOf('?');
  if (qIdx >= 0) clean = clean.slice(0, qIdx);
  clean = clean.replace(/\\/g, '/').replace(/^\/+/, '');
  if (clean.startsWith('uploads/')) {
    clean = clean.slice('uploads/'.length);
  }
  return clean;
}

function isPrivateUploadPath(urlOrRelPath) {
  const rel = normalizeUploadRelPath(urlOrRelPath).toLowerCase();
  return PRIVATE_UPLOAD_PREFIXES.some((prefix) => rel.startsWith(prefix));
}

function computeSignature(relPath, expUnix) {
  return crypto
    .createHmac('sha256', getMediaSignSecret())
    .update(`${relPath}:${expUnix}`)
    .digest('hex');
}

function signMediaPath(urlOrRelPath, ttlSeconds = 900) {
  if (!urlOrRelPath) return urlOrRelPath;
  const raw = String(urlOrRelPath).trim();
  if (/^https?:\/\//i.test(raw)) {
    return raw;
  }
  const relPath = normalizeUploadRelPath(raw);
  if (!relPath) return raw;
  const exp = Math.floor(Date.now() / 1000) + Number(ttlSeconds || 900);
  const sig = computeSignature(relPath, exp);
  return `/uploads/${relPath}?exp=${exp}&sig=${sig}`;
}

function verifySignedMediaRequest(req) {
  const relPath = normalizeUploadRelPath(req.path || req.originalUrl || '');
  const expRaw = String(req.query?.exp || '').trim();
  const sigRaw = String(req.query?.sig || '').trim();
  if (!relPath || !expRaw || !sigRaw) {
    return { ok: false, reason: 'MISSING_SIGNATURE_PARAMS' };
  }
  const exp = Number(expRaw);
  if (!Number.isFinite(exp) || exp < Math.floor(Date.now() / 1000)) {
    return { ok: false, reason: 'EXPIRED_SIGNATURE' };
  }
  if (!/^[a-f0-9]{64}$/i.test(sigRaw)) {
    return { ok: false, reason: 'MALFORMED_SIGNATURE' };
  }
  const expected = computeSignature(relPath, exp);
  const a = Buffer.from(sigRaw.toLowerCase(), 'hex');
  const b = Buffer.from(expected, 'hex');
  if (a.length !== b.length || !crypto.timingSafeEqual(a, b)) {
    return { ok: false, reason: 'INVALID_SIGNATURE' };
  }
  return { ok: true, relPath };
}

function createUploadAuthMiddleware() {
  return (req, res, next) => {
    // Hardening headers on every served upload to block MIME sniffing & active script execution
    res.setHeader('X-Content-Type-Options', 'nosniff');
    res.setHeader('Content-Security-Policy', "default-src 'none'; sandbox");

    const rawPath = String(req.path || '');
    if (rawPath.includes('..') || rawPath.includes('\0')) {
      return res.status(403).json({
        success: false,
        code: 'FORBIDDEN_MEDIA_PATH',
        error: 'Đường dẫn tệp không hợp lệ.',
      });
    }

    const ext = path.extname(rawPath.split('?')[0]).toLowerCase();
    if (BLOCKED_ACTIVE_EXTENSIONS.has(ext)) {
      return res.status(403).json({
        success: false,
        code: 'FORBIDDEN_MEDIA_EXTENSION',
        error: 'Định dạng tệp bị chặn vì lý do bảo mật.',
      });
    }

    const relPath = normalizeUploadRelPath(rawPath);
    if (!isPrivateUploadPath(relPath)) {
      return next();
    }

    // 1. Short-lived HMAC Signed URL (?exp=&sig=)
    if (req.query?.exp !== undefined || req.query?.sig !== undefined) {
      const check = verifySignedMediaRequest(req);
      if (check.ok) {
        return next();
      }
      return res.status(403).json({
        success: false,
        code: 'INVALID_OR_EXPIRED_MEDIA_SIGNATURE',
        error: 'Liên kết tệp riêng tư không hợp lệ hoặc đã hết hạn.',
      });
    }

    // 2. Authorization: Bearer JWT
    const authHeader = String(req.headers?.authorization || '');
    const bearer = authHeader.startsWith('Bearer ') ? authHeader.slice(7).trim() : null;
    if (bearer) {
      try {
        const decoded = jwt.verify(bearer, getJwtSecret());
        const isKycDir = relPath.toLowerCase().startsWith('kyc/');
        if (isKycDir) {
          if (decoded?.tokenType === 'admin_toc') {
            return next();
          }
          return res.status(403).json({
            success: false,
            code: 'KYC_MEDIA_ADMIN_OR_SIGNED_REQUIRED',
            error: 'Ảnh KYC yêu cầu quyền Quản trị viên TOC hoặc liên kết ký HMAC hợp lệ.',
          });
        }
        if (decoded?.id) {
          return next();
        }
      } catch (_) {
        return res.status(401).json({
          success: false,
          code: 'INVALID_MEDIA_TOKEN',
          error: 'Phiên xác thực tệp không hợp lệ.',
        });
      }
    }

    return res.status(401).json({
      success: false,
      code: 'PRIVATE_MEDIA_AUTH_REQUIRED',
      error: 'Tệp riêng tư yêu cầu xác thực JWT hoặc liên kết ký HMAC.',
    });
  };
}

module.exports = {
  PRIVATE_UPLOAD_PREFIXES,
  BLOCKED_ACTIVE_EXTENSIONS,
  normalizeUploadRelPath,
  isPrivateUploadPath,
  signMediaPath,
  verifySignedMediaRequest,
  createUploadAuthMiddleware,
};
