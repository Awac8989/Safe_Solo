const crypto = require('crypto');
const mongoose = require('mongoose');

const AdminDecisionCaseSchema = new mongoose.Schema(
  {
    _id: { type: String, default: () => crypto.randomUUID() },
    caseCode: { type: String, required: true, unique: true, index: true },
    caseType: {
      type: String,
      enum: [
        'SOS_DISPATCH',
        'AMBUSH_FRAUD_REVIEW',
        'KYC_APPROVAL',
        'ESCROW_COLLUSION',
        'WELFARE_INTERVENTION',
        'SAFETY_REPORT',
      ],
      required: true,
      index: true,
    },
    refEntityType: { type: String, required: true },
    refEntityId: { type: String, required: true, index: true },
    subjectUserId: { type: String, default: null, index: true },
    subjectName: { type: String, default: '' },
    urgencyScore: { type: Number, default: 50, min: 0, max: 100 },
    severity: {
      type: String,
      enum: ['CRITICAL', 'HIGH', 'MEDIUM', 'LOW'],
      default: 'MEDIUM',
    },
    // Phán đoán tổng hợp từ các mô hình ML + XAI + Sàn an toàn cứng
    aiAssessment: {
      primaryModels: { type: [String], default: [] },
      recommendedAction: { type: String, default: '' },
      confidence: { type: Number, default: 0 },
      summaryVi: { type: String, default: '' },
      xaiTopDrivers: { type: [mongoose.Schema.Types.Mixed], default: [] },
      hardGuardrails: { type: [String], default: [] },
    },
    // Phán quyết chính thức của cán bộ trực ca TOC (HITL)
    adminDecision: {
      status: {
        type: String,
        enum: ['PENDING', 'ACCEPTED_AI', 'MODIFIED_OVERRIDE', 'DISMISSED'],
        default: 'PENDING',
        index: true,
      },
      chosenAction: { type: String, default: '' },
      justification: { type: String, default: '' },
      decidedById: { type: String, default: null },
      decidedByName: { type: String, default: null },
      decidedByRole: { type: String, default: null },
      decidedByBadge: { type: String, default: null },
      decidedAt: { type: Date, default: null },
    },
    executionResult: {
      executedOk: { type: Boolean, default: false },
      summaryVi: { type: String, default: '' },
      affectedEntities: { type: mongoose.Schema.Types.Mixed, default: {} },
    },
    officialDocumentId: { type: String, default: null },
    officialDocumentNumber: { type: String, default: null },
  },
  {
    timestamps: true,
    versionKey: false,
  },
);

AdminDecisionCaseSchema.index({ createdAt: -1 });

module.exports =
  mongoose.models.AdminDecisionCase ||
  mongoose.model('AdminDecisionCase', AdminDecisionCaseSchema);
