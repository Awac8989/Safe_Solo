const KYCDocument = require('../models/KYCDocument');
const User = require('../models/User');
const {
  HERO_TRACKS,
  HERO_RANKS,
  HERO_BADGES_CATALOG,
  getTrackMeta,
  createExamSession,
  gradeExamSession,
} = require('../services/heroCompetencyCatalog');
const {
  createLivenessChallenge,
  checkPostMissionLoitering,
} = require('../services/heroAntiFraudService');
const {
  submitVictim360Evaluation,
  submitPeerEndorsement,
  issueCivicMeritCertificate,
  verifyCivicMeritCertificate,
  getHeroProProfile,
  getHeroLeaderboard,
} = require('../services/heroEvaluationRewardService');
const {
  generateMissionBriefing,
  tacticalAssistantChat,
  startScenarioSimulation,
  submitScenarioDecision,
} = require('../services/heroAiCopilotService');

class HeroProController {
  // GET /api/hero-pro/tracks (Public hoặc Auth)
  async getTracks(_req, res, next) {
    try {
      res.status(200).json({
        success: true,
        data: {
          tracks: Object.values(HERO_TRACKS),
          ranks: HERO_RANKS,
          badges: HERO_BADGES_CATALOG,
        },
      });
    } catch (error) {
      next(error);
    }
  }

  // POST /api/hero-pro/kyc/challenge
  async createKycChallenge(req, res, next) {
    try {
      const userId = req.user?.id || req.user?._id;
      const challenge = createLivenessChallenge();
      await KYCDocument.findOneAndUpdate(
        { userId },
        {
          $set: {
            livenessChallenge: challenge,
          },
          $setOnInsert: {
            userId,
            frontImageUrl: 'PENDING_UPLOAD',
            backImageUrl: 'PENDING_UPLOAD',
            status: 'PENDING',
          },
        },
        { upsert: true, new: true },
      );

      res.status(201).json({
        success: true,
        data: {
          code: challenge.code,
          poseInstruction: challenge.poseInstruction,
          issuedAt: challenge.issuedAt.toISOString(),
          expiresAt: challenge.expiresAt.toISOString(),
        },
      });
    } catch (error) {
      next(error);
    }
  }

  // POST /api/hero-pro/exam/start
  async startAdaptiveExam(req, res, next) {
    try {
      const userId = req.user?.id || req.user?._id;
      const professionCategory = String(req.body?.professionCategory || 'COMMUNITY_VOLUNTEER').toUpperCase();
      const doc = await KYCDocument.findOne({ userId }).lean();

      if (
        doc?.examCooldownUntil &&
        new Date(doc.examCooldownUntil).getTime() > Date.now() &&
        !req.body?.bypassCooldownForTest
      ) {
        const waitMin = Math.max(
          1,
          Math.ceil((new Date(doc.examCooldownUntil).getTime() - Date.now()) / 60000),
        );
        return res.status(429).json({
          success: false,
          code: 'EXAM_COOLDOWN_ACTIVE',
          error: `Bạn vừa trượt sát hạch quá 2 lần liên tiếp. Vui lòng ôn luyện trong Phòng Giả lập AI và thi lại sau ${waitMin} phút.`,
          cooldownUntil: doc.examCooldownUntil,
        });
      }

      const session = createExamSession(userId, professionCategory);
      res.status(201).json({
        success: true,
        data: session,
      });
    } catch (error) {
      next(error);
    }
  }

  // POST /api/hero-pro/exam/submit
  async submitAdaptiveExam(req, res, next) {
    try {
      const userId = req.user?.id || req.user?._id;
      const { sessionId, answers } = req.body || {};
      if (!sessionId || !Array.isArray(answers)) {
        return res.status(400).json({
          success: false,
          error: 'Vui lòng cung cấp sessionId và danh sách đáp án (answers).',
        });
      }

      const graded = gradeExamSession(userId, sessionId, answers);
      const existing = await KYCDocument.findOne({ userId }).lean();
      const nextFailedAttempts = graded.isPassed
        ? 0
        : Number(existing?.examFailedAttempts || 0) + 1;
      const nextCooldownUntil =
        !graded.isPassed && nextFailedAttempts >= 2
          ? new Date(Date.now() + 30 * 60 * 1000)
          : null;

      const track = getTrackMeta(graded.professionCategory);
      await KYCDocument.findOneAndUpdate(
        { userId },
        {
          $set: {
            professionCategory: track.code,
            specialtyTier: track.specialtyTier,
            theoryExamScore: graded.totalScore,
            theoryExamPassed: graded.isPassed,
            theoryExamTakenAt: graded.takenAt,
            examBreakdown: {
              professionCategory: graded.professionCategory,
              coreDomainScore: graded.coreDomainScore,
              coreDomainTotal: graded.coreDomainTotal,
              legalSafetyScore: graded.legalSafetyScore,
              legalSafetyTotal: graded.legalSafetyTotal,
              antiFraudScore: graded.antiFraudScore,
              antiFraudTotal: graded.antiFraudTotal,
              totalScore: graded.totalScore,
              totalQuestions: graded.totalQuestions,
              passThreshold: graded.passThreshold,
              criticalSafetyPassed: graded.criticalSafetyPassed,
              sessionId: graded.sessionId,
              takenAt: graded.takenAt,
            },
            examFailedAttempts: nextFailedAttempts,
            examCooldownUntil: nextCooldownUntil,
          },
          $setOnInsert: {
            userId,
            frontImageUrl: 'PENDING_UPLOAD',
            backImageUrl: 'PENDING_UPLOAD',
            status: 'PENDING',
          },
        },
        { upsert: true, new: true },
      );

      res.status(200).json({
        success: true,
        message: graded.isPassed
          ? `Đạt chuẩn sát hạch ngạch ${track.shortTitle} (${graded.totalScore}/${graded.totalQuestions} điểm)!`
          : !graded.criticalSafetyPassed
            ? `Chưa đạt: Bạn sai ${graded.criticalWrongCount} câu An toàn & Chống Bẫy tử thần (chỉ cho phép sai tối đa 1 câu).`
            : `Chưa đạt ngưỡng ${graded.passThreshold}/${graded.totalQuestions} điểm (${graded.totalScore}/${graded.totalQuestions}).`,
        data: {
          ...graded,
          examFailedAttempts: nextFailedAttempts,
          examCooldownUntil: nextCooldownUntil,
        },
      });
    } catch (error) {
      next(error);
    }
  }

