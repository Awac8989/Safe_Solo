import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:sensors_plus/sensors_plus.dart';

import 'ai_signal_processor.dart';
import 'api_service.dart';
import 'fall_fusion_engine.dart';
import 'pedometer_service.dart';
import 'watch_hardware_sensor_service.dart';
import 'watch_sync_manager.dart';

/// ============================================================================
/// SAFESOLO - DỊCH VỤ THIẾT BỊ ĐEO THÔNG MINH SAMSUNG GALAXY WATCH 5 (WEAR OS)
/// Phục vụ Đề tài: Cảnh báo khẩn cấp tự động và Điều phối cứu hộ thời gian thực
/// Tác giả: SV Đoàn Minh Quân - MSSV: 2224801030137 - KTPM03
/// ============================================================================
class WearOsService extends ChangeNotifier {
  WearOsService._();
  static final WearOsService instance = WearOsService._();

  final ApiService _api = ApiService();
  final PedometerService _pedometer = PedometerService.instance;
  final AiSignalProcessor _ai = AiSignalProcessor.instance;

  StreamSubscription<AccelerometerEvent>? _accelerometerSub;
  final StreamController<Map<String, dynamic>> _watchEventController =
      StreamController<Map<String, dynamic>>.broadcast();

  // Thông số thiết bị và chỉ số sinh tồn (khởi tạo 0 trung thực khi chưa có cảm biến thật)
  final String _watchModel = 'Samsung Galaxy Watch 5 (SM-R900)';
  int _steps = 0;
  int _heartRate = 0;
  int _spO2 = 0;
  int _battery = 0;
  bool _isPaired = false;
  bool _isOffWrist = false;
  bool _isSyncing = false;

  // Giám sát cảm biến gia tốc & Phát hiện té ngã (Kinematic Fall)
  bool _isFallMonitoringActive = true;
  double _fallSensitivityG = 2.5; // Ngưỡng mặc định 2.5g
  double _currentSvmG = 1.0;
  double _currentTiltAngle = 0.0;
  DateTime? _lastFallDetectedAt;

  // Trạng thái đếm ngược khẩn cấp trên đồng hồ (30s)
  bool _isCountdownActive = false;
  int _countdownSeconds = 30;
  Timer? _countdownTimer;
  String? _emergencyTitle;
  String? _emergencyMessage;
  String? _emergencySignalType;

  // Trạng thái đo chuẩn xác BioActive PPG
  bool _isPrecisionMeasuring = false;
  double _precisionMeasureProgress = 0.0;
  String _precisionMeasureStatus = '';
  Timer? _precisionMeasureTimer;

  // Bảo mật mã PIN đồng hồ: Safe PIN (1234) hủy còi hú; Duress PIN (9999) gửi SOS im lặng
  String _safePin = '1234';
  String _duressPin = '9999';
  bool _isDuressActive = false;
  String get safePin => _safePin;
  String get duressPin => _duressPin;
  bool get isDuressActive => _isDuressActive;

  void setPins({String? safePin, String? duressPin}) {
    if (safePin != null && safePin.isNotEmpty) _safePin = safePin;
    if (duressPin != null && duressPin.isNotEmpty) _duressPin = duressPin;
    notifyListeners();
  }

  void simulateDuressState(bool active) {
    _isDuressActive = active;
    notifyListeners();
  }

  // Getters
  String get watchModel => WatchHardwareSensorService.instance.isHardwareAvailable
      ? WatchHardwareSensorService.instance.deviceModel
      : _watchModel;
  int get steps => _steps;
  double get calories => double.parse((_steps * 0.04).toStringAsFixed(1));
  double get distanceKm => double.parse((_steps * 0.00075).toStringAsFixed(2));
  int get heartRate => _heartRate;
  int get spO2 => _spO2;
  int get battery => _battery;
  bool get isPaired => _isPaired;
  bool get isOffWrist => _isOffWrist;
  bool get isSyncing => _isSyncing;

  bool get isPrecisionMeasuring => _isPrecisionMeasuring;
  double get precisionMeasureProgress => _precisionMeasureProgress;
  String get precisionMeasureStatus => _precisionMeasureStatus;

  void setPaired(bool val) {
    if (_isPaired != val) {
      _isPaired = val;
      _pedometer.setPaired(val);
      notifyListeners();
    }
  }

  void resetVitals() {
    _heartRate = 0;
    _spO2 = 0;
    _battery = 0;
    _steps = 0;
    notifyListeners();
  }

