import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:safesolo/core/providers/app_provider.dart';
import 'package:safesolo/views/achievements/achievements_page.dart';
import 'package:safesolo/views/auth/auth_page.dart';
import 'package:safesolo/views/home/home_page.dart';
import 'package:safesolo/views/medical/drug_shield_page.dart';
import 'package:safesolo/views/medical/medical_page.dart';
import 'package:safesolo/views/settings/app_user_guide_page.dart';
import 'package:safesolo/views/settings/settings_page.dart';
import 'package:safesolo/views/settings/widgets/telegram_hub_sheet.dart';
import 'package:safesolo/views/vault/vault_page.dart';
import 'package:safesolo/views/wear_os/wear_os_watch_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  AppProvider buildSeededProvider() {
    final p = AppProvider();
    p.setUserForTest(
      User(
        id: 'audit-user-01',
        name: 'Nguyễn Thị Lan Anh',
        email: 'lananh@safesolo.app',
        phoneNumber: '0912345678',
        timerIntervalMinutes: 720,
        currentStatus: 'SAFE',
        quietHoursStart: '23:00',
        quietHoursEnd: '06:00',
        falseAlertGraceMinutes: 3,
        emergencyContacts: const [
          EmergencyContact(
            name: 'Nguyễn Văn Minh',
            phone: '0987654321',
            relation: 'Con trai',
          ),
        ],
      ),
    );
    return p;
  }

  Future<void> pumpAndAssertNoOverflow(
    WidgetTester tester, {
    required Widget child,
    required AppProvider provider,
    required Brightness brightness,
    Size size = const Size(360, 800),
    double textScale = 1.3,
  }) async {
    final capturedErrors = <FlutterErrorDetails>[];
    final prevOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      capturedErrors.add(details);
    };

    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;

    try {
      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: MaterialApp(
            theme: brightness == Brightness.dark
                ? ThemeData.dark(useMaterial3: true)
                : ThemeData.light(useMaterial3: true),
            builder: (ctx, w) => MediaQuery(
              data: MediaQuery.of(ctx).copyWith(textScaler: TextScaler.linear(textScale)),
              child: w!,
            ),
            home: child,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 350));

      final overflowErrors = capturedErrors
          .where((e) => e.exceptionAsString().contains('overflowed') || e.exceptionAsString().contains('RenderFlex'))
          .toList();
      expect(
        overflowErrors,
        isEmpty,
        reason:
            'Detected RenderFlex overflow in ${child.runtimeType} ($brightness @ ${size.width.toInt()}x${size.height.toInt()} ${textScale}x): ${overflowErrors.map((e) => e.exceptionAsString()).join(" | ")}',
      );
    } finally {
      FlutterError.onError = prevOnError;
      tester.view.reset();
    }
  }

  group('Nhóm 43 — Master UX/UI Zero-Overflow & Plain-Vietnamese Language Audit', () {
    test('43.1 Plain-Vietnamese Zero-Jargon Gate across 12 end-user Flutter screens', () {
      const endUserFiles = [
        'lib/views/auth/auth_page.dart',
        'lib/views/auth/profile_setup_page.dart',
        'lib/views/settings/settings_page.dart',
        'lib/views/settings/widgets/telegram_hub_sheet.dart',
        'lib/views/medical/medical_page.dart',
        'lib/views/medical/drug_shield_page.dart',
        'lib/views/medical/lockscreen_medical_card_page.dart',
        'lib/views/home/widgets/smart_wellness_insight_card.dart',
        'lib/views/home/widgets/widget_gallery_sheet.dart',
        'lib/views/vault/vault_page.dart',
        'lib/views/achievements/achievements_page.dart',
        'lib/views/emergency/safepoints_map_page.dart',
      ];

      final bannedPatterns = <RegExp>[
        RegExp(r'HMAC-SHA256', caseSensitive: false),
        RegExp(r'AES-256'),
        RegExp(r'MÃ TOTP|TOTP 300|TOTP \(300S\)', caseSensitive: false),
        RegExp(r'DEAD-MAN SWITCH|Dead-man Switch|Chu kỳ Dead-Man|12h Dead-Man'),
        RegExp(r'Gmail SMTP'),
        RegExp(r'Brute-force', caseSensitive: false),
        RegExp(r'JWT & AES-256'),
        RegExp(r'PR-AUC|Z-Score|K-Means|DBSCAN'),
        RegExp(r'DrugShield'),
      ];

      final stringLiteralRx = RegExp(r'''(['"])((?:\\.|(?!\1).)*)\1''');
      final violations = <String>[];
      for (final relPath in endUserFiles) {
        final file = File(relPath);
        expect(file.existsSync(), isTrue, reason: 'Missing file $relPath');
        final lines = file.readAsLinesSync();
        for (int i = 0; i < lines.length; i++) {
          final line = lines[i];
          if (line.trimLeft().startsWith('//') || line.trimLeft().startsWith('import ')) continue;
          for (final match in stringLiteralRx.allMatches(line)) {
            final literalText = match.group(2) ?? '';
            for (final rx in bannedPatterns) {
              if (rx.hasMatch(literalText)) {
                violations.add('$relPath:${i + 1} matched ${rx.pattern} -> "$literalText"');
              }
            }
          }
        }
      }

      expect(
        violations,
        isEmpty,
        reason: 'Found technical jargon visible to end users:\n${violations.join('\n')}',
      );
    });

    testWidgets('43.2 AuthPage (Login + Register + Telegram Tab) renders 0 overflow at 360x800 @ 1.3x Light & Dark', (tester) async {
      for (final b in [Brightness.light, Brightness.dark]) {
        final provider = AppProvider();
        await pumpAndAssertNoOverflow(
          tester,
          child: AuthPage(key: ValueKey(b)),
          provider: provider,
          brightness: b,
        );
        // Tap Password tab
        await tester.tap(find.text('Mật khẩu'));
        await tester.pump(const Duration(milliseconds: 200));
        // Tap Telegram tab
        await tester.tap(find.text('Telegram'));
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byKey(const Key('telegram_1tap_login_btn')), findsOneWidget);
        // Switch to Register portal
        await tester.tap(find.text('ĐĂNG KÝ TÀI KHOẢN'));
        await tester.pump(const Duration(milliseconds: 200));
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('43.3 Core Mobile Screens (Home, Settings, Medical, DrugShield, Vault, Achievements, Guide, TelegramHub) 0 overflow at 360x800 @ 1.3x Light & Dark', (tester) async {
      final provider = buildSeededProvider();
      final screens = <Widget>[
        const HomePage(),
        const SettingsPage(),
        const MedicalPage(),
        const DrugShieldPage(),
        const VaultPage(),
        const AchievementsPage(),
        const AppUserGuidePage(),
        const Scaffold(
          body: TelegramHubSheet(
            autoLoad: false,
            initialStatus: {
              'connected': true,
              'botUsername': 'SFESOLOBot',
              'telegramChatId': '11223344',
              'telegramUsername': 'lan_anh',
            },
          ),
        ),
      ];

      for (final screen in screens) {
        for (final b in [Brightness.light, Brightness.dark]) {
          await pumpAndAssertNoOverflow(
            tester,
            child: screen,
            provider: provider,
            brightness: b,
          );
        }
      }
    });

    testWidgets('43.4 Galaxy Watch 5 (WearOsWatchPage) renders 0 overflow at 192x192dp @ 1.15x', (tester) async {
      final provider = buildSeededProvider();
      await pumpAndAssertNoOverflow(
        tester,
        child: const WearOsWatchPage(),
        provider: provider,
        brightness: Brightness.dark,
        size: const Size(192, 192),
        textScale: 1.15,
      );
    });
  });
}
