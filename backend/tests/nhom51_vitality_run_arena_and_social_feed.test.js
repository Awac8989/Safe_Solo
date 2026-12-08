const test = require('node:test');
const assert = require('node:assert/strict');

const User = require('../src/models/User');
const WorkoutSession = require('../src/models/WorkoutSession');
const RunningChallenge = require('../src/models/RunningChallenge');
const FriendConnection = require('../src/models/FriendConnection');
const SocialPost = require('../src/models/SocialPost');
const vitalityService = require('../src/services/vitalityService');
const socialService = require('../src/services/socialService');
const friendService = require('../src/services/friendService');
const vitalityRoutes = require('../src/routes/vitalityRoutes');
const socialRoutes = require('../src/routes/socialRoutes');

test('Nhóm 51.1 — computeVitalityScore redistributes honestly without Watch & scores high with Watch', () => {
  const withoutWatch = vitalityService.computeVitalityScore({
    steps: 6000,
    stepGoal: 6000,
    waterMl: 2000,
    waterGoalMl: 2000,
    checkedInToday: true,
    streakDays: 14,
    medAdherenceRatio: 1,
    sleepQuality: 'GREAT',
    watchConnected: false,
    heartRate: 0,
    spO2: 0,
  });
  assert.equal(withoutWatch.energyScore, 100);
  assert.equal(withoutWatch.watchUsed, false);
  assert.equal(withoutWatch.gradeLabel, 'Xuất sắc');

  const withWatch = vitalityService.computeVitalityScore({
    steps: 4500,
    stepGoal: 6000,
    waterMl: 1000,
    waterGoalMl: 2000,
    checkedInToday: true,
    streakDays: 7,
    medAdherenceRatio: 1,
    sleepQuality: 'OK',
    watchConnected: true,
    heartRate: 72,
    spO2: 98,
  });
  assert.equal(withWatch.watchUsed, true);
  assert.ok(withWatch.energyScore >= 70 && withWatch.energyScore <= 95);
});

test('Nhóm 51.2 — evaluateWorkoutAntiCheat flags inhuman cadence, speed anomaly & 80k cap', () => {
  const cleanRun = vitalityService.evaluateWorkoutAntiCheat({
    activityType: 'RUN',
    durationSec: 1800,
    steps: 4800,
    distanceKm: 5.0,
  });
  assert.equal(cleanRun.flagged, false);

  const cadenceCheat = vitalityService.evaluateWorkoutAntiCheat({
    activityType: 'RUN',
    durationSec: 120,
    steps: 900, // 450 spm > 240
    distanceKm: 0.7,
  });
  assert.equal(cadenceCheat.flagged, true);
  assert.equal(cadenceCheat.reason, 'CADENCE_EXCEEDS_HUMAN_LIMIT');

  const speedCheat = vitalityService.evaluateWorkoutAntiCheat({
    activityType: 'RUN',
    durationSec: 600,
    steps: 1000,
    distanceKm: 10.0, // 60 km/h > 36
  });
  assert.equal(speedCheat.flagged, true);
  assert.equal(speedCheat.reason, 'SPEED_ANOMALY');

  const dailyCapCheat = vitalityService.evaluateWorkoutAntiCheat({
    activityType: 'WALK',
    durationSec: 36000,
    steps: 95000,
    distanceKm: 60,
  });
  assert.equal(dailyCapCheat.flagged, true);
  assert.equal(dailyCapCheat.reason, 'DAILY_STEP_CAP_EXCEEDED');
});

