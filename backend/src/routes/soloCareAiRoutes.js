const express = require('express');
const auth = require('../middleware/auth');
const soloCareAiService = require('../services/soloCareAiService');

const router = express.Router();
router.use(auth);

router.get('/suggestions', async (req, res, next) => {
  try {
    const data = await soloCareAiService.getProactiveSuggestions(req.user.id, req.query || {});
    res.json({ success: true, data });
  } catch (err) {
    next(err);
  }
});

router.post('/chat', async (req, res, next) => {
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
