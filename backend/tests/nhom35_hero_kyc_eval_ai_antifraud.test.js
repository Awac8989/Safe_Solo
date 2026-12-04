/**
 * Nhóm 35 Verification — Multi-Tier Hero KYC, Role-Adaptive Exam, 360° Rewards & Anti-Collusion,
 * AI Tactical Co-Pilot + Scenario Simulator, and Zero-Trust 2-Way Anti-Fraud Defense.
 * Run: node backend/tests/nhom35_hero_kyc_eval_ai_antifraud.test.js
 */
const assert = require('assert');
const fs = require('fs');
const os = require('os');
const path = require('path');

process.env.DISABLE_EXTERNAL_LLM = 'true';

const KYCDocument = require('../src/models/KYCDocument');
const User = require('../src/models/User');
const RescueIncident = require('../src/models/RescueIncident');
const VolunteerResponse = require('../src/models/VolunteerResponse');
const HeroEvaluation = require('../src/models/HeroEvaluation');
const HeroRewardLedger = require('../src/models/HeroRewardLedger');
const MedicalProfile = require('../src/models/MedicalProfile');

const catalog = require('../src/services/heroCompetencyCatalog');
const antiFraud = require('../src/services/heroAntiFraudService');
const evalReward = require('../src/services/heroEvaluationRewardService');
const aiCopilot = require('../src/services/heroAiCopilotService');
const heroProRoutes = require('../src/routes/heroProRoutes');
const adminPortalRoutes = require('../src/routes/adminPortalRoutes');
const adminPortalService = require('../src/services/adminPortalService');
const radarService = require('../src/services/radarService');

