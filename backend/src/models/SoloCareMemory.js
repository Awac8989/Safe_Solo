const crypto = require('crypto');
const mongoose = require('mongoose');

/**
 * Nhóm 47 — Trí nhớ Hội thoại & Phong cách Cá nhân hóa SoloCare AI 4.0.
 * Chỉ lưu thông tin thân thiện không nhạy cảm (biệt danh, phong cách trò chuyện, sở thích)
 * và cho phép người dùng xem/xóa 1 chạm tuân thủ Nghị định 13/2023/NĐ-CP (PDPD).
 */
const SoloCareMemorySchema = new mongoose.Schema(
  {
    _id: { type: String, default: () => crypto.randomUUID() },
    userId: { type: String, required: true, unique: true, index: true },
    preferredNickname: { type: String, default: '', maxlength: 40 },
    personaStyle: {
      type: String,
      enum: ['FUNNY_FRIENDLY', 'WARM_CARE', 'EXPERT_CALM'],
      default: 'FUNNY_FRIENDLY',
    },
    preferences: { type: [String], default: [] },
    lastTopics: { type: [String], default: [] },
    interactionCount: { type: Number, default: 0 },
  },
  {
    timestamps: true,
    versionKey: false,
  },
);

module.exports =
  mongoose.models.SoloCareMemory ||
  mongoose.model('SoloCareMemory', SoloCareMemorySchema);
