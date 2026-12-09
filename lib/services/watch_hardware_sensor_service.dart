import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'fall_fusion_engine.dart';
import 'pedometer_service.dart';
import 'solo_health_guardian_service.dart';
import 'stroke_defense_service.dart';
import 'watch_cpr_dsp_engine.dart';
import 'watch_sync_manager.dart';
import 'wear_os_service.dart';

/// Trạng thái hoạt động của cảm biến BioActive
enum BioActiveSensorState {
  uninitialized,
  measuring,
  calibrated,
  offWrist,
  unavailable,
}

/// ============================================================================
/// SAFESOLO - DỊCH VỤ CẢM BIẾN PHẦN CỨNG GALAXY WATCH 5 (SM-R900)
/// Đọc trực tiếp từ Android SensorManager & Wear Data Layer:
/// 1. Nhịp tim quang học BioActive PPG (Type 21) kèm lọc nhiễu EMA chuẩn xác
/// 2. Đếm bước chân phần cứng (Type 19 Step Counter & Type 18 Step Detector)
/// 3. Nồng độ oxy hòa tan trong máu SpO2 (Type 65545 / 38 / Samsung Vendor)
/// 4. Cảm biến nhận diện tháo đồng hồ (Type 34 Off-body Detect)
/// 5. Gia tốc kế 3 trục thật (Type 1 Accelerometer) -> Bộ lọc Fusion 3 pha
/// 6. Cầu nối Wear OS Data Layer (MessageClient / DataClient Bluetooth) + Tile Sync
/// ============================================================================
class WatchHardwareSensorService extends ChangeNotifier {
  WatchHardwareSensorService._();
  static final WatchHardwareSensorService instance = WatchHardwareSensorService._();

  static const MethodChannel _methodChannel =
      MethodChannel('com.example.safesolo/watch_native');
  static const EventChannel _eventChannel =
      EventChannel('com.example.safesolo/watch_sensors');

  StreamSubscription<dynamic>? _sensorStreamSub;

  // Trạng thái phần cứng thiết bị
  bool _isHardwareAvailable = false;
  bool _isSamsungWatch5 = false;
  bool _isSmR900 = false;
  String _deviceModel = 'Samsung Galaxy Watch 5 (SM-R900)';
  String _deviceManufacturer = 'Samsung';
  BioActiveSensorState _sensorState = BioActiveSensorState.uninitialized;

  // Dữ liệu sinh tồn thời gian thực (đã qua xử lý chuẩn hóa)
  int? _heartRate;
  int? _rawHeartRate;
  double? _emaHeartRate;
  int _heartRateAccuracy = 3;

  int _steps = 0;
  int? _dailyStepBaseline;
  int? _rawCumulativeSteps;

  int? _spO2;
  final List<int> _spO2Buffer = [];

  int _batteryLevel = 0;
  bool _isOffWrist = false;
  DateTime? _lastReadingTime;
  bool _backgroundSensorServiceStarted = false;
  bool _initialized = false;
  double _compassHeadingDeg = 0.0;
  final StreamController<double> _rotaryScrollController = StreamController<double>.broadcast();
  final StreamController<DateTime> _doubleTwistController = StreamController<DateTime>.broadcast();

  bool get _isWatchDevice =>
      _isSamsungWatch5 || _isSmR900 || WatchSyncManager.instance.isRunningOnWatch;

  // Getters
  bool get isHardwareAvailable => _isHardwareAvailable;
  bool get isSamsungWatch5 => _isSamsungWatch5;
  bool get isSmR900 => _isSmR900;
  String get deviceModel => _deviceModel;
  String get deviceManufacturer => _deviceManufacturer;
  BioActiveSensorState get sensorState => _sensorState;

  int? get heartRate => _heartRate;
  int? get rawHeartRate => _rawHeartRate;
  double? get emaHeartRate => _emaHeartRate;
  int get heartRateAccuracy => _heartRateAccuracy;
  int get steps => _steps;
  int? get rawCumulativeSteps => _rawCumulativeSteps;
  int? get spO2 => _spO2;
  int get batteryLevel => _batteryLevel;
  bool get isOffWrist => _isOffWrist;
  DateTime? get lastReadingTime => _lastReadingTime;
  bool get backgroundSensorServiceStarted => _backgroundSensorServiceStarted;
  double get compassHeadingDeg => _compassHeadingDeg;
  Stream<double> get rotaryScrollStream => _rotaryScrollController.stream;
  Stream<DateTime> get doubleTwistStream => _doubleTwistController.stream;

