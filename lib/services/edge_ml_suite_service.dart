import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:tflite_flutter/tflite_flutter.dart';
import 'api_service.dart';
import 'watch_sync_manager.dart';

/// 5 lớp phân loại vận động & té ngã (ML-1: On-Device TFLite Softmax)
enum FallMlClass {
  normalAdl,
  falseAlarmDropBump,
  hardFall,
  softSlumpStroke,
  vehicularCrash,
}

class FallMlPrediction {
  const FallMlPrediction({
    required this.predictedClass,
    required this.confidence,
    required this.probabilities,
    required this.latencyUs,
    required this.backend,
  });

  final FallMlClass predictedClass;
  final double confidence;
  final Map<FallMlClass, double> probabilities;
  final int latencyUs;
  final String backend;

  bool get isFalseAlarm =>
      predictedClass == FallMlClass.normalAdl ||
      predictedClass == FallMlClass.falseAlarmDropBump;

  bool get isEmergency => !isFalseAlarm;
  bool get isSoftSlumpStroke => predictedClass == FallMlClass.softSlumpStroke;
  bool get isVehicularCrash => predictedClass == FallMlClass.vehicularCrash;

  /// Nhãn tiếng Việt 100% thân thiện, không dùng thuật ngữ kỹ thuật
  String get friendlyLabelVi {
    switch (predictedClass) {
      case FallMlClass.normalAdl:
        return 'Sinh hoạt bình thường';
      case FallMlClass.falseAlarmDropBump:
        return 'Va chạm nhẹ / rơi thiết bị';
      case FallMlClass.hardFall:
        return 'Phát hiện cú ngã mạnh';
      case FallMlClass.softSlumpStroke:
        return 'Nghi ngã khuỵu đột ngột cần kiểm tra';
      case FallMlClass.vehicularCrash:
        return 'Nghi va chạm giao thông mạnh';
    }
  }
}

enum JourneyMlRiskLevel {
  low,
  watch,
  high,
}

class JourneyMlPrediction {
  const JourneyMlPrediction({
    required this.riskProbability,
    required this.riskLevel,
    required this.topReasonsVi,
    required this.latencyUs,
    required this.backend,
  });

  final double riskProbability;
  final JourneyMlRiskLevel riskLevel;
  final List<String> topReasonsVi;
  final int latencyUs;
  final String backend;

  bool get isHighRisk => riskLevel == JourneyMlRiskLevel.high;
}

class _MlpWeights {
  const _MlpWeights({
    required this.w0,
    required this.b0,
    required this.w1,
    required this.b1,
    required this.w2,
    required this.b2,
  });

  final List<List<double>> w0;
  final List<double> b0;
  final List<List<double>> w1;
  final List<double> b1;
  final List<List<double>> w2;
  final List<double> b2;

  static _MlpWeights? fromJson(Map<String, dynamic>? json) {
    if (json == null) return null;
    List<List<double>> mat(String key) => (json[key] as List)
        .map((r) => (r as List).map((v) => (v as num).toDouble()).toList())
        .toList();
    List<double> vec(String key) =>
        (json[key] as List).map((v) => (v as num).toDouble()).toList();
    return _MlpWeights(
      w0: mat('w0'),
      b0: vec('b0'),
      w1: mat('w1'),
      b1: vec('b1'),
      w2: mat('w2'),
      b2: vec('b2'),
    );
  }
}

/// ============================================================================
/// SAFESOLO EDGE ML SUITE SERVICE (NHÓM 37)
/// Quản lý 2 mô hình TinyML trên thiết bị mới (chạy song song với ML-0 TfLiteAiEngine):
///   - ML-1: safesolo_fall_multiclass.tflite (5-class Fall & Motion Context, 5,308B)
///   - ML-2: safesolo_journey_anomaly.tflite (Contextual Journey Safety, 3,492B)
/// Tự động dùng TFLite C++ Native trên Android/iOS và fallback chính xác Float32 MLP
/// trên Flutter VM / Unit Test (< 1e-6 sai số so với FlatBuffer).
/// ============================================================================
class EdgeMlSuiteService {
  EdgeMlSuiteService._();
  static final EdgeMlSuiteService instance = EdgeMlSuiteService._();

