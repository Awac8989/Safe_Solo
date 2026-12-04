const crypto = require('crypto');
const jwt = require('jsonwebtoken');
const bcrypt = require('bcryptjs');
const mongoose = require('mongoose');
const User = require('../models/User');
const AdminStaff = require('../models/AdminStaff');
const SystemLog = require('../models/SystemLog');
const { JWT_SECRET } = require('../middleware/adminAuth');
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

// Danh sách nhân sự ca trực TOC (Mật khẩu lưu dạng scrypt salt+hash trong bộ nhớ / biến môi trường)
const TOC_STAFF_REGISTRY = [
  {
    id: 'admin_01',
    name: 'Đoàn Minh Quân (Chỉ Huy Trưởng)',
    email: 'admin@safesolo.vn',
    aliases: ['admin', 'admin@safesolo.vn', 'toc-admin-01'],
    role: 'superadmin',
    roleTitle: 'Tổng Chỉ Huy Hệ Thống (Super Admin)',
    badgeNumber: 'TOC-ADMIN-01',
    salt: crypto.randomBytes(16).toString('hex'),
    passPlainInit: process.env.TOC_SUPERADMIN_PASSWORD || '123456',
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
    passPlainInit: process.env.TOC_DISPATCHER_PASSWORD || 'dispatch123',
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
    passPlainInit: process.env.TOC_MODERATOR_PASSWORD || 'mod123',
  },
].map((staff) => {
  const passwordHash = hashScrypt(staff.passPlainInit, staff.salt);
  return {
    id: staff.id,
    name: staff.name,
    email: staff.email,
    aliases: staff.aliases || [staff.email],
    role: staff.role,
    roleTitle: staff.roleTitle,
    badgeNumber: staff.badgeNumber,
    salt: staff.salt,
    passwordHash,
  };
});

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
  const registryStaff = TOC_STAFF_REGISTRY.find(
    (s) => s.email === cleanEmail || (Array.isArray(s.aliases) && s.aliases.includes(cleanEmail)),
  );
  if (registryStaff && verifyScrypt(rawPassword, registryStaff.salt, registryStaff.passwordHash)) {
    matchedUser = buildAdminPayload(registryStaff);
  } else if (!registryStaff && mongoose.connection.readyState === 1) {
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
      if (dbAdmin && dbAdmin.passwordHash && bcrypt.compareSync(rawPassword, dbAdmin.passwordHash)) {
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

  const token = jwt.sign(
    {
      ...matchedUser,
      tokenType: 'admin_toc',
    },
    JWT_SECRET,
    { expiresIn: '12h' }
  );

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
      token,
      expiresInSeconds: 12 * 3600,
      user: matchedUser,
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
  const password = String(req.body?.password || '');
  const cleanEmail = String(req.adminUser?.email || '').trim().toLowerCase();
  if (!password || !cleanEmail) {
    return res.status(400).json({ success: false, error: 'Vui lòng nhập mật khẩu ca trực để mở khóa.' });
  }

  let verified = false;
  const builtin = TOC_STAFF_REGISTRY.find((s) => s.email.toLowerCase() === cleanEmail);
  if (builtin && verifyScrypt(password, builtin.salt, builtin.passwordHash)) {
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
    if (dbUser?.password && (await bcrypt.compare(password, dbUser.password))) {
      verified = true;
    }
  }

  if (!verified) {
    return res.status(401).json({ success: false, error: 'Mật khẩu mở khóa ca trực không chính xác!' });
  }

  return res.json({
    success: true,
    data: { unlockedAt: new Date().toISOString(), user: req.adminUser },
  });
}

module.exports = {
  loginAdmin,
  getAdminMe,
  verifyAdminUnlock,
};
