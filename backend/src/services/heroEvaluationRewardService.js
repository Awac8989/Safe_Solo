const crypto = require('crypto');
const User = require('../models/User');
const RescueIncident = require('../models/RescueIncident');
const VolunteerResponse = require('../models/VolunteerResponse');
const HeroEvaluation = require('../models/HeroEvaluation');
const HeroRewardLedger = require('../models/HeroRewardLedger');
const ThankYouNote = require('../models/ThankYouNote');
const {
  HERO_RANKS,
  HERO_BADGES_CATALOG,
  getTrackMeta,
} = require('./heroCompetencyCatalog');
const { auditRewardCollusion, hashSensitiveIdentifier } = require('./heroAntiFraudService');
const { AppError } = require('../lib/errors');

// ============================================================================
// NHÓM 35 — ĐÁNH GIÁ CHUYÊN MÔN 360°, CẤP BẬC 6 TẦNG, 8 HUY HIỆU & KHEN THƯỞNG
// ============================================================================

const MERIT_CERT_SECRET =
  process.env.MERIT_CERT_HMAC_SECRET ||
  process.env.SBAR_HMAC_SECRET ||
  process.env.JWT_SECRET ||
  'safesolo-civic-merit-v35';

function computeTelemetrySlaScore(incident, response) {
  let etaScore = 85;
  if (response?.acceptedAt && response?.arrivedAt && response?.etaSeconds) {
    const actualSec =
      (new Date(response.arrivedAt).getTime() - new Date(response.acceptedAt).getTime()) / 1000;
    const ratio = actualSec / Math.max(60, Number(response.etaSeconds));
    if (ratio <= 1.15) etaScore = 100;
    else if (ratio <= 1.5) etaScore = 85;
    else etaScore = 65;
  }

  let handshakeBonus = 0;
  if (incident?.handshake?.verified || incident?.handshake?.breakGlassUnlocked) {
    handshakeBonus = 15;
  }

  let checkinComplianceScore = 100;
  if (response?.safetyAlertOverdue) {
    checkinComplianceScore = 60;
  }

  let clinicalQualityScore = 80;
  const cprQuality = Number(incident?.clinicalAssessment?.cprDetails?.cprQualityScore || 0);
  if (cprQuality > 0) {
    clinicalQualityScore = Math.min(100, Math.max(40, Math.round(cprQuality)));
  } else if (incident?.handoffRecord?.sbarHmacSignature) {
    clinicalQualityScore = 95;
  }

  const rawTotal =
    etaScore * 0.35 +
    checkinComplianceScore * 0.25 +
    clinicalQualityScore * 0.25 +
    (handshakeBonus > 0 ? 100 : 40) * 0.15;

  return {
    etaScore,
    handshakeBonus,
    checkinComplianceScore,
    clinicalQualityScore,
    total: Math.min(100, Math.max(0, Math.round(rawTotal))),
    computedAt: new Date(),
  };
}

function computeWeighted360(evalDoc) {
  const sources = [];
  if (evalDoc.victimRating?.normalizedScore != null) {
    sources.push({ key: 'victim', weight: 0.35, score: Number(evalDoc.victimRating.normalizedScore) });
  }
  if (evalDoc.telemetryScore?.total != null) {
    sources.push({ key: 'telemetry', weight: 0.30, score: Number(evalDoc.telemetryScore.total) });
  }
  if (evalDoc.tocAudit?.score != null) {
    sources.push({ key: 'toc', weight: 0.20, score: Number(evalDoc.tocAudit.score) });
  }
  if (evalDoc.peerEndorsement?.score != null) {
    sources.push({ key: 'peer', weight: 0.15, score: Number(evalDoc.peerEndorsement.score) });
  }

  if (sources.length === 0) {
    return {
      finalScore360: 80,
      weightsUsed: { victim: 0, telemetry: 0, toc: 0, peer: 0 },
    };
  }

  const totalWeight = sources.reduce((sum, s) => sum + s.weight, 0);
  const weightsUsed = { victim: 0, telemetry: 0, toc: 0, peer: 0 };
  let weightedSum = 0;

  for (const s of sources) {
    const normW = s.weight / totalWeight;
    weightsUsed[s.key] = Number(normW.toFixed(3));
    weightedSum += normW * s.score;
  }

  return {
    finalScore360: Math.min(100, Math.max(0, Math.round(weightedSum))),
    weightsUsed,
  };
}

function computeRewardAmounts(incident, heroDoc, score360, isMentorRole = false) {
  const sev = String(incident?.severityLevel || 'P2_URGENT').toUpperCase();
  const baseMerit = sev === 'P1_CRITICAL' ? 50 : sev === 'P3_ASSIST' ? 20 : 35;
  const qualityMultiplier = score360 >= 95 ? 1.35 : score360 >= 85 ? 1.2 : 1.0;

  let roleBonus = 0;
  if (Number(incident?.clinicalAssessment?.cprDetails?.cprQualityScore || 0) >= 75) roleBonus += 15;
  if (incident?.handoffRecord?.sbarHmacSignature) roleBonus += 10;
  if (isMentorRole) roleBonus += 15;
  if (incident?.ambushRisk?.signals?.includes('LATE_NIGHT_WINDOW')) roleBonus += 10;

  const meritDelta = Math.round(baseMerit * qualityMultiplier + roleBonus);

  const rankMeta = HERO_RANKS.find((r) => r.code === (heroDoc?.heroRank || 'BRONZE')) || HERO_RANKS[1];
  const baseStipend = sev === 'P1_CRITICAL' ? 120000 : sev === 'P3_ASSIST' ? 50000 : 80000;
  const stipendVND = Math.min(250000, Math.round(baseStipend * rankMeta.stipendMultiplier));

  return { meritDelta, stipendVND };
}

