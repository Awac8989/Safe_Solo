const crypto = require('crypto');
const mongoose = require('mongoose');

const SafetyTimerSessionSchema = new mongoose.Schema(
  {
    _id: { type: String, default: () => crypto.randomUUID() },
    userId: { type: String, required: true, index: true },
    contextType: {
      type: String,
      enum: ['VISITOR_REPAIR', 'APARTMENT_VIEWING', 'FIRST_DATE', 'SOLO_HOME', 'OTHER'],
      default: 'VISITOR_REPAIR',
    },
    contextNote: { type: String, trim: true, default: '' },
    addressLabel: { type: String, trim: true, default: '' },
    lat: { type: Number, default: null },
    lng: { type: Number, default: null },
    durationMinutes: { type: Number, required: true, min: 1, max: 240, default: 30 },
    startedAt: { type: Date, default: Date.now },
    expiresAt: { type: Date, required: true, index: true },
    status: {
      type: String,
      enum: ['ACTIVE', 'SAFE_CLOSED', 'DURESS_TRIGGERED', 'OVERDUE_SOS', 'CANCELLED'],
      default: 'ACTIVE',
      index: true,
    },
    escalatedIncidentId: { type: String, default: null },
    escalatedShareToken: { type: String, default: null },
    closedAt: { type: Date, default: null },
  },
  {
    timestamps: true,
    versionKey: false,
  },
);

module.exports = mongoose.model('SafetyTimerSession', SafetyTimerSessionSchema);
