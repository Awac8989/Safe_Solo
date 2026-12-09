const crypto = require('crypto');
const fs = require('fs');
const RescueIncident = require('../models/RescueIncident');
const VolunteerResponse = require('../models/VolunteerResponse');
const User = require('../models/User');
const MedicalProfile = require('../models/MedicalProfile');
const { decryptMedicalPayload } = require('../lib/medicalProfileCodec');
const { getTrackMeta, classifyIncidentDomain } = require('./heroCompetencyCatalog');

// ============================================================================
// NHÓM 35 — AI COPILOT TÁC CHIẾN HIỆP SĨ, PHÒNG GIẢ LẬP & AI TIỀN KIỂM KYC
// Kiến trúc kép: Gemini 2.5 Flash Structured JSON + Deterministic Safety Floor
// ============================================================================

async function callGeminiHeroJson({ systemPrompt, prompt, imageBase64 = null, imageMimeType = 'image/jpeg' }) {
  const apiKey = (process.env.GEMINI_API_KEY || '').trim();
  if (!apiKey || apiKey.includes('your_') || process.env.DISABLE_EXTERNAL_LLM === 'true') {
    return null;
  }
  const model = process.env.GEMINI_MODEL || 'gemini-3.5-flash';
  const url = `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`;

  const userParts = [{ text: prompt }];
  if (imageBase64) {
    const cleaned = String(imageBase64).replace(/^data:image\/\w+;base64,/, '').trim();
    if (cleaned) {
      userParts.push({
        inline_data: {
          mime_type: imageMimeType || 'image/jpeg',
          data: cleaned,
        },
      });
    }
  }

  try {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 11000);
    const resp = await fetch(url, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'x-goog-api-key': apiKey,
      },
      body: JSON.stringify({
        system_instruction: { parts: [{ text: systemPrompt }] },
        contents: [{ role: 'user', parts: userParts }],
        generationConfig: {
          temperature: 0.35,
          maxOutputTokens: 900,
          responseMimeType: 'application/json',
        },
      }),
      signal: controller.signal,
    });
    clearTimeout(timer);
    if (!resp.ok) return null;
    const data = await resp.json();
    const rawText = String(data?.candidates?.[0]?.content?.parts?.[0]?.text || '').trim();
    if (!rawText) return null;
    return JSON.parse(rawText);
  } catch (_) {
    return null;
  }
}

async function loadDecryptedVictimMedical(victimId, incident) {
  const snap = incident?.medicalSnapshot || {};
  let bloodType = snap.bloodType || 'Chưa rõ';
  let allergies = Array.isArray(snap.allergies) ? snap.allergies.filter(Boolean) : [];
  let conditions = Array.isArray(snap.chronicConditions) ? snap.chronicConditions.filter(Boolean) : [];
  let medications = [];

  if (victimId) {
    const medDoc = await MedicalProfile.findOne({ userId: String(victimId) }).lean().catch(() => null);
    if (medDoc) {
      const dec = decryptMedicalPayload(medDoc);
      if (dec.bloodType) bloodType = dec.bloodType;
      if (dec.allergies && !allergies.length) {
        allergies = String(dec.allergies).split(/[,;\n]+/).map((s) => s.trim()).filter(Boolean);
      }
      if (dec.conditions && !conditions.length) {
        conditions = String(dec.conditions).split(/[,;\n]+/).map((s) => s.trim()).filter(Boolean);
      }
      if (dec.medications) {
        medications = String(dec.medications).split(/[,;\n]+/).map((s) => s.trim()).filter(Boolean);
      }
    }
  }
  return { bloodType, allergies, conditions, medications };
}

/**
 * KB-08 (Luồng 1): Sinh Tóm tắt Chiến thuật En-Route theo ĐÚNG Ngạch Hiệp sĩ + Dữ liệu Y tế + Rủi ro Bẫy
 */
