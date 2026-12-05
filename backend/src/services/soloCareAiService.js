const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const mongoose = require('mongoose');
const User = require('../models/User');
const MedicalProfile = require('../models/MedicalProfile');
const SafePointAsset = require('../models/SafePointAsset');
const DisasterAlert = require('../models/DisasterAlert');
const SoloCareChatLog = require('../models/SoloCareChatLog');
const { decryptMedicalPayload } = require('../lib/medicalProfileCodec');
const { haversineKm } = require('../lib/utils');
const storageService = require('./storageService');

const WOUND_UPLOAD_DIR = path.join(__dirname, '../../uploads/wounds');
if (!fs.existsSync(WOUND_UPLOAD_DIR)) {
  fs.mkdirSync(WOUND_UPLOAD_DIR, { recursive: true });
}

const VALID_ACTION_TYPES = new Set([
  'CHECK_IN_NOW',
  'OPEN_RINGTONE_SETTINGS',
  'OPEN_SCHEDULE_SETTINGS',
  'SET_GRACE_HOURS',
  'TOGGLE_DARK_MODE',
  'TOGGLE_NIGHT_SHIELD',
  'START_SAFETY_TIMER',
  'START_LIVE_JOURNEY',
  'TRIGGER_FAKE_CALL',
  'OPEN_SAFEPOINTS_MAP',
  'OPEN_CPR_COACH',
  'OPEN_DRUG_SHIELD',
  'OPEN_FIRST_AID',
  'OPEN_MEDICAL_PROFILE',
  'OPEN_SETTINGS',
  'CALL_115',
  'TRIGGER_SOS',
]);

async function saveBase64WoundImage(imageBase64, mimeType = 'image/jpeg') {
  if (!imageBase64 || typeof imageBase64 !== 'string') return null;
  const cleaned = imageBase64.replace(/^data:image\/\w+;base64,/, '').trim();
  if (!cleaned || cleaned.length > 6 * 1024 * 1024) return null;
  const ext = mimeType.includes('png') ? '.png' : '.jpg';
  const filename = `wound-${Date.now()}-${crypto.randomBytes(4).toString('hex')}${ext}`;
  const fullPath = path.join(WOUND_UPLOAD_DIR, filename);
  await fs.promises.writeFile(fullPath, Buffer.from(cleaned, 'base64'));

  if (typeof storageService.isAzureBlobEnabled === 'function' && storageService.isAzureBlobEnabled()) {
    try {
      const blobUrl = await storageService.uploadLocalFileToBlob(fullPath, `wounds/${filename}`, mimeType);
      if (process.env.AZURE_STORAGE_KEEP_LOCAL !== 'true') {
        fs.promises.unlink(fullPath).catch(() => {});
      }
      return blobUrl;
    } catch (_) {
      // Fallback safely to local /uploads/wounds path
    }
  }
  return `/uploads/wounds/${filename}`;
}

/**
 * Nhóm 30: Mở rộng kiểm tra dị ứng & chống chỉ định bệnh nền (đồng bộ luật DrugShieldService)
 */
function checkDrugAndAllergyConflict(text, allergiesText = '', conditionsText = '', medicationsText = '') {
  const lowerQuery = String(text || '').toLowerCase();
  const rawAllergies = String(allergiesText || '').trim();
  const lowerAllergies = rawAllergies.toLowerCase();
  const lowerConds = String(conditionsText || '').toLowerCase();
  const lowerMeds = String(medicationsText || '').toLowerCase();

  // 1. Kiểm tra trực tiếp từng dị nguyên trong hồ sơ
  if (rawAllergies && !lowerAllergies.includes('chưa')) {
    const tokens = rawAllergies
      .split(/[,;/\n]+/)
      .map((s) => s.trim())
      .filter((s) => s.length >= 2);

    for (const allergen of tokens) {
      const lowerAllergen = allergen.toLowerCase();
      if (lowerQuery.includes(lowerAllergen)) {
        return `CẢNH BÁO DỊ ỨNG: Hồ sơ y tế của bạn ghi nhận dị ứng "${allergen}". Tuyệt đối KHÔNG tự ý dùng hoạt chất/thành phần này!`;
      }
      if (
        (lowerAllergen.includes('penicillin') || lowerAllergen.includes('amoxicillin') || lowerAllergen.includes('beta-lactam')) &&
        (lowerQuery.includes('amox') || lowerQuery.includes('augmentin') || lowerQuery.includes('ampicillin') || lowerQuery.includes('kháng sinh'))
      ) {
        return `CẢNH BÁO DỊ ỨNG KHÁNG SINH: Bạn dị ứng "${allergen}" — tránh nhóm Penicillin/Amoxicillin/Augmentin. Hãy hỏi bác sĩ nhóm thay thế an toàn.`;
      }
      if (
        (lowerAllergen.includes('nsaid') || lowerAllergen.includes('ibuprofen') || lowerAllergen.includes('aspirin') || lowerAllergen.includes('diclofenac')) &&
        (lowerQuery.includes('ibuprofen') || lowerQuery.includes('aspirin') || lowerQuery.includes('diclofenac') || lowerQuery.includes('meloxicam') || lowerQuery.includes('giảm đau'))
      ) {
        return `CẢNH BÁO DỊ ỨNG NSAID: Bạn có tiền sử dị ứng "${allergen}". Tránh Ibuprofen/Aspirin/Diclofenac, cân nhắc Paracetamol đúng liều nếu không dị ứng.`;
      }
      if (
        (lowerAllergen.includes('sulfa') || lowerAllergen.includes('bactrim')) &&
        (lowerQuery.includes('sulfa') || lowerQuery.includes('bactrim') || lowerQuery.includes('cotrim'))
      ) {
        return `CẢNH BÁO DỊ ỨNG SULFA: Bạn dị ứng nhóm "${allergen}". Tuyệt đối tránh Sulfamethoxazole/Bactrim.`;
      }
    }
  }

  // 2. Chống chỉ định theo bệnh nền & thuốc đang dùng (DrugShield rules)
  const asksNsaid =
    lowerQuery.includes('ibuprofen') ||
    lowerQuery.includes('aspirin') ||
    lowerQuery.includes('diclofenac') ||
    lowerQuery.includes('nsaid');

  if (asksNsaid && (lowerQuery.includes('sốt xuất huyết') || lowerConds.includes('sốt xuất huyết'))) {
    return 'CHỐNG CHỈ ĐỊNH NGUY HIỂM: Nghi ngờ Sốt xuất huyết tuyệt đối KHÔNG dùng Aspirin/Ibuprofen (nguy cơ xuất huyết nặng). Chỉ dùng Paracetamol theo hướng dẫn bác sĩ.';
  }
  if (asksNsaid && (lowerConds.includes('dạ dày') || lowerConds.includes('loét') || lowerMeds.includes('warfarin') || lowerMeds.includes('chống đông'))) {
    return 'CẢNH BÁO TƯƠNG TÁC THUỐC (DrugShield): Hồ sơ có bệnh dạ dày / thuốc chống đông — dùng Ibuprofen hoặc Aspirin tăng nguy cơ xuất huyết tiêu hóa!';
  }
  if (
    (lowerQuery.includes('paracetamol') || lowerQuery.includes('efferalgan') || lowerQuery.includes('panadol') || lowerQuery.includes('hapacol')) &&
    (lowerConds.includes('gan') || lowerConds.includes('xơ gan') || lowerConds.includes('viêm gan'))
  ) {
    return 'CẢNH BÁO BỆNH GAN (DrugShield): Hồ sơ ghi nhận bệnh lý gan — cần giảm liều tối đa Paracetamol và hỏi ý kiến bác sĩ trước khi dùng.';
  }
  if (
    (lowerQuery.includes('propranolol') || lowerQuery.includes('chẹn beta') || lowerQuery.includes('beta-blocker')) &&
    (lowerConds.includes('hen') || lowerConds.includes('suyễn'))
  ) {
    return 'CẢNH BÁO HEN SUYỄN (DrugShield): Thuốc chẹn beta có thể khởi phát cơn co thắt phế quản cấp ở người có tiền sử hen suyễn.';
  }

  return '';
}

function normalizeVietnamese(str) {
  return String(str || '')
    .toLowerCase()
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/đ/g, 'd');
}

/**
 * Nhóm 30: Suy luận thẻ hành động tương tác trực tiếp trên UI từ câu nói người dùng
 */