async function evaluateHeroRankAndBadges(heroId, evidenceIncidentId = null) {
  const hero = await User.findById(heroId);
  if (!hero) return null;

  const [evals, settledLedgers, completedResponses] = await Promise.all([
    HeroEvaluation.find({ heroId: String(heroId), finalScore360: { $ne: null } }).lean(),
    HeroRewardLedger.find({ heroId: String(heroId), status: 'SETTLED' }).lean(),
    VolunteerResponse.find({ volunteerId: String(heroId), status: 'COMPLETED' }).lean(),
  ]);

  const avg360 =
    evals.length > 0
      ? Math.round(evals.reduce((s, e) => s + Number(e.finalScore360 || 0), 0) / evals.length)
      : Number(hero.heroCompetencyAvg || 0);

  const totalMerit = settledLedgers.reduce((s, l) => s + Number(l.meritDelta || 0), 0);
  const effectiveMerit = Math.max(Number(hero.heroMeritPoints || 0), totalMerit);
  const rescuesCount = Math.max(Number(hero.rescuesCount || 0), completedResponses.length);

  // Kiểm tra điều kiện 8 Huy hiệu Thực chứng từ dữ liệu thật
  const existingBadgeCodes = new Set((hero.heroBadges || []).map((b) => b.code));
  const newlyAwarded = [];

  const grantBadge = (code) => {
    if (existingBadgeCodes.has(code)) return;
    const meta = HERO_BADGES_CATALOG.find((b) => b.code === code);
    if (!meta) return;
    existingBadgeCodes.add(code);
    const entry = {
      code: meta.code,
      title: meta.title,
      awardedAt: new Date(),
      evidenceIncidentId: evidenceIncidentId || null,
    };
    hero.heroBadges.push(entry);
    newlyAwarded.push(entry);
  };

  // 1. Bàn tay Vàng CPR (Watch 50Hz CPR quality >= 80%)
  const cprGoodCount = await RescueIncident.countDocuments({
    $or: [{ assignedVolunteerId: String(heroId) }, { backupVolunteerIds: String(heroId) }],
    'clinicalAssessment.cprDetails.cprQualityScore': { $gte: 80 },
  });
  if (cprGoodCount >= 3) grantBadge('GOLDEN_HANDS_CPR');

  // 2. Kỷ luật Thép (Telemetry SLA >= 90 trên >= 5 ca)
  const disciplinedCount = evals.filter((e) => Number(e.telemetryScore?.total || 0) >= 90).length;
  if (disciplinedCount >= 5) grantBadge('IRON_DISCIPLINE');

  // 3. Khiên Đêm Bình An
  const nightGoodCount = await RescueIncident.countDocuments({
    $or: [{ assignedVolunteerId: String(heroId) }, { backupVolunteerIds: String(heroId) }],
    status: { $in: ['RESOLVED', 'RESOLVED_SAFE', 'HANDED_OVER_115'] },
    'ambushRisk.signals': 'LATE_NIGHT_WINDOW',
  });
  if (nightGoodCount >= 3) grantBadge('NIGHT_GUARDIAN');

  // 4. Mắt Thần Chống Bẫy
  const trapReportCount = await RescueIncident.countDocuments({
    'fakeSosReports.reportedBy': String(heroId),
    'fakeSosReports.status': { $in: ['REVIEWED', 'ACTIONED'] },
  });
  if (trapReportCount >= 2) grantBadge('TRAP_SPOTTER');

  // 5. Cầu Nối 115 Chuẩn SBAR
  const sbarCount = await RescueIncident.countDocuments({
    $or: [{ assignedVolunteerId: String(heroId) }, { backupVolunteerIds: String(heroId) }],
    'handoffRecord.sbarHmacSignature': { $ne: null },
  });
  if (sbarCount >= 3) grantBadge('LIFESAVER_115');

  // 6. Người Mở Đường Thiên Tai
  const stormCount = await RescueIncident.countDocuments({
    $or: [{ assignedVolunteerId: String(heroId) }, { backupVolunteerIds: String(heroId) }],
    status: { $in: ['RESOLVED', 'RESOLVED_SAFE', 'HANDED_OVER_115'] },
    incidentType: { $regex: /FLOOD|DISASTER|STORM|WILDERNESS/i },
  });
  if (stormCount >= 2) grantBadge('STORM_BREAKER');

  // 7. Người Dẫn Dắt Tận Tâm (Mentor)
  if (Number(hero.mentoredProbationCount || 0) >= 2) grantBadge('MASTER_MENTOR');

  // 8. Học giả Thực chiến CME (AI Simulator)
  if (Number(hero.aiSimulationsCompleted || 0) >= 3) grantBadge('AI_SCHOLAR');

  // Tính Cấp bậc 6 tầng minh bạch
  let nextRank = hero.heroRank || 'NONE';
  if (hero.isKycVerified || hero.isHero) {
    if (Number(hero.probationMissionsRemaining || 0) > 0) {
      nextRank = 'PROBATION';
    } else {
      nextRank = 'BRONZE';
      if (rescuesCount >= 5 && avg360 >= 82 && effectiveMerit >= 180) nextRank = 'SILVER';
      if (rescuesCount >= 15 && avg360 >= 88 && effectiveMerit >= 550 && Number(hero.cmeCredits || 0) >= 20) {
        nextRank = 'GOLD';
      }
      if (rescuesCount >= 35 && avg360 >= 92 && effectiveMerit >= 1300 && hero.heroBadges.length >= 3) {
        nextRank = 'PLATINUM';
      }
      if (rescuesCount >= 60 && avg360 >= 94 && effectiveMerit >= 2500) {
        nextRank = 'COMMANDER';
      }
    }
  }

  hero.heroCompetencyAvg = avg360;
  hero.heroMeritPoints = effectiveMerit;
  hero.heroRank = nextRank;
  await hero.save();

  return {
    heroId: hero._id,
    heroRank: nextRank,
    heroCompetencyAvg: avg360,
    heroMeritPoints: effectiveMerit,
    badgesCount: hero.heroBadges.length,
    newlyAwardedBadges: newlyAwarded,
  };
}

