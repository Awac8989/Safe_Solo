import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';
import 'package:home_widget/home_widget.dart';
import 'package:pedometer/pedometer.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../app_language.dart';
import '../constants.dart';
import 'step_persistence_helper.dart';
import '../../models/alert_policy_model.dart';
import '../../models/automation_settings_model.dart';
import '../../models/interaction_event_model.dart';
import '../../models/medical_profile_model.dart';
import '../../models/security_settings_model.dart';
import '../../models/user_model.dart';
import '../../models/live_journey_model.dart';
import '../../models/watch_protocol.dart';
import '../../services/background_safety_service.dart';
import '../../services/api_service.dart';
import '../../services/chat_service.dart';
import '../../services/friend_service.dart';
import '../../services/safe_call_service.dart';
import '../../services/audio_note_service.dart';
import '../../services/location_service.dart';
import '../../services/notification_service.dart';
import 'package:connectivity_plus/connectivity_plus.dart';

import '../../services/push_notification_service.dart';
import '../../services/pedometer_service.dart';
import '../../services/widget_service.dart';
import '../../services/offline_sync_engine.dart';
import '../../services/tflite_ai_engine.dart';
import '../../services/wear_os_service.dart';
import '../../services/watch_hardware_sensor_service.dart';
import '../../services/watch_sync_manager.dart';
import '../../services/blackbox_service.dart';
import '../../services/native_auth_bridge.dart';
import '../../services/stroke_defense_service.dart';
import '../../services/offline_sos_service.dart';
import '../../services/journey_anomaly_service.dart';
import '../../services/secure_credential_store.dart';
import '../../services/native_alarm_bridge.dart';
import '../../services/phone_motion_guard.dart';
import '../../services/survival_siren_service.dart';
import '../../services/hazard_geofence_guard.dart';
import '../../models/disaster_alert_model.dart';
import '../../models/hazard_report_model.dart';
import '../../models/circle_orbit_member.dart';
import '../../models/rescue_incident_model.dart';
import '../../views/emergency/watch_accident_alert_dialog.dart';
import '../../views/emergency/guardian_incoming_sos_page.dart';
import '../../views/emergency/checkin_alarm_page.dart';
import '../../views/emergency/false_alarm_verification_dialog.dart';
import '../../views/heroes/hero_incoming_dispatch_page.dart';
import '../../views/sos_map/sos_map_page.dart';
import '../widgets/top_toast.dart';
import 'package:flutter/material.dart' show Icons, MaterialPageRoute, showDialog;

enum Mood { calm, happy, tired, sick, focused }

enum CircleScope { family, community }

class VoiceCheckinResult {
  const VoiceCheckinResult({
    required this.success,
    required this.isDuress,
    required this.message,
    this.audioRecordingPath,
  });

  final bool success;
  final bool isDuress;
  final String message;
  final String? audioRecordingPath;
}

class EmergencyContact {
  const EmergencyContact({
    required this.name,
    required this.phone,
    required this.relation,
    this.priority = 1,
  });

  final String name;
  final String phone;
  final String relation;
  final int priority;

  Map<String, dynamic> toJson() => {
    'name': name,
    'phone': phone,
    'relation': relation,
    'priority': priority,
  };

  factory EmergencyContact.fromJson(Map<String, dynamic> json) {
    return EmergencyContact(
      name: json['name'] as String? ?? '',
      phone: json['phone'] as String? ?? '',
      relation: json['relation'] as String? ?? '',
      priority: json['priority'] is int
          ? json['priority'] as int
          : int.tryParse('${json['priority']}') ?? 1,
    );
  }
}

class User {
  const User({
    required this.id,
    required this.name,
    required this.email,
    required this.phoneNumber,
    required this.timerIntervalMinutes,
    required this.currentStatus,
    required this.quietHoursStart,
    required this.quietHoursEnd,
    required this.falseAlertGraceMinutes,
    this.nextDeadline,
    this.sleepModeUntil,
    this.lastCheckinTime,
    this.lastKnownLocation,
    this.emergencyContacts = const [],
    this.isKycVerified = false,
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
    this.isProfileSetup = false,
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
  final String name;
  final String email;
  final String phoneNumber;
  final int timerIntervalMinutes;
  final String currentStatus;
  final String quietHoursStart;
  final String quietHoursEnd;
  final int falseAlertGraceMinutes;
  final DateTime? nextDeadline;
  final DateTime? sleepModeUntil;
  final DateTime? lastCheckinTime;
  final AppLocation? lastKnownLocation;
  final List<EmergencyContact> emergencyContacts;
  final bool isKycVerified;
  final String role;
  final bool isHero;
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
  final bool isProfileSetup;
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

  String get fullName => name;
  String get phone => phoneNumber;
  bool get isAdmin {
    final normalized = role.trim().toLowerCase();
    return normalized == 'admin' || normalized == 'superadmin';
  }

  int get graceHours => (timerIntervalMinutes / 60).round();

  User copyWith({
    String? id,
    String? name,
    String? email,
    String? phoneNumber,
    int? timerIntervalMinutes,
    String? currentStatus,
    String? quietHoursStart,
    String? quietHoursEnd,
    int? falseAlertGraceMinutes,
    DateTime? nextDeadline,
    DateTime? sleepModeUntil,
    DateTime? lastCheckinTime,
    AppLocation? lastKnownLocation,
    List<EmergencyContact>? emergencyContacts,
    bool? isKycVerified,
    String? role,
    bool? isHero,
    String? heroTier,
    String? professionCategory,
    String? credentialNumber,
    String? credentialName,
    String? workingUnit,
    int? yearsOfExperience,
    int? walletBalance,
    String? personaType,
    int? consecutiveSoftCheckins,
    int? snoozeCountToday,
    List<Map<String, dynamic>>? pendingFamilyPings,
    bool? isProfileSetup,
    bool? checkinEnabled,
    String? checkinMode,
    List<String>? checkinScheduleTimes,
    DateTime? checkinPausedUntil,
    bool clearCheckinPausedUntil = false,
    String? checkinPauseReason,
    String? checkinStage,
    String? checkinSoundStyle,
    String? checkinSoundUri,
    bool? checkinVoicePrompt,
    bool? checkinBypassSilentOnOverdue,
    int? hazardAlertRadiusMeters,
  }) {
    return User(
      id: id ?? this.id,
      name: name ?? this.name,
      email: email ?? this.email,
      phoneNumber: phoneNumber ?? this.phoneNumber,
      timerIntervalMinutes: timerIntervalMinutes ?? this.timerIntervalMinutes,
      currentStatus: currentStatus ?? this.currentStatus,
      quietHoursStart: quietHoursStart ?? this.quietHoursStart,
      quietHoursEnd: quietHoursEnd ?? this.quietHoursEnd,
      falseAlertGraceMinutes:
          falseAlertGraceMinutes ?? this.falseAlertGraceMinutes,
      nextDeadline: nextDeadline ?? this.nextDeadline,
      sleepModeUntil: sleepModeUntil ?? this.sleepModeUntil,
      lastCheckinTime: lastCheckinTime ?? this.lastCheckinTime,
      lastKnownLocation: lastKnownLocation ?? this.lastKnownLocation,
      emergencyContacts: emergencyContacts ?? this.emergencyContacts,
      isKycVerified: isKycVerified ?? this.isKycVerified,
      role: role ?? this.role,
      isHero: isHero ?? this.isHero,
      heroTier: heroTier ?? this.heroTier,
      professionCategory: professionCategory ?? this.professionCategory,
      credentialNumber: credentialNumber ?? this.credentialNumber,
      credentialName: credentialName ?? this.credentialName,
      workingUnit: workingUnit ?? this.workingUnit,
      yearsOfExperience: yearsOfExperience ?? this.yearsOfExperience,
      walletBalance: walletBalance ?? this.walletBalance,
      personaType: personaType ?? this.personaType,
      consecutiveSoftCheckins:
          consecutiveSoftCheckins ?? this.consecutiveSoftCheckins,
      snoozeCountToday: snoozeCountToday ?? this.snoozeCountToday,
      pendingFamilyPings: pendingFamilyPings ?? this.pendingFamilyPings,
      isProfileSetup: isProfileSetup ?? this.isProfileSetup,
      checkinEnabled: checkinEnabled ?? this.checkinEnabled,
      checkinMode: checkinMode ?? this.checkinMode,
      checkinScheduleTimes: checkinScheduleTimes ?? this.checkinScheduleTimes,
      checkinPausedUntil: clearCheckinPausedUntil
          ? null
          : (checkinPausedUntil ?? this.checkinPausedUntil),
      checkinPauseReason: checkinPauseReason ?? this.checkinPauseReason,
      checkinStage: checkinStage ?? this.checkinStage,
      checkinSoundStyle: checkinSoundStyle ?? this.checkinSoundStyle,
      checkinSoundUri: checkinSoundUri ?? this.checkinSoundUri,
      checkinVoicePrompt: checkinVoicePrompt ?? this.checkinVoicePrompt,
      checkinBypassSilentOnOverdue:
          checkinBypassSilentOnOverdue ?? this.checkinBypassSilentOnOverdue,
      hazardAlertRadiusMeters:
          hazardAlertRadiusMeters ?? this.hazardAlertRadiusMeters,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'email': email,
    'phoneNumber': phoneNumber,
    'timerIntervalMinutes': timerIntervalMinutes,
    'currentStatus': currentStatus,
    'quietHoursStart': quietHoursStart,
    'quietHoursEnd': quietHoursEnd,
    'falseAlertGraceMinutes': falseAlertGraceMinutes,
    'nextDeadline': nextDeadline?.toIso8601String(),
    'sleepModeUntil': sleepModeUntil?.toIso8601String(),
    'lastCheckinTime': lastCheckinTime?.toIso8601String(),
    'lastKnownLocation': lastKnownLocation?.toJson(),
    'emergencyContacts': emergencyContacts.map((item) => item.toJson()).toList(),
    'isKycVerified': isKycVerified,
    'role': role,
    'isHero': isHero,
    'heroTier': heroTier,
    'professionCategory': professionCategory,
    'credentialNumber': credentialNumber,
    'credentialName': credentialName,
    'workingUnit': workingUnit,
    'yearsOfExperience': yearsOfExperience,
    'walletBalance': walletBalance,
    'personaType': personaType,
    'consecutiveSoftCheckins': consecutiveSoftCheckins,
    'snoozeCountToday': snoozeCountToday,
    'pendingFamilyPings': pendingFamilyPings,
    'isProfileSetup': isProfileSetup,
    'checkinEnabled': checkinEnabled,
    'checkinMode': checkinMode,
    'checkinScheduleTimes': checkinScheduleTimes,
    'checkinPausedUntil': checkinPausedUntil?.toIso8601String(),
    'checkinPauseReason': checkinPauseReason,
    'checkinStage': checkinStage,
    'checkinSoundStyle': checkinSoundStyle,
    'checkinSoundUri': checkinSoundUri,
    'checkinVoicePrompt': checkinVoicePrompt,
    'checkinBypassSilentOnOverdue': checkinBypassSilentOnOverdue,
    'hazardAlertRadiusMeters': hazardAlertRadiusMeters,
  };

  factory User.fromJson(Map<String, dynamic> json) {
    final rawPings = json['pendingFamilyPings'] as List<dynamic>? ?? const [];
    final phone = json['phoneNumber'] as String? ?? '';
    final contacts = json['emergencyContacts'] as List<dynamic>? ?? [];
    final rawSchedule = json['checkinScheduleTimes'] as List<dynamic>?;
    final scheduleTimes = rawSchedule != null && rawSchedule.isNotEmpty
        ? rawSchedule.map((e) => e.toString()).toList()
        : const ['21:00'];
    return User(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? json['fullName'] as String? ?? '',
      email: json['email'] as String? ?? '',
      phoneNumber: phone,
      timerIntervalMinutes: json['timerIntervalMinutes'] as int? ?? 720,
      currentStatus: json['currentStatus'] as String? ?? 'SAFE',
      quietHoursStart: json['quietHoursStart'] as String? ?? '23:00',
      quietHoursEnd: json['quietHoursEnd'] as String? ?? '06:00',
      falseAlertGraceMinutes:
          json['falseAlertGraceMinutes'] as int? ?? 3,
      personaType: json['personaType'] as String? ?? 'GENERAL_SOLO',
      consecutiveSoftCheckins: json['consecutiveSoftCheckins'] as int? ?? 0,
      snoozeCountToday: json['snoozeCountToday'] as int? ?? 0,
      pendingFamilyPings: rawPings
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList(),
      nextDeadline: _parseDateTime(json['nextDeadline']),
      sleepModeUntil: _parseDateTime(json['sleepModeUntil']),
      lastCheckinTime: _parseDateTime(json['lastCheckinTime']),
      lastKnownLocation: json['lastKnownLocation'] is Map<String, dynamic>
          ? AppLocation.fromJson(json['lastKnownLocation'] as Map<String, dynamic>)
          : null,
      emergencyContacts: contacts
          .map(
            (item) => EmergencyContact.fromJson(
              Map<String, dynamic>.from(item as Map),
            ),
          )
          .toList(),
      isKycVerified: json['isKycVerified'] as bool? ?? false,
      role: (json['role'] ?? 'user').toString(),
      isHero: json['isHero'] as bool? ?? false,
      heroTier: json['heroTier'] as String? ?? 'NONE',
      professionCategory: json['professionCategory'] as String?,
      credentialNumber: json['credentialNumber'] as String? ?? '',
      credentialName: json['credentialName'] as String? ?? '',
      workingUnit: json['workingUnit'] as String? ?? '',
      yearsOfExperience: (json['yearsOfExperience'] as num?)?.toInt() ?? 0,
      walletBalance: (json['walletBalance'] as num?)?.toInt() ?? 0,
      isProfileSetup: json['isProfileSetup'] as bool? ?? (phone.isNotEmpty && contacts.isNotEmpty),
      checkinEnabled: json['checkinEnabled'] as bool? ?? true,
      checkinMode: json['checkinMode'] as String? ?? 'SCHEDULED',
      checkinScheduleTimes: scheduleTimes,
      checkinPausedUntil: _parseDateTime(json['checkinPausedUntil']),
      checkinPauseReason: json['checkinPauseReason'] as String? ?? '',
      checkinStage: json['checkinStage'] as String? ?? 'SAFE',
      checkinSoundStyle: json['checkinSoundStyle'] as String? ?? 'GENTLE_CHIME',
      checkinSoundUri: json['checkinSoundUri'] as String?,
      checkinVoicePrompt: json['checkinVoicePrompt'] as bool? ?? false,
      checkinBypassSilentOnOverdue:
          json['checkinBypassSilentOnOverdue'] as bool? ?? true,
      hazardAlertRadiusMeters:
          (json['hazardAlertRadiusMeters'] as num?)?.toInt() ?? 500,
    );
  }

  factory User.fromUserModel(UserModel model, {String email = ''}) {
    return User(
      id: model.id,
      name: model.fullName,
      email: email,
      phoneNumber: model.phoneNumber,
      timerIntervalMinutes: model.timerIntervalMinutes,
      currentStatus: model.currentStatus,
      quietHoursStart: model.quietHoursStart,
      quietHoursEnd: model.quietHoursEnd,
      falseAlertGraceMinutes: model.falseAlertGraceMinutes,
      nextDeadline: model.nextDeadline,
      sleepModeUntil: model.sleepModeUntil,
      lastCheckinTime: model.lastCheckinTime,
      lastKnownLocation: model.lastKnownLocation,
      emergencyContacts: model.emergencyContacts
          .map(
            (item) => EmergencyContact(
              name: item.name,
              phone: item.phone,
              relation: item.relation,
            ),
          )
          .toList(),
      isKycVerified: model.isKycVerified,
      role: model.role,
      isHero: model.isHero,
      heroTier: model.heroTier,
      professionCategory: model.professionCategory,
      credentialNumber: model.credentialNumber,
      credentialName: model.credentialName,
      workingUnit: model.workingUnit,
      yearsOfExperience: model.yearsOfExperience,
      walletBalance: model.walletBalance,
      personaType: model.personaType,
      consecutiveSoftCheckins: model.consecutiveSoftCheckins,
      snoozeCountToday: model.snoozeCountToday,
      pendingFamilyPings: model.pendingFamilyPings,
      isProfileSetup: model.isProfileSetup ?? true,
      checkinEnabled: model.checkinEnabled,
      checkinMode: model.checkinMode,
      checkinScheduleTimes: model.checkinScheduleTimes,
      checkinPausedUntil: model.checkinPausedUntil,
      checkinPauseReason: model.checkinPauseReason,
      checkinStage: model.checkinStage,
      checkinSoundStyle: model.checkinSoundStyle,
      checkinSoundUri: model.checkinSoundUri,
      checkinVoicePrompt: model.checkinVoicePrompt,
      checkinBypassSilentOnOverdue: model.checkinBypassSilentOnOverdue,
      hazardAlertRadiusMeters: model.hazardAlertRadiusMeters,
    );
  }
}

class MedicalId {
  String fullName;
  String birthYear;
  String citizenId;
  String permanentAddress;
  String bloodType;
  bool bloodTypeVerified;
  String gender; // MALE | FEMALE | OTHER | ''
  double? heightCm;
  double? weightKg;
  bool isPregnantOrNursing;
  bool organDonor;
  bool carriesEpiPen;
  List<String> implants;
  String allergies;
  String conditions;
  String medications;
  List<AllergyEntry> structuredAllergies;
  List<String> structuredConditions;
  List<StructuredMedication> structuredMedications;
  String emergencyPhone;
  String insuranceProvider;
  String insuranceNumber;
  String doctorName;
  String doctorPhone;
  String preferredHospital;

  MedicalId({
    this.fullName = '',
    this.birthYear = '',
    this.citizenId = '',
    this.permanentAddress = '',
    this.bloodType = 'UNKNOWN',
    this.bloodTypeVerified = false,
    this.gender = '',
    this.heightCm,
    this.weightKg,
    this.isPregnantOrNursing = false,
    this.organDonor = false,
    this.carriesEpiPen = false,
    List<String>? implants,
    this.allergies = '',
    this.conditions = '',
    this.medications = '',
    List<AllergyEntry>? structuredAllergies,
    List<String>? structuredConditions,
    List<StructuredMedication>? structuredMedications,
    this.emergencyPhone = '',
    this.insuranceProvider = '',
    this.insuranceNumber = '',
    this.doctorName = '',
    this.doctorPhone = '',
    this.preferredHospital = '',
  })  : implants = implants ?? <String>[],
        structuredAllergies = structuredAllergies ?? <AllergyEntry>[],
        structuredConditions = structuredConditions ?? <String>[],
        structuredMedications = structuredMedications ?? <StructuredMedication>[];

  double? get bmi {
    final h = heightCm;
    final w = weightKg;
    if (h == null || w == null || h <= 40 || w <= 2) return null;
    final meters = h / 100.0;
    return w / (meters * meters);
  }

  String get bmiCategoryLabel {
    final value = bmi;
    if (value == null) return '';
    if (value < 18.5) return 'Thiếu cân';
    if (value < 23.0) return 'Cân đối';
    if (value < 25.0) return 'Hơi thừa cân';
    return 'Thừa cân';
  }

  int? get ageYears {
    final y = int.tryParse(birthYear.trim());
    if (y == null || y < 1900 || y > DateTime.now().year) return null;
    return DateTime.now().year - y;
  }

  String get genderLabel {
    switch (gender.toUpperCase()) {
      case 'MALE':
        return 'Nam';
      case 'FEMALE':
        return 'Nữ';
      case 'OTHER':
        return 'Khác';
      default:
        return '';
    }
  }

  bool get hasSevereAllergy =>
      structuredAllergies.any((a) => a.isSevere) ||
      allergies.toLowerCase().contains('sốc phản vệ') ||
      allergies.toLowerCase().contains('nặng');

  bool get hasHighRiskMedication =>
      structuredMedications.any((m) => m.isHighRisk) ||
      StructuredMedication.detectHighRisk(medications).isHighRisk;

  bool get hasPacemaker => implants.any(
        (i) => i.toLowerCase().contains('tạo nhịp') || i.toLowerCase().contains('pacemaker'),
      );

  int get completionPercent {
    int score = 0;
    if (fullName.trim().isNotEmpty) score += 20;
    if (birthYear.trim().length == 4) score += 10;
    if (bloodType.trim().isNotEmpty && bloodType.toUpperCase() != 'UNKNOWN') score += 20;
    if (emergencyPhone.trim().length >= 8) score += 15;
    if (allergies.trim().isNotEmpty || structuredAllergies.isNotEmpty) score += 10;
    if (conditions.trim().isNotEmpty || structuredConditions.isNotEmpty) score += 10;
    if (heightCm != null && weightKg != null) score += 5;
    if (insuranceNumber.trim().isNotEmpty || preferredHospital.trim().isNotEmpty) score += 10;
    return score.clamp(0, 100);
  }

  List<String> get missingImportantFields {
    final missing = <String>[];
    if (fullName.trim().isEmpty) missing.add('Họ và tên');
    if (bloodType.trim().isEmpty || bloodType.toUpperCase() == 'UNKNOWN') {
      missing.add('Nhóm máu');
    }
    if (emergencyPhone.trim().length < 8) missing.add('Số người thân khẩn cấp');
    if (allergies.trim().isEmpty && structuredAllergies.isEmpty) {
      missing.add('Dị ứng thuốc/thực phẩm');
    }
    return missing;
  }

  Map<String, dynamic> toJson() => {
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

  factory MedicalId.fromJson(Map<String, dynamic> json) => MedicalId(
    fullName: json['fullName'] as String? ?? '',
    birthYear: json['birthYear'] as String? ?? '',
    citizenId: json['citizenId'] as String? ?? '',
    permanentAddress: json['permanentAddress'] as String? ?? '',
    bloodType: json['bloodType'] as String? ?? 'UNKNOWN',
    bloodTypeVerified: json['bloodTypeVerified'] == true,
    gender: json['gender'] as String? ?? '',
    heightCm: (json['heightCm'] is num)
        ? (json['heightCm'] as num).toDouble()
        : double.tryParse('${json['heightCm'] ?? ''}'),
    weightKg: (json['weightKg'] is num)
        ? (json['weightKg'] as num).toDouble()
        : double.tryParse('${json['weightKg'] ?? ''}'),
    isPregnantOrNursing: json['isPregnantOrNursing'] == true,
    organDonor: json['organDonor'] == true,
    carriesEpiPen: json['carriesEpiPen'] == true,
    implants: (json['implants'] as List<dynamic>?)
            ?.map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList() ??
        <String>[],
    allergies: json['allergies'] as String? ?? '',
    conditions: json['conditions'] as String? ?? '',
    medications: json['medications'] as String? ?? '',
    structuredAllergies: (json['structuredAllergies'] as List<dynamic>?)
            ?.whereType<Map<String, dynamic>>()
            .map(AllergyEntry.fromJson)
            .where((a) => a.name.isNotEmpty)
            .toList() ??
        <AllergyEntry>[],
    structuredConditions: (json['structuredConditions'] as List<dynamic>?)
            ?.map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList() ??
        <String>[],
    structuredMedications: (json['structuredMedications'] as List<dynamic>?)
            ?.whereType<Map<String, dynamic>>()
            .map(StructuredMedication.fromJson)
            .where((m) => m.name.isNotEmpty)
            .toList() ??
        <StructuredMedication>[],
    emergencyPhone: json['emergencyPhone'] as String? ?? '',
    insuranceProvider: json['insuranceProvider'] as String? ?? '',
    insuranceNumber: json['insuranceNumber'] as String? ?? '',
    doctorName: json['doctorName'] as String? ?? '',
    doctorPhone: json['doctorPhone'] as String? ?? '',
    preferredHospital: json['preferredHospital'] as String? ?? '',
  );
}

class Automation {
  String dailyReminderTime;
  bool shakeSos;
  int shakeSensitivity;
  bool fallDetection;
  bool geofenceAutoCheckin;
  bool pillReminder;
  String pillTime;
  bool stepTrackingEnabled;

  Automation({
    this.dailyReminderTime = '08:00',
    this.shakeSos = true,
    this.shakeSensitivity = 3,
    this.fallDetection = false,
    this.geofenceAutoCheckin = true,
    this.pillReminder = false,
    this.pillTime = '08:00',
    this.stepTrackingEnabled = true,
  });

  Map<String, dynamic> toJson() => {
    'dailyReminderTime': dailyReminderTime,
    'shakeSos': shakeSos,
    'shakeSensitivity': shakeSensitivity,
    'fallDetection': fallDetection,
    'geofenceAutoCheckin': geofenceAutoCheckin,
    'pillReminder': pillReminder,
    'pillTime': pillTime,
    'stepTrackingEnabled': stepTrackingEnabled,
  };

  factory Automation.fromJson(Map<String, dynamic> json) => Automation(
    dailyReminderTime: json['dailyReminderTime'] as String? ?? '08:00',
    shakeSos: json['shakeSos'] as bool? ?? true,
    shakeSensitivity: json['shakeSensitivity'] as int? ?? 3,
    fallDetection: json['fallDetection'] as bool? ?? false,
    geofenceAutoCheckin: json['geofenceAutoCheckin'] as bool? ?? true,
    pillReminder: json['pillReminder'] as bool? ?? false,
    pillTime: json['pillTime'] as String? ?? '08:00',
    stepTrackingEnabled: json['stepTrackingEnabled'] as bool? ?? true,
  );
}

class Security {
  String realPin;
  String duressPin;
  bool stealthMode;
  int autoWipeDays;
  bool encryptionEnabled;
  String pinHint;
  bool allowBiometricRecovery;
  bool hasRemoteRealPin;
  bool hasRemoteDuressPin;
  String recoveryEmailMasked;

  Security({
    this.realPin = '',
    this.duressPin = '',
    this.stealthMode = false,
    this.autoWipeDays = 0,
    this.encryptionEnabled = true,
    this.pinHint = '',
    this.allowBiometricRecovery = true,
    this.hasRemoteRealPin = false,
    this.hasRemoteDuressPin = false,
    this.recoveryEmailMasked = '',
  });

  /// True khi người dùng đã tự thiết lập mã PIN riêng (tránh dùng mặc định '1909').
  bool get hasCustomPin => realPin.trim().isNotEmpty || hasRemoteRealPin;
  bool get hasDuressPin => duressPin.trim().isNotEmpty || hasRemoteDuressPin;

  Security copyWith({
    String? realPin,
    String? duressPin,
    bool? stealthMode,
    int? autoWipeDays,
    bool? encryptionEnabled,
    String? pinHint,
    bool? allowBiometricRecovery,
    bool? hasRemoteRealPin,
    bool? hasRemoteDuressPin,
    String? recoveryEmailMasked,
  }) {
    return Security(
      realPin: realPin ?? this.realPin,
      duressPin: duressPin ?? this.duressPin,
      stealthMode: stealthMode ?? this.stealthMode,
      autoWipeDays: autoWipeDays ?? this.autoWipeDays,
      encryptionEnabled: encryptionEnabled ?? this.encryptionEnabled,
      pinHint: pinHint ?? this.pinHint,
      allowBiometricRecovery: allowBiometricRecovery ?? this.allowBiometricRecovery,
      hasRemoteRealPin: hasRemoteRealPin ?? this.hasRemoteRealPin,
      hasRemoteDuressPin: hasRemoteDuressPin ?? this.hasRemoteDuressPin,
      recoveryEmailMasked: recoveryEmailMasked ?? this.recoveryEmailMasked,
    );
  }

  Map<String, dynamic> toJson() => {
    'realPin': realPin,
    'duressPin': duressPin,
    'stealthMode': stealthMode,
    'autoWipeDays': autoWipeDays,
    'encryptionEnabled': encryptionEnabled,
    'pinHint': pinHint,
    'allowBiometricRecovery': allowBiometricRecovery,
    'hasRemoteRealPin': hasRemoteRealPin,
    'hasRemoteDuressPin': hasRemoteDuressPin,
    'recoveryEmailMasked': recoveryEmailMasked,
  };

  factory Security.fromJson(Map<String, dynamic> json) => Security(
    realPin: json['realPin'] as String? ?? '',
    duressPin: json['duressPin'] as String? ?? '',
    stealthMode: json['stealthMode'] as bool? ?? false,
    autoWipeDays: json['autoWipeDays'] as int? ?? 0,
    encryptionEnabled: json['encryptionEnabled'] as bool? ?? true,
    pinHint: json['pinHint'] as String? ?? '',
    allowBiometricRecovery: json['allowBiometricRecovery'] as bool? ?? true,
    hasRemoteRealPin: json['hasRemoteRealPin'] as bool? ?? false,
    hasRemoteDuressPin: json['hasRemoteDuressPin'] as bool? ?? false,
    recoveryEmailMasked: json['recoveryEmailMasked'] as String? ?? '',
  );
}

class VaultEntry {
  const VaultEntry({
    required this.id,
    required this.title,
    required this.hint,
    required this.content,
    this.updatedAt,
  });

  final String id;
  final String title;
  final String hint;
  final String content;
  final DateTime? updatedAt;

  bool get hasContent => content.trim().isNotEmpty;

  VaultEntry copyWith({
    String? id,
    String? title,
    String? hint,
    String? content,
    DateTime? updatedAt,
  }) {
    return VaultEntry(
      id: id ?? this.id,
      title: title ?? this.title,
      hint: hint ?? this.hint,
      content: content ?? this.content,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'hint': hint,
    'content': content,
    'updatedAt': updatedAt?.toIso8601String(),
  };

  factory VaultEntry.fromJson(Map<String, dynamic> json) {
    return VaultEntry(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? '',
      hint: json['hint'] as String? ?? '',
      content: json['content'] as String? ?? '',
      updatedAt: _parseDateTime(json['updatedAt']),
    );
  }
}

class CirclePost {
  const CirclePost({
    required this.id,
    required this.author,
    required this.message,
    required this.moodLabel,
    required this.createdAt,
    required this.scope,
    required this.cheers,
    this.replyItems = const [],
    this.voiceNote = false,
    this.mine = false,
    this.cheeredByMe = false,
  });

  final String id;
  final String author;
  final String message;
  final String moodLabel;
  final DateTime createdAt;
  final CircleScope scope;
  final int cheers;
  final List<CircleReply> replyItems;
  final bool voiceNote;
  final bool mine;
  final bool cheeredByMe;

  int get replies => replyItems.length;

  CirclePost copyWith({
    String? id,
    String? author,
    String? message,
    String? moodLabel,
    DateTime? createdAt,
    CircleScope? scope,
    int? cheers,
    List<CircleReply>? replyItems,
    bool? voiceNote,
    bool? mine,
    bool? cheeredByMe,
  }) {
    return CirclePost(
      id: id ?? this.id,
      author: author ?? this.author,
      message: message ?? this.message,
      moodLabel: moodLabel ?? this.moodLabel,
      createdAt: createdAt ?? this.createdAt,
      scope: scope ?? this.scope,
      cheers: cheers ?? this.cheers,
      replyItems: replyItems ?? this.replyItems,
      voiceNote: voiceNote ?? this.voiceNote,
      mine: mine ?? this.mine,
      cheeredByMe: cheeredByMe ?? this.cheeredByMe,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'author': author,
    'message': message,
    'moodLabel': moodLabel,
    'createdAt': createdAt.toIso8601String(),
    'scope': scope.name,
    'cheers': cheers,
    'replyItems': replyItems.map((item) => item.toJson()).toList(),
    'voiceNote': voiceNote,
    'mine': mine,
    'cheeredByMe': cheeredByMe,
  };

  factory CirclePost.fromJson(Map<String, dynamic> json) {
    return CirclePost(
      id: json['id'] as String? ?? '',
      author: json['author'] as String? ?? '',
      message: json['message'] as String? ?? '',
      moodLabel: json['moodLabel'] as String? ?? '',
      createdAt: _parseDateTime(json['createdAt']) ?? DateTime.now(),
      scope: (json['scope'] as String? ?? 'family') == 'community'
          ? CircleScope.community
          : CircleScope.family,
      cheers: json['cheers'] as int? ?? 0,
      replyItems: (json['replyItems'] as List<dynamic>? ?? const [])
          .map((item) => CircleReply.fromJson(Map<String, dynamic>.from(item as Map)))
          .toList(),
      voiceNote: json['voiceNote'] as bool? ?? false,
      mine: json['mine'] as bool? ?? false,
      cheeredByMe: json['cheeredByMe'] as bool? ?? false,
    );
  }
}

class CircleReply {
  const CircleReply({
    required this.id,
    required this.author,
    required this.message,
    required this.createdAt,
    this.mine = false,
  });

  final String id;
  final String author;
  final String message;
  final DateTime createdAt;
  final bool mine;

  Map<String, dynamic> toJson() => {
    'id': id,
    'author': author,
    'message': message,
    'createdAt': createdAt.toIso8601String(),
    'mine': mine,
  };

  factory CircleReply.fromJson(Map<String, dynamic> json) {
    return CircleReply(
      id: json['id'] as String? ?? '',
      author: json['author'] as String? ?? '',
      message: json['message'] as String? ?? '',
      createdAt: _parseDateTime(json['createdAt']) ?? DateTime.now(),
      mine: json['mine'] as bool? ?? false,
    );
  }
}

class ChatThread {
  const ChatThread({
    required this.id,
    required this.groupLabel,
    required this.name,
    required this.preview,
    required this.updatedAt,
    this.messages = const [],
    this.unread = 0,
    this.battery,
    this.contactPhone,
    this.highlight = false,
  });

  final String id;
  final String groupLabel;
  final String name;
  final String preview;
  final DateTime updatedAt;
  final List<ChatMessage> messages;
  final int unread;
  final String? battery;
  final String? contactPhone;
  final bool highlight;

  ChatThread copyWith({
    String? id,
    String? groupLabel,
    String? name,
    String? preview,
    DateTime? updatedAt,
    List<ChatMessage>? messages,
    int? unread,
    String? battery,
    String? contactPhone,
    bool? highlight,
  }) {
    return ChatThread(
      id: id ?? this.id,
      groupLabel: groupLabel ?? this.groupLabel,
      name: name ?? this.name,
      preview: preview ?? this.preview,
      updatedAt: updatedAt ?? this.updatedAt,
      messages: messages ?? this.messages,
      unread: unread ?? this.unread,
      battery: battery ?? this.battery,
      contactPhone: contactPhone ?? this.contactPhone,
      highlight: highlight ?? this.highlight,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'groupLabel': groupLabel,
    'name': name,
    'preview': preview,
    'updatedAt': updatedAt.toIso8601String(),
    'messages': messages.map((item) => item.toJson()).toList(),
    'unread': unread,
    'battery': battery,
    'contactPhone': contactPhone,
    'highlight': highlight,
  };

  factory ChatThread.fromJson(Map<String, dynamic> json) {
    return ChatThread(
      id: json['id'] as String? ?? '',
      groupLabel: json['groupLabel'] as String? ?? '',
      name: json['name'] as String? ?? '',
      preview: json['preview'] as String? ?? '',
      updatedAt: _parseDateTime(json['updatedAt']) ?? DateTime.now(),
      messages: (json['messages'] as List<dynamic>? ?? const [])
          .map((item) => ChatMessage.fromJson(Map<String, dynamic>.from(item as Map)))
          .toList(),
      unread: json['unread'] as int? ?? 0,
      battery: json['battery'] as String?,
      contactPhone: json['contactPhone'] as String?,
      highlight: json['highlight'] as bool? ?? false,
    );
  }
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.sender,
    required this.content,
    required this.createdAt,
    this.mine = false,
    this.isSystem = false,
    this.voiceSeconds,
    this.voicePath,
  });

  final String id;
  final String sender;
  final String content;
  final DateTime createdAt;
  final bool mine;
  final bool isSystem;
  final int? voiceSeconds;
  final String? voicePath;

  bool get isVoiceNote =>
      (voicePath != null && voicePath!.isNotEmpty) ||
      (voiceSeconds != null && voiceSeconds! > 0);

  Map<String, dynamic> toJson() => {
    'id': id,
    'sender': sender,
    'content': content,
    'createdAt': createdAt.toIso8601String(),
    'mine': mine,
    'isSystem': isSystem,
    'voiceSeconds': voiceSeconds,
    'voicePath': voicePath,
  };

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    return ChatMessage(
      id: json['id'] as String? ?? '',
      sender: json['sender'] as String? ?? '',
      content: json['content'] as String? ?? '',
      createdAt: _parseDateTime(json['createdAt']) ?? DateTime.now(),
      mine: json['mine'] as bool? ?? false,
      isSystem: json['isSystem'] as bool? ?? false,
      voiceSeconds: json['voiceSeconds'] as int?,
      voicePath: json['voicePath'] as String?,
    );
  }
}

class HeroProfile {
  const HeroProfile({
    this.id = '',
    required this.name,
    required this.location,
    required this.rating,
    required this.rescues,
    required this.verified,
    required this.distanceKm,
    this.isOnlineForRescue = false,
    this.dutyRadiusKm = 3,
    this.heroRankTitle = 'Hiệp Sĩ Đồng Hành',
    this.nextRankTarget = 5,
    this.professionCategory = '',
    this.workingUnit = '',
    this.thankYouCount = 0,
    this.heroBio = '',
    this.isInCooldown = false,
  });

  final String id;
  final String name;
  final String location;
  final double rating;
  final int rescues;
  final bool verified;
  final double distanceKm;
  final bool isOnlineForRescue;
  final int dutyRadiusKm;
  final String heroRankTitle;
  final int nextRankTarget;
  final String professionCategory;
  final String workingUnit;
  final int thankYouCount;
  final String heroBio;
  final bool isInCooldown;

  String get effectiveId => id.isNotEmpty ? id : name.toLowerCase().replaceAll(' ', '_');

  factory HeroProfile.fromBackendJson(Map<String, dynamic> json) {
    final rescues = (json['rescuesCount'] ?? json['rescues_count'] ?? 0) as num;
    final avgRating = (json['avgRating'] ?? json['trustScore'] ?? 4.8) as num;
    final dist = json['distanceKm'];
    return HeroProfile(
      id: (json['id'] ?? json['_id'] ?? '').toString(),
      name: (json['fullName'] ?? json['name'] ?? 'Hiệp sĩ SafeSolo').toString(),
      location: (json['workingUnit']?.toString().isNotEmpty == true)
          ? json['workingUnit'].toString()
          : ((json['approxAddress']?.toString().isNotEmpty == true)
              ? json['approxAddress'].toString()
              : 'Khu vực hoạt động'),
      rating: avgRating.toDouble().clamp(1.0, 5.0),
      rescues: rescues.toInt(),
      verified: json['isKycVerified'] == true || json['is_kyc_verified'] == true,
      distanceKm: dist is num ? dist.toDouble() : 0.0,
      isOnlineForRescue: json['isOnlineForRescue'] == true,
      dutyRadiusKm: ((json['dutyRadiusKm'] ?? 3) as num).toInt(),
      heroRankTitle: json['heroRankTitle']?.toString() ?? 'Hiệp Sĩ Đồng Hành',
      nextRankTarget: ((json['nextRankTarget'] ?? 5) as num).toInt(),
      professionCategory: json['professionCategory']?.toString() ?? '',
      workingUnit: json['workingUnit']?.toString() ?? '',
      thankYouCount: ((json['thankYouCount'] ?? 0) as num).toInt(),
      heroBio: json['heroBio']?.toString() ?? '',
      isInCooldown: json['isInCooldown'] == true,
    );
  }

  HeroProfile copyWith({
    String? id,
    String? name,
    String? location,
    double? rating,
    int? rescues,
    bool? verified,
    double? distanceKm,
    bool? isOnlineForRescue,
    int? dutyRadiusKm,
    String? heroRankTitle,
    int? nextRankTarget,
    String? professionCategory,
    String? workingUnit,
    int? thankYouCount,
    String? heroBio,
    bool? isInCooldown,
  }) {
    return HeroProfile(
      id: id ?? this.id,
      name: name ?? this.name,
      location: location ?? this.location,
      rating: rating ?? this.rating,
      rescues: rescues ?? this.rescues,
      verified: verified ?? this.verified,
      distanceKm: distanceKm ?? this.distanceKm,
      isOnlineForRescue: isOnlineForRescue ?? this.isOnlineForRescue,
      dutyRadiusKm: dutyRadiusKm ?? this.dutyRadiusKm,
      heroRankTitle: heroRankTitle ?? this.heroRankTitle,
      nextRankTarget: nextRankTarget ?? this.nextRankTarget,
      professionCategory: professionCategory ?? this.professionCategory,
      workingUnit: workingUnit ?? this.workingUnit,
      thankYouCount: thankYouCount ?? this.thankYouCount,
      heroBio: heroBio ?? this.heroBio,
      isInCooldown: isInCooldown ?? this.isInCooldown,
    );
  }
}

class RadarIncident {
  const RadarIncident({
    required this.id,
    required this.title,
    required this.locationLabel,
    required this.distanceKm,
    required this.severity,
    required this.reportedAt,
    required this.status,
  });

  final String id;
  final String title;
  final String locationLabel;
  final double distanceKm;
  final int severity;
  final DateTime reportedAt;
  final String status;
}

class AppProvider with ChangeNotifier, WidgetsBindingObserver {
  AppProvider({
    ApiService? apiService,
    LocationService? locationService,
  })  : _api = apiService ?? ApiService(),
        _locationService = locationService ?? LocationService() {
    WidgetsBinding.instance.addObserver(this);
    _bootstrap();
  }

  static const _storageKey = 'safesolo_state_v3';

  final ApiService _api;
  final LocationService _locationService;
  final NotificationService _notifications = NotificationService.instance;
  final PushNotificationService _pushNotifications =
      PushNotificationService.instance;
  final AudioNoteService _audioNoteService = AudioNoteService();
  bool _isQuietHoursMode = false;
  bool get isQuietHoursMode => _isQuietHoursMode;

  User? _user;
  String? _authToken;
  String? get authToken => _authToken;
  String? _refreshToken;
  String? get refreshToken => _refreshToken;
  String? _currentSessionId;
  String? get currentSessionId => _currentSessionId;
  List<String> _recentGmailAccounts = const [];
  List<String> get recentGmailAccounts => List.unmodifiable(_recentGmailAccounts);
  Map<String, dynamic>? _trustedDeviceProfile;
  Map<String, dynamic>? get trustedDeviceProfile =>
      _trustedDeviceProfile == null ? null : Map<String, dynamic>.from(_trustedDeviceProfile!);
  bool get hasTrustedQuickLogin =>
      _trustedDeviceProfile != null &&
      (_trustedDeviceProfile!['email']?.toString().isNotEmpty ?? false) &&
      (_trustedDeviceProfile!['trustedDeviceToken']?.toString().isNotEmpty ?? false);
  static const String _authPortalPrefsKey = 'safesolo_auth_portal_prefs_v1';
  static const String _realSafetyPrefsKey = 'safesolo_real_safety_prefs_v22';
  bool _directCallEmergencyEnabled = false;
  bool get directCallEmergencyEnabled => _directCallEmergencyEnabled;
  bool _committeeDemoModeEnabled = false;
  bool get committeeDemoModeEnabled => _committeeDemoModeEnabled;
  bool _aiFloatingOrbEnabled = true;
  bool get aiFloatingOrbEnabled => _aiFloatingOrbEnabled;
  bool _aiAutoSpeakEnabled = false;
  bool get aiAutoSpeakEnabled => _aiAutoSpeakEnabled;
  String _aiPersonaStyle = 'FUNNY_FRIENDLY'; // FUNNY_FRIENDLY | WARM_CARE | EXPERT_CALM
  String get aiPersonaStyle => _aiPersonaStyle;
  Map<String, dynamic>? _activeIncomingGuardianSos;
  Map<String, dynamic>? get activeIncomingGuardianSos =>
      _activeIncomingGuardianSos == null ? null : Map<String, dynamic>.from(_activeIncomingGuardianSos!);
  Map<String, dynamic>? _lastCancelledGuardianSos;
  Map<String, dynamic>? get lastCancelledGuardianSos =>
      _lastCancelledGuardianSos == null ? null : Map<String, dynamic>.from(_lastCancelledGuardianSos!);
  double? _liveHeroLat;
  double? _liveHeroLng;
  double? get liveHeroLat => _liveHeroLat;
  double? get liveHeroLng => _liveHeroLng;
  bool _isMotionVerificationOpen = false;

  Future<void> setDirectCallEmergencyEnabled(bool enabled) async {
    _directCallEmergencyEnabled = enabled;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('${_realSafetyPrefsKey}_direct_call', enabled);
    } catch (_) {}
    notifyListeners();
  }

  Future<void> setCommitteeDemoModeEnabled(bool enabled) async {
    _committeeDemoModeEnabled = enabled;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('${_realSafetyPrefsKey}_demo_mode', enabled);
    } catch (_) {}
    notifyListeners();
  }

  Future<void> setAiFloatingOrbEnabled(bool enabled) async {
    _aiFloatingOrbEnabled = enabled;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('${_realSafetyPrefsKey}_ai_floating_orb', enabled);
    } catch (_) {}
    notifyListeners();
  }

  Future<void> setAiAutoSpeakEnabled(bool enabled) async {
    _aiAutoSpeakEnabled = enabled;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('${_realSafetyPrefsKey}_ai_auto_speak', enabled);
    } catch (_) {}
  }

