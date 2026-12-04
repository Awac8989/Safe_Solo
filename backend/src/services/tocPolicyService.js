const mongoose = require('mongoose');
const TocSystemPolicy = require('../models/TocSystemPolicy');
const SystemLog = require('../models/SystemLog');

const POLICY_BOUNDS = {
  ml5BuddyPairThreshold: { min: 45, max: 75, default: 60, type: 'number', labelVi: 'Ngưỡng ML-5 Bắt buộc Buddy-Pair (0-100)' },
  ml5AmbushCriticalThreshold: { min: 70, max: 95, default: 80, type: 'number', labelVi: 'Ngưỡng ML-5 Nghi Phục kích Khẩn cấp (0-100)' },
  ml3AttentionThreshold: { min: 0.50, max: 0.85, default: 0.65, type: 'number', labelVi: 'Ngưỡng ML-3 Cần quan tâm (Xác suất 0-1)' },
  ml3WatchThreshold: { min: 0.25, max: 0.55, default: 0.35, type: 'number', labelVi: 'Ngưỡng ML-3 Theo dõi (Xác suất 0-1)' },
  slaP1DispatchSeconds: { min: 30, max: 180, default: 60, type: 'number', labelVi: 'Mục tiêu SLA Điều phối SOS P1 (giây)' },
  slaKycHours: { min: 4, max: 72, default: 24, type: 'number', labelVi: 'Mục tiêu SLA Thẩm định KYC (giờ)' },
  slaEscrowHours: { min: 2, max: 48, default: 12, type: 'number', labelVi: 'Mục tiêu SLA Kiểm toán Thưởng Escrow (giờ)' },
  defaultDispatchRadiusKm: { min: 1.5, max: 5.0, default: 3.0, type: 'number', labelVi: 'Bán kính quét Hiệp sĩ mặc định (km)' },
  piiAutoRedactMinutes: { min: 5, max: 60, default: 15, type: 'number', labelVi: 'Tự che PII sau khi đóng ca cho Hiệp sĩ (phút)' },
  autoIssueKycDocument: { type: 'boolean', default: true, labelVi: 'Tự động ký ban hành Quyết định QĐ-KYC khi duyệt' },
};

const LOCKED_INVARIANTS = [
  {
    code: 'HYBRID_SAFETY_FLOOR_ALWAYS_ON',
    labelVi: 'Sàn An toàn Cứng (Hybrid Safety Floor) — ML không bao giờ hạ điểm dưới 7 quy tắc cứng',
  },
  {
    code: 'BLOCK_TIER_B_SOLO_ON_AMBUSH',
    labelVi: 'Cấm tuyệt đối Tình nguyện viên Tier B tiếp cận đơn lẻ sự cố Nghi bẫy / An ninh cao',
  },
  {
    code: 'WATCH_OFF_WRIST_PHYSICAL_GUARD',
    labelVi: 'Khóa vật lý Off-Wrist — Tự loại trừ báo động giả khi tháo Galaxy Watch 5 khỏi cổ tay',
  },
  {
    code: 'SHA256_KYC_ANTI_FORGERY',
    labelVi: 'Chống giả mạo KYC bằng SHA-256 ảnh & kiểm tra trùng CCCD toàn hệ thống',
  },
];

function getDefaultSettings() {
  const out = {};
  for (const [k, meta] of Object.entries(POLICY_BOUNDS)) {
    out[k] = meta.default;
  }
  return out;
}

// Cache đồng bộ trong bộ nhớ để các engine (ML-3/ML-5/SLA) đọc cực nhanh < 0.01ms
let activePolicyCache = {
  version: 1,
  settings: getDefaultSettings(),
  updatedAt: new Date().toISOString(),
  updatedBy: { name: 'Cấu hình Chuẩn 115 Mặc định', badgeNumber: 'SYSTEM', role: 'superadmin' },
};

function getActivePolicySync() {
  return activePolicyCache;
}

function validateAndSanitizePolicyInput(incoming = {}, currentSettings = getDefaultSettings()) {
  const next = { ...currentSettings };
  for (const [field, spec] of Object.entries(POLICY_BOUNDS)) {
    if (incoming[field] === undefined) continue;
    if (spec.type === 'boolean') {
      next[field] = Boolean(incoming[field]);
      continue;
    }
    const num = Number(incoming[field]);
    if (!Number.isFinite(num) || num < spec.min || num > spec.max) {
      const err = new Error(
        `Tham số "${spec.labelVi}" (${field}=${incoming[field]}) vượt ngoài biên an toàn [${spec.min} .. ${spec.max}].`,
      );
      err.statusCode = 400;
      err.code = 'POLICY_OUT_OF_SAFE_BOUNDS';
      throw err;
    }
    next[field] = Number(num.toFixed(2));
  }

  // Ràng buộc logic chéo giữa các ngưỡng
  if (next.ml5AmbushCriticalThreshold <= next.ml5BuddyPairThreshold + 5) {
    const err = new Error('Ngưỡng Nghi phục kích khẩn cấp phải lớn hơn ngưỡng Buddy-Pair ít nhất 5 điểm.');
    err.statusCode = 400;
    throw err;
  }
  if (next.ml3AttentionThreshold <= next.ml3WatchThreshold + 0.1) {
    const err = new Error('Ngưỡng ML-3 Cần quan tâm phải lớn hơn ngưỡng Theo dõi ít nhất 0.10.');
    err.statusCode = 400;
    throw err;
  }

  return next;
}

