const crypto = require('crypto');
const OfficialDocument = require('../models/OfficialDocument');
const RescueIncident = require('../models/RescueIncident');
const KYCDocument = require('../models/KYCDocument');
const User = require('../models/User');
const MedicalProfile = require('../models/MedicalProfile');
const SystemLog = require('../models/SystemLog');
const HeroRewardLedger = require('../models/HeroRewardLedger');
const mlIntelligenceService = require('./mlIntelligenceService');
const { decodeMedicalProfileRecord } = require('../lib/medicalProfileCodec');
const { getIo } = require('../sockets/socketServer');

const DOC_SIGNING_SECRET =
  process.env.DOC_SIGNING_SECRET ||
  process.env.SBAR_HMAC_SECRET ||
  process.env.JWT_SECRET ||
  'safesolo-doc-hmac-v38';

const DOC_TYPE_CATALOG = {
  BIEN_BAN_BAN_GIAO_115: {
    prefix: 'BB-115',
    defaultTitle: 'PHIẾU BÀN GIAO CẤP CỨU SBAR & HỒ SƠ Y TẾ 115',
    legalBasis: 'Luật Khám bệnh, chữa bệnh số 15/2023/QH15 & Nghị định 30/2020/NĐ-CP',
    retentionYears: 10,
    allowedRoles: ['superadmin', 'dispatcher'],
  },
  QUYET_DINH_PHE_DUYET_KYC: {
    prefix: 'QD-KYC',
    defaultTitle: 'QUYẾT ĐỊNH THẨM ĐỊNH & PHÂN HẠNG HIỆP SĨ SAFESOLO (6 NGẠCH)',
    legalBasis: 'Quy chế Tổ chức Lực lượng Cứu hộ Cộng đồng SafeSolo & Nghị định 30/2020/NĐ-CP',
    retentionYears: 5,
    allowedRoles: ['superadmin', 'moderator'],
  },
  GIAY_CHUNG_NHAN_NGHIA_HIEP: {
    prefix: 'GCN-NH',
    defaultTitle: 'GIẤY CHỨNG NHẬN CÔNG DÂN NGHĨA HIỆP (GOOD SAMARITAN)',
    legalBasis: 'Điều 87 Luật Khám bệnh, chữa bệnh 2023 & Điều 23 Bộ luật Hình sự 2015',
    retentionYears: 10,
    allowedRoles: ['superadmin', 'moderator'],
  },
  BIEN_BAN_XU_LY_GIAN_LAN_SOS: {
    prefix: 'BB-GL',
    defaultTitle: 'BIÊN BẢN XÁC MINH & XỬ LÝ BÁO GIẢ / PHỤC KÍCH / GIAN LẬN SOS',
    legalBasis: 'Quy chế An ninh Zero-Trust SafeSolo & Điều 7 Nghị định 144/2021/NĐ-CP',
    retentionYears: 5,
    allowedRoles: ['superadmin', 'moderator', 'dispatcher'],
  },
  PHIEU_CANH_BAO_Y_TE_CONG_DONG: {
    prefix: 'P-YT',
    defaultTitle: 'PHIẾU CAN THIỆP SỚM & THEO DÕI NGƯỜI SỐNG MỘT MÌNH (ML-3)',
    legalBasis: 'Quy trình Chăm sóc Chủ động Người sống một mình SafeSolo TOC',
    retentionYears: 10,
    allowedRoles: ['superadmin', 'dispatcher'],
  },
  BAO_CAO_TONG_HOP_CA_TRUC_TOC: {
    prefix: 'BC-TOC',
    defaultTitle: 'BIÊN BẢN BÀN GIAO CA TRỰC & TỔNG HỢP ĐIỀU PHỐI 115 / AI',
    legalBasis: 'Quy chuẩn Vận hành Trung tâm Điều phối Khẩn cấp SafeSolo TOC',
    retentionYears: 5,
    allowedRoles: ['superadmin', 'dispatcher'],
  },
};

function maskPhone(phone) {
  const s = String(phone || '').trim();
  if (s.length < 6) return '';
  return `${s.slice(0, 3)}****${s.slice(-3)}`;
}

function canonicalStringify(value) {
  if (value === null || typeof value !== 'object') {
    return JSON.stringify(value);
  }
  if (Array.isArray(value)) {
    return `[${value.map((v) => canonicalStringify(v)).join(',')}]`;
  }
  const keys = Object.keys(value).sort();
  return `{${keys.map((k) => `${JSON.stringify(k)}:${canonicalStringify(value[k])}`).join(',')}}`;
}