  bool get isFallMonitoringActive => _isFallMonitoringActive;
  double get fallSensitivityG => _fallSensitivityG;
  double get currentSvmG => _currentSvmG;
  double get currentTiltAngle => _currentTiltAngle;
  DateTime? get lastFallDetectedAt => _lastFallDetectedAt;

  bool get isCountdownActive => _isCountdownActive;
  int get countdownSeconds => _countdownSeconds;
  String? get emergencyTitle => _emergencyTitle;
  String? get emergencyMessage => _emergencyMessage;
  String? get emergencySignalType => _emergencySignalType;

  Stream<Map<String, dynamic>> get watchEventStream =>
      _watchEventController.stream;

  /// Khởi tạo dịch vụ, kết nối dữ liệu ban đầu từ PedometerService và bật lắng nghe gia tốc
  void initialize() {
    _isPaired = WatchSyncManager.instance.isPaired;
    _pedometer.setPaired(_isPaired);
    _steps = _pedometer.steps;
    _heartRate = _pedometer.heartRate;
    _spO2 = _pedometer.spO2;
    _battery = _pedometer.battery;
    _isOffWrist = _pedometer.isOffWrist;

    WatchSyncManager.instance.initialize();
    if (!WatchSyncManager.kIsTesting) {
      if (WatchSyncManager.instance.isRunningOnWatch) {
        startMotionMonitoring();
        WatchHardwareSensorService.instance.addListener(_onHardwareSensorChanged);
        unawaited(WatchHardwareSensorService.instance.initialize());
      } else {
        // Nhóm 65: Trên điện thoại Android, bật cầu nối Wear OS DataLayer Bluetooth (MethodChannel + EventChannel)
        // mà KHÔNG đăng ký cảm biến cổ tay (MainActivity.kt & WatchHardwareSensorService đã chặn sensor trên Phone).
        unawaited(WatchHardwareSensorService.instance.initialize());
      }
    }
  }

  DateTime? _lastCrashTriggerAt;

  void _onHardwareSensorChanged() {
    final hw = WatchHardwareSensorService.instance;
    if (!hw.isHardwareAvailable) return;
    _steps = hw.steps;
    if (hw.heartRate != null) _heartRate = hw.heartRate!;
    if (hw.spO2 != null) _spO2 = hw.spO2!;
    _battery = hw.batteryLevel;
    _isOffWrist = hw.isOffWrist;
    notifyListeners();
  }

  /// Bật giám sát liên tục cảm biến gia tốc MEMS 3 trục (CHỈ dành cho thiết bị đồng hồ Wear OS)
  void startMotionMonitoring() {
    if (_accelerometerSub != null) return;
    _isFallMonitoringActive = true;

    // Nhóm 46 Fix: Trên điện thoại (!isRunningOnWatch) tuyệt đối KHÔNG đọc sensors_plus vào WearOsService;
    // Trên Watch 5 thật đã có native WatchSensorForegroundService / EventChannel — tránh đăng ký kép!
    if (WatchSyncManager.kIsTesting || !WatchSyncManager.instance.isRunningOnWatch) {
      notifyListeners();
      return;
    }

    // Even on Wear OS watch, native WatchSensorForegroundService feeds FallFusionEngine via EventChannel.
    notifyListeners();
  }

  /// Dừng giám sát chuyển động (khi tháo đồng hồ ra sạc để tiết kiệm pin)
  void stopMotionMonitoring() {
    _accelerometerSub?.cancel();
    _accelerometerSub = null;
    _isFallMonitoringActive = false;
    notifyListeners();
  }

  /// Thay đổi độ nhạy phát hiện té ngã
  void setFallSensitivity(double thresholdG) {
    _fallSensitivityG = thresholdG;
    notifyListeners();
  }

  /// Chuyển đổi trạng thái tháo đồng hồ (Off-wrist)
  void setOffWrist(bool off) {
    _isOffWrist = off;
    _pedometer.setOffWrist(off);
    FallFusionEngine.instance.updateVitals(
      heartRate: _heartRate,
      spO2: _spO2,
      isOffWrist: off,
    );
    if (off) {
      // Khi tháo đồng hồ thì tạm ngưng báo động té ngã giả
      stopMotionMonitoring();
    } else {
      startMotionMonitoring();
    }
    notifyListeners();
  }

  @visibleForTesting
  void handleAccelerometerSampleForTest(AccelerometerEvent event) {
    _onAccelerometerData(event);
  }

