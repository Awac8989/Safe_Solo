const express = require('express');
const router = express.Router();
const safePointController = require('../controllers/safePointController');
const authOrAdmin = require('../middleware/authOrAdmin');
const { requireAdminAuth, requireAdminRole } = require('../middleware/adminAuth');

// Public read-only SafePoint directory & emergency supply locators
router.get('/nearby', (req, res, next) => safePointController.getNearby(req, res, next));
router.get('/optimal-aed', (req, res, next) => safePointController.getOptimalWaypoint(req, res, next));
router.get('/waypoint-aed', (req, res, next) => safePointController.getOptimalWaypoint(req, res, next));

router.get('/oxygen/locate', (req, res, next) => safePointController.locateOxygen(req, res, next));
router.post('/oxygen/locate', authOrAdmin, (req, res, next) => safePointController.locateOxygen(req, res, next));
router.get('/epipen/locate', (req, res, next) => safePointController.locateEpiPen(req, res, next));
router.post('/epipen/locate', authOrAdmin, (req, res, next) => safePointController.locateEpiPen(req, res, next));
router.get('/heatstroke/locate', (req, res, next) => safePointController.locateHeatstroke(req, res, next));
router.post('/heatstroke/locate', authOrAdmin, (req, res, next) => safePointController.locateHeatstroke(req, res, next));

// Authenticated cabinet unlock, confirm & telemetry
router.post('/:id/unlock-request', authOrAdmin, (req, res, next) => safePointController.unlockCabinet(req, res, next));
router.post('/:id/unlock', authOrAdmin, (req, res, next) => safePointController.unlockCabinet(req, res, next));

router.post('/:id/unlock-confirm', authOrAdmin, (req, res, next) => safePointController.confirmUnlock(req, res, next));
router.post('/:id/confirm', authOrAdmin, (req, res, next) => safePointController.confirmUnlock(req, res, next));

router.post('/:id/telemetry', authOrAdmin, (req, res, next) => safePointController.reportTelemetry(req, res, next));

// Admin TOC fleet diagnostics & operations
router.get('/fleet-health', requireAdminAuth, (req, res, next) => safePointController.getFleetHealth(req, res, next));
router.post(
  '/:id/test-iot',
  requireAdminAuth,
  requireAdminRole('superadmin', 'dispatcher'),
  (req, res, next) => safePointController.testIotDevice(req, res, next),
);
router.post(
  '/:id/tamper-resolve',
  requireAdminAuth,
  requireAdminRole('superadmin', 'dispatcher'),
  (req, res, next) => safePointController.resolveTamper(req, res, next),
);
router.post(
  '/:id/restock',
  requireAdminAuth,
  requireAdminRole('superadmin', 'dispatcher'),
  (req, res, next) => safePointController.restockSafePoint(req, res, next),
);

module.exports = router;
