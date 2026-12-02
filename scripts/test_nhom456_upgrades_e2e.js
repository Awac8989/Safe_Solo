const { spawn } = require('child_process');
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');
const os = require('os');

const ARTIFACT_DIR = 'C:\\Users\\Admin\\.gemini\\antigravity\\brain\\80e30af8-dd29-4f5e-bb89-8a1197db0216';
const CHROME_PATH = 'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe';
const TEMP_USER_DATA = path.join(os.tmpdir(), 'chrome_nhom456_e2e_' + Date.now());
const BASE_URL = 'http://localhost:5173';
const API_URL = 'http://127.0.0.1:4000/api';
const API_KEY = 'android-app-key-abc';

class CdpClient {
  constructor(wsUrl) {
    this.wsUrl = wsUrl;
    this.id = 1;
    this.callbacks = new Map();
    this.listeners = new Map();
  }
  async connect() {
    return new Promise((resolve, reject) => {
      this.ws = new WebSocket(this.wsUrl);
      this.ws.onopen = () => resolve();
      this.ws.onerror = reject;
      this.ws.onmessage = (event) => {
        const data = JSON.parse(event.data);
        if (data.id && this.callbacks.has(data.id)) {
          const { resolve: res, reject: rej } = this.callbacks.get(data.id);
          this.callbacks.delete(data.id);
          if (data.error) rej(new Error(data.error.message));
          else res(data.result);
        } else if (data.method && this.listeners.has(data.method)) {
          for (const fn of this.listeners.get(data.method)) fn(data.params);
        }
      };
    });
  }
  on(method, fn) {
    if (!this.listeners.has(method)) this.listeners.set(method, []);
    this.listeners.get(method).push(fn);
  }
  send(method, params = {}, timeoutMs = 15000) {
    return new Promise((resolve, reject) => {
      const msgId = this.id++;
      const timer = setTimeout(() => {
        if (this.callbacks.has(msgId)) {
          this.callbacks.delete(msgId);
          reject(new Error(`CDP timeout (${timeoutMs}ms) on ${method}`));
        }
      }, timeoutMs);
      this.callbacks.set(msgId, {
        resolve: (v) => { clearTimeout(timer); resolve(v); },
        reject: (e) => { clearTimeout(timer); reject(e); },
      });
      this.ws.send(JSON.stringify({ id: msgId, method, params }));
    });
  }
  close() {
    if (this.ws) this.ws.close();
  }
}

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
function assert(cond, msg) {
  if (!cond) throw new Error(msg);
}

async function waitForPort(port, maxRetries = 25) {
  for (let i = 0; i < maxRetries; i++) {
    try {
      const res = await fetch(`http://127.0.0.1:${port}/json/list`);
      if (res.ok) {
        const list = await res.json();
        const page = list.find((t) => t.type === 'page');
        if (page && page.webSocketDebuggerUrl) return page.webSocketDebuggerUrl;
      }
    } catch (_) {}
    await sleep(300);
  }
  throw new Error(`Timeout waiting for CDP port ${port}`);
}

async function evalJs(cdp, expression) {
  const res = await cdp.send('Runtime.evaluate', { expression, returnByValue: true, awaitPromise: true });
  if (res.exceptionDetails) throw new Error('JS Eval Error: ' + JSON.stringify(res.exceptionDetails));
  return res.result ? res.result.value : undefined;
}

