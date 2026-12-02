import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:safesolo/core/providers/app_provider.dart';
import 'package:safesolo/services/ai_solocare_service.dart';
import 'package:safesolo/views/circle/circle_page.dart';
import 'package:safesolo/views/emergency/solocare_ai_sheet.dart';
import 'package:safesolo/views/heroes/hero_workspace_page.dart';
import 'package:safesolo/views/heroes/heroes_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Widget wrap(AppProvider provider, Widget child) {
    return ChangeNotifierProvider<AppProvider>.value(
      value: provider,
      child: MaterialApp(home: child),
    );
  }

  group('Nhóm 17 — Heroes 2.0, Locket Circle & SoloCare AI 2.0 Tests', () {
    testWidgets('[17A] HeroesPage renders live On-Duty card, specialty filters & zero hardcoded fake names', (tester) async {
      final provider = AppProvider();
      await tester.binding.setSurfaceSize(const Size(800, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(wrap(provider, const HeroesPage()));
      await tester.pump();

      expect(find.byKey(const Key('hero_duty_control_card')), findsOneWidget);
      expect(find.byKey(const Key('hero_duty_switch')), findsOneWidget);
      expect(find.byKey(const Key('heroes_specialty_chips')), findsOneWidget);
      // Old hardcoded unsigned fake heroes must NOT exist
      expect(find.text('Doan Minh Quan'), findsNothing);
      expect(find.text('Le Huu Phuoc'), findsNothing);

      // Toggle On-Duty switch locally
      await tester.tap(find.byKey(const Key('hero_duty_switch')));
      await tester.pump();
      expect(provider.isHeroOnDuty, isTrue);
      expect(find.textContaining('ĐANG TRỰC CHIẾN'), findsOneWidget);
    });

    testWidgets('[17A] HeroWorkspacePage starts with honest empty Radar + [Demo Hội đồng] opt-in button', (tester) async {
      final provider = AppProvider();
      provider.setUserForTest(
        User(
          id: 'hero-kyc-17',
          name: 'BS. Trần Hải',
          email: 'hai@safesolo.app',
          phoneNumber: '0905556666',
          timerIntervalMinutes: 720,
          currentStatus: 'SAFE',
          quietHoursStart: '22:00',
          quietHoursEnd: '07:00',
          falseAlertGraceMinutes: 15,
          emergencyContacts: const [],
          isKycVerified: true,
          isHero: true,
        ),
      );
      await tester.binding.setSurfaceSize(const Size(800, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(wrap(provider, const HeroWorkspacePage()));
      await tester.pump();

      expect(find.byKey(const Key('hero_radar_empty_card')), findsOneWidget);
      expect(find.text('Nguyễn Thị Hoa'), findsNothing);

      await tester.tap(find.byKey(const Key('hero_load_demo_incidents_btn')));
      await tester.pump();
      expect(find.textContaining('Nguyễn Thị Hoa'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
    });

    testWidgets('[17B] CirclePage renders LocketCircleSection (1:1 Locket UI + Pin Widget) and removes fake SafeMomentsCarousel', (tester) async {
      final provider = AppProvider();
      await tester.binding.setSurfaceSize(const Size(800, 1800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(wrap(provider, const CirclePage()));
      await tester.pump();

      expect(find.byKey(const Key('locket_circle_section')), findsOneWidget);
      expect(find.byKey(const Key('locket_pin_widget_btn')), findsOneWidget);
      expect(find.byKey(const Key('locket_grid_btn')), findsOneWidget);
      expect(find.byKey(const Key('locket_capture_btn')), findsOneWidget);
      expect(find.byKey(const Key('locket_reply_field')), findsOneWidget);
      // Fake carousel posts must NOT appear on CirclePage anymore
      expect(find.text('Anh Hai'), findsNothing);
      expect(find.text('Bác tổ trưởng TDP'), findsNothing);
    });

    testWidgets('[17C] SoloCareAiSheet switches 3 modes, attaches wound photo UI, flags allergy & runs 5-4-3-2-1 grounding', (tester) async {
      final provider = AppProvider();
      provider.medical.allergies = 'Penicillin';

      await tester.binding.setSurfaceSize(const Size(800, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        wrap(
          provider,
          const Scaffold(body: SoloCareAiSheet(initialMode: SoloCareMode.companion)),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byKey(const Key('solocare_mode_tabs')), findsOneWidget);
      expect(find.byKey(const Key('solocare_attach_photo_btn')), findsOneWidget);
      expect(find.byKey(const Key('solocare_grounding_btn')), findsOneWidget);

      // Toggle 5-4-3-2-1 Grounding tool
      await tester.tap(find.byKey(const Key('solocare_grounding_btn')));
      await tester.pump();
      expect(find.byKey(const Key('solocare_grounding_card')), findsOneWidget);
      expect(find.textContaining('NEO GIÁC QUAN'), findsOneWidget);

      // Close grounding card so chat list has full viewport, then switch to Wound mode
      await tester.tap(find.byKey(const Key('solocare_grounding_btn')));
      await tester.pump();

      await tester.tap(find.byKey(const Key('solocare_mode_wound')));
      await tester.pump();
      await tester.enterText(
        find.byKey(const Key('solocare_input_field')),
        'Mình bị đứt tay chảy máu, uống Penicillin được không?',
      );
      await tester.tap(find.byKey(const Key('solocare_send_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.textContaining('CẢNH BÁO DỊ ỨNG'), findsOneWidget);
      expect(find.textContaining('Checklist sơ cứu'), findsOneWidget);
      expect(find.byKey(const Key('solocare_followup_chips')), findsOneWidget);
    });
  });
}
