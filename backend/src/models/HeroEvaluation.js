const crypto = require('crypto');
const mongoose = require('mongoose');

const HeroEvaluationSchema = new mongoose.Schema(
  {
    _id: { type: String, default: () => crypto.randomUUID() },
    incidentId: { type: String, required: true, index: true },
    heroId: { type: String, required: true, index: true },
    victimId: { type: String, default: null, index: true },

    // 1. Đánh giá 4 tiêu chí từ Nạn nhân / Người nhà (trọng số gốc 35%)
    victimRating: {
      responseSpeed: { type: Number, min: 1, max: 5, default: null },
      professionalism: { type: Number, min: 1, max: 5, default: null },
      safetyAndRespect: { type: Number, min: 1, max: 5, default: null },
      communication: { type: Number, min: 1, max: 5, default: null },
      normalizedScore: { type: Number, min: 0, max: 100, default: null },
      tags: { type: [String], default: [] },
      comment: { type: String, default: '' },
      ratedBy: { type: String, default: null },
      ipHash: { type: String, default: null },
      deviceFingerprint: { type: String, default: null },
      ratedAt: { type: Date, default: null },
    },

    // 2. Điểm Telemetry & Kỷ luật SLA khách quan (trọng số gốc 30%)
    telemetryScore: {
      etaScore: { type: Number, default: 80 },
      handshakeBonus: { type: Number, default: 0 },
      checkinComplianceScore: { type: Number, default: 100 },
      clinicalQualityScore: { type: Number, default: 80 },
      total: { type: Number, min: 0, max: 100, default: null },
      computedAt: { type: Date, default: null },
    },

    // 3. Thẩm định Lâm sàng & Quy trình từ Admin TOC (trọng số gốc 20%)
    tocAudit: {
      score: { type: Number, min: 0, max: 100, default: null },
      grade: {
        type: String,
        enum: ['A', 'B', 'C', 'VIOLATION', null],
        default: null,
      },
      notes: { type: String, default: '' },
      auditedBy: { type: String, default: null },
      auditedAt: { type: Date, default: null },
    },

    // 4. Xác nhận Đồng đội Co-Responder / Mentor (trọng số gốc 15%)
    peerEndorsement: {
      score: { type: Number, min: 0, max: 100, default: null },
      probationApproved: { type: Boolean, default: false },
      notes: { type: String, default: '' },
      mentorId: { type: String, default: null },
      submittedAt: { type: Date, default: null },
    },

    finalScore360: { type: Number, min: 0, max: 100, default: null },
    weightsUsed: {
      victim: { type: Number, default: 0 },
      telemetry: { type: Number, default: 0 },
      toc: { type: Number, default: 0 },
      peer: { type: Number, default: 0 },
    },
    probationCreditGranted: { type: Boolean, default: false },
    computedAt: { type: Date, default: null },
  },
  {
    timestamps: true,
    versionKey: false,
  },
);

HeroEvaluationSchema.index({ incidentId: 1, heroId: 1 }, { unique: true });

module.exports =
  mongoose.models.HeroEvaluation ||
  mongoose.model('HeroEvaluation', HeroEvaluationSchema);
