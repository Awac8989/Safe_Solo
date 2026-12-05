import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../models/user_model.dart';
import 'api_service.dart';
import 'notification_service.dart';
import 'phone_motion_guard.dart';

const _backgroundSafetyConfigKey = 'safesolo_background_safety_config_v1';

bool _automationEnabled(Map<String, dynamic> automation) {
  return _boolish(automation['geofenceAutoCheckin']) ||
      _boolish(automation['fallDetection']) ||
      _boolish(automation['shakeSos']);
}

bool _boolish(Object? value) {
  if (value is bool) {
    return value;
  }
  if (value is String) {
    return value.toLowerCase() == 'true';
  }
  if (value is num) {
    return value != 0;
  }
  return false;
}

bool _boolishOrDefault(Object? value, bool defaultValue) {
  if (value == null) {
    return defaultValue;
  }
  return _boolish(value);
}

class BackgroundSafetyService {
  BackgroundSafetyService._();

  static final BackgroundSafetyService instance = BackgroundSafetyService._();

  final FlutterBackgroundService _service = FlutterBackgroundService();
  bool _configured = false;

  bool get _isSupportedPlatform =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  Future<void> prepare({bool hasLocationPermission = false}) async {
    if (!_isSupportedPlatform) {
      return;
    }
    if (_configured) {
      return;
    }
    try {
      await _service.configure(
        androidConfiguration: AndroidConfiguration(
          onStart: _onStart,
          autoStart: false,
          isForegroundMode: true,
          notificationChannelId: 'safesolo_background_safety',
          initialNotificationTitle: 'SafeSolo đang bảo vệ nền',
          initialNotificationContent: 'Đang theo dõi geofence và tín hiệu an toàn',
          foregroundServiceNotificationId: 9071,
          foregroundServiceTypes: [
            AndroidForegroundType.dataSync,
            if (hasLocationPermission) AndroidForegroundType.location,
          ],
        ),
        iosConfiguration: IosConfiguration(
          autoStart: false,
          onForeground: _onIosForeground,
          onBackground: _onIosBackground,
        ),
      );
      _configured = true;
    } catch (_) {}
  }

  Future<void> updateFromState({
    required String? userId,
    required bool permissionsGranted,
    required bool appVisible,
    required bool enabled,
    required Map<String, dynamic> automation,
    Map<String, dynamic>? homeAnchor,
    required String languageCode,
  }) async {
    if (!_isSupportedPlatform) {
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _backgroundSafetyConfigKey,
      jsonEncode({
        'userId': userId,
        'permissionsGranted': permissionsGranted,
        'appVisible': appVisible,
        'enabled': enabled,
        'automation': automation,
        'homeAnchor': homeAnchor,
        'languageCode': languageCode,
      }),
    );

    final shouldRun =
        userId != null &&
        userId.isNotEmpty &&
        permissionsGranted &&
        enabled &&
        !appVisible &&
        _automationEnabled(automation);

    if (!shouldRun) {
      try {
        final running = await _service.isRunning();
        if (running) {
          _service.invoke('stopService');
        }
      } catch (_) {}
      return;
    }

    await prepare(hasLocationPermission: permissionsGranted);

    try {
      final running = await _service.isRunning();
      if (running) {
        _service.invoke('syncConfig');
      } else {
        await _service.startService();
      }
    } catch (_) {}
  }

  Future<void> stop() async {
    if (!_isSupportedPlatform) {
      return;
    }
    try {
      final running = await _service.isRunning();
      if (running) {
        _service.invoke('stopService');
      }
    } catch (_) {}
  }
}

class _BackgroundSafetyRuntime {
  _BackgroundSafetyRuntime(this._service);

  final ServiceInstance _service;
  final ApiService _api = ApiService();
  final NotificationService _notifications = NotificationService.instance;
  StreamSubscription<UserAccelerometerEvent>? _accelerometerSubscription;
  StreamSubscription<AccelerometerEvent>? _rawAccelerometerSubscription;
  StreamSubscription<GyroscopeEvent>? _gyroscopeSubscription;
  final PhoneMotionGuard _motionGuard = PhoneMotionGuard();
  Timer? _pollTimer;
  Map<String, dynamic> _config = const {};
  AppLocation? _homeAnchor;
  bool _wasOutsideHome = false;
  DateTime? _lastGeofenceCheckInAt;

