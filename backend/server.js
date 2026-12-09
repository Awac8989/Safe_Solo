require('dotenv').config();
const { assertProductionSecretsOrExit } = require('./src/config/securityEnv');
assertProductionSecretsOrExit();
const express = require('express');
const os = require('os');
const { execSync } = require('child_process');
const { createServer } = require('http');
const cors = require('cors');
const path = require('path');
const helmet = require('helmet');
const { createGlobalRateLimiter } = require('./src/middleware/globalRateLimiter');

const mongoose = require('mongoose');
const { initializeSocket } = require('./src/sockets/socketServer');
const { resolveCorsOrigin } = require('./src/lib/corsConfig');
const { getPublicWebBaseUrl } = require('./src/services/guardianResolverService');
const { errorHandler, notFoundHandler } = require('./src/middleware/errorHandler');
const database = require('./src/config/database');
const redisClient = require('./src/config/redis');
const storageService = require('./src/services/storageService');
const { createUploadAuthMiddleware } = require('./src/lib/mediaUrlSigner');
const { startDuressWorkers } = require('./src/workers/duressWorker');
const { startDeadManWorker } = require('./src/workers/deadmanWorker');
const { startDispatchWorker } = require('./src/workers/dispatchWorker');
const { startCertificationWatchdog } = require('./src/workers/certificationWatchdog');
const { apiRouter } = require('./src/routes');
const apiKeyAuth = require('./src/middleware/apiKeyAuth');
const { observabilityMiddleware } = require('./src/middleware/observabilityMiddleware');
const { sanitizeNoSqlInput } = require('./src/middleware/securityHardeningMiddleware');

const emergencyRoutes = require('./src/routes/emergencyRoutes');
const adminPortalRoutes = require('./src/routes/adminPortalRoutes');

const app = express();
app.set('trust proxy', 1);
const server = createServer(app);
const io = initializeSocket(server);
app.set('io', io);
const port = process.env.PORT || 4000;

const limiter = createGlobalRateLimiter();

app.use(helmet({
  crossOriginResourcePolicy: { policy: 'cross-origin' },
}));
app.use(cors({
  origin: resolveCorsOrigin(),
  methods: ['GET', 'POST', 'PUT', 'PATCH', 'DELETE', 'OPTIONS'],
  allowedHeaders: ['Content-Type', 'Authorization', 'x-api-key', 'x-user-id', 'X-Request-Id'],
  exposedHeaders: ['X-Request-Id', 'X-Security-Sanitized'],
}));
app.use(observabilityMiddleware);
// Nhóm 59 P2-2: Giới hạn JSON toàn cục 1MB; chỉ cấp 10MB cho route media/AI/hộp đen
const largeJsonParser = express.json({ limit: '10mb' });
const LARGE_BODY_PREFIXES = [
  '/api/emergency',
  '/api/emergencies',
  '/api/solocare-ai',
  '/api/moments',
  '/api/kyc',
  '/api/radar',
  '/api/chat',
  '/api/social',
  '/api/watch',
  '/api/v1/emergency',
  '/api/v1/solocare-ai',
  '/api/v1/moments',
  '/api/v1/kyc',
  '/api/v1/radar',
  '/api/v1/chat',
  '/api/v1/social',
  '/api/v1/watch',
];
app.use(LARGE_BODY_PREFIXES, largeJsonParser);
app.use(express.json({ limit: '1mb' }));
app.use(express.urlencoded({ extended: true, limit: '1mb' }));
app.use(sanitizeNoSqlInput);
app.use(limiter);
app.use('/uploads', createUploadAuthMiddleware());
app.use('/uploads', express.static(path.join(__dirname, 'uploads')));
app.use('/uploads', storageService.createUploadProxyMiddleware());

function getLanIpv4Addresses() {
  const ifaces = os.networkInterfaces();
  const ips = [];
  for (const entries of Object.values(ifaces)) {
    for (const info of entries || []) {
      if (info && info.family === 'IPv4' && !info.internal) {
        ips.push(info.address);
      }
    }
  }
  return [...new Set(ips)];
}

function resolveBuildSha() {
  const envSha = String(process.env.BUILD_SHA || process.env.GIT_SHA || '').trim();
  if (envSha) return envSha;
  try {
    const gitSha = execSync('git rev-parse --short HEAD', {
      stdio: ['ignore', 'pipe', 'ignore'],
    })
      .toString()
      .trim();
    if (gitSha) return gitSha;
  } catch (_) { }
  return 'unknown';
}

const RESOLVED_BUILD_SHA = resolveBuildSha();