function computeDocumentHashAndSignature({ docNumber, prevHash, docType, structuredPayload, aiEvidenceSnapshot, signedBy }) {
  const canonicalBody = canonicalStringify({
    docNumber,
    prevHash,
    docType,
    structuredPayload,
    aiEvidenceSnapshot: aiEvidenceSnapshot || null,
    signedBy: {
      adminId: signedBy?.adminId || null,
      name: signedBy?.name || '',
      badgeNumber: signedBy?.badgeNumber || '',
      signedAt: signedBy?.signedAt ? new Date(signedBy.signedAt).toISOString() : null,
    },
  });
  const contentHash = crypto.createHash('sha256').update(canonicalBody).digest('hex');
  const signatureHmac = crypto
    .createHmac('sha256', DOC_SIGNING_SECRET)
    .update(`${docNumber}|${contentHash}`)
    .digest('hex');
  return { contentHash, signatureHmac };
}

async function generateNextDocNumber(docType) {
  const meta = DOC_TYPE_CATALOG[docType];
  const year = new Date().getFullYear();
  const prefixPattern = `^${meta.prefix}-${year}-`;
  const count = await OfficialDocument.countDocuments({
    docNumber: { $regex: prefixPattern },
  }).catch(() => 0);
  const seq = String(count + 1).padStart(4, '0');
  const suffix = crypto.randomBytes(2).toString('hex').toUpperCase();
  return `${meta.prefix}-${year}-${seq}-${suffix}`;
}

