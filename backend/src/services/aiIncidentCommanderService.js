const mongoose = require('mongoose');
const RescueIncident = require('../models/RescueIncident');
const User = require('../models/User');
const VolunteerResponse = require('../models/VolunteerResponse');
const EmergencyMemo = require('../models/EmergencyMemo');
const HospitalTraumaCenter = require('../models/HospitalTraumaCenter');
const {
  resolveGuardiansForUser,
  resolveRealMedicalSnapshot,
  getPublicWebBaseUrl,
} = require('./guardianResolverService');
const communicationHubService = require('./communicationHubService');
const tocPolicyService = require('./tocPolicyService');
const heroAntiFraudService = require('./heroAntiFraudService');
const mlIntelligenceService = require('./mlIntelligenceService');
const emailService = require('./emailService');
const telegramBotService = require('./telegramBotService');
const officialDocumentService = require('./officialDocumentService');
const { getIo } = require('../sockets/socketServer');

/**
 * Rà soát tương tác thuốc & chống chỉ định cấp cứu (DrugShield Clinical Gate — Nhóm 30/36/40)
 */
function detectClinicalContraindications(medical = {}, incidentType = '') {
  const warnings = [];
  const allergies = String(medical.severeAllergies || medical.allergies || '').toLowerCase();
  const meds = String(medical.medications || '').toLowerCase();
  const conds = String(medical.conditions || '').toLowerCase();
  const implanted = String(medical.implantedDevices || '').toLowerCase();
  const incUpper = String(incidentType || '').toUpperCase();

  if (meds.includes('warfarin') || meds.includes('sintrom') || meds.includes('rivaroxaban') || meds.includes('apixaban') || meds.includes('dabigatran') || meds.includes('xarelto') || meds.includes('chống đông')) {
    warnings.push(
      incUpper.includes('STROKE') || incUpper.includes('FALL') || incUpper.includes('TRAUMA')
        ? 'BỆNH NHÂN ĐANG DÙNG THUỐC CHỐNG ĐÔNG (Warfarin/NOAC): Nguy cơ xuất huyết nội/não cao — BẮT BUỘC báo kíp 115 kiểm tra INR trước tiêu sợi huyết!'
        : 'Đang dùng thuốc chống đông máu: Cầm máu chặt & cảnh báo kíp 115 khi tiếp cận.',
    );
  }
  if (allergies.includes('penicillin') || allergies.includes('amoxicillin') || allergies.includes('augmentin') || allergies.includes('beta-lactam')) {
    warnings.push('DỊ ỨNG KHÁNG SINH NHÓM PENICILLIN / BETA-LACTAM: Tránh tuyệt đối Amoxicillin/Augmentin/Ampicillin.');
  }
  if (allergies.includes('nsaid') || allergies.includes('aspirin') || allergies.includes('ibuprofen')) {
    warnings.push('DỊ ỨNG NHÓM NSAID / ASPIRIN: Tránh Aspirin, Ibuprofen, Diclofenac khi xử trí giảm đau/tim mạch.');
  }
  if (conds.includes('hen') || conds.includes('asthma')) {
    warnings.push('TIỀN SỬ HEN PHẾ QUẢN: Tránh chẹn Beta không chọn lọc, lưu ý nguy cơ co thắt phế quản cấp.');
  }
  if (medical.hasEpiPen) {
    warnings.push('BỆNH NHÂN CÓ MANG BÚT TIÊM EPIPEN (Nguy cơ sốc phản vệ nặng): Tìm bút tiêm trong túi áo/ba lô nếu khó thở, nổi mề đay.');
  }
  if (implanted && !implanted.includes('không') && !implanted.includes('chưa')) {
    warnings.push(`CÓ THIẾT BỊ CẤY GHÉP (${medical.implantedDevices}): Dán bản cực AED cách vị trí thiết bị ít nhất 8 cm.`);
  }
  return warnings;
}

/**
 * Chọn 1 trong 7 Kịch bản Phản ứng Động (Scenario Playbooks) dựa trên dữ liệu thật
 */
function selectScenarioPlaybook({ incident = {}, vitals = {}, ambushScore = 0, policySettings = tocPolicyService.getDefaultSettings() }) {
  const incType = String(incident.incidentType || incident.type || 'SOS_EMERGENCY').toUpperCase();
  const sev = String(incident.severityLevel || '').toUpperCase();
  const covert = Boolean(incident.covert || sev === 'P0_SILENT' || incType.includes('DURESS'));
  const hr = Number(vitals.heartRate || 0);
  const spo2 = Number(vitals.spo2 || 0);
  const buddyThreshold = Number(policySettings.ml5BuddyPairThreshold || 60);

  if (covert) {
    return {
      code: 'SILENT_DURESS_PROTOCOL',
      labelVi: 'Giao thức Bí mật P0 (Duress — Nạn nhân bị khống chế)',
      severityTag: 'P0_SILENT',
      goldenMinutesTarget: 8,
      forbidRemoteSiren: true,
      forbidVictimContact: true,
      enforceBuddyPair: true,
      priorityAdviceVi: 'TUYỆT ĐỐI KHÔNG hú còi 100dB, KHÔNG gọi điện/nhắn tin vào máy nạn nhân. Kích hoạt thu âm ẩn Safe Vault & phối hợp Công an 113 + cặp Buddy-Pair.',
    };
  }

  if (
    incType.includes('CARDIAC') ||
    incType.includes('ARREST') ||
    incType.includes('AFIB') ||
    (spo2 > 0 && spo2 < 90) ||
    (hr > 0 && (hr < 42 || hr >= 165))
  ) {
    return {
      code: 'CARDIAC_ARREST_AED_PROTOCOL',
      labelVi: 'Giao thức Ngừng tim / Suy hô hấp Cấp (CPR + OpenAED)',
      severityTag: 'P1_CRITICAL',
      goldenMinutesTarget: 8,
      forbidRemoteSiren: false,
      forbidVictimContact: false,
      enforceBuddyPair: false,
      priorityAdviceVi: 'Cửa sổ vàng 4–8 phút: Ưu tiên Hiệp sĩ Tier S/Y tế mang máy sốc tim OpenAED, mở CPR Coach 110 nhịp/phút và Tiền báo SBAR 115 ngay!',
    };
  }

  if (incType.includes('STROKE') || incType.includes('BEFAST') || incType.includes('SOFT_COLLAPSE')) {
    return {
      code: 'STROKE_BEFAST_PROTOCOL',
      labelVi: 'Giao thức Đột quỵ Giờ Vàng 4.5h (BE-FAST)',
      severityTag: 'P1_CRITICAL',
      goldenMinutesTarget: 20,
      forbidRemoteSiren: false,
      forbidVictimContact: false,
      enforceBuddyPair: false,
      priorityAdviceVi: 'Ghi nhận mốc khởi phát triệu chứng (Last-Known-Well), kiểm tra thuốc chống đông từ Hồ sơ Y tế và tiền báo Đơn vị Đột quỵ tuyến đầu (BV Chợ Rẫy / BV 115).',
    };
  }

  if (ambushScore >= buddyThreshold) {
    return {
      code: 'AMBUSH_FRAUD_GUARD_PROTOCOL',
      labelVi: `Giao thức Phòng Chống Bẫy / Báo Giả (ML-5: ${ambushScore}/100)`,
      severityTag: 'P1_SECURITY',
      goldenMinutesTarget: 15,
      forbidRemoteSiren: false,
      forbidVictimContact: false,
      enforceBuddyPair: true,
      priorityAdviceVi: `KHÓA CỨNG AN TOÀN: Điểm ML-5 đạt ${ambushScore}/100 (≥ ngưỡng ${buddyThreshold}). CẤM điều Tình nguyện viên Tier B đi đơn lẻ; bắt buộc cặp Buddy-Pair (2 người) + Check-in HeroShield 3 phút.`,
    };
  }

  if (incType.includes('FALL') || incType.includes('TRAUMA') || incType.includes('ACCIDENT') || incType.includes('BLEED')) {
    return {
      code: 'TRAUMA_FALL_PROTOCOL',
      labelVi: 'Giao thức Té ngã 4 Pha / Chấn thương Ngoại viện',
      severityTag: 'P1_CRITICAL',
      goldenMinutesTarget: 15,
      forbidRemoteSiren: false,
      forbidVictimContact: false,
      enforceBuddyPair: false,
      priorityAdviceVi: 'Ưu tiên giữ cố định cột sống cổ (C-Spine), đánh giá chảy máu (Garô CAT nếu phun tia), kiểm tra nhóm máu & chuẩn bị Tiền báo 115.',
    };
  }

  if (incType.includes('DEADMAN') || incType.includes('JOURNEY') || incType.includes('TIMER') || incType.includes('WELFARE')) {
    return {
      code: 'WELFARE_DEADMAN_PROTOCOL',
      labelVi: 'Giao thức Kiểm tra Bình an (Quá hạn Dead-Man / Lệch tuyến)',
      severityTag: 'P2_URGENT',
      goldenMinutesTarget: 25,
      forbidRemoteSiren: false,
      forbidVictimContact: false,
      enforceBuddyPair: false,
      priorityAdviceVi: 'Thực hiện nấc thang xác minh: Ping đa kênh người thân → Điều Hiệp sĩ xác minh cửa hộ → Chỉ mở Két Break-Glass Điều 23 BLHS khi không có phản hồi.',
    };
  }

  return {
    code: 'STANDARD_SOS_PROTOCOL',
    labelVi: 'Giao thức Điều phối Khẩn cấp Chuẩn 115',
    severityTag: 'P1_CRITICAL',
    goldenMinutesTarget: 15,
    forbidRemoteSiren: false,
    forbidVictimContact: false,
    enforceBuddyPair: false,
    priorityAdviceVi: 'Song song xác nhận Người thân (Gmail/Telegram ACK), phái Hiệp sĩ xếp hạng ML-4 gần nhất và sẵn sàng Tiền báo SBAR 115.',
  };
}

