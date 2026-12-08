const crypto = require('crypto');
const mongoose = require('mongoose');

const ChatStreakSchema = new mongoose.Schema(
  {
    currentStreak: { type: Number, default: 0 },
    longestStreak: { type: Number, default: 0 },
    totalActiveDays: { type: Number, default: 0 },
    togetherSince: { type: Date, default: null },
    lastCompletedDay: { type: String, default: '' },
    todayDay: { type: String, default: '' },
    todaySenders: { type: [String], default: [] },
    activeDaysHistory: { type: [String], default: [] },
    freezesRemaining: { type: Number, default: 1 },
    lastFreezeResetMonth: { type: String, default: '' },
    lastFreezeUsedDay: { type: String, default: '' },
    lastBrokenStreak: { type: Number, default: 0 },
    lastMilestone: { type: Number, default: 0 },
  },
  { _id: false },
);

const ChatRoomSchema = new mongoose.Schema(
  {
    _id: { type: String, default: () => crypto.randomUUID() },
    roomType: { type: String, enum: ['DIRECT', 'INCIDENT', 'GROUP'], default: 'INCIDENT' },
    title: { type: String, default: '' },
    incidentId: { type: String, default: null, index: true },
    participantIds: { type: [String], default: [], index: true },
    responderIds: { type: [String], default: [] },
    status: { type: String, enum: ['ACTIVE', 'READ_ONLY'], default: 'ACTIVE' },
    lastReadAtByUser: { type: Map, of: Date, default: () => ({}) },
    pinnedMessageIds: { type: [String], default: [] },
    themeId: { type: String, default: 'safesolo_emerald' },
    streak: { type: ChatStreakSchema, default: () => ({}) },
    metadata: { type: mongoose.Schema.Types.Mixed, default: null },
    closedAt: { type: Date, default: null },
  },
  {
    timestamps: true,
    versionKey: false,
  },
);

ChatRoomSchema.index({ participantIds: 1, roomType: 1, updatedAt: -1 });

module.exports = mongoose.models.ChatRoom || mongoose.model('ChatRoom', ChatRoomSchema);
