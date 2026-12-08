const DEV_LAN_ORIGIN_RE = /^https?:\/\/(localhost|127\.0\.0\.1|10\.\d{1,3}\.\d{1,3}\.\d{1,3}|192\.168\.\d{1,3}\.\d{1,3}|172\.(?:1[6-9]|2\d|3[01])\.\d{1,3}\.\d{1,3})(?::\d+)?$/i;

function deriveProductionOrigins() {
  const candidates = [
    process.env.PUBLIC_WEB_URL,
    process.env.WEB_ADMIN_PUBLIC_URL,
    process.env.SAFESOLO_SITE_ADDRESS,
  ]
    .map((v) => String(v || '').trim())
    .filter(Boolean);
  const origins = new Set();
  for (const raw of candidates) {
    if (raw.startsWith(':')) continue;
    const normalized = /^https?:\/\//i.test(raw) ? raw : `https://${raw}`;
    try {
      origins.add(new URL(normalized).origin);
    } catch (_err) {
      // skip invalid entry
    }
  }
  return [...origins];
}

function resolveCorsOrigin() {
  const isProd = process.env.NODE_ENV === 'production';
  const raw = (process.env.CORS_ORIGINS || process.env.CORS_ORIGIN || '').trim();
  if (!raw || raw === '*') {
    if (isProd) {
      const derived = deriveProductionOrigins();
      if (derived.length > 0) {
        return derived;
      }
    }
    return '*';
  }
  const configured = raw.split(',').map((item) => item.trim()).filter(Boolean);
  if (configured.length === 0) {
    if (isProd) {
      const derived = deriveProductionOrigins();
      if (derived.length > 0) return derived;
    }
    return '*';
  }

  if (!isProd) {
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
  deriveProductionOrigins,
};
