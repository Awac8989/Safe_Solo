const VN_OFFSET_MS = 7 * 60 * 60 * 1000;
const DORMANT_THRESHOLD_MINUTES = 7 * 24 * 60; // 7 ngày không tương tác / điểm danh -> DORMANT (không làm rác TOC)
const VAULT_THRESHOLD_MINUTES = 72 * 60; // 72 giờ

const PERSONA_CHECKIN_PRESETS = {
  ELDERLY: {
    label: 'Người cao tuổi',
    checkinMode: 'SCHEDULED',
    scheduleTimes: ['08:00', '13:00', '20:30'],
    quietHoursStart: '22:00',
    quietHoursEnd: '06:00',
    reminderBeforeMinutes: 20,
    welfareCheckAfterMinutes: 30,
    escalateSosAfterMinutes: 90,
    maxPassiveConsecutive: 1,
    defaultVoicePrompt: true,
    defaultSoundStyle: 'CLASSIC_ALARM',
  },
  ELDERLY_CARE: {
    label: 'Chăm sóc người cao tuổi',
    checkinMode: 'SCHEDULED',
    scheduleTimes: ['08:00', '13:00', '20:30'],
    quietHoursStart: '22:00',
    quietHoursEnd: '06:00',
    reminderBeforeMinutes: 20,
    welfareCheckAfterMinutes: 30,
    escalateSosAfterMinutes: 90,
    maxPassiveConsecutive: 1,
    defaultVoicePrompt: true,
    defaultSoundStyle: 'CLASSIC_ALARM',
  },
  CHRONIC_ILLNESS: {
    label: 'Người có bệnh nền',
    checkinMode: 'SCHEDULED',
    scheduleTimes: ['08:00', '13:00', '20:30'],
    quietHoursStart: '22:00',
    quietHoursEnd: '06:00',
    reminderBeforeMinutes: 20,
    welfareCheckAfterMinutes: 30,
    escalateSosAfterMinutes: 90,
    maxPassiveConsecutive: 1,
    defaultVoicePrompt: true,
    defaultSoundStyle: 'CLASSIC_ALARM',
  },
  SINGLE_YOUTH: {
    label: 'Người trẻ sống một mình',
    checkinMode: 'SCHEDULED',
    scheduleTimes: ['21:00'],
    quietHoursStart: '23:00',
    quietHoursEnd: '07:00',
    reminderBeforeMinutes: 30,
    welfareCheckAfterMinutes: 60,
    escalateSosAfterMinutes: 240,
    maxPassiveConsecutive: 3,
    defaultVoicePrompt: false,
    defaultSoundStyle: 'GENTLE_CHIME',
  },
  GENERAL_SOLO: {
    label: 'Sống độc lập tiêu chuẩn',
    checkinMode: 'SCHEDULED',
    scheduleTimes: ['21:00'],
    quietHoursStart: '23:00',
    quietHoursEnd: '07:00',
    reminderBeforeMinutes: 30,
    welfareCheckAfterMinutes: 60,
    escalateSosAfterMinutes: 240,
    maxPassiveConsecutive: 3,
    defaultVoicePrompt: false,
    defaultSoundStyle: 'GENTLE_CHIME',
  },
  NIGHT_SHIFT: {
    label: 'Làm ca đêm',
    checkinMode: 'SCHEDULED',
    scheduleTimes: ['07:30', '19:30'],
    quietHoursStart: '09:00',
    quietHoursEnd: '16:30',
    reminderBeforeMinutes: 30,
    welfareCheckAfterMinutes: 45,
    escalateSosAfterMinutes: 180,
    maxPassiveConsecutive: 2,
    defaultVoicePrompt: false,
    defaultSoundStyle: 'CLASSIC_ALARM',
  },
  SOLO_TRAVELER: {
    label: 'Du lịch / Công tác một mình',
    checkinMode: 'SCHEDULED',
    scheduleTimes: ['09:00', '21:00'],
    quietHoursStart: '23:00',
    quietHoursEnd: '06:30',
    reminderBeforeMinutes: 30,
    welfareCheckAfterMinutes: 45,
    escalateSosAfterMinutes: 150,
    maxPassiveConsecutive: 2,
    defaultVoicePrompt: false,
    defaultSoundStyle: 'CLASSIC_ALARM',
  },
  COMMUNITY_HERO: {
    label: 'Hiệp sĩ cộng đồng',
    checkinMode: 'SCHEDULED',
    scheduleTimes: ['21:00'],
    quietHoursStart: '23:30',
    quietHoursEnd: '06:30',
    reminderBeforeMinutes: 30,
    welfareCheckAfterMinutes: 60,
    escalateSosAfterMinutes: 240,
    maxPassiveConsecutive: 3,
    defaultVoicePrompt: false,
    defaultSoundStyle: 'GENTLE_CHIME',
  },
};