  static const String fallModelAsset =
      'assets/models/safesolo_fall_multiclass.tflite';
  static const String fallMetaAsset =
      'assets/models/safesolo_fall_multiclass_metadata.json';
  static const String journeyModelAsset =
      'assets/models/safesolo_journey_anomaly.tflite';
  static const String journeyMetaAsset =
      'assets/models/safesolo_journey_anomaly_metadata.json';

  Interpreter? _fallInterpreter;
  Interpreter? _journeyInterpreter;

  _MlpWeights? _fallWeights;
  _MlpWeights? _journeyWeights;

  List<double> _fallImputeMedians = const [
    2.96, 0.59, 169.0, -0.4, 61.4, 0.78, 1.0, 22.5, 1.84, 0.0, 23.9, 0.0,
  ];
  List<double> _journeyXaiMean = const [];
  List<double> _journeyXaiScale = const [];
  List<double> _journeyXaiCoef = const [];

  String _fallBackend = 'UNINITIALIZED';
  String _journeyBackend = 'UNINITIALIZED';
  bool _initialized = false;

  bool get isFallNativeLoaded => _fallInterpreter != null;
  bool get isJourneyNativeLoaded => _journeyInterpreter != null;
  bool get isFallModelReady => _fallInterpreter != null || _fallWeights != null;
  bool get isJourneyModelReady =>
      _journeyInterpreter != null || _journeyWeights != null;
  String get fallBackend => _fallBackend;
  String get journeyBackend => _journeyBackend;

  static const List<String> _journeyFriendlyLabelsVi = [
    'Đi chệch khá xa khỏi tuyến đường dự kiến',
    'Dừng đứng yên lâu hơn bình thường ngoài điểm đến',
    'Tốc độ di chuyển thay đổi bất thường',
    'Xe dừng hoặc giảm tốc đột ngột',
    'Đổi hướng đột ngột khỏi lộ trình ban đầu',
    'Đang di chuyển vào khung giờ đêm khuya',
    'Đang ở đoạn giữa hành trình chưa tới điểm an toàn',
    'Khu vực xung quanh có điểm cảnh báo nguy hiểm',
    'Nhịp tim tăng cao hơn mức bình thường',
    'Pin điện thoại đang xuống thấp',
  ];

  Future<void> initialize() async {
    if (_initialized && isFallModelReady && isJourneyModelReady) return;
    await Future.wait([
      _initFallModel(),
      _initJourneyModel(),
    ]);
    _initialized = true;
    debugPrint(
      '[EdgeMlSuite] Ready -> ML-1 Fall=$_fallBackend | ML-2 Journey=$_journeyBackend',
    );
  }

  Future<void> _initFallModel() async {
    try {
      final raw = await rootBundle.loadString(fallMetaAsset);
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      _fallWeights = _MlpWeights.fromJson(
        decoded['weights'] as Map<String, dynamic>?,
      );
      final medians = decoded['imputeMedians'] as List?;
      if (medians != null && medians.length == 12) {
        _fallImputeMedians =
            medians.map((e) => (e as num).toDouble()).toList();
      }
      if (_fallWeights != null && _fallBackend == 'UNINITIALIZED') {
        _fallBackend = 'DART_MLP_WEIGHTS';
      }
    } catch (e) {
      debugPrint('[EdgeMlSuite] ML-1 metadata load failed: $e');
    }

    try {
      _fallInterpreter = await Interpreter.fromAsset(fallModelAsset);
      _fallBackend = 'TFLITE_C_NATIVE';
      debugPrint('[EdgeMlSuite] Native TFLite ML-1 Fall 5-Class loaded (5308 bytes).');
    } catch (e) {
      debugPrint('[EdgeMlSuite] ML-1 Native TFLite unavailable ($e). Backend=$_fallBackend.');
    }
  }

