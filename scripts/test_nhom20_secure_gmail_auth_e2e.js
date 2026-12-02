/**
 * Nhóm 20 E2E Security & Convenience Audit:
 *   TC-01: Block unverified raw-email Google spoof (/api/auth/google) & /api/auth/google-mock
 *   TC-02: Gmail OTP stores SHA-256 hash only (never plaintext), assigns SafeID, never leaks OTP in JSON
 *   TC-03: Anti-spam 60s resend cooldown returns HTTP 429
 *   TC-04: Brute-force OTP lockout returns 401 (remaining tries) then 423 Locked after 5 wrong OTPs
 *   TC-05: Valid Gmail OTP issues signed JWT + SafeID + session + trustedDeviceToken, burns OTP single-use
 *   TC-06: Passwordless Gmail user blocks '123456' default password backdoor; forgot-password never leaks resetCodePreview
 *   TC-07: Trusted Device Biometric quick-login succeeds with valid token and immediately returns 401 after revoke-others
 */

const path = require('path');
const crypto = require('crypto');
const backendNodeModules = path.resolve(__dirname, '../backend/node_modules');
require(path.join(backendNodeModules, 'dotenv')).config({ path: path.resolve(__dirname, '../backend/.env') });
const mongoose = require(path.join(backendNodeModules, 'mongoose'));
const User = require('../backend/src/models/User');

const API_URL = process.env.API_URL || 'http://127.0.0.1:4000/api';
const API_KEY = process.env.API_KEY || 'android-app-key-abc';

function assert(cond, msg) {
  if (!cond) throw new Error(`ASSERTION FAILED: ${msg}`);
}

async function api(method, endpoint, body, token = null) {
  const headers = {
    'Content-Type': 'application/json',
    'x-api-key': API_KEY,
  };
  if (token) headers.Authorization = `Bearer ${token}`;
  const res = await fetch(`${API_URL}${endpoint}`, {
    method,
    headers,
    body: body ? JSON.stringify(body) : undefined,
  });
  const json = await res.json().catch(() => ({}));
  return { status: res.status, ok: res.ok, json };
}