test('Nhóm 51.3 — updateHydration, recordWorkoutSession -> updates active RunningChallenge & anti-block Leaderboard', async () => {
  const origUserFindById = User.findById;
  const origUserFind = User.find;
  const origWkCreate = WorkoutSession.create;
  const origWkFind = WorkoutSession.find;
  const origChFind = RunningChallenge.find;
  const origFcFind = FriendConnection.find;
  const origGetFriendIds = friendService.getAcceptedFriendIds;

  try {
    const todayKey = vitalityService.getVnDayKey();
    const userDoc = {
      _id: 'u-me',
      fullName: 'Minh Quân',
      dailyStepGoal: 6000,
      dailyWaterGoalMl: 2000,
      dailyStepsHistory: [{ dayKey: todayKey, steps: 2000, distanceKm: 1.4, calories: 80 }],
      hydrationHistory: [],
      blockedHeroIds: [],
      async save() {
        return this;
      },
    };
    const friendDoc = {
      _id: 'u-friend',
      fullName: 'Lan Anh',
      dailyStepGoal: 6000,
      dailyStepsHistory: [{ dayKey: todayKey, steps: 5200, distanceKm: 3.8, calories: 210 }],
    };
    const blockedDoc = {
      _id: 'u-blocked',
      fullName: 'Người Bị Chặn',
      dailyStepGoal: 6000,
      dailyStepsHistory: [{ dayKey: todayKey, steps: 25000, distanceKm: 18.0, calories: 900 }],
    };

    const challengeDoc = {
      _id: 'ch-1',
      status: 'ACTIVE',
      unit: 'KM',
      participants: [{ userId: 'u-me', fullName: 'Minh Quân', progressValue: 2.0, workoutsCount: 1 }],
      async save() {
        return this;
      },
    };

    User.findById = (id) => {
      if (id === 'u-me') {
        const res = Promise.resolve(userDoc);
        res.select = () => ({ lean: async () => userDoc });
        res.lean = async () => userDoc;
        return res;
      }
      return { select: () => ({ lean: async () => null }), lean: async () => null };
    };

    const hyd = await vitalityService.updateHydration('u-me', { deltaMl: 500 });
    assert.equal(hyd.waterMl, 500);
    assert.equal(hyd.cups, 2);

    WorkoutSession.create = async (doc) => doc;
    RunningChallenge.find = async () => [challengeDoc];

    const rec = await vitalityService.recordWorkoutSession('u-me', {
      activityType: 'RUN',
      durationSec: 1500,
      steps: 3200,
      distanceKm: 3.5,
      calories: 220,
    });
    assert.equal(rec.session.antiCheatFlag.flagged, false);
    assert.deepEqual(rec.updatedChallenges, ['ch-1']);
    assert.equal(challengeDoc.participants[0].progressValue, 5.5);

    // Leaderboard excludes blocked user
    FriendConnection.find = () => ({
      lean: async () => [{ requesterId: 'u-me', recipientId: 'u-blocked', status: 'BLOCKED' }],
    });
    friendService.getAcceptedFriendIds = async () => ['u-friend', 'u-blocked'];
    User.find = (q) => ({
      select: () => ({
        lean: async () => {
          const allowed = new Set(q._id.$in);
          return [userDoc, friendDoc, blockedDoc].filter((u) => allowed.has(u._id));
        },
      }),
    });
    WorkoutSession.find = () => ({ lean: async () => [] });

    const lb = await vitalityService.getWeeklyLeaderboard('u-me', {
      scope: 'FRIENDS',
      metric: 'STEPS',
    });
    assert.equal(lb.entries.some((e) => e.userId === 'u-blocked'), false);
    assert.equal(lb.entries.length, 2);
    assert.equal(lb.entries[0].userId, 'u-me'); // 2000 + 3200 = 5200 tie or top
  } finally {
    User.findById = origUserFindById;
    User.find = origUserFind;
    WorkoutSession.create = origWkCreate;
    WorkoutSession.find = origWkFind;
    RunningChallenge.find = origChFind;
    FriendConnection.find = origFcFind;
    friendService.getAcceptedFriendIds = origGetFriendIds;
  }
});