function buildHealthPayload() {
  const dbReady = mongoose.connection.readyState === 1;
  const mem = process.memoryUsage();
  const isProd = String(process.env.NODE_ENV || '').trim().toLowerCase() === 'production';
  const lanIps = isProd ? [] : getLanIpv4Addresses();
  return {
    success: true,
    status: dbReady ? 'ok' : 'degraded',
    message: 'SafeSolo Backend is running',
    environment: process.env.NODE_ENV || 'development',
    buildSha: RESOLVED_BUILD_SHA,
    securityHardeningLevel: 'nhom59-hardened',
    publicWebUrl: getPublicWebBaseUrl() || null,
    uptimeSeconds: Math.round(process.uptime()),
    memoryRssMb: Math.round(mem.rss / 1024 / 1024),
    lanIps,
    networkUrls: lanIps.map((ip) => `http://${ip}:${port}/api`),
    database: {
      connected: dbReady,
      readyState: mongoose.connection.readyState,
      name: mongoose.connection.name || process.env.MONGODB_DB_NAME || 'Safesolo',
    },
    redis: {
      configured: Boolean(process.env.REDIS_URL),
      status: redisClient ? redisClient.status : 'disabled',
    },
    storage: storageService.getStorageSummary(),
    timestamp: new Date().toISOString(),
  };
}

function isStrictHealthQuery(query) {
  return query?.strict === '1' || query?.strict === 'true';
}

app.get('/health', (req, res) => {
  const payload = buildHealthPayload();
  const statusCode = isStrictHealthQuery(req.query) && !payload.database.connected ? 503 : 200;
  res.status(statusCode).json(payload);
});

app.get('/api/health', (req, res) => {
  const payload = buildHealthPayload();
  const statusCode = isStrictHealthQuery(req.query) && !payload.database.connected ? 503 : 200;
  res.status(statusCode).json({
    ...payload,
    message: 'SafeSolo API is running',
  });
});

app.use('/api', apiKeyAuth);
app.use('/api/v1', apiKeyAuth);

// Unified API router: includes all domain routes (/auth, /medical, /moments, /watch, /safetags, etc.)
app.use('/api', apiRouter);
app.use('/api/v1', apiRouter);

// Backward-compatible singular alias & Web Admin TOC routes (avoid duplicate router mounts)
app.use('/api/emergency', emergencyRoutes);
app.use('/api/admin', adminPortalRoutes);

app.use(notFoundHandler);
app.use(errorHandler);

async function shutdownGracefully(signal) {
  console.log(`${signal} received, shutting down gracefully`);
  server.close(async () => {
    await database.$disconnect().catch(() => { });
    process.exit(0);
  });
  setTimeout(async () => {
    await database.$disconnect().catch(() => { });
    process.exit(0);
  }, 8000).unref();
}

process.on('SIGTERM', () => shutdownGracefully('SIGTERM'));
process.on('SIGINT', () => shutdownGracefully('SIGINT'));

server.listen(port, '0.0.0.0', async () => {
  try {
    await database.$connect();
    console.log('Database connected successfully');
    try {
      const watchRoutes = require('./src/routes/watchRoutes');
      if (typeof watchRoutes.hydrateWatchStateFromMongo === 'function') {
        await watchRoutes.hydrateWatchStateFromMongo();
      }
    } catch (hydrateErr) {
      console.warn('Watch binding hydration warning:', hydrateErr.message);
    }
  } catch (error) {
    console.error('Database connection failed:', error);
    process.exit(1);
  }

  try {
    startDeadManWorker(io);
  } catch (e) {
    console.warn('DeadMan worker init warning:', e.message);
  }

  try {
    startDuressWorkers();
  } catch (e) {
    console.warn('Duress worker init warning:', e.message);
  }

  try {
    startDispatchWorker(io);
  } catch (e) {
    console.warn('Dispatch worker init warning:', e.message);
  }

  if (process.env.ENABLE_TELEGRAM_POLLING !== 'false') {
    try {
      const telegramBotService = require('./src/services/telegramBotService');
      telegramBotService.startPolling();
    } catch (e) {
      console.warn('Telegram bot init warning:', e.message);
    }
  }

  try {
    startCertificationWatchdog();
  } catch (e) {
    console.warn('Certification watchdog init warning:', e.message);
  }

  try {
    const hazardService = require('./src/services/hazardService');
    const { startHazardExpiryWorker } = require('./src/workers/hazardExpiryWorker');
    void hazardService.backfillLegacyHazards();
    startHazardExpiryWorker();
  } catch (e) {
    console.warn('Hazard expiry worker init warning:', e.message);
  }

  console.log(`SafeSolo Backend running at http://localhost:${port}`);
  console.log(`Environment: ${process.env.NODE_ENV || 'development'}`);
});
