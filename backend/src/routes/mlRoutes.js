const express = require('express');
const { requireAdminAuth } = require('../middleware/adminAuth');
const authOrAdmin = require('../middleware/authOrAdmin');
const mlIntelligenceService = require('../services/mlIntelligenceService');
const mlDataOpsService = require('../services/mlDataOpsService');

const router = express.Router();

/**
 * POST /api/ml/telemetry
 * Nhóm 38: Nhận bản ghi suy luận Edge TinyML (ML-0, ML-1, ML-2) từ ứng dụng Mobile
 * để làm sạch, theo dõi độ trễ/thiếu cảm biến và phục vụ gán nhãn HITL tại Web Admin TOC.
 */
router.post('/telemetry', authOrAdmin, async (req, res, next) => {
  try {
    const result = await mlDataOpsService.ingestMlTelemetry(req.body || {});
    return res.status(201).json({
      success: true,
      ...result,
    });
  } catch (err) {
    return next(err);
  }
});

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
router.get('/users/:id/wellness-insight', authOrAdmin, async (req, res, next) => {
  try {
    const targetUserId = String(req.params.id || '').trim();
    const requesterId = String(req.user?.id || '').trim();
    if (!req.adminUser && requesterId !== targetUserId) {
      const { resolveGuardiansForUser } = require('../services/guardianResolverService');
      const guardians = await resolveGuardiansForUser(targetUserId).catch(() => []);
      const isGuardian = (guardians || []).some((g) => String(g.userId || '') === requesterId);
      if (!isGuardian) {
        return res.status(403).json({
          success: false,
          code: 'FORBIDDEN_WELLNESS_SCOPE',
          error: 'Không có quyền xem dữ liệu sức khỏe của người dùng khác.',
        });
      }
    }
    const insight = await mlIntelligenceService.predictSoloWellnessDriftForUser(targetUserId);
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
