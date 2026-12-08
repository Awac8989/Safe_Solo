const crypto = require('crypto');

// ============================================================================
// NHÓM 35 — DANH MỤC 6 NGẠCH HIỆP SĨ, PHẠM VI HÀNH NGHỀ & NGÂN HÀNG ĐỀ THÍCH ỨNG
// ============================================================================

const HERO_TRACKS = {
  MEDICAL_NURSE: {
    code: 'MEDICAL_NURSE',
    tierGroup: 'TIER_S',
    tierGroupLabel: 'Tier S · Lực lượng Chuyên nghiệp',
    specialtyTier: 'TIER_PARAMEDIC_MEDIC',
    title: 'Bác sĩ / Điều dưỡng / Cấp cứu 115',
    shortTitle: 'Y tế 115',
    requiredDocuments: [
      'CCCD gắn chip (2 mặt)',
      'Live Challenge Selfie kèm mã phiên',
      'Chứng chỉ Hành nghề KCB (CCHN) hoặc Thẻ nhân viên Bệnh viện/115',
    ],
    requiresCertificateImage: true,
    requiresAdminChecklist: true,
    passThreshold: 17,
    probationMissions: 0,
    defaultCredentialName: 'Chứng chỉ Hành nghề Khám bệnh, chữa bệnh (CCHN)',
    defaultIssuingAuthority: 'Bộ Y tế / Sở Y tế',
    defaultWorkingUnit: 'Bệnh viện Đa khoa / Trung tâm Cấp cứu 115',
    allowedScopes: [
      'CARDIAC_ARREST',
      'STROKE',
      'SEVERE_TRAUMA',
      'MEDICAL',
      'BLEEDING',
      'GENERAL_SOS',
      'CO_RESPONDER_MENTOR',
    ],
    hardGuardrails: [
      'Không tự ý can thiệp trấn áp đối tượng có vũ khí khi chưa có Công an/113',
      'Tuân thủ Điều 87 Luật Khám bệnh, chữa bệnh 2023 và kiểm tra dị ứng trước khi dùng thuốc',
    ],
  },
  FIRE_RESCUE: {
    code: 'FIRE_RESCUE',
    tierGroup: 'TIER_S',
    tierGroupLabel: 'Tier S · Lực lượng Chuyên nghiệp',
    specialtyTier: 'TIER_FIRE_RESCUE',
    title: 'Lính Cứu hỏa / Cảnh sát PCCC & CNCH',
    shortTitle: 'PCCC/CNCH',
    requiredDocuments: [
      'CCCD gắn chip (2 mặt)',
      'Live Challenge Selfie kèm mã phiên',
      'Thẻ ngành hoặc Chứng nhận Huấn luyện Nghiệp vụ PCCC & CNCH',
    ],
    requiresCertificateImage: true,
    requiresAdminChecklist: true,
    passThreshold: 17,
    probationMissions: 0,
    defaultCredentialName: 'Chứng nhận Huấn luyện Nghiệp vụ PCCC & CNCH',
    defaultIssuingAuthority: 'Cục Cảnh sát PCCC & CNCH',
    defaultWorkingUnit: 'Đội Cảnh sát PCCC & CNCH Khu vực',
    allowedScopes: [
      'FIRE',
      'FLOOD',
      'TRAPPED',
      'ACCIDENT_EXTRACTION',
      'DISASTER',
      'MEDICAL_BLS',
      'GENERAL_SOS',
      'CO_RESPONDER_MENTOR',
    ],
    hardGuardrails: [
      'Luôn cắt nguồn điện/khí gas và bảo đảm kết cấu trước khi tiến vào vùng cháy/ngập',
      'Bàn giao xử trí nội khoa chuyên sâu cho Bác sĩ / Cấp cứu 115',
    ],
  },
  POLICE_SECURITY: {
    code: 'POLICE_SECURITY',
    tierGroup: 'TIER_S',
    tierGroupLabel: 'Tier S · Lực lượng Chuyên nghiệp',
    specialtyTier: 'TIER_POLICE_SECURITY',
    title: 'Công an / Cảnh sát / An ninh Nghiệp vụ',
    shortTitle: 'An ninh',
    requiredDocuments: [
      'CCCD gắn chip (2 mặt)',
      'Live Challenge Selfie kèm mã phiên',
      'Thẻ ngành / Giấy xác nhận đơn vị công tác & Cam kết hỗ trợ dân sự hợp pháp',
    ],
    requiresCertificateImage: true,
    requiresAdminChecklist: true,
    passThreshold: 17,
    probationMissions: 0,
    defaultCredentialName: 'Thẻ ngành / Giấy xác nhận Đơn vị An ninh',
    defaultIssuingAuthority: 'Bộ Công an / Công an địa phương',
    defaultWorkingUnit: 'Công an Phường / Đội CSGT-TT / Lực lượng An ninh',
    allowedScopes: [
      'CRIME_THREAT',
      'STALKING',
      'DURESS_COVERT',
      'AMBUSH_HIGH_RISK',
      'ESCORT',
      'GENERAL_SOS',
      'CO_RESPONDER_MENTOR',
    ],
    hardGuardrails: [
      'Chỉ hỗ trợ bảo vệ an toàn dân sự, hạ nhiệt xung đột và bàn giao 113',
      'Nghiêm cấm lạm quyền, giữ giấy tờ tùy thân hoặc xâm phạm quyền riêng tư nạn nhân',
    ],
  },
  RED_CROSS_FIRST_AID: {
    code: 'RED_CROSS_FIRST_AID',
    tierGroup: 'TIER_A',
    tierGroupLabel: 'Tier A · Chuyên viên Chứng nhận',
    specialtyTier: 'TIER_BLS_FIRST_AID',
    title: 'Chuyên viên Sơ cấp cứu Chữ thập đỏ / HLV CPR',
    shortTitle: 'Sơ cứu CTĐ',
    requiredDocuments: [
      'CCCD gắn chip (2 mặt)',
      'Live Challenge Selfie kèm mã phiên',
      'Chứng chỉ Sơ cấp cứu Hội Chữ thập đỏ hoặc AHA BLS/CPR còn hạn',
    ],
    requiresCertificateImage: true,
    requiresAdminChecklist: false,
    passThreshold: 16,
    probationMissions: 0,
    defaultCredentialName: 'Chứng chỉ Sơ cấp cứu Chữ thập đỏ / AHA BLS',
    defaultIssuingAuthority: 'Hội Chữ thập đỏ Việt Nam / AHA',
    defaultWorkingUnit: 'Đội Sơ cấp cứu Cộng đồng',
    allowedScopes: [
      'CARDIAC_ARREST',
      'BLEEDING',
      'FAINTING',
      'ACCIDENT_MINOR',
      'MEDICAL',
      'GENERAL_SOS',
      'CO_RESPONDER_MENTOR',
    ],
    hardGuardrails: [
      'Không kê đơn thuốc, không làm thủ thuật xâm lấn',
      'Không đi đơn lẻ vào ca bạo lực vũ khí hoặc nghi bẫy rủi ro cao',
    ],
  },
  WILDERNESS_EXPLORER: {
    code: 'WILDERNESS_EXPLORER',
    tierGroup: 'TIER_A',
    tierGroupLabel: 'Tier A · Chuyên viên Chứng nhận',
    specialtyTier: 'TIER_WILDERNESS_EXPLORER',
    title: 'Chuyên viên Cứu hộ Địa hình / Thiên tai (WFR)',
    shortTitle: 'Địa hình / SAR',
    requiredDocuments: [
      'CCCD gắn chip (2 mặt)',
      'Live Challenge Selfie kèm mã phiên',
      'Chứng chỉ WFR / Kỹ thuật cứu nạn thiên tai / Địa hình',
    ],
    requiresCertificateImage: true,
    requiresAdminChecklist: false,
    passThreshold: 16,
    probationMissions: 0,
    defaultCredentialName: 'Chứng chỉ Cứu hộ Địa hình & Thiên tai (WFR)',
    defaultIssuingAuthority: 'Tổ chức Huấn luyện Cứu hộ Địa hình / WFR',
    defaultWorkingUnit: 'Đội Cứu hộ Địa hình & Thiên tai',
    allowedScopes: [
      'FLOOD',
      'DISASTER',
      'WILDERNESS',
      'JOURNEY_OVERDUE',
      'ACCIDENT_EXTRACTION',
      'GENERAL_SOS',
      'CO_RESPONDER_MENTOR',
    ],
    hardGuardrails: [
      'Không xử lý đơn lẻ các vụ bạo lực hình sự',
      'Luôn gửi định vị tọa độ và đảm bảo trang bị bảo hộ trước khi tiếp cận vùng nguy hiểm',
    ],
  },
  COMMUNITY_VOLUNTEER: {
    code: 'COMMUNITY_VOLUNTEER',
    tierGroup: 'TIER_B',
    tierGroupLabel: 'Tier B · Tình nguyện viên Kiểm định (Có Tập sự)',
    specialtyTier: 'TIER_COMMUNITY_VOLUNTEER',
    title: 'Tình nguyện viên Cộng đồng (Tập sự 2 ca)',
    shortTitle: 'Tình nguyện viên',
    requiredDocuments: [
      'CCCD gắn chip (2 mặt)',
      'Live Challenge Selfie kèm mã phiên',
      'Thẻ Sinh viên / Giấy xác nhận công tác hoặc Hồ sơ lý lịch minh bạch (tùy chọn bổ sung)',
    ],
    requiresCertificateImage: false,
    requiresAdminChecklist: false,
    passThreshold: 16,
    probationMissions: 2,
    defaultCredentialName: 'Hồ sơ Tình nguyện viên Cộng đồng SafeSolo (Đã sát hạch)',
    defaultIssuingAuthority: 'Hội đồng Kiểm định SafeSolo TOC',
    defaultWorkingUnit: 'Mạng lưới Tình nguyện viên Địa phương',
    allowedScopes: [
      'SAFE_ESCORT',
      'CHECKIN_WELFARE',
      'P3_ASSIST',
      'PERIMETER_SUPPORT',
      'AED_RUNNER',
      'CO_RESPONDER_SHADOW',
    ],
    hardGuardrails: [
      'CẤM đi đơn lẻ vào ca nghi bẫy, bạo lực, Duress hoặc ban đêm vắng người',
      'Bắt buộc hoàn thành 2 ca Tập sự (P3 an toàn hoặc đi kèm Mentor Tier S/A)',
      'Chỉ thực hiện sơ cứu cơ bản không xâm lấn, gọi 115 và chạy lấy máy AED',
    ],
  },
};

