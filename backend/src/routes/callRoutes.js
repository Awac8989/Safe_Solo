const crypto = require('crypto');
const express = require('express');
const auth = require('../middleware/auth');

const router = express.Router();
router.use(auth);

const VIDEO_QUALITY_PRESETS = {
  SD: {
    code: 'SD',
    label: 'SD 480p (Tiết kiệm 4G)',
    width: 640,
    height: 480,
    fps: 24,
    maxBitrateBps: 900000,
    minBitrateBps: 300000,
    degradationPreference: 'maintain-resolution',
  },
  HD: {
    code: 'HD',
    label: 'HD 720p (Sắc nét)',
    width: 1280,
    height: 720,
    fps: 30,
    maxBitrateBps: 2200000,
    minBitrateBps: 550000,
    degradationPreference: 'maintain-resolution',
  },
  ULTRA: {
    code: 'ULTRA',
    label: 'Full HD 1080p (Siêu nét)',
    width: 1920,
    height: 1080,
    fps: 30,
    maxBitrateBps: 3500000,
    minBitrateBps: 900000,
    degradationPreference: 'maintain-resolution',
  },
};

function buildIceServers(userId = 'safesolo') {
  const iceServers = [
    { urls: 'stun:stun.l.google.com:19302' },
    { urls: 'stun:stun1.l.google.com:19302' },
    { urls: 'stun:stun.cloudflare.com:3478' },
  ];

  const turnUrl = String(process.env.TURN_URL || '').trim();
  const turnSecret = String(process.env.TURN_SECRET || '').trim();
  const turnUser = String(process.env.TURN_USERNAME || '').trim();
  const turnPass = String(process.env.TURN_CREDENTIAL || '').trim();

  if (turnUrl && turnSecret) {
    // Ephemeral RFC-compatible Coturn REST HMAC-SHA1 credentials (12h TTL)
    const ttlSeconds = 12 * 3600;
    const expiry = Math.floor(Date.now() / 1000) + ttlSeconds;
    const cleanId = String(userId || 'user').replace(/[^a-zA-Z0-9_-]/g, '').slice(0, 24) || 'user';
    const username = `${expiry}:${cleanId}`;
    const credential = crypto.createHmac('sha1', turnSecret).update(username).digest('base64');
    const urls = turnUrl
      .split(',')
      .map((u) => u.trim())
      .filter(Boolean);
    iceServers.push({
      urls: urls.length === 1 ? urls[0] : urls,
      username,
      credential,
    });
  } else if (turnUrl && turnUser && turnPass) {
    const urls = turnUrl
      .split(',')
      .map((u) => u.trim())
      .filter(Boolean);
    iceServers.push({
      urls: urls.length === 1 ? urls[0] : urls,
      username: turnUser,
      credential: turnPass,
    });
  }

  return iceServers;
}

router.get('/ice-servers', (req, res) => {
  const userId = req.user?.id || 'safesolo';
  const iceServers = buildIceServers(userId);
  const hasTurn = iceServers.some((s) => {
    const u = Array.isArray(s.urls) ? s.urls.join(',') : String(s.urls || '');
    return u.toLowerCase().includes('turn:');
  });

  res.json({
    success: true,
    data: {
      iceServers,
      hasTurn,
      defaultQuality: 'HD',
      videoPresets: VIDEO_QUALITY_PRESETS,
    },
  });
});

router._internals = {
  buildIceServers,
  VIDEO_QUALITY_PRESETS,
};

module.exports = router;
