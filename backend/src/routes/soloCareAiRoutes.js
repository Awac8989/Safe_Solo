const express = require('express');
const { rateLimit, ipKeyGenerator } = require('express-rate-limit');
const auth = require('../middleware/auth');
const soloCareAiService = require('../services/soloCareAiService');

const router = express.Router();
router.use(auth);

const ALLOWED_MODES = new Set(['COMPANION', 'WOUND', 'MEDICATION', 'COPILOT']);

const aiChatRateLimiter = rateLimit({
  windowMs: 5 * 60 * 1000,
  max: process.env.NODE_ENV === 'production' ? 30 : 200,
  standardHeaders: true,
  legacyHeaders: false,
  keyGenerator: (req) => (req.user?.id ? `solocare:${req.user.id}` : ipKeyGenerator(req.ip || '127.0.0.1')),
  message: {
    success: false,
    error: 'Bạn gửi tin nhắn hơi nhanh, hãy đợi vài giây rồi thử lại nhé.',
  },
});

function validateChatBody(req, res, next) {
  const body = req.body || {};
  const msg = typeof body.message === 'string' ? body.message.trim() : '';
  const hasImg = typeof body.imageBase64 === 'string' && body.imageBase64.trim().length > 0;
  if (!msg && !hasImg) {
    return res.status(400).json({
      success: false,
      error: 'Vui lòng nhập nội dung hoặc đính kèm ảnh vết thương.',
    });
  }
  if (msg.length > 2000) {
    return res.status(400).json({
      success: false,
      error: 'Tin nhắn quá dài (tối đa 2000 ký tự). Hãy rút gọn để SoloCare AI hỗ trợ nhanh hơn.',
    });
  }
  if (body.mode !== undefined && body.mode !== null && String(body.mode).trim() !== '') {
    const normalizedMode = String(body.mode).trim().toUpperCase();
    if (!ALLOWED_MODES.has(normalizedMode)) {
      return res.status(400).json({
        success: false,
        error: `Chế độ không hợp lệ: ${body.mode}. Chỉ hỗ trợ COMPANION, WOUND, MEDICATION hoặc COPILOT.`,
      });
    }
    req.body.mode = normalizedMode;
  }
  return next();
}

router.get('/suggestions', async (req, res, next) => {
  try {
    const data = await soloCareAiService.getProactiveSuggestions(req.user.id, req.query || {});
    res.json({ success: true, data });
  } catch (err) {
    next(err);
  }
});

router.post('/chat', aiChatRateLimiter, validateChatBody, async (req, res, next) => {
  try {
    const data = await soloCareAiService.chat(req.user.id, req.body || {});
    res.status(201).json({ success: true, data });
  } catch (err) {
    next(err);
  }
});

router.get('/history', async (req, res, next) => {
  try {
    const data = await soloCareAiService.getHistory(req.user.id, req.query?.limit);
    res.json({ success: true, data });
  } catch (err) {
    next(err);
  }
});

router.delete('/history', async (req, res, next) => {
  try {
    const data = await soloCareAiService.clearHistory(req.user.id);
    res.json({ success: true, data });
  } catch (err) {
    next(err);
  }
});

module.exports = router;
