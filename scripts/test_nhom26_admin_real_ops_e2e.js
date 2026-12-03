/**
 * E2E Verification Script for Nhóm 26 — Web Admin Real Operational Modules
 * Usage:
 *   node scripts/test_nhom26_admin_real_ops_e2e.js [BASE_URL]
 * Example:
 *   node scripts/test_nhom26_admin_real_ops_e2e.js https://safesolo-102342.eastasia.cloudapp.azure.com/api
 */

const BASE_URL = (process.argv[2] || 'https://safesolo-102342.eastasia.cloudapp.azure.com/api').replace(/\/+$/, '');
const API_KEY = process.env.API_KEY || 'default-public-api-key-123';

async function api(path, { method = 'GET', token, body } = {}) {
  const headers = {
    'Content-Type': 'application/json',
    'x-api-key': API_KEY,
  };
  if (token) headers.Authorization = `Bearer ${token}`;

  const res = await fetch(`${BASE_URL}${path}`, {
    method,
    headers,
    body: body ? JSON.stringify(body) : undefined,
  });
  const json = await res.json().catch(() => null);
  return { status: res.status, json };
}

function assert(cond, msg) {
  if (!cond) throw new Error(`ASSERT FAILED: ${msg}`);
}

async function run() {
  console.log(`\n=== NHÓM 26 E2E REAL-OPS VERIFICATION (${BASE_URL}) ===`);

  // Login as superadmin and dispatcher
  const superLogin = await api('/admin/auth/login', {
    method: 'POST',
    body: { email: 'admin@safesolo.vn', password: process.env.TOC_SUPERADMIN_PASSWORD || 'admin123' },
  });
  assert(superLogin.status === 200 && superLogin.json?.data?.token, 'Superadmin login failed');
  const superToken = superLogin.json.data.token;

  const dispLogin = await api('/admin/auth/login', {
    method: 'POST',
    body: { email: 'dispatch@safesolo.vn', password: process.env.TOC_DISPATCHER_PASSWORD || 'dispatch123' },
  });
  assert(dispLogin.status === 200 && dispLogin.json?.data?.token, 'Dispatcher login failed');
  const dispToken = dispLogin.json.data.token;

  // TEST 1: Proactive Monitor (/monitor)
  const mon = await api('/admin/proactive-monitor', { token: superToken });
  assert(mon.status === 200 && mon.json?.success, `GET /admin/proactive-monitor failed: ${mon.status}`);
  assert(Array.isArray(mon.json.data.journeys), 'journeys must be array');
  assert(Array.isArray(mon.json.data.safetyTimers), 'safetyTimers must be array');
  assert(Array.isArray(mon.json.data.checkinsAtRisk), 'checkinsAtRisk must be array');
  console.log(
    `[PASS 1/5] Proactive Monitor: journeys=${mon.json.data.journeys.length}, timers=${mon.json.data.safetyTimers.length}, checkinsAtRisk=${mon.json.data.checkinsAtRisk.length}`,
  );

  // TEST 2: Incident History + Operator Case Notes (/incidents)
  const hist = await api('/admin/incidents/history?limit=20', { token: superToken });
  assert(hist.status === 200 && hist.json?.success, `GET /admin/incidents/history failed: ${hist.status}`);
  assert(Array.isArray(hist.json.data.items), 'incidents history items must be array');
  const testIncidentId = hist.json.data.items[0]?.id || `e2e-note-check-${Date.now()}`;
  const uniqueMarker = `E2E_NHOM26_NOTE_${Date.now()}`;
  const addNote = await api(`/admin/incidents/${encodeURIComponent(testIncidentId)}/notes`, {
    method: 'POST',
    token: dispToken,
    body: { note: uniqueMarker, category: 'VERIFY_CALL' },
  });
  assert(addNote.status === 201 && addNote.json?.data?.note === uniqueMarker, 'POST incident note failed');
  const readDetail = await api(`/admin/incidents/${encodeURIComponent(testIncidentId)}/notes`, {
    token: superToken,
  });
  assert(
    readDetail.status === 200 && readDetail.json.data.notes.some((n) => n.note === uniqueMarker),
    'Saved operator note not found in GET /notes',
  );
  console.log(
    `[PASS 2/5] Incident History & Case Notes: total=${hist.json.data.summary.total}, note persisted & verified on ${testIncidentId}`,
  );

  // TEST 3: System Health RBAC + Real Hardware/DB/Redis Metrics (/system)
  const deniedHealth = await api('/admin/system/health', { token: dispToken });
  assert(deniedHealth.status === 403, `Dispatcher must get 403 on /system/health, got ${deniedHealth.status}`);
  const sys = await api('/admin/system/health', { token: superToken });
  assert(sys.status === 200 && sys.json?.success, `GET /admin/system/health failed: ${sys.status}`);
  assert(sys.json.data.host.cpuCores > 0 && sys.json.data.host.memoryTotalGb > 0, 'Missing real CPU/RAM metrics');
  assert(sys.json.data.database.connected === true, 'MongoDB must be connected');
  assert(sys.json.data.channels.length === 4, 'Expected 4 real alert channels');
  console.log(
    `[PASS 3/5] System Health & RBAC: 403 blocked dispatcher, superadmin OK (${sys.json.data.host.cpuCores} vCPU, ${sys.json.data.host.memoryUsedGb}/${sys.json.data.host.memoryTotalGb} GB RAM, Redis=${sys.json.data.redis.status}, DB=${sys.json.data.database.stats?.dataSizeMb} MB)`,
  );

  // TEST 4: MongoDB TOC Staff Create -> Login -> Lock -> 403 Blocked (/system)
  const staffEmail = `e2e.dispatcher.${Date.now()}@safesolo.vn`;
  const staffPass = 'SafeSolo#2026';
  const createStaff = await api('/admin/staff', {
    method: 'POST',
    token: superToken,
    body: { name: 'E2E Test Dispatcher', email: staffEmail, password: staffPass, role: 'dispatcher' },
  });
  assert(createStaff.status === 201 && createStaff.json?.data?.id, `Create staff failed: ${createStaff.status}`);
  const staffId = createStaff.json.data.id;

  const staffLoginOk = await api('/admin/auth/login', {
    method: 'POST',
    body: { email: staffEmail, password: staffPass },
  });
  assert(
    staffLoginOk.status === 200 && staffLoginOk.json?.data?.user?.role === 'dispatcher',
    'Newly created MongoDB TOC staff failed to login',
  );

  const lockStaff = await api(`/admin/staff/${encodeURIComponent(staffId)}`, {
    method: 'PATCH',
    token: superToken,
    body: { isActive: false },
  });
  assert(lockStaff.status === 200 && lockStaff.json?.data?.isActive === false, 'Locking staff failed');

  const staffLoginBlocked = await api('/admin/auth/login', {
    method: 'POST',
    body: { email: staffEmail, password: staffPass },
  });
  assert(
    staffLoginBlocked.status === 403,
    `Locked TOC staff must be blocked with 403, got ${staffLoginBlocked.status}`,
  );
  console.log(`[PASS 4/5] MongoDB TOC Staff RBAC lifecycle: created -> login 200 -> locked -> blocked 403`);

  // TEST 5: Deep User Profile + Account Status Toggle (/users)
  const usersRes = await api('/admin/users', { token: superToken });
  assert(usersRes.status === 200 && usersRes.json?.data?.length > 0, 'Users list empty');
  const sampleUser = usersRes.json.data[usersRes.json.data.length - 1];
  const deep = await api(`/admin/users/${encodeURIComponent(sampleUser.id)}/profile`, { token: superToken });
  assert(deep.status === 200 && deep.json?.success, `GET user deep profile failed: ${deep.status}`);
  assert(Array.isArray(deep.json.data.guardianNetwork), 'guardianNetwork must be array');
  // Toggle active status to false then restore immediately
  const origActive = sampleUser.isActive !== false;
  const toggle1 = await api(`/admin/users/${encodeURIComponent(sampleUser.id)}/status`, {
    method: 'PATCH',
    token: superToken,
    body: { isActive: !origActive, reason: 'E2E Nhom 26 verification toggle' },
  });
  assert(toggle1.status === 200 && toggle1.json?.data?.isActive === !origActive, 'User status toggle 1 failed');
  const toggle2 = await api(`/admin/users/${encodeURIComponent(sampleUser.id)}/status`, {
    method: 'PATCH',
    token: superToken,
    body: { isActive: origActive, reason: 'E2E Nhom 26 restore original status' },
  });
  assert(toggle2.status === 200 && toggle2.json?.data?.isActive === origActive, 'User status restore failed');
  console.log(
    `[PASS 5/5] Deep User Profile & Account Lock/Restore: user=${sampleUser.fullName}, guardians=${deep.json.data.guardianNetwork.length}, status restored=${origActive}`,
  );

  console.log('\n=== ALL 5/5 NHÓM 26 E2E TESTS PASSED ===\n');
}

run().catch((err) => {
  console.error('\n[FAIL]', err.message);
  process.exit(1);
});
