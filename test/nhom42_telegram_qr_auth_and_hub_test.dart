import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:safesolo/core/providers/app_provider.dart';
import 'package:safesolo/views/auth/auth_page.dart';
import 'package:safesolo/views/friends/universal_qr_scanner_screen.dart';
import 'package:safesolo/views/settings/widgets/telegram_hub_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Nhóm 42 — Telegram Super-Bot 3.0 QR Router & UI Verification', () {
    test('SafeSoloQrRouter classifies Telegram Link/Login QR URIs and raw tokens', () {
      final linkQr = SafeSoloQrRouter.classify(
        'safesolo://tg-link?token=tgqr_0123456789abcdef_deadbeef',
      );
      expect(linkQr.kind, SafeSoloQrKind.telegramQrAuth);

      final loginQr = SafeSoloQrRouter.classify(
        'safesolo://tg-login?token=tgqr_fedcba9876543210_12345678',
      );
      expect(loginQr.kind, SafeSoloQrKind.telegramQrAuth);

      final rawToken = SafeSoloQrRouter.classify('tgqr_aabbccddeeff0011_99887766');
      expect(rawToken.kind, SafeSoloQrKind.telegramQrAuth);

      // Existing QR formats still classify identically
      expect(
        SafeSoloQrRouter.classify('safesolo://watch-pair?code=123456').kind,
        SafeSoloQrKind.watchPair,
      );
      expect(
        SafeSoloQrRouter.classify('SS-843958').kind,
        SafeSoloQrKind.connectFriend,
      );
    });

    testWidgets('AuthPage Telegram Tab renders QR 1-tap & Scan Bot QR cleanly at 360x800 @ 1.3x', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final provider = AppProvider();
      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: MaterialApp(
            theme: ThemeData.light(useMaterial3: true),
            builder: (ctx, child) => MediaQuery(
              data: MediaQuery.of(ctx).copyWith(textScaler: const TextScaler.linear(1.3)),
              child: child!,
            ),
            home: const AuthPage(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));

      // Switch to Telegram tab
      final tgTab = find.text('Telegram');
      expect(tgTab, findsWidgets);
      await tester.tap(tgTab.first);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('telegram_1tap_login_btn')), findsOneWidget);
      expect(find.byKey(const Key('telegram_scan_bot_qr_btn')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('TelegramHubSheet renders Connected 8-switch notification panel & Disconnected QR cleanly (Light & Dark)', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final provider = AppProvider();

      // 1. Connected mode (Dark Theme @ 1.3x)
      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: MaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            builder: (ctx, child) => MediaQuery(
              data: MediaQuery.of(ctx).copyWith(textScaler: const TextScaler.linear(1.3)),
              child: child!,
            ),
            home: const Scaffold(
              body: TelegramHubSheet(
                autoLoad: false,
                initialStatus: {
                  'connected': true,
                  'botUsername': 'SFESOLOBot',
                  'telegramChatId': '77889900',
                  'telegramUsername': 'quan_safe',
                  'quietHoursStart': '23:00',
                  'quietHoursEnd': '06:00',
                  'notificationPrefs': {
                    'enabled': true,
                    'checkinReminders': true,
                    'medicationReminders': true,
                    'journeyAlerts': true,
                    'securityAlerts': true,
                    'batteryAndWatchAlerts': true,
                    'hazardAlerts': true,
                    'familyPings': true,
                    'respectQuietHours': true,
                  },
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Đã kết nối @quan_safe'), findsOneWidget);
      expect(find.text('Nhắc uống thuốc hằng ngày'), findsOneWidget);
      expect(find.text('Cảnh báo đăng nhập & bảo mật'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 2. Disconnected mode (Light Theme @ 1.3x)
      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: MaterialApp(
            theme: ThemeData.light(useMaterial3: true),
            builder: (ctx, child) => MediaQuery(
              data: MediaQuery.of(ctx).copyWith(textScaler: const TextScaler.linear(1.3)),
              child: child!,
            ),
            home: const Scaffold(
              body: TelegramHubSheet(
                autoLoad: false,
                initialStatus: {
                  'connected': false,
                  'botUsername': 'SFESOLOBot',
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('telegram_hub_scan_bot_qr_btn')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
