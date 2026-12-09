import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';

import 'fall_fusion_engine.dart';
import 'pedometer_service.dart';
import 'stroke_defense_service.dart';
import 'watch_sync_manager.dart';

class WristMedicationItem {
  const WristMedicationItem({
    required this.id,
    required this.name,
    required this.dosage,
    required this.timeHHmm,
    this.takenToday = false,
  });

  final String id;
  final String name;
  final String dosage;
  final String timeHHmm;
  final bool takenToday;

  WristMedicationItem copyWith({bool? takenToday}) => WristMedicationItem(
        id: id,
        name: name,
        dosage: dosage,
        timeHHmm: timeHHmm,
        takenToday: takenToday ?? this.takenToday,
      );

  factory WristMedicationItem.fromJson(Map<String, dynamic> json) {
    final todayKey = _todayKey();
    final takenDates = (json['takenDates'] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .toList();
    return WristMedicationItem(
      id: (json['id'] ?? json['_id'] ?? '').toString(),
      name: (json['name'] ?? 'Thuốc định kỳ').toString(),
      dosage: (json['dosage'] ?? '').toString(),
      timeHHmm: (json['timeHHmm'] ?? '08:00').toString(),
      takenToday: json['takenToday'] == true || takenDates.contains(todayKey),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'dosage': dosage,
        'timeHHmm': timeHHmm,
        'takenToday': takenToday,
      };

  static String _todayKey() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }
}

class BioActiveCheckupRecord {
  const BioActiveCheckupRecord({
    required this.timestamp,
    required this.heartRateBpm,
    required this.hrvRmssdMs,
    required this.hrvSdnnMs,
    required this.stressScore,
    required this.irregularRhythmSuspected,
    required this.rhythmSource,
    this.skinTempC,
  });

  final DateTime timestamp;
  final int heartRateBpm;
  final double hrvRmssdMs;
  final double hrvSdnnMs;
  final int stressScore;
  final bool irregularRhythmSuspected;
  final String rhythmSource;
  final double? skinTempC;

  Map<String, dynamic> toJson() => {
        'timestamp': timestamp.toIso8601String(),
        'heartRate': heartRateBpm,
        'hrvRmssdMs': hrvRmssdMs,
        'hrvSdnnMs': hrvSdnnMs,
        'stressScore': stressScore,
        'irregularRhythmSuspected': irregularRhythmSuspected,
        'rhythmSource': rhythmSource,
        if (skinTempC != null) 'skinTempC': skinTempC,
      };
}

/// ============================================================================
/// SAFESOLO - SOLO HEALTH GUARDIAN (5 TÍNH NĂNG SỨC KHỎE THỰC TẾ CHO NGƯỜI SỐNG 1 MÌNH)
/// 1. Resting HR Anomaly Guard (Nhịp tim tĩnh bất thường >122 hoặc <44 BPM kéo dài 60s)
/// 2. Active 30s BioActive Check-Up (HR · HRV RMSSD · Stress 0-100 · Sàng lọc Loạn nhịp)
/// 3. Night Sleep & Nocturnal Safety Shield (Tự nhận diện ngủ đêm, vẫn canh gác tai biến/ngã)
/// 4. Medication Wrist Guard (Nhắc thuốc rung cổ tay + Bấm ✅ Đã uống 1 chạm)
/// 5. Hardware Sensor Diagnostic Inventory (Báo cáo trung thực 100% cảm biến Watch 5)
/// ============================================================================
class SoloHealthGuardianService extends ChangeNotifier {
  SoloHealthGuardianService._();
  static final SoloHealthGuardianService instance = SoloHealthGuardianService._();

