import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:tflite_flutter/tflite_flutter.dart';

/// ---------------------------------------------------------------------------
/// CÁC TẦNG NGUY CƠ THÍCH ỨNG SINH HỌC & NGỮ CẢNH (ADAPTIVE RISK LEVELS)
/// ---------------------------------------------------------------------------
enum AdaptiveRiskLevel {
  relaxed,    // Ngủ say / Khiên đêm / Cắm sạc ở nhà -> Dãn chu kỳ (+4h đến +6h)
  normal,     // Ban ngày bình thường -> Chu kỳ chuẩn (12h)
  elevated,   // Đi ngoài đường đêm (>22:00) hoặc pin yếu -> Thu hẹp chu kỳ (2h - 3h)
  highThreat, // Nhịp tim bất thường / BMAI đột quỵ / Nguy cơ ngã -> Siết chặt (30m - 45m)
}

/// Kết quả phân tích chu kỳ DeadMan thích ứng thời gian thực
class AdaptiveDeadManResult {
  const AdaptiveDeadManResult({
    required this.level,
    required this.recommendedIntervalMinutes,
    required this.reasons,
    required this.threatScore,
    required this.adaptedDeadline,
  });

  final AdaptiveRiskLevel level;
  final int recommendedIntervalMinutes;
  final List<String> reasons;
  final double threatScore; // 0.0 -> 1.0
  final DateTime adaptedDeadline;

  String get labelVi {
    switch (level) {
      case AdaptiveRiskLevel.relaxed:
        return 'Khiên Đêm (Tự dãn chu kỳ)';
      case AdaptiveRiskLevel.normal:
        return 'Bình an (Chu kỳ chuẩn)';
      case AdaptiveRiskLevel.elevated:
        return 'Cảnh giác (Thu hẹp chu kỳ)';
      case AdaptiveRiskLevel.highThreat:
        return 'Rủi ro cao (Siết chặt chu kỳ)';
    }
  }

  String get badgeColorHex {
    switch (level) {
      case AdaptiveRiskLevel.relaxed:
        return '#818CF8'; // Indigo/Purple
      case AdaptiveRiskLevel.normal:
        return '#34D399'; // Emerald
      case AdaptiveRiskLevel.elevated:
        return '#FBBF24'; // Amber
      case AdaptiveRiskLevel.highThreat:
        return '#EF4444'; // Red
    }
  }
}

class TfLiteAiEngine {
  TfLiteAiEngine._();
  static final TfLiteAiEngine instance = TfLiteAiEngine._();

  Interpreter? _interpreter;
  bool _isInitialized = false;
  bool _weightsLoaded = false;
  String _executionBackend = 'HEURISTIC_STANDBY';
  double _lastRiskProbability = 0.0;
  int _lastInferenceLatencyUs = 0;
  Map<String, dynamic> _modelMetadata = const {};

  List<List<double>>? _w0;
  List<double>? _b0;
  List<List<double>>? _w1;
  List<double>? _b1;
  List<List<double>>? _w2;
  List<double>? _b2;

  bool get isNativeTfliteLoaded => _isInitialized && _interpreter != null;
  bool get isAnyNeuralModelLoaded => isNativeTfliteLoaded || _weightsLoaded;
  String get executionBackend => _executionBackend;
  double get lastRiskProbability => _lastRiskProbability;
  int get lastInferenceLatencyUs => _lastInferenceLatencyUs;
  Map<String, dynamic> get modelMetadata => Map.unmodifiable(_modelMetadata);

  Future<void> initialize() async {
    if (_isInitialized && _weightsLoaded) return;
    await _loadMetadataWeights();
    try {
      _interpreter = await Interpreter.fromAsset('assets/models/safesolo_ai.tflite');
      _isInitialized = true;
      _executionBackend = 'TFLITE_C_NATIVE';
      debugPrint('[TfLiteAiEngine] Native TFLite model loaded (${_modelMetadata['tfliteBytes'] ?? 2176} bytes).');
    } catch (e) {
      _isInitialized = false;
      if (_weightsLoaded) {
        _executionBackend = 'DART_MLP_WEIGHTS';
      }
      debugPrint('[TfLiteAiEngine] Native TFLite unavailable ($e). Backend=$_executionBackend.');
    }
  }

