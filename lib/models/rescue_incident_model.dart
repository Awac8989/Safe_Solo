import 'package:flutter/material.dart';

/// Trạng thái sự cố cứu nạn theo quy trình chuẩn SafeSolo
enum RescueIncidentStatus {
  triggered, // Vừa kích hoạt, đang đếm ngược
  dispatchingR1, // Đang quét bán kính Vòng 1 (1.2km)
  dispatchingR2, // Đang quét bán kính Vòng 2 (4.5km)
  accepted, // Hiệp sĩ đã nhận (Atomic lock)
  enRoute, // Hiệp sĩ đang di chuyển đến
  onScene, // Hiệp sĩ đã có mặt (< 50m)
  sceneHazardHold, // Hiện trường nguy hiểm 3S — chờ 113/114/115
  handedOver115, // Đã bàn giao bác sĩ/công an
  resolvedSafe, // Nạn nhân an toàn, hoàn tất
  escalated115, // Hết thời gian chờ, chuyển tổng đài 115
  cancelledFalseAlarm, // Hủy do báo động giả
  active, // Trạng thái chung
  unknown,
}

/// Mức độ nghiêm trọng của sự cố
enum RescueSeverityLevel {
  p0Silent, // Khẩn cấp ngầm / bắt cóc / cưỡng bức
  p1Critical, // Nguy kịch: ngưng tim, tai nạn nặng, bất tỉnh
  p2Urgent, // Khẩn cấp: té ngã, gãy xương, vết thương sâu
  p3Assist, // Trợ giúp: hỏng xe đêm, lạc đường, nghi vấn theo dõi
}

/// Thông tin công khai minh bạch của Hiệp sĩ đã nhận ca (hiển thị cho Nạn nhân để chống giả mạo)
class RescueTeamHeroCard {
  final String id;
  final String fullName;
  final String? avatar;
  final String? phoneNumber;
  final String heroTier;
  final String? professionCategory;
  final String credentialNumber;
  final String workingUnit;
  final int yearsOfExperience;
  final double trustScore;
  final int rescuesCount;
  final String responderRole; // PRIMARY_RESPONDER | SUPPORT_AED_GUIDE | BACKUP_RESPONDER
  final String responseStatus;
  final double? distanceMeters;
  final int? etaMinutes;
  final bool isKycVerified;
  final double? heroSafetyScore;
  final double? heroRatingAvg;
  final String? heroVehicleType;
  final List<String> heroEquipment;

  const RescueTeamHeroCard({
    required this.id,
    required this.fullName,
    this.avatar,
    this.phoneNumber,
    this.heroTier = 'TIER_1_BLS',
    this.professionCategory,
    this.credentialNumber = '',
    this.workingUnit = '',
    this.yearsOfExperience = 0,
    this.trustScore = 70,
    this.rescuesCount = 0,
    this.responderRole = 'PRIMARY_RESPONDER',
    this.responseStatus = 'EN_ROUTE',
    this.distanceMeters,
    this.etaMinutes,
    this.isKycVerified = true,
    this.heroSafetyScore,
    this.heroRatingAvg,
    this.heroVehicleType,
    this.heroEquipment = const [],
  });

  String get roleLabelVi {
    switch (responderRole) {
      case 'SUPPORT_AED_GUIDE':
        return 'Hiệp sĩ 2 · Lấy AED & Dẫn 115';
      case 'BACKUP_RESPONDER':
        return 'Hiệp sĩ Chi viện';
      default:
        return 'Hiệp sĩ Chính · Sơ cứu';
    }
  }

