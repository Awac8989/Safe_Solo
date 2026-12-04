const express = require('express');
const RescueIncident = require('../models/RescueIncident');
const User = require('../models/User');
const KYCDocument = require('../models/KYCDocument');
const OfficialDocument = require('../models/OfficialDocument');
const { requireAdminRole } = require('../middleware/adminAuth');
const tocPolicyService = require('../services/tocPolicyService');
const tocSlaWatchdogService = require('../services/tocSlaWatchdogService');
const officialDocumentService = require('../services/officialDocumentService');
const mlDataOpsService = require('../services/mlDataOpsService');

const router = express.Router();

const allowAllTocRoles = requireAdminRole('superadmin', 'dispatcher', 'moderator');
const allowDispatchRoles = requireAdminRole('superadmin', 'dispatcher');
const allowSuperAdminOnly = requireAdminRole('superadmin');

// 1. Live Sidebar Workload Badges
router.get('/workload-badges', allowAllTocRoles, async (_req, res, next) => {
  try {
    const data = await tocSlaWatchdogService.getWorkloadBadges();
    return res.json({ success: true, data });
  } catch (err) {
    return next(err);
  }
});

// 2. Executive Command Center & Live SLA Watchdog Summary
router.get('/executive/summary', allowDispatchRoles, async (_req, res, next) => {
  try {
    const data = await tocSlaWatchdogService.getExecutiveSummary();
    return res.json({ success: true, data });
  } catch (err) {
    return next(err);
  }
});

// 3. Unified Cross-Entity Global Search (Ctrl+K Command Palette)
router.get('/global-search', allowAllTocRoles, async (req, res, next) => {
  try {
    const rawQ = String(req.query.q || '').trim();
    if (!rawQ) {
      return res.json({
        success: true,
        data: { incidents: [], users: [], heroes: [], kycDocs: [], documents: [] },
      });
    }
    const escaped = rawQ.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
    const regex = new RegExp(escaped, 'i');

    const [incidents, users, kycDocs, documents] = await Promise.all([
      RescueIncident.find({
        $or: [{ _id: regex }, { incidentType: regex }, { approxAddress: regex }, { status: regex }],
      })
        .sort({ createdAt: -1 })
        .limit(5)
        .select('_id incidentType severityLevel status approxAddress createdAt')
        .lean()
        .catch(() => []),
      User.find({
        $or: [{ fullName: regex }, { email: regex }, { phoneNumber: regex }, { safeId: regex }],
      })
        .sort({ updatedAt: -1 })
        .limit(8)
        .select('_id fullName email phoneNumber safeId role isKycVerified heroRank status')
        .lean()
        .catch(() => []),
      KYCDocument.find({
        $or: [{ fullName: regex }, { professionCategory: regex }, { credentialNumber: regex }],
      })
        .sort({ createdAt: -1 })
        .limit(5)
        .select('_id fullName professionCategory status theoryExamScore')
        .lean()
        .catch(() => []),
      OfficialDocument.find({
        $or: [{ docNumber: regex }, { title: regex }, { recipientName: regex }, { refEntityId: regex }],
      })
        .sort({ createdAt: -1 })
        .limit(6)
        .select('_id docNumber docType title recipientName status createdAt')
        .lean()
        .catch(() => []),
    ]);

    const heroes = users
      .filter((u) => u.isKycVerified || u.role === 'hero')
      .slice(0, 4)
      .map((h) => ({
        id: String(h._id),
        title: h.fullName || 'Hiệp sĩ SafeSolo',
        subtitle: `${h.heroRank || 'BRONZE'} · ${h.safeId || h.email || ''}`,
        route: '/heroes',
      }));

    return res.json({
      success: true,
      data: {
        incidents: incidents.map((i) => ({
          id: String(i._id),
          title: `[${i.severityLevel || 'SOS'}] ${i.incidentType || 'Sự cố'}`,
          subtitle: `${i.approxAddress || 'Vị trí GPS'} · ${i.status}`,
          route: '/incidents',
        })),
        users: users.slice(0, 5).map((u) => ({
          id: String(u._id),
          title: u.fullName || u.email || 'Người dùng',
          subtitle: `${u.safeId || ''} · ${u.status || 'SAFE'}`,
          route: '/users',
        })),
        heroes,
        kycDocs: kycDocs.map((k) => ({
          id: String(k._id),
          title: k.fullName || 'Ứng viên KYC',
          subtitle: `${k.professionCategory || 'KYC'} · ${k.status}`,
          route: '/kyc',
        })),
        documents: documents.map((d) => ({
          id: String(d._id),
          docNumber: d.docNumber,
          title: `${d.docNumber} — ${d.title}`,
          subtitle: `${d.recipientName || ''} · ${d.status}`,
          route: '/documents',
        })),
      },
    });
  } catch (err) {
    return next(err);
  }
});