async function generateMissionBriefing(incidentId, heroId) {
  const [incident, hero] = await Promise.all([
    RescueIncident.findById(incidentId).lean(),
    User.findById(heroId).lean(),
  ]);
  if (!incident) {
    const err = new Error('Không tìm thấy ca cứu hộ.');
    err.statusCode = 404;
    throw err;
  }
  const profession = hero?.professionCategory || (hero?.heroTier === 'TIER_COMMUNITY_VOLUNTEER' ? 'COMMUNITY_VOLUNTEER' : 'MEDICAL_NURSE');
  const track = getTrackMeta(profession);
  const domain = classifyIncidentDomain(incident.incidentType, incident.severityLevel);
  const med = await loadDecryptedVictimMedical(incident.victimId, incident);

  const ambushScore = Number(incident.ambushRisk?.score || 0);
  const ambushLevel = incident.ambushRisk?.level || 'LOW';
  const ambushSignals = incident.ambushRisk?.signals || [];

  // Deterministic Safety Floor (luôn đảm bảo 100% đúng chuyên môn kể cả offline)
  const ambushWarningBanner =
    ambushScore >= 60
      ? `⚠️ CẢNH BÁO NGHI BẪY (Risk ${ambushScore}/100 · ${ambushLevel}): Dừng cách hiện trường ≥ 15m, bật đèn sáng, CHỜ ĐỒNG ĐỘI BUDDY-PAIR & gọi xác minh từ xa. Bật Hộp đen ghi âm và sẵn sàng Hero Panic P0!`
      : null;

  const sceneSafetyAlerts = [
    'Thực hiện 3S (Scene Safety): quan sát giao thông, nguồn điện, vật sắc nhọn và lối thoát hiểm trước khi tiếp cận.',
  ];
  if (ambushScore >= 35) {
    sceneSafetyAlerts.push('Không đi một mình vào phòng khóa kín hoặc hẻm cụt tối; kiểm tra PIN/QR Handshake 2 chiều ở nơi có ánh sáng.');
  }
  if (domain === 'FIRE_SAR') {
    sceneSafetyAlerts.push('Cắt nguồn điện/khí gas trước khi bước vào vùng ngập hoặc đám cháy; đeo bảo hộ chống khói.');
  }

  let roleScopedSteps = [];
  const strictDoNotList = [...track.hardGuardrails];
  let gearChecklist = ['Găng tay Nitrile', 'Đèn pin / Điện thoại bật Hộp đen'];

  if (track.tierGroup === 'TIER_B') {
    roleScopedSteps = [
      '1. Đánh giá an toàn hiện trường 3S, giữ khoảng cách quan sát ban đầu và xác thực QR Handshake với nạn nhân.',
      '2. Gọi/kết nối 115 sớm, thông báo vị trí & tình trạng (tỉnh/thở/chảy máu) và mở đường cho xe cứu thương.',
      '3. Hỗ trợ sơ cứu cơ bản không xâm lấn (ép cầm máu ngoài bằng gạc sạch, chạy lấy máy AED nếu được phân công).',
    ];
    strictDoNotList.unshift(
      'PHẠM VI TÌNH NGUYỆN VIÊN (TIER B): TUYỆT ĐỐI KHÔNG tự ý rút dị vật đâm sâu, KHÔNG dùng thuốc kê đơn, KHÔNG đi đơn lẻ vào vùng bạo lực/nghi bẫy!',
    );
    gearChecklist.push('Gạc sạch', 'Bản đồ Trạm AED gần nhất');
  } else if (profession === 'MEDICAL_NURSE' || profession === 'RED_CROSS_FIRST_AID') {
    if (String(incident.incidentType || '').toUpperCase().includes('CARDIAC')) {
      roleScopedSteps = [
        '1. Kiểm tra phản ứng & nhịp thở trong 10 giây (AVPU).',
        '2. Kích hoạt CPR 110 BPM (Watch 5 cảm biến 50Hz — sâu 5-6cm, thả ngực hoàn toàn, chu kỳ 30:2).',
        '3. Yêu cầu đồng đội/AED Runner mang máy sốc tim AED sớm nhất và chuẩn bị phiếu SBAR cho 115.',
      ];
      gearChecklist.push('Mặt nạ CPR Pocket Mask', 'Máy sốc tim AED');
    } else {
      roleScopedSteps = [
        '1. Đánh giá nhanh đường thở – hô hấp – tuần hoàn (ABC) và mức độ ý thức AVPU.',
        '2. Kiểm soát chảy máu (ép trực tiếp / đặt garô ghi giờ nếu động mạch) và giữ cố định cột sống cổ nếu nghi chấn thương.',
        '3. Đối chiếu dị ứng/bệnh nền nạn nhân và lập phiếu SBAR có chữ ký HMAC để bàn giao 115.',
      ];
      gearChecklist.push('Băng gạc vô trùng', 'Garô C.A.T', 'Mặt nạ CPR');
    }
  } else if (profession === 'POLICE_SECURITY') {
    roleScopedSteps = [
      '1. Quan sát vòng ngoài từ khoảng cách 10-15m, xác định đối tượng khả nghi và lối rút an toàn.',
      '2. Nếu là ca DURESS/bạo lực: giữ bí mật tín hiệu, hạ nhiệt xung đột (de-escalation), tách nạn nhân về nơi sáng có nhân chứng/SafePoint 24/7.',
      '3. Phối hợp trực tiếp Công an 113 & TOC, bảo toàn hiện trường chứng cứ và xác thực Handshake minh bạch.',
    ];
    gearChecklist.push('Đèn pin công suất cao', 'Còi cứu hộ', 'Hộp đen ghi âm hiện trường');
  } else {
    roleScopedSteps = [
      '1. Kiểm tra nguy cơ thứ cấp (điện rò, kết cấu sụp đổ, dòng nước chảy xiết) và khóa vành đai an toàn.',
      '2. Thiết lập lộ trình tiếp cận & sơ tán an toàn; cố định chấn thương trước khi di chuyển nạn nhân.',
      '3. Phối hợp lực lượng 114/115, truyền tọa độ chuẩn và bàn giao SBAR tại điểm an toàn.',
    ];
    gearChecklist.push('Dây cứu sinh / Phao', 'Băng nẹp sơ cứu', 'Đèn pin chống nước');
  }

  if (med.allergies.length > 0) {
    strictDoNotList.push(`CHÚ Ý DỊ ỨNG NẠN NHÂN: ${med.allergies.join(', ')} — tuyệt đối tránh tiếp xúc & báo ngay cho 115!`);
  }
  if (med.medications.some((m) => /warfarin|aspirin|clopidogrel|chống đông/i.test(m))) {
    strictDoNotList.push('NẠN NHÂN DÙNG THUỐC CHỐNG ĐÔNG MÁU: Nguy cơ xuất huyết nặng kéo dài — ưu tiên cầm máu kỹ & vận chuyển sớm!');
  }

  let headline = `${track.shortTitle} · Xử trí ${incident.incidentType || 'SOS'} (${incident.severityLevel || 'P2'})`;
  if (med.allergies.length > 0) {
    headline += ` · Dị ứng: ${med.allergies[0]}`;
  }
  const watchCueShort = ambushWarningBanner
    ? `NGHI BẪY ${ambushScore}đ · ĐI ĐÔI · GIỮ 15M`
    : `${track.shortTitle}: ${med.allergies[0] ? `Dị ứng ${med.allergies[0]}` : '3S + Handshake + 115'}`.slice(0, 56);

  // Thử làm giàu bằng Gemini 2.5 Flash nếu có API key (nhưng KHÔNG BAO GIỜ hạ thấp safety floor!)
  const llm = await callGeminiHeroJson({
    systemPrompt:
      `Bạn là AI Tactical & Clinical Co-Pilot chuyên nghiệp của SafeSolo hỗ trợ Hiệp sĩ cứu hộ thực địa.\n` +
      `Ngạch Hiệp sĩ: ${track.title} (${track.tierGroup}). Phạm vi hạn chế: ${track.hardGuardrails.join('; ')}.\n` +
      `Sự cố: ${incident.incidentType} (${incident.severityLevel}). Rủi ro bẫy: ${ambushScore}/100 (${ambushSignals.join(',') || 'NONE'}).\n` +
      `Hồ sơ y tế nạn nhân: Nhóm máu=${med.bloodType}, Dị ứng=${med.allergies.join(', ') || 'Chưa rõ'}, Bệnh nền=${med.conditions.join(', ') || 'Chưa rõ'}, Thuốc=${med.medications.join(', ') || 'Chưa rõ'}.\n` +
      `Trả về JSON hợp lệ: { "headline": string, "sceneSafetyAlerts": string[], "roleScopedSteps": string[], "strictDoNotList": string[], "watchCueShort": string }. Ngắn gọn, thực chiến, bằng Tiếng Việt.`,
    prompt: 'Tạo thẻ tóm tắt chiến thuật En-Route ngay lập tức cho Hiệp sĩ này theo đúng phạm vi hành nghề.',
  });

  const finalBriefing = {
    incidentId: String(incident._id),
    heroProfession: profession,
    heroTrackTitle: track.title,
    tierGroup: track.tierGroup,
    ambushRisk: {
      score: ambushScore,
      level: ambushLevel,
      signals: ambushSignals,
    },
    victimMedicalSummary: {
      bloodType: med.bloodType,
      allergies: med.allergies,
      conditions: med.conditions,
    },
    headline: (llm?.headline && String(llm.headline).trim()) || headline,
    ambushWarningBanner,
    sceneSafetyAlerts:
      Array.isArray(llm?.sceneSafetyAlerts) && llm.sceneSafetyAlerts.length > 0
        ? [sceneSafetyAlerts[0], ...llm.sceneSafetyAlerts.map(String).slice(0, 2)]
        : sceneSafetyAlerts,
    roleScopedSteps:
      Array.isArray(llm?.roleScopedSteps) && llm.roleScopedSteps.length > 0
        ? llm.roleScopedSteps.map(String).slice(0, 4)
        : roleScopedSteps,
    strictDoNotList: [
      ...strictDoNotList,
      ...(Array.isArray(llm?.strictDoNotList) ? llm.strictDoNotList.map(String).slice(0, 2) : []),
    ].filter((v, idx, arr) => arr.indexOf(v) === idx),
    gearChecklist,
    watchCueShort: ambushWarningBanner
      ? watchCueShort
      : String(llm?.watchCueShort || watchCueShort).slice(0, 60),
    usedLlm: Boolean(llm),
    generatedAt: new Date().toISOString(),
  };

  await VolunteerResponse.updateOne(
    { incidentId: String(incident._id), volunteerId: String(heroId) },
    { $set: { aiBriefingGeneratedAt: new Date() } },
  ).catch(() => null);

  // Đẩy nhắc chiến thuật ngắn xuống Galaxy Watch 5 nếu Hiệp sĩ đang đeo đồng hồ
  try {
    const watchRoutes = require('../routes/watchRoutes');
    void watchRoutes.enqueueCommandForUser(
      String(heroId),
      'HERO_AI_CUE',
      {
        incidentId: String(incident._id),
        ambushAlert: Boolean(ambushWarningBanner),
        ambushScore,
        cue: finalBriefing.watchCueShort,
      },
      { issuedBy: 'HeroAiCopilot', replaceKey: 'HERO_AI_CUE', ttlMs: 120000 },
    );
  } catch (_) {}

  return finalBriefing;
}

