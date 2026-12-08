const jwt = require('jsonwebtoken');

const { sanitizeUser } = require('../lib/utils');
const User = require('../models/User');
const { getJwtSecret, isDevHeaderAuthEnabled } = require('../config/securityEnv');
const { DOMAIN_EVENTS, onDomainEvent } = require('../lib/domainEventBus');

const AUTH_USER_PROJECTION =
  '_id fullName firstName lastName email phoneNumber role isActive isHero isKycVerified tokenVersion revokedSessionIds safeId currentStatus timerIntervalMinutes avatar telegramChatId';
const AUTH_CACHE_TTL_SEC = 30;

function getOptionalReadyRedis() {
  try {
    const { getRedisClient } = require('../config/redis');
    const client = typeof getRedisClient === 'function' ? getRedisClient() : null;
    if (client && client.status === 'ready') return client;
  } catch (_) {}
  return null;
}

async function invalidateAuthUserCache(userId) {
  const id = String(userId || '').trim();
  if (!id) return;
  const redis = getOptionalReadyRedis();
  if (!redis || typeof redis.del !== 'function') return;
  try {
    await redis.del(`auth:user:${id}`);
  } catch (_) {}
}

onDomainEvent(DOMAIN_EVENTS.AUTH_SESSION_REVOKED, (payload) => {
  if (payload?.userId) {
    return invalidateAuthUserCache(payload.userId);
  }
  return null;
});

/**
 * Nhóm 64 (P1-A10): Tải user gọn với .select().lean() + optional Redis cache 30s,
 * vẫn tương thích 100% khi User.findById bị mock trả về object thuần trong unit test.
 */
async function loadAuthUser(userId) {
  const cleanId = String(userId || '').trim();
  if (!cleanId) return null;

  const redis = getOptionalReadyRedis();
  const cacheKey = `auth:user:${cleanId}`;
  if (redis && typeof redis.get === 'function') {
    try {
      const cached = await redis.get(cacheKey);
      if (cached) {
        return JSON.parse(cached);
      }
    } catch (_) {}
  }

  const query = User.findById(cleanId);
  let mongoUser;
  if (query && typeof query.select === 'function') {
    const projected = query.select(AUTH_USER_PROJECTION);
    mongoUser = typeof projected.lean === 'function' ? await projected.lean() : await projected;
  } else {
    mongoUser = await query;
  }

  if (mongoUser && redis && typeof redis.set === 'function') {
    try {
      const plain = typeof mongoUser.toObject === 'function' ? mongoUser.toObject() : mongoUser;
      await redis.set(cacheKey, JSON.stringify(plain), 'EX', AUTH_CACHE_TTL_SEC);
    } catch (_) {}
  }

  return mongoUser;
}

async function auth(req, res, next) {
  try {
    const header = req.headers?.authorization || '';
    const token = header.startsWith('Bearer ') ? header.slice(7).trim() : null;

    if (!token) {
      const fallbackUserId = req.headers?.['x-user-id'];
      if (fallbackUserId && isDevHeaderAuthEnabled()) {
        const mongoUser = await loadAuthUser(fallbackUserId);
        if (mongoUser && mongoUser.isActive !== false) {
          req.user = sanitizeUser(mongoUser);
          return next();
        }
      }

      return res.status(401).json({
        success: false,
        code: 'USER_JWT_REQUIRED',
        error: 'Not authorized to access this resource',
      });
    }

    const decoded = jwt.verify(token, getJwtSecret());
    const mongoUser = await loadAuthUser(decoded.id);

    if (!mongoUser || mongoUser.isActive === false) {
      return res.status(401).json({
        success: false,
        error: 'User not found or inactive',
      });
    }

    // Backwards-compatible tokenVersion revocation: legacy tokens without `tv` default to 0.
    const currentTv = Number(mongoUser.tokenVersion || 0);
    const tokenTv = decoded.tv !== undefined && decoded.tv !== null ? Number(decoded.tv) : 0;
    if (tokenTv !== currentTv) {
      return res.status(401).json({
        success: false,
        code: 'TOKEN_REVOKED',
        error: 'Phiên đăng nhập đã bị thu hồi. Vui lòng đăng nhập lại.',
      });
    }

    // Nhóm 62 (P0-A7): Thu hồi theo từng phiên (sid) để đăng xuất thiết bị này không đá văng thiết bị khác
    if (
      decoded.sid &&
      Array.isArray(mongoUser.revokedSessionIds) &&
      mongoUser.revokedSessionIds.includes(decoded.sid)
    ) {
      return res.status(401).json({
        success: false,
        code: 'SESSION_REVOKED',
        error: 'Phiên đăng nhập này đã được đăng xuất. Vui lòng đăng nhập lại.',
      });
    }

    req.user = sanitizeUser(mongoUser);
    req.authSessionId = decoded.sid || null;
    next();
  } catch (_error) {
    const fallbackUserId = req.headers?.['x-user-id'];
    if (fallbackUserId && isDevHeaderAuthEnabled()) {
      try {
        const mongoUser = await loadAuthUser(fallbackUserId);
        if (mongoUser && mongoUser.isActive !== false) {
          req.user = sanitizeUser(mongoUser);
          return next();
        }
      } catch (_) {}
    }

    return res.status(401).json({
      success: false,
      code: 'USER_JWT_REQUIRED',
      error: 'Not authorized to access this resource',
    });
  }
}

auth.loadAuthUser = loadAuthUser;
auth.invalidateAuthUserCache = invalidateAuthUserCache;

module.exports = auth;
