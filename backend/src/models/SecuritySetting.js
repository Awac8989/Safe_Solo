const mongoose = require('mongoose');

const SecuritySettingSchema = new mongoose.Schema(
  {
    userId: { type: String, required: true, unique: true, index: true },
    stealthMode: { type: Boolean, default: false },
    autoWipeDays: { type: Number, default: 0 },
    encryptionEnabled: { type: Boolean, default: true },
    lastAutoWipeDueAt: { type: Date, default: null },
    // Nhóm 49: Tự đặt PIN Máy tính Ẩn & Khôi phục Gmail OTP + Vân tay ngoại tuyến
    pinHint: { type: String, default: '', maxlength: 80 },
    allowBiometricRecovery: { type: Boolean, default: true },
    pinUpdatedAt: { type: Date, default: null },
    pinRecoveryOtpHash: { type: String, default: '' },
    pinRecoveryOtpExpiresAt: { type: Date, default: null },
    pinRecoveryOtpSentAt: { type: Date, default: null },
    pinRecoveryAttempts: { type: Number, default: 0 },
  },
  {
    timestamps: true,
    versionKey: false,
  },
);

module.exports = mongoose.models.SecuritySetting || mongoose.model('SecuritySetting', SecuritySettingSchema);
