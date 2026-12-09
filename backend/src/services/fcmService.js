const fs = require('fs');
const path = require('path');

const admin = require('firebase-admin');

const GuardianRelationship = require('../models/GuardianRelationship');
const FriendConnection = require('../models/FriendConnection');
const User = require('../models/User');
const { sanitizeUser } = require('../lib/utils');

let initialized = false;

function parseServiceAccountJson() {
  const rawJson = process.env.FIREBASE_SERVICE_ACCOUNT_JSON || '';
  if (rawJson.trim()) {
    return JSON.parse(rawJson);
  }

  const serviceAccountPath = process.env.FIREBASE_SERVICE_ACCOUNT_PATH || '';
  if (serviceAccountPath.trim()) {
    const absolutePath = path.isAbsolute(serviceAccountPath)
      ? serviceAccountPath
      : path.resolve(process.cwd(), serviceAccountPath);
    if (fs.existsSync(absolutePath)) {
      return JSON.parse(fs.readFileSync(absolutePath, 'utf8'));
    }
  }

  return null;
}

function isConfigured() {
  try {
    return Boolean(parseServiceAccountJson());
  } catch (_error) {
    return false;
  }
}

function ensureInitialized() {
  if (initialized) {
    return true;
  }

  const serviceAccount = parseServiceAccountJson();
  if (!serviceAccount) {
    return false;
  }

  if (!admin.apps.length) {
    admin.initializeApp({
      credential: admin.credential.cert(serviceAccount),
    });
  }

  initialized = true;
  return true;
}

function normalizeTokens(tokens) {
  return [...new Set((tokens || [])
    .map((item) => String(item || '').trim())
    .filter(Boolean))];
}

function shouldBroadcastEvent(event) {
  const status = String(event?.status || '').toUpperCase();
  const level = String(event?.level || '').toUpperCase();
  if (
    level === 'SOS' ||
    level === 'WARNING' ||
    level === 'CRITICAL' ||
    level === 'EMERGENCY' ||
    level === 'LEVEL_4_RESCUE_CALL' ||
    level === 'VAULT_72H_RELEASE'
  ) {
    return true;
  }
  return new Set([
    'REMINDER',
    'REMINDER_SENT',
    'CHECKIN_OVERDUE',
    'DEADMAN_LEVEL_1',
    'DEADMAN_LEVEL_2',
    'DEADMAN_LEVEL_3',
    'COMMUNITY_HELP_REQUESTED',
    'WARNING_TRIGGERED',
    'RESCUE_CALL_QUEUED',
    'VOLUNTEER_ACCEPTED',
    'SILENT_DURESS',
    'FALL_DETECTED',
    'SHAKE_SOS',
    'GEOFENCE_HOME_ARRIVAL',
    'AUTO_CHECKIN',
    'AUTO_WIPE_DUE',
    'VAULT_RELEASED',
    'VAULT_UNLOCKED_SENT_TO_GUARDIANS',
    'SOS_BROADCASTED',
    'SOS_DISPATCHED',
    'LEVEL_3_SOS',
    'GUARDIAN_SOS',
    'GUARDIAN_SOS_ESCALATION',
    'GUARDIAN_UNACK_ESCALATED',
    'DISASTER_ALERT_CREATED',
    'DISASTER_ALERT_RESOLVED',
    'HERO_DISPATCH_REQUEST',
    'INCIDENT_CREATED',
    'INCOMING_CALL',
    'SAFETY_TIMER_OVERDUE',
  ]).has(status);
}

