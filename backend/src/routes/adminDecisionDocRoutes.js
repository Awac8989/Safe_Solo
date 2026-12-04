const express = require('express');
const { requireAdminRole } = require('../middleware/adminAuth');
const mlDataOpsService = require('../services/mlDataOpsService');
const decisionIntelligenceService = require('../services/decisionIntelligenceService');
const officialDocumentService = require('../services/officialDocumentService');

const router = express.Router();

const allowAllTocRoles = requireAdminRole('superadmin', 'dispatcher', 'moderator');
const allowKycRoles = requireAdminRole('superadmin', 'moderator');
const allowSuperAdminOnly = requireAdminRole('superadmin');

// ===== 1. THU THẬP, LÀM SẠCH & GÁN NHÃN HITL DỮ LIỆU HỌC MÁY (/api/admin/ml-ops/*) =====
router.get('/ml-ops/pipeline-health', allowAllTocRoles, async (req, res, next) => {
  try {
    const days = Number(req.query.days || 30);
    const data = await mlDataOpsService.getDataPipelineHealth(days);
    return res.json({ success: true, data });
  } catch (err) {
    return next(err);
  }
});

router.get('/ml-ops/records', allowAllTocRoles, async (req, res, next) => {
  try {
    const records = await mlDataOpsService.listTelemetryRecords({
      modelId: req.query.modelId,
      hitlStatus: req.query.hitlStatus,
      entityType: req.query.entityType,
      q: req.query.q,
      limit: req.query.limit,
    });
    return res.json({ success: true, count: records.length, data: records });
  } catch (err) {
    return next(err);
  }
});

router.patch('/ml-ops/records/:id/label', allowAllTocRoles, async (req, res, next) => {
  try {
    const record = await mlDataOpsService.labelTelemetryRecord(
      req.params.id,
      req.body || {},
      req.adminUser,
    );
    return res.json({ success: true, data: record });
  } catch (err) {
    return next(err);
  }
});

router.get('/ml-ops/export', allowSuperAdminOnly, async (req, res, next) => {
  try {
    const result = await mlDataOpsService.exportTrainingDataset({
      modelId: req.query.modelId || 'ALL',
      onlyVerified: req.query.onlyVerified === 'true',
      format: req.query.format || 'jsonl',
    });
    res.setHeader('Content-Type', result.mimeType);
    res.setHeader('Content-Disposition', `attachment; filename="${result.filename}"`);
    return res.send(result.content);
  } catch (err) {
    return next(err);
  }
});

// ===== 2. TRUNG TÂM PHÁN ĐOÁN HỢP NHẤT & ĐIỀU PHỐI HÀNH ĐỘNG (/api/admin/decisions/*) =====
router.get('/decisions/queue', allowAllTocRoles, async (req, res, next) => {
  try {
    const data = await decisionIntelligenceService.getUnifiedDecisionQueue({
      type: req.query.type || 'ALL',
      limit: req.query.limit || 30,
    });
    return res.json({ success: true, data });
  } catch (err) {
    return next(err);
  }
});

router.get('/decisions/history', allowAllTocRoles, async (req, res, next) => {
  try {
    const data = await decisionIntelligenceService.listDecisionHistory(req.query.limit || 50);
    return res.json({ success: true, data });
  } catch (err) {
    return next(err);
  }
});

router.post('/decisions/execute', allowAllTocRoles, async (req, res, next) => {
  try {
    const data = await decisionIntelligenceService.executeAdminDecision(
      req.body || {},
      req.adminUser,
    );
    return res.json({ success: true, data });
  } catch (err) {
    return next(err);
  }
});

// ===== 3. TRUNG TÂM QUYẾT GIẤY TỜ, KÝ SỐ HMAC-SHA256 & LƯU TRỮ (/api/admin/documents/*) =====
router.get('/documents/sources', allowAllTocRoles, async (_req, res, next) => {
  try {
    const data = await officialDocumentService.listAutoFillSources();
    return res.json({ success: true, data });
  } catch (err) {
    return next(err);
  }
});

router.get('/documents/verify-chain', allowAllTocRoles, async (_req, res, next) => {
  try {
    const data = await officialDocumentService.verifyDocumentVaultChain();
    return res.json({ success: true, data });
  } catch (err) {
    return next(err);
  }
});

router.get('/documents', allowAllTocRoles, async (req, res, next) => {
  try {
    const docs = await officialDocumentService.listOfficialDocuments({
      docType: req.query.docType,
      status: req.query.status,
      q: req.query.q,
      refEntityId: req.query.refEntityId,
      limit: req.query.limit,
    });
    return res.json({ success: true, count: docs.length, data: docs });
  } catch (err) {
    return next(err);
  }
});

router.post('/documents', allowAllTocRoles, async (req, res, next) => {
  try {
    const doc = await officialDocumentService.createOfficialDocument(
      req.body || {},
      req.adminUser,
    );
    return res.status(201).json({ success: true, data: doc });
  } catch (err) {
    return next(err);
  }
});

router.post('/documents/:id/sign', allowAllTocRoles, async (req, res, next) => {
  try {
    const doc = await officialDocumentService.signAndIssueDocument(
      req.params.id,
      req.adminUser,
      { dispatchToApp: req.body?.dispatchToApp !== false },
    );
    return res.json({ success: true, data: doc });
  } catch (err) {
    return next(err);
  }
});

router.post('/documents/:id/revoke', allowKycRoles, async (req, res, next) => {
  try {
    const doc = await officialDocumentService.revokeOfficialDocument(
      req.params.id,
      req.body?.reason,
      req.adminUser,
    );
    return res.json({ success: true, data: doc });
  } catch (err) {
    return next(err);
  }
});

module.exports = router;