  Future<void> _initJourneyModel() async {
    try {
      final raw = await rootBundle.loadString(journeyMetaAsset);
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      _journeyWeights = _MlpWeights.fromJson(
        decoded['weights'] as Map<String, dynamic>?,
      );
      final xai = decoded['xaiProxy'] as Map<String, dynamic>?;
      if (xai != null) {
        _journeyXaiMean = (xai['scalerMean'] as List? ?? [])
            .map((e) => (e as num).toDouble())
            .toList();
        _journeyXaiScale = (xai['scalerScale'] as List? ?? [])
            .map((e) => (e as num).toDouble())
            .toList();
        _journeyXaiCoef = (xai['linearCoef'] as List? ?? [])
            .map((e) => (e as num).toDouble())
            .toList();
      }
      if (_journeyWeights != null && _journeyBackend == 'UNINITIALIZED') {
        _journeyBackend = 'DART_MLP_WEIGHTS';
      }
    } catch (e) {
      debugPrint('[EdgeMlSuite] ML-2 metadata load failed: $e');
    }

    try {
      _journeyInterpreter = await Interpreter.fromAsset(journeyModelAsset);
      _journeyBackend = 'TFLITE_C_NATIVE';
      debugPrint('[EdgeMlSuite] Native TFLite ML-2 Journey Risk loaded (3492 bytes).');
    } catch (e) {
      debugPrint('[EdgeMlSuite] ML-2 Native TFLite unavailable ($e). Backend=$_journeyBackend.');
    }
  }

  /// ML-1: Phân loại 5 lớp vận động & té ngã từ 12 đặc trưng cảm biến Watch/Phone.
  /// Nếu Watch chưa đo được nhịp tim/SpO2/HRV (null), tự điền đúng median tập train.
  FallMlPrediction classifyFallEvent({
    required double peakSvmG,
    double? freeFallMinG,
    double? peakGyroDegPerSec,
    double? baroAltitudeDeltaM,
    double? orientationDeltaDeg,
    required double stillnessRatio,
    int postImpactSteps = 0,
    double? hrDeltaBpm,
    double? spo2Drop,
    bool isOffWrist = false,
    double? hrvRmssdMs,
    bool isNightFlag = false,
  }) {
    final sw = Stopwatch()..start();

    // Khóa an toàn vật lý tuyệt đối: tháo khỏi cổ tay => không bao giờ là té ngã khẩn cấp
    if (isOffWrist) {
      sw.stop();
      return FallMlPrediction(
        predictedClass: FallMlClass.falseAlarmDropBump,
        confidence: 0.99,
        probabilities: const {
          FallMlClass.normalAdl: 0.01,
          FallMlClass.falseAlarmDropBump: 0.99,
          FallMlClass.hardFall: 0.0,
          FallMlClass.softSlumpStroke: 0.0,
          FallMlClass.vehicularCrash: 0.0,
        },
        latencyUs: sw.elapsedMicroseconds,
        backend: 'PHYSICAL_OFF_WRIST_GUARD',
      );
    }

    final x = <double>[
      peakSvmG,
      freeFallMinG ?? _fallImputeMedians[1],
      peakGyroDegPerSec ?? _fallImputeMedians[2],
      baroAltitudeDeltaM ?? _fallImputeMedians[3],
      orientationDeltaDeg ?? _fallImputeMedians[4],
      stillnessRatio.clamp(0.0, 1.0),
      postImpactSteps.toDouble(),
      hrDeltaBpm ?? _fallImputeMedians[7],
      spo2Drop ?? _fallImputeMedians[8],
      0.0,
      hrvRmssdMs ?? _fallImputeMedians[10],
      isNightFlag ? 1.0 : 0.0,
    ];

    List<double> probs;
    String usedBackend = _fallBackend;

    if (_fallInterpreter != null) {
      final input = [x];
      final output = [List<double>.filled(5, 0.0)];
      _fallInterpreter!.run(input, output);
      probs = output[0];
      usedBackend = 'TFLITE_C_NATIVE';
    } else if (_fallWeights != null) {
      probs = _runMlpSoftmax(x, _fallWeights!);
      usedBackend = 'DART_MLP_WEIGHTS';
    } else {
      probs = _heuristicFallProbs(peakSvmG, stillnessRatio, postImpactSteps);
      usedBackend = 'HEURISTIC_STANDBY';
    }

    sw.stop();

    int bestIdx = 0;
    double bestProb = -1.0;
    for (int i = 0; i < 5; i++) {
      if (probs[i] > bestProb) {
        bestProb = probs[i];
        bestIdx = i;
      }
    }

    const classes = FallMlClass.values;
    final probMap = <FallMlClass, double>{
      for (int i = 0; i < 5; i++)
        classes[i]: double.parse(probs[i].clamp(0.0, 1.0).toStringAsFixed(4)),
    };

    return FallMlPrediction(
      predictedClass: classes[bestIdx],
      confidence: double.parse(bestProb.clamp(0.0, 1.0).toStringAsFixed(4)),
      probabilities: probMap,
      latencyUs: sw.elapsedMicroseconds,
      backend: usedBackend,
    );
  }