/**
 * Pure builder dùng được cho cả MongoDB thật & Unit Test offline (ZERO MOCK DATA)
 */
function buildBriefingFromContext({
  incident,
  victim = {},
  medical = {},
  guardians = [],
  responses = [],
  memos = [],
  commsLogs = [],
  ml4Candidates = [],
  ambushEval = null,
  nearestHospital = null,
  policySettings = tocPolicyService.getDefaultSettings(),
}) {
  const incidentId = String(incident._id || incident.id || 'UNKNOWN');
  const createdMs = incident.createdAt ? new Date(incident.createdAt).getTime() : Date.now();
  const elapsedMinutes = Math.max(0, Math.round((Date.now() - createdMs) / 60000));

  const vitals = {
    heartRate: Number(incident.vitals?.heartRate || victim.lastHeartRate || 0) || null,
    spo2: Number(incident.vitals?.spo2 || victim.lastSpO2 || 0) || null,
    rhythm: incident.vitals?.strokeRisk || incident.vitals?.status || (incident.vitals?.heartRate ? 'Đang truyền trực tiếp từ thiết bị' : 'Chưa có tín hiệu Watch'),
  };

  const ambushScore = Number(ambushEval?.score ?? incident.ambushRisk?.score ?? 0);
  const ambushDrivers = ambushEval?.xaiTopDrivers || incident.ambushRisk?.xaiTopDrivers || [];
  const credibilityScore = Math.max(5, Math.min(99, 100 - ambushScore));

  const playbook = selectScenarioPlaybook({ incident, vitals, ambushScore, policySettings });
  const clinicalContraindications = detectClinicalContraindications(medical, incident.incidentType);
  const remainingMinutes = Math.max(0, playbook.goldenMinutesTarget - elapsedMinutes);

  const guardianAcked = Boolean(
    incident.guardianAckStatus && incident.guardianAckStatus !== 'PENDING',
  ) || commsLogs.some((l) => l.status === 'ACKNOWLEDGED' && l.recipientRole === 'GUARDIAN');
  const guardianSentCount = commsLogs.filter((l) => l.recipientRole === 'GUARDIAN' && l.direction === 'OUTBOUND').length;
  const acceptedHeroes = responses.filter((r) => ['ACCEPTED', 'EN_ROUTE', 'ON_SCENE', 'ARRIVED'].includes(String(r.status || '').toUpperCase()));
  const has115PreAlert = Boolean(
    incident.escalated115At ||
      incident.status === 'HANDED_OVER_115' ||
      commsLogs.some((l) => l.templateType === 'HOSPITAL_115_SBAR') ||
      (incident.auditTrail || []).some((a) => String(a.action || '').includes('115') || String(a.action || '').includes('SBAR')),
  );
  const sirenOrVaultExecuted = (incident.auditTrail || []).some((a) =>
    ['SOP_REMOTE_SIREN_TRIGGERED', 'SOP_COVERT_VAULT_STARTED'].includes(String(a.action || '')),
  );
  const isResolved = ['RESOLVED', 'CLOSED', 'CANCELLED', 'CANCELLED_FALSE_ALARM'].includes(
    String(incident.status || '').toUpperCase(),
  );

  const latestMemo = memos[0] || null;
  const completedAuditMap = new Map();
  for (const a of incident.auditTrail || []) {
    if (a.action) completedAuditMap.set(String(a.action), a);
  }

  const sopSteps = [
    {
      code: 'SOP_NOTIFY_GUARDIANS',
      mode: guardianAcked ? 'AUTO_GUARDED' : 'ONE_CLICK_EXECUTE',
      label: playbook.forbidVictimContact
        ? 'Phát cảnh báo mật Duress (Cấm gọi nạn nhân) cho Người bảo hộ'
        : `Thông báo & Nhận xác nhận ACK từ Người bảo hộ (${guardians.length} liên hệ)`,
      status: guardianAcked ? 'COMPLETED' : 'PENDING',
      autoExecuted: guardianSentCount > 0,
      canExecute: !isResolved,
      actor: guardianAcked ? incident.guardianAckBy || 'Người bảo hộ (ACK)' : null,
      completedAt: guardianAcked ? incident.guardianAckAt || new Date().toISOString() : null,
      description: guardianAcked
        ? `Người bảo hộ đã xác nhận (${incident.guardianAckStatus || 'ACKNOWLEDGED'}). Đã tự động dừng chuỗi nhắc lặp.`
        : `Đã gửi ${guardianSentCount} bản tin Gmail/Telegram. Bấm để gửi nhắc khẩn kèm nút 1-Click ACK.`,
    },
    {
      code: 'SOP_DISPATCH_TOP_HEROES',
      mode: 'ONE_CLICK_EXECUTE',
      label: playbook.enforceBuddyPair
        ? 'Điều phối cặp Hiệp sĩ Buddy-Pair (ML-4 · Cấm Tier B đi lẻ)'
        : 'Điều phối Hiệp sĩ KYC xếp hạng cao nhất (ML-4 ETA)',
      status: acceptedHeroes.length > 0 ? 'COMPLETED' : 'PENDING',
      autoExecuted: false,
      canExecute: !isResolved,
      actor: acceptedHeroes.length > 0 ? `${acceptedHeroes.length} Hiệp sĩ đã nhận ca` : null,
      completedAt: acceptedHeroes[0]?.acceptedAt || acceptedHeroes[0]?.updatedAt || null,
      description:
        acceptedHeroes.length > 0
          ? `Đang tiếp cận: ${acceptedHeroes.map((h) => h.volunteerName || h.volunteerId).join(', ')}.`
          : ml4Candidates.length > 0
            ? `Đề xuất ML-4 hàng đầu: ${ml4Candidates[0].fullName} (ETA ~${ml4Candidates[0].predictedEtaMin}p, điểm ${ml4Candidates[0].mlDispatchScore}/100).`
            : 'Quét và phát lệnh tới Hiệp sĩ KYC sẵn sàng gần tọa độ nạn nhân nhất.',
    },
    {
      code: 'SOP_EXPAND_RING2_BUDDY',
      mode: 'ONE_CLICK_EXECUTE',
      label: 'Mở rộng bán kính Vòng 2 (5.0 km) / Gọi chi viện Buddy-Pair',
      status: String(incident.status || '') === 'DISPATCHING_R2' || Number(incident.dispatchRadiusKm || 0) >= 5 ? 'COMPLETED' : 'PENDING',
      autoExecuted: false,
      canExecute: !isResolved,
      actor: completedAuditMap.get('DISPATCH_RING_EXPANDED')?.actorName || null,
      completedAt: completedAuditMap.get('DISPATCH_RING_EXPANDED')?.timestamp || null,
      description: 'Mở rộng quét tới 5km để bổ sung Hiệp sĩ Tier S/A hoặc slot hỗ trợ mang máy sốc tim AED.',
    },
    {
      code: 'SOP_PREALERT_HOSPITAL_115',
      mode: 'ONE_CLICK_EXECUTE',
      label: `Tiền báo Bệnh viện 115 (${nearestHospital?.hospitalName || 'Tuyến đầu'}) + Ký Phiếu BB-115`,
      status: has115PreAlert ? 'COMPLETED' : 'PENDING',
      autoExecuted: false,
      canExecute: !isResolved,
      actor: completedAuditMap.get('SOP_PREALERT_HOSPITAL_115')?.actorName || null,
      completedAt: incident.escalated115At || completedAuditMap.get('SOP_PREALERT_HOSPITAL_115')?.timestamp || null,
      description:
        'Tự động lập & ký số HMAC-SHA256 Phiếu Bàn giao SBAR (BB-115), gửi Email Lâm sàng SBAR tới đầu mối 115 kèm cảnh báo chống chỉ định thuốc.',
    },
    {
      code: 'SOP_REMOTE_SIREN_OR_COVERT_VAULT',
      mode: playbook.forbidRemoteSiren ? 'HARD_BLOCKED' : 'ONE_CLICK_EXECUTE',
      label: playbook.forbidRemoteSiren
        ? '🔒 [KHÓA CỨNG DURESS] Cấm còi 100dB → Bật Thu âm Bí mật Safe Vault'
        : 'Kích hoạt Còi hú 100dB từ xa trên thiết bị nạn nhân',
      status: sirenOrVaultExecuted ? 'COMPLETED' : 'PENDING',
      autoExecuted: false,
      canExecute: !isResolved,
      hardBlockedSiren: playbook.forbidRemoteSiren,
      actor:
        completedAuditMap.get('SOP_COVERT_VAULT_STARTED')?.actorName ||
        completedAuditMap.get('SOP_REMOTE_SIREN_TRIGGERED')?.actorName ||
        null,
      completedAt:
        completedAuditMap.get('SOP_COVERT_VAULT_STARTED')?.timestamp ||
        completedAuditMap.get('SOP_REMOTE_SIREN_TRIGGERED')?.timestamp ||
        null,
      description: playbook.forbidRemoteSiren
        ? 'Hệ thống KHÓA CỨNG không phát tiếng còi hú để bảo vệ tính mạng nạn nhân bị khống chế; bấm nút sẽ kích hoạt ghi âm mật Safe Vault.'
        : 'Phát còi báo động khẩn cấp từ xa giúp người xung quanh & Hiệp sĩ nhanh chóng định vị nạn nhân.',
    },
    {
      code: 'SOP_RESOLVE_ALL_CLEAR',
      mode: 'ONE_CLICK_EXECUTE',
      label: 'Đóng ca An toàn & Tự động gửi Thông báo All-Clear (Gmail + Telegram)',
      status: isResolved ? 'COMPLETED' : 'PENDING',
      autoExecuted: false,
      canExecute: !isResolved,
      actor: completedAuditMap.get('SOP_RESOLVE_ALL_CLEAR')?.actorName || null,
      completedAt: incident.resolvedAt || null,
      description: 'Xác nhận nạn nhân đã an toàn / đã bàn giao 115, giải phóng trạng thái SOS và gửi thông báo an tâm tới toàn bộ người thân.',
    },
  ];

  const primaryGuardian = guardians[0];
  return {
    incidentId,
    victimName: victim.fullName || incident.victimName || 'Người dùng SafeSolo',
    incidentType: incident.incidentType || incident.type || 'SOS_EMERGENCY',
    incidentStatus: incident.status || 'OPEN',
    covert: playbook.forbidVictimContact,
    playbook,
    credibilityScore,
    credibilityVerdict:
      ambushScore >= Number(policySettings.ml5BuddyPairThreshold || 60)
        ? `CẦN THẬN TRỌNG (ML-5 Nghi bẫy ${ambushScore}/100 — Bắt buộc Buddy-Pair)`
        : `TIN CẬY CAO (${credibilityScore}% sự cố thực tế · ML-5 rủi ro ${ambushScore}/100)`,
    riskLevel: playbook.severityTag,
    ambushAssessment: {
      score: ambushScore,
      xaiTopDrivers: ambushDrivers,
      enforceBuddyPair: playbook.enforceBuddyPair,
    },
    ml4TopCandidates: ml4Candidates.slice(0, 3),
    clinicalContraindications,
    commsStatus: {
      totalDispatched: commsLogs.filter((l) => l.direction === 'OUTBOUND').length,
      guardianAcked,
      guardianAckStatus: incident.guardianAckStatus || (guardianAcked ? 'ACKNOWLEDGED' : 'PENDING'),
      recentLogs: commsLogs.slice(0, 6),
    },
    nearestHospital: nearestHospital
      ? {
          name: nearestHospital.hospitalName,
          address: nearestHospital.address,
          hotline115: nearestHospital.hotline115,
        }
      : null,
    multimodalAnalysis: {
      audio: {
        decibelPeak: latestMemo?.decibelPeak || 0,
        detectedKeywords: latestMemo ? ['ghi âm thực tế Safe Vault'] : [],
        transcript: latestMemo?.transcript || 'Chưa có bản ghi âm hiện trường (có thể kích hoạt thu âm Safe Vault).',
        ambientStatus: latestMemo ? `Bản ghi dài ${latestMemo.duration || 0}s` : 'Chờ dữ liệu âm thanh thật',
      },
      motion: {
        impactG: Number(incident.fallTelemetry?.impactG || 0),
        freeFallDurationMs: Number(incident.fallTelemetry?.freeFallDurationMs || 0),
        postImpactImmobilitySeconds: Number(incident.fallTelemetry?.immobilitySeconds || 0),
        status: incident.fallTelemetry?.detectedClass || (String(incident.incidentType || '').includes('FALL') ? 'Phát hiện tín hiệu té ngã (ML-1)' : 'Không ghi nhận va đập té ngã'),
      },
      biometrics: {
        baselineHr: Number(victim.baselineHeartRate || 72),
        peakHr: vitals.heartRate || 0,
        currentHr: vitals.heartRate || 0,
        spo2: vitals.spo2 || 0,
        rhythm: vitals.rhythm,
      },
      medicalContext: {
        bloodType: `${medical.bloodType || 'Chưa cập nhật'}${medical.bloodTypeVerified ? ' ✓' : ''}`,
        allergies: medical.severeAllergies || medical.allergies || 'Chưa ghi nhận',
        chronicConditions: medical.conditions || 'Chưa ghi nhận',
        medications: medical.medications || 'Chưa ghi nhận',
        implantedDevices: medical.implantedDevices || '',
        hasEpiPen: Boolean(medical.hasEpiPen),
        emergencyContact: primaryGuardian
          ? `${primaryGuardian.name || 'Người thân'} — ${primaryGuardian.phone || primaryGuardian.email || 'Đã liên kết'}`
          : 'Chưa khai báo người thân',
      },
    },
    goldenHourPrognosis: {
      remainingMinutes,
      elapsedMinutes,
      targetMinutes: playbook.goldenMinutesTarget,
      risk: clinicalContraindications[0] || playbook.labelVi,
      advice: playbook.priorityAdviceVi,
    },
    sopSteps,
    generatedAt: new Date().toISOString(),
  };
}

