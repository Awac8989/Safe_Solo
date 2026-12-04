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
const communicationHubService = require('../services/communicationHubService');
const emailService = require('../services/emailService');
const telegramBotService = require('../services/telegramBotService');
const telegramAuthSessionService = require('../services/telegramAuthSessionService');
const { getApmSnapshot, formatPrometheusMetrics } = require('../middleware/observabilityMiddleware');
const circuitBreakerService = require('../services/circuitBreakerService');
const securityGovernanceService = require('../services/securityGovernanceService');
const strategicAiAnalyticsService = require('../services/strategicAiAnalyticsService');
const SystemLog = require('../models/SystemLog');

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

// ===== Nhóm 40: Trung tâm Điều phối Truyền thông Gmail & Telegram Bot Nghiệp vụ =====

// 9. Nhật ký Truyền tin & Tỷ lệ ACK (CommunicationLog)
router.get('/comms/logs', allowAllTocRoles, async (req, res, next) => {
  try {
    const data = await communicationHubService.listCommunicationLogs({
      channel: req.query.channel || 'ALL',
      status: req.query.status || 'ALL',
      recipientRole: req.query.recipientRole || 'ALL',
      incidentId: req.query.incidentId || '',
      limit: Number(req.query.limit || 60),
    });
    return res.json({ success: true, data });
  } catch (err) {
    return next(err);
  }
});

// 10. Thử gửi lại 1 chạm bản ghi Gmail/Telegram bị lỗi
router.post('/comms/logs/:id/retry', allowDispatchRoles, async (req, res, next) => {
  try {
    const data = await communicationHubService.retryCommunicationLog(req.params.id);
    return res.json({ success: true, data });
  } catch (err) {
    return next(err);
  }
});

// 11. Sinh Deep-Link 1-chạm liên kết Telegram Chỉ huy TOC cho Cán bộ đang đăng nhập
router.post('/comms/telegram/bind-link', allowAllTocRoles, async (req, res, next) => {
  try {
    const u = req.adminUser || {};
    const bindInfo = communicationHubService.createTelegramBindToken({
      targetType: 'TOC_ADMIN',
      targetId: u.id || u.email || 'admin_01',
      name: u.name || 'Cán bộ TOC',
      email: u.email || 'admin@safesolo.vn',
      role: u.role || 'dispatcher',
      roleTitle: u.roleTitle || 'Điều phối viên TOC',
      badgeNumber: u.badgeNumber || 'TOC-LIVE',
    });
    return res.json({ success: true, data: bindInfo });
  } catch (err) {
    return next(err);
  }
});

// 12. Danh sách & Thu hồi quyền Telegram Chỉ huy TOC
router.get('/comms/telegram/bindings', allowAllTocRoles, async (_req, res, next) => {
  try {
    const bindings = await communicationHubService.listActiveTocBindings();
    return res.json({
      success: true,
      data: bindings.map((b) => ({
        id: String(b._id || b.telegramChatId),
        adminId: b.adminId,
        name: b.name,
        email: b.email,
        role: b.role,
        badgeNumber: b.badgeNumber,
        telegramChatId: b.telegramChatId,
        telegramUsername: b.telegramUsername || '',
        notifyP1Sos: b.notifyP1Sos !== false,
        notifySlaBreaches: b.notifySlaBreaches !== false,
        notifyHeroPanic: b.notifyHeroPanic !== false,
        linkedAt: b.linkedAt,
      })),
    });
  } catch (err) {
    return next(err);
  }
});

router.delete('/comms/telegram/bindings/:id', allowSuperAdminOnly, async (req, res, next) => {
  try {
    const revoked = await communicationHubService.revokeTocBinding(req.params.id);
    return res.json({ success: true, data: { revoked } });
  } catch (err) {
    return next(err);
  }
});

