import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:safesolo/core/app_theme.dart';
import 'package:safesolo/core/providers/app_provider.dart';
import 'package:safesolo/services/blood_type_guide.dart';
import 'package:safesolo/services/drug_shield_service.dart';
import 'package:safesolo/views/medical/drug_shield_page.dart';
import 'package:safesolo/views/medical/lockscreen_medical_card_page.dart';
import 'package:safesolo/views/medical/medical_page.dart';
import 'package:safesolo/views/settings/settings_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  User buildUser() => User(
        id: 'nhom36-user-1',
        name: 'Nguyễn Thị Mai',
        email: 'mai@safesolo.app',
        phoneNumber: '0901234567',
        timerIntervalMinutes: 1440,
        currentStatus: 'SAFE',
        quietHoursStart: '22:30',
        quietHoursEnd: '06:30',
        falseAlertGraceMinutes: 10,
        emergencyContacts: const [
          EmergencyContact(name: 'Anh Hùng', phone: '0988777666', relation: 'Chồng'),
        ],
      );

  Widget wrap(
    AppProvider provider,
    Widget child, {
    bool dark = false,
    double textScale = 1.0,
  }) {
    return ChangeNotifierProvider<AppProvider>.value(
      value: provider,
      child: MaterialApp(
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: dark ? ThemeMode.dark : ThemeMode.light,
        builder: (context, widget) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
          ),
          child: widget!,
        ),
        home: child,
      ),
    );
  }

  List<String> collectAllVisibleText(WidgetTester tester) {
    final texts = <String>[];
    for (final element in find.byType(Text).evaluate()) {
      final w = element.widget as Text;
      if (w.data != null && w.data!.isNotEmpty) texts.add(w.data!);
      if (w.textSpan != null) texts.add(w.textSpan!.toPlainText());
    }
    for (final element in find.byType(RichText).evaluate()) {
      final w = element.widget as RichText;
      texts.add(w.text.toPlainText());
    }
    return texts;
  }

  const forbiddenJargon = <String>[
    'FCM',
    'SMTP',
    'Socket Realtime',
    'CALL_PHONE',
    'SEND_SMS',
    'SmsManager',
    'AES-256',
    'OLED',
    '(TTS)',
    'STREAM_ALARM',
    'DEAD-MAN SWITCH',
    'TOTP 300s',
    'STAT',
    'PHTLS',
    'POCUS',
    'Drug Contraindication Shield',
    'CHRONIC CONDITIONS',
  ];

  group('Nhóm 36 — Friendly Settings UX & Hospital-Grade Medical Profile', () {
    test('[36C] BloodTypeGuide accurately models all 8 ABO+Rh types and rare Rh- flags', () {
      expect(BloodTypeGuide.standardTypes.length, 8);

      final oNeg = BloodTypeGuide.infoOf('O-')!;
      expect(oNeg.isRareInVietnam, isTrue);
      expect(oNeg.canReceiveFrom, equals(['O-']));
      expect(oNeg.canDonateTo.length, 8);

      final abPos = BloodTypeGuide.infoOf('AB+')!;
      expect(abPos.isRareInVietnam, isFalse);
      expect(abPos.canReceiveFrom.length, 8);
      expect(abPos.canDonateTo, equals(['AB+']));

      expect(BloodTypeGuide.isRare('A-'), isTrue);
      expect(BloodTypeGuide.isRare('B-'), isTrue);
      expect(BloodTypeGuide.isRare('AB-'), isTrue);
      expect(BloodTypeGuide.isRare('O+'), isFalse);
      expect(BloodTypeGuide.displayCode('UNKNOWN'), 'Chưa rõ');
      expect(BloodTypeGuide.displayCode(''), 'Chưa rõ');
    });

    test('[36D] DrugShieldService checks 4 dimensions (Allergy, Condition, Med Interaction, Pregnancy)', () {
      final svc = DrugShieldService.instance;

      // 1. Cross-allergy: Penicillin -> Amoxicillin
      final r1 = svc.checkDrugSafety(
        drugName: 'Amoxicillin',
        victimAllergies: 'Penicillin',
        victimConditions: '',
      );
      expect(r1.status, DrugSafetyStatus.contraindicated);
      expect(r1.conflictCategory, 'ALLERGY');

      // 2. Drug-drug interaction: Warfarin + Ibuprofen
      final r2 = svc.checkDrugSafety(
        drugName: 'Ibuprofen',
        victimAllergies: '',
        victimConditions: '',
        victimMedications: 'Warfarin 2.5mg',
      );
      expect(r2.status, DrugSafetyStatus.contraindicated);
      expect(r2.conflictCategory, 'DRUG_INTERACTION');

      // 3. Chronic condition: Asthma + Propranolol
      final r3 = svc.checkDrugSafety(
        drugName: 'Propranolol',
        victimAllergies: '',
        victimConditions: 'Hen suyễn',
      );
      expect(r3.status, DrugSafetyStatus.warning);
      expect(r3.conflictCategory, 'CONDITION');

      // 4. Pregnancy: Ibuprofen while pregnant
      final r4 = svc.checkDrugSafety(
        drugName: 'Ibuprofen',
        victimAllergies: '',
        victimConditions: '',
        isPregnantOrNursing: true,
      );
      expect(r4.status, DrugSafetyStatus.contraindicated);
      expect(r4.conflictCategory, 'PREGNANCY');

      // 5. Safe check: Paracetamol with no conflicts -> friendly plain Vietnamese
      final r5 = svc.checkDrugSafety(
        drugName: 'Paracetamol',
        victimAllergies: 'Hải sản',
        victimConditions: 'Tăng huyết áp',
      );
      expect(r5.status, DrugSafetyStatus.safe);
      expect(r5.reason, isNot(contains('PHTLS')));
      expect(r5.recommendedAlternative, isNot(contains('PHTLS')));
    });

    testWidgets('[36A+36B] SettingsPage eliminates duplicates & technical jargon, 0 overflow at 360dp 1.3x',
        (tester) async {
      final provider = AppProvider()..setUserForTest(buildUser());
      provider.setMedicalForTest(
        MedicalId(
          fullName: 'Nguyễn Thị Mai',
          bloodType: 'O-',
          bloodTypeVerified: true,
          medications: 'Warfarin 2.5mg',
        ),
      );

      await tester.binding.setSurfaceSize(const Size(360, 4200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      for (final dark in [false, true]) {
        await tester.pumpWidget(wrap(provider, const SettingsPage(), dark: dark, textScale: 1.3));
        await tester.pump(const Duration(milliseconds: 200));
        expect(tester.takeException(), isNull);

        final allText = collectAllVisibleText(tester).join('\n');
        for (final term in forbiddenJargon) {
          expect(allText, isNot(contains(term)), reason: 'Jargon "$term" leaked on SettingsPage');
        }

        // Duplicate clutter removed
        expect(find.text('Mã hóa AES-256 E2E'), findsNothing);
        expect(find.text('Mã PIN thật và PIN giả'), findsNothing);
        expect(find.text('Nhắc nhở mỗi ngày'), findsNothing);

        // Consolidated practical user features present
        expect(find.byKey(const Key('settings_profile_achievements_btn')), findsOneWidget);
        expect(find.byKey(const Key('settings_medical_profile_tile')), findsOneWidget);
        expect(find.byKey(const Key('settings_medications_tile')), findsOneWidget);
        expect(find.text('Tài khoản, mật khẩu & mã PIN an toàn'), findsOneWidget);
        expect(find.text('Két sắt thông tin riêng tư'), findsOneWidget);
        expect(find.text('Tự gửi tin nhắn cầu cứu qua SIM'), findsOneWidget);
      }
    });

    testWidgets('[36E] MedicalPage blood compatibility, unified med cabinet, live drug alert & 0 jargon across medical screens',
        (tester) async {
      final provider = AppProvider()..setUserForTest(buildUser());
      provider.setMedicalForTest(
        MedicalId(
          fullName: 'Nguyễn Thị Mai',
          birthYear: '1990',
          gender: 'FEMALE',
          heightCm: 160,
          weightKg: 52,
          bloodType: 'A+',
          allergies: 'Penicillin',
          conditions: 'Viêm loét dạ dày',
          emergencyPhone: '0988777666',
          implants: ['Máy tạo nhịp tim'],
          preferredHospital: 'Bệnh viện Chợ Rẫy',
          doctorName: 'BS. Minh',
          doctorPhone: '0911222333',
        ),
      );

      await tester.binding.setSurfaceSize(const Size(360, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // 1. MedicalPage Light & Dark check
      await tester.pumpWidget(wrap(provider, const MedicalPage(), dark: false, textScale: 1.3));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);

      final medText = collectAllVisibleText(tester).join('\n');
      for (final term in forbiddenJargon) {
        expect(medText, isNot(contains(term)), reason: 'Jargon "$term" leaked on MedicalPage');
      }

      expect(find.byKey(const Key('medical_live_summary_card')), findsOneWidget);
      expect(find.byKey(const Key('medical_blood_type_card')), findsOneWidget);

      // Select rare blood type O- -> verifies rare CTA appears
      await tester.tap(find.byKey(const Key('blood_type_tile_O-')));
      await tester.pump();
      expect(find.byKey(const Key('medical_rare_blood_cta')), findsOneWidget);
      expect(find.textContaining('Có thể nhận máu từ:'), findsOneWidget);

      // Add high-risk Warfarin via unified medication cabinet -> live check & auto sync
      final addBtn = find.byKey(const Key('medical_add_med_btn'));
      await tester.ensureVisible(addBtn);
      await tester.pumpAndSettle();
      await tester.tap(addBtn);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('add_med_name_field')), 'Warfarin');
      await tester.enterText(find.byKey(const Key('add_med_dosage_field')), '2.5mg');
      await tester.pump();
      await tester.tap(find.byKey(const Key('add_med_save_btn')));
      await tester.pumpAndSettle();

      expect(find.text('Warfarin'), findsOneWidget);
      expect(provider.medical.medications, contains('Warfarin'));

      // Now open Add Med dialog again & type Ibuprofen -> instant live conflict alert against Warfarin/stomach ulcer!
      await tester.ensureVisible(addBtn);
      await tester.pumpAndSettle();
      await tester.tap(addBtn);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('add_med_name_field')), 'Ibuprofen');
      await tester.pump();
      expect(find.byKey(const Key('add_med_live_conflict_banner')), findsOneWidget);
      await tester.tap(find.text('Hủy'));
      await tester.pumpAndSettle();

      // Dark mode MedicalPage 0 overflow
      await tester.pumpWidget(wrap(provider, const MedicalPage(), dark: true, textScale: 1.3));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);

      // 2. DrugShieldPage Light & Dark 0 overflow & 0 jargon
      for (final dark in [false, true]) {
        await tester.pumpWidget(wrap(provider, const DrugShieldPage(), dark: dark, textScale: 1.3));
        await tester.pump(const Duration(milliseconds: 200));
        expect(tester.takeException(), isNull);

        await tester.enterText(find.byKey(const Key('drug_shield_input_field')), 'Amoxicillin');
        await tester.tap(find.byKey(const Key('drug_shield_check_btn')));
        await tester.pump();
        expect(find.byKey(const Key('drug_shield_result_card')), findsOneWidget);

        final shieldText = collectAllVisibleText(tester).join('\n');
        for (final term in forbiddenJargon) {
          expect(shieldText, isNot(contains(term)), reason: 'Jargon "$term" leaked on DrugShieldPage');
        }
      }

      // 3. LockscreenMedicalCardPage 0 overflow & 0 jargon
      await tester.pumpWidget(wrap(provider, const LockscreenMedicalCardPage(), dark: true, textScale: 1.3));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);

      final lockText = collectAllVisibleText(tester).join('\n');
      for (final term in forbiddenJargon) {
        expect(lockText, isNot(contains(term)), reason: 'Jargon "$term" leaked on LockscreenMedicalCardPage');
      }
      expect(find.textContaining('Máy tạo nhịp tim'), findsOneWidget);
      expect(find.textContaining('Bệnh viện Chợ Rẫy'), findsOneWidget);
    });
  });
}
