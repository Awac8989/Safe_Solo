const crypto = require('crypto');
const mongoose = require('mongoose');

const MlTelemetryRecordSchema = new mongoose.Schema(
  {
    _id: { type: String, default: () => crypto.randomUUID() },
    modelId: {
      type: String,
      enum: [
        'ML0_VITALS',
        'ML1_FALL_5CLASS',
        'ML2_JOURNEY',
        'ML3_WELLNESS_DRIFT',
        'ML4_DISPATCH_ETA',
        'ML5_AMBUSH_FRAUD',
      ],
      required: true,
      index: true,
    },
    modelVersion: { type: String, default: 'safesolo-ml-v37' },
    sourceRuntime: {
      type: String,
      enum: ['EDGE_TFLITE_C', 'EDGE_DART_MLP', 'SERVER_NODE_ML'],
      default: 'SERVER_NODE_ML',
    },
    entityType: {
      type: String,
      enum: ['INCIDENT', 'USER', 'JOURNEY', 'HERO_DISPATCH', 'KYC', 'ESCROW'],
      required: true,
      index: true,
    },
    entityId: { type: String, required: true, index: true },
    userId: { type: String, default: null, index: true },
    subjectName: { type: String, default: '' },
    // Snapshot dữ liệu đầu vào sau khi xử lý & làm sạch (không chứa PII nhạy cảm)
    rawFeatureSummary: { type: mongoose.Schema.Types.Mixed, default: {} },
    dataQuality: {
      completenessPct: { type: Number, default: 100 },
      imputedFields: { type: [String], default: [] },
      guardsTriggered: { type: [String], default: [] },
      sanitizedOk: { type: Boolean, default: true },
    },
    // Kết quả suy luận & giải thích XAI
    predictedLabel: { type: String, required: true },
    predictedScore: { type: Number, default: 0 },
    xaiTopDrivers: { type: [mongoose.Schema.Types.Mixed], default: [] },
    latencyMs: { type: Number, default: 0 },
    // Kết quả thực tế (vd: actualEtaMin sau khi Hiệp sĩ tới nơi) & Gán nhãn HITL từ Admin TOC
    actualOutcome: { type: mongoose.Schema.Types.Mixed, default: null },
    hitlStatus: {
      type: String,
      enum: ['UNVERIFIED', 'CONFIRMED_TRUE', 'FALSE_POSITIVE', 'MISSED_NEGATIVE', 'ADMIN_OVERRIDE'],
      default: 'UNVERIFIED',
      index: true,
    },
    hitlGroundTruthLabel: { type: String, default: null },
    hitlNote: { type: String, default: '' },
    labeledByAdminId: { type: String, default: null },
    labeledByAdminName: { type: String, default: null },
    labeledAt: { type: Date, default: null },
  },
  {
    timestamps: true,
    versionKey: false,
  },
);

MlTelemetryRecordSchema.index({ modelId: 1, createdAt: -1 });
MlTelemetryRecordSchema.index({ entityId: 1, modelId: 1, createdAt: -1 });

module.exports =
  mongoose.models.MlTelemetryRecord ||
  mongoose.model('MlTelemetryRecord', MlTelemetryRecordSchema);