function inferUiActions(message, mode = 'COMPANION', liveContext = {}, triageLevel = 'NONE') {
  const lower = String(message || '').toLowerCase();
  const ascii = normalizeVietnamese(message);
  const actions = [];
  const seen = new Set();

  const pushAction = (type, label, subtitle = '', params = {}, destructive = false) => {
    if (!VALID_ACTION_TYPES.has(type) || seen.has(type)) return;
    seen.add(type);
    actions.push({ type, label, subtitle, params, destructive });
  };

  if (triageLevel === 'RED_CALL_115_NOW') {
    pushAction('CALL_115', 'Gọi cấp cứu 115 ngay', 'Kết nối khẩn cấp đường dây nóng 115', {}, true);
    pushAction('TRIGGER_SOS', 'Kích hoạt SOS khẩn cấp', 'Báo người thân, Hiệp sĩ gần nhất & TOC', {}, true);
  }

  // 1. Điểm danh an toàn
  if (
    ascii.includes('diem danh') ||
    ascii.includes('bao binh an') ||
    ascii.includes('check in') ||
    ascii.includes('check-in')
  ) {
    const mentionsRingtone =
      ascii.includes('nhac') ||
      ascii.includes('chuong') ||
      ascii.includes('am thanh') ||
      ascii.includes('ringtone');
    const mentionsSchedule =
      ascii.includes('lich') ||
      ascii.includes('gio co dinh') ||
      ascii.includes('chu ky') ||
      ascii.includes('doi han') ||
      ascii.includes('thoi gian cho');
    const explicitCheckinCmd =
      ascii.includes('diem danh ngay') ||
      ascii.includes('diem danh giup') ||
      ascii.includes('diem danh luon') ||
      ascii.includes('toi an toan') ||
      ascii.includes('check in ngay');

    if (explicitCheckinCmd || (!mentionsRingtone && !mentionsSchedule)) {
      pushAction('CHECK_IN_NOW', 'Điểm danh an toàn ngay', 'Xác nhận bạn đang bình an & đặt lại đồng hồ');
    }
    if (mentionsRingtone) {
      pushAction('OPEN_RINGTONE_SETTINGS', 'Mở cài đặt Nhạc chuông', 'Chọn nhạc chuông, file MP3 & giọng nói nhắc');
    }
    if (mentionsSchedule) {
      const hourMatch = ascii.match(/(\d{1,2})\s*(gio|tieng|h\b)/);
      if (hourMatch) {
        const hrs = Math.max(1, Math.min(72, Number(hourMatch[1])));
        pushAction('SET_GRACE_HOURS', `Đặt chu kỳ điểm danh ${hrs} giờ`, `Cập nhật hạn điểm danh thành ${hrs}h ngay`, { hours: hrs });
      }
      pushAction('OPEN_SCHEDULE_SETTINGS', 'Mở Lịch cố định & Chu kỳ', 'Tùy chỉnh lịch điểm danh trong Cài đặt');
    }
  }

  // 2. Nhạc chuông / Âm báo
  if (
    ascii.includes('nhac chuong') ||
    ascii.includes('doi chuong') ||
    ascii.includes('am bao') ||
    ascii.includes('ringtone') ||
    ascii.includes('chon nhac')
  ) {
    pushAction('OPEN_RINGTONE_SETTINGS', 'Mở cài đặt Nhạc chuông', 'Chọn chuông hệ thống, MP3 hoặc giọng nói');
  }

  // 3. Đổi chu kỳ nhanh không có chữ điểm danh
  if (ascii.includes('chu ky') || ascii.includes('grace') || ascii.includes('han an toan') || ascii.includes('thoi gian cho')) {
    const hourMatch = ascii.match(/(\d{1,2})\s*(gio|tieng|h\b)/);
    if (hourMatch) {
      const hrs = Math.max(1, Math.min(72, Number(hourMatch[1])));
      pushAction('SET_GRACE_HOURS', `Đặt chu kỳ ${hrs} giờ`, `Áp dụng hạn điểm danh ${hrs} giờ ngay lập tức`, { hours: hrs });
    }
    pushAction('OPEN_SCHEDULE_SETTINGS', 'Tùy chỉnh Lịch điểm danh', 'Mở phần lịch cố định trong Cài đặt');
  }

  // 4. Chế độ tối / sáng
  if (ascii.includes('che do toi') || ascii.includes('nen toi') || ascii.includes('dark mode')) {
    const turnOff = ascii.includes('tat') || ascii.includes('sang');
    pushAction(
      'TOGGLE_DARK_MODE',
      turnOff ? 'Chuyển sang Giao diện Sáng' : 'Bật Giao diện Tối (Dark Mode)',
      'Áp dụng ngay cho toàn bộ ứng dụng',
      { enabled: !turnOff },
    );
  } else if (ascii.includes('che do sang') || ascii.includes('nen sang') || ascii.includes('light mode')) {
    pushAction('TOGGLE_DARK_MODE', 'Bật Giao diện Sáng', 'Chuyển màu sáng dịu mắt tức thì', { enabled: false });
  }

  // 5. Khiên đêm / Đi ngủ
  if (ascii.includes('khien dem') || ascii.includes('night shield') || ascii.includes('di ngu') || ascii.includes('khoa dem')) {
    const nextState = !liveContext.nightShieldActive;
    pushAction(
      'TOGGLE_NIGHT_SHIELD',
      nextState ? 'Bật Khiên Đêm bảo vệ giấc ngủ' : 'Tắt Khiên Đêm (Bình minh)',
      'Giám sát an toàn êm dịu ban đêm',
      { enabled: nextState },
    );
  }

  // 6. Đi về khuya / Hộ tống / Hẹn giờ an toàn / Cuộc gọi giả
  if (ascii.includes('hen gio') || ascii.includes('safety timer')) {
    const minMatch = ascii.match(/(\d{1,3})\s*(phut|p\b|min)/);
    const mins = minMatch ? Math.max(5, Math.min(240, Number(minMatch[1]))) : 30;
    pushAction('START_SAFETY_TIMER', `Bật Hẹn giờ an toàn ${mins} phút`, 'Đếm ngược bảo vệ cho tình huống ngắn hạn', { minutes: mins });
  }
  if (
    ascii.includes('ve khuya') ||
    ascii.includes('di mot minh') ||
    ascii.includes('ho tong') ||
    ascii.includes('duong toi') ||
    ascii.includes('taxi') ||
    ascii.includes('grab') ||
    ascii.includes('theo doi') ||
    ascii.includes('so hai') ||
    ascii.includes('bat an')
  ) {
    pushAction('START_LIVE_JOURNEY', 'Bật Hộ tống về nhà (Live Journey)', 'Chia sẻ hành trình thời gian thực cho người thân');
    pushAction('START_SAFETY_TIMER', 'Hẹn giờ an toàn 30 phút', 'Tự báo động nếu không tắt đúng hạn', { minutes: 30 });
    pushAction('TRIGGER_FAKE_CALL', 'Tạo Cuộc gọi giả thoát hiểm', 'Đổ chuông giả để rời tình huống khó xử');
  }

  if (ascii.includes('goi gia') || ascii.includes('fake call') || ascii.includes('thoat hiem')) {
    pushAction('TRIGGER_FAKE_CALL', 'Mở Cuộc gọi giả ngay', 'Giả lập cuộc gọi đến từ người thân');
  }

  // 7. Trạm AED / SafePoint / Bản đồ cứu hộ
  if (ascii.includes('aed') || ascii.includes('tram an toan') || ascii.includes('safepoint') || ascii.includes('benh vien') || ascii.includes('nha thuoc')) {
    pushAction('OPEN_SAFEPOINTS_MAP', 'Mở Bản đồ Trạm AED & SafePoint', 'Tìm máy sốc tim, bệnh viện & điểm trú ẩn gần nhất');
  }

  // 8. CPR / Ngừng tim / Ngừng thở
  if (ascii.includes('cpr') || ascii.includes('ep tim') || ascii.includes('ngung tim') || ascii.includes('ngung tho') || ascii.includes('bat tinh')) {
    pushAction('OPEN_CPR_COACH', 'Mở CPR Coach (110 nhịp/phút)', 'Máy đếm nhịp ép tim & hướng dẫn hồi sức từng giây');
    pushAction('OPEN_SAFEPOINTS_MAP', 'Tìm máy AED gần nhất', 'Xem trạm có máy sốc tim tự động quanh đây');
  }

  // 9. Thuốc / Drug Shield / Hồ sơ y tế
  if (mode === 'MEDICATION' || ascii.includes('thuoc') || ascii.includes('di ung') || ascii.includes('drug')) {
    pushAction('OPEN_DRUG_SHIELD', 'Mở Drug Shield kiểm tra thuốc', 'Đối chiếu tương tác thuốc theo hồ sơ y tế');
    pushAction('OPEN_MEDICAL_PROFILE', 'Xem Hồ sơ Y tế & Lịch thuốc', 'Cập nhật dị ứng, nhóm máu và giờ uống thuốc');
  }

  // 10. Cẩm nang sơ cứu
  if (mode === 'WOUND' || ascii.includes('so cuu') || ascii.includes('cam nang')) {
    pushAction('OPEN_FIRST_AID', 'Mở Cẩm nang Sơ cứu trực quan', 'Xem minh họa bước sơ cứu chuẩn ngoại viện');
  }

  // 11. Cài đặt chung
  if (ascii.includes('cai dat') || ascii.includes('settings') || ascii.includes('tuy chinh')) {
    pushAction('OPEN_SETTINGS', 'Đi tới trang Cài đặt', 'Quản lý toàn bộ âm báo, bảo mật và thiết bị');
  }

  return actions.slice(0, 3);
}

const VALID_VOICE_PROFILES = new Set([
  'EMERGENCY_CPR',
  'CALM_REASSURANCE',
  'CLINICAL_FIRST_AID',
  'MEDICATION_PHARMACIST',
  'STEALTH_SAFETY',
  'GENERAL_CARE',
]);

