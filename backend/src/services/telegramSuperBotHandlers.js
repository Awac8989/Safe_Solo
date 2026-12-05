const bcrypt = require('bcryptjs');
const mongoose = require('mongoose');
const User = require('../models/User');
const communicationHubService = require('./communicationHubService');
const telegramAuthSessionService = require('./telegramAuthSessionService');
const {
  checkLoginBruteForce,
  recordLoginOutcome,
} = require('../middleware/securityHardeningMiddleware');

const NOTIFY_PREF_META = [
  { key: 'checkinReminders', label: 'Nhắc điểm danh an toàn', icon: '💚' },
  { key: 'medicationReminders', label: 'Nhắc uống thuốc hằng ngày', icon: '💊' },
  { key: 'journeyAlerts', label: 'Thông báo hành trình đi về', icon: '🚶' },
  { key: 'securityAlerts', label: 'Cảnh báo đăng nhập & bảo mật', icon: '🔐' },
  { key: 'batteryAndWatchAlerts', label: 'Cảnh báo pin yếu & đồng hồ', icon: '🔋' },
  { key: 'hazardAlerts', label: 'Cảnh báo thiên tai gần bạn', icon: '🌩️' },
  { key: 'familyPings', label: 'Tin nhắn hỏi thăm gia đình', icon: '👨‍👩‍👧‍👦' },
  { key: 'officialDocuments', label: 'Văn bản ký số & giấy tờ', icon: '📜' },
  { key: 'weeklyDigest', label: 'Báo cáo sức khỏe hằng tuần', icon: '📊' },
  { key: 'respectQuietHours', label: 'Tôn trọng giờ ngủ yên tĩnh', icon: '🌙' },
];

const URGENT_BYPASS_QUIET_CATEGORIES = new Set([
  'SOS',
  'DURESS',
  'HERO_PANIC',
  'CRITICAL_VITALS',
  'securityAlerts',
]);

function escapeHtml(str) {
  return String(str || '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;');
}

function getTodayVnKey(date = new Date()) {
  const vn = new Date(date.getTime() + 7 * 60 * 60 * 1000);
  return vn.toISOString().slice(0, 10);
}

function isNowInQuietHoursVn(startHHmm = '23:00', endHHmm = '06:00', now = new Date()) {
  const parseMin = (str, fallback) => {
    const m = /^(\d{1,2}):(\d{2})$/.exec(String(str || '').trim());
    if (!m) return fallback;
    return Number(m[1]) * 60 + Number(m[2]);
  };
  const start = parseMin(startHHmm, 23 * 60);
  const end = parseMin(endHHmm, 6 * 60);
  if (start === end) return false;
  const vn = new Date(now.getTime() + 7 * 60 * 60 * 1000);
  const cur = vn.getUTCHours() * 60 + vn.getUTCMinutes();
  if (start < end) {
    return cur >= start && cur < end;
  }
  return cur >= start || cur < end;
}

function buildNotifyToggleMarkup(prefs) {
  const normalized = telegramAuthSessionService.normalizeTelegramNotificationPrefs(prefs);
  const rows = [
    [
      {
        text: normalized.enabled
          ? '🔔 TỔNG THÔNG BÁO: ĐANG BẬT'
          : '🔕 TỔNG THÔNG BÁO: ĐANG TẮT',
        callback_data: 'tg_notify:toggle:enabled',
      },
    ],
  ];

  for (let i = 0; i < NOTIFY_PREF_META.length; i += 2) {
    const left = NOTIFY_PREF_META[i];
    const right = NOTIFY_PREF_META[i + 1];
    const row = [
      {
        text: `${normalized[left.key] ? '✅' : '⬜'} ${left.icon} ${left.label.split(' ').slice(0, 3).join(' ')}`,
        callback_data: `tg_notify:toggle:${left.key}`,
      },
    ];
    if (right) {
      row.push({
        text: `${normalized[right.key] ? '✅' : '⬜'} ${right.icon} ${right.label.split(' ').slice(0, 3).join(' ')}`,
        callback_data: `tg_notify:toggle:${right.key}`,
      });
    }
    rows.push(row);
  }
  return { inline_keyboard: rows };
}

/**
 * Động cơ gửi Thông báo Thông minh (Tôn trọng 10 công tắc Prefs + Quiet Hours + Duress Bypass)
 */
async function sendSmartNotification(bot, userOrId, category, payload = {}) {
  let user = null;
  if (typeof userOrId === 'string') {
    if (mongoose.connection.readyState === 1) {
      user = await User.findById(userOrId).lean().catch(() => null);
    }
  } else if (userOrId && typeof userOrId === 'object') {
    user = userOrId;
  }

  if (!user || !user.telegramChatId) {
    return { ok: false, skipped: true, reason: 'NO_TELEGRAM_LINKED' };
  }

  const prefs = telegramAuthSessionService.normalizeTelegramNotificationPrefs(
    user.telegramNotificationPrefs,
  );
  const isUrgent = Boolean(payload.bypassPrefs || URGENT_BYPASS_QUIET_CATEGORIES.has(category));

  if (!isUrgent) {
    if (!prefs.enabled) {
      return { ok: false, skipped: true, reason: 'TELEGRAM_NOTIFICATIONS_MUTED' };
    }
    if (category in prefs && prefs[category] === false) {
      return { ok: false, skipped: true, reason: `PREF_DISABLED_${category}` };
    }
    if (
      prefs.respectQuietHours &&
      !payload.bypassQuietHours &&
      isNowInQuietHoursVn(user.quietHoursStart || '23:00', user.quietHoursEnd || '06:00', payload.now || new Date())
    ) {
      return { ok: false, skipped: true, reason: 'QUIET_HOURS_ACTIVE' };
    }
  }

  const iconMap = {
    checkinReminders: '💚',
    medicationReminders: '💊',
    journeyAlerts: '🚶',
    securityAlerts: '🔐',
    batteryAndWatchAlerts: '🔋',
    hazardAlerts: '🌩️',
    familyPings: '👨‍👩‍👧‍👦',
    officialDocuments: '📜',
    weeklyDigest: '📊',
    SOS: '🚨',
  };
  const icon = payload.icon || iconMap[category] || '🔔';
  const title = escapeHtml(payload.title || 'Thông báo từ SafeSolo');
  const body = payload.rawHtmlBody || escapeHtml(payload.body || '');
  const footer = payload.footer ? `\n\n<i>${escapeHtml(payload.footer)}</i>` : '';

  const text = `${icon} <b>[SAFESOLO] ${title}</b>\n\n${body}${footer}`;

  return bot.sendMessage({
    chatId: String(user.telegramChatId),
    text,
    parse_mode: 'HTML',
    reply_markup: payload.inlineKeyboard ? { inline_keyboard: payload.inlineKeyboard } : undefined,
    hubMeta: {
      templateType: payload.templateType || `NOTIFY_${String(category || 'GENERAL').toUpperCase()}`,
      recipientRole: user.isKycVerified ? 'HERO' : 'USER',
      incidentId: payload.incidentId || null,
      dedupKey: payload.dedupKey || null,
      dedupWindowMs: payload.dedupWindowMs || 30000,
    },
  });
}

/**
 * Sinh và gửi ảnh Mã QR PNG sắc nét 100% offline ngay trong khung chat Telegram (`sendPhoto`)
 */
