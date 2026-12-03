import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'offline_sos_service.dart';
import 'pedometer_service.dart';
import 'watch_sync_manager.dart';

/// Phân loại hoạt động thực tế trên cổ tay (HAR)
enum HarActivityType {
  sleeping,
  resting,
  walking,
  carryingOneHand,
  holdingPhone,
}

/// Trạng thái quy trình sàng lọc & cấp cứu đột quỵ BE-FAST trên Galaxy Watch 5
enum StrokeVerificationState {
  monitoring,         // Đang giám sát sinh tồn & HRV 1 cổ tay bình thường
  promptLevel1,       // Cảnh báo Cấp 1 (30s): Rung + hỏi "Bạn ổn chứ?"
  promptLevel2,       // Cảnh báo Cấp 2 (20s): Rung mạnh + đánh thức
  pronatorDriftTest,  // Bước A (10s): Giơ thẳng tay đeo Watch 5 đo sụp/xoay sấp thật (RotationVector + Gyro)
  speechCheckTest,    // Bước B (4s): Kiểm tra giọng nói & phản xạ qua Micro thật Watch 5
  emergencyActivated, // Kích hoạt SOS Giờ Vàng 4.5h (TLKW thật + SĐT người thân thật + 115)
  safeResolved,       // Giải tỏa an toàn
}

/// Dữ liệu cảm biến của một cổ tay (MEMS thật)
class WristSensorSample {
  const WristSensorSample({
    required this.ax,
    required this.ay,
    required this.az,
    required this.sma,
    required this.vectorMagnitude,
    required this.variance,
    required this.isMotionActive,
  });

  final double ax;
  final double ay;
  final double az;
  final double sma;
  final double vectorMagnitude;
  final double variance;
  final bool isMotionActive;
}

/// Điểm phân tán Poincaré thật (RR_n vs RR_n+1 tính bằng ms)
class PoincarePoint {
  const PoincarePoint(this.rrN, this.rrNext);
  final double rrN;
  final double rrNext;
}

/// Kết quả bài kiểm tra Giọng nói 4s qua Micro thật của Galaxy Watch 5
class SpeechCheckResult {
  const SpeechCheckResult({
    required this.completed,
    required this.hasVoice,
    required this.voiceEnergyDb,
    required this.speechRatio,
    required this.firstVoiceDelayMs,
    required this.pauseTransitions,
    required this.passed,
    required this.summaryVi,
  });

  final bool completed;
  final bool hasVoice;
  final double voiceEnergyDb;
  final double speechRatio;
  final int firstVoiceDelayMs;
  final int pauseTransitions;
  final bool passed;
  final String summaryVi;

  Map<String, dynamic> toJson() => {
        'completed': completed,
        'hasVoice': hasVoice,
        'voiceEnergyDb': voiceEnergyDb,
        'speechRatio': speechRatio,
        'firstVoiceDelayMs': firstVoiceDelayMs,
        'pauseTransitions': pauseTransitions,
        'passed': passed,
        'summaryVi': summaryVi,
      };
}

/// ============================================================================
/// SAFESOLO WATCH 5 - HỆ THỐNG PHÁT HIỆN & SÀNG LỌC ĐỘT QUỴ THẬT (SINGLE-WRIST BE-FAST)
/// 100% chạy bằng cảm biến vật lý thật của 1 chiếc Samsung Galaxy Watch 5:
/// 1. Real HRV & Irregular Rhythm Screening (RMSSD, SDNN, CV-RR, Poincaré SD1/SD2 thật)
/// 2. Real 10s Pronator Drift Reflex Test (RotationVector Pitch/Roll + Gyro Tremor thật)
/// 3. Real 4s Watch Mic Speech & Reaction Check (AudioRecord 16kHz Offline)
/// 4. Real Time-Last-Known-Well (TLKW 4.5h) từ mốc cử động bình thường cuối cùng + Hồ sơ y tế thật
/// ============================================================================
class StrokeDefenseService extends ChangeNotifier {
  StrokeDefenseService._();
  static final StrokeDefenseService instance = StrokeDefenseService._();

  static const MethodChannel _watchNativeChannel =
      MethodChannel('com.example.safesolo/watch_native');

  static const String samdLegalDisclaimer =
      '[SafeSolo SaMD Class IIa] Công cụ hỗ trợ sàng lọc sớm dấu hiệu đột quỵ (BE-FAST & HRV), không thay thế chẩn đoán lâm sàng của bác sĩ chuyên khoa.';

  // Trạng thái chung (mặc định 1 cổ tay Galaxy Watch 5 thật, KHÔNG giả lập vòng phụ ESP32)
  bool _isCompanionBandConnected = false;
  String _companionBandName = 'Chế độ 1 cổ tay (Samsung Galaxy Watch 5)';
  int _companionBandBatteryPct = 0;

  // Dữ liệu cảm biến cổ tay thật (trái = Watch 5)
  WristSensorSample _leftWrist = const WristSensorSample(
    ax: 0.0,
    ay: 0.0,
    az: 9.81,
    sma: 0.0,
    vectorMagnitude: 9.81,
    variance: 0.0,
    isMotionActive: false,
  );
  WristSensorSample _rightWrist = const WristSensorSample(
    ax: 0.0,
    ay: 0.0,
    az: 9.81,
    sma: 0.0,
    vectorMagnitude: 9.81,
    variance: 0.0,
    isMotionActive: false,
  );