/**
 * Đọc toàn bộ dữ liệu thật từ MongoDB để dựng AI Incident Briefing 360°
 */
async function buildLiveIncidentBriefing(incidentId) {
  let incident = null;
  if (mongoose.connection.readyState === 1) {
    incident = await RescueIncident.findById(incidentId).lean().catch(() => null);
    if (!incident) {
      incident = await RescueIncident.findOne({ shareToken: incidentId }).lean().catch(() => null);
    }
    if (!incident) {
      incident = await RescueIncident.findOne({
        status: { $in: ['OPEN', 'SEARCHING', 'ACTIVE', 'DISPATCHING_R1', 'DISPATCHING_R2', 'ACCEPTED', 'EN_ROUTE', 'ON_SCENE'] },
      })
        .sort({ createdAt: -1 })
        .lean()
        .catch(() => null);
    }
  }

  if (!incident) {
    const err = new Error(`Không tìm thấy hồ sơ sự cố ${incidentId}`);
    err.statusCode = 404;
    throw err;
  }

  const victimId = incident.victimId;
  const [victim, guardians, medical, responses, memos, commsData, nearestHospital] = await Promise.all([
    victimId ? User.findById(victimId).lean().catch(() => ({})) : Promise.resolve({}),
    victimId ? resolveGuardiansForUser(victimId).catch(() => []) : Promise.resolve([]),
    victimId ? resolveRealMedicalSnapshot(victimId).catch(() => ({})) : Promise.resolve({}),
    VolunteerResponse.find({ incidentId: incident._id }).lean().catch(() => []),
    EmergencyMemo.find({ incidentId: incident._id }).sort({ createdAt: -1 }).limit(3).lean().catch(() => []),
    communicationHubService.listCommunicationLogs({ incidentId: String(incident._id), limit: 12 }).catch(() => ({ logs: [] })),
    HospitalTraumaCenter.findOne({}).lean().catch(() => null),
  ]);

  let ambushEval = incident.ambushRisk || null;
  if (!ambushEval || ambushEval.score == null) {
    ambushEval = await heroAntiFraudService
      .evaluateSosAmbushRisk(victim || {}, {
        incidentType: incident.incidentType,
        watchHeartRateBpm: incident.vitals?.heartRate,
      })
      .catch(() => ({ score: 0, xaiTopDrivers: [] }));
  }

  let ml4Candidates = [];
  if (Number.isFinite(Number(incident.exactLat)) && Number.isFinite(Number(incident.exactLng))) {
    try {
      const verifiedHeroes = await User.find({ isKycVerified: true, isActive: { $ne: false } })
        .limit(12)
        .lean();
      ml4Candidates = mlIntelligenceService.rankHeroCandidatesForIncident(
        { lat: incident.exactLat, lng: incident.exactLng, incidentType: incident.incidentType },
        verifiedHeroes,
      );
    } catch (_) {
      ml4Candidates = [];
    }
  }

  return buildBriefingFromContext({
    incident,
    victim: victim || {},
    medical: medical || {},
    guardians,
    responses,
    memos,
    commsLogs: commsData?.logs || [],
    ml4Candidates,
    ambushEval,
    nearestHospital,
    policySettings: tocPolicyService.getActivePolicySync().settings,
  });
}

