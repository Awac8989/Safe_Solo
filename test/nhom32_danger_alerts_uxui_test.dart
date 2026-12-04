import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:safesolo/core/providers/app_provider.dart';
import 'package:safesolo/models/disaster_alert_model.dart';
import 'package:safesolo/models/user_model.dart';
import 'package:safesolo/views/community/create_hazard_sheet.dart';
import 'package:safesolo/views/community/hazard_feed_page.dart';
import 'package:safesolo/views/home/widgets/disaster_alert_card.dart';
import 'package:safesolo/views/home/widgets/disaster_alert_detail_sheet.dart';
import 'package:safesolo/views/home/widgets/disaster_live_feed_section.dart';

void main() {
  DisasterAlertModel makeAlert(
    String id,
    String title, {
    DisasterSeverity severity = DisasterSeverity.critical,
    double distanceKm = 1.4,
  }) {
    return DisasterAlertModel(
      id: id,
      title: title,
      description: 'Khu vực ngập sâu sau mưa lớn, cần di chuyển theo lộ trình an toàn.',
      category: DisasterCategory.flooding,
      severity: severity,
      lat: 10.7769,
      lng: 106.7009,
      radiusMeters: 2500,
      address: 'Ngã tư Địa Chất, TP. Hồ Chí Minh',
      safetyAdvice: 'Tránh di chuyển qua khu vực nước ngập sâu và cột điện.',
      evacuationRouteTip: 'Chọn tuyến đường song song không qua vùng cảnh báo.',
      distanceKm: distanceKm,
      createdAt: DateTime(2026, 12, 4, 10, 30),
    );
  }

  Widget wrap(
    AppProvider provider,
    Widget child, {
    ThemeMode themeMode = ThemeMode.light,
    double textScale = 1.0,
  }) {
    return ChangeNotifierProvider<AppProvider>.value(
      value: provider,
      child: MaterialApp(
        theme: ThemeData.light(),
        darkTheme: ThemeData.dark(),
        themeMode: themeMode,
        builder: (context, w) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
          child: w!,
        ),
        home: child,
      ),
    );
  }

  group('Nhóm 32 — Compact Danger & Radar Alerts UX/UI Redesign Tests', () {
    testWidgets('[32A] DisasterAlertCard renders compactly in Light & Dark Mode with +N badge and zero overflow at 360dp/1.3x', (tester) async {
      final provider = AppProvider();
      final alerts = [
        makeAlert('d-1', '[CẢNH BÁO KHẨN CẤP] Ngập ngã Tư Địa Chất', distanceKm: 22.46),
        makeAlert('d-2', 'Cảnh báo sạt lở bờ sông', severity: DisasterSeverity.warning, distanceKm: 4.1),
        makeAlert('d-3', 'Mưa dông lốc xoáy', severity: DisasterSeverity.warning, distanceKm: 8.0),
      ];

      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        await tester.pumpWidget(
          wrap(
            provider,
            Scaffold(body: Padding(padding: const EdgeInsets.all(16), child: DisasterAlertCard(alerts: alerts))),
            themeMode: mode,
            textScale: 1.3,
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.byKey(const Key('disaster_alert_compact_banner')), findsOneWidget);
        expect(find.text('ADMIN 115/114'), findsOneWidget);
        expect(find.byKey(const Key('disaster_banner_more_pill')), findsOneWidget);
        expect(find.text('+2 khác'), findsOneWidget);
      }
    });

    testWidgets('[32B] DisasterLiveFeedSection shows Calm-when-Safe when empty and 1 compact card + switcher when multiple alerts exist', (tester) async {
      final provider = AppProvider();
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // 1. Empty state -> Calm-when-Safe (NO fake seeded Saigon River / Bao Loc alerts)
      await tester.pumpWidget(
        wrap(provider, const Scaffold(body: SingleChildScrollView(child: DisasterLiveFeedSection()))),
      );
      await tester.pump();

      expect(find.byKey(const Key('disaster_safe_calm_card')), findsOneWidget);
      expect(find.textContaining('hiện bình an'), findsOneWidget);
      expect(find.textContaining('ĐÈO BẢO LỘC'), findsNothing);
      expect(find.textContaining('SÔNG SÀI GÒN'), findsNothing);

      // 2. Multiple alerts -> Only 1 featured compact card + horizontal switcher pills
      provider.setDisasterAlertsForTest([
        makeAlert('d-a', 'Ngập sâu Ngã Tư Địa Chất', distanceKm: 0.8),
        makeAlert('d-b', 'Triều cường khu vực Quận 7', distanceKm: 3.5),
      ]);
      await tester.pump();

      expect(find.byKey(const Key('disaster_featured_compact_card')), findsOneWidget);
      expect(find.byKey(const Key('disaster_switcher_bar')), findsOneWidget);
      expect(find.text('Ngập sâu Ngã Tư Địa Chất'), findsOneWidget);

      // Tap switcher pill #2 to switch in-place
      await tester.tap(find.byKey(const Key('disaster_switcher_pill_1')));
      await tester.pump();
      expect(find.text('Triều cường khu vực Quận 7'), findsOneWidget);
    });

    testWidgets('[32C] DisasterAlertDetailSheet adapts Light/Dark, displays radius, switcher & Google Maps button', (tester) async {
      final provider = AppProvider();
      final a1 = makeAlert('d-1', 'Ngập sâu tuyến đường A', distanceKm: 1.2);
      final a2 = makeAlert('d-2', 'Sạt lở sườn dốc B', severity: DisasterSeverity.warning, distanceKm: 4.5);

      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        wrap(
          provider,
          Scaffold(body: DisasterAlertDetailSheet(alert: a1, allAlerts: [a1, a2])),
          themeMode: ThemeMode.light,
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('disaster_alert_detail_sheet')), findsOneWidget);
      expect(find.textContaining('Bán kính 2.5 km'), findsOneWidget);
      expect(find.byKey(const Key('disaster_open_maps_btn')), findsOneWidget);
      expect(find.byKey(const Key('disaster_report_safe_btn')), findsOneWidget);

      await tester.tap(find.byKey(const Key('detail_alert_switch_1')));
      await tester.pump();
      expect(find.text('Sạt lở sườn dốc B'), findsOneWidget);
    });

    testWidgets('[32D] HazardFeedPage unifies Admin + Community alerts across 3 tabs with 0 overflow in Light & Dark at 360dp/1.3x', (tester) async {
      final provider = AppProvider();
      provider.setDisasterAlertsForTest([
        makeAlert('d-admin-1', 'Cảnh báo ngập lụt Admin 115', distanceKm: 0.6),
      ]);

      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        await tester.pumpWidget(
          wrap(provider, HazardFeedPage(key: ValueKey(mode)), themeMode: mode, textScale: 1.3),
        );
        await tester.pump();

        expect(find.text('Bản tin Cảnh báo Radar'), findsOneWidget);
        expect(find.byKey(const Key('hazard_tab_all')), findsOneWidget);
        expect(find.byKey(const Key('hazard_tab_admin')), findsOneWidget);
        expect(find.byKey(const Key('hazard_tab_community')), findsOneWidget);
        expect(find.text('Cảnh báo ngập lụt Admin 115'), findsOneWidget);
        expect(find.text('600 m'), findsOneWidget);

        // Switch to Community tab (honest empty state, zero hardcoded fake hazards)
        await tester.tap(find.byKey(const Key('hazard_tab_community')));
        await tester.pump();
        expect(find.textContaining('Khu vực xung quanh bạn đang an toàn'), findsOneWidget);
      }
    });

    testWidgets('[32E] CreateHazardSheet renders 1-tap category chips, quick title suggestion & real user GPS', (tester) async {
      final provider = AppProvider();
      provider.setUserForTest(
        User(
          id: 'u-haz-32',
          name: 'Test User',
          email: 'haz32@safesolo.app',
          phoneNumber: '0900112233',
          timerIntervalMinutes: 720,
          currentStatus: 'SAFE',
          quietHoursStart: '22:00',
          quietHoursEnd: '07:00',
          falseAlertGraceMinutes: 15,
          emergencyContacts: const [],
          lastKnownLocation: const AppLocation(lat: 10.8412, lng: 106.8099),
        ),
      );

      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        wrap(provider, const Scaffold(body: CreateHazardSheet()), themeMode: ThemeMode.dark),
      );
      await tester.pump();

      expect(find.byKey(const Key('create_hazard_sheet')), findsOneWidget);
      expect(find.byKey(const Key('create_hazard_gps_pill')), findsOneWidget);
      expect(find.textContaining('10.8412, 106.8099'), findsOneWidget);

      // Select darkRoad chip & tap quick suggestion
      await tester.tap(find.byKey(const Key('hazard_cat_chip_darkRoad')));
      await tester.pump();
      final suggestionFinder = find.byKey(const Key('hazard_quick_suggestion_0'));
      expect(suggestionFinder, findsOneWidget);
      await tester.ensureVisible(suggestionFinder);
      await tester.pump();
      await tester.tap(suggestionFinder);
      await tester.pump();
      final field = tester.widget<TextField>(find.byKey(const Key('create_hazard_title_field')));
      expect(field.controller?.text, 'Đoạn đường mất đèn rất tối');
    });
  });
}
