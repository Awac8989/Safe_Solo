import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:safesolo/core/providers/app_provider.dart';
import 'package:safesolo/views/auth/auth_page.dart';
import 'package:safesolo/views/auth/profile_setup_page.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'safesolo_state_v3': jsonEncode({
        'onboarded': true,
        'permissionsGranted': false,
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

  group('Redesigned Secure Gmail Auth Portal & Profile Setup Tests', () {
    testWidgets('Gmail-first portal renders cleanly with zero fake mock bypass buttons',
        (WidgetTester tester) async {
      final provider = AppProvider();

      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: const MaterialApp(home: AuthPage()),
        ),
      );
      await tester.pumpAndSettle();

      // Default tab is Gmail with secure OTP
      expect(find.text('Đăng nhập bằng Gmail'), findsOneWidget);
      expect(find.text('Gửi mã OTP 6 số về Gmail'), findsOneWidget);
      expect(find.text('Tin cậy thiết bị này'), findsOneWidget);

      // Fake unverified bypasses & mock buttons must NOT exist
      expect(find.text('Apple ID'), findsNothing);
      expect(find.text('Microsoft'), findsNothing);
      expect(find.text('Chọn tài khoản để tiếp tục với SafeSolo'), findsNothing);
      expect(find.text('CHỌN NHANH TÀI KHOẢN TRẢI NGHIỆM'), findsNothing);

      provider.dispose();
    });

    testWidgets('Smart @gmail.com quick-fill chip appears while typing username',
        (WidgetTester tester) async {
      final provider = AppProvider();

      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: const MaterialApp(home: AuthPage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('google_one_tap_btn')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('gmail_email_input')));
      await tester.enterText(find.byKey(const Key('gmail_email_input')), 'minhquan');
      await tester.pumpAndSettle();

      expect(find.text('minhquan@gmail.com'), findsOneWidget);
      await tester.ensureVisible(find.text('minhquan@gmail.com'));
      await tester.tap(find.text('minhquan@gmail.com'));
      await tester.pumpAndSettle();

      final field = tester.widget<TextField>(find.byKey(const Key('gmail_email_input')));
      expect(field.controller?.text, 'minhquan@gmail.com');

      provider.dispose();
    });

    testWidgets('Invalid Gmail shows friendly validation error before network call',
        (WidgetTester tester) async {
      final provider = AppProvider();

      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: const MaterialApp(home: AuthPage()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('gmail_email_input')));
      await tester.enterText(find.byKey(const Key('gmail_email_input')), 'not-an-email');
      await tester.ensureVisible(find.byKey(const Key('gmail_send_otp_btn')));
      await tester.tap(find.byKey(const Key('gmail_send_otp_btn')));
      await tester.pumpAndSettle();

      expect(find.textContaining('Vui lòng nhập địa chỉ Gmail hợp lệ'), findsOneWidget);

      provider.dispose();
    });

    testWidgets('Trusted device card appears when a trusted Gmail session is saved on device',
        (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({
        'safesolo_state_v3': jsonEncode({
          'onboarded': true,
          'permissionsGranted': false,
          'streak': 0,
          'highContrast': false,
          'medical': <String, dynamic>{},
          'automation': <String, dynamic>{},
          'security': <String, dynamic>{},
          'badges': <String>[],
          'circlePosts': <Map<String, dynamic>>[],
          'chatThreads': <Map<String, dynamic>>[],
        }),
        'safesolo_auth_portal_prefs_v1': jsonEncode({
          'recentGmails': ['minhquandoan66@gmail.com'],
          'trustedDevice': {
            'email': 'minhquandoan66@gmail.com',
            'name': 'Doan Minh Quan',
            'deviceId': 'android_a53_test',
            'deviceName': 'Samsung SM-A536E',
            'trustedDeviceToken': 'abcdef1234567890abcdef1234567890',
          },
        }),
      });

      final provider = AppProvider();
      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: const MaterialApp(home: AuthPage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Thiết bị tin cậy'), findsOneWidget);
      expect(find.text('Doan Minh Quan'), findsOneWidget);
      expect(find.text('Mở khóa nhanh bằng Vân tay / Khuôn mặt'), findsOneWidget);

      provider.dispose();
    });

    testWidgets('ProfileSetupPage completes safety profile for new Gmail users',
        (WidgetTester tester) async {
      final provider = AppProvider();

      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: const MaterialApp(home: ProfileSetupPage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Thiết lập Hồ sơ An toàn'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Họ và tên *'),
        'Nguyễn Văn An',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Số điện thoại của bạn *'),
        '0912345678',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Tên người thân / Người giám hộ *'),
        'Mẹ Lan',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Số điện thoại khẩn cấp *'),
        '0987654321',
      );

      await tester.dragUntilVisible(
        find.text('Hoàn tất hồ sơ & Vào SafeSolo'),
        find.byType(ListView),
        const Offset(0, -300),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Hoàn tất hồ sơ & Vào SafeSolo'));
      await tester.pumpAndSettle();

      expect(provider.hasCompletedProfile, isTrue);
      expect(provider.user!.phoneNumber, '0912345678');
      expect(provider.user!.emergencyContacts.first.name, 'Mẹ Lan');

      provider.dispose();
    });
  });
}
