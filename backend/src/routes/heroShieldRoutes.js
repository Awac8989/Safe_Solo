const express = require('express');
const router = express.Router();
const heroShieldController = require('../controllers/heroShieldController');
const { requireAdminAuth, requireAdminRole } = require('../middleware/adminAuth');
const authOrAdmin = require('../middleware/authOrAdmin');

// Admin TOC governance & financial settlement (BẮT BUỘC Admin JWT + RBAC chặt chẽ)
router.get('/heroes-list', requireAdminAuth, (req, res, next) => heroShieldController.getHeroesList(req, res, next));
router.get('/claims', requireAdminAuth, (req, res, next) => heroShieldController.getClaims(req, res, next));
router.post('/restock-voucher', requireAdminAuth, requireAdminRole('superadmin', 'dispatcher'), (req, res, next) => heroShieldController.issueRestockVoucher(req, res, next));
router.post('/policies', requireAdminAuth, requireAdminRole('superadmin', 'dispatcher'), (req, res, next) => heroShieldController.issuePolicy(req, res, next));
router.post('/policies/:id/settle', requireAdminAuth, requireAdminRole('superadmin'), (req, res, next) => heroShieldController.settleClaim(req, res, next));
router.post('/claims/:id/settle', requireAdminAuth, requireAdminRole('superadmin'), (req, res, next) => heroShieldController.settleClaim(req, res, next));

// Hero self-service & Web Admin inspection (BẮT BUỘC User JWT hoặc Admin JWT)
router.get('/policies/:heroId', authOrAdmin, (req, res, next) => heroShieldController.getPolicies(req, res, next));
router.get('/vouchers/:heroId', authOrAdmin, (req, res, next) => heroShieldController.getVouchers(req, res, next));
router.get('/claims/:heroId', authOrAdmin, (req, res, next) => heroShieldController.getClaims(req, res, next));
router.post('/vouchers/:code/redeem', authOrAdmin, (req, res, next) => heroShieldController.redeemVoucher(req, res, next));
router.post('/complete-mission', authOrAdmin, (req, res, next) => heroShieldController.completeMission(req, res, next));
router.post('/post-rescue-debrief', authOrAdmin, (req, res, next) => heroShieldController.submitPostRescueDebrief(req, res, next));
router.post('/policies/:id/claim', authOrAdmin, (req, res, next) => heroShieldController.fileClaim(req, res, next));

module.exports = router;