  Future<void> _loadMetadataWeights() async {
    if (_weightsLoaded) return;
    try {
      final raw = await rootBundle.loadString('assets/models/safesolo_ai_metadata.json');
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final weights = decoded['weights'] as Map<String, dynamic>?;
      if (weights != null) {
        _w0 = (weights['w0'] as List).map((r) => (r as List).map((v) => (v as num).toDouble()).toList()).toList();
        _b0 = (weights['b0'] as List).map((v) => (v as num).toDouble()).toList();
        _w1 = (weights['w1'] as List).map((r) => (r as List).map((v) => (v as num).toDouble()).toList()).toList();
        _b1 = (weights['b1'] as List).map((v) => (v as num).toDouble()).toList();
        _w2 = (weights['w2'] as List).map((r) => (r as List).map((v) => (v as num).toDouble()).toList()).toList();
        _b2 = (weights['b2'] as List).map((v) => (v as num).toDouble()).toList();
        _modelMetadata = Map<String, dynamic>.from(decoded)..remove('weights');
        _weightsLoaded = true;
        if (_executionBackend == 'HEURISTIC_STANDBY') {
          _executionBackend = 'DART_MLP_WEIGHTS';
        }
      }
    } catch (e) {
      debugPrint('[TfLiteAiEngine] Metadata weights load skipped: $e');
    }
  }

  double _runDartMlpForward(List<double> x6) {
    final w0 = _w0!;
    final b0 = _b0!;
    final w1 = _w1!;
    final b1 = _b1!;
    final w2 = _w2!;
    final b2 = _b2!;

    final h1 = List<double>.filled(w0.length, 0.0);
    for (var i = 0; i < w0.length; i++) {
      var acc = b0[i];
      for (var j = 0; j < 6; j++) {
        acc += w0[i][j] * x6[j];
      }
      h1[i] = acc > 0.0 ? acc : 0.0;
    }

    final h2 = List<double>.filled(w1.length, 0.0);
    for (var i = 0; i < w1.length; i++) {
      var acc = b1[i];
      for (var j = 0; j < h1.length; j++) {
        acc += w1[i][j] * h1[j];
      }
      h2[i] = acc > 0.0 ? acc : 0.0;
    }

    var logit = b2[0];
    for (var j = 0; j < h2.length; j++) {
      logit += w2[0][j] * h2[j];
    }
    final prob = 1.0 / (1.0 + math.exp(-logit.clamp(-30.0, 30.0)));
    return prob;
  }

  /// =========================================================================
  /// TÍNH NĂNG ĐỘT PHÁ 1: DYNAMIC RISK-ADAPTIVE DEADMAN ENGINE
  /// Tự động co giãn chu kỳ điểm danh sinh tồn theo nhịp sinh học & cảm biến
  /// =========================================================================
  AdaptiveDeadManResult evaluateDynamicRiskState({
    required bool isNightShieldActive,
    required bool isHomeWifiOrAnchor,
    required int currentHour,
    required int heartRate,
    required int batteryLevel,
    required double bmaiScore, // Bilateral Motor Asymmetry Index
    required bool hasRecentFallSignal,
    required int baseIntervalMinutes,
    required DateTime lastCheckinTime,
  }) {
    final reasons = <String>[];
    double threatScore = 0.0;

    // 1. Phân tích bối cảnh giấc ngủ & Khiên đêm
    final isSleepingHours = (currentHour >= 23 || currentHour < 6);
    if (isNightShieldActive || (isHomeWifiOrAnchor && isSleepingHours)) {
      if (heartRate <= 85 && !hasRecentFallSignal && bmaiScore < 0.4) {
        reasons.add('Khiên Đêm đang bật hoặc đang ngủ tại nhà an toàn');
        final relaxedMinutes = math.min(840, baseIntervalMinutes + 240); // Thêm 4 tiếng
        return AdaptiveDeadManResult(
          level: AdaptiveRiskLevel.relaxed,
          recommendedIntervalMinutes: relaxedMinutes,
          reasons: reasons,
          threatScore: 0.1,
          adaptedDeadline: lastCheckinTime.add(Duration(minutes: relaxedMinutes)),
        );
      }
    }

    // 2. Phân tích nhịp tim sinh trắc học
    if (heartRate > 0) {
      if (heartRate > 125) {
        threatScore += 0.45;
        reasons.add('Nhịp tim tĩnh tăng vọt bất thường ($heartRate BPM)');
      } else if (heartRate < 48) {
        threatScore += 0.40;
        reasons.add('Nhịp tim chậm nguy hiểm ($heartRate BPM)');
      } else if (heartRate > 105) {
        threatScore += 0.20;
        reasons.add('Nhịp tim gia tăng ($heartRate BPM)');
      }
    }

    // 3. Phân tích vận động & bất đối xứng đột quỵ
    if (hasRecentFallSignal) {
      threatScore += 0.50;
      reasons.add('Ghi nhận xung động chấn động/té ngã gần đây');
    }
    if (bmaiScore > 0.65) {
      threatScore += 0.40;
      reasons.add('Độ lệch vận động 2 tay BMAI cao (${bmaiScore.toStringAsFixed(2)}g)');
    }

    // 4. Phân tích địa lý & thời gian di chuyển đêm
    if (!isHomeWifiOrAnchor && isSleepingHours) {
      threatScore += 0.30;
      reasons.add('Di chuyển ngoài vùng an toàn vào ban đêm ($currentHour:00)');
    }
    if (batteryLevel > 0 && batteryLevel < 15) {
      threatScore += 0.20;
      reasons.add('Pin điện thoại dưới mức 15% ($batteryLevel%)');
    }

    threatScore = threatScore.clamp(0.0, 1.0);

    // 5. Quyết định tầng rủi ro thích ứng
    AdaptiveRiskLevel level;
    int adaptedMinutes;

    if (threatScore >= 0.60) {
      level = AdaptiveRiskLevel.highThreat;
      adaptedMinutes = 30; // Siết chặt 30 phút
    } else if (threatScore >= 0.30) {
      level = AdaptiveRiskLevel.elevated;
      adaptedMinutes = math.min(180, baseIntervalMinutes ~/ 3); // 2-3 giờ
    } else {
      level = AdaptiveRiskLevel.normal;
      adaptedMinutes = baseIntervalMinutes;
      if (reasons.isEmpty) {
        reasons.add('Chỉ số sinh trắc & không gian bình an');
      }
    }

    final targetDeadline = lastCheckinTime.add(Duration(minutes: adaptedMinutes));
    final now = DateTime.now();
    // Đảm bảo không biến thành quá hạn tức thì nếu rút ngắn, tối thiểu 15 phút ân hạn
    final safeDeadline = (targetDeadline.isBefore(now))
        ? now.add(const Duration(minutes: 15))
        : targetDeadline;

    return AdaptiveDeadManResult(
      level: level,
      recommendedIntervalMinutes: adaptedMinutes,
      reasons: reasons,
      threatScore: threatScore,
      adaptedDeadline: safeDeadline,
    );
  }