function computePolicyDiff(before, after) {
  const diff = [];
  for (const field of Object.keys(POLICY_BOUNDS)) {
    if (before[field] !== after[field]) {
      diff.push({ field, before: before[field], after: after[field] });
    }
  }
  return diff;
}

async function getCurrentPolicyWithHistory() {
  let history = [];
  if (mongoose.connection.readyState === 1) {
    const docs = await TocSystemPolicy.find({ key: 'GLOBAL_TOC_POLICY' })
      .sort({ version: -1 })
      .limit(15)
      .lean()
      .catch(() => []);
    if (docs.length > 0) {
      const latest = docs[0];
      activePolicyCache = {
        version: latest.version,
        settings: { ...getDefaultSettings(), ...(latest.settings || {}) },
        updatedAt: latest.createdAt ? new Date(latest.createdAt).toISOString() : new Date().toISOString(),
        updatedBy: latest.updatedBy || activePolicyCache.updatedBy,
      };
      history = docs.map((d) => ({
        id: String(d._id),
        version: d.version,
        changeReason: d.changeReason || '',
        diffEntries: d.diffEntries || [],
        updatedBy: d.updatedBy,
        createdAt: d.createdAt,
      }));
    }
  }

  return {
    activePolicy: activePolicyCache,
    bounds: POLICY_BOUNDS,
    lockedInvariants: LOCKED_INVARIANTS,
    history,
  };
}

async function updateSystemPolicy(incomingSettings = {}, changeReason = '', adminUser = {}) {
  if (adminUser.role && adminUser.role !== 'superadmin') {
    const err = new Error('Chỉ Tổng Chỉ Huy (superadmin) mới có quyền thay đổi Chính sách & Ngưỡng AI.');
    err.statusCode = 403;
    throw err;
  }

  const before = { ...activePolicyCache.settings };
  const after = validateAndSanitizePolicyInput(incomingSettings, before);
  const diffEntries = computePolicyDiff(before, after);
  const nextVersion = Number(activePolicyCache.version || 1) + 1;

  const updatedBy = {
    adminId: adminUser.id || 'superadmin',
    name: adminUser.name || 'Tổng Chỉ Huy TOC',
    badgeNumber: adminUser.badgeNumber || 'TOC-ADMIN-01',
    role: adminUser.role || 'superadmin',
  };

  if (mongoose.connection.readyState === 1) {
    await TocSystemPolicy.updateMany(
      { key: 'GLOBAL_TOC_POLICY', isActive: true },
      { $set: { isActive: false } },
    ).catch(() => {});
    await TocSystemPolicy.create({
      key: 'GLOBAL_TOC_POLICY',
      version: nextVersion,
      isActive: true,
      settings: after,
      changeReason: String(changeReason || 'Điều chỉnh tham số vận hành từ Trung tâm TOC').slice(0, 400),
      diffEntries,
      updatedBy,
    });
    await SystemLog.create({
      actionType: 'TOC_POLICY_UPDATED',
      metadata: {
        version: nextVersion,
        diffEntries,
        changeReason,
        actorName: updatedBy.name,
        actorBadge: updatedBy.badgeNumber,
      },
    }).catch(() => {});
  }

  activePolicyCache = {
    version: nextVersion,
    settings: after,
    updatedAt: new Date().toISOString(),
    updatedBy,
  };

  try {
    const { emitTocEvent } = require('../sockets/tocSocket');
    emitTocEvent('toc:policy_updated', {
      version: nextVersion,
      diffCount: diffEntries.length,
      updatedBy: updatedBy.name,
    });
  } catch (_e) {
    // socket optional in unit tests
  }

  return {
    activePolicy: activePolicyCache,
    diffEntries,
    lockedInvariants: LOCKED_INVARIANTS,
  };
}

async function resetPolicyToStandard115(adminUser = {}) {
  return updateSystemPolicy(
    getDefaultSettings(),
    'Khôi phục toàn bộ ngưỡng về Cấu hình Chuẩn Cấp cứu 115 Mặc định',
    adminUser,
  );
}

module.exports = {
  POLICY_BOUNDS,
  LOCKED_INVARIANTS,
  getDefaultSettings,
  getActivePolicySync,
  validateAndSanitizePolicyInput,
  computePolicyDiff,
  getCurrentPolicyWithHistory,
  updateSystemPolicy,
  resetPolicyToStandard115,
};