function inferClinicalVoiceMetadata({
  message = '',
  mode = 'COMPANION',
  triageLevel = 'NONE',
  allergyWarning = '',
  suggestBreathing = false,
  suggest115 = false,
  reply = '',
}) {
  const lower = `${message} ${reply}`.toLowerCase();
  const ascii = normalizeVietnamese(`${message} ${reply}`);

  if (ascii.includes('dot quy') || ascii.includes('meo mieng') || ascii.includes('yeu nua nguoi') || ascii.includes('noi ngong')) {
    return {
      voiceProfile: 'EMERGENCY_CPR',
      clinicalDomain: 'STROKE_BEFAST',
      protocolReference: 'Giao thức Đột quỵ BE-FAST · Cửa sổ vàng < 4,5 giờ (Bộ Y tế VN)',
      contraindications: [
        'Tuyệt đối KHÔNG cho nạn nhân uống nước, uống thuốc hạ áp hoặc ăn bất kỳ thứ gì (nguy cơ sặc đường thở)',
        'KHÔNG chích máu đầu ngón tay hay đánh gió làm mất giờ vàng cấp cứu',
      ],
      spokenScript:
        'Cảnh báo nghi ngờ đột quỵ cấp. Hãy gọi ngay cấp cứu một một năm và ghi nhớ chính xác thời điểm khởi phát triệu chứng. Đặt người bệnh nằm nghiêng an toàn, nới lỏng cổ áo, tuyệt đối không cho uống nước hay thuốc và không chích máu đầu ngón tay.',
    };
  }

  if (ascii.includes('ngung tim') || ascii.includes('ngung tho') || ascii.includes('ep tim') || lower.includes('cpr')) {
    return {
      voiceProfile: 'EMERGENCY_CPR',
      clinicalDomain: 'CARDIAC_CPR',
      protocolReference: 'Chuẩn Hồi sinh Tim Phổi AHA 2025 (100–120 nhịp/phút, sâu 5–6 cm)',
      contraindications: [
        'KHÔNG dừng ép tim quá 10 giây khi đang chờ xe cấp cứu 115 hoặc máy AED',
        'KHÔNG đặt tay quá thấp xuống vùng bụng gây tổn thương tạng',
      ],
      spokenScript:
        'Khẩu lệnh cấp cứu ngừng tim. Gọi ngay một một năm và bật loa ngoài. Đặt nạn nhân nằm ngửa trên nền cứng, chồng hai tay vào chính giữa xương ức, ép mạnh sâu năm đến sáu xen-ti-mét theo nhịp một trăm mười nhịp mỗi phút, giữ đều tay cho tới khi có máy khử rung tim tự động hoặc đội một một năm tới nơi.',
    };
  }

  if (ascii.includes('hoc di vat') || ascii.includes('nghen') || lower.includes('heimlich') || ascii.includes('mac xuong')) {
    return {
      voiceProfile: 'EMERGENCY_CPR',
      clinicalDomain: 'CHOKING_HEIMLICH',
      protocolReference: 'Nghiệm pháp Heimlich · Hướng dẫn Sơ cấp cứu Hội Chữ thập đỏ',
      contraindications: [
        'KHÔNG thọc tay mù vào họng khi không nhìn thấy dị vật (dễ đẩy dị vật vào sâu hơn)',
        'KHÔNG cho uống nước để trôi khi nạn nhân đang khó thở hoặc không ho được',
      ],
      spokenScript:
        'Hướng dẫn xử trí hóc dị vật đường thở. Nếu nạn nhân không nói và không ho được, hãy đứng phía sau vòng hai tay qua eo, đặt nắm đấm ngay trên rốn dưới xương ức, giật mạnh và dứt khoát hướng vào trong và lên trên năm lần liên tiếp. Nếu nạn nhân bất tỉnh, đặt nằm ngửa, gọi một một năm và ép tim ngay.',
    };
  }

  if (ascii.includes('soc phan ve') || (allergyWarning && triageLevel === 'RED_CALL_115_NOW')) {
    return {
      voiceProfile: 'EMERGENCY_CPR',
      clinicalDomain: 'ANAPHYLAXIS',
      protocolReference: 'Phác đồ xử trí Phản vệ (Thông tư 51/2017/TT-BYT)',
      contraindications: [
        'KHÔNG để nạn nhân đứng dậy hoặc đi lại đột ngột khi đang tụt huyết áp',
        'KHÔNG tự ý dùng thêm liều thuốc nghi gây dị ứng',
      ],
      spokenScript:
        'Cảnh báo nguy cơ sốc phản vệ. Ngừng tiếp xúc dị nguyên ngay lập tức và gọi cấp cứu một một năm. Đặt nạn nhân nằm ngửa, kê cao hai chân nếu không khó thở; nếu có bút tiêm Adrenaline kê đơn hãy tiêm vào mặt ngoài đùi ngay.',
    };
  }

  if (triageLevel === 'RED_CALL_115_NOW' || suggest115 || ascii.includes('chay mau thanh tia') || ascii.includes('mau phun')) {
    return {
      voiceProfile: 'EMERGENCY_CPR',
      clinicalDomain: 'BLEEDING_TRAUMA',
      protocolReference: 'Chuẩn Cầm máu Chấn thương PHTLS / Bộ Y tế VN',
      contraindications: [
        'KHÔNG rút dị vật lớn đang cắm sâu trong vết thương (giữ cố định dị vật và băng chèn xung quanh)',
        'KHÔNG tháo lớp gạc đầu tiên khi máu thấm qua mà hãy chồng thêm gạc sạch và ép chặt hơn',
      ],
      spokenScript:
        'Cảnh báo tình trạng nguy kịch. Hãy bấm gọi cấp cứu một một năm ngay bây giờ. Dùng gạc sạch ép chặt trực tiếp và liên tục lên vị trí chảy máu, mở chốt cửa chính nếu còn sức để đội cứu hộ tiếp cận nhanh nhất.',
    };
  }

  if (ascii.includes('bam duoi') || ascii.includes('theo doi') || ascii.includes('khong che') || ascii.includes('de doa') || ascii.includes('ve khuya')) {
    return {
      voiceProfile: 'STEALTH_SAFETY',
      clinicalDomain: 'PERSONAL_SECURITY',
      protocolReference: 'Giao thức An toàn Cá nhân & Phản ứng Kín đáo SafeSolo',
      contraindications: [
        'KHÔNG đi vào ngõ cụt hoặc khu vực vắng tối; ưu tiên cửa hàng tiện lợi, chốt bảo vệ sáng đèn',
        'KHÔNG mở loa ngoài to nếu đối tượng đang đứng sát bên cạnh',
      ],
      spokenScript:
        'Hãy giữ bình tĩnh và di chuyển ngay về nơi đông người có ánh sáng. Bạn có thể kích hoạt cuộc gọi thoát hiểm giả lập, bật hộ tống trực tiếp để người thân theo dõi tọa độ, hoặc nhập mã PIN khẩn bí mật nếu bị ép buộc.',
    };
  }

  if (ascii.includes('bong') || ascii.includes('bo xe') || ascii.includes('nuoc soi')) {
    return {
      voiceProfile: 'CLINICAL_FIRST_AID',
      clinicalDomain: 'BURN_CARE',
      protocolReference: 'Hướng dẫn Sơ cứu Bỏng nhiệt · Viện Bỏng Quốc gia & WHO',
      contraindications: [
        'TUYỆT ĐỐI KHÔNG bôi kem đánh răng, nước mắm, mỡ trăn hay lòng trắng trứng lên vết bỏng',
        'KHÔNG chườm đá lạnh trực tiếp và KHÔNG tự ý chọc vỡ bọng nước',
      ],
      spokenScript:
        'Hướng dẫn sơ cứu bỏng chuẩn y khoa. Bước 1: xả nhẹ vùng bỏng dưới vòi nước mát sạch liên tục mười lăm đến hai mươi phút để hạ nhiệt sâu. Bước 2: tháo nhẫn hoặc đồng hồ trước khi sưng phù. Bước 3: che phủ lỏng bằng gạc vô khuẩn sạch. Tuyệt đối không bôi kem đánh răng, nước mắm hay chườm đá lạnh.',
    };
  }

  if (ascii.includes('gay xuong') || ascii.includes('bong gan') || ascii.includes('trat khop')) {
    return {
      voiceProfile: 'CLINICAL_FIRST_AID',
      clinicalDomain: 'FRACTURE',
      protocolReference: 'Nguyên tắc Bất động Chấn thương & RICE Lâm sàng',
      contraindications: [
        'KHÔNG tự ý nắn kéo, bẻ khớp hoặc xoa dầu nóng lên vùng nghi gãy xương',
        'KHÔNG di chuyển nạn nhân nếu nghi ngờ chấn thương cột sống cổ',
      ],
      spokenScript:
        'Hướng dẫn sơ cứu chấn thương cơ xương khớp. Giữ bất động tuyệt đối vùng chi bị đau, chườm lạnh bọc khăn trong mười lăm phút để giảm sưng. Tuyệt đối không xoa dầu nóng hay tự ý nắn bẻ khớp. Nếu biến dạng chi hoặc đau dữ dội, hãy đi chụp X-quang ngay.',
    };
  }

  if (ascii.includes('ngo doc') || ascii.includes('uong nham') || ascii.includes('hoa chat')) {
    return {
      voiceProfile: 'CLINICAL_FIRST_AID',
      clinicalDomain: 'POISONING',
      protocolReference: 'Trung tâm Chống độc · Phác đồ xử trí Ngộ độc Cấp',
      contraindications: [
        'KHÔNG tự ý móc họng gây nôn nếu nạn nhân lơ mơ hoặc nghi nuốt hóa chất axit, kiềm, xăng dầu',
        'KHÔNG bỏ vỏ bao bì hay mẫu thực phẩm nghi gây ngộ độc (giữ lại cho bác sĩ)',
      ],
      spokenScript:
        'Hướng dẫn xử trí nghi ngờ ngộ độc. Gọi cấp cứu một một năm nếu có khó thở, co giật hoặc lơ mơ. Giữ lại vỏ thuốc, hóa chất hoặc mẫu thực phẩm để cung cấp cho bác sĩ. Tuyệt đối không tự gây nôn nếu nghi uống nhầm hóa chất ăn mòn hoặc khi người bệnh không tỉnh táo.',
    };
  }

  const msgAscii = normalizeVietnamese(message);
  if (
    mode === 'MEDICATION' ||
    Boolean(allergyWarning) ||
    msgAscii.includes('thuoc') ||
    msgAscii.includes('paracetamol') ||
    msgAscii.includes('ibuprofen') ||
    msgAscii.includes('khang sinh') ||
    msgAscii.includes('lieu luong')
  ) {
    return {
      voiceProfile: 'MEDICATION_PHARMACIST',
      clinicalDomain: 'MEDICATION_SAFETY',
      protocolReference: 'Lá chắn An toàn Thuốc DrugShield · Dược thư Quốc gia VN',
      contraindications: [
        'KHÔNG dùng trùng lặp nhiều thuốc hạ sốt, cảm cúm cùng chứa hoạt chất Paracetamol',
        'KHÔNG dùng thuốc kháng viêm NSAID hoặc Aspirin khi nghi sốt xuất huyết hoặc loét dạ dày',
      ],
      spokenScript: allergyWarning
        ? `Cảnh báo an toàn thuốc từ hệ thống DrugShield. Phát hiện xung đột với hồ sơ dị ứng hoặc bệnh nền của bạn. Vui lòng ngừng tự dùng thuốc này và hỏi ý kiến bác sĩ hoặc dược sĩ chuyên môn.`
        : 'Tư vấn an toàn sử dụng thuốc. Hãy kiểm tra kỹ tên hoạt chất trên vỉ thuốc, đối chiếu tiền sử dị ứng và không dùng đồng thời hai sản phẩm cùng chứa Paracetamol. Nếu sốt cao kéo dài hoặc có phát ban, khó thở sau uống thuốc, hãy đến cơ sở y tế ngay.',
    };
  }

  if (suggestBreathing || msgAscii.includes('hoang loan') || msgAscii.includes('lo au') || msgAscii.includes('kho ngu') || msgAscii.includes('met moi') || msgAscii.includes('co don') || ascii.includes('hoang loan')) {
    return {
      voiceProfile: 'CALM_REASSURANCE',
      clinicalDomain: 'PANIC_BREATHING',
      protocolReference: 'Kỹ thuật điều hòa thần kinh phế vị 4-7-8 & Neo cảm giác 5-4-3-2-1',
      contraindications: [],
      spokenScript:
        'Mình đang ở ngay đây cùng bạn. Hãy thả lỏng hai vai và thở thật chậm cùng mình nhé. Hít vào thật êm qua mũi trong bốn giây. Giữ nhẹ hơi thở trong bảy giây. Rồi thở ra thật dài qua miệng trong tám giây. Bạn đang an toàn, hãy lặp lại thêm ba nhịp nữa.',
    };
  }

  if (mode === 'WOUND' || ascii.includes('vet thuong') || ascii.includes('dut tay') || ascii.includes('chay mau')) {
    return {
      voiceProfile: 'CLINICAL_FIRST_AID',
      clinicalDomain: 'BLEEDING_TRAUMA',
      protocolReference: 'Hướng dẫn Sơ cứu Vết thương Phần mềm · Bộ Y tế VN',
      contraindications: [
        'KHÔNG rắc thuốc lào, bột kháng sinh hay đắp lá cây chưa vô khuẩn trực tiếp lên vết thương hở',
        'KHÔNG dùng oxy già hoặc cồn nồng độ cao đổ trực tiếp vào mô sâu gây tổn thương tế bào lành',
      ],
      spokenScript:
        'Hướng dẫn sơ cứu vết thương hở chuẩn y khoa. Bước 1: dùng gạc sạch ép trực tiếp lên vết thương năm đến mười phút để cầm máu. Bước 2: rửa dịu nhẹ bằng nước muối sinh lý. Bước 3: sát khuẩn quanh mép vết thương và băng vô khuẩn. Không rắc bột lạ hay đắp lá lên vết thương hở.',
    };
  }

  return {
    voiceProfile: 'GENERAL_CARE',
    clinicalDomain: 'GENERAL_CARE',
    protocolReference: 'Trợ lý Sức khỏe & An toàn Cá nhân SoloCare AI 3.0',
    contraindications: [],
    spokenScript: '',
  };
}