function detectEventKind(event) {
  const status = String(event?.status || '').toUpperCase();
  const level = String(event?.level || '').toUpperCase();
  const source = String(event?.source || '').toUpperCase();
  const actionType = String(event?.metadata?.actionType || '').toUpperCase();

  if (status === 'SILENT_DURESS' || level.includes('DURESS') || actionType === 'SILENT_DURESS') {
    return 'silent_sos';
  }
  if (
    status === 'SOS_BROADCASTED' ||
    status === 'COMMUNITY_HELP_REQUESTED' ||
    source.includes('rescue') ||
    actionType.includes('RESCUE')
  ) {
    return 'rescue_incident';
  }
  if (
    status === 'DEADMAN_LEVEL_3' ||
    status === 'DEADMAN_LEVEL_2' ||
    status === 'DEADMAN_LEVEL_1' ||
    status === 'CHECKIN_OVERDUE' ||
    status === 'REMINDER' ||
    status === 'REMINDER_SENT' ||
    status === 'WARNING_TRIGGERED' ||
    status === 'RESCUE_CALL_QUEUED' ||
    status === 'VOLUNTEER_ACCEPTED' ||
    level === 'WARNING'
  ) {
    return 'deadman';
  }
  if (status === 'FALL_DETECTED') {
    return 'fall_detected';
  }
  if (status === 'SHAKE_SOS') {
    return 'shake_sos';
  }
  if (status === 'GEOFENCE_HOME_ARRIVAL' || status === 'AUTO_CHECKIN') {
    return 'auto_checkin';
  }
  if (status === 'AUTO_WIPE_DUE') {
    return 'auto_wipe';
  }
  if (status === 'VAULT_RELEASED') {
    return 'vault_released';
  }
  return 'generic';
}

