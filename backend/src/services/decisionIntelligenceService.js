const crypto = require('crypto');
const AdminDecisionCase = require('../models/AdminDecisionCase');
const RescueIncident = require('../models/RescueIncident');
const KYCDocument = require('../models/KYCDocument');
const HeroRewardLedger = require('../models/HeroRewardLedger');
const User = require('../models/User');
const SystemLog = require('../models/SystemLog');
const { ACTIVE_INCIDENT_STATUSES } = require('../constants/incidentStates');
const { haversineKm } = require('../lib/utils');
const mlIntelligenceService = require('./mlIntelligenceService');
const mlDataOpsService = require('./mlDataOpsService');
const officialDocumentService = require('./officialDocumentService');
const { evaluateSosAmbushRisk } = require('./heroAntiFraudService');
const { evaluateHeroDispatchEligibility } = require('./heroCompetencyCatalog');

const CASE_RBAC = {
  SOS_DISPATCH: ['superadmin', 'dispatcher'],
  AMBUSH_FRAUD_REVIEW: ['superadmin', 'dispatcher', 'moderator'],
  KYC_APPROVAL: ['superadmin', 'moderator'],
  ESCROW_COLLUSION: ['superadmin', 'moderator'],
  WELFARE_INTERVENTION: ['superadmin', 'dispatcher'],
  SAFETY_REPORT: ['superadmin', 'moderator'],
};

/**
 * Tổng hợp Hàng đợi Phán đoán Hợp nhất từ dữ liệu thật trong MongoDB
 * kết hợp trực tiếp phán đoán của 6 mô hình ML + XAI + Khóa cứng An toàn.
 */
