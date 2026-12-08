const adminPortalService = require('../services/adminPortalService');
const adminRealOpsService = require('../services/adminRealOpsService');
const analyticsService = require('../services/analyticsService');

async function getOverview(req, res, next) {
  try {
    const data = await adminPortalService.getOverview({
      demo: String(req.query?.demo || '').toLowerCase() === 'true',
    });
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function listUsers(_req, res, next) {
  try {
    const data = await adminPortalService.listUsers();
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function listIncidents(req, res, next) {
  try {
    const data = await adminPortalService.listIncidents(req.query.status || 'open');
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function resolveIncident(req, res, next) {
  try {
    const data = await adminPortalService.resolveIncident(
      req.params.id,
      req.body?.notes || '',
    );
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function listSmsLogs(req, res, next) {
  try {
    const data = await adminPortalService.listSmsLogs(req.params.id);
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function listAuditLogs(req, res, next) {
  try {
    const data = await adminPortalService.listAuditLogs(req.query);
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function listKycQueue(_req, res, next) {
  try {
    const data = await adminPortalService.listKycQueue();
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function updateKycStatus(req, res, next) {
  try {
    const data = await adminPortalService.updateKycStatus(
      req.params.id,
      req.body?.action,
      { ...(req.body || {}), adminUser: req.adminUser },
    );
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function getChannelHealth(_req, res, next) {
  try {
    const data = await adminPortalService.getChannelHealth();
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function testDispatchOmnichannel(req, res, next) {
  try {
    const data = await adminPortalService.testDispatchOmnichannel(req.body || {});
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function getRevenueSummary(_req, res, next) {
  try {
    const data = await adminPortalService.getRevenueSummary();
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function handleHitlAction(req, res, next) {
  try {
    const data = await adminPortalService.handleHitlAction(
      req.params.id,
      req.body || {},
    );
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function getHeroRadar(_req, res, next) {
  try {
    const data = await adminPortalService.getHeroRadar();
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function getSafeHavens(_req, res, next) {
  try {
    const data = await adminPortalService.getSafeHavens();
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function getThankYouNotes(_req, res, next) {
  try {
    const data = await adminPortalService.getThankYouNotes();
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function getIncidentDossier(req, res, next) {
  try {
    const data = await adminPortalService.getIncidentDossier(req.params.id);
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function listHazards(_req, res, next) {
  try {
    const data = await adminPortalService.listHazards();
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function verifyHazard(req, res, next) {
  try {
    const data = await adminPortalService.verifyHazard(req.params.id, req.body?.action);
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function createHazard(req, res, next) {
  try {
    const data = await adminPortalService.createHazard(req.body || {});
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function getMultiVictimVitals(_req, res, next) {
  try {
    const data = await adminPortalService.getMultiVictimVitals();
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function getB2BOverview(_req, res, next) {
  try {
    const data = await adminPortalService.getB2BOverview();
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function getHeroFleet(_req, res, next) {
  try {
    const data = await adminPortalService.getHeroFleet();
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function disburseHeroBounty(req, res, next) {
  try {
    const data = await adminPortalService.disburseHeroBounty(
      req.params.id,
      req.body?.amount,
      req.body?.reason,
    );
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function sendHeroDirectMessage(req, res, next) {
  try {
    const data = await adminPortalService.sendHeroDirectMessage(
      req.params.id,
      req.body?.message,
      req.body?.urgency,
    );
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function getIncidentPlayback(req, res, next) {
  try {
    const data = await adminPortalService.getIncidentPlayback(req.params.id);
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function listGeofences(_req, res, next) {
  try {
    const data = await adminPortalService.listGeofences();
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function createGeofence(req, res, next) {
  try {
    const data = await adminPortalService.createGeofence(req.body);
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function toggleGeofence(req, res, next) {
  try {
    const data = await adminPortalService.toggleGeofence(req.params.id);
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function deleteGeofence(req, res, next) {
  try {
    const data = await adminPortalService.deleteGeofence(req.params.id);
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function broadcastGeofenceAlert(req, res, next) {
  try {
    const data = await adminPortalService.broadcastGeofenceAlert(req.params.id, req.body?.message);
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function getAiIncidentBriefing(req, res, next) {
  try {
    const data = await adminPortalService.getAiIncidentBriefing(req.params.id);
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function getIncidentSbarBrief(req, res, next) {
  try {
    const aiIncidentCommanderService = require('../services/aiIncidentCommanderService');
    const data = await aiIncidentCommanderService.generateLiveSbarBrief(req.params.id, {
      audience: req.query?.audience || '115',
    });
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function executeSopAction(req, res, next) {
  try {
    const data = await adminPortalService.executeSopAction(
      req.params.id,
      req.body?.actionCode,
      req.body,
      req.adminUser || {},
    );
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function askAiIncidentCopilot(req, res, next) {
  try {
    const aiIncidentCommanderService = require('../services/aiIncidentCommanderService');
    const data = await aiIncidentCommanderService.askIncidentAiCopilot(
      req.params.id,
      req.body?.question || '',
      req.adminUser || {},
      req.body?.quickMode || '',
    );
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function listDisasterAlerts(_req, res, next) {
  try {
    const data = await adminPortalService.listDisasterAlerts();
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function createDisasterAlert(req, res, next) {
  try {
    const data = await adminPortalService.createDisasterAlert(req.body);
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function resolveDisasterAlert(req, res, next) {
  try {
    const data = await adminPortalService.resolveDisasterAlert(req.params.id);
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function getAnalyticsDashboard(req, res, next) {
  try {
    const days = parseInt(req.query.days, 10) || 30;
    const data = await analyticsService.getFullDashboard(days);
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function runClinicalSop(req, res, next) {
  try {
    const data = await adminPortalService.runClinicalSop(
      req.params.id,
      req.body || {},
    );
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function instantDispatchVictim(req, res, next) {
  try {
    const data = await adminPortalService.instantDispatchVictim(
      req.params.id,
      req.body || {},
    );
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function pingUserCheckin(req, res, next) {
  try {
    const data = await adminPortalService.pingUserCheckin(
      req.params.id,
      req.body?.reason,
    );
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function escalateUserGuardian(req, res, next) {
  try {
    const data = await adminPortalService.escalateUserGuardian(
      req.params.id,
      req.body?.reason,
    );
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function broadcastHazardTelegram(req, res, next) {
  try {
    const data = await adminPortalService.broadcastHazardTelegram(
      req.params.id,
      req.body?.message,
    );
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function settlePartnerCommission(req, res, next) {
  try {
    const data = await adminPortalService.settlePartnerCommission(req.body || {});
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function pingB2BWorker(req, res, next) {
  try {
    const data = await adminPortalService.pingB2BWorker(req.body || {});
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function listShiftHandovers(_req, res, next) {
  try {
    const data = await adminPortalService.listShiftHandovers();
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function createShiftHandover(req, res, next) {
  try {
    const data = await adminPortalService.createShiftHandover(req.adminUser, req.body || {});
    res.status(201).json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function prepareDefenseStage(req, res, next) {
  try {
    const data = await adminPortalService.prepareDefenseStage(req.body || {}, req.adminUser);
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function triggerDefenseScenario(req, res, next) {
  try {
    const data = await adminPortalService.triggerDefenseScenario(req.body || {}, req.adminUser);
    res.status(201).json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function resetUserStrikes(req, res, next) {
  try {
    const data = await adminPortalService.resetUserStrikes(req.params.id, req.adminUser);
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function getProactiveMonitor(_req, res, next) {
  try {
    const data = await adminRealOpsService.getProactiveMonitor();
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function pingJourneyCheck(req, res, next) {
  try {
    const data = await adminRealOpsService.pingJourneyCheck(req.params.id, req.adminUser || {});
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function listIncidentHistory(req, res, next) {
  try {
    const data = await adminRealOpsService.listIncidentHistory(req.query || {});
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function getIncidentCaseDetail(req, res, next) {
  try {
    const data = await adminRealOpsService.getIncidentCaseDetail(req.params.id);
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function addIncidentNote(req, res, next) {
  try {
    const data = await adminRealOpsService.addIncidentNote(
      req.params.id,
      req.body || {},
      req.adminUser || {},
    );
    res.status(201).json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function getSystemHealth(_req, res, next) {
  try {
    const data = await adminRealOpsService.getSystemHealth();
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function listAdminStaff(_req, res, next) {
  try {
    const data = await adminRealOpsService.listAdminStaff();
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function createAdminStaff(req, res, next) {
  try {
    const data = await adminRealOpsService.createAdminStaff(req.body || {}, req.adminUser || {});
    res.status(201).json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function updateAdminStaff(req, res, next) {
  try {
    const data = await adminRealOpsService.updateAdminStaff(
      req.params.id,
      req.body || {},
      req.adminUser || {},
    );
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function getUserDeepProfile(req, res, next) {
  try {
    const data = await adminRealOpsService.getUserDeepProfile(req.params.id);
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function updateUserAccountStatus(req, res, next) {
  try {
    const data = await adminRealOpsService.updateUserAccountStatus(
      req.params.id,
      req.body || {},
      req.adminUser || {},
    );
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function adminVerifyUserSafe(req, res, next) {
  try {
    const data = await adminRealOpsService.adminVerifyUserSafe(
      req.params.id,
      req.body || {},
      req.adminUser || {},
    );
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function adminEscalateCheckinSos(req, res, next) {
  try {
    const data = await adminRealOpsService.adminEscalateCheckinSos(
      req.params.id,
      req.body || {},
      req.adminUser || {},
    );
    res.status(201).json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function dispatchHeroesToIncident(req, res, next) {
  try {
    const data = await adminPortalService.dispatchHeroesToIncident(req.params.id, {
      ...(req.body || {}),
      adminUser: req.adminUser || {},
    });
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function expandIncidentRing(req, res, next) {
  try {
    const data = await adminPortalService.dispatchHeroesToIncident(req.params.id, {
      ...(req.body || {}),
      expandToRing2: true,
      adminUser: req.adminUser || {},
    });
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function reassignHeroForIncident(req, res, next) {
  try {
    const data = await adminPortalService.reassignHeroForIncident(req.params.id, {
      ...(req.body || {}),
      adminUser: req.adminUser || {},
    });
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function escalateIncidentTo115(req, res, next) {
  try {
    const data = await adminPortalService.escalateIncidentTo115(req.params.id, {
      ...(req.body || {}),
      adminUser: req.adminUser || {},
    });
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function updateHeroGovernance(req, res, next) {
  try {
    const data = await adminPortalService.updateHeroGovernance(
      req.params.id,
      req.body || {},
      req.adminUser || {},
    );
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function listSafetyReports(_req, res, next) {
  try {
    const data = await adminPortalService.listSafetyReports();
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function resolveSafetyReport(req, res, next) {
  try {
    const data = await adminPortalService.resolveSafetyReport(
      req.params.id,
      req.body || {},
      req.adminUser || {},
    );
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function listHeroShieldLiveSessions(_req, res, next) {
  try {
    const data = await adminPortalService.listHeroShieldLiveSessions();
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

// Nhóm 35: Thẩm định Lâm sàng TOC 20%, Kiểm toán Thưởng Chống Cày Điểm (Escrow) & Cấp Bằng khen QR HMAC
async function submitTocClinicalAudit(req, res, next) {
  try {
    const heroEvaluationRewardService = require('../services/heroEvaluationRewardService');
    const data = await heroEvaluationRewardService.submitTocClinicalAudit({
      incidentId: req.params.incidentId,
      heroId: req.params.heroId,
      adminId: req.adminUser?.id || req.adminUser?.username || 'TOC_ADMIN',
      grade: req.body?.grade,
      score: req.body?.score,
      notes: req.body?.notes,
    });
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function listEscrowRewardQueue(_req, res, next) {
  try {
    const heroEvaluationRewardService = require('../services/heroEvaluationRewardService');
    const data = await heroEvaluationRewardService.listEscrowAuditQueue();
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function resolveEscrowReward(req, res, next) {
  try {
    const heroEvaluationRewardService = require('../services/heroEvaluationRewardService');
    const data = await heroEvaluationRewardService.resolveEscrowAudit(
      req.params.ledgerId,
      req.body?.action,
      req.adminUser?.id || req.adminUser?.username || 'TOC_ADMIN',
      req.body?.note || '',
    );
    res.json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

async function issueHeroCivicCertificate(req, res, next) {
  try {
    const heroEvaluationRewardService = require('../services/heroEvaluationRewardService');
    const data = await heroEvaluationRewardService.issueCivicMeritCertificate(
      req.params.heroId,
      req.adminUser?.fullName || req.adminUser?.username || 'SAFESOLO_TOC',
    );
    res.status(201).json({ success: true, data });
  } catch (error) {
    next(error);
  }
}

module.exports = {
  getOverview,
  listUsers,
  listIncidents,
  resolveIncident,
  handleHitlAction,
  runClinicalSop,
  listSmsLogs,
  listAuditLogs,
  listKycQueue,
  updateKycStatus,
  getChannelHealth,
  testDispatchOmnichannel,
  getRevenueSummary,
  settlePartnerCommission,
  pingB2BWorker,
  getHeroRadar,
  getSafeHavens,
  getThankYouNotes,
  getIncidentDossier,
  listHazards,
  verifyHazard,
  createHazard,
  getMultiVictimVitals,
  instantDispatchVictim,
  pingUserCheckin,
  escalateUserGuardian,
  broadcastHazardTelegram,
  getB2BOverview,
  getHeroFleet,
  disburseHeroBounty,
  sendHeroDirectMessage,
  getIncidentPlayback,
  listGeofences,
  createGeofence,
  toggleGeofence,
  deleteGeofence,
  broadcastGeofenceAlert,
  getAiIncidentBriefing,
  getIncidentSbarBrief,
  executeSopAction,
  askAiIncidentCopilot,
  listDisasterAlerts,
  createDisasterAlert,
  resolveDisasterAlert,
  getAnalyticsDashboard,
  listShiftHandovers,
  createShiftHandover,
  prepareDefenseStage,
  triggerDefenseScenario,
  resetUserStrikes,
  getProactiveMonitor,
  pingJourneyCheck,
  listIncidentHistory,
  getIncidentCaseDetail,
  addIncidentNote,
  getSystemHealth,
  listAdminStaff,
  createAdminStaff,
  updateAdminStaff,
  getUserDeepProfile,
  updateUserAccountStatus,
  adminVerifyUserSafe,
  adminEscalateCheckinSos,
  dispatchHeroesToIncident,
  expandIncidentRing,
  reassignHeroForIncident,
  escalateIncidentTo115,
  updateHeroGovernance,
  listSafetyReports,
  resolveSafetyReport,
  listHeroShieldLiveSessions,
  submitTocClinicalAudit,
  listEscrowRewardQueue,
  resolveEscrowReward,
  issueHeroCivicCertificate,
};
