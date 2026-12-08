const express = require('express');
const router = express.Router();
const floodRescueController = require('../controllers/floodRescueController');
const authOrAdmin = require('../middleware/authOrAdmin');
const { requireAdminAuth, requireAdminRole } = require('../middleware/adminAuth');

router.get('/zones', (req, res, next) => floodRescueController.seedSensors(req, res, next));
router.post('/seed', requireAdminAuth, requireAdminRole('superadmin', 'dispatcher'), (req, res, next) => floodRescueController.seedSensors(req, res, next));
router.patch('/zones/:zoneCode/depth', requireAdminAuth, requireAdminRole('superadmin', 'dispatcher'), (req, res, next) => floodRescueController.updateDepth(req, res, next));
router.post('/route/safe-plan', authOrAdmin, (req, res, next) => floodRescueController.calculateRoute(req, res, next));
router.post('/sos', authOrAdmin, (req, res, next) => floodRescueController.triggerSos(req, res, next));

module.exports = router;

