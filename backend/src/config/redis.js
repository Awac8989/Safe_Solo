const Redis = require('ioredis');

const redisUrl = process.env.REDIS_URL;
let redisClient = null;
let warnedOnce = false;

if (redisUrl) {
  redisClient = new Redis(redisUrl, {
    maxRetriesPerRequest: null,
    enableReadyCheck: false,
    retryStrategy(times) {
      if (process.env.NODE_ENV === 'test' && times > 2) {
        return null;
      }
      if (times === 3 && !warnedOnce) {
        warnedOnce = true;
        // eslint-disable-next-line no-console
        console.log('[SafeSolo] Redis connection temporarily unavailable. Retrying with exponential backoff...');
      }
      return Math.min(30000, 1000 * Math.pow(2, Math.min(times, 5)));
    },
  });

  redisClient.on('ready', () => {
    if (warnedOnce) {
      // eslint-disable-next-line no-console
      console.log('[SafeSolo] Redis connection restored.');
    }
    warnedOnce = false;
  });

  redisClient.on('error', (error) => {
    if (!warnedOnce) {
      warnedOnce = true;
      // eslint-disable-next-line no-console
      console.log('[SafeSolo] Redis error (optional):', error.message);
    }
  });
}

module.exports = redisClient;

