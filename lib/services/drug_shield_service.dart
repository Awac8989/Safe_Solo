// ============================================================================
// SAFESOLO — KIỂM TRA AN TOÀN THUỐC 4 CHIỀU
// Đối chiếu thuốc dự định dùng với:
//   1. Dị ứng thuốc / thực phẩm (kể cả dị ứng chéo cùng nhóm)
//   2. Bệnh nền đang điều trị
//   3. Tương tác với các thuốc đang uống hằng ngày trong Tủ thuốc
//   4. Tình trạng mang thai hoặc đang cho con bú
//
// Toàn bộ nội dung giải thích viết bằng tiếng Việt đời thường, dễ hiểu.
// Ghi chú chuyên môn ngắn gọn được tách riêng trong `doctorNote` cho bác sĩ 115.
// ============================================================================

enum DrugSafetyStatus {
  safe,            // Chưa ghi nhận điểm kỵ với hồ sơ hiện tại
  warning,         // Cần thận trọng — hỏi bác sĩ hoặc dược sĩ trước khi dùng
  contraindicated, // Không nên dùng — nguy cơ dị ứng hoặc tương tác nguy hiểm
}

class DrugSafetyCheckResult {
  const DrugSafetyCheckResult({
    required this.drugName,
    required this.status,
    required this.reason,
    required this.recommendedAlternative,
    required this.matchedAllergy,
    this.conflictCategory = '',
    this.doctorNote = '',
  });

  final String drugName;
  final DrugSafetyStatus status;
  final String reason;
  final String recommendedAlternative;
  final String? matchedAllergy;
  final String conflictCategory; // ALLERGY | CONDITION | DRUG_INTERACTION | PREGNANCY | NONE
  final String doctorNote;

  bool get isBlocked => status == DrugSafetyStatus.contraindicated;
  bool get isCaution => status == DrugSafetyStatus.warning;
}

class DrugShieldService {
  DrugShieldService._();
  static final DrugShieldService instance = DrugShieldService._();