  // POST /api/hero-pro/ai/briefing
  async generateBriefing(req, res, next) {
    try {
      const heroId = req.user?.id || req.user?._id;
      const incidentId = String(req.body?.incidentId || '').trim();
      if (!incidentId) {
        return res.status(400).json({ success: false, error: 'Thiếu incidentId.' });
      }
      const data = await generateMissionBriefing(incidentId, heroId);
      res.status(200).json({ success: true, data });
    } catch (error) {
      next(error);
    }
  }

  // POST /api/hero-pro/ai/tactical-chat
  async tacticalChat(req, res, next) {
    try {
      const heroId = req.user?.id || req.user?._id;
      const incidentId = req.body?.incidentId ? String(req.body.incidentId).trim() : null;
      const data = await tacticalAssistantChat(incidentId, heroId, req.body || {});
      res.status(200).json({ success: true, data });
    } catch (error) {
      next(error);
    }
  }

  // POST /api/hero-pro/ai/simulator/start
  async startSimulator(req, res, next) {
    try {
      const userId = req.user?.id || req.user?._id;
      const user = await User.findById(userId).select('professionCategory').lean();
      const professionCategory =
        req.body?.professionCategory || user?.professionCategory || 'COMMUNITY_VOLUNTEER';
      const difficulty = String(req.body?.difficulty || 'STANDARD').toUpperCase();
      const data = startScenarioSimulation(userId, { professionCategory, difficulty });
      res.status(201).json({ success: true, data });
    } catch (error) {
      next(error);
    }
  }

  // POST /api/hero-pro/ai/simulator/answer
  async answerSimulator(req, res, next) {
    try {
      const userId = req.user?.id || req.user?._id;
      const data = await submitScenarioDecision(userId, req.body || {});
      res.status(200).json({ success: true, data });
    } catch (error) {
      next(error);
    }
  }

  // POST /api/hero-pro/evaluations/victim
  async submitVictimEvaluation(req, res, next) {
    try {
      const victimId = req.user?.id || req.user?._id;
      const ipAddress = req.headers['x-forwarded-for'] || req.socket?.remoteAddress || '';
      const data = await submitVictim360Evaluation({
        ...(req.body || {}),
        victimId,
        ipAddress: String(ipAddress),
      });
      res.status(200).json({ success: true, data });
    } catch (error) {
      next(error);
    }
  }

  // POST /api/hero-pro/evaluations/peer
  async submitPeerEndorsement(req, res, next) {
    try {
      const mentorId = req.user?.id || req.user?._id;
      const data = await submitPeerEndorsement({
        ...(req.body || {}),
        mentorId,
      });
      res.status(200).json({ success: true, data });
    } catch (error) {
      next(error);
    }
  }

  // GET /api/hero-pro/profile/me
  async getMyProfile(req, res, next) {
    try {
      const heroId = req.user?.id || req.user?._id;
      const data = await getHeroProProfile(heroId);
      res.status(200).json({ success: true, data });
    } catch (error) {
      next(error);
    }
  }

  // GET /api/hero-pro/leaderboard
  async getLeaderboard(req, res, next) {
    try {
      const requesterId = req.user?.id || req.user?._id || null;
      const data = await getHeroLeaderboard({
        limit: req.query?.limit,
        track: req.query?.track,
        requesterId,
      });
      res.status(200).json({ success: true, data });
    } catch (error) {
      next(error);
    }
  }

  // POST /api/hero-pro/certificates/issue
  async issueMyCertificate(req, res, next) {
    try {
      const heroId = req.user?.id || req.user?._id;
      const data = await issueCivicMeritCertificate(heroId, 'SAFESOLO_TOC_SELF_REQUEST');
      res.status(201).json({ success: true, data });
    } catch (error) {
      next(error);
    }
  }

  // GET /api/hero-pro/certificates/verify/:certCode (Public verification)
  async verifyCertificate(req, res, next) {
    try {
      const data = await verifyCivicMeritCertificate(req.params.certCode);
      res.status(data.valid ? 200 : 404).json({ success: data.valid, data });
    } catch (error) {
      next(error);
    }
  }

  // POST /api/hero-pro/security/loitering-check (Background location Zero-Trust check)
  async checkLoitering(req, res, next) {
    try {
      const heroId = req.user?.id || req.user?._id;
      const { lat, lng } = req.body || {};
      const data = await checkPostMissionLoitering(heroId, Number(lat), Number(lng));
      res.status(200).json({ success: true, data });
    } catch (error) {
      next(error);
    }
  }
}

module.exports = new HeroProController();
