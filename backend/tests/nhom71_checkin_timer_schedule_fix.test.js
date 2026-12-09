const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const User = require('../src/models/User');
const AlertEvent = require('../src/models/AlertEvent');
const userController = require('../src/controllers/userController');
const checkinPolicy = require('../src/services/checkinPolicyService');

const REPO_ROOT = path.resolve(__dirname, '../..');

function makeRes() {
  return {
    statusCode: 200,
    body: null,
    status(code) {
      this.statusCode = code;
      return this;
    },
    json(payload) {
      this.body = payload;
      return this;
    },
  };
}

function makeMockUserDoc(overrides = {}) {
  const doc = {
    _id: 'u_nhom71',
    fullName: 'SafeSolo Tester',
    phoneNumber: '0900000001',
    email: 'tester@safesolo.vn',
    role: 'user',
    isActive: true,
    isVerified: true,
    checkinEnabled: true,
    checkinMode: 'SCHEDULED',
    checkinScheduleTimes: ['21:00'],
    timerIntervalMinutes: 720,
    quietHoursStart: '23:00',
    quietHoursEnd: '06:30',
    timezoneOffsetMinutes: 420,
    checkinStage: 'REMINDER',
    deadmanStage: 2,
    deadmanEscalationTriggeredAt: new Date(),
    lastReminderAt: new Date(),
    lastWarningAt: new Date(),
    currentStatus: 'WARNING',
    personaType: 'GENERAL_SOLO',
    emergencyContacts: [],
    lastCheckinTime: new Date('2026-12-09T05:00:00.000Z'),
    nextDeadline: new Date('2026-12-09T14:00:00.000Z'),
    savedCount: 0,
    async save() {
      this.savedCount += 1;
      return this;
    },
    toObject() {
      return { ...this };
    },
    ...overrides,
  };
  return doc;
}

test('Nhóm 71-1: updateTimer switches checkinMode to INTERVAL, sets exact nextDeadline, and resets escalation flags', async () => {
  const origFindById = User.findById;
  const origAlertCreate = AlertEvent.create;
  try {
    const mockUser = makeMockUserDoc({
      checkinMode: 'SCHEDULED',
      checkinScheduleTimes: ['21:00'],
      timerIntervalMinutes: 4320,
    });
    User.findById = async () => mockUser;
    AlertEvent.create = async (d) => ({ _id: 'ae-71', ...d });

    const beforeMs = Date.now();
    const req = { params: { id: mockUser._id }, body: { timerIntervalMinutes: 360 } };
    const res = makeRes();
    await userController.updateTimer(req, res);
    const afterMs = Date.now();

    assert.equal(res.statusCode, 200);
    assert.equal(mockUser.savedCount, 1);
    assert.equal(mockUser.checkinMode, 'INTERVAL', 'updateTimer must switch mode to INTERVAL');
    assert.equal(mockUser.timerIntervalMinutes, 360);
    assert.equal(mockUser.checkinStage, 'SAFE');
    assert.equal(mockUser.deadmanStage, 0);
    assert.equal(mockUser.lastReminderAt, null);
    assert.equal(mockUser.lastWarningAt, null);
    assert.equal(mockUser.currentStatus, 'SAFE');

    const dlMs = new Date(mockUser.nextDeadline).getTime();
    assert.ok(
      dlMs >= beforeMs + 360 * 60 * 1000 - 1000 && dlMs <= afterMs + 360 * 60 * 1000 + 1000,
      `nextDeadline must equal now + 6h (360m), got delta ${(dlMs - beforeMs) / 60000}m`,
    );
    assert.equal(res.body.user.checkinMode, 'INTERVAL');
    assert.equal(res.body.user.timerIntervalMinutes, 360);
  } finally {
    User.findById = origFindById;
    AlertEvent.create = origAlertCreate;
  }
});

test('Nhóm 71-2: Check-in (applyActiveProofToUserDoc) after updateTimer(6h) preserves INTERVAL +6h and never snaps back to 21:00', () => {
  const userDoc = makeMockUserDoc({
    checkinMode: 'INTERVAL',
    checkinScheduleTimes: ['21:00'],
    timerIntervalMinutes: 360, // 6 hours
    quietHoursStart: '23:00',
    quietHoursEnd: '06:30',
  });
  // 20:00 VN = 13:00 UTC; +6h = 02:00 VN next day (inside quietHours 23:00-06:30),
  // INTERVAL mode must preserve exact +6h rather than snapping to 21:00 or shifting to 07:00.
  const now = new Date('2026-12-09T13:00:00.000Z');
  const nextDl = checkinPolicy.applyActiveProofToUserDoc(userDoc, now);
  assert.equal(userDoc.checkinMode, 'INTERVAL');
  assert.equal(nextDl.toISOString(), '2026-12-09T19:00:00.000Z');
  assert.equal(userDoc.nextDeadline.toISOString(), '2026-12-09T19:00:00.000Z');
});

test('Nhóm 71-3: updateCheckinSchedule updates SCHEDULED slots, timezoneOffsetMinutes, and honors explicit night slots verbatim', async () => {
  const origFindById = User.findById;
  try {
    const mockUser = makeMockUserDoc({
      checkinMode: 'INTERVAL',
      checkinScheduleTimes: ['21:00'],
    });
    User.findById = async () => mockUser;

    const req = {
      params: { id: mockUser._id },
      body: {
        checkinScheduleTimes: ['16:30'],
        timezoneOffsetMinutes: 420,
      },
    };
    const res = makeRes();
    await userController.updateCheckinSchedule(req, res);

    assert.equal(res.statusCode, 200);
    assert.equal(mockUser.checkinMode, 'SCHEDULED');
    assert.deepEqual(mockUser.checkinScheduleTimes, ['16:30']);
    assert.equal(mockUser.timezoneOffsetMinutes, 420);
    assert.equal(mockUser.deadmanStage, 0);

    // Explicit night slot 01:00 VN inside quietHours (23:00-06:30) must NOT be silently shifted to 07:00
    const explicitNightUser = makeMockUserDoc({
      checkinMode: 'SCHEDULED',
      checkinScheduleTimes: ['01:00'],
      quietHoursStart: '23:00',
      quietHoursEnd: '06:30',
      timezoneOffsetMinutes: 420,
    });
    const at22Vn = new Date('2026-12-09T15:00:00.000Z'); // 22:00 VN
    const nextNight = checkinPolicy.computeNextCheckinDeadline(explicitNightUser, at22Vn, {
      earlyWindowMinutes: 0,
      deferQuietHours: false,
    });
    // 01:00 VN on 2026-12-10 == 2026-12-09T18:00:00.000Z
    assert.equal(nextNight.toISOString(), '2026-12-09T18:00:00.000Z');
  } finally {
    User.findById = origFindById;
  }
});

test('Nhóm 71-4: watchRoutes DEADMAN_CHECKIN uses applyActiveProofToUserDoc and never writes invalid checkinStage = 0', () => {
  const src = fs.readFileSync(path.join(REPO_ROOT, 'backend/src/routes/watchRoutes.js'), 'utf8');
  assert.match(src, /applyActiveProofToUserDoc\(checkinUser,\s*now\)/);
  assert.doesNotMatch(src, /checkinUser\.checkinStage\s*=\s*0\b/);
});