  factory RescueTeamHeroCard.fromJson(Map<String, dynamic> json) {
    final etaSec = (json['etaSeconds'] as num?)?.toInt();
    return RescueTeamHeroCard(
      id: (json['id'] ?? json['_id'] ?? '').toString(),
      fullName: (json['fullName'] ?? json['name'] ?? 'Hiệp sĩ SafeSolo').toString(),
      avatar: json['avatar']?.toString(),
      phoneNumber: (json['phoneNumber'] ?? json['phone'])?.toString(),
      heroTier: (json['heroTier'] ?? 'TIER_1_BLS').toString(),
      professionCategory: json['professionCategory']?.toString(),
      credentialNumber: (json['credentialNumber'] ?? '').toString(),
      workingUnit: (json['workingUnit'] ?? '').toString(),
      yearsOfExperience: (json['yearsOfExperience'] as num?)?.toInt() ?? 0,
      trustScore: (json['trustScore'] as num?)?.toDouble() ?? 70,
      rescuesCount: (json['rescuesCount'] as num?)?.toInt() ?? 0,
      responderRole: (json['responderRole'] ?? 'PRIMARY_RESPONDER').toString(),
      responseStatus: (json['responseStatus'] ?? json['status'] ?? 'EN_ROUTE').toString(),
      distanceMeters: (json['distanceMeters'] as num?)?.toDouble(),
      etaMinutes: (json['etaMinutes'] as num?)?.toInt() ??
          (etaSec != null ? (etaSec / 60).ceil().clamp(1, 99) : null),
      isKycVerified: json['isKycVerified'] != false,
      heroSafetyScore: (json['heroSafetyScore'] as num?)?.toDouble(),
      heroRatingAvg: (json['heroRatingAvg'] as num?)?.toDouble(),
      heroVehicleType: json['heroVehicleType']?.toString(),
      heroEquipment: json['heroEquipment'] is List
          ? List<String>.from((json['heroEquipment'] as List).map((e) => e.toString()))
          : const [],
    );
  }
}

/// Mô hình Sự cố Cứu nạn Thời gian thực SafeSolo
class RescueIncidentModel {
  final String id;
  final String victimId;
  final String victimName;
  final String? victimPhone;
  final String incidentType;
  final RescueIncidentStatus status;
  final RescueSeverityLevel severityLevel;
  final double exactLat;
  final double exactLng;
  final double fuzzedLat;
  final double fuzzedLng;
  final String? approxAddress;
  final int? batteryLevel;
  final String? assignedVolunteerId;
  final String? assignedVolunteerName;
  final String? assignedVolunteerPhone;
  final String? assignedVolunteerSkillTier;
  final double? heroDistanceMeters;
  final int? heroEtaMinutes;
  final String? medicalNotes;
  final String bloodType;
  final List<String> allergies;
  final List<String> chronicConditions;
  final String? chatRoomId;
  final int maxResponders;
  final bool duressEscalated;
  final String? handshakeCode;
  final bool handshakeVerified;
  final bool breakGlassUnlocked;
  final List<RescueTeamHeroCard> teamResponders;
  final Map<String, dynamic>? microLocation;
  final Map<String, dynamic>? sceneSafety;
  final Map<String, dynamic>? clinicalAssessment;
  final Map<String, dynamic>? handoffRecord;
  final DateTime createdAt;
  final DateTime? updatedAt;

  const RescueIncidentModel({
    required this.id,
    required this.victimId,
    required this.victimName,
    this.victimPhone,
    required this.incidentType,
    this.status = RescueIncidentStatus.dispatchingR1,
    this.severityLevel = RescueSeverityLevel.p1Critical,
    required this.exactLat,
    required this.exactLng,
    required this.fuzzedLat,
    required this.fuzzedLng,
    this.approxAddress,
    this.batteryLevel,
    this.assignedVolunteerId,
    this.assignedVolunteerName,
    this.assignedVolunteerPhone,
    this.assignedVolunteerSkillTier,
    this.heroDistanceMeters,
    this.heroEtaMinutes,
    this.medicalNotes,
    this.bloodType = 'UNKNOWN',
    this.allergies = const [],
    this.chronicConditions = const [],
    this.chatRoomId,
    this.maxResponders = 1,
    this.duressEscalated = false,
    this.handshakeCode,
    this.handshakeVerified = false,
    this.breakGlassUnlocked = false,
    this.teamResponders = const [],
    this.microLocation,
    this.sceneSafety,
    this.clinicalAssessment,
    this.handoffRecord,
    required this.createdAt,
    this.updatedAt,
  });

  bool get isActive =>
      status == RescueIncidentStatus.triggered ||
      status == RescueIncidentStatus.dispatchingR1 ||
      status == RescueIncidentStatus.dispatchingR2 ||
      status == RescueIncidentStatus.accepted ||
      status == RescueIncidentStatus.enRoute ||
      status == RescueIncidentStatus.onScene ||
      status == RescueIncidentStatus.sceneHazardHold ||
      status == RescueIncidentStatus.active;

