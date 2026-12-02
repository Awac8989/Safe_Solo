import 'dart:async';

import 'package:geolocator/geolocator.dart';

class ResolvedLocation {
  const ResolvedLocation({
    required this.lat,
    required this.lng,
    required this.isFresh,
  });

  final double lat;
  final double lng;
  final bool isFresh;

  /// True khi có tọa độ GPS thật (mới đo hoặc tọa độ thật gần nhất), False khi chưa định vị được
  bool get hasRealFix => isFresh || (lat != 0.0 || lng != 0.0);
}

class LocationService {
  static const _lookupTimeout = Duration(seconds: 6);
  // Tuyệt đối không dùng tọa độ giả Quận 1 (10.7765, 106.7009) để tránh dẫn cứu hộ sai địa chỉ
  static const _unavailableLat = 0.0;
  static const _unavailableLng = 0.0;

  Future<ResolvedLocation> getBestEffortLocation({
    double? fallbackLat,
    double? fallbackLng,
  }) async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      return _fallbackLocation(
        fallbackLat: fallbackLat,
        fallbackLng: fallbackLng,
      );
    }

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      return _fallbackLocation(
        fallbackLat: fallbackLat,
        fallbackLng: fallbackLng,
      );
    }

    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: _lookupTimeout,
        ),
      );

      return ResolvedLocation(
        lat: position.latitude,
        lng: position.longitude,
        isFresh: true,
      );
    } on TimeoutException {
      return _fallbackToLastKnown(
        fallbackLat: fallbackLat,
        fallbackLng: fallbackLng,
      );
    } catch (_) {
      return _fallbackToLastKnown(
        fallbackLat: fallbackLat,
        fallbackLng: fallbackLng,
      );
    }
  }

  ResolvedLocation _fallbackLocation({
    double? fallbackLat,
    double? fallbackLng,
  }) {
    final hasSaved = fallbackLat != null &&
        fallbackLng != null &&
        (fallbackLat != 0.0 || fallbackLng != 0.0);
    return ResolvedLocation(
      lat: hasSaved ? fallbackLat : _unavailableLat,
      lng: hasSaved ? fallbackLng : _unavailableLng,
      isFresh: false,
    );
  }

  Future<ResolvedLocation> _fallbackToLastKnown({
    double? fallbackLat,
    double? fallbackLng,
  }) async {
    final lastKnown = await Geolocator.getLastKnownPosition();
    if (lastKnown != null) {
      return ResolvedLocation(
        lat: lastKnown.latitude,
        lng: lastKnown.longitude,
        isFresh: false,
      );
    }

    return _fallbackLocation(
      fallbackLat: fallbackLat,
      fallbackLng: fallbackLng,
    );
  }
}