function buildPrettyCopy(event, role = 'victim') {
  const kind = detectEventKind(event);
  const status = String(event?.status || '').toUpperCase();
  const title = String(event?.title || '').trim();
  const message = String(event?.message || '').trim();
  const actor = role === 'guardian' ? 'Người được bảo hộ' : 'SafeSolo';

  const templates = {
    silent_sos: {
      guardian: {
        title: 'SOS thầm lặng',
        body: 'Người dùng đang ở tình huống có thể bị ép buộc. Mở SafeSolo ngay để kiểm tra vị trí và hỗ trợ.',
      },
      victim: {
        title: 'Đã ghi nhận tín hiệu an toàn',
        body: 'SafeSolo đang xử lý tín hiệu bảo vệ của bạn trong chế độ im lặng.',
      },
    },
    rescue_incident: {
      guardian: {
        title: 'Có ca cứu hộ mới',
        body: 'Một yêu cầu hỗ trợ cộng đồng vừa được tạo. Hãy vào ứng dụng để nhận nhiệm vụ hoặc theo dõi.',
      },
      victim: {
        title: 'Đang kết nối hỗ trợ',
        body: 'Yêu cầu trợ giúp của bạn đã được gửi đến cộng đồng hiệp sĩ.',
      },
    },
    deadman: {
      guardian: {
        title: 'Cảnh báo điểm danh',
        body: 'Người dùng đã chạm ngưỡng cảnh báo check-in. Vui lòng kiểm tra trạng thái ngay.',
      },
      victim: {
        title: 'Nhắc điểm danh',
        body: 'Đã đến khung thời gian xác nhận an toàn. Bấm vào SafeSolo để điểm danh.',
      },
    },
    deadman_reminder: {
      guardian: {
        title: 'Nhắc điểm danh',
        body: 'SafeSolo vừa gửi nhắc nhở check-in đến người dùng.',
      },
      victim: {
        title: 'Nhắc điểm danh',
        body: 'Đã đến lúc xác nhận bạn vẫn an toàn.',
      },
    },
    deadman_warning: {
      guardian: {
        title: 'Cảnh báo khẩn',
        body: 'Người dùng đã quá hạn check-in. Hệ thống đang nâng mức cảnh báo.',
      },
      victim: {
        title: 'Cảnh báo quá hạn',
        body: 'Bạn đã quá hạn check-in, vui lòng phản hồi ngay.',
      },
    },
    rescue_call: {
      guardian: {
        title: 'Đã sẵn sàng cứu hộ',
        body: 'Hệ thống đã chuyển ca sang hàng đợi gọi cứu hộ và hiệp sĩ.',
      },
      victim: {
        title: 'Đang gọi hỗ trợ',
        body: 'SafeSolo đã chuyển sự cố của bạn sang hàng đợi cứu hộ.',
      },
    },
    volunteer_accepted: {
      guardian: {
        title: 'Hiệp sĩ đã nhận ca',
        body: 'Một hiệp sĩ KYC đã nhận nhiệm vụ hỗ trợ. Vui lòng theo dõi diễn biến.',
      },
      victim: {
        title: 'Có người đang hỗ trợ',
        body: 'Một hiệp sĩ đã nhận ca cứu hộ và đang tiếp cận bạn.',
      },
    },
    fall_detected: {
      guardian: {
        title: 'Phát hiện té ngã',
        body: 'Thiết bị gửi tín hiệu nghi ngờ té ngã. Hãy kiểm tra người dùng càng sớm càng tốt.',
      },
      victim: {
        title: 'Đã ghi nhận chuyển động bất thường',
        body: 'SafeSolo đang theo dõi tín hiệu an toàn trên thiết bị của bạn.',
      },
    },
    shake_sos: {
      guardian: {
        title: 'SOS từ lắc máy',
        body: 'Thiết bị kích hoạt tín hiệu SOS từ chuyển động. Mở SafeSolo để xem chi tiết.',
      },
      victim: {
        title: 'Đã gửi tín hiệu SOS',
        body: 'SafeSolo đã ghi nhận yêu cầu hỗ trợ khẩn cấp của bạn.',
      },
    },
    auto_checkin: {
      guardian: {
        title: 'Tự check-in thành công',
        body: 'Người dùng vừa quay về vùng an toàn và hệ thống đã cập nhật điểm danh.',
      },
      victim: {
        title: 'Điểm danh tự động',
        body: 'SafeSolo đã xác nhận bạn đang ở vùng an toàn.',
      },
    },
    auto_wipe: {
      guardian: {
        title: 'Auto-wipe đã kích hoạt',
        body: 'Hệ thống đã xoá dữ liệu nhạy cảm cục bộ theo chính sách an toàn.',
      },
      victim: {
        title: 'Đã bảo vệ dữ liệu',
        body: 'SafeSolo đã xử lý chính sách auto-wipe trên thiết bị.',
      },
    },
    vault_released: {
      guardian: {
        title: 'Két sinh tử đã mở',
        body: 'Dữ liệu két sinh tử đã được giải mã và sẵn sàng cho người được uỷ quyền.',
      },
      victim: {
        title: 'Két sinh tử đã được cập nhật',
        body: 'SafeSolo đã ghi nhận trạng thái mới của két sinh tử.',
      },
    },
    generic: {
      guardian: {
        title: title || 'SafeSolo cảnh báo',
        body: message || `Cảnh báo từ ${actor.toLowerCase()}: ${status || 'đã cập nhật'}.`,
      },
      victim: {
        title: title || 'SafeSolo cập nhật',
        body: message || `Trạng thái của bạn: ${status || 'đã cập nhật'}.`,
      },
    },
  };

  const copy = templates[kind]?.[role] || templates.generic[role];
  if (kind === 'deadman' && status === 'REMINDER_SENT') {
    return {
      notification: {
        title: `SafeSolo · ${templates.deadman_reminder[role].title}`,
        body: templates.deadman_reminder[role].body,
      },
    };
  }
  if (kind === 'deadman' && status === 'WARNING_TRIGGERED') {
    return {
      notification: {
        title: `SafeSolo · ${templates.deadman_warning[role].title}`,
        body: templates.deadman_warning[role].body,
      },
    };
  }
  if (kind === 'deadman' && status === 'RESCUE_CALL_QUEUED') {
    return {
      notification: {
        title: `SafeSolo · ${templates.rescue_call[role].title}`,
        body: templates.rescue_call[role].body,
      },
    };
  }
  if (kind === 'deadman' && status === 'VOLUNTEER_ACCEPTED') {
    return {
      notification: {
        title: `SafeSolo · ${templates.volunteer_accepted[role].title}`,
        body: templates.volunteer_accepted[role].body,
      },
    };
  }
  return {
    notification: {
      title: `SafeSolo · ${copy.title}`,
      body: copy.body,
    },
  };
}