async function run() {
  const mongoUri = process.env.MONGODB_URI || 'mongodb://127.0.0.1:27017/Safesolo';
  await mongoose.connect(mongoUri);

  const stamp = Date.now();
  const testEmail = `nhom20.secure.${stamp}@example.com`;
  const bruteEmail = `nhom20.brute.${stamp}@example.com`;
  const createdEmails = [testEmail, bruteEmail];

  try {
    console.log('=== NHOM 20: SECURE GMAIL AUTH PORTAL E2E AUDIT ===');

    // TC-01: Block unverified Google spoof & google-mock
    const spoofRes = await api('POST', '/auth/google', {
      email: 'minhquandoan66@gmail.com',
      name: 'Attacker',
    });
    assert(spoofRes.status === 401, `Expected 401 on raw-email /auth/google spoof, got ${spoofRes.status}`);

    const mockRes = await api('POST', '/auth/google-mock', {
      email: 'minhquandoan66@gmail.com',
    });
    assert(mockRes.status === 403, `Expected 403 on disabled /auth/google-mock, got ${mockRes.status}`);
    console.log('[PASS] TC-01: Unverified Google email spoof (401) & /google-mock (403) strictly blocked');

    // TC-02: Gmail send-otp stores SHA-256 hash only, assigns SafeID, does not leak raw OTP
    const sendRes = await api('POST', '/auth/gmail/send-otp', {
      email: testEmail,
      deviceName: 'Samsung SM-A536E',
    });
    assert(sendRes.status === 200 && sendRes.json?.success === true, `send-otp failed: ${JSON.stringify(sendRes.json)}`);
    assert(!sendRes.json.data.otpPreview, 'OTP must NOT be leaked in response JSON!');
    assert(sendRes.json.data.maskedEmail && sendRes.json.data.maskedEmail.includes('***'), 'Expected maskedEmail');
    assert(sendRes.json.data.expiresInSeconds === 300, 'Expected 5-minute (300s) OTP TTL');

    const dbUser = await User.findOne({ email: testEmail });
    assert(dbUser, 'User should exist in MongoDB after gmail/send-otp');
    assert(!dbUser.otpCode, 'Plaintext otpCode MUST be null');
    assert(dbUser.otpCodeHash && dbUser.otpCodeHash.length === 64, 'otpCodeHash must be 64-char SHA-256 HMAC');
    assert(dbUser.safeId && /^SS-[A-Z0-9]{6}$/.test(dbUser.safeId), `Expected SafeID, got ${dbUser.safeId}`);
    console.log(`[PASS] TC-02: SHA-256 OTP hash stored (plaintext=null), SafeID=${dbUser.safeId}, zero OTP leak`);

    // TC-03: Anti-spam 60s resend cooldown returns 429
    const spamRes = await api('POST', '/auth/gmail/send-otp', {
      email: testEmail,
      deviceName: 'Samsung SM-A536E',
    });
    assert(spamRes.status === 429, `Expected 429 cooldown on rapid resend, got ${spamRes.status}`);
    console.log('[PASS] TC-03: Rapid Gmail OTP resend blocked by 60s cooldown (HTTP 429)');

    // TC-04: Brute-force OTP lockout after 5 consecutive wrong attempts
    const sendBrute = await api('POST', '/auth/gmail/send-otp', {
      email: bruteEmail,
      deviceName: 'Test Attacker',
    });
    assert(sendBrute.status === 200, 'send-otp for brute test should succeed');

    for (let attempt = 1; attempt <= 4; attempt += 1) {
      const bad = await api('POST', '/auth/verify-otp', {
        email: bruteEmail,
        otp: '000001',
      });
      assert(bad.status === 401, `Attempt ${attempt}: expected 401, got ${bad.status}`);
    }
    const fifth = await api('POST', '/auth/verify-otp', {
      email: bruteEmail,
      otp: '000001',
    });
    assert(fifth.status === 423, `5th wrong OTP must lock account with 423, got ${fifth.status}`);
    const resendWhileLocked = await api('POST', '/auth/gmail/send-otp', { email: bruteEmail });
    assert(resendWhileLocked.status === 423, `Resend while OTP-locked must return 423, got ${resendWhileLocked.status}`);
    console.log('[PASS] TC-04: Brute-force OTP protection locked account on 5th failure (HTTP 423)');

    // TC-05: Valid Gmail OTP login -> JWT + SafeID + session + trustedDeviceToken + single-use burn
    const knownOtp = '739284';
    const secret = process.env.JWT_SECRET || 'safesolo-dev-secret';
    dbUser.otpCodeHash = crypto
      .createHmac('sha256', secret)
      .update(`otp:${dbUser._id}:${knownOtp}`)
      .digest('hex');
    dbUser.otpExpiresAt = new Date(Date.now() + 5 * 60 * 1000);
    await dbUser.save();

    const deviceId = `a53_hw_${stamp}`;
    const verifyRes = await api('POST', '/auth/verify-otp', {
      email: testEmail,
      otp: knownOtp,
      deviceId,
      deviceName: 'Samsung SM-A536E',
      trustDevice: true,
    });
    assert(verifyRes.status === 200 && verifyRes.json?.data?.token, `verify-otp failed: ${JSON.stringify(verifyRes.json)}`);
    const jwtToken = verifyRes.json.data.token;
    const trustedDeviceToken = verifyRes.json.data.trustedDeviceToken;
    const sessionId = verifyRes.json.data.sessionId;
    assert(trustedDeviceToken && trustedDeviceToken.length >= 32, 'Expected trustedDeviceToken');
    assert(verifyRes.json.data.user.safeId === dbUser.safeId, 'SafeID returned in verified user');

    // Reusing the same OTP must be rejected (single-use)
    const replayRes = await api('POST', '/auth/verify-otp', {
      email: testEmail,
      otp: knownOtp,
    });
    assert(replayRes.status === 400, `Replaying burned OTP must fail with 400, got ${replayRes.status}`);
    console.log('[PASS] TC-05: Valid Gmail OTP -> JWT + SafeID + trustedDeviceToken + single-use burn verified');

    // TC-06: Passwordless Gmail account rejects '123456' default password backdoor; forgot-password leaks no code
    const backdoorRes = await api('POST', '/auth/login-password', {
      identifier: testEmail,
      password: '123456',
    });
    assert(backdoorRes.status === 400, `Expected 400 blocking 123456 backdoor on Gmail account, got ${backdoorRes.status}`);

    const forgotRes = await api('POST', '/auth/forgot-password', {
      identifier: testEmail,
      channel: 'email',
    });
    assert(forgotRes.status === 200, `forgot-password failed: ${forgotRes.status}`);
    assert(!forgotRes.json.data.resetCodePreview, 'forgot-password MUST NOT expose resetCodePreview!');
    console.log('[PASS] TC-06: Default 123456 password backdoor blocked (400) & forgot-password leaks no reset code');

    // TC-07: Trusted Device Biometric quick-login succeeds, then fails (401) immediately after revoke-others
    const quickRes = await api('POST', '/auth/trusted-login', {
      email: testEmail,
      deviceId,
      trustedDeviceToken,
      deviceName: 'Samsung SM-A536E',
    });
    assert(quickRes.status === 200 && quickRes.json?.data?.token, `trusted-login failed: ${JSON.stringify(quickRes.json)}`);

    // Verify protected profile update (ProfileSetupPage sync) works with the issued JWT
    const profileRes = await api(
      'PUT',
      '/auth/profile',
      {
        fullName: 'Nguyen An Toan',
        phoneNumber: `098${String(stamp).slice(-7)}`,
        emergencyContacts: [{ name: 'Me Lan', phone: '0909111222', relation: 'Me' }],
      },
      quickRes.json.data.token,
    );
    assert(profileRes.status === 200 && profileRes.json?.data?.emergencyContacts?.length === 1, 'Profile setup sync failed');

    // Revoke all other devices (passing a different currentDeviceId simulates revoking this phone remotely)
    const revokeRes = await api(
      'POST',
      '/auth/sessions/revoke-others',
      {
        currentSessionId: sessionId,
        currentDeviceId: 'other_admin_device',
        userId: dbUser._id,
      },
      jwtToken,
    );
    assert(revokeRes.status === 200, 'revoke-others failed');

    const afterRevokeRes = await api('POST', '/auth/trusted-login', {
      email: testEmail,
      deviceId,
      trustedDeviceToken,
    });
    assert(afterRevokeRes.status === 401, `Revoked trusted token must return 401, got ${afterRevokeRes.status}`);
    console.log('[PASS] TC-07: Trusted Device Quick Login + ProfileSync + Remote Revocation (401) verified');

    console.log('=== ALL 7/7 NHOM 20 SECURITY & CONVENIENCE CHECKS PASSED ===');
  } finally {
    await User.deleteMany({ email: { $in: createdEmails } }).catch(() => {});
    await mongoose.disconnect();
  }
}

run().catch((err) => {
  console.error('[FAIL]', err);
  process.exit(1);
});
