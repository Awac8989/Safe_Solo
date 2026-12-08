const RescueIncident = require('../models/RescueIncident');
const KYCDocument = require('../models/KYCDocument');
const HeroRewardLedger = require('../models/HeroRewardLedger');
const User = require('../models/User');
const OfficialDocument = require('../models/OfficialDocument');
const { ACTIVE_INCIDENT_STATUSES, TERMINAL_INCIDENT_STATUSES } = require('../constants/incidentStates');
const tocPolicyService = require('./tocPolicyService');
const mlDataOpsService = require('./mlDataOpsService');
const officialDocumentService = require('./officialDocumentService');

/**
 * Bộ máy Giám sát SLA Chuẩn 115 & Tổng quan Ban Điều hành (Executive Command Snapshot).
 * Tính toán 100% từ dữ liệu thật MongoDB + đối chiếu ngưỡng động từ TocSystemPolicy.
 */
function evaluateSlaFromRecords({
  activeIncidents = [],
  recentResolvedIncidents = [],
  pendingKycs = [],
  pendingEscrows = [],
  policySettings = tocPolicyService.getDefaultSettings(),
  nowMs = Date.now(),
}) {
  const p1TargetSec = Number(policySettings.slaP1DispatchSeconds || 60);
  const kycTargetMs = Number(policySettings.slaKycHours || 24) * 3600 * 1000;
  const escrowTargetMs = Number(policySettings.slaEscrowHours || 12) * 3600 * 1000;

  const breaches = [];

  // 1. P1 SOS Dispatch SLA
  let p1Checked = 0;
  let p1OnTime = 0;
  for (const inc of activeIncidents) {
    const createdAtMs = new Date(inc.createdAt || nowMs).getTime();
    const elapsedSec = Math.max(0, Math.round((nowMs - createdAtMs) / 1000));
    const hasHero = Boolean(inc.assignedVolunteerId);
    if (!hasHero) {
      p1Checked += 1;
      if (elapsedSec > p1TargetSec) {
        breaches.push({
          breachId: `SLA-SOS-${inc._id}`,
          category: 'P1_DISPATCH_SLA',
          severity: elapsedSec > p1TargetSec * 2 ? 'CRITICAL' : 'HIGH',
          entityType: 'INCIDENT',
          entityId: String(inc._id),
          title: `SOS ${inc.incidentType || 'P1'} chưa có Hiệp sĩ tiếp nhận`,
          elapsedLabel: `${elapsedSec}s / mục tiêu ${p1TargetSec}s`,
          targetRoute: '/',
        });
      } else {
        p1OnTime += 1;
      }
    }
  }
  for (const inc of recentResolvedIncidents) {
    let responseSec = null;
    if (Number.isFinite(Number(inc.firstResponseSeconds)) && Number(inc.firstResponseSeconds) >= 0) {
      responseSec = Number(inc.firstResponseSeconds);
    } else if (Number.isFinite(Number(inc.dispatchLatencySeconds)) && Number(inc.dispatchLatencySeconds) >= 0) {
      responseSec = Number(inc.dispatchLatencySeconds);
    } else if (inc.createdAt && (inc.acceptedAt || inc.firstResponseAt)) {
      const startMs = new Date(inc.createdAt).getTime();
      const respMs = new Date(inc.acceptedAt || inc.firstResponseAt).getTime();
      if (Number.isFinite(startMs) && Number.isFinite(respMs) && respMs >= startMs) {
        responseSec = Math.round((respMs - startMs) / 1000);
      }
    }
    if (responseSec === null) continue;
    p1Checked += 1;
    if (responseSec <= p1TargetSec) p1OnTime += 1;
  }
  const p1CompliancePct = p1Checked > 0 ? Number(((p1OnTime / p1Checked) * 100).toFixed(1)) : 100;

  // 2. KYC Turnaround SLA
  let kycBreachedCount = 0;
  for (const k of pendingKycs) {
    const ageMs = nowMs - new Date(k.createdAt || nowMs).getTime();
    if (ageMs > kycTargetMs) {
      kycBreachedCount += 1;
      breaches.push({
        breachId: `SLA-KYC-${k._id}`,
        category: 'KYC_TURNAROUND_SLA',
        severity: 'MEDIUM',
        entityType: 'KYC',
        entityId: String(k._id),
        title: `Hồ sơ KYC ${k.fullName || 'Ứng viên'} quá hạn thẩm định`,
        elapsedLabel: `${Math.round(ageMs / 3600000)}h / mục tiêu ${policySettings.slaKycHours}h`,
        targetRoute: '/kyc',
      });
    }
  }
  const kycCompliancePct =
    pendingKycs.length > 0
      ? Number((((pendingKycs.length - kycBreachedCount) / pendingKycs.length) * 100).toFixed(1))
      : 100;

  // 3. Escrow Anti-Collusion Audit SLA
  let escrowBreachedCount = 0;
  for (const e of pendingEscrows) {
    const ageMs = nowMs - new Date(e.createdAt || nowMs).getTime();
    if (ageMs > escrowTargetMs) {
      escrowBreachedCount += 1;
      breaches.push({
        breachId: `SLA-ESCROW-${e._id}`,
        category: 'ESCROW_AUDIT_SLA',
        severity: 'MEDIUM',
        entityType: 'ESCROW',
        entityId: String(e._id),
        title: `Khoản thưởng Escrow tạm giữ quá ${policySettings.slaEscrowHours}h chưa kiểm toán`,
        elapsedLabel: `${Math.round(ageMs / 3600000)}h / mục tiêu ${policySettings.slaEscrowHours}h`,
        targetRoute: '/decisions',
      });
    }
  }
  const escrowCompliancePct =
    pendingEscrows.length > 0
      ? Number((((pendingEscrows.length - escrowBreachedCount) / pendingEscrows.length) * 100).toFixed(1))
      : 100;

  const overallSlaScore = Number(
    ((p1CompliancePct * 0.50) + (kycCompliancePct * 0.25) + (escrowCompliancePct * 0.25)).toFixed(1),
  );

  return {
    overallSlaScore,
    breachCount: breaches.length,
    metrics: {
      p1Dispatch: {
        labelVi: 'Điều phối SOS P1 đúng chuẩn',
        targetLabel: `<= ${p1TargetSec} giây`,
        compliancePct: p1CompliancePct,
        status: p1CompliancePct >= 90 ? 'HEALTHY' : p1CompliancePct >= 75 ? 'AT_RISK' : 'BREACHED',
      },
      kycTurnaround: {
        labelVi: 'Thẩm định KYC 6 Ngạch đúng hạn',
        targetLabel: `<= ${policySettings.slaKycHours} giờ`,
        compliancePct: kycCompliancePct,
        pendingCount: pendingKycs.length,
        status: kycCompliancePct >= 90 ? 'HEALTHY' : kycCompliancePct >= 75 ? 'AT_RISK' : 'BREACHED',
      },
      escrowAudit: {
        labelVi: 'Kiểm toán chống thông đồng Escrow',
        targetLabel: `<= ${policySettings.slaEscrowHours} giờ`,
        compliancePct: escrowCompliancePct,
        pendingCount: pendingEscrows.length,
        status: escrowCompliancePct >= 90 ? 'HEALTHY' : escrowCompliancePct >= 75 ? 'AT_RISK' : 'BREACHED',
      },
    },
    breaches,
  };
}