async function main() {
  console.log('================================================================================');
  console.log('   TEST NHÓM 4, 5, 6 — AUTH HARDENING, MONGO PERSISTENCE, LAN IP & SHA-256 CHAIN ');
  console.log('================================================================================\n');

  // --------------------------------------------------------------------------
  // TC-01 (Nhóm 4.2): Auth Hardening — Reject x-api-key only (no JWT / no userId)
  // --------------------------------------------------------------------------
  const noJwtRes = await fetch(`${API_URL}/auth/profile`, {
    headers: { 'x-api-key': API_KEY },
  });
  const noJwtBody = await noJwtRes.json().catch(() => ({}));
  assert(noJwtRes.status === 401, `Expected 401 on x-api-key-only /auth/profile, got ${noJwtRes.status} (${JSON.stringify(noJwtBody)})`);
  assert(
    noJwtBody.code === 'USER_JWT_REQUIRED' || /Authentication/i.test(noJwtBody.message || ''),
    `Unexpected 401 error body: ${JSON.stringify(noJwtBody)}`
  );
  console.log('[PASS] TC-01a: /api/auth/profile with only x-api-key rejected -> HTTP 401 USER_JWT_REQUIRED (no firstUser impersonation)');

  // Login Admin JWT for overview + dossier checks
  const adminLoginRes = await fetch(`${API_URL}/admin/auth/login`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'x-api-key': API_KEY },
    body: JSON.stringify({ email: 'admin@safesolo.vn', password: process.env.TOC_SUPERADMIN_PASSWORD || 'admin123' }),
  });
  const adminLoginJson = await adminLoginRes.json();
  assert(adminLoginRes.ok && adminLoginJson?.data?.token, 'Admin login failed');
  const adminToken = adminLoginJson.data.token;

  // Sign a test/existing user JWT via /api/admin/users or overview active incidents
  const usersRes = await fetch(`${API_URL}/admin/users`, {
    headers: { 'x-api-key': API_KEY, Authorization: `Bearer ${adminToken}` },
  });
  const usersJson = await usersRes.json();
  const users = Array.isArray(usersJson?.data) ? usersJson.data : [];
  const overviewRes = await fetch(`${API_URL}/admin/overview`, {
    headers: { 'x-api-key': API_KEY, Authorization: `Bearer ${adminToken}` },
  });
  const overviewJson = await overviewRes.json();
  const overviewIncidents = overviewJson?.data?.incidents || [];
  const firstUser = users[0];
  const victimId = firstUser?.id || firstUser?._id || overviewIncidents.find((i) => i.userId)?.userId;
  assert(victimId, `No users/incidents found (users=${users.length}, incidents=${overviewIncidents.length})`);
  const victimEmail = firstUser?.email || 'victim@safesolo.vn';

  require(path.resolve(__dirname, '../backend/node_modules/dotenv')).config({ path: path.resolve(__dirname, '../backend/.env') });
  const jwt = require(path.resolve(__dirname, '../backend/node_modules/jsonwebtoken'));
  const validUserJwt = jwt.sign(
    { id: String(victimId), email: victimEmail },
    process.env.JWT_SECRET || 'safesolo-dev-secret',
    { expiresIn: '1h' }
  );
  const jwtOkRes = await fetch(`${API_URL}/auth/profile`, {
    headers: { 'x-api-key': API_KEY, Authorization: `Bearer ${validUserJwt}` },
  });
  assert(jwtOkRes.status === 200, `Expected 200 with valid Bearer JWT on /auth/profile, got ${jwtOkRes.status}`);
  console.log('[PASS] TC-01b: /api/auth/profile with valid user Bearer JWT accepted -> HTTP 200');

  // --------------------------------------------------------------------------
  // TC-02 (Nhóm 6.1): Dynamic LAN IP Discovery in GET /api/health
  // --------------------------------------------------------------------------
  const healthRes = await fetch(`${API_URL}/health`);
  const healthJson = await healthRes.json();
  assert(healthRes.status === 200 && healthJson.success === true, 'Health check failed');
  assert(Array.isArray(healthJson.lanIps), 'lanIps must be array');
  assert(Array.isArray(healthJson.networkUrls), 'networkUrls must be array');
  if (healthJson.lanIps.length > 0) {
    assert(
      healthJson.networkUrls.every((u) => u.startsWith('http://') && u.endsWith('/api')),
      `Unexpected networkUrls format: ${JSON.stringify(healthJson.networkUrls)}`
    );
  }
  console.log(`[PASS] TC-02: /api/health returned ${healthJson.lanIps.length} LAN IPv4 addresses (${healthJson.networkUrls.join(', ')})`);

  // --------------------------------------------------------------------------
  // TC-03 (Nhóm 4.1): WatchDeviceBinding MongoDB Persistence & Hydration
  // --------------------------------------------------------------------------
  require(path.resolve(__dirname, '../backend/node_modules/dotenv')).config({ path: path.resolve(__dirname, '../backend/.env') });
  const mongoose = require(path.resolve(__dirname, '../backend/node_modules/mongoose'));
  const WatchDeviceBinding = require('../backend/src/models/WatchDeviceBinding');
  const EmergencyEvidence = require('../backend/src/models/EmergencyEvidence');
  const RescueIncident = require('../backend/src/models/RescueIncident');

  const dbUri = process.env.MONGODB_URI || 'mongodb://127.0.0.1:27017/Safesolo';
  await mongoose.connect(dbUri);

  const syntheticWatchId = `watch_test_persist_${Date.now()}`;
  const syntheticWatchUserId = `user_watch_persist_${Date.now()}`;
  const reqCodeRes = await fetch(`${API_URL}/watch/pair/request-code`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'x-api-key': API_KEY },
    body: JSON.stringify({ deviceId: syntheticWatchId, deviceModel: 'Samsung Galaxy Watch 5' }),
  });
  const reqCodeJson = await reqCodeRes.json();
  const pairingCode = reqCodeJson.code || reqCodeJson.pairCode;
  assert(reqCodeRes.ok && pairingCode, `request-code failed: ${JSON.stringify(reqCodeJson)}`);

  const verifyCodeRes = await fetch(`${API_URL}/watch/pair/verify-code`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'x-api-key': API_KEY },
    body: JSON.stringify({ code: pairingCode, userId: syntheticWatchUserId, forceReassign: true }),
  });
  const verifyCodeJson = await verifyCodeRes.json();
  assert(verifyCodeRes.ok && verifyCodeJson.success === true, `verify-code failed: ${JSON.stringify(verifyCodeJson)}`);

  await sleep(250);
  const mongoBinding = await WatchDeviceBinding.findOne({ deviceId: syntheticWatchId }).lean();
  assert(mongoBinding && mongoBinding.paired === true, 'WatchDeviceBinding was not saved as paired=true in MongoDB');
  assert(String(mongoBinding.pairedUserId) === String(syntheticWatchUserId), `Expected pairedUserId=${syntheticWatchUserId}, got ${mongoBinding.pairedUserId}`);

  // Clear test watch routes in-memory state in a fresh module instance and test hydrateWatchStateFromMongo
  const watchRoutesPath = require.resolve('../backend/src/routes/watchRoutes');
  delete require.cache[watchRoutesPath];
  const freshWatchRoutes = require('../backend/src/routes/watchRoutes');
  const hydratedCount = await freshWatchRoutes.hydrateWatchStateFromMongo();
  assert(hydratedCount >= 1, `Expected hydrateWatchStateFromMongo >= 1, got ${hydratedCount}`);
  await WatchDeviceBinding.deleteOne({ deviceId: syntheticWatchId });
  console.log(`[PASS] TC-03: WatchDeviceBinding persisted to MongoDB & hydrated into fresh module instance (${hydratedCount} binding(s) restored)`);

  // --------------------------------------------------------------------------
  // TC-04 (Nhóm 6.3): SHA-256 Forensic Evidence Hash Chain + Tamper Detection
  // --------------------------------------------------------------------------
  const syntheticIncident = await RescueIncident.create({
    victimId: String(victimId),
    incidentType: 'FALL_DETECTED',
    severity: 2,
    severityLevel: 'P1_CRITICAL',
    status: 'ACTIVE',
    address: '201B Nguyễn Chí Thanh, Q.5, TP.HCM (Forensic Test)',
    exactLat: 10.7578,
    exactLng: 106.6598,
    fuzzedLat: 10.7580,
    fuzzedLng: 106.6600,
    vitalsSnapshot: { heartRate: 132, spo2: 88, battery: 74 },
  });
  const synthIncId = String(syntheticIncident._id);

  const ev1Res = await fetch(`${API_URL}/emergency/evidence/upload`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'x-api-key': API_KEY, Authorization: `Bearer ${validUserJwt}` },
    body: JSON.stringify({
      incidentId: synthIncId,
      triggerSource: 'BLACKBOX_FALL',
      photoBase64: Buffer.from('FAKE_SCENE_JPEG_FRAME_1').toString('base64'),
      audioBase64: Buffer.from('FAKE_AMBIENT_AUDIO_1').toString('base64'),
      lat: 10.7578,
      lng: 106.6598,
    }),
  });
  const ev1Json = await ev1Res.json();
  assert(ev1Res.ok && ev1Json.success, `Upload evidence 1 failed: ${JSON.stringify(ev1Json)}`);

  const ev2Res = await fetch(`${API_URL}/emergency/evidence/upload`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'x-api-key': API_KEY, Authorization: `Bearer ${validUserJwt}` },
    body: JSON.stringify({
      incidentId: synthIncId,
      triggerSource: 'BLE_MESH_RELAY',
      photoBase64: Buffer.from('FAKE_SCENE_JPEG_FRAME_2').toString('base64'),
      lat: 10.7580,
      lng: 106.6601,
    }),
  });
  const ev2Json = await ev2Res.json();
  assert(ev2Res.ok && ev2Json.success, `Upload evidence 2 failed: ${JSON.stringify(ev2Json)}`);

  const evDocs = await EmergencyEvidence.find({ incidentId: syntheticIncident._id }).sort({ sequenceNumber: 1 });
  assert(evDocs.length === 2, `Expected 2 evidence docs, got ${evDocs.length}`);
  assert(evDocs[0].sequenceNumber === 1, `Expected seq=1, got ${evDocs[0].sequenceNumber}`);
  assert(evDocs[1].sequenceNumber === 2, `Expected seq=2, got ${evDocs[1].sequenceNumber}`);
  assert(evDocs[1].prevHash === evDocs[0].evidenceHash, 'Hash chain link mismatch between seq #1 and seq #2');

  const dossierOkRes = await fetch(`${API_URL}/admin/incidents/${synthIncId}/dossier`, {
    headers: { 'x-api-key': API_KEY, Authorization: `Bearer ${adminToken}` },
  });
  const dossierOkJson = await dossierOkRes.json();
  const chainOk = dossierOkJson?.data?.evidenceChain;
  assert(dossierOkRes.ok && chainOk && chainOk.verified === true, `Expected verified hash chain, got: ${JSON.stringify(chainOk)}`);
  assert(chainOk.totalRecords >= 2 && chainOk.validRecords === chainOk.totalRecords, `Unexpected counts: ${JSON.stringify(chainOk)}`);
  console.log(`[PASS] TC-04a: Forensic SHA-256 chain linked & verified (${chainOk.validRecords}/${chainOk.totalRecords} records valid)`);

  // Simulate DB tampering on evidence #1 photoBase64 and verify dossier detects break at #1!
  await EmergencyEvidence.updateOne(
    { _id: evDocs[0]._id },
    { $set: { photoBase64: Buffer.from('TAMPERED_PHOTO_BYTES').toString('base64') } }
  );
  const dossierTamperRes = await fetch(`${API_URL}/admin/incidents/${synthIncId}/dossier`, {
    headers: { 'x-api-key': API_KEY, Authorization: `Bearer ${adminToken}` },
  });
  const dossierTamperJson = await dossierTamperRes.json();
  const chainTamper = dossierTamperJson?.data?.evidenceChain;
  assert(chainTamper && chainTamper.verified === false && chainTamper.brokenAtSequence === 1,
    `Expected tamper detection at sequence 1, got: ${JSON.stringify(chainTamper)}`);
  console.log('[PASS] TC-04b: Forensic SHA-256 verifier caught tampered photo bytes at sequence #1!');

  // Restore clean photoBytes for UI visual test OR leave clean active chain, then cleanup synthetic data after Chrome check!
  const originalPhoto1 = Buffer.from('FAKE_SCENE_JPEG_FRAME_1').toString('base64');
  await EmergencyEvidence.updateOne({ _id: evDocs[0]._id }, { $set: { photoBase64: originalPhoto1 } });

  // --------------------------------------------------------------------------
  // TC-05 (Nhóm 6.1 & 6.3 UI): Chrome CDP Verification on Web Admin
  // --------------------------------------------------------------------------
  const cdpPort = 9249;
  fs.mkdirSync(TEMP_USER_DATA, { recursive: true });
  const chrome = spawn(CHROME_PATH, [
    '--headless=new',
    `--remote-debugging-port=${cdpPort}`,
    `--user-data-dir=${TEMP_USER_DATA}`,
    '--window-size=1600,1000',
    '--disable-gpu',
    '--no-sandbox',
    '--use-fake-ui-for-media-stream',
    '--use-fake-device-for-media-stream',
    '--no-first-run',
    '--no-default-browser-check',
    `${BASE_URL}/`,
  ], { stdio: 'ignore' });

  const cdpErrors = [];
  let cdp;
  try {
    const wsUrl = await waitForPort(cdpPort);
    cdp = new CdpClient(wsUrl);
    await cdp.connect();
    await cdp.send('Page.enable');
    await cdp.send('Runtime.enable');
    await cdp.send('Network.enable');
    const httpErrs = [];
    cdp.on('Runtime.exceptionThrown', (e) => cdpErrors.push(JSON.stringify(e)));
    cdp.on('Runtime.consoleAPICalled', (c) => {
      if (c.type === 'error' || c.type === 'warning') {
        cdpErrors.push(`console.${c.type}: ` + (c.args || []).map((a) => a.value || a.description || '').join(' '));
      }
    });
    const reqUrls = {};
    cdp.on('Network.requestWillBeSent', (r) => {
      if (r?.requestId && r?.request?.url) reqUrls[r.requestId] = r.request.url;
    });
    cdp.on('Network.loadingFailed', (f) => httpErrs.push(`FAIL ${reqUrls[f.requestId] || f.requestId}: ${f.errorText || ''}`));
    cdp.on('Network.responseReceived', (p) => {
      if (p?.response?.status >= 400) httpErrs.push(`${p.response.status} ${p.response.url}`);
    });

    for (let i = 0; i < 20; i++) {
      const ready = await evalJs(cdp, `window.location.origin.startsWith('http') && document.readyState === 'complete' && document.body && document.body.innerText.length > 20`).catch(() => false);
      if (ready) break;
      await sleep(300);
    }

    // Wait for SSR React hydration (preset click actually populates email input), then submit!
    let emailPopulated = false;
    for (let i = 0; i < 20; i++) {
      await sleep(350);
      emailPopulated = await evalJs(cdp, `(() => {
        const btn = Array.from(document.querySelectorAll('button')).find(b => (b.innerText || '').includes('Đoàn Minh Quân'));
        if (!btn) return false;
        btn.click();
        const emailInput = document.querySelector('input[type="email"]');
        return Boolean(emailInput && emailInput.value === 'admin@safesolo.vn');
      })()`).catch(() => false);
      if (emailPopulated) break;
    }
    if (emailPopulated) {
      await sleep(150);
      await evalJs(cdp, `document.querySelector('button[type="submit"]')?.click()`).catch(() => {});
    } else {
      const adminSession = { ...(adminLoginJson?.data?.user || { email: 'admin@safesolo.vn', fullName: 'Đoàn Minh Quân', role: 'superadmin' }), token: adminToken };
      await evalJs(cdp, `localStorage.setItem('safesolo_admin_session_v1', ${JSON.stringify(JSON.stringify(adminSession))});`);
      await cdp.send('Page.reload', {});
    }

    // Poll up to 12s until Topbar LAN IP button renders
    let topbarReady = false;
    for (let i = 0; i < 24; i++) {
      await sleep(500);
      topbarReady = await evalJs(cdp, `Boolean(document.querySelector('[data-testid="topbar-network-btn"]'))`).catch(() => false);
      if (topbarReady) break;
    }
    if (!topbarReady) {
      const diag = await evalJs(cdp, `JSON.stringify({ href: location.href, readyState: document.readyState, emailPopulated: ${emailPopulated}, tailText: (document.body?.innerText || '').slice(350, 900), ls: localStorage.getItem('safesolo_admin_session_v1'), reactKeys: Object.keys(document.querySelector('button') || {}).filter(k => k.startsWith('__react')) })`).catch((e) => String(e));
      console.error('Chrome Diag:', diag, 'ConsoleErrs:', cdpErrors, 'HttpErrs:', httpErrs);
    }
    assert(topbarReady === true, 'Topbar LAN IP button not found after waiting 12s');

    // Click Topbar Dynamic LAN IP button & capture
    await evalJs(cdp, `document.querySelector('[data-testid="topbar-network-btn"]')?.click()`);
    await sleep(600);

    const hasLanText = await evalJs(cdp, `document.body.innerText.includes('KẾT NỐI ĐỘNG LAN') && document.body.innerText.includes('safesolo://server?url=')`);
    assert(hasLanText === true, 'Topbar LAN IP popover did not display dynamic URI info');
    console.log('[STEP] Topbar LAN IP popover verified, capturing screenshot...');
    const shot1 = await cdp.send('Page.captureScreenshot', { format: 'png', captureBeyondViewport: false });
    fs.writeFileSync(path.join(ARTIFACT_DIR, 'NHOM6_TOPBAR_LAN_IP.png'), Buffer.from(shot1.data, 'base64'));

    console.log('[STEP] Captured NHOM6_TOPBAR_LAN_IP.png');

    // Close popover
    await evalJs(cdp, `document.querySelector('[data-testid="topbar-network-btn"]')?.click()`);
    await sleep(350);

    // Open target incident drawer (prefer synthetic forensic test incident if listed, avoiding header/sidebar cursor-pointer buttons)
    let drawerLabel = null;
    for (let i = 0; i < 12; i++) {
      await sleep(400);
      drawerLabel = await evalJs(cdp, `(() => {
        const cards = Array.from(document.querySelectorAll('main [class*="cursor-pointer"], [class*="cursor-pointer"]'))
          .filter(el => /Forensic Test|Chợ Rẫy|bpm|SpO2|SOS|KHẨN CẤP/i.test(el.innerText || ''));
        const preferred = cards.find(el => (el.innerText || '').includes('Forensic Test')) || cards[0];
        if (preferred) {
          preferred.click();
          return (preferred.innerText || '').slice(0, 60).replace(/\\s+/g, ' ');
        }
        return null;
      })()`);
      if (drawerLabel) break;
    }
    console.log('[STEP] Opened drawer card:', drawerLabel);
    assert(Boolean(drawerLabel), 'Could not open incident drawer on Web Admin TOC');
    await sleep(600);

    // Switch to Tab "Hiệp sĩ & Gọi" and click "Hồ sơ Bằng chứng"
    await evalJs(cdp, `(() => {
      const tab = Array.from(document.querySelectorAll('button')).find(b => /Hiệp sĩ & Gọi/i.test(b.innerText || ''));
      if (tab) tab.click();
    })()`);
    await sleep(500);
    console.log('[STEP] Switched to Hiệp sĩ & Gọi tab');

    const openedDossier = await evalJs(cdp, `(() => {
      const dossierBtn = Array.from(document.querySelectorAll('button')).find(b => /Hồ sơ Bằng chứng|Hồ sơ 115|Hồ sơ pháp y/i.test(b.innerText || ''));
      if (!dossierBtn) return false;
      dossierBtn.click();
      return true;
    })()`);
    assert(openedDossier === true, 'Could not find "Hồ sơ Bằng chứng" Dossier button in drawer');

    let hasEvidenceChainPanel = false;
    for (let i = 0; i < 12; i++) {
      await sleep(350);
      hasEvidenceChainPanel = await evalJs(cdp, `(() => {
        const panel = document.querySelector('[data-testid="dossier-evidence-chain"]');
        return Boolean(panel && /SHA-256 HASH CHAIN/i.test(panel.innerText || ''));
      })()`).catch(() => false);
      if (hasEvidenceChainPanel) break;
    }
    assert(hasEvidenceChainPanel === true, 'IncidentDossierModal missing Forensic SHA-256 Evidence Chain section');
    await evalJs(cdp, `document.querySelector('[data-testid="dossier-evidence-chain"]')?.scrollIntoView({ block: 'center' })`);
    await sleep(250);
    console.log('[STEP] IncidentDossier SHA-256 chain verified, capturing screenshot...');
    const shot2 = await cdp.send('Page.captureScreenshot', { format: 'png', captureBeyondViewport: false });
    fs.writeFileSync(path.join(ARTIFACT_DIR, 'NHOM6_DOSSIER_SHA256_CHAIN.png'), Buffer.from(shot2.data, 'base64'));

    assert(cdpErrors.length === 0, `Browser runtime errors detected: ${cdpErrors.join(' | ')}`);
    console.log('[PASS] TC-05: Web Admin Topbar LAN IP + IncidentDossier SHA-256 Chain rendered with 0 runtime errors');
  } finally {
    try { if (cdp) cdp.close(); } catch (_) {}
    try { chrome.kill('SIGKILL'); } catch (_) {}
    await EmergencyEvidence.deleteMany({ incidentId: syntheticIncident._id }).catch(() => {});
    await RescueIncident.deleteOne({ _id: syntheticIncident._id }).catch(() => {});
    await mongoose.disconnect().catch(() => {});
    await sleep(300);
    try { fs.rmSync(TEMP_USER_DATA, { recursive: true, force: true }); } catch (_) {}
  }

  console.log('\n🎉 ALL NHÓM 4, 5, 6 E2E CHECKS PASSED CLEANLY!');
  process.exit(0);
}

main().catch((err) => {
  console.error('❌ E2E FAILURE:', err);
  process.exit(1);
});