  @visibleForTesting
  SoloHealthGuardianService.testable({DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  DateTime Function() _clock = DateTime.now;

  // 1. Resting HR Baseline & Anomaly Guard (0 until real resting samples arrive)
  double _restingHrBaseline = 0.0;
  DateTime? _abnormalRestingHrStart;
  DateTime? _lastRestingAlertAt;
  bool _isRestingHrAnomalyActive = false;
  String? _restingHrAnomalyReason;

  // 2. Active 30s BioActive Check-Up
  bool _isCheckupRunning = false;
  int _checkupSecondsRemaining = 0;
  bool _checkupMotionPaused = false;
  Timer? _checkupTimer;
  final List<BioActiveCheckupRecord> _checkupHistory = [];

  // 3. Night Sleep & Nocturnal Safety Shield (thật)
  bool _isNightSleepShieldActive = false;
  DateTime? _sleepDetectedSince;
  int _sleepMinHr = 0;
  int _sleepMaxHr = 0;
  int _sleepHrSum = 0;
  int _sleepHrCount = 0;
  int _nocturnalWakeups = 0;
  double? _skinTempC;
  double _pressureHpa = 0.0;
  double _altitudeMeters = 0.0;

  // 4. Medication Wrist Guard
  List<WristMedicationItem> _medications = const [];

  // 5. Real Hardware Sensor Inventory (from MainActivity.kt)
  Map<String, dynamic> _sensorInventory = const {};

  // Callbacks
  void Function(int bpm, String reason)? onRestingHrAnomalyTriggered;

  // Getters
  double get restingHrBaseline => double.parse(_restingHrBaseline.toStringAsFixed(1));
  bool get isRestingHrAnomalyActive => _isRestingHrAnomalyActive;
  String? get restingHrAnomalyReason => _restingHrAnomalyReason;

  bool get isCheckupRunning => _isCheckupRunning;
  int get checkupSecondsRemaining => _checkupSecondsRemaining;
  bool get checkupMotionPaused => _checkupMotionPaused;
  List<BioActiveCheckupRecord> get checkupHistory => List.unmodifiable(_checkupHistory);
  BioActiveCheckupRecord? get latestCheckup =>
      _checkupHistory.isNotEmpty ? _checkupHistory.first : null;

  bool get isNightSleepShieldActive => _isNightSleepShieldActive;
  DateTime? get sleepDetectedSince => _sleepDetectedSince;
  int get sleepMinHr => _sleepMinHr;
  int get sleepMaxHr => _sleepMaxHr;
  int get sleepAvgHr => _sleepHrCount > 0 ? (_sleepHrSum / _sleepHrCount).round() : 0;
  int get nocturnalWakeups => _nocturnalWakeups;
  double? get skinTempC => _skinTempC;
  double get pressureHpa => _pressureHpa;
  double get altitudeMeters => _altitudeMeters;

  List<WristMedicationItem> get medications => List.unmodifiable(_medications);
  Map<String, dynamic> get sensorInventory => Map.unmodifiable(_sensorInventory);

  List<Map<String, dynamic>> get sensorList {
    final raw = _sensorInventory['sensors'];
    if (raw is List) {
      return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    }
    return const [];
  }

  /// Chỉ trả thuốc đang đến giờ uống (±45 phút) và chưa uống hôm nay (không hiện thuốc cách 10 tiếng)
  WristMedicationItem? get dueMedication {
    final now = _clock();
    final nowMins = now.hour * 60 + now.minute;
    for (final med in _medications) {
      if (med.takenToday) continue;
      final parts = med.timeHHmm.split(':');
      if (parts.length == 2) {
        final h = int.tryParse(parts[0]) ?? 8;
        final m = int.tryParse(parts[1]) ?? 0;
        final schedMins = h * 60 + m;
        var diff = (nowMins - schedMins).abs();
        if (diff > 720) diff = 1440 - diff;
        if (diff <= 45) {
          return med;
        }
      }
    }
    return null;
  }

  /// Cập nhật chẩn đoán phần cứng thật từ Watch 5
  void updateSensorInventory(Map<String, dynamic> inventory) {
    _sensorInventory = Map<String, dynamic>.from(inventory);
    notifyListeners();
  }

  void updateBarometer({required double pressureHpa, required double altitudeMeters}) {
    _pressureHpa = double.parse(pressureHpa.toStringAsFixed(1));
    _altitudeMeters = double.parse(altitudeMeters.toStringAsFixed(1));
    notifyListeners();
  }

  void updateSkinTemp(double tempC) {
    if (tempC < 24.0 || tempC > 44.0) return;
    _skinTempC = double.parse(tempC.toStringAsFixed(1));
    notifyListeners();
  }

  /// Nhóm 65: Cập nhật snapshot cảm biến mở rộng từ Watch 5 (Bluetooth DataLayer / Azure Cloud)
  void updateTelemetrySnapshot({
    double? skinTempC,
    double? pressureHpa,
    double? altitudeMeters,
    Map<String, dynamic>? sensorInventory,
  }) {
    bool changed = false;
    if (skinTempC != null && skinTempC >= 24.0 && skinTempC <= 44.0) {
      final rounded = double.parse(skinTempC.toStringAsFixed(1));
      if (_skinTempC != rounded) {
        _skinTempC = rounded;
        changed = true;
      }
    }
    if (pressureHpa != null && pressureHpa > 300.0 && pressureHpa < 1200.0) {
      final rounded = double.parse(pressureHpa.toStringAsFixed(1));
      if (_pressureHpa != rounded) {
        _pressureHpa = rounded;
        changed = true;
      }
    }
    if (altitudeMeters != null && altitudeMeters.isFinite) {
      final rounded = double.parse(altitudeMeters.toStringAsFixed(1));
      if (_altitudeMeters != rounded) {
        _altitudeMeters = rounded;
        changed = true;
      }
    }
    if (sensorInventory != null && sensorInventory.isNotEmpty) {
      _sensorInventory = Map<String, dynamic>.from(sensorInventory);
      changed = true;
    }
    if (changed) {
      notifyListeners();
    }
  }

  /// Nhóm 65: Nạp kết quả đo BioActive 30s (HRV/Stress/AFib) nhận từ Watch 5 vào bảng sức khỏe Phone
  void ingestRemoteCheckup(Map<String, dynamic> data) {
    final hr = (data['heartRateBpm'] as num?)?.toInt() ??
        (data['heartRate'] as num?)?.toInt() ??
        0;
    final rmssd = (data['hrvRmssdMs'] as num?)?.toDouble() ?? 0.0;
    final sdnn = (data['hrvSdnnMs'] as num?)?.toDouble() ?? 0.0;
    final stress = (data['stressScore'] as num?)?.toInt() ?? 0;
    final irregular = data['irregularRhythmSuspected'] == true;
    final source = data['rhythmSource']?.toString().trim();
    final skinTemp = (data['skinTempC'] as num?)?.toDouble();
    if (hr <= 0 && rmssd <= 0 && stress <= 0) return;

    final ts = DateTime.tryParse(data['timestamp']?.toString() ?? '') ?? _clock();
    if (_checkupHistory.isNotEmpty) {
      final latest = _checkupHistory.first;
      if ((latest.timestamp.difference(ts).inSeconds).abs() <= 2 &&
          latest.heartRateBpm == hr &&
          (latest.hrvRmssdMs - rmssd).abs() < 0.1) {
        return;
      }
    }

    if (skinTemp != null && skinTemp >= 24.0 && skinTemp <= 44.0) {
      _skinTempC = double.parse(skinTemp.toStringAsFixed(1));
    }

    final record = BioActiveCheckupRecord(
      timestamp: ts,
      heartRateBpm: hr,
      hrvRmssdMs: rmssd,
      hrvSdnnMs: sdnn,
      stressScore: stress,
      irregularRhythmSuspected: irregular,
      rhythmSource: (source != null && source.isNotEmpty) ? source : 'Galaxy Watch 5 BioActive',
      skinTempC: skinTemp,
    );
    _checkupHistory.insert(0, record);
    if (_checkupHistory.length > 20) {
      _checkupHistory.removeLast();
    }
    notifyListeners();
  }

  /// Đánh giá Nhịp tim nghỉ bất thường & Khiên Giấc Ngủ Đêm theo mẫu sinh tồn thật
  void evaluateVitalsSample({
    required int heartRate,
    required bool isOffWrist,
    required double wristSmaG,
    DateTime? timestamp,
  }) {
    final now = timestamp ?? _clock();
    if (isOffWrist || heartRate <= 0) {
      _abnormalRestingHrStart = null;
      return;
    }

    final isWristCalm = wristSmaG < 0.14;

    // 1. Học nhịp tim nghỉ cá nhân thật (khởi đầu từ mẫu nghỉ đầu tiên thay vì cứng 72.0)
    if (isWristCalm && heartRate >= 50 && heartRate <= 105) {
      if (_restingHrBaseline <= 0) {
        _restingHrBaseline = heartRate.toDouble();
      } else {
        _restingHrBaseline = (_restingHrBaseline * 0.96) + (heartRate * 0.04);
      }
    }

    final effectiveBaseline = _restingHrBaseline > 0 ? _restingHrBaseline : 72.0;

    // 2. Phát hiện Nhịp tim tĩnh bất thường (Tachycardia / Bradycardia khi đang nghỉ)
    final isHighResting = heartRate >= 122 || (_restingHrBaseline > 0 && heartRate >= (effectiveBaseline + 42));
    final isLowResting = heartRate <= 44;

    if (isWristCalm && (isHighResting || isLowResting)) {
      _abnormalRestingHrStart ??= now;
      final sustainedSec = now.difference(_abnormalRestingHrStart!).inSeconds;
      final cooldownOk = _lastRestingAlertAt == null ||
          now.difference(_lastRestingAlertAt!).inMinutes >= 5;
      if (sustainedSec >= 60 && cooldownOk) {
        _isRestingHrAnomalyActive = true;
        _lastRestingAlertAt = now;
        _restingHrAnomalyReason = isHighResting
            ? 'Nhịp tim khi nghỉ tăng cao bất thường ($heartRate BPM > nền ${effectiveBaseline.round()} BPM kéo dài ${sustainedSec}s)'
            : 'Nhịp tim khi nghỉ tụt thấp nguy hiểm ($heartRate BPM kéo dài ${sustainedSec}s)';
        onRestingHrAnomalyTriggered?.call(heartRate, _restingHrAnomalyReason!);
        WatchSyncManager.instance.emitRestingHrAnomaly(
          heartRate: heartRate,
          restingBaseline: effectiveBaseline.round(),
          reason: _restingHrAnomalyReason!,
        );
        notifyListeners();
      }
    } else {
      _abnormalRestingHrStart = null;
      if (_isRestingHrAnomalyActive && heartRate >= 52 && heartRate <= 108) {
        _isRestingHrAnomalyActive = false;
        _restingHrAnomalyReason = null;
        notifyListeners();
      }
    }

    // 3. Khiên Giấc Ngủ Đêm (22:30 -> 06:30 + cổ tay tĩnh + nhịp tim nghỉ dịu)
    final minsOfDay = now.hour * 60 + now.minute;
    final inNightWindow = minsOfDay >= 22 * 60 + 30 || minsOfDay <= 6 * 60 + 30;
    if (inNightWindow && wristSmaG < 0.08 && heartRate <= (effectiveBaseline + 8)) {
      if (!_isNightSleepShieldActive) {
        _isNightSleepShieldActive = true;
        _sleepDetectedSince = now;
        _sleepMinHr = heartRate;
        _sleepMaxHr = heartRate;
        _sleepHrSum = heartRate;
        _sleepHrCount = 1;
        notifyListeners();
      } else {
        if (_sleepMinHr == 0 || heartRate < _sleepMinHr) _sleepMinHr = heartRate;
        if (heartRate > _sleepMaxHr) _sleepMaxHr = heartRate;
        _sleepHrSum += heartRate;
        _sleepHrCount++;
      }
    } else if (!inNightWindow || wristSmaG > 0.30) {
      if (_isNightSleepShieldActive) {
        if (inNightWindow && wristSmaG > 0.30) {
          _nocturnalWakeups++;
        }
        _isNightSleepShieldActive = false;
        _sleepDetectedSince = null;
        notifyListeners();
      }
    }
  }

  /// Đo chuẩn BioActive 30 giây (HR + HRV RMSSD + Stress + Sàng lọc Loạn nhịp)
  void start30sBioActiveCheckup({
    int durationSeconds = 30,
    void Function(BioActiveCheckupRecord record)? onCompleted,
  }) {
    _checkupTimer?.cancel();
    _isCheckupRunning = true;
    _checkupSecondsRemaining = durationSeconds;
    _checkupMotionPaused = false;
    notifyListeners();

    _checkupTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      final stroke = StrokeDefenseService.instance;
      if (stroke.isPpgMotionArtifactGated) {
        _checkupMotionPaused = true;
        notifyListeners();
        return;
      }
      _checkupMotionPaused = false;

      if (_checkupSecondsRemaining > 1) {
        _checkupSecondsRemaining--;
        notifyListeners();
      } else {
        timer.cancel();
        _isCheckupRunning = false;
        _checkupSecondsRemaining = 0;

        final hr = FallFusionEngine.instance.heartRate;
        final record = BioActiveCheckupRecord(
          timestamp: _clock(),
          heartRateBpm: hr > 0 ? hr : PedometerService.instance.heartRate,
          hrvRmssdMs: stroke.rmssdMs,
          hrvSdnnMs: stroke.sdnnMs,
          stressScore: stroke.stressScore,
          irregularRhythmSuspected: stroke.isAfibDetected,
          rhythmSource: stroke.rhythmSourceLabel,
          skinTempC: _skinTempC,
        );
        _checkupHistory.insert(0, record);
        if (_checkupHistory.length > 20) _checkupHistory.removeLast();

        WatchSyncManager.instance.emitHrvCheckupResult(record.toJson());
        onCompleted?.call(record);
        notifyListeners();
      }
    });
  }

