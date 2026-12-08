const jwt = require('jsonwebtoken');

const { sanitizeUser } = require('../lib/utils');
const User = require('../models/User');
const { getJwtSecret, isDevHeaderAuthEnabled } = require('../config/securityEnv');

module.exports = async function auth(req, res, next) {
  try {
    const header = req.headers?.authorization || '';
    const token = header.startsWith('Bearer ') ? header.slice(7).trim() : null;

    if (!token) {
      const fallbackUserId = req.headers?.['x-user-id'];
      if (fallbackUserId && isDevHeaderAuthEnabled()) {
        const mongoUser = await User.findById(fallbackUserId);
        if (mongoUser && mongoUser.isActive !== false) {
          req.user = sanitizeUser(mongoUser);
          return next();
        }
      }

      return res.status(401).json({
        success: false,
        code: 'USER_JWT_REQUIRED',
        error: 'Not authorized to access this resource',
      });
    }

    const decoded = jwt.verify(token, getJwtSecret());
    const mongoUser = await User.findById(decoded.id);

    if (!mongoUser || mongoUser.isActive === false) {
      return res.status(401).json({
        success: false,
        error: 'User not found or inactive',
      });
    }

    // Backwards-compatible tokenVersion revocation: legacy tokens without `tv` default to 0.
    const currentTv = Number(mongoUser.tokenVersion || 0);
    const tokenTv = decoded.tv !== undefined && decoded.tv !== null ? Number(decoded.tv) : 0;
    if (tokenTv !== currentTv) {
      return res.status(401).json({
        success: false,
        code: 'TOKEN_REVOKED',
        error: 'Phiên đăng nhập đã bị thu hồi. Vui lòng đăng nhập lại.',
      });
    }

    // Nhóm 62 (P0-A7): Thu hồi theo từng phiên (sid) để đăng xuất thiết bị này không đá văng thiết bị khác
    if (
      decoded.sid &&
      Array.isArray(mongoUser.revokedSessionIds) &&
      mongoUser.revokedSessionIds.includes(decoded.sid)
    ) {
      return res.status(401).json({
        success: false,
        code: 'SESSION_REVOKED',
        error: 'Phiên đăng nhập này đã được đăng xuất. Vui lòng đăng nhập lại.',
      });
    }

    req.user = sanitizeUser(mongoUser);
    req.authSessionId = decoded.sid || null;
    next();
  } catch (_error) {
    const fallbackUserId = req.headers?.['x-user-id'];
    if (fallbackUserId && isDevHeaderAuthEnabled()) {
      try {
        const mongoUser = await User.findById(fallbackUserId);
        if (mongoUser && mongoUser.isActive !== false) {
          req.user = sanitizeUser(mongoUser);
          return next();
        }
      } catch (_) {}
    }

    return res.status(401).json({
      success: false,
      code: 'USER_JWT_REQUIRED',
      error: 'Not authorized to access this resource',
    });
  }
};
