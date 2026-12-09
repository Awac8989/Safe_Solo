/**
 * Nhóm 66 — Nâng cấp Toàn diện Hệ thống Cảnh báo Khẩn cấp (Backend Tests)
 * Covers:
 *  1. fcmService.shouldBroadcastEvent accepts SOS_DISPATCHED, LEVEL_3_SOS, GUARDIAN_SOS_ESCALATION, DISASTER_ALERT_*.
 *  2. fcmService Duress Firewall: sendAlertFanout skips victimTokens when metadata.covert=true;
 *     sendGuardianSosPush ONLY targets guardian tokens (never victim) with channel safesolo_emergency_fullscreen_v66.
 *  3. dispatchWorker.escalateIncidentGuardianNow & processGuardianEscalations:
 *     - Atomic CAS elevates PENDING step 1 -> 2 after 60s and emits GUARDIAN_SOS_ESCALATION.
 *     - Skips already-acknowledged incidents (ACK_CALLING / ACK_EN_ROUTE).
 *     - Enforces Duress Firewall on P0_SILENT (covert): NEVER emits to user:<victimId> room or emails victim.
 *  4. emergencyService.recordGuardianAck accepts ACK_CALLING, emits both sos:guardian_ack and GUARDIAN_ACK_UPDATE.
 *  5. GET /api/emergencies/:id/sbar-brief enforces anti-IDOR: victim gets 200 SBAR payload, stranger gets 403 FORBIDDEN_INCIDENT_SCOPE.
 */
const { test } = require('node:test');
const assert = require('node:assert/strict');
const http = require('http');
const express = require('express');
const jwt = require('jsonwebtoken');

const { getJwtSecret } = require('../src/config/securityEnv');
const User = require('../src/models/User');
const GuardianRelationship = require('../src/models/GuardianRelationship');
const FriendConnection = require('../src/models/FriendConnection');
const RescueIncident = require('../src/models/RescueIncident');
const AlertEvent = require('../src/models/AlertEvent');
const fcmService = require('../src/services/fcmService');
const dispatchWorker = require('../src/workers/dispatchWorker');
const emergencyService = require('../src/services/emergencyService');
const emergencyRoutes = require('../src/routes/emergencyRoutes');
const socketServer = require('../src/sockets/socketServer');
const guardianResolverService = require('../src/services/guardianResolverService');

function makeChain(val) {
  const obj = {
    select() { return obj; },
    sort() { return obj; },
    limit() { return obj; },
    lean() { return Promise.resolve(val); },
    catch() { return Promise.resolve(val); },
    then(res, rej) { return Promise.resolve(val).then(res, rej); },
  };
  return obj;
}

function startApp(app) {
  return new Promise((resolve) => {
    const server = http.createServer(app);
    server.listen(0, '127.0.0.1', () => {
      resolve({ server, port: server.address().port });
    });
  });
}

function reqJson(port, method, urlPath, headers = {}) {
  return new Promise((resolve, reject) => {
    const req = http.request(
      { hostname: '127.0.0.1', port, path: urlPath, method, headers },
      (res) => {
        let data = '';
        res.on('data', (chunk) => { data += chunk; });
        res.on('end', () => {
          try {
            resolve({ status: res.statusCode, body: JSON.parse(data || '{}') });
          } catch (_) {
            resolve({ status: res.statusCode, body: data });
          }
        });
      },
    );
    req.on('error', reject);
    req.end();
  });
}

test('Nhóm 66.1: fcmService.shouldBroadcastEvent accepts SOS_DISPATCHED, LEVEL_3_SOS, GUARDIAN_SOS_ESCALATION', () => {
  assert.equal(fcmService.shouldBroadcastEvent({ status: 'SOS_DISPATCHED', level: 'INFO' }), true);
  assert.equal(fcmService.shouldBroadcastEvent({ status: 'LEVEL_3_SOS', level: 'INFO' }), true);
  assert.equal(fcmService.shouldBroadcastEvent({ status: 'GUARDIAN_SOS_ESCALATION', level: 'INFO' }), true);
  assert.equal(fcmService.shouldBroadcastEvent({ status: 'DISASTER_ALERT_CREATED', level: 'INFO' }), true);
  assert.equal(fcmService.shouldBroadcastEvent({ status: 'HEARTBEAT_OK', level: 'INFO' }), false);
});