function buildNotificationPayload(event, role = 'victim') {
  return buildPrettyCopy(event, role);
}

function buildDataPayload(event, role = 'victim') {
  return {
    type: 'alert_event',
    role,
    eventId: String(event?.id || event?._id || ''),
    userId: String(event?.userId || ''),
    level: String(event?.level || ''),
    status: String(event?.status || ''),
    source: String(event?.source || ''),
  };
}

async function registerPushToken(userId, token) {
  if (!userId || !token) {
    return null;
  }

  await User.updateOne(
    { _id: userId },
    {
      $addToSet: {
        pushTokens: String(token).trim(),
      },
    },
  );

  return true;
}

async function removePushToken(userId, token) {
  if (!userId || !token) {
    return null;
  }

  await User.updateOne(
    { _id: userId },
    {
      $pull: {
        pushTokens: String(token).trim(),
      },
    },
  );

  return true;
}

async function getVictimTokens(userId) {
  const user = await User.findById(userId).lean();
  return {
    user,
    tokens: normalizeTokens(user?.pushTokens || []),
  };
}

async function getGuardianTokens(userId) {
  const cleanUserId = String(userId || '').trim();
  if (!cleanUserId) return [];

  const [relationships, friendConns] = await Promise.all([
    GuardianRelationship.find({
      requesterId: cleanUserId,
      status: 'ACCEPTED',
    }).lean().catch(() => []),
    FriendConnection.find({
      $or: [{ requesterId: cleanUserId }, { recipientId: cleanUserId }],
      status: 'ACCEPTED',
      relationshipType: 'GUARDIAN_SOS',
    }).lean().catch(() => []),
  ]);

  const guardianIdSet = new Set();
  for (const rel of relationships || []) {
    if (rel?.guardianId && String(rel.guardianId) !== cleanUserId) {
      guardianIdSet.add(String(rel.guardianId));
    }
  }
  for (const fc of friendConns || []) {
    const peerId = String(fc.requesterId) === cleanUserId ? String(fc.recipientId) : String(fc.requesterId);
    if (peerId && peerId !== cleanUserId) {
      guardianIdSet.add(peerId);
    }
  }

  const guardianIds = [...guardianIdSet];
  const guardians = guardianIds.length
    ? await User.find({ _id: { $in: guardianIds }, isActive: { $ne: false } }).lean()
    : [];
  const tokens = [];
  for (const guardian of guardians || []) {
    tokens.push(...normalizeTokens(guardian.pushTokens || []));
  }
  return normalizeTokens(tokens);
}

async function sendMulticast(tokens, event, role = 'victim') {
  const safeTokens = normalizeTokens(tokens);
  if (!safeTokens.length || !isConfigured() || !ensureInitialized()) {
    return {
      skipped: true,
      reason: 'FCM not configured',
      tokens: safeTokens.length,
    };
  }

  const payload = {
    tokens: safeTokens,
    ...buildNotificationPayload(event, role),
    data: buildDataPayload(event, role),
  };

  const response = await admin.messaging().sendEachForMulticast(payload);
  return {
    skipped: false,
    successCount: response.successCount,
    failureCount: response.failureCount,
    responses: response.responses.map((item) => ({
      success: item.success,
      messageId: item.messageId || null,
      error: item.error ? item.error.message : null,
    })),
  };
}

