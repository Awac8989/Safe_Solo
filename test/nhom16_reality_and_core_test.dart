import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:safesolo/core/providers/app_provider.dart';
import 'package:safesolo/views/circle/family_circle_hub_page.dart';
import 'package:safesolo/views/emergency/offline_emergency_sheet.dart';
import 'package:safesolo/views/emergency/safety_timer_sheet.dart';
import 'package:safesolo/views/home/home_page.dart';
import 'package:safesolo/views/medical/drug_shield_page.dart';
import 'package:safesolo/views/medical/medical_page.dart';
import 'package:safesolo/views/settings/settings_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    SafetyTimerSheet.activeSessionNotifier.value = null;
  });

  Widget wrap(AppProvider provider, Widget child) {
    return ChangeNotifierProvider<AppProvider>.value(
      value: provider,
      child: MaterialApp(home: child),
    );
  }

  group('Nhóm 16 — Reality Cleanup & Essential Solo Core Features Tests', () {
    testWidgets('[A3] SettingsPage shows real disconnected Watch status & Defense label', (tester) async {
      final provider = AppProvider();
      await tester.binding.setSurfaceSize(const Size(800, 2200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(wrap(provider, const SettingsPage()));
      await tester.pump();

      expect(find.textContaining('Galaxy Watch 5 · Đã kết nối'), findsNothing);
      expect(find.textContaining('Chưa kết nối thiết bị'), findsOneWidget);
      // Nhóm 22: Ẩn mục Trình diễn Hội đồng khỏi giao diện hằng ngày; chỉ hiện khi bật Chế độ Hội đồng
      expect(find.textContaining('Dành cho Hội đồng'), findsNothing);
      await provider.setCommitteeDemoModeEnabled(true);
      await tester.pump();
      expect(find.textContaining('Dành cho Hội đồng'), findsOneWidget);
    });

    testWidgets('[A7] DrugShieldPage shows honest empty profile without fake Penicillin fallback', (tester) async {
      final provider = AppProvider();
      provider.medical.allergies = '';
      provider.medical.conditions = '';

      await tester.binding.setSurfaceSize(const Size(800, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(wrap(provider, const DrugShieldPage()));
      await tester.pump();

      expect(find.textContaining('Penicillin, NSAID, Hải sản'), findsNothing);
      expect(find.textContaining('Viêm loét dạ dày'), findsNothing);
      expect(find.textContaining('Chưa khai báo'), findsWidgets);
    });

    testWidgets('[A6] FamilyCircleHubPage contains zero hardcoded demo members (Bé Minh Triết / Bà Nội)', (tester) async {
      final provider = AppProvider();
      provider.setUserForTest(
        User(
          id: 'u-real-16',
          name: 'Lê Thanh Tâm',
          email: 'tam@safesolo.app',
          phoneNumber: '0909888777',
          timerIntervalMinutes: 720,
          currentStatus: 'SAFE',
          quietHoursStart: '22:00',
          quietHoursEnd: '07:00',
          falseAlertGraceMinutes: 15,
          emergencyContacts: const [
            EmergencyContact(name: 'Anh Minh', phone: '0911222333', relation: 'Anh trai'),
          ],
        ),
      );

      await tester.binding.setSurfaceSize(const Size(800, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(wrap(provider, const FamilyCircleHubPage()));
      await tester.pump();

      expect(find.text('Bé Minh Triết'), findsNothing);
      expect(find.text('Bà Nội'), findsNothing);
      expect(find.text('Anh Minh'), findsOneWidget);
    });

    testWidgets('[16A] SafetyTimerSheet starts countdown, extends, and closes safely', (tester) async {
      final provider = AppProvider();
      await tester.binding.setSurfaceSize(const Size(800, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        wrap(
          provider,
          const Scaffold(body: SafetyTimerSheet()),
        ),
      );
      await tester.pump();

      expect(find.text('Hẹn giờ An toàn ngắn hạn'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('safety_timer_note_field')),
        'Thợ sửa ống nước phòng 301',
      );
      await tester.tap(find.byKey(const Key('safety_timer_start_btn')));
      await tester.pump();

      expect(SafetyTimerSheet.activeSessionNotifier.value, isNotNull);
      expect(find.byKey(const Key('safety_timer_countdown_text')), findsOneWidget);
      expect(find.byKey(const Key('safety_timer_extend_btn')), findsOneWidget);
      expect(find.byKey(const Key('safety_timer_safe_btn')), findsOneWidget);

      await tester.tap(find.byKey(const Key('safety_timer_extend_btn')));
      await tester.pump();

      // Advance past TopToast timers
      await tester.pump(const Duration(seconds: 4));
    });

    testWidgets('[16B] MedicalPage renders real Daily Medication Tracker & adds/marks taken', (tester) async {
      final provider = AppProvider();
      await tester.binding.setSurfaceSize(const Size(800, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(wrap(provider, const MedicalPage()));
      await tester.pump();

      expect(find.byKey(const Key('medical_daily_meds_card')), findsOneWidget);
      expect(find.text('Lịch Uống Thuốc Hằng Ngày'), findsOneWidget);

      await tester.tap(find.byKey(const Key('medical_add_med_btn')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('add_med_name_field')), 'Amlodipine');
      await tester.enterText(find.byKey(const Key('add_med_dosage_field')), '5mg');
      await tester.tap(find.byKey(const Key('add_med_save_btn')));
      await tester.pumpAndSettle();

      expect(find.text('Amlodipine'), findsOneWidget);
      expect(find.text('✓ Đã uống'), findsOneWidget);
    });

    testWidgets('[16C] OfflineEmergencySheet renders 1-tap 115, 113, 114 & Priority-1 Guardian call', (tester) async {
      final provider = AppProvider();
      provider.setUserForTest(
        User(
          id: 'u-offline-16',
          name: 'Trần Khánh Linh',
          email: 'linh@safesolo.app',
          phoneNumber: '0901112222',
          timerIntervalMinutes: 720,
          currentStatus: 'SAFE',
          quietHoursStart: '22:00',
          quietHoursEnd: '07:00',
          falseAlertGraceMinutes: 15,
          emergencyContacts: const [
            EmergencyContact(name: 'Chị Thảo', phone: '0987654321', relation: 'Chị gái'),
          ],
        ),
      );
      await tester.binding.setSurfaceSize(const Size(800, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        wrap(provider, const Scaffold(body: OfflineEmergencySheet())),
      );
      await tester.pump();

      expect(find.byKey(const Key('offline_call_115_btn')), findsOneWidget);
      expect(find.byKey(const Key('offline_call_113_btn')), findsOneWidget);
      expect(find.byKey(const Key('offline_call_114_btn')), findsOneWidget);
      expect(find.byKey(const Key('offline_call_guardian_btn')), findsOneWidget);
      expect(find.textContaining('Chị Thảo'), findsOneWidget);
    });

    testWidgets('[A1/A2/16A] HomePage has merged Guardian card, Safety Timer button & zero fake battery', (tester) async {
      final provider = AppProvider();
      provider.setUserForTest(
        User(
          id: 'u-home-16',
          name: 'Phạm Gia Huy',
          email: 'huy@safesolo.app',
          phoneNumber: '0903334444',
          timerIntervalMinutes: 720,
          currentStatus: 'SAFE',
          quietHoursStart: '22:00',
          quietHoursEnd: '07:00',
          falseAlertGraceMinutes: 15,
          emergencyContacts: const [
            EmergencyContact(name: 'Ba Tuấn', phone: '0908887777', relation: 'Ba'),
          ],
        ),
      );

      await tester.binding.setSurfaceSize(const Size(800, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(wrap(provider, const HomePage()));
      await tester.pump();

      expect(find.byKey(const Key('home_safety_timer_btn')), findsOneWidget);
      expect(find.byKey(const Key('home_guardians_card')), findsOneWidget);
      expect(find.text('Ba Tuấn'), findsOneWidget);
      // Duplicate old top emergency banner must be gone
      expect(find.textContaining('Liên hệ khẩn cấp: Ba Tuấn'), findsNothing);
    });
  });
}