/**
 * Thực thi 1 trong 6 Bước SOP Nghiệp Vụ Thật (lưu Audit Trail + CommunicationLog + Socket.IO)
 */
async function executeRealSopAction(incidentId, actionCode, adminUser = {}, payload = {}) {
  const actorName = adminUser.name || payload.supervisorName || 'Điều phối viên TOC';
  const actorBadge = adminUser.badgeNumber || 'TOC-LIVE';
  const note = String(payload.note || 'Thực thi 1-chạm từ AI Chỉ huy TOC').slice(0, 300);

  let incident = null;
  if (mongoose.connection.readyState === 1) {
    incident = await RescueIncident.findById(incidentId).catch(() => null);
  }
  if (!incident) {
    const err = new Error(`Không tìm thấy sự cố ${incidentId} để thực thi SOP.`);
    err.statusCode = 404;
    throw err;
  }

  const briefing = await buildLiveIncidentBriefing(incident._id);
  const victim = incident.victimId ? await User.findById(incident.victimId).catch(() => null) : null;
  const guardians = incident.victimId ? await resolveGuardiansForUser(incident.victimId).catch(() => []) : [];
  const medical = incident.victimId ? await resolveRealMedicalSnapshot(incident.victimId, victim || {}).catch(() => ({})) : {};

  let summaryMessage = '';
  let issuedDocument = null;
  let extraResult = {};

  if (actionCode === 'SOP_NOTIFY_GUARDIANS') {
    const trackingUrl = incident.shareToken ? `${getPublicWebBaseUrl()}/track/${incident.shareToken}` : '';
    const emailRes = await emailService.sendSosEmergencyAlertEmail(
      victim || { fullName: briefing.victimName },
      { lat: incident.exactLat, lng: incident.exactLng, address: incident.approxAddress },
      guardians,
      {
        incidentId: String(incident._id),
        shareToken: incident.shareToken || '',
        trackingUrl,
        triggerSource: incident.incidentType,
        covert: briefing.covert,
        medicalProfile: medical,
        nearestHospital: briefing.nearestHospital?.name || '',
      },
    );
    const guardianChatIds = guardians.map((g) => g.telegramChatId).filter(Boolean);
    const tgRes = await telegramBotService.broadcastSosAlert({
      incidentId: String(incident._id),
      victimName: briefing.victimName,
      victimTelegramChatId: victim?.telegramChatId || '',
      phone: victim?.phoneNumber || '',
      location: { lat: incident.exactLat, lng: incident.exactLng },
      medicalNotes: medical.summary || '',
      trackingUrl,
      guardianChatIds,
      covert: briefing.covert,
      incidentType: incident.incidentType,
      ambushScore: briefing.ambushAssessment?.score,
    });
    summaryMessage = `Đã nhắc khẩn đa kênh (${briefing.covert ? 'chế độ Duress mật' : 'chuẩn 115'}): Gmail=${emailRes.recipients?.length || 0} đích, Telegram=${tgRes.deliveredCount || 0} đích.`;
    extraResult = { emailRes, tgRes };
  } else if (actionCode === 'SOP_DISPATCH_TOP_HEROES' || actionCode === 'SOP_EXPAND_RING2_BUDDY') {
    const expandToRing2 = actionCode === 'SOP_EXPAND_RING2_BUDDY';
    const radarService = require('./radarService');
    const radiusKm = expandToRing2 ? 5.0 : Number(tocPolicyService.getActivePolicySync().settings.defaultDispatchRadiusKm || 3.0);
    if (expandToRing2) {
      incident.status = 'DISPATCHING_R2';
      incident.dispatchRadiusKm = 5.0;
    }
    const candidates = await radarService
      .findNearbyVolunteers(incident.exactLat, incident.exactLng, incident.victimId, radiusKm, {
        requiredSkillTier: incident.requiredSkillTier,
        requiredSkills: incident.requiredSkills,
      })
      .catch(() => []);
    const picked = candidates.slice(0, briefing.playbook.enforceBuddyPair ? 4 : 3);
    if (picked.length > 0 && typeof radarService.dispatchCandidates === 'function') {
      await radarService.dispatchCandidates(incident, picked, { isRingExpanded: expandToRing2 }).catch(() => {});
    }
    summaryMessage = expandToRing2
      ? `Đã mở rộng Vòng 2 (5km) & phát lệnh tới ${picked.length} Hiệp sĩ KYC khả dụng.`
      : `Đã phát lệnh ML-4 tới ${picked.length} Hiệp sĩ KYC gần nhất (bán kính ${radiusKm}km).`;
    extraResult = { dispatchedCount: picked.length, radiusKm };
  } else if (actionCode === 'SOP_PREALERT_HOSPITAL_115') {
    incident.escalated115At = new Date();
    const doc = await officialDocumentService.createOfficialDocument(
      {
        docType: 'BIEN_BAN_BAN_GIAO_115',
        refEntityId: String(incident._id),
        operatorNotes: `${note} · Kịch bản: ${briefing.playbook.labelVi}`,
        autoSign: true,
        dispatchToApp: true,
      },
      adminUser,
    );
    issuedDocument = doc;

    const sbarMail = await emailService.sendHospital115SbarPreAlertEmail({
      to: payload.hospitalEmail || undefined,
      incidentId: String(incident._id),
      hospitalName: briefing.nearestHospital?.name || 'Trung tâm Cấp cứu 115 Tuyến Đầu',
      victimName: briefing.victimName,
      victimAge: victim?.age || null,
      address: incident.approxAddress || '',
      lat: incident.exactLat,
      lng: incident.exactLng,
      sbar: {
        situation: `${briefing.victimName} — ${briefing.playbook.labelVi} (${briefing.incidentType}).`,
        assessment: `${briefing.credibilityVerdict}. Sinh tồn: HR ${briefing.multimodalAnalysis.biometrics.currentHr || '--'} bpm, SpO2 ${briefing.multimodalAnalysis.biometrics.spo2 || '--'}%.`,
        recommendation: briefing.playbook.priorityAdviceVi,
      },
      vitals: briefing.multimodalAnalysis.biometrics,
      medical,
      drugContraindications: briefing.clinicalContraindications,
      docNumber: doc.docNumber,
      dispatcherName: `${actorName} (${actorBadge})`,
    });
    summaryMessage = `Đã Tiền báo Bệnh viện 115 qua Email SBAR & Ký số Phiếu ${doc.docNumber}!`;
    extraResult = { sbarMail, docNumber: doc.docNumber };
  } else if (actionCode === 'SOP_REMOTE_SIREN_OR_COVERT_VAULT') {
    const io = (() => {
      try {
        return getIo();
      } catch {
        return null;
      }
    })();
    if (briefing.playbook.forbidRemoteSiren) {
      // KHÓA CỨNG DURESS: Tuyệt đối KHÔNG phát còi hú 100dB -> chuyển sang ghi âm bí mật Safe Vault!
      io?.to(`user:${incident.victimId}`).emit('COVERT_VAULT_RECORD', {
        incidentId: String(incident._id),
        issuedBy: actorName,
        reason: 'DURESS_SILENT_LOCK_NO_SIREN',
      });
      summaryMessage = '🔒 Đã KHÓA CỨNG còi hú (bảo vệ nạn nhân Duress) và kích hoạt Thu âm bí mật Safe Vault!';
      RescueIncident.appendHashedAudit(incident, {
        action: 'SOP_COVERT_VAULT_STARTED',
        actorName,
        details: summaryMessage,
      });
    } else {
      io?.to(`user:${incident.victimId}`).emit('REMOTE_SIREN_TRIGGER', {
        incidentId: String(incident._id),
        issuedBy: actorName,
        volumePct: 100,
      });
      summaryMessage = '🔊 Đã phát lệnh kích hoạt Còi hú 100dB từ xa tới thiết bị nạn nhân!';
      RescueIncident.appendHashedAudit(incident, {
        action: 'SOP_REMOTE_SIREN_TRIGGERED',
        actorName,
        details: summaryMessage,
      });
    }
  } else if (actionCode === 'SOP_RESOLVE_ALL_CLEAR') {
    const isFalseAlarm = Boolean(payload.isFalseAlarm);
    incident.status = isFalseAlarm ? 'CANCELLED_FALSE_ALARM' : 'RESOLVED';
    incident.resolvedAt = new Date();
    if (victim) {
      victim.currentStatus = 'SAFE';
      await victim.save().catch(() => {});
    }
    const guardianEmails = guardians.map((g) => g.email).filter(Boolean);
    const guardianChats = guardians.map((g) => g.telegramChatId).filter(Boolean);
    await Promise.allSettled([
      emailService.sendSosCancelledEmail({
        to: guardianEmails,
        victimName: briefing.victimName,
        isFalseAlarm,
        resolvedBy: `${actorName} (${actorBadge})`,
        notes: note,
      }),
      telegramBotService.sendSosCancelledNotice({
        guardianChatIds: guardianChats,
        victimName: briefing.victimName,
        isFalseAlarm,
        incidentId: String(incident._id),
      }),
    ]);
    summaryMessage = `✅ Đã đóng ca an toàn (${incident.status}) & tự động gửi All-Clear tới Người thân + TOC!`;
  } else {
    const err = new Error(`Mã bước SOP không hợp lệ: ${actionCode}`);
    err.statusCode = 400;
    throw err;
  }

  RescueIncident.appendHashedAudit(incident, {
    action: actionCode,
    actorName: `${actorName} (${actorBadge})`,
    details: `${summaryMessage} | Ghi chú: ${note}`,
  });
  await incident.save();

  try {
    const { emitTocEvent } = require('../sockets/tocSocket');
    emitTocEvent('SOP_ACTION_EXECUTED', {
      incidentId: String(incident._id),
      actionCode,
      actorName,
      message: summaryMessage,
    });
  } catch (_) {}

  const refreshed = await buildLiveIncidentBriefing(incident._id);
  const updatedStep = refreshed.sopSteps.find((s) => s.code === actionCode) || refreshed.sopSteps[0];

  return {
    success: true,
    incidentId: String(incident._id),
    actionCode,
    summaryMessage,
    issuedDocument,
    updatedStep,
    sopSteps: refreshed.sopSteps,
    briefing: refreshed,
    extraResult,
    executedAt: new Date().toISOString(),
  };
}

