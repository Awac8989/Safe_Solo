const crypto = require('crypto');
const mongoose = require('mongoose');

const KYCDocumentSchema = new mongoose.Schema(
  {
    _id: { type: String, default: () => crypto.randomUUID() },
    userId: { type: String, required: true, index: true },

    // Lớp 1: eKYC Định danh pháp lý CCCD gắn chip
    frontImageUrl: { type: String, required: true },
    backImageUrl: { type: String, required: true },
    selfieImageUrl: { type: String, default: null },
    faceMatchPercentage: { type: Number, default: 0 },
    livenessVerified: { type: Boolean, default: false },

    // Lớp 2: Bằng cấp & Thẻ ngành Chuyên môn bắt buộc (Y tá, Công an, Cứu hỏa, Thám hiểm)
    professionCategory: {
      type: String,
      enum: [
        'MEDICAL_NURSE',        // Y tá, Điều dưỡng, Bác sĩ, Paramedic
        'POLICE_SECURITY',       // Công an, Cảnh sát, Lực lượng an ninh
        'FIRE_RESCUE',          // Cảnh sát PCCC & Cứu nạn cứu hộ chuyên nghiệp
        'WILDERNESS_EXPLORER',  // Nhà thám hiểm, Cứu hộ dã ngoại (WFR), Leo núi sinh tồn
        'RED_CROSS_FIRST_AID',  // Tình nguyện viên sơ cấp cứu Chữ Thập Đỏ đạt chuẩn
        'COMMUNITY_VOLUNTEER',  // Nhóm 35: Tình nguyện viên cộng đồng (Tier B - Tập sự kèm cặp)
        'UNQUALIFIED_CIVILIAN', // Chưa có bằng cấp chuyên môn (không đủ chuẩn thăng hạng)
      ],
      default: 'MEDICAL_NURSE',
      index: true,
    },
    credentialName: {
      type: String,
      required: true,
      default: 'Chứng chỉ Chuyên môn Sơ cấp cứu Ngoại viện',
    },
    credentialNumber: {
      type: String,
      required: true,
      default: 'CERT-0001',
    },
    issuingAuthority: {
      type: String,
      required: true,
      default: 'Bộ Y tế & Trung tâm Cấp cứu 115',
    },
    workingUnit: {
      type: String,
      default: 'Trung tâm Cấp cứu Ngoại viện',
    },
    yearsOfExperience: {
      type: Number,
      default: 3,
    },
    credentialImageUrl: {
      type: String,
      default: null,
    },
    credentialBackImageUrl: {
      type: String,
      default: null,
    },

    // Phân bậc năng lực Hiệp Sĩ (Specialty Tier)
    specialtyTier: {
      type: String,
      enum: [
        'TIER_1_BLS',               // Sơ cứu cơ bản BLS / CPR
        'TIER_2_PHTLS',             // Cứu thương tiền viện PHTLS / Chấn thương
        'TIER_3_MEDIC',             // Bác sĩ / Nhân viên y tế chuyên nghiệp
        'TIER_PARAMEDIC_MEDIC',     // Y tá / Bác sĩ cấp cứu ngoại viện (BLS/ACLS)
        'TIER_POLICE_SECURITY',     // Công an / Cảnh sát trấn áp tội phạm & mã Duress
        'TIER_FIRE_RESCUE',         // Cứu hỏa & Cứu nạn cứu hộ chuyên nghiệp (PCCC)
        'TIER_WILDERNESS_EXPLORER', // Nhà thám hiểm & Cứu nạn địa hình hiểm trở (WFR)
        'TIER_BLS_FIRST_AID',       // Sơ cấp cứu Chữ Thập Đỏ cơ bản
        'TIER_COMMUNITY_VOLUNTEER', // Nhóm 35: Tình nguyện viên cộng đồng đã đào tạo & tập sự (Tier B)
        'UNVERIFIED',               // Chưa đủ điều kiện
      ],
      default: 'TIER_PARAMEDIC_MEDIC',
      index: true,
    },
    skillsList: {
      type: [String],
      default: ['CPR_AED', 'AIRWAY_CHOKING'],
    },
    issueDate: { type: Date, default: () => new Date(Date.now() - 365 * 24 * 3600 * 1000) },
    expiryDate: { type: Date, default: () => new Date(Date.now() + 365 * 24 * 3600 * 1000 * 2), index: true },

    // Lớp 3: Sát hạch kiến thức lý thuyết & tình huống thực địa (AHA / CNCH / Pháp lý)
    theoryExamScore: { type: Number, default: 0 }, // Thang điểm 20 — chỉ chấm phía server
    theoryExamPassed: { type: Boolean, default: false },
    theoryExamTakenAt: { type: Date, default: null },

    // Nhóm 35: Chống giả mạo 4 lớp, Live Challenge Selfie, AI Vision Pre-Screen & Điểm 3 trục theo ngạch
    nationalIdHash: { type: String, default: null, index: true },
    nationalIdLast4: { type: String, default: '' },
    imageHashes: {
      frontHash: { type: String, default: null, index: true },
      backHash: { type: String, default: null, index: true },
      selfieHash: { type: String, default: null, index: true },
      credentialHash: { type: String, default: null, index: true },
    },
    livenessChallenge: {
      code: { type: String, default: null },
      poseInstruction: { type: String, default: '' },
      issuedAt: { type: Date, default: null },
      expiresAt: { type: Date, default: null },
      submittedCode: { type: String, default: null },
      verifiedByAdmin: { type: Boolean, default: false },
    },
    aiPreScreen: {
      riskScore: { type: Number, default: 0 },
      ocrExtractedName: { type: String, default: '' },
      ocrExtractedCertNo: { type: String, default: '' },
      ocrExpiryDate: { type: String, default: '' },
      nameMatch: { type: Boolean, default: true },
      challengeCodeDetected: { type: Boolean, default: false },
      tamperingSignals: { type: [String], default: [] },
      recommendation: {
        type: String,
        enum: ['LIKELY_VALID', 'MANUAL_DOUBLE_CHECK', 'HIGH_FRAUD_RISK', 'NOT_ANALYZED'],
        default: 'NOT_ANALYZED',
      },
      summaryVi: { type: String, default: '' },
      analyzedAt: { type: Date, default: null },
      usedLlm: { type: Boolean, default: false },
    },
    examBreakdown: {
      professionCategory: { type: String, default: null },
      coreDomainScore: { type: Number, default: 0 },
      coreDomainTotal: { type: Number, default: 12 },
      legalSafetyScore: { type: Number, default: 0 },
      legalSafetyTotal: { type: Number, default: 4 },
      antiFraudScore: { type: Number, default: 0 },
      antiFraudTotal: { type: Number, default: 4 },
      totalScore: { type: Number, default: 0 },
      totalQuestions: { type: Number, default: 20 },
      passThreshold: { type: Number, default: 16 },
      criticalSafetyPassed: { type: Boolean, default: false },
      sessionId: { type: String, default: null },
      takenAt: { type: Date, default: null },
    },
    examFailedAttempts: { type: Number, default: 0 },
    examCooldownUntil: { type: Date, default: null },
    adminVerificationChecklist: {
      idAndSelfieMatched: { type: Boolean, default: false },
      credentialVerified: { type: Boolean, default: false },
      unitConfirmed: { type: Boolean, default: false },
      aiFlagsReviewed: { type: Boolean, default: false },
    },

    // Cam kết tuân thủ Điều 87 Luật Khám chữa bệnh 2023 & Giới hạn thẩm quyền
    scopeOfPracticeAgreed: { type: Boolean, default: true },
    scopeOfPracticeAgreedAt: { type: Date, default: Date.now },

    // Trạng thái thẩm định
    status: {
      type: String,
      enum: ['PENDING', 'APPROVED', 'REJECTED', 'EXPIRED'],
      default: 'PENDING',
      index: true,
    },
    submittedAt: { type: Date, default: Date.now },
    reviewedAt: { type: Date, default: null },
    reviewedBy: { type: String, default: null },
    rejectionReason: { type: String, default: null },
  },
  {
    timestamps: true,
    versionKey: false,
  }
);

module.exports =
  mongoose.models.KYCDocument || mongoose.model('KYCDocument', KYCDocumentSchema);