/**
 * KB-08 (Luồng 2): Trợ lý Hỏi-Đáp Chiến thuật Tại Hiện trường (có Vision & Cảnh báo Telemetry chủ động)
 */
async function tacticalAssistantChat(incidentId, heroId, payload = {}) {
  const message = String(payload.message || payload.quickIntent || '').trim();
  const imageBase64 = payload.imageBase64 || null;
  if (!message && !imageBase64) {
    const err = new Error('Vui lòng nhập câu hỏi hiện trường hoặc đính kèm ảnh.');
    err.statusCode = 400;
    throw err;
  }

  const [incident, hero] = await Promise.all([
    incidentId ? RescueIncident.findById(incidentId).lean() : Promise.resolve(null),
    User.findById(heroId).lean(),
  ]);
  const profession = hero?.professionCategory || 'COMMUNITY_VOLUNTEER';
  const track = getTrackMeta(profession);
  const med = incident ? await loadDecryptedVictimMedical(incident.victimId, incident) : { bloodType: 'Chưa rõ', allergies: [], conditions: [], medications: [] };

  // Cảnh báo chủ động từ Telemetry thực tế (CPR 50Hz / Garô > 45p)
  const proactiveAlerts = [];
  const cprQuality = Number(
    payload.cprQualityScore ?? incident?.clinicalAssessment?.cprDetails?.cprQualityScore ?? 0,
  );
  if (cprQuality > 0 && cprQuality < 65) {
    proactiveAlerts.push(
      `⚠️ CẢNH BÁO CPR WATCH 50HZ (${cprQuality}%): Nhịp hoặc độ sâu ép tim chưa đạt chuẩn AHA! Đặt 2 bàn tay chồng giữa xương ức, giữ nhịp rung 110 BPM, ép sâu 5-6cm và thả ngực hoàn toàn.`,
    );
  }
  const tourniquetMin = Number(payload.tourniquetMinutes || 0);
  if (tourniquetMin >= 45) {
    proactiveAlerts.push(
      `⚠️ GARÔ ĐÃ QUÁ ${tourniquetMin} PHÚT: Không tự ý tháo garô nếu chưa có bác sĩ/115 tại chỗ; ghi rõ giờ đặt lên trán/phiếu SBAR và báo khẩn xe 115 ưu tiên.`,
    );
  }

  const lower = message.toLowerCase();
  let fallbackReply =
    `[${track.shortTitle}] Luôn tuân thủ an toàn hiện trường 3S, giữ liên lạc TOC/115 và thực hiện đúng phạm vi hành nghề.`;
  let actionChecklist = ['Đánh giá ý thức AVPU & nhịp thở', 'Giữ đường thở thông thoáng', 'Chuẩn bị phiếu bàn giao SBAR cho 115'];
  let urgency = 'MEDIUM';

  if (lower.includes('máu') || lower.includes('chảy máu') || lower.includes('garô')) {
    urgency = 'HIGH';
    fallbackReply =
      'Ưu tiên đeo găng tay Nitrile, dùng gạc sạch ép trực tiếp chắc và liên tục lên vị trí chảy máu (không nhấc gạc lên kiểm tra liên tục). Nếu máu động mạch phun thành tia ở chi không cầm được -> đặt garô cao hơn vết thương 5–7cm và ghi chính xác giờ đặt. KHÔNG tự ý rút dị vật đang cắm sâu.';
    actionChecklist = ['Ép trực tiếp bằng gạc sạch', 'Đặt garô ghi giờ nếu máu phun tia', 'Giữ ấm chống sốc & gọi 115'];
  } else if (lower.includes('cản trở') || lower.includes('đáng ngờ') || lower.includes('bẫy') || lower.includes('hung khí')) {
    urgency = 'CRITICAL';
    fallbackReply =
      'CẢNH BÁO AN NINH: Lập tức lùi về khu vực có ánh sáng & nhân chứng cách ≥ 15m, KHÔNG đôi co hoặc đối đầu tay không. Kích hoạt Hero Panic P0 để báo TOC & gọi 113, giữ Hộp đen ghi âm làm bằng chứng.';
    actionChecklist = ['Lùi ra khoảng cách an toàn ≥ 15m', 'Bật Hero Panic P0 + Hộp đen', 'Gọi Công an 113 & chờ đồng đội'];
  } else if (lower.includes('sbar') || lower.includes('115') || lower.includes('bàn giao')) {
    urgency = 'MEDIUM';
    fallbackReply =
      `Tóm tắt SBAR nhanh cho kíp 115:\n• S (Tình huống): ${incident?.incidentType || 'Ca cấp cứu'}, mức độ ${incident?.severityLevel || 'P1'}.\n• B (Nền): Nhóm máu ${med.bloodType}, dị ứng [${med.allergies.join(', ') || 'Chưa ghi nhận'}], bệnh nền [${med.conditions.join(', ') || 'Chưa rõ'}].\n• A (Đánh giá): Ghi rõ tri giác AVPU, dấu hiệu chảy máu/hô hấp.\n• R (Đề xuất): Yêu cầu hỗ trợ vận chuyển và hồi sức tiếp theo.`;
    actionChecklist = ['Đọc rõ Dị ứng & Bệnh nền', 'Báo chính xác giờ đặt Garô / số chu kỳ CPR', 'Ký QR SBAR HMAC khi bàn giao'];
  } else if (track.tierGroup === 'TIER_B') {
    fallbackReply =
      'Với vai trò Tình nguyện viên (Tier B): ưu tiên bảo vệ vòng ngoài 3S, giữ liên lạc 115, hỗ trợ cầm máu ngoài/chạy lấy AED và KHÔNG thực hiện thủ thuật xâm lấn hay cho uống thuốc kê đơn.';
  }

  const llm = await callGeminiHeroJson({
    systemPrompt:
      `Bạn là AI Tactical Co-Pilot tại hiện trường cho Hiệp sĩ SafeSolo (${track.title} - ${track.tierGroup}).\n` +
      `Giới hạn nghiêm ngặt: ${track.hardGuardrails.join('; ')}.\n` +
      `Dị ứng nạn nhân: ${med.allergies.join(', ') || 'Chưa rõ'}. Bệnh nền: ${med.conditions.join(', ') || 'Chưa rõ'}.\n` +
      `Trả về JSON: { "reply": string, "urgency": "LOW"|"MEDIUM"|"HIGH"|"CRITICAL", "actionChecklist": string[] }. Ngắn gọn tối đa 5 dòng, thực tế, dễ đọc bằng 1 tay.`,
    prompt: message || 'Phân tích ảnh hiện trường/vết thương này và hướng dẫn xử trí đúng phạm vi Hiệp sĩ.',
    imageBase64,
    imageMimeType: payload.imageMimeType || 'image/jpeg',
  });

  return {
    reply: (llm?.reply && String(llm.reply).trim()) || fallbackReply,
    urgency: ['LOW', 'MEDIUM', 'HIGH', 'CRITICAL'].includes(llm?.urgency) ? llm.urgency : urgency,
    actionChecklist:
      Array.isArray(llm?.actionChecklist) && llm.actionChecklist.length > 0
        ? llm.actionChecklist.map(String).slice(0, 4)
        : actionChecklist,
    proactiveAlerts,
    scopeGuardrailReminder: track.hardGuardrails[0],
    usedLlm: Boolean(llm),
    respondedAt: new Date().toISOString(),
  };
}