// 13. Gửi Báo cáo Ban Điều hành & SLA Ca trực qua Gmail ngay
router.post('/comms/gmail/send-sla-digest', allowDispatchRoles, async (req, res, next) => {
  try {
    const summary = await tocSlaWatchdogService.getExecutiveSummary();
    const targetEmail = String(req.body?.to || process.env.GMAIL_USER || '').trim();
    const result = await emailService.sendTocShiftDigestEmail({
      to: targetEmail,
      executiveSummary: summary,
      requestedBy: `${req.adminUser?.name || 'TOC'} (${req.adminUser?.badgeNumber || 'TOC'})`,
    });
    return res.json({ success: true, data: { result, readinessScore: summary.readinessScore } });
  } catch (err) {
    return next(err);
  }
});

// 14. Kiểm thử 5 Kịch bản Nghiệp vụ Chuẩn 115 qua Gmail & Telegram
router.post('/comms/test-scenario', allowDispatchRoles, async (req, res, next) => {
  try {
    const scenario = String(req.body?.scenario || 'SOS_MEDICAL_115').toUpperCase();
    const targetEmail = String(req.body?.targetEmail || process.env.GMAIL_USER || 'test@safesolo.test').trim();
    const targetTelegramChatId = String(req.body?.targetTelegramChatId || '').trim();
    const incidentId = `TEST-${Date.now().toString().slice(-6)}`;

    let gmailResult = null;
    let telegramResult = null;

    if (scenario === 'DURESS_COVERT') {
      gmailResult = await emailService.sendSosEmergencyAlertEmail({
        to: targetEmail,
        victimName: 'Nguyễn Minh An (Kiểm thử Duress)',
        victimEmail: 'victim-blocked@safesolo.test',
        lat: 10.7769,
        lng: 106.7009,
        approxAddress: 'Quận 1, TP. Hồ Chí Minh',
        triggerSource: 'DURESS_PIN',
        covert: true,
        incidentId,
        medicalProfile: { bloodType: 'O+', bloodTypeVerified: true, allergies: 'Penicillin' },
      });
      telegramResult = await telegramBotService.broadcastSosAlert({
        incidentId,
        victimName: 'Nguyễn Minh An (Kiểm thử Duress)',
        location: { lat: 10.7769, lng: 106.7009 },
        covert: true,
        incidentType: 'DURESS_SILENT_SOS',
        severityLevel: 'P0_SILENT',
        guardianChatIds: targetTelegramChatId ? [targetTelegramChatId] : [],
      });
    } else if (scenario === 'HOSPITAL_SBAR_115') {
      gmailResult = await emailService.sendHospital115SbarPreAlertEmail({
        to: targetEmail,
        incidentId,
        hospitalName: 'Bệnh viện Chợ Rẫy (Khoa Cấp cứu 115)',
        victimName: 'Trần Văn Bình (Kiểm thử SBAR)',
        victimAge: 68,
        address: 'Quận 5, TP. Hồ Chí Minh',
        lat: 10.7578,
        lng: 106.6596,
        vitals: { heartRate: 132, spo2: 89 },
        medical: {
          bloodType: 'A+',
          bloodTypeVerified: true,
          allergies: 'Penicillin',
          conditions: 'Rung nhĩ, Tăng huyết áp',
          medications: 'Warfarin 5mg/ngày',
          implantedDevices: 'Máy tạo nhịp tim',
        },
        drugContraindications: [
          'BỆNH NHÂN ĐANG DÙNG THUỐC CHỐNG ĐÔNG (Warfarin): Kiểm tra INR trước tiêu sợi huyết!',
          'DỊ ỨNG PENICILLIN: Tránh nhóm Beta-lactam.',
        ],
        docNumber: `BB-115-TEST-${incidentId.slice(-4)}`,
        dispatcherName: req.adminUser?.name || 'TOC Admin',
      });
    } else if (scenario === 'OFFICIAL_DOC') {
      gmailResult = await emailService.sendOfficialDocumentIssuedEmail({
        to: targetEmail,
        document: {
          docNumber: `QD-KYC-TEST-${incidentId.slice(-4)}`,
          docType: 'QUYET_DINH_PHE_DUYET_KYC',
          title: 'Quyết định Phê duyệt Hiệp sĩ Y tế Ngoại viện (Kiểm thử)',
          recipientName: 'Hiệp sĩ Kiểm thử SafeSolo',
          legalBasis: 'Nghị định 30/2020/NĐ-CP & Điều 87 Luật KCB 2023',
          contentHash: '9a8b7c6d5e4f3a2b1c0d9e8f7a6b5c4d',
          signedBy: { name: req.adminUser?.name || 'Tổng Chỉ Huy TOC', badgeNumber: req.adminUser?.badgeNumber || 'TOC-01' },
        },
      });
    } else if (scenario === 'SLA_DIGEST') {
      const summary = await tocSlaWatchdogService.getExecutiveSummary();
      gmailResult = await emailService.sendTocShiftDigestEmail({
        to: targetEmail,
        executiveSummary: summary,
        requestedBy: req.adminUser?.name || 'TOC Admin',
      });
      telegramResult = await telegramBotService.sendSlaBreachTocAlert({
        incidentId,
        category: 'TEST_SLA_WATCHDOG',
        title: 'Kiểm thử Cảnh báo SLA Watchdog gửi Telegram Chỉ huy TOC',
        elapsedLabel: '65s / 60s',
      });
    } else {
      gmailResult = await emailService.sendSosEmergencyAlertEmail({
        to: targetEmail,
        victimName: 'Lê Thị Hoa (Kiểm thử SOS 115)',
        lat: 10.7769,
        lng: 106.7009,
        approxAddress: 'Quận 1, TP. Hồ Chí Minh',
        triggerSource: 'WATCH_FALL_4PHASE',
        heartRate: 128,
        spo2: 91,
        battery: 64,
        incidentId,
        nearestHospital: 'Bệnh viện Chợ Rẫy TP.HCM',
        medicalProfile: {
          bloodType: 'O-',
          bloodTypeVerified: true,
          severeAllergies: 'Penicillin, Hải sản',
          hasEpiPen: true,
          conditions: 'Hen suyễn',
          medications: 'Ventolin xịt',
        },
      });
      telegramResult = await telegramBotService.broadcastSosAlert({
        incidentId,
        victimName: 'Lê Thị Hoa (Kiểm thử SOS 115)',
        location: { lat: 10.7769, lng: 106.7009 },
        medicalNotes: 'Nhóm máu O- (Đã xét nghiệm) · Dị ứng Penicillin · Có EpiPen',
        incidentType: 'WATCH_FALL_4PHASE',
        guardianChatIds: targetTelegramChatId ? [targetTelegramChatId] : [],
      });
    }

    return res.json({
      success: true,
      data: {
        scenario,
        incidentId,
        gmailResult,
        telegramResult,
        executedAt: new Date().toISOString(),
      },
    });
  } catch (err) {
    return next(err);
  }
});

