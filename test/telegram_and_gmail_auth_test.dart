import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:safesolo/core/providers/app_provider.dart';
import 'package:safesolo/views/auth/auth_page.dart';
import 'package:safesolo/views/auth/widgets/otp_pin_field.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'safesolo_state_v3': jsonEncode({
        'onboarded': false,
        'permissionsGranted': true,
        'streak': 0,
        'highContrast': false,
        'medical': <String, dynamic>{},
        'automation': <String, dynamic>{},
        'security': <String, dynamic>{},
        'badges': <String>[],
        'circlePosts': <Map<String, dynamic>>[],
        'chatThreads': <Map<String, dynamic>>[],
      }),
    });
  });

  Widget buildTestWidget({AppProvider? provider}) {
    return ChangeNotifierProvider<AppProvider>.value(
      value: provider ?? AppProvider(),
      child: const MaterialApp(
        home: AuthPage(),
      ),
    );
  }

  group('Secure Gmail & Telegram Auth UI + Zero-Bypass Tests', () {
    testWidgets('Renders Gmail (default), Mật khẩu, Telegram method pills', (WidgetTester tester) async {
      final provider = AppProvider();
      await tester.pumpWidget(buildTestWidget(provider: provider));
      await tester.pumpAndSettle();

      expect(find.text('Gmail'), findsOneWidget);
      expect(find.text('Mật khẩu'), findsOneWidget);
      expect(find.text('Telegram'), findsOneWidget);
      expect(find.text('Gửi mã OTP 6 số về Gmail'), findsOneWidget);

      provider.dispose();
    });

    testWidgets('Switching to Telegram tab renders @SFESOLOBot QR + OTP form', (WidgetTester tester) async {
      final provider = AppProvider();
      await tester.pumpWidget(buildTestWidget(provider: provider));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Telegram'));
      await tester.pumpAndSettle();

      expect(find.text('Đăng nhập qua @SFESOLOBot'), findsOneWidget);
      expect(find.byKey(const Key('telegram_1tap_login_btn')), findsOneWidget);
      expect(find.byKey(const Key('telegram_scan_bot_qr_btn')), findsOneWidget);

      // Mở rộng mục nhập tên Telegram / SĐT nhận mã 6 số
      await tester.tap(find.text('Hoặc nhập tên Telegram / SĐT nhận mã 6 số'));
      await tester.pumpAndSettle();
      expect(find.text('Gửi mã xác minh 6 số qua Telegram'), findsOneWidget);

      provider.dispose();
    });

    testWidgets('OtpPinField auto-distributes pasted 6-digit code and fires onCompleted',
        (WidgetTester tester) async {
      String? completed;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: OtpPinField(
                onCompleted: (val) => completed = val,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('otp_box_0')), '482910');
      await tester.pumpAndSettle();

      expect(completed, '482910');
    });

    testWidgets('AppProvider verifyGmailOtp NEVER falls back to fake offline user when unverified',
        (WidgetTester tester) async {
      final provider = AppProvider();
      await tester.pumpWidget(buildTestWidget(provider: provider));
      await tester.pumpAndSettle();

      await tester.runAsync(() async {
        await expectLater(
          provider.verifyGmailOtp(
            email: 'unverified.attack@gmail.com',
            otp: '000000',
          ),
          throwsA(anything),
        );
      });
      expect(provider.user, isNull);

      provider.dispose();
    });
  });
}
