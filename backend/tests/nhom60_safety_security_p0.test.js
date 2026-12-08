const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const emailService = require('../src/services/emailService');
const mediaUrlSigner = require('../src/lib/mediaUrlSigner');
const heroAntiFraudService = require('../src/services/heroAntiFraudService');
const securityEnv = require('../src/config/securityEnv');
const KYCDocument = require('../src/models/KYCDocument');

const REPO_ROOT = path.resolve(__dirname, '../..');

test('Nhóm 60 P0-A2: emailService.sendMail strips victimEmail from mixed covert Duress recipient array and blocks victim-only sends', async () => {
  const mixedRes = await emailService.sendMail({
    to: ['guardian@example.com', 'victim@example.com'],
    subject: '[COVERT DURESS] Test',
    html: '<p>Silent alert</p>',
    meta: {
      covert: true,
      victimEmail: 'victim@example.com',
      skipHubLogging: true,
      templateType: 'SOS_DURESS_COVERT',
    },
  });
  assert.equal(mixedRes.success, true);
  assert.deepEqual(mixedRes.recipient, ['guardian@example.com']);

  const victimOnlyRes = await emailService.sendMail({
    to: ['victim@example.com'],
    subject: '[COVERT DURESS] Test',
    html: '<p>Silent alert</p>',
    meta: {
      covert: true,
      victimEmail: 'victim@example.com',
      skipHubLogging: true,
      templateType: 'SOS_DURESS_COVERT',
    },
  });
  assert.equal(victimOnlyRes.success, false);
  assert.equal(victimOnlyRes.blockedByDuress, true);
});

test('Nhóm 60 P0-A3: mediaUrlSigner protects wounds/ and accidents/ behind signed URLs or JWT auth', () => {
  assert.equal(mediaUrlSigner.isPrivateUploadPath('wounds/wound-123.jpg'), true);
  assert.equal(mediaUrlSigner.isPrivateUploadPath('/uploads/wounds/wound-123.jpg'), true);
  assert.equal(mediaUrlSigner.isPrivateUploadPath('accidents/accident-timemark-1.jpg'), true);
  assert.equal(mediaUrlSigner.isPrivateUploadPath('/uploads/accidents/accident-timemark-1.jpg'), true);

  const mw = mediaUrlSigner.createUploadAuthMiddleware();
  let statusCode = 200;
  let nextCalled = false;
  const mockRes = {
    setHeader() {},
    status(c) {
      statusCode = c;
      return { json() {} };
    },
  };
  mw({ path: '/wounds/wound-123.jpg', query: {}, headers: {} }, mockRes, () => {
    nextCalled = true;
  });
  assert.equal(nextCalled, false);
  assert.equal(statusCode, 401);

  const signed = mediaUrlSigner.signMediaPath('/uploads/wounds/wound-123.jpg', 300);
  const url = new URL(`https://safesolo.local${signed}`);
  let signedNext = false;
  mw(
    {
      path: '/wounds/wound-123.jpg',
      query: { exp: url.searchParams.get('exp'), sig: url.searchParams.get('sig') },
      headers: {},
    },
    mockRes,
    () => {
      signedNext = true;
    },
  );
  assert.equal(signedNext, true);
});

test('Nhóm 60 P0-A9: KYC Live Challenge blocks bypass when active challenge exists without code, and HMAC secrets are decoupled from JWT_SECRET', async () => {
  const origFindOne = KYCDocument.findOne;
  KYCDocument.findOne = () => ({ lean: async () => null });
  try {
    const bypassAttempt = await heroAntiFraudService.screenKycSubmission({
      userId: 'user-kyc-test-1',
      nationalIdNumber: '079099001234',
      selfieHash: 'abcdef1234567890',
      submittedChallengeCode: '',
      existingDoc: {
        livenessChallenge: {
          code: 'SS-4821',
          expiresAt: new Date(Date.now() + 10 * 60 * 1000),
        },
      },
    });
    assert.equal(bypassAttempt.challengeValid, false);
    assert.ok(bypassAttempt.challengeFlags.includes('MISSING_CHALLENGE_CODE'));

    const validAttempt = await heroAntiFraudService.screenKycSubmission({
      userId: 'user-kyc-test-1',
      nationalIdNumber: '079099001234',
      selfieHash: 'abcdef1234567890',
      submittedChallengeCode: 'ss-4821',
      existingDoc: {
        livenessChallenge: {
          code: 'SS-4821',
          expiresAt: new Date(Date.now() + 10 * 60 * 1000),
        },
      },
    });
    assert.equal(validAttempt.challengeValid, true);
  } finally {
    KYCDocument.findOne = origFindOne;
  }

  // Secret independence from JWT_SECRET rotation
  const envA = {
    NODE_ENV: 'production',
    JWT_SECRET: 'jwt-secret-rotation-a-12345678901234567890',
    DATA_ENCRYPTION_KEY: 'data-encryption-key-stable-12345678901234567890',
  };
  const envB = {
    NODE_ENV: 'production',
    JWT_SECRET: 'jwt-secret-rotation-b-98765432109876543210',
    DATA_ENCRYPTION_KEY: 'data-encryption-key-stable-12345678901234567890',
  };
  assert.equal(securityEnv.getHeroZeroTrustSecret(envA), securityEnv.getHeroZeroTrustSecret(envB));
  assert.equal(securityEnv.getCommsHmacSecret(envA), securityEnv.getCommsHmacSecret(envB));
  assert.notEqual(securityEnv.getHeroZeroTrustSecret(envA), securityEnv.getCommsHmacSecret(envA));
});

test('Nhóm 60 P0-A1 & P0-A8 static guards: client Gemini key removed & Watch 5 uses 33Hz FIFO + shortestAngleDeltaDeg', () => {
  const aiClientSrc = fs.readFileSync(path.join(REPO_ROOT, 'lib/services/ai_solocare_service.dart'), 'utf8');
  assert.doesNotMatch(aiClientSrc, /_fallbackGeminiKeyB64/);
  assert.doesNotMatch(aiClientSrc, /generativelanguage\.googleapis\.com/);
  assert.doesNotMatch(aiClientSrc, /api\.groq\.com/);

  const watchKtSrc = fs.readFileSync(
    path.join(REPO_ROOT, 'android/app/src/main/kotlin/com/example/safesolo/WatchSensorForegroundService.kt'),
    'utf8',
  );
  assert.match(watchKtSrc, /IDLE_MOTION_SAMPLING_US\s*=\s*30_000/);
  assert.match(watchKtSrc, /sm\.registerListener\(this,\s*it,\s*IDLE_MOTION_SAMPLING_US,\s*IDLE_BATCH_LATENCY_US\)/);
  assert.match(watchKtSrc, /private fun shortestAngleDeltaDeg/);
  assert.match(watchKtSrc, /shortestAngleDeltaDeg\(latestRollDeg,\s*preImpactRollDeg\)/);
});