async function autoBuildPayloadForDocType(docType, refEntityId, customPayload = {}) {
  let refEntityType = 'GENERAL';
  let recipientUserId = customPayload.recipientUserId || null;
  let recipientName = customPayload.recipientName || '';
  let recipientMaskedPhone = customPayload.recipientMaskedPhone || '';
  let structuredPayload = { ...customPayload };
  let aiEvidenceSnapshot = customPayload.aiEvidenceSnapshot || null;

  if (docType === 'BIEN_BAN_BAN_GIAO_115') {
    refEntityType = 'INCIDENT';
    const inc = refEntityId ? await RescueIncident.findById(refEntityId).lean().catch(() => null) : null;
    const victim = inc?.victimId ? await User.findById(inc.victimId).lean().catch(() => null) : null;
    const medRaw = inc?.victimId ? await MedicalProfile.findOne({ userId: String(inc.victimId) }).lean().catch(() => null) : null;
    const med = medRaw ? decodeMedicalProfileRecord(medRaw) : {};

    recipientUserId = victim ? String(victim._id) : recipientUserId;
    recipientName = victim?.fullName || inc?.victimName || recipientName || 'Nạn nhân cấp cứu SafeSolo';
    recipientMaskedPhone = maskPhone(victim?.phoneNumber || victim?.phone);

    structuredPayload = {
      incidentId: inc ? String(inc._id) : String(refEntityId || 'MANUAL'),
      incidentType: inc?.incidentType || customPayload.incidentType || 'MEDICAL_EMERGENCY',
      severityLevel: inc?.severityLevel || customPayload.severityLevel || 'P1_CRITICAL',
      locationApprox: inc?.approxAddress || customPayload.locationApprox || 'Hiện trường ghi nhận GPS',
      victimSummary: {
        fullName: recipientName,
        bloodType: med.bloodType || 'Chưa rõ',
        bloodTypeVerified: Boolean(med.bloodTypeVerified),
        birthYear: med.birthYear || '',
        bmi: med.bmi ?? null,
        allergies: med.allergiesList?.length ? med.allergiesList : (med.allergies ? [med.allergies] : []),
        conditions: med.medicalConditions?.length ? med.medicalConditions : (med.conditions ? [med.conditions] : []),
        medications: Array.isArray(victim?.dailyMedications)
          ? victim.dailyMedications.map((m) => `${m.name || m.drugName || 'Thuốc'}${m.isHighRisk ? ' (NGUY CƠ CAO)' : ''}`)
          : (med.medicationsList || []),
        hasEpinephrineAutoInjector: Boolean(med.hasEpinephrineAutoInjector),
        implantedDevices: med.implantedDevices || '',
      },
      sbar: {
        situation: customPayload.situation || `Ca ${inc?.incidentType || 'khẩn cấp'} mức ${inc?.severityLevel || 'P1_CRITICAL'} cần tiếp nhận 115.`,
        background: customPayload.background || `Nhóm máu: ${med.bloodType || 'Chưa rõ'}. Dị ứng: ${(med.allergiesList || []).join(', ') || 'Không ghi nhận'}.`,
        assessment: customPayload.assessment || 'Đã phân loại tại Trung tâm TOC và kích hoạt chuỗi phản ứng khẩn cấp.',
        recommendation: customPayload.recommendation || 'Bàn giao kíp cấp cứu 115 / Khoa Cấp cứu tiếp nhận ưu tiên.',
      },
      ...customPayload,
    };
    if (!aiEvidenceSnapshot && inc?.ambushRisk) {
      aiEvidenceSnapshot = {
        modelsUsed: ['ML0_VITALS', 'ML1_FALL_5CLASS', 'ML5_AMBUSH_FRAUD'],
        ambushRiskScore: inc.ambushRisk.score,
        ambushLevel: inc.ambushRisk.level,
        xaiTopDrivers: inc.ambushRisk.xaiTopDrivers || [],
      };
    }
  } else if (docType === 'QUYET_DINH_PHE_DUYET_KYC') {
    refEntityType = 'KYC';
    const kyc = refEntityId ? await KYCDocument.findById(refEntityId).lean().catch(() => null) : null;
    const user = kyc?.userId ? await User.findById(kyc.userId).lean().catch(() => null) : null;
    recipientUserId = user ? String(user._id) : (kyc?.userId ? String(kyc.userId) : recipientUserId);
    recipientName = user?.fullName || kyc?.fullName || recipientName || 'Ứng viên Hiệp sĩ';
    recipientMaskedPhone = maskPhone(user?.phoneNumber || user?.phone);

    structuredPayload = {
      kycDocumentId: kyc ? String(kyc._id) : String(refEntityId || ''),
      decisionResult: customPayload.decisionResult || kyc?.status || 'APPROVED',
      professionCategory: kyc?.professionCategory || user?.professionCategory || 'COMMUNITY_VOLUNTEER',
      assignedTier: user?.heroTier || kyc?.specialtyTier || 'TIER_COMMUNITY_VOLUNTEER',
      assignedRank: user?.heroRank || 'PROBATION',
      probationMissionsRemaining: Number(user?.probationMissionsRemaining || 0),
      nationalIdLast4: kyc?.nationalIdLast4 || '****',
      theoryExamScore: kyc?.theoryExamScore ?? null,
      criticalSafetyPassed: kyc?.examBreakdown?.criticalSafetyPassed ?? true,
      workingUnit: kyc?.workingUnit || user?.workingUnit || '',
      ...customPayload,
    };
    aiEvidenceSnapshot = aiEvidenceSnapshot || (kyc?.aiPreScreen ? {
      modelsUsed: ['AI_KYC_PRESCREEN'],
      riskScore: kyc.aiPreScreen.riskScore,
      recommendation: kyc.aiPreScreen.recommendation,
      summaryVi: kyc.aiPreScreen.summaryVi,
    } : null);
  } else if (docType === 'GIAY_CHUNG_NHAN_NGHIA_HIEP') {
    refEntityType = 'HERO';
    const hero = refEntityId ? await User.findById(refEntityId).lean().catch(() => null) : null;
    recipientUserId = hero ? String(hero._id) : recipientUserId;
    recipientName = hero?.fullName || recipientName || 'Hiệp sĩ SafeSolo';
    recipientMaskedPhone = maskPhone(hero?.phoneNumber || hero?.phone);

    structuredPayload = {
      heroId: hero ? String(hero._id) : String(refEntityId || ''),
      heroRank: hero?.heroRank || 'GOLD',
      heroTier: hero?.heroTier || 'TIER_BLS_FIRST_AID',
      professionCategory: hero?.professionCategory || 'COMMUNITY_VOLUNTEER',
      rescuesCount: Number(hero?.rescuesCount || 0),
      trustScore360: Number(hero?.trustScore || 85),
      cmeCredits: Number(hero?.cmeCredits || 0),
      citationText:
        customPayload.citationText ||
        'Đã tích cực tham gia hỗ trợ sơ cấp cứu và bảo vệ an toàn cộng đồng đúng quy chuẩn pháp lý và đạo đức nghề nghiệp.',
      ...customPayload,
    };
  } else if (docType === 'BIEN_BAN_XU_LY_GIAN_LAN_SOS') {
    refEntityType = 'FRAUD_CASE';
    const inc = refEntityId ? await RescueIncident.findById(refEntityId).lean().catch(() => null) : null;
    const escrow = !inc && refEntityId ? await HeroRewardLedger.findById(refEntityId).lean().catch(() => null) : null;
    const uid = inc?.victimId || escrow?.heroId || customPayload.recipientUserId;
    const suspect = uid ? await User.findById(uid).lean().catch(() => null) : null;
    recipientUserId = suspect ? String(suspect._id) : recipientUserId;
    recipientName = suspect?.fullName || recipientName || 'Tài khoản bị xác minh gian lận';
    recipientMaskedPhone = maskPhone(suspect?.phoneNumber || suspect?.phone);

    structuredPayload = {
      caseRefId: String(refEntityId || ''),
      violationType: customPayload.violationType || (escrow ? 'COLLUSION_REWARD_FARMING' : 'FAKE_SOS_OR_AMBUSH_SUSPECT'),
      penaltyApplied: customPayload.penaltyApplied || 'Gắn cờ Watchlist & Bắt buộc Buddy-Pair / Từ chối giải ngân thưởng',
      falseAlarmStrikes: Number(suspect?.falseAlarmStrikes || 0),
      collusionFlags: escrow?.collusionFlags || inc?.ambushRisk?.signals || [],
      ...customPayload,
    };
    aiEvidenceSnapshot = aiEvidenceSnapshot || {
      modelsUsed: ['ML5_AMBUSH_FRAUD'],
      ambushRiskScore: inc?.ambushRisk?.score ?? escrow?.collusionRiskScore ?? 85,
      xaiTopDrivers: inc?.ambushRisk?.xaiTopDrivers || [],
    };
  } else if (docType === 'PHIEU_CANH_BAO_Y_TE_CONG_DONG') {
    refEntityType = 'USER';
    const user = refEntityId ? await User.findById(refEntityId).lean().catch(() => null) : null;
    recipientUserId = user ? String(user._id) : recipientUserId;
    recipientName = user?.fullName || recipientName || 'Người sống một mình SafeSolo';
    recipientMaskedPhone = maskPhone(user?.phoneNumber || user?.phone);
    const ml3 = user ? await mlIntelligenceService.predictSoloWellnessDriftForUser(user).catch(() => null) : null;

    structuredPayload = {
      userId: recipientUserId || '',
      accountStatus: user?.status || 'SAFE',
      personaLabelVi: ml3?.personaCluster?.labelVi || 'Nhịp sinh hoạt cần quan tâm',
      riskLevel: ml3?.riskLevel || 'WATCH',
      riskPercent: ml3?.riskPercent ?? 55,
      recommendedCheckinTimes: ml3?.personaCluster?.recommendedCheckinTimes || ['08:00', '20:00'],
      interventionAction:
        customPayload.interventionAction ||
        'Đã gửi thông điệp thăm hỏi chủ động và thông báo tới Người bảo hộ để theo dõi sức khỏe trong 48 giờ tới.',
      ...customPayload,
    };
    aiEvidenceSnapshot = aiEvidenceSnapshot || (ml3 ? {
      modelsUsed: ['ML3_WELLNESS_DRIFT'],
      riskProbability: ml3.riskProbability,
      riskLevel: ml3.riskLevel,
      xaiTopDrivers: ml3.topSignals || [],
    } : null);
  } else if (docType === 'BAO_CAO_TONG_HOP_CA_TRUC_TOC') {
    refEntityType = 'SHIFT_REPORT';
    const [openIncidents, pendingKyc, totalUsers] = await Promise.all([
      RescueIncident.countDocuments({ status: { $in: ['OPEN', 'SEARCHING', 'ASSIGNED', 'EN_ROUTE', 'ON_SCENE'] } }).catch(() => 0),
      KYCDocument.countDocuments({ status: 'PENDING' }).catch(() => 0),
      User.countDocuments({ isActive: { $ne: false } }).catch(() => 0),
    ]);
    recipientName = customPayload.recipientName || 'Ban Chỉ Huy Trung tâm TOC SafeSolo';
    structuredPayload = {
      openIncidents,
      pendingKyc,
      totalActiveUsers: totalUsers,
      mlSuiteVersion: 'safesolo-ml-suite-v37.0 (6 mô hình hoạt động)',
      handoverSummary:
        customPayload.handoverSummary ||
        'Đã hoàn tất bàn giao trực ca, kiểm tra vận hành 6 mô hình Học máy và tình trạng an ninh kho văn bản.',
      ...customPayload,
    };
  }

  return {
    refEntityType,
    recipientUserId,
    recipientName,
    recipientMaskedPhone,
    structuredPayload,
    aiEvidenceSnapshot,
  };
}

