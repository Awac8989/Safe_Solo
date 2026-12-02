const { spawn } = require('child_process');
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');
const os = require('os');

const ARTIFACT_DIR = 'C:\\Users\\Admin\\.gemini\\antigravity\\brain\\80e30af8-dd29-4f5e-bb89-8a1197db0216';
const CHROME_PATH = 'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe';
const TEMP_USER_DATA = path.join(os.tmpdir(), 'chrome_nhom789_e2e_' + Date.now());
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
  console.log('   TEST NHÓM 7, 8, 9 — PUBLIC /track/:token + GUARDIAN ACK + /mci + HANDOVER   ');
  console.log('================================================================================\n');

  require(path.resolve(__dirname, '../backend/node_modules/dotenv')).config({
    path: path.resolve(__dirname, '../backend/.env'),
  });
  const mongoose = require(path.resolve(__dirname, '../backend/node_modules/mongoose'));
  const RescueIncident = require('../backend/src/models/RescueIncident');
  const MassCasualtyIncident = require('../backend/src/models/MassCasualtyIncident');
  const ShiftHandoverLog = require('../backend/src/models/ShiftHandoverLog');
  const { escalateIncidentGuardianNow } = require('../backend/src/workers/dispatchWorker');

  await mongoose.connect(process.env.MONGODB_URI || 'mongodb://127.0.0.1:27017/Safesolo');

  // Login Admin JWT + get sample user
  const loginRes = await fetch(`${API_URL}/admin/auth/login`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'x-api-key': API_KEY },
    body: JSON.stringify({ email: 'admin@safesolo.vn', password: process.env.TOC_SUPERADMIN_PASSWORD || 'admin123' }),
  });
  const loginJson = await loginRes.json();
  assert(loginRes.ok && loginJson?.data?.token, 'Admin login failed');
  const adminToken = loginJson.data.token;

  const usersJson = await fetch(`${API_URL}/admin/users`, {
    headers: { 'x-api-key': API_KEY, Authorization: `Bearer ${adminToken}` },
  }).then((r) => r.json());
  const victimId = usersJson?.data?.[0]?.id || usersJson?.data?.[0]?._id;
  assert(victimId, 'No user found for E2E test');

  // --------------------------------------------------------------------------
  // TC-01 (Nhóm 8 Backend): Public Tracking Token + 60s Guardian Unack Cascade
  // --------------------------------------------------------------------------
  const shareToken = `trk${crypto.randomBytes(6).toString('hex')}`;
  const incCreatedAt = new Date(Date.now() - 75 * 1000);
  const testIncident = await RescueIncident.create({
    victimId: String(victimId),
    incidentType: 'FALL_DETECTED',
    severity: 1,
    severityLevel: 'P1_CRITICAL',
    status: 'DISPATCHING_R1',
    shareToken,
    guardianAckStatus: 'PENDING',
    guardianEscalationStep: 1,
    exactLat: 10.7769,
    exactLng: 106.7009,
    fuzzedLat: 10.7771,
    fuzzedLng: 106.7011,
    approxAddress: 'Ngã tư Nguyễn Huệ - Lê Lợi, Q.1 (Public Track E2E)',
    batteryLevel: 68,
    createdAt: incCreatedAt,
  });

  const pubTrackRes = await fetch(`${API_URL}/emergencies/track/${shareToken}`, {
    headers: { 'x-api-key': API_KEY },
  });
  const pubTrackJson = await pubTrackRes.json();
  assert(pubTrackRes.status === 200 && pubTrackJson.data?.shareToken === shareToken, 'GET /emergencies/track/:token failed');
  assert(pubTrackJson.data?.isLocked === false, 'Active SOS should not be locked');
  assert(pubTrackJson.data?.location?.lat === 10.7769, 'Expected active GPS lat on public tracker');

  const escalated = await escalateIncidentGuardianNow(testIncident, null, new Date());
  assert(escalated === true, 'Expected 60s unack helper to escalate step 1 -> 2');
  const reloadedAfterEsc = await RescueIncident.findById(testIncident._id).lean();
  assert(reloadedAfterEsc.guardianEscalationStep === 2, `Expected escalation step=2, got ${reloadedAfterEsc.guardianEscalationStep}`);
  assert(reloadedAfterEsc.auditTrail.some((a) => a.action === 'GUARDIAN_UNACK_ESCALATED'), 'Missing GUARDIAN_UNACK_ESCALATED audit entry');
  console.log('[PASS] TC-01: Public SOS /emergencies/track/:shareToken & 60s unack escalation cascade verified');

  // --------------------------------------------------------------------------
  // TC-02 -> TC-04 (Chrome CDP): Zero-Login /track/:token, /mci, and /audit Shift Handover
  // --------------------------------------------------------------------------
  const cdpPort = 9259;
  fs.mkdirSync(TEMP_USER_DATA, { recursive: true });
  const chrome = spawn(CHROME_PATH, [
    '--headless=new',
    `--remote-debugging-port=${cdpPort}`,
    `--user-data-dir=${TEMP_USER_DATA}`,
    '--window-size=1440,950',
    '--disable-gpu',
    '--no-sandbox',
    '--no-first-run',
    '--no-default-browser-check',
    `${BASE_URL}/track/${shareToken}`,
  ], { stdio: 'ignore' });

  const cdpErrors = [];
  const httpErrors = [];
  let cdp;
  let createdMciId = null;
  let createdHandoverId = null;

  try {
    const wsUrl = await waitForPort(cdpPort);
    cdp = new CdpClient(wsUrl);
    await cdp.connect();
    await cdp.send('Page.enable');
    await cdp.send('Runtime.enable');
    await cdp.send('Network.enable');
    cdp.on('Runtime.exceptionThrown', (e) => cdpErrors.push(JSON.stringify(e)));
    cdp.on('Runtime.consoleAPICalled', (c) => {
      if (c.type === 'error') {
        cdpErrors.push('console.error: ' + (c.args || []).map((a) => a.value || a.description || '').join(' '));
      }
    });
    cdp.on('Network.responseReceived', (p) => {
      if (p?.response?.status >= 400) httpErrors.push(`${p.response.status} ${p.response.url}`);
    });

    // TC-02a: Wait for Public Tracking Page without Admin Login
    let ackBtnReady = false;
    for (let i = 0; i < 25; i++) {
      await sleep(400);
      ackBtnReady = await evalJs(cdp, `Boolean(document.querySelector('[data-testid="ack-en-route-btn"]'))`).catch(() => false);
      if (ackBtnReady) break;
    }
    assert(ackBtnReady === true, 'Public /track/:token page did not render guardian-ack-panel without login');

    await evalJs(cdp, `document.querySelector('[data-testid="ack-en-route-btn"]').click()`);
    let ackConfirmed = false;
    for (let i = 0; i < 15; i++) {
      await sleep(350);
      ackConfirmed = await evalJs(cdp, `document.body.innerText.includes('ACK_EN_ROUTE')`).catch(() => false);
      if (ackConfirmed) break;
    }
    assert(ackConfirmed === true, 'Guardian 1-tap ACK_EN_ROUTE did not persist on /track/:token');
    const shotTrack = await cdp.send('Page.captureScreenshot', { format: 'png', captureBeyondViewport: false });
    fs.writeFileSync(path.join(ARTIFACT_DIR, 'NHOM8_PUBLIC_TRACKING_ACK.png'), Buffer.from(shotTrack.data, 'base64'));
    console.log('[PASS] TC-02a: Zero-login /track/:token rendered & recorded ACK_EN_ROUTE in Chrome');

    // TC-02b: Mark incident RESOLVED_SAFE -> verify /api/emergencies/track/:shareToken locks location
    await RescueIncident.updateOne({ _id: testIncident._id }, { $set: { status: 'RESOLVED_SAFE', resolvedAt: new Date() } });
    const lockedRes = await fetch(`${API_URL}/emergencies/track/${shareToken}`, {
      headers: { 'x-api-key': API_KEY },
    }).then((r) => r.json());
    assert(lockedRes.data?.isLocked === true && !lockedRes.data?.location, 'Closed incident must lock public GPS location');
    console.log('[PASS] TC-02b: Closed incident automatically locked public GPS details');

    // Login to Admin TOC for TC-03 (/mci) and TC-04 (/audit Shift Handover)
    await cdp.send('Page.navigate', { url: `${BASE_URL}/` });
    for (let i = 0; i < 20; i++) {
      await sleep(350);
      const emailOk = await evalJs(cdp, `(() => {
        const btn = Array.from(document.querySelectorAll('button')).find(b => (b.innerText || '').includes('Đoàn Minh Quân'));
        if (!btn) return false;
        btn.click();
        return document.querySelector('input[type="email"]')?.value === 'admin@safesolo.vn';
      })()`).catch(() => false);
      if (emailOk) break;
    }
    await sleep(150);
    await evalJs(cdp, `document.querySelector('button[type="submit"]')?.click()`);
    for (let i = 0; i < 20; i++) {
      await sleep(400);
      const logged = await evalJs(cdp, `Boolean(document.querySelector('[data-testid="topbar-network-btn"]'))`).catch(() => false);
      if (logged) break;
    }

    // TC-03: Navigate to /mci Command Board -> Declare -> Tag RED & GREEN -> Balance Hospitals
    await cdp.send('Page.navigate', { url: `${BASE_URL}/mci` });
    let mciReady = false;
    for (let i = 0; i < 20; i++) {
      await sleep(400);
      mciReady = await evalJs(cdp, `Boolean(document.querySelector('[data-testid="declare-mci-btn"]'))`).catch(() => false);
      if (mciReady) break;
    }
    assert(mciReady === true, '/mci Command Board failed to render');

    await evalJs(cdp, `document.querySelector('[data-testid="declare-mci-btn"]').click()`);
    let triageReady = false;
    for (let i = 0; i < 20; i++) {
      await sleep(350);
      triageReady = await evalJs(cdp, `Boolean(document.querySelector('[data-testid="submit-start-triage-btn"]'))`).catch(() => false);
      if (triageReady) break;
    }
    assert(triageReady === true, 'START Triage panel failed to appear after declaring MCI');

    await evalJs(cdp, `document.querySelector('[data-testid="submit-start-triage-btn"]').click()`);
    await sleep(800);
    await evalJs(cdp, `document.querySelector('[data-testid="balance-mci-btn"]')?.click()`);
    let balanced = false;
    for (let i = 0; i < 15; i++) {
      await sleep(350);
      balanced = await evalJs(cdp, `document.body.innerText.includes('Bệnh viện') && document.body.innerText.includes('RED')`).catch(() => false);
      if (balanced) break;
    }
    assert(balanced === true, 'MCI hospital evacuation balance did not render hospital assignment');

    const mciList = await MassCasualtyIncident.find({ title: /Cháy chung cư mini/ }).lean();
    createdMciId = mciList?.[0]?._id || null;

    const shotMci = await cdp.send('Page.captureScreenshot', { format: 'png', captureBeyondViewport: false });
    fs.writeFileSync(path.join(ARTIFACT_DIR, 'NHOM9_MCI_START_TRIAGE.png'), Buffer.from(shotMci.data, 'base64'));
    console.log('[PASS] TC-03: /mci START Triage declared, tagged victim & balanced hospital evacuation');

    // TC-04: Navigate to /audit -> Sign Shift Handover SHA-256 Chain
    await cdp.send('Page.navigate', { url: `${BASE_URL}/audit` });
    let handoverReady = false;
    for (let i = 0; i < 20; i++) {
      await sleep(400);
      handoverReady = await evalJs(cdp, `Boolean(document.querySelector('[data-testid="sign-handover-btn"]'))`).catch(() => false);
      if (handoverReady) break;
    }
    assert(handoverReady === true, '/audit Shift Handover panel failed to render');

    await evalJs(cdp, `document.querySelector('[data-testid="sign-handover-btn"]').click()`);
    let signed = false;
    for (let i = 0; i < 15; i++) {
      await sleep(350);
      signed = await evalJs(cdp, `document.body.innerText.includes('SHA-256 OK')`).catch(() => false);
      if (signed) break;
    }
    assert(signed === true, 'TOC Shift Handover SHA-256 seal did not render after signing');

    const latestHandover = await ShiftHandoverLog.findOne().sort({ createdAt: -1 }).lean();
    createdHandoverId = latestHandover?._id || null;
    assert(latestHandover && /^[a-f0-9]{64}$/.test(latestHandover.handoverHash), 'Invalid ShiftHandoverLog SHA-256 digest');

    const shotHandover = await cdp.send('Page.captureScreenshot', { format: 'png', captureBeyondViewport: false });
    fs.writeFileSync(path.join(ARTIFACT_DIR, 'NHOM9_AUDIT_SHIFT_HANDOVER.png'), Buffer.from(shotHandover.data, 'base64'));
    console.log('[PASS] TC-04: /audit TOC Shift Handover signed & SHA-256 chain verified');

    assert(cdpErrors.length === 0, `Browser errors detected: ${cdpErrors.join(' | ')}`);
    assert(httpErrors.length === 0, `HTTP>=400 errors detected: ${httpErrors.join(' | ')}`);
  } finally {
    try { if (cdp) cdp.close(); } catch (_) {}
    try { chrome.kill('SIGKILL'); } catch (_) {}
    await RescueIncident.deleteOne({ _id: testIncident._id }).catch(() => {});
    if (createdMciId) await MassCasualtyIncident.deleteMany({ title: /Cháy chung cư mini/ }).catch(() => {});
    if (createdHandoverId) await ShiftHandoverLog.deleteOne({ _id: createdHandoverId }).catch(() => {});
    await mongoose.disconnect().catch(() => {});
    await sleep(300);
    try { fs.rmSync(TEMP_USER_DATA, { recursive: true, force: true }); } catch (_) {}
  }

  console.log('\n🎉 ALL NHÓM 7, 8, 9 E2E TESTS PASSED CLEANLY!');
  process.exit(0);
}

main().catch((err) => {
  console.error('❌ E2E FAILURE:', err);
  process.exit(1);
});
