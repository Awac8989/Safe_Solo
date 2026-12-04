const crypto = require('crypto');
const mongoose = require('mongoose');

const OfficialDocumentSchema = new mongoose.Schema(
  {
    _id: { type: String, default: () => crypto.randomUUID() },
    docNumber: { type: String, required: true, unique: true, index: true },
    docType: {
      type: String,
      enum: [
        'BIEN_BAN_BAN_GIAO_115',
        'QUYET_DINH_PHE_DUYET_KYC',
        'GIAY_CHUNG_NHAN_NGHIA_HIEP',
        'BIEN_BAN_XU_LY_GIAN_LAN_SOS',
        'PHIEU_CANH_BAO_Y_TE_CONG_DONG',
        'BAO_CAO_TONG_HOP_CA_TRUC_TOC',
      ],
      required: true,
      index: true,
    },
    title: { type: String, required: true },
    legalBasis: { type: String, required: true },
    status: {
      type: String,
      enum: ['DRAFT', 'ISSUED_SIGNED', 'DISPATCHED_TO_APP', 'ARCHIVED', 'REVOKED'],
      default: 'DRAFT',
      index: true,
    },
    refEntityType: { type: String, default: 'GENERAL' },
    refEntityId: { type: String, default: '', index: true },
    decisionCaseId: { type: String, default: null },
    recipientUserId: { type: String, default: null, index: true },
    recipientName: { type: String, default: '' },
    recipientMaskedPhone: { type: String, default: '' },
    // Nội dung có cấu trúc tự trích xuất từ DB thật (Hồ sơ Y tế Nhóm 36, KYC, Sự cố...)
    structuredPayload: { type: mongoose.Schema.Types.Mixed, default: {} },
    // Phụ lục Phán đoán AI & XAI đính kèm chính thức
    aiEvidenceSnapshot: { type: mongoose.Schema.Types.Mixed, default: null },
    operatorNotes: { type: String, default: '' },
    // Chuỗi băm bất biến & Chữ ký số HMAC-SHA256
    prevHash: { type: String, default: 'GENESIS_SAFESOLO_DOC_VAULT' },
    contentHash: { type: String, default: null, index: true },
    signatureHmac: { type: String, default: null },
    qrVerifyPath: { type: String, default: '' },
    signedBy: {
      adminId: { type: String, default: null },
      name: { type: String, default: '' },
      role: { type: String, default: '' },
      roleTitle: { type: String, default: '' },
      badgeNumber: { type: String, default: '' },
      signedAt: { type: Date, default: null },
    },
    retentionYears: { type: Number, default: 10 },
    retentionUntil: { type: Date, default: null },
    deliveryLog: {
      type: [
        {
          channel: { type: String, required: true },
          status: { type: String, required: true },
          deliveredAt: { type: Date, default: Date.now },
          note: { type: String, default: '' },
        },
      ],
      default: [],
    },
    revokedInfo: {
      revokedAt: { type: Date, default: null },
      revokedByName: { type: String, default: null },
      reason: { type: String, default: null },
    },
  },
  {
    timestamps: true,
    versionKey: false,
  },
);

OfficialDocumentSchema.index({ docType: 1, createdAt: -1 });
OfficialDocumentSchema.index({ status: 1, createdAt: -1 });

module.exports =
  mongoose.models.OfficialDocument ||
  mongoose.model('OfficialDocument', OfficialDocumentSchema);
