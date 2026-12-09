const crypto = require('crypto');

const User = require('../models/User');
const EmergencyLog = require('../models/EmergencyLog');
const { sendEmergencySms } = require('./smsService');
const { createAlertEvent } = require('./alertEventService');
const { getIo } = require('../sockets/socketServer');
const { mapUserDoc, toIso } = require('../lib/mongoCore');
const {
  resolveGuardiansForUser,
  resolveRealMedicalSnapshot,
  getPublicWebBaseUrl,
} = require('./guardianResolverService');
const emailService = require('./emailService');
const telegramBotService = require('./telegramBotService');
const fcmService = require('./fcmService');

function mapEmergencyDoc(doc) {
  if (!doc) {
    return null;
  }

  const row = doc.toObject ? doc.toObject() : doc;
  return {
    _id: row._id,
    userId: row.userId,
    triggeredAt: toIso(row.triggeredAt),
    resolvedAt: toIso(row.resolvedAt),
    isResolved: Boolean(row.isResolved),
    smsSentStatus: Boolean(row.smsSentStatus),
    locationSnapshot: row.locationSnapshot || null,
    notes: row.notes || '',
    createdAt: toIso(row.createdAt),
    updatedAt: toIso(row.updatedAt),
  };
}

function getSafeIo(ioArg) {
  if (ioArg) return ioArg;
  try {
    return getIo();
  } catch (_) {
    return null;
  }
}

async function sendTelegramEmergencyAlert({
  user,
  location,
  emergencyLogId,
  incidentId,
  shareToken = '',
  trackingUrl,
  medicalSummary,
  medicalSnapshot = null,
  guardians = [],
  covert = false,
  incidentType = 'SOS_EMERGENCY',
  severityLevel = 'P1_CRITICAL',
}) {
  try {
    // Nhóm 40 Duress Firewall: Khi bí mật (DURESS_PIN), TUYỆT ĐỐI KHÔNG gửi Telegram vào máy nạn nhân!
    const guardianChatIds = [
      ...new Set(
        [
          ...(guardians || []).map((g) => g.telegramChatId),
          ...(!covert ? [user?.telegramChatId] : []),
        ].filter(Boolean),
      ),
    ];
    const res = await telegramBotService.broadcastSosAlert({
      emergencyLogId,
      incidentId: incidentId || emergencyLogId,
      shareToken,
      victimName: user.fullName || 'Người dùng SafeSolo',
      victimTelegramChatId: user?.telegramChatId || '',
      phone: user.phoneNumber || '',
      location,
      medicalNotes: medicalSummary || user.medicalNotes || 'Chưa cập nhật hồ sơ y tế',
      medicalSnapshot,
      trackingUrl,
      guardianChatIds,
      covert,
      incidentType,
      severityLevel,
    });
    const delivered = Boolean(res && res.ok !== false && !res.skipped);
    return {
      success: delivered,
      status: delivered ? 'DELIVERED' : res?.skipped ? 'UNCONFIGURED' : 'FAILED',
      channel: 'Telegram Bot',
      deliveredCount: res?.deliveredCount || 0,
      result: res,
    };
  } catch (err) {
    console.error('[Omnichannel] Telegram dispatch error:', err.message);
    return { success: false, status: 'FAILED', error: err.message, channel: 'Telegram Bot' };
  }
}

async function sendEmailEmergencyAlert({
  user,
  location,
  guardians = [],
  medicalSnapshot = null,
  trackingUrl = '',
  incidentId = '',
  shareToken = '',
  triggerSource = 'SOS_BUTTON',
  covert = false,
  heartRate = null,
  spo2 = null,
  battery = null,
}) {
  try {
    const res = await emailService.sendSosEmergencyAlertEmail(user, location, guardians, {
      medicalProfile: medicalSnapshot,
      trackingUrl,
      incidentId,
      shareToken,
      triggerSource,
      covert,
      heartRate,
      spo2,
      battery,
    });
    const delivered = Boolean(res && res.success !== false && !res.mocked);
    return {
      success: delivered,
      status: delivered ? 'DELIVERED' : res?.mocked ? 'UNCONFIGURED' : 'FAILED',
      channel: 'Gmail SafeTag',
      recipients: res?.recipients || [],
      isSelfBackupOnly: Boolean(res?.isSelfBackupOnly),
      result: res,
    };
  } catch (err) {
    console.error('[Omnichannel] Email dispatch error:', err.message);
    return { success: false, status: 'FAILED', error: err.message, channel: 'Gmail SafeTag' };
  }
}

