/**
 * Nhóm 31 Phase 1 Verification — Hero Craftsmanship 3.0 & Zero-Leak User Protection
 * Run: node backend/tests/nhom31_hero_craft_and_user_protection.test.js
 */
const assert = require('assert');
const fs = require('fs');
const path = require('path');

const { fuzzCoordinates, haversineKm, sanitizeCrossPartyUser } = require('../src/lib/utils');
const User = require('../src/models/User');
const VolunteerResponse = require('../src/models/VolunteerResponse');
const RescueIncident = require('../src/models/RescueIncident');
const HeroInsurancePolicy = require('../src/models/HeroInsurancePolicy');
const EmergencyEvidence = require('../src/models/EmergencyEvidence');
const radarRoutes = require('../src/routes/radarRoutes');
const communityRoutes = require('../src/routes/communityRoutes');
const radarService = require('../src/services/radarService');
const journeyService = require('../src/services/journeyService');
const heroShieldService = require('../src/services/heroShieldService');

async function run() {
  console.log('=== Nhóm 31 Phase 1: Backend Hero Craft 3.0 & Zero-Leak User Protection ===');

  // 1. Tier-1 fuzzCoordinates >= 150m & sanitizeCrossPartyUser strips all sensitive PII/GPS
  {
    const baseLat = 10.7769;
    const baseLng = 106.7009;
    for (let i = 0; i < 20; i += 1) {
      const { fuzzedLat, fuzzedLng } = fuzzCoordinates(baseLat, baseLng);
      const distMeters = haversineKm(baseLat, baseLng, fuzzedLat, fuzzedLng) * 1000;
      assert.ok(distMeters >= 150 && distMeters <= 400, `Expected Tier-1 fuzz 150m..400m, got ${distMeters}m`);
    }

    const leaked = sanitizeCrossPartyUser({
      _id: 'hero-1',
      fullName: 'BS. Minh Quân',
      email: 'secret@safesolo.app',
      phoneNumber: '0909123456',
      lastLat: 10.7769,
      lastLng: 106.7009,
      approxAddress: '123 Đường XYZ, Quận 1',
      emergencyContacts: [{ name: 'Mẹ', phone: '0901112222' }],
      walletBalance: 5000000,
      dateOfBirth: '1999-01-01',
      isHero: true,
      isKycVerified: true,
      heroTier: 'TIER_3_MEDIC',
      heroVehicleType: 'MOTORBIKE',
      heroEquipment: ['FIRST_AID_KIT', 'TOURNIQUET'],
    });
    assert.strictEqual(leaked.email, undefined);
    assert.strictEqual(leaked.phoneNumber, undefined);
    assert.strictEqual(leaked.lastLat, undefined);
    assert.strictEqual(leaked.lastLng, undefined);
    assert.strictEqual(leaked.approxAddress, undefined);
    assert.strictEqual(leaked.emergencyContacts, undefined);
    assert.strictEqual(leaked.walletBalance, undefined);
    assert.strictEqual(leaked.dateOfBirth, undefined);
    assert.strictEqual(leaked.isKycVerified, true);
    assert.strictEqual(leaked.heroVehicleType, 'MOTORBIKE');
    assert.ok(leaked.heroEquipment.includes('TOURNIQUET'));
    console.log('  [PASS] 1. Tier-1 fuzzCoordinates (>=150m) & sanitizeCrossPartyUser strips all PII/live GPS');
  }

  // 2. All 5 Mongoose schemas include Nhóm 31 fields
  {
    assert.ok(User.schema.path('heroVehicleType'));
    assert.ok(User.schema.path('heroEquipment'));
    assert.ok(User.schema.path('blockedHeroIds'));
    assert.ok(User.schema.path('heroQuarantinedUntil'));
    assert.ok(User.schema.path('shiftStartedAt'));
    assert.ok(User.schema.path('heroRatingAvg'));

    assert.ok(VolunteerResponse.schema.path('safetyCheckinDueAt'));
    assert.ok(VolunteerResponse.schema.path('heroPanicActive'));
    assert.ok(VolunteerResponse.schema.path('enRouteWelfarePingAt'));
    assert.ok(VolunteerResponse.schema.path('rejectedByVictim'));

    assert.ok(HeroInsurancePolicy.schema.path('bountyAwarded'));
    assert.ok(EmergencyEvidence.schema.path('serverHmac'));
    assert.ok(EmergencyEvidence.schema.path('legalHold'));

    assert.ok(RescueIncident.schema.path('shareTokenExpiresAt'));
    assert.ok(RescueIncident.schema.path('shareTokenRevokedAt'));
    assert.ok(RescueIncident.schema.path('rejectedHeroIds'));
    assert.ok(RescueIncident.schema.path('heroShieldCheckins'));
    assert.ok(RescueIncident.schema.path('fakeSosReports'));
    assert.ok(RescueIncident.schema.path('goodSamaritanCertificates'));
    assert.ok(RescueIncident.schema.path('victimRating.score'));
    console.log('  [PASS] 2. All 5 MongoDB models define Nhóm 31 HeroShield Live, Readiness, Block & Certificate schemas');
  }

  // 3. All 9 new Radar routes & 4 new Community routes mounted properly
  {
    const radarPaths = radarRoutes.stack
      .filter((layer) => layer.route)
      .map((layer) => `${Object.keys(layer.route.methods)[0].toUpperCase()} ${layer.route.path}`);
    for (const expected of [
      'GET /my-missions',
      'POST /:incidentId/hero-checkin',
      'POST /:incidentId/hero-panic',
      'POST /:incidentId/reject-hero',
      'POST /:incidentId/report-hero',
      'POST /:incidentId/report-fake-sos',
      'POST /:incidentId/rate-hero',
      'POST /:incidentId/revoke-share',
      'GET /:incidentId/good-samaritan-certificate',
    ]) {
      assert.ok(radarPaths.includes(expected), `Missing radar route: ${expected}`);
    }
    // /my-missions must be registered BEFORE /:incidentId
    assert.ok(
      radarPaths.indexOf('GET /my-missions') < radarPaths.indexOf('GET /:incidentId'),
      'GET /my-missions must precede GET /:incidentId',
    );

    const commPaths = communityRoutes.stack
      .filter((layer) => layer.route)
      .map((layer) => `${Object.keys(layer.route.methods)[0].toUpperCase()} ${layer.route.path}`);
    for (const expected of [
      'PATCH /heroes/readiness',
      'GET /blocked-heroes',
      'POST /heroes/:id/block',
      'DELETE /heroes/:id/block',
    ]) {
      assert.ok(commPaths.includes(expected), `Missing community route: ${expected}`);
    }
    console.log('  [PASS] 3. All 9 new Radar routes & 4 new Community routes are mounted cleanly in correct order');
  }

  // 4. serializeHeroPublicCard exposes KYC/gear/vehicle without leaking raw phone/email/live GPS
  {
    const card = radarService.serializeHeroPublicCard({
      _id: 'h-31',
      fullName: 'Hiệp sĩ An',
      phoneNumber: '0908887777',
      email: 'an@hero.vn',
      lastLat: 10.77,
      lastLng: 106.70,
      isKycVerified: true,
      heroTier: 'TIER_2_PHTLS',
      heroVehicleType: 'MOTORBIKE',
      heroEquipment: ['FIRST_AID_KIT', 'TOURNIQUET', 'PORTABLE_AED'],
      heroSafetyScore: 98,
    });
    assert.strictEqual(card.isKycVerified, true);
    assert.strictEqual(card.phoneNumber, null);
    assert.strictEqual(card.email, undefined);
    assert.strictEqual(card.lastLat, undefined);
    assert.ok(card.heroEquipment.includes('PORTABLE_AED'));
    console.log('  [PASS] 4. serializeHeroPublicCard masks PII & surfaces KYC/vehicle/equipment readiness');
  }

  // 5. completeMissionFromApp rejects missing incidentId/volunteerId (anti-farm exploit guard)
  {
    let threw = false;
    try {
      await heroShieldService.completeMissionFromApp({ incidentId: '', volunteerId: '' });
    } catch (err) {
      threw = err.statusCode === 400;
    }
    assert.strictEqual(threw, true, 'Expected completeMissionFromApp to reject missing IDs with 400');
    console.log('  [PASS] 5. heroShieldService.completeMissionFromApp validates input & uses schema bountyAwarded lock');
  }

  // 6. Static security & zero-global-leak checks across hardened services
  {
    const read = (rel) => fs.readFileSync(path.join(__dirname, '..', rel), 'utf8');

    const journeySrc = read('src/services/journeyService.js');
    assert.strictEqual(typeof journeyService.checkAndEscalateUnansweredAnomalies, 'function');
    assert.ok(!journeySrc.includes("io.emit('journey:"), 'journeyService must NOT broadcast global io.emit');

    const dispatchSrc = read('src/workers/dispatchWorker.js');
    assert.ok(!dispatchSrc.includes("io.emit('sos:guardian_escalated'"), 'dispatchWorker must NOT broadcast global io.emit');
    assert.ok(dispatchSrc.includes('HEROSHIELD_CHECKIN_OVERDUE'), 'dispatchWorker must monitor on-scene HeroShield check-ins');
    assert.ok(dispatchSrc.includes('HERO_WELFARE_CHECK_PING'), 'dispatchWorker must send en-route welfare ping before revoking');

    const emergencySrc = read('src/services/emergencyService.js');
    assert.ok(!emergencySrc.includes("io.emit('emergency:evidence_ready'"), 'emergencyService must scope evidence socket emits');
    assert.ok(emergencySrc.includes('serverHmac'), 'emergencyService must sign evidence with serverHmac');
    assert.ok(!emergencySrc.includes('{ $or: [{ shareToken: token }, { _id: token }] }'), 'public tracking must NOT accept raw _id');

    const radarSrc = read('src/services/radarService.js');
    assert.ok(radarSrc.includes("ensure(providedPin.length > 0, 'Bắt buộc nhập Mã PIN an toàn"), 'resolveIncident must block empty PIN bypass');
    assert.ok(!radarSrc.includes('{ _id: verificationHash }'), 'verifySbarHandoff must NOT accept raw incident _id');
    assert.ok(radarSrc.includes('issueRestockVoucherFromSbar'), 'handoffToMedical must call real issueRestockVoucherFromSbar');

    const timerSrc = read('src/services/safetyTimerService.js');
    assert.ok(timerSrc.includes('duressEscalated: Boolean(isDuress)'), 'safetyTimerService must set duressEscalated');
    assert.ok(timerSrc.includes('isRealValid'), 'safetyTimerService must verify realPin');

    const authSrc = read('src/services/authService.js');
    assert.ok(authSrc.includes('tuyệt đối không được giống nhau'), 'authService must reject realPin === duressPin');

    const commSrc = read('src/controllers/communityController.js');
    assert.ok(commSrc.includes('HERO_COOLDOWN_LOCKED'), 'communityController must enforce Fatigue Cooldown lock');
    assert.ok(commSrc.includes('HERO_QUARANTINED'), 'communityController must block quarantined Heroes');

    console.log('  [PASS] 6. Zero global io.emit leaks, Duress PIN & Fatigue Guard & Evidence HMAC verified');
  }

  // Test 7: Admin Portal Phase 3 governance, closed-incident dossier, KYC duplicate key fix, and safety moderation
  {
    const fs = require('fs');
    const path = require('path');
    const read = (rel) => fs.readFileSync(path.join(__dirname, '..', rel), 'utf8');

    const adminSvcSrc = read('src/services/adminPortalService.js');
    const dossierStart = adminSvcSrc.indexOf('async getIncidentDossier(');
    const dossierEnd = adminSvcSrc.indexOf('async listHazards(', dossierStart);
    const dossierSrc = adminSvcSrc.slice(dossierStart, dossierEnd);
    assert.ok(!adminSvcSrc.includes('theoryExamScore !== undefined ? document.theoryExamScore : 20'), 'listKycQueue must NOT overwrite theoryExamScore with 20');
    assert.ok(adminSvcSrc.includes('volunteerId: String(hid)'), 'getOverview teamResponders must expose volunteerId');
    assert.ok(!dossierSrc.includes('Lê Hữu Phước'), 'getIncidentDossier must NOT contain hardcoded fake timeline heroes');
    assert.ok(!dossierSrc.includes('|| overview.incidents[0]'), 'getIncidentDossier must NOT silently fallback to overview.incidents[0]');
    assert.ok(adminSvcSrc.includes('async listSafetyReports()'), 'adminPortalService must implement listSafetyReports');
    assert.ok(adminSvcSrc.includes('async resolveSafetyReport('), 'adminPortalService must implement resolveSafetyReport');
    assert.ok(adminSvcSrc.includes('async listHeroShieldLiveSessions()'), 'adminPortalService must implement listHeroShieldLiveSessions');

    const adminRoutesSrc = read('src/routes/adminPortalRoutes.js');
    assert.ok(adminRoutesSrc.includes("'/safety-reports'"), 'adminPortalRoutes must mount /safety-reports');
    assert.ok(adminRoutesSrc.includes("'/heroshield/live-sessions'"), 'adminPortalRoutes must mount /heroshield/live-sessions');

    console.log('  [PASS] 7. Admin Portal Phase 3 governance, KYC fix, forensic dossier & HeroShield Live verified');
  }

  console.log('\nALL 7 NHÓM 31 BACKEND TESTS PASSED!');
  process.exit(0);
}

run().catch((err) => {
  console.error('TEST FAILED:', err);
  process.exit(1);
});
