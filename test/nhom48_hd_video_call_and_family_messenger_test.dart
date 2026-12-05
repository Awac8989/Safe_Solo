import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:safesolo/core/app_theme.dart';
import 'package:safesolo/core/providers/app_provider.dart';
import 'package:safesolo/services/safe_call_service.dart';
import 'package:safesolo/services/safe_call_webrtc_engine.dart';
import 'package:safesolo/views/messenger/messenger_page.dart';
import 'package:safesolo/views/messenger/safe_call_screen.dart';

Future<List<FlutterErrorDetails>> _pumpAndCollectErrors(
  WidgetTester tester,
  Widget child, {
  required bool isDark,
  Size surface = const Size(360, 780),
  double textScale = 1.0,
}) async {
  final errors = <FlutterErrorDetails>[];
  final prevOnError = FlutterError.onError;
  FlutterError.onError = (details) {
    errors.add(details);
  };

  await tester.binding.setSurfaceSize(surface);
  addTearDown(() async {
    FlutterError.onError = prevOnError;
    await tester.binding.setSurfaceSize(null);
  });

  final provider = AppProvider();
  await tester.pumpWidget(
    ChangeNotifierProvider.value(
      value: provider,
      child: MaterialApp(
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
        builder: (context, widget) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
          ),
          child: widget!,
        ),
        home: child,
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  FlutterError.onError = prevOnError;
  return errors;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Nhóm 48 Trụ cột 1 — SafeCall 2.0 Ultra-Sharp HD Video (WebRTC + Camera2)', () {
    test('SafeCallWebRtcEngine ưu tiên codec H.264, bơm bitrate HD/FHD & ràng buộc 720p/1080p@30fps', () {
      const sampleSdp =
          'v=0\r\n'
          'o=- 123 2 IN IP4 127.0.0.1\r\n'
          's=-\r\n'
          't=0 0\r\n'
          'm=video 9 UDP/TLS/RTP/SAVPF 96 98 100\r\n'
          'c=IN IP4 0.0.0.0\r\n'
          'a=rtpmap:96 VP8/90000\r\n'
          'a=rtpmap:98 VP9/90000\r\n'
          'a=rtpmap:100 H264/90000\r\n'
          'a=fmtp:100 level-asymmetry-allowed=1;packetization-mode=1\r\n'
          'm=audio 9 UDP/TLS/RTP/SAVPF 111\r\n'
          'a=rtpmap:111 opus/48000/2\r\n';

      final hdSdp = SafeCallWebRtcEngine.optimizeSdpForSharpVideo(
        sampleSdp,
        SafeCallVideoQuality.hd,
      );
      expect(hdSdp, contains('m=video 9 UDP/TLS/RTP/SAVPF 100 96 98'));
      expect(hdSdp, contains('b=AS:2200'));
      expect(hdSdp, contains('x-google-min-bitrate=550'));
      expect(hdSdp, contains('x-google-start-bitrate=1200'));
      expect(hdSdp, contains('x-google-max-bitrate=2200'));

      final ultraSdp = SafeCallWebRtcEngine.optimizeSdpForSharpVideo(
        sampleSdp,
        SafeCallVideoQuality.ultra,
      );
      expect(ultraSdp, contains('b=AS:3500'));
      expect(ultraSdp, contains('x-google-max-bitrate=3500'));

      final hdConstraints = SafeCallWebRtcEngine.buildMediaConstraints(
        videoEnabled: true,
        frontCamera: true,
        quality: SafeCallVideoQuality.hd,
      );
      final videoMap = hdConstraints['video'] as Map<String, dynamic>;
      expect((videoMap['width'] as Map)['ideal'], equals(1280));
      expect((videoMap['height'] as Map)['ideal'], equals(720));
      expect((videoMap['frameRate'] as Map)['ideal'], equals(30));

      final fhdConstraints = SafeCallWebRtcEngine.buildMediaConstraints(
        videoEnabled: true,
        frontCamera: true,
        quality: SafeCallVideoQuality.ultra,
      );
      final fhdMap = fhdConstraints['video'] as Map<String, dynamic>;
      expect((fhdMap['width'] as Map)['ideal'], equals(1920));
      expect((fhdMap['height'] as Map)['ideal'], equals(1080));
    });

    testWidgets('SafeCallScreen hiển thị thanh điều khiển HD (Chất lượng, Fit mode, Flash) không overflow ở 360x780 @ 1.25x', (tester) async {
      SafeCallService.instance.setTestState(
        phase: SafeCallPhase.connected,
        type: SafeCallType.video,
        peerName: 'Mẹ Hoa',
        peerPhone: '0901234567',
        isVideoEnabled: true,
        isFrontCamera: true,
      );
      SafeCallService.instance.setVideoQuality(SafeCallVideoQuality.hd);

      final errors = await _pumpAndCollectErrors(
        tester,
        const SafeCallScreen(),
        isDark: true,
        surface: const Size(360, 780),
        textScale: 1.25,
      );
      expect(errors, isEmpty, reason: 'SafeCallScreen had layout errors: $errors');

      expect(find.byKey(const Key('call_hd_controls_bar')), findsOneWidget);
      expect(find.byKey(const Key('call_quality_btn')), findsOneWidget);
      expect(find.byKey(const Key('call_fit_mode_btn')), findsOneWidget);
      // Rear-camera LED flash button appears only after switching from front to rear camera
      expect(find.byKey(const Key('call_torch_btn')), findsNothing);
      await SafeCallService.instance.switchCamera();
      await tester.pump();
      expect(find.byKey(const Key('call_torch_btn')), findsOneWidget);
      expect(find.textContaining('HD 720p'), findsWidgets);

      // Cycle quality: HD 720p -> FHD 1080p -> SD 480p
      await tester.tap(find.byKey(const Key('call_quality_btn')));
      await tester.pump();
      expect(SafeCallService.instance.videoQuality, equals(SafeCallVideoQuality.ultra));

      // Toggle cover <-> contain fit mode
      final beforeFit = SafeCallService.instance.isVideoFillCover;
      final fitBtn = find.byKey(const Key('call_fit_mode_btn'));
      await tester.ensureVisible(fitBtn);
      await tester.pump();
      await tester.tap(fitBtn);
      await tester.pump();
      expect(SafeCallService.instance.isVideoFillCover, equals(!beforeFit));
      // Drain TopToast 2s dismiss timer cleanly
      await tester.pump(const Duration(seconds: 3));
    });
  });

  group('Nhóm 48 Trụ cột 2 — Tương tác Gia đình trực tiếp trong Messenger', () {
    testWidgets('MessengerPage hiển thị FamilyMessengerHubCard, cảnh báo Welfare Check & 4 bộ lọc không overflow (Light & Dark)', (tester) async {
      final hub = <String, dynamic>{
        'memberCount': 3,
        'onlineCount': 2,
        'peaceScore': 80,
        'familyRoom': {
          'id': 'room-fam',
          'roomType': 'GROUP',
          'displayTitle': 'Gia đình SafeSolo',
          'isFamilyRoom': true,
          'memberCount': 3,
          'onlineCount': 2,
          'unreadCount': 2,
        },
        'members': [
          {
            'id': 'u-mom',
            'fullName': 'Mẹ Hoa',
            'isOnline': true,
            'currentStatus': 'SAFE',
            'batteryLevel': 88,
          },
          {
            'id': 'u-dad',
            'fullName': 'Bố Minh',
            'isOnline': false,
            'currentStatus': 'WARNING',
            'batteryLevel': 42,
          },
        ],
        'activeWelfareAlerts': [
          {
            'userId': 'u-dad',
            'targetName': 'Bố Minh',
            'overdueMinutes': 35,
          },
        ],
      };

      final rooms = <Map<String, dynamic>>[
        {
          'id': 'room-fam',
          'roomType': 'GROUP',
          'displayTitle': 'Gia đình SafeSolo',
          'isFamilyRoom': true,
          'memberCount': 3,
          'onlineCount': 2,
          'lastMessagePreview': '👋 Đã mở Điểm danh Gia đình',
        },
        {
          'id': 'room-friend',
          'roomType': 'DIRECT',
          'displayTitle': 'Minh Khoa',
          'relationshipType': 'CLOSE_FRIEND',
          'isFamilyContact': false,
          'isFriend': true,
          'lastMessagePreview': 'Chiều nay đi cà phê nhé!',
          'peer': {'id': 'u-khoa', 'fullName': 'Minh Khoa', 'isOnline': true},
        },
        {
          'id': 'room-sos',
          'roomType': 'INCIDENT',
          'displayTitle': 'Phòng Cứu Hộ SOS',
          'isIncidentChannel': true,
          'lastMessagePreview': '🚨 KHẨN CẤP SOS — Cần hỗ trợ ngay!',
        },
      ];

      for (final isDark in [false, true]) {
        final errors = await _pumpAndCollectErrors(
          tester,
          MessengerPage(
            initialFamilyHub: hub,
            initialRooms: rooms,
            initialContacts: const [],
          ),
          isDark: isDark,
          surface: const Size(360, 780),
        );
        expect(errors, isEmpty, reason: 'MessengerPage (isDark=$isDark) had layout errors: $errors');
        expect(find.byKey(const Key('messenger_family_hub_card')), findsOneWidget);
        expect(find.byKey(const Key('family_hub_welfare_banner')), findsOneWidget);
        expect(find.byKey(const Key('family_open_group_btn')), findsOneWidget);
        expect(find.byKey(const Key('family_quick_safe_btn')), findsOneWidget);
        expect(find.byKey(const Key('family_rollcall_btn')), findsOneWidget);
        expect(find.byKey(const Key('family_med_remind_btn')), findsOneWidget);
      }

      // Test Inbox Filters: Gia đình vs Khẩn cấp
      final familyFilter = find.byKey(const Key('inbox_filter_family'));
      await tester.scrollUntilVisible(familyFilter, 200, scrollable: find.byType(Scrollable).first);
      await tester.tap(familyFilter);
      await tester.pump();
      expect(find.byKey(const Key('inbox_room_room-fam')), findsOneWidget);
      expect(find.byKey(const Key('inbox_room_room-friend')), findsNothing);

      final sosFilter = find.byKey(const Key('inbox_filter_sos'));
      await tester.ensureVisible(sosFilter);
      await tester.pump();
      await tester.tap(sosFilter);
      await tester.pump();
      expect(find.byKey(const Key('inbox_room_room-sos')), findsOneWidget);
      expect(find.byKey(const Key('inbox_room_room-fam')), findsNothing);
    });

    testWidgets('RealChatRoomScreen Nhóm Gia đình hiển thị tên người gửi, FamilyQuickActionBar & 6 thẻ tương tác 1 chạm', (tester) async {
      final messages = <Map<String, dynamic>>[
        {
          'id': 'm_rc',
          'senderId': 'u-mom',
          'senderName': 'Mẹ Hoa',
          'messageType': 'SAFETY_CARD',
          'content': 'Cả nhà ơi điểm danh bình an nào!',
          'metadata': {
            'cardType': 'FAMILY_ROLLCALL',
            'responses': <Map<String, dynamic>>[],
          },
        },
        {
          'id': 'm_ping',
          'senderId': 'u-dad',
          'senderName': 'Bố Minh',
          'messageType': 'SAFETY_CARD',
          'content': 'Con về tới nhà chưa?',
          'metadata': {
            'cardType': 'CARE_PING',
            'responses': <Map<String, dynamic>>[],
          },
        },
        {
          'id': 'm_med',
          'senderId': 'me',
          'senderName': 'Bạn',
          'messageType': 'SAFETY_CARD',
          'content': 'Nhắc mẹ uống thuốc sáng',
          'metadata': {
            'cardType': 'MEDICATION_REMINDER',
            'medicationName': 'Amlodipine 5mg',
            'dosage': '1 viên sau ăn',
            'scheduleTime': '08:00',
            'completed': false,
            'responses': <Map<String, dynamic>>[],
          },
        },
        {
          'id': 'm_welfare',
          'senderId': '',
          'senderName': 'Hệ thống',
          'messageType': 'SAFETY_CARD',
          'content': 'Bố Minh đã quá hạn điểm danh 30 phút.',
          'metadata': {
            'cardType': 'WELFARE_CHECK',
            'targetName': 'Bố Minh',
            'targetPhone': '0909123456',
            'batteryLevel': 42,
            'responses': <Map<String, dynamic>>[],
          },
        },
        {
          'id': 'm_sos',
          'senderId': 'u-dad',
          'senderName': 'Bố Minh',
          'messageType': 'SAFETY_CARD',
          'content': 'Khẩn cấp cần hỗ trợ ngay!',
          'metadata': {
            'cardType': 'SOS_EMERGENCY_CARD',
            'location': {'lat': 10.7769, 'lng': 106.7009},
            'batteryLevel': 18,
            'medicalSnapshot': {
              'bloodType': 'O-',
              'allergies': ['Penicillin'],
            },
          },
        },
      ];

      final errors = await _pumpAndCollectErrors(
        tester,
        RealChatRoomScreen(
          roomId: 'room-fam',
          roomTitle: 'Gia đình SafeSolo',
          roomType: 'GROUP',
          isFamilyRoom: true,
          memberCount: 3,
          onlineCount: 2,
          participants: const [
            {'id': 'me', 'fullName': 'Con An', 'isMe': true, 'isOnline': true},
            {'id': 'u-mom', 'fullName': 'Mẹ Hoa', 'isMe': false, 'isOnline': true, 'batteryLevel': 88},
            {'id': 'u-dad', 'fullName': 'Bố Minh', 'isMe': false, 'isOnline': false, 'batteryLevel': 42},
          ],
          initialMessages: messages,
        ),
        isDark: false,
        surface: const Size(390, 1200),
      );
      expect(errors, isEmpty, reason: 'Family RealChatRoomScreen had layout errors: $errors');

      // Group header + Family actions + Quick Action Bar
      expect(find.textContaining('3 thành viên'), findsOneWidget);
      expect(find.byKey(const Key('chat_family_rollcall_btn')), findsOneWidget);
      expect(find.byKey(const Key('chat_family_members_btn')), findsOneWidget);
      expect(find.byKey(const Key('chat_family_quick_bar')), findsOneWidget);
      expect(find.byKey(const Key('family_chip_safe_ok')), findsOneWidget);

      // Sender names shown in GROUP chat
      expect(find.text('Mẹ Hoa'), findsOneWidget);
      expect(find.text('Bố Minh'), findsWidgets);

      // Tap 1-tap response on FAMILY_ROLLCALL card
      expect(find.byKey(const Key('msg_safety_card_m_rc')), findsOneWidget);
      await tester.tap(find.byKey(const Key('card_action_m_rc_SAFE_OK')));
      await tester.pump();
      expect(find.textContaining('Đã phản hồi (1):'), findsOneWidget);

      // Scroll down to verify MEDICATION_REMINDER & red SOS_EMERGENCY_CARD with nested location + medical snapshot
      final medBtn = find.byKey(const Key('card_action_m_med_MED_TAKEN'));
      await tester.scrollUntilVisible(medBtn, 250, scrollable: find.byType(Scrollable).first);
      expect(find.textContaining('Amlodipine 5mg'), findsOneWidget);
      await tester.tap(medBtn);
      await tester.pump();
      expect(find.textContaining('Đã uống thuốc đúng giờ'), findsOneWidget);

      final sosCard = find.byKey(const Key('msg_safety_card_m_sos'));
      await tester.scrollUntilVisible(sosCard, 300, scrollable: find.byType(Scrollable).first);
      expect(find.textContaining('KHẨN CẤP SOS GIA ĐÌNH'), findsOneWidget);
      expect(find.textContaining('Nhóm máu O-'), findsOneWidget);
      expect(find.textContaining('Penicillin'), findsOneWidget);
      expect(find.text('Mở Google Maps cứu hộ ngay'), findsOneWidget);
    });
  });
}