  static const List<({
    String groupName,
    List<String> drugKeywords,
    List<String> allergyTriggers,
    String friendlyReason,
    String friendlyAlternative,
    String doctorNote,
  })> _allergyRules = [
    (
      groupName: 'Nhóm kháng sinh Penicillin',
      drugKeywords: [
        'penicillin',
        'amoxicillin',
        'ampicillin',
        'augmentin',
        'amox',
        'piperacillin',
        'cloxacillin',
      ],
      allergyTriggers: [
        'penicillin',
        'amoxicillin',
        'ampicillin',
        'augmentin',
        'beta-lactam',
        'kháng sinh penicillin',
      ],
      friendlyReason:
          'Thuốc này cùng nhóm kháng sinh với chất bạn từng bị dị ứng. Tự ý uống có thể gây nổi mẩn nặng, sưng môi hoặc khó thở nguy hiểm.',
      friendlyAlternative:
          'Không tự ý dùng thuốc này. Hãy báo với bác sĩ hoặc dược sĩ về tiền sử dị ứng Penicillin để được đổi sang nhóm kháng sinh khác phù hợp hơn.',
      doctorNote: 'Cảnh báo dị ứng chéo nhóm Beta-lactam/Penicillin; cân nhắc chuyển nhóm Macrolide nếu có chỉ định.',
    ),
    (
      groupName: 'Nhóm kháng sinh Cephalosporin',
      drugKeywords: [
        'cephalosporin',
        'cephalexin',
        'cefalexin',
        'cefuroxime',
        'ceftriaxone',
        'cefixime',
        'kefzol',
      ],
      allergyTriggers: [
        'cephalosporin',
        'cephalexin',
        'cefuroxime',
        'ceftriaxone',
        'beta-lactam',
      ],
      friendlyReason:
          'Hồ sơ của bạn ghi nhận dị ứng với nhóm kháng sinh này. Uống vào có thể gây phản ứng dị ứng nghiêm trọng.',
      friendlyAlternative:
          'Ngừng sử dụng và nhờ bác sĩ kê nhóm kháng sinh thay thế an toàn hơn.',
      doctorNote: 'Tiền sử dị ứng nhóm Cephalosporin; tránh dùng chéo khi chưa có chỉ định chuyên khoa.',
    ),
    (
      groupName: 'Nhóm thuốc giảm đau, kháng viêm',
      drugKeywords: [
        'aspirin',
        'ibuprofen',
        'diclofenac',
        'naproxen',
        'meloxicam',
        'piroxicam',
        'celecoxib',
        'ketorolac',
        'nsaid',
        'thuốc cảm có aspirin',
      ],
      allergyTriggers: [
        'aspirin',
        'ibuprofen',
        'diclofenac',
        'naproxen',
        'nsaid',
        'giảm đau kháng viêm',
        'giảm đau hạ sốt',
      ],
      friendlyReason:
          'Thuốc này thuộc nhóm giảm đau kháng viêm trùng với tiền sử dị ứng trong hồ sơ của bạn, dễ gây sưng mặt, mề đay hoặc cơn khó thở.',
      friendlyAlternative:
          'Nếu chỉ cần hạ sốt hoặc giảm đau nhẹ, bạn có thể hỏi dược sĩ về Paracetamol với liều phù hợp theo cân nặng.',
      doctorNote: 'Chống chỉ định nhóm NSAID/Aspirin do tiền sử dị ứng; ưu tiên Paracetamol nếu không có chống chỉ định gan.',
    ),
    (
      groupName: 'Nhóm kháng sinh Sulfa',
      drugKeywords: ['sulfa', 'bactrim', 'cotrimoxazole', 'sulfamethoxazole', 'trimethoprim'],
      allergyTriggers: ['sulfa', 'sulfamide', 'bactrim', 'cotrimoxazole'],
      friendlyReason:
          'Thuốc có thành phần nhóm Sulfa trùng với dị ứng bạn đã khai báo, dễ gây phát ban nặng.',
      friendlyAlternative: 'Thông báo tiền sử dị ứng Sulfa cho bác sĩ để chọn thuốc khác.',
      doctorNote: 'Tiền sử quá mẫn Sulfonamide.',
    ),
    (
      groupName: 'Thuốc giảm đau Paracetamol',
      drugKeywords: ['paracetamol', 'acetaminophen', 'panadol', 'efferalgan', 'hapacol'],
      allergyTriggers: ['paracetamol', 'acetaminophen', 'panadol'],
      friendlyReason:
          'Hồ sơ của bạn có ghi nhận dị ứng với Paracetamol — cần tránh dùng các loại thuốc cảm cúm có chứa hoạt chất này.',
      friendlyAlternative:
          'Kiểm tra kỹ bảng thành phần mọi thuốc hạ sốt/cảm cúm và hỏi ý kiến bác sĩ.',
      doctorNote: 'Tiền sử dị ứng Acetaminophen/Paracetamol.',
    ),
    (
      groupName: 'Thuốc cản quang khi chụp chiếu',
      drugKeywords: ['cản quang', 'iodine', 'iod', 'contrast'],
      allergyTriggers: ['cản quang', 'iod', 'hải sản', 'tôm', 'cua'],
      friendlyReason:
          'Bạn có tiền sử dị ứng thuốc cản quang hoặc hải sản giàu iod — cần báo ngay cho bác sĩ chẩn đoán hình ảnh trước khi tiêm thuốc chụp chiếu.',
      friendlyAlternative:
          'Bác sĩ có thể cân nhắc siêu âm hoặc phương pháp chụp không cần tiêm thuốc cản quang.',
      doctorNote: 'Nguy cơ phản ứng thuốc cản quang chứa iod; cần chuẩn bị dự phòng hoặc đổi phương pháp hình ảnh không cản quang.',
    ),
    (
      groupName: 'Thuốc giảm đau mạnh Morphin',
      drugKeywords: ['morphin', 'opioid', 'tramadol', 'codein', 'fentanyl'],
      allergyTriggers: ['morphin', 'opioid', 'codein', 'tramadol'],
      friendlyReason: 'Hồ sơ ghi nhận bạn từng dị ứng với nhóm thuốc giảm đau mạnh này.',
      friendlyAlternative: 'Báo ngay cho bác sĩ cấp cứu để chọn phương pháp giảm đau thay thế.',
      doctorNote: 'Tiền sử dị ứng nhóm Opioid.',
    ),
    (
      groupName: 'Thuốc tê / Thuốc mê',
      drugKeywords: ['lidocaine', 'lidocain', 'novocain', 'thuốc tê', 'thuốc mê'],
      allergyTriggers: ['lidocaine', 'lidocain', 'thuốc tê', 'thuốc mê'],
      friendlyReason: 'Bạn từng có tiền sử dị ứng thuốc tê/thuốc mê — cần thông báo trước mọi thủ thuật răng hàm mặt hoặc tiểu phẫu.',
      friendlyAlternative: 'Thông báo rõ cho bác sĩ trước khi gây tê để được kiểm tra dị ứng trước.',
      doctorNote: 'Cần test phản ứng thuốc tê trước thủ thuật.',
    ),
  ];