  /// Bật và kết nối với các cảm biến phần cứng của đồng hồ SM-R900 + Cầu nối Wear Data Layer trên Phone
  Future<void> initialize() async {
    if (WatchSyncManager.kIsTesting || kIsWeb || !Platform.isAndroid) {
      _sensorState = BioActiveSensorState.unavailable;
      return;
    }
    if (_initialized) {
      await WatchSyncManager.instance.refreshWearConnectedNodes();
      return;
    }
    _initialized = true;

    try {
      // 1. Lấy thông tin phần cứng thiết bị
      final Map<dynamic, dynamic>? info =
          await _methodChannel.invokeMethod<Map<dynamic, dynamic>>('getDeviceInfo');

      if (info != null) {
        final model = (info['model'] as String? ?? '').toUpperCase();
        final manufacturer = (info['manufacturer'] as String? ?? '').toUpperCase();
        final isWatch = info['isWatch'] as bool? ?? false;
        final isSmR900Flag = info['isSmR900'] == true;
        final hwDeviceId = info['hardwareDeviceId'] as String?;
        final smR900Match = model.contains('SM-R900') ||
            model.contains('WATCH5') ||
            isSmR900Flag;

        _isSmR900 = smR900Match;
        _isSamsungWatch5 = smR900Match || (manufacturer.contains('SAMSUNG') && isWatch);
        _deviceModel = smR900Match
            ? 'Samsung Galaxy Watch 5 (SM-R900)'
            : (info['model'] as String? ?? 'Wear OS Device');
        _deviceManufacturer = info['manufacturer'] as String? ?? 'Samsung';
        _isHardwareAvailable = isWatch || smR900Match;

        if (isWatch || smR900Match) {
          WatchSyncManager.instance.configureHardwareIdentity(
            deviceId: (hwDeviceId != null && hwDeviceId.isNotEmpty) ? hwDeviceId : 'watch_r900_local',
            deviceModel: _deviceModel,
            isWatch: true,
          );
          await startWatchBackgroundService();
        }

        debugPrint('[WatchHardwareSensorService] Khởi tạo thiết bị: $_deviceModel (isWatch=$isWatch, SM-R900=$smR900Match, hwId=$hwDeviceId)');
      }

      WatchSyncManager.instance.registerWearBridgeHandlers(
        sender: (path, payloadJson) => sendWearDataLayerMessage(path: path, payloadJson: payloadJson),
        nodeFinder: getWearConnectedNodes,
        tileSync: ({deviceId, pairedUserId, userName, isPaired, nextDeadline}) =>
            syncSnapshotToWatchTile(
              deviceId: deviceId,
              pairedUserId: pairedUserId,
              userName: userName,
              isPaired: isPaired,
              nextDeadline: nextDeadline,
            ),
        nativeTokenSaver: saveNativeWatchAuthToken,
        nativeTokenReader: getNativeWatchAuthToken,
        wearConfigSync: syncWearServerConfig,
      );
      WatchSyncManager.instance.setNativeSensitivityPersister((code) async {
        final profile = code == 'ELDERLY_HIGH'
            ? FallSensitivityProfile.elderlyHigh
            : (code == 'SPORT_STRICT'
                ? FallSensitivityProfile.sportStrict
                : FallSensitivityProfile.standard);
        await setNativeFallSensitivity(profile);
      });

      // 2. Chỉ xin quyền & đọc pin/cảm biến đồng hồ khi đang chạy trên Watch thật
      if (_isWatchDevice) {
        await _methodChannel.invokeMethod('requestSensorPermissions');
        final bat = await _methodChannel.invokeMethod<int>('getBatteryLevel');
        if (bat != null && bat > 0) {
          _batteryLevel = bat;
        }
        final dailyState = await getNativeDailyStepsState();
        final nativeSteps = (dailyState['steps'] as num?)?.toInt() ?? 0;
        if (nativeSteps > _steps) {
          _steps = nativeSteps;
        }
        unawaited(fetchHardwareSensorInventory());
      }

      // 4. Bắt đầu lắng nghe EventChannel (Watch: cảm biến + BT; Phone: cầu nối Wear Data Layer BT)
      _startSensorStream();
      // Kiểm tra các Wear Node Bluetooth đã ghép sẵn
      await WatchSyncManager.instance.refreshWearConnectedNodes();
      if (_isWatchDevice) {
        final nativeToken = await getNativeWatchAuthToken();
        if (nativeToken != null &&
            nativeToken.isNotEmpty &&
            (WatchSyncManager.instance.watchAuthToken == null ||
                WatchSyncManager.instance.watchAuthToken!.isEmpty)) {
          WatchSyncManager.instance.setWatchAuthToken(nativeToken);
        }
      }
    } catch (e) {
      _initialized = false;
      debugPrint('[WatchHardwareSensorService] Thiết bị không hỗ trợ Native SensorChannel: $e');
      _isHardwareAvailable = false;
      _sensorState = BioActiveSensorState.unavailable;
    }
  }