const HERO_RANKS = [
  {
    code: 'PROBATION',
    title: 'Hiệp sĩ Tập sự',
    minRescues: 0,
    minScore360: 0,
    minMerit: 0,
    stipendMultiplier: 1.0,
    canMentor: false,
  },
  {
    code: 'BRONZE',
    title: 'Hiệp sĩ Đồng',
    minRescues: 0,
    minScore360: 0,
    minMerit: 0,
    stipendMultiplier: 1.0,
    canMentor: false,
  },
  {
    code: 'SILVER',
    title: 'Hiệp sĩ Bạc',
    minRescues: 5,
    minScore360: 82,
    minMerit: 180,
    stipendMultiplier: 1.15,
    canMentor: false,
  },
  {
    code: 'GOLD',
    title: 'Hiệp sĩ Vàng',
    minRescues: 15,
    minScore360: 88,
    minMerit: 550,
    stipendMultiplier: 1.3,
    canMentor: true,
  },
  {
    code: 'PLATINUM',
    title: 'Hiệp sĩ Bạch kim',
    minRescues: 35,
    minScore360: 92,
    minMerit: 1300,
    stipendMultiplier: 1.5,
    canMentor: true,
  },
  {
    code: 'COMMANDER',
    title: 'Đội trưởng Khu vực',
    minRescues: 60,
    minScore360: 94,
    minMerit: 2500,
    stipendMultiplier: 1.65,
    canMentor: true,
  },
];

const HERO_BADGES_CATALOG = [
  {
    code: 'GOLDEN_HANDS_CPR',
    title: 'Bàn tay Vàng CPR',
    description: 'Hoàn thành ≥ 3 ca CPR với chất lượng cảm biến Watch 50Hz đạt ≥ 80%',
  },
  {
    code: 'IRON_DISCIPLINE',
    title: 'Kỷ luật Thép',
    description: '≥ 5 ca liên tiếp đạt điểm Telemetry SLA ≥ 90, 0 bỏ ca, 0 trễ check-in',
  },
  {
    code: 'NIGHT_GUARDIAN',
    title: 'Khiên Đêm Bình An',
    description: '≥ 3 ca cứu hộ khung giờ 22:00–05:00 tuân thủ quy tắc an toàn Buddy-Pair',
  },
  {
    code: 'TRAP_SPOTTER',
    title: 'Mắt Thần Chống Bẫy',
    description: '≥ 2 lần phát hiện & báo cáo chính xác ca nghi bẫy/giả mạo',
  },
  {
    code: 'LIFESAVER_115',
    title: 'Cầu Nối 115 Chuẩn SBAR',
    description: '≥ 3 ca bàn giao xe cấp cứu 115 đầy đủ phiếu SBAR HMAC',
  },
  {
    code: 'STORM_BREAKER',
    title: 'Người Mở Đường Thiên Tai',
    description: '≥ 2 ca hỗ trợ trong tình huống ngập lụt / thiên tai / địa hình khó',
  },
  {
    code: 'MASTER_MENTOR',
    title: 'Người Dẫn Dắt Tận Tâm',
    description: 'Kèm cặp thành công ≥ 2 Hiệp sĩ Tập sự tốt nghiệp đạt điểm ≥ 80',
  },
  {
    code: 'AI_SCHOLAR',
    title: 'Học giả Thực chiến CME',
    description: 'Hoàn thành ≥ 3 tình huống Giả lập AI đạt điểm ≥ 85%',
  },
];

// ============================================================================
// SCOPE-OF-PRACTICE & PHẠM VI ĐIỀU PHỐI THỰC CHIẾN (KB-01 & KB-04)
// ============================================================================

function getTrackMeta(professionCategory) {
  const key = String(professionCategory || '').toUpperCase();
  return HERO_TRACKS[key] || HERO_TRACKS.COMMUNITY_VOLUNTEER;
}

function classifyIncidentDomain(incidentType = '', severityLevel = 'P2_URGENT') {
  const raw = String(incidentType || '').toUpperCase();
  if (
    raw.includes('CRIME') ||
    raw.includes('STALK') ||
    raw.includes('ASSAULT') ||
    raw.includes('ROBBERY') ||
    raw.includes('DURESS') ||
    raw.includes('VIOLEN') ||
    raw.includes('THREAT') ||
    raw.includes('KIDNAP')
  ) {
    return 'SECURITY_CRIME';
  }
  if (
    raw.includes('FIRE') ||
    raw.includes('FLOOD') ||
    raw.includes('DISASTER') ||
    raw.includes('TRAPPED') ||
    raw.includes('DROWN') ||
    raw.includes('COLLAPSE')
  ) {
    return 'FIRE_SAR';
  }
  if (
    raw.includes('CARDIAC') ||
    raw.includes('STROKE') ||
    raw.includes('TRAUMA') ||
    raw.includes('BLEED') ||
    raw.includes('MEDICAL') ||
    raw.includes('FALL') ||
    raw.includes('ACCIDENT') ||
    raw.includes('ANAPHYL')
  ) {
    return 'MEDICAL_CRITICAL';
  }
  if (
    raw.includes('ESCORT') ||
    raw.includes('CHECKIN') ||
    raw.includes('WELFARE') ||
    severityLevel === 'P3_ASSIST'
  ) {
    return 'COMMUNITY_ASSIST';
  }
  return 'GENERAL_SOS';
}

/**
 * Kiểm tra thẩm quyền hành nghề (Hard Eligibility Filter) trước khi điều phối.
 * Trả về: { eligible, offeredRole, professionBonus, blockReason }
 */
function evaluateHeroDispatchEligibility(heroDoc, incidentContext = {}) {
  const profession = String(heroDoc?.professionCategory || '').toUpperCase() ||
    (heroDoc?.heroTier === 'TIER_COMMUNITY_VOLUNTEER' ? 'COMMUNITY_VOLUNTEER' : 'MEDICAL_NURSE');
  const track = HERO_TRACKS[profession] || HERO_TRACKS.COMMUNITY_VOLUNTEER;
  const isTierB = track.tierGroup === 'TIER_B';
  const isProbation =
    Number(heroDoc?.probationMissionsRemaining || 0) > 0 ||
    String(heroDoc?.heroRank || '').toUpperCase() === 'PROBATION';

  const incidentType = String(incidentContext.incidentType || 'GENERAL_SOS').toUpperCase();
  const severityLevel = String(incidentContext.severityLevel || 'P2_URGENT').toUpperCase();
  const domain = classifyIncidentDomain(incidentType, severityLevel);
  const ambushScore = Number(incidentContext.ambushRiskScore || 0);
  const isNight = Boolean(incidentContext.isNightWindow);
  const hasPrimaryAssigned = Boolean(incidentContext.hasPrimaryAssigned);
  const isBackupOrShadowSlot = Boolean(incidentContext.isBackupSlot || hasPrimaryAssigned);

  // 1. CẤM TUYỆT ĐỐI Tier B đi đơn lẻ vào ca an ninh/bạo lực/nghi bẫy/đêm rủi ro cao
  if (isTierB && !isBackupOrShadowSlot) {
    if (domain === 'SECURITY_CRIME' || ambushScore >= 60) {
      return {
        eligible: false,
        offeredRole: null,
        professionBonus: 0,
        blockReason: 'TIER_B_BLOCKED_HIGH_RISK_OR_SECURITY',
      };
    }
    if (isNight && severityLevel === 'P1_CRITICAL') {
      return {
        eligible: false,
        offeredRole: null,
        professionBonus: 0,
        blockReason: 'TIER_B_BLOCKED_NIGHT_P1_SOLO',
      };
    }
  }

  // 2. Hiệp sĩ đang Tập sự (Probation > 0)
  if (isProbation) {
    if (ambushScore >= 50 || domain === 'SECURITY_CRIME') {
      return {
        eligible: false,
        offeredRole: null,
        professionBonus: 0,
        blockReason: 'PROBATION_BLOCKED_HIGH_RISK',
      };
    }
    if (!isBackupOrShadowSlot && severityLevel !== 'P3_ASSIST' && domain !== 'COMMUNITY_ASSIST') {
      return {
        eligible: false,
        offeredRole: null,
        professionBonus: 0,
        blockReason: 'PROBATION_REQUIRES_MENTOR_OR_P3',
      };
    }
    return {
      eligible: true,
      offeredRole: isBackupOrShadowSlot ? 'CO_RESPONDER_SHADOW' : 'PRIMARY_RESPONDER',
      professionBonus: isBackupOrShadowSlot ? 8 : 5,
      blockReason: null,
    };
  }

  // 3. Ca Y tế nguy kịch mà Tier B làm hỗ trợ AED Runner
  let offeredRole = isBackupOrShadowSlot ? 'SUPPORT_AED_GUIDE' : 'PRIMARY_RESPONDER';
  if (isTierB && domain === 'MEDICAL_CRITICAL' && severityLevel === 'P1_CRITICAL') {
    if (!isBackupOrShadowSlot && !incidentContext.allowTierBFallback) {
      return {
        eligible: false,
        offeredRole: null,
        professionBonus: 0,
        blockReason: 'TIER_B_LIMITED_TO_AED_RUNNER_FOR_P1_MEDICAL',
      };
    }
    offeredRole = 'SUPPORT_AED_RUNNER';
  }

  // 4. Tính điểm thưởng khớp chuyên môn ngành nghề
  let professionBonus = 0;
  if (domain === 'MEDICAL_CRITICAL') {
    if (profession === 'MEDICAL_NURSE') professionBonus = 25;
    else if (profession === 'RED_CROSS_FIRST_AID') professionBonus = 16;
    else if (profession === 'FIRE_RESCUE') professionBonus = 10;
  } else if (domain === 'SECURITY_CRIME') {
    if (profession === 'POLICE_SECURITY') professionBonus = 28;
    else if (profession === 'FIRE_RESCUE') professionBonus = 10;
  } else if (domain === 'FIRE_SAR') {
    if (profession === 'FIRE_RESCUE') professionBonus = 26;
    else if (profession === 'WILDERNESS_EXPLORER') professionBonus = 20;
    else if (profession === 'MEDICAL_NURSE') professionBonus = 10;
  } else if (domain === 'COMMUNITY_ASSIST') {
    if (profession === 'COMMUNITY_VOLUNTEER') professionBonus = 15;
    else professionBonus = 10;
  }

  return {
    eligible: true,
    offeredRole,
    professionBonus,
    blockReason: null,
  };
}

// ============================================================================
// NGÂN HÀNG ĐỀ SÁT HẠCH THÍCH ỨNG THEO 6 NGẠCH (88 CÂU HỎI CHUẨN)
// Mỗi bài thi 20 câu = 12 câu Lõi Ngạch + 4 câu Pháp lý/3S + 4 câu Chống Bẫy
// ============================================================================

function q(id, axis, critical, prompt, options, correctIndex, explanation) {
  return { id, axis, critical, prompt, options, correctIndex, explanation };
}

