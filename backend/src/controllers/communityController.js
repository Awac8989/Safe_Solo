const User = require('../models/User');
const ThankYouNote = require('../models/ThankYouNote');
const trustService = require('../services/trustService');
const { sanitizeCrossPartyUser, haversineKm } = require('../lib/utils');
const { getIo } = require('../sockets/socketServer');

function computeHeroRank(rescuesCount = 0) {
  const count = Number(rescuesCount || 0);
  if (count >= 25) return { title: 'Tinh Anh 115', nextTarget: 25, badgeColor: '#F59E0B' };
  if (count >= 12) return { title: 'Hiệp Sĩ Vàng', nextTarget: 25, badgeColor: '#FBBF24' };
  if (count >= 5) return { title: 'Hiệp Sĩ Bạc', nextTarget: 12, badgeColor: '#94A3B8' };
  if (count >= 1) return { title: 'Hiệp Sĩ Đồng Hành', nextTarget: 5, badgeColor: '#34D399' };
  return { title: 'Hiệp Sĩ Tân Binh', nextTarget: 1, badgeColor: '#38BDF8' };
}

function sanitizeHeroPublicProfile(user, extra = {}) {
  const sanitized = sanitizeCrossPartyUser(user) || {};
  const rank = computeHeroRank(sanitized.rescuesCount);
  const cooldownMs = user?.heroCooldownUntil ? new Date(user.heroCooldownUntil).getTime() : 0;
  const quarantinedMs = user?.heroQuarantinedUntil ? new Date(user.heroQuarantinedUntil).getTime() : 0;
  const isInCooldown = cooldownMs > Date.now();
  const isQuarantined = quarantinedMs > Date.now();
  return {
    ...sanitized,
    trust_score: sanitized.trustScore,
    rescues_count: sanitized.rescuesCount,
    is_kyc_verified: sanitized.isKycVerified,
    isOnlineForRescue: Boolean(user?.isOnlineForRescue),
    dutyRadiusKm: Number(user?.dutyRadiusKm || 3),
    heroBio: user?.heroBio || '',
    heroCooldownUntil: user?.heroCooldownUntil || null,
    heroCooldownReason: user?.heroCooldownReason || '',
    heroQuarantinedUntil: user?.heroQuarantinedUntil || null,
    heroQuarantineReason: user?.heroQuarantineReason || '',
    shiftStartedAt: user?.shiftStartedAt || null,
    maxShiftHours: Number(user?.maxShiftHours || 8),
    heroRankTitle: rank.title,
    nextRankTarget: rank.nextTarget,
    rankBadgeColor: rank.badgeColor,
    isInCooldown,
    isQuarantined,
    ...extra,
  };
}

