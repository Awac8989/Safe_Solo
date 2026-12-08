/**
 * Nhóm 54 (Gói A · Đợt 2 — Chặng 2B) Security Hardening P0 Tests
 * Covers:
 *  - Task 3 (P0-7): Socket.IO watch_sync/webrtc/ptt room isolation & doctor directive RBAC + Telegram webhook secret & anti-passive-rebind
 *  - Task 4 (P0-8): fileMagicValidator (reject SVG/HTML/spoofed JPG), mediaUrlSigner HMAC + /uploads auth middleware, storageService & main.bicep private defaults
 *  - Task 5 (P0-9): IncidentMap.tsx 0 innerHTML, SafeTag Tier-2 fail-closed, Vault logs auth, HeroShield RBAC/owner, Emergency SMS relay + participant IDOR, Guardian senior IDOR, SafetyTimer process-overdue admin RBAC
 */
const assert = require('assert');
const crypto = require('crypto');
const fs = require('fs');
const os = require('os');
const path = require('path');
const http = require('http');
const express = require('express');
const jwt = require('jsonwebtoken');

function startApp(app) {
  return new Promise((resolve) => {
    const server = http.createServer(app);
    server.listen(0, '127.0.0.1', () => {
      resolve({ server, port: server.address().port });
    });
  });
}

function reqRaw(port, method, urlPath, body = null, headers = {}) {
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
          try {
            parsed = JSON.parse(raw);
          } catch (_) {}
          resolve({ status: res.statusCode, body: parsed, raw, headers: res.headers });
        });
      },
    );
    req.on('error', reject);
    if (payload) req.write(payload);
    req.end();
  });
}

function makeChain(result) {
  const chain = {
    select() { return chain; },
    sort() { return chain; },
    limit() { return chain; },
    skip() { return chain; },
    populate() { return chain; },
    lean() { return Promise.resolve(result); },
    then(resolve, reject) { return Promise.resolve(result).then(resolve, reject); },
    catch(reject) { return Promise.resolve(result).catch(reject); },
  };
  return chain;
}

function createFakeIo() {
  const middlewares = [];
  const connHandlers = [];
  const roomEmits = [];
  const io = {
    use(fn) { middlewares.push(fn); },
    on(evt, fn) { if (evt === 'connection') connHandlers.push(fn); },
    to(room) {
      return {
        emit(event, data) {
          roomEmits.push({ room, event, data });
        },
      };
    },
    emit(event, data) {
      roomEmits.push({ room: '*', event, data });
    },
    _middlewares: middlewares,
    _connHandlers: connHandlers,
    _roomEmits: roomEmits,
  };
  return io;
}

function createFakeSocket(handshake = {}) {
  const handlers = new Map();
  const emitted = [];
  const joinedRooms = new Set();
  const socket = {
    id: `sock_${crypto.randomBytes(4).toString('hex')}`,
    handshake: { auth: {}, query: {}, headers: {}, ...handshake },
    rooms: joinedRooms,
    on(evt, fn) {
      if (!handlers.has(evt)) handlers.set(evt, []);
      handlers.get(evt).push(fn);
    },
    join(room) { joinedRooms.add(room); },
    leave(room) { joinedRooms.delete(room); },
    emit(evt, payload) { emitted.push({ evt, payload }); },
    to(room) {
      return {
        emit(evt, payload) {
          emitted.push({ to: room, evt, payload });
        },
      };
    },
    async trigger(evt, ...args) {
      const fns = handlers.get(evt) || [];
      for (const fn of fns) {
        await fn(...args);
      }
    },
    _emitted: emitted,
    _joinedRooms: joinedRooms,
  };
  return socket;
}