async function sendAlertFanout(event) {
  if (!event || !shouldBroadcastEvent(event)) {
    return { skipped: true, reason: 'Event not eligible for push' };
  }

  const isCovert =
    event?.metadata?.covert === true ||
    String(event?.status || '').toUpperCase() === 'SILENT_DURESS';
  const skipGuardianFcmFanout = event?.metadata?.skipGuardianFcmFanout === true;

  // Nhóm 66 (Duress Firewall): Tuyệt đối KHÔNG gửi push báo động về thiết bị nạn nhân khi covert/Duress PIN!
  const victimTokens = isCovert ? [] : (await getVictimTokens(event.userId)).tokens;
  const guardianTokens = skipGuardianFcmFanout ? [] : await getGuardianTokens(event.userId);
  if (!victimTokens.length && !guardianTokens.length) {
    return { skipped: true, reason: 'No push tokens registered' };
  }

  const results = {};
  if (victimTokens.length) {
    results.victim = await sendMulticast(victimTokens, event, 'victim');
  }
  if (guardianTokens.length) {
    results.guardian = await sendMulticast(guardianTokens, event, 'guardian');
  }

  return results;
}

/**
 * Nhóm 66: Đẩy cảnh báo SOS ưu tiên cao (Data-Only High Priority + DND Bypass channel)
 * CHỈ gửi tới thiết bị Người bảo hộ (KHÔNG bao giờ gửi về thiết bị nạn nhân — bảo toàn tường lửa Duress).
 */
async function sendGuardianSosPush(victimId, payload = {}) {
  try {
    const guardianTokens = normalizeTokens(await getGuardianTokens(victimId));
    if (!guardianTokens.length || !isConfigured() || !ensureInitialized()) {
      return {
        skipped: true,
        reason: guardianTokens.length ? 'FCM not configured' : 'No guardian push tokens',
        tokens: guardianTokens.length,
        successCount: 0,
        failureCount: 0,
      };
    }

    const escalationStep = Number(payload.escalationStep || 1);
    const isEscalation = Boolean(payload.isEscalation || escalationStep > 1);
    const victimName = String(payload.victimName || 'Người thân SafeSolo');
    const incidentType = String(payload.incidentType || 'MANUAL_SOS_P1');
    const covert = Boolean(payload.covert);

    const dataPayload = {
      type: isEscalation ? 'GUARDIAN_SOS_ESCALATION' : 'GUARDIAN_SOS_ALERT',
      channelId: 'safesolo_emergency_fullscreen_v66',
      incidentId: String(payload.incidentId || ''),
      shareToken: String(payload.shareToken || ''),
      trackingUrl: String(payload.trackingUrl || ''),
      victimId: String(victimId || ''),
      victimName,
      victimPhone: String(payload.victimPhone || ''),
      incidentType,
      severityLevel: String(payload.severityLevel || (covert ? 'P0_SILENT' : 'P1_CRITICAL')),
      escalationStep: String(escalationStep),
      covert: String(covert),
      lat: payload.lat != null ? String(payload.lat) : '',
      lng: payload.lng != null ? String(payload.lng) : '',
      heartRate: payload.heartRate != null ? String(payload.heartRate) : '',
      spO2: payload.spO2 != null ? String(payload.spO2) : '',
      battery: payload.battery != null ? String(payload.battery) : '',
      sbarOneLiner: String(payload.sbarOneLiner || '').slice(0, 320),
      triggeredAt: String(payload.triggeredAt || new Date().toISOString()),
    };

    const title = isEscalation
      ? `🚨 NHẮC LẶP BƯỚC ${escalationStep}/3: ${victimName} CẦN CỨU GẤP!`
      : covert
        ? `🆘 CẢNH BÁO KÍN ĐÁO: ${victimName} GẶP NGUY HIỂM`
        : `🆘 KHẨN CẤP SOS: ${victimName} ĐANG GẶP NẠN!`;
    const body =
      dataPayload.sbarOneLiner ||
      `${incidentType} · Chạm ngay để xem vị trí trực tiếp, sinh hiệu và xác nhận hỗ trợ.`;

    const response = await admin.messaging().sendEachForMulticast({
      tokens: guardianTokens,
      data: dataPayload,
      android: {
        priority: 'high',
        ttl: 120 * 1000,
      },
      apns: {
        headers: {
          'apns-priority': '10',
        },
        payload: {
          aps: {
            alert: { title, body },
            sound: 'default',
            'content-available': 1,
          },
        },
      },
    });

    return {
      skipped: false,
      tokens: guardianTokens.length,
      successCount: response.successCount,
      failureCount: response.failureCount,
    };
  } catch (err) {
    return {
      skipped: true,
      reason: err.message,
      tokens: 0,
      successCount: 0,
      failureCount: 0,
    };
  }
}

