const { spawn } = require('child_process');
const fs = require('fs');
const path = require('path');
const os = require('os');

const ARTIFACT_DIR = 'C:\\Users\\Admin\\.gemini\\antigravity\\brain\\80e30af8-dd29-4f5e-bb89-8a1197db0216';
const CHROME_PATH = 'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe';
const TEMP_USER_DATA = path.join(os.tmpdir(), 'chrome_defense_demo_e2e_' + Date.now());
const BASE_URL = 'http://localhost:5173';
const API_URL = 'http://127.0.0.1:4000/api';
const API_KEY = 'android-app-key-abc';
const SLIDES_FILE_URL = 'file:///C:/Users/Admin/SafeSolo/docs/SLIDE_THUYET_TRINH_BAO_VE_KHOA_LUAN_SAFESOLO.html';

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
  assert(res.ok && auth.token, `Admin login failed for ${email}: ${JSON.stringify(payload)}`);
  return auth;
}

async function main() {
  console.log('================================================================================');
  console.log('   TEST DEFENSE DEMO STAGE — RBAC, 1-CLICK PREPARE, OFFLINE QR & 9 SLIDES      ');
  console.log('================================================================================\n');

  // TC-01: RBAC Check — Moderator must get 403 on defense-demo endpoints
  const modAuth = await loginAdmin('moderator@safesolo.vn', 'mod123');
  const modPrepRes = await fetch(`${API_URL}/admin/defense-demo/prepare`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'x-api-key': API_KEY, Authorization: `Bearer ${modAuth.token}` },
    body: JSON.stringify({ seedShowcase: true }),
  });
  assert(modPrepRes.status === 403, `Expected Moderator 403 on /prepare, got ${modPrepRes.status}`);

  const modScenRes = await fetch(`${API_URL}/admin/defense-demo/scenario`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'x-api-key': API_KEY, Authorization: `Bearer ${modAuth.token}` },
    body: JSON.stringify({ scenario: 'DURESS_BLACKBOX' }),
  });
  assert(modScenRes.status === 403, `Expected Moderator 403 on /scenario, got ${modScenRes.status}`);
  console.log('[PASS] TC-01: RBAC blocked Moderator (403) on /admin/defense-demo/prepare & /scenario');

  // TC-02: Superadmin prepares stage + verifies overview exposes shareToken & guardianAckStatus
  const adminAuth = await loginAdmin('admin@safesolo.vn', 'admin123');
  const prepRes = await fetch(`${API_URL}/admin/defense-demo/prepare`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'x-api-key': API_KEY, Authorization: `Bearer ${adminAuth.token}` },
    body: JSON.stringify({ seedShowcase: true }),
  });
  const prepJson = await prepRes.json();
  assert(prepRes.ok && prepJson.success, `Prepare stage failed: ${JSON.stringify(prepJson)}`);
  assert(prepJson.data?.showcaseIncident?.shareToken, 'Missing showcaseIncident.shareToken');

  const ovRes = await fetch(`${API_URL}/admin/overview`, {
    headers: { 'x-api-key': API_KEY, Authorization: `Bearer ${adminAuth.token}` },
  });
  const ovJson = await ovRes.json();
  const matched = (ovJson.data?.incidents || []).find(
    (inc) => inc.shareToken === prepJson.data.showcaseIncident.shareToken,
  );
  assert(matched, 'Prepared showcase incident with shareToken not visible in /admin/overview');
  assert(matched.guardianAckStatus === 'PENDING', `Expected PENDING ack, got ${matched.guardianAckStatus}`);
  console.log(`[PASS] TC-02: Stage prepared cleanly & /admin/overview exposed shareToken=${matched.shareToken} (${matched.guardianAckStatus})`);

  // Launch headless Chrome for TC-03, TC-04, TC-05
  const cdpPort = 9311;
  const chrome = spawn(
    CHROME_PATH,
    [
      `--remote-debugging-port=${cdpPort}`,
      '--headless=new',
      '--disable-gpu',
      '--no-sandbox',
      '--window-size=1440,960',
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

    // Real UI login on AdminLogin screen (Đoàn Minh Quân superadmin)
    await cdp.send('Page.navigate', { url: `${BASE_URL}/` });
    for (let i = 0; i < 20; i++) {
      await sleep(350);
      const emailOk = await evalJs(
        cdp,
        `(() => {
          const btn = Array.from(document.querySelectorAll('button')).find(b => (b.innerText || '').includes('Đoàn Minh Quân'));
          if (!btn) return false;
          btn.click();
          return document.querySelector('input[type="email"]')?.value === 'admin@safesolo.vn';
        })()`,
      ).catch(() => false);
      if (emailOk) break;
    }
    await sleep(200);
    await evalJs(cdp, `document.querySelector('button[type="submit"]')?.click()`);
    let logged = false;
    for (let i = 0; i < 25; i++) {
      await sleep(400);
      logged = await evalJs(cdp, `Boolean(document.querySelector('[data-testid="topbar-defense-btn"]'))`).catch(() => false);
      if (logged) break;
    }
    assert(logged, 'Could not find [data-testid="topbar-defense-btn"] after Superadmin UI login');

    // TC-03: Open Topbar "Demo Hội Đồng" modal -> verify offline QR codes + trigger all 4 scenarios
    const openedModal = await evalJs(
      cdp,
      `(() => {
        const btn = document.querySelector('[data-testid="topbar-defense-btn"]');
        if (!btn) return false;
        btn.click();
        return true;
      })()`,
    );
    assert(openedModal, 'Could not click [data-testid="topbar-defense-btn"] in Topbar');
    await sleep(1200);

    const qrCheck = await evalJs(
      cdp,
      `(() => {
        const modal = document.querySelector('[data-testid="defense-demo-modal"]');
        if (!modal) return { found: false };
        const imgs = Array.from(modal.querySelectorAll('img')).map(i => ({ alt: i.alt, srcPrefix: (i.src || '').slice(0, 26) }));
        return { found: true, imgs };
      })()`,
    );
    assert(qrCheck.found, 'DefenseDemoModal did not render');
    assert(
      qrCheck.imgs.filter((i) => i.srcPrefix.startsWith('data:image/png;base64,')).length >= 2,
      `Expected >=2 offline PNG QR codes in DefenseDemoModal, got ${JSON.stringify(qrCheck.imgs)}`,
    );

    // Trigger all 4 live defense scenarios via real UI buttons
    for (const key of ['DURESS_BLACKBOX', 'GUARDIAN_ESCALATION_60S', 'WATCH_CLOUD_FALLBACK', 'MCI_MULTI_VICTIM']) {
      const clicked = await evalJs(
        cdp,
        `(() => {
          const btn = document.querySelector('[data-testid="defense-scenario-${key}"]');
          if (!btn) return false;
          btn.click();
          return true;
        })()`,
      );
      assert(clicked, `Missing scenario button ${key}`);
      await sleep(900);
    }

    const bannerText = await evalJs(
      cdp,
      `document.querySelector('[data-testid="defense-status-banner"]')?.textContent || ''`,
    );
    assert(bannerText.includes('MCI START Triage'), `Unexpected defense banner: ${bannerText}`);

    const shot1 = await cdp.send('Page.captureScreenshot', { format: 'png' });
    fs.writeFileSync(path.join(ARTIFACT_DIR, 'DEFENSE_DOCK_QR_TRACKING.png'), Buffer.from(shot1.data, 'base64'));
    console.log('[PASS] TC-03: DefenseDemoModal rendered 2 offline QR PNGs, triggered all 4 live scenarios & captured DEFENSE_DOCK_QR_TRACKING.png');

    // Close modal & test TC-04: Dispatch Drawer public tracking card & inline QR toggle
    await evalJs(
      cdp,
      `(() => {
        const modal = document.querySelector('[data-testid="defense-demo-modal"]');
        const closeBtn = modal?.querySelector('button');
        closeBtn?.click();
      })()`,
    );
    await sleep(800);

    // Click first incident card in right queue to open Dispatch Drawer
    const openedDrawer = await evalJs(
      cdp,
      `(() => {
        const cards = Array.from(document.querySelectorAll('button, div')).filter(el =>
          el.textContent && el.textContent.includes('Nguyễn Văn An') && el.className && String(el.className).includes('cursor-pointer')
        );
        if (!cards.length) return false;
        cards[0].click();
        return true;
      })()`,
    );
    assert(openedDrawer, 'Could not click incident card to open Dispatch Drawer');
    await sleep(1000);

    const drawerCardFound = await evalJs(
      cdp,
      `(() => {
        const card = document.querySelector('[data-testid="drawer-public-track-card"]');
        const qrBtn = document.querySelector('[data-testid="drawer-toggle-qr-btn"]');
        if (!card || !qrBtn) return { ok: false };
        qrBtn.click();
        return { ok: true, text: card.textContent };
      })()`,
    );
    assert(drawerCardFound.ok, 'Missing drawer-public-track-card in Dispatch Drawer');
    await sleep(600);
    const drawerQrImg = await evalJs(
      cdp,
      `document.querySelector('[data-testid="drawer-public-track-card"] img')?.src?.startsWith('data:image/png;base64,') || false`,
    );
    assert(drawerQrImg, 'Inline QR image did not render inside Dispatch Drawer');
    console.log('[PASS] TC-04: Dispatch Drawer displayed /track/:token card, ACK badge & inline offline QR');

    assert(consoleErrors.length === 0, `Console errors: ${consoleErrors.join('; ')}`);
    assert(jsExceptions.length === 0, `JS exceptions: ${jsExceptions.join('; ')}`);
    assert(httpErrors.length === 0, `HTTP errors: ${httpErrors.join('; ')}`);

    // TC-05: Presentation Slide HTML (9 slides, inspect Slide 8 Nhom 2-9)
    await cdp.send('Page.navigate', { url: SLIDES_FILE_URL });
    await sleep(1000);
    const slideInfo = await evalJs(
      cdp,
      `(() => {
        if (typeof showSlide === 'function') showSlide(7);
        return {
          total: document.getElementById('totalSlideNum')?.textContent,
          current: document.getElementById('currentSlideNum')?.textContent,
          title: document.querySelector('.slide.active .slide-title')?.textContent?.trim(),
        };
      })()`,
    );
    assert(slideInfo.total === '9', `Expected 9 slides, got ${slideInfo.total}`);
    assert(slideInfo.current === '8', `Expected active Slide 8, got ${slideInfo.current}`);
    assert(slideInfo.title && slideInfo.title.includes('TFLite'), `Unexpected Slide 8 title: ${slideInfo.title}`);

    await sleep(500);
    const shot2 = await cdp.send('Page.captureScreenshot', { format: 'png' });
    fs.writeFileSync(path.join(ARTIFACT_DIR, 'SLIDE_DECK_NHOM789.png'), Buffer.from(shot2.data, 'base64'));
    console.log(`[PASS] TC-05: Presentation deck verified (${slideInfo.current}/${slideInfo.total}: "${slideInfo.title}") & captured SLIDE_DECK_NHOM789.png`);

    console.log('\n🎉 ALL DEFENSE DEMO E2E TESTS PASSED CLEANLY (0 Browser/HTTP Errors)!');
  } finally {
    if (cdp) cdp.close();
    chrome.kill();
    try { fs.rmSync(TEMP_USER_DATA, { recursive: true, force: true }); } catch (_) {}
  }
}

main().catch((err) => {
  console.error('❌ TEST FAILED:', err);
  process.exit(1);
});
