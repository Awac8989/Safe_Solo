import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:pedometer/pedometer.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/constants.dart';
import 'api_service.dart';

class DailyStepRecord {
  final String date; // yyyy-MM-dd
  final int watchSteps;
  final int phoneSteps;
  final int totalSteps;
  final int goal;
  final double distanceKm;
  final int calories;

  const DailyStepRecord({
    required this.date,
    required this.watchSteps,
    required this.phoneSteps,
    required this.totalSteps,
    required this.goal,
    required this.distanceKm,
    required this.calories,
  });

  Map<String, dynamic> toJson() => {
        'date': date,
        'watchSteps': watchSteps,
        'phoneSteps': phoneSteps,
        'totalSteps': totalSteps,
        'goal': goal,
        'distanceKm': distanceKm,
        'calories': calories,
      };

  factory DailyStepRecord.fromJson(Map<String, dynamic> json) {
    final w = (json['watchSteps'] as num?)?.toInt() ?? 0;
    final p = (json['phoneSteps'] as num?)?.toInt() ?? 0;
    final rawTotal = (json['steps'] as num?)?.toInt() ??
        (json['totalSteps'] as num?)?.toInt() ??
        math.max(w, p);
    return DailyStepRecord(
      date: (json['dayKey'] ?? json['date'])?.toString() ?? '',
      watchSteps: w > 0 ? w : (json['source'] == 'WATCH5' ? rawTotal : 0),
      phoneSteps: p > 0 ? p : (json['source'] != 'WATCH5' ? rawTotal : 0),
      totalSteps: rawTotal,
      goal: (json['dailyStepGoal'] as num?)?.toInt() ??
          (json['goal'] as num?)?.toInt() ??
          6000,
      distanceKm: (json['distanceKm'] as num?)?.toDouble() ?? 0.0,
      calories: (json['calories'] as num?)?.round() ?? 0,
    );
  }
}

/// ============================================================================
/// SAFESOLO - UNIFIED REAL STEP TRACKER (WATCH 5 + PHONE PEDOMETER)
/// - Hợp nhất bước chân thật giữa Galaxy Watch 5 & cảm biến điện thoại: max(watch, phone)
/// - Lưu dayKey yyyy-MM-dd, xử lý qua 00:00 + khởi động lại giữa ngày không mất bước
/// - Thống kê 24 giờ, lịch sử 7 ngày, nhịp bước (SPM) & nhắc ít vận động
/// ============================================================================
class PedometerService extends ChangeNotifier {
  PedometerService._();
  static final PedometerService instance = PedometerService._();

  static const String _kDayKey = 'safesolo_steps_day_key';
  static const String _kWatchDaily = 'safesolo_steps_watch_daily';
  static const String _kPhoneDaily = 'safesolo_steps_phone_daily';
  static const String _kPhoneLastHw = 'safesolo_steps_phone_last_hw';
  static const String _kDailyGoal = 'safesolo_steps_daily_goal';
  static const String _kHourlyBuckets = 'safesolo_steps_hourly_buckets';
  static const String _kHistory7d = 'safesolo_steps_history_7d';
  static const String _kLastStepAt = 'safesolo_steps_last_step_at';
  static const String _kHeightCm = 'safesolo_steps_height_cm';
  static const String _kWeightKg = 'safesolo_steps_weight_kg';

  StreamSubscription<StepCount>? _stepCountSubscription;
  Timer? _sedentaryTimer;
  Timer? _cloudSyncDebounce;

  String _dayKey = _formatDayKey(DateTime.now());
  int _watchDailySteps = 0;
  int _phoneDailySteps = 0;
  int _phoneLastRawHardware = -1;
  int _dailyGoal = 6000;
  List<int> _hourlyBuckets = List<int>.filled(24, 0);
  final List<DailyStepRecord> _history7Days = <DailyStepRecord>[];
  final List<DateTime> _recentStepTimestamps = <DateTime>[];
  final StreamController<Map<String, dynamic>> _watchAlertController =
      StreamController<Map<String, dynamic>>.broadcast();