async function sendZaloZnsEmergencyAlert() {
  const znsToken = process.env.ZALO_OA_ACCESS_TOKEN;
  if (!znsToken) {
    return {
      success: false,
      status: 'UNCONFIGURED',
      channel: 'Zalo ZNS',
      reason: 'ZALO_OA_ACCESS_TOKEN chưa được cấu hình',
    };
  }
  return {
    success: false,
    status: 'UNCONFIGURED',
    channel: 'Zalo ZNS',
    reason: 'Chưa cấu hình mẫu Zalo ZNS Template ID chính thức',
  };
}

async function triggerVoiceCallAlert() {
  return {
    success: false,
    status: 'UNCONFIGURED',
    channel: 'Voice Auto-Call (Level 4)',
    reason: 'Chưa cấu hình tổng đài SIP/VoIP tự động (dùng gọi trực tiếp từ app)',
  };
}

async function postSosCardsToGuardianDirectChats(io, {
  victim,
  guardians = [],
  incidentId,
  incidentType,
  location,
  trackingUrl,
  medicalSnapshot,
  covert = false,
}) {
  const chatService = require('./chatService');
  const linkedGuardians = guardians.filter((g) => g.userId && g.userId !== String(victim._id));
  if (!linkedGuardians.length) return 0;

  const hasGps = Number.isFinite(Number(location?.lat)) && Number.isFinite(Number(location?.lng));
  const gpsText = hasGps
    ? `📍 GPS: ${Number(location.lat).toFixed(5)}, ${Number(location.lng).toFixed(5)}`
    : '📍 Chưa lấy được tọa độ GPS (hãy gọi kiểm tra ngay)';

  const prefix = covert ? '🔇 [CẢNH BÁO BÍ MẬT - DURESS PIN]' : '🚨 [KHẨN CẤP SOS]';
  const content = [
    `${prefix} ${victim.fullName || 'Người thân'} đang cần hỗ trợ khẩn cấp!`,
    `Loại sự cố: ${incidentType || 'SOS_EMERGENCY'}`,
    gpsText,
    `🏥 ${medicalSnapshot?.summary || 'Chưa cập nhật hồ sơ y tế'}`,
    trackingUrl ? `🛰️ Theo dõi trực tiếp: ${trackingUrl}` : '',
  ]
    .filter(Boolean)
    .join('\n');

  let sentCount = 0;
  for (const guardian of linkedGuardians) {
    try {
      const room = await chatService.getOrCreateDirectRoom(
        String(victim._id),
        String(guardian.userId),
        { systemSosBypass: true },
      );
      const msg = await chatService.createMessage(
        String(room._id),
        null,
        'SAFETY_CARD',
        content,
        {
          cardType: 'SOS_EMERGENCY_CARD',
          incidentId: incidentId || null,
          victimId: String(victim._id),
          victimName: victim.fullName || 'Người thân SafeSolo',
          victimPhone: victim.phoneNumber || '',
          incidentType: incidentType || 'SOS_EMERGENCY',
          covert: Boolean(covert),
          location: hasGps ? { lat: Number(location.lat), lng: Number(location.lng) } : null,
          trackingUrl: trackingUrl || '',
          medicalSnapshot,
          triggeredAt: new Date().toISOString(),
        },
      );
      await chatService.broadcastMessage(io, String(room._id), msg);
      sentCount += 1;
    } catch (err) {
      console.warn('[sosService] Direct chat SOS card failed for guardian', guardian.userId, err.message);
    }
  }
  return sentCount;
}

const SOS_DEDUP_TTL_MS = 60 * 1000;
const recentSosDispatchMap = new Map();

function _clearSosDedupCacheForTest() {
  recentSosDispatchMap.clear();
}

