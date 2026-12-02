const fs = require('fs');
const path = require('path');

const BASE_URL = process.env.API_BASE_URL || 'http://127.0.0.1:4000/api';
const API_KEY = process.env.API_KEY || 'android-app-key-abc';

function assert(cond, msg) {
  if (!cond) throw new Error(`ASSERTION FAILED: ${msg}`);
}

async function req(method, endpoint, body, token) {
  const headers = {
    'Content-Type': 'application/json',
    'x-api-key': API_KEY,
  };
  if (token) headers.Authorization = `Bearer ${token}`;
  const res = await fetch(`${BASE_URL}${endpoint}`, {
    method,
    headers,
    body: body !== undefined ? JSON.stringify(body) : undefined,
  });
  const text = await res.text();
  let json;
  try {
    json = text ? JSON.parse(text) : {};
  } catch {
    json = { raw: text };
  }
  return { status: res.status, ok: res.ok, json };
}

async function run() {
  console.log('===================================================================');
  console.log('SAFESOLO NHÓM 16 — CLEANUP REALITY AUDIT & REAL CORE FEATURES E2E');
  console.log(`Target: ${BASE_URL}`);
  console.log('===================================================================\n');

  const results = [];
  const step = async (name, fn) => {
    try {
      await fn();
      console.log(`✅ [PASS] ${name}`);
      results.push({ name, pass: true });
    } catch (err) {
      console.error(`❌ [FAIL] ${name} -> ${err.message}`);
      results.push({ name, pass: false, error: err.message });
    }
  };

  // Register a clean fresh user for Nhóm 16 testing
  const uniqueSuffix = Date.now();
  const email = `nhom16_${uniqueSuffix}@safesolo.app`;
  let token = '';
  let userId = '';

  await step('SETUP — Register fresh user & verify token', async () => {
    const r = await req('POST', '/auth/register', {
      name: 'Nguyễn Minh Quân (Nhóm 16)',
      email,
      password: 'Password123!',
      phoneNumber: `098${String(uniqueSuffix).slice(-7)}`,
    });
    const payload = r.json.data || r.json;
    assert(r.ok && payload.token && payload.user?.id, `Register failed: ${JSON.stringify(r.json)}`);
    token = payload.token;
    userId = payload.user.id;
  });

  // -------------------------------------------------------------------------
  // TC-01: 16A Short-Term Safety Timer (Start -> Active -> Extend -> Safe Close)
  // -------------------------------------------------------------------------
  let sessionId = '';
  let originalExpMs = 0;

  await step('TC-01A [16A] Start VISITOR_REPAIR Safety Timer & fetch active', async () => {
    const r = await req('POST', '/safety-timers/start', {
      contextType: 'VISITOR_REPAIR',
      contextNote: 'Thợ sửa điều hòa đến phòng 402 - SĐT 0912345678',
      durationMinutes: 30,
      lat: 10.7769,
      lng: 106.7009,
    }, token);
    assert(r.status === 201 && r.json.success && r.json.data?.id, `Start timer failed: ${JSON.stringify(r.json)}`);
    sessionId = r.json.data.id;
    originalExpMs = new Date(r.json.data.expiresAt).getTime();
    assert(r.json.data.status === 'ACTIVE', 'Status must be ACTIVE');

    const activeRes = await req('GET', '/safety-timers/active', undefined, token);
    assert(activeRes.ok && activeRes.json.data?.id === sessionId, 'GET /active must return newly started session');
  });

  await step('TC-01B [16A] Extend Safety Timer (+15m) & close safely', async () => {
    const ext = await req('POST', `/safety-timers/${sessionId}/extend`, { minutes: 15 }, token);
    assert(ext.ok && ext.json.success, `Extend failed: ${JSON.stringify(ext.json)}`);
    const newExpMs = new Date(ext.json.data.expiresAt).getTime();
    assert(newExpMs > originalExpMs + 10 * 60 * 1000, 'expiresAt should increase by ~15 minutes');

    const safe = await req('POST', `/safety-timers/${sessionId}/checkin-safe`, { pin: '1234' }, token);
    assert(safe.ok && safe.json.data?.safeConfirmed === true, `Safe close failed: ${JSON.stringify(safe.json)}`);
    assert(safe.json.data?.silentDuressActivated === false, 'Normal PIN must not trigger duress');

    const activeAfter = await req('GET', '/safety-timers/active', undefined, token);
    assert(activeAfter.ok && activeAfter.json.data === null, 'Active session must be null after safe close');
  });

  await step('TC-01C [16A] Duress PIN ("9999") silently creates P0_SILENT incident while confirming safe UI', async () => {
    const start2 = await req('POST', '/safety-timers/start', {
      contextType: 'APARTMENT_VIEWING',
      contextNote: 'Xem phòng trọ tầng 3 ngõ 12',
      durationMinutes: 20,
    }, token);
    assert(start2.ok && start2.json.data?.id, 'Start 2nd timer failed');
    const s2Id = start2.json.data.id;

    const duress = await req('POST', `/safety-timers/${s2Id}/checkin-safe`, { pin: '9999' }, token);
    assert(duress.ok && duress.json.data?.safeConfirmed === true, 'Duress must still confirm safe to coerce screen');
    assert(duress.json.data?.silentDuressActivated === true, `Duress must activate silently: ${JSON.stringify(duress.json)}`);
    assert(duress.json.data?.session?.status === 'DURESS_TRIGGERED', 'Session status must be DURESS_TRIGGERED');
    const incidentId = duress.json.data?.session?.escalatedIncidentId;
    assert(incidentId, 'Duress must create a real RescueIncident');

    // Cleanly resolve created incident so demo board stays spotless
    await req('POST', `/emergency/incidents/${incidentId}/resolve`, {
      resolvedBy: 'nhom16_e2e_cleanup',
      note: 'Automated Nhóm 16 E2E Duress test cleanup',
    }, token);
  });

  await step('TC-01D [16A] Overdue Safety Timer auto-escalates to real SOS via process-overdue', async () => {
    const pastIso = new Date(Date.now() - 60 * 1000).toISOString();
    const start3 = await req('POST', '/safety-timers/start', {
      contextType: 'FIRST_DATE',
      contextNote: 'Quán cafe góc Nguyễn Huệ',
      durationMinutes: 15,
      expiresAt: pastIso,
    }, token);
    assert(start3.ok && start3.json.data?.id, 'Start overdue timer failed');
    const s3Id = start3.json.data.id;

    const proc = await req('POST', '/safety-timers/process-overdue', {}, token);
    assert(proc.ok && proc.json.success, `process-overdue failed: ${JSON.stringify(proc.json)}`);
    const escalatedList = Array.isArray(proc.json.data) ? proc.json.data : (proc.json.data?.escalated || []);
    const escalated = escalatedList.find((e) => e.sessionId === s3Id);
    assert(escalated && escalated.incidentId, `Expected session ${s3Id} to auto-escalate: ${JSON.stringify(proc.json)}`);

    // Cleanly resolve created incident
    await req('POST', `/emergency/incidents/${escalated.incidentId}/resolve`, {
      resolvedBy: 'nhom16_e2e_cleanup',
      note: 'Automated Nhóm 16 E2E Overdue test cleanup',
    }, token);
  });

  // -------------------------------------------------------------------------
  // TC-02: 16B Real Daily Medication Tracker + Auto Dead-Man Extension
  // -------------------------------------------------------------------------
  await step('TC-02 [16B] Save daily medications, verify CRUD & 1-tap Take extends Dead-Man timer', async () => {
    const saveRes = await req('PUT', `/users/${userId}/medications`, {
      medications: [
        { id: 'med-bp-1', name: 'Amlodipine', dosage: '5mg', times: ['08:00'], notes: 'Sau ăn sáng' },
        { id: 'med-vit-2', name: 'Vitamin D3', dosage: '1000IU', times: ['12:00'], notes: 'Sau ăn trưa' },
      ],
    }, token);
    assert(saveRes.ok && saveRes.json.success, `PUT medications failed: ${JSON.stringify(saveRes.json)}`);
    assert(saveRes.json.data.medications.length === 2, 'Should save 2 medications');
    assert(saveRes.json.data.medications[0].takenToday === false, 'Initially takenToday must be false');

    const getRes = await req('GET', `/users/${userId}/medications`, undefined, token);
    assert(getRes.ok && getRes.json.data.medications.length === 2, 'GET medications must return 2 meds');

    const takeRes = await req('POST', `/users/${userId}/medications/med-bp-1/take`, {}, token);
    assert(takeRes.ok && takeRes.json.success, `POST take medication failed: ${JSON.stringify(takeRes.json)}`);
    const takenMed = takeRes.json.data.medications.find((m) => m.id === 'med-bp-1');
    assert(takenMed && takenMed.takenToday === true, 'med-bp-1 must now be takenToday === true');
    assert(takeRes.json.data.deadmanExtendedTo, 'Taking medication must return updated deadmanExtendedTo');
  });

  // -------------------------------------------------------------------------
  // TC-03: Static Reality Audit (Part A De-Mocking Verification)
  // -------------------------------------------------------------------------
  await step('TC-03 [PART A] Static Reality Audit — Zero deleted fake stubs or mock hijacks remain', async () => {
    const root = path.resolve(__dirname, '..');
    const checks = [
      {
        file: 'lib/services/api_service.dart',
        forbidden: ['PHÂN HỆ 25', 'PHÂN HỆ 60', 'locateUrologyCenter', 'calculateBurnPercentage'],
      },
      {
        file: 'lib/views/home/home_page.dart',
        forbidden: ['_scheduleDemoPush', '_guardianBattery', '_demoPushKey'],
        required: ['home_safety_timer_btn', 'home_guardians_card'],
      },
      {
        file: 'lib/views/settings/settings_page.dart',
        forbidden: ["'Galaxy Watch 5 · Đã kết nối'"],
        required: ['Dành cho Hội đồng', 'WatchSyncManager.instance.isConnected'],
      },
      {
        file: 'lib/views/medical/drug_shield_page.dart',
        forbidden: ['Penicillin, NSAID, Hải sản', 'Viêm loét dạ dày'],
      },
      {
        file: 'lib/services/family_circle_service.dart',
        forbidden: ['Bé Minh Triết', 'Bà Nội'],
      },
      {
        file: 'lib/core/providers/app_provider.dart',
        forbidden: ['Phòng trọ Linh (Cầu Giấy)', 'Mẹ Lan', 'Ba Hùng', '6.840 bước', 'BS. CKII Lê Hoàng Nam'],
      },
      {
        file: 'lib/views/audio/walkie_talkie_dialog.dart',
        forbidden: ['simulateIncomingSpeech'],
        required: ['walkie_play_last_btn', 'playLastRecording'],
      },
      {
        file: 'lib/views/emergency/offline_emergency_sheet.dart',
        required: ['offline_call_115_btn', 'offline_call_113_btn', 'offline_call_114_btn', "scheme: 'tel'"],
      },
    ];

    for (const c of checks) {
      const content = fs.readFileSync(path.join(root, c.file), 'utf8');
      for (const bad of c.forbidden || []) {
        assert(!content.includes(bad), `${c.file} still contains forbidden fake pattern: "${bad}"`);
      }
      for (const good of c.required || []) {
        assert(content.includes(good), `${c.file} missing required real implementation marker: "${good}"`);
      }
    }
  });

  const passed = results.filter((r) => r.pass).length;
  const failed = results.filter((r) => !r.pass).length;
  console.log('\n===================================================================');
  console.log(`SUMMARY: ${passed}/${results.length} PASSED, ${failed} FAILED`);
  console.log('===================================================================');
  if (failed > 0) process.exit(1);
}

run().catch((err) => {
  console.error(err);
  process.exit(1);
});
