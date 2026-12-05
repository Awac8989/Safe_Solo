const crypto = require('crypto');
const mongoose = require('mongoose');

const SoloCareActionSchema = new mongoose.Schema(
  {
    type: { type: String, required: true },
    label: { type: String, required: true },
    subtitle: { type: String, default: '' },
    params: { type: mongoose.Schema.Types.Mixed, default: {} },
    destructive: { type: Boolean, default: false },
  },
  { _id: false },
);

const SoloCareChatLogSchema = new mongoose.Schema(
  {
    _id: { type: String, default: () => crypto.randomUUID() },
    userId: { type: String, required: true, index: true },
    role: { type: String, enum: ['user', 'assistant'], required: true },
    mode: {
      type: String,
      enum: ['COMPANION', 'WOUND', 'MEDICATION', 'COPILOT'],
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
    contraindications: { type: [String], default: [] },
    followUpSuggestions: { type: [String], default: [] },
    voiceProfile: { type: String, default: 'GENERAL_CARE' },
    clinicalDomain: { type: String, default: 'GENERAL_CARE' },
    spokenScript: { type: String, default: '' },
    protocolReference: { type: String, default: '' },
    personaStyle: { type: String, default: 'FUNNY_FRIENDLY' },
    moodTone: { type: String, default: 'CHEERFUL' },
    matchedTopics: { type: [String], default: [] },
    safetyToneLocked: { type: Boolean, default: false },
    suggestBreathing: { type: Boolean, default: false },
    suggest115: { type: Boolean, default: false },
    actions: { type: [SoloCareActionSchema], default: [] },
    contextSummary: { type: String, default: '' },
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
