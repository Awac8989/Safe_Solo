const crypto = require('crypto');
const jwt = require('jsonwebtoken');
const bcrypt = require('bcryptjs');
const mongoose = require('mongoose');
const User = require('../models/User');
const AdminStaff = require('../models/AdminStaff');
const SystemLog = require('../models/SystemLog');
const { getJwtSecret, getRefreshTokenSecret, isProductionEnv } = require('../config/securityEnv');
const {
  checkLoginBruteForce,
  recordLoginOutcome,
} = require('../middleware/securityHardeningMiddleware');

function hashScrypt(password, salt) {
  return crypto.scryptSync(String(password), salt, 64).toString('hex');
}

function verifyScrypt(password, salt, expectedHex) {
  const actualBuf = Buffer.from(hashScrypt(password, salt), 'hex');
  const expectedBuf = Buffer.from(expectedHex, 'hex');
  if (actualBuf.length !== expectedBuf.length) return false;
  return crypto.timingSafeEqual(actualBuf, expectedBuf);
}

// Danh sách nhân sự ca trực TOC (Mật khẩu lưu dạng scrypt salt+hash; trong production BẮT BUỘC cấu hình qua ENV, không dùng mật khẩu mặc định)
const TOC_STAFF_DEFINITIONS = [
  {
    id: 'admin_01',
    name: 'Đoàn Minh Quân (Chỉ Huy Trưởng)',
    email: 'admin@safesolo.vn',
    aliases: ['admin', 'admin@safesolo.vn', 'toc-admin-01'],
    role: 'superadmin',
    roleTitle: 'Tổng Chỉ Huy Hệ Thống (Super Admin)',
    badgeNumber: 'TOC-ADMIN-01',
    salt: crypto.randomBytes(16).toString('hex'),
    envKey: 'TOC_SUPERADMIN_PASSWORD',
    devFallback: '123456',
  },
  {
    id: 'dispatch_02',
    name: 'Nguyễn Văn Hùng (Trưởng Ca 115)',
    email: 'dispatch@safesolo.vn',
    aliases: ['dispatch', 'dispatch@safesolo.vn', 'dispatch-115-09'],
    role: 'dispatcher',
    roleTitle: 'Trưởng Ca Điều Phối 115 / SOS',
    badgeNumber: 'DISPATCH-115-09',
    salt: crypto.randomBytes(16).toString('hex'),
    envKey: 'TOC_DISPATCHER_PASSWORD',
    devFallback: 'dispatch123',
  },
  {
    id: 'mod_03',
    name: 'Lê Thị Mai (Chuyên Viên Pháp Lý & KYC)',
    email: 'moderator@safesolo.vn',
    aliases: ['moderator', 'mod', 'moderator@safesolo.vn', 'mod-kyc-22'],
    role: 'moderator',
    roleTitle: 'Kiểm Duyệt Viên KYC & Pháp Lý',
    badgeNumber: 'MOD-KYC-22',
    salt: crypto.randomBytes(16).toString('hex'),
    envKey: 'TOC_MODERATOR_PASSWORD',
    devFallback: 'mod123',
  },
];

const scryptHashCache = new Map();
const usedAdminRefreshJtis = new Map(); // jti -> expiresAtMs (Nhóm 62 P0-A7 single-use refresh rotation)

function pruneUsedAdminRefreshJtis() {
  const now = Date.now();
  for (const [jti, expMs] of usedAdminRefreshJtis.entries()) {
    if (expMs <= now) usedAdminRefreshJtis.delete(jti);
  }
  if (usedAdminRefreshJtis.size > 5000) {
    const excess = usedAdminRefreshJtis.size - 4000;
    let removed = 0;
    for (const key of usedAdminRefreshJtis.keys()) {
      usedAdminRefreshJtis.delete(key);
      removed += 1;
      if (removed >= excess) break;
    }
  }
}

