import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';

/// ============================================================================
/// NHÓM 34 — ENGINE DSP ÉP TIM CPR 110 BPM & ĐO ĐỘ SÂU TRỤC Z 50HZ THẬT
/// Chuẩn AHA 2020: Tần số 100–120 lần/phút, Độ sâu 5.0–6.0 cm, Chu kỳ 30:2.
///
/// Phương pháp vật lý (không sử dụng số ngẫu nhiên):
/// 1. Tách vector trọng lực 3 trục (orientation-invariant gravity projection)
///    để lấy gia tốc nén thẳng đứng thuần túy a_v(t) [m/s²] ngay cả khi cổ tay nghiêng.
/// 2. Lọc thông dải mượt (0.8–3.5 Hz) loại bỏ trọng lực tĩnh & rung tay tần số cao.
/// 3. Phát hiện chu kỳ nén (peak-to-peak với cửa sổ trơ 350 ms) tính BPM thực tế.
/// 4. Ước lượng độ sâu ép tim từng chu kỳ theo mô hình dao động điều hòa ép tim:
///      D_cm = 100 * a_p2p / (2 * pi * f)^2
///    và chất lượng nhả ngực (chest recoil symmetry).
/// ============================================================================
class WatchCprDspEngine extends ChangeNotifier {
  WatchCprDspEngine._();
  static final WatchCprDspEngine instance = WatchCprDspEngine._();

  static const double _gravityMs2 = 9.80665;
  static const int targetBpm = 110;
  static const int compressionsPerCycle = 30;

  bool _isActive = false;
  String? _activeIncidentId;
  DateTime? _startedAt;
  String? _doctorDirective;

  // Gravity & filter states
  bool _gravInitialized = false;
  double _gx = 0.0;
  double _gy = 0.0;
  double _gz = 1.0;
  double _filteredAccMs2 = 0.0;
  double _prevFilteredAccMs2 = 0.0;
  double _prevSlope = 0.0;

  // Per-cycle peak trackers
  double _cyclePosPeak = 0.0;
  double _cycleNegPeak = 0.0;
  int _lastCompressionMs = 0;

  // Sliding windows (5 recent cycles)
  final List<double> _recentBpms = [];
  final List<double> _recentDepthsCm = [];
  final List<double> _recentRecoils = [];

  // Running totals
  int _totalCompressions = 0;
  int _compressionsInCycle = 0;
  int _cyclesCount = 0;
  bool _isBreathingPause = false;
  double _currentRateBpm = 0.0;
  double _avgRateBpm = 0.0;
  double _currentDepthCm = 0.0;
  double _avgDepthCm = 0.0;
  double _recoilQualityPct = 0.0;
  int _handsOffSeconds = 0;
  double _bpmSum = 0.0;
  int _bpmCount = 0;
  double _depthSum = 0.0;
  int _depthCount = 0;

  Timer? _metronomeTimer;
  Timer? _handsOffTimer;
  Timer? _telemetryTimer;
  Timer? _breathingTimer;

  void Function(String pattern)? onHapticPattern;
  void Function(Map<String, dynamic> telemetry, {bool isSummary})? onEmitTelemetry;

  // Getters
  bool get isActive => _isActive;
  String? get activeIncidentId => _activeIncidentId;
  DateTime? get startedAt => _startedAt;
  String? get doctorDirective => _doctorDirective;
  int get totalCompressions => _totalCompressions;
  int get compressionsInCycle => _compressionsInCycle;
  int get cyclesCount => _cyclesCount;
  bool get isBreathingPause => _isBreathingPause;
  double get currentRateBpm => _currentRateBpm;
  double get avgRateBpm => _avgRateBpm;
  double get currentDepthCm => _currentDepthCm;
  double get avgDepthCm => _avgDepthCm;
  double get recoilQualityPct => _recoilQualityPct;
  int get handsOffSeconds => _handsOffSeconds;

  int get cprQualityScore {
    if (_totalCompressions < 2) return 0;
    final bpm = _currentRateBpm;
    final depth = _currentDepthCm;
    final rateScore = (bpm >= 100 && bpm <= 120)
        ? 100.0
        : (100.0 - (bpm < 100 ? (100 - bpm) * 3.0 : (bpm - 120) * 3.0)).clamp(0.0, 100.0);
    final depthScore = (depth >= 5.0 && depth <= 6.0)
        ? 100.0
        : (100.0 - (depth < 5.0 ? (5.0 - depth) * 28.0 : (depth - 6.0) * 25.0)).clamp(0.0, 100.0);
    final recoilScore = _recoilQualityPct.clamp(0.0, 100.0);
    return (rateScore * 0.4 + depthScore * 0.4 + recoilScore * 0.2).round();
  }