  // Lọc nhiễu chuyển động PPG (Motion Artifact Gating)
  bool _isPpgMotionArtifactGated = false;
  String _ppgSignalQuality = 'CHỜ TÍN HIỆU BIOACTIVE THẬT';

  // Chuỗi khoảng RR (IBI ms) thật -> Tính HRV & Poincaré thật (KHÔNG Random!)
  final List<double> _rrIntervalsMs = <double>[];
  List<PoincarePoint> _poincarePoints = const [];
  double _rmssdMs = 0.0;
  double _sdnnMs = 0.0;
  double _pnn50Pct = 0.0;
  double _cvRr = 0.0;
  double _sd1 = 0.0;
  double _sd2 = 0.0;
  double _sdRatio = 0.0;
  int _stressScore = 0;
  bool _isAfibDetected = false;
  String _rhythmSourceLabel = 'Chưa đủ mẫu nhịp tim sạch';

  // Dữ liệu vận động cổ tay & bất động ban ngày
  final List<double> _recentSvmWindow = <double>[];
  double _wristSma = 0.0;
  DateTime _lastNormalMovementAt = DateTime.now();
  HarActivityType _currentHarActivity = HarActivityType.resting;
  double _compositeRiskScore = 0.08;

  // Bài test Pronator Drift 10 giây THẬT (2s chuẩn bị + 10s đo RotationVector Pitch/Roll + Gyroscope)
  StrokeVerificationState _state = StrokeVerificationState.monitoring;
  int _promptCountdownSeconds = 30;
  Timer? _promptTimer;

  bool _isPreparingArmDrift = false;
  int _prepareSecondsRemaining = 0;
  int _pronatorDriftSecondsRemaining = 10;
  bool _hasTrueIbiSensor = false;
  bool _needsMicPermission = false;
  String? _speechPermissionError;
  double? _baselinePitchDeg;
  double? _baselineRollDeg;
  double _currentPitchDeg = 0.0;
  double _currentRollDeg = 0.0;
  double _armDropDriftDeg = 0.0;       // Góc sụp cánh tay thật (°)
  double _pronationRollDriftDeg = 0.0; // Góc xoay sấp cổ tay thật (°)
  double _maxArmDriftDeg = 0.0;
  double _maxPronationDriftDeg = 0.0;
  double _microTremorDegPerSec = 0.0;
  int _driftExceedSeconds = 0;
  bool _isPronatorDriftFailed = false;
  Timer? _pronatorDriftTimer;

  // Bài test Giọng nói 4 giây THẬT (Watch Mic AudioRecord)
  bool _isRecordingSpeech = false;
  SpeechCheckResult? _lastSpeechCheck;
  static const String speechPromptSentence = 'Hôm nay trời đẹp, tôi đang bình an';

  // Mốc Giờ Vàng TLKW 4.5h & Ngữ cảnh người dùng thật
  DateTime? _timeLastKnownWell;
  final Duration goldenHourWindow = const Duration(hours: 4, minutes: 30);
  String? _lastDispatchedSmsPreview;

  // Test hook cho Micro thật trong unit test
  @visibleForTesting
  Future<Map<String, dynamic>> Function(int durationMs)? voiceRecorderOverrideForTest;

  // Getters
  StrokeVerificationState get state => _state;
  int get armDriftSecondsLeft => _isPreparingArmDrift ? _prepareSecondsRemaining : _pronatorDriftSecondsRemaining;
  int get speechSecondsLeft => _isRecordingSpeech ? 4 : 0;

  String get statusHeadline {
    if (_needsMicPermission) return 'Chưa có quyền Micro để kiểm tra nói';
    if (_isPreparingArmDrift) return 'Chuẩn bị giơ hai tay ngang vai...';
    switch (_state) {
      case StrokeVerificationState.monitoring:
        return 'Đang giám sát Khiên Đột Quỵ BE-FAST';
      case StrokeVerificationState.promptLevel1:
        return 'Kiểm tra phản xạ: Bạn có ổn không?';
      case StrokeVerificationState.promptLevel2:
        return 'Chờ xác nhận phản xạ khẩn cấp';
      case StrokeVerificationState.pronatorDriftTest:
        return 'Đang đo Giơ tay BE-FAST (${_pronatorDriftSecondsRemaining}s)';
      case StrokeVerificationState.speechCheckTest:
        return 'Đang ghi âm kiểm tra giọng nói';
      case StrokeVerificationState.emergencyActivated:
        return 'Cảnh báo khẩn cấp Giờ Vàng Đột Quỵ 4.5h';
      case StrokeVerificationState.safeResolved:
        return 'Đã xác nhận an toàn';
    }
  }

