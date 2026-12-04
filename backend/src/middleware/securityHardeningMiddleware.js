const mongoose = require('mongoose');

const DANGEROUS_KEYS = new Set(['__proto__', 'constructor', 'prototype']);
const MAX_SANITIZE_DEPTH = 12;

const BRUTE_FORCE_WINDOW_MS = 15 * 60 * 1000; // 15 phút
const BRUTE_FORCE_MAX_FAILURES = 5;
const BRUTE_FORCE_LOCKOUT_MS = 15 * 60 * 1000; // Khóa 15 phút

const loginAttemptMap = new Map();
const threatCounters = {
  nosqlInjectionBlocked: 0,
  prototypePollutionBlocked: 0,
  bruteForceLockouts: 0,
  failedLoginAttempts: 0,
  startedAt: new Date().toISOString(),
};
const recentSecurityEvents = [];
const MAX_RECENT_EVENTS = 60;

function pushSecurityEvent(event) {
  recentSecurityEvents.unshift({
    ...event,
    at: new Date().toISOString(),
  });
  if (recentSecurityEvents.length > MAX_RECENT_EVENTS) {
    recentSecurityEvents.length = MAX_RECENT_EVENTS;
  }
}

/**
 * Đệ quy làm sạch object chống tấn công OWASP NoSQL Injection ($ne, $gt, $where...)
 * và Prototype Pollution (__proto__, constructor, prototype).
 */
function sanitizePayloadObject(input, depth = 0, stats = { strippedKeys: [], protoBlocked: 0, nosqlBlocked: 0 }) {
  if (depth > MAX_SANITIZE_DEPTH || input === null || input === undefined) {
    return { sanitized: input, ...stats };
  }

  if (Array.isArray(input)) {
    const out = input.map((item) => sanitizePayloadObject(item, depth + 1, stats).sanitized);
    return { sanitized: out, ...stats };
  }

  if (typeof input !== 'object' || input instanceof Date || Buffer.isBuffer(input)) {
    return { sanitized: input, ...stats };
  }

  const out = {};
  for (const key of Object.keys(input)) {
    if (DANGEROUS_KEYS.has(key)) {
      stats.strippedKeys.push(key);
      stats.protoBlocked += 1;
      continue;
    }
    if (key.startsWith('$') || key.includes('\0')) {
      stats.strippedKeys.push(key);
      stats.nosqlBlocked += 1;
      continue;
    }
    out[key] = sanitizePayloadObject(input[key], depth + 1, stats).sanitized;
  }
  return { sanitized: out, ...stats };
}

/**
 * Express Middleware: Tự động khử sạch req.body, req.query, req.params trước khi vào controller.
 */
function sanitizeNoSqlInput(req, res, next) {
  const stats = { strippedKeys: [], protoBlocked: 0, nosqlBlocked: 0 };

  if (req.body && typeof req.body === 'object') {
    req.body = sanitizePayloadObject(req.body, 0, stats).sanitized;
  }
  if (req.query && typeof req.query === 'object') {
    const cleanedQuery = sanitizePayloadObject(req.query, 0, stats).sanitized;
    Object.keys(req.query).forEach((k) => {
      if (!(k in cleanedQuery)) delete req.query[k];
    });
    Object.assign(req.query, cleanedQuery);
  }
  if (req.params && typeof req.params === 'object') {
    const cleanedParams = sanitizePayloadObject(req.params, 0, stats).sanitized;
    Object.keys(req.params).forEach((k) => {
      if (!(k in cleanedParams)) delete req.params[k];
    });
    Object.assign(req.params, cleanedParams);
  }

  if (stats.strippedKeys.length > 0) {
    threatCounters.nosqlInjectionBlocked += stats.nosqlBlocked;
    threatCounters.prototypePollutionBlocked += stats.protoBlocked;
    req.sanitizedThreatKeys = stats.strippedKeys;
    res.setHeader('X-Security-Sanitized', '1');

    const eventMeta = {
      path: req.originalUrl || req.url,
      method: req.method,
      ip: req.ip || 'unknown',
      requestId: req.requestId || null,
      strippedKeys: stats.strippedKeys.slice(0, 12),
      nosqlBlocked: stats.nosqlBlocked,
      protoBlocked: stats.protoBlocked,
    };

    pushSecurityEvent({
      type: stats.protoBlocked > 0 ? 'PROTOTYPE_POLLUTION_BLOCKED' : 'NOSQL_INJECTION_BLOCKED',
      severity: 'HIGH',
      ...eventMeta,
    });

    if (mongoose.connection.readyState === 1) {
      const SystemLog = require('../models/SystemLog');
      SystemLog.create({
        actionType: 'SECURITY_NOSQL_INJECTION_BLOCKED',
        description: `Tự động khử ${stats.strippedKeys.length} toán tử nguy hiểm (${stats.strippedKeys.slice(0, 4).join(', ')}) tại ${req.method} ${req.path}`,
        requestId: req.requestId || null,
        metadata: eventMeta,
      }).catch(() => {});
    }
  }

  return next();
}

function buildBruteForceKey(ip, account) {
  const cleanIp = String(ip || 'unknown').trim().toLowerCase();
  const cleanAccount = String(account || 'unknown').trim().toLowerCase();
  return `${cleanIp}|${cleanAccount}`;
}

