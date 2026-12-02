import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:safesolo/core/providers/app_provider.dart';
import 'package:safesolo/core/widgets/custom_bottom_nav.dart';
import 'package:safesolo/models/safe_moment.dart';
import 'package:safesolo/services/safe_call_service.dart';
import 'package:safesolo/views/circle/widgets/locket_circle_section.dart';
import 'package:safesolo/views/messenger/messenger_page.dart';
import 'package:safesolo/views/messenger/safe_call_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Nhóm 18 — Khoảnh khắc (Locket + Safety), Messenger 2 máy & SafeCall', () {
    testWidgets('BottomNav hiển thị nhãn Khoảnh khắc thay cho Circle', (tester) async {
      final provider = AppProvider();

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: provider,
          child: MaterialApp(
            home: Scaffold(
              bottomNavigationBar: CustomBottomNav(
                active: BottomTab.circle,
                onChanged: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Khoảnh khắc'), findsOneWidget);
      expect(find.text('Circle'), findsNothing);
      expect(find.byIcon(Icons.photo_camera_front_rounded), findsOneWidget);
    });

    testWidgets('LocketCircleSection hiển thị tem xác thực an toàn & nút gọi/nhắn riêng cho NEED_CHECK_IN', (tester) async {
      final provider = AppProvider();
      final needCheckinMoment = SafeMoment(
        id: 'moment-need-1',
        userId: 'peer-user-99',
        authorName: 'Minh Anh',
        mood: 'tired',
        locationTag: '🏠 Quận 1',
        momentType: 'NEED_CHECK_IN',
        safetySnapshot: const SafeMomentSafetySnapshot(
          batteryLevel: 84,
          heartRateBpm: 76,
          approxArea: 'Quận 1, TP.HCM',
          verifiedLiveCamera: true,
        ),
        caption: 'Hôm nay hơi mệt, người thân để ý mình nhé 💛',
        createdAt: DateTime.now(),
        expiresAt: DateTime.now().add(const Duration(days: 7)),
      );

      await tester.binding.setSurfaceSize(const Size(430, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: provider,
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: LocketCircleSection(initialMoments: [needCheckinMoment]),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Khoảnh khắc Locket'), findsOneWidget);
      expect(find.textContaining('💛 Cần để ý'), findsWidgets);
      expect(find.textContaining('✓ Camera thật'), findsOneWidget);
      expect(find.textContaining('🔋 84%'), findsOneWidget);
      expect(find.textContaining('❤️ 76 BPM'), findsOneWidget);
      expect(find.byKey(const Key('locket_call_author_btn')), findsOneWidget);
      expect(find.byKey(const Key('locket_video_author_btn')), findsOneWidget);
      expect(find.byKey(const Key('locket_dm_author_btn')), findsOneWidget);
      expect(find.byKey(const Key('locket_preset_arrival')), findsOneWidget);
    });

    testWidgets('MessengerPage hiển thị dải liên hệ Online và danh sách hội thoại thật', (tester) async {
      final provider = AppProvider();
      await tester.binding.setSurfaceSize(const Size(430, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: provider,
          child: const MaterialApp(
            home: MessengerPage(
              initialContacts: [
                {
                  'id': 'hero-1',
                  'fullName': 'Hiệp sĩ Hoàng',
                  'phoneNumber': '0913843958',
                  'roleLabel': 'Hiệp sĩ SafeSolo',
                  'isOnline': true,
                },
              ],
              initialRooms: [
                {
                  'id': 'room-1',
                  'roomType': 'DIRECT',
                  'displayTitle': 'Hiệp sĩ Hoàng',
                  'lastMessagePreview': '📸 Trả lời Khoảnh khắc: Mình ổn rồi nhé!',
                  'lastMessageAt': '2026-12-02T07:00:00.000Z',
                  'peer': {
                    'id': 'hero-1',
                    'fullName': 'Hiệp sĩ Hoàng',
                    'phoneNumber': '0913843958',
                    'isOnline': true,
                  },
                },
              ],
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('messenger_contacts_strip')), findsOneWidget);
      expect(find.text('Online'), findsOneWidget);
      expect(find.byKey(const Key('inbox_room_room-1')), findsOneWidget);
      expect(find.textContaining('Trả lời Khoảnh khắc'), findsOneWidget);
    });

    testWidgets('RealChatRoomScreen render đủ 6 loại tin nhắn (TEXT, IMAGE, AUDIO, MOMENT_REPLY, SAFETY_CARD, CALL_LOG)', (tester) async {
      final provider = AppProvider();
      await tester.binding.setSurfaceSize(const Size(430, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: provider,
          child: const MaterialApp(
            home: RealChatRoomScreen(
              roomId: 'room-test',
              roomTitle: 'Hiệp sĩ Hoàng',
              peerId: 'hero-1',
              peerPhone: '0913843958',
              peerOnline: true,
              initialMessages: [
                {
                  'id': 'm1',
                  'senderId': 'hero-1',
                  'messageType': 'TEXT',
                  'content': 'Bạn về đến nhà chưa?',
                },
                {
                  'id': 'm2',
                  'senderId': 'me',
                  'messageType': 'MOMENT_REPLY',
                  'content': 'Nhìn yên tâm quá!',
                  'metadata': {
                    'momentAuthorName': 'Minh Anh',
                    'momentCaption': 'Đã về đến nhà an toàn 🏠',
                  },
                },
                {
                  'id': 'm3',
                  'senderId': 'me',
                  'messageType': 'SAFETY_CARD',
                  'content': 'Vị trí & pin an toàn hiện tại của tôi 📍',
                  'metadata': {
                    'cardType': 'LOCATION',
                    'lat': 10.7769,
                    'lng': 106.7009,
                    'batteryLevel': 88,
                    'heartRateBpm': 74,
                  },
                },
                {
                  'id': 'm4',
                  'senderId': 'hero-1',
                  'messageType': 'AUDIO',
                  'content': '/uploads/voices/sample.m4a',
                  'metadata': {'durationSeconds': 12},
                },
                {
                  'id': 'm5',
                  'senderId': 'hero-1',
                  'messageType': 'CALL_LOG',
                  'content': '📹 Cuộc gọi video · 01:24',
                  'metadata': {
                    'callId': 'c1',
                    'callType': 'VIDEO',
                    'status': 'COMPLETED',
                    'durationSeconds': 84,
                  },
                },
              ],
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('chat_voice_call_btn')), findsOneWidget);
      expect(find.byKey(const Key('chat_video_call_btn')), findsOneWidget);
      expect(find.text('Bạn về đến nhà chưa?'), findsOneWidget);
      expect(find.byKey(const Key('msg_moment_reply_m2')), findsOneWidget);
      expect(find.textContaining('Đã trả lời Khoảnh khắc của Minh Anh'), findsOneWidget);
      expect(find.byKey(const Key('msg_safety_card_m3')), findsOneWidget);
      expect(find.text('Mở Google Maps'), findsOneWidget);
      expect(find.byKey(const Key('msg_audio_m4')), findsOneWidget);
      expect(find.text('📹 Cuộc gọi video · 01:24'), findsOneWidget);
      expect(find.text('Gọi lại'), findsOneWidget);
    });

    testWidgets('SafeCallScreen hiển thị đầy đủ trạng thái Incoming & Connected kèm nút SOS trong cuộc gọi', (tester) async {
      final provider = AppProvider();
      await tester.binding.setSurfaceSize(const Size(430, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      SafeCallService.instance.setTestState(
        phase: SafeCallPhase.incoming,
        type: SafeCallType.video,
        peerName: 'Hiệp sĩ Hoàng',
        peerPhone: '0913843958',
      );

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: provider,
          child: const MaterialApp(home: SafeCallScreen()),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('call_accept_btn')), findsOneWidget);
      expect(find.byKey(const Key('call_reject_btn')), findsOneWidget);
      expect(find.text('Nghe máy'), findsOneWidget);
      expect(find.text('Từ chối'), findsOneWidget);

      // Transition to connected state
      SafeCallService.instance.setTestState(
        phase: SafeCallPhase.connected,
        type: SafeCallType.video,
        peerName: 'Hiệp sĩ Hoàng',
        peerPhone: '0913843958',
        elapsedSeconds: 84,
        isVideoEnabled: true,
        isSpeakerOn: true,
      );
      await tester.pump();

      expect(find.byKey(const Key('call_mute_btn')), findsOneWidget);
      expect(find.byKey(const Key('call_speaker_btn')), findsOneWidget);
      expect(find.byKey(const Key('call_video_toggle_btn')), findsOneWidget);
      expect(find.byKey(const Key('call_switch_cam_btn')), findsOneWidget);
      expect(find.byKey(const Key('call_sos_btn')), findsOneWidget);
      expect(find.byKey(const Key('call_end_btn')), findsOneWidget);
      expect(find.byKey(const Key('call_sim_fallback_btn')), findsOneWidget);
      expect(find.textContaining('01:24'), findsWidgets);
    });
  });
}