  bool get isHeroAssigned =>
      (assignedVolunteerId != null && assignedVolunteerId!.isNotEmpty || teamResponders.isNotEmpty) &&
      (status == RescueIncidentStatus.accepted ||
          status == RescueIncidentStatus.enRoute ||
          status == RescueIncidentStatus.onScene ||
          status == RescueIncidentStatus.sceneHazardHold);

  bool get isOnScene => status == RescueIncidentStatus.onScene;

  String get statusTitleVi {
    switch (status) {
      case RescueIncidentStatus.triggered:
        return 'VỪA KÍCH HOẠT (ĐANG XÁC THỰC)';
      case RescueIncidentStatus.dispatchingR1:
        return 'ĐANG QUÉT HIỆP SĨ VÒNG 1 (1.2KM)';
      case RescueIncidentStatus.dispatchingR2:
        return 'MỞ RỘNG BÁN KÍNH QUÉT (4.5KM)';
      case RescueIncidentStatus.accepted:
        return 'HIỆP SĨ ĐÃ TIẾP NHẬN CA';
      case RescueIncidentStatus.enRoute:
        return 'HIỆP SĨ ĐANG TIẾP CẬN';
      case RescueIncidentStatus.onScene:
        return 'HIỆP SĨ ĐÃ CÓ MẶT TẠI HIỆN TRƯỜNG';
      case RescueIncidentStatus.sceneHazardHold:
        return 'CẢNH BÁO HIỆN TRƯỜNG NGUY HIỂM (CHỜ 113/114)';
      case RescueIncidentStatus.handedOver115:
        return 'ĐÃ BÀN GIAO KÍP CẤP CỨU 115';
      case RescueIncidentStatus.resolvedSafe:
        return 'SỰ CỐ ĐÃ ĐƯỢC XỬ LÝ AN TOÀN';
      case RescueIncidentStatus.escalated115:
        return 'ĐÃ CHUYỂN TIẾP TỔNG ĐÀI 115';
      case RescueIncidentStatus.cancelledFalseAlarm:
        return 'ĐÃ HỦY BÁO ĐỘNG GIẢ';
      case RescueIncidentStatus.active:
      case RescueIncidentStatus.unknown:
        return 'ĐANG HOẠT ĐỘNG KHẨN CẤP';
    }
  }

  String get statusSubtitleVi {
    switch (status) {
      case RescueIncidentStatus.triggered:
        return 'Đếm ngược an toàn đang chạy tại máy nạn nhân';
      case RescueIncidentStatus.dispatchingR1:
        return 'Hệ thống AI đang lọc Hiệp sĩ có chứng chỉ Sơ cứu gần nhất';
      case RescueIncidentStatus.dispatchingR2:
        return 'Tự động mở rộng phạm vi tìm kiếm First Responder';
      case RescueIncidentStatus.accepted:
        return '${assignedVolunteerName ?? "Hiệp sĩ"} đang chuẩn bị xuất phát';
      case RescueIncidentStatus.enRoute:
        final eta = heroEtaMinutes != null ? ' · ETA $heroEtaMinutes phút' : '';
        final dist = heroDistanceMeters != null
            ? ' · Cách ${(heroDistanceMeters! / 1000).toStringAsFixed(1)}km'
            : '';
        return '${assignedVolunteerName ?? "Hiệp sĩ"} đang di chuyển đến bạn$dist$eta';
      case RescueIncidentStatus.onScene:
        return 'Hiệp sĩ đang tiến hành các biện pháp sơ cứu sinh tồn';
      case RescueIncidentStatus.sceneHazardHold:
        return 'Hiệp sĩ phát hiện nguy cơ mất an toàn 3S và đang phối hợp gọi 113/114/115';
      case RescueIncidentStatus.handedOver115:
        return 'Hồ sơ y tế SBAR số hóa đã được chuyển cho bác sĩ';
      case RescueIncidentStatus.resolvedSafe:
        return 'Nạn nhân đã xác nhận an toàn tuyệt đối';
      case RescueIncidentStatus.escalated115:
        return 'Đường dây nóng 115 và gia đình đã nhận được hồ sơ định vị';
      case RescueIncidentStatus.cancelledFalseAlarm:
        return 'Người dùng đã nhập mã PIN xác nhận an toàn';
      case RescueIncidentStatus.active:
      case RescueIncidentStatus.unknown:
        return 'Các kênh cứu nạn đang hoạt động ở mức ưu tiên tối cao';
    }
  }