function dispatchDocumentNotificationToMobile(doc) {
  if (!doc.recipientUserId) return [];
  const deliveryEntries = [];
  try {
    const io = getIo();
    if (io) {
      io.to(`user:${doc.recipientUserId}`).emit('toc:official_document_issued', {
        docId: String(doc._id),
        docNumber: doc.docNumber,
        docType: doc.docType,
        title: doc.title,
        signedAt: doc.signedBy?.signedAt || new Date().toISOString(),
        qrVerifyPath: doc.qrVerifyPath,
        friendlyMessage:
          doc.docType === 'QUYET_DINH_PHE_DUYET_KYC'
            ? `Hồ sơ Hiệp sĩ của bạn đã có văn bản quyết định chính thức (${doc.docNumber}).`
            : doc.docType === 'GIAY_CHUNG_NHAN_NGHIA_HIEP'
              ? `Chúc mừng! Bạn vừa được cấp Giấy chứng nhận Công dân Nghĩa hiệp (${doc.docNumber}).`
              : doc.docType === 'PHIEU_CANH_BAO_Y_TE_CONG_DONG'
                ? 'Đội ngũ SafeSolo gửi lời thăm hỏi sức khỏe tới bạn — nhớ nghỉ ngơi và kiểm tra thuốc nhé.'
                : `Trung tâm SafeSolo vừa ban hành văn bản hồ sơ ${doc.docNumber} liên quan đến bạn.`,
      });
      deliveryEntries.push({
        channel: 'SOCKET_REALTIME',
        status: 'DELIVERED',
        deliveredAt: new Date(),
        note: `Đã đẩy trực tiếp tới phòng user:${doc.recipientUserId}`,
      });
    }
  } catch (_e) {
    // socket not initialized during unit tests
  }

  User.findByIdAndUpdate(doc.recipientUserId, {
    $push: {
      notifications: {
        $each: [
          {
            title: doc.title,
            message: `Mã văn bản: ${doc.docNumber}. Đã ký xác thực điện tử bởi Trung tâm SafeSolo.`,
            type: 'OFFICIAL_DOCUMENT',
            metadata: { docId: String(doc._id), docNumber: doc.docNumber, docType: doc.docType },
            createdAt: new Date(),
            read: false,
          },
        ],
        $slice: -40,
      },
    },
  }).catch(() => {});

  deliveryEntries.push({
    channel: 'MOBILE_APP_NOTIFICATION',
    status: 'QUEUED',
    deliveredAt: new Date(),
    note: 'Đã lưu vào Hộp thông báo ứng dụng của người nhận',
  });

  // Nhóm 40: Tự động bàn giao Văn bản Ký số qua Gmail & Telegram nếu người nhận có liên kết (non-blocking)
  if (mongoose.connection.readyState === 1) {
    setImmediate(async () => {
      try {
        const recipient = await User.findById(doc.recipientUserId)
          .select('email fullName telegramChatId')
          .lean()
          .catch(() => null);
        if (recipient?.email && recipient.email.includes('@')) {
          const emailService = require('./emailService');
          await emailService
            .sendOfficialDocumentIssuedEmail({ to: recipient.email, document: doc })
            .catch(() => {});
        }
        if (recipient?.telegramChatId) {
          const telegramBotService = require('./telegramBotService');
          if (typeof telegramBotService.sendOfficialDocumentNotice === 'function') {
            await telegramBotService
              .sendOfficialDocumentNotice({ chatId: recipient.telegramChatId, document: doc })
              .catch(() => {});
          }
        }
      } catch (_) {}
    });
  }

  return deliveryEntries;
}