  /// ML-2: Đánh giá rủi ro bất thường hành trình hộ tống theo ngữ cảnh + Top-2 lý do thân thiện.
  JourneyMlPrediction evaluateJourneyRisk({
    required double crossTrackMeters,
    required double stationarySeconds,
    double speedKmh = 20.0,
    double speedDeltaKmh = 0.0,
    double headingChangeDeg = 10.0,
    required double nightRiskFactor,
    double progressRatio = 0.5,
    int nearbyHazardCount = 0,
    double heartRateDelta = 5.0,
    double batteryPct = 70.0,
  }) {
    final sw = Stopwatch()..start();

    final x = <double>[
      crossTrackMeters.clamp(0.0, 5000.0),
      stationarySeconds.clamp(0.0, 3600.0),
      speedKmh.clamp(0.0, 140.0),
      speedDeltaKmh.clamp(-80.0, 80.0),
      headingChangeDeg.clamp(0.0, 180.0),
      nightRiskFactor.clamp(0.0, 1.0),
      progressRatio.clamp(0.0, 1.0),
      nearbyHazardCount.toDouble().clamp(0.0, 10.0),
      heartRateDelta.clamp(-20.0, 100.0),
      batteryPct.clamp(0.0, 100.0),
    ];

    double prob;
    String usedBackend = _journeyBackend;

    if (_journeyInterpreter != null) {
      final input = [x];
      final output = [List<double>.filled(1, 0.0)];
      _journeyInterpreter!.run(input, output);
      prob = output[0][0].clamp(0.0, 1.0);
      usedBackend = 'TFLITE_C_NATIVE';
    } else if (_journeyWeights != null) {
      prob = _runMlpSigmoid(x, _journeyWeights!);
      usedBackend = 'DART_MLP_WEIGHTS';
    } else {
      prob = (crossTrackMeters > 350 || stationarySeconds > 240) ? 0.72 : 0.12;
      usedBackend = 'HEURISTIC_STANDBY';
    }

    sw.stop();

    final level = prob >= 0.70
        ? JourneyMlRiskLevel.high
        : prob >= 0.40
            ? JourneyMlRiskLevel.watch
            : JourneyMlRiskLevel.low;

    final reasons = _extractTopJourneyReasonsVi(x);

    return JourneyMlPrediction(
      riskProbability: double.parse(prob.toStringAsFixed(4)),
      riskLevel: level,
      topReasonsVi: reasons,
      latencyUs: sw.elapsedMicroseconds,
      backend: usedBackend,
    );
  }

  List<String> _extractTopJourneyReasonsVi(List<double> x) {
    if (_journeyXaiMean.length != 10 ||
        _journeyXaiScale.length != 10 ||
        _journeyXaiCoef.length != 10) {
      return const [];
    }
    final scored = <({String label, double contrib})>[];
    for (int i = 0; i < 10; i++) {
      final scale = _journeyXaiScale[i].abs() < 1e-6 ? 1.0 : _journeyXaiScale[i];
      final z = (x[i] - _journeyXaiMean[i]) / scale;
      final contrib = z * _journeyXaiCoef[i];
      if (contrib > 0.20) {
        scored.add((label: _journeyFriendlyLabelsVi[i], contrib: contrib));
      }
    }
    scored.sort((a, b) => b.contrib.compareTo(a.contrib));
    return scored.take(2).map((e) => e.label).toList();
  }

