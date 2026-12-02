import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:safesolo/core/providers/app_provider.dart';
import 'package:safesolo/views/achievements/achievements_page.dart';
import 'package:safesolo/views/auth/profile_setup_page.dart';
import 'package:safesolo/views/emergency/sos_dry_run_drill_sheet.dart';
import 'package:safesolo/views/journey/active_journey_page.dart';
import 'package:safesolo/views/network/network_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  group('Nhóm 13, 14 & 15 — Workflow Optimization & Growth Flutter Tests', () {
    testWidgets('Nhóm 13B: ProfileSetupPage renders 4 1-tap Persona Presets', (tester) async {
      final provider = AppProvider();

      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: const MaterialApp(home: ProfileSetupPage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('persona_card_GENERAL_SOLO')), findsOneWidget);
      expect(find.byKey(const Key('persona_card_ELDERLY_CARE')), findsOneWidget);
      expect(find.byKey(const Key('persona_card_NIGHT_SHIFT')), findsOneWidget);
      expect(find.byKey(const Key('persona_card_COMMUNITY_HERO')), findsOneWidget);

      await tester.tap(find.byKey(const Key('persona_card_NIGHT_SHIFT')));
      await tester.pump();
    });

    testWidgets('Nhóm 13C: ActiveJourneyPage renders plate badge & /journey/:token QR Share Sheet', (tester) async {
      final provider = AppProvider();
      await provider.startLiveJourney(
        destination: 'Sunrise City Q7',
        durationMinutes: 25,
        travelMode: 'CAR_TAXI',
        rideInfo: const {
          'licensePlate': '51K-882.19',
          'transportProvider': 'GrabCar',
        },
      );

      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: const MaterialApp(home: ActiveJourneyPage()),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('active_journey_plate_badge')), findsOneWidget);
      expect(find.text('51K-882.19'), findsOneWidget);

      await tester.tap(find.byKey(const Key('active_journey_share_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byKey(const Key('active_journey_qr_code')), findsOneWidget);
      final urlWidget = tester.widget<SelectableText>(find.byKey(const Key('active_journey_public_url')));
      expect(urlWidget.data, contains('/journey/'));
      expect(urlWidget.data, isNot(contains('/api/journeys/track/')));

      await provider.cancelLiveJourney();
    });

    testWidgets('Nhóm 14B: SosDryRunDrillSheet completes 3-step Safe Dry-Run without real SOS', (tester) async {
      final provider = AppProvider();

      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (ctx) => ElevatedButton(
                  onPressed: () => SosDryRunDrillSheet.show(ctx),
                  child: const Text('Open Drill'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Drill'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('sos_drill_safe_banner')), findsOneWidget);
      await tester.tap(find.byKey(const Key('drill_step1_trigger_btn')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('drill_step1_cancel_btn')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('drill_step2_next_btn')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('drill_complete_btn')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 4));

      expect(find.byKey(const Key('sos_drill_safe_banner')), findsNothing);
    });

    testWidgets('Nhóm 14A: AchievementsPage renders Safety Readiness, Weekly Digest & 10 Vietnamese Badges', (tester) async {
      final provider = AppProvider();

      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: const MaterialApp(home: AchievementsPage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Nhật Ký Bình An & Thành Tựu'), findsOneWidget);
      expect(find.byKey(const Key('achievements_readiness_card')), findsOneWidget);
      await tester.scrollUntilVisible(find.byKey(const Key('weekly_family_digest_card')), 250);
      expect(find.byKey(const Key('weekly_family_digest_card')), findsOneWidget);
      expect(find.textContaining('Khiên chuỗi:'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('10 Huy Hiệu Thực Chiến'), 250);
      expect(find.text('10 Huy Hiệu Thực Chiến'), findsOneWidget);
    });

    testWidgets('Nhóm 15A: NetworkPage renders Viral Invite QR button & 1-Second Soft Pulse bar', (tester) async {
      final provider = AppProvider();

      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: const MaterialApp(home: NetworkPage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('network_invite_guardian_btn')), findsOneWidget);
      expect(find.byKey(const Key('network_soft_pulse_bar')), findsOneWidget);
      expect(find.textContaining('Con mới về tới nhà'), findsOneWidget);
    });
  });
}
