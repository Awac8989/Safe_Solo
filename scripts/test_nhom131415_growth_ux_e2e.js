const { spawn } = require('child_process');
const fs = require('fs');
const path = require('path');
const os = require('os');

const ARTIFACT_DIR = 'C:\\Users\\Admin\\.gemini\\antigravity\\brain\\80e30af8-dd29-4f5e-bb89-8a1197db0216';
const CHROME_PATH = 'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe';
const TEMP_USER_DATA = path.join(os.tmpdir(), 'chrome_nhom131415_e2e_' + Date.now());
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
  if (res.exceptionDetails) {
    throw new Error(`JS Exception: ${res.exceptionDetails.text || JSON.stringify(res.exceptionDetails)}`);
  }
  return res.result?.value;
}

async function loginAdmin(email, password) {
  const res = await fetch(`${API_URL}/admin/auth/login`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'x-api-key': API_KEY },
    body: JSON.stringify({ email, password }),
  });
  const payload = await res.json();
  const auth = payload.data || payload;
  assert(res.ok && auth.token, `Admin login failed: ${JSON.stringify(payload)}`);
  return auth;
}

async function main() {
  console.log('================================================================================');
  console.log('   TEST NHOM 13, 14 & 15 — READINESS, PERSONA, DRILL, DIGEST, INVITE & IMPACT  ');
  console.log('================================================================================\n');

  const adminAuth = await loginAdmin('admin@safesolo.vn', 'admin123');
  const usersRes = await fetch(`${API_URL}/admin/users`, {
    headers: { 'x-api-key': API_KEY, Authorization: `Bearer ${adminAuth.token}` },
  });
  const usersJson = await usersRes.json();
  const demoUser = (usersJson.data || []).find((u) => u.phone === '0908889999') || (usersJson.data || [])[0];
  assert(demoUser && demoUser.id, 'No demo user found in /admin/users');
  const userId = demoUser.id;

  // =========================================================================
  // TC-01: NHOM 13 — Persona Preset, Safety Readiness, Favorite Routes & Share Telegram
  // =========================================================================
  const personaRes = await fetch(`${API_URL}/users/${userId}/apply-persona`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'x-api-key': API_KEY, 'x-user-id': userId },
    body: JSON.stringify({ personaType: 'NIGHT_SHIFT' }),
  });
  const personaJson = await personaRes.json();
  assert(personaRes.ok && personaJson.success, `apply-persona failed: ${JSON.stringify(personaJson)}`);
  assert(personaJson.data?.appliedConfig?.timerIntervalMinutes === 480, `Expected 480m for NIGHT_SHIFT, got ${JSON.stringify(personaJson.data)}`);
  assert(personaJson.data?.readiness?.items?.length === 6, 'Expected 6 readiness pillars');

  const favSaveRes = await fetch(`${API_URL}/users/${userId}/favorite-routes`, {
    method: 'PUT',
    headers: { 'Content-Type': 'application/json', 'x-api-key': API_KEY, 'x-user-id': userId },
    body: JSON.stringify({
      routes: [
        { label: 'Công ty -> Nhà trọ Q7 (25p)', destinationLabel: 'Chung cư Sunrise City Q7', durationMinutes: 25, travelMode: 'CAR_TAXI', defaultProvider: 'GrabCar' },
        { label: 'TDMU -> Ký túc xá (15p)', destinationLabel: 'KTX Thủ Dầu Một', durationMinutes: 15, travelMode: 'WALKING' },
      ],
    }),
  });
  const favSaveJson = await favSaveRes.json();
  assert(favSaveRes.ok && favSaveJson.data?.length === 2, `Save favorite routes failed: ${JSON.stringify(favSaveJson)}`);

  const startJourneyRes = await fetch(`${API_URL}/journeys/start`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'x-api-key': API_KEY, 'x-user-id': userId },
    body: JSON.stringify({
      destinationLabel: 'Chung cư Sunrise City Q7',
      durationMinutes: 25,
      travelMode: 'CAR_TAXI',
      rideInfo: { licensePlate: '51K-882.19', transportProvider: 'GrabCar', driverOrCompanionName: 'Nguyễn Văn Tài' },
    }),
  });
  const startJourneyJson = await startJourneyRes.json();
  assert(startJourneyRes.ok && startJourneyJson.data?.id, `Start journey failed: ${JSON.stringify(startJourneyJson)}`);

  const shareTgRes = await fetch(`${API_URL}/journeys/${startJourneyJson.data.id}/share-telegram`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'x-api-key': API_KEY, 'x-user-id': userId },
    body: JSON.stringify({ publicWebBaseUrl: BASE_URL }),
  });
  const shareTgJson = await shareTgRes.json();
  assert(shareTgRes.ok && shareTgJson.data?.publicUrl?.includes(`/journey/${startJourneyJson.data.shareToken}`), `Expected /journey/:token publicUrl, got ${JSON.stringify(shareTgJson)}`);
  assert(shareTgJson.data.message.includes('51K-882.19'), 'Share message missing license plate');

  // Finish test journey cleanly
  await fetch(`${API_URL}/journeys/${startJourneyJson.data.id}/finish`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'x-api-key': API_KEY, 'x-user-id': userId },
  });
  console.log('[PASS] TC-01 (Nhóm 13): NIGHT_SHIFT preset applied (480m), 2 favorite routes saved & journey Telegram share emitted /journey/:token + 51K-882.19');

  // =========================================================================
  // TC-02: NHOM 14 — Safe SOS Dry-Run Drill + Weekly Family Digest + 10 Badges
  // =========================================================================
  const drillRes = await fetch(`${API_URL}/users/${userId}/complete-drill`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'x-api-key': API_KEY, 'x-user-id': userId },
    body: JSON.stringify({ stepsCompleted: 3 }),
  });
  const drillJson = await drillRes.json();
  assert(drillRes.ok && drillJson.data?.badgeUnlocked === 'sos_drill_master', `Complete drill failed: ${JSON.stringify(drillJson)}`);
  const drillItem = (drillJson.data?.readiness?.items || []).find((i) => i.key === 'sos_drill');
  assert(drillItem && drillItem.completed === true, 'sos_drill pillar not marked completed');

  const digestRes = await fetch(`${API_URL}/users/${userId}/weekly-digest`, {
    headers: { 'x-api-key': API_KEY, 'x-user-id': userId },
  });
  const digestJson = await digestRes.json();
  assert(digestRes.ok && digestJson.data?.badgeProgress?.length === 10, `Expected 10 badges in weekly digest: ${JSON.stringify(digestJson)}`);
  assert(digestJson.data.shareableFamilyMessage.includes('Báo Cáo Tuần Bình An'), 'Missing Vietnamese family digest message');

  const sendDigestRes = await fetch(`${API_URL}/users/${userId}/weekly-digest/send-telegram`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'x-api-key': API_KEY, 'x-user-id': userId },
    body: JSON.stringify({}),
  });
  const sendDigestJson = await sendDigestRes.json();
  assert(sendDigestRes.ok && sendDigestJson.data?.sent === true, `send-telegram digest failed: ${JSON.stringify(sendDigestJson)}`);
  console.log(`[PASS] TC-02 (Nhóm 14): 30s SOS Dry-Run Drill unlocked sos_drill_master, Readiness=${digestJson.data.safetyReadinessScore}%, 10 badges & Weekly Family Digest sent!`);

  // =========================================================================
  // TC-03: NHOM 15A — Viral Zero-Login Guardian Invite /invite/$code + Soft Pulse
  // =========================================================================
  const inviteCreateRes = await fetch(`${API_URL}/guardians/invite-link`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'x-api-key': API_KEY, 'x-user-id': userId },
    body: JSON.stringify({
      relationHint: 'Bố / Mẹ',
      customNote: 'Con sống một mình trên Sài Gòn, mẹ bấm xác nhận để SafeSolo báo bình an mỗi tuần nhé!',
      publicWebBaseUrl: BASE_URL,
    }),
  });
  const inviteCreateJson = await inviteCreateRes.json();
  assert(inviteCreateRes.ok && inviteCreateJson.data?.inviteCode, `Create invite link failed: ${JSON.stringify(inviteCreateJson)}`);
  const inviteCode = inviteCreateJson.data.inviteCode;

  const cdpPort = 9318;
  const chrome = spawn(
    CHROME_PATH,
    [
      `--remote-debugging-port=${cdpPort}`,
      '--headless=new',
      '--disable-gpu',
      '--no-sandbox',
      '--window-size=1280,900',
      `--user-data-dir=${TEMP_USER_DATA}`,
      'about:blank',
    ],
    { stdio: 'ignore' },
  );

  let cdp;
  const consoleErrors = [];
  const jsExceptions = [];
  const httpErrors = [];

  try {
    const wsUrl = await waitForPort(cdpPort);
    cdp = new CdpClient(wsUrl);
    await cdp.connect();
    await cdp.send('Page.enable');
    await cdp.send('Runtime.enable');
    await cdp.send('Network.enable');

    cdp.on('Runtime.consoleAPICalled', (p) => {
      if (p.type === 'error') consoleErrors.push(p.args.map((a) => a.value || a.description).join(' '));
    });
    cdp.on('Runtime.exceptionThrown', (p) => {
      jsExceptions.push(p.exceptionDetails?.text || 'Uncaught exception');
    });
    cdp.on('Network.responseReceived', (p) => {
      if (p.response.status >= 400 && !p.response.url.includes('favicon')) {
        httpErrors.push(`${p.response.status} ${p.response.url}`);
      }
    });

    // Zero-login public navigation to /invite/$code
    await cdp.send('Page.navigate', { url: `${BASE_URL}/invite/${inviteCode}` });
    let loadedForm = false;
    for (let i = 0; i < 20; i++) {
      await sleep(350);
      loadedForm = await evalJs(cdp, `Boolean(document.querySelector('[data-testid="invite-accept-btn"]'))`).catch(() => false);
      if (loadedForm) break;
    }
    assert(loadedForm, `Public /invite/${inviteCode} did not render accept form without login`);

    // Fill guardian name & phone via native React value setter and click Accept
    await evalJs(
      cdp,
      `(() => {
        const setVal = (sel, val) => {
          const el = document.querySelector(sel);
          const setter = Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, 'value').set;
          setter.call(el, val);
          el.dispatchEvent(new Event('input', { bubbles: true }));
        };
        setVal('[data-testid="invite-name-input"]', 'Mẹ Trần Thị Mai');
        setVal('[data-testid="invite-phone-input"]', '0901112222');
      })()`,
    );
    await sleep(250);
    await evalJs(cdp, `document.querySelector('[data-testid="invite-accept-btn"]')?.click()`);

    let verifiedRendered = false;
    for (let i = 0; i < 20; i++) {
      await sleep(350);
      verifiedRendered = await evalJs(cdp, `Boolean(document.querySelector('[data-testid="invite-verified-card"]'))`).catch(() => false);
      if (verifiedRendered) break;
    }
    assert(verifiedRendered, 'Verified guardian confirmation card did not render after 1-tap accept');
    await sleep(400);

    const shot15 = await cdp.send('Page.captureScreenshot', { format: 'png' });
    fs.writeFileSync(path.join(ARTIFACT_DIR, 'NHOM15_PUBLIC_GUARDIAN_INVITE.png'), Buffer.from(shot15.data, 'base64'));

    // Verify safety-readiness now counts verified guardian >= 1
    const readinessAfterRes = await fetch(`${API_URL}/users/${userId}/safety-readiness`, {
      headers: { 'x-api-key': API_KEY, 'x-user-id': userId },
    });
    const readinessAfterJson = await readinessAfterRes.json();
    assert(readinessAfterJson.data?.verifiedGuardiansCount >= 1, `Expected verifiedGuardiansCount >= 1, got ${JSON.stringify(readinessAfterJson.data)}`);

    // Verify 1-Second Soft Pulse
    const pulseRes = await fetch(`${API_URL}/guardians/soft-pulse`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'x-api-key': API_KEY, 'x-user-id': userId },
      body: JSON.stringify({ message: 'Con mới về tới nhà an toàn rồi nè 🏡' }),
    });
    const pulseJson = await pulseRes.json();
    assert(pulseRes.ok && pulseJson.data?.sent === true, `Soft pulse failed: ${JSON.stringify(pulseJson)}`);
    console.log(`[PASS] TC-03 (Nhóm 15A): Zero-login /invite/${inviteCode} verified guardian (VERIFIED count=${readinessAfterJson.data.verifiedGuardiansCount}) & Soft Pulse sent! Captured NHOM15_PUBLIC_GUARDIAN_INVITE.png`);

    // =========================================================================
    // TC-04: NHOM 15B — Public Community Safety Impact Summary
    // =========================================================================
    const impactRes = await fetch(`${API_URL}/community/impact-summary`, {
      headers: { 'x-api-key': API_KEY },
    });
    const impactJson = await impactRes.json();
    assert(impactRes.ok && impactJson.success, `Community impact summary failed: ${JSON.stringify(impactJson)}`);
    assert(typeof impactJson.data?.readyAedCount === 'number' && Array.isArray(impactJson.data?.topContributors), `Invalid impact payload: ${JSON.stringify(impactJson.data)}`);
    console.log(`[PASS] TC-04 (Nhóm 15B): Community Impact Summary live (verifiedHazards=${impactJson.data.verifiedHazardsCount}, readyAED=${impactJson.data.readyAedCount}, completedRescues=${impactJson.data.completedRescuesCount}, topHeroes=${impactJson.data.topContributors.length})`);

    assert(consoleErrors.length === 0, `Console errors: ${consoleErrors.join('; ')}`);
    assert(jsExceptions.length === 0, `JS exceptions: ${jsExceptions.join('; ')}`);
    assert(httpErrors.length === 0, `HTTP errors: ${httpErrors.join('; ')}`);

    // Restore GENERAL_SOLO preset for clean defense stage
    await fetch(`${API_URL}/users/${userId}/apply-persona`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'x-api-key': API_KEY, 'x-user-id': userId },
      body: JSON.stringify({ personaType: 'GENERAL_SOLO' }),
    });

    console.log('\n🎉 ALL NHÓM 13, 14 & 15 GROWTH & UX E2E TESTS PASSED (0 Browser/HTTP Errors)!');
  } finally {
    if (cdp) cdp.close();
    chrome.kill();
    try { fs.rmSync(TEMP_USER_DATA, { recursive: true, force: true }); } catch (_) {}
  }
}

main().catch((err) => {
  console.error('❌ NHOM 13-15 E2E FAILED:', err);
  process.exit(1);
});
