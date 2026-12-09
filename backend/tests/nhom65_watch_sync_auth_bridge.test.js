/**
 * Nhóm 65 — Galaxy Watch 5 <-> Phone <-> Azure Auth & Vitals Sync Tests
 * Covers:
 *  1. POST /api/watch/pair/request-code returns claimSecret; GET /pair/discover hides claimSecret & codeHint.
 *  2. GET /api/watch/pair/status/:deviceId enforces single-use X-Watch-Claim-Secret (never leaks watchAuthToken without it).
 *  3. GET /api/watch/pair/my-watch returns ONLY caller's own watch without exposing watchAuthToken/hash.
 *  4. POST /api/watch/pair/rotate-token enforces ownership (403 for other user), invalidates old X-Watch-Token, activates new one.
 *  5. POST /api/watch/vitals preserves extended health metrics (skinTempC, pressureHpa, hrvRmssdMs, stressScore, irregularRhythmSuspected).
 *  6. GET /api/watch/commands/:deviceId?mode=peek&ackIds=<messageId> drains acknowledged command cleanly.
 *  7. POST /api/watch/packet rejects WATCH_AUTH_TOKEN_SYNC / WATCH_AUTH_REFRESH_REQ (local BT bridge only).
 *  8. RescueIncident allows maxResponders=0 for covert/Duress SOS and still rejects -1 / 5.
 */
const { test } = require('node:test');
const assert = require('node:assert/strict');
const http = require('http');
const express = require('express');
const jwt = require('jsonwebtoken');

const { getJwtSecret } = require('../src/config/securityEnv');
const User = require('../src/models/User');
const RescueIncident = require('../src/models/RescueIncident');
const watchRoutes = require('../src/routes/watchRoutes');
const { activePairedDevices, pairingCodes } = require('../src/sockets/watchSocket');

