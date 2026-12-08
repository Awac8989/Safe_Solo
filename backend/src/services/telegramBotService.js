const https = require('https');
const crypto = require('crypto');
const mongoose = require('mongoose');
const communicationHubService = require('./communicationHubService');
const circuitBreakerService = require('./circuitBreakerService');
const telegramSuperBotHandlers = require('./telegramSuperBotHandlers');
const { getPublicWebBaseUrl } = require('./guardianResolverService');
const { getCommsHmacSecret } = require('../config/securityEnv');

function escapeHtml(value) {
  return String(value ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

function signCallbackData(action, refId = '') {
  const cleanAction = String(action || '').trim().slice(0, 24);
  const cleanRef = String(refId || '').trim().slice(0, 26);
  const body = cleanRef ? `${cleanAction}:${cleanRef}` : cleanAction;
  const sig = crypto
    .createHmac('sha256', getCommsHmacSecret())
    .update(body)
    .digest('base64url')
    .slice(0, 8);
  const signed = `s:${body}:${sig}`;
  if (Buffer.byteLength(signed, 'utf8') <= 64) return signed;
  // Bảo đảm luôn <= 64 bytes theo giới hạn cứng của Telegram Bot API
  const maxRef = Math.max(4, 64 - Buffer.byteLength(`s:${cleanAction}::${sig}`, 'utf8'));
  const compactBody = `${cleanAction}:${cleanRef.slice(0, maxRef)}`;
  const compactSig = crypto
    .createHmac('sha256', getCommsHmacSecret())
    .update(compactBody)
    .digest('base64url')
    .slice(0, 8);
  return `s:${compactBody}:${compactSig}`;
}

function verifyCallbackData(rawData) {
  const raw = String(rawData || '').trim();
  if (!raw.startsWith('s:')) {
    const idx = raw.indexOf(':');
    return {
      valid: true,
      signed: false,
      payload: raw,
      action: idx > 0 ? raw.slice(0, idx) : raw,
      refId: idx > 0 ? raw.slice(idx + 1) : '',
    };
  }
  const lastColon = raw.lastIndexOf(':');
  if (lastColon <= 2) {
    return { valid: false, signed: true, reason: 'MALFORMED_SIGNED_CALLBACK' };
  }
  const body = raw.slice(2, lastColon);
  const sig = raw.slice(lastColon + 1);
  const expectedSig = crypto
    .createHmac('sha256', getCommsHmacSecret())
    .update(body)
    .digest('base64url')
    .slice(0, 8);
  const actualBuf = Buffer.from(sig);
  const expectedBuf = Buffer.from(expectedSig);
  if (actualBuf.length !== expectedBuf.length || !crypto.timingSafeEqual(actualBuf, expectedBuf)) {
    return { valid: false, signed: true, reason: 'INVALID_CALLBACK_SIGNATURE' };
  }
  const firstColon = body.indexOf(':');
  return {
    valid: true,
    signed: true,
    payload: body,
    action: firstColon > 0 ? body.slice(0, firstColon) : body,
    refId: firstColon > 0 ? body.slice(firstColon + 1) : '',
  };
}

function formatVnTime(date) {
  if (!date) return 'N/A';
  const d = new Date(date);
  if (Number.isNaN(d.getTime())) return 'N/A';
  return d.toLocaleString('vi-VN', {
    timeZone: 'Asia/Ho_Chi_Minh',
    hour: '2-digit',
    minute: '2-digit',
    day: '2-digit',
    month: '2-digit',
  });
}

const { ACTIVE_INCIDENT_STATUSES } = require('../constants/incidentStates');

const TRACK_LABELS_VI = {
  MEDICAL_EMERGENCY: 'Bác sĩ / Cấp cứu Ngoại viện (Tier S)',
  MEDICAL_NURSE: 'Điều dưỡng / Y sĩ Ngoại viện (Tier S)',
  FIRE_RESCUE: 'Cảnh sát PCCC & CNCH (Tier A)',
  POLICE_SECURITY: 'An ninh / Trật tự Cơ sở (Tier A)',
  SEARCH_RESCUE_WFR: 'Cứu hộ Dã ngoại WFR (Tier A)',
  WILDERNESS_EXPLORER: 'Cứu hộ Dã ngoại WFR (Tier A)',
  CERTIFIED_FIRST_AID: 'Cứu thương viên Sơ cấp cứu (Tier B)',
  COMMUNITY_HELPER: 'Tình nguyện viên Cộng đồng (Tier B)',
};

/**
 * Nhóm 40: Hệ thống Telegram Bot Đa Vai Trò & Chỉ Huy Tác Chiến 2 Chiều (@SFESOLOBot)
 * 4 Persona độc lập (Zero Role Leakage · Zero Mock Data):
 *  1. TOC_ADMIN (RBAC từ TocTelegramBinding): /toc, /cases, /case, /sla, /heroes_online, /kyc_queue + toc_cmd inline
 *  2. GUARDIAN: Location Pin thật, Duress-Safe tuyệt đối, Inline ACK 1-chạm + Xem ICE
 *  3. HERO (Verified KYC): Tier-1 Fuzzed trước nhận ca, Vòng đời nhiệm vụ + HeroShield + HERO PANIC + Ví thật
 *  4. USER: Deep-Link 1-chạm, Check-in, GPS Auto-Checkin, SOS xác nhận, Tra cứu AED
 */
class TelegramBotService {
  constructor() {
    this.token = process.env.TELEGRAM_BOT_TOKEN || '';
    this.botUsername = process.env.TELEGRAM_BOT_USERNAME || 'SFESOLOBot';
    this.isConfigured = Boolean(this.token && this.token.length > 10);

    this.userChatMap = new Map();
    this.mockInbox = [];
    this.deletedMessageIds = [];
    this.recentCallbacks = new Map();
    this.pollingActive = false;
    this.escapeHtml = escapeHtml;
    this.signCallbackData = signCallbackData;
    this.verifyCallbackData = verifyCallbackData;
  }

  reloadConfig() {
    this.token = process.env.TELEGRAM_BOT_TOKEN || '';
    this.botUsername = process.env.TELEGRAM_BOT_USERNAME || 'SFESOLOBot';
    this.isConfigured = Boolean(this.token && this.token.length > 10);
  }

  async _callTelegramApi(method, payload) {
    this.reloadConfig();
    if (!this.isConfigured) {
      return null;
    }

    return new Promise((resolve) => {
      const data = JSON.stringify(payload);
      const options = {
        hostname: 'api.telegram.org',
        port: 443,
        path: `/bot${this.token}/${method}`,
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'Content-Length': Buffer.byteLength(data),
        },
        timeout: method === 'getUpdates' ? 35000 : 12000,
      };

      const req = https.request(options, (res) => {
        let body = '';
        res.on('data', (chunk) => (body += chunk));
        res.on('end', () => {
          try {
            resolve(JSON.parse(body));
          } catch {
            resolve({ ok: false, error: 'JSON parse error', raw: body });
          }
        });
      });

      req.on('error', (err) => {
        console.warn('[TelegramBotService] Request error:', err.message);
        resolve({ ok: false, error: err.message });
      });

      req.on('timeout', () => {
        req.destroy();
        resolve({ ok: false, error: 'Request timeout' });
      });

      req.write(data);
      req.end();
    });
  }

  /**
   * Nhóm 42: Upload ảnh PNG trực tiếp tới Telegram Bot API (sendPhoto multipart/form-data 100% offline, zero temp files)
   */
  async _callTelegramMultipart(method, fields = {}, fileField = 'photo', fileBuffer = null, filename = 'safesolo_qr.png') {
    this.reloadConfig();
    if (!this.isConfigured) {
      return null;
    }

    const boundary = `----SafeSoloTG${crypto.randomBytes(8).toString('hex')}`;
    const chunks = [];
    for (const [key, val] of Object.entries(fields)) {
      if (val === undefined || val === null) continue;
      const strVal = typeof val === 'object' ? JSON.stringify(val) : String(val);
      chunks.push(
        Buffer.from(
          `--${boundary}\r\nContent-Disposition: form-data; name="${key}"\r\n\r\n${strVal}\r\n`,
          'utf8',
        ),
      );
    }
    if (fileBuffer && Buffer.isBuffer(fileBuffer)) {
      chunks.push(
        Buffer.from(
          `--${boundary}\r\nContent-Disposition: form-data; name="${fileField}"; filename="${filename}"\r\nContent-Type: image/png\r\n\r\n`,
          'utf8',
        ),
      );
      chunks.push(fileBuffer);
      chunks.push(Buffer.from('\r\n', 'utf8'));
    }
    chunks.push(Buffer.from(`--${boundary}--\r\n`, 'utf8'));
    const payloadBuf = Buffer.concat(chunks);

    return circuitBreakerService.executeWithBreaker(
      'TELEGRAM_API',
      () =>
        new Promise((resolve, reject) => {
          const req = https.request(
            {
              hostname: 'api.telegram.org',
              port: 443,
              path: `/bot${this.token}/${method}`,
              method: 'POST',
              headers: {
                'Content-Type': `multipart/form-data; boundary=${boundary}`,
                'Content-Length': payloadBuf.length,
              },
              timeout: 15000,
            },
            (res) => {
              let body = '';
              res.on('data', (chunk) => (body += chunk));
              res.on('end', () => {
                try {
                  resolve(JSON.parse(body));
                } catch {
                  resolve({ ok: false, error: 'JSON parse error', raw: body });
                }
              });
            },
          );
          req.on('error', (err) => reject(err));
          req.on('timeout', () => {
            req.destroy();
            reject(new Error('Telegram multipart timeout'));
          });
          req.write(payloadBuf);
          req.end();
        }),
      ({ error }) => ({ ok: false, error: error?.message || 'Telegram multipart fallback' }),
    );
  }

  async sendPhoto({ chatId, photoBuffer, filename = 'safesolo_qr.png', caption = '', parse_mode = 'HTML', reply_markup }) {
    this.reloadConfig();
    const resolvedChatId = await this.resolveChatId(chatId);
    if (!resolvedChatId || !photoBuffer) {
      return { ok: false, error: 'Missing chatId or photoBuffer' };
    }
    if (this.isConfigured && /^-?\d+$/.test(resolvedChatId)) {
      return this._callTelegramMultipart(
        'sendPhoto',
        {
          chat_id: resolvedChatId,
          caption,
          parse_mode,
          ...(reply_markup ? { reply_markup } : {}),
        },
        'photo',
        photoBuffer,
        filename,
      );
    }
    return {
      ok: true,
      channel: 'telegram-mock-photo',
      chatId: resolvedChatId,
      filename,
      caption,
      photoBytes: Buffer.isBuffer(photoBuffer) ? photoBuffer.length : 0,
    };
  }

  async deleteMessage(chatId, messageId) {
    if (!chatId || !messageId) return { ok: false };
    this.deletedMessageIds.unshift({ chatId: String(chatId), messageId: Number(messageId), at: Date.now() });
    if (this.deletedMessageIds.length > 50) this.deletedMessageIds.length = 50;
    this.reloadConfig();
    if (this.isConfigured && /^-?\d+$/.test(String(chatId))) {
      return this._callTelegramApi('deleteMessage', {
        chat_id: String(chatId),
        message_id: Number(messageId),
      }).catch(() => ({ ok: false }));
    }
    return { ok: true, channel: 'telegram-mock-delete' };
  }

  async sendSmartNotification(userOrId, category, payload = {}) {
    return telegramSuperBotHandlers.sendSmartNotification(this, userOrId, category, payload);
  }

  async broadcastAdminAnnouncement(options = {}) {
    return telegramSuperBotHandlers.broadcastAdminAnnouncement(this, options);
  }

  async registerBotCommands() {
    if (!this.isConfigured) return;
    await this._callTelegramApi('setMyCommands', {
      commands: [
        { command: 'start', description: 'Khởi động & Xem Menu SafeSolo Super-Bot' },
        { command: 'qr', description: 'Lấy ảnh Mã QR để quét liên kết / đăng nhập App' },
        { command: 'login', description: 'Đăng nhập trực tiếp tài khoản SafeSolo' },
        { command: 'checkin', description: 'Điểm danh bình an ngay' },
        { command: 'status', description: 'Xem trạng thái an toàn & hạn điểm danh' },
        { command: 'meds', description: 'Xem tủ thuốc hôm nay & đánh dấu đã uống' },
        { command: 'ice', description: 'Xem hồ sơ Y tế 115 & lấy ảnh QR ICE' },
        { command: 'family', description: 'Vòng gia đình & gửi lời nhắn hỏi thăm 1 chạm' },
        { command: 'notify', description: 'Bật/tắt 8 nhóm thông báo & giờ yên tĩnh' },
        { command: 'ask', description: 'Hỏi trợ lý sơ cứu & an toàn thuốc SoloCare AI' },
        { command: 'aed', description: 'Tìm & mở tủ máy sốc tim OpenAED gần nhất' },
        { command: 'account', description: 'Quản lý tài khoản, thiết bị & bảo mật' },
        { command: 'logout', description: 'Ngắt liên kết Telegram khỏi tài khoản' },
        { command: 'toc', description: '[TOC] Bảng Chỉ huy Readiness & SLA 115' },
        { command: 'cases', description: '[TOC] Danh sách ca SOS đang mở kèm lệnh tác chiến' },
        { command: 'nearby', description: '[Hiệp sĩ] Xem ca SOS lân cận (Tier-1)' },
      ],
    }).catch(() => {});
  }

  /**
   * Bàn phím Menu thích ứng 4 Trạng thái ('TOC_ADMIN' | 'HERO' | 'USER' | 'GUEST')
   */
  getMainMenuKeyboard(persona = 'USER') {
    const mode = persona === true ? 'HERO' : persona === false ? 'USER' : String(persona || 'USER').toUpperCase();

    if (mode === 'GUEST') {
      return {
        keyboard: [
          [{ text: '🔐 Đăng Nhập Tài Khoản' }, { text: '📱 Lấy Mã QR Quét App' }],
          [{ text: '⚡ Tìm Máy Sốc Tim AED' }, { text: '🆘 Báo Động SOS' }],
        ],
        resize_keyboard: true,
        is_persistent: true,
      };
    }

    if (mode === 'TOC_ADMIN') {
      return {
        keyboard: [
          [{ text: '🎖️ Bảng Chỉ Huy TOC' }, { text: '🚨 Ca SOS Đang Mở' }],
          [{ text: '⏱️ Kiểm Tra SLA 115' }, { text: '🛡️ Hiệp Sĩ Sẵn Sàng' }],
          [{ text: '📋 Hàng Đợi KYC' }, { text: '📊 Xem Trạng Thái' }],
          [{ text: '🔔 Cài Đặt Thông Báo' }, { text: '📱 Mã QR & Tài Khoản' }],
        ],
        resize_keyboard: true,
        is_persistent: true,
      };
    }

    if (mode === 'HERO') {
      return {
        keyboard: [
          [{ text: '🚨 Ca SOS Lân Cận' }, { text: '⚡ Mở Tủ AED Gần Nhất' }],
          [{ text: '💳 Thẻ Ngành & Ví Quỹ' }, { text: '📊 Trạng Thái Trực Chiến' }],
          [{ text: '📍 Gửi Vị Trí Tác Chiến', request_location: true }, { text: '⚖️ Tra Cứu Pháp Lý 87' }],
          [{ text: '🔔 Cài Đặt Thông Báo' }, { text: '📱 Mã QR & Tài Khoản' }],
        ],
        resize_keyboard: true,
        is_persistent: true,
      };
    }

    return {
      keyboard: [
        [{ text: '💚 Điểm Danh An Toàn' }, { text: '💊 Tủ Thuốc Hôm Nay' }],
        [{ text: '🏥 Hồ Sơ Y Tế & QR ICE' }, { text: '👨‍👩‍👧‍👦 Vòng Gia Đình' }],
        [{ text: '🤖 Hỏi SoloCare AI' }, { text: '🔔 Cài Đặt Thông Báo' }],
        [{ text: '📱 Mã QR & Tài Khoản' }, { text: '🆘 Báo Động SOS' }],
      ],
      resize_keyboard: true,
      is_persistent: true,
    };
  }

  startPolling() {
    this.reloadConfig();
    if (!this.isConfigured || this.pollingActive) {
      return;
    }
    this.pollingActive = true;
    this.registerBotCommands().catch(() => {});
    let offset = 0;

    const poll = async () => {
      if (!this.pollingActive) return;
      try {
        const res = await this._callTelegramApi('getUpdates', {
          offset,
          timeout: 15,
        });

        if (res && res.ok && Array.isArray(res.result)) {
          for (const update of res.result) {
            offset = update.update_id + 1;
            await this.handleWebhook(update);
          }
        }
      } catch (err) {
        console.warn('[TelegramBotService] Polling error:', err.message);
      }

      if (this.pollingActive) {
        setTimeout(poll, 1200);
      }
    };

    poll();
    console.log(`[TelegramBotService] Telegram bot long-polling started for @${this.botUsername}`);
  }

  stopPolling() {
    this.pollingActive = false;
  }

  async resolveChatId(identifier) {
    if (!identifier) return null;
    const cleanId = String(identifier).trim();
    if (/^-?\d+$/.test(cleanId)) return cleanId;

    const username = cleanId.replace(/^@/, '').toLowerCase();
    if (this.userChatMap.has(username)) return this.userChatMap.get(username);

    if (mongoose.connection.readyState === 1) {
      try {
        const User = require('../models/User');
        const user = await User.findOne({
          $or: [
            { telegramUsername: username },
            { telegramUsername: `@${username}` },
            { phoneNumber: cleanId },
          ],
        }).lean();
        if (user && user.telegramChatId && /^-?\d+$/.test(user.telegramChatId)) {
          this.userChatMap.set(username, user.telegramChatId);
          return user.telegramChatId;
        }
      } catch {
        // ignore
      }
    }
    return cleanId;
  }

  async sendLocation({ chatId, lat, lng }) {
    this.reloadConfig();
    const resolvedChatId = await this.resolveChatId(chatId);
    if (
      !resolvedChatId ||
      !Number.isFinite(Number(lat)) ||
      !Number.isFinite(Number(lng)) ||
      (Number(lat) === 0 && Number(lng) === 0)
    ) {
      return { ok: false, skipped: true };
    }
    if (this.isConfigured && /^-?\d+$/.test(resolvedChatId)) {
      return await this._callTelegramApi('sendLocation', {
        chat_id: resolvedChatId,
        latitude: Number(lat),
        longitude: Number(lng),
      });
    }
    return { ok: true, channel: 'telegram-mock', chatId: resolvedChatId, lat: Number(lat), lng: Number(lng) };
  }

  async sendMessage({ chatId, text, parse_mode = 'HTML', reply_markup, hubMeta = null }) {
    this.reloadConfig();
    const resolvedChatId = await this.resolveChatId(chatId);
    if (!resolvedChatId) {
      return { ok: false, error: 'No valid Telegram chatId' };
    }

    const rawSend = async () => {
      if (this.isConfigured && /^-?\d+$/.test(resolvedChatId)) {
        const callPayload = {
          chat_id: resolvedChatId,
          text,
          parse_mode,
          ...(reply_markup ? { reply_markup } : {}),
        };
        let res = await this._callTelegramApi('sendMessage', callPayload);

        // Nhóm 63 (P1-A1): Xử lý 429 retry_after đúng chuẩn Telegram Bot API (chặn tối đa 5s)
        if (res && res.ok === false && Number(res.error_code) === 429) {
          const retryAfterSec = Math.max(1, Number(res.parameters?.retry_after || 1));
          res.retryAfterSeconds = retryAfterSec;
          if (retryAfterSec <= 5) {
            await new Promise((r) => setTimeout(r, retryAfterSec * 1000));
            res = await this._callTelegramApi('sendMessage', callPayload);
          }
        }

        // Nhóm 63 (P1-A1): Xử lý 403 (người dùng chặn bot / chưa nhấn /start) -> gắn cờ telegramBlockedAt & ngừng retry
        if (res && res.ok === false && Number(res.error_code) === 403) {
          const desc = String(res.description || 'Forbidden: bot was blocked by the user');
          if (mongoose.connection.readyState === 1) {
            try {
              const User = require('../models/User');
              await User.updateOne(
                { telegramChatId: String(resolvedChatId) },
                { $set: { telegramBlockedAt: new Date(), telegramBlockedReason: desc.slice(0, 180) } },
              ).catch(() => {});
            } catch (_) {}
          }
          return {
            ok: false,
            blocked: true,
            errorCode: 403,
            error: desc,
            chatId: resolvedChatId,
          };
        }

        return res;
      }
      return { ok: true, channel: 'telegram-mock', chatId: resolvedChatId, text };
    };

    if (!hubMeta) {
      return rawSend();
    }

    return communicationHubService.dispatchWithReliability({
      channel: 'TELEGRAM',
      templateType: hubMeta.templateType || 'SOS_GUARDIAN',
      recipientRole: hubMeta.recipientRole || 'GUARDIAN',
      recipientTarget: resolvedChatId,
      incidentId: hubMeta.incidentId || null,
      docNumber: hubMeta.docNumber || null,
      subjectOrPreview: String(text || '').replace(/<[^>]+>/g, '').slice(0, 180),
      dedupKey: hubMeta.dedupKey || null,
      dedupWindowMs: hubMeta.dedupWindowMs || 25000,
      maxRetries: hubMeta.maxRetries ?? 1,
      payloadSnapshot: { chatId: resolvedChatId, text, parse_mode, reply_markup },
      metadata: hubMeta.metadata || {},
      executor: rawSend,
    });
  }

  /**
   * Nhóm 40 — Luồng 1 (Người thân Bảo hộ): Gửi Pin GPS thật + Thẻ SOS riêng (Duress-Safe tuyệt đối)
   */
  async sendGuardianSosAlert({
    chatId,
    incidentId,
    victimName,
    victimTelegramChatId = '',
    phone = '',
    location = null,
    medicalNotes = '',
    trackingUrl = '',
    covert = false,
  }) {
    const check = communicationHubService.enforceDuressPolicy({
      covert,
      channel: 'TELEGRAM',
      recipientTarget: chatId,
      victimTelegramChatId,
    });
    if (!check.allowed) {
      await communicationHubService.recordCommunicationLog({
        channel: 'TELEGRAM',
        direction: 'OUTBOUND',
        templateType: 'SOS_DURESS_COVERT',
        recipientRole: 'GUARDIAN',
        recipientTarget: String(chatId),
        incidentId,
        subjectOrPreview: 'Bị chặn bởi Tường lửa Duress (trùng Telegram nạn nhân)',
        status: 'BLOCKED_BY_DURESS',
        errorMessage: check.reason,
      });
      return { ok: false, blockedByDuress: true };
    }

    const hasRealGps =
      Number.isFinite(Number(location?.lat)) &&
      Number.isFinite(Number(location?.lng)) &&
      !(Number(location.lat) === 0 && Number(location.lng) === 0);
    const lat = hasRealGps ? Number(location.lat) : null;
    const lng = hasRealGps ? Number(location.lng) : null;
    const mapUrl = hasRealGps ? `https://www.google.com/maps?q=${lat},${lng}` : '';
    const refId = String(incidentId || 'SOS_LIVE');

    if (hasRealGps) {
      await this.sendLocation({ chatId, lat, lng }).catch(() => {});
    }

    const safeVictimName = escapeHtml(victimName || 'Người dùng SafeSolo');
    const safePhone = escapeHtml(phone || '');
    const safeMedical = escapeHtml(medicalNotes || 'Xem chi tiết bằng nút ICE bên dưới');
    const safeRefId = escapeHtml(refId);

    const text = covert
      ? [
          `🔇🚨 <b>[CẢNH BÁO BÍ MẬT] NẠN NHÂN ĐANG BỊ KHỐNG CHẾ!</b>`,
          ``,
          `⛔ <b>TUYỆT ĐỐI KHÔNG GỌI ĐIỆN HOẶC NHẮN TIN CHO NẠN NHÂN!</b>`,
          `👤 <b>Người thân:</b> ${safeVictimName}`,
          hasRealGps
            ? `📍 <b>Vị trí trực tiếp:</b> <a href="${mapUrl}">${lat.toFixed(5)}, ${lng.toFixed(5)}</a>`
            : `📍 <b>Vị trí:</b> Đang cập nhật GPS`,
          `⏱️ <b>Thời điểm:</b> ${formatVnTime(new Date())}`,
          `🆔 <b>Mã sự cố:</b> <code>${safeRefId}</code>`,
          ``,
          `<i>Hãy báo ngay Công an 113 và bấm nút bên dưới để xác nhận với Trung tâm TOC!</i>`,
        ].join('\n')
      : [
          `🚨 <b>[SAFESOLO] CẢNH BÁO KHẨN CẤP TỪ NGƯỜI THÂN!</b>`,
          ``,
          `👤 <b>Nạn nhân:</b> ${safeVictimName}`,
          safePhone ? `📞 <b>SĐT:</b> <code>${safePhone}</code>` : '',
          `🏥 <b>Y tế khẩn:</b> ${safeMedical}`,
          hasRealGps
            ? `📍 <b>Hiện trường:</b> <a href="${mapUrl}">GPS (${lat.toFixed(5)}, ${lng.toFixed(5)})</a>`
            : `📍 <b>Hiện trường:</b> Chưa định vị được GPS`,
          `⏱️ <b>Thời điểm:</b> ${formatVnTime(new Date())}`,
          `🆔 <b>Mã ca:</b> <code>${safeRefId}</code>`,
          ``,
          `<i>👇 Vui lòng bấm xác nhận ngay để Trung tâm 115 TOC nắm tình hình:</i>`,
        ]
          .filter(Boolean)
          .join('\n');

    const linkRow = [];
    if (hasRealGps) linkRow.push({ text: '🗺️ Google Maps', url: mapUrl });
    if (trackingUrl && /^https?:\/\//i.test(trackingUrl) && !trackingUrl.includes('localhost')) {
      linkRow.push({ text: '🛰️ Theo dõi Live', url: trackingUrl });
    }

    return this.sendMessage({
      chatId,
      text,
      parse_mode: 'HTML',
      reply_markup: {
        inline_keyboard: [
          [
            {
              text: '✅ Tôi Đã Nắm Thông Tin (Đang Tới)',
              callback_data: signCallbackData('guardian_ack', `${refId}:ACK_EN_ROUTE`),
            },
          ],
          [
            {
              text: '🚑 Nhờ 115 Hỗ Trợ Gấp',
              callback_data: signCallbackData('guardian_ack', `${refId}:ACK_NEED_115`),
            },
            {
              text: '📋 Hồ Sơ Y Tế ICE',
              callback_data: signCallbackData('guardian_ice', refId),
            },
          ],
          ...(linkRow.length ? [linkRow] : []),
        ],
      },
      hubMeta: {
        templateType: covert ? 'SOS_DURESS_COVERT' : 'SOS_GUARDIAN',
        recipientRole: 'GUARDIAN',
        incidentId: refId,
        dedupKey: `tg:guardian:${refId}:${chatId}`,
      },
    });
  }

  /**
   * Nhóm 40 — Luồng 2 (Chỉ Huy TOC RBAC): Gửi Thẻ Tác chiến kèm 4 Nút Điều Hành Trực Tiếp trên Telegram
   */
  async sendTocTacticalSosAlert({
    incidentId,
    victimName,
    incidentType = 'SOS_EMERGENCY',
    severityLevel = 'P1_CRITICAL',
    location = null,
    address = '',
    medicalNotes = '',
    covert = false,
    ambushScore = null,
    topHeroSummary = '',
  }) {
    const bindings = await communicationHubService.listActiveTocBindings();
    const targetChats = new Set(
      bindings
        .filter((b) => b.isActive && b.notifyP1Sos !== false)
        .map((b) => String(b.telegramChatId).trim())
        .filter(Boolean),
    );
    if (process.env.TELEGRAM_CHAT_ID) {
      targetChats.add(String(process.env.TELEGRAM_CHAT_ID).trim());
    }
    if (targetChats.size === 0) {
      return { ok: false, skipped: true, deliveredCount: 0 };
    }

    const refId = String(incidentId || 'SOS_LIVE');
    const hasRealGps =
      Number.isFinite(Number(location?.lat)) &&
      Number.isFinite(Number(location?.lng)) &&
      !(Number(location.lat) === 0 && Number(location.lng) === 0);
    const mapUrl = hasRealGps ? `https://www.google.com/maps?q=${location.lat},${location.lng}` : '';

    const text = [
      covert
        ? `🔇🎖️ <b>[TOC COMMAND · P0 SILENT DURESS] CA BỊ KHỐNG CHẾ!</b>`
        : `🚨🎖️ <b>[TOC COMMAND · ${severityLevel}] CA KHẨN CẤP MỚI!</b>`,
      ``,
      `🆔 <b>Mã ca:</b> <code>${refId}</code>`,
      `👤 <b>Nạn nhân:</b> ${victimName || 'Người dùng SafeSolo'} · Loại: <b>${incidentType}</b>`,
      `📍 <b>Vị trí:</b> ${address || (hasRealGps ? `${Number(location.lat).toFixed(5)}, ${Number(location.lng).toFixed(5)}` : 'Chưa có GPS')}`,
      `🏥 <b>Y tế:</b> ${medicalNotes || 'Chưa cập nhật'}`,
      ambushScore != null ? `🤖 <b>ML-5 Nghi bẫy:</b> <b>${ambushScore}/100</b>${ambushScore >= 60 ? ' (⚠️ Bắt buộc Buddy-Pair)' : ''}` : '',
      topHeroSummary ? `🛡️ <b>ML-4 Đề xuất:</b> ${topHeroSummary}` : '',
      covert ? `⛔ <i>LƯU Ý: CẤM HÚ CÒI 100dB · CẤM GỌI NẠN NHÂN · PHỐI HỢP 113</i>` : '',
      `⏱️ <b>Thời điểm:</b> ${formatVnTime(new Date())}`,
    ]
      .filter(Boolean)
      .join('\n');

    const reply_markup = {
      inline_keyboard: [
        [
          { text: '🛡️ Điều Hiệp Sĩ (ML-4)', callback_data: `toc_cmd:dispatch:${refId}` },
          { text: '📡 Mở Vòng 2 (5km)', callback_data: `toc_cmd:expand:${refId}` },
        ],
        [
          { text: '🚑 Tiền báo 115 + BB-115', callback_data: `toc_cmd:sbar115:${refId}` },
          { text: '🔒 Nhận Khóa Ca', callback_data: `toc_cmd:claim:${refId}` },
        ],
        ...(mapUrl ? [[{ text: '🗺️ Mở Google Maps Hiện Trường', url: mapUrl }]] : []),
      ],
    };

    const settled = await Promise.allSettled(
      [...targetChats].map((chatId) =>
        this.sendMessage({
          chatId,
          text,
          parse_mode: 'HTML',
          reply_markup,
          hubMeta: {
            templateType: 'TOC_COMMAND',
            recipientRole: 'TOC_ADMIN',
            incidentId: refId,
            dedupKey: `tg:toc_sos:${refId}:${chatId}`,
          },
        }),
      ),
    );
    const deliveredCount = settled.filter((r) => r.status === 'fulfilled' && r.value?.ok).length;
    return { ok: deliveredCount > 0, deliveredCount, targetCount: targetChats.size };
  }

  /**
   * Đẩy Cảnh báo SLA Watchdog / Leo thang Vòng 2 / Hero Panic tới toàn bộ Chỉ huy TOC trên Telegram
   */
  async sendSlaBreachTocAlert({ incidentId, category = 'P1_DISPATCH_SLA', title, elapsedLabel = '', isHeroPanic = false }) {
    const bindings = await communicationHubService.listActiveTocBindings();
    const targetChats = new Set(
      bindings
        .filter((b) => b.isActive && (isHeroPanic ? b.notifyHeroPanic !== false : b.notifySlaBreaches !== false))
        .map((b) => String(b.telegramChatId).trim())
        .filter(Boolean),
    );
    if (process.env.TELEGRAM_CHAT_ID) {
      targetChats.add(String(process.env.TELEGRAM_CHAT_ID).trim());
    }
    if (!targetChats.size) return { ok: false, skipped: true };

    const refId = String(incidentId || '');
    const text = [
      isHeroPanic
        ? `🆘🚨 <b>[HERO PANIC KHẨN CẤP] HIỆP SĨ ĐANG GẶP NGUY HIỂM TẠI HIỆN TRƯỜNG!</b>`
        : `⏱️⚠️ <b>[SLA WATCHDOG · ${category}] CẢNH BÁO VƯỢT NGƯỠNG XỬ LÝ!</b>`,
      ``,
      `📌 <b>Chi tiết:</b> ${title}`,
      elapsedLabel ? `⏳ <b>Thời gian:</b> <code>${elapsedLabel}</code>` : '',
      refId ? `🆔 <b>Mã hồ sơ:</b> <code>${refId}</code>` : '',
      `🕒 <b>Ghi nhận:</b> ${formatVnTime(new Date())}`,
    ]
      .filter(Boolean)
      .join('\n');

    const reply_markup = refId
      ? {
          inline_keyboard: [
            [
              { text: '📡 Mở Vòng 2 (5km)', callback_data: `toc_cmd:expand:${refId}` },
              { text: '🚑 Tiền báo 115 + BB-115', callback_data: `toc_cmd:sbar115:${refId}` },
            ],
          ],
        }
      : undefined;

    const settled = await Promise.allSettled(
      [...targetChats].map((chatId) =>
        this.sendMessage({
          chatId,
          text,
          parse_mode: 'HTML',
          reply_markup,
          hubMeta: {
            templateType: isHeroPanic ? 'HERO_PANIC' : 'SLA_BREACH_ALERT',
            recipientRole: 'TOC_ADMIN',
            incidentId: refId || null,
            dedupKey: `tg:sla:${category}:${refId}:${chatId}`,
            dedupWindowMs: 120000,
          },
        }),
      ),
    );
    return {
      ok: settled.some((r) => r.status === 'fulfilled' && r.value?.ok),
      deliveredCount: settled.filter((r) => r.status === 'fulfilled' && r.value?.ok).length,
    };
  }

  /**
   * Thông báo Văn bản Ký số (`QĐ-KYC`, `GCN-NH`, `BB-115`, `P-YT`) trực tiếp qua Telegram kèm nút QR xác thực
   */
  async sendOfficialDocumentNotice({ chatId, document }) {
    if (!chatId || !document) return { ok: false, skipped: true };
    const verifyUrl = `${getPublicWebBaseUrl()}/verify-doc/${encodeURIComponent(document.docNumber)}`;
    const text = [
      `📜 <b>[SAFESOLO TOC] VĂN BẢN KÝ SỐ ĐIỆN TỬ MỚI</b>`,
      ``,
      `🔖 <b>Số hiệu:</b> <code>${document.docNumber}</code>`,
      `📄 <b>Tiêu đề:</b> ${document.title}`,
      `✍️ <b>Người ký:</b> ${document.signedBy?.name || 'Ban Chỉ Huy TOC'}`,
      `🔐 <b>Mã băm SHA-256:</b> <code>${String(document.contentHash || '').slice(0, 16)}...</code>`,
    ].join('\n');

    const isPublicUrl = /^https?:\/\//i.test(verifyUrl) && !verifyUrl.includes('localhost');
    return this.sendMessage({
      chatId,
      text,
      parse_mode: 'HTML',
      reply_markup: isPublicUrl
        ? { inline_keyboard: [[{ text: '🔐 Xác thực Văn bản Ký số (QR)', url: verifyUrl }]] }
        : undefined,
      hubMeta: {
        templateType: 'OFFICIAL_DOCUMENT',
        recipientRole: 'USER',
        docNumber: document.docNumber,
        dedupKey: `tg:doc:${document.docNumber}:${chatId}`,
        dedupWindowMs: 60000,
      },
    });
  }

  /**
   * Bộ điều phối phát lệnh SOS phân tách vai trò (Guardian riêng · TOC Commander riêng)
   */
  async broadcastSosAlert({
    incidentId,
    victimName,
    victimTelegramChatId = '',
    phone,
    location,
    medicalNotes,
    emergencyLogId,
    trackingUrl,
    guardianChatIds = [],
    covert = false,
    incidentType = 'SOS_EMERGENCY',
    severityLevel = 'P1_CRITICAL',
    ambushScore = null,
    topHeroSummary = '',
  }) {
    this.reloadConfig();
    const targetRef = String(incidentId || emergencyLogId || 'INC_SOS_LIVE');
    const cleanGuardians = [
      ...new Set(
        (Array.isArray(guardianChatIds) ? guardianChatIds : [])
          .map((id) => String(id || '').trim())
          .filter(Boolean),
      ),
    ];

    const [guardianSettled, tocRes] = await Promise.all([
      Promise.allSettled(
        cleanGuardians.map((chatId) =>
          this.sendGuardianSosAlert({
            chatId,
            incidentId: targetRef,
            victimName,
            victimTelegramChatId,
            phone,
            location,
            medicalNotes,
            trackingUrl,
            covert,
          }),
        ),
      ),
      this.sendTocTacticalSosAlert({
        incidentId: targetRef,
        victimName,
        incidentType,
        severityLevel,
        location,
        medicalNotes,
        covert,
        ambushScore,
        topHeroSummary,
      }),
    ]);

    const guardianDelivered = guardianSettled.filter(
      (r) => r.status === 'fulfilled' && r.value && r.value.ok,
    ).length;
    const totalDelivered = guardianDelivered + Number(tocRes?.deliveredCount || 0);
    const totalTargets = cleanGuardians.length + Number(tocRes?.targetCount || 0);

    if (totalTargets === 0) {
      return { ok: false, skipped: true, error: 'Chưa có người bảo hộ hoặc cán bộ TOC nào liên kết Telegram' };
    }
    return {
      ok: totalDelivered > 0,
      deliveredCount: totalDelivered,
      guardianDelivered,
      tocDelivered: Number(tocRes?.deliveredCount || 0),
      targetCount: totalTargets,
    };
  }

  async sendSosCancelledNotice({ guardianChatIds = [], victimName, isFalseAlarm = true, incidentId = '' }) {
    this.reloadConfig();
    const bindings = await communicationHubService.listActiveTocBindings();
    const targets = new Set([
      ...(Array.isArray(guardianChatIds) ? guardianChatIds : []).map((id) => String(id || '').trim()).filter(Boolean),
      ...bindings.filter((b) => b.isActive).map((b) => String(b.telegramChatId).trim()),
      ...(process.env.TELEGRAM_CHAT_ID ? [String(process.env.TELEGRAM_CHAT_ID).trim()] : []),
    ]);
    if (!targets.size) return { ok: false, skipped: true };

    const headline = isFalseAlarm
      ? `✅ <b>[HỦY BÁO ĐỘNG NHẦM]</b> ${victimName || 'Người thân'} đã xác nhận AN TOÀN.`
      : `✅ <b>[ĐÃ KẾT THÚC SỰ CỐ AN TOÀN]</b> ${victimName || 'Người thân'} hiện đã an toàn / đã bàn giao 115.`;
    const text = [
      headline,
      incidentId ? `🆔 Mã sự cố: <code>${incidentId}</code>` : '',
      `⏱️ Thời gian: ${formatVnTime(new Date())}`,
    ]
      .filter(Boolean)
      .join('\n');

    const settled = await Promise.allSettled(
      [...targets].map((chatId) =>
        this.sendMessage({
          chatId,
          text,
          parse_mode: 'HTML',
          hubMeta: {
            templateType: 'ALL_CLEAR',
            recipientRole: 'GUARDIAN',
            incidentId: incidentId || null,
          },
        }),
      ),
    );
    const deliveredCount = settled.filter((r) => r.status === 'fulfilled' && r.value?.ok).length;
    return { ok: deliveredCount > 0, deliveredCount };
  }

  async sendOtp(targetIdentifier, otpCode, recipientName = 'Bạn') {
    this.reloadConfig();
    const resolvedChatId = await this.resolveChatId(targetIdentifier);
    const text = [
      `🛡️ <b>SafeSolo Guardian Security</b>`,
      ``,
      `Xin chào <b>${recipientName}</b>,`,
      `Mã xác minh OTP đăng nhập SafeSolo của bạn là:`,
      `👉 <code>${otpCode}</code> 👈`,
      ``,
      `⏱️ <i>Mã có hiệu lực trong 5 phút. Tuyệt đối không chia sẻ cho bất kỳ ai.</i>`,
    ].join('\n');

    this.mockInbox.unshift({ chatId: resolvedChatId, recipientName, otpCode, text, timestamp: new Date().toISOString() });
    if (this.mockInbox.length > 50) this.mockInbox.pop();

    if (this.isConfigured && resolvedChatId && /^-?\d+$/.test(resolvedChatId)) {
      const result = await this._callTelegramApi('sendMessage', {
        chat_id: resolvedChatId,
        text,
        parse_mode: 'HTML',
        reply_markup: this.getMainMenuKeyboard('USER'),
      });
      return { success: result?.ok ?? true, channel: 'telegram-live', chatId: resolvedChatId, telegramResult: result };
    }
    return {
      success: true,
      channel: 'telegram-sandbox',
      chatId: resolvedChatId,
      otpPreview: otpCode,
      message: `Đã gửi mã xác thực qua Telegram Bot (@${this.botUsername}).`,
      botLink: `https://t.me/${this.botUsername}?start=otp`,
    };
  }

  async sendPasswordResetCode(targetIdentifier, resetCode, recipientName = 'Bạn') {
    this.reloadConfig();
    const resolvedChatId = await this.resolveChatId(targetIdentifier);
    const text = [
      `🔐 <b>[SAFESOLO] KHÔI PHỤC MẬT KHẨU TÀI KHOẢN</b>`,
      ``,
      `Xin chào <b>${recipientName}</b>, mã khôi phục 6 số của bạn là:`,
      `👉 <code>${resetCode}</code> 👈`,
      `⏱️ <i>Hiệu lực 15 phút. Tuyệt đối không chia sẻ mã này.</i>`,
    ].join('\n');

    this.mockInbox.unshift({ chatId: resolvedChatId, recipientName, resetCode, text, timestamp: new Date().toISOString() });
    if (this.mockInbox.length > 50) this.mockInbox.pop();

    if (this.isConfigured && resolvedChatId && /^-?\d+$/.test(resolvedChatId)) {
      const result = await this._callTelegramApi('sendMessage', {
        chat_id: resolvedChatId,
        text,
        parse_mode: 'HTML',
      });
      return { success: result?.ok ?? true, channel: 'telegram-live', chatId: resolvedChatId, telegramResult: result };
    }
    return {
      success: true,
      channel: 'telegram-sandbox',
      chatId: resolvedChatId,
      resetCodePreview: resetCode,
      message: `Đã gửi mã khôi phục mật khẩu qua Telegram Bot (@${this.botUsername}).`,
    };
  }

  async sendCheckinReminder(user, minutesUntilDeadline) {
    this.reloadConfig();
    const chatId = await this.resolveChatId(user.telegramChatId || user.telegramUsername);
    if (!chatId || !/^-?\d+$/.test(chatId)) return { success: false, error: 'No numerical chatId' };

    const text = [
      `⏰ <b>[SAFESOLO] NHẮC NHỞ ĐIỂM DANH BÌNH AN</b>`,
      ``,
      user.telegramCustomPrompt ? `💌 <i>"${user.telegramCustomPrompt}"</i>\n` : '',
      `Xin chào <b>${user.fullName || 'bạn'}</b>, còn khoảng <b>${Math.max(1, Math.round(minutesUntilDeadline))} phút</b> tới mốc an toàn (${formatVnTime(user.nextDeadline)}).`,
      `Bấm nút bên dưới để xác nhận bạn vẫn ổn nhé:`,
    ]
      .filter(Boolean)
      .join('\n');

    const res = await this._callTelegramApi('sendMessage', {
      chat_id: chatId,
      text,
      parse_mode: 'HTML',
      reply_markup: {
        inline_keyboard: [
          [
            { text: '💚 Tôi Bình An (Check-in Ngay)', callback_data: `checkin:${user._id}` },
            { text: '💤 Hoãn 1 giờ', callback_data: `snooze:${user._id}:60` },
          ],
          [{ text: '🚨 Phát Báo Động SOS Khẩn Cấp', callback_data: `sos:${user._id}` }],
        ],
      },
    });
    return { success: res?.ok ?? false, result: res };
  }

  async sendCheckinWarning(user, overdueMinutes) {
    this.reloadConfig();
    const chatId = await this.resolveChatId(user.telegramChatId || user.telegramUsername);
    if (!chatId || !/^-?\d+$/.test(chatId)) return { success: false, error: 'No numerical chatId' };

    const text = [
      `⚠️ <b>[SAFESOLO] BẠN ĐÃ QUÁ HẠN ĐIỂM DANH ${overdueMinutes} PHÚT!</b>`,
      ``,
      `<b>${user.fullName}</b> ơi! Nếu không có phản hồi, SafeSolo sẽ thông báo cho Người bảo hộ của bạn.`,
      `Bấm nút bên dưới ngay nếu bạn vẫn bình an:`,
    ].join('\n');

    const res = await this._callTelegramApi('sendMessage', {
      chat_id: chatId,
      text,
      parse_mode: 'HTML',
      reply_markup: {
        inline_keyboard: [
          [{ text: '✅ TÔI AN TOÀN (HỦY CẢNH BÁO)', callback_data: `checkin:${user._id}` }],
          [{ text: '🆘 CẦN CỨU HỘ KHẨN CẤP (SOS)', callback_data: `sos:${user._id}` }],
        ],
      },
    });
    return { success: res?.ok ?? false, result: res };
  }

  async sendEmergencyAlert(chatId, alertData) {
    return this.sendGuardianSosAlert({
      chatId,
      incidentId: alertData.incidentId || 'SOS_DIRECT',
      victimName: alertData.victimName,
      phone: alertData.phone || '',
      location: alertData.location || null,
      medicalNotes: alertData.status || '',
      covert: Boolean(alertData.covert),
    });
  }

  /**
   * Xử lý Callback Query (Inline Buttons) — Có Chống Trùng + RBAC Nghiêm Ngặt + Zero-Mock
   */
  async handleCallbackQuery(cbQuery) {
    const id = cbQuery.id;
    const rawData = String(cbQuery.data || '').trim();
    const verifiedCb = verifyCallbackData(rawData);
    if (!verifiedCb.valid) {
      await this._callTelegramApi('answerCallbackQuery', {
        callback_query_id: id,
        text: '⛔ Chữ ký nút tương tác không hợp lệ hoặc đã bị sửa đổi.',
        show_alert: true,
      });
      return { ok: false, invalidSignature: true, reason: verifiedCb.reason };
    }
    const data = verifiedCb.payload;
    const chatId = cbQuery.message?.chat?.id ? String(cbQuery.message.chat.id) : String(cbQuery.from?.id || '');
    const messageId = cbQuery.message?.message_id;
    const fromId = String(cbQuery.from?.id || chatId);

    // Chống bấm đúp callback trong 2 giây
    const cbKey = `${fromId}:${data}`;
    const nowMs = Date.now();
    if (this.recentCallbacks.get(cbKey) > nowMs) {
      await this._callTelegramApi('answerCallbackQuery', { callback_query_id: id, text: 'Đang xử lý...' });
      return { ok: true, deduped: true };
    }
    this.recentCallbacks.set(cbKey, nowMs + 2000);
    if (this.recentCallbacks.size > 300) this.recentCallbacks.clear();

    const User = require('../models/User');

    // 0. NHÓM 42 SUPER-BOT 3.0 CALLBACKS (tg_sess, tg_qr, tg_login, tg_logout, tg_med, tg_ice, tg_fam, tg_notify, tg_sec)
    const superBotRes = await telegramSuperBotHandlers.handleSuperBotCallback(this, cbQuery, {
      id,
      data,
      chatId,
      messageId,
      fromId,
    });
    if (superBotRes !== null) {
      return superBotRes;
    }

    // A. LỆNH CHỈ HUY TOC TRỰC TIẾP TRÊN TELEGRAM (toc_cmd:<action>:<incidentId>) — BẮT BUỘC XÁC THỰC RBAC
    if (data.startsWith('toc_cmd:')) {
      const [, action, incidentId] = data.split(':');
      const binding = await communicationHubService.getTocBindingByChatId(fromId);
      if (!binding || !['superadmin', 'dispatcher'].includes(binding.role)) {
        await this._callTelegramApi('answerCallbackQuery', {
          callback_query_id: id,
          text: '⛔ Từ chối: Tài khoản Telegram này chưa được cấp quyền Chỉ huy TOC!',
          show_alert: true,
        });
        return { ok: false, unauthorized: true, action: 'toc_cmd_denied' };
      }

      const adminActor = {
        id: binding.adminId,
        name: binding.name,
        email: binding.email,
        role: binding.role,
        badgeNumber: binding.badgeNumber,
      };

      try {
        let feedbackText = 'Đã thực thi lệnh TOC!';
        if (action === 'claim') {
          const tocSocket = require('../sockets/tocSocket');
          const claimRes = tocSocket.claimCaseInternal({
            entityType: 'INCIDENT',
            entityId: incidentId,
            operator: adminActor,
            forceTakeover: binding.role === 'superadmin',
          });
          feedbackText = claimRes.ok
            ? `🔒 Đã khóa tiếp nhận ca ${incidentId.slice(0, 8)} cho ${binding.name}!`
            : `⚠️ Ca đang do ${claimRes.claimedBy?.operatorName || 'cán bộ khác'} xử lý!`;
        } else {
          const aiIncidentCommanderService = require('./aiIncidentCommanderService');
          const actionMap = {
            dispatch: 'SOP_DISPATCH_TOP_HEROES',
            expand: 'SOP_EXPAND_RING2_BUDDY',
            sbar115: 'SOP_PREALERT_HOSPITAL_115',
            resolve: 'SOP_RESOLVE_ALL_CLEAR',
          };
          const sopCode = actionMap[action] || 'SOP_DISPATCH_TOP_HEROES';
          const execRes = await aiIncidentCommanderService.executeRealSopAction(
            incidentId,
            sopCode,
            adminActor,
            { note: `Thực thi trực tiếp từ Telegram TOC (${binding.badgeNumber})` },
          );
          feedbackText = execRes.summaryMessage || `✅ Hoàn tất ${sopCode} từ Telegram TOC!`;
        }

        await communicationHubService.recordCommunicationLog({
          channel: 'TELEGRAM',
          direction: 'INBOUND_ACTION',
          templateType: 'TOC_COMMAND',
          recipientRole: 'TOC_ADMIN',
          recipientTarget: fromId,
          recipientMasked: `${binding.name} (${binding.badgeNumber})`,
          incidentId,
          subjectOrPreview: `[Telegram TOC] ${action.toUpperCase()} -> ${feedbackText}`,
          status: 'ACKNOWLEDGED',
          ackAction: `TOC_${action.toUpperCase()}`,
          acknowledgedBy: binding.name,
          acknowledgedAt: new Date(),
        });

        await this._callTelegramApi('answerCallbackQuery', {
          callback_query_id: id,
          text: feedbackText.slice(0, 190),
          show_alert: true,
        });
        await this.sendMessage({
          chatId,
          text: `✅ <b>[XÁC NHẬN LỆNH TOC]</b>\n👤 Chỉ huy: <b>${binding.name}</b> (<code>${binding.badgeNumber}</code>)\n🆔 Ca: <code>${incidentId}</code>\n📌 Kết quả: ${feedbackText}`,
          parse_mode: 'HTML',
        });
        return { ok: true, action: `toc_cmd_${action}`, incidentId };
      } catch (err) {
        await this._callTelegramApi('answerCallbackQuery', {
          callback_query_id: id,
          text: `⚠️ Lỗi lệnh TOC: ${err.message}`,
          show_alert: true,
        });
        return { ok: false, error: err.message };
      }
    }

    // B. GUARDIAN 1-TAP ACK (guardian_ack:<inc>:<status>)
    if (data.startsWith('guardian_ack:')) {
      const [, targetIdOrToken, ackStatus = 'ACK_EN_ROUTE'] = data.split(':');
      const emergencyService = require('./emergencyService');
      const guardianName = cbQuery.from?.first_name
        ? `${cbQuery.from.first_name}${cbQuery.from.last_name ? ' ' + cbQuery.from.last_name : ''}`
        : `Người bảo hộ (${fromId})`;

      try {
        await emergencyService.recordGuardianAck(targetIdOrToken, {
          ackStatus,
          guardianName,
          channel: 'TELEGRAM_INLINE',
          note: `Phản hồi 1-chạm từ Telegram (${ackStatus})`,
        });
      } catch (_) {}

      await communicationHubService.markLogAcknowledged({
        incidentId: targetIdOrToken,
        ackAction: ackStatus,
        acknowledgedBy: guardianName,
      });
      await communicationHubService.recordCommunicationLog({
        channel: 'TELEGRAM',
        direction: 'INBOUND_ACTION',
        templateType: 'SOS_GUARDIAN',
        recipientRole: 'GUARDIAN',
        recipientTarget: fromId,
        recipientMasked: guardianName,
        incidentId: targetIdOrToken,
        subjectOrPreview: `Người thân ${guardianName} bấm ${ackStatus} trên Telegram`,
        status: 'ACKNOWLEDGED',
        ackAction: ackStatus,
        acknowledgedBy: guardianName,
        acknowledgedAt: new Date(),
      });

      try {
        const { emitTocEvent } = require('../sockets/tocSocket');
        emitTocEvent('GUARDIAN_TELEGRAM_ACK', {
          incidentId: targetIdOrToken,
          guardianName,
          ackStatus,
          message:
            ackStatus === 'ACK_NEED_115'
              ? `🚨 Người thân ${guardianName} báo qua Telegram: CẦN 115 KHẨN CẤP!`
              : `✅ Người thân ${guardianName} đã xác nhận nắm thông tin trên Telegram.`,
        });
      } catch (_) {}

      await this._callTelegramApi('answerCallbackQuery', {
        callback_query_id: id,
        text: ackStatus === 'ACK_NEED_115'
          ? '🚨 Đã báo TOC ưu tiên hỗ trợ 115 khẩn cấp!'
          : '✅ Đã ghi nhận bạn đang xử lý / tới hiện trường!',
        show_alert: false,
      });

      if (chatId && messageId) {
        const ackFooter =
          ackStatus === 'ACK_NEED_115'
            ? `\n\n🚑 <b>ĐÃ BÁO TOC CẦN 115 KHẨN</b> bởi ${guardianName} lúc ${formatVnTime(new Date())}`
            : `\n\n✅ <b>ĐÃ XÁC NHẬN ĐANG XỬ LÝ</b> bởi ${guardianName} lúc ${formatVnTime(new Date())}`;
        await this._callTelegramApi('editMessageText', {
          chat_id: chatId,
          message_id: messageId,
          text: `${cbQuery.message?.text || 'Cảnh báo SOS SafeSolo'}${ackFooter}`,
          parse_mode: 'HTML',
        }).catch(() => {});
      }
      return { ok: true, action: 'guardian_ack', ackStatus };
    }

    // C. XEM HỒ SƠ Y TẾ ICE NHÓM 36 TỪ NÚT TELEGRAM (guardian_ice:<inc>)
    if (data.startsWith('guardian_ice:')) {
      const incidentId = data.split(':')[1];
      let iceText = '📋 <b>HỒ SƠ Y TẾ KHẨN CẤP (ICE)</b>\nChưa tìm thấy thông tin y tế chi tiết cho mã ca này.';
      if (mongoose.connection.readyState === 1 && incidentId) {
        const RescueIncident = require('../models/RescueIncident');
        const { resolveRealMedicalSnapshot } = require('./guardianResolverService');
        const inc = await RescueIncident.findById(incidentId).lean().catch(() => null);
        if (inc) {
          const victim = inc.victimId ? await User.findById(inc.victimId).lean().catch(() => null) : null;
          const med = await resolveRealMedicalSnapshot(inc.victimId, victim || {}).catch(() => null);
          iceText = [
            `📋 <b>HỒ SƠ Y TẾ KHẨN CẤP (CHUẨN BỆNH VIỆN)</b>`,
            `👤 Nạn nhân: <b>${victim?.fullName || 'Nạn nhân SafeSolo'}</b>`,
            `🩸 Nhóm máu: <b>${med?.bloodType || 'Chưa rõ'}</b>${med?.bloodTypeVerified ? ' ✓ (Đã xét nghiệm)' : ''}`,
            `⛔ Dị ứng: <b>${med?.severeAllergies || med?.allergies || 'Chưa ghi nhận'}</b>${med?.hasEpiPen ? ' · Có EpiPen' : ''}`,
            `🩺 Bệnh nền: ${med?.conditions || 'Chưa ghi nhận'}`,
            `💊 Thuốc đang dùng: ${med?.medications || 'Chưa ghi nhận'}`,
            med?.implantedDevices ? `🫀 Thiết bị cấy ghép: <b>${med.implantedDevices}</b>` : '',
          ]
            .filter(Boolean)
            .join('\n');
        }
      }
      await this._callTelegramApi('answerCallbackQuery', { callback_query_id: id, text: 'Đã mở hồ sơ Y tế ICE' });
      await this.sendMessage({ chatId, text: iceText, parse_mode: 'HTML' });
      return { ok: true, action: 'guardian_ice_sent' };
    }

    // D. CHECK-IN 1 CHẠM
    if (data.startsWith('checkin:')) {
      const userId = data.split(':')[1];
      let user = userId && mongoose.connection.readyState === 1 ? await User.findById(userId).catch(() => null) : null;
      if (!user && mongoose.connection.readyState === 1) {
        user = await User.findOne({ telegramChatId: fromId }).catch(() => null);
      }
      if (!user) {
        await this._callTelegramApi('answerCallbackQuery', {
          callback_query_id: id,
          text: 'Chưa liên kết tài khoản SafeSolo! Gõ /start để lấy liên kết.',
          show_alert: true,
        });
        return { ok: true };
      }

      const now = new Date();
      const intervalMins = Number(user.timerIntervalMinutes || 720);
      user.lastCheckinTime = now;
      user.nextDeadline = new Date(now.getTime() + intervalMins * 60 * 1000);
      user.currentStatus = 'SAFE';
      user.deadmanStage = 0;
      user.lastReminderAt = null;
      user.lastWarningAt = null;
      await user.save();

      try {
        const { getIo } = require('../sockets/socketServer');
        const io = getIo();
        io?.to(`user:${user._id}`).emit('CHECKIN_CONFIRMED', {
          userId: user._id,
          currentStatus: 'SAFE',
          lastCheckinTime: user.lastCheckinTime,
          nextDeadline: user.nextDeadline,
        });
      } catch (_) {}

      await this._callTelegramApi('answerCallbackQuery', { callback_query_id: id, text: '✅ Điểm danh an toàn thành công!' });
      if (chatId && messageId) {
        await this._callTelegramApi('editMessageText', {
          chat_id: chatId,
          message_id: messageId,
          text: `✅ <b>ĐIỂM DANH AN TOÀN THÀNH CÔNG!</b> 💚\n👤 <b>${user.fullName}</b>\n🕒 Lúc: <b>${formatVnTime(now)}</b>\n⏱️ Mốc kế tiếp: <b>${formatVnTime(user.nextDeadline)}</b>`,
          parse_mode: 'HTML',
        });
      }
      return { ok: true, action: 'checkin_confirmed' };
    }

    // E. SNOOZE 1H
    if (data.startsWith('snooze:')) {
      const [, userId, minsRaw] = data.split(':');
      const snoozeMinutes = Number(minsRaw || 60);
      let user = userId ? await User.findById(userId).catch(() => null) : null;
      if (!user) user = await User.findOne({ telegramChatId: fromId }).catch(() => null);
      if (user) {
        const currentDeadline = user.nextDeadline ? new Date(user.nextDeadline).getTime() : Date.now();
        user.nextDeadline = new Date(Math.max(Date.now(), currentDeadline) + snoozeMinutes * 60 * 1000);
        user.currentStatus = 'SAFE';
        user.lastReminderAt = null;
        user.lastWarningAt = null;
        await user.save();
        await this._callTelegramApi('answerCallbackQuery', { callback_query_id: id, text: `💤 Đã hoãn thêm ${snoozeMinutes} phút!` });
        if (chatId && messageId) {
          await this._callTelegramApi('editMessageText', {
            chat_id: chatId,
            message_id: messageId,
            text: `💤 <b>ĐÃ GIA HẠN +${snoozeMinutes} PHÚT</b>\n⏱️ Mốc an toàn mới: <b>${formatVnTime(user.nextDeadline)}</b>.`,
            parse_mode: 'HTML',
          });
        }
      }
      return { ok: true, action: 'snooze_confirmed' };
    }

    // F. PHÁT SOS TỪ TELEGRAM
    if (data.startsWith('sos:')) {
      const userId = data.split(':')[1];
      let user = userId && userId !== 'direct' ? await User.findById(userId).catch(() => null) : null;
      if (!user) user = await User.findOne({ telegramChatId: fromId }).catch(() => null);
      if (user) {
        try {
          const { triggerSosForUser } = require('./sosService');
          const { getIo } = require('../sockets/socketServer');
          await triggerSosForUser(getIo(), user, { triggerSource: 'TELEGRAM_SOS_BUTTON' });
        } catch (e) {
          console.warn('[TelegramBotService] SOS trigger error:', e.message);
        }
        await this._callTelegramApi('answerCallbackQuery', {
          callback_query_id: id,
          text: '🚨 ĐÃ PHÁT TÍN HIỆU SOS KHẨN CẤP!',
          show_alert: true,
        });
        if (chatId && messageId) {
          await this._callTelegramApi('editMessageText', {
            chat_id: chatId,
            message_id: messageId,
            text: `🚨 <b>ĐÃ PHÁT TÍN HIỆU CẤP CỨU SOS!</b>\nHệ thống đã báo Người bảo hộ & Trung tâm 115 TOC kèm định vị GPS gần nhất của bạn.`,
            parse_mode: 'HTML',
          });
        }
      }
      return { ok: true, action: 'sos_triggered' };
    }

    // G. HIỆP SĨ NHẬN CA (ZERO IMPERSONATION · BẮT BUỘC KYC VERIFIED · CHỐNG TIER B ĐI LẺ NGHI BẪY)
    if (data.startsWith('accept_incident:')) {
      const incidentId = data.split(':')[1];
      const user = mongoose.connection.readyState === 1
        ? await User.findOne({ telegramChatId: fromId })
        : null;

      if (!user || !user.isKycVerified) {
        await this._callTelegramApi('answerCallbackQuery', {
          callback_query_id: id,
          text: '⛔ Từ chối: Bạn cần liên kết tài khoản Hiệp sĩ đã vượt qua thẩm định KYC 6 Ngạch để nhận ca!',
          show_alert: true,
        });
        return { ok: false, reason: 'HERO_KYC_REQUIRED' };
      }

      const radarService = require('./radarService');
      try {
        const acceptRes = await radarService.acceptRescueIncident(incidentId, user._id);
        await this._callTelegramApi('answerCallbackQuery', {
          callback_query_id: id,
          text: '🛡️ ĐÃ TIẾP NHẬN CA CỨU NẠN THÀNH CÔNG!',
          show_alert: true,
        });

        const inc = acceptRes.incident || {};
        const lat = inc.exactLat ?? inc.fuzzedLat;
        const lng = inc.exactLng ?? inc.fuzzedLng;
        const mapBtn =
          Number.isFinite(Number(lat)) && Number.isFinite(Number(lng))
            ? [{ text: '🗺️ Chỉ Đường GPS Hiện Trường', url: `https://www.google.com/maps?q=${lat},${lng}` }]
            : [];

        const acceptedText = [
          `🛡️ <b>ĐÃ TIẾP NHẬN NHIỆM VỤ CỨU HỘ!</b>`,
          ``,
          `👤 Hiệp sĩ: <b>${user.fullName}</b>`,
          `📍 Địa chỉ: <b>${inc.approxAddress || 'Xem bản đồ GPS bên dưới'}</b>`,
          `🏥 Ghi chú y tế: ${inc.medicalSnapshot?.emergencyNotes || inc.medicalSnapshot?.summary || 'Đang đồng bộ trên App'}`,
          `🔑 Mã xác thực 4 số sẽ hiển thị trên ứng dụng SafeSolo khi tiếp cận.`,
        ].join('\n');

        if (chatId && messageId) {
          await this._callTelegramApi('editMessageText', {
            chat_id: chatId,
            message_id: messageId,
            text: acceptedText,
            parse_mode: 'HTML',
            reply_markup: {
              inline_keyboard: [
                ...(mapBtn.length ? [mapBtn] : []),
                [
                  { text: '📍 Đã Tới Hiện Trường', callback_data: `hero_arrived:${incidentId}` },
                  { text: '🛡️ HeroShield An Toàn', callback_data: `heroshield_ok:${incidentId}` },
                ],
                [
                  { text: '⚡ Mở Tủ AED Gần Nhất', callback_data: `open_aed:nearest` },
                  { text: '🆘 HERO PANIC!', callback_data: `hero_panic:${incidentId}` },
                ],
              ],
            },
          });
        }
        return { ok: true, action: 'incident_accepted' };
      } catch (err) {
        await this._callTelegramApi('answerCallbackQuery', {
          callback_query_id: id,
          text: `⚠️ Không thể nhận ca: ${err.message}`,
          show_alert: true,
        });
        return { ok: false, error: err.message };
      }
    }

    // H. VÒNG ĐỜI HIỆP SĨ: ĐÃ TỚI HIỆN TRƯỜNG / HEROSHIELD CHECK-IN / HERO PANIC
    if (data.startsWith('hero_arrived:') || data.startsWith('heroshield_ok:') || data.startsWith('hero_panic:')) {
      const [evtType, incidentId] = data.split(':');
      const user = mongoose.connection.readyState === 1 ? await User.findOne({ telegramChatId: fromId }).lean() : null;
      const heroName = user?.fullName || cbQuery.from?.first_name || 'Hiệp sĩ SafeSolo';

      if (evtType === 'hero_arrived' && mongoose.connection.readyState === 1) {
        const RescueIncident = require('../models/RescueIncident');
        await RescueIncident.updateOne(
          { _id: incidentId },
          { $set: { status: 'ON_SCENE', heroArrivedAt: new Date() } },
        ).catch(() => {});
        await this._callTelegramApi('answerCallbackQuery', { callback_query_id: id, text: '📍 Đã báo TOC: Hiệp sĩ đã tới hiện trường!' });
      } else if (evtType === 'heroshield_ok') {
        await this._callTelegramApi('answerCallbackQuery', { callback_query_id: id, text: '🛡️ Đã ghi nhận Check-in An toàn HeroShield!' });
      } else if (evtType === 'hero_panic') {
        try {
          const { emitTocEvent } = require('../sockets/tocSocket');
          emitTocEvent('HERO_PANIC', {
            incidentId,
            heroName,
            message: `🆘 Hiệp sĩ ${heroName} vừa kích hoạt HERO PANIC qua Telegram tại ca ${incidentId}!`,
          });
        } catch (_) {}
        await this.sendSlaBreachTocAlert({
          incidentId,
          category: 'HERO_PANIC',
          title: `Hiệp sĩ ${heroName} kích hoạt PANIC tại ca ${incidentId} — Cần chi viện & báo 113 ngay!`,
          isHeroPanic: true,
        });
        await this._callTelegramApi('answerCallbackQuery', {
          callback_query_id: id,
          text: '🆘 ĐÃ BÁO ĐỘNG HERO PANIC KHẨN TỚI TRUNG TÂM TOC!',
          show_alert: true,
        });
      }

      await communicationHubService.recordCommunicationLog({
        channel: 'TELEGRAM',
        direction: 'INBOUND_ACTION',
        templateType: evtType === 'hero_panic' ? 'HERO_PANIC' : 'HERO_DISPATCH',
        recipientRole: 'HERO',
        recipientTarget: fromId,
        recipientMasked: heroName,
        incidentId,
        subjectOrPreview: `Hiệp sĩ ${heroName} báo ${evtType} qua Telegram`,
        status: 'ACKNOWLEDGED',
        ackAction: evtType.toUpperCase(),
        acknowledgedBy: heroName,
        acknowledgedAt: new Date(),
      });
      return { ok: true, action: evtType };
    }

    // I. MỞ TỦ AED
    if (data.startsWith('open_aed:')) {
      const safePointService = require('./safePointService');
      const result = await safePointService.unlockSafePointCabinet('default', fromId, null, 'Cấp cứu ngừng tim AHA qua Telegram');
      await this._callTelegramApi('answerCallbackQuery', {
        callback_query_id: id,
        text: `MÃ OTP MỞ TỦ AED: ${result.unlockOtp}`,
        show_alert: true,
      });
      if (chatId && messageId) {
        await this._callTelegramApi('editMessageText', {
          chat_id: chatId,
          message_id: messageId,
          text: `⚡ <b>MỞ KHÓA TỦ MÁY SỐC TIM KHẨN CẤP!</b>\n🏥 Trạm: <b>${result.stationName}</b>\n🔑 Mã mở tủ 6 số: <code>${result.unlockOtp}</code> (Hiệu lực 5 phút)`,
          parse_mode: 'HTML',
        });
      }
      return { ok: true, action: 'aed_unlocked' };
    }

    return { ok: true };
  }

  /**
   * Xử lý Tin nhắn & Lệnh Slash (Deep-Link 1-Chạm · TOC Commander · Hero · User)
   */
  async handleWebhook(update) {
    if (!update) return { ok: true };
    if (update.callback_query) return this.handleCallbackQuery(update.callback_query);
    if (!update.message) return { ok: true };

    const msg = update.message;
    const chatId = String(msg.chat?.id || '');
    const text = (msg.text || '').trim();
    const fromName = msg.from?.first_name || 'Bạn';
    const username = msg.from?.username || '';
    const lower = text.toLowerCase();

    // Không tự động ghi đè telegramChatId theo username (chống chiếm đoạt tài khoản qua đổi @username).
    // Chỉ lưu map cache tạm thời và liên kết chính thức qua /start bind_<signedToken> hoặc QR claim.
    if (username && chatId) {
      this.userChatMap.set(username.toLowerCase(), chatId);
    }

    // 1. DEEP-LINK 1-CHẠM (/start bind_<nonce>_<sig>)
    if (lower.startsWith('/start bind_')) {
      const param = text.split(/\s+/)[1] || '';
      const consumed = communicationHubService.consumeTelegramBindToken(param);
      if (!consumed.valid) {
        await this.sendMessage({
          chatId,
          text: `⚠️ <b>Liên kết kết nối không hợp lệ hoặc đã hết hạn (15 phút).</b>\nVui lòng tạo lại mã liên kết mới từ Web Admin TOC hoặc ứng dụng SafeSolo.`,
          parse_mode: 'HTML',
        });
        return { ok: false, action: 'bind_failed', reason: consumed.reason };
      }

      if (consumed.targetType === 'TOC_ADMIN') {
        const binding = await communicationHubService.saveTocTelegramBinding({
          adminId: consumed.targetId,
          email: consumed.email,
          name: consumed.name,
          role: consumed.role,
          roleTitle: consumed.roleTitle,
          badgeNumber: consumed.badgeNumber,
          telegramChatId: chatId,
          telegramUsername: username,
        });

        await communicationHubService.recordCommunicationLog({
          channel: 'TELEGRAM',
          direction: 'INBOUND_ACTION',
          templateType: 'TOC_COMMAND',
          recipientRole: 'TOC_ADMIN',
          recipientTarget: chatId,
          recipientMasked: `${binding.name} (${binding.badgeNumber})`,
          subjectOrPreview: `Liên kết Telegram Chỉ huy TOC thành công (${binding.role})`,
          status: 'ACKNOWLEDGED',
          ackAction: 'TOC_BIND_SUCCESS',
          acknowledgedBy: binding.name,
          acknowledgedAt: new Date(),
        });

        await this.sendMessage({
          chatId,
          text: [
            `🎖️ <b>LIÊN KẾT BÀN CHỈ HUY TOC THÀNH CÔNG!</b>`,
            ``,
            `👤 Cán bộ: <b>${binding.name}</b>`,
            `🪪 Số hiệu: <code>${binding.badgeNumber}</code> · Quyền: <b>${binding.role.toUpperCase()}</b>`,
            `🆔 Chat ID: <code>${chatId}</code>`,
            ``,
            `Bạn sẽ nhận trực tiếp cảnh báo SOS P0/P1, vi phạm SLA và có thể bấm điều phối Hiệp sĩ / Tiền báo 115 ngay trên Telegram!`,
          ].join('\n'),
          parse_mode: 'HTML',
          reply_markup: this.getMainMenuKeyboard('TOC_ADMIN'),
        });
        return { ok: true, action: 'toc_bound', binding };
      }

      if (consumed.targetId && mongoose.connection.readyState === 1) {
        const User = require('../models/User');
        const updatedUser = await User.findByIdAndUpdate(
          consumed.targetId,
          { $set: { telegramChatId: chatId, ...(username ? { telegramUsername: username } : {}) } },
          { new: true },
        ).lean().catch(() => null);
        const persona = updatedUser?.isKycVerified ? 'HERO' : 'USER';
        await this.sendMessage({
          chatId,
          text: `✅ <b>ĐÃ LIÊN KẾT TÀI KHOẢN SAFESOLO 1-CHẠM THÀNH CÔNG!</b>\n👤 Tài khoản: <b>${updatedUser?.fullName || consumed.name || fromName}</b>\n🆔 Chat ID: <code>${chatId}</code>`,
          parse_mode: 'HTML',
          reply_markup: this.getMainMenuKeyboard(persona),
        });
        return { ok: true, action: 'user_bound' };
      }
    }

    // Xác định vai trò thật hiện tại
    const tocBinding = await communicationHubService.getTocBindingByChatId(chatId);
    let user = null;
    if (mongoose.connection.readyState === 1) {
      const User = require('../models/User');
      user = await User.findOne({ telegramChatId: chatId });
    }
    const isVerifiedHero = Boolean(user && user.isKycVerified);
    const activePersona = tocBinding ? 'TOC_ADMIN' : isVerifiedHero ? 'HERO' : user ? 'USER' : 'GUEST';

    // 1B. NHÓM 42 SUPER-BOT 3.0 COMMANDS & CONVERSATIONAL FSM (/start tgauth_..., /qr, /login, /logout, /meds, /ice, /family, /notify, /ask, /account)
    const superMsgRes = await telegramSuperBotHandlers.handleSuperBotMessage(this, msg, {
      chatId,
      text,
      lower,
      fromName,
      username,
      user,
      tocBinding,
      activePersona,
    });
    if (superMsgRes !== null) {
      return superMsgRes;
    }

    // 2. CÁC LỆNH CHỈ HUY TOC (RBAC VERIFIED)
    if (
      text === '🎖️ Bảng Chỉ Huy TOC' ||
      lower === '/toc' ||
      text === '⏱️ Kiểm Tra SLA 115' ||
      lower === '/sla'
    ) {
      if (!tocBinding) {
        await this.sendMessage({
          chatId,
          text: `⛔ <b>Chức năng Chỉ huy TOC yêu cầu liên kết tài khoản Admin.</b>\nVui lòng mở Web Admin SafeSolo → <b>Kênh Gmail &amp; Telegram Bot</b> → bấm <b>"Tạo Link Liên kết Telegram TOC"</b>.`,
          parse_mode: 'HTML',
        });
        return { ok: false, action: 'toc_unauthorized' };
      }

      const tocSlaWatchdogService = require('./tocSlaWatchdogService');
      const summary = await tocSlaWatchdogService.getExecutiveSummary();
      const sla = summary.sla;
      const breachLines = sla.breaches.slice(0, 5).map(
        (b, idx) => `${idx + 1}. <b>[${b.category}]</b> ${b.title} (<code>${b.elapsedLabel}</code>)`,
      );

      const tocReply = [
        `🎖️ <b>BẢNG CHỈ HUY SAFESOLO TOC — LIVE</b>`,
        `👤 Trực ca: <b>${tocBinding.name}</b> (<code>${tocBinding.badgeNumber}</code>)`,
        ``,
        `📊 <b>Chỉ số Sẵn sàng TOC:</b> <b>${summary.readinessScore}/100</b> (Policy v${summary.policyVersion})`,
        `⏱️ <b>Tuân thủ SLA Tổng:</b> <b>${sla.overallSlaScore}%</b>`,
        `   • P1 SOS (≤60s): <b>${sla.metrics.p1Dispatch.compliancePct}%</b>`,
        `   • KYC (≤24h): <b>${sla.metrics.kycTurnaround.compliancePct}%</b> (${sla.metrics.kycTurnaround.pendingCount} chờ)`,
        `   • Escrow (≤12h): <b>${sla.metrics.escrowAudit.compliancePct}%</b> (${sla.metrics.escrowAudit.pendingCount} chờ)`,
        `🚨 <b>SOS Đang mở:</b> <b>${summary.fleetAndUsers.activeSosCount}</b> · 🛡️ Hiệp sĩ KYC: <b>${summary.fleetAndUsers.verifiedHeroes}</b>`,
        `📜 <b>Kho Ký số:</b> ${summary.documentVault.totalSigned} văn bản (${summary.documentVault.chainValid ? '✅ SHA-256 Toàn vẹn' : '⚠️ Kiểm tra chuỗi'})`,
        ``,
        breachLines.length > 0
          ? `⚠️ <b>Cảnh báo Vi phạm SLA (${sla.breachCount}):</b>\n${breachLines.join('\n')}`
          : `✅ <b>Không có vi phạm SLA nào đang mở!</b>`,
      ].join('\n');

      await this.sendMessage({
        chatId,
        text: tocReply,
        parse_mode: 'HTML',
        reply_markup: this.getMainMenuKeyboard('TOC_ADMIN'),
      });
      return { ok: true, action: 'toc_dashboard_sent' };
    }

    if (text === '🚨 Ca SOS Đang Mở' || lower === '/cases') {
      if (!tocBinding) {
        await this.sendMessage({ chatId, text: '⛔ Yêu cầu liên kết tài khoản Chỉ huy TOC.' });
        return { ok: false, action: 'toc_unauthorized' };
      }
      const RescueIncident = require('../models/RescueIncident');
      const incidents = mongoose.connection.readyState === 1
        ? await RescueIncident.find({ status: { $in: ACTIVE_INCIDENT_STATUSES } }).sort({ createdAt: -1 }).limit(4).lean()
        : [];

      if (incidents.length === 0) {
        await this.sendMessage({
          chatId,
          text: `✅ <b>Hiện không có ca SOS nào đang mở trên hệ thống.</b>`,
          parse_mode: 'HTML',
          reply_markup: this.getMainMenuKeyboard('TOC_ADMIN'),
        });
        return { ok: true, action: 'toc_cases_empty' };
      }

      for (const inc of incidents) {
        await this.sendMessage({
          chatId,
          text: [
            `🚨 <b>[${inc.severityLevel || 'P1'}] ${inc.incidentType || 'SOS'}</b>`,
            `🆔 Mã ca: <code>${inc._id}</code> · Trạng thái: <b>${inc.status}</b>`,
            `📍 Địa chỉ: ${inc.approxAddress || 'Theo tọa độ GPS'}`,
            `⏱️ Mở lúc: ${formatVnTime(inc.createdAt)}`,
          ].join('\n'),
          parse_mode: 'HTML',
          reply_markup: {
            inline_keyboard: [
              [
                { text: '🛡️ Điều Hiệp Sĩ (ML-4)', callback_data: `toc_cmd:dispatch:${inc._id}` },
                { text: '📡 Mở Vòng 2', callback_data: `toc_cmd:expand:${inc._id}` },
              ],
              [
                { text: '🚑 Tiền báo 115 + BB-115', callback_data: `toc_cmd:sbar115:${inc._id}` },
                { text: '🔒 Nhận Khóa Ca', callback_data: `toc_cmd:claim:${inc._id}` },
              ],
            ],
          },
        });
      }
      return { ok: true, action: 'toc_cases_sent', count: incidents.length };
    }

    if (lower.startsWith('/case ')) {
      if (!tocBinding) {
        await this.sendMessage({ chatId, text: '⛔ Yêu cầu liên kết tài khoản Chỉ huy TOC.' });
        return { ok: false, action: 'toc_unauthorized' };
      }
      const incId = text.slice(6).trim();
      const aiIncidentCommanderService = require('./aiIncidentCommanderService');
      const brief = await aiIncidentCommanderService.buildLiveIncidentBriefing(incId).catch(() => null);
      if (!brief) {
        await this.sendMessage({ chatId, text: `Không tìm thấy hồ sơ ca nạn <code>${incId}</code>.`, parse_mode: 'HTML' });
        return { ok: false, action: 'case_not_found' };
      }
      const reply = [
        `🤖 <b>TÓM TẮT AI CHỈ HUY CA NẠN</b>`,
        `🆔 <code>${brief.incidentId}</code> · Playbook: <b>${brief.playbook?.labelVi}</b>`,
        `👤 Nạn nhân: <b>${brief.victimName}</b> · Độ tin cậy: <b>${brief.credibilityScore}%</b>`,
        `🩸 Nhóm máu: <b>${brief.multimodalAnalysis.medicalContext.bloodType}</b> · Dị ứng: <b>${brief.multimodalAnalysis.medicalContext.allergies}</b>`,
        brief.clinicalContraindications?.length
          ? `⛔ <b>Chống chỉ định thuốc:</b> ${brief.clinicalContraindications.join(' | ')}`
          : '',
        `⏱️ Golden Hour: ${brief.goldenHourPrognosis.advice}`,
      ]
        .filter(Boolean)
        .join('\n');
      await this.sendMessage({ chatId, text: reply, parse_mode: 'HTML' });
      return { ok: true, action: 'toc_case_brief_sent' };
    }

    if (text === '🛡️ Hiệp Sĩ Sẵn Sàng' || lower === '/heroes_online') {
      if (!tocBinding) {
        await this.sendMessage({ chatId, text: '⛔ Yêu cầu liên kết tài khoản Chỉ huy TOC.' });
        return { ok: false, action: 'toc_unauthorized' };
      }
      const User = require('../models/User');
      const heroes = mongoose.connection.readyState === 1
        ? await User.find({ isKycVerified: true, isActive: { $ne: false } })
            .select('fullName professionCategory heroRank isHeroReady')
            .limit(10)
            .lean()
        : [];
      const lines = heroes.length
        ? heroes.map((h, i) => `${i + 1}. <b>${h.fullName}</b> — ${TRACK_LABELS_VI[h.professionCategory] || h.professionCategory || 'Hiệp sĩ KYC'} ${h.isHeroReady !== false ? '🟢' : '⚪'}`)
        : ['Chưa có Hiệp sĩ KYC nào trực tuyến.'];
      await this.sendMessage({
        chatId,
        text: `🛡️ <b>ĐỘI NGŨ HIỆP SĨ ĐÃ XÁC THỰC KYC (${heroes.length})</b>\n\n${lines.join('\n')}`,
        parse_mode: 'HTML',
        reply_markup: this.getMainMenuKeyboard('TOC_ADMIN'),
      });
      return { ok: true, action: 'toc_heroes_sent' };
    }

    if (text === '📋 Hàng Đợi KYC' || lower === '/kyc_queue') {
      if (!tocBinding) {
        await this.sendMessage({ chatId, text: '⛔ Yêu cầu liên kết tài khoản Chỉ huy TOC.' });
        return { ok: false, action: 'toc_unauthorized' };
      }
      const KYCDocument = require('../models/KYCDocument');
      const pending = mongoose.connection.readyState === 1
        ? await KYCDocument.find({ status: 'PENDING' }).sort({ createdAt: 1 }).limit(8).lean()
        : [];
      const lines = pending.length
        ? pending.map((k, i) => `${i + 1}. <b>${k.fullName}</b> · ${TRACK_LABELS_VI[k.professionCategory] || k.professionCategory} · Nộp ${formatVnTime(k.createdAt)}`)
        : ['✅ Không có hồ sơ KYC nào đang tồn đọng.'];
      await this.sendMessage({
        chatId,
        text: `📋 <b>HÀNG ĐỢI THẨM ĐỊNH KYC 6 NGẠCH (${pending.length})</b>\n\n${lines.join('\n')}\n\n👉 Mở mục <b>/kyc</b> trên Web Admin để duyệt &amp; ký số QĐ-KYC.`,
        parse_mode: 'HTML',
        reply_markup: this.getMainMenuKeyboard('TOC_ADMIN'),
      });
      return { ok: true, action: 'toc_kyc_queue_sent' };
    }

    // 3. CHIA SẺ VỊ TRÍ GPS TỰ ĐỘNG ĐIỂM DANH
    if (msg.location) {
      const lat = msg.location.latitude;
      const lng = msg.location.longitude;
      const now = new Date();
      let cycleMins = 720;
      if (user) {
        cycleMins = Number(user.timerIntervalMinutes || 720);
        user.lastKnownLocation = { lat, lng, updatedAt: now };
        user.lastCheckinTime = now;
        user.nextDeadline = new Date(now.getTime() + cycleMins * 60 * 1000);
        user.currentStatus = 'SAFE';
        user.deadmanStage = 0;
        await user.save();
      }
      const mapUrl = `https://www.google.com/maps?q=${lat},${lng}`;
      await this.sendMessage({
        chatId,
        text: `📍 <b>ĐÃ ĐIỂM DANH QUA VỊ TRÍ GPS!</b> 💚\n🌐 <a href="${mapUrl}">${lat.toFixed(6)}, ${lng.toFixed(6)}</a>\n⏱️ Mốc an toàn tiếp theo: <b>${user?.nextDeadline ? formatVnTime(user.nextDeadline) : 'Đã cập nhật'}</b>`,
        parse_mode: 'HTML',
        reply_markup: this.getMainMenuKeyboard(activePersona),
      });
      return { ok: true, action: 'checkin_location_completed', chatId };
    }

    // 4. START / HELP
    if (lower.startsWith('/start') || lower.startsWith('/help')) {
      const roleBanner = tocBinding
        ? `🎖️ <b>Vai trò hiện tại: CHỈ HUY TOC (${tocBinding.name} · ${tocBinding.badgeNumber})</b>`
        : isVerifiedHero
          ? `🛡️ <b>Vai trò hiện tại: HIỆP SĨ CỨU HỘ KYC (${user.fullName})</b>`
          : user
            ? `👤 <b>Tài khoản đã liên kết: ${user.fullName}</b>${user.safeId ? ` (<code>${user.safeId}</code>)` : ''}`
            : `👋 <b>Chưa liên kết tài khoản SafeSolo</b>`;
      await this.sendMessage({
        chatId,
        text: [
          `🛡️ Chào mừng <b>${fromName}</b> đến với <b>Trợ lý An toàn SafeSolo</b>!`,
          roleBanner,
          `🆔 Mã Telegram: <code>${chatId}</code>`,
          ``,
          user || tocBinding
            ? `💡 Dùng bàn phím nhanh bên dưới hoặc gõ /qr, /checkin, /meds, /ice, /family, /notify, /ask${tocBinding ? ', /toc, /cases, /sla' : ''}.`
            : `🚀 Kết nối trong 2 giây: bấm <b>📱 Lấy Mã QR Quét App</b> để quét từ điện thoại hoặc <b>🔐 Đăng Nhập Tài Khoản</b> ngay tại đây!`,
        ].join('\n'),
        parse_mode: 'HTML',
        reply_markup: this.getMainMenuKeyboard(activePersona),
      });
      return { ok: true, action: 'start', chatId };
    }

    // 5. ĐIỂM DANH AN TOÀN
    if (text === '💚 Điểm Danh An Toàn' || lower.startsWith('/checkin')) {
      if (!user) {
        await this.sendMessage({
          chatId,
          text: `🔗 Tài khoản Telegram này chưa liên kết với ứng dụng SafeSolo.\nNhập Chat ID <code>${chatId}</code> trong mục Cài đặt trên App để bật điểm danh 1 chạm!`,
          parse_mode: 'HTML',
        });
        return { ok: true, action: 'checkin_unlinked' };
      }
      const now = new Date();
      const intervalMins = Number(user.timerIntervalMinutes || 720);
      user.lastCheckinTime = now;
      user.nextDeadline = new Date(now.getTime() + intervalMins * 60 * 1000);
      user.currentStatus = 'SAFE';
      user.deadmanStage = 0;
      await user.save();
      await this.sendMessage({
        chatId,
        text: `💚 <b>ĐIỂM DANH BÌNH AN THÀNH CÔNG!</b>\n👤 ${user.fullName} · Lúc ${formatVnTime(now)}\n⏱️ Mốc tiếp theo: <b>${formatVnTime(user.nextDeadline)}</b>`,
        parse_mode: 'HTML',
        reply_markup: this.getMainMenuKeyboard(activePersona),
      });
      return { ok: true, action: 'checkin_completed', chatId };
    }

    // 6. XEM TRẠNG THÁI
    if (text === '📊 Xem Trạng Thái' || text === '📊 Trạng Thái Trực Chiến' || lower.startsWith('/status')) {
      const statusIcon = !user || user.currentStatus === 'SAFE' ? '🟢 Bình An' : user.currentStatus === 'REMINDER' ? '🟡 Sắp Đến Hạn' : '🔴 Cảnh Báo';
      await this.sendMessage({
        chatId,
        text: [
          `📊 <b>TRẠNG THÁI AN TOÀN SAFESOLO</b>`,
          `👤 Tài khoản: <b>${tocBinding?.name || user?.fullName || fromName}</b>`,
          `🆔 Chat ID: <code>${chatId}</code>`,
          `🛡️ Trạng thái: <b>${statusIcon}</b>`,
          `🕒 Điểm danh gần nhất: <b>${user?.lastCheckinTime ? formatVnTime(user.lastCheckinTime) : 'Chưa có'}</b>`,
          `⏱️ Mốc an toàn tiếp theo: <b>${user?.nextDeadline ? formatVnTime(user.nextDeadline) : 'Chưa thiết lập'}</b>`,
          user?.batteryLevel != null ? `🔋 Pin điện thoại: <b>${user.batteryLevel}%</b>` : '',
        ]
          .filter(Boolean)
          .join('\n'),
        parse_mode: 'HTML',
        reply_markup: this.getMainMenuKeyboard(activePersona),
      });
      return { ok: true, action: 'status_displayed', chatId };
    }

    // 7. GIA HẠN 1 GIỜ
    if (text === '⏰ Gia Hạn 1 Giờ' || lower.startsWith('/snooze')) {
      if (user) {
        const cur = user.nextDeadline ? new Date(user.nextDeadline).getTime() : Date.now();
        user.nextDeadline = new Date(Math.max(Date.now(), cur) + 60 * 60 * 1000);
        user.currentStatus = 'SAFE';
        await user.save();
        await this.sendMessage({
          chatId,
          text: `💤 Đã gia hạn +1 giờ! Mốc an toàn mới: <b>${formatVnTime(user.nextDeadline)}</b>.`,
          parse_mode: 'HTML',
          reply_markup: this.getMainMenuKeyboard(activePersona),
        });
      }
      return { ok: true, action: 'snooze_completed', chatId };
    }

    // 8. SOS TỪ MENU
    if (text === '🆘 Báo Động SOS' || lower.startsWith('/sos')) {
      await this.sendMessage({
        chatId,
        text: `⚠️ <b>XÁC NHẬN PHÁT TÍN HIỆU CẤP CỨU SOS?</b>\nBấm nút đỏ bên dưới nếu bạn thực sự đang cần trợ giúp khẩn cấp:`,
        parse_mode: 'HTML',
        reply_markup: {
          inline_keyboard: [[{ text: '🚨 XÁC NHẬN PHÁT BÁO ĐỘNG CẤP CỨU', callback_data: `sos:${user?._id || 'direct'}` }]],
        },
      });
      return { ok: true, action: 'sos_confirm_prompt', chatId };
    }

    // 9. CA SOS LÂN CẬN CHO HIỆP SĨ (TIER-1 FUZZED · ZERO HARDCODED ADDRESS)
    if (text === '🚨 Ca SOS Lân Cận' || lower.startsWith('/nearby') || lower.startsWith('/radar')) {
      if (!isVerifiedHero && !tocBinding) {
        await this.sendMessage({
          chatId,
          text: `⛔ Chức năng Radar cứu nạn chỉ mở cho <b>Hiệp sĩ đã được xác thực KYC 6 Ngạch</b>.`,
          parse_mode: 'HTML',
        });
        return { ok: false, action: 'radar_kyc_required' };
      }

      const RescueIncident = require('../models/RescueIncident');
      const activeIncidents = mongoose.connection.readyState === 1
        ? await RescueIncident.find({ status: { $in: ACTIVE_INCIDENT_STATUSES } }).sort({ createdAt: -1 }).limit(3).lean()
        : [];

      if (!activeIncidents.length) {
        await this.sendMessage({
          chatId,
          text: `✅ <b>Hiện không có ca SOS nào cần tiếp ứng trong khu vực.</b>`,
          parse_mode: 'HTML',
          reply_markup: this.getMainMenuKeyboard(activePersona),
        });
        return { ok: true, action: 'radar_empty', chatId };
      }

      for (const inc of activeIncidents) {
        const hasFuzzed = Number.isFinite(Number(inc.fuzzedLat)) && Number.isFinite(Number(inc.fuzzedLng));
        await this.sendMessage({
          chatId,
          text: [
            `🚨 <b>[RADAR TIER-1 · ${inc.severityLevel || 'P1'}] CA CẦN HỖ TRỢ</b>`,
            `📌 Loại sự cố: <b>${inc.incidentType || 'SOS Cấp cứu'}</b>`,
            `📍 Khu vực (đã làm mờ Tier-1): <b>${inc.approxAddress || 'Xem bản đồ khu vực'}</b>`,
            `⏱️ Phát lúc: ${formatVnTime(inc.createdAt)}`,
            `🔒 <i>Thông tin chi tiết &amp; vị trí chính xác sẽ mở sau khi bạn xác nhận nhận ca.</i>`,
          ].join('\n'),
          parse_mode: 'HTML',
          reply_markup: {
            inline_keyboard: [
              [
                { text: '🛡️ TIẾP NHẬN CA CỨU NẠN', callback_data: `accept_incident:${inc._id}` },
                ...(hasFuzzed ? [{ text: '🗺️ Khu vực', url: `https://www.google.com/maps?q=${inc.fuzzedLat},${inc.fuzzedLng}` }] : []),
              ],
            ],
          },
        });
      }
      return { ok: true, action: 'radar_incidents_sent', chatId };
    }

    // 10. MỞ TỦ AED
    if (text === '⚡ Mở Tủ AED Gần Nhất' || text === '⚡ Tìm Máy Sốc Tim AED' || lower.startsWith('/aed')) {
      const safePointService = require('./safePointService');
      const cabinetRes = await safePointService.unlockSafePointCabinet('default', user?._id || chatId, null, 'Cấp cứu ngừng tim AHA qua Telegram');
      await this.sendMessage({
        chatId,
        text: `⚡ <b>MÃ MỞ TỦ MÁY SỐC TIM KHẨN CẤP</b>\n🏥 Trạm: <b>${cabinetRes.stationName}</b>\n🔑 Mã 6 số: <code>${cabinetRes.unlockOtp}</code> (Hiệu lực 5 phút)\n📋 Nhập mã trên bàn phím tủ để lấy máy sốc tim &amp; ép tim 30:2.`,
        parse_mode: 'HTML',
        reply_markup: this.getMainMenuKeyboard(activePersona),
      });
      return { ok: true, action: 'aed_unlocked_message', chatId };
    }

    // 11. THẺ NGÀNH & VÍ THẬT TỪ HEROREWARDLEDGER (ZERO MOCK 1.850.000đ)
    if (text === '💳 Thẻ Ngành & Ví Quỹ' || lower.startsWith('/badge') || lower.startsWith('/wallet')) {
      if (!user) {
        await this.sendMessage({ chatId, text: 'Chưa liên kết tài khoản SafeSolo.' });
        return { ok: true };
      }
      let availableVnd = 0;
      let escrowVnd = 0;
      if (mongoose.connection.readyState === 1) {
        const HeroRewardLedger = require('../models/HeroRewardLedger');
        const ledgers = await HeroRewardLedger.find({ heroId: String(user._id) }).lean().catch(() => []);
        for (const l of ledgers) {
          const amt = Number(l.amountVnd || l.pointsAwarded || 0);
          if (l.status === 'RELEASED' || l.status === 'PAID') availableVnd += amt;
          else if (l.status === 'ESCROW_PENDING_AUDIT') escrowVnd += amt;
        }
      }
      const trackLabel = TRACK_LABELS_VI[user.professionCategory] || 'Chưa phân ngạch (Cần duyệt KYC)';
      await this.sendMessage({
        chatId,
        text: [
          `💳 <b>THẺ HIỆP SĨ &amp; SỔ QUỸ THỰC TẾ (HEROSHIELD)</b>`,
          `👤 Họ tên: <b>${user.fullName}</b>`,
          `🎖️ Ngạch chuyên môn: <b>${trackLabel}</b>`,
          `🏆 Cấp bậc: <b>${user.heroRank || 'TÂN BINH'}</b>`,
          `💰 Đã giải ngân: <b>${availableVnd.toLocaleString('vi-VN')} VNĐ</b>`,
          `⏳ Đang hậu kiểm Escrow: <b>${escrowVnd.toLocaleString('vi-VN')} VNĐ</b>`,
          `<i>(Mọi khoản thưởng được kiểm toán chống thông đồng trên Web Admin TOC)</i>`,
        ].join('\n'),
        parse_mode: 'HTML',
        reply_markup: this.getMainMenuKeyboard(activePersona),
      });
      return { ok: true, action: 'badge_wallet_sent', chatId };
    }

    // 12. PHÁP LÝ ĐIỀU 87
    if (text === '⚖️ Tra Cứu Pháp Lý 87' || lower.startsWith('/legal')) {
      await this.sendMessage({
        chatId,
        text: [
          `⚖️ <b>LÁ CHẮN PHÁP LÝ HIỆP SĨ SAFESOLO</b>`,
          `• <b>Điều 87 Luật Khám bệnh, chữa bệnh 2023:</b> Bảo vệ &amp; miễn trừ trách nhiệm dân sự khi sơ cứu nhân đạo đúng phạm vi.`,
          `• <b>Điều 23 Bộ luật Hình sự 2015:</b> Tình thế cấp thiết bảo vệ tính mạng con người.`,
          `• <b>Nghị định 30/2020/NĐ-CP:</b> Văn bản bàn giao cấp cứu ` + '`BB-115`' + ` &amp; Quyết định ` + '`QĐ-KYC`' + ` ký số HMAC-SHA256.`,
        ].join('\n'),
        parse_mode: 'HTML',
        reply_markup: this.getMainMenuKeyboard(activePersona),
      });
      return { ok: true, action: 'legal_sent', chatId };
    }

    // 13. TRA CỨU TIẾN ĐỘ KYC 6 NGẠCH (ZERO MOCK SCORE)
    if (text === '🛡️ Đăng Ký Hiệp Sĩ KYC' || lower.startsWith('/kyc')) {
      const KYCDocument = require('../models/KYCDocument');
      const doc = user && mongoose.connection.readyState === 1
        ? await KYCDocument.findOne({ userId: user._id }).sort({ createdAt: -1 }).lean().catch(() => null)
        : null;

      const reply = !doc
        ? [
            `🛡️ <b>ĐĂNG KÝ HIỆP SĨ SAFESOLO — 6 NGẠCH CHUYÊN MÔN</b>`,
            `• <b>Tier S (Y tế Chuyên sâu):</b> Bác sĩ Cấp cứu, Điều dưỡng/Paramedic.`,
            `• <b>Tier A (Lực lượng Chuyên trách):</b> PCCC &amp; CNCH, Công an/ANTT, Cứu hộ WFR.`,
            `• <b>Tier B (Cộng đồng Xác thực):</b> Sơ cấp cứu Chữ thập đỏ, Tình nguyện viên (Tập sự 2 ca đầu).`,
            `👉 Mở ứng dụng SafeSolo → mục <b>Hiệp Sĩ → Nộp KYC</b> để xác thực CCCD &amp; làm bài sát hạch!`,
          ].join('\n')
        : [
            `🛡️ <b>TIẾN ĐỘ HỒ SƠ KYC CỦA BẠN</b>`,
            `📌 Trạng thái: <b>${doc.status}</b>`,
            `🎖️ Ngạch đăng ký: <b>${TRACK_LABELS_VI[doc.professionCategory] || doc.professionCategory}</b>`,
            `🪪 Số chứng chỉ: <code>${doc.credentialNumber || 'Đang chờ cấp'}</code>`,
            `📝 Điểm sát hạch: <b>${doc.theoryExamScore != null ? `${doc.theoryExamScore}/20` : 'Chưa thi'}</b>`,
          ].join('\n');

      await this.sendMessage({
        chatId,
        text: reply,
        parse_mode: 'HTML',
        reply_markup: this.getMainMenuKeyboard(activePersona),
      });
      return { ok: true, action: 'kyc_status_sent', chatId };
    }

    if (lower.startsWith('/id')) {
      await this.sendMessage({ chatId, text: `🆔 Telegram Chat ID của bạn: <code>${chatId}</code>`, parse_mode: 'HTML' });
      return { ok: true, action: 'id', chatId };
    }

    await this.sendMessage({
      chatId,
      text: `🤖 <b>SafeSolo Bot</b> đã sẵn sàng (ID: <code>${chatId}</code>). Hãy chọn chức năng trên bàn phím bên dưới!`,
      parse_mode: 'HTML',
      reply_markup: this.getMainMenuKeyboard(activePersona),
    });
    return { ok: true, chatId };
  }

  async handleIncomingMessage(msg) {
    return await this.handleWebhook({ message: msg });
  }
}

module.exports = new TelegramBotService();