  String get armDriftResultSummary => _isPronatorDriftFailed
      ? 'Cảnh báo yếu tay: sụp ${_maxArmDriftDeg.toStringAsFixed(0)}°, xoay sấp ${_maxPronationDriftDeg.toStringAsFixed(0)}°'
      : 'Giơ tay: sụp ${_maxArmDriftDeg.toStringAsFixed(0)}°, xoay sấp ${_maxPronationDriftDeg.toStringAsFixed(0)}°';

  String get speechResultSummary {
    final res = _lastSpeechCheck;
    if (res == null) return 'Giọng nói: Chưa thực hiện kiểm tra';
    return res.summaryVi.isNotEmpty
        ? res.summaryVi
        : (res.passed ? 'Giọng nói rõ ràng' : 'Giọng nói bất thường');
  }
  bool get isCompanionBandConnected => _isCompanionBandConnected;
  String get companionBandName => _companionBandName;
  int get companionBandBatteryPct => _companionBandBatteryPct;
  WristSensorSample get leftWrist => _leftWrist;
  WristSensorSample get rightWrist => _rightWrist;
  double get deltaM => _wristSma;
  double get bilateralAsymmetryScore => (_compositeRiskScore * 100.0).clamp(0.0, 100.0);
  bool get isPpgMotionArtifactGated => _isPpgMotionArtifactGated;
  String get ppgSignalQuality => _ppgSignalQuality;
  List<PoincarePoint> get poincarePoints => List.unmodifiable(_poincarePoints);
  int get rrSampleCount => _rrIntervalsMs.length;
  double get rmssdMs => _rmssdMs;
  double get sdnnMs => _sdnnMs;
  double get pnn50Pct => _pnn50Pct;
  double get cvRr => _cvRr;
  double get sd1 => _sd1;
  double get sd2 => _sd2;
  double get sdRatio => _sdRatio;
  int get stressScore => _stressScore;
  bool get isAfibDetected => _isAfibDetected;
  String get rhythmSourceLabel => _rhythmSourceLabel;
  HarActivityType get currentHarActivity => _currentHarActivity;
  double get compositeRiskScore => _compositeRiskScore;
  DateTime get lastNormalMovementAt => _lastNormalMovementAt;
  DateTime? get timeLastKnownWell => _timeLastKnownWell;
  DateTime? get symptomOnsetTime => _timeLastKnownWell;
  int get promptCountdownSeconds => _promptCountdownSeconds;

  bool get isPreparingArmDrift => _isPreparingArmDrift;
  int get prepareSecondsRemaining => _prepareSecondsRemaining;
  bool get hasTrueIbiSensor => _hasTrueIbiSensor;
  bool get needsMicPermission => _needsMicPermission;
  String? get speechPermissionError => _speechPermissionError;
  int get pronatorDriftSecondsRemaining => _pronatorDriftSecondsRemaining;
  double get currentPitchDeg => _currentPitchDeg;
  double get currentRollDeg => _currentRollDeg;
  double get armDropDriftDeg => _armDropDriftDeg;
  double get pronationRollDriftDeg => _pronationRollDriftDeg;
  double get rightArmDriftAngleDegrees => math.max(_armDropDriftDeg, _pronationRollDriftDeg);
  double get maxArmDriftDeg => _maxArmDriftDeg;
  double get maxPronationDriftDeg => _maxPronationDriftDeg;
  double get microTremorDegPerSec => _microTremorDegPerSec;
  bool get isPronatorDriftFailed => _isPronatorDriftFailed;

  bool get isRecordingSpeech => _isRecordingSpeech;
  SpeechCheckResult? get lastSpeechCheck => _lastSpeechCheck;
  String? get lastDispatchedSmsPreview => _lastDispatchedSmsPreview;

  Duration get remainingGoldenHourTime {
    final anchor = _timeLastKnownWell ?? _lastNormalMovementAt;
    final elapsed = DateTime.now().difference(anchor);
    final remaining = goldenHourWindow - elapsed;
    return remaining.isNegative ? Duration.zero : remaining;
  }

  /// ==========================================================================
  /// 1. TIẾP NHẬN CẢM BIẾN THẬT TỪ SAMSUNG GALAXY WATCH 5
  /// ==========================================================================