/**
 * AI Trợ Lý Hỏi-Đáp & Soạn Thảo Nhanh Tác Chiến 115 (Zero-Hallucination Deterministic + Optional Gemini Synthesis)
 */
function buildDeterministicCopilotAnswer(briefing, question = '', quickMode = '') {
  const q = String(question || '').toLowerCase();
  const mode = String(quickMode || '').toUpperCase();
  const med = briefing.multimodalAnalysis.medicalContext;
  const bio = briefing.multimodalAnalysis.biometrics;
  const contrainds = briefing.clinicalContraindications || [];

  if (mode === 'SBAR_RADIO' || q.includes('sbar') || q.includes('bộ đàm') || q.includes('115') || q.includes('bàn giao')) {
    return {
      mode: 'SBAR_RADIO',
      titleVi: 'Kịch bản Đọc Bộ Đàm SBAR 30 giây gửi Kíp 115',
      answerVi: [
        `• S (Tình huống): Ca ${briefing.riskLevel} — Nạn nhân ${briefing.victimName}, kích hoạt ${briefing.incidentType} (${briefing.playbook.labelVi}), đã trôi qua ${briefing.goldenHourPrognosis.elapsedMinutes} phút.`,
        `• B (Bệnh sử): Nhóm máu ${med.bloodType}. Dị ứng: ${med.allergies}. Bệnh nền: ${med.chronicConditions}. Thuốc đang dùng: ${med.medications}.${med.implantedDevices ? ` Thiết bị cấy ghép: ${med.implantedDevices}.` : ''}`,
        `• A (Đánh giá): HR ${bio.currentHr || '--'} bpm, SpO2 ${bio.spo2 || '--'}%. Độ tin cậy AI: ${briefing.credibilityScore}% (ML-5 nghi bẫy ${briefing.ambushAssessment.score}/100).`,
        `• R (Đề xuất): ${briefing.playbook.priorityAdviceVi}${contrainds.length ? ` ⛔ ĐẶC BIỆT LƯU Ý: ${contrainds.join(' ')}` : ''}`,
      ].join('\n'),
      sourceEngine: 'SAFESOLO_CLINICAL_DETERMINISTIC_V40',
    };
  }

  if (mode === 'DRUG_SAFETY' || q.includes('dị ứng') || q.includes('thuốc') || q.includes('chống chỉ định') || q.includes('nhóm máu')) {
    return {
      mode: 'DRUG_SAFETY',
      titleVi: 'Rà soát Chống chỉ định Thuốc & Hồ sơ Y tế (DrugShield)',
      answerVi: [
        `• Nhóm máu: ${med.bloodType} | Dị ứng ghi nhận: ${med.allergies}${med.hasEpiPen ? ' (CÓ BÚT TIÊM EPIPEN)' : ''}`,
        `• Bệnh nền: ${med.chronicConditions} | Thuốc đang dùng: ${med.medications}`,
        contrainds.length > 0
          ? `⛔ PHÁT HIỆN ${contrainds.length} CẢNH BÁO AN TOÀN THUỐC:\n${contrainds.map((c, i) => `  ${i + 1}. ${c}`).join('\n')}`
          : '✅ Chưa phát hiện tương tác thuốc cấp cứu nguy hiểm tự động từ hồ sơ hiện tại (vẫn cần đối chiếu lâm sàng khi tiếp cận).',
      ].join('\n'),
      sourceEngine: 'SAFESOLO_DRUGSHIELD_V40',
    };
  }

  if (mode === 'HERO_STRATEGY' || q.includes('hiệp sĩ') || q.includes('phái') || q.includes('bẫy') || q.includes('ml')) {
    const topHeroes = briefing.ml4TopCandidates || [];
    const drivers = briefing.ambushAssessment.xaiTopDrivers || [];
    return {
      mode: 'HERO_STRATEGY',
      titleVi: 'Chiến lược Điều phối Hiệp sĩ (ML-4) & Kiểm soát Nghi bẫy (ML-5)',
      answerVi: [
        `• Kịch bản áp dụng: ${briefing.playbook.labelVi} | ML-5 Nghi bẫy: ${briefing.ambushAssessment.score}/100.`,
        briefing.playbook.enforceBuddyPair
          ? '⛔ QUY TẮC CỨNG: Cấm điều Tình nguyện viên Tier B đi một mình — Bắt buộc ghép cặp Buddy-Pair (2 người) + Check-in HeroShield mỗi 3 phút.'
          : '✅ An ninh hiện trường ổn định — Cho phép điều phối Hiệp sĩ gần nhất phù hợp chuyên môn.',
        topHeroes.length > 0
          ? `🛡️ Top ứng viên ML-4:\n${topHeroes.map((h, i) => `  ${i + 1}. ${h.fullName} — ETA ~${h.predictedEtaMin} phút · Sẵn sàng ${Math.round((h.acceptProbability || 0.8) * 100)}% · Điểm ${h.mlDispatchScore}/100`).join('\n')}`
          : '• Hiện chưa có Hiệp sĩ trực tuyến gần tọa độ — khuyến nghị bấm "Mở rộng Vòng 2 (5km)" & Tiền báo 115 ngay.',
        drivers.length > 0
          ? `🔍 Yếu tố XAI ML-5: ${drivers.map((d) => d.labelVi || d.feature).join('; ')}.`
          : '',
      ]
        .filter(Boolean)
        .join('\n'),
      sourceEngine: 'SAFESOLO_ML4_ML5_COMMANDER_V40',
    };
  }

  if (mode === 'FAMILY_REASSURE' || q.includes('người nhà') || q.includes('gia đình') || q.includes('soạn tin') || q.includes('trấn an')) {
    return {
      mode: 'FAMILY_REASSURE',
      titleVi: briefing.covert
        ? 'Mẫu Tin Mật Giao thức Duress gửi Người Bảo Hộ'
        : 'Mẫu Tin Trấn An & Hướng Dẫn gửi Người Bảo Hộ',
      answerVi: briefing.covert
        ? `[SAFESOLO TOC — MẬT] Kính báo gia đình: Hệ thống ghi nhận tín hiệu khẩn bí mật từ ${briefing.victimName}. TUYỆT ĐỐI KHÔNG gọi điện hay nhắn tin vào máy của ${briefing.victimName} để đảm bảo an toàn tính mạng. Trung tâm TOC đang phối hợp định vị & kết nối cơ quan chức năng 113. Vui lòng giữ liên lạc trực tiếp với điều phối viên TOC.`
        : `[SAFESOLO 115 TOC] Xin chào gia đình của ${briefing.victimName}. Trung tâm Điều phối 115 SafeSolo đã tiếp nhận sự cố lúc ${new Date().toLocaleTimeString('vi-VN')} và đang điều phối lực lượng cứu hộ tiếp cận hiện trường${briefing.nearestHospital ? ` (dự kiến chuyển ${briefing.nearestHospital.name})` : ''}. Xin gia đình giữ bình tĩnh, bấm nút xác nhận trong Email/Telegram và giữ đường dây liên lạc thông suốt.`,
      sourceEngine: 'SAFESOLO_COMMS_DRAFTER_V40',
    };
  }

  return {
    mode: 'GENERAL_BRIEF',
    titleVi: `Phân tích Tác chiến AI cho ca ${briefing.incidentId.slice(0, 10)}`,
    answerVi: [
      `• Kịch bản: ${briefing.playbook.labelVi} | Độ tin cậy: ${briefing.credibilityScore}% | Golden Hour còn ${briefing.goldenHourPrognosis.remainingMinutes} phút.`,
      `• Khuyến nghị ưu tiên ngay lúc này: ${briefing.playbook.priorityAdviceVi}`,
      `• Trạng thái người thân: ${briefing.commsStatus.guardianAcked ? 'Đã xác nhận ACK' : 'Chưa xác nhận ACK — nên bấm SOP Gửi nhắc Người thân'}.`,
      contrainds.length ? `• Lưu ý y tế khẩn: ${contrainds[0]}` : `• Nhóm máu: ${med.bloodType} | Dị ứng: ${med.allergies}.`,
    ].join('\n'),
    sourceEngine: 'SAFESOLO_CLINICAL_DETERMINISTIC_V40',
  };
}