function signAdminTokenPair(adminPayload) {
  const cleanUser = {
    id: adminPayload.id,
    name: adminPayload.name,
    email: adminPayload.email,
    role: adminPayload.role,
    roleTitle: adminPayload.roleTitle,
    badgeNumber: adminPayload.badgeNumber,
    shiftStartTime: adminPayload.shiftStartTime,
  };
  const token = jwt.sign(
    {
      ...cleanUser,
      tokenType: 'admin_toc',
    },
    getJwtSecret(),
    { expiresIn: '12h' },
  );
  const jti = crypto.randomUUID();
  const refreshToken = jwt.sign(
    {
      ...cleanUser,
      tokenType: 'admin_toc_refresh',
      jti,
    },
    getRefreshTokenSecret(),
    { expiresIn: '7d' },
  );
  return {
    token,
    refreshToken,
    expiresInSeconds: 12 * 3600,
    refreshExpiresInSeconds: 7 * 24 * 3600,
    user: cleanUser,
  };
}

function verifyBuiltInStaffPassword(staff, rawPassword) {
  if (!staff) return false;
  const envPass = String(process.env[staff.envKey] || '').trim();
  const effectivePass = envPass || (isProductionEnv() ? '' : staff.devFallback);
  if (!effectivePass) {
    return false;
  }
  const cacheKey = `${staff.id}:${effectivePass}`;
  let expectedHex = scryptHashCache.get(cacheKey);
  if (!expectedHex) {
    expectedHex = hashScrypt(effectivePass, staff.salt);
    scryptHashCache.set(cacheKey, expectedHex);
  }
  return verifyScrypt(rawPassword, staff.salt, expectedHex);
}

function buildAdminPayload(staff, shiftStartTime) {
  return {
    id: staff.id,
    name: staff.name,
    email: staff.email,
    role: staff.role,
    roleTitle: staff.roleTitle,
    badgeNumber: staff.badgeNumber,
    shiftStartTime:
      shiftStartTime ||
      new Date().toLocaleTimeString('vi-VN', { hour: '2-digit', minute: '2-digit' }),
  };
}

async function recordAdminAuthAudit(actionType, metadata, description = '') {
  if (mongoose.connection.readyState !== 1) return;
  try {
    await SystemLog.create({
      actionType,
      description: description || `Sự kiện xác thực TOC: ${actionType}`,
      metadata,
    });
  } catch (_) {}
}

/**
 * POST /api/admin/auth/login
 * Xác thực tài khoản TOC và cấp JWT token có chữ ký & role thực tế.
 * Nhóm 41B: Tích hợp Adaptive Brute-Force Lockout (khóa 15 phút sau 5 lần sai liên tiếp).
 */
