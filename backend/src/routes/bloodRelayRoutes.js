const express = require('express');
const router = express.Router();
const bloodRelayController = require('../controllers/bloodRelayController');
const authOrAdmin = require('../middleware/authOrAdmin');

router.use(authOrAdmin);

router.get('/active', (req, res, next) => bloodRelayController.getActiveRequests(req, res, next));
router.get('/:id/donors', (req, res, next) => bloodRelayController.getMatchingDonors(req, res, next));
router.post('/create', (req, res, next) => bloodRelayController.createRequest(req, res, next));
router.post('/', (req, res, next) => bloodRelayController.createRequest(req, res, next));
router.post('/:id/accept', (req, res, next) => bloodRelayController.accept(req, res, next));
router.post('/:id/fulfill', (req, res, next) => bloodRelayController.fulfill(req, res, next));
router.get('/:id/certificate/:donorId', (req, res, next) => bloodRelayController.getCertificate(req, res, next));
router.get('/requests/:id/donors/:donorId/certificate', (req, res, next) => bloodRelayController.getCertificate(req, res, next));

module.exports = router;