/**
 * Tính lại điểm 360° cho (incidentId, heroId), tốt nghiệp Tập sự nếu đủ chuẩn,
 * và chạy qua Tường lửa Anti-Collusion trước khi giải ngân thưởng (SETTLED vs ESCROW_PENDING_AUDIT).
 */
async function recompute360AndSettleRewards(incidentId, heroId, options = {}) {
  const [incident, response, hero] = await Promise.all([
    RescueIncident.findById(incidentId),
    VolunteerResponse.findOne({ incidentId: String(incidentId), volunteerId: String(heroId) }),
    User.findById(heroId),
  ]);
  if (!incident || !hero) {
    throw new AppError('Không tìm thấy sự cố hoặc tài khoản Hiệp sĩ để tính đánh giá 360°', 404);
  }

  const telemetryScore = computeTelemetrySlaScore(incident, response);
  if (response) {
    response.telemetrySlaScore = telemetryScore.total;
    await response.save();
  }

  let evalDoc = await HeroEvaluation.findOne({
    incidentId: String(incidentId),
    heroId: String(heroId),
  });
  if (!evalDoc) {
    evalDoc = new HeroEvaluation({
      incidentId: String(incidentId),
      heroId: String(heroId),
      victimId: incident.victimId,
    });
  }
  evalDoc.telemetryScore = telemetryScore;

  const { finalScore360, weightsUsed } = computeWeighted360(evalDoc);
  evalDoc.finalScore360 = finalScore360;
  evalDoc.weightsUsed = weightsUsed;
  evalDoc.computedAt = new Date();

  // Tốt nghiệp Tập sự (Probation) nếu ca hợp lệ đạt >= 80 điểm 360°
  let probationGraduated = false;
  if (
    !evalDoc.probationCreditGranted &&
    Number(hero.probationMissionsRemaining || 0) > 0 &&
    finalScore360 >= 80
  ) {
    const needsMentorApproval = Boolean(response?.isShadowProbation);
    const mentorOk = !needsMentorApproval || Boolean(evalDoc.peerEndorsement?.probationApproved);
    if (mentorOk) {
      evalDoc.probationCreditGranted = true;
      hero.probationMissionsRemaining = Math.max(0, Number(hero.probationMissionsRemaining) - 1);
      if (hero.probationMissionsRemaining === 0) {
        hero.heroRank = 'BRONZE';
        probationGraduated = true;
      }
      await hero.save();

      if (response?.mentorVolunteerId) {
        await User.findByIdAndUpdate(response.mentorVolunteerId, {
          $inc: { mentoredProbationCount: 1 },
        });
      }
    }
  }
  await evalDoc.save();

  // Tạo hoặc cập nhật bản ghi Sổ cái Thưởng duy nhất cho (incidentId, heroId, MISSION_MERIT)
  let ledger = await HeroRewardLedger.findOne({
    incidentId: String(incidentId),
    heroId: String(heroId),
    entryType: 'MISSION_MERIT',
  });

  if (!ledger) {
    const collusion = await auditRewardCollusion({
      incident,
      response,
      heroId,
      victimId: incident.victimId,
      ratingIpHash: evalDoc.victimRating?.ipHash || options.ratingIpHash || null,
      ratingDeviceFingerprint:
        evalDoc.victimRating?.deviceFingerprint || options.ratingDeviceFingerprint || null,
    });

    const isMentorRole =
      Boolean(options.isMentorRole) ||
      (Array.isArray(incident.backupVolunteerIds) &&
        incident.backupVolunteerIds.length > 0 &&
        String(incident.assignedVolunteerId) === String(heroId));
    const { meritDelta, stipendVND } = computeRewardAmounts(incident, hero, finalScore360, isMentorRole);

    const status = collusion.requiresEscrow ? 'ESCROW_PENDING_AUDIT' : 'SETTLED';
    ledger = await HeroRewardLedger.create({
      heroId: String(heroId),
      incidentId: String(incidentId),
      entryType: 'MISSION_MERIT',
      meritDelta,
      stipendVND,
      score360AtSettlement: finalScore360,
      reason: `Hoàn thành ca ${incident.incidentType || 'SOS'} (${incident.severityLevel || 'P2'}) · Điểm 360°: ${finalScore360}/100`,
      status,
      collusionRiskScore: collusion.collusionRiskScore,
      collusionFlags: collusion.collusionFlags,
      escrowReleaseAt: collusion.requiresEscrow
        ? new Date(Date.now() + 24 * 60 * 60 * 1000)
        : null,
      settledAt: collusion.requiresEscrow ? null : new Date(),
    });

    if (status === 'SETTLED') {
      await User.findByIdAndUpdate(heroId, {
        $inc: { heroMeritPoints: meritDelta, walletBalance: stipendVND },
      });
    } else {
      await User.findByIdAndUpdate(heroId, {
        $push: {
          fraudRiskFlags: {
            type: 'REWARD_COLLUSION_ESCROW',
            incidentId: String(incidentId),
            details: `Thưởng tạm giữ 24h (Risk ${collusion.collusionRiskScore}): ${collusion.collusionFlags.join(', ')}`,
            detectedAt: new Date(),
          },
        },
      });
    }
  }

  const progression = await evaluateHeroRankAndBadges(heroId, String(incidentId));

  return {
    evaluation: evalDoc.toObject(),
    ledger: ledger.toObject(),
    probationGraduated,
    progression,
  };
}

