const crypto = require('crypto');
const mongoose = require('mongoose');

const BreakGlassLogSchema = new mongoose.Schema(
  {
    actorId: { type: String, required: true },
    actorName: { type: String, required: true },
    actorRole: { type: String, required: true },
    incidentId: { type: String, required: true },
    reason: { type: String, required: true },
    openedAt: { type: Date, default: Date.now },
    expiresAt: { type: Date, required: true },
  },
  { _id: false },
);

const VaultSchema = new mongoose.Schema(
  {
    _id: { type: String, default: () => crypto.randomUUID() },
    userId: { type: String, required: true, unique: true, index: true },
    content: { type: mongoose.Schema.Types.Mixed, default: { documents: [], encrypted: true } },
    breakGlassAccessLogs: { type: [BreakGlassLogSchema], default: [] },
    encryptedAt: { type: Date, default: null },
    shreddedAt: { type: Date, default: null },
    releasedAt: { type: Date, default: null },
  },
  {
    timestamps: true,
    versionKey: false,
  },
);

module.exports = mongoose.models.Vault || mongoose.model('Vault', VaultSchema);
