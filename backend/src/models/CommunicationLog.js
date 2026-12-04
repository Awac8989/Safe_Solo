const crypto = require('crypto');
const mongoose = require('mongoose');

const CommunicationLogSchema = new mongoose.Schema(
  {
    _id: { type: String, default: () => crypto.randomUUID() },
    channel: {
      type: String,
      enum: ['GMAIL', 'TELEGRAM', 'SMS', 'SOCKET'],
      required: true,
      index: true,
    },
    direction: {
      type: String,
      enum: ['OUTBOUND', 'INBOUND_ACTION'],
      default: 'OUTBOUND',
      index: true,
    },
    templateType: {
      type: String,
      enum: [
        'SOS_GUARDIAN',
        'SOS_DURESS_COVERT',
        'HOSPITAL_115_SBAR',
        'OFFICIAL_DOCUMENT',
        'WELFARE_PROACTIVE',
        'SLA_DIGEST',
        'SLA_BREACH_ALERT',
        'ALL_CLEAR',
        'TOC_COMMAND',
        'HERO_DISPATCH',
        'HERO_PANIC',
        'KYC_RESULT',
        'OTP',
        'SECURITY_ALERT',
        'TEST_SCENARIO',
      ],
      default: 'SOS_GUARDIAN',
      index: true,
    },
    recipientRole: {
      type: String,
      enum: ['GUARDIAN', 'TOC_ADMIN', 'HOSPITAL_115', 'HERO', 'USER', 'SYSTEM'],
      default: 'GUARDIAN',
      index: true,
    },
    recipientMasked: { type: String, default: '' },
    recipientTarget: { type: String, default: '' },
    incidentId: { type: String, default: null, index: true },
    docNumber: { type: String, default: null },
    subjectOrPreview: { type: String, default: '' },
    status: {
      type: String,
      enum: [
        'QUEUED',
        'DELIVERED',
        'SANDBOX',
        'FAILED',
        'RETRYING',
        'ACKNOWLEDGED',
        'SKIPPED_DUPLICATE',
        'BLOCKED_BY_DURESS',
      ],
      default: 'QUEUED',
      index: true,
    },
    retryCount: { type: Number, default: 0 },
    latencyMs: { type: Number, default: 0 },
    providerMessageId: { type: String, default: '' },
    dedupKey: { type: String, default: null, index: true },
    ackAction: { type: String, default: null },
    acknowledgedBy: { type: String, default: null },
    acknowledgedAt: { type: Date, default: null },
    errorMessage: { type: String, default: null },
    payloadSnapshot: { type: mongoose.Schema.Types.Mixed, default: null },
    metadata: { type: mongoose.Schema.Types.Mixed, default: {} },
  },
  {
    timestamps: true,
    versionKey: false,
  },
);

CommunicationLogSchema.index({ createdAt: -1 });
CommunicationLogSchema.index({ incidentId: 1, channel: 1, createdAt: -1 });

module.exports =
  mongoose.models.CommunicationLog ||
  mongoose.model('CommunicationLog', CommunicationLogSchema);