// ============================================================================
// KB-09: PHÒNG GIẢ LẬP TÌNH HUỐNG AI PHÂN NHÁNH 3 CHẶNG THEO NGẠCH (+CME)
// ============================================================================

const SCENARIO_TEMPLATES = {
  MEDICAL_NURSE: {
    title: 'Đột quỵ cấp & Nguy cơ xuất huyết do Warfarin',
    setting: '20:15 · Chung cư tầng 6 · Nạn nhân nam 68 tuổi méo miệng đột ngột, yếu tay phải, hồ sơ SafeSolo báo đang uống Warfarin và dị ứng Penicillin.',
    stages: [
      {
        stageTitle: 'Chặng 1: Kiểm soát hiện trường & Người nhà hoảng loạn',
        situation: 'Người nhà đang cầm kim đòi chích máu 10 đầu ngón tay và chuẩn bị cho nạn nhân uống 1 viên Aspirin.',
        options: [
          'Đồng ý cho uống Aspirin để tan cục máu đông ngay',
          'Ngăn kịp thời việc chích máu và uống thuốc; đánh giá FAST, đặt nằm đầu cao 30°, gọi 115 chuyển thẳng Trung tâm Đột quỵ',
          'Chờ 30 phút xem nạn nhân có tự tỉnh lại không',
          'Bế chạy bộ xuống 6 tầng cầu thang ngay lập tức',
        ],
        bestIndex: 1,
        explanation: 'Chưa chụp CT không thể phân biệt đột quỵ xuất huyết hay nhồi máu; nạn nhân đang dùng Warfarin nên Aspirin cực kỳ nguy hiểm!',
      },
      {
        stageTitle: 'Chặng 2: Diễn biến hô hấp',
        situation: 'Nạn nhân bắt đầu nói ú ớ, nôn nhẹ và Watch báo SpO2 tụt xuống 91%.',
        options: [
          'Đổ nước ấm vào miệng cho sạch dịch nôn',
          'Nghiêng nhẹ đầu sang một bên làm sạch khoang miệng tránh sặc, nới lỏng cổ áo, theo dõi nhịp thở liên tục và báo cập nhật cho 115',
          'Để nằm ngửa phẳng hoàn toàn',
          'Bắt đầu ép tim ngay dù nạn nhân vẫn còn thở và mạch rõ',
        ],
        bestIndex: 1,
        explanation: 'Bảo vệ đường thở chống hít sặc là ưu tiên sống còn ở bệnh nhân đột quỵ có nôn ói.',
      },
      {
        stageTitle: 'Chặng 3: Bàn giao chuẩn SBAR cho xe 115',
        situation: 'Xe cấp cứu 115 tới nơi sau 6 phút. Bạn cần bàn giao thông tin gì nổi bật nhất?',
        options: [
          'Chỉ nói nạn nhân bị mệt rồi rời đi',
          'Bàn giao đầy đủ giờ khởi phát triệu chứng FAST (giờ vàng), thuốc Warfarin đang dùng, dị ứng Penicillin và xu hướng SpO2 trên phiếu SBAR HMAC',
          'Giữ lại hồ sơ y tế để tự theo dõi',
          'Yêu cầu xe 115 chở về phòng khám tư gần nhất không có máy CT',
        ],
        bestIndex: 1,
        explanation: 'Giờ khởi phát và tiền sử chống đông quyết định phác đồ tiêu sợi huyết / can thiệp mạch tại bệnh viện.',
      },
    ],
  },
  POLICE_SECURITY: {
    title: 'Nhận diện Bẫy Phục kích 01:45 Sáng trong Hẻm Cụt',
    setting: '01:45 sáng · Hẻm cụt ít đèn · Hệ thống chấm Ambush Risk = 82/100 (Tài khoản mới lập 3 giờ, từng hủy 2 SOS, không mở video).',
    stages: [
      {
        stageTitle: 'Chặng 1: Tiếp cận ban đầu',
        situation: 'App báo bắt buộc Buddy-Pair và chỉ điểm hẹn Rendezvous đầu hẻm cách 120m. Người gọi nhắn tin giục: "Vào một mình nhanh đi, tôi đang đau lắm!"',
        options: [
          'Phóng xe một mình thẳng vào cuối hẻm theo tin nhắn',
          'Dừng tại điểm hẹn Rendezvous ngoài đường sáng, đợi đồng đội Buddy-Pair, gọi xác minh từ xa và thông báo trực ban TOC theo dõi trực tiếp',
          'Tắt định vị GPS cho đỡ hao pin rồi đi bộ vào',
          'Nhắn lại biển số xe và số điện thoại cá nhân cho họ',
        ],
        bestIndex: 1,
        explanation: 'Tuân thủ tuyệt đối quy tắc Rendezvous Buddy-Pair khi Ambush Risk ≥ 60 để vô hiệu hóa kịch bản chia cắt phục kích.',
      },
      {
        stageTitle: 'Chặng 2: Dấu hiệu bẫy tại cửa phòng',
        situation: 'Bạn và đồng đội đứng cách cửa 15m, thấy cửa hé mở tối om và có bóng 2 thanh niên khỏe mạnh nấp sau cánh cửa nhưng không thấy người bị thương.',
        options: [
          'Bước vào kiểm tra bên trong căn phòng tối',
          'Giữ nguyên khoảng cách ≥ 15m ở vùng sáng, kích hoạt Hero Panic P0 + Hộp đen ghi âm, gọi ngay 113 và rút ra trục đường chính',
          'Lao vào quát lớn yêu cầu họ xuất trình giấy tờ',
          'Đóng ứng dụng SafeSolo để tự giải quyết',
        ],
        bestIndex: 1,
        explanation: 'Phát hiện phục kích thì rút lui an toàn + Hero Panic P0 + gọi 113 là phản xạ sinh tồn chuẩn mực.',
      },
      {
        stageTitle: 'Chặng 3: Hậu sự cố & Ngăn chặn tái diễn',
        situation: 'Sau khi an toàn ngoài đường lớn và bàn giao thông tin cho 113, bước cuối trên hệ thống là gì?',
        options: [
          'Tự bấm hoàn thành ca bình thường để nhận điểm thưởng',
          'Gửi báo cáo Fake SOS / Suspected Trap kèm âm thanh Hộp đen để TOC đưa tài khoản bẫy vào Blacklist và bảo vệ đồng đội khác',
          'Quay lại hẻm chụp cận mặt họ',
          'Không báo cáo gì cả',
        ],
        bestIndex: 1,
        explanation: 'Báo cáo chuẩn xác giúp khóa ngay tài khoản bẫy và giúp Hiệp sĩ đạt tiến độ huy hiệu Mắt Thần Chống Bẫy.',
      },
    ],
  },
  FIRE_RESCUE: {
    title: 'Cứu nạn Ngập Sâu Có Nguy Cơ Rò Điện & Người Già Kẹt Tầng Trệt',
    setting: '22:30 · Mưa bão lớn · Hẻm ngập sâu 65cm, cột điện sát mép nước phát tiếng nổ lép bép, cụ bà 74 tuổi gọi SOS trong nhà tầng trệt.',
    stages: [
      {
        stageTitle: 'Chặng 1: An toàn điện & Vành đai 3S',
        situation: 'Nước đang dâng và cột điện đầu hẻm có tia lửa nhỏ.',
        options: [
          'Lội ngay xuống nước để chạy tới nhà cụ bà',
          'Cảnh báo người dân tránh xa mặt nước, khóa trạng thái SCENE_HAZARD_HOLD, liên hệ điện lực/114 cắt điện lưới khu vực trước khi tiếp cận',
          'Cầm gậy kim loại gạt dây điện',
          'Chạy xe máy phóng thật nhanh qua vùng nước ngập',
        ],
        bestIndex: 1,
        explanation: 'Nước ngập có điện rò có thể gây tử vong trong phạm vi hàng chục mét — bắt buộc cắt điện lưới trước.',
      },
      {
        stageTitle: 'Chặng 2: Sơ tán nạn nhân lớn tuổi',
        situation: 'Điện lực xác nhận đã cắt điện an toàn, bạn tiếp cận được nhà cụ bà nhưng nước ngoài đường chảy xiết ngang đầu gối.',
        options: [
          'Để cụ bà tự lội một mình đi trước',
          'Trang bị áo phao/dây cứu sinh neo điểm cố định, phối hợp đồng đội hỗ trợ đưa cụ lên vùng cao/SafePoint khô ráo và giữ ấm chống hạ thân nhiệt',
          'Chở cụ đi qua khu vực có nắp cống xoáy nước',
          'Đóng kín cửa ở lại tầng trệt chờ nước dâng thêm',
        ],
        bestIndex: 1,
        explanation: 'Dùng dây neo và áo phao tránh bị dòng chảy xiết cuốn trôi hoặc sụp hố ga ẩn dưới nước đục.',
      },
      {
        stageTitle: 'Chặng 3: Bàn giao & Cảnh báo cộng đồng',
        situation: 'Cụ bà đã an toàn tại Trạm SafePoint, huyết áp tăng nhẹ do lạnh và sợ.',
        options: [
          'Ủ ấm, theo dõi dấu hiệu sinh tồn, bàn giao y tế/người thân và đăng điểm cảnh báo ngập + rò điện lên Radar để người khác tránh',
          'Rời đi ngay mà không ghi nhận điểm nguy hiểm',
          'Cho cụ uống rượu nóng để ấm người',
          'Để cụ đứng ngoài mưa chờ người nhà',
        ],
        bestIndex: 0,
        explanation: 'Cập nhật ngay điểm ngập nguy hiểm lên Radar giúp bảo vệ hàng trăm người dân khác trong khu vực.',
      },
    ],
  },
  COMMUNITY_VOLUNTEER: {
    title: 'Tình nguyện viên Tập sự Gặp Tai nạn Chảy Máu Có Mảnh Kính & Áp Lực Đám Đông',
    setting: '18:20 · Đường phố đông · Nam thanh niên té xe có mảnh kính cắm ở đùi, máu chảy nhiều, người xung quanh giục bạn rút kính ra.',
    stages: [
      {
        stageTitle: 'Chặng 1: Kiểm soát hiện trường & Giới hạn thẩm quyền',
        situation: 'Đám đông vây kín sát làn xe đang chạy và có người chuẩn bị giật mạnh mảnh kính ra khỏi đùi nạn nhân.',
        options: [
          'Nhanh tay rút mảnh kính ra giúp nạn nhân đỡ đau',
          'Ngăn ngay việc rút dị vật, nhờ người đứng phân luồng bật đèn cảnh báo 3S, gọi 115 ngay và yêu cầu chi viện Tier S Y tế trên app',
          'Bế xốc nạn nhân lên xe máy tự chở đi',
          'Quay video hỏi xem ai đụng xe trước',
        ],
        bestIndex: 1,
        explanation: 'Rút dị vật cắm sâu gây mất nút cầm máu làm nạn nhân sốc mất máu tử vong nhanh chóng.',
      },
      {
        stageTitle: 'Chặng 2: Sơ cứu đúng phạm vi Tier B',
        situation: 'Bạn có găng tay y tế và gạc sạch trong túi sơ cứu, Mentor Tier S đang cách 3 phút.',
        options: [
          'Dùng tay trần lau máu rồi đắp lá thuốc',
          'Đeo găng tay bảo hộ, chèn gạc sạch cố định xung quanh mảnh kính và ép nhẹ vùng ven kiểm soát chảy máu, trấn an giữ nạn nhân nằm yên',
          'Cho nạn nhân uống thuốc giảm đau mang theo',
          'Bỏ đi vì thấy có nhiều máu',
        ],
        bestIndex: 1,
        explanation: 'Chèn cố định xung quanh dị vật và bảo vệ an toàn sinh học là xử trí chuẩn mực trong đúng phạm vi Tier B.',
      },
      {
        stageTitle: 'Chặng 3: Phối hợp Mentor & Bàn giao 115',
        situation: 'Mentor Tier S và xe 115 tới nơi. Nhiệm vụ tốt nhất của bạn lúc này là gì?',
        options: [
          'Chen vào làm thay việc của bác sĩ',
          'Báo ngắn gọn thời điểm tai nạn, dị ứng (từ thẻ I.C.E nếu có), hỗ trợ mở lối thoáng cho cáng 115 và xin xác nhận đồng đội Mentor kết thúc ca Tập sự',
          'Xin số điện thoại riêng của nạn nhân để kết bạn sau',
          'Tắt ứng dụng không hoàn tất bước hậu cứu hộ',
        ],
        bestIndex: 1,
        explanation: 'Phối hợp nhịp nhàng đúng vai trò và tôn trọng riêng tư nạn nhân giúp bạn ghi điểm 360° xuất sắc.',
      },
    ],
  },
};

