/* eslint-disable no-console */
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');

const User = require('../src/models/User');
const SecuritySetting = require('../src/models/SecuritySetting');
const AlertEvent = require('../src/models/AlertEvent');
const emailService = require('../src/services/emailService');
const userController = require('../src/controllers/userController');

function createMockRes() {
  return {
    statusCode: 200,
    body: null,
    status(code) {
      this.statusCode = code;
      return this;
    },
    json(payload) {
      this.body = payload;
      return this;
    },
  };
}

function createInMemoryStore(initialUser = {}) {
  const userDoc = {
    _id: '65f000000000000000000049',
    fullName: 'Đoàn Minh Quân',
    email: 'minhquan.demo@gmail.com',
    phoneNumber: '0901234567',
    realPin: '',
    duressPin: '',
    saveCalls: 0,
    async save() {
      this.saveCalls += 1;
      return this;
    },
    ...initialUser,
  };

  let securityDoc = {
    _id: 'sec-49',
    userId: userDoc._id,
    stealthMode: false,
    autoWipeDays: 0,
    encryptionEnabled: true,
    lastAutoWipeDueAt: null,
    pinHint: '',
    allowBiometricRecovery: true,
    pinUpdatedAt: null,
    pinRecoveryOtpHash: '',
    pinRecoveryOtpExpiresAt: null,
    pinRecoveryOtpSentAt: null,
    pinRecoveryAttempts: 0,
    async save() {
      return this;
    },
  };

  const alertEvents = [];
  const sentEmails = [];

  const orig = {
    userFindById: User.findById,
    secFindOne: SecuritySetting.findOne,
    secCreate: SecuritySetting.create,
    secFindOneAndUpdate: SecuritySetting.findOneAndUpdate,
    alertCreate: AlertEvent.create,
    sendRecoveryEmail: emailService.sendStealthPinRecoveryOtpEmail,
  };

  User.findById = (id) => {
    const matched = String(id) === String(userDoc._id) ? userDoc : null;
    const promise = Promise.resolve(matched);
    promise.select = () => ({
      lean: async () => matched,
    });
    return promise;
  };

  SecuritySetting.findOne = async ({ userId }) =>
    String(userId) === String(userDoc._id) ? securityDoc : null;

  SecuritySetting.create = async (doc) => {
    securityDoc = {
      ...securityDoc,
      ...doc,
      async save() {
        return this;
      },
    };
    return securityDoc;
  };

  SecuritySetting.findOneAndUpdate = async (_query, update) => {
    securityDoc = {
      ...securityDoc,
      ...update,
      async save() {
        return this;
      },
    };
    return securityDoc;
  };

  AlertEvent.create = async (payload) => {
    const row = { _id: `evt-${alertEvents.length + 1}`, createdAt: new Date(), ...payload };
    alertEvents.push(row);
    return row;
  };

  emailService.sendStealthPinRecoveryOtpEmail = async (toEmail, payload) => {
    sentEmails.push({ toEmail, ...payload });
    return { success: true, mode: 'gmail-live' };
  };

  return {
    userDoc,
    getSecurityDoc: () => securityDoc,
    alertEvents,
    sentEmails,
    restore() {
      User.findById = orig.userFindById;
      SecuritySetting.findOne = orig.secFindOne;
      SecuritySetting.create = orig.secCreate;
      SecuritySetting.findOneAndUpdate = orig.secFindOneAndUpdate;
      AlertEvent.create = orig.alertCreate;
      emailService.sendStealthPinRecoveryOtpEmail = orig.sendRecoveryEmail;
    },
  };
}

