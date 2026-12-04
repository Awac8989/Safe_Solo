const User = require('../models/User');
const { AppError } = require('../lib/errors');

class TrustService {
  async calculateAndUpdateTrustScore(volunteerId, rating = 5) {
    const volunteer = await User.findById(volunteerId);
    if (!volunteer) {
      throw new AppError('Volunteer not found', 404);
    }

    const oldCount = Number(volunteer.rescuesCount || 0);
    const oldScore = Number(volunteer.trustScore || 70);

    // 1. Nếu là điểm phạt âm (ví dụ: -20 điểm khi bỏ ca) — thang chuẩn 0-100
    if (rating < 0) {
      volunteer.trustScore = Math.max(0, Number((oldScore + rating).toFixed(2)));
      await volunteer.save();
      return volunteer;
    }

    // 2. Nếu là điểm thưởng nhiệm vụ đặc biệt (Delta > 5, ví dụ +15 hoặc +20 điểm)
    if (rating > 5) {
      volunteer.trustScore = Math.min(100, Number((oldScore + rating).toFixed(2)));
      await volunteer.save();
      return volunteer;
    }

    // 3. Nếu là đánh giá sao (1-5) từ nạn nhân đã được cứu -> quy đổi delta nhỏ trên thang 0-100 (không làm sập điểm về 5!)
    const starDelta = (Number(rating) - 3) * 2; // 5★ -> +4, 4★ -> +2, 3★ -> 0, 2★ -> -2, 1★ -> -4
    volunteer.trustScore = Math.min(
      100,
      Math.max(0, Number((oldScore + starDelta).toFixed(2))),
    );
    await volunteer.save();

    return volunteer;
  }
}

module.exports = new TrustService();