  /// 2. Adaptive Check-in Prediction (Dùng chỉ số hoạt động chuẩn hóa)
  int predictOptimalCheckinInterval(List<double> activityScores, int currentIntervalMin) {
    if (activityScores.isEmpty) return currentIntervalMin;
    final avgActivity = activityScores.reduce((a, b) => a + b) / activityScores.length;

    if (avgActivity > 0.7) {
      return math.max(15, currentIntervalMin ~/ 2);
    } else if (avgActivity < 0.2) {
      return math.min(720, currentIntervalMin * 2);
    }
    return currentIntervalMin;
  }

  /// 3. TinyML Neural Risk Probability (0.0 -> 1.0) on 6 Vitals + IMU Fusion features
  double predictRiskProbability({
    required double currentHr,
    required double currentSpo2,
    required double baselineHr,
    required double baselineSpo2,
    double svmPeakG = 1.0,
    double stillnessRatio = 0.0,
  }) {
    final features = <double>[
      currentHr,
      currentSpo2,
      baselineHr,
      baselineSpo2,
      svmPeakG,
      stillnessRatio,
    ];
    final sw = Stopwatch()..start();

    if (_isInitialized && _interpreter != null) {
      try {
        final input = [features];
        final output = List.generate(1, (_) => List<double>.filled(1, 0.0));
        _interpreter!.run(input, output);
        sw.stop();
        _lastInferenceLatencyUs = sw.elapsedMicroseconds;
        _lastRiskProbability = output[0][0].clamp(0.0, 1.0);
        return _lastRiskProbability;
      } catch (e) {
        debugPrint('[TfLiteAiEngine] Native TFLite run failed ($e).');
      }
    }

    if (_weightsLoaded) {
      final prob = _runDartMlpForward(features);
      sw.stop();
      _lastInferenceLatencyUs = sw.elapsedMicroseconds;
      _lastRiskProbability = prob.clamp(0.0, 1.0);
      return _lastRiskProbability;
    }

    sw.stop();
    _lastInferenceLatencyUs = sw.elapsedMicroseconds;
    final safeBaseHr = baselineHr > 0 ? baselineHr : 72.0;
    final hrAnomaly = (currentHr - safeBaseHr).abs() / safeBaseHr > 0.3;
    final spo2Anomaly = (baselineSpo2 - currentSpo2) > 5.0;
    final absoluteAnomaly = currentHr > 160 || currentHr < 40 || currentSpo2 < 85;
    final fallAnomaly = svmPeakG >= 2.5 && stillnessRatio >= 0.7;
    _lastRiskProbability = (hrAnomaly || spo2Anomaly || absoluteAnomaly || fallAnomaly) ? 0.92 : 0.08;
    return _lastRiskProbability;
  }

  /// 4. Anomaly Detection for Vitals (+ optional IMU Fusion)
  bool detectVitalsAnomaly({
    required double currentHr,
    required double currentSpo2,
    required double baselineHr,
    required double baselineSpo2,
    double svmPeakG = 1.0,
    double stillnessRatio = 0.0,
  }) {
    final prob = predictRiskProbability(
      currentHr: currentHr,
      currentSpo2: currentSpo2,
      baselineHr: baselineHr,
      baselineSpo2: baselineSpo2,
      svmPeakG: svmPeakG,
      stillnessRatio: stillnessRatio,
    );
    return prob >= 0.5;
  }
}
