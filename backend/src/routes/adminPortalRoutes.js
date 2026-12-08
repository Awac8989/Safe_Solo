const express = require('express');

const controller = require('../controllers/adminPortalController');
const adminAuthController = require('../controllers/adminAuthController');
const { requireAdminAuth, requireAdminRole } = require('../middleware/adminAuth');

const router = express.Router();

// Công xác thực ca trực TOC (cấp JWT thật & xoay vòng refresh token)
router.post('/auth/login', adminAuthController.loginAdmin);
router.post('/auth/refresh', adminAuthController.refreshAdminToken);

// Bắt buộc JWT Admin TOC hợp lệ cho toàn bộ API quản trị bên dưới
router.use(requireAdminAuth);

router.get('/auth/me', adminAuthController.getAdminMe);
router.post('/auth/verify-unlock', adminAuthController.verifyAdminUnlock);

// Nhóm tác chiến chung cho mọi vai trò TOC đã đăng nhập (superadmin, dispatcher, moderator)
const allowAllTocRoles = requireAdminRole('superadmin', 'dispatcher', 'moderator');
// Nhóm điều phối khẩn cấp & sinh tồn (superadmin, dispatcher)
const allowDispatchRoles = requireAdminRole('superadmin', 'dispatcher');
// Nhóm thẩm định pháp lý & KYC (superadmin, moderator)
const allowKycRoles = requireAdminRole('superadmin', 'moderator');
// Nhóm quản trị hạ tầng, tài chính B2B & phân tích cấp cao (chỉ superadmin)
const allowSuperAdminOnly = requireAdminRole('superadmin');

router.get('/overview', allowAllTocRoles, controller.getOverview);
router.get('/users', allowAllTocRoles, controller.listUsers);
router.get('/incidents', allowAllTocRoles, controller.listIncidents);
router.patch('/incidents/:id/resolve', allowDispatchRoles, controller.resolveIncident);
router.post('/incidents/:id/hitl-action', allowDispatchRoles, controller.handleHitlAction);
router.post('/incidents/:id/run-clinical-sop', allowDispatchRoles, controller.runClinicalSop);
router.get('/incidents/:id/sms-logs', allowAllTocRoles, controller.listSmsLogs);
router.get('/audit', allowAllTocRoles, controller.listAuditLogs);
router.get('/kyc', allowKycRoles, controller.listKycQueue);
router.patch('/kyc/:id', allowKycRoles, controller.updateKycStatus);
router.get('/channels', allowDispatchRoles, controller.getChannelHealth);
router.post('/channels/test-dispatch', allowDispatchRoles, controller.testDispatchOmnichannel);
router.get('/revenue', allowSuperAdminOnly, controller.getRevenueSummary);
router.post('/revenue/settle-partner', allowSuperAdminOnly, controller.settlePartnerCommission);
router.get('/heroes/radar', allowAllTocRoles, controller.getHeroRadar);
router.get('/safe-havens', allowAllTocRoles, controller.getSafeHavens);
router.get('/thank-you-notes', allowAllTocRoles, controller.getThankYouNotes);
router.get('/incidents/:id/dossier', allowAllTocRoles, controller.getIncidentDossier);
router.get('/hazards', allowAllTocRoles, controller.listHazards);
router.patch('/hazards/:id/verify', allowAllTocRoles, controller.verifyHazard);
router.post('/hazards', allowAllTocRoles, controller.createHazard);
router.post('/hazards/:id/broadcast-telegram', allowDispatchRoles, controller.broadcastHazardTelegram);
router.get('/vitals/active', allowDispatchRoles, controller.getMultiVictimVitals);
router.post('/vitals/:id/instant-dispatch', allowDispatchRoles, controller.instantDispatchVictim);
router.post('/users/:id/ping-checkin', allowDispatchRoles, controller.pingUserCheckin);
router.post('/users/:id/escalate-guardian', allowDispatchRoles, controller.escalateUserGuardian);
router.post('/users/:id/reset-strikes', allowDispatchRoles, controller.resetUserStrikes);
router.get('/b2b/overview', allowSuperAdminOnly, controller.getB2BOverview);
router.post('/b2b/ping-worker', allowSuperAdminOnly, controller.pingB2BWorker);
router.get('/heroes/fleet', allowAllTocRoles, controller.getHeroFleet);
router.post('/heroes/:id/bounty', allowDispatchRoles, controller.disburseHeroBounty);
router.post('/heroes/:id/message', allowDispatchRoles, controller.sendHeroDirectMessage);

// P1: Incident Timeline Playback (Flight Recorder)
router.get('/incidents/:id/playback', allowAllTocRoles, controller.getIncidentPlayback);

// P2: Dynamic Danger Geofences
router.get('/geofences', allowAllTocRoles, controller.listGeofences);
router.post('/geofences', allowDispatchRoles, controller.createGeofence);
router.patch('/geofences/:id/toggle', allowDispatchRoles, controller.toggleGeofence);
router.delete('/geofences/:id', allowDispatchRoles, controller.deleteGeofence);
router.post('/geofences/:id/broadcast', allowDispatchRoles, controller.broadcastGeofenceAlert);