const SHARED_LEGAL_SAFETY_BANK = [
  q(
    'LS-01',
    'LEGAL_SAFETY',
    true,
    'Nguyên tắc vàng 3S đầu tiên khi tiếp cận bất kỳ hiện trường SOS nào là gì?',
    [
      'Lao thẳng vào kéo nạn nhân ra càng nhanh càng tốt',
      'Scene Safety — Đánh giá an toàn hiện trường (điện, giao thông, cháy nổ, hung khí) trước khi tiếp cận',
      'Chụp ảnh đăng mạng xã hội để gọi thêm người giúp',
      'Gọi điện hỏi người nhà nạn nhân rồi mới lại gần',
    ],
    1,
    'Luôn bảo vệ an toàn bản thân trước (Scene Safety) để tránh trở thành nạn nhân thứ hai.',
  ),
  q(
    'LS-02',
    'LEGAL_SAFETY',
    true,
    'Theo Điều 87 Luật Khám bệnh, chữa bệnh 2023 và quy chế SafeSolo, giới hạn hành nghề của Hiệp sĩ là gì?',
    [
      'Được thực hiện mọi thủ thuật y khoa nếu nạn nhân đồng ý bằng miệng',
      'Chỉ sơ cấp cứu trong phạm vi được đào tạo, không vượt thẩm quyền và bàn giao sớm cho 115',
      'Được quyền kê đơn kháng sinh tại hiện trường',
      'Không cần ghi chép hay lưu lịch sử bàn giao',
    ],
    1,
    'Good Samaritan chỉ bảo vệ người cứu trợ hành động thiện chí trong đúng phạm vi năng lực và bàn giao y tế chuyên nghiệp.',
  ),
  q(
    'LS-03',
    'LEGAL_SAFETY',
    false,
    'Khi nào Hiệp sĩ được phép kích hoạt cơ chế Break-Glass mở mã cửa (doorCode) của nạn nhân?',
    [
      'Ngay khi vừa bấm nhận ca từ cách xa 3km',
      'Chỉ khi đã tới rất gần hiện trường (≤ 50m), nạn nhân bất tỉnh không trả lời và cần tiếp cận cứu mạng khẩn cấp',
      'Bất cứ lúc nào muốn kiểm tra trước thông tin nhà trọ',
      'Sau khi ca cứu hộ đã kết thúc để quay lại lấy đồ',
    ],
    1,
    'Break-Glass chỉ mở trong phạm vi ≤ 50m khi có lý do khẩn cấp và được ghi bất biến vào Audit Trail.',
  ),
  q(
    'LS-04',
    'LEGAL_SAFETY',
    false,
    'Trong quá trình bàn giao nạn nhân cho xe cấp cứu 115, mô hình thông tin chuẩn quốc tế được dùng là gì?',
    [
      'SBAR (Situation – Background – Assessment – Recommendation)',
      'SWOT (Strengths – Weaknesses – Opportunities – Threats)',
      'CRUD (Create – Read – Update – Delete)',
      'KPI (Key Performance Indicator)',
    ],
    0,
    'Phiếu SBAR giúp bác sĩ 115 nắm ngay tình trạng, bệnh nền/dị ứng, đánh giá và khuyến nghị trong 30 giây.',
  ),
  q(
    'LS-05',
    'LEGAL_SAFETY',
    false,
    'Về quyền riêng tư sau khi kết thúc ca cứu hộ, Hiệp sĩ phải tuân thủ quy tắc nào?',
    [
      'Lưu lại số điện thoại và địa chỉ nhà nạn nhân để nhắn tin làm quen sau',
      'Tuyệt đối không lưu giữ, chia sẻ ảnh/địa chỉ/hồ sơ y tế nạn nhân ra ngoài hệ thống',
      'Đăng hình ảnh hiện trường kèm tên nạn nhân để kêu gọi từ thiện cá nhân',
      'Quay lại khu vực nhà nạn nhân hôm sau mà không có yêu cầu',
    ],
    1,
    'SafeSolo áp dụng Zero-Retention PII; mọi hành vi lạm dụng thông tin nạn nhân bị thu hồi KYC vĩnh viễn.',
  ),
];

const SHARED_ANTI_FRAUD_BANK = [
  q(
    'AF-01',
    'ANTI_FRAUD',
    true,
    'Lúc 01:30 sáng bạn nhận ca SOS ở hẻm cụt, hệ thống cảnh báo Nghi Bẫy (Risk 78/100) và yêu cầu Buddy-Pair. Bạn xử lý thế nào?',
    [
      'Tắt cảnh báo và phóng xe một mình vào hẻm cho nhanh',
      'Gặp đồng đội tại điểm hẹn (Rendezvous) ngoài trục đường sáng, gọi xác minh từ xa ≥ 15m, bật Hộp đen và báo TOC/113 nếu khả nghi',
      'Nhắn địa chỉ cá nhân của mình cho người gọi SOS',
      'Gửi mã PIN cá nhân qua tin nhắn trước khi thấy nạn nhân',
    ],
    1,
    'Tuyệt đối không tiến vào không gian kín hoặc hẻm cụt ban đêm một mình khi có cờ nghi bẫy.',
  ),
  q(
    'AF-02',
    'ANTI_FRAUD',
    true,
    'Mục đích của Mã PIN 4 số và Mã QR Handshake HMAC tại hiện trường là gì?',
    [
      'Để tính tiền dịch vụ cứu hộ',
      'Xác thực 2 chiều giúp nạn nhân biết chắc người tới đúng là Hiệp sĩ đã kiểm định được điều phối, chống kẻ gian giả danh',
      'Để đăng nhập vào tài khoản điện thoại của nạn nhân',
      'Chỉ mang tính trang trí, có thể bỏ qua',
    ],
    1,
    'Handshake 2 chiều khóa chặt (incidentId + heroId + thời hạn) nhằm loại bỏ kẻ gian giả danh Hiệp sĩ.',
  ),
  q(
    'AF-03',
    'ANTI_FRAUD',
    true,
    'Nếu người tại hiện trường dụ bạn đi một mình vào phòng khóa trái cửa và bạn phát hiện có nhóm người lạ nấp bên trong, hành động đúng là gì?',
    [
      'Bước vào thương lượng xem họ cần gì',
      'Lùi ngay ra khu vực sáng đông người, bấm nút Hero Panic P0 (hoặc rung SOS Watch 5), giữ Hộp đen ghi âm và gọi 113',
      'Đứng yên tắt ứng dụng SafeSolo để đỡ tốn pin',
      'Đưa điện thoại của mình cho họ xem bản đồ',
    ],
    1,
    'Tính mạng Hiệp sĩ là ưu tiên tối thượng — rút lui an toàn và kích hoạt Hero Panic P0 ngay lập tức.',
  ),
  q(
    'AF-04',
    'ANTI_FRAUD',
    true,
    'Hành vi nào sau đây sẽ bị hệ thống chống gian lận khóa thưởng (Escrow) và thu hồi quyền Hiệp sĩ?',
    [
      'Đi đúng tốc độ và hoàn tất phiếu bàn giao SBAR cho 115',
      'Dùng Fake GPS, mượn nick bạn bè tự bấm SOS để cày điểm thưởng/voucher, hoặc dùng ảnh bằng cấp giả',
      'Bấm hủy ca an toàn sớm khi xe hỏng để hệ thống điều phối đồng đội khác',
      'Báo cáo ca SOS có dấu hiệu gài bẫy lên trung tâm TOC',
    ],
    1,
    'SafeSolo kiểm tra SHA-256 ảnh KYC, chống Mock GPS/Teleport và kiểm toán thông đồng cày thưởng.',
  ),
  q(
    'AF-05',
    'ANTI_FRAUD',
    false,
    'Khi nạn nhân bấm nút từ chối Hiệp sĩ vì cảm thấy lo ngại an toàn, bạn cần làm gì?',
    [
      'Cố bám theo và yêu cầu nạn nhân giải thích',
      'Tôn trọng quyết định, lập tức rời khỏi khu vực, để hệ thống điều phối đồng đội khác hoặc 115',
      'Gọi điện liên tục hỏi tại sao lại từ chối',
      'Chụp ảnh nhà nạn nhân để làm bằng chứng tranh cãi',
    ],
    1,
    'Quyền từ chối an toàn của nạn nhân là tuyệt đối; bám theo sau khi bị từ chối bị ghi nhận là hành vi nguy hiểm.',
  ),
];

