import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:safesolo/core/providers/app_provider.dart';
import 'package:safesolo/views/heroes/hero_incoming_dispatch_page.dart';
import 'package:safesolo/views/heroes/widgets/hero_mission_hud.dart';
import 'package:safesolo/views/heroes/widgets/hero_reputation_and_certificate_sheet.dart';
import 'package:safesolo/views/wear_os/widgets/watch_hero_and_cpr_views.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Nhóm 67 — Hero Ops 4.0 Mobile & Watch 5 UI Tests', () {
    testWidgets('HeroIncomingDispatchPage shows ambush warning, ETA, match reasons & recommended gear cleanly on 360dp', (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final provider = AppProvider();
      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: MaterialApp(
            home: HeroIncomingDispatchPage(
              dispatchPayload: {
                'incidentId': 'inc_hero_67',
                'incidentType': 'CARDIAC_ARREST',
                'severityLevel': 'P1_CRITICAL',
                'distanceMeters': 650,
                'estimatedEtaMinutes': 3,
                'ambushRiskScore': 75,
                'isBuddyDispatchRequired': true,
                'matchReasons': ['Gần 650m', 'Có máy AED', 'Hạng GOLD'],
                'recommendedGear': ['Máy sốc tim AED', 'Mặt nạ thổi ngạt CPR'],
                'approxAddress': 'Khu vực Quận 1, TP.HCM',
                'expiresAt': DateTime.now().add(const Duration(seconds: 26)).toIso8601String(),
              },
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);

      expect(find.byKey(const Key('hero_dispatch_ambush_banner')), findsOneWidget);
      expect(find.text('~3 phút'), findsOneWidget);
      expect(find.byKey(const Key('hero_dispatch_recommended_gear')), findsOneWidget);
      expect(find.textContaining('Máy sốc tim AED'), findsOneWidget);
      expect(find.textContaining('Gần 650m'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('HeroMissionHud renders victim vitals, <=50m auto-arrival chip & opens SBAR 115 sheet', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final provider = AppProvider();
      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: MaterialApp(
            home: Scaffold(
              body: HeroMissionHud(
                incidentId: 'inc_hud_67',
                victimName: 'Nguyễn Minh An',
                emergencyType: 'CARDIAC_ARREST',
                severity: 'P1_CRITICAL',
                address: '123 Lê Lợi, Q.1',
                victimLat: 10.7769,
                victimLng: 106.7009,
                distanceMeters: 38,
                elapsedSeconds: 95,
                victimHeartRate: 124,
                victimSpO2: 92,
                bloodType: 'O+',
                allergies: const ['Penicillin'],
                onMissionEnded: () {},
                onOpenNavigation: (_, __) {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);

      expect(find.byKey(const Key('hero_hud_victim_hr_chip')), findsOneWidget);
      expect(find.text('♥ 124 BPM'), findsOneWidget);
      expect(find.byKey(const Key('hero_hud_victim_spo2_chip')), findsOneWidget);
      expect(find.text('SpO₂ 92%'), findsOneWidget);
      expect(find.byKey(const Key('hero_hud_auto_arrival_chip')), findsOneWidget);
      expect(find.byKey(const Key('hero_hud_quick_sbar_btn')), findsOneWidget);

      await tester.tap(find.byKey(const Key('hero_hud_quick_sbar_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('hero_hud_sbar_content')), findsOneWidget);
      expect(find.textContaining('[SBAR 115]'), findsOneWidget);
    });

    testWidgets('HeroReputationAndCertificateSheet renders next-rank progress & Leaderboard tab on 360dp Light & Dark', (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final provider = AppProvider();
      final mockProfile = {
        'heroRank': 'BRONZE',
        'heroRankTitle': 'Hiệp sĩ Đồng',
        'heroCompetencyAvg': 84,
        'heroMeritPoints': 120,
        'cmeCredits': 15,
        'nextRankProgress': {
          'currentRank': 'BRONZE',
          'nextRank': 'SILVER',
          'nextRankTitle': 'Hiệp sĩ Bạc',
          'overallProgressPct': 62,
          'isMaxRank': false,
          'remainingHints': ['Cần thêm 2 ca cứu hộ hợp lệ', 'Cần thêm 60 điểm Merit'],
        },
      };
      final mockLeaderboard = {
        'totalVerifiedHeroes': 2,
        'leaderboard': [
          {
            'rankPosition': 1,
            'heroId': 'h1',
            'displayName': 'BS. Trần Hải',
            'heroRank': 'GOLD',
            'rescuesCount': 18,
            'avgScore360': 96,
            'meritPoints': 680,
            'isOnlineForRescue': true,
          },
          {
            'rankPosition': 2,
            'heroId': 'h2',
            'displayName': 'Nguyễn Minh Khôi',
            'heroRank': 'SILVER',
            'rescuesCount': 9,
            'avgScore360': 89,
            'meritPoints': 310,
            'isOnlineForRescue': false,
          },
        ],
      };

      for (final brightness in [Brightness.light, Brightness.dark]) {
        await tester.pumpWidget(
          ChangeNotifierProvider<AppProvider>.value(
            value: provider,
            child: MaterialApp(
              theme: ThemeData(brightness: brightness, useMaterial3: true),
              home: Scaffold(
                body: HeroReputationAndCertificateSheet(
                  key: ValueKey('rep_$brightness'),
                  initialProfile: mockProfile,
                  initialLeaderboard: mockLeaderboard,
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);

        expect(find.byKey(const Key('hero_next_rank_progress_card')), findsOneWidget);
        expect(find.text('62%'), findsOneWidget);

        await tester.tap(find.byKey(const Key('hero_tab_leaderboard')));
        await tester.pump();
        expect(tester.takeException(), isNull);

        expect(find.byKey(const Key('hero_leaderboard_list')), findsOneWidget);
        expect(find.text('BS. Trần Hải'), findsOneWidget);
        expect(find.text('680M'), findsOneWidget);
      }
    });

    testWidgets('WatchHeroDispatchOverlay displays ETA & recommended gear hint on 192x192 circular Watch 5 with 0 overflow', (tester) async {
      tester.view.physicalSize = const Size(192, 192);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WatchHeroDispatchOverlay(
              side: 192,
              hPad: 12,
              dispatch: const {
                'incidentType': 'CARDIAC_ARREST',
                'distanceKm': 0.7,
                'estimatedEtaMinutes': 2,
                'responderRoleOffered': 'PRIMARY',
                'recommendedGear': ['Máy sốc tim AED', 'Mặt nạ CPR'],
                'approxAddress': 'Quận 1, TP.HCM',
              },
              onAccept: () {},
              onDecline: () {},
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('watch_hero_gear_hint')), findsOneWidget);
      expect(find.textContaining('Máy sốc tim AED'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  });
}
