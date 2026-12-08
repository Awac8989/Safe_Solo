import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'edge_ml_suite_service.dart';

/// Các mức độ nhạy té ngã trên Galaxy Watch 5
enum FallSensitivityProfile {
  elderlyHigh, // Người cao tuổi / Demo nhạy cao: Impact >= 2.2g, Gyro >= 145°/s, Stillness 3s
  standard,    // Hằng ngày tiêu chuẩn: Impact >= 2.6g, Gyro >= 180°/s, Stillness 4s
  sportStrict, // Vận động mạnh chống báo giả: Impact >= 3.2g, Gyro >= 220°/s, Stillness 5s
}

/// Phân loại cú ngã phát hiện từ đa cảm biến Watch 5
enum DetectedFallType {
  none,
  hardFall,               // Ngã cứng / trượt chân / ngã cầu thang
  softSlumpStrokeSuspect, // Khuỵu ngã mềm nghi đột quỵ / ngất xỉu
}

/// Các pha của Bộ lọc Fusion Chống Báo Động Giả 4 Pha (Accel + Gyro + Baro + Off-Body + PPG)
enum FallFusionPhase {
  idleMonitoring,
  stillnessOffBodyCheck,
  ppgAndCountdown,
  confirmedSos,
  rejectedOffWrist,
  rejectedLowRotationBump,
  rejectedPostImpactMotion,
  cancelledByRecoveryWalk,
  cancelledByUser,
}

class FallFusionConfirmedEvent {
  const FallFusionConfirmedEvent({
    required this.peakSvmG,
    required this.tiltAngleDegrees,
    required this.stillnessRatio,
    required this.isOffWrist,
    required this.heartRateAtImpact,
    required this.spO2AtImpact,
    required this.ppgAnomalyReason,
    required this.fusionConfidence,
    required this.gForceWaveform,
    required this.ppgWaveform,
    required this.timestamp,
    this.fallType = DetectedFallType.hardFall,
    this.peakGyroDegPerSec = 0.0,
    this.baroAltitudeDeltaM = 0.0,
    this.orientationDeltaDeg = 0.0,
    this.hadFreeFall = false,
  });

  final double peakSvmG;
  final double tiltAngleDegrees;
  final double stillnessRatio;
  final bool isOffWrist;
  final int heartRateAtImpact;
  final int spO2AtImpact;
  final String ppgAnomalyReason;
  final double fusionConfidence;
  final List<double> gForceWaveform;
  final List<double> ppgWaveform;
  final DateTime timestamp;
  final DetectedFallType fallType;
  final double peakGyroDegPerSec;
  final double baroAltitudeDeltaM;
  final double orientationDeltaDeg;
  final bool hadFreeFall;

  String get fallTypeApiCode =>
      fallType == DetectedFallType.softSlumpStrokeSuspect
          ? 'SOFT_SLUMP_STROKE_SUSPECT'
          : 'HARD_FALL';
}

/// ============================================================================
/// SAFESOLO - BỘ LỌC FUSION 4 PHA ĐA CẢM BIẾN SAMSUNG GALAXY WATCH 5
/// Pha 1: Tiền va chạm (Free-Fall <0.6g) + Xung va chạm Accel + Xoay thân Gyro + Sụt áp Barometer
/// Pha 2: Kiểm chứng đổi tư thế (RotationVector) + Bất động 3–5s (hoặc 12s ngã mềm) + Off-Body == false
/// Pha 3: Rung 15s chờ hủy + PPG BioActive + Tự hủy thông minh nếu đứng dậy đi lại (>= 5 bước)
/// Pha 4: Xác nhận SOS (Hard Fall hoặc Soft Slump nghi Đột quỵ)
/// ============================================================================
class FallFusionEngine extends ChangeNotifier {
  FallFusionEngine._();
  static final FallFusionEngine instance = FallFusionEngine._();

