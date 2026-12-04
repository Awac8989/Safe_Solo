const assert = require('assert');
const mlDataOps = require('../src/services/mlDataOpsService');
const officialDoc = require('../src/services/officialDocumentService');
const decisionSvc = require('../src/services/decisionIntelligenceService');
const MlTelemetryRecord = require('../src/models/MlTelemetryRecord');
const OfficialDocument = require('../src/models/OfficialDocument');
const SystemLog = require('../src/models/SystemLog');
const adminDecisionDocRoutes = require('../src/routes/adminDecisionDocRoutes');
const mlRoutes = require('../src/routes/mlRoutes');

async function runTests() {
  console.log('=== Nhóm 38: Web Admin TOC Data Ops, Unified AI Decisions & Signed Official Document Vault ===');

  // 1. PII Stripping & Data Quality Pipeline Calculation
  {
    const raw = {
      peakSvmG: 4.256789,
      stillnessRatio: 0.94,
      hrDeltaBpm: null,
      phoneNumber: '0915975717',
      nationalId: '079200012345',
      doorCode: '9988#',
      password: 'secret',
    };
    const clean = mlDataOps.stripPiiFromFeatures(raw);
    assert.strictEqual(clean.phoneNumber, undefined);
    assert.strictEqual(clean.nationalId, undefined);
    assert.strictEqual(clean.doorCode, undefined);
    assert.strictEqual(clean.password, undefined);
    assert.strictEqual(clean.peakSvmG, 4.2568);

    const quality = mlDataOps.computeDataQuality(raw, { guardsTriggered: ['OFF_WRIST_GUARD'] });
    assert.ok(quality.imputedFields.includes('hrDeltaBpm'));
    assert.ok(quality.guardsTriggered.includes('OFF_WRIST_GUARD'));
    assert.ok(quality.completenessPct < 100 && quality.completenessPct > 50);
    console.log('  [PASS] 1. Data Ops pipeline strips all PII and computes completeness + imputed fields accurately');
  }

  // 2. Telemetry Ingest, HITL Labeling & Clean Dataset Export (JSONL + CSV)
  {
    const store = [];
    const origCreate = MlTelemetryRecord.create;
    const origFind = MlTelemetryRecord.find;
    const origUpdate = MlTelemetryRecord.findByIdAndUpdate;
    const origSysCreate = SystemLog.create;
    try {
      MlTelemetryRecord.create = async (doc) => {
        const rec = { _id: `rec-${store.length + 1}`, createdAt: new Date(), ...doc };
        store.push(rec);
        return rec;
      };
      MlTelemetryRecord.find = () => ({
        sort: () => ({ limit: () => ({ lean: async () => store }) }),
      });
      MlTelemetryRecord.findByIdAndUpdate = (id, update) => ({
        lean: async () => {
          const found = store.find((r) => r._id === id);
          if (!found) return null;
          Object.assign(found, update.$set);
          return found;
        },
      });
      SystemLog.create = async () => ({});

      const res = await mlDataOps.ingestMlTelemetry(
        {
          modelId: 'ML1_FALL_5CLASS',
          sourceRuntime: 'EDGE_TFLITE_C',
          entityType: 'INCIDENT',
          entityId: 'inc-38-1',
          predictedLabel: 'SOFT_SLUMP_STROKE',
          predictedScore: 0.94,
          rawFeatureSummary: { peakSvmG: 1.8, stillnessRatio: 0.96, phone: '0909123456' },
          latencyMs: 0.42,
        },
        { skipDedupe: true },
      );
      assert.strictEqual(res.deduped, false);
      assert.strictEqual(res.record.rawFeatureSummary.phone, undefined);

      const labeled = await mlDataOps.labelTelemetryRecord(
        res.record._id,
        { hitlStatus: 'CONFIRMED_TRUE', hitlGroundTruthLabel: 'SOFT_SLUMP_STROKE', hitlNote: 'Bệnh viện xác nhận đột quỵ nhẹ' },
        { id: 'adm-1', name: 'BS. Đoàn Minh Quân', role: 'superadmin' },
      );
      assert.strictEqual(labeled.hitlStatus, 'CONFIRMED_TRUE');

      const health = await mlDataOps.getDataPipelineHealth(30);
      assert.strictEqual(health.summary.totalCollected, 1);
      assert.strictEqual(health.summary.verifiedHitlCount, 1);
      assert.strictEqual(health.summary.livePrecisionPct, 100);

      const jsonlExport = await mlDataOps.exportTrainingDataset({ modelId: 'ML1_FALL_5CLASS', format: 'jsonl' });
      assert.strictEqual(jsonlExport.count, 1);
      assert.ok(!jsonlExport.content.includes('0909123456'), 'PII must never leak into exported JSONL');

      const csvExport = await mlDataOps.exportTrainingDataset({ modelId: 'ML1_FALL_5CLASS', format: 'csv' });
      assert.ok(csvExport.content.includes('SOFT_SLUMP_STROKE'));
    } finally {
      MlTelemetryRecord.create = origCreate;
      MlTelemetryRecord.find = origFind;
      MlTelemetryRecord.findByIdAndUpdate = origUpdate;
      SystemLog.create = origSysCreate;
    }
    console.log('  [PASS] 2. Telemetry Ingest, HITL Ground-Truth Labeling, Pipeline Health & PII-Free JSONL/CSV Export verified');
  }

  // 3. Decision Intelligence Engine enforces RBAC & Hybrid Safety Floor
  {
    let rbacBlocked = false;
    try {
      await decisionSvc.executeAdminDecision(
        { caseType: 'KYC_APPROVAL', refEntityId: 'kyc-1', chosenAction: 'APPROVE_KYC_ISSUE_DECISION' },
        { id: 'disp-1', name: 'Trực ca 115', role: 'dispatcher' }, // dispatcher cannot approve KYC!
      );
    } catch (e) {
      rbacBlocked = e.statusCode === 403;
    }
    assert.strictEqual(rbacBlocked, true, 'Dispatcher must be blocked from KYC_APPROVAL');

    let safetyFloorBlocked = false;
    try {
      await decisionSvc.executeAdminDecision(
        {
          caseType: 'AMBUSH_FRAUD_REVIEW',
          refEntityId: 'inc-ambush',
          chosenAction: 'DISPATCH_TOP_ML4_HERO',
          extraParams: {
            heroCategory: 'COMMUNITY_VOLUNTEER',
            ambushRiskScore: 82,
            isBuddyPair: false,
          },
        },
        { id: 'sup-1', name: 'Super Admin', role: 'superadmin' },
      );
    } catch (e) {
      safetyFloorBlocked = e.statusCode === 403 && e.message.includes('HYBRID_SAFETY_FLOOR_BLOCKED');
    }
    assert.strictEqual(safetyFloorBlocked, true, 'Hybrid Safety Floor must block Tier B solo on Ambush >= 60 even for superadmin');
    console.log('  [PASS] 3. Decision Engine enforces RBAC per caseType & hard Hybrid Safety Floor (blocks Tier B solo on Ambush >= 60)');
  }

  // 4. Official Document Catalog (6 types), Deterministic SHA-256 Hash Chain, Tamper Detection & Public QR Verification
  {
    const docTypes = Object.keys(officialDoc.DOC_TYPE_CATALOG);
    assert.strictEqual(docTypes.length, 6);
    assert.strictEqual(officialDoc.DOC_TYPE_CATALOG.BIEN_BAN_BAN_GIAO_115.retentionYears, 10);
    assert.strictEqual(officialDoc.DOC_TYPE_CATALOG.PHIEU_CANH_BAO_Y_TE_CONG_DONG.retentionYears, 10);

    const signedAt1 = new Date('2026-12-04T09:00:00Z');
    const signedAt2 = new Date('2026-12-04T09:05:00Z');
    const h1 = officialDoc.computeDocumentHashAndSignature({
      docNumber: 'BB-115-2026-0001-AA01',
      prevHash: 'GENESIS_SAFESOLO_DOC_VAULT',
      docType: 'BIEN_BAN_BAN_GIAO_115',
      structuredPayload: { severity: 'P1_CRITICAL', bloodType: 'O-' },
      aiEvidenceSnapshot: { modelsUsed: ['ML1_FALL_5CLASS'] },
      signedBy: { adminId: 'adm-1', name: 'BS. Quân', badgeNumber: 'TOC-01', signedAt: signedAt1 },
    });
    const h2 = officialDoc.computeDocumentHashAndSignature({
      docNumber: 'QD-KYC-2026-0001-BB02',
      prevHash: h1.contentHash,
      docType: 'QUYET_DINH_PHE_DUYET_KYC',
      structuredPayload: { decisionResult: 'APPROVED', assignedTier: 'TIER_PARAMEDIC_MEDIC' },
      aiEvidenceSnapshot: null,
      signedBy: { adminId: 'mod-1', name: 'Trần An', badgeNumber: 'KYC-02', signedAt: signedAt2 },
    });

    const mockChain = [
      {
        _id: 'doc-1',
        docNumber: 'BB-115-2026-0001-AA01',
        docType: 'BIEN_BAN_BAN_GIAO_115',
        title: 'Phiếu 115',
        legalBasis: 'Luật KCB 2023',
        status: 'ISSUED_SIGNED',
        recipientName: 'Nguyễn Văn A',
        recipientMaskedPhone: '091****717',
        structuredPayload: { severity: 'P1_CRITICAL', bloodType: 'O-' },
        aiEvidenceSnapshot: { modelsUsed: ['ML1_FALL_5CLASS'] },
        prevHash: 'GENESIS_SAFESOLO_DOC_VAULT',
        contentHash: h1.contentHash,
        signatureHmac: h1.signatureHmac,
        signedBy: { adminId: 'adm-1', name: 'BS. Quân', badgeNumber: 'TOC-01', signedAt: signedAt1 },
        retentionYears: 10,
      },
      {
        _id: 'doc-2',
        docNumber: 'QD-KYC-2026-0001-BB02',
        docType: 'QUYET_DINH_PHE_DUYET_KYC',
        title: 'Quyết định KYC',
        legalBasis: 'NĐ 30/2020',
        status: 'DISPATCHED_TO_APP',
        recipientName: 'BS. Lê Minh',
        recipientMaskedPhone: '098****123',
        structuredPayload: { decisionResult: 'APPROVED', assignedTier: 'TIER_PARAMEDIC_MEDIC' },
        aiEvidenceSnapshot: null,
        prevHash: h1.contentHash,
        contentHash: h2.contentHash,
        signatureHmac: h2.signatureHmac,
        signedBy: { adminId: 'mod-1', name: 'Trần An', badgeNumber: 'KYC-02', signedAt: signedAt2 },
        retentionYears: 5,
      },
    ];

    const origFind = OfficialDocument.find;
    const origFindOne = OfficialDocument.findOne;
    try {
      OfficialDocument.find = () => ({ sort: () => ({ lean: async () => mockChain }) });
      OfficialDocument.findOne = (q) => ({
        lean: async () => mockChain.find((d) => d.docNumber === q.docNumber) || null,
      });

      // Chain valid before tampering
      const okChain = await officialDoc.verifyDocumentVaultChain();
      assert.strictEqual(okChain.valid, true);
      assert.strictEqual(okChain.totalSigned, 2);

      // Public QR verification passes with valid sig prefix & rejects wrong sig
      const pubOk = await officialDoc.verifyDocumentPublic('BB-115-2026-0001-AA01', h1.signatureHmac.slice(0, 16));
      assert.strictEqual(pubOk.valid, true);
      assert.strictEqual(pubOk.status, 'AUTHENTIC_VERIFIED');
      assert.strictEqual(pubOk.documentSummary.recipientMaskedPhone, '091****717');

      const pubBadSig = await officialDoc.verifyDocumentPublic('BB-115-2026-0001-AA01', 'deadbeef00000000');
      assert.strictEqual(pubBadSig.valid, false);
      assert.strictEqual(pubBadSig.status, 'SIGNATURE_MISMATCH');

      // Tampering 1 field in Doc #1 immediately breaks vault chain verification!
      mockChain[0].structuredPayload.bloodType = 'AB+';
      const tamperedChain = await officialDoc.verifyDocumentVaultChain();
      assert.strictEqual(tamperedChain.valid, false);
      assert.strictEqual(tamperedChain.brokenDocNumber, 'BB-115-2026-0001-AA01');
      assert.strictEqual(tamperedChain.reason, 'CONTENT_OR_HMAC_TAMPERED');

      // Revoked doc is reported REVOKED publicly even with intact hash
      mockChain[0].structuredPayload.bloodType = 'O-';
      mockChain[0].status = 'REVOKED';
      mockChain[0].revokedInfo = { revokedAt: new Date(), reason: 'Cập nhật lại thông tin' };
      const pubRevoked = await officialDoc.verifyDocumentPublic('BB-115-2026-0001-AA01', h1.signatureHmac.slice(0, 16));
      assert.strictEqual(pubRevoked.valid, false);
      assert.strictEqual(pubRevoked.status, 'REVOKED');
    } finally {
      OfficialDocument.find = origFind;
      OfficialDocument.findOne = origFindOne;
    }
    console.log('  [PASS] 4. Official Document Vault (6 types, SHA-256 Chain, HMAC-SHA256, Tamper Detection & Public QR Verify) verified');
  }

  // 5. All Nhóm 38 Express Routes Mounted Cleanly
  {
    const adminPaths = adminDecisionDocRoutes.stack.filter((l) => l.route).map((l) => l.route.path);
    for (const p of [
      '/ml-ops/pipeline-health',
      '/ml-ops/records',
      '/ml-ops/records/:id/label',
      '/ml-ops/export',
      '/decisions/queue',
      '/decisions/history',
      '/decisions/execute',
      '/documents/sources',
      '/documents/verify-chain',
      '/documents',
      '/documents/:id/sign',
      '/documents/:id/revoke',
    ]) {
      assert.ok(adminPaths.includes(p), `Missing admin route: ${p}`);
    }
    const mlPaths = mlRoutes.stack.filter((l) => l.route).map((l) => l.route.path);
    assert.ok(mlPaths.includes('/telemetry'), 'Missing POST /api/ml/telemetry');
    console.log('  [PASS] 5. All 13 Nhóm 38 Backend API routes verified');
  }

  console.log('\n🎉 ALL 5 NHÓM 38 BACKEND DATA OPS, AI DECISIONS & SIGNED DOCUMENTS TESTS PASSED!');
}

runTests()
  .then(() => process.exit(0))
  .catch((err) => {
    console.error('❌ NHÓM 38 TEST FAILED:', err);
    process.exit(1);
  });
