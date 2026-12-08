/**
 * Nhóm 54 (Gói A · Đợt 2 — Chặng 2A) Security Hardening P0 Tests
 * Covers:
 *  - Task 6 (P0-10): securityEnv fail-fast, admin default password removal & unlock lockout,
 *                    JWT tokenVersion revocation & legacy compat, apiKeyAuth anchored paths
 *  - Task 1 (P0-5):  /api/system/integrity/* superadmin RBAC + projection + filter/limit guard,
 *                    resetPassword raw hash rejection, /api/users/* role lock + IDOR + PIN lockout
 *  - Task 2 (P0-6):  /api/auth/sessions* auth, /api/moments* auth + ownership,
 *                    /api/watch/* redaction + X-Watch-Token + anti-TOC spoof,
 *                    7 operational routers auth/RBAC + /api/ml/users/:id/wellness-insight IDOR
 */
const assert = require('assert');
const crypto = require('crypto');
const fs = require('fs');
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

function reqJson(port, method, urlPath, body = null, headers = {}) {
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

  console.log('=== Nhóm 54 Chặng 2A Security P0 Tests (P0-10, P0-5, P0-6) ===');

  // ---------------------------------------------------------------------------
  // 6.1: securityEnv fail-fast validation
  // ---------------------------------------------------------------------------
  await runCase('[6.1] securityEnv fail-fast rejects weak/missing/identical production secrets', async () => {
    const securityEnv = require('../src/config/securityEnv');
    assert.strictEqual(typeof securityEnv.validateProductionSecrets, 'function');
    assert.strictEqual(typeof securityEnv.assertProductionSecretsOrExit, 'function');
    assert.strictEqual(typeof securityEnv.getJwtSecret, 'function');
    assert.strictEqual(typeof securityEnv.getOtpHmacSecret, 'function');
    assert.strictEqual(typeof securityEnv.getDataEncryptionKey, 'function');

    const emptyRes = securityEnv.validateProductionSecrets({ NODE_ENV: 'production' });
    assert.strictEqual(emptyRes.ok, false, 'Empty production secrets must fail');
    assert.ok(emptyRes.errors.length >= 2);

    const shortRes = securityEnv.validateProductionSecrets({
      NODE_ENV: 'production',
      JWT_SECRET: 'short_secret',
      DATA_ENCRYPTION_KEY: 'also_short',
    });
    assert.strictEqual(shortRes.ok, false, 'Secrets < 32 chars must fail in production');

    const defaultRes = securityEnv.validateProductionSecrets({
      NODE_ENV: 'production',
      JWT_SECRET: 'safesolo_super_secret_key_2026',
      DATA_ENCRYPTION_KEY: 'safesolo_pdpd_dev_secret_key_change_in_production_2026',
    });
    assert.strictEqual(defaultRes.ok, false, 'Hardcoded dev fallback secrets must fail in production');

    const sameKey = 'A'.repeat(48);
    const sameRes = securityEnv.validateProductionSecrets({
      NODE_ENV: 'production',
      JWT_SECRET: sameKey,
      DATA_ENCRYPTION_KEY: sameKey,
    });
    assert.strictEqual(sameRes.ok, false, 'JWT_SECRET === DATA_ENCRYPTION_KEY must fail in production');

    const goodRes = securityEnv.validateProductionSecrets({
      NODE_ENV: 'production',
      JWT_SECRET: 'ProdJwtSecret_9f8e7d6c5b4a3210_SafeSolo_Strong_Key_1',
      DATA_ENCRYPTION_KEY: 'ProdAesSecret_1a2b3c4d5e6f7890_SafeSolo_Strong_Key_2',
      OTP_HMAC_SECRET: 'ProdOtpSecret_a1b2c3d4e5f60789_SafeSolo_Strong_Key_3',
    });
    assert.strictEqual(goodRes.ok, true, `Strong distinct secrets should pass, got: ${JSON.stringify(goodRes)}`);

    const devRes = securityEnv.validateProductionSecrets({ NODE_ENV: 'development' });
    assert.strictEqual(devRes.ok, true, 'Non-production mode should not fail-fast');
  });

  // ---------------------------------------------------------------------------
  // 6.2: AdminLogin no hardcoded passwords + prod default password blocked + unlock lockout
  // ---------------------------------------------------------------------------
  await runCase('[6.2] AdminLogin has no hardcoded demo passwords & prod rejects default 123456 & unlock locks out', async () => {
    const adminLoginPath = path.resolve(__dirname, '../../web-admin/src/components/AdminLogin.tsx');
    const src = fs.readFileSync(adminLoginPath, 'utf8');
    assert.strictEqual(/dispatch123/.test(src), false, 'AdminLogin.tsx must not contain hardcoded dispatch123');
    assert.strictEqual(/mod123/.test(src), false, 'AdminLogin.tsx must not contain hardcoded mod123');
    assert.strictEqual(/pass:\s*["']123456["']/.test(src), false, 'AdminLogin.tsx must not contain hardcoded 123456');

    const adminAuthController = require('../src/controllers/adminAuthController');
    const AdminStaff = require('../src/models/AdminStaff');
    const origFindOne = AdminStaff.findOne;
    const origNodeEnv = process.env.NODE_ENV;
    const origSuperPass = process.env.TOC_SUPERADMIN_PASSWORD;
    try {
      AdminStaff.findOne = () => makeChain(null);
      process.env.NODE_ENV = 'production';
      delete process.env.TOC_SUPERADMIN_PASSWORD;

      let statusCode = 200;
      let payload = null;
      const req = { body: { email: 'admin@safesolo.vn', password: '123456' }, ip: '127.0.0.54' };
      const res = {
        setHeader() {},
        status(c) { statusCode = c; return res; },
        json(d) { payload = d; return res; },
      };
      await adminAuthController.loginAdmin(req, res);
      assert.ok(statusCode === 401 || statusCode === 503, `Expected 401/503 in prod without TOC_SUPERADMIN_PASSWORD, got ${statusCode} ${JSON.stringify(payload)}`);
    } finally {
      AdminStaff.findOne = origFindOne;
      process.env.NODE_ENV = origNodeEnv;
      if (origSuperPass !== undefined) process.env.TOC_SUPERADMIN_PASSWORD = origSuperPass;
    }

    // Verify verifyAdminUnlock locks out after 5 wrong PIN attempts
    try {
      AdminStaff.findOne = () => makeChain(null);
      let lastStatus = 0;
      for (let i = 0; i < 6; i++) {
        const req = {
          adminUser: { id: 'admin_lockout_test_54', email: 'lockout54@safesolo.vn', role: 'superadmin' },
          body: { password: 'wrong_unlock_pass' },
          ip: '10.0.0.54',
        };
        const res = {
          setHeader() {},
          status(c) { lastStatus = c; return res; },
          json() { return res; },
        };
        await adminAuthController.verifyAdminUnlock(req, res);
      }
      assert.strictEqual(lastStatus, 429, `Expected 429 lockout on 6th failed verifyAdminUnlock, got ${lastStatus}`);
    } finally {
      AdminStaff.findOne = origFindOne;
    }
  });

  // ---------------------------------------------------------------------------
  // 6.3: JWT tokenVersion revocation + legacy token compatibility
  // ---------------------------------------------------------------------------
  await runCase('[6.3] JWT tokenVersion revokes old tokens while keeping legacy tokens compatible at tv=0', async () => {
    const authMiddleware = require('../src/middleware/auth');
    const User = require('../src/models/User');
    const securityEnv = require('../src/config/securityEnv');
    const secret = securityEnv.getJwtSecret();

    const origFindById = User.findById;
    let fakeTokenVersion = 0;
    try {
      User.findById = () => makeChain({ _id: 'u_tv_54', role: 'user', tokenVersion: fakeTokenVersion });

      // 1) Legacy token (no tv claim) should pass when user.tokenVersion === 0
      const legacyToken = jwt.sign({ id: 'u_tv_54', role: 'user' }, secret, { expiresIn: '1h' });
      let nextCalled = false;
      let statusCode = 200;
      await authMiddleware(
        { headers: { authorization: `Bearer ${legacyToken}` } },
        { status(c) { statusCode = c; return this; }, json() { return this; } },
        () => { nextCalled = true; },
      );
      assert.strictEqual(nextCalled, true, `Legacy token without tv must pass when tokenVersion===0, got status ${statusCode}`);

      // 2) After tokenVersion increments to 1, tv:0 token MUST be rejected with 401 TOKEN_REVOKED
      fakeTokenVersion = 1;
      const oldToken = jwt.sign({ id: 'u_tv_54', role: 'user', tv: 0, sid: 's1' }, secret, { expiresIn: '1h' });
      nextCalled = false;
      statusCode = 200;
      let body = null;
      await authMiddleware(
        { headers: { authorization: `Bearer ${oldToken}` } },
        { status(c) { statusCode = c; return this; }, json(b) { body = b; return this; } },
        () => { nextCalled = true; },
      );
      assert.strictEqual(nextCalled, false, 'Revoked token must not pass auth middleware');
      assert.strictEqual(statusCode, 401);
      assert.strictEqual(body?.code, 'TOKEN_REVOKED');

      // 3) New token with tv:1 passes
      const newToken = jwt.sign({ id: 'u_tv_54', role: 'user', tv: 1, sid: 's2' }, secret, { expiresIn: '1h' });
      nextCalled = false;
      await authMiddleware(
        { headers: { authorization: `Bearer ${newToken}` } },
        { status(c) { statusCode = c; return this; }, json() { return this; } },
        () => { nextCalled = true; },
      );
      assert.strictEqual(nextCalled, true, 'Fresh token with matching tv:1 must pass');
    } finally {
      User.findById = origFindById;
    }
  });

  // ---------------------------------------------------------------------------
  // 6.4: apiKeyAuth anchored path matching
  // ---------------------------------------------------------------------------
  await runCase('[6.4] apiKeyAuth does not exempt arbitrary paths containing /webhook substring', async () => {
    const apiKeyAuth = require('../src/middleware/apiKeyAuth');

    let statusCode = 200;
    let nextCalled = false;
    apiKeyAuth(
      { method: 'POST', path: '/admin/webhook/evil', originalUrl: '/api/admin/webhook/evil', headers: {}, query: {} },
      { status(c) { statusCode = c; return this; }, json() { return this; } },
      () => { nextCalled = true; },
    );
    assert.strictEqual(nextCalled, false, 'Path /admin/webhook/evil must NOT bypass API key auth');
    assert.strictEqual(statusCode, 401);

    nextCalled = false;
    statusCode = 200;
    apiKeyAuth(
      { method: 'POST', path: '/auth/telegram/webhook', originalUrl: '/api/auth/telegram/webhook', headers: {}, query: {} },
      { status(c) { statusCode = c; return this; }, json() { return this; } },
      () => { nextCalled = true; },
    );
    assert.strictEqual(nextCalled, true, 'Exact /auth/telegram/webhook must remain allowed through apiKeyAuth');
  });

  // ---------------------------------------------------------------------------
  // 1.1: /api/system/integrity/* RBAC, projection, limit & filter guard
  // ---------------------------------------------------------------------------
  await runCase('[1.1] /api/system/integrity/* enforces superadmin RBAC, redacts sensitive fields, clamps limit & strips $ operators', async () => {
    const dataIntegrityRoutes = require('../src/routes/dataIntegrityRoutes');
    const securityEnv = require('../src/config/securityEnv');
    const User = require('../src/models/User');
    const secret = securityEnv.getJwtSecret();

    const app = express();
    app.use(express.json());
    app.use('/api/system/integrity', dataIntegrityRoutes);
    const { server, port } = await startApp(app);

    const origFind = User.find;
    const origCount = User.countDocuments;
    let capturedSelect = null;
    let capturedLimit = null;
    let capturedFilter = null;
    try {
      User.find = (filter) => {
        capturedFilter = filter;
        const c = {
          select(sel) { capturedSelect = sel; return c; },
          sort() { return c; },
          skip() { return c; },
          limit(n) { capturedLimit = n; return c; },
          lean() { return Promise.resolve([{ _id: 'u1', fullName: 'Safe User' }]); },
        };
        return c;
      };
      User.countDocuments = () => Promise.resolve(1);

      // Unauth -> 401
      const rUnauth = await reqJson(port, 'GET', '/api/system/integrity/diagnostics');
      assert.strictEqual(rUnauth.status, 401, `Unauth integrity/diagnostics should be 401, got ${rUnauth.status}`);

      // Dispatcher -> 403
      const dispToken = jwt.sign({ id: 'adm_d', role: 'dispatcher', tokenType: 'admin_toc' }, secret, { expiresIn: '1h' });
      const rDisp = await reqJson(port, 'GET', '/api/system/integrity/diagnostics', null, {
        Authorization: `Bearer ${dispToken}`,
      });
      assert.strictEqual(rDisp.status, 403, `Dispatcher should get 403 on integrity/diagnostics, got ${rDisp.status}`);

      // Superadmin -> 200 on POST /query with projection, limit clamp, and $ operator stripping
      const saToken = jwt.sign({ id: 'adm_sa', role: 'superadmin', tokenType: 'admin_toc' }, secret, { expiresIn: '1h' });
      const rList = await reqJson(
        port,
        'POST',
        '/api/system/integrity/query',
        { collection: 'User', limit: 9999, filter: { $where: '1==1', role: 'user' } },
        { Authorization: `Bearer ${saToken}` },
      );
      assert.strictEqual(rList.status, 200, `Superadmin query failed: ${rList.status} ${rList.raw}`);
      assert.ok(capturedLimit <= 100, `Limit must be clamped <= 100, got ${capturedLimit}`);
      assert.strictEqual(Object.prototype.hasOwnProperty.call(capturedFilter || {}, '$where'), false, '$where must be stripped from filter');
      assert.ok(typeof capturedSelect === 'string' && capturedSelect.includes('-password') && capturedSelect.includes('-realPin') && capturedSelect.includes('-duressPin') && capturedSelect.includes('-resetPasswordToken'), `Sensitive fields must be excluded via select(), got: ${capturedSelect}`);
    } finally {
      User.find = origFind;
      User.countDocuments = origCount;
      server.close();
    }
  });

  // ---------------------------------------------------------------------------
  // 1.2: resetPassword rejects raw DB hash
  // ---------------------------------------------------------------------------
  await runCase('[1.2] resetPassword rejects submitting raw resetPasswordToken hash from DB', async () => {
    const authService = require('../src/services/authService');
    const User = require('../src/models/User');
    const origFindOne = User.findOne;
    try {
      const rawCode = '847291';
      const storedHash = authService.hashSecret('reset:u_reset_54', rawCode);
      const fakeUser = {
        _id: 'u_reset_54',
        email: 'reset54@safesolo.vn',
        fullName: 'Reset User',
        resetPasswordToken: storedHash,
        resetPasswordExpires: new Date(Date.now() + 10 * 60 * 1000),
        tokenVersion: 0,
        save: async () => {},
      };
      User.findOne = () => makeChain(fakeUser);

      let rejectedWith400 = false;
      try {
        await authService.resetPassword({
          identifier: 'reset54@safesolo.vn',
          resetCode: storedHash,
          newPassword: 'NewStrongPass123!',
        });
      } catch (err) {
        rejectedWith400 = err?.statusCode === 400;
      }
      assert.strictEqual(rejectedWith400, true, 'resetPassword MUST reject raw DB hash string with HTTP 400');
    } finally {
      User.findOne = origFindOne;
    }
  });

  // ---------------------------------------------------------------------------
  // 1.3: /api/users/* role escalation, admin list, self/admin IDOR, family-ping, PIN lockout
  // ---------------------------------------------------------------------------
  await runCase('[1.3] /api/users/* blocks role escalation, locks GET /users, enforces IDOR on /:id/*, allows family-ping & locks PIN brute force', async () => {
    const { apiRouter } = require('../src/routes/index');
    const User = require('../src/models/User');
    const AlertPolicy = require('../src/models/AlertPolicy');
    const SecuritySetting = require('../src/models/SecuritySetting');
    const AutomationSetting = require('../src/models/AutomationSetting');
    const FriendConnection = require('../src/models/FriendConnection');
    const GuardianRelationship = require('../src/models/GuardianRelationship');
    const CheckInHistory = require('../src/models/CheckInHistory');
    const AlertEvent = require('../src/models/AlertEvent');
    const MedicalProfile = require('../src/models/MedicalProfile');
    const InteractionEvent = require('../src/models/InteractionEvent');
    const securityEnv = require('../src/config/securityEnv');
    const secret = securityEnv.getJwtSecret();

    const app = express();
    app.use(express.json());
    app.use('/api', apiRouter);
    const { server, port } = await startApp(app);

    const origFindById = User.findById;
    const origFindOne = User.findOne;
    const origCreate = User.create;
    const origSave = User.prototype.save;
    const origAPFindOne = AlertPolicy.findOne;
    const origAPCreate = AlertPolicy.create;
    const origSSFindOne = SecuritySetting.findOne;
    const origSSCreate = SecuritySetting.create;
    const origASFindOne = AutomationSetting.findOne;
    const origASCreate = AutomationSetting.create;
    const origFCFindOne = FriendConnection.findOne;
    const origFCFind = FriendConnection.find;
    const origGRFind = GuardianRelationship.find;
    const origCHCreate = CheckInHistory.create;
    const origAECreate = AlertEvent.create;
    const origMPFindOne = MedicalProfile.findOne;
    const origMPCreate = MedicalProfile.create;
    const origIECreate = InteractionEvent.create;
    let savedRole = null;
    try {
      User.findById = (id) => {
        if (String(id) === 'u_pin_54') {
          return makeChain({
            _id: 'u_pin_54',
            role: 'user',
            tokenVersion: 0,
            realPin: '1234',
            duressPin: '9999',
          });
        }
        return makeChain({ _id: String(id), role: 'user', tokenVersion: 0 });
      };
      User.findOne = () => makeChain(null);
      User.prototype.save = async function () {
        savedRole = this.role;
        return this;
      };
      AlertPolicy.findOne = () => makeChain(null);
      AlertPolicy.create = async (d) => ({ _id: 'ap_1', ...d });
      SecuritySetting.findOne = () => makeChain(null);
      SecuritySetting.create = async (d) => ({ _id: 'ss_1', ...d });
      AutomationSetting.findOne = () => makeChain(null);
      AutomationSetting.create = async (d) => ({ _id: 'as_1', ...d });
      FriendConnection.findOne = () => makeChain(null);
      FriendConnection.find = () => makeChain([]);
      GuardianRelationship.find = () => makeChain([]);
      CheckInHistory.create = async (d) => ({ _id: 'ch_1', ...d });
      AlertEvent.create = async (d) => ({ _id: 'ae_1', ...d });
      MedicalProfile.findOne = () => makeChain(null);
      MedicalProfile.create = async (d) => ({ _id: 'mp_1', ...d });
      InteractionEvent.create = async (d) => ({ _id: 'ie_1', ...d });

      User.create = async (doc) => {
        savedRole = doc.role;
        return { _id: 'u_new_54', ...doc, save: async () => {} };
      };

      // (a) POST /api/users/register ignores body.role = 'admin'
      const rReg = await reqJson(port, 'POST', '/api/users/register', {
        fullName: 'Attacker',
        phoneNumber: '0909545454',
        email: 'attacker54@safesolo.vn',
        password: 'Password123!',
        role: 'admin',
      });
      assert.strictEqual(savedRole, 'user', `User registration must force role=user (status=${rReg.status}, savedRole=${savedRole})`);

      // (b) GET /api/users without Admin JWT -> 401
      const rListUnauth = await reqJson(port, 'GET', '/api/users');
      assert.strictEqual(rListUnauth.status, 401, `GET /api/users without auth must return 401, got ${rListUnauth.status}`);

      // (c) /api/users/:id without JWT -> 401; User A targeting User B -> 403
      const rDashUnauth = await reqJson(port, 'GET', '/api/users/u_victim');
      assert.strictEqual(rDashUnauth.status, 401, `Unauth /users/:id must be 401, got ${rDashUnauth.status}`);

      const tokenA = jwt.sign({ id: 'u_actor_a', role: 'user', tv: 0 }, secret, { expiresIn: '1h' });
      const rDashIdor = await reqJson(port, 'GET', '/api/users/u_victim', null, {
        Authorization: `Bearer ${tokenA}`,
      });
      assert.strictEqual(rDashIdor.status, 403, `Cross-user /users/:id must be 403, got ${rDashIdor.status}`);

      // (d) POST /api/users/:id/family-ping: unauth -> 401; User A -> User B must NOT be blocked by requireSelfOrAdmin
      const rPingUnauth = await reqJson(port, 'POST', '/api/users/u_victim/family-ping', { message: 'hi' });
      assert.strictEqual(rPingUnauth.status, 401, `Unauth family-ping must be 401, got ${rPingUnauth.status}`);

      const rPingCross = await reqJson(port, 'POST', '/api/users/u_victim/family-ping', { message: 'are you ok?' }, {
        Authorization: `Bearer ${tokenA}`,
      });
      assert.notStrictEqual(rPingCross.body?.code, 'FORBIDDEN_USER_SCOPE', 'family-ping must allow authenticated caller targeting another user');

      // (e) verifySecurityPin lockout after 5 wrong tries -> 429
      const tokenPin = jwt.sign({ id: 'u_pin_54', role: 'user', tv: 0 }, secret, { expiresIn: '1h' });
      let lastPinStatus = 0;
      for (let i = 0; i < 6; i++) {
        const rp = await reqJson(port, 'POST', '/api/users/u_pin_54/security-settings/verify-pin', { pin: '0000' }, {
          Authorization: `Bearer ${tokenPin}`,
        });
        lastPinStatus = rp.status;
      }
      assert.strictEqual(lastPinStatus, 429, `Expected 429 lockout on 6th wrong PIN attempt, got ${lastPinStatus}`);
    } finally {
      User.findById = origFindById;
      User.findOne = origFindOne;
      User.create = origCreate;
      User.prototype.save = origSave;
      AlertPolicy.findOne = origAPFindOne;
      AlertPolicy.create = origAPCreate;
      SecuritySetting.findOne = origSSFindOne;
      SecuritySetting.create = origSSCreate;
      AutomationSetting.findOne = origASFindOne;
      AutomationSetting.create = origASCreate;
      FriendConnection.findOne = origFCFindOne;
      FriendConnection.find = origFCFind;
      GuardianRelationship.find = origGRFind;
      CheckInHistory.create = origCHCreate;
      AlertEvent.create = origAECreate;
      MedicalProfile.findOne = origMPFindOne;
      MedicalProfile.create = origMPCreate;
      InteractionEvent.create = origIECreate;
      server.close();
    }
  });

  // ---------------------------------------------------------------------------
  // 2.1: /api/auth/sessions* requires JWT & ignores query/body userId
  // ---------------------------------------------------------------------------
  await runCase('[2.1] /api/auth/sessions* requires JWT and ignores spoofed userId param', async () => {
    const authRoutes = require('../src/routes/authRoutes');
    const User = require('../src/models/User');
    const securityEnv = require('../src/config/securityEnv');
    const secret = securityEnv.getJwtSecret();

    const app = express();
    app.use(express.json());
    app.use('/api/auth', authRoutes);
    const { server, port } = await startApp(app);

    const origFindById = User.findById;
    const lookedUpIds = [];
    try {
      User.findById = (id) => {
        lookedUpIds.push(String(id));
        return makeChain({
          _id: String(id),
          role: 'user',
          tokenVersion: 0,
          activeSessions: [{ sessionId: 's_existing', isCurrent: true }],
          save: async () => {},
        });
      };

      const r1 = await reqJson(port, 'GET', '/api/auth/sessions?userId=victim_id');
      assert.strictEqual(r1.status, 401, `Unauth GET /auth/sessions must be 401, got ${r1.status}`);

      const r2 = await reqJson(port, 'POST', '/api/auth/sessions/revoke-others', { userId: 'victim_id' });
      assert.strictEqual(r2.status, 401, `Unauth POST /auth/sessions/revoke-others must be 401, got ${r2.status}`);

      const tokenSelf = jwt.sign({ id: 'u_self_54', role: 'user', tv: 0 }, secret, { expiresIn: '1h' });
      lookedUpIds.length = 0;
      const r3 = await reqJson(port, 'GET', '/api/auth/sessions?userId=victim_id', null, {
        Authorization: `Bearer ${tokenSelf}`,
      });
      assert.strictEqual(r3.status, 200, `Authenticated GET /auth/sessions failed: ${r3.status}`);
      assert.strictEqual(lookedUpIds.includes('victim_id'), false, 'GET /auth/sessions must never query spoofed ?userId');
    } finally {
      User.findById = origFindById;
      server.close();
    }
  });

  // ---------------------------------------------------------------------------
  // 2.2: /api/moments* requires JWT & strict ownership on deleteMoment
  // ---------------------------------------------------------------------------
  await runCase('[2.2] /api/moments* requires JWT and enforces strict owner check on DELETE', async () => {
    const momentRoutes = require('../src/routes/momentRoutes');
    const SafeMoment = require('../src/models/SafeMoment');
    const User = require('../src/models/User');
    const securityEnv = require('../src/config/securityEnv');
    const secret = securityEnv.getJwtSecret();

    const app = express();
    app.use(express.json());
    app.use('/api/moments', momentRoutes);
    const { server, port } = await startApp(app);

    const origUserFindById = User.findById;
    const origMomentFindById = SafeMoment.findById;
    try {
      User.findById = (id) => makeChain({ _id: String(id), role: 'user', tokenVersion: 0 });
      SafeMoment.findById = () => makeChain({ _id: 'm_1', userId: 'u_owner_54' });

      const rGetUnauth = await reqJson(port, 'GET', '/api/moments', null, { 'x-api-key': 'android-app-key-abc' });
      assert.strictEqual(rGetUnauth.status, 401, `Unauth GET /moments must be 401, got ${rGetUnauth.status}`);

      const rDelUnauth = await reqJson(port, 'DELETE', '/api/moments/m_1', null, { 'x-api-key': 'android-app-key-abc' });
      assert.strictEqual(rDelUnauth.status, 401, `Unauth DELETE /moments/:id must be 401, got ${rDelUnauth.status}`);

      const tokenStranger = jwt.sign({ id: 'u_stranger_54', role: 'user', tv: 0 }, secret, { expiresIn: '1h' });
      const rDelStranger = await reqJson(port, 'DELETE', '/api/moments/m_1', null, {
        'x-api-key': 'android-app-key-abc',
        Authorization: `Bearer ${tokenStranger}`,
      });
      assert.strictEqual(rDelStranger.status, 403, `Stranger DELETE /moments/:id must be 403, got ${rDelStranger.status}`);
    } finally {
      User.findById = origUserFindById;
      SafeMoment.findById = origMomentFindById;
      server.close();
    }
  });

  // ---------------------------------------------------------------------------
  // 2.3: /api/watch/* redaction, X-Watch-Token auth, anti-TOC spoof
  // ---------------------------------------------------------------------------
  await runCase('[2.3] /api/watch/* hides codeHint/token/phone, enforces X-Watch-Token, and blocks spoofed sender=toc', async () => {
    const watchRoutes = require('../src/routes/watchRoutes');
    const { pairingCodes, activePairedDevices } = require('../src/sockets/watchSocket');
    const User = require('../src/models/User');
    const securityEnv = require('../src/config/securityEnv');
    const secret = securityEnv.getJwtSecret();

    const app = express();
    app.use(express.json());
    app.use('/api/watch', watchRoutes);
    const { server, port } = await startApp(app);

    const origFindById = User.findById;
    try {
      User.findById = (id) => makeChain({ _id: String(id), role: 'user', tokenVersion: 0, fullName: 'Victim', phoneNumber: '0901234567' });

      // Request code & check discover does not leak codeHint
      const rReq = await reqJson(port, 'POST', '/api/watch/pair/request-code', { deviceId: 'watch_sec_54' });
      assert.strictEqual(rReq.status, 200);
      const rDisc = await reqJson(port, 'GET', '/api/watch/pair/discover');
      assert.strictEqual(rDisc.status, 200);
      const found = (rDisc.body?.devices || []).find((d) => d.deviceId === 'watch_sec_54');
      assert.ok(found, 'Device should appear in discover');
      assert.strictEqual(found.codeHint, undefined, 'GET /watch/pair/discover must NOT expose codeHint');

      // pair/verify-code without JWT -> 401
      const rVerifyUnauth = await reqJson(port, 'POST', '/api/watch/pair/verify-code', {
        code: rReq.body.code,
        userId: 'u_watch_owner',
      });
      assert.strictEqual(rVerifyUnauth.status, 401, `Unauth pair/verify-code must be 401, got ${rVerifyUnauth.status}`);

      // Pair with owner JWT -> returns watchAuthToken once
      const ownerToken = jwt.sign({ id: 'u_watch_owner', role: 'user', tv: 0 }, secret, { expiresIn: '1h' });
      const rVerify = await reqJson(
        port,
        'POST',
        '/api/watch/pair/verify-code',
        { code: rReq.body.code, userId: 'u_watch_owner' },
        { Authorization: `Bearer ${ownerToken}` },
      );
      assert.strictEqual(rVerify.status, 200, `Authenticated pair/verify-code failed: ${rVerify.status} ${rVerify.raw}`);
      const watchToken = rVerify.body?.watchAuthToken;
      assert.ok(typeof watchToken === 'string' && watchToken.length >= 32, 'pair/verify-code must return one-time watchAuthToken');

      // pair/status unauth must NOT leak watchAuthToken or userPhone
      const rStatus = await reqJson(port, 'GET', '/api/watch/pair/status/watch_sec_54');
      assert.strictEqual(rStatus.status, 200);
      assert.strictEqual(rStatus.body?.watchAuthToken, undefined, 'pair/status must NOT expose watchAuthToken');
      assert.strictEqual(rStatus.body?.watchAuthTokenHash, undefined, 'pair/status must NOT expose watchAuthTokenHash');
      assert.strictEqual(rStatus.body?.userPhone, undefined, 'Unauth pair/status must NOT expose userPhone');

      // POST /packet without token -> 401
      const rPktUnauth = await reqJson(port, 'POST', '/api/watch/packet', {
        action: 'VITALS_UPDATE',
        sender: 'watch',
        payload: { deviceId: 'watch_sec_54', heartRate: 80 },
      });
      assert.strictEqual(rPktUnauth.status, 401, `Unauth POST /watch/packet must be 401, got ${rPktUnauth.status}`);

      // POST /packet with spoofed sender='toc' and normal user JWT -> 403
      const rPktTocSpoof = await reqJson(
        port,
        'POST',
        '/api/watch/packet',
        {
          action: 'FIND_WATCH_PING',
          sender: 'toc',
          payload: { deviceId: 'watch_sec_54', userId: 'u_watch_owner' },
        },
        { Authorization: `Bearer ${ownerToken}` },
      );
      assert.strictEqual(rPktTocSpoof.status, 403, `Spoofed sender=toc from non-admin must be 403, got ${rPktTocSpoof.status}`);

      // POST /packet with valid X-Watch-Token -> 200
      const rPktOk = await reqJson(
        port,
        'POST',
        '/api/watch/packet',
        {
          action: 'VITALS_UPDATE',
          sender: 'watch',
          payload: { deviceId: 'watch_sec_54', heartRate: 78 },
        },
        { 'X-Watch-Token': watchToken },
      );
      assert.strictEqual(rPktOk.status, 200, `Valid X-Watch-Token POST /watch/packet failed: ${rPktOk.status} ${rPktOk.raw}`);
    } finally {
      User.findById = origFindById;
      activePairedDevices.delete('watch_sec_54');
      pairingCodes.clear();
      server.close();
    }
  });

  // ---------------------------------------------------------------------------
  // 2.4: 7 operational routers auth/RBAC + ML wellness-insight IDOR
  // ---------------------------------------------------------------------------
  await runCase('[2.4] 7 operational routers reject unauth mutations and /ml/users/:id/wellness-insight blocks IDOR', async () => {
    const safePointRoutes = require('../src/routes/safePointRoutes');
    const bloodRelayRoutes = require('../src/routes/bloodRelayRoutes');
    const mciRoutes = require('../src/routes/mciRoutes');
    const floodRoutes = require('../src/routes/floodRoutes');
    const ambulancePreAlertRoutes = require('../src/routes/ambulancePreAlertRoutes');
    const communityRoutes = require('../src/routes/communityRoutes');
    const mlRoutes = require('../src/routes/mlRoutes');
    const User = require('../src/models/User');
    const securityEnv = require('../src/config/securityEnv');
    const secret = securityEnv.getJwtSecret();

    const app = express();
    app.use(express.json());
    app.use('/api/safepoints', safePointRoutes);
    app.use('/api/blood', bloodRelayRoutes);
    app.use('/api/mci', mciRoutes);
    app.use('/api/flood', floodRoutes);
    app.use('/api/ambulance', ambulancePreAlertRoutes);
    app.use('/api/community', communityRoutes);
    app.use('/api/ml', mlRoutes);
    const { server, port } = await startApp(app);

    const origFindById = User.findById;
    try {
      User.findById = (id) => makeChain({ _id: String(id), role: 'user', tokenVersion: 0 });

      const unauthChecks = [
        ['POST', '/api/safepoints/sp1/unlock', { incidentId: 'inc1' }],
        ['POST', '/api/blood/create', { bloodType: 'O+' }],
        ['POST', '/api/mci/declare', { title: 'Fake MCI' }],
        ['POST', '/api/flood/sos', { lat: 10, lng: 106 }],
        ['POST', '/api/ambulance/dispatch', { targetHospitalName: 'Cho Ray' }],
        ['POST', '/api/community/hazards', { title: 'Fake hazard' }],
        ['POST', '/api/ml/telemetry', { heartRate: 80 }],
        ['GET', '/api/ml/users/u_victim/wellness-insight', null],
      ];

      for (const [method, urlPath, body] of unauthChecks) {
        const r = await reqJson(port, method, urlPath, body);
        assert.strictEqual(r.status, 401, `${method} ${urlPath} without auth must return 401, got ${r.status}`);
      }

      // Stranger user accessing another user's wellness-insight -> 403
      const strangerToken = jwt.sign({ id: 'u_stranger_ml', role: 'user', tv: 0 }, secret, { expiresIn: '1h' });
      const rMlIdor = await reqJson(port, 'GET', '/api/ml/users/u_victim/wellness-insight', null, {
        Authorization: `Bearer ${strangerToken}`,
      });
      assert.strictEqual(rMlIdor.status, 403, `Stranger GET /ml/users/:id/wellness-insight must be 403, got ${rMlIdor.status}`);
    } finally {
      User.findById = origFindById;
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
