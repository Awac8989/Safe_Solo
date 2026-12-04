import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:safesolo/core/app_theme.dart';
import 'package:safesolo/core/providers/app_provider.dart';
import 'package:safesolo/core/widgets/main_navigation.dart';
import 'package:safesolo/services/ai_solocare_service.dart';
import 'package:safesolo/views/emergency/solocare_ai_sheet.dart';
import 'package:safesolo/views/emergency/widgets/solocare_markdown_text.dart';
import 'package:safesolo/views/home/home_page.dart';
import 'package:safesolo/views/settings/settings_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  User buildSampleUser() => User(
        id: 'nhom30-user-1',
        name: 'Nguyễn Minh An',
        email: 'an@safesolo.app',
        phoneNumber: '0901234567',
        timerIntervalMinutes: 1440, // 24h
        currentStatus: 'SAFE',
        quietHoursStart: '22:00',
        quietHoursEnd: '07:00',
        falseAlertGraceMinutes: 15,
        emergencyContacts: const [],
      );

  Widget wrap(AppProvider provider, Widget child, {bool dark = false, double textScale = 1.0}) {
    return ChangeNotifierProvider<AppProvider>.value(
      value: provider,
      child: MaterialApp(
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: dark ? ThemeMode.dark : ThemeMode.light,
        builder: (context, widget) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
          child: widget!,
        ),
        home: child,
      ),
    );
  }

  group('Nhóm 30 — Settings Consolidation & SoloCare AI 3.0', () {
    testWidgets('[30A] HomePage removes scattered ringtone/settings/widget clutter & adds AI header button',
        (tester) async {
      final provider = AppProvider()..setUserForTest(buildSampleUser());
      await tester.binding.setSurfaceSize(const Size(392, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(wrap(provider, const HomePage()));
      await tester.pump(const Duration(milliseconds: 200));

      // Header has sleek AI button instead of ringtone + duplicate account icon
      expect(find.byKey(const Key('home_header_ai_btn')), findsOneWidget);
      expect(find.byIcon(Icons.music_note_rounded), findsNothing);
      expect(find.byIcon(Icons.account_circle_outlined), findsNothing);

      // Scattered pills and widget sync card are gone from Home
      expect(find.textContaining('Nhạc điểm danh:'), findsNothing);
      expect(find.textContaining('Lịch cố định:'), findsNothing);
      expect(find.text('Tiện ích Màn hình chính'), findsNothing);
    });

    testWidgets('[30B] SettingsPage search, Bento Grid 2x2, Ringtone & Widget sheets work cleanly in Light & Dark 360dp',
        (tester) async {
      final provider = AppProvider()..setUserForTest(buildSampleUser());
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // Light mode + large textScale 1.3x -> zero RenderFlex overflow
      await tester.pumpWidget(wrap(provider, const SettingsPage(), dark: false, textScale: 1.3));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);

      expect(find.byKey(const Key('settings_search_field')), findsOneWidget);
      expect(find.byKey(const Key('settings_bento_grid')), findsOneWidget);
      expect(find.byKey(const Key('settings_header_ai_btn')), findsOneWidget);

      // Diacritic-insensitive search for "nhac chuong"
      await tester.enterText(find.byKey(const Key('settings_search_field')), 'nhac chuong');
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.textContaining('Nhạc chuông'), findsWidgets);

      // Clear search and test Dark mode 360dp zero overflow
      await tester.enterText(find.byKey(const Key('settings_search_field')), '');
      await tester.pump(const Duration(milliseconds: 150));

      await tester.pumpWidget(wrap(provider, const SettingsPage(), dark: true, textScale: 1.3));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);

      // Search for Home screen shortcut (supports 'widget' keyword alias) and open sheet
      await tester.enterText(find.byKey(const Key('settings_search_field')), 'widget');
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byKey(const Key('settings_home_widget_tile')), findsOneWidget);
      await tester.tap(find.byKey(const Key('settings_home_widget_tile')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('Tiện ích ngoài màn hình chính'), findsWidgets);
    });

    test('[30C] SoloCareAiService DrugShield multi-class conflicts & deterministic action matcher', () {
      final provider = AppProvider()..setUserForTest(buildSampleUser());
      provider.medical.allergies = 'Penicillin';
      provider.medical.conditions = 'Hen suyễn, loét dạ dày';

      final svc = SoloCareAiService.instance;

      // Cross-reactivity Penicillin -> Amoxicillin
      expect(
        svc.checkAllergyAndDrugConflict('Tôi uống Amoxicillin 500mg được không?', provider),
        contains('DỊ ỨNG CHÉO'),
      );

      // NSAID + Dengue red warning
      expect(
        svc.checkAllergyAndDrugConflict('Sốt xuất huyết uống Ibuprofen được không?', provider),
        contains('Sốt xuất huyết'),
      );

      // Beta-blocker + Asthma warning
      expect(
        svc.checkAllergyAndDrugConflict('Có uống Propranolol được không?', provider),
        contains('Hen suyễn'),
      );

      // Deterministic actions (with & without Vietnamese diacritics)
      final ringtoneActions = svc.inferOfflineActions('doi nhac chuong diem danh', provider);
      expect(ringtoneActions.any((a) => a.type == 'OPEN_RINGTONE_SETTINGS'), isTrue);

      final graceActions = svc.inferOfflineActions('Đổi chu kỳ điểm danh sang 12 giờ', provider);
      expect(graceActions.any((a) => a.type == 'SET_GRACE_HOURS' && a.params['hours'] == 12), isTrue);

      final checkinActions = svc.inferOfflineActions('Điểm danh an toàn giúp mình ngay', provider);
      expect(checkinActions.any((a) => a.type == 'CHECK_IN_NOW'), isTrue);
    });

    testWidgets('[30D] SoloCareMarkdownText renders bold/bullets with zero raw ** tokens', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SoloCareMarkdownText(
              text: '### Hướng dẫn nhanh\n- Bước **quan trọng** 1\n- Dùng `NaCl 0.9%` rửa nhẹ',
              baseStyle: TextStyle(color: Colors.black, fontSize: 14),
            ),
          ),
        ),
      );
      await tester.pump();

      final selectable = tester.widget<SelectableText>(find.byType(SelectableText));
      final renderedPlain = selectable.textSpan!.toPlainText();
      expect(renderedPlain, isNot(contains('**')));
      expect(renderedPlain, isNot(contains('###')));
      expect(renderedPlain, contains('Hướng dẫn nhanh'));
      expect(renderedPlain, contains('quan trọng'));
      expect(renderedPlain, contains('NaCl 0.9%'));
    });

    testWidgets('[30E] SoloCareAiSheet renders Light adaptive UI, executes real Action Cards & guards CALL_115',
        (tester) async {
      final provider = AppProvider()..setUserForTest(buildSampleUser());
      await tester.binding.setSurfaceSize(const Size(412, 920));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        wrap(
          provider,
          const Scaffold(body: SoloCareAiSheet(initialMode: SoloCareMode.copilot)),
          dark: false,
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));

      // 4 mode tabs + voice mic + auto-speak toggle
      expect(find.byKey(const Key('solocare_mode_copilot')), findsOneWidget);
      expect(find.byKey(const Key('solocare_voice_input_btn')), findsOneWidget);
      expect(find.byKey(const Key('solocare_autospeak_btn')), findsOneWidget);

      // 1. Real action: SET_GRACE_HOURS -> 12h
      await tester.enterText(
        find.byKey(const Key('solocare_input_field')),
        'Đổi chu kỳ điểm danh sang 12 giờ',
      );
      await tester.tap(find.byKey(const Key('solocare_send_btn')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      final graceBtn = find.byKey(const Key('solocare_action_set_grace_hours'));
      expect(graceBtn, findsOneWidget);
      await tester.ensureVisible(graceBtn);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tap(graceBtn);
      await tester.pump(const Duration(milliseconds: 200));
      expect(provider.graceHours, 12);

      // 2. Real action: TOGGLE_DARK_MODE -> true
      await tester.enterText(
        find.byKey(const Key('solocare_input_field')),
        'Bật chế độ tối giúp mình',
      );
      await tester.tap(find.byKey(const Key('solocare_send_btn')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 350));

      final chatList = find.byWidgetPredicate(
        (w) => w is ListView && w.scrollDirection == Axis.vertical,
      );
      await tester.drag(chatList, const Offset(0, -450));
      await tester.pump(const Duration(milliseconds: 250));

      final darkBtn = find.byKey(const Key('solocare_action_toggle_dark_mode'));
      expect(darkBtn, findsOneWidget);
      await tester.ensureVisible(darkBtn);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tap(darkBtn);
      await tester.pump(const Duration(milliseconds: 200));
      expect(provider.isDarkMode, isTrue);

      // 3. Safety confirmation guard: CALL_115 MUST show confirmation dialog
      await tester.enterText(
        find.byKey(const Key('solocare_input_field')),
        'Tôi bị khó thở và đau thắt ngực dữ dội',
      );
      await tester.tap(find.byKey(const Key('solocare_send_btn')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 350));

      await tester.drag(chatList, const Offset(0, -550));
      await tester.pump(const Duration(milliseconds: 250));

      final callBtn = find.byKey(const Key('solocare_action_call_115'));
      expect(callBtn, findsOneWidget);
      await tester.ensureVisible(callBtn);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tap(callBtn);
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byKey(const Key('solocare_confirm_115_dialog')), findsOneWidget);
      await tester.tap(find.text('Hủy'));
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('[30F] SoloCareFloatingOrb displays on MainNavigation and hides when disabled in Settings',
        (tester) async {
      final provider = AppProvider()..setUserForTest(buildSampleUser());
      await tester.binding.setSurfaceSize(const Size(392, 840));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(wrap(provider, const MainNavigation()));
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.byKey(const Key('solocare_floating_orb')), findsOneWidget);

      await provider.setAiFloatingOrbEnabled(false);
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byKey(const Key('solocare_floating_orb')), findsNothing);
    });
  });
}
