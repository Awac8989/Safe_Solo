import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:safesolo/core/providers/app_provider.dart';
import 'package:safesolo/services/fall_fusion_engine.dart';
import 'package:safesolo/services/offline_sos_service.dart';
import 'package:safesolo/services/solo_health_guardian_service.dart';
import 'package:safesolo/services/stroke_defense_service.dart';
import 'package:safesolo/services/watch_sync_manager.dart';
import 'package:safesolo/views/wear_os/wear_os_watch_page.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FallFusionEngine.instance.resetForTesting();
    StrokeDefenseService.instance.resetForTesting();
    SoloHealthGuardianService.instance.resetForTesting();
  });

  group('Nhóm 21A — FallFusionEngine v2 (4-Phase Multi-Sensor Accel + Gyro + Baro + Auto-Cancel)', () {
    test('Rejects table-slap/clap with high Accel (3.2G) when real Gyro rotation is low (<180 deg/s)', () {
      var now = DateTime(2026, 12, 2, 17, 30, 0);
      final engine = FallFusionEngine.testable(clock: () => now);
      engine.setSensitivityProfile(FallSensitivityProfile.standard);
      engine.updateVitals(heartRate: 78, spO2: 98, isOffWrist: false);

      // Gyroscope streaming low wrist rotation (~28 deg/s) & steady Barometer
      engine.ingestGyroscope(gxRad: 0.3, gyRad: 0.2, gzRad: 0.3, timestamp: now);
      engine.ingestBarometer(pressureHpa: 1013.25, altitudeMeters: 12.0, timestamp: now);
      engine.ingestOrientation(pitchDeg: 10.0, rollDeg: 5.0);

      // Sharp clap/desk bump (3.2G) without body flip or free-fall
      engine.ingestAccelerometer(axG: 3.1, ayG: 0.5, azG: 0.5, timestamp: now);

      expect(engine.phase, FallFusionPhase.rejectedLowRotationBump);
      expect(engine.falseAlarmsBlockedCount, 1);
    });

    test('Confirms real 4-Phase Hard Fall (Free-fall + Impact + Gyro + Baro drop + Stillness) & supports Walk Auto-Cancel', () {
      var now = DateTime(2026, 12, 2, 17, 31, 0);
      final engine = FallFusionEngine.testable(clock: () => now);
      engine.setSensitivityProfile(FallSensitivityProfile.standard);
      engine.updateVitals(heartRate: 126, spO2: 95, isOffWrist: false);

      // Standing orientation & barometer baseline at 12.0m
      engine.ingestOrientation(pitchDeg: 5.0, rollDeg: 4.0);
      engine.ingestBarometer(pressureHpa: 1011.8, altitudeMeters: 12.0, timestamp: now);

      // Free-fall phase (0.35G)
      now = now.add(const Duration(milliseconds: 200));
      engine.ingestAccelerometer(axG: 0.2, ayG: 0.2, azG: 0.2, timestamp: now);

      // Impact with real Gyro rotation (~270 deg/s) and Barometer altitude drop (-0.95m)
      now = now.add(const Duration(milliseconds: 250));
      engine.ingestGyroscope(gxRad: 3.5, gyRad: 2.8, gzRad: 1.5, timestamp: now);
      engine.ingestBarometer(pressureHpa: 1011.92, altitudeMeters: 11.05, timestamp: now);
      engine.ingestOrientation(pitchDeg: 78.0, rollDeg: 65.0);
      engine.ingestAccelerometer(axG: 3.3, ayG: 0.6, azG: 0.4, timestamp: now);
      expect(engine.phase, FallFusionPhase.stillnessOffBodyCheck);
      expect(engine.detectedFallType, DetectedFallType.hardFall);

      // Post-impact stillness for 4 seconds
      for (var ms = 1100; ms <= 4200; ms += 600) {
        final ts = now.add(Duration(milliseconds: ms));
        engine.ingestGyroscope(gxRad: 0.05, gyRad: 0.04, gzRad: 0.03, timestamp: ts);
        engine.ingestAccelerometer(axG: 0.03, ayG: 0.02, azG: 1.0, timestamp: ts);
      }

      expect(engine.phase, FallFusionPhase.ppgAndCountdown);
      expect(engine.hadFreeFallBeforeImpact, isTrue);
      expect(engine.baroAltitudeDeltaM, lessThanOrEqualTo(-0.5));
      expect(engine.fusionConfidence, greaterThanOrEqualTo(0.88));

      // Wearer recovers and walks 5 steps -> Auto-cancels false alarm!
      for (var step = 0; step < 5; step++) {
        engine.ingestStepDetected();
      }
      expect(engine.phase, FallFusionPhase.cancelledByRecoveryWalk);
      expect(engine.falseAlarmsBlockedCount, 1);

      engine.resetForTesting();
    });

    test('Detects Soft Slump / Stroke Collapse (1.9G + 70 deg flip + prolonged stillness + HR spike)', () {
      var now = DateTime(2026, 12, 2, 17, 32, 0);
      final engine = FallFusionEngine.testable(clock: () => now);
      engine.updateVitals(heartRate: 74, spO2: 98, isOffWrist: false);
      engine.ingestOrientation(pitchDeg: 5.0, rollDeg: 2.0);

      // Soft slump with major orientation flip (74 deg)
      engine.ingestOrientation(pitchDeg: 79.0, rollDeg: 18.0);
      engine.ingestAccelerometer(axG: 1.85, ayG: 0.4, azG: 0.3, timestamp: now);
      expect(engine.phase, FallFusionPhase.stillnessOffBodyCheck);
      expect(engine.detectedFallType, DetectedFallType.softSlumpStrokeSuspect);

      // HR spikes to 128 BPM while completely immobile for 12s
      engine.updateVitals(heartRate: 128, spO2: 94, isOffWrist: false);
      for (var sec = 2; sec <= 13; sec += 2) {
        engine.ingestAccelerometer(
          axG: 0.01,
          ayG: 0.02,
          azG: 1.0,
          timestamp: now.add(Duration(seconds: sec)),
        );
      }
      expect(engine.phase, FallFusionPhase.ppgAndCountdown);
      final confirmed = engine.confirmPhase3Now();
      expect(confirmed.fallType, DetectedFallType.softSlumpStrokeSuspect);
      expect(confirmed.ppgAnomalyReason, contains('đột quỵ'));

      engine.resetForTesting();
    });
  });

  group('Nhóm 21B — Real Single-Wrist BE-FAST Stroke Shield (Real HRV/Poincaré + Pronator Drift + Speech + TLKW)', () {
    test('Computes real HRV RMSSD, SD1/SD2 Poincaré & discriminates regular vs irregular AFib rhythm', () {
      final stroke = StrokeDefenseService.instance;
      // Clean regular rhythm (~800ms ± 12ms) -> Negative AFib
      for (var i = 0; i < 20; i++) {
        stroke.ingestRealBeatIntervalMs(800.0 + (i.isEven ? 10.0 : -10.0));
      }
      expect(stroke.rrSampleCount, 20);
      expect(stroke.poincarePoints.length, 19);
      expect(stroke.isAfibDetected, isFalse);
      expect(stroke.rmssdMs, closeTo(20.0, 2.0));

      // Chaotic irregular rhythm (AFib-like wide CV-RR & high SD1/SD2) -> Positive screening flag
      stroke.resetForTesting();
      final chaoticRr = [
        520.0, 980.0, 610.0, 1120.0, 540.0, 890.0, 480.0, 1050.0,
        590.0, 960.0, 510.0, 1180.0, 630.0, 910.0, 490.0, 1090.0,
        560.0, 940.0, 500.0, 1150.0,
      ];
      for (final rr in chaoticRr) {
        stroke.ingestRealBeatIntervalMs(rr);
      }
      expect(stroke.isAfibDetected, isTrue);
      expect(stroke.cvRr, greaterThanOrEqualTo(0.16));
      expect(stroke.sdRatio, greaterThanOrEqualTo(0.65));
    });

    test('Real 10s Pronator Drift measures live RotationVector Pitch/Roll drift (Pass vs Positive)', () {
      final stroke = StrokeDefenseService.instance;

      // Case 1: Steady wrist -> PASS
      stroke.ingestWatchOrientation(pitchDeg: 2.0, rollDeg: 3.0);
      stroke.startPronatorDriftTest(autoAdvanceToSpeech: false);
      stroke.ingestWatchOrientation(pitchDeg: 5.0, rollDeg: 6.0);
      stroke.finishPronatorDriftNowForTest(autoAdvanceToSpeech: false);
      expect(stroke.isPronatorDriftFailed, isFalse);
      expect(stroke.state, StrokeVerificationState.safeResolved);

      // Case 2: Arm drops 24° and pronates 28° -> POSITIVE -> Real TLKW emergency (NO hardcoded "Bác Tư")
      stroke.resetForTesting();
      WatchSyncManager.instance.sendMedicalProfileSync(
        fullName: 'Tran Minh Khoa',
        birthYear: '1988',
        citizenId: '079088001122',
        bloodType: 'AB+',
        allergies: 'Khong',
        conditions: 'Cao huyet ap',
        medications: 'Losartan 50mg',
        emergencyPhone: '0909888777',
        emergencyName: 'Vo Hoa',
        insuranceProvider: 'BHYT',
        insuranceNumber: 'VN123',
      );
      OfflineSosService.instance.nativeInvokerForTest = (_, __) async => {'sent': true, 'method': 'SMS_MANAGER'};

      stroke.ingestWatchOrientation(pitchDeg: 4.0, rollDeg: 2.0);
      stroke.startPronatorDriftTest(autoAdvanceToSpeech: false, prepareSeconds: 0);
      stroke.ingestWatchOrientation(pitchDeg: 28.0, rollDeg: 30.0);
      stroke.finishPronatorDriftNowForTest(autoAdvanceToSpeech: false);

      expect(stroke.isPronatorDriftFailed, isTrue);
      expect(stroke.state, StrokeVerificationState.emergencyActivated);
      expect(stroke.lastDispatchedSmsPreview, contains('Tran Minh Khoa'));
      expect(stroke.lastDispatchedSmsPreview, contains('Losartan 50mg'));
      expect(stroke.lastDispatchedSmsPreview, isNot(contains('Bác Tư')));
      expect(stroke.lastDispatchedSmsPreview, isNot(contains('18 Lê Lợi')));
      OfflineSosService.instance.nativeInvokerForTest = null;
    });

    test('Real 4s Speech Check passes on clear speech and escalates on silence', () async {
      final stroke = StrokeDefenseService.instance;
      stroke.voiceRecorderOverrideForTest = (_) async => {
            'success': true,
            'hasVoice': true,
            'voiceEnergyDb': -21.5,
            'speechRatio': 0.58,
            'firstVoiceDelayMs': 420,
            'pauseTransitions': 1,
          };
      final passRes = await stroke.startSpeechCheckTest();
      expect(passRes.passed, isTrue);
      expect(stroke.state, StrokeVerificationState.safeResolved);

      // Silence / unable to speak -> escalates to Golden Hour Emergency
      stroke.resetForTesting();
      OfflineSosService.instance.nativeInvokerForTest = (_, __) async => {'sent': true};
      stroke.voiceRecorderOverrideForTest = (_) async => {
            'success': true,
            'hasVoice': false,
            'voiceEnergyDb': -78.0,
            'speechRatio': 0.0,
            'firstVoiceDelayMs': -1,
            'pauseTransitions': 0,
          };
      final failRes = await stroke.startSpeechCheckTest();
      expect(failRes.passed, isFalse);
      expect(stroke.state, StrokeVerificationState.emergencyActivated);
      OfflineSosService.instance.nativeInvokerForTest = null;
    });
  });

  group('Nhóm 21C — SoloHealthGuardian (Resting HR Anomaly, Night Sleep Shield & Wrist Med Guard)', () {
    test('Triggers Resting HR Anomaly after >60s sustained tachycardia while stationary', () {
      var now = DateTime(2026, 12, 2, 14, 0, 0);
      final health = SoloHealthGuardianService.testable(clock: () => now);
      int? alertedBpm;
      health.onRestingHrAnomalyTriggered = (bpm, _) => alertedBpm = bpm;

      health.evaluateVitalsSample(heartRate: 132, isOffWrist: false, wristSmaG: 0.04, timestamp: now);
      expect(health.isRestingHrAnomalyActive, isFalse);

      now = now.add(const Duration(seconds: 65));
      health.evaluateVitalsSample(heartRate: 134, isOffWrist: false, wristSmaG: 0.05, timestamp: now);
      expect(health.isRestingHrAnomalyActive, isTrue);
      expect(alertedBpm, 134);
    });

    test('Activates Night Sleep Shield at 23:30 when calm & marks wrist medication taken', () {
      final night = DateTime(2026, 12, 2, 23, 30, 0);
      final health = SoloHealthGuardianService.testable(clock: () => night);
      health.evaluateVitalsSample(heartRate: 62, isOffWrist: false, wristSmaG: 0.03, timestamp: night);
      expect(health.isNightSleepShieldActive, isTrue);

      health.setMedications(const [
        WristMedicationItem(id: 'm1', name: 'Amlodipine 5mg', dosage: '1 viên', timeHHmm: '23:30'),
      ]);
      expect(health.dueMedication?.id, 'm1');
      final taken = health.markMedicationTakenOnWrist('m1');
      expect(taken?.takenToday, isTrue);
      expect(health.dueMedication, isNull);
    });

    testWidgets('WearOsWatchPage Stroke & Health screens render cleanly with zero fake Uncle Tu UI on 198x198dp Watch 5',
        (WidgetTester tester) async {
      final provider = AppProvider();
      tester.view.physicalSize = const Size(396, 396);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: const MaterialApp(home: WearOsWatchPage(initialScreen: WatchScreen.stroke)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Khiên Đột Quỵ BE-FAST'), findsOneWidget);
      expect(find.text('Kiểm tra Giơ tay'), findsOneWidget);
      expect(find.textContaining('ÔNG TƯ'), findsNothing);
      expect(find.textContaining('Vòng phụ: Kết nối'), findsNothing);

      provider.dispose();
    });
  });
}