async function submitVictim360Evaluation({
  incidentId,
  victimId,
  heroId = null,
  responseSpeed = 5,
  professionalism = 5,
  safetyAndRespect = 5,
  communication = 5,
  tags = [],
  comment = '',
  ipAddress = '',
  deviceFingerprint = '',
}) {
  const incident = await RescueIncident.findById(incidentId);
  if (!incident) throw new AppError('Không tìm thấy ca cứu hộ.', 404);
  if (String(incident.victimId) !== String(victimId)) {
    throw new AppError('Chỉ nạn nhân của sự cố này mới được gửi đánh giá 360°.', 403);
  }
  const targetHeroId = String(heroId || incident.assignedVolunteerId || '');
  if (!targetHeroId) {
    throw new AppError('Sự cố này chưa có Hiệp sĩ được phân công để đánh giá.', 400);
  }

  const clampStar = (v) => Math.min(5, Math.max(1, Number(v || 5)));
  const rSpeed = clampStar(responseSpeed);
  const rProf = clampStar(professionalism);
  const rSafe = clampStar(safetyAndRespect);
  const rComm = clampStar(communication);

  const avgStar = Number(((rSpeed + rProf + rSafe + rComm) / 4).toFixed(2));
  const normalizedScore = Math.round((avgStar / 5) * 100);
  const ipHash = ipAddress ? hashSensitiveIdentifier(ipAddress) : null;

  await HeroEvaluation.findOneAndUpdate(
    { incidentId: String(incidentId), heroId: targetHeroId },
    {
      $set: {
        victimId: String(victimId),
        victimRating: {
          responseSpeed: rSpeed,
          professionalism: rProf,
          safetyAndRespect: rSafe,
          communication: rComm,
          normalizedScore,
          tags: Array.isArray(tags) ? tags.slice(0, 6).map(String) : [],
          comment: String(comment || '').trim().slice(0, 400),
          ratedBy: String(victimId),
          ipHash,
          deviceFingerprint: String(deviceFingerprint || '').slice(0, 120) || null,
          ratedAt: new Date(),
        },
      },
    },
    { upsert: true, new: true },
  );

  // Cập nhật đánh giá sao trung bình & tạo lời cảm ơn nếu >= 4 sao
  const hero = await User.findById(targetHeroId);
  if (hero) {
    const oldCount = Number(hero.heroRatingCount || 0);
    const oldAvg = Number(hero.heroRatingAvg || 0);
    hero.heroRatingCount = oldCount + 1;
    hero.heroRatingAvg = Number(((oldAvg * oldCount + avgStar) / hero.heroRatingCount).toFixed(2));

    // Nếu tiêu chí An toàn & Tôn trọng <= 2 sao -> tự sinh cờ cảnh báo kiểm tra TOC!
    if (rSafe <= 2) {
      hero.heroAbuseReports.push({
        incidentId: String(incidentId),
        reportedBy: String(victimId),
        reason: 'LOW_SAFETY_RESPECT_RATING',
        notes: `Nạn nhân chấm điểm An toàn & Tôn trọng thấp (${rSafe}/5): ${String(comment || '').slice(0, 200)}`,
        severity: 'HIGH',
        status: 'OPEN',
        createdAt: new Date(),
      });
    }
    await hero.save();
  }

  if (avgStar >= 4 && String(comment || '').trim().length >= 3) {
    await ThankYouNote.create({
      heroId: targetHeroId,
      authorId: String(victimId),
      incidentId: String(incidentId),
      rating: Math.round(avgStar),
      content: String(comment).trim().slice(0, 400),
    }).catch(() => null);
  }

  return recompute360AndSettleRewards(incidentId, targetHeroId, {
    ratingIpHash: ipHash,
    ratingDeviceFingerprint: deviceFingerprint,
  });
}