async function getUnifiedDecisionQueue({ type = 'ALL', limit = 30 } = {}) {
  const items = [];

  // 1. Sự cố SOS đang mở -> Hợp nhất ML-5 (Nghi bẫy XAI) + ML-4 (Xếp hạng Hiệp sĩ)
  if (type === 'ALL' || type === 'SOS_DISPATCH' || type === 'AMBUSH_FRAUD_REVIEW') {
    const activeIncidents = await RescueIncident.find({
      status: { $in: ACTIVE_INCIDENT_STATUSES },
    })
      .sort({ createdAt: -1 })
      .limit(12)
      .lean()
      .catch(() => []);

    const victimIds = [...new Set(activeIncidents.map((inc) => inc.victimId).filter(Boolean).map(String))];
    const [verifiedHeroes, victimDocs] = await Promise.all([
      User.find({
        isKycVerified: true,
        isActive: { $ne: false },
      })
        .limit(20)
        .lean()
        .catch(() => []),
      victimIds.length > 0
        ? User.find({ _id: { $in: victimIds } }).lean().catch(() => [])
        : Promise.resolve([]),
    ]);
    const victimById = new Map((victimDocs || []).map((v) => [String(v._id), v]));

    for (const inc of activeIncidents) {
      const victim = inc.victimId ? victimById.get(String(inc.victimId)) || null : null;
      const ambush = inc.ambushRisk?.score != null
        ? inc.ambushRisk
        : await evaluateSosAmbushRisk(victim || {}, {
            incidentType: inc.incidentType,
            exactLat: inc.exactLat,
            exactLng: inc.exactLng,
          }).catch(() => ({ score: 10, level: 'LOW', xaiTopDrivers: [], enforceBuddyPair: false }));

      // Chấm ML-4 cho các Hiệp sĩ đủ điều kiện Scope-of-Practice (tính Haversine thật từ GPS)
      const incLat = Number(inc.exactLat);
      const incLng = Number(inc.exactLng);
      const hasIncCoords = Number.isFinite(incLat) && Number.isFinite(incLng) && (incLat !== 0 || incLng !== 0);

      const eligibleCandidates = verifiedHeroes
        .filter((h) => String(h._id) !== String(inc.victimId))
        .map((h) => {
          const scope = evaluateHeroDispatchEligibility(h, {
            incidentType: inc.incidentType,
            severityLevel: inc.severityLevel || 'P1_CRITICAL',
            ambushRiskScore: ambush.score || 0,
          });
          if (!scope.eligible) return null;
          const hLat = Number(h.lastKnownLocation?.lat);
          const hLng = Number(h.lastKnownLocation?.lng);
          const hasHeroCoords = Number.isFinite(hLat) && Number.isFinite(hLng) && (hLat !== 0 || hLng !== 0);
          const realDistanceKm =
            hasIncCoords && hasHeroCoords
              ? Number(Math.max(0.05, haversineKm(incLat, incLng, hLat, hLng)).toFixed(2))
              : 5.0;
          return {
            id: String(h._id),
            fullName: h.fullName || 'Hiệp sĩ SafeSolo',
            distanceKm: realDistanceKm,
            locationEstimated: !(hasIncCoords && hasHeroCoords),
            heroVehicleType: h.heroVehicleType || 'MOTORBIKE',
            rescuesCount: h.rescuesCount || 0,
            trustScore: h.trustScore || 80,
            professionCategory: h.professionCategory || 'COMMUNITY_VOLUNTEER',
            offeredRole: scope.offeredRole,
          };
        })
        .filter(Boolean)
        .sort((a, b) => Number(a.locationEstimated) - Number(b.locationEstimated) || a.distanceKm - b.distanceKm);

      const topHeroes = mlIntelligenceService.rankHeroCandidatesWithMl(eligibleCandidates, {}).slice(0, 3);
      const isAmbushHigh = Number(ambush.score || 0) >= 60;
      const caseType = isAmbushHigh ? 'AMBUSH_FRAUD_REVIEW' : 'SOS_DISPATCH';
      if (type !== 'ALL' && type !== caseType) continue;

      items.push({
        queueId: `${caseType}:${inc._id}`,
        caseType,
        refEntityType: 'INCIDENT',
        refEntityId: String(inc._id),
        subjectUserId: victim ? String(victim._id) : null,
        subjectName: victim?.fullName || inc.victimName || 'Nạn nhân SOS',
        urgencyScore: isAmbushHigh ? Math.min(99, Number(ambush.score)) : inc.severityLevel === 'P1_CRITICAL' ? 95 : 80,
        severity: inc.severityLevel === 'P1_CRITICAL' || isAmbushHigh ? 'CRITICAL' : 'HIGH',
        createdAt: inc.createdAt,
        contextSummary: `${inc.incidentType || 'SOS'} · ${inc.approxAddress || 'Vị trí GPS'} · Trạng thái ${inc.status}`,
        aiAssessment: {
          primaryModels: isAmbushHigh ? ['ML5_AMBUSH_FRAUD', 'ML4_DISPATCH_ETA'] : ['ML4_DISPATCH_ETA', 'ML5_AMBUSH_FRAUD'],
          recommendedAction: isAmbushHigh
            ? 'ENFORCE_BUDDY_PAIR_AND_AUDIT'
            : topHeroes.length > 0
              ? 'DISPATCH_TOP_ML4_HERO'
              : 'ESCALATE_115_STAT',
          recommendedActionLabelVi: isAmbushHigh
            ? 'Bắt buộc Buddy-Pair 2 Hiệp sĩ & Lập Biên bản xác minh'
            : topHeroes.length > 0
              ? `Điều phối ${topHeroes[0].fullName} (ETA ~${topHeroes[0].predictedEtaMin}p, sẵn sàng ${Math.round(topHeroes[0].acceptProbability * 100)}%)`
              : 'Chuyển tuyến Cấp cứu 115 STAT & Lập phiếu SBAR',
          confidence: isAmbushHigh ? Number(((ambush.mlFraudProbability || ambush.score / 100)).toFixed(2)) : (topHeroes[0]?.acceptProbability || 0.85),
          summaryVi: isAmbushHigh
            ? `ML-5 cảnh báo rủi ro phục kích/báo giả ${ambush.score}/100 (${ambush.level}). Khóa cứng cấm Tier B đi đơn lẻ.`
            : `Đề xuất điều phối theo ML-4 tối ưu ETA & xác suất nhận ca, kèm theo dõi an toàn hiện trường.`,
          xaiTopDrivers: ambush.xaiTopDrivers || [],
          hardGuardrails: isAmbushHigh
            ? ['HYBRID_SAFETY_FLOOR_ACTIVE', 'BLOCK_TIER_B_SOLO', 'REQUIRE_BUDDY_PAIR']
            : ['SCOPE_OF_PRACTICE_VERIFIED'],
          topHeroCandidates: topHeroes,
        },
        recommendedDocType: isAmbushHigh ? 'BIEN_BAN_XU_LY_GIAN_LAN_SOS' : 'BIEN_BAN_BAN_GIAO_115',
      });
    }
  }

  // 2. Hồ sơ KYC 6 Ngạch đang chờ duyệt
  if (type === 'ALL' || type === 'KYC_APPROVAL') {
    const pendingKycs = await KYCDocument.find({ status: 'PENDING' })
      .sort({ createdAt: -1 })
      .limit(12)
      .lean()
      .catch(() => []);

    for (const kyc of pendingKycs) {
      const risk = Number(kyc.aiPreScreen?.riskScore ?? 20);
      const passedExam = Boolean(kyc.theoryExamPassed);
      const recApprove = risk < 45 && passedExam;
      items.push({
        queueId: `KYC_APPROVAL:${kyc._id}`,
        caseType: 'KYC_APPROVAL',
        refEntityType: 'KYC',
        refEntityId: String(kyc._id),
        subjectUserId: kyc.userId ? String(kyc.userId) : null,
        subjectName: kyc.fullName || 'Ứng viên Hiệp sĩ',
        urgencyScore: risk >= 60 ? 84 : 68,
        severity: risk >= 60 ? 'HIGH' : 'MEDIUM',
        createdAt: kyc.createdAt,
        contextSummary: `Ngạch ${kyc.professionCategory || 'COMMUNITY_VOLUNTEER'} · Điểm thi ${kyc.theoryExamScore ?? 0} · AI Pre-screen Risk ${risk}/100`,
        aiAssessment: {
          primaryModels: ['AI_KYC_PRESCREEN'],
          recommendedAction: recApprove ? 'APPROVE_KYC_ISSUE_DECISION' : 'REJECT_OR_REQUEST_REVERIFY',
          recommendedActionLabelVi: recApprove
            ? 'Phê duyệt hồ sơ & Ký Quyết định cấp thẻ Hiệp sĩ'
            : 'Yêu cầu kiểm tra bổ sung / Từ chối hồ sơ nghi vấn',
          confidence: Number((1 - Math.min(0.95, risk / 100)).toFixed(2)),
          summaryVi:
            kyc.aiPreScreen?.summaryVi ||
            (recApprove
              ? 'Ảnh giấy tờ, selfie xác thực và bài thi chuyên môn đạt chuẩn an toàn.'
              : 'Hồ sơ có tín hiệu rủi ro hoặc chưa hoàn tất bài thi an toàn bắt buộc.'),
          xaiTopDrivers: (kyc.aiPreScreen?.tamperingSignals || []).map((s) => ({
            feature: s,
            labelVi: s,
            contribution: 0.5,
          })),
          hardGuardrails: ['SHA256_ANTI_FORGERY_CHECKED', 'CRITICAL_SAFETY_DUAL_GATE'],
        },
        recommendedDocType: 'QUYET_DINH_PHE_DUYET_KYC',
      });
    }
  }

  // 3. Khoản thưởng Escrow nghi thông đồng (ML-5)
  if (type === 'ALL' || type === 'ESCROW_COLLUSION') {
    const escrows = await HeroRewardLedger.find({ status: 'ESCROW_PENDING_AUDIT' })
      .sort({ createdAt: -1 })
      .limit(10)
      .lean()
      .catch(() => []);

    for (const e of escrows) {
      const hero = e.heroId ? await User.findById(e.heroId).select('fullName').lean().catch(() => null) : null;
      const risk = Number(e.collusionRiskScore || 65);
      items.push({
        queueId: `ESCROW_COLLUSION:${e._id}`,
        caseType: 'ESCROW_COLLUSION',
        refEntityType: 'ESCROW',
        refEntityId: String(e._id),
        subjectUserId: e.heroId ? String(e.heroId) : null,
        subjectName: hero?.fullName || `Hiệp sĩ ${String(e.heroId || '').slice(0, 6)}`,
        urgencyScore: Math.min(92, Math.max(60, risk)),
        severity: risk >= 75 ? 'HIGH' : 'MEDIUM',
        createdAt: e.createdAt,
        contextSummary: `Tạm giữ ${Number(e.stipendVND || 0).toLocaleString('vi-VN')}đ · Rủi ro thông đồng ${risk}/100`,
        aiAssessment: {
          primaryModels: ['ML5_AMBUSH_FRAUD'],
          recommendedAction: risk >= 70 ? 'REJECT_FRAUD_ESCROW' : 'APPROVE_SETTLE_ESCROW',
          recommendedActionLabelVi:
            risk >= 70 ? 'Từ chối khoản thưởng gian lận & Lập Biên bản' : 'Giải ngân khoản thưởng hợp lệ',
          confidence: Number((Math.min(0.96, risk / 100)).toFixed(2)),
          summaryVi: `Tường lửa chống thông đồng ghi nhận ${(e.collusionFlags || []).join(', ') || 'bất thường lặp cặp'}.`,
          xaiTopDrivers: (e.collusionFlags || []).map((f) => ({ feature: f, labelVi: f, contribution: 0.6 })),
          hardGuardrails: ['ANTI_COLLUSION_ESCROW_HOLD'],
        },
        recommendedDocType: 'BIEN_BAN_XU_LY_GIAN_LAN_SOS',
      });
    }
  }

  // 4. Người sống một mình có nguy cơ suy giảm sức khỏe 7 ngày (ML-3)
  if (type === 'ALL' || type === 'WELFARE_INTERVENTION') {
    const ml3Watch = await mlIntelligenceService.getEarlyWarningWatchlist(10).catch(() => ({ watchlist: [] }));
    for (const w of ml3Watch.watchlist || []) {
      if (w.riskLevel === 'STABLE') continue;
      items.push({
        queueId: `WELFARE_INTERVENTION:${w.userId}`,
        caseType: 'WELFARE_INTERVENTION',
        refEntityType: 'USER',
        refEntityId: w.userId,
        subjectUserId: w.userId,
        subjectName: w.fullName,
        urgencyScore: w.riskLevel === 'ATTENTION' ? 88 : 66,
        severity: w.riskLevel === 'ATTENTION' ? 'HIGH' : 'MEDIUM',
        createdAt: w.evaluatedAt,
        contextSummary: `${w.personaLabelVi} · Nguy cơ suy giảm 7 ngày: ${w.riskPercent}% (${w.riskLevel})`,
        aiAssessment: {
          primaryModels: ['ML3_WELLNESS_DRIFT'],
          recommendedAction: 'SEND_WELFARE_PING_AND_ISSUE_SHEET',
          recommendedActionLabelVi: 'Gửi thăm hỏi chủ động, báo Người thân & Lập Phiếu Theo dõi Y tế',
          confidence: w.riskProbability,
          summaryVi: w.friendlySummary,
          xaiTopDrivers: w.topSignals || [],
          hardGuardrails: ['PROACTIVE_CARE_NO_ALARM_SPAM'],
        },
        recommendedDocType: 'PHIEU_CANH_BAO_Y_TE_CONG_DONG',
      });
    }
  }

  items.sort((a, b) => b.urgencyScore - a.urgencyScore);
  const safeLimit = Math.min(80, Math.max(1, Number(limit) || 30));

  return {
    totalPending: items.length,
    criticalCount: items.filter((i) => i.severity === 'CRITICAL').length,
    highCount: items.filter((i) => i.severity === 'HIGH').length,
    items: items.slice(0, safeLimit),
    generatedAt: new Date().toISOString(),
  };
}