function buildStructuredFallback({ message, mode, hasImage, userName, allergies, conditions, medications, liveContext = {}, nearestAed = null }) {
  const lower = String(message || '').toLowerCase();
  const ascii = normalizeVietnamese(message);
  const allergyWarning = checkDrugAndAllergyConflict(message, allergies, conditions, medications);

  // 1. Red-flag life-threatening detection across ALL modes
  const isRedFlag =
    lower.includes('chảy máu thành tia') ||
    lower.includes('máu phun') ||
    lower.includes('không cầm được máu') ||
    lower.includes('khó thở') ||
    lower.includes('sốc phản vệ') ||
    lower.includes('đau thắt ngực') ||
    lower.includes('ngưng thở') ||
    lower.includes('ngừng thở') ||
    lower.includes('ngừng tim') ||
    lower.includes('gãy xương hở') ||
    lower.includes('bất tỉnh') ||
    lower.includes('ngất') ||
    lower.includes('méo miệng') ||
    lower.includes('yếu nửa người') ||
    lower.includes('liệt nửa người') ||
    lower.includes('nói ngọng') ||
    lower.includes('đột quỵ') ||
    lower.includes('tự làm đau') ||
    lower.includes('không muốn sống');

  if (isRedFlag) {
    return {
      reply:
        `🚨 **${userName} ơi, đây là dấu hiệu NGUY KỊCH cần hỗ trợ y tế ngay lập tức!**\n\n` +
        `1. Bấm nút **Gọi cấp cứu 115** hoặc **Kích hoạt SOS** ngay bên dưới để báo cho người thân & Hiệp sĩ gần nhất.\n` +
        `2. Giữ tư thế an toàn (ngồi tựa lưng nếu khó thở; dùng gạc sạch ép chặt trực tiếp lên vết thương nếu đang chảy máu nhiều).\n` +
        `3. Mở chốt cửa chính nếu còn sức để lực lượng cứu hộ tiếp cận nhanh nhất.\n` +
        `${nearestAed ? `\n📍 **Trạm AED gần bạn:** ${nearestAed.name} (cách ~${nearestAed.distanceKm} km).\n` : ''}\n` +
        `Mình vẫn ở ngay đây đồng hành cùng bạn trong lúc chờ 115!`,
      triageLevel: 'RED_CALL_115_NOW',
      triageTitle: '🔴 NGUY KỊCH — GỌI 115 NGAY',
      allergyWarning,
      careChecklist: [
        'Bấm nút Gọi 115 hoặc SOS ngay lập tức',
        'Giữ bình tĩnh, mở khóa cửa chính nếu có thể',
        'Ép trực tiếp gạc sạch lên vị trí chảy máu (nếu có)',
      ],
      followUpSuggestions: [
        'Hướng dẫn tôi cầm máu trong lúc chờ 115',
        'Giúp tôi thở chậm để đỡ hoảng loạn',
        'Mở máy đếm nhịp ép tim CPR',
      ],
      suggestBreathing: true,
      suggest115: true,
      actions: inferUiActions(message, mode, liveContext, 'RED_CALL_115_NOW'),
    };
  }

  // 2. App Control / Copilot Intent (điểm danh, nhạc chuông, chu kỳ, dark mode, hộ tống, AED...)
  const inferredActions = inferUiActions(message, mode, liveContext, 'NONE');
  const isDirectAppControl =
    mode === 'COPILOT' ||
    inferredActions.some((a) =>
      [
        'CHECK_IN_NOW',
        'OPEN_RINGTONE_SETTINGS',
        'OPEN_SCHEDULE_SETTINGS',
        'SET_GRACE_HOURS',
        'TOGGLE_DARK_MODE',
        'TOGGLE_NIGHT_SHIELD',
        'START_LIVE_JOURNEY',
        'START_SAFETY_TIMER',
        'TRIGGER_FAKE_CALL',
        'OPEN_SAFEPOINTS_MAP',
        'OPEN_CPR_COACH',
        'OPEN_SETTINGS',
      ].includes(a.type),
    );

  if (isDirectAppControl && mode !== 'WOUND' && mode !== 'MEDICATION' && !hasImage) {
    let customReply = `✨ **Mình đã chuẩn bị sẵn thao tác nhanh cho ${userName} rồi đây!**\n\n`;
    if (ascii.includes('diem danh') && !ascii.includes('nhac') && !ascii.includes('chuong') && !ascii.includes('lich') && !ascii.includes('chu ky')) {
      customReply += `Bạn chỉ cần chạm vào nút **Điểm danh an toàn ngay** bên dưới để xác nhận bình an và đặt lại đồng hồ đếm ngược nhé. ${liveContext.streak ? `Chuỗi an toàn của bạn đang là **${liveContext.streak} ngày** đó!` : ''}`;
    } else if (ascii.includes('nhac chuong') || ascii.includes('doi chuong') || ascii.includes('ringtone')) {
      customReply += `Tất cả tùy chọn nhạc chuông, chọn file MP3 và giọng nói nhắc điểm danh hiện đã được gom gọn trong **Cài đặt**. Bấm thẻ bên dưới để mở thẳng bảng chọn nhạc chuông nhé!`;
    } else if (ascii.includes('ve khuya') || ascii.includes('di mot minh') || ascii.includes('ho tong') || ascii.includes('bat an')) {
      customReply += `Đừng lo, mình đi cùng bạn nhé! Bạn có thể bật **Hộ tống về nhà** để người thân thấy GPS trực tiếp, đặt **Hẹn giờ an toàn 30 phút**, hoặc dùng **Cuộc gọi giả** bất cứ lúc nào thấy không thoải mái.`;
    } else if (ascii.includes('aed') || ascii.includes('tram an toan')) {
      customReply += nearestAed
        ? `Trạm SafePoint/AED gần bạn nhất hiện là **${nearestAed.name}** (cách khoảng **${nearestAed.distanceKm} km**). Bấm nút bên dưới để mở bản đồ chỉ đường ngay!`
        : `Mình đã sẵn sàng mở **Bản đồ Trạm AED & SafePoint** gần vị trí của bạn. Chạm vào thẻ bên dưới để xem khoảng cách và chỉ đường ngay nhé!`;
    } else {
      customReply += `Chạm trực tiếp vào thẻ hành động bên dưới để áp dụng ngay trên SafeSolo mà không cần tự tìm từng mục nhé!`;
    }

    return {
      reply: customReply,
      triageLevel: 'NONE',
      triageTitle: '',
      allergyWarning,
      careChecklist: [],
      followUpSuggestions: [
        'Điểm danh an toàn giúp mình',
        'Mở cài đặt nhạc chuông điểm danh',
        'Kiểm tra trạng thái an toàn hiện tại',
      ],
      suggestBreathing: false,
      suggest115: false,
      actions: inferredActions,
    };
  }

  // 3. Wound consultation mode (with or without photo)
  if (
    mode === 'WOUND' ||
    hasImage ||
    lower.includes('vết thương') ||
    lower.includes('bỏng') ||
    lower.includes('đứt tay') ||
    lower.includes('trầy') ||
    lower.includes('sưng') ||
    lower.includes('bong gân') ||
    lower.includes('ong đốt') ||
    lower.includes('côn trùng')
  ) {
    if (lower.includes('bỏng') || lower.includes('bô xe') || lower.includes('nước sôi')) {
      return {
        reply:
          `🔥 **Phân tích sơ cứu vết bỏng${hasImage ? ' (đã tiếp nhận ảnh của bạn)' : ''}:**\n\n` +
          `1. **Làm mát ngay:** Xả nhẹ vùng bỏng dưới vòi nước mát sạch (không dùng nước đá) liên tục **15–20 phút** để chặn tổn thương lan sâu.\n` +
          `2. **Tuyệt đối tránh:** Không bôi kem đánh răng, nước mắm, mỡ trăn hay chọc vỡ bọng nước.\n` +
          `3. **Che phủ vô khuẩn:** Quấn lỏng bằng gạc sạch hoặc màng bọc thực phẩm sạch để giảm rát và chống nhiễm trùng.\n\n` +
          `⚠️ *Lưu ý:* Nếu vết bỏng rộng hơn lòng bàn tay, có màu trắng bệch/cháy đen, hoặc ở mặt/khớp, hãy đi khám cơ sở y tế trong 24 giờ.`,
        triageLevel: 'YELLOW_SEE_DOCTOR_24H',
        triageTitle: '🟡 Sơ cứu ngay · Theo dõi & khám nếu bỏng sâu/rộng',
        allergyWarning,
        careChecklist: [
          'Xả nước mát sạch liên tục 15–20 phút',
          'Tháo nhẫn/đồng hồ trước khi vùng bỏng sưng',
          'Không chọc vỡ bọng nước, băng lỏng bằng gạc sạch',
        ],
        followUpSuggestions: [
          'Vết bỏng nổi bọng nước to thì xử lý sao?',
          'Bôi thuốc mỡ gì cho vết bỏng nhẹ?',
          'Dấu hiệu nào cho thấy vết bỏng bị nhiễm trùng?',
        ],
        suggestBreathing: false,
        suggest115: false,
        actions: inferUiActions(message, 'WOUND', liveContext, 'YELLOW_SEE_DOCTOR_24H'),
      };
    }

    if (lower.includes('sưng') && (lower.includes('mủ') || lower.includes('sốt') || lower.includes('đỏ lan'))) {
      return {
        reply:
          `⚠️ **Cảnh báo dấu hiệu nghi nhiễm trùng vết thương${hasImage ? ' (qua ảnh & mô tả)' : ''}:**\n\n` +
          `Các dấu hiệu sưng nóng đỏ lan rộng, rỉ dịch đục/mủ hoặc kèm sốt cho thấy vết thương cần được bác sĩ đánh giá sớm.\n` +
          `1. Rửa nhẹ bề mặt bằng **nước muối sinh lý NaCl 0.9%**.\n` +
          `2. Sát khuẩn xung quanh mép vết thương bằng **Povidone Iodine**, che bằng gạc vô khuẩn khô.\n` +
          `3. Không tự ý nặn mủ hoặc rắc bột kháng sinh lên vết thương hở.\n` +
          `4. Đi khám phòng khám/bệnh viện trong vòng **24 giờ** (hoặc sớm hơn nếu sốt > 38.5°C).`,
        triageLevel: 'YELLOW_SEE_DOCTOR_24H',
        triageTitle: '🟡 Nên đi khám bác sĩ trong 24h',
        allergyWarning,
        careChecklist: [
          'Rửa sạch bằng nước muối sinh lý NaCl 0.9%',
          'Sát khuẩn nhẹ Povidone Iodine & che gạc vô khuẩn',
          'Đặt lịch khám bác sĩ trong 24 giờ tới',
        ],
        followUpSuggestions: [
          'Tôi có cần tiêm phòng uốn ván không?',
          'Làm sao theo dõi dấu hiệu nhiễm trùng nặng hơn?',
          'Thuốc giảm đau nào an toàn với hồ sơ dị ứng của tôi?',
        ],
        suggestBreathing: false,
        suggest115: false,
        actions: inferUiActions(message, 'WOUND', liveContext, 'YELLOW_SEE_DOCTOR_24H'),
      };
    }

    return {
      reply:
        `🩹 **Hướng dẫn sơ cứu & theo dõi vết thương${hasImage ? ' (đã ghi nhận ảnh đính kèm)' : ''}:**\n\n` +
        `1. **Cầm máu & rửa sạch:** Dùng gạc sạch ép trực tiếp 5–10 phút nếu còn rỉ máu, sau đó rửa sạch bụi bẩn dưới vòi nước sạch hoặc nước muối sinh lý 0.9%.\n` +
        `2. **Sát khuẩn đúng cách:** Dùng **Povidone Iodine** hoặc dung dịch sát khuẩn nhẹ quanh vết thương (tránh đổ cồn 90° trực tiếp vào vết hở sâu).\n` +
        `3. **Băng bảo vệ:** Dùng băng cá nhân hoặc gạc vô khuẩn che kín, thay băng mỗi ngày 1 lần và giữ khô ráo.\n\n` +
        `${allergies ? `🛡️ *Đã đối chiếu hồ sơ dị ứng:* **${allergies}**.\n` : ''}` +
        `📌 *SoloCare hỗ trợ sơ cứu ban đầu, không thay thế bác sĩ. Nếu vết cắt sâu > 1cm, do vật gỉ sét, hoặc máu không cầm sau 15 phút, hãy đến cơ sở y tế ngay.*`,
      triageLevel: 'GREEN_HOME_CARE',
      triageTitle: '🟢 Có thể sơ cứu tại nhà · Theo dõi 48h',
      allergyWarning,
      careChecklist: [
        'Ép gạc sạch cầm máu 5–10 phút (nếu rỉ máu)',
        'Rửa sạch bằng nước muối sinh lý 0.9%',
        'Sát khuẩn Povidone Iodine & dán gạc vô khuẩn',
      ],
      followUpSuggestions: [
        'Vết thương bị vật kim loại cắt có cần tiêm uốn ván?',
        'Bao lâu thì nên thay băng một lần?',
        'Vết thương đang sưng đỏ và đau nhói hơn',
      ],
      suggestBreathing: false,
      suggest115: false,
      actions: inferUiActions(message, 'WOUND', liveContext, 'GREEN_HOME_CARE'),
    };
  }

  // 4. Medication mode
  if (mode === 'MEDICATION' || lower.includes('thuốc') || lower.includes('sốt') || lower.includes('đau đầu') || lower.includes('đau bụng')) {
    return {
      reply:
        `💊 **Tư vấn dùng thuốc an toàn cho ${userName}:**\n\n` +
        `${allergyWarning ? `🚨 **${allergyWarning}**\n\n` : ''}` +
        `• **Hồ sơ đang đối chiếu:** Dị ứng: *${allergies || 'Chưa khai báo'}* · Bệnh nền: *${conditions || 'Chưa khai báo'}*${medications ? ` · Thuốc đang dùng: *${medications}*` : ''}.\n` +
        `• **Hạ sốt / giảm đau nhẹ:** Paracetamol 500mg (cách nhau ít nhất 4–6 giờ, tối đa 4g/24h nếu không bệnh gan và không dị ứng).\n` +
        `• **Bù nước khi sốt / rối loạn tiêu hóa:** Uống Oresol pha đúng tỷ lệ ghi trên gói từng ngụm nhỏ.\n` +
        `• **Lưu ý quan trọng:** Không phối hợp nhiều loại thuốc cảm cúm cùng chứa Paracetamol để tránh quá liều.`,
      triageLevel: allergyWarning ? 'YELLOW_SEE_DOCTOR_24H' : 'GREEN_HOME_CARE',
      triageTitle: allergyWarning ? '🟡 Cảnh báo xung đột thuốc / dị ứng' : '🟢 Hướng dẫn an toàn thuốc không kê đơn',
      allergyWarning,
      careChecklist: [
        'Kiểm tra kỹ thành phần hoạt chất trên vỏ thuốc',
        'Uống nhiều nước ấm và nghỉ ngơi đầy đủ',
        'Đi khám nếu sốt cao > 39°C không hạ sau 48h',
      ],
      followUpSuggestions: [
        'Mở Drug Shield kiểm tra thuốc chi tiết',
        'Sốt bao nhiêu độ thì cần đi bệnh viện?',
        'Gợi ý đồ ăn nhẹ dễ tiêu khi đang ốm một mình',
      ],
      suggestBreathing: false,
      suggest115: false,
      actions: inferUiActions(message, 'MEDICATION', liveContext, allergyWarning ? 'YELLOW_SEE_DOCTOR_24H' : 'GREEN_HOME_CARE'),
    };
  }

  // 5. Empathetic Companion mode
  if (lower.includes('ngủ') || lower.includes('khuya') || lower.includes('trằn trọc')) {
    return {
      reply:
        `🌙 **${userName} ơi, đêm khuya khó ngủ một mình dễ thấy lòng trống trải lắm...**\n\n` +
        `Mình ở đây nghe bạn nói chuyện cùng nhé. Đừng ép bản thân phải ngủ ngay lập tức vì càng cố càng tỉnh táo hơn.\n` +
        `• Thử hạ độ sáng điện thoại, đặt tay lên bụng và làm **3 nhịp thở 4-7-8** ngay thanh công cụ bên dưới.\n` +
        `• Bạn cũng có thể bật **Khiên Đêm** 1 chạm để yên tâm nghỉ ngơi mà vẫn được bảo vệ suốt đêm.`,
      triageLevel: 'NONE',
      triageTitle: '',
      allergyWarning: '',
      careChecklist: [],
      followUpSuggestions: [
        'Kể cho mình nghe một chuyện nhẹ nhàng giúp dễ ngủ',
        'Hôm nay công việc/học tập làm mình quá tải',
        'Cùng mình làm bài tập thở 4-7-8 nhé',
      ],
      suggestBreathing: true,
      suggest115: false,
      actions: [
        {
          type: 'TOGGLE_NIGHT_SHIELD',
          label: 'Bật Khiên Đêm bảo vệ giấc ngủ',
          subtitle: 'Giám sát an toàn nhẹ nhàng đến sáng',
          params: { enabled: true },
          destructive: false,
        },
      ],
    };
  }

  if (
    lower.includes('hoảng loạn') ||
    lower.includes('lo âu') ||
    lower.includes('cô đơn') ||
    lower.includes('buồn') ||
    lower.includes('mệt') ||
    lower.includes('áp lực') ||
    lower.includes('stress')
  ) {
    return {
      reply:
        `🫂 **Cảm ơn ${userName} đã chia sẻ thật lòng với mình.**\n\n` +
        `Sống một mình đôi khi rất tự do, nhưng những lúc mệt mỏi hay áp lực ập tới lại thấy chống chếnh hơn bình thường — cảm giác đó hoàn toàn dễ hiểu, bạn không hề yếu đuối đâu.\n\n` +
        `Hôm nay bạn đã cố gắng rất nhiều rồi. Bạn muốn **kể chi tiết chuyện vừa xảy ra**, hay mình cùng bạn **thực hành 1 phút hít thở thả lỏng** nhé?`,
      triageLevel: 'NONE',
      triageTitle: '',
      allergyWarning: '',
      careChecklist: [],
      followUpSuggestions: [
        'Mình muốn kể chuyện vừa làm mình buồn hôm nay',
        'Gợi ý 3 việc nhỏ làm ngay để thấy khá hơn',
        'Cùng mình tập neo giác quan 5-4-3-2-1 nhé',
      ],
      suggestBreathing: true,
      suggest115: false,
      actions: inferredActions,
    };
  }

  return {
    reply:
      `💚 **Mình đang lắng nghe ${userName} đây!**\n\n` +
      `Bạn có thể tâm sự thoải mái mọi chuyện trong ngày, soi ảnh vết thương, kiểm tra tương tác thuốc, hoặc bảo mình thực hiện nhanh các thao tác như **điểm danh**, **đổi nhạc chuông**, **bật hộ tống về nhà** hay **tìm trạm AED gần nhất**.\n\n` +
      `Mình giúp gì cho bạn ngay bây giờ nào?`,
    triageLevel: 'NONE',
    triageTitle: '',
    allergyWarning: '',
    careChecklist: [],
    followUpSuggestions: [
      'Điểm danh an toàn giúp mình',
      'Mở cài đặt nhạc chuông điểm danh',
      'Hôm nay mình hơi mệt và muốn tâm sự chút',
    ],
    suggestBreathing: false,
    suggest115: false,
    actions: inferredActions,
  };
}

