import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safesolo/services/edge_ml_suite_service.dart';
import 'package:safesolo/services/journey_anomaly_service.dart';
import 'package:safesolo/views/home/widgets/smart_wellness_insight_card.dart';

const List<String> _forbiddenJargon = [
  'MLP',
  'Softmax',
  'PR-AUC',
  'ROC-AUC',
  'Z-Score',
  'Isolation Forest',
  'K-Means',
  'Silhouette',
  'TinyML',
  'TFLite',
  'FlatBuffer',
  'Drift',
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Nhóm 37 — Edge TinyML Suite (ML-1 & ML-2) & Zero-Jargon Mobile UX', () {
    setUpAll(() async {
      await EdgeMlSuiteService.instance.initialize();
    });

    test('ML-1 & ML-2 neural weights initialize cleanly from bundled metadata assets', () {
      expect(EdgeMlSuiteService.instance.isFallModelReady, isTrue);
      expect(EdgeMlSuiteService.instance.isJourneyModelReady, isTrue);
      expect(
        EdgeMlSuiteService.instance.fallBackend,
        anyOf('TFLITE_C_NATIVE', 'DART_MLP_WEIGHTS'),
      );
      expect(
        EdgeMlSuiteService.instance.journeyBackend,
        anyOf('TFLITE_C_NATIVE', 'DART_MLP_WEIGHTS'),
      );
    });

    test('ML-1 classifies all 5 motion & fall scenarios accurately + enforces Off-Wrist guard', () {
      final svc = EdgeMlSuiteService.instance;

      // 1. Normal walking ADL
      final adl = svc.classifyFallEvent(
        peakSvmG: 1.35,
        freeFallMinG: 0.88,
        peakGyroDegPerSec: 55,
        baroAltitudeDeltaM: 0.02,
        orientationDeltaDeg: 14,
        stillnessRatio: 0.18,
        postImpactSteps: 8,
        hrDeltaBpm: 5,
        spo2Drop: 0.2,
        hrvRmssdMs: 42,
      );
      expect(adl.predictedClass, FallMlClass.normalAdl);
      expect(adl.isFalseAlarm, isTrue);

      // 2. False alarm (table bump / watch dropped off wrist)
      final bump = svc.classifyFallEvent(
        peakSvmG: 3.1,
        freeFallMinG: 0.72,
        peakGyroDegPerSec: 85,
        baroAltitudeDeltaM: -0.05,
        orientationDeltaDeg: 25,
        stillnessRatio: 0.25,
        postImpactSteps: 5,
        hrDeltaBpm: 4,
        spo2Drop: 0.1,
        hrvRmssdMs: 38,
      );
      expect(bump.isFalseAlarm, isTrue);

      // Physical off-wrist safety invariant
      final offWrist = svc.classifyFallEvent(
        peakSvmG: 4.5,
        stillnessRatio: 0.98,
        isOffWrist: true,
      );
      expect(offWrist.predictedClass, FallMlClass.falseAlarmDropBump);
      expect(offWrist.backend, 'PHYSICAL_OFF_WRIST_GUARD');

      // 3. Hard Fall (free-fall + high gyro + baro drop + prolonged stillness)
      final hardFall = svc.classifyFallEvent(
        peakSvmG: 4.3,
        freeFallMinG: 0.28,
        peakGyroDegPerSec: 310,
        baroAltitudeDeltaM: -1.15,
        orientationDeltaDeg: 82,
        stillnessRatio: 0.94,
        postImpactSteps: 0,
        hrDeltaBpm: 34,
        spo2Drop: 2.2,
        hrvRmssdMs: 18,
      );
      expect(hardFall.predictedClass, FallMlClass.hardFall);
      expect(hardFall.isEmergency, isTrue);

      // 4. Soft Slump / Stroke Collapse (low-G impact + HRV collapse + SpO2 drop + stillness)
      final stroke = svc.classifyFallEvent(
        peakSvmG: 1.75,
        freeFallMinG: 0.74,
        peakGyroDegPerSec: 125,
        baroAltitudeDeltaM: -0.58,
        orientationDeltaDeg: 78,
        stillnessRatio: 0.97,
        postImpactSteps: 0,
        hrDeltaBpm: 46,
        spo2Drop: 6.5,
        hrvRmssdMs: 8.5,
        isNightFlag: true,
      );
      expect(stroke.predictedClass, FallMlClass.softSlumpStroke);
      expect(stroke.isSoftSlumpStroke, isTrue);

      // 5. High-G Vehicular Crash
      final crash = svc.classifyFallEvent(
        peakSvmG: 7.4,
        freeFallMinG: 0.20,
        peakGyroDegPerSec: 470,
        baroAltitudeDeltaM: -0.25,
        orientationDeltaDeg: 105,
        stillnessRatio: 0.91,
        postImpactSteps: 0,
        hrDeltaBpm: 44,
        spo2Drop: 3.5,
        hrvRmssdMs: 14,
      );
      expect(crash.predictedClass, FallMlClass.vehicularCrash);
      expect(crash.isVehicularCrash, isTrue);

      // Zero-Jargon check on friendlyLabelVi across all 5 classes
      for (final pred in [adl, bump, hardFall, stroke, crash]) {
        for (final term in _forbiddenJargon) {
          expect(
            pred.friendlyLabelVi.toLowerCase().contains(term.toLowerCase()),
            isFalse,
            reason: 'Forbidden jargon "$term" in ML-1 label: ${pred.friendlyLabelVi}',
          );
        }
      }
    });

    test('ML-2 suppresses daytime traffic jam false alarms & catches late-night forced stop with plain Vietnamese reasons', () {
      final svc = EdgeMlSuiteService.instance;

      // Daytime traffic jam (stopped 4 min in bright daylight, calm HR, on-route)
      final trafficJam = svc.evaluateJourneyRisk(
        crossTrackMeters: 35,
        stationarySeconds: 240,
        speedKmh: 2,
        speedDeltaKmh: -10,
        headingChangeDeg: 8,
        nightRiskFactor: 0.12,
        progressRatio: 0.45,
        nearbyHazardCount: 0,
        heartRateDelta: 4,
        batteryPct: 75,
      );
      expect(trafficJam.riskProbability, lessThan(0.35));
      expect(trafficJam.riskLevel, JourneyMlRiskLevel.low);

      // Late-night forced detour + panic HR + hazard zone
      final abductionRisk = svc.evaluateJourneyRisk(
        crossTrackMeters: 920,
        stationarySeconds: 280,
        speedKmh: 0,
        speedDeltaKmh: -38,
        headingChangeDeg: 135,
        nightRiskFactor: 0.95,
        progressRatio: 0.55,
        nearbyHazardCount: 3,
        heartRateDelta: 48,
        batteryPct: 18,
      );
      expect(abductionRisk.riskProbability, greaterThanOrEqualTo(0.80));
      expect(abductionRisk.isHighRisk, isTrue);
      expect(abductionRisk.topReasonsVi, isNotEmpty);

      for (final reason in abductionRisk.topReasonsVi) {
        for (final term in _forbiddenJargon) {
          expect(
            reason.toLowerCase().contains(term.toLowerCase()),
            isFalse,
            reason: 'Forbidden jargon "$term" in ML-2 reason: $reason',
          );
        }
      }

      // Integration test with JourneyAnomalyService contextual ML filter
      DateTime fakeNow = DateTime(2026, 12, 4, 23, 30); // Late night
      final anomalySvc = JourneyAnomalyService.testable(clock: () => fakeNow);
      anomalySvc.startMonitoring(
        journeyId: 'j-ml2-night',
        startLat: 10.7700,
        startLng: 106.7000,
        destLat: 10.7900,
        destLng: 106.7000,
      );
      anomalySvc.ingestPosition(
        lat: 10.7800,
        lng: 106.7085, // ~930m off-route at 23:30 with high panic HR
        timestamp: fakeNow,
        startCountdownTimer: false,
        speedKmh: 0,
        speedDeltaKmh: -35,
        headingChangeDeg: 130,
        heartRateDelta: 46,
        nearbyHazardCount: 3,
        batteryPct: 19,
        useMlContextualFilter: true,
      );
      expect(anomalySvc.phase, JourneyAnomalyPhase.awaitingWatchConfirm);
      expect(anomalySvc.lastMlRiskScore, greaterThanOrEqualTo(0.75));
      expect(anomalySvc.lastMlReasonsVi, isNotEmpty);
    });

    testWidgets(
      'SmartWellnessInsightCard renders cleanly with 0 overflow on 360x800 @ 1.3x Light & Dark and passes Zero-Jargon Gate',
      (tester) async {
        final sampleInsight = <String, dynamic>{
          'riskLevel': 'ATTENTION',
          'friendlyTitle': 'Nhắc nhẹ chăm sóc sức khỏe hôm nay',
          'friendlyMessage':
              'Số bước đi lại hàng ngày giảm so với thói quen bình thường và bạn có quên uống một số cữ thuốc trong tuần. Bạn nhớ nghỉ ngơi đầy đủ nhé.',
          'personaCluster': {
            'code': 'ELDERLY_CARE_ROUTINE',
            'labelVi': 'Nhịp sinh hoạt cần chăm sóc y tế định kỳ',
            'recommendedCheckinTimes': ['07:30', '13:00', '20:00'],
          },
          'friendlyActions': [
            {'id': 'OPEN_MEDICATION', 'label': 'Xem tủ thuốc'},
            {'id': 'CHECK_IN_NOW', 'label': 'Báo bình an ngay'},
          ],
        };

        var medTapped = false;
        var checkinTapped = false;

        for (final brightness in [Brightness.light, Brightness.dark]) {
          tester.view.physicalSize = const Size(360, 800);
          tester.view.devicePixelRatio = 1.0;

          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData(brightness: brightness, useMaterial3: true),
              home: MediaQuery(
                data: const MediaQueryData(
                  size: Size(360, 800),
                  textScaler: TextScaler.linear(1.3),
                ),
                child: Scaffold(
                  body: Padding(
                    padding: const EdgeInsets.all(16),
                    child: SmartWellnessInsightCard(
                      initialInsight: sampleInsight,
                      onOpenMedication: () => medTapped = true,
                      onCheckInNow: () => checkinTapped = true,
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(find.text('Nhắc nhẹ chăm sóc sức khỏe hôm nay'), findsOneWidget);
          expect(find.text('Xem tủ thuốc'), findsOneWidget);
          expect(find.text('Báo bình an ngay'), findsOneWidget);

          // Zero-Jargon Gate across every rendered Text widget
          final texts = tester
              .widgetList<Text>(find.byType(Text))
              .map((w) => w.data ?? '')
              .join(' ');
          for (final term in _forbiddenJargon) {
            expect(
              texts.toLowerCase().contains(term.toLowerCase()),
              isFalse,
              reason: 'Forbidden jargon "$term" rendered in SmartWellnessInsightCard!',
            );
          }

          if (brightness == Brightness.light) {
            await tester.tap(find.text('Xem tủ thuốc'));
            await tester.pump();
            await tester.tap(find.text('Báo bình an ngay'));
            await tester.pump();
          }
        }

        expect(medTapped, isTrue);
        expect(checkinTapped, isTrue);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
      },
    );
  });
}
