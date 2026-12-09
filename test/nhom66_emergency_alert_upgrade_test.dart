import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:safesolo/core/providers/app_provider.dart';
import 'package:safesolo/services/blackbox_service.dart';
import 'package:safesolo/views/emergency/guardian_incoming_sos_page.dart';
import 'package:safesolo/views/emergency/sos_countdown_sheet.dart';
import 'package:safesolo/views/wear_os/widgets/watch_rescue_and_ice_overlays.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late BlackboxService blackbox;

  setUp(() {
    blackbox = BlackboxService.instance;
    blackbox.resetForTesting();
  });

  tearDown(() {
    blackbox.resetForTesting();
  });

  group('Nhóm 66 — SosCountdownSheet (3s cancelable guard & 4 scenarios)', () {
    testWidgets('auto-confirms after 3 seconds countdown with initial scenario', (tester) async {
      SosScenarioOption? confirmed;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SosCountdownSheet(
              countdownSeconds: 3,
              initialScenarioCode: 'MEDICAL_115',
              onConfirmSos: (opt) => confirmed = opt,
            ),
          ),
        ),
      );

      expect(find.byKey(const Key('sos_countdown_sheet')), findsOneWidget);
      expect(find.text('3'), findsOneWidget);

      await tester.pump(const Duration(seconds: 1));
      expect(find.text('2'), findsOneWidget);

      await tester.pump(const Duration(seconds: 1));
      expect(find.text('1'), findsOneWidget);

      await tester.pump(const Duration(seconds: 1));
      expect(confirmed, isNotNull);
      expect(confirmed!.code, 'MEDICAL_115');
      expect(confirmed!.covert, false);
    });

    testWidgets('cancelling aborts countdown cleanly without firing SOS', (tester) async {
      bool confirmed = false;
      bool cancelled = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SosCountdownSheet(
              countdownSeconds: 3,
              onConfirmSos: (_) => confirmed = true,
              onCancel: () => cancelled = true,
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('sos_countdown_cancel_btn')));
      await tester.pump(const Duration(seconds: 4));

      expect(cancelled, true);
      expect(confirmed, false);
    });

    testWidgets('selecting THREAT_COVERT + confirm now emits covert=true and renders cleanly on 360dp Light & Dark', (tester) async {
      SosScenarioOption? confirmed;
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      for (final brightness in [Brightness.light, Brightness.dark]) {
        confirmed = null;
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: brightness, useMaterial3: true),
            home: Scaffold(
              body: SosCountdownSheet(
                key: ValueKey('countdown_$brightness'),
                countdownSeconds: 5,
                onConfirmSos: (opt) => confirmed = opt,
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);

        await tester.tap(find.byKey(const Key('sos_scenario_THREAT_COVERT')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('sos_countdown_confirm_now_btn')));
        await tester.pump();

        expect(confirmed, isNotNull);
        expect(confirmed!.code, 'THREAT_COVERT');
        expect(confirmed!.covert, true);
      }
    });
  });

  group('Nhóm 66 — BlackboxService continuous capture loop', () {
    test('starts continuous loop, increments cycles, and stops cleanly with zero leaked timers', () async {
      int uploadCalls = 0;
      blackbox.cameraCaptureOverrideForTest = () async => 'ZmFrZV9waG90bw==';
      blackbox.audioCaptureOverrideForTest = () async => 'ZmFrZV9hdWRpbw==';
      blackbox.uploadOverrideForTest = (payload) async {
        uploadCalls += 1;
        return {
          'success': true,
          'evidence': {'evidenceHash': 'hash_$uploadCalls', 'serverHmac': 'hmac_$uploadCalls'},
        };
      };

      await blackbox.startContinuousCaptureLoop(
        userId: 'user_66',
        incidentId: 'inc_66',
        triggerSource: 'MANUAL_SOS_P1',
        interval: const Duration(milliseconds: 60),
        maxCycles: 4,
      );

      expect(blackbox.isContinuousLoopActive, true);
      await Future<void>.delayed(const Duration(milliseconds: 150));

      expect(uploadCalls, greaterThanOrEqualTo(2));
      expect(blackbox.continuousCycleCount, greaterThanOrEqualTo(2));
      expect(blackbox.lastEvidenceStatusNotifier.value?['sealed'], true);

      blackbox.stopContinuousCaptureLoop();
      expect(blackbox.isContinuousLoopActive, false);
      expect(blackbox.lastEvidenceStatusNotifier.value?['loopActive'], false);
    });
  });

  group('Nhóm 66 — GuardianIncomingSosPage & Watch 5 HUD', () {
    testWidgets('GuardianIncomingSosPage renders vitals, elapsed timer, escalation step, 3 ACK buttons & SBAR on 360dp', (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final appProvider = AppProvider();
      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: appProvider,
          child: MaterialApp(
            home: GuardianIncomingSosPage(
              alertPayload: {
                'incidentId': 'inc_guard_66',
                'shareToken': 'tok_guard_66',
                'victimId': 'vic_66',
                'victimName': 'Đoàn Minh Quân',
                'victimPhone': '0901234567',
                'incidentType': 'WATCH_FALL_4PHASE',
                'guardianEscalationStep': 2,
                'heartRate': 128,
                'spO2': 91,
                'battery': 54,
                'location': {'lat': 10.7769, 'lng': 106.7009},
                'medicalSnapshot': {
                  'bloodType': 'O+',
                  'allergies': 'Penicillin',
                  'conditions': 'Tăng huyết áp',
                },
                'triggeredAt': DateTime.now().subtract(const Duration(seconds: 25)).toIso8601String(),
              },
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);

      expect(find.byKey(const Key('guardian_sos_elapsed_timer')), findsOneWidget);
      expect(find.byKey(const Key('guardian_escalation_banner')), findsOneWidget);
      expect(find.textContaining('BƯỚC 2/3'), findsOneWidget);
      expect(find.byKey(const Key('guardian_watch_vitals_strip')), findsOneWidget);
      expect(find.text('128 BPM'), findsOneWidget);
      expect(find.text('91%'), findsOneWidget);
      expect(find.byKey(const Key('guardian_ack_calling_btn')), findsOneWidget);
      expect(find.byKey(const Key('guardian_ack_enroute_btn')), findsOneWidget);
      expect(find.byKey(const Key('guardian_ack_115_btn')), findsOneWidget);
      expect(find.byKey(const Key('guardian_open_sbar_btn')), findsOneWidget);

      // Clean dispose cancels periodic timer
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('WatchVictimRescueHudOverlay shows Guardian ACK pill on 192x192 circular Watch 5 with 0 overflow', (tester) async {
      tester.view.physicalSize = const Size(192, 192);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WatchVictimRescueHudOverlay(
              side: 192,
              hPad: 12,
              rescueHud: const {
                'status': 'DISPATCHING_R1',
                'guardianAckStatus': 'ACK_CALLING',
                'latestGuardianName': 'Mẹ Lan',
                'guardianEscalationStep': 1,
              },
              tocAckMessage: null,
              onOpenMedicalIce: () {},
              onCancelSafe: () {},
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('watch_rescue_guardian_ack_pill')), findsOneWidget);
      expect(find.textContaining('Mẹ Lan đang gọi'), findsOneWidget);
    });
  });
}
