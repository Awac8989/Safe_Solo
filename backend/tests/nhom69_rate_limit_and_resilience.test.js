/* eslint-disable no-console */
const { test } = require('node:test');
const assert = require('node:assert/strict');
const express = require('express');
const http = require('http');
const jwt = require('jsonwebtoken');

const {
  shouldSkipGlobalRateLimit,
  resolveRateLimitIdentity,
  createGlobalRateLimiter,
} = require('../src/middleware/globalRateLimiter');
const { getJwtSecret } = require('../src/config/securityEnv');

test('Nhóm 69.1: shouldSkipGlobalRateLimit bypasses SOS/Emergency, Watch, Admin, and Health routes only', () => {
  const skipped = [
    '/api/emergency/sos',
    '/api/emergencies/abc/sbar-brief',
    '/api/v1/emergency/trigger',
    '/api/v1/emergencies/123',
    '/api/watch/vitals/w1',
    '/api/v1/watch/commands/w1',
    '/watch/sync',
    '/api/admin/overview',
    '/api/v1/admin/incidents',
    '/api/health',
    '/health',
  ];
  for (const p of skipped) {
    assert.equal(shouldSkipGlobalRateLimit({ path: p }), true, `Expected skip=true for ${p}`);
  }

  const limited = [
    '/api/friends/lookup',
    '/api/friends/me-card',
    '/api/chat/inbox',
    '/api/solocare-ai/chat',
    '/api/moments',
  ];
  for (const p of limited) {
    assert.equal(shouldSkipGlobalRateLimit({ path: p }), false, `Expected skip=false for ${p}`);
  }
});

test('Nhóm 69.2: resolveRateLimitIdentity isolates authenticated users behind a shared NAT IP', () => {
  const secret = getJwtSecret();
  const tokenA = jwt.sign({ id: 'user-a-001', role: 'admin' }, secret, { expiresIn: '1h' });
  const tokenB = jwt.sign({ id: 'user-b-002', role: 'hero' }, secret, { expiresIn: '1h' });

  const idA = resolveRateLimitIdentity({
    ip: '14.191.196.30',
    headers: { authorization: `Bearer ${tokenA}` },
  });
  const idB = resolveRateLimitIdentity({
    ip: '14.191.196.30',
    headers: { authorization: `Bearer ${tokenB}` },
  });
  const idAnon = resolveRateLimitIdentity({
    ip: '14.191.196.30',
    headers: {},
  });
  const idTampered = resolveRateLimitIdentity({
    ip: '14.191.196.30',
    headers: { authorization: 'Bearer invalid.jwt.signature' },
  });

  assert.equal(idA.isAuthenticated, true);
  assert.equal(idA.key, 'user:user-a-001');
  assert.equal(idB.isAuthenticated, true);
  assert.equal(idB.key, 'user:user-b-002');
  assert.notEqual(idA.key, idB.key);

  assert.equal(idAnon.isAuthenticated, false);
  assert.ok(idAnon.key.startsWith('ip:'));
  assert.equal(idTampered.isAuthenticated, false);
  assert.equal(idTampered.key, idAnon.key);
});

test('Nhóm 69.3: createGlobalRateLimiter isolates users on same IP, returns Vietnamese 429 JSON, and never blocks SOS', async () => {
  const secret = getJwtSecret();
  const tokenA = jwt.sign({ id: 'user-a-nat' }, secret, { expiresIn: '1h' });
  const tokenB = jwt.sign({ id: 'user-b-nat' }, secret, { expiresIn: '1h' });

  const app = express();
  app.use(createGlobalRateLimiter({ windowMs: 60000, limit: 2 }));
  app.get('/api/friends/me-card', (_req, res) => res.json({ success: true }));
  app.post('/api/emergency/sos', (_req, res) => res.json({ success: true, sos: true }));

  const server = http.createServer(app);
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const { port } = server.address();
  const baseUrl = `http://127.0.0.1:${port}`;

  try {
    // User A uses up its 2-request quota -> 3rd gets 429 RATE_LIMITED
    const rA1 = await fetch(`${baseUrl}/api/friends/me-card`, {
      headers: { Authorization: `Bearer ${tokenA}` },
    });
    const rA2 = await fetch(`${baseUrl}/api/friends/me-card`, {
      headers: { Authorization: `Bearer ${tokenA}` },
    });
    const rA3 = await fetch(`${baseUrl}/api/friends/me-card`, {
      headers: { Authorization: `Bearer ${tokenA}` },
    });
    assert.equal(rA1.status, 200);
    assert.equal(rA2.status, 200);
    assert.equal(rA3.status, 429);
    const bodyA3 = await rA3.json();
    assert.equal(bodyA3.success, false);
    assert.equal(bodyA3.code, 'RATE_LIMITED');
    assert.ok(String(bodyA3.error || '').includes('quá nhiều yêu cầu'));

    // User B on the EXACT same IP is unaffected!
    const rB1 = await fetch(`${baseUrl}/api/friends/me-card`, {
      headers: { Authorization: `Bearer ${tokenB}` },
    });
    assert.equal(rB1.status, 200);

    // Unauthenticated SOS is NEVER rate-limited even after IP quota is exhausted
    for (let i = 0; i < 4; i += 1) {
      const rSos = await fetch(`${baseUrl}/api/emergency/sos`, { method: 'POST' });
      assert.equal(rSos.status, 200);
    }
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
});