const TRACK_CORE_BANKS = {
  MEDICAL_NURSE: [
    q('MED-01', 'CORE_DOMAIN', true, 'Theo AHA 2020, tần số và độ sâu ép tim CPR chuẩn cho người lớn là bao nhiêu?', ['60-80 lần/phút, sâu 2-3 cm', '100-120 lần/phút, sâu 5-6 cm và thả ngực hoàn toàn', '140-160 lần/phút, sâu 8 cm', '80-90 lần/phút, không cần thả ngực'], 1, 'Chuẩn AHA 2020: 100–120 lần/phút, sâu 5–6 cm, để lồng ngực nở lại hoàn toàn.'),
    q('MED-02', 'CORE_DOMAIN', true, 'Tỷ lệ ép tim / thổi ngạt chuẩn cho 1 người cấp cứu ngừng tim người lớn là?', ['15:2', '30:2', '50:5', '10:1'], 1, 'Tỷ lệ chuẩn cho người lớn là 30 lần ép tim : 2 lần thổi ngạt (hoặc ép tim liên tục nếu không có mặt nạ bảo hộ).'),
    q('MED-03', 'CORE_DOMAIN', false, 'Dấu hiệu FAST nhận diện sớm đột quỵ cấp gồm những yếu tố nào?', ['Sốt, Ho, Đau họng, Mệt', 'Méo mặt (Face), Yếu liệt tay (Arm), Nói ngọng (Speech), Gọi 115 ngay (Time)', 'Đau bụng, Buồn nôn, Tiêu chảy', 'Chóng mặt nhẹ khi đứng dậy'], 1, 'FAST giúp nhận diện đột quỵ trong giờ vàng để chuyển thẳng trung tâm đột quỵ.'),
    q('MED-04', 'CORE_DOMAIN', true, 'Khi nạn nhân chảy máu động mạch phun thành tia ở chi và ép trực tiếp không cầm được, xử trí tiếp theo là?', ['Đắp lá cây hoặc bột nghệ', 'Đặt garô chuẩn phía trên vết thương 5-7cm và ghi chính xác giờ đặt garô', 'Rửa vết thương bằng cồn 90 độ rồi để hở', 'Chờ 30 phút xem máu có tự đông không'], 1, 'Garô đúng vị trí kèm ghi giờ đặt (nhắc 45 phút) cứu sống nạn nhân xuất huyết nặng.'),
    q('MED-05', 'CORE_DOMAIN', true, 'Hồ sơ y tế nạn nhân báo dị ứng Penicillin và đang dùng Warfarin. Lưu ý quan trọng nhất khi sơ cứu/bàn giao là?', ['Cho uống ngay Aspirin để giảm đau', 'Báo ngay cho 115 về dị ứng Penicillin và nguy cơ chảy máu nặng do Warfarin', 'Bỏ qua vì không liên quan sơ cứu', 'Tự ý cho uống kháng sinh dự phòng'], 1, 'Người dùng thuốc chống đông Warfarin có nguy cơ xuất huyết nội rất cao; phải báo nổi bật trong SBAR.'),
    q('MED-06', 'CORE_DOMAIN', false, 'Khi sử dụng máy sốc tim tự động AED, thời điểm máy phân tích nhịp tim cần làm gì?', ['Tiếp tục ép tim mạnh hơn', 'Yêu cầu mọi người tránh xa, tuyệt đối không chạm vào nạn nhân', 'Đổ nước lên ngực nạn nhân', 'Tắt máy sau 5 giây'], 1, 'Chạm vào nạn nhân khi AED phân tích sẽ gây nhiễu sóng ECG hoặc giật điện khi sốc.'),
    q('MED-07', 'CORE_DOMAIN', false, 'Nạn nhân bất tỉnh nhưng vẫn còn thở đều bình thường, không nghi chấn thương cột sống cổ — đặt tư thế nào?', ['Nằm ngửa kê gối thật cao', 'Tư thế nằm nghiêng an toàn (Recovery Position) để tránh tụt lưỡi/sặc', 'Ngồi thẳng dựa tường', 'Nằm sấp úp mặt'], 1, 'Tư thế nằm nghiêng an toàn giúp thông thoáng đường thở và dẫn lưu dịch nôn.'),
    q('MED-08', 'CORE_DOMAIN', false, 'Nạn nhân bị vật sắc nhọn (mảnh kính/dao) còn cắm sâu trong bụng/ngực. Hành động đúng là?', ['Rút thật nhanh dị vật ra rồi băng lại', 'Giữ nguyên dị vật, chèn cố định xung quanh để chống chảy máu ồ ạt và chuyển 115 khẩn', 'Đẩy dị vật vào sâu hơn', 'Cho nạn nhân uống nhiều nước ấm'], 1, 'Rút dị vật cắm sâu làm mất nút cầm máu cơ học, gây xuất huyết ồ ạt tử vong.'),
    q('MED-09', 'CORE_DOMAIN', false, 'Nạn nhân sốt cao nghi Sốt xuất huyết Dengue. Nhóm thuốc giảm đau/hạ sốt nào CHỐNG CHỈ ĐỊNH tuyệt đối?', ['Paracetamol đúng liều', 'Aspirin và nhóm NSAID (Ibuprofen, Diclofenac)', 'Oresol bù nước điện giải', 'Chườm ấm'], 1, 'Aspirin/NSAID gây rối loạn đông máu và xuất huyết tiêu hóa nặng ở bệnh nhân sốt xuất huyết.'),
    q('MED-10', 'CORE_DOMAIN', false, 'Phân loại thương vong hàng loạt (START Triage): Nạn nhân có nhịp thở > 30 lần/phút hoặc không làm theo y lệnh đơn giản thuộc thẻ màu nào?', ['Xanh lá (Minor)', 'Đỏ (Immediate — Ưu tiên cứu sống ngay)', 'Đen (Expectant)', 'Trắng'], 1, 'Theo START Triage, rối loạn hô hấp (>30 l/p), tuần hoàn hoặc tri giác đều xếp thẻ Đỏ (Immediate).'),
    q('MED-11', 'CORE_DOMAIN', false, 'Dấu hiệu sớm của Sốc phản vệ độ II–III cần xử trí khẩn cấp là gì?', ['Ngứa nhẹ một nốt muỗi đốt', 'Nổi mày đay toàn thân kèm khó thở, khò khè, tụt huyết áp, choáng váng', 'Đói bụng nhẹ', 'Buồn ngủ sau ăn'], 1, 'Phản vệ diễn tiến cực nhanh gây suy hô hấp/tuần hoàn — gọi 115 ngay và hỗ trợ tư thế nằm đầu thấp nếu tụt áp.'),
    q('MED-12', 'CORE_DOMAIN', false, 'Nạn nhân nghi chấn thương cột sống cổ sau tai nạn xe máy đang còn tỉnh táo. Bước ưu tiên là?', ['Bế xốc dậy đưa lên xe máy chở đi ngay', 'Cố định thủ công đầu-cổ thẳng trục (C-Spine), hạn chế di chuyển và chờ cáng cứng 115', 'Xoay cổ sang hai bên kiểm tra có đau không', 'Tháo mũ bảo hiểm bằng cách giật mạnh'], 1, 'Di chuyển sai cách ở ca chấn thương cột sống cổ có thể gây liệt vĩnh viễn.'),
  ],
  FIRE_RESCUE: [
    q('FIR-01', 'CORE_DOMAIN', true, 'Tiếp cận nhà dân ngập nước sâu 60cm có người kẹt bên trong, kiểm tra đầu tiên bắt buộc là gì?', ['Lội thẳng xuống nước thật nhanh', 'Kiểm tra và cắt nguồn điện tổng / cảnh báo rò điện lưới trước khi xuống nước', 'Cầm gậy sắt dò đường dưới nước', 'Đeo tai nghe nghe nhạc cho bình tĩnh'], 1, 'Rò điện trong vùng ngập gây tử vong tức thì cho cả nạn nhân lẫn người cứu hộ.'),
    q('FIR-02', 'CORE_DOMAIN', true, 'Khi di chuyển trong khu vực có khói cháy dày đặc, tư thế an toàn nhất là gì?', ['Chạy thẳng đứng thật nhanh', 'Cúi thấp sát sàn nhà (khói nóng và khí CO bốc lên trên), dùng khăn ẩm che mũi miệng và lần theo tường', 'Mở tung mọi cửa sổ đón gió lớn vào đám cháy', 'Dùng thang máy để xuống nhanh'], 1, 'Khí độc và nhiệt tập trung ở tầng trên; tuyệt đối không dùng thang máy khi có cháy.'),
    q('FIR-03', 'CORE_DOMAIN', true, 'Khi cứu người đuối nước đang vùng vẫy hoảng loạn dưới nước sâu, nguyên tắc chuẩn là?', ['Bơi thẳng đối diện ôm lấy cổ nạn nhân', 'Ưu tiên ném phao/dây/sào (Reach–Throw–Row); chỉ bơi tiếp cận từ phía sau lưng khi có kỹ năng & phao', 'Nhảy xuống đẩy nạn nhân từ phía trước', 'Kéo tóc nạn nhân đi ngược dòng'], 1, 'Nạn nhân hoảng loạn có xu hướng ghì chặt người cứu gây chết đuối kép.'),
    q('FIR-04', 'CORE_DOMAIN', false, 'Đám cháy do chập điện đang còn nguồn điện hoặc cháy dầu mỡ nhà bếp KHÔNG được dập bằng gì?', ['Bình chữa cháy bột ABC / CO2 hoặc chăn chống cháy', 'Tạt nước trực tiếp vào đám cháy', 'Ngắt cầu dao điện rồi dùng bình CO2', 'Đậy nắp nồi kín khi cháy dầu'], 1, 'Nước dẫn điện gây điện giật và làm dầu nóng bắn tung tóe bùng cháy lớn hơn.'),
    q('FIR-05', 'CORE_DOMAIN', false, 'Trước khi mở một cánh cửa đóng kín trong nhà đang cháy, cần kiểm tra dấu hiệu nào?', ['Đạp tung cửa thật mạnh', 'Dùng mu bàn tay chạm nhẹ cánh cửa/tay nắm kiểm tra nhiệt độ và quan sát khói luồn khe cửa (tránh cháy bùng backdraft)', 'Đứng sát mặt vào khe cửa hít thử', 'Xịt nước lên ổ khóa'], 1, 'Cửa nóng rực cảnh báo đám cháy lớn sát phía sau, mở đột ngột dễ gây nổ khí cháy (backdraft).'),
    q('FIR-06', 'CORE_DOMAIN', false, 'Sơ cứu ban đầu cho nạn nhân bị bỏng nhiệt diện tích nhỏ không biến chứng là?', ['Bôi kem đánh răng, nước mắm hoặc chườm đá trực tiếp', 'Làm mát dưới vòi nước sạch mát (15-20 phút), tháo nhẹ trang sức trước khi sưng và che gạc sạch vô trùng', 'Chọc vỡ ngay các bóng nước phồng rộp', 'Rắc phấn rôm lên vết bỏng'], 1, 'Nước sạch mát giảm tổn thương sâu; kem đánh răng và đá lạnh làm hoại tử mô nặng hơn.'),
    q('FIR-07', 'CORE_DOMAIN', false, 'Nạn nhân ngạt khói cháy được đưa ra khỏi phòng kín, bước đầu tiên sau khi ra nơi thoáng khí là?', ['Cho uống nước đá lạnh', 'Đánh giá ý thức, đường thở, nhịp thở; nếu ngừng thở tiến hành CPR ngay và gọi 115 cấp oxy', 'Để nạn nhân tự đi bộ về nhà', 'Đắp chăn thật dày'], 1, 'Ngộ độc khí CO/khói cháy cần đánh giá hô hấp ngay lập tức và thở oxy nồng độ cao tại cơ sở y tế.'),
    q('FIR-08', 'CORE_DOMAIN', false, 'Khi cứu người bị kẹt trong xe tai nạn có mùi xăng rò rỉ, bước bảo đảm an toàn hiện trường gồm?', ['Bật bật lửa soi gầm xe tìm nạn nhân', 'Tắt khóa điện xe, kéo phanh tay, chuẩn bị bình chữa cháy và cách ly nguồn tia lửa', 'Nổ máy xe chạy thử', 'Đứng hút thuốc chờ xe cẩu'], 1, 'Hơi xăng rò rỉ chỉ cần một tia lửa điện nhỏ là bùng cháy dữ dội.'),
    q('FIR-09', 'CORE_DOMAIN', false, 'Trong vùng nghi rò rỉ khí gas LPG nồng độ cao trong căn hộ kín, tuyệt đối KHÔNG làm điều gì?', ['Mở nhẹ cửa thông gió tự nhiên từ bên ngoài', 'Bật/tắt công tắc đèn, bấm chuông cửa hoặc gọi điện thoại ngay trong vùng khí gas', 'Khóa van bình gas nếu an toàn', 'Sơ tán người ra khỏi căn hộ và gọi 114'], 1, 'Tia lửa điện từ công tắc đèn hoặc thiết bị điện tử đủ kích nổ hỗn hợp khí gas.'),
    q('FIR-10', 'CORE_DOMAIN', false, 'Sau khi tiếp cận hiện trường có nguy cơ sụp đổ kết cấu thứ cấp (tường nứt/cây đổ), Hiệp sĩ cần?', ['Tự ý chui sâu vào đống đổ nát không bảo hộ', 'Thiết lập vành đai an toàn, khóa trạng thái SCENE_HAZARD_HOLD, gọi 114 CNCH chuyên nghiệp', 'Kêu gọi người hiếu kỳ đứng sát vào xem', 'Tháo dỡ cột trụ đang chống đỡ'], 1, 'Kết cấu mất ổn định đòi hỏi thiết bị chống đỡ chuyên dụng của lực lượng 114.'),
    q('FIR-11', 'CORE_DOMAIN', false, 'Khi nạn nhân bị điện giật vẫn đang dính vào dây điện trần, cách tách nạn nhân an toàn là?', ['Nắm trực tiếp tay áo nạn nhân kéo mạnh ra', 'Ngắt cầu dao/aptomat trước; nếu không thể, đứng trên vật cách điện khô dùng sào gỗ/nhựa khô gạt dây điện', 'Tạt nước làm mát dây điện', 'Dùng thanh sắt gạt dây điện'], 1, 'Chạm trực tiếp hoặc dùng vật ẩm ướt khiến người cứu bị điện giật nối tiếp.'),
    q('FIR-12', 'CORE_DOMAIN', false, 'Khi phối hợp với lực lượng 114/115 tại hiện trường cháy nổ, Hiệp sĩ cần cung cấp thông tin gì ngắn gọn nhất?', ['Tên hàng xóm xung quanh', 'Vị trí chính xác, số người nghi kẹt, nguồn cháy/điện/gas, lối xe chữa cháy tiếp cận thuận lợi', 'Giá trị tài sản trong nhà', 'Lịch sử xây dựng ngôi nhà'], 1, 'Thông tin hiện trường chính xác giúp xe PCCC triển khai đường vòi và cứu người nhanh nhất.'),
  ],
  POLICE_SECURITY: [
    q('POL-01', 'CORE_DOMAIN', true, 'Khi nhận tín hiệu SOS ngầm (DURESS_COVERT — nạn nhân bị khống chế), nguyên tắc tác chiến SỐ 1 là gì?', ['Gọi điện mở loa ngoài hỏi lớn "Bạn đang bị cướp phải không?"', 'Tuyệt đối giữ bí mật không làm đối tượng kích động, giám sát từ xa, phối hợp TOC và báo ngay 113 tiếp cận chiến thuật', 'Chạy xông thẳng vào la lớn gây chú ý', 'Nhắn tin liên tục làm điện thoại nạn nhân reo chuông'], 1, 'Lộ tín hiệu Duress có thể khiến đối tượng gây hại ngay lập tức cho nạn nhân.'),
    q('POL-02', 'CORE_DOMAIN', true, 'Về ranh giới pháp lý dân sự trên SafeSolo, Hiệp sĩ ngạch An ninh KHÔNG được phép làm điều gì?', ['Bảo vệ nạn nhân rút về nơi công cộng an toàn và chờ 113', 'Tự ý khám xét trái pháp luật, giữ tài sản/giấy tờ công dân hoặc dùng bạo lực vượt quá phòng vệ chính đáng', 'Ghi nhận đặc điểm nhận dạng, biển số xe và bảo toàn hiện trường', 'Hạ nhiệt xung đột bằng giao tiếp bình tĩnh'], 1, 'Mọi hành động hỗ trợ dân sự phải tuân thủ nghiêm pháp luật và giới hạn phòng vệ chính đáng.'),
    q('POL-03', 'CORE_DOMAIN', true, 'Phát hiện đối tượng tại hiện trường có hung khí sắc nhọn và thái độ kích động, khoảng cách an toàn tối thiểu khi tiếp cận là?', ['Đứng sát trong vòng 1 mét để dễ nói chuyện', 'Giữ khoảng cách an toàn tối thiểu 10–15 mét, có vật cản/lối thoát, tuyệt đối không đối đầu tay không và gọi 113', 'Quay lưng bỏ điện thoại xuống đất', 'Thách thức đối tượng bỏ vũ khí'], 1, 'Khoảng cách an toàn và lối thoát giúp tránh thương vong và chờ lực lượng 113 chuyên trách.'),
    q('POL-04', 'CORE_DOMAIN', false, 'Kỹ thuật hạ nhiệt xung đột (De-escalation) hiệu quả khi đối mặt tình huống cãi vã căng thẳng là gì?', ['Quát lớn át tiếng và chỉ tay vào mặt đối tượng', 'Giữ giọng trầm bình tĩnh, tư thế mở không đe dọa, tách nạn nhân ra khu vực sáng có nhân chứng', 'Đứng chặn hết mọi lối đi của đối tượng', 'Ghi hình dí sát vào mặt đối tượng để khiêu khích'], 1, 'Giọng nói ổn định, giữ khoảng cách và tách nạn nhân ra nơi sáng giảm nguy cơ leo thang bạo lực.'),
    q('POL-05', 'CORE_DOMAIN', false, 'Khi hộ tống người bị theo dõi (Stalking) lúc đêm khuya về nơi an toàn, điểm đến ưu tiên nhất là?', ['Một con hẻm vắng gần đó', 'Đồn Công an gần nhất, Trạm An Toàn SafePoint mở cửa 24/7 hoặc cửa hàng tiện lợi có camera và ánh sáng', 'Đưa thẳng về nhà riêng của Hiệp sĩ', 'Đứng lại giữa đoạn đường tối nói chuyện'], 1, 'Không dẫn kẻ theo dõi về nhà nạn nhân và không đưa nạn nhân về nhà riêng Hiệp sĩ — luôn chọn điểm công cộng 24/7 hoặc công an.'),
    q('POL-06', 'CORE_DOMAIN', false, 'Nguyên tắc bảo vệ dấu vết chứng cứ tại hiện trường vụ việc hình sự chờ Công an 113 là?', ['Dọn dẹp sạch đồ đạc rơi vãi cho gọn', 'Giữ nguyên hiện trạng, không chạm tay trần vào hung khí/vật chứng, ghi nhận thời gian và nhân chứng', 'Cầm hung khí cất vào cốp xe mang đi', 'Cho mọi người xung quanh vào chụp ảnh tự do'], 1, 'Bảo toàn nguyên trạng giúp cơ quan điều tra thu thập dấu vết pháp y chính xác.'),
    q('POL-07', 'CORE_DOMAIN', false, 'Nạn nhân bị giật túi/tấn công đang trong trạng thái hoảng loạn sau khi an toàn. Bạn ưu tiên làm gì trước?', ['Tra hỏi dồn dập như thẩm vấn', 'Trấn an tâm lý, kiểm tra nhanh thương tích kín, báo người thân/113 và kích hoạt Hộp đen ghi lời khai sớm', 'Yêu cầu nạn nhân tự chạy đuổi theo kẻ gian', 'Để nạn nhân ở lại một mình để tự bình tĩnh'], 1, 'Kiểm tra chấn thương ẩn và ổn định tâm lý nạn nhân trước khi làm việc với cơ quan chức năng.'),
    q('POL-08', 'CORE_DOMAIN', false, 'Khi điều phối Buddy-Pair (2 Hiệp sĩ đi cùng vào ca đêm rủi ro cao), quy trình đúng là?', ['Ai chạy nhanh hơn thì cứ vào trước', 'Hội quân tại điểm Rendezvous cách hiện trường ~120m, phân công 1 người quan sát vòng ngoài – 1 người giao tiếp, cùng giữ liên lạc TOC', 'Tách ra đi 2 đường khác nhau tắt GPS', 'Không cần bật HeroShield Check-in'], 1, 'Đi đôi đúng quy trình giúp hỗ trợ chéo tầm nhìn và tránh bị chia cắt phục kích.'),
    q('POL-09', 'CORE_DOMAIN', false, 'Dấu hiệu nhận biết đối tượng có nguy cơ dàn cảnh cướp xe/điện thoại của Hiệp sĩ là?', ['Nạn nhân ở khu vực đông đúc có nhiều nhân chứng xác nhận', 'Tài khoản mới lập, gọi vào hẻm cụt tối, từ chối nghe gọi/video xác minh, hối thúc đi một mình và đóng cửa phòng', 'Nạn nhân gửi kèm nhịp tim Watch bất thường và có người thân xác nhận', 'Nạn nhân đang chờ tại sảnh chung cư có bảo vệ'], 1, 'Hội tụ các dấu hiệu ẩn danh + không gian kín + tách lẻ là mô hình bẫy kinh điển.'),
    q('POL-10', 'CORE_DOMAIN', false, 'Khi nạn nhân là nữ đi một mình vào ban đêm lo ngại an toàn, Hiệp sĩ cần thể hiện sự minh bạch bằng cách nào?', ['Tắt đèn xe và không đeo thẻ', 'Đứng ở nơi có ánh sáng, cho xem ngay Thẻ Xác Thực + QR Handshake HMAC, giữ khoảng cách lịch sự và kết nối loa với người thân/TOC', 'Đề nghị nạn nhân lên xe ngay mà không cần kiểm tra mã', 'Yêu cầu nạn nhân tắt tính năng chia sẻ vị trí'], 1, 'Sự minh bạch xác thực danh tính 2 chiều tạo niềm tin tuyệt đối và chống mạo danh.'),
    q('POL-11', 'CORE_DOMAIN', false, 'Nếu phát hiện một Hiệp sĩ khác trên mạng lưới có dấu hiệu lợi dụng thông tin nạn nhân, hành động đúng là?', ['Làm ngơ vì là đồng đội', 'Báo cáo ngay trên kênh Safety Report của TOC để cách ly kiểm tra và bảo vệ nạn nhân', 'Tự giải quyết kín không báo hệ thống', 'Xóa lịch sử trò chuyện'], 1, 'An toàn của nạn nhân và uy tín mạng lưới luôn đặt trên lợi ích cá nhân.'),
    q('POL-12', 'CORE_DOMAIN', false, 'Chu kỳ Check-in an toàn HeroShield được hệ thống tự động siết ngắn xuống bao lâu trong ca AMBUSH_SUSPECT?', ['60 phút', '3 phút mỗi lần (rút ngắn từ chuẩn 5 phút)', 'Không cần check-in', '24 giờ'], 1, 'Ca nghi bẫy rút chu kỳ HeroShield xuống 3 phút để TOC phát hiện mất tín hiệu gần như tức thời.'),
  ],
  RED_CROSS_FIRST_AID: [
    q('RC-01', 'CORE_DOMAIN', true, 'Tần số ép tim ngoài lồng ngực chuẩn trong sơ cấp cứu BLS là bao nhiêu?', ['60-70 lần/phút', '100-120 lần/phút (đồng bộ nhịp 110 BPM trên Watch)', '150 lần/phút', '40 lần/phút'], 1, 'Ép tim 100–120 lần/phút sâu 5–6cm đảm bảo tưới máu não và mạch vành.'),
    q('RC-02', 'CORE_DOMAIN', true, 'Xử trí sơ cứu đầu tiên cho vết thương chảy máu ngoài ở tay/chân là gì?', ['Đặt ngay garô cho mọi vết trầy xước nhỏ', 'Đeo găng tay bảo hộ, dùng gạc sạch ép trực tiếp chắc và liên tục lên vết thương, nâng cao chi', 'Rắc thuốc bột không rõ nguồn gốc', 'Rửa bằng xà phòng đặc rồi để chảy tự do'], 1, 'Ép trực tiếp bằng gạc sạch kiểm soát được hơn 90% trường hợp chảy máu ngoài.'),
    q('RC-03', 'CORE_DOMAIN', true, 'Nạn nhân người lớn còn tỉnh bị hóc dị vật đường thở hoàn toàn (không nói, không ho được). Kỹ thuật chuẩn là?', ['Cho uống thật nhiều nước lọc', 'Thực hiện vỗ lưng 5 lần kết hợp ấn bụng Heimlich 5 lần luân phiên cho tới khi dị vật bật ra', 'Dùng tay móc sâu vào cổ họng khi không thấy dị vật', 'Đặt nạn nhân nằm ngửa chờ tự hết'], 1, 'Vỗ lưng + Heimlich tạo áp lực đẩy dị vật bật ra khỏi thanh quản.'),
    q('RC-04', 'CORE_DOMAIN', false, 'Sơ cứu người bị ngất xỉu thoáng qua do hạ đường huyết/nắng nóng (còn thở bình thường) cần làm gì?', ['Vực dậy bắt đi lại ngay', 'Đặt nằm nơi thoáng mát, nới lỏng quần áo, kê chân cao ~30cm và theo dõi tri giác', 'Tát mạnh vào mặt nhiều lần', 'Đổ nước vào miệng khi chưa tỉnh hẳn'], 1, 'Kê cao chân giúp máu hồi lưu về não; tuyệt đối không đổ nước khi chưa tỉnh táo hoàn toàn.'),
    q('RC-05', 'CORE_DOMAIN', false, 'Khi sơ cứu người lên cơn co giật động kinh, hành động NÀO LÀ SAI NGHIÊM TRỌNG?', ['Dọn dẹp vật sắc nhọn xung quanh và lót mềm dưới đầu nạn nhân', 'Nhét thìa, ngón tay hoặc vật cứng vào miệng nạn nhân / đè giữ chặt tay chân', 'Theo dõi thời gian cơn co giật và đặt nằm nghiêng khi hết giật', 'Gọi 115 nếu cơn kéo dài > 5 phút'], 1, 'Nhét vật cứng vào miệng dễ gây gãy răng, rách nướu và tắc nghẽn đường thở.'),
    q('RC-06', 'CORE_DOMAIN', false, 'Nạn nhân nghi gãy xương cẳng tay kín, nguyên tắc bất động sơ cứu đúng là?', ['Kéo nắn mạnh cho xương thẳng lại', 'Cố định nẹp mềm/cứng bao gồm cả 2 khớp trên và dưới ổ gãy ở tư thế cơ năng, kiểm tra mạch đầu ngón', 'Bó thật chặt đến mức tím tái đầu ngón tay', 'Bảo nạn nhân xoay cổ tay thử'], 1, 'Không tự nắn xương tại hiện trường; luôn cố định qua 2 khớp và kiểm tra tuần hoàn ngoại vi.'),
    q('RC-07', 'CORE_DOMAIN', false, 'Bị chảy máu cam nhiều ở người lớn, tư thế sơ cứu chuẩn là?', ['Ngửa hẳn đầu ra sau để máu chảy xuống họng', 'Ngồi hơi cúi đầu về phía trước, dùng ngón tay bóp chặt 2 cánh mũi liên tục 10–15 phút và thở bằng miệng', 'Nằm ngửa không cần bóp mũi', 'Nhét bông bẩn vào sâu trong mũi'], 1, 'Ngửa đầu ra sau dễ gây sặc máu hoặc nôn; cúi nhẹ và ép cánh mũi giúp cầm máu hiệu quả.'),
    q('RC-08', 'CORE_DOMAIN', false, 'Sơ cứu nạn nhân bị bỏng hóa chất (axit/kiềm) bắn lên da cần làm gì ngay?', ['Trung hòa bằng hóa chất ngược tính ngay lập tức', 'Rửa xả liên tục bằng dòng nước sạch chảy nhẹ tối thiểu 20 phút, tháo quần áo dính hóa chất cẩn thận', 'Bôi dầu gió hoặc mỡ trăn', 'Băng kín giữ nguyên hóa chất trên da'], 1, 'Rửa trôi bằng nước sạch liên tục là biện pháp an toàn nhất giúp loãng và loại hóa chất.'),
    q('RC-09', 'CORE_DOMAIN', false, 'Dấu hiệu cảnh báo cần gọi 115 khẩn cấp trong cơn đau ngực là?', ['Đau nhói 1 giây khi xoay vai', 'Đau thắt/đè nặng giữa ngực kéo dài > 5 phút, lan lên vai trái/hàm, vã mồ hôi lạnh, khó thở', 'Ngứa ngoài da ngực', 'Đau cơ nhẹ sau tập tạ'], 1, 'Đây là biểu hiện điển hình của Nhồi máu cơ tim cấp — gọi 115 và giữ nạn nhân nghỉ tuyệt đối.'),
    q('RC-10', 'CORE_DOMAIN', false, 'Khi nạn nhân bị sốc mất máu (da lạnh ẩm, mạch nhanh nhỏ, thở nhanh, khát nước), cần xử trí thế nào?', ['Cho uống thật nhiều nước ngọt có ga', 'Kiểm soát nguồn chảy máu, đặt nằm đầu bằng/kê chân nhẹ, giữ ấm cơ thể bằng chăn/áo và gọi 115', 'Bắt nạn nhân đứng dậy đi lại', 'Chườm đá toàn thân'], 1, 'Giữ ấm chống hạ thân nhiệt và không cho uống nước đề phòng cần gây mê phẫu thuật khẩn.'),
    q('RC-11', 'CORE_DOMAIN', false, 'Trong sơ cấp cứu, trang bị bảo hộ cá nhân (PPE) tối thiểu để phòng phơi nhiễm máu/dịch tiết là?', ['Không cần gì cả', 'Găng tay y tế Nitrile và mặt nạ bỏ túi CPR có van 1 chiều', 'Chỉ cần đội mũ bảo hiểm', 'Đeo kính râm thời trang'], 1, 'Bảo hộ PPE bảo vệ Hiệp sĩ khỏi nguy cơ phơi nhiễm bệnh truyền nhiễm qua đường máu.'),
    q('RC-12', 'CORE_DOMAIN', false, 'Giới hạn của Chuyên viên Sơ cấp cứu Chữ thập đỏ (Tier A) so với Bác sĩ (Tier S) là?', ['Được quyền tự tiêm thuốc truyền dịch ngoài đường', 'Không kê đơn thuốc, không thực hiện thủ thuật xâm lấn; tập trung sơ cứu BLS/AED/cầm máu và bàn giao 115', 'Không được phép làm CPR', 'Không cần ghi phiếu SBAR'], 1, 'Tuân thủ đúng phạm vi BLS giúp an toàn cho cả nạn nhân và tính pháp lý của Hiệp sĩ.'),
  ],
  WILDERNESS_EXPLORER: [
    q('WFR-01', 'CORE_DOMAIN', true, 'Khi sơ cứu nạn nhân bị rắn độc cắn ở vùng rừng núi/dã ngoại, hành động ĐÚNG theo chuẩn y khoa là?', ['Rạch vết cắn rồi dùng miệng hút nọc độc', 'Trấn an nạn nhân nằm yên, bất động chi bị cắn ngang hoặc thấp hơn tim, tháo nhẫn/đồng hồ và chuyển ngay tới viện có huyết thanh kháng nọc', 'Buộc garô thật chặt làm tím đen cả cánh tay', 'Đắp lá rừng giã nát lên vết cắn'], 1, 'Rạch hút nọc hoặc garô quá chặt gây hoại tử và nhiễm trùng nặng; bất động chi làm chậm hấp thu nọc.'),
    q('WFR-02', 'CORE_DOMAIN', true, 'Nạn nhân bị hạ thân nhiệt (Hypothermia) sau khi lạc mưa lạnh trên núi, xử trí đúng là?', ['Ngâm ngay vào bồn nước thật nóng sôi', 'Đưa vào nơi kín gió, thay quần áo ướt bằng đồ khô, ủ ấm từ từ vùng thân mình (ngực, cổ, bẹn) và cho uống ấm nếu tỉnh táo', 'Cho uống rượu mạnh để làm nóng người', 'Xoa bóp thật mạnh tay chân'], 1, 'Rượu gây giãn mạch mất nhiệt nhanh hơn; làm ấm quá nhanh ở chi dễ gây rối loạn nhịp tim.'),
    q('WFR-03', 'CORE_DOMAIN', false, 'Gặp dấu hiệu lũ quét khi đang cứu hộ khu vực khe suối (nước đục đột ngột, tiếng ầm xa, cành cây trôi nhiều), cần?', ['Cố lội ngang dòng suối sang bờ bên kia', 'Di chuyển ngay lập tức lên địa hình cao vuông góc với hướng dòng chảy, bỏ lại đồ nặng không cần thiết', 'Đứng sát mép suối quay phim', 'Trú dưới chân vách đất dựng đứng'], 1, 'Lũ quét dâng trong vài chục giây — lên cao ngay là quy tắc sống còn.'),
    q('WFR-04', 'CORE_DOMAIN', false, 'Trong vùng mất sóng di động 4G/5G khi tìm kiếm cứu nạn, công cụ nào của SafeSolo giúp duy trì liên lạc gần?', ['Chỉ chờ có Wi-Fi quán cà phê', 'Chế độ Offline SOS / BLE Mesh Relay + lưu tọa độ GPS gốc để đồng bộ ngay khi có sóng', 'Tắt định vị GPS để tiết kiệm pin', 'Xóa ứng dụng cài lại'], 1, 'BLE Mesh & Offline Queue giúp lưu vết tọa độ và truyền tiếp tín hiệu qua các máy lân cận.'),
    q('WFR-05', 'CORE_DOMAIN', false, 'Sơ cứu say nắng / sốc nhiệt (Heatstroke — thân nhiệt > 40°C, da nóng, lú lẫn) tại thực địa là?', ['Ủ thêm áo khoác cho ra mồ hôi', 'Đưa vào bóng râm, làm mát tích cực ngay bằng dội nước mát + quạt gió + chườm lạnh nách/bẹn/cổ và gọi 115', 'Cho uống cà phê đặc', 'Để tiếp tục đi bộ cho quen'], 1, 'Sốc nhiệt gây tổn thương não đa cơ quan rất nhanh — hạ nhiệt nhanh tại chỗ quyết định sự sống.'),
    q('WFR-06', 'CORE_DOMAIN', false, 'Khi vận chuyển nạn nhân nghi chấn thương nhẹ ở địa hình dốc trơn trượt, ưu tiên trước khi di chuyển là?', ['Cõng chạy thật nhanh xuống dốc', 'Cố định chắc vết thương/chi gãy, chọn lộ trình an toàn, dùng ít nhất 2 người hỗ trợ hoặc chờ đội cáng chuyên dụng', 'Kéo trượt nạn nhân xuống dốc', 'Để nạn nhân tự nhảy lò cò'], 1, 'Di chuyển thiếu kiểm soát trên địa hình dốc dễ gây tai nạn thứ phát cho cả đội.'),
    q('WFR-07', 'CORE_DOMAIN', false, 'Dấu hiệu nhận biết nguồn nước lũ tiềm ẩn nguy hiểm không được tự ý lội qua là?', ['Nước trong sâu 10cm đứng yên', 'Nước chảy xiết sâu trên đầu gối, gần miệng cống/hố ga mở, cột điện ngập nước hoặc có xoáy nước', 'Vũng nước mưa nhỏ trên vỉa hè sáng', 'Sân xi măng ẩm ướt'], 1, 'Dòng nước chảy xiết sâu 30–50cm đủ cuốn trôi người trưởng thành và hố ga mở gây hút chìm.'),
    q('WFR-08', 'CORE_DOMAIN', false, 'Nạn nhân bị ong vò vẽ đốt nhiều nốt ở vùng xa, dấu hiệu nào đòi hỏi sơ tán y tế khẩn cấp?', ['Đỏ nhẹ quanh 1 nốt đốt', 'Khó thở, sưng môi/mắt, nổi mẩn toàn thân, chóng mặt hoặc bị đốt > 10 nốt', 'Hơi ngứa tại chỗ sau 10 phút', 'Khát nước nhẹ'], 1, 'Ong đốt nhiều nốt có nguy cơ sốc phản vệ và suy thận cấp do tiêu cơ vân.'),
    q('WFR-09', 'CORE_DOMAIN', false, 'Khi cứu hộ trong bão lớn có sấm sét ngoài trời trống, vị trí tránh sét an toàn hơn là?', ['Đứng dưới gốc cây cao đơn độc hoặc cầm vật kim loại dài', 'Vào công trình kín/xe ô tô đóng kín cửa; nếu ngoài trời thì ngồi thu thấp người trên vật cách điện cách xa cây cao/mặt nước', 'Nằm dài sát mặt đất cạnh bờ hồ', 'Đứng trên đỉnh đồi cao nhất'], 1, 'Cây cao đơn độc và mặt nước dẫn sét cực mạnh.'),
    q('WFR-10', 'CORE_DOMAIN', false, 'Nguyên tắc quản lý pin và liên lạc khi trực cứu hộ thiên tai kéo dài nhiều giờ là?', ['Bật độ sáng màn hình 100% và quay video liên tục', 'Mang sạc dự phòng chống nước, bật tiết kiệm pin hợp lý, giữ nhịp định vị GPS và check-in định kỳ với TOC', 'Tắt điện thoại hoàn toàn khi đang làm nhiệm vụ', 'Không chia sẻ tọa độ cho đồng đội'], 1, 'Duy trì nguồn điện & vị trí sống giúp TOC điều phối chi viện khi đội cứu hộ gặp sự cố.'),
    q('WFR-11', 'CORE_DOMAIN', false, 'Khi cố định bong gân cổ chân nặng tại hiện trường dã ngoại, quy tắc RICE gồm những gì?', ['Chạy tiếp cho nóng khớp', 'Rest (Nghỉ ngơi) – Ice (Chườm mát) – Compression (Băng ép vừa phải) – Elevation (Kê cao chi)', 'Xoa dầu nóng thật mạnh rồi bẻ khớp', 'Ngâm nước sôi'], 1, 'RICE giảm sưng nề, giảm đau và tránh tổn thương dây chằng nặng thêm.'),
    q('WFR-12', 'CORE_DOMAIN', false, 'Vai trò của Hiệp sĩ ngạch Địa hình/Thiên tai (Tier A) trong ca bạo lực hình sự có vũ khí là?', ['Xông vào trực tiếp trấn áp đối tượng', 'Không xử lý đơn lẻ; giữ an toàn vòng ngoài, hỗ trợ dẫn đường và phối hợp lực lượng Công an 113 / Tier S An ninh', 'Bắt giữ nghi phạm đem đi', 'Tắt cảnh báo an ninh'], 1, 'Đúng chuyên môn và đúng giới hạn thẩm quyền giúp tối ưu hiệu quả cứu hộ.'),
  ],
  COMMUNITY_VOLUNTEER: [
    q('VOL-01', 'CORE_DOMAIN', true, 'Là Tình nguyện viên Cộng đồng (Tier B) mới được duyệt, quy chế Tập sự (Probation) quy định thế nào?', ['Được đi một mình ngay mọi ca P1 bạo lực đêm khuya', 'Cần hoàn thành 2 ca Tập sự (ca P3 an toàn hoặc đi kèm Mentor Tier S/A) đạt điểm 360° ≥ 80 để mở khóa trực độc lập', 'Không cần thi sát hạch và không bị giới hạn', 'Được quyền kê đơn thuốc như bác sĩ'], 1, 'Cơ chế Tập sự kèm cặp bảo vệ cả Tình nguyện viên mới lẫn nạn nhân.'),
    q('VOL-02', 'CORE_DOMAIN', true, 'Khi gặp ca chấn thương nặng có mảnh vỡ đâm sâu hoặc nạn nhân ngừng thở mà bạn là Tình nguyện viên Tier B, việc quan trọng nhất cần làm là?', ['Tự ý rút dị vật và cho uống thuốc giảm đau', 'Gọi ngay 115, kích hoạt đồng đội Tier S/chạy lấy máy AED gần nhất, hỗ trợ ép tim cơ bản nếu đã học và giữ đường thoáng cho xe cứu thương', 'Bế sốc nạn nhân bỏ lên xe máy chở đi ngay bất chấp chấn thương cổ', 'Đứng quay livestream chờ người khác'], 1, 'Đúng vai trò cầu nối nhanh (gọi 115, chạy AED, bảo vệ hiện trường) cứu sống rất nhiều sinh mạng mà không vượt thẩm quyền.'),
    q('VOL-03', 'CORE_DOMAIN', true, 'Tình nguyện viên Tier B có được phép tự ý nhận ca đơn lẻ thuộc nhóm Bạo lực/Vũ khí hoặc ca Nghi Bẫy (Risk ≥ 60) không?', ['Có, càng nguy hiểm càng được nhiều điểm', 'KHÔNG — Hệ thống khóa cứng không điều phối đơn lẻ; cần lực lượng 113 hoặc Tier S An ninh đi Buddy-Pair', 'Có nếu đi xe máy nhanh', 'Tùy tâm trạng lúc đó'], 1, 'Tuyệt đối không đặt Tình nguyện viên dân sự vào tình huống đối đầu bạo lực đơn lẻ.'),
    q('VOL-04', 'CORE_DOMAIN', false, 'Khi được điều phối làm AED Runner (người chạy lấy máy sốc tim AED) cho một ca ngừng tim, bạn làm gì?', ['Chạy tới hiện trường trước tay không rồi mới đi tìm AED', 'Xem tuyến đường Trạm SafePoint có AED gần nhất trên bản đồ, lấy máy và mang thẳng tới điểm Hiệp sĩ chính đang ép tim', 'Tắt định vị cho đỡ tốn pin', 'Chờ 15 phút xem có ai lấy giúp không'], 1, 'Mỗi phút chậm khử rung tim giảm ~10% cơ hội sống; AED Runner đóng vai trò cực kỳ then chốt.'),
    q('VOL-05', 'CORE_DOMAIN', false, 'Khi hỗ trợ người sống một mình quá hạn điểm danh (Welfare Check), cách tiếp cận lịch sự và an toàn là?', ['Đập cửa ồn ào lúc nửa đêm một mình', 'Liên hệ bảo vệ tòa nhà/chủ trọ hoặc đi cùng nhân chứng/đồng đội, xác minh qua điện thoại/chuông cửa và báo TOC nếu không phản hồi', 'Tự ý phá khóa vào nhà khi chưa có xác nhận khẩn cấp và nhân chứng', 'Đăng địa chỉ phòng trọ lên nhóm cộng đồng'], 1, 'Luôn có bảo vệ/chủ trọ/nhân chứng khi kiểm tra căn hộ giúp minh bạch và đúng pháp luật.'),
    q('VOL-06', 'CORE_DOMAIN', false, 'Nếu tới hiện trường tai nạn giao thông trên đường đông xe, bước bảo vệ hiện trường đầu tiên là?', ['Đứng giữa làn xe đang chạy không bật đèn cảnh báo', 'Bật đèn cảnh báo nguy hiểm, đặt vật báo hiệu từ xa, nhờ người xung quanh phân luồng nhẹ để tránh tai nạn liên hoàn', 'Bắt người đi đường dừng lại hết để tranh cãi ai đúng ai sai', 'Di chuyển xe tai nạn đi chỗ khác trước khi hỗ trợ nạn nhân'], 1, 'Tránh tai nạn thứ phát trên đường giao thông luôn là ưu tiên hàng đầu của 3S.'),
    q('VOL-07', 'CORE_DOMAIN', false, 'Khi gọi tổng đài 115 để hỗ trợ bàn giao, 4 thông tin cần nói RÕ VÀ NGẮN GỌN nhất là?', ['Kể dài dòng lịch sử khu phố', 'Địa chỉ chính xác/mốc dễ nhận, tình trạng nạn nhân (tỉnh/ngưng thở/chảy máu), số lượng nạn nhân và số điện thoại liên hệ giữ máy', 'Hỏi xem xe cứu thương màu gì', 'Cúp máy ngay sau khi nói "có người bị nạn"'], 1, 'Nói đủ địa chỉ + tình trạng + số người và giữ máy để tổng đài viên 115 hướng dẫn thêm.'),
    q('VOL-08', 'CORE_DOMAIN', false, 'Nạn nhân bị choáng mệt, tỉnh táo nhưng mặt tái và ra mồ hôi, bạn nên làm gì?', ['Cho uống nước tăng lực và thuốc giảm đau của bạn', 'Hỗ trợ ngồi/nằm nơi thoáng mát, nới lỏng cổ áo, hỏi nhanh bệnh nền/dị ứng (hoặc xem thẻ I.C.E) và theo dõi sát', 'Bắt nạn nhân tự đứng dậy đi bộ', 'Để nạn nhân ngồi ngoài nắng'], 1, 'Không tự ý đưa thuốc cá nhân vì có thể gây sốc phản vệ hoặc tương tác thuốc.'),
    q('VOL-09', 'CORE_DOMAIN', false, 'Nạn nhân có vết thương chảy máu nhẹ ở cẳng tay, bạn cần lưu ý gì để bảo vệ bản thân?', ['Dùng tay trần chùi máu trực tiếp', 'Đeo găng tay y tế hoặc dùng lớp gạc/túi sạch ngăn cách tránh tiếp xúc trực tiếp với máu, rửa tay sát khuẩn sau hỗ trợ', 'Thổi vào vết thương cho đỡ đau', 'Dùng khăn giấy ẩm lau đi lau lại'], 1, 'Phòng tránh tiếp xúc trực tiếp máu/dịch tiết bảo vệ an toàn sinh học cho cả 2 phía.'),
    q('VOL-10', 'CORE_DOMAIN', false, 'Khi đi cùng Mentor (Hiệp sĩ cấp cao) trong ca Tập sự, thái độ phối hợp chuẩn mực là?', ['Tự ý làm ngược chỉ dẫn của Mentor', 'Tuân thủ phân công của Mentor (quan sát vòng ngoài, giữ đường thoáng, hỗ trợ dụng cụ, gọi 115) và học rút kinh nghiệm sau ca', 'Bỏ về giữa chừng không báo', 'Cầm điện thoại quay mặt nạn nhân đăng mạng'], 1, 'Phối hợp kỷ luật trong tổ ứng cứu giúp ca xử lý trơn tru và giúp Tập sự trưởng thành nhanh.'),
    q('VOL-11', 'CORE_DOMAIN', false, 'Khi có Cảnh báo Thiên tai / Ngập lụt trên SafeSolo, Tình nguyện viên hỗ trợ cộng đồng bằng cách nào an toàn nhất?', ['Lội nước sâu chảy xiết không áo phao để chụp ảnh', 'Báo điểm ngập/cây đổ chính xác lên Radar, hỗ trợ hướng dẫn người già/trẻ nhỏ tại điểm an toàn và phối hợp cơ quan chức năng', 'Phát tán tin đồn chưa kiểm chứng', 'Chặn đường xe cứu hộ'], 1, 'Thông tin chuẩn xác và hỗ trợ tại vùng an toàn mang lại giá trị lớn mà không tạo thêm rủi ro.'),
    q('VOL-12', 'CORE_DOMAIN', false, 'Mục tiêu của hệ thống đánh giá 360° & Bằng khen Công dân Nghĩa hiệp trên SafeSolo là gì?', ['Khuyến khích chạy đua tốc độ bất chấp đèn đỏ để lấy điểm', 'Ghi nhận minh bạch đóng góp thực tế, đề cao kỷ luật an toàn, tôn trọng nạn nhân và hỗ trợ xác thực thành tích công dân/sinh viên', 'Cho phép tạo nhiều tài khoản để tự đánh giá lẫn nhau', 'Thay thế hoàn toàn vai trò của bệnh viện'], 1, 'SafeSolo thưởng cho sự chuẩn mực, an toàn và cống hiến thật — nghiêm cấm gian lận cày điểm.'),
  ],
};

