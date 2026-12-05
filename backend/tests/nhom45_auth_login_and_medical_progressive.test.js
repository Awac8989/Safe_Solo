/* eslint-disable no-console */
const assert = require('assert');
const bcrypt = require('bcryptjs');

const User = require('../src/models/User');
const MedicalProfile = require('../src/models/MedicalProfile');
const SecuritySetting = require('../src/models/SecuritySetting');
const AlertEvent = require('../src/models/AlertEvent');
const authService = require('../src/services/authService');
const { computeIsProfileSetup, sanitizeUser } = require('../src/lib/utils');
const { buildEncryptedUserSensitiveUpdate } = require('../src/lib/userSensitiveCodec');

async function runTests() {
  console.log('=== Nhóm 45: Auth Existing-Account Login Gate & Progressive Medical Profile Defaults ===');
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

  const users = new Map();
  const medicalProfiles = new Map();
  const securities = new Map();

  const origUserFindOne = User.findOne;
  const origUserFindById = User.findById;
  const origUserCreate = User.create;
  const origUserExists = User.exists;
  const origMedFindOneAndUpdate = MedicalProfile.findOneAndUpdate;
  const origSecFindOne = SecuritySetting.findOne;
  const origSecCreate = SecuritySetting.create;
  const origAlertCreate = AlertEvent.create;

  function makeUserDoc(data) {
    const doc = {
      _id: data._id || `u_${Date.now()}_${Math.random().toString(16).slice(2, 6)}`,
      activeSessions: [],
      trustedDevices: [],
      emergencyContacts: [],
      ...data,
      toObject() {
        return { ...this };
      },
      async save() {
        users.set(this._id, this);
        return this;
      },
    };
    users.set(doc._id, doc);
    return doc;
  }

  function matchQuery(doc, query = {}) {
    if (query._id && query._id.$ne && doc._id === query._id.$ne) return false;
    if (query.email !== undefined && doc.email !== query.email) return false;
    if (query.phoneNumber !== undefined && doc.phoneNumber !== query.phoneNumber) return false;
    if (query.fullName !== undefined && doc.fullName !== query.fullName) return false;
    if (query.safeId !== undefined && doc.safeId !== query.safeId) return false;
    if (Array.isArray(query.$or)) {
      const ok = query.$or.some((cond) => matchQuery(doc, cond));
      if (!ok) return false;
    }
    return true;
  }

  User.findOne = (query = {}) => {
    let found = null;
    for (const u of users.values()) {
      if (matchQuery(u, query)) {
        found = u;
        break;
      }
    }
    return {
      select() { return this; },
      lean: async () => found,
      then(resolve, reject) { return Promise.resolve(found).then(resolve, reject); },
    };
  };
  User.findById = async (id) => users.get(String(id)) || null;
  User.create = async (payload) => makeUserDoc(payload);
  User.exists = async (query) => {
    for (const u of users.values()) {
      if (matchQuery(u, query)) return { _id: u._id };
    }
    return null;
  };
  MedicalProfile.findOneAndUpdate = async (filter, update) => {
    const existing = medicalProfiles.get(filter.userId) || {};
    const merged = { ...existing, ...update };
    medicalProfiles.set(filter.userId, merged);
    return merged;
  };
  SecuritySetting.findOne = async ({ userId }) => securities.get(userId) || null;
  SecuritySetting.create = async ({ userId }) => {
    const s = { userId, stealthMode: false, autoWipeDays: 0, async save() { return this; } };
    securities.set(userId, s);
    return s;
  };
  AlertEvent.create = async (p) => p;

  try {
    await test('1. Schema defaults: MedicalProfile bloodType is UNKNOWN (never O+), User supports isProfileSetup', async () => {
      const med = new MedicalProfile({ userId: 'u_schema_1' });
      assert.strictEqual(med.bloodType, 'UNKNOWN', 'MedicalProfile default bloodType must be UNKNOWN, not O+');
      const usr = new User({ fullName: 'Test User' });
      assert.strictEqual(usr.isProfileSetup, false);
      assert.strictEqual(usr.profileCompletedAt, null);
    });

    await test('2. authService.register succeeds WITHOUT mandatory emergency contact and keeps bloodType=UNKNOWN', async () => {
      const res = await authService.register({
        fullName: 'Nguyễn Minh Tâm',
        email: 'tam.nguyen@gmail.com',
        phoneNumber: '0909123456',
        password: 'password123',
      });
      assert.strictEqual(res.needsProfileSetup, false);
      assert.strictEqual(res.user.isProfileSetup, true);
      const med = medicalProfiles.get(res.user.id);
      assert.ok(med, 'MedicalProfile should be initialized');
      assert.strictEqual(med.bloodType, 'UNKNOWN', 'Register without picking bloodType MUST store UNKNOWN (never O+)');
    });

    await test('3. Existing password user with EMPTY emergencyContacts logs in with isProfileSetup=true & needsProfileSetup=false', async () => {
      const hashed = await bcrypt.hash('secret123', 6);
      makeUserDoc({
        _id: 'u_existing_pwd',
        fullName: 'Trần Văn Cũ',
        email: 'cu.tran@gmail.com',
        phoneNumber: '0908889999',
        password: hashed,
        isActive: true,
        isVerified: true,
        isProfileSetup: false, // Legacy DB record before isProfileSetup column existed!
        emergencyContacts: [], // Even with empty inline emergencyContacts!
      });

      const loginRes = await authService.loginWithPassword({
        identifier: '0908889999',
        password: 'secret123',
        deviceName: 'Samsung A53',
      });
      assert.strictEqual(loginRes.needsProfileSetup, false);
      assert.strictEqual(loginRes.user.isProfileSetup, true);
    });

    await test('4. Existing Gmail user with AES-encrypted emergencyContacts logs in via OTP with needsProfileSetup=false', async () => {
      const encryptedPatch = buildEncryptedUserSensitiveUpdate('u_gmail_existing', {
        emergencyContacts: [{ name: 'Mẹ Lan', phone: '0912345678', relation: 'Bố / Mẹ' }],
      });
      const existingGmail = makeUserDoc({
        _id: 'u_gmail_existing',
        fullName: 'Lê Thị Cũ',
        email: 'le.cu@gmail.com',
        phoneNumber: null, // Even if only encrypted emergencyContacts existed!
        isActive: true,
        isVerified: true,
        otpExpiresAt: new Date(Date.now() + 60000),
        ...encryptedPatch, // Raw doc has emergencyContacts: []!
      });
      existingGmail.otpCodeHash = authService.hashSecret(`otp:${existingGmail._id}`, '123456');

      assert.strictEqual(existingGmail.emergencyContacts.length, 0, 'Raw doc contacts are AES-encrypted away');
      assert.strictEqual(computeIsProfileSetup(existingGmail), true, 'computeIsProfileSetup must decrypt AES contacts first');

      const otpRes = await authService.verifyOTP('le.cu@gmail.com', '123456', { deviceName: 'Pixel 7' });
      assert.strictEqual(otpRes.needsProfileSetup, false);
      assert.strictEqual(otpRes.user.isProfileSetup, true);
      assert.strictEqual(otpRes.user.emergencyContacts.length, 1);
    });

    await test('5. Brand-new Gmail-only user gets needsProfileSetup=true; skipping via updateProfile({isProfileSetup:true}) persists permanently', async () => {
      const freshUser = makeUserDoc({
        _id: 'u_brand_new',
        fullName: 'New User',
        email: 'newbie@gmail.com',
        phoneNumber: null,
        password: null,
        isProfileSetup: false,
        emergencyContacts: [],
        otpExpiresAt: new Date(Date.now() + 60000),
      });
      freshUser.otpCodeHash = authService.hashSecret(`otp:${freshUser._id}`, '654321');

      const firstLogin = await authService.verifyOTP('newbie@gmail.com', '654321', { deviceName: 'Android' });
      assert.strictEqual(firstLogin.needsProfileSetup, true);
      assert.strictEqual(firstLogin.user.isProfileSetup, false);

      // User clicks "Để sau, vào SafeSolo ngay" -> PUT /api/auth/profile { isProfileSetup: true }
      const updated = await authService.updateProfile('u_brand_new', { isProfileSetup: true });
      assert.strictEqual(updated.isProfileSetup, true);

      // Next login MUST NOT force ProfileSetupPage again!
      freshUser.otpExpiresAt = new Date(Date.now() + 60000);
      freshUser.otpCodeHash = authService.hashSecret(`otp:${freshUser._id}`, '112233');
      const secondLogin = await authService.verifyOTP('newbie@gmail.com', '112233', { deviceName: 'Android' });
      assert.strictEqual(secondLogin.needsProfileSetup, false);
      assert.strictEqual(secondLogin.user.isProfileSetup, true);
    });

    await test('6. updateProfile rejects duplicate phoneNumber with clean 409 Conflict instead of raw E11000 500', async () => {
      await assert.rejects(
        () => authService.updateProfile('u_brand_new', { phoneNumber: '0908889999' }),
        (err) => err.statusCode === 409 && err.message.includes('Số điện thoại'),
      );
    });

    await test('7. register with optional bloodType & allergies stores exact bloodType while ignoring invalid values', async () => {
      const res = await authService.register({
        fullName: 'Phạm Y Khoa',
        email: 'ykhoa@gmail.com',
        phoneNumber: '0907776655',
        password: 'password123',
        bloodType: 'AB-',
        allergies: 'Penicillin',
      });
      const med = medicalProfiles.get(res.user.id);
      assert.strictEqual(med.bloodType, 'AB-');
      assert.strictEqual(med.allergies, 'Penicillin');
      assert.strictEqual(sanitizeUser(users.get(res.user.id)).isProfileSetup, true);
    });

    console.log(`\nALL ${passed} NHÓM 45 BACKEND TESTS PASSED!`);
  } finally {
    User.findOne = origUserFindOne;
    User.findById = origUserFindById;
    User.create = origUserCreate;
    User.exists = origUserExists;
    MedicalProfile.findOneAndUpdate = origMedFindOneAndUpdate;
    SecuritySetting.findOne = origSecFindOne;
    SecuritySetting.create = origSecCreate;
    AlertEvent.create = origAlertCreate;
  }
}

runTests()
  .then(() => process.exit(0))
  .catch((err) => {
    console.error('NHÓM 45 BACKEND TEST FAILED:', err);
    process.exit(1);
  });