  int _heartRate = 0; // 0 = chưa có số đo thật
  int _spO2 = 0; // 0 = chưa có số đo thật
  int _battery = -1; // -1 = chưa có số đo thật
  bool _isOffWrist = false;
  bool _isPaired = false;
  DateTime? _lastStepAt;
  String? _activeUserId;

  double _heightCm = 165.0;
  double _weightKg = 60.0;

  // Burst tracking (cho Smart Passive Check-in khi đi bộ liên tục >= 200 bước)
  int _burstAccumulatedSteps = 0;
  int _lastBurstCheckpoint = 0;
  DateTime? _burstWindowStart;
  void Function(int totalSteps, int burstSteps)? onStepBurstDetected;
  final Set<void Function(int totalSteps, int burstSteps)> _burstListeners = {};

  /// Delegate do WatchSyncManager/AppProvider gắn để tránh circular import
  void Function(int dailyGoal)? onDailyGoalChangedSync;

  // Getters
  int get steps => math.max(_watchDailySteps, _phoneDailySteps);
  int get watchSteps => _watchDailySteps;
  int get phoneSteps => _phoneDailySteps;
  int get dailyGoal => _dailyGoal;
  String get dayKey => _dayKey;
  String get watchModel => 'Samsung Galaxy Watch 5 (SM-R900)';
  double get calories => caloriesBurned.toDouble();
  int get lastBurstCheckpoint => _lastBurstCheckpoint;
  Stream<Map<String, dynamic>> get watchAlertStream => _watchAlertController.stream;
  List<int> get hourlyBuckets => List<int>.unmodifiable(_hourlyBuckets);
  List<DailyStepRecord> get history7Days => List<DailyStepRecord>.unmodifiable(_history7Days);

  int get heartRate => _heartRate;
  int get spO2 => _spO2;
  int get battery => _battery;
  bool get isOffWrist => _isOffWrist;
  bool get isPaired => _isPaired;
  DateTime? get lastStepAt => _lastStepAt;

  bool get isWalking =>
      _lastStepAt != null && DateTime.now().difference(_lastStepAt!).inSeconds < 15;

  String get activeStepSource {
    if (_watchDailySteps == 0 && _phoneDailySteps == 0) {
      return _isPaired ? 'Đang chờ cảm biến Watch/Phone' : 'Cảm biến điện thoại';
    }
    return _watchDailySteps >= _phoneDailySteps && _watchDailySteps > 0
        ? 'Samsung Galaxy Watch 5'
        : 'Cảm biến điện thoại';
  }

  double get cadenceSpm {
    final now = DateTime.now();
    _recentStepTimestamps.removeWhere((t) => now.difference(t).inSeconds > 30);
    if (_recentStepTimestamps.isEmpty) return 0.0;
    return (_recentStepTimestamps.length * 2.0).clamp(0.0, 220.0);
  }

  int get sedentaryMinutes {
    final now = DateTime.now();
    if (_lastStepAt == null) return 0;
    return now.difference(_lastStepAt!).inMinutes.clamp(0, 1440);
  }

  bool get isSedentaryAlertActive {
    if (_isOffWrist) return false;
    final now = DateTime.now();
    if (now.hour < 7 || now.hour >= 22) return false;
    return sedentaryMinutes >= 60;
  }

  double get goalProgress {
    if (_dailyGoal <= 0) return 0.0;
    return (steps / _dailyGoal).clamp(0.0, 1.0);
  }

  double get distanceKm {
    final s = steps;
    if (s <= 0) return 0.0;
    final strideMeters = (_heightCm * 0.415) / 100.0;
    return (s * strideMeters) / 1000.0;
  }

  int get caloriesBurned {
    final s = steps;
    if (s <= 0) return 0;
    return (s * _weightKg * 0.00057).round();
  }

  void addStepBurstListener(void Function(int totalSteps, int burstSteps) listener) {
    _burstListeners.add(listener);
  }

