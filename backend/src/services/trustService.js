const User = require('../models/User');
const { AppError } = require('../lib/errors');

/**
 * Nhóm 67: Phân loại bậc tin cậy Hiệp sĩ (0-100) dùng chung cho Radar Dispatch,
 * Bảng xếp hạng và Web Admin TOC.
 */
function computeHeroReliabilityTier(heroDoc = {}) {
  const score = Math.min(100, Math.max(0, Number(heroDoc?.trustScore ?? 70)));
  const activeStrikes = Math.max(0, Number(heroDoc?.heroStrikes || 0));
  const rescuesCount = Math.max(0, Number(heroDoc?.rescuesCount || 0));
  const spoofFlagsCount = Array.isArray(heroDoc?.fraudRiskFlags)
    ? heroDoc.fraudRiskFlags.filter((f) => String(f?.type || '').toUpperCase().includes('GPS')).length
    : Number(heroDoc?.gpsSpoofFlagsCount || 0);

  let tier = 'STANDARD';
  let labelVi = 'Tiêu chuẩn';
  let badgeColor = '#38BDF8';
  if (score >= 92 && activeStrikes === 0) {
    tier = 'ELITE';
    labelVi = 'Tinh nhuệ';
    badgeColor = '#F59E0B';
  } else if (score >= 80 && activeStrikes <= 1) {
    tier = 'TRUSTED';
    labelVi = 'Đáng tin cậy';
    badgeColor = '#10B981';
  } else if (score >= 60) {
    tier = 'STANDARD';
    labelVi = 'Tiêu chuẩn';
    badgeColor = '#38BDF8';
  } else if (score >= 40) {
    tier = 'WATCHLIST';
    labelVi = 'Cần theo dõi';
    badgeColor = '#F97316';
  } else {
    tier = 'SUSPENDED';
    labelVi = 'Tạm đình chỉ';
    badgeColor = '#EF4444';
  }

  return {
    score: Number(score.toFixed(2)),
    tier,
    labelVi,
    badgeColor,
    activeStrikes,
    spoofFlagsCount,
    rescuesCount,
  };
}

class TrustService {
  computeHeroReliabilityTier(heroDoc = {}) {
    return computeHeroReliabilityTier(heroDoc);
  }

  async calculateAndUpdateTrustScore(volunteerId, rating = 5, _options = {}) {
    const volunteer = await User.findById(volunteerId);
    if (!volunteer) {
      throw new AppError('Volunteer not found', 404);
    }

    const numericRating = Number(rating);
    if (!Number.isFinite(numericRating)) {
      return volunteer;
    }

    const oldScore = Number(volunteer.trustScore ?? 70);

    // 1. Nếu là điểm phạt âm (ví dụ: -20 điểm khi bỏ ca) — thang chuẩn 0-100
    if (numericRating < 0) {
      volunteer.trustScore = Math.max(0, Number((oldScore + numericRating).toFixed(2)));
      // Nhóm 67: Bảo vệ nạn nhân — tự động tắt trực chiến nếu điểm uy tín tụt dưới 25
      if (volunteer.trustScore < 25) {
        volunteer.isOnlineForRescue = false;
      }
      await volunteer.save();
      return volunteer;
    }

    // 2. Nếu là điểm thưởng nhiệm vụ đặc biệt (Delta > 5, ví dụ +15 hoặc +20 điểm)
    if (numericRating > 5) {
      volunteer.trustScore = Math.min(100, Number((oldScore + numericRating).toFixed(2)));
      await volunteer.save();
      return volunteer;
    }

    // 3. Nếu là đánh giá sao (1-5) từ nạn nhân đã được cứu -> quy đổi delta nhỏ trên thang 0-100
    const starDelta = (numericRating - 3) * 2; // 5★ -> +4, 4★ -> +2, 3★ -> 0, 2★ -> -2, 1★ -> -4
    volunteer.trustScore = Math.min(
      100,
      Math.max(0, Number((oldScore + starDelta).toFixed(2))),
    );
    if (volunteer.trustScore < 25) {
      volunteer.isOnlineForRescue = false;
    }
    await volunteer.save();

    return volunteer;
  }
}

module.exports = new TrustService();
module.exports.computeHeroReliabilityTier = computeHeroReliabilityTier;
