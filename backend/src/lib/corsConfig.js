const DEV_LAN_ORIGIN_RE = /^https?:\/\/(localhost|127\.0\.0\.1|10\.\d{1,3}\.\d{1,3}\.\d{1,3}|192\.168\.\d{1,3}\.\d{1,3}|172\.(?:1[6-9]|2\d|3[01])\.\d{1,3}\.\d{1,3})(?::\d+)?$/i;

function resolveCorsOrigin() {
  const raw = (process.env.CORS_ORIGINS || process.env.CORS_ORIGIN || '*').trim();
  if (!raw || raw === '*') return '*';
  const configured = raw.split(',').map((item) => item.trim()).filter(Boolean);
  if (configured.length === 0) return '*';

  if (process.env.NODE_ENV !== 'production') {
    return (origin, callback) => {
      if (!origin || configured.includes(origin) || DEV_LAN_ORIGIN_RE.test(origin)) {
        return callback(null, true);
      }
      return callback(null, false);
    };
  }

  return configured;
}

module.exports = {
  resolveCorsOrigin,
};
