import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:safesolo/core/providers/app_provider.dart';
import 'package:safesolo/services/tflite_ai_engine.dart';
import 'package:safesolo/services/wear_os_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    WearOsService.instance.cancelEmergency();
    WearOsService.instance.resetVitals();
  });

  tearDown(() {
    WearOsService.instance.cancelEmergency();
    WearOsService.instance.resetVitals();
  });

  User buildUser({
    String checkinMode = 'INTERVAL',
    int timerIntervalMinutes = 720,
    List<String> checkinScheduleTimes = const ['21:00'],
    DateTime? lastCheckinTime,
    DateTime? nextDeadline,
  }) {
    final now = DateTime.now();
    return User(
      id: 'u_nhom71',
      name: 'Minh Quân',
      email: 'minhquandoan66@gmail.com',
      phoneNumber: '0900000001',
      timerIntervalMinutes: timerIntervalMinutes,
      currentStatus: 'SAFE',
      quietHoursStart: '23:00',
      quietHoursEnd: '06:30',
      falseAlertGraceMinutes: 3,
      checkinMode: checkinMode,
      checkinScheduleTimes: checkinScheduleTimes,
      lastCheckinTime: lastCheckinTime ?? now,
      nextDeadline: nextDeadline ?? now.add(Duration(minutes: timerIntervalMinutes)),
    );
  }

  group('Nhóm 71 — Fix chỉnh thời gian điểm danh bị kẹt 3h & đồng bộ SCHEDULED/INTERVAL', () {
    test('1. effectiveNextDeadline keeps user 6h/12h/24h/72h deadline even when AdaptiveRiskLevel is elevated (never locks at 3h)', () {
      final provider = AppProvider();
      final now = DateTime.now();
      final target24h = now.add(const Duration(hours: 24));

      provider.setUserForTest(
        buildUser(
          checkinMode: 'INTERVAL',
          timerIntervalMinutes: 24 * 60,
          lastCheckinTime: now,
          nextDeadline: target24h,
        ),
      );

      // Force elevated biometric risk (HR 138 -> threatScore 0.45 -> AdaptiveRiskLevel.elevated)
      // Previously this overwrote effectiveNextDeadline to lastCheckin + 180 min (3h)!
      WearOsService.instance.simulateAcuteCardiacRisk();
      WearOsService.instance.cancelEmergency();

      expect(provider.adaptiveDeadManState.level, AdaptiveRiskLevel.elevated);
      expect(
        provider.effectiveNextDeadline.difference(target24h).inSeconds.abs(),
        lessThanOrEqualTo(2),
        reason: 'elevated risk must NOT trap effectiveNextDeadline at 3h (180m)',
      );
    });

    test('2. effectiveNextDeadline keeps 72h deadline when Night Shield (relaxed) is active and relaxedMinutes never shrinks', () {
      final now = DateTime.now();
      final target72h = now.add(const Duration(hours: 72));
      final relaxed = TfLiteAiEngine.instance.evaluateDynamicRiskState(
        isNightShieldActive: true,
        isHomeWifiOrAnchor: true,
        currentHour: 23,
        heartRate: 68,
        batteryLevel: 90,
        bmaiScore: 0.1,
        hasRecentFallSignal: false,
        baseIntervalMinutes: 4320, // 72h
        lastCheckinTime: now,
      );
      expect(relaxed.level, AdaptiveRiskLevel.relaxed);
      expect(
        relaxed.recommendedIntervalMinutes,
        greaterThanOrEqualTo(4320),
        reason: 'relaxed mode must not shrink 72h down to 14h (840m)',
      );

      final provider = AppProvider();
      provider.setUserForTest(
        buildUser(
          checkinMode: 'INTERVAL',
          timerIntervalMinutes: 4320,
          lastCheckinTime: now,
          nextDeadline: target72h,
        ),
      );
      expect(
        provider.effectiveNextDeadline.difference(target72h).inSeconds.abs(),
        lessThanOrEqualTo(2),
      );
    });

    test('3. Demo Sandbox simulateAdaptiveThreatLevel still overrides effectiveNextDeadline for defense demos', () {
      final provider = AppProvider();
      final now = DateTime.now();
      provider.setUserForTest(
        buildUser(
          checkinMode: 'INTERVAL',
          timerIntervalMinutes: 24 * 60,
          lastCheckinTime: now,
          nextDeadline: now.add(const Duration(hours: 24)),
        ),
      );

      provider.simulateAdaptiveThreatLevel(AdaptiveRiskLevel.highThreat);
      final diffMin = provider.effectiveNextDeadline.difference(now).inMinutes;
      expect(diffMin, inInclusiveRange(28, 32));

      provider.simulateAdaptiveThreatLevel(null);
      final restoredHours = provider.effectiveNextDeadline.difference(now).inHours;
      expect(restoredHours, inInclusiveRange(23, 24));
    });

    test('4. setGraceHours switches checkinMode to INTERVAL and updates nextDeadline immediately (6h & 24h)', () async {
      final provider = AppProvider();
      provider.setUserForTest(
        buildUser(
          checkinMode: 'SCHEDULED',
          checkinScheduleTimes: const ['21:00'],
          timerIntervalMinutes: 4320,
        ),
      );

      await provider.setGraceHours(6);
      expect(provider.user?.checkinMode, 'INTERVAL');
      expect(provider.user?.timerIntervalMinutes, 360);
      final diff6h = provider.effectiveNextDeadline.difference(DateTime.now()).inMinutes;
      expect(diff6h, inInclusiveRange(358, 361));

      await provider.setGraceHours(24);
      expect(provider.user?.checkinMode, 'INTERVAL');
      expect(provider.user?.timerIntervalMinutes, 1440);
      final diff24h = provider.effectiveNextDeadline.difference(DateTime.now()).inMinutes;
      expect(diff24h, inInclusiveRange(1438, 1441));
    });

    test('5. computeLocalNextCheckinDeadline computes exact SCHEDULED & INTERVAL next deadlines', () {
      final now = DateTime(2026, 12, 9, 13, 15);

      final schedToday = AppProvider.computeLocalNextCheckinDeadline(
        checkinMode: 'SCHEDULED',
        timerIntervalMinutes: 720,
        checkinScheduleTimes: const ['08:00', '18:30'],
        now: now,
      );
      expect(schedToday, DateTime(2026, 12, 9, 18, 30));

      final schedTomorrow = AppProvider.computeLocalNextCheckinDeadline(
        checkinMode: 'SCHEDULED',
        timerIntervalMinutes: 720,
        checkinScheduleTimes: const ['08:00'],
        now: now,
      );
      expect(schedTomorrow, DateTime(2026, 12, 10, 8, 0));

      final interval6h = AppProvider.computeLocalNextCheckinDeadline(
        checkinMode: 'INTERVAL',
        timerIntervalMinutes: 360,
        checkinScheduleTimes: const ['21:00'],
        now: now,
      );
      expect(interval6h, DateTime(2026, 12, 9, 19, 15));
    });
  });
}
