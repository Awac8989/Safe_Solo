import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'watch_cpr_dsp_engine.dart';

/// ============================================================================
/// SAFESOLO — PHÂN HỆ 139: CPR QUALITY COACH SERVICE
/// Cảm biến gia tốc Z-axis đo độ sâu ép tim 5–6 cm chuẩn AHA 2020
/// Đếm tần số ép tim 100–120 BPM + Phản hồi bằng giọng nói và âm thanh haptic
/// Giám sát tỷ lệ chu kỳ hồi sinh tim phổi 30:2 (30 lần ép tim : 2 lần thổi ngạt)
///
/// Tác giả: Đoàn Minh Quân - MSSV: 2224801030137 - KTPM03 - TDMU
/// Chuẩn tham chiếu: AHA 2020 Guidelines for Cardiopulmonary Resuscitation
/// ============================================================================

enum CprDepthFeedback {
  tooShallow, // Ép quá nông (< 5.0 cm)
  optimal,    // Độ sâu đạt chuẩn (5.0 – 6.0 cm)
  tooDeep,    // Ép quá sâu (> 6.0 cm)
}

enum CprRateFeedback {
  tooSlow,    // Quá chậm (< 100 BPM)
  optimal,    // Đạt chuẩn (100 – 120 BPM)
  tooFast,    // Quá nhanh (> 120 BPM)
}

enum CprPhase {
  compressions, // Giai đoạn 30 lần ép tim
  ventilations,  // Giai đoạn 2 lần thổi ngạt / hô hấp nhân tạo
}

class CprCompressionMetric {
  const CprCompressionMetric({
    required this.timestamp,
    required this.depthCm,
    required this.depthFeedback,
    required this.currentBpm,
    required this.rateFeedback,
    required this.cycleNumber,
    required this.compressionInCycle,
  });

  final DateTime timestamp;
  final double depthCm;
  final CprDepthFeedback depthFeedback;
  final double currentBpm;
  final CprRateFeedback rateFeedback;
  final int cycleNumber;
  final int compressionInCycle; // 1 đến 30
}

class CprSessionReport {
  const CprSessionReport({
    required this.totalDurationSeconds,
    required this.totalCompressions,
    required this.completedCycles,
    required this.averageDepthCm,
    required this.averageRateBpm,
    required this.optimalDepthPercentage,
    required this.optimalRatePercentage,
    required this.handsOnTimeRatio, // Tỷ lệ CCF (Chest Compression Fraction >= 60-80%)
  });

  final int totalDurationSeconds;
  final int totalCompressions;
  final int completedCycles;
  final double averageDepthCm;
  final double averageRateBpm;
  final double optimalDepthPercentage;
  final double optimalRatePercentage;
  final double handsOnTimeRatio;

  String get summaryRating {
    if (optimalDepthPercentage >= 75 && optimalRatePercentage >= 75 && handsOnTimeRatio >= 0.70) {
      return 'XUẤT SẮC (Chuẩn AHA High-Performance CPR)';
    } else if (optimalDepthPercentage >= 50 && optimalRatePercentage >= 50) {
      return 'ĐẠT YÊU CẦU (Hiệu quả cứu sống cao)';
    }
    return 'CẦN CẢI THIỆN ĐỘ SÂU & NHỊP ĐỘ';
  }
}

class CprQualityCoachService extends ChangeNotifier {
  CprQualityCoachService._();
  static final CprQualityCoachService instance = CprQualityCoachService._();

  bool _isActive = false;
  bool get isActive => _isActive;

  bool _isDemoMode = false;
  bool get isDemoMode => _isDemoMode;

  CprPhase _currentPhase = CprPhase.compressions;
  CprPhase get currentPhase => _currentPhase;

  int _compressionCount = 0;
  int get compressionCount => _compressionCount;

  int _cycleCount = 1;
  int get cycleCount => _cycleCount;

  double _currentDepthCm = 0.0;
  double get currentDepthCm => _currentDepthCm;

  double _currentBpm = 0.0;
  double get currentBpm => _currentBpm;

  String _voiceFeedbackPrompt = 'Duy trì nhịp 100-120 lần/phút và ấn sâu 5-6 cm';
  String get voiceFeedbackPrompt => _voiceFeedbackPrompt;

  final List<CprCompressionMetric> _metrics = [];
  List<CprCompressionMetric> get metrics => List.unmodifiable(_metrics);

  DateTime? _sessionStartTime;
  Timer? _tickerTimer;
  Timer? _metronomeSoundTimer;
  Timer? _ventilationTimer;
  DateTime? _lastCompressionTime;
  int _lastDspTotalCompressions = 0;
  int _demoStepIndex = 0;

  static const List<double> _demoTrainingAccelZ = <double>[
    8.4, 8.8, 8.3, 9.1, 8.6,
  ];

