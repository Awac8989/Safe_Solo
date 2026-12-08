const express = require('express');

const {
  registerUser,
  checkin,
  updateTimer,
  updateLocation,
  updatePreferences,
  setSleepMode,
  listUsers,
  getUserById,
  getAlertPolicy,
  updateAlertPolicyByUser,
  listUserInteractions,
  createUserInteraction,
  getHealthReport,
  listGuardians,
  createGuardian,
  deleteGuardian,
  getMedicalProfile,
  updateMedicalProfile,
  getAutomationSettings,
  updateAutomationSettings,
  getSecuritySettings,
  updateSecuritySettings,
  verifySecurityPin,
  sendPinRecoveryOtp,
  recoverSecurityPin,
  listDeviceSignals,
  createDeviceSignal,
  registerPushToken,
  deletePushToken,
  sendFamilyPing,
  respondFamilyPing,
  listCheckInMoments,
  listUserNotifications,
  getSafetyReadiness,
  applyPersonaPreset,
  completeSosDrill,
  getFavoriteRoutes,
  saveFavoriteRoutes,
  getWeeklyDigest,
  sendWeeklyDigestTelegram,
  getUserMedications,
  saveUserMedications,
  markUserMedicationTaken,
  getDailySteps,
  upsertDailySteps,
  getCheckinPresets,
  updateCheckinSchedule,
} = require('../controllers/userController');
const {
  listEmergencies,
  resolveEmergencyLog,
  listAlertTimeline,
  listEmergencySmsLogs,
} = require('../controllers/adminController');
const authRoutes = require('./authRoutes');
const chatRoutes = require('./chatRoutes');
const radarRoutes = require('./radarRoutes');
const feedRoutes = require('./feedRoutes');
const emergencyRoutes = require('./emergencyRoutes');
const guardianRoutes = require('./guardianRoutes');
const medicalRoutes = require('./medicalRoutes');
const communityRoutes = require('./communityRoutes');
const kycRoutes = require('./kycRoutes');
const locationRoutes = require('./locationRoutes');
const watchRoutes = require('./watchRoutes');
const journeyRoutes = require('./journeyRoutes');
const safePointRoutes = require('./safePointRoutes');
const safeTagRoutes = require('./safeTagRoutes');
const bloodRelayRoutes = require('./bloodRelayRoutes');
const heroShieldRoutes = require('./heroShieldRoutes');
const hospitalRoutes = require('./hospitalRoutes');
const floodRoutes = require('./floodRoutes');
const mciRoutes = require('./mciRoutes');
const dataIntegrityRoutes = require('./dataIntegrityRoutes');
const ambulancePreAlertRoutes = require('./ambulancePreAlertRoutes');
const momentRoutes = require('./momentRoutes');
const vaultRoutes = require('./vaultRoutes');
const safetyTimerRoutes = require('./safetyTimerRoutes');
const soloCareAiRoutes = require('./soloCareAiRoutes');
const friendRoutes = require('./friendRoutes');
const heroProRoutes = require('./heroProRoutes');
const mlRoutes = require('./mlRoutes');
const socialRoutes = require('./socialRoutes');
const vitalityRoutes = require('./vitalityRoutes');
const callRoutes = require('./callRoutes');
const publicCommsRoutes = require('./publicCommsRoutes');
const officialDocumentService = require('../services/officialDocumentService');
const { requireAdminAuth, requireAdminRole } = require('../middleware/adminAuth');

const apiRouter = express.Router();

// Prisma Routes
apiRouter.use('/auth', authRoutes);
apiRouter.use('/chat', chatRoutes);
apiRouter.use('/radar', radarRoutes);
apiRouter.use('/feed', feedRoutes);
apiRouter.use('/emergencies', emergencyRoutes);
apiRouter.use('/guardians', guardianRoutes);
apiRouter.use('/medical', medicalRoutes);
apiRouter.use('/community', communityRoutes);
apiRouter.use('/kyc', kycRoutes);
apiRouter.use('/location', locationRoutes);
apiRouter.use('/watch', watchRoutes);
apiRouter.use('/journeys', journeyRoutes);
apiRouter.use('/safepoints', safePointRoutes);
apiRouter.use('/safetags', safeTagRoutes);
apiRouter.use('/blood-relay', bloodRelayRoutes);
apiRouter.use('/heroshield', heroShieldRoutes);
apiRouter.use('/hospitals', hospitalRoutes);
apiRouter.use('/flood', floodRoutes);
apiRouter.use('/mci', mciRoutes);
apiRouter.use('/system/integrity', dataIntegrityRoutes);
apiRouter.use('/prealert', ambulancePreAlertRoutes);
apiRouter.use('/moments', momentRoutes);
apiRouter.use('/vault', vaultRoutes);
apiRouter.use('/safety-timers', safetyTimerRoutes);
apiRouter.use('/ai/solocare', soloCareAiRoutes);
apiRouter.use('/friends', friendRoutes);
apiRouter.use('/hero-pro', heroProRoutes);
apiRouter.use('/ml', mlRoutes);
apiRouter.use('/social', socialRoutes);
apiRouter.use('/vitality', vitalityRoutes);
apiRouter.use('/calls', callRoutes);

