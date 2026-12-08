const crypto = require('crypto');
const mongoose = require('mongoose');
const CommunicationLog = require('../models/CommunicationLog');
const TocTelegramBinding = require('../models/TocTelegramBinding');
const circuitBreakerService = require('./circuitBreakerService');
const { getCommsHmacSecret } = require('../config/securityEnv');

// In-memory fast structures for dedup, short-lived Telegram 1-tap bind tokens, DLQ & offline unit tests
const recentDedupMap = new Map();
const pendingBindTokens = new Map();
const inMemoryLogs = [];
const inMemoryTocBindings = new Map();
const deadLetterQueue = [];
let commsBullQueue = null;

function getOptionalRedisClient() {
  try {
    const { getRedisClient } = require('../config/redis');
    const client = typeof getRedisClient === 'function' ? getRedisClient() : null;
    if (client && client.status === 'ready') return client;
  } catch (_) {}
  return null;
}

function getCommsQueue() {
  if (commsBullQueue) return commsBullQueue;
  const redis = getOptionalRedisClient();
  if (!redis) return null;
  try {
    const { Queue } = require('bullmq');
    commsBullQueue = new Queue('safesolo-comms-dlq', { connection: redis });
    return commsBullQueue;
  } catch (_) {
    return null;
  }
}

/**
 * Nhóm 63 (P1-A3): Che giấu OTP, Magic Link, PIN và nội dung y tế nhạy cảm trước khi lưu CommunicationLog.payloadSnapshot.
 */
