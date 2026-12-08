/**
 * Nhóm 50 — SafeMessenger 3.0 Chat Streak Engine (UTC+7 Vietnam Timezone)
 * Tính chuỗi ngày trò chuyện cùng nhau kiểu TikTok / Snapchat / Locket:
 * - Phòng DIRECT (1-1): cần cả 2 người cùng nhắn tin trong ngày VN.
 * - Phòng GROUP (Gia đình): cần >= 2 thành viên khác nhau (hoặc 1 nếu nhóm mới có 1 người).
 * - Hỗ trợ cảnh báo sắp đứt chuỗi (AT_RISK), Khiên bảo vệ chuỗi 1 lần/tháng (Streak Freeze),
 *   cột mốc 3/7/14/30/60/100/365 ngày và lịch Heatmap 28 ngày gần nhất.
 */

const VN_OFFSET_MS = 7 * 60 * 60 * 1000;
const DAY_MS = 24 * 60 * 60 * 1000;
const MILESTONES = [3, 7, 14, 30, 60, 100, 365];

function toVietnamDate(date = new Date()) {
  const d = date instanceof Date ? date : new Date(date);
  return new Date(d.getTime() + VN_OFFSET_MS);
}

function getVietnamDayKey(date = new Date()) {
  const vn = toVietnamDate(date);
  const y = vn.getUTCFullYear();
  const m = String(vn.getUTCMonth() + 1).padStart(2, '0');
  const day = String(vn.getUTCDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}

function getVietnamMonthKey(date = new Date()) {
  return getVietnamDayKey(date).slice(0, 7);
}

function getVietnamHour(date = new Date()) {
  return toVietnamDate(date).getUTCHours();
}

function hoursLeftInVietnamDay(date = new Date()) {
  const vn = toVietnamDate(date);
  const minsPassed = vn.getUTCHours() * 60 + vn.getUTCMinutes();
  const minsLeft = Math.max(0, 24 * 60 - minsPassed);
  return Math.max(1, Math.ceil(minsLeft / 60));
}

function parseDayKeyUtcMs(dayKey) {
  if (!dayKey || !/^\d{4}-\d{2}-\d{2}$/.test(String(dayKey))) return null;
  const [y, m, d] = String(dayKey).split('-').map((n) => Number.parseInt(n, 10));
  return Date.UTC(y, m - 1, d);
}

function dayDiff(dayA, dayB) {
  const msA = parseDayKeyUtcMs(dayA);
  const msB = parseDayKeyUtcMs(dayB);
  if (msA === null || msB === null) return null;
  return Math.round((msB - msA) / DAY_MS);
}

function shiftDayKey(dayKey, deltaDays) {
  const ms = parseDayKeyUtcMs(dayKey);
  if (ms === null) return '';
  const d = new Date(ms + deltaDays * DAY_MS);
  const y = d.getUTCFullYear();
  const m = String(d.getUTCMonth() + 1).padStart(2, '0');
  const day = String(d.getUTCDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}

function getMilestoneMeta(streak) {
  const s = Number(streak || 0);
  const nextMilestone = MILESTONES.find((m) => m > s) || 365;
  let milestoneLabel = 'Khởi đầu Tia lửa';
  let tierIcon = '🔥';
  if (s >= 365) {
    milestoneLabel = 'Vĩnh Cửu 365 Ngày';
    tierIcon = '🌟';
  } else if (s >= 100) {
    milestoneLabel = 'Huyền Thoại 100 Ngày';
    tierIcon = '👑';
  } else if (s >= 60) {
    milestoneLabel = 'Tri Kỷ 60 Ngày';
    tierIcon = '💫';
  } else if (s >= 30) {
    milestoneLabel = 'Kim Cương 30 Ngày';
    tierIcon = '💎';
  } else if (s >= 14) {
    milestoneLabel = 'Song Hành 14 Ngày';
    tierIcon = '⚡';
  } else if (s >= 7) {
    milestoneLabel = 'Tuần Gắn Kết 7 Ngày';
    tierIcon = '🔥';
  } else if (s >= 3) {
    milestoneLabel = 'Tia Lửa 3 Ngày';
    tierIcon = '🔥';
  }
  return { nextMilestone, milestoneLabel, tierIcon };
}

function normalizeRawStreak(room) {
  const raw = room?.streak && typeof room.streak === 'object' ? room.streak : {};
  return {
    currentStreak: Number(raw.currentStreak || 0),
    longestStreak: Number(raw.longestStreak || 0),
    totalActiveDays: Number(raw.totalActiveDays || 0),
    togetherSince: raw.togetherSince ? new Date(raw.togetherSince) : (room?.createdAt ? new Date(room.createdAt) : null),
    lastCompletedDay: String(raw.lastCompletedDay || ''),
    todayDay: String(raw.todayDay || ''),
    todaySenders: Array.isArray(raw.todaySenders) ? [...new Set(raw.todaySenders.map(String).filter(Boolean))] : [],
    activeDaysHistory: Array.isArray(raw.activeDaysHistory)
      ? [...new Set(raw.activeDaysHistory.map(String).filter((x) => /^\d{4}-\d{2}-\d{2}$/.test(x)))].sort()
      : [],
    freezesRemaining: typeof raw.freezesRemaining === 'number' ? raw.freezesRemaining : 1,
    lastFreezeResetMonth: String(raw.lastFreezeResetMonth || ''),
    lastFreezeUsedDay: String(raw.lastFreezeUsedDay || ''),
    lastBrokenStreak: Number(raw.lastBrokenStreak || 0),
    lastMilestone: Number(raw.lastMilestone || 0),
  };
}

function getEffectiveFreezes(st, monthKey) {
  if (!st.lastFreezeResetMonth || st.lastFreezeResetMonth !== monthKey) {
    return 1;
  }
  return Math.max(0, Number(st.freezesRemaining || 0));
}

function requiredSendersForRoom(room) {
  if (room?.roomType === 'GROUP') {
    const count = Array.isArray(room.participantIds) ? room.participantIds.length : 1;
    return Math.min(2, Math.max(1, count));
  }
  return 2;
}

function computeStreakSnapshot(room, viewerUserId = '', now = new Date()) {
  const st = normalizeRawStreak(room);
  const todayKey = getVietnamDayKey(now);
  const monthKey = getVietnamMonthKey(now);
  const vnHour = getVietnamHour(now);
  const hoursLeftToday = hoursLeftInVietnamDay(now);
  const freezesRemaining = getEffectiveFreezes(st, monthKey);
  const todaySenders = st.todayDay === todayKey ? st.todaySenders : [];
  const viewerStr = String(viewerUserId || '').trim();
  const viewerSentToday = Boolean(viewerStr && todaySenders.includes(viewerStr));

  const gap = st.lastCompletedDay ? dayDiff(st.lastCompletedDay, todayKey) : null;

  let currentStreak = 0;
  let lastBrokenStreak = st.lastBrokenStreak;
  let status = 'INACTIVE';
  let canRestoreWithFreeze = false;

  if (gap === 0) {
    currentStreak = Math.max(1, st.currentStreak);
    status = 'COMPLETED_TODAY';
  } else if (gap === 1) {
    currentStreak = Math.max(1, st.currentStreak);
    if (viewerSentToday) {
      status = 'WAITING_PEER';
    } else if (currentStreak >= 2 || vnHour >= 18) {
      status = 'AT_RISK';
    } else {
      status = 'AT_RISK';
    }
  } else if (gap === 2) {
    currentStreak = 0;
    lastBrokenStreak = Math.max(st.currentStreak, st.lastBrokenStreak);
    if (lastBrokenStreak >= 2 && freezesRemaining > 0) {
      status = 'RESTORABLE';
      canRestoreWithFreeze = true;
    } else {
      status = viewerSentToday ? 'WAITING_PEER' : 'INACTIVE';
    }
  } else {
    currentStreak = 0;
    status = viewerSentToday ? 'WAITING_PEER' : 'INACTIVE';
  }

  const togetherSinceDate = st.togetherSince || (room?.createdAt ? new Date(room.createdAt) : now);
  const togetherDayKey = getVietnamDayKey(togetherSinceDate);
  const daysTogether = Math.max(1, (dayDiff(togetherDayKey, todayKey) ?? 0) + 1);

  // Build 28-day recent history window
  const cutoffKey = shiftDayKey(todayKey, -27);
  const activeDaysHistory = st.activeDaysHistory.filter((d) => d >= cutoffKey && d <= todayKey);

  const { nextMilestone, milestoneLabel, tierIcon } = getMilestoneMeta(currentStreak);

  return {
    currentStreak,
    longestStreak: Math.max(st.longestStreak, currentStreak),
    totalActiveDays: st.totalActiveDays,
    togetherSince: togetherSinceDate.toISOString(),
    daysTogether,
    status,
    hoursLeftToday,
    nextMilestone,
    milestoneLabel,
    tierIcon,
    canRestoreWithFreeze,
    freezesRemaining,
    lastBrokenStreak,
    activeDaysHistory,
    todaySenders,
    todayKey,
  };
}

function recordMessageActivity(room, senderId, now = new Date()) {
  const cleanSender = String(senderId || '').trim();
  const st = normalizeRawStreak(room);
  const todayKey = getVietnamDayKey(now);
  const monthKey = getVietnamMonthKey(now);

  // Refresh monthly freeze quota
  if (st.lastFreezeResetMonth !== monthKey) {
    st.freezesRemaining = 1;
    st.lastFreezeResetMonth = monthKey;
  }

  if (!st.togetherSince) {
    st.togetherSince = room?.createdAt ? new Date(room.createdAt) : now;
  }

  // If streak had broken earlier, remember lastBrokenStreak before overwriting
  const prevGap = st.lastCompletedDay ? dayDiff(st.lastCompletedDay, todayKey) : null;
  if (prevGap !== null && prevGap >= 2 && st.currentStreak >= 2) {
    st.lastBrokenStreak = st.currentStreak;
  }

  if (st.todayDay !== todayKey) {
    st.todayDay = todayKey;
    st.todaySenders = [];
  }

  if (cleanSender && !st.todaySenders.includes(cleanSender)) {
    st.todaySenders.push(cleanSender);
  }

  const required = requiredSendersForRoom(room);
  let completedTodayNow = false;
  let milestoneUnlocked = 0;

  if (st.lastCompletedDay !== todayKey && st.todaySenders.length >= required) {
    if (prevGap === 1) {
      st.currentStreak = Math.max(1, st.currentStreak) + 1;
    } else {
      st.currentStreak = 1;
    }
    st.lastCompletedDay = todayKey;
    st.totalActiveDays += 1;
    st.longestStreak = Math.max(st.longestStreak, st.currentStreak);
    if (!st.activeDaysHistory.includes(todayKey)) {
      st.activeDaysHistory.push(todayKey);
      st.activeDaysHistory.sort();
      if (st.activeDaysHistory.length > 90) {
        st.activeDaysHistory = st.activeDaysHistory.slice(-90);
      }
    }
    completedTodayNow = true;

    if (MILESTONES.includes(st.currentStreak) && st.currentStreak > st.lastMilestone) {
      milestoneUnlocked = st.currentStreak;
      st.lastMilestone = st.currentStreak;
    }
  }

  return {
    nextStreakObj: st,
    completedTodayNow,
    milestoneUnlocked,
  };
}

function restoreStreakWithFreeze(room, now = new Date()) {
  const st = normalizeRawStreak(room);
  const todayKey = getVietnamDayKey(now);
  const yesterdayKey = shiftDayKey(todayKey, -1);
  const monthKey = getVietnamMonthKey(now);

  const freezes = getEffectiveFreezes(st, monthKey);
  const gap = st.lastCompletedDay ? dayDiff(st.lastCompletedDay, todayKey) : null;
  const recoverable = Math.max(st.currentStreak, st.lastBrokenStreak);

  if (gap !== 2 || recoverable < 2) {
    return {
      ok: false,
      code: 'STREAK_NOT_RESTORABLE',
      message: 'Chỉ có thể dùng Khiên khôi phục khi chuỗi vừa gián đoạn đúng 1 ngày (từ 2 ngày trở lên).',
    };
  }
  if (freezes <= 0) {
    return {
      ok: false,
      code: 'NO_FREEZE_REMAINING',
      message: 'Bạn đã dùng hết Khiên bảo vệ chuỗi trong tháng này (được làm mới vào đầu tháng sau).',
    };
  }

  st.freezesRemaining = freezes - 1;
  st.lastFreezeResetMonth = monthKey;
  st.lastFreezeUsedDay = todayKey;
  st.currentStreak = recoverable;
  st.longestStreak = Math.max(st.longestStreak, st.currentStreak);
  st.lastCompletedDay = yesterdayKey;
  if (!st.activeDaysHistory.includes(yesterdayKey)) {
    st.activeDaysHistory.push(yesterdayKey);
    st.activeDaysHistory.sort();
    if (st.activeDaysHistory.length > 90) {
      st.activeDaysHistory = st.activeDaysHistory.slice(-90);
    }
  }

  return {
    ok: true,
    nextStreakObj: st,
    restoredStreak: st.currentStreak,
    freezesRemaining: st.freezesRemaining,
  };
}

module.exports = {
  MILESTONES,
  getVietnamDayKey,
  getVietnamMonthKey,
  dayDiff,
  shiftDayKey,
  hoursLeftInVietnamDay,
  getMilestoneMeta,
  computeStreakSnapshot,
  recordMessageActivity,
  restoreStreakWithFreeze,
};
