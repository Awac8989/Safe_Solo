const express = require('express');
const controller = require('../controllers/heroProController');
const auth = require('../middleware/auth');

const router = express.Router();

// Công khai tra cứu danh mục 6 ngạch & xác thực Bằng khen Công dân QR HMAC
router.get('/tracks', (req, res, next) => controller.getTracks(req, res, next));
router.get('/certificates/verify/:certCode', (req, res, next) =>
  controller.verifyCertificate(req, res, next),
);

// Các tuyến yêu cầu đăng nhập tài khoản SafeSolo
router.post('/kyc/challenge', auth, (req, res, next) => controller.createKycChallenge(req, res, next));
router.post('/exam/start', auth, (req, res, next) => controller.startAdaptiveExam(req, res, next));
router.post('/exam/submit', auth, (req, res, next) => controller.submitAdaptiveExam(req, res, next));

router.post('/ai/briefing', auth, (req, res, next) => controller.generateBriefing(req, res, next));
router.post('/ai/tactical-chat', auth, (req, res, next) => controller.tacticalChat(req, res, next));
router.post('/ai/simulator/start', auth, (req, res, next) => controller.startSimulator(req, res, next));
router.post('/ai/simulator/answer', auth, (req, res, next) => controller.answerSimulator(req, res, next));

router.post('/evaluations/victim', auth, (req, res, next) =>
  controller.submitVictimEvaluation(req, res, next),
);
router.post('/evaluations/peer', auth, (req, res, next) =>
  controller.submitPeerEndorsement(req, res, next),
);
router.get('/profile/me', auth, (req, res, next) => controller.getMyProfile(req, res, next));
router.get('/leaderboard', auth, (req, res, next) => controller.getLeaderboard(req, res, next));
router.post('/certificates/issue', auth, (req, res, next) =>
  controller.issueMyCertificate(req, res, next),
);
router.post('/security/loitering-check', auth, (req, res, next) =>
  controller.checkLoitering(req, res, next),
);

module.exports = router;
