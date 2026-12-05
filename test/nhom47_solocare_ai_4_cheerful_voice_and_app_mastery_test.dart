import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:safesolo/core/app_theme.dart';
import 'package:safesolo/core/providers/app_provider.dart';
import 'package:safesolo/services/ai_solocare_service.dart';
import 'package:safesolo/services/solocare_app_knowledge.dart';
import 'package:safesolo/services/solocare_voice_service.dart';
import 'package:safesolo/views/emergency/solocare_ai_sheet.dart';
import 'package:safesolo/views/emergency/widgets/solocare_action_executor.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    SoloCareVoiceService.instance.setManualProfileOverride(null);
    SoloCareVoiceService.instance.setSpeedMultiplier(1.0);
  });

  User buildSampleUser() => User(
        id: 'nhom47-user-1',
        name: 'Đoàn Minh Quân',
        email: 'quan@safesolo.app',
        phoneNumber: '0909123456',
        timerIntervalMinutes: 1440,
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

  group('Nhóm 47 — SoloCare AI 4.0 Deep App Mastery, Cheerful Voice & Safety Lock', () {
    test('[47A] SoloCareVoiceProfile.cheerfulCompanion prosody & Nhóm 44 backward compatibility', () {
      const cheerful = SoloCareVoiceProfile.cheerfulCompanion;
      expect(cheerful.apiValue, equals('CHEERFUL_COMPANION'));
      expect(cheerful.baseSpeechRate, equals(1.01));
      expect(cheerful.basePitch, equals(1.12));
      expect(cheerful.pauseMs, equals(190));
      expect(cheerful.nativeUsageType, equals('cheerful'));
      expect(SoloCareVoiceProfileX.fromApi('CHEERFUL_COMPANION'), equals(cheerful));

      final svc = SoloCareVoiceService.instance;

      // Cheerful message with FUNNY_FRIENDLY persona -> cheerfulCompanion
      expect(
        svc.inferVoiceProfile(SoloCareMessage(
          role: 'assistant',
          content: 'Hê lô Quân! Dạo SafeFeed nghe nhạc chill không nào?',
          personaStyle: 'FUNNY_FRIENDLY',
          moodTone: 'CHEERFUL_PLAYFUL',
          timestamp: DateTime.now(),
        )),
        equals(SoloCareVoiceProfile.cheerfulCompanion),
      );

      // Safety Tone Lock: even with FUNNY_FRIENDLY persona, medical/emergency MUST NOT use cheerful voice
      expect(
        svc.inferVoiceProfile(SoloCareMessage(
          role: 'assistant',
          content: 'Cảnh báo nghi ngờ đột quỵ cấp, gọi 115 ngay!',
          triageLevel: 'RED_CALL_115_NOW',
          suggest115: true,
          personaStyle: 'FUNNY_FRIENDLY',
          timestamp: DateTime.now(),
        )),
        equals(SoloCareVoiceProfile.emergencyCpr),
      );

      expect(
        svc.inferVoiceProfile(SoloCareMessage(
          role: 'assistant',
          mode: SoloCareMode.wound,
          content: 'Sơ cứu bỏng nước sôi bằng nước mát 15 phút',
          personaStyle: 'FUNNY_FRIENDLY',
          timestamp: DateTime.now(),
        )),
        equals(SoloCareVoiceProfile.clinicalFirstAid),
      );

      expect(
        svc.inferVoiceProfile(SoloCareMessage(
          role: 'assistant',
          mode: SoloCareMode.medication,
          content: 'Cảnh báo tương tác thuốc DrugShield',
          allergyWarning: 'Dị ứng Penicillin',
          personaStyle: 'FUNNY_FRIENDLY',
          timestamp: DateTime.now(),
        )),
        equals(SoloCareVoiceProfile.medicationPharmacist),
      );

      // Nhóm 44 compatibility: neutral plain message with no persona/cheerful cues stays generalCare
      expect(
        svc.inferVoiceProfile(SoloCareMessage(
          role: 'assistant',
          content: 'Chào buổi sáng, hôm nay bạn thấy khỏe không?',
          timestamp: DateTime.now(),
        )),
        equals(SoloCareVoiceProfile.generalCare),
      );
    });

    test('[47B] normalizeMedicalVietnameseForSpeech expands SafeSolo terms & strips emoticons', () {
      const raw = '😄 Mở **SafeFeed**, gọi SafeCall qua SafeID! Bộ lọc PhoneMotionGuard & Break-Glass siêu xịn =)) :D ^^ Gọi 115 khi SpO2 92%.';
      final normalized = SoloCareVoiceService.normalizeMedicalVietnameseForSpeech(raw);

      expect(normalized, contains('Sếp Phít'));
      expect(normalized, contains('Sếp Côn'));
      expect(normalized, contains('Sếp Ai Đi'));
      expect(normalized, contains('bộ lọc chống báo ngã giả năm tầng'));
      expect(normalized, contains('Két Sinh Tử'));
      expect(normalized, contains('một một năm'));
      expect(normalized, contains('nồng độ ô-xy máu ét-pê-ô-hai'));
      expect(normalized, isNot(contains('=))')));
      expect(normalized, isNot(contains(':D')));
      expect(normalized, isNot(contains('^^')));
      expect(normalized, isNot(contains('😄')));
    });

    test('[47C] SoloCareAppKnowledge accurately answers 100% SafeSolo features & lifestyle fun', () {
      final safeFeed = SoloCareAppKnowledge.match(
        'Mạng xã hội SafeFeed đăng nhạc và công thức nấu ăn thế nào?',
        userName: 'Minh Quân',
      );
      expect(safeFeed, isNotNull);
      expect(safeFeed!.id, equals('SAFEFEED_MINI_SOCIAL'));
      expect(safeFeed.actions.any((a) => a.type == 'OPEN_SAFEFEED'), isTrue);

      final fallGuard = SoloCareAppKnowledge.match(
        'Sao trước kia lắc nhẹ điện thoại lại báo té ngã?',
        userName: 'Minh Quân',
      );
      expect(fallGuard, isNotNull);
      expect(fallGuard!.id, equals('PHONE_MOTION_GUARD'));
      expect(fallGuard.reply, contains('5 tầng'));
      expect(fallGuard.actions.any((a) => a.type == 'OPEN_FALL_SHAKE_GUIDE'), isTrue);

      final friends = SoloCareAppKnowledge.match(
        'Vì sao phải kết bạn qua mã QR hoặc SafeID mới gọi SafeCall được?',
        userName: 'Minh Quân',
      );
      expect(friends, isNotNull);
      expect(friends!.id, equals('FRIENDS_AND_CHAT_NOTIF'));
      expect(friends.actions.any((a) => a.type == 'OPEN_FRIENDS_HUB'), isTrue);

      final cooking = SoloCareAppKnowledge.match(
        'Tối nay sống một mình ăn gì nhanh ngon?',
        userName: 'Minh Quân',
      );
      expect(cooking, isNotNull);
      expect(cooking!.id, equals('SOLO_COOKING_IDEAS'));
      expect(cooking.actions.any((a) => a.type == 'OPEN_SAFEFEED_COMPOSER'), isTrue);

      final joke = SoloCareAppKnowledge.match(
        'Kể chuyện cười xả stress đi!',
        userName: 'Minh Quân',
      );
      expect(joke, isNotNull);
      expect(joke!.id, equals('FUN_JOKES_RIDDLES'));
      expect(joke.spokenScript, isNotEmpty);

      // EXPERT_CALM persona produces concise expert summary
      final expert = SoloCareAppKnowledge.match(
        'SafeFeed có tính năng gì?',
        userName: 'Minh Quân',
        personaStyle: 'EXPERT_CALM',
      );
      expect(expert, isNotNull);
      expect(expert!.reply, contains('📘'));
    });

    test('[47D] 28 Interactive App Actions & AppProvider persona/liveContext enrichment', () async {
      final provider = AppProvider()..setUserForTest(buildSampleUser());
      expect(provider.aiPersonaStyle, equals('FUNNY_FRIENDLY'));

      await provider.setAiPersonaStyle('WARM_CARE');
      expect(provider.aiPersonaStyle, equals('WARM_CARE'));
      await provider.setAiPersonaStyle('FUNNY_FRIENDLY');
      expect(provider.aiPersonaStyle, equals('FUNNY_FRIENDLY'));

      final ctx = provider.buildSoloCareLiveContext(activeTab: 'circle');
      expect(ctx['personaStyle'], equals('FUNNY_FRIENDLY'));
      expect(ctx.containsKey('unreadChatCount'), isTrue);
      expect(ctx.containsKey('fallDetectionEnabled'), isTrue);
      expect(ctx.containsKey('shakeSensitivity'), isTrue);

      final svc = SoloCareAiService.instance;
      expect(
        svc.inferOfflineActions('Chia sẻ nhạc lên SafeFeed', provider).any((a) => a.type == 'OPEN_SAFEFEED_COMPOSER'),
        isTrue,
      );
      expect(
        svc.inferOfflineActions('Quét mã QR kết bạn SafeID', provider).any((a) => a.type == 'OPEN_FRIENDS_HUB'),
        isTrue,
      );
      expect(
        svc.inferOfflineActions('Mở Két Sinh Tử Break-Glass', provider).any((a) => a.type == 'OPEN_VAULT'),
        isTrue,
      );
      expect(
        svc.inferOfflineActions('Kiểm tra đồng hồ Galaxy Watch 5', provider).any((a) => a.type == 'OPEN_WATCH_HUB'),
        isTrue,
      );
      expect(
        svc.inferOfflineActions('Xem bản tin nguy cơ ngập lụt', provider).any((a) => a.type == 'OPEN_HAZARD_RADAR'),
        isTrue,
      );

      const all28Types = [
        'CHECK_IN_NOW', 'OPEN_RINGTONE_SETTINGS', 'OPEN_SCHEDULE_SETTINGS', 'SET_GRACE_HOURS',
        'TOGGLE_DARK_MODE', 'TOGGLE_NIGHT_SHIELD', 'START_SAFETY_TIMER', 'START_LIVE_JOURNEY',
        'TRIGGER_FAKE_CALL', 'OPEN_SAFEPOINTS_MAP', 'OPEN_CPR_COACH', 'OPEN_DRUG_SHIELD',
        'OPEN_FIRST_AID', 'OPEN_MEDICAL_PROFILE', 'OPEN_SETTINGS', 'CALL_115', 'TRIGGER_SOS',
        'OPEN_SAFEFEED', 'OPEN_SAFEFEED_COMPOSER', 'OPEN_MESSENGER', 'OPEN_FRIENDS_HUB',
        'OPEN_WATCH_HUB', 'OPEN_VAULT', 'OPEN_HAZARD_RADAR', 'OPEN_HERO_WORKSPACE',
        'OPEN_NOTIFICATIONS', 'START_BREATHING_478', 'OPEN_FALL_SHAKE_GUIDE',
      ];
      for (final t in all28Types) {
        expect(SoloCareActionExecutor.iconForType(t), isNot(equals(Icons.auto_awesome_rounded)), reason: 'Missing dedicated icon for $t');
      }
    });

    test('[47E] Offline askSoloCareRich returns cheerful voice for fun/app chat and strict clinical lock for emergencies', () async {
      final provider = AppProvider()..setUserForTest(buildSampleUser());
      provider.medical.allergies = 'Penicillin';

      final funReply = await SoloCareAiService.instance.askSoloCareRich(
        prompt: 'Kể cho mình một câu chuyện cười xả stress đi!',
        appProvider: provider,
        mode: SoloCareMode.companion,
      );
      expect(funReply.voiceProfile, equals('CHEERFUL_COMPANION'));
      expect(funReply.triageLevel, equals('NONE'));
      expect(funReply.spokenScript, isNotEmpty);

      final burnReply = await SoloCareAiService.instance.askSoloCareRich(
        prompt: 'Mình vừa bị bỏng nước sôi đỏ rát quá!',
        appProvider: provider,
        mode: SoloCareMode.companion,
      );
      expect(burnReply.voiceProfile, equals('CLINICAL_FIRST_AID'));
      expect(burnReply.triageLevel, equals('YELLOW_SEE_DOCTOR_24H'));
      expect(burnReply.contraindications, isNotEmpty);

      final strokeReply = await SoloCareAiService.instance.askSoloCareRich(
        prompt: 'Bỗng nhiên méo miệng yếu nửa người khó thở',
        appProvider: provider,
        mode: SoloCareMode.companion,
      );
      expect(strokeReply.voiceProfile, equals('EMERGENCY_CPR'));
      expect(strokeReply.triageLevel, equals('RED_CALL_115_NOW'));
      expect(strokeReply.suggest115, isTrue);
    });

    testWidgets('[47F] SoloCareAiSheet 4.0 Persona Switcher, Auto-Speak & Voice Studio zero overflow on 360x780 Light & Dark',
        (tester) async {
      final provider = AppProvider()..setUserForTest(buildSampleUser());
      await tester.binding.setSurfaceSize(const Size(360, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // Light mode with 1.25x textScale
      await tester.pumpWidget(
        wrap(provider, const Scaffold(body: SoloCareAiSheet(fullScreen: true)), dark: false, textScale: 1.25),
      );
      await tester.pump(const Duration(milliseconds: 250));
      expect(tester.takeException(), isNull);

      expect(find.byKey(const Key('solocare_persona_strip')), findsOneWidget);
      expect(find.byKey(const Key('persona_chip_FUNNY_FRIENDLY')), findsOneWidget);
      expect(find.byKey(const Key('persona_chip_WARM_CARE')), findsOneWidget);
      expect(find.byKey(const Key('persona_chip_EXPERT_CALM')), findsOneWidget);
      expect(find.byKey(const Key('solocare_autospeak_btn')), findsOneWidget);

      // Toggle Auto-Speak 1-tap
      expect(provider.aiAutoSpeakEnabled, isFalse);
      await tester.tap(find.byKey(const Key('solocare_autospeak_btn')));
      await tester.pump(const Duration(milliseconds: 150));
      expect(provider.aiAutoSpeakEnabled, isTrue);

      // Switch Persona chip -> WARM_CARE -> back to FUNNY_FRIENDLY
      await tester.tap(find.byKey(const Key('persona_chip_WARM_CARE')));
      await tester.pump(const Duration(milliseconds: 150));
      expect(provider.aiPersonaStyle, equals('WARM_CARE'));

      await tester.tap(find.byKey(const Key('persona_chip_FUNNY_FRIENDLY')));
      await tester.pump(const Duration(milliseconds: 150));
      expect(provider.aiPersonaStyle, equals('FUNNY_FRIENDLY'));

      // Ask about SafeFeed -> gets smart reply + OPEN_SAFEFEED card
      await tester.enterText(
        find.byKey(const Key('solocare_input_field')),
        'Hướng dẫn dùng mạng xã hội SafeFeed đi!',
      );
      await tester.tap(find.byKey(const Key('solocare_send_btn')));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump(const Duration(milliseconds: 350));
      expect(tester.takeException(), isNull);
      final chatList = find.byWidgetPredicate(
        (w) => w is ListView && w.scrollDirection == Axis.vertical,
      );
      await tester.drag(chatList, const Offset(0, -600));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byKey(const Key('solocare_action_open_safefeed')), findsOneWidget);

      // Open Voice Studio -> shows Cheerful voice + Clear Memory button
      await tester.tap(find.byKey(const Key('solocare_voice_studio_btn')));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump(const Duration(milliseconds: 350));
      expect(tester.takeException(), isNull);
      expect(find.textContaining('Vui vẻ · Tươi sáng'), findsWidgets);
      expect(find.byKey(const Key('solocare_clear_memory_btn')), findsOneWidget);

      // Close Voice Studio & verify Dark Mode zero overflow on 360x780
      Navigator.of(tester.element(find.byKey(const Key('solocare_clear_memory_btn')))).pop();
      await tester.pump(const Duration(milliseconds: 350));

      await tester.pumpWidget(
        wrap(provider, const Scaffold(body: SoloCareAiSheet(fullScreen: true)), dark: true, textScale: 1.25),
      );
      await tester.pump(const Duration(milliseconds: 250));
      expect(tester.takeException(), isNull);
    });
  });
}