async function sendBotQrPhotoCard(bot, { chatId, username = '', fromName = 'Bạn', user = null }) {
  const qrInfo = telegramAuthSessionService.createBotQrToken({
    chatId,
    telegramUsername: username,
    telegramName: user?.fullName || fromName,
    linkedUserId: user ? String(user._id) : null,
  });
  const pngBuffer = await telegramAuthSessionService.generateQrPngBuffer(qrInfo.qrPayload, 400);

  const caption = user
    ? [
        `📱 <b>MÃ QR ĐĂNG NHẬP &amp; LIÊN KẾT APP SAFESOLO</b>`,
        `👤 Tài khoản: <b>${escapeHtml(user.fullName)}</b>${user.safeId ? ` (<code>${user.safeId}</code>)` : ''}`,
        `⏱️ Hiệu lực: <b>5 phút</b> (chỉ dùng 1 lần, bảo mật riêng tư)`,
        ``,
        `👉 Mở ứng dụng <b>SafeSolo</b> → bấm <b>Quét QR</b> (hoặc chọn ảnh QR này từ Thư viện ảnh) để đăng nhập ngay không cần gõ mật khẩu!`,
      ].join('\n')
    : [
        `📱 <b>MÃ QR LIÊN KẾT TELEGRAM VỚI APP SAFESOLO</b>`,
        `🆔 Mã Telegram: <code>${chatId}</code>`,
        `⏱️ Hiệu lực: <b>5 phút</b> (dùng 1 lần)`,
        ``,
        `👉 Mở ứng dụng <b>SafeSolo</b> → <b>Cài đặt → Kết nối Telegram → Quét mã QR</b> (hoặc màn hình Đăng nhập → Tab Telegram → Quét QR) để kết nối trong 2 giây!`,
      ].join('\n');

  const inlineButtons = [
    [{ text: '🔄 Tạo Mã QR Mới (5 phút)', callback_data: 'tg_qr:refresh' }],
    user
      ? [
          { text: '🔔 Cài Đặt Thông Báo', callback_data: 'tg_notify:open' },
          { text: '🔓 Ngắt Liên Kết', callback_data: 'tg_logout:prompt' },
        ]
      : [{ text: '🔐 Đăng Nhập Bằng Tài Khoản Ngay', callback_data: 'tg_login:start' }],
  ];

  const photoRes = await bot.sendPhoto({
    chatId,
    photoBuffer: pngBuffer,
    filename: `safesolo_qr_${qrInfo.token.slice(5, 13)}.png`,
    caption,
    parse_mode: 'HTML',
    reply_markup: { inline_keyboard: inlineButtons },
  });

  return { ok: Boolean(photoRes?.ok), qrInfo, photoRes };
}

/**
 * Hiển thị Thẻ Tủ thuốc hôm nay + Nút 1-chạm "Đã uống thuốc"
 */
async function sendTodayMedicationsCard(bot, chatId, user, activePersona) {
  if (!user) {
    await bot.sendMessage({
      chatId,
      text: `💊 Vui lòng <b>Đăng nhập</b> hoặc <b>Quét Mã QR</b> để đồng bộ Tủ thuốc hằng ngày của bạn!`,
      parse_mode: 'HTML',
      reply_markup: bot.getMainMenuKeyboard('GUEST'),
    });
    return { ok: true, action: 'meds_guest' };
  }

  const meds = Array.isArray(user.dailyMedications) ? user.dailyMedications : [];
  const todayKey = getTodayVnKey();

  if (!meds.length) {
    await bot.sendMessage({
      chatId,
      text: `💊 <b>TỦ THUỐC HẰNG NGÀY CỦA BẠN ĐANG TRỐNG</b>\nMở ứng dụng SafeSolo → <b>Hồ sơ Y tế → Tủ thuốc</b> để thêm lịch uống thuốc. Bot sẽ tự động nhắc bạn đúng giờ mỗi ngày!`,
      parse_mode: 'HTML',
      reply_markup: bot.getMainMenuKeyboard(activePersona),
    });
    return { ok: true, action: 'meds_empty' };
  }

  const lines = meds.map((m, idx) => {
    const takenToday = Array.isArray(m.takenDates) && m.takenDates.includes(todayKey);
    const times = Array.isArray(m.times) && m.times.length ? m.times.join(', ') : m.timeHHmm || '08:00';
    const riskBadge = m.isHighRisk ? ' ⚠️<i>(Thuốc nguy cơ cao)</i>' : '';
    return `${idx + 1}. ${takenToday ? '✅' : '⏳'} <b>${escapeHtml(m.name)}</b> ${m.dosage ? `(${escapeHtml(m.dosage)})` : ''} — 🕒 ${times}${riskBadge}`;
  });

  const pendingButtons = meds
    .filter((m) => !(Array.isArray(m.takenDates) && m.takenDates.includes(todayKey)))
    .slice(0, 4)
    .map((m) => [
      {
        text: `✅ Đánh dấu đã uống: ${String(m.name || 'Thuốc').slice(0, 26)}`,
        callback_data: `tg_med:take:${m.id || m._id}`,
      },
    ]);

  await bot.sendMessage({
    chatId,
    text: [
      `💊 <b>TỦ THUỐC HÔM NAY (${todayKey})</b>`,
      `👤 ${escapeHtml(user.fullName)}`,
      ``,
      ...lines,
    ].join('\n'),
    parse_mode: 'HTML',
    reply_markup: pendingButtons.length
      ? { inline_keyboard: pendingButtons }
      : bot.getMainMenuKeyboard(activePersona),
  });
  return { ok: true, action: 'meds_listed', count: meds.length };
}

/**
 * Hiển thị Hồ sơ Y tế Khẩn cấp (ICE) & Nút xuất ảnh PNG QR Thẻ 115
 */
async function sendPersonalIceCard(bot, chatId, user, activePersona) {
  if (!user) {
    await bot.sendMessage({
      chatId,
      text: `🏥 Vui lòng liên kết tài khoản SafeSolo để xem Hồ sơ Y tế Khẩn cấp (ICE) và tải Mã QR 115!`,
      parse_mode: 'HTML',
      reply_markup: bot.getMainMenuKeyboard('GUEST'),
    });
    return { ok: true, action: 'ice_guest' };
  }

  const { resolveRealMedicalSnapshot } = require('./guardianResolverService');
  const med = await resolveRealMedicalSnapshot(user._id, user).catch(() => ({}));

  const text = [
    `🏥 <b>THẺ Y TẾ KHẨN CẤP CHUẨN BỆNH VIỆN (ICE · 115)</b>`,
    `👤 Họ tên: <b>${escapeHtml(user.fullName)}</b>${user.safeId ? ` · SafeID: <code>${user.safeId}</code>` : ''}`,
    `🩸 Nhóm máu: <b>${escapeHtml(med?.bloodType || 'Chưa cập nhật')}</b>${med?.bloodTypeVerified ? ' ✓ (Đã xét nghiệm)' : ''}`,
    `⛔ Dị ứng nghiêm trọng: <b>${escapeHtml(med?.severeAllergies || med?.allergies || 'Không ghi nhận')}</b>${med?.hasEpiPen ? ' · 💉 Mang EpiPen' : ''}`,
    `🩺 Bệnh nền: ${escapeHtml(med?.conditions || 'Không ghi nhận')}`,
    `💊 Thuốc đang dùng: ${escapeHtml(med?.medications || 'Không ghi nhận')}`,
    med?.implantedDevices ? `🫀 Thiết bị cấy ghép: <b>${escapeHtml(med.implantedDevices)}</b>` : '',
    med?.preferredHospital ? `🏥 Bệnh viện quen thuộc: ${escapeHtml(med.preferredHospital)}` : '',
  ]
    .filter(Boolean)
    .join('\n');

  await bot.sendMessage({
    chatId,
    text,
    parse_mode: 'HTML',
    reply_markup: {
      inline_keyboard: [
        [{ text: '🖼️ Gửi Ảnh Mã QR Thẻ Y Tế ICE 115', callback_data: 'tg_ice:qr' }],
        [{ text: '💊 Xem Tủ Thuốc Hôm Nay', callback_data: 'tg_med:list' }],
      ],
    },
  });
  return { ok: true, action: 'ice_displayed', persona: activePersona };
}

/**
 * Hiển thị Vòng Gia Đình & Nút gửi Family Ping 2 chiều
 */