class SoloCareAiService {
  async _loadEnrichedMedicalAndEnvContext(cleanUserId, payload = {}) {
    const liveContext = payload.liveContext && typeof payload.liveContext === 'object' ? payload.liveContext : {};
    const isDbReady = mongoose.connection.readyState === 1;

    let user = null;
    let medDoc = null;
    let nearestAed = null;
    let activeDisaster = null;

    if (isDbReady && cleanUserId && cleanUserId !== 'anonymous') {
      [user, medDoc] = await Promise.all([
        User.findById(cleanUserId).lean().catch(() => null),
        MedicalProfile.findOne({ userId: cleanUserId }).lean().catch(() => null),
      ]);
    }

    const decryptedMed = medDoc ? decryptMedicalPayload(medDoc) : null;
    const dailyMedsNames = Array.isArray(user?.dailyMedications)
      ? user.dailyMedications.map((m) => m?.name).filter(Boolean).join(', ')
      : '';
    const seniorMeds = Array.isArray(user?.seniorSafety?.criticalMedications)
      ? user.seniorSafety.criticalMedications.filter(Boolean).join(', ')
      : '';

    const allergies =
      payload.medicalContext?.allergies ||
      decryptedMed?.allergies ||
      (Array.isArray(decryptedMed?.allergiesList) ? decryptedMed.allergiesList.join(', ') : '') ||
      '';
    const conditions =
      payload.medicalContext?.conditions ||
      decryptedMed?.conditions ||
      (Array.isArray(decryptedMed?.medicalConditions) ? decryptedMed.medicalConditions.join(', ') : '') ||
      '';
    const bloodType = payload.medicalContext?.bloodType || decryptedMed?.bloodType || '';
    const medications = [
      payload.medicalContext?.medications,
      decryptedMed?.medications,
      dailyMedsNames,
      seniorMeds,
    ]
      .filter((s) => typeof s === 'string' && s.trim().length > 0 && !s.toLowerCase().includes('chưa'))
      .join('; ');

    // Tra cứu Trạm AED gần nhất & Cảnh báo thiên tai đang mở nếu có GPS
    const lat = Number(liveContext.lat ?? user?.lastLat);
    const lng = Number(liveContext.lng ?? user?.lastLng);
    if (isDbReady && Number.isFinite(lat) && Number.isFinite(lng) && lat !== 0 && lng !== 0) {
      try {
        const [assets, alerts] = await Promise.all([
          SafePointAsset.find({ status: 'READY' }).limit(20).lean().catch(() => []),
          DisasterAlert.find({ status: 'ACTIVE' }).sort({ createdAt: -1 }).limit(3).lean().catch(() => []),
        ]);
        let bestDist = Infinity;
        for (const a of assets) {
          const aLat = Number(a.lat ?? a.location?.coordinates?.[1]);
          const aLng = Number(a.lng ?? a.location?.coordinates?.[0]);
          if (Number.isFinite(aLat) && Number.isFinite(aLng)) {
            const d = haversineKm(lat, lng, aLat, aLng);
            if (d < bestDist) {
              bestDist = d;
              nearestAed = {
                name: a.name || a.assetName || 'Trạm SafePoint AED',
                distanceKm: Number(d.toFixed(2)),
              };
            }
          }
        }
        if (alerts.length > 0) {
          activeDisaster = alerts[0].title || alerts[0].type || null;
        }
      } catch (_) {
        // non-fatal grounding lookup
      }
    }

    const userName =
      user?.fullName ||
      payload.userName ||
      liveContext.userName ||
      decryptedMed?.fullName ||
      'bạn';

    const ctxBits = [];
    if (liveContext.activeTab) ctxBits.push(`Tab: ${liveContext.activeTab}`);
    if (liveContext.remainingMinutes != null) ctxBits.push(`Còn ${liveContext.remainingMinutes}p điểm danh`);
    const graceHours = liveContext.graceHours ?? liveContext.gracePeriodHours;
    if (graceHours != null) ctxBits.push(`Chu kỳ ${graceHours}h`);
    if (liveContext.streak) ctxBits.push(`Chuỗi ${liveContext.streak} ngày`);
    const hr = liveContext.heartRate ?? liveContext.heartRateBpm;
    if (hr) ctxBits.push(`Nhịp tim ${hr} BPM`);
    if (liveContext.spo2) ctxBits.push(`SpO2 ${liveContext.spo2}%`);
    if (liveContext.missedMedsCount > 0) ctxBits.push(`Còn ${liveContext.missedMedsCount} cữ thuốc chưa uống`);
    if (liveContext.activeJourney) ctxBits.push('Đang bật Hộ tống về nhà');
    if (liveContext.nightShieldActive || liveContext.isNightShieldOn) ctxBits.push('Khiên Đêm đang bật');
    if (nearestAed) ctxBits.push(`Trạm AED gần nhất: ${nearestAed.name} (${nearestAed.distanceKm}km)`);
    if (activeDisaster) ctxBits.push(`Cảnh báo khu vực: ${activeDisaster}`);

    return {
      user,
      userName,
      allergies,
      conditions,
      bloodType,
      medications,
      liveContext,
      nearestAed,
      activeDisaster,
      contextSummary: ctxBits.join(' · '),
    };
  }