async function sendDirectToUser(userId, event) {
  const { tokens } = await getVictimTokens(userId);
  return sendMulticast(tokens, event, 'victim');
}

/**
 * Nhóm 29: Đẩy thông báo ưu tiên cao nhất (Data-Only High Priority) tới Hiệp sĩ.
 * CHỈ chứa dữ liệu Tầng 1 đã làm mờ (tọa độ fuzzed, khoảng cách, loại sự cố, mức độ)
 * để Android Native Wake/Full-Screen Alarm hoạt động ngay cả khi tắt màn hình mà không lộ PII.
 */
async function sendHeroDispatchPush(volunteerId, fuzzedPayload = {}) {
  try {
    const { tokens } = await getVictimTokens(volunteerId);
    const safeTokens = normalizeTokens(tokens);
    if (!safeTokens.length || !isConfigured() || !ensureInitialized()) {
      return {
        skipped: true,
        reason: safeTokens.length ? 'FCM not configured' : 'No hero push tokens',
        tokens: safeTokens.length,
      };
    }

    const dataPayload = {
      type: 'HERO_DISPATCH_REQUEST',
      channelId: 'safesolo_hero_dispatch_alarm_v66',
      incidentId: String(fuzzedPayload.incidentId || fuzzedPayload.id || ''),
      incidentType: String(fuzzedPayload.incidentType || 'MANUAL_SOS_P1'),
      severityLevel: String(fuzzedPayload.severityLevel || 'P1_CRITICAL'),
      responderRoleOffered: String(fuzzedPayload.responderRoleOffered || 'PRIMARY_RESPONDER'),
      distanceKm: String(fuzzedPayload.distanceKm ?? ''),
      distanceMeters: String(fuzzedPayload.distanceMeters ?? ''),
      fuzzedLat: String(fuzzedPayload.fuzzedLat ?? ''),
      fuzzedLng: String(fuzzedPayload.fuzzedLng ?? ''),
      approxAddress: String(fuzzedPayload.approxAddress || 'Khu vực lân cận'),
      isRingExpanded: String(Boolean(fuzzedPayload.isRingExpanded)),
      isReassigned: String(Boolean(fuzzedPayload.isReassigned)),
      expiresAt: String(fuzzedPayload.expiresAt || new Date(Date.now() + 30000).toISOString()),
    };

    const response = await admin.messaging().sendEachForMulticast({
      tokens: safeTokens,
      data: dataPayload,
      android: {
        priority: 'high',
        ttl: 30 * 1000,
      },
      apns: {
        headers: {
          'apns-priority': '10',
        },
        payload: {
          aps: {
            alert: {
              title: '🆘 ĐIỀU PHỐI HIỆP SĨ KHẨN CẤP',
              body: `${dataPayload.incidentType} (${dataPayload.severityLevel}) cách ~${dataPayload.distanceMeters || '500'}m`,
            },
            sound: 'default',
            'content-available': 1,
          },
        },
      },
    });

    return {
      skipped: false,
      successCount: response.successCount,
      failureCount: response.failureCount,
    };
  } catch (err) {
    return { skipped: true, reason: err.message };
  }
}

/**
 * Nhóm 46: Đẩy thông báo tin nhắn chat ưu tiên cao (FCM Push) cho người nhận khi app nền/tắt.
 * Sử dụng channel riêng 'safesolo_messages' để có âm thanh, rung, heads-up banner & tap mở đúng phòng chat.
 */