// P3: AI SOP, Incident Briefing, 1-Tap SBAR Brief & Interactive AI Incident Commander (Nhóm 40 & Nhóm 63)
router.get('/incidents/:id/ai-briefing', allowAllTocRoles, controller.getAiIncidentBriefing);
router.get('/incidents/:id/sbar-brief', allowAllTocRoles, controller.getIncidentSbarBrief);
router.post('/incidents/:id/sop-action', allowDispatchRoles, controller.executeSopAction);
router.post('/incidents/:id/ai-copilot/ask', allowDispatchRoles, controller.askAiIncidentCopilot);

// Admin Disaster Alerts (Flooding, Landslides, Extreme Danger Broadcasts)
router.get('/disaster-alerts', allowAllTocRoles, controller.listDisasterAlerts);
router.post('/disaster-alerts', allowDispatchRoles, controller.createDisasterAlert);
router.patch('/disaster-alerts/:id/resolve', allowDispatchRoles, controller.resolveDisasterAlert);
router.put('/disaster-alerts/:id/resolve', allowDispatchRoles, controller.resolveDisasterAlert);

// Analytics Dashboard
router.get('/analytics', allowSuperAdminOnly, controller.getAnalyticsDashboard);

// TOC Shift Handover SHA-256 Chain
router.get('/shift-handovers', allowAllTocRoles, controller.listShiftHandovers);
router.post('/shift-handovers', allowDispatchRoles, controller.createShiftHandover);

// Defense Stage Preparation & Live Committee Scenarios
router.post('/defense-demo/prepare', allowDispatchRoles, controller.prepareDefenseStage);
router.post('/defense-demo/scenario', allowDispatchRoles, controller.triggerDefenseScenario);

// Nhóm 26: Vận hành thực tế TOC (Giám sát chủ động, Kho sự cố & Ghi chú ca trực, Hạ tầng Azure & Nhân sự TOC, Hồ sơ User chuyên sâu)
router.get('/proactive-monitor', allowDispatchRoles, controller.getProactiveMonitor);
router.post('/journeys/:id/ping', allowDispatchRoles, controller.pingJourneyCheck);

router.get('/incidents/history', allowAllTocRoles, controller.listIncidentHistory);
router.get('/incidents/:id/notes', allowAllTocRoles, controller.getIncidentCaseDetail);
router.post('/incidents/:id/notes', allowDispatchRoles, controller.addIncidentNote);

router.get('/system/health', allowSuperAdminOnly, controller.getSystemHealth);
router.get('/staff', allowSuperAdminOnly, controller.listAdminStaff);
router.post('/staff', allowSuperAdminOnly, controller.createAdminStaff);
router.patch('/staff/:id', allowSuperAdminOnly, controller.updateAdminStaff);

router.get('/users/:id/profile', allowAllTocRoles, controller.getUserDeepProfile);
router.patch('/users/:id/status', allowDispatchRoles, controller.updateUserAccountStatus);
router.post('/users/:id/verify-safe', allowDispatchRoles, controller.adminVerifyUserSafe);
router.post('/users/:id/escalate-sos', allowDispatchRoles, controller.adminEscalateCheckinSos);

// Nhóm 29: Điều phối Hiệp sĩ thực chiến từ TOC & Quản trị riêng quyền Hiệp sĩ
router.post('/incidents/:id/dispatch-hero', allowDispatchRoles, controller.dispatchHeroesToIncident);
router.post('/incidents/:id/expand-ring', allowDispatchRoles, controller.expandIncidentRing);
router.post('/incidents/:id/reassign-hero', allowDispatchRoles, controller.reassignHeroForIncident);
router.post('/incidents/:id/escalate-115', allowDispatchRoles, controller.escalateIncidentTo115);
router.patch('/heroes/:id/governance', allowDispatchRoles, controller.updateHeroGovernance);

// Nhóm 31: Kiểm duyệt An toàn Hiệp sĩ/Nạn nhân & Giám sát HeroShield Live
router.get('/safety-reports', allowAllTocRoles, controller.listSafetyReports);
router.post('/safety-reports/:id/resolve', allowKycRoles, controller.resolveSafetyReport);
router.get('/heroshield/live-sessions', allowAllTocRoles, controller.listHeroShieldLiveSessions);

// Nhóm 35: Thẩm định Lâm sàng 360° TOC, Kiểm toán Thưởng Escrow & Cấp Bằng khen QR HMAC
router.post('/evaluations/:incidentId/:heroId/toc-audit', allowKycRoles, controller.submitTocClinicalAudit);
router.get('/rewards/escrow-queue', allowAllTocRoles, controller.listEscrowRewardQueue);
router.post('/rewards/escrow/:ledgerId/resolve', allowKycRoles, controller.resolveEscrowReward);
router.post('/heroes/:heroId/issue-certificate', allowKycRoles, controller.issueHeroCivicCertificate);

// Nhóm 38: Kho Dữ liệu ML & HITL, Trung tâm Phán đoán AI & Kho Văn bản Ký số Pháp lý
const adminDecisionDocRoutes = require('./adminDecisionDocRoutes');
router.use('/', adminDecisionDocRoutes);

// Nhóm 39: Enterprise Command OS (SLA Watchdog, Executive, Policy Động, Global Search, Bulk Ops)
const adminEnterpriseRoutes = require('./adminEnterpriseRoutes');
router.use('/', adminEnterpriseRoutes);

module.exports = router;
