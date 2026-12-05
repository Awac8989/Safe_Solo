import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:safesolo/core/app_theme.dart';
import 'package:safesolo/core/providers/app_provider.dart';
import 'package:safesolo/views/auth/auth_page.dart';
import 'package:safesolo/views/auth/profile_setup_page.dart';
import 'package:safesolo/views/home/home_page.dart';

AppProvider _makeProvider({
  bool isDark = false,
  String bloodType = 'UNKNOWN',
  bool withEmergencyContact = false,
}) {
  final p = AppProvider();
  p.setUserForTest(
    User(
      id: 'u_nhom45_1',
      name: 'Đoàn Minh Quân',
      email: 'quan@gmail.com',
      phoneNumber: '0908889999',
      timerIntervalMinutes: 720,
      currentStatus: 'SAFE',
      quietHoursStart: '23:00',
      quietHoursEnd: '06:00',
      falseAlertGraceMinutes: 3,
      isProfileSetup: true,
      emergencyContacts: withEmergencyContact
          ? const [EmergencyContact(name: 'Mẹ Lan', phone: '0912345678', relation: 'Bố / Mẹ')]
          : const [],
    ),
  );
  p.setMedicalForTest(
    MedicalId(
      fullName: 'Đoàn Minh Quân',
      bloodType: bloodType,
    ),
  );
  if (isDark) p.setDarkMode(true);
  return p;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Nhóm 45 — Existing Account Login Gate & Progressive Optional Medical UI', () {
    test('Existing account with isProfileSetup=true (even empty emergencyContacts) skips ProfileSetupPage', () async {
      final p = AppProvider();
      await p.finalizeAuthenticatedSessionForTest(
        userData: {
          'id': 'u_existing_1',
          'fullName': 'Nguyễn Văn An',
          'email': 'an@gmail.com',
          'phoneNumber': '0908889999',
          'isProfileSetup': true,
          'emergencyContacts': const [],
        },
        token: 'jwt_test',
        needsProfileSetup: false,
        isExistingAccountLogin: true,
      );

      expect(p.user, isNotNull);
      expect(p.hasCompletedProfile, isTrue);
      expect(p.shouldShowMedicalOnboardingNudge, isTrue);
      p.dismissMedicalOnboardingNudge();
      expect(p.shouldShowMedicalOnboardingNudge, isFalse);
      p.dispose();
    });

    test('Brand-new Gmail user (no phone, no contacts, isProfileSetup=false) opens ProfileSetupPage until skipped', () async {
      final p = AppProvider();
      await p.finalizeAuthenticatedSessionForTest(
        userData: {
          'id': 'u_new_gmail',
          'fullName': 'Người Mới',
          'email': 'new@gmail.com',
          'phoneNumber': '',
          'isProfileSetup': false,
          'emergencyContacts': const [],
        },
        token: 'jwt_new',
        needsProfileSetup: true,
        isExistingAccountLogin: false,
      );

      expect(p.hasCompletedProfile, isFalse);
      await p.skipProfileSetupForNow();
      expect(p.hasCompletedProfile, isTrue);
      p.dispose();
    });

    testWidgets('AuthPage Register tab hides Emergency & Medical optional cards by default and NEVER pre-picks blood type', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final provider = AppProvider();
      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: MaterialApp(
            theme: AppTheme.light,
            home: const AuthPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to ĐĂNG KÝ TÀI KHOẢN tab
      await tester.tap(find.text('ĐĂNG KÝ TÀI KHOẢN'));
      await tester.pumpAndSettle();

      // Progressive toggle headers exist
      expect(find.byKey(const Key('reg_toggle_emergency_btn')), findsOneWidget);
      expect(find.byKey(const Key('reg_toggle_medical_btn')), findsOneWidget);

      // Medical blood type chips start with NO standard blood type pre-selected ("Chưa rõ / Để sau" is selected)
      final unknownChip = tester.widget<ChoiceChip>(find.byKey(const Key('reg_blood_unknown_chip')));
      expect(unknownChip.selected, isTrue);
      for (final bt in const ['A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-']) {
        final chip = tester.widget<ChoiceChip>(find.byKey(Key('reg_blood_chip_$bt')));
        expect(chip.selected, isFalse, reason: 'Blood type $bt must NOT be pre-selected');
      }

      // User can expand Medical section and pick/unpick a blood type smoothly
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -480));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('reg_toggle_medical_btn')));
      await tester.pumpAndSettle();

      await tester.drag(find.byType(Scrollable).first, const Offset(0, -240));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('reg_blood_chip_A+')));
      await tester.pumpAndSettle();
      expect(tester.widget<ChoiceChip>(find.byKey(const Key('reg_blood_chip_A+'))).selected, isTrue);

      // Tap again to unselect (khoan pick!)
      await tester.tap(find.byKey(const Key('reg_blood_chip_A+')));
      await tester.pumpAndSettle();
      expect(tester.widget<ChoiceChip>(find.byKey(const Key('reg_blood_chip_A+'))).selected, isFalse);

      provider.dispose();
    });

    testWidgets('ProfileSetupPage collapses Medical card by default, never pre-picks blood type, and supports Skip button in Light & Dark Mode', (tester) async {
      for (final isDark in [false, true]) {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;

        final errors = <String>[];
        final prev = FlutterError.onError;
        FlutterError.onError = (d) => errors.add(d.exceptionAsString());

        final provider = AppProvider();
        provider.setUserForTest(
          User(
            id: 'u_new_1',
            name: 'New User',
            email: 'new@gmail.com',
            phoneNumber: '',
            timerIntervalMinutes: 720,
            currentStatus: 'SAFE',
            quietHoursStart: '23:00',
            quietHoursEnd: '06:00',
            falseAlertGraceMinutes: 3,
            isProfileSetup: false,
          ),
        );
        if (isDark) provider.setDarkMode(true);

        try {
          await tester.pumpWidget(
            ChangeNotifierProvider<AppProvider>.value(
              value: provider,
              child: MaterialApp(
                theme: AppTheme.light,
                darkTheme: AppTheme.dark,
                themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
                home: ProfileSetupPage(key: ValueKey('profile_setup_$isDark')),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(errors, isEmpty, reason: 'ProfileSetupPage (isDark=$isDark) layout errors: $errors');
          expect(find.byKey(const Key('profile_skip_top_btn')), findsOneWidget);

          // Scroll to Medical optional card and verify NO blood type is pre-selected
          await tester.scrollUntilVisible(
            find.byKey(const Key('profile_toggle_medical_btn')),
            250,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('profile_toggle_medical_btn')), findsOneWidget);

          // Expand medical card and confirm "Chưa rõ / Để sau" is selected & O+ is NOT selected
          await tester.tap(find.byKey(const Key('profile_toggle_medical_btn')));
          await tester.pumpAndSettle();
          expect(tester.widget<ChoiceChip>(find.byKey(const Key('profile_blood_unknown_chip'))).selected, isTrue);
          expect(tester.widget<ChoiceChip>(find.byKey(const Key('profile_blood_chip_O+'))).selected, isFalse);

          // Scroll to Skip button and verify skipping completes setup cleanly
          await tester.scrollUntilVisible(
            find.byKey(const Key('profile_skip_for_now_btn')),
            250,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('profile_skip_for_now_btn')));
          await tester.pumpAndSettle();
          expect(provider.hasCompletedProfile, isTrue);
        } finally {
          FlutterError.onError = prev;
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          provider.dispose();
        }
      }
    });

    testWidgets('HomePage displays dismissible Medical Onboarding Nudge when bloodType is UNKNOWN', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final provider = _makeProvider(bloodType: 'UNKNOWN', withEmergencyContact: false);
      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: MaterialApp(
            theme: AppTheme.light,
            home: const HomePage(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byKey(const Key('home_medical_onboarding_nudge')), findsOneWidget);
      await tester.tap(find.byKey(const Key('home_dismiss_medical_nudge_btn')));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byKey(const Key('home_medical_onboarding_nudge')), findsNothing);

      provider.dispose();
    });
  });
}