  static bool _containsAny(String haystack, List<String> needles) {
    for (final needle in needles) {
      if (needle.isNotEmpty && haystack.contains(needle)) return true;
    }
    return false;
  }

  static String? _firstMatch(String haystack, List<String> needles) {
    for (final needle in needles) {
      if (needle.isNotEmpty && haystack.contains(needle)) return needle;
    }
    return null;
  }

  /// Kiểm tra an toàn thuốc 4 chiều: Dị ứng + Bệnh nền + Thuốc đang uống + Thai kỳ
  DrugSafetyCheckResult checkDrugSafety({
    required String drugName,
    required String victimAllergies,
    required String victimConditions,
    String victimMedications = '',
    bool isPregnantOrNursing = false,
  }) {
    final cleanDrug = drugName.trim();
    final lowerDrug = cleanDrug.toLowerCase();
    final lowerAllergies = victimAllergies.toLowerCase();
    final lowerConditions = victimConditions.toLowerCase();
    final lowerMeds = victimMedications.toLowerCase();

    if (lowerDrug.isEmpty) {
      return const DrugSafetyCheckResult(
        drugName: '',
        status: DrugSafetyStatus.safe,
        reason: 'Hãy nhập tên loại thuốc bạn định dùng để kiểm tra với hồ sơ sức khỏe.',
        recommendedAlternative: 'Bạn có thể chọn nhanh một loại thuốc phổ biến bên dưới.',
        matchedAllergy: null,
        conflictCategory: 'NONE',
      );
    }

    // ── CHIỀU 1: DỊ ỨNG & DỊ ỨNG CHÉO CÙNG NHÓM ─────────────────────────────
    for (final rule in _allergyRules) {
      if (_containsAny(lowerDrug, rule.drugKeywords)) {
        final hit = _firstMatch(lowerAllergies, rule.allergyTriggers);
        if (hit != null) {
          final isSeafoodOnly = rule.groupName.contains('cản quang') &&
              (hit == 'hải sản' || hit == 'tôm' || hit == 'cua') &&
              !lowerAllergies.contains('cản quang') &&
              !lowerAllergies.contains('iod');
          return DrugSafetyCheckResult(
            drugName: cleanDrug,
            status: isSeafoodOnly
                ? DrugSafetyStatus.warning
                : DrugSafetyStatus.contraindicated,
            reason: rule.friendlyReason,
            recommendedAlternative: rule.friendlyAlternative,
            matchedAllergy: hit,
            conflictCategory: 'ALLERGY',
            doctorNote: rule.doctorNote,
          );
        }
      }
    }

    // Kiểm tra khớp trực tiếp tên thuốc người dùng tự ghi trong dị ứng
    if (lowerAllergies.isNotEmpty &&
        lowerDrug.length >= 4 &&
        lowerAllergies.contains(lowerDrug)) {
      return DrugSafetyCheckResult(
        drugName: cleanDrug,
        status: DrugSafetyStatus.contraindicated,
        reason: 'Tên thuốc "$cleanDrug" nằm trực tiếp trong danh sách dị ứng bạn đã khai báo.',
        recommendedAlternative: 'Tuyệt đối không tự ý uống. Hãy đưa hồ sơ y tế cho bác sĩ hoặc dược sĩ xem.',
        matchedAllergy: cleanDrug,
        conflictCategory: 'ALLERGY',
        doctorNote: 'Khớp trực tiếp dị ứng đã khai báo: $cleanDrug.',
      );
    }

    // ── CHIỀU 2: TƯƠNG TÁC VỚI THUỐC ĐANG DÙNG TRONG TỦ THUỐC ──────────────
    final isNsaidOrAspirin = _containsAny(lowerDrug, [
      'aspirin',
      'ibuprofen',
      'diclofenac',
      'naproxen',
      'meloxicam',
      'piroxicam',
      'ketorolac',
    ]);
    final takesAnticoagulant = _containsAny(lowerMeds, [
      'warfarin',
      'clopidogrel',
      'plavix',
      'rivaroxaban',
      'xarelto',
      'dabigatran',
      'apixaban',
      'chống đông',
    ]);
    if (isNsaidOrAspirin && takesAnticoagulant) {
      return DrugSafetyCheckResult(
        drugName: cleanDrug,
        status: DrugSafetyStatus.contraindicated,
        reason:
            'Bạn đang uống thuốc chống đông máu hằng ngày. Dùng thêm "$cleanDrug" làm tăng rất cao nguy cơ chảy máu dạ dày và khó cầm máu.',
        recommendedAlternative:
            'Không tự ý mua thuốc giảm đau kháng viêm. Hãy hỏi bác sĩ điều trị tim mạch — thường Paracetamol liều phù hợp sẽ an toàn hơn.',
        matchedAllergy: 'Đang dùng thuốc chống đông máu',
        conflictCategory: 'DRUG_INTERACTION',
        doctorNote: 'Tương tác thuốc nguy cơ xuất huyết tiêu hóa cao: NSAID/Aspirin + thuốc chống đông/kháng kết tập tiểu cầu.',
      );
    }

    final isNitro = _containsAny(lowerDrug, ['nitroglycerin', 'isosorbide', 'nitrat']);
    final takesPde5 = _containsAny(lowerMeds, ['sildenafil', 'tadalafil', 'viagra', 'cialis']);
    if ((isNitro && takesPde5) ||
        (_containsAny(lowerDrug, ['sildenafil', 'tadalafil']) &&
            _containsAny(lowerMeds, ['nitroglycerin', 'isosorbide']))) {
      return DrugSafetyCheckResult(
        drugName: cleanDrug,
        status: DrugSafetyStatus.contraindicated,
        reason:
            'Kết hợp hai loại thuốc này có thể gây tụt huyết áp đột ngột rất nguy hiểm, dẫn đến choáng ngất.',
        recommendedAlternative: 'Tuyệt đối không dùng chung trong vòng 24–48 giờ và báo ngay cho bác sĩ tim mạch.',
        matchedAllergy: 'Tương tác hạ huyết áp nặng',
        conflictCategory: 'DRUG_INTERACTION',
        doctorNote: 'Chống chỉ định phối hợp Nitrate và thuốc ức chế PDE5.',
      );
    }

    if (_containsAny(lowerDrug, ['cản quang', 'iodine', 'contrast']) &&
        _containsAny(lowerMeds, ['metformin', 'glucophage'])) {
      return DrugSafetyCheckResult(
        drugName: cleanDrug,
        status: DrugSafetyStatus.warning,
        reason:
            'Bạn đang dùng thuốc tiểu đường Metformin. Trước khi chụp chiếu có tiêm thuốc cản quang, bác sĩ thường cần tạm ngưng Metformin để bảo vệ thận.',
        recommendedAlternative: 'Nhắc rõ với bác sĩ chụp chiếu rằng bạn đang uống Metformin hằng ngày.',
        matchedAllergy: 'Đang dùng Metformin',
        conflictCategory: 'DRUG_INTERACTION',
        doctorNote: 'Lưu ý tạm ngừng Metformin quanh thời điểm tiêm thuốc cản quang và đánh giá chức năng thận.',
      );
    }

    if (isNsaidOrAspirin &&
        _containsAny(lowerMeds, ['prednisolon', 'methylprednisolon', 'medrol', 'corticoid'])) {
      return DrugSafetyCheckResult(
        drugName: cleanDrug,
        status: DrugSafetyStatus.warning,
        reason:
            'Bạn đang dùng thuốc chống viêm mạnh (Corticoid). Uống thêm thuốc giảm đau nhóm này rất dễ gây đau và loét dạ dày.',
        recommendedAlternative: 'Cần hỏi ý kiến bác sĩ hoặc dược sĩ trước khi kết hợp hai nhóm thuốc này.',
        matchedAllergy: 'Đang dùng thuốc chống viêm Corticoid',
        conflictCategory: 'DRUG_INTERACTION',
        doctorNote: 'Phối hợp Corticoid + NSAID tăng nguy cơ viêm loét/xuất huyết tiêu hóa.',
      );
    }

    // ── CHIỀU 3: BỆNH NỀN ĐANG ĐIỀU TRỊ ────────────────────────────────────
    if (isNsaidOrAspirin &&
        _containsAny(lowerConditions, [
          'loét dạ dày',
          'viêm dạ dày',
          'xuất huyết tiêu hóa',
          'sốt xuất huyết',
          'dengue',
          'rối loạn đông máu',
        ])) {
      return DrugSafetyCheckResult(
        drugName: cleanDrug,
        status: DrugSafetyStatus.contraindicated,
        reason:
            'Thuốc giảm đau này dễ gây kích ứng và chảy máu nặng hơn với người có tiền sử đau/loét dạ dày, rối loạn đông máu hoặc đang sốt xuất huyết.',
        recommendedAlternative:
            'Nên ưu tiên dùng Paracetamol đúng liều theo hướng dẫn bác sĩ hoặc dược sĩ để hạ sốt, giảm đau an toàn hơn.',
        matchedAllergy: 'Bệnh nền dạ dày / đông máu',
        conflictCategory: 'CONDITION',
        doctorNote: 'Tránh NSAID/Aspirin trên bệnh nhân có tiền sử loét tiêu hóa, rối loạn đông máu hoặc nghi ngờ sốt xuất huyết.',
      );
    }

    if ((_containsAny(lowerDrug, ['propranolol', 'atenolol', 'bisoprolol', 'metoprolol', 'chẹn beta']) ||
            lowerDrug.contains('aspirin')) &&
        _containsAny(lowerConditions, ['hen suyễn', 'hen phế quản', 'suyễn'])) {
      return DrugSafetyCheckResult(
        drugName: cleanDrug,
        status: DrugSafetyStatus.warning,
        reason:
            'Người bị hen suyễn khi dùng thuốc này có nguy cơ bị co thắt đường thở, gây khò khè hoặc lên cơn khó thở.',
        recommendedAlternative:
            'Không tự ý dùng nếu chưa có đơn của bác sĩ đang theo dõi bệnh hen của bạn.',
        matchedAllergy: 'Bệnh nền Hen suyễn',
        conflictCategory: 'CONDITION',
        doctorNote: 'Thận trọng nguy cơ co thắt phế quản do Beta-blocker không chọn lọc hoặc Aspirin ở người hen.',
      );
    }

    if (_containsAny(lowerDrug, ['paracetamol', 'panadol', 'efferalgan', 'hapacol']) &&
        _containsAny(lowerConditions, ['suy gan', 'xơ gan', 'viêm gan nặng'])) {
      return DrugSafetyCheckResult(
        drugName: cleanDrug,
        status: DrugSafetyStatus.warning,
        reason:
            'Người có bệnh gan nặng cần giảm liều hoặc theo dõi chặt khi uống Paracetamol để tránh quá tải cho gan.',
        recommendedAlternative: 'Hãy hỏi bác sĩ liều tối đa an toàn mỗi ngày trước khi uống.',
        matchedAllergy: 'Bệnh nền Gan',
        conflictCategory: 'CONDITION',
        doctorNote: 'Giảm tổng liều Paracetamol/ngày trên bệnh nhân suy giảm chức năng gan.',
      );
    }

    if ((isNsaidOrAspirin || _containsAny(lowerDrug, ['metformin', 'cản quang'])) &&
        _containsAny(lowerConditions, ['suy thận', 'bệnh thận mạn', 'chạy thận'])) {
      return DrugSafetyCheckResult(
        drugName: cleanDrug,
        status: DrugSafetyStatus.warning,
        reason:
            'Hồ sơ ghi nhận bạn có bệnh thận mạn. Loại thuốc này có thể làm thận phải làm việc quá sức nếu không chỉnh liều phù hợp.',
        recommendedAlternative: 'Cần hỏi ý kiến bác sĩ chuyên khoa thận trước khi sử dụng.',
        matchedAllergy: 'Bệnh nền Thận',
        conflictCategory: 'CONDITION',
        doctorNote: 'Cần đánh giá độ lọc cầu thận trước khi chỉ định NSAID/Metformin/thuốc cản quang.',
      );
    }

    if (_containsAny(lowerDrug, ['morphin', 'opioid', 'codein']) &&
        _containsAny(lowerConditions, ['sọ não', 'suy hô hấp', 'copd', 'phổi tắc nghẽn'])) {
      return DrugSafetyCheckResult(
        drugName: cleanDrug,
        status: DrugSafetyStatus.contraindicated,
        reason:
            'Thuốc giảm đau mạnh nhóm này có thể làm thở chậm lại, rất nguy hiểm cho người có bệnh hô hấp nặng hoặc chấn thương vùng đầu.',
        recommendedAlternative: 'Chỉ dùng giảm đau theo đúng chỉ định trực tiếp của bác sĩ cấp cứu.',
        matchedAllergy: 'Bệnh lý hô hấp / sọ não',
        conflictCategory: 'CONDITION',
        doctorNote: 'Nguy cơ ức chế hô hấp do Opioid ở bệnh nhân suy hô hấp/COPD/chấn thương sọ não.',
      );
    }

    // ── CHIỀU 4: MANG THAI HOẶC ĐANG CHO CON BÚ ─────────────────────────────
    if (isPregnantOrNursing &&
        _containsAny(lowerDrug, [
          'ibuprofen',
          'aspirin',
          'diclofenac',
          'naproxen',
          'warfarin',
          'tetracycline',
          'doxycycline',
          'isotretinoin',
          'losartan',
          'enalapril',
          'captopril',
        ])) {
      return DrugSafetyCheckResult(
        drugName: cleanDrug,
        status: DrugSafetyStatus.contraindicated,
        reason:
            'Hồ sơ đang bật trạng thái Mang thai / Cho con bú. Thuốc "$cleanDrug" có thể ảnh hưởng không tốt tới em bé — tuyệt đối không tự ý uống.',
        recommendedAlternative:
            'Hãy trao đổi trực tiếp với bác sĩ sản khoa để chọn loại thuốc an toàn cho mẹ và bé.',
        matchedAllergy: 'Đang mang thai / Cho con bú',
        conflictCategory: 'PREGNANCY',
        doctorNote: 'Bệnh nhân đang mang thai/cho con bú — cân nhắc thuốc nhóm an toàn thai kỳ.',
      );
    }

    // ── AN TOÀN THEO HỒ SƠ HIỆN TẠI ─────────────────────────────────────────
    return DrugSafetyCheckResult(
      drugName: cleanDrug,
      status: DrugSafetyStatus.safe,
      reason:
          'Chưa phát hiện điểm kỵ nào giữa "$cleanDrug" với thông tin dị ứng, bệnh nền và tủ thuốc bạn đã lưu.',
      recommendedAlternative:
          'Vẫn nên uống đúng liều ghi trên đơn và hỏi lại dược sĩ/bác sĩ nếu có biểu hiện bất thường.',
      matchedAllergy: null,
      conflictCategory: 'NONE',
      doctorNote: 'Không ghi nhận xung đột với dữ liệu dị ứng/bệnh nền/thuốc đã khai báo trong hồ sơ.',
    );
  }
}
