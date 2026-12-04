const crypto = require('crypto');

const MAX_SAMPLES = 2000;
const samples = []; // { ts, method, route, statusCode, durationMs }
const routeStats = new Map(); // "METHOD /path" -> { count, errorCount, totalMs, maxMs }
let totalRequests = 0;
let total4xx = 0;
let total5xx = 0;
let eventLoopLagMs = 0;
let eventLoopMaxLagMs = 0;
const startedAtMs = Date.now();

// Lightweight Event-Loop Lag monitor (.unref() so unit test processes never hang)
let lastTick = process.hrtime.bigint();
const lagInterval = setInterval(() => {
  const now = process.hrtime.bigint();
  const elapsedMs = Number(now - lastTick) / 1e6;
  lastTick = now;
  const lag = Math.max(0, Number((elapsedMs - 2000).toFixed(2)));
  eventLoopLagMs = lag;
  if (lag > eventLoopMaxLagMs) eventLoopMaxLagMs = lag;
}, 2000);
if (typeof lagInterval.unref === 'function') lagInterval.unref();

function normalizeRoutePath(rawUrl = '') {
  const clean = String(rawUrl || '/').split('?')[0];
  return clean
    .replace(/\/[0-9a-f]{24}(?=\/|$)/gi, '/:id')
    .replace(/\/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}(?=\/|$)/gi, '/:uuid')
    .replace(/\/\d+(?=\/|$)/g, '/:num');
}

function computePercentile(sortedNums, pct) {
  if (!sortedNums.length) return 0;
  const idx = Math.min(sortedNums.length - 1, Math.max(0, Math.ceil((pct / 100) * sortedNums.length) - 1));
  return Number(sortedNums[idx].toFixed(2));
}

function recordHttpSample({ method, route, statusCode, durationMs }) {
  const now = Date.now();
  const safeDuration = Math.max(0, Number(durationMs || 0));
  totalRequests += 1;
  if (statusCode >= 400 && statusCode < 500) total4xx += 1;
  if (statusCode >= 500) total5xx += 1;

  samples.push({
    ts: now,
    method: String(method || 'GET'),
    route: normalizeRoutePath(route),
    statusCode: Number(statusCode || 200),
    durationMs: safeDuration,
  });
  if (samples.length > MAX_SAMPLES) {
    samples.shift();
  }

  const key = `${method} ${normalizeRoutePath(route)}`;
  const prev = routeStats.get(key) || { count: 0, errorCount: 0, totalMs: 0, maxMs: 0 };
  prev.count += 1;
  if (statusCode >= 400) prev.errorCount += 1;
  prev.totalMs += safeDuration;
  if (safeDuration > prev.maxMs) prev.maxMs = safeDuration;
  routeStats.set(key, prev);
  if (routeStats.size > 400) {
    const firstKey = routeStats.keys().next().value;
    if (firstKey) routeStats.delete(firstKey);
  }
}

function observabilityMiddleware(req, res, next) {
  const incomingId = String(req.headers['x-request-id'] || '').trim();
  const requestId =
    incomingId && incomingId.length <= 64 ? incomingId : crypto.randomUUID();
  req.requestId = requestId;
  res.setHeader('X-Request-Id', requestId);

  const startNs = process.hrtime.bigint();
  res.on('finish', () => {
    const durationMs = Number(process.hrtime.bigint() - startNs) / 1e6;
    recordHttpSample({
      method: req.method,
      route: req.originalUrl || req.url,
      statusCode: res.statusCode,
      durationMs,
    });
  });

  return next();
}

