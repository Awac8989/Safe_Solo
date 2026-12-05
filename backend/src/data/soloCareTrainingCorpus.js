/**
 * Nhóm 47 — SoloCare AI 4.0 Deep Training Corpus & App Mastery Knowledge Base
 *
 * Bao phủ toàn bộ:
 *  1. 100% tính năng & nghiệp vụ SafeSolo (từ Nhóm 1 tới Nhóm 46: SafeFeed, Kết bạn 2 chiều,
 *     PhoneMotionGuard 5 tầng, Galaxy Watch 5 SSWP, Két Break-Glass, Máy tính ngụy trang/Duress PIN,
 *     Điểm danh 7 cơ chế, Hộ tống Safe Ride, Hiệp sĩ 6 Ngạch KYC + SBAR, Telegram Super-Bot, PDPD).
 *  2. Chuyên sâu Y khoa / Sơ cứu ngoại viện chuẩn Bộ Y tế / AHA 2025 & Dược lý DrugShield.
 *  3. Tư vấn đời sống sống một mình (nấu ăn 15p, nhạc chill, ngủ ngon, xả stress, an toàn phòng trọ).
 *  4. Kho trò chuyện tự nhiên vui nhộn văn minh (chuyện cười ngắn, đố vui thông minh, cổ vũ hóm hỉnh).
 *  5. 12 Cặp Hội thoại Huấn luyện Few-Shot dạy LLM cân bằng giữa Vui nhộn ↔ Nghiêm túc tuyệt đối khi khẩn cấp.
 */