async function sendFamilyCircleCard(bot, chatId, user, activePersona) {
  if (!user) {
    await bot.sendMessage({
      chatId,
      text: `👨‍👩‍👧‍👦 Vui lòng liên kết tài khoản SafeSolo để xem Vòng Gia Đình và nhắn tin hỏi thăm 1 chạm!`,
      parse_mode: 'HTML',
      reply_markup: bot.getMainMenuKeyboard('GUEST'),
    });
    return { ok: true, action: 'family_guest' };
  }

  const { decryptUserSensitivePayload } = require('../lib/userSensitiveCodec');
  const sensitive = decryptUserSensitivePayload(user);
  const contacts = Array.isArray(sensitive.emergencyContacts) ? sensitive.emergencyContacts : [];

  const lines = contacts.length
    ? contacts.slice(0, 6).map(
        (c, i) =>
          `${i + 1}. <b>${escapeHtml(c.name)}</b> (${escapeHtml(c.relation || 'Người thân')}) · ${escapeHtml(c.phone)}${c.telegramChatId ? ' · ✈️ Có Telegram' : ''}`,
      )
    : ['Chưa thiết lập người thân bảo hộ. Hãy thêm trong App SafeSolo → Vòng Gia Đình!'];

  await bot.sendMessage({
    chatId,
    text: [
      `👨‍👩‍👧‍👦 <b>VÒNG GIA ĐÌNH &amp; NGƯỜI BẢO HỘ (${contacts.length})</b>`,
      ``,
      ...lines,
      ``,
      `💌 <i>Gửi lời nhắn nhanh tới người thân ngay bên dưới:</i>`,
    ].join('\n'),
    parse_mode: 'HTML',
    reply_markup: {
      inline_keyboard: [
        [
          { text: '💚 Nhắn: Mình vẫn ổn!', callback_data: 'tg_fam:ping:SAFE' },
          { text: '🚗 Nhắn: Đang về nhà', callback_data: 'tg_fam:ping:COMING_HOME' },
        ],
        [{ text: '📞 Nhắn: Rảnh gọi lại nhé', callback_data: 'tg_fam:ping:CALL_ME' }],
      ],
    },
  });
  return { ok: true, action: 'family_displayed', persona: activePersona };
}

/**
 * Hỏi đáp AI Sơ cứu & Kiểm tra an toàn thuốc SoloCare AI ngay trong Telegram
 */
async function handleSoloCareAiQuery(bot, chatId, user, question, activePersona) {
  const soloCareAiService = require('./soloCareAiService');
  const replyRes = await soloCareAiService
    .chat(user ? String(user._id) : 'telegram_guest', {
      message: question,
      mode: 'WOUND',
    })
    .catch((err) => ({
      reply: `Hiện chưa kết nối được mô hình AI (${err.message}). Nếu đang có dấu hiệu nguy cấp, hãy gọi ngay 115 hoặc bấm nút SOS!`,
    }));

  const rawText = String(replyRes?.reply || replyRes?.answer || 'Đã tiếp nhận câu hỏi của bạn.');
  const allergyWarning = String(replyRes?.allergyWarning || '').trim();
  const contraindications = Array.isArray(replyRes?.contraindications) ? replyRes.contraindications : [];
  const warningParts = [];
  if (allergyWarning) {
    warningParts.push(`\n\n⛔ <b>CẢNH BÁO AN TOÀN THUỐC &amp; DỊ ỨNG:</b>\n• ${escapeHtml(allergyWarning)}`);
  }
  if (contraindications.length > 0) {
    warningParts.push(
      `\n\n🚫 <b>CHỐNG CHỈ ĐỊNH (TUYỆT ĐỐI KHÔNG LÀM):</b>\n${contraindications.map((c) => `• ${escapeHtml(c)}`).join('\n')}`,
    );
  }
  const warningBlock = warningParts.join('');

  await bot.sendMessage({
    chatId,
    text: `🤖 <b>TRỢ LÝ SƠ CỨU &amp; SỨC KHỎE SOLOCARE AI</b>\n\n${escapeHtml(rawText.slice(0, 3200))}${warningBlock}`,
    parse_mode: 'HTML',
    reply_markup: bot.getMainMenuKeyboard(activePersona),
  });
  return { ok: true, action: 'ai_answered' };
}

/**
 * Xử lý các Callback Query mới của Nhóm 42 (tg_sess, tg_qr, tg_login, tg_logout, tg_med, tg_ice, tg_fam, tg_notify, tg_sec)
 * Trả về object kết quả nếu đã xử lý, hoặc `null` nếu không thuộc Nhóm 42.
 */
