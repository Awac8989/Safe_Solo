import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:safesolo/core/providers/app_provider.dart';
import 'package:safesolo/core/widgets/top_toast.dart';
import 'package:safesolo/services/blackbox_service.dart';
import 'package:safesolo/services/offline_resilience_service.dart';
import 'package:safesolo/services/offline_sync_engine.dart';
import 'package:safesolo/services/watch_sync_manager.dart';
import 'package:safesolo/services/wear_os_service.dart';
import 'package:safesolo/views/settings/defense_demo_sandbox_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    BlackboxService.instance.resetForTesting();
    await OfflineSyncEngine.instance.resetForTesting();
    WearOsService.instance.cancelEmergency();
    WearOsService.instance.resetVitals();
    OfflineResilienceService.instance.stopAcousticRescueSiren();
  });

  tearDown(() async {
    TopToast.dismiss();
    WatchSyncManager.instance.stopPeriodicChecks();
    BlackboxService.instance.resetForTesting();
    await OfflineSyncEngine.instance.resetForTesting();
  });

  testWidgets('DefenseDemoSandboxPage Nhom 7-9 card runs Blackbox, OfflineSync enqueue/flush, and MCI nav',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    bool blackboxUploadCalled = false;
    int flushedCount = 0;
    bool pushedHeroWorkspace = false;

    BlackboxService.instance.cameraCaptureOverrideForTest = () async => 'FAKE_CAM2_JPEG_B64';
    BlackboxService.instance.audioCaptureOverrideForTest = () async => 'FAKE_MIC_AAC_B64';
    BlackboxService.instance.uploadOverrideForTest = (payload) async {
      blackboxUploadCalled = true;
      expect(payload['photoBase64'], 'FAKE_CAM2_JPEG_B64');
      expect(payload['audioBase64'], 'FAKE_MIC_AAC_B64');
      expect((payload['metadata'] as Map)['preBufferCount'], greaterThanOrEqualTo(3));
      return {'success': true, 'message': 'SHA256_CHAINED_OK'};
    };
    OfflineSyncEngine.instance.requestSenderOverrideForTest = (_) async {
      flushedCount++;
    };

    final appProvider = AppProvider();
    appProvider.setUserForTest(
      User(
        id: 'defense-victim-01',
        name: 'Nguyễn Văn An',
        email: 'an@safesolo.local',
        phoneNumber: '0908889999',
        timerIntervalMinutes: 720,
        currentStatus: 'SAFE',
        quietHoursStart: '22:00',
        quietHoursEnd: '07:00',
        falseAlertGraceMinutes: 15,
        lastCheckinTime: DateTime.now(),
        nextDeadline: DateTime.now().add(const Duration(hours: 12)),
      ),
    );

    await tester.pumpWidget(
      ChangeNotifierProvider<AppProvider>.value(
        value: appProvider,
        child: MaterialApp(
          home: const DefenseDemoSandboxPage(),
          routes: {
            '/hero-workspace': (_) {
              pushedHeroWorkspace = true;
              return const Scaffold(body: Center(child: Text('HERO_MCI_ROUTE_OPEN')));
            },
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('sandbox_nhom789_defense_card')), findsOneWidget);
    expect(find.text('Queue: 0'), findsOneWidget);

    // 1. Trigger Real Blackbox capture
    await tester.tap(find.byKey(const Key('sandbox_blackbox_real_btn')));
    await tester.pumpAndSettle();
    expect(blackboxUploadCalled, isTrue);

    // 2. Trigger OfflineSyncEngine Enqueue -> Badge increments to Queue: 1
    await tester.tap(find.byKey(const Key('sandbox_enqueue_offline_btn')));
    await tester.pumpAndSettle();
    expect(find.text('Queue: 1'), findsOneWidget);

    // 3. Flush OfflineSyncEngine -> Badge returns to Queue: 0
    await tester.tap(find.byKey(const Key('sandbox_flush_offline_btn')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));
    expect(flushedCount, 1);
    expect(find.text('Queue: 0'), findsOneWidget);

    // 4. Open Hero Workspace / MCI START Triage route
    await tester.tap(find.byKey(const Key('sandbox_open_mci_workspace_btn')));
    await tester.pumpAndSettle();
    expect(pushedHeroWorkspace, isTrue);
    expect(find.text('HERO_MCI_ROUTE_OPEN'), findsOneWidget);
  });
}