function getPresetForPersona(personaType) {
  const key = String(personaType || 'SINGLE_YOUTH').toUpperCase();
  return PERSONA_CHECKIN_PRESETS[key] || PERSONA_CHECKIN_PRESETS.SINGLE_YOUTH;
}

function parseTimeToMinuteOfDay(hhmm, fallbackMinute = 21 * 60) {
  const match = String(hhmm || '').trim().match(/^(\d{1,2}):(\d{2})$/);
  if (!match) return fallbackMinute;
  const h = Number(match[1]);
  const m = Number(match[2]);
  if (Number.isNaN(h) || Number.isNaN(m) || h < 0 || h > 23 || m < 0 || m > 59) {
    return fallbackMinute;
  }
  return h * 60 + m;
}

function formatMinuteOfDay(minuteOfDay) {
  const safe = ((minuteOfDay % 1440) + 1440) % 1440;
  const h = Math.floor(safe / 60);
  const m = safe % 60;
  return `${String(h).padStart(2, '0')}:${String(m).padStart(2, '0')}`;
}

function normalizeScheduleTimes(rawTimes, fallbackTimes = ['21:00']) {
  const list = Array.isArray(rawTimes) ? rawTimes : [];
  const validMinutes = new Set();
  for (const entry of list) {
    const match = String(entry || '').trim().match(/^(\d{1,2}):(\d{2})$/);
    if (!match) continue;
    const h = Number(match[1]);
    const m = Number(match[2]);
    if (h >= 0 && h <= 23 && m >= 0 && m <= 59) {
      validMinutes.add(h * 60 + m);
    }
  }
  if (validMinutes.size === 0) {
    return [...fallbackTimes];
  }
  return [...validMinutes]
    .sort((a, b) => a - b)
    .slice(0, 4)
    .map(formatMinuteOfDay);
}

function resolveUserOffsetMs(userOrOffset) {
  let offsetMin = null;
  if (typeof userOrOffset === 'number' && Number.isFinite(userOrOffset)) {
    offsetMin = userOrOffset;
  } else if (
    userOrOffset &&
    typeof userOrOffset === 'object' &&
    userOrOffset.timezoneOffsetMinutes !== undefined &&
    userOrOffset.timezoneOffsetMinutes !== null &&
    Number.isFinite(Number(userOrOffset.timezoneOffsetMinutes))
  ) {
    offsetMin = Number(userOrOffset.timezoneOffsetMinutes);
  }
  if (offsetMin === null) return VN_OFFSET_MS;
  const clamped = Math.max(-720, Math.min(840, Math.round(offsetMin)));
  return clamped * 60 * 1000;
}

function getTimePartsInOffset(dateUtc, offsetMs = VN_OFFSET_MS) {
  const local = new Date(dateUtc.getTime() + offsetMs);
  return {
    year: local.getUTCFullYear(),
    month: local.getUTCMonth(),
    day: local.getUTCDate(),
    hour: local.getUTCHours(),
    minute: local.getUTCMinutes(),
    minuteOfDay: local.getUTCHours() * 60 + local.getUTCMinutes(),
  };
}

