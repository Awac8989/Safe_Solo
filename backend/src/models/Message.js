const crypto = require('crypto');
const mongoose = require('mongoose');

const MessageReactionSchema = new mongoose.Schema(
  {
    emoji: { type: String, required: true, maxlength: 16 },
    userId: { type: String, required: true },
    createdAt: { type: Date, default: Date.now },
  },
  { _id: false },
);

const MessageSchema = new mongoose.Schema(
  {
    _id: { type: String, default: () => crypto.randomUUID() },
    roomId: { type: String, required: true, index: true },
    senderId: { type: String, default: null, index: true },
    messageType: {
      type: String,
      enum: [
        'TEXT',
        'AUDIO',
        'SYSTEM',
        'LOCATION',
        'VOICE_NOTE',
        'IMAGE',
        'VIDEO',
        'EXTERNAL_VIDEO',
        'MOMENT_REPLY',
        'CALL_LOG',
        'SAFETY_CARD',
        'SOCIAL_SHARE',
      ],
      required: true,
    },
    content: { type: String, default: '' },
    metadata: { type: mongoose.Schema.Types.Mixed, default: null },
    encryptedPayload: { type: mongoose.Schema.Types.Mixed, default: null },
    encryptionVersion: { type: Number, default: 0 },
    replyToMessageId: { type: String, default: null },
    reactions: { type: [MessageReactionSchema], default: [] },
    isPinned: { type: Boolean, default: false },
    pinnedAt: { type: Date, default: null },
    pinnedBy: { type: String, default: null },
    editedAt: { type: Date, default: null },
    isDeleted: { type: Boolean, default: false },
    deletedAt: { type: Date, default: null },
    createdAt: { type: Date, default: Date.now, index: true },
  },
  {
    timestamps: false,
    versionKey: false,
  },
);

MessageSchema.index({ roomId: 1, createdAt: -1 });
MessageSchema.index({ roomId: 1, senderId: 1, createdAt: -1 });

module.exports = mongoose.models.Message || mongoose.model('Message', MessageSchema);
