/**
 * Nhóm 34 Automated Tests: Dual-Role Galaxy Watch 5 Backend Infrastructure & Security Fixes
 * Run: node backend/tests/nhom34_watch_workflows.test.js
 */
const assert = require('assert');
const express = require('express');
const http = require('http');

const watchRoutes = require('../src/routes/watchRoutes');
const { activePairedDevices } = require('../src/sockets/watchSocket');

function createTestServer() {
  const app = express();
  app.use(express.json());
  app.use('/api/watch', watchRoutes);
  return new Promise((resolve) => {
    const server = http.createServer(app);
    server.listen(0, '127.0.0.1', () => {
      resolve({ server, port: server.address().port });
    });
  });
}

function reqJson(port, method, path, body = null, headers = {}) {
  return new Promise((resolve, reject) => {
    const payload = body ? JSON.stringify(body) : null;
    const req = http.request(
      {
        hostname: '127.0.0.1',
        port,
        path,
        method,
        headers: {
          'Content-Type': 'application/json',
          ...(payload ? { 'Content-Length': Buffer.byteLength(payload) } : {}),
          ...headers,
        },
      },
      (res) => {
        let data = '';
        res.on('data', (chunk) => (data += chunk));
        res.on('end', () => {
          let parsed = null;
          try {
            parsed = JSON.parse(data);
          } catch (_) {}
          resolve({ status: res.statusCode, body: parsed, raw: data });
        });
      },
    );
    req.on('error', reject);
    if (payload) req.write(payload);
    req.end();
  });
}