  void cancelCheckup() {
    _checkupTimer?.cancel();
    _isCheckupRunning = false;
    _checkupSecondsRemaining = 0;
    _checkupMotionPaused = false;
    notifyListeners();
  }

  /// Cập nhật danh sách thuốc từ Phone/Backend sang Watch 5
  void setMedications(List<WristMedicationItem> items) {
    _medications = List<WristMedicationItem>.from(items);
    notifyListeners();
  }

  void setMedicationsFromJsonList(List<dynamic> rawList) {
    final parsed = rawList
        .whereType<Map>()
        .map((e) => WristMedicationItem.fromJson(Map<String, dynamic>.from(e)))
        .where((m) => m.name.isNotEmpty)
        .toList();
    setMedications(parsed);
  }

  String medicationsToJsonString() =>
      jsonEncode(_medications.map((m) => m.toJson()).toList());

  /// Xác nhận 1 chạm "✅ Đã uống" trên cổ tay Galaxy Watch 5
  WristMedicationItem? markMedicationTakenOnWrist(String medId) {
    WristMedicationItem? target;
    _medications = _medications.map((m) {
      if (m.id == medId || (medId.isEmpty && target == null && !m.takenToday)) {
        target = m.copyWith(takenToday: true);
        return target!;
      }
      return m;
    }).toList();

    if (target != null) {
      WatchSyncManager.instance.emitMedicationTaken(
        medicationId: target!.id,
        medicationName: target!.name,
        dosage: target!.dosage,
      );
      notifyListeners();
    }
    return target;
  }

  void acknowledgeRestingHrAnomaly() {
    _isRestingHrAnomalyActive = false;
    _restingHrAnomalyReason = null;
    _abnormalRestingHrStart = null;
    notifyListeners();
  }

  @visibleForTesting
  void resetForTesting() {
    _checkupTimer?.cancel();
    _restingHrBaseline = 0.0;
    _abnormalRestingHrStart = null;
    _lastRestingAlertAt = null;
    _isRestingHrAnomalyActive = false;
    _restingHrAnomalyReason = null;
    _isCheckupRunning = false;
    _checkupSecondsRemaining = 0;
    _checkupMotionPaused = false;
    _checkupHistory.clear();
    _isNightSleepShieldActive = false;
    _sleepDetectedSince = null;
    _sleepMinHr = 0;
    _sleepMaxHr = 0;
    _sleepHrSum = 0;
    _sleepHrCount = 0;
    _nocturnalWakeups = 0;
    _skinTempC = null;
    _pressureHpa = 0.0;
    _altitudeMeters = 0.0;
    _medications = const [];
    _sensorInventory = const {};
    onRestingHrAnomalyTriggered = null;
    notifyListeners();
  }
}
