import 'package:flutter/material.dart';
import '../core/app_theme.dart';

enum HazardCategory {
  darkRoad,
  suspiciousPerson,
  roadHazard,
  flooding,
  landslide,
  accident,
  other,
}

class HazardReportModel {
  const HazardReportModel({
    required this.id,
    required this.authorName,
    required this.title,
    this.description = '',
    required this.category,
    required this.lat,
    required this.lng,
    this.address = '',
    this.distanceKm = 0.5,
    this.distanceMeters,
    this.confirmCount = 1,
    this.resolvedCount = 0,
    required this.createdAt,
    this.expiresAt,
    this.status = 'ACTIVE',
    this.alertRadiusMeters = 500,
    this.dedupMergeCount = 0,
    this.isDeduplicated = false,
    this.isAnonymous = false,
    this.isAdminBroadcast = false,
    this.severity = 'P2_URGENT',
  });

  final String id;
  final String authorName;
  final String title;
  final String description;
  final HazardCategory category;
  final double lat;
  final double lng;
  final String address;
  final double distanceKm;
  final int? distanceMeters;
  final int confirmCount;
  final int resolvedCount;
  final DateTime createdAt;
  final DateTime? expiresAt;
  final String status;
  final int alertRadiusMeters;
  final int dedupMergeCount;
  final bool isDeduplicated;
  final bool isAnonymous;
  final bool isAdminBroadcast;
  final String severity;

  int get effectiveDistanceMeters =>
      distanceMeters ?? (distanceKm * 1000).round();

  bool get isActiveStatus =>
      status.toUpperCase() == 'ACTIVE' ||
      status.toUpperCase() == 'VERIFIED_HIGH_RISK_BLACKSPOT';

  bool isExpiredAt([DateTime? now]) {
    final exp = expiresAt;
    if (exp == null) return false;
    return !exp.isAfter(now ?? DateTime.now());
  }

  bool get isExpired => isExpiredAt();

  String get categoryLabel {
    switch (category) {
      case HazardCategory.darkRoad:
        return 'Đoạn đường tối';
      case HazardCategory.suspiciousPerson:
        return 'Đối tượng khả nghi';
      case HazardCategory.roadHazard:
        return 'Ổ gà / Thi công';
      case HazardCategory.flooding:
        return 'Ngập nước sâu';
      case HazardCategory.landslide:
        return 'Sạt lở đất đá';
      case HazardCategory.accident:
        return 'Sự cố va chạm';
      case HazardCategory.other:
        return 'Cảnh báo khác';
    }
  }

  IconData get categoryIcon {
    switch (category) {
      case HazardCategory.darkRoad:
        return Icons.nightlight_round;
      case HazardCategory.suspiciousPerson:
        return Icons.visibility_outlined;
      case HazardCategory.roadHazard:
        return Icons.construction_rounded;
      case HazardCategory.flooding:
        return Icons.water_drop_rounded;
      case HazardCategory.landslide:
        return Icons.landslide_rounded;
      case HazardCategory.accident:
        return Icons.car_crash_rounded;
      case HazardCategory.other:
        return Icons.warning_amber_rounded;
    }
  }

  Color get categoryColor {
    switch (category) {
      case HazardCategory.darkRoad:
        return const Color(0xFF6366F1);
      case HazardCategory.suspiciousPerson:
        return AppColors.destructive;
      case HazardCategory.roadHazard:
        return AppColors.warning;
      case HazardCategory.flooding:
        return const Color(0xFF0284C7);
      case HazardCategory.landslide:
        return const Color(0xFFDC2626);
      case HazardCategory.accident:
        return AppColors.destructive;
      case HazardCategory.other:
        return AppColors.textSecondary;
    }
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'authorName': authorName,
    'title': title,
    'description': description,
    'category': category.name,
    'lat': lat,
    'lng': lng,
    'address': address,
    'distanceKm': distanceKm,
    if (distanceMeters != null) 'distanceMeters': distanceMeters,
    'confirmCount': confirmCount,
    'resolvedCount': resolvedCount,
    'createdAt': createdAt.toIso8601String(),
    if (expiresAt != null) 'expiresAt': expiresAt!.toIso8601String(),
    'status': status,
    'alertRadiusMeters': alertRadiusMeters,
    'dedupMergeCount': dedupMergeCount,
    'deduplicated': isDeduplicated,
    'isAnonymous': isAnonymous,
    'isAdminBroadcast': isAdminBroadcast,
    'severity': severity,
  };

