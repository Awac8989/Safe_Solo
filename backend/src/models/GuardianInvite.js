const crypto = require('crypto');
const mongoose = require('mongoose');

const GuardianInviteSchema = new mongoose.Schema(
  {
    _id: { type: String, default: () => crypto.randomUUID() },
    inviteCode: {
      type: String,
      required: true,
      unique: true,
      index: true,
      default: () => crypto.randomBytes(5).toString('hex').toUpperCase(),
    },
    inviterUserId: { type: String, required: true, index: true },
    inviterName: { type: String, required: true, trim: true },
    relationHint: { type: String, trim: true, default: 'Người thân' },
    customNote: { type: String, trim: true, default: '' },
    status: {
      type: String,
      enum: ['PENDING', 'ACCEPTED', 'EXPIRED', 'REVOKED'],
      default: 'PENDING',
      index: true,
    },
    acceptedByName: { type: String, default: '' },
    acceptedByPhone: { type: String, default: '' },
    acceptedRelation: { type: String, default: '' },
    acceptedAt: { type: Date, default: null },
    expiresAt: {
      type: Date,
      required: true,
      default: () => new Date(Date.now() + 7 * 24 * 3600 * 1000),
    },
  },
  {
    timestamps: true,
    versionKey: false,
  },
);

module.exports = mongoose.model('GuardianInvite', GuardianInviteSchema);