// ============================================================================
// NHÓM 41: ARCHITECTURE OBSERVABILITY, OWASP/AES/PDPD SECURITY & STRATEGIC AI
// ============================================================================

// 41A.1 Live APM Telemetry (p50/p95/p99, Error Rate, Event Loop, Slow Routes) + 3 Circuit Breakers
router.get('/observability/apm', allowDispatchRoles, async (_req, res, next) => {
  try {
    return res.json({
      success: true,
      data: {
        apm: getApmSnapshot(),
        breakers: circuitBreakerService.getAllBreakerSnapshots(),
      },
    });
  } catch (err) {
    return next(err);
  }
});

// 41A.2 Prometheus Exposition Format Metrics (SuperAdmin)
router.get('/observability/metrics', allowSuperAdminOnly, async (_req, res, next) => {
  try {
    const text = formatPrometheusMetrics(circuitBreakerService.getAllBreakerSnapshots());
    res.setHeader('Content-Type', 'text/plain; version=0.0.4; charset=utf-8');
    return res.send(text);
  } catch (err) {
    return next(err);
  }
});

// 41A.3 Live Circuit Breaker Trip / Reset Controls (Chaos Engineering Demo for Defense)
router.post('/observability/breakers/:name/action', allowSuperAdminOnly, async (req, res, next) => {
  try {
    const name = String(req.params.name || '').trim().toUpperCase();
    const action = String(req.body?.action || '').trim().toLowerCase();
    const reason = String(req.body?.reason || '').trim();

    if (!['trip', 'reset'].includes(action)) {
      return res.status(400).json({
        success: false,
        error: 'Hành động không hợp lệ. Chỉ hỗ trợ "trip" hoặc "reset".',
      });
    }

    const updated =
      action === 'trip'
        ? circuitBreakerService.tripBreakerManually(
            name,
            reason || `Giả lập ngắt mạch chịu lỗi bởi ${req.adminUser?.name || 'SuperAdmin'}`,
          )
        : circuitBreakerService.resetBreaker(name);

    await SystemLog.create({
      actionType: action === 'trip' ? 'CIRCUIT_BREAKER_TRIPPED' : 'CIRCUIT_BREAKER_RESET',
      description: `${action === 'trip' ? 'Ngắt mạch thủ công' : 'Khôi phục mạch'} ${name} (${updated.state})`,
      requestId: req.requestId || null,
      metadata: {
        breaker: name,
        action,
        state: updated.state,
        actorId: req.adminUser?.id || 'toc-admin',
        actorName: req.adminUser?.name || 'SuperAdmin TOC',
      },
    }).catch(() => {});

    return res.json({
      success: true,
      data: {
        breaker: updated,
        breakers: circuitBreakerService.getAllBreakerSnapshots(),
      },
    });
  } catch (err) {
    return next(err);
  }
});