function buildUtcDateFromOffset(year, month, day, hour, minute, offsetMs = VN_OFFSET_MS) {
  const localUtcMs = Date.UTC(year, month, day, hour, minute, 0, 0);
  return new Date(localUtcMs - offsetMs);
}

function getVnTimeParts(dateUtc) {
  return getTimePartsInOffset(dateUtc, VN_OFFSET_MS);
}

function buildUtcDateFromVn(year, month, day, hour, minute) {
  return buildUtcDateFromOffset(year, month, day, hour, minute, VN_OFFSET_MS);
}

function isMinuteInQuietHours(minuteOfDay, startStr, endStr) {
  const startMin = parseTimeToMinuteOfDay(startStr, 23 * 60);
  const endMin = parseTimeToMinuteOfDay(endStr, 6 * 60);
  if (startMin === endMin) return false;
  if (startMin < endMin) {
    return minuteOfDay >= startMin && minuteOfDay < endMin;
  }
  return minuteOfDay >= startMin || minuteOfDay < endMin;
}

function isDateInQuietHours(dateUtc, startStr, endStr, offsetMs = VN_OFFSET_MS) {
  const parts = getTimePartsInOffset(dateUtc, offsetMs);
  return isMinuteInQuietHours(parts.minuteOfDay, startStr, endStr);
}

/**
 * Nếu một mốc thời gian rơi vào Giờ Yên Tĩnh (Quiet Hours),
 * tự động dời mốc đó sang (quietHoursEnd + wakeBufferMinutes) để tuyệt đối không làm phiền hay nổ SOS giữa đêm.
 * Nhóm 61 P1-A8: Xử lý đúng tràn qua nửa đêm (VD: quietHoursEnd='23:45' + 30p -> 00:15 ngày hôm sau) và timezoneOffsetMinutes.
 */
function deferOutOfQuietHours(dateUtc, startStr, endStr, wakeBufferMinutes = 30, offsetMs = VN_OFFSET_MS) {
  if (!isDateInQuietHours(dateUtc, startStr, endStr, offsetMs)) {
    return dateUtc;
  }
  const parts = getTimePartsInOffset(dateUtc, offsetMs);
  const startMin = parseTimeToMinuteOfDay(startStr, 23 * 60);
  const endMin = parseTimeToMinuteOfDay(endStr, 6 * 60);
  const rawTargetMin = endMin + Math.max(0, Number(wakeBufferMinutes || 0));
  const wrapDays = Math.floor(rawTargetMin / 1440);
  const targetMin = ((rawTargetMin % 1440) + 1440) % 1440;
  const targetH = Math.floor(targetMin / 60);
  const targetM = targetMin % 60;

  let dayOffset = wrapDays;
  if (startMin > endMin && parts.minuteOfDay >= startMin) {
    // Đang ở buổi tối sau quietHoursStart (VD: 23:30) -> chuyển sang sáng hôm sau
    dayOffset += 1;
  }
  const deferred = buildUtcDateFromOffset(
    parts.year,
    parts.month,
    parts.day + dayOffset,
    targetH,
    targetM,
    offsetMs,
  );
  if (deferred.getTime() <= dateUtc.getTime()) {
    return buildUtcDateFromOffset(
      parts.year,
      parts.month,
      parts.day + dayOffset + 1,
      targetH,
      targetM,
      offsetMs,
    );
  }
  return deferred;
}

/**
 * Tính mốc Check-in kế tiếp theo nghiệp vụ thực tế:
 * - SCHEDULED: Neo chặt vào các khung giờ cố định trong ngày (theo múi giờ người dùng, mặc định UTC+7).
 * - INTERVAL: Cộng timerIntervalMinutes từ now, đồng thời tự động dời khỏi Giờ Yên Tĩnh.
 */
