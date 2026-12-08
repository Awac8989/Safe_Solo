import 'package:flutter_test/flutter_test.dart';
import 'package:safesolo/services/ai_solocare_service.dart';
import 'package:safesolo/services/cpr_quality_coach_service.dart';
import 'package:safesolo/services/fall_fusion_engine.dart';

void main() {
  group('Nhóm 60 P0-A1/P0-A8: SoloCare proxy, FallFusion 2.6g/±180° & Real CPR DSP', () {
    test('P0-A1: SoloCareAiService never embeds a client-side Gemini API key', () {
      expect(SoloCareAiService.instance.effectiveGeminiApiKey, isEmpty);
      SoloCareAiService.instance.updateApiKey('AIzaFakeClientKey12345');
      expect(SoloCareAiService.instance.effectiveGeminiApiKey, isEmpty);
    });

    test('P0-A8: FallFusionEngine syncs defaultImpactThresholdG=2.6 and handles ±180° Euler wraparound', () {
      expect(FallFusionEngine.defaultImpactThresholdG, equals(2.6));
      expect(FallFusionEngine.shortestAngleDeltaDeg(179.0, -179.0), closeTo(2.0, 0.001));
      expect(FallFusionEngine.shortestAngleDeltaDeg(-170.0, 175.0), closeTo(15.0, 0.001));
      expect(FallFusionEngine.shortestAngleDeltaDeg(10.0, 75.0), closeTo(65.0, 0.001));
      expect(FallFusionEngine.shortestAngleDeltaDeg(0.0, 180.0), closeTo(180.0, 0.001));
    });

    test('P0-A8: CprQualityCoachService real mode does not fabricate Random strokes and uses deterministic physics', () async {
      final coach = CprQualityCoachService.instance;
      coach.stopSession();

      coach.startSession(demoMode: false, enableTimers: false);
      expect(coach.isActive, isTrue);
      expect(coach.isDemoMode, isFalse);
      expect(coach.compressionCount, equals(0));

      // Deterministic physics: s = 0.5 * a * t^2 * 100 = 50 * a * t^2
      // a = 9.0 m/s^2, t = 0.35 s => 50 * 9.0 * 0.1225 = 55.125 -> wait: 50 * 9.0 * 0.1225 = 55.125 clamped to 10.0
      // a = 8.0 m/s^2, t = 0.115 s => 50 * 8.0 * 0.013225 = 5.29 cm (optimal 5-6cm)
      coach.recordCompression(accelerationZ: 8.0, durationMs: 115);
      expect(coach.compressionCount, equals(1));
      expect(coach.currentDepthCm, closeTo(5.29, 0.05));

      // Same input produces exact same depth (zero math.Random())
      final firstDepth = coach.currentDepthCm;
      coach.recordCompression(accelerationZ: 8.0, durationMs: 115);
      expect(coach.currentDepthCm, equals(firstDepth));

      final report = coach.stopSession();
      expect(report.totalCompressions, equals(2));
      expect(report.averageDepthCm, closeTo(5.3, 0.1));
      expect(report.handsOnTimeRatio, lessThanOrEqualTo(1.0));
    });

    test('P0-A8: CprQualityCoachService demoMode explicitly labels [DEMO]', () {
      final coach = CprQualityCoachService.instance;
      coach.stopSession();
      coach.startSession(demoMode: true, enableTimers: false);
      expect(coach.isDemoMode, isTrue);
      expect(coach.voiceFeedbackPrompt, contains('[DEMO]'));
      coach.stopSession();
      expect(coach.isDemoMode, isFalse);
    });
  });
}
