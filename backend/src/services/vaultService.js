const Vault = require('../models/Vault');
const User = require('../models/User');
const RescueIncident = require('../models/RescueIncident');
const SystemLog = require('../models/SystemLog');
const { AppError, ensure } = require('../lib/errors');
const { decryptJson, encryptJson } = require('../lib/securityCrypto');

const ACTIVE_BREAK_GLASS_STATUSES = new Set([
  'ACTIVE',
  'TRIGGERED',
  'DISPATCHING_R1',
  'DISPATCHING_R2',
  'ACCEPTED',
  'EN_ROUTE',
  'ON_SCENE',
]);

function defaultVaultContent() {
  return {
    documents: [],
    homeAccess: {
      temporaryDoorCode: '',
      spareKeyLocation: '',
      buildingManagementPhone: '',
      apartmentNotes: '',
    },
    petCare: {
      hasPets: false,
      petNames: '',
      feedingInstructions: '',
      vetContact: '',
      petCaretakerPhone: '',
    },
    utilitiesChecklist: {
      gasValveLocation: '',
      breakerBoxLocation: '',
      medicalInsuranceCardLocation: '',
    },
    breakGlassPolicy: {
      allowTocOnP1: true,
      allowAssignedHeroOnP1: true,
      allowAckGuardian: true,
      autoExpireMinutes: 120,
    },
    encrypted: true,
    lastEncryptedAt: new Date().toISOString(),
  };
}

function normalizeVaultContent(raw = {}) {
  const base = defaultVaultContent();
  return {
    ...base,
    ...raw,
    homeAccess: { ...base.homeAccess, ...(raw.homeAccess || {}) },
    petCare: { ...base.petCare, ...(raw.petCare || {}) },
    utilitiesChecklist: { ...base.utilitiesChecklist, ...(raw.utilitiesChecklist || {}) },
    breakGlassPolicy: { ...base.breakGlassPolicy, ...(raw.breakGlassPolicy || {}) },
    encrypted: true,
    lastEncryptedAt: new Date().toISOString(),
  };
}

class VaultService {
  async getVault(userId) {
    let vault = await Vault.findOne({ userId });
    if (!vault) {
      vault = await Vault.create({
        userId,
        content: encryptJson(defaultVaultContent(), `vault:${userId}`),
        encryptedAt: new Date(),
        shreddedAt: null,
      });
    }
    return {
      ...vault.toObject(),
      content: normalizeVaultContent(decryptJson(vault.content, `vault:${userId}`)),
    };
  }

  async upsertVault(userId, content) {
    let vault = await Vault.findOne({ userId });
    const normalized = normalizeVaultContent(content);
    const encryptedContent = encryptJson(normalized, `vault:${userId}`);
    if (!vault) {
      vault = await Vault.create({
        userId,
        content: encryptedContent,
        encryptedAt: new Date(),
        shreddedAt: null,
      });
    } else {
      vault.content = encryptedContent;
      vault.encryptedAt = new Date();
      vault.shreddedAt = null;
      await vault.save();
    }
    return {
      ...vault.toObject(),
      content: normalized,
    };
  }

  async shredVaultForUser(userId) {
    const vault = await Vault.findOne({ userId });
    if (!vault) {
      throw new AppError('Vault not found', 404);
    }
    const shreddedContent = {
      shredded: true,
      lastEncryptedAt: new Date().toISOString(),
    };
    vault.content = encryptJson(shreddedContent, `vault:${userId}`);
    vault.encryptedAt = new Date();
    vault.shreddedAt = new Date();
    await vault.save();
    return {
      ...vault.toObject(),
      content: shreddedContent,
    };
  }

  async releaseVaultToGuardians(userId) {
    const vault = await Vault.findOne({ userId });
    if (!vault || vault.shreddedAt) {
      return null;
    }

    let decryptedContent = null;
    try {
      decryptedContent = decryptJson(vault.content, `vault:${userId}`);
    } catch (_e) {
      decryptedContent = vault.content;
    }

    vault.releasedAt = new Date();
    await vault.save();

    const user = await User.findById(userId).lean();
    const guardians = user?.emergencyContacts || [];

    return {
      vaultId: vault._id,
      userId,
      releasedAt: vault.releasedAt,
      guardiansNotified: guardians.length,
      guardians: guardians.map((g) => ({ name: g.name, phone: g.phone })),
      content: decryptedContent,
    };
  }