function computeNextCheckinDeadline(user = {}, now = new Date(), { earlyWindowMinutes = 120, deferQuietHours = false } = {}) {
  const preset = getPresetForPersona(user.personaType);
  const mode = user.checkinMode === 'INTERVAL' ? 'INTERVAL' : 'SCHEDULED';
  const quietStart = user.quietHoursStart || preset.quietHoursStart;
  const quietEnd = user.quietHoursEnd || preset.quietHoursEnd;
  const offsetMs = resolveUserOffsetMs(user);

  // Nếu đang bật Tạm nghỉ (Vacation Pause) hoặc Ngủ (Sleep Mode), tính mốc đầu tiên sau khi hết nghỉ
  const pauseEndMs = Math.max(
    user.checkinPausedUntil ? new Date(user.checkinPausedUntil).getTime() : 0,
    user.sleepModeUntil ? new Date(user.sleepModeUntil).getTime() : 0,
  );
  const effectiveNow = pauseEndMs > now.getTime() ? new Date(pauseEndMs) : now;

  if (mode === 'INTERVAL') {
    const intervalMin = Math.max(30, Number(user.timerIntervalMinutes || 720));
    const rawNext = new Date(effectiveNow.getTime() + intervalMin * 60 * 1000);
    return deferQuietHours
      ? deferOutOfQuietHours(rawNext, quietStart, quietEnd, 30, offsetMs)
      : rawNext;
  }

  const scheduleTimes = normalizeScheduleTimes(
    user.checkinScheduleTimes,
    preset.scheduleTimes,
  );
  const thresholdMs = effectiveNow.getTime() + earlyWindowMinutes * 60 * 1000;
  const parts = getTimePartsInOffset(effectiveNow, offsetMs);

  // Tìm mốc đầu tiên trong hôm nay hoặc ngày mai > effectiveNow + earlyWindowMinutes
  for (let dayOffset = 0; dayOffset <= 2; dayOffset++) {
    for (const slot of scheduleTimes) {
      const slotMin = parseTimeToMinuteOfDay(slot, 21 * 60);
      const candidate = buildUtcDateFromOffset(
        parts.year,
        parts.month,
        parts.day + dayOffset,
        Math.floor(slotMin / 60),
        slotMin % 60,
        offsetMs,
      );
      if (candidate.getTime() > thresholdMs) {
        return deferQuietHours
          ? deferOutOfQuietHours(candidate, quietStart, quietEnd, 30, offsetMs)
          : candidate;
      }
    }
  }

  // Fallback an toàn (+24h)
  return deferOutOfQuietHours(
    new Date(effectiveNow.getTime() + 24 * 60 * 60 * 1000),
    quietStart,
    quietEnd,
    30,
    offsetMs,
  );
}

/**
 * Đánh giá tầng leo thang hiện tại cho một user theo đúng Persona & Quiet Hours:
 * Trả về stage thuộc: DISABLED | PAUSED | QUIET_DEFERRED | DORMANT | SAFE | REMINDER | WELFARE_CHECK | ESCALATED_SOS | VAULT_72H
 */
