const crypto = require('crypto');
const mongoose = require('mongoose');

const ShiftHandoverLogSchema = new mongoose.Schema(
  {
    _id: { type: String, default: () => crypto.randomUUID() },
    fromSupervisor: {
      id: { type: String, required: true },
      name: { type: String, required: true },
      badgeNumber: { type: String, default: 'TOC-ADMIN' },
      role: { type: String, default: 'dispatcher' },
    },
    toSupervisorName: { type: String, required: true },
    toSupervisorBadge: { type: String, default: 'TOC-SHIFT-NEXT' },
    summary: {
      openIncidentsCount: { type: Number, default: 0 },
      p1CriticalCount: { type: Number, default: 0 },
      unackGuardiansCount: { type: Number, default: 0 },
      inUseAedCount: { type: Number, default: 0 },
      maintenanceAedCount: { type: Number, default: 0 },
      pendingKycCount: { type: Number, default: 0 },
    },
    notes: { type: String, default: '' },
    signedAtIso: { type: String, required: true },
    prevHandoverHash: { type: String, required: true },
    handoverHash: { type: String, required: true, index: true },
  },
  {
    timestamps: true,
    versionKey: false,
  },
);

module.exports =
  mongoose.models.ShiftHandoverLog ||
  mongoose.model('ShiftHandoverLog', ShiftHandoverLogSchema);