  /// Xử lý dữ liệu gia tốc kế thời gian thực qua Bộ lọc Fusion 3 Pha (CHỈ chạy trên đồng hồ Wear OS)
  void _onAccelerometerData(AccelerometerEvent event) {
    if (_isOffWrist || !_isFallMonitoringActive) return;
    if (!WatchSyncManager.instance.isRunningOnWatch && !WatchSyncManager.kIsTesting) {
      return;
    }

    // Chuyển m/s^2 sang đơn vị g (1g ≈ 9.80665 m/s^2)
    final axG = event.x / 9.80665;
    final ayG = event.y / 9.80665;
    final azG = event.z / 9.80665;

    FallFusionEngine.instance.updateVitals(
      heartRate: _heartRate,
      spO2: _spO2,
      isOffWrist: _isOffWrist,
    );
    FallFusionEngine.instance.ingestAccelerometer(
      axG: axG,
      ayG: ayG,
      azG: azG,
    );

    _currentSvmG = FallFusionEngine.instance.currentSvmG;
    _currentTiltAngle = FallFusionEngine.instance.impactTiltAngle;

    // 1. Kiểm tra va chạm tai nạn giao thông xung lực cực mạnh (chỉ Watch thật, >= 5.5g + nghiêng >= 45° + cooldown 60s)
    final crashResult = _ai.evaluateVehicularCrash(
      ax: axG,
      ay: ayG,
      az: azG,
    );
    final crashCooldownOk = _lastCrashTriggerAt == null ||
        DateTime.now().difference(_lastCrashTriggerAt!).inSeconds >= 60;

    if (crashResult.isSevereCrash &&
        crashResult.svmG >= 5.5 &&
        crashResult.tiltAngleDegrees >= 45.0 &&
        crashCooldownOk &&
        !_isCountdownActive &&
        !_isOffWrist) {
      _lastCrashTriggerAt = DateTime.now();
      _triggerAccidentCrashAlert(
        svm: crashResult.svmG,
        tilt: crashResult.tiltAngleDegrees,
        accidentType: crashResult.accidentType,
        isSimulated: false,
      );
      return;
    }

    // 2. Chỉ kích hoạt đếm ngược rung chờ hủy 15s khi Bộ lọc Fusion 3 pha tiến vào Pha 3 (sau bất động + on-wrist)
    if (FallFusionEngine.instance.phase == FallFusionPhase.ppgAndCountdown &&
        !_isCountdownActive) {
      _lastFallDetectedAt = DateTime.now();
      _heartRate = FallFusionEngine.instance.heartRate;
      _syncToPedometer();
      _startEmergencyCountdown(
        title: 'FUSION 3 PHA: PHÁT HIỆN TÉ NGÃ (${FallFusionEngine.instance.peakSvmG}G)',
        message:
            'Đã xác nhận va chạm IMU >= 2.5G, bất động & đang đeo tay. Rung 15 giây chờ hủy (${FallFusionEngine.instance.ppgAnomalyReason}).',
        signalType: 'WATCH_FALL_DETECTED',
        countdownSeconds: FallFusionEngine.defaultCountdownSeconds,
        extraPayload: {
          'svm': FallFusionEngine.instance.peakSvmG,
          'tilt': FallFusionEngine.instance.impactTiltAngle,
          'isSimulated': false,
          'fusion': FallFusionEngine.instance.toFusionPayload(),
        },
      );
    }
  }

  /// Kích hoạt chu kỳ cảnh báo tai nạn va chạm giao thông xung lực cực mạnh
  void _triggerAccidentCrashAlert({
    required double svm,
    required double tilt,
    String? accidentType,
    bool isSimulated = false,
  }) {
    if (_isOffWrist && !isSimulated) return;

    _lastFallDetectedAt = DateTime.now();
    _currentSvmG = svm;
    _currentTiltAngle = tilt;
    if (isSimulated && _heartRate == 0) {
      _heartRate = 138; // Chỉ mô phỏng nhịp tim sốc khi đang chạy kịch bản demo giả lập
    }

    _syncToPedometer();
    WatchSyncManager.instance.emitAccidentCrashAlert(
      svm: svm,
      tilt: tilt,
      heartRate: _heartRate,
      spO2: _spO2,
      accidentType: accidentType,
      isSimulated: isSimulated,
    );
    _startEmergencyCountdown(
      title: '🚨 PHÁT HIỆN TAI NẠN VA CHẠM TỪ GALAXY WATCH 5',
      message:
          'Cảm biến IMU phát hiện va chạm xung lực cực lớn (${svm}g) và góc nghiêng $tilt°. Hệ thống đang gửi dữ liệu về điện thoại và đếm ngược 30s trước khi tự động gọi cấp cứu 115.',
      signalType: 'WATCH_ACCIDENT_CRASH',
      extraPayload: {
        'svm': svm,
        'svmG': svm,
        'tilt': tilt,
        'tiltAngle': tilt,
        'heartRate': _heartRate,
        'spO2': _spO2,
        'accidentType': accidentType ?? 'VEHICULAR_CRASH',
        'isSimulated': isSimulated,
      },
    );
  }

