import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:safesolo/core/providers/app_provider.dart';
import 'package:safesolo/models/rescue_incident_model.dart';
import 'package:safesolo/views/heroes/hero_incoming_dispatch_page.dart';
import 'package:safesolo/views/heroes/hero_workspace_page.dart';
import 'package:safesolo/views/heroes/widgets/hero_mission_hud.dart';
import 'package:safesolo/views/sos_map/sos_map_page.dart';

void main() {

  Widget wrap(AppProvider provider, Widget child) {
    return ChangeNotifierProvider<AppProvider>.value(
      value: provider,
      child: MaterialApp(home: child),
    );
  }

  group('Nhóm 29 — Rescue Ops (Victim & Hero) Tests', () {
    testWidgets('[29A] HeroIncomingDispatchPage renders Tier-1 fuzzed info, 30s timer & decline reasons', (tester) async {
      final provider = AppProvider();
      await tester.binding.setSurfaceSize(const Size(412, 915));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        wrap(
          provider,
          const HeroIncomingDispatchPage(
            dispatchPayload: {
              'incidentId': 'inc-29-1',
              'incidentType': 'CARDIAC_ARREST',
              'severityLevel': 'P1_CRITICAL',
              'distanceMeters': 420,
              'approxAddress': 'Phường 2, Quận 5, TP.HCM',
              'responderRoleOffered': 'PRIMARY_RESPONDER',
            },
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('hero_incoming_dispatch_page')), findsOneWidget);
      expect(find.byKey(const Key('hero_dispatch_accept_btn')), findsOneWidget);
      expect(find.textContaining('420 m'), findsOneWidget);
      expect(find.textContaining('Tọa độ làm mờ'), findsOneWidget);

      await tester.tap(find.byKey(const Key('hero_dispatch_decline_toggle_btn')));
      await tester.pump();
      expect(find.textContaining('Đang lái xe'), findsOneWidget);
      expect(find.textContaining('Thiếu dụng cụ'), findsOneWidget);
    });

    testWidgets('[29B] HeroMissionHud navigates cleanly across all 5 phases', (tester) async {
      final provider = AppProvider();
      await tester.binding.setSurfaceSize(const Size(412, 915));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        wrap(
          provider,
          Scaffold(
            body: HeroMissionHud(
              incidentId: 'inc-29-hud',
              victimName: 'Nguyễn Văn A',
              emergencyType: 'CARDIAC_ARREST',
              severity: 'P1_CRITICAL',
              address: 'Quận 5, TP.HCM',
              victimLat: 10.76,
              victimLng: 106.68,
              distanceMeters: 350,
              elapsedSeconds: 45,
              responderRole: 'PRIMARY_RESPONDER',
              bloodType: 'O-',
              allergies: const ['Penicillin'],
              onMissionEnded: () {},
              onOpenNavigation: (_, __) {},
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('hero_mission_hud_5phase')), findsOneWidget);
      expect(find.byKey(const Key('hero_hud_open_maps_btn')), findsOneWidget);
      expect(find.byKey(const Key('hero_hud_safe_abort_btn')), findsOneWidget);

      // Phase 2: 3S & Handshake / Break-Glass
      await tester.ensureVisible(find.byKey(const Key('hero_phase_chip_1')));
      await tester.tap(find.byKey(const Key('hero_phase_chip_1')));
      await tester.pump();
      expect(find.byKey(const Key('hero_scene_safe_btn')), findsOneWidget);
      expect(find.byKey(const Key('hero_break_glass_btn')), findsOneWidget);

      // Phase 3: Real CPR & First Aid
      await tester.ensureVisible(find.byKey(const Key('hero_phase_chip_2')));
      await tester.tap(find.byKey(const Key('hero_phase_chip_2')));
      await tester.pump();
      expect(find.byKey(const Key('hero_real_cpr_toggle_btn')), findsOneWidget);
      expect(find.byKey(const Key('hero_request_backup_btn')), findsOneWidget);
      expect(find.textContaining('Penicillin'), findsOneWidget);

      // Phase 4: 115 SBAR Handover
      await tester.ensureVisible(find.byKey(const Key('hero_phase_chip_3')));
      await tester.tap(find.byKey(const Key('hero_phase_chip_3')));
      await tester.pump();
      expect(find.byKey(const Key('hero_submit_handoff_btn')), findsOneWidget);

      // Phase 5: 60s Debrief
      await tester.ensureVisible(find.byKey(const Key('hero_phase_chip_4')));
      await tester.tap(find.byKey(const Key('hero_phase_chip_4')));
      await tester.pump();
      expect(find.byKey(const Key('hero_submit_debrief_btn')), findsOneWidget);
    });

    testWidgets('[29C] SosMapPage displays Multi-Hero Team Card & 4-digit Mutual Safety Handshake', (tester) async {
      final provider = AppProvider();
      await tester.binding.setSurfaceSize(const Size(412, 915));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final inc = RescueIncidentModel(
        id: 'inc-29-victim',
        victimId: 'u-victim-1',
        victimName: 'Trần Thị B',
        incidentType: 'CARDIAC_ARREST',
        status: RescueIncidentStatus.enRoute,
        severityLevel: RescueSeverityLevel.p1Critical,
        exactLat: 10.77,
        exactLng: 106.69,
        fuzzedLat: 10.771,
        fuzzedLng: 106.691,
        handshakeCode: '7392',
        maxResponders: 2,
        teamResponders: const [
          RescueTeamHeroCard(
            id: 'hero-1',
            fullName: 'BS. Lê Văn An',
            heroTier: 'TIER_3_MEDIC',
            credentialNumber: 'CCHN-9988',
            trustScore: 95,
            rescuesCount: 12,
            responderRole: 'PRIMARY_RESPONDER',
            distanceMeters: 280,
            etaMinutes: 2,
          ),
          RescueTeamHeroCard(
            id: 'hero-2',
            fullName: 'ĐD. Phạm Minh Châu',
            heroTier: 'TIER_2_PHTLS',
            responderRole: 'SUPPORT_AED_GUIDE',
          ),
        ],
        createdAt: DateTime.now(),
      );

      await tester.pumpWidget(wrap(provider, SosMapPage(incident: inc)));
      await tester.pump();

      expect(find.textContaining('BS. Lê Văn An'), findsOneWidget);
      expect(find.textContaining('CCHN-9988'), findsOneWidget);
      expect(find.textContaining('Phạm Minh Châu'), findsOneWidget);
      expect(find.byKey(const Key('victim_handshake_card')), findsOneWidget);
      expect(find.textContaining('7 3 9 2'), findsOneWidget);
    });

    testWidgets('[29D] HeroWorkspacePage locked gate removes client-side KYC bypass button', (tester) async {
      final provider = AppProvider();
      provider.setUserForTest(
        User(
          id: 'u-unverified',
          name: 'Unverified User',
          email: 'unverified@safesolo.app',
          phoneNumber: '0900000001',
          timerIntervalMinutes: 720,
          currentStatus: 'SAFE',
          quietHoursStart: '22:00',
          quietHoursEnd: '07:00',
          falseAlertGraceMinutes: 15,
          emergencyContacts: const [],
          isKycVerified: false,
        ),
      );
      await tester.pumpWidget(wrap(provider, const HeroWorkspacePage()));
      await tester.pump();

      expect(find.textContaining('KHU VỰC TÁC CHIẾN BỊ KHÓA'), findsOneWidget);
      expect(find.textContaining('Mở Khóa Nhanh KYC'), findsNothing);
    });
  });
}