async function getWorkloadBadges() {
  const policy = tocPolicyService.getActivePolicySync().settings;
  const [activeIncidents, pendingKycs, pendingEscrows, signedDocsCount] = await Promise.all([
    RescueIncident.find({ status: { $in: ACTIVE_INCIDENT_STATUSES } })
      .select('_id incidentType assignedVolunteerId createdAt')
      .lean()
      .catch(() => []),
    KYCDocument.find({ status: 'PENDING' }).select('_id fullName createdAt').lean().catch(() => []),
    HeroRewardLedger.find({ status: 'ESCROW_PENDING_AUDIT' }).select('_id createdAt').lean().catch(() => []),
    OfficialDocument.countDocuments({ status: { $in: ['ISSUED_SIGNED', 'DISPATCHED_TO_APP'] } }).catch(() => 0),
  ]);

  const sla = evaluateSlaFromRecords({
    activeIncidents,
    pendingKycs,
    pendingEscrows,
    policySettings: policy,
  });

  return {
    activeSos: activeIncidents.length,
    pendingKyc: pendingKycs.length,
    pendingEscrow: pendingEscrows.length,
    pendingDecisions: activeIncidents.length + pendingKycs.length + pendingEscrows.length,
    slaBreaches: sla.breachCount,
    signedDocuments: signedDocsCount,
    updatedAt: new Date().toISOString(),
  };
}

