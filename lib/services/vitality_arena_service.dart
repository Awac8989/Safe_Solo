import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/constants.dart';
import 'chat_service.dart';
import 'pedometer_service.dart';
import 'watch_sync_manager.dart';

class VitalityScoreBreakdown {
  const VitalityScoreBreakdown({
    required this.totalScore,
    required this.gradeLabel,
    required this.movementPct,
    required this.safetyPct,
    required this.hydrationPct,
    required this.recoveryPct,
    required this.watchUsed,
  });

  final int totalScore;
  final String gradeLabel;
  final int movementPct;
  final int safetyPct;
  final int hydrationPct;
  final int recoveryPct;
  final bool watchUsed;
}

class CheckinDayCell {
  const CheckinDayCell({
    required this.dayKey,
    required this.shortLabel,
    required this.checkedIn,
    required this.isToday,
  });

  final String dayKey;
  final String shortLabel;
  final bool checkedIn;
  final bool isToday;
}

class WorkoutSessionModel {
  const WorkoutSessionModel({
    required this.id,
    required this.activityType,
    required this.startedAt,
    required this.endedAt,
    required this.durationSec,
    required this.steps,
    required this.distanceKm,
    required this.calories,
    required this.avgPaceMinPerKm,
    this.avgHeartRate = 0,
    this.areaLabel = '',
    this.safetyShieldUsed = true,
  });

  final String id;
  final String activityType; // RUN | WALK | CYCLE
  final DateTime startedAt;
  final DateTime endedAt;
  final int durationSec;
  final int steps;
  final double distanceKm;
  final int calories;
  final double avgPaceMinPerKm;
  final int avgHeartRate;
  final String areaLabel;
  final bool safetyShieldUsed;

  String get activityLabelVi {
    switch (activityType) {
      case 'WALK':
        return 'Đi bộ nhanh';
      case 'CYCLE':
        return 'Đạp xe';
      case 'RUN':
      default:
        return 'Chạy bộ';
    }
  }

