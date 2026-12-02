const jwt = require('jsonwebtoken');

const { sanitizeUser } = require('../lib/utils');
const User = require('../models/User');

function isDevHeaderAuthEnabled() {
  return process.env.NODE_ENV !== 'production' || process.env.ALLOW_DEV_USER_HEADER === 'true';
}

module.exports = async function auth(req, res, next) {
  try {
    const header = req.headers.authorization || '';
    const token = header.startsWith('Bearer ') ? header.slice(7) : null;

    if (!token) {
      const fallbackUserId = req.headers['x-user-id'];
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

    const decoded = jwt.verify(token, process.env.JWT_SECRET || 'safesolo-dev-secret');
    const mongoUser = await User.findById(decoded.id);

    if (!mongoUser || mongoUser.isActive === false) {
      return res.status(401).json({
        success: false,
        error: 'User not found or inactive',
      });
    }

    req.user = sanitizeUser(mongoUser);
    next();
  } catch (_error) {
    const fallbackUserId = req.headers['x-user-id'];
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
