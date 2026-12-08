const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const incidentStates = require('../src/constants/incidentStates');
const distributedLock = require('../src/lib/distributedLock');
const checkinPolicy = require('../src/services/checkinPolicyService');
const tocSlaWatchdogService = require('../src/services/tocSlaWatchdogService');
const decisionIntelligenceService = require('../src/services/decisionIntelligenceService');
const duressWorker = require('../src/workers/duressWorker');
const deadmanWorker = require('../src/workers/deadmanWorker');
const User = require('../src/models/User');
const RescueIncident = require('../src/models/RescueIncident');
const telegramBotService = require('../src/services/telegramBotService');

const REPO_ROOT = path.resolve(__dirname, '../..');

test('Nhóm 61 P0-A4/P0-A5: Unified incidentStates enum replaces fake OPEN/SEARCHING/ASSIGNED across SLA, DecisionQueue, Duress & Telegram', () => {
  for (const s of ['ACTIVE', 'TRIGGERED', 'DISPATCHING_R1', 'DISPATCHING_R2', 'ACCEPTED', 'EN_ROUTE', 'ON_SCENE', 'SCENE_HAZARD_HOLD', 'ESCALATED_115']) {
    assert.ok(incidentStates.ACTIVE_INCIDENT_STATUSES.includes(s), `Missing active status ${s}`);
  }
  assert.ok(!incidentStates.ACTIVE_INCIDENT_STATUSES.includes('OPEN'));
  assert.ok(!incidentStates.ACTIVE_INCIDENT_STATUSES.includes('SEARCHING'));
  assert.ok(!incidentStates.ACTIVE_INCIDENT_STATUSES.includes('ASSIGNED'));

  for (const rel of [
    'backend/src/services/tocSlaWatchdogService.js',
    'backend/src/services/decisionIntelligenceService.js',
    'backend/src/workers/duressWorker.js',
    'backend/src/services/telegramBotService.js',
  ]) {
    const src = fs.readFileSync(path.join(REPO_ROOT, rel), 'utf8');
    assert.match(src, /ACTIVE_INCIDENT_STATUSES/);
    assert.doesNotMatch(src, /'OPEN',\s*'SEARCHING',\s*'ASSIGNED'/);
  }
});

test('Nhóm 61 P0-A5: SLA Watchdog computes real acceptedAt-createdAt latency and does not fabricate fake 35s', () => {
  const now = Date.now();
  const sla = tocSlaWatchdogService.evaluateSlaFromRecords({
    activeIncidents: [],
    recentResolvedIncidents: [
      {
        _id: 'inc-measured-slow',
        createdAt: new Date(now - 200 * 1000),
        acceptedAt: new Date(now - 80 * 1000), // 120s > 60s target => BREACH
      },
      {
        _id: 'inc-unmeasured',
        // Missing firstResponseSeconds / acceptedAt => must NOT fabricate fake 35s pass!
      },
    ],
    policySettings: { slaP1DispatchSeconds: 60, slaKycHours: 24, slaEscrowHours: 12 },
    nowMs: now,
  });
  assert.equal(sla.metrics.p1Dispatch.compliancePct, 0);
});

