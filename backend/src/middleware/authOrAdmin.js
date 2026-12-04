const jwt = require('jsonwebtoken');
const auth = require('./auth');

const JWT_SECRET = process.env.JWT_SECRET || 'safesolo-dev-secret';
const VALID_ADMIN_ROLES = new Set(['superadmin', 'dispatcher', 'moderator']);

/**
 * Middleware cho các route dùng chung giữa Mobile App (User JWT) và Web Admin TOC (Admin JWT).
 * Tuyệt đối không cho request chưa xác thực đi qua.
 */
module.exports = async function authOrAdmin(req, res, next) {
  const header = req.headers.authorization || '';
  const token = header.startsWith('Bearer ') ? header.slice(7).trim() : null;

  if (token) {
    try {
      const decoded = jwt.verify(token, JWT_SECRET);
      if (decoded && decoded.tokenType === 'admin_toc' && VALID_ADMIN_ROLES.has(decoded.role)) {
        req.adminUser = {
          id: decoded.id,
          name: decoded.name,
          email: decoded.email,
          role: decoded.role,
          roleTitle: decoded.roleTitle,
          badgeNumber: decoded.badgeNumber,
        };
        req.user = {
          id: decoded.id,
          role: 'admin',
          fullName: decoded.name || 'Điều phối viên TOC',
          email: decoded.email || '',
        };
        return next();
      }
    } catch (_err) {
      // Fall through to standard User JWT check
    }
  }

  return auth(req, res, next);
};