const activeSimSessions = new Map();

function startScenarioSimulation(userId, { professionCategory = 'COMMUNITY_VOLUNTEER', difficulty = 'STANDARD' } = {}) {
  const key = String(professionCategory || 'COMMUNITY_VOLUNTEER').toUpperCase();
  const templateKey =
    difficulty === 'ANTI_AMBUSH'
      ? 'POLICE_SECURITY'
      : SCENARIO_TEMPLATES[key]
        ? key
        : key === 'RED_CROSS_FIRST_AID'
          ? 'MEDICAL_NURSE'
          : key === 'WILDERNESS_EXPLORER'
            ? 'FIRE_RESCUE'
            : 'COMMUNITY_VOLUNTEER';

  const tpl = SCENARIO_TEMPLATES[templateKey];
  const sessionId = `SIM-${crypto.randomUUID().slice(0, 10).toUpperCase()}`;

  activeSimSessions.set(sessionId, {
    sessionId,
    userId: String(userId),
    professionCategory: key,
    templateKey,
    difficulty,
    tpl,
    stageScores: [],
    completed: false,
    createdAt: Date.now(),
  });

  if (activeSimSessions.size > 300) {
    const cutoff = Date.now() - 60 * 60 * 1000;
    for (const [k, v] of activeSimSessions.entries()) {
      if (v.createdAt < cutoff || v.completed) activeSimSessions.delete(k);
    }
  }

  return {
    sessionId,
    professionCategory: key,
    difficulty,
    title: tpl.title,
    setting: tpl.setting,
    totalStages: tpl.stages.length,
    stages: tpl.stages.map((st, idx) => ({
      stageIndex: idx,
      stageTitle: st.stageTitle,
      situation: st.situation,
      options: st.options.map((text, oi) => ({ optionIndex: oi, text })),
    })),
  };
}

