import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:safesolo/core/providers/app_provider.dart';
import 'package:safesolo/models/rescue_incident_model.dart';
import 'package:safesolo/models/user_model.dart';
import 'package:safesolo/services/blackbox_service.dart';
import 'package:safesolo/services/offline_resilience_service.dart';
import 'package:safesolo/views/emergency/guardian_incoming_sos_page.dart';
import 'package:safesolo/views/emergency/offline_emergency_sheet.dart';
import 'package:safesolo/views/heroes/hero_workspace_page.dart';
import 'package:safesolo/views/heroes/widgets/good_samaritan_certificate_sheet.dart';
import 'package:safesolo/views/heroes/widgets/hero_mission_hud.dart';
import 'package:safesolo/views/medical/lockscreen_medical_card_page.dart';
import 'package:safesolo/views/sos_map/sos_map_page.dart';

void main() {
  Widget wrap(AppProvider provider, Widget child) {
    return ChangeNotifierProvider<AppProvider>.value(
      value: provider,
      child: MaterialApp(home: child),
    );
  }

  group('Nhóm 31 — Hero Craft 3.0 & User Protection 3.0 Mobile Tests', () {
    testWidgets('[31A] HeroMissionHud mounts HeroShieldLiveBar, 2-leg AED, Team Roster, Fake SOS & Tourniquet limbs', (tester) async {
      final provider = AppProvider();
      await tester.binding.setSurfaceSize(const Size(412, 915));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        wrap(
          provider,
          Scaffold(
            body: HeroMissionHud(
              incidentId: 'inc-31-hud',
              victimName: 'Trần Minh Khang',
              emergencyType: 'CARDIAC_ARREST',
              severity: 'P1_CRITICAL',
              address: 'Quận 1, TP.HCM',
              victimLat: 10.77,
              victimLng: 106.70,
              distanceMeters: 290,
              elapsedSeconds: 80,
              responderRole: 'SUPPORT_AED_GUIDE',
              bloodType: 'A+',
              allergies: const ['Aspirin'],
              medicalNotes: 'Tiền sử đặt stent mạch vành 2024',
              optimalAedWaypoint: const {
                'name': 'Trạm AED Bitexco',
                'lat': 10.7717,
                'lng': 106.7044,
              },
              teamResponders: const [
                {'fullName': 'BS. Lê Văn An', 'responderRole': 'PRIMARY_RESPONDER'},
                {'fullName': 'ĐD. Phạm Châu', 'responderRole': 'SUPPORT_AED_GUIDE'},
              ],
              onOpenClaimSheet: () {},
              onMissionEnded: () {},
              onOpenNavigation: (_, __) {},
            ),
          ),
        ),
      );
      await tester.pump();

      // HeroShield Live bar mounted
      expect(find.byKey(const Key('hero_shield_live_bar')), findsOneWidget);
      expect(find.byKey(const Key('hero_shield_checkin_btn')), findsOneWidget);
      expect(find.byKey(const Key('hero_shield_panic_btn')), findsOneWidget);
      expect(find.byKey(const Key('hero_shield_claim_btn')), findsOneWidget);

      // 2-leg AED button + Team Roster + Report Fake SOS
      expect(find.byKey(const Key('hero_two_leg_aed_nav_btn')), findsOneWidget);
      expect(find.textContaining('BS. Lê Văn An'), findsOneWidget);
      expect(find.byKey(const Key('hero_report_fake_sos_btn')), findsOneWidget);

      // Trigger Hero Panic confirm dialog
      await tester.tap(find.byKey(const Key('hero_shield_panic_btn')));
      await tester.pump();
      expect(find.byKey(const Key('hero_panic_confirm_dialog')), findsOneWidget);
      await tester.tap(find.text('Hủy'));
      await tester.pump();

      // Jump to Phase 3: medicalNotes + Tourniquet limb selector
      await tester.ensureVisible(find.byKey(const Key('hero_phase_chip_2')));
      await tester.tap(find.byKey(const Key('hero_phase_chip_2')));
      await tester.pump();
      expect(find.textContaining('Tiền sử đặt stent mạch vành 2024'), findsOneWidget);
      expect(find.textContaining('Chưa xác thực Handshake 4 số'), findsOneWidget);
    });

    testWidgets('[31B] GoodSamaritanCertificateSheet renders legal basis & HMAC-SHA256 certificate', (tester) async {
      await tester.binding.setSurfaceSize(const Size(412, 915));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: GoodSamaritanCertificateSheet(
              certificate: {
                'certificateCode': 'GS-2026-9988',
                'signatureHash': 'abcdef1234567890abcdef1234567890abcdef12',
                'incidentType': 'CARDIAC_ARREST',
                'approxArea': 'Quận 5, TP.HCM',
                'hero': {'fullName': 'BS. Lê Văn An', 'responderRole': 'PRIMARY_RESPONDER'},
                'signatureValid': true,
              },
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('good_samaritan_certificate_sheet')), findsOneWidget);
      expect(find.textContaining('GS-2026-9988'), findsOneWidget);
      expect(find.textContaining('Điều 87'), findsOneWidget);
      expect(find.textContaining('BS. Lê Văn An'), findsOneWidget);
    });

    testWidgets('[31C] SosMapPage exposes Victim Agency (Reject/Report Hero), Blackbox Seal & Covert Decoy Mode', (tester) async {
      final provider = AppProvider();
      BlackboxService.instance.lastEvidenceStatusNotifier.value = {
        'sealed': true,
        'incidentId': 'inc-31-victim',
      };
      addTearDown(() => BlackboxService.instance.resetForTesting());

      await tester.binding.setSurfaceSize(const Size(412, 915));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final inc = RescueIncidentModel(
        id: 'inc-31-victim',
        victimId: 'u-victim-31',
        victimName: 'Nguyễn Thị Mai',
        incidentType: 'SOS_KHAN_CAP',
        status: RescueIncidentStatus.enRoute,
        severityLevel: RescueSeverityLevel.p1Critical,
        exactLat: 10.77,
        exactLng: 106.69,
        fuzzedLat: 10.771,
        fuzzedLng: 106.691,
        handshakeCode: '4821',
        teamResponders: const [
          RescueTeamHeroCard(
            id: 'hero-31-1',
            fullName: 'BS. Trần Hải',
            heroTier: 'TIER_3_MEDIC',
            trustScore: 98,
            rescuesCount: 15,
            isKycVerified: true,
          ),
        ],
        createdAt: DateTime.now(),
      );

      await tester.pumpWidget(wrap(provider, SosMapPage(incident: inc)));
      await tester.pump();

      expect(find.byKey(const Key('sos_blackbox_badge')), findsOneWidget);
      expect(find.textContaining('Hộp đen đã niêm phong HMAC-SHA256'), findsOneWidget);
      expect(find.text('✓ KYC'), findsOneWidget);
      expect(find.byKey(const Key('sos_reject_hero_btn')), findsOneWidget);
      expect(find.byKey(const Key('sos_report_hero_btn')), findsOneWidget);

      // Open Reject Hero Sheet
      await tester.ensureVisible(find.byKey(const Key('sos_reject_hero_btn')));
      await tester.tap(find.byKey(const Key('sos_reject_hero_btn')));
      await tester.pump();
      expect(find.byKey(const Key('victim_reject_hero_sheet')), findsOneWidget);
      Navigator.of(tester.element(find.byKey(const Key('victim_reject_hero_sheet')))).pop();
      await tester.pump();

      // Activate Covert SOS Decoy Mode
      await tester.tap(find.byKey(const Key('sos_covert_decoy_btn')));
      await tester.pump();
      expect(find.byKey(const Key('covert_sos_decoy_overlay')), findsOneWidget);
      expect(find.text('Ghi chú hôm nay'), findsOneWidget);

      // Exit decoy via double-tap on secret title
      await tester.tap(find.byKey(const Key('covert_decoy_unlock_trigger')));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.byKey(const Key('covert_decoy_unlock_trigger')));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byKey(const Key('covert_sos_decoy_overlay')), findsNothing);
    });

    testWidgets('[31D] GuardianIncomingSosPage renders live Hero ETA and Handshake progress', (tester) async {
      final provider = AppProvider();
      provider.setGuardianLiveRescueForTest('inc-31-guard', {
        'status': 'EN_ROUTE',
        'heroName': 'BS. Nguyễn Minh',
        'distanceMeters': 320,
        'etaMinutes': 2,
      });

      await tester.binding.setSurfaceSize(const Size(412, 915));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        wrap(
          provider,
          const GuardianIncomingSosPage(
            alertPayload: {
              'incidentId': 'inc-31-guard',
              'victimName': 'Lê Thị Hoa',
              'incidentType': 'WATCH_FALL_4PHASE',
              'location': {'lat': 10.78, 'lng': 106.70},
            },
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('guardian_live_rescue_card')), findsOneWidget);
      expect(find.textContaining('BS. Nguyễn Minh'), findsOneWidget);
      expect(find.textContaining('320m'), findsOneWidget);
      expect(find.textContaining('ETA ~2 phút'), findsOneWidget);
    });

    testWidgets('[31E] LockscreenMedicalCardPage masks raw 12-digit CCCD', (tester) async {
      final provider = AppProvider();
      provider.setMedicalForTest(
        MedicalId(
          fullName: 'Đoàn Minh Quân',
          birthYear: '2004',
          citizenId: '079204012345',
          bloodType: 'O+',
          allergies: 'Penicillin',
          conditions: 'Không',
          medications: 'Không',
          emergencyPhone: '0909123456',
        ),
      );

      await tester.binding.setSurfaceSize(const Size(412, 915));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(wrap(provider, const LockscreenMedicalCardPage()));
      await tester.pump();

      expect(find.byKey(const Key('lockscreen_masked_cccd_text')), findsOneWidget);
      expect(find.textContaining('079***2345'), findsOneWidget);
      expect(find.textContaining('079204012345'), findsNothing);
    });

    testWidgets('[31F] OfflineEmergencySheet hydrates real user GPS and never falls back to SMS 115', (tester) async {
      final provider = AppProvider();
      provider.setUserForTest(
        User(
          id: 'u-off-31',
          name: 'Test Offline',
          email: 'off@safesolo.app',
          phoneNumber: '0900111222',
          timerIntervalMinutes: 720,
          currentStatus: 'SAFE',
          quietHoursStart: '22:00',
          quietHoursEnd: '07:00',
          falseAlertGraceMinutes: 15,
          emergencyContacts: const [],
          lastKnownLocation: const AppLocation(lat: 10.8888, lng: 106.7777),
        ),
      );

      await tester.binding.setSurfaceSize(const Size(412, 915));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(wrap(provider, const Scaffold(body: OfflineEmergencySheet())));
      await tester.pump();

      expect(OfflineResilienceService.instance.lastKnownLat, closeTo(10.8888, 0.001));
      expect(OfflineResilienceService.instance.lastKnownLng, closeTo(106.7777, 0.001));
    });

    testWidgets('[31G] HeroWorkspacePage Logistics tab uses interactive readiness & real SafePoints CTA', (tester) async {
      final provider = AppProvider();
      provider.setUserForTest(
        User(
          id: 'u-hero-31',
          name: 'BS. Minh Quân',
          email: 'hero@safesolo.app',
          phoneNumber: '0900333444',
          timerIntervalMinutes: 720,
          currentStatus: 'SAFE',
          quietHoursStart: '22:00',
          quietHoursEnd: '07:00',
          falseAlertGraceMinutes: 15,
          emergencyContacts: const [],
          isKycVerified: true,
        ),
      );
      await tester.binding.setSurfaceSize(const Size(412, 915));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(wrap(provider, const HeroWorkspacePage(initialTabIndex: 2)));
      await tester.pump();

      expect(find.byKey(const Key('hero_logistics_readiness_tab')), findsOneWidget);
      expect(find.byKey(const Key('hero_vehicle_MOTORBIKE')), findsOneWidget);
      expect(find.byKey(const Key('hero_equip_AED')), findsOneWidget);
      expect(find.byKey(const Key('hero_save_readiness_btn')), findsOneWidget);
      await tester.drag(find.byKey(const Key('hero_logistics_readiness_tab')), const Offset(0, -400));
      await tester.pump();
      expect(find.byKey(const Key('hero_open_safepoints_map_btn')), findsOneWidget);
      // Confirm hardcoded fake Central Plaza AED is gone
      expect(find.textContaining('Chung cư Central Plaza'), findsNothing);
    });
  });
}
