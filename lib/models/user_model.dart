class EmergencyContactModel {
  const EmergencyContactModel({
    required this.name,
    required this.phone,
    required this.relation,
    this.priority = 1,
  });

  final String name;
  final String phone;
  final String relation;
  final int priority;

  factory EmergencyContactModel.fromJson(Map<String, dynamic> json) {
    return EmergencyContactModel(
      name: json['name'] as String? ?? '',
      phone: json['phone'] as String? ?? '',
      relation: json['relation'] as String? ?? '',
      priority: json['priority'] is int
          ? json['priority'] as int
          : int.tryParse('${json['priority']}') ?? 1,
    );
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'phone': phone,
    'relation': relation,
    'priority': priority,
  };
}

class AppLocation {
  const AppLocation({
    required this.lat,
    required this.lng,
    this.updatedAt,
  });

  final double lat;
  final double lng;
  final DateTime? updatedAt;

  Map<String, dynamic> toJson() => {
    'lat': lat,
    'lng': lng,
    'updatedAt': updatedAt?.toIso8601String(),
  };

  factory AppLocation.fromJson(Map<String, dynamic> json) {
    return AppLocation(
      lat: (json['lat'] as num?)?.toDouble() ?? 0,
      lng: (json['lng'] as num?)?.toDouble() ?? 0,
      updatedAt: json['updatedAt'] != null
          ? DateTime.tryParse(json['updatedAt'] as String)
          : null,
    );
  }
}

class UserModel {
  const UserModel({
    required this.id,
    required this.fullName,
    required this.phoneNumber,
    required this.timerIntervalMinutes,
    required this.currentStatus,
    required this.quietHoursStart,
    required this.quietHoursEnd,
    required this.falseAlertGraceMinutes,
    required this.emergencyContacts,
    this.nextDeadline,
    this.sleepModeUntil,
    this.lastCheckinTime,
    this.lastKnownLocation,
    this.isKycVerified = false,
    this.isProfileSetup,
    this.role = 'user',
    this.isHero = false,
    this.heroTier = 'NONE',
    this.professionCategory,
    this.credentialNumber = '',
    this.credentialName = '',
    this.workingUnit = '',
    this.yearsOfExperience = 0,
    this.walletBalance = 0,
    this.personaType = 'GENERAL_SOLO',
    this.consecutiveSoftCheckins = 0,
    this.snoozeCountToday = 0,
    this.pendingFamilyPings = const [],
    this.checkinEnabled = true,
    this.checkinMode = 'SCHEDULED',
    this.checkinScheduleTimes = const ['21:00'],
    this.checkinPausedUntil,
    this.checkinPauseReason = '',
    this.checkinStage = 'SAFE',
    this.checkinSoundStyle = 'GENTLE_CHIME',
    this.checkinSoundUri,
    this.checkinVoicePrompt = false,
    this.checkinBypassSilentOnOverdue = true,
    this.hazardAlertRadiusMeters = 500,
  });

  final String id;
  final String fullName;
  final String phoneNumber;
  final int timerIntervalMinutes;
  final DateTime? nextDeadline;
  final String currentStatus;
  final String quietHoursStart;
  final String quietHoursEnd;
  final DateTime? sleepModeUntil;
  final int falseAlertGraceMinutes;
  final DateTime? lastCheckinTime;
  final AppLocation? lastKnownLocation;
  final List<EmergencyContactModel> emergencyContacts;
  final bool isKycVerified;
  final bool? isProfileSetup;
  final String role;
  final bool isHero;

  bool get isAdmin {
    final normalized = role.trim().toLowerCase();
    return normalized == 'admin' || normalized == 'superadmin';
  }
  final String heroTier;
  final String? professionCategory;
  final String credentialNumber;
  final String credentialName;
  final String workingUnit;
  final int yearsOfExperience;
  final int walletBalance;
  final String personaType;
  final int consecutiveSoftCheckins;
  final int snoozeCountToday;
  final List<Map<String, dynamic>> pendingFamilyPings;
  final bool checkinEnabled;
  final String checkinMode;
  final List<String> checkinScheduleTimes;
  final DateTime? checkinPausedUntil;
  final String checkinPauseReason;
  final String checkinStage;
  final String checkinSoundStyle;
  final String? checkinSoundUri;
  final bool checkinVoicePrompt;
  final bool checkinBypassSilentOnOverdue;
  final int hazardAlertRadiusMeters;