/**
 * Tạo bản nháp (hoặc ký ban hành tức thì) 1 trong 6 loại Văn bản Pháp lý/Nghiệp vụ SafeSolo.
 */
async function createOfficialDocument(
  {
    docType,
    refEntityId = '',
    title,
    operatorNotes = '',
    customPayload = {},
    decisionCaseId = null,
    autoSign = false,
    dispatchToApp = true,
  },
  adminUser = {},
) {
  const catalog = DOC_TYPE_CATALOG[docType];
  if (!catalog) {
    const err = new Error(`Loại văn bản không hợp lệ: ${docType}`);
    err.statusCode = 400;
    throw err;
  }
  if (adminUser.role && !catalog.allowedRoles.includes(adminUser.role)) {
    const err = new Error(`Vai trò ${adminUser.role} không có thẩm quyền lập loại văn bản ${docType}`);
    err.statusCode = 403;
    throw err;
  }

  const docNumber = await generateNextDocNumber(docType);
  const autoData = await autoBuildPayloadForDocType(docType, refEntityId, customPayload);
  const retentionUntil = new Date();
  retentionUntil.setFullYear(retentionUntil.getFullYear() + catalog.retentionYears);

  const created = await OfficialDocument.create({
    docNumber,
    docType,
    title: title ? String(title).trim() : catalog.defaultTitle,
    legalBasis: catalog.legalBasis,
    status: 'DRAFT',
    refEntityType: autoData.refEntityType,
    refEntityId: String(refEntityId || ''),
    decisionCaseId,
    recipientUserId: autoData.recipientUserId,
    recipientName: autoData.recipientName,
    recipientMaskedPhone: autoData.recipientMaskedPhone,
    structuredPayload: autoData.structuredPayload,
    aiEvidenceSnapshot: autoData.aiEvidenceSnapshot,
    operatorNotes: String(operatorNotes || '').slice(0, 1000),
    retentionYears: catalog.retentionYears,
    retentionUntil,
  });

  if (autoSign) {
    return signAndIssueDocument(String(created._id), adminUser, { dispatchToApp });
  }

  const obj = created.toObject ? created.toObject() : created;
  return { ...obj, id: String(obj._id) };
}