  String get liveCoachingCue {
    if (!_isActive) return 'Chạm Bắt đầu để đo nhịp ép tim thật';
    if (_isBreathingPause) return 'Thổi ngạt 2 nhịp · Chuẩn bị ép tiếp!';
    if (_totalCompressions == 0) return 'Đặt 2 tay giữa ngực · Ép theo nhịp rung';
    if (_currentRateBpm > 0 && _currentRateBpm < 98) return 'Ép NHANH hơn (100–120/p)';
    if (_currentRateBpm > 122) return 'Ép CHẬM lại (100–120/p)';
    if (_currentDepthCm > 0 && _currentDepthCm < 4.8) return 'Ấn SÂU hơn (5–6 cm)';
    if (_currentDepthCm > 6.3) return 'Giảm lực nhẹ · Cho ngực nảy hết';
    return 'Rất tốt! Giữ đều nhịp AHA 2020';
  }

  void setDoctorDirective(String? directive) {
    _doctorDirective = directive;
    notifyListeners();
  }

  void startSession({
    String? incidentId,
    bool enableTimers = true,
  }) {
    resetState();
    _isActive = true;
    _activeIncidentId = incidentId;
    _startedAt = DateTime.now();

    if (enableTimers) {
      // 110 BPM = 545.45 ms/beat
      _metronomeTimer = Timer.periodic(const Duration(milliseconds: 545), (_) {
        if (!_isActive || _isBreathingPause) return;
        onHapticPattern?.call('cpr_tick');
      });

      _handsOffTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!_isActive || _isBreathingPause) return;
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        if (_lastCompressionMs > 0 && nowMs - _lastCompressionMs > 2500) {
          _handsOffSeconds += 1;
          notifyListeners();
        }
      });

      _telemetryTimer = Timer.periodic(const Duration(seconds: 3), (_) {
        if (!_isActive || _totalCompressions == 0) return;
        onEmitTelemetry?.call(toTelemetryMap(), isSummary: false);
      });
    }

    notifyListeners();
  }

  Map<String, dynamic> stopSession() {
    final summary = toTelemetryMap();
    final hadCompressions = _totalCompressions > 0;
    _isActive = false;
    _metronomeTimer?.cancel();
    _handsOffTimer?.cancel();
    _telemetryTimer?.cancel();
    _breathingTimer?.cancel();
    _metronomeTimer = null;
    _handsOffTimer = null;
    _telemetryTimer = null;
    _breathingTimer = null;
    _isBreathingPause = false;
    if (hadCompressions) {
      onEmitTelemetry?.call(summary, isSummary: true);
    }
    notifyListeners();
    return summary;
  }

  void resetState() {
    _metronomeTimer?.cancel();
    _handsOffTimer?.cancel();
    _telemetryTimer?.cancel();
    _breathingTimer?.cancel();
    _metronomeTimer = null;
    _handsOffTimer = null;
    _telemetryTimer = null;
    _breathingTimer = null;

    _isActive = false;
    _activeIncidentId = null;
    _startedAt = null;
    _doctorDirective = null;
    _gravInitialized = false;
    _gx = 0.0;
    _gy = 0.0;
    _gz = 1.0;
    _filteredAccMs2 = 0.0;
    _prevFilteredAccMs2 = 0.0;
    _prevSlope = 0.0;
    _cyclePosPeak = 0.0;
    _cycleNegPeak = 0.0;
    _lastCompressionMs = 0;
    _recentBpms.clear();
    _recentDepthsCm.clear();
    _recentRecoils.clear();
    _totalCompressions = 0;
    _compressionsInCycle = 0;
    _cyclesCount = 0;
    _isBreathingPause = false;
    _currentRateBpm = 0.0;
    _avgRateBpm = 0.0;
    _currentDepthCm = 0.0;
    _avgDepthCm = 0.0;
    _recoilQualityPct = 0.0;
    _handsOffSeconds = 0;
    _bpmSum = 0.0;
    _bpmCount = 0;
    _depthSum = 0.0;
    _depthCount = 0;
  }

  /// Nạp mẫu gia tốc kế 3 trục thật (tần số 50Hz khuyến nghị, đơn vị g).
  void ingestAccelerometerSample({
    required double axG,
    required double ayG,
    required double azG,
    required int timestampMs,
    bool autoTriggerBreathingTimer = true,
  }) {
    if (!_isActive) return;

    // 1. Ước lượng vector trọng lực động bằng bộ lọc thông thấp chậm (alpha = 0.96 -> fc ~ 0.32Hz @ 50Hz)
    if (!_gravInitialized) {
      _gx = axG;
      _gy = ayG;
      _gz = azG;
      _gravInitialized = true;
    } else {
      const gravAlpha = 0.96;
      _gx = gravAlpha * _gx + (1.0 - gravAlpha) * axG;
      _gy = gravAlpha * _gy + (1.0 - gravAlpha) * ayG;
      _gz = gravAlpha * _gz + (1.0 - gravAlpha) * azG;
    }

    final gMag = math.sqrt(_gx * _gx + _gy * _gy + _gz * _gz);
    final safeG = gMag > 0.05 ? gMag : 1.0;
    final projG = (axG * _gx + ayG * _gy + azG * _gz) / safeG;
    final linearVertMs2 = (projG - gMag) * _gravityMs2;

    // 2. Làm mượt nhẹ triệt nhiễu cao tần (>4 Hz) trong khi giữ nguyên pha nén 1.5–2.5 Hz
    const lpBeta = 0.45;
    _prevFilteredAccMs2 = _filteredAccMs2;
    _filteredAccMs2 = lpBeta * linearVertMs2 + (1.0 - lpBeta) * _filteredAccMs2;

    if (_filteredAccMs2 > _cyclePosPeak) _cyclePosPeak = _filteredAccMs2;
    if (_filteredAccMs2 < _cycleNegPeak) _cycleNegPeak = _filteredAccMs2;

    final slope = _filteredAccMs2 - _prevFilteredAccMs2;
    final isLocalMax = _prevSlope > 0.0 && slope <= 0.0 && _prevFilteredAccMs2 >= 1.6;
    _prevSlope = slope;

    if (isLocalMax) {
      final elapsedMs = _lastCompressionMs > 0 ? (timestampMs - _lastCompressionMs) : 0;
      if (_lastCompressionMs == 0 || elapsedMs >= 350) {
        _registerCompressionCycle(
          timestampMs: timestampMs,
          elapsedMs: elapsedMs,
          autoTriggerBreathingTimer: autoTriggerBreathingTimer,
        );
      }
    }
  }

  void _registerCompressionCycle({
    required int timestampMs,
    required int elapsedMs,
    required bool autoTriggerBreathingTimer,
  }) {
    if (_isBreathingPause) {
      _isBreathingPause = false;
      _breathingTimer?.cancel();
    }

    _totalCompressions += 1;
    _compressionsInCycle += 1;

    if (_lastCompressionMs > 0 && elapsedMs >= 350 && elapsedMs <= 1600) {
      final periodSec = elapsedMs / 1000.0;
      final instBpm = 60.0 / periodSec;
      _recentBpms.add(instBpm);
      if (_recentBpms.length > 5) _recentBpms.removeAt(0);
      _currentRateBpm = _recentBpms.reduce((a, b) => a + b) / _recentBpms.length;
      _bpmSum += instBpm;
      _bpmCount += 1;
      _avgRateBpm = _bpmSum / _bpmCount;

      // Ước lượng độ sâu nén đỉnh-đỉnh theo mô hình điều hòa: D_cm = 100 * a_p2p / (2*pi*f)^2
      // Hiệu chỉnh nhẹ hệ số suy giảm lọc thông thấp (gain ~ 0.90 ở 1.83Hz)
      final fHz = (_currentRateBpm / 60.0).clamp(1.0, 2.8);
      final omega = 2.0 * math.pi * fHz;
      final negAbs = _cycleNegPeak.abs();
      final posAbs = _cyclePosPeak.abs();
      final aP2p = (posAbs + (negAbs > 0.5 ? negAbs : posAbs)) / 0.90;
      final depthCm = (100.0 * aP2p / (omega * omega)).clamp(1.2, 8.8);

      _recentDepthsCm.add(depthCm);
      if (_recentDepthsCm.length > 5) _recentDepthsCm.removeAt(0);
      _currentDepthCm = _recentDepthsCm.reduce((a, b) => a + b) / _recentDepthsCm.length;
      _depthSum += depthCm;
      _depthCount += 1;
      _avgDepthCm = _depthSum / _depthCount;

      final maxPeak = math.max(posAbs, negAbs);
      final minPeak = math.min(posAbs, negAbs);
      final recoilPct = maxPeak > 0.2 ? ((minPeak / maxPeak) * 100.0).clamp(20.0, 100.0) : 85.0;
      _recentRecoils.add(recoilPct);
      if (_recentRecoils.length > 5) _recentRecoils.removeAt(0);
      _recoilQualityPct = _recentRecoils.reduce((a, b) => a + b) / _recentRecoils.length;
    }

    _lastCompressionMs = timestampMs;
    _cyclePosPeak = 0.0;
    _cycleNegPeak = 0.0;

    if (_compressionsInCycle >= compressionsPerCycle) {
      _cyclesCount += 1;
      _compressionsInCycle = 0;
      _isBreathingPause = true;
      onHapticPattern?.call('cpr_breathe');
      if (autoTriggerBreathingTimer) {
        _breathingTimer?.cancel();
        _breathingTimer = Timer(const Duration(seconds: 4), () {
          _isBreathingPause = false;
          notifyListeners();
        });
      }
    }

    notifyListeners();
  }

  Map<String, dynamic> toTelemetryMap() {
    return {
      if (_activeIncidentId != null) 'incidentId': _activeIncidentId,
      'currentRateBpm': double.parse(_currentRateBpm.toStringAsFixed(1)),
      'avgRateBpm': double.parse(_avgRateBpm.toStringAsFixed(1)),
      'depthCm': double.parse(_currentDepthCm.toStringAsFixed(1)),
      'avgDepthCm': double.parse(_avgDepthCm.toStringAsFixed(1)),
      'recoilQualityPct': double.parse(_recoilQualityPct.toStringAsFixed(1)),
      'compressionsCount': _totalCompressions,
      'cyclesCount': _cyclesCount,
      'handsOffSeconds': _handsOffSeconds,
      'cprQualityScore': cprQualityScore,
      'source': 'WATCH_5_ACCEL_50HZ',
    };
  }
}