async function runTests() {
  let passed = 0;
  const failures = [];

  async function runCase(name, fn) {
    try {
      await fn();
      passed += 1;
      console.log(`  PASS: ${name}`);
    } catch (err) {
      failures.push({ name, err });
      console.error(`  FAIL: ${name}\n   -> ${err.stack || err.message}`);
    }
  }

  console.log('=== Nhóm 54 Chặng 2B Security P0 Tests (P0-7, P0-8, P0-9) ===');

  // ---------------------------------------------------------------------------
  // 3.1: Socket.IO watch_sync pairing-only, watchSocket anti-spoof, webrtc/ptt room prefix & doctor_instruction RBAC
  // ---------------------------------------------------------------------------
  await runCase('[3.1] Socket.IO enforces watch_sync pairing-only, anti-userId-spoof, webrtc:/ptt: room prefixes & doctor_instruction RBAC', async () => {
    const { initializeChatSocket } = require('../src/sockets/chatSocket');
    const { initializeWatchSocket, activePairedDevices } = require('../src/sockets/watchSocket');
    const socketServer = require('../src/sockets/socketServer');
    const User = require('../src/models/User');

    // Test chatSocket handshake for watch_sync without token
    const fakeIo = createFakeIo();
    initializeChatSocket(fakeIo);
    initializeWatchSocket(fakeIo);

    const watchSock = createFakeSocket({ auth: { type: 'watch_sync' }, query: {} });
    let mwErr = null;
    for (const mw of fakeIo._middlewares) {
      await new Promise((resolve) => mw(watchSock, (e) => { mwErr = e || null; resolve(); }));
    }
    assert.strictEqual(mwErr, null, 'watch_sync handshake should connect in pairing-only mode');
    assert.strictEqual(watchSock.isWatchPairingOnly, true, 'Unauthenticated watch_sync socket MUST have isWatchPairingOnly=true');
    assert.strictEqual(watchSock.userId, undefined, 'Unauthenticated watch_sync socket MUST NOT have userId');

    for (const h of fakeIo._connHandlers) h(watchSock);

    // Attempt to spoof userId via watch:join_room
    activePairedDevices.set('watch_victim_54', {
      userId: 'u_victim_54',
      deviceModel: 'SM-R900',
      pairedAt: new Date(),
      lockMode: 'EXCLUSIVE_1_TO_1',
      watchAuthTokenHash: crypto.createHash('sha256').update('secret-watch-token-54').digest('hex'),
    });
    await watchSock.trigger('watch:join_room', { deviceId: 'watch_victim_54', role: 'phone', userId: 'u_victim_54' });
    assert.strictEqual(watchSock.userId, undefined, 'watch:join_room MUST NOT let client overwrite socket.userId');
    assert.strictEqual(watchSock._joinedRooms.has('watch_room_watch_victim_54'), false, 'Pairing-only socket must NOT join victim watch room without token');
    activePairedDevices.delete('watch_victim_54');

    // Test socketServer.js webrtc:join_room room prefix + doctor_instruction RBAC via source/real handler
    const socketServerSrc = fs.readFileSync(path.resolve(__dirname, '../src/sockets/socketServer.js'), 'utf8');
    assert.ok(socketServerSrc.includes('`webrtc:${'), 'socketServer.js must prefix WebRTC rooms with webrtc:');
    assert.ok(socketServerSrc.includes('`ptt:${'), 'socketServer.js must prefix PTT rooms with ptt:');

    // Spin up a real socket.io instance on ephemeral HTTP server to verify handler behavior
    const origUserFindById = User.findById;
    const srv = http.createServer();
    try {
      User.findById = (id) => makeChain({ _id: String(id), role: 'user', isKycVerified: false, heroTier: null });
      const ioReal = socketServer.initializeSocket(srv);
      const userSock = createFakeSocket({});
      userSock.userId = 'u_normal_54';
      userSock.isAdminToc = false;
      userSock.isWatchSync = false;
      for (const fn of ioReal.sockets.listeners('connection')) {
        fn(userSock);
      }

      await userSock.trigger('webrtc:join_room', { roomId: 'admin_toc', peerId: 'p1', role: 'hero', name: 'Attacker' });
      assert.strictEqual(userSock._joinedRooms.has('admin_toc'), false, 'webrtc:join_room MUST NEVER join raw admin_toc room');
      assert.strictEqual(userSock._joinedRooms.has('webrtc:admin_toc'), true, 'webrtc:join_room MUST join prefixed webrtc:admin_toc room');

      await userSock.trigger('ptt:join_channel', { channelId: 'user:victim_54', userId: 'u_normal_54' });
      assert.strictEqual(userSock._joinedRooms.has('user:victim_54'), false, 'ptt:join_channel MUST NEVER join raw user:victim_54 room');
      assert.strictEqual(userSock._joinedRooms.has('ptt:user:victim_54'), true, 'ptt:join_channel MUST join prefixed ptt: room');

      userSock._emitted.length = 0;
      await userSock.trigger('webrtc:doctor_instruction', { roomId: 'inc_1', instruction: 'Inject fake drug' });
      const errEvt = userSock._emitted.find((e) => e.evt === 'webrtc:error');
      assert.ok(errEvt && errEvt.payload?.code === 'FORBIDDEN_DOCTOR_DIRECTIVE', 'Non-admin/non-doctor socket must be rejected on webrtc:doctor_instruction');

      ioReal.close();
    } finally {
      User.findById = origUserFindById;
      srv.close();
    }
  });

  // ---------------------------------------------------------------------------
  // 3.2: Telegram webhook fail-closed secret & no passive username rebind
  // ---------------------------------------------------------------------------
  await runCase('[3.2] Telegram webhook fails closed (403) without secret & removes passive username telegramChatId rebind', async () => {
    const authController = require('../src/controllers/authController');
    const telegramBotService = require('../src/services/telegramBotService');
    const User = require('../src/models/User');

    const origSecret = process.env.TELEGRAM_WEBHOOK_SECRET;
    const origHandle = telegramBotService.handleWebhook.bind(telegramBotService);
    try {
      telegramBotService.handleWebhook = async () => ({ ok: true });

      // Missing env secret -> fail closed 403
      delete process.env.TELEGRAM_WEBHOOK_SECRET;
      let status = 200;
      await authController.telegramWebhook(
        { headers: {}, body: { message: { chat: { id: 1 }, text: 'hi' } } },
        { status(c) { status = c; return this; }, json() { return this; } },
        () => {},
      );
      assert.strictEqual(status, 403, `Missing TELEGRAM_WEBHOOK_SECRET must fail closed 403, got ${status}`);

      // Configured secret + wrong header -> 403
      process.env.TELEGRAM_WEBHOOK_SECRET = 'tg_super_secret_token_54_xyz';
      status = 200;
      await authController.telegramWebhook(
        { headers: { 'x-telegram-bot-api-secret-token': 'wrong_token' }, body: {} },
        { status(c) { status = c; return this; }, json() { return this; } },
        () => {},
      );
      assert.strictEqual(status, 403, `Wrong secret header must return 403, got ${status}`);

      // Configured secret + exact header -> 200
      status = 0;
      await authController.telegramWebhook(
        { headers: { 'x-telegram-bot-api-secret-token': 'tg_super_secret_token_54_xyz' }, body: {} },
        { status(c) { status = c; return this; }, json() { return this; } },
        () => {},
      );
      assert.strictEqual(status, 200, `Exact secret header must return 200, got ${status}`);
    } finally {
      telegramBotService.handleWebhook = origHandle;
      if (origSecret !== undefined) process.env.TELEGRAM_WEBHOOK_SECRET = origSecret;
      else delete process.env.TELEGRAM_WEBHOOK_SECRET;
    }

    // Verify passive User.updateMany({ telegramUsername }) is removed from telegramBotService.js
    const tgSrc = fs.readFileSync(path.resolve(__dirname, '../src/services/telegramBotService.js'), 'utf8');
    assert.strictEqual(
      /User\.updateMany\(\s*\{\s*\$or:\s*\[\s*\{\s*telegramUsername/.test(tgSrc),
      false,
      'telegramBotService.js must NOT passively rebind telegramChatId via User.updateMany(telegramUsername)',
    );
  });

  // ---------------------------------------------------------------------------
  // 4.1: fileMagicValidator + storageService no SVG + main.bicep private default
  // ---------------------------------------------------------------------------
  await runCase('[4.1] fileMagicValidator rejects SVG/HTML/spoofed JPG, storageService drops .svg & main.bicep defaults private', async () => {
    const fileMagicValidator = require('../src/lib/fileMagicValidator');
    const storageService = require('../src/services/storageService');

    const jpegBuf = Buffer.from([0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10, 0x4a, 0x46, 0x49, 0x46, 0x00, 0x01]);
    const pngBuf = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00, 0x00, 0x0d]);
    const pdfBuf = Buffer.from('%PDF-1.7\n1 0 obj\n');
    const svgBuf = Buffer.from('<svg xmlns="http://www.w3.org/2000/svg" onload="alert(1)"></svg>');
    const htmlBuf = Buffer.from('<!DOCTYPE html><html><script>alert(1)</script></html>');

    assert.strictEqual(fileMagicValidator.detectMagicFileType(jpegBuf)?.mime, 'image/jpeg');
    assert.strictEqual(fileMagicValidator.detectMagicFileType(pngBuf)?.mime, 'image/png');
    assert.strictEqual(fileMagicValidator.detectMagicFileType(pdfBuf)?.mime, 'application/pdf');
    assert.strictEqual(fileMagicValidator.detectMagicFileType(svgBuf), null, 'SVG bytes must be rejected');
    assert.strictEqual(fileMagicValidator.detectMagicFileType(htmlBuf), null, 'HTML bytes must be rejected');

    // Spoofed .jpg file containing <svg> bytes
    const tmpFile = path.join(os.tmpdir(), `spoof_${Date.now()}.jpg`);
    fs.writeFileSync(tmpFile, svgBuf);
    try {
      const check = await fileMagicValidator.validateUploadedFileMagic(tmpFile, ['image']);
      assert.strictEqual(check.ok, false, 'Spoofed .jpg with SVG bytes must fail validateUploadedFileMagic');
    } finally {
      if (fs.existsSync(tmpFile)) fs.unlinkSync(tmpFile);
    }

    assert.strictEqual(storageService.MIME_BY_EXT?.['.svg'], undefined, 'storageService MIME_BY_EXT must not contain .svg');

    const bicepSrc = fs.readFileSync(path.resolve(__dirname, '../../azure/bicep/main.bicep'), 'utf8');
    assert.ok(
      /param\s+allowBlobPublicAccess\s+bool\s*=\s*false/.test(bicepSrc),
      'azure/bicep/main.bicep must default allowBlobPublicAccess to false',
    );
  });

  // ---------------------------------------------------------------------------
  // 4.2: mediaUrlSigner HMAC + /uploads protection middleware
  // ---------------------------------------------------------------------------
  await runCase('[4.2] mediaUrlSigner HMAC & /uploads middleware enforce auth, nosniff, CSP sandbox & expiry', async () => {
    const mediaUrlSigner = require('../src/lib/mediaUrlSigner');

    const signed = mediaUrlSigner.signMediaPath('/uploads/kyc/secret-id.jpg', 900);
    assert.ok(signed.startsWith('/uploads/kyc/secret-id.jpg?exp=') && signed.includes('&sig='), `Unexpected signed URL: ${signed}`);

    const app = express();
    app.use('/uploads', mediaUrlSigner.createUploadAuthMiddleware());
    app.get('/uploads/*', (_req, res) => res.status(200).send('OK_MEDIA'));
    const { server, port } = await startApp(app);

    try {
      // Unauth private file -> 401
      const rUnauth = await reqRaw(port, 'GET', '/uploads/kyc/secret-id.jpg');
      assert.strictEqual(rUnauth.status, 401, `Unauth /uploads/kyc/secret-id.jpg must be 401, got ${rUnauth.status}`);

      // Valid signed URL -> 200 + nosniff + CSP sandbox
      const rOk = await reqRaw(port, 'GET', signed);
      assert.strictEqual(rOk.status, 200, `Valid signed URL must return 200, got ${rOk.status} ${rOk.raw}`);
      assert.strictEqual(rOk.headers['x-content-type-options'], 'nosniff');
      assert.ok(String(rOk.headers['content-security-policy'] || '').includes('sandbox'));

      // Tampered path with original signature -> 403
      const tamperedPath = signed.replace('secret-id.jpg', 'other-id.jpg');
      const rTamper = await reqRaw(port, 'GET', tamperedPath);
      assert.strictEqual(rTamper.status, 403, `Tampered path must return 403, got ${rTamper.status}`);

      // Expired signature -> 403
      const expired = mediaUrlSigner.signMediaPath('/uploads/kyc/secret-id.jpg', -10);
      const rExp = await reqRaw(port, 'GET', expired);
      assert.strictEqual(rExp.status, 403, `Expired signed URL must return 403, got ${rExp.status}`);

      // Dangerous .svg -> 403
      const rSvg = await reqRaw(port, 'GET', '/uploads/evil.svg');
      assert.strictEqual(rSvg.status, 403, `.svg under /uploads must be blocked with 403, got ${rSvg.status}`);
    } finally {
      server.close();
    }
  });

  // ---------------------------------------------------------------------------
  // 5.1: IncidentMap.tsx DOM XSS removal
  // ---------------------------------------------------------------------------
  await runCase('[5.1] web-admin IncidentMap.tsx contains 0 innerHTML assignments', async () => {
    const mapPath = path.resolve(__dirname, '../../web-admin/src/components/IncidentMap.tsx');
    const src = fs.readFileSync(mapPath, 'utf8');
    assert.strictEqual(/\.innerHTML\s*=/.test(src), false, 'IncidentMap.tsx must not assign .innerHTML');
  });

  // ---------------------------------------------------------------------------
  // 5.2: SafeTag Tier-2 fail-closed bypass
  // ---------------------------------------------------------------------------
  await runCase('[5.2] safeTagService.emergencyBypassTier2 fails closed on missing paramedicId or normal user', async () => {
    const safeTagService = require('../src/services/safeTagService');
    const safeTagController = require('../src/controllers/safeTagController');
    const SafeTag = require('../src/models/SafeTag');
    const User = require('../src/models/User');

    const origTagFindOne = SafeTag.findOne;
    const origUserFindById = User.findById;
    try {
      SafeTag.findOne = () => makeChain({
        tagCode: 'TAG-54',
        userId: 'u_victim',
        status: 'ACTIVE',
        emergencyAccessBypasses: [],
        scanHistory: [],
        save: async () => {},
      });
      User.findById = (id) => {
        if (String(id) === 'u_regular') return makeChain({ _id: 'u_regular', role: 'user', isKycVerified: false });
        return makeChain(null);
      };

      // Missing paramedicId -> 403
      let errNoId = null;
      try {
        await safeTagService.emergencyBypassTier2('TAG-54', {
          paramedicId: '',
          paramedicLicense: 'BS-115-FAKE',
          clinicalJustification: 'Fake emergency',
        });
      } catch (e) {
        errNoId = e;
      }
      assert.strictEqual(errNoId?.statusCode, 403, `Missing paramedicId must throw 403, got ${errNoId?.statusCode || 'no error'}`);

      // Regular user -> 403
      let errUser = null;
      try {
        await safeTagService.emergencyBypassTier2('TAG-54', {
          paramedicId: 'u_regular',
          paramedicLicense: 'BS-115-FAKE',
          clinicalJustification: 'Fake emergency',
        });
      } catch (e) {
        errUser = e;
      }
      assert.strictEqual(errUser?.statusCode, 403, `Regular user must throw 403, got ${errUser?.statusCode || 'no error'}`);

      // Controller ignores forged req.body.paramedicId
      let capturedNextErr = null;
      await safeTagController.emergencyBypass(
        {
          params: { code: 'TAG-54' },
          user: { id: 'u_regular' },
          body: { paramedicId: 'admin_spoof', paramedicLicense: 'BS-115', clinicalJustification: 'Cardiac arrest' },
          ip: '127.0.0.1',
          get: () => 'test-agent',
        },
        { json() {} },
        (e) => { capturedNextErr = e; },
      );
      assert.strictEqual(capturedNextErr?.statusCode, 403, 'Controller must derive paramedicId from req.user, not req.body');
    } finally {
      SafeTag.findOne = origTagFindOne;
      User.findById = origUserFindById;
    }
  });

  // ---------------------------------------------------------------------------
  // 5.3: Vault break-glass logs auth + HeroShield RBAC & ownership
  // ---------------------------------------------------------------------------
  await runCase('[5.3] Vault break-glass logs block stranger (403) & HeroShield enforces RBAC + voucher/claim owner check', async () => {
    const vaultRoutes = require('../src/routes/vaultRoutes');
    const heroShieldRoutes = require('../src/routes/heroShieldRoutes');
    const RescueIncident = require('../src/models/RescueIncident');
    const HeroInsurancePolicy = require('../src/models/HeroInsurancePolicy');
    const User = require('../src/models/User');
    const securityEnv = require('../src/config/securityEnv');
    const secret = securityEnv.getJwtSecret();

    const app = express();
    app.use(express.json());
    app.use('/api/vault', vaultRoutes);
    app.use('/api/heroshield', heroShieldRoutes);
    app.use((err, _req, res, _next) => {
      res.status(err.statusCode || 500).json({ success: false, error: err.message });
    });
    const { server, port } = await startApp(app);

    const origUserFindById = User.findById;
    const origIncFindById = RescueIncident.findById;
    const origPolFindOne = HeroInsurancePolicy.findOne;
    try {
      User.findById = (id) => makeChain({ _id: String(id), role: 'user', tokenVersion: 0 });
      RescueIncident.findById = () => makeChain({
        _id: 'inc_bg_54',
        victimId: 'u_victim_bg',
        assignedVolunteerId: 'u_hero_assigned',
      });
      HeroInsurancePolicy.findOne = () => makeChain({
        _id: 'pol_54',
        volunteerId: 'u_hero_owner',
        restockVoucher: { voucherCode: 'VCH-54', status: 'ISSUED' },
        save: async () => {},
      });

      const strangerJwt = jwt.sign({ id: 'u_stranger_54', role: 'user', tv: 0 }, secret, { expiresIn: '1h' });
      const rLogs = await reqRaw(port, 'GET', '/api/vault/break-glass/inc_bg_54/logs', null, {
        Authorization: `Bearer ${strangerJwt}`,
      });
      assert.strictEqual(rLogs.status, 403, `Stranger GET /vault/break-glass/:id/logs must be 403, got ${rLogs.status}`);

      // Moderator cannot settle claim or restock voucher -> 403
      const modJwt = jwt.sign({ id: 'mod_03', role: 'moderator', tokenType: 'admin_toc' }, secret, { expiresIn: '1h' });
      const rSettle = await reqRaw(port, 'POST', '/api/heroshield/claims/pol_54/settle', { payoutAmountVND: 500000 }, {
        Authorization: `Bearer ${modJwt}`,
      });
      assert.strictEqual(rSettle.status, 403, `Moderator settleClaim must be 403, got ${rSettle.status}`);

      const rRestock = await reqRaw(port, 'POST', '/api/heroshield/restock-voucher', { heroId: 'u_hero_owner' }, {
        Authorization: `Bearer ${modJwt}`,
      });
      assert.strictEqual(rRestock.status, 403, `Moderator restock-voucher must be 403, got ${rRestock.status}`);

      // Stranger hero cannot redeem another hero's voucher or file claim on their policy
      const rRedeem = await reqRaw(port, 'POST', '/api/heroshield/vouchers/VCH-54/redeem', {}, {
        Authorization: `Bearer ${strangerJwt}`,
      });
      assert.strictEqual(rRedeem.status, 403, `Non-owner hero redeemVoucher must be 403, got ${rRedeem.status}`);

      const rClaim = await reqRaw(port, 'POST', '/api/heroshield/policies/pol_54/claim', { claimType: 'BLOOD_EXPOSURE' }, {
        Authorization: `Bearer ${strangerJwt}`,
      });
      assert.strictEqual(rClaim.status, 403, `Non-owner hero fileClaim must be 403, got ${rClaim.status}`);
    } finally {
      User.findById = origUserFindById;
      RescueIncident.findById = origIncFindById;
      HeroInsurancePolicy.findOne = origPolFindOne;
      server.close();
    }
  });

  // ---------------------------------------------------------------------------
  // 5.4: Emergency SMS relay fail-closed + incident IDOR, SafetyTimer process-overdue, Guardian senior IDOR
  // ---------------------------------------------------------------------------
  await runCase('[5.4] Emergency SMS relay & incident IDOR, SafetyTimer process-overdue & Guardian senior endpoints enforce auth/RBAC', async () => {
    const emergencyRoutes = require('../src/routes/emergencyRoutes');
    const safetyTimerRoutes = require('../src/routes/safetyTimerRoutes');
    const guardianController = require('../src/controllers/guardianController');
    const RescueIncident = require('../src/models/RescueIncident');
    const FriendConnection = require('../src/models/FriendConnection');
    const GuardianRelationship = require('../src/models/GuardianRelationship');
    const User = require('../src/models/User');
    const securityEnv = require('../src/config/securityEnv');
    const secret = securityEnv.getJwtSecret();

    const app = express();
    app.use(express.json());
    app.use('/api/emergencies', emergencyRoutes);
    app.use('/api/safety-timers', safetyTimerRoutes);
    const { server, port } = await startApp(app);

    const origNodeEnv = process.env.NODE_ENV;
    const origSmsSecret = process.env.SMS_RELAY_WEBHOOK_SECRET;
    const origUserFindById = User.findById;
    const origIncFindById = RescueIncident.findById;
    const origFCFind = FriendConnection.find;
    const origGRFind = GuardianRelationship.find;
    try {
      User.findById = (id) => makeChain({ _id: String(id), role: 'user', isKycVerified: false, tokenVersion: 0, emergencyContacts: [] });
      RescueIncident.findById = () => makeChain({
        _id: 'inc_emg_54',
        victimId: 'u_victim_emg',
        assignedVolunteerId: 'u_hero_emg',
        backupVolunteerIds: [],
        status: 'ACTIVE',
      });
      FriendConnection.find = () => makeChain([]);
      GuardianRelationship.find = () => makeChain([]);

      // (a) sms-inbound-relay fail-closed in production when SMS_RELAY_WEBHOOK_SECRET unset
      process.env.NODE_ENV = 'production';
      delete process.env.SMS_RELAY_WEBHOOK_SECRET;
      const rSmsProd = await reqRaw(port, 'POST', '/api/emergencies/sms-inbound-relay', {
        senderPhone: '0901234567',
        smsBody: 'SOS 10.77,106.70',
      });
      assert.strictEqual(rSmsProd.status, 403, `sms-inbound-relay without secret in prod must return 403, got ${rSmsProd.status}`);
      process.env.NODE_ENV = origNodeEnv || 'test';

      // (b) Unrelated user calling /:id/news2-triage -> 403
      const strangerJwt = jwt.sign({ id: 'u_stranger_emg', role: 'user', tv: 0 }, secret, { expiresIn: '1h' });
      const rTriage = await reqRaw(port, 'POST', '/api/emergencies/inc_emg_54/news2-triage', { heartRate: 130 }, {
        Authorization: `Bearer ${strangerJwt}`,
      });
      assert.strictEqual(rTriage.status, 403, `Stranger calling /:id/news2-triage must be 403, got ${rTriage.status}`);

      // (c) Normal user calling POST /api/safety-timers/process-overdue -> 401 or 403
      const rOverdue = await reqRaw(port, 'POST', '/api/safety-timers/process-overdue', {}, {
        Authorization: `Bearer ${strangerJwt}`,
      });
      assert.ok(rOverdue.status === 401 || rOverdue.status === 403, `Normal user process-overdue must be 401/403, got ${rOverdue.status}`);

      // (d) Guardian senior endpoints reject non-guardian targeting another user -> 403
      for (const [methodName, reqObj] of [
        ['checkDementiaGeofence', { user: { id: 'u_stranger_g' }, body: { userId: 'u_senior_54', lat: 10.7, lng: 106.7 }, params: {} }],
        ['recordCriticalMedication', { user: { id: 'u_stranger_g' }, body: { userId: 'u_senior_54', medicationName: 'Insulin' }, params: {} }],
        ['getPeaceOfMindIndex', { user: { id: 'u_stranger_g' }, body: {}, params: { userId: 'u_senior_54' } }],
      ]) {
        let gStatus = 200;
        await guardianController[methodName](
          reqObj,
          { status(c) { gStatus = c; return this; }, json() { return this; } },
          (err) => { if (err?.statusCode) gStatus = err.statusCode; },
        );
        assert.strictEqual(gStatus, 403, `Non-guardian calling guardianController.${methodName} must return 403, got ${gStatus}`);
      }
    } finally {
      process.env.NODE_ENV = origNodeEnv;
      if (origSmsSecret !== undefined) process.env.SMS_RELAY_WEBHOOK_SECRET = origSmsSecret;
      else delete process.env.SMS_RELAY_WEBHOOK_SECRET;
      User.findById = origUserFindById;
      RescueIncident.findById = origIncFindById;
      FriendConnection.find = origFCFind;
      GuardianRelationship.find = origGRFind;
      server.close();
    }
  });

  console.log(`\nSummary: ${passed} passed, ${failures.length} failed`);
  if (failures.length > 0) {
    process.exit(1);
  }
}

runTests()
  .then(() => process.exit(0))
  .catch((err) => {
    console.error(err);
    process.exit(1);
  });