/**
 * Ký số điện tử HMAC-SHA256 + Nối chuỗi băm bất biến SHA-256 + Gửi bản sao điện tử về App Mobile.
 */
async function signAndIssueDocument(docId, adminUser = {}, { dispatchToApp = true } = {}) {
  const doc = await OfficialDocument.findById(docId);
  if (!doc) {
    const err = new Error('Không tìm thấy văn bản cần ký');
    err.statusCode = 404;
    throw err;
  }
  if (doc.status === 'REVOKED') {
    const err = new Error('Không thể ký văn bản đã bị thu hồi');
    err.statusCode = 400;
    throw err;
  }
  const catalog = DOC_TYPE_CATALOG[doc.docType];
  if (adminUser.role && catalog && !catalog.allowedRoles.includes(adminUser.role)) {
    const err = new Error(`Vai trò ${adminUser.role} không có quyền ký ban hành ${doc.docType}`);
    err.statusCode = 403;
    throw err;
  }

  const latestSigned = await OfficialDocument.findOne({
    contentHash: { $ne: null },
    _id: { $ne: doc._id },
  })
    .sort({ 'signedBy.signedAt': -1, createdAt: -1 })
    .lean()
    .catch(() => null);

  const prevHash = latestSigned?.contentHash || 'GENESIS_SAFESOLO_DOC_VAULT';
  const signedAt = new Date();
  const signedBy = {
    adminId: adminUser.id || 'toc-admin',
    name: adminUser.name || 'Trưởng ca Điều phối TOC',
    role: adminUser.role || 'superadmin',
    roleTitle: adminUser.roleTitle || 'Chỉ huy TOC 115',
    badgeNumber: adminUser.badgeNumber || 'TOC-001',
    signedAt,
  };

  const { contentHash, signatureHmac } = computeDocumentHashAndSignature({
    docNumber: doc.docNumber,
    prevHash,
    docType: doc.docType,
    structuredPayload: doc.structuredPayload,
    aiEvidenceSnapshot: doc.aiEvidenceSnapshot,
    signedBy,
  });

  doc.prevHash = prevHash;
  doc.contentHash = contentHash;
  doc.signatureHmac = signatureHmac;
  doc.signedBy = signedBy;
  doc.qrVerifyPath = `/verify-doc/${encodeURIComponent(doc.docNumber)}?sig=${signatureHmac.slice(0, 16)}`;
  doc.status = 'ISSUED_SIGNED';

  if (dispatchToApp && doc.recipientUserId) {
    const entries = dispatchDocumentNotificationToMobile(doc);
    if (entries.length > 0) {
      doc.deliveryLog.push(...entries);
      doc.status = 'DISPATCHED_TO_APP';
    }
  }

  await doc.save();

  await SystemLog.create({
    actionType: 'OFFICIAL_DOCUMENT_SIGNED',
    metadata: {
      docId: String(doc._id),
      docNumber: doc.docNumber,
      docType: doc.docType,
      contentHash,
      actorName: signedBy.name,
      actorRole: signedBy.role,
    },
  }).catch(() => {});

  try {
    const { emitTocEvent } = require('../sockets/tocSocket');
    emitTocEvent('OFFICIAL_DOCUMENT_SIGNED', {
      docId: String(doc._id),
      docNumber: doc.docNumber,
      docType: doc.docType,
      recipientName: doc.recipientName,
      signedBy: signedBy.name,
    });
  } catch (_e) {
    // socket optional
  }

  const out = doc.toObject ? doc.toObject() : doc;
  return { ...out, id: String(out._id) };
}