class CommunityController {
  async listHeroes(req, res, next) {
    try {
      const specialty = String(req.query.specialty || 'ALL').trim().toUpperCase();
      const onlineOnly = String(req.query.onlineOnly || 'false').toLowerCase() === 'true';
      const reqLat = req.query.lat != null ? Number(req.query.lat) : null;
      const reqLng = req.query.lng != null ? Number(req.query.lng) : null;

      const filter = {
        isActive: true,
        $or: [
          { isKycVerified: true },
          { isHero: true },
          { isOnlineForRescue: true },
          { rescuesCount: { $gt: 0 } },
        ],
      };

      if (specialty && specialty !== 'ALL') {
        filter.professionCategory = specialty;
      }
      if (onlineOnly) {
        filter.isOnlineForRescue = true;
      }

      const heroes = await User.find(filter)
        .sort({ isOnlineForRescue: -1, rescuesCount: -1, trustScore: -1, updatedAt: -1 })
        .limit(50)
        .lean();

      const heroIds = heroes.map((h) => String(h._id));
      const notesAgg = heroIds.length
        ? await ThankYouNote.aggregate([
            { $match: { volunteerId: { $in: heroIds } } },
            {
              $group: {
                _id: '$volunteerId',
                count: { $sum: 1 },
                avgRating: { $avg: '$rating' },
              },
            },
          ]).catch(() => [])
        : [];
      const notesMap = new Map(notesAgg.map((n) => [String(n._id), n]));

      const enriched = heroes.map((hero) => {
        const stats = notesMap.get(String(hero._id));
        const hLat = hero.lastKnownLocation?.lat ?? hero.lastLat ?? null;
        const hLng = hero.lastKnownLocation?.lng ?? hero.lastLng ?? null;
        let distanceKm = null;
        if (
          Number.isFinite(reqLat) &&
          Number.isFinite(reqLng) &&
          Number.isFinite(hLat) &&
          Number.isFinite(hLng)
        ) {
          distanceKm = Number(haversineKm(reqLat, reqLng, hLat, hLng).toFixed(2));
        }

        const avgRating = stats?.avgRating
          ? Number(stats.avgRating.toFixed(1))
          : Number(Math.min(5, Math.max(4.5, hero.trustScore || 4.8)).toFixed(1));

        return sanitizeHeroPublicProfile(hero, {
          thankYouCount: Number(stats?.count || 0),
          avgRating,
          distanceKm,
        });
      });

      res.json({
        success: true,
        data: enriched,
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * Nhóm 17A: Bật/tắt chế độ Trực chiến Hiệp sĩ + chọn bán kính nhận ca SOS (1–15km)
   */
  async updateDutyStatus(req, res, next) {
    try {
      const userId = req.user?.id;
      if (!userId) {
        return res.status(401).json({ success: false, error: 'Unauthorized' });
      }
      const user = await User.findById(userId);
      if (!user) {
        return res.status(404).json({ success: false, error: 'Không tìm thấy tài khoản' });
      }

      const nextOnline = Boolean(req.body?.isOnlineForRescue);
      const radiusKm = Math.max(1, Math.min(15, Number(req.body?.dutyRadiusKm || user.dutyRadiusKm || 3)));
      const overrideCooldown = Boolean(req.body?.overrideCooldown);
      const cooldownMs = user.heroCooldownUntil ? new Date(user.heroCooldownUntil).getTime() : 0;
      const suspendedMs = user.heroSuspendedUntil ? new Date(user.heroSuspendedUntil).getTime() : 0;
      const quarantinedMs = user.heroQuarantinedUntil ? new Date(user.heroQuarantinedUntil).getTime() : 0;
      const certExpired = user.certificateExpiry && new Date(user.certificateExpiry).getTime() <= Date.now();

      // Nguyên tắc Zero Unqualified Responder + Fatigue Guard + Auto-Quarantine (Nhóm 31)
      if (nextOnline) {
        if (!user.isKycVerified || !user.isHero) {
          return res.status(403).json({
            success: false,
            code: 'KYC_REQUIRED_FOR_DUTY',
            error: 'Bạn cần hoàn tất xác thực KYC & Chứng chỉ Sơ cấp cứu (được TOC phê duyệt) trước khi bật trực chiến Hiệp sĩ.',
          });
        }
        if (suspendedMs > Date.now()) {
          return res.status(403).json({
            success: false,
            code: 'HERO_SUSPENDED',
            error: `Quyền trực chiến Hiệp sĩ của bạn đang tạm đình chỉ${user.heroSuspensionReason ? `: ${user.heroSuspensionReason}` : ''}.`,
          });
        }
        if (quarantinedMs > Date.now()) {
          return res.status(403).json({
            success: false,
            code: 'HERO_QUARANTINED',
            error: `Tài khoản Hiệp sĩ đang tạm khóa kiểm duyệt an toàn${user.heroQuarantineReason ? `: ${user.heroQuarantineReason}` : ''}. Vui lòng chờ TOC xác minh.`,
          });
        }
        if (certExpired) {
          return res.status(403).json({
            success: false,
            code: 'HERO_CERT_EXPIRED',
            error: 'Chứng chỉ chuyên môn của bạn đã hết hạn. Vui lòng cập nhật chứng chỉ mới để tiếp tục trực chiến.',
          });
        }
        // Nhóm 31 Fatigue Guard: KHÔNG cho client tự bypass khóa hồi phục tâm lý 24h (chỉ Admin TOC gỡ được!)
        if (cooldownMs > Date.now()) {
          const remainHours = Math.max(1, Math.ceil((cooldownMs - Date.now()) / (3600 * 1000)));
          return res.status(403).json({
            success: false,
            cooldownWarning: true,
            code: 'HERO_COOLDOWN_LOCKED',
            cooldownRemainingHours: remainHours,
            error: `Bạn đang trong thời gian bắt buộc nghỉ hồi phục tâm lý (còn khoảng ${remainHours} giờ). Chỉ Điều phối viên TOC mới có quyền mở khóa sớm sau khi xác nhận sức khỏe.`,
            data: sanitizeHeroPublicProfile(user),
          });
        }
        // Giới hạn tối đa 3 ca P1 trong 24 giờ chống kiệt sức
        const VolunteerResponse = require('../models/VolunteerResponse');
        const last24h = new Date(Date.now() - 24 * 60 * 60 * 1000);
        const recentCompleted = await VolunteerResponse.countDocuments({
          volunteerId: user._id,
          status: 'COMPLETED',
          updatedAt: { $gte: last24h },
        }).catch(() => 0);
        if (recentCompleted >= 3 && !overrideCooldown) {
          return res.status(200).json({
            success: true,
            fatigueWarning: true,
            missionsLast24h: recentCompleted,
            message: `Bạn đã hoàn thành ${recentCompleted} ca cứu hộ trong 24 giờ qua. Khuyến nghị nghỉ ngơi để đảm bảo an toàn.`,
            data: sanitizeHeroPublicProfile(user),
          });
        }
      }

      user.isOnlineForRescue = nextOnline;
      user.dutyRadiusKm = radiusKm;
      user.shiftStartedAt = nextOnline ? (user.shiftStartedAt || new Date()) : null;
      if (typeof req.body?.heroBio === 'string') {
        user.heroBio = req.body.heroBio.trim().slice(0, 220);
      }
      if (Number.isFinite(Number(req.body?.lat)) && Number.isFinite(Number(req.body?.lng))) {
        const lat = Number(req.body.lat);
        const lng = Number(req.body.lng);
        user.lastKnownLocation = {
          lat,
          lng,
          updatedAt: new Date(),
        };
        user.lastDutyLocation = {
          type: 'Point',
          coordinates: [lng, lat],
        };
      }
      await user.save();

      try {
        const io = getIo();
        if (io) {
          io.to('admin_toc').emit('hero:duty_updated', {
            heroId: String(user._id),
            fullName: user.fullName,
            isOnlineForRescue: user.isOnlineForRescue,
            dutyRadiusKm: user.dutyRadiusKm,
            updatedAt: new Date().toISOString(),
          });
        }
      } catch (_) {}

      return res.json({
        success: true,
        data: sanitizeHeroPublicProfile(user),
      });
    } catch (error) {
      next(error);
    }
  }

  async getHeroProfile(req, res, next) {
    try {
      const volunteerId = req.params.id;

      const hero = await User.findById(volunteerId).lean();
      if (!hero || (!hero.isHero && !hero.isKycVerified && Number(hero.rescuesCount || 0) <= 0)) {
        return res.status(404).json({
          success: false,
          error: 'Volunteer not found',
        });
      }

      const notes = await ThankYouNote.find({ volunteerId })
        .sort({ createdAt: -1 })
        .limit(50)
        .lean();
      const authorIds = [...new Set(notes.map((item) => item.authorId).filter(Boolean))];
      const authors = authorIds.length ? await User.find({ _id: { $in: authorIds } }).lean() : [];
      const authorMap = new Map(authors.map((item) => [item._id, sanitizeHeroPublicProfile(item)]));

      res.json({
        success: true,
        data: {
          ...sanitizeHeroPublicProfile(hero),
          receivedThankYouNotes: notes.map((note) => ({
            ...note,
            id: note._id,
            author: authorMap.get(note.authorId) || null,
          })),
        },
      });
    } catch (error) {
      next(error);
    }
  }

  async postThankYou(req, res, next) {
    try {
      const volunteerId = req.params.id;
      const { content, rating } = req.body;
      const userId = req.user.id;

      if (!content || typeof content !== 'string') {
        return res.status(400).json({
          success: false,
          error: 'Content is required and must be a string',
        });
      }

      if (volunteerId === userId) {
        return res.status(403).json({
          success: false,
          error: 'You cannot post a thank-you note for yourself',
        });
      }

      const volunteer = await User.findById(volunteerId);
      if (!volunteer) {
        return res.status(404).json({
          success: false,
          error: 'Volunteer not found',
        });
      }

      let parsedRating = null;
      if (rating !== undefined) {
        parsedRating = Number(rating);
        if (!Number.isFinite(parsedRating) || parsedRating < 1 || parsedRating > 5) {
          return res.status(400).json({
            success: false,
            error: 'Rating must be a number between 1 and 5',
          });
        }
      }

      // Chặn spam cày điểm Trust Score: chỉ cho phép đánh giá sao khi tác giả thực sự từng được Hiệp sĩ này cứu hộ
      const RescueIncident = require('../models/RescueIncident');
      const existingRescue = await RescueIncident.findOne({
        victimId: userId,
        $or: [
          { assignedVolunteerId: volunteerId },
          { backupVolunteerIds: volunteerId },
        ],
        status: { $in: ['HANDED_OVER_115', 'RESOLVED_SAFE', 'RESOLVED'] },
      }).lean();

      const recentDuplicate = await ThankYouNote.findOne({
        volunteerId,
        authorId: userId,
        createdAt: { $gte: new Date(Date.now() - 24 * 60 * 60 * 1000) },
      }).lean();
      if (recentDuplicate) {
        return res.status(429).json({
          success: false,
          error: 'Bạn đã gửi lời cảm ơn cho Hiệp sĩ này trong 24 giờ qua.',
        });
      }

      const note = await ThankYouNote.create({
        volunteerId,
        authorId: userId,
        content: content.trim(),
        rating: existingRescue ? parsedRating : null,
      });

      if (existingRescue && parsedRating !== null) {
        await trustService.calculateAndUpdateTrustScore(volunteerId, parsedRating);
      }

      const author = await User.findById(userId).lean();
      res.status(201).json({
        success: true,
        data: {
          ...(note.toObject ? note.toObject() : note),
          id: note._id,
          author: author ? sanitizeUser(author) : null,
        },
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * Nhóm 15B: Bảng Tác Động An Toàn Cộng Đồng Khu Vực (dữ liệu thật từ MongoDB)
   */
  async getImpactSummary(_req, res, next) {
    try {
      const HazardReport = require('../models/HazardReport');
      const SafePointAsset = require('../models/SafePointAsset');
      const RescueIncident = require('../models/RescueIncident');

      const [
        verifiedHazardsCount,
        totalHazardsCount,
        readyAedCount,
        totalAedCount,
        completedRescuesCount,
        activeHeroes,
        recentKudosRaw,
      ] = await Promise.all([
        HazardReport.countDocuments({ isVerified: true }).catch(() => 0),
        HazardReport.countDocuments({}).catch(() => 0),
        SafePointAsset.countDocuments({ status: 'READY' }).catch(() => 0),
        SafePointAsset.countDocuments({}).catch(() => 0),
        RescueIncident.countDocuments({ status: 'RESOLVED' }).catch(() => 0),
        User.find({
          isActive: true,
          $or: [{ isKycVerified: true }, { rescuesCount: { $gt: 0 } }],
        })
          .sort({ rescuesCount: -1, trustScore: -1 })
          .limit(5)
          .lean()
          .catch(() => []),
        ThankYouNote.find({}).sort({ createdAt: -1 }).limit(5).lean().catch(() => []),
      ]);

      const totalHeroRescues = activeHeroes.reduce((acc, h) => acc + Number(h.rescuesCount || 0), 0);
      const topContributors = activeHeroes.map((h, idx) => ({
        rank: idx + 1,
        id: String(h._id),
        fullName: h.fullName || 'Hiệp sĩ SafeSolo',
        heroTier: h.heroTier || 'TIER_1_BLS',
        rescuesCount: Number(h.rescuesCount || 0),
        trustScore: Number(h.trustScore || 4.8),
        isKycVerified: Boolean(h.isKycVerified),
      }));

      const recentKudos = recentKudosRaw.map((n) => ({
        id: String(n._id),
        content: n.content,
        rating: n.rating ?? 5,
        createdAt: n.createdAt,
      }));

      res.json({
        success: true,
        data: {
          verifiedHazardsCount,
          totalHazardsCount,
          readyAedCount,
          totalAedCount,
          completedRescuesCount: Math.max(completedRescuesCount, totalHeroRescues),
          activeHeroesCount: activeHeroes.length,
          topContributors,
          recentKudos,
          generatedAt: new Date().toISOString(),
        },
      });
    } catch (error) {
      next(error);
    }
  }

  // ==================== NHÓM 31: TRANG BỊ SẴN SÀNG HIỆP SĨ & CHẶN HIỆP SĨ ====================

  async updateHeroReadiness(req, res, next) {
    try {
      const userId = req.user?.id;
      if (!userId) return res.status(401).json({ success: false, error: 'Unauthorized' });
      const user = await User.findById(userId);
      if (!user) return res.status(404).json({ success: false, error: 'User not found' });

      const allowedVehicles = ['WALK', 'MOTORBIKE', 'CAR'];
      const allowedGear = ['FIRST_AID_KIT', 'TOURNIQUET', 'PORTABLE_AED', 'FLASHLIGHT', 'PPE_GLOVES', 'OXYGEN', 'HELMET'];

      if (req.body?.heroVehicleType && allowedVehicles.includes(String(req.body.heroVehicleType).toUpperCase())) {
        user.heroVehicleType = String(req.body.heroVehicleType).toUpperCase();
      }
      if (Array.isArray(req.body?.heroEquipment)) {
        user.heroEquipment = Array.from(
          new Set(
            req.body.heroEquipment
              .map((g) => String(g).toUpperCase().trim())
              .filter((g) => allowedGear.includes(g)),
          ),
        );
      }
      if (req.body?.maxShiftHours != null) {
        user.maxShiftHours = Math.max(1, Math.min(16, Number(req.body.maxShiftHours) || 8));
      }
      await user.save();
      res.json({
        success: true,
        data: sanitizeHeroPublicProfile(user),
      });
    } catch (error) {
      next(error);
    }
  }

  async blockHero(req, res, next) {
    try {
      const userId = req.user?.id;
      const targetHeroId = String(req.params.id || '').trim();
      if (!userId || !targetHeroId) {
        return res.status(400).json({ success: false, error: 'Invalid hero id' });
      }
      if (String(userId) === targetHeroId) {
        return res.status(400).json({ success: false, error: 'Cannot block yourself' });
      }
      await User.updateOne({ _id: userId }, { $addToSet: { blockedHeroIds: targetHeroId } });
      res.json({
        success: true,
        blockedHeroId: targetHeroId,
        message: 'Đã chặn Hiệp sĩ này khỏi mọi lượt điều phối SOS, tin nhắn và cuộc gọi của bạn.',
      });
    } catch (error) {
      next(error);
    }
  }

  async unblockHero(req, res, next) {
    try {
      const userId = req.user?.id;
      const targetHeroId = String(req.params.id || '').trim();
      await User.updateOne({ _id: userId }, { $pull: { blockedHeroIds: targetHeroId } });
      res.json({ success: true, unblockedHeroId: targetHeroId });
    } catch (error) {
      next(error);
    }
  }

  async listBlockedHeroes(req, res, next) {
    try {
      const user = await User.findById(req.user?.id).select('blockedHeroIds').lean();
      const ids = Array.isArray(user?.blockedHeroIds) ? user.blockedHeroIds : [];
      const docs = ids.length ? await User.find({ _id: { $in: ids } }).lean() : [];
      res.json({
        success: true,
        data: docs.map((d) => sanitizeHeroPublicProfile(d)),
      });
    } catch (error) {
      next(error);
    }
  }
}

module.exports = new CommunityController();
