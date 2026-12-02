const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const User = require('../models/User');
const SoloCareChatLog = require('../models/SoloCareChatLog');

const WOUND_UPLOAD_DIR = path.join(__dirname, '../../uploads/wounds');
if (!fs.existsSync(WOUND_UPLOAD_DIR)) {
  fs.mkdirSync(WOUND_UPLOAD_DIR, { recursive: true });
}

function saveBase64WoundImage(imageBase64, mimeType = 'image/jpeg') {
  if (!imageBase64 || typeof imageBase64 !== 'string') return null;
  const cleaned = imageBase64.replace(/^data:image\/\w+;base64,/, '').trim();
  if (!cleaned || cleaned.length > 6 * 1024 * 1024) return null;
  const ext = mimeType.includes('png') ? '.png' : '.jpg';
  const filename = `wound-${Date.now()}-${crypto.randomBytes(4).toString('hex')}${ext}`;
  const fullPath = path.join(WOUND_UPLOAD_DIR, filename);
  fs.writeFileSync(fullPath, Buffer.from(cleaned, 'base64'));
  return `/uploads/wounds/${filename}`;
}

function checkAllergyConflict(text, allergiesText) {
  const lowerQuery = String(text || '').toLowerCase();
  const rawAllergies = String(allergiesText || '').trim();
  if (!rawAllergies || rawAllergies.toLowerCase().includes('chưa')) return '';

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
      (lowerAllergen.includes('penicillin') || lowerAllergen.includes('amoxicillin')) &&
      (lowerQuery.includes('amox') || lowerQuery.includes('augmentin') || lowerQuery.includes('kháng sinh'))
    ) {
      return `CẢNH BÁO DỊ ỨNG KHÁNG SINH: Bạn dị ứng "${allergen}" — tránh nhóm Penicillin/Amoxicillin/Augmentin. Hãy hỏi bác sĩ nhóm thay thế an toàn.`;
    }
    if (
      (lowerAllergen.includes('nsaid') || lowerAllergen.includes('ibuprofen') || lowerAllergen.includes('aspirin')) &&
      (lowerQuery.includes('ibuprofen') || lowerQuery.includes('aspirin') || lowerQuery.includes('giảm đau'))
    ) {
      return `CẢNH BÁO DỊ ỨNG NSAID: Bạn có tiền sử dị ứng "${allergen}". Tránh Ibuprofen/Aspirin, cân nhắc Paracetamol đúng liều nếu không dị ứng.`;
    }
  }
  return '';
}