async function submitPeerEndorsement({
  incidentId,
  mentorId,
  targetHeroId,
  score = 90,
  probationApproved = true,
  notes = '',
}) {
  if (String(mentorId) === String(targetHeroId)) {
    throw new AppError('Không thể tự xác nhận đồng đội cho chính mình.', 400);
  }
  const clamped = Math.min(100, Math.max(0, Math.round(Number(score || 90))));

  await HeroEvaluation.findOneAndUpdate(
    { incidentId: String(incidentId), heroId: String(targetHeroId) },
    {
      $set: {
        peerEndorsement: {
          score: clamped,
          probationApproved: Boolean(probationApproved),
          notes: String(notes || '').trim().slice(0, 300),
          mentorId: String(mentorId),
          submittedAt: new Date(),
        },
      },
    },
    { upsert: true, new: true },
  );

  await VolunteerResponse.updateOne(
    { incidentId: String(incidentId), volunteerId: String(targetHeroId) },
    {
      $set: {
        peerEndorsement: {
          endorsedBy: String(mentorId),
          score: clamped,
          probationApproved: Boolean(probationApproved),
          notes: String(notes || '').trim().slice(0, 300),
          submittedAt: new Date(),
        },
      },
    },
  );

  return recompute360AndSettleRewards(incidentId, targetHeroId);
}

async function submitTocClinicalAudit({
  incidentId,
  heroId,
  adminId,
  grade = 'A',
  score = null,
  notes = '',
}) {
  const gradeUpper = String(grade || 'A').toUpperCase();
  const defaultScoreMap = { A: 100, B: 85, C: 70, VIOLATION: 0 };
  const finalScore =
    score != null
      ? Math.min(100, Math.max(0, Math.round(Number(score))))
      : (defaultScoreMap[gradeUpper] ?? 85);

  await HeroEvaluation.findOneAndUpdate(
    { incidentId: String(incidentId), heroId: String(heroId) },
    {
      $set: {
        tocAudit: {
          score: finalScore,
          grade: ['A', 'B', 'C', 'VIOLATION'].includes(gradeUpper) ? gradeUpper : 'B',
          notes: String(notes || '').trim().slice(0, 400),
          auditedBy: String(adminId || 'TOC_ADMIN'),
          auditedAt: new Date(),
        },
      },
    },
    { upsert: true, new: true },
  );

  if (gradeUpper === 'VIOLATION') {
    await User.findByIdAndUpdate(heroId, {
      $inc: { heroStrikes: 1 },
      $set: { heroSafetyScore: 60 },
    });
  }

  return recompute360AndSettleRewards(incidentId, heroId);
}

function computeMeritCertHmac(certFields) {
  const payload = JSON.stringify({
    certCode: certFields.certCode,
    heroId: String(certFields.heroId),
    heroName: certFields.heroName,
    professionCategory: certFields.professionCategory,
    heroRankAtIssue: certFields.heroRankAtIssue,
    verifiedRescuesCount: Number(certFields.verifiedRescuesCount || 0),
    avgScore360: Number(certFields.avgScore360 || 0),
    totalMeritPoints: Number(certFields.totalMeritPoints || 0),
    issuedAt: new Date(certFields.issuedAt).toISOString(),
  });
  return crypto.createHmac('sha256', MERIT_CERT_SECRET).update(payload).digest('hex');
}

async function issueCivicMeritCertificate(heroId, issuedBy = 'SAFESOLO_TOC') {
  const hero = await User.findById(heroId).lean();
  if (!hero) throw new AppError('Không tìm thấy Hiệp sĩ.', 404);
  if (!hero.isKycVerified && !hero.isHero) {
    throw new AppError('Tài khoản chưa được phê duyệt KYC Hiệp sĩ nên chưa thể cấp Bằng khen.', 400);
  }

  const now = new Date();
  const year = now.getFullYear();
  const certCode = `SS-MERIT-${year}-${crypto.randomBytes(3).toString('hex').toUpperCase()}`;

  const certFields = {
    certCode,
    heroId: String(hero._id),
    heroName: hero.fullName || 'Hiệp sĩ SafeSolo',
    professionCategory: hero.professionCategory || 'COMMUNITY_VOLUNTEER',
    heroRankAtIssue: hero.heroRank && hero.heroRank !== 'NONE' ? hero.heroRank : 'BRONZE',
    verifiedRescuesCount: Number(hero.rescuesCount || 0),
    avgScore360: Number(hero.heroCompetencyAvg || 0),
    totalMeritPoints: Number(hero.heroMeritPoints || 0),
    badgesCount: Array.isArray(hero.heroBadges) ? hero.heroBadges.length : 0,
    issuedBy: String(issuedBy || 'SAFESOLO_TOC'),
    issuedAt: now,
  };
  certFields.hmacSignature = computeMeritCertHmac(certFields);

  const ledger = await HeroRewardLedger.create({
    heroId: String(hero._id),
    entryType: 'CIVIC_CERTIFICATE',
    meritDelta: 0,
    stipendVND: 0,
    reason: `Cấp Giấy chứng nhận Công dân Nghĩa hiệp ${certCode}`,
    status: 'SETTLED',
    settledAt: now,
    certificate: certFields,
  });

  return {
    id: ledger._id,
    ...certFields,
    trackTitle: getTrackMeta(certFields.professionCategory).title,
    verifyUrlPath: `/api/hero-pro/certificates/verify/${certCode}`,
  };
}

