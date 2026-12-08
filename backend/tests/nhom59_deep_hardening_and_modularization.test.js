const { describe, test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const linkPreviewService = require('../src/services/linkPreviewService');
const authService = require('../src/services/authService');
const corsConfig = require('../src/lib/corsConfig');
const User = require('../src/models/User');
const { mapMemo } = require('../src/services/emergency/memoHelpers');
const { calcHaversineMeters, HospitalListCache } = require('../src/services/hospital/hospitalCacheHelper');
const { encryptEmergencyMemoPayload } = require('../src/lib/sensitivePayloadCodec');

describe('Nhóm 59 (Gói E): Deep Security Hardening, SSRF, Infra, ExcelJS & Modularization', () => {
  test('1. linkPreviewService blocks IPv6 [::1], IPv4-mapped loopback, metadata IP, DNS failure & SSRF redirects', async () => {
    assert.throws(() => linkPreviewService.validatePublicUrlSync('http://[::1]/admin'), /SSRF/i);
    assert.throws(() => linkPreviewService.validatePublicUrlSync('http://[::ffff:127.0.0.1]/api'), /SSRF/i);
    assert.throws(() => linkPreviewService.validatePublicUrlSync('http://169.254.169.254/latest/meta-data'), /SSRF/i);

    await assert.rejects(
      () => linkPreviewService.assertPublicDns('nonexistent-ssrf-test-domain-59.invalid'),
      /SSRF|DNS|phân giải/i,
    );

    const origFetch = global.fetch;
    try {
      global.fetch = async (_url, opts) => {
        assert.equal(opts.redirect, 'manual');
        return {
          status: 302,
          ok: false,
          headers: new Map([['location', 'http://127.0.0.1:4000/api/health']]),
        };
      };
      await assert.rejects(
        () => linkPreviewService.fetchHtmlSnippet('https://example.com/redirect-ssrf'),
        /SSRF/i,
      );
    } finally {
      global.fetch = origFetch;
    }
  });

  test('2. authService.resetPassword locks out after 5 wrong OTP attempts (429) and invalidates token', async () => {
    const origFindOne = User.findOne;
    let savedCount = 0;
    const fakeUser = {
      _id: 'u-reset-lock-59',
      email: 'lock59@example.com',
      resetPasswordToken: authService.hashSecret('reset:u-reset-lock-59', '654321'),
      resetPasswordExpires: new Date(Date.now() + 10 * 60 * 1000),
      async save() {
        savedCount++;
      },
    };
    try {
      User.findOne = async () => fakeUser;
      authService._resetOtpFailures?.delete('u-reset-lock-59');

      for (let i = 0; i < 4; i += 1) {
        await assert.rejects(
          () => authService.resetPassword({
            identifier: 'lock59@example.com',
            resetCode: '000000',
            newPassword: 'NewPassword123!',
          }),
          (err) => err.statusCode === 400,
        );
      }

      // 5th wrong attempt triggers 429 lockout and clears resetPasswordToken
      await assert.rejects(
        () => authService.resetPassword({
          identifier: 'lock59@example.com',
          resetCode: '000000',
          newPassword: 'NewPassword123!',
        }),
        (err) => err.statusCode === 429,
      );
      assert.equal(fakeUser.resetPasswordToken, null);
      assert.ok(savedCount >= 1);
    } finally {
      User.findOne = origFindOne;
      authService._resetOtpFailures?.delete('u-reset-lock-59');
    }
  });

  test('3. corsConfig derives strict production allowlist instead of wildcard *', () => {
    const origEnv = process.env.NODE_ENV;
    const origCors = process.env.CORS_ORIGINS;
    const origCors2 = process.env.CORS_ORIGIN;
    const origPub = process.env.PUBLIC_WEB_URL;
    try {
      process.env.NODE_ENV = 'production';
      delete process.env.CORS_ORIGINS;
      delete process.env.CORS_ORIGIN;
      process.env.PUBLIC_WEB_URL = 'https://safesolo-102342.eastasia.cloudapp.azure.com';

      const origin = corsConfig.resolveCorsOrigin();
      assert.ok(Array.isArray(origin));
      assert.deepEqual(origin, ['https://safesolo-102342.eastasia.cloudapp.azure.com']);
    } finally {
      process.env.NODE_ENV = origEnv;
      if (origCors !== undefined) process.env.CORS_ORIGINS = origCors;
      if (origCors2 !== undefined) process.env.CORS_ORIGIN = origCors2;
      if (origPub !== undefined) process.env.PUBLIC_WEB_URL = origPub;
      else delete process.env.PUBLIC_WEB_URL;
    }
  });

  test('4. heroCompetencyCatalog hides _peekSessionAnswerKeyForTest in production', () => {
    const origEnv = process.env.NODE_ENV;
    const modPath = require.resolve('../src/services/heroCompetencyCatalog');
    try {
      process.env.NODE_ENV = 'production';
      delete require.cache[modPath];
      const prodCatalog = require('../src/services/heroCompetencyCatalog');
      assert.equal(prodCatalog._peekSessionAnswerKeyForTest, undefined);
    } finally {
      process.env.NODE_ENV = origEnv;
      delete require.cache[modPath];
    }
  });

  test('5. Infra hardening: server.js 1mb/10mb split, Caddy HSTS/CSP, Dockerfile USER node, web-admin exceljs', () => {
    const serverSrc = fs.readFileSync(path.join(__dirname, '../server.js'), 'utf8');
    assert.match(serverSrc, /express\.json\(\{\s*limit:\s*'1mb'\s*\}\)/);
    assert.match(serverSrc, /LARGE_BODY_PREFIXES/);

    const caddy = fs.readFileSync(path.join(__dirname, '../../azure/Caddyfile'), 'utf8');
    assert.match(caddy, /Strict-Transport-Security/);
    assert.match(caddy, /Content-Security-Policy/);

    const dockerfile = fs.readFileSync(path.join(__dirname, '../Dockerfile'), 'utf8');
    assert.match(dockerfile, /^USER node$/m);

    const webPkg = JSON.parse(
      fs.readFileSync(path.join(__dirname, '../../web-admin/package.json'), 'utf8'),
    );
    assert.equal(webPkg.dependencies.xlsx, undefined, 'Vulnerable xlsx must be removed');
    assert.ok(webPkg.dependencies.exceljs, 'exceljs must be installed');
  });

  test('6. Modularized emergency/memoHelpers & hospital/hospitalCacheHelper work accurately', async () => {
    const mapped = mapMemo({
      _id: 'memo-mod-59',
      incidentId: 'inc-59',
      victimId: 'v-59',
      duration: 9,
      lat: 10.77,
      lng: 106.7,
      createdAt: new Date(),
      encryptedPayload: encryptEmergencyMemoPayload({
        incidentId: 'inc-59',
        victimName: 'An',
        approxAddress: 'Q1',
        contentUrl: '/uploads/a.m4a',
        transcript: 'Help',
      }),
    });
    assert.equal(mapped.contentUrl, '/uploads/a.m4a');
    assert.equal(mapped.transcript, 'Help');

    const meters = calcHaversineMeters(10.762622, 106.660172, 10.776889, 106.700806);
    assert.ok(meters > 4000 && meters < 5500);

    const cache = new HospitalListCache(60_000);
    let calls = 0;
    const FakeModel = {
      find() {
        calls++;
        return { lean: async () => [{ code: 'BV1' }] };
      },
    };
    const r1 = await cache.fetchAll(FakeModel);
    assert.equal(r1.length, 1);
    assert.equal(calls, 1);
  });
});
