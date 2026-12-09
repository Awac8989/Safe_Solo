const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const HazardReport = require('../src/models/HazardReport');
const DisasterAlert = require('../src/models/DisasterAlert');
const LiveJourney = require('../src/models/LiveJourney');
const User = require('../src/models/User');
const hazardPolicy = require('../src/services/hazardPolicy');
const hazardService = require('../src/services/hazardService');
const socketServer = require('../src/sockets/socketServer');
const fcmService = require('../src/services/fcmService');

const REPO_ROOT = path.resolve(__dirname, '../..');

function makeChainable(items) {
  return {
    sort() { return this; },
    limit() { return this; },
    select() { return this; },
    lean() { return Promise.resolve(items); },
    then(resolve, reject) { return Promise.resolve(items).then(resolve, reject); },
  };
}

test('Nhóm 72-1 (Lớp 1): Creation Geofence rejects accuracy > 100m, GPS stale > 2m, and pin offset > 500m / 1000m', () => {
  const now = new Date('2026-12-09T07:00:00.000Z');
  const baseLat = 10.9715;
  const baseLng = 106.6864;

  // Missing reporterLocation -> 422
  const missing = hazardPolicy.validateCreationGeofence({
    pinLat: baseLat,
    pinLng: baseLng,
    category: 'DARK_ROAD',
    reporterLocation: null,
    now,
  });
  assert.equal(missing.ok, false);
  assert.equal(missing.statusCode, 422);
  assert.equal(missing.code, 'REPORTER_LOCATION_REQUIRED');

  // Accuracy 140m > 100m -> 422 GPS_ACCURACY_TOO_LOW
  const lowAcc = hazardPolicy.validateCreationGeofence({
    pinLat: baseLat,
    pinLng: baseLng,
    category: 'DARK_ROAD',
    reporterLocation: { lat: baseLat, lng: baseLng, accuracyMeters: 140, capturedAt: now.toISOString() },
    now,
  });
  assert.equal(lowAcc.ok, false);
  assert.equal(lowAcc.statusCode, 422);
  assert.equal(lowAcc.code, 'GPS_ACCURACY_TOO_LOW');

  // Captured 3 minutes ago (> 2 min) -> 422 GPS_LOCATION_STALE
  const stale = hazardPolicy.validateCreationGeofence({
    pinLat: baseLat,
    pinLng: baseLng,
    category: 'DARK_ROAD',
    reporterLocation: {
      lat: baseLat,
      lng: baseLng,
      accuracyMeters: 18,
      capturedAt: new Date(now.getTime() - 180 * 1000).toISOString(),
    },
    now,
  });
  assert.equal(stale.ok, false);
  assert.equal(stale.code, 'GPS_LOCATION_STALE');

  // Pin ~780m north (~0.007 deg lat): rejected for DARK_ROAD (max 500m), allowed for FLOODING (max 1000m)
  const pin780Lat = baseLat + 0.007;
  const darkFar = hazardPolicy.validateCreationGeofence({
    pinLat: pin780Lat,
    pinLng: baseLng,
    category: 'DARK_ROAD',
    reporterLocation: { lat: baseLat, lng: baseLng, accuracyMeters: 20, capturedAt: now.toISOString() },
    now,
  });
  assert.equal(darkFar.ok, false);
  assert.equal(darkFar.code, 'PIN_OUT_OF_GEOFENCE');

  const floodOk = hazardPolicy.validateCreationGeofence({
    pinLat: pin780Lat,
    pinLng: baseLng,
    category: 'FLOODING',
    reporterLocation: { lat: baseLat, lng: baseLng, accuracyMeters: 20, capturedAt: now.toISOString() },
    now,
  });
  assert.equal(floodOk.ok, true);

  // Pin ~1335m north (0.012 deg lat): rejected even for FLOODING (> 1000m)
  const floodTooFar = hazardPolicy.validateCreationGeofence({
    pinLat: baseLat + 0.012,
    pinLng: baseLng,
    category: 'FLOODING',
    reporterLocation: { lat: baseLat, lng: baseLng, accuracyMeters: 20, capturedAt: now.toISOString() },
    now,
  });
  assert.equal(floodTooFar.ok, false);
  assert.equal(floodTooFar.code, 'PIN_OUT_OF_GEOFENCE');
});

