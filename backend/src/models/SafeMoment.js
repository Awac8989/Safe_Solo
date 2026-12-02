const crypto = require('crypto');
const mongoose = require('mongoose');

const SafeMomentReactionSchema = new mongoose.Schema(
  {
    userId: { type: String, required: true },
    userName: { type: String, default: 'Người thân' },
    emoji: { type: String, required: true },
    createdAt: { type: Date, default: Date.now },
  },
  { _id: false },
);

const SafeMomentReplySchema = new mongoose.Schema(
  {
    id: { type: String, default: () => crypto.randomUUID() },
    userId: { type: String, required: true },
    userName: { type: String, default: 'Người thân' },
    message: { type: String, required: true, trim: true, maxlength: 300 },
    createdAt: { type: Date, default: Date.now },
  },
  { _id: false },
);

const SafeMomentSchema = new mongoose.Schema(
  {
    _id: { type: String, default: () => crypto.randomUUID() },
    userId: { type: String, required: true, index: true },
    authorName: { type: String, default: 'Người thân' },
    avatarUrl: { type: String, default: null },
    mood: { type: String, default: 'calm' },
    locationTag: { type: String, default: '', trim: true },
    visibility: {
      type: String,
      enum: ['ALL_GUARDIANS', 'FAMILY_ONLY'],
      default: 'ALL_GUARDIANS',
    },
    momentType: {
      type: String,
      enum: ['NORMAL_SAFE', 'SAFE_ARRIVAL', 'NEED_CHECK_IN'],
      default: 'NORMAL_SAFE',
      index: true,
    },
    safetySnapshot: {
      batteryLevel: { type: Number, default: null },
      heartRateBpm: { type: Number, default: null },
      approxArea: { type: String, default: '', trim: true },
      lat: { type: Number, default: null },
      lng: { type: Number, default: null },
      verifiedLiveCamera: { type: Boolean, default: false },
      deadmanExtendedTo: { type: Date, default: null },
    },
    autoCheckedIn: { type: Boolean, default: true },
    voiceNoteUrl: { type: String, default: null },
    photoUrl: { type: String, default: null },
    caption: { type: String, default: '', trim: true },
    reactions: { type: [SafeMomentReactionSchema], default: [] },
    replies: { type: [SafeMomentReplySchema], default: [] },
    expiresAt: {
      type: Date,
      default: () => new Date(Date.now() + 7 * 24 * 60 * 60 * 1000), // 7 ngày cho Locket Grid History
      index: { expires: 0 },
    },
  },
  {
    timestamps: true,
    versionKey: false,
  },
);

module.exports =
  mongoose.models.SafeMoment || mongoose.model('SafeMoment', SafeMomentSchema);
