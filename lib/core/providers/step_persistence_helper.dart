import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Nhóm 59 P2-7: Tách module quản lý lưu trữ nhẹ cho bộ đếm bước chân khỏi AppProvider.
class StepSnapshot {
  const StepSnapshot({
    required this.stepsToday,
    required this.caloriesBurnedToday,
    this.stepBaseline,
    required this.stepBaselineDayKey,
    this.lastRawStepCount,
  });

  final int stepsToday;
  final double caloriesBurnedToday;
  final int? stepBaseline;
  final String stepBaselineDayKey;
  final int? lastRawStepCount;
}

class StepPersistenceHelper {
  static const String storageKey = 'safesolo_steps_v1';

  static String dayKeyOf(DateTime dt) =>
      '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

  static double estimateCalories(int steps) => steps * 0.04;

  static Future<StepSnapshot?> loadToday(SharedPreferences prefs, {DateTime? now}) async {
    final raw = prefs.getString(storageKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      final savedDay = data['stepBaselineDayKey'] as String?;
      final today = dayKeyOf(now ?? DateTime.now());
      if (savedDay != today) return null;
      final steps = (data['stepsToday'] as num?)?.toInt() ?? 0;
      return StepSnapshot(
        stepsToday: steps,
        caloriesBurnedToday:
            (data['caloriesBurnedToday'] as num?)?.toDouble() ?? estimateCalories(steps),
        stepBaseline: (data['stepBaseline'] as num?)?.toInt(),
        stepBaselineDayKey: today,
        lastRawStepCount: (data['lastRawStepCount'] as num?)?.toInt(),
      );
    } catch (e) {
      debugPrint('[StepPersistenceHelper] load failed: $e');
      return null;
    }
  }

  static Future<void> save(StepSnapshot snapshot) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        storageKey,
        jsonEncode({
          'stepsToday': snapshot.stepsToday,
          'caloriesBurnedToday': snapshot.caloriesBurnedToday,
          'stepBaseline': snapshot.stepBaseline,
          'stepBaselineDayKey': snapshot.stepBaselineDayKey,
          'lastRawStepCount': snapshot.lastRawStepCount,
        }),
      );
    } catch (e) {
      debugPrint('[StepPersistenceHelper] save failed: $e');
    }
  }
}
