const { rateLimit, ipKeyGenerator } = require('express-rate-limit');
const jwt = require('jsonwebtoken');
const { getJwtSecret } = require('../config/securityEnv');

function shouldSkipGlobalRateLimit(req) {
  const rawPath = String(req?.path || req?.originalUrl || '')
    .split('?')[0]
    .trim()
    .toLowerCase();
  if (!rawPath) return false;
  return (
    rawPath.includes('/health') ||
    rawPath.startsWith('/api/watch') ||
    rawPath.startsWith('/api/v1/watch') ||
    rawPath.startsWith('/watch') ||
    rawPath.startsWith('/api/admin') ||
    rawPath.startsWith('/api/v1/admin') ||
    rawPath.startsWith('/api/emergency') ||
    rawPath.startsWith('/api/emergencies') ||
    rawPath.startsWith('/api/v1/emergency') ||
    rawPath.startsWith('/api/v1/emergencies')
  );
}

function resolveRateLimitIdentity(req) {
  const authHeader = String(req?.headers?.authorization || '').trim();
  if (authHeader.toLowerCase().startsWith('bearer ')) {
    const token = authHeader.slice(7).trim();
    if (token) {
      try {
        const decoded = jwt.verify(token, getJwtSecret());
        const uid = String(decoded?.id || decoded?.userId || '').trim();
        if (uid) {
          return { isAuthenticated: true, key: `user:${uid}` };
        }
      } catch (_) {
        // Invalid or expired JWT falls back safely to IP bucket
      }
    }
  }
  const rawIp = req?.ip || req?.socket?.remoteAddress || '127.0.0.1';
  return { isAuthenticated: false, key: `ip:${ipKeyGenerator(rawIp)}` };
}

function getIdentityCached(req) {
  if (req && req._rateLimitIdentity) {
    return req._rateLimitIdentity;
  }
  const identity = resolveRateLimitIdentity(req);
  if (req) {
    req._rateLimitIdentity = identity;
  }
  return identity;
}

function createGlobalRateLimiter(overrides = {}) {
  const windowMs =
    overrides.windowMs ?? Number(process.env.RATE_LIMIT_WINDOW_MS || 15 * 60 * 1000);

  return rateLimit({
    windowMs,
    limit: (req) => {
      if (overrides.limit !== undefined) {
        return typeof overrides.limit === 'function' ? overrides.limit(req) : overrides.limit;
      }
      if (String(process.env.NODE_ENV || '').trim().toLowerCase() !== 'production') {
        return 5000;
      }
      const identity = getIdentityCached(req);
      if (identity.isAuthenticated) {
        return Number(process.env.RATE_LIMIT_AUTH_MAX || 3000);
      }
      return Number(process.env.RATE_LIMIT_IP_MAX || 1000);
    },
    keyGenerator: (req) => getIdentityCached(req).key,
    skip: overrides.skip || shouldSkipGlobalRateLimit,
    standardHeaders: true,
    legacyHeaders: false,
    message: {
      success: false,
      code: 'RATE_LIMITED',
      error: 'Hệ thống đang nhận quá nhiều yêu cầu, vui lòng đợi vài giây rồi thử lại.',
    },
  });
}

module.exports = {
  shouldSkipGlobalRateLimit,
  resolveRateLimitIdentity,
  createGlobalRateLimiter,
};
