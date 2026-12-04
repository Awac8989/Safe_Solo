const express = require('express');
const { requireAdminAuth } = require('../middleware/adminAuth');
const mlIntelligenceService = require('../services/mlIntelligenceService');

const router = express.Router();

/**
 * GET /api/ml/registry
 * Web Admin TOC: Toàn bộ 6 mô hình ML (3 Edge TFLite + 3 Server ML), benchmark khoa học,
 * confusion matrix, 95% CI, slice analysis và trạng thái nạp runtime thực tế.
 */
router.get('/registry', requireAdminAuth, (_req, res) => {
  const summary = mlIntelligenceService.getMlRegistrySummary();
  return res.json({
    success: true,
    ...summary,
  });
});

/**
 * GET /api/ml/early-warning
 * Web Admin TOC: Danh sách cảnh báo sớm (ML-3) những người dùng sống một mình
 * có dấu hiệu suy giảm sức khỏe / bỏ thuốc / thay đổi thói quen trong 7 ngày gần nhất.
 */
router.get('/early-warning', requireAdminAuth, async (req, res, next) => {
  try {
    const limit = Number(req.query.limit || 20);
    const report = await mlIntelligenceService.getEarlyWarningWatchlist(limit);
    return res.json({
      success: true,
      ...report,
    });
  } catch (err) {
    return next(err);
  }
});

/**
 * GET /api/ml/users/:id/wellness-insight
 * Mobile Home (Zero-Jargon UX): Gợi ý nhịp sinh hoạt & chăm sóc sức khỏe 7 ngày (ML-3)
 * bằng ngôn ngữ tiếng Việt thân thiện, không chứa thuật ngữ kỹ thuật.
 */
router.get('/users/:id/wellness-insight', async (req, res, next) => {
  try {
    const insight = await mlIntelligenceService.predictSoloWellnessDriftForUser(req.params.id);
    return res.json({
      success: true,
      insight,
    });
  } catch (err) {
    return next(err);
  }
});

/**
 * POST /api/ml/predict/dispatch-rank
 * Web Admin TOC / Dispatcher Simulator: Dự đoán ETA thực tế + Xác suất nhận ca (ML-4)
 * cho danh sách ứng viên Hiệp sĩ.
 */
router.post('/predict/dispatch-rank', requireAdminAuth, (req, res) => {
  const candidates = Array.isArray(req.body?.candidates) ? req.body.candidates : [];
  const incidentContext = req.body?.incidentContext || {};
  const ranked = mlIntelligenceService.rankHeroCandidatesWithMl(candidates, incidentContext);
  return res.json({
    success: true,
    count: ranked.length,
    rankedCandidates: ranked,
  });
});

/**
 * POST /api/ml/predict/ambush-risk
 * Web Admin TOC / Security Audit: Chấm điểm rủi ro phục kích / báo giả (ML-5) kèm Top-3 XAI drivers.
 */
router.post('/predict/ambush-risk', requireAdminAuth, (req, res) => {
  const result = mlIntelligenceService.scoreAmbushFraudWithXai(req.body || {});
  return res.json({
    success: true,
    prediction: result,
  });
});

module.exports = router;