// 41B.1 Security Governance Overview (AES-256-GCM Coverage, Hash Chain, OWASP Threat Counters, PDPD Subjects)
router.get('/security/overview', allowSuperAdminOnly, async (_req, res, next) => {
  try {
    const data = await securityGovernanceService.getSecurityOverview();
    return res.json({ success: true, data });
  } catch (err) {
    return next(err);
  }
});

// 41B.2 Verify Tamper-Evident SHA-256 SystemLog Hash Chain
router.post('/security/audit-chain/verify', allowSuperAdminOnly, async (req, res, next) => {
  try {
    const limit = Number(req.body?.limit || 300);
    const data = await securityGovernanceService.verifySystemAuditChain(limit);
    return res.json({ success: true, data });
  } catch (err) {
    return next(err);
  }
});

// 41B.3 Zero-Downtime AES-256-GCM Key Rotation
router.post('/security/keys/rotate', allowSuperAdminOnly, async (req, res, next) => {
  try {
    const forceRefreshIv = Boolean(req.body?.forceRefreshIv);
    const data = await securityGovernanceService.runZeroDowntimeKeyRotation(req.adminUser, {
      forceRefreshIv,
    });
    return res.json({ success: true, data });
  } catch (err) {
    return next(err);
  }
});

// 41B.4 Vietnam PDPD (Nghị định 13/2023/NĐ-CP Art. 9) Personal Data Portability Export
router.get('/security/pdpd/export/:userId', allowSuperAdminOnly, async (req, res, next) => {
  try {
    const data = await securityGovernanceService.exportUserPersonalDataPackage(
      req.params.userId,
      req.adminUser,
    );
    return res.json({ success: true, data });
  } catch (err) {
    return next(err);
  }
});

// 41B.5 Vietnam PDPD (Nghị định 13/2023/NĐ-CP Art. 16) Right to Erasure / Crypto-Shredding
router.post('/security/pdpd/anonymize/:userId', allowSuperAdminOnly, async (req, res, next) => {
  try {
    const reason = String(req.body?.reason || '').trim();
    const data = await securityGovernanceService.anonymizeUserPiiCryptoShred(
      req.params.userId,
      reason,
      req.adminUser,
    );
    return res.json({ success: true, data });
  } catch (err) {
    return next(err);
  }
});

