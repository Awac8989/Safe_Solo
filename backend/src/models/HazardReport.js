const crypto = require('crypto');
const mongoose = require('mongoose');
const {
  computeDefaultExpiresAt,
  getCategoryPolicy,
  isValidCoord,
} = require('../services/hazardPolicy');

const HazardReportSchema = new mongoose.Schema(
  {
    _id: { type: String, default: () => crypto.randomUUID() },
    userId: { type: String, required: true, index: true },
    authorName: { type: String, default: 'Hiệp sĩ SafeSolo' },
    title: { type: String, required: true, trim: true },
    description: { type: String, default: '', trim: true },
    category: {
      type: String,
      enum: [
        'DARK_ROAD',
        'SUSPICIOUS_PERSON',
        'ROAD_HAZARD',
        'FLOOD', 'FLOODING',
        'LANDSLIDE',
        'CRITICAL_DANGER',
        'CRIME_HOTSPOT',
        'ELEVATOR_COLLAPSE',
        'WATER_SUBMERSION_RISK',
        'MARITIME_DRIFT',
        'MOUNTAIN_FREEZE',
        'STORM_SURGE',
        'ACCIDENT',
        'OTHER',
      ],
      default: 'DARK_ROAD',
      index: true,
    },
    isAdminBroadcast: { type: Boolean, default: false },
    lat: { type: Number, required: true },
    lng: { type: Number, required: true },
    location: {
      type: {
        type: String,
        enum: ['Point'],
        default: 'Point',
      },
      coordinates: {
        type: [Number],
        default: undefined,
      },
    },
    address: { type: String, default: '' },
    status: {
      type: String,
      enum: ['ACTIVE', 'RESOLVED', 'EXPIRED', 'VERIFIED_HIGH_RISK_BLACKSPOT'],
      default: 'ACTIVE',
      index: true,
    },
    isAnonymous: { type: Boolean, default: false },
    confirmCount: { type: Number, default: 1 },
    resolvedCount: { type: Number, default: 0 },
    upvotedUserIds: [{ type: String }],
    resolvedUserIds: [{ type: String }],
    reporterLocation: {
      type: {
        lat: { type: Number },
        lng: { type: Number },
        accuracyMeters: { type: Number },
        capturedAt: { type: Date },
      },
      default: null,
      _id: false,
    },
    alertRadiusMeters: { type: Number, default: 500 },
    dedupMergeCount: { type: Number, default: 0 },
    expiresAt: { type: Date, index: true },
    resolvedAt: { type: Date, default: null },
    timemarkPhotoUrl: { type: String, default: '' },
    timemarkMeta: { type: mongoose.Schema.Types.Mixed, default: null },
    severity: { type: String, default: 'P2_URGENT' },
    victimCount: { type: String, default: '1 người' },
    victimCondition: { type: String, default: '' },
    reportedByPhone: { type: String, default: '' },
  },
  {
    timestamps: true,
    versionKey: false,
  },
);

HazardReportSchema.pre('validate', function syncGeoAndTtl(next) {
  if (isValidCoord(this.lat, this.lng)) {
    this.location = {
      type: 'Point',
      coordinates: [Number(this.lng), Number(this.lat)],
    };
  }
  if (!this.expiresAt) {
    this.expiresAt = computeDefaultExpiresAt(this.category, this.createdAt || new Date());
  }
  if (!Number.isFinite(Number(this.alertRadiusMeters)) || Number(this.alertRadiusMeters) <= 0) {
    this.alertRadiusMeters = getCategoryPolicy(this.category).alertRadiusMeters;
  }
  if (!Array.isArray(this.resolvedUserIds)) {
    this.resolvedUserIds = [];
  }
  if (typeof next === 'function') next();
});

HazardReportSchema.index({ location: '2dsphere' }, { sparse: true });
HazardReportSchema.index({ status: 1, expiresAt: 1, category: 1 });

module.exports =
  mongoose.models.HazardReport || mongoose.model('HazardReport', HazardReportSchema);
