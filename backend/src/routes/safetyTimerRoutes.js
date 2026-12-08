const express = require('express');
const auth = require('../middleware/auth');
const { requireAdminAuth, requireAdminRole } = require('../middleware/adminAuth');
const safetyTimerService = require('../services/safetyTimerService');

const router = express.Router();

// Admin TOC batch processor (MUST be mounted above User `auth` middleware so normal users receive 401/403)
router.post(
  '/process-overdue',
  requireAdminAuth,
  requireAdminRole('superadmin', 'dispatcher'),
  async (_req, res, next) => {
    try {
      const data = await safetyTimerService.processOverdueSafetyTimers();
      res.json({ success: true, data });
    } catch (err) {
      next(err);
    }
  },
);

router.use(auth);

router.get('/active', async (req, res, next) => {
  try {
    const data = await safetyTimerService.getActiveSession(req.user.id);
    res.json({ success: true, data });
  } catch (err) {
    next(err);
  }
});

router.post('/start', async (req, res, next) => {
  try {
    const data = await safetyTimerService.startSession(req.user.id, req.body || {});
    res.status(201).json({ success: true, data });
  } catch (err) {
    next(err);
  }
});

router.post('/:id/extend', async (req, res, next) => {
  try {
    const data = await safetyTimerService.extendSession(req.params.id, req.user.id, req.body?.minutes);
    res.json({ success: true, data });
  } catch (err) {
    next(err);
  }
});

router.post('/:id/checkin-safe', async (req, res, next) => {
  try {
    const data = await safetyTimerService.checkinSafe(req.params.id, req.user.id, req.body || {});
    res.json({ success: true, data });
  } catch (err) {
    next(err);
  }
});

router.post('/:id/escalate-now', async (req, res, next) => {
  try {
    const data = await safetyTimerService.escalateNow(req.params.id, req.user.id, req.body?.reason);
    res.json({ success: true, data });
  } catch (err) {
    next(err);
  }
});

module.exports = router;