  void removeStepBurstListener(void Function(int totalSteps, int burstSteps) listener) {
    _burstListeners.remove(listener);
  }

  void setPaired(bool val) {
    if (_isPaired != val) {
      _isPaired = val;
      notifyListeners();
    }
  }

  void setOffWrist(bool val) {
    if (_isOffWrist != val) {
      _isOffWrist = val;
      notifyListeners();
    }
  }

  void setHeartRate(int bpm) {
    if (bpm >= 0 && _heartRate != bpm) {
      _heartRate = bpm;
      notifyListeners();
    }
  }

  void setBattery(int pct) {
    if (_battery != pct) {
      _battery = pct;
      notifyListeners();
    }
  }

  void emitWatchEmergencyAlert({
    required String type,
    required String message,
    Map<String, dynamic>? extra,
  }) {
    _watchAlertController.add({
      'type': type,
      'message': message,
      'heartRate': _heartRate,
      'spO2': _spO2,
      'battery': _battery,
      'timestamp': DateTime.now().toIso8601String(),
      if (extra != null) ...extra,
    });
  }

  void resetBurstCheckpoint([int? checkpoint]) {
    _lastBurstCheckpoint = checkpoint ?? steps;
    _burstAccumulatedSteps = 0;
    _burstWindowStart = null;
  }

  Future<void> initialize({String? userId}) => init(userId: userId);

  void configureUserBodyMetrics({double? heightCm, double? weightKg}) {
    bool changed = false;
    if (heightCm != null && heightCm > 100 && heightCm < 240 && heightCm != _heightCm) {
      _heightCm = heightCm;
      changed = true;
    }
    if (weightKg != null && weightKg > 25 && weightKg < 250 && weightKg != _weightKg) {
      _weightKg = weightKg;
      changed = true;
    }
    if (changed) {
      _persistState();
      notifyListeners();
    }
  }