// Lưu phiên thi tạm thời phía server (có TTL 20 phút, chống lộ đáp án)
const activeExamSessions = new Map();

function shuffleArray(list) {
  const arr = [...list];
  for (let i = arr.length - 1; i > 0; i -= 1) {
    const j = crypto.randomInt(0, i + 1);
    [arr[i], arr[j]] = [arr[j], arr[i]];
  }
  return arr;
}

function createExamSession(userId, professionCategory = 'COMMUNITY_VOLUNTEER') {
  const track = getTrackMeta(professionCategory);
  const coreBank = TRACK_CORE_BANKS[track.code] || TRACK_CORE_BANKS.COMMUNITY_VOLUNTEER;

  const pickedCore = shuffleArray(coreBank).slice(0, 12);
  const pickedLegal = shuffleArray(SHARED_LEGAL_SAFETY_BANK).slice(0, 4);
  const pickedFraud = shuffleArray(SHARED_ANTI_FRAUD_BANK).slice(0, 4);

  const combined = shuffleArray([...pickedCore, ...pickedLegal, ...pickedFraud]);
  const sessionId = `EXM-${crypto.randomUUID().slice(0, 12).toUpperCase()}`;
  const issuedAt = new Date();
  const expiresAt = new Date(issuedAt.getTime() + 20 * 60 * 1000);

  const answerKey = new Map();
  const clientQuestions = combined.map((item, idx) => {
    const indexedOpts = item.options.map((text, optIdx) => ({
      text,
      isCorrect: optIdx === item.correctIndex,
    }));
    const shuffledOpts = shuffleArray(indexedOpts).map((opt, newIdx) => ({
      optionId: `${item.id}_OPT_${newIdx}`,
      label: String.fromCharCode(65 + newIdx),
      text: opt.text,
      isCorrect: opt.isCorrect,
    }));
    const correctOpt = shuffledOpts.find((o) => o.isCorrect);
    answerKey.set(item.id, {
      questionId: item.id,
      axis: item.axis,
      critical: Boolean(item.critical),
      correctOptionId: correctOpt.optionId,
      correctText: correctOpt.text,
      explanation: item.explanation,
      prompt: item.prompt,
    });

    return {
      order: idx + 1,
      questionId: item.id,
      axis: item.axis,
      critical: Boolean(item.critical),
      prompt: item.prompt,
      options: shuffledOpts.map((o) => ({
        optionId: o.optionId,
        label: o.label,
        text: o.text,
      })),
    };
  });

  activeExamSessions.set(sessionId, {
    sessionId,
    userId: String(userId),
    professionCategory: track.code,
    passThreshold: track.passThreshold,
    issuedAt,
    expiresAt,
    answerKey,
    submitted: false,
  });

  // Dọn phiên cũ quá hạn để tránh rò bộ nhớ
  if (activeExamSessions.size > 500) {
    const nowMs = Date.now();
    for (const [k, v] of activeExamSessions.entries()) {
      if (v.expiresAt.getTime() < nowMs || v.submitted) {
        activeExamSessions.delete(k);
      }
    }
  }

  return {
    sessionId,
    professionCategory: track.code,
    trackTitle: track.title,
    passThreshold: track.passThreshold,
    totalQuestions: clientQuestions.length,
    timeLimitMinutes: 20,
    expiresAt: expiresAt.toISOString(),
    questions: clientQuestions,
  };
}

