import 'dart:math' as math;

import '../models/hazard_report_model.dart';
import '../models/live_journey_model.dart';
import '../models/user_model.dart';

class HazardGuardDecision {
  const HazardGuardDecision({
    required this.allowed,
    required this.reason,
    this.actualDistanceMeters,
  });

  final bool allowed;
  final String reason;
  final int? actualDistanceMeters;
}

/// Nhóm 72 (Lớp 3 — Bộ lọc phòng thủ phía Flutter Client / Mobile Guard):
/// Tự đối chiếu lại khoảng cách Haversine từ GPS hiện tại của máy tới điểm hiểm họa,
/// kiểm tra `expiresAt` và hành lang phía trước `LiveJourney` trước khi hiện banner / phát âm thanh / hiển thị bản đồ.
class HazardGeofenceGuard {
  static const double earthRadiusMeters = 6371000.0;
  static const List<int> allowedUserAlertRadii = [300, 500, 1000, 2000];
  static const int defaultBannerRadiusMeters = 500;
  static const int defaultMapFeedRadiusMeters = 2000;
  static const int maxMapFeedRadiusMeters = 5000;

  static bool isValidCoord(double? lat, double? lng) {
    if (lat == null || lng == null) return false;
    if (lat.isNaN || lng.isNaN || !lat.isFinite || !lng.isFinite) return false;
    if (lat < -90 || lat > 90 || lng < -180 || lng > 180) return false;
    if (lat == 0 && lng == 0) return false;
    return true;
  }

  static double haversineMeters(
    double lat1,
    double lng1,
    double lat2,
    double lng2,
  ) {
    const toRad = math.pi / 180.0;
    final dLat = (lat2 - lat1) * toRad;
    final dLng = (lng2 - lng1) * toRad;
    final rLat1 = lat1 * toRad;
    final rLat2 = lat2 * toRad;
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(rLat1) * math.cos(rLat2) * math.sin(dLng / 2) * math.sin(dLng / 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(math.max(0.0, 1.0 - a)));
    return earthRadiusMeters * c;
  }

  static int normalizeAlertRadius(int rawMeters) {
    var best = allowedUserAlertRadii.first;
    var bestDiff = (rawMeters - best).abs();
    for (final r in allowedUserAlertRadii) {
      final d = (rawMeters - r).abs();
      if (d < bestDiff) {
        best = r;
        bestDiff = d;
      }
    }
    return best;
  }

  static bool isLocationFresh(
    AppLocation? loc, {
    DateTime? now,
    Duration maxAge = const Duration(minutes: 15),
  }) {
    if (loc == null || !isValidCoord(loc.lat, loc.lng)) return false;
    if (loc.updatedAt == null) return true; // Tương thích fixture chưa gắn timestamp
    final diff = (now ?? DateTime.now()).difference(loc.updatedAt!);
    return diff <= maxAge;
  }

  static bool isInForwardJourneyCorridor({
    required LiveJourneyModel journey,
    required double hazardLat,
    required double hazardLng,
    double maxCrossTrackMeters = 300.0,
    double maxLookaheadMeters = 3000.0,
  }) {
    if (!journey.isInTransit) return false;
    final cLat = journey.currentLat;
    final cLng = journey.currentLng;
    final dLat = journey.destinationLat;
    final dLng = journey.destinationLng;
    if (!isValidCoord(cLat, cLng) ||
        !isValidCoord(dLat, dLng) ||
        !isValidCoord(hazardLat, hazardLng)) {
      return false;
    }

    final lat0Rad = cLat! * (math.pi / 180.0);
    const metersPerDegLat = 111320.0;
    final metersPerDegLng = 111320.0 * math.cos(lat0Rad);

    final dx = (dLng! - cLng!) * metersPerDegLng;
    final dy = (dLat! - cLat) * metersPerDegLat;
    final segLen = math.sqrt(dx * dx + dy * dy);
    if (segLen < 20.0) return false;

    final hx = (hazardLng - cLng) * metersPerDegLng;
    final hy = (hazardLat - cLat) * metersPerDegLat;

    final along = (hx * dx + hy * dy) / segLen;
    final cross = (hx * dy - hy * dx).abs() / segLen;
    final maxAhead = math.min(segLen + 200.0, maxLookaheadMeters);
    return along >= 0 && along <= maxAhead && cross <= maxCrossTrackMeters;
  }