  Future<void> saveNativeWatchAuthToken(String? token) async {
    if (WatchSyncManager.kIsTesting || kIsWeb || !Platform.isAndroid) return;
    try {
      await _methodChannel.invokeMethod('saveWatchAuthToken', {
        'token': token ?? '',
      });
    } catch (_) {}
  }

  Future<String?> getNativeWatchAuthToken() async {
    if (WatchSyncManager.kIsTesting || kIsWeb || !Platform.isAndroid) return null;
    try {
      final raw = await _methodChannel.invokeMethod<String>('getWatchAuthToken');
      final clean = raw?.trim();
      return (clean != null && clean.isNotEmpty) ? clean : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> syncWearServerConfig({
    required String backendBaseUrl,
    String? watchAuthToken,
    String? deviceId,
    String? userId,
  }) async {
    if (WatchSyncManager.kIsTesting || kIsWeb || !Platform.isAndroid) return;
    try {
      await _methodChannel.invokeMethod('syncWearServerConfig', {
        'backendBaseUrl': backendBaseUrl,
        if (watchAuthToken != null && watchAuthToken.isNotEmpty) 'watchAuthToken': watchAuthToken,
        if (deviceId != null && deviceId.isNotEmpty) 'deviceId': deviceId,
        if (userId != null && userId.isNotEmpty) 'userId': userId,
      });
    } catch (_) {}
  }

  /// Quét danh sách cảm biến phần cứng thật trên máy Watch 5 (không giả lập)
  Future<Map<String, dynamic>> fetchHardwareSensorInventory() async {
    if (WatchSyncManager.kIsTesting || kIsWeb || !Platform.isAndroid) {
      return const {};
    }
    try {
      final raw = await _methodChannel.invokeMethod<dynamic>('getWatchHardwareSensorInventory');
      if (raw is Map) {
        final inventory = Map<String, dynamic>.from(raw);
        SoloHealthGuardianService.instance.updateSensorInventory(inventory);
        if (_isSamsungWatch5 || _isSmR900 || WatchSyncManager.instance.isRunningOnWatch) {
          WatchSyncManager.instance.emitSensorInventorySync(inventory);
        }
        return inventory;
      }
    } catch (e) {
      debugPrint('[WatchHardwareSensorService] Sensor inventory probe skipped: $e');
    }
    return const {};
  }

  Future<void> setNativeFallSensitivity(FallSensitivityProfile profile) async {
    FallFusionEngine.instance.setSensitivityProfile(profile);
    if (WatchSyncManager.kIsTesting || kIsWeb || !Platform.isAndroid) return;
    try {
      await _methodChannel.invokeMethod('setWatchFallSensitivity', {
        'profile': FallFusionEngine.instance.sensitivityApiCode,
      });
    } catch (_) {}
  }

  Future<void> syncNativeMedications(String medicationsJson) async {
    if (WatchSyncManager.kIsTesting || kIsWeb || !Platform.isAndroid) return;
    try {
      await _methodChannel.invokeMethod('syncWatchMedications', {
        'medicationsJson': medicationsJson,
      });
    } catch (_) {}
  }

  /// Khởi động WatchSensorForegroundService chạy độc lập khi Watch tắt màn hình
  Future<bool> startWatchBackgroundService() async {
    if (WatchSyncManager.kIsTesting || kIsWeb || !Platform.isAndroid) return false;
    try {
      final ok = await _methodChannel.invokeMethod<bool>('startWatchBackgroundService') ?? false;
      _backgroundSensorServiceStarted = ok;
      notifyListeners();
      return ok;
    } catch (_) {
      return false;
    }
  }

  /// Gửi gói tin SSWP qua cầu nối Wear OS Data Layer (MessageClient Bluetooth < 100ms)
  Future<Map<String, dynamic>> sendWearDataLayerMessage({
    String path = '/safesolo/packet',
    required String payloadJson,
  }) async {
    if (WatchSyncManager.kIsTesting || kIsWeb || !Platform.isAndroid) {
      return const {'sent': false, 'nodeCount': 0};
    }
    try {
      final raw = await _methodChannel.invokeMethod<Map<dynamic, dynamic>>(
        'sendWearMessage',
        {'path': path, 'payloadJson': payloadJson},
      );
      if (raw != null) {
        return Map<String, dynamic>.from(raw);
      }
    } catch (e) {
      debugPrint('[WatchHardwareSensorService] sendWearMessage error: $e');
    }
    return const {'sent': false, 'nodeCount': 0};
  }

  Future<Map<String, dynamic>> sendWearHandshake(String payloadJson) async {
    if (WatchSyncManager.kIsTesting || kIsWeb || !Platform.isAndroid) {
      return const {'sent': false, 'nodeCount': 0};
    }
    try {
      final raw = await _methodChannel.invokeMethod<Map<dynamic, dynamic>>(
        'sendWearHandshake',
        {'payloadJson': payloadJson},
      );
      if (raw != null) return Map<String, dynamic>.from(raw);
    } catch (_) {}
    return const {'sent': false, 'nodeCount': 0};
  }

  Future<Map<String, dynamic>> getNativeDailyStepsState() async {
    if (WatchSyncManager.kIsTesting || kIsWeb || !Platform.isAndroid) {
      return const {};
    }
    try {
      final raw = await _methodChannel.invokeMethod<Map<dynamic, dynamic>>('getDailyStepsState');
      if (raw != null) return Map<String, dynamic>.from(raw);
    } catch (_) {}
    return const {};
  }

  Future<void> setNativeDailyStepGoal(int goal) async {
    if (WatchSyncManager.kIsTesting || kIsWeb || !Platform.isAndroid) return;
    try {
      await _methodChannel.invokeMethod('setDailyStepGoal', {'goal': goal});
    } catch (_) {}
  }

  /// Liệt kê các thiết bị Wear OS đang kết nối Bluetooth trực tiếp
  Future<List<Map<String, dynamic>>> getWearConnectedNodes() async {
    if (WatchSyncManager.kIsTesting || kIsWeb || !Platform.isAndroid) {
      return const [];
    }
    try {
      final raw = await _methodChannel.invokeMethod<List<dynamic>>('getWearConnectedNodes');
      if (raw != null) {
        return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      }
    } catch (_) {}
    return const [];
  }

  /// Đồng bộ dữ liệu mới nhất sang Wear OS Tile & DataClient
  Future<void> syncSnapshotToWatchTile({
    String? deviceId,
    String? pairedUserId,
    String? userName,
    bool? isPaired,
    DateTime? nextDeadline,
  }) async {
    if (WatchSyncManager.kIsTesting || kIsWeb || !Platform.isAndroid) return;
    try {
      final guardian = SoloHealthGuardianService.instance;
      final stroke = StrokeDefenseService.instance;
      await _methodChannel.invokeMethod('syncWatchSnapshotToTile', {
        if (_heartRate != null) 'heartRate': _heartRate,
        if (_spO2 != null) 'spO2': _spO2,
        'battery': _batteryLevel,
        'steps': _steps,
        'isOffWrist': _isOffWrist,
        'svmG': FallFusionEngine.instance.currentSvmG,
        'fusionPhase': FallFusionEngine.instance.phaseApiCode,
        if (stroke.rmssdMs > 0) 'hrvRmssdMs': stroke.rmssdMs,
        if (stroke.stressScore > 0) 'stressScore': stroke.stressScore,
        if (guardian.skinTempC != null) 'skinTempC': guardian.skinTempC,
        if (guardian.pressureHpa > 0) 'pressureHpa': guardian.pressureHpa,
        'irregularRhythm': stroke.isAfibDetected,
        if (deviceId != null) 'deviceId': deviceId,
        if (pairedUserId != null) 'pairedUserId': pairedUserId,
        if (userName != null) 'userName': userName,
        if (isPaired != null) 'isPaired': isPaired,
        if (nextDeadline != null) 'nextDeadlineMs': nextDeadline.millisecondsSinceEpoch,
      });
    } catch (_) {}
  }

  /// Nhóm 34: Bật/tắt chế độ gia tốc kế 50Hz (SENSOR_DELAY_GAME) khi Hiệp sĩ đang ép tim CPR
  Future<void> setWatchCprHighRateMode(bool enabled) async {
    if (WatchSyncManager.kIsTesting || kIsWeb || !Platform.isAndroid) return;
    try {
      await _methodChannel.invokeMethod('setWatchCprHighRateMode', {'enabled': enabled});
    } catch (_) {}
  }

  /// Nhóm 34: Phát mẫu rung Haptic đặc trưng theo nghiệp vụ trên Galaxy Watch 5
  Future<void> triggerWatchHapticPattern(String pattern) async {
    if (WatchSyncManager.kIsTesting || kIsWeb || !Platform.isAndroid) return;
    try {
      await _methodChannel.invokeMethod('triggerWatchHapticPattern', {'pattern': pattern});
    } catch (_) {}
  }

  /// Nhóm 34: Lấy 1 điểm GPS thật từ GNSS nội bộ đồng hồ khi phát SOS/Thiên tai độc lập
  Future<Map<String, double>?> getWatchSingleFixLocation() async {
    if (WatchSyncManager.kIsTesting || kIsWeb || !Platform.isAndroid) return null;
    try {
      final raw = await _methodChannel.invokeMethod('getWatchSingleFixLocation');
      if (raw is Map) {
        final lat = (raw['lat'] as num?)?.toDouble();
        final lng = (raw['lng'] as num?)?.toDouble();
        if (lat != null && lng != null && (lat != 0 || lng != 0)) {
          return {'lat': lat, 'lng': lng};
        }
      }
    } catch (_) {}
    return null;
  }

  void _startSensorStream() {
    _sensorStreamSub?.cancel();
    _sensorState = BioActiveSensorState.measuring;
    notifyListeners();

    try {
      _sensorStreamSub = _eventChannel.receiveBroadcastStream().listen(
        _onSensorEvent,
        onError: (err) {
          debugPrint('[WatchHardwareSensorService] Stream error: $err');
          _sensorState = BioActiveSensorState.unavailable;
          notifyListeners();
        },
      );
    } catch (e) {
      debugPrint('[WatchHardwareSensorService] Không thể kết nối EventChannel: $e');
    }
  }

  void _onSensorEvent(dynamic event) {
    if (event is! Map) return;
    final map = Map<String, dynamic>.from(event);
    final type = map['sensorType'] as String?;
    _lastReadingTime = DateTime.now();

    switch (type) {
      case 'HEART_RATE':
        if (!_isWatchDevice) break;
        _processHeartRate(
          rawBpm: map['value'] as int? ?? 0,
          accuracy: map['accuracy'] as int? ?? 3,
        );
        break;

      case 'HEART_RATE_ACCURACY':
        if (!_isWatchDevice) break;
        _heartRateAccuracy = map['accuracy'] as int? ?? 3;
        notifyListeners();
        break;

      case 'STEP_COUNTER':
        if (!_isWatchDevice) break;
        if (map.containsKey('rawValue')) {
          _rawCumulativeSteps = map['rawValue'] as int?;
          final daily = map['value'] as int? ?? 0;
          if (daily >= 0 && daily < 200000) {
            _steps = daily;
            _syncToSubsystems();
            notifyListeners();
          }
        } else {
          _processCumulativeSteps(map['value'] as int? ?? 0);
        }
        break;

      case 'STEP_DETECTOR':
        if (!_isWatchDevice) break;
        // Chỉ dùng STEP_DETECTOR cho cadence & tự hủy ngã (không cộng trùng với STEP_COUNTER)
        FallFusionEngine.instance.ingestStepDetected();
        PedometerService.instance.recordWatchCadenceStep();
        break;

      case 'SPO2':
        if (!_isWatchDevice) break;
        _processSpO2(
          rawSpo2: map['value'] as int? ?? 0,
          accuracy: map['accuracy'] as int? ?? 3,
        );
        break;

      case 'OFFBODY':
        if (!_isWatchDevice) break;
        _processOffBody(map['isOffWrist'] as bool? ?? false);
        break;

      case 'BATTERY':
        if (!_isWatchDevice) break;
        final bat = map['level'] as int? ?? _batteryLevel;
        if (bat > 0 && bat <= 100) {
          _batteryLevel = bat;
          _syncToSubsystems();
          notifyListeners();
        }
        break;

      case 'FALL_COUNTDOWN_STARTED':
      case 'FALL_FUSION_CANCELLED':
        if (!_isWatchDevice) break;
        WatchSyncManager.instance.handleNativeWearBridgeEvent(map);
        break;

      case 'CPR_ACCEL_Z':
        final cAx = (map['axG'] as num?)?.toDouble() ?? 0.0;
        final cAy = (map['ayG'] as num?)?.toDouble() ?? 0.0;
        final cAz = (map['azG'] as num?)?.toDouble() ?? 1.0;
        final cTs = (map['timestamp'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch;
        WatchCprDspEngine.instance.ingestAccelerometerSample(
          axG: cAx,
          ayG: cAy,
          azG: cAz,
          timestampMs: cTs,
        );
        break;

      case 'ROTARY_SCROLL':
        final delta = (map['delta'] as num?)?.toDouble() ?? 0.0;
        if (delta != 0.0) {
          _rotaryScrollController.add(delta);
        }
        break;

      case 'WRIST_DOUBLE_TWIST':
        _doubleTwistController.add(DateTime.now());
        break;

      case 'ACCELEROMETER':
        final axG = (map['axG'] as num?)?.toDouble() ?? 0.0;
        final ayG = (map['ayG'] as num?)?.toDouble() ?? 0.0;
        final azG = (map['azG'] as num?)?.toDouble() ?? 1.0;
        if (_isSamsungWatch5 || _isSmR900 || WatchSyncManager.instance.isRunningOnWatch) {
          FallFusionEngine.instance.ingestAccelerometer(
            axG: axG,
            ayG: ayG,
            azG: azG,
          );
          StrokeDefenseService.instance.ingestWatchAccelerometer(
            axG: axG,
            ayG: ayG,
            azG: azG,
          );
          if (WatchCprDspEngine.instance.isActive) {
            WatchCprDspEngine.instance.ingestAccelerometerSample(
              axG: axG,
              ayG: ayG,
              azG: azG,
              timestampMs: (map['timestamp'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch,
            );
          }
        }
        break;

      case 'GYROSCOPE':
        final gx = (map['gxRad'] as num?)?.toDouble() ?? 0.0;
        final gy = (map['gyRad'] as num?)?.toDouble() ?? 0.0;
        final gz = (map['gzRad'] as num?)?.toDouble() ?? 0.0;
        final omegaDeg = (map['omegaDegPerSec'] as num?)?.toDouble() ?? 0.0;
        if (_isSamsungWatch5 || _isSmR900 || WatchSyncManager.instance.isRunningOnWatch) {
          FallFusionEngine.instance.ingestGyroscope(gxRad: gx, gyRad: gy, gzRad: gz);
          StrokeDefenseService.instance.ingestWatchGyroscope(omegaDeg);
        }
        break;

      case 'BAROMETER':
        final hpa = (map['pressureHpa'] as num?)?.toDouble() ?? 0.0;
        final altM = (map['altitudeMeters'] as num?)?.toDouble() ?? 0.0;
        if (hpa > 0) {
          SoloHealthGuardianService.instance.updateBarometer(
            pressureHpa: hpa,
            altitudeMeters: altM,
          );
          if (_isSamsungWatch5 || _isSmR900 || WatchSyncManager.instance.isRunningOnWatch) {
            FallFusionEngine.instance.ingestBarometer(
              pressureHpa: hpa,
              altitudeMeters: altM,
            );
          }
        }
        break;

      case 'ORIENTATION':
        final pitch = (map['pitchDeg'] as num?)?.toDouble() ?? 0.0;
        final roll = (map['rollDeg'] as num?)?.toDouble() ?? 0.0;
        final yaw = (map['yawDeg'] as num?)?.toDouble();
        if (yaw != null) {
          _compassHeadingDeg = (yaw % 360 + 360) % 360;
        }
        if (_isSamsungWatch5 || _isSmR900 || WatchSyncManager.instance.isRunningOnWatch) {
          FallFusionEngine.instance.ingestOrientation(pitchDeg: pitch, rollDeg: roll);
          StrokeDefenseService.instance.ingestWatchOrientation(pitchDeg: pitch, rollDeg: roll);
        }
        break;

      case 'HEART_BEAT':
        if (!_isWatchDevice) break;
        final ibiMs = (map['ibiMs'] as num?)?.toDouble() ?? 0.0;
        if (ibiMs >= 300 && ibiMs <= 1800 && !_isOffWrist) {
          StrokeDefenseService.instance.ingestRealBeatIntervalMs(
            ibiMs,
            source: 'TYPE_HEART_BEAT',
          );
        }
        break;

      case 'SKIN_TEMP':
        if (!_isWatchDevice) break;
        final tempC = (map['tempC'] as num?)?.toDouble() ?? 0.0;
        if (tempC >= 24.0 && tempC <= 44.0) {
          SoloHealthGuardianService.instance.updateSkinTemp(tempC);
        }
        break;

      case 'WEAR_MESSAGE':
      case 'WEAR_TILE_ACTION':
      case 'WEAR_LAUNCH_ACTION':
      case 'AUTO_HANDSHAKE_RECEIVED':
      case 'WATCH_AUTH_REFRESH_REQUIRED':
      case 'WATCH_AUTH_TOKEN_SYNCED':
        WatchSyncManager.instance.handleNativeWearBridgeEvent(map);
        break;
    }
  }

  /// Thuật toán lọc nhịp tim chuẩn y tế (EMA Filter & Accuracy Validation)
  void _processHeartRate({required int rawBpm, required int accuracy}) {
    if (_isOffWrist) {
      _heartRate = null;
      _rawHeartRate = 0;
      _sensorState = BioActiveSensorState.offWrist;
      FallFusionEngine.instance.updateVitals(heartRate: 0, spO2: _spO2, isOffWrist: true);
      notifyListeners();
      return;
    }

    _rawHeartRate = rawBpm;
    _heartRateAccuracy = accuracy;

    if (rawBpm < 35 || rawBpm > 220) {
      _sensorState = BioActiveSensorState.measuring;
      notifyListeners();
      return;
    }

    if (accuracy == 0) {
      _sensorState = BioActiveSensorState.measuring;
    } else {
      _sensorState = BioActiveSensorState.calibrated;
    }

    if (_emaHeartRate == null) {
      _emaHeartRate = rawBpm.toDouble();
    } else {
      _emaHeartRate = (0.35 * rawBpm) + (0.65 * _emaHeartRate!);
    }
    _heartRate = _emaHeartRate!.round();
    FallFusionEngine.instance.updateVitals(
      heartRate: _heartRate,
      spO2: _spO2,
      isOffWrist: _isOffWrist,
    );
    StrokeDefenseService.instance.ingestHeartRateBpm(_heartRate!);
    SoloHealthGuardianService.instance.evaluateVitalsSample(
      heartRate: _heartRate!,
      isOffWrist: _isOffWrist,
      wristSmaG: StrokeDefenseService.instance.leftWrist.sma,
    );
    _syncToSubsystems();
    notifyListeners();
  }

  /// Thuật toán đếm bước chân chuẩn (Tự động trừ mốc đầu ngày)
  void _processCumulativeSteps(int rawSteps) {
    _rawCumulativeSteps = rawSteps;
    if (_dailyStepBaseline == null || _dailyStepBaseline! > rawSteps) {
      _dailyStepBaseline = rawSteps;
    }

    final todaySteps = rawSteps - _dailyStepBaseline!;
    if (todaySteps >= 0 && todaySteps < 200000) {
      _steps = todaySteps;
      _syncToSubsystems();
      notifyListeners();
    }
  }

  void _processStepDetector() {
    _steps++;
    _syncToSubsystems();
    notifyListeners();
  }

  /// Thuật toán lọc SpO2 chuẩn y tế (Median Filter 5 mẫu chống nhiễu quang học)
  void _processSpO2({required int rawSpo2, required int accuracy}) {
    if (_isOffWrist) {
      _spO2 = null;
      _sensorState = BioActiveSensorState.offWrist;
      FallFusionEngine.instance.updateVitals(heartRate: _heartRate, spO2: 0, isOffWrist: true);
      notifyListeners();
      return;
    }

    if (rawSpo2 < 70 || rawSpo2 > 100) return;

    _spO2Buffer.add(rawSpo2);
    if (_spO2Buffer.length > 5) {
      _spO2Buffer.removeAt(0);
    }

    final sorted = List<int>.from(_spO2Buffer)..sort();
    final median = sorted[sorted.length ~/ 2];

    _spO2 = median;
    _sensorState = BioActiveSensorState.calibrated;
    FallFusionEngine.instance.updateVitals(
      heartRate: _heartRate,
      spO2: _spO2,
      isOffWrist: _isOffWrist,
    );
    _syncToSubsystems();
    notifyListeners();
  }

  /// Xử lý sự kiện tháo/đeo đồng hồ
  void _processOffBody(bool off) {
    _isOffWrist = off;
    if (off) {
      _sensorState = BioActiveSensorState.offWrist;
      _heartRate = null;
      _spO2 = null;
    } else {
      _sensorState = BioActiveSensorState.measuring;
    }
    FallFusionEngine.instance.updateVitals(
      heartRate: _heartRate,
      spO2: _spO2,
      isOffWrist: off,
    );
    _syncToSubsystems();
    notifyListeners();
  }

  void _syncToSubsystems() {
    if (!_isWatchDevice && !WatchSyncManager.kIsTesting) return;
    WearOsService.instance.updateMetrics(
      heartRate: _heartRate,
      spO2: _spO2,
      steps: _steps,
      battery: _batteryLevel,
      isOffWrist: _isOffWrist,
      broadcast: true,
    );

    PedometerService.instance.updateFromWatch(
      steps: _steps,
      heartRate: _heartRate ?? PedometerService.instance.heartRate,
      spO2: _spO2 ?? PedometerService.instance.spO2,
      battery: _batteryLevel,
      isOffWrist: _isOffWrist,
    );

    unawaited(syncSnapshotToWatchTile(
      deviceId: WatchSyncManager.instance.deviceId,
      pairedUserId: WatchSyncManager.instance.pairedUserId,
      isPaired: WatchSyncManager.instance.isPaired,
    ));
  }

  @visibleForTesting
  void testSetVitals({
    int? heartRate,
    int? steps,
    int? spO2,
    int? battery,
    bool? isOffWrist,
  }) {
    _isSmR900 = true;
    _isHardwareAvailable = true;
    if (isOffWrist != null) _processOffBody(isOffWrist);
    if (heartRate != null) _processHeartRate(rawBpm: heartRate, accuracy: 3);
    if (steps != null) _steps = steps;
    if (spO2 != null) _processSpO2(rawSpo2: spO2, accuracy: 3);
    if (battery != null) _batteryLevel = battery;
    _syncToSubsystems();
    notifyListeners();
  }

  @override
  void dispose() {
    _sensorStreamSub?.cancel();
    super.dispose();
  }
}
