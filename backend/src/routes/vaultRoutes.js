const express = require('express');
const jwt = require('jsonwebtoken');
const auth = require('../middleware/auth');
const { getJwtSecret } = require('../config/securityEnv');
const vaultService = require('../services/vaultService');

const router = express.Router();

const ALLOWED_TOC_BREAK_GLASS_ROLES = new Set(['superadmin', 'dispatcher']);

/**
 * Xác thực lai cho Break-Glass:
 * Chấp nhận TOC Admin JWT (superadmin/dispatcher) HOẶC User JWT (Hiệp sĩ được phân công).
 * Chặn tuyệt đối Moderator (403) hoặc request thiếu token (401).
 */
async function authenticateBreakGlassActor(req, res, next) {
  const authHeader = req.headers.authorization || '';
  const bearerToken = authHeader.startsWith('Bearer ') ? authHeader.slice(7).trim() : null;

  if (bearerToken) {
    try {
      const decoded = jwt.verify(bearerToken, getJwtSecret());
      if (decoded && decoded.tokenType === 'admin_toc') {
        if (!ALLOWED_TOC_BREAK_GLASS_ROLES.has(decoded.role)) {
          return res.status(403).json({
            success: false,
            code: 'ADMIN_RBAC_FORBIDDEN',
            error: 'Vai trò Kiểm duyệt viên (Moderator) không được phép mở két Break-Glass.',
          });
        }
        req.breakGlassActor = {
          id: decoded.id,
          name: decoded.name || 'Điều phối viên TOC',
          role: decoded.role,
          type: 'TOC_ADMIN',
        };
        return next();
      }
    } catch (_) {
      // Fall through to standard User JWT check
    }
  }

  return auth(req, res, () => {
    req.breakGlassActor = {
      id: req.user.id,
      name: req.user.fullName || 'Hiệp sĩ SafeSolo',
      role: 'hero',
      type: 'ASSIGNED_HERO',
    };
    return next();
  });
}

// Break-Glass routes (Admin TOC or Assigned Hero on Active P1)
router.post('/break-glass/:incidentId', authenticateBreakGlassActor, async (req, res, next) => {
  try {
    const data = await vaultService.openBreakGlassForIncident({
      incidentId: req.params.incidentId,
      actor: req.breakGlassActor,
      reason: req.body?.reason,
    });
    res.json({ success: true, data });
  } catch (err) {
    next(err);
  }
});

router.get('/break-glass/:incidentId/logs', authenticateBreakGlassActor, async (req, res, next) => {
  try {
    const data = await vaultService.getBreakGlassLogsForIncident(req.params.incidentId, req.breakGlassActor);
    res.json({ success: true, data });
  } catch (err) {
    next(err);
  }
});

// Owner-only Vault CRUD (AES-256 encrypted at rest)
router.use(auth);

router.get('/', async (req, res, next) => {
  try {
    const data = await vaultService.getVault(req.user.id);
    res.json({ success: true, data });
  } catch (err) {
    next(err);
  }
});

router.put('/', async (req, res, next) => {
  try {
    const payload = req.body?.content || req.body || {};
    const data = await vaultService.upsertVault(req.user.id, payload);
    res.json({ success: true, data });
  } catch (err) {
    next(err);
  }
});

router.post('/shred', async (req, res, next) => {
  try {
    const data = await vaultService.shredVaultForUser(req.user.id);
    res.json({ success: true, data });
  } catch (err) {
    next(err);
  }
});

module.exports = router;
