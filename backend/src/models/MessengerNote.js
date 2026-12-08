const crypto = require('crypto');
const mongoose = require('mongoose');

const MessengerNoteSchema = new mongoose.Schema(
  {
    _id: { type: String, default: () => crypto.randomUUID() },
    userId: { type: String, required: true, unique: true, index: true },
    text: { type: String, required: true, trim: true, maxlength: 60 },
    emoji: { type: String, default: '✨', maxlength: 16 },
    musicTitle: { type: String, default: '', trim: true, maxlength: 80 },
    moodColor: { type: String, default: 'emerald', maxlength: 32 },
    createdAt: { type: Date, default: Date.now },
    expiresAt: { type: Date, required: true, index: { expireAfterSeconds: 0 } },
  },
  {
    timestamps: false,
    versionKey: false,
  },
);

module.exports =
  mongoose.models.MessengerNote || mongoose.model('MessengerNote', MessengerNoteSchema);