  @visibleForTesting
  FallFusionEngine.testable({DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  DateTime Function() _clock = DateTime.now;

  @visibleForTesting
  void setClockForTesting(DateTime Function() clock) {
    _clock = clock;
  }

  static const double defaultImpactThresholdG = 2.6;
  static const int defaultStillnessWindowMs = 4000;
  static const int defaultCountdownSeconds = 15;
  static const int defaultSoftSlumpStillnessMs = 12000;
  static const int recoveryWalkStepsThreshold = 5;

  /// Khoảng cách góc ngắn nhất giữa 2 góc Euler (độ), tránh báo giả qua biên ±180°.
  static double shortestAngleDeltaDeg(double a, double b) {
    final diff = (a - b).abs() % 360.0;
    return diff > 180.0 ? 360.0 - diff : diff;
  }

  FallSensitivityProfile _sensitivityProfile = FallSensitivityProfile.standard;
  double impactThresholdG = defaultImpactThresholdG;
  double gyroThresholdDegPerSec = 180.0;
  int stillnessWindowMs = defaultStillnessWindowMs;
  int softSlumpStillnessWindowMs = defaultSoftSlumpStillnessMs;
  int countdownSeconds = defaultCountdownSeconds;

  FallFusionPhase _phase = FallFusionPhase.idleMonitoring;
  DetectedFallType _detectedFallType = DetectedFallType.none;
  DateTime? _impactAt;
  DateTime? _lastTriggerAt;
  DateTime? _freeFallSeenAt;

  // Accelerometer state
  double _currentSvmG = 1.0;
  double _peakSvmG = 1.0;
  double _impactTiltAngle = 0.0;
  int _stillSamples = 0;
  int _activeSamples = 0;
  double _stillnessRatio = 1.0;
  final List<DateTime> _oscillationPeaks = [];
  DateTime? _lastOscillationPeakAt;

  // Gyroscope state
  bool _hasGyroSamples = false;
  double _currentGyroDegPerSec = 0.0;
  double _peakGyroWindowDegPerSec = 0.0;
  DateTime? _peakGyroAt;
  double _impactPeakGyroDegPerSec = 0.0;

  // Barometer state (altitude delta in meters over 2.5s rolling window)
  bool _hasBarometerSamples = false;
  double _currentPressureHpa = 0.0;
  double _currentAltitudeM = 0.0;
  double _baroAltitudeDeltaM = 0.0;
  double _impactBaroDeltaM = 0.0;
  final List<({DateTime time, double altM})> _baroWindow = [];

  // Rotation Vector / Orientation state (rolling 2.5s baseline window)
  bool _hasOrientationSamples = false;
  double _currentPitchDeg = 0.0;
  double _currentRollDeg = 0.0;
  double _preImpactPitchDeg = 0.0;
  double _preImpactRollDeg = 0.0;
  double _orientationDeltaDeg = 0.0;
  final List<({DateTime time, double pitch, double roll})> _orientWindow = [];

  // Recovery step counter during Phase 3 countdown
  int _recoveryStepsInCountdown = 0;
  bool _hadFreeFallBeforeImpact = false;

  // Vitals state (0 = chưa có số đo thật từ BioActive)
  bool _isOffWrist = false;
  int _heartRate = 0;
  int _baselineHrBeforeImpact = 0;
  int _spO2 = 0;
  int _countdownRemaining = 0;
  int _falseAlarmsBlockedCount = 0;
  String? _rejectedReason;
  String _ppgAnomalyReason = 'Đang chờ tín hiệu PPG thật';
  double _fusionConfidence = 0.0;
  FallMlClass? _lastMlFallClass;
  double _lastMlFallConfidence = 0.0;
  int _mlFalseAlarmsSuppressedCount = 0;
  Timer? _countdownTimer;

  // Rolling 32-sample waveforms for Phone & Web Admin TOC Drawer (chỉ chứa mẫu thật)
  final List<double> _gForceWaveform = <double>[];
  final List<double> _ppgWaveform = <double>[];

  void Function(FallFusionConfirmedEvent event)? onConfirmedFall;
  void Function(FallFusionPhase phase, String reason)? onFalseAlarmBlocked;
  void Function(int secondsRemaining, double peakSvmG, String ppgNote)? onPhase3CountdownStarted;
  void Function(int secondsRemaining)? onPhase3Tick;

  // Getters
  FallSensitivityProfile get sensitivityProfile => _sensitivityProfile;
  String get sensitivityApiCode {
    switch (_sensitivityProfile) {
      case FallSensitivityProfile.elderlyHigh:
        return 'ELDERLY_HIGH';
      case FallSensitivityProfile.standard:
        return 'STANDARD';
      case FallSensitivityProfile.sportStrict:
        return 'SPORT_STRICT';
    }
  }

  String get sensitivityLabelVi {
    switch (_sensitivityProfile) {
      case FallSensitivityProfile.elderlyHigh:
        return 'Nhạy cao (Người cao tuổi)';
      case FallSensitivityProfile.standard:
        return 'Tiêu chuẩn (Hằng ngày)';
      case FallSensitivityProfile.sportStrict:
        return 'Thể thao (Chống báo giả mạnh)';
    }
  }

  FallFusionPhase get phase => _phase;
  DetectedFallType get detectedFallType => _detectedFallType;
  double get currentSvmG => _currentSvmG;
  double get peakSvmG => _peakSvmG;
  double get impactTiltAngle => _impactTiltAngle;
  double get stillnessRatio => _stillnessRatio;
  double get currentGyroDegPerSec => _currentGyroDegPerSec;
  double get peakGyroDegPerSec => _impactPeakGyroDegPerSec;
  double get currentPressureHpa => _currentPressureHpa;
  double get baroAltitudeDeltaM => _impactBaroDeltaM != 0.0 ? _impactBaroDeltaM : _baroAltitudeDeltaM;
  double get orientationDeltaDeg => _orientationDeltaDeg;
  bool get hasGyroSamples => _hasGyroSamples;
  bool get hasBarometerSamples => _hasBarometerSamples;
  bool get hasOrientationSamples => _hasOrientationSamples;
  bool get hadFreeFallBeforeImpact => _hadFreeFallBeforeImpact;
  int get recoveryStepsInCountdown => _recoveryStepsInCountdown;
  bool get isOffWrist => _isOffWrist;
  int get heartRate => _heartRate;
  int get spO2 => _spO2;
  int get countdownRemaining => _countdownRemaining;
  int get falseAlarmsBlockedCount => _falseAlarmsBlockedCount;
  String? get rejectedReason => _rejectedReason;
  String get ppgAnomalyReason => _ppgAnomalyReason;
  double get fusionConfidence => _fusionConfidence;
  FallMlClass? get lastMlFallClass => _lastMlFallClass;
  double get lastMlFallConfidence => _lastMlFallConfidence;
  int get mlFalseAlarmsSuppressedCount => _mlFalseAlarmsSuppressedCount;
  List<double> get gForceWaveform => List.unmodifiable(_gForceWaveform);
  List<double> get ppgWaveform => List.unmodifiable(_ppgWaveform);

  String get phaseApiCode {
    switch (_phase) {
      case FallFusionPhase.idleMonitoring:
        return 'IDLE_MONITORING';
      case FallFusionPhase.stillnessOffBodyCheck:
        return 'STILLNESS_OFFBODY_CHECK';
      case FallFusionPhase.ppgAndCountdown:
        return 'PPG_AND_COUNTDOWN';
      case FallFusionPhase.confirmedSos:
        return 'CONFIRMED_SOS';
      case FallFusionPhase.rejectedOffWrist:
        return 'REJECTED_OFF_WRIST';
      case FallFusionPhase.rejectedLowRotationBump:
        return 'REJECTED_LOW_ROTATION_BUMP';
      case FallFusionPhase.rejectedPostImpactMotion:
        return 'REJECTED_POST_IMPACT_MOTION';
      case FallFusionPhase.cancelledByRecoveryWalk:
        return 'CANCELLED_RECOVERY_WALK';
      case FallFusionPhase.cancelledByUser:
        return 'CANCELLED_BY_USER';
    }
  }

  /// Chọn mức nhạy té ngã phù hợp với đối tượng sử dụng
  void setSensitivityProfile(FallSensitivityProfile profile) {
    _sensitivityProfile = profile;
    switch (profile) {
      case FallSensitivityProfile.elderlyHigh:
        impactThresholdG = 2.2;
        gyroThresholdDegPerSec = 145.0;
        stillnessWindowMs = 3000;
        break;
      case FallSensitivityProfile.standard:
        impactThresholdG = 2.6;
        gyroThresholdDegPerSec = 180.0;
        stillnessWindowMs = 4000;
        break;
      case FallSensitivityProfile.sportStrict:
        impactThresholdG = 3.2;
        gyroThresholdDegPerSec = 220.0;
        stillnessWindowMs = 5000;
        break;
    }
    notifyListeners();
  }

  /// Cập nhật dữ liệu Off-body & BioActive PPG mới nhất từ Watch 5
  void updateVitals({
    int? heartRate,
    int? spO2,
    required bool isOffWrist,
  }) {
    _isOffWrist = isOffWrist;
    if (heartRate != null && heartRate > 0) {
      if (_phase == FallFusionPhase.idleMonitoring) {
        _baselineHrBeforeImpact = heartRate;
      }
      _heartRate = heartRate;
      _ppgWaveform.add(heartRate.toDouble());
      if (_ppgWaveform.length > 32) {
        _ppgWaveform.removeAt(0);
      }
    }
    if (spO2 != null && spO2 > 0) {
      _spO2 = spO2;
    }

    if (_isOffWrist &&
        (_phase == FallFusionPhase.stillnessOffBodyCheck ||
            _phase == FallFusionPhase.ppgAndCountdown)) {
      _rejectFalseAlarm(
        FallFusionPhase.rejectedOffWrist,
        'Watch tháo khỏi cổ tay (Off-Body = true) -> Chặn báo động giả rơi bàn',
      );
      return;
    }
    notifyListeners();
  }

  /// Tiếp nhận mẫu Con quay hồi chuyển 3 trục (rad/s) từ Galaxy Watch 5
  void ingestGyroscope({
    required double gxRad,
    required double gyRad,
    required double gzRad,
    DateTime? timestamp,
  }) {
    final now = timestamp ?? _clock();
    final omegaDeg = math.sqrt(gxRad * gxRad + gyRad * gyRad + gzRad * gzRad) * (180.0 / math.pi);
    _hasGyroSamples = true;
    _currentGyroDegPerSec = double.parse(omegaDeg.toStringAsFixed(1));
    if (_peakGyroAt == null ||
        now.difference(_peakGyroAt!).inMilliseconds > 1800 ||
        omegaDeg > _peakGyroWindowDegPerSec) {
      _peakGyroWindowDegPerSec = _currentGyroDegPerSec;
      _peakGyroAt = now;
    }
    if (_phase == FallFusionPhase.stillnessOffBodyCheck &&
        _currentGyroDegPerSec > _impactPeakGyroDegPerSec) {
      _impactPeakGyroDegPerSec = _currentGyroDegPerSec;
    }
  }

  /// Tiếp nhận áp suất khí quyển (hPa) & cao độ (m) từ Barometer thật của Watch 5
  void ingestBarometer({
    required double pressureHpa,
    double? altitudeMeters,
    DateTime? timestamp,
  }) {
    if (pressureHpa < 300.0 || pressureHpa > 1200.0) return;
    final now = timestamp ?? _clock();
    final altM = altitudeMeters ??
        44330.0 * (1.0 - math.pow(pressureHpa / 1013.25, 0.190295).toDouble());
    _hasBarometerSamples = true;
    _currentPressureHpa = double.parse(pressureHpa.toStringAsFixed(2));
    _currentAltitudeM = altM;
    _baroWindow.add((time: now, altM: altM));
    _baroWindow.removeWhere((e) => now.difference(e.time).inMilliseconds > 2500);

    var maxAlt = altM;
    for (final sample in _baroWindow) {
      if (sample.altM > maxAlt) maxAlt = sample.altM;
    }
    _baroAltitudeDeltaM = double.parse((altM - maxAlt).toStringAsFixed(2));
    if (_phase == FallFusionPhase.stillnessOffBodyCheck &&
        _baroAltitudeDeltaM < _impactBaroDeltaM) {
      _impactBaroDeltaM = _baroAltitudeDeltaM;
    }
  }

  /// Tiếp nhận góc nghiêng cơ thể (Pitch / Roll) từ Rotation Vector thật của Watch 5
  void ingestOrientation({
    required double pitchDeg,
    required double rollDeg,
    DateTime? timestamp,
  }) {
    final now = timestamp ?? _clock();
    _hasOrientationSamples = true;
    _currentPitchDeg = pitchDeg;
    _currentRollDeg = rollDeg;
    _orientWindow.add((time: now, pitch: pitchDeg, roll: rollDeg));
    _orientWindow.removeWhere((e) => now.difference(e.time).inMilliseconds > 2500);

    if (_phase == FallFusionPhase.idleMonitoring && _orientWindow.isNotEmpty) {
      // Mốc tư thế trước va chạm lấy mẫu đầu cửa sổ trượt 2.5s (không bị ghi đè bởi cú ngã!)
      _preImpactPitchDeg = _orientWindow.first.pitch;
      _preImpactRollDeg = _orientWindow.first.roll;
    }

    if (_phase == FallFusionPhase.stillnessOffBodyCheck) {
      final delta = math.max(
        shortestAngleDeltaDeg(_currentPitchDeg, _preImpactPitchDeg),
        shortestAngleDeltaDeg(_currentRollDeg, _preImpactRollDeg),
      );
      if (delta > _orientationDeltaDeg) {
        _orientationDeltaDeg = double.parse(delta.toStringAsFixed(1));
      }
    }
  }

  /// Tự hủy thông minh nếu người đeo đứng dậy đi lại bình thường trong 15s đếm ngược
  void ingestStepDetected() {
    if (_phase != FallFusionPhase.ppgAndCountdown) return;
    _recoveryStepsInCountdown++;
    if (_recoveryStepsInCountdown >= recoveryWalkStepsThreshold) {
      _rejectFalseAlarm(
        FallFusionPhase.cancelledByRecoveryWalk,
        'Người đeo đã đứng dậy đi lại ($_recoveryStepsInCountdown bước) -> Tự hủy báo động té ngã',
      );
    } else {
      notifyListeners();
    }
  }

  /// Tiếp nhận mẫu gia tốc kế 3 trục (đơn vị g) theo thời gian thực
  void ingestAccelerometer({
    required double axG,
    required double ayG,
    required double azG,
    DateTime? timestamp,
  }) {
    final now = timestamp ?? _clock();
    final svm = math.sqrt(axG * axG + ayG * ayG + azG * azG);
    final safeSvm = svm > 0.001 ? svm : 0.001;
    final tiltDeg = math.acos((azG.abs() / safeSvm).clamp(0.0, 1.0)) * (180.0 / math.pi);

    _currentSvmG = double.parse(svm.toStringAsFixed(2));
    _gForceWaveform.add(_currentSvmG);
    if (_gForceWaveform.length > 32) {
      _gForceWaveform.removeAt(0);
    }

    if (svm < 0.60) {
      _freeFallSeenAt = now;
    }

    // Pha 1 -> Phát hiện xung va chạm (Hard Fall) hoặc Khuỵu mềm nghi Đột quỵ (Soft Slump)
    if (_phase == FallFusionPhase.idleMonitoring ||
        _phase == FallFusionPhase.rejectedOffWrist ||
        _phase == FallFusionPhase.rejectedLowRotationBump ||
        _phase == FallFusionPhase.rejectedPostImpactMotion ||
        _phase == FallFusionPhase.cancelledByRecoveryWalk ||
        _phase == FallFusionPhase.cancelledByUser ||
        _phase == FallFusionPhase.confirmedSos) {
      final inCooldown = _lastTriggerAt != null &&
          now.difference(_lastTriggerAt!).inSeconds < 15;
      if (inCooldown) return;

      final recentGyroPeak = (_peakGyroAt != null &&
              now.difference(_peakGyroAt!).inMilliseconds <= 1800)
          ? _peakGyroWindowDegPerSec
          : _currentGyroDegPerSec;
      final hadFreeFall = _freeFallSeenAt != null &&
          now.difference(_freeFallSeenAt!).inMilliseconds >= 40 &&
          now.difference(_freeFallSeenAt!).inMilliseconds <= 950;
      final orientDelta = _hasOrientationSamples
          ? math.max(
              shortestAngleDeltaDeg(_currentPitchDeg, _preImpactPitchDeg),
              shortestAngleDeltaDeg(_currentRollDeg, _preImpactRollDeg),
            )
          : 0.0;
      final hasBaroDrop = _hasBarometerSamples && _baroAltitudeDeltaM <= -0.40;

      // Nhóm 46: Lọc rung lắc nhịp điệu lặp lại (>= 3 đỉnh >= 1.85g trong 1.2s) không kèm rơi tự do / sụt áp
      if (svm >= 1.85 &&
          (_lastOscillationPeakAt == null ||
              now.difference(_lastOscillationPeakAt!).inMilliseconds >= 120)) {
        _lastOscillationPeakAt = now;
        _oscillationPeaks.add(now);
      }
      _oscillationPeaks.removeWhere(
        (t) => now.difference(t).inMilliseconds > 1200,
      );
      final isRhythmicShake = _oscillationPeaks.length >= 3;

      // Nhánh A: Hard Fall (SVM >= impactThresholdG)
      if (svm >= impactThresholdG) {
        if (isRhythmicShake && !hadFreeFall && !hasBaroDrop) {
          _peakSvmG = _currentSvmG;
          _rejectFalseAlarm(
            FallFusionPhase.rejectedLowRotationBump,
            'Phát hiện rung lắc nhịp điệu lặp lại (${_oscillationPeaks.length} nhịp/1.2s) -> Chặn báo động giả',
          );
          return;
        }
        if (_isOffWrist) {
          _peakSvmG = _currentSvmG;
          _impactTiltAngle = double.parse(tiltDeg.toStringAsFixed(1));
          _rejectFalseAlarm(
            FallFusionPhase.rejectedOffWrist,
            'Va chạm ${_currentSvmG}G khi đồng hồ đang tháo tay (Off-Body = true) -> Chặn báo giả',
          );
          return;
        }

        // Nếu Gyroscope thật đang hoạt động -> yêu cầu có xoay thân / rơi tự do / sụt áp / đổi góc để loại vỗ tay & đập bàn
        if (_hasGyroSamples &&
            recentGyroPeak < gyroThresholdDegPerSec &&
            !hadFreeFall &&
            !hasBaroDrop &&
            orientDelta < 50.0) {
          _peakSvmG = _currentSvmG;
          _impactPeakGyroDegPerSec = recentGyroPeak;
          _rejectFalseAlarm(
            FallFusionPhase.rejectedLowRotationBump,
            'Va chạm ${_currentSvmG}G nhưng thiếu góc xoay thân (Gyro ${recentGyroPeak.round()}°/s < ${gyroThresholdDegPerSec.round()}°/s) -> Chặn báo giả vỗ tay/đập bàn',
          );
          return;
        }

        // Chế độ thể thao nghiêm ngặt nếu có Barometer: bắt buộc thấy sụt cao độ hoặc rơi tự do
        if (_sensitivityProfile == FallSensitivityProfile.sportStrict &&
            _hasBarometerSamples &&
            !hasBaroDrop &&
            !hadFreeFall &&
            recentGyroPeak < 280.0) {
          _rejectFalseAlarm(
            FallFusionPhase.rejectedLowRotationBump,
            'Chế độ Thể thao: không ghi nhận sụt cao độ Barometer (Δh=${_baroAltitudeDeltaM}m) -> Chặn báo giả',
          );
          return;
        }

        _beginPhase2Check(
          now: now,
          fallType: DetectedFallType.hardFall,
          tiltDeg: tiltDeg,
          gyroPeak: recentGyroPeak,
          orientDelta: orientDelta,
          hadFreeFall: hadFreeFall,
        );
        return;
      }

      // Nhánh B: Soft Slump / Stroke Collapse (va chạm nhẹ 1.6g–impactG + gục đổi góc >= 60°)
      if (!_isOffWrist &&
          _hasOrientationSamples &&
          svm >= 1.60 &&
          orientDelta >= 60.0 &&
          tiltDeg >= 58.0) {
        _beginPhase2Check(
          now: now,
          fallType: DetectedFallType.softSlumpStrokeSuspect,
          tiltDeg: tiltDeg,
          gyroPeak: recentGyroPeak,
          orientDelta: orientDelta,
          hadFreeFall: hadFreeFall,
        );
      }
      return;
    }

    // Pha 2 -> Đánh giá bất động + Off-Body == false
    if (_phase == FallFusionPhase.stillnessOffBodyCheck) {
      if (_currentSvmG > _peakSvmG) _peakSvmG = _currentSvmG;
      if (tiltDeg > _impactTiltAngle) {
        _impactTiltAngle = double.parse(tiltDeg.toStringAsFixed(1));
      }

      if (_isOffWrist) {
        _rejectFalseAlarm(
          FallFusionPhase.rejectedOffWrist,
          'Watch bị tháo tay trong cửa sổ kiểm chứng bất động (Off-Body = true)',
        );
        return;
      }

      final impactTime = _impactAt ?? now;
      final elapsedMs = now.difference(impactTime).inMilliseconds;
      final requiredWindowMs =
          _detectedFallType == DetectedFallType.softSlumpStrokeSuspect
              ? softSlumpStillnessWindowMs
              : stillnessWindowMs;

      if (elapsedMs >= 900) {
        final dev = (svm - 1.0).abs();
        final gyroStill = !_hasGyroSamples || _currentGyroDegPerSec < 45.0;
        if (dev < 0.45 && gyroStill) {
          _stillSamples++;
        } else {
          _activeSamples++;
        }
      }

      if (elapsedMs >= requiredWindowMs) {
        final total = _stillSamples + _activeSamples;
        _stillnessRatio = total > 0 ? (_stillSamples / total) : 1.0;

        if (_stillnessRatio < 0.60) {
          _rejectFalseAlarm(
            FallFusionPhase.rejectedPostImpactMotion,
            'Sau va chạm vẫn cử động bình thường (Tỉ lệ bất động ${(_stillnessRatio * 100).round()}% < 60%)',
          );
          return;
        }

        if (_detectedFallType == DetectedFallType.softSlumpStrokeSuspect) {
          final hrDelta = (_heartRate > 0 && _baselineHrBeforeImpact > 0)
              ? (_heartRate - _baselineHrBeforeImpact).abs()
              : 0;
          final hrAbnormal = (_heartRate >= 115) ||
              (_heartRate > 0 && _heartRate <= 48) ||
              hrDelta >= 20;
          if (!hrAbnormal && _stillnessRatio < 0.85) {
            _rejectFalseAlarm(
              FallFusionPhase.rejectedPostImpactMotion,
              'Nằm xuống nhẹ nhưng sinh tồn ổn định -> Không phải ngã khuỵu đột quỵ',
            );
            return;
          }
        }

        _enterPhase3PpgAndCountdown(now);
      }
    }
  }

  void _beginPhase2Check({
    required DateTime now,
    required DetectedFallType fallType,
    required double tiltDeg,
    required double gyroPeak,
    required double orientDelta,
    required bool hadFreeFall,
  }) {
    _phase = FallFusionPhase.stillnessOffBodyCheck;
    _detectedFallType = fallType;
    _impactAt = now;
    _peakSvmG = _currentSvmG;
    _impactTiltAngle = double.parse(tiltDeg.toStringAsFixed(1));
    _impactPeakGyroDegPerSec = double.parse(gyroPeak.toStringAsFixed(1));
    _impactBaroDeltaM = _baroAltitudeDeltaM;
    _orientationDeltaDeg = double.parse(orientDelta.toStringAsFixed(1));
    _hadFreeFallBeforeImpact = hadFreeFall;
    _stillSamples = 0;
    _activeSamples = 0;
    _stillnessRatio = 0.0;
    _recoveryStepsInCountdown = 0;
    _rejectedReason = null;
    notifyListeners();
  }

  void _enterPhase3PpgAndCountdown(DateTime now) {
    final shouldProceed = _evaluatePpgAndConfidence();
    if (!shouldProceed) {
      return; // ML-1 rejected false alarm before entering countdown
    }
    _phase = FallFusionPhase.ppgAndCountdown;
    _lastTriggerAt = now;
    _countdownRemaining = countdownSeconds;
    _recoveryStepsInCountdown = 0;
    notifyListeners();

    onPhase3CountdownStarted?.call(_countdownRemaining, _peakSvmG, _ppgAnomalyReason);

    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_phase != FallFusionPhase.ppgAndCountdown) {
        timer.cancel();
        return;
      }
      if (_isOffWrist) {
        timer.cancel();
        _rejectFalseAlarm(
          FallFusionPhase.rejectedOffWrist,
          'Đồng hồ tháo khỏi tay trong lúc đếm ngược -> Chặn báo động giả',
        );
        return;
      }
      if (_countdownRemaining > 1) {
        _countdownRemaining--;
        onPhase3Tick?.call(_countdownRemaining);
        notifyListeners();
      } else {
        timer.cancel();
        _countdownRemaining = 0;
        confirmPhase3Now();
      }
    });
  }

  bool _evaluatePpgAndConfidence() {
    final reasons = <String>[];
    double conf = 0.68;

    if (_hadFreeFallBeforeImpact) {
      conf += 0.07;
      reasons.add('Rơi tự do');
    }
    if (_peakSvmG >= 4.0) {
      conf += 0.10;
    } else if (_peakSvmG >= 2.5) {
      conf += 0.05;
    }
    if (_impactPeakGyroDegPerSec >= gyroThresholdDegPerSec) {
      conf += 0.07;
      reasons.add('Xoay ${_impactPeakGyroDegPerSec.round()}°/s');
    }
    if (_hasBarometerSamples && _impactBaroDeltaM <= -0.40) {
      conf += 0.08;
      reasons.add('Sụt áp ${_impactBaroDeltaM.toStringAsFixed(2)}m');
    }
    if (_stillnessRatio >= 0.85) conf += 0.06;

    if (_heartRate >= 115) {
      reasons.add('Nhịp tim tăng vọt $_heartRate BPM');
      conf += 0.09;
    } else if (_heartRate <= 48 && _heartRate > 0) {
      reasons.add('Nhịp tim tụt thấp $_heartRate BPM');
      conf += 0.10;
    }
    if (_spO2 < 92 && _spO2 > 0) {
      reasons.add('SpO2 hạ $_spO2%');
      conf += 0.10;
    }

    if (_detectedFallType == DetectedFallType.softSlumpStrokeSuspect) {
      reasons.insert(0, 'Ngã khuỵu mềm nghi đột quỵ');
    }

    // Nhóm 37 (ML-1): Phân loại 5 lớp vận động & té ngã trên thiết bị (.tflite)
    // Giữ nguyên khóa vật lý Off-Body và tự động nhận diện ngã khuỵu mềm / va chạm xe mạnh.
    if (EdgeMlSuiteService.instance.isFallModelReady) {
      final now = _clock();
      final hrDelta = (_heartRate > 0 && _baselineHrBeforeImpact > 0)
          ? (_heartRate - _baselineHrBeforeImpact).toDouble()
          : null;
      final spo2Drop = _spO2 > 0 ? (98.0 - _spO2).clamp(0.0, 20.0) : null;
      final pred = EdgeMlSuiteService.instance.classifyFallEvent(
        peakSvmG: _peakSvmG,
        freeFallMinG: _hadFreeFallBeforeImpact ? 0.35 : 0.85,
        peakGyroDegPerSec: _hasGyroSamples ? _impactPeakGyroDegPerSec : null,
        baroAltitudeDeltaM: _hasBarometerSamples ? _impactBaroDeltaM : null,
        orientationDeltaDeg: _hasOrientationSamples ? _orientationDeltaDeg : _impactTiltAngle,
        stillnessRatio: _stillnessRatio,
        postImpactSteps: _recoveryStepsInCountdown,
        hrDeltaBpm: hrDelta,
        spo2Drop: spo2Drop,
        isOffWrist: _isOffWrist,
        isNightFlag: now.hour >= 22 || now.hour < 5,
      );
      _lastMlFallClass = pred.predictedClass;
      _lastMlFallConfidence = pred.confidence;
      EdgeMlSuiteService.instance.reportEdgeTelemetryAsync(
        modelId: 'ML1_FALL_5CLASS',
        entityType: 'INCIDENT',
        entityId: 'fall_${now.millisecondsSinceEpoch}',
        predictedLabel: pred.predictedClass.name.toUpperCase(),
        predictedScore: pred.confidence,
        backend: pred.backend,
        latencyUs: pred.latencyUs,
        features: {
          'peakSvmG': _peakSvmG,
          'stillnessRatio': _stillnessRatio,
          'postImpactSteps': _recoveryStepsInCountdown,
          'isNightFlag': now.hour >= 22 || now.hour < 5,
        },
        imputedFields: [
          if (hrDelta == null) 'hrDeltaBpm',
          if (spo2Drop == null) 'spo2Drop',
        ],
        guardsTriggered: _isOffWrist ? const ['OFF_WRIST_GUARD'] : const [],
      );
      if (pred.isSoftSlumpStroke && pred.confidence >= 0.72) {
        _detectedFallType = DetectedFallType.softSlumpStrokeSuspect;
        if (!reasons.any((r) => r.contains('đột quỵ'))) {
          reasons.insert(0, 'Nghi ngã khuỵu đột quỵ cần kiểm tra');
        }
        conf = math.max(conf, pred.confidence);
      } else if (pred.isVehicularCrash && pred.confidence >= 0.75) {
        reasons.insert(0, 'Nghi va chạm giao thông mạnh');
        conf = math.max(conf, pred.confidence);
      } else if (pred.isEmergency) {
        conf = (conf * 0.6 + pred.confidence * 0.4).clamp(0.0, 0.99);
      } else if (pred.isFalseAlarm && pred.confidence >= 0.80) {
        _mlFalseAlarmsSuppressedCount++;
        final hasAcuteVitalsEmergency =
            _heartRate >= 115 ||
            (_heartRate > 0 && _heartRate <= 48) ||
            (_spO2 > 0 && _spO2 < 92);
        if (!hasAcuteVitalsEmergency &&
            _detectedFallType != DetectedFallType.softSlumpStrokeSuspect) {
          _rejectFalseAlarm(
            FallFusionPhase.rejectedLowRotationBump,
            'AI ML-1 xác định chuyển động bình thường (${pred.predictedClass.name}, ${(pred.confidence * 100).round()}%) -> Chặn báo động giả',
          );
          return false;
        }
      }
    }

    if (_ppgAnomalyReason.isEmpty && _heartRate == 0) {
      _ppgAnomalyReason = 'Bất động kéo dài (chưa có tín hiệu PPG cổ tay)';
    } else if (reasons.isEmpty) {
      _ppgAnomalyReason = _heartRate > 0
          ? 'PPG ổn định ($_heartRate BPM${_spO2 > 0 ? ', SpO2 $_spO2%' : ''}) + Bất động kéo dài'
          : 'Bất động kéo dài';
    } else {
      _ppgAnomalyReason = reasons.join(' · ');
    }
    _fusionConfidence = double.parse(conf.clamp(0.0, 0.99).toStringAsFixed(2));
    return true;
  }

  /// Xác nhận hết 15s (hoặc dùng trong unit test để chốt Pha 3) -> Phát SOS Fusion
  FallFusionConfirmedEvent confirmPhase3Now() {
    _countdownTimer?.cancel();
    _countdownRemaining = 0;
    _evaluatePpgAndConfidence();
    _phase = FallFusionPhase.confirmedSos;
    notifyListeners();

    final event = FallFusionConfirmedEvent(
      peakSvmG: _peakSvmG,
      tiltAngleDegrees: _impactTiltAngle,
      stillnessRatio: double.parse(_stillnessRatio.toStringAsFixed(2)),
      isOffWrist: _isOffWrist,
      heartRateAtImpact: _heartRate,
      spO2AtImpact: _spO2,
      ppgAnomalyReason: _ppgAnomalyReason,
      fusionConfidence: _fusionConfidence,
      gForceWaveform: List<double>.from(_gForceWaveform),
      ppgWaveform: List<double>.from(_ppgWaveform),
      timestamp: _clock(),
      fallType: _detectedFallType == DetectedFallType.none
          ? DetectedFallType.hardFall
          : _detectedFallType,
      peakGyroDegPerSec: _impactPeakGyroDegPerSec,
      baroAltitudeDeltaM: _impactBaroDeltaM,
      orientationDeltaDeg: _orientationDeltaDeg,
      hadFreeFall: _hadFreeFallBeforeImpact,
    );
    onConfirmedFall?.call(event);
    return event;
  }

  void _rejectFalseAlarm(FallFusionPhase rejectedPhase, String reason) {
    _countdownTimer?.cancel();
    _phase = rejectedPhase;
    _rejectedReason = reason;
    _falseAlarmsBlockedCount++;
    _countdownRemaining = 0;
    _fusionConfidence = 0.0;
    _recoveryStepsInCountdown = 0;
    notifyListeners();
    onFalseAlarmBlocked?.call(rejectedPhase, reason);
  }

  /// Người dùng bấm Hủy ("Tôi ổn") trong 15s Pha 3
  void cancelCurrentAlert() {
    _countdownTimer?.cancel();
    _countdownRemaining = 0;
    _recoveryStepsInCountdown = 0;
    _phase = FallFusionPhase.cancelledByUser;
    _rejectedReason = 'Người đeo xác nhận an toàn trong 15s chờ hủy';
    notifyListeners();
  }

  @visibleForTesting
  void resetForTesting() {
    _countdownTimer?.cancel();
    _phase = FallFusionPhase.idleMonitoring;
    _detectedFallType = DetectedFallType.none;
    _impactAt = null;
    _lastTriggerAt = null;
    _freeFallSeenAt = null;
    _currentSvmG = 1.0;
    _peakSvmG = 1.0;
    _impactTiltAngle = 0.0;
    _stillSamples = 0;
    _activeSamples = 0;
    _stillnessRatio = 1.0;
    _hasGyroSamples = false;
    _currentGyroDegPerSec = 0.0;
    _peakGyroWindowDegPerSec = 0.0;
    _peakGyroAt = null;
    _impactPeakGyroDegPerSec = 0.0;
    _hasBarometerSamples = false;
    _currentPressureHpa = 0.0;
    _currentAltitudeM = 0.0;
    _baroAltitudeDeltaM = 0.0;
    _impactBaroDeltaM = 0.0;
    _baroWindow.clear();
    _orientWindow.clear();
    _hasOrientationSamples = false;
    _currentPitchDeg = 0.0;
    _currentRollDeg = 0.0;
    _preImpactPitchDeg = 0.0;
    _preImpactRollDeg = 0.0;
    _orientationDeltaDeg = 0.0;
    _recoveryStepsInCountdown = 0;
    _hadFreeFallBeforeImpact = false;
    _isOffWrist = false;
    _heartRate = 0;
    _baselineHrBeforeImpact = 0;
    _spO2 = 0;
    _countdownRemaining = 0;
    _falseAlarmsBlockedCount = 0;
    _rejectedReason = null;
    _ppgAnomalyReason = 'Đang chờ tín hiệu PPG thật';
    _fusionConfidence = 0.0;
    _sensitivityProfile = FallSensitivityProfile.standard;
    impactThresholdG = defaultImpactThresholdG;
    gyroThresholdDegPerSec = 180.0;
    stillnessWindowMs = defaultStillnessWindowMs;
    softSlumpStillnessWindowMs = defaultSoftSlumpStillnessMs;
    countdownSeconds = defaultCountdownSeconds;
    _gForceWaveform.clear();
    _ppgWaveform.clear();
    _oscillationPeaks.clear();
    _lastOscillationPeakAt = null;
    notifyListeners();
  }

  Map<String, dynamic> toFusionPayload() {
    return {
      'phase': phaseApiCode,
      'fallType': _detectedFallType == DetectedFallType.softSlumpStrokeSuspect
          ? 'SOFT_SLUMP_STROKE_SUSPECT'
          : 'HARD_FALL',
      'sensitivityProfile': sensitivityApiCode,
      'peakSvmG': _peakSvmG,
      'currentSvmG': _currentSvmG,
      'peakGyroDegPerSec': _impactPeakGyroDegPerSec,
      'baroAltitudeDeltaM': _impactBaroDeltaM,
      'orientationDeltaDeg': _orientationDeltaDeg,
      'hadFreeFall': _hadFreeFallBeforeImpact,
      'tiltAngle': _impactTiltAngle,
      'stillnessRatio': double.parse(_stillnessRatio.toStringAsFixed(2)),
      'isOffWrist': _isOffWrist,
      'heartRateAtImpact': _heartRate,
      'spo2AtImpact': _spO2,
      'ppgAnomalyReason': _ppgAnomalyReason,
      'confidence': _fusionConfidence,
      'falseAlarmsBlockedCount': _falseAlarmsBlockedCount,
      if (_rejectedReason != null) 'rejectedReason': _rejectedReason,
    };
  }
}
