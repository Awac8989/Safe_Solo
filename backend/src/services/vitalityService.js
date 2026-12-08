const crypto = require('crypto');
const User = require('../models/User');
const CheckInHistory = require('../models/CheckInHistory');
const WorkoutSession = require('../models/WorkoutSession');
const RunningChallenge = require('../models/RunningChallenge');
const FriendConnection = require('../models/FriendConnection');
const friendService = require('./friendService');
const guardianResolverService = require('./guardianResolverService');
const { AppError } = require('../lib/errors');

const VN_OFFSET_MS = 7 * 60 * 60 * 1000;

function getVnDayKey(date = new Date()) {
  const d = date instanceof Date ? date : new Date(date);
  const vn = new Date(d.getTime() + VN_OFFSET_MS);
  const y = vn.getUTCFullYear();
  const m = String(vn.getUTCMonth() + 1).padStart(2, '0');
  const day = String(vn.getUTCDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}

function getLastNDayKeys(days = 7, now = new Date()) {
  const out = [];
  for (let i = days - 1; i >= 0; i -= 1) {
    out.push(getVnDayKey(new Date(now.getTime() - i * 86400000)));
  }
  return out;
}

function clamp01(val) {
  if (!Number.isFinite(val)) return 0;
  return Math.max(0, Math.min(1, val));
}

/**
 * Pure Samsung Health / Xiaomi Mi Fitness–style Daily Vitality Score (0-100).
 * Honest weight redistribution: when watchConnected === false, never fabricates HR/SpO2.
 */
function computeVitalityScore({
  steps = 0,
  stepGoal = 6000,
  waterMl = 0,
  waterGoalMl = 2000,
  checkedInToday = false,
  streakDays = 0,
  medAdherenceRatio = 1,
  sleepQuality = null,
  nightShieldActive = false,
  watchConnected = false,
  heartRate = 0,
  spO2 = 0,
} = {}) {
  const safeGoal = Math.max(1000, Number(stepGoal) || 6000);
  const safeWaterGoal = Math.max(500, Number(waterGoalMl) || 2000);

  const movementRatio = clamp01((Number(steps) || 0) / safeGoal);
  const hydrationRatio = clamp01((Number(waterMl) || 0) / safeWaterGoal);
  const checkinBase = checkedInToday ? 0.72 : 0.25;
  const streakBonus = clamp01((Number(streakDays) || 0) / 14) * 0.13;
  const medBonus = clamp01(Number(medAdherenceRatio) || 0) * 0.15;
  const safetyRatio = clamp01(checkinBase + streakBonus + medBonus);

  let sleepRatio = nightShieldActive ? 0.75 : 0.55;
  if (sleepQuality === 'GREAT') sleepRatio = 1.0;
  else if (sleepQuality === 'OK') sleepRatio = 0.78;
  else if (sleepQuality === 'TIRED') sleepRatio = 0.45;

  let recoveryRatio = sleepRatio;
  if (watchConnected && Number(heartRate) > 0) {
    const hr = Number(heartRate);
    const hrScore = hr >= 52 && hr <= 98 ? 1.0 : hr >= 45 && hr <= 115 ? 0.7 : 0.4;
    const spo2Val = Number(spO2) || 0;
    const spo2Score = spo2Val === 0 ? hrScore : spo2Val >= 95 ? 1.0 : spo2Val >= 92 ? 0.7 : 0.35;
    recoveryRatio = clamp01(sleepRatio * 0.5 + hrScore * 0.25 + spo2Score * 0.25);
  }

  // Redistribute weights honestly when watch is not connected
  const weights = watchConnected
    ? { movement: 35, safety: 25, hydration: 15, recovery: 25 }
    : { movement: 40, safety: 30, hydration: 15, recovery: 15 };

  const movementPts = Math.round(movementRatio * weights.movement);
  const safetyPts = Math.round(safetyRatio * weights.safety);
  const hydrationPts = Math.round(hydrationRatio * weights.hydration);
  const recoveryPts = Math.round(recoveryRatio * weights.recovery);
  const energyScore = Math.max(0, Math.min(100, movementPts + safetyPts + hydrationPts + recoveryPts));

  let gradeLabel = 'Cần vận động thêm';
  if (energyScore >= 85) gradeLabel = 'Xuất sắc';
  else if (energyScore >= 68) gradeLabel = 'Khỏe mạnh';
  else if (energyScore >= 48) gradeLabel = 'Ổn định';

  return {
    energyScore,
    gradeLabel,
    watchUsed: Boolean(watchConnected && Number(heartRate) > 0),
    pillars: {
      movement: { score: movementPts, max: weights.movement, pct: Math.round(movementRatio * 100) },
      safetyCheckin: { score: safetyPts, max: weights.safety, pct: Math.round(safetyRatio * 100) },
      hydration: { score: hydrationPts, max: weights.hydration, pct: Math.round(hydrationRatio * 100) },
      recovery: { score: recoveryPts, max: weights.recovery, pct: Math.round(recoveryRatio * 100) },
    },
  };
}

/**
 * Pure anti-cheat guard for workouts & step leaderboard integrity.
 */
function evaluateWorkoutAntiCheat({
  activityType = 'RUN',
  durationSec = 60,
  steps = 0,
  distanceKm = 0,
} = {}) {
  const dur = Math.max(1, Number(durationSec) || 1);
  const numSteps = Math.max(0, Number(steps) || 0);
  const distKm = Math.max(0, Number(distanceKm) || 0);
  const type = String(activityType || 'RUN').toUpperCase();

  if (numSteps > 80000) {
    return { flagged: true, reason: 'DAILY_STEP_CAP_EXCEEDED' };
  }

  const minutes = dur / 60;
  if (minutes >= 1 && numSteps > 0) {
    const cadence = numSteps / minutes;
    if (cadence > 240) {
      return { flagged: true, reason: 'CADENCE_EXCEEDS_HUMAN_LIMIT' };
    }
  }

  if (distKm > 0 && dur >= 10) {
    const speedKmh = distKm / (dur / 3600);
    const maxSpeed = type === 'CYCLE' ? 75 : type === 'WALK' ? 16 : 36;
    if (speedKmh > maxSpeed) {
      return { flagged: true, reason: 'SPEED_ANOMALY' };
    }
  }

  return { flagged: false, reason: '' };
}

async function resolveBlockedUserIds(viewerId) {
  const blocked = new Set();
  const [conns, viewer] = await Promise.all([
    FriendConnection.find({
      $or: [{ requesterId: viewerId }, { recipientId: viewerId }],
      status: 'BLOCKED',
    }).lean(),
    User.findById(viewerId).select('blockedHeroIds').lean(),
  ]);
  for (const c of conns || []) {
    const other = c.requesterId === viewerId ? c.recipientId : c.requesterId;
    if (other) blocked.add(String(other));
  }
  for (const b of viewer?.blockedHeroIds || []) {
    blocked.add(String(b));
  }
  return blocked;
}

async function resolveScopeUserIds(viewerId, scope = 'FRIENDS') {
  const normScope = String(scope || 'FRIENDS').toUpperCase();
  const blocked = await resolveBlockedUserIds(viewerId);
  const visible = new Set([String(viewerId)]);

  if (normScope === 'FAMILY') {
    const [friendConns, guardians] = await Promise.all([
      FriendConnection.find({
        $or: [{ requesterId: viewerId }, { recipientId: viewerId }],
        status: 'ACCEPTED',
        relationshipType: 'GUARDIAN_SOS',
      }).lean(),
      guardianResolverService
        .resolveGuardiansForUser(viewerId)
        .catch(() => []),
    ]);
    for (const c of friendConns || []) {
      const peer = c.requesterId === viewerId ? c.recipientId : c.requesterId;
      if (peer && !blocked.has(String(peer))) visible.add(String(peer));
    }
    const guardianList = Array.isArray(guardians) ? guardians : (guardians?.guardians || []);
    for (const g of guardianList) {
      const gid = g?.userId || g?._id || g?.id;
      if (gid && !blocked.has(String(gid))) visible.add(String(gid));
    }
    return { ids: Array.from(visible), blocked };
  }

  if (normScope === 'COMMUNITY') {
    const users = await User.find({ _id: { $nin: Array.from(blocked) } })
      .select('_id')
      .limit(50)
      .lean();
    for (const u of users || []) {
      if (!blocked.has(String(u._id))) visible.add(String(u._id));
    }
    return { ids: Array.from(visible), blocked };
  }

  // Default FRIENDS
  const friendIds = await friendService.getAcceptedFriendIds(viewerId);
  for (const fid of friendIds || []) {
    if (!blocked.has(String(fid))) visible.add(String(fid));
  }
  return { ids: Array.from(visible), blocked };
}

function serializeChallenge(doc, viewerId) {
  const obj = typeof doc.toObject === 'function' ? doc.toObject() : doc;
  const participants = (obj.participants || []).map((p) => ({
    userId: p.userId,
    fullName: p.fullName || 'Thành viên SafeSolo',
    progressValue: Number(p.progressValue) || 0,
    workoutsCount: Number(p.workoutsCount) || 0,
    cheersReceived: Number(p.cheersReceived) || 0,
    joinedAt: p.joinedAt,
  }));
  participants.sort((a, b) => b.progressValue - a.progressValue);
  const teamTotal = participants.reduce((acc, p) => acc + p.progressValue, 0);
  const myEntry = participants.find((p) => p.userId === viewerId);
  const nowMs = Date.now();
  const endMs = obj.endAt ? new Date(obj.endAt).getTime() : nowMs;
  const daysRemaining = Math.max(0, Math.ceil((endMs - nowMs) / 86400000));

  return {
    id: String(obj._id || obj.id),
    title: obj.title,
    description: obj.description || '',
    creatorId: obj.creatorId,
    creatorName: obj.creatorName || 'Thành viên SafeSolo',
    mode: obj.mode || 'STEPS_RACE',
    scope: obj.scope || 'FRIENDS',
    targetValue: Number(obj.targetValue) || 10000,
    unit: obj.unit || 'STEPS',
    startAt: obj.startAt,
    endAt: obj.endAt,
    daysRemaining,
    status: obj.status || 'ACTIVE',
    participantCount: participants.length,
    isJoined: Boolean(myEntry),
    myProgress: myEntry ? myEntry.progressValue : 0,
    teamTotal,
    participants,
  };
}

async function getVitalityDashboard(userId) {
  const user = await User.findById(userId).lean();
  if (!user) throw new AppError('Không tìm thấy người dùng', 404);

  const todayKey = getVnDayKey();
  const last7Keys = getLastNDayKeys(7);
  const sevenDaysAgo = new Date(Date.now() - 7 * 86400000);

  const [recentCheckins, recentWorkouts, activeChallengesCount] = await Promise.all([
    CheckInHistory.find({ userId, checkinTime: { $gte: sevenDaysAgo } })
      .sort({ checkinTime: -1 })
      .lean(),
    WorkoutSession.find({ userId, startedAt: { $gte: sevenDaysAgo } })
      .sort({ startedAt: -1 })
      .limit(10)
      .lean(),
    RunningChallenge.countDocuments({
      status: 'ACTIVE',
      'participants.userId': userId,
    }),
  ]);

  const stepEntry = (user.dailyStepsHistory || []).find((s) => s.dayKey === todayKey);
  const stepsToday = Number(stepEntry?.steps) || 0;
  const stepGoal = Number(user.dailyStepGoal) || 6000;

  const hydrationEntry = (user.hydrationHistory || []).find((h) => h.dayKey === todayKey);
  const waterMl = Number(hydrationEntry?.waterMl) || 0;
  const waterGoalMl = Number(user.dailyWaterGoalMl) || 2000;

  const sleepEntry = (user.sleepFeedbackHistory || []).find((s) => s.dayKey === todayKey);

  // 7-day check-in heatmap
  const checkinCountsByDay = {};
  for (const c of recentCheckins || []) {
    const dk = getVnDayKey(c.checkinTime || c.createdAt || new Date());
    checkinCountsByDay[dk] = (checkinCountsByDay[dk] || 0) + 1;
  }
  const checkinHeatmap7d = last7Keys.map((dayKey) => ({
    dayKey,
    checkedIn: (checkinCountsByDay[dayKey] || 0) > 0,
    count: checkinCountsByDay[dayKey] || 0,
  }));

  const checkedInToday =
    (checkinCountsByDay[todayKey] || 0) > 0 ||
    (user.lastCheckinTime && getVnDayKey(user.lastCheckinTime) === todayKey);

  // Calculate consecutive streak from heatmap
  let streakDays = 0;
  for (let i = checkinHeatmap7d.length - 1; i >= 0; i -= 1) {
    if (checkinHeatmap7d[i].checkedIn) streakDays += 1;
    else if (i < checkinHeatmap7d.length - 1) break;
  }

  // Med adherence today
  const meds = Array.isArray(user.dailyMedications) ? user.dailyMedications : [];
  const takenToday = meds.filter(
    (m) => Array.isArray(m.takenDates) && m.takenDates.includes(todayKey),
  ).length;
  const medAdherenceRatio = meds.length > 0 ? takenToday / meds.length : 1;

  const vitality = computeVitalityScore({
    steps: stepsToday,
    stepGoal,
    waterMl,
    waterGoalMl,
    checkedInToday,
    streakDays,
    medAdherenceRatio,
    sleepQuality: sleepEntry?.quality || null,
    nightShieldActive: Boolean(user.sleepModeUntil && new Date(user.sleepModeUntil) > new Date()),
    watchConnected: false,
    heartRate: 0,
    spO2: 0,
  });

  return {
    dayKey: todayKey,
    vitality,
    steps: {
      today: stepsToday,
      goal: stepGoal,
      distanceKm: Number(stepEntry?.distanceKm) || 0,
      calories: Number(stepEntry?.calories) || 0,
      history7d: (user.dailyStepsHistory || []).slice(-7),
    },
    hydration: {
      waterMl,
      goalMl: waterGoalMl,
      cups: Number(hydrationEntry?.cups) || Math.round(waterMl / 250),
      history7d: (user.hydrationHistory || []).slice(-7),
    },
    sleep: {
      todayQuality: sleepEntry?.quality || null,
      hoursEstimate: Number(sleepEntry?.hoursEstimate) || 0,
      note: sleepEntry?.note || '',
      history7d: (user.sleepFeedbackHistory || []).slice(-7),
    },
    medications: {
      total: meds.length,
      takenToday,
    },
    checkin: {
      checkedInToday,
      streakDays,
      streakShieldsRemaining: Number(user.streakShieldsRemaining ?? 1),
      nextDeadline: user.nextDeadline,
      heatmap7d: checkinHeatmap7d,
    },
    workouts: {
      recent: (recentWorkouts || []).slice(0, 5),
      weeklyCount: (recentWorkouts || []).length,
      weeklyDistanceKm: Number(
        (recentWorkouts || []).reduce((acc, w) => acc + (Number(w.distanceKm) || 0), 0).toFixed(2),
      ),
      activeChallengesCount,
    },
  };
}

async function updateHydration(userId, { deltaMl, waterMl, dailyWaterGoalMl, dayKey } = {}) {
  const user = await User.findById(userId);
  if (!user) throw new AppError('Không tìm thấy người dùng', 404);

  const targetDay = dayKey && /^\d{4}-\d{2}-\d{2}$/.test(dayKey) ? dayKey : getVnDayKey();
  if (dailyWaterGoalMl !== undefined) {
    const g = Math.max(500, Math.min(6000, Math.round(Number(dailyWaterGoalMl) || 2000)));
    user.dailyWaterGoalMl = g;
  }

  const list = Array.isArray(user.hydrationHistory) ? user.hydrationHistory : [];
  let entry = list.find((h) => h.dayKey === targetDay);
  if (!entry) {
    entry = { dayKey: targetDay, waterMl: 0, cups: 0, updatedAt: new Date() };
    list.push(entry);
  }

  if (waterMl !== undefined && Number.isFinite(Number(waterMl))) {
    entry.waterMl = Math.max(0, Math.min(10000, Math.round(Number(waterMl))));
  } else if (deltaMl !== undefined && Number.isFinite(Number(deltaMl))) {
    entry.waterMl = Math.max(0, Math.min(10000, Math.round((entry.waterMl || 0) + Number(deltaMl))));
  }
  entry.cups = Math.round(entry.waterMl / 250);
  entry.updatedAt = new Date();

  list.sort((a, b) => String(a.dayKey).localeCompare(String(b.dayKey)));
  user.hydrationHistory = list.slice(-7);
  await user.save();

  return {
    dayKey: targetDay,
    waterMl: entry.waterMl,
    cups: entry.cups,
    goalMl: user.dailyWaterGoalMl || 2000,
    history7d: user.hydrationHistory,
  };
}

async function logSleepFeedback(userId, { quality = 'OK', hoursEstimate = 0, note = '', dayKey } = {}) {
  const user = await User.findById(userId);
  if (!user) throw new AppError('Không tìm thấy người dùng', 404);

  const normQuality = ['GREAT', 'OK', 'TIRED'].includes(String(quality).toUpperCase())
    ? String(quality).toUpperCase()
    : 'OK';
  const targetDay = dayKey && /^\d{4}-\d{2}-\d{2}$/.test(dayKey) ? dayKey : getVnDayKey();

  const list = Array.isArray(user.sleepFeedbackHistory) ? user.sleepFeedbackHistory : [];
  let entry = list.find((s) => s.dayKey === targetDay);
  if (!entry) {
    entry = { dayKey: targetDay, quality: normQuality, hoursEstimate: 0, note: '', updatedAt: new Date() };
    list.push(entry);
  }
  entry.quality = normQuality;
  entry.hoursEstimate = Math.max(0, Math.min(24, Number(hoursEstimate) || 0));
  entry.note = String(note || '').trim().slice(0, 200);
  entry.updatedAt = new Date();

  list.sort((a, b) => String(a.dayKey).localeCompare(String(b.dayKey)));
  user.sleepFeedbackHistory = list.slice(-7);
  await user.save();

  return {
    dayKey: targetDay,
    quality: entry.quality,
    hoursEstimate: entry.hoursEstimate,
    note: entry.note,
  };
}

async function recordWorkoutSession(userId, payload = {}, io = null) {
  const user = await User.findById(userId);
  if (!user) throw new AppError('Không tìm thấy người dùng', 404);

  const activityType = ['RUN', 'WALK', 'CYCLE'].includes(String(payload.activityType || '').toUpperCase())
    ? String(payload.activityType).toUpperCase()
    : 'RUN';
  const durationSec = Math.max(1, Math.round(Number(payload.durationSec) || 60));
  const steps = Math.max(0, Math.round(Number(payload.steps) || 0));
  const distanceKm = Math.max(0, Number((Number(payload.distanceKm) || 0).toFixed(3)));
  const calories = Math.max(0, Math.round(Number(payload.calories) || Math.round(steps * 0.04)));
  const avgPaceMinPerKm =
    distanceKm > 0.01 ? Number(((durationSec / 60) / distanceKm).toFixed(2)) : 0;

  const antiCheatFlag = evaluateWorkoutAntiCheat({
    activityType,
    durationSec,
    steps,
    distanceKm,
  });

  const endedAt = payload.endedAt ? new Date(payload.endedAt) : new Date();
  const startedAt = payload.startedAt
    ? new Date(payload.startedAt)
    : new Date(endedAt.getTime() - durationSec * 1000);
  const dayKey = getVnDayKey(endedAt);

  const session = await WorkoutSession.create({
    _id: crypto.randomUUID(),
    userId,
    activityType,
    startedAt,
    endedAt,
    durationSec,
    steps,
    distanceKm,
    calories,
    avgPaceMinPerKm,
    avgHeartRate: Math.max(0, Math.round(Number(payload.avgHeartRate) || 0)),
    maxHeartRate: Math.max(0, Math.round(Number(payload.maxHeartRate) || 0)),
    areaLabel: String(payload.areaLabel || '').trim().slice(0, 120),
    safetyShieldUsed: payload.safetyShieldUsed !== false,
    antiCheatFlag,
    dayKey,
  });

  const updatedChallenges = [];
  if (!antiCheatFlag.flagged) {
    // Monotonically sync steps to User.dailyStepsHistory
    if (steps > 0) {
      const list = Array.isArray(user.dailyStepsHistory) ? user.dailyStepsHistory : [];
      let todaySteps = list.find((s) => s.dayKey === dayKey);
      if (!todaySteps) {
        todaySteps = {
          dayKey,
          steps: 0,
          distanceKm: 0,
          calories: 0,
          hourlyBuckets: [],
          source: 'WORKOUT',
          updatedAt: new Date(),
        };
        list.push(todaySteps);
      }
      todaySteps.steps = Math.max(Number(todaySteps.steps) || 0, (Number(todaySteps.steps) || 0) + steps);
      todaySteps.distanceKm = Number(((Number(todaySteps.distanceKm) || 0) + distanceKm).toFixed(2));
      todaySteps.calories = Math.round((Number(todaySteps.calories) || 0) + calories);
      todaySteps.updatedAt = new Date();
      list.sort((a, b) => String(a.dayKey).localeCompare(String(b.dayKey)));
      user.dailyStepsHistory = list.slice(-7);
      await user.save();
    }

    // Update all ACTIVE RunningChallenges where this user participates
    const activeChallenges = await RunningChallenge.find({
      status: 'ACTIVE',
      'participants.userId': userId,
    });
    for (const ch of activeChallenges || []) {
      const p = (ch.participants || []).find((x) => x.userId === userId);
      if (!p) continue;
      const delta = ch.unit === 'KM' ? distanceKm : steps;
      p.progressValue = Number(((Number(p.progressValue) || 0) + delta).toFixed(2));
      p.workoutsCount = (Number(p.workoutsCount) || 0) + 1;
      p.lastSyncedAt = new Date();
      await ch.save();
      updatedChallenges.push(String(ch._id));
    }
  }

  if (io) {
    io.to(`user:${userId}`).emit('vitality:workout_recorded', {
      sessionId: String(session._id),
      activityType,
      distanceKm,
      steps,
      antiCheatFlag,
      updatedChallenges,
    });
  }

  return { session, updatedChallenges };
}

async function listWorkouts(userId, { limit = 20 } = {}) {
  const safeLimit = Math.max(1, Math.min(50, Number(limit) || 20));
  return WorkoutSession.find({ userId }).sort({ startedAt: -1 }).limit(safeLimit).lean();
}

async function getWeeklyLeaderboard(viewerId, { scope = 'FRIENDS', metric = 'STEPS' } = {}) {
  const normScope = ['FRIENDS', 'FAMILY', 'COMMUNITY'].includes(String(scope || '').toUpperCase())
    ? String(scope).toUpperCase()
    : 'FRIENDS';
  const normMetric = String(metric || 'STEPS').toUpperCase() === 'DISTANCE' ? 'DISTANCE' : 'STEPS';

  const { ids } = await resolveScopeUserIds(viewerId, normScope);
  const last7Keys = new Set(getLastNDayKeys(7));
  const sevenDaysAgo = new Date(Date.now() - 7 * 86400000);

  const [users, workouts] = await Promise.all([
    User.find({ _id: { $in: ids } })
      .select('_id fullName avatarUrl dailyStepGoal dailyStepsHistory')
      .lean(),
    WorkoutSession.find({
      userId: { $in: ids },
      startedAt: { $gte: sevenDaysAgo },
      'antiCheatFlag.flagged': { $ne: true },
    }).lean(),
  ]);

  const workoutByUser = {};
  for (const w of workouts || []) {
    const uid = String(w.userId);
    if (!workoutByUser[uid]) workoutByUser[uid] = { distanceKm: 0, count: 0 };
    workoutByUser[uid].distanceKm += Number(w.distanceKm) || 0;
    workoutByUser[uid].count += 1;
  }

  const entries = (users || []).map((u) => {
    const uid = String(u._id);
    const weekSteps = (u.dailyStepsHistory || [])
      .filter((s) => last7Keys.has(s.dayKey))
      .reduce((acc, s) => acc + Math.min(80000, Number(s.steps) || 0), 0);
    const stepsDist = (u.dailyStepsHistory || [])
      .filter((s) => last7Keys.has(s.dayKey))
      .reduce((acc, s) => acc + (Number(s.distanceKm) || 0), 0);
    const wk = workoutByUser[uid] || { distanceKm: 0, count: 0 };
    const totalDistKm = Number(Math.max(stepsDist, wk.distanceKm).toFixed(2));
    const score = normMetric === 'DISTANCE' ? totalDistKm : weekSteps;
    return {
      userId: uid,
      fullName: u.fullName || 'Thành viên SafeSolo',
      avatarUrl: u.avatarUrl || null,
      isMe: uid === String(viewerId),
      weeklySteps: weekSteps,
      weeklyDistanceKm: totalDistKm,
      workoutsCount: wk.count,
      dailyStepGoal: Number(u.dailyStepGoal) || 6000,
      score,
    };
  });

  entries.sort((a, b) => b.score - a.score || b.weeklySteps - a.weeklySteps);
  entries.forEach((e, idx) => {
    e.rank = idx + 1;
  });

  const myEntry = entries.find((e) => e.isMe);
  return {
    scope: normScope,
    metric: normMetric,
    myRank: myEntry ? myEntry.rank : null,
    entries,
  };
}

async function listChallenges(viewerId, { scope = 'ALL' } = {}) {
  const blocked = await resolveBlockedUserIds(viewerId);
  const friendIds = await friendService.getAcceptedFriendIds(viewerId);
  const allowedCreators = new Set([String(viewerId), ...(friendIds || []).map(String)]);

  const query = { status: 'ACTIVE' };
  const normScope = String(scope || 'ALL').toUpperCase();
  if (['FRIENDS', 'FAMILY', 'COMMUNITY'].includes(normScope)) {
    query.scope = normScope;
  }

  const docs = await RunningChallenge.find(query).sort({ createdAt: -1 }).limit(30).lean();
  const visible = (docs || []).filter((ch) => {
    if (blocked.has(String(ch.creatorId))) return false;
    if (ch.scope === 'COMMUNITY') return true;
    const isParticipant = (ch.participants || []).some((p) => p.userId === String(viewerId));
    return isParticipant || allowedCreators.has(String(ch.creatorId));
  });

  return visible.map((d) => serializeChallenge(d, String(viewerId)));
}

async function createChallenge(creatorId, payload = {}, io = null) {
  const creator = await User.findById(creatorId).select('_id fullName').lean();
  if (!creator) throw new AppError('Không tìm thấy người dùng', 404);

  const title = String(payload.title || '').trim();
  if (!title) throw new AppError('Vui lòng nhập tên cuộc đua', 400);

  const mode = ['STEPS_RACE', 'DISTANCE_RACE', 'COOP_TEAM_GOAL'].includes(
    String(payload.mode || '').toUpperCase(),
  )
    ? String(payload.mode).toUpperCase()
    : 'STEPS_RACE';
  const scope = ['FRIENDS', 'FAMILY', 'COMMUNITY'].includes(
    String(payload.scope || '').toUpperCase(),
  )
    ? String(payload.scope).toUpperCase()
    : 'FRIENDS';
  const unit = mode === 'DISTANCE_RACE' || String(payload.unit || '').toUpperCase() === 'KM' ? 'KM' : 'STEPS';
  const targetValue = Math.max(1, Number(payload.targetValue) || (unit === 'KM' ? 10 : 50000));
  const durationDays = Math.max(1, Math.min(30, Number(payload.durationDays) || 7));

  const startAt = new Date();
  const endAt = new Date(startAt.getTime() + durationDays * 86400000);

  const doc = await RunningChallenge.create({
    _id: crypto.randomUUID(),
    title: title.slice(0, 120),
    description: String(payload.description || '').trim().slice(0, 300),
    creatorId: String(creatorId),
    creatorName: creator.fullName || 'Thành viên SafeSolo',
    mode,
    scope,
    targetValue,
    unit,
    startAt,
    endAt,
    status: 'ACTIVE',
    participants: [
      {
        userId: String(creatorId),
        fullName: creator.fullName || 'Thành viên SafeSolo',
        joinedAt: startAt,
        progressValue: 0,
        workoutsCount: 0,
        cheersReceived: 0,
        lastSyncedAt: startAt,
      },
    ],
  });

  const serialized = serializeChallenge(doc, String(creatorId));
  if (io) {
    const { ids } = await resolveScopeUserIds(creatorId, scope);
    let emitter = io;
    for (const uid of ids) emitter = emitter.to(`user:${uid}`);
    emitter.emit('vitality:challenge_created', serialized);
  }
  return serialized;
}

async function joinChallenge(userId, challengeId, io = null) {
  const [user, challenge] = await Promise.all([
    User.findById(userId).select('_id fullName').lean(),
    RunningChallenge.findById(challengeId),
  ]);
  if (!user) throw new AppError('Không tìm thấy người dùng', 404);
  if (!challenge) throw new AppError('Không tìm thấy cuộc đua', 404);
  if (challenge.status !== 'ACTIVE') throw new AppError('Cuộc đua đã kết thúc', 400);

  const blocked = await resolveBlockedUserIds(userId);
  if (blocked.has(String(challenge.creatorId))) {
    throw new AppError('Bạn không thể tham gia cuộc đua này', 403);
  }

  const already = (challenge.participants || []).some((p) => p.userId === String(userId));
  if (!already) {
    challenge.participants.push({
      userId: String(userId),
      fullName: user.fullName || 'Thành viên SafeSolo',
      joinedAt: new Date(),
      progressValue: 0,
      workoutsCount: 0,
      cheersReceived: 0,
      lastSyncedAt: new Date(),
    });
    await challenge.save();
  }

  const serialized = serializeChallenge(challenge, String(userId));
  if (io) {
    io.to(`user:${challenge.creatorId}`).emit('vitality:challenge_joined', {
      challengeId: serialized.id,
      userId: String(userId),
      fullName: user.fullName || 'Thành viên SafeSolo',
    });
  }
  return serialized;
}

async function cheerParticipant(fromUserId, challengeId, targetUserId, io = null) {
  if (!targetUserId) throw new AppError('Thiếu người nhận cổ vũ', 400);
  const blocked = await resolveBlockedUserIds(fromUserId);
  if (blocked.has(String(targetUserId))) {
    throw new AppError('Không thể cổ vũ người dùng này', 403);
  }

  const sender = await User.findById(fromUserId).select('fullName').lean();
  let cheersReceived = 1;

  if (challengeId && challengeId !== 'leaderboard') {
    const ch = await RunningChallenge.findById(challengeId);
    if (ch) {
      const p = (ch.participants || []).find((x) => x.userId === String(targetUserId));
      if (p) {
        p.cheersReceived = (Number(p.cheersReceived) || 0) + 1;
        cheersReceived = p.cheersReceived;
        await ch.save();
      }
    }
  }

  if (io) {
    io.to(`user:${targetUserId}`).emit('vitality:cheered', {
      challengeId: challengeId || 'leaderboard',
      fromUserId: String(fromUserId),
      fromName: sender?.fullName || 'Người bạn SafeSolo',
      cheersReceived,
      cheeredAt: new Date().toISOString(),
    });
  }

  return { targetUserId: String(targetUserId), cheersReceived };
}

module.exports = {
  getVnDayKey,
  computeVitalityScore,
  evaluateWorkoutAntiCheat,
  getVitalityDashboard,
  updateHydration,
  logSleepFeedback,
  recordWorkoutSession,
  listWorkouts,
  getWeeklyLeaderboard,
  listChallenges,
  createChallenge,
  joinChallenge,
  cheerParticipant,
};