  /// Khởi động buổi thực chiến CPR (mặc định dùng cảm biến DSP thật, KHÔNG dùng Random giả lập).
  /// Chỉ chạy mô phỏng huấn luyện có gắn nhãn `[DEMO]` khi truyền `demoMode: true`.
  void startSession({bool demoMode = false, String? incidentId, bool enableTimers = true}) {
    if (_isActive) return;
    _isActive = true;
    _isDemoMode = demoMode;
    _compressionCount = 0;
    _cycleCount = 1;
    _currentDepthCm = 0.0;
    _currentBpm = 0.0;
    _currentPhase = CprPhase.compressions;
    _sessionStartTime = DateTime.now();
    _lastCompressionTime = null;
    _lastDspTotalCompressions = 0;
    _demoStepIndex = 0;
    _metrics.clear();

    if (_isDemoMode) {
      _voiceFeedbackPrompt = '[DEMO] Mô phỏng huấn luyện CPR — đặt gót tay lên 1/2 dưới xương ức';
      if (enableTimers) {
        final intervalMs = (60000 / 110).round();
        _metronomeSoundTimer = Timer.periodic(Duration(milliseconds: intervalMs), (_) {
          if (_currentPhase == CprPhase.compressions) {
            _simulateDemoCompressionStroke();
          }
        });
      }
    } else {
      _voiceFeedbackPrompt = 'Bắt đầu ép tim! Chờ tín hiệu cảm biến thật (100–120 lần/phút, sâu 5–6 cm)';
      WatchCprDspEngine.instance.startSession(
        incidentId: incidentId,
        enableTimers: enableTimers,
      );
    }

    notifyListeners();
  }

  /// Tiếp nhận mẫu gia tốc kế 3 trục thật (đơn vị g) và chuyển tiếp qua WatchCprDspEngine (vật lý thuần, 0 Random).
  void ingestAccelerometerSample(
    double axG,
    double ayG,
    double azG, {
    int? timestampMs,
  }) {
    if (!_isActive || _isDemoMode) return;
    final dsp = WatchCprDspEngine.instance;
    dsp.ingestAccelerometerSample(
      axG: axG,
      ayG: ayG,
      azG: azG,
      timestampMs: timestampMs ?? DateTime.now().millisecondsSinceEpoch,
    );
    if (dsp.totalCompressions > _lastDspTotalCompressions) {
      _lastDspTotalCompressions = dsp.totalCompressions;
      _recordDspStroke(
        depthCm: dsp.currentDepthCm,
        bpm: dsp.currentRateBpm > 0 ? dsp.currentRateBpm : 110.0,
      );
    }
  }

  void _recordDspStroke({required double depthCm, required double bpm}) {
    if (!_isActive || _currentPhase != CprPhase.compressions) return;
    final now = DateTime.now();
    _lastCompressionTime = now;
    _currentBpm = bpm.clamp(40.0, 200.0);
    _currentDepthCm = depthCm.clamp(0.5, 10.0);
    _commitStrokeMetric(now: now, depth: _currentDepthCm, bpm: _currentBpm);
  }

  /// Ghi nhận 1 nhịp ép tim từ cảm biến gia tốc trục Z (vật lý xác định: s = 1/2 * a * t^2, 0 Random).
  void recordCompression({required double accelerationZ, required double durationMs}) {
    if (!_isActive || _currentPhase != CprPhase.compressions) return;

    final now = DateTime.now();
    double bpm = 110.0;
    if (_lastCompressionTime != null) {
      final diffMs = now.difference(_lastCompressionTime!).inMilliseconds;
      if (diffMs > 100) {
        bpm = (60000 / diffMs).clamp(60.0, 180.0);
      }
    }
    _lastCompressionTime = now;
    _currentBpm = bpm;

    // Tích phân 2 lớp gia tốc s = 1/2 * a * t^2 đổi sang cm (1 m = 100 cm -> 0.5 * 100 = 50)
    final double safeDurationSec = (durationMs.abs() / 1000.0).clamp(0.05, 1.5);
    final double depth = (accelerationZ.abs() * math.pow(safeDurationSec, 2) * 50.0).clamp(0.5, 10.0);
    _currentDepthCm = double.parse(depth.toStringAsFixed(2));
    _commitStrokeMetric(now: now, depth: _currentDepthCm, bpm: bpm);
  }

