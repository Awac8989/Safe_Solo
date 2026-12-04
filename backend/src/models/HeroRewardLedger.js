const crypto = require('crypto');
const mongoose = require('mongoose');

const HeroRewardLedgerSchema = new mongoose.Schema(
  {
    _id: { type: String, default: () => crypto.randomUUID() },
    heroId: { type: String, required: true, index: true },
    incidentId: { type: String, default: null, index: true },
    entryType: {
      type: String,
      enum: [
        'MISSION_MERIT',
        'STIPEND',
        'BADGE_BONUS',
        'CIVIC_CERTIFICATE',
        'FRAUD_CLAWBACK',
      ],
      required: true,
      index: true,
    },
    meritDelta: { type: Number, default: 0 },
    stipendVND: { type: Number, default: 0 },
    score360AtSettlement: { type: Number, default: null },
    reason: { type: String, default: '' },

    status: {
      type: String,
      enum: ['SETTLED', 'ESCROW_PENDING_AUDIT', 'REJECTED_FRAUD'],
      default: 'SETTLED',
      index: true,
    },
    collusionRiskScore: { type: Number, default: 0, min: 0, max: 100 },
    collusionFlags: { type: [String], default: [] },
    escrowReleaseAt: { type: Date, default: null },
    settledAt: { type: Date, default: null },
    auditedBy: { type: String, default: null },
    auditNote: { type: String, default: '' },
    auditedAt: { type: Date, default: null },

    // Chứng nhận Công dân Nghĩa hiệp điện tử có QR + Chữ ký HMAC xác thực công khai
    certificate: {
      certCode: { type: String, default: null, sparse: true, index: true },
      heroName: { type: String, default: '' },
      professionCategory: { type: String, default: '' },
      heroRankAtIssue: { type: String, default: '' },
      verifiedRescuesCount: { type: Number, default: 0 },
      avgScore360: { type: Number, default: 0 },
      totalMeritPoints: { type: Number, default: 0 },
      badgesCount: { type: Number, default: 0 },
      issuedBy: { type: String, default: 'SAFESOLO_TOC' },
      issuedAt: { type: Date, default: null },
      hmacSignature: { type: String, default: null },
    },
  },
  {
    timestamps: true,
    versionKey: false,
  },
);

module.exports =
  mongoose.models.HeroRewardLedger ||
  mongoose.model('HeroRewardLedger', HeroRewardLedgerSchema);
