const assert = require('assert');
const mlRuntime = require('../src/ml/mlRuntime');
const mlService = require('../src/services/mlIntelligenceService');
const antiFraud = require('../src/services/heroAntiFraudService');
const RescueIncident = require('../src/models/RescueIncident');
const mlRoutes = require('../src/routes/mlRoutes');

const FORBIDDEN_END_USER_JARGON = [
  'MLP',
  'Softmax',
  'PR-AUC',
  'ROC-AUC',
  'Z-Score',
  'Isolation Forest',
  'K-Means',
  'Silhouette',
  'Random Forest',
  'Gradient Boosting',
];

async function runTests() {
  console.log('=== Nhóm 37: Full-Stack Domain ML Suite (ML-3, ML-4, ML-5 & XAI) ===');

  // 1. Registry & 6-Model Runtime Load Check
  {
    const reg = mlService.getMlRegistrySummary();
    assert.strictEqual(reg.runtimeStatus.ml3RoutineDriftLoaded, true);
    assert.strictEqual(reg.runtimeStatus.ml4DispatchEtaLoaded, true);
    assert.strictEqual(reg.runtimeStatus.ml4DispatchRankerLoaded, true);
    assert.strictEqual(reg.runtimeStatus.ml5AmbushFraudLoaded, true);
    assert.strictEqual(reg.runtimeStatus.benchmarkReportLoaded, true);
    assert.strictEqual(reg.benchmarkReport.totalModels, 6);
    assert.strictEqual(reg.benchmarkReport.edgeTfliteModels, 3);
    assert.strictEqual(reg.benchmarkReport.serverMlModels, 3);
    console.log('  [PASS] 1. All 3 Backend ML models + 6-model scientific benchmark registry loaded cleanly');
  }

  // 2. ML-3 K-Means Persona Clustering separates Office, Elderly Care, and Night Shift
  {
    const office = mlRuntime.inferPersonaCluster({
      avgWakeHour: 6.4,
      avgSleepHour: 22.3,
      nightActivityRatio: 0.10,
      dailyStepsNorm: 0.72,
      medCountPerDay: 0,
    });
    const elderly = mlRuntime.inferPersonaCluster({
      avgWakeHour: 5.5,
      avgSleepHour: 20.5,
      nightActivityRatio: 0.06,
      dailyStepsNorm: 0.25,
      medCountPerDay: 4,
    });
    const nightOwl = mlRuntime.inferPersonaCluster({
      avgWakeHour: 10.6,
      avgSleepHour: 2.2,
      nightActivityRatio: 0.78,
      dailyStepsNorm: 0.55,
      medCountPerDay: 0,
    });
    assert.strictEqual(office.code, 'OFFICE_STANDARD');
    assert.strictEqual(elderly.code, 'ELDERLY_CARE_ROUTINE');
    assert.strictEqual(nightOwl.code, 'NIGHT_OWL_SHIFT');
    console.log('  [PASS] 2. ML-3 K-Means accurately clusters Office, Elderly Care & Night-Shift personas');
  }

  // 3. ML-3 7-Day Silent Deterioration Drift & Zero-Jargon End-User Copy
  {
    const stableInsight = await mlService.predictSoloWellnessDriftForUser(
      { _id: 'u-stable', fullName: 'Nguyễn Minh An' },
      {
        featureOverrides: {
          clusterFeatures: { avgWakeHour: 6.5, avgSleepHour: 22.2, nightActivityRatio: 0.1, dailyStepsNorm: 0.75, medCountPerDay: 1 },
          driftFeatures: {
            checkinDelayTrendMin: 2,
            missedCheckins7d: 0,
            medAdherenceRate7d: 0.98,
            stepsRatioVsBaseline: 1.02,
            restingHrShiftBpm: 0,
            spo2Min7d: 98.0,
            nocturnalWakeupsAvg: 0.4,
            sleepHoursDelta: 0.2,
            ageRiskBucket: 0.2,
            chronicConditionCount: 0,
          },
        },
      },
    );
    assert.strictEqual(stableInsight.riskLevel, 'STABLE');
    assert.ok(stableInsight.riskProbability < 0.35, `Expected stable < 0.35, got ${stableInsight.riskProbability}`);

    const riskInsight = await mlService.predictSoloWellnessDriftForUser(
      { _id: 'u-elderly-drift', fullName: 'Bà Trần Thị Bình' },
      {
        featureOverrides: {
          clusterFeatures: { avgWakeHour: 5.6, avgSleepHour: 20.5, nightActivityRatio: 0.08, dailyStepsNorm: 0.22, medCountPerDay: 4 },
          driftFeatures: {
            checkinDelayTrendMin: 68,
            missedCheckins7d: 3,
            medAdherenceRate7d: 0.42,
            stepsRatioVsBaseline: 0.38,
            restingHrShiftBpm: 14,
            spo2Min7d: 92.2,
            nocturnalWakeupsAvg: 3.4,
            sleepHoursDelta: -2.2,
            ageRiskBucket: 1.0,
            chronicConditionCount: 3,
          },
        },
      },
    );
    assert.strictEqual(riskInsight.riskLevel, 'ATTENTION');
    assert.ok(riskInsight.riskProbability >= 0.70, `Expected attention >= 0.70, got ${riskInsight.riskProbability}`);
    assert.ok(riskInsight.topSignals.length >= 2);

    // Zero-Jargon Gate for End-User Mobile UI copy
    const combinedCopy = `${stableInsight.friendlyTitle} ${stableInsight.friendlyMessage} ${riskInsight.friendlyTitle} ${riskInsight.friendlyMessage}`;
    for (const term of FORBIDDEN_END_USER_JARGON) {
      assert.ok(
        !combinedCopy.toLowerCase().includes(term.toLowerCase()),
        `Forbidden jargon "${term}" leaked into end-user wellness copy!`,
      );
    }
    console.log('  [PASS] 3. ML-3 detects 7-day silent health drift with Zero-Jargon Vietnamese UX copy');
  }

  // 4. ML-4 ETA Physics: Motorbike beats Walk, Rain/Rush increases ETA
  {
    const motoDry = mlRuntime.inferDispatchEta({
      haversineKm: 2.5,
      vehicleType: 'MOTORBIKE',
      hourOfDay: 14,
      isRushHour: false,
      isRainOrFloodNearby: false,
      heroAvgSpeedKmh: 30,
    });
    const walkDry = mlRuntime.inferDispatchEta({
      haversineKm: 2.5,
      vehicleType: 'WALK',
      hourOfDay: 14,
      isRushHour: false,
      isRainOrFloodNearby: false,
      heroAvgSpeedKmh: 4.8,
    });
    const motoRainRush = mlRuntime.inferDispatchEta({
      haversineKm: 2.5,
      vehicleType: 'MOTORBIKE',
      hourOfDay: 18,
      isRushHour: true,
      isRainOrFloodNearby: true,
      heroAvgSpeedKmh: 20,
    });

    assert.ok(
      motoDry.predictedEtaMin < walkDry.predictedEtaMin,
      `Motorbike (${motoDry.predictedEtaMin}m) must be faster than Walk (${walkDry.predictedEtaMin}m)`,
    );
    assert.ok(
      motoRainRush.predictedEtaMin > motoDry.predictedEtaMin,
      `Rain+Rush (${motoRainRush.predictedEtaMin}m) must take longer than Dry off-peak (${motoDry.predictedEtaMin}m)`,
    );
    console.log(
      `  [PASS] 4. ML-4 ETA Regressor obeys physical reality (Moto dry=${motoDry.predictedEtaMin}m < Rain/Rush=${motoRainRush.predictedEtaMin}m < Walk=${walkDry.predictedEtaMin}m)`,
    );
  }

  // 5. ML-4 Hero Dispatch Ranker prefers fast, high-accept, right-track Hero over closer inactive/low-accept Hero
  {
    const ranked = mlService.rankHeroCandidatesWithMl(
      [
        {
          id: 'hero-slow-inactive',
          distanceKm: 0.9,
          heroVehicleType: 'WALK',
          acceptRate30d: 0.22,
          lastActiveMinutesAgo: 28,
          trackMatchScore: 0.35,
          missionsTodayFatigue: 4,
          trustScore: 55,
          equipmentMatchScore: 0.25,
        },
        {
          id: 'hero-fast-medic',
          distanceKm: 1.4,
          heroVehicleType: 'MOTORBIKE',
          acceptRate30d: 0.92,
          lastActiveMinutesAgo: 1,
          trackMatchScore: 0.98,
          missionsTodayFatigue: 0,
          trustScore: 95,
          equipmentMatchScore: 0.95,
        },
      ],
      { hourOfDay: 15, isRainOrFloodNearby: false },
    );
    assert.strictEqual(ranked[0].id, 'hero-fast-medic');
    assert.ok(ranked[0].mlDispatchScore > ranked[1].mlDispatchScore);
    assert.ok(ranked[0].acceptProbability > ranked[1].acceptProbability);
    assert.ok(ranked[0].predictedEtaMin < ranked[1].predictedEtaMin);
    console.log(
      `  [PASS] 5. ML-4 Ranker prioritizes ready fast medic (score=${ranked[0].mlDispatchScore}, ETA=${ranked[0].predictedEtaMin}m) over closer slow hero (score=${ranked[1].mlDispatchScore}, ETA=${ranked[1].predictedEtaMin}m)`,
    );
  }

  // 6. ML-5 Hybrid Safety Floor + XAI Attributions (Never lowers hard floor; detects subtle collusion fraud)
  {
    const origCount = RescueIncident.countDocuments;
    try {
      RescueIncident.countDocuments = async () => 0;

      // Case A: Clean daytime legitimate emergency -> stays LOW
      const clean = await antiFraud.evaluateSosAmbushRisk(
        {
          _id: 'victim-clean',
          createdAt: new Date(Date.now() - 90 * 24 * 3600 * 1000),
          emergencyContacts: [{ verificationStatus: 'VERIFIED' }, { verificationStatus: 'VERIFIED' }],
          falseAlarmStrikes: 0,
        },
        {
          incidentType: 'MEDICAL_FALL',
          forceNightWindow: false,
          isolatedAreaScore: 0.15,
          avgResolveSeconds: 1400,
        },
      );
      assert.strictEqual(clean.level, 'LOW');
      assert.strictEqual(clean.enforceBuddyPair, false);
      assert.ok(clean.mlFraudProbability < 0.35, `Clean emergency prob too high: ${clean.mlFraudProbability}`);

      // Case B: Subtle collusion & baiting ring (hard rules alone < 60, ML-5 elevates with XAI)
      const subtleFraud = await antiFraud.evaluateSosAmbushRisk(
        {
          _id: 'victim-collusion',
          createdAt: new Date(Date.now() - 10 * 24 * 3600 * 1000),
          emergencyContacts: [],
          falseAlarmStrikes: 0,
        },
        {
          incidentType: 'GENERAL_SOS',
          forceNightWindow: true,
          cancelRate30d: 0.78,
          isolatedAreaScore: 0.85,
          gpsJitterAnomaly: 0.72,
          priorColocationFlag: true,
          repeatPairCount30d: 5,
          textBaitingScore: 0.85,
          deviceSwitchCount: 4,
          avgResolveSeconds: 80,
          verifiedContactsCount: 0,
        },
      );
      assert.ok(subtleFraud.score >= 80, `Expected ML-5 elevation >= 80, got ${subtleFraud.score}`);
      assert.ok(subtleFraud.score >= subtleFraud.hardFloorScore, 'Hybrid floor must never decrease hardFloorScore');
      assert.strictEqual(subtleFraud.enforceBuddyPair, true);
      assert.ok(subtleFraud.xaiTopDrivers.length >= 2, 'Expected XAI Top-3 drivers');
      assert.ok(subtleFraud.signals.includes('ML5_EXPLAINABLE_FRAUD_ELEVATION'));

      // Case C: Hard Floor Invariant — even if ML inputs look calm, hard rules still dominate
      const hardFloorCheck = await antiFraud.evaluateSosAmbushRisk(
        {
          _id: 'victim-hard',
          createdAt: new Date(Date.now() - 2 * 3600 * 1000),
          emergencyContacts: [],
          falseAlarmStrikes: 2,
        },
        {
          incidentType: 'CRIME_THREAT',
          forceNightWindow: true,
          isMockedLocation: true,
        },
      );
      assert.ok(hardFloorCheck.score >= hardFloorCheck.hardFloorScore);
      assert.ok(hardFloorCheck.score >= 80);
    } finally {
      RescueIncident.countDocuments = origCount;
    }
    console.log('  [PASS] 6. ML-5 Hybrid Safety Floor preserves hard rules, keeps clean SOS LOW & explains fraud with Top-3 XAI drivers');
  }

  // 7. Express Router Endpoints Verification
  {
    const paths = mlRoutes.stack.filter((l) => l.route).map((l) => l.route.path);
    assert.ok(paths.includes('/registry'));
    assert.ok(paths.includes('/early-warning'));
    assert.ok(paths.includes('/users/:id/wellness-insight'));
    assert.ok(paths.includes('/predict/dispatch-rank'));
    assert.ok(paths.includes('/predict/ambush-risk'));
    console.log('  [PASS] 7. All 5 /api/ml/* Express routes verified');
  }

  console.log('\n🎉 ALL 7 NHÓM 37 BACKEND ML SUITE TESTS PASSED!');
}

runTests().catch((err) => {
  console.error('❌ NHÓM 37 BACKEND ML TEST FAILED:', err);
  process.exit(1);
});
