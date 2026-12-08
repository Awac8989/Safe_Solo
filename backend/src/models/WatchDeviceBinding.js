const mongoose = require('mongoose');

const watchDeviceBindingSchema = new mongoose.Schema(
  {
    deviceId: {
      type: String,
      required: true,
      unique: true,
      index: true,
    },
    deviceModel: {
      type: String,
      default: 'Samsung Galaxy Watch 5 (SM-R900)',
    },
    paired: {
      type: Boolean,
      default: false,
    },
    pairedUserId: {
      type: String,
      default: null,
      index: true,
    },
    pairedAt: {
      type: Date,
      default: null,
    },
    lockMode: {
      type: String,
      default: 'EXCLUSIVE_1_TO_1',
    },
    watchAuthToken: {
      type: String,
      default: null,
    },
    watchAuthTokenHash: {
      type: String,
      default: null,
      index: true,
    },
    latestVitals: {
      type: mongoose.Schema.Types.Mixed,
      default: null,
    },
    pendingWatchCommands: {
      type: [mongoose.Schema.Types.Mixed],
      default: [],
    },
    pendingPhoneCommands: {
      type: [mongoose.Schema.Types.Mixed],
      default: [],
    },
    medicalProfile: {
      type: mongoose.Schema.Types.Mixed,
      default: null,
    },
  },
  {
    timestamps: true,
  }
);

module.exports = mongoose.model('WatchDeviceBinding', watchDeviceBindingSchema);
