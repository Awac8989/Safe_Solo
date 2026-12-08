const test = require('node:test');
const assert = require('node:assert/strict');
const jwt = require('jsonwebtoken');

const User = require('../src/models/User');
const authMiddleware = require('../src/middleware/auth');
const authService = require('../src/services/authService');
const { isValidApiKey } = require('../src/middleware/apiKeyAuth');
const {
  signAdminTokenPair,
  refreshAdminToken,
} = require('../src/controllers/adminAuthController');
const { getJwtSecret } = require('../src/config/securityEnv');

function createMockRes() {
  const res = {
    statusCode: 200,
    headers: {},
    body: null,
    setHeader(k, v) {
      this.headers[k] = v;
    },
    status(code) {
      this.statusCode = code;
      return this;
    },
    json(payload) {
      this.body = payload;
      return this;
    },
  };
  return res;
}

test('Nhóm 62 (P1-A9): isValidApiKey constant-time check accepts valid key and rejects wrong/empty keys', () => {
  assert.equal(isValidApiKey('android-app-key-abc'), true);
  assert.equal(isValidApiKey('default-public-api-key-123'), true);
  assert.equal(isValidApiKey('wrong-key'), false);
  assert.equal(isValidApiKey('android-app-key-ab'), false);
  assert.equal(isValidApiKey(''), false);
  assert.equal(isValidApiKey(null), false);
});

test('Nhóm 62 (P0-A7): Single-session logout revokes only sid without bumping tokenVersion for other devices', async () => {
  const origFindById = User.findById;
  const userDoc = {
    _id: '507f1f77bcf86cd799439011',
    id: '507f1f77bcf86cd799439011',
    fullName: 'Nguyễn Minh Quân',
    email: 'quan@safesolo.vn',
    role: 'user',
    isActive: true,
    tokenVersion: 2,
    activeSessions: [
      { sessionId: 'sid-phone-a', deviceName: 'Galaxy A53' },
      { sessionId: 'sid-watch-b', deviceName: 'Galaxy Watch 5' },
    ],
    revokedSessionIds: [],
    refreshTokens: [
      { sessionId: 'sid-phone-a', tokenHash: 'hash-a', revokedAt: null },
      { sessionId: 'sid-watch-b', tokenHash: 'hash-b', revokedAt: null },
    ],
    async save() {
      return this;
    },
  };

  User.findById = async () => userDoc;
  try {
    const tokenA = authService.generateToken(userDoc, 'sid-phone-a');
    const tokenB = authService.generateToken(userDoc, 'sid-watch-b');

    const logoutRes = await authService.logout(userDoc._id, 'sid-phone-a');
    assert.equal(logoutRes.success, true);
    assert.equal(userDoc.tokenVersion, 2, 'Single-session logout must NOT bump global tokenVersion');
    assert.ok(userDoc.revokedSessionIds.includes('sid-phone-a'));
    assert.equal(userDoc.revokedSessionIds.includes('sid-watch-b'), false);

    // Session A bị chặn với mã SESSION_REVOKED (401)
    let nextCalledA = false;
    const resA = createMockRes();
    await authMiddleware(
      { headers: { authorization: `Bearer ${tokenA}` } },
      resA,
      () => {
        nextCalledA = true;
      },
    );
    assert.equal(nextCalledA, false);
    assert.equal(resA.statusCode, 401);
    assert.equal(resA.body?.code, 'SESSION_REVOKED');

    // Session B trên thiết bị khác vẫn hợp lệ!
    let nextCalledB = false;
    const reqB = { headers: { authorization: `Bearer ${tokenB}` } };
    const resB = createMockRes();
    await authMiddleware(reqB, resB, () => {
      nextCalledB = true;
    });
    assert.equal(nextCalledB, true);
    assert.equal(reqB.authSessionId, 'sid-watch-b');
  } finally {
    User.findById = origFindById;
  }
});

test('Nhóm 62 (P0-A7): Refresh token rotates once and revokes entire session on reuse attack', async () => {
  const origFindById = User.findById;
  const userDoc = {
    _id: '507f1f77bcf86cd799439012',
    id: '507f1f77bcf86cd799439012',
    email: 'an@safesolo.vn',
    role: 'user',
    isActive: true,
    tokenVersion: 0,
    revokedSessionIds: [],
    refreshTokens: [],
    async save() {
      return this;
    },
  };

  User.findById = async () => userDoc;
  try {
    const firstRt = authService.issueRefreshTokenForUser(userDoc, 'sid-rot-1', 'Galaxy A53');
    const rotated = await authService.refreshAccessToken(firstRt, { deviceName: 'Galaxy A53' });
    assert.equal(rotated.success, true);
    assert.ok(rotated.token);
    assert.ok(rotated.refreshToken);
    assert.notEqual(rotated.refreshToken, firstRt);

    const decodedAccess = jwt.verify(rotated.token, getJwtSecret());
    assert.equal(decodedAccess.sid, 'sid-rot-1');

    // Tái sử dụng refresh token cũ -> phát hiện reuse attack và khóa luôn sid-rot-1
    await assert.rejects(
      () => authService.refreshAccessToken(firstRt),
      (err) => err && err.statusCode === 401 && err.code === 'REFRESH_TOKEN_REUSED',
    );
    assert.ok(userDoc.revokedSessionIds.includes('sid-rot-1'));

    // Refresh token mới cũng không thể dùng tiếp vì toàn bộ sid-rot-1 đã bị thu hồi
    await assert.rejects(
      () => authService.refreshAccessToken(rotated.refreshToken),
      (err) => err && err.statusCode === 401 && err.code === 'SESSION_REVOKED',
    );
  } finally {
    User.findById = origFindById;
  }
});

test('Nhóm 62 (P0-A7): Admin TOC refresh token rotates single-use JTI and blocks replay', async () => {
  const pair = signAdminTokenPair({
    id: 'admin_01',
    name: 'Đoàn Minh Quân',
    email: 'admin@safesolo.vn',
    role: 'superadmin',
    roleTitle: 'Tổng Chỉ Huy',
    badgeNumber: 'TOC-ADMIN-01',
    shiftStartTime: '08:00',
  });
  assert.ok(pair.token);
  assert.ok(pair.refreshToken);

  const res1 = createMockRes();
  await refreshAdminToken({ body: { refreshToken: pair.refreshToken }, headers: {}, ip: '127.0.0.1' }, res1);
  assert.equal(res1.statusCode, 200);
  assert.equal(res1.body?.success, true);
  assert.ok(res1.body?.data?.token);
  assert.ok(res1.body?.data?.refreshToken);
  assert.notEqual(res1.body?.data?.refreshToken, pair.refreshToken);

  // Phát lại cùng refreshToken cũ -> bị chặn 401 ADMIN_REFRESH_REUSED
  const resReplay = createMockRes();
  await refreshAdminToken({ body: { refreshToken: pair.refreshToken }, headers: {}, ip: '127.0.0.1' }, resReplay);
  assert.equal(resReplay.statusCode, 401);
  assert.equal(resReplay.body?.code, 'ADMIN_REFRESH_REUSED');
});
