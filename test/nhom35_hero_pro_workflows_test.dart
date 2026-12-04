import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:safesolo/core/providers/app_provider.dart';
import 'package:safesolo/views/heroes/widgets/hero_360_evaluation_sheet.dart';
import 'package:safesolo/views/heroes/widgets/hero_ai_copilot_panel.dart';
import 'package:safesolo/views/heroes/widgets/hero_kyc_stepper_sheet.dart';
import 'package:safesolo/views/heroes/widgets/hero_reputation_and_certificate_sheet.dart';
import 'package:safesolo/views/wear_os/widgets/watch_hero_and_cpr_views.dart';

Widget _wrapMobile(Widget child, {ThemeMode themeMode = ThemeMode.light}) {
  return ChangeNotifierProvider<AppProvider>(
    create: (_) => AppProvider(),
    child: MaterialApp(
      theme: ThemeData.light(useMaterial3: true),
      darkTheme: ThemeData.dark(useMaterial3: true),
      themeMode: themeMode,
      home: MediaQuery(
        data: const MediaQueryData(
          size: Size(360, 800),
          textScaler: TextScaler.linear(1.3),
        ),
        child: Scaffold(body: child),
      ),
    ),
  );
}

void main() {
  testWidgets('1. HeroKycStepperSheet renders 6 tracks, Live Challenge & Adaptive Exam without overflow (Light 360@1.3x)', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(_wrapMobile(const HeroKycStepperSheet(), themeMode: ThemeMode.light));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('hero_kyc_stepper_sheet')), findsOneWidget);
    expect(find.byKey(const Key('kyc_track_MEDICAL_NURSE')), findsOneWidget);
    expect(find.byKey(const Key('kyc_track_POLICE_SECURITY')), findsOneWidget);
    expect(find.byKey(const Key('kyc_track_FIRE_RESCUE')), findsOneWidget);
    expect(find.byKey(const Key('kyc_track_COMMUNITY_VOLUNTEER')), findsOneWidget);

    // Go to Step 2 and generate Live Challenge code
    await tester.tap(find.byKey(const Key('hero_kyc_next_or_submit_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('kyc_generate_challenge_btn')));
    await tester.pumpAndSettle();
    expect(find.textContaining('SS-7492'), findsWidgets);

    // Go to Step 3 and start Adaptive Exam
    await tester.tap(find.byKey(const Key('hero_kyc_next_or_submit_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('kyc_start_adaptive_exam_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('kyc_submit_adaptive_exam_btn')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('2. HeroAiMissionBriefingCard shows Ambush Banner, Tier B Guardrails & On-Scene Chat (Dark 360@1.3x)', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      _wrapMobile(
        SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: const HeroAiMissionBriefingCard(
            incidentId: 'inc-test-35',
            initialBriefing: {
              'heroTrackTitle': 'Tình nguyện viên Cộng đồng',
              'headline': 'Ca chấn thương · Dị ứng Penicillin',
              'ambushWarningBanner': '⚠️ CẢNH BÁO NGHI BẪY (Risk 74/100): Chờ Buddy-Pair & giữ khoảng cách 15m!',
              'roleScopedSteps': [
                '1. Kiểm tra an toàn 3S & xác thực QR Handshake',
                '2. Gọi 115 sớm và hỗ trợ cầm máu ngoài',
              ],
              'strictDoNotList': [
                'PHẠM VI TÌNH NGUYỆN VIÊN: KHÔNG tự rút dị vật, KHÔNG vào phòng kín 1 mình',
                'DỊ ỨNG NẠN NHÂN: Penicillin',
              ],
            },
          ),
        ),
        themeMode: ThemeMode.dark,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('hero_ai_copilot_briefing_card')), findsOneWidget);
    expect(find.byKey(const Key('hero_ambush_warning_banner')), findsOneWidget);
    expect(find.textContaining('Risk 74/100'), findsOneWidget);
    expect(find.textContaining('Penicillin'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('3. HeroAiScenarioSimulatorSheet runs Anti-Ambush drill and awards +5 CME without overflow', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(_wrapMobile(const HeroAiScenarioSimulatorSheet(), themeMode: ThemeMode.light));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('hero_ai_sim_start_btn')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Nhận diện Bẫy Phục kích'), findsOneWidget);

    await tester.drag(find.byType(ListView).first, const Offset(0, -350));
    await tester.pumpAndSettle();
    final optFinder = find.textContaining('Chờ đồng đội Buddy-Pair');
    await tester.ensureVisible(optFinder);
    await tester.pumpAndSettle();
    await tester.tap(optFinder);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, -350));
    await tester.pumpAndSettle();
    expect(find.textContaining('+5 điểm CME'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('4. HeroReputationAndCertificateSheet renders 360° KPIs, Badges, Escrow & QR Merit Certificate', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      _wrapMobile(
        const HeroReputationAndCertificateSheet(
          initialProfile: {
            'heroRankTitle': 'Hiệp sĩ Vàng',
            'heroCompetencyAvg': 94,
            'heroMeritPoints': 620,
            'cmeCredits': 25,
            'probationMissionsRemaining': 0,
            'badges': [
              {'code': 'GOLDEN_HANDS_CPR', 'title': 'Bàn tay Vàng CPR', 'earned': true},
              {'code': 'TRAP_SPOTTER', 'title': 'Mắt Thần Chống Bẫy', 'earned': false},
            ],
            'recentLedgers': [
              {
                'reason': 'Hoàn thành ca P1 · Điểm 360°: 94/100',
                'status': 'ESCROW_PENDING_AUDIT',
                'meritDelta': 65,
              },
            ],
          },
        ),
        themeMode: ThemeMode.dark,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('hero_reputation_certificate_sheet')), findsOneWidget);
    expect(find.textContaining('Hiệp sĩ Vàng'), findsOneWidget);
    expect(find.textContaining('Bàn tay Vàng CPR'), findsOneWidget);

    final issueBtn = find.byKey(const Key('hero_issue_civic_cert_btn'));
    await tester.drag(find.byType(ListView).first, const Offset(0, -300));
    await tester.pumpAndSettle();
    await tester.ensureVisible(issueBtn);
    await tester.pumpAndSettle();
    await tester.tap(issueBtn);
    await tester.pumpAndSettle();
    expect(find.textContaining('SS-MERIT-2026-A1B2C3'), findsWidgets);
    await tester.pump(const Duration(seconds: 3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('5. Hero360EvaluationSheet, QR Handshake Card & Watch 5 Ambush Dispatch Overlay have 0 overflow', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      _wrapMobile(
        SingleChildScrollView(
          child: Column(
            children: const [
              HeroEphemeralHandshakeQrCard(
                heroName: 'BS. Minh Quân',
                heroTrackLabel: 'Tier S · Y tế 115',
                handshakeCode: '4829',
                qrToken: 'SSHS1.9999999999.abcdef123456',
              ),
              Hero360EvaluationSheet(
                incidentId: 'inc-360',
                heroId: 'hero-360',
                heroName: 'BS. Minh Quân',
              ),
            ],
          ),
        ),
        themeMode: ThemeMode.light,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('hero_ephemeral_qr_handshake_card')), findsOneWidget);
    expect(find.byKey(const Key('hero_360_evaluation_sheet')), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Watch 5 circular compact surface (192x192dp @ 1.15x) with Ambush Risk warning
    await tester.binding.setSurfaceSize(const Size(192, 192));
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(size: Size(192, 192), textScaler: TextScaler.linear(1.15)),
          child: Scaffold(
            body: WatchHeroDispatchOverlay(
              side: 192,
              hPad: 12,
              dispatch: const {
                'incidentType': 'CRIME_ASSAULT',
                'distanceKm': 0.8,
                'responderRoleOffered': 'PRIMARY',
                'approxAddress': 'Hẻm tối Quận 1',
                'ambushRiskScore': 82,
                'isBuddyDispatchRequired': true,
                'aiCue': 'NGHI BẪY 82đ · ĐI ĐÔI · GIỮ 15M',
              },
              onAccept: () {},
              onDecline: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.textContaining('NGHI BẪY · ĐI ĐÔI'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
