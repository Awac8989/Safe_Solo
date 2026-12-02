const { spawn } = require('child_process');
const fs = require('fs');
const path = require('path');
const os = require('os');

const ARTIFACT_DIR = 'C:\\Users\\Admin\\.gemini\\antigravity\\brain\\80e30af8-dd29-4f5e-bb89-8a1197db0216';
const CHROME_PATH = 'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe';
const TEMP_USER_DATA = path.join(os.tmpdir(), 'chrome_nhom101112_e2e_' + Date.now());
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
  assert(res.ok && auth.token, `Admin login failed for ${email}: ${JSON.stringify(payload)}`);
  return auth;
}

async function main() {
  console.log('================================================================================');
  console.log('   TEST NHOM 10, 11 & 12 — BREAK-GLASS, DEBRIEF/AED, PRANK STRIKE & SAFE RIDE  ');
  console.log('================================================================================\n');

  const adminAuth = await loginAdmin('admin@safesolo.vn', 'admin123');
  const modAuth = await loginAdmin('moderator@safesolo.vn', 'mod123');

  // Prepare clean defense stage so we have an active P1 showcase incident + real victimId
  const prepRes = await fetch(`${API_URL}/admin/defense-demo/prepare`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'x-api-key': API_KEY, Authorization: `Bearer ${adminAuth.token}` },
    body: JSON.stringify({ seedShowcase: true }),
  });
  const prepJson = await prepRes.json();
  assert(prepRes.ok && prepJson.success, `Prepare stage failed: ${JSON.stringify(prepJson)}`);

  const ovRes = await fetch(`${API_URL}/admin/overview`, {
    headers: { 'x-api-key': API_KEY, Authorization: `Bearer ${adminAuth.token}` },
  });
  const ovJson = await ovRes.json();
  const showcaseInc = (ovJson.data?.incidents || []).find(
    (i) => i.shareToken === prepJson.data?.showcaseIncident?.shareToken,
  ) || (ovJson.data?.incidents || [])[0];
  const incidentId = showcaseInc?.id;
  const victimId = showcaseInc?.userId || showcaseInc?.victimId;
  const victimName = showcaseInc?.name || showcaseInc?.victimName || 'Nguyễn Văn An';
  assert(incidentId && victimId, `Missing showcase incident id/userId in overview: ${JSON.stringify(showcaseInc)}`);

  // Owner configures AES-256 Vault with BOTH Break-Glass rescue fields AND strictly private secrets
  const vaultSaveRes = await fetch(`${API_URL}/vault`, {
    method: 'PUT',
    headers: {
      'Content-Type': 'application/json',
      'x-api-key': API_KEY,
      'x-user-id': victimId,
    },
    body: JSON.stringify({
      content: {
        homeAccess: {
          temporaryDoorCode: '882419#',
          spareKeyLocation: 'Quầy lễ tân Block B - Chị Hạnh giữ chìa dự phòng',
          buildingManagementPhone: '02839991111',
          entryNotes: 'Gọi bảo vệ sảnh trước khi lên tầng 12 căn B12-08',
        },
        petCare: {
          hasPets: true,
          petNames: 'Mèo Mướp & Chó Bông',
          feedingInstructions: 'Hạt Royal Canin ngăn tủ bếp dưới, nhờ chị Lan hàng xóm 0909111222',
        },
        utilitiesChecklist: {
          gasValveLocation: 'Van gas dưới kệ bếp từ, cầu dao tổng ngay cửa ra vào',
          medicalCardLocation: 'Thẻ BHYT trong ngăn kéo tủ đầu giường',
        },
        breakGlassPolicy: {
          allowTocOnP1: true,
          allowAssignedHeroOnP1: true,
          allowAckGuardian: true,
          autoExpireMinutes: 120,
        },
        passwords: [{ service: 'Vietcombank', secret: 'SUPER_SECRET_BANK_PIN_9999' }],
        assets: [{ label: 'Sổ tiết kiệm', value: '500_MILLION_PRIVATE' }],
      },
    }),
  });
  const vaultSaveJson = await vaultSaveRes.json();
  assert(vaultSaveRes.ok && vaultSaveJson.success, `PUT /api/vault failed: ${JSON.stringify(vaultSaveJson)}`);

  // RBAC test: Moderator must get 403 on Break-Glass
  const modBgRes = await fetch(`${API_URL}/vault/break-glass/${incidentId}`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'x-api-key': API_KEY,
      Authorization: `Bearer ${modAuth.token}`,
    },
    body: JSON.stringify({ reason: 'Moderator unauthorized attempt' }),
  });
  assert(modBgRes.status === 403, `Expected Moderator 403 on Break-Glass, got ${modBgRes.status}`);

  // Launch headless Chrome for full E2E UI verification
  const cdpPort = 9315;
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
  let cooledHeroId = null;
  let escalatedSosIncidentId = null;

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

    // Superadmin UI Login
    await cdp.send('Page.navigate', { url: `${BASE_URL}/` });
    for (let i = 0; i < 20; i++) {
      await sleep(350);
      const ok = await evalJs(
        cdp,
        `(() => {
          const btn = Array.from(document.querySelectorAll('button')).find(b => (b.innerText || '').includes('Đoàn Minh Quân'));
          if (!btn) return false;
          btn.click();
          return document.querySelector('input[type="email"]')?.value === 'admin@safesolo.vn';
        })()`,
      ).catch(() => false);
      if (ok) break;
    }
    await sleep(200);
    await evalJs(cdp, `document.querySelector('button[type="submit"]')?.click()`);
    let logged = false;
    for (let i = 0; i < 25; i++) {
      await sleep(400);
      logged = await evalJs(cdp, `Boolean(document.querySelector('[data-testid="topbar-defense-btn"]'))`).catch(() => false);
      if (logged) break;
    }
    assert(logged, 'Superadmin UI login did not reach Dashboard');

    // =========================================================================
    // TC-01: NHOM 10 — Break-Glass Vault in Dispatch Drawer + 410 GONE on close
    // =========================================================================
    await sleep(800);
    const openedDrawer = await evalJs(
      cdp,
      `(() => {
        const cards = Array.from(document.querySelectorAll('button, div')).filter(el =>
          el.textContent && el.textContent.includes(${JSON.stringify(victimName)}) && el.className && String(el.className).includes('cursor-pointer')
        );
        if (!cards.length) return false;
        cards[0].click();
        return true;
      })()`,
    );
    assert(openedDrawer, `Could not open Dispatch Drawer for ${victimName}`);
    await sleep(800);

    const clickedBg = await evalJs(
      cdp,
      `(() => {
        const btn = document.querySelector('[data-testid="drawer-break-glass-btn"]');
        if (!btn) return false;
        btn.scrollIntoView({ block: 'center' });
        btn.click();
        return true;
      })()`,
    );
    assert(clickedBg, 'Missing [data-testid="drawer-break-glass-btn"] inside Dispatch Drawer');

    let unlockedText = '';
    for (let i = 0; i < 15; i++) {
      await sleep(350);
      unlockedText = await evalJs(
        cdp,
        `(() => {
          const el = document.querySelector('[data-testid="drawer-break-glass-unlocked"]');
          if (el) el.scrollIntoView({ block: 'center' });
          return el ? el.textContent : '';
        })()`,
      );
      if (unlockedText.includes('882419#')) break;
    }
    assert(unlockedText.includes('882419#'), `Expected decrypted door code 882419#, got: ${unlockedText}`);
    assert(unlockedText.includes('Mèo Mướp'), `Expected petCare info in Break-Glass panel, got: ${unlockedText}`);
    assert(!unlockedText.includes('SUPER_SECRET_BANK_PIN_9999'), 'CRITICAL: Private passwords leaked into Break-Glass response!');
    assert(!unlockedText.includes('500_MILLION_PRIVATE'), 'CRITICAL: Private assets leaked into Break-Glass response!');

    await sleep(400);
    const shot10 = await cdp.send('Page.captureScreenshot', { format: 'png' });
    fs.writeFileSync(path.join(ARTIFACT_DIR, 'NHOM10_BREAK_GLASS_VAULT.png'), Buffer.from(shot10.data, 'base64'));

    // Verify immutable VAULT_BREAK_GLASS_OPENED audit log
    const bgLogsRes = await fetch(`${API_URL}/vault/break-glass/${incidentId}/logs`, {
      headers: { 'x-api-key': API_KEY, Authorization: `Bearer ${adminAuth.token}` },
    });
    const bgLogsJson = await bgLogsRes.json();
    const bgLogs = Array.isArray(bgLogsJson.data) ? bgLogsJson.data : (bgLogsJson.data?.logs || []);
    assert(bgLogsRes.ok && bgLogs.length >= 1, `Missing Break-Glass audit logs: ${JSON.stringify(bgLogsJson)}`);

    // Resolve incident and verify Break-Glass auto-locks with 410 GONE
    const resolveRes = await fetch(`${API_URL}/admin/incidents/${incidentId}/resolve`, {
      method: 'PATCH',
      headers: { 'Content-Type': 'application/json', 'x-api-key': API_KEY, Authorization: `Bearer ${adminAuth.token}` },
      body: JSON.stringify({ note: 'Resolved after Break-Glass E2E verification' }),
    });
    assert(resolveRes.ok, `Resolve incident failed: ${resolveRes.status}`);

    const lockedRes = await fetch(`${API_URL}/vault/break-glass/${incidentId}`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'x-api-key': API_KEY, Authorization: `Bearer ${adminAuth.token}` },
      body: JSON.stringify({ reason: 'Post-close access attempt must fail 410' }),
    });
    assert(lockedRes.status === 410, `Expected 410 GONE after incident resolved, got ${lockedRes.status}`);
    console.log('[PASS] TC-01 (Nhóm 10): Break-Glass decrypted door/pet info, stripped private secrets, logged audit, blocked Moderator (403) & locked (410 GONE) on close! Captured NHOM10_BREAK_GLASS_VAULT.png');

    // =========================================================================
    // TC-02: NHOM 11 — Closed-Loop Post-Rescue Debrief, Trauma Cooldown & AED Restock
    // =========================================================================
    const fleetRes = await fetch(`${API_URL}/admin/heroes/fleet`, {
      headers: { 'x-api-key': API_KEY, Authorization: `Bearer ${adminAuth.token}` },
    });
    const fleetJson = await fleetRes.json();
    const heroesList = fleetJson.data?.fleet || fleetJson.data?.heroes || (Array.isArray(fleetJson.data) ? fleetJson.data : []);
    assert(heroesList.length > 0, `No heroes found in /admin/heroes/fleet: ${JSON.stringify(fleetJson)}`);
    const targetHero = heroesList[heroesList.length - 1];
    cooledHeroId = targetHero.id;

    const spBeforeRes = await fetch(`${API_URL}/safepoints/nearby?lat=10.7769&lng=106.7009&radius=50000`, {
      headers: { 'x-api-key': API_KEY, Authorization: `Bearer ${adminAuth.token}` },
    });
    const spBeforeJson = await spBeforeRes.json();
    const stationsBefore = Array.isArray(spBeforeJson.data)
      ? spBeforeJson.data
      : (spBeforeJson.data?.stations || spBeforeJson.data?.assets || []);
    const targetAed = stationsBefore.find((s) => (s.type === 'AED' || s.assetType === 'AED') && (s.rawStatus === 'READY' || s.status === 'ACTIVE')) || stationsBefore[0];
    assert(targetAed && (targetAed._id || targetAed.id), `No SafePoint station available: ${JSON.stringify(spBeforeJson).slice(0, 300)}`);
    const targetAedId = targetAed._id || targetAed.id;

    // RBAC check: Moderator must get 403 on AED restock
    const modRestockRes = await fetch(`${API_URL}/safepoints/${targetAedId}/restock`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'x-api-key': API_KEY, Authorization: `Bearer ${modAuth.token}` },
      body: JSON.stringify({ note: 'Unauthorized moderator restock' }),
    });
    assert(modRestockRes.status === 403, `Expected Moderator 403 on /safepoints/:id/restock, got ${modRestockRes.status}`);

    // Submit 60s Post-Rescue Debrief (AED used + biohazard exposure + stress 5/5)
    const debriefRes = await fetch(`${API_URL}/heroshield/post-rescue-debrief`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'x-api-key': API_KEY },
      body: JSON.stringify({
        incidentId: 'INC_DEBRIEF_E2E_01',
        heroId: cooledHeroId,
        aedUsed: true,
        safePointAssetId: targetAedId,
        biohazardExposure: true,
        exposureDetails: 'Tiếp xúc máu nạn nhân tai nạn giao thông khi ép tim CPR',
        stressLevel: 5,
        debriefNotes: 'Đã sốc điện AED 1 lần và bàn giao cho 115 thành công',
      }),
    });
    const debriefJson = await debriefRes.json();
    assert(debriefRes.ok && debriefJson.success, `Post-rescue debrief failed: ${JSON.stringify(debriefJson)}`);
    assert(debriefJson.data?.updatedSafePoint?.status === 'MAINTENANCE_REQUIRED', `AED did not lock to MAINTENANCE_REQUIRED: ${JSON.stringify(debriefJson.data)}`);
    assert(debriefJson.data?.pepClaim?.claimStatus === 'FILED', `PEP 72h claim not opened: ${JSON.stringify(debriefJson.data)}`);
    assert(Boolean(debriefJson.data?.cooldownUntil), 'Expected 24h heroCooldownUntil on stressLevel=5');

    // Verify /safepoints UI shows maintenanceReason + Restock button -> capture screenshot -> click Restock
    await cdp.send('Page.navigate', { url: `${BASE_URL}/safepoints` });
    let hasRestockBtn = false;
    for (let i = 0; i < 20; i++) {
      await sleep(350);
      hasRestockBtn = await evalJs(
        cdp,
        `(() => {
          const btn = document.querySelector('[data-testid="safepoint-restock-btn"]');
          if (!btn) return false;
          btn.scrollIntoView({ block: 'center' });
          return true;
        })()`,
      ).catch(() => false);
      if (hasRestockBtn) break;
    }
    assert(hasRestockBtn, 'Missing [data-testid="safepoint-restock-btn"] on /safepoints after AED debrief');
    await sleep(500);
    const shot11 = await cdp.send('Page.captureScreenshot', { format: 'png' });
    fs.writeFileSync(path.join(ARTIFACT_DIR, 'NHOM11_AED_MAINTENANCE_RESTOCK.png'), Buffer.from(shot11.data, 'base64'));

    // Click Restock on the exact AED card locked by INC_DEBRIEF_E2E_01 -> verify station transitions back to READY
    const clickedExactRestock = await evalJs(
      cdp,
      `(() => {
        const btns = Array.from(document.querySelectorAll('[data-testid="safepoint-restock-btn"]'));
        const matched = btns.find((b) => {
          const card = b.closest('div[class*="rounded-2xl"]') || b.parentElement?.parentElement?.parentElement;
          return card && (card.textContent || '').includes('INC_DEBRIEF_E2E_01');
        }) || btns[0];
        if (!matched) return false;
        matched.scrollIntoView({ block: 'center' });
        matched.click();
        return true;
      })()`,
    );
    assert(clickedExactRestock, 'Could not find restock button for INC_DEBRIEF_E2E_01 AED card');
    let restockedOk = false;
    for (let i = 0; i < 15; i++) {
      await sleep(400);
      const spAfterRes = await fetch(`${API_URL}/safepoints/nearby?lat=10.7769&lng=106.7009&radius=50000`, {
        headers: { 'x-api-key': API_KEY, Authorization: `Bearer ${adminAuth.token}` },
      });
      const spAfterJson = await spAfterRes.json();
      const stationsAfter = Array.isArray(spAfterJson.data)
        ? spAfterJson.data
        : (spAfterJson.data?.stations || spAfterJson.data?.assets || []);
      const refreshed = stationsAfter.find((s) => String(s._id || s.id) === String(targetAedId));
      if (refreshed && (refreshed.rawStatus === 'READY' || refreshed.status === 'ACTIVE') && !refreshed.maintenanceReason) {
        restockedOk = true;
        break;
      }
    }
    assert(restockedOk, `AED station ${targetAedId} did not return to READY after clicking restock button`);

    // Verify /heroes shows COOLING_DOWN hero badge
    await cdp.send('Page.navigate', { url: `${BASE_URL}/heroes` });
    let coolingBadgeVisible = false;
    for (let i = 0; i < 15; i++) {
      await sleep(350);
      coolingBadgeVisible = await evalJs(
        cdp,
        `(document.body.innerText || '').includes('NGHỈ HỒI PHỤC')`,
      ).catch(() => false);
      if (coolingBadgeVisible) break;
    }
    assert(coolingBadgeVisible, 'Expected NGHỈ HỒI PHỤC (24H) badge on /heroes for stressed hero');
    console.log('[PASS] TC-02 (Nhóm 11): Debrief locked AED -> MAINTENANCE_REQUIRED, opened 72h PEP claim, set 24h trauma cooldown on /heroes, blocked Moderator (403) & UI Restock restored AED -> READY! Captured NHOM11_AED_MAINTENANCE_RESTOCK.png');

    // =========================================================================
    // TC-03: NHOM 12A — Anti-Prank Strike Gate (Accidental=0, 3x Prank=Watchlist, Reset=0)
    // =========================================================================
    await fetch(`${API_URL}/admin/users/${victimId}/reset-strikes`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'x-api-key': API_KEY, Authorization: `Bearer ${adminAuth.token}` },
    });

    // Accidental false alarm -> MUST NOT increment strikes
    const accRes = await fetch(`${API_URL}/admin/incidents/INC_ACCIDENTAL_E2E_01/hitl-action`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'x-api-key': API_KEY, Authorization: `Bearer ${adminAuth.token}` },
      body: JSON.stringify({
        action: 'CANCEL_FALSE_ALARM',
        userId: victimId,
        isIntentionalPrank: false,
        reason: 'Bấm nhầm trong túi quần',
      }),
    });
    const accJson = await accRes.json();
    assert(accRes.ok && accJson.data?.strikeSummary?.falseAlarmStrikes === 0, `Accidental cancel should stay 0 strikes: ${JSON.stringify(accJson)}`);

    // 3 intentional pranks -> MUST hit 3 strikes + watchlist
    let lastStrikeSummary = null;
    for (let k = 1; k <= 3; k++) {
      const prankRes = await fetch(`${API_URL}/admin/incidents/INC_PRANK_E2E_0${k}/hitl-action`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', 'x-api-key': API_KEY, Authorization: `Bearer ${adminAuth.token}` },
        body: JSON.stringify({
          action: 'CANCEL_FALSE_ALARM',
          userId: victimId,
          isIntentionalPrank: true,
          reason: `Báo giả cố ý lần ${k} (đã xác minh TOC)`,
        }),
      });
      const prankJson = await prankRes.json();
      assert(prankRes.ok, `Prank cancel #${k} failed`);
      lastStrikeSummary = prankJson.data?.strikeSummary;
    }
    assert(
      lastStrikeSummary && lastStrikeSummary.falseAlarmStrikes === 3 && lastStrikeSummary.isPrankWatchlisted === true,
      `Expected 3 strikes & watchlisted=true, got ${JSON.stringify(lastStrikeSummary)}`,
    );

    // Fetch exact phone/name of victimId from /admin/users so we select the exact table row
    const uListBeforeRes = await fetch(`${API_URL}/admin/users`, {
      headers: { 'x-api-key': API_KEY, Authorization: `Bearer ${adminAuth.token}` },
    });
    const uListBeforeJson = await uListBeforeRes.json();
    const uBeforeMatch = (uListBeforeJson.data || []).find((u) => String(u.id) === String(victimId));
    assert(uBeforeMatch && Number(uBeforeMatch.falseAlarmStrikes) === 3, `Expected victimId=${victimId} to have 3 strikes in /admin/users, got ${JSON.stringify(uBeforeMatch)}`);
    const victimExactPhone = uBeforeMatch.phone || '0908889999';

    // Open /users in Chrome, click exact tbody tr matching victimExactPhone, verify Strike panel & click Reset Strikes button
    await cdp.send('Page.navigate', { url: `${BASE_URL}/users` });
    let selectedUserRow = false;
    for (let i = 0; i < 20; i++) {
      await sleep(350);
      selectedUserRow = await evalJs(
        cdp,
        `(() => {
          const rows = Array.from(document.querySelectorAll('tbody tr'));
          const match = rows.find((r) => (r.textContent || '').includes(${JSON.stringify(victimExactPhone)}));
          if (!match) return false;
          match.scrollIntoView({ block: 'center' });
          match.click();
          return true;
        })()`,
      ).catch(() => false);
      if (selectedUserRow) break;
    }
    assert(selectedUserRow, `Could not find/click tbody tr for ${uBeforeMatch.fullName} (${victimExactPhone}) on /users`);

    let resetClicked = false;
    for (let i = 0; i < 15; i++) {
      await sleep(350);
      resetClicked = await evalJs(
        cdp,
        `(() => {
          const panel = document.querySelector('[data-testid="user-prank-strike-panel"]');
          const btn = document.querySelector('[data-testid="user-reset-strikes-btn"]');
          if (!panel || !btn) return false;
          btn.scrollIntoView({ block: 'center' });
          btn.click();
          return true;
        })()`,
      ).catch(() => false);
      if (resetClicked) break;
    }
    assert(resetClicked, 'Missing [data-testid="user-prank-strike-panel"] or reset button on /users after selecting user');

    let strikesCleared = false;
    for (let i = 0; i < 15; i++) {
      await sleep(350);
      const uRes = await fetch(`${API_URL}/admin/users`, {
        headers: { 'x-api-key': API_KEY, Authorization: `Bearer ${adminAuth.token}` },
      });
      const uJson = await uRes.json();
      const targetU = (uJson.data?.users || uJson.data || []).find((u) => String(u.id) === String(victimId));
      if (targetU && Number(targetU.falseAlarmStrikes || 0) === 0 && !targetU.isPrankWatchlisted) {
        strikesCleared = true;
        break;
      }
    }
    assert(strikesCleared, 'User strikes did not reset to 0 after clicking reset button on /users');
    console.log('[PASS] TC-03 (Nhóm 12A): Accidental false alarm stayed 0 strikes, 3x intentional pranks triggered Watchlist, and /users UI Reset cleared strikes to 0!');

    // =========================================================================
    // TC-04: NHOM 12B — Public Safe Ride /journey/$token (Zero-Login, Escalate, Auto-Lock)
    // =========================================================================
    const startJourneyRes = await fetch(`${API_URL}/journeys/start`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'x-api-key': API_KEY,
        'x-user-id': victimId,
      },
      body: JSON.stringify({
        destinationLabel: 'Chung cư Sunrise City Quận 7',
        durationMinutes: 25,
        startLat: 10.7769,
        startLng: 106.7009,
        destinationLat: 10.7412,
        destinationLng: 106.7018,
        travelMode: 'CAR_TAXI',
        rideInfo: {
          licensePlate: '51K-882.19',
          transportProvider: 'GrabCar',
          driverOrCompanionName: 'Nguyễn Văn Tài',
          vehicleColor: 'Trắng',
          note: 'Đón từ Bitexco Quận 1 về Quận 7',
        },
      }),
    });
    const startJourneyJson = await startJourneyRes.json();
    assert(startJourneyRes.ok && startJourneyJson.data?.shareToken, `Start journey failed: ${JSON.stringify(startJourneyJson)}`);
    const journeyId = startJourneyJson.data.id || startJourneyJson.data._id;
    const journeyShareToken = startJourneyJson.data.shareToken;

    // Clear all browser storage -> prove ZERO-LOGIN public access to /journey/$token
    await evalJs(cdp, `localStorage.clear(); sessionStorage.clear(); true;`);
    await cdp.send('Page.navigate', { url: `${BASE_URL}/journey/${journeyShareToken}` });

    let rideCardText = '';
    for (let i = 0; i < 20; i++) {
      await sleep(350);
      rideCardText = await evalJs(
        cdp,
        `document.querySelector('[data-testid="journey-ride-info-card"]')?.textContent || ''`,
      ).catch(() => '');
      if (rideCardText.includes('51K-882.19')) break;
    }
    assert(rideCardText.includes('51K-882.19'), `Expected license plate 51K-882.19 on /journey/$token, got: ${rideCardText}`);
    assert(rideCardText.includes('GrabCar'), `Expected GrabCar in ride info card: ${rideCardText}`);

    // Guardian clicks Escalate SOS button directly on public page (zero login)
    const clickedEscalate = await evalJs(
      cdp,
      `(() => {
        const btn = document.querySelector('[data-testid="journey-escalate-sos-btn"]');
        if (!btn) return false;
        btn.scrollIntoView({ block: 'center' });
        btn.click();
        return true;
      })()`,
    );
    assert(clickedEscalate, 'Missing [data-testid="journey-escalate-sos-btn"] on /journey/$token');

    let sosTrackHref = '';
    for (let i = 0; i < 20; i++) {
      await sleep(350);
      sosTrackHref = await evalJs(
        cdp,
        `document.querySelector('[data-testid="journey-escalated-sos-link"]')?.getAttribute('href') || ''`,
      ).catch(() => '');
      if (sosTrackHref.includes('/track/')) break;
    }
    assert(sosTrackHref.includes('/track/'), `Expected escalated /track/:token link, got: ${sosTrackHref}`);
    await sleep(400);
    const shot12 = await cdp.send('Page.captureScreenshot', { format: 'png' });
    fs.writeFileSync(path.join(ARTIFACT_DIR, 'NHOM12_PUBLIC_SAFE_RIDE.png'), Buffer.from(shot12.data, 'base64'));

    // Read public tracking API to grab escalatedIncidentId for cleanup, then finish journey -> verify GPS auto-lock!
    const trackBeforeFinish = await (await fetch(`${API_URL}/journeys/track/${journeyShareToken}`, {
      headers: { 'x-api-key': API_KEY },
    })).json();
    escalatedSosIncidentId = trackBeforeFinish.data?.escalatedIncidentId || null;

    const finishRes = await fetch(`${API_URL}/journeys/${journeyId}/finish`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'x-api-key': API_KEY, 'x-user-id': victimId },
    });
    assert(finishRes.ok, `Finish journey failed: ${finishRes.status}`);

    const trackAfterFinish = await (await fetch(`${API_URL}/journeys/track/${journeyShareToken}`, {
      headers: { 'x-api-key': API_KEY },
    })).json();
    assert(trackAfterFinish.data?.isLocked === true, `Expected isLocked=true after ARRIVED_SAFE, got ${JSON.stringify(trackAfterFinish.data)}`);
    assert(trackAfterFinish.data?.currentLat === null && trackAfterFinish.data?.currentLng === null, 'GPS coordinates were NOT wiped after ARRIVED_SAFE!');

    await cdp.send('Page.navigate', { url: `${BASE_URL}/journey/${journeyShareToken}` });
    let lockedCardVisible = false;
    for (let i = 0; i < 15; i++) {
      await sleep(350);
      lockedCardVisible = await evalJs(cdp, `Boolean(document.querySelector('[data-testid="journey-privacy-locked-card"]'))`).catch(() => false);
      if (lockedCardVisible) break;
    }
    assert(lockedCardVisible, 'Expected [data-testid="journey-privacy-locked-card"] after journey ARRIVED_SAFE');
    console.log(`[PASS] TC-04 (Nhóm 12B): Zero-login /journey/${journeyShareToken} displayed 51K-882.19 GrabCar, escalated SOS (${sosTrackHref}) & auto-locked GPS on ARRIVED_SAFE! Captured NHOM12_PUBLIC_SAFE_RIDE.png`);

    assert(consoleErrors.length === 0, `Console errors: ${consoleErrors.join('; ')}`);
    assert(jsExceptions.length === 0, `JS exceptions: ${jsExceptions.join('; ')}`);
    assert(httpErrors.length === 0, `HTTP errors: ${httpErrors.join('; ')}`);

    console.log('\n🎉 ALL NHÓM 10, 11 & 12 BUSINESS WORKFLOW E2E TESTS PASSED (0 Browser/HTTP Errors)!');
  } finally {
    if (cdp) cdp.close();
    chrome.kill();
    try { fs.rmSync(TEMP_USER_DATA, { recursive: true, force: true }); } catch (_) {}

    // Clean up test mutations so defense stage remains spotless
    try {
      if (escalatedSosIncidentId) {
        await fetch(`${API_URL}/admin/incidents/${escalatedSosIncidentId}/resolve`, {
          method: 'PATCH',
          headers: { 'Content-Type': 'application/json', 'x-api-key': API_KEY, Authorization: `Bearer ${adminAuth.token}` },
          body: JSON.stringify({ note: 'Cleanup E2E escalated journey incident' }),
        });
      }
      if (cooledHeroId) {
        const dotenvPath = path.join(__dirname, '..', 'backend', '.env');
        if (fs.existsSync(dotenvPath)) {
          require(path.join(__dirname, '..', 'backend', 'node_modules', 'dotenv')).config({ path: dotenvPath });
        }
        const mongoose = require(path.join(__dirname, '..', 'backend', 'node_modules', 'mongoose'));
        const mongoUri = process.env.MONGODB_URI || 'mongodb://127.0.0.1:27017/safesolo';
        await mongoose.connect(mongoUri);
        await mongoose.connection.db.collection('users').updateOne(
          { _id: cooledHeroId },
          { $set: { heroCooldownUntil: null, heroCooldownReason: null, isOnlineForRescue: true } },
        );
        await mongoose.disconnect();
      }
    } catch (_) {}
  }
}

main().catch((err) => {
  console.error('❌ NHOM 10-12 E2E FAILED:', err);
  process.exit(1);
});
