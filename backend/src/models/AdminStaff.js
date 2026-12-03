const crypto = require('crypto');
const mongoose = require('mongoose');

const AdminStaffSchema = new mongoose.Schema(
  {
    _id: { type: String, default: () => crypto.randomUUID() },
    name: { type: String, required: true, trim: true },
    email: { type: String, required: true, unique: true, lowercase: true, trim: true, index: true },
    role: {
      type: String,
      enum: ['superadmin', 'dispatcher', 'moderator'],
      default: 'dispatcher',
      index: true,
    },
    roleTitle: { type: String, default: 'Điều phối viên TOC', trim: true },
    badgeNumber: { type: String, default: '', trim: true },
    passwordHash: { type: String, required: true },
    isActive: { type: Boolean, default: true, index: true },
    lastLoginAt: { type: Date, default: null },
    createdBy: { type: String, default: 'superadmin' },
  },
  {
    timestamps: true,
    versionKey: false,
  },
);

module.exports =
  mongoose.models.AdminStaff || mongoose.model('AdminStaff', AdminStaffSchema);