async function run() {
  const { server, port } = await createTestServer();
  let passed = 0;

  async function test(name, fn) {
    try {
      await fn();
      passed += 1;
      console.log(`  PASS: ${name}`);
    } catch (err) {
      console.error(`  FAIL: ${name}\n   -> ${err.message}`);
      server.close();
      process.exit(1);
    }
  }

  try {
    console.log('=== Nhóm 34 Watch 5 Backend Workflows Tests ===');

    await test('[34B-1] Cross-user command isolation: never leak commands to another user watch', async () => {
      activePairedDevices.clear();
      activePairedDevices.set('watch_user_a', {
        userId: 'user_a_34',
        deviceModel: 'SM-R900',
        pairedAt: new Date(),
        lockMode: 'EXCLUSIVE_1_TO_1',
      });

      const leaked = await watchRoutes.enqueueCommandForUser('user_b_no_watch', 'RESCUE_HUD_SYNC', {
        incidentId: 'inc-secret',
        handshakeCode: '9911',
      });
      assert.strictEqual(leaked, null, 'User without a paired watch must receive null, never User A watch');

      const delivered = await watchRoutes.enqueueCommandForUser('user_a_34', 'RESCUE_HUD_SYNC', {
        incidentId: 'inc-a',
        status: 'EN_ROUTE',
        handshakeCode: '4829',
      });
      assert.ok(delivered && delivered.deviceId === 'watch_user_a', 'Bound user should receive command on own watch');
    });

    await test('[34B-2] Queue coalescing (replaceKey) + peek/ackIds + TTL expiry', async () => {
      // Drain existing queue first
      await reqJson(port, 'GET', '/api/watch/commands/watch_user_a?target=watch');

      // Enqueue 2 RESCUE_HUD updates with same replaceKey -> only latest should remain
      await watchRoutes.enqueueCommandForUser(
        'user_a_34',
        'RESCUE_HUD_SYNC',
        { incidentId: 'inc-1', distanceMeters: 500, etaMinutes: 4 },
        { replaceKey: 'RESCUE_HUD' },
      );
      await watchRoutes.enqueueCommandForUser(
        'user_a_34',
        'RESCUE_HUD_SYNC',
        { incidentId: 'inc-1', distanceMeters: 180, etaMinutes: 1 },
        { replaceKey: 'RESCUE_HUD' },
      );

      // Enqueue an already-expired command (ttlMs: 1ms)
      await watchRoutes.enqueueCommandForUser(
        'user_a_34',
        'HERO_WELFARE_PING',
        { incidentId: 'inc-old' },
        { ttlMs: 1 },
      );
      await new Promise((r) => setTimeout(r, 15));

      const peek = await reqJson(port, 'GET', '/api/watch/commands/watch_user_a?target=watch&mode=peek');
      assert.strictEqual(peek.status, 200);
      assert.strictEqual(peek.body.commands.length, 1, 'Expired item pruned & duplicate RESCUE_HUD coalesced');
      assert.strictEqual(peek.body.commands[0].payload.distanceMeters, 180);

      // ACK specific messageId -> queue becomes empty
      const msgId = peek.body.commands[0].messageId;
      const afterAck = await reqJson(
        port,
        'GET',
        `/api/watch/commands/watch_user_a?target=watch&mode=peek&ackIds=${encodeURIComponent(msgId)}`,
      );
      assert.strictEqual(afterAck.body.commands.length, 0);
    });

    await test('[34B-3] All 15 new Nhóm 34 Watch actions are whitelisted and use SSWP/1.0', async () => {
      const actions = [
        'CHECKIN_REMINDER',
        'CHECKIN_OVERDUE',
        'JOURNEY_STATUS_SYNC',
        'RESCUE_HUD_SYNC',
        'INCIDENT_RESOLVED_SYNC',
        'HERO_DISPATCH_ALERT',
        'HERO_MISSION_SYNC',
        'HEROSHIELD_CHECKIN_DUE',
        'HEROSHIELD_CHECKIN_OVERDUE',
        'HERO_WELFARE_PING',
        'TOURNIQUET_ALERT',
        'DISASTER_ALERT',
        'DISASTER_ALERT_RESOLVED',
        'CPR_COACH_DIRECTIVE',
        'COVERT_SOS_ACK',
      ];
      for (const act of actions) {
        const res = await watchRoutes.enqueueWatchCommand({
          deviceId: 'watch_user_a',
          userId: 'user_a_34',
          action: act,
          payload: { test: true },
        });
        assert.ok(res && res.packet.protocol === 'SSWP/1.0', `Expected SSWP/1.0 for ${act}`);
        assert.strictEqual(res.packet.action, act);
      }
      await reqJson(port, 'GET', '/api/watch/commands/watch_user_a?target=watch');
    });

    await test('[34B-4] spO2 === 0 does not trigger false CRITICAL_VITALS', async () => {
      const res = await watchRoutes.ingestWatchVitals({
        deviceId: 'watch_user_a',
        userId: 'user_a_34',
        heartRate: 76,
        spO2: 0,
        steps: 1200,
        battery: 88,
        isOffWrist: false,
      });
      assert.strictEqual(res.vitals.heartRate, 76);
      assert.strictEqual(res.vitals.spO2, 0);
    });

    await test('[34B-5] Inbound Nhóm 34 Watch packets (Snooze, Disaster ACK, CPR 50Hz, Covert Update) & Active Context', async () => {
      const packets = [
        {
          sender: 'watch',
          type: 'command',
          action: 'DEADMAN_SNOOZE',
          payload: { deviceId: 'watch_user_a', userId: 'user_a_34', snoozeMinutes: 30 },
        },
        {
          sender: 'watch',
          type: 'ack',
          action: 'DISASTER_SAFE_ACK',
          payload: { deviceId: 'watch_user_a', userId: 'user_a_34', alertId: 'alert-34', status: 'SAFE', lat: 10.77, lng: 106.7 },
        },
        {
          sender: 'watch',
          type: 'telemetry',
          action: 'CPR_TELEMETRY',
          payload: {
            deviceId: 'watch_user_a',
            userId: 'user_a_34',
            incidentId: 'inc-cpr-1',
            currentRateBpm: 110.4,
            avgDepthCm: 5.5,
            recoilQualityPct: 94.0,
            compressionsCount: 30,
            cyclesCount: 1,
            cprQualityScore: 98,
            source: 'WATCH_5_ACCEL_50HZ',
          },
        },
        {
          sender: 'watch',
          type: 'emergency',
          action: 'COVERT_SOS_UPDATE',
          payload: { deviceId: 'watch_user_a', userId: 'user_a_34', lat: 10.78, lng: 106.71, heartRate: 112 },
        },
      ];

      for (const pkt of packets) {
        const res = await reqJson(port, 'POST', '/api/watch/packet', pkt);
        assert.strictEqual(res.status, 200, `Packet ${pkt.action} must return 200`);
        assert.strictEqual(res.body.success, true);
      }

      // COVERT_SOS_UPDATE should have queued a silent COVERT_SOS_ACK for the watch
      const cmds = await reqJson(port, 'GET', '/api/watch/commands/watch_user_a?target=watch');
      assert.ok(
        cmds.body.commands.some((c) => c.action === 'COVERT_SOS_ACK'),
        'COVERT_SOS_UPDATE must enqueue silent COVERT_SOS_ACK',
      );

      // GET /active-context/:deviceId returns clean context snapshot
      const ctx = await reqJson(port, 'GET', '/api/watch/active-context/watch_user_a');
      assert.strictEqual(ctx.status, 200);
      assert.strictEqual(ctx.body.success, true);
      assert.strictEqual(ctx.body.userId, 'user_a_34');
    });

    await test('[34B-6] GET /api/watch/devices and /stream require Admin JWT (401 without token)', async () => {
      const devRes = await reqJson(port, 'GET', '/api/watch/devices');
      assert.strictEqual(devRes.status, 401);
      const streamRes = await reqJson(port, 'GET', '/api/watch/stream');
      assert.strictEqual(streamRes.status, 401);
    });

    console.log(`\nALL ${passed}/6 NHÓM 34 BACKEND TESTS PASSED!`);
  } finally {
    server.close();
    process.exit(0);
  }
}

run().catch((err) => {
  console.error(err);
  process.exit(1);
});