async function loginAdmin(req, res) {
  const { email, password } = req.body || {};
  const cleanEmail = String(email || '').trim().toLowerCase();
  const rawPassword = String(password || '');
  const clientIp = req.ip || req.socket?.remoteAddress || 'unknown';

  if (!cleanEmail || !rawPassword) {
    return res.status(400).json({
      success: false,
      error: 'Vui lòng nhập đầy đủ Email ca trực và Mật khẩu.',
    });
  }

  // Kiểm tra khóa Brute-Force trước khi tốn CPU tính scrypt/bcrypt
  const bfCheck = checkLoginBruteForce(clientIp, cleanEmail);
  if (!bfCheck.allowed) {
    res.setHeader('Retry-After', String(bfCheck.retryAfterSeconds));
    return res.status(429).json({
      success: false,
      code: 'ACCOUNT_TEMPORARILY_LOCKED',
      error: `Tài khoản/IP đang tạm khóa bảo vệ chống dò mật khẩu (${Math.ceil(bfCheck.retryAfterSeconds / 60)} phút còn lại).`,
      lockedUntil: bfCheck.lockedUntil,
      retryAfterSeconds: bfCheck.retryAfterSeconds,
    });
  }

  let matchedUser = null;
  const registryStaff = TOC_STAFF_DEFINITIONS.find(
    (s) => s.email === cleanEmail || (Array.isArray(s.aliases) && s.aliases.includes(cleanEmail)),
  );
  if (registryStaff && verifyBuiltInStaffPassword(registryStaff, rawPassword)) {
    matchedUser = buildAdminPayload(registryStaff);
  } else if (mongoose.connection.readyState === 1) {
    // 1. Kiểm tra nhân sự TOC được tạo từ Web Admin (/system) lưu trong AdminStaff (MongoDB)
    const dbStaff = await AdminStaff.findOne({ email: cleanEmail });
    if (dbStaff) {
      if (dbStaff.isActive === false) {
        await recordAdminAuthAudit('ADMIN_TOC_LOGIN_FAILED', {
          email: cleanEmail,
          ip: req.ip,
          reason: 'ACCOUNT_DISABLED',
        });
        return res.status(403).json({
          success: false,
          error: 'Tài khoản nhân sự TOC này đã bị tạm khóa bởi Quản trị viên.',
        });
      }
      if (dbStaff.passwordHash && bcrypt.compareSync(rawPassword, dbStaff.passwordHash)) {
        dbStaff.lastLoginAt = new Date();
        await dbStaff.save().catch(() => {});
        matchedUser = buildAdminPayload({
          id: String(dbStaff._id),
          name: dbStaff.name,
          email: dbStaff.email,
          role: dbStaff.role,
          roleTitle: dbStaff.roleTitle || 'Nhân sự Điều phối TOC',
          badgeNumber: dbStaff.badgeNumber || `TOC-${String(dbStaff._id).slice(-4).toUpperCase()}`,
        });
      }
    }

    // 2. Fallback: tài khoản User có role === 'admin' trong MongoDB
    if (!matchedUser) {
      const dbAdmin = await User.findOne({ email: cleanEmail, role: 'admin', isActive: { $ne: false } }).lean();
      const adminPassHash = dbAdmin?.passwordHash || dbAdmin?.password;
      if (dbAdmin && adminPassHash && bcrypt.compareSync(rawPassword, adminPassHash)) {
        matchedUser = buildAdminPayload({
          id: String(dbAdmin._id),
          name: dbAdmin.fullName || dbAdmin.email,
          email: dbAdmin.email,
          role: 'superadmin',
          roleTitle: 'Quản Trị Viên Hệ Thống (MongoDB)',
          badgeNumber: `TOC-${String(dbAdmin._id).slice(-4).toUpperCase()}`,
        });
      }
    }
  }

  if (!matchedUser) {
    const outcome = recordLoginOutcome(clientIp, cleanEmail, false);
    await recordAdminAuthAudit(
      outcome.locked ? 'ADMIN_TOC_BRUTE_FORCE_LOCKED' : 'ADMIN_TOC_LOGIN_FAILED',
      {
        email: cleanEmail,
        ip: clientIp,
        reason: outcome.locked ? 'BRUTE_FORCE_LOCKOUT' : 'INVALID_CREDENTIALS',
        failedAttempts: outcome.failedAttempts,
        lockedUntil: outcome.lockedUntil,
      },
      outcome.locked
        ? `Khóa tạm thời 15 phút tài khoản ${cleanEmail} sau ${outcome.failedAttempts} lần nhập sai`
        : `Đăng nhập TOC thất bại cho ${cleanEmail} (còn ${outcome.attemptsRemaining} lượt)`,
    );
    if (outcome.locked) {
      res.setHeader('Retry-After', String(outcome.retryAfterSeconds));
      return res.status(429).json({
        success: false,
        code: 'ACCOUNT_TEMPORARILY_LOCKED',
        error: 'Nhập sai mật khẩu quá 5 lần. Tài khoản tạm khóa 15 phút để chống Brute-Force!',
        lockedUntil: outcome.lockedUntil,
        retryAfterSeconds: outcome.retryAfterSeconds,
      });
    }
    return res.status(401).json({
      success: false,
      error: `Email hoặc mật khẩu ca trực không chính xác! (Còn ${outcome.attemptsRemaining} lần thử)`,
      attemptsRemaining: outcome.attemptsRemaining,
    });
  }

  // Đăng nhập hợp lệ => xóa bộ đếm sai
  recordLoginOutcome(clientIp, cleanEmail, true);

  const pair = signAdminTokenPair(matchedUser);

  await recordAdminAuthAudit('ADMIN_TOC_LOGIN_SUCCESS', {
    actorId: matchedUser.id,
    email: matchedUser.email,
    role: matchedUser.role,
    badgeNumber: matchedUser.badgeNumber,
    ip: req.ip,
  });

  return res.json({
    success: true,
    data: {
      token: pair.token,
      refreshToken: pair.refreshToken,
      expiresInSeconds: pair.expiresInSeconds,
      refreshExpiresInSeconds: pair.refreshExpiresInSeconds,
      user: matchedUser,
    },
  });
}