test('Nhóm 72-2 (Lớp 1): Deduplication merges duplicate hazard within 100m & 30m, increments confirmCount and extends expiresAt', async () => {
  const origFind = HazardReport.find;
  const origCount = HazardReport.countDocuments;
  const origCreate = HazardReport.create;
  const origUserFind = User.find;
  const origJourneyFind = LiveJourney.find;
  try {
    const now = new Date('2026-12-09T07:00:00.000Z');
    const origExp = new Date(now.getTime() + 4 * 3600 * 1000);
    let saved = false;
    let createCalled = false;

    const existingDoc = {
      _id: 'haz_dup_1',
      userId: 'u_first',
      title: 'Ngập sâu ngã tư',
      category: 'FLOODING',
      lat: 10.9715,
      lng: 106.6864,
      status: 'ACTIVE',
      confirmCount: 1,
      dedupMergeCount: 0,
      upvotedUserIds: ['u_first'],
      resolvedUserIds: [],
      createdAt: new Date(now.getTime() - 10 * 60 * 1000),
      expiresAt: origExp,
      async save() { saved = true; return this; },
      toObject() { return { ...this }; },
    };

    HazardReport.countDocuments = async () => 0;
    HazardReport.find = () => makeChainable([existingDoc]);
    HazardReport.create = async () => { createCalled = true; return existingDoc; };
    User.find = () => makeChainable([]);
    LiveJourney.find = () => makeChainable([]);

    // 45m away (~0.0004 deg lat) with same category FLOODING
    const res = await hazardService.createHazard(
      'u_second',
      {
        title: 'Ngập nước đoạn này',
        category: 'FLOODING',
        lat: 10.9719,
        lng: 106.6864,
        reporterLocation: { lat: 10.9719, lng: 106.6864, accuracyMeters: 15, capturedAt: now.toISOString() },
      },
      { now },
    );

    assert.equal(createCalled, false, 'Duplicate report must NOT create a new document');
    assert.equal(saved, true);
    assert.equal(res.deduplicated, true);
    assert.equal(res.mergedIntoId, 'haz_dup_1');
    assert.equal(existingDoc.confirmCount, 2);
    assert.equal(existingDoc.dedupMergeCount, 1);
    assert.ok(existingDoc.expiresAt.getTime() > origExp.getTime(), 'expiresAt must be extended on merge');
  } finally {
    HazardReport.find = origFind;
    HazardReport.countDocuments = origCount;
    HazardReport.create = origCreate;
    User.find = origUserFind;
    LiveJourney.find = origJourneyFind;
  }
});