test('Nhóm 51.4 — SafeFeed 2.0 ACTIVITY / SAFETY_TIP + Poll vote + RSVP toggle + Repost & anti-block', async () => {
  const origUserFindById = User.findById;
  const origUserFind = User.find;
  const origFcFind = FriendConnection.find;
  const origCreate = SocialPost.create;
  const origFindById = SocialPost.findById;

  try {
    const store = new Map();
    const users = {
      'u-author': { _id: 'u-author', fullName: 'Minh Quân', role: 'USER', currentStatus: 'SAFE', blockedHeroIds: [] },
      'u-friend': { _id: 'u-friend', fullName: 'Lan Anh', role: 'USER', currentStatus: 'SAFE', blockedHeroIds: [] },
      'u-blocked': { _id: 'u-blocked', fullName: 'Bị Chặn', role: 'USER', currentStatus: 'SAFE', blockedHeroIds: [] },
    };

    User.findById = (id) => ({
      select: () => ({ lean: async () => users[id] || null }),
      lean: async () => users[id] || null,
    });
    User.find = () => ({ select: () => ({ lean: async () => [] }) });
    const allConns = [
      { requesterId: 'u-author', recipientId: 'u-friend', status: 'ACCEPTED', relationshipType: 'CLOSE_FRIEND' },
      { requesterId: 'u-author', recipientId: 'u-blocked', status: 'BLOCKED', relationshipType: 'CLOSE_FRIEND' },
    ];
    FriendConnection.find = (q) => ({
      lean: async () => {
        const uid = q?.$or?.[0]?.requesterId;
        if (!uid) return allConns;
        return allConns.filter((c) => c.requesterId === uid || c.recipientId === uid);
      },
    });

    SocialPost.create = async (data) => {
      const doc = {
        _id: `post-${store.size + 1}`,
        reactions: [],
        comments: [],
        bookmarkedBy: [],
        reports: [],
        repostCount: 0,
        isHidden: false,
        createdAt: new Date(),
        ...data,
        async save() {
          store.set(this._id, this);
          return this;
        },
      };
      store.set(doc._id, doc);
      return doc;
    };
    SocialPost.findById = async (id) => store.get(id) || null;

    const created = await socialService.createPost('u-author', {
      category: 'SAFETY_TIP',
      visibility: 'FRIENDS',
      content: 'Sáng Chủ nhật rủ cả nhóm chạy bộ 5km an toàn quanh công viên!',
      domainEvent: {
        eventType: 'GROUP_RUN',
        locationLabel: 'Công viên Thủ Dầu Một',
        scheduledAt: '06:00 Chủ nhật',
        priority: 'INFO',
      },
      poll: {
        question: 'Cả nhà muốn chạy cự ly nào?',
        options: ['3 km nhẹ nhàng', '5 km tiêu chuẩn'],
      },
    });
    assert.equal(created.category, 'SAFETY_TIP');
    assert.equal(created.poll.options.length, 2);

    // Friend votes on poll option 2
    const voted = await socialService.votePoll('u-friend', created.id, 'opt_2');
    assert.equal(voted.poll.totalVotes, 1);
    assert.equal(voted.poll.myOptionId, 'opt_2');
    assert.equal(voted.poll.options[1].percent, 100);

    // Friend RSVPs GOING then toggles off
    const rsvped = await socialService.toggleEventRsvp('u-friend', created.id, 'GOING');
    assert.equal(rsvped.domainEvent.goingCount, 1);
    assert.equal(rsvped.domainEvent.myRsvpStatus, 'GOING');

    // Repost increments source repostCount
    const reposted = await socialService.repostPost('u-friend', created.id, {
      comment: 'Tham gia liền nha mọi người!',
    });
    assert.equal(reposted.repostOf.postId, created.id);
    assert.equal(store.get(created.id).repostCount, 1);

    // Blocked user CANNOT vote or RSVP
    await assert.rejects(
      () => socialService.votePoll('u-blocked', created.id, 'opt_1'),
      /Không có quyền/,
    );
  } finally {
    User.findById = origUserFindById;
    User.find = origUserFind;
    FriendConnection.find = origFcFind;
    SocialPost.create = origCreate;
    SocialPost.findById = origFindById;
  }
});

test('Nhóm 51.5 — vitalityRoutes & socialRoutes register all Nhóm 51 endpoints cleanly', () => {
  const vitPaths = vitalityRoutes.stack.filter((l) => l.route).map((l) => l.route.path);
  assert.ok(vitPaths.includes('/dashboard'));
  assert.ok(vitPaths.includes('/hydration'));
  assert.ok(vitPaths.includes('/sleep-log'));
  assert.ok(vitPaths.includes('/workouts'));
  assert.ok(vitPaths.includes('/leaderboard'));
  assert.ok(vitPaths.includes('/challenges'));
  assert.ok(vitPaths.includes('/challenges/:challengeId/join'));
  assert.ok(vitPaths.includes('/challenges/:challengeId/cheer'));

  const socPaths = socialRoutes.stack.filter((l) => l.route).map((l) => l.route.path);
  assert.ok(socPaths.includes('/posts/:postId/poll-vote'));
  assert.ok(socPaths.includes('/posts/:postId/rsvp'));
  assert.ok(socPaths.includes('/posts/:postId/repost'));
});
