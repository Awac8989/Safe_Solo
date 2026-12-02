const crypto = require('crypto');
const mongoose = require('mongoose');

const SoloCareChatLogSchema = new mongoose.Schema(
  {
    _id: { type: String, default: () => crypto.randomUUID() },
    userId: { type: String, required: true, index: true },
    role: { type: String, enum: ['user', 'assistant'], required: true },
    mode: {
      type: String,
      enum: ['COMPANION', 'WOUND', 'MEDICATION'],
      default: 'COMPANION',
    },
    content: { type: String, required: true, trim: true },
    imageUrl: { type: String, default: null },
    triageLevel: {
      type: String,
      enum: ['NONE', 'GREEN_HOME_CARE', 'YELLOW_SEE_DOCTOR_24H', 'RED_CALL_115_NOW'],
      default: 'NONE',
    },
    triageTitle: { type: String, default: '' },
    allergyWarning: { type: String, default: '' },
    careChecklist: { type: [String], default: [] },
    followUpSuggestions: { type: [String], default: [] },
    suggestBreathing: { type: Boolean, default: false },
    suggest115: { type: Boolean, default: false },
  },
  {
    timestamps: true,
    versionKey: false,
  },
);

SoloCareChatLogSchema.index({ userId: 1, createdAt: -1 });

module.exports =
  mongoose.models.SoloCareChatLog ||
  mongoose.model('SoloCareChatLog', SoloCareChatLogSchema);
