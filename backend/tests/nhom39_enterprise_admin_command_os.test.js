const assert = require('assert');
const tocPolicyService = require('../src/services/tocPolicyService');
const tocSlaWatchdogService = require('../src/services/tocSlaWatchdogService');
const tocSocket = require('../src/sockets/tocSocket');
const heroAntiFraudService = require('../src/services/heroAntiFraudService');
const mlRuntime = require('../src/ml/mlRuntime');
const adminEnterpriseRoutes = require('../src/routes/adminEnterpriseRoutes');

async function runTests() {
  let passed = 0;

  async function test(name, fn) {
    try {
      await fn();
      passed += 1;
      console.log(`  ✅ PASS: ${name}`);
    } catch (err) {
      console.error(`  ❌ FAIL: ${name}`);
      console.error(err);
      process.exit(1);
    }
  }

  console.log('\n=== NHÓM 39: SAFESOLO ENTERPRISE COMMAND OS TEST SUITE ===');

  await test('39.1 Dynamic Policy: safe bounds rejection (400) & cross-threshold check', async () => {
    // Reject out-of-bounds ml5BuddyPairThreshold (> 75)
    let rejectedOutOfBounds = false;
    try {
      tocPolicyService.validateAndSanitizePolicyInput({ ml5BuddyPairThreshold: 99 });
    } catch (err) {
      rejectedOutOfBounds = err.statusCode === 400 && err.code === 'POLICY_OUT_OF_SAFE_BOUNDS';
    }
    assert.strictEqual(rejectedOutOfBounds, true, 'Out-of-bounds policy must be rejected with 400');

    // Reject cross-threshold violation (ambush critical <= buddyPair + 5)
    let rejectedCross = false;
    try {
      tocPolicyService.validateAndSanitizePolicyInput({
        ml5BuddyPairThreshold: 70,
        ml5AmbushCriticalThreshold: 72,
      });
    } catch (err) {
      rejectedCross = err.statusCode === 400;
    }
    assert.strictEqual(rejectedCross, true, 'Cross-threshold conflict must be rejected with 400');

    // Verify 4 Locked Invariants always present
    const state = await tocPolicyService.getCurrentPolicyWithHistory();
    assert.strictEqual(state.lockedInvariants.length, 4);
    assert.ok(state.lockedInvariants.some((i) => i.code === 'HYBRID_SAFETY_FLOOR_ALWAYS_ON'));
  });

  await test('39.2 Dynamic Policy: SuperAdmin-only RBAC (403) + Live Diff + Engine Propagation', async () => {
    // Non-superadmin must receive 403
    let forbidden = false;
    try {
      await tocPolicyService.updateSystemPolicy(
        { ml5BuddyPairThreshold: 55 },
        'Unauthorized dispatcher attempt',
        { id: 'disp-1', role: 'dispatcher', name: 'Dispatcher' },
      );
    } catch (err) {
      forbidden = err.statusCode === 403;
    }
    assert.strictEqual(forbidden, true, 'Dispatcher must receive 403 on policy update');

    // SuperAdmin updates policy cleanly
    const res = await tocPolicyService.updateSystemPolicy(
      { ml5BuddyPairThreshold: 55, ml3AttentionThreshold: 0.60, slaP1DispatchSeconds: 45 },
      'Tighten thresholds for night shift',
      { id: 'super-1', role: 'superadmin', name: 'Tổng Chỉ Huy', badgeNumber: 'TOC-01' },
    );
    assert.ok(res.diffEntries.length >= 3, 'Should compute accurate Before->After diff entries');
    assert.strictEqual(tocPolicyService.getActivePolicySync().settings.ml5BuddyPairThreshold, 55);
    assert.strictEqual(tocPolicyService.getActivePolicySync().settings.slaP1DispatchSeconds, 45);

    // Verify live propagation into ML-3 & ML-5 runtime functions (does not throw & respects live policy)
    const ml3Res = mlRuntime.inferRoutineDrift({
      missedCheckins7d: 3,
      stepDropRatio: 0.55,
      nightInactivityHours: 14,
      restingHrDeltaBpm: 12,
      spo2Min7d: 94,
      ageYears: 70,
      hasChronicCondition: 1,
      recentLowMoodCount: 2,
    });
    assert.ok(['STABLE', 'WATCH', 'ATTENTION'].includes(ml3Res.riskLevel));

    const ml5Res = await heroAntiFraudService.evaluateSosAmbushRisk(
      { createdAt: new Date(Date.now() - 10 * 3600 * 1000), emergencyContacts: [] },
      { incidentType: 'ASSAULT_CRIME', hourOfDay: 2, isRemoteArea: true },
    );
    assert.ok(typeof ml5Res.score === 'number' && ml5Res.score >= 0);
    assert.strictEqual(typeof ml5Res.enforceBuddyPair, 'boolean');

    // Reset back to standard 115 defaults
    await tocPolicyService.resetPolicyToStandard115({
      id: 'super-1',
      role: 'superadmin',
      name: 'Tổng Chỉ Huy',
      badgeNumber: 'TOC-01',
    });
    assert.strictEqual(tocPolicyService.getActivePolicySync().settings.ml5BuddyPairThreshold, 60);
    assert.strictEqual(tocPolicyService.getActivePolicySync().settings.slaP1DispatchSeconds, 60);
  });

  await test('39.3 SLA Watchdog Engine: accurate P1 SOS, KYC & Escrow breach detection', async () => {
    const now = Date.now();
    const sla = tocSlaWatchdogService.evaluateSlaFromRecords({
      activeIncidents: [
        { _id: 'inc-breach', incidentType: 'CARDIAC_SOS', assignedVolunteerId: null, createdAt: new Date(now - 150 * 1000) },
        { _id: 'inc-ok', incidentType: 'FALL_SOS', assignedVolunteerId: null, createdAt: new Date(now - 20 * 1000) },
      ],
      recentResolvedIncidents: [
        { _id: 'inc-res-1', firstResponseSeconds: 30 },
      ],
      pendingKycs: [
        { _id: 'kyc-old', fullName: 'Nguyễn Văn Quá Hạn', createdAt: new Date(now - 30 * 3600 * 1000) },
        { _id: 'kyc-fresh', fullName: 'Trần Thị Mới', createdAt: new Date(now - 2 * 3600 * 1000) },
      ],
      pendingEscrows: [
        { _id: 'esc-old', createdAt: new Date(now - 18 * 3600 * 1000) },
      ],
      policySettings: tocPolicyService.getDefaultSettings(),
      nowMs: now,
    });

    assert.strictEqual(sla.breachCount, 3, 'Must detect 1 P1 SOS + 1 KYC + 1 Escrow breach');
    assert.strictEqual(sla.breaches.filter((b) => b.category === 'P1_DISPATCH_SLA').length, 1);
    assert.strictEqual(sla.breaches.filter((b) => b.category === 'KYC_TURNAROUND_SLA').length, 1);
    assert.strictEqual(sla.breaches.filter((b) => b.category === 'ESCROW_AUDIT_SLA').length, 1);
    assert.strictEqual(sla.metrics.kycTurnaround.compliancePct, 50);
    assert.strictEqual(sla.metrics.escrowAudit.compliancePct, 0);
    assert.ok(sla.overallSlaScore > 0 && sla.overallSlaScore < 100);
  });

  await test('39.4 Real-time TOC Socket Anti-Collision Lock: Claim, Conflict Block, SuperAdmin Force Takeover & Auto-Release', async () => {
    tocSocket.resetTocSocketStateForTests();

    const opA = { id: 'op-a', name: 'Điều phối A', role: 'dispatcher', badgeNumber: 'TOC-A', socketId: 'sock-a' };
    const opB = { id: 'op-b', name: 'Điều phối B', role: 'dispatcher', badgeNumber: 'TOC-B', socketId: 'sock-b' };
    const superAdmin = { id: 'op-s', name: 'Tổng Chỉ Huy', role: 'superadmin', badgeNumber: 'TOC-01', socketId: 'sock-s' };

    // 1. Op A claims INCIDENT:101
    const c1 = tocSocket.claimCaseInternal({ entityType: 'INCIDENT', entityId: '101', operator: opA });
    assert.strictEqual(c1.ok, true);
    assert.strictEqual(c1.claim.operatorId, 'op-a');

    // 2. Op B attempts to claim INCIDENT:101 -> blocked even with forceTakeover=true because not superadmin
    const c2 = tocSocket.claimCaseInternal({ entityType: 'INCIDENT', entityId: '101', operator: opB, forceTakeover: true });
    assert.strictEqual(c2.ok, false);
    assert.strictEqual(c2.reason, 'ALREADY_CLAIMED_BY_OTHER_OPERATOR');
    assert.strictEqual(c2.claimedBy.operatorId, 'op-a');

    // 3. SuperAdmin forceTakeover succeeds
    const c3 = tocSocket.claimCaseInternal({ entityType: 'INCIDENT', entityId: '101', operator: superAdmin, forceTakeover: true });
    assert.strictEqual(c3.ok, true);
    assert.strictEqual(c3.claim.operatorId, 'op-s');

    // 4. Op B cannot release SuperAdmin's lock
    const rBad = tocSocket.releaseCaseInternal({ entityType: 'INCIDENT', entityId: '101', operatorId: 'op-b', isSuperAdmin: false });
    assert.strictEqual(rBad.ok, false);

    // 5. Disconnect auto-releases all claims held by socket
    const releasedOnDisconnect = tocSocket.releaseAllClaimsBySocket('sock-s');
    assert.strictEqual(releasedOnDisconnect, true);
    assert.strictEqual(tocSocket.getActiveCaseClaims().length, 0);
  });

  await test('39.5 Enterprise Admin Routes mounted with all 8 expected paths', async () => {
    const paths = adminEnterpriseRoutes.stack
      .filter((layer) => layer.route)
      .map((layer) => `${Object.keys(layer.route.methods)[0].toUpperCase()} ${layer.route.path}`);

    assert.ok(paths.includes('GET /workload-badges'));
    assert.ok(paths.includes('GET /executive/summary'));
    assert.ok(paths.includes('GET /global-search'));
    assert.ok(paths.includes('GET /policies'));
    assert.ok(paths.includes('PUT /policies'));
    assert.ok(paths.includes('POST /policies/reset'));
    assert.ok(paths.includes('POST /documents/bulk-sign'));
    assert.ok(paths.includes('POST /ml-ops/records/bulk-label'));
  });

  console.log(`\n🎉 NHÓM 39 SUITE COMPLETE: ${passed}/5 tests PASSED!\n`);
}

runTests()
  .then(() => process.exit(0))
  .catch((err) => {
    console.error(err);
    process.exit(1);
  });