async function verifyCivicMeritCertificate(certCode) {
  const cleanCode = String(certCode || '').trim().toUpperCase();
  const ledger = await HeroRewardLedger.findOne({
    entryType: 'CIVIC_CERTIFICATE',
    'certificate.certCode': cleanCode,
  }).lean();

  if (!ledger || !ledger.certificate) {
    return {
      valid: false,
      reason: 'CERTIFICATE_NOT_FOUND',
      message: 'Không tìm thấy mã Chứng nhận Công dân Nghĩa hiệp trên hệ thống SafeSolo TOC.',
    };
  }

  const cert = ledger.certificate;
  const expectedHmac = computeMeritCertHmac({
    ...cert,
    heroId: ledger.heroId,
  });
  const isSignatureAuthentic =
    cert.hmacSignature &&
    cert.hmacSignature.length === expectedHmac.length &&
    crypto.timingSafeEqual(Buffer.from(cert.hmacSignature), Buffer.from(expectedHmac));

  const hero = await User.findById(ledger.heroId)
    .select('isKycVerified heroSuspendedUntil heroQuarantinedUntil')
    .lean();

  return {
    valid: Boolean(isSignatureAuthentic),
    authenticHmac: Boolean(isSignatureAuthentic),
    certCode: cert.certCode,
    heroName: cert.heroName,
    professionCategory: cert.professionCategory,
    trackTitle: getTrackMeta(cert.professionCategory).title,
    heroRankAtIssue: cert.heroRankAtIssue,
    verifiedRescuesCount: cert.verifiedRescuesCount,
    avgScore360: cert.avgScore360,
    totalMeritPoints: cert.totalMeritPoints,
    badgesCount: cert.badgesCount,
    issuedBy: cert.issuedBy,
    issuedAt: cert.issuedAt,
    standingStatus: hero?.heroSuspendedUntil ? 'UNDER_REVIEW' : 'GOOD_STANDING',
    message: isSignatureAuthentic
      ? 'HỢP LỆ — Đã xác thực chữ ký điện tử HMAC-SHA256 bởi Trung tâm Điều phối SafeSolo TOC.'
      : 'CẢNH BÁO — Chữ ký điện tử chứng nhận không hợp lệ hoặc đã bị chỉnh sửa!',
  };
}

async function getHeroProProfile(heroId) {
  const [hero, ledgers, recentEvals, latestCert] = await Promise.all([
    User.findById(heroId).lean(),
    HeroRewardLedger.find({ heroId: String(heroId) }).sort({ createdAt: -1 }).limit(20).lean(),
    HeroEvaluation.find({ heroId: String(heroId) }).sort({ createdAt: -1 }).limit(10).lean(),
    HeroRewardLedger.findOne({ heroId: String(heroId), entryType: 'CIVIC_CERTIFICATE' })
      .sort({ createdAt: -1 })
      .lean(),
  ]);
  if (!hero) throw new AppError('Không tìm thấy tài khoản.', 404);

  const track = getTrackMeta(hero.professionCategory || 'COMMUNITY_VOLUNTEER');
  const currentRankCode = hero.heroRank && hero.heroRank !== 'NONE' ? hero.heroRank : (hero.isKycVerified ? 'BRONZE' : 'NONE');
  const rankIndex = Math.max(0, HERO_RANKS.findIndex((r) => r.code === currentRankCode));
  const currentRank = HERO_RANKS[rankIndex] || HERO_RANKS[0];
  const nextRank = HERO_RANKS[rankIndex + 1] || null;

  const earnedMap = new Map((hero.heroBadges || []).map((b) => [b.code, b]));
  const badges = HERO_BADGES_CATALOG.map((b) => ({
    ...b,
    earned: earnedMap.has(b.code),
    awardedAt: earnedMap.get(b.code)?.awardedAt || null,
  }));

  const escrowPendingCount = ledgers.filter((l) => l.status === 'ESCROW_PENDING_AUDIT').length;
  const nextRankProgress = computeNextRankProgress({
    ...hero,
    heroRank: currentRankCode,
  });

  return {
    heroId: hero._id,
    fullName: hero.fullName,
    isKycVerified: Boolean(hero.isKycVerified),
    professionCategory: hero.professionCategory || null,
    track,
    heroRank: currentRankCode,
    heroRankTitle: currentRank.title,
    nextRank,
    nextRankProgress,
    probationMissionsRemaining: Number(hero.probationMissionsRemaining || 0),
    rescuesCount: Number(hero.rescuesCount || 0),
    trustScore: Number(hero.trustScore || 0),
    heroSafetyScore: Number(hero.heroSafetyScore ?? 100),
    heroCompetencyAvg: Number(hero.heroCompetencyAvg || 0),
    heroMeritPoints: Number(hero.heroMeritPoints || 0),
    cmeCredits: Number(hero.cmeCredits || 0),
    aiSimulationsCompleted: Number(hero.aiSimulationsCompleted || 0),
    heroRatingAvg: Number(hero.heroRatingAvg || 0),
    heroRatingCount: Number(hero.heroRatingCount || 0),
    badges,
    escrowPendingCount,
    recentLedgers: ledgers.slice(0, 12),
    recentEvaluations: recentEvals.slice(0, 6),
    latestCertificate: latestCert?.certificate || null,
  };
}

async function listEscrowAuditQueue() {
  const rows = await HeroRewardLedger.find({
    status: { $in: ['ESCROW_PENDING_AUDIT', 'REJECTED_FRAUD'] },
  })
    .sort({ createdAt: -1 })
    .limit(50)
    .lean();

  const heroIds = [...new Set(rows.map((r) => r.heroId))];
  const heroes = await User.find({ _id: { $in: heroIds } })
    .select('_id fullName phoneNumber professionCategory heroRank trustScore')
    .lean();
  const heroMap = new Map(heroes.map((h) => [String(h._id), h]));

  return rows.map((r) => {
    const h = heroMap.get(String(r.heroId));
    return {
      id: r._id,
      heroId: r.heroId,
      heroName: h?.fullName || 'Hiệp sĩ SafeSolo',
      heroPhone: h?.phoneNumber || '',
      professionCategory: h?.professionCategory || 'COMMUNITY_VOLUNTEER',
      heroRank: h?.heroRank || 'BRONZE',
      incidentId: r.incidentId,
      meritDelta: r.meritDelta,
      stipendVND: r.stipendVND,
      score360AtSettlement: r.score360AtSettlement,
      status: r.status,
      collusionRiskScore: r.collusionRiskScore,
      collusionFlags: r.collusionFlags || [],
      reason: r.reason,
      escrowReleaseAt: r.escrowReleaseAt,
      createdAt: r.createdAt,
      auditedBy: r.auditedBy,
      auditNote: r.auditNote,
    };
  });
}