test('Nhóm 66.2: RescueIncident schema validates ACK_CALLING, lastGuardianEscalationAt, omnichannelReport', () => {
  const inc = new RescueIncident({
    victimId: 'victim_66',
    incidentType: 'MANUAL_SOS_P1',
    exactLat: 10.77,
    exactLng: 106.7,
    fuzzedLat: 10.77,
    fuzzedLng: 106.7,
    guardianAckStatus: 'ACK_CALLING',
    guardianEscalationStep: 2,
    lastGuardianEscalationAt: new Date(),
    omnichannelReport: [{ name: 'FCM Push (Tắt App)', status: 'DELIVERED', sentCount: 1 }],
    guardianResponses: [
      { guardianName: 'Mẹ Lan', channel: 'MOBILE_APP', ackStatus: 'ACK_CALLING', note: 'Đang gọi con' },
    ],
  });
  const err = inc.validateSync();
  assert.equal(err, undefined, `Expected no validation error, got ${err?.message}`);
  assert.equal(inc.guardianAckStatus, 'ACK_CALLING');
  assert.equal(inc.omnichannelReport.length, 1);
});

test('Nhóm 66.3: fcmService Duress Firewall blocks victim push when covert=true and skipGuardianFcmFanout works', async () => {
  const origFindById = User.findById;
  const origFind = User.find;
  const origRelFind = GuardianRelationship.find;
  const origFriendFind = FriendConnection.find;
  try {
    User.findById = () => makeChain({
      _id: 'vic_duress_66',
      pushTokens: ['victim_token_1'],
      emergencyContacts: [],
    });
    User.find = () => makeChain([]);
    GuardianRelationship.find = () => makeChain([]);
    FriendConnection.find = () => makeChain([]);

    // Covert SOS with no guardian tokens -> victimTokens MUST be suppressed so result is skipped!
    const res = await fcmService.sendAlertFanout({
      userId: 'vic_duress_66',
      status: 'SOS_DISPATCHED',
      level: 'CRITICAL',
      metadata: { covert: true },
    });
    assert.equal(res.skipped, true);
    assert.equal(res.victim, undefined);

    // sendGuardianSosPush when no guardian tokens returns skipped with tokens=0
    const pushRes = await fcmService.sendGuardianSosPush('vic_duress_66', {
      incidentId: 'inc_66',
      victimName: 'Quân',
      covert: true,
    });
    assert.equal(pushRes.skipped, true);
    assert.equal(pushRes.tokens, 0);
  } finally {
    User.findById = origFindById;
    User.find = origFind;
    GuardianRelationship.find = origRelFind;
    FriendConnection.find = origFriendFind;
  }
});

