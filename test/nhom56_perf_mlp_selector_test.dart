import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

import 'package:safesolo/services/edge_ml_suite_service.dart';
import 'package:safesolo/services/tflite_ai_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Nhóm 56 (Gói B): Pure-Dart MLP engine & root Selector optimization', () {
    test('TfLiteAiEngine initializes with pure-Dart Float32 MLP without native TFLite binary', () async {
      final engine = TfLiteAiEngine.instance;
      await engine.initialize();

      expect(engine.isNativeTfliteLoaded, isFalse);
      expect(engine.isAnyNeuralModelLoaded, isTrue);
      expect(engine.executionBackend, equals('DART_MLP_WEIGHTS'));

      final normalProb = engine.predictRiskProbability(
        currentHr: 74,
        currentSpo2: 98,
        baselineHr: 72,
        baselineSpo2: 98,
        svmPeakG: 1.05,
        stillnessRatio: 0.1,
      );
      final criticalProb = engine.predictRiskProbability(
        currentHr: 165,
        currentSpo2: 84,
        baselineHr: 72,
        baselineSpo2: 98,
        svmPeakG: 4.2,
        stillnessRatio: 0.95,
      );

      expect(normalProb, inInclusiveRange(0.0, 1.0));
      expect(criticalProb, inInclusiveRange(0.0, 1.0));
      expect(criticalProb, greaterThan(normalProb));
    });

    test('EdgeMlSuiteService runs ML-1 Fall & ML-2 Journey models purely in Dart MLP', () async {
      final suite = EdgeMlSuiteService.instance;
      await suite.initialize();

      expect(suite.isFallNativeLoaded, isFalse);
      expect(suite.isJourneyNativeLoaded, isFalse);
      expect(suite.isFallModelReady, isTrue);
      expect(suite.isJourneyModelReady, isTrue);
      expect(suite.fallBackend, equals('DART_MLP_WEIGHTS'));
      expect(suite.journeyBackend, equals('DART_MLP_WEIGHTS'));

      final offWristPred = suite.classifyFallEvent(
        peakSvmG: 4.5,
        stillnessRatio: 0.95,
        isOffWrist: true,
      );
      expect(offWristPred.isFalseAlarm, isTrue);

      final hardFallPred = suite.classifyFallEvent(
        peakSvmG: 4.4,
        freeFallMinG: 0.25,
        peakGyroDegPerSec: 280.0,
        baroAltitudeDeltaM: -0.9,
        orientationDeltaDeg: 82.0,
        stillnessRatio: 0.92,
        postImpactSteps: 0,
      );
      expect(hardFallPred.backend, equals('DART_MLP_WEIGHTS'));
      expect(hardFallPred.confidence, inInclusiveRange(0.0, 1.0));

      final journeyPred = suite.evaluateJourneyRisk(
        crossTrackMeters: 620,
        stationarySeconds: 420,
        nightRiskFactor: 0.9,
      );
      expect(journeyPred.backend, equals('DART_MLP_WEIGHTS'));
      expect(journeyPred.riskProbability, inInclusiveRange(0.0, 1.0));
    });

    test('lib/main.dart wraps MaterialApp with Selector<AppProvider> instead of Consumer<AppProvider>', () {
      final mainSource = File('lib/main.dart').readAsStringSync();
      expect(mainSource, contains('Selector<AppProvider,'));
      expect(mainSource, isNot(contains('child: Consumer<AppProvider>(')));
    });

    test('pubspec.yaml no longer bundles heavy tflite_flutter native binary', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, isNot(contains('tflite_flutter:')));
    });
  });
}