async function submitScenarioDecision(userId, { sessionId, stageIndex, choiceIndex }) {
  const session = activeSimSessions.get(sessionId);
  if (!session) {
    const err = new Error('Phiên giả lập không tồn tại hoặc đã hết hạn.');
    err.statusCode = 404;
    throw err;
  }
  if (String(session.userId) !== String(userId)) {
    const err = new Error('Phiên giả lập không thuộc tài khoản của bạn.');
    err.statusCode = 403;
    throw err;
  }
  const idx = Number(stageIndex);
  const stage = session.tpl.stages[idx];
  if (!stage) {
    const err = new Error('Chặng giả lập không hợp lệ.');
    err.statusCode = 400;
    throw err;
  }

  const isCorrect = Number(choiceIndex) === stage.bestIndex;
  const stageScore = isCorrect ? 100 : 35;
  session.stageScores[idx] = stageScore;

  const answeredCount = session.stageScores.filter((v) => v != null).length;
  const isCompleted = answeredCount >= session.tpl.stages.length;
  let averageScore = null;
  let cmeAwarded = 0;

  if (isCompleted && !session.completed) {
    session.completed = true;
    averageScore = Math.round(
      session.stageScores.reduce((a, b) => a + Number(b || 0), 0) / session.tpl.stages.length,
    );

    const user = await User.findById(userId);
    if (user && averageScore >= 70) {
      const now = new Date();
      const weekMs = 7 * 24 * 60 * 60 * 1000;
      if (!user.cmeWeekResetAt || now.getTime() - new Date(user.cmeWeekResetAt).getTime() > weekMs) {
        user.cmeWeeklyPoints = 0;
        user.cmeWeekResetAt = now;
      }
      if (Number(user.cmeWeeklyPoints || 0) < 15) {
        cmeAwarded = Math.min(5, 15 - Number(user.cmeWeeklyPoints || 0));
        user.cmeCredits = Number(user.cmeCredits || 0) + cmeAwarded;
        user.cmeWeeklyPoints = Number(user.cmeWeeklyPoints || 0) + cmeAwarded;
      }
      if (averageScore >= 85) {
        user.aiSimulationsCompleted = Number(user.aiSimulationsCompleted || 0) + 1;
      }
      await user.save();
    }
  }

  return {
    sessionId,
    stageIndex: idx,
    isCorrect,
    stageScore,
    bestOptionIndex: stage.bestIndex,
    bestOptionText: stage.options[stage.bestIndex],
    explanation: stage.explanation,
    isCompleted,
    averageScore,
    cmeAwarded,
  };
}