test('Nhóm 72-3 (Lớp 2): listHazards requires lat/lng, clamps radiusMeters <= 5000m, filters expired & returns distanceMeters', async () => {
  const origFind = HazardReport.find;
  try {
    await assert.rejects(
      () => hazardService.listHazards({}),
      (err) => err.statusCode === 400 && err.code === 'LOCATION_REQUIRED',
    );

    const now = Date.now();
    const nearActive = {
      _id: 'h_near',
      title: 'Ngập gần',
      category: 'FLOODING',
      lat: 10.9740, // ~278m north of 10.9715
      lng: 106.6864,
      status: 'ACTIVE',
      expiresAt: new Date(now + 2 * 3600 * 1000),
      toObject() { return { ...this }; },
    };
    const expiredNear = {
      _id: 'h_expired',
      title: 'Đã hết hạn',
      category: 'FLOODING',
      lat: 10.9720,
      lng: 106.6864,
      status: 'ACTIVE',
      expiresAt: new Date(now - 60 * 1000),
      toObject() { return { ...this }; },
    };
    const farProvince = {
      _id: 'h_far',
      title: 'Tỉnh khác 8km',
      category: 'FLOODING',
      lat: 11.0450, // ~8.1km north (exceeds max cap 5000m even if caller asks for 20000m)
      lng: 106.6864,
      status: 'ACTIVE',
      expiresAt: new Date(now + 2 * 3600 * 1000),
      toObject() { return { ...this }; },
    };

    HazardReport.find = () => makeChainable([nearActive, expiredNear, farProvince]);

    const result = await hazardService.listHazards({
      lat: 10.9715,
      lng: 106.6864,
      radiusMeters: 20000, // must clamp to 5000m
    });

    assert.equal(result.length, 1);
    assert.equal(result[0].id, 'h_near');
    assert.ok(result[0].distanceMeters > 200 && result[0].distanceMeters < 350);
  } finally {
    HazardReport.find = origFind;
  }
});

