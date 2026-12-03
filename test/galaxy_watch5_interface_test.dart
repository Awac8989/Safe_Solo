import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:safesolo/core/providers/app_provider.dart';
import 'package:safesolo/services/watch_sync_manager.dart';
import 'package:safesolo/services/wear_os_service.dart';
import 'package:safesolo/services/real_watch_task_engine.dart';
import 'package:safesolo/views/watch/smartwatch_connection_page.dart';
import 'package:safesolo/views/wear_os/wear_os_watch_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Samsung Galaxy Watch 5 - Real Hardware & Task Engine Tests', () {
    setUp(() {
      WatchSyncManager.instance.unpairDevice();
    });

    tearDown(() {
      WatchSyncManager.instance.stopPeriodicChecks();
      RealWatchTaskEngine.instance.stopEngine();
    });

    testWidgets('Native Wear OS Watch Face renders athletic clock and 1-touch checkin on 384x384 AMOLED',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(384, 384);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => AppProvider(),
          child: const MaterialApp(
            home: WearOsWatchPage(),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Redesigned Watch Face displays honest Dead-man status, 1-touch "TÔI ỔN" & "SOS", zero fake "14:32 đến hạn"
      expect(find.text('14:32 đến hạn'), findsNothing);
      expect(find.text('TÔI ỔN'), findsOneWidget);
      expect(find.text('SOS'), findsOneWidget);

      // Perform 1-touch instant checkin
      await tester.tap(find.text('TÔI ỔN'));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Đã điểm danh an toàn!'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('Native Wear OS gesture navigation navigates across tiles smoothly',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(384, 384);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => AppProvider(),
          child: const MaterialApp(
            home: WearOsWatchPage(),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Navigate across the 5 clean Watch tiles using next chevron
      await tester.tap(find.byTooltip('Tiếp'));
      await tester.pumpAndSettle();

      expect(find.text('Bước chân hôm nay'), findsOneWidget);

      await tester.tap(find.byTooltip('Tiếp'));
      await tester.pumpAndSettle();

      expect(find.text('Sinh tồn cổ tay'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    test('RealWatchTaskEngine manages 5 real-world autonomous tasks', () {
      final engine = RealWatchTaskEngine.instance;
      expect(engine.isEngineRunning, isFalse);

      engine.startEngine();
      expect(engine.isEngineRunning, isTrue);

      final tasks = engine.tasks;
      expect(tasks.length, equals(5));

      // Verify Task 1: PPG BioActive
      final vitalsTask = tasks.firstWhere((t) => t.id == 'vitals_bioactive');
      expect(vitalsTask.title, contains('BioActive'));
      expect(vitalsTask.status, equals(WatchTaskStatus.active));

      // Verify Task 2: IMU Fall & Crash
      final fallTask = tasks.firstWhere((t) => t.id == 'fall_crash_imu');
      expect(fallTask.title, contains('Té ngã'));

      // Verify Task 3: Dead-man Countdown
      final deadmanTask = tasks.firstWhere((t) => t.id == 'deadman_countdown');
      expect(deadmanTask.title, contains('Bộ đếm'));

      // Verify Task 4: Two-way Sync
      final syncTask = tasks.firstWhere((t) => t.id == 'bidirectional_sync');
      expect(syncTask.title, contains('Đồng bộ'));

      // Verify Task 5: SOS & Duress
      final sosTask = tasks.firstWhere((t) => t.id == 'emergency_duress');
      expect(sosTask.title, contains('SOS'));

      engine.stopEngine();
      expect(engine.isEngineRunning, isFalse);
    });

    test('WearOsService processes high-G accident crash simulation correctly', () {
      final wearOs = WearOsService.instance;
      expect(wearOs.isCountdownActive, isFalse);

      // Simulate crash: SVM 6.5g, tilt 78 degrees
      wearOs.simulateAccidentCrash();
      expect(wearOs.currentSvmG, greaterThanOrEqualTo(6.5));
      expect(wearOs.currentTiltAngle, equals(78.0));
      expect(wearOs.isCountdownActive, isTrue);

      // User cancels emergency
      wearOs.cancelEmergency();
      expect(wearOs.isCountdownActive, isFalse);
    });

    testWidgets('SmartwatchConnectionPage on Phone renders real management UI without virtual watch bezel',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 1920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => AppProvider(),
          child: const MaterialApp(
            home: SmartwatchConnectionPage(),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Confirms phone app header (Zero fake watch bezel or "Sẵn sàng" badge)
      expect(find.text('Galaxy Watch 5 & Sức khỏe'), findsOneWidget);
      expect(find.text('Chưa ghép nối'), findsOneWidget);

      // Confirms NO virtual watch bezel simulator exists
      expect(find.text('SAMSUNG GALAXY WATCH 5 · SAFE-SOLO'), findsNothing);
      expect(find.text('XEM MÀN HÌNH ĐỒNG HỒ'), findsNothing);
      expect(find.text('THỬ NGHIỆM TÍNH NĂNG BÁO NGÃ'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });
  });
}