  Future<void> start() async {
    await _notifications.initialize(requestPermission: false);
    await _loadConfigFromPrefs();
    _applyConfig(_config);
  }

  Future<void> _loadConfigFromPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final raw = prefs.getString(_backgroundSafetyConfigKey);
    if (raw == null || raw.isEmpty) {
      _config = const {};
      return;
    }
    try {
      _config = Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      _config = const {};
    }
  }

  void attachListeners() {
    _service.on('syncConfig').listen((_) async {
      await _loadConfigFromPrefs();
      _applyConfig(_config);
    });
    _service.on('stopService').listen((_) async {
      await dispose();
      _service.stopSelf();
    });
  }

  void _applyConfig(Map<String, dynamic> config) {
    final userId = (config['userId'] as String? ?? '').trim();
    final permissionsGranted = _boolish(config['permissionsGranted']);
    final appVisible = _boolish(config['appVisible']);
    final enabled = _boolishOrDefault(config['enabled'], true);
    final automation = Map<String, dynamic>.from(config['automation'] as Map? ?? const {});
    final homeAnchorRaw = config['homeAnchor'];
    _homeAnchor = homeAnchorRaw is Map<String, dynamic>
        ? AppLocation.fromJson(homeAnchorRaw)
        : homeAnchorRaw is Map
            ? AppLocation.fromJson(Map<String, dynamic>.from(homeAnchorRaw))
            : null;

    final shouldRun =
        userId.isNotEmpty &&
        permissionsGranted &&
        enabled &&
        !appVisible &&
        _automationEnabled(automation);

    if (!shouldRun) {
      _stopMonitors();
      return;
    }

    _startMonitors(automation, userId, config['languageCode'] as String? ?? 'vi');
  }

  void _startMonitors(
    Map<String, dynamic> automation,
    String userId,
    String languageCode,
  ) {
    _pollTimer ??= Timer.periodic(const Duration(seconds: 30), (_) {
      unawaited(_checkGeofence(automation, userId, languageCode));
    });
    unawaited(_checkGeofence(automation, userId, languageCode));

    final wantFall = _boolish(automation['fallDetection']);
    final wantShake = _boolish(automation['shakeSos']);
    final wantMotion = wantFall || wantShake;
    if (wantMotion && _accelerometerSubscription == null) {
      _motionGuard.reset();
      _accelerometerSubscription = userAccelerometerEventStream().listen(
        (event) => unawaited(_handleMotionEvent(event, automation, userId, languageCode)),
        onError: (_) {},
        cancelOnError: false,
      );
      if (wantFall) {
        _rawAccelerometerSubscription = accelerometerEventStream().listen(
          (event) => unawaited(_handleRawAccelerometerEvent(event, automation, userId, languageCode)),
          onError: (_) {},
          cancelOnError: false,
        );
        _gyroscopeSubscription = gyroscopeEventStream().listen(
          (event) {
            _motionGuard.ingestGyroscope(
              gxRad: event.x,
              gyRad: event.y,
              gzRad: event.z,
            );
          },
          onError: (_) {},
          cancelOnError: false,
        );
      }
    } else if (!wantMotion) {
      _accelerometerSubscription?.cancel();
      _accelerometerSubscription = null;
      _rawAccelerometerSubscription?.cancel();
      _rawAccelerometerSubscription = null;
      _gyroscopeSubscription?.cancel();
      _gyroscopeSubscription = null;
    }
  }

  void _stopMonitors() {
    _pollTimer?.cancel();
    _pollTimer = null;
    _accelerometerSubscription?.cancel();
    _accelerometerSubscription = null;
    _rawAccelerometerSubscription?.cancel();
    _rawAccelerometerSubscription = null;
    _gyroscopeSubscription?.cancel();
    _gyroscopeSubscription = null;
    _motionGuard.reset();
    _wasOutsideHome = false;
    _homeAnchor = null;
  }

  Future<void> _checkGeofence(
    Map<String, dynamic> automation,
    String userId,
    String languageCode,
  ) async {
    if (!_boolish(automation['geofenceAutoCheckin'])) {
      return;
    }
    final anchor = _homeAnchor;
    if (anchor == null) {
      return;
    }

    final enabled = await Geolocator.isLocationServiceEnabled();
    if (!enabled) {
      return;
    }

    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 8),
        ),
      );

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
          await _api.createDeviceSignal(
            userId: userId,
            signalType: 'GEOFENCE_HOME_ARRIVAL',
            payload: {
              'lat': position.latitude,
              'lng': position.longitude,
              'distanceMeters': distance.round(),
              'triggeredAt': now.toIso8601String(),
              'background': true,
            },
          );
          await _notifications.showHomeArrivalAutoCheckIn(
            isVietnamese: languageCode == 'vi',
          );
        }
      }
    } catch (_) {
      // Ignore background location failures and keep the service alive.
    }
  }

  Future<void> _dispatchBackgroundMotionTrigger(
    PhoneMotionTrigger trigger,
    String userId,
    String languageCode,
  ) async {
    final isShake = trigger.type == PhoneMotionAlertType.shakeSos;
    await _api.createDeviceSignal(
      userId: userId,
      signalType: isShake ? 'SHAKE_SOS' : 'FALL_DETECTED',
      payload: {
        'magnitude': trigger.peakLinearMs2,
        'peakTotalG': trigger.peakTotalG,
        'orientationDeltaDeg': trigger.orientationDeltaDeg,
        'stillnessRatio': trigger.stillnessRatio,
        'hadFreeFall': trigger.hadFreeFall,
        'reason': trigger.reason,
        'triggeredAt': trigger.timestamp.toIso8601String(),
        'background': true,
      },
    );
    if (isShake) {
      await _notifications.showShakeSosTriggered(
        isVietnamese: languageCode == 'vi',
      );
    } else {
      await _notifications.showFallDetected(
        isVietnamese: languageCode == 'vi',
      );
    }
  }

  Future<void> _handleRawAccelerometerEvent(
    AccelerometerEvent event,
    Map<String, dynamic> automation,
    String userId,
    String languageCode,
  ) async {
    if (!_boolish(automation['fallDetection'])) return;
    final trigger = _motionGuard.ingestTotalAccelerometer(
      ax: event.x,
      ay: event.y,
      az: event.z,
      fallDetectionEnabled: true,
    );
    if (trigger != null) {
      await _dispatchBackgroundMotionTrigger(trigger, userId, languageCode);
    }
  }

  Future<void> _handleMotionEvent(
    UserAccelerometerEvent event,
    Map<String, dynamic> automation,
    String userId,
    String languageCode,
  ) async {
    final sensitivity = (automation['shakeSensitivity'] as num?)?.toInt() ?? 3;
    final trigger = _motionGuard.ingestUserAccelerometer(
      ux: event.x,
      uy: event.y,
      uz: event.z,
      fallDetectionEnabled: _boolish(automation['fallDetection']),
      shakeSosEnabled: _boolish(automation['shakeSos']),
      shakeSensitivity: sensitivity,
    );
    if (trigger != null) {
      await _dispatchBackgroundMotionTrigger(trigger, userId, languageCode);
    }
  }

  Future<void> dispose() async {
    _stopMonitors();
  }
}

@pragma('vm:entry-point')
Future<bool> _onIosBackground(ServiceInstance service) async {
  DartPluginRegistrant.ensureInitialized();
  return true;
}

@pragma('vm:entry-point')
void _onIosForeground(ServiceInstance service) {}

@pragma('vm:entry-point')
void _onStart(ServiceInstance service) async {
  DartPluginRegistrant.ensureInitialized();
  final runtime = _BackgroundSafetyRuntime(service);
  runtime.attachListeners();
  await runtime.start();
}