  String get formattedDuration {
    final h = durationSec ~/ 3600;
    final m = (durationSec % 3600) ~/ 60;
    final s = durationSec % 60;
    if (h > 0) {
      return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  String get formattedPace {
    if (avgPaceMinPerKm <= 0) return '--:--';
    final wholeMin = avgPaceMinPerKm.floor();
    final sec = ((avgPaceMinPerKm - wholeMin) * 60).round().clamp(0, 59);
    return "$wholeMin'${sec.toString().padLeft(2, '0')}\"";
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'activityType': activityType,
        'startedAt': startedAt.toIso8601String(),
        'endedAt': endedAt.toIso8601String(),
        'durationSec': durationSec,
        'steps': steps,
        'distanceKm': distanceKm,
        'calories': calories,
        'avgPaceMinPerKm': avgPaceMinPerKm,
        'avgHeartRate': avgHeartRate,
        'areaLabel': areaLabel,
        'safetyShieldUsed': safetyShieldUsed,
      };

  factory WorkoutSessionModel.fromJson(Map<String, dynamic> json) {
    return WorkoutSessionModel(
      id: (json['id'] ?? json['_id'] ?? DateTime.now().millisecondsSinceEpoch).toString(),
      activityType: (json['activityType'] ?? 'RUN').toString().toUpperCase(),
      startedAt: DateTime.tryParse(json['startedAt']?.toString() ?? '') ?? DateTime.now(),
      endedAt: DateTime.tryParse(json['endedAt']?.toString() ?? '') ?? DateTime.now(),
      durationSec: (json['durationSec'] as num?)?.toInt() ?? 60,
      steps: (json['steps'] as num?)?.toInt() ?? 0,
      distanceKm: (json['distanceKm'] as num?)?.toDouble() ?? 0.0,
      calories: (json['calories'] as num?)?.toInt() ?? 0,
      avgPaceMinPerKm: (json['avgPaceMinPerKm'] as num?)?.toDouble() ?? 0.0,
      avgHeartRate: (json['avgHeartRate'] as num?)?.toInt() ?? 0,
      areaLabel: (json['areaLabel'] ?? '').toString(),
      safetyShieldUsed: json['safetyShieldUsed'] != false,
    );
  }
}

class RunLeaderboardEntry {
  const RunLeaderboardEntry({
    required this.userId,
    required this.fullName,
    required this.rank,
    required this.weeklySteps,
    required this.weeklyDistanceKm,
    required this.workoutsCount,
    required this.dailyStepGoal,
    required this.score,
    this.isMe = false,
    this.cheered = false,
  });

  final String userId;
  final String fullName;
  final int rank;
  final int weeklySteps;
  final double weeklyDistanceKm;
  final int workoutsCount;
  final int dailyStepGoal;
  final double score;
  final bool isMe;
  final bool cheered;

  RunLeaderboardEntry copyWith({bool? cheered, int? rank, int? weeklySteps, double? weeklyDistanceKm, double? score}) {
    return RunLeaderboardEntry(
      userId: userId,
      fullName: fullName,
      rank: rank ?? this.rank,
      weeklySteps: weeklySteps ?? this.weeklySteps,
      weeklyDistanceKm: weeklyDistanceKm ?? this.weeklyDistanceKm,
      workoutsCount: workoutsCount,
      dailyStepGoal: dailyStepGoal,
      score: score ?? this.score,
      isMe: isMe,
      cheered: cheered ?? this.cheered,
    );
  }

  factory RunLeaderboardEntry.fromJson(Map<String, dynamic> json) {
    return RunLeaderboardEntry(
      userId: (json['userId'] ?? '').toString(),
      fullName: (json['fullName'] ?? 'Thành viên SafeSolo').toString(),
      rank: (json['rank'] as num?)?.toInt() ?? 1,
      weeklySteps: (json['weeklySteps'] as num?)?.toInt() ?? 0,
      weeklyDistanceKm: (json['weeklyDistanceKm'] as num?)?.toDouble() ?? 0.0,
      workoutsCount: (json['workoutsCount'] as num?)?.toInt() ?? 0,
      dailyStepGoal: (json['dailyStepGoal'] as num?)?.toInt() ?? 6000,
      score: (json['score'] as num?)?.toDouble() ?? 0.0,
      isMe: json['isMe'] == true,
    );
  }
}

class RunChallengeModel {
  const RunChallengeModel({
    required this.id,
    required this.title,
    required this.mode,
    required this.scope,
    required this.targetValue,
    required this.unit,
    required this.daysRemaining,
    required this.participantCount,
    required this.isJoined,
    required this.myProgress,
    required this.teamTotal,
    this.creatorName = 'Bạn',
    this.description = '',
  });

  final String id;
  final String title;
  final String mode; // STEPS_RACE | DISTANCE_RACE | COOP_TEAM_GOAL
  final String scope; // FRIENDS | FAMILY | COMMUNITY
  final double targetValue;
  final String unit; // STEPS | KM
  final int daysRemaining;
  final int participantCount;
  final bool isJoined;
  final double myProgress;
  final double teamTotal;
  final String creatorName;
  final String description;

  String get modeLabelVi {
    switch (mode) {
      case 'DISTANCE_RACE':
        return 'Đua quãng đường';
      case 'COOP_TEAM_GOAL':
        return 'Hợp lực gia đình';
      case 'STEPS_RACE':
      default:
        return 'Đua bước chân';
    }
  }

  double get displayProgress => mode == 'COOP_TEAM_GOAL' ? teamTotal : myProgress;
  double get progressRatio => targetValue > 0 ? (displayProgress / targetValue).clamp(0.0, 1.0) : 0.0;

  RunChallengeModel copyWith({
    bool? isJoined,
    int? participantCount,
    double? myProgress,
    double? teamTotal,
  }) {
    return RunChallengeModel(
      id: id,
      title: title,
      mode: mode,
      scope: scope,
      targetValue: targetValue,
      unit: unit,
      daysRemaining: daysRemaining,
      participantCount: participantCount ?? this.participantCount,
      isJoined: isJoined ?? this.isJoined,
      myProgress: myProgress ?? this.myProgress,
      teamTotal: teamTotal ?? this.teamTotal,
      creatorName: creatorName,
      description: description,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'mode': mode,
        'scope': scope,
        'targetValue': targetValue,
        'unit': unit,
        'daysRemaining': daysRemaining,
        'participantCount': participantCount,
        'isJoined': isJoined,
        'myProgress': myProgress,
        'teamTotal': teamTotal,
        'creatorName': creatorName,
        'description': description,
      };

  factory RunChallengeModel.fromJson(Map<String, dynamic> json) {
    return RunChallengeModel(
      id: (json['id'] ?? json['_id'] ?? '').toString(),
      title: (json['title'] ?? 'Thử thách SafeRun').toString(),
      mode: (json['mode'] ?? 'STEPS_RACE').toString().toUpperCase(),
      scope: (json['scope'] ?? 'FRIENDS').toString().toUpperCase(),
      targetValue: (json['targetValue'] as num?)?.toDouble() ?? 10000,
      unit: (json['unit'] ?? 'STEPS').toString().toUpperCase(),
      daysRemaining: (json['daysRemaining'] as num?)?.toInt() ?? 7,
      participantCount: (json['participantCount'] as num?)?.toInt() ?? 1,
      isJoined: json['isJoined'] == true,
      myProgress: (json['myProgress'] as num?)?.toDouble() ?? 0.0,
      teamTotal: (json['teamTotal'] as num?)?.toDouble() ?? 0.0,
      creatorName: (json['creatorName'] ?? 'Bạn').toString(),
      description: (json['description'] ?? '').toString(),
    );
  }
}

/// Nhóm 51: Offline-first + Cloud-synced Health Vitality, Hydration, Sleep,
/// Smart Check-in Heatmap & Running Arena Service.
class VitalityArenaService extends ChangeNotifier {
  VitalityArenaService._();
  static final VitalityArenaService instance = VitalityArenaService._();

  final http.Client _client = http.Client();

  bool _initialized = false;
  bool _isLoading = false;
  int _waterMl = 0;
  int _waterGoalMl = 2000;
  String? _sleepQuality; // GREAT | OK | TIRED
  double _sleepHoursEstimate = 0;
  int _lastMoodEnergy = 4;
  String _selectedLeaderboardScope = 'FRIENDS';
  String _selectedLeaderboardMetric = 'STEPS';
  final Set<String> _checkedInDayKeys = {};
  List<WorkoutSessionModel> _recentWorkouts = [];
  List<RunChallengeModel> _challenges = [];
  List<RunLeaderboardEntry> _leaderboard = [];

  bool get isLoading => _isLoading;
  int get waterMl => _waterMl;
  int get waterGoalMl => _waterGoalMl;
  int get waterCups => (_waterMl / 250).round();
  double get waterProgress => _waterGoalMl > 0 ? (_waterMl / _waterGoalMl).clamp(0.0, 1.0) : 0.0;
  String? get sleepQuality => _sleepQuality;
  double get sleepHoursEstimate => _sleepHoursEstimate;
  int get lastMoodEnergy => _lastMoodEnergy;
  String get selectedLeaderboardScope => _selectedLeaderboardScope;
  String get selectedLeaderboardMetric => _selectedLeaderboardMetric;
  List<WorkoutSessionModel> get recentWorkouts => List.unmodifiable(_recentWorkouts);
  List<RunChallengeModel> get challenges => List.unmodifiable(_challenges);
  List<RunLeaderboardEntry> get leaderboard => List.unmodifiable(_leaderboard);

  static String todayKey([DateTime? now]) {
    final d = (now ?? DateTime.now()).toLocal();
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  static String _shortWeekdayVi(DateTime d) {
    switch (d.weekday) {
      case DateTime.monday:
        return 'T2';
      case DateTime.tuesday:
        return 'T3';
      case DateTime.wednesday:
        return 'T4';
      case DateTime.thursday:
        return 'T5';
      case DateTime.friday:
        return 'T6';
      case DateTime.saturday:
        return 'T7';
      case DateTime.sunday:
      default:
        return 'CN';
    }
  }

  List<CheckinDayCell> buildCheckinHeatmap7d({bool checkedInTodayOverride = false}) {
    final now = DateTime.now().toLocal();
    final today = todayKey(now);
    final cells = <CheckinDayCell>[];
    for (int i = 6; i >= 0; i--) {
      final day = now.subtract(Duration(days: i));
      final dk = todayKey(day);
      final isToday = dk == today;
      final done = _checkedInDayKeys.contains(dk) || (isToday && checkedInTodayOverride);
      cells.add(CheckinDayCell(
        dayKey: dk,
        shortLabel: _shortWeekdayVi(day),
        checkedIn: done,
        isToday: isToday,
      ));
    }
    return cells;
  }

  VitalityScoreBreakdown computeVitalityBreakdown({
    required int steps,
    required int stepGoal,
    required bool checkedInToday,
    required int streakDays,
    required double medAdherenceRatio,
    required bool nightShieldActive,
    required bool watchConnected,
    required int heartRate,
    required int spO2,
  }) {
    final safeGoal = math.max(1000, stepGoal);
    final safeWaterGoal = math.max(500, _waterGoalMl);
    final movementRatio = (steps / safeGoal).clamp(0.0, 1.0);
    final hydrationRatio = (_waterMl / safeWaterGoal).clamp(0.0, 1.0);

    final checkinBase = checkedInToday ? 0.72 : 0.25;
    final streakBonus = (streakDays / 14.0).clamp(0.0, 1.0) * 0.13;
    final medBonus = medAdherenceRatio.clamp(0.0, 1.0) * 0.15;
    final safetyRatio = (checkinBase + streakBonus + medBonus).clamp(0.0, 1.0);

    double sleepRatio = nightShieldActive ? 0.75 : 0.55;
    if (_sleepQuality == 'GREAT') {
      sleepRatio = 1.0;
    } else if (_sleepQuality == 'OK') {
      sleepRatio = 0.78;
    } else if (_sleepQuality == 'TIRED') {
      sleepRatio = 0.45;
    }

    double recoveryRatio = sleepRatio;
    final watchUsed = watchConnected && heartRate > 0;
    if (watchUsed) {
      final hrScore = (heartRate >= 52 && heartRate <= 98)
          ? 1.0
          : (heartRate >= 45 && heartRate <= 115 ? 0.7 : 0.4);
      final spo2Score = spO2 == 0
          ? hrScore
          : (spO2 >= 95 ? 1.0 : (spO2 >= 92 ? 0.7 : 0.35));
      recoveryRatio = (sleepRatio * 0.5 + hrScore * 0.25 + spo2Score * 0.25).clamp(0.0, 1.0);
    }

    final wMove = watchUsed ? 35 : 40;
    final wSafe = watchUsed ? 25 : 30;
    const wHyd = 15;
    final wRec = watchUsed ? 25 : 15;

    final total = ((movementRatio * wMove).round() +
            (safetyRatio * wSafe).round() +
            (hydrationRatio * wHyd).round() +
            (recoveryRatio * wRec).round())
        .clamp(0, 100);

    String grade = 'Cần vận động thêm';
    if (total >= 85) {
      grade = 'Xuất sắc';
    } else if (total >= 68) {
      grade = 'Khỏe mạnh';
    } else if (total >= 48) {
      grade = 'Ổn định';
    }

    return VitalityScoreBreakdown(
      totalScore: total,
      gradeLabel: grade,
      movementPct: (movementRatio * 100).round(),
      safetyPct: (safetyRatio * 100).round(),
      hydrationPct: (hydrationRatio * 100).round(),
      recoveryPct: (recoveryRatio * 100).round(),
      watchUsed: watchUsed,
    );
  }

  Map<String, String> _headers({String? token, String? userId}) {
    final effToken = (token != null && token.isNotEmpty) ? token : ChatService.instance.token;
    final effUserId = (userId != null && userId.isNotEmpty) ? userId : ChatService.instance.userId;
    return {
      'Content-Type': 'application/json',
      'x-api-key': 'android-app-key-abc',
      if (effToken != null && effToken.isNotEmpty) 'Authorization': 'Bearer $effToken',
      if (effUserId != null && effUserId.isNotEmpty) 'x-user-id': effUserId,
    };
  }

  Future<void> init({String? userId, String? token}) async {
    if (_initialized) return;
    _initialized = true;
    await _loadLocalState();
    if (!WatchSyncManager.kIsTesting) {
      unawaited(refreshAll(token: token, userId: userId));
    }
  }

  Future<void> _loadLocalState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final dk = todayKey();
      final savedDay = prefs.getString('vitality_day_key');
      _waterGoalMl = prefs.getInt('vitality_water_goal_ml') ?? 2000;
      if (savedDay == dk) {
        _waterMl = prefs.getInt('vitality_water_ml') ?? 0;
        _sleepQuality = prefs.getString('vitality_sleep_quality');
        _sleepHoursEstimate = prefs.getDouble('vitality_sleep_hours') ?? 0;
      } else {
        _waterMl = 0;
        _sleepQuality = null;
        _sleepHoursEstimate = 0;
      }
      final daysList = prefs.getStringList('vitality_checkin_days') ?? const [];
      _checkedInDayKeys
        ..clear()
        ..addAll(daysList);

      final rawWorkouts = prefs.getString('vitality_recent_workouts');
      if (rawWorkouts != null && rawWorkouts.isNotEmpty) {
        final decoded = jsonDecode(rawWorkouts);
        if (decoded is List) {
          _recentWorkouts = decoded
              .whereType<Map>()
              .map((m) => WorkoutSessionModel.fromJson(Map<String, dynamic>.from(m)))
              .toList();
        }
      }

      final rawChallenges = prefs.getString('vitality_local_challenges');
      if (rawChallenges != null && rawChallenges.isNotEmpty) {
        final decoded = jsonDecode(rawChallenges);
        if (decoded is List) {
          _challenges = decoded
              .whereType<Map>()
              .map((m) => RunChallengeModel.fromJson(Map<String, dynamic>.from(m)))
              .toList();
        }
      }
      notifyListeners();
    } catch (_) {
      // Safe fallback in test environments without prefs
    }
  }

  Future<void> _persistLocalState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('vitality_day_key', todayKey());
      await prefs.setInt('vitality_water_ml', _waterMl);
      await prefs.setInt('vitality_water_goal_ml', _waterGoalMl);
      if (_sleepQuality != null) {
        await prefs.setString('vitality_sleep_quality', _sleepQuality!);
      }
      await prefs.setDouble('vitality_sleep_hours', _sleepHoursEstimate);
      await prefs.setStringList('vitality_checkin_days', _checkedInDayKeys.toList());
      await prefs.setString(
        'vitality_recent_workouts',
        jsonEncode(_recentWorkouts.take(15).map((w) => w.toJson()).toList()),
      );
      await prefs.setString(
        'vitality_local_challenges',
        jsonEncode(_challenges.take(15).map((c) => c.toJson()).toList()),
      );
    } catch (_) {}
  }