  /// Gia tốc kế 3 trục thật (đơn vị g): dùng lọc nhiễu PPG & cập nhật mốc TLKW
  void ingestWatchAccelerometer({
    required double axG,
    required double ayG,
    required double azG,
  }) {
    final svm = math.sqrt(axG * axG + ayG * ayG + azG * azG);
    final dynamicG = (svm - 1.0).abs();

    // Motion Artifact Gating: nếu cổ tay vung mạnh (> 0.65g động) -> không thu mẫu RR/HRV
    if (dynamicG > 0.65) {
      _isPpgMotionArtifactGated = true;
      _ppgSignalQuality = 'ĐANG VẬN ĐỘNG (Tạm lọc nhiễu quang học PPG)';
    } else {
      _isPpgMotionArtifactGated = false;
      _ppgSignalQuality = _rrIntervalsMs.length >= 10
          ? 'TỐT (${_rrIntervalsMs.length} nhịp sạch)'
          : 'TỐT (Đang thu thập nhịp BioActive)';
    }

    _recentSvmWindow.add(dynamicG);
    if (_recentSvmWindow.length > 25) _recentSvmWindow.removeAt(0);
    _wristSma = _recentSvmWindow.reduce((a, b) => a + b) / _recentSvmWindow.length;

    // Tính phương sai chuyển động thật
    double varSum = 0.0;
    for (final v in _recentSvmWindow) {
      varSum += (v - _wristSma) * (v - _wristSma);
    }
    final variance = varSum / _recentSvmWindow.length;
    final isActive = _wristSma >= 0.12;

    if (isActive && _state == StrokeVerificationState.monitoring) {
      _lastNormalMovementAt = DateTime.now();
    }

    _leftWrist = WristSensorSample(
      ax: axG * 9.80665,
      ay: ayG * 9.80665,
      az: azG * 9.80665,
      sma: double.parse(_wristSma.toStringAsFixed(3)),
      vectorMagnitude: double.parse((svm * 9.80665).toStringAsFixed(2)),
      variance: double.parse(variance.toStringAsFixed(4)),
      isMotionActive: isActive,
    );

    if (_wristSma < 0.06) {
      final h = DateTime.now().hour;
      _currentHarActivity = (h >= 22 || h <= 6) ? HarActivityType.sleeping : HarActivityType.resting;
    } else if (_wristSma > 0.35) {
      _currentHarActivity = HarActivityType.walking;
    } else {
      _currentHarActivity = HarActivityType.resting;
    }
  }

  /// Tiếp nhận góc xoay thật (Pitch/Roll độ) từ RotationVector của Watch 5
  void ingestWatchOrientation({
    required double pitchDeg,
    required double rollDeg,
  }) {
    _currentPitchDeg = double.parse(pitchDeg.toStringAsFixed(1));
    _currentRollDeg = double.parse(rollDeg.toStringAsFixed(1));

    if (_state == StrokeVerificationState.pronatorDriftTest && !_isPreparingArmDrift) {
      _baselinePitchDeg ??= _currentPitchDeg;
      _baselineRollDeg ??= _currentRollDeg;

      _armDropDriftDeg = double.parse((_currentPitchDeg - _baselinePitchDeg!).abs().toStringAsFixed(1));
      _pronationRollDriftDeg = double.parse(_angularDiffDeg(_currentRollDeg, _baselineRollDeg!).toStringAsFixed(1));
      if (_armDropDriftDeg > _maxArmDriftDeg) _maxArmDriftDeg = _armDropDriftDeg;
      if (_pronationRollDriftDeg > _maxPronationDriftDeg) {
        _maxPronationDriftDeg = _pronationRollDriftDeg;
      }
      notifyListeners();
    }
  }

  /// Tiếp nhận tốc độ góc Gyroscope thật để đo độ run rẩy (Micro-Tremor)
  void ingestWatchGyroscope(double omegaDegPerSec) {
    if (_state == StrokeVerificationState.pronatorDriftTest) {
      _microTremorDegPerSec = double.parse(
        ((_microTremorDegPerSec * 0.7) + (omegaDegPerSec * 0.3)).toStringAsFixed(1),
      );
    }
  }

  double _angularDiffDeg(double a, double b) {
    var diff = (a - b).abs() % 360.0;
    if (diff > 180.0) diff = 360.0 - diff;
    return diff;
  }

  /// Tiếp nhận khoảng cách từng nhịp đập thật (IBI ms) từ TYPE_HEART_BEAT
  void ingestRealBeatIntervalMs(
    double rrMs, {
    String source = 'TYPE_HEART_BEAT',
  }) {
    if (_isPpgMotionArtifactGated) return;
    if (rrMs < 300.0 || rrMs > 1800.0) return;

    _hasTrueIbiSensor = true;
    _rrIntervalsMs.add(rrMs);
    if (_rrIntervalsMs.length > 48) {
      _rrIntervalsMs.removeAt(0);
    }
    _rhythmSourceLabel = 'TYPE_HEART_BEAT (IBI phần cứng thật)';
    _recomputeRealHrvAndPoincare();
  }

  /// Khi ROM chỉ mở TYPE_HEART_RATE (BPM nguyên, không có IBI từng nhịp):
  /// KHÔNG dùng BPM nguyên để giả lập HRV/AFib vì sai nguyên lý sinh học; chỉ ghi nhận xu hướng HR.
  void ingestHeartRateBpm(int bpm) {
    if (bpm < 35 || bpm > 220) return;
    if (_isPpgMotionArtifactGated) return;
    if (!_hasTrueIbiSensor) {
      _rhythmSourceLabel = 'Xu hướng nhịp tim (ROM không mở IBI)';
      _recalculateCompositeRisk();
      notifyListeners();
    }
  }