test('Nhóm 61 P0-A5: decisionIntelligenceService uses real Haversine distance instead of hardcoded 1.3km', async () => {
  const origIncFind = RescueIncident.find;
  const origUserFind = User.find;
  try {
    RescueIncident.find = () => ({
      sort: () => ({
        limit: () => ({
          lean: async () => [
            {
              _id: 'inc-haversine-1',
              victimId: 'victim-1',
              status: 'DISPATCHING_R1',
              incidentType: 'SOS_EMERGENCY',
              severityLevel: 'P1_CRITICAL',
              exactLat: 10.7769,
              exactLng: 106.7009,
              ambushRisk: { score: 10, level: 'LOW', xaiTopDrivers: [] },
              createdAt: new Date(),
            },
          ],
        }),
      }),
    });

    let userFindCall = 0;
    User.find = () => {
      userFindCall += 1;
      if (userFindCall === 1) {
        return {
          limit: () => ({
            lean: async () => [
              {
                _id: 'hero-near',
                fullName: 'Hiệp sĩ Gần',
                isKycVerified: true,
                professionCategory: 'MEDICAL_NURSE',
                lastKnownLocation: { lat: 10.7800, lng: 106.7009 }, // ~0.34 km
              },
              {
                _id: 'hero-far',
                fullName: 'Hiệp sĩ Xa',
                isKycVerified: true,
                professionCategory: 'MEDICAL_NURSE',
                lastKnownLocation: { lat: 10.8200, lng: 106.7009 }, // ~4.79 km
              },
            ],
          }),
        };
      }
      return {
        lean: async () => [{ _id: 'victim-1', fullName: 'Nạn nhân 1' }],
      };
    };

    const res = await decisionIntelligenceService.getUnifiedDecisionQueue({ type: 'SOS_DISPATCH' });
    const queue = Array.isArray(res) ? res : res.items;
    assert.equal(queue.length, 1);
    const candidates = queue[0].aiAssessment.topHeroCandidates;
    assert.ok(candidates.length >= 2);
    const near = candidates.find((c) => c.id === 'hero-near');
    const far = candidates.find((c) => c.id === 'hero-far');
    assert.ok(near && far);
    assert.ok(near.distanceKm < 0.6, `Expected near < 0.6km, got ${near.distanceKm}`);
    assert.ok(far.distanceKm > 4.0, `Expected far > 4.0km, got ${far.distanceKm}`);
    assert.notEqual(near.distanceKm, 1.3);
    assert.notEqual(far.distanceKm, 1.3);
  } finally {
    RescueIncident.find = origIncFind;
    User.find = origUserFind;
  }
});

test('Nhóm 61 P0-A6: distributedLock Lua compare-and-del prevents stale Owner A from deleting Owner B lock', async () => {
  const store = new Map();
  const mockRedis = {
    async set(key, val, nx) {
      if (nx === 'NX' && store.has(key)) return null;
      store.set(key, val);
      return 'OK';
    },
    async eval(_lua, _numKeys, key, expectedToken) {
      if (store.get(key) === expectedToken) {
        store.delete(key);
        return 1;
      }
      return 0;
    },
  };

  const lockA = await distributedLock.acquireLockWithToken('lock:test', 5000, mockRedis);
  assert.equal(lockA.acquired, true);
  assert.ok(lockA.token);

  // Simulate lockA TTL expired in Redis and Owner B acquires the lock
  store.delete('lock:test');
  const lockB = await distributedLock.acquireLockWithToken('lock:test', 5000, mockRedis);
  assert.equal(lockB.acquired, true);
  assert.notEqual(lockA.token, lockB.token);

  // Stale Owner A tries to release -> MUST NOT delete Owner B's lock!
  const deletedByA = await distributedLock.releaseLockWithToken('lock:test', lockA.token, mockRedis);
  assert.equal(deletedByA, false);
  assert.equal(store.get('lock:test'), lockB.token);

  // Owner B releases cleanly
  const deletedByB = await distributedLock.releaseLockWithToken('lock:test', lockB.token, mockRedis);
  assert.equal(deletedByB, true);
  assert.equal(store.has('lock:test'), false);
});

