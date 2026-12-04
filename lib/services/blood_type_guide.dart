/// Bảng tra cứu chuẩn y học 8 nhóm máu ABO + Rh và độ hiếm tại Việt Nam.
/// Dùng ngôn ngữ tiếng Việt phổ thông, dễ hiểu cho cả người dùng và người thân.
class BloodTypeInfo {
  const BloodTypeInfo({
    required this.code,
    required this.displayLabel,
    required this.canReceiveFrom,
    required this.canDonateTo,
    required this.isRareInVietnam,
    required this.shortHighlight,
    required this.guidance,
  });

  final String code;
  final String displayLabel;
  final List<String> canReceiveFrom;
  final List<String> canDonateTo;
  final bool isRareInVietnam;
  final String shortHighlight;
  final String guidance;
}

class BloodTypeGuide {
  BloodTypeGuide._();

  static const String unknownCode = 'UNKNOWN';

  static const List<String> standardTypes = [
    'A+',
    'A-',
    'B+',
    'B-',
    'AB+',
    'AB-',
    'O+',
    'O-',
  ];

  static const Map<String, BloodTypeInfo> _catalog = {
    'O+': BloodTypeInfo(
      code: 'O+',
      displayLabel: 'Nhóm máu O+',
      canReceiveFrom: ['O+', 'O-'],
      canDonateTo: ['O+', 'A+', 'B+', 'AB+'],
      isRareInVietnam: false,
      shortHighlight: 'Phổ biến nhất tại Việt Nam (~42% dân số)',
      guidance: 'Chỉ nhận được máu nhóm O+ hoặc O-, nhưng có thể hiến cho tất cả nhóm máu Rh dương (+).',
    ),
    'O-': BloodTypeInfo(
      code: 'O-',
      displayLabel: 'Nhóm máu O- (Hiếm)',
      canReceiveFrom: ['O-'],
      canDonateTo: ['O+', 'O-', 'A+', 'A-', 'B+', 'B-', 'AB+', 'AB-'],
      isRareInVietnam: true,
      shortHighlight: 'Nhóm máu hiếm — Hiến được cho mọi người, nhưng chỉ nhận được O-',
      guidance: 'Tại Việt Nam nhóm máu Rh âm rất hiếm (<0,1%). Bạn nên tham gia mạng lưới kết nối nhóm máu hiếm để được hỗ trợ nhanh khi cần.',
    ),
    'A+': BloodTypeInfo(
      code: 'A+',
      displayLabel: 'Nhóm máu A+',
      canReceiveFrom: ['A+', 'A-', 'O+', 'O-'],
      canDonateTo: ['A+', 'AB+'],
      isRareInVietnam: false,
      shortHighlight: 'Phổ biến (~21% dân số Việt Nam)',
      guidance: 'Có thể nhận máu từ nhóm A+, A-, O+ và O-.',
    ),
    'A-': BloodTypeInfo(
      code: 'A-',
      displayLabel: 'Nhóm máu A- (Hiếm)',
      canReceiveFrom: ['A-', 'O-'],
      canDonateTo: ['A+', 'A-', 'AB+', 'AB-'],
      isRareInVietnam: true,
      shortHighlight: 'Nhóm máu hiếm tại Việt Nam (<0,1%)',
      guidance: 'Chỉ nhận được từ A- hoặc O-. Nên lưu sẵn kết quả xét nghiệm và kết nối cộng đồng nhóm máu hiếm.',
    ),
    'B+': BloodTypeInfo(
      code: 'B+',
      displayLabel: 'Nhóm máu B+',
      canReceiveFrom: ['B+', 'B-', 'O+', 'O-'],
      canDonateTo: ['B+', 'AB+'],
      isRareInVietnam: false,
      shortHighlight: 'Phổ biến tại Việt Nam (~30% dân số)',
      guidance: 'Có thể nhận máu từ nhóm B+, B-, O+ và O-.',
    ),
    'B-': BloodTypeInfo(
      code: 'B-',
      displayLabel: 'Nhóm máu B- (Hiếm)',
      canReceiveFrom: ['B-', 'O-'],
      canDonateTo: ['B+', 'B-', 'AB+', 'AB-'],
      isRareInVietnam: true,
      shortHighlight: 'Nhóm máu hiếm tại Việt Nam (<0,1%)',
      guidance: 'Chỉ nhận được từ B- hoặc O-. Bạn nên xác nhận xét nghiệm và kết nối mạng lưới hiến máu hiếm.',
    ),
    'AB+': BloodTypeInfo(
      code: 'AB+',
      displayLabel: 'Nhóm máu AB+',
      canReceiveFrom: ['A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-'],
      canDonateTo: ['AB+'],
      isRareInVietnam: false,
      shortHighlight: 'Nhận được máu từ tất cả các nhóm máu (~5% dân số)',
      guidance: 'Là người nhận phổ thông — có thể nhận hồng cầu từ mọi nhóm máu ABO khi cấp cứu.',
    ),
    'AB-': BloodTypeInfo(
      code: 'AB-',
      displayLabel: 'Nhóm máu AB- (Rất hiếm)',
      canReceiveFrom: ['AB-', 'A-', 'B-', 'O-'],
      canDonateTo: ['AB+', 'AB-'],
      isRareInVietnam: true,
      shortHighlight: 'Nhóm máu cực hiếm tại Việt Nam',
      guidance: 'Chỉ nhận được từ các nhóm Rh âm (AB-, A-, B-, O-). Rất cần kết nối sẵn mạng lưới máu hiếm.',
    ),
  };

  static String normalize(String raw) {
    final clean = raw.trim().toUpperCase();
    if (_catalog.containsKey(clean)) return clean;
    if (clean.isEmpty || clean == 'UNKNOWN' || clean == 'CHƯA RÕ' || clean == 'CHƯA BIẾT') {
      return unknownCode;
    }
    return unknownCode;
  }

  static BloodTypeInfo? infoOf(String raw) {
    final code = normalize(raw);
    return _catalog[code];
  }

  static bool isRare(String raw) => infoOf(raw)?.isRareInVietnam ?? false;

  static String displayCode(String raw) {
    final code = normalize(raw);
    return code == unknownCode ? 'Chưa rõ' : code;
  }
}