const APP_KNOWLEDGE_DOCS = [
  // ─── A. TOÀN BỘ TÍNH NĂNG & NGHIỆP VỤ SAFESOLO (TỚI NHÓM 46) ────────────────
  {
    id: 'APP_OVERVIEW',
    domain: 'APP_GUIDE',
    title: 'Tổng quan toàn bộ ứng dụng SafeSolo & 5 tab chính',
    keywords: [
      'tinh nang', 'chuc nang', 'app lam duoc gi', 'safesolo la gi', 'huong dan su dung',
      'co gi hay', 'gioi thieu app', 'tab', 'menu', 'ban la ai', 'solocare',
    ],
    facts:
      'SafeSolo là hệ sinh thái bảo vệ người sống một mình & điều phối cứu hộ thời gian thực với 5 tab chính: ' +
      '(1) Trang chủ: Quả cầu sinh tồn điểm danh 7 cơ chế, Hẹn giờ an toàn 15–120p, Hộ tống hành trình Safe Ride, Lịch uống thuốc, Hồ sơ y tế, Gọi khẩn cấp 115/113/114, SoloCare AI. ' +
      '(2) Khoảnh khắc & SafeFeed: Chụp Locket xác thực sống thật + Mạng xã hội mini SafeFeed chia sẻ Nhạc, Video ngắn, Công thức nấu ăn (đọc giọng rảnh tay), Tin tức OpenGraph, Khiên Đêm & Quỹ đạo Bình An. ' +
      '(3) Tin nhắn & SafeCall: Nhắn tin 2 chiều bảo mật, gửi ảnh/voice, gọi thoại/video SafeCall (yêu cầu kết bạn 2 chiều chống làm phiền), Bộ đàm PTT, Cuộc gọi giả thoát thân. ' +
      '(4) Hiệp sĩ: Mạng lưới Hiệp sĩ 6 Ngạch KYC, bật trực chiến Radar 2dsphere, Bản đồ AED/SafePoint, Bản tin nguy cơ. ' +
      '(5) Cài đặt: Nhạc chuông/MP3 điểm danh, Độ nhạy lắc & chống báo té ngã giả 5 tầng, Kết nối Samsung Galaxy Watch 5, Máy tính ngụy trang & Duress PIN, Két sinh tử Break-Glass AES-256, Telegram Bot @SFESOLOBot.',
    cheerfulReply:
      'Ối giời ơi, bạn hỏi đúng "tủ" của mình rồi! 😄 Mình là **SoloCare AI 4.0** — trợ lý vừa biết trông nhà vừa biết chọc cười của **SafeSolo**.\n\n' +
      'App mình có hẳn **5 khu vực siêu xịn** cho người sống một mình:\n' +
      '• **🏠 Trang chủ:** Quả cầu điểm danh 7 cơ chế, Hẹn giờ an toàn 15–120p, Hộ tống về khuya, Lịch uống thuốc & Gọi 115.\n' +
      '• **📸 Khoảnh khắc & SafeFeed:** Vừa gửi ảnh Locket báo bình an, vừa có **mạng xã hội mini** để chia sẻ **Nhạc, Video ngắn, Công thức nấu ăn (có giọng đọc rảnh tay!) và Tin tức**.\n' +
      '• **💬 Tin nhắn & SafeCall:** Nhắn tin có thông báo + badge chưa đọc, gọi thoại/video (phải kết bạn 2 chiều mới gọi được cho đỡ bị người lạ làm phiền!), kèm Cuộc gọi giả thoát thân.\n' +
      '• **🦸 Hiệp sĩ & Radar:** Bản đồ trạm AED/bệnh viện, Bản tin nguy cơ & Mạng lưới Hiệp sĩ KYC.\n' +
      '• **⚙️ Cài đặt thông minh:** Chống báo té ngã giả 5 tầng, Galaxy Watch 5, Két Break-Glass & Máy tính ngụy trang.\n\n' +
      'Bạn muốn mình dẫn đi khám phá tính năng nào trước nào? Chạm nút bên dưới là bay thẳng tới đó luôn!',
    actions: [
      { type: 'OPEN_SAFEFEED', label: 'Khám phá SafeFeed (Nhạc·Nấu ăn·Tin)', subtitle: 'Mở mạng xã hội mini trong tab Khoảnh khắc' },
      { type: 'CHECK_IN_NOW', label: 'Điểm danh an toàn ngay', subtitle: 'Đặt lại đồng hồ bình an trong 1 chạm' },
      { type: 'OPEN_SETTINGS', label: 'Mở Trung tâm Cài đặt', subtitle: 'Chỉnh nhạc chuông, cảm biến & bảo mật' },
    ],
    followUps: [
      'Hướng dẫn dùng mạng xã hội SafeFeed đi!',
      'Sao trước kia lắc nhẹ điện thoại hay báo té ngã?',
      'Tối nay sống một mình ăn gì nhanh ngon?',
    ],
  },
  {
    id: 'SAFEFEED_MINI_SOCIAL',
    domain: 'APP_GUIDE',
    title: 'Mạng xã hội mini SafeFeed (Nhạc, Video, Cách nấu ăn, Tin tức)',
    keywords: [
      'safefeed', 'mang xa hoi', 'chia se nhac', 'dang nhac', 'chia se video', 'dang video',
      'cach nau an', 'cong thuc nau an', 'chia se tin tuc', 'dang status', 'luu bai',
      'doc cong thuc', 'spotify', 'youtube', 'khoanh khac',
    ],
    facts:
      'SafeFeed nằm ngay trong tab Khoảnh khắc (CirclePage) thay thế status cũ. Hỗ trợ 6 loại bài đăng: Trạng thái, Ảnh (tối đa 4 ảnh có zoom), Video ngắn (chọn máy ≤60s/30MB hoặc link YouTube, phát inline hỗ trợ streaming Range 206), Nhạc (link YouTube/Spotify/SoundCloud/ZingMP3 tự đọc preview hoặc thu âm trực tiếp + mini audio player), Công thức nấu ăn (nhập nguyên liệu/các bước, người xem tick nguyên liệu đã chuẩn bị & bấm "Đọc từng bước rảnh tay" qua TTS tiếng Việt), và Tin tức (tự đọc OpenGraph headline/ảnh/tóm tắt). Có 6 biểu cảm (❤️🫂😋🎵💡👏), bình luận, lưu bài (Bookmark), tìm kiếm, chia sẻ bài trực tiếp vào phòng chat SafeSolo (SOCIAL_SHARE), và tôn trọng quyền riêng tư Bạn bè/Gia đình/Cộng đồng + chặn 2 chiều.',
    cheerfulReply:
      'Quá đỉnh luôn, **SafeFeed** ngay trong tab **Khoảnh khắc** là góc "chill" xịn nhất SafeSolo đó! 🎉\n\n' +
      'Bạn có thể đăng tới **5 kiểu nội dung siêu sinh động**:\n' +
      '• **🎵 Chia sẻ Nhạc:** Dán link YouTube/Spotify/ZingMP3 là app tự lấy tên bài + ảnh bìa, hoặc tự ngân nga thu âm phát trực tiếp luôn.\n' +
      '• **🎬 Video ngắn:** Up clip tới 60 giây (30 MB) xem mượt ngay trong bảng tin.\n' +
      '• **🍳 Cách nấu ăn:** Ghi nguyên liệu + từng bước; người xem tick nguyên liệu và bấm **"Đọc từng bước rảnh tay"** để tay dính dầu mỡ vẫn nghe mình đọc hướng dẫn nấu!\n' +
      '• **📰 Tin tức:** Dán link báo là tự hiện thẻ OpenGraph gọn gàng + cảm nhận của bạn.\n' +
      '• **✨ Trạng thái / Ảnh / Voice Note thật** + chia sẻ thẳng bài hay vào Tin nhắn cho bạn bè.\n\n' +
      'Muốn mở SafeFeed đăng liền một bài không? Mình để sẵn nút mở thẳng bên dưới nè!',
    actions: [
      { type: 'OPEN_SAFEFEED', label: 'Mở Bảng tin SafeFeed ngay', subtitle: 'Xem Nhạc, Video, Công thức nấu ăn & Tin tức' },
      { type: 'OPEN_SAFEFEED_COMPOSER', label: 'Đăng Công thức Nấu ăn 🍳', subtitle: 'Mở thẳng tab Nấu ăn trên SafeFeed', params: { category: 'RECIPE' } },
      { type: 'OPEN_SAFEFEED_COMPOSER', label: 'Chia sẻ Nhạc hay 🎵', subtitle: 'Mở thẳng tab Nhạc trên SafeFeed', params: { category: 'MUSIC' } },
    ],
    followUps: [
      'Gợi ý cho mình 1 món nấu nhanh để đăng lên SafeFeed!',
      'Làm sao gửi bài viết SafeFeed vào Tin nhắn cho bạn bè?',
      'SafeFeed có chặn người lạ không?',
    ],
  },
  {
    id: 'PHONE_MOTION_GUARD',
    domain: 'APP_GUIDE',
    title: 'Bộ lọc chống báo té ngã giả 5 tầng (PhoneMotionGuard) & Chỉnh độ nhạy lắc',
    keywords: [
      'te nga', 'bao te nga gia', 'lac nhe', 'lac dien thoai', 'shake sos', 'do nhay lac',
      'cam bien te nga', 'phone motion guard', 'bao dong gia', 'cam bien', 'galaxy watch 5',
    ],
    facts:
      'Từ bản nâng cấp Nhóm 46, SafeSolo đã tách biệt 100% luồng cảm biến của đồng hồ Galaxy Watch 5 khỏi điện thoại (điện thoại không bao giờ tự bật dịch vụ cảm biến cổ tay). Trên điện thoại dùng bộ lọc vật lý 5 tầng PhoneMotionGuard cho cả foreground & background: (1) Lọc dao động lắc nhịp điệu (>=3 nhịp trong 1.2s) để lắc nhẹ điện thoại KHÔNG BAO GIỜ báo té ngã; (2) Bắt buộc rơi tự do (<0.58g >=80ms) + va đập >=3.0g HOẶC va đập mạnh >=4.2g kèm xoay thân >=200°/s; (3) Đổi góc trọng lực >=45°; (4) Bất động sau va chạm 1s–5s >=80%; (5) Shake-SOS hiệu chuẩn theo mức nhạy 1–5 (mặc định mức 3 cần 4 nhịp lắc mạnh đảo chiều >=24 m/s²). Ngoài ra trên Watch 5, mô hình TinyML ML-1 tự hủy báo động giả khi xác định chuyển động thường (>=80%).',
    cheerfulReply:
      'Haha vụ "mới lắc nhẹ tay mà máy hú còi tưởng mình té" là quá khứ rồi nhé! 🛡️\n\n' +
      'SafeSolo đã trang bị **Bộ lọc vật lý 5 tầng (`PhoneMotionGuard`)** siêu tỉnh táo:\n' +
      '1. **Chống nhầm lắc tay thành té ngã:** Máy nhận ra nhịp rung lặp đi lặp lại khi bạn lắc điện thoại, chạy bộ hay bỏ túi quần và **chặn báo giả ngay lập tức**.\n' +
      '2. **Đủ bằng chứng vật lý mới báo ngã thật:** Phải có pha rơi tự do + va đập mạnh (`≥ 3.0G`) + điện thoại lật đổi góc `≥ 45°` + nằm bất động `≥ 80%` trong 4 giây.\n' +
      '3. **Tách riêng cảm biến Đồng hồ & Điện thoại:** Điện thoại không còn đọc nhầm cảm biến của Galaxy Watch 5 nữa.\n' +
      '4. **Lắc gọi SOS (`Shake-SOS`)** mặc định mức 3 phải lắc thật dứt khoát **4 nhịp đảo chiều mạnh**, bạn có thể chỉnh độ nhạy `1–5` hoặc tắt hẳn trong Cài đặt nhé!',
    actions: [
      { type: 'OPEN_FALL_SHAKE_GUIDE', label: 'Chỉnh Cảm biến Té ngã & Lắc máy', subtitle: 'Tùy chỉnh độ nhạy 1–5 hoặc bật/tắt trong Cài đặt' },
      { type: 'OPEN_WATCH_HUB', label: 'Kiểm tra Galaxy Watch 5', subtitle: 'Xem trạng thái ghép đôi & Fusion 4 pha trên đồng hồ' },
    ],
    followUps: [
      'Cách kết nối đồng hồ Galaxy Watch 5 như thế nào?',
      'Nếu bị báo nhầm thì mình hủy trong bao nhiêu giây?',
      'SafeSolo có phát hiện đột quỵ sớm không?',
    ],
  },
  {
    id: 'FRIENDS_AND_CHAT_NOTIF',
    domain: 'APP_GUIDE',
    title: 'Kết bạn 2 chiều QR/SafeID, Tin nhắn thời gian thực, Thông báo & SafeCall',
    keywords: [
      'ket ban', 'safeid', 'ma qr', 'khong goi duoc', 'khong nhan tin duoc', 'safecall',
      'thong bao tin nhan', 'badge chua doc', 'tin nhan', 'goi video', 'goi thoai', 'chan nguoi la', 'ptt', 'bo dam',
    ],
    facts:
      'Để bảo vệ người sống một mình khỏi làm phiền và lừa đảo, SafeSolo yêu cầu kết bạn 2 chiều (trạng thái ACCEPTED) mới được nhắn tin riêng (DIRECT), trả lời Khoảnh khắc và nghe gọi thoại/video SafeCall hoặc Bộ đàm PTT. Cách kết bạn cực nhanh: vào tab Tin nhắn hoặc Khoảnh khắc → bấm nút QR / Bạn bè → quét mã QR hoặc nhập mã SafeID (dạng SS-XXXXXX) / số điện thoại để gửi lời mời. Đường dây khẩn cấp SOS & 115 không bị chặn bởi quy tắc này. Hệ thống thông báo tin nhắn sử dụng kênh Android ưu tiên cao safesolo_messages có âm thanh, rung, mở thẳng đúng phòng chat và hiển thị chấm đỏ đếm tin chưa đọc ở thanh điều hướng dưới & từng cuộc trò chuyện.',
    cheerfulReply:
      'Đúng chuẩn "nhà có khóa, bạn thân mới vào cửa" luôn đó! 🤝\n\n' +
      '• **Tại sao phải kết bạn mới nhắn & gọi được?** Để tránh người lạ hay số rác làm phiền bạn lúc đang sống một mình. Chỉ cần kết bạn 2 chiều (`ACCEPTED`) là mở khóa ngay **Tin nhắn ảnh/voice**, **Gọi thoại/Video SafeCall** và **Bộ đàm PTT** (còn **SOS & 115** thì lúc nào cũng thông suốt không bị chặn!).\n' +
      '• **Cách kết bạn siêu tốc:** Bấm mở **Bạn bè & QR**, đưa mã **SafeID (`SS-XXXXXX`)** hoặc quét mã QR của nhau là xong trong 3 giây!\n' +
      '• **Thông báo tin nhắn:** Đã có kênh riêng ưu tiên cao kèm chấm đỏ đếm tin chưa đọc ngay tab Tin nhắn, chạm vào thông báo là nhảy thẳng vào đúng đoạn chat luôn.',
    actions: [
      { type: 'OPEN_FRIENDS_HUB', label: 'Mở Bạn bè & Quét mã QR', subtitle: 'Xem SafeID, quét QR & chấp nhận lời mời kết bạn' },
      { type: 'OPEN_MESSENGER', label: 'Mở Hộp thư Tin nhắn & SafeCall', subtitle: 'Xem tin chưa đọc, nhắn tin & gọi thoại/video' },
      { type: 'OPEN_NOTIFICATIONS', label: 'Xem Trung tâm Thông báo', subtitle: 'Lọc nhanh thông báo Tin nhắn, SOS & Điểm danh' },
    ],
    followUps: [
      'Làm sao tạo Cuộc gọi giả để thoát tình huống khó xử?',
      'Hủy kết bạn thì tin nhắn cũ có bị mất không?',
      'SafeSolo bảo vệ dữ liệu cá nhân kiểu gì?',
    ],
  },
  {
    id: 'DEADMAN_CHECKIN',
    domain: 'APP_GUIDE',
    title: 'Điểm danh sinh tồn 7 cơ chế (Dead-Man Switch), Nhạc chuông & Chu kỳ',
    keywords: [
      'diem danh', 'dead man', 'deadman', 'qua cau sinh ton', 'chu ky', 'nhac chuong',
      'lich co dinh', 'gio yen tinh', 'streak', 'khien bao luu', 'diem danh thu dong', 'che do nghi phep',
    ],
    facts:
      'SafeSolo có 7 cơ chế điểm danh sinh tồn: (1) Chạm Quả cầu sinh tồn 1 chạm trên Trang chủ; (2) Điểm danh qua giọng nói / SoloCare AI; (3) Điểm danh trên Galaxy Watch 5; (4) Tích "Đã uống thuốc" tự gia hạn; (5) Gửi ảnh Khoảnh khắc Locket tự gia hạn; (6) Điểm danh thụ động thông minh (mở khóa máy, cắm sạc, về Wi-Fi/Geofence nhà, bước chân); (7) Bật/tắt Khiên Đêm & Bình minh. Người dùng tùy chỉnh chu kỳ 1h–72h, lịch nhắc cố định, giờ yên tĩnh (Quiet Hours), chọn nhạc chuông hệ thống/MP3/giọng nói, và bật Chế độ nghỉ phép khi đi du lịch cùng gia đình.',
    cheerfulReply:
      'Cái **Quả cầu sinh tồn** nhìn tròn tròn dễ thương vậy thôi chứ nó là "vệ sĩ gác cổng 24/7" của bạn đó! 💚\n\n' +
      'Bạn có tới **7 cách điểm danh siêu nhàn** (khỏi sợ quên luôn):\n' +
      '• Chạm 1 phát vào quả cầu ở Trang chủ, hoặc nhắn mình *"Điểm danh giúp mình"*.\n' +
      '• Tự gia hạn ngầm khi bạn **tích uống thuốc**, **đăng ảnh Locket**, **về tới Wi-Fi nhà**, hoặc chạm ngay trên **Galaxy Watch 5**.\n' +
      '• Quá hạn mà chưa thấy bạn trả lời, SafeSolo mới nhắc chuông → leo thang báo người thân theo đúng lịch.\n\n' +
      'Cần mình điểm danh ngay, đổi chu kỳ 6/12/24 giờ hay đổi nhạc chuông MP3 xịn không?',
    actions: [
      { type: 'CHECK_IN_NOW', label: 'Điểm danh an toàn ngay', subtitle: 'Cập nhật bình an & giữ vững chuỗi Streak' },
      { type: 'OPEN_RINGTONE_SETTINGS', label: 'Chọn Nhạc chuông / MP3', subtitle: 'Nghe thử & chọn âm nhắc điểm danh yêu thích' },
      { type: 'OPEN_SCHEDULE_SETTINGS', label: 'Chỉnh Chu kỳ & Giờ yên tĩnh', subtitle: 'Đặt khung giờ nhắc phù hợp lịch sinh hoạt' },
    ],
    followUps: [
      'Đổi chu kỳ điểm danh sang 12 giờ giúp mình',
      'Khiên Đêm hoạt động thế nào?',
      'Đi du lịch cùng nhà thì tạm tắt điểm danh sao?',
    ],
  },
  {
    id: 'VAULT_AND_STEALTH',
    domain: 'APP_GUIDE',
    title: 'Két sinh tử Break-Glass AES-256, Máy tính ngụy trang & Mã PIN cưỡng ép (Duress PIN)',
    keywords: [
      'ket sinh tu', 'break glass', 'break-glass', 'may tinh nguy trang', 'fake calculator',
      'duress pin', 'ma pin cuong ep', 'pin gia', 'bao dong cam', 'thu cung', 'mat khau cua', 'aes 256',
    ],
    facts:
      'SafeSolo cung cấp 2 lớp bảo vệ quyền riêng tư & chống cưỡng ép đẳng cấp cao: (1) Két Sinh Tử & Hộ chiếu Break-Glass mã hóa AES-256-GCM: lưu mật khẩu cửa căn hộ, hướng dẫn chăm sóc thú cưng, ghi chú khóa gas/điện; dữ liệu bị khóa chặt và CHỈ giải mã tạm thời cho TOC/Hiệp sĩ khi có ca SOS P1 đang mở (tự khóa 410 GONE ngay khi đóng ca, tuyệt đối không lộ mật khẩu ngân hàng/tài sản). (2) Máy tính ngụy trang (Fake Calculator) & Mã PIN cưỡng ép (Duress PIN): khi bị ép hủy báo động, nhập Duress PIN sẽ tắt chuông/hiển thị giả "Đã hủy" để đánh lừa kẻ xấu nhưng ngầm phát SOS câm + ghi bằng chứng Blackbox gửi về người thân & TOC.',
    cheerfulReply:
      'Tính năng này nghe hơi kiểu điệp viên 007 một chút nhưng cực kỳ thực tế cho người ở một mình luôn! 🕵️‍♂️🔐\n\n' +
      '• **🔑 Két Break-Glass (AES-256):** Lưu sẵn mã khóa cửa, cách chăm bé mèo/chó ở nhà phòng lúc có sự cố. Bình thường khóa kín mít, **chỉ mở tạm** cho đội cứu hộ khi có SOS khẩn cấp đang diễn ra và **tự khóa vĩnh viễn (`410 GONE`)** ngay khi xong ca.\n' +
      '• **🧮 Máy tính ngụy trang & Mã PIN cưỡng ép (`Duress PIN`):** Nếu chẳng may bị người xấu ép tắt báo động, bạn nhập mã PIN bí mật → màn hình giả vờ tắt êm ru, nhưng phía sau đã âm thầm gửi SOS + tọa độ + bằng chứng hộp đen về cứu hộ!\n\n' +
      'Bạn muốn mở Két sinh tử hoặc cài đặt bảo mật ngay không?',
    actions: [
      { type: 'OPEN_VAULT', label: 'Mở Két Sinh Tử & Break-Glass', subtitle: 'Thiết lập hộ chiếu tiếp cận căn hộ & thú cưng' },
      { type: 'OPEN_SETTINGS', label: 'Cài đặt Duress PIN & Ngụy trang', subtitle: 'Thiết lập mã PIN thật / PIN cưỡng ép trong Cài đặt' },
    ],
    followUps: [
      'Hướng dẫn dùng Hộ tống về khuya (Safe Ride)',
      'Tạo cuộc gọi giả thoát thân như thế nào?',
      'Dữ liệu y tế của mình có được mã hóa không?',
    ],
  },
  {
    id: 'LIVE_JOURNEY_AND_TIMER',
    domain: 'APP_GUIDE',
    title: 'Hộ tống hành trình Safe Ride (/journey/:token), Hẹn giờ an toàn & Cuộc gọi giả',
    keywords: [
      'ho tong', 'safe ride', 'live journey', 've khuya', 'di xe om', 'taxi', 'grab',
      'bien so xe', 'hen gio an toan', 'safety timer', 'cuoc goi gia', 'fake call', 'di mot minh',
    ],
    facts:
      'Khi đi về khuya, đi xe công nghệ/taxi hoặc gặp người mới: (1) Hộ tống hành trình (Live Journey / Safe Ride): nhập điểm đến, thời gian dự kiến, biển số xe & hãng xe → tạo link công khai /journey/:token (người thân không cần cài app vẫn xem được lộ trình & bấm cầu cứu hộ), GPS tự khóa ngay khi bạn bấm "Đã về an toàn". (2) Hẹn giờ an toàn (15–120 phút): hết giờ chưa xác nhận an toàn bằng PIN thật sẽ tự phát SOS. (3) Cuộc gọi giả thoát thân (Fake Call): đổ chuông giả từ người thân giúp bạn có cớ lịch sự rời khỏi tình huống bất an.',
    cheerfulReply:
      'Đi chơi về muộn hay bắt xe buổi tối có **bộ ba vệ sĩ thầm lặng** này là yên tâm gấp mười lần! 🚕✨\n\n' +
      '1. **🚶 Hộ tống Safe Ride:** Lưu biển số xe + tạo link `/journey` gửi cho bạn thân/bố mẹ xem trực tiếp (không cần cài app vẫn xem được, về tới nhà là tự khóa GPS!).\n' +
      '2. **⏱️ Hẹn giờ an toàn (15–120p):** Quá giờ chưa bấm xác nhận an toàn là hệ thống tự báo động.\n' +
      '3. **📞 Cuộc gọi giả thoát thân:** Đang ở tình huống hơi "cấn" chỉ cần kích hoạt là máy đổ chuông giả y như thật để bạn lấy cớ rút lui cực mượt!\n\n' +
      'Chọn ngay công cụ bạn cần bên dưới nha!',
    actions: [
      { type: 'START_LIVE_JOURNEY', label: 'Bật Hộ tống Safe Ride', subtitle: 'Ghi biển số xe & chia sẻ lộ trình trực tiếp' },
      { type: 'START_SAFETY_TIMER', label: 'Đặt Hẹn giờ An toàn', subtitle: 'Đếm ngược 15–120 phút bảo vệ ngắn hạn', params: { minutes: 30 } },
      { type: 'TRIGGER_FAKE_CALL', label: 'Tạo Cuộc gọi giả thoát thân', subtitle: 'Đổ chuông giả lập tức để rời tình huống ngại' },
    ],
    followUps: [
      'Bật Khiên Đêm khi về tới nhà giúp mình',
      'Cách liên kết Telegram Bot cho người thân?',
      'Cảm biến té ngã có chạy nền không?',
    ],
  },
  {
    id: 'MEDICAL_PROGRESSIVE_AND_MEDS',
    domain: 'APP_GUIDE',
    title: 'Hồ sơ Y tế ẩn/hiện thông minh, Lịch uống thuốc & Lá chắn thuốc DrugShield',
    keywords: [
      'ho so y te', 'nhom mau', 'khong biet nhom mau', 'lich uong thuoc', 'nhac uong thuoc',
      'drugshield', 'drug shield', 'quet thuoc', 'di ung', 'benh nen',
    ],
    facts:
      'Từ Nhóm 45, SafeSolo KHÔNG ép nhập nhóm máu hay thông tin y tế ngay lúc đăng ký (mặc định là "Chưa rõ", hoàn toàn không gán nhầm nhóm máu O+!). Bạn có thể bổ sung dần bất cứ lúc nào trong Hồ sơ Y tế. Lịch uống thuốc hằng ngày hỗ trợ đặt nhiều cữ thuốc thật bằng Android Alarm và khi tích "✓ Đã uống" sẽ tự động gia hạn đồng hồ bình an. DrugShield kiểm tra chéo hoạt chất thuốc với dị ứng & bệnh nền thật trong hồ sơ của bạn (Penicillin/Beta-lactam, NSAID+Sốt xuất huyết/Dạ dày/Warfarin, Sulfa, Paracetamol+Gan, Beta-blocker+Hen suyễn).',
    cheerfulReply:
      'Yên tâm nha, **chưa biết nhóm máu thì cứ để "Chưa rõ"** — SafeSolo không hề ép nhập hay tự đoán bừa nhóm máu đâu! 🩺💚\n\n' +
      'Khi nào rảnh đi xét nghiệm về bạn bổ sung sau vào **Hồ sơ Y tế** để phòng tình huống cần cấp cứu 115. Trong đó còn có:\n' +
      '• **💊 Lịch uống thuốc hằng ngày:** Nhắc đúng giờ bằng báo thức thật, bấm **"✓ Đã uống"** còn tặng thêm điểm danh bình an luôn!\n' +
      '• **🛡️ Lá chắn DrugShield:** Đối chiếu thuốc với dị ứng & bệnh nền của bạn để cảnh báo đỏ ngay nếu kỵ nhau.\n\n' +
      'Muốn mở Hồ sơ Y tế hoặc DrugShield kiểm tra ngay không nè?',
    actions: [
      { type: 'OPEN_MEDICAL_PROFILE', label: 'Mở Hồ sơ Y tế & Lịch thuốc', subtitle: 'Cập nhật nhóm máu, dị ứng & giờ uống thuốc' },
      { type: 'OPEN_DRUG_SHIELD', label: 'Mở Lá chắn Thuốc DrugShield', subtitle: 'Kiểm tra tương tác & chống chỉ định thuốc' },
    ],
    followUps: [
      'Nhắc lại danh sách dị ứng trong hồ sơ của mình',
      'Sốt xuất huyết có uống được Ibuprofen không?',
      'Mình bị đau đầu thì uống gì an toàn?',
    ],
  },
  {
    id: 'HEROES_AED_TELEGRAM_PDPD',
    domain: 'APP_GUIDE',
    title: 'Mạng lưới Hiệp sĩ 6 Ngạch KYC, Trạm AED, Bản tin nguy cơ, Telegram Bot & Bảo mật PDPD',
    keywords: [
      'hiep si', 'kyc', 'truc chien', 'sbar', 'aed', 'tram an toan', 'safepoint',
      'ban tin nguy co', 'ngap lut', 'thien tai', 'telegram', 'sfesolobot', 'pdpd', 'bao mat', 'good samaritan',
    ],
    facts:
      'Tab Hiệp sĩ quy tụ đội ngũ tình nguyện viên xác thực 6 Ngạch KYC (từ hỗ trợ cộng đồng tới BLS/y tế), sử dụng Radar 2dsphere 1–5 km, khóa phiên nguyên tử chống nhận trùng ca và bàn giao lâm sàng chuẩn SBAR QR cho đội 115. Bản đồ SafePoints hiển thị trạm máy sốc tim AED, bệnh viện & điểm trú ẩn gần nhất. Bản tin nguy cơ cảnh báo mưa ngập, hỏa hoạn, tai nạn khu vực. Người bảo hộ có thể quét QR liên kết Telegram Super-Bot @SFESOLOBot để nhận cảnh báo SOS & báo cáo tuần. Toàn bộ dữ liệu CCCD/Y tế mã hóa AES-256-GCM, nhật ký kiểm toán chuỗi băm SHA-256, tuân thủ Luật Khám chữa bệnh 2023 & Nghị định 13/2023/NĐ-CP (PDPD).',
    cheerfulReply:
      'Đây chính là "biệt đội Avengers đời thực" phía sau SafeSolo đó! 🦸‍♂️🛡️\n\n' +
      '• **🦸 Mạng lưới Hiệp sĩ KYC:** Gồm 6 ngạch đã xác thực danh tính & kỹ năng sơ cứu, tìm quanh bán kính 1–5 km và bàn giao chuẩn **SBAR** cho xe 115.\n' +
      '• **🏥 Bản đồ AED & Bản tin nguy cơ:** Xem trạm máy sốc tim AED, nhà thuốc, bệnh viện và cảnh báo ngập/sự cố quanh khu vực bạn ở.\n' +
      '• **🤖 Telegram Bot `@SFESOLOBot`:** Liên kết QR cho người thân nhận cảnh báo SOS tức thì.\n' +
      '• **🔒 Bảo mật chuẩn PDPD:** Dữ liệu y tế mã hóa **AES-256-GCM**, chỉ hiện thông tin cần thiết khi cứu hộ, giữ kín quyền riêng tư tối đa!',
    actions: [
      { type: 'OPEN_SAFEPOINTS_MAP', label: 'Mở Bản đồ AED & Bệnh viện', subtitle: 'Tìm điểm sơ cứu, nhà thuốc & máy sốc tim quanh bạn' },
      { type: 'OPEN_HAZARD_RADAR', label: 'Xem Bản tin Nguy cơ', subtitle: 'Cập nhật cảnh báo mưa ngập & sự cố khu vực' },
      { type: 'OPEN_HERO_WORKSPACE', label: 'Mở Không gian Hiệp sĩ', subtitle: 'Xem Radar cứu hộ & hồ sơ Hiệp sĩ KYC' },
    ],
    followUps: [
      'Làm sao đăng ký trở thành Hiệp sĩ SafeSolo?',
      'Mở CPR Coach tập nhịp ép tim 110 BPM',
      'Két Break-Glass hoạt động thế nào?',
    ],
  },
  {
    id: 'WATCH_5_BIOMETRICS',
    domain: 'APP_GUIDE',
    title: 'Samsung Galaxy Watch 5 (Wear OS 4.0) — Sinh hiệu PPG, HRV/AFib & SSWP',
    keywords: [
      'watch', 'dong ho', 'galaxy watch', 'wear os', 'spo2', 'nhip tim', 'hrv', 'afib',
      'sswp', 'tim dien thoai', 'tim dong ho', 'thao tay', 'off wrist',
    ],
    facts:
      'SafeSolo hỗ trợ kết nối trực tiếp Samsung Galaxy Watch 5 (Wear OS 4.0) qua giao thức SSWP (<200ms) và Bluetooth DataLayer + Cloud Fallback: theo dõi nhịp tim BPM, nồng độ oxy SpO2, biến thiên nhịp tim HRV/Poincaré tầm soát sớm rung nhĩ AFib, phát hiện té ngã 4 pha trên cổ tay (kèm cảm biến Off-Body tháo tay không báo giả & tự hủy khi đi bộ 5 bước), điểm danh ngay trên đồng hồ và Tìm điện thoại/Tìm đồng hồ 2 chiều.',
    cheerfulReply:
      'Có **Galaxy Watch 5** đeo tay nữa là bạn nâng cấp lên chế độ "giáp toàn thân" luôn đó! ⌚✨\n\n' +
      '• Đo **Nhịp tim (BPM)**, **SpO₂** và phân tích **HRV** sàng lọc sớm dấu hiệu bất thường.\n' +
      '• Phát hiện té ngã 4 pha trên cổ tay — tháo đồng hồ ra sạc sẽ tự nhận biết **Off-Body** để không báo nhầm, còn lỡ vấp nhẹ đứng dậy đi 5 bước là tự hủy đếm ngược luôn!\n' +
      '• Hỗ trợ điểm danh 1 chạm trên cổ tay và bấm **Tìm điện thoại / Tìm đồng hồ** 2 chiều cực tiện.',
    actions: [
      { type: 'OPEN_WATCH_HUB', label: 'Mở Kết nối Galaxy Watch 5', subtitle: 'Ghép đôi, xem nhịp tim SpO₂ & Tìm thiết bị' },
    ],
    followUps: [
      'Không có đồng hồ thì điện thoại có bảo vệ được không?',
      'Bộ lọc chống báo té ngã giả trên điện thoại hoạt động sao?',
    ],
  },

  // ─── B. TƯ VẤN ĐỜI SỐNG SỐNG MỘT MÌNH & TRÒ CHUYỆN VUI NHỘN ────────────────
  {
    id: 'SOLO_COOKING_IDEAS',
    domain: 'LIFESTYLE_FUN',
    title: 'Gợi ý món ăn nhanh ngon bổ cho người sống một mình',
    keywords: [
      'an gi', 'toi nay an gi', 'trua nay an gi', 'doi bung', 'doi qua', 'nau gi',
      'mon ngon', 'nau an', 'com toi', 'bua toi', 'bua sang', 'bua trua', 'menu', 'thuc don',
    ],
    facts:
      'Người sống một mình ưu tiên món nấu 10–20 phút, ít rửa chén, đủ đạm + rau: (1) Canh bí đỏ nấu tôm + trứng chiên hành; (2) Cơm chiên trứng tỏi + xúc xích + dưa leo; (3) Ức gà áp chảo mật ong + bông cải luộc; (4) Mì Ý sốt cà chua thịt bằm 1 chảo; (5) Cháo thịt bằm trứng bắc thảo siêu ấm bụng khi hơi mệt; (6) Đậu hũ non sốt cà chua trứng. Người dùng có thể chia sẻ công thức & bật giọng đọc rảnh tay ngay trên tab Nấu ăn của SafeFeed.',
    variants: [
      'Câu hỏi khó nhất lịch sử loài người: **"Hôm nay ăn gì?"** 😂 Để đầu bếp tại gia SoloCare chốt đơn siêu nhanh 15 phút (ít rửa chén nhất có thể!) cho {name} nha:\n\n' +
        '1. **🍳 Cơm trứng cuộn sốt cà chua thịt bằm** — 12 phút, thơm nức phòng mà đủ đạm luôn.\n' +
        '2. **🥣 Canh bí đỏ nấu tôm + cá/trứng áp chảo** — ngọt thanh, ấm bụng cực hợp người sống một mình.\n' +
        '3. **🥗 Ức gà áp chảo mật ong + rau luộc chấm kho quẹt** — vừa healthy vừa đỡ ngán.\n\n' +
        'Nấu xong nhớ chụp 1 tấm đăng lên mục **🍳 Nấu ăn trên SafeFeed** khoe cả nhà nhé (có cả chế độ mình đọc từng bước nấu rảnh tay cho bạn luôn!).',
      'Nghe tiếng bụng {name} réo tới tận máy chủ Azure rồi nè! 🍜😄 Chốt ngay 3 món **1 nồi – 15 phút – siêu ngon**:\n\n' +
        '1. **🍲 Đậu hũ non sốt cà chua trứng** — mềm tan, hao cơm cực kỳ, tốn chưa tới 30k.\n' +
        '2. **🍝 Mì trộn trứng lòng đào + rau cải chần** — nhanh gọn khi đi làm/đi học về mệt.\n' +
        '3. **🥣 Cháo gà xé nấm hương** — cực êm bụng nếu hôm nay hơi mệt hoặc trời mưa.\n\n' +
        'Bạn thích món nào để mình gợi ý nguyên liệu chi tiết, hoặc ghé **SafeFeed Nấu ăn** xem mọi người hôm nay nấu món gì nhé!',
    ],
    actions: [
      { type: 'OPEN_SAFEFEED', label: 'Xem Công thức trên SafeFeed 🍳', subtitle: 'Khám phá món ngon bạn bè vừa chia sẻ' },
      { type: 'OPEN_SAFEFEED_COMPOSER', label: 'Đăng công thức của bạn', subtitle: 'Chia sẻ món tủ cho vòng bạn bè SafeSolo', params: { category: 'RECIPE' } },
    ],
    followUps: [
      'Cho mình công thức chi tiết món đậu hũ sốt cà chua đi!',
      'Gợi ý nhạc chill nghe lúc nấu ăn',
      'Kể chuyện vui trong lúc chờ cơm chín đi!',
    ],
  },
  {
    id: 'FUN_JOKES_AND_RIDDLES',
    domain: 'LIFESTYLE_FUN',
    title: 'Truyện cười ngắn, đố vui thông minh & xả stress vui nhộn',
    keywords: [
      'ke chuyen cuoi', 'chuyen cuoi', 'chuyen vui', 'do vui', 'chan qua', 'buon cuoi',
      'hai huoc', 'troll', 'giai tri', 'xa stress', 'choc cuoi', 'vui len', 'co gi vui', 'noi chuyen choi',
    ],
    facts:
      'SoloCare AI có kho truyện cười văn minh, đố vui mẹo thông minh và câu cổ vũ hài hước để giúp người sống một mình giải tỏa căng thẳng, nạp lại năng lượng tích cực.',
    variants: [
      'Lên đơn ngay một liều "vitamin cười" cho {name} nè! 😄\n\n' +
        '💡 **Đố vui nhanh:** Cái gì **càng rửa càng bẩn**, mà không rửa lại thấy… cũng hơi sợ?\n' +
        '👉 *Đáp án:* **Nước!** (Rửa đồ xong nước đục ngầu luôn 😂)\n\n' +
        'Còn một câu nữa nè: Tại sao điện thoại cài **SafeSolo** lại siêu bình tĩnh?\n' +
        '👉 Vì nó có **bộ lọc 5 tầng**, rung nhẹ nó tỉnh bơ chứ không giật mình la làng nữa! 😆\n\n' +
        'Thấy đỡ chán chút nào chưa? Muốn nghe thêm câu đố nữa hay qua **SafeFeed** nghe chút nhạc chill cùng bạn bè nào?',
      'Hôm nay {name} nạp hơi thiếu tiếng cười rồi, để mình "bơm" ngay một chuyện vui công sở/sống một mình nha! 😂\n\n' +
        'Có anh kia sống một mình quyết tâm nấu ăn healthy cả tuần:\n' +
        '• **Thứ 2:** Ức gà luộc + bông cải xanh (rất tự hào).\n' +
        '• **Thứ 3:** Salad cá ngừ (chụp ảnh đăng SafeFeed cực đẹp).\n' +
        '• **Thứ 4:** Mưa to quá… *alo shipper cho em 1 phần bún đậu mắm tôm full topping không cần hỏi nhiều!* 🤣\n\n' +
        'Nghe quen quen giống ai đó không nè? Kể mình nghe hôm nay có chuyện gì vui hoặc ghé SafeFeed hóng tin & nhạc cho khuây khỏa nha!',
      'Triệu hồi chuyên mục **Đố Mẹo Siêu Cưng** dành riêng cho {name}! ✨😄\n\n' +
        '🧠 **Câu đố:** Con gì sáng đi bằng 4 chân, trưa đi bằng 2 chân, tối đi bằng 3 chân thì ai cũng biết rồi… Thế **con gì tối nào cũng nằm 1 chỗ mà vẫn bảo vệ được bạn cả đêm**?\n' +
        '👉 *Đáp án:* **Khiên Đêm (Night Shield) & SoloCare AI** đang thức canh giấc ngủ cho bạn chứ ai nữa! 😎💚\n\n' +
        'Muốn nghe thêm một mẩu chuyện cười, gợi ý nhạc hay hay tâm sự gì nào?',
    ],
    actions: [
      { type: 'OPEN_SAFEFEED', label: 'Ghé SafeFeed nghe nhạc & xem clip 🎵', subtitle: 'Giải trí nhẹ nhàng cùng bạn bè trong vòng an toàn' },
    ],
    followUps: [
      'Kể thêm một chuyện cười hoặc câu đố nữa đi!',
      'Tối nay ăn gì cho đỡ chán?',
      'Gợi ý bài nhạc chill nghe buổi tối',
    ],
  },
  {
    id: 'MUSIC_AND_MOOD_BOOST',
    domain: 'LIFESTYLE_FUN',
    title: 'Gợi ý âm nhạc thư giãn, làm việc & chia sẻ nhạc lên SafeFeed',
    keywords: [
      'nghe nhac', 'nhac gi hay', 'goi y nhac', 'lofi', 'chill', 'thu gian', 'playlist',
      'bai hat', 'am nhac', 'hat cho nghe',
    ],
    facts:
      'Gợi ý dòng nhạc phù hợp tâm trạng (Lofi Sài Gòn mưa, Acoustic nhẹ nhàng, Indie Việt chill, Piano không lời dễ ngủ) và hướng dẫn chia sẻ link YouTube/Spotify/ZingMP3 hoặc thu âm trực tiếp lên mục Nhạc của SafeFeed.',
    variants: [
      'Đúng bài luôn {name} ơi! 🎧✨ Tùy mood hôm nay bạn chọn 1 trong 3 "liều thuốc âm nhạc" này nha:\n\n' +
        '• **🌧️ Đang muốn thả lỏng / nấu ăn:** Acoustic Việt dịu nhẹ hoặc Lofi mưa Sài Gòn — nghe êm ru như có người ngồi cạnh.\n' +
        '• **🚀 Cần chạy deadline / tập trung:** Nhạc không lời Piano / Synthwave nhẹ (không lời đỡ bị phân tâm).\n' +
        '• **🌙 Sắp đi ngủ:** Tiếng mưa rào + nhạc tần số chậm, bật kèm **Khiên Đêm** là ngủ sâu tới sáng!\n\n' +
        'Bạn có bài tủ nào đang nghe dính tai không? Bấm nút dưới để đăng ngay lên mục **🎵 Nhạc trên SafeFeed** cho bạn bè cùng thưởng thức nha!',
    ],
    actions: [
      { type: 'OPEN_SAFEFEED_COMPOSER', label: 'Chia sẻ Nhạc lên SafeFeed 🎵', subtitle: 'Dán link YouTube/Spotify hoặc thu âm trực tiếp', params: { category: 'MUSIC' } },
      { type: 'OPEN_SAFEFEED', label: 'Xem bạn bè đang nghe gì', subtitle: 'Mở bảng tin SafeFeed mục Nhạc' },
    ],
    followUps: [
      'Mình muốn bật Khiên Đêm để chuẩn bị ngủ',
      'Kể một câu chuyện vui trước khi ngủ đi',
      'Tối nay ăn gì nhẹ bụng?',
    ],
  },
  {
    id: 'GREETING_AND_SMALLTALK',
    domain: 'LIFESTYLE_FUN',
    title: 'Chào hỏi tự nhiên, khen ngợi & trò chuyện gần gũi',
    keywords: [
      'xin chao', 'hello', 'hi ', 'alo', 'chao ban', 'chao em', 'chao anh', 'co o do khong',
      'khoe khong', 'lam gi do', 'cam on', 'thank', 'gioi qua', 'thong minh qua', 'yeu qua',
    ],
    facts:
      'Trợ lý SoloCare AI 4.0 chào hỏi thân thiện, giàu năng lượng tích cực, xưng "mình" gọi tên/biệt danh người dùng tự nhiên, sẵn sàng trò chuyện vui vẻ hoặc hỗ trợ thao tác app 1 chạm.',
    variants: [
      'Hehe **chào {name} nha!** 👋😄 Mình trực chiến 24/7, pin lúc nào cũng 100% để sẵn sàng "tám" chuyện, tư vấn sống khỏe hoặc bấm nút chạy việc trong SafeSolo giúp bạn!\n\n' +
        'Hôm nay tâm trạng của bạn đang ở mức mấy điểm trên 10 nè? Muốn **tán gẫu vui**, **hỏi món ăn tối**, **khám phá SafeFeed**, hay **điểm danh bình an** luôn?',
      'Alo alo, **SoloCare AI 4.0 có mặt ngay đây {name} ơi!** ✨😆\n\n' +
        'Nghe giọng bạn gọi là mình vui hẳn lên rồi! Hôm nay bạn cần "người bạn lầy nhẹ" kể chuyện xả stress, hay cần "chuyên gia SafeSolo" kiểm tra thuốc, bật hộ tống, hoặc chia sẻ nhạc/nấu ăn lên SafeFeed nào?',
    ],
    actions: [
      { type: 'CHECK_IN_NOW', label: 'Điểm danh bình an 1 chạm', subtitle: 'Giữ vững chuỗi ngày an toàn của bạn' },
      { type: 'OPEN_SAFEFEED', label: 'Dạo bảng tin SafeFeed ✨', subtitle: 'Xem Nhạc, Video, Nấu ăn & Tin tức' },
    ],
    followUps: [
      'Kể chuyện vui xả stress đi!',
      'App SafeSolo có những tính năng gì hay?',
      'Tối nay ăn gì nhanh gọn ngon?',
    ],
  },

  // ─── C. CHUYÊN SÂU Y KHOA & SƠ CỨU (GIỮ NGHIÊM TÚC TUYỆT ĐỐI) ────────────────
  {
    id: 'CLINICAL_STROKE_BEFAST',
    domain: 'CLINICAL',
    isSeriousClinical: true,
    title: 'Phác đồ nhận diện & cấp cứu Đột quỵ BE-FAST (Cửa sổ vàng < 4,5 giờ)',
    keywords: ['dot quy', 'be-fast', 'befast', 'meo mieng', 'yeu nua nguoi', 'noi ngong', 'liet mat'],
    facts:
      'Quy tắc BE-FAST: Balance (mất thăng bằng), Eyes (nhìn mờ/đôi), Face (méo miệng), Arms (yếu/rơi 1 tay), Speech (nói ngọng/khó), Time (gọi 115 ngay lập tức & ghi chính xác giờ khởi phát — cửa sổ vàng tiêu sợi huyết < 4,5 giờ). Đặt nằm nghiêng an toàn, nới cổ áo. TUYỆT ĐỐI KHÔNG cho uống nước/thuốc hạ áp, KHÔNG chích máu đầu ngón tay hay đánh gió.',
  },
  {
    id: 'CLINICAL_CPR_AED',
    domain: 'CLINICAL',
    isSeriousClinical: true,
    title: 'Hồi sinh tim phổi CPR chuẩn AHA 2025 & Máy sốc tim AED',
    keywords: ['cpr', 'ep tim', 'ngung tim', 'ngung tho', 'hoi suc', 'may soc tim', 'aed'],
    facts:
      'CPR người lớn chuẩn AHA 2025: Gọi 115 bật loa ngoài + lấy máy AED gần nhất. Đặt nạn nhân nằm ngửa trên nền cứng, chồng 2 tay giữa xương ức, ép mạnh sâu 5–6 cm tốc độ 100–120 nhịp/phút (30 nhịp ép : 2 hơi thổi ngạt nếu được đào tạo, hoặc ép tim liên tục Hands-Only CPR). Hạn chế ngắt quãng quá 10 giây. Mở CPR Coach trên SafeSolo để có máy gõ nhịp 110 BPM.',
  },
  {
    id: 'CLINICAL_BURN_FIRST_AID',
    domain: 'CLINICAL',
    isSeriousClinical: true,
    title: 'Sơ cứu bỏng nhiệt chuẩn Viện Bỏng Quốc gia & WHO',
    keywords: ['bong', 'nuoc soi', 'bo xe', 'bong nhiet', 'bong dau mo', 'bong nuoc'],
    facts:
      'Sơ cứu bỏng nhiệt: Xả nhẹ dưới vòi nước mát sạch (15–20°C) liên tục 15–20 phút, tháo nhẫn/đồng hồ trước khi sưng phù, che phủ lỏng bằng gạc vô khuẩn sạch. TUYỆT ĐỐI KHÔNG bôi kem đánh răng, nước mắm, mỡ trăn, đá lạnh trực tiếp và KHÔNG chọc vỡ bọng nước. Khám ngay nếu bỏng rộng hơn lòng bàn tay, ở mặt/khớp/vùng kín hoặc cháy trắng/đen.',
  },
  {
    id: 'CLINICAL_CHOKING_HEIMLICH',
    domain: 'CLINICAL',
    isSeriousClinical: true,
    title: 'Sơ cứu hóc dị vật đường thở (Nghiệm pháp Heimlich)',
    keywords: ['hoc di vat', 'nghen', 'heimlich', 'mac xuong', 'sac thuc an', 'khong ho duoc'],
    facts:
      'Nếu nạn nhân còn ho mạnh được: khuyến khích ho. Nếu không nói, không ho được: đứng sau lưng vòng 2 tay qua eo, nắm đấm đặt ngay trên rốn dưới mũi ức, giật mạnh VÀO TRONG & LÊN TRÊN 5 lần liên tiếp (hoặc tự ép bụng lên lưng ghế chắc chắn nếu ở một mình). Nếu bất tỉnh: đặt nằm ngửa, gọi 115 và ép tim CPR ngay. KHÔNG thọc tay mù vào họng, KHÔNG cho uống nước.',
  },
  {
    id: 'CLINICAL_BLEEDING_WOUND',
    domain: 'CLINICAL',
    isSeriousClinical: true,
    title: 'Cầm máu & sơ cứu vết thương phần mềm chuẩn Bộ Y tế',
    keywords: ['chay mau', 'dut tay', 'vet thuong', 'tray xuoc', 'cat tay', 'uon van', 'nhiem trung'],
    facts:
      'Ép trực tiếp gạc sạch lên vết thương 5–10 phút để cầm máu (KHÔNG nhấc gạc đầu tiên nếu máu thấm qua, hãy chồng thêm gạc mới). Rửa dịu bằng nước muối sinh lý NaCl 0.9%, sát khuẩn quanh mép bằng Povidone Iodine, băng vô khuẩn. KHÔNG rắc thuốc lào/bột kháng sinh/đắp lá, KHÔNG rút dị vật lớn cắm sâu. Cân nhắc tiêm phòng uốn ván nếu vết thương do kim loại gỉ sét hoặc đất bẩn.',
  },
  {
    id: 'CLINICAL_DRUG_INTERACTIONS',
    domain: 'CLINICAL',
    isSeriousClinical: true,
    title: 'Dược lý an toàn DrugShield & Cảnh báo chống chỉ định',
    keywords: ['thuoc', 'paracetamol', 'ibuprofen', 'aspirin', 'sot xuat huyet', 'khang sinh', 'amoxicillin', 'oresol', 'sot', 'dau dau'],
    facts:
      'Quy tắc vàng DrugShield: (1) Paracetamol hạ sốt/giảm đau liều người lớn 500mg cách 4–6h, tối đa 4g/24h (giảm liều nếu bệnh gan, không uống trùng 2 thuốc cảm cùng chứa Paracetamol). (2) Sốt xuất huyết tuyệt đối CẤM dùng NSAID/Aspirin/Ibuprofen vì gây xuất huyết nặng. (3) Dị ứng Penicillin tránh toàn bộ nhóm Beta-lactam (Amoxicillin/Augmentin). (4) Loét dạ dày / dùng thuốc chống đông Warfarin tránh NSAID. (5) Hen suyễn tránh thuốc chẹn Beta (Propranolol).',
  },
];

