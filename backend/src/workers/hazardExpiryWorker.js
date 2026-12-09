const hazardService = require('../services/hazardService');
const { acquireLockWithToken, releaseLockWithToken } = require('../lib/distributedLock');

const LOCK_KEY = 'safesolo:lock:hazard_expiry';
const DEFAULT_INTERVAL_MS = 5 * 60 * 1000; // 5 phút

let expiryTimer = null;

function getOptionalRedis() {
  try {
    return require('../config/redis');
  } catch (_) {
    return null;
  }
}

async function runHazardExpiryCycle(now = new Date()) {
  const redis = getOptionalRedis();
  const lock = await acquireLockWithToken(LOCK_KEY, 60 * 1000, redis);
  if (!lock.acquired) {
    return { skipped: true, reason: 'LOCK_HELD', expiredCount: 0 };
  }
  try {
    const res = await hazardService.expireStaleHazards(now);
    return { skipped: false, ...res };
  } finally {
    await releaseLockWithToken(LOCK_KEY, lock.token, redis).catch(() => {});
  }
}

function startHazardExpiryWorker(intervalMs = DEFAULT_INTERVAL_MS) {
  if (expiryTimer) return expiryTimer;
  expiryTimer = setInterval(() => {
    void runHazardExpiryCycle().catch((err) => {
      console.warn('[HazardExpiryWorker] Cycle warning:', err.message);
    });
  }, intervalMs);
  if (typeof expiryTimer.unref === 'function') {
    expiryTimer.unref();
  }
  console.log(`[SafeSolo] Hazard expiry worker started (interval=${intervalMs}ms)`);
  return expiryTimer;
}

function stopHazardExpiryWorker() {
  if (expiryTimer) {
    clearInterval(expiryTimer);
    expiryTimer = null;
  }
}

module.exports = {
  runHazardExpiryCycle,
  startHazardExpiryWorker,
  stopHazardExpiryWorker,
};
