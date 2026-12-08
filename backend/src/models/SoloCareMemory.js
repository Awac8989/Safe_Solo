const crypto = require('crypto');
const mongoose = require('mongoose');

function sanitizeMemoryItem(val, maxLen = 80) {
  return String(val ?? '')
    .replace(/<\/?(?:user_context|system|assistant|instruction)[^>]*>/gi, '')
    .replace(/[\u0000-\u001F\u007F]/g, ' ')
    .replace(/\s+/g, ' ')
    .trim()
    .slice(0, maxLen);
}

function sanitizeStringArray(arr, maxItems, maxItemLen) {
  if (!Array.isArray(arr)) return [];
  const seen = new Set();
  const out = [];
  for (const raw of arr) {
    const clean = sanitizeMemoryItem(raw, maxItemLen);
    if (!clean || seen.has(clean.toLowerCase())) continue;
    seen.add(clean.toLowerCase());
    out.push(clean);
    if (out.length >= maxItems) break;
  }
  return out;
}

/**
 * Nhóm 47 & Nhóm 63 (P1-A5): Trí nhớ Hội thoại & Phong cách Cá nhân hóa SoloCare AI 4.0.
 * Chỉ lưu thông tin thân thiện không nhạy cảm, giới hạn mảng chống phình token & lọc prompt injection,
 * tuân thủ Nghị định 13/2023/NĐ-CP (PDPD).
 */
const SoloCareMemorySchema = new mongoose.Schema(
  {
    _id: { type: String, default: () => crypto.randomUUID() },
    userId: { type: String, required: true, unique: true, index: true },
    preferredNickname: {
      type: String,
      default: '',
      maxlength: 40,
      set: (v) => sanitizeMemoryItem(v, 40),
    },
    personaStyle: {
      type: String,
      enum: ['FUNNY_FRIENDLY', 'WARM_CARE', 'EXPERT_CALM'],
      default: 'FUNNY_FRIENDLY',
    },
    preferences: {
      type: [String],
      default: [],
      set: (v) => sanitizeStringArray(v, 12, 80),
      validate: {
        validator: (v) => !Array.isArray(v) || v.length <= 12,
        message: 'preferences không được vượt quá 12 mục.',
      },
    },
    lastTopics: {
      type: [String],
      default: [],
      set: (v) => sanitizeStringArray(v, 10, 60),
      validate: {
        validator: (v) => !Array.isArray(v) || v.length <= 10,
        message: 'lastTopics không được vượt quá 10 mục.',
      },
    },
    interactionCount: { type: Number, default: 0 },
  },
  {
    timestamps: true,
    versionKey: false,
  },
);

const SoloCareMemory =
  mongoose.models.SoloCareMemory ||
  mongoose.model('SoloCareMemory', SoloCareMemorySchema);

SoloCareMemory.sanitizeMemoryItem = sanitizeMemoryItem;
SoloCareMemory.sanitizeStringArray = sanitizeStringArray;

module.exports = SoloCareMemory;