  /**
   * Zero-Trust Break-Glass Protocol (Nhóm 10):
   * Chỉ giải mã phần tiếp cận căn hộ, thú cưng & van gas/cầu dao khi có ca P1/Deadman ĐANG MỞ.
   * Không bao giờ trả passwords/assets cá nhân, tự khóa khi sự cố đóng (410 GONE).
   */
  async openBreakGlassForIncident({ incidentId, actor, reason }) {
    ensure(incidentId, 'incidentId is required', 400);
    const cleanReason = String(reason || '').trim();
    ensure(
      cleanReason.length >= 4,
      'Bắt buộc nhập lý do tác chiến Break-Glass (tối thiểu 4 ký tự) để ghi kiểm toán Điều 23 BLHS.',
      400,
    );

    const incident = await RescueIncident.findById(incidentId);
    ensure(incident, 'Không tìm thấy sự cố cứu hộ để kích hoạt Break-Glass.', 404);

    if (!ACTIVE_BREAK_GLASS_STATUSES.has(String(incident.status || '').toUpperCase())) {
      throw new AppError(
        'Sự cố đã đóng — Két tiếp cận khẩn cấp Break-Glass đã tự động khóa vĩnh viễn.',
        410,
      );
    }

    const sevLevel = String(incident.severityLevel || '').toUpperCase();
    const isCritical =
      sevLevel === 'P1_CRITICAL' ||
      sevLevel === 'P0_CRITICAL_LIFE_THREAT' ||
      sevLevel === 'P0_SILENT' ||
      Number(incident.severity || 0) >= 2 ||
      String(incident.source || '').toUpperCase().includes('DEADMAN') ||
      String(incident.source || '').toUpperCase().includes('DURESS');
    if (!isCritical) {
      throw new AppError(
        'Break-Glass chỉ mở cho sự cố P1/Nguy kịch hoặc Dead-Man quá hạn.',
        403,
      );
    }

    const victimId = String(incident.victimId);
    const vault = await Vault.findOne({ userId: victimId });
    if (!vault || vault.shreddedAt) {
      throw new AppError('Nạn nhân chưa thiết lập hoặc đã tự hủy Két Break-Glass.', 404);
    }

    const decrypted = normalizeVaultContent(decryptJson(vault.content, `vault:${victimId}`));
    const policy = decrypted.breakGlassPolicy;

    if (actor.type === 'TOC_ADMIN') {
      if (policy.allowTocOnP1 === false) {
        throw new AppError('Chủ nhân không cấp quyền Break-Glass cho Trung tâm TOC.', 403);
      }
    } else if (actor.type === 'ASSIGNED_HERO') {
      if (policy.allowAssignedHeroOnP1 === false) {
        throw new AppError('Chủ nhân không cấp quyền Break-Glass cho Hiệp sĩ.', 403);
      }
      if (!incident.assignedVolunteerId || String(incident.assignedVolunteerId) !== String(actor.id)) {
        throw new AppError('Chỉ Hiệp sĩ đang giữ khóa nguyên tử (Atomic Lock) của ca này mới được mở Break-Glass.', 403);
      }
    } else {
      throw new AppError('Không đủ thẩm quyền mở két Break-Glass.', 403);
    }

    const now = new Date();
    const expireMinutes = Math.max(15, Math.min(240, Number(policy.autoExpireMinutes || 120)));
    const expiresAt = new Date(now.getTime() + expireMinutes * 60 * 1000);

    const logEntry = {
      actorId: String(actor.id),
      actorName: String(actor.name || 'Điều phối viên TOC'),
      actorRole: String(actor.role || 'dispatcher'),
      incidentId: String(incident._id),
      reason: cleanReason,
      openedAt: now,
      expiresAt,
    };

    vault.breakGlassAccessLogs = Array.isArray(vault.breakGlassAccessLogs)
      ? [...vault.breakGlassAccessLogs, logEntry]
      : [logEntry];
    await vault.save();

    incident.auditTrail = Array.isArray(incident.auditTrail) ? incident.auditTrail : [];
    incident.auditTrail.push({
      action: 'VAULT_BREAK_GLASS_OPENED',
      actorId: String(actor.id),
      timestamp: now,
      metadata: {
        actorName: logEntry.actorName,
        actorRole: logEntry.actorRole,
        reason: cleanReason,
        expiresAt: expiresAt.toISOString(),
      },
    });
    await incident.save();

    await SystemLog.create({
      actionType: 'VAULT_BREAK_GLASS_OPENED',
      metadata: {
        incidentId: String(incident._id),
        victimId,
        actorId: logEntry.actorId,
        actorName: logEntry.actorName,
        actorRole: logEntry.actorRole,
        reason: cleanReason,
        expiresAt: expiresAt.toISOString(),
      },
    }).catch(() => {});

    // Zero-Trust: Chỉ trả phần tiếp cận căn hộ, thú cưng & van gas — KHÔNG trả mật khẩu/tài sản
    return {
      incidentId: String(incident._id),
      victimId,
      openedAt: now.toISOString(),
      expiresAt: expiresAt.toISOString(),
      autoExpireMinutes: expireMinutes,
      legalBasis: 'Điều 23 BLHS 2015 & Điều 87 Luật KCB 2023 — Mở cửa khẩn cấp 4 Phút Vàng',
      actor: {
        id: logEntry.actorId,
        name: logEntry.actorName,
        role: logEntry.actorRole,
      },
      reason: cleanReason,
      homeAccess: decrypted.homeAccess,
      petCare: decrypted.petCare,
      utilitiesChecklist: decrypted.utilitiesChecklist,
      accessLogsCount: vault.breakGlassAccessLogs.length,
    };
  }

  async getBreakGlassLogsForIncident(incidentId, actor = null) {
    const incident = await RescueIncident.findById(incidentId).lean();
    ensure(incident, 'Không tìm thấy sự cố cứu hộ.', 404);
    if (actor) {
      const isTocAdmin = actor.type === 'TOC_ADMIN';
      const isVictim = String(incident.victimId || '') === String(actor.id || '');
      const isAssignedHero =
        Boolean(incident.assignedVolunteerId) &&
        String(incident.assignedVolunteerId) === String(actor.id || '');
      if (!isTocAdmin && !isVictim && !isAssignedHero) {
        throw new AppError('Không có quyền xem nhật ký truy cập Break-Glass của sự cố này.', 403);
      }
    }
    const vault = await Vault.findOne({ userId: String(incident.victimId) }).lean();
    if (!vault || !Array.isArray(vault.breakGlassAccessLogs)) {
      return [];
    }
    return vault.breakGlassAccessLogs
      .filter((item) => String(item.incidentId) === String(incident._id))
      .sort((a, b) => new Date(b.openedAt).getTime() - new Date(a.openedAt).getTime());
  }
}

module.exports = new VaultService();
