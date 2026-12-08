const crypto = require('crypto');

/**
 * Nhóm 61 (P0-A6): Khóa phân tán Redis an toàn với Owner UUID + Lua Compare-and-Del.
 * Ngăn Worker A (chậm quá TTL) xóa nhầm khóa mà Worker B vừa chiếm hợp lệ.
 */
const COMPARE_AND_DEL_LUA = `
if redis.call("get", KEYS[1]) == ARGV[1] then
  return redis.call("del", KEYS[1])
else
  return 0
end
`;

const activeLockTokens = new Map();

async function acquireLockWithToken(lockKey, ttlMs = 30000, redisClient = null, options = {}) {
  const token = crypto.randomUUID();
  if (!redisClient) {
    return { acquired: true, token };
  }
  const failClosed =
    options.failClosed ?? (process.env.REDIS_LOCK_FAIL_CLOSED === 'true');
  try {
    const result = await redisClient.set(lockKey, token, 'NX', 'PX', ttlMs);
    if (result === 'OK') {
      activeLockTokens.set(lockKey, token);
      return { acquired: true, token };
    }
    return { acquired: false, token: null };
  } catch (_err) {
    if (failClosed) {
      return { acquired: false, token: null };
    }
    activeLockTokens.set(lockKey, token);
    return { acquired: true, token };
  }
}

async function releaseLockWithToken(lockKey, token, redisClient = null) {
  if (!redisClient) {
    activeLockTokens.delete(lockKey);
    return true;
  }
  const expectedToken = token || activeLockTokens.get(lockKey);
  if (!expectedToken) {
    return false;
  }
  try {
    let deleted = false;
    if (typeof redisClient.eval === 'function') {
      const res = await redisClient.eval(COMPARE_AND_DEL_LUA, 1, lockKey, expectedToken);
      deleted = Number(res) === 1;
    } else if (typeof redisClient.get === 'function') {
      const current = await redisClient.get(lockKey);
      if (current === expectedToken) {
        await redisClient.del(lockKey);
        deleted = true;
      }
    } else if (typeof redisClient.del === 'function') {
      // Tương thích ngược với fakeRedis đơn giản chỉ có set/del (nhom56 test)
      if (activeLockTokens.get(lockKey) === expectedToken) {
        await redisClient.del(lockKey);
        deleted = true;
      }
    }
    if (activeLockTokens.get(lockKey) === expectedToken) {
      activeLockTokens.delete(lockKey);
    }
    return deleted;
  } catch (_err) {
    if (activeLockTokens.get(lockKey) === expectedToken) {
      activeLockTokens.delete(lockKey);
    }
    return false;
  }
}

async function acquireLock(lockKey, ttlMs = 30000, redisClient = null, options = {}) {
  const res = await acquireLockWithToken(lockKey, ttlMs, redisClient, options);
  return res.acquired;
}

async function releaseLock(lockKey, redisClient = null, token = null) {
  return releaseLockWithToken(lockKey, token, redisClient);
}

module.exports = {
  COMPARE_AND_DEL_LUA,
  acquireLockWithToken,
  releaseLockWithToken,
  acquireLock,
  releaseLock,
};
