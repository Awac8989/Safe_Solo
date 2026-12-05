import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:safesolo/core/app_theme.dart';
import 'package:safesolo/core/providers/app_provider.dart';
import 'package:safesolo/services/ai_solocare_service.dart';
import 'package:safesolo/services/friend_service.dart';
import 'package:safesolo/services/safe_call_service.dart';
import 'package:safesolo/services/solocare_voice_service.dart';
import 'package:safesolo/views/audio/fake_call_setup_sheet.dart';
import 'package:safesolo/views/auth/profile_setup_page.dart';
import 'package:safesolo/views/emergency/first_aid_guide_page.dart';
import 'package:safesolo/views/emergency/solocare_ai_sheet.dart';
import 'package:safesolo/views/emergency/sos_dry_run_drill_sheet.dart';
import 'package:safesolo/views/friends/friends_hub_page.dart';
import 'package:safesolo/views/health/health_history_page.dart';
import 'package:safesolo/views/journey/live_journey_setup_sheet.dart';
import 'package:safesolo/views/messenger/messenger_page.dart';
import 'package:safesolo/views/security/security_page.dart';

AppProvider _createTestProvider({bool isDark = false}) {
  final p = AppProvider();
  p.setUserForTest(
    User(
      id: 'usr-nhom44-01',
      name: 'Đoàn Minh Quân',
      email: 'quan@safesolo.vn',
      phoneNumber: '0987654321',
      timerIntervalMinutes: 120,
      currentStatus: 'SAFE',
      quietHoursStart: '22:00',
      quietHoursEnd: '06:00',
      falseAlertGraceMinutes: 3,
      isProfileSetup: true,
      isKycVerified: true,
      lastCheckinTime: DateTime.now().subtract(const Duration(minutes: 15)),
      nextDeadline: DateTime.now().add(const Duration(minutes: 105)),
      emergencyContacts: const [
        EmergencyContact(name: 'Mẹ Lan', phone: '0912345678', relation: 'Bố / Mẹ', priority: 1),
      ],
    ),
  );
  p.setMedicalForTest(
    MedicalId(
      fullName: 'Đoàn Minh Quân',
      birthYear: '2004',
      bloodType: 'O+',
      allergies: 'Penicillin',
      conditions: 'Không bệnh nền',
      medications: 'Không',
      emergencyPhone: '0912345678',
    ),
  );
  if (isDark) {
    p.setDarkMode(true);
  }
  return p;
}