async function askIncidentAiCopilot(incidentId, question = '', adminUser = {}, quickMode = '') {
  const briefing = await buildLiveIncidentBriefing(incidentId);
  const deterministic = buildDeterministicCopilotAnswer(briefing, question, quickMode);

  // Nếu máy chủ có GEMINI_API_KEY và người dùng đặt câu hỏi tự do -> tăng cường diễn đạt dựa chặt trên sự thật đã khóa
  if (process.env.GEMINI_API_KEY && question && !quickMode) {
    try {
      const prompt = [
        'Bạn là Trợ lý AI Điều phối Cấp cứu 115 SafeSolo TOC. CHỈ trả lời dựa trên dữ liệu sự thật sau, KHÔNG bịa thêm thuốc hay chỉ số:',
        JSON.stringify({
          victimName: briefing.victimName,
          playbook: briefing.playbook,
          medical: briefing.multimodalAnalysis.medicalContext,
          vitals: briefing.multimodalAnalysis.biometrics,
          clinicalContraindications: briefing.clinicalContraindications,
          ambushScore: briefing.ambushAssessment.score,
          topHeroes: briefing.ml4TopCandidates,
          guardianAcked: briefing.commsStatus.guardianAcked,
        }),
        `Câu hỏi của điều phối viên (${adminUser.name || 'TOC'}): ${question}`,
        'Trả lời ngắn gọn bằng tiếng Việt (tối đa 6 gạch đầu dòng, ưu tiên an toàn tính mạng).',
      ].join('\n');

      const circuitBreakerService = require('./circuitBreakerService');
      const llmText = await circuitBreakerService.executeWithBreaker(
        'GEMINI_LLM',
        async () => {
          const model = process.env.GEMINI_MODEL || 'gemini-2.5-flash';
          const resp = await fetch(
            `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`,
            {
              method: 'POST',
              headers: {
                'Content-Type': 'application/json',
                'x-goog-api-key': process.env.GEMINI_API_KEY,
              },
              body: JSON.stringify({ contents: [{ parts: [{ text: prompt }] }] }),
              signal: AbortSignal.timeout(8000),
            },
          );
          if (!resp.ok) throw new Error(`Gemini HTTP ${resp.status}`);
          const json = await resp.json();
          return json?.candidates?.[0]?.content?.parts?.[0]?.text?.trim() || null;
        },
        () => null,
      );
      if (llmText) {
        return {
          ...deterministic,
          answerVi: llmText,
          sourceEngine: 'GEMINI_GROUNDED_TOC_V40',
          answeredAt: new Date().toISOString(),
        };
      }
    } catch (_) {
      // Fallback gracefully to zero-hallucination deterministic clinical answer
    }
  }

  return {
    ...deterministic,
    answeredAt: new Date().toISOString(),
  };
}