// 41B.6 Live 8-Shield Defense Self-Audit (0–100 Score)
router.post('/security/self-audit', allowSuperAdminOnly, async (_req, res, next) => {
  try {
    const data = await securityGovernanceService.runLiveDefenseSelfAudit();
    return res.json({ success: true, data });
  } catch (err) {
    return next(err);
  }
});

// 41C.1 Strategic AI Overview (AI-7 DBSCAN Auto-MCI & Hotspots, AI-8 Coverage Blind-Spots, AI-9 PSI Drift)
router.get('/ai-strategic/overview', allowDispatchRoles, async (_req, res, next) => {
  try {
    const data = await strategicAiAnalyticsService.getStrategicAiOverview();
    return res.json({ success: true, data });
  } catch (err) {
    return next(err);
  }
});

// ============================================================================
// NHÓM 42: TELEGRAM SUPER-BOT 3.0 — THỐNG KÊ HỆ SINH THÁI & PHÁT BROADCAST
// ============================================================================

// 42D.1 Thống kê người dùng/Hiệp sĩ/TOC đã kết nối Telegram & phiên QR
router.get('/comms/telegram/stats', allowDispatchRoles, async (_req, res, next) => {
  try {
    const mongoose = require('mongoose');
    let linkedUsersCount = 0;
    let linkedHeroesCount = 0;
    let totalUsersCount = 0;

    if (mongoose.connection.readyState === 1) {
      [totalUsersCount, linkedUsersCount, linkedHeroesCount] = await Promise.all([
        User.countDocuments({ isActive: { $ne: false }, role: { $ne: 'admin' } }),
        User.countDocuments({ isActive: { $ne: false }, telegramChatId: { $regex: /^-?\d+$/ } }),
        User.countDocuments({
          isActive: { $ne: false },
          isKycVerified: true,
          telegramChatId: { $regex: /^-?\d+$/ },
        }),
      ]);
    }
    const tocBindings = await communicationHubService.listActiveTocBindings();
    const sessionStats = telegramAuthSessionService.getTelegramSessionStats();

    return res.json({
      success: true,
      data: {
        botUsername: telegramBotService.botUsername || sessionStats.botUsername,
        botUrl: `https://t.me/${telegramBotService.botUsername || sessionStats.botUsername}`,
        pollingActive: Boolean(telegramBotService.pollingActive),
        isConfigured: Boolean(telegramBotService.isConfigured),
        linkedUsersCount,
        linkedHeroesCount,
        linkedTocCount: tocBindings.filter((b) => b.isActive).length,
        totalUsersCount,
        sessionStats,
        generatedAt: new Date().toISOString(),
      },
    });
  } catch (err) {
    return next(err);
  }
});

// 42D.2 Phát thông báo cộng đồng / khẩn cấp Broadcast qua Telegram theo nhóm vai trò
router.post('/comms/telegram/broadcast', allowSuperAdminOnly, async (req, res, next) => {
  try {
    const targetGroup = String(req.body?.targetGroup || 'ALL_USERS').toUpperCase();
    const title = String(req.body?.title || '').trim();
    const message = String(req.body?.message || '').trim();

    if (!title || !message) {
      return res.status(400).json({
        success: false,
        error: 'Vui lòng nhập đầy đủ Tiêu đề và Nội dung thông báo Broadcast.',
      });
    }

    const result = await telegramBotService.broadcastAdminAnnouncement({
      targetGroup,
      title,
      message,
      adminUser: req.adminUser,
    });

    await SystemLog.create({
      actionType: 'TELEGRAM_BROADCAST_SENT',
      description: `Phát thông báo Telegram Broadcast tới nhóm ${targetGroup} (${result.deliveredCount}/${result.targetCount} thành công)`,
      requestId: req.requestId || null,
      metadata: {
        targetGroup,
        title,
        targetCount: result.targetCount,
        deliveredCount: result.deliveredCount,
        actorId: req.adminUser?.id || 'toc-admin',
        actorName: req.adminUser?.name || 'SuperAdmin TOC',
      },
    }).catch(() => {});

    return res.json({ success: true, data: result });
  } catch (err) {
    return next(err);
  }
});

module.exports = router;