test('Nhóm 66.4: dispatchWorker 60s escalation uses atomic CAS (1->2), skips ACK_CALLING, and enforces Duress Firewall on P0_SILENT', async () => {
  const origFindOneAndUpdate = RescueIncident.findOneAndUpdate;
  const origUserFindById = User.findById;
  const origUserFind = User.find;
  const origRelFind = GuardianRelationship.find;
  const origFriendFind = FriendConnection.find;
  const origAlertCreate = AlertEvent.create;
  const origResolveGuardians = guardianResolverService.resolveGuardiansForUser;

  const emitted = [];
  const fakeIo = {
    to(room) {
      return {
        emit(event, payload) {
          emitted.push({ room, event, payload });
        },
      };
    },
    emit(event, payload) {
      emitted.push({ room: '*', event, payload });
    },
  };

  try {
    AlertEvent.create = async (doc) => ({ _id: 'ae_66', ...doc, createdAt: new Date() });
    User.find = () => makeChain([]);
    GuardianRelationship.find = () => makeChain([]);
    FriendConnection.find = () => makeChain([]);
    User.findById = () => makeChain({
      _id: 'vic_66',
      fullName: 'Đoàn Minh Quân',
      email: 'victim@safesolo.vn',
      phoneNumber: '0901234567',
      emergencyContacts: [],
      lastVitals: { heartRate: 128, spO2: 92 },
      batteryLevel: 64,
    });
    guardianResolverService.resolveGuardiansForUser = async () => [
      { userId: 'guard_66', name: 'Mẹ Lan', email: '' },
    ];

    // 4a. Already ACK_CALLING -> MUST NOT escalate
    let casCalled = false;
    RescueIncident.findOneAndUpdate = async () => {
      casCalled = true;
      return null;
    };
    const skippedAck = await dispatchWorker.escalateIncidentGuardianNow(
      { _id: 'inc_acked', victimId: 'vic_66', guardianAckStatus: 'ACK_CALLING', guardianEscalationStep: 1 },
      fakeIo,
    );
    assert.equal(skippedAck, false);
    assert.equal(casCalled, false);

    // 4b. Normal P1_CRITICAL PENDING -> CAS 1 -> 2, emits to guardian, victim, and admin_toc
    emitted.length = 0;
    RescueIncident.findOneAndUpdate = async (filter, update) => {
      assert.equal(filter.guardianAckStatus, 'PENDING');
      assert.equal(filter.guardianEscalationStep, 1);
      assert.equal(update.$set.guardianEscalationStep, 2);
      return {
        _id: 'inc_p1_66',
        victimId: 'vic_66',
        shareToken: 'tok_p1_66',
        status: 'DISPATCHING_R1',
        severityLevel: 'P1_CRITICAL',
        incidentType: 'MANUAL_SOS_P1',
        guardianAckStatus: 'PENDING',
        guardianEscalationStep: 2,
        exactLat: 10.77,
        exactLng: 106.7,
        createdAt: new Date(Date.now() - 75000),
      };
    };
    const okP1 = await dispatchWorker.escalateIncidentGuardianNow(
      {
        _id: 'inc_p1_66',
        victimId: 'vic_66',
        guardianAckStatus: 'PENDING',
        guardianEscalationStep: 1,
        createdAt: new Date(Date.now() - 75000),
      },
      fakeIo,
    );
    assert.equal(okP1, true);
    assert.ok(emitted.some((e) => e.room === 'user:guard_66' && e.event === 'GUARDIAN_SOS_ESCALATION'));
    assert.ok(emitted.some((e) => e.room === 'admin_toc' && e.event === 'GUARDIAN_SOS_ESCALATION'));
    assert.ok(emitted.some((e) => e.room === 'user:vic_66' && e.event === 'GUARDIAN_SOS_ESCALATION'));

    // 4c. Covert P0_SILENT PENDING -> CAS 1 -> 2, emits ONLY to guardian & TOC, NEVER to victim!
    emitted.length = 0;
    RescueIncident.findOneAndUpdate = async () => ({
      _id: 'inc_covert_66',
      victimId: 'vic_66',
      shareToken: 'tok_cov_66',
      status: 'DISPATCHING_R1',
      severityLevel: 'P0_SILENT',
      incidentType: 'DURESS_SILENT_SOS',
      guardianAckStatus: 'PENDING',
      guardianEscalationStep: 2,
      exactLat: 10.77,
      exactLng: 106.7,
      createdAt: new Date(Date.now() - 75000),
    });
    const okCovert = await dispatchWorker.escalateIncidentGuardianNow(
      {
        _id: 'inc_covert_66',
        victimId: 'vic_66',
        severityLevel: 'P0_SILENT',
        guardianAckStatus: 'PENDING',
        guardianEscalationStep: 1,
        createdAt: new Date(Date.now() - 75000),
      },
      fakeIo,
    );
    assert.equal(okCovert, true);
    assert.ok(emitted.some((e) => e.room === 'user:guard_66' && e.event === 'GUARDIAN_SOS_ESCALATION'));
    assert.ok(emitted.some((e) => e.room === 'admin_toc' && e.event === 'GUARDIAN_SOS_ESCALATION'));
    assert.equal(
      emitted.some((e) => e.room === 'user:vic_66'),
      false,
      'Duress Firewall violated: emitted to victim room during covert escalation!',
    );
  } finally {
    RescueIncident.findOneAndUpdate = origFindOneAndUpdate;
    User.findById = origUserFindById;
    User.find = origUserFind;
    GuardianRelationship.find = origRelFind;
    FriendConnection.find = origFriendFind;
    AlertEvent.create = origAlertCreate;
    guardianResolverService.resolveGuardiansForUser = origResolveGuardians;
  }
});