function evaluateCheckinEscalation(user = {}, now = new Date()) {
  const preset = getPresetForPersona(user.personaType);

  if (user.isActive === false || user.checkinEnabled === false) {
    return { stage: 'DISABLED', overdueMinutes: 0, minutesUntilDeadline: null, preset };
  }

  const pauseUntil = user.checkinPausedUntil ? new Date(user.checkinPausedUntil) : null;
  const sleepUntil = user.sleepModeUntil ? new Date(user.sleepModeUntil) : null;
  if ((pauseUntil && pauseUntil > now) || (sleepUntil && sleepUntil > now)) {
    return { stage: 'PAUSED', overdueMinutes: 0, minutesUntilDeadline: null, preset };
  }

  const quietStart = user.quietHoursStart || preset.quietHoursStart;
  const quietEnd = user.quietHoursEnd || preset.quietHoursEnd;
  const offsetMs = resolveUserOffsetMs(user);
  if (isDateInQuietHours(now, quietStart, quietEnd, offsetMs)) {
    return { stage: 'QUIET_DEFERRED', overdueMinutes: 0, minutesUntilDeadline: null, preset };
  }

  if (!user.nextDeadline) {
    return { stage: 'SAFE', overdueMinutes: 0, minutesUntilDeadline: null, preset };
  }

  const deadline = new Date(user.nextDeadline);
  const msUntil = deadline.getTime() - now.getTime();
  const minutesUntilDeadline = Math.floor(msUntil / 60000);
  const overdueMinutes = Math.floor(-msUntil / 60000);

  if (user.checkinStage === 'DORMANT' || overdueMinutes >= DORMANT_THRESHOLD_MINUTES) {
    return { stage: 'DORMANT', overdueMinutes, minutesUntilDeadline, preset };
  }

  const grace = Math.max(0, Number(user.falseAlertGraceMinutes || 0));
  const homeRelax = user.homeGeofence?.isInside === true ? 20 : 0;
  const welfareThreshold = preset.welfareCheckAfterMinutes + grace + homeRelax;
  const sosThreshold = preset.escalateSosAfterMinutes + grace + homeRelax;

  if (overdueMinutes >= VAULT_THRESHOLD_MINUTES) {
    return { stage: 'VAULT_72H', overdueMinutes, minutesUntilDeadline, preset };
  }
  if (overdueMinutes >= sosThreshold) {
    return { stage: 'ESCALATED_SOS', overdueMinutes, minutesUntilDeadline, preset };
  }
  if (overdueMinutes >= welfareThreshold) {
    return { stage: 'WELFARE_CHECK', overdueMinutes, minutesUntilDeadline, preset };
  }
  if (minutesUntilDeadline <= preset.reminderBeforeMinutes && minutesUntilDeadline >= 0) {
    return { stage: 'REMINDER', overdueMinutes: 0, minutesUntilDeadline, preset };
  }

  return { stage: 'SAFE', overdueMinutes: Math.max(0, overdueMinutes), minutesUntilDeadline, preset };
}

/**
 * Ghi nhận Chứng thực Chủ động (Active Proof-of-Life) -> đưa user về SAFE và neo mốc kế tiếp.
 */
function applyActiveProofToUserDoc(userDoc, now = new Date(), confirmedBy = null) {
  userDoc.lastCheckinTime = now;
  userDoc.lastActivityAt = now;
  userDoc.nextDeadline = computeNextCheckinDeadline(userDoc, now);
  userDoc.currentStatus = 'SAFE';
  userDoc.checkinStage = 'SAFE';
  userDoc.consecutiveSoftCheckins = 0;
  userDoc.snoozeCountToday = 0;
  userDoc.lastReminderAt = null;
  userDoc.lastWarningAt = null;
  userDoc.lastWelfareCheckAt = null;
  userDoc.lastLevel4EscalationAt = null;
  userDoc.vaultReleasedAt = null;
  userDoc.welfareConfirmedBy = confirmedBy;
  userDoc.deadmanStage = 0;
  userDoc.deadmanEscalationTriggeredAt = null;
  return userDoc.nextDeadline;
}

module.exports = {
  VN_OFFSET_MS,
  resolveUserOffsetMs,
  getTimePartsInOffset,
  buildUtcDateFromOffset,
  DORMANT_THRESHOLD_MINUTES,
  VAULT_THRESHOLD_MINUTES,
  PERSONA_CHECKIN_PRESETS,
  getPresetForPersona,
  normalizeScheduleTimes,
  parseTimeToMinuteOfDay,
  formatMinuteOfDay,
  isMinuteInQuietHours,
  isDateInQuietHours,
  deferOutOfQuietHours,
  computeNextCheckinDeadline,
  evaluateCheckinEscalation,
  applyActiveProofToUserDoc,
};