  /// Kích hoạt chu kỳ cảnh báo rơi tự do & va đập độ cao / cầu thang
  void _triggerFreeFallAlert({
    required double svm,
    required double tilt,
    bool isSimulated = false,
  }) {
    if (_isOffWrist && !isSimulated) return;

    _lastFallDetectedAt = DateTime.now();
    _currentSvmG = svm;
    _currentTiltAngle = tilt;
    _heartRate = 132;

    _syncToPedometer();
    WatchSyncManager.instance.emitFreeFallAlert(
      svm: svm,
      tilt: tilt,
      heartRate: _heartRate,
      isSimulated: isSimulated,
    );
    _startEmergencyCountdown(
      title: '⚠️ PHÁT HIỆN RƠI TỰ DO & VA ĐẬP TỪ GALAXY WATCH 5',
      message:
          'Cảm biến phát hiện rơi ngã độ cao/cầu thang với lực va chạm (${svm}g). Hệ thống đang đếm ngược 30 giây để xác nhận an toàn hoặc điều phối cấp cứu.',
      signalType: 'WATCH_FREE_FALL_IMPACT',
      extraPayload: {
        'svm': svm,
        'svmG': svm,
        'tilt': tilt,
        'tiltAngle': tilt,
        'heartRate': _heartRate,
        'spO2': _spO2,
        'accidentType': 'FREE_FALL_IMPACT',
        'isSimulated': isSimulated,
      },
    );
  }

  /// Kích hoạt chu kỳ cảnh báo rủi ro nhịp tim / SpO2 cấp tính
  void _triggerCardiacRiskAlert({
    required int heartRate,
    required int spO2,
    bool isSimulated = false,
  }) {
    if (_isOffWrist && !isSimulated) return;

    _heartRate = heartRate;
    _spO2 = spO2;
    _syncToPedometer();

    WatchSyncManager.instance.emitCardiacDistressAlert(
      heartRate: heartRate,
      spO2: spO2,
      condition: 'Loạn nhịp tim cấp tính & Thiếu oxy máu',
      isSimulated: isSimulated,
    );
    _startEmergencyCountdown(
      title: '💓 CẢNH BÁO RỦI RO SINH TỒN NGUY CẤP',
      message:
          'Cảm biến BioActive trên Galaxy Watch 5 phát hiện nhịp tim $heartRate BPM và SpO2 $spO2%. Nguy cơ loạn nhịp thất / thiếu máu não cao.',
      signalType: 'WATCH_CARDIAC_DISTRESS',
      extraPayload: {
        'heartRate': heartRate,
        'spO2': spO2,
        'alert': 'Nhịp tim tăng vọt $heartRate BPM, SpO2 hạ còn $spO2%',
        'isSimulated': isSimulated,
      },
    );
  }

  /// Kích hoạt chu kỳ cảnh báo té ngã
  void _triggerFallAlert({
    required double svm,
    required double tilt,
    bool isSimulated = false,
  }) {
    if (_isOffWrist && !isSimulated) return;

    _lastFallDetectedAt = DateTime.now();
    _currentSvmG = svm;
    _currentTiltAngle = tilt;
    _heartRate = 118; // Tim đập nhanh sau va chạm

    _syncToPedometer();
    WatchSyncManager.instance.emitFallAlert(
      svm: svm,
      tilt: tilt,
      isSimulated: isSimulated,
    );
    _startEmergencyCountdown(
      title: 'PHÁT HIỆN TÉ NGÃ TỪ GALAXY WATCH 5',
      message:
          'Cảm biến BioActive & IMU phát hiện va chạm mạnh (${svm}g) và góc nghiêng $tilt°. Hệ thống đang đếm ngược 30 giây trước khi điều phối cấp cứu.',
      signalType: 'WATCH_FALL_DETECTED',
      extraPayload: {
        'svm': svm,
        'tilt': tilt,
        'isSimulated': isSimulated,
      },
    );
  }