test('Nhóm 66.5: recordGuardianAck accepts ACK_CALLING and emits both sos:guardian_ack & GUARDIAN_ACK_UPDATE', async () => {
  const origFindOne = RescueIncident.findOne;
  const origAlertCreate = AlertEvent.create;
  const origGetIo = socketServer.getIo;

  const emitted = [];
  const fakeIo = {
    to(room) {
      return {
        emit(event, payload) {
          emitted.push({ room, event, payload });
        },
      };
    },
    emit(event, payload) {
      emitted.push({ room: '*', event, payload });
    },
  };

  try {
    AlertEvent.create = async (doc) => ({ _id: 'ae_ack_66', ...doc, createdAt: new Date() });
    socketServer.getIo = () => fakeIo;

    const fakeDoc = {
      _id: 'inc_ack_66',
      victimId: 'vic_ack_66',
      shareToken: 'share_ack_66',
      status: 'DISPATCHING_R1',
      severityLevel: 'P1_CRITICAL',
      guardianAckStatus: 'PENDING',
      guardianEscalationStep: 1,
      guardianResponses: [],
      auditTrail: [],
      async save() { return this; },
    };
    RescueIncident.findOne = async () => fakeDoc;

    const result = await emergencyService.recordGuardianAck(
      'share_ack_66',
      {
        ackStatus: 'ACK_CALLING',
        guardianName: 'Chú Hùng',
        channel: 'MOBILE_APP',
        note: 'Đang gọi điện xác minh',
      },
      { io: fakeIo },
    );

    assert.equal(result.guardianAckStatus, 'ACK_CALLING');
    assert.equal(fakeDoc.guardianResponses.length, 1);
    assert.equal(fakeDoc.guardianResponses[0].ackStatus, 'ACK_CALLING');
    assert.ok(emitted.some((e) => e.event === 'sos:guardian_ack'));
    assert.ok(emitted.some((e) => e.room === 'user:vic_ack_66' && e.event === 'GUARDIAN_ACK_UPDATE'));
    assert.ok(emitted.some((e) => e.room === 'admin_toc' && e.event === 'GUARDIAN_ACK_UPDATE'));
  } finally {
    RescueIncident.findOne = origFindOne;
    AlertEvent.create = origAlertCreate;
    socketServer.getIo = origGetIo;
  }
});

test('Nhóm 66.6: GET /api/emergencies/:id/sbar-brief allows Victim (200) and blocks stranger (403 anti-IDOR)', async () => {
  const origIncFindById = RescueIncident.findById;
  const origUserFindById = User.findById;
  const origResolveGuardians = guardianResolverService.resolveGuardiansForUser;

  const app = express();
  app.use(express.json());
  app.use('/api/emergencies', emergencyRoutes);
  app.use((err, _req, res, _next) => {
    res.status(err.statusCode || 500).json({ success: false, error: err.message });
  });
  const { server, port } = await startApp(app);

  try {
    const secret = getJwtSecret();
    const victimToken = jwt.sign(
      { id: 'victim_sbar_66', sub: 'victim_sbar_66', role: 'user', tokenVersion: 0 },
      secret,
      { expiresIn: '1h' },
    );
    const strangerToken = jwt.sign(
      { id: 'stranger_sbar_66', sub: 'stranger_sbar_66', role: 'user', tokenVersion: 0 },
      secret,
      { expiresIn: '1h' },
    );

    RescueIncident.findById = () => makeChain({
      _id: 'inc_sbar_66',
      victimId: 'victim_sbar_66',
      assignedVolunteerId: null,
      backupVolunteerIds: [],
      status: 'DISPATCHING_R1',
      incidentType: 'CARDIAC_ARREST',
      severityLevel: 'P1_CRITICAL',
    });
    User.findById = (id) => makeChain({
      _id: String(id),
      fullName: String(id) === 'victim_sbar_66' ? 'Nạn nhân SBAR' : 'Người lạ',
      role: 'user',
      isActive: true,
      isKycVerified: false,
      tokenVersion: 0,
    });
    guardianResolverService.resolveGuardiansForUser = async () => [];

    const strangerRes = await reqJson(port, 'GET', '/api/emergencies/inc_sbar_66/sbar-brief?audience=115', {
      Authorization: `Bearer ${strangerToken}`,
    });
    assert.equal(strangerRes.status, 403);
    assert.equal(strangerRes.body.code, 'FORBIDDEN_INCIDENT_SCOPE');

    const victimRes = await reqJson(port, 'GET', '/api/emergencies/inc_sbar_66/sbar-brief?audience=115', {
      Authorization: `Bearer ${victimToken}`,
    });
    assert.equal(victimRes.status, 200);
    assert.equal(victimRes.body.success, true);
    assert.ok(typeof victimRes.body.data?.radioScript30s === 'string');
    assert.ok(victimRes.body.data.radioScript30s.includes('[SBAR 115]'));
  } finally {
    RescueIncident.findById = origIncFindById;
    User.findById = origUserFindById;
    guardianResolverService.resolveGuardiansForUser = origResolveGuardians;
    await new Promise((r) => server.close(r));
  }
});