  static String _formatDayKey(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static bool get _isTestEnv =>
      const bool.fromEnvironment('flutter.testing') ||
      (!kIsWeb && Platform.environment.containsKey('FLUTTER_TEST'));

  Future<void> init({String? userId}) async {
    if (userId != null && userId.isNotEmpty) {
      _activeUserId = userId;
    }
    await _loadPersistedState();
    _ensureDayRollover(DateTime.now());
    if (_isTestEnv) return;
    _startPhoneStepListener();
    _sedentaryTimer?.cancel();
    _sedentaryTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      _ensureDayRollover(DateTime.now());
      notifyListeners();
    });
    if (_activeUserId != null && _activeUserId!.isNotEmpty) {
      unawaited(fetchDailyStepsFromCloud(_activeUserId!));
    }
  }

  void _startPhoneStepListener() {
    if (kIsWeb) return;
    if (_stepCountSubscription != null) return;
    try {
      _stepCountSubscription = Pedometer.stepCountStream.listen(
        (StepCount event) {
          ingestPhoneHardwareSteps(event.steps, now: event.timeStamp);
        },
        onError: (err) {
          debugPrint('[UnifiedStepTracker] Phone step stream unavailable: $err');
        },
      );
    } catch (e) {
      debugPrint('[UnifiedStepTracker] Pedometer init skipped: $e');
    }
  }

  Future<void> _loadPersistedState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedDay = prefs.getString(_kDayKey);
      if (savedDay != null && savedDay.isNotEmpty) {
        _dayKey = savedDay;
      }
      _watchDailySteps = prefs.getInt(_kWatchDaily) ?? 0;
      _phoneDailySteps = prefs.getInt(_kPhoneDaily) ?? 0;
      _phoneLastRawHardware = prefs.getInt(_kPhoneLastHw) ?? -1;
      _dailyGoal = prefs.getInt(_kDailyGoal) ?? 6000;
      _heightCm = prefs.getDouble(_kHeightCm) ?? 165.0;
      _weightKg = prefs.getDouble(_kWeightKg) ?? 60.0;

      final lastIso = prefs.getString(_kLastStepAt);
      if (lastIso != null) {
        _lastStepAt = DateTime.tryParse(lastIso);
      }

      final rawBuckets = prefs.getString(_kHourlyBuckets);
      if (rawBuckets != null && rawBuckets.isNotEmpty) {
        final decoded = jsonDecode(rawBuckets);
        if (decoded is List && decoded.length == 24) {
          _hourlyBuckets = decoded.map((e) => (e as num?)?.toInt() ?? 0).toList();
        }
      }

      final rawHist = prefs.getString(_kHistory7d);
      if (rawHist != null && rawHist.isNotEmpty) {
        final decoded = jsonDecode(rawHist);
        if (decoded is List) {
          _history7Days
            ..clear()
            ..addAll(
              decoded
                  .whereType<Map>()
                  .map((m) => DailyStepRecord.fromJson(Map<String, dynamic>.from(m))),
            );
        }
      }
      notifyListeners();
    } catch (e) {
      debugPrint('[UnifiedStepTracker] Load prefs error: $e');
    }
  }

  Future<void> _persistState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kDayKey, _dayKey);
      await prefs.setInt(_kWatchDaily, _watchDailySteps);
      await prefs.setInt(_kPhoneDaily, _phoneDailySteps);
      await prefs.setInt(_kPhoneLastHw, _phoneLastRawHardware);
      await prefs.setInt(_kDailyGoal, _dailyGoal);
      await prefs.setDouble(_kHeightCm, _heightCm);
      await prefs.setDouble(_kWeightKg, _weightKg);
      if (_lastStepAt != null) {
        await prefs.setString(_kLastStepAt, _lastStepAt!.toIso8601String());
      }
      await prefs.setString(_kHourlyBuckets, jsonEncode(_hourlyBuckets));
      await prefs.setString(
        _kHistory7d,
        jsonEncode(_history7Days.map((e) => e.toJson()).toList()),
      );
    } catch (_) {}
  }

  void _ensureDayRollover(DateTime now) {
    final todayKey = _formatDayKey(now);
    if (_dayKey == todayKey) return;

    final prevTotal = steps;
    if (_dayKey.isNotEmpty && (prevTotal > 0 || _history7Days.isEmpty)) {
      _history7Days.removeWhere((r) => r.date == _dayKey);
      _history7Days.insert(
        0,
        DailyStepRecord(
          date: _dayKey,
          watchSteps: _watchDailySteps,
          phoneSteps: _phoneDailySteps,
          totalSteps: prevTotal,
          goal: _dailyGoal,
          distanceKm: distanceKm,
          calories: caloriesBurned,
        ),
      );
      if (_history7Days.length > 7) {
        _history7Days.removeRange(7, _history7Days.length);
      }
    }

    _dayKey = todayKey;
    _watchDailySteps = 0;
    _phoneDailySteps = 0;
    _hourlyBuckets = List<int>.filled(24, 0);
    _recentStepTimestamps.clear();
    _burstAccumulatedSteps = 0;
    _burstWindowStart = null;
    _persistState();
    notifyListeners();
  }

  void _recordHourAndBurstDelta(int delta, DateTime now) {
    if (delta <= 0) return;
    final h = now.hour.clamp(0, 23);
    _hourlyBuckets[h] = _hourlyBuckets[h] + delta;
    _lastStepAt = now;

    // Ghi nhận tối đa 15 timestamp gần nhất để tính cadence nếu là bước chân rời rạc
    final capped = delta.clamp(1, 15);
    for (int i = 0; i < capped; i++) {
      _recentStepTimestamps.add(now);
    }

    if (_burstWindowStart == null || now.difference(_burstWindowStart!).inMinutes >= 5) {
      _burstWindowStart = now;
      _burstAccumulatedSteps = delta;
    } else {
      _burstAccumulatedSteps += delta;
    }

    if (_burstAccumulatedSteps >= 200) {
      final triggeredBurst = _burstAccumulatedSteps;
      _burstAccumulatedSteps = 0;
      _lastBurstCheckpoint = steps;
      _burstWindowStart = now;
      onStepBurstDetected?.call(steps, triggeredBurst);
      for (final listener in List.of(_burstListeners)) {
        listener(steps, triggeredBurst);
      }
    }
  }

  /// Tiếp nhận giá trị `TYPE_STEP_COUNTER` (tổng tích lũy từ lần reboot) từ cảm biến điện thoại
  void ingestPhoneHardwareSteps(int rawHardwareSteps, {DateTime? now}) {
    final ts = now ?? DateTime.now();
    _ensureDayRollover(ts);

    int delta = 0;
    if (_phoneLastRawHardware < 0) {
      // Lần đầu tiên ghi nhận baseline trong phiên cài đặt mới
      _phoneLastRawHardware = rawHardwareSteps;
    } else if (rawHardwareSteps < _phoneLastRawHardware) {
      // Điện thoại vừa khởi động lại giữa ngày -> bộ đếm phần cứng reset về 0
      delta = rawHardwareSteps;
      _phoneLastRawHardware = rawHardwareSteps;
    } else {
      delta = rawHardwareSteps - _phoneLastRawHardware;
      _phoneLastRawHardware = rawHardwareSteps;
    }

    if (delta > 0) {
      final prevUnified = steps;
      _phoneDailySteps += delta;
      final newUnified = steps;
      // Chỉ cộng vào hourly bucket nếu nguồn phone đang dẫn đầu (tránh double-count khi Watch cũng gửi)
      if (newUnified > prevUnified) {
        _recordHourAndBurstDelta(newUnified - prevUnified, ts);
      }
      _scheduleCloudSync();
    }

    _persistState();
    notifyListeners();
  }

  /// Cập nhật sinh tồn & bước chân thật từ Samsung Galaxy Watch 5 (BLE / Cloud)
  void updateFromWatch({
    int? steps,
    int? heartRate,
    int? spO2,
    int? battery,
    bool? isOffWrist,
    DateTime? now,
  }) {
    final ts = now ?? DateTime.now();
    _ensureDayRollover(ts);

    bool changed = false;

    if (steps != null && steps >= 0) {
      final prevUnified = this.steps;
      if (steps > _watchDailySteps) {
        _watchDailySteps = steps;
        changed = true;
      }
      final newUnified = this.steps;
      if (newUnified > prevUnified) {
        _recordHourAndBurstDelta(newUnified - prevUnified, ts);
        _scheduleCloudSync();
      }
    }

    if (heartRate != null && heartRate > 0 && heartRate != _heartRate) {
      _heartRate = heartRate;
      changed = true;
    }
    if (spO2 != null && spO2 > 0 && spO2 != _spO2) {
      _spO2 = spO2;
      changed = true;
    }
    if (battery != null && battery >= 0 && battery != _battery) {
      _battery = battery;
      changed = true;
    }
    if (isOffWrist != null && isOffWrist != _isOffWrist) {
      _isOffWrist = isOffWrist;
      changed = true;
    }

    if (changed) {
      _persistState();
      notifyListeners();
    }
  }

  /// Ghi nhận nhịp bước tức thì từ `TYPE_STEP_DETECTOR` (KHÔNG cộng vào tổng STEP_COUNTER)
  void recordWatchCadenceStep({DateTime? now}) {
    final ts = now ?? DateTime.now();
    _ensureDayRollover(ts);
    _lastStepAt = ts;
    _recentStepTimestamps.add(ts);
    notifyListeners();
  }

  Future<void> setDailyGoal(
    int goal, {
    bool syncToWatch = true,
    String? userId,
  }) async {
    final cleanGoal = goal.clamp(500, 100000);
    if (_dailyGoal == cleanGoal && !syncToWatch) return;
    _dailyGoal = cleanGoal;
    await _persistState();
    notifyListeners();

    if (syncToWatch) {
      onDailyGoalChangedSync?.call(cleanGoal);
    }

    final uId = userId ?? _activeUserId;
    if (uId != null && uId.isNotEmpty) {
      unawaited(syncDailyStepsToCloud(uId));
    }
  }

  void _scheduleCloudSync() {
    if (_activeUserId == null || _activeUserId!.isEmpty) return;
    _cloudSyncDebounce?.cancel();
    _cloudSyncDebounce = Timer(const Duration(seconds: 5), () {
      if (_activeUserId != null && _activeUserId!.isNotEmpty) {
        unawaited(syncDailyStepsToCloud(_activeUserId!));
      }
    });
  }

  Map<String, String> get _stepApiHeaders {
    final token = ApiService.currentAuthToken;
    return {
      'Content-Type': 'application/json',
      'x-api-key': 'android-app-key-abc',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  Future<void> syncDailyStepsToCloud(String userId) async {
    if (userId.isEmpty) return;
    _activeUserId = userId;
    try {
      final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$userId/daily-steps');
      await http
          .put(
            uri,
            headers: _stepApiHeaders,
            body: jsonEncode({
              'dayKey': _dayKey,
              'steps': steps,
              'watchSteps': _watchDailySteps,
              'phoneSteps': _phoneDailySteps,
              'dailyStepGoal': _dailyGoal,
              'source': _watchDailySteps >= _phoneDailySteps && _watchDailySteps > 0
                  ? 'WATCH5'
                  : 'PHONE',
              'distanceKm': double.parse(distanceKm.toStringAsFixed(2)),
              'calories': caloriesBurned,
              'hourlyBuckets': _hourlyBuckets,
            }),
          )
          .timeout(const Duration(seconds: 4));
    } catch (_) {}
  }

  Future<void> fetchDailyStepsFromCloud(String userId) async {
    if (userId.isEmpty) return;
    _activeUserId = userId;
    try {
      final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$userId/daily-steps');
      final res = await http.get(uri, headers: _stepApiHeaders).timeout(const Duration(seconds: 4));
      if (res.statusCode == 200) {
        final json = jsonDecode(res.body) as Map<String, dynamic>;
        final data = (json['data'] as Map?)?.cast<String, dynamic>() ?? json;
        final goalVal = (data['dailyStepGoal'] as num?)?.toInt();
        if (goalVal != null && goalVal >= 500) {
          _dailyGoal = goalVal;
        }
        final rawList = data['history'] as List? ?? [];
        final parsed = rawList
            .whereType<Map>()
            .map((e) => DailyStepRecord.fromJson(Map<String, dynamic>.from(e)))
            .toList();

        final todayRec = parsed.where((r) => r.date == _dayKey).toList();
        if (todayRec.isNotEmpty) {
          if (todayRec.first.watchSteps > _watchDailySteps) {
            _watchDailySteps = todayRec.first.watchSteps;
          }
          if (todayRec.first.phoneSteps > _phoneDailySteps) {
            _phoneDailySteps = todayRec.first.phoneSteps;
          }
        }
        final past7 = parsed.where((r) => r.date != _dayKey).take(7).toList();
        if (past7.isNotEmpty) {
          _history7Days
            ..clear()
            ..addAll(past7);
        }
        await _persistState();
        notifyListeners();
      }
    } catch (_) {}
  }

  @visibleForTesting
  void resetForTesting() {
    _stepCountSubscription?.cancel();
    _stepCountSubscription = null;
    _sedentaryTimer?.cancel();
    _cloudSyncDebounce?.cancel();
    _dayKey = _formatDayKey(DateTime.now());
    _watchDailySteps = 0;
    _phoneDailySteps = 0;
    _phoneLastRawHardware = -1;
    _dailyGoal = 6000;
    _hourlyBuckets = List<int>.filled(24, 0);
    _history7Days.clear();
    _recentStepTimestamps.clear();
    _heartRate = 0;
    _spO2 = 0;
    _battery = -1;
    _isOffWrist = false;
    _lastStepAt = null;
    _burstAccumulatedSteps = 0;
    _burstWindowStart = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _stepCountSubscription?.cancel();
    _sedentaryTimer?.cancel();
    _cloudSyncDebounce?.cancel();
    _watchAlertController.close();
    super.dispose();
  }
}