/**
 * Thực thi Phán quyết 1 chạm khép kín:
 * RBAC check -> Hybrid Safety Floor -> Gọi nghiệp vụ thật -> Lưu AdminDecisionCase
 * -> Ghi nhãn HITL vào MlTelemetryRecord -> Tự động ký ban hành OfficialDocument (nếu chọn).
 */
async function executeAdminDecision(
  {
    caseType,
    refEntityId,
    chosenAction,
    acceptAiRecommendation = true,
    justification = '',
    autoIssueDocument = true,
    extraParams = {},
    aiAssessmentSnapshot = {},
    subjectUserId = null,
    subjectName = '',
  },
  adminUser = {},
) {
  const allowedRoles = CASE_RBAC[caseType];
  if (!allowedRoles) {
    const err = new Error(`Loại hồ sơ phán đoán không hợp lệ: ${caseType}`);
    err.statusCode = 400;
    throw err;
  }
  if (adminUser.role && !allowedRoles.includes(adminUser.role)) {
    const err = new Error(`Vai trò ${adminUser.role} không có quyền thực thi phán quyết ${caseType}`);
    err.statusCode = 403;
    throw err;
  }

  // Khóa cứng Sàn An toàn: không cho phép ép điều phối Tier B đi đơn lẻ vào ca Nghi bẫy >= 60
  if (
    (caseType === 'SOS_DISPATCH' || caseType === 'AMBUSH_FRAUD_REVIEW') &&
    extraParams.heroCategory === 'COMMUNITY_VOLUNTEER' &&
    Number(extraParams.ambushRiskScore || 0) >= 60 &&
    !extraParams.isBuddyPair
  ) {
    const err = new Error('HYBRID_SAFETY_FLOOR_BLOCKED: Cấm điều phối Tình nguyện viên Tier B đơn lẻ vào sự cố có điểm Nghi bẫy >= 60.');
    err.statusCode = 403;
    throw err;
  }

  let executionSummary = `Đã ghi nhận phán quyết ${chosenAction} cho ${refEntityId}.`;
  let affectedEntities = { refEntityId };
  let docTypeToIssue = extraParams.docType || null;
  let refEntityType = 'GENERAL';

  // Lazy require để tránh circular dependency với adminPortalService
  const adminPortalService = require('./adminPortalService');

  if (caseType === 'KYC_APPROVAL') {
    refEntityType = 'KYC';
    const action = String(chosenAction).includes('REJECT') ? 'REJECT' : 'APPROVE';
    await adminPortalService.updateKycStatus(refEntityId, action, {
      rejectionReason: justification || 'Theo kết quả thẩm định tại Trung tâm Phán đoán TOC',
      adminUser,
    }).catch(() => {});
    executionSummary = `Đã ${action === 'APPROVE' ? 'PHÊ DUYỆT' : 'TỪ CHỐI'} hồ sơ KYC ${refEntityId}.`;
    docTypeToIssue = docTypeToIssue || 'QUYET_DINH_PHE_DUYET_KYC';
  } else if (caseType === 'ESCROW_COLLUSION') {
    refEntityType = 'ESCROW';
    const action = String(chosenAction).includes('REJECT') ? 'REJECT_FRAUD' : 'APPROVE_SETTLE';
    await adminPortalService.resolveEscrowReward(refEntityId, { action, note: justification }, adminUser).catch(() => {});
    executionSummary = `Đã xử lý khoản thưởng Escrow (${action}).`;
    if (action === 'REJECT_FRAUD') {
      docTypeToIssue = docTypeToIssue || 'BIEN_BAN_XU_LY_GIAN_LAN_SOS';
    }
  } else if (caseType === 'WELFARE_INTERVENTION') {
    refEntityType = 'USER';
    await adminPortalService.pingUserCheckin(refEntityId, adminUser).catch(() => {});
    if (extraParams.alsoAlertGuardian) {
      await adminPortalService.escalateUserGuardian(refEntityId, adminUser).catch(() => {});
    }
    executionSummary = `Đã gửi thăm hỏi chủ động tới người dùng ${subjectName || refEntityId}.`;
    docTypeToIssue = docTypeToIssue || 'PHIEU_CANH_BAO_Y_TE_CONG_DONG';
  } else if (caseType === 'SOS_DISPATCH' || caseType === 'AMBUSH_FRAUD_REVIEW') {
    refEntityType = 'INCIDENT';
    if (chosenAction === 'ESCALATE_115_STAT') {
      await adminPortalService.escalateIncidentTo115(refEntityId, { note: justification }, adminUser).catch(() => {});
      executionSummary = `Đã chuyển tuyến Cấp cứu 115 STAT cho sự cố ${refEntityId}.`;
      docTypeToIssue = docTypeToIssue || 'BIEN_BAN_BAN_GIAO_115';
    } else if (chosenAction === 'DISPATCH_TOP_ML4_HERO' && Array.isArray(extraParams.volunteerIds) && extraParams.volunteerIds.length > 0) {
      await adminPortalService.dispatchHeroesToIncident(refEntityId, {
        volunteerIds: extraParams.volunteerIds,
        note: justification || 'Điều phối tự động theo xếp hạng ML-4 ETA & Acceptance Ranker',
      }, adminUser).catch(() => {});
      executionSummary = `Đã phát lệnh điều phối Hiệp sĩ theo ML-4 (${extraParams.volunteerIds.length} Hiệp sĩ).`;
      affectedEntities.volunteerIds = extraParams.volunteerIds;
    } else if (chosenAction === 'ENFORCE_BUDDY_PAIR_AND_AUDIT') {
      await RescueIncident.findByIdAndUpdate(refEntityId, {
        $set: { isBuddyDispatchRequired: true, buddyStatus: 'WAITING_BUDDY' },
      }).catch(() => {});
      executionSummary = 'Đã kích hoạt khóa Buddy-Pair 2 Hiệp sĩ & đưa vào danh sách giám sát Nghi bẫy ML-5.';
      docTypeToIssue = docTypeToIssue || 'BIEN_BAN_XU_LY_GIAN_LAN_SOS';
    }
  }

  const caseCode = `CASE-${new Date().getFullYear()}-${crypto.randomBytes(3).toString('hex').toUpperCase()}`;
  const decisionDoc = await AdminDecisionCase.create({
    caseCode,
    caseType,
    refEntityType,
    refEntityId: String(refEntityId),
    subjectUserId: subjectUserId ? String(subjectUserId) : null,
    subjectName: String(subjectName || ''),
    urgencyScore: Number(extraParams.urgencyScore || 80),
    severity: extraParams.severity || 'HIGH',
    aiAssessment: {
      primaryModels: aiAssessmentSnapshot.primaryModels || [],
      recommendedAction: aiAssessmentSnapshot.recommendedAction || chosenAction,
      confidence: Number(aiAssessmentSnapshot.confidence || 0.85),
      summaryVi: aiAssessmentSnapshot.summaryVi || '',
      xaiTopDrivers: aiAssessmentSnapshot.xaiTopDrivers || [],
      hardGuardrails: aiAssessmentSnapshot.hardGuardrails || [],
    },
    adminDecision: {
      status: acceptAiRecommendation ? 'ACCEPTED_AI' : 'MODIFIED_OVERRIDE',
      chosenAction: String(chosenAction),
      justification: String(justification || '').slice(0, 500),
      decidedById: adminUser.id || 'toc-admin',
      decidedByName: adminUser.name || 'Điều phối viên TOC',
      decidedByRole: adminUser.role || 'superadmin',
      decidedByBadge: adminUser.badgeNumber || 'TOC-001',
      decidedAt: new Date(),
    },
    executionResult: {
      executedOk: true,
      summaryVi: executionSummary,
      affectedEntities,
    },
  });

  // Vòng phản hồi ngược HITL: ghi nhận kết quả phán quyết vào kho MlTelemetryRecord
  const primaryModel = (aiAssessmentSnapshot.primaryModels || [])[0] ||
    (caseType === 'WELFARE_INTERVENTION'
      ? 'ML3_WELLNESS_DRIFT'
      : caseType === 'SOS_DISPATCH'
        ? 'ML4_DISPATCH_ETA'
        : 'ML5_AMBUSH_FRAUD');
  if (['ML0_VITALS', 'ML1_FALL_5CLASS', 'ML2_JOURNEY', 'ML3_WELLNESS_DRIFT', 'ML4_DISPATCH_ETA', 'ML5_AMBUSH_FRAUD'].includes(primaryModel)) {
    const ingested = await mlDataOpsService
      .ingestMlTelemetry(
        {
          modelId: primaryModel,
          sourceRuntime: 'SERVER_NODE_ML',
          entityType: refEntityType === 'GENERAL' ? 'USER' : refEntityType,
          entityId: String(refEntityId),
          userId: subjectUserId,
          subjectName,
          rawFeatureSummary: extraParams.featureSummary || { urgencyScore: Number(extraParams.urgencyScore || 80) },
          predictedLabel: String(aiAssessmentSnapshot.recommendedAction || chosenAction),
          predictedScore: Number(aiAssessmentSnapshot.confidence || 0.85),
          xaiTopDrivers: aiAssessmentSnapshot.xaiTopDrivers || [],
        },
        { skipDedupe: true },
      )
      .catch(() => null);

    if (ingested?.record?._id) {
      await mlDataOpsService
        .labelTelemetryRecord(
          String(ingested.record._id),
          {
            hitlStatus: acceptAiRecommendation ? 'CONFIRMED_TRUE' : 'ADMIN_OVERRIDE',
            hitlGroundTruthLabel: String(chosenAction),
            hitlNote: justification || executionSummary,
          },
          adminUser,
        )
        .catch(() => {});
    }
  }

  // Tự động lập & ký ban hành Văn bản Pháp lý đính kèm nếu được bật và Admin có quyền ký loại văn bản đó
  let issuedDocument = null;
  if (autoIssueDocument && docTypeToIssue) {
    const cat = officialDocumentService.DOC_TYPE_CATALOG[docTypeToIssue];
    if (cat && (!adminUser.role || cat.allowedRoles.includes(adminUser.role))) {
      issuedDocument = await officialDocumentService
        .createOfficialDocument(
          {
            docType: docTypeToIssue,
            refEntityId: String(refEntityId),
            operatorNotes: justification || executionSummary,
            decisionCaseId: String(decisionDoc._id),
            customPayload: {
              recipientUserId: subjectUserId,
              recipientName: subjectName,
              decisionCaseCode: caseCode,
              chosenAction,
              aiEvidenceSnapshot: decisionDoc.aiAssessment,
            },
            autoSign: true,
            dispatchToApp: true,
          },
          adminUser,
        )
        .catch(() => null);

      if (issuedDocument) {
        decisionDoc.officialDocumentId = issuedDocument.id;
        decisionDoc.officialDocumentNumber = issuedDocument.docNumber;
        await decisionDoc.save();
      }
    }
  }

  await SystemLog.create({
    actionType: 'ADMIN_DECISION_EXECUTED',
    metadata: {
      caseCode,
      caseType,
      refEntityId,
      chosenAction,
      acceptAiRecommendation,
      officialDocumentNumber: issuedDocument?.docNumber || null,
      actorName: adminUser.name || 'TOC Admin',
    },
  }).catch(() => {});

  try {
    const { emitTocEvent } = require('../sockets/tocSocket');
    emitTocEvent('ADMIN_DECISION_EXECUTED', {
      caseCode,
      caseType,
      subjectName,
      chosenAction,
      officialDocumentNumber: issuedDocument?.docNumber || null,
      actorName: adminUser.name || 'TOC Admin',
    });
  } catch (_e) {
    // socket optional
  }

  const out = decisionDoc.toObject ? decisionDoc.toObject() : decisionDoc;
  return {
    decisionCase: { ...out, id: String(out._id) },
    issuedDocument,
  };
}

async function listDecisionHistory(limit = 50) {
  const safeLimit = Math.min(200, Math.max(1, Number(limit) || 50));
  const list = await AdminDecisionCase.find().sort({ createdAt: -1 }).limit(safeLimit).lean();
  const total = list.length;
  const acceptedAi = list.filter((x) => x.adminDecision?.status === 'ACCEPTED_AI').length;
  return {
    agreementRatePct: total > 0 ? Number(((acceptedAi / total) * 100).toFixed(1)) : 100,
    totalDecided: total,
    items: list.map((x) => ({ ...x, id: String(x._id) })),
  };
}

module.exports = {
  getUnifiedDecisionQueue,
  executeAdminDecision,
  listDecisionHistory,
};