async function handleSuperBotCallback(bot, cbQuery, { id, data, chatId, messageId, fromId }) {
  const fromName = cbQuery.from?.first_name
    ? `${cbQuery.from.first_name}${cbQuery.from.last_name ? ` ${cbQuery.from.last_name}` : ''}`
    : 'Người dùng SafeSolo';
  const username = cbQuery.from?.username || '';

  // 1. DUYỆT / TỪ CHỐI PHIÊN QR LOGIN HOẶC LINK TỪ MOBILE APP
  if (data.startsWith('tg_sess:approve:') || data.startsWith('tg_sess:reject:')) {
    const [, decision, nonce] = data.split(':');
    if (decision === 'reject') {
      telegramAuthSessionService.rejectAppQrSession(nonce);
      await bot._callTelegramApi('answerCallbackQuery', {
        callback_query_id: id,
        text: '❌ Đã từ chối yêu cầu đăng nhập/liên kết!',
      });
      if (chatId && messageId) {
        await bot._callTelegramApi('editMessageText', {
          chat_id: chatId,
          message_id: messageId,
          text: `❌ <b>ĐÃ TỪ CHỐI YÊU CẦU ĐĂNG NHẬP / LIÊN KẾT SAFESOLO</b>\nTài khoản của bạn được giữ an toàn tuyệt đối.`,
          parse_mode: 'HTML',
        }).catch(() => {});
      }
      return { ok: true, action: 'tg_session_rejected' };
    }

    const res = await telegramAuthSessionService.approveAppQrSession(nonce, {
      chatId: fromId,
      username,
      fullName: fromName,
    });
    if (!res.ok) {
      await bot._callTelegramApi('answerCallbackQuery', {
        callback_query_id: id,
        text: `⚠️ Không thể xác nhận: ${res.reason}`,
        show_alert: true,
      });
      return { ok: false, action: 'tg_session_approve_failed', reason: res.reason };
    }

    const persona = res.user?.isKycVerified ? 'HERO' : 'USER';
    await bot._callTelegramApi('answerCallbackQuery', {
      callback_query_id: id,
      text: res.mode === 'LINK' ? '✅ Đã liên kết Telegram thành công!' : '✅ Đã duyệt đăng nhập App SafeSolo!',
    });
    if (chatId && messageId) {
      await bot._callTelegramApi('editMessageText', {
        chat_id: chatId,
        message_id: messageId,
        text:
          res.mode === 'LINK'
            ? `✅ <b>LIÊN KẾT TÀI KHOẢN SAFESOLO THÀNH CÔNG!</b>\n👤 Tài khoản: <b>${escapeHtml(res.user?.fullName)}</b>\nQuay lại ứng dụng SafeSolo — kết nối đã tự động cập nhật!`
            : `✅ <b>ĐÃ DUYỆT ĐĂNG NHẬP ỨNG DỤNG SAFESOLO!</b>\n👤 Tài khoản: <b>${escapeHtml(res.user?.fullName)}</b>\n📱 Thiết bị: <i>${escapeHtml(res.session?.deviceName || 'SafeSolo Mobile')}</i>\n\nỨng dụng trên điện thoại của bạn đang tự động vào trang chủ!`,
        parse_mode: 'HTML',
      }).catch(() => {});
    }
    await bot.sendMessage({
      chatId,
      text: `🎉 Chào mừng <b>${escapeHtml(res.user?.fullName)}</b>! Bàn phím tiện ích Trợ lý An toàn SafeSolo đã sẵn sàng bên dưới.`,
      parse_mode: 'HTML',
      reply_markup: bot.getMainMenuKeyboard(persona),
    });
    return { ok: true, action: 'tg_session_approved', mode: res.mode };
  }

  // 2. LÀM MỚI MÃ QR PNG
  if (data === 'tg_qr:refresh') {
    const user = mongoose.connection.readyState === 1 ? await User.findOne({ telegramChatId: fromId }).lean() : null;
    await bot._callTelegramApi('answerCallbackQuery', { callback_query_id: id, text: '🔄 Đang tạo Mã QR mới...' });
    await sendBotQrPhotoCard(bot, { chatId, username, fromName, user });
    return { ok: true, action: 'qr_refreshed' };
  }

  // 3. BẮT ĐẦU HOẶC CHỌN PHƯƠNG THỨC ĐĂNG NHẬP TRỰC TIẾP TRONG BOT
  if (data === 'tg_login:start') {
    telegramAuthSessionService.setChatFlowState(fromId, 'AWAITING_IDENTIFIER', {});
    await bot._callTelegramApi('answerCallbackQuery', { callback_query_id: id, text: 'Bắt đầu đăng nhập SafeSolo' });
    await bot.sendMessage({
      chatId,
      text: `🔐 <b>ĐĂNG NHẬP TÀI KHOẢN SAFESOLO TRỰC TIẾP</b>\n\nVui lòng gửi <b>Email</b> hoặc <b>Số điện thoại</b> tài khoản SafeSolo của bạn (hoặc bấm nút <b>📱 Chia sẻ SĐT Telegram</b> bên dưới):`,
      parse_mode: 'HTML',
      reply_markup: {
        keyboard: [
          [{ text: '📱 Chia sẻ SĐT Telegram 1-chạm', request_contact: true }],
          [{ text: '❌ Hủy Đăng Nhập' }],
        ],
        resize_keyboard: true,
        one_time_keyboard: true,
      },
    });
    return { ok: true, action: 'login_flow_started' };
  }

  if (data === 'tg_login:method:password' || data === 'tg_login:method:otp') {
    const state = telegramAuthSessionService.getChatFlowState(fromId);
    if (!state || !state.data?.targetUserId) {
      await bot._callTelegramApi('answerCallbackQuery', {
        callback_query_id: id,
        text: 'Phiên đăng nhập đã hết hạn, hãy gõ /login lại.',
        show_alert: true,
      });
      return { ok: false, action: 'login_state_expired' };
    }

    if (data === 'tg_login:method:password') {
      telegramAuthSessionService.setChatFlowState(fromId, 'AWAITING_PASSWORD', state.data);
      await bot._callTelegramApi('answerCallbackQuery', { callback_query_id: id, text: 'Nhập mật khẩu an toàn' });
      await bot.sendMessage({
        chatId,
        text: `🔑 Hãy nhắn <b>Mật khẩu tài khoản SafeSolo</b> của bạn.\n🛡️ <i>Bảo mật tuyệt đối: Bot sẽ tự động xóa tin nhắn mật khẩu ngay lập tức sau khi nhận!</i>`,
        parse_mode: 'HTML',
      });
      return { ok: true, action: 'login_awaiting_password' };
    }

    // Phương thức OTP 6 số gửi về Gmail thật
    if (mongoose.connection.readyState === 1 && state.data.email) {
      try {
        const authService = require('./authService');
        await authService.gmailSendOtp(state.data.email, { deviceName: 'Telegram Bot (@SFESOLOBot)' });
      } catch (_) {}
    }
    telegramAuthSessionService.setChatFlowState(fromId, 'AWAITING_GMAIL_OTP', state.data);
    await bot._callTelegramApi('answerCallbackQuery', { callback_query_id: id, text: 'Đã gửi mã OTP 6 số tới Gmail!' });
    await bot.sendMessage({
      chatId,
      text: `📧 Đã gửi <b>mã OTP 6 số</b> về hộp thư Gmail của tài khoản <b>${escapeHtml(state.data.maskedEmail || state.data.email)}</b>.\nHãy nhập mã 6 số vào đây để hoàn tất đăng nhập:`,
      parse_mode: 'HTML',
    });
    return { ok: true, action: 'login_awaiting_gmail_otp' };
  }

  // 4. ĐĂNG XUẤT / NGẮT LIÊN KẾT
  if (data === 'tg_logout:prompt') {
    await bot._callTelegramApi('answerCallbackQuery', { callback_query_id: id, text: 'Xác nhận ngắt liên kết' });
    await bot.sendMessage({
      chatId,
      text: `🔓 <b>Bạn chắc chắn muốn ngắt liên kết tài khoản SafeSolo khỏi Telegram này?</b>\nSau khi ngắt, bạn sẽ không còn nhận cảnh báo &amp; nhắc thuốc qua Bot cho tới khi kết nối lại.`,
      parse_mode: 'HTML',
      reply_markup: {
        inline_keyboard: [
          [
            { text: '✅ Xác nhận Ngắt kết nối', callback_data: 'tg_logout:confirm' },
            { text: '❌ Giữ kết nối', callback_data: 'tg_logout:cancel' },
          ],
        ],
      },
    });
    return { ok: true, action: 'logout_prompt' };
  }

  if (data === 'tg_logout:confirm' || data === 'tg_logout:cancel') {
    if (data === 'tg_logout:cancel') {
      await bot._callTelegramApi('answerCallbackQuery', { callback_query_id: id, text: 'Đã giữ nguyên kết nối!' });
      return { ok: true, action: 'logout_cancelled' };
    }
    if (mongoose.connection.readyState === 1) {
      await User.updateMany(
        { telegramChatId: fromId },
        { $set: { telegramChatId: null, telegramUsername: null, telegramLinkedAt: null } },
      ).catch(() => {});
    }
    telegramAuthSessionService.clearChatFlowState(fromId);
    await bot._callTelegramApi('answerCallbackQuery', { callback_query_id: id, text: '🔓 Đã ngắt liên kết thành công!' });
    await bot.sendMessage({
      chatId,
      text: `🔓 <b>Đã ngắt liên kết tài khoản SafeSolo khỏi Telegram.</b>\nBấm <b>🔐 Đăng Nhập Tài Khoản</b> hoặc <b>📱 Lấy Mã QR Quét App</b> khi bạn muốn kết nối lại!`,
      parse_mode: 'HTML',
      reply_markup: bot.getMainMenuKeyboard('GUEST'),
    });
    return { ok: true, action: 'logout_confirmed' };
  }

  // 5. ĐÁNH DẤU ĐÃ UỐNG THUỐC TỪ TELEGRAM (ĐỒNG BỘ THẲNG MONGODB + APP)
  if (data === 'tg_med:list') {
    const user = mongoose.connection.readyState === 1 ? await User.findOne({ telegramChatId: fromId }) : null;
    await bot._callTelegramApi('answerCallbackQuery', { callback_query_id: id, text: 'Mở tủ thuốc hôm nay' });
    await sendTodayMedicationsCard(bot, chatId, user, user?.isKycVerified ? 'HERO' : 'USER');
    return { ok: true, action: 'meds_opened' };
  }

  if (data.startsWith('tg_med:take:') || data.startsWith('tg_med:snooze:')) {
    const [, act, medId] = data.split(':');
    if (act === 'snooze') {
      await bot._callTelegramApi('answerCallbackQuery', {
        callback_query_id: id,
        text: '⏰ Đã ghi nhận nhắc lại sau 15 phút!',
      });
      return { ok: true, action: 'med_snoozed' };
    }
    const todayKey = getTodayVnKey();
    let medName = 'Thuốc hằng ngày';
    if (mongoose.connection.readyState === 1) {
      const user = await User.findOne({ telegramChatId: fromId });
      if (user && Array.isArray(user.dailyMedications)) {
        const med = user.dailyMedications.find((m) => String(m.id || m._id) === String(medId));
        if (med) {
          medName = med.name;
          med.lastTakenAt = new Date();
          if (!Array.isArray(med.takenDates)) med.takenDates = [];
          if (!med.takenDates.includes(todayKey)) med.takenDates.push(todayKey);
          await user.save();
          try {
            const { getIo } = require('../sockets/socketServer');
            getIo()?.to(`user:${user._id}`).emit('MEDICATION_TAKEN', {
              userId: String(user._id),
              medId: String(med.id || med._id),
              medName: med.name,
              dayKey: todayKey,
              source: 'TELEGRAM_BOT',
            });
          } catch (_) {}
        }
      }
    }
    await bot._callTelegramApi('answerCallbackQuery', {
      callback_query_id: id,
      text: `✅ Đã đánh dấu uống ${medName}!`,
    });
    if (chatId && messageId) {
      await bot._callTelegramApi('editMessageText', {
        chat_id: chatId,
        message_id: messageId,
        text: `✅ <b>ĐÃ GHI NHẬN UỐNG THUỐC THÀNH CÔNG!</b>\n💊 <b>${escapeHtml(medName)}</b> · Ngày ${todayKey}\n<i>(Đã tự động đồng bộ về ứng dụng SafeSolo!)</i>`,
        parse_mode: 'HTML',
      }).catch(() => {});
    }
    return { ok: true, action: 'med_taken', medId };
  }

  // 6. XUẤT ẢNH PNG MÃ QR THẺ Y TẾ ICE 115
  if (data === 'tg_ice:qr') {
    const user = mongoose.connection.readyState === 1 ? await User.findOne({ telegramChatId: fromId }).lean() : null;
    if (!user) {
      await bot._callTelegramApi('answerCallbackQuery', { callback_query_id: id, text: 'Chưa liên kết tài khoản!' });
      return { ok: false, action: 'ice_qr_unlinked' };
    }
    const { resolveRealMedicalSnapshot, getPublicWebBaseUrl } = require('./guardianResolverService');
    const med = await resolveRealMedicalSnapshot(user._id, user).catch(() => ({}));
    const qrPayload =
      med?.qrCodeValue ||
      `${getPublicWebBaseUrl()}/ice/${encodeURIComponent(user.safeId || String(user._id))}`;
    const pngBuf = await telegramAuthSessionService.generateQrPngBuffer(qrPayload, 400);
    await bot._callTelegramApi('answerCallbackQuery', { callback_query_id: id, text: '🖼️ Đang gửi Ảnh Mã QR ICE 115...' });
    await bot.sendPhoto({
      chatId,
      photoBuffer: pngBuf,
      filename: `safesolo_ice_${user.safeId || '115'}.png`,
      caption: `🏥 <b>MÃ QR THẺ Y TẾ KHẨN CẤP 115 (ICE)</b>\n👤 <b>${escapeHtml(user.fullName)}</b> · Nhóm máu: <b>${escapeHtml(med?.bloodType || 'Chưa rõ')}</b>\n💡 <i>Bạn có thể lưu ảnh này làm hình nền khóa hoặc in dán vào ví để bác sĩ 115 quét nhanh!</i>`,
      parse_mode: 'HTML',
    });
    return { ok: true, action: 'ice_qr_sent' };
  }

  // 7. GỬI FAMILY PING 2 CHIỀU TỪ TELEGRAM
  if (data.startsWith('tg_fam:ping:')) {
    const preset = data.split(':')[2] || 'SAFE';
    const presetText =
      preset === 'COMING_HOME'
        ? '🚗 Mình đang trên đường về nhà, mọi thứ đều ổn nhé!'
        : preset === 'CALL_ME'
          ? '📞 Khi nào rảnh gọi lại cho mình một chút nhé!'
          : '💚 Mình vẫn đang bình an, cả nhà yên tâm nhé!';

    let notifiedCount = 0;
    if (mongoose.connection.readyState === 1) {
      const user = await User.findOne({ telegramChatId: fromId }).lean();
      if (user) {
        const { resolveGuardiansForUser } = require('./guardianResolverService');
        const resolved = await resolveGuardiansForUser(user).catch(() => ({ telegramChatIds: [] }));
        for (const gChatId of resolved.telegramChatIds || []) {
          if (String(gChatId) === String(fromId)) continue;
          await bot
            .sendMessage({
              chatId: gChatId,
              text: `💌 <b>[VÒNG GIA ĐÌNH SAFESOLO]</b>\n👤 <b>${escapeHtml(user.fullName)}</b> vừa nhắn từ Telegram:\n\n"${escapeHtml(presetText)}"`,
              parse_mode: 'HTML',
            })
            .catch(() => {});
          notifiedCount += 1;
        }
      }
    }
    await bot._callTelegramApi('answerCallbackQuery', {
      callback_query_id: id,
      text: `💌 Đã gửi lời nhắn tới gia đình (${notifiedCount} người thân Telegram)!`,
    });
    return { ok: true, action: 'family_ping_sent', notifiedCount };
  }

  // 8. BẢNG CÀI ĐẶT THÔNG BÁO 8 NHÓM INLINE (tg_notify:open / tg_notify:toggle:<key>)
  if (data === 'tg_notify:open' || data.startsWith('tg_notify:toggle:')) {
    const user = mongoose.connection.readyState === 1 ? await User.findOne({ telegramChatId: fromId }) : null;
    if (!user) {
      await bot._callTelegramApi('answerCallbackQuery', {
        callback_query_id: id,
        text: 'Vui lòng liên kết tài khoản trước để cài đặt thông báo!',
        show_alert: true,
      });
      return { ok: false, action: 'notify_unlinked' };
    }

    const prefs = telegramAuthSessionService.normalizeTelegramNotificationPrefs(user.telegramNotificationPrefs);
    if (data.startsWith('tg_notify:toggle:')) {
      const key = data.split(':')[2];
      if (key in prefs) {
        prefs[key] = !prefs[key];
        user.telegramNotificationPrefs = prefs;
        await user.save();
      }
    }

    const markup = buildNotifyToggleMarkup(prefs);
    const captionText = [
      `🔔 <b>TRUNG TÂM CÀI ĐẶT THÔNG BÁO TELEGRAM</b>`,
      `👤 ${escapeHtml(user.fullName)} · Giờ ngủ yên tĩnh: <code>${user.quietHoursStart || '23:00'} – ${user.quietHoursEnd || '06:00'}</code>`,
      `🛡️ <i>Lưu ý: Báo động khẩn cấp SOS, cảnh báo bí mật &amp; đăng nhập lạ LUÔN gửi ngay kể cả trong giờ yên tĩnh.</i>`,
      ``,
      `Chạm vào từng mục bên dưới để Bật (✅) / Tắt (⬜):`,
    ].join('\n');

    await bot._callTelegramApi('answerCallbackQuery', {
      callback_query_id: id,
      text: data === 'tg_notify:open' ? 'Mở cài đặt thông báo' : '✅ Đã cập nhật cài đặt thông báo!',
    });

    if (data.startsWith('tg_notify:toggle:') && chatId && messageId) {
      await bot._callTelegramApi('editMessageReplyMarkup', {
        chat_id: chatId,
        message_id: messageId,
        reply_markup: markup,
      }).catch(() => {});
    } else {
      await bot.sendMessage({
        chatId,
        text: captionText,
        parse_mode: 'HTML',
        reply_markup: markup,
      });
    }
    return { ok: true, action: 'notify_prefs_updated', prefs };
  }

  // 9. BẢO MẬT: ĐĂNG XUẤT TẤT CẢ THIẾT BỊ KHÁC TỪ CẢNH BÁO ĐĂNG NHẬP LẠ
  if (data === 'tg_sec:revoke_others') {
    if (mongoose.connection.readyState === 1) {
      const user = await User.findOne({ telegramChatId: fromId }).lean();
      if (user) {
        const authService = require('./authService');
        await authService.revokeOtherSessions(user._id, null, null).catch(() => {});
      }
    }
    await bot._callTelegramApi('answerCallbackQuery', {
      callback_query_id: id,
      text: '🛡️ Đã thu hồi tất cả phiên thiết bị khác!',
      show_alert: true,
    });
    if (chatId && messageId) {
      await bot._callTelegramApi('editMessageText', {
        chat_id: chatId,
        message_id: messageId,
        text: `🛡️ <b>ĐÃ KHÓA &amp; ĐĂNG XUẤT TOÀN BỘ PHIÊN THIẾT BỊ KHÁC!</b>\nNếu nghi ngờ lộ mật khẩu, hãy đổi mật khẩu ngay trên ứng dụng SafeSolo.`,
        parse_mode: 'HTML',
      }).catch(() => {});
    }
    return { ok: true, action: 'security_sessions_revoked' };
  }

  return null;
}