async function listOfficialDocuments({ docType, status, q, refEntityId, limit = 60 } = {}) {
  const query = {};
  if (docType && docType !== 'ALL' && DOC_TYPE_CATALOG[docType]) {
    query.docType = docType;
  }
  if (status && status !== 'ALL') {
    query.status = status;
  }
  if (refEntityId) {
    query.refEntityId = String(refEntityId);
  }
  if (q && String(q).trim()) {
    const regex = new RegExp(String(q).trim().replace(/[.*+?^${}()|[\]\\]/g, '\\$&'), 'i');
    query.$or = [
      { docNumber: regex },
      { title: regex },
      { recipientName: regex },
      { refEntityId: regex },
    ];
  }

  const safeLimit = Math.min(200, Math.max(1, Number(limit) || 60));
  const docs = await OfficialDocument.find(query)
    .sort({ createdAt: -1 })
    .limit(safeLimit)
    .lean();

  return docs.map((d) => ({ ...d, id: String(d._id) }));
}

async function revokeOfficialDocument(docId, reason, adminUser = {}) {
  const doc = await OfficialDocument.findById(docId);
  if (!doc) {
    const err = new Error('Không tìm thấy văn bản');
    err.statusCode = 404;
    throw err;
  }
  doc.status = 'REVOKED';
  doc.revokedInfo = {
    revokedAt: new Date(),
    revokedByName: adminUser.name || 'Super Admin',
    reason: String(reason || 'Thu hồi theo quyết định của Ban Chỉ Huy TOC').slice(0, 400),
  };
  await doc.save();

  await SystemLog.create({
    actionType: 'OFFICIAL_DOCUMENT_REVOKED',
    metadata: {
      docId: String(doc._id),
      docNumber: doc.docNumber,
      reason: doc.revokedInfo.reason,
      actorName: adminUser.name || 'Super Admin',
    },
  }).catch(() => {});

  const out = doc.toObject ? doc.toObject() : doc;
  return { ...out, id: String(out._id) };
}

/**
 * Kiểm toán toàn vẹn chuỗi băm SHA-256 & chữ ký HMAC-SHA256 cho toàn bộ Kho Văn bản Pháp lý.
 */
async function verifyDocumentVaultChain() {
  const signedDocs = await OfficialDocument.find({ contentHash: { $ne: null } })
    .sort({ 'signedBy.signedAt': 1, createdAt: 1 })
    .lean();

  let expectedPrev = 'GENESIS_SAFESOLO_DOC_VAULT';
  for (let i = 0; i < signedDocs.length; i += 1) {
    const doc = signedDocs[i];
    const { contentHash, signatureHmac } = computeDocumentHashAndSignature({
      docNumber: doc.docNumber,
      prevHash: doc.prevHash,
      docType: doc.docType,
      structuredPayload: doc.structuredPayload,
      aiEvidenceSnapshot: doc.aiEvidenceSnapshot,
      signedBy: doc.signedBy,
    });
    if (doc.prevHash !== expectedPrev || doc.contentHash !== contentHash || doc.signatureHmac !== signatureHmac) {
      return {
        valid: false,
        totalSigned: signedDocs.length,
        checkedCount: i + 1,
        brokenDocNumber: doc.docNumber,
        reason: doc.prevHash !== expectedPrev ? 'BROKEN_PREV_HASH_LINK' : 'CONTENT_OR_HMAC_TAMPERED',
        checkedAt: new Date().toISOString(),
      };
    }
    expectedPrev = doc.contentHash;
  }

  return {
    valid: true,
    totalSigned: signedDocs.length,
    checkedCount: signedDocs.length,
    brokenDocNumber: null,
    reason: 'ALL_SIGNATURES_AND_CHAIN_VALID',
    checkedAt: new Date().toISOString(),
  };
}

/**
 * Xác thực công khai qua mã QR trên tờ A4 (tuyệt đối che dữ liệu cá nhân nhạy cảm).
 */