function pruneExpiredAttempt(key, now = Date.now()) {
  const entry = loginAttemptMap.get(key);
  if (!entry) return null;
  if (entry.lockedUntil && entry.lockedUntil <= now) {
    loginAttemptMap.delete(key);
    return null;
  }
  if (!entry.lockedUntil && now - entry.firstFailedAt > BRUTE_FORCE_WINDOW_MS) {
    loginAttemptMap.delete(key);
    return null;
  }
  return entry;
}

/**
 * Kiểm tra trạng thái khóa Brute-Force trước khi xác thực mật khẩu Admin TOC.
 */
function checkLoginBruteForce(ip, account) {
  const now = Date.now();
  const key = buildBruteForceKey(ip, account);
  const entry = pruneExpiredAttempt(key, now);

  if (entry && entry.lockedUntil && entry.lockedUntil > now) {
    const retryAfterSeconds = Math.max(1, Math.ceil((entry.lockedUntil - now) / 1000));
    return {
      allowed: false,
      lockedUntil: new Date(entry.lockedUntil).toISOString(),
      retryAfterSeconds,
      failedAttempts: entry.count,
      attemptsRemaining: 0,
    };
  }

  const count = entry ? entry.count : 0;
  return {
    allowed: true,
    lockedUntil: null,
    retryAfterSeconds: 0,
    failedAttempts: count,
    attemptsRemaining: Math.max(0, BRUTE_FORCE_MAX_FAILURES - count),
  };
}

/**
 * Ghi nhận kết quả đăng nhập (thành công => xóa đếm; sai >= 5 lần / 15p => khóa 15p).
 */
function recordLoginOutcome(ip, account, success, { silentProbe = false } = {}) {
  const now = Date.now();
  const key = buildBruteForceKey(ip, account);

  if (success) {
    loginAttemptMap.delete(key);
    return {
      locked: false,
      failedAttempts: 0,
      attemptsRemaining: BRUTE_FORCE_MAX_FAILURES,
      lockedUntil: null,
      retryAfterSeconds: 0,
    };
  }

  const existing = pruneExpiredAttempt(key, now);
  const nextCount = (existing ? existing.count : 0) + 1;
  const firstFailedAt = existing ? existing.firstFailedAt : now;
  const isNowLocked = nextCount >= BRUTE_FORCE_MAX_FAILURES;
  const lockedUntil = isNowLocked ? now + BRUTE_FORCE_LOCKOUT_MS : null;

  loginAttemptMap.set(key, {
    count: nextCount,
    firstFailedAt,
    lastFailedAt: now,
    lockedUntil,
  });

  if (!silentProbe) {
    threatCounters.failedLoginAttempts += 1;
    if (isNowLocked && !existing?.lockedUntil) {
      threatCounters.bruteForceLockouts += 1;
      pushSecurityEvent({
        type: 'ADMIN_BRUTE_FORCE_LOCKOUT',
        severity: 'CRITICAL',
        ip: String(ip || 'unknown'),
        account: String(account || 'unknown'),
        failedAttempts: nextCount,
        lockedUntil: new Date(lockedUntil).toISOString(),
      });
    }
  }

  return {
    locked: isNowLocked,
    failedAttempts: nextCount,
    attemptsRemaining: Math.max(0, BRUTE_FORCE_MAX_FAILURES - nextCount),
    lockedUntil: lockedUntil ? new Date(lockedUntil).toISOString() : null,
    retryAfterSeconds: isNowLocked ? Math.ceil(BRUTE_FORCE_LOCKOUT_MS / 1000) : 0,
  };
}

function clearBruteForceKey(ip, account) {
  loginAttemptMap.delete(buildBruteForceKey(ip, account));
}

function getThreatMetrics() {
  const now = Date.now();
  let activeLockedKeys = 0;
  for (const [k, entry] of loginAttemptMap.entries()) {
    if (entry.lockedUntil && entry.lockedUntil > now) {
      activeLockedKeys += 1;
    } else if (entry.lockedUntil && entry.lockedUntil <= now) {
      loginAttemptMap.delete(k);
    }
  }

  return {
    nosqlInjectionBlocked: threatCounters.nosqlInjectionBlocked,
    prototypePollutionBlocked: threatCounters.prototypePollutionBlocked,
    bruteForceLockouts: threatCounters.bruteForceLockouts,
    failedLoginAttempts: threatCounters.failedLoginAttempts,
    activeLockedKeys,
    policy: {
      maxFailedAttempts: BRUTE_FORCE_MAX_FAILURES,
      windowMinutes: BRUTE_FORCE_WINDOW_MS / 60000,
      lockoutMinutes: BRUTE_FORCE_LOCKOUT_MS / 60000,
    },
    startedAt: threatCounters.startedAt,
    recentSecurityEvents: recentSecurityEvents.slice(0, 20),
  };
}

function resetSecurityCountersForTests() {
  loginAttemptMap.clear();
  threatCounters.nosqlInjectionBlocked = 0;
  threatCounters.prototypePollutionBlocked = 0;
  threatCounters.bruteForceLockouts = 0;
  threatCounters.failedLoginAttempts = 0;
  threatCounters.startedAt = new Date().toISOString();
  recentSecurityEvents.length = 0;
}

module.exports = {
  sanitizePayloadObject,
  sanitizeNoSqlInput,
  checkLoginBruteForce,
  recordLoginOutcome,
  clearBruteForceKey,
  getThreatMetrics,
  resetSecurityCountersForTests,
  BRUTE_FORCE_MAX_FAILURES,
};
