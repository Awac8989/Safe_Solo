import 'dart:math' as math;

enum PhoneMotionAlertType { fallDetected, shakeSos }

enum PhoneFallRejectionReason {
  none,
  rhythmicShake,
  insufficientImpact,
  insufficientOrientationDelta,
  postImpactMotion,
  cooldown,
}

class PhoneMotionTrigger {
  const PhoneMotionTrigger({
    required this.type,
    required this.peakLinearMs2,
    required this.peakTotalG,
    required this.orientationDeltaDeg,
    required this.stillnessRatio,
    required this.hadFreeFall,
    required this.reason,
    required this.timestamp,
  });

  final PhoneMotionAlertType type;
  final double peakLinearMs2;
  final double peakTotalG;
  final double orientationDeltaDeg;
  final double stillnessRatio;
  final bool hadFreeFall;
  final String reason;
  final DateTime timestamp;
}

class _ShakePeakSample {
  const _ShakePeakSample({
    required this.time,
    required this.ux,
    required this.uy,
    required this.uz,
    required this.magnitude,
  });

  final DateTime time;
  final double ux;
  final double uy;
  final double uz;
  final double magnitude;
}

/// Nhóm 46: Bộ lọc vật lý 5 tầng cho cảm biến điện thoại (Foreground & Background).
///
/// Loại bỏ triệt để báo té ngã giả khi lắc nhẹ điện thoại, đi bộ, đặt máy xuống bàn:
/// 1. Anti-Shake Rhythmic Oscillation Filter: phát hiện dao động lắc lặp lại (>= 3 đỉnh trong 1.2s)
///    và chặn ngay không cho nhận nhầm thành cú té ngã.
/// 2. Free-Fall + High-Impact Gate: yêu cầu có pha rơi tự do (< 0.58g >= 80ms) + va đập (>= 3.0g / 24 m/s²)
///    HOẶC va đập cực mạnh (>= 4.2g / 35 m/s²) kèm xoay thân (>= 200°/s hoặc đổi góc >= 55°).
/// 3. Orientation Delta Check (>= 45°): so sánh vector trọng lực trước và sau va chạm.
/// 4. Post-Impact Stillness Verification (1.0s -> 5.0s, >= 80% mẫu yên tĩnh).
/// 5. Calibrated Shake-SOS (theo `shakeSensitivity` 1..5, yêu cầu đảo chiều vector + cooldown 45s/90s).
class PhoneMotionGuard {
  PhoneMotionGuard({DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;

  static const double _gravityMs2 = 9.80665;
  static const int _fallCooldownSeconds = 90;
  static const int _shakeCooldownSeconds = 45;
  static const int _stillnessSettleDelayMs = 1000;
  static const int _stillnessWindowEndMs = 5000;
  static const double _requiredStillnessRatio = 0.80;

  // Total accelerometer (includes gravity) & gravity orientation baseline
  bool _hasTotalAccel = false;
  double _lastSvmG = 1.0;
  double _baseGx = 0.0;
  double _baseGy = 0.0;
  double _baseGz = 1.0;
  bool _hasBaselineGravity = false;
  double _currGx = 0.0;
  double _currGy = 0.0;
  double _currGz = 1.0;

  // Free-fall tracking
  DateTime? _freeFallStartAt;
  DateTime? _lastValidFreeFallEndAt;

  // Gyroscope peak window
  bool _hasGyro = false;
  double _latestGyroDegPerSec = 0.0;
  double _peakGyroWindowDegPerSec = 0.0;
  DateTime? _peakGyroAt;

  // Anti-shake oscillation history (1.2s rolling window)
  final List<DateTime> _oscillationPeaks = [];
  DateTime? _lastOscillationPeakAt;

  // Calibrated Shake-SOS tracking (requires direction reversals)
  final List<_ShakePeakSample> _shakeReversals = [];
  DateTime? _lastShakeSignalAt;

  // Fall candidate state
  DateTime? _fallCandidateAt;
  double _candidatePeakLinearMs2 = 0.0;
  double _candidatePeakTotalG = 0.0;
  double _candidatePreGx = 0.0;
  double _candidatePreGy = 0.0;
  double _candidatePreGz = 1.0;
  bool _candidateHadBaselineGravity = false;
  bool _candidateHadFreeFall = false;
  double _candidatePeakGyroDeg = 0.0;
  int _stillSamples = 0;
  int _activeSamples = 0;
  int _postImpactBouncePeaks = 0;
  DateTime? _lastFallSignalAt;

  PhoneFallRejectionReason _lastRejectionReason = PhoneFallRejectionReason.none;
  int _falseAlarmsBlockedCount = 0;

  PhoneFallRejectionReason get lastRejectionReason => _lastRejectionReason;
  int get falseAlarmsBlockedCount => _falseAlarmsBlockedCount;
  bool get hasPendingFallCandidate => _fallCandidateAt != null;

  /// Trả về cấu hình (ngưỡng m/s², số lần đảo chiều, cửa sổ ms) theo mức nhạy 1..5.
  static ({double thresholdMs2, int requiredReversals, int windowMs})
      shakeConfigForSensitivity(int sensitivity) {
    final clamped = sensitivity.clamp(1, 5);
    switch (clamped) {
      case 1:
        return (thresholdMs2: 34.0, requiredReversals: 5, windowMs: 1800);
      case 2:
        return (thresholdMs2: 29.0, requiredReversals: 4, windowMs: 1800);
      case 3:
        return (thresholdMs2: 24.0, requiredReversals: 4, windowMs: 1800);
      case 4:
        return (thresholdMs2: 20.0, requiredReversals: 3, windowMs: 1800);
      case 5:
      default:
        return (thresholdMs2: 17.5, requiredReversals: 3, windowMs: 1800);
    }
  }

  void reset() {
    _hasTotalAccel = false;
    _lastSvmG = 1.0;
    _hasBaselineGravity = false;
    _freeFallStartAt = null;
    _lastValidFreeFallEndAt = null;
    _hasGyro = false;
    _latestGyroDegPerSec = 0.0;
    _peakGyroWindowDegPerSec = 0.0;
    _peakGyroAt = null;
    _oscillationPeaks.clear();
    _lastOscillationPeakAt = null;
    _shakeReversals.clear();
    _lastShakeSignalAt = null;
    _clearFallCandidate();
    _lastFallSignalAt = null;
    _lastRejectionReason = PhoneFallRejectionReason.none;
    _falseAlarmsBlockedCount = 0;
  }

  void _clearFallCandidate() {
    _fallCandidateAt = null;
    _candidatePeakLinearMs2 = 0.0;
    _candidatePeakTotalG = 0.0;
    _candidateHadFreeFall = false;
    _candidatePeakGyroDeg = 0.0;
    _stillSamples = 0;
    _activeSamples = 0;
    _postImpactBouncePeaks = 0;
  }

  void _rejectCandidate(PhoneFallRejectionReason reason) {
    _lastRejectionReason = reason;
    _falseAlarmsBlockedCount++;
    _clearFallCandidate();
  }

  double _angleBetweenDeg(
    double ax,
    double ay,
    double az,
    double bx,
    double by,
    double bz,
  ) {
    final normA = math.sqrt(ax * ax + ay * ay + az * az);
    final normB = math.sqrt(bx * bx + by * by + bz * bz);
    if (normA < 1e-6 || normB < 1e-6) return 0.0;
    final dot = ((ax * bx + ay * by + az * bz) / (normA * normB)).clamp(-1.0, 1.0);
    return math.acos(dot) * (180.0 / math.pi);
  }

  bool _hadRecentFreeFall(DateTime now) {
    final endAt = _lastValidFreeFallEndAt;
    if (endAt == null) return false;
    final elapsedMs = now.difference(endAt).inMilliseconds;
    return elapsedMs >= 0 && elapsedMs <= 950;
  }

  double _recentGyroPeak(DateTime now) {
    if (_peakGyroAt != null && now.difference(_peakGyroAt!).inMilliseconds <= 1800) {
      return _peakGyroWindowDegPerSec;
    }
    return _latestGyroDegPerSec;
  }

  void _recordOscillationPeak(DateTime now) {
    if (_lastOscillationPeakAt != null &&
        now.difference(_lastOscillationPeakAt!).inMilliseconds < 120) {
      return;
    }
    _lastOscillationPeakAt = now;
    _oscillationPeaks.add(now);
    _oscillationPeaks.removeWhere(
      (t) => now.difference(t).inMilliseconds > 1200,
    );
  }

  bool _isRhythmicShaking(DateTime now) {
    _oscillationPeaks.removeWhere(
      (t) => now.difference(t).inMilliseconds > 1200,
    );
    return _oscillationPeaks.length >= 3;
  }

  /// Nạp dữ liệu con quay hồi chuyển (rad/s) nếu thiết bị có hỗ trợ.
  void ingestGyroscope({
    required double gxRad,
    required double gyRad,
    required double gzRad,
    DateTime? timestamp,
  }) {
    final now = timestamp ?? _clock();
    _hasGyro = true;
    final omegaDeg =
        math.sqrt(gxRad * gxRad + gyRad * gyRad + gzRad * gzRad) *
        (180.0 / math.pi);
    _latestGyroDegPerSec = omegaDeg;
    if (_peakGyroAt == null ||
        now.difference(_peakGyroAt!).inMilliseconds > 1800 ||
        omegaDeg >= _peakGyroWindowDegPerSec) {
      _peakGyroWindowDegPerSec = omegaDeg;
      _peakGyroAt = now;
    }
    if (_fallCandidateAt != null && omegaDeg > _candidatePeakGyroDeg) {
      _candidatePeakGyroDeg = omegaDeg;
    }
  }

  /// Nạp gia tốc kế tổng (có trọng lực, m/s²) từ `accelerometerEventStream()`.
  /// Cung cấp đo pha rơi tự do (< 0.58g), tổng lực G (SVM) và góc đổi hướng trọng lực.
  PhoneMotionTrigger? ingestTotalAccelerometer({
    required double ax,
    required double ay,
    required double az,
    bool fallDetectionEnabled = false,
    DateTime? timestamp,
  }) {
    final now = timestamp ?? _clock();
    _hasTotalAccel = true;
    final totalMs2 = math.sqrt(ax * ax + ay * ay + az * az);
    final svmG = totalMs2 / _gravityMs2;
    _lastSvmG = svmG;

    // Cập nhật vector trọng lực hiện tại khi gần 1g (tránh nhiễu lúc va chạm)
    if (totalMs2 > 2.0) {
      final nx = ax / totalMs2;
      final ny = ay / totalMs2;
      final nz = az / totalMs2;
      if ((svmG - 1.0).abs() < 0.35) {
        _currGx = nx;
        _currGy = ny;
        _currGz = nz;
        if (_fallCandidateAt == null) {
          if (!_hasBaselineGravity) {
            _baseGx = nx;
            _baseGy = ny;
            _baseGz = nz;
            _hasBaselineGravity = true;
          } else {
            // Làm mượt chậm vector nền trước va chạm
            _baseGx = _baseGx * 0.7 + nx * 0.3;
            _baseGy = _baseGy * 0.7 + ny * 0.3;
            _baseGz = _baseGz * 0.7 + nz * 0.3;
          }
        }
      }
    }

    // Theo dõi pha rơi tự do (< 0.58g kéo dài >= 80ms)
    if (svmG < 0.58) {
      _freeFallStartAt ??= now;
      if (now.difference(_freeFallStartAt!).inMilliseconds >= 80) {
        _lastValidFreeFallEndAt = now;
      }
    } else {
      if (_freeFallStartAt != null &&
          now.difference(_freeFallStartAt!).inMilliseconds >= 80) {
        _lastValidFreeFallEndAt = now;
      }
      _freeFallStartAt = null;
    }

    if (svmG >= 1.85) {
      _recordOscillationPeak(now);
    }

    if (!fallDetectionEnabled) return null;

    // Estimate linear component magnitude when total accel is evaluated directly
    final approxLinearMs2 = (totalMs2 - _gravityMs2).abs();
    return _evaluateFallPipeline(
      now: now,
      linearMs2: approxLinearMs2,
      svmG: svmG,
    );
  }

  /// Nạp gia tốc tuyến tính đã trừ trọng lực (m/s²) từ `userAccelerometerEventStream()`.
  PhoneMotionTrigger? ingestUserAccelerometer({
    required double ux,
    required double uy,
    required double uz,
    required bool fallDetectionEnabled,
    required bool shakeSosEnabled,
    int shakeSensitivity = 3,
    DateTime? timestamp,
  }) {
    final now = timestamp ?? _clock();
    final linearMs2 = math.sqrt(ux * ux + uy * uy + uz * uz);

    if (linearMs2 >= 12.0) {
      _recordOscillationPeak(now);
    }

    // 1. Kiểm tra Shake-SOS đã hiệu chuẩn theo mức nhạy + bắt buộc đảo chiều
    if (shakeSosEnabled) {
      final shakeTrigger = _evaluateShakeSos(
        now: now,
        ux: ux,
        uy: uy,
        uz: uz,
        linearMs2: linearMs2,
        sensitivity: shakeSensitivity,
      );
      if (shakeTrigger != null) {
        // Lắc tay chủ động -> hủy ứng viên té ngã nếu đang có
        _clearFallCandidate();
        return shakeTrigger;
      }
    }

    // 2. Kiểm tra bộ lọc té ngã 5 tầng
    if (!fallDetectionEnabled) return null;

    final effectiveSvmG =
        _hasTotalAccel ? _lastSvmG : (1.0 + (linearMs2 / _gravityMs2));
    return _evaluateFallPipeline(
      now: now,
      linearMs2: linearMs2,
      svmG: effectiveSvmG,
    );
  }

  PhoneMotionTrigger? _evaluateShakeSos({
    required DateTime now,
    required double ux,
    required double uy,
    required double uz,
    required double linearMs2,
    required int sensitivity,
  }) {
    final cfg = shakeConfigForSensitivity(sensitivity);
    if (linearMs2 < cfg.thresholdMs2) {
      return null;
    }

    _shakeReversals.removeWhere(
      (s) => now.difference(s.time).inMilliseconds > cfg.windowMs,
    );

    if (_shakeReversals.isNotEmpty) {
      final prev = _shakeReversals.last;
      if (now.difference(prev.time).inMilliseconds < 180) {
        return null;
      }
      // Yêu cầu đảo chiều (dot product < -0.20) để loại bỏ bước chạy/va đập một chiều
      final dot =
          (prev.ux * ux + prev.uy * uy + prev.uz * uz) /
          (prev.magnitude * linearMs2);
      if (dot > -0.20) {
        return null;
      }
    }

    _shakeReversals.add(
      _ShakePeakSample(
        time: now,
        ux: ux,
        uy: uy,
        uz: uz,
        magnitude: linearMs2,
      ),
    );

    if (_shakeReversals.length >= cfg.requiredReversals) {
      if (_lastShakeSignalAt != null &&
          now.difference(_lastShakeSignalAt!).inSeconds < _shakeCooldownSeconds) {
        return null;
      }
      final peakMs2 = _shakeReversals.fold<double>(
        0.0,
        (maxVal, s) => s.magnitude > maxVal ? s.magnitude : maxVal,
      );
      _lastShakeSignalAt = now;
      _shakeReversals.clear();
      return PhoneMotionTrigger(
        type: PhoneMotionAlertType.shakeSos,
        peakLinearMs2: double.parse(peakMs2.toStringAsFixed(1)),
        peakTotalG: double.parse((peakMs2 / _gravityMs2 + 1.0).toStringAsFixed(2)),
        orientationDeltaDeg: 0.0,
        stillnessRatio: 0.0,
        hadFreeFall: false,
        reason:
            'Lắc khẩn cấp đảo chiều ${cfg.requiredReversals} nhịp (${peakMs2.toStringAsFixed(1)} m/s², mức nhạy ${sensitivity.clamp(1, 5)})',
        timestamp: now,
      );
    }
    return null;
  }

  PhoneMotionTrigger? _evaluateFallPipeline({
    required DateTime now,
    required double linearMs2,
    required double svmG,
  }) {
    // Cooldown bảo vệ tránh bắn đúp liên tiếp
    if (_lastFallSignalAt != null &&
        now.difference(_lastFallSignalAt!).inSeconds < _fallCooldownSeconds) {
      return null;
    }

    // Pha 1: Chưa có ứng viên té ngã -> kiểm tra điều kiện vào pha xác minh
    if (_fallCandidateAt == null) {
      final hadFreeFall = _hadRecentFreeFall(now);
      final gyroPeak = _recentGyroPeak(now);
      final orientDeltaNow = _hasBaselineGravity
          ? _angleBetweenDeg(
              _baseGx,
              _baseGy,
              _baseGz,
              _currGx,
              _currGy,
              _currGz,
            )
          : 0.0;

      // Chặn ngay nếu đang lắc nhịp điệu lặp lại mà không có rơi tự do
      if (_isRhythmicShaking(now) && !hadFreeFall) {
        if (svmG >= 2.2 || linearMs2 >= 18.0) {
          _lastRejectionReason = PhoneFallRejectionReason.rhythmicShake;
          _falseAlarmsBlockedCount++;
        }
        return null;
      }

      // Nhánh A: Rơi tự do (>= 80ms < 0.58g) + va đập mạnh (>= 3.0g hoặc >= 24 m/s²)
      final isFreeFallImpact =
          hadFreeFall && (svmG >= 3.0 || linearMs2 >= 24.0);

      // Nhánh B: Va đập trực tiếp cực mạnh (>= 4.2g hoặc >= 35 m/s²) + xoay thân mạnh (>= 200°/s hoặc đổi góc >= 55°)
      final isSevereDirectImpact =
          (svmG >= 4.2 || linearMs2 >= 35.0) &&
          ((_hasGyro && gyroPeak >= 200.0) ||
              (_hasBaselineGravity && orientDeltaNow >= 55.0));

      if (!isFreeFallImpact && !isSevereDirectImpact) {
        return null;
      }

      _fallCandidateAt = now;
      _candidatePeakLinearMs2 = linearMs2;
      _candidatePeakTotalG = svmG;
      _candidatePreGx = _baseGx;
      _candidatePreGy = _baseGy;
      _candidatePreGz = _baseGz;
      _candidateHadBaselineGravity = _hasBaselineGravity;
      _candidateHadFreeFall = hadFreeFall;
      _candidatePeakGyroDeg = gyroPeak;
      _stillSamples = 0;
      _activeSamples = 0;
      _postImpactBouncePeaks = 0;
      return null;
    }

    // Pha 2: Đang theo dõi ứng viên té ngã (1.0s -> 5.0s sau va đập)
    if (linearMs2 > _candidatePeakLinearMs2) {
      _candidatePeakLinearMs2 = linearMs2;
    }
    if (svmG > _candidatePeakTotalG) {
      _candidatePeakTotalG = svmG;
    }

    final elapsedMs = now.difference(_fallCandidateAt!).inMilliseconds;
    if (elapsedMs > 12000) {
      _clearFallCandidate();
      return null;
    }

    // Sau 1.0s ổn định nảy: kiểm tra bất động & chống lắc tiếp diễn
    if (elapsedMs >= _stillnessSettleDelayMs) {
      if (linearMs2 > 6.5) {
        _postImpactBouncePeaks++;
        if (_postImpactBouncePeaks >= 2) {
          _rejectCandidate(PhoneFallRejectionReason.postImpactMotion);
          return null;
        }
      }

      final isStillAccel = _hasTotalAccel
          ? (linearMs2 < 1.5 && (svmG - 1.0).abs() < 0.25)
          : (linearMs2 < 1.5);
      final isStillGyro = !_hasGyro || _latestGyroDegPerSec < 45.0;

      if (isStillAccel && isStillGyro) {
        _stillSamples++;
      } else {
        _activeSamples++;
      }
    }

    if (elapsedMs >= _stillnessWindowEndMs) {
      final totalSamples = _stillSamples + _activeSamples;
      final stillnessRatio =
          totalSamples > 0 ? (_stillSamples / totalSamples) : 0.0;

      if (totalSamples < 2 || stillnessRatio < _requiredStillnessRatio) {
        _rejectCandidate(PhoneFallRejectionReason.postImpactMotion);
        return null;
      }

      // Kiểm tra góc đổi hướng trọng lực trước vs sau va đập (>= 45°)
      final orientDeltaDeg = _candidateHadBaselineGravity
          ? _angleBetweenDeg(
              _candidatePreGx,
              _candidatePreGy,
              _candidatePreGz,
              _currGx,
              _currGy,
              _currGz,
            )
          : 0.0;
      final extremeCrashBypass =
          _candidateHadFreeFall && _candidatePeakTotalG >= 5.0;
      if (_candidateHadBaselineGravity &&
          orientDeltaDeg < 45.0 &&
          !extremeCrashBypass) {
        _rejectCandidate(PhoneFallRejectionReason.insufficientOrientationDelta);
        return null;
      }

      final trigger = PhoneMotionTrigger(
        type: PhoneMotionAlertType.fallDetected,
        peakLinearMs2: double.parse(_candidatePeakLinearMs2.toStringAsFixed(1)),
        peakTotalG: double.parse(_candidatePeakTotalG.toStringAsFixed(2)),
        orientationDeltaDeg: double.parse(orientDeltaDeg.toStringAsFixed(1)),
        stillnessRatio: double.parse(stillnessRatio.toStringAsFixed(2)),
        hadFreeFall: _candidateHadFreeFall,
        reason:
            'Xác nhận té ngã 5 tầng: va đập ${_candidatePeakTotalG.toStringAsFixed(2)}G'
            '${_candidateHadFreeFall ? ' + rơi tự do' : ''}'
            '${_candidatePeakGyroDeg >= 150 ? ' + xoay ${_candidatePeakGyroDeg.round()}°/s' : ''}'
            ' + đổi góc ${orientDeltaDeg.round()}°'
            ' + bất động ${(stillnessRatio * 100).round()}%',
        timestamp: now,
      );
      _lastFallSignalAt = now;
      _lastRejectionReason = PhoneFallRejectionReason.none;
      _clearFallCandidate();
      return trigger;
    }

    return null;
  }
}
