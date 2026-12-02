import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:safesolo/core/providers/app_provider.dart';
import 'package:safesolo/views/auth/auth_page.dart';
import 'package:safesolo/views/security/security_page.dart';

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

  group('Full Auth Portal & Security Architecture Tests', () {
    testWidgets('Password Tab renders secure fields, eye toggle, trust toggle and recovery link',
        (WidgetTester tester) async {
      final provider = AppProvider();

      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: const MaterialApp(home: AuthPage()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Mật khẩu'));
      await tester.pumpAndSettle();

      expect(find.text('Đăng nhập bằng Mật khẩu'), findsOneWidget);
      expect(find.text('Tin cậy thiết bị này'), findsOneWidget);
      expect(find.text('Quên mật khẩu?'), findsOneWidget);
      expect(find.text('Đăng nhập an toàn'), findsOneWidget);

      // No insecure quick demo presets
      expect(find.text('CHỌN NHANH TÀI KHOẢN TRẢI NGHIỆM'), findsNothing);

      provider.dispose();
    });

    testWidgets('Tapping show/hide password toggles obscureText',
        (WidgetTester tester) async {
      final provider = AppProvider();

      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: const MaterialApp(home: AuthPage()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Mật khẩu'));
      await tester.pumpAndSettle();

      final passwordFinder = find.byWidgetPredicate(
        (widget) => widget is TextField && widget.obscureText == true,
      );
      expect(passwordFinder, findsOneWidget);

      final eyeIconFinder = find.byIcon(Icons.visibility_off_outlined);
      expect(eyeIconFinder, findsOneWidget);
      await tester.tap(eyeIconFinder);
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.visibility_outlined), findsOneWidget);

      provider.dispose();
    });

    testWidgets('Tapping Quên mật khẩu opens Self-service recovery bottom sheet',
        (WidgetTester tester) async {
      final provider = AppProvider();

      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: const MaterialApp(home: AuthPage()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Mật khẩu'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Quên mật khẩu?'));
      await tester.pumpAndSettle();

      expect(find.text('Khôi phục mật khẩu an toàn'), findsOneWidget);
      expect(find.text('Bước 1: Nhập Gmail hoặc SĐT đã đăng ký'), findsOneWidget);
      expect(find.text('Hộp thư Gmail'), findsOneWidget);
      expect(find.text('Gửi mã OTP về Gmail'), findsOneWidget);

      await tester.tap(find.text('Telegram Bot').last);
      await tester.pumpAndSettle();
      expect(find.text('Gửi mã OTP về Telegram'), findsOneWidget);

      provider.dispose();
    });

    testWidgets('Seamless switching syncs Gmail input into Password tab',
        (WidgetTester tester) async {
      final provider = AppProvider();

      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: const MaterialApp(home: AuthPage()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('gmail_email_input')),
        'security.user@gmail.com',
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Mật khẩu'));
      await tester.pumpAndSettle();

      expect(find.text('security.user@gmail.com'), findsOneWidget);

      provider.dispose();
    });

    testWidgets('Server config dialog opens cleanly from top header',
        (WidgetTester tester) async {
      final provider = AppProvider();

      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: const MaterialApp(home: AuthPage()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('auth_server_config_btn')));
      await tester.pumpAndSettle();

      expect(find.text('Cấu hình Máy chủ SafeSolo'), findsOneWidget);
      expect(find.text('Lưu cấu hình'), findsOneWidget);

      provider.dispose();
    });

    testWidgets('SecurityPage renders Active Sessions and Logout other devices button',
        (WidgetTester tester) async {
      final provider = AppProvider();

      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: const MaterialApp(home: SecurityPage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Thiết bị'), findsOneWidget);
      expect(find.text('Tài khoản'), findsOneWidget);
      expect(find.text('Mã PIN'), findsOneWidget);

      expect(find.text('Quản lý thiết bị & Phiên đăng nhập'), findsOneWidget);
      expect(find.text('THIẾT BỊ HIỆN TẠI NÀY'), findsOneWidget);
      expect(find.text('Thiết bị này'), findsOneWidget);
      final logoutButtonFinder = find.text('Đăng xuất khỏi tất cả các thiết bị khác');
      expect(logoutButtonFinder, findsOneWidget);

      await tester.tap(logoutButtonFinder);
      await tester.pumpAndSettle();

      expect(find.text('Đăng xuất thiết bị khác?'), findsOneWidget);
      expect(find.text('Đăng xuất ngay'), findsOneWidget);

      await tester.tap(find.text('Hủy'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Tài khoản'));
      await tester.pumpAndSettle();

      expect(find.text('Mật khẩu tài khoản'), findsOneWidget);
      expect(find.text('Xác thực 2 yếu tố (2FA / MFA)'), findsOneWidget);
      expect(find.text('Chống tấn công Brute-force'), findsOneWidget);
      expect(find.text('Cảnh báo đăng nhập lạ'), findsOneWidget);

      provider.dispose();
    });
  });
}
