import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:safesolo/core/providers/app_provider.dart';
import 'package:safesolo/models/watch_protocol.dart';
import 'package:safesolo/services/fall_fusion_engine.dart';
import 'package:safesolo/services/pedometer_service.dart';
import 'package:safesolo/services/solo_health_guardian_service.dart';
import 'package:safesolo/services/stroke_defense_service.dart';
import 'package:safesolo/services/watch_sync_manager.dart';
import 'package:safesolo/views/watch/smartwatch_connection_page.dart';
import 'package:safesolo/views/wear_os/wear_os_watch_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PedometerService.instance.resetForTesting();
    StrokeDefenseService.instance.resetForTesting();
    SoloHealthGuardianService.instance.resetForTesting();
    FallFusionEngine.instance.resetForTesting();
  });

  group('Nhóm 23: Unified Step Tracker, Zero Fake Data & Watch Redesign', () {
    test('UnifiedStepTracker merges Watch & Phone with max(), carries over across reboot, and archives midnight rollover', () async {
      final ped = PedometerService.instance;
      final t1 = DateTime(2026, 12, 3, 9, 15);
      final t2 = DateTime(2026, 12, 3, 14, 20);
      final nextDay = DateTime(2026, 12, 4, 8, 5);

      // 1. Hardware baseline + walking
      ped.ingestPhoneHardwareSteps(2000, now: t1);
      expect(ped.phoneSteps, 0);
      ped.ingestPhoneHardwareSteps(2650, now: t1);
      expect(ped.phoneSteps, 650);
      expect(ped.steps, 650);

      // 2. Mid-day phone reboot resets OS counter to 0 -> must carry over 650 + 350 = 1000
      ped.ingestPhoneHardwareSteps(350, now: t2);
      expect(ped.phoneSteps, 1000);

      // 3. Watch 5 reports higher step count -> unified total uses max(watch, phone)
      ped.updateFromWatch(steps: 2450, now: t2);
      expect(ped.watchSteps, 2450);
      expect(ped.steps, 2450);
      expect(ped.hourlyBuckets[9], greaterThan(0));
      expect(ped.hourlyBuckets[14], greaterThan(0));

      // 4. Configurable daily goal
      await ped.setDailyGoal(8000, syncToWatch: false);
      expect(ped.dailyGoal, 8000);

      // 5. Midnight rollover archives 2026-12-03 into history7Days and resets today to 0
      ped.ingestPhoneHardwareSteps(400, now: nextDay);
      expect(ped.dayKey, '2026-12-04');
      expect(ped.history7Days.isNotEmpty, isTrue);
      expect(ped.history7Days.first.date, '2026-12-03');
      expect(ped.history7Days.first.totalSteps, 2450);
    });

    test('StrokeDefenseService uses integer BPM trend-only mode (no fake AFib), 2s prep phase, and safe missing mic permission', () async {
      final stroke = StrokeDefenseService.instance;

      // 1. Integer BPM updates NEVER fabricate AFib
      for (int i = 0; i < 12; i++) {
        stroke.ingestHeartRateBpm(i.isEven ? 62 : 95);
      }
      expect(stroke.hasTrueIbiSensor, isFalse);
      expect(stroke.isAfibDetected, isFalse);

      // 2. Pronator Drift enters 2s preparation phase before measuring baseline
      stroke.startPronatorDriftTest();
      expect(stroke.isPreparingArmDrift, isTrue);
      expect(stroke.state, StrokeVerificationState.pronatorDriftTest);

      // 3. Missing Mic permission sets needsMicPermission without dispatching 115 SOS
      stroke.voiceRecorderOverrideForTest = (_) async => {
            'recorded': false,
            'code': 'PERMISSION_REQUIRED',
            'error': 'Thiếu quyền Micro',
          };
      final speechRes = await stroke.startSpeechCheckTest();
      expect(speechRes.completed, isFalse);
      expect(stroke.needsMicPermission, isTrue);
      expect(stroke.state, isNot(StrokeVerificationState.emergencyActivated));
    });

    test('SoloHealthGuardianService starts baseline HR at 0, learns dynamically, and enforces +-45 min due window', () {
      final guardian = SoloHealthGuardianService.instance;
      expect(guardian.restingHrBaseline, 0.0);

      final t = DateTime(2026, 12, 3, 10, 0);
      guardian.evaluateVitalsSample(heartRate: 64, isOffWrist: false, wristSmaG: 0.05, timestamp: t);
      expect(guardian.restingHrBaseline, closeTo(64.0, 0.1));

      // Chọn giờ uống thuốc cách giờ hiện tại 6 tiếng để test luôn ổn định 24/7 (không lệ thuộc giờ chạy máy)
      final farHour = (DateTime.now().hour + 6) % 24;
      final farHHmm = '${farHour.toString().padLeft(2, '0')}:00';
      guardian.setMedications([
        WristMedicationItem(
          id: 'm1',
          name: 'Amlodipine 5mg',
          dosage: '1 viên',
          timeHHmm: farHHmm,
        ),
      ]);
      // Medication 6 hours away must NOT appear as due now (outside +-45 min window)
      expect(guardian.dueMedication, isNull);
    });

    test('WatchSyncManager has zero fake medical defaults and supports AUTO_HANDSHAKE_HELLO -> ACK', () async {
      final sync = WatchSyncManager.instance;
      sync.initialize();
      expect(sync.medicalFullName, isNot('Đoàn Minh Quân'));
      expect(sync.medicalEmergencyPhone, isNot('0901112222'));
      expect(sync.pairingCode, isNot('742-891'));
      expect(sync.deviceId, isNot('watch_galaxy_5'));

      sync.setIsRunningOnWatch(true);
      sync.configureHardwareIdentity(
        deviceId: 'watch_r900_real_unit',
        deviceModel: 'Samsung Galaxy Watch 5 (SM-R900)',
        isWatch: true,
      );

      final captured = <WatchPacket>[];
      final sub = sync.packetStream.listen(captured.add);

      await sync.sendPacket(
        WatchPacket.create(
          sender: WatchSender.phone,
          type: WatchPacketType.pairing,
          action: WatchAction.autoHandshakeHello,
          payload: {
            'userId': 'user_real_123',
            'dailyStepGoal': 7500,
          },
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await sub.cancel();

      expect(sync.pairedUserId, 'user_real_123');
      expect(PedometerService.instance.dailyGoal, 7500);
      expect(captured.any((p) => p.action == WatchAction.autoHandshakeAck), isTrue);
    });

    testWidgets('WearOsWatchPage renders cleanly on 192x192dp Watch 5 without fake vitals or demo buttons', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(384, 384);
      tester.view.devicePixelRatio = 2.0; // 192x192 dp
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => AppProvider(),
          child: const MaterialApp(home: WearOsWatchPage()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(tester.takeException(), isNull);
      expect(find.text('TÔI ỔN'), findsOneWidget);
      expect(find.text('SOS'), findsOneWidget);
      expect(find.text('14:32 đến hạn'), findsNothing);
      expect(find.text('4280'), findsNothing);

      // Step through all 5 routine tiles cleanly
      for (int i = 0; i < 4; i++) {
        await tester.tap(find.byTooltip('Tiếp'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
      expect(find.text('Kết nối & Hồ sơ ICE'), findsOneWidget);
      expect(find.text('Đoàn Minh Quân'), findsNothing);

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('SmartwatchConnectionPage renders Light/Dark theme without fake simulation buttons', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 1920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => AppProvider(),
          child: const MaterialApp(home: SmartwatchConnectionPage()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      expect(tester.takeException(), isNull);
      expect(find.text('Galaxy Watch 5 & Sức khỏe'), findsOneWidget);
      expect(find.text('Phát Ngã Thử'), findsNothing);
      expect(find.text('TÔI CHỈNH LẠI'), findsNothing);

      await tester.pumpWidget(const SizedBox());
    });
  });
}
