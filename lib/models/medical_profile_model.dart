class AllergyEntry {
  const AllergyEntry({
    required this.name,
    this.category = 'DRUG',
    this.severity = 'MODERATE',
    this.reaction = '',
  });

  final String name;
  final String category; // DRUG | FOOD | OTHER
  final String severity; // MILD | MODERATE | SEVERE
  final String reaction;

  bool get isSevere => severity.toUpperCase() == 'SEVERE';

  String get severityLabel {
    switch (severity.toUpperCase()) {
      case 'SEVERE':
        return 'Nặng (nguy hiểm tính mạng)';
      case 'MILD':
        return 'Nhẹ (ngứa, nổi mẩn)';
      default:
        return 'Trung bình';
    }
  }

  String get categoryLabel {
    switch (category.toUpperCase()) {
      case 'FOOD':
        return 'Thực phẩm';
      case 'OTHER':
        return 'Khác';
      default:
        return 'Thuốc';
    }
  }

  factory AllergyEntry.fromJson(Map<String, dynamic> json) {
    return AllergyEntry(
      name: (json['name'] as String? ?? '').trim(),
      category: (json['category'] as String? ?? 'DRUG').toUpperCase(),
      severity: (json['severity'] as String? ?? 'MODERATE').toUpperCase(),
      reaction: (json['reaction'] as String? ?? '').trim(),
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'category': category,
        'severity': severity,
        'reaction': reaction,
      };
}

class StructuredMedication {
  const StructuredMedication({
    required this.id,
    required this.name,
    this.dosage = '',
    this.timeHHmm = '08:00',
    this.times = const ['08:00'],
    this.mealTiming = 'ANYTIME',
    this.category = '',
    this.notes = '',
    this.isHighRisk = false,
    this.highRiskReason = '',
    this.takenToday = false,
  });

  final String id;
  final String name;
  final String dosage;
  final String timeHHmm;
  final List<String> times;
  final String mealTiming; // BEFORE_MEAL | AFTER_MEAL | EMPTY_STOMACH | ANYTIME
  final String category;
  final String notes;
  final bool isHighRisk;
  final String highRiskReason;
  final bool takenToday;

  String get mealTimingLabel {
    switch (mealTiming.toUpperCase()) {
      case 'BEFORE_MEAL':
        return 'Trước bữa ăn';
      case 'AFTER_MEAL':
        return 'Sau bữa ăn';
      case 'EMPTY_STOMACH':
        return 'Khi đói';
      default:
        return 'Bất kỳ lúc nào';
    }
  }

  static ({bool isHighRisk, String reason}) detectHighRisk(String drugName) {
    final lower = drugName.toLowerCase();
    if (lower.contains('warfarin') ||
        lower.contains('aspirin') ||
        lower.contains('clopidogrel') ||
        lower.contains('plavix') ||
        lower.contains('rivaroxaban') ||
        lower.contains('xarelto') ||
        lower.contains('dabigatran') ||
        lower.contains('apixaban') ||
        lower.contains('heparin') ||
        lower.contains('chống đông')) {
      return (
        isHighRisk: true,
        reason: 'Thuốc chống đông máu — dễ chảy máu kéo dài khi cấp cứu hoặc phẫu thuật',
      );
    }
    if (lower.contains('insulin') ||
        lower.contains('gliclazide') ||
        lower.contains('glimepiride') ||
        lower.contains('diamicron')) {
      return (
        isHighRisk: true,
        reason: 'Thuốc hạ đường huyết — cần kiểm tra đường huyết ngay nếu người dùng bị ngất',
      );
    }
    if (lower.contains('prednisolon') ||
        lower.contains('methylprednisolon') ||
        lower.contains('medrol') ||
        lower.contains('corticoid')) {
      return (
        isHighRisk: true,
        reason: 'Thuốc chống viêm mạnh — cần báo bác sĩ trước khi tiêm truyền hoặc ngừng đột ngột',
      );
    }
    return (isHighRisk: false, reason: '');
  }

  factory StructuredMedication.fromJson(Map<String, dynamic> json) {
    final name = (json['name'] as String? ?? '').trim();
    final primaryTime = (json['timeHHmm'] as String? ?? '08:00').trim();
    final rawTimes = (json['times'] as List<dynamic>?)
            ?.map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList() ??
        const <String>[];
    final autoRisk = detectHighRisk(name);
    final highRisk = json['isHighRisk'] == true || autoRisk.isHighRisk;
    final reason = (json['highRiskReason'] as String? ?? '').trim();
    return StructuredMedication(
      id: (json['id'] as String? ?? '').trim(),
      name: name,
      dosage: (json['dosage'] as String? ?? '').trim(),
      timeHHmm: primaryTime.isEmpty ? '08:00' : primaryTime,
      times: rawTimes.isNotEmpty ? rawTimes : [primaryTime.isEmpty ? '08:00' : primaryTime],
      mealTiming: (json['mealTiming'] as String? ?? 'ANYTIME').toUpperCase(),
      category: (json['category'] as String? ?? '').trim(),
      notes: (json['notes'] as String? ?? '').trim(),
      isHighRisk: highRisk,
      highRiskReason: reason.isNotEmpty ? reason : (highRisk ? autoRisk.reason : ''),
      takenToday: json['takenToday'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'dosage': dosage,
        'timeHHmm': timeHHmm,
        'times': times.isNotEmpty ? times : [timeHHmm],
        'mealTiming': mealTiming,
        'category': category,
        'notes': notes,
        'isHighRisk': isHighRisk,
        'highRiskReason': highRiskReason,
        'takenToday': takenToday,
      };
}

class MedicalProfileModel {
  const MedicalProfileModel({
    required this.userId,
    required this.fullName,
    required this.birthYear,
    this.citizenId = '',
    this.permanentAddress = '',
    required this.bloodType,
    this.bloodTypeVerified = false,
    this.gender = '',
    this.heightCm,
    this.weightKg,
    this.isPregnantOrNursing = false,
    this.organDonor = false,
    this.carriesEpiPen = false,
    this.implants = const [],
    required this.allergies,
    required this.conditions,
    required this.medications,
    this.structuredAllergies = const [],
    this.structuredConditions = const [],
    this.structuredMedications = const [],
    required this.emergencyPhone,
    required this.insuranceProvider,
    required this.insuranceNumber,
    this.doctorName = '',
    this.doctorPhone = '',
    this.preferredHospital = '',
  });

  final String userId;
  final String fullName;
  final String birthYear;
  final String citizenId;
  final String permanentAddress;
  final String bloodType;
  final bool bloodTypeVerified;
  final String gender; // MALE | FEMALE | OTHER | ''
  final double? heightCm;
  final double? weightKg;
  final bool isPregnantOrNursing;
  final bool organDonor;
  final bool carriesEpiPen;
  final List<String> implants;
  final String allergies;
  final String conditions;
  final String medications;
  final List<AllergyEntry> structuredAllergies;
  final List<String> structuredConditions;
  final List<StructuredMedication> structuredMedications;
  final String emergencyPhone;
  final String insuranceProvider;
  final String insuranceNumber;
  final String doctorName;
  final String doctorPhone;
  final String preferredHospital;

  static double? _parseDouble(dynamic v) {
    if (v == null) return null;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString());
  }

  factory MedicalProfileModel.fromJson(Map<String, dynamic> json) {
    return MedicalProfileModel(
      userId: json['userId'] as String? ?? '',
      fullName: json['fullName'] as String? ?? '',
      birthYear: json['birthYear'] as String? ?? '',
      citizenId: json['citizenId'] as String? ?? '',
      permanentAddress: json['permanentAddress'] as String? ?? '',
      bloodType: json['bloodType'] as String? ?? '',
      bloodTypeVerified: json['bloodTypeVerified'] == true,
      gender: json['gender'] as String? ?? '',
      heightCm: _parseDouble(json['heightCm']),
      weightKg: _parseDouble(json['weightKg']),
      isPregnantOrNursing: json['isPregnantOrNursing'] == true,
      organDonor: json['organDonor'] == true,
      carriesEpiPen: json['carriesEpiPen'] == true,
      implants: (json['implants'] as List<dynamic>?)
              ?.map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList() ??
          const [],
      allergies: json['allergies'] as String? ?? '',
      conditions: json['conditions'] as String? ?? '',
      medications: json['medications'] as String? ?? '',
      structuredAllergies: (json['structuredAllergies'] as List<dynamic>?)
              ?.whereType<Map<String, dynamic>>()
              .map(AllergyEntry.fromJson)
              .where((a) => a.name.isNotEmpty)
              .toList() ??
          const [],
      structuredConditions: (json['structuredConditions'] as List<dynamic>?)
              ?.map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList() ??
          const [],
      structuredMedications: (json['structuredMedications'] as List<dynamic>?)
              ?.whereType<Map<String, dynamic>>()
              .map(StructuredMedication.fromJson)
              .where((m) => m.name.isNotEmpty)
              .toList() ??
          const [],
      emergencyPhone: json['emergencyPhone'] as String? ?? '',
      insuranceProvider: json['insuranceProvider'] as String? ?? '',
      insuranceNumber: json['insuranceNumber'] as String? ?? '',
      doctorName: json['doctorName'] as String? ?? '',
      doctorPhone: json['doctorPhone'] as String? ?? '',
      preferredHospital: json['preferredHospital'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'userId': userId,
        'fullName': fullName,
        'birthYear': birthYear,
        'citizenId': citizenId,
        'permanentAddress': permanentAddress,
        'bloodType': bloodType,
        'bloodTypeVerified': bloodTypeVerified,
        'gender': gender,
        'heightCm': heightCm,
        'weightKg': weightKg,
        'isPregnantOrNursing': isPregnantOrNursing,
        'organDonor': organDonor,
        'carriesEpiPen': carriesEpiPen,
        'implants': implants,
        'allergies': allergies,
        'conditions': conditions,
        'medications': medications,
        'structuredAllergies': structuredAllergies.map((a) => a.toJson()).toList(),
        'structuredConditions': structuredConditions,
        'structuredMedications': structuredMedications.map((m) => m.toJson()).toList(),
        'emergencyPhone': emergencyPhone,
        'insuranceProvider': insuranceProvider,
        'insuranceNumber': insuranceNumber,
        'doctorName': doctorName,
        'doctorPhone': doctorPhone,
        'preferredHospital': preferredHospital,
      };
}