/**
 * POST /api/admin/auth/refresh
 * Nhóm 62 (P0-A7): Xoay vòng cặp access/refresh JWT cho ca trực TOC với JTI dùng 1 lần.
 */
async function refreshAdminToken(req, res) {
  const rawRefresh = String(
    req.body?.refreshToken || req.headers['x-refresh-token'] || '',
  ).trim();
  if (!rawRefresh) {
    return res.status(401).json({
      success: false,
      code: 'ADMIN_REFRESH_REQUIRED',
      error: 'Thiếu refresh token phiên trực TOC.',
    });
  }

  let decoded;
  try {
    decoded = jwt.verify(rawRefresh, getRefreshTokenSecret());
  } catch (_err) {
    return res.status(401).json({
      success: false,
      code: 'ADMIN_REFRESH_INVALID',
      error: 'Refresh token phiên trực đã hết hạn hoặc không hợp lệ.',
    });
  }

  if (!decoded || decoded.tokenType !== 'admin_toc_refresh' || !decoded.jti || !decoded.id) {
    return res.status(401).json({
      success: false,
      code: 'ADMIN_REFRESH_INVALID',
      error: 'Refresh token sai phạm vi xác thực TOC.',
    });
  }

  pruneUsedAdminRefreshJtis();
  if (usedAdminRefreshJtis.has(decoded.jti)) {
    await recordAdminAuthAudit('ADMIN_TOC_REFRESH_REUSED', {
      actorId: decoded.id,
      email: decoded.email,
      jti: decoded.jti,
      ip: req.ip,
    });
    return res.status(401).json({
      success: false,
      code: 'ADMIN_REFRESH_REUSED',
      error: 'Refresh token đã được sử dụng. Vui lòng đăng nhập lại ca trực.',
    });
  }

  // Nếu là tài khoản lưu trong MongoDB thì kiểm tra xem có bị vô hiệu hóa không
  if (mongoose.connection.readyState === 1 && mongoose.Types.ObjectId.isValid(String(decoded.id))) {
    const dbStaff = await AdminStaff.findById(decoded.id).select('isActive role roleTitle name email badgeNumber').lean().catch(() => null);
    if (dbStaff && dbStaff.isActive === false) {
      return res.status(403).json({
        success: false,
        code: 'ACCOUNT_DISABLED',
        error: 'Tài khoản nhân sự TOC này đã bị tạm khóa.',
      });
    }
  }

  const expMs = decoded.exp ? decoded.exp * 1000 : Date.now() + 7 * 24 * 3600 * 1000;
  usedAdminRefreshJtis.set(decoded.jti, expMs);

  const pair = signAdminTokenPair(decoded);
  await recordAdminAuthAudit('ADMIN_TOC_TOKEN_REFRESH', {
    actorId: pair.user.id,
    email: pair.user.email,
    role: pair.user.role,
    ip: req.ip,
  });

  return res.json({
    success: true,
    data: {
      token: pair.token,
      refreshToken: pair.refreshToken,
      expiresInSeconds: pair.expiresInSeconds,
      refreshExpiresInSeconds: pair.refreshExpiresInSeconds,
      user: pair.user,
    },
  });
}

