/* eslint-disable no-console */
const assert = require('assert');
const RescueIncident = require('../src/models/RescueIncident');
const VolunteerResponse = require('../src/models/VolunteerResponse');
const User = require('../src/models/User');
const KYCDocument = require('../src/models/KYCDocument');
const radarService = require('../src/services/radarService');
const kycController = require('../src/controllers/kycController');
const { hashPin, verifyPin } = require('../src/lib/securityCrypto');
const heroShieldRoutes = require('../src/routes/heroShieldRoutes');
const safeTagRoutes = require('../src/routes/safeTagRoutes');
const emergencyRoutes = require('../src/routes/emergencyRoutes');
const radarRoutes = require('../src/routes/radarRoutes');

async function runTests() {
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

  console.log('=== Nhóm 29 Phase 1: Backend Rescue Ops & Security Verification ===');

  await test('1. Tier-1 Privacy Gate strips exactLat, exactLng, doorCode, phone, medicalSnapshot, shareToken', async () => {
    const fakeIncident = {
      _id: 'inc-privacy-01',
      victimId: 'usr-v1',
      status: 'DISPATCHING_R1',
      incidentType: 'CARDIAC_ARREST',
      severity: 2,
      severityLevel: 'P1_CRITICAL',
      exactLat: 10.762622,
      exactLng: 106.682276,
      fuzzedLat: 10.7641,
      fuzzedLng: 106.6809,
      approxAddress: '123 Nguyễn Trãi, Phường 2, Quận 5, TP.HCM',
      shareToken: 'secret-share-token-abc',
      microLocation: { buildingName: 'Chung cư A', roomNumber: '302', doorCode: '9911#' },
      medicalSnapshot: { bloodType: 'O-', allergies: ['Penicillin'] },
      emergencyAccessPass: { passCode: 'PASS-SECRET' },
      createdAt: new Date(),
    };
    const fuzzed = radarService.serializeIncidentForFuzzedAlert(fakeIncident, {
      distanceKm: 0.42,
      responderRoleOffered: 'PRIMARY_RESPONDER',
    });
    assert.strictEqual(fuzzed.privacyTier, 'TIER_1_FUZZED');
    assert.strictEqual(fuzzed.exactLat, undefined);
    assert.strictEqual(fuzzed.exactLng, undefined);
    assert.strictEqual(fuzzed.microLocation, undefined);
    assert.strictEqual(fuzzed.medicalSnapshot, undefined);
    assert.strictEqual(fuzzed.shareToken, undefined);
    assert.strictEqual(fuzzed.emergencyAccessPass, undefined);
    assert.strictEqual(fuzzed.distanceMeters, 420);
    assert.ok(!String(fuzzed.approxAddress).includes('123 Nguyễn Trãi'), 'House number must be stripped');
  });

  await test('2. RescueIncident hash-chained auditTrail preserves details, prevHash, entryHash & SCENE_HAZARD_HOLD', async () => {
    assert.ok(RescueIncident.ACTIVE_STATUSES.includes('SCENE_HAZARD_HOLD'));
    assert.ok(RescueIncident.TOC_VISIBLE_ACTIVE_STATUSES.includes('ESCALATED_115'));
    const doc = new RescueIncident({
      victimId: 'usr-v2',
      incidentType: 'STROKE',
      exactLat: 10.77,
      exactLng: 106.69,
      fuzzedLat: 10.771,
      fuzzedLng: 106.691,
      maxResponders: 2,
      handshake: { code: '7392', verified: false, breakGlassUnlocked: false },
    });
    const e1 = RescueIncident.appendHashedAudit(doc, {
      action: 'SOS_BROADCASTED',
      actorId: 'usr-v2',
      details: 'Phát SOS đột quỵ',
    });
    const e2 = RescueIncident.appendHashedAudit(doc, {
      action: 'BREAK_GLASS_UNLOCKED',
      actorId: 'hero-1',
      details: 'Mở Break-Glass khi nạn nhân bất tỉnh',
    });
    assert.strictEqual(e1.prevHash, 'GENESIS');
    assert.strictEqual(e2.prevHash, e1.entryHash);
    assert.strictEqual(doc.auditTrail[1].details, 'Mở Break-Glass khi nạn nhân bất tỉnh');
    assert.strictEqual(doc.handshake.code, '7392');
    await doc.validate();
  });

  await test('3. VolunteerResponse enum supports ABORTED_SAFE, CANCELLED, responderRole & partial unique index', async () => {
    const resp = new VolunteerResponse({
      incidentId: 'inc-1',
      volunteerId: 'hero-1',
      status: 'ABORTED_SAFE',
      responderRole: 'SUPPORT_AED_GUIDE',
      abortReason: 'VEHICLE_ISSUE',
    });
    await resp.validate();
    const indexes = VolunteerResponse.schema.indexes();
    const hasUniqueActive = indexes.some(([, opts]) => opts && opts.name === 'unique_active_mission_per_hero');
    const hasCompound = indexes.some(([fields, opts]) => fields.incidentId === 1 && fields.volunteerId === 1 && opts.unique);
    assert.ok(hasUniqueActive, 'Must have partial unique active mission index');
    assert.ok(hasCompound, 'Must have compound unique (incidentId, volunteerId) index');
  });

  await test('4. User & KYCDocument schemas enforce TIER_BLS_FIRST_AID & zero pre-passed exam defaults', async () => {
    const u = new User({
      phoneNumber: '0909123456',
      fullName: 'Red Cross Hero',
      heroTier: 'TIER_BLS_FIRST_AID',
      nextDeadline: new Date(Date.now() + 3600 * 1000),
    });
    await u.validate();
    const kyc = new KYCDocument({
      userId: 'u-kyc-1',
      frontImageUrl: 'f.jpg',
      backImageUrl: 'b.jpg',
    });
    assert.strictEqual(kyc.faceMatchPercentage, 0);
    assert.strictEqual(kyc.livenessVerified, false);
    assert.strictEqual(kyc.theoryExamScore, 0);
    assert.strictEqual(kyc.theoryExamPassed, false);
  });

  await test('5. Bcrypt Duress PIN verifyPin works with hashed PIN and rejects wrong PIN', async () => {
    const hashed = await hashPin('4829');
    assert.strictEqual(await verifyPin('4829', hashed), true);
    assert.strictEqual(await verifyPin('9999', hashed), false);
    assert.strictEqual(await verifyPin('', hashed), false);
  });

  await test('6. Server-side KYC clinical exam ignores forged req.body.score=20 with wrong answers', async () => {
    const req = {
      user: { id: 'usr-exam-test' },
      body: {
        score: 20, // forged score!
        answers: new Array(20).fill(3), // all wrong answers!
      },
    };
    let statusCode = 0;
    let payload = null;
    const origFindOneAndUpdate = KYCDocument.findOneAndUpdate;
    KYCDocument.findOneAndUpdate = async (_q, update) => ({ _id: 'doc-1', ...update });
    try {
      await kycController.submitClinicalExam(req, {
        status(code) {
          statusCode = code;
          return this;
        },
        json(data) {
          payload = data;
        },
      }, (e) => { throw e; });
    } finally {
      KYCDocument.findOneAndUpdate = origFindOneAndUpdate;
    }
    assert.strictEqual(statusCode, 200);
    assert.strictEqual(payload.data.score, 0, 'Must ignore forged score=20 and grade server-side');
    assert.strictEqual(payload.data.isPassed, false);
  });

  await test('7. All 6 new Rescue Ops endpoints & security auth middlewares are mounted on routes', async () => {
    const radarPaths = radarRoutes.stack.filter((l) => l.route).map((l) => l.route.path);
    for (const p of [
      '/:incidentId/decline',
      '/:incidentId/abort',
      '/:incidentId/handshake-verify',
      '/:incidentId/break-glass',
      '/:incidentId/victim-telemetry',
      '/:incidentId/request-backup',
    ]) {
      assert.ok(radarPaths.includes(p), `Missing radar route: ${p}`);
    }

    // Verify HeroShield settle endpoint uses requireAdminAuth
    const settleLayer = heroShieldRoutes.stack.find((l) => l.route?.path === '/claims/:id/settle');
    assert.ok(settleLayer && settleLayer.route.stack.length >= 2, 'HeroShield settle must have auth middleware');

    // Verify SafeTag medical endpoint uses authOrAdmin
    const safeTagMedLayer = safeTagRoutes.stack.find((l) => l.route?.path === '/medical/:code');
    assert.ok(safeTagMedLayer && safeTagMedLayer.route.stack.length >= 2, 'SafeTag medical must have auth middleware');

    // Verify news2-triage is mounted AFTER authOrAdmin on emergencyRoutes
    const authIdx = emergencyRoutes.stack.findIndex((l) => !l.route && l.name === 'authOrAdmin');
    const news2Idx = emergencyRoutes.stack.findIndex((l) => l.route?.path === '/:id/news2-triage');
    assert.ok(authIdx >= 0 && news2Idx > authIdx, 'news2-triage must be behind authOrAdmin');
  });

  await test('8. Admin TOC Phase 3 routes (dispatch-hero, expand-ring, reassign-hero, escalate-115, hero governance) are mounted behind requireAdminAuth', async () => {
    const adminPortalRoutes = require('../src/routes/adminPortalRoutes');
    const adminPortalService = require('../src/services/adminPortalService');
    const adminAuthIdx = adminPortalRoutes.stack.findIndex((l) => !l.route && l.name === 'requireAdminAuth');
    assert.ok(adminAuthIdx >= 0, 'requireAdminAuth middleware must be mounted on adminPortalRoutes');

    const expectedAdminPaths = [
      '/incidents/:id/dispatch-hero',
      '/incidents/:id/expand-ring',
      '/incidents/:id/reassign-hero',
      '/incidents/:id/escalate-115',
      '/heroes/:id/governance',
    ];
    for (const p of expectedAdminPaths) {
      const idx = adminPortalRoutes.stack.findIndex((l) => l.route?.path === p);
      assert.ok(idx > adminAuthIdx, `Admin TOC route ${p} must be mounted after requireAdminAuth`);
    }

    assert.strictEqual(typeof adminPortalService.dispatchHeroesToIncident, 'function');
    assert.strictEqual(typeof adminPortalService.reassignHeroForIncident, 'function');
    assert.strictEqual(typeof adminPortalService.escalateIncidentTo115, 'function');
    assert.strictEqual(typeof adminPortalService.updateHeroGovernance, 'function');
  });

  console.log(`\nALL ${passed} BACKEND NHÓM 29 TESTS PASSED!`);
  process.exit(0);
}

runTests().catch((err) => {
  console.error(err);
  process.exit(1);
});
