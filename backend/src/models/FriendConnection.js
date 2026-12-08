const crypto = require('crypto');
const mongoose = require('mongoose');

const FriendConnectionSchema = new mongoose.Schema(
  {
    _id: { type: String, default: () => crypto.randomUUID() },
    requesterId: { type: String, required: true, index: true },
    recipientId: { type: String, required: true, index: true },
    pairKey: { type: String, required: true, unique: true, index: true },
    status: {
      type: String,
      enum: ['PENDING', 'ACCEPTED', 'REJECTED', 'BLOCKED'],
      default: 'PENDING',
      index: true,
    },
    relationshipType: {
      type: String,
      enum: ['GUARDIAN_SOS', 'CLOSE_FRIEND', 'NEIGHBOR'],
      default: 'CLOSE_FRIEND',
    },
    pendingRelationshipType: {
      type: String,
      enum: ['GUARDIAN_SOS', null],
      default: null,
    },
    pendingUpgradeBy: { type: String, default: null },
    pendingUpgradeAt: { type: Date, default: null },
    connectedVia: {
      type: String,
      enum: ['QR_SCAN', 'SAFE_ID', 'PHONE'],
      default: 'SAFE_ID',
    },
    favoriteByUsers: {
      type: [String],
      default: [],
    },
    note: { type: String, default: '', trim: true, maxlength: 200 },
    acceptedAt: { type: Date, default: null },
  },
  {
    timestamps: true,
    versionKey: false,
  },
);

FriendConnectionSchema.index({ requesterId: 1, status: 1 });
FriendConnectionSchema.index({ recipientId: 1, status: 1 });

module.exports =
  mongoose.models.FriendConnection ||
  mongoose.model('FriendConnection', FriendConnectionSchema);