test('Nhóm 72-4 (Lớp 2): dispatchHazardRealtime NEVER broadcasts globally, targets only nearby users & forward LiveJourney corridor', async () => {
  const origUserFind = User.find;
  const origJourneyFind = LiveJourney.find;
  const origGetIo = socketServer.getIo;
  const origSendPush = fcmService.sendHazardNearbyPush;

  // Verify source files contain zero global io.emit('community:hazard_created')
  const svcSrc = fs.readFileSync(path.join(REPO_ROOT, 'backend/src/services/hazardService.js'), 'utf8');
  const routeSrc = fs.readFileSync(path.join(REPO_ROOT, 'backend/src/routes/communityRoutes.js'), 'utf8');
  assert.doesNotMatch(svcSrc, /io\.emit\(\s*['"]community:hazard_created['"]/);
  assert.doesNotMatch(routeSrc, /io\.emit\(\s*['"]community:hazard_created['"]/);

  try {
    const now = new Date('2026-12-09T07:00:00.000Z');
    const freshTime = new Date(now.getTime() - 3 * 60 * 1000);
    const staleTime = new Date(now.getTime() - 25 * 60 * 1000);

    // Hazard at (10.9715, 106.6864), category FLOODING -> triggerRadiusMeters = 1500m
    const hazard = {
      _id: 'haz_target_1',
      title: 'Ngập sâu tuyến chính',
      category: 'FLOODING',
      severity: 'P1_CRITICAL',
      lat: 10.9715,
      lng: 106.6864,
      status: 'ACTIVE',
      expiresAt: new Date(now.getTime() + 4 * 3600 * 1000),
    };

    User.find = () => makeChainable([
      // 1. User 300m away, fresh GPS, alert radius 500m -> SHOULD RECEIVE
      { _id: 'u_near_ok', lastKnownLocation: { lat: 10.9742, lng: 106.6864, updatedAt: freshTime }, hazardAlertRadiusMeters: 500 },
      // 2. User 4km away -> MUST NOT RECEIVE
      { _id: 'u_far', lastKnownLocation: { lat: 11.0100, lng: 106.6864, updatedAt: freshTime }, hazardAlertRadiusMeters: 2000 },
      // 3. User 200m away, STALE GPS (> 15m) -> MUST NOT RECEIVE
      { _id: 'u_stale', lastKnownLocation: { lat: 10.9730, lng: 106.6864, updatedAt: staleTime }, hazardAlertRadiusMeters: 1000 },
      // 4. Reporter himself -> EXCLUDED
      { _id: 'u_reporter', lastKnownLocation: { lat: 10.9715, lng: 106.6864, updatedAt: freshTime }, hazardAlertRadiusMeters: 2000 },
    ]);

    LiveJourney.find = () => makeChainable([
      // 5. Journey heading NORTH from 800m south (10.9643) to 2km north (10.9900) -> hazard is directly ahead (~800m, crossTrack ~0m) -> SHOULD RECEIVE
      {
        userId: 'u_journey_ahead',
        currentLat: 10.9643,
        currentLng: 106.6864,
        destinationLat: 10.9900,
        destinationLng: 106.6864,
        lastPingAt: freshTime,
      },
      // 6. Journey heading SOUTH away from hazard (already passed it, along < 0) -> MUST NOT RECEIVE
      {
        userId: 'u_journey_behind',
        currentLat: 10.9643,
        currentLng: 106.6864,
        destinationLat: 10.9400,
        destinationLng: 106.6864,
        lastPingAt: freshTime,
      },
      // 7. Journey heading NORTH but 600m east (crossTrack > 300m) -> MUST NOT RECEIVE
      {
        userId: 'u_journey_offtrack',
        currentLat: 10.9643,
        currentLng: 106.6920,
        destinationLat: 10.9900,
        destinationLng: 106.6920,
        lastPingAt: freshTime,
      },
    ]);

    let globalEmitCount = 0;
    const emittedRooms = [];
    let pushUsers = [];
    const fakeIo = {
      emit() { globalEmitCount += 1; },
      to(room) {
        return {
          emit(event, payload) {
            emittedRooms.push({ room, event, payload });
          },
        };
      },
    };
    socketServer.getIo = () => fakeIo;
    // Note: hazardService imported destructured getIo at load time, so we verify return summary + corridor logic directly too
    fcmService.sendHazardNearbyPush = async (uids) => { pushUsers = uids; return { skipped: false }; };

    const summary = await hazardService.dispatchHazardRealtime(hazard, 'hazard:created', {
      excludeUserId: 'u_reporter',
      now,
    });

    assert.equal(globalEmitCount, 0, 'Global io.emit must NEVER be invoked');
    assert.ok(summary.deliveredUserIds.includes('u_near_ok'));
    assert.ok(summary.deliveredUserIds.includes('u_journey_ahead'));
    assert.ok(summary.journeyCorridorUserIds.includes('u_journey_ahead'));
    assert.ok(!summary.deliveredUserIds.includes('u_far'));
    assert.ok(!summary.deliveredUserIds.includes('u_stale'));
    assert.ok(!summary.deliveredUserIds.includes('u_reporter'));
    assert.ok(!summary.deliveredUserIds.includes('u_journey_behind'));
    assert.ok(!summary.deliveredUserIds.includes('u_journey_offtrack'));
    assert.deepEqual(new Set(pushUsers), new Set(['u_near_ok', 'u_journey_ahead']));
  } finally {
    User.find = origUserFind;
    LiveJourney.find = origJourneyFind;
    socketServer.getIo = origGetIo;
    fcmService.sendHazardNearbyPush = origSendPush;
  }
});

test('Nhóm 72-5 (Lớp 2 — DisasterAlert): NEVER auto-seeds mock alerts when DB is empty & filters strictly by alert.radiusMeters', async () => {
  const origFind = DisasterAlert.find;
  const origInsert = DisasterAlert.insertMany;
  try {
    let inserted = false;
    DisasterAlert.insertMany = async () => { inserted = true; return []; };
    DisasterAlert.find = () => makeChainable([]);

    const emptyRes = await hazardService.listActiveDisasterAlerts({ lat: 10.9715, lng: 106.6864 });
    assert.equal(inserted, false, 'Must NOT auto-seed mock Bao Loc / Q7 / Da Nang alerts');
    assert.equal(emptyRes.length, 0);

    // Without lat/lng -> empty (never leak distant province alerts)
    const noLoc = await hazardService.listActiveDisasterAlerts({});
    assert.equal(noLoc.length, 0);

    // With 2 alerts: one 600m away (radius 1500m -> keep), one 25km away (radius 1500m -> drop)
    DisasterAlert.find = () => makeChainable([
      { _id: 'da_near', title: 'Ngập gần', lat: 10.9770, lng: 106.6864, radiusMeters: 1500, status: 'ACTIVE' },
      { _id: 'da_far', title: 'Ngập Q7 xa 25km', lat: 10.7420, lng: 106.6840, radiusMeters: 1500, status: 'ACTIVE' },
    ]);
    const filtered = await hazardService.listActiveDisasterAlerts({ lat: 10.9715, lng: 106.6864 });
    assert.equal(filtered.length, 1);
    assert.equal(filtered[0]._id, 'da_near');
    assert.equal(filtered[0].isNearby, true);
  } finally {
    DisasterAlert.find = origFind;
    DisasterAlert.insertMany = origInsert;
  }
});

test('Nhóm 72-6 (Lớp 4): Crowd confirm extends TTL, resolve prevents duplicate votes per user & resolves at threshold, expireStaleHazards marks EXPIRED', async () => {
  const origFindById = HazardReport.findById;
  const origFind = HazardReport.find;
  const origUserFind = User.find;
  const origJourneyFind = LiveJourney.find;
  try {
    const now = new Date('2026-12-09T07:00:00.000Z');
    const initExp = new Date(now.getTime() + 4 * 3600 * 1000);
    const report = {
      _id: 'h_crowd_1',
      title: 'Cây đổ chắn đường',
      category: 'DARK_ROAD',
      lat: 10.9715,
      lng: 106.6864,
      status: 'ACTIVE',
      confirmCount: 1,
      resolvedCount: 0,
      upvotedUserIds: ['u_author'],
      resolvedUserIds: [],
      createdAt: now,
      expiresAt: initExp,
      async save() { return this; },
      toObject() { return { ...this }; },
    };

    HazardReport.findById = async () => report;
    User.find = () => makeChainable([]);
    LiveJourney.find = () => makeChainable([]);

    // Confirm "Vẫn còn nguy hiểm" from u_2 -> confirmCount=2 & expiresAt extended
    await hazardService.verifyHazard('h_crowd_1', 'u_2', 'STILL_ACTIVE', { now });
    assert.equal(report.confirmCount, 2);
    assert.ok(report.expiresAt.getTime() > initExp.getTime());

    // Same user u_3 clicks RESOLVE 3 times -> MUST count only ONCE (resolvedCount=1, still ACTIVE)
    await hazardService.verifyHazard('h_crowd_1', 'u_3', 'RESOLVE', { now });
    await hazardService.verifyHazard('h_crowd_1', 'u_3', 'RESOLVE', { now });
    await hazardService.verifyHazard('h_crowd_1', 'u_3', 'RESOLVE', { now });
    assert.equal(report.resolvedCount, 1);
    assert.equal(report.status, 'ACTIVE');

    // Two more distinct users resolve -> reaches threshold 3 -> RESOLVED
    await hazardService.verifyHazard('h_crowd_1', 'u_4', 'RESOLVE', { now });
    await hazardService.verifyHazard('h_crowd_1', 'u_5', 'RESOLVE', { now });
    assert.equal(report.resolvedCount, 3);
    assert.equal(report.status, 'RESOLVED');
    assert.ok(report.resolvedAt instanceof Date);

    // TTL Auto-Expiry
    const staleDoc = {
      _id: 'h_ttl_expired',
      category: 'FLOODING',
      lat: 10.9715,
      lng: 106.6864,
      status: 'ACTIVE',
      expiresAt: new Date(now.getTime() - 5000),
      async save() { return this; },
      toObject() { return { ...this }; },
    };
    HazardReport.find = () => makeChainable([staleDoc]);
    const expRes = await hazardService.expireStaleHazards(now);
    assert.equal(expRes.expiredCount, 1);
    assert.equal(staleDoc.status, 'EXPIRED');
  } finally {
    HazardReport.findById = origFindById;
    HazardReport.find = origFind;
    User.find = origUserFind;
    LiveJourney.find = origJourneyFind;
  }
});