  factory HazardReportModel.fromJson(Map<String, dynamic> json) {
    HazardCategory cat = HazardCategory.other;
    final catRaw = (json['category'] as String? ?? '').toUpperCase();
    if (catRaw.contains('LANDSLIDE')) {
      cat = HazardCategory.landslide;
    } else if (catRaw.contains('DARK')) {
      cat = HazardCategory.darkRoad;
    } else if (catRaw.contains('SUSPICIOUS')) {
      cat = HazardCategory.suspiciousPerson;
    } else if (catRaw.contains('ROAD')) {
      cat = HazardCategory.roadHazard;
    } else if (catRaw.contains('FLOOD')) {
      cat = HazardCategory.flooding;
    } else if (catRaw.contains('ACCIDENT')) {
      cat = HazardCategory.accident;
    }

    final rawDistMeters = (json['distanceMeters'] as num?)?.round();
    final rawDistKm = (json['distanceKm'] as num?)?.toDouble();
    final resolvedDistKm = rawDistKm ??
        (rawDistMeters != null ? double.parse((rawDistMeters / 1000.0).toStringAsFixed(2)) : 0.5);

    return HazardReportModel(
      id: json['id'] as String? ?? json['_id'] as String? ?? '',
      authorName: json['authorName'] as String? ?? 'Hiệp sĩ SafeSolo',
      title: json['title'] as String? ?? 'Cảnh báo nguy cơ',
      description: json['description'] as String? ?? '',
      category: cat,
      lat: (json['lat'] as num?)?.toDouble() ?? 0.0,
      lng: (json['lng'] as num?)?.toDouble() ?? 0.0,
      address: json['address'] as String? ?? '',
      distanceKm: resolvedDistKm,
      distanceMeters: rawDistMeters,
      confirmCount: (json['confirmCount'] as num?)?.toInt() ?? 1,
      resolvedCount: (json['resolvedCount'] as num?)?.toInt() ?? 0,
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ?? DateTime.now(),
      expiresAt: json['expiresAt'] != null
          ? DateTime.tryParse(json['expiresAt'].toString())
          : null,
      status: (json['status'] as String? ?? 'ACTIVE').toUpperCase(),
      alertRadiusMeters: (json['alertRadiusMeters'] as num?)?.toInt() ?? 500,
      dedupMergeCount: (json['dedupMergeCount'] as num?)?.toInt() ?? 0,
      isDeduplicated: json['deduplicated'] == true,
      isAnonymous: json['isAnonymous'] as bool? ?? false,
      isAdminBroadcast: json['isAdminBroadcast'] as bool? ?? false,
      severity: json['severity'] as String? ?? 'P2_URGENT',
    );
  }

  HazardReportModel copyWith({
    String? id,
    String? authorName,
    String? title,
    String? description,
    HazardCategory? category,
    double? lat,
    double? lng,
    String? address,
    double? distanceKm,
    int? distanceMeters,
    int? confirmCount,
    int? resolvedCount,
    DateTime? createdAt,
    DateTime? expiresAt,
    String? status,
    int? alertRadiusMeters,
    int? dedupMergeCount,
    bool? isDeduplicated,
    bool? isAnonymous,
    bool? isAdminBroadcast,
    String? severity,
  }) {
    return HazardReportModel(
      id: id ?? this.id,
      authorName: authorName ?? this.authorName,
      title: title ?? this.title,
      description: description ?? this.description,
      category: category ?? this.category,
      lat: lat ?? this.lat,
      lng: lng ?? this.lng,
      address: address ?? this.address,
      distanceKm: distanceKm ?? this.distanceKm,
      distanceMeters: distanceMeters ?? this.distanceMeters,
      confirmCount: confirmCount ?? this.confirmCount,
      resolvedCount: resolvedCount ?? this.resolvedCount,
      createdAt: createdAt ?? this.createdAt,
      expiresAt: expiresAt ?? this.expiresAt,
      status: status ?? this.status,
      alertRadiusMeters: alertRadiusMeters ?? this.alertRadiusMeters,
      dedupMergeCount: dedupMergeCount ?? this.dedupMergeCount,
      isDeduplicated: isDeduplicated ?? this.isDeduplicated,
      isAnonymous: isAnonymous ?? this.isAnonymous,
      isAdminBroadcast: isAdminBroadcast ?? this.isAdminBroadcast,
      severity: severity ?? this.severity,
    );
  }
}