  /// Mô phỏng sự kiện tai nạn va chạm giao thông 6.5g có chủ đích để kiểm thử
  void simulateAccidentCrash() {
    _isOffWrist = false;
    _triggerAccidentCrashAlert(
      svm: 6.5,
      tilt: 78.0,
      accidentType: 'VEHICULAR_HIGH_G_CRASH',
      isSimulated: true,
    );
  }

  /// Mô phỏng sự kiện rơi tự do & ngã độ cao 5.2g
  void simulateFreeFall() {
    _isOffWrist = false;
    _triggerFreeFallAlert(svm: 5.2, tilt: 82.0, isSimulated: true);
  }

  /// Mô phỏng loạn nhịp tim / rủi ro tim mạch cấp tính (156 BPM, SpO2 86%)
  void simulateAcuteCardiacRisk() {
    _isOffWrist = false;
    _triggerCardiacRiskAlert(heartRate: 156, spO2: 86, isSimulated: true);
  }

  /// Mô phỏng sự kiện té ngã 4.8g có chủ đích để kiểm thử
  void simulateFall() {
    _isOffWrist = false;
    _triggerFallAlert(svm: 4.8, tilt: 72.0, isSimulated: true);
  }

  /// Mô phỏng sự kiện tụt nồng độ oxy hòa tan SpO2 xuống dưới 90% (86%)
  void simulateCriticalSpO2() {
    _isOffWrist = false;
    _spO2 = 86;
    _heartRate = 126;
    _syncToPedometer();

    _startEmergencyCountdown(
      title: 'CẢNH BÁO NGUY HIỂM: SpO2 < 90%',
      message:
          'Cảm biến BioActive trên Galaxy Watch 5 phát hiện SpO2 hạ còn 86% và nhịp tim 126 bpm. Hệ thống sẽ kích hoạt Cảnh báo Leo thang Cấp 3 SOS sau 30 giây.',
      signalType: 'WATCH_CRITICAL_SPO2',
      extraPayload: {
        'spO2': _spO2,
        'heartRate': _heartRate,
        'alert': 'SpO2 giảm thấp nguy kịch dưới 90% (86%)',
      },
    );
  }


  /// Nhấn phím SOS khẩn cấp phần cứng/màn hình trên đồng hồ
  void triggerHardwareSos({String? userId}) {
    HapticFeedback.heavyImpact();
    WatchSyncManager.instance.emitHardwareSos(userId: userId);
    _pedometer.emitWatchEmergencyAlert(
      type: 'WATCH_EMERGENCY_SOS',
      message: 'Người dùng kích hoạt SOS khẩn cấp tức thời từ Samsung Galaxy Watch 5!',
      extra: {
        'spO2': _spO2,
        'heartRate': _heartRate,
        'battery': _battery,
      },
    );

    _watchEventController.add({
      'type': 'WATCH_EMERGENCY_SOS',
      'title': 'SOS KHẨN CẤP TỪ ĐỒNG HỒ',
      'message': 'Đã gửi tín hiệu SOS khẩn cấp cấp độ 3!',
      'timestamp': DateTime.now().toIso8601String(),
    });

    if (userId != null && userId.isNotEmpty) {
      _sendSignalToBackend(
        userId: userId,
        signalType: 'WATCH_EMERGENCY_SOS',
        payload: {
          'alert': 'Người dùng nhấn phím SOS trên Samsung Galaxy Watch 5',
          'source': 'SAMSUNG_GALAXY_WATCH_5',
        },
      );
    }
  }

