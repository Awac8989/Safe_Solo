import 'ai_solocare_service.dart';

/// Kết quả truy hồi tri thức ứng dụng & đời sống từ kho nội bộ SoloCare AI 4.0 (Offline/Instant).
class SoloCareKnowledgeHit {
  final String id;
  final String domain; // APP_GUIDE | LIFESTYLE_FUN
  final String title;
  final String reply;
  final String spokenScript;
  final List<SoloCareUiAction> actions;
  final List<String> followUps;
  final double score;

  const SoloCareKnowledgeHit({
    required this.id,
    required this.domain,
    required this.title,
    required this.reply,
    required this.spokenScript,
    this.actions = const [],
    this.followUps = const [],
    this.score = 0,
  });
}

class _KnowledgeDoc {
  final String id;
  final String domain;
  final String title;
  final List<String> keywords;
  final String expertSummary;
  final String cheerfulReply;
  final List<String> variants;
  final String spokenScript;
  final List<SoloCareUiAction> actions;
  final List<String> followUps;

  const _KnowledgeDoc({
    required this.id,
    required this.domain,
    required this.title,
    required this.keywords,
    required this.expertSummary,
    required this.cheerfulReply,
    this.variants = const [],
    required this.spokenScript,
    this.actions = const [],
    this.followUps = const [],
  });
}

/// Nhóm 47: Kho tri thức chuyên sâu toàn ứng dụng SafeSolo (tới Nhóm 46) + Đời sống sống một mình vui nhộn.
/// Giúp SoloCare AI 4.0 trả lời cực thông minh, am hiểu 100% nghiệp vụ app và trò chuyện tự nhiên
/// ngay cả khi ngoại tuyến hoặc không gọi được LLM.
class SoloCareAppKnowledge {
  SoloCareAppKnowledge._();