async function verifyDocumentPublic(docNumber, sigPrefix = '') {
  const doc = await OfficialDocument.findOne({ docNumber: String(docNumber || '').trim() }).lean();
  if (!doc || !doc.contentHash || !doc.signatureHmac) {
    return {
      found: false,
      valid: false,
      status: 'NOT_FOUND',
      messageVi: 'Không tìm thấy văn bản hợp lệ trong Kho Lưu trữ SafeSolo TOC.',
    };
  }

  const { contentHash, signatureHmac } = computeDocumentHashAndSignature({
    docNumber: doc.docNumber,
    prevHash: doc.prevHash,
    docType: doc.docType,
    structuredPayload: doc.structuredPayload,
    aiEvidenceSnapshot: doc.aiEvidenceSnapshot,
    signedBy: doc.signedBy,
  });

  const cryptoOk = doc.contentHash === contentHash && doc.signatureHmac === signatureHmac;
  const sigMatch = !sigPrefix || signatureHmac.startsWith(String(sigPrefix).trim());
  const isRevoked = doc.status === 'REVOKED';
  const valid = cryptoOk && sigMatch && !isRevoked;

  return {
    found: true,
    valid,
    status: isRevoked ? 'REVOKED' : valid ? 'AUTHENTIC_VERIFIED' : 'SIGNATURE_MISMATCH',
    messageVi: isRevoked
      ? `Văn bản đã bị THU HỒI ngày ${new Date(doc.revokedInfo?.revokedAt).toLocaleString('vi-VN')} (${doc.revokedInfo?.reason || ''}).`
      : valid
        ? 'VĂN BẢN ĐIỆN TỬ HỢP LỆ — ĐÃ XÁC THỰC CHỮ KÝ SỐ HMAC-SHA256 & CHUỖI BĂM SHA-256.'
        : 'CẢNH BÁO: Chữ ký điện tử hoặc nội dung văn bản không khớp với bản gốc!',
    documentSummary: {
      docNumber: doc.docNumber,
      docType: doc.docType,
      title: doc.title,
      legalBasis: doc.legalBasis,
      recipientName: doc.recipientName,
      recipientMaskedPhone: doc.recipientMaskedPhone,
      signedByName: doc.signedBy?.name || '',
      signedByRoleTitle: doc.signedBy?.roleTitle || '',
      signedByBadge: doc.signedBy?.badgeNumber || '',
      signedAt: doc.signedBy?.signedAt || null,
      contentHashShort: `${doc.contentHash.slice(0, 16)}...${doc.contentHash.slice(-8)}`,
      retentionYears: doc.retentionYears,
      retentionUntil: doc.retentionUntil,
    },
  };
}

/**
 * Danh sách nguồn dữ liệu thật mới nhất để Smart Auto-Fill Wizard trên /documents chọn 1 chạm.
 */
async function listAutoFillSources() {
  const [incidents, kycDocs, heroes, users] = await Promise.all([
    RescueIncident.find().sort({ createdAt: -1 }).limit(15).select('_id incidentType severityLevel status approxAddress createdAt').lean().catch(() => []),
    KYCDocument.find().sort({ createdAt: -1 }).limit(15).select('_id fullName professionCategory status createdAt').lean().catch(() => []),
    User.find({ isKycVerified: true }).sort({ rescuesCount: -1, updatedAt: -1 }).limit(15).select('_id fullName heroRank professionCategory rescuesCount').lean().catch(() => []),
    User.find({ isActive: { $ne: false } }).sort({ updatedAt: -1 }).limit(15).select('_id fullName status').lean().catch(() => []),
  ]);

  return {
    incidents: incidents.map((i) => ({
      id: String(i._id),
      label: `[${i.severityLevel || 'SOS'}] ${i.incidentType || 'Sự cố'} · ${i.approxAddress || String(i._id).slice(0, 8)} (${i.status})`,
    })),
    kycDocs: kycDocs.map((k) => ({
      id: String(k._id),
      label: `${k.fullName || 'Ứng viên'} · ${k.professionCategory || 'KYC'} (${k.status})`,
    })),
    heroes: heroes.map((h) => ({
      id: String(h._id),
      label: `${h.fullName || 'Hiệp sĩ'} · ${h.heroRank || 'BRONZE'} (${h.rescuesCount || 0} ca)`,
    })),
    users: users.map((u) => ({
      id: String(u._id),
      label: `${u.fullName || 'Người dùng'} (${u.status || 'SAFE'})`,
    })),
  };
}

module.exports = {
  DOC_TYPE_CATALOG,
  computeDocumentHashAndSignature,
  createOfficialDocument,
  signAndIssueDocument,
  listOfficialDocuments,
  revokeOfficialDocument,
  verifyDocumentVaultChain,
  verifyDocumentPublic,
  listAutoFillSources,
};