function getApmSnapshot() {
  const durations = samples.map((s) => s.durationMs).sort((a, b) => a - b);
  const avgMs =
    durations.length > 0
      ? Number((durations.reduce((a, b) => a + b, 0) / durations.length).toFixed(2))
      : 0;

  const oneMinAgo = Date.now() - 60 * 1000;
  const reqLastMinute = samples.filter((s) => s.ts >= oneMinAgo).length;

  const topSlowRoutes = Array.from(routeStats.entries())
    .map(([endpoint, stat]) => ({
      endpoint,
      count: stat.count,
      errorCount: stat.errorCount,
      avgMs: Number((stat.totalMs / Math.max(1, stat.count)).toFixed(2)),
      maxMs: Number(stat.maxMs.toFixed(2)),
    }))
    .sort((a, b) => b.avgMs - a.avgMs)
    .slice(0, 8);

  const mem = process.memoryUsage();
  return {
    uptimeSeconds: Math.round((Date.now() - startedAtMs) / 1000),
    totalRequests,
    reqLastMinute,
    error4xxCount: total4xx,
    error5xxCount: total5xx,
    errorRatePct:
      totalRequests > 0
        ? Number((((total4xx + total5xx) / totalRequests) * 100).toFixed(2))
        : 0,
    latencyMs: {
      p50: computePercentile(durations, 50),
      p95: computePercentile(durations, 95),
      p99: computePercentile(durations, 99),
      avg: avgMs,
      sampleCount: durations.length,
    },
    eventLoop: {
      currentLagMs: eventLoopLagMs,
      maxLagMs: eventLoopMaxLagMs,
      healthy: eventLoopLagMs < 100,
    },
    memoryMb: {
      rss: Math.round(mem.rss / 1024 / 1024),
      heapUsed: Math.round(mem.heapUsed / 1024 / 1024),
      heapTotal: Math.round(mem.heapTotal / 1024 / 1024),
    },
    topSlowRoutes,
    generatedAt: new Date().toISOString(),
  };
}

function formatPrometheusMetrics(breakers = []) {
  const snap = getApmSnapshot();
  const lines = [
    '# HELP safesolo_http_requests_total Total HTTP requests handled by SafeSolo Backend',
    '# TYPE safesolo_http_requests_total counter',
    `safesolo_http_requests_total ${snap.totalRequests}`,
    '# HELP safesolo_http_errors_total Total HTTP 4xx and 5xx error responses',
    '# TYPE safesolo_http_errors_total counter',
    `safesolo_http_errors_total{class="4xx"} ${snap.error4xxCount}`,
    `safesolo_http_errors_total{class="5xx"} ${snap.error5xxCount}`,
    '# HELP safesolo_http_request_duration_ms HTTP request latency percentiles in milliseconds',
    '# TYPE safesolo_http_request_duration_ms gauge',
    `safesolo_http_request_duration_ms{quantile="0.50"} ${snap.latencyMs.p50}`,
    `safesolo_http_request_duration_ms{quantile="0.95"} ${snap.latencyMs.p95}`,
    `safesolo_http_request_duration_ms{quantile="0.99"} ${snap.latencyMs.p99}`,
    '# HELP safesolo_event_loop_lag_ms Node.js event loop lag in milliseconds',
    '# TYPE safesolo_event_loop_lag_ms gauge',
    `safesolo_event_loop_lag_ms ${snap.eventLoop.currentLagMs}`,
    '# HELP safesolo_memory_rss_mb Process resident set size in megabytes',
    '# TYPE safesolo_memory_rss_mb gauge',
    `safesolo_memory_rss_mb ${snap.memoryMb.rss}`,
    '# HELP safesolo_circuit_breaker_state Circuit breaker state (0=CLOSED, 1=HALF_OPEN, 2=OPEN)',
    '# TYPE safesolo_circuit_breaker_state gauge',
  ];

  for (const b of breakers) {
    const num = b.state === 'OPEN' ? 2 : b.state === 'HALF_OPEN' ? 1 : 0;
    lines.push(`safesolo_circuit_breaker_state{service="${b.name}"} ${num}`);
  }
  return `${lines.join('\n')}\n`;
}

function resetApmForTests() {
  samples.length = 0;
  routeStats.clear();
  totalRequests = 0;
  total4xx = 0;
  total5xx = 0;
}

module.exports = {
  observabilityMiddleware,
  recordHttpSample,
  getApmSnapshot,
  formatPrometheusMetrics,
  resetApmForTests,
};