function redactSensitivePayload(payloadSnapshot, templateType = '') {
  if (!payloadSnapshot || typeof payloadSnapshot !== 'object') return payloadSnapshot || null;
  const tpl = String(templateType || '').toUpperCase();
  const isSensitiveTemplate =
    /(OTP|MAGIC|PASSWORD|RESET|PIN|MEDICAL|SBAR|DURESS|VAULT|AUTH)/i.test(tpl);

  const scrubText = (val) =>
    String(val || '')
      .replace(/\b\d{4,8}\b/g, '[REDACTED_CODE]')
      .replace(/([?&](?:token|magicToken|code|pin)=)[^&\s"'<>]+/gi, '$1[REDACTED]')
      .replace(/(Bearer\s+)[A-Za-z0-9\-_.]+/gi, '$1[REDACTED]');

  if (isSensitiveTemplate) {
    return {
      redacted: true,
      templateType: tpl || 'SENSITIVE',
      toMasked: maskRecipient(
        Array.isArray(payloadSnapshot.to)
          ? payloadSnapshot.to.join(',')
          : payloadSnapshot.to || payloadSnapshot.chatId || '',
      ),
      subject: payloadSnapshot.subject ? scrubText(payloadSnapshot.subject).slice(0, 140) : undefined,
      htmlLength: typeof payloadSnapshot.html === 'string' ? payloadSnapshot.html.length : undefined,
      textLength: typeof payloadSnapshot.text === 'string' ? payloadSnapshot.text.length : undefined,
    };
  }

  const clone = { ...payloadSnapshot };
  if (typeof clone.text === 'string') clone.text = scrubText(clone.text).slice(0, 800);
  if (typeof clone.html === 'string' && clone.html.length > 1200) {
    clone.html = `${scrubText(clone.html.slice(0, 600))}...[TRUNCATED:${clone.html.length}]`;
  } else if (typeof clone.html === 'string') {
    clone.html = scrubText(clone.html);
  }
  return clone;
}

async function shouldSkipDuplicateAsync(dedupKey, windowMs = 30000) {
  if (!dedupKey) return false;
  const redis = getOptionalRedisClient();
  if (redis && typeof redis.set === 'function') {
    try {
      const ok = await redis.set(`comms:dedup:${dedupKey}`, '1', 'PX', Math.max(1000, Number(windowMs) || 30000), 'NX');
      return ok !== 'OK';
    } catch (_) {
      // Fallback sang local Map nếu Redis tạm gián đoạn
    }
  }
  return shouldSkipDuplicate(dedupKey, windowMs);
}

async function enqueueDeadLetter(entry) {
  const dlqItem = {
    id: crypto.randomUUID(),
    enqueuedAt: new Date().toISOString(),
    ...entry,
  };
  deadLetterQueue.unshift(dlqItem);
  if (deadLetterQueue.length > 200) deadLetterQueue.pop();

  const q = getCommsQueue();
  if (q) {
    try {
      await q.add('comms-retry-dlq', dlqItem, {
        attempts: 3,
        backoff: { type: 'exponential', delay: 5000 },
        removeOnComplete: 100,
        removeOnFail: 200,
      });
    } catch (_) {}
  }
  return dlqItem;
}

function getDeadLetterQueue(limit = 50) {
  return deadLetterQueue.slice(0, Math.max(1, Number(limit) || 50));
}

/**
 * Nhóm 63 (P1-A2): Cross-channel failover — khi kênh chính lỗi / bị chặn (403) / chưa cấu hình,
 * tự động chuyển sang các kênh dự phòng (VD: Telegram -> Gmail -> FCM/SMS).
 */
async function dispatchWithFailover({ primary, fallbacks = [] }) {
  const attempts = [];
  const runCandidate = async (candidate) => {
    const channelName = candidate?.channel || 'UNKNOWN';
    try {
      const result = await candidate.execute();
      const succeeded = Boolean(
        result &&
          result.ok !== false &&
          result.success !== false &&
          result.blocked !== true &&
          result.skipped !== true &&
          !result.error,
      );
      attempts.push({
        channel: channelName,
        ok: succeeded,
        blocked: Boolean(result?.blocked),
        skipped: Boolean(result?.skipped),
        error: result?.error || null,
      });
      return { succeeded, result, channelName };
    } catch (err) {
      attempts.push({ channel: channelName, ok: false, error: err?.message || String(err) });
      return { succeeded: false, result: { ok: false, error: err?.message || String(err) }, channelName };
    }
  };

  if (primary && typeof primary.execute === 'function') {
    const first = await runCandidate(primary);
    if (first.succeeded) {
      return {
        ok: true,
        usedChannel: first.channelName,
        failoverTriggered: false,
        result: first.result,
        attempts,
      };
    }
  }

  for (const fb of fallbacks) {
    if (!fb || typeof fb.execute !== 'function') continue;
    const res = await runCandidate(fb);
    if (res.succeeded) {
      return {
        ok: true,
        usedChannel: res.channelName,
        failoverTriggered: true,
        result: res.result,
        attempts,
      };
    }
  }

  return {
    ok: false,
    usedChannel: null,
    failoverTriggered: fallbacks.length > 0,
    attempts,
  };
}

function maskRecipient(raw) {
  const str = String(raw || '').trim();
  if (!str) return '***';
  if (str.includes('@')) {
    const [local, domain] = str.split('@');
    const vis = local.length <= 2 ? local[0] || '*' : `${local.slice(0, 2)}***`;
    return `${vis}@${domain || '***'}`;
  }
  if (str.length <= 4) return '***';
  return `***${str.slice(-4)}`;
}

/**
 * Cổng Tường lửa Duress: Cấm tuyệt đối gửi cảnh báo vào thiết bị/hộp thư của nạn nhân đang bị khống chế.
 */
function enforceDuressPolicy({
  covert = false,
  channel = 'GMAIL',
  recipientTarget = '',
  victimEmail = '',
  victimTelegramChatId = '',
}) {
  if (!covert) return { allowed: true };
  const targetClean = String(recipientTarget || '').trim().toLowerCase();
  if (!targetClean) return { allowed: true };

  if (channel === 'GMAIL' && victimEmail) {
    const vEmail = String(victimEmail).trim().toLowerCase();
    if (targetClean === vEmail) {
      return {
        allowed: false,
        reason: 'DURESS_FIREWALL_BLOCKED_VICTIM_EMAIL',
      };
    }
  }

  if (channel === 'TELEGRAM' && victimTelegramChatId) {
    const vChat = String(victimTelegramChatId).trim();
    if (targetClean === vChat.toLowerCase()) {
      return {
        allowed: false,
        reason: 'DURESS_FIREWALL_BLOCKED_VICTIM_TELEGRAM',
      };
    }
  }

  return { allowed: true };
}

function shouldSkipDuplicate(dedupKey, windowMs = 30000) {
  if (!dedupKey) return false;
  const now = Date.now();
  // Prune old keys occasionally
  if (recentDedupMap.size > 500) {
    for (const [k, exp] of recentDedupMap.entries()) {
      if (exp <= now) recentDedupMap.delete(k);
    }
  }
  const existingExp = recentDedupMap.get(dedupKey);
  if (existingExp && existingExp > now) {
    return true;
  }
  recentDedupMap.set(dedupKey, now + windowMs);
  return false;
}

async function recordCommunicationLog(entry) {
  const normalized = {
    _id: entry._id || crypto.randomUUID(),
    channel: entry.channel || 'GMAIL',
    direction: entry.direction || 'OUTBOUND',
    templateType: entry.templateType || 'SOS_GUARDIAN',
    recipientRole: entry.recipientRole || 'GUARDIAN',
    recipientMasked: entry.recipientMasked || maskRecipient(entry.recipientTarget),
    recipientTarget: String(entry.recipientTarget || ''),
    incidentId: entry.incidentId ? String(entry.incidentId) : null,
    docNumber: entry.docNumber ? String(entry.docNumber) : null,
    subjectOrPreview: String(entry.subjectOrPreview || '').slice(0, 240),
    status: entry.status || 'DELIVERED',
    retryCount: Number(entry.retryCount || 0),
    latencyMs: Number(entry.latencyMs || 0),
    providerMessageId: String(entry.providerMessageId || ''),
    dedupKey: entry.dedupKey || null,
    ackAction: entry.ackAction || null,
    acknowledgedBy: entry.acknowledgedBy || null,
    acknowledgedAt: entry.acknowledgedAt || null,
    errorMessage: entry.errorMessage ? String(entry.errorMessage).slice(0, 300) : null,
    payloadSnapshot: redactSensitivePayload(entry.payloadSnapshot, entry.templateType),
    metadata: entry.metadata || {},
    createdAt: new Date(),
  };

  inMemoryLogs.unshift(normalized);
  if (inMemoryLogs.length > 120) inMemoryLogs.pop();

  if (mongoose.connection.readyState === 1) {
    try {
      const saved = await CommunicationLog.create(normalized);
      return saved.toObject ? saved.toObject() : saved;
    } catch (err) {
      console.warn('[CommunicationHub] Mongo log persist failed:', err.message);
    }
  }
  return normalized;
}

/**
 * Thực thi gửi tin cậy qua Gmail / Telegram có Dedup + Retry 3x Backoff + Lưu vết CommunicationLog
 */
async function dispatchWithReliability({
  channel,
  templateType,
  recipientRole = 'GUARDIAN',
  recipientTarget,
  incidentId = null,
  docNumber = null,
  subjectOrPreview = '',
  dedupKey = null,
  dedupWindowMs = 30000,
  maxRetries = 2,
  payloadSnapshot = null,
  metadata = {},
  executor,
}) {
  if (dedupKey && (await shouldSkipDuplicateAsync(dedupKey, dedupWindowMs))) {
    const skippedLog = await recordCommunicationLog({
      channel,
      direction: 'OUTBOUND',
      templateType,
      recipientRole,
      recipientTarget,
      incidentId,
      docNumber,
      subjectOrPreview,
      status: 'SKIPPED_DUPLICATE',
      dedupKey,
      metadata,
    });
    return { ok: true, skippedDuplicate: true, logId: skippedLog._id };
  }

  const startedAt = Date.now();
  let attempt = 0;
  let lastResult = null;
  let lastError = null;

  const breakerName = channel === 'GMAIL' ? 'GMAIL_SMTP' : channel === 'TELEGRAM' ? 'TELEGRAM_API' : null;

  while (attempt <= maxRetries) {
    try {
      lastResult = breakerName
        ? await circuitBreakerService.executeWithBreaker(
            breakerName,
            async () => {
              const r = await executor(attempt);
              // Per-user 403 blocked must NOT trip global TELEGRAM_API circuit breaker or lose blocked flag
              if (r && (r.blocked === true || Number(r.errorCode) === 403)) {
                return r;
              }
              if (r && (r.success === false || r.ok === false) && r.error) {
                throw new Error(r.error);
              }
              return r;
            },
            ({ shortCircuited, error }) => ({
              ok: false,
              success: false,
              shortCircuited: Boolean(shortCircuited),
              error: shortCircuited
                ? `Circuit Breaker [${breakerName}] đang OPEN — bảo vệ hàng đợi TOC`
                : error?.message || 'Dispatch failed',
            }),
          )
        : await executor(attempt);
      const succeeded = Boolean(
        lastResult &&
          lastResult.success !== false &&
          lastResult.ok !== false &&
          !lastResult.error,
      );
      if (lastResult?.shortCircuited) {
        lastError = lastResult.error;
        break;
      }
      if (lastResult?.blocked === true || Number(lastResult?.errorCode) === 403) {
        // Nhóm 63 (P1-A1/P1-A2): Bot bị chặn (403) -> ngừng retry ngay để kích hoạt failover sang kênh khác
        lastError = lastResult.error || 'Recipient blocked bot (403)';
        break;
      }
      if (succeeded) {
        const isSandbox =
          lastResult.mode === 'sandbox-simulated' ||
          lastResult.mode === 'test-sink' ||
          lastResult.channel === 'telegram-mock' ||
          lastResult.channel === 'telegram-sandbox';
        const logDoc = await recordCommunicationLog({
          channel,
          direction: 'OUTBOUND',
          templateType,
          recipientRole,
          recipientTarget,
          incidentId,
          docNumber,
          subjectOrPreview,
          status: isSandbox ? 'SANDBOX' : 'DELIVERED',
          retryCount: attempt,
          latencyMs: Math.max(1, Date.now() - startedAt),
          providerMessageId: String(
            lastResult.messageId ||
              lastResult.result?.message_id ||
              lastResult.telegramResult?.result?.message_id ||
              '',
          ),
          dedupKey,
          payloadSnapshot,
          metadata,
        });
        return { ...lastResult, ok: true, logId: logDoc._id };
      }
      lastError = lastResult?.error || 'Dispatch returned failure';
    } catch (err) {
      lastError = err.message || String(err);
    }

    attempt += 1;
    if (attempt <= maxRetries) {
      const delayMs = attempt === 1 ? 600 : 1400;
      await new Promise((r) => setTimeout(r, delayMs));
    }
  }

  const dlqItem = await enqueueDeadLetter({
    channel,
    templateType,
    recipientRole,
    recipientTarget: maskRecipient(recipientTarget),
    incidentId,
    dedupKey,
    error: lastError,
    blocked: Boolean(lastResult?.blocked),
  });

  const failLog = await recordCommunicationLog({
    channel,
    direction: 'OUTBOUND',
    templateType,
    recipientRole,
    recipientTarget,
    incidentId,
    docNumber,
    subjectOrPreview,
    status: 'FAILED',
    retryCount: attempt,
    latencyMs: Math.max(1, Date.now() - startedAt),
    dedupKey,
    errorMessage: lastError,
    payloadSnapshot,
    metadata: {
      ...(metadata || {}),
      dlqEnqueued: true,
      dlqId: dlqItem.id,
      blocked: Boolean(lastResult?.blocked),
    },
  });

  try {
    const { emitTocEvent } = require('../sockets/tocSocket');
    emitTocEvent('COMMS_DELIVERY_FAILED', {
      logId: failLog._id,
      channel,
      templateType,
      incidentId,
      message: `Lỗi gửi ${channel} (${templateType}): ${lastError}`,
    });
  } catch (_) {}

  return {
    ok: false,
    success: false,
    blocked: Boolean(lastResult?.blocked),
    errorCode: lastResult?.errorCode || null,
    dlqId: dlqItem.id,
    error: lastError,
    logId: failLog._id,
  };
}

/**
 * Tạo & Xác thực Token 1-Click ACK ký HMAC-SHA256 nhúng trực tiếp trong Gmail SOS
 */
function createEmailAckToken({
  incidentId,
  shareToken = '',
  logId = '',
  guardianName = 'Người bảo hộ',
  ackStatus = 'ACK_EN_ROUTE',
  ttlMs = 24 * 3600 * 1000,
}) {
  const payload = {
    inc: String(incidentId || ''),
    st: String(shareToken || ''),
    lid: String(logId || ''),
    gn: String(guardianName || 'Người bảo hộ').slice(0, 60),
    act: ackStatus === 'ACK_NEED_115' ? 'ACK_NEED_115' : 'ACK_EN_ROUTE',
    exp: Date.now() + ttlMs,
  };
  const bodyB64 = Buffer.from(JSON.stringify(payload), 'utf8').toString('base64url');
  const sig = crypto
    .createHmac('sha256', getCommsHmacSecret())
    .update(bodyB64)
    .digest('base64url')
    .slice(0, 24);
  return `${bodyB64}.${sig}`;
}

function verifyEmailAckToken(rawToken) {
  const str = String(rawToken || '').trim();
  const parts = str.split('.');
  if (parts.length !== 2) return { valid: false, reason: 'MALFORMED_TOKEN' };

  const [bodyB64, sig] = parts;
  const expectedSig = crypto
    .createHmac('sha256', getCommsHmacSecret())
    .update(bodyB64)
    .digest('base64url')
    .slice(0, 24);
  const actualBuf = Buffer.from(sig);
  const expectedBuf = Buffer.from(expectedSig);
  if (actualBuf.length !== expectedBuf.length || !crypto.timingSafeEqual(actualBuf, expectedBuf)) {
    return { valid: false, reason: 'INVALID_SIGNATURE' };
  }

  try {
    const parsed = JSON.parse(Buffer.from(bodyB64, 'base64url').toString('utf8'));
    if (!parsed.exp || Date.now() > Number(parsed.exp)) {
      return { valid: false, reason: 'TOKEN_EXPIRED' };
    }
    return {
      valid: true,
      incidentId: parsed.inc,
      shareToken: parsed.st || '',
      logId: parsed.lid || '',
      guardianName: parsed.gn || 'Người bảo hộ',
      ackStatus: parsed.act || 'ACK_EN_ROUTE',
    };
  } catch {
    return { valid: false, reason: 'CORRUPTED_PAYLOAD' };
  }
}

/**
 * Tạo & Xác thực Deep-Link Token ngắn (30 ký tự <= giới hạn 64 ký tự của Telegram /start)
 */
function createTelegramBindToken({
  targetType = 'TOC_ADMIN',
  targetId,
  name = '',
  email = '',
  role = 'dispatcher',
  roleTitle = '',
  badgeNumber = '',
  ttlMs = 15 * 60 * 1000,
}) {
  const nonce = crypto.randomBytes(8).toString('hex'); // 16 chars
  const sig = crypto
    .createHmac('sha256', getCommsHmacSecret())
    .update(`${nonce}:${targetType}:${targetId}`)
    .digest('hex')
    .slice(0, 8);
  const token = `bind_${nonce}_${sig}`; // 30 chars total

  pendingBindTokens.set(nonce, {
    nonce,
    sig,
    token,
    targetType,
    targetId: String(targetId || ''),
    name: String(name || ''),
    email: String(email || '').toLowerCase(),
    role: String(role || 'dispatcher'),
    roleTitle: String(roleTitle || 'Điều phối viên TOC'),
    badgeNumber: String(badgeNumber || 'TOC-LIVE'),
    expiresAt: Date.now() + ttlMs,
  });

  // Prune expired bind tokens
  const now = Date.now();
  for (const [k, v] of pendingBindTokens.entries()) {
    if (v.expiresAt <= now) pendingBindTokens.delete(k);
  }

  const botUsername = process.env.TELEGRAM_BOT_USERNAME || 'SFESOLOBot';
  return {
    token,
    deepLink: `https://t.me/${botUsername}?start=${token}`,
    expiresAt: new Date(now + ttlMs).toISOString(),
  };
}

function consumeTelegramBindToken(rawParam) {
  const clean = String(rawParam || '').trim();
  const match = /^bind_([a-f0-9]{16})_([a-f0-9]{8})$/i.exec(clean);
  if (!match) return { valid: false, reason: 'INVALID_FORMAT' };

  const [, nonce, sig] = match;
  const entry = pendingBindTokens.get(nonce.toLowerCase());
  if (!entry) return { valid: false, reason: 'TOKEN_NOT_FOUND_OR_USED' };
  if (Date.now() > entry.expiresAt) {
    pendingBindTokens.delete(nonce.toLowerCase());
    return { valid: false, reason: 'TOKEN_EXPIRED' };
  }
  if (entry.sig.toLowerCase() !== sig.toLowerCase()) {
    return { valid: false, reason: 'INVALID_SIGNATURE' };
  }

  pendingBindTokens.delete(nonce.toLowerCase());
  return { valid: true, ...entry };
}

async function saveTocTelegramBinding({
  adminId,
  email,
  name,
  role,
  roleTitle,
  badgeNumber,
  telegramChatId,
  telegramUsername = '',
}) {
  const cleanChatId = String(telegramChatId || '').trim();
  const record = {
    adminId: String(adminId || email),
    email: String(email || '').toLowerCase(),
    name: String(name || 'Cán bộ TOC'),
    role: String(role || 'dispatcher'),
    roleTitle: String(roleTitle || 'Điều phối viên TOC'),
    badgeNumber: String(badgeNumber || 'TOC-LIVE'),
    telegramChatId: cleanChatId,
    telegramUsername: String(telegramUsername || ''),
    isActive: true,
    notifyP1Sos: true,
    notifySlaBreaches: true,
    notifyHeroPanic: true,
    linkedAt: new Date(),
  };

  inMemoryTocBindings.set(cleanChatId, record);

  if (mongoose.connection.readyState === 1) {
    const saved = await TocTelegramBinding.findOneAndUpdate(
      { telegramChatId: cleanChatId },
      { $set: record },
      { upsert: true, new: true },
    ).lean();
    return saved;
  }
  return record;
}

async function getTocBindingByChatId(chatId) {
  const clean = String(chatId || '').trim();
  if (!clean) return null;
  if (mongoose.connection.readyState === 1) {
    const dbDoc = await TocTelegramBinding.findOne({
      telegramChatId: clean,
      isActive: true,
    })
      .lean()
      .catch(() => null);
    if (dbDoc) return dbDoc;
  }
  const mem = inMemoryTocBindings.get(clean);
  return mem && mem.isActive ? mem : null;
}

async function listActiveTocBindings() {
  if (mongoose.connection.readyState === 1) {
    return await TocTelegramBinding.find({ isActive: true })
      .sort({ linkedAt: -1 })
      .lean()
      .catch(() => Array.from(inMemoryTocBindings.values()));
  }
  return Array.from(inMemoryTocBindings.values()).filter((b) => b.isActive);
}

async function revokeTocBinding(bindingId) {
  if (mongoose.connection.readyState === 1) {
    const doc = await TocTelegramBinding.findByIdAndDelete(bindingId).lean().catch(() => null);
    if (doc?.telegramChatId) inMemoryTocBindings.delete(doc.telegramChatId);
    return Boolean(doc);
  }
  for (const [k, v] of inMemoryTocBindings.entries()) {
    if (v._id === bindingId || v.adminId === bindingId || k === bindingId) {
      inMemoryTocBindings.delete(k);
      return true;
    }
  }
  return false;
}

async function markLogAcknowledged({ logId, incidentId, ackAction, acknowledgedBy }) {
  const now = new Date();
  if (mongoose.connection.readyState === 1) {
    if (logId) {
      await CommunicationLog.updateOne(
        { _id: logId },
        {
          $set: {
            status: 'ACKNOWLEDGED',
            ackAction,
            acknowledgedBy,
            acknowledgedAt: now,
          },
        },
      ).catch(() => {});
    } else if (incidentId) {
      await CommunicationLog.updateMany(
        {
          incidentId: String(incidentId),
          recipientRole: 'GUARDIAN',
          status: { $in: ['DELIVERED', 'SANDBOX'] },
        },
        {
          $set: {
            status: 'ACKNOWLEDGED',
            ackAction,
            acknowledgedBy,
            acknowledgedAt: now,
          },
        },
      ).catch(() => {});
    }
  }

  for (const item of inMemoryLogs) {
    if (
      (logId && item._id === logId) ||
      (!logId && incidentId && item.incidentId === String(incidentId) && item.recipientRole === 'GUARDIAN')
    ) {
      item.status = 'ACKNOWLEDGED';
      item.ackAction = ackAction;
      item.acknowledgedBy = acknowledgedBy;
      item.acknowledgedAt = now;
    }
  }
}

async function listCommunicationLogs({
  channel = 'ALL',
  status = 'ALL',
  recipientRole = 'ALL',
  incidentId = '',
  limit = 60,
} = {}) {
  const safeLimit = Math.min(150, Math.max(5, Number(limit || 60)));
  let rows = [];

  if (mongoose.connection.readyState === 1) {
    const query = {};
    if (channel && channel !== 'ALL') query.channel = channel;
    if (status && status !== 'ALL') query.status = status;
    if (recipientRole && recipientRole !== 'ALL') query.recipientRole = recipientRole;
    if (incidentId) query.incidentId = String(incidentId);

    rows = await CommunicationLog.find(query)
      .sort({ createdAt: -1 })
      .limit(safeLimit)
      .lean()
      .catch(() => []);
  } else {
    rows = inMemoryLogs
      .filter((r) => (channel === 'ALL' ? true : r.channel === channel))
      .filter((r) => (status === 'ALL' ? true : r.status === status))
      .filter((r) => (recipientRole === 'ALL' ? true : r.recipientRole === recipientRole))
      .filter((r) => (!incidentId ? true : r.incidentId === String(incidentId)))
      .slice(0, safeLimit);
  }

  const total = rows.length;
  const delivered = rows.filter((r) => ['DELIVERED', 'ACKNOWLEDGED', 'SANDBOX'].includes(r.status)).length;
  const acknowledged = rows.filter((r) => r.status === 'ACKNOWLEDGED').length;
  const failed = rows.filter((r) => r.status === 'FAILED').length;
  const blockedDuress = rows.filter((r) => r.status === 'BLOCKED_BY_DURESS').length;
  const avgLatencyMs =
    total > 0
      ? Math.round(rows.reduce((acc, r) => acc + Number(r.latencyMs || 0), 0) / total)
      : 0;

  return {
    summary: {
      total,
      delivered,
      acknowledged,
      failed,
      blockedDuress,
      deliveryRatePct: total > 0 ? Number(((delivered / total) * 100).toFixed(1)) : 100,
      avgLatencyMs,
    },
    logs: rows.map((r) => ({
      id: String(r._id),
      channel: r.channel,
      direction: r.direction,
      templateType: r.templateType,
      recipientRole: r.recipientRole,
      recipientMasked: r.recipientMasked || maskRecipient(r.recipientTarget),
      incidentId: r.incidentId || null,
      docNumber: r.docNumber || null,
      subjectOrPreview: r.subjectOrPreview || '',
      status: r.status,
      retryCount: r.retryCount || 0,
      latencyMs: r.latencyMs || 0,
      providerMessageId: r.providerMessageId || '',
      ackAction: r.ackAction || null,
      acknowledgedBy: r.acknowledgedBy || null,
      acknowledgedAt: r.acknowledgedAt ? new Date(r.acknowledgedAt).toISOString() : null,
      errorMessage: r.errorMessage || null,
      canRetry: r.status === 'FAILED' && Boolean(r.payloadSnapshot),
      createdAt: r.createdAt ? new Date(r.createdAt).toISOString() : new Date().toISOString(),
    })),
  };
}

async function retryCommunicationLog(logId) {
  let doc = null;
  if (mongoose.connection.readyState === 1) {
    doc = await CommunicationLog.findById(logId).lean().catch(() => null);
  } else {
    doc = inMemoryLogs.find((r) => r._id === logId) || null;
  }
  if (!doc) {
    const err = new Error('Không tìm thấy bản ghi truyền tin để gửi lại.');
    err.statusCode = 404;
    throw err;
  }
  if (!doc.payloadSnapshot) {
    const err = new Error('Bản ghi này không lưu nội dung gốc để gửi lại.');
    err.statusCode = 400;
    throw err;
  }

  if (doc.channel === 'GMAIL') {
    const emailService = require('./emailService');
    const res = await emailService.sendMail(doc.payloadSnapshot);
    const ok = Boolean(res && res.success !== false);
    if (mongoose.connection.readyState === 1) {
      await CommunicationLog.updateOne(
        { _id: logId },
        {
          $set: {
            status: ok ? (res.mode === 'sandbox-simulated' ? 'SANDBOX' : 'DELIVERED') : 'FAILED',
            retryCount: Number(doc.retryCount || 0) + 1,
            providerMessageId: res.messageId || '',
            errorMessage: ok ? null : res.error || 'Retry failed',
          },
        },
      );
    }
    return { ok, channel: 'GMAIL', result: res };
  }

  if (doc.channel === 'TELEGRAM') {
    const telegramBotService = require('./telegramBotService');
    const res = await telegramBotService.sendMessage(doc.payloadSnapshot);
    const ok = Boolean(res && res.ok !== false);
    if (mongoose.connection.readyState === 1) {
      await CommunicationLog.updateOne(
        { _id: logId },
        {
          $set: {
            status: ok ? (res.channel === 'telegram-mock' ? 'SANDBOX' : 'DELIVERED') : 'FAILED',
            retryCount: Number(doc.retryCount || 0) + 1,
            providerMessageId: String(res.result?.message_id || ''),
            errorMessage: ok ? null : res.error || 'Retry failed',
          },
        },
      );
    }
    return { ok, channel: 'TELEGRAM', result: res };
  }

  throw new Error(`Không hỗ trợ gửi lại kênh ${doc.channel}`);
}

function resetCommunicationHubForTests() {
  recentDedupMap.clear();
  pendingBindTokens.clear();
  inMemoryLogs.length = 0;
  inMemoryTocBindings.clear();
  deadLetterQueue.length = 0;
}

module.exports = {
  maskRecipient,
  enforceDuressPolicy,
  redactSensitivePayload,
  shouldSkipDuplicate,
  shouldSkipDuplicateAsync,
  enqueueDeadLetter,
  getDeadLetterQueue,
  dispatchWithFailover,
  recordCommunicationLog,
  dispatchWithReliability,
  createEmailAckToken,
  verifyEmailAckToken,
  createTelegramBindToken,
  consumeTelegramBindToken,
  saveTocTelegramBinding,
  getTocBindingByChatId,
  listActiveTocBindings,
  revokeTocBinding,
  markLogAcknowledged,
  listCommunicationLogs,
  retryCommunicationLog,
  resetCommunicationHubForTests,
};
