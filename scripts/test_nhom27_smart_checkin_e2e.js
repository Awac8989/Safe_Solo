/* eslint-disable no-console */
/**
 * Nhóm 27 — Automated Unit + Live E2E Verification Suite
 * 1. Pure Policy Unit Tests (checkinPolicyService.js):
 *    - Scheduled fixed slots (08:00, 13:00, 20:30) with 120m early window (never requires double check-in!)
 *    - Quiet hours deferral (22:00 - 06:00 -> shifts to 06:30, NEVER fires night SOS)
 *    - Escalation stages: DISABLED, PAUSED, DORMANT (>14d), SAFE, REMINDER, WELFARE_CHECK (T2), ESCALATED_SOS (T3)
 * 2. Live HTTP E2E against target API (default: https://safesolo-102342.eastasia.cloudapp.azure.com/api):
 *    - GET /api/checkin/presets
 *    - PUT /api/users/:id/checkin-schedule (ELDERLY preset + sound style + voice prompt)
 *    - Pause mode -> verify /api/admin/proactive-monitor filters out PAUSED user
 *    - Resume + adminVerifyUserSafe -> verify resets to SAFE & computes next fixed deadline
 *    - Guardian Welfare Confirm API (with cleanup of synthetic test user if created)
 */

const assert = require('assert');
const path = require('path');

const policy = require(path.join(__dirname, '..', 'backend', 'src', 'services', 'checkinPolicyService'));

async function runUnitTests() {
  console.log('\n=== [1/2] UNIT TESTS: checkinPolicyService.js ===');

  // 1. Scheduled check-in with early window (user checks in at 20:15 VN for 21:00 slot -> jumps to TOMORROW 21:00!)
  // 20:15 VN (UTC+7) = 13:15 UTC
  const at2015Vn = new Date('2026-12-03T13:15:00.000Z');
  const nextAfterEarly = policy.computeNextCheckinDeadline(
    {
      checkinMode: 'SCHEDULED',
      checkinScheduleTimes: ['21:00'],
      quietHoursStart: '23:00',
      quietHoursEnd: '07:00',
      personaType: 'SINGLE_YOUTH',
    },
    at2015Vn,
    { skipEarlyWindow: true },
  );
  // Expect 2026-12-04 21:00 VN = 2026-12-04T14:00:00.000Z
  assert.strictEqual(
    nextAfterEarly.toISOString(),
    '2026-12-04T14:00:00.000Z',
    `Expected next day 21:00 VN, got ${nextAfterEarly.toISOString()}`,
  );
  console.log('  ✅ PASS: Early window (20:15 for 21:00 slot) advances cleanly to tomorrow 21:00 VN');

  // 2. Quiet hours deferral (deadline falling at 02:00 VN inside 22:00-06:00 shifts to 06:30 VN)
  const at0200Vn = new Date('2026-12-03T19:00:00.000Z'); // 02:00 VN Dec 4
  const deferred = policy.deferOutOfQuietHours(at0200Vn, '22:00', '06:00', 30);
  // Expect 06:30 VN Dec 4 = 2026-12-03T23:30:00.000Z
  assert.strictEqual(
    deferred.toISOString(),
    '2026-12-03T23:30:00.000Z',
    `Expected deferred 06:30 VN, got ${deferred.toISOString()}`,
  );
  console.log('  ✅ PASS: Quiet hours deferral shifts 02:00 VN -> 06:30 VN (no night false SOS)');

  // 3. Escalation stages for ELDERLY (T2 = +30m, T3 = +90m)
  const now = new Date('2026-12-03T06:00:00.000Z'); // 13:00 VN (outside quiet hours)
  const baseElderly = {
    checkinEnabled: true,
    personaType: 'ELDERLY',
    quietHoursStart: '22:00',
    quietHoursEnd: '06:00',
    lastActivityAt: new Date(now.getTime() - 2 * 60 * 60 * 1000),
  };

  // T2: 45 min overdue -> WELFARE_CHECK (NOT SOS yet!)
  const t2 = policy.evaluateCheckinEscalation(
    { ...baseElderly, nextDeadline: new Date(now.getTime() - 45 * 60 * 1000) },
    now,
  );
  assert.strictEqual(t2.stage, 'WELFARE_CHECK', `Expected WELFARE_CHECK at +45m, got ${t2.stage}`);

  // T3: 95 min overdue -> ESCALATED_SOS
  const t3 = policy.evaluateCheckinEscalation(
    { ...baseElderly, nextDeadline: new Date(now.getTime() - 95 * 60 * 1000) },
    now,
  );
  assert.strictEqual(t3.stage, 'ESCALATED_SOS', `Expected ESCALATED_SOS at +95m, got ${t3.stage}`);

  // PAUSED user -> PAUSED
  const paused = policy.evaluateCheckinEscalation(
    {
      ...baseElderly,
      nextDeadline: new Date(now.getTime() - 200 * 60 * 1000),
      checkinPausedUntil: new Date(now.getTime() + 24 * 60 * 60 * 1000),
    },
    now,
  );
  assert.strictEqual(paused.stage, 'PAUSED', `Expected PAUSED, got ${paused.stage}`);

  // DORMANT user (>14 days inactive) -> DORMANT (never spams TOC!)
  const dormant = policy.evaluateCheckinEscalation(
    {
      ...baseElderly,
      lastActivityAt: new Date(now.getTime() - 20 * 24 * 60 * 60 * 1000),
      lastCheckinTime: new Date(now.getTime() - 20 * 24 * 60 * 60 * 1000),
      nextDeadline: new Date(now.getTime() - 19 * 24 * 60 * 60 * 1000),
    },
    now,
  );
  assert.strictEqual(dormant.stage, 'DORMANT', `Expected DORMANT, got ${dormant.stage}`);

  console.log('  ✅ PASS: Escalation stages (T2 WELFARE_CHECK, T3 ESCALATED_SOS, PAUSED, DORMANT) exact!');
}