async function resolveEscrowAudit(ledgerId, action, adminId, note = '') {
  const ledger = await HeroRewardLedger.findById(ledgerId);
  if (!ledger) throw new AppError('Không tìm thấy bản ghi thưởng tạm giữ.', 404);
  if (ledger.status !== 'ESCROW_PENDING_AUDIT') {
    throw new AppError('Bản ghi thưởng này đã được kiểm toán trước đó.', 400);
  }

  const normalized = String(action || '').toUpperCase();
  if (normalized === 'APPROVE_SETTLE') {
    ledger.status = 'SETTLED';
    ledger.settledAt = new Date();
    ledger.auditedBy = String(adminId || 'TOC_ADMIN');
    ledger.auditNote = String(note || 'Admin TOC xác nhận ca hợp lệ & giải ngân thưởng').slice(0, 300);
    ledger.auditedAt = new Date();
    await ledger.save();

    await User.findByIdAndUpdate(ledger.heroId, {
      $inc: {
        heroMeritPoints: Number(ledger.meritDelta || 0),
        walletBalance: Number(ledger.stipendVND || 0),
      },
    });
    await evaluateHeroRankAndBadges(ledger.heroId, ledger.incidentId);
  } else if (normalized === 'REJECT_FRAUD') {
    ledger.status = 'REJECTED_FRAUD';
    ledger.auditedBy = String(adminId || 'TOC_ADMIN');
    ledger.auditNote = String(note || 'Admin TOC xác nhận thông đồng cày điểm — hủy thưởng & ghi Strike').slice(0, 300);
    ledger.auditedAt = new Date();
    await ledger.save();

    const hero = await User.findById(ledger.heroId);
    if (hero) {
      hero.heroStrikes = Number(hero.heroStrikes || 0) + 1;
      hero.trustScore = Math.max(0, Number(hero.trustScore || 70) - 15);
      hero.heroSafetyScore = Math.max(0, Number(hero.heroSafetyScore ?? 100) - 15);
      await hero.save();
    }
  } else {
    throw new AppError('Hành động kiểm toán phải là APPROVE_SETTLE hoặc REJECT_FRAUD.', 400);
  }

  return ledger.toObject();
}

/**
 * Nhóm 67: Tính tiến trình thăng hạng Hiệp sĩ kế tiếp (0-100%) dựa trên
 * số ca cứu hộ, điểm Merit và điểm năng lực 360° thực tế.
 */
function computeNextRankProgress(heroDoc = {}) {
  const rankCodeRaw = String(heroDoc?.heroRank || '').toUpperCase();
  const currentCode =
    rankCodeRaw && rankCodeRaw !== 'NONE'
      ? rankCodeRaw
      : heroDoc?.isKycVerified
        ? 'BRONZE'
        : 'PROBATION';
  const currentIdx = HERO_RANKS.findIndex((r) => r.code === currentCode);
  const safeIdx = currentIdx >= 0 ? currentIdx : 0;
  const currentRank = HERO_RANKS[safeIdx] || HERO_RANKS[0];
  const nextRank = HERO_RANKS[safeIdx + 1] || null;

  const rescuesDone = Math.max(0, Number(heroDoc?.rescuesCount || 0));
  const meritDone = Math.max(0, Number(heroDoc?.heroMeritPoints || 0));
  const avg360Done = Math.max(0, Number(heroDoc?.heroCompetencyAvg || 0));

  if (!nextRank) {
    return {
      currentRank: currentRank.code,
      currentRankTitle: currentRank.title,
      nextRank: null,
      nextRankTitle: 'Đã đạt cấp bậc cao nhất',
      rescuesDone,
      rescuesTarget: rescuesDone,
      meritDone,
      meritTarget: meritDone,
      avg360Done,
      avg360Target: 92,
      overallProgressPct: 100,
      isMaxRank: true,
      remainingHints: ['Bạn đã đạt cấp bậc Chỉ huy Hiệp sĩ (COMMANDER)!'],
    };
  }

  const targetsByRank = {
    BRONZE: { rescues: 1, merit: 50, avg360: 70 },
    SILVER: { rescues: 5, merit: 180, avg360: 82 },
    GOLD: { rescues: 15, merit: 550, avg360: 88 },
    PLATINUM: { rescues: 30, merit: 1200, avg360: 92 },
    COMMANDER: { rescues: 50, merit: 2400, avg360: 94 },
  };
  const target = targetsByRank[nextRank.code] || {
    rescues: Math.max(1, Number(nextRank.minRescues || 5)),
    merit: Math.max(50, Number(nextRank.minMerit || 180)),
    avg360: Math.max(70, Number(nextRank.minAvg360 || 80)),
  };

  const rescuesRatio = Math.min(1, rescuesDone / Math.max(1, target.rescues));
  const meritRatio = Math.min(1, meritDone / Math.max(1, target.merit));
  const avg360Ratio = Math.min(1, avg360Done / Math.max(1, target.avg360));
  const overallProgressPct = Math.round((rescuesRatio * 0.45 + meritRatio * 0.35 + avg360Ratio * 0.2) * 100);

  const remainingHints = [];
  if (rescuesDone < target.rescues) {
    remainingHints.push(`Cần thêm ${target.rescues - rescuesDone} ca cứu hộ hợp lệ`);
  }
  if (meritDone < target.merit) {
    remainingHints.push(`Cần thêm ${target.merit - meritDone} điểm Merit`);
  }
  if (avg360Done < target.avg360) {
    remainingHints.push(`Giữ điểm 360° đạt tối thiểu ${target.avg360}/100`);
  }
  if (remainingHints.length === 0) {
    remainingHints.push(`Đủ điều kiện thăng hạng ${nextRank.title}!`);
  }

  return {
    currentRank: currentRank.code,
    currentRankTitle: currentRank.title,
    nextRank: nextRank.code,
    nextRankTitle: nextRank.title,
    rescuesDone,
    rescuesTarget: target.rescues,
    meritDone,
    meritTarget: target.merit,
    avg360Done,
    avg360Target: target.avg360,
    overallProgressPct: Math.min(100, Math.max(0, overallProgressPct)),
    isMaxRank: false,
    remainingHints,
  };
}