async function run() {
  console.log('=== Nhóm 35: Backend Hero KYC 6-Track, 360° Rewards, AI Co-Pilot & Zero-Trust Anti-Fraud ===');

  // 1. 6 Profession Tracks across Tier S / A / B + Ranks + Badges + Routes mounted
  {
    const tracks = Object.values(catalog.HERO_TRACKS);
    assert.strictEqual(tracks.length, 6, 'Must define all 6 profession tracks');
    assert.ok(catalog.HERO_TRACKS.COMMUNITY_VOLUNTEER, 'Must define COMMUNITY_VOLUNTEER (Tier B)');
    assert.strictEqual(catalog.HERO_TRACKS.COMMUNITY_VOLUNTEER.tierGroup, 'TIER_B');
    assert.strictEqual(catalog.HERO_TRACKS.COMMUNITY_VOLUNTEER.probationMissions, 2);
    assert.strictEqual(catalog.HERO_TRACKS.MEDICAL_NURSE.tierGroup, 'TIER_S');
    assert.strictEqual(catalog.HERO_TRACKS.FIRE_RESCUE.tierGroup, 'TIER_S');
    assert.strictEqual(catalog.HERO_TRACKS.POLICE_SECURITY.tierGroup, 'TIER_S');
    assert.strictEqual(catalog.HERO_TRACKS.RED_CROSS_FIRST_AID.tierGroup, 'TIER_A');
    assert.strictEqual(catalog.HERO_TRACKS.WILDERNESS_EXPLORER.tierGroup, 'TIER_A');
    assert.strictEqual(catalog.HERO_RANKS.length, 6);
    assert.strictEqual(catalog.HERO_BADGES_CATALOG.length, 8);

    const routePaths = heroProRoutes.stack.filter((l) => l.route).map((l) => l.route.path);
    assert.ok(routePaths.includes('/tracks'));
    assert.ok(routePaths.includes('/kyc/challenge'));
    assert.ok(routePaths.includes('/exam/start'));
    assert.ok(routePaths.includes('/exam/submit'));
    assert.ok(routePaths.includes('/ai/briefing'));
    assert.ok(routePaths.includes('/ai/tactical-chat'));
    assert.ok(routePaths.includes('/ai/simulator/start'));
    assert.ok(routePaths.includes('/certificates/verify/:certCode'));

    const adminPaths = adminPortalRoutes.stack.filter((l) => l.route).map((l) => l.route.path);
    assert.ok(adminPaths.includes('/evaluations/:incidentId/:heroId/toc-audit'));
    assert.ok(adminPaths.includes('/rewards/escrow-queue'));
    assert.ok(adminPaths.includes('/rewards/escrow/:ledgerId/resolve'));
    assert.ok(adminPaths.includes('/heroes/:heroId/issue-certificate'));
    console.log('  [PASS] 1. 6 Profession Tracks (Tier S/A/B), 6 Ranks, 8 Badges & all routes verified');
  }

  // 2. KYC Anti-Forgery: SHA-256 photo dedup, CCCD hash uniqueness, Live Challenge TTL
  {
    const tmpImg = path.join(os.tmpdir(), `safesolo_kyc_${Date.now()}.bin`);
    fs.writeFileSync(tmpImg, Buffer.from('FAKE_DOCTOR_LICENSE_IMAGE_BYTES_V35'));
    const h1 = antiFraud.computeFileSha256(tmpImg);
    assert.strictEqual(h1.length, 64);
    fs.unlinkSync(tmpImg);

    const ch = antiFraud.createLivenessChallenge();
    assert.ok(/^SS-\d{4}$/.test(ch.code));
    assert.ok(ch.expiresAt.getTime() > Date.now());

    const origFindOne = KYCDocument.findOne;
    try {
      // Simulate duplicate CCCD hash owned by another user -> must throw 409
      KYCDocument.findOne = () => ({ lean: async () => ({ _id: 'dup-doc', userId: 'other-user' }) });
      let threwCccd = false;
      try {
        await antiFraud.screenKycSubmission({
          userId: 'user-a',
          nationalIdNumber: '079203001234',
          frontHash: h1,
        });
      } catch (e) {
        threwCccd = e.statusCode === 409 && e.code === 'DUPLICATE_NATIONAL_ID';
      }
      assert.strictEqual(threwCccd, true, 'Duplicate CCCD must be blocked with 409');

      // Simulate clean CCCD but duplicate SHA-256 credential image -> must throw 409
      let callCount = 0;
      KYCDocument.findOne = () => ({
        lean: async () => {
          callCount += 1;
          return callCount === 2 ? { _id: 'dup-img', userId: 'other-user' } : null;
        },
      });
      let threwImg = false;
      try {
        await antiFraud.screenKycSubmission({
          userId: 'user-b',
          nationalIdNumber: '079203009999',
          credentialHash: h1,
        });
      } catch (e) {
        threwImg = e.statusCode === 409 && e.code === 'DUPLICATE_KYC_IMAGE_HASH';
      }
      assert.strictEqual(threwImg, true, 'Reused image SHA-256 must be blocked with 409');
    } finally {
      KYCDocument.findOne = origFindOne;
    }
    console.log('  [PASS] 2. KYC Anti-Forgery blocks duplicate CCCD & reused SHA-256 images with 409');
  }

  // 3. AI KYC Pre-Screening deterministic safety floor
  {
    const prescreenBad = await aiCopilot.prescreenKycDocument({
      professionCategory: 'MEDICAL_NURSE',
      fullName: 'BS. Nguyễn Văn A',
      credentialNumber: 'CCHN-9988',
      hasSelfie: false,
      hasCertificateImage: false,
      expiryDate: new Date(Date.now() - 86400000),
    });
    assert.ok(prescreenBad.riskScore >= 60, `Expected high risk, got ${prescreenBad.riskScore}`);
    assert.strictEqual(prescreenBad.recommendation, 'HIGH_FRAUD_RISK');
    assert.ok(prescreenBad.tamperingSignals.includes('MISSING_LIVE_SELFIE'));
    assert.ok(prescreenBad.tamperingSignals.includes('CREDENTIAL_EXPIRED'));

    const prescreenGood = await aiCopilot.prescreenKycDocument({
      professionCategory: 'COMMUNITY_VOLUNTEER',
      fullName: 'Trần Minh TNV',
      credentialNumber: 'VOL-1234',
      hasSelfie: true,
      hasCertificateImage: false,
      expiryDate: new Date(Date.now() + 365 * 86400000),
    });
    assert.strictEqual(prescreenGood.recommendation, 'LIKELY_VALID');
    console.log('  [PASS] 3. AI KYC Pre-Screening flags missing selfie/expired cert & passes clean Tier B');
  }

  // 4. Role-Adaptive Server-Graded Exam: distinct track questions + Dual-Gate Critical Safety
  {
    const medExam = catalog.createExamSession('hero-med', 'MEDICAL_NURSE');
    const polExam = catalog.createExamSession('hero-pol', 'POLICE_SECURITY');
    const volExam = catalog.createExamSession('hero-vol', 'COMMUNITY_VOLUNTEER');

    assert.strictEqual(medExam.questions.length, 20);
    assert.strictEqual(medExam.passThreshold, 17);
    assert.strictEqual(volExam.passThreshold, 16);
    assert.ok(medExam.questions.some((x) => x.questionId.startsWith('MED-')));
    assert.ok(polExam.questions.some((x) => x.questionId.startsWith('POL-')));
    assert.ok(volExam.questions.some((x) => x.questionId.startsWith('VOL-')));

    // Fail Dual Gate: get 18/20 total, BUT miss 2 critical safety/anti-fraud questions -> MUST FAIL
    const polKeys = catalog._peekSessionAnswerKeyForTest(polExam.sessionId);
    let criticalMissed = 0;
    const sabotageAnswers = polKeys.map((k) => {
      if (k.critical && criticalMissed < 2) {
        criticalMissed += 1;
        return { questionId: k.questionId, selectedOptionId: 'WRONG_OPT' };
      }
      return { questionId: k.questionId, selectedOptionId: k.correctOptionId };
    });
    const failedGate = catalog.gradeExamSession('hero-pol', polExam.sessionId, sabotageAnswers);
    assert.strictEqual(failedGate.totalScore, 18);
    assert.strictEqual(failedGate.criticalSafetyPassed, false);
    assert.strictEqual(failedGate.isPassed, false, 'Missing >=2 critical safety questions must fail Dual Gate');

    // Pass cleanly with 20/20
    const medKeys = catalog._peekSessionAnswerKeyForTest(medExam.sessionId);
    const perfectMed = catalog.gradeExamSession(
      'hero-med',
      medExam.sessionId,
      medKeys.map((k) => ({ questionId: k.questionId, selectedOptionId: k.correctOptionId })),
    );
    assert.strictEqual(perfectMed.isPassed, true);
    assert.strictEqual(perfectMed.coreDomainScore, 12);
    assert.strictEqual(perfectMed.legalSafetyScore, 4);
    assert.strictEqual(perfectMed.antiFraudScore, 4);
    console.log('  [PASS] 4. Role-Adaptive Exam serves track-specific banks & enforces Critical Safety Dual-Gate');
  }

  // 5. Admin Tier S 4-step Checklist Gate + Tier B Auto-Probation (2 missions)
  {
    const origKycFind = KYCDocument.findById;
    const origUserUpdate = User.findByIdAndUpdate;
    const SystemLog = require('../src/models/SystemLog');
    const origSysCreate = SystemLog.create;
    try {
      SystemLog.create = async () => ({});
      let savedUserUpdate = null;
      User.findByIdAndUpdate = async (_id, upd) => {
        savedUserUpdate = upd;
        return { _id, fullName: 'Test Applicant', ...upd };
      };

      // Tier S missing checklist when enforceTierSChecklist=true -> 400
      KYCDocument.findById = async () => ({
        _id: 'kyc-s',
        userId: 'u-med',
        professionCategory: 'MEDICAL_NURSE',
        specialtyTier: 'TIER_PARAMEDIC_MEDIC',
        theoryExamScore: 19,
        faceMatchPercentage: 95,
        save: async () => {},
      });
      let checklistBlocked = false;
      try {
        await adminPortalService.updateKycStatus('kyc-s', 'APPROVE', {
          enforceTierSChecklist: true,
          adminVerificationChecklist: { idAndSelfieMatched: true, credentialVerified: false },
        });
      } catch (e) {
        checklistBlocked = e.statusCode === 400;
      }
      assert.strictEqual(checklistBlocked, true, 'Tier S approval without complete 4-item checklist must fail 400');

      // Tier B COMMUNITY_VOLUNTEER approved -> heroRank='PROBATION', probationMissionsRemaining=2
      KYCDocument.findById = async () => ({
        _id: 'kyc-b',
        userId: 'u-vol',
        professionCategory: 'COMMUNITY_VOLUNTEER',
        specialtyTier: 'TIER_COMMUNITY_VOLUNTEER',
        theoryExamScore: 17,
        faceMatchPercentage: 92,
        save: async () => {},
      });
      await adminPortalService.updateKycStatus('kyc-b', 'APPROVE', {});
      assert.strictEqual(savedUserUpdate.heroRank, 'PROBATION');
      assert.strictEqual(savedUserUpdate.probationMissionsRemaining, 2);
      assert.strictEqual(savedUserUpdate.heroTier, 'TIER_COMMUNITY_VOLUNTEER');
    } finally {
      KYCDocument.findById = origKycFind;
      User.findByIdAndUpdate = origUserUpdate;
      SystemLog.create = origSysCreate;
    }
    console.log('  [PASS] 5. Admin KYC enforces Tier S 4-step checklist & auto-assigns Probation (2 missions) to Tier B');
  }

  // 6. Scope-of-Practice & Probation Hard Filter in Dispatch
  {
    const tierBProb = {
      professionCategory: 'COMMUNITY_VOLUNTEER',
      heroTier: 'TIER_COMMUNITY_VOLUNTEER',
      heroRank: 'PROBATION',
      probationMissionsRemaining: 2,
    };
    const policeHero = {
      professionCategory: 'POLICE_SECURITY',
      heroTier: 'TIER_POLICE_SECURITY',
      heroRank: 'GOLD',
      probationMissionsRemaining: 0,
    };

    const crimeBlock = catalog.evaluateHeroDispatchEligibility(tierBProb, {
      incidentType: 'CRIME_THREAT',
      severityLevel: 'P1_CRITICAL',
      ambushRiskScore: 70,
    });
    assert.strictEqual(crimeBlock.eligible, false);
    assert.strictEqual(crimeBlock.blockReason, 'TIER_B_BLOCKED_HIGH_RISK_OR_SECURITY');

    const policeMatch = catalog.evaluateHeroDispatchEligibility(policeHero, {
      incidentType: 'CRIME_THREAT',
      severityLevel: 'P1_CRITICAL',
      ambushRiskScore: 70,
    });
    assert.strictEqual(policeMatch.eligible, true);
    assert.strictEqual(policeMatch.professionBonus, 28);

    const probShadow = catalog.evaluateHeroDispatchEligibility(tierBProb, {
      incidentType: 'GENERAL_SOS',
      severityLevel: 'P2_URGENT',
      ambushRiskScore: 15,
      hasPrimaryAssigned: true,
    });
    assert.strictEqual(probShadow.eligible, true);
    assert.strictEqual(probShadow.offeredRole, 'CO_RESPONDER_SHADOW');
    console.log('  [PASS] 6. Scope-of-Practice blocks Tier B solo on Crime/Ambush & allows CO_RESPONDER_SHADOW with Mentor');
  }

  // 7. Pre-Dispatch Ambush Risk Engine (0-100) enforces Buddy-Pair & 3-min Check-in
  {
    const origCount = RescueIncident.countDocuments;
    try {
      RescueIncident.countDocuments = async () => 2; // 2 recent cancelled SOS baiting
      const risk = await antiFraud.evaluateSosAmbushRisk(
        {
          _id: 'suspect-1',
          createdAt: new Date(Date.now() - 2 * 3600 * 1000), // 2h old burner account
          emergencyContacts: [],
          falseAlarmStrikes: 1,
        },
        {
          incidentType: 'CRIME_ASSAULT',
          forceNightWindow: true,
          watchHeartRateBpm: 62,
        },
      );
      assert.ok(risk.score >= 80, `Expected AMBUSH_SUSPECT >=80, got ${risk.score}`);
      assert.strictEqual(risk.level, 'AMBUSH_SUSPECT');
      assert.strictEqual(risk.enforceBuddyPair, true);
      assert.strictEqual(risk.blockTierBSolo, true);
      assert.strictEqual(risk.recommendedCheckinMinutes, 3);
      assert.ok(risk.signals.includes('NEW_BURNER_ACCOUNT_NO_GUARDIAN'));
      assert.ok(risk.signals.includes('RAPID_SOS_BAITING_PATTERN'));
    } finally {
      RescueIncident.countDocuments = origCount;
    }
    console.log('  [PASS] 7. Ambush Risk Engine scores burner+night+baiting >= 80 & enforces Buddy-Pair + 3m check-in');
  }

  // 8. Ephemeral Handshake QR HMAC verification & Impersonation Guard
  {
    const { qrToken } = antiFraud.generateHandshakeQrToken({
      incidentId: 'inc-88',
      volunteerId: 'hero-88',
      handshakeCode: '4921',
    });
    const ok = antiFraud.verifyHandshakeQrToken({
      qrToken,
      incidentId: 'inc-88',
      volunteerId: 'hero-88',
      handshakeCode: '4921',
    });
    assert.strictEqual(ok.valid, true);

    const forged = antiFraud.verifyHandshakeQrToken({
      qrToken,
      incidentId: 'inc-88',
      volunteerId: 'impersonator-99',
      handshakeCode: '4921',
    });
    assert.strictEqual(forged.valid, false);
    assert.strictEqual(forged.reason, 'QR_SIGNATURE_MISMATCH');
    console.log('  [PASS] 8. Ephemeral Handshake QR HMAC validates assigned hero & rejects impersonator token');
  }

  // 9. GPS Spoofing & Teleport Detection (> 180 km/h + Android isMocked)
  {
    const mockRes = antiFraud.detectGpsSpoofing(null, 10.77, 106.70, { isMocked: true });
    assert.strictEqual(mockRes.isSpoofed, true);
    assert.strictEqual(mockRes.reason, 'ANDROID_MOCK_LOCATION_FLAG');

    const nowMs = Date.now();
    const teleportRes = antiFraud.detectGpsSpoofing(
      { lat: 10.7769, lng: 106.7009, updatedAt: new Date(nowMs - 10 * 1000) },
      10.8769, // ~11 km in 10s = ~4000 km/h!
      106.7009,
      { nowMs },
    );
    assert.strictEqual(teleportRes.isSpoofed, true);
    assert.strictEqual(teleportRes.reason, 'IMPOSSIBLE_TELEPORT_VELOCITY');
    assert.ok(teleportRes.computedSpeedKmh > 180);

    const normalRes = antiFraud.detectGpsSpoofing(
      { lat: 10.7769, lng: 106.7009, updatedAt: new Date(nowMs - 30 * 1000) },
      10.7785, // ~180m in 30s = ~21 km/h
      106.7009,
      { nowMs },
    );
    assert.strictEqual(normalRes.isSpoofed, false);
    console.log('  [PASS] 9. GPS Anti-Spoof catches Mock Location & impossible teleport velocity (>180 km/h)');
  }

  // 10. Zero-Retention PII Redaction (15m post-close hides address/phone/doorCode from Hero, keeps for Admin/Victim)
  {
    const closedSample = {
      id: 'inc-closed',
      victimId: 'vic-1',
      status: 'RESOLVED_SAFE',
      resolvedAt: new Date(Date.now() - 20 * 60 * 1000).toISOString(), // 20 min ago
      exactLat: 10.7769,
      exactLng: 106.7009,
      fuzzedLat: 10.779,
      fuzzedLng: 106.703,
      approxAddress: '123 Nguyễn Huệ, Quận 1, TP.HCM',
      microLocation: { doorCode: '8899#', roomNumber: '402' },
      victim: { id: 'vic-1', fullName: 'Nguyễn Thị Nạn Nhân', phoneNumber: '0909888777' },
      medicalSnapshot: { bloodType: 'O+', allergies: ['Penicillin'], emergencyNotes: 'Secret note' },
    };
    const forHero = antiFraud.redactIncidentPiiIfExpired(closedSample, 'hero-1', { isAdmin: false });
    assert.strictEqual(forHero.piiRedacted, true);
    assert.strictEqual(forHero.exactLat, closedSample.fuzzedLat);
    assert.strictEqual(forHero.microLocation, null);
    assert.strictEqual(forHero.victim.phoneNumber, null);
    assert.strictEqual(forHero.medicalSnapshot.allergies.length, 0);

    const forAdmin = antiFraud.redactIncidentPiiIfExpired(closedSample, 'admin-1', { isAdmin: true });
    assert.strictEqual(forAdmin.piiRedacted, undefined);
    assert.strictEqual(forAdmin.microLocation.doorCode, '8899#');
    console.log('  [PASS] 10. Zero-Retention PII Redaction strips exact GPS/phone/doorCode from Hero after 15m post-close');
  }

  // 11. Post-Mission Loitering / Stalking Guard (< 150m within 24h)
  {
    const origVrCount = VolunteerResponse.countDocuments;
    const origIncFind = RescueIncident.find;
    const origUserUpd = User.findByIdAndUpdate;
    try {
      VolunteerResponse.countDocuments = async () => 0;
      RescueIncident.find = () => ({
        select: () => ({
          lean: async () => [
            {
              _id: 'inc-old',
              victimId: 'vic-old',
              exactLat: 10.7769,
              exactLng: 106.7009,
              resolvedAt: new Date(Date.now() - 2 * 3600 * 1000),
            },
          ],
        }),
      });
      let quarantinedPayload = null;
      User.findByIdAndUpdate = async (_id, upd) => {
        quarantinedPayload = upd;
      };
      const loiter = await antiFraud.checkPostMissionLoitering('hero-stalker', 10.7770, 106.7010);
      assert.strictEqual(loiter.loiteringDetected, true);
      assert.strictEqual(loiter.severity, 'CRITICAL');
      assert.ok(quarantinedPayload.$set.heroQuarantinedUntil);
    } finally {
      VolunteerResponse.countDocuments = origVrCount;
      RescueIncident.find = origIncFind;
      User.findByIdAndUpdate = origUserUpd;
    }
    console.log('  [PASS] 11. Post-Mission Loitering Guard flags <150m return within 24h & auto-quarantines hero');
  }

  // 12. AI Tactical Co-Pilot En-Route Briefing & On-Scene Q&A (Scope-of-Practice + Ambush + Allergy + CPR Alert)
  {
    const origIncFindById = RescueIncident.findById;
    const origUserFindById = User.findById;
    const origMedFindOne = MedicalProfile.findOne;
    const origVrUpd = VolunteerResponse.updateOne;
    try {
      RescueIncident.findById = () => ({
        lean: async () => ({
          _id: 'inc-ai-1',
          victimId: 'vic-ai',
          incidentType: 'BLEEDING_TRAUMA',
          severityLevel: 'P1_CRITICAL',
          ambushRisk: { score: 74, level: 'HIGH_RISK', signals: ['LATE_NIGHT_WINDOW', 'NEW_BURNER_ACCOUNT_NO_GUARDIAN'] },
          medicalSnapshot: { bloodType: 'A+', allergies: ['Penicillin'], chronicConditions: ['Rối loạn đông máu'] },
        }),
      });
      User.findById = () => ({
        lean: async () => ({
          _id: 'hero-vol-1',
          professionCategory: 'COMMUNITY_VOLUNTEER',
          heroTier: 'TIER_COMMUNITY_VOLUNTEER',
        }),
      });
      MedicalProfile.findOne = () => ({ lean: async () => null });
      VolunteerResponse.updateOne = async () => ({});

      const briefing = await aiCopilot.generateMissionBriefing('inc-ai-1', 'hero-vol-1');
      assert.ok(briefing.ambushWarningBanner && briefing.ambushWarningBanner.includes('74/100'));
      assert.ok(briefing.strictDoNotList.some((x) => x.includes('TÌNH NGUYỆN VIÊN')));
      assert.ok(briefing.strictDoNotList.some((x) => x.includes('Penicillin')));
      assert.ok(briefing.watchCueShort.includes('NGHI BẪY'));

      const chatResp = await aiCopilot.tacticalAssistantChat('inc-ai-1', 'hero-vol-1', {
        message: 'Nạn nhân chảy máu nhiều, đặt garô thế nào?',
        cprQualityScore: 52,
        tourniquetMinutes: 50,
      });
      assert.strictEqual(chatResp.proactiveAlerts.length, 2, 'Should trigger both CPR 50Hz & Tourniquet >45m proactive alerts');
      assert.strictEqual(chatResp.urgency, 'HIGH');
    } finally {
      RescueIncident.findById = origIncFindById;
      User.findById = origUserFindById;
      MedicalProfile.findOne = origMedFindOne;
      VolunteerResponse.updateOne = origVrUpd;
    }
    console.log('  [PASS] 12. AI Tactical Co-Pilot enforces Tier B Scope Guardrail, Ambush Banner, Allergy & CPR/Tourniquet alerts');
  }

  // 13. AI Scenario Simulator 3-stage drill + CME Credits
  {
    const origUserFind = User.findById;
    try {
      const mockUser = { _id: 'sim-u', cmeCredits: 5, cmeWeeklyPoints: 0, aiSimulationsCompleted: 0, save: async () => {} };
      User.findById = async () => mockUser;

      const sim = aiCopilot.startScenarioSimulation('sim-u', {
        professionCategory: 'POLICE_SECURITY',
        difficulty: 'ANTI_AMBUSH',
      });
      assert.strictEqual(sim.totalStages, 3);
      let lastRes = null;
      for (let i = 0; i < 3; i += 1) {
        lastRes = await aiCopilot.submitScenarioDecision('sim-u', {
          sessionId: sim.sessionId,
          stageIndex: i,
          choiceIndex: 1,
        });
        assert.strictEqual(lastRes.isCorrect, true);
      }
      assert.strictEqual(lastRes.isCompleted, true);
      assert.strictEqual(lastRes.averageScore, 100);
      assert.strictEqual(lastRes.cmeAwarded, 5);
      assert.strictEqual(mockUser.cmeCredits, 10);
      assert.strictEqual(mockUser.aiSimulationsCompleted, 1);
    } finally {
      User.findById = origUserFind;
    }
    console.log('  [PASS] 13. AI Scenario Simulator completes 3-stage Anti-Ambush drill & awards +5 CME Credits');
  }

  // 14. 360° Weighted Evaluation + Civic Merit Certificate HMAC Verification
  {
    const weighted = evalReward.computeWeighted360({
      victimRating: { normalizedScore: 95 },
      telemetryScore: { total: 90 },
      tocAudit: { score: 100 },
      peerEndorsement: { score: 85 },
    });
    // 0.35*95 + 0.30*90 + 0.20*100 + 0.15*85 = 33.25 + 27 + 20 + 12.75 = 93
    assert.strictEqual(weighted.finalScore360, 93);

    const origUserFind = User.findById;
    const origLedgerCreate = HeroRewardLedger.create;
    const origLedgerFindOne = HeroRewardLedger.findOne;
    try {
      let storedLedger = null;
      User.findById = () => ({
        lean: async () => ({
          _id: 'hero-cert-1',
          fullName: 'BS. Lê Văn An',
          isKycVerified: true,
          isHero: true,
          professionCategory: 'MEDICAL_NURSE',
          heroRank: 'GOLD',
          rescuesCount: 22,
          heroCompetencyAvg: 94,
          heroMeritPoints: 820,
          heroBadges: [{ code: 'GOLDEN_HANDS_CPR', title: 'Bàn tay Vàng CPR' }],
        }),
        select: () => ({ lean: async () => ({ isKycVerified: true }) }),
      });
      HeroRewardLedger.create = async (doc) => {
        storedLedger = { _id: 'led-cert-1', ...doc };
        return storedLedger;
      };
      const cert = await evalReward.issueCivicMeritCertificate('hero-cert-1', 'TOC_DIRECTOR');
      assert.ok(cert.certCode.startsWith('SS-MERIT-'));
      assert.strictEqual(cert.hmacSignature.length, 64);

      HeroRewardLedger.findOne = () => ({ lean: async () => storedLedger });
      const verified = await evalReward.verifyCivicMeritCertificate(cert.certCode);
      assert.strictEqual(verified.valid, true);
      assert.strictEqual(verified.authenticHmac, true);

      // Tamper rescuesCount -> HMAC must fail!
      storedLedger.certificate.verifiedRescuesCount = 999;
      const tampered = await evalReward.verifyCivicMeritCertificate(cert.certCode);
      assert.strictEqual(tampered.valid, false);
      assert.strictEqual(tampered.authenticHmac, false);
    } finally {
      User.findById = origUserFind;
      HeroRewardLedger.create = origLedgerCreate;
      HeroRewardLedger.findOne = origLedgerFindOne;
    }
    console.log('  [PASS] 14. 360° Weighted Formula (=93) & Civic Merit Certificate QR HMAC detects tampering');
  }

  // 15. Anti-Collusion Reward Firewall triggers ESCROW_PENDING_AUDIT on farming patterns
  {
    const origIncCount = RescueIncident.countDocuments;
    const origVrCount = VolunteerResponse.countDocuments;
    try {
      RescueIncident.countDocuments = async () => 2; // Repeat Hero-Victim pair
      VolunteerResponse.countDocuments = async () => 1;
      const now = Date.now();
      const audit = await antiFraud.auditRewardCollusion({
        incident: {
          _id: 'inc-farm',
          resolvedAt: new Date(now),
          handshake: { verified: false, breakGlassUnlocked: false },
        },
        response: {
          acceptedAt: new Date(now - 25 * 1000), // Resolved in 25 seconds!
          initialDispatchDistanceMeters: 10, // Pre-colocated <25m!
        },
        heroId: 'hero-farm',
        victimId: 'friend-farm',
      });
      assert.strictEqual(audit.requiresEscrow, true);
      assert.ok(audit.collusionRiskScore >= 80);
      assert.ok(audit.collusionFlags.includes('REPEAT_HERO_VICTIM_PAIR_30D'));
      assert.ok(audit.collusionFlags.includes('INSTANT_RESOLVE_UNDER_60S'));
      assert.ok(audit.collusionFlags.includes('PRE_COLOCATED_UNDER_25M'));
      assert.ok(audit.collusionFlags.includes('MISSING_HANDSHAKE_VERIFICATION'));
    } finally {
      RescueIncident.countDocuments = origIncCount;
      VolunteerResponse.countDocuments = origVrCount;
    }
    console.log('  [PASS] 15. Anti-Collusion Firewall flags repeat-pair + <60s resolve + pre-colocated -> ESCROW_PENDING_AUDIT');
  }

  console.log('\n🎉 ALL 15 NHÓM 35 BACKEND TESTS PASSED!');
}

run()
  .then(() => process.exit(0))
  .catch((err) => {
    console.error('❌ NHÓM 35 BACKEND TEST FAILED:', err);
    process.exit(1);
  });