  /// Tính toán thật RMSSD, SDNN, pNN50, CV-RR, Poincaré (SD1, SD2) & Sàng lọc Loạn nhịp
  void _recomputeRealHrvAndPoincare() {
    if (_rrIntervalsMs.length < 4) {
      notifyListeners();
      return;
    }

    final n = _rrIntervalsMs.length;
    final mean = _rrIntervalsMs.reduce((a, b) => a + b) / n;

    double varSum = 0.0;
    for (final rr in _rrIntervalsMs) {
      varSum += (rr - mean) * (rr - mean);
    }
    final sdnn = math.sqrt(varSum / (n - 1));

    double diffSqSum = 0.0;
    int nn50 = 0;
    final points = <PoincarePoint>[];
    for (int i = 0; i < n - 1; i++) {
      final r1 = _rrIntervalsMs[i];
      final r2 = _rrIntervalsMs[i + 1];
      final d = (r2 - r1).abs();
      diffSqSum += d * d;
      if (d > 50.0) nn50++;
      points.add(PoincarePoint(r1, r2));
    }
    final rmssd = math.sqrt(diffSqSum / (n - 1));
    final pnn50 = (nn50 / (n - 1)) * 100.0;
    final cvRr = mean > 0 ? sdnn / mean : 0.0;

    // Công thức chuẩn toán học cho biểu đồ Poincaré:
    // SD1 = RMSSD / sqrt(2) ; SD2 = sqrt(2*SDNN^2 - 0.5*RMSSD^2)
    final sd1 = rmssd / math.sqrt2;
    final sd2Inner = math.max(1.0, (2.0 * sdnn * sdnn) - (0.5 * rmssd * rmssd));
    final sd2 = math.sqrt(sd2Inner);
    final sdRatio = sd2 > 0 ? sd1 / sd2 : 0.0;

    // Stress Index (0 - 100): RMSSD cao (>65ms) -> thư giãn (~15-30); RMSSD thấp (<20ms) -> căng thẳng cao (75-95)
    final stress = (100.0 - ((rmssd.clamp(10.0, 95.0) - 10.0) / 85.0) * 85.0).round().clamp(5, 98);

    // Sàng lọc loạn nhịp / Rung nhĩ (Irregular Rhythm Screening) trên >= 16 nhịp sạch
    final irregularSuspected = n >= 16 && cvRr >= 0.16 && sdRatio >= 0.65 && rmssd >= 85.0;

    _poincarePoints = points;
    _rmssdMs = double.parse(rmssd.toStringAsFixed(1));
    _sdnnMs = double.parse(sdnn.toStringAsFixed(1));
    _pnn50Pct = double.parse(pnn50.toStringAsFixed(1));
    _cvRr = double.parse(cvRr.toStringAsFixed(3));
    _sd1 = double.parse(sd1.toStringAsFixed(1));
    _sd2 = double.parse(sd2.toStringAsFixed(1));
    _sdRatio = double.parse(sdRatio.toStringAsFixed(2));
    _stressScore = stress;
    _isAfibDetected = irregularSuspected;

    _recalculateCompositeRisk();
    notifyListeners();
  }

  void _recalculateCompositeRisk() {
    double risk = 0.08;
    if (_isAfibDetected) risk += 0.35;
    if (_isPronatorDriftFailed) risk += 0.45;
    if (_lastSpeechCheck != null && _lastSpeechCheck!.completed && !_lastSpeechCheck!.passed) {
      risk += 0.30;
    }
    final hr = PedometerService.instance.heartRate;
    if (!_isPpgMotionArtifactGated && hr > 0 && (hr > 125 || hr < 45)) {
      risk += 0.22;
    }
    _compositeRiskScore = double.parse(risk.clamp(0.05, 0.99).toStringAsFixed(2));
  }

  /// ==========================================================================
  /// 2. LUỒNG CẢNH BÁO TĂNG CẤP & BÀI TEST THẬT BE-FAST (TAY 10s + GIỌNG NÓI 4s)
  /// ==========================================================================