async function sendChatMessagePush({
  recipientIds = [],
  roomId = '',
  messageId = '',
  senderId = '',
  senderName = 'Người thân SafeSolo',
  preview = 'Bạn có tin nhắn mới',
  messageType = 'TEXT',
  roomType = 'DIRECT',
  roomTitle = '',
} = {}) {
  try {
    const cleanSender = String(senderId || '').trim();
    const cleanRecipients = [...new Set(
      (recipientIds || [])
        .map((id) => String(id || '').trim())
        .filter((id) => id && id !== cleanSender),
    )];
    if (!cleanRecipients.length || !roomId) {
      return { skipped: true, reason: 'No recipients or roomId', tokens: 0 };
    }

    const users = await User.find({
      _id: { $in: cleanRecipients },
      isActive: { $ne: false },
    }).select('_id pushTokens').lean();

    const tokens = normalizeTokens(
      users.flatMap((u) => (Array.isArray(u.pushTokens) ? u.pushTokens : [])),
    );
    if (!tokens.length || !isConfigured() || !ensureInitialized()) {
      return {
        skipped: true,
        reason: tokens.length ? 'FCM not configured' : 'No recipient push tokens',
        tokens: tokens.length,
      };
    }

    const title =
      roomType === 'GROUP' || roomType === 'INCIDENT'
        ? `${senderName} · ${roomTitle || 'SafeSolo Chat'}`
        : senderName;
    const body = String(preview || 'Bạn có tin nhắn mới').slice(0, 180);
    const dataPayload = {
      type: 'CHAT_MESSAGE',
      channelId: 'safesolo_messages',
      roomId: String(roomId),
      messageId: String(messageId || ''),
      senderId: cleanSender,
      senderName: String(senderName || 'Người thân'),
      messageType: String(messageType || 'TEXT'),
      roomType: String(roomType || 'DIRECT'),
      roomTitle: String(roomTitle || ''),
      preview: body,
    };

    const response = await admin.messaging().sendEachForMulticast({
      tokens,
      notification: { title, body },
      data: dataPayload,
      android: {
        priority: 'high',
        notification: {
          channelId: 'safesolo_messages',
          sound: 'default',
          tag: `chat_${roomId}`,
        },
      },
      apns: {
        headers: {
          'apns-priority': '10',
        },
        payload: {
          aps: {
            alert: { title, body },
            sound: 'default',
            'thread-id': `chat_${roomId}`,
          },
        },
      },
    });

    return {
      skipped: false,
      successCount: response.successCount,
      failureCount: response.failureCount,
    };
  } catch (err) {
    return { skipped: true, reason: err.message };
  }
}

async function sendIncomingCallPush(
  calleeId,
  { callId = '', callerId = '', callerName = 'Người thân SafeSolo', callType = 'VOICE', roomId = '' } = {},
) {
  try {
    const { tokens } = await getVictimTokens(calleeId);
    const safeTokens = normalizeTokens(tokens);
    if (!safeTokens.length || !isConfigured() || !ensureInitialized()) {
      return {
        skipped: true,
        reason: safeTokens.length ? 'FCM not configured' : 'No callee push tokens',
        tokens: safeTokens.length,
      };
    }

    const isVideo = String(callType || 'VOICE').toUpperCase() === 'VIDEO';
    const title = isVideo ? `Cuộc gọi video từ ${callerName}` : `Cuộc gọi thoại từ ${callerName}`;
    const body = 'Mở SafeSolo ngay để nghe máy.';
    const response = await admin.messaging().sendEachForMulticast({
      tokens: safeTokens,
      notification: { title, body },
      data: {
        type: 'INCOMING_CALL',
        callId: String(callId || ''),
        callerId: String(callerId || ''),
        callerName: String(callerName || ''),
        callType: isVideo ? 'VIDEO' : 'VOICE',
        roomId: String(roomId || ''),
      },
      android: {
        priority: 'high',
        ttl: 30 * 1000,
        notification: {
          channelId: 'safesolo_incoming_call',
          priority: 'max',
          sound: 'default',
        },
      },
      apns: {
        headers: {
          'apns-priority': '10',
        },
        payload: {
          aps: {
            alert: { title, body },
            sound: 'default',
            'content-available': 1,
          },
        },
      },
    });

    return {
      skipped: false,
      successCount: response.successCount,
      failureCount: response.failureCount,
    };
  } catch (err) {
    return { skipped: true, reason: err.message };
  }
}