  List<double> _dense(
    List<double> input,
    List<List<double>> w,
    List<double> b,
    bool relu,
  ) {
    final out = List<double>.filled(b.length, 0.0);
    for (int i = 0; i < b.length; i++) {
      double acc = b[i];
      final row = w[i];
      for (int j = 0; j < input.length; j++) {
        acc += row[j] * input[j];
      }
      out[i] = relu ? (acc > 0.0 ? acc : 0.0) : acc;
    }
    return out;
  }

  List<double> _runMlpSoftmax(List<double> x, _MlpWeights weights) {
    final h1 = _dense(x, weights.w0, weights.b0, true);
    final h2 = _dense(h1, weights.w1, weights.b1, true);
    final logits = _dense(h2, weights.w2, weights.b2, false);
    final maxLogit = logits.reduce(math.max);
    final exps = logits.map((v) => math.exp((v - maxLogit).clamp(-40.0, 40.0))).toList();
    final sum = exps.fold<double>(0.0, (a, b) => a + b);
    return exps.map((v) => v / (sum > 0 ? sum : 1.0)).toList();
  }

  double _runMlpSigmoid(List<double> x, _MlpWeights weights) {
    final h1 = _dense(x, weights.w0, weights.b0, true);
    final h2 = _dense(h1, weights.w1, weights.b1, true);
    final out = _dense(h2, weights.w2, weights.b2, false);
    final z = out[0].clamp(-35.0, 35.0);
    return 1.0 / (1.0 + math.exp(-z));
  }

  List<double> _heuristicFallProbs(double svm, double stillness, int steps) {
    if (svm >= 6.0 && stillness >= 0.7) {
      return const [0.02, 0.03, 0.15, 0.02, 0.78];
    }
    if (svm >= 2.6 && stillness >= 0.65 && steps == 0) {
      return const [0.02, 0.08, 0.84, 0.04, 0.02];
    }
    if (svm >= 1.5 && stillness >= 0.85 && steps == 0) {
      return const [0.05, 0.10, 0.15, 0.68, 0.02];
    }
    if (steps >= 3) {
      return const [0.88, 0.10, 0.01, 0.005, 0.005];
    }
    return const [0.15, 0.80, 0.03, 0.01, 0.01];
  }

  /// Nhóm 38: Đẩy bất đồng bộ sự kiện suy luận Edge TinyML quan trọng lên Feature Store TOC
  void reportEdgeTelemetryAsync({
    required String modelId,
    required String entityType,
    required String entityId,
    String? userId,
    required String predictedLabel,
    required double predictedScore,
    required String backend,
    required int latencyUs,
    required Map<String, dynamic> features,
    List<String> imputedFields = const [],
    List<String> guardsTriggered = const [],
  }) {
    if (WatchSyncManager.kIsTesting) return;
    final runtime = backend == 'TFLITE_C_NATIVE'
        ? 'EDGE_TFLITE_C'
        : 'EDGE_DART_MLP';
    unawaited(
      ApiService.instance.uploadEdgeMlTelemetry(
        modelId: modelId,
        sourceRuntime: runtime,
        entityType: entityType,
        entityId: entityId,
        userId: userId,
        predictedLabel: predictedLabel,
        predictedScore: predictedScore,
        rawFeatureSummary: features,
        imputedFields: imputedFields,
        guardsTriggered: guardsTriggered,
        latencyMs: double.parse((latencyUs / 1000.0).toStringAsFixed(3)),
      ),
    );
  }

  Map<String, dynamic> getLoadedModelsSummary() => {
        'ml1FallMulticlass': {
          'ready': isFallModelReady,
          'nativeTflite': isFallNativeLoaded,
          'backend': _fallBackend,
          'asset': fallModelAsset,
        },
        'ml2JourneyAnomaly': {
          'ready': isJourneyModelReady,
          'nativeTflite': isJourneyNativeLoaded,
          'backend': _journeyBackend,
          'asset': journeyModelAsset,
        },
      };
}