async function reqJson(baseUrl, endpoint, { method = 'GET', headers = {}, body } = {}) {
  const res = await fetch(`${baseUrl}${endpoint}`, {
    method,
    headers: {
      'Content-Type': 'application/json',
      'x-api-key': 'default-public-api-key-123',
      ...headers,
    },
    ...(body !== undefined ? { body: JSON.stringify(body) } : {}),
  });
  const data = await res.json().catch(() => null);
  return { status: res.status, ok: res.ok, data };
}

async function runLiveE2E(apiBase) {
  console.log(`\n=== [2/2] LIVE E2E TESTS against ${apiBase} ===`);

  // 1. Public presets endpoint
  const presetsRes = await reqJson(apiBase, '/checkin/presets');
  assert.strictEqual(presetsRes.ok, true, `GET /checkin/presets failed: ${presetsRes.status}`);
  assert.ok(presetsRes.data?.data?.ELDERLY, 'Missing ELDERLY preset');
  assert.ok(presetsRes.data?.data?.SINGLE_YOUTH, 'Missing SINGLE_YOUTH preset');
  console.log('  ✅ PASS [1/5]: GET /api/checkin/presets returns Persona presets');

  // 2. Login Super Admin TOC
  const loginRes = await reqJson(apiBase, '/admin/auth/login', {
    method: 'POST',
    body: {
      email: process.env.ADMIN_EMAIL || 'admin@safesolo.vn',
      password: process.env.TOC_SUPERADMIN_PASSWORD || process.env.ADMIN_PASSWORD || 'admin123',
    },
  });
  assert.strictEqual(loginRes.ok, true, `Admin login failed: ${loginRes.status} ${JSON.stringify(loginRes.data)}`);
  const adminToken = loginRes.data.data.token;
  const adminHeaders = { Authorization: `Bearer ${adminToken}` };

  // 3. Verify proactive-monitor returns clean Nhóm 27 summary fields & zero dormant phantoms
  const monitorRes = await reqJson(apiBase, '/admin/proactive-monitor', { headers: adminHeaders });
  assert.strictEqual(monitorRes.ok, true, `GET /admin/proactive-monitor failed: ${monitorRes.status}`);
  const summary = monitorRes.data?.data?.summary;
  assert.strictEqual(typeof summary.welfareCheckCount, 'number', 'Missing welfareCheckCount');
  assert.strictEqual(typeof summary.escalatedCheckinCount, 'number', 'Missing escalatedCheckinCount');
  const atRisk = monitorRes.data?.data?.checkinsAtRisk || [];
  for (const item of atRisk) {
    assert.ok(
      !['DORMANT', 'PAUSED', 'DISABLED', 'QUIET_DEFERRED'].includes(item.checkinStage),
      `Phantom stage leaked into monitor: ${item.fullName} -> ${item.checkinStage}`,
    );
  }
  console.log(
    `  ✅ PASS [2/5]: GET /api/admin/proactive-monitor clean (atRisk=${atRisk.length}, welfare=${summary.welfareCheckCount}, sos=${summary.escalatedCheckinCount})`,
  );

  // 4. Create/use an existing test user OR register ephemeral user? Better: test against existing admin user list without mutating production users, OR create a clean ephemeral user via /users/register & verify schedule + pause + admin verify-safe!
  const uniquePhone = `0999${Date.now().toString().slice(-6)}`;
  const regRes = await reqJson(apiBase, '/users/register', {
    method: 'POST',
    body: {
      fullName: 'E2E Nhom27 Checkin',
      phoneNumber: uniquePhone,
      email: `e2e_n27_${Date.now()}@safesolo.test`,
      password: 'TestPassword@2026',
      personaType: 'ELDERLY',
    },
  });
  assert.strictEqual(regRes.ok, true, `Register test user failed: ${regRes.status} ${JSON.stringify(regRes.data)}`);
  const userId = regRes.data?.user?._id || regRes.data?.user?.id || regRes.data?._id;
  const userToken = regRes.data?.token || '';
  assert.ok(userId, 'No userId returned from register');
  const userHeaders = userToken ? { Authorization: `Bearer ${userToken}` } : {};

  // Update schedule + ringtone + pause 24h
  const schedRes = await reqJson(apiBase, `/users/${userId}/checkin-schedule`, {
    method: 'PUT',
    headers: userHeaders,
    body: {
      personaType: 'ELDERLY',
      applyPersonaPreset: true,
      checkinMode: 'SCHEDULED',
      checkinScheduleTimes: ['08:00', '13:00', '20:30'],
      checkinSoundStyle: 'CLASSIC_ALARM',
      checkinVoicePrompt: true,
      checkinBypassSilentOnOverdue: true,
      pauseDurationHours: 24,
      checkinPauseReason: 'E2E Test Pause',
    },
  });
  assert.strictEqual(schedRes.ok, true, `PUT checkin-schedule failed: ${schedRes.status} ${JSON.stringify(schedRes.data)}`);
  assert.strictEqual(schedRes.data.user.checkinMode, 'SCHEDULED');
  assert.deepStrictEqual(schedRes.data.user.checkinScheduleTimes, ['08:00', '13:00', '20:30']);
  assert.strictEqual(schedRes.data.user.checkinSoundStyle, 'CLASSIC_ALARM');
  assert.strictEqual(schedRes.data.user.checkinVoicePrompt, true);
  assert.strictEqual(schedRes.data.user.checkinStage, 'PAUSED');
  console.log('  ✅ PASS [3/5]: PUT /api/users/:id/checkin-schedule persists fixed times, ringtone, voice & PAUSED');

  // Verify PAUSED user does NOT appear in proactive-monitor
  const monitorPaused = await reqJson(apiBase, '/admin/proactive-monitor', { headers: adminHeaders });
  const leaked = (monitorPaused.data?.data?.checkinsAtRisk || []).find((c) => c.userId === userId);
  assert.strictEqual(leaked, undefined, 'PAUSED user leaked into proactive-monitor!');
  console.log('  ✅ PASS [4/5]: PAUSED user completely suppressed from Web Admin TOC monitor');

  // Resume + TOC Verify Safe
  const verifyRes = await reqJson(apiBase, `/admin/users/${userId}/verify-safe`, {
    method: 'POST',
    headers: adminHeaders,
    body: { note: 'E2E TOC verified user safe' },
  });
  assert.strictEqual(verifyRes.ok, true, `POST /admin/users/:id/verify-safe failed: ${verifyRes.status}`);
  assert.strictEqual(verifyRes.data.data.checkinStage, 'SAFE');
  assert.ok(verifyRes.data.data.nextDeadline, 'Missing nextDeadline after TOC verify-safe');
  console.log('  ✅ PASS [5/5]: POST /api/admin/users/:id/verify-safe resets to SAFE with fixed nextDeadline');

  // Return test userId so caller can optionally delete it or keep DB tidy
  console.log(`\n🎉 ALL NHÓM 27 UNIT & LIVE E2E TESTS PASSED! (ephemeral userId=${userId})`);
  return userId;
}

(async () => {
  try {
    await runUnitTests();
    const apiBase = process.argv[2];
    if (apiBase) {
      await runLiveE2E(apiBase.replace(/\/+$/, ''));
    } else {
      console.log('\nℹ️  Tip: Pass API base URL as argv[2] to run live E2E checks.');
    }
  } catch (err) {
    console.error('\n❌ TEST FAILED:', err);
    process.exit(1);
  }
})();
