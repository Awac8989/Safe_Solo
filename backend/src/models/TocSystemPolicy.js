const crypto = require('crypto');
const mongoose = require('mongoose');

const TocSystemPolicySchema = new mongoose.Schema(
  {
    _id: { type: String, default: () => crypto.randomUUID() },
    key: { type: String, default: 'GLOBAL_TOC_POLICY', index: true },
    version: { type: Number, required: true, default: 1 },
    isActive: { type: Boolean, default: true, index: true },
    settings: {
      ml5BuddyPairThreshold: { type: Number, default: 60 },
      ml5AmbushCriticalThreshold: { type: Number, default: 80 },
      ml3AttentionThreshold: { type: Number, default: 0.65 },
      ml3WatchThreshold: { type: Number, default: 0.35 },
      slaP1DispatchSeconds: { type: Number, default: 60 },
      slaKycHours: { type: Number, default: 24 },
      slaEscrowHours: { type: Number, default: 12 },
      defaultDispatchRadiusKm: { type: Number, default: 3.0 },
      piiAutoRedactMinutes: { type: Number, default: 15 },
      autoIssueKycDocument: { type: Boolean, default: true },
    },
    changeReason: { type: String, default: '' },
    diffEntries: {
      type: [
        {
          field: String,
          before: mongoose.Schema.Types.Mixed,
          after: mongoose.Schema.Types.Mixed,
        },
      ],
      default: [],
    },
    updatedBy: {
      adminId: { type: String, default: null },
      name: { type: String, default: 'Hệ thống mặc định' },
      badgeNumber: { type: String, default: 'SYSTEM' },
      role: { type: String, default: 'superadmin' },
    },
  },
  {
    timestamps: true,
    versionKey: false,
  },
);

TocSystemPolicySchema.index({ key: 1, version: -1 });

module.exports =
  mongoose.models.TocSystemPolicy ||
  mongoose.model('TocSystemPolicy', TocSystemPolicySchema);