  async getProactiveSuggestions(userId, query = {}) {
    const user = userId && mongoose.connection.readyState === 1
      ? await User.findById(userId).lean().catch(() => null)
      : null;
    const userName = user?.fullName ? user.fullName.split(' ').slice(-1)[0] : 'bạn';
    const hour = query.hour != null ? Number(query.hour) : new Date().getHours();
    const mood = String(query.mood || '').toLowerCase();

    let greeting = `Chào ${userName}, hôm nay của bạn thế nào?`;
    let subtitle = 'Tâm sự, soi vết thương, kiểm tra thuốc hay nhờ mình bật nhanh tính năng SafeSolo đều được nhé.';
    let timeSlot = 'DAY';

    if (hour >= 22 || hour < 5) {
      timeSlot = 'LATE_NIGHT';
      greeting = `Khuya rồi ${userName} vẫn thức hả? 🌙`;
      subtitle = 'Nếu khó ngủ hoặc cần bật Khiên Đêm / Hộ tống về nhà, nhắn mình hỗ trợ ngay nhé.';
    } else if (hour >= 5 && hour < 11) {
      timeSlot = 'MORNING';
      greeting = `Chào buổi sáng ${userName}! ☀️`;
      subtitle = 'Bạn muốn điểm danh nhanh, kiểm tra lịch thuốc hay xem tình trạng an toàn hôm nay?';
    } else if (hour >= 18 && hour < 22) {
      timeSlot = 'EVENING';
      greeting = `Tối nay của ${userName} ổn chứ? 🌆`;
      subtitle = 'Đi làm/đi học về mệt rồi, kể mình nghe hoặc để mình bật Hộ tống về nhà giúp bạn nhé.';
    }

    if (mood === 'tired' || mood === 'sick') {
      greeting = `Nghe nói ${userName} đang hơi mệt 🫂`;
      subtitle = 'Mình ở ngay đây — kể triệu chứng để mình tư vấn an toàn hoặc cùng nghỉ ngơi chút nhé.';
    }

    const starters = [
      {
        mode: 'COPILOT',
        label: '✅ Điểm danh an toàn ngay',
        prompt: 'Điểm danh an toàn giúp mình nhé!',
      },
      {
        mode: 'COPILOT',
        label: '🎵 Đổi nhạc chuông & chu kỳ',
        prompt: 'Mở cài đặt nhạc chuông điểm danh giúp mình',
      },
      {
        mode: 'COMPANION',
        label: timeSlot === 'LATE_NIGHT' ? '🌙 Khó ngủ / Bật Khiên Đêm' : '💬 Tâm sự giải tỏa áp lực',
        prompt:
          timeSlot === 'LATE_NIGHT'
            ? 'Khuya rồi mình vẫn chưa ngủ được, trò chuyện với mình chút và gợi ý bật Khiên Đêm nhé?'
            : 'Hôm nay mình thấy hơi mệt và áp lực khi sống một mình, mình muốn tâm sự chút.',
      },
      {
        mode: 'WOUND',
        label: '📷 Soi & sơ cứu vết thương',
        prompt: 'Mình vừa bị trầy xước / đứt tay nhẹ, nhờ SoloCare hướng dẫn cách rửa và băng bó an toàn.',
      },
      {
        mode: 'MEDICATION',
        label: '💊 Kiểm tra thuốc & dị ứng',
        prompt: 'Mình đang hơi sốt và đau đầu, với hồ sơ dị ứng của mình thì dùng thuốc gì an toàn?',
      },
    ];

    return {
      timeSlot,
      greeting,
      subtitle,
      starters,
    };
  }