function buildStructuredFallback({ message, mode, hasImage, userName, allergies, conditions }) {
  const lower = String(message || '').toLowerCase();
  const allergyWarning = checkAllergyConflict(message, allergies);

  // 1. Red-flag life-threatening detection across ALL modes
  const isRedFlag =
    lower.includes('chảy máu thành tia') ||
    lower.includes('máu phun') ||
    lower.includes('không cầm được máu') ||
    lower.includes('khó thở') ||
    lower.includes('sốc phản vệ') ||
    lower.includes('đau thắt ngực') ||
    lower.includes('gãy xương hở') ||
    lower.includes('bất tỉnh') ||
    lower.includes('ngất') ||
    lower.includes('tự làm đau') ||
    lower.includes('không muốn sống');

  if (isRedFlag) {
    return {
      reply:
        `🚨 **${userName} ơi, đây là dấu hiệu NGUY KỊCH cần hỗ trợ y tế ngay lập tức!**\n\n` +
        `1. Bấm nút **GỌI 115** màu đỏ ngay bên dưới hoặc kích hoạt **SOS** để báo cho người thân & Hiệp sĩ gần nhất.\n` +
        `2. Giữ tư thế an toàn (ngồi tựa lưng nếu khó thở; dùng gạc sạch ép chặt trực tiếp lên vết thương nếu đang chảy máu nhiều).\n` +
        `3. Mở chốt cửa chính nếu còn sức để lực lượng cứu hộ tiếp cận nhanh nhất.\n\n` +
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
        'Cần báo thông tin gì cho bác sĩ 115?',
      ],
      suggestBreathing: true,
      suggest115: true,
    };
  }

  // 2. Wound consultation mode (with or without photo)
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
      };
    }

    return {
      reply:
        `🩹 **Hướng dẫn sơ cứu & theo dõi vết thương${hasImage ? ' (đã ghi nhận ảnh đính kèm)' : ''}:**\n\n` +
        `1. **Cầm máu & rửa sạch:** Dùng gạc sạch ép trực tiếp 5–10 phút nếu còn rỉ máu, sau đó rửa sạch bụi bẩn dưới vòi nước sạch hoặc nước muối sinh lý 0.9%.\n` +
        `2. **Sát khuẩn đúng cách:** Dùng **Povidone Iodine** hoặc dung dịch sát khuẩn nhẹ quanh vết thương (tránh đổ cồn 90° trực tiếp vào vết hở sâu gây xót và tổn thương mô).\n` +
        `3. **Băng bảo vệ:** Dùng băng cá nhân hoặc gạc vô khuẩn che kín, thay băng mỗi ngày 1 lần và giữ khô ráo.\n\n` +
        `${allergies ? `🛡️ *Đã đối chiếu hồ sơ dị ứng:* **${allergies}**.\n` : ''}` +
        `📌 *SoloCare chỉ hỗ trợ sơ cứu ban đầu, không thay thế bác sĩ. Nếu vết cắt sâu > 1cm, do vật gỉ sét, hoặc máu không cầm sau 15 phút, hãy đến cơ sở y tế ngay.*`,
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
    };
  }

  // 3. Medication mode
  if (mode === 'MEDICATION' || lower.includes('thuốc') || lower.includes('sốt') || lower.includes('đau đầu') || lower.includes('đau bụng')) {
    return {
      reply:
        `💊 **Tư vấn dùng thuốc an toàn cho ${userName}:**\n\n` +
        `${allergyWarning ? `🚨 **${allergyWarning}**\n\n` : ''}` +
        `• **Hồ sơ đang đối chiếu:** Dị ứng: *${allergies || 'Chưa khai báo'}* · Bệnh nền: *${conditions || 'Chưa khai báo'}*.\n` +
        `• **Hạ sốt / giảm đau nhẹ:** Paracetamol 500mg (cách nhau ít nhất 4–6 giờ, tối đa 4g/24h nếu không bệnh gan và không dị ứng).\n` +
        `• **Bù nước khi sốt / rối loạn tiêu hóa:** Uống Oresol pha đúng tỷ lệ ghi trên gói từng ngụm nhỏ.\n` +
        `• **Lưu ý quan trọng:** Không phối hợp nhiều loại thuốc cảm cúm cùng chứa Paracetamol để tránh quá liều.`,
      triageLevel: allergyWarning ? 'YELLOW_SEE_DOCTOR_24H' : 'GREEN_HOME_CARE',
      triageTitle: allergyWarning ? '🟡 Cảnh báo xung đột dị ứng thuốc' : '🟢 Hướng dẫn an toàn thuốc không kê đơn',
      allergyWarning,
      careChecklist: [
        'Kiểm tra kỹ thành phần hoạt chất trên vỏ thuốc',
        'Uống nhiều nước ấm và nghỉ ngơi đầy đủ',
        'Đi khám nếu sốt cao > 39°C không hạ sau 48h',
      ],
      followUpSuggestions: [
        'Kiểm tra giúp tôi thuốc này có kỵ dị ứng không',
        'Sốt bao nhiêu độ thì cần đi bệnh viện?',
        'Gợi ý đồ ăn nhẹ dễ tiêu khi đang ốm một mình',
      ],
      suggestBreathing: false,
      suggest115: false,
    };
  }

  // 4. Empathetic Companion mode (tâm sự / cô đơn / mất ngủ / áp lực khi sống một mình)
  if (lower.includes('ngủ') || lower.includes('khuya') || lower.includes('trằn trọc')) {
    return {
      reply:
        `🌙 **${userName} ơi, đêm khuya khó ngủ một mình dễ thấy lòng trống trải lắm...**\n\n` +
        `Mình ở đây nghe bạn nói chuyện cùng nhé. Đừng ép bản thân phải ngủ ngay lập tức vì càng cố càng tỉnh táo hơn.\n` +
        `• Thử hạ độ sáng điện thoại, đặt tay lên bụng và làm **3 nhịp thở 4-7-8** ngay thanh công cụ bên dưới.\n` +
        `• Hoặc cứ gõ ra điều gì đang chạy trong đầu bạn lúc này — nói ra được sẽ nhẹ lòng đi phân nửa đó.`,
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
    };
  }

  if (lower.includes('cô đơn') || lower.includes('buồn') || lower.includes('mệt') || lower.includes('áp lực') || lower.includes('stress')) {
    return {
      reply:
        `🫂 **Cảm ơn ${userName} đã chia sẻ thật lòng với mình.**\n\n` +
        `Sống một mình đôi khi rất tự do, nhưng những lúc mệt mỏi hay áp lực ập tới lại thấy chống chếnh hơn bình thường — cảm giác đó hoàn toàn dễ hiểu, bạn không hề yếu đuối đâu.\n\n` +
        `Hôm nay bạn đã cố gắng rất nhiều rồi. Bạn muốn **kể chi tiết chuyện vừa xảy ra**, hay mình cùng bạn **gửi một ảnh Locket nhỏ cho người thân** / **thực hành 1 phút hít thở thả lỏng** nhé?`,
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
    };
  }

  return {
    reply:
      `💚 **Mình đang lắng nghe ${userName} đây!**\n\n` +
      `Bạn có thể tâm sự thoải mái mọi chuyện trong ngày — từ chuyện học tập, công việc, nỗi nhớ nhà lúc sống một mình, cho tới chụp ảnh vết thương hoặc hỏi thuốc an toàn.\n\n` +
      `Hôm nay điều gì đang khiến bạn suy nghĩ nhiều nhất?`,
    triageLevel: 'NONE',
    triageTitle: '',
    allergyWarning: '',
    careChecklist: [],
    followUpSuggestions: [
      'Hôm nay mình hơi mệt và muốn tâm sự chút',
      'Mình bị trầy/bỏng nhẹ, muốn gửi ảnh nhờ xem giúp',
      'Đêm nay hơi khó ngủ, trò chuyện với mình nhé',
    ],
    suggestBreathing: false,
    suggest115: false,
  };
}

