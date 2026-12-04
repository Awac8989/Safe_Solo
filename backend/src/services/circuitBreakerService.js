/**
 * Nhóm 41A: Bộ Ngắt Mạch Bảo Vệ 3 Trạng Thái (Circuit Breaker FSM: CLOSED -> OPEN -> HALF_OPEN)
 * Bảo vệ lõi tác chiến 115 khỏi hiệu ứng domino khi dịch vụ ngoài (Gmail SMTP / Telegram Bot / Gemini LLM) gặp sự cố.
 */
const DEFAULT_BREAKERS = {
  GMAIL_SMTP: {
    labelVi: 'Cổng Gmail SMTP (Email 115 & ACK)',
    failureThreshold: 4,
    cooldownMs: 45_000,
  },
  TELEGRAM_API: {
    labelVi: 'Cổng Telegram Bot API (@SFESOLOBot)',
    failureThreshold: 4,
    cooldownMs: 30_000,
  },
  GEMINI_LLM: {
    labelVi: 'Cổng AI Tổng hợp Ngôn ngữ (Gemini LLM)',
    failureThreshold: 3,
    cooldownMs: 60_000,
  },
};

const breakers = new Map();

function ensureBreaker(name) {
  const key = String(name || 'EXTERNAL').toUpperCase();
  if (!breakers.has(key)) {
    const cfg = DEFAULT_BREAKERS[key] || {
      labelVi: key,
      failureThreshold: 4,
      cooldownMs: 30_000,
    };
    breakers.set(key, {
      name: key,
      labelVi: cfg.labelVi,
      state: 'CLOSED', // CLOSED | OPEN | HALF_OPEN
      failureThreshold: cfg.failureThreshold,
      cooldownMs: cfg.cooldownMs,
      consecutiveFailures: 0,
      totalCalls: 0,
      totalSuccess: 0,
      totalFailures: 0,
      totalShortCircuited: 0,
      openedAt: null,
      lastFailureAt: null,
      lastError: null,
      lastSuccessAt: null,
    });
  }
  return breakers.get(key);
}

// Khởi tạo sẵn 3 mạch bảo vệ mặc định
for (const key of Object.keys(DEFAULT_BREAKERS)) {
  ensureBreaker(key);
}

function evaluateStateTransition(b, now = Date.now()) {
  if (b.state === 'OPEN' && b.openedAt && now - b.openedAt >= b.cooldownMs) {
    b.state = 'HALF_OPEN';
  }
  return b.state;
}

async function executeWithBreaker(name, fn, fallbackFn = null) {
  const b = ensureBreaker(name);
  const now = Date.now();
  evaluateStateTransition(b, now);
  b.totalCalls += 1;

  if (b.state === 'OPEN') {
    b.totalShortCircuited += 1;
    if (typeof fallbackFn === 'function') {
      return fallbackFn({ shortCircuited: true, breaker: b.name, state: b.state });
    }
    const err = new Error(`Circuit Breaker [${b.name}] đang OPEN (bảo vệ hệ thống).`);
    err.code = 'CIRCUIT_BREAKER_OPEN';
    err.shortCircuited = true;
    throw err;
  }

  try {
    const res = await fn();
    b.consecutiveFailures = 0;
    b.totalSuccess += 1;
    b.lastSuccessAt = new Date().toISOString();
    b.lastError = null;
    if (b.state === 'HALF_OPEN') {
      b.state = 'CLOSED';
      b.openedAt = null;
    }
    return res;
  } catch (err) {
    b.consecutiveFailures += 1;
    b.totalFailures += 1;
    b.lastFailureAt = new Date().toISOString();
    b.lastError = String(err?.message || err).slice(0, 200);

    if (b.state === 'HALF_OPEN' || b.consecutiveFailures >= b.failureThreshold) {
      b.state = 'OPEN';
      b.openedAt = Date.now();
    }

    if (typeof fallbackFn === 'function') {
      return fallbackFn({ shortCircuited: false, error: err, breaker: b.name, state: b.state });
    }
    throw err;
  }
}

function tripBreakerManually(name, reason = 'Giả lập kiểm thử chịu lỗi từ SuperAdmin') {
  const b = ensureBreaker(name);
  b.state = 'OPEN';
  b.openedAt = Date.now();
  b.consecutiveFailures = b.failureThreshold;
  b.lastFailureAt = new Date().toISOString();
  b.lastError = reason;
  return serializeBreaker(b);
}

function resetBreaker(name) {
  const b = ensureBreaker(name);
  b.state = 'CLOSED';
  b.openedAt = null;
  b.consecutiveFailures = 0;
  b.lastError = null;
  return serializeBreaker(b);
}

function serializeBreaker(b) {
  evaluateStateTransition(b);
  const remainingCooldownSec =
    b.state === 'OPEN' && b.openedAt
      ? Math.max(0, Math.ceil((b.cooldownMs - (Date.now() - b.openedAt)) / 1000))
      : 0;
  return {
    name: b.name,
    labelVi: b.labelVi,
    state: b.state,
    failureThreshold: b.failureThreshold,
    cooldownMs: b.cooldownMs,
    remainingCooldownSec,
    consecutiveFailures: b.consecutiveFailures,
    totalCalls: b.totalCalls,
    totalSuccess: b.totalSuccess,
    totalFailures: b.totalFailures,
    totalShortCircuited: b.totalShortCircuited,
    lastFailureAt: b.lastFailureAt,
    lastSuccessAt: b.lastSuccessAt,
    lastError: b.lastError,
  };
}

function deleteEphemeralBreaker(name) {
  const key = String(name || '').toUpperCase();
  if (!DEFAULT_BREAKERS[key]) {
    breakers.delete(key);
  }
}

function getAllBreakerSnapshots() {
  return Array.from(breakers.values()).map(serializeBreaker);
}

function resetAllBreakersForTests() {
  breakers.clear();
  for (const key of Object.keys(DEFAULT_BREAKERS)) {
    ensureBreaker(key);
  }
}

module.exports = {
  ensureBreaker,
  executeWithBreaker,
  tripBreakerManually,
  resetBreaker,
  deleteEphemeralBreaker,
  getAllBreakerSnapshots,
  resetAllBreakersForTests,
};