  Future<void> refreshAll({String? token, String? userId}) async {
    if (WatchSyncManager.kIsTesting) return;
    _isLoading = true;
    notifyListeners();
    try {
      final headers = _headers(token: token, userId: userId);
      final dashUri = Uri.parse('${AppConstants.backendBaseUrl}/vitality/dashboard');
      final lbUri = Uri.parse('${AppConstants.backendBaseUrl}/vitality/leaderboard').replace(
        queryParameters: {
          'scope': _selectedLeaderboardScope,
          'metric': _selectedLeaderboardMetric,
        },
      );
      final chUri = Uri.parse('${AppConstants.backendBaseUrl}/vitality/challenges');

      final results = await Future.wait([
        _client.get(dashUri, headers: headers).timeout(const Duration(seconds: 6)),
        _client.get(lbUri, headers: headers).timeout(const Duration(seconds: 6)),
        _client.get(chUri, headers: headers).timeout(const Duration(seconds: 6)),
      ]);

      if (results[0].statusCode >= 200 && results[0].statusCode < 300) {
        final decoded = jsonDecode(results[0].body) as Map<String, dynamic>;
        final data = Map<String, dynamic>.from(decoded['data'] as Map? ?? const {});
        final hyd = Map<String, dynamic>.from(data['hydration'] as Map? ?? const {});
        if (hyd.isNotEmpty) {
          _waterMl = math.max(_waterMl, (hyd['waterMl'] as num?)?.toInt() ?? 0);
          _waterGoalMl = (hyd['goalMl'] as num?)?.toInt() ?? _waterGoalMl;
        }
        final sleep = Map<String, dynamic>.from(data['sleep'] as Map? ?? const {});
        if (sleep['todayQuality'] != null) {
          _sleepQuality = sleep['todayQuality'].toString();
          _sleepHoursEstimate = (sleep['hoursEstimate'] as num?)?.toDouble() ?? _sleepHoursEstimate;
        }
        final checkin = Map<String, dynamic>.from(data['checkin'] as Map? ?? const {});
        final heatmap = checkin['heatmap7d'] as List<dynamic>? ?? const [];
        for (final cell in heatmap.whereType<Map>()) {
          if (cell['checkedIn'] == true && cell['dayKey'] != null) {
            _checkedInDayKeys.add(cell['dayKey'].toString());
          }
        }
        final workouts = (data['workouts'] as Map?)?['recent'] as List<dynamic>? ?? const [];
        if (workouts.isNotEmpty) {
          _recentWorkouts = workouts
              .whereType<Map>()
              .map((w) => WorkoutSessionModel.fromJson(Map<String, dynamic>.from(w)))
              .toList();
        }
      }

      if (results[1].statusCode >= 200 && results[1].statusCode < 300) {
        final decoded = jsonDecode(results[1].body) as Map<String, dynamic>;
        final data = Map<String, dynamic>.from(decoded['data'] as Map? ?? const {});
        final entries = data['entries'] as List<dynamic>? ?? const [];
        _leaderboard = entries
            .whereType<Map>()
            .map((e) => RunLeaderboardEntry.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      }

      if (results[2].statusCode >= 200 && results[2].statusCode < 300) {
        final decoded = jsonDecode(results[2].body) as Map<String, dynamic>;
        final data = Map<String, dynamic>.from(decoded['data'] as Map? ?? const {});
        final list = data['challenges'] as List<dynamic>? ?? const [];
        _challenges = list
            .whereType<Map>()
            .map((c) => RunChallengeModel.fromJson(Map<String, dynamic>.from(c)))
            .toList();
      }

      await _persistLocalState();
    } catch (_) {
      // Offline-first: gracefully keep local data when server unreachable
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> addWater(int deltaMl, {String? token, String? userId}) async {
    _waterMl = (_waterMl + deltaMl).clamp(0, 10000);
    notifyListeners();
    await _persistLocalState();
    if (!WatchSyncManager.kIsTesting) {
      unawaited(_syncHydrationCloud(token: token, userId: userId));
    }
  }

  Future<void> setWaterGoal(int goalMl, {String? token, String? userId}) async {
    _waterGoalMl = goalMl.clamp(500, 6000);
    notifyListeners();
    await _persistLocalState();
    if (!WatchSyncManager.kIsTesting) {
      unawaited(_syncHydrationCloud(token: token, userId: userId));
    }
  }

  Future<void> _syncHydrationCloud({String? token, String? userId}) async {
    try {
      await _client
          .put(
            Uri.parse('${AppConstants.backendBaseUrl}/vitality/hydration'),
            headers: _headers(token: token, userId: userId),
            body: jsonEncode({
              'waterMl': _waterMl,
              'dailyWaterGoalMl': _waterGoalMl,
              'dayKey': todayKey(),
            }),
          )
          .timeout(const Duration(seconds: 6));
    } catch (_) {}
  }

  Future<void> setSleepQuality(String quality, {double? hours, String? token, String? userId}) async {
    _sleepQuality = quality.toUpperCase();
    if (hours != null) _sleepHoursEstimate = hours;
    notifyListeners();
    await _persistLocalState();
    if (!WatchSyncManager.kIsTesting) {
      try {
        await _client
            .put(
              Uri.parse('${AppConstants.backendBaseUrl}/vitality/sleep-log'),
              headers: _headers(token: token, userId: userId),
              body: jsonEncode({
                'quality': _sleepQuality,
                'hoursEstimate': _sleepHoursEstimate,
                'dayKey': todayKey(),
              }),
            )
            .timeout(const Duration(seconds: 6));
      } catch (_) {}
    }
  }

  void setMoodEnergy(int energy) {
    _lastMoodEnergy = energy.clamp(1, 5);
    notifyListeners();
  }

  Future<void> recordCheckinToday({int energyLevel = 4}) async {
    _lastMoodEnergy = energyLevel.clamp(1, 5);
    _checkedInDayKeys.add(todayKey());
    notifyListeners();
    await _persistLocalState();
  }

  Future<void> setLeaderboardFilter({
    String? scope,
    String? metric,
    String? token,
    String? userId,
  }) async {
    if (scope != null) _selectedLeaderboardScope = scope;
    if (metric != null) _selectedLeaderboardMetric = metric;
    notifyListeners();
    if (!WatchSyncManager.kIsTesting) {
      await refreshAll(token: token, userId: userId);
    }
  }

  Future<void> saveWorkoutSession(
    WorkoutSessionModel session, {
    String? token,
    String? userId,
  }) async {
    _recentWorkouts = [session, ..._recentWorkouts].take(20).toList();

    // Update local joined challenges immediately (offline-first UX)
    _challenges = _challenges.map((c) {
      if (!c.isJoined) return c;
      final delta = c.unit == 'KM' ? session.distanceKm : session.steps.toDouble();
      return c.copyWith(
        myProgress: double.parse((c.myProgress + delta).toStringAsFixed(2)),
        teamTotal: double.parse((c.teamTotal + delta).toStringAsFixed(2)),
      );
    }).toList();

    notifyListeners();
    await _persistLocalState();

    if (!WatchSyncManager.kIsTesting) {
      try {
        await _client
            .post(
              Uri.parse('${AppConstants.backendBaseUrl}/vitality/workouts'),
              headers: _headers(token: token, userId: userId),
              body: jsonEncode(session.toJson()),
            )
            .timeout(const Duration(seconds: 6));
      } catch (_) {}
    }
  }

  Future<RunChallengeModel> createChallenge({
    required String title,
    required String mode,
    required String scope,
    required double targetValue,
    required String unit,
    required String creatorId,
    required String creatorName,
    String? token,
  }) async {
    final local = RunChallengeModel(
      id: 'local_ch_${DateTime.now().millisecondsSinceEpoch}',
      title: title.trim(),
      mode: mode,
      scope: scope,
      targetValue: targetValue,
      unit: unit,
      daysRemaining: 7,
      participantCount: 1,
      isJoined: true,
      myProgress: unit == 'STEPS' ? PedometerService.instance.steps.toDouble() : PedometerService.instance.distanceKm,
      teamTotal: unit == 'STEPS' ? PedometerService.instance.steps.toDouble() : PedometerService.instance.distanceKm,
      creatorName: creatorName,
    );

    if (!WatchSyncManager.kIsTesting) {
      try {
        final res = await _client
            .post(
              Uri.parse('${AppConstants.backendBaseUrl}/vitality/challenges'),
              headers: _headers(token: token, userId: creatorId),
              body: jsonEncode({
                'title': title.trim(),
                'mode': mode,
                'scope': scope,
                'targetValue': targetValue,
                'unit': unit,
                'durationDays': 7,
              }),
            )
            .timeout(const Duration(seconds: 6));
        if (res.statusCode >= 200 && res.statusCode < 300) {
          final decoded = jsonDecode(res.body) as Map<String, dynamic>;
          final chMap = Map<String, dynamic>.from(
            (decoded['data'] as Map?)?['challenge'] as Map? ?? const {},
          );
          if (chMap.isNotEmpty) {
            final remote = RunChallengeModel.fromJson(chMap);
            _challenges = [remote, ..._challenges];
            notifyListeners();
            await _persistLocalState();
            return remote;
          }
        }
      } catch (_) {}
    }

    _challenges = [local, ..._challenges];
    notifyListeners();
    await _persistLocalState();
    return local;
  }

  Future<void> joinChallenge(
    String challengeId, {
    required String userId,
    required String fullName,
    String? token,
  }) async {
    _challenges = _challenges.map((c) {
      if (c.id != challengeId || c.isJoined) return c;
      return c.copyWith(isJoined: true, participantCount: c.participantCount + 1);
    }).toList();
    notifyListeners();
    await _persistLocalState();

    if (!WatchSyncManager.kIsTesting && !challengeId.startsWith('local_')) {
      try {
        await _client
            .post(
              Uri.parse('${AppConstants.backendBaseUrl}/vitality/challenges/$challengeId/join'),
              headers: _headers(token: token, userId: userId),
            )
            .timeout(const Duration(seconds: 6));
      } catch (_) {}
    }
  }

  Future<void> cheerUser(
    String challengeId,
    String targetUserId, {
    String? token,
    String? userId,
  }) async {
    _leaderboard = _leaderboard.map((e) {
      if (e.userId == targetUserId) return e.copyWith(cheered: true);
      return e;
    }).toList();
    notifyListeners();

    if (!WatchSyncManager.kIsTesting) {
      try {
        await _client
            .post(
              Uri.parse('${AppConstants.backendBaseUrl}/vitality/challenges/$challengeId/cheer'),
              headers: _headers(token: token, userId: userId),
              body: jsonEncode({'targetUserId': targetUserId}),
            )
            .timeout(const Duration(seconds: 6));
      } catch (_) {}
    }
  }

  /// Seed test state cleanly for widget tests.
  void seedForTesting({
    int? waterMl,
    int? waterGoalMl,
    String? sleepQuality,
    List<RunLeaderboardEntry>? leaderboard,
    List<RunChallengeModel>? challenges,
    List<WorkoutSessionModel>? workouts,
  }) {
    if (waterMl != null) _waterMl = waterMl;
    if (waterGoalMl != null) _waterGoalMl = waterGoalMl;
    if (sleepQuality != null) _sleepQuality = sleepQuality;
    if (leaderboard != null) _leaderboard = List.from(leaderboard);
    if (challenges != null) _challenges = List.from(challenges);
    if (workouts != null) _recentWorkouts = List.from(workouts);
    notifyListeners();
  }

  void resetForTesting() {
    _initialized = false;
    _isLoading = false;
    _waterMl = 0;
    _waterGoalMl = 2000;
    _sleepQuality = null;
    _sleepHoursEstimate = 0;
    _lastMoodEnergy = 4;
    _selectedLeaderboardScope = 'FRIENDS';
    _selectedLeaderboardMetric = 'STEPS';
    _checkedInDayKeys.clear();
    _recentWorkouts = [];
    _challenges = [];
    _leaderboard = [];
    notifyListeners();
  }
}
