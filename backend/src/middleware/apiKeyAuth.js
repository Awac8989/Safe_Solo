const crypto = require('crypto');

// Simulated valid API keys in production this would be in DB or ENV
const VALID_API_KEYS = new Set([
  process.env.PUBLIC_API_KEY || 'default-public-api-key-123',
  'android-app-key-abc',
  'ios-app-key-xyz'
]);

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
      error: 'API Key is missing. Access denied.'
    });
  }

  if (!VALID_API_KEYS.has(apiKey)) {
    return res.status(403).json({
      success: false,
      error: 'Invalid API Key.'
    });
  }

  next();
};

module.exports = requireApiKey;
