const express = require('express');
const router = express.Router();
const safeTagController = require('../controllers/safeTagController');
const authOrAdmin = require('../middleware/authOrAdmin');

// Tier 1 Public ICE Sticker Scan (chỉ hiện thông tin sinh tồn công khai)
router.get('/public/:code', (req, res, next) => safeTagController.resolvePublic(req, res, next));
router.get('/public-ice/:code', (req, res, next) => safeTagController.resolvePublic(req, res, next));
router.get('/offline-card/:code', (req, res, next) => safeTagController.getOfflineCard(req, res, next));

// Tier 2 Medical & Tag Management (BẮT BUỘC xác thực User/Hero/Admin JWT — chống giả mạo userId!)
router.post('/issue', authOrAdmin, (req, res, next) => safeTagController.issueTag(req, res, next));
router.post('/medical/:code', authOrAdmin, (req, res, next) => safeTagController.resolveMedical(req, res, next));
router.post('/request-otp/:code', authOrAdmin, (req, res, next) => safeTagController.requestOtp(req, res, next));
router.post('/verify-otp/:code', authOrAdmin, (req, res, next) => safeTagController.verifyOtp(req, res, next));
router.post('/emergency-bypass/:code', authOrAdmin, (req, res, next) => safeTagController.emergencyBypass(req, res, next));
router.post('/report-lost/:code', authOrAdmin, (req, res, next) => safeTagController.reportLost(req, res, next));
router.post('/reactivate/:code', authOrAdmin, (req, res, next) => safeTagController.reactivate(req, res, next));

module.exports = router;