/**
 * Nhóm 67: Bảng xếp hạng Hiệp sĩ cộng đồng (Zero PII Leak — tuyệt đối không trả SĐT, Email, CCCD, GPS).
 */
async function getHeroLeaderboard({ limit = 20, track = null, requesterId = null } = {}) {
  const safeLimit = Math.min(50, Math.max(1, Number(limit) || 20));
  const trustService = require('./trustService');
  const filter = {
    isHero: true,
    isKycVerified: true,
    isActive: { $ne: false },
  };
  if (track && String(track).trim() && String(track).toUpperCase() !== 'ALL') {
    filter.professionCategory = String(track).trim().toUpperCase();
  }

  const rawHeroes = await User.find(filter)
    .select(
      '_id fullName heroRank heroTier professionCategory rescuesCount heroCompetencyAvg heroMeritPoints trustScore heroBadges isOnlineForRescue heroStrikes cmeCredits',
    )
    .lean();

  const sorted = (Array.isArray(rawHeroes) ? rawHeroes : [])
    .slice()
    .sort((a, b) => {
      const mDiff = Number(b.heroMeritPoints || 0) - Number(a.heroMeritPoints || 0);
      if (mDiff !== 0) return mDiff;
      const cDiff = Number(b.heroCompetencyAvg || 0) - Number(a.heroCompetencyAvg || 0);
      if (cDiff !== 0) return cDiff;
      const rDiff = Number(b.rescuesCount || 0) - Number(a.rescuesCount || 0);
      if (rDiff !== 0) return rDiff;
      return Number(b.trustScore || 0) - Number(a.trustScore || 0);
    });

  const formatEntry = (h, index) => {
    const reliability = trustService.computeHeroReliabilityTier(h);
    const rankCode = h.heroRank && h.heroRank !== 'NONE' ? h.heroRank : 'BRONZE';
    const rankMeta = HERO_RANKS.find((r) => r.code === rankCode) || HERO_RANKS[1] || { title: rankCode };
    return {
      rankPosition: index + 1,
      heroId: String(h._id),
      displayName: String(h.fullName || 'Hiệp sĩ SafeSolo').trim(),
      heroRank: rankCode,
      heroRankTitle: rankMeta.title,
      heroTier: h.heroTier || 'TIER_BLS_FIRST_AID',
      professionCategory: h.professionCategory || 'COMMUNITY_VOLUNTEER',
      rescuesCount: Number(h.rescuesCount || 0),
      avgScore360: Number(h.heroCompetencyAvg || 0),
      meritPoints: Number(h.heroMeritPoints || 0),
      cmeCredits: Number(h.cmeCredits || 0),
      trustScore: reliability.score,
      reliabilityTier: reliability.tier,
      reliabilityLabelVi: reliability.labelVi,
      badgesCount: Array.isArray(h.heroBadges) ? h.heroBadges.length : 0,
      isOnlineForRescue: Boolean(h.isOnlineForRescue),
    };
  };

  const leaderboard = sorted.slice(0, safeLimit).map(formatEntry);
  let myStanding = null;
  if (requesterId) {
    const idx = sorted.findIndex((h) => String(h._id) === String(requesterId));
    if (idx >= 0) {
      myStanding = formatEntry(sorted[idx], idx);
    }
  }

  return {
    totalVerifiedHeroes: sorted.length,
    leaderboard,
    myStanding,
    generatedAt: new Date().toISOString(),
  };
}

module.exports = {
  computeTelemetrySlaScore,
  computeWeighted360,
  recompute360AndSettleRewards,
  evaluateHeroRankAndBadges,
  submitVictim360Evaluation,
  submitPeerEndorsement,
  submitTocClinicalAudit,
  issueCivicMeritCertificate,
  verifyCivicMeritCertificate,
  getHeroProProfile,
  computeNextRankProgress,
  getHeroLeaderboard,
  listEscrowAuditQueue,
  resolveEscrowAudit,
};