/**
 * Xử lý các luồng hội thoại & lệnh mới của Super-Bot 3.0 trong handleWebhook.
 * Trả về object kết quả nếu đã xử lý, hoặc `null` để fallback về luồng hiện có.
 */
async function handleSuperBotMessage(
  bot,
  msg,
  { chatId, text, lower, fromName, username, user, tocBinding, activePersona },
) {
  // 1. DEEP-LINK XÁC NHẬN ĐĂNG NHẬP / LIÊN KẾT TỪ APP MOBILE (/start tgauth_<nonce>_<sig>)
  if (lower.startsWith('/start tgauth_')) {
    const param = text.split(/\s+/)[1] || '';
    const inspect = telegramAuthSessionService.inspectAppStartToken(param, {
      chatId,
      username,
      fullName: fromName,
    });
    if (!inspect.valid) {
      await bot.sendMessage({
        chatId,
        text: `⚠️ <b>Liên kết xác thực không hợp lệ hoặc đã hết hạn (5 phút).</b>\nHãy quay lại ứng dụng SafeSolo để tạo mã mới.`,
        parse_mode: 'HTML',
      });
      return { ok: false, action: 'tgauth_invalid', reason: inspect.reason };
    }

    const s = inspect.session;
    const isLink = s.mode === 'LINK';
    await bot.sendMessage({
      chatId,
      text: [
        isLink
          ? `🔗 <b>XÁC NHẬN LIÊN KẾT TELEGRAM VỚI ỨNG DỤNG SAFESOLO</b>`
          : `🔐 <b>XÁC NHẬN ĐĂNG NHẬP ỨNG DỤNG SAFESOLO 1-CHẠM</b>`,
        ``,
        `📱 Thiết bị: <b>${escapeHtml(s.deviceName)}</b>`,
        `🌐 Địa chỉ IP: <code>${escapeHtml(s.ipAddress)}</code>`,
        user ? `👤 Tài khoản hiện tại: <b>${escapeHtml(user.fullName)}</b>` : `👤 Tài khoản Telegram: <b>${escapeHtml(fromName)}</b>`,
        ``,
        `👇 Bấm <b>Chấp nhận</b> để hoàn tất ngay lập tức:`,
      ].join('\n'),
      parse_mode: 'HTML',
      reply_markup: {
        inline_keyboard: [
          [
            { text: isLink ? '✅ Chấp nhận Liên kết' : '✅ Chấp nhận Đăng nhập', callback_data: `tg_sess:approve:${s.nonce}` },
            { text: '❌ Từ chối', callback_data: `tg_sess:reject:${s.nonce}` },
          ],
        ],
      },
    });
    return { ok: true, action: 'tgauth_prompt_sent', sessionId: s.sessionId };
  }

  // 2. HỦY HỘI THOẠI ĐANG NHẬP
  if (text === '❌ Hủy Đăng Nhập' || lower === '/cancel') {
    telegramAuthSessionService.clearChatFlowState(chatId);
    await bot.sendMessage({
      chatId,
      text: `Đã hủy thao tác hiện tại.`,
      reply_markup: bot.getMainMenuKeyboard(activePersona),
    });
    return { ok: true, action: 'flow_cancelled' };
  }

  // 3. TIẾP TỤC HỘI THOẠI ĐĂNG NHẬP TRỰC TIẾP HOẶC HỎI AI (FSM STATE)
  const flow = telegramAuthSessionService.getChatFlowState(chatId);
  if (flow && !lower.startsWith('/')) {
    if (flow.step === 'AWAITING_AI_QUESTION') {
      telegramAuthSessionService.clearChatFlowState(chatId);
      return handleSoloCareAiQuery(bot, chatId, user, text, activePersona);
    }

    if (flow.step === 'AWAITING_IDENTIFIER') {
      const contactPhone = msg.contact?.phone_number ? String(msg.contact.phone_number).trim() : '';
      const rawIdentifier = (contactPhone || text || '').trim();
      const normalizedPhone = rawIdentifier.replace(/^\+?84/, '0');

      let foundUser = null;
      if (mongoose.connection.readyState === 1) {
        foundUser = await User.findOne({
          $or: [
            { email: rawIdentifier.toLowerCase() },
            { phoneNumber: rawIdentifier },
            { phoneNumber: normalizedPhone },
            { safeId: rawIdentifier.toUpperCase() },
          ],
        }).lean();
      }

      if (!foundUser) {
        await bot.sendMessage({
          chatId,
          text: `❌ Không tìm thấy tài khoản SafeSolo nào khớp với <code>${escapeHtml(rawIdentifier)}</code>.\nHãy kiểm tra lại Email/SĐT hoặc bấm <b>📱 Lấy Mã QR Quét App</b> để liên kết trực tiếp!`,
          parse_mode: 'HTML',
        });
        return { ok: false, action: 'login_user_not_found' };
      }

      const maskedEmail = foundUser.email
        ? `${foundUser.email.slice(0, 2)}***@${foundUser.email.split('@')[1] || '***'}`
        : '';

      telegramAuthSessionService.setChatFlowState(chatId, 'AWAITING_AUTH_METHOD', {
        targetUserId: String(foundUser._id),
        fullName: foundUser.fullName,
        email: foundUser.email || '',
        maskedEmail,
        hasPassword: Boolean(foundUser.password),
      });

      const methodRow = [];
      if (foundUser.password) {
        methodRow.push({ text: '🔑 Nhập Mật Khẩu (Tự xóa)', callback_data: 'tg_login:method:password' });
      }
      if (foundUser.email && foundUser.email.includes('@')) {
        methodRow.push({ text: '📧 Gửi OTP 6 số về Gmail', callback_data: 'tg_login:method:otp' });
      }
      if (!methodRow.length) {
        methodRow.push({ text: '🔑 Nhập Mật Khẩu', callback_data: 'tg_login:method:password' });
      }

      await bot.sendMessage({
        chatId,
        text: `✅ Tìm thấy tài khoản: <b>${escapeHtml(foundUser.fullName)}</b>${maskedEmail ? ` (<code>${maskedEmail}</code>)` : ''}.\n\nChọn cách xác minh danh tính để đăng nhập an toàn:`,
        parse_mode: 'HTML',
        reply_markup: { inline_keyboard: [methodRow] },
      });
      return { ok: true, action: 'login_choose_method' };
    }

    if (flow.step === 'AWAITING_PASSWORD') {
      // BẢO MẬT BẮT BUỘC: Xóa ngay tin nhắn chứa mật khẩu khỏi khung chat Telegram!
      if (msg.message_id) {
        await bot.deleteMessage(chatId, msg.message_id).catch(() => {});
      }

      const bf = checkLoginBruteForce(`tg:${chatId}`, flow.data.targetUserId);
      if (!bf.allowed) {
        telegramAuthSessionService.clearChatFlowState(chatId);
        await bot.sendMessage({
          chatId,
          text: `⛔ <b>Tạm khóa đăng nhập 15 phút</b> do nhập sai mật khẩu quá 5 lần liên tiếp để bảo vệ tài khoản của bạn.`,
          parse_mode: 'HTML',
          reply_markup: bot.getMainMenuKeyboard('GUEST'),
        });
        return { ok: false, action: 'login_brute_force_locked' };
      }

      const dbUser =
        mongoose.connection.readyState === 1
          ? await User.findById(flow.data.targetUserId)
          : flow.data._mockUser || null;
      const passwordOk = Boolean(dbUser?.password && (await bcrypt.compare(text, dbUser.password)));

      if (!passwordOk) {
        const outcome = recordLoginOutcome(`tg:${chatId}`, flow.data.targetUserId, false);
        await bot.sendMessage({
          chatId,
          text: outcome.locked
            ? `⛔ <b>Sai mật khẩu 5 lần — Đã tạm khóa đăng nhập 15 phút!</b>`
            : `❌ Mật khẩu chưa đúng (còn <b>${outcome.attemptsRemaining}</b> lần thử). Tin nhắn mật khẩu vừa rồi đã được tự động xóa.\nHãy nhập lại mật khẩu hoặc gõ /cancel để hủy:`,
          parse_mode: 'HTML',
        });
        if (outcome.locked) telegramAuthSessionService.clearChatFlowState(chatId);
        return { ok: false, action: 'login_wrong_password', locked: outcome.locked };
      }

      recordLoginOutcome(`tg:${chatId}`, flow.data.targetUserId, true);
      telegramAuthSessionService.clearChatFlowState(chatId);
      telegramAuthSessionService.recordDirectBotLoginStat();

      if (mongoose.connection.readyState === 1 && dbUser) {
        await User.updateMany(
          { _id: { $ne: dbUser._id }, telegramChatId: chatId },
          { $set: { telegramChatId: null, telegramUsername: null } },
        ).catch(() => {});
        dbUser.telegramChatId = chatId;
        if (username) dbUser.telegramUsername = username;
        dbUser.telegramLinkedAt = new Date();
        await dbUser.save();
      }

      const nextPersona = dbUser?.isKycVerified ? 'HERO' : 'USER';
      await bot.sendMessage({
        chatId,
        text: [
          `🎉 <b>ĐĂNG NHẬP TÀI KHOẢN SAFESOLO THÀNH CÔNG!</b>`,
          `👤 Xin chào <b>${escapeHtml(dbUser?.fullName || flow.data.fullName)}</b>`,
          `🛡️ Tin nhắn mật khẩu đã được xóa sạch khỏi lịch sử chat.`,
          ``,
          `Từ giờ bạn sẽ nhận trọn bộ thông báo an toàn &amp; điều khiển SafeSolo ngay trên Telegram!`,
        ].join('\n'),
        parse_mode: 'HTML',
        reply_markup: bot.getMainMenuKeyboard(nextPersona),
      });
      return { ok: true, action: 'direct_login_success', method: 'password' };
    }

    if (flow.step === 'AWAITING_GMAIL_OTP') {
      const otpClean = text.replace(/\s+/g, '');
      try {
        const authService = require('./authService');
        await authService.verifyOTP(flow.data.email, otpClean, {
          deviceName: 'Telegram Bot (@SFESOLOBot)',
          trustDevice: false,
        });
      } catch (err) {
        await bot.sendMessage({
          chatId,
          text: `❌ Mã OTP chưa chính xác hoặc đã hết hạn (${escapeHtml(err.message)}). Vui lòng nhập lại mã 6 số hoặc gõ /cancel:`,
          parse_mode: 'HTML',
        });
        return { ok: false, action: 'login_wrong_otp' };
      }

      telegramAuthSessionService.clearChatFlowState(chatId);
      telegramAuthSessionService.recordDirectBotLoginStat();

      let dbUser = null;
      if (mongoose.connection.readyState === 1) {
        dbUser = await User.findById(flow.data.targetUserId);
        if (dbUser) {
          await User.updateMany(
            { _id: { $ne: dbUser._id }, telegramChatId: chatId },
            { $set: { telegramChatId: null, telegramUsername: null } },
          ).catch(() => {});
          dbUser.telegramChatId = chatId;
          if (username) dbUser.telegramUsername = username;
          dbUser.telegramLinkedAt = new Date();
          await dbUser.save();
        }
      }

      const nextPersona = dbUser?.isKycVerified ? 'HERO' : 'USER';
      await bot.sendMessage({
        chatId,
        text: `🎉 <b>XÁC THỰC GMAIL OTP &amp; ĐĂNG NHẬP TELEGRAM THÀNH CÔNG!</b>\n👤 Xin chào <b>${escapeHtml(dbUser?.fullName || flow.data.fullName)}</b>!`,
        parse_mode: 'HTML',
        reply_markup: bot.getMainMenuKeyboard(nextPersona),
      });
      return { ok: true, action: 'direct_login_success', method: 'gmail_otp' };
    }
  }

  // 4. LỆNH /qr HOẶC NÚT MÃ QR
  if (
    lower === '/qr' ||
    lower === '/link' ||
    text === '📱 Lấy Mã QR Quét App' ||
    text === '📱 Mã QR & Tài Khoản'
  ) {
    return sendBotQrPhotoCard(bot, { chatId, username, fromName, user });
  }

  // 5. LỆNH /login HOẶC NÚT ĐĂNG NHẬP TRỰC TIẾP
  if (lower === '/login' || text === '🔐 Đăng Nhập Tài Khoản') {
    telegramAuthSessionService.setChatFlowState(chatId, 'AWAITING_IDENTIFIER', {});
    await bot.sendMessage({
      chatId,
      text: `🔐 <b>ĐĂNG NHẬP TÀI KHOẢN SAFESOLO TRỰC TIẾP</b>\n\nNhập <b>Email</b>, <b>Số điện thoại</b> hoặc <b>SafeID</b> của bạn (hoặc bấm nút chia sẻ SĐT nhanh bên dưới):`,
      parse_mode: 'HTML',
      reply_markup: {
        keyboard: [
          [{ text: '📱 Chia sẻ SĐT Telegram 1-chạm', request_contact: true }],
          [{ text: '❌ Hủy Đăng Nhập' }],
        ],
        resize_keyboard: true,
        one_time_keyboard: true,
      },
    });
    return { ok: true, action: 'login_prompted' };
  }

  // 6. LỆNH /logout
  if (lower === '/logout') {
    await bot.sendMessage({
      chatId,
      text: `🔓 Xác nhận ngắt liên kết tài khoản SafeSolo khỏi Telegram này?`,
      parse_mode: 'HTML',
      reply_markup: {
        inline_keyboard: [
          [
            { text: '✅ Xác nhận Đăng xuất', callback_data: 'tg_logout:confirm' },
            { text: '❌ Hủy', callback_data: 'tg_logout:cancel' },
          ],
        ],
      },
    });
    return { ok: true, action: 'logout_prompted' };
  }

  // 7. LỆNH /meds — TỦ THUỐC HÔM NAY
  if (lower === '/meds' || text === '💊 Tủ Thuốc Hôm Nay') {
    return sendTodayMedicationsCard(bot, chatId, user, activePersona);
  }

  // 8. LỆNH /ice — HỒ SƠ Y TẾ KHẨN CẤP & QR 115
  if (lower === '/ice' || text === '🏥 Hồ Sơ Y Tế & QR ICE') {
    return sendPersonalIceCard(bot, chatId, user, activePersona);
  }

  // 9. LỆNH /family — VÒNG GIA ĐÌNH & PING 2 CHIỀU
  if (lower === '/family' || text === '👨‍👩‍👧‍👦 Vòng Gia Đình') {
    return sendFamilyCircleCard(bot, chatId, user, activePersona);
  }

  // 10. LỆNH /notify — TRUNG TÂM CÀI ĐẶT THÔNG BÁO 8 NHÓM
  if (lower === '/notify' || text === '🔔 Cài Đặt Thông Báo') {
    if (!user) {
      await bot.sendMessage({
        chatId,
        text: `🔔 Hãy đăng nhập hoặc quét Mã QR trước để tùy chỉnh 8 nhóm thông báo cá nhân hóa!`,
        parse_mode: 'HTML',
        reply_markup: bot.getMainMenuKeyboard('GUEST'),
      });
      return { ok: true, action: 'notify_guest' };
    }
    const prefs = telegramAuthSessionService.normalizeTelegramNotificationPrefs(user.telegramNotificationPrefs);
    await bot.sendMessage({
      chatId,
      text: [
        `🔔 <b>TRUNG TÂM CÀI ĐẶT THÔNG BÁO TELEGRAM</b>`,
        `👤 ${escapeHtml(user.fullName)} · Giờ ngủ yên tĩnh: <code>${user.quietHoursStart || '23:00'} – ${user.quietHoursEnd || '06:00'}</code>`,
        `🛡️ <i>Báo động khẩn cấp SOS, cảnh báo bí mật &amp; đăng nhập lạ LUÔN gửi ngay không bị chặn.</i>`,
      ].join('\n'),
      parse_mode: 'HTML',
      reply_markup: buildNotifyToggleMarkup(prefs),
    });
    return { ok: true, action: 'notify_menu_sent' };
  }

  // 11. LỆNH /ask — TRỢ LÝ SOLOCARE AI SƠ CỨU & THUỐC
  if (lower.startsWith('/ask') || text === '🤖 Hỏi SoloCare AI') {
    const inlineQuestion = lower.startsWith('/ask') ? text.slice(4).trim() : '';
    if (inlineQuestion) {
      return handleSoloCareAiQuery(bot, chatId, user, inlineQuestion, activePersona);
    }
    telegramAuthSessionService.setChatFlowState(chatId, 'AWAITING_AI_QUESTION', {});
    await bot.sendMessage({
      chatId,
      text: `🤖 <b>TRỢ LÝ SƠ CỨU &amp; AN TOÀN THUỐC SOLOCARE AI</b>\nHãy nhắn câu hỏi của bạn (VD: <i>"Sơ cứu người bị ngất xỉu thế nào?"</i> hoặc <i>"Mình dị ứng Penicillin có uống được Augmentin không?"</i>):`,
      parse_mode: 'HTML',
    });
    return { ok: true, action: 'ai_question_prompted' };
  }

  // 12. LỆNH /account — THÔNG TIN TÀI KHOẢN & BẢO MẬT
  if (lower === '/account') {
    const sessionsCount = Array.isArray(user?.activeSessions) ? user.activeSessions.length : 0;
    await bot.sendMessage({
      chatId,
      text: user
        ? [
            `⚙️ <b>TÀI KHOẢN &amp; BẢO MẬT SAFESOLO</b>`,
            `👤 Họ tên: <b>${escapeHtml(user.fullName)}</b>`,
            user.safeId ? `🪪 SafeID: <code>${user.safeId}</code>` : '',
            user.email ? `📧 Email: <code>${escapeHtml(user.email)}</code>` : '',
            `🆔 Mã Telegram: <code>${chatId}</code>`,
            `📱 Phiên thiết bị đang hoạt động: <b>${sessionsCount}</b>`,
            tocBinding ? `🎖️ Quyền TOC: <b>${tocBinding.role.toUpperCase()} (${tocBinding.badgeNumber})</b>` : '',
          ]
            .filter(Boolean)
            .join('\n')
        : `⚙️ Telegram này chưa liên kết tài khoản SafeSolo (Mã Telegram: <code>${chatId}</code>).`,
      parse_mode: 'HTML',
      reply_markup: {
        inline_keyboard: user
          ? [
              [
                { text: '📱 Lấy Mã QR Quét App', callback_data: 'tg_qr:refresh' },
                { text: '🔔 Cài Đặt Thông Báo', callback_data: 'tg_notify:open' },
              ],
              [
                { text: '🚫 Đăng Xuất Thiết Bị Khác', callback_data: 'tg_sec:revoke_others' },
                { text: '🔓 Ngắt Liên Kết', callback_data: 'tg_logout:prompt' },
              ],
            ]
          : [
              [
                { text: '🔐 Đăng Nhập Tài Khoản', callback_data: 'tg_login:start' },
                { text: '📱 Lấy Mã QR Quét App', callback_data: 'tg_qr:refresh' },
              ],
            ],
      },
    });
    return { ok: true, action: 'account_displayed' };
  }

  return null;
}

