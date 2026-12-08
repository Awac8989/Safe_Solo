const crypto = require('crypto');

const PUBLIC_QR_NFC_PATHS = [
  '/auth/telegram/webhook',
  '/safetags/public',
  '/emergencies/track/',
  '/emergency/track/',
  '/journeys/track/',
  '/guardians/invite/',
  '/public/documents/verify/',
  '/public/comms/email-ack',
];

function getValidApiKeys(env = process.env) {
  const keys = [
    String(env.PUBLIC_API_KEY || 'default-public-api-key-123').trim(),
    'android-app-key-abc',
    'ios-app-key-xyz',
  ];
  const extra = String(env.EXTRA_API_KEYS || '').trim();
  if (extra) {
    for (const part of extra.split(',')) {
      const clean = part.trim();
      if (clean) keys.push(clean);
    }
  }
  return [...new Set(keys.filter(Boolean))];
}

function timingSafeStringEqual(a, b) {
  const hashA = crypto.createHash('sha256').update(String(a || ''), 'utf8').digest();
  const hashB = crypto.createHash('sha256').update(String(b || ''), 'utf8').digest();
  return crypto.timingSafeEqual(hashA, hashB);
}

function isValidApiKey(candidate, env = process.env) {
  const raw = String(candidate || '').trim();
  if (!raw) return false;
  const validKeys = getValidApiKeys(env);
  let matched = false;
  for (const key of validKeys) {
    if (timingSafeStringEqual(raw, key)) {
      matched = true;
    }
  }
  return matched;
}

const requireApiKey = (req, res, next) => {
  // Cho phép Webhook Telegram chính xác, nút bấm 1 chạm từ Email Gmail (GET /auth/gmail-magic) và các đường dẫn quét mã QR/NFC công khai
  const reqPath = String(req.path || '');
  if (req.method === 'GET' && reqPath === '/auth/gmail-magic') {
    return next();
  }
  if (PUBLIC_QR_NFC_PATHS.some((prefix) => reqPath === prefix || reqPath.startsWith(prefix))) {
    return next();
  }

  const apiKey = req.headers['x-api-key'] || req.query.api_key;

  if (!apiKey) {
    return res.status(401).json({
      success: false,
      error: 'API Key is missing. Access denied.',
    });
  }

  if (!isValidApiKey(apiKey)) {
    return res.status(403).json({
      success: false,
      error: 'Invalid API Key.',
    });
  }

  next();
};

requireApiKey.isValidApiKey = isValidApiKey;
requireApiKey.getValidApiKeys = getValidApiKeys;

module.exports = requireApiKey;