async function triggerSosForMongoUser(ioArg, userDoc, options = {}) {
  const io = getSafeIo(ioArg);
  const user = mapUserDoc(userDoc);
  if (!user) return null;

  // Allow force escalation for distinct watch/manual events only if explicitly requested;
  // otherwise prevent duplicate storm when already in SOS status.
  if (user.currentStatus === 'SOS' && !options.forceAllowWhileSos) {
    return null;
  }

  const incidentType = String(options.incidentType || options.triggerSource || 'SOS_EMERGENCY').trim();
  const covert = Boolean(options.covert || incidentType.includes('DURESS'));

  // Nhóm 53 P0-1: Chống gửi trùng trong 60s theo khóa incidentId + COVERT/OVERT
  // (tách riêng COVERT vs OVERT để Duress PIN sau SOS thường KHÔNG bao giờ bị chặn!)
  const dedupIncidentId = options.incidentId ? String(options.incidentId).trim() : '';
  if (dedupIncidentId && !options.skipDedup) {
    const nowMs = Date.now();
    if (recentSosDispatchMap.size > 500) {
      for (const [k, ts] of recentSosDispatchMap.entries()) {
        if (nowMs - ts >= SOS_DEDUP_TTL_MS) {
          recentSosDispatchMap.delete(k);
        }
      }
    }
    const dedupKey = `${dedupIncidentId}:${covert ? 'COVERT' : 'OVERT'}`;
    const lastSentMs = recentSosDispatchMap.get(dedupKey);
    if (lastSentMs && nowMs - lastSentMs < SOS_DEDUP_TTL_MS) {
      return null;
    }
    recentSosDispatchMap.set(dedupKey, nowMs);
  }

  const resolvedLocation =
    Number.isFinite(Number(options.location?.lat)) && Number.isFinite(Number(options.location?.lng))
      ? {
          lat: Number(options.location.lat),
          lng: Number(options.location.lng),
          address: options.location?.address || null,
        }
      : Number.isFinite(Number(user.lastKnownLocation?.lat)) &&
          Number.isFinite(Number(user.lastKnownLocation?.lng))
        ? {
            lat: Number(user.lastKnownLocation.lat),
            lng: Number(user.lastKnownLocation.lng),
            address: user.lastKnownLocation?.address || null,
          }
        : null;

  const [guardians, medicalSnapshot] = await Promise.all([
    resolveGuardiansForUser(user._id),
    resolveRealMedicalSnapshot(user._id, user),
  ]);

  const emergencyLog = await EmergencyLog.create({
    _id: crypto.randomUUID(),
    userId: user._id,
    triggeredAt: new Date(),
    isResolved: false,
    smsSentStatus: false,
    locationSnapshot: resolvedLocation,
    notes: options.notes || incidentType,
  });

  userDoc.currentStatus = 'SOS';
  userDoc.lastSosAt = new Date();
  await userDoc.save();

  const RescueIncident = require('../models/RescueIncident');
  const existingIncident = options.incidentId
    ? await RescueIncident.findById(options.incidentId).lean()
    : await RescueIncident.findOne({
        victimId: user._id,
        status: { $in: ['ACTIVE', 'DISPATCHING_R1', 'DISPATCHING_R2', 'ACCEPTED', 'EN_ROUTE', 'ON_SCENE'] },
      }).lean();

  const activeIncidentId = existingIncident?._id || options.incidentId || emergencyLog._id;
  const activeShareToken =
    existingIncident?.shareToken || options.shareToken || crypto.randomBytes(8).toString('hex');
  const webBase = getPublicWebBaseUrl();
  const trackingUrl = `${webBase}/track/${activeShareToken}`;

  let sbarPreview = null;
  try {
    const aiIncidentCommanderService = require('./aiIncidentCommanderService');
    if (typeof aiIncidentCommanderService?.synthesizeSbarHandoffBrief === 'function') {
      sbarPreview = aiIncidentCommanderService.synthesizeSbarHandoffBrief({
        incident: {
          _id: activeIncidentId,
          incidentType,
          severityLevel: options.severityLevel || (covert ? 'P0_SILENT' : 'P1_CRITICAL'),
          covert,
          location: resolvedLocation,
          approxAddress: options.approxAddress || user.approxAddress || '',
        },
        user,
        medical: medicalSnapshot,
        vitals: {
          heartRate: options.heartRate ?? user.lastVitals?.heartRate ?? null,
          spO2: options.spo2 ?? options.spO2 ?? user.lastVitals?.spO2 ?? null,
          battery: options.battery ?? user.batteryLevel ?? null,
        },
        audience: covert ? 'TOC' : 'FAMILY',
      });
    }
  } catch (_) {
    sbarPreview = null;
  }

  const resolvedHeartRate = options.heartRate ?? user.lastVitals?.heartRate ?? null;
  const resolvedSpO2 = options.spo2 ?? options.spO2 ?? user.lastVitals?.spO2 ?? null;
  const resolvedBattery = options.battery ?? user.batteryLevel ?? null;

  const guardianAlertPayload = {
    type: 'GUARDIAN_SOS_ALERT',
    incidentId: activeIncidentId,
    emergencyLogId: emergencyLog._id,
    shareToken: activeShareToken,
    trackingUrl,
    victimId: user._id,
    victimName: user.fullName || 'Người thân SafeSolo',
    victimPhone: user.phoneNumber || '',
    incidentType,
    severityLevel: options.severityLevel || 'P1_CRITICAL',
    escalationStep: 1,
    covert,
    location: resolvedLocation,
    gpsUnavailable: !resolvedLocation,
    medicalSnapshot,
    heartRate: resolvedHeartRate,
    spO2: resolvedSpO2,
    battery: resolvedBattery,
    vitals: {
      heartRate: resolvedHeartRate,
      spO2: resolvedSpO2,
      battery: resolvedBattery,
    },
    sbarPreview: sbarPreview
      ? {
          familySummaryVi: sbarPreview.familySummaryVi,
          radioScript30s: sbarPreview.radioScript30s,
          tocSummaryVi: sbarPreview.tocSummaryVi,
        }
      : null,
    extraMetadata: options.extraMetadata || null,
    triggeredAt: toIso(emergencyLog.triggeredAt),
  };

  // 1. PHÁT SOCKET ĐÍCH DANH TỚI TỪNG NGƯỜI BẢO HỘ THẬT (< 10ms)
  let guardianSocketsNotified = 0;
  if (io) {
    for (const g of guardians) {
      if (g.userId && g.userId !== String(user._id)) {
        io.to(`user:${g.userId}`).emit('GUARDIAN_SOS_ALERT', guardianAlertPayload);
        io.to(String(g.userId)).emit('GUARDIAN_SOS_ALERT', guardianAlertPayload);
        guardianSocketsNotified += 1;
      }
    }
    // Emit to victim & Admin TOC (not blindly to unrelated users)
    io.to(`user:${user._id}`).emit('EMERGENCY_SOS', {
      type: 'EMERGENCY_SOS',
      userId: user._id,
      incidentId: activeIncidentId,
      fullName: user.fullName,
      phoneNumber: user.phoneNumber,
      medicalNotes: medicalSnapshot.summary,
      emergencyContacts: guardians,
      location: resolvedLocation,
      trackingUrl,
      triggeredAt: toIso(emergencyLog.triggeredAt),
      emergencyLogId: emergencyLog._id,
    });
    io.to('admin_toc').emit('EMERGENCY_SOS', {
      type: 'EMERGENCY_SOS',
      userId: user._id,
      incidentId: activeIncidentId,
      fullName: user.fullName,
      phoneNumber: user.phoneNumber,
      medicalSnapshot,
      emergencyContacts: guardians,
      location: resolvedLocation,
      trackingUrl,
      incidentType,
      covert,
      triggeredAt: toIso(emergencyLog.triggeredAt),
      emergencyLogId: emergencyLog._id,
    });
  }

  // 2. TỰ ĐỘNG ĐIỀU PHỐI HIỆP SĨ TRÊN RADAR NẾU CHƯA CÓ CA CỨU NẠN (Dead-Man / Watch / SafetyTimer)
  if (!existingIncident && !options.skipRadarBroadcast) {
    setImmediate(async () => {
      try {
        const radarService = require('./radarService');
        const activeCheck = await RescueIncident.findOne({
          victimId: user._id,
          status: { $in: ['ACTIVE', 'DISPATCHING_R1', 'DISPATCHING_R2', 'ACCEPTED', 'EN_ROUTE', 'ON_SCENE'] },
        });
        if (!activeCheck) {
          await radarService.broadcastSOS(
            user._id,
            incidentType || 'DEADMAN_EXPIRED',
            resolvedLocation?.lat ?? null,
            resolvedLocation?.lng ?? null,
            {
              shareToken: activeShareToken,
              severity: 1,
              severityLevel: options.severityLevel || 'P1_CRITICAL',
              source: options.source || 'AUTO_OMNICHANNEL',
              medicalNotes: medicalSnapshot.summary,
              skipOmnichannelSos: true,
            },
          );
        } else if (!activeCheck.shareToken) {
          await RescueIncident.updateOne(
            { _id: activeCheck._id },
            { $set: { shareToken: activeShareToken } },
          );
        }
      } catch (radarErr) {
        console.warn('[sosService] Async radar broadcast skipped:', radarErr.message);
      }
    });
  }

  // 3. ĐIỀU PHỐI ĐỒNG THỜI CÁC KÊNH THẬT (Chat 1-1 SOS Card, FCM Tắt App, Gmail SMTP, Telegram cá nhân, SMS Gateway)
  const [chatSettled, fcmSettled, smsSettled, teleSettled, emailSettled, zaloSettled, voiceSettled] =
    await Promise.allSettled([
      postSosCardsToGuardianDirectChats(io, {
        victim: user,
        guardians,
        incidentId: activeIncidentId,
        incidentType,
        location: resolvedLocation,
        trackingUrl,
        medicalSnapshot,
        covert,
      }),
      fcmService.sendGuardianSosPush(user._id, {
        incidentId: activeIncidentId,
        shareToken: activeShareToken,
        trackingUrl,
        victimName: user.fullName || 'Người thân SafeSolo',
        victimPhone: user.phoneNumber || '',
        incidentType,
        severityLevel: options.severityLevel || (covert ? 'P0_SILENT' : 'P1_CRITICAL'),
        escalationStep: 1,
        covert,
        lat: resolvedLocation?.lat ?? null,
        lng: resolvedLocation?.lng ?? null,
        heartRate: resolvedHeartRate,
        spO2: resolvedSpO2,
        battery: resolvedBattery,
        sbarOneLiner: sbarPreview?.familySummaryVi || '',
        triggeredAt: toIso(emergencyLog.triggeredAt),
      }),
      sendEmergencySms({
        emergencyLogId: emergencyLog._id,
        user,
        contacts: guardians,
        location: resolvedLocation,
        trackingUrl,
      }),
      sendTelegramEmergencyAlert({
        user,
        location: resolvedLocation,
        emergencyLogId: emergencyLog._id,
        incidentId: activeIncidentId,
        shareToken: activeShareToken,
        trackingUrl,
        medicalSummary: medicalSnapshot.summary,
        medicalSnapshot,
        guardians,
        covert,
        incidentType,
        severityLevel: options.severityLevel || 'P1_CRITICAL',
      }),
      sendEmailEmergencyAlert({
        user,
        location: resolvedLocation,
        guardians,
        medicalSnapshot,
        trackingUrl,
        incidentId: activeIncidentId,
        shareToken: activeShareToken,
        triggerSource: incidentType,
        covert,
        heartRate: options.heartRate || null,
        spo2: options.spo2 ?? options.spO2 ?? null,
        battery: options.battery ?? null,
      }),
      sendZaloZnsEmergencyAlert(),
      triggerVoiceCallAlert(),
    ]);

  const directChatCardsSent = chatSettled.status === 'fulfilled' ? chatSettled.value : 0;
  const fcmResult =
    fcmSettled.status === 'fulfilled'
      ? fcmSettled.value
      : { skipped: true, reason: fcmSettled.reason?.message || 'FAILED', tokens: 0, successCount: 0, failureCount: 0 };
  const smsResults = smsSettled.status === 'fulfilled' ? smsSettled.value : [];
  const realSmsDeliveredCount = Array.isArray(smsResults)
    ? smsResults.filter((item) => item.success && !item.mocked).length
    : 0;
  const smsIsMockOnly =
    Array.isArray(smsResults) && smsResults.length > 0 && smsResults.every((item) => item.mocked);

  const telegramResult =
    teleSettled.status === 'fulfilled'
      ? teleSettled.value
      : { success: false, status: 'FAILED', error: teleSettled.reason?.message, channel: 'Telegram Bot' };
  let emailResult =
    emailSettled.status === 'fulfilled'
      ? emailSettled.value
      : { success: false, status: 'FAILED', error: emailSettled.reason?.message, channel: 'Gmail SafeTag' };
  const zaloResult =
    zaloSettled.status === 'fulfilled'
      ? zaloSettled.value
      : { success: false, status: 'UNCONFIGURED', channel: 'Zalo ZNS' };
  const voiceCallResult =
    voiceSettled.status === 'fulfilled'
      ? voiceSettled.value
      : { success: false, status: 'UNCONFIGURED', channel: 'Voice Auto-Call (Level 4)' };

  // Nhóm 63 (P1-A2): Cross-channel failover — nếu Telegram thất bại/bị chặn 403/chưa cấu hình
  // mà Email ban đầu chưa gửi được, tự động kích hoạt Gmail dự phòng có dedup + giữ nguyên Duress Firewall!
  let failoverTriggered = false;
  if (!telegramResult.success && !emailResult.success && Array.isArray(guardians) && guardians.length > 0) {
    try {
      const retryEmail = await sendEmailEmergencyAlert({
        user,
        location: resolvedLocation,
        guardians,
        medicalSnapshot,
        trackingUrl,
        incidentId: activeIncidentId,
        shareToken: activeShareToken,
        triggerSource: `${incidentType}_TG_FAILOVER`,
        covert,
        heartRate: options.heartRate || null,
        spo2: options.spo2 ?? options.spO2 ?? null,
        battery: options.battery ?? null,
      });
      if (retryEmail?.success) {
        emailResult = { ...retryEmail, failoverFrom: 'TELEGRAM' };
        failoverTriggered = true;
      }
    } catch (_) {}
  }
  if (!telegramResult.success && emailResult.success) {
    failoverTriggered = true;
  }
  telegramResult.failoverToEmail = failoverTriggered;

  emergencyLog.smsSentStatus = realSmsDeliveredCount > 0;
  await emergencyLog.save();

  const channelsReport = [
    {
      name: 'Guardian App Realtime',
      status: guardianSocketsNotified > 0 ? 'DELIVERED' : 'NO_LINKED_GUARDIAN',
      sentCount: guardianSocketsNotified,
    },
    {
      name: 'Guardian 1-1 Chat SOS Card',
      status: directChatCardsSent > 0 ? 'DELIVERED' : 'NO_LINKED_GUARDIAN',
      sentCount: directChatCardsSent,
    },
    {
      name: 'FCM Push (Tắt App)',
      status: !fcmResult.skipped
        ? (fcmResult.successCount > 0 ? 'DELIVERED' : 'FAILED')
        : (fcmResult.tokens > 0 ? 'UNCONFIGURED' : 'NO_TOKEN'),
      sentCount: fcmResult.successCount || 0,
    },
    {
      name: 'Gmail SafeTag',
      status: emailResult.status || (emailResult.success ? 'DELIVERED' : 'FAILED'),
      recipients: emailResult.recipients || [],
      isSelfBackupOnly: Boolean(emailResult.isSelfBackupOnly),
    },
    {
      name: 'Telegram Bot',
      status: telegramResult.status || (telegramResult.success ? 'DELIVERED' : 'UNCONFIGURED'),
      sentCount: telegramResult.deliveredCount || 0,
    },
    {
      name: 'SMS Gateway',
      status:
        realSmsDeliveredCount > 0
          ? 'DELIVERED'
          : smsIsMockOnly || !process.env.SMS_PRIMARY_WEBHOOK_URL
            ? 'DEVICE_SMS_FALLBACK'
            : 'FAILED',
      sentCount: realSmsDeliveredCount,
    },
    { name: 'Zalo ZNS', status: zaloResult.status || 'UNCONFIGURED' },
    { name: 'Voice Auto-Call', status: voiceCallResult.status || 'UNCONFIGURED' },
  ];

  const finalPayload = {
    type: 'EMERGENCY_SOS',
    userId: user._id,
    incidentId: activeIncidentId,
    shareToken: activeShareToken,
    trackingUrl,
    fullName: user.fullName,
    phoneNumber: user.phoneNumber,
    medicalNotes: medicalSnapshot.summary,
    medicalSnapshot,
    vitals: {
      heartRate: resolvedHeartRate,
      spO2: resolvedSpO2,
      battery: resolvedBattery,
    },
    sbarPreview: sbarPreview
      ? {
          familySummaryVi: sbarPreview.familySummaryVi,
          radioScript30s: sbarPreview.radioScript30s,
          tocSummaryVi: sbarPreview.tocSummaryVi,
        }
      : null,
    emergencyContacts: guardians,
    location: resolvedLocation,
    gpsUnavailable: !resolvedLocation,
    incidentType,
    covert,
    triggeredAt: toIso(emergencyLog.triggeredAt),
    emergencyLogId: emergencyLog._id,
    omnichannel: {
      guardianSocketsNotified,
      directChatCardsSent,
      fcmPushSent: fcmResult.successCount || 0,
      smsSent: realSmsDeliveredCount,
      smsDeviceFallbackRequired: realSmsDeliveredCount === 0,
      telegramDispatched: Boolean(telegramResult.success),
      emailDispatched: Boolean(emailResult.success),
      emailRecipients: emailResult.recipients || [],
      zaloDispatched: false,
      voiceCallDispatched: false,
      channels: channelsReport,
    },
  };

  // Nhóm 66: Lưu omnichannelReport lên RescueIncident (non-blocking) để Mobile & TOC Web Admin tải lại vẫn đủ dữ liệu
  if (existingIncident?._id) {
    Promise.resolve(
      RescueIncident.updateOne(
        { _id: existingIncident._id },
        { $set: { omnichannelReport: channelsReport } },
      ),
    ).catch(() => {});
  }

  if (io) {
    io.to(`user:${user._id}`).emit('OMNICHANNEL_DISPATCH_UPDATE', {
      emergencyLogId: emergencyLog._id,
      incidentId: activeIncidentId,
      userId: user._id,
      timestamp: new Date(),
      channels: channelsReport,
    });
    io.to('admin_toc').emit('OMNICHANNEL_DISPATCH_UPDATE', {
      emergencyLogId: emergencyLog._id,
      incidentId: activeIncidentId,
      userId: user._id,
      timestamp: new Date(),
      channels: channelsReport,
    });
  }

  const alertEvent = await createAlertEvent({
    userId: user._id,
    level: 'LEVEL_3_SOS',
    status: 'SOS_DISPATCHED',
    source: options.source || 'SYSTEM',
    title: covert ? 'Cảnh báo bí mật Duress PIN' : 'Kích hoạt SOS Khẩn Cấp',
    message: `Đã cảnh báo ${guardians.length} người bảo hộ (${guardianSocketsNotified} app realtime, ${directChatCardsSent} thẻ chat 1-1, Email: ${emailResult.status}).`,
    metadata: {
      emergencyLogId: emergencyLog._id,
      incidentId: activeIncidentId,
      incidentType,
      covert,
      trackingUrl,
      guardianCount: guardians.length,
      channels: channelsReport,
      location: resolvedLocation,
      skipGuardianFcmFanout: true,
    },
  });
  if (io) {
    io.to(`user:${user._id}`).emit('ALERT_EVENT', alertEvent);
    io.to('admin_toc').emit('ALERT_EVENT', alertEvent);
  }

  return finalPayload;
}