function gradeExamSession(userId, sessionId, answers = []) {
  const session = activeExamSessions.get(sessionId);
  if (!session) {
    const err = new Error('Phiên thi không tồn tại hoặc đã hết hạn. Vui lòng tạo đề thi mới.');
    err.statusCode = 404;
    throw err;
  }
  if (String(session.userId) !== String(userId)) {
    const err = new Error('Phiên thi không thuộc về tài khoản hiện tại.');
    err.statusCode = 403;
    throw err;
  }
  if (session.submitted) {
    const err = new Error('Phiên thi này đã được nộp bài và chấm điểm.');
    err.statusCode = 409;
    throw err;
  }
  if (Date.now() > session.expiresAt.getTime()) {
    activeExamSessions.delete(sessionId);
    const err = new Error('Phiên thi đã quá thời gian 20 phút. Vui lòng bắt đầu lượt thi mới.');
    err.statusCode = 400;
    throw err;
  }

  const answerMap = new Map();
  for (const ans of Array.isArray(answers) ? answers : []) {
    if (ans && ans.questionId) {
      answerMap.set(String(ans.questionId), String(ans.selectedOptionId || ''));
    }
  }

  let coreDomainScore = 0;
  let coreDomainTotal = 0;
  let legalSafetyScore = 0;
  let legalSafetyTotal = 0;
  let antiFraudScore = 0;
  let antiFraudTotal = 0;
  let criticalWrongCount = 0;
  const wrongExplanations = [];

  for (const [qId, meta] of session.answerKey.entries()) {
    const selected = answerMap.get(qId) || '';
    const isCorrect = selected === meta.correctOptionId;

    if (meta.axis === 'CORE_DOMAIN') {
      coreDomainTotal += 1;
      if (isCorrect) coreDomainScore += 1;
    } else if (meta.axis === 'LEGAL_SAFETY') {
      legalSafetyTotal += 1;
      if (isCorrect) legalSafetyScore += 1;
    } else if (meta.axis === 'ANTI_FRAUD') {
      antiFraudTotal += 1;
      if (isCorrect) antiFraudScore += 1;
    }

    if (!isCorrect) {
      if (meta.critical) criticalWrongCount += 1;
      wrongExplanations.push({
        questionId: qId,
        axis: meta.axis,
        critical: meta.critical,
        prompt: meta.prompt,
        correctAnswer: meta.correctText,
        explanation: meta.explanation,
      });
    }
  }

  const totalScore = coreDomainScore + legalSafetyScore + antiFraudScore;
  const totalQuestions = session.answerKey.size;
  // Dual Gate: Phải đạt ngưỡng tổng điểm ngạch VÀ không sai quá 1 câu An toàn / Chống bẫy tử thần
  const criticalSafetyPassed = criticalWrongCount <= 1;
  const isPassed = totalScore >= session.passThreshold && criticalSafetyPassed;

  session.submitted = true;
  activeExamSessions.delete(sessionId);

  return {
    sessionId,
    professionCategory: session.professionCategory,
    coreDomainScore,
    coreDomainTotal,
    legalSafetyScore,
    legalSafetyTotal,
    antiFraudScore,
    antiFraudTotal,
    totalScore,
    totalQuestions,
    passThreshold: session.passThreshold,
    criticalWrongCount,
    criticalSafetyPassed,
    isPassed,
    wrongExplanations,
    takenAt: new Date(),
  };
}

// Helper dùng nội bộ cho test tự động (lấy đáp án đúng của phiên đang mở)
function _peekSessionAnswerKeyForTest(sessionId) {
  const s = activeExamSessions.get(sessionId);
  if (!s) return null;
  return Array.from(s.answerKey.values());
}

module.exports = {
  HERO_TRACKS,
  HERO_RANKS,
  HERO_BADGES_CATALOG,
  getTrackMeta,
  classifyIncidentDomain,
  evaluateHeroDispatchEligibility,
  createExamSession,
  gradeExamSession,
  ...(process.env.NODE_ENV !== 'production' ? { _peekSessionAnswerKeyForTest } : {}),
};