// Nhóm 38: Xác thực công khai Văn bản Điện tử qua QR (không yêu cầu đăng nhập, tự che PII)
apiRouter.get('/public/documents/verify/:docNumber', async (req, res, next) => {
  try {
    const result = await officialDocumentService.verifyDocumentPublic(
      req.params.docNumber,
      req.query.sig || '',
    );
    return res.json({ success: true, data: result });
  } catch (err) {
    return next(err);
  }
});

// Nhóm 40: Cổng xác nhận 1-chạm ký HMAC từ Email SOS (không yêu cầu đăng nhập)
apiRouter.use('/public/comms', publicCommsRoutes);

// Legacy/Admin Routes (SQLite)
apiRouter.post('/users/register', registerUser);
apiRouter.get('/users', listUsers);
apiRouter.get('/users/:id', getUserById);
apiRouter.post('/users/:id/checkin', checkin);
apiRouter.patch('/users/:id/timer', updateTimer);
apiRouter.patch('/users/:id/location', updateLocation);
apiRouter.patch('/users/:id/preferences', updatePreferences);
apiRouter.patch('/users/:id/sleep-mode', setSleepMode);
apiRouter.get('/users/:id/alert-policy', getAlertPolicy);
apiRouter.patch('/users/:id/alert-policy', updateAlertPolicyByUser);
apiRouter.get('/users/:id/interactions', listUserInteractions);
apiRouter.post('/users/:id/interactions', createUserInteraction);
apiRouter.get('/users/:id/health-report', getHealthReport);
apiRouter.get('/users/:id/guardians', listGuardians);
apiRouter.post('/users/:id/guardians', createGuardian);
apiRouter.delete('/users/:id/guardians/:phone', deleteGuardian);
apiRouter.get('/users/:id/medical-profile', getMedicalProfile);
apiRouter.put('/users/:id/medical-profile', updateMedicalProfile);
apiRouter.get('/users/:id/automation-settings', getAutomationSettings);
apiRouter.patch('/users/:id/automation-settings', updateAutomationSettings);
apiRouter.get('/users/:id/security-settings', getSecuritySettings);
apiRouter.patch('/users/:id/security-settings', updateSecuritySettings);
apiRouter.post('/users/:id/security-settings/verify-pin', verifySecurityPin);
apiRouter.post('/users/:id/security-settings/send-recovery-otp', sendPinRecoveryOtp);
apiRouter.post('/users/:id/security-settings/recover-pin', recoverSecurityPin);
apiRouter.get('/users/:id/device-signals', listDeviceSignals);
apiRouter.post('/users/:id/device-signals', createDeviceSignal);
apiRouter.post('/users/:id/push-tokens', registerPushToken);
apiRouter.delete('/users/:id/push-tokens/:token', deletePushToken);
apiRouter.post('/users/:id/family-ping', sendFamilyPing);
apiRouter.post('/users/:id/family-ping/respond', respondFamilyPing);
apiRouter.get('/users/:id/checkin/moments', listCheckInMoments);
apiRouter.get('/users/:id/notifications', listUserNotifications);
apiRouter.get('/users/:id/safety-readiness', getSafetyReadiness);
apiRouter.post('/users/:id/apply-persona', applyPersonaPreset);
apiRouter.post('/users/:id/complete-drill', completeSosDrill);
apiRouter.get('/users/:id/favorite-routes', getFavoriteRoutes);
apiRouter.put('/users/:id/favorite-routes', saveFavoriteRoutes);
apiRouter.get('/users/:id/weekly-digest', getWeeklyDigest);
apiRouter.post('/users/:id/weekly-digest/send-telegram', sendWeeklyDigestTelegram);
apiRouter.get('/users/:id/medications', getUserMedications);
apiRouter.put('/users/:id/medications', saveUserMedications);
apiRouter.post('/users/:id/medications/:medId/take', markUserMedicationTaken);
apiRouter.get('/users/:id/daily-steps', getDailySteps);
apiRouter.put('/users/:id/daily-steps', upsertDailySteps);
apiRouter.get('/checkin/presets', getCheckinPresets);
apiRouter.put('/users/:id/checkin-schedule', updateCheckinSchedule);

const requireLegacyAdmin = [requireAdminAuth, requireAdminRole('superadmin', 'dispatcher')];
apiRouter.get('/admin/emergencies', ...requireLegacyAdmin, listEmergencies);
apiRouter.patch('/admin/emergencies/:id/resolve', ...requireLegacyAdmin, resolveEmergencyLog);
apiRouter.get('/admin/emergencies/:id/sms-logs', ...requireLegacyAdmin, listEmergencySmsLogs);
apiRouter.get('/admin/alerts', ...requireLegacyAdmin, listAlertTimeline);

module.exports = { apiRouter };