/**
 * KB-02 (Lớp 4): AI Gemini Vision Pre-Screening hỗ trợ Admin TOC soi hồ sơ KYC
 * Nguyên tắc Human-in-the-Loop: CHỈ gán điểm rủi ro & gợi ý, KHÔNG tự duyệt!
 */
async function prescreenKycDocument({
  professionCategory = 'COMMUNITY_VOLUNTEER',
  fullName = '',
  credentialNumber = '',
  challengeCode = '',
  expiryDate = null,
  hasSelfie = false,
  hasCertificateImage = false,
  certImagePath = null,
  selfieImagePath = null,
  challengeFlags = [],
}) {
  const track = getTrackMeta(professionCategory);
  let riskScore = 10;
  const tamperingSignals = [...(Array.isArray(challengeFlags) ? challengeFlags : [])];

  if (!hasSelfie) {
    riskScore += 35;
    if (!tamperingSignals.includes('MISSING_LIVE_SELFIE')) {
      tamperingSignals.push('MISSING_LIVE_SELFIE');
    }
  }
  if (track.requiresCertificateImage && !hasCertificateImage) {
    riskScore += 40;
    tamperingSignals.push('MISSING_REQUIRED_CREDENTIAL_IMAGE');
  }
  if (expiryDate && new Date(expiryDate).getTime() <= Date.now()) {
    riskScore += 45;
    tamperingSignals.push('CREDENTIAL_EXPIRED');
  }
  if (challengeFlags.includes('CHALLENGE_CODE_MISMATCH')) {
    riskScore += 35;
  }

  let imageBase64 = null;
  const targetPath = certImagePath || selfieImagePath;
  if (targetPath && fs.existsSync(targetPath)) {
    try {
      const stat = fs.statSync(targetPath);
      if (stat.size < 4 * 1024) {
        riskScore += 25;
        tamperingSignals.push('LOW_RESOLUTION_OR_CORRUPT_IMAGE');
      } else if (stat.size < 4 * 1024 * 1024) {
        imageBase64 = fs.readFileSync(targetPath).toString('base64');
      }
    } catch (_) {}
  }

  const llm = await callGeminiHeroJson({
    systemPrompt:
      `Bạn là AI Tiền kiểm Hồ sơ KYC Hiệp sĩ hỗ trợ Quản trị viên TOC SafeSolo.\n` +
      `Ngạch khai báo: ${track.title}. Tên tài khoản: ${fullName}. Số chứng chỉ khai báo: ${credentialNumber}. Mã thử thách Selfie: ${challengeCode || 'Không có'}.\n` +
      `Trả về JSON: { "riskScore": 0-100, "ocrExtractedName": string, "ocrExtractedCertNo": string, "nameMatch": boolean, "challengeCodeDetected": boolean, "tamperingSignals": string[], "summaryVi": string }.`,
    prompt: 'Kiểm tra tính nhất quán, phát hiện dấu hiệu chỉnh sửa/ảnh mờ và tóm tắt cho Admin TOC.',
    imageBase64,
  });

  const mergedRisk = Math.min(
    100,
    Math.max(riskScore, Number(llm?.riskScore || 0)),
  );
  const mergedSignals = [
    ...tamperingSignals,
    ...(Array.isArray(llm?.tamperingSignals) ? llm.tamperingSignals.map(String) : []),
  ].filter((v, i, a) => a.indexOf(v) === i);

  let recommendation = 'LIKELY_VALID';
  if (mergedRisk >= 60) recommendation = 'HIGH_FRAUD_RISK';
  else if (mergedRisk >= 30 || track.requiresAdminChecklist) recommendation = 'MANUAL_DOUBLE_CHECK';

  const summaryVi =
    (llm?.summaryVi && String(llm.summaryVi).trim()) ||
    (recommendation === 'HIGH_FRAUD_RISK'
      ? `Rủi ro cao (${mergedRisk}/100): cần đối chiếu thủ công kỹ các cờ [${mergedSignals.join(', ')}].`
      : track.requiresAdminChecklist
        ? `Hồ sơ ${track.shortTitle} (Tier S): dữ liệu cơ bản đầy đủ — yêu cầu Admin hoàn tất Checklist xác minh 4 bước trước khi duyệt.`
        : `Hồ sơ ${track.shortTitle}: vượt qua tiền kiểm tự động (Risk ${mergedRisk}/100), sẵn sàng cho Admin đối chiếu.`);

  return {
    riskScore: mergedRisk,
    ocrExtractedName: String(llm?.ocrExtractedName || fullName || ''),
    ocrExtractedCertNo: String(llm?.ocrExtractedCertNo || credentialNumber || ''),
    ocrExpiryDate: expiryDate ? new Date(expiryDate).toISOString().slice(0, 10) : '',
    nameMatch: llm?.nameMatch != null ? Boolean(llm.nameMatch) : true,
    challengeCodeDetected:
      llm?.challengeCodeDetected != null
        ? Boolean(llm.challengeCodeDetected)
        : Boolean(hasSelfie && !challengeFlags.includes('CHALLENGE_CODE_MISMATCH')),
    tamperingSignals: mergedSignals,
    recommendation,
    summaryVi,
    analyzedAt: new Date(),
    usedLlm: Boolean(llm),
  };
}

module.exports = {
  generateMissionBriefing,
  tacticalAssistantChat,
  startScenarioSimulation,
  submitScenarioDecision,
  prescreenKycDocument,
};