  void triggerPromptLevel1({String? reason}) {
    _timeLastKnownWell ??= _lastNormalMovementAt;
    _state = StrokeVerificationState.promptLevel1;
    _promptCountdownSeconds = 30;
    notifyListeners();

    _promptTimer?.cancel();
    _promptTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_promptCountdownSeconds > 0) {
        _promptCountdownSeconds--;
        notifyListeners();
      } else {
        timer.cancel();
        _triggerPromptLevel2();
      }
    });
  }

  void _triggerPromptLevel2() {
    _state = StrokeVerificationState.promptLevel2;
    _promptCountdownSeconds = 20;
    notifyListeners();

    _promptTimer?.cancel();
    _promptTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_promptCountdownSeconds > 0) {
        _promptCountdownSeconds--;
        notifyListeners();
      } else {
        timer.cancel();
        triggerEmergencyGoldenHourDispatch();
      }
    });
  }

  void respondByUser({required String method}) {
    _promptTimer?.cancel();
    if (_isAfibDetected || _compositeRiskScore >= 0.45) {
      // Nếu có dấu hiệu sinh tồn bất thường -> yêu cầu kiểm tra cơ lực 10s thật trước khi bỏ qua
      startPronatorDriftTest();
    } else {
      resolveAsSafe(reason: 'Người đeo xác nhận an toàn qua $method');
    }
  }

  /// Bước A: Bài kiểm tra Pronator Drift 10 giây THẬT (đo sụp tay & xoay sấp từ RotationVector)
  void startPronatorDriftTest({bool autoAdvanceToSpeech = true, int prepareSeconds = 2}) {
    _promptTimer?.cancel();
    _pronatorDriftTimer?.cancel();
    _state = StrokeVerificationState.pronatorDriftTest;
    _isPreparingArmDrift = prepareSeconds > 0;
    _prepareSecondsRemaining = prepareSeconds.clamp(0, 5);
    _pronatorDriftSecondsRemaining = 10;
    _baselinePitchDeg = _isPreparingArmDrift ? null : _currentPitchDeg;
    _baselineRollDeg = _isPreparingArmDrift ? null : _currentRollDeg;
    _armDropDriftDeg = 0.0;
    _pronationRollDriftDeg = 0.0;
    _maxArmDriftDeg = 0.0;
    _maxPronationDriftDeg = 0.0;
    _microTremorDegPerSec = 0.0;
    _driftExceedSeconds = 0;
    _isPronatorDriftFailed = false;
    _lastSpeechCheck = null;
    _needsMicPermission = false;
    _speechPermissionError = null;
    notifyListeners();

    _pronatorDriftTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_state != StrokeVerificationState.pronatorDriftTest) {
        timer.cancel();
        return;
      }

      if (_isPreparingArmDrift) {
        if (_prepareSecondsRemaining > 1) {
          _prepareSecondsRemaining--;
          notifyListeners();
          return;
        }
        // Kết thúc 2s chuẩn bị: khóa mốc góc thẳng tay + rung phản hồi
        _isPreparingArmDrift = false;
        _prepareSecondsRemaining = 0;
        _baselinePitchDeg = _currentPitchDeg;
        _baselineRollDeg = _currentRollDeg;
        try {
          HapticFeedback.mediumImpact();
        } catch (_) {}
        notifyListeners();
        return;
      }

      if (_armDropDriftDeg >= 15.0 || _pronationRollDriftDeg >= 20.0) {
        _driftExceedSeconds++;
        if (_driftExceedSeconds >= 2) {
          _isPronatorDriftFailed = true;
        }
      }

      if (_pronatorDriftSecondsRemaining > 1) {
        _pronatorDriftSecondsRemaining--;
        notifyListeners();
      } else {
        timer.cancel();
        _pronatorDriftSecondsRemaining = 0;
        _finishPronatorDriftTest(autoAdvanceToSpeech: autoAdvanceToSpeech);
      }
    });
  }

  @visibleForTesting
  void finishPronatorDriftNowForTest({bool autoAdvanceToSpeech = false}) {
    _pronatorDriftTimer?.cancel();
    if (_maxArmDriftDeg >= 15.0 || _maxPronationDriftDeg >= 20.0) {
      _isPronatorDriftFailed = true;
    }
    _finishPronatorDriftTest(autoAdvanceToSpeech: autoAdvanceToSpeech);
  }

  void _finishPronatorDriftTest({required bool autoAdvanceToSpeech}) {
    _recalculateCompositeRisk();
    if (_isPronatorDriftFailed) {
      // Nếu cơ lực tay dương tính -> chuyển sang kiểm tra giọng nói nhanh 4s hoặc gọi 115 ngay
      if (autoAdvanceToSpeech) {
        startSpeechCheckTest();
      } else {
        triggerEmergencyGoldenHourDispatch();
      }
      return;
    }

    if (autoAdvanceToSpeech) {
      startSpeechCheckTest();
    } else {
      resolveAsSafe(
        reason:
            'Vượt qua bài kiểm tra cơ lực 10s (Sụp tay tối đa ${_maxArmDriftDeg.toStringAsFixed(1)}°, Xoay sấp ${_maxPronationDriftDeg.toStringAsFixed(1)}°)',
      );
    }
  }

  /// Bước B: Kiểm tra giọng nói & phản xạ 4 giây qua Micro thật của Galaxy Watch 5
  Future<SpeechCheckResult> startSpeechCheckTest({int durationMs = 4000}) async {
    _pronatorDriftTimer?.cancel();
    _state = StrokeVerificationState.speechCheckTest;
    _isRecordingSpeech = true;
    _needsMicPermission = false;
    _speechPermissionError = null;
    _lastSpeechCheck = null;
    notifyListeners();

    Map<String, dynamic> raw;
    try {
      if (voiceRecorderOverrideForTest != null) {
        raw = await voiceRecorderOverrideForTest!(durationMs);
      } else if (!WatchSyncManager.kIsTesting) {
        final res = await _watchNativeChannel.invokeMethod<dynamic>(
          'recordWatchVoiceSample',
          {'durationMs': durationMs},
        );
        raw = res is Map ? Map<String, dynamic>.from(res) : {'success': false};
      } else {
        raw = {'success': false, 'error': 'TEST_NO_MIC'};
      }
    } catch (e) {
      raw = {'success': false, 'error': e.toString()};
    }

    final rawCode = (raw['code'] ?? raw['error'] ?? '').toString();
    if (rawCode.contains('PERMISSION_REQUIRED') || rawCode.contains('PERMISSION_REQUESTED')) {
      _isRecordingSpeech = false;
      _needsMicPermission = true;
      _speechPermissionError =
          'Vui lòng cấp quyền Micro trên đồng hồ rồi bấm Kiểm tra lại (không kích hoạt báo động nhầm).';
      final permResult = SpeechCheckResult(
        completed: false,
        hasVoice: false,
        voiceEnergyDb: -90.0,
        speechRatio: 0.0,
        firstVoiceDelayMs: -1,
        pauseTransitions: 0,
        passed: false,
        summaryVi: _speechPermissionError!,
      );
      _lastSpeechCheck = permResult;
      notifyListeners();
      return permResult;
    }

    final hasVoice = raw['hasVoice'] == true;
    final db = (raw['voiceEnergyDb'] as num?)?.toDouble() ?? -90.0;
    final ratio = (raw['speechRatio'] as num?)?.toDouble() ?? 0.0;
    final delayMs = (raw['firstVoiceDelayMs'] as num?)?.toInt() ?? -1;
    final pauses = (raw['pauseTransitions'] as num?)?.toInt() ?? 0;

    // Đạt nếu có giọng nói rõ, tỷ lệ nói >= 15% và phản xạ trong < 2.8 giây
    final passed = hasVoice && ratio >= 0.15 && (delayMs >= 0 && delayMs <= 2800);
    final summary = passed
        ? 'Giọng nói rõ (${db.toStringAsFixed(1)} dB, phản xạ ${(delayMs / 1000).toStringAsFixed(1)}s)'
        : (!hasVoice
            ? 'Không ghi nhận giọng nói (Im lặng / Nói không ra tiếng)'
            : 'Giọng yếu hoặc ngập ngừng kéo dài (${db.toStringAsFixed(1)} dB, trễ ${(delayMs / 1000).toStringAsFixed(1)}s)');

    final result = SpeechCheckResult(
      completed: true,
      hasVoice: hasVoice,
      voiceEnergyDb: db,
      speechRatio: ratio,
      firstVoiceDelayMs: delayMs,
      pauseTransitions: pauses,
      passed: passed,
      summaryVi: summary,
    );

    _isRecordingSpeech = false;
    _lastSpeechCheck = result;
    _recalculateCompositeRisk();

    // Gửi báo cáo kết quả BE-FAST về Phone/Backend
    WatchSyncManager.instance.emitStrokeBefastResult(toBefastSummaryPayload());

    if (_isPronatorDriftFailed || !passed) {
      await triggerEmergencyGoldenHourDispatch();
    } else {
      resolveAsSafe(reason: 'Đạt cả 2 bước BE-FAST (Cơ lực tay & Giọng nói ổn định)');
    }
    return result;
  }

  /// ==========================================================================
  /// 3. KÍCH HOẠT CẤP CỨU GIỜ VÀNG ĐỘT QUỴ (TLKW 4.5H) VỚI DỮ LIỆU NGƯỜI DÙNG THẬT
  /// ==========================================================================
  Future<void> triggerEmergencyGoldenHourDispatch({
    String? customFullName,
    String? customEmergencyPhone,
    String? customBloodType,
    String? customMedications,
    String? customLocationText,
  }) async {
    _promptTimer?.cancel();
    _pronatorDriftTimer?.cancel();
    _state = StrokeVerificationState.emergencyActivated;
    _timeLastKnownWell ??= _lastNormalMovementAt;
    notifyListeners();

    final sync = WatchSyncManager.instance;
    final userName = (customFullName != null && customFullName.trim().isNotEmpty)
        ? customFullName.trim()
        : sync.medicalFullName;
    final icePhone = (customEmergencyPhone != null && customEmergencyPhone.trim().isNotEmpty)
        ? customEmergencyPhone.trim()
        : sync.medicalEmergencyPhone;
    final bloodType = (customBloodType != null && customBloodType.trim().isNotEmpty)
        ? customBloodType.trim()
        : sync.medicalBloodType;
    final meds = (customMedications != null && customMedications.trim().isNotEmpty)
        ? customMedications.trim()
        : (sync.medicalMedications.isNotEmpty ? sync.medicalMedications : 'Chưa ghi nhận');
    final locationLabel = (customLocationText != null && customLocationText.trim().isNotEmpty)
        ? customLocationText.trim()
        : 'Tọa độ GPS đồng bộ trực tiếp trên SafeSolo TOC';

    final onsetStr =
        '${_timeLastKnownWell!.hour.toString().padLeft(2, '0')}:${_timeLastKnownWell!.minute.toString().padLeft(2, '0')}';
    final hr = PedometerService.instance.heartRate;

    final smsMessage =
        'SAFESOLO SOS ĐỘT QUỴ! Người dùng $userName có dấu hiệu BE-FAST bất thường trên Galaxy Watch 5. '
        'MỐC GIỜ VÀNG (TLKW): $onsetStr (cửa sổ 4.5h tiêu sợi huyết). '
        'Cơ lực tay: sụp ${_maxArmDriftDeg.toStringAsFixed(0)}° / xoay sấp ${_maxPronationDriftDeg.toStringAsFixed(0)}°. '
        'HR: ${hr > 0 ? "$hr bpm" : "--"}, HRV RMSSD: ${_rmssdMs.toStringAsFixed(0)}ms, '
        'Loạn nhịp: ${_isAfibDetected ? "NGHI NGỜ" : "CHƯA GHI NHẬN"}. '
        'Nhóm máu: $bloodType. Thuốc: $meds. Vị trí: $locationLabel. $samdLegalDisclaimer';

    _lastDispatchedSmsPreview = smsMessage;

    if (icePhone.isNotEmpty) {
      try {
        await OfflineSosService.instance.sendDirectSms(
          phoneNumber: icePhone,
          message: smsMessage,
          fallbackToComposer: false,
        );
      } catch (e) {
        debugPrint('[StrokeDefense] SMS dispatch warning: $e');
      }
    }

    if (!WatchSyncManager.kIsTesting) {
      try {
        final telUri = Uri.parse('tel:115');
        if (await canLaunchUrl(telUri)) {
          await launchUrl(telUri);
        }
      } catch (_) {}
    }

    final payload = {
      ...toBefastSummaryPayload(),
      'userName': userName,
      'bloodType': bloodType,
      'medications': meds,
      'smsPreview': smsMessage,
      'alert': 'CẤP CỨU ĐỘT QUỴ BE-FAST · TLKW $onsetStr (Sụp tay ${_maxArmDriftDeg.toStringAsFixed(0)}°, Xoay sấp ${_maxPronationDriftDeg.toStringAsFixed(0)}°)',
    };

    WatchSyncManager.instance.emitStrokeGoldenHourEmergency(payload);
    PedometerService.instance.emitWatchEmergencyAlert(
      type: 'STROKE_GOLDEN_HOUR_EMERGENCY',
      message: 'CẤP CỨU ĐỘT QUỴ - MỐC GIỜ VÀNG $onsetStr: $smsMessage',
      extra: payload,
    );
  }

  void resolveAsSafe({String reason = 'Người dùng phản hồi bình thường'}) {
    _promptTimer?.cancel();
    _pronatorDriftTimer?.cancel();
    _isRecordingSpeech = false;
    _state = StrokeVerificationState.safeResolved;
    _isPronatorDriftFailed = false;
    _recalculateCompositeRisk();
    notifyListeners();

    if (!WatchSyncManager.kIsTesting) {
      Future.delayed(const Duration(seconds: 3), () {
        if (_state == StrokeVerificationState.safeResolved) {
          _state = StrokeVerificationState.monitoring;
          _timeLastKnownWell = null;
          notifyListeners();
        }
      });
    }
  }

  Map<String, dynamic> toBefastSummaryPayload() {
    return {
      'mode': 'SINGLE_WRIST_GALAXY_WATCH_5',
      'timeLastKnownWell': (_timeLastKnownWell ?? _lastNormalMovementAt).toIso8601String(),
      'pronatorDriftPassed': !_isPronatorDriftFailed,
      'maxArmDriftDeg': _maxArmDriftDeg,
      'maxPronationDriftDeg': _maxPronationDriftDeg,
      'microTremorDegPerSec': _microTremorDegPerSec,
      if (_lastSpeechCheck != null) 'speechCheck': _lastSpeechCheck!.toJson(),
      'hrvRmssdMs': _rmssdMs,
      'hrvSdnnMs': _sdnnMs,
      'cvRr': _cvRr,
      'sd1': _sd1,
      'sd2': _sd2,
      'sdRatio': _sdRatio,
      'stressScore': _stressScore,
      'irregularRhythmSuspected': _isAfibDetected,
      'rhythmSource': _rhythmSourceLabel,
      'compositeRisk': _compositeRiskScore,
      'harActivity': _currentHarActivity.name,
    };
  }

  void resetToMonitoring() {
    _promptTimer?.cancel();
    _pronatorDriftTimer?.cancel();
    _isRecordingSpeech = false;
    _state = StrokeVerificationState.monitoring;
    _timeLastKnownWell = null;
    _isPronatorDriftFailed = false;
    _armDropDriftDeg = 0.0;
    _pronationRollDriftDeg = 0.0;
    _maxArmDriftDeg = 0.0;
    _maxPronationDriftDeg = 0.0;
    _lastSpeechCheck = null;
    _recalculateCompositeRisk();
    notifyListeners();
  }

  @visibleForTesting
  void resetForTesting() {
    resetToMonitoring();
    _rrIntervalsMs.clear();
    _poincarePoints = const [];
    _rmssdMs = 0.0;
    _sdnnMs = 0.0;
    _pnn50Pct = 0.0;
    _cvRr = 0.0;
    _sd1 = 0.0;
    _sd2 = 0.0;
    _sdRatio = 0.0;
    _stressScore = 0;
    _isAfibDetected = false;
    _hasTrueIbiSensor = false;
    _isPreparingArmDrift = false;
    _needsMicPermission = false;
    _speechPermissionError = null;
    _isPpgMotionArtifactGated = false;
    _lastDispatchedSmsPreview = null;
    voiceRecorderOverrideForTest = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _promptTimer?.cancel();
    _pronatorDriftTimer?.cancel();
    super.dispose();
  }
}