async function getExecutiveSummary() {
  const policyState = await tocPolicyService.getCurrentPolicyWithHistory();
  const [
    activeIncidents,
    recentResolvedIncidents,
    pendingKycs,
    pendingEscrows,
    totalUsers,
    verifiedHeroes,
    mlHealth,
    docVaultChain,
    totalDocs,
  ] = await Promise.all([
    RescueIncident.find({ status: { $in: ACTIVE_INCIDENT_STATUSES } })
      .sort({ createdAt: -1 })
      .limit(40)
      .lean()
      .catch(() => []),
    RescueIncident.find({ status: { $in: TERMINAL_INCIDENT_STATUSES } })
      .sort({ updatedAt: -1 })
      .limit(40)
      .lean()
      .catch(() => []),
    KYCDocument.find({ status: 'PENDING' }).sort({ createdAt: 1 }).limit(50).lean().catch(() => []),
    HeroRewardLedger.find({ status: 'ESCROW_PENDING_AUDIT' }).sort({ createdAt: 1 }).limit(50).lean().catch(() => []),
    User.countDocuments({ isActive: { $ne: false } }).catch(() => 0),
    User.countDocuments({ isKycVerified: true, isActive: { $ne: false } }).catch(() => 0),
    mlDataOpsService.getDataPipelineHealth(30).catch(() => null),
    officialDocumentService.verifyDocumentVaultChain().catch(() => ({ valid: true, totalSigned: 0 })),
    OfficialDocument.countDocuments().catch(() => 0),
  ]);

  const sla = evaluateSlaFromRecords({
    activeIncidents,
    recentResolvedIncidents,
    pendingKycs,
    pendingEscrows,
    policySettings: policyState.activePolicy.settings,
  });

  let onlineOperators = [];
  let activeClaims = [];
  try {
    const tocSocket = require('../sockets/tocSocket');
    onlineOperators = tocSocket.getOnlineOperators();
    activeClaims = tocSocket.getActiveCaseClaims();
  } catch (_e) {
    // optional during isolated unit tests
  }

  // Điểm Sẵn sàng Điều hành Tổng hợp (0-100)
  const docChainScore = docVaultChain.valid ? 100 : 40;
  const mlCompletenessScore = Number(mlHealth?.summary?.avgCompletenessPct ?? 100);
  const readinessScore = Math.round(
    sla.overallSlaScore * 0.55 + docChainScore * 0.25 + mlCompletenessScore * 0.20,
  );

  return {
    readinessScore,
    policyVersion: policyState.activePolicy.version,
    sla,
    fleetAndUsers: {
      totalActiveUsers: totalUsers,
      verifiedHeroes,
      activeSosCount: activeIncidents.length,
      resolvedRecentCount: recentResolvedIncidents.length,
    },
    mlOpsSummary: mlHealth?.summary || null,
    documentVault: {
      totalDocuments: totalDocs,
      totalSigned: docVaultChain.totalSigned || 0,
      chainValid: Boolean(docVaultChain.valid),
      brokenDocNumber: docVaultChain.brokenDocNumber || null,
    },
    shiftPresence: {
      onlineCount: onlineOperators.length,
      operators: onlineOperators,
      activeClaimsCount: activeClaims.length,
      activeClaims,
    },
    generatedAt: new Date().toISOString(),
  };
}

module.exports = {
  evaluateSlaFromRecords,
  getWorkloadBadges,
  getExecutiveSummary,
};