/**
 * GET /api/admin/auth/me
 * Xác thực phiên JWT đang giữ và trả về danh tính + role thật được Backend bảo chứng.
 */
function getAdminMe(req, res) {
  return res.json({
    success: true,
    data: {
      user: req.adminUser,
    },
  });
}

/**
 * POST /api/admin/auth/verify-unlock
 * Nhóm 39 (ISO 27001 Workstation Lock): Xác thực lại mật khẩu thật của cán bộ đang giữ phiên JWT để mở khóa màn hình.
 */
async function verifyAdminUnlock(req, res) {
  const password = String(req.body?.password || req.body?.pin || '');
  const cleanEmail = String(req.adminUser?.email || '').trim().toLowerCase();
  const clientIp = req.ip || req.socket?.remoteAddress || 'unknown';
  if (!password || !cleanEmail) {
    return res.status(400).json({ success: false, error: 'Vui lòng nhập mật khẩu ca trực để mở khóa.' });
  }

  const lockKey = `unlock:${cleanEmail}`;
  const bfCheck = checkLoginBruteForce(clientIp, lockKey);
  if (!bfCheck.allowed) {
    res.setHeader('Retry-After', String(bfCheck.retryAfterSeconds));
    return res.status(429).json({
      success: false,
      code: 'UNLOCK_TEMPORARILY_LOCKED',
      error: `Quá nhiều lần nhập sai mã mở khóa. Vui lòng thử lại sau ${Math.ceil(bfCheck.retryAfterSeconds / 60)} phút.`,
      retryAfterSeconds: bfCheck.retryAfterSeconds,
    });
  }

  let verified = false;
  const builtin = TOC_STAFF_DEFINITIONS.find((s) => s.email.toLowerCase() === cleanEmail);
  if (builtin && verifyBuiltInStaffPassword(builtin, password)) {
    verified = true;
  }

  if (!verified && mongoose.connection.readyState === 1) {
    const dbStaff = await AdminStaff.findOne({ email: cleanEmail, isActive: { $ne: false } }).lean().catch(() => null);
    if (dbStaff?.passwordHash && (await bcrypt.compare(password, dbStaff.passwordHash))) {
      verified = true;
    }
  }

  if (!verified && mongoose.connection.readyState === 1) {
    const dbUser = await User.findOne({ email: cleanEmail, role: 'admin' }).lean().catch(() => null);
    const dbHash = dbUser?.passwordHash || dbUser?.password;
    if (dbHash && (await bcrypt.compare(password, dbHash))) {
      verified = true;
    }
  }

  if (!verified) {
    const outcome = recordLoginOutcome(clientIp, lockKey, false);
    if (outcome.locked) {
      res.setHeader('Retry-After', String(outcome.retryAfterSeconds));
      return res.status(429).json({
        success: false,
        code: 'UNLOCK_TEMPORARILY_LOCKED',
        error: 'Nhập sai quá 5 lần. Tạm khóa mở khóa ca trực trong 15 phút.',
        retryAfterSeconds: outcome.retryAfterSeconds,
      });
    }
    return res.status(401).json({
      success: false,
      error: 'Mật khẩu mở khóa ca trực không chính xác!',
      attemptsRemaining: outcome.attemptsRemaining,
    });
  }

  recordLoginOutcome(clientIp, lockKey, true);
  return res.json({
    success: true,
    data: { unlockedAt: new Date().toISOString(), user: req.adminUser },
  });
}

module.exports = {
  loginAdmin,
  refreshAdminToken,
  signAdminTokenPair,
  getAdminMe,
  verifyAdminUnlock,
};