// 4. Dynamic Policy & AI Threshold Control Center (Versioned + Safe Bounds + Diff Audit)
router.get('/policies', allowAllTocRoles, async (_req, res, next) => {
  try {
    const data = await tocPolicyService.getCurrentPolicyWithHistory();
    return res.json({ success: true, data });
  } catch (err) {
    return next(err);
  }
});

router.put('/policies', allowSuperAdminOnly, async (req, res, next) => {
  try {
    const data = await tocPolicyService.updateSystemPolicy(
      req.body?.settings || {},
      req.body?.changeReason || '',
      req.adminUser,
    );
    return res.json({ success: true, data });
  } catch (err) {
    return next(err);
  }
});

router.post('/policies/reset', allowSuperAdminOnly, async (req, res, next) => {
  try {
    const data = await tocPolicyService.resetPolicyToStandard115(req.adminUser);
    return res.json({ success: true, data });
  } catch (err) {
    return next(err);
  }
});

// 5. Bulk Operations: Bulk Sign Official Documents & Bulk HITL Telemetry Labeling
router.post('/documents/bulk-sign', allowAllTocRoles, async (req, res, next) => {
  try {
    const docIds = Array.isArray(req.body?.docIds) ? req.body.docIds.slice(0, 30) : [];
    const dispatchToApp = req.body?.dispatchToApp !== false;
    const signed = [];
    const failed = [];
    for (const id of docIds) {
      try {
        // Ký tuần tự để đảm bảo chuỗi băm prevHash -> contentHash liền mạch 100%
        // eslint-disable-next-line no-await-in-loop
        const doc = await officialDocumentService.signAndIssueDocument(id, req.adminUser, {
          dispatchToApp,
        });
        signed.push({ id: doc.id, docNumber: doc.docNumber });
      } catch (err) {
        failed.push({ id, error: err.message });
      }
    }
    return res.json({
      success: true,
      data: { signedCount: signed.length, failedCount: failed.length, signed, failed },
    });
  } catch (err) {
    return next(err);
  }
});

router.post('/ml-ops/records/bulk-label', allowAllTocRoles, async (req, res, next) => {
  try {
    const recordIds = Array.isArray(req.body?.recordIds) ? req.body.recordIds.slice(0, 100) : [];
    const hitlStatus = req.body?.hitlStatus;
    const hitlNote = req.body?.hitlNote || 'Gán nhãn HITL hàng loạt từ Trung tâm Phán đoán TOC';
    const updated = [];
    const failed = [];
    for (const id of recordIds) {
      try {
        // eslint-disable-next-line no-await-in-loop
        const rec = await mlDataOpsService.labelTelemetryRecord(
          id,
          { hitlStatus, hitlNote },
          req.adminUser,
        );
        updated.push(rec.id);
      } catch (err) {
        failed.push({ id, error: err.message });
      }
    }
    return res.json({
      success: true,
      data: { updatedCount: updated.length, failedCount: failed.length, updated, failed },
    });
  } catch (err) {
    return next(err);
  }
});

module.exports = router;