  void _commitStrokeMetric({
    required DateTime now,
    required double depth,
    required double bpm,
  }) {
    final prefix = _isDemoMode ? '[DEMO] ' : '';

    // Đánh giá Feedback chuẩn AHA 2020
    CprDepthFeedback depthFb;
    if (depth < 5.0) {
      depthFb = CprDepthFeedback.tooShallow;
      _voiceFeedbackPrompt = '${prefix}ẤN SÂU HƠN! Tối thiểu 5 cm!';
    } else if (depth > 6.0) {
      depthFb = CprDepthFeedback.tooDeep;
      _voiceFeedbackPrompt = '${prefix}Quá sâu! Giảm lực một chút!';
    } else {
      depthFb = CprDepthFeedback.optimal;
      _voiceFeedbackPrompt = '${prefix}Độ sâu tốt! Duy trì đều tay!';
    }

    CprRateFeedback rateFb;
    if (bpm < 100) {
      rateFb = CprRateFeedback.tooSlow;
      _voiceFeedbackPrompt = '${prefix}Nhanh hơn! 100-120 lần/phút!';
    } else if (bpm > 120) {
      rateFb = CprRateFeedback.tooFast;
      _voiceFeedbackPrompt = '${prefix}Chậm lại một chút! Không ép quá nhanh!';
    } else {
      rateFb = CprRateFeedback.optimal;
    }

    _compressionCount++;
    final inCycle = ((_compressionCount - 1) % 30) + 1;

    final metric = CprCompressionMetric(
      timestamp: now,
      depthCm: depth,
      depthFeedback: depthFb,
      currentBpm: bpm,
      rateFeedback: rateFb,
      cycleNumber: _cycleCount,
      compressionInCycle: inCycle,
    );
    _metrics.add(metric);

    // Chuyển sang giai đoạn thổi ngạt khi đủ 30 nhịp
    if (inCycle == 30) {
      _currentPhase = CprPhase.ventilations;
      _voiceFeedbackPrompt = '${prefix}DỪNG ÉP TIM! Thổi ngạt 2 hơi nhanh (dưới 10 giây)!';
      _ventilationTimer?.cancel();
      _ventilationTimer = Timer(const Duration(seconds: 8), () {
        if (_isActive) {
          _cycleCount++;
          _currentPhase = CprPhase.compressions;
          _voiceFeedbackPrompt = '${prefix}Tiếp tục ép tim chu kỳ $_cycleCount!';
          notifyListeners();
        }
      });
    }

    notifyListeners();
  }

  void _simulateDemoCompressionStroke() {
    if (!_isDemoMode) return;
    final accelZ = _demoTrainingAccelZ[_demoStepIndex % _demoTrainingAccelZ.length];
    _demoStepIndex++;
    recordCompression(accelerationZ: accelZ, durationMs: 115);
  }

  /// Dừng buổi CPR và trích xuất báo cáo chất lượng
  CprSessionReport stopSession() {
    final wasDemo = _isDemoMode;
    _isActive = false;
    _isDemoMode = false;
    _metronomeSoundTimer?.cancel();
    _tickerTimer?.cancel();
    _ventilationTimer?.cancel();
    _metronomeSoundTimer = null;
    _tickerTimer = null;
    _ventilationTimer = null;
    if (!wasDemo && WatchCprDspEngine.instance.isActive) {
      WatchCprDspEngine.instance.stopSession();
    }

    final now = DateTime.now();
    final durationMs = _sessionStartTime != null
        ? now.difference(_sessionStartTime!).inMilliseconds
        : 0;
    final durationSec = (durationMs / 1000).floor();

    if (_metrics.isEmpty) {
      notifyListeners();
      return const CprSessionReport(
        totalDurationSeconds: 0,
        totalCompressions: 0,
        completedCycles: 0,
        averageDepthCm: 0,
        averageRateBpm: 0,
        optimalDepthPercentage: 0,
        optimalRatePercentage: 0,
        handsOnTimeRatio: 0,
      );
    }

    final totalComp = _metrics.length;
    final avgDepth = _metrics.map((m) => m.depthCm).reduce((a, b) => a + b) / totalComp;
    final avgRate = _metrics.map((m) => m.currentBpm).reduce((a, b) => a + b) / totalComp;

    final optimalDepthCount = _metrics.where((m) => m.depthFeedback == CprDepthFeedback.optimal).length;
    final optimalRateCount = _metrics.where((m) => m.rateFeedback == CprRateFeedback.optimal).length;

    // Tính CCF (Chest Compression Fraction) thật từ các khoảng ép tim liên tục <= 2.0s
    int handsOnMs = 0;
    if (_metrics.length == 1) {
      handsOnMs = math.min(durationMs > 0 ? durationMs : 550, 550);
    } else {
      for (int i = 1; i < _metrics.length; i++) {
        final gapMs = _metrics[i].timestamp.difference(_metrics[i - 1].timestamp).inMilliseconds;
        if (gapMs > 0 && gapMs <= 2000) {
          handsOnMs += gapMs;
        }
      }
    }
    final double ccfRatio = durationMs > 0
        ? (handsOnMs / durationMs).clamp(0.0, 1.0)
        : 1.0;

    final report = CprSessionReport(
      totalDurationSeconds: durationSec,
      totalCompressions: totalComp,
      completedCycles: _cycleCount,
      averageDepthCm: double.parse(avgDepth.toStringAsFixed(1)),
      averageRateBpm: double.parse(avgRate.toStringAsFixed(0)),
      optimalDepthPercentage: double.parse(((optimalDepthCount / totalComp) * 100).toStringAsFixed(1)),
      optimalRatePercentage: double.parse(((optimalRateCount / totalComp) * 100).toStringAsFixed(1)),
      handsOnTimeRatio: double.parse(ccfRatio.toStringAsFixed(2)),
    );

    notifyListeners();
    return report;
  }
}