class SoloCareAiService {
  async getProactiveSuggestions(userId, query = {}) {
    const user = userId ? await User.findById(userId).lean().catch(() => null) : null;
    const userName = user?.fullName ? user.fullName.split(' ').slice(-1)[0] : 'bạn';
    const hour = query.hour != null ? Number(query.hour) : new Date().getHours();
    const mood = String(query.mood || '').toLowerCase();

    let greeting = `Chào ${userName}, hôm nay của bạn thế nào?`;
    let subtitle = 'Cần người tâm sự, giải tỏa mệt mỏi hay soi nhanh vết thương cứ nhắn mình nhé.';
    let timeSlot = 'DAY';

    if (hour >= 22 || hour < 5) {
      timeSlot = 'LATE_NIGHT';
      greeting = `Khuya rồi ${userName} vẫn thức hả? 🌙`;
      subtitle = 'Nếu khó ngủ hoặc thấy hơi trống trải khi ở một mình, tâm sự vài câu cùng SoloCare nhé.';
    } else if (hour >= 5 && hour < 11) {
      timeSlot = 'MORNING';
      greeting = `Chào buổi sáng ${userName}! ☀️`;
      subtitle = 'Bắt đầu ngày mới nhẹ nhàng — bạn muốn nạp năng lượng hay kiểm tra lịch thuốc/sức khỏe hôm nay?';
    } else if (hour >= 18 && hour < 22) {
      timeSlot = 'EVENING';
      greeting = `Tối nay của ${userName} ổn chứ? 🌆`;
      subtitle = 'Đi làm/đi học về mệt rồi, kể mình nghe hôm nay có gì vui hoặc áp lực không?';
    }

    if (mood === 'tired' || mood === 'sick') {
      greeting = `Nghe nói ${userName} đang hơi mệt 🫂`;
      subtitle = 'Mình ở ngay đây — kể triệu chứng để mình tư vấn an toàn hoặc cùng nghỉ ngơi chút nhé.';
    }

    const starters = [
      {
        mode: 'COMPANION',
        label: timeSlot === 'LATE_NIGHT' ? '🌙 Khó ngủ, tâm sự chút nhé' : '💬 Tâm sự giải tỏa áp lực',
        prompt:
          timeSlot === 'LATE_NIGHT'
            ? 'Khuya rồi mình vẫn chưa ngủ được, ở một mình hơi buồn và suy nghĩ nhiều. Trò chuyện cùng mình chút nhé?'
            : 'Hôm nay mình thấy hơi mệt và áp lực khi sống một mình, mình muốn tâm sự chút.',
      },
      {
        mode: 'WOUND',
        label: '📷 Soi & sơ cứu vết thương',
        prompt: 'Mình vừa bị trầy xước / đứt tay nhẹ, nhờ SoloCare hướng dẫn cách rửa và băng bó an toàn.',
      },
      {
        mode: 'WOUND',
        label: '🔥 Bỏng bô xe / nước sôi',
        prompt: 'Mình lỡ bị bỏng đỏ rát, cần làm gì ngay trong 15 phút đầu?',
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

  async _callGeminiVision({ systemPrompt, prompt, history, imageBase64, imageMimeType }) {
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
          generationConfig: { temperature: 0.65, maxOutputTokens: 900 },
        }),
        signal: controller.signal,
      });
      clearTimeout(timer);
      if (!resp.ok) return null;
      const data = await resp.json();
      const text = data?.candidates?.[0]?.content?.parts?.[0]?.text || '';
      return text.trim() || null;
    } catch (_) {
      return null;
    }
  }

  async chat(userId, payload = {}) {
    const cleanUserId = String(userId || 'anonymous');
    const mode = ['COMPANION', 'WOUND', 'MEDICATION'].includes(String(payload.mode || '').toUpperCase())
      ? String(payload.mode).toUpperCase()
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

    const user = cleanUserId !== 'anonymous' ? await User.findById(cleanUserId).lean().catch(() => null) : null;
    const userName = user?.fullName || payload.userName || 'bạn';
    const allergies =
      payload.medicalContext?.allergies || user?.medicalProfile?.allergies || '';
    const conditions =
      payload.medicalContext?.conditions || user?.medicalProfile?.conditions || '';
    const bloodType =
      payload.medicalContext?.bloodType || user?.medicalProfile?.bloodType || '';

    const savedImageUrl = imageBase64 ? saveBase64WoundImage(imageBase64, imageMimeType) : null;

    // Fetch recent history before saving new turn
    const recentHistory = await SoloCareChatLog.find({ userId: cleanUserId })
      .sort({ createdAt: -1 })
      .limit(8)
      .lean();
    recentHistory.reverse();

    // Save user message turn
    const userTurn = await SoloCareChatLog.create({
      userId: cleanUserId,
      role: 'user',
      mode,
      content: effectiveMessage,
      imageUrl: savedImageUrl,
    });

    // Build baseline structured triage & allergy safety analysis
    const structured = buildStructuredFallback({
      message: effectiveMessage,
      mode,
      hasImage: Boolean(imageBase64),
      userName,
      allergies,
      conditions,
    });

    const systemPrompt =
      `Bạn là SoloCare AI — người bạn tâm sự ấm áp & trợ lý sơ cứu y tế ban đầu cho người sống một mình (SafeSolo).\n` +
      `Chế độ hiện tại: ${mode}.\n` +
      `Hồ sơ người dùng: Tên=${userName}, Nhóm máu=${bloodType || 'Chưa rõ'}, Dị ứng=${allergies || 'Chưa khai báo'}, Bệnh nền=${conditions || 'Chưa khai báo'}.\n` +
      `- Nếu mode=COMPANION: Trò chuyện gần gũi, chân thành, không phán xét, lắng nghe và gợi mở dịu dàng.\n` +
      `- Nếu mode=WOUND (đặc biệt khi có ảnh): Mô tả ngắn nhận xét trực quan thận trọng, đánh số bước sơ cứu 1-2-3 rõ ràng, cảnh báo dấu hiệu đỏ cần gọi 115, luôn nhắc AI không thay thế bác sĩ.\n` +
      `- Nếu mode=MEDICATION: Luôn đối chiếu DỊ ỨNG (${allergies || 'không'}). Cảnh báo đỏ nếu xung đột.\n` +
      `Trả lời bằng tiếng Việt tự nhiên, súc tích, dễ đọc trên di động.`;

    const geminiText = await this._callGeminiVision({
      systemPrompt,
      prompt: effectiveMessage,
      history: recentHistory,
      imageBase64: imageBase64 || null,
      imageMimeType,
    });

    const finalReply = geminiText || structured.reply;

    const assistantTurn = await SoloCareChatLog.create({
      userId: cleanUserId,
      role: 'assistant',
      mode,
      content: finalReply,
      triageLevel: structured.triageLevel,
      triageTitle: structured.triageTitle,
      allergyWarning: structured.allergyWarning,
      careChecklist: structured.careChecklist,
      followUpSuggestions: structured.followUpSuggestions,
      suggestBreathing: structured.suggestBreathing,
      suggest115: structured.suggest115,
    });

    return {
      userMessage: userTurn,
      assistantMessage: assistantTurn,
      reply: finalReply,
      imageUrl: savedImageUrl,
      usedLlm: Boolean(geminiText),
      triageLevel: structured.triageLevel,
      triageTitle: structured.triageTitle,
      allergyWarning: structured.allergyWarning,
      careChecklist: structured.careChecklist,
      followUpSuggestions: structured.followUpSuggestions,
      suggestBreathing: structured.suggestBreathing,
      suggest115: structured.suggest115,
    };
  }

  async getHistory(userId, limit = 40) {
    const safeLimit = Math.max(1, Math.min(100, Number(limit || 40)));
    const rows = await SoloCareChatLog.find({ userId: String(userId) })
      .sort({ createdAt: -1 })
      .limit(safeLimit)
      .lean();
    return rows.reverse();
  }

  async clearHistory(userId) {
    const res = await SoloCareChatLog.deleteMany({ userId: String(userId) });
    return { deletedCount: Number(res.deletedCount || 0) };
  }
}

module.exports = new SoloCareAiService();