/**
 * Nhóm 63 (P2-A4): Tổng hợp tự động 1-chạm Phiếu Bàn giao SBAR (Situation · Background · Assessment · Recommendation)
 * hợp nhất Watch 5 vitals + MedicalProfile + GPS + timeline sự cố + EmergencyMemo transcript cho 115 / Gia đình / TOC.
 */
function synthesizeSbarHandoffBrief({
  incident = {},
  user = {},
  medical = {},
  vitals = {},
  memos = [],
  timeline = [],
  audience = '115',
}) {
  const crypto = require('crypto');
  const normAudience = ['115', 'FAMILY', 'TOC'].includes(String(audience || '').toUpperCase())
    ? String(audience).toUpperCase()
    : '115';
  const covert = Boolean(
    incident.covert ||
      String(incident.severityLevel || '').toUpperCase() === 'P0_SILENT' ||
      String(incident.incidentType || '').toUpperCase().includes('DURESS'),
  );

  const victimName = user.fullName || incident.victimName || 'Nạn nhân SafeSolo';
  const incType = String(incident.incidentType || incident.type || 'SOS_EMERGENCY').toUpperCase();
  const status = String(incident.status || 'OPEN_SOS');
  const lat = Number(incident.location?.lat ?? user.lastKnownLocation?.lat);
  const lng = Number(incident.location?.lng ?? user.lastKnownLocation?.lng);
  const hasGps = Number.isFinite(lat) && Number.isFinite(lng) && !(lat === 0 && lng === 0);
  const addressStr =
    incident.microAddress ||
    incident.approxAddress ||
    user.approxAddress ||
    (hasGps ? `GPS (${lat.toFixed(5)}, ${lng.toFixed(5)})` : 'Đang xác định tọa độ');

  const hr = Number(vitals.heartRate || 0);
  const spo2 = Number(vitals.spo2 ?? vitals.spO2 ?? 0);
  const hrv = Number(vitals.hrvRmssd || 0);
  const battery = vitals.battery != null ? Number(vitals.battery) : null;
  const fallDetected = Boolean(vitals.fallDetected);
  const isOffWrist = Boolean(vitals.isOffWrist);

  const contraindications = detectClinicalContraindications(medical, incType);
  const playbook = selectScenarioPlaybook({ incident, vitals });

  const memoSnippets = (Array.isArray(memos) ? memos : [])
    .slice(0, 3)
    .map((m) => String(m?.transcript || m?.text || m?.note || '').trim())
    .filter(Boolean);

  const timelineSummary = (Array.isArray(timeline) ? timeline : [])
    .slice(-5)
    .map((t) => `${t.action || t.event || 'EVENT'}${t.at ? ` (${new Date(t.at).toISOString()})` : ''}`)
    .join(' → ');

  const vitalsText = [
    hr > 0 ? `Nhịp tim ${hr} bpm` : null,
    spo2 > 0 ? `SpO2 ${spo2}%` : null,
    hrv > 0 ? `HRV ${hrv} ms` : null,
    fallDetected ? 'Cảnh báo té ngã Watch 5' : null,
    isOffWrist ? 'Đồng hồ đang tháo cổ tay' : null,
    battery != null ? `Pin thiết bị ${battery}%` : null,
  ]
    .filter(Boolean)
    .join(' · ') || 'Chưa có chỉ số Watch 5 thời gian thực';

  const situation = {
    incidentId: String(incident._id || incident.id || ''),
    incidentType: incType,
    status,
    covert,
    victimName,
    address: addressStr,
    coordinates: hasGps ? { lat, lng } : null,
    triggeredAt: incident.createdAt ? new Date(incident.createdAt).toISOString() : new Date().toISOString(),
    summaryVi: covert
      ? `[BÍ MẬT P0] ${victimName} kích hoạt tín hiệu cầu cứu khẩn cấp tại ${addressStr}. KHÔNG gọi điện trực tiếp vào máy nạn nhân.`
      : `${victimName} phát tín hiệu ${incType} (trạng thái ${status}) tại ${addressStr}.`,
  };

  const background = {
    bloodType: medical.bloodType || 'Chưa rõ',
    allergies: medical.severeAllergies || medical.allergies || 'Chưa khai báo',
    conditions: medical.conditions || medical.chronicConditions || 'Chưa khai báo',
    medications: medical.medications || 'Chưa khai báo',
    implantedDevices: medical.implantedDevices || 'Không',
    hasEpiPen: Boolean(medical.hasEpiPen),
    voiceMemoTranscripts: memoSnippets,
    timelineSummary: timelineSummary || 'Vừa khởi tạo sự cố',
  };

  const assessment = {
    playbookCode: playbook.code,
    playbookLabelVi: playbook.labelVi,
    severityTag: playbook.severityTag,
    goldenMinutesTarget: playbook.goldenMinutesTarget,
    vitalsSnapshot: {
      heartRate: hr || null,
      spo2: spo2 || null,
      hrvRmssd: hrv || null,
      fallDetected,
      isOffWrist,
      battery,
    },
    vitalsSummaryVi: vitalsText,
    contraindications,
  };

  const recommendation = {
    forbidRemoteSiren: playbook.forbidRemoteSiren,
    forbidVictimContact: playbook.forbidVictimContact,
    enforceBuddyPair: playbook.enforceBuddyPair,
    priorityAdviceVi: playbook.priorityAdviceVi,
    immediateStepsVi: [
      playbook.priorityAdviceVi,
      ...(contraindications.length > 0 ? [`LƯU Ý DỊ ỨNG / CHỐNG CHỈ ĐỊNH: ${contraindications[0]}`] : []),
      ...(memoSnippets.length > 0 ? [`Lời nhắn ghi âm nạn nhân: "${memoSnippets[0].slice(0, 140)}"`] : []),
    ],
  };

  const radioScript30s = [
    `[SBAR 115] S: ${situation.summaryVi}`,
    `B: Nhóm máu ${background.bloodType}; Dị ứng: ${background.allergies}; Bệnh nền: ${background.conditions}; Thuốc: ${background.medications}.`,
    `A: ${playbook.labelVi} | Sinh hiệu: ${vitalsText}.${contraindications.length ? ` CẢNH BÁO: ${contraindications.join(' ')}` : ''}`,
    `R: Mục tiêu giờ vàng ${playbook.goldenMinutesTarget} phút. ${playbook.priorityAdviceVi}`,
  ].join(' ');

  const familySummaryVi = covert
    ? `🔇 CẢNH BÁO BÍ MẬT: ${victimName} đang cần hỗ trợ khẩn tại ${addressStr}. TUYỆT ĐỐI KHÔNG gọi hay nhắn tin cho nạn nhân; báo ngay 113/115 và theo dõi bản đồ TOC.`
    : `🚨 ${victimName} đang gặp sự cố (${playbook.labelVi}) tại ${addressStr}. Sinh hiệu: ${vitalsText}. Nhóm máu: ${background.bloodType}. Dị ứng: ${background.allergies}.`;

  const tocSummaryVi = `[${playbook.severityTag}] ${victimName} · ${incType} · ${vitalsText} · Chống chỉ định: ${contraindications.length} · Memo: ${memoSnippets.length}`;

  const generatedAt = new Date().toISOString();
  const payload = {
    audience: normAudience,
    situation,
    background,
    assessment,
    recommendation,
    contraindications,
    radioScript30s,
    familySummaryVi,
    tocSummaryVi,
    generatedAt,
  };
  const hashSha256 = crypto
    .createHash('sha256')
    .update(JSON.stringify({ situation, background, assessment, generatedAt }))
    .digest('hex');

  return { ...payload, hashSha256 };
}