async function runTests() {
  console.log('=== Nhóm 49: Stealth Calculator Custom PIN & Gmail OTP Recovery Backend ===');
  let passed = 0;

  async function test(name, fn) {
    try {
      await fn();
      passed += 1;
      console.log(`  [PASS] ${name}`);
    } catch (err) {
      console.error(`  [FAIL] ${name}:`, err.message);
      throw err;
    }
  }

  await test('1. updateSecuritySettings validates PIN format, blocks duress == real, requires PIN before stealthMode & stores bcrypt hashes without leaking plaintext', async () => {
    const store = createInMemoryStore();
    try {
      // 1a. Reject stealthMode: true when no custom PIN exists
      const resNoPin = createMockRes();
      await userController.updateSecuritySettings(
        { params: { id: store.userDoc._id }, body: { stealthMode: true } },
        resNoPin,
      );
      assert.equal(resNoPin.statusCode, 400);
      assert.equal(resNoPin.body.code, 'STEALTH_PIN_REQUIRED');

      // 1b. Reject short PIN (< 4 digits)
      const resShort = createMockRes();
      await userController.updateSecuritySettings(
        { params: { id: store.userDoc._id }, body: { realPin: '123' } },
        resShort,
      );
      assert.equal(resShort.statusCode, 400);
      assert.equal(resShort.body.code, 'INVALID_REAL_PIN_FORMAT');

      // 1c. Reject realPin === duressPin
      const resDup = createMockRes();
      await userController.updateSecuritySettings(
        { params: { id: store.userDoc._id }, body: { realPin: '250899', duressPin: '250899' } },
        resDup,
      );
      assert.equal(resDup.statusCode, 400);
      assert.equal(resDup.body.code, 'DURESS_EQUALS_REAL_PIN');

      // 1d. Valid custom PIN + Duress PIN + Hint + stealthMode: true
      const resOk = createMockRes();
      await userController.updateSecuritySettings(
        {
          params: { id: store.userDoc._id },
          body: {
            realPin: '250899',
            duressPin: '778899',
            pinHint: 'Ngày sinh của mẹ',
            allowBiometricRecovery: true,
            stealthMode: true,
            autoWipeDays: 0,
          },
        },
        resOk,
      );
      assert.equal(resOk.statusCode, 200);
      assert.equal(resOk.body.stealthMode, true);
      assert.equal(resOk.body.hasRealPin, true);
      assert.equal(resOk.body.hasDuressPin, true);
      assert.equal(resOk.body.pinHint, 'Ngày sinh của mẹ');
      assert.equal(resOk.body.recoveryEmailMasked, 'mi***@gmail.com');
      // Never return plaintext PINs!
      assert.equal(resOk.body.realPin, undefined);
      assert.equal(resOk.body.duressPin, undefined);
      // Stored as bcrypt hash
      assert.ok(store.userDoc.realPin.startsWith('$2'), 'realPin must be bcrypt-hashed');
      assert.ok(store.userDoc.duressPin.startsWith('$2'), 'duressPin must be bcrypt-hashed');
      assert.notEqual(store.userDoc.realPin, '250899');
    } finally {
      store.restore();
    }
  });

  await test('2. verifySecurityPin accurately distinguishes REAL, DURESS, and NONE (no 1909 fallback)', async () => {
    const store = createInMemoryStore();
    try {
      await userController.updateSecuritySettings(
        {
          params: { id: store.userDoc._id },
          body: { realPin: '4826', duressPin: '9911', stealthMode: true },
        },
        createMockRes(),
      );

      const resReal = createMockRes();
      await userController.verifySecurityPin(
        { params: { id: store.userDoc._id }, body: { pin: '4826' } },
        resReal,
      );
      assert.equal(resReal.statusCode, 200);
      assert.equal(resReal.body.matched, 'REAL');

      const resDuress = createMockRes();
      await userController.verifySecurityPin(
        { params: { id: store.userDoc._id }, body: { pin: '9911' } },
        resDuress,
      );
      assert.equal(resDuress.statusCode, 200);
      assert.equal(resDuress.body.matched, 'DURESS');

      const resDefault = createMockRes();
      await userController.verifySecurityPin(
        { params: { id: store.userDoc._id }, body: { pin: '1909' } },
        resDefault,
      );
      assert.equal(resDefault.statusCode, 200);
      assert.equal(resDefault.body.matched, 'NONE');
    } finally {
      store.restore();
    }
  });

  await test('3. sendPinRecoveryOtp dispatches 6-digit Gmail OTP, stores SHA-256 hash & enforces 60s resend cooldown', async () => {
    const store = createInMemoryStore();
    try {
      // Email mismatch blocked
      const resMismatch = createMockRes();
      await userController.sendPinRecoveryOtp(
        { params: { id: store.userDoc._id }, body: { email: 'hacker@gmail.com' } },
        resMismatch,
      );
      assert.equal(resMismatch.statusCode, 403);
      assert.equal(resMismatch.body.code, 'EMAIL_MISMATCH');

      // Valid request dispatches Gmail email
      const resSent = createMockRes();
      await userController.sendPinRecoveryOtp(
        { params: { id: store.userDoc._id }, body: { email: 'minhquan.demo@gmail.com' } },
        resSent,
      );
      assert.equal(resSent.statusCode, 200);
      assert.equal(resSent.body.success, true);
      assert.equal(resSent.body.maskedEmail, 'mi***@gmail.com');
      assert.equal(store.sentEmails.length, 1);
      assert.match(store.sentEmails[0].otpCode, /^\d{6}$/);
      assert.notEqual(store.getSecurityDoc().pinRecoveryOtpHash, store.sentEmails[0].otpCode);
      assert.equal(store.getSecurityDoc().pinRecoveryOtpHash.length, 64);

      // Immediate second send blocked by 60s cooldown
      const resCooldown = createMockRes();
      await userController.sendPinRecoveryOtp(
        { params: { id: store.userDoc._id }, body: {} },
        resCooldown,
      );
      assert.equal(resCooldown.statusCode, 429);
      assert.equal(resCooldown.body.code, 'OTP_COOLDOWN');
      assert.ok(resCooldown.body.retryAfterSeconds > 0);
    } finally {
      store.restore();
    }
  });

  await test('4. recoverSecurityPin blocks wrong/expired/duress-conflict OTP and cleanly resets PIN + disables stealthMode on valid OTP', async () => {
    const store = createInMemoryStore();
    try {
      // Seed custom PIN + Duress PIN + stealthMode: true
      await userController.updateSecuritySettings(
        {
          params: { id: store.userDoc._id },
          body: { realPin: '4826', duressPin: '9911', stealthMode: true },
        },
        createMockRes(),
      );

      // Request OTP
      await userController.sendPinRecoveryOtp(
        { params: { id: store.userDoc._id }, body: {} },
        createMockRes(),
      );
      const liveOtp = store.sentEmails[0].otpCode;
      const wrongOtp = liveOtp === '000000' ? '111111' : '000000';

      // Wrong OTP rejected & decrements remainingAttempts
      const resWrong = createMockRes();
      await userController.recoverSecurityPin(
        { params: { id: store.userDoc._id }, body: { otpCode: wrongOtp, newRealPin: '654321' } },
        resWrong,
      );
      assert.equal(resWrong.statusCode, 400);
      assert.equal(resWrong.body.code, 'OTP_INCORRECT');
      assert.equal(resWrong.body.remainingAttempts, 4);

      // Valid OTP but new PIN == duressPin rejected
      const resDuressConflict = createMockRes();
      await userController.recoverSecurityPin(
        { params: { id: store.userDoc._id }, body: { otpCode: liveOtp, newRealPin: '9911' } },
        resDuressConflict,
      );
      assert.equal(resDuressConflict.statusCode, 400);
      assert.equal(resDuressConflict.body.code, 'DURESS_EQUALS_REAL_PIN');

      // Valid OTP + brand new PIN -> succeeds, resets PIN, turns off stealthMode, clears OTP, logs audit event!
      const resRecover = createMockRes();
      await userController.recoverSecurityPin(
        {
          params: { id: store.userDoc._id },
          body: { otpCode: liveOtp, newRealPin: '654321', pinHint: 'PIN mới đặt lại' },
        },
        resRecover,
      );
      assert.equal(resRecover.statusCode, 200);
      assert.equal(resRecover.body.recovered, true);
      assert.equal(resRecover.body.security.stealthMode, false);
      assert.equal(resRecover.body.security.pinHint, 'PIN mới đặt lại');
      assert.equal(store.getSecurityDoc().pinRecoveryOtpHash, '');
      assert.ok(
        store.alertEvents.some((e) => e.status === 'STEALTH_PIN_RECOVERED'),
        'Must write STEALTH_PIN_RECOVERED audit alert event',
      );

      // Verify new PIN works and old PIN no longer unlocks
      const verifyNew = createMockRes();
      await userController.verifySecurityPin(
        { params: { id: store.userDoc._id }, body: { pin: '654321' } },
        verifyNew,
      );
      assert.equal(verifyNew.body.matched, 'REAL');

      const verifyOld = createMockRes();
      await userController.verifySecurityPin(
        { params: { id: store.userDoc._id }, body: { pin: '4826' } },
        verifyOld,
      );
      assert.equal(verifyOld.body.matched, 'NONE');
    } finally {
      store.restore();
    }
  });

  await test('5. Routes & Email service wire all Stealth PIN recovery endpoints cleanly', () => {
    const routesSrc = fs.readFileSync(path.join(__dirname, '../src/routes/index.js'), 'utf8');
    assert.ok(routesSrc.includes('/users/:id/security-settings/verify-pin'));
    assert.ok(routesSrc.includes('/users/:id/security-settings/send-recovery-otp'));
    assert.ok(routesSrc.includes('/users/:id/security-settings/recover-pin'));
    assert.equal(typeof emailService.sendStealthPinRecoveryOtpEmail, 'function');
  });

  console.log(`ALL ${passed} NHÓM 49 BACKEND TESTS PASSED!`);
}

runTests()
  .then(() => process.exit(0))
  .catch((err) => {
    console.error('Nhóm 49 Backend test suite FAILED:', err);
    process.exit(1);
  });