/**
 * Web Admin Broadcast Thông báo cộng đồng / khẩn cấp qua Telegram (có ghi CommunicationLog)
 */
async function broadcastAdminAnnouncement(bot, { targetGroup = 'ALL_USERS', title, message, adminUser = {} }) {
  const cleanTitle = String(title || 'Thông báo từ Trung tâm SafeSolo TOC').trim();
  const cleanMsg = String(message || '').trim();
  const group = String(targetGroup || 'ALL_USERS').toUpperCase();

  const chatIds = new Set();
  if (mongoose.connection.readyState === 1) {
    if (group === 'TOC_ADMINS') {
      const bindings = await communicationHubService.listActiveTocBindings();
      bindings.forEach((b) => {
        if (b.isActive && b.telegramChatId) chatIds.add(String(b.telegramChatId));
      });
    } else if (group === 'VERIFIED_HEROES') {
      const heroes = await User.find({
        isKycVerified: true,
        isActive: { $ne: false },
        telegramChatId: { $regex: /^-?\d+$/ },
      })
        .select('telegramChatId')
        .lean();
      heroes.forEach((h) => chatIds.add(String(h.telegramChatId)));
    } else {
      const users = await User.find({
        isActive: { $ne: false },
        telegramChatId: { $regex: /^-?\d+$/ },
      })
        .select('telegramChatId')
        .lean();
      users.forEach((u) => chatIds.add(String(u.telegramChatId)));
    }
  }

  const formatted = [
    `📢 <b>[THÔNG BÁO CHÍNH THỨC SAFESOLO TOC]</b>`,
    `📌 <b>${escapeHtml(cleanTitle)}</b>`,
    ``,
    escapeHtml(cleanMsg),
    ``,
    `✍️ <i>Ban hành bởi: ${escapeHtml(adminUser.name || 'Tổng Chỉ Huy TOC')} (${escapeHtml(adminUser.badgeNumber || 'TOC-ADMIN')})</i>`,
  ].join('\n');

  const settled = await Promise.allSettled(
    [...chatIds].map((chatId) =>
      bot.sendMessage({
        chatId,
        text: formatted,
        parse_mode: 'HTML',
        hubMeta: {
          templateType: 'ADMIN_BROADCAST',
          recipientRole: group === 'TOC_ADMINS' ? 'TOC_ADMIN' : group === 'VERIFIED_HEROES' ? 'HERO' : 'USER',
        },
      }),
    ),
  );

  const deliveredCount = settled.filter((r) => r.status === 'fulfilled' && r.value?.ok).length;
  return {
    targetGroup: group,
    targetCount: chatIds.size,
    deliveredCount,
    failedCount: chatIds.size - deliveredCount,
    sentAt: new Date().toISOString(),
  };
}

module.exports = {
  NOTIFY_PREF_META,
  isNowInQuietHoursVn,
  buildNotifyToggleMarkup,
  sendSmartNotification,
  sendBotQrPhotoCard,
  sendTodayMedicationsCard,
  sendPersonalIceCard,
  sendFamilyCircleCard,
  handleSoloCareAiQuery,
  handleSuperBotCallback,
  handleSuperBotMessage,
  broadcastAdminAnnouncement,
};