  async _callGeminiStructured({ systemPrompt, prompt, history, imageBase64, imageMimeType }) {
    const apiKey = (process.env.GEMINI_API_KEY || '').trim();
    if (!apiKey || apiKey.includes('your_')) return null;

    const contents = [];
    for (const h of history.slice(-6)) {
      contents.push({
        role: h.role === 'assistant' ? 'model' : 'user',
        parts: [{ text: h.content }],
      });
    }

    const userParts = [{ text: prompt }];
    if (imageBase64) {
      const cleaned = imageBase64.replace(/^data:image\/\w+;base64,/, '').trim();
      if (cleaned) {
        userParts.push({
          inline_data: {
            mime_type: imageMimeType || 'image/jpeg',
            data: cleaned,
          },
        });
      }
    }
    contents.push({ role: 'user', parts: userParts });

    const model = process.env.GEMINI_MODEL || 'gemini-2.5-flash';
    const url = `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`;
    try {
      const controller = new AbortController();
      const timer = setTimeout(() => controller.abort(), 12000);
      const resp = await fetch(url, {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'x-goog-api-key': apiKey,
        },
        body: JSON.stringify({
          system_instruction: { parts: [{ text: systemPrompt }] },
          contents,
          generationConfig: {
            temperature: 0.55,
            maxOutputTokens: 1000,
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

      try {
        const parsed = JSON.parse(rawText);
        if (parsed && typeof parsed.reply === 'string' && parsed.reply.trim()) {
          return parsed;
        }
      } catch (_) {
        // If Gemini returned plain text instead of strict JSON, still preserve reply cleanly
        return { reply: rawText };
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  async chat(userId, payload = {}) {
    const cleanUserId = String(userId || 'anonymous');
    const requestedMode = String(payload.mode || '').toUpperCase();
    const mode = ['COMPANION', 'WOUND', 'MEDICATION', 'COPILOT'].includes(requestedMode)
      ? requestedMode
      : 'COMPANION';
    const rawMessage = String(payload.message || '').trim();
    const imageBase64 = typeof payload.imageBase64 === 'string' ? payload.imageBase64 : '';
    const imageMimeType = String(payload.imageMimeType || 'image/jpeg');

    if (!rawMessage && !imageBase64) {
      const err = new Error('Vui lòng nhập nội dung hoặc đính kèm ảnh vết thương');
      err.statusCode = 400;
      throw err;
    }

    const effectiveMessage =
      rawMessage || 'Nhờ SoloCare quan sát giúp vết thương trong ảnh này và hướng dẫn sơ cứu an toàn.';

    const enriched = await this._loadEnrichedMedicalAndEnvContext(cleanUserId, payload);
    const savedImageUrl = imageBase64 ? await saveBase64WoundImage(imageBase64, imageMimeType) : null;

    const isDbReady = mongoose.connection.readyState === 1;
    let recentHistory = [];
    let userTurn = null;

    if (isDbReady) {
      recentHistory = await SoloCareChatLog.find({ userId: cleanUserId })
        .sort({ createdAt: -1 })
        .limit(8)
        .lean();
      recentHistory.reverse();

      userTurn = await SoloCareChatLog.create({
        userId: cleanUserId,
        role: 'user',
        mode,
        content: effectiveMessage,
        imageUrl: savedImageUrl,
        contextSummary: enriched.contextSummary,
      });
    }

    // Deterministic baseline (triage + DrugShield allergy + interactive UI actions)
    const structured = buildStructuredFallback({
      message: effectiveMessage,
      mode,
      hasImage: Boolean(imageBase64),
      userName: enriched.userName,
      allergies: enriched.allergies,
      conditions: enriched.conditions,
      medications: enriched.medications,
      liveContext: enriched.liveContext,
      nearestAed: enriched.nearestAed,
    });

    const lang = String(enriched.liveContext?.language || 'vi').toLowerCase() === 'en' ? 'English' : 'Tiếng Việt';
    const systemPrompt =
      `Bạn là SoloCare AI 3.0 — người bạn đồng hành ấm áp, trợ lý sơ cứu ban đầu và trợ lý điều khiển thông minh của ứng dụng an toàn cá nhân SafeSolo.\n` +
      `Ngôn ngữ trả lời: ${lang}. Xưng hô gần gũi, chân thành, rõ ràng, không khô khan.\n` +
      `Chế độ hiện tại: ${mode}.\n` +
      `Hồ sơ y tế thật (đã giải mã): Tên=${enriched.userName}, Nhóm máu=${enriched.bloodType || 'Chưa rõ'}, Dị ứng=${enriched.allergies || 'Chưa khai báo'}, Bệnh nền=${enriched.conditions || 'Chưa khai báo'}, Thuốc đang dùng=${enriched.medications || 'Chưa khai báo'}.\n` +
      `Ngữ cảnh thời gian thực: ${enriched.contextSummary || 'Bình thường'}.\n` +
      `TRẢ VỀ DUY NHẤT JSON HỢP LỆ theo schema:\n` +
      `{\n` +
      `  "reply": "Câu trả lời chuyên môn, ấm áp, rành mạch (dùng **đậm** gọn nhẹ, đánh số bước 1. 2. 3. nếu sơ cứu)",\n` +
      `  "triageLevel": "NONE | GREEN_HOME_CARE | YELLOW_SEE_DOCTOR_24H | RED_CALL_115_NOW",\n` +
      `  "triageTitle": "Nhãn mức độ ngắn hoặc chuỗi rỗng",\n` +
      `  "allergyWarning": "Cảnh báo dị ứng/thuốc nếu có hoặc chuỗi rỗng",\n` +
      `  "careChecklist": ["Bước ngắn 1", "Bước ngắn 2"],\n` +
      `  "contraindications": ["Điều tuyệt đối KHÔNG làm 1", "Điều tuyệt đối KHÔNG làm 2"],\n` +
      `  "followUpSuggestions": ["Gợi ý 1", "Gợi ý 2"],\n` +
      `  "voiceProfile": "EMERGENCY_CPR | CALM_REASSURANCE | CLINICAL_FIRST_AID | MEDICATION_PHARMACIST | STEALTH_SAFETY | GENERAL_CARE",\n` +
      `  "clinicalDomain": "CARDIAC_CPR | STROKE_BEFAST | BLEEDING_TRAUMA | BURN_CARE | CHOKING_HEIMLICH | ANAPHYLAXIS | FRACTURE | POISONING | MEDICATION_SAFETY | PANIC_BREATHING | PERSONAL_SECURITY | GENERAL_CARE",\n` +
      `  "spokenScript": "Kịch bản giọng đọc tiếng Việt tự nhiên 2–4 câu theo văn phong chuyên môn y tế/an toàn (KHÔNG Markdown, KHÔNG emoji, đọc số cấp cứu 115 thành một một năm)",\n` +
      `  "protocolReference": "Tên chuẩn y khoa tham chiếu (VD: Chuẩn AHA 2025 / Bộ Y tế VN / DrugShield)",\n` +
      `  "suggestBreathing": false,\n` +
      `  "suggest115": false,\n` +
      `  "actions": [{ "type": "CHECK_IN_NOW|OPEN_RINGTONE_SETTINGS|OPEN_SCHEDULE_SETTINGS|SET_GRACE_HOURS|TOGGLE_DARK_MODE|TOGGLE_NIGHT_SHIELD|START_SAFETY_TIMER|START_LIVE_JOURNEY|TRIGGER_FAKE_CALL|OPEN_SAFEPOINTS_MAP|OPEN_CPR_COACH|OPEN_DRUG_SHIELD|OPEN_FIRST_AID|OPEN_MEDICAL_PROFILE|OPEN_SETTINGS|CALL_115|TRIGGER_SOS", "label": "Nhãn nút ngắn", "subtitle": "Mô tả 1 dòng", "params": {} }]\n` +
      `}\n` +
      `Nguyên tắc an toàn: Nếu ảnh vết thương hoặc triệu chứng nguy kịch (máu phun, khó thở, bỏng sâu rộng, bất tỉnh, đột quỵ, hóc dị vật) -> đặt triageLevel="RED_CALL_115_NOW", suggest115=true, voiceProfile="EMERGENCY_CPR". Luôn đối chiếu DỊ ỨNG & THUỐC đang dùng, nêu rõ chống chỉ định (KHÔNG LÀM) và viết spokenScript thật dễ nghe khi phát TTS.`;

    const llmJson = await this._callGeminiStructured({
      systemPrompt,
      prompt: effectiveMessage,
      history: recentHistory,
      imageBase64: imageBase64 || null,
      imageMimeType,
    });

    // Merge LLM structured result with deterministic safety floor (never downgrade RED triage or allergy warnings)
    const validTriage = ['NONE', 'GREEN_HOME_CARE', 'YELLOW_SEE_DOCTOR_24H', 'RED_CALL_115_NOW'];
    const triageRank = { NONE: 0, GREEN_HOME_CARE: 1, YELLOW_SEE_DOCTOR_24H: 2, RED_CALL_115_NOW: 3 };

    const llmTriage = validTriage.includes(llmJson?.triageLevel) ? llmJson.triageLevel : structured.triageLevel;
    const finalTriage = triageRank[llmTriage] >= triageRank[structured.triageLevel] ? llmTriage : structured.triageLevel;
    const finalReply = (llmJson?.reply && String(llmJson.reply).trim()) || structured.reply;
    const finalAllergyWarning = structured.allergyWarning || String(llmJson?.allergyWarning || '').trim();
    const finalTriageTitle =
      finalTriage === structured.triageLevel && structured.triageTitle
        ? structured.triageTitle
        : String(llmJson?.triageTitle || structured.triageTitle || '');
    const finalChecklist =
      Array.isArray(llmJson?.careChecklist) && llmJson.careChecklist.length > 0
        ? llmJson.careChecklist.map(String).slice(0, 5)
        : structured.careChecklist;
    const finalFollowUps =
      Array.isArray(llmJson?.followUpSuggestions) && llmJson.followUpSuggestions.length > 0
        ? llmJson.followUpSuggestions.map(String).slice(0, 3)
        : structured.followUpSuggestions;
    const finalSuggest115 = Boolean(structured.suggest115 || llmJson?.suggest115 || finalTriage === 'RED_CALL_115_NOW');
    const preSuggestBreathing = Boolean(structured.suggestBreathing || llmJson?.suggestBreathing);

    const clinicalVoice = inferClinicalVoiceMetadata({
      message: effectiveMessage,
      mode,
      triageLevel: finalTriage,
      allergyWarning: finalAllergyWarning,
      suggestBreathing: preSuggestBreathing,
      suggest115: finalSuggest115,
      reply: finalReply,
    });
    const finalSuggestBreathing = Boolean(
      preSuggestBreathing || clinicalVoice.clinicalDomain === 'PANIC_BREATHING',
    );
    const rawLlmProfile = String(llmJson?.voiceProfile || '').toUpperCase();
    const finalVoiceProfile =
      finalTriage === 'RED_CALL_115_NOW' || finalSuggest115
        ? 'EMERGENCY_CPR'
        : VALID_VOICE_PROFILES.has(rawLlmProfile)
          ? rawLlmProfile
          : clinicalVoice.voiceProfile;
    const finalClinicalDomain =
      String(llmJson?.clinicalDomain || '').trim() || clinicalVoice.clinicalDomain;
    const finalSpokenScript =
      String(llmJson?.spokenScript || '').trim() || clinicalVoice.spokenScript;
    const finalProtocolReference =
      String(llmJson?.protocolReference || '').trim() || clinicalVoice.protocolReference;
    const finalContraindications =
      Array.isArray(llmJson?.contraindications) && llmJson.contraindications.length > 0
        ? [...new Set([...clinicalVoice.contraindications, ...llmJson.contraindications.map(String)])].slice(0, 4)
        : clinicalVoice.contraindications;

    // Merge sanitized LLM actions with deterministic inferred actions (deduplicated)
    const mergedActions = [];
    const seenTypes = new Set();
    const rawLlmActions = Array.isArray(llmJson?.actions) ? llmJson.actions : [];
    for (const a of [...rawLlmActions, ...(structured.actions || [])]) {
      const t = String(a?.type || '').toUpperCase();
      if (!VALID_ACTION_TYPES.has(t) || seenTypes.has(t)) continue;
      seenTypes.add(t);
      mergedActions.push({
        type: t,
        label: String(a.label || t).slice(0, 60),
        subtitle: String(a.subtitle || '').slice(0, 120),
        params: a.params && typeof a.params === 'object' ? a.params : {},
        destructive: t === 'CALL_115' || t === 'TRIGGER_SOS' || Boolean(a.destructive),
      });
      if (mergedActions.length >= 3) break;
    }

    let assistantTurn = null;
    if (isDbReady) {
      assistantTurn = await SoloCareChatLog.create({
        userId: cleanUserId,
        role: 'assistant',
        mode,
        content: finalReply,
        triageLevel: finalTriage,
        triageTitle: finalTriageTitle,
        allergyWarning: finalAllergyWarning,
        careChecklist: finalChecklist,
        contraindications: finalContraindications,
        followUpSuggestions: finalFollowUps,
        voiceProfile: finalVoiceProfile,
        clinicalDomain: finalClinicalDomain,
        spokenScript: finalSpokenScript,
        protocolReference: finalProtocolReference,
        suggestBreathing: finalSuggestBreathing,
        suggest115: finalSuggest115,
        actions: mergedActions,
        contextSummary: enriched.contextSummary,
      });
    }

    return {
      userMessage: userTurn,
      assistantMessage: assistantTurn,
      reply: finalReply,
      imageUrl: savedImageUrl,
      usedLlm: Boolean(llmJson),
      triageLevel: finalTriage,
      triageTitle: finalTriageTitle,
      allergyWarning: finalAllergyWarning,
      careChecklist: finalChecklist,
      contraindications: finalContraindications,
      followUpSuggestions: finalFollowUps,
      voiceProfile: finalVoiceProfile,
      clinicalDomain: finalClinicalDomain,
      spokenScript: finalSpokenScript,
      protocolReference: finalProtocolReference,
      suggestBreathing: finalSuggestBreathing,
      suggest115: finalSuggest115,
      actions: mergedActions,
      contextSummary: enriched.contextSummary,
    };
  }

  async getHistory(userId, limit = 40) {
    if (mongoose.connection.readyState !== 1) return [];
    const safeLimit = Math.max(1, Math.min(100, Number(limit || 40)));
    const rows = await SoloCareChatLog.find({ userId: String(userId) })
      .sort({ createdAt: -1 })
      .limit(safeLimit)
      .lean();
    return rows.reverse();
  }

  async clearHistory(userId) {
    if (mongoose.connection.readyState !== 1) return { deletedCount: 0 };
    const res = await SoloCareChatLog.deleteMany({ userId: String(userId) });
    return { deletedCount: Number(res.deletedCount || 0) };
  }
}

const serviceInstance = new SoloCareAiService();
serviceInstance._internals = {
  checkDrugAndAllergyConflict,
  inferUiActions,
  buildStructuredFallback,
};

module.exports = serviceInstance;