  static const List<_KnowledgeDoc> _docs = [
    _KnowledgeDoc(
      id: 'APP_OVERVIEW',
      domain: 'APP_GUIDE',
      title: 'Tổng quan toàn bộ ứng dụng SafeSolo & 5 tab chính',
      keywords: [
        'tinh nang',
        'chuc nang',
        'app lam duoc gi',
        'safesolo la gi',
        'huong dan su dung',
        'co gi hay',
        'gioi thieu app',
        'ban la ai',
        'solocare la ai',
        'app co gi',
      ],
      expertSummary:
          'SafeSolo gồm 5 khu vực chính: (1) Trang chủ: Điểm danh 7 cơ chế, Hẹn giờ an toàn, Hộ tống hành trình, Hồ sơ Y tế & Gọi 115; (2) Khoảnh khắc & SafeFeed: Locket xác thực sống + mạng xã hội mini chia sẻ Nhạc, Video ngắn, Công thức nấu ăn đọc rảnh tay, Tin tức; (3) Tin nhắn & SafeCall: Nhắn tin có thông báo/badge chưa đọc, gọi thoại/video (yêu cầu kết bạn 2 chiều); (4) Hiệp sĩ: Radar 6 Ngạch KYC, Bản đồ AED, Bản tin nguy cơ; (5) Cài đặt: Chống báo té ngã giả 5 tầng, Galaxy Watch 5, Két Break-Glass AES-256 & Máy tính ngụy trang.',
      cheerfulReply:
          'Ối giời ơi, {name} hỏi đúng "tủ" của mình rồi! 😄 Mình là **SoloCare AI 4.0** — trợ lý vừa biết trông nhà vừa biết pha trò của **SafeSolo**.\n\n'
          'App mình có hẳn **5 khu vực siêu xịn** cho người sống một mình:\n'
          '• **🏠 Trang chủ:** Quả cầu điểm danh 7 cơ chế, Hẹn giờ an toàn 15–120p, Hộ tống về khuya, Lịch thuốc & Gọi 115.\n'
          '• **📸 Khoảnh khắc & SafeFeed:** Vừa chụp Locket báo bình an, vừa có **mạng xã hội mini** để chia sẻ **Nhạc, Video ngắn, Công thức nấu ăn (có giọng đọc rảnh tay!) và Tin tức**.\n'
          '• **💬 Tin nhắn & SafeCall:** Nhắn tin có thông báo + chấm đỏ chưa đọc, gọi thoại/video (phải kết bạn 2 chiều mới gọi được cho đỡ bị người lạ làm phiền!), kèm Cuộc gọi giả thoát thân.\n'
          '• **🦸 Hiệp sĩ & Radar:** Bản đồ trạm AED/bệnh viện, Bản tin nguy cơ & Mạng lưới Hiệp sĩ KYC.\n'
          '• **⚙️ Cài đặt thông minh:** Bộ lọc chống báo té ngã giả 5 tầng, Galaxy Watch 5, Két Break-Glass & Máy tính ngụy trang.\n\n'
          '{name} muốn mình dẫn đi khám phá tính năng nào trước nè? Bấm nút bên dưới là bay thẳng tới đó luôn!',
      spokenScript:
          'Hê lô {name}! Mình là SoloCare AI bốn chấm không của Sếp Sô Lô đây! App mình có đủ năm khu vực xịn xò từ điểm danh an toàn, mạng xã hội mini Sếp Phít chia sẻ nhạc nấu ăn tin tức, tới nhắn tin Sếp Côn, bản đồ cấp cứu và chống báo té ngã giả năm tầng luôn nha!',
      actions: [
        SoloCareUiAction(
          type: 'OPEN_SAFEFEED',
          label: 'Khám phá SafeFeed (Nhạc·Nấu ăn·Tin)',
          subtitle: 'Mở mạng xã hội mini trong tab Khoảnh khắc',
        ),
        SoloCareUiAction(
          type: 'CHECK_IN_NOW',
          label: 'Điểm danh an toàn ngay',
          subtitle: 'Đặt lại đồng hồ bình an trong 1 chạm',
        ),
        SoloCareUiAction(
          type: 'OPEN_SETTINGS',
          label: 'Mở Trung tâm Cài đặt',
          subtitle: 'Chỉnh nhạc chuông, cảm biến & bảo mật',
        ),
      ],
      followUps: [
        'Hướng dẫn dùng mạng xã hội SafeFeed đi!',
        'Sao trước kia lắc nhẹ điện thoại hay báo té ngã?',
        'Tối nay sống một mình ăn gì nhanh ngon?',
      ],
    ),
    _KnowledgeDoc(
      id: 'SAFEFEED_MINI_SOCIAL',
      domain: 'APP_GUIDE',
      title: 'Mạng xã hội mini SafeFeed (Nhạc, Video, Cách nấu ăn, Tin tức)',
      keywords: [
        'safefeed',
        'mang xa hoi',
        'chia se nhac',
        'dang nhac',
        'chia se video',
        'dang video',
        'cach nau an',
        'cong thuc nau an',
        'chia se tin tuc',
        'dang status',
        'doc cong thuc',
        'spotify',
        'khoanh khac',
        'bang tin',
      ],
      expertSummary:
          'SafeFeed nằm trong tab Khoảnh khắc (tab 2), hỗ trợ đăng 6 dạng nội dung: Trạng thái, Ảnh (tối đa 4 ảnh), Video ngắn (<=60s/30MB hoặc YouTube), Nhạc (link YouTube/Spotify/ZingMP3 tự lấy preview hoặc thu âm trực tiếp), Công thức nấu ăn (có checklist nguyên liệu & nút Đọc từng bước rảnh tay qua TTS) và Tin tức (tự phân tích OpenGraph). Hỗ trợ 6 biểu cảm, bình luận, lưu bài (Bookmark), lọc danh mục và chia sẻ thẳng vào phòng chat.',
      cheerfulReply:
          'Quá đỉnh luôn, **SafeFeed** ngay trong tab **Khoảnh khắc** là góc "chill" xịn nhất SafeSolo đó {name}! 🎉\n\n'
          'Bạn có thể đăng tới **5 kiểu nội dung siêu sinh động**:\n'
          '• **🎵 Chia sẻ Nhạc:** Dán link YouTube/Spotify/ZingMP3 là app tự lấy tên bài + ảnh bìa, hoặc tự thu âm giọng hát phát trực tiếp luôn.\n'
          '• **🎬 Video ngắn:** Up clip tới 60 giây (30 MB) xem mượt ngay trên bảng tin.\n'
          '• **🍳 Cách nấu ăn:** Ghi nguyên liệu + các bước; người xem tick nguyên liệu và bấm **"Đọc từng bước rảnh tay"** để tay đang xào nấu vẫn nghe mình đọc hướng dẫn!\n'
          '• **📰 Tin tức:** Dán link báo là tự hiện thẻ OpenGraph gọn đẹp kèm cảm nhận của bạn.\n'
          '• **✨ Trạng thái / Ảnh / Chia sẻ thẳng vào Tin nhắn** cho bạn bè thân thiết.\n\n'
          'Muốn mở SafeFeed đăng thử liền một bài không {name}? Mình để sẵn nút bên dưới nè!',
      spokenScript:
          'Sếp Phít trong tab Khoảnh khắc vui lắm nha {name}! Bạn có thể chia sẻ nhạc, đăng video ngắn sáu mươi giây, đăng công thức nấu ăn có giọng đọc từng bước rảnh tay, và chia sẻ tin tức siêu gọn đẹp luôn!',
      actions: [
        SoloCareUiAction(
          type: 'OPEN_SAFEFEED',
          label: 'Mở Bảng tin SafeFeed ngay',
          subtitle: 'Xem Nhạc, Video, Cách nấu ăn & Tin tức',
        ),
        SoloCareUiAction(
          type: 'OPEN_SAFEFEED_COMPOSER',
          label: 'Đăng Công thức Nấu ăn 🍳',
          subtitle: 'Mở thẳng tab Nấu ăn trên SafeFeed',
          params: {'category': 'RECIPE'},
        ),
        SoloCareUiAction(
          type: 'OPEN_SAFEFEED_COMPOSER',
          label: 'Chia sẻ Nhạc hay 🎵',
          subtitle: 'Mở thẳng tab Nhạc trên SafeFeed',
          params: {'category': 'MUSIC'},
        ),
      ],
      followUps: [
        'Gợi ý cho mình 1 món nấu nhanh để đăng SafeFeed!',
        'Làm sao kết bạn để gọi video SafeCall?',
        'SafeSolo có tính năng gì chống báo té ngã giả?',
      ],
    ),
    _KnowledgeDoc(
      id: 'PHONE_MOTION_GUARD',
      domain: 'APP_GUIDE',
      title: 'Bộ lọc chống báo té ngã giả 5 tầng (PhoneMotionGuard) & Chỉnh độ nhạy lắc',
      keywords: [
        'te nga',
        'bao te nga gia',
        'lac nhe',
        'lac dien thoai',
        'lac may',
        'shake sos',
        'do nhay lac',
        'cam bien te nga',
        'phone motion guard',
        'bao dong gia',
      ],
      expertSummary:
          'SafeSolo dùng bộ lọc vật lý 5 tầng PhoneMotionGuard trên điện thoại và tách biệt 100% cảm biến Galaxy Watch 5: (1) Chặn dao động lắc nhịp điệu (>=3 đỉnh trong 1.2s) nên lắc nhẹ không bao giờ báo té ngã; (2) Yêu cầu rơi tự do (<0.58G >=80ms) + va đập >=3.0G hoặc va đập cực mạnh >=4.2G kèm xoay >=200°/s; (3) Đổi góc trọng lực >=45°; (4) Bất động 1–5s >=80%; (5) Shake-SOS theo mức nhạy 1–5 (mặc định mức 3 cần 4 nhịp lắc mạnh đảo chiều).',
      cheerfulReply:
          'Haha vụ "mới lắc nhẹ tay mà máy hú còi tưởng mình té" là dĩ vãng rồi nha {name}! 🛡️\n\n'
          'SafeSolo đã lên đời **Bộ lọc vật lý 5 tầng (`PhoneMotionGuard`)** siêu tỉnh táo:\n'
          '1. **Chống nhầm lắc tay thành té ngã:** Máy nhận ra nhịp rung đều khi bạn lắc điện thoại, đi bộ hay bỏ túi quần và **chặn báo giả ngay lập tức**.\n'
          '2. **Đủ 4 bằng chứng vật lý mới báo ngã thật:** Rơi tự do + va đập mạnh (`≥ 3.0G`) + máy lật đổi góc `≥ 45°` + nằm bất động `≥ 80%` trong 4 giây.\n'
          '3. **Tách riêng cảm biến Đồng hồ & Điện thoại:** Điện thoại không đọc nhầm luồng cảm biến cổ tay của Galaxy Watch 5 nữa.\n'
          '4. **Lắc gọi SOS (`Shake-SOS`)** mặc định mức 3 phải lắc thật dứt khoát 4 nhịp đảo chiều — bạn có thể chỉnh mức `1–5` hoặc tắt trong Cài đặt nhé!',
      spokenScript:
          'Yên tâm nha {name}! Sếp Sô Lô giờ có bộ lọc chống báo ngã giả năm tầng siêu chuẩn rồi! Lắc nhẹ điện thoại hay chạy bộ sẽ không bị báo nhầm nữa, còn độ nhạy lắc khẩn cấp bạn chỉnh được từ mức một tới năm trong Cài đặt nhé!',
      actions: [
        SoloCareUiAction(
          type: 'OPEN_FALL_SHAKE_GUIDE',
          label: 'Chỉnh Cảm biến Té ngã & Lắc',
          subtitle: 'Tùy chỉnh độ nhạy 1–5 hoặc bật/tắt trong Cài đặt',
        ),
        SoloCareUiAction(
          type: 'OPEN_WATCH_HUB',
          label: 'Kiểm tra Galaxy Watch 5',
          subtitle: 'Xem trạng thái ghép đôi & phát hiện ngã cổ tay',
        ),
      ],
      followUps: [
        'Cách kết nối đồng hồ Galaxy Watch 5 như thế nào?',
        'Điểm danh an toàn hoạt động ra sao?',
        'Kể chuyện vui xả stress đi!',
      ],
    ),
    _KnowledgeDoc(
      id: 'FRIENDS_AND_CHAT_NOTIF',
      domain: 'APP_GUIDE',
      title: 'Kết bạn 2 chiều QR/SafeID, Tin nhắn thời gian thực, Thông báo & SafeCall',
      keywords: [
        'ket ban',
        'safeid',
        'ma qr',
        'quet qr',
        'khong goi duoc',
        'khong nhan tin duoc',
        'safecall',
        'thong bao tin nhan',
        'badge chua doc',
        'tin nhan',
        'goi video',
        'goi thoai',
        'bo dam',
      ],
      expertSummary:
          'SafeSolo yêu cầu kết bạn 2 chiều (trạng thái ACCEPTED) qua mã QR, SafeID (SS-XXXXXX) hoặc số điện thoại mới cho phép nhắn tin riêng, gọi thoại/video SafeCall và Bộ đàm PTT nhằm chống người lạ làm phiền. Đường dây cấp cứu 115 & SOS không bị giới hạn. Thông báo tin nhắn chạy kênh Android ưu tiên cao có âm thanh/rung, chạm mở thẳng đúng phòng chat và hiện chấm đỏ chưa đọc.',
      cheerfulReply:
          'Đúng chuẩn "nhà có khóa, bạn thân mới vào cửa" luôn đó {name}! 🤝\n\n'
          '• **Vì sao phải kết bạn mới nghe gọi & nhắn tin được?** Để chặn sạch người lạ gọi làm phiền hay spam khi bạn sống một mình! Riêng SOS khẩn cấp và gọi 115 thì luôn mở 24/7.\n'
          '• **Kết bạn nhanh trong 3 giây:** Bấm nút mở **Trung tâm Bạn bè & QR** bên dưới → đưa mã QR cho bạn quét hoặc nhập mã **SafeID** (dạng `SS-XXXXXX`) / SĐT là xong!\n'
          '• **Thông báo tin nhắn & Badge chưa đọc:** Có tin mới là điện thoại rung + hiện thông báo mở thẳng đúng phòng chat và bật chấm đỏ đếm số tin chưa đọc siêu rõ luôn!',
      spokenScript:
          'Để bảo vệ bạn khỏi người lạ làm phiền, Sếp Sô Lô yêu cầu kết bạn hai chiều qua mã QR hoặc Sếp Ai Đi trước khi nhắn tin và gọi Sếp Côn nha {name}! Có tin mới máy cũng hiện thông báo và chấm đỏ chưa đọc đầy đủ luôn!',
      actions: [
        SoloCareUiAction(
          type: 'OPEN_FRIENDS_HUB',
          label: 'Mở Trung tâm Bạn bè & QR',
          subtitle: 'Quét mã QR hoặc nhập SafeID để kết bạn 2 chiều',
        ),
        SoloCareUiAction(
          type: 'OPEN_MESSENGER',
          label: 'Mở Tin nhắn & SafeCall',
          subtitle: 'Xem tin chưa đọc và gọi thoại/video với bạn bè',
        ),
        SoloCareUiAction(
          type: 'OPEN_NOTIFICATIONS',
          label: 'Xem Trung tâm Thông báo',
          subtitle: 'Kiểm tra lời mời kết bạn & tin nhắn mới',
        ),
      ],
      followUps: [
        'SafeFeed chia sẻ bài viết vào Tin nhắn được không?',
        'Cuộc gọi giả thoát thân hoạt động thế nào?',
        'Bật Khiên Đêm giúp mình!',
      ],
    ),
    _KnowledgeDoc(
      id: 'VAULT_STEALTH_DURESS',
      domain: 'APP_GUIDE',
      title: 'Két Sinh Tử Break-Glass AES-256, Máy tính ngụy trang & Duress PIN',
      keywords: [
        'ket sinh tu',
        'break glass',
        'may tinh nguy trang',
        'stealth',
        'duress pin',
        'pin gia',
        'bao dong cam',
        'ma hoa',
        'di chuc',
        'tai lieu mat',
      ],
      expertSummary:
          'Két Sinh Tử (Break-Glass Vault) mã hóa tài liệu quan trọng bằng AES-256 và chỉ bàn giao chìa khóa cho người thừa kế khi chủ tài khoản quá hạn khẩn cấp nhiều ngày. Máy tính ngụy trang (Stealth Mode) biến app thành máy tính cầm tay thật; nhập PIN thường để mở app, nhập Duress PIN khi bị ép buộc để mở giao diện bình thường nhưng âm thầm phát báo động câm kèm GPS tới người thân.',
      cheerfulReply:
          'Nghe như điệp viên 007 luôn nhưng có thật 100% trong SafeSolo nha {name}! 🕵️‍♂️🔐\n\n'
          '• **Két Sinh Tử (`Break-Glass Vault`):** Lưu giấy tờ y tế, bảo hiểm, lời nhắn mã hóa chuẩn **AES-256** — bình thường khóa kín bưng, chỉ mở khi quá hạn khẩn cấp theo thiết lập của bạn.\n'
          '• **Máy tính ngụy trang (`Stealth Mode`):** Biến SafeSolo thành chiếc máy tính bấm cộng trừ nhân chia như thật!\n'
          '• **Mã PIN khẩn bí mật (`Duress PIN`):** Nếu gặp tình huống bị ép mở máy, nhập mã PIN phụ sẽ giả vờ mở bình thường nhưng **âm thầm phát SOS + GPS** cho người thân ngay lập tức!',
      spokenScript:
          'Két Sinh Tử mã hóa tài liệu cực an toàn, còn Máy tính ngụy trang kèm mã pin khẩn bí mật sẽ âm thầm gửi vị trí cứu hộ khi bạn cần phản ứng kín đáo nha {name}!',
      actions: [
        SoloCareUiAction(
          type: 'OPEN_VAULT',
          label: 'Mở Két Sinh Tử Break-Glass',
          subtitle: 'Quản lý tài liệu mã hóa AES-256',
        ),
        SoloCareUiAction(
          type: 'OPEN_SETTINGS',
          label: 'Cài đặt Máy tính & Duress PIN',
          subtitle: 'Thiết lập ngụy trang & bảo mật trong Cài đặt',
        ),
      ],
      followUps: [
        'Đi về khuya dùng tính năng gì an toàn nhất?',
        'SafeSolo bảo vệ dữ liệu cá nhân (PDPD) ra sao?',
      ],
    ),
    _KnowledgeDoc(
      id: 'GALAXY_WATCH_5',
      domain: 'APP_GUIDE',
      title: 'Đồng hồ Samsung Galaxy Watch 5 (SSWP, SpO2, HRV, AFib, Phát hiện ngã)',
      keywords: [
        'galaxy watch',
        'watch 5',
        'dong ho',
        'wear os',
        'spo2',
        'hrv',
        'afib',
        'sswp',
        'nhip tim dong ho',
        'ket noi dong ho',
      ],
      expertSummary:
          'SafeSolo tích hợp Wear OS gốc cho Samsung Galaxy Watch 5 qua giao thức SSWP: đồng bộ nhịp tim thời gian thực, SpO2, HRV, cảnh báo rung nhĩ AFib sớm, nhận diện té ngã Fusion 4 pha + TinyML ML-1 tự hủy báo giả, và lắc cổ tay / bấm nút đồng hồ phát SOS tức thì.',
      cheerfulReply:
          'Có **Samsung Galaxy Watch 5** ghép đôi với SafeSolo là chuẩn combo "bất khả chiến bại" luôn {name}! ⌚🔥\n\n'
          '• Đo & đồng bộ **Nhịp tim, SpO2, HRV** liên tục qua giao thức **SSWP**.\n'
          '• Phát hiện té ngã cổ tay **Fusion 4 pha kết hợp TinyML** tự lọc chuyển động thường cho cực ít báo giả.\n'
          '• Hỗ trợ cảnh báo nhịp tim bất thường / **AFib** sớm và phát SOS ngay từ cổ tay kể cả khi điện thoại để xa!\n\n'
          'Bấm nút bên dưới để mở Trung tâm Galaxy Watch 5 kiểm tra kết nối ngay nhé!',
      spokenScript:
          'Kết nối đồng hồ Galaxy Watch 5 giúp theo dõi nhịp tim, ô xy máu và phát hiện ngã cực nhạy nhờ trí tuệ nhân tạo TinyML trên cổ tay luôn nha {name}!',
      actions: [
        SoloCareUiAction(
          type: 'OPEN_WATCH_HUB',
          label: 'Mở Trung tâm Galaxy Watch 5',
          subtitle: 'Xem trạng thái kết nối, nhịp tim & SpO2',
        ),
      ],
      followUps: [
        'Điện thoại có đọc nhầm cảm biến của đồng hồ không?',
        'Điểm danh an toàn có mấy cơ chế?',
      ],
    ),
    _KnowledgeDoc(
      id: 'HERO_RADAR_TELEGRAM',
      domain: 'APP_GUIDE',
      title: 'Hiệp sĩ 6 Ngạch KYC, SBAR, Bản tin nguy cơ & Telegram Bot @SFESOLOBot',
      keywords: [
        'hiep si',
        '6 ngach',
        'kyc',
        'sbar',
        'radar',
        'ban tin nguy co',
        'thien tai',
        'ngap lut',
        'telegram',
        'sfesolobot',
        'good samaritan',
      ],
      expertSummary:
          'Mạng lưới Hiệp sĩ Cộng đồng SafeSolo phân 6 Ngạch KYC chuyên môn, sử dụng Radar 2dsphere điều phối người ở gần nhất, cung cấp phiếu bàn giao y tế SBAR chuẩn cho 115 và cam kết miễn trừ thiện nguyện Good Samaritan. Ngoài ra có Bản tin nguy cơ (ngập lụt, bão, cháy) và Telegram Super-Bot @SFESOLOBot nhắn cảnh báo/điểm danh nhanh.',
      cheerfulReply:
          'Đội **Hiệp sĩ SafeSolo** xịn lắm nha {name}! 🦸‍♂️⚡\n\n'
          '• **6 Ngạch KYC bài bản:** Từ sơ cứu y tế, kỹ thuật cứu hộ tới hỗ trợ cộng đồng — xác thực danh tính rõ ràng.\n'
          '• **Radar 2dsphere & Phiếu SBAR:** Khi có SOS, hệ thống gọi ngay Hiệp sĩ gần nhất và lập sẵn phiếu bàn giao **SBAR** để trao cho đội 115 không sót một chi tiết nào.\n'
          '• **Bản tin nguy cơ & Telegram Bot `@SFESOLOBot`:** Cập nhật ngập lụt/thiên tai quanh bạn và gửi cảnh báo tức thì qua Telegram!\n\n'
          'Chạm nút bên dưới để ghé thăm Trung tâm Hiệp sĩ hoặc Bản tin nguy cơ nhé!',
      spokenScript:
          'Mạng lưới Hiệp sĩ Sếp Sô Lô có sáu ngạch xác thực danh tính rõ ràng, kết hợp Radar định vị nhanh, bản tin nguy cơ ngập lụt thiên tai và bot Telegram gửi cảnh báo tức thì luôn nha {name}!',
      actions: [
        SoloCareUiAction(
          type: 'OPEN_HERO_WORKSPACE',
          label: 'Mở Trung tâm Hiệp sĩ',
          subtitle: 'Xem Radar trực chiến 6 Ngạch & SBAR',
        ),
        SoloCareUiAction(
          type: 'OPEN_HAZARD_RADAR',
          label: 'Mở Bản tin Nguy cơ khu vực',
          subtitle: 'Xem cảnh báo ngập lụt, bão & sự cố gần bạn',
        ),
        SoloCareUiAction(
          type: 'OPEN_SAFEPOINTS_MAP',
          label: 'Mở Bản đồ Trạm AED & Bệnh viện',
          subtitle: 'Tìm điểm cứu hộ & máy sốc tim quanh đây',
        ),
      ],
      followUps: [
        'Trạm AED gần mình ở đâu?',
        'SafeSolo có những tính năng gì nổi bật nữa?',
      ],
    ),
    _KnowledgeDoc(
      id: 'SOLO_COOKING_IDEAS',
      domain: 'LIFESTYLE_FUN',
      title: 'Gợi ý món ăn ngon nấu nhanh 10–15 phút cho người sống một mình',
      keywords: [
        'an gi',
        'toi nay an gi',
        'trua nay an gi',
        'doi bung',
        'doi qua',
        'nau gi',
        'mon ngon',
        'bua toi',
        'com toi',
        'thuc don',
        'goi y mon',
      ],
      expertSummary:
          '3 gợi ý bữa ăn cân bằng dinh dưỡng nấu trong 10–15 phút cho 1 người: (1) Cơm trứng cuộn nấm & cải thìa luộc; (2) Miến/mì xào ức gà rau củ ít dầu; (3) Cháo yến mạch thịt bằm trứng lòng đào ấm bụng.',
      cheerfulReply:
          'Đang đói bụng mà nghĩ "hôm nay ăn gì" còn khó hơn giải toán nữa đúng không {name}? 😂🍳',
      variants: [
        'Đang đói bụng mà câu hỏi **"hôm nay ăn gì?"** luôn là đề thi khó nhất vũ trụ đúng không {name}! 😂🍳\n\n'
            'Mình chốt nhanh cho {name} **3 món 15 phút ít rửa chén** siêu đỉnh:\n'
            '1. **🥚 Cơm trứng đúc cà chua hành lá + canh rong biển:** 10 phút là thơm nức phòng, đủ đạm lẫn chất xơ!\n'
            '2. **🍜 Mì trộn ức gà áp chảo sốt mè rang + dưa leo:** Nhanh, đỡ ngán, ăn xong tỉnh cả người.\n'
            '3. **🍲 Đậu hũ non hấp trứng thịt bằm:** Mềm mượt ấm bụng, tối muộn ăn cũng không nặng bụng.\n\n'
            'Nấu xong nhớ chụp 1 tấm đăng công thức lên **SafeFeed** (có giọng đọc rảnh tay!) khoe bạn bè nha {name}!',
        'Bếp trưởng SoloCare nhận đơn của {name} liền đây! 👨‍🍳✨\n\n'
            'Hôm nay thử đổi gió với **combo sống một mình siêu gọn** này xem sao:\n'
            '1. **🥩 Cơm chiên tỏi bơ + bò lúc lắc / xúc xích áp chảo:** Làm 1 chảo duy nhất, khỏi rửa nhiều nồi!\n'
            '2. **🥬 Canh cải thảo cuộn thịt bằm (hoặc nấu suông gừng ấm):** Thanh mát cực kỳ dễ ngủ.\n'
            '3. **🥑 Bánh mì áp chảo trứng ốp la + bơ dầm tiêu:** 7 phút xong ngay nếu hôm nay {name} lười bật bếp lâu!\n\n'
            'Muốn mình mở thẳng mục **Đăng Công thức Nấu ăn trên SafeFeed** để lưu lại bí kíp không nè?',
      ],
      spokenScript:
          'Đừng đau đầu nghĩ tối nay ăn gì nữa nha {name}! Làm ngay cơm trứng cà chua với canh rong biển, hoặc mì trộn ức gà sốt mè rang, vừa ngon vừa mất có mười lăm phút mà lại ít phải rửa chén nữa! Nấu xong đăng lên Sếp Phít khoe liền nhé!',
      actions: [
        SoloCareUiAction(
          type: 'OPEN_SAFEFEED_COMPOSER',
          label: 'Đăng Công thức lên SafeFeed 🍳',
          subtitle: 'Chia sẻ món ngon với giọng đọc từng bước rảnh tay',
          params: {'category': 'RECIPE'},
        ),
        SoloCareUiAction(
          type: 'OPEN_SAFEFEED',
          label: 'Xem món ngon trên SafeFeed',
          subtitle: 'Tham khảo công thức bạn bè vừa chia sẻ',
        ),
      ],
      followUps: [
        'Kể chuyện cười trong lúc chờ nước sôi đi!',
        'Gợi ý nhạc chill vừa nấu ăn vừa nghe nhé!',
        'Món gì dễ tiêu nếu tối nay hơi mệt bụng?',
      ],
    ),
    _KnowledgeDoc(
      id: 'FUN_JOKES_RIDDLES',
      domain: 'LIFESTYLE_FUN',
      title: 'Chuyện cười văn minh & Đố vui thông minh xả stress',
      keywords: [
        'chuyen cuoi',
        'truyen cuoi',
        'ke chuyen vui',
        'chuyen vui',
        'do vui',
        'chan qua',
        'buon chan',
        'xa stress',
        'hai huoc',
        'choc cuoi',
        'cuoi len',
        'vui len',
      ],
      expertSummary:
          'Giải trí nhẹ nhàng bằng chuyện cười ngắn và câu đố vui thông minh giúp kích hoạt hormone tích cực, giảm căng thẳng tinh thần cho người sống một mình.',
      cheerfulReply: 'Sẵn sàng nạp vitamin cười cho {name} liền đây! 😂✨',
      variants: [
        'Nạp liền một liều **"Vitamin Cười 500mg"** không cần kê đơn cho {name} nè! 😄🎉\n\n'
            '**Chuyện nhỏ sống một mình:**\n'
            'Tủ lạnh nhà người sống một mình có 3 thứ bất tử: một nửa củ hành tây từ tháng trước, 4 gói tương ớt xin thêm chưa kịp dùng, và một hộp kem... nhưng mở ra bên trong toàn là **cá kho**! 😂🐟\n\n'
            'Mà thôi, {name} cười một cái cho đời tươi nào! Muốn nghe thêm **1 câu đố vui hack não nhẹ** hay bật nhạc chill lên **SafeFeed** không?',
        'Đố vui siêu dễ thương dành riêng cho {name} đây! 🧠✨\n\n'
            '❓ **Câu hỏi:** Con gì lúc mới sinh đã mang sẵn "nhà riêng", đi đâu cũng không lo quên chìa khóa, lại còn sống cực kỳ thong thả?\n\n'
            '👉 **Đáp án:** Là con **Ốc Sên** (hoặc con Rùa) đó! Còn người sống một mình xịn hơn ốc sên vì có hẳn **SafeSolo & SoloCare AI** canh nhà 24/7 luôn nè! 🐢💚\n\n'
            'Thấy đỡ chán hơn tí nào chưa {name}? Muốn thêm câu nữa hay đi dạo bảng tin SafeFeed nào?',
        'Tặng {name} một câu chuyện cười văn phòng cho bay sạch mệt mỏi nha! 😆☕\n\n'
            'Đồng nghiệp hỏi: *"Ủa sao dạo này thấy cậu đi ngủ đúng giờ thế?"*\n'
            'Mình đáp: *"Tại con AI trong SafeSolo cứ tới khuya là bật Khiên Đêm xong nhắc đi ngủ nghe còn nghiêm hơn cả mẹ ở quê!"* 🌙🛡️\n\n'
            'Cười tươi lên nha {name}! Hôm nay có chuyện gì thú vị kể mình nghe với!',
      ],
      spokenScript:
          'Haha, nạp ngay một liều vitamin cười cho {name} nè! Tủ lạnh người sống một mình luôn có hộp kem nhưng mở ra bên trong toàn là cá kho! Chúc {name} cười thật tươi và thấy nhẹ lòng hơn nhiều nha!',
      actions: [
        SoloCareUiAction(
          type: 'OPEN_SAFEFEED',
          label: 'Dạo SafeFeed giải trí 🎵',
          subtitle: 'Nghe nhạc, xem video ngắn & công thức vui',
        ),
        SoloCareUiAction(
          type: 'START_BREATHING_478',
          label: 'Thở 4-7-8 xả stress nhanh',
          subtitle: '1 phút thả lỏng vai & nạp lại năng lượng',
        ),
      ],
      followUps: [
        'Đố mình thêm câu nữa đi!',
        'Tối nay sống một mình ăn gì nhanh ngon?',
        'Gợi ý nhạc chill nghe xả stress đi!',
      ],
    ),
    _KnowledgeDoc(
      id: 'MUSIC_CHILL_VIBE',
      domain: 'LIFESTYLE_FUN',
      title: 'Gợi ý nhạc chill & Chia sẻ bài hát lên SafeFeed',
      keywords: [
        'nghe nhac',
        'nhac chill',
        'bai hat',
        'playlist',
        'goi y nhac',
        'lofi',
        'acoustic',
        'nhac buon',
        'nhac vui',
      ],
      expertSummary:
          'Âm nhạc lo-fi/acoustic hoặc pop vui tươi giúp cải thiện tâm trạng hiệu quả. Bạn có thể dán link YouTube/Spotify/ZingMP3 hoặc thu âm trực tiếp vào tab Nhạc của SafeFeed để chia sẻ cùng bạn bè.',
      cheerfulReply:
          'Bật loa lên cho căn phòng bớt im ắng liền nha {name}! 🎧🎶\n\n'
          'Mình gợi ý 3 gu nhạc hợp mood ngay lúc này:\n'
          '• **☀️ Nạp năng lượng vui vẻ:** Indie Pop Việt / City Pop nhịp tươi tắn — vừa dọn phòng vừa nhún nhảy cực phê!\n'
          '• **🍳 Vừa nấu ăn vừa chill:** Acoustic mộc hoặc Lo-fi Beats nhẹ nhàng 80 BPM.\n'
          '• **🌙 Thư giãn trước khi ngủ:** Piano mưa rơi hoặc nhạc sóng Alpha êm dịu (kết hợp bật **Khiên Đêm** là ngủ ngon tới sáng!).\n\n'
          'Có bài tủ nào đang nghe nghiện thì bấm nút bên dưới đăng lên **SafeFeed** cho hội bạn nghe ké với nè!',
      spokenScript:
          'Bật ngay một bản nhạc Acoustic hoặc Lo-fi thật chill cho căn phòng ấm áp hẳn lên nha {name}! Nếu có bài hát tủ nào hay, bấm nút đăng thẳng lên mục Nhạc trên Sếp Phít cho bạn bè nghe cùng luôn nhé!',
      actions: [
        SoloCareUiAction(
          type: 'OPEN_SAFEFEED_COMPOSER',
          label: 'Chia sẻ Nhạc lên SafeFeed 🎵',
          subtitle: 'Dán link YouTube/Spotify/ZingMP3 hoặc thu âm',
          params: {'category': 'MUSIC'},
        ),
        SoloCareUiAction(
          type: 'OPEN_SAFEFEED',
          label: 'Xem nhạc bạn bè đăng',
          subtitle: 'Mở bảng tin SafeFeed lọc theo Nhạc',
        ),
      ],
      followUps: [
        'Tối nay ăn gì cho hợp nhạc chill?',
        'Kể chuyện vui xả stress đi!',
      ],
    ),
    _KnowledgeDoc(
      id: 'FRIENDLY_GREETING',
      domain: 'LIFESTYLE_FUN',
      title: 'Chào hỏi tự nhiên vui vẻ',
      keywords: [
        'xin chao',
        'hello',
        'helo',
        'hi',
        'chao ban',
        'chao solocare',
        'alo',
        'co ai khong',
        'ban khoe khong',
        'dang lam gi do',
      ],
      expertSummary:
          'SoloCare AI 4.0 sẵn sàng hỗ trợ điều khiển ứng dụng SafeSolo, tư vấn sức khỏe/sơ cứu chuẩn y khoa và đồng hành trò chuyện.',
      cheerfulReply: 'Hê lô {name}! Mình trực chiến 24/7 đây nè! 😄✨',
      variants: [
        'Hê lô {name}! Có mặt liền trong 0,5 giây luôn nè! 😄✨\n\n'
            'Hôm nay của {name} thế nào — đang vui phơi phới, đang đói bụng nghĩ món ăn, hay muốn mình kể chuyện cười xả stress? Hay cần mình bật nhanh tính năng nào của **SafeSolo** (điểm danh, dạo **SafeFeed**, chỉnh cảm biến...) cứ ra lệnh nha!',
        'Ối chào {name} nha! 👋💚 Mình đang lau chùi nút điểm danh chờ {name} ghé chơi đây!\n\n'
            'Nay {name} muốn tám chuyện vui, hỏi bí kíp dùng app SafeSolo, gợi ý món ăn 15 phút hay kiểm tra sức khỏe nào? Mình cân hết luôn!',
      ],
      spokenScript:
          'Hê lô {name}! Mình là SoloCare AI bốn chấm không có mặt liền đây! Hôm nay bạn muốn tám chuyện vui, hỏi món ăn nhanh hay nhờ mình bật tính năng nào của Sếp Sô Lô nè?',
      actions: [
        SoloCareUiAction(
          type: 'OPEN_SAFEFEED',
          label: 'Dạo SafeFeed (Nhạc·Nấu ăn·Tin)',
          subtitle: 'Xem bạn bè hôm nay chia sẻ gì hay',
        ),
        SoloCareUiAction(
          type: 'CHECK_IN_NOW',
          label: 'Điểm danh an toàn ngay',
          subtitle: 'Giữ vững chuỗi bình an trong 1 chạm',
        ),
      ],
      followUps: [
        'SafeSolo có những tính năng gì hay?',
        'Kể chuyện cười xả stress đi!',
        'Tối nay ăn gì nhanh gọn ngon?',
      ],
    ),
  ];