  factory UserModel.fromJson(Map<String, dynamic> json) {
    final rawContacts = json['emergencyContacts'] as List<dynamic>? ?? const [];
    final rawLocation = json['lastKnownLocation'];
    final rawPings = json['pendingFamilyPings'] as List<dynamic>? ?? const [];
    final rawSchedule = json['checkinScheduleTimes'] as List<dynamic>?;
    final scheduleTimes = rawSchedule != null && rawSchedule.isNotEmpty
        ? rawSchedule.map((e) => e.toString()).toList()
        : const ['21:00'];

    return UserModel(
      isKycVerified: json['isKycVerified'] as bool? ?? false,
      isProfileSetup: json['isProfileSetup'] is bool ? json['isProfileSetup'] as bool : null,
      role: (json['role'] ?? 'user').toString(),
      isHero: json['isHero'] as bool? ?? false,
      heroTier: json['heroTier'] as String? ?? 'NONE',
      professionCategory: json['professionCategory'] as String?,
      credentialNumber: json['credentialNumber'] as String? ?? '',
      credentialName: json['credentialName'] as String? ?? '',
      workingUnit: json['workingUnit'] as String? ?? '',
      yearsOfExperience: (json['yearsOfExperience'] as num?)?.toInt() ?? 0,
      walletBalance: (json['walletBalance'] as num?)?.toInt() ?? 0,
      id: json['_id'] as String? ?? json['id'] as String? ?? '',
      fullName: json['fullName'] as String? ?? '',
      phoneNumber: json['phoneNumber'] as String? ?? '',
      timerIntervalMinutes: json['timerIntervalMinutes'] as int? ?? 720,
      personaType: json['personaType'] as String? ?? 'GENERAL_SOLO',
      consecutiveSoftCheckins: json['consecutiveSoftCheckins'] as int? ?? 0,
      snoozeCountToday: json['snoozeCountToday'] as int? ?? 0,
      pendingFamilyPings: rawPings
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList(),
      checkinEnabled: json['checkinEnabled'] as bool? ?? true,
      checkinMode: json['checkinMode'] as String? ?? 'SCHEDULED',
      checkinScheduleTimes: scheduleTimes,
      checkinPausedUntil: json['checkinPausedUntil'] != null
          ? DateTime.tryParse(json['checkinPausedUntil'].toString())
          : null,
      checkinPauseReason: json['checkinPauseReason'] as String? ?? '',
      checkinStage: json['checkinStage'] as String? ?? 'SAFE',
      checkinSoundStyle: json['checkinSoundStyle'] as String? ?? 'GENTLE_CHIME',
      checkinSoundUri: json['checkinSoundUri'] as String?,
      checkinVoicePrompt: json['checkinVoicePrompt'] as bool? ?? false,
      checkinBypassSilentOnOverdue:
          json['checkinBypassSilentOnOverdue'] as bool? ?? true,
      hazardAlertRadiusMeters:
          (json['hazardAlertRadiusMeters'] as num?)?.toInt() ?? 500,
      nextDeadline: json['nextDeadline'] != null
          ? DateTime.tryParse(json['nextDeadline'] as String)
          : null,
      currentStatus: json['currentStatus'] as String? ?? 'SAFE',
      quietHoursStart: json['quietHoursStart'] as String? ?? '23:00',
      quietHoursEnd: json['quietHoursEnd'] as String? ?? '06:00',
      sleepModeUntil: json['sleepModeUntil'] != null
          ? DateTime.tryParse(json['sleepModeUntil'] as String)
          : null,
      falseAlertGraceMinutes: json['falseAlertGraceMinutes'] as int? ?? 3,
      lastCheckinTime: json['lastCheckinTime'] != null
          ? DateTime.tryParse(json['lastCheckinTime'] as String)
          : null,
      lastKnownLocation: rawLocation is Map<String, dynamic>
          ? AppLocation.fromJson(rawLocation)
          : rawLocation is Map
          ? AppLocation.fromJson(Map<String, dynamic>.from(rawLocation))
          : null,
      emergencyContacts: rawContacts
          .map(
            (item) => EmergencyContactModel.fromJson(
              Map<String, dynamic>.from(item as Map),
            ),
          )
          .toList(),
    );
  }
}