test('Nhóm 61 P0-A6: dispatchWorker & deadmanWorker enforce atomic CAS findOneAndUpdate on state transitions', () => {
  const dispatchSrc = fs.readFileSync(path.join(REPO_ROOT, 'backend/src/workers/dispatchWorker.js'), 'utf8');
  const deadmanSrc = fs.readFileSync(path.join(REPO_ROOT, 'backend/src/workers/deadmanWorker.js'), 'utf8');
  assert.match(dispatchSrc, /RescueIncident\.findOneAndUpdate\(\s*ring1CasFilter/);
  assert.match(dispatchSrc, /status:\s*'DISPATCHING_R2',\s*\n\s*assignedVolunteerId:\s*null/);
  assert.match(deadmanSrc, /User\.findOneAndUpdate\(/);
  assert.match(deadmanSrc, /releaseLockWithToken/);
});

test('Nhóm 61 P1-A8 & P0-A4: quietHours midnight-wrap, user timezoneOffsetMinutes & deadmanStage reset on check-in', () => {
  // 22:00 VN on 2026-12-08 == 15:00 UTC on 2026-12-08
  const inputUtc = new Date('2026-12-08T15:00:00.000Z');
  const deferred = checkinPolicy.deferOutOfQuietHours(inputUtc, '20:00', '23:45', 30);
  // 23:45 + 30m = 00:15 VN next day (2026-12-09 00:15 VN == 2026-12-08T17:15:00.000Z)
  assert.ok(deferred.getTime() > inputUtc.getTime(), 'Deferred time must strictly advance forward, never wrap backwards');
  assert.equal(deferred.toISOString(), '2026-12-08T17:15:00.000Z');

  // Timezone offset for SOLO_TRAVELER in UTC+0 (London): 02:00 UTC is in quietHours 23:00-06:30 UTC+0,
  // whereas in UTC+7 it would be 09:00 VN (not quiet hours)
  const londonUser = {
    personaType: 'SOLO_TRAVELER',
    timezoneOffsetMinutes: 0,
    quietHoursStart: '23:00',
    quietHoursEnd: '06:30',
    nextDeadline: new Date('2026-12-08T00:00:00.000Z'),
  };
  const evalLondon = checkinPolicy.evaluateCheckinEscalation(londonUser, new Date('2026-12-08T02:00:00.000Z'));
  assert.equal(evalLondon.stage, 'QUIET_DEFERRED');

  // applyActiveProofToUserDoc resets deadmanStage = 0
  const mockUserDoc = {
    personaType: 'SINGLE_YOUTH',
    deadmanStage: 2,
    deadmanEscalationTriggeredAt: new Date(),
  };
  checkinPolicy.applyActiveProofToUserDoc(mockUserDoc, new Date('2026-12-08T10:00:00.000Z'));
  assert.equal(mockUserDoc.deadmanStage, 0);
  assert.equal(mockUserDoc.deadmanEscalationTriggeredAt, null);
});

test('Nhóm 61 P0-A4: duressWorker uses BullMQ v5 pattern and respects quietHours/PAUSED/DISABLED', async () => {
  const duressSrc = fs.readFileSync(path.join(REPO_ROOT, 'backend/src/workers/duressWorker.js'), 'utf8');
  assert.doesNotMatch(duressSrc, /repeat:\s*\{\s*cron:/);
  assert.match(duressSrc, /repeat:\s*\{\s*pattern:/);

  const origFind = User.find;
  try {
    // 23:30 VN == 16:30 UTC -> inside quiet hours 23:00-06:00 -> must skip!
    const nowInQuiet = new Date('2026-12-08T16:30:00.000Z');
    User.find = async () => [
      {
        _id: 'u-quiet',
        isActive: true,
        checkinEnabled: true,
        quietHoursStart: '23:00',
        quietHoursEnd: '06:00',
        nextDeadline: new Date(nowInQuiet.getTime() - 120 * 60 * 1000),
      },
      {
        _id: 'u-paused',
        isActive: true,
        checkinEnabled: true,
        checkinPausedUntil: new Date(nowInQuiet.getTime() + 3600 * 1000),
        nextDeadline: new Date(nowInQuiet.getTime() - 120 * 60 * 1000),
      },
    ];
    const processed = await duressWorker.monitorCheckinsJob(nowInQuiet);
    assert.equal(processed, 0);
  } finally {
    User.find = origFind;
  }
});

test('Nhóm 61 P1-A8: checkAndSendDailyMedicationReminders catches 2-min drifted schedule slot and deduplicates', async () => {
  const origFind = User.find;
  const origSend = telegramBotService.sendSmartNotification;
  let calls = 0;
  try {
    const fakeUser = {
      _id: 'u-med-1',
      fullName: 'Bác An',
      telegramChatId: '123456789',
      timezoneOffsetMinutes: 420,
      dailyMedications: [{ id: 'med-1', name: 'Amlodipine', dosage: '5mg', times: ['08:00'], takenDates: [] }],
      lastTelegramMedReminderKeys: [],
      async save() {},
    };
    User.find = () => ({ select: async () => [fakeUser] });
    telegramBotService.sendSmartNotification = async () => {
      calls += 1;
      return { ok: true };
    };

    // 08:02 VN == 01:02 UTC (2 minutes after 08:00 slot -> timer drifted past 08:00!)
    const driftedNow = new Date('2026-12-08T01:02:00.000Z');
    const sent1 = await deadmanWorker.checkAndSendDailyMedicationReminders(driftedNow);
    const sent2 = await deadmanWorker.checkAndSendDailyMedicationReminders(driftedNow);
    assert.equal(sent1, 1);
    assert.equal(sent2, 0, 'Duplicate send in same 3-minute window must be suppressed');
    assert.equal(calls, 1);
  } finally {
    User.find = origFind;
    telegramBotService.sendSmartNotification = origSend;
  }
});