  Color get statusColor {
    switch (status) {
      case RescueIncidentStatus.triggered:
      case RescueIncidentStatus.dispatchingR1:
      case RescueIncidentStatus.dispatchingR2:
        return const Color(0xFFEF4444); // Red
      case RescueIncidentStatus.accepted:
      case RescueIncidentStatus.enRoute:
        return const Color(0xFFF59E0B); // Amber
      case RescueIncidentStatus.onScene:
        return const Color(0xFF3B82F6); // Blue
      case RescueIncidentStatus.sceneHazardHold:
        return const Color(0xFFDC2626); // Hazard Red
      case RescueIncidentStatus.handedOver115:
      case RescueIncidentStatus.resolvedSafe:
        return const Color(0xFF10B981); // Emerald Green
      case RescueIncidentStatus.escalated115:
        return const Color(0xFF8B5CF6); // Purple
      case RescueIncidentStatus.cancelledFalseAlarm:
        return const Color(0xFF6B7280); // Gray
      case RescueIncidentStatus.active:
      case RescueIncidentStatus.unknown:
        return const Color(0xFFEF4444);
    }
  }

  factory RescueIncidentModel.fromJson(Map<String, dynamic> json) {
    RescueIncidentStatus parseStatus(String? raw) {
      switch (raw?.toUpperCase()) {
        case 'TRIGGERED':
          return RescueIncidentStatus.triggered;
        case 'DISPATCHING_R1':
          return RescueIncidentStatus.dispatchingR1;
        case 'DISPATCHING_R2':
          return RescueIncidentStatus.dispatchingR2;
        case 'ACCEPTED':
          return RescueIncidentStatus.accepted;
        case 'EN_ROUTE':
          return RescueIncidentStatus.enRoute;
        case 'ON_SCENE':
          return RescueIncidentStatus.onScene;
        case 'SCENE_HAZARD_HOLD':
          return RescueIncidentStatus.sceneHazardHold;
        case 'HANDED_OVER_115':
          return RescueIncidentStatus.handedOver115;
        case 'RESOLVED_SAFE':
        case 'RESOLVED':
          return RescueIncidentStatus.resolvedSafe;
        case 'ESCALATED_115':
          return RescueIncidentStatus.escalated115;
        case 'CANCELLED_FALSE_ALARM':
          return RescueIncidentStatus.cancelledFalseAlarm;
        case 'ACTIVE':
          return RescueIncidentStatus.active;
        default:
          return RescueIncidentStatus.active;
      }
    }

    RescueSeverityLevel parseSeverity(String? raw) {
      switch (raw?.toUpperCase()) {
        case 'P0_SILENT':
          return RescueSeverityLevel.p0Silent;
        case 'P1_CRITICAL':
          return RescueSeverityLevel.p1Critical;
        case 'P2_URGENT':
          return RescueSeverityLevel.p2Urgent;
        case 'P3_ASSIST':
          return RescueSeverityLevel.p3Assist;
        default:
          return RescueSeverityLevel.p1Critical;
      }
    }

    final medSnapshot = json['medicalSnapshot'] is Map ? json['medicalSnapshot'] as Map : null;
    final handshakeMap = json['handshake'] is Map ? Map<String, dynamic>.from(json['handshake'] as Map) : null;
    final rawTeam = json['teamResponders'] is List ? (json['teamResponders'] as List) : const [];
    final teamCards = rawTeam
        .whereType<Map>()
        .map((e) => RescueTeamHeroCard.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final primaryCard = teamCards.isNotEmpty ? teamCards.first : null;

    return RescueIncidentModel(
      id: (json['_id'] ?? json['id'] ?? '').toString(),
      victimId: (json['victimId'] ?? '').toString(),
      victimName: (json['victimName'] ??
              (json['victim'] is Map ? json['victim']['fullName'] : null) ??
              'Nạn nhân SafeSolo')
          .toString(),
      victimPhone: (json['victimPhone'] ??
              (json['victim'] is Map ? json['victim']['phoneNumber'] : null))
          ?.toString(),
      incidentType: (json['incidentType'] ?? 'SOS_KHAN_CAP').toString(),
      status: parseStatus(json['status']?.toString()),
      severityLevel: parseSeverity(json['severityLevel']?.toString()),
      exactLat: (json['exactLat'] as num?)?.toDouble() ?? 10.7766,
      exactLng: (json['exactLng'] as num?)?.toDouble() ?? 106.7009,
      fuzzedLat: (json['fuzzedLat'] as num?)?.toDouble() ?? (json['exactLat'] as num?)?.toDouble() ?? 10.7766,
      fuzzedLng: (json['fuzzedLng'] as num?)?.toDouble() ?? (json['exactLng'] as num?)?.toDouble() ?? 106.7009,
      approxAddress: json['approxAddress']?.toString(),
      batteryLevel: (json['batteryLevel'] as num?)?.toInt(),
      assignedVolunteerId: (json['assignedVolunteerId'] ?? primaryCard?.id)?.toString(),
      assignedVolunteerName: (json['assignedVolunteerName'] ?? primaryCard?.fullName)?.toString(),
      assignedVolunteerPhone: (json['assignedVolunteerPhone'] ?? primaryCard?.phoneNumber)?.toString(),
      assignedVolunteerSkillTier: (json['assignedVolunteerSkillTier'] ?? primaryCard?.heroTier)?.toString(),
      heroDistanceMeters: (json['heroDistanceMeters'] as num?)?.toDouble() ??
          primaryCard?.distanceMeters ??
          (json['telemetry'] is Map ? (json['telemetry']['distanceRemainingMeters'] as num?)?.toDouble() : null),
      heroEtaMinutes: (json['heroEtaMinutes'] as num?)?.toInt() ?? primaryCard?.etaMinutes,
      medicalNotes: json['medicalNotes']?.toString() ??
          (medSnapshot != null ? medSnapshot['emergencyNotes']?.toString() : null),
      bloodType: medSnapshot != null && medSnapshot['bloodType'] != null
          ? medSnapshot['bloodType'].toString()
          : (json['bloodType']?.toString() ?? 'UNKNOWN'),
      allergies: medSnapshot != null && medSnapshot['allergies'] is List
          ? List<String>.from(medSnapshot['allergies'].map((e) => e.toString()))
          : (json['allergies'] is List ? List<String>.from(json['allergies'].map((e) => e.toString())) : const []),
      chronicConditions: medSnapshot != null && medSnapshot['chronicConditions'] is List
          ? List<String>.from(medSnapshot['chronicConditions'].map((e) => e.toString()))
          : (json['chronicConditions'] is List ? List<String>.from(json['chronicConditions'].map((e) => e.toString())) : const []),
      chatRoomId: (json['roomId'] ??
              json['chatRoomId'] ??
              (json['chatRoom'] is Map ? json['chatRoom']['id'] : null))
          ?.toString(),
      maxResponders: (json['maxResponders'] as num?)?.toInt() ?? 1,
      duressEscalated: json['duressEscalated'] == true,
      handshakeCode: (handshakeMap?['code'] ?? json['handshakeCode'])?.toString(),
      handshakeVerified: handshakeMap?['verified'] == true || json['handshakeVerified'] == true,
      breakGlassUnlocked: handshakeMap?['breakGlassUnlocked'] == true || json['breakGlassUnlocked'] == true,
      teamResponders: teamCards,
      microLocation: json['microLocation'] is Map
          ? Map<String, dynamic>.from(json['microLocation'] as Map)
          : null,
      sceneSafety: json['sceneSafety'] is Map
          ? Map<String, dynamic>.from(json['sceneSafety'] as Map)
          : null,
      clinicalAssessment: json['clinicalAssessment'] is Map
          ? Map<String, dynamic>.from(json['clinicalAssessment'] as Map)
          : null,
      handoffRecord: json['handoffRecord'] is Map
          ? Map<String, dynamic>.from(json['handoffRecord'] as Map)
          : null,
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'].toString()) ?? DateTime.now()
          : DateTime.now(),
      updatedAt: json['updatedAt'] != null
          ? DateTime.tryParse(json['updatedAt'].toString())
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'victimId': victimId,
      'victimName': victimName,
      'victimPhone': victimPhone,
      'incidentType': incidentType,
      'status': status.name,
      'severityLevel': severityLevel.name,
      'exactLat': exactLat,
      'exactLng': exactLng,
      'fuzzedLat': fuzzedLat,
      'fuzzedLng': fuzzedLng,
      'approxAddress': approxAddress,
      'batteryLevel': batteryLevel,
      'assignedVolunteerId': assignedVolunteerId,
      'assignedVolunteerName': assignedVolunteerName,
      'assignedVolunteerPhone': assignedVolunteerPhone,
      'assignedVolunteerSkillTier': assignedVolunteerSkillTier,
      'heroDistanceMeters': heroDistanceMeters,
      'heroEtaMinutes': heroEtaMinutes,
      'medicalNotes': medicalNotes,
      'bloodType': bloodType,
      'allergies': allergies,
      'chronicConditions': chronicConditions,
      'chatRoomId': chatRoomId,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt?.toIso8601String(),
    };
  }

  RescueIncidentModel copyWith({
    String? id,
    String? victimId,
    String? victimName,
    String? victimPhone,
    String? incidentType,
    RescueIncidentStatus? status,
    RescueSeverityLevel? severityLevel,
    double? exactLat,
    double? exactLng,
    double? fuzzedLat,
    double? fuzzedLng,
    String? approxAddress,
    int? batteryLevel,
    String? assignedVolunteerId,
    String? assignedVolunteerName,
    String? assignedVolunteerPhone,
    String? assignedVolunteerSkillTier,
    double? heroDistanceMeters,
    int? heroEtaMinutes,
    String? medicalNotes,
    String? bloodType,
    List<String>? allergies,
    List<String>? chronicConditions,
    String? chatRoomId,
    int? maxResponders,
    bool? duressEscalated,
    String? handshakeCode,
    bool? handshakeVerified,
    bool? breakGlassUnlocked,
    List<RescueTeamHeroCard>? teamResponders,
    Map<String, dynamic>? microLocation,
    Map<String, dynamic>? sceneSafety,
    Map<String, dynamic>? clinicalAssessment,
    Map<String, dynamic>? handoffRecord,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return RescueIncidentModel(
      id: id ?? this.id,
      victimId: victimId ?? this.victimId,
      victimName: victimName ?? this.victimName,
      victimPhone: victimPhone ?? this.victimPhone,
      incidentType: incidentType ?? this.incidentType,
      status: status ?? this.status,
      severityLevel: severityLevel ?? this.severityLevel,
      exactLat: exactLat ?? this.exactLat,
      exactLng: exactLng ?? this.exactLng,
      fuzzedLat: fuzzedLat ?? this.fuzzedLat,
      fuzzedLng: fuzzedLng ?? this.fuzzedLng,
      approxAddress: approxAddress ?? this.approxAddress,
      batteryLevel: batteryLevel ?? this.batteryLevel,
      assignedVolunteerId: assignedVolunteerId ?? this.assignedVolunteerId,
      assignedVolunteerName: assignedVolunteerName ?? this.assignedVolunteerName,
      assignedVolunteerPhone: assignedVolunteerPhone ?? this.assignedVolunteerPhone,
      assignedVolunteerSkillTier: assignedVolunteerSkillTier ?? this.assignedVolunteerSkillTier,
      heroDistanceMeters: heroDistanceMeters ?? this.heroDistanceMeters,
      heroEtaMinutes: heroEtaMinutes ?? this.heroEtaMinutes,
      medicalNotes: medicalNotes ?? this.medicalNotes,
      bloodType: bloodType ?? this.bloodType,
      allergies: allergies ?? this.allergies,
      chronicConditions: chronicConditions ?? this.chronicConditions,
      chatRoomId: chatRoomId ?? this.chatRoomId,
      maxResponders: maxResponders ?? this.maxResponders,
      duressEscalated: duressEscalated ?? this.duressEscalated,
      handshakeCode: handshakeCode ?? this.handshakeCode,
      handshakeVerified: handshakeVerified ?? this.handshakeVerified,
      breakGlassUnlocked: breakGlassUnlocked ?? this.breakGlassUnlocked,
      teamResponders: teamResponders ?? this.teamResponders,
      microLocation: microLocation ?? this.microLocation,
      sceneSafety: sceneSafety ?? this.sceneSafety,
      clinicalAssessment: clinicalAssessment ?? this.clinicalAssessment,
      handoffRecord: handoffRecord ?? this.handoffRecord,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