  /// Kiểm tra phòng thủ trước khi hiện banner / popup / phát âm thanh cảnh báo khẩn
  static HazardGuardDecision evaluateBanner({
    required HazardReportModel hazard,
    required AppLocation? userLocation,
    int userAlertRadiusMeters = defaultBannerRadiusMeters,
    LiveJourneyModel? activeJourney,
    DateTime? now,
  }) {
    final currentNow = now ?? DateTime.now();
    if (!hazard.isActiveStatus) {
      return const HazardGuardDecision(allowed: false, reason: 'INACTIVE_STATUS');
    }
    if (hazard.isExpiredAt(currentNow)) {
      return const HazardGuardDecision(allowed: false, reason: 'EXPIRED');
    }
    if (!isValidCoord(hazard.lat, hazard.lng)) {
      return const HazardGuardDecision(allowed: false, reason: 'INVALID_HAZARD_COORD');
    }
    if (!isLocationFresh(userLocation, now: currentNow)) {
      return const HazardGuardDecision(allowed: false, reason: 'USER_LOCATION_UNAVAILABLE_OR_STALE');
    }

    final actualMeters = haversineMeters(
      userLocation!.lat,
      userLocation.lng,
      hazard.lat,
      hazard.lng,
    ).round();

    if (activeJourney != null &&
        isInForwardJourneyCorridor(
          journey: activeJourney,
          hazardLat: hazard.lat,
          hazardLng: hazard.lng,
        )) {
      return HazardGuardDecision(
        allowed: true,
        reason: 'JOURNEY_CORRIDOR',
        actualDistanceMeters: actualMeters,
      );
    }

    final normalizedUserRadius = normalizeAlertRadius(userAlertRadiusMeters);
    final sev = hazard.severity.toUpperCase();
    final isHighSeverity = sev.contains('P1') || sev.contains('CRITICAL');
    final effectiveCap = isHighSeverity
        ? normalizedUserRadius
        : math.min(normalizedUserRadius, defaultBannerRadiusMeters);

    if (actualMeters <= effectiveCap) {
      return HazardGuardDecision(
        allowed: true,
        reason: 'PROXIMITY',
        actualDistanceMeters: actualMeters,
      );
    }

    return HazardGuardDecision(
      allowed: false,
      reason: 'OUT_OF_RADIUS',
      actualDistanceMeters: actualMeters,
    );
  }

  /// Lọc danh sách bản đồ/bản tin theo Haversine thật + `expiresAt`
  static List<HazardReportModel> filterMapFeed({
    required List<HazardReportModel> raw,
    required AppLocation? userLocation,
    int feedRadiusMeters = defaultMapFeedRadiusMeters,
    DateTime? now,
  }) {
    final currentNow = now ?? DateTime.now();
    final safeRadius = feedRadiusMeters.clamp(100, maxMapFeedRadiusMeters);
    final hasValidUserLoc = userLocation != null && isValidCoord(userLocation.lat, userLocation.lng);

    final out = <HazardReportModel>[];
    for (final h in raw) {
      if (!h.isActiveStatus || h.isExpiredAt(currentNow)) continue;
      if (hasValidUserLoc && isValidCoord(h.lat, h.lng)) {
        final distM = haversineMeters(
          userLocation.lat,
          userLocation.lng,
          h.lat,
          h.lng,
        ).round();
        if (distM > safeRadius) continue;
        out.add(
          h.copyWith(
            distanceMeters: distM,
            distanceKm: double.parse((distM / 1000.0).toStringAsFixed(2)),
          ),
        );
      } else {
        if (h.effectiveDistanceMeters > safeRadius) continue;
        out.add(h);
      }
    }

    out.sort((a, b) => a.effectiveDistanceMeters.compareTo(b.effectiveDistanceMeters));
    return out;
  }
}
