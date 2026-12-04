const assert = require('assert');
const {
  observabilityMiddleware,
  recordHttpSample,
  getApmSnapshot,
  formatPrometheusMetrics,
  resetApmForTests,
} = require('../src/middleware/observabilityMiddleware');
const circuitBreakerService = require('../src/services/circuitBreakerService');
const {
  sanitizePayloadObject,
  checkLoginBruteForce,
  recordLoginOutcome,
  clearBruteForceKey,
  resetSecurityCountersForTests,
} = require('../src/middleware/securityHardeningMiddleware');
const SystemLog = require('../src/models/SystemLog');
const securityGovernanceService = require('../src/services/securityGovernanceService');
const strategicAiAnalyticsService = require('../src/services/strategicAiAnalyticsService');
const adminEnterpriseRoutes = require('../src/routes/adminEnterpriseRoutes');

async function runTests() {
  let passed = 0;
  async function test(name, fn) {
    try {
      await fn();
      console.log(`  [PASS] ${name}`);
      passed += 1;
    } catch (err) {
      console.error(`  [FAIL] ${name}:`, err.message);
      throw err;
    }
  }

  console.log('\n=== NHÓM 41: ARCHITECTURE, OWASP/PDPD SECURITY & STRATEGIC AI SUITE ===');

  // 41.1 Observability APM & Request Tracing
  await test('41.1a Observability middleware attaches X-Request-Id and calculates p50/p95/p99 + Prometheus text', async () => {
    resetApmForTests();
    const headers = {};
    const req = { headers: {}, method: 'GET', originalUrl: '/api/admin/incidents/507f1f77bcf86cd799439011' };
    let finishCb = null;
    const res = {
      statusCode: 200,
      setHeader: (k, v) => {
        headers[k] = v;
      },
      on: (evt, cb) => {
        if (evt === 'finish') finishCb = cb;
      },
    };
    let nextCalled = false;
    observabilityMiddleware(req, res, () => {
      nextCalled = true;
    });
    assert.strictEqual(nextCalled, true);
    assert.ok(req.requestId && headers['X-Request-Id'] === req.requestId, 'X-Request-Id must be generated');
    if (finishCb) finishCb();

    // Seed deterministic latency samples
    [10, 20, 30, 40, 50, 60, 70, 80, 90, 250].forEach((ms, i) => {
      recordHttpSample({
        method: 'GET',
        route: i === 9 ? '/api/admin/ai-strategic/overview' : '/api/admin/dashboard',
        statusCode: i === 8 ? 500 : i === 7 ? 404 : 200,
        durationMs: ms,
      });
    });

    const snap = getApmSnapshot();
    assert.ok(snap.totalRequests >= 11);
    assert.strictEqual(snap.error4xxCount, 1);
    assert.strictEqual(snap.error5xxCount, 1);
    assert.ok(snap.latencyMs.p95 >= 90, `Expected p95 >= 90, got ${snap.latencyMs.p95}`);
    assert.ok(snap.topSlowRoutes[0].endpoint.includes('/api/admin/ai-strategic/overview'));

    const prom = formatPrometheusMetrics(circuitBreakerService.getAllBreakerSnapshots());
    assert.ok(prom.includes('safesolo_http_requests_total'));
    assert.ok(prom.includes('safesolo_circuit_breaker_state{service="GMAIL_SMTP"} 0'));
  });

  // 41.1b Circuit Breaker 3-state FSM
  await test('41.1b Circuit Breaker trips to OPEN after threshold failures, short-circuits to fallback, and resets cleanly', async () => {
    circuitBreakerService.resetAllBreakersForTests();
    for (let i = 0; i < 4; i += 1) {
      const out = await circuitBreakerService.executeWithBreaker(
        'GMAIL_SMTP',
        async () => {
          throw new Error('SMTP_ECONNREFUSED');
        },
        ({ state }) => ({ fallbackUsed: true, state }),
      );
      assert.strictEqual(out.fallbackUsed, true);
    }

    let downstreamInvokedWhenOpen = false;
    const shortRes = await circuitBreakerService.executeWithBreaker(
      'GMAIL_SMTP',
      async () => {
        downstreamInvokedWhenOpen = true;
        return { ok: true };
      },
      ({ shortCircuited, state }) => ({ shortCircuited, state }),
    );
    assert.strictEqual(downstreamInvokedWhenOpen, false, 'Downstream must NOT be called while OPEN');
    assert.strictEqual(shortRes.shortCircuited, true);
    assert.strictEqual(shortRes.state, 'OPEN');

    const restored = circuitBreakerService.resetBreaker('GMAIL_SMTP');
    assert.strictEqual(restored.state, 'CLOSED');
    circuitBreakerService.resetAllBreakersForTests();
  });

  // 41.2a OWASP NoSQL Injection & Prototype Pollution Sanitizer
  await test('41.2a OWASP Sanitizer removes $, null-byte, __proto__, constructor keys and preserves legitimate data', async () => {
    resetSecurityCountersForTests();
    const raw = JSON.parse(
      '{"email":{"$ne":""},"__proto__":{"isAdmin":true},"constructor":{"pollute":1},"nested":{"$where":"sleep(5000)","user":"An","tags":["a",{"$gt":0,"ok":true}]}}',
    );
    const result = sanitizePayloadObject(raw);
    assert.ok(result.nosqlBlocked >= 3);
    assert.ok(result.protoBlocked >= 2);
    assert.strictEqual(result.sanitized.nested.user, 'An');
    assert.strictEqual(result.sanitized.nested.tags[1].ok, true);
    assert.strictEqual('$ne' in result.sanitized.email, false);
    assert.strictEqual('$where' in result.sanitized.nested, false);
    assert.strictEqual(Object.prototype.hasOwnProperty.call(result.sanitized, 'constructor'), false);
  });

  // 41.2b Adaptive Brute-Force Lockout
  await test('41.2b Adaptive Brute-Force guard locks after 5 consecutive failures and clears on success', async () => {
    resetSecurityCountersForTests();
    const ip = '10.99.88.77';
    const acct = 'admin@safesolo.vn';
    for (let i = 1; i <= 4; i += 1) {
      const r = recordLoginOutcome(ip, acct, false);
      assert.strictEqual(r.locked, false);
      assert.strictEqual(r.attemptsRemaining, 5 - i);
    }
    const fifth = recordLoginOutcome(ip, acct, false);
    assert.strictEqual(fifth.locked, true);
    assert.ok(fifth.retryAfterSeconds >= 800);

    const check = checkLoginBruteForce(ip, acct);
    assert.strictEqual(check.allowed, false);

    clearBruteForceKey(ip, acct);
    assert.strictEqual(checkLoginBruteForce(ip, acct).allowed, true);
  });

  // 41.2c SystemLog SHA-256 Hash Chain Determinism & Tamper Detection
  await test('41.2c SystemLog SHA-256 hash chain is deterministic and detects 1-character payload tampering', async () => {
    const base = {
      _id: 'log-001',
      chainSeq: 1,
      prevHash: SystemLog.GENESIS_HASH,
      actionType: 'AES_KEY_ROTATION_COMPLETED',
      description: 'Rotated 12 records',
      metadata: { targetKid: 'primary', totalRotated: 12 },
      createdAt: new Date('2026-12-04T10:00:00.000Z'),
    };
    const h1 = SystemLog.computeEntryHash(base);
    const h2 = SystemLog.computeEntryHash({ ...base, metadata: { totalRotated: 12, targetKid: 'primary' } });
    assert.strictEqual(h1, h2, 'Canonical key sorting must make hashes identical');
    assert.strictEqual(h1.length, 64);

    const hTampered = SystemLog.computeEntryHash({
      ...base,
      metadata: { targetKid: 'primary', totalRotated: 13 },
    });
    assert.notStrictEqual(h1, hTampered, '1-digit tampering must alter SHA-256 hash');
  });

  // 41.2d Live 8-Shield Defense Self-Audit = 100/100
  await test('41.2d Live 8-Shield Defense Self-Audit achieves 100/100 (8/8 PASS)', async () => {
    const report = await securityGovernanceService.runLiveDefenseSelfAudit();
    assert.strictEqual(report.totalChecks, 8);
    assert.strictEqual(report.passedCount, 8, `Failed shields: ${JSON.stringify(report.checks.filter((c) => !c.passed))}`);
    assert.strictEqual(report.score, 100);
    assert.strictEqual(report.maxScore, 100);
  });

  // 41.3a AI-7 Spatio-Temporal DBSCAN & Auto-MCI Detector
  await test('41.3a AI-7 Haversine DBSCAN detects real-time Auto-MCI (>=3 SOS within 500m) and isolates noise', async () => {
    const now = new Date();
    const incidentsOverride = [
      { _id: 'm1', incidentType: 'TRAFFIC_ACCIDENT', status: 'ACTIVE', exactLat: 10.7769, exactLng: 106.7009, approxAddress: 'Ngã tư Lê Lợi - Pasteur, Q1', createdAt: now },
      { _id: 'm2', incidentType: 'TRAFFIC_ACCIDENT', status: 'ACTIVE', exactLat: 10.7775, exactLng: 106.7014, approxAddress: 'Đường Pasteur, Q1', createdAt: now },
      { _id: 'm3', incidentType: 'TRAUMA_FALL', status: 'DISPATCHING_R1', exactLat: 10.7764, exactLng: 106.7003, approxAddress: 'Đường Lê Lợi, Q1', createdAt: now },
      { _id: 'm4', incidentType: 'TRAFFIC_ACCIDENT', status: 'ACTIVE', exactLat: 10.7771, exactLng: 106.7011, approxAddress: 'Chợ Bến Thành, Q1', createdAt: now },
      // Far outlier (~12km away)
      { _id: 'o1', incidentType: 'SOS_EMERGENCY', status: 'RESOLVED_SAFE', exactLat: 10.8505, exactLng: 106.7717, approxAddress: 'Thủ Đức', createdAt: now },
    ];

    const res = await strategicAiAnalyticsService.analyzeSpatioTemporalHotspots({ incidentsOverride });
    assert.strictEqual(res.autoMciDetected, true);
    assert.strictEqual(res.autoMciCandidates.length, 1);
    assert.strictEqual(res.autoMciCandidates[0].incidentCount, 4);
    assert.strictEqual(res.autoMciCandidates[0].dominantType, 'TRAFFIC_ACCIDENT');
    assert.strictEqual(res.noisePointsCount, 1);
  });

  // 41.3b AI-8 Rescue Coverage Blind-Spot & OpenAED Placement Optimizer
  await test('41.3b AI-8 identifies blind-spot residents (>3km from Hero / >1.5km from OpenAED) and ranks Top optimal placement', async () => {
    const usersOverride = [
      // Covered near Q1 Hero + AED
      { _id: 'u1', fullName: 'An', lastKnownLocation: { lat: 10.7769, lng: 106.7009 } },
      { _id: 'u2', fullName: 'Bình', lastKnownLocation: { lat: 10.778, lng: 106.702 } },
      // Uncovered blind-spot cluster in Thủ Đức (~9km away)
      { _id: 'u3', fullName: 'Châu', lastKnownLocation: { lat: 10.851, lng: 106.772 } },
      { _id: 'u4', fullName: 'Dũng', lastKnownLocation: { lat: 10.852, lng: 106.773 } },
      { _id: 'u5', fullName: 'Em', lastKnownLocation: { lat: 10.8505, lng: 106.7715 } },
    ];
    const heroesOverride = [
      { _id: 'h1', fullName: 'Hero Q1', lastDutyLocation: { coordinates: [106.701, 10.777] } },
    ];
    const assetsOverride = [
      { _id: 'a1', assetType: 'AED', location: { coordinates: [106.7012, 10.7768] }, addressDetails: { buildingName: 'UBND Q1' } },
    ];

    const res = await strategicAiAnalyticsService.analyzeRescueCoverageGaps({
      usersOverride,
      heroesOverride,
      assetsOverride,
    });
    assert.strictEqual(res.totals.geolocatedUsers, 5);
    assert.strictEqual(res.totals.blindSpotUsersCount, 3);
    assert.strictEqual(res.totals.heroCoveragePct, 40);
    assert.strictEqual(res.topRecommendations.length, 1);
    assert.strictEqual(res.topRecommendations[0].affectedUsersCount, 3);
    assert.ok(res.topRecommendations[0].centerLat > 10.84, 'Optimal coordinate must center on Thủ Đức cluster');
    assert.ok(res.topRecommendations[0].projectedEtaReductionMin > 10);
  });

  // 41.3c AI-9 MLOps PSI Model Drift Watchdog
  await test('41.3c AI-9 computes exact PSI (STABLE vs RETRAIN_REQUIRED) and escalates high HITL False-Positive Rate', async () => {
    const stable = strategicAiAnalyticsService.computePsi(
      [0.1, 0.15, 0.3, 0.35, 0.5, 0.7, 0.85],
      [0.12, 0.18, 0.28, 0.36, 0.52, 0.68, 0.88],
    );
    assert.strictEqual(stable.status, 'STABLE');
    assert.ok(stable.psi < 0.1, `Expected PSI < 0.1, got ${stable.psi}`);

    const drifted = strategicAiAnalyticsService.computePsi(
      [0.05, 0.08, 0.1, 0.12, 0.15, 0.18, 0.19, 0.11],
      [0.85, 0.88, 0.91, 0.92, 0.95, 0.89, 0.94, 0.96],
    );
    assert.strictEqual(drifted.status, 'RETRAIN_REQUIRED');
    assert.ok(drifted.psi >= 0.25, `Expected PSI >= 0.25, got ${drifted.psi}`);

    // HITL FP% escalation check
    const telemetryOverride = [
      { modelId: 'ML5_AMBUSH_FRAUD', predictedScore: 0.8, latencyMs: 1.5, hitlStatus: 'FALSE_POSITIVE' },
      { modelId: 'ML5_AMBUSH_FRAUD', predictedScore: 0.75, latencyMs: 1.2, hitlStatus: 'FALSE_POSITIVE' },
      { modelId: 'ML5_AMBUSH_FRAUD', predictedScore: 0.7, latencyMs: 1.3, hitlStatus: 'CONFIRMED_TRUE' },
      { modelId: 'ML5_AMBUSH_FRAUD', predictedScore: 0.82, latencyMs: 1.4, hitlStatus: 'FALSE_POSITIVE' },
    ];
    const watchdog = await strategicAiAnalyticsService.analyzeModelDriftPsi({ telemetryOverride });
    const ml5 = watchdog.models.find((m) => m.modelId === 'ML5_AMBUSH_FRAUD');
    assert.strictEqual(ml5.hitlFalsePositivePct, 75);
    assert.strictEqual(ml5.overallStatus, 'RETRAIN_REQUIRED');
  });

  // 41.4 Route mounting check (all 10 endpoints)
  await test('41.4 All 10 Nhóm 41 endpoints are mounted in adminEnterpriseRoutes', async () => {
    const routes = adminEnterpriseRoutes.stack
      .filter((layer) => layer.route)
      .map((layer) => `${Object.keys(layer.route.methods)[0].toUpperCase()} ${layer.route.path}`);

    const expected = [
      'GET /observability/apm',
      'GET /observability/metrics',
      'POST /observability/breakers/:name/action',
      'GET /security/overview',
      'POST /security/audit-chain/verify',
      'POST /security/keys/rotate',
      'GET /security/pdpd/export/:userId',
      'POST /security/pdpd/anonymize/:userId',
      'POST /security/self-audit',
      'GET /ai-strategic/overview',
    ];

    for (const ep of expected) {
      assert.ok(routes.includes(ep), `Missing mounted route: ${ep}`);
    }
  });

  console.log(`\nALL ${passed} NHÓM 41 TESTS PASSED!\n`);
  process.exit(0);
}

runTests().catch((err) => {
  console.error('\nNHÓM 41 TEST SUITE FAILED:', err);
  process.exit(1);
});