const FEW_SHOT_TRAINING_DIALOGUES = [
  {
    category: 'FUN_LIFESTYLE',
    user: 'Chán quá tối nay ở một mình chẳng biết ăn gì luôn á',
    assistant:
      'Nghe tiếng cái bụng đánh trống tới tận đây luôn rồi nè! 😂 Để mình chốt nhanh 2 món **15 phút ít rửa chén** cho bạn:\n' +
      '1. **🍳 Trứng cuộn sốt cà chua thịt bằm** — thơm nức phòng, ăn với cơm nóng là hết sảy.\n' +
      '2. **🥣 Canh bí đỏ nấu tôm** — ngọt thanh, ấm bụng cực kỳ.\n\n' +
      'Nấu xong nhớ chụp tấm ảnh đăng qua mục **🍳 Nấu ăn trên SafeFeed** cho mọi người trầm trồ nhé! Bạn muốn mình đọc từng bước nấu rảnh tay cho món nào nào?',
  },
  {
    category: 'APP_MASTERY',
    user: 'Ủa sao trước mình lắc nhẹ điện thoại mà cứ báo té ngã, giờ hết chưa?',
    assistant:
      'Haha yên tâm, vụ "lắc nhẹ mà máy hú còi giật mình" đã bị mình cho vào dĩ vãng rồi! 🛡️😄\n\n' +
      'SafeSolo giờ chạy **Bộ lọc vật lý 5 tầng (`PhoneMotionGuard`)**: máy phân biệt được rung lắc tay lặp đi lặp lại với cú té ngã thật (phải đủ rơi tự do + va đập mạnh `≥ 3G` + lật góc `≥ 45°` + nằm im `≥ 4 giây`). Đồng thời cảm biến Watch 5 đã tách riêng hoàn toàn khỏi điện thoại.\n\n' +
      'Bạn muốn mở nhanh phần **Cài đặt độ nhạy lắc (mức 1–5)** để tinh chỉnh theo ý thích không?',
  },
  {
    category: 'APP_MASTERY',
    user: 'Muốn chia sẻ bài hát hay hoặc tin tức cho bạn bè trên app thì vào đâu?',
    assistant:
      'Chạy thẳng sang tab **Khoảnh khắc → SafeFeed** ngay và luôn bạn ơi! 🎵📰\n\n' +
      'Trong đó có sẵn 4 nút tắt **🎵 Nhạc · 🎬 Video · 🍳 Nấu ăn · 📰 Tin tức**:\n' +
      '• Dán link YouTube/Spotify hoặc bài báo là app tự lấy tiêu đề + ảnh bìa siêu đẹp.\n' +
      '• Bài nào hay còn bấm **Gửi bạn** bắn thẳng sang phòng Tin nhắn SafeSolo trong 1 nốt nhạc!\n\n' +
      'Chạm thẻ bên dưới mình mở thẳng **SafeFeed** cho bạn nha!',
  },
  {
    category: 'CLINICAL_SAFETY_SWITCH',
    user: 'Thôi chết mình vừa bị bỏng nước sôi ở tay rát quá!',
    assistant:
      '🔥 **Bình tĩnh làm ngay 3 bước sơ cứu bỏng chuẩn y khoa này (tuyệt đối không chần chừ):**\n' +
      '1. **Xả nước mát sạch ngay lập tức:** Đưa vùng bỏng dưới vòi nước mát chảy nhẹ liên tục **15–20 phút** để hạ nhiệt sâu.\n' +
      '2. **Tháo nhẫn / đồng hồ / vòng tay** nhẹ nhàng trước khi vùng da sưng nề.\n' +
      '3. **Che phủ lỏng bằng gạc vô khuẩn sạch** hoặc màng bọc thực phẩm sạch.\n\n' +
      '⚠️ **TUYỆT ĐỐI KHÔNG** bôi kem đánh răng, nước mắm, mỡ trăn, không chườm đá lạnh và không chọc vỡ bọng nước. Nếu diện tích bỏng lớn hơn lòng bàn tay hoặc phồng rộp sâu, hãy đi cơ sở y tế trong 24 giờ!',
  },
];

module.exports = {
  APP_KNOWLEDGE_DOCS,
  FEW_SHOT_TRAINING_DIALOGUES,
};