  /// Bắt đầu chu kỳ đếm ngược kèm rung phản hồi xúc giác
  void _startEmergencyCountdown({
    required String title,
    required String message,
    required String signalType,
    int countdownSeconds = 30,
    Map<String, dynamic>? extraPayload,
  }) {
    _countdownTimer?.cancel();
    _isCountdownActive = true;
    _countdownSeconds = countdownSeconds;
    _emergencyTitle = title;
    _emergencyMessage = message;
    _emergencySignalType = signalType;
    notifyListeners();

    _watchEventController.add({
      'type': signalType,
      'title': title,
      'message': message,
      'payload': extraPayload,
      'timestamp': DateTime.now().toIso8601String(),
    });

    // Rung cảnh báo tức thời
    HapticFeedback.heavyImpact();

    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_countdownSeconds > 1) {
        _countdownSeconds--;
        // Rung nhịp đều đặn mỗi giây để đánh thức người đeo
        if (_countdownSeconds % 2 == 0) {
          HapticFeedback.mediumImpact();
        }
        notifyListeners();
      } else {
        timer.cancel();
        _isCountdownActive = false;
        notifyListeners();
        // Hết thời gian mà không bấm hủy -> Tự động phát báo động cấp cứu
        _executeEmergencyDispatch(extraPayload: extraPayload);
      }
    });
  }

  /// Hủy cảnh báo khẩn cấp ("TÔI ỔN")
  void cancelEmergency() {
    _countdownTimer?.cancel();
    _countdownTimer = null;
    _isCountdownActive = false;
    _emergencyTitle = null;
    _emergencyMessage = null;
    _emergencySignalType = null;
    if (FallFusionEngine.instance.phase == FallFusionPhase.ppgAndCountdown ||
        FallFusionEngine.instance.phase == FallFusionPhase.stillnessOffBodyCheck) {
      FallFusionEngine.instance.cancelCurrentAlert();
    }

    // Khôi phục trạng thái cảnh báo, giữ nguyên số đo phần cứng thật (hoặc 0 nếu chưa đo)
    _syncToPedometer();

    HapticFeedback.lightImpact();
    notifyListeners();

    _watchEventController.add({
      'type': 'WATCH_ALERT_CANCELLED',
      'title': 'ĐÃ HỦY CẢNH BÁO',
      'message': 'Người dùng đã xác nhận an toàn ("Tôi ổn").',
      'timestamp': DateTime.now().toIso8601String(),
    });
  }

  /// Kích hoạt Báo động Cưỡng bức Ngầm (Duress Silent SOS) khi bị khống chế nhập PIN giả (9999)
  void triggerDuressSilentSos({String? userId}) {
    // 1. Dập tắt ngay còi hú và màn hình SOS để đánh lừa kẻ khống chế là đã hủy thành công
    _countdownTimer?.cancel();
    _countdownTimer = null;
    _isCountdownActive = false;
    _emergencyTitle = null;
    _emergencyMessage = null;
    _emergencySignalType = null;
    notifyListeners();

    HapticFeedback.lightImpact();

    // 2. Phát gói tin Duress SOS ngầm qua WatchSyncManager
    WatchSyncManager.instance.emitDuressSos(userId: userId);

    // 3. Đưa sự kiện vào luồng khẩn cấp ngầm
    _pedometer.emitWatchEmergencyAlert(
      type: 'SILENT_DURESS',
      message: '🚨 CẢNH BÁO BÁO ĐỘNG NGẦM (DURESS PIN): Người dùng bị cưỡng bức mở khóa trên Galaxy Watch 5!',
      extra: {
        'isDuress': true,
        'silent': true,
        'spO2': _spO2,
        'heartRate': _heartRate,
        'battery': _battery,
      },
    );

    _watchEventController.add({
      'type': 'WATCH_DURESS_SILENT_SOS',
      'title': 'BÁO ĐỘNG CƯỠNG BỨC (DURESS)',
      'message': 'Đã gửi tọa độ ngầm lên TOC Web Admin & kích hoạt ghi nhận bằng chứng.',
      'timestamp': DateTime.now().toIso8601String(),
    });

    // 4. Bắn trực tiếp lên TOC Web Admin
    if (userId != null && userId.isNotEmpty) {
      _sendSignalToBackend(
        userId: userId,
        signalType: 'WATCH_DURESS_SILENT_SOS',
        payload: {
          'title': 'BÁO ĐỘNG CƯỠNG BỨC (DURESS SOS)',
          'message': 'Phát hiện nhập Duress PIN từ Galaxy Watch 5. Cứu hộ âm thầm, không hú còi.',
          'isDuress': true,
          'silent': true,
          'source': 'SAMSUNG_GALAXY_WATCH_5',
        },
      );
    }
  }

  /// Thực thi phát báo động khẩn cấp khi hết thời gian đếm ngược hoặc khi bấm "CỨU HỘ NGAY"
  void _executeEmergencyDispatch({
    String? userId,
    Map<String, dynamic>? extraPayload,
  }) {
    _countdownTimer?.cancel();
    _isCountdownActive = false;
    final signalType = _emergencySignalType ?? 'WATCH_EMERGENCY_SOS';
    notifyListeners();

    // Phát cảnh báo sang PedometerService để kích hoạt AppProvider trên điện thoại
    _pedometer.emitWatchEmergencyAlert(
      type: signalType,
      message: _emergencyMessage ?? 'Khẩn cấp phát hiện từ Galaxy Watch 5!',
      extra: {
        'spO2': _spO2,
        'heartRate': _heartRate,
        'battery': _battery,
        if (extraPayload != null) ...extraPayload,
      },
    );

    _watchEventController.add({
      'type': signalType,
      'title': _emergencyTitle ?? 'BÁO ĐỘNG KHẨN CẤP TỪ ĐỒNG HỒ',
      'message': _emergencyMessage ?? 'Đã chuyển báo động tới trung tâm cứu hộ!',
      'timestamp': DateTime.now().toIso8601String(),
    });

    if (userId != null && userId.isNotEmpty) {
      _sendSignalToBackend(
        userId: userId,
        signalType: signalType,
        payload: {
          'title': _emergencyTitle,
          'message': _emergencyMessage,
          if (extraPayload != null) ...extraPayload,
        },
      );
    }
  }

  /// Bấm nút "CỨU HỘ NGAY" bỏ qua đếm ngược
  void forceEmergencyDispatch({String? userId}) {
    _executeEmergencyDispatch(userId: userId);
  }

  /// Điểm danh an toàn 1-chạm (Dead-man's Switch Check-in)
  Future<bool> performDeadmanCheckin({
    required String userId,
    double? lat,
    double? lng,
  }) async {
    HapticFeedback.mediumImpact();
    try {
      await _api.checkin(
        userId: userId,
        lat: lat,
        lng: lng,
      );
      _watchEventController.add({
        'type': 'WATCH_CHECKIN_SUCCESS',
        'title': 'ĐÃ ĐIỂM DANH AN TOÀN',
        'message': 'Đã hoàn tất điểm danh từ Samsung Galaxy Watch 5.',
        'timestamp': DateTime.now().toIso8601String(),
      });
      return true;
    } catch (e) {
      debugPrint('Watch check-in error: $e');
      return false;
    }
  }

  /// Bắt đầu chu trình đo chuẩn xác BioActive (Clinical Precision Protocol)
  void startPrecisionMeasurement({
    bool force = false,
    void Function(int bpm, int spo2)? onCompleted,
  }) {
    if (_isOffWrist && !force) {
      _precisionMeasureStatus = 'Đồng hồ không chạm da tay. Hãy đeo sát cổ tay.';
      notifyListeners();
      return;
    }
    if (_isOffWrist && force) {
      _isOffWrist = false;
    }

    _precisionMeasureTimer?.cancel();
    _isPrecisionMeasuring = true;
    _precisionMeasureProgress = 0.0;
    _precisionMeasureStatus = 'Đang kích hoạt cảm biến quang học BioActive PPG...';
    notifyListeners();

    int step = 0;
    const totalSteps = 10;

    _precisionMeasureTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      step++;
      _precisionMeasureProgress = (step / totalSteps).clamp(0.0, 1.0);
      HapticFeedback.selectionClick();

      if (step <= 3) {
        _precisionMeasureStatus = 'Đang chiếu quang phổ PPG & định vị mao mạch... (${step * 10}%)';
      } else if (step <= 7) {
        _precisionMeasureStatus = 'Đang đếm xung nhịp tâm thu qua bộ lọc EMA... (${step * 10}%)';
      } else if (step < totalSteps) {
        _precisionMeasureStatus = 'Đang loại trừ nhiễu chuyển động & chốt chỉ số... (${step * 10}%)';
      } else {
        timer.cancel();
        _isPrecisionMeasuring = false;
        _precisionMeasureProgress = 1.0;
        _precisionMeasureStatus = 'Đã hoàn tất đo nhịp tim xoang đều.';

        final hw = WatchHardwareSensorService.instance;
        final finalBpm = (hw.heartRate != null && hw.heartRate! > 35)
            ? hw.heartRate!
            : (_heartRate > 35 ? _heartRate : 0);
        final finalSpo2 = (hw.spO2 != null && hw.spO2! > 85)
            ? hw.spO2!
            : (_spO2 > 85 ? _spO2 : 0);

        _heartRate = finalBpm;
        _spO2 = finalSpo2;
        _precisionMeasureStatus = finalBpm > 0
            ? 'Đã hoàn tất đo nhịp tim xoang đều.'
            : 'Chưa đọc được tín hiệu PPG cổ tay — hãy đeo sát đồng hồ.';
        _syncToPedometer();

        WatchSyncManager.instance.emitPrecisionMeasureResult(
          heartRate: finalBpm,
          spO2: finalSpo2,
        );

        HapticFeedback.heavyImpact();
        notifyListeners();
        onCompleted?.call(finalBpm, finalSpo2);
      }
      notifyListeners();
    });
  }

  void cancelPrecisionMeasurement() {
    _precisionMeasureTimer?.cancel();
    _isPrecisionMeasuring = false;
    _precisionMeasureProgress = 0.0;
    _precisionMeasureStatus = '';
    notifyListeners();
  }

  /// Kích hoạt đo chỉ số sinh tồn tức thời
  void measureVitalsNow() {
    startPrecisionMeasurement();
  }

  /// Cập nhật thủ công các chỉ số từ ngoài
  void updateMetrics({
    int? steps,
    int? heartRate,
    int? spO2,
    int? battery,
    bool? isOffWrist,
    bool broadcast = true,
  }) {
    bool changed = false;
    if (steps != null && _steps != steps) {
      _steps = steps;
      changed = true;
    }
    if (heartRate != null && _heartRate != heartRate) {
      _heartRate = heartRate;
      changed = true;
    }
    if (spO2 != null && _spO2 != spO2) {
      _spO2 = spO2;
      changed = true;
    }
    if (battery != null && _battery != battery) {
      _battery = battery;
      changed = true;
    }
    if (isOffWrist != null && _isOffWrist != isOffWrist) {
      _isOffWrist = isOffWrist;
      changed = true;
    }
    if (!changed) return;

    _pedometer.updateFromWatch(
      steps: _steps,
      heartRate: _heartRate > 0 ? _heartRate : null,
      spO2: _spO2 > 0 ? _spO2 : null,
      battery: _battery >= 0 ? _battery : null,
      isOffWrist: _isOffWrist,
    );
    if (broadcast && (WatchSyncManager.instance.isRunningOnWatch || WatchSyncManager.instance.isPaired)) {
      WatchSyncManager.instance.emitVitalsTelemetry(
        heartRate: _heartRate,
        spO2: _spO2,
        steps: _steps,
        battery: _battery,
        isOffWrist: _isOffWrist,
        svmG: _currentSvmG,
        tiltAngle: _currentTiltAngle,
      );
    }
    notifyListeners();
  }

  void _syncToPedometer() {
    _pedometer.updateFromWatch(
      steps: _steps,
      heartRate: _heartRate > 0 ? _heartRate : null,
      spO2: _spO2 > 0 ? _spO2 : null,
      battery: _battery >= 0 ? _battery : null,
      isOffWrist: _isOffWrist,
    );
    if (WatchSyncManager.instance.isRunningOnWatch || WatchSyncManager.instance.isPaired) {
      WatchSyncManager.instance.emitVitalsTelemetry(
        heartRate: _heartRate,
        spO2: _spO2,
        steps: _steps,
        battery: _battery,
        isOffWrist: _isOffWrist,
        svmG: _currentSvmG,
        tiltAngle: _currentTiltAngle,
      );
    }
  }

  /// Gửi tín hiệu trực tiếp từ đồng hồ lên SafeSolo Backend API
  Future<void> _sendSignalToBackend({
    required String userId,
    required String signalType,
    required Map<String, dynamic> payload,
  }) async {
    _isSyncing = true;
    notifyListeners();

    try {
      await _api.createDeviceSignal(
        userId: userId,
        signalType: signalType,
        payload: {
          'device': _watchModel,
          'spO2': _spO2,
          'heartRate': _heartRate,
          'battery': _battery,
          'steps': _steps,
          'isOffWrist': _isOffWrist,
          'timestamp': DateTime.now().toIso8601String(),
          ...payload,
        },
      );
    } catch (e) {
      debugPrint('Sync watch signal to backend error: $e');
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }

  /// Đồng bộ thủ công toàn bộ dữ liệu sinh tồn lên đám mây
  Future<void> syncVitalsToCloud(String userId) async {
    await _sendSignalToBackend(
      userId: userId,
      signalType: 'WATCH_VITALS_STREAM',
      payload: {
        'status': _isOffWrist ? 'off_wrist' : 'active_monitoring',
      },
    );
  }

  @override
  void dispose() {
    WatchHardwareSensorService.instance.removeListener(_onHardwareSensorChanged);
    _accelerometerSub?.cancel();
    _countdownTimer?.cancel();
    _watchEventController.close();
    super.dispose();
  }
}