async function generateLiveSbarBrief(incidentId, { audience = '115', userId = null } = {}) {
  let incident = null;
  let user = null;
  let memos = [];

  if (mongoose.connection.readyState === 1) {
    if (incidentId) {
      incident = await RescueIncident.findById(incidentId).lean().catch(() => null);
    } else if (userId) {
      incident = await RescueIncident.findOne({ victimId: userId }).sort({ createdAt: -1 }).lean().catch(() => null);
    }
    const targetUserId = incident?.victimId || userId;
    if (targetUserId) {
      user = await User.findById(targetUserId).lean().catch(() => null);
      memos = await EmergencyMemo.find({ userId: targetUserId })
        .sort({ createdAt: -1 })
        .limit(3)
        .lean()
        .catch(() => []);
    }
  }

  const medical = user
    ? await resolveRealMedicalSnapshot(user._id).catch(() => ({}))
    : {};
  const vitals = incident?.vitalsSnapshot || user?.lastVitals || {};
  const timeline = Array.isArray(incident?.auditTrail) ? incident.auditTrail : [];

  return synthesizeSbarHandoffBrief({
    incident: incident || { _id: incidentId || 'LIVE_USER_BRIEF', incidentType: 'SOS_STANDBY', status: 'SAFE' },
    user: user || {},
    medical: medical || {},
    vitals,
    memos,
    timeline,
    audience,
  });
}

module.exports = {
  detectClinicalContraindications,
  selectScenarioPlaybook,
  buildBriefingFromContext,
  buildLiveIncidentBriefing,
  executeRealSopAction,
  buildDeterministicCopilotAnswer,
  askIncidentAiCopilot,
  synthesizeSbarHandoffBrief,
  generateLiveSbarBrief,
};