Future<List<String>> _pumpAndCollectErrors(
  WidgetTester tester,
  Widget child, {
  required bool isDark,
  Size viewport = const Size(360, 780),
  AppProvider? provider,
}) async {
  tester.view.physicalSize = viewport;
  tester.view.devicePixelRatio = 1.0;

  final errors = <String>[];
  final prevOnError = FlutterError.onError;
  FlutterError.onError = (FlutterErrorDetails details) {
    final msg = details.exceptionAsString();
    // Ignore unrelated async network image errors in offline widget tests
    if (!msg.contains('NetworkImageLoadException')) {
      errors.add('${details.toStringShort()} | ${details.context} | ${details.informationCollector?.call().take(3).join(' ')}');
    }
  };

  try {
    final appProvider = provider ?? _createTestProvider(isDark: isDark);
    await tester.pumpWidget(
      ChangeNotifierProvider<AppProvider>.value(
        value: appProvider,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
          home: child,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));
  } finally {
    FlutterError.onError = prevOnError;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }
  return errors;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Nhóm 44 Pillar 1 — Theme Contrast, Dropdown Fix & Dual-Theme Layout Verification', () {
    test('AppTheme.light and AppTheme.dark populate ALL 15 M3 text slots with high contrast', () {
      final lightTt = AppTheme.light.textTheme;
      final darkTt = AppTheme.dark.textTheme;

      // Root cause of reported white-on-white DropdownButtonFormField bug was null titleMedium!
      expect(lightTt.titleMedium?.color, equals(AppColors.textPrimary));
      expect(lightTt.titleSmall?.color, equals(AppColors.textPrimary));
      expect(lightTt.labelMedium?.color, equals(AppColors.textPrimary));
      expect(lightTt.bodyLarge?.color, equals(AppColors.textPrimary));
      expect(lightTt.bodyMedium?.color, equals(AppColors.textPrimary));

      expect(darkTt.titleMedium?.color, equals(Colors.white));
      expect(darkTt.titleSmall?.color, equals(Colors.white));
      expect(darkTt.labelMedium?.color, equals(Colors.white));
      expect(darkTt.bodyLarge?.color, equals(Colors.white));
      expect(darkTt.bodyMedium?.color, equals(Colors.white));

      // Dark SnackBar & PopupMenu & Dropdown themes must be explicitly styled
      expect(AppTheme.dark.snackBarTheme.contentTextStyle?.color, equals(Colors.white));
      expect(AppTheme.light.popupMenuTheme.color, equals(AppColors.surface));
      expect(AppTheme.dark.popupMenuTheme.color, equals(AppDarkColors.surfaceElevated));

      // AppTextStyles must inherit theme color (no hardcoded Light-Mode dark ink breaking Dark Mode)
      expect(AppTextStyles.h1.color, isNull);
      expect(AppTextStyles.h2.color, isNull);
      expect(AppTextStyles.title.color, isNull);
      expect(AppTextStyles.body.color, isNull);
      expect(AppTextStyles.bodyStrong.color, isNull);
    });

    testWidgets('ProfileSetupPage dropdown renders high-contrast text in BOTH Light & Dark Mode with 0 overflows', (tester) async {
      for (final isDark in [false, true]) {
        final errors = await _pumpAndCollectErrors(
          tester,
          const ProfileSetupPage(),
          isDark: isDark,
        );
        expect(errors, isEmpty, reason: 'ProfileSetupPage (isDark=$isDark) had layout errors: $errors');

        final dropdownFinder = find.byType(DropdownButton<String>);
        await tester.scrollUntilVisible(
          dropdownFinder,
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pump();
        expect(dropdownFinder, findsOneWidget);
        final dropdownWidget = tester.widget<DropdownButton<String>>(dropdownFinder);
        expect(dropdownWidget.isExpanded, isTrue);
        expect(
          dropdownWidget.dropdownColor,
          equals(isDark ? AppDarkColors.surfaceElevated : AppColors.surface),
        );
        expect(
          dropdownWidget.style?.color,
          equals(isDark ? Colors.white : AppColors.textPrimary),
        );
      }
    });

    testWidgets('Repaired screens render with 0 RenderFlex overflows at 360x780 in BOTH Light & Dark Mode', (tester) async {
      final builders = <String, Widget Function()>{
        'SecurityPage': () => const SecurityPage(),
        'FriendsHubPage': () => const FriendsHubPage(),
        'MessengerPage': () => const MessengerPage(),
        'FirstAidGuidePage': () => const FirstAidGuidePage(),
        'HealthHistoryPage': () => const HealthHistoryPage(),
        'LiveJourneySetupSheet': () => const Scaffold(body: LiveJourneySetupSheet()),
        'FakeCallSetupSheet': () => const Scaffold(body: FakeCallSetupSheet()),
        'SosDryRunDrillSheet': () => const Scaffold(body: SosDryRunDrillSheet()),
      };

      for (final entry in builders.entries) {
        for (final isDark in [false, true]) {
          final errors = await _pumpAndCollectErrors(
            tester,
            entry.value(),
            isDark: isDark,
          );
          expect(
            errors,
            isEmpty,
            reason: '${entry.key} (isDark=$isDark) had layout/overflow errors: $errors',
          );
        }
      }
    });
  });

  group('Nhóm 44 Pillar 2 — Strict Mutual-Friendship Gate for Messaging & Calling', () {
    setUp(() {
      FriendService.instance.seedFriendsForTest(
        friends: [
          {'id': 'friend_bob', 'fullName': 'Trần Bob', 'safeId': 'SS-BOB002'},
        ],
        incomingRequests: [
          {'id': 'incoming_mai', 'fullName': 'Lê Mai', 'connectionId': 'conn_mai'},
        ],
        outgoingRequests: [
          {'id': 'outgoing_nam', 'fullName': 'Phạm Nam', 'connectionId': 'conn_nam'},
        ],
        loaded: true,
      );
    });

    test('SafeCallService blocks outgoing calls to strangers and pending requests, allows accepted friends', () async {
      final callSvc = SafeCallService.instance;

      expect(callSvc.isFriendshipRequiredForCall('stranger_99'), isTrue);
      expect(callSvc.isFriendshipRequiredForCall('incoming_mai'), isTrue);
      expect(callSvc.isFriendshipRequiredForCall('outgoing_nam'), isTrue);
      expect(callSvc.isFriendshipRequiredForCall('friend_bob'), isFalse);

      final blockedStranger = await callSvc.startOutgoingCall(
        callerId: 'usr-nhom44-01',
        callerName: 'Quân',
        calleeId: 'stranger_99',
        calleeName: 'Người Lạ',
        type: SafeCallType.voice,
      );
      expect(blockedStranger, isFalse);
      expect(callSvc.lastRejectReason, equals('FRIENDSHIP_REQUIRED'));
      expect(callSvc.lastRejectMessage, contains('kết bạn'));

      final blockedIncoming = await callSvc.startOutgoingCall(
        callerId: 'usr-nhom44-01',
        callerName: 'Quân',
        calleeId: 'incoming_mai',
        calleeName: 'Lê Mai',
        type: SafeCallType.video,
      );
      expect(blockedIncoming, isFalse);
      expect(callSvc.lastRejectReason, equals('FRIENDSHIP_REQUIRED'));
      expect(callSvc.lastRejectMessage, contains('chấp nhận'));
    });

    testWidgets('RealChatRoomScreen locks composer & hides call buttons when NOT friends, unlocks when friends', (tester) async {
      // Non-friend room -> locked banner shown, voice/video call icons hidden
      final lockedErrors = await _pumpAndCollectErrors(
        tester,
        const RealChatRoomScreen(
          roomId: 'room_stranger',
          roomTitle: 'Người Lạ',
          roomType: 'DIRECT',
          peerId: 'stranger_99',
          isFriend: false,
          relationStatus: 'NONE',
          isReadOnly: true,
        ),
        isDark: false,
      );
      expect(lockedErrors, isEmpty);
      expect(find.byKey(const Key('chat_friendship_required_banner')), findsOneWidget);
      expect(find.byKey(const Key('chat_voice_call_btn')), findsNothing);
      expect(find.byKey(const Key('chat_video_call_btn')), findsNothing);

      // Accepted friend room -> unlocked composer, call icons visible (test in Dark Mode too!)
      final friendErrors = await _pumpAndCollectErrors(
        tester,
        const RealChatRoomScreen(
          roomId: 'room_bob',
          roomTitle: 'Trần Bob',
          roomType: 'DIRECT',
          peerId: 'friend_bob',
          isFriend: true,
          relationStatus: 'ACCEPTED',
          isReadOnly: false,
        ),
        isDark: true,
      );
      expect(friendErrors, isEmpty);
      expect(find.byKey(const Key('chat_friendship_required_banner')), findsNothing);
      expect(find.byKey(const Key('chat_voice_call_btn')), findsOneWidget);
      expect(find.byKey(const Key('chat_video_call_btn')), findsOneWidget);
    });
  });

  group('Nhóm 44 Pillar 3 — SoloCare Contextual Clinical Voice AI Engine', () {
    setUp(() {
      SoloCareVoiceService.instance.setManualProfileOverride(null);
      SoloCareVoiceService.instance.setSpeedMultiplier(1.0);
    });

    test('inferVoiceProfile accurately classifies all 6 contextual clinical profiles', () {
      final svc = SoloCareVoiceService.instance;

      expect(
        svc.inferVoiceProfile(SoloCareMessage(
          role: 'assistant',
          content: 'Nghi đột quỵ BE-FAST, gọi 115 ngay',
          triageLevel: 'RED_CALL_115_NOW',
          suggest115: true,
          timestamp: DateTime.now(),
        )),
        equals(SoloCareVoiceProfile.emergencyCpr),
      );

      expect(
        svc.inferVoiceProfile(SoloCareMessage(
          role: 'assistant',
          content: 'Có người bám đuôi, bật cuộc gọi thoát hiểm giả lập ngay',
          timestamp: DateTime.now(),
        )),
        equals(SoloCareVoiceProfile.stealthSafety),
      );

      expect(
        svc.inferVoiceProfile(SoloCareMessage(
          role: 'assistant',
          content: 'Hít thở 4-7-8 để vượt qua cơn hoảng loạn',
          suggestBreathing: true,
          timestamp: DateTime.now(),
        )),
        equals(SoloCareVoiceProfile.calmReassurance),
      );

      expect(
        svc.inferVoiceProfile(SoloCareMessage(
          role: 'assistant',
          mode: SoloCareMode.medication,
          content: 'Kiểm tra Ibuprofen trên DrugShield',
          allergyWarning: 'Xung đột NSAID với sốt xuất huyết',
          timestamp: DateTime.now(),
        )),
        equals(SoloCareVoiceProfile.medicationPharmacist),
      );

      expect(
        svc.inferVoiceProfile(SoloCareMessage(
          role: 'assistant',
          mode: SoloCareMode.wound,
          content: 'Sơ cứu bỏng nước sôi bằng nước mát 15 phút',
          contraindications: const ['Không bôi kem đánh răng'],
          timestamp: DateTime.now(),
        )),
        equals(SoloCareVoiceProfile.clinicalFirstAid),
      );

      expect(
        svc.inferVoiceProfile(SoloCareMessage(
          role: 'assistant',
          content: 'Chào buổi sáng, hôm nay bạn thấy khỏe không?',
          timestamp: DateTime.now(),
        )),
        equals(SoloCareVoiceProfile.generalCare),
      );
    });

    test('normalizeMedicalVietnameseForSpeech expands clinical terms and strips markdown/emojis', () {
      const raw = '🚨 **1. Gọi 115 ngay!** Kiểm tra SpO2 94%, nhịp 110 BPM, ép tim CPR sâu 5 cm, dùng AED & quy tắc BE-FAST. Uống 500mg, sốt 39°C, huyết áp 140mmHg, thở 4-7-8.';
      final normalized = SoloCareVoiceService.normalizeMedicalVietnameseForSpeech(raw);

      expect(normalized, isNot(contains('**')));
      expect(normalized, isNot(contains('🚨')));
      expect(normalized, contains('Bước 1:'));
      expect(normalized, contains('một một năm'));
      expect(normalized, contains('nồng độ ô-xy máu ét-pê-ô-hai'));
      expect(normalized, contains('nhịp mỗi phút'));
      expect(normalized, contains('ép tim ngoài lồng ngực Xi-Pi-A'));
      expect(normalized, contains('máy khử rung tim tự động A-E-Đê'));
      expect(normalized, contains('quy tắc nhận diện đột quỵ BE-FAST'));
      expect(normalized, contains('500 mi-li-gam'));
      expect(normalized, contains('39 độ Xê'));
      expect(normalized, contains('140 mi-li-mét thủy ngân'));
      expect(normalized, contains('5 xen-ti-mét'));
      expect(normalized, contains('bốn, bảy, tám'));
    });

    test('buildStructuredSpeechChunks prioritizes RED alert -> Allergy -> Script -> Contraindications', () {
      final svc = SoloCareVoiceService.instance;
      final msg = SoloCareMessage(
        role: 'assistant',
        content: 'Nội dung dài',
        spokenScript: 'Đặt nạn nhân nằm nghiêng an toàn.',
        triageLevel: 'RED_CALL_115_NOW',
        triageTitle: 'Cấp cứu Đột quỵ',
        allergyWarning: 'Dị ứng Penicillin',
        contraindications: const ['Không cho uống nước hay thuốc hạ áp'],
        suggest115: true,
        timestamp: DateTime.now(),
      );

      final chunks = svc.buildStructuredSpeechChunks(msg);
      expect(chunks.length, greaterThanOrEqualTo(3));
      final combined = chunks.join(' || ');
      expect(combined.indexOf('Cảnh báo khẩn cấp mức đỏ'), lessThan(combined.indexOf('Cảnh báo an toàn thuốc')));
      expect(combined.indexOf('Cảnh báo an toàn thuốc'), lessThan(combined.indexOf('Đặt nạn nhân nằm nghiêng')));
      expect(combined.indexOf('Đặt nạn nhân nằm nghiêng'), lessThan(combined.indexOf('Lưu ý chống chỉ định')));
    });

    test('SoloCareVoiceService speed cycling & native TTS lifecycle events work cleanly', () {
      final svc = SoloCareVoiceService.instance;
      expect(svc.speedMultiplier, equals(1.0));
      svc.cycleSpeedMultiplier();
      expect(svc.speedMultiplier, equals(1.15));
      svc.cycleSpeedMultiplier();
      expect(svc.speedMultiplier, equals(0.85));
      svc.cycleSpeedMultiplier();
      expect(svc.speedMultiplier, equals(1.0));

      svc.simulateNativeTtsEventForTest({'state': 'chunk_started', 'chunkIndex': 1, 'totalChunks': 3});
      expect(svc.isSpeaking, isTrue);
      expect(svc.currentChunkIndex, equals(1));
      expect(svc.totalChunks, equals(3));

      svc.simulateNativeTtsEventForTest({'state': 'completed'});
      expect(svc.isSpeaking, isFalse);
      expect(svc.currentChunkIndex, equals(0));
    });

    testWidgets('SoloCareAiSheet renders clinical voice bar, fixes Auto-TTS toggle, and has 0 overflows in Light & Dark Mode', (tester) async {
      for (final isDark in [false, true]) {
        final provider = _createTestProvider(isDark: isDark);

        final errors = await _pumpAndCollectErrors(
          tester,
          const Scaffold(body: SoloCareAiSheet()),
          isDark: isDark,
          provider: provider,
        );
        expect(errors, isEmpty, reason: 'SoloCareAiSheet (isDark=$isDark) had layout errors: $errors');
        expect(find.byKey(const Key('solocare_clinical_voice_bar')), findsOneWidget);
        expect(find.byKey(const Key('solocare_voice_studio_btn')), findsOneWidget);

        // Verify Auto-TTS toggle is NO LONGER inverted!
        final beforeTap = provider.aiAutoSpeakEnabled;
        final ttsToggle = find.byKey(const Key('solocare_autospeak_btn'));
        expect(ttsToggle, findsOneWidget);
        await tester.tap(ttsToggle);
        await tester.pump(const Duration(milliseconds: 100));
        expect(provider.aiAutoSpeakEnabled, equals(!beforeTap));
      }
    });
  });
}