function makeChain(val) {
  const obj = {
    select() { return obj; },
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

function reqJson(port, method, urlPath, body = null, headers = {}) {
  return new Promise((resolve, reject) => {
    const payload = body !== null && body !== undefined ? JSON.stringify(body) : null;
    const req = http.request(
      {
        hostname: '127.0.0.1',
        port,
        path: urlPath,
        method,
        headers: {
          ...(payload ? { 'Content-Type': 'application/json', 'Content-Length': Buffer.byteLength(payload) } : {}),
          ...headers,
        },
      },
      (res) => {
        let raw = '';
        res.on('data', (c) => (raw += c));
        res.on('end', () => {
          let parsed = null;
          try { parsed = JSON.parse(raw); } catch (_) {}
          resolve({ status: res.statusCode, body: parsed, raw });
        });
      },
    );
    req.on('error', reject);
    if (payload) req.write(payload);
    req.end();
  });
}

test('Nhóm 65: Watch Cloud-only claimSecret single-use delivery, my-watch, rotate-token, extended vitals & command ACK', async () => {
  const secret = getJwtSecret();
  const app = express();
  app.use(express.json());
  app.use('/api/watch', watchRoutes);
  const { server, port } = await startApp(app);

  const origFindById = User.findById;
  const devId = 'watch_r900_nhom65_test';
  const ownerId = 'u_owner_nhom65';
  const otherId = 'u_other_nhom65';

  try {
    User.findById = (id) => makeChain({
      _id: String(id),
      role: 'user',
      tokenVersion: 0,
      isActive: true,
      fullName: 'SafeSolo Owner',
      phoneNumber: '0909888777',
    });

    const ownerJwt = jwt.sign({ id: ownerId, role: 'user', tv: 0 }, secret, { expiresIn: '1h' });
    const otherJwt = jwt.sign({ id: otherId, role: 'user', tv: 0 }, secret, { expiresIn: '1h' });

    // 1. Watch requests pairing code -> gets claimSecret; discover does NOT expose claimSecret or codeHint
    const rReq = await reqJson(port, 'POST', '/api/watch/pair/request-code', {
      deviceId: devId,
      deviceModel: 'Samsung Galaxy Watch 5 (SM-R900)',
    });
    assert.equal(rReq.status, 200);
    assert.ok(typeof rReq.body.code === 'string' && rReq.body.code.length === 6);
    assert.ok(typeof rReq.body.claimSecret === 'string' && rReq.body.claimSecret.length >= 32);

    const rDisc = await reqJson(port, 'GET', '/api/watch/pair/discover');
    assert.equal(rDisc.status, 200);
    const discItem = (rDisc.body.devices || []).find((d) => d.deviceId === devId);
    assert.ok(discItem, 'discover should list pending device');
    assert.equal(discItem.claimSecret, undefined);
    assert.equal(discItem.claimSecretHash, undefined);
    assert.equal(discItem.codeHint, undefined);

    // 2. Owner verifies 6-digit code over Cloud
    const rVerify = await reqJson(
      port,
      'POST',
      '/api/watch/pair/verify-code',
      { code: rReq.body.code, userId: ownerId },
      { Authorization: `Bearer ${ownerJwt}` },
    );
    assert.equal(rVerify.status, 200);
    const token1 = rVerify.body.watchAuthToken;
    assert.ok(typeof token1 === 'string' && token1.length >= 32);

    // 3a. Unauthenticated /pair/status without claimSecret MUST NOT leak watchAuthToken or userPhone
    const rStatusNoSecret = await reqJson(port, 'GET', `/api/watch/pair/status/${devId}`);
    assert.equal(rStatusNoSecret.status, 200);
    assert.equal(rStatusNoSecret.body.paired, true);
    assert.equal(rStatusNoSecret.body.watchAuthToken, undefined);
    assert.equal(rStatusNoSecret.body.userPhone, undefined);

    // 3b. Wrong claimSecret MUST NOT leak watchAuthToken
    const rStatusWrong = await reqJson(
      port,
      'GET',
      `/api/watch/pair/status/${devId}`,
      null,
      { 'X-Watch-Claim-Secret': 'wrong_secret_value_12345' },
    );
    assert.equal(rStatusWrong.status, 200);
    assert.equal(rStatusWrong.body.watchAuthToken, undefined);

    // 3c. Valid claimSecret returns watchAuthToken ONCE
    const rStatusClaim1 = await reqJson(
      port,
      'GET',
      `/api/watch/pair/status/${devId}`,
      null,
      { 'X-Watch-Claim-Secret': rReq.body.claimSecret },
    );
    assert.equal(rStatusClaim1.status, 200);
    assert.equal(rStatusClaim1.body.watchAuthToken, token1);
    assert.equal(rStatusClaim1.body.userId, ownerId);

    // 3d. Reusing the same claimSecret a second time MUST NOT return watchAuthToken again
    const rStatusClaim2 = await reqJson(
      port,
      'GET',
      `/api/watch/pair/status/${devId}`,
      null,
      { 'X-Watch-Claim-Secret': rReq.body.claimSecret },
    );
    assert.equal(rStatusClaim2.status, 200);
    assert.equal(rStatusClaim2.body.watchAuthToken, undefined);

    // 4. GET /pair/my-watch enforces auth and isolates by owner
    const rMyUnauth = await reqJson(port, 'GET', '/api/watch/pair/my-watch');
    assert.equal(rMyUnauth.status, 401);

    const rMyOwner = await reqJson(
      port,
      'GET',
      '/api/watch/pair/my-watch',
      null,
      { Authorization: `Bearer ${ownerJwt}` },
    );
    assert.equal(rMyOwner.status, 200);
    assert.equal(rMyOwner.body.paired, true);
    assert.equal(rMyOwner.body.device.deviceId, devId);
    assert.equal(rMyOwner.body.device.hasTokenHash, true);
    assert.equal(rMyOwner.body.device.watchAuthToken, undefined);
    assert.equal(rMyOwner.body.device.watchAuthTokenHash, undefined);

    const rMyOther = await reqJson(
      port,
      'GET',
      '/api/watch/pair/my-watch',
      null,
      { Authorization: `Bearer ${otherJwt}` },
    );
    assert.equal(rMyOther.status, 200);
    assert.equal(rMyOther.body.paired, false);
    assert.equal(rMyOther.body.device, null);

    // 5. POST /pair/rotate-token enforces ownership (403 for other user), invalidates token1, enables token2
    const rRotForbidden = await reqJson(
      port,
      'POST',
      '/api/watch/pair/rotate-token',
      { deviceId: devId },
      { Authorization: `Bearer ${otherJwt}` },
    );
    assert.equal(rRotForbidden.status, 403);

    const rRotOk = await reqJson(
      port,
      'POST',
      '/api/watch/pair/rotate-token',
      { deviceId: devId },
      { Authorization: `Bearer ${ownerJwt}` },
    );
    assert.equal(rRotOk.status, 200);
    const token2 = rRotOk.body.watchAuthToken;
    assert.ok(typeof token2 === 'string' && token2.length >= 32 && token2 !== token1);

    // Old token1 is now rejected (401)
    const rOldTok = await reqJson(
      port,
      'POST',
      '/api/watch/vitals',
      { deviceId: devId, heartRate: 75, battery: 90 },
      { 'X-Watch-Token': token1 },
    );
    assert.equal(rOldTok.status, 401);

    // New token2 succeeds and persists extended health metrics
    const rNewVitals = await reqJson(
      port,
      'POST',
      '/api/watch/vitals',
      {
        deviceId: devId,
        heartRate: 76,
        spO2: 98,
        battery: 88,
        steps: 2345,
        isOffWrist: false,
        skinTempC: 36.4,
        pressureHpa: 1011.2,
        altitudeMeters: 14.5,
        hrvRmssdMs: 42.5,
        hrvSdnnMs: 55.0,
        stressScore: 28,
        irregularRhythmSuspected: false,
      },
      { 'X-Watch-Token': token2 },
    );
    assert.equal(rNewVitals.status, 200);

    const rGetVitals = await reqJson(
      port,
      'GET',
      `/api/watch/vitals/${devId}`,
      null,
      { Authorization: `Bearer ${ownerJwt}` },
    );
    assert.equal(rGetVitals.status, 200);
    assert.equal(rGetVitals.body.vitals.heartRate, 76);
    assert.equal(rGetVitals.body.vitals.spO2, 98);
    assert.equal(rGetVitals.body.vitals.battery, 88);
    assert.equal(rGetVitals.body.vitals.steps, 2345);
    assert.equal(rGetVitals.body.vitals.skinTempC, 36.4);
    assert.equal(rGetVitals.body.vitals.pressureHpa, 1011.2);
    assert.equal(rGetVitals.body.vitals.hrvRmssdMs, 42.5);
    assert.equal(rGetVitals.body.vitals.stressScore, 28);

    // 6. Command queue peek + ackIds by messageId
    const cmdMessageId = 'msg_find_watch_nhom65';
    const rSendCmd = await reqJson(
      port,
      'POST',
      '/api/watch/packet',
      {
        messageId: cmdMessageId,
        sender: 'phone',
        type: 'command',
        action: 'FIND_WATCH_PING',
        payload: { deviceId: devId, userId: ownerId },
      },
      { Authorization: `Bearer ${ownerJwt}` },
    );
    assert.equal(rSendCmd.status, 200);

    const rPeek1 = await reqJson(
      port,
      'GET',
      `/api/watch/commands/${devId}?target=watch&mode=peek`,
      null,
      { 'X-Watch-Token': token2 },
    );
    assert.equal(rPeek1.status, 200);
    assert.ok(rPeek1.body.commands.some((c) => c.messageId === cmdMessageId));

    const rAck = await reqJson(
      port,
      'GET',
      `/api/watch/commands/${devId}?target=watch&mode=peek&ackIds=${encodeURIComponent(cmdMessageId)}`,
      null,
      { 'X-Watch-Token': token2 },
    );
    assert.equal(rAck.status, 200);
    assert.equal(rAck.body.commands.some((c) => c.messageId === cmdMessageId), false);

    // 7. WATCH_AUTH_TOKEN_SYNC must never be accepted over HTTP /packet
    const rBlockedSync = await reqJson(
      port,
      'POST',
      '/api/watch/packet',
      {
        messageId: 'msg_tok_forbidden',
        sender: 'phone',
        type: 'command',
        action: 'WATCH_AUTH_TOKEN_SYNC',
        payload: { deviceId: devId, watchAuthToken: 'should_never_go_http' },
      },
      { Authorization: `Bearer ${ownerJwt}` },
    );
    assert.equal(rBlockedSync.status, 400);
    assert.equal(rBlockedSync.body.code, 'LOCAL_BRIDGE_ACTION_ONLY');
  } finally {
    User.findById = origFindById;
    activePairedDevices.delete(devId);
    for (const [k, v] of pairingCodes.entries()) {
      if (v.deviceId === devId) pairingCodes.delete(k);
    }
    server.close();
  }
});

test('Nhóm 65: RescueIncident accepts maxResponders=0 for covert/Duress SOS and rejects out-of-range values', () => {
  const silentInc = new RescueIncident({
    victimId: 'u_duress_test',
    incidentType: 'DURESS_SILENT_SOS',
    maxResponders: 0,
    location: { lat: 10.76, lng: 106.66 },
  });
  const errZero = silentInc.validateSync();
  assert.equal(errZero?.errors?.maxResponders, undefined, 'maxResponders=0 must pass validation');

  const negInc = new RescueIncident({
    victimId: 'u_duress_test',
    incidentType: 'SOS',
    maxResponders: -1,
    location: { lat: 10.76, lng: 106.66 },
  });
  assert.ok(negInc.validateSync()?.errors?.maxResponders, 'maxResponders=-1 must fail validation');

  const overInc = new RescueIncident({
    victimId: 'u_duress_test',
    incidentType: 'SOS',
    maxResponders: 5,
    location: { lat: 10.76, lng: 106.66 },
  });
  assert.ok(overInc.validateSync()?.errors?.maxResponders, 'maxResponders=5 must fail validation');
});