async function triggerSosForUser(io, userLike, options = {}) {
  if (!userLike) {
    return null;
  }

  const mongoUser = await User.findById(userLike._id || userLike.id);
  if (!mongoUser) {
    return null;
  }
  if (mongoUser.currentStatus === 'SOS' && !options.forceAllowWhileSos) {
    return null;
  }

  return triggerSosForMongoUser(io, mongoUser, options);
}

/**
 * Chu trình đóng / hủy báo động khẩn cấp chuẩn:
 * 1. Đặt lại User.currentStatus = 'SAFE' (không bao giờ khóa chết SOS lần sau)
 * 2. Đóng tất cả EmergencyLog đang mở
 * 3. Báo hủy cho toàn bộ Người bảo hộ (Socket GUARDIAN_SOS_CANCELLED + Chat 1-1 + Email + Telegram)
 * 4. Báo hủy cho toàn bộ Hiệp sĩ đã được điều phối
 */
async function dispatchSosCancelledNotifications(
  ioArg,
  {
    userId,
    incidentId = null,
    isFalseAlarm = false,
    resolvedByName = '',
    notes = '',
    volunteerIds = [],
  } = {},
) {
  const io = getSafeIo(ioArg);
  const cleanUserId = String(userId || '').trim();
  if (!cleanUserId) return { ok: false };

  const now = new Date();
  const existingUser = await User.findById(cleanUserId).lean().catch(() => null);
  const updateFields = {
    currentStatus: 'SAFE',
    checkinStage: 'SAFE',
    lastReminderAt: null,
    lastWarningAt: null,
    lastWelfareCheckAt: null,
    lastLevel4EscalationAt: null,
    vaultReleasedAt: null,
  };

  // Nhóm 53 P0-2: Nếu nextDeadline đã quá hạn hoặc đang ở trạng thái leo thang Dead-Man,
  // bắt buộc đẩy nextDeadline sang chu kỳ mới để chặn vòng lặp bắn lại SOS mỗi 60s.
  // Nếu hủy SOS thủ công khi nextDeadline vẫn còn xa trong tương lai thì giữ nguyên mốc cũ.
  const prevStage = String(existingUser?.checkinStage || '').toUpperCase();
  const prevDeadlineMs = existingUser?.nextDeadline
    ? new Date(existingUser.nextDeadline).getTime()
    : NaN;
  const isOverdueOrEscalated =
    (Number.isFinite(prevDeadlineMs) && prevDeadlineMs <= now.getTime()) ||
    ['WELFARE_CHECK', 'ESCALATED_SOS', 'VAULT_72H'].includes(prevStage);

  if (existingUser && isOverdueOrEscalated) {
    const { applyActiveProofToUserDoc } = require('./checkinPolicyService');
    const scratchDoc = { ...existingUser };
    applyActiveProofToUserDoc(
      scratchDoc,
      now,
      resolvedByName || (isFalseAlarm ? 'Hủy báo động nhầm' : 'Xác nhận an toàn'),
    );
    updateFields.lastCheckinTime = scratchDoc.lastCheckinTime;
    updateFields.lastActivityAt = scratchDoc.lastActivityAt;
    updateFields.nextDeadline = scratchDoc.nextDeadline;
    updateFields.consecutiveSoftCheckins = 0;
    updateFields.snoozeCountToday = 0;
    updateFields.welfareConfirmedBy = scratchDoc.welfareConfirmedBy;
  }

  const [victimDoc, guardians] = await Promise.all([
    User.findByIdAndUpdate(
      cleanUserId,
      { $set: updateFields },
      { new: true },
    ).lean(),
    resolveGuardiansForUser(cleanUserId),
  ]);

  await EmergencyLog.updateMany(
    { userId: cleanUserId, isResolved: false },
    {
      $set: {
        isResolved: true,
        resolvedAt: now,
        notes: notes || (isFalseAlarm ? 'Hủy báo động nhầm (Người dùng an toàn)' : 'Sự cố đã đóng an toàn'),
      },
    },
  ).catch(() => {});

  const victimName = victimDoc?.fullName || 'Người thân SafeSolo';
  const cancelPayload = {
    type: 'GUARDIAN_SOS_CANCELLED',
    incidentId: incidentId || null,
    victimId: cleanUserId,
    victimName,
    isFalseAlarm: Boolean(isFalseAlarm),
    reason: isFalseAlarm ? 'CANCELLED_FALSE_ALARM' : 'RESOLVED_SAFE',
    resolvedByName: resolvedByName || victimName,
    notes: notes || '',
    resolvedAt: now.toISOString(),
  };

  if (io) {
    for (const g of guardians) {
      if (g.userId && g.userId !== cleanUserId) {
        io.to(`user:${g.userId}`).emit('GUARDIAN_SOS_CANCELLED', cancelPayload);
        io.to(String(g.userId)).emit('GUARDIAN_SOS_CANCELLED', cancelPayload);
      }
    }
    for (const vid of new Set((volunteerIds || []).map((v) => String(v || '').trim()).filter(Boolean))) {
      io.to(`user:${vid}`).emit('RADAR_INCIDENT_RESOLVED', {
        incidentId,
        victimId: cleanUserId,
        victimName,
        isFalseAlarm: Boolean(isFalseAlarm),
        reason: cancelPayload.reason,
        resolvedAt: now.toISOString(),
      });
    }
    if (incidentId) {
      io.to(`incident:${incidentId}`).emit('RADAR_INCIDENT_RESOLVED', cancelPayload);
    }
    io.to(`user:${cleanUserId}`).emit('RADAR_INCIDENT_RESOLVED', cancelPayload);
    io.to('admin_toc').emit('RADAR_INCIDENT_RESOLVED', cancelPayload);
  }

  // Gửi thẻ xác nhận an toàn vào phòng chat 1-1 với người bảo hộ
  const chatService = require('./chatService');
  const chatNotice = isFalseAlarm
    ? `✅ [ĐÃ HỦY BÁO ĐỘNG NHẦM] ${victimName} vừa xác nhận hoàn toàn an toàn. Bạn có thể yên tâm!`
    : `✅ [SỰ CỐ ĐÃ KẾT THÚC] ${victimName} hiện đã an toàn.`;

  for (const g of guardians) {
    if (!g.userId || g.userId === cleanUserId) continue;
    try {
      const room = await chatService.getOrCreateDirectRoom(
        cleanUserId,
        String(g.userId),
        { systemSosBypass: true },
      );
      const msg = await chatService.createMessage(String(room._id), null, 'SYSTEM', chatNotice, {
        cardType: 'SOS_CANCELLED_NOTICE',
        incidentId,
        isFalseAlarm: Boolean(isFalseAlarm),
      });
      await chatService.broadcastMessage(io, String(room._id), msg);
    } catch (_) {}
  }

  // Email + Telegram hủy báo động (non-blocking)
  const victimEmailLower = String(victimDoc?.email || '').trim().toLowerCase();
  const guardianEmails = [
    ...new Set(
      guardians
        .map((g) => String(g.email || '').trim().toLowerCase())
        .filter((e) => e && e.includes('@') && e !== victimEmailLower),
    ),
  ];
  const guardianChatIds = guardians.map((g) => g.telegramChatId).filter(Boolean);

  await Promise.allSettled([
    guardianEmails.length
      ? emailService.sendSosCancelledEmail({
          to: guardianEmails,
          victimName,
          isFalseAlarm,
          resolvedBy: resolvedByName || victimName,
          notes,
        })
      : Promise.resolve(),
    guardianChatIds.length || process.env.TELEGRAM_CHAT_ID
      ? telegramBotService.sendSosCancelledNotice({
          guardianChatIds,
          victimName,
          isFalseAlarm,
          incidentId,
        })
      : Promise.resolve(),
    createAlertEvent({
      userId: cleanUserId,
      level: 'INFO',
      status: isFalseAlarm ? 'FALSE_ALARM_CANCELLED' : 'EMERGENCY_RESOLVED',
      source: 'USER',
      title: isFalseAlarm ? 'Đã hủy báo động nhầm' : 'Đã kết thúc sự cố an toàn',
      message: chatNotice,
      metadata: {
        incidentId,
        isFalseAlarm: Boolean(isFalseAlarm),
        guardiansNotified: guardians.length,
        notes,
      },
    }),
  ]);

  return {
    ok: true,
    guardiansNotified: guardians.length,
    volunteersNotified: (volunteerIds || []).length,
  };
}

async function resolveEmergency(logId, notes, options = {}) {
  const mongoLog = await EmergencyLog.findById(logId);
  if (!mongoLog) {
    const error = new Error('Emergency log not found');
    error.statusCode = 404;
    throw error;
  }

  mongoLog.isResolved = true;
  mongoLog.resolvedAt = new Date();
  mongoLog.notes = notes || mongoLog.notes || '';
  await mongoLog.save();

  await dispatchSosCancelledNotifications(null, {
    userId: mongoLog.userId,
    incidentId: options.incidentId || null,
    isFalseAlarm: Boolean(options.isFalseAlarm),
    resolvedByName: options.resolvedByName || 'Quản trị viên',
    notes: notes || '',
  });

  return mapEmergencyDoc(mongoLog);
}

module.exports = {
  triggerSosForUser,
  resolveEmergency,
  dispatchSosCancelledNotifications,
  _clearSosDedupCacheForTest,
};