  /// Tìm kiếm tri thức phù hợp nhất theo điểm khớp cụm từ + từ khóa (độ trễ < 1ms).
  static SoloCareKnowledgeHit? match(
    String query, {
    required String userName,
    String personaStyle = 'FUNNY_FRIENDLY',
    int unreadChatCount = 0,
    int streak = 0,
  }) {
    final norm = SoloCareAiService.stripDiacritics(query)
        .replaceAll(RegExp(r'[^a-z0-9\s-]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (norm.isEmpty) return null;

    final shortName = userName.trim().isEmpty ? 'bạn' : userName.trim().split(RegExp(r'\s+')).last;
    _KnowledgeDoc? bestDoc;
    double bestScore = 0;

    for (final doc in _docs) {
      double score = 0;
      for (final kw in doc.keywords) {
        final isShort = kw.length <= 3;
        final matched = isShort
            ? RegExp('(^|\\s)${RegExp.escape(kw)}(\$|\\s)').hasMatch(norm)
            : norm.contains(kw);
        if (matched) {
          score += kw.contains(' ') ? 7.0 : 4.5;
        }
      }
      if (score > bestScore) {
        bestScore = score;
        bestDoc = doc;
      }
    }

    if (bestDoc == null || bestScore < 4.5) return null;

    String rawReply;
    if (personaStyle.toUpperCase() == 'EXPERT_CALM') {
      rawReply = '📘 **${bestDoc.title}:**\n\n${bestDoc.expertSummary}';
    } else if (bestDoc.variants.isNotEmpty) {
      final idx = (norm.length + (DateTime.now().millisecondsSinceEpoch >> 12)) % bestDoc.variants.length;
      rawReply = bestDoc.variants[idx];
    } else {
      rawReply = bestDoc.cheerfulReply;
    }

    if (personaStyle.toUpperCase() == 'WARM_CARE' && bestDoc.domain == 'APP_GUIDE') {
      rawReply = '🌿 **Để mình hướng dẫn thật nhẹ nhàng cho $shortName nhé:**\n\n$rawReply';
    }

    var reply = rawReply.replaceAll('{name}', shortName);
    if (bestDoc.id == 'FRIENDLY_GREETING' && (unreadChatCount > 0 || streak > 0)) {
      final extras = <String>[];
      if (unreadChatCount > 0) extras.add('bạn đang có **$unreadChatCount tin nhắn chưa đọc**');
      if (streak > 0) extras.add('chuỗi bình an đang ở mốc **$streak ngày** siêu đỉnh');
      reply = '$reply\n\n💡 *Mách nhỏ:* Hiện ${extras.join(' và ')} đó nha!';
    }

    final spoken = bestDoc.spokenScript.replaceAll('{name}', shortName);

    return SoloCareKnowledgeHit(
      id: bestDoc.id,
      domain: bestDoc.domain,
      title: bestDoc.title,
      reply: reply,
      spokenScript: spoken,
      actions: bestDoc.actions,
      followUps: bestDoc.followUps,
      score: bestScore,
    );
  }
}
