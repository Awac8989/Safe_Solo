const AlertEvent = require('../models/AlertEvent');
const User = require('../models/User');
const { toIso } = require('../lib/mongoCore');
const { sendAlertFanout } = require('./fcmService');

function mapAlertEventDoc(doc, user = null) {
  if (!doc) {
    return null;
  }

  const row = doc.toObject ? doc.toObject() : doc;
  return {
    id: row._id,
    _id: row._id,
    userId: row.userId,
    level: row.level,
    status: row.status,
    source: row.source,
    title: row.title,
    message: row.message,
    metadata: row.metadata || {},
    createdAt: toIso(row.createdAt),
    user,
  };
}

function mapUserSummary(user) {
  if (!user) {
    return null;
  }

  const row = user.toObject ? user.toObject() : user;
  return {
    id: row._id,
    fullName: row.fullName,
    phoneNumber: row.phoneNumber,
    role: row.role,
    currentStatus: row.currentStatus,
  };
}

async function createAlertEvent({ userId, level, status, source, title, message, metadata = {} }) {
  const event = await AlertEvent.create({
    userId,
    level,
    status,
    source,
    title,
    message,
    metadata,
  });

  const mapped = mapAlertEventDoc(event);

  try {
    await sendAlertFanout(mapped);
  } catch (error) {
    console.warn('FCM alert dispatch skipped:', error.message);
  }

  // Nhóm 42: Fan-out Thông báo Thời gian thực sang Telegram Super-Bot 3.0 theo đúng 8 nhóm công tắc người dùng
  try {
    const statusUpper = String(status || '').toUpperCase();
    const levelUpper = String(level || '').toUpperCase();
    let tgCategory = null;
    let inlineKeyboard = null;
    let bypassQuietHours = false;

    if (['NEW_DEVICE_LOGIN', 'PASSWORD_RESET_SUCCESS', 'LOCKED', 'FORGOT_PASSWORD_REQUESTED'].includes(statusUpper)) {
      tgCategory = 'securityAlerts';
      bypassQuietHours = true;
      if (statusUpper === 'NEW_DEVICE_LOGIN') {
        inlineKeyboard = [
          [{ text: '🚫 Đăng xuất tất cả thiết bị khác', callback_data: 'tg_sec:revoke_others' }],
        ];
      }
    } else if (statusUpper.includes('VITALS') || statusUpper.includes('BATTERY') || statusUpper.includes('WATCH')) {
      tgCategory = 'batteryAndWatchAlerts';
      bypassQuietHours = levelUpper === 'CRITICAL' || statusUpper.includes('CRITICAL');
    } else if (statusUpper.includes('JOURNEY')) {
      tgCategory = 'journeyAlerts';
      inlineKeyboard = [[{ text: '💚 Điểm danh an toàn ngay', callback_data: `checkin:${userId}` }]];
    } else if (statusUpper.includes('DISASTER') || statusUpper.includes('HAZARD')) {
      tgCategory = 'hazardAlerts';
      inlineKeyboard = [[{ text: '💚 Tôi vẫn an toàn', callback_data: `checkin:${userId}` }]];
    } else if (statusUpper.includes('FAMILY_PING')) {
      tgCategory = 'familyPings';
      inlineKeyboard = [
        [
          { text: '💚 Mình ổn!', callback_data: 'tg_fam:ping:SAFE' },
          { text: '📞 Sẽ gọi lại', callback_data: 'tg_fam:ping:CALL_ME' },
        ],
      ];
    } else if (statusUpper === 'AUTO_WIPE_DUE') {
      tgCategory = 'securityAlerts';
    }

    if (tgCategory && userId) {
      const telegramBotService = require('./telegramBotService');
      await telegramBotService.sendSmartNotification(String(userId), tgCategory, {
        title: title || 'Thông báo từ SafeSolo',
        body: message || '',
        bypassQuietHours,
        inlineKeyboard,
        dedupKey: `tg:alert:${userId}:${statusUpper}`,
        dedupWindowMs: 45000,
      });
    }
  } catch (tgErr) {
    console.warn('Telegram smart notification fanout skipped:', tgErr.message);
  }

  return mapped;
}

async function listAlertEvents({ userId, page = 1, limit = 50 }) {
  const safePage = Math.max(Number(page) || 1, 1);
  const safeLimit = Math.min(Math.max(Number(limit) || 50, 1), 100);
  const query = userId ? { userId } : {};

  const [events, total] = await Promise.all([
    AlertEvent.find(query)
      .sort({ createdAt: -1 })
      .skip((safePage - 1) * safeLimit)
      .limit(safeLimit),
    AlertEvent.countDocuments(query),
  ]);

  const userIds = [...new Set(events.map((event) => event.userId).filter(Boolean))];
  const users = await User.find({ _id: { $in: userIds } });
  const userMap = new Map(users.map((user) => [user._id, mapUserSummary(user)]));
  const mapped = events.map((event) => mapAlertEventDoc(event, userMap.get(event.userId) || null));

  return {
    items: mapped,
    page: safePage,
    limit: safeLimit,
    total,
  };
}

module.exports = {
  createAlertEvent,
  listAlertEvents,
};
