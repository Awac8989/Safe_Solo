const crypto = require('crypto');
const mongoose = require('mongoose');

const SocialMediaItemSchema = new mongoose.Schema(
  {
    type: { type: String, enum: ['IMAGE', 'VIDEO', 'AUDIO'], required: true },
    url: { type: String, required: true },
    thumbnailUrl: { type: String, default: null },
    mimeType: { type: String, default: '' },
    durationSec: { type: Number, default: 0 },
    width: { type: Number, default: 0 },
    height: { type: Number, default: 0 },
    sizeBytes: { type: Number, default: 0 },
  },
  { _id: false },
);

const SocialReactionSchema = new mongoose.Schema(
  {
    userId: { type: String, required: true },
    userName: { type: String, default: 'Thành viên SafeSolo' },
    type: {
      type: String,
      enum: ['HEART', 'HUG', 'YUMMY', 'MUSIC', 'USEFUL', 'CLAP'],
      default: 'HEART',
    },
    createdAt: { type: Date, default: Date.now },
  },
  { _id: false },
);

const SocialCommentSchema = new mongoose.Schema(
  {
    _id: { type: String, default: () => crypto.randomUUID() },
    userId: { type: String, required: true },
    userName: { type: String, default: 'Thành viên SafeSolo' },
    userAvatar: { type: String, default: null },
    content: { type: String, required: true, maxlength: 600 },
    createdAt: { type: Date, default: Date.now },
  },
  { versionKey: false },
);

const SocialReportSchema = new mongoose.Schema(
  {
    userId: { type: String, required: true },
    reason: { type: String, default: 'Nội dung không phù hợp', maxlength: 300 },
    createdAt: { type: Date, default: Date.now },
  },
  { _id: false },
);

const SocialPostSchema = new mongoose.Schema(
  {
    _id: { type: String, default: () => crypto.randomUUID() },
    authorId: { type: String, required: true, index: true },
    authorName: { type: String, required: true },
    authorAvatar: { type: String, default: null },
    authorRole: { type: String, default: 'USER' },
    authorStatus: { type: String, default: 'SAFE' },

    category: {
      type: String,
      enum: [
        'STATUS',
        'PHOTO',
        'VIDEO',
        'MUSIC',
        'RECIPE',
        'NEWS',
        'ACTIVITY',
        'CHECKIN_STORY',
        'SAFETY_TIP',
      ],
      default: 'STATUS',
      index: true,
    },
    visibility: {
      type: String,
      enum: ['FRIENDS', 'FAMILY', 'COMMUNITY'],
      default: 'FRIENDS',
      index: true,
    },

    title: { type: String, default: '', maxlength: 200 },
    content: { type: String, default: '', maxlength: 3000 },
    mood: { type: String, default: '' },
    tags: { type: [String], default: [] },

    media: { type: [SocialMediaItemSchema], default: [] },

    music: {
      title: { type: String, default: '' },
      artist: { type: String, default: '' },
      coverUrl: { type: String, default: '' },
      sourceUrl: { type: String, default: '' },
      audioUrl: { type: String, default: '' },
      provider: { type: String, default: 'AUDIO' }, // YOUTUBE | SPOTIFY | SOUNDCLOUD | ZINGMP3 | AUDIO | LINK
      durationSec: { type: Number, default: 0 },
    },

    recipe: {
      dishName: { type: String, default: '' },
      prepMinutes: { type: Number, default: 0 },
      cookMinutes: { type: Number, default: 0 },
      servings: { type: Number, default: 1 },
      difficulty: { type: String, enum: ['EASY', 'MEDIUM', 'HARD'], default: 'EASY' },
      ingredients: { type: [String], default: [] },
      steps: { type: [String], default: [] },
      nutritionNote: { type: String, default: '' },
    },

    news: {
      url: { type: String, default: '' },
      headline: { type: String, default: '' },
      summary: { type: String, default: '' },
      sourceName: { type: String, default: '' },
      imageUrl: { type: String, default: '' },
      publishedAt: { type: String, default: '' },
    },

    safetyBadge: {
      type: { type: String, default: '' }, // NIGHT_SHIELD | MORNING_CHECKIN | SAFETY_CAPSULE | SAFE_ARRIVAL
      label: { type: String, default: '' },
    },

    activityCard: {
      activityType: { type: String, enum: ['RUN', 'WALK', 'CYCLE', ''], default: '' },
      distanceKm: { type: Number, default: 0 },
      steps: { type: Number, default: 0 },
      durationSec: { type: Number, default: 0 },
      avgPaceMinPerKm: { type: Number, default: 0 },
      calories: { type: Number, default: 0 },
      avgHeartRate: { type: Number, default: 0 },
      areaLabel: { type: String, default: '', maxlength: 120 },
      safetyShieldUsed: { type: Boolean, default: true },
      workoutSessionId: { type: String, default: '' },
    },

    checkinStory: {
      streakDays: { type: Number, default: 0 },
      vitalityScore: { type: Number, default: 0 },
      stepsToday: { type: Number, default: 0 },
      stepGoal: { type: Number, default: 6000 },
      waterMl: { type: Number, default: 0 },
      waterGoalMl: { type: Number, default: 2000 },
      moodLabel: { type: String, default: '', maxlength: 80 },
      energyLevel: { type: Number, default: 4, min: 1, max: 5 },
    },

    domainEvent: {
      eventType: { type: String, default: '' }, // SAFETY_ALERT | FIRST_AID_TIP | GROUP_RUN | HERO_CAMPAIGN | COMMUNITY_EVENT
      locationLabel: { type: String, default: '', maxlength: 160 },
      scheduledAt: { type: String, default: '', maxlength: 80 },
      priority: { type: String, enum: ['INFO', 'ADVISORY', 'URGENT', ''], default: '' },
      linkedHazardId: { type: String, default: '' },
      rsvps: {
        type: [
          {
            userId: { type: String, required: true },
            userName: { type: String, default: 'Thành viên SafeSolo' },
            status: { type: String, enum: ['GOING', 'INTERESTED'], default: 'GOING' },
            updatedAt: { type: Date, default: Date.now },
          },
        ],
        default: [],
      },
    },

    poll: {
      question: { type: String, default: '', maxlength: 200 },
      options: {
        type: [
          {
            id: { type: String, required: true },
            label: { type: String, required: true, maxlength: 100 },
            voterIds: { type: [String], default: [] },
          },
        ],
        default: [],
      },
      expiresAt: { type: Date, default: null },
    },

    repostOf: {
      postId: { type: String, default: '' },
      authorName: { type: String, default: '' },
      category: { type: String, default: '' },
      snippet: { type: String, default: '', maxlength: 240 },
    },
    repostCount: { type: Number, default: 0 },

    reactions: { type: [SocialReactionSchema], default: [] },
    comments: { type: [SocialCommentSchema], default: [] },
    bookmarkedBy: { type: [String], default: [], index: true },
    reports: { type: [SocialReportSchema], default: [] },
    isHidden: { type: Boolean, default: false, index: true },
  },
  {
    timestamps: true,
    versionKey: false,
  },
);

SocialPostSchema.index({ visibility: 1, isHidden: 1, createdAt: -1 });
SocialPostSchema.index({ authorId: 1, isHidden: 1, createdAt: -1 });
SocialPostSchema.index({ category: 1, isHidden: 1, createdAt: -1 });

module.exports = mongoose.models.SocialPost || mongoose.model('SocialPost', SocialPostSchema);
