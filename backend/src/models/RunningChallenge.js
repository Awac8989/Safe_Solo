const crypto = require('crypto');
const mongoose = require('mongoose');

const ChallengeParticipantSchema = new mongoose.Schema(
  {
    userId: { type: String, required: true },
    fullName: { type: String, default: 'Thành viên SafeSolo' },
    joinedAt: { type: Date, default: Date.now },
    progressValue: { type: Number, default: 0, min: 0 },
    workoutsCount: { type: Number, default: 0, min: 0 },
    cheersReceived: { type: Number, default: 0, min: 0 },
    lastSyncedAt: { type: Date, default: Date.now },
  },
  { _id: false },
);

const RunningChallengeSchema = new mongoose.Schema(
  {
    _id: { type: String, default: () => crypto.randomUUID() },
    title: { type: String, required: true, maxlength: 120 },
    description: { type: String, default: '', maxlength: 300 },
    creatorId: { type: String, required: true, index: true },
    creatorName: { type: String, default: 'Thành viên SafeSolo' },
    mode: {
      type: String,
      enum: ['STEPS_RACE', 'DISTANCE_RACE', 'COOP_TEAM_GOAL'],
      default: 'STEPS_RACE',
    },
    scope: {
      type: String,
      enum: ['FRIENDS', 'FAMILY', 'COMMUNITY'],
      default: 'FRIENDS',
      index: true,
    },
    targetValue: { type: Number, required: true, min: 1 },
    unit: {
      type: String,
      enum: ['STEPS', 'KM'],
      default: 'STEPS',
    },
    startAt: { type: Date, default: Date.now },
    endAt: {
      type: Date,
      default: () => new Date(Date.now() + 7 * 24 * 60 * 60 * 1000),
    },
    status: {
      type: String,
      enum: ['ACTIVE', 'COMPLETED'],
      default: 'ACTIVE',
      index: true,
    },
    participants: { type: [ChallengeParticipantSchema], default: [] },
  },
  {
    timestamps: true,
    versionKey: false,
  },
);

RunningChallengeSchema.index({ status: 1, scope: 1, endAt: -1 });
RunningChallengeSchema.index({ 'participants.userId': 1, status: 1 });

module.exports =
  mongoose.models.RunningChallenge || mongoose.model('RunningChallenge', RunningChallengeSchema);
