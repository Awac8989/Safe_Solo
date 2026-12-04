const crypto = require('crypto');
const mongoose = require('mongoose');

const TocTelegramBindingSchema = new mongoose.Schema(
  {
    _id: { type: String, default: () => crypto.randomUUID() },
    adminId: { type: String, required: true, index: true },
    email: { type: String, required: true, lowercase: true, trim: true, index: true },
    name: { type: String, required: true, trim: true },
    role: {
      type: String,
      enum: ['superadmin', 'dispatcher', 'moderator'],
      required: true,
      index: true,
    },
    roleTitle: { type: String, default: 'Điều phối viên TOC' },
    badgeNumber: { type: String, default: 'TOC-LIVE' },
    telegramChatId: { type: String, required: true, unique: true, index: true },
    telegramUsername: { type: String, default: '' },
    isActive: { type: Boolean, default: true, index: true },
    notifyP1Sos: { type: Boolean, default: true },
    notifySlaBreaches: { type: Boolean, default: true },
    notifyHeroPanic: { type: Boolean, default: true },
    linkedAt: { type: Date, default: Date.now },
    lastCommandAt: { type: Date, default: null },
  },
  {
    timestamps: true,
    versionKey: false,
  },
);

module.exports =
  mongoose.models.TocTelegramBinding ||
  mongoose.model('TocTelegramBinding', TocTelegramBindingSchema);