/**
 * Nhóm 72: Đẩy FCM cảnh báo hiểm họa ĐÍCH DANH cho danh sách userId nằm trong bán kính nguy hiểm
 * (kèm dữ liệu tọa độ + expiresAt để Flutter client kiểm tra lại Haversine ở Lớp 3).
 */
async function sendHazardNearbyPush(userIds = [], hazard = {}, distanceByUserId = new Map()) {
  const uniqueIds = [...new Set((userIds || []).map((id) => String(id || '').trim()).filter(Boolean))];
  if (!uniqueIds.length) {
    return { skipped: true, reason: 'NO_TARGET_USERS', successCount: 0, failureCount: 0 };
  }
  if (!ensureInitialized()) {
    return { skipped: true, reason: 'FIREBASE_NOT_CONFIGURED', targetUsers: uniqueIds.length, successCount: 0, failureCount: 0 };
  }
  try {
    const users = await User.find({ _id: { $in: uniqueIds } })
      .select('_id fcmTokens pushTokens')
      .lean();
    const tokenList = [];
    for (const u of users) {
      const raw = [
        ...(Array.isArray(u.fcmTokens) ? u.fcmTokens : []),
        ...(Array.isArray(u.pushTokens) ? u.pushTokens : []),
      ];
      for (const entry of raw) {
        const tok = typeof entry === 'string' ? entry : entry?.token;
        if (tok && String(tok).trim()) {
          tokenList.push({ userId: String(u._id), token: String(tok).trim() });
        }
      }
    }
    const dedupTokens = normalizeTokens(tokenList.map((t) => t.token));
    if (!dedupTokens.length) {
      return { skipped: true, reason: 'NO_FCM_TOKENS', targetUsers: uniqueIds.length, successCount: 0, failureCount: 0 };
    }

    const firstDist = distanceByUserId instanceof Map && uniqueIds.length === 1
      ? distanceByUserId.get(uniqueIds[0])
      : null;
    const distLabel = Number.isFinite(Number(firstDist)) ? ` (cách ${Math.round(Number(firstDist))}m)` : '';
    const title = `⚠️ Cảnh báo hiểm họa lân cận${distLabel}`;
    const body = String(hazard.title || 'Khu vực phía trước có cảnh báo nguy hiểm mới').slice(0, 180);

    const response = await admin.messaging().sendEachForMulticast({
      tokens: dedupTokens,
      notification: { title, body },
      data: {
        type: 'HAZARD_NEARBY',
        hazardId: String(hazard._id || hazard.id || ''),
        category: String(hazard.category || 'OTHER'),
        severity: String(hazard.severity || 'P2_URGENT'),
        lat: String(hazard.lat ?? ''),
        lng: String(hazard.lng ?? ''),
        expiresAt: hazard.expiresAt ? new Date(hazard.expiresAt).toISOString() : '',
        alertRadiusMeters: String(hazard.alertRadiusMeters ?? 500),
      },
      android: {
        priority: 'high',
        ttl: 15 * 60 * 1000,
        notification: {
          channelId: 'safesolo_emergency',
          priority: 'high',
          sound: 'default',
        },
      },
    });

    return {
      skipped: false,
      targetUsers: uniqueIds.length,
      successCount: response.successCount,
      failureCount: response.failureCount,
    };
  } catch (err) {
    return { skipped: true, reason: err.message, successCount: 0, failureCount: 0 };
  }
}

module.exports = {
  ensureInitialized,
  isConfigured,
  shouldBroadcastEvent,
  getGuardianTokens,
  registerPushToken,
  removePushToken,
  sendAlertFanout,
  sendDirectToUser,
  sendGuardianSosPush,
  sendHeroDispatchPush,
  sendChatMessagePush,
  sendIncomingCallPush,
  sendHazardNearbyPush,
};