  /// Nhóm 47: Chọn & đồng bộ phong cách trò chuyện SoloCare AI 4.0 (FUNNY_FRIENDLY | WARM_CARE | EXPERT_CALM).
  Future<void> setAiPersonaStyle(String style) async {
    final normalized = style.trim().toUpperCase();
    if (!const {'FUNNY_FRIENDLY', 'WARM_CARE', 'EXPERT_CALM'}.contains(normalized)) return;
    if (_aiPersonaStyle == normalized) return;
    _aiPersonaStyle = normalized;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('${_realSafetyPrefsKey}_ai_persona_style', normalized);
    } catch (_) {}
    final uid = _user?.id;
    if (uid != null && uid.isNotEmpty && !WatchSyncManager.kIsTesting) {
      unawaited(
        ApiService.instance
            .updateSoloCareProfile(uid, personaStyle: normalized)
            .catchError((_) => <String, dynamic>{}),
      );
    }
  }

  /// Nhóm 30 + Nhóm 47: Đóng gói ngữ cảnh sống thực tế gửi lên SoloCare AI 4.0 để cá nhân hóa & gợi ý thao tác 1 chạm.
  Map<String, dynamic> buildSoloCareLiveContext({String? activeTab}) {
    final now = DateTime.now();
    final deadline = _user?.nextDeadline ?? now.add(Duration(hours: graceHours));
    final remainingMinutes = deadline.difference(now).inMinutes;
    final hr = WearOsService.instance.heartRate;
    final spo2 = WearOsService.instance.spO2;
    final lat = _liveHeroLat ?? _user?.lastKnownLocation?.lat;
    final lng = _liveHeroLng ?? _user?.lastKnownLocation?.lng;

    return {
      if (activeTab != null && activeTab.trim().isNotEmpty) 'activeTab': activeTab.trim(),
      'language': _language == AppLanguage.en ? 'en' : 'vi',
      'userName': _user?.name ?? '',
      'personaStyle': _aiPersonaStyle,
      'graceHours': graceHours,
      'remainingMinutes': remainingMinutes,
      'streak': _streak,
      'unreadChatCount': totalUnreadChatCount,
      'bloodType': _medical.bloodType,
      'missingMedicalInfo': shouldShowMedicalOnboardingNudge,
      'fallDetectionEnabled': _automation.fallDetection,
      'shakeSosEnabled': _automation.shakeSos,
      'shakeSensitivity': _automation.shakeSensitivity,
      if (hr > 0) 'heartRate': hr,
      if (spo2 > 0) 'spo2': spo2,
      'watchConnected': WearOsService.instance.isPaired,
      'missedMedsCount': 0,
      'stepsToday': stepsToday,
      'isVacation': isVacation,
      'nightShieldActive': _isNightShieldActive,
      'activeJourney': _activeJourney != null,
      'isDarkMode': _isDarkMode,
      'guardiansCount': _user?.emergencyContacts.length ?? 0,
      'ringtoneStyle': _user?.checkinSoundStyle ?? 'GENTLE_CHIME',
      if (lat != null && lat != 0) 'lat': lat,
      if (lng != null && lng != 0) 'lng': lng,
    };
  }

  Map<String, dynamic>? _pendingWelfareCheck;
  Map<String, dynamic>? get pendingWelfareCheck => _pendingWelfareCheck;
  String? _customRingtoneTitle;
  String? get customRingtoneTitle => _customRingtoneTitle;
  bool _useCheckinMelodyForCalls = true;
  bool get useCheckinMelodyForCalls => _useCheckinMelodyForCalls;

  Future<void> setUseCheckinMelodyForCalls(bool enabled) async {
    _useCheckinMelodyForCalls = enabled;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('safesolo_use_ringtone_for_calls', enabled);
    } catch (_) {}
    if (!kIsWeb && !WatchSyncManager.kIsTesting) {
      final u = _user;
      final uri = (enabled &&
              u != null &&
              u.checkinSoundStyle == 'CUSTOM_SYSTEM_RINGTONE' &&
              (u.checkinSoundUri ?? '').isNotEmpty)
          ? u.checkinSoundUri
          : null;
      await NativeAlarmBridge.instance.setCallRingtone(uri);
    }
    notifyListeners();
  }

  void dismissPendingWelfareCheck() {
    _pendingWelfareCheck = null;
    notifyListeners();
  }

  void clearIncomingGuardianSos() {
    _activeIncomingGuardianSos = null;
    notifyListeners();
  }

  Future<void> _loadRealSafetyPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _directCallEmergencyEnabled =
          prefs.getBool('${_realSafetyPrefsKey}_direct_call') ?? false;
      _committeeDemoModeEnabled =
          prefs.getBool('${_realSafetyPrefsKey}_demo_mode') ?? false;
      _aiFloatingOrbEnabled =
          prefs.getBool('${_realSafetyPrefsKey}_ai_floating_orb') ?? true;
      _aiAutoSpeakEnabled =
          prefs.getBool('${_realSafetyPrefsKey}_ai_auto_speak') ?? false;
      final savedPersona = prefs.getString('${_realSafetyPrefsKey}_ai_persona_style');
      if (savedPersona != null &&
          const {'FUNNY_FRIENDLY', 'WARM_CARE', 'EXPERT_CALM'}.contains(savedPersona)) {
        _aiPersonaStyle = savedPersona;
      }
      final savedRingtoneTitle = prefs.getString('safesolo_custom_ringtone_title');
      if (savedRingtoneTitle != null && savedRingtoneTitle.trim().isNotEmpty) {
        _customRingtoneTitle = savedRingtoneTitle.trim();
      }
      _useCheckinMelodyForCalls =
          prefs.getBool('safesolo_use_ringtone_for_calls') ?? true;
    } catch (_) {}
  }

  int? _requestedTabIndex;
  int? get requestedTabIndex => _requestedTabIndex;
  String? _pendingChatRoomId;
  String? _pendingChatTargetUserId;
  String? _pendingChatTargetName;
  String? _activeChatRoomId;
  String? get activeChatRoomId => _activeChatRoomId;
  final Map<String, int> _unreadByRoomId = {};
  final Set<String> _recentNotifiedChatMsgIds = {};

  Map<String, int> get unreadByRoomId => Map.unmodifiable(_unreadByRoomId);
  int unreadCountForRoom(String roomId) => _unreadByRoomId[roomId] ?? 0;
  int get totalUnreadChatCount =>
      _unreadByRoomId.values.fold<int>(0, (sum, count) => sum + (count > 0 ? count : 0));

  void setActiveChatRoom(String? roomId) {
    final clean = roomId?.trim();
    _activeChatRoomId = (clean == null || clean.isEmpty) ? null : clean;
    if (_activeChatRoomId != null) {
      unawaited(markChatRoomAsRead(_activeChatRoomId!));
    }
  }

  Future<void> markChatRoomAsRead(String roomId, {bool notifyServer = true}) async {
    final clean = roomId.trim();
    if (clean.isEmpty) return;
    final removed = _unreadByRoomId.remove(clean);
    var localChanged = false;
    _chatThreads = _chatThreads.map((t) {
      if (t.id == clean && t.unread > 0) {
        localChanged = true;
        return t.copyWith(unread: 0);
      }
      return t;
    }).toList();
    if (removed != null || localChanged) {
      notifyListeners();
    }
    if (notifyServer && !WatchSyncManager.kIsTesting) {
      try {
        await ChatService.instance.markRoomAsRead(
          clean,
          token: _authToken,
          userId: _user?.id,
        );
      } catch (_) {}
    }
  }

  void syncUnreadFromInbox(List<Map<String, dynamic>> rooms) {
    var changed = false;
    final seenIds = <String>{};
    for (final room in rooms) {
      final rid = (room['id'] ?? room['_id'] ?? '').toString().trim();
      if (rid.isEmpty) continue;
      final roomType = (room['roomType'] ?? 'DIRECT').toString().toUpperCase();
      final relStatus = (room['relationStatus'] ?? '').toString().trim().toUpperCase();
      final chatCategory = (room['chatCategory'] ?? '').toString().trim().toUpperCase();
      final isHiddenNonFriend = relStatus == 'BLOCKED' ||
          room['isBlocked'] == true ||
          chatCategory == 'BLOCKED' ||
          chatCategory == 'UNFRIENDED' ||
          (roomType == 'DIRECT' && room['isFriend'] == false);
      if (isHiddenNonFriend) continue;
      seenIds.add(rid);
      final rawUnread = (room['unreadCount'] as num?)?.toInt() ?? 0;
      final effective = (_activeChatRoomId == rid) ? 0 : (rawUnread > 0 ? rawUnread : 0);
      final prev = _unreadByRoomId[rid] ?? 0;
      if (effective == 0) {
        if (_unreadByRoomId.containsKey(rid)) {
          _unreadByRoomId.remove(rid);
          changed = true;
        }
      } else if (prev != effective) {
        _unreadByRoomId[rid] = effective;
        changed = true;
      }
    }
    for (final existingId in _unreadByRoomId.keys.toList()) {
      if (!seenIds.contains(existingId)) {
        _unreadByRoomId.remove(existingId);
        changed = true;
      }
    }
    if (changed) {
      notifyListeners();
    }
  }

  Future<void> _syncInboxUnreadCounts() async {
    if (WatchSyncManager.kIsTesting) return;
    final uid = _user?.id ?? '';
    if ((_authToken == null || _authToken!.isEmpty) && uid.isEmpty) return;
    try {
      final rooms = await ChatService.instance.getInbox(
        token: _authToken,
        userId: uid,
      );
      syncUnreadFromInbox(rooms);
    } catch (_) {}
  }

  void openChatRoomFromNotification({
    String? roomId,
    String? senderName,
  }) {
    requestOpenMessagesTab(
      roomId: roomId,
      targetName: senderName,
    );
    final nav = AppConstants.navigatorKey.currentState;
    if (nav != null && nav.canPop()) {
      nav.popUntil((route) => route.isFirst);
    }
  }

  void requestOpenMessagesTab({
    String? roomId,
    String? targetUserId,
    String? targetName,
  }) {
    _pendingChatRoomId = roomId;
    _pendingChatTargetUserId = targetUserId;
    _pendingChatTargetName = targetName;
    _requestedTabIndex = 2; // BottomTab.messages
    notifyListeners();
  }

  /// Nhóm 30: Chuyển trực tiếp sang một tab chính (0: Home, 1: Circle, 2: Messages, 3: Heroes, 4: Settings).
  void requestTabSwitch(int index) {
    if (index < 0 || index > 4) return;
    _requestedTabIndex = index;
    notifyListeners();
  }

  int? consumeRequestedTabIndex() {
    final value = _requestedTabIndex;
    _requestedTabIndex = null;
    return value;
  }

  Map<String, String?> consumePendingChatTarget() {
    final result = <String, String?>{
      'roomId': _pendingChatRoomId,
      'targetUserId': _pendingChatTargetUserId,
      'targetName': _pendingChatTargetName,
    };
    _pendingChatRoomId = null;
    _pendingChatTargetUserId = null;
    _pendingChatTargetName = null;
    return result;
  }

  void _connectRealtimeHub() {
    final uid = _user?.id ?? '';
    if ((_authToken == null || _authToken!.isEmpty) && uid.isEmpty) return;
    ChatService.instance.connectSession(token: _authToken, userId: uid);
    ChatService.instance.addMessageListener(_onChatMessageReceived);
    ChatService.instance.addInboxListener(_onInboxEventReceived);
    ChatService.instance.addRadarListener(_onRadarEventReceived);
    SafeCallService.instance.bindSocket();
    FriendService.instance.bindSession(token: _authToken, userId: uid);
    NotificationService.instance.setChatNotificationTapHandler(
      (roomId, {senderName}) => openChatRoomFromNotification(
        roomId: roomId,
        senderName: senderName,
      ),
    );
    PushNotificationService.instance.setChatPushHandlers(
      onTap: (roomId, {senderName}) => openChatRoomFromNotification(
        roomId: roomId,
        senderName: senderName,
      ),
      activeRoomIdProvider: () => _activeChatRoomId,
    );
    _syncFamilyRoom();
    unawaited(_syncInboxUnreadCounts());
    _bindNativeCheckinAlarmListener();
    unawaited(syncNativeCheckinAlarms());
  }

  final StreamController<Map<String, dynamic>> _heroDispatchController =
      StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get heroDispatchStream => _heroDispatchController.stream;
  Map<String, dynamic>? _latestIncomingHeroDispatch;
  Map<String, dynamic>? get latestIncomingHeroDispatch => _latestIncomingHeroDispatch;
  DateTime? _lastHeroDispatchOpenAt;
  bool _isTriggeringUnifiedSos = false;
  DateTime? _lastUnifiedSosAt;

  void _bindNativeCheckinAlarmListener() {
    if (kIsWeb || WatchSyncManager.kIsTesting) return;
    NativeAlarmBridge.instance.setCheckinAlarmListener(_openCheckinAlarmPage);
    NativeAlarmBridge.instance.setEmergencyLaunchListener(_handleNativeEmergencyLaunch);
    PushNotificationService.instance.setRescuePushHandler((type, data) {
      if (type == 'HERO_DISPATCH_REQUEST') {
        _openHeroIncomingDispatchPage(data);
      } else if (type == 'GUARDIAN_SOS_ALERT' || type == 'SOS_ALERT') {
        _openGuardianIncomingSosPage(data);
      }
    });
    unawaited(
      NativeAlarmBridge.instance.consumePendingCheckinAlarm().then((payload) {
        if (payload != null) {
          _openCheckinAlarmPage(payload);
        }
      }),
    );
    unawaited(
      NativeAlarmBridge.instance.consumePendingEmergencyAction().then((payload) {
        if (payload != null) {
          _handleNativeEmergencyLaunch(payload);
        }
      }),
    );
  }

  void _handleNativeEmergencyLaunch(Map<String, dynamic> payload) {
    final action = (payload['action'] ?? '').toString().toUpperCase();
    if (action == 'HERO_DISPATCH_ALERT') {
      _openHeroIncomingDispatchPage(payload);
    } else if (action == 'GUARDIAN_SOS_ALERT') {
      _openGuardianIncomingSosPage(payload);
    }
  }

  void _openHeroIncomingDispatchPage(Map<String, dynamic> payload) {
    _latestIncomingHeroDispatch = Map<String, dynamic>.from(payload);
    _heroDispatchController.add(_latestIncomingHeroDispatch!);
    final nav = AppConstants.navigatorKey.currentState;
    if (nav == null || WatchSyncManager.kIsTesting) return;
    final now = DateTime.now();
    if (_lastHeroDispatchOpenAt != null &&
        now.difference(_lastHeroDispatchOpenAt!).inSeconds < 4) {
      return;
    }
    _lastHeroDispatchOpenAt = now;
    nav.push(
      MaterialPageRoute<void>(
        builder: (_) => HeroIncomingDispatchPage(dispatchPayload: payload),
      ),
    );
  }

  void _openGuardianIncomingSosPage(Map<String, dynamic> payload) {
    final nav = AppConstants.navigatorKey.currentState;
    if (nav == null || WatchSyncManager.kIsTesting) return;
    nav.push(
      MaterialPageRoute<void>(
        builder: (_) => GuardianIncomingSosPage(alertPayload: payload),
      ),
    );
  }

  /// Nhóm 29: Cổng phát SOS hợp nhất duy nhất cho mọi điểm kích hoạt (Home, Widget, CheckinAlarm, ActiveJourney, Fall/Shake).
  /// Chống bắn đúp 2-3 lần và luôn đảm bảo có RescueIncident thật trước khi mở SosMapPage.
  Future<RescueIncidentModel?> triggerUnifiedSos({
    String incidentType = 'MANUAL_SOS_P1',
    String? details,
    int severity = 2,
    String severityLevel = 'P1_CRITICAL',
    bool openSosMap = true,
  }) async {
    final now = DateTime.now();
    if (_isTriggeringUnifiedSos ||
        (_lastUnifiedSosAt != null &&
            now.difference(_lastUnifiedSosAt!).inSeconds < 5 &&
            _activeRescueIncident != null &&
            _activeRescueIncident!.isActive)) {
      if (openSosMap && !WatchSyncManager.kIsTesting) {
        final nav = AppConstants.navigatorKey.currentState;
        nav?.push(MaterialPageRoute<void>(builder: (_) => const SosMapPage()));
      }
      return _activeRescueIncident;
    }

    _isTriggeringUnifiedSos = true;
    _lastUnifiedSosAt = now;
    try {
      final incident = await triggerEmergencyIncident(
        incidentType: incidentType,
        details: details,
        severity: severity,
        severityLevel: severityLevel,
      );
      if (openSosMap && !WatchSyncManager.kIsTesting) {
        final nav = AppConstants.navigatorKey.currentState;
        nav?.push(MaterialPageRoute<void>(builder: (_) => const SosMapPage()));
      }
      return incident;
    } finally {
      _isTriggeringUnifiedSos = false;
    }
  }

  void _openCheckinAlarmPage(Map<String, dynamic> payload) {
    final nav = AppConstants.navigatorKey.currentState;
    if (nav == null || WatchSyncManager.kIsTesting) return;
    nav.push(
      MaterialPageRoute<void>(
        builder: (_) => CheckinAlarmPage(alarmPayload: payload),
      ),
    );
  }

  Future<void> syncNativeCheckinAlarms() async {
    if (kIsWeb || WatchSyncManager.kIsTesting) return;
    final u = _user;
    // Đồng bộ nhạc chuông cuộc gọi SafeCall nếu người dùng chọn dùng chung nhạc Jazz/Cổ điển/Tự chọn
    final callRingtoneUri = (_useCheckinMelodyForCalls &&
            u != null &&
            u.checkinSoundStyle == 'CUSTOM_SYSTEM_RINGTONE' &&
            (u.checkinSoundUri ?? '').isNotEmpty)
        ? u.checkinSoundUri
        : null;
    await NativeAlarmBridge.instance.setCallRingtone(callRingtoneUri);

    if (u == null || !u.checkinEnabled || isVacation) {
      await NativeAlarmBridge.instance.cancelCheckinAlarms(
        disableInPrefs: u == null || !u.checkinEnabled,
      );
      return;
    }
    final nextDl = u.nextDeadline;
    if (nextDl == null) return;
    final slotLabel =
        '${nextDl.hour.toString().padLeft(2, '0')}:${nextDl.minute.toString().padLeft(2, '0')}';
    final reminderBefore = (u.personaType == 'ELDERLY' ||
            u.personaType == 'ELDERLY_CARE' ||
            u.personaType == 'CHRONIC_ILLNESS')
        ? 20
        : 15;
    await NativeAlarmBridge.instance.scheduleCheckinAlarms(
      enabled: u.checkinEnabled,
      nextDeadline: nextDl,
      reminderBeforeMinutes: reminderBefore,
      soundStyle: u.checkinSoundStyle,
      soundUri: u.checkinSoundUri,
      voicePrompt: u.checkinVoicePrompt,
      bypassSilent: u.checkinBypassSilentOnOverdue,
      quietStart: u.quietHoursStart,
      quietEnd: u.quietHoursEnd,
      pausedUntil: u.checkinPausedUntil ?? u.sleepModeUntil,
      slotLabel: slotLabel,
      userId: u.id,
      apiBaseUrl: AppConstants.backendBaseUrl,
      authToken: _authToken ?? '',
    );
  }

  /// Tính mốc điểm danh kế tiếp ở phía local (dùng cho fallback offline & kiểm thử)
  /// đồng bộ hoàn toàn với `computeNextCheckinDeadline` phía backend.
  static DateTime computeLocalNextCheckinDeadline({
    required String checkinMode,
    required int timerIntervalMinutes,
    required List<String> checkinScheduleTimes,
    DateTime? pausedUntil,
    DateTime? now,
  }) {
    final baseNow = now ?? DateTime.now();
    final effectiveNow =
        (pausedUntil != null && pausedUntil.isAfter(baseNow)) ? pausedUntil : baseNow;

    if (checkinMode == 'INTERVAL') {
      final safeMins = timerIntervalMinutes.clamp(30, 168 * 60);
      return effectiveNow.add(Duration(minutes: safeMins));
    }

    final parsedMinutes = <int>{};
    for (final raw in checkinScheduleTimes) {
      final parts = raw.trim().split(':');
      if (parts.length != 2) continue;
      final h = int.tryParse(parts[0]);
      final m = int.tryParse(parts[1]);
      if (h != null && m != null && h >= 0 && h <= 23 && m >= 0 && m <= 59) {
        parsedMinutes.add(h * 60 + m);
      }
    }
    final sorted = (parsedMinutes.isEmpty ? <int>[21 * 60] : parsedMinutes.toList())
      ..sort();

    for (var dayOffset = 0; dayOffset <= 2; dayOffset++) {
      for (final slotMin in sorted) {
        final candidate = DateTime(
          effectiveNow.year,
          effectiveNow.month,
          effectiveNow.day + dayOffset,
          slotMin ~/ 60,
          slotMin % 60,
        );
        if (candidate.isAfter(effectiveNow)) {
          return candidate;
        }
      }
    }
    return effectiveNow.add(const Duration(hours: 24));
  }

  void _syncTimerToWatch() {
    if (kIsWeb || WatchSyncManager.kIsTesting) return;
    try {
      final nextDl = effectiveNextDeadline;
      final diffSec = nextDl.difference(DateTime.now()).inSeconds;
      WatchSyncManager.instance.sendTimerSync(
        remainingSeconds: diffSec > 0 ? diffSec : 60,
        deadline: nextDl.toIso8601String(),
      );
    } catch (_) {}
  }

  Future<void> updateCheckinSchedule({
    bool? checkinEnabled,
    String? checkinMode,
    List<String>? checkinScheduleTimes,
    int? timerIntervalMinutes,
    String? personaType,
    bool applyPersonaPreset = false,
    String? quietHoursStart,
    String? quietHoursEnd,
    int? pauseDurationHours,
    bool clearPause = false,
    String? checkinPauseReason,
    String? checkinSoundStyle,
    String? checkinSoundUri,
    String? customRingtoneTitle,
    bool? checkinVoicePrompt,
    bool? checkinBypassSilentOnOverdue,
  }) async {
    final current = _user;
    if (current == null) return;
    if (customRingtoneTitle != null) {
      _customRingtoneTitle = customRingtoneTitle;
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('safesolo_custom_ringtone_title', customRingtoneTitle);
      } catch (_) {}
    }
    final payload = <String, dynamic>{
      if (checkinEnabled != null) 'checkinEnabled': checkinEnabled,
      if (checkinMode != null) 'checkinMode': checkinMode,
      if (checkinScheduleTimes != null)
        'checkinScheduleTimes': checkinScheduleTimes,
      if (timerIntervalMinutes != null)
        'timerIntervalMinutes': timerIntervalMinutes,
      'timezoneOffsetMinutes': DateTime.now().timeZoneOffset.inMinutes,
      if (personaType != null) 'personaType': personaType,
      if (applyPersonaPreset) 'applyPersonaPreset': true,
      if (quietHoursStart != null) 'quietHoursStart': quietHoursStart,
      if (quietHoursEnd != null) 'quietHoursEnd': quietHoursEnd,
      if (pauseDurationHours != null && pauseDurationHours > 0)
        'pauseDurationHours': pauseDurationHours,
      if (clearPause) 'checkinPausedUntil': null,
      if (checkinPauseReason != null) 'checkinPauseReason': checkinPauseReason,
      if (checkinSoundStyle != null) 'checkinSoundStyle': checkinSoundStyle,
      if (checkinSoundUri != null) 'checkinSoundUri': checkinSoundUri,
      if (checkinVoicePrompt != null) 'checkinVoicePrompt': checkinVoicePrompt,
      if (checkinBypassSilentOnOverdue != null)
        'checkinBypassSilentOnOverdue': checkinBypassSilentOnOverdue,
    };

    try {
      final updatedModel = await _api.updateCheckinSchedule(current.id, payload);
      _user = User.fromUserModel(updatedModel, email: current.email);
    } catch (e) {
      debugPrint('[AppProvider.updateCheckinSchedule] Offline fallback: $e');
      DateTime? pausedUntil = current.checkinPausedUntil;
      if (clearPause) {
        pausedUntil = null;
      } else if (pauseDurationHours != null && pauseDurationHours > 0) {
        pausedUntil = DateTime.now().add(Duration(hours: pauseDurationHours));
      }
      final nextMode = checkinMode ??
          (checkinScheduleTimes != null ? 'SCHEDULED' : current.checkinMode);
      final nextSlots = checkinScheduleTimes ?? current.checkinScheduleTimes;
      final nextInterval = timerIntervalMinutes ?? current.timerIntervalMinutes;
      final computedDeadline = computeLocalNextCheckinDeadline(
        checkinMode: nextMode,
        timerIntervalMinutes: nextInterval,
        checkinScheduleTimes: nextSlots,
        pausedUntil: pausedUntil ?? current.sleepModeUntil,
      );
      _user = current.copyWith(
        checkinEnabled: checkinEnabled,
        checkinMode: nextMode,
        checkinScheduleTimes: nextSlots,
        timerIntervalMinutes: nextInterval,
        nextDeadline: computedDeadline,
        checkinStage: checkinEnabled == false
            ? 'PAUSED'
            : (pausedUntil != null && pausedUntil.isAfter(DateTime.now())
                ? 'PAUSED'
                : 'SAFE'),
        personaType: personaType,
        quietHoursStart: quietHoursStart,
        quietHoursEnd: quietHoursEnd,
        checkinPausedUntil: pausedUntil,
        clearCheckinPausedUntil: clearPause,
        checkinPauseReason: checkinPauseReason,
        checkinSoundStyle: checkinSoundStyle,
        checkinSoundUri: checkinSoundUri,
        checkinVoicePrompt: checkinVoicePrompt,
        checkinBypassSilentOnOverdue: checkinBypassSilentOnOverdue,
      );
    }
    await _saveToStorage();
    await syncNativeCheckinAlarms();
    _syncTimerToWatch();
    notifyListeners();
  }

  Future<void> confirmGuardianWelfareSafe(
    String targetUserId, {
    String note = 'Người thân đã gọi xác nhận trực tiếp — An toàn',
  }) async {
    final myId = _user?.id;
    if (myId == null || myId.isEmpty) return;
    await _api.confirmGuardianWelfareSafe(
      userId: myId,
      targetUserId: targetUserId,
      note: note,
    );
    if ('${_pendingWelfareCheck?['targetUserId'] ?? ''}' == targetUserId) {
      _pendingWelfareCheck = null;
    }
    notifyListeners();
  }

  Future<void> escalateGuardianWelfareSos(
    String targetUserId, {
    String note = 'Người thân gọi nhiều lần không liên lạc được — Yêu cầu mở SOS TOC',
  }) async {
    final myId = _user?.id;
    if (myId == null || myId.isEmpty) return;
    await _api.escalateGuardianWelfareSos(
      userId: myId,
      targetUserId: targetUserId,
      note: note,
    );
    if ('${_pendingWelfareCheck?['targetUserId'] ?? ''}' == targetUserId) {
      _pendingWelfareCheck = null;
    }
    notifyListeners();
  }
  bool _onboarded = false;
  bool _permissionsGranted = false;
  bool _isInitializing = true;
  bool _isBusy = false;
  String? _lastError;
  int _streak = 0;
  Mood? _mood = Mood.calm;
  bool _isDarkMode = false;
  bool _fcmPushEnabled = true;
  bool _backgroundMonitorEnabled = true;
  bool _appIsVisible = true;
  AppLanguage _language = AppLanguage.vi;
  MedicalId _medical = MedicalId();
  Automation _automation = Automation();
  Security _security = Security();
  List<VaultEntry> _vaultEntries = _defaultVaultEntries();
  DateTime? _vaultReleaseAt;
  DateTime? _vaultAutoWipeAt;
  List<String> _badges = [];
  List<CirclePost> _circlePosts = const [];
  List<CircleOrbitMember> _orbitMembers = const [];
  bool _isNightShieldActive = false;
  DateTime? _nightShieldActivatedAt;
  bool _isMorningCheckinDone = false;
  AiSafetyCapsuleModel? _dailySafetyCapsule;
  LiveJourneyModel? _activeCircleEscortJourney;
  List<ChatThread> _chatThreads = const [];
  List<HeroProfile> _heroes = const [];
  bool _isLoadingHeroes = false;
  bool _isHeroOnDuty = false;
  int _heroDutyRadiusKm = 3;
  bool get isLoadingHeroes => _isLoadingHeroes;
  bool get isHeroOnDuty => _isHeroOnDuty;
  int get heroDutyRadiusKm => _heroDutyRadiusKm;

  Future<void> fetchHeroes({
    String specialty = 'ALL',
    bool onlineOnly = false,
  }) async {
    if (WatchSyncManager.kIsTesting) return;
    _isLoadingHeroes = true;
    notifyListeners();
    try {
      final loc = _user?.lastKnownLocation;
      final rows = await _api.listCommunityHeroes(
        userId: _user?.id,
        specialty: specialty,
        onlineOnly: onlineOnly,
        lat: loc?.lat,
        lng: loc?.lng,
      );
      _heroes = rows.map(HeroProfile.fromBackendJson).toList();
      if (_user != null) {
        final me = _heroes.where((h) => h.id == _user!.id).firstOrNull;
        if (me != null) {
          _isHeroOnDuty = me.isOnlineForRescue;
          _heroDutyRadiusKm = me.dutyRadiusKm;
        }
      }
    } catch (e) {
      debugPrint('fetchHeroes error: $e');
    } finally {
      _isLoadingHeroes = false;
      notifyListeners();
    }
  }

  Future<Map<String, dynamic>> setHeroDutyStatus({
    required bool isOnline,
    int? dutyRadiusKm,
    String? heroBio,
    bool overrideCooldown = false,
  }) async {
    final targetRadius = dutyRadiusKm ?? _heroDutyRadiusKm;
    _isHeroOnDuty = isOnline;
    _heroDutyRadiusKm = targetRadius;
    notifyListeners();

    final current = _user;
    if (current == null || current.id.isEmpty || WatchSyncManager.kIsTesting) {
      return {'success': true, 'offline': true};
    }

    try {
      final loc = current.lastKnownLocation;
      final res = await _api.updateHeroDutyStatus(
        userId: current.id,
        isOnlineForRescue: isOnline,
        dutyRadiusKm: targetRadius,
        heroBio: heroBio,
        lat: loc?.lat,
        lng: loc?.lng,
        overrideCooldown: overrideCooldown,
      );
      if (res['success'] == false ||
          res['cooldownWarning'] == true ||
          res['code'] == 'HERO_COOLDOWN_LOCKED' ||
          res['code'] == 'HERO_QUARANTINED') {
        _isHeroOnDuty = false;
        notifyListeners();
        return res;
      }
      final data = res['data'];
      if (data is Map) {
        _isHeroOnDuty = data['isOnlineForRescue'] == true;
        _heroDutyRadiusKm = ((data['dutyRadiusKm'] ?? targetRadius) as num).toInt();
      }
      await fetchHeroes();
      return res;
    } catch (e) {
      if (isOnline) {
        _isHeroOnDuty = false;
        notifyListeners();
      }
      return {'success': false, 'error': e.toString()};
    }
  }
  final Map<String, Map<String, dynamic>> _guardianLiveRescueByIncident = {};
  Map<String, dynamic>? getGuardianLiveRescueState(String incidentId) =>
      _guardianLiveRescueByIncident[incidentId];

  @visibleForTesting
  void setGuardianLiveRescueForTest(String incidentId, Map<String, dynamic> state) {
    _guardianLiveRescueByIncident[incidentId] = Map<String, dynamic>.from(state);
    notifyListeners();
  }

  void _mergeGuardianLiveRescue(String incidentId, Map<String, dynamic> patch) {
    if (incidentId.isEmpty) return;
    final prev = _guardianLiveRescueByIncident[incidentId] ?? const <String, dynamic>{};
    _guardianLiveRescueByIncident[incidentId] = {
      ...prev,
      ...patch,
      'updatedAt': DateTime.now().toIso8601String(),
    };
  }
  List<RadarIncident> _radarIncidents = const [];
  RescueIncidentModel? _activeRescueIncident;
  RescueIncidentModel? get activeRescueIncident => _activeRescueIncident;

  // Nhóm 66: Trạng thái đa kênh SOS & Xác nhận Người thân thời gian thực + công tắc phím cứng SOS
  List<Map<String, dynamic>> _activeSosChannels = const [];
  List<Map<String, dynamic>> get activeSosChannels => List.unmodifiable(_activeSosChannels);
  String _activeSosGuardianAckStatus = 'PENDING';
  String get activeSosGuardianAckStatus => _activeSosGuardianAckStatus;
  List<Map<String, dynamic>> _activeSosGuardianResponses = const [];
  List<Map<String, dynamic>> get activeSosGuardianResponses =>
      List.unmodifiable(_activeSosGuardianResponses);
  int _activeSosEscalationStep = 1;
  int get activeSosEscalationStep => _activeSosEscalationStep;
  bool _hardwareKeySosEnabled = true;
  bool get hardwareKeySosEnabled => _hardwareKeySosEnabled;

  Future<void> setHardwareKeySosEnabled(bool enabled) async {
    _hardwareKeySosEnabled = enabled;
    notifyListeners();
    await NativeAlarmBridge.instance.setHardwareKeySosEnabled(enabled);
  }

  Future<Map<String, dynamic>?> fetchActiveIncidentSbarBrief({
    String? incidentId,
    String audience = '115',
  }) async {
    final targetId = (incidentId ?? _activeRescueIncident?.id ?? '').trim();
    if (targetId.isEmpty || targetId.startsWith('INC-') || targetId.startsWith('OFFLINE-')) {
      return null;
    }
    try {
      return await _api.fetchIncidentSbarBrief(targetId, audience: audience);
    } catch (e) {
      debugPrint('[AppProvider] fetchActiveIncidentSbarBrief error: $e');
      return null;
    }
  }

  void _resetActiveSosLiveHud() {
    _activeSosChannels = const [];
    _activeSosGuardianAckStatus = 'PENDING';
    _activeSosGuardianResponses = const [];
    _activeSosEscalationStep = 1;
    BlackboxService.instance.stopContinuousCaptureLoop();
  }
  AlertPolicyModel? _alertPolicy;
  List<InteractionEventModel> _interactionEvents = const [];
  LiveJourneyModel? _activeJourney;
  Timer? _automationTimer;
  StreamSubscription<Position>? _positionSubscription;
  StreamSubscription<UserAccelerometerEvent>? _accelerometerSubscription;
  StreamSubscription<AccelerometerEvent>? _rawAccelerometerSubscription;
  StreamSubscription<GyroscopeEvent>? _gyroscopeSubscription;
  final PhoneMotionGuard _phoneMotionGuard = PhoneMotionGuard();
  StreamSubscription<StepCount>? _stepCountSubscription;
  StreamSubscription<Map<String, dynamic>>? _watchAlertSubscription;
  AppLocation? _homeAnchor;
  DateTime? _lastDailyReminderAt;
  DateTime? _lastMedicationReminderAt;
  DateTime? _lastOverdueNotificationAt;
  DateTime? _lastGeofenceCheckInAt;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;
  DateTime? _lastFallSignalAt;
  bool _wasOutsideHome = false;
  bool _disposed = false;
  int _stepsToday = 0;
  double _caloriesBurnedToday = 0;
  int? _stepBaseline;
  String? _stepBaselineDayKey;
  int? _lastRawStepCount;
  DateTime? _lastStepNotifyAt;
  int _lastNotifiedSteps = 0;
  DateTime? _lastStepPersistAt;
  int _lastPersistedSteps = 0;
  AdaptiveRiskLevel? _simulatedAdaptiveRiskLevel;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final isVisible = state == AppLifecycleState.resumed;
    if (_appIsVisible == isVisible) {
      return;
    }
    _appIsVisible = isVisible;
    unawaited(_persistBackgroundSafetyConfig());
    if (isVisible) {
      unawaited(BackgroundSafetyService.instance.stop());
      unawaited(refreshDisasterAlerts());
      _restartRuntimeAutomation();
      if (_user != null) {
        ChatService.instance.connectSession(token: _authToken, userId: _user!.id);
        unawaited(_syncInboxUnreadCounts());
      }
    } else {
      // Tạm dừng cảm biến foreground khi ra nền để không đọc trùng với BackgroundSafetyService
      _stopForegroundMotionStreams();
      unawaited(_syncBackgroundSafetyService());
    }
  }

  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    ChatService.instance.removeMessageListener(_onChatMessageReceived);
    ChatService.instance.removeInboxListener(_onInboxEventReceived);
    ChatService.instance.removeRadarListener(_onRadarEventReceived);
    _watchAlertSubscription?.cancel();
    _connectivitySubscription?.cancel();
    _stopRuntimeAutomation();
    super.dispose();
  }

  User? get user => _user;
  bool get hasCompletedProfile {
    if (_user == null) return false;
    return _user!.isProfileSetup ||
        _user!.phoneNumber.trim().isNotEmpty ||
        _user!.emergencyContacts.isNotEmpty;
  }

  bool _dismissedMedicalNudge = false;
  bool get shouldShowMedicalOnboardingNudge {
    if (_user == null || _dismissedMedicalNudge) return false;
    final blood = _medical.bloodType.trim().toUpperCase();
    final missingBlood = blood.isEmpty || blood == 'UNKNOWN';
    final missingEmergency = _user!.emergencyContacts.isEmpty;
    return missingBlood || missingEmergency;
  }

  void dismissMedicalOnboardingNudge() {
    if (_dismissedMedicalNudge) return;
    _dismissedMedicalNudge = true;
    notifyListeners();
  }
  bool get onboarded => _onboarded;
  bool get permissionsGranted => _permissionsGranted;
  bool get isInitializing => _isInitializing;
  bool get isBusy => _isBusy;
  String? get lastError => _lastError;
  int get streak => _streak;
  Mood? get mood => _mood;
  bool get isDarkMode => _isDarkMode;
  bool get highContrast => _isDarkMode;
  bool get fcmPushEnabled => _fcmPushEnabled;
  bool get backgroundMonitorEnabled => _backgroundMonitorEnabled;
  AppLanguage get language => _language;
  bool _isFindPhoneActive = false;
  bool get isFindPhoneActive => _isFindPhoneActive;

  void dismissFindPhoneAlert() {
    _isFindPhoneActive = false;
    notifyListeners();
  }

  List<DisasterAlertModel> _activeDisasterAlerts = [];
  List<DisasterAlertModel> get activeDisasterAlerts => _activeDisasterAlerts;
  final Set<String> _notifiedAlertIds = {};

  // Nhóm 72 (Lớp 3 — Mobile Guard cho Báo cáo Hiểm họa & Cảnh báo Lân cận)
  int _hazardAlertRadiusMeters = HazardGeofenceGuard.defaultBannerRadiusMeters;
  int get hazardAlertRadiusMeters => _hazardAlertRadiusMeters;
  List<HazardReportModel> _nearbyHazards = [];
  List<HazardReportModel> get nearbyHazards => List.unmodifiable(_nearbyHazards);
  HazardReportModel? _activeNearbyHazardBanner;
  HazardReportModel? get activeNearbyHazardBanner => _activeNearbyHazardBanner;
  final Set<String> _notifiedHazardIds = {};
  static const String _hazardRadiusPrefsKey = 'safesolo_hazard_alert_radius_m';

  Future<void> setHazardAlertRadiusMeters(int meters) async {
    final normalized = HazardGeofenceGuard.normalizeAlertRadius(meters);
    _hazardAlertRadiusMeters = normalized;
    if (_user != null) {
      _user = _user!.copyWith(hazardAlertRadiusMeters: normalized);
    }
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_hazardRadiusPrefsKey, normalized);
    } catch (_) {}
    final current = _user;
    if (current != null && !WatchSyncManager.kIsTesting) {
      unawaited(
        _api
            .updatePreferences(
              userId: current.id,
              hazardAlertRadiusMeters: normalized,
            )
            .then((updated) {
              _user = User.fromUserModel(updated, email: current.email);
              notifyListeners();
            })
            .catchError((_) {}),
      );
    }
    // Re-evaluate active banner against new radius immediately
    if (_activeNearbyHazardBanner != null) {
      final check = HazardGeofenceGuard.evaluateBanner(
        hazard: _activeNearbyHazardBanner!,
        userLocation: _user?.lastKnownLocation,
        userAlertRadiusMeters: _hazardAlertRadiusMeters,
        activeJourney: _activeJourney,
      );
      if (!check.allowed) {
        _activeNearbyHazardBanner = null;
        notifyListeners();
      }
    }
  }

  void dismissNearbyHazardBanner() {
    if (_activeNearbyHazardBanner == null) return;
    _activeNearbyHazardBanner = null;
    notifyListeners();
  }

  Future<void> refreshNearbyHazards({int radiusMeters = 2000}) async {
    final loc = _user?.lastKnownLocation;
    if (loc == null || !HazardGeofenceGuard.isValidCoord(loc.lat, loc.lng)) {
      return;
    }
    try {
      final raw = await _api.fetchCommunityHazards(
        lat: loc.lat,
        lng: loc.lng,
        radiusMeters: radiusMeters.clamp(100, 5000),
      );
      final parsed = raw.map((e) => HazardReportModel.fromJson(e)).toList();
      _nearbyHazards = HazardGeofenceGuard.filterMapFeed(
        raw: parsed,
        userLocation: loc,
        feedRadiusMeters: radiusMeters.clamp(100, 5000),
      );
      notifyListeners();
    } catch (_) {}
  }

  /// Lớp 3 — Xử lý sự kiện Socket `hazard:created` / `hazard:updated` / `hazard:resolved`
  /// Tự tính lại khoảng cách Haversine + `expiresAt` ở phía client trước khi hiển thị banner hoặc thêm vào feed.
  void handleIncomingHazardEvent(
    String eventName,
    Map<String, dynamic> data, {
    DateTime? nowOverride,
  }) {
    final rawHazard = data['hazard'] is Map
        ? Map<String, dynamic>.from(data['hazard'] as Map)
        : Map<String, dynamic>.from(data);
    final hazardId = '${rawHazard['id'] ?? rawHazard['_id'] ?? data['hazardId'] ?? ''}'.trim();
    if (hazardId.isEmpty) return;

    if (eventName == 'hazard:resolved') {
      _nearbyHazards = _nearbyHazards.where((h) => h.id != hazardId).toList();
      if (_activeNearbyHazardBanner?.id == hazardId) {
        _activeNearbyHazardBanner = null;
      }
      notifyListeners();
      return;
    }

    final parsed = HazardReportModel.fromJson(rawHazard);
    final userLoc = _user?.lastKnownLocation;
    final now = nowOverride ?? DateTime.now();

    if (!parsed.isActiveStatus || parsed.isExpiredAt(now)) {
      _nearbyHazards = _nearbyHazards.where((h) => h.id != parsed.id).toList();
      if (_activeNearbyHazardBanner?.id == parsed.id) {
        _activeNearbyHazardBanner = null;
      }
      notifyListeners();
      return;
    }

    // 1. Kiểm lọc danh sách bản đồ (mặc định 2000m)
    final feedList = HazardGeofenceGuard.filterMapFeed(
      raw: [parsed],
      userLocation: userLoc,
      feedRadiusMeters: math.max(
        HazardGeofenceGuard.defaultMapFeedRadiusMeters,
        _hazardAlertRadiusMeters,
      ),
      now: now,
    );
    if (feedList.isNotEmpty) {
      final guardedItem = feedList.first;
      final existingIdx = _nearbyHazards.indexWhere((h) => h.id == guardedItem.id);
      if (existingIdx >= 0) {
        final next = List<HazardReportModel>.from(_nearbyHazards);
        next[existingIdx] = guardedItem;
        _nearbyHazards = next;
      } else {
        _nearbyHazards = [guardedItem, ..._nearbyHazards];
      }
      _nearbyHazards.sort((a, b) => a.effectiveDistanceMeters.compareTo(b.effectiveDistanceMeters));
    } else {
      // Nếu nằm ngoài bán kính hợp lệ -> bỏ qua hoàn toàn!
      return;
    }

    // 2. Kiểm lọc banner/popup/âm thanh khẩn cấp (mặc định 500m hoặc hành lang LiveJourney)
    final bannerDecision = HazardGeofenceGuard.evaluateBanner(
      hazard: parsed,
      userLocation: userLoc,
      userAlertRadiusMeters: _hazardAlertRadiusMeters,
      activeJourney: _activeJourney,
      now: now,
    );
    if (bannerDecision.allowed) {
      final actualMeters = bannerDecision.actualDistanceMeters ?? parsed.effectiveDistanceMeters;
      final updatedBanner = parsed.copyWith(
        distanceMeters: actualMeters,
        distanceKm: double.parse((actualMeters / 1000.0).toStringAsFixed(2)),
      );
      _activeNearbyHazardBanner = updatedBanner;

      if (eventName == 'hazard:created' && !_notifiedHazardIds.contains(parsed.id)) {
        _notifiedHazardIds.add(parsed.id);
        final prefix = bannerDecision.reason == 'JOURNEY_CORRIDOR'
            ? '⚠️ Hiểm họa phía trước tuyến đường'
            : '⚠️ Hiểm họa cách bạn ${actualMeters}m';
        unawaited(
          _notifications.showAlert(
            id: parsed.id.hashCode,
            title: prefix,
            body: parsed.title,
          ),
        );
      }
    }

    notifyListeners();
  }

  void setDisasterAlertsForTest(List<DisasterAlertModel> alerts) {
    _activeDisasterAlerts = alerts;
    notifyListeners();
  }

  void setUserForTest(User? user) {
    _user = user;
    if (user != null) {
      _hazardAlertRadiusMeters =
          HazardGeofenceGuard.normalizeAlertRadius(user.hazardAlertRadiusMeters);
    }
    notifyListeners();
  }

  void setMedicalForTest(MedicalId medical) {
    _medical = medical;
    notifyListeners();
  }

  void setActiveJourneyForTest(LiveJourneyModel? journey) {
    _activeJourney = journey;
    notifyListeners();
  }

  Future<void> refreshDisasterAlerts() async {
    try {
      final userLoc = _user?.lastKnownLocation;
      if (userLoc == null || !HazardGeofenceGuard.isValidCoord(userLoc.lat, userLoc.lng)) {
        _activeDisasterAlerts = [];
        notifyListeners();
        return;
      }
      final rawAlerts = await _api.getActiveDisasterAlerts(
        lat: userLoc.lat,
        lng: userLoc.lng,
      );
      // Lớp 3 Mobile Guard: tự tính lại Haversine ở client, chỉ giữ alert nằm trong radiusMeters
      final filtered = <DisasterAlertModel>[];
      for (final alert in rawAlerts) {
        if (!alert.isActive) continue;
        if (!HazardGeofenceGuard.isValidCoord(alert.lat, alert.lng)) continue;
        final distM = HazardGeofenceGuard.haversineMeters(
          userLoc.lat,
          userLoc.lng,
          alert.lat,
          alert.lng,
        );
        final allowedRadius = alert.radiusMeters > 0 ? alert.radiusMeters.toDouble() : 5000.0;
        if (distM <= allowedRadius) {
          filtered.add(alert);
        }
      }
      _activeDisasterAlerts = filtered;

      for (final alert in filtered) {
        if (alert.isCritical && alert.isActive && !_notifiedAlertIds.contains(alert.id)) {
          _notifiedAlertIds.add(alert.id);
          unawaited(
            _notifications.showAlert(
              id: alert.id.hashCode,
              title: '[BÁO ĐỘNG THIÊN TAI] ${alert.title}',
              body: '${alert.address}: ${alert.safetyAdvice}',
            ),
          );
        }
      }

      notifyListeners();
    } catch (_) {}
  }
  MedicalId get medical => _medical;
  Automation get automation => _automation;
  int get stepsToday => math.max(_stepsToday, PedometerService.instance.steps);
  double get caloriesBurnedToday => PedometerService.instance.steps > 0
      ? PedometerService.instance.caloriesBurned.toDouble()
      : _caloriesBurnedToday;
  Security get security => _security;
  List<VaultEntry> get vaultEntries => List.unmodifiable(_vaultEntries);
  DateTime? get vaultReleaseAt => _vaultReleaseAt;
  DateTime? get vaultAutoWipeAt => _vaultAutoWipeAt;
  bool get isVaultReleased => _vaultReleaseAt != null;
  bool get isVaultAutoWiped => _vaultAutoWipeAt != null;
  List<String> get badges => List.unmodifiable(_badges);
  List<CirclePost> get circlePosts => List.unmodifiable(_circlePosts);
  List<CircleOrbitMember> get orbitMembers {
    if (_orbitMembers.isNotEmpty) {
      return List.unmodifiable(_orbitMembers);
    }
    final contacts = _user?.emergencyContacts ?? const <EmergencyContact>[];
    if (contacts.isEmpty) return const [];
    return List.unmodifiable(
      contacts.map(
        (c) => CircleOrbitMember(
          id: 'guardian_${c.phone}',
          name: c.name,
          relation: c.relation,
          status: OrbitSafetyStatus.home,
          batteryLevel: 100,
          isCharging: false,
          heartRateBpm: 0,
          locationLabel: 'SĐT ${c.phone}',
          lastActive: _user?.lastCheckinTime ?? DateTime.now(),
        ),
      ),
    );
  }
  bool get isNightShieldActive => _isNightShieldActive;
  DateTime? get nightShieldActivatedAt => _nightShieldActivatedAt;
  bool get isMorningCheckinDone => _isMorningCheckinDone;
  AiSafetyCapsuleModel? get dailySafetyCapsule {
    if (_dailySafetyCapsule != null) return _dailySafetyCapsule;
    final steps = _stepsToday;
    final lastTime = _user?.lastCheckinTime;
    final timeStr = lastTime != null
        ? '${lastTime.hour.toString().padLeft(2, '0')}:${lastTime.minute.toString().padLeft(2, '0')}'
        : '--:--';
    final realHr = WatchSyncManager.instance.isConnected ? WatchSyncManager.instance.heartRate : 0;
    final hrLabel = realHr > 0 ? '$realHr bpm' : 'Chưa đeo đồng hồ';
    return AiSafetyCapsuleModel(
      id: 'capsule-live',
      dateLabel: 'Hôm nay',
      summaryMessageVi:
          'Hôm nay bạn đã đi $steps bước chân, điểm danh gần nhất lúc $timeStr (chuỗi $streak ngày). Cảm biến nhịp tim: $hrLabel.',
      summaryMessageEn:
          'Today: $steps steps, last check-in at $timeStr ($streak-day streak). Heart sensor: $hrLabel.',
      stepCount: steps,
      avgHeartRate: realHr,
      safeCommuteMinutes: _activeJourney?.durationMinutes ?? 0,
      batteryHealthPct: 100,
      arrivedHomeTime: timeStr,
      isSentToCircle: false,
    );
  }
  LiveJourneyModel? get activeCircleEscortJourney => _activeJourney ?? _activeCircleEscortJourney;
  List<ChatThread> get chatThreads => List.unmodifiable(_chatThreads);
  List<HeroProfile> get heroes => List.unmodifiable(_heroes);
  List<RadarIncident> get radarIncidents => List.unmodifiable(_radarIncidents);
  AlertPolicyModel? get alertPolicy => _alertPolicy;
  List<InteractionEventModel> get interactionEvents =>
      List.unmodifiable(_interactionEvents);
  LiveJourneyModel? get activeJourney => _activeJourney;
  bool get isKycVerified => _user?.isKycVerified ?? false;
  bool get isAdmin => _user?.isAdmin ?? false;
  int get lastCheckIn => (_user?.lastCheckinTime ?? DateTime.now()).millisecondsSinceEpoch;
  int get graceHours => _user?.graceHours ?? 12;
  int? get vacationUntil =>
      (_user?.checkinPausedUntil ?? _user?.sleepModeUntil)?.millisecondsSinceEpoch;
  bool get isVacation {
    final now = DateTime.now();
    final sleepActive =
        _user?.sleepModeUntil != null && _user!.sleepModeUntil!.isAfter(now);
    final pauseActive =
        _user?.checkinPausedUntil != null && _user!.checkinPausedUntil!.isAfter(now);
    return sleepActive || pauseActive;
  }
  DateTime? get silentWindowStartedAt {
    final lastCheckin = _user?.lastCheckinTime;
    if (lastCheckin == null) {
      return null;
    }
    return lastCheckin.add(Duration(hours: graceHours));
  }

  DateTime? get vaultUnlockAt {
    final silentWindow = silentWindowStartedAt;
    if (silentWindow == null) {
      return null;
    }
    return silentWindow.add(const Duration(hours: 72));
  }

  List<CirclePost> postsFor(CircleScope scope) =>
      _circlePosts.where((post) => post.scope == scope).toList();

  /// =========================================================================
  /// TÍNH NĂNG ĐỘT PHÁ 1: DYNAMIC RISK-ADAPTIVE DEADMAN STATE
  /// Đánh giá rủi ro đa nguồn (Khiên đêm, PPG Watch 5, GPS, Cảm biến ngã, BMAI)
  /// =========================================================================
  AdaptiveDeadManResult get adaptiveDeadManState {
    if (_simulatedAdaptiveRiskLevel != null) {
      final now = DateTime.now();
      final lastCheckin = _user?.lastCheckinTime ?? now;
      int mins = 720;
      List<String> simReasons = [];
      double score = 0.0;
      switch (_simulatedAdaptiveRiskLevel!) {
        case AdaptiveRiskLevel.relaxed:
          mins = 960;
          simReasons = ['Mô phỏng: Khiên Đêm ngủ say & sạc pin tại nhà (+4h)'];
          score = 0.05;
          break;
        case AdaptiveRiskLevel.normal:
          mins = 720;
          simReasons = ['Mô phỏng: Hoạt động ban ngày tiêu chuẩn'];
          score = 0.15;
          break;
        case AdaptiveRiskLevel.elevated:
          mins = 120;
          simReasons = ['Mô phỏng: Ra ngoài ban đêm sau 23h & pin yếu'];
          score = 0.45;
          break;
        case AdaptiveRiskLevel.highThreat:
          mins = 30;
          simReasons = ['Mô phỏng: Nhịp tim vọt 135 BPM & BMAI bất đối xứng'];
          score = 0.85;
          break;
      }
      return AdaptiveDeadManResult(
        level: _simulatedAdaptiveRiskLevel!,
        recommendedIntervalMinutes: mins,
        reasons: simReasons,
        threatScore: score,
        adaptedDeadline: lastCheckin.add(Duration(minutes: mins)),
      );
    }

    final current = _user;
    final lastCheckin = current?.lastCheckinTime ?? DateTime.now();
    final baseInterval = current?.timerIntervalMinutes ?? 720;
    final heartRate = WearOsService.instance.heartRate;
    final battery = WearOsService.instance.battery > 0 ? WearOsService.instance.battery : 85;
    final bmai = StrokeDefenseService.instance.deltaM;
    final currentHour = DateTime.now().hour;
    final isHome = _homeAnchor != null && !_wasOutsideHome;

    return TfLiteAiEngine.instance.evaluateDynamicRiskState(
      isNightShieldActive: _isNightShieldActive,
      isHomeWifiOrAnchor: isHome,
      currentHour: currentHour,
      heartRate: heartRate,
      batteryLevel: battery,
      bmaiScore: bmai,
      hasRecentFallSignal: _lastFallSignalAt != null && DateTime.now().difference(_lastFallSignalAt!).inMinutes < 15,
      baseIntervalMinutes: baseInterval,
      lastCheckinTime: lastCheckin,
    );
  }

  /// Mốc hạn tiếp theo: tôn trọng tuyệt đối lịch/chu kỳ người dùng đã cài đặt (`_user.nextDeadline`).
  /// Chỉ co ngắn khi ở chế độ mô phỏng Demo Sandbox (`_simulatedAdaptiveRiskLevel`) hoặc cảnh báo sinh trắc nguy kịch thật sự (`highThreat`).
  DateTime get effectiveNextDeadline {
    final state = adaptiveDeadManState;
    if (_simulatedAdaptiveRiskLevel != null) {
      return state.adaptedDeadline;
    }
    final userDeadline = _user?.nextDeadline;
    final fallbackDeadline = (_user?.lastCheckinTime ?? DateTime.now()).add(
      Duration(minutes: _user?.timerIntervalMinutes ?? 720),
    );
    final baseDeadline = userDeadline ?? fallbackDeadline;
    if (state.level == AdaptiveRiskLevel.highThreat &&
        state.adaptedDeadline.isBefore(baseDeadline)) {
      return state.adaptedDeadline;
    }
    return baseDeadline;
  }

  void simulateAdaptiveThreatLevel(AdaptiveRiskLevel? level) {
    _simulatedAdaptiveRiskLevel = level;
    notifyListeners();
    unawaited(_saveToStorage());
  }

  ChatThread? threadById(String threadId) {
    return _chatThreads.where((thread) => thread.id == threadId).firstOrNull;
  }

  Map<String, dynamic> _backgroundSafetyConfig() {
    return {
      'userId': _user?.id,
      'permissionsGranted': _permissionsGranted,
      'appVisible': _appIsVisible,
      'enabled': _backgroundMonitorEnabled,
      'automation': _automation.toJson(),
      'homeAnchor': _homeAnchor?.toJson(),
      'languageCode': _language.name,
    };
  }

  Future<void> _persistBackgroundSafetyConfig() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'safesolo_background_safety_config_v1',
      jsonEncode(_backgroundSafetyConfig()),
    );
  }

  Future<void> _syncPushTokenIfNeeded() async {
    final user = _user;
    if (user == null) {
      return;
    }
    if (!_fcmPushEnabled) {
      return;
    }
    await _pushNotifications.initialize();
    await _pushNotifications.syncTokenForUser(user.id);
  }

  Future<void> _syncBackgroundSafetyService() async {
    await BackgroundSafetyService.instance.updateFromState(
      userId: _user?.id,
      permissionsGranted: _permissionsGranted,
      appVisible: _appIsVisible,
      enabled: _backgroundMonitorEnabled,
      automation: _automation.toJson(),
      homeAnchor: _homeAnchor?.toJson(),
      languageCode: _language.name,
    );
  }

  Future<void> _bootstrap() async {
    final prefs = await SharedPreferences.getInstance();
    await AppConstants.loadPersistedBaseUrl();
    final raw = prefs.getString(_storageKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final data = Map<String, dynamic>.from(jsonDecode(raw) as Map);
        _user = data['user'] != null
            ? User.fromJson(Map<String, dynamic>.from(data['user'] as Map))
            : null;
        _onboarded = data['onboarded'] as bool? ?? false;
        _permissionsGranted = data['permissionsGranted'] as bool? ?? false;
        _streak = data['streak'] as int? ?? 0;
        _mood = _decodeMood(data['mood'] as String?);
        _isDarkMode = (data['isDarkMode'] as bool?) ?? (data['highContrast'] as bool?) ?? false;
        _fcmPushEnabled = data['fcmPushEnabled'] as bool? ?? true;
        _backgroundMonitorEnabled =
            data['backgroundMonitorEnabled'] as bool? ?? true;
        _language = _decodeLanguage(data['language'] as String?);
        _medical = MedicalId.fromJson(
          Map<String, dynamic>.from(data['medical'] as Map? ?? const {}),
        );
        _automation = Automation.fromJson(
          Map<String, dynamic>.from(data['automation'] as Map? ?? const {}),
        );
        final secureToken = await SecureCredentialStore.instance.readAuthToken();
        final legacyToken = data['authToken'] as String?;
        if (secureToken != null && secureToken.isNotEmpty) {
          _authToken = secureToken;
        } else if (legacyToken != null && legacyToken.isNotEmpty) {
          _authToken = legacyToken;
          // Di trú JWT từ SharedPreferences cũ sang Android Keystore (Nhóm 59 P1-2)
          unawaited(SecureCredentialStore.instance.writeAuthToken(legacyToken));
        } else {
          _authToken = null;
        }
        _refreshToken = await SecureCredentialStore.instance.readRefreshToken();
        ApiService.setAuthToken(_authToken);
        ApiService.setRefreshToken(_refreshToken);
        WatchSyncManager.instance.setAuthBearerToken(_authToken);
        ApiService.onTokensRefreshed = (newToken, newRefresh) {
          _authToken = newToken;
          WatchSyncManager.instance.setAuthBearerToken(newToken);
          if (newRefresh != null && newRefresh.isNotEmpty) {
            _refreshToken = newRefresh;
          }
          unawaited(SecureCredentialStore.instance.writeAuthToken(_authToken));
          unawaited(SecureCredentialStore.instance.writeRefreshToken(_refreshToken));
          OfflineSyncEngine.instance.authExpired.value = false;
          unawaited(OfflineSyncEngine.instance.flushQueue());
        };
        // Nếu kết nối máy chủ Cloud HTTPS (Azure production) mà phiên lưu cũ thiếu JWT
        // (từ bản dev trước Nhóm 20), tự đưa về cổng đăng nhập 1 chạm Gmail để nhận JWT thật cho SafeCall & SOS.
        if (_user != null &&
            (_authToken == null || _authToken!.trim().isEmpty) &&
            AppConstants.backendBaseUrl.startsWith('https://')) {
          final legacyEmail = _user!.email.trim().toLowerCase();
          if (legacyEmail.contains('@') && !legacyEmail.endsWith('@safesolo.vn')) {
            _recentGmailAccounts.remove(legacyEmail);
            _recentGmailAccounts.insert(0, legacyEmail);
          }
          _user = null;
        }
        _security = Security.fromJson(
          Map<String, dynamic>.from(data['security'] as Map? ?? const {}),
        );
        if (_authToken != null || _user != null) {
          _connectRealtimeHub();
        }
        _vaultEntries = (data['vaultEntries'] as List<dynamic>? ?? const [])
            .map((item) => VaultEntry.fromJson(Map<String, dynamic>.from(item as Map)))
            .toList();
        if (_vaultEntries.isEmpty) {
          _vaultEntries = _defaultVaultEntries();
        }
        _vaultReleaseAt = _parseDateTime(data['vaultReleaseAt']);
        _vaultAutoWipeAt = _parseDateTime(data['vaultAutoWipeAt']);
        _badges = List<String>.from(data['badges'] as List<dynamic>? ?? const []);
        _circlePosts = (data['circlePosts'] as List<dynamic>? ?? const [])
            .map((item) => CirclePost.fromJson(Map<String, dynamic>.from(item as Map)))
            .toList();
        _chatThreads = (data['chatThreads'] as List<dynamic>? ?? const [])
            .map((item) => ChatThread.fromJson(Map<String, dynamic>.from(item as Map)))
            .toList();
        _homeAnchor = data['homeAnchor'] is Map<String, dynamic>
            ? AppLocation.fromJson(
                Map<String, dynamic>.from(data['homeAnchor'] as Map),
              )
            : null;
        _stepsToday = data['stepsToday'] as int? ?? 0;
        _caloriesBurnedToday =
            (data['caloriesBurnedToday'] as num?)?.toDouble() ?? 0;
        _stepBaseline = data['stepBaseline'] as int?;
        _stepBaselineDayKey = data['stepBaselineDayKey'] as String?;
        _lastRawStepCount = data['lastRawStepCount'] as int?;
        if (data['activeJourney'] is Map<String, dynamic>) {
          _activeJourney = LiveJourneyModel.fromJson(
            Map<String, dynamic>.from(data['activeJourney'] as Map),
          );
        }
      } catch (error) {
        debugPrint('Failed to restore SafeSolo state: $error');
      }
    }

    // Nhóm 56 & 59: Khôi phục bộ đếm bước chân nhẹ qua StepPersistenceHelper
    final restoredSteps = await StepPersistenceHelper.loadToday(prefs);
    if (restoredSteps != null && restoredSteps.stepsToday >= _stepsToday) {
      _stepsToday = restoredSteps.stepsToday;
      _caloriesBurnedToday = restoredSteps.caloriesBurnedToday;
      _stepBaseline = restoredSteps.stepBaseline ?? _stepBaseline;
      _stepBaselineDayKey = restoredSteps.stepBaselineDayKey;
      _lastRawStepCount = restoredSteps.lastRawStepCount ?? _lastRawStepCount;
      _lastNotifiedSteps = _stepsToday;
      _lastPersistedSteps = _stepsToday;
    }

    final savedHazardRadius = prefs.getInt(_hazardRadiusPrefsKey);
    if (savedHazardRadius != null) {
      _hazardAlertRadiusMeters =
          HazardGeofenceGuard.normalizeAlertRadius(savedHazardRadius);
    } else if (_user != null) {
      _hazardAlertRadiusMeters =
          HazardGeofenceGuard.normalizeAlertRadius(_user!.hazardAlertRadiusMeters);
    }

    await _loadAuthPortalPrefs();
    await _loadRealSafetyPrefs();
    _appIsVisible = true;

    _resetStepCountersIfNeeded();

    if (_user == null) {
      _seedDemoCollections();
    }

    if (_user != null) {
      unawaited(PedometerService.instance.init(userId: _user!.id));
      if (!WatchSyncManager.instance.isRunningOnWatch && !WatchSyncManager.kIsTesting) {
        WatchSyncManager.instance.setAuthBearerToken(_authToken);
        WatchSyncManager.instance.setActiveUserId(_user!.id);
        unawaited(WatchHardwareSensorService.instance.initialize().then((_) async {
          await WatchSyncManager.instance.syncMyWatchFromCloud();
          await WatchSyncManager.instance.tryAutoHandshakeWithConnectedWatch(
            userId: _user!.id,
            dailyStepGoal: PedometerService.instance.dailyGoal,
          );
        }));
      }
      try {
        await refreshUser();
      } catch (_) {
        // Keep cached state so the app can still open offline.
      }
    }

    await _evaluateSafetyAutomation();
    await _notifications.initialize();
    _restartRuntimeAutomation();
    _initWatchIntegration();
    await _syncPushTokenIfNeeded();
    // Không gọi WidgetService.initialize() không tham số ở đây vì sẽ xóa callback onAction đã đăng ký trong main.dart
    await OfflineSyncEngine.instance.initialize();
    
    _connectivitySubscription = Connectivity().onConnectivityChanged.listen((List<ConnectivityResult> results) {
      if (!results.contains(ConnectivityResult.none)) {
        unawaited(OfflineSyncEngine.instance.flushQueue());
      }
    });
    
    // Handle Android Widget Check-In Click
    HomeWidget.widgetClicked.listen((Uri? uri) {
      if (uri != null && uri.host == 'checkin') {
        performSoftCheckIn(source: 'WIDGET');
      }
    });
    if (_user != null && _permissionsGranted) {
      await _syncBackgroundSafetyService();
    }
    if (_user != null) {
      unawaited(syncNativeCheckinAlarms());
    }
    await refreshDisasterAlerts();

    _isInitializing = false;
    notifyListeners();
  }

  Future<void> _saveToStorage() async {
    final prefs = await SharedPreferences.getInstance();
    final data = {
      'user': _user?.toJson(),
      'onboarded': _onboarded,
      'permissionsGranted': _permissionsGranted,
      'appVisible': _appIsVisible,
      'streak': _streak,
      'mood': _mood?.name,
      'isDarkMode': _isDarkMode,
      'highContrast': _isDarkMode,
      'fcmPushEnabled': _fcmPushEnabled,
      'backgroundMonitorEnabled': _backgroundMonitorEnabled,
      'language': _language.name,
      'medical': _medical.toJson(),
      'automation': _automation.toJson(),
      'security': _security.toJson(),
      'vaultEntries': _vaultEntries.map((item) => item.toJson()).toList(),
      'vaultReleaseAt': _vaultReleaseAt?.toIso8601String(),
      'vaultAutoWipeAt': _vaultAutoWipeAt?.toIso8601String(),
      'badges': _badges,
      'circlePosts': _circlePosts.map((item) => item.toJson()).toList(),
      'chatThreads': _chatThreads.map((item) => item.toJson()).toList(),
      'homeAnchor': _homeAnchor?.toJson(),
      'stepsToday': _stepsToday,
      'caloriesBurnedToday': _caloriesBurnedToday,
      'stepBaseline': _stepBaseline,
      'stepBaselineDayKey': _stepBaselineDayKey,
      'lastRawStepCount': _lastRawStepCount,
      'activeJourney': _activeJourney?.toJson(),
    };
    await prefs.setString(_storageKey, jsonEncode(data));
    // Nhóm 59 P1-2 & Nhóm 62 P0-A7: Lưu JWT + Refresh Token trong Android Keystore
    await SecureCredentialStore.instance.writeAuthToken(_authToken);
    await SecureCredentialStore.instance.writeRefreshToken(_refreshToken);
    await _persistBackgroundSafetyConfig();

    if (_user != null) {
      WatchSyncManager.instance.setActiveUserId(_user!.id);
      final nextDeadline = effectiveNextDeadline;
      final diff = nextDeadline.difference(DateTime.now());
      final isOkay = !diff.isNegative;
      final diffStr = diff.isNegative ? 'Quá hạn' : '${diff.inHours}h ${(diff.inMinutes % 60).toString().padLeft(2, '0')}m';
      
      // Định dạng thông số người thân / vòng tròn bảo hộ cho Widget
      final activeMembers = _orbitMembers;
      final emergency = _user!.emergencyContacts;
      final totalGuardians = activeMembers.isNotEmpty ? activeMembers.length : emergency.length;
      final guardiansHeader = '🛡️ BẢO HỘ ONLINE ($totalGuardians)';

      String g1 = '';
      String g2 = '';
      String g3 = '';

      if (activeMembers.isNotEmpty) {
        final m1 = activeMembers[0];
        g1 = '🟢 ${m1.name}: ${m1.batteryLevel}% ${m1.isCharging ? '⚡' : '🔋'} • ${m1.relation}';
        if (activeMembers.length > 1) {
          final m2 = activeMembers[1];
          g2 = '🟢 ${m2.name}: ${m2.batteryLevel}% ${m2.isCharging ? '⚡' : '🔋'} • ${m2.relation}';
        }
        if (activeMembers.length > 2) {
          final m3 = activeMembers[2];
          g3 = '🟢 ${m3.name}: ${m3.batteryLevel}% 🔋 • ${m3.locationLabel}';
        }
      } else if (emergency.isNotEmpty) {
        g1 = '🟢 ${emergency[0].name} (${emergency[0].relation})';
        if (emergency.length > 1) {
          g2 = '🟢 ${emergency[1].name} (${emergency[1].relation})';
        }
      } else {
        g1 = 'Chưa có người bảo hộ — mở app để mời';
        g2 = '';
      }

      final userName = _user!.name.isNotEmpty ? _user!.name : 'Người dùng SafeSolo';

      unawaited(WidgetService.updateWidgetStatus(
        isOkay: isOkay,
        timeRemaining: diffStr,
        statusBadge: '● ${adaptiveDeadManState.labelVi}',
        heartRate: WearOsService.instance.heartRate > 0
            ? WearOsService.instance.heartRate
            : null,
        steps: stepsToday > 0 ? stepsToday : null,
        batteryLevel: WearOsService.instance.battery >= 0
            ? WearOsService.instance.battery
            : null,
        spo2: WearOsService.instance.spO2 > 0 ? WearOsService.instance.spO2 : null,
        isVacation: isVacation,
        isNightShield: _isNightShieldActive,
        userName: userName,
        guardiansHeader: guardiansHeader,
        guardian1: g1,
        guardian2: g2,
        guardian3: g3,
      ));
    }
  }

  Future<void> completeOnboarding() async {
    _onboarded = true;
    notifyListeners();
    await _saveToStorage();
  }

  Future<void> grantPermissions() async {
    _permissionsGranted = true;
    await _notifications.initialize();
    _restartRuntimeAutomation();
    await _syncBackgroundSafetyService();
    notifyListeners();
    await _saveToStorage();
  }

  Future<void> authenticate({
    required String fullName,
    required String phoneNumber,
    required String email,
    required String emergencyName,
    required String emergencyPhone,
    required int timerIntervalMinutes,
    String? password,
  }) async {
    await _runBusy(() async {
      final users = await _api.listUsers();
      final existing = users.where((item) => item.phoneNumber == phoneNumber).toList();

      if (existing.isNotEmpty) {
        final restored = existing.first;
        _user = User.fromUserModel(restored, email: email);
      } else {
        final created = await _api.registerUser(
          fullName: fullName,
          phoneNumber: phoneNumber,
          timerIntervalMinutes: timerIntervalMinutes,
          emergencyName: emergencyName,
          emergencyPhone: emergencyPhone,
          email: email,
          password: password,
        );
        _user = User.fromUserModel(created, email: email);
      }

      _medical.fullName = fullName;
      _medical.emergencyPhone = emergencyPhone;
      _streak = (_streak == 0) ? 1 : _streak;
      _medical = _fromMedicalProfile(
        await _api.getMedicalProfile(_user!.id),
        citizenId: _medical.citizenId,
        permanentAddress: _medical.permanentAddress,
      );
      _automation = _fromAutomationSettings(
        await _api.getAutomationSettings(_user!.id),
        stepTrackingEnabled: _automation.stepTrackingEnabled,
      );
      _security = _mergeSecuritySettings(
        _security,
        await _api.getSecuritySettings(_user!.id),
      );
      _alertPolicy = await _api.getAlertPolicy(_user!.id);
      _interactionEvents = await _api.listInteractions(_user!.id);
      _seedDemoCollections();
      _homeAnchor ??= _user?.lastKnownLocation;
      _updateBadges();
      await _saveToStorage();
      _restartRuntimeAutomation();
      await _syncPushTokenIfNeeded();
      await _syncBackgroundSafetyService();
    });
  }

  Future<void> registerNewAccount({
    required String fullName,
    required String phoneNumber,
    required String email,
    required String password,
    String emergencyName = '',
    String emergencyPhone = '',
    String? bloodType,
    String? allergies,
    int timerIntervalMinutes = 720,
  }) async {
    await _runBusy(() async {
      final identity = await NativeAuthBridge.getDeviceIdentity();
      final res = await _api.registerAuthAccount(
        fullName: fullName,
        phoneNumber: phoneNumber,
        email: email,
        password: password,
        emergencyName: emergencyName,
        emergencyPhone: emergencyPhone,
        bloodType: bloodType,
        allergies: allergies,
        timerIntervalMinutes: timerIntervalMinutes,
      );
      final data = res['data'] as Map<String, dynamic>?;
      final userData = data?['user'] as Map<String, dynamic>?;
      if (userData == null) {
        throw Exception('Không thể khởi tạo tài khoản từ máy chủ.');
      }
      await _finalizeAuthenticatedSession(
        userData: userData,
        token: data?['token'] as String?,
        refreshToken: data?['refreshToken'] as String?,
        fallbackEmail: email.trim().toLowerCase(),
        sessionId: data?['sessionId'] as String?,
        deviceId: identity.deviceId,
        deviceName: identity.deviceName,
        needsProfileSetup: false,
        isExistingAccountLogin: true,
      );
      if (bloodType != null && bloodType.trim().isNotEmpty) {
        _medical.bloodType = bloodType.trim().toUpperCase();
      }
      if (allergies != null && allergies.trim().isNotEmpty) {
        _medical.allergies = allergies.trim();
      }
      await _saveToStorage();
      notifyListeners();
    });
  }

  Future<UserModel?> findUserByPhone(String phone) async {
    try {
      final users = await _api.listUsers();
      final normalized = phone.startsWith('+84')
          ? '0${phone.substring(3)}'
          : (phone.startsWith('84') ? '0${phone.substring(2)}' : phone);
      final match = users.where((u) => u.phoneNumber == normalized || u.phoneNumber == phone).toList();
      return match.isNotEmpty ? match.first : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> signInWithExistingUser(UserModel userModel, {String? email}) async {
    await _runBusy(() async {
      _user = User.fromUserModel(userModel, email: email ?? '');
      _medical.fullName = _user!.name;
      _streak = (_streak == 0) ? 1 : _streak;
      try {
        _medical = _fromMedicalProfile(
          await _api.getMedicalProfile(_user!.id),
          citizenId: _medical.citizenId,
          permanentAddress: _medical.permanentAddress,
        );
      } catch (_) {}
      try {
        _automation = _fromAutomationSettings(
          await _api.getAutomationSettings(_user!.id),
          stepTrackingEnabled: _automation.stepTrackingEnabled,
        );
      } catch (_) {}
      try {
        _security = _mergeSecuritySettings(
          _security,
          await _api.getSecuritySettings(_user!.id),
        );
      } catch (_) {}
      try {
        _alertPolicy = await _api.getAlertPolicy(_user!.id);
      } catch (_) {}
      try {
        _interactionEvents = await _api.listInteractions(_user!.id);
      } catch (_) {}
      _seedDemoCollections();
      _homeAnchor ??= _user?.lastKnownLocation;
      _updateBadges();
      await _saveToStorage();
      _connectRealtimeHub();
      _restartRuntimeAutomation();
      unawaited(PedometerService.instance.init(userId: _user!.id));
      if (!WatchSyncManager.instance.isRunningOnWatch && !WatchSyncManager.kIsTesting) {
        unawaited(WatchSyncManager.instance.tryAutoHandshakeWithConnectedWatch(
          userId: _user!.id,
          dailyStepGoal: PedometerService.instance.dailyGoal,
        ));
      }
      await _syncPushTokenIfNeeded();
      await _syncBackgroundSafetyService();
      notifyListeners();
    });
  }

  Future<void> completeProfileSetup({
    required String fullName,
    required String phoneNumber,
    String? email,
    required String emergencyName,
    required String emergencyPhone,
    String emergencyRelation = 'Người thân',
    String? bloodType,
    String? allergies,
    int timerIntervalMinutes = 720,
  }) async {
    await _runBusy(() async {
      final contact = EmergencyContact(
        name: emergencyName.trim(),
        phone: emergencyPhone.trim(),
        relation: emergencyRelation.trim().isNotEmpty ? emergencyRelation.trim() : 'Người thân',
      );

      final current = _user;
      final updatedUser = (current ?? User(
        id: 'user_${DateTime.now().millisecondsSinceEpoch}',
        name: fullName.trim(),
        email: (email != null && email.trim().isNotEmpty) ? email.trim() : '',
        phoneNumber: phoneNumber.trim(),
        timerIntervalMinutes: timerIntervalMinutes,
        currentStatus: 'SAFE',
        quietHoursStart: '23:00',
        quietHoursEnd: '06:00',
        falseAlertGraceMinutes: 7,
      )).copyWith(
        name: fullName.trim().isNotEmpty ? fullName.trim() : current?.name,
        phoneNumber: phoneNumber.trim(),
        email: (email != null && email.trim().isNotEmpty) ? email.trim() : current?.email,
        timerIntervalMinutes: timerIntervalMinutes,
        emergencyContacts: [contact],
        isProfileSetup: true,
      );

      _user = updatedUser;
      _medical.fullName = updatedUser.name;
      _medical.emergencyPhone = contact.phone;
      if (bloodType != null && bloodType.trim().isNotEmpty) {
        _medical.bloodType = bloodType.trim();
      }
      if (allergies != null && allergies.trim().isNotEmpty) {
        _medical.allergies = allergies.trim();
      }

      if (_authToken != null && _authToken!.isNotEmpty) {
        try {
          await _api.updateAuthProfile(
            fullName: updatedUser.name,
            phoneNumber: updatedUser.phoneNumber,
            timerIntervalMinutes: timerIntervalMinutes,
            isProfileSetup: true,
            emergencyContacts: [
              {
                'name': contact.name,
                'phone': contact.phone,
                'relation': contact.relation,
              },
            ],
          );
        } catch (e) {
          debugPrint('Sync profile setup to backend warning: $e');
        }
        final hasOptionalMedical = (bloodType != null && bloodType.trim().isNotEmpty) ||
            (allergies != null && allergies.trim().isNotEmpty);
        if (hasOptionalMedical && updatedUser.id.isNotEmpty) {
          try {
            await _api.updateMedicalProfile(
              userId: updatedUser.id,
              profile: _toMedicalProfile(updatedUser.id, _medical),
            );
          } catch (e) {
            debugPrint('Sync optional medical profile warning: $e');
          }
        }
      }

      _streak = (_streak == 0) ? 1 : _streak;
      _seedDemoCollections();
      _updateBadges();
      await _saveToStorage();
      _connectRealtimeHub();
      _restartRuntimeAutomation();
      unawaited(PedometerService.instance.init(userId: _user!.id));
      if (!WatchSyncManager.instance.isRunningOnWatch && !WatchSyncManager.kIsTesting) {
        unawaited(WatchSyncManager.instance.tryAutoHandshakeWithConnectedWatch(
          userId: _user!.id,
          dailyStepGoal: PedometerService.instance.dailyGoal,
        ));
      }
      await _syncPushTokenIfNeeded();
      await _syncBackgroundSafetyService();
      notifyListeners();
    });
  }

  /// Cho phép người dùng mới đăng nhập 1 chạm bỏ qua bước điền hồ sơ để vào app ngay & bổ sung dần sau.
  Future<void> skipProfileSetupForNow() async {
    final current = _user;
    if (current == null) return;
    _user = current.copyWith(isProfileSetup: true);
    if (_authToken != null && _authToken!.isNotEmpty) {
      try {
        await _api.updateAuthProfile(isProfileSetup: true);
      } catch (e) {
        debugPrint('Skip profile setup backend sync warning: $e');
      }
    }
    await _saveToStorage();
    _connectRealtimeHub();
    _restartRuntimeAutomation();
    notifyListeners();
  }

  Future<void> _loadAuthPortalPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_authPortalPrefsKey);
      if (raw == null || raw.isEmpty) return;
      final map = jsonDecode(raw) as Map<String, dynamic>;
      _recentGmailAccounts = (map['recentGmails'] as List<dynamic>? ?? const [])
          .map((e) => e.toString().trim().toLowerCase())
          .where((e) => e.contains('@'))
          .toList();
      if (map['trustedDevice'] is Map) {
        _trustedDeviceProfile = Map<String, dynamic>.from(map['trustedDevice'] as Map);
      }
    } catch (_) {}
  }

  Future<void> _saveAuthPortalPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _authPortalPrefsKey,
        jsonEncode({
          'recentGmails': _recentGmailAccounts,
          'trustedDevice': _trustedDeviceProfile,
        }),
      );
    } catch (_) {}
  }

  Future<void> _rememberGmailAndTrust({
    required String email,
    required String displayName,
    String? trustedDeviceToken,
    String? deviceId,
    String? deviceName,
  }) async {
    final normalized = email.trim().toLowerCase();
    if (normalized.contains('@')) {
      final next = [
        normalized,
        ..._recentGmailAccounts.where((e) => e != normalized),
      ].take(4).toList();
      _recentGmailAccounts = next;
    }
    if (trustedDeviceToken != null &&
        trustedDeviceToken.isNotEmpty &&
        deviceId != null &&
        deviceId.isNotEmpty &&
        normalized.contains('@')) {
      _trustedDeviceProfile = {
        'email': normalized,
        'name': displayName.trim().isNotEmpty ? displayName.trim() : normalized.split('@').first,
        'deviceId': deviceId,
        'deviceName': deviceName ?? 'Thiết bị tin cậy',
        'trustedDeviceToken': trustedDeviceToken,
        'savedAt': DateTime.now().toIso8601String(),
      };
    }
    await _saveAuthPortalPrefs();
  }

  Future<void> removeRecentGmail(String email) async {
    final normalized = email.trim().toLowerCase();
    _recentGmailAccounts = _recentGmailAccounts.where((e) => e != normalized).toList();
    if (_trustedDeviceProfile?['email']?.toString().toLowerCase() == normalized) {
      _trustedDeviceProfile = null;
    }
    await _saveAuthPortalPrefs();
    notifyListeners();
  }

  Future<void> clearTrustedDevice() async {
    _trustedDeviceProfile = null;
    await _saveAuthPortalPrefs();
    notifyListeners();
  }

  @visibleForTesting
  Future<void> finalizeAuthenticatedSessionForTest({
    required Map<String, dynamic> userData,
    String? token,
    String? fallbackEmail,
    bool? needsProfileSetup,
    bool isExistingAccountLogin = false,
  }) {
    return _finalizeAuthenticatedSession(
      userData: userData,
      token: token,
      fallbackEmail: fallbackEmail,
      needsProfileSetup: needsProfileSetup,
      isExistingAccountLogin: isExistingAccountLogin,
      rememberSession: false,
    );
  }

  Future<void> _finalizeAuthenticatedSession({
    required Map<String, dynamic> userData,
    required String? token,
    String? refreshToken,
    String? fallbackEmail,
    String? sessionId,
    String? trustedDeviceToken,
    String? deviceId,
    String? deviceName,
    bool? needsProfileSetup,
    bool isExistingAccountLogin = false,
    bool rememberSession = true,
  }) async {
    final userModel = UserModel.fromJson(userData);
    final resolvedEmail = (userData['email'] as String? ?? fallbackEmail ?? '').trim();
    final hasBackendContacts = userModel.emergencyContacts.isNotEmpty;
    final hasBackendPhone = userModel.phoneNumber.trim().isNotEmpty;
    // Ưu tiên cờ isProfileSetup bền vững từ Backend; không bao giờ đẩy tài khoản cũ quay lại ProfileSetupPage!
    final resolvedProfileSetup = userModel.isProfileSetup ??
        (needsProfileSetup == true
            ? false
            : (isExistingAccountLogin || hasBackendPhone || hasBackendContacts));
    _user = User.fromUserModel(userModel, email: resolvedEmail).copyWith(
      isProfileSetup: resolvedProfileSetup,
    );
    _authToken = token;
    if (refreshToken != null && refreshToken.trim().isNotEmpty) {
      _refreshToken = refreshToken.trim();
    }
    _currentSessionId = sessionId;
    ApiService.setAuthToken(_authToken);
    ApiService.setRefreshToken(_refreshToken);
    WatchSyncManager.instance.setAuthBearerToken(_authToken);
    if (!WatchSyncManager.instance.isRunningOnWatch && !WatchSyncManager.kIsTesting) {
      WatchSyncManager.instance.setActiveUserId(_user!.id);
      unawaited(WatchHardwareSensorService.instance.initialize().then((_) async {
        await WatchSyncManager.instance.syncMyWatchFromCloud();
      }));
    }
    OfflineSyncEngine.instance.authExpired.value = false;

    if (resolvedEmail.contains('@')) {
      await _rememberGmailAndTrust(
        email: resolvedEmail,
        displayName: _user!.name,
        trustedDeviceToken: trustedDeviceToken,
        deviceId: deviceId,
        deviceName: deviceName,
      );
    }

    _medical.fullName = _user!.name;
    _streak = (_streak == 0) ? 1 : _streak;
    try {
      _medical = _fromMedicalProfile(
        await _api.getMedicalProfile(_user!.id),
        citizenId: _medical.citizenId,
        permanentAddress: _medical.permanentAddress,
      );
    } catch (_) {}
    try {
      _automation = _fromAutomationSettings(
        await _api.getAutomationSettings(_user!.id),
        stepTrackingEnabled: _automation.stepTrackingEnabled,
      );
    } catch (_) {}
    try {
      _security = _mergeSecuritySettings(
        _security,
        await _api.getSecuritySettings(_user!.id),
      );
    } catch (_) {}
    _seedDemoCollections();
    _homeAnchor ??= _user?.lastKnownLocation;
    _updateBadges();
    if (rememberSession) {
      await _saveToStorage();
    }
    _connectRealtimeHub();
    _restartRuntimeAutomation();
    await _syncPushTokenIfNeeded();
    await _syncBackgroundSafetyService();
    notifyListeners();
  }

  Future<void> authenticateWithGoogle({
    required String idToken,
    bool trustDevice = true,
  }) async {
    await _runBusy(() async {
      final identity = await NativeAuthBridge.getDeviceIdentity();
      final result = await _api.loginWithGoogle(
        idToken: idToken,
        deviceId: identity.deviceId,
        deviceName: identity.deviceName,
        trustDevice: trustDevice,
      );
      final data = result['data'] as Map<String, dynamic>?;
      final userData = data?['user'] as Map<String, dynamic>?;
      if (userData == null) {
        throw Exception('Máy chủ không trả về thông tin tài khoản Google.');
      }
      await _finalizeAuthenticatedSession(
        userData: userData,
        token: data?['token'] as String?,
        refreshToken: data?['refreshToken'] as String?,
        sessionId: data?['sessionId'] as String?,
        trustedDeviceToken: data?['trustedDeviceToken'] as String?,
        deviceId: identity.deviceId,
        deviceName: identity.deviceName,
        needsProfileSetup: data?['needsProfileSetup'] as bool?,
      );
    });
  }

  Future<void> loginWithPassword({
    required String identifier,
    required String password,
    bool rememberMe = true,
    bool trustDevice = true,
  }) async {
    await _runBusy(() async {
      final identity = await NativeAuthBridge.getDeviceIdentity();
      final res = await _api.loginWithPassword(
        identifier: identifier,
        password: password,
        deviceId: identity.deviceId,
        deviceName: identity.deviceName,
        trustDevice: trustDevice,
      );
      final data = res['data'] as Map<String, dynamic>?;
      final userData = data?['user'] as Map<String, dynamic>?;
      if (userData == null) {
        throw Exception('Không nhận được dữ liệu người dùng từ máy chủ.');
      }
      await _finalizeAuthenticatedSession(
        userData: userData,
        token: data?['token'] as String?,
        refreshToken: data?['refreshToken'] as String?,
        fallbackEmail: identifier.contains('@') ? identifier : '',
        sessionId: data?['sessionId'] as String?,
        trustedDeviceToken: data?['trustedDeviceToken'] as String?,
        deviceId: identity.deviceId,
        deviceName: identity.deviceName,
        needsProfileSetup: data?['needsProfileSetup'] as bool? ?? false,
        isExistingAccountLogin: true,
        rememberSession: rememberMe,
      );
    });
  }

  Future<String> forgotPassword({
    required String identifier,
    String channel = 'auto',
  }) async {
    final res = await _api.forgotPassword(
      identifier: identifier,
      channel: channel,
    );
    final data = res['data'] as Map<String, dynamic>?;
    final msg = data?['message'] as String? ?? 'Đã gửi mã khôi phục mật khẩu 6 số.';
    return msg;
  }

  Future<void> resetPassword({
    required String identifier,
    required String resetCode,
    required String newPassword,
  }) async {
    await _api.resetPassword(
      identifier: identifier,
      resetCode: resetCode,
      newPassword: newPassword,
    );
  }

  Future<List<Map<String, dynamic>>> getActiveSessions() async {
    try {
      final userId = _user?.id;
      final res = await _api.getActiveSessions(userId: userId);
      final data = res['data'] as Map<String, dynamic>?;
      final rawList = data?['sessions'] as List<dynamic>? ?? [];
      return rawList.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (_) {
      final identity = await NativeAuthBridge.getDeviceIdentity();
      return [
        {
          'sessionId': _currentSessionId ?? 'local_current_session',
          'deviceName': '${identity.deviceName} (Thiết bị hiện tại)',
          'ipAddress': '127.0.0.1',
          'userAgent': 'SafeSolo Android Mobile App',
          'lastActiveAt': DateTime.now().toIso8601String(),
          'isCurrent': true,
        },
      ];
    }
  }

  Future<void> revokeOtherSessions(String currentSessionId) async {
    final userId = _user?.id;
    final identity = await NativeAuthBridge.getDeviceIdentity();
    await _api.revokeOtherSessions(
      currentSessionId: currentSessionId,
      currentDeviceId: identity.deviceId,
      userId: userId,
    );
    notifyListeners();
  }

  Future<Map<String, dynamic>> sendTelegramOtp(String identifier) async {
    return _api.sendTelegramOtp(identifier: identifier);
  }

  Future<void> verifyTelegramOtp({
    required String identifier,
    required String otp,
    bool trustDevice = true,
  }) async {
    await _runBusy(() async {
      final identity = await NativeAuthBridge.getDeviceIdentity();
      final result = await _api.verifyTelegramOtp(
        identifier: identifier,
        otp: otp,
        deviceId: identity.deviceId,
        deviceName: identity.deviceName,
        trustDevice: trustDevice,
      );
      final data = result['data'] as Map<String, dynamic>?;
      final userData = data?['user'] as Map<String, dynamic>?;
      if (userData == null) {
        throw Exception('Xác thực OTP Telegram không thành công.');
      }
      await _finalizeAuthenticatedSession(
        userData: userData,
        token: data?['token'] as String?,
        refreshToken: data?['refreshToken'] as String?,
        sessionId: data?['sessionId'] as String?,
        trustedDeviceToken: data?['trustedDeviceToken'] as String?,
        deviceId: identity.deviceId,
        deviceName: identity.deviceName,
        needsProfileSetup: data?['needsProfileSetup'] as bool?,
      );
    });
  }

  // ===== Nhóm 42: Telegram Super-Bot 3.0 — QR 2 Chiều & Cài đặt Thông báo =====
  Future<Map<String, dynamic>> createTelegramQrSession({required String mode}) async {
    final identity = await NativeAuthBridge.getDeviceIdentity();
    final res = await _api.createTelegramQrSession(
      mode: mode,
      token: _authToken,
      userId: _user?.id,
      deviceId: identity.deviceId,
      deviceName: identity.deviceName,
    );
    return Map<String, dynamic>.from(res['data'] as Map? ?? res);
  }

  Future<Map<String, dynamic>> pollTelegramQrSession(String sessionId) async {
    final res = await _api.pollTelegramQrSession(sessionId);
    return Map<String, dynamic>.from(res['data'] as Map? ?? res);
  }

  Future<void> completeTelegramQrLogin(Map<String, dynamic> authPayload) async {
    await _runBusy(() async {
      final identity = await NativeAuthBridge.getDeviceIdentity();
      final userData = authPayload['user'] as Map<String, dynamic>?;
      if (userData == null) {
        throw Exception('Không nhận được thông tin tài khoản từ phiên Telegram.');
      }
      await _finalizeAuthenticatedSession(
        userData: userData,
        token: authPayload['token'] as String?,
        refreshToken: authPayload['refreshToken'] as String?,
        sessionId: authPayload['sessionId'] as String?,
        trustedDeviceToken: authPayload['trustedDeviceToken'] as String?,
        deviceId: identity.deviceId,
        deviceName: identity.deviceName,
        needsProfileSetup: authPayload['needsProfileSetup'] as bool? ?? false,
        isExistingAccountLogin: true,
      );
    });
  }

  Future<Map<String, dynamic>> claimTelegramBotQr(String rawTokenOrUri) async {
    final identity = await NativeAuthBridge.getDeviceIdentity();
    final res = await _api.claimTelegramBotQr(
      tokenOrUri: rawTokenOrUri,
      authToken: _authToken,
      userId: _user?.id,
      deviceId: identity.deviceId,
      deviceName: identity.deviceName,
    );
    final data = Map<String, dynamic>.from(res['data'] as Map? ?? res);
    final action = (data['action'] ?? '').toString().toUpperCase();
    if (action == 'LOGGED_IN' && data['user'] is Map<String, dynamic>) {
      await _finalizeAuthenticatedSession(
        userData: Map<String, dynamic>.from(data['user'] as Map),
        token: data['token'] as String?,
        refreshToken: data['refreshToken'] as String?,
        sessionId: data['sessionId'] as String?,
        trustedDeviceToken: data['trustedDeviceToken'] as String?,
        deviceId: identity.deviceId,
        deviceName: identity.deviceName,
        needsProfileSetup: data['needsProfileSetup'] as bool? ?? false,
        isExistingAccountLogin: true,
      );
    } else if (action == 'LINKED') {
      notifyListeners();
    }
    return data;
  }

  Future<Map<String, dynamic>> fetchTelegramStatus() async {
    final res = await _api.getTelegramStatus(token: _authToken, userId: _user?.id);
    return Map<String, dynamic>.from(res['data'] as Map? ?? res);
  }

  Future<Map<String, dynamic>> updateTelegramNotificationPrefs(Map<String, dynamic> prefs) async {
    final res = await _api.updateTelegramNotificationPrefs(
      prefs: prefs,
      token: _authToken,
      userId: _user?.id,
    );
    return Map<String, dynamic>.from(res['data'] as Map? ?? res);
  }

  Future<Map<String, dynamic>> sendTelegramTestNotification() async {
    final res = await _api.sendTelegramTestNotification(token: _authToken, userId: _user?.id);
    return Map<String, dynamic>.from(res['data'] as Map? ?? res);
  }

  Future<void> unlinkTelegramAccount() async {
    await _api.unlinkTelegramAccount(token: _authToken, userId: _user?.id);
    notifyListeners();
  }

  Future<Map<String, dynamic>> sendGmailOtp(String email) async {
    final identity = await NativeAuthBridge.getDeviceIdentity();
    return _api.sendGmailOtp(
      email: email.trim().toLowerCase(),
      deviceName: identity.deviceName,
    );
  }

  Future<String> fetchGoogleWebClientId() async {
    const envId = String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');
    if (envId.trim().isNotEmpty && envId.contains('.apps.googleusercontent.com')) {
      return envId.trim();
    }
    try {
      final res = await _api.getGoogleAuthConfig();
      final data = res['data'] as Map<String, dynamic>? ?? res;
      final id = (data['webClientId'] ?? '').toString().trim();
      if (id.isNotEmpty && id.contains('.apps.googleusercontent.com')) {
        return id;
      }
    } catch (_) {}
    return '';
  }

  Future<void> loginWithGoogleIdToken({
    required String idToken,
    String fallbackEmail = '',
    bool trustDevice = true,
  }) async {
    await _runBusy(() async {
      final identity = await NativeAuthBridge.getDeviceIdentity();
      final result = await _api.loginWithGoogle(
        idToken: idToken,
        deviceId: identity.deviceId,
        deviceName: identity.deviceName,
        trustDevice: trustDevice,
      );
      final data = result['data'] as Map<String, dynamic>?;
      final userData = data?['user'] as Map<String, dynamic>?;
      if (userData == null) {
        throw Exception('Không thể xác thực tài khoản Google.');
      }
      await _finalizeAuthenticatedSession(
        userData: userData,
        token: data?['token'] as String?,
        refreshToken: data?['refreshToken'] as String?,
        fallbackEmail: fallbackEmail.trim().toLowerCase(),
        sessionId: data?['sessionId'] as String?,
        trustedDeviceToken: data?['trustedDeviceToken'] as String?,
        deviceId: identity.deviceId,
        deviceName: identity.deviceName,
        needsProfileSetup: data?['needsProfileSetup'] as bool?,
      );
    });
  }

  Future<void> verifyGmailMagicLink({
    required String email,
    required String token,
    bool trustDevice = true,
  }) async {
    await _runBusy(() async {
      final identity = await NativeAuthBridge.getDeviceIdentity();
      final result = await _api.verifyGmailMagicLink(
        email: email.trim().toLowerCase(),
        token: token.trim(),
        deviceId: identity.deviceId,
        deviceName: identity.deviceName,
        trustDevice: trustDevice,
      );
      final data = result['data'] as Map<String, dynamic>?;
      final userData = data?['user'] as Map<String, dynamic>?;
      if (userData == null) {
        throw Exception('Không thể xác thực liên kết đăng nhập Gmail.');
      }
      await _finalizeAuthenticatedSession(
        userData: userData,
        token: data?['token'] as String?,
        refreshToken: data?['refreshToken'] as String?,
        fallbackEmail: email.trim().toLowerCase(),
        sessionId: data?['sessionId'] as String?,
        trustedDeviceToken: data?['trustedDeviceToken'] as String?,
        deviceId: identity.deviceId,
        deviceName: identity.deviceName,
        needsProfileSetup: data?['needsProfileSetup'] as bool?,
      );
    });
  }

  Future<void> verifyGmailOtp({
    required String email,
    required String otp,
    bool trustDevice = true,
  }) async {
    await _runBusy(() async {
      final identity = await NativeAuthBridge.getDeviceIdentity();
      final result = await _api.verifyGmailOtp(
        email: email.trim().toLowerCase(),
        otp: otp.trim(),
        deviceId: identity.deviceId,
        deviceName: identity.deviceName,
        trustDevice: trustDevice,
      );
      final data = result['data'] as Map<String, dynamic>?;
      final userData = data?['user'] as Map<String, dynamic>?;
      if (userData == null) {
        throw Exception('Không thể xác thực mã OTP Gmail.');
      }
      await _finalizeAuthenticatedSession(
        userData: userData,
        token: data?['token'] as String?,
        refreshToken: data?['refreshToken'] as String?,
        fallbackEmail: email.trim().toLowerCase(),
        sessionId: data?['sessionId'] as String?,
        trustedDeviceToken: data?['trustedDeviceToken'] as String?,
        deviceId: identity.deviceId,
        deviceName: identity.deviceName,
        needsProfileSetup: data?['needsProfileSetup'] as bool?,
      );
    });
  }

  Future<void> loginWithTrustedDevice() async {
    final profile = _trustedDeviceProfile;
    if (profile == null) {
      throw Exception('Thiết bị này chưa lưu phiên tin cậy. Vui lòng đăng nhập bằng Gmail OTP.');
    }
    final email = (profile['email'] ?? '').toString().trim();
    final deviceId = (profile['deviceId'] ?? '').toString().trim();
    final token = (profile['trustedDeviceToken'] ?? '').toString().trim();
    if (email.isEmpty || deviceId.isEmpty || token.isEmpty) {
      await clearTrustedDevice();
      throw Exception('Dữ liệu thiết bị tin cậy không đầy đủ. Vui lòng xác thực lại qua Gmail OTP.');
    }

    final bio = await NativeAuthBridge.authenticateBiometric(
      title: 'Đăng nhập nhanh SafeSolo',
      subtitle: 'Xác thực vân tay hoặc khuôn mặt cho $email',
    );
    if (!bio.authenticated) {
      throw Exception(bio.error ?? 'Đã hủy xác thực sinh trắc học.');
    }

    await _runBusy(() async {
      final identity = await NativeAuthBridge.getDeviceIdentity();
      try {
        final result = await _api.trustedDeviceLogin(
          email: email,
          deviceId: deviceId,
          trustedDeviceToken: token,
          deviceName: identity.deviceName,
        );
        final data = result['data'] as Map<String, dynamic>?;
        final userData = data?['user'] as Map<String, dynamic>?;
        if (userData == null) {
          throw Exception('Không nhận được thông tin phiên đăng nhập từ máy chủ.');
        }
        await _finalizeAuthenticatedSession(
          userData: userData,
          token: data?['token'] as String?,
          refreshToken: data?['refreshToken'] as String?,
          fallbackEmail: email,
          sessionId: data?['sessionId'] as String?,
          deviceId: deviceId,
          deviceName: identity.deviceName,
          needsProfileSetup: false,
          isExistingAccountLogin: true,
        );
      } catch (e) {
        final msg = e.toString();
        if (msg.contains('401') || msg.contains('thu hồi') || msg.contains('hết hạn')) {
          await clearTrustedDevice();
        }
        rethrow;
      }
    });
  }

  Future<void> refreshUser() async {
    final current = _user;
    if (current == null) {
      return;
    }
    final refreshed = await _api.getUserById(current.id);
    _user = User.fromUserModel(refreshed, email: current.email);
    _medical = _fromMedicalProfile(
      await _api.getMedicalProfile(current.id),
      citizenId: _medical.citizenId,
      permanentAddress: _medical.permanentAddress,
    );
    _automation = _fromAutomationSettings(
      await _api.getAutomationSettings(current.id),
      stepTrackingEnabled: _automation.stepTrackingEnabled,
    );
    _security = _mergeSecuritySettings(
      _security,
      await _api.getSecuritySettings(current.id),
    );
    _alertPolicy = await _api.getAlertPolicy(current.id);
    _interactionEvents = await _api.listInteractions(current.id);
    _seedDemoCollections();
    _homeAnchor ??= _user?.lastKnownLocation;
    _updateBadges();
    await _evaluateSafetyAutomation();
    _restartRuntimeAutomation();
    await _syncPushTokenIfNeeded();
    await _syncBackgroundSafetyService();
    notifyListeners();
    await _saveToStorage();
  }

  Future<void> signOut() async {
    final previousUserId = _user?.id;
    _stopRuntimeAutomation();
    _user = null;
    _authToken = null;
    _refreshToken = null;
    _currentSessionId = null;
    ApiService.setAuthToken(null);
    ApiService.setRefreshToken(null);
    WatchSyncManager.instance.setAuthBearerToken(null);
    OfflineSyncEngine.instance.authExpired.value = false;
    unawaited(SecureCredentialStore.instance.writeAuthToken(null));
    unawaited(SecureCredentialStore.instance.clearRefreshToken());
    ChatService.instance.disconnect();
    ChatService.instance.removeMessageListener(_onChatMessageReceived);
    ChatService.instance.removeRadarListener(_onRadarEventReceived);
    SafeCallService.instance.unbindSocket();
    FriendService.instance.unbindSession();
    _lastError = null;
    await _pushNotifications.removeTokenForUser(previousUserId);
    await BackgroundSafetyService.instance.stop();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_storageKey);
    await prefs.remove('safesolo_background_safety_config_v1');
    _onboarded = true;
    _dismissedMedicalNudge = false;
    _streak = 0;
    _mood = Mood.calm;
    _fcmPushEnabled = true;
    _backgroundMonitorEnabled = true;
    _medical = MedicalId();
    _automation = Automation();
    _security = Security();
    _vaultEntries = _defaultVaultEntries();
    _vaultReleaseAt = null;
    _vaultAutoWipeAt = null;
    _badges = [];
    _circlePosts = const [];
    _chatThreads = const [];
    _heroes = const [];
    _radarIncidents = const [];
    _alertPolicy = null;
    _interactionEvents = const [];
    _homeAnchor = null;
    notifyListeners();
  }

  Future<void> checkIn({
    Mood? mood,
    String type = 'HARD_TAP',
    String? passiveSource,
    bool isDuress = false,
    int? snoozeMinutes,
    String? routineType,
    Map<String, dynamic>? mediaSnapshot,
    String? familyPingRef,
    Map<String, dynamic>? metadata,
  }) async {
    final current = _user;
    if (current == null) {
      throw Exception('Chưa có hồ sơ người dùng. Vui lòng đăng nhập lại.');
    }

    await _runBusy(() async {
      double finalLat = current.lastKnownLocation?.lat ?? 0.0;
      double finalLng = current.lastKnownLocation?.lng ?? 0.0;
      try {
        final position = await _locationService.getBestEffortLocation(
          fallbackLat: current.lastKnownLocation?.lat,
          fallbackLng: current.lastKnownLocation?.lng,
        );
        finalLat = position.lat;
        finalLng = position.lng;
      } catch (_) {}

      UserModel? updated;
      try {
        updated = await _api.checkin(
          userId: current.id,
          lat: finalLat,
          lng: finalLng,
          type: type,
          passiveSource: passiveSource,
          isDuress: isDuress,
          snoozeMinutes: snoozeMinutes,
          routineType: routineType,
          mediaSnapshot: mediaSnapshot,
          familyPingRef: familyPingRef,
          metadata: metadata,
        );
      } catch (err) {
        debugPrint('[AppProvider.checkin] Network/Offline fallback: $err');
        
        // --- 9. Offline-First Queue Sync ---
        unawaited(OfflineSyncEngine.instance.enqueueRequest(
          endpoint: '/users/${current.id}/checkin',
          method: 'POST',
          body: {
            'lat': finalLat,
            'lng': finalLng,
            'type': type,
            if (passiveSource != null) 'passiveSource': passiveSource,
            'isDuress': isDuress,
            if (snoozeMinutes != null) 'snoozeMinutes': snoozeMinutes,
            if (routineType != null) 'routineType': routineType,
            if (mediaSnapshot != null) 'mediaSnapshot': mediaSnapshot,
            if (familyPingRef != null) 'familyPingRef': familyPingRef,
            if (metadata != null) 'metadata': metadata,
          },
        ));

        final isPartial = (type == 'SNOOZE' || type == 'SOFT_PASSIVE');
        final cycleMinutes = !isPartial
            ? current.timerIntervalMinutes
            : (type == 'SNOOZE' ? (snoozeMinutes ?? 30) : 45);
        _user = current.copyWith(
          currentStatus: 'SAFE',
          lastCheckinTime: DateTime.now(),
          nextDeadline: DateTime.now().add(Duration(minutes: cycleMinutes)),
          consecutiveSoftCheckins: 0,
        );
      }

      if (updated != null) {
        _user = User.fromUserModel(updated, email: current.email);
      }
      unawaited(NativeAlarmBridge.instance.stopCheckinSound());
      _homeAnchor = AppLocation(
        lat: finalLat,
        lng: finalLng,
        updatedAt: DateTime.now(),
      );
      _wasOutsideHome = false;
      _lastOverdueNotificationAt = null;
      _deadmanOverdueSmsDispatched = false;
      unawaited(OfflineSosService.instance.syncEmergencyContext(
        phoneNumbers: current.emergencyContacts.map((e) => e.phone).toList(),
        victimName: current.name,
        lat: finalLat,
        lng: finalLng,
      ));
      if (mood != null) {
        _mood = mood;
      }
      if (!isDuress && type != 'SNOOZE' && type != 'SOFT_PASSIVE') {
        _streak += 1;
      }
      try {
        await _api.createInteraction(
          userId: current.id,
          type: isDuress
              ? 'CHECKIN_DURESS'
              : (type == 'SNOOZE' ? 'CHECKIN_SNOOZE' : 'CHECKIN_COMPLETED'),
          source: passiveSource != null ? 'DEVICE_SENSOR' : 'MOBILE_APP',
          metadata: {
            'mood': (_mood ?? Mood.calm).name,
            'type': type,
            'isDuress': isDuress,
            'location': {
              'lat': finalLat,
              'lng': finalLng,
            },
          },
        );
      } catch (_) {}
      if (!isDuress && type != 'SNOOZE' && type != 'SOFT_PASSIVE') {
        _prependOwnPost(
          message: type == 'EMOTIONAL_MOMENT'
              ? 'Tôi vừa gửi khoảnh khắc check-in bình an!'
              : 'Tôi vừa check-in an toàn. Mọi người có thể yên tâm nhé!',
          moodLabel: _labelForMood(_mood ?? Mood.calm),
          scope: CircleScope.family,
        );
        _updateChatPreview(
          'family',
          'Đã nhận check-in mới của ${_user?.name ?? 'bạn'}',
        );
      }
      try {
        _interactionEvents = await _api.listInteractions(current.id);
      } catch (_) {}
      _vaultReleaseAt = null;
      _updateBadges();
      await _evaluateSafetyAutomation();
      await _saveToStorage();
      _restartRuntimeAutomation();
      unawaited(syncNativeCheckinAlarms());

      // Đồng bộ hạn chót mới (ISO-8601) sang Galaxy Watch 5
      _syncTimerToWatch();
    });
  }

  Future<void> performSoftCheckIn({String source = 'SCREEN_UNLOCK'}) async {
    await checkIn(type: 'SOFT_PASSIVE', passiveSource: source);
  }

  DateTime? _lastSmartPassiveCheckinAt;

  /// Check-in thụ động thông minh (Passive Smart Check-in):
  /// Tự động ghi nhận "Đang an toàn" và gia hạn 1 chu kỳ đầy đủ (+12h/24h)
  /// khi phát hiện >200 bước chân, rút sạc buổi sáng hoặc mở khóa màn hình.
  Future<void> performSmartPassiveCheckIn({
    required String source,
    Map<String, dynamic>? metadata,
  }) async {
    final now = DateTime.now();
    if (_lastSmartPassiveCheckinAt != null &&
        now.difference(_lastSmartPassiveCheckinAt!).inMinutes < 2) {
      debugPrint('[AppProvider] Smart passive check-in debounced for source $source.');
      return;
    }
    _lastSmartPassiveCheckinAt = now;

    try {
      await checkIn(
        type: 'SMART_PASSIVE',
        passiveSource: source,
        metadata: {
          ...?metadata,
          'smartPassiveRenewal': true,
          'source': source,
          'timestamp': now.toIso8601String(),
        },
      );

      String alertTitle = '🛡️ CHECK-IN THỤ ĐỘNG THÔNG MINH';
      String alertBody = 'Đã tự động xác nhận bạn an toàn và gia hạn 1 chu kỳ!';
      if (source == 'PEDOMETER_BURST') {
        alertTitle = '🚶 BƯỚC CHÂN TÍCH CỰC (>200 BƯỚC)';
        alertBody = 'Hệ thống phát hiện vận động thực tế và đã tự gia hạn 1 chu kỳ an toàn!';
      } else if (source == 'CHARGER_UNPLUGGED') {
        alertTitle = '⚡ RÚT SẠC PIN BUỔI SÁNG';
        alertBody = 'Nhận diện bạn bắt đầu ngày mới an toàn. Đã tự động gia hạn 1 chu kỳ!';
      } else if (source == 'SCREEN_UNLOCK') {
        alertTitle = '📱 TƯƠNG TÁC MỞ KHÓA MÀN HÌNH';
        alertBody = 'Ghi nhận người dùng đang sử dụng thiết bị. Đã tự động gia hạn an toàn!';
      } else if (source == 'WAKE_UP_PULSE') {
        alertTitle = '💤 NHỊP TIM THỨC GIẤC (BIOACTIVE PPG)';
        alertBody = 'Nhận diện thức dậy bình an qua nhịp tim & cử động cổ tay. Đã tự gia hạn an toàn!';
      } else if (source == 'HOME_WIFI' || source == 'SAFE_GEOFENCE') {
        alertTitle = '🏠 CẮM SẠC & WI-FI NHÀ (DOCKING ANCHOR)';
        alertBody = 'Đã về nhà an toàn & cắm sạc. Kích hoạt Chế độ Nghỉ ngơi (Quiet Hours), miễn báo động đêm!';
      }

      unawaited(_notifications.showAlert(
        id: 9093,
        title: alertTitle,
        body: alertBody,
      ));
    } catch (e) {
      debugPrint('[AppProvider] Smart passive check-in error: $e');
    }
  }

  /// Xử lý sự kiện rút sạc pin (Morning routine unplug 05:00 - 11:00)
  Future<void> handleChargerStateChanged({required bool isCharging}) async {
    final now = DateTime.now();
    if (!isCharging && now.hour >= 5 && now.hour <= 11) {
      debugPrint('[AppProvider] Morning charger unplug detected at ${now.hour}:${now.minute}. Auto smart check-in...');
      await performSmartPassiveCheckIn(
        source: 'CHARGER_UNPLUGGED',
        metadata: {'unpluggedAt': now.toIso8601String(), 'morningRoutine': true},
      );
    }
  }

  /// Xử lý sự kiện mở khóa màn hình hoặc resume app
  Future<void> handleScreenUnlock() async {
    final lastCheckin = _user?.lastCheckinTime;
    final now = DateTime.now();
    if (lastCheckin == null || now.difference(lastCheckin).inMinutes >= 45) {
      debugPrint('[AppProvider] Screen unlock / active resume detected. Auto smart check-in...');
      await performSmartPassiveCheckIn(
        source: 'SCREEN_UNLOCK',
        metadata: {'unlockedAt': now.toIso8601String()},
      );
    }
  }

  Future<void> performSnooze({int minutes = 30}) async {
    await checkIn(type: 'SNOOZE', snoozeMinutes: minutes);
  }

  bool _deadmanOverdueSmsDispatched = false;

  Future<void> performDuressCheckIn() async {
    try {
      await checkIn(type: 'DURESS_FAKE', isDuress: true);
    } catch (_) {}
    // Luôn phát kèm SMS âm thầm qua SmsManager nếu có mạng kém/mất kết nối để không lộ giao diện Tin nhắn
    final current = _user;
    if (current != null && current.emergencyContacts.isNotEmpty) {
      unawaited(OfflineSosService.instance.sendDirectSms(
        phoneNumber: current.emergencyContacts.first.phone,
        message: OfflineSosService.instance.formatEmergencySms(
          victimName: current.name.isNotEmpty ? current.name : 'Tôi',
          lat: current.lastKnownLocation?.lat ?? 0.0,
          lng: current.lastKnownLocation?.lng ?? 0.0,
          heartRate: PedometerService.instance.heartRate,
          spO2: PedometerService.instance.spO2,
          reason: 'DURESS PIN 9999 - CANH BAO CUONG BUC NGAM',
        ),
        fallbackToComposer: false,
      ));
    }
  }

  Future<void> performEmotionalCheckIn({
    required Mood mood,
    String? note,
    String? photoUrl,
    String? audioSnippetUrl,
  }) async {
    await checkIn(
      mood: mood,
      type: 'EMOTIONAL_MOMENT',
      mediaSnapshot: {
        if (photoUrl != null) 'photoUrl': photoUrl,
        if (audioSnippetUrl != null) 'audioSnippetUrl': audioSnippetUrl,
        if (note != null) 'note': note,
      },
    );
  }

  Future<void> performRoutineCheckIn({required String routineType}) async {
    await checkIn(type: 'ROUTINE', routineType: routineType);
  }

  /// 1. Sleep Wake-up Pulse Check-in (Nhịp tim thức giấc qua PPG BioActive)
  Future<void> performWakeUpPulseCheckin({
    required int restingBpm,
    required int wakeBpm,
    bool movementDetected = true,
  }) async {
    await performSmartPassiveCheckIn(
      source: 'WAKE_UP_PULSE',
      metadata: {
        'restingBpm': restingBpm,
        'wakeBpm': wakeBpm,
        'movementDetected': movementDetected,
        'wakeUpTime': DateTime.now().toIso8601String(),
      },
    );
  }

  /// Đánh giá nhịp tim nguy cấp buổi sáng: Quá 9:30 sáng nhịp tim vẫn ở mức ngủ hoặc biến mất
  Future<bool> evaluateSleepPulseHealth({
    required int currentBpm,
    required DateTime time,
  }) async {
    final isPastMorningDeadline = (time.hour > 9 || (time.hour == 9 && time.minute >= 30));
    final isDangerouslyLow = currentBpm < 55 && currentBpm > 0;
    final isMissingPulse = currentBpm <= 0;

    if (isPastMorningDeadline && (isDangerouslyLow || isMissingPulse)) {
      debugPrint('[AppProvider] CẢNH BÁO NGUY CẤP: Quá 9:30 sáng nhịp tim vẫn bất thường ($currentBpm bpm)!');
      unawaited(_notifications.showAlert(
        id: 9094,
        title: '🚨 CẢNH BÁO NGUY CẤP: NHỊP TIM BẤT THƯỜNG',
        body: 'Quá 9:30 sáng nhịp tim ($currentBpm bpm) ở mức nguy hiểm. Hệ thống đã kích hoạt báo động người thân!',
      ));
      if (_user != null) {
        try {
          await triggerSilentSos();
        } catch (_) {}
      }
      return false;
    }
    return true;
  }

  /// 2. Cắm sạc & Wi-Fi Nhà (Home Wi-Fi & Docking Anchor)
  Future<void> handleHomeArrivalAndDocking({
    required bool isHomeWifi,
    required bool isCharging,
    String? ssid,
  }) async {
    if (isHomeWifi || isCharging) {
      _isQuietHoursMode = true;
      notifyListeners();
      await performSmartPassiveCheckIn(
        source: 'HOME_WIFI',
        metadata: {
          'isHomeWifi': isHomeWifi,
          'isCharging': isCharging,
          'ssid': ssid ?? 'SafeSolo_Home_WiFi',
          'homeDocking': true,
          'quietHoursActive': true,
        },
      );
    }
  }

  /// 3. Wear OS Double Wrist-Twist Gesture (Lắc cổ tay 2 nhịp nhanh khi tay bận/ướt)
  Future<void> performWristTwistCheckin() async {
    HapticFeedback.mediumImpact();
    await Future.delayed(const Duration(milliseconds: 150));
    HapticFeedback.heavyImpact();

    await checkIn(
      type: 'GESTURE_WRIST_TWIST',
      mood: Mood.calm,
      metadata: {
        'gesture': 'DOUBLE_WRIST_TWIST',
        'sensor': 'GYROSCOPE',
        'hapticFeedback': 'TACK_TACK',
      },
    );

    unawaited(_notifications.showAlert(
      id: 9096,
      title: '⌚ CỬ CHỈ LẮC CỔ TAY (DOUBLE TWIST)',
      body: 'Đã điểm danh an toàn tức thì qua con quay hồi chuyển Gyroscope!',
    ));
  }

  /// 4. Hardware Key Combo (Bấm Vol Up x2 + Vol Down x1 hoặc giữ Home 1.5s)
  Future<void> performHardwareKeyComboCheckin() async {
    HapticFeedback.lightImpact();
    await Future.delayed(const Duration(milliseconds: 100));
    HapticFeedback.lightImpact();

    await checkIn(
      type: 'HARDWARE_KEY_COMBO',
      metadata: {
        'combo': 'VOL_UP_UP_DOWN',
        'screenOff': true,
        'trigger': 'HARDWARE_KEYS',
      },
    );

    unawaited(_notifications.showAlert(
      id: 9097,
      title: '🔑 TỔ HỢP PHÍM CỨNG (HARDWARE KEY)',
      body: 'Đã xác nhận an toàn ngầm (không cần mở màn hình cảm ứng)!',
    ));
  }

  /// 5. Voice Safe-Phrase & Stealth Duress Trigger
  Future<VoiceCheckinResult> processVoiceCheckinPhrase(String phrase) async {
    final normalized = phrase.toLowerCase().trim();
    debugPrint('[AppProvider] Processing voice checkin phrase: "$phrase"');

    final duressKeywords = [
      'rất bận',
      'rat ban',
      'đang bận',
      'dang ban',
      'trời đẹp',
      'troi dep',
      'thời tiết đẹp',
      'hôm nay trời đẹp',
      'khẩn cấp',
      'cứu',
      'nguy hiểm',
    ];

    bool isDuress = false;
    for (final kw in duressKeywords) {
      if (normalized.contains(kw)) {
        isDuress = true;
        break;
      }
    }

    if (isDuress) {
      debugPrint('[AppProvider] DURESS DETECTED in voice: "$phrase"! Secretly activating SOS...');
      await performDuressCheckIn();

      // Bật ghi âm môi trường xung quanh 30 giây ngầm
      try {
        final started = await _audioNoteService.start();
        if (started) {
          Future.delayed(const Duration(seconds: 30), () async {
            try {
              final note = await _audioNoteService.stop();
              debugPrint('[AppProvider] Duress 30s audio recording captured at: ${note?.path}');
            } catch (_) {}
          });
        }
      } catch (e) {
        debugPrint('[AppProvider] Error starting stealth duress audio: $e');
      }

      // Đánh lừa kẻ xấu: Màn hình app vẫn hiển thị thông báo tích xanh như bình thường!
      return const VoiceCheckinResult(
        success: true,
        isDuress: true,
        message: 'Đã check-in an toàn thành công!',
      );
    }

    final safeKeywords = [
      'tôi an toàn',
      'toi an toan',
      'safesolo',
      'an toàn',
      'an toan',
      'bình an',
      'binh an',
      'im safe',
      'safe',
    ];

    bool isSafe = false;
    for (final kw in safeKeywords) {
      if (normalized.contains(kw)) {
        isSafe = true;
        break;
      }
    }

    if (isSafe) {
      await checkIn(
        type: 'VOICE_KEYWORD',
        metadata: {
          'spokenPhrase': phrase,
          'normalized': normalized,
          'aiRecognized': true,
        },
      );
      unawaited(_notifications.showAlert(
        id: 9098,
        title: '🎙️ ĐIỂM DANH BẰNG GIỌNG NÓI',
        body: 'Trợ lý AI: "SafeSolo, tôi an toàn" - Đã gia hạn an toàn thành công!',
      ));
      return const VoiceCheckinResult(
        success: true,
        isDuress: false,
        message: 'Trợ lý AI: Đã nhận diện giọng nói và gia hạn chu kỳ an toàn!',
      );
    }

    return const VoiceCheckinResult(
      success: false,
      isDuress: false,
      message: 'Không nhận diện được khẩu lệnh. Hãy nói: "SafeSolo, tôi an toàn"',
    );
  }

  /// 6. Cặp đôi tương hỗ (Buddy / Couple Cross Check-in)
  Future<void> performBuddyCrossCheckin({
    required String buddyId,
    required String buddyName,
    String? message,
  }) async {
    await checkIn(
      type: 'BUDDY_CROSS_CHECKIN',
      metadata: {
        'buddyId': buddyId,
        'buddyName': buddyName,
        'crossReply': true,
        'message': message ?? 'Tôi cũng an toàn, bạn yên tâm nhé!',
      },
    );

    unawaited(_notifications.showAlert(
      id: 9099,
      title: '🤝 ĐIỂM DANH CẶP ĐÔI TƯƠNG HỖ',
      body: 'Đã 1-chạm xác nhận an toàn cho cả hai ($buddyName & bạn)!',
    ));
  }

  /// 7. Check-in uống thuốc bằng Camera quét (Medication Vision Check-in)
  Future<void> performMedicationVisionCheckin({
    required String pillName,
    String? photoPath,
    String? note,
  }) async {
    await checkIn(
      type: 'MEDICATION_VISION',
      routineType: 'MEDICATION',
      mediaSnapshot: {
        if (photoPath != null) 'photoUrl': photoPath,
        'note': note ?? 'Đã quét và uống thuốc $pillName đúng lịch trình',
      },
      metadata: {
        'pillName': pillName,
        'visionVerified': true,
        'medicalSync': true,
      },
    );

    unawaited(_notifications.showAlert(
      id: 9100,
      title: '💊 ĐIỂM DANH UỐNG THUỐC (MEDICATION VISION)',
      body: 'Đã hoàn tất điểm danh sinh tử & tự động cập nhật sổ theo dõi y tế ($pillName)!',
    ));
  }

  Future<void> sendFamilyPing({
    required String targetUserId,
    required String fromName,
    String? message,
  }) async {
    await _api.sendFamilyPing(
      userId: targetUserId,
      fromName: fromName,
      message: message,
    );
  }

  Future<void> respondToFamilyPing({
    required String pingId,
    String? responseMessage,
  }) async {
    final current = _user;
    if (current == null) {
      return;
    }
    await _runBusy(() async {
      final position = await _locationService.getBestEffortLocation(
        fallbackLat: current.lastKnownLocation?.lat,
        fallbackLng: current.lastKnownLocation?.lng,
      );
      final updated = await _api.respondFamilyPing(
        userId: current.id,
        pingId: pingId,
        responseMessage: responseMessage,
        lat: position.lat,
        lng: position.lng,
      );
      _user = User.fromUserModel(updated, email: current.email);
      notifyListeners();
    });
  }

  Future<void> acknowledgeReminder() async {
    final current = _user;
    if (current == null) {
      return;
    }

    await _runBusy(() async {
      await _api.createInteraction(
        userId: current.id,
        type: 'MORNING_ACK',
        source: 'MOBILE_APP',
        metadata: {'screen': 'home'},
      );
      _interactionEvents = await _api.listInteractions(current.id);
      await _saveToStorage();
    });
  }

  Future<void> setGraceHours(int hours) async {
    final current = _user;
    if (current == null) {
      return;
    }
    final clampedHours = hours.clamp(1, 168);
    await _runBusy(() async {
      final fallbackDeadline = DateTime.now().add(Duration(hours: clampedHours));
      if (!WatchSyncManager.kIsTesting) {
        try {
          final updated = await _api.updateTimer(current.id, clampedHours * 60);
          _user = User.fromUserModel(updated, email: current.email);
        } catch (_) {
          _user = current.copyWith(
            timerIntervalMinutes: clampedHours * 60,
            checkinMode: 'INTERVAL',
            nextDeadline: fallbackDeadline,
            checkinStage: 'SAFE',
            currentStatus: current.currentStatus == 'SOS' ? 'SOS' : 'SAFE',
          );
        }
      } else {
        _user = current.copyWith(
          timerIntervalMinutes: clampedHours * 60,
          checkinMode: 'INTERVAL',
          nextDeadline: fallbackDeadline,
          checkinStage: 'SAFE',
          currentStatus: current.currentStatus == 'SOS' ? 'SOS' : 'SAFE',
        );
      }
      await _evaluateSafetyAutomation();
      await _saveToStorage();
      unawaited(syncNativeCheckinAlarms());
      _syncTimerToWatch();
    });
  }

  Future<void> setQuietHours({
    required String start,
    required String end,
    required int falseAlertGraceMinutes,
  }) async {
    final current = _user;
    if (current == null) {
      return;
    }
    await _runBusy(() async {
      final updated = await _api.updatePreferences(
        userId: current.id,
        quietHoursStart: start,
        quietHoursEnd: end,
        falseAlertGraceMinutes: falseAlertGraceMinutes,
      );
      _user = User.fromUserModel(updated, email: current.email);
      await _saveToStorage();
      unawaited(syncNativeCheckinAlarms());
    });
  }

  Future<void> updateAlertPolicy({
    required int level1Minutes,
    required int level2Minutes,
    required int level3Minutes,
    required bool level4Enabled,
  }) async {
    final current = _user;
    if (current == null) {
      return;
    }

    await _runBusy(() async {
      _alertPolicy = await _api.updateAlertPolicy(
        userId: current.id,
        level1Minutes: level1Minutes,
        level2Minutes: level2Minutes,
        level3Minutes: level3Minutes,
        level4Enabled: level4Enabled,
      );
      await _saveToStorage();
    });
  }

  Future<void> startVacation(int days) async {
    final current = _user;
    if (current == null) {
      return;
    }
    await _runBusy(() async {
      final updated = await _api.setSleepMode(
        userId: current.id,
        minutes: days * 24 * 60,
      );
      _user = User.fromUserModel(updated, email: current.email);
      await _saveToStorage();
    });
  }

  Future<void> endVacation() async {
    final current = _user;
    if (current == null) {
      return;
    }
    await _runBusy(() async {
      final updated = await _api.setSleepMode(userId: current.id, minutes: 0);
      _user = User.fromUserModel(updated, email: current.email);
      await _evaluateSafetyAutomation();
      await _saveToStorage();
    });
  }

  Future<void> setSleepModeHours(int hours) async {
    final current = _user;
    if (current == null) {
      return;
    }
    await _runBusy(() async {
      final boundedHours = hours.clamp(1, 24);
      final updated = await _api.setSleepMode(
        userId: current.id,
        minutes: boundedHours * 60,
      );
      _user = User.fromUserModel(updated, email: current.email);
      await _evaluateSafetyAutomation();
      await _saveToStorage();
    });
  }

  Future<void> setDarkMode(bool enabled) async {
    _isDarkMode = enabled;
    await _saveToStorage();
    notifyListeners();
  }

  Future<void> setHighContrast(bool enabled) async {
    await setDarkMode(enabled);
  }

  Future<void> setCustomServerUrl(String url) async {
    await AppConstants.setCustomBaseUrl(url);
    if (!kIsWeb) {
      unawaited(
        const MethodChannel('com.example.safesolo/watch_native')
            .invokeMethod('syncWearServerConfig', {
              'backendBaseUrl': AppConstants.backendBaseUrl,
            })
            .catchError((_) => null),
      );
    }
    notifyListeners();
  }

  Future<void> setFcmPushEnabled(bool enabled) async {
    final current = _user;
    _fcmPushEnabled = enabled;
    if (current != null) {
      if (enabled) {
        await _syncPushTokenIfNeeded();
      } else {
        await _pushNotifications.removeTokenForUser(current.id);
      }
    }
    await _saveToStorage();
    notifyListeners();
  }

  Future<void> setBackgroundMonitorEnabled(bool enabled) async {
    _backgroundMonitorEnabled = enabled;
    await _saveToStorage();
    await _syncBackgroundSafetyService();
    notifyListeners();
  }

  Future<void> setLanguage(AppLanguage language) async {
    _language = language;
    await _saveToStorage();
    notifyListeners();
  }

  Future<void> setMedical(MedicalId medical) async {
    final current = _user;
    if (current == null) {
      _medical = medical;
      _updateBadges();
      await _saveToStorage();
      notifyListeners();
      return;
    }
    await _runBusy(() async {
      final profile = await _api.updateMedicalProfile(
        userId: current.id,
        profile: _toMedicalProfile(current.id, medical),
      );
      _medical = _fromMedicalProfile(
        profile,
        citizenId: medical.citizenId,
        permanentAddress: medical.permanentAddress,
      );
      _updateBadges();
      await _saveToStorage();
    });
  }

  Future<void> setAutomation(Automation automation) async {
    final current = _user;
    if (current == null) {
      _automation = automation;
      _updateBadges();
      await _saveToStorage();
      _restartRuntimeAutomation();
      notifyListeners();
      return;
    }
    await _runBusy(() async {
      final settings = await _api.updateAutomationSettings(
        userId: current.id,
        settings: _toAutomationSettings(current.id, automation),
      );
      _automation = _fromAutomationSettings(settings);
      _automation.stepTrackingEnabled = automation.stepTrackingEnabled;
      _updateBadges();
      await _saveToStorage();
      _restartRuntimeAutomation();
    });
  }

  Future<void> setSecurity(Security security) async {
    final current = _user;
    _security = security;
    _updateBadges();
    await _saveToStorage();
    notifyListeners();

    if (current != null && !WatchSyncManager.kIsTesting) {
      try {
        final remote = await _api.updateSecuritySettings(
          userId: current.id,
          stealthMode: security.stealthMode,
          autoWipeDays: security.autoWipeDays,
          encryptionEnabled: security.encryptionEnabled,
          realPin: security.realPin.trim().isNotEmpty ? security.realPin.trim() : null,
          duressPin: security.duressPin.trim(),
          pinHint: security.pinHint,
          allowBiometricRecovery: security.allowBiometricRecovery,
        );
        _security = security.copyWith(
          autoWipeDays: remote.autoWipeDays,
          encryptionEnabled: remote.encryptionEnabled,
          pinHint: remote.pinHint.isNotEmpty ? remote.pinHint : security.pinHint,
          allowBiometricRecovery: remote.allowBiometricRecovery,
          hasRemoteRealPin: remote.hasRealPin || security.realPin.trim().isNotEmpty,
          hasRemoteDuressPin: remote.hasDuressPin || security.duressPin.trim().isNotEmpty,
          recoveryEmailMasked: remote.recoveryEmailMasked.isNotEmpty
              ? remote.recoveryEmailMasked
              : security.recoveryEmailMasked,
        );
        _updateBadges();
        await _saveToStorage();
        notifyListeners();
      } catch (e) {
        debugPrint('[AppProvider.setSecurity] Sync remote failed, saved locally: $e');
      }
    }
  }

  /// Nhóm 49: Địa chỉ Gmail đã ẩn một phần dùng cho màn hình khôi phục PIN.
  String get maskedRecoveryGmail {
    if (_security.recoveryEmailMasked.trim().isNotEmpty) {
      return _security.recoveryEmailMasked.trim();
    }
    final raw = (_user?.email ?? '').trim().toLowerCase();
    if (!raw.contains('@')) return '';
    final parts = raw.split('@');
    final local = parts[0];
    final visible = local.length <= 2 ? local.substring(0, 1) : local.substring(0, 2);
    return '$visible***@${parts[1]}';
  }

  /// Nhóm 49: Kiểm tra PIN Máy tính Ẩn (ưu tiên local nhanh, fallback server bcrypt khi đổi máy).
  /// Trả về `'REAL'`, `'DURESS'` hoặc `'NONE'`.
  Future<String> verifyStealthPin(String rawPin) async {
    final pin = rawPin.trim();
    if (pin.isEmpty) return 'NONE';
    final localDuress = _security.duressPin.trim();
    if (localDuress.isNotEmpty && pin == localDuress) {
      return 'DURESS';
    }
    final localReal = _security.realPin.trim();
    if (localReal.isNotEmpty && pin == localReal) {
      return 'REAL';
    }
    final current = _user;
    if (current != null &&
        !WatchSyncManager.kIsTesting &&
        (_security.hasRemoteRealPin || _security.hasRemoteDuressPin) &&
        RegExp(r'^\d{4,8}$').hasMatch(pin)) {
      try {
        final matched = await _api.verifySecurityPin(userId: current.id, pin: pin);
        if (matched == 'REAL') {
          _security = _security.copyWith(realPin: pin, hasRemoteRealPin: true);
          unawaited(_saveToStorage());
          return 'REAL';
        }
        if (matched == 'DURESS') {
          _security = _security.copyWith(duressPin: pin, hasRemoteDuressPin: true);
          unawaited(_saveToStorage());
          return 'DURESS';
        }
      } catch (e) {
        debugPrint('[AppProvider.verifyStealthPin] Remote verify error: $e');
      }
    }
    return 'NONE';
  }

  /// Nhóm 49: Gửi mã OTP 6 chữ số về Gmail đã đăng ký của tài khoản.
  Future<Map<String, dynamic>> sendStealthRecoveryGmailOtp() async {
    final current = _user;
    if (current == null) {
      throw Exception('Không tìm thấy phiên đăng nhập tài khoản.');
    }
    final email = current.email.trim();
    if (email.isEmpty || !email.contains('@')) {
      throw Exception('Tài khoản của bạn chưa gắn địa chỉ Gmail. Hãy dùng Vân tay / Khóa màn hình máy để mở khóa.');
    }
    return _api.sendStealthPinRecoveryOtp(userId: current.id, email: email);
  }

  /// Nhóm 49: Xác minh mã OTP 6 chữ số nhận qua Gmail, đặt lại mã PIN mới và tắt Máy tính Ẩn.
  Future<void> recoverStealthPinWithGmailOtp({
    required String otpCode,
    required String newRealPin,
    String? newPinHint,
  }) async {
    final current = _user;
    if (current == null) {
      throw Exception('Không tìm thấy phiên đăng nhập tài khoản.');
    }
    final cleanPin = newRealPin.trim();
    if (!RegExp(r'^\d{4,8}$').hasMatch(cleanPin)) {
      throw Exception('Mã PIN mới phải gồm từ 4 đến 8 chữ số.');
    }
    if (_security.duressPin.trim().isNotEmpty && cleanPin == _security.duressPin.trim()) {
      throw Exception('Mã PIN mới tuyệt đối không được trùng với mã PIN cưỡng ép!');
    }

    final res = await _api.recoverStealthPinWithOtp(
      userId: current.id,
      otpCode: otpCode.trim(),
      newRealPin: cleanPin,
      pinHint: newPinHint,
      emailForFallback: current.email,
    );

    final updated = _security.copyWith(
      realPin: cleanPin,
      stealthMode: false,
      pinHint: newPinHint ?? _security.pinHint,
      hasRemoteRealPin: true,
    );
    if (res['usedAuthFallback'] == true) {
      await setSecurity(updated);
    } else {
      _security = updated;
      _updateBadges();
      await _saveToStorage();
      notifyListeners();
    }
  }

  /// Nhóm 49: Lưu PIN mới & tắt Stealth Mode sau khi chủ máy đã xác thực thành công bằng Vân tay / Khóa màn hình máy.
  Future<void> completeBiometricPinReset({
    required String newRealPin,
    String? newPinHint,
  }) async {
    final cleanPin = newRealPin.trim();
    if (!RegExp(r'^\d{4,8}$').hasMatch(cleanPin)) {
      throw Exception('Mã PIN mới phải gồm từ 4 đến 8 chữ số.');
    }
    if (_security.duressPin.trim().isNotEmpty && cleanPin == _security.duressPin.trim()) {
      throw Exception('Mã PIN mới tuyệt đối không được trùng với mã PIN cưỡng ép!');
    }
    await setSecurity(
      _security.copyWith(
        realPin: cleanPin,
        stealthMode: false,
        pinHint: newPinHint ?? _security.pinHint,
        hasRemoteRealPin: true,
      ),
    );
  }

  Future<void> saveVaultEntry({
    required String entryId,
    required String content,
  }) async {
    _vaultEntries = _vaultEntries
        .map(
          (entry) => entry.id == entryId
              ? entry.copyWith(
                  content: content.trim(),
                  updatedAt: DateTime.now(),
                )
              : entry,
        )
        .toList();
    _updateBadges();
    await _saveToStorage();
    notifyListeners();
  }

  Future<void> setEmergencyContacts(List<EmergencyContact> contacts) async {
    final current = _user;
    if (current == null) {
      return;
    }
    await _runBusy(() async {
      final target = contacts.take(3).toList();
      final existing = current.emergencyContacts;
      final exactExisting = {
        for (final item in existing) '${item.name}|${item.phone}|${item.relation}': item,
      };
      final exactTarget = {
        for (final item in target) '${item.name}|${item.phone}|${item.relation}': item,
      };

      for (final item in existing) {
        final key = '${item.name}|${item.phone}|${item.relation}';
        if (!exactTarget.containsKey(key)) {
          await _api.deleteGuardian(userId: current.id, phone: item.phone);
        }
      }

      for (final item in target) {
        final key = '${item.name}|${item.phone}|${item.relation}';
        if (!exactExisting.containsKey(key)) {
          await _api.createGuardian(
            userId: current.id,
            name: item.name,
            phone: item.phone,
            relation: item.relation,
          );
        }
      }

      final refreshedContacts = await _api.listGuardians(current.id);
      _user = current.copyWith(
        emergencyContacts: refreshedContacts
            .map(
              (item) => EmergencyContact(
                name: item.name,
                phone: item.phone,
                relation: item.relation,
              ),
            )
            .toList(),
      );
      unawaited(
        OfflineSosService.instance.syncEmergencyContext(
          phoneNumbers: _user!.emergencyContacts.map((e) => e.phone).toList(),
          victimName: _user!.name,
          lat: _user!.lastKnownLocation?.lat,
          lng: _user!.lastKnownLocation?.lng,
        ),
      );
      await _saveToStorage();
    });
  }

  Future<void> reportDeviceSignal({
    required String signalType,
    Map<String, dynamic> payload = const {},
  }) async {
    final current = _user;
    if (current == null) {
      return;
    }
    await _api.createDeviceSignal(
      userId: current.id,
      signalType: signalType,
      payload: payload,
    );
    await refreshUser();
  }

  void _initWatchIntegration() {
    _watchAlertSubscription?.cancel();
    if (_user != null) {
      WatchSyncManager.instance.setActiveUserId(_user!.id);
    }
    WearOsService.instance.initialize();
    _watchAlertSubscription =
        PedometerService.instance.watchAlertStream.listen(_handleWatchAlert);

    // Điểm danh thụ động thông minh: Tự động Check-in khi phát hiện người dùng đi bộ >200 bước
    PedometerService.instance.onStepBurstDetected = (totalSteps, burstSteps) async {
      debugPrint('[AppProvider] Step burst detected: +$burstSteps steps (Total: $totalSteps). Auto smart passive check-in...');
      await performSmartPassiveCheckIn(
        source: 'PEDOMETER_BURST',
        metadata: {'burstSteps': burstSteps, 'totalSteps': totalSteps},
      );
    };

    // Đồng bộ điểm danh thực tế từ Samsung Galaxy Watch 5 sang Điện thoại
    WatchSyncManager.instance.onWatchCheckinReceived = (moodStr) async {
      if (WatchSyncManager.instance.isRunningOnWatch) return;
      debugPrint('[AppProvider] Watch check-in received ($moodStr). Auto checking in on phone...');
      Mood targetMood = Mood.happy;
      if (moodStr.contains('Bình thường')) targetMood = Mood.calm;
      if (moodStr.contains('Mệt mỏi')) targetMood = Mood.tired;
      if (moodStr.contains('Bất an') || moodStr.contains('sick')) targetMood = Mood.sick;
      try {
        if (moodStr.contains('Cử chỉ lắc cổ tay') || moodStr.contains('DOUBLE_TWIST')) {
          await checkIn(type: 'GESTURE_WRIST_TWIST', mood: targetMood);
        } else if (moodStr.contains('Tự động 200 bước')) {
          await performSmartPassiveCheckIn(source: 'PEDOMETER_BURST', metadata: {'burstSteps': 200});
        } else if (moodStr.contains('Nhịp tim thức giấc') || moodStr.contains('WAKE_UP_PULSE')) {
          await performSmartPassiveCheckIn(source: 'WAKE_UP_PULSE', metadata: {'restingBpm': 56, 'wakeBpm': 78});
        } else {
          try {
            await checkIn(type: 'WATCH_CHECKIN', mood: targetMood);
          } catch (_) {
            await checkIn(type: 'HARD_TAP', mood: targetMood);
          }
        }
        unawaited(_notifications.showAlert(
          id: 9092,
          title: '⌚ ĐÃ ĐIỂM DANH TỪ GALAXY WATCH 5',
          body: 'Đồng hồ vừa điểm danh an toàn ($moodStr). Bộ đếm đã được làm mới!',
        ));
      } catch (e) {
        debugPrint('[AppProvider] Error auto checkin from watch: $e');
      }
    };

    // Đồng bộ tìm điện thoại từ Đồng hồ sang Điện thoại
    WatchSyncManager.instance.onFindPhonePingReceived = () {
      if (WatchSyncManager.instance.isRunningOnWatch) return;
      debugPrint('[AppProvider] Watch is finding phone! Ringing phone...');
      _isFindPhoneActive = true;
      notifyListeners();
      HapticFeedback.heavyImpact();
      for (int i = 1; i <= 6; i++) {
        Future.delayed(Duration(milliseconds: i * 400), () => HapticFeedback.heavyImpact());
      }
      unawaited(_notifications.showAlert(
        id: 9991,
        title: '📱 ĐỒNG HỒ ĐANG TÌM ĐIỆN THOẠI',
        body: 'Samsung Galaxy Watch 5 đang kích hoạt tìm kiếm điện thoại này!',
      ));
    };

    // Đồng bộ báo động khẩn cấp từ Đồng hồ sang Điện thoại
    WatchSyncManager.instance.onWatchEmergencyReceived = (action, payload) async {
      debugPrint('[AppProvider] Watch emergency received: $action');
      final current = _user;
      if (current != null) {
        _user = current.copyWith(currentStatus: 'ALERT_TRIGGERED');
        notifyListeners();
        unawaited(_saveToStorage());
      }

      final alertTitle = payload['title'] as String? ??
          payload['alert'] as String? ??
          '🚨 CẢNH BÁO TAI NẠN TỪ SAMSUNG GALAXY WATCH 5';
      final alertBody = payload['alert'] as String? ??
          payload['message'] as String? ??
          'Phát hiện tín hiệu SOS/Tai nạn va chạm từ Galaxy Watch 5!';

      // Nhóm 34 Stealth Fix: DURESS_SOS từ Watch 5 tuyệt đối KHÔNG rung/mở dialog/hiện thông báo lộ liễu trên ĐT nạn nhân!
      if (action == WatchAction.duressSos) {
        return;
      }

      // Rung còi báo động khẩn cấp trên điện thoại
      HapticFeedback.heavyImpact();
      for (int i = 1; i <= 4; i++) {
        Future.delayed(Duration(milliseconds: i * 400), () => HapticFeedback.heavyImpact());
      }

      unawaited(_notifications.showAlert(
        id: 9089,
        title: alertTitle,
        body: alertBody,
      ));

      // Mở ngay Hộp thoại Cảnh báo Tai nạn & Rủi ro trên màn hình Smartphone
      final navContext = AppConstants.navigatorKey.currentContext;
      if (navContext != null && !WatchAccidentAlertDialog.isShowing) {
        unawaited(
          WatchAccidentAlertDialog.show(
            navContext,
            signalType: action,
            title: alertTitle,
            message: alertBody,
            payload: payload,
            initialSeconds: 30,
          ),
        );
      }
    };

    WatchSyncManager.instance.onOfflineEmergencyFallback = (action, payload) async {
      final currentUser = _user;
      final phones = (currentUser?.emergencyContacts ?? [])
          .map((e) => e.phone)
          .where((p) => p.isNotEmpty)
          .toList();
      final lat = currentUser?.lastKnownLocation?.lat ?? 0.0;
      final lng = currentUser?.lastKnownLocation?.lng ?? 0.0;
      final msg = OfflineSosService.instance.formatEmergencySms(
        victimName: currentUser?.name ?? 'SafeSolo User',
        lat: lat,
        lng: lng,
        heartRate: payload['heartRate'] as int?,
        spO2: payload['spO2'] as int?,
        batteryLevel: payload['battery'] as int?,
        reason: 'WATCH BT->$action (MAT INTERNET)',
      );
      await OfflineSosService.instance.dispatchToContacts(
        phoneNumbers: phones,
        message: msg,
        fallbackToComposer: action != 'DURESS_SOS',
      );
    };

    // Đồng bộ hủy báo động từ Đồng hồ sang Điện thoại
    WatchSyncManager.instance.onAlertCancelledReceived = () {
      debugPrint('[AppProvider] Watch alert cancelled received');
      final current = _user;
      if (current != null && current.currentStatus == 'ALERT_TRIGGERED') {
        _user = current.copyWith(currentStatus: 'SAFE');
        notifyListeners();
        unawaited(_saveToStorage());
      }
    };

    WatchSyncManager.instance.onJourneyCheckSafeReceived = (_) {
      JourneyAnomalyService.instance.confirmWellbeing(source: 'WATCH_5');
    };

    // Nhóm 34: Nhận Hoãn điểm danh (+30p), Báo An toàn Thiên tai & Thao tác Hiệp sĩ từ Watch 5
    WatchSyncManager.instance.onWatchSnoozeReceived = (minutes) async {
      if (WatchSyncManager.instance.isRunningOnWatch) return;
      try {
        await performSnooze(minutes: minutes);
      } catch (_) {}
    };

    WatchSyncManager.instance.onWatchDisasterSafeAckReceived = (ack) async {
      if (WatchSyncManager.instance.isRunningOnWatch) return;
      final status = ack['status']?.toString().toUpperCase() ?? 'SAFE';
      if (status == 'SAFE') {
        try {
          await checkIn(
            mood: Mood.calm,
            metadata: {
              'source': 'WATCH_DISASTER_SAFE',
              'disasterAlertId': ack['alertId']?.toString() ?? '',
            },
          );
        } catch (_) {}
      }
    };

    WatchSyncManager.instance.onWatchHeroActionReceived = (action, payload) async {
      if (WatchSyncManager.instance.isRunningOnWatch) return;
      final incId = payload['incidentId']?.toString() ?? '';
      final uid = _user?.id ?? '';
      if (incId.isEmpty || uid.isEmpty) return;
      try {
        if (action == WatchAction.heroAcceptIncident) {
          await _api.acceptRadarIncident(incId, token: _authToken, userId: uid);
        } else if (action == WatchAction.heroArrivedScene) {
          await _api.markArrivedAtScene(incId, token: _authToken, userId: uid);
        } else if (action == WatchAction.heroShieldCheckin) {
          await _api.heroSafetyCheckin(userId: uid, incidentId: incId, note: 'WATCH_5_HEROSHIELD');
        } else if (action == WatchAction.heroPanicSos) {
          await _api.triggerHeroPanic(userId: uid, incidentId: incId, reason: 'HERO_WRIST_PANIC_P0');
        }
      } catch (_) {}
    };

    // Đồng bộ xác nhận điều phối cứu hộ từ Web Admin TOC về Điện thoại & Đồng hồ
    WatchSyncManager.instance.onTocDispatchAckReceived = (payload) {
      final unit = payload['ambulanceUnit']?.toString() ?? 'Đội cứu hộ SafeSolo / 115';
      unawaited(_notifications.showAlert(
        id: 9095,
        title: '🚑 TRUNG TÂM TOC ĐÃ ĐIỀU PHỐI CỨU HỘ',
        body: 'Đơn vị $unit đang tiếp cận vị trí của bạn (đã đồng bộ lên Galaxy Watch 5).',
      ));
    };
  }

  Future<void> _handleWatchAlert(Map<String, dynamic> alert) async {
    final type = alert['type'] as String? ?? 'WATCH_ALERT';
    final message =
        alert['message'] as String? ?? 'Tín hiệu từ Samsung Galaxy Watch 5';

    final current = _user;
    if (current != null) {
      unawaited(
        _api.createInteraction(
          userId: current.id,
          type: type,
          source: 'SAMSUNG_GALAXY_WATCH_5',
          metadata: alert,
        ),
      );
    }

    if (type == 'WATCH_FALL_DETECTED' ||
        type == 'WATCH_ACCIDENT_CRASH' ||
        type == 'WATCH_FREE_FALL_IMPACT' ||
        type == 'WATCH_CARDIAC_DISTRESS' ||
        type == 'WATCH_EMERGENCY_SOS' ||
        type == 'WATCH_CRITICAL_SPO2') {
      if (current != null) {
        _user = current.copyWith(
          currentStatus: 'ALERT_TRIGGERED',
        );
        notifyListeners();
        unawaited(_saveToStorage());
      }

      unawaited(
        _notifications.showAlert(
          id: 9088,
          title: '🚨 CẢNH BÁO TỪ SAMSUNG GALAXY WATCH 5',
          body: message,
        ),
      );

      final navContext = AppConstants.navigatorKey.currentContext;
      if (navContext != null && !WatchAccidentAlertDialog.isShowing) {
        unawaited(
          WatchAccidentAlertDialog.show(
            navContext,
            signalType: type,
            title: '🚨 CẢNH BÁO TỪ SAMSUNG GALAXY WATCH 5',
            message: message,
            payload: alert,
            initialSeconds: 30,
          ),
        );
      }
    }
  }

  /// ============================================================================
  /// KHU VỰC GIẢ LẬP TRÌNH DIỄN HỘI ĐỒNG (DEFENSE DEMO SANDBOX INJECTION)
  /// Phục vụ: Kiểm thử tự động & Báo cáo Khóa luận tốt nghiệp KTPM
  /// ============================================================================
  void simulateDeadmanTimeout() {
    final current = _user;
    final overdueDeadline = DateTime.now().subtract(const Duration(minutes: 15));
    if (current == null) {
      _user = User(
        id: 'sandbox_user',
        name: 'Đoàn Minh Quân',
        email: 'quan@safesolo.app',
        phoneNumber: '0901234567',
        timerIntervalMinutes: 720,
        currentStatus: 'CHECKIN_OVERDUE',
        quietHoursStart: '22:00',
        quietHoursEnd: '07:00',
        falseAlertGraceMinutes: 15,
        lastCheckinTime: DateTime.now().subtract(const Duration(hours: 14)),
        nextDeadline: overdueDeadline,
      );
    } else {
      final pastCheckin = overdueDeadline.subtract(Duration(hours: current.graceHours));
      _user = current.copyWith(
        lastCheckinTime: pastCheckin,
        nextDeadline: overdueDeadline,
        currentStatus: 'CHECKIN_OVERDUE',
      );
    }
    notifyListeners();
    unawaited(_saveToStorage());
  }

  void simulateSafeReset() {
    final current = _user;
    final now = DateTime.now();
    if (current == null) {
      _user = User(
        id: 'sandbox_user',
        name: 'Đoàn Minh Quân',
        email: 'quan@safesolo.app',
        phoneNumber: '0901234567',
        timerIntervalMinutes: 720,
        currentStatus: 'SAFE',
        quietHoursStart: '22:00',
        quietHoursEnd: '07:00',
        falseAlertGraceMinutes: 15,
        lastCheckinTime: now,
        nextDeadline: now.add(const Duration(hours: 12)),
      );
    } else {
      _user = current.copyWith(
        lastCheckinTime: now,
        nextDeadline: now.add(Duration(hours: current.graceHours)),
        currentStatus: 'SAFE',
      );
    }
    _simulatedAdaptiveRiskLevel = null;
    WearOsService.instance.cancelEmergency();
    WearOsService.instance.resetVitals();
    notifyListeners();
    unawaited(_saveToStorage());
  }

  void simulateEmergencyStatus({String status = 'ALERT_TRIGGERED'}) {
    final current = _user;
    if (current == null) {
      _user = User(
        id: 'sandbox_user',
        name: 'Đoàn Minh Quân',
        email: 'quan@safesolo.app',
        phoneNumber: '0901234567',
        timerIntervalMinutes: 720,
        currentStatus: status,
        quietHoursStart: '22:00',
        quietHoursEnd: '07:00',
        falseAlertGraceMinutes: 15,
        lastCheckinTime: DateTime.now(),
        nextDeadline: DateTime.now().add(const Duration(hours: 12)),
      );
    } else {
      _user = current.copyWith(currentStatus: status);
    }
    notifyListeners();
    unawaited(_saveToStorage());
  }

  Future<RescueIncidentModel?> triggerEmergencyIncident({
    String incidentType = 'FALL_DETECTED_P1',
    String? details,
    int severity = 2,
    String severityLevel = 'P1_CRITICAL',
  }) async {
    final current = _user;
    if (current != null) {
      _user = current.copyWith(currentStatus: 'ALERT_TRIGGERED');
      notifyListeners();
      unawaited(_saveToStorage());
    }

    RescueIncidentModel? createdIncident;

    try {
      final position = await _locationService.getBestEffortLocation(
        fallbackLat: current?.lastKnownLocation?.lat,
        fallbackLng: current?.lastKnownLocation?.lng,
      );

      final batteryLvl = WearOsService.instance.battery;

      if (current != null) {
        // Nhóm 53 P0-1: Telemetry createInteraction chạy best-effort không chặn SOS broadcast!
        unawaited(
          _api
              .createInteraction(
                userId: current.id,
                type: 'EMERGENCY_SOS',
                source: 'INCIDENT_VERIFICATION_TIMEOUT',
                metadata: {
                  'incidentType': incidentType,
                  'details': details,
                  'lat': position.lat,
                  'lng': position.lng,
                  'severity': severity,
                  'severityLevel': severityLevel,
                  'batteryLevel': batteryLvl,
                  'triggeredAt': DateTime.now().toIso8601String(),
                },
              )
              .catchError((Object e) {
                debugPrint('[SOS] createInteraction skipped: $e');
              }),
        );

        final res = await _api.broadcastRadarSOS(
          incidentType: incidentType,
          lat: position.lat,
          lng: position.lng,
          userId: current.id,
          severity: severity,
          severityLevel: severityLevel,
          approxAddress: null,
          medicalNotes: details,
        );

        if (res['data'] is Map && res['data']['incident'] is Map) {
          createdIncident = RescueIncidentModel.fromJson(
            Map<String, dynamic>.from(res['data']['incident'] as Map),
          );
        } else if (res['incident'] is Map) {
          createdIncident = RescueIncidentModel.fromJson(
            Map<String, dynamic>.from(res['incident'] as Map),
          );
        }

        // Nhóm 66: Khởi tạo trạng thái HUD đa kênh & Người thân cho ca SOS mới
        _activeSosGuardianAckStatus = 'PENDING';
        _activeSosGuardianResponses = const [];
        _activeSosEscalationStep = 1;
        final rawOmni = (res['data'] is Map && res['data']['omnichannel'] is Map)
            ? res['data']['omnichannel'] as Map
            : (res['omnichannel'] is Map ? res['omnichannel'] as Map : null);
        if (rawOmni != null && rawOmni['channels'] is List) {
          _activeSosChannels = (rawOmni['channels'] as List)
              .whereType<Map>()
              .map((m) => Map<String, dynamic>.from(m))
              .toList();
        } else {
          _activeSosChannels = const [];
        }

        // Nhóm 66: Bật vòng lặp Hộp đen ghi liên tục trong suốt ca SOS (mỗi 45s, tối đa 10 chu kỳ)
        unawaited(
          BlackboxService.instance.startContinuousCaptureLoop(
            userId: current.id,
            incidentId: createdIncident?.id,
            triggerSource: incidentType,
            initialPosition: Position(
              latitude: position.lat,
              longitude: position.lng,
              timestamp: DateTime.now(),
              accuracy: 10,
              altitude: 0,
              heading: 0,
              speed: 0,
              speedAccuracy: 0,
              altitudeAccuracy: 0,
              headingAccuracy: 0,
            ),
            positionProvider: () {
              final loc = _user?.lastKnownLocation;
              if (loc == null) return null;
              return Position(
                latitude: loc.lat,
                longitude: loc.lng,
                timestamp: DateTime.now(),
                accuracy: 10,
                altitude: 0,
                heading: 0,
                speed: 0,
                speedAccuracy: 0,
                altitudeAccuracy: 0,
                headingAccuracy: 0,
              );
            },
          ),
        );
      }

      // If createdIncident is still null, construct a complete local model
      createdIncident ??= RescueIncidentModel(
        id: 'INC-${DateTime.now().millisecondsSinceEpoch}',
        victimId: current?.id ?? 'victim-local',
        victimName: current?.name ?? 'Bạn (Đang gặp nạn)',
        victimPhone: current?.phoneNumber,
        incidentType: incidentType,
        status: RescueIncidentStatus.dispatchingR1,
        severityLevel: severityLevel == 'P0_SILENT'
            ? RescueSeverityLevel.p0Silent
            : RescueSeverityLevel.p1Critical,
        exactLat: position.lat,
        exactLng: position.lng,
        fuzzedLat: position.lat,
        fuzzedLng: position.lng,
        batteryLevel: batteryLvl,
        medicalNotes: details,
        bloodType: _medical.bloodType.isNotEmpty ? _medical.bloodType : 'O+',
        allergies: _medical.allergies.isNotEmpty
            ? _medical.allergies.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList()
            : const [],
        chronicConditions: _medical.conditions.isNotEmpty
            ? _medical.conditions.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList()
            : const [],
        createdAt: DateTime.now(),
      );

      _activeRescueIncident = createdIncident;
      _liveHeroLat = null;
      _liveHeroLng = null;
      if (!createdIncident.id.startsWith('INC-') && !createdIncident.id.startsWith('OFFLINE-')) {
        ChatService.instance.joinIncidentRoom(createdIncident.id);
      }
      notifyListeners();
      return createdIncident;
    } catch (e) {
      debugPrint('[AppProvider] triggerEmergencyIncident error: $e');
      // Tối ưu hóa: Fallback sang SMS khẩn cấp ngoại tuyến khi không có internet / sai wifi
      try {
        final position = await _locationService.getBestEffortLocation(
          fallbackLat: current?.lastKnownLocation?.lat,
          fallbackLng: current?.lastKnownLocation?.lng,
        );
        final contacts = current?.emergencyContacts ?? [];
        final phoneToUse = contacts.isNotEmpty ? contacts.first.phone : '115';
        
        final msg = OfflineSosService.instance.formatEmergencySms(
          victimName: current?.name ?? 'Tôi',
          lat: position.lat,
          lng: position.lng,
          heartRate: PedometerService.instance.heartRate,
          spO2: PedometerService.instance.spO2,
          batteryLevel: PedometerService.instance.battery,
          reason: 'SOS $incidentType',
        );
        unawaited(OfflineSosService.instance.dispatchToContacts(
          phoneNumbers: contacts.map((c) => c.phone).toList(),
          message: msg,
          fallbackToComposer: true,
        ));

        // Create local emergency model so UI works offline
        createdIncident = RescueIncidentModel(
          id: 'OFFLINE-${DateTime.now().millisecondsSinceEpoch}',
          victimId: current?.id ?? 'victim-offline',
          victimName: current?.name ?? 'Tôi',
          victimPhone: current?.phoneNumber,
          incidentType: incidentType,
          status: RescueIncidentStatus.dispatchingR1,
          severityLevel: RescueSeverityLevel.p1Critical,
          exactLat: position.lat,
          exactLng: position.lng,
          fuzzedLat: position.lat,
          fuzzedLng: position.lng,
          batteryLevel: 85,
          medicalNotes: 'Chế độ ngoại tuyến (SMS fallback đã gửi)',
          createdAt: DateTime.now(),
        );
        _activeRescueIncident = createdIncident;
        notifyListeners();
        return createdIncident;
      } catch (smsError) {
        debugPrint('SMS Fallback failed: $smsError');
      }
      return null;
    }
  }

  /// Hủy báo động khẩn cấp an toàn với cơ chế bảo vệ PIN 2 lớp (Real PIN vs Duress PIN)
  /// Trả về true nếu giải trừ an toàn thật, trả về false nếu nhập Duress PIN (ngụy trang)
  Future<bool> resolveActiveRescueIncident({required String pin}) async {
    final duress = _security.duressPin.trim();
    final real = _security.realPin.trim();

    // 1. KỊCH BẢN MÃ PIN CƯỠNG BỨC (DURESS PIN): Bị kẻ xấu ép tắt
    final incidentId = _activeRescueIncident?.id;
    if (duress.isNotEmpty && pin.trim() == duress) {
      debugPrint('[AppProvider] DURESS PIN entered! Switching to SILENT SOS P0');
      // Gửi pin lên Backend để chuyển ngầm sự cố hiện tại sang P0_SILENT & rút Hiệp sĩ dân sự an toàn!
      if (incidentId != null &&
          _user != null &&
          !incidentId.startsWith('INC-') &&
          !incidentId.startsWith('OFFLINE-')) {
        try {
          await _api.resolveIncident(incidentId, _user!.id, pin: pin.trim());
        } catch (_) {
          await triggerSilentSos();
        }
      } else {
        await triggerSilentSos();
      }
      if (_activeRescueIncident != null) {
        _activeRescueIncident = _activeRescueIncident!.copyWith(
          severityLevel: RescueSeverityLevel.p0Silent,
          duressEscalated: true,
        );
        notifyListeners();
      }
      return false; // Trả về false để UI giả vờ hiện "Đã tắt báo động" lừa kẻ xấu
    }

    // 2. NẾU CÓ REAL PIN: Kiểm tra tính chính xác
    if (real.isNotEmpty && pin.trim() != real) {
      throw Exception('Mã PIN không đúng. Vui lòng nhập lại!');
    }

    // 3. XÁC NHẬN AN TOÀN THẬT: Giải trừ sự cố trên Backend & Local (gửi kèm pin để Backend xác thực bcrypt nếu có)
    if (incidentId != null && _user != null && !incidentId.startsWith('INC-') && !incidentId.startsWith('OFFLINE-')) {
      try {
        final res = await _api.resolveIncident(incidentId, _user!.id, pin: pin.trim());
        // Nếu server xác định là Duress PIN (trường hợp cấu hình từ máy khác) -> bật chế độ ngụy trang!
        final incMap = res['incident'] is Map ? res['incident'] as Map : res;
        if (incMap['deceptiveCancelSuccess'] == true) {
          return false;
        }
      } catch (err) {
        if (err.toString().contains('403') || err.toString().contains('PIN')) {
          rethrow;
        }
        debugPrint('[AppProvider] API resolve error: $err');
      }
    }

    _activeRescueIncident = null;
    _resetActiveSosLiveHud();
    if (_user != null) {
      _user = _user!.copyWith(currentStatus: 'SAFE');
      unawaited(_saveToStorage());
    }
    notifyListeners();
    return true;
  }

  /// Hủy sự cố do báo động giả (đồng bộ thật lên Backend để dừng điều phối & báo an toàn cho Người bảo hộ/Hiệp sĩ)
  Future<void> cancelEmergencyIncidentAsFalseAlarm({String notes = 'Người dùng xác nhận báo động nhầm'}) async {
    final active = _activeRescueIncident;
    final current = _user;
    unawaited(SurvivalSirenService.instance.stopAll());
    unawaited(NativeAlarmBridge.instance.setEmergencyLockScreenMode(false));

    if (active != null &&
        current != null &&
        !active.id.startsWith('INC-') &&
        !active.id.startsWith('OFFLINE-')) {
      ChatService.instance.leaveIncidentRoom(active.id);
      try {
        await _api.resolveIncident(
          active.id,
          current.id,
          isFalseAlarm: true,
          notes: notes,
        );
      } catch (err) {
        debugPrint('[AppProvider] cancelEmergencyIncidentAsFalseAlarm backend error: $err');
      }
    }

    _activeRescueIncident = null;
    _resetActiveSosLiveHud();
    _liveHeroLat = null;
    _liveHeroLng = null;
    if (_user != null) {
      _user = _user!.copyWith(currentStatus: 'SAFE');
      unawaited(_saveToStorage());
    }
    notifyListeners();
  }

  /// Đồng bộ chi tiết sự cố từ server
  Future<void> syncActiveIncidentFromBackend() async {
    final incidentId = _activeRescueIncident?.id;
    if (incidentId == null || _user == null || incidentId.startsWith('INC-') || incidentId.startsWith('OFFLINE-')) {
      return;
    }
    try {
      final res = await _api.getIncidentDetails(incidentId, _user!.id);
      if (res.isNotEmpty) {
        _activeRescueIncident = RescueIncidentModel.fromJson(res);
        if (res['omnichannelReport'] is List) {
          _activeSosChannels = (res['omnichannelReport'] as List)
              .whereType<Map>()
              .map((m) => Map<String, dynamic>.from(m))
              .toList();
        }
        if (res['guardianAckStatus'] is String) {
          _activeSosGuardianAckStatus = res['guardianAckStatus'].toString();
        }
        if (res['guardianEscalationStep'] is num) {
          _activeSosEscalationStep = (res['guardianEscalationStep'] as num).toInt();
        }
        if (res['guardianResponses'] is List) {
          _activeSosGuardianResponses = (res['guardianResponses'] as List)
              .whereType<Map>()
              .map((m) => Map<String, dynamic>.from(m))
              .toList();
        }
        notifyListeners();
      }
    } catch (err) {
      debugPrint('[AppProvider] syncActiveIncidentFromBackend error: $err');
    }
  }

  /// Cập nhật trạng thái sự cố cục bộ
  void updateActiveIncidentLocal({
    RescueIncidentStatus? status,
    String? assignedHeroName,
    String? assignedHeroPhone,
    double? heroDistance,
    int? heroEta,
  }) {
    if (_activeRescueIncident == null) return;
    _activeRescueIncident = _activeRescueIncident!.copyWith(
      status: status ?? _activeRescueIncident!.status,
      assignedVolunteerName: assignedHeroName ?? _activeRescueIncident!.assignedVolunteerName,
      assignedVolunteerPhone: assignedHeroPhone ?? _activeRescueIncident!.assignedVolunteerPhone,
      heroDistanceMeters: heroDistance ?? _activeRescueIncident!.heroDistanceMeters,
      heroEtaMinutes: heroEta ?? _activeRescueIncident!.heroEtaMinutes,
    );
    notifyListeners();
  }

  Future<void> triggerSilentSos() async {
    final current = _user;
    if (current == null) {
      return;
    }

    try {
      final position = await _locationService.getBestEffortLocation(
        fallbackLat: current.lastKnownLocation?.lat,
        fallbackLng: current.lastKnownLocation?.lng,
      );
      // 1. Gọi endpoint thật POST /api/emergencies/silent-sos (tạo sự cố bí mật P0 & báo Người bảo hộ kín)
      bool sentOnline = false;
      try {
        await _api.triggerSilentSos(current.id);
        sentOnline = true;
      } catch (apiErr) {
        debugPrint('[AppProvider] triggerSilentSos API failed -> offline silent SMS fallback: $apiErr');
      }
      // 2. Nếu không gửi được online, tự động gửi SMS bí mật trực tiếp không mở màn hình soạn tin
      if (!sentOnline && current.emergencyContacts.isNotEmpty) {
        final msg = OfflineSosService.instance.formatEmergencySms(
          victimName: current.name,
          lat: position.lat,
          lng: position.lng,
          heartRate: PedometerService.instance.heartRate,
          spO2: PedometerService.instance.spO2,
          batteryLevel: PedometerService.instance.battery,
          reason: 'DURESS PIN (Canh bao bi mat - KHONG goi lai gay lo)',
        );
        unawaited(
          OfflineSosService.instance.dispatchToContacts(
            phoneNumbers: current.emergencyContacts.map((e) => e.phone).toList(),
            message: msg,
            fallbackToComposer: false,
          ),
        );
      }
      // 3. Lưu vết lịch sử tương tác phụ trợ (không chặn luồng)
      unawaited(
        _api.createInteraction(
          userId: current.id,
          type: 'SILENT_DURESS',
          source: 'STEALTH_PIN',
          metadata: {
            'lat': position.lat,
            'lng': position.lng,
            'sentOnline': sentOnline,
            'triggeredAt': DateTime.now().toIso8601String(),
          },
        ).catchError((_) => <String, dynamic>{}),
      );
      _updateChatPreview(
        'emergency',
        'Đã gửi SOS im lặng từ chế độ ẩn danh',
      );
      _chatThreads = _chatThreads
          .map(
            (thread) => thread.id == 'emergency'
                ? thread.copyWith(
                    updatedAt: DateTime.now(),
                    unread: thread.unread + 1,
                    messages: [
                      ...thread.messages,
                      ChatMessage(
                        id: 'system-${DateTime.now().microsecondsSinceEpoch}',
                        sender: 'Hệ thống',
                        content:
                            'Đã ghi nhận mã duress và gửi SOS im lặng cùng vị trí hiện tại.',
                        createdAt: DateTime.now(),
                        isSystem: true,
                      ),
                    ],
                  )
                : thread,
          )
          .toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      await _saveToStorage();
      notifyListeners();

      // Hộp đen Bằng chứng Đám mây: Tự động ghi nhận bằng chứng ngầm
      unawaited(
        BlackboxService.instance.captureAndUploadEvidence(
          userId: current.id,
          triggerSource: 'DURESS_PIN',
          position: Position(
            latitude: position.lat,
            longitude: position.lng,
            timestamp: DateTime.now(),
            accuracy: 10,
            altitude: 0,
            heading: 0,
            speed: 0,
            speedAccuracy: 0,
            altitudeAccuracy: 0,
            headingAccuracy: 0,
          ),
        ),
      );
    } catch (_) {
      // Offline Fallback for Silent SOS
      try {
        final position = await _locationService.getBestEffortLocation(
          fallbackLat: current.lastKnownLocation?.lat,
          fallbackLng: current.lastKnownLocation?.lng,
        );
        final contacts = current.emergencyContacts;
        if (contacts.isNotEmpty) {
          final msg = OfflineSosService.instance.formatEmergencySms(
            victimName: current.name.isNotEmpty ? current.name : 'Tôi',
            lat: position.lat,
            lng: position.lng,
            heartRate: PedometerService.instance.heartRate,
            spO2: PedometerService.instance.spO2,
            reason: 'SILENT SOS DURESS PIN',
          );
          unawaited(OfflineSosService.instance.sendDirectSms(
            phoneNumber: contacts.first.phone,
            message: msg,
            fallbackToComposer: false,
          ));
        }
      } catch (smsError) {
        // completely silent
      }
    }
  }

  bool _hasEscalatedJourneyOverdue = false;
  bool get hasEscalatedJourneyOverdue => _hasEscalatedJourneyOverdue;

  /// Tự động kích hoạt SOS và gửi định vị cho người thân khi quá hạn lộ trình mà không nhấn "Đã về nhà an toàn"
  Future<void> escalateOverdueJourney() async {
    final journey = _activeJourney;
    if (journey == null || !journey.isInTransit || _hasEscalatedJourneyOverdue) return;
    _hasEscalatedJourneyOverdue = true;

    _activeJourney = journey.copyWith(status: 'OVERDUE_ALARM');
    final current = _user;
    if (current != null) {
      _user = current.copyWith(currentStatus: 'ALERT_TRIGGERED');
      unawaited(_saveToStorage());
    }
    notifyListeners();

    try {
      final lat = journey.currentLat ?? current?.lastKnownLocation?.lat;
      final lng = journey.currentLng ?? current?.lastKnownLocation?.lng;

      if (current != null) {
        await _api.createInteraction(
          userId: current.id,
          type: 'JOURNEY_OVERDUE_SOS',
          source: 'JOURNEY_GUARD',
          metadata: {
            'journeyId': journey.id,
            'destination': journey.destinationLabel,
            'lat': lat,
            'lng': lng,
            'triggeredAt': DateTime.now().toIso8601String(),
          },
        );
      }
    } catch (e) {
      debugPrint('[AppProvider] Error recording SOS for overdue journey: $e');
    }

    HapticFeedback.heavyImpact();
    unawaited(_notifications.showAlert(
      id: 9993,
      title: '🚨 BÁO ĐỘNG: LỘ TRÌNH QUÁ HẠN!',
      body: 'Bạn chưa nhấn "Đã về nhà an toàn". Hệ thống đã tự động phát tín hiệu SOS và định vị cho người thân!',
    ));
  }

  bool _journeyAnomalyWired = false;

  void _ensureJourneyAnomalyWired() {
    if (_journeyAnomalyWired) return;
    _journeyAnomalyWired = true;
    final detector = JourneyAnomalyService.instance;
    detector.onTriggerWatchPrompt = ({
      required String journeyId,
      required JourneyAnomalyKind kind,
      required String reason,
      required double deviationMeters,
      required int stationarySeconds,
    }) {
      WatchSyncManager.instance.sendRouteDeviationCheck(
        journeyId: journeyId,
        reason: reason,
        anomalyType: kind == JourneyAnomalyKind.routeDeviation
            ? 'ROUTE_DEVIATION'
            : 'STATIONARY_ALERT',
        deviationMeters: deviationMeters,
        stationarySeconds: stationarySeconds,
      );
      unawaited(_notifications.showAlert(
        id: 9994,
        title: '⌚ Bạn ổn chứ? (Hành trình Đêm)',
        body: '$reason — Vui lòng xác nhận "Tôi ổn" trên Watch 5 trong 30 giây.',
      ));
      notifyListeners();
    };

    detector.onConfirmedSafe = (journeyId, source) {
      final uid = _user?.id;
      if (uid != null) {
        unawaited(_api
            .ackJourneyAnomaly(
              journeyId: journeyId,
              userId: uid,
              action: 'CONFIRM_SAFE',
              reason: 'Confirmed via $source',
            )
            .catchError((_) => <String, dynamic>{}));
      }
      notifyListeners();
    };

    detector.onEscalateTimeout = ({
      required String journeyId,
      required JourneyAnomalyKind kind,
      required String reason,
      required double deviationMeters,
      required int stationarySeconds,
    }) async {
      final current = _user;
      if (current != null) {
        _user = current.copyWith(currentStatus: 'ALERT_TRIGGERED');
        notifyListeners();
        unawaited(_saveToStorage());
        unawaited(_api
            .ackJourneyAnomaly(
              journeyId: journeyId,
              userId: current.id,
              action: 'ESCALATE_SOS',
              reason: reason,
            )
            .catchError((_) => <String, dynamic>{}));
        final lat = _activeJourney?.currentLat ?? current.lastKnownLocation?.lat ?? 0.0;
        final lng = _activeJourney?.currentLng ?? current.lastKnownLocation?.lng ?? 0.0;
        if (current.emergencyContacts.isNotEmpty) {
          unawaited(OfflineSosService.instance.dispatchToContacts(
            phoneNumbers: current.emergencyContacts.map((e) => e.phone).toList(),
            message: OfflineSosService.instance.formatEmergencySms(
              victimName: current.name,
              lat: lat,
              lng: lng,
              heartRate: PedometerService.instance.heartRate,
              spO2: PedometerService.instance.spO2,
              reason: 'HANH TRINH DEM ($reason)',
            ),
            fallbackToComposer: false,
          ));
        }
      }
      unawaited(_notifications.showAlert(
        id: 9995,
        title: '🚨 BÁO ĐỘNG HÀNH TRÌNH: KHÔNG PHẢN HỒI WATCH 5',
        body: '$reason — Quá 30s chưa xác nhận an toàn. Đã phát SOS tới người thân & TOC!',
      ));
    };
  }

  void confirmJourneyAnomalySafe() {
    JourneyAnomalyService.instance.confirmWellbeing(source: 'PHONE_APP');
    WatchSyncManager.instance.emitJourneyCheckSafe(
      journeyId: _activeJourney?.id,
      userId: _user?.id,
    );
    notifyListeners();
  }

  Future<LiveJourneyModel?> startLiveJourney({
    required String destination,
    required int durationMinutes,
    double? destinationLat,
    double? destinationLng,
    String? travelMode,
    Map<String, dynamic>? rideInfo,
  }) async {
    _ensureJourneyAnomalyWired();
    _hasEscalatedJourneyOverdue = false;
    final current = _user;
    final now = DateTime.now();
    final expectedArrival = now.add(Duration(minutes: durationMinutes));
    final loc = current?.lastKnownLocation;

    try {
      if (current != null) {
        final journey = await _api.startJourney(
          userId: current.id,
          destinationLabel: destination,
          durationMinutes: durationMinutes,
          destinationLat: destinationLat,
          destinationLng: destinationLng,
          startLat: loc?.lat,
          startLng: loc?.lng,
          travelMode: travelMode,
          rideInfo: rideInfo,
        );
        _activeJourney = journey;
      } else {
        _activeJourney = LiveJourneyModel(
          id: 'local_journey_${now.millisecondsSinceEpoch}',
          destinationLabel: destination,
          durationMinutes: durationMinutes,
          startedAt: now,
          expectedArrivalAt: expectedArrival,
          status: 'IN_TRANSIT',
          shareToken: 'demo_${now.millisecondsSinceEpoch}',
          currentLat: loc?.lat,
          currentLng: loc?.lng,
          travelMode: travelMode,
          rideInfo: rideInfo,
        );
      }
    } catch (_) {
      // Fallback offline
      _activeJourney = LiveJourneyModel(
        id: 'local_journey_${now.millisecondsSinceEpoch}',
        destinationLabel: destination,
        durationMinutes: durationMinutes,
        startedAt: now,
        expectedArrivalAt: expectedArrival,
        status: 'IN_TRANSIT',
        shareToken: 'local_${now.millisecondsSinceEpoch}',
        currentLat: loc?.lat,
        currentLng: loc?.lng,
        travelMode: travelMode,
        rideInfo: rideInfo,
      );
    }
    await _saveToStorage();
    if (_activeJourney != null) {
      JourneyAnomalyService.instance.startMonitoring(
        journeyId: _activeJourney!.id,
        startLat: loc?.lat ?? 0.0,
        startLng: loc?.lng ?? 0.0,
        destLat: destinationLat,
        destLng: destinationLng,
      );
    }
    notifyListeners();
    return _activeJourney;
  }

  Future<void> finishLiveJourney() async {
    final journey = _activeJourney;
    if (journey == null) return;
    JourneyAnomalyService.instance.stopMonitoring();

    final current = _user;
    try {
      if (current != null) {
        await _api.finishJourney(journeyId: journey.id, userId: current.id);
      }
    } catch (_) {}

    _activeJourney = journey.copyWith(status: 'ARRIVED_SAFE');
    await _saveToStorage();
    notifyListeners();
  }

  Future<void> extendLiveJourney({int minutes = 10}) async {
    final journey = _activeJourney;
    if (journey == null) return;
    _hasEscalatedJourneyOverdue = false;

    final current = _user;
    try {
      if (current != null) {
        final updated = await _api.extendJourney(
          journeyId: journey.id,
          userId: current.id,
          minutes: minutes,
        );
        _activeJourney = updated;
      } else {
        final base = journey.expectedArrivalAt.isAfter(DateTime.now())
            ? journey.expectedArrivalAt
            : DateTime.now();
        _activeJourney = journey.copyWith(
          expectedArrivalAt: base.add(Duration(minutes: minutes)),
          status: 'IN_TRANSIT',
        );
      }
    } catch (_) {
      final base = journey.expectedArrivalAt.isAfter(DateTime.now())
          ? journey.expectedArrivalAt
          : DateTime.now();
      _activeJourney = journey.copyWith(
        expectedArrivalAt: base.add(Duration(minutes: minutes)),
        status: 'IN_TRANSIT',
      );
    }
    await _saveToStorage();
    notifyListeners();
  }

  Future<void> cancelLiveJourney() async {
    final journey = _activeJourney;
    if (journey == null) return;
    JourneyAnomalyService.instance.stopMonitoring();

    final current = _user;
    try {
      if (current != null) {
        await _api.cancelJourney(journeyId: journey.id, userId: current.id);
      }
    } catch (_) {}

    _activeJourney = null;
    await _saveToStorage();
    notifyListeners();
  }

  Future<void> pingLiveJourney(double lat, double lng) async {
    final journey = _activeJourney;
    if (journey == null || !journey.isInTransit) return;

    final current = _user;
    final now = DateTime.now();
    final isOverdue = now.isAfter(journey.expectedArrivalAt);

    try {
      if (current != null) {
        final updated = await _api.pingJourney(
          journeyId: journey.id,
          userId: current.id,
          lat: lat,
          lng: lng,
        );
        _activeJourney = updated;
      } else {
        _activeJourney = journey.copyWith(
          currentLat: lat,
          currentLng: lng,
          status: isOverdue ? 'OVERDUE_ALARM' : 'IN_TRANSIT',
        );
      }
    } catch (_) {
      _activeJourney = journey.copyWith(
        currentLat: lat,
        currentLng: lng,
        status: isOverdue ? 'OVERDUE_ALARM' : 'IN_TRANSIT',
      );
    }
    _ensureJourneyAnomalyWired();
    JourneyAnomalyService.instance.ingestPosition(lat: lat, lng: lng);
    notifyListeners();
  }

  Future<void> createCirclePost({
    required String message,
    required Mood mood,
    required CircleScope scope,
  }) async {
    _mood = mood;
    _prependOwnPost(
      message: message,
      moodLabel: _labelForMood(mood),
      scope: scope,
    );
    final current = _user;
    if (current != null) {
      await _api.createInteraction(
        userId: current.id,
        type: 'STATUS_POSTED',
        source: scope == CircleScope.family ? 'FAMILY_CIRCLE' : 'COMMUNITY_CIRCLE',
        metadata: {'message': message, 'mood': mood.name},
      );
      _interactionEvents = await _api.listInteractions(current.id);
    }
    _updateChatPreview(
      scope == CircleScope.family ? 'family' : 'community',
      message,
    );
    await _saveToStorage();
    notifyListeners();
  }

  Future<void> toggleCircleCheer(String postId) async {
    final post = _circlePosts.where((item) => item.id == postId).firstOrNull;
    if (post == null) {
      return;
    }

    final nextCheered = !post.cheeredByMe;
    _circlePosts = _circlePosts
        .map(
          (item) => item.id == postId
              ? item.copyWith(
                  cheeredByMe: nextCheered,
                  cheers: nextCheered ? item.cheers + 1 : (item.cheers > 0 ? item.cheers - 1 : 0),
                )
              : item,
        )
        .toList();

    _updateChatPreview(
      post.scope == CircleScope.family ? 'family' : 'community',
      nextCheered
          ? '${_user?.name ?? 'Bạn'} vừa gửi động viên cho ${post.author}'
          : '${_user?.name ?? 'Bạn'} đã bỏ gửi động viên',
    );
    await _saveToStorage();
    notifyListeners();
  }

  Future<void> replyToCirclePost(String postId, String text) async {
    final message = text.trim();
    if (message.isEmpty) {
      return;
    }

    final author = _user?.name ?? 'Bạn';
    final reply = CircleReply(
      id: 'reply-${DateTime.now().microsecondsSinceEpoch}',
      author: author,
      message: message,
      createdAt: DateTime.now(),
      mine: true,
    );

    CirclePost? updatedPost;
    _circlePosts = _circlePosts
        .map((item) {
          if (item.id != postId) {
            return item;
          }
          updatedPost = item.copyWith(
            replyItems: [...item.replyItems, reply],
          );
          return updatedPost!;
        })
        .toList();

    if (updatedPost != null) {
      _updateChatPreview(
        updatedPost!.scope == CircleScope.family ? 'family' : 'community',
        '$author: $message',
      );
    }

    await _saveToStorage();
    notifyListeners();
  }

  Future<void> toggleNightShield() async {
    _isNightShieldActive = !_isNightShieldActive;
    if (_isNightShieldActive) {
      _nightShieldActivatedAt = DateTime.now();
      _isMorningCheckinDone = false;
      await createCirclePost(
        message: 'Đã kích hoạt Khiên Đêm an toàn. Thiết bị chuyển sang chế độ bảo vệ và giám sát giấc ngủ thụ động 🌙.',
        mood: Mood.calm,
        scope: CircleScope.family,
      );
    } else {
      _nightShieldActivatedAt = null;
    }
    await _saveToStorage();
    notifyListeners();
  }

  Future<void> setNightShieldEnabled(bool enabled) async {
    if (_isNightShieldActive == enabled) return;
    await toggleNightShield();
  }

  Future<void> checkinMorningSunlight() async {
    _isMorningCheckinDone = true;
    _isNightShieldActive = false;
    _nightShieldActivatedAt = null;
    await createCirclePost(
      message: 'Chào buổi sáng! Tôi đã thức dậy bình an và sẵn sàng cho ngày mới ☀️.',
      mood: Mood.happy,
      scope: CircleScope.family,
    );
    await _saveToStorage();
    notifyListeners();
  }

  Future<void> sendNudgePing(String memberId) async {
    final member = orbitMembers.where((m) => m.id == memberId).firstOrNull;
    if (member == null) return;
    _updateChatPreview('family', '${_user?.name ?? 'Bạn'} đã gõ cửa hỏi thăm ${member.name}');
    notifyListeners();
  }

  Future<void> publishDailySafetyCapsule() async {
    final current = dailySafetyCapsule;
    if (current == null) return;
    _dailySafetyCapsule = current.copyWith(isSentToCircle: true);
    await createCirclePost(
      message: '📋 Bưu thiếp Bình An 24h: ${_dailySafetyCapsule!.summaryMessageVi}',
      mood: Mood.calm,
      scope: CircleScope.family,
    );
    notifyListeners();
  }

  Future<void> sendQuickMessage(String threadId, String text) async {
    final message = text.trim();
    if (message.isEmpty) {
      return;
    }
    if (!_chatThreads.any((thread) => thread.id == threadId)) {
      return;
    }

    final sender = _user?.name ?? 'Bạn';
    final now = DateTime.now();
    final outgoing = ChatMessage(
      id: 'msg-${now.microsecondsSinceEpoch}',
      sender: sender,
      content: message,
      createdAt: now,
      mine: true,
    );

    _chatThreads = _chatThreads
        .map((thread) => thread.id == threadId
            ? thread.copyWith(
                preview: message,
                updatedAt: now,
                unread: 0,
                messages: [...thread.messages, outgoing],
              )
            : thread)
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

    notifyListeners();
    await _saveToStorage();

    if (_authToken != null) {
      ChatService.instance.sendMessageSocket(threadId, 'TEXT', message);
    }
  }

  void _onRadarEventReceived(String eventName, Map<String, dynamic> data) {
    debugPrint('[AppProvider] Real-time Radar Event: $eventName -> $data');
    final myId = _user?.id ?? '';

    if (eventName == 'GUARDIAN_SOS_ALERT') {
      final victimId = '${data['victimId'] ?? ''}';
      if (victimId.isNotEmpty && victimId == myId) return; // Không bao giờ tự báo động chính mình
      _activeIncomingGuardianSos = Map<String, dynamic>.from(data);
      _lastCancelledGuardianSos = null;
      final victimName = '${data['victimName'] ?? 'Người thân SafeSolo'}';
      final incidentType = '${data['incidentType'] ?? 'SOS'}';
      unawaited(
        NativeAlarmBridge.instance.showEmergencyFullScreenNotification(
          title: '🚨 KHẨN CẤP SOS: $victimName',
          body: 'Người thân của bạn vừa phát tín hiệu $incidentType! Chạm để xem GPS & hỗ trợ ngay.',
          action: 'GUARDIAN_SOS_ALERT',
          payload: data,
        ),
      );
      final nav = AppConstants.navigatorKey.currentState;
      if (nav != null && !WatchSyncManager.kIsTesting) {
        nav.push(
          MaterialPageRoute<void>(
            builder: (_) => GuardianIncomingSosPage(alertPayload: Map<String, dynamic>.from(data)),
          ),
        );
      }
      notifyListeners();
      return;
    }

    if (eventName == 'GUARDIAN_WELFARE_CHECK') {
      final targetUserId = '${data['targetUserId'] ?? ''}';
      if (targetUserId.isNotEmpty && targetUserId == myId) return;
      final normalized = Map<String, dynamic>.from(data);
      final targetName = '${data['targetName'] ?? data['fullName'] ?? 'Người thân'}';
      final targetPhone = '${data['targetPhone'] ?? data['phoneNumber'] ?? ''}';
      normalized['targetName'] = targetName;
      normalized['targetPhone'] = targetPhone;
      _pendingWelfareCheck = normalized;
      final overdueMin = data['overdueMinutes'] ?? 0;
      unawaited(
        _notifications.showNotification(
          title: '💛 Hỏi thăm người thân: $targetName',
          body: '$targetName đã quá hạn điểm danh $overdueMin phút. Hãy gọi hỏi thăm trước khi hệ thống mở SOS.',
        ),
      );
      notifyListeners();
      return;
    }

    if (eventName == 'GUARDIAN_WELFARE_RESOLVED') {
      final targetUserId = '${data['targetUserId'] ?? ''}';
      if ('${_pendingWelfareCheck?['targetUserId'] ?? ''}' == targetUserId) {
        _pendingWelfareCheck = null;
      }
      final targetName = '${data['targetName'] ?? 'Người thân'}';
      final confirmedBy = '${data['confirmedBy'] ?? 'Người thân'}';
      unawaited(
        _notifications.showNotification(
          title: '✅ $targetName đã an toàn',
          body: '$confirmedBy đã xác nhận tình trạng an toàn cho $targetName.',
        ),
      );
      notifyListeners();
      return;
    }

    if (eventName == 'GUARDIAN_SOS_CANCELLED') {
      _lastCancelledGuardianSos = Map<String, dynamic>.from(data);
      unawaited(SurvivalSirenService.instance.stopSiren());
      final victimName = '${data['victimName'] ?? 'Người thân'}';
      final isFalse = data['isFalseAlarm'] == true;
      unawaited(
        _notifications.showNotification(
          title: isFalse ? '✅ Đã hủy báo động nhầm' : '✅ Sự cố đã kết thúc an toàn',
          body: '$victimName xác nhận hiện hoàn toàn an toàn.',
        ),
      );
      notifyListeners();
      return;
    }

    if (eventName == 'PROXIMITY_BEACON_TRIGGERED') {
      final targetVictim = '${data['victimId'] ?? ''}';
      if (targetVictim.isEmpty || targetVictim == myId) {
        unawaited(SurvivalSirenService.instance.startSiren());
        SurvivalSirenService.instance.startStrobe();
      }
      notifyListeners();
      return;
    }

    if (eventName == 'HERO_ACCEPTED' || eventName == 'BUDDY_PAIRED') {
      final incId = '${data['incidentId'] ?? ''}';
      final volunteer = data['volunteer'] is Map
          ? Map<String, dynamic>.from(data['volunteer'] as Map)
          : const <String, dynamic>{};
      final heroCardMap = data['heroCard'] is Map
          ? Map<String, dynamic>.from(data['heroCard'] as Map)
          : null;
      final heroName = '${heroCardMap?['fullName'] ?? volunteer['fullName'] ?? volunteer['name'] ?? 'Hiệp sĩ SafeSolo'}';
      final heroPhone = '${heroCardMap?['phoneNumber'] ?? volunteer['phoneNumber'] ?? volunteer['phone'] ?? ''}';
      final handshakeCode = data['handshakeCode']?.toString();
      if (incId.isNotEmpty) {
        _mergeGuardianLiveRescue(incId, {
          'status': eventName == 'BUDDY_PAIRED' ? 'BUDDY_PAIRED' : 'HERO_ACCEPTED',
          'heroName': heroName,
          if (heroPhone.isNotEmpty) 'heroPhone': heroPhone,
          'heroTier': '${heroCardMap?['heroTier'] ?? volunteer['heroTier'] ?? ''}',
          'etaMinutes': heroCardMap?['etaMinutes'] ?? data['etaMinutes'],
          'distanceMeters': heroCardMap?['distanceMeters'] ?? data['distanceMeters'],
        });
      }
      if (_activeRescueIncident != null &&
          (incId.isEmpty || _activeRescueIncident!.id == incId)) {
        final existingTeam = List<RescueTeamHeroCard>.from(_activeRescueIncident!.teamResponders);
        if (heroCardMap != null) {
          final parsedCard = RescueTeamHeroCard.fromJson(heroCardMap);
          existingTeam.removeWhere((h) => h.id == parsedCard.id);
          existingTeam.add(parsedCard);
        }
        _activeRescueIncident = _activeRescueIncident!.copyWith(
          status: RescueIncidentStatus.accepted,
          assignedVolunteerName: eventName == 'HERO_ACCEPTED'
              ? heroName
              : (_activeRescueIncident!.assignedVolunteerName ?? heroName),
          assignedVolunteerPhone: heroPhone.isNotEmpty
              ? heroPhone
              : _activeRescueIncident!.assignedVolunteerPhone,
          handshakeCode: handshakeCode ?? _activeRescueIncident!.handshakeCode,
          teamResponders: existingTeam,
        );
        unawaited(syncActiveIncidentFromBackend());
      }
      unawaited(
        _notifications.showNotification(
          title: eventName == 'BUDDY_PAIRED'
              ? '🦸‍♂️🦸‍♀️ Hiệp sĩ 2 (AED/Hỗ trợ) đã tham gia!'
              : '🦸 Hiệp sĩ đã nhận ca cứu hộ!',
          body: '$heroName đang di chuyển tới vị trí của bạn.',
        ),
      );
      unawaited(refreshDisasterAlerts());
      notifyListeners();
      return;
    }

    if (eventName == 'HANDSHAKE_VERIFIED') {
      final incId = '${data['incidentId'] ?? ''}';
      if (incId.isNotEmpty) {
        _mergeGuardianLiveRescue(incId, {
          'status': 'HANDSHAKE_VERIFIED',
          'handshakeVerified': true,
        });
      }
      if (_activeRescueIncident != null &&
          (incId.isEmpty || _activeRescueIncident!.id == incId)) {
        _activeRescueIncident = _activeRescueIncident!.copyWith(
          handshakeVerified: true,
          status: RescueIncidentStatus.onScene,
        );
      }
      notifyListeners();
      return;
    }

    if (eventName == 'SCENE_HAZARD_ALERT' || eventName == 'SCENE_SAFETY_UPDATED') {
      final incId = '${data['incidentId'] ?? ''}';
      final ssRaw = data['sceneSafety'] is Map
          ? Map<String, dynamic>.from(data['sceneSafety'] as Map)
          : null;
      if (incId.isNotEmpty && ssRaw != null) {
        _mergeGuardianLiveRescue(incId, {
          'status': ssRaw['isSafeToEnter'] == false ? 'SCENE_HAZARD_HOLD' : 'SCENE_SAFE',
          'sceneHazard': ssRaw['isSafeToEnter'] == false,
          'hazardFlags': ssRaw['hazardFlags'],
        });
      }
      if (_activeRescueIncident != null &&
          (incId.isEmpty || _activeRescueIncident!.id == incId)) {
        final ss = data['sceneSafety'] is Map
            ? Map<String, dynamic>.from(data['sceneSafety'] as Map)
            : _activeRescueIncident!.sceneSafety;
        final isUnsafe = ss != null && ss['isSafeToEnter'] == false;
        _activeRescueIncident = _activeRescueIncident!.copyWith(
          status: isUnsafe ? RescueIncidentStatus.sceneHazardHold : _activeRescueIncident!.status,
          sceneSafety: ss,
        );
      }
      notifyListeners();
      return;
    }

    if (eventName == 'INCIDENT_ESCALATED_115') {
      final incId = '${data['incidentId'] ?? ''}';
      if (_activeRescueIncident != null &&
          (incId.isEmpty || _activeRescueIncident!.id == incId)) {
        _activeRescueIncident = _activeRescueIncident!.copyWith(
          status: RescueIncidentStatus.escalated115,
        );
      }
      notifyListeners();
      return;
    }

    if (eventName == 'INCIDENT_HANDED_OVER') {
      final incId = '${data['incidentId'] ?? ''}';
      if (incId.isNotEmpty) {
        _mergeGuardianLiveRescue(incId, {
          'status': 'HANDED_OVER_115',
          'handedOver115': true,
          'handoffRecord': data['handoffRecord'],
        });
      }
      if (_activeRescueIncident != null &&
          (incId.isEmpty || _activeRescueIncident!.id == incId)) {
        _activeRescueIncident = _activeRescueIncident!.copyWith(
          status: RescueIncidentStatus.handedOver115,
          handoffRecord: data['handoffRecord'] is Map
              ? Map<String, dynamic>.from(data['handoffRecord'] as Map)
              : null,
        );
        if (_user != null) {
          _user = _user!.copyWith(currentStatus: 'SAFE');
        }
      }
      unawaited(SurvivalSirenService.instance.stopAll());
      _resetActiveSosLiveHud();
      notifyListeners();
      return;
    }

    if (eventName == 'OMNICHANNEL_DISPATCH_UPDATE') {
      final incId = '${data['incidentId'] ?? ''}';
      if (data['channels'] is List &&
          (_activeRescueIncident == null ||
              incId.isEmpty ||
              _activeRescueIncident!.id == incId)) {
        _activeSosChannels = (data['channels'] as List)
            .whereType<Map>()
            .map((m) => Map<String, dynamic>.from(m))
            .toList();
        notifyListeners();
      }
      return;
    }

    if (eventName == 'GUARDIAN_ACK_UPDATE' || eventName == 'sos:guardian_ack') {
      final incId = '${data['incidentId'] ?? ''}';
      if (_activeRescueIncident == null ||
          incId.isEmpty ||
          _activeRescueIncident!.id == incId) {
        final nextAck = '${data['guardianAckStatus'] ?? _activeSosGuardianAckStatus}';
        _activeSosGuardianAckStatus = nextAck;
        if (data['guardianEscalationStep'] is num) {
          _activeSosEscalationStep = (data['guardianEscalationStep'] as num).toInt();
        }
        if (data['guardianResponses'] is List) {
          _activeSosGuardianResponses = (data['guardianResponses'] as List)
              .whereType<Map>()
              .map((m) => Map<String, dynamic>.from(m))
              .toList();
        }
        final label = (data['guardianAckLabel'] ?? '').toString().trim();
        if (label.isNotEmpty) {
          unawaited(
            _notifications.showNotification(
              title: '✓ Người thân đã phản hồi SOS',
              body: label,
            ),
          );
        }
        notifyListeners();
      }
      return;
    }

    if (eventName == 'GUARDIAN_SOS_ESCALATION') {
      final incId = '${data['incidentId'] ?? ''}';
      final step = (data['guardianEscalationStep'] as num?)?.toInt() ?? 2;
      final victimId = '${data['victimId'] ?? ''}';
      final isSelfVictim = _user != null && victimId.isNotEmpty && _user!.id == victimId;
      if (_activeRescueIncident != null &&
          (incId.isEmpty || _activeRescueIncident!.id == incId)) {
        _activeSosEscalationStep = step;
        notifyListeners();
      }
      if (!isSelfVictim) {
        final victimName = (data['victimName'] ?? 'Người thân SafeSolo').toString();
        unawaited(
          NativeAlarmBridge.instance.showEmergencyFullScreenNotification(
            title: '🚨 NHẮC LẶP BƯỚC $step/3: $victimName CẦN CỨU GẤP!',
            body: (data['message'] ?? 'Chưa có người thân xác nhận SOS — Mở ngay để hỗ trợ!').toString(),
            action: 'GUARDIAN_SOS_ALERT',
            payload: Map<String, dynamic>.from(data),
          ),
        );
      }
      return;
    }

    if (eventName == 'DISASTER_ALERT_CREATED' || eventName == 'DISASTER_ALERT_RESOLVED') {
      unawaited(refreshDisasterAlerts());
      return;
    }

    if (eventName == 'hazard:created' ||
        eventName == 'hazard:updated' ||
        eventName == 'hazard:resolved') {
      handleIncomingHazardEvent(eventName, data);
      return;
    }

    if (eventName == 'HERO_REASSIGNED') {
      final incId = '${data['incidentId'] ?? ''}';
      if (_activeRescueIncident != null &&
          (incId.isEmpty || _activeRescueIncident!.id == incId)) {
        unawaited(syncActiveIncidentFromBackend());
      }
      _heroDispatchController.add({'_event': 'HERO_REASSIGNED', ...data});
      notifyListeners();
      return;
    }

    if (eventName == 'HERO_LOCATION_UPDATE') {
      final incId = '${data['incidentId'] ?? ''}';
      final hLat = (data['lat'] as num?)?.toDouble();
      final hLng = (data['lng'] as num?)?.toDouble();
      final distM = (data['distanceRemainingMeters'] as num?)?.toDouble();
      final speedKmh = (data['speedKmh'] as num?)?.toDouble() ?? 20.0;
      if (incId.isNotEmpty) {
        final etaMinCalc = distM != null
            ? math.max(1, ((distM / 1000.0) / math.max(speedKmh, 12.0) * 60.0).ceil())
            : null;
        _mergeGuardianLiveRescue(incId, {
          'status': '${data['status'] ?? 'EN_ROUTE'}',
          if (distM != null) 'distanceMeters': distM,
          if (etaMinCalc != null) 'etaMinutes': etaMinCalc,
          if (hLat != null) 'heroLat': hLat,
          if (hLng != null) 'heroLng': hLng,
        });
      }
      if (_activeRescueIncident != null &&
          (incId.isEmpty || _activeRescueIncident!.id == incId)) {
        _liveHeroLat = hLat;
        _liveHeroLng = hLng;
        final etaMin = distM != null
            ? math.max(1, ((distM / 1000.0) / math.max(speedKmh, 12.0) * 60.0).ceil())
            : _activeRescueIncident!.heroEtaMinutes;
        _activeRescueIncident = _activeRescueIncident!.copyWith(
          status: '${data['status'] ?? ''}' == 'ON_SCENE'
              ? RescueIncidentStatus.onScene
              : RescueIncidentStatus.enRoute,
          heroDistanceMeters: distM ?? _activeRescueIncident!.heroDistanceMeters,
          heroEtaMinutes: etaMin,
        );
        notifyListeners();
      }
      return;
    }

    if (eventName == 'HERO_ARRIVED') {
      final incId = '${data['incidentId'] ?? ''}';
      if (incId.isNotEmpty) {
        _mergeGuardianLiveRescue(incId, {
          'status': 'ON_SCENE',
          'heroArrived': true,
          'distanceMeters': 0,
        });
      }
      if (_activeRescueIncident != null &&
          (incId.isEmpty || _activeRescueIncident!.id == incId)) {
        _activeRescueIncident = _activeRescueIncident!.copyWith(
          status: RescueIncidentStatus.onScene,
          heroDistanceMeters: 0,
          heroEtaMinutes: 0,
        );
      }
      unawaited(
        _notifications.showNotification(
          title: '🦸 Hiệp sĩ đã đến hiện trường!',
          body: 'Người hỗ trợ đã tới gần vị trí của bạn.',
        ),
      );
      notifyListeners();
      return;
    }

    if (eventName == 'RADAR_INCIDENT_RESOLVED') {
      final incId = '${data['incidentId'] ?? ''}';
      if (_activeRescueIncident != null &&
          (incId.isEmpty || _activeRescueIncident!.id == incId)) {
        _activeRescueIncident = null;
        _liveHeroLat = null;
        _liveHeroLng = null;
        if (_user != null) {
          _user = _user!.copyWith(currentStatus: 'SAFE');
        }
      }
      notifyListeners();
      return;
    }

    if (eventName == 'HERO_DISPATCH_REQUEST') {
      final victimId = '${data['victimId'] ?? ''}';
      if (victimId.isNotEmpty && victimId == myId) return;
      final distM = data['distanceMeters'];
      final distLabel = distM != null
          ? ' (~${distM}m)'
          : (data['distanceKm'] != null ? ' (~${data['distanceKm']}km)' : '');
      final area = '${data['approxAddress'] ?? 'Khu vực lân cận'}';
      final incType = '${data['incidentType'] ?? 'KHẨN CẤP'}';
      unawaited(refreshDisasterAlerts());
      unawaited(
        NativeAlarmBridge.instance.showHeroDispatchFullScreenAlarm(
          title: '🆘 ĐIỀU PHỐI HIỆP SĨ KHẨN CẤP$distLabel',
          body: '$incType · $area. Mở ngay để nhận ca!',
          payload: data,
        ),
      );
      _openHeroIncomingDispatchPage(data);
      notifyListeners();
      return;
    }

    if (eventName == 'DEVICE_SIGNAL_UPDATE') {
      // Chỉ phản ứng khi tín hiệu thuộc về chính mình hoặc người thân, không gây spam rebuild toàn app
      final sigUserId = '${data['userId'] ?? ''}';
      if (sigUserId.isNotEmpty && sigUserId != myId) {
        return;
      }
      return;
    }

    if (['INCIDENT_HANDED_OVER', 'HERO_MISSION_CANCELLED_TIMEOUT', 'FIRST_AID_RECORDED', 'HERO_REASSIGNED', 'INCIDENT_RING_EXPANDED'].contains(eventName)) {
      unawaited(refreshDisasterAlerts());
      notifyListeners();
    }
  }

  String _formatChatNotificationPreview(Map<String, dynamic> data) {
    final msgType = (data['messageType'] ?? 'TEXT').toString().toUpperCase();
    final content = (data['content'] ?? '').toString().trim();
    final meta = data['metadata'] is Map
        ? Map<String, dynamic>.from(data['metadata'] as Map)
        : const <String, dynamic>{};
    switch (msgType) {
      case 'IMAGE':
        final caption = (meta['caption'] ?? '').toString().trim();
        return caption.isNotEmpty ? '📷 $caption' : '📷 Đã gửi một ảnh';
      case 'AUDIO':
      case 'VOICE_NOTE':
        return '🎙️ Tin nhắn thoại';
      case 'MOMENT_REPLY':
        return content.isNotEmpty ? '📸 Trả lời Khoảnh khắc: $content' : '📸 Đã trả lời Khoảnh khắc';
      case 'SAFETY_CARD':
        final cardType = (meta['cardType'] ?? '').toString().toUpperCase();
        if (cardType == 'SAFE_CHECKIN') return '✅ Xác nhận Bình An';
        if (cardType == 'SAFETY_TIMER') return '⏱️ Đã chia sẻ Hẹn giờ An toàn';
        if (cardType == 'FAMILY_ROLLCALL') return '👋 Đã mở Điểm danh Gia đình';
        if (cardType == 'CARE_PING') {
          return content.isNotEmpty ? '💌 Hỏi thăm: $content' : '💌 Đã gửi lời hỏi thăm người thân';
        }
        if (cardType == 'MEDICATION_REMINDER') {
          final med = (meta['medicationName'] ?? '').toString().trim();
          return med.isNotEmpty ? '💊 Nhắc uống thuốc: $med' : '💊 Nhắc lịch uống thuốc';
        }
        if (cardType == 'MEDICATION_TAKEN') {
          final med = (meta['medicationName'] ?? '').toString().trim();
          return med.isNotEmpty ? '✅ Đã uống thuốc: $med' : '✅ Đã uống thuốc đúng giờ';
        }
        if (cardType == 'FAMILY_STATUS_PULSE') {
          return content.isNotEmpty ? '💚 $content' : '💚 Cập nhật trạng thái bình an';
        }
        if (cardType == 'WELFARE_CHECK') return '💛 Yêu cầu hỏi thăm quá hạn check-in';
        if (cardType == 'SOS_EMERGENCY_CARD') return '🚨 KHẨN CẤP SOS — Cần hỗ trợ ngay!';
        return '📍 Đã chia sẻ vị trí & pin an toàn';
      case 'CALL_LOG':
        return content.isNotEmpty ? '📞 $content' : '📞 Nhật ký cuộc gọi';
      case 'LOCATION':
        return '📍 Đã chia sẻ vị trí';
      case 'SOCIAL_SHARE':
        return content.isNotEmpty ? '✨ Chia sẻ bài viết: $content' : '✨ Đã chia sẻ một bài viết';
      default:
        return content.isNotEmpty ? content : 'Bạn có tin nhắn mới';
    }
  }

  @visibleForTesting
  void handleIncomingChatMessageForTest(Map<String, dynamic> data) {
    _onChatMessageReceived(data);
  }

  void _onInboxEventReceived(String eventName, Map<String, dynamic> data) {
    final roomId = (data['roomId'] ?? '').toString().trim();
    if (roomId.isEmpty) return;
    if (eventName == 'inbox:read') {
      if (_unreadByRoomId.remove(roomId) != null) {
        notifyListeners();
      }
      return;
    }
    if (eventName == 'inbox:updated') {
      final messageId = (data['messageId'] ?? '').toString().trim();
      final senderId = (data['senderId'] ?? '').toString().trim();
      if (senderId.isNotEmpty && senderId == (_user?.id ?? '')) return;
      if (messageId.isNotEmpty && _recentNotifiedChatMsgIds.contains(messageId)) {
        return; // Already handled by new_message
      }
      _onChatMessageReceived({
        'id': messageId,
        'roomId': roomId,
        'senderId': senderId,
        'senderName': data['senderName'],
        'messageType': data['messageType'] ?? 'TEXT',
        'content': data['preview'] ?? 'Bạn có tin nhắn mới',
        'createdAt': data['createdAt'],
      });
    }
  }

  void _onChatMessageReceived(Map<String, dynamic> data) {
    final roomId = (data['roomId'] ?? '').toString().trim();
    if (roomId.isEmpty) return;

    final rawId = (data['id'] ?? data['_id'] ?? '').toString().trim();
    final messageId = rawId.isNotEmpty
        ? rawId
        : 'msg-$roomId-${DateTime.now().microsecondsSinceEpoch}';
    if (rawId.isNotEmpty && _recentNotifiedChatMsgIds.contains(rawId)) {
      return;
    }
    if (rawId.isNotEmpty) {
      _recentNotifiedChatMsgIds.add(rawId);
      if (_recentNotifiedChatMsgIds.length > 250) {
        _recentNotifiedChatMsgIds.remove(_recentNotifiedChatMsgIds.first);
      }
    }

    final senderMap = data['sender'] is Map
        ? Map<String, dynamic>.from(data['sender'] as Map)
        : null;
    final senderName = (data['senderName'] ??
            senderMap?['fullName'] ??
            senderMap?['name'] ??
            'Người thân SafeSolo')
        .toString()
        .trim();
    final senderId = (data['senderId'] ?? senderMap?['id'] ?? senderMap?['_id'] ?? '')
        .toString()
        .trim();
    final messageType = (data['messageType'] ?? 'TEXT').toString().toUpperCase();
    final preview = _formatChatNotificationPreview(data);
    final isMine = senderId.isNotEmpty && senderId == (_user?.id ?? '');
    final isSystem = messageType == 'SYSTEM';
    final isViewingRoom = _activeChatRoomId == roomId;

    // 1. Update local cached thread if present
    final threadIndex = _chatThreads.indexWhere((t) => t.id == roomId);
    if (threadIndex != -1) {
      final thread = _chatThreads[threadIndex];
      final alreadyExists = rawId.isNotEmpty && thread.messages.any((m) => m.id == rawId);
      if (!alreadyExists) {
        final incoming = ChatMessage(
          id: messageId,
          sender: senderName.isNotEmpty ? senderName : 'Người thân',
          content: preview,
          createdAt: DateTime.tryParse((data['createdAt'] ?? '').toString()) ?? DateTime.now(),
          mine: isMine,
        );
        _chatThreads[threadIndex] = thread.copyWith(
          preview: preview,
          updatedAt: DateTime.now(),
          unread: (isMine || isSystem || isViewingRoom) ? 0 : (thread.unread + 1),
          messages: [...thread.messages, incoming],
        );
        _saveToStorage();
      }
    }

    // 2. Real-time unread tracking & OS / In-App Notification for ALL real rooms
    if (!isMine && !isSystem) {
      if (isViewingRoom) {
        _unreadByRoomId.remove(roomId);
        unawaited(markChatRoomAsRead(roomId));
      } else {
        _unreadByRoomId[roomId] = (_unreadByRoomId[roomId] ?? 0) + 1;
        unawaited(
          NotificationService.instance.showChatMessageNotification(
            roomId: roomId,
            senderName: senderName.isNotEmpty ? senderName : 'Người thân SafeSolo',
            preview: preview,
            messageId: messageId,
          ),
        );
        if (_appIsVisible && !WatchSyncManager.kIsTesting) {
          final ctx = AppConstants.navigatorKey.currentContext;
          if (ctx != null && ctx.mounted) {
            TopToast.show(
              ctx,
              message: '💬 $senderName: $preview',
              icon: Icons.chat_bubble_rounded,
            );
          }
        }
      }
    }

    notifyListeners();
  }

  Future<void> _syncFamilyRoom() async {
    if (_authToken == null) return;
    try {
      final res = await _api.getOrCreateFamilyRoom(_authToken!);
      if (res['success'] == true) {
        final room = res['data']['room'];
        final roomId = room['_id'] ?? room['id'];
        
        final familyIndex = _chatThreads.indexWhere((t) => t.id == 'family' || t.groupLabel == 'NHÓM GIA ĐÌNH');
        if (familyIndex != -1) {
          // Replace local 'family' ID with real roomId
          var thread = _chatThreads[familyIndex];
          
          try {
            final messagesData = await ChatService.instance.getMessages(roomId, _authToken!);
            final parsedMessages = messagesData.map((data) {
              final senderName = data['sender']?['name'] ?? 'Ai đó';
              final content = data['content'] ?? 'Tin nhắn';
              final messageId = data['id'] ?? data['_id'] ?? 'msg-${DateTime.now().microsecondsSinceEpoch}';
              
              DateTime createdAt;
              try {
                createdAt = DateTime.parse(data['createdAt'] ?? '');
              } catch (_) {
                createdAt = DateTime.now();
              }
              
              return ChatMessage(
                id: messageId,
                sender: senderName,
                content: content,
                createdAt: createdAt,
                mine: data['senderId'] == _user?.id,
              );
            }).toList();

            // Append mock messages to keep the feeling or replace them? 
            // Better to replace if there are real messages.
            if (parsedMessages.isNotEmpty) {
              thread = thread.copyWith(messages: parsedMessages);
            }
          } catch (e) {
            debugPrint('Error fetching family messages: $e');
          }

          _chatThreads[familyIndex] = thread.copyWith(id: roomId);
        }
        
        ChatService.instance.joinRoom(roomId);
      }
    } catch (e) {
      debugPrint('Error syncing family room: $e');
    }
  }

  Future<void> sendVoiceMessage(String threadId, RecordedAudioNote note) async {
    if (note.durationSeconds <= 0) {
      return;
    }
    final seconds = note.durationSeconds;
    if (!_chatThreads.any((thread) => thread.id == threadId)) {
      return;
    }

    final sender = _user?.name ?? 'Bạn';
    final now = DateTime.now();
    final outgoing = ChatMessage(
      id: 'voice-${now.microsecondsSinceEpoch}',
      sender: sender,
      content: 'Tin nhắn thoại',
      createdAt: now,
      mine: true,
      voiceSeconds: note.durationSeconds,
      voicePath: note.path,
    );

    final preview = 'Tin nhắn thoại ${seconds}s';
    _chatThreads = _chatThreads
        .map((thread) => thread.id == threadId
            ? thread.copyWith(
                preview: preview,
                updatedAt: now,
                unread: 0,
                messages: [...thread.messages, outgoing],
              )
            : thread)
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

    notifyListeners();
    await _saveToStorage();
  }

  Future<void> markThreadRead(String threadId) async {
    _chatThreads = _chatThreads
        .map(
          (thread) => thread.id == threadId ? thread.copyWith(unread: 0) : thread,
        )
        .toList();
    await _saveToStorage();
    notifyListeners();
  }

  void _restartRuntimeAutomation() {
    _stopRuntimeAutomation();
    if (_user == null || !_permissionsGranted) {
      return;
    }

    _automationTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => _runRuntimeAutomationTick(),
    );
    unawaited(_runRuntimeAutomationTick());

    if (_automation.geofenceAutoCheckin) {
      final settings = const LocationSettings(
        accuracy: LocationAccuracy.medium,
        distanceFilter: 30,
      );
      _positionSubscription = Geolocator.getPositionStream(
        locationSettings: settings,
      ).listen(
        (position) => unawaited(_handleGeofencePosition(position)),
        onError: (_) {},
      );
    }

    if (_appIsVisible && (_automation.fallDetection || _automation.shakeSos)) {
      _startForegroundMotionStreams();
    }

    if (_automation.stepTrackingEnabled) {
      try {
        _stepCountSubscription = Pedometer.stepCountStream.listen(
          (event) => unawaited(_handleStepCountEvent(event)),
          onError: (_) {},
          cancelOnError: false,
        );
      } catch (_) {}
    }
  }

  void _startForegroundMotionStreams() {
    _stopForegroundMotionStreams();
    _phoneMotionGuard.reset();
    try {
      _accelerometerSubscription = userAccelerometerEventStream().listen(
        (event) => unawaited(_handleMotionEvent(event)),
        onError: (_) {},
        cancelOnError: false,
      );
    } catch (_) {}
    if (_automation.fallDetection) {
      try {
        _rawAccelerometerSubscription = accelerometerEventStream().listen(
          (event) => unawaited(_handleRawAccelerometerEvent(event)),
          onError: (_) {},
          cancelOnError: false,
        );
      } catch (_) {}
      try {
        _gyroscopeSubscription = gyroscopeEventStream().listen(
          (event) {
            _phoneMotionGuard.ingestGyroscope(
              gxRad: event.x,
              gyRad: event.y,
              gzRad: event.z,
            );
          },
          onError: (_) {},
          cancelOnError: false,
        );
      } catch (_) {}
    }
  }

  void _stopForegroundMotionStreams() {
    try {
      _accelerometerSubscription?.cancel();
    } catch (_) {}
    _accelerometerSubscription = null;
    try {
      _rawAccelerometerSubscription?.cancel();
    } catch (_) {}
    _rawAccelerometerSubscription = null;
    try {
      _gyroscopeSubscription?.cancel();
    } catch (_) {}
    _gyroscopeSubscription = null;
  }

  void _stopRuntimeAutomation() {
    _automationTimer?.cancel();
    _automationTimer = null;
    _positionSubscription?.cancel();
    _positionSubscription = null;
    _stopForegroundMotionStreams();
    try {
      _stepCountSubscription?.cancel();
    } catch (_) {}
    _stepCountSubscription = null;
  }

  Future<void> _runRuntimeAutomationTick() async {
    final user = _user;
    if (user == null || isVacation) {
      return;
    }

    final now = DateTime.now();
    final hhmm =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final todayKey = DateTime(now.year, now.month, now.day, now.hour, now.minute);

    if (_automation.dailyReminderTime == hhmm &&
        !_sameMinute(_lastDailyReminderAt, todayKey)) {
      _lastDailyReminderAt = todayKey;
      await _notifications.showDailyReminder(
        hhmm,
        isVietnamese: _language == AppLanguage.vi,
      );
    }

    if (_automation.pillReminder &&
        _automation.pillTime == hhmm &&
        !_sameMinute(_lastMedicationReminderAt, todayKey)) {
      _lastMedicationReminderAt = todayKey;
      await _notifications.showMedicationReminder(
        hhmm,
        isVietnamese: _language == AppLanguage.vi,
      );
    }

    final deadline = user.nextDeadline;
    if (deadline != null &&
        user.checkinEnabled &&
        now.isAfter(deadline) &&
        !_sameMinute(_lastOverdueNotificationAt, todayKey)) {
      _lastOverdueNotificationAt = todayKey;
      await _notifications.showOverdueCheckIn(
        isVietnamese: _language == AppLanguage.vi,
      );
      if (!WatchSyncManager.kIsTesting &&
          !_isTimeInUserQuietHours(now, user)) {
        unawaited(
          NativeAlarmBridge.instance.playCheckinSound(
            soundStyle: user.checkinSoundStyle,
            soundUri: user.checkinSoundUri,
            voicePrompt: user.checkinVoicePrompt,
            bypassSilent: user.checkinBypassSilentOnOverdue,
            level: 2,
          ),
        );
      }
      if (!_deadmanOverdueSmsDispatched &&
          now.difference(deadline).inMinutes >= 15 &&
          user.emergencyContacts.isNotEmpty) {
        _deadmanOverdueSmsDispatched = true;
        final msg = OfflineSosService.instance.formatEmergencySms(
          victimName: user.name.isNotEmpty ? user.name : 'SafeSolo User',
          lat: user.lastKnownLocation?.lat ?? 0.0,
          lng: user.lastKnownLocation?.lng ?? 0.0,
          heartRate: PedometerService.instance.heartRate,
          spO2: PedometerService.instance.spO2,
          reason: 'DEAD-MAN QUA HAN DIEM DANH >15 PHUT',
        );
        unawaited(OfflineSosService.instance.dispatchToContacts(
          phoneNumbers: user.emergencyContacts.map((e) => e.phone).toList(),
          message: msg,
          fallbackToComposer: false,
        ));
      }
    }
  }

  bool _isTimeInUserQuietHours(DateTime now, User user) {
    int? parseMin(String hhmm) {
      final parts = hhmm.trim().split(':');
      if (parts.length != 2) return null;
      final h = int.tryParse(parts[0]);
      final m = int.tryParse(parts[1]);
      if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) {
        return null;
      }
      return h * 60 + m;
    }

    final startMin = parseMin(user.quietHoursStart);
    final endMin = parseMin(user.quietHoursEnd);
    if (startMin == null || endMin == null || startMin == endMin) {
      return false;
    }
    final curMin = now.hour * 60 + now.minute;
    if (startMin < endMin) {
      return curMin >= startMin && curMin < endMin;
    }
    return curMin >= startMin || curMin < endMin;
  }

  Future<void> _handleGeofencePosition(Position position) async {
    final user = _user;
    if (user == null || !_automation.geofenceAutoCheckin) {
      return;
    }

    _homeAnchor ??= user.lastKnownLocation;
    final anchor = _homeAnchor;
    if (anchor == null) {
      return;
    }

    final distance = Geolocator.distanceBetween(
      anchor.lat,
      anchor.lng,
      position.latitude,
      position.longitude,
    );

    if (distance > 250) {
      _wasOutsideHome = true;
      return;
    }

    if (_wasOutsideHome && distance <= 120) {
      final now = DateTime.now();
      if (_lastGeofenceCheckInAt == null ||
          now.difference(_lastGeofenceCheckInAt!).inMinutes >= 15) {
        _lastGeofenceCheckInAt = now;
        _wasOutsideHome = false;
        await reportDeviceSignal(
          signalType: 'GEOFENCE_HOME_ARRIVAL',
          payload: {
            'lat': position.latitude,
            'lng': position.longitude,
            'distanceMeters': distance.round(),
            'triggeredAt': now.toIso8601String(),
          },
        );
        await _notifications.showHomeArrivalAutoCheckIn(
          isVietnamese: _language == AppLanguage.vi,
        );
      }
    }
  }

  Future<void> _triggerMotionEmergencyWithCountdown({
    required String signalType,
    required double magnitude,
    double? peakTotalG,
    double? orientationDeltaDeg,
    double? stillnessRatio,
    String? reason,
  }) async {
    final now = DateTime.now();
    unawaited(
      reportDeviceSignal(
        signalType: signalType,
        payload: {
          'magnitude': magnitude,
          if (peakTotalG != null) 'peakTotalG': peakTotalG,
          if (orientationDeltaDeg != null) 'orientationDeltaDeg': orientationDeltaDeg,
          if (stillnessRatio != null) 'stillnessRatio': stillnessRatio,
          if (reason != null && reason.isNotEmpty) 'reason': reason,
          'triggeredAt': now.toIso8601String(),
        },
      ).catchError((_) {}),
    );
    if (signalType == 'SHAKE_SOS') {
      unawaited(_notifications.showShakeSosTriggered(isVietnamese: _language == AppLanguage.vi));
    } else {
      unawaited(_notifications.showFallDetected(isVietnamese: _language == AppLanguage.vi));
    }

    final navContext = AppConstants.navigatorKey.currentContext;
    if (navContext == null || _isMotionVerificationOpen || WatchSyncManager.kIsTesting) {
      return;
    }
    _isMotionVerificationOpen = true;
    try {
      final detailCopy = (reason != null && reason.isNotEmpty)
          ? reason
          : 'Cảm biến phát hiện lực $signalType (${magnitude.toStringAsFixed(1)} m/s²)';
      final confirmed = await FalseAlarmVerificationDialog.show(
        navContext,
        incidentType: signalType == 'SHAKE_SOS' ? 'Lắc điện thoại khẩn cấp' : 'Cảm biến phát hiện té ngã',
        details: detailCopy,
        initialSeconds: 15,
        triggerSosOnEscalate: false, // AppProvider owns the single unified SOS call below
      );
      if (confirmed == true) {
        unawaited(
          triggerUnifiedSos(
            incidentType: signalType == 'SHAKE_SOS' ? 'SHAKE_SOS' : 'FALL_DETECTED',
            severityLevel: 'P1_CRITICAL',
            details: 'Kích hoạt tự động sau đếm ngược $signalType: $detailCopy',
            openSosMap: true,
          ),
        );
      } else {
        unawaited(SurvivalSirenService.instance.stopAll());
      }
    } finally {
      _isMotionVerificationOpen = false;
    }
  }

  Future<void> _dispatchPhoneMotionTrigger(PhoneMotionTrigger trigger) async {
    final signalType = trigger.type == PhoneMotionAlertType.shakeSos
        ? 'SHAKE_SOS'
        : 'FALL_DETECTED';
    if (trigger.type == PhoneMotionAlertType.fallDetected) {
      _lastFallSignalAt = trigger.timestamp;
    }
    await _triggerMotionEmergencyWithCountdown(
      signalType: signalType,
      magnitude: trigger.peakLinearMs2,
      peakTotalG: trigger.peakTotalG,
      orientationDeltaDeg: trigger.orientationDeltaDeg,
      stillnessRatio: trigger.stillnessRatio,
      reason: trigger.reason,
    );
  }

  Future<void> _handleRawAccelerometerEvent(AccelerometerEvent event) async {
    if (!_appIsVisible || !_automation.fallDetection) return;
    final trigger = _phoneMotionGuard.ingestTotalAccelerometer(
      ax: event.x,
      ay: event.y,
      az: event.z,
      fallDetectionEnabled: _automation.fallDetection,
    );
    if (trigger != null) {
      await _dispatchPhoneMotionTrigger(trigger);
    }
  }

  Future<void> _handleMotionEvent(UserAccelerometerEvent event) async {
    if (!_appIsVisible) return;
    final trigger = _phoneMotionGuard.ingestUserAccelerometer(
      ux: event.x,
      uy: event.y,
      uz: event.z,
      fallDetectionEnabled: _automation.fallDetection,
      shakeSosEnabled: _automation.shakeSos,
      shakeSensitivity: _automation.shakeSensitivity,
    );
    if (trigger != null) {
      await _dispatchPhoneMotionTrigger(trigger);
    }
  }

  Future<void> _saveStepsLite() async {
    await StepPersistenceHelper.save(
      StepSnapshot(
        stepsToday: _stepsToday,
        caloriesBurnedToday: _caloriesBurnedToday,
        stepBaseline: _stepBaseline,
        stepBaselineDayKey: _stepBaselineDayKey ?? _todayKey(DateTime.now()),
        lastRawStepCount: _lastRawStepCount,
      ),
    );
  }

  Future<void> _handleStepCountEvent(StepCount event) async {
    PedometerService.instance.ingestPhoneHardwareSteps(
      event.steps,
      now: event.timeStamp,
    );
    final unified = PedometerService.instance.steps;
    if (unified == _stepsToday) {
      return;
    }

    _stepsToday = unified;
    _caloriesBurnedToday = PedometerService.instance.caloriesBurned.toDouble();
    final now = DateTime.now();

    final shouldNotify = _lastStepNotifyAt == null ||
        (unified - _lastNotifiedSteps).abs() >= 10 ||
        now.difference(_lastStepNotifyAt!) >= const Duration(seconds: 3);
    if (shouldNotify) {
      _lastStepNotifyAt = now;
      _lastNotifiedSteps = unified;
      notifyListeners();
    }

    final shouldPersist = _lastStepPersistAt == null ||
        (unified - _lastPersistedSteps).abs() >= 20 ||
        now.difference(_lastStepPersistAt!) >= const Duration(seconds: 30);
    if (shouldPersist) {
      _lastStepPersistAt = now;
      _lastPersistedSteps = unified;
      await _saveStepsLite();
    }
  }

  void _resetStepCountersIfNeeded() {
    final todayKey = _todayKey(DateTime.now());
    if (_stepBaselineDayKey == null) {
      _stepBaselineDayKey = todayKey;
      return;
    }
    if (_stepBaselineDayKey != todayKey) {
      _stepBaselineDayKey = todayKey;
      _stepBaseline = _lastRawStepCount;
      _stepsToday = 0;
      _caloriesBurnedToday = 0;
    }
  }

  bool _sameMinute(DateTime? a, DateTime? b) {
    if (a == null || b == null) {
      return false;
    }
    return a.year == b.year &&
        a.month == b.month &&
        a.day == b.day &&
        a.hour == b.hour &&
        a.minute == b.minute;
  }

  Future<void> _runBusy(Future<void> Function() action) async {
    _isBusy = true;
    _lastError = null;
    notifyListeners();
    try {
      await action();
    } catch (error) {
      _lastError = error.toString().replaceFirst('Exception: ', '');
      rethrow;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  void _updateBadges() {
    final newBadges = <String>[];
    if (_streak >= 7) {
      newBadges.add('streak7');
    }
    if (_streak >= 30) {
      newBadges.add('streak30');
    }
    if (_medical.bloodType.isNotEmpty &&
        _medical.allergies.isNotEmpty &&
        _medical.emergencyPhone.isNotEmpty) {
      newBadges.add('medical');
    }
    if (_automation.shakeSos || _automation.fallDetection) {
      newBadges.add('automation');
    }
    if (_security.duressPin.isNotEmpty) {
      newBadges.add('duress');
    }
    if (_vaultEntries.any((entry) => entry.hasContent)) {
      newBadges.add('vault');
    }
    _badges = newBadges;
  }

  void _prependOwnPost({
    required String message,
    required String moodLabel,
    required CircleScope scope,
  }) {
    final author = _user?.name ?? 'Bạn';
    final next = CirclePost(
      id: 'post-${DateTime.now().millisecondsSinceEpoch}',
      author: author,
      message: message,
      moodLabel: moodLabel,
      createdAt: DateTime.now(),
      scope: scope,
      cheers: 0,
      replyItems: const [],
      mine: true,
    );

    final withoutOldMine = _circlePosts.where((post) => post.id != next.id).toList();
    _circlePosts = [next, ...withoutOldMine];
  }

  void _updateChatPreview(String threadId, String preview) {
    _chatThreads = _chatThreads
        .map((thread) => thread.id == threadId
            ? thread.copyWith(
                preview: preview,
                updatedAt: DateTime.now(),
              )
            : thread)
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  }

  Future<void> _evaluateSafetyAutomation() async {
    final current = _user;
    if (current == null || isVacation) {
      return;
    }

    final now = DateTime.now();
    final unlockAt = vaultUnlockAt;
    var changed = false;

    if (unlockAt != null && _vaultReleaseAt == null && !now.isBefore(unlockAt)) {
      _vaultReleaseAt = now;
      _appendSystemMessage(
        'family',
        'Két sắt sinh tử đã được mở theo dead-man switch sau hơn 72 giờ mất liên lạc liên tiếp.',
      );
      _appendSystemMessage('emergency', buildVaultGuardianPayload());
      changed = true;
    }

    if (_security.autoWipeDays > 0 &&
        _vaultAutoWipeAt == null &&
        current.lastCheckinTime != null &&
        !now.isBefore(
          current.lastCheckinTime!.add(Duration(days: _security.autoWipeDays)),
        )) {
      _vaultEntries = _defaultVaultEntries();
      _medical = MedicalId();
      _vaultAutoWipeAt = now;
      _appendSystemMessage(
        'emergency',
        'Auto-wipe đã xóa dữ liệu nhạy cảm cục bộ trên thiết bị sau ${_security.autoWipeDays} ngày không có check-in.',
      );
      changed = true;
    }

    if (changed) {
      _updateBadges();
      await _saveToStorage();
      notifyListeners();
    }
  }

  String buildVaultGuardianPayload() {
    final filledEntries = _vaultEntries.where((entry) => entry.hasContent).toList();
    if (filledEntries.isEmpty) {
      return 'Két sắt sinh tử đã mở nhưng hiện chưa có nội dung nào được lưu.';
    }

    final buffer = StringBuffer('Gói dữ liệu Vault cho Guardian:\n');
    for (final entry in filledEntries) {
      buffer.writeln('- ${entry.title}: ${entry.content}');
    }
    return buffer.toString().trimRight();
  }

  void _appendSystemMessage(String threadId, String content) {
    final now = DateTime.now();
    _chatThreads = _chatThreads
        .map((thread) => thread.id == threadId
            ? thread.copyWith(
                preview: content,
                updatedAt: now,
                unread: thread.unread + 1,
                messages: [
                  ...thread.messages,
                  ChatMessage(
                    id: 'system-${now.microsecondsSinceEpoch}-${thread.id}',
                    sender: 'Hệ thống',
                    content: content,
                    createdAt: now,
                    isSystem: true,
                  ),
                ],
              )
            : thread)
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  }

  void _seedDemoCollections() {
    final userName = _user?.name.isNotEmpty == true ? _user!.name : 'Bạn';

    if (_circlePosts.isEmpty) {
      _circlePosts = [
        CirclePost(
          id: 'family-1',
          author: userName,
          message: 'Hôm nay tôi ổn và đã bật SafeSolo để gia đình yên tâm.',
          moodLabel: 'Bình an',
          createdAt: DateTime.now().subtract(const Duration(minutes: 35)),
          scope: CircleScope.family,
          cheers: 2,
          cheeredByMe: false,
          replyItems: [
            CircleReply(
              id: 'reply-family-1',
              author: 'Mẹ',
              message: 'Cả nhà đã thấy check-in của con, yên tâm rồi nhé.',
              createdAt: DateTime.now().subtract(const Duration(minutes: 22)),
            ),
          ],
          mine: true,
        ),
        CirclePost(
          id: 'family-2',
          author: _user?.emergencyContacts.isNotEmpty == true
              ? _user!.emergencyContacts.first.name
              : 'Người bảo hộ',
          message: 'Đã nhận thông báo bình an từ SafeSolo. Cả nhà yên tâm rồi nhé.',
          moodLabel: 'Ổn định',
          createdAt: DateTime.now().subtract(const Duration(hours: 3)),
          scope: CircleScope.family,
          cheers: 7,
          replyItems: [
            CircleReply(
              id: 'reply-family-2a',
              author: userName,
              message: 'Con đã xem, mẹ nghỉ thêm nhé.',
              createdAt: DateTime.now().subtract(const Duration(hours: 2, minutes: 40)),
              mine: true,
            ),
            CircleReply(
              id: 'reply-family-2b',
              author: 'Ba',
              message: 'Tối nay con ghé qua thăm mẹ giúp ba nhé.',
              createdAt: DateTime.now().subtract(const Duration(hours: 2, minutes: 25)),
            ),
          ],
          voiceNote: true,
        ),
        CirclePost(
          id: 'community-1',
          author: 'Quốc An',
          message: 'Tôi vừa về đến nhà sau ca trực tối. Khu vực hiện an toàn.',
          moodLabel: 'Đã check-in',
          createdAt: DateTime.now().subtract(const Duration(minutes: 55)),
          scope: CircleScope.community,
          cheers: 6,
          replyItems: const [],
        ),
      ];
    }

    if (_chatThreads.isEmpty) {
      _chatThreads = [
        ChatThread(
          id: 'family',
          groupLabel: 'NHÓM GIA ĐÌNH',
          name: 'Gia đình',
          preview: 'Đã đồng bộ check-in mới nhất',
          updatedAt: DateTime.now().subtract(const Duration(minutes: 10)),
          contactPhone: _user?.emergencyContacts.firstOrNull?.phone ?? '0911132112',
          messages: [
            ChatMessage(
              id: 'family-msg-1',
              sender: 'Mẹ',
              content: 'Con nhớ check-in sau khi tan làm nhé.',
              createdAt: DateTime.now().subtract(const Duration(hours: 1, minutes: 10)),
            ),
            ChatMessage(
              id: 'family-msg-2',
              sender: userName,
              content: 'Con vừa về nhà an toàn rồi, đã check-in xong.',
              createdAt: DateTime.now().subtract(const Duration(minutes: 10)),
              mine: true,
            ),
            ChatMessage(
              id: 'family-voice-1',
              sender: 'Mẹ',
              content: 'Voice note đã gửi',
              createdAt: DateTime.now().subtract(const Duration(minutes: 8)),
              voiceSeconds: 11,
            ),
          ],
          unread: 1,
        ),
        ChatThread(
          id: 'emergency',
          groupLabel: 'HỖ TRỢ KHẨN CẤP',
          name: 'Hỗ trợ - Hiệp sĩ Minh Anh',
          preview: 'Nếu có SOS, tôi sẽ là người tiếp cận đầu tiên.',
          updatedAt: DateTime.now().subtract(const Duration(hours: 1)),
          contactPhone: '115',
          messages: [
            ChatMessage(
              id: 'emergency-msg-1',
              sender: 'Hệ thống',
              content: 'Kênh liên lạc khẩn cấp đã sẵn sàng.',
              createdAt: DateTime.now(),
              isSystem: true,
            ),
            ChatMessage(
              id: 'emergency-msg-2',
              sender: 'Hiệp sĩ Minh Anh',
              content: 'Nếu cần hỗ trợ gấp, hãy nhắn tin trực tiếp cho tôi ở đây.',
              createdAt: DateTime.now(),
            ),
          ],
          unread: 0,
          battery: '64%',
          highlight: true,
        ),
        ChatThread(
          id: 'community',
          groupLabel: 'CỘNG ĐỒNG',
          name: 'Alive Circle',
          preview: 'Mọi người đang gửi trạng thái bình an hôm nay',
          updatedAt: DateTime.now().subtract(const Duration(hours: 2)),
          contactPhone: null,
          messages: [
            ChatMessage(
              id: 'community-msg-1',
              sender: 'Quốc An',
              content: 'Tôi vừa check-in về nhà, khu vực đang an toàn.',
              createdAt: DateTime.now(),
            ),
            ChatMessage(
              id: 'community-msg-2',
              sender: 'Hệ thống',
              content: 'Hãy giữ thông điệp ngắn gọn để người thân dễ theo dõi.',
              createdAt: DateTime.now(),
              isSystem: true,
            ),
          ],
          unread: 0,
        ),
      ];
    }

    _updateBadges();
  }

  String formatInteractionType(String type) {
    switch (type) {
      case 'ACCOUNT_REGISTERED':
        return 'Đăng ký tài khoản';
      case 'CHECKIN_TAP_OK':
        return 'Chạm để ổn';
      case 'MORNING_ACK':
        return 'Đã xem thông báo';
      case 'STATUS_POSTED':
        return 'Đăng trạng thái';
      default:
        return type;
    }
  }

  static Mood? _decodeMood(String? value) {
    if (value == null || value.isEmpty) {
      return null;
    }
    return Mood.values.where((item) => item.name == value).firstOrNull;
  }

  static AppLanguage _decodeLanguage(String? value) {
    return AppLanguage.values
            .where((item) => item.name == value)
            .firstOrNull ??
        AppLanguage.vi;
  }

  static String _labelForMood(Mood mood) {
    switch (mood) {
      case Mood.calm:
        return 'Bình an';
      case Mood.happy:
        return 'Tích cực';
      case Mood.tired:
        return 'Hơi mệt';
      case Mood.sick:
        return 'Cần lưu ý';
      case Mood.focused:
        return 'Đang tập trung';
    }
  }

  /// Gửi hồ sơ định danh KYC (CCCD + Bằng cấp/Thẻ ngành 4 Nhóm chuyên môn) để đăng ký làm Hiệp sĩ cứu hộ
  Future<bool> submitKycDocuments({
    required String frontPath,
    required String backPath,
    String? certificatePath,
    String? certificateNumber,
    String? issuingOrganization,
    String? certificateType,
    String? specialtyTier,
    String? professionCategory,
    String? credentialName,
    String? issuingAuthority,
    String? workingUnit,
    int? yearsOfExperience,
    List<String>? skillsList,
    String? expiryDate,
    bool? scopeOfPracticeAgreed,
  }) async {
    try {
      final res = await _api.uploadKycDocuments(
        frontPath: frontPath,
        backPath: backPath,
        certificatePath: certificatePath,
        certificateNumber: certificateNumber,
        issuingOrganization: issuingOrganization,
        certificateType: certificateType,
        specialtyTier: specialtyTier,
        professionCategory: professionCategory,
        credentialName: credentialName,
        issuingAuthority: issuingAuthority,
        workingUnit: workingUnit,
        yearsOfExperience: yearsOfExperience,
        skillsList: skillsList,
        expiryDate: expiryDate,
        scopeOfPracticeAgreed: scopeOfPracticeAgreed,
        userId: _user?.id,
      );
      if (res['success'] == true) {
        if (_user != null) {
          _user = _user!.copyWith(isKycVerified: false);
          await _saveToStorage();
        }
        notifyListeners();
        return true;
      }
      return false;
    } catch (e) {
      debugPrint('Submit KYC error: $e');
      return false;
    }
  }

  /// Nộp bài thi trắc nghiệm lâm sàng 20 câu sát hạch năng lực y tế
  Future<Map<String, dynamic>> submitClinicalExam({
    required List<int> answers,
    required bool scopeOfPracticeAgreed,
  }) async {
    try {
      final res = await _api.submitClinicalExam(
        answers: answers,
        scopeOfPracticeAgreed: scopeOfPracticeAgreed,
        userId: _user?.id,
      );
      return res;
    } catch (e) {
      debugPrint('Submit Clinical Exam error: $e');
      return {'success': false, 'message': e.toString()};
    }
  }

  /// Cập nhật trạng thái KYC Hiệp sĩ (Dành cho xét duyệt hoặc kích hoạt nhanh)
  Future<void> setKycVerified(bool verified) async {
    if (_user != null) {
      _user = _user!.copyWith(isKycVerified: verified);
      await _saveToStorage();
      notifyListeners();
    }
  }

  /// Gửi lời cảm ơn & Đánh giá chất lượng hỗ trợ (1-5 sao) cho Hiệp sĩ
  Future<bool> sendHeroThankYou({
    required String heroId,
    required int rating,
    required String message,
  }) async {
    try {
      final res = await _api.postThankYouNote(
        heroId: heroId,
        rating: rating,
        content: message,
        userId: _user?.id,
      );
      final idx = _heroes.indexWhere((h) => h.effectiveId == heroId || h.id == heroId);
      if (idx != -1) {
        final current = _heroes[idx];
        final newRescues = current.rescues + 1;
        final newRating = double.parse(
          (((current.rating * current.rescues) + rating) / newRescues).toStringAsFixed(1),
        );
        final updatedList = List<HeroProfile>.from(_heroes);
        updatedList[idx] = current.copyWith(
          rescues: newRescues,
          rating: newRating,
        );
        _heroes = updatedList;
      }
      notifyListeners();
      return res['success'] == true;
    } catch (e) {
      debugPrint('Send thank you error: $e');
      return false;
    }
  }
}

List<VaultEntry> _defaultVaultEntries() {
  return const [
    VaultEntry(
      id: 'checklist',
      title: 'Checklist công việc',
      hint: 'Các việc cần Guardian xử lý ngay trong 24 giờ đầu.',
      content: '',
    ),
    VaultEntry(
      id: 'farewell',
      title: 'Lời trăn trối',
      hint: 'Điều bạn muốn nhắn lại cho gia đình và người thân.',
      content: '',
    ),
    VaultEntry(
      id: 'passwords',
      title: 'Mật khẩu',
      hint: 'Tài khoản số, email, mạng xã hội và hướng dẫn truy cập.',
      content: '',
    ),
    VaultEntry(
      id: 'funeral',
      title: 'Tang lễ',
      hint: 'Nguyện vọng tang lễ, nghi thức, người cần liên hệ.',
      content: '',
    ),
    VaultEntry(
      id: 'medical',
      title: 'Hồ sơ y tế',
      hint: 'Bệnh nền, thuốc, bác sĩ và lưu ý cấp cứu.',
      content: '',
    ),
    VaultEntry(
      id: 'pets',
      title: 'Thú cưng',
      hint: 'Người chăm, thức ăn, thuốc và lịch sinh hoạt.',
      content: '',
    ),
    VaultEntry(
      id: 'insurance',
      title: 'Bảo hiểm',
      hint: 'Hợp đồng, người thụ hưởng và nơi liên hệ.',
      content: '',
    ),
    VaultEntry(
      id: 'assets',
      title: 'Tài sản',
      hint: 'Ngân hàng, ví, giấy tờ, tài sản số và hướng dẫn xử lý.',
      content: '',
    ),
    VaultEntry(
      id: 'other',
      title: 'Khác',
      hint: 'Mọi điều Guardian cần biết thêm.',
      content: '',
    ),
  ];
}

MedicalProfileModel _toMedicalProfile(String userId, MedicalId medical) {
  return MedicalProfileModel(
    userId: userId,
    fullName: medical.fullName,
    birthYear: medical.birthYear,
    citizenId: medical.citizenId,
    permanentAddress: medical.permanentAddress,
    bloodType: medical.bloodType,
    bloodTypeVerified: medical.bloodTypeVerified,
    gender: medical.gender,
    heightCm: medical.heightCm,
    weightKg: medical.weightKg,
    isPregnantOrNursing: medical.isPregnantOrNursing,
    organDonor: medical.organDonor,
    carriesEpiPen: medical.carriesEpiPen,
    implants: medical.implants,
    allergies: medical.allergies,
    conditions: medical.conditions,
    medications: medical.medications,
    structuredAllergies: medical.structuredAllergies,
    structuredConditions: medical.structuredConditions,
    structuredMedications: medical.structuredMedications,
    emergencyPhone: medical.emergencyPhone,
    insuranceProvider: medical.insuranceProvider,
    insuranceNumber: medical.insuranceNumber,
    doctorName: medical.doctorName,
    doctorPhone: medical.doctorPhone,
    preferredHospital: medical.preferredHospital,
  );
}

MedicalId _fromMedicalProfile(
  MedicalProfileModel profile, {
  String citizenId = '',
  String permanentAddress = '',
}) {
  return MedicalId(
    fullName: profile.fullName,
    birthYear: profile.birthYear,
    citizenId: profile.citizenId.isNotEmpty ? profile.citizenId : citizenId,
    permanentAddress:
        profile.permanentAddress.isNotEmpty ? profile.permanentAddress : permanentAddress,
    bloodType: profile.bloodType.isNotEmpty ? profile.bloodType : 'UNKNOWN',
    bloodTypeVerified: profile.bloodTypeVerified,
    gender: profile.gender,
    heightCm: profile.heightCm,
    weightKg: profile.weightKg,
    isPregnantOrNursing: profile.isPregnantOrNursing,
    organDonor: profile.organDonor,
    carriesEpiPen: profile.carriesEpiPen,
    implants: List<String>.from(profile.implants),
    allergies: profile.allergies,
    conditions: profile.conditions,
    medications: profile.medications,
    structuredAllergies: List<AllergyEntry>.from(profile.structuredAllergies),
    structuredConditions: List<String>.from(profile.structuredConditions),
    structuredMedications: List<StructuredMedication>.from(profile.structuredMedications),
    emergencyPhone: profile.emergencyPhone,
    insuranceProvider: profile.insuranceProvider,
    insuranceNumber: profile.insuranceNumber,
    doctorName: profile.doctorName,
    doctorPhone: profile.doctorPhone,
    preferredHospital: profile.preferredHospital,
  );
}

AutomationSettingsModel _toAutomationSettings(String userId, Automation automation) {
  return AutomationSettingsModel(
    userId: userId,
    dailyReminderTime: automation.dailyReminderTime,
    shakeSos: automation.shakeSos,
    shakeSensitivity: automation.shakeSensitivity,
    fallDetection: automation.fallDetection,
    geofenceAutoCheckin: automation.geofenceAutoCheckin,
    pillReminder: automation.pillReminder,
    pillTime: automation.pillTime,
  );
}

Automation _fromAutomationSettings(
  AutomationSettingsModel settings, {
  bool stepTrackingEnabled = true,
}) {
  return Automation(
    dailyReminderTime: settings.dailyReminderTime,
    shakeSos: settings.shakeSos,
    shakeSensitivity: settings.shakeSensitivity,
    fallDetection: settings.fallDetection,
    geofenceAutoCheckin: settings.geofenceAutoCheckin,
    pillReminder: settings.pillReminder,
    pillTime: settings.pillTime,
    stepTrackingEnabled: stepTrackingEnabled,
  );
}

Security _mergeSecuritySettings(Security local, SecuritySettingsModel remote) {
  return Security(
    realPin: local.realPin,
    duressPin: local.duressPin,
    stealthMode: remote.stealthMode,
    autoWipeDays: remote.autoWipeDays,
    encryptionEnabled: remote.encryptionEnabled,
    pinHint: remote.pinHint.isNotEmpty ? remote.pinHint : local.pinHint,
    allowBiometricRecovery: remote.allowBiometricRecovery,
    hasRemoteRealPin: remote.hasRealPin || local.realPin.trim().isNotEmpty,
    hasRemoteDuressPin: remote.hasDuressPin || local.duressPin.trim().isNotEmpty,
    recoveryEmailMasked: remote.recoveryEmailMasked.isNotEmpty
        ? remote.recoveryEmailMasked
        : local.recoveryEmailMasked,
  );
}

DateTime? _parseDateTime(Object? value) {
  if (value is String && value.isNotEmpty) {
    return DateTime.tryParse(value);
  }
  return null;
}

String _todayKey(DateTime value) {
  final month = value.month.toString().padLeft(2, '0');
  final day = value.day.toString().padLeft(2, '0');
  return '${value.year}-$month-$day';
}
