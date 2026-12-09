import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:safesolo/core/providers/app_provider.dart';
import 'package:safesolo/services/ghost_mode_service.dart';
import 'package:safesolo/services/secure_credential_store.dart';
import 'package:safesolo/views/security/security_page.dart';
import 'package:safesolo/views/security/widgets/stealth_pin_setup_sheet.dart';
import 'package:safesolo/views/settings/settings_page.dart';
import 'package:safesolo/views/stealth/stealth_page.dart';
import 'package:safesolo/views/vault/vault_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SecureCredentialStore.instance.clearAll();
  });

  AppProvider createSeededProvider({
    String realPin = '',
    String duressPin = '',
    String pinHint = '',
    bool stealthMode = false,
    bool allowBiometricRecovery = true,
    String email = 'minhquan.test@gmail.com',
  }) {
    final provider = AppProvider();
    provider.setUserForTest(
      User(
        id: 'u-nhom49-01',
        name: 'Đoàn Minh Quân',
        email: email,
        phoneNumber: '0901234567',
        timerIntervalMinutes: 720,
        currentStatus: 'SAFE',
        quietHoursStart: '23:00',
        quietHoursEnd: '06:00',
        falseAlertGraceMinutes: 3,
      ),
    );
    provider.security.realPin = realPin;
    provider.security.duressPin = duressPin;
    provider.security.pinHint = pinHint;
    provider.security.stealthMode = stealthMode;
    provider.security.allowBiometricRecovery = allowBiometricRecovery;
    return provider;
  }

  group('Nhóm 49 — Stealth Calculator Custom PIN & Gmail OTP Recovery', () {
    testWidgets('1. StealthPinSetupSheet validates 4-8 digits, confirm mismatch, duress conflict & saves custom PIN with 0 overflow', (tester) async {
      final provider = createSeededProvider();
      addTearDown(provider.dispose);

      final overflowErrors = <FlutterErrorDetails>[];
      final prevOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exceptionAsString().contains('overflowed') ||
            details.exceptionAsString().contains('RenderFlex')) {
          overflowErrors.add(details);
        }
      };
      addTearDown(() => FlutterError.onError = prevOnError);

      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: MaterialApp(
            home: Builder(
              builder: (ctx) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    key: const Key('open_setup_sheet_btn'),
                    onPressed: () => showStealthPinSetupSheet(ctx),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('open_setup_sheet_btn')));
      await tester.pumpAndSettle();

      // Displays masked recovery Gmail
      expect(find.textContaining('mi***@gmail.com'), findsOneWidget);

      // 1a. Reject short PIN (< 4 digits)
      await tester.enterText(find.byKey(const Key('stealth_setup_real_pin')), '12');
      await tester.enterText(find.byKey(const Key('stealth_setup_confirm_pin')), '12');
      await tester.ensureVisible(find.byKey(const Key('stealth_setup_save_btn')));
      await tester.tap(find.byKey(const Key('stealth_setup_save_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('stealth_setup_error_text')), findsOneWidget);
      expect(find.textContaining('4 đến 8 chữ số'), findsWidgets);

      // 1b. Reject confirm mismatch
      await tester.enterText(find.byKey(const Key('stealth_setup_real_pin')), '250899');
      await tester.enterText(find.byKey(const Key('stealth_setup_confirm_pin')), '250800');
      await tester.ensureVisible(find.byKey(const Key('stealth_setup_save_btn')));
      await tester.tap(find.byKey(const Key('stealth_setup_save_btn')));
      await tester.pumpAndSettle();
      expect(find.textContaining('không khớp'), findsOneWidget);

      // 1c. Reject duressPin == realPin
      await tester.enterText(find.byKey(const Key('stealth_setup_confirm_pin')), '250899');
      await tester.enterText(find.byKey(const Key('stealth_setup_duress_pin')), '250899');
      await tester.ensureVisible(find.byKey(const Key('stealth_setup_save_btn')));
      await tester.tap(find.byKey(const Key('stealth_setup_save_btn')));
      await tester.pumpAndSettle();
      expect(find.textContaining('không được trùng'), findsOneWidget);

      // 1d. Valid custom PIN + non-identical duress PIN + safe hint -> saves cleanly!
      await tester.enterText(find.byKey(const Key('stealth_setup_duress_pin')), '778899');
      await tester.enterText(find.byKey(const Key('stealth_setup_pin_hint')), 'Ngày sinh của mẹ');
      await tester.ensureVisible(find.byKey(const Key('stealth_setup_save_btn')));
      await tester.tap(find.byKey(const Key('stealth_setup_save_btn')));
      await tester.pumpAndSettle();

      expect(provider.security.realPin, '250899');
      expect(provider.security.duressPin, '778899');
      expect(provider.security.pinHint, 'Ngày sinh của mẹ');
      expect(provider.security.hasCustomPin, isTrue);
      expect(overflowErrors, isEmpty);
    });

    testWidgets('2. StealthPage removes 1909 default leak, unlocks with custom PIN, triggers Duress silently & opens Gmail/Biometric recovery on long-press', (tester) async {
      final provider = createSeededProvider(
        realPin: '4826',
        duressPin: '9911',
        pinHint: 'Năm tốt nghiệp đại học',
        stealthMode: true,
      );
      addTearDown(provider.dispose);

      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: MaterialApp(
            routes: {
              '/': (_) => const Scaffold(body: Text('HOME_UNLOCKED')),
              '/stealth': (_) => const StealthPage(),
            },
            initialRoute: '/stealth',
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Typing old default '1909' + '=' MUST NOT unlock SafeSolo!
      for (final digit in ['1', '9', '0', '9', '=']) {
        await tester.tap(find.text(digit));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(find.text('HOME_UNLOCKED'), findsNothing);
      expect(provider.security.stealthMode, isTrue);

      // Long-press "Máy tính" header opens unlock dialog WITHOUT any '1909' leak
      await tester.longPress(find.byKey(const Key('stealth_header_title')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.textContaining('1909'),
        ),
        findsNothing,
      );
      expect(find.byKey(const Key('stealth_show_hint_btn')), findsOneWidget);

      // Tap hint reveals user hint (never plaintext PIN)
      await tester.tap(find.byKey(const Key('stealth_show_hint_btn')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Năm tốt nghiệp đại học'), findsOneWidget);
      expect(find.textContaining('4826'), findsNothing);

      // Tap "Quên mật khẩu? Khôi phục qua Gmail / Vân tay" opens recovery sheet
      await tester.tap(find.byKey(const Key('stealth_forgot_pin_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('recovery_send_gmail_otp_btn')), findsOneWidget);
      expect(find.byKey(const Key('recovery_otp_input')), findsOneWidget);
      expect(find.byKey(const Key('recovery_biometric_btn')), findsOneWidget);
      expect(find.textContaining('mi***@gmail.com'), findsOneWidget);

      // Close recovery sheet and unlock with real custom PIN '4826' + '='
      await tester.ensureVisible(find.text('Đóng'));
      await tester.tap(find.text('Đóng'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('C'));
      await tester.pump();

      for (final digit in ['4', '8', '2', '6', '=']) {
        await tester.tap(find.text(digit));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(find.text('HOME_UNLOCKED'), findsOneWidget);
      expect(provider.security.stealthMode, isFalse);
    });

    testWidgets('3. SettingsPage intercepts enabling Stealth Mode without custom PIN and opens StealthPinSetupSheet', (tester) async {
      final provider = createSeededProvider(realPin: '', stealthMode: false);
      addTearDown(provider.dispose);

      tester.view.physicalSize = const Size(392, 825);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: MaterialApp(
            routes: {
              '/stealth': (_) => const StealthPage(),
            },
            home: const SettingsPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Scroll down to find the new Stealth PIN tile & Stealth Mode switch
      final switchFinder = find.byKey(const Key('settings_stealth_mode_switch'));
      await tester.scrollUntilVisible(
        switchFinder,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('settings_stealth_pin_tile')), findsOneWidget);
      expect(switchFinder, findsOneWidget);

      // Tapping the switch when no custom PIN exists must open StealthPinSetupSheet
      await tester.tap(find.descendant(of: switchFinder, matching: find.byType(Switch)));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('stealth_setup_real_pin')), findsOneWidget);
      expect(find.byKey(const Key('stealth_setup_confirm_pin')), findsOneWidget);
      expect(provider.security.stealthMode, isFalse);
    });

    testWidgets('4. SecurityPage Tab 3 (Mã PIN) and VaultPage integrate custom PIN & Gmail recovery cleanly (0 overflow)', (tester) async {
      final provider = createSeededProvider(
        realPin: '5678',
        pinHint: 'Mã cửa cũ',
      );
      addTearDown(provider.dispose);

      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      // 4a. SecurityPage Tab 3
      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: const MaterialApp(home: SecurityPage()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Mã PIN'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('security_setup_pin_btn')), findsOneWidget);
      expect(find.byKey(const Key('security_recover_pin_btn')), findsOneWidget);
      expect(find.textContaining('mi***@gmail.com'), findsOneWidget);
      expect(find.textContaining('Mã cửa cũ'), findsOneWidget);

      // 4b. VaultPage unlock dialog rejects '1909', shows Gmail recovery & biometric button, unlocks with '5678'
      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: const MaterialApp(home: VaultPage()),
        ),
      );
      await tester.pumpAndSettle();

      // Tap "Mở" button in VaultPage AppBar
      await tester.tap(find.widgetWithText(TextButton, 'Mở'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('vault_unlock_pin_input')), findsOneWidget);
      expect(find.byKey(const Key('vault_forgot_pin_btn')), findsOneWidget);
      expect(find.byKey(const Key('vault_biometric_unlock_btn')), findsOneWidget);

      await tester.enterText(find.byKey(const Key('vault_unlock_pin_input')), '1909');
      await tester.tap(find.byKey(const Key('vault_unlock_submit_btn')));
      await tester.pumpAndSettle();
      expect(find.text('Mã PIN không đúng.'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('vault_unlock_pin_input')), '5678');
      await tester.tap(find.byKey(const Key('vault_unlock_submit_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('vault_unlock_pin_input')), findsNothing);
    });

    testWidgets('5. StealthPage unlocks with all-zero PIN 0000, leading-zero PIN 0123, backspace & Duress 0009 while keeping authentic calculator display', (tester) async {
      tester.view.physicalSize = const Size(392, 825);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      Future<void> tapKey(String key) async {
        if (key == '⌫') {
          await tester.tap(find.byIcon(Icons.backspace_outlined));
        } else {
          await tester.tap(find.descendant(of: find.byType(GridView), matching: find.text(key)));
        }
        await tester.pump();
      }

      // 5a. All-zero PIN "0000" unlocks directly from keypad while display stays "0"
      final providerZero = createSeededProvider(realPin: '0000', duressPin: '0009', stealthMode: true);
      addTearDown(providerZero.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: providerZero,
          child: MaterialApp(
            initialRoute: '/stealth',
            routes: {
              '/': (_) => const Scaffold(body: Text('HOME_UNLOCKED_ZERO')),
              '/stealth': (_) => const StealthPage(),
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Normal arithmetic 00 + 5 = 5 still works cleanly and doesn't misfire PIN
      for (final k in ['0', '0', '+', '5', '=']) {
        await tapKey(k);
      }
      expect(find.text('HOME_UNLOCKED_ZERO'), findsNothing);
      expect(find.descendant(of: find.byType(SingleChildScrollView), matching: find.text('5')), findsOneWidget);

      // Leading-zero Duress PIN "0009" keeps stealth screen active & resets display to "0"
      for (final k in ['0', '0', '0', '9', '=']) {
        await tapKey(k);
      }
      await tester.pump(const Duration(seconds: 3));
      GhostModeService.instance.stopGhostMode();
      expect(find.text('HOME_UNLOCKED_ZERO'), findsNothing);
      expect(providerZero.security.stealthMode, isTrue);

      // Mistype "0", "0", "1", backspace "⌫", then "0", "0", "=" -> matches "0000" & unlocks!
      for (final k in ['0', '0', '1', '⌫', '0', '0']) {
        await tapKey(k);
      }
      expect(find.descendant(of: find.byType(SingleChildScrollView), matching: find.text('0')), findsOneWidget);
      await tapKey('=');
      await tester.pumpAndSettle();
      expect(find.text('HOME_UNLOCKED_ZERO'), findsOneWidget);
      expect(providerZero.security.stealthMode, isFalse);
    });

    testWidgets('6. StealthPage unlocks directly with leading-zero mixed PIN 0123', (tester) async {
      tester.view.physicalSize = const Size(392, 825);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final providerLead = createSeededProvider(realPin: '0123', stealthMode: true);
      addTearDown(providerLead.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: providerLead,
          child: MaterialApp(
            key: const ValueKey('app_0123'),
            initialRoute: '/stealth',
            routes: {
              '/': (_) => const Scaffold(body: Text('HOME_UNLOCKED_0123')),
              '/stealth': (_) => const StealthPage(),
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      for (final k in ['0', '1', '2', '3', '=']) {
        await tester.tap(find.descendant(of: find.byType(GridView), matching: find.text(k)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(find.text('HOME_UNLOCKED_0123'), findsOneWidget);
      expect(providerLead.security.stealthMode, isFalse);
    });
  });
}
