const crypto = require('crypto');
const mongoose = require('mongoose');

const WorkoutSessionSchema = new mongoose.Schema(
  {
    _id: { type: String, default: () => crypto.randomUUID() },
    userId: { type: String, required: true, index: true },
    activityType: {
      type: String,
      enum: ['RUN', 'WALK', 'CYCLE'],
      default: 'RUN',
      index: true,
    },
    startedAt: { type: Date, required: true, default: Date.now },
    endedAt: { type: Date, required: true, default: Date.now },
    durationSec: { type: Number, required: true, min: 1 },
    steps: { type: Number, default: 0, min: 0 },
    distanceKm: { type: Number, default: 0, min: 0 },
    calories: { type: Number, default: 0, min: 0 },
    avgPaceMinPerKm: { type: Number, default: 0, min: 0 },
    avgHeartRate: { type: Number, default: 0, min: 0 },
    maxHeartRate: { type: Number, default: 0, min: 0 },
    areaLabel: { type: String, default: '', maxlength: 120 },
    safetyShieldUsed: { type: Boolean, default: true },
    antiCheatFlag: {
      flagged: { type: Boolean, default: false },
      reason: { type: String, default: '' },
    },
    sharedPostId: { type: String, default: '' },
    dayKey: { type: String, required: true, index: true },
  },
  {
    timestamps: true,
    versionKey: false,
  },
);

WorkoutSessionSchema.index({ userId: 1, startedAt: -1 });
WorkoutSessionSchema.index({ dayKey: 1, userId: 1 });

module.exports =
  mongoose.models.WorkoutSession || mongoose.model('WorkoutSession', WorkoutSessionSchema);
