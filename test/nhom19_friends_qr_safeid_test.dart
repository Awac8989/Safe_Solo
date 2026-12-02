import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:safesolo/core/providers/app_provider.dart';
import 'package:safesolo/services/friend_service.dart';
import 'package:safesolo/views/friends/friends_hub_page.dart';
import 'package:safesolo/views/friends/safety_ping_dialog.dart';
import 'package:safesolo/views/friends/universal_qr_scanner_screen.dart';
import 'package:safesolo/views/home/widgets/quick_safety_convenience_dock.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Nhóm 19 — Kết bạn QR / SafeID, Speed Dial, Hỏi thăm 1 chạm & Chế độ Ngủ', () {
    test('SafeSoloQrRouter phân loại chính xác 4 định dạng QR hệ sinh thái SafeSolo', () {
      expect(
        SafeSoloQrRouter.classify('safesolo://connect?id=SS-843958&t=123.abc').kind,
        SafeSoloQrKind.connectFriend,
      );
      expect(
        SafeSoloQrRouter.classify('SS-889999').kind,
        SafeSoloQrKind.connectFriend,
      );
      expect(
        SafeSoloQrRouter.classify('0913843958').kind,
        SafeSoloQrKind.connectFriend,
      );
      expect(
        SafeSoloQrRouter.classify('safesolo://server?url=http://192.168.1.10:4000/api').kind,
        SafeSoloQrKind.serverConfig,
      );
      expect(
        SafeSoloQrRouter.classify('https://safesolo.app/safetags/STAG-F5C024').kind,
        SafeSoloQrKind.safeTagIce,
      );
      expect(
        SafeSoloQrRouter.classify('https://safesolo.app/invite/ABC123').kind,
        SafeSoloQrKind.externalLink,
      );
    });

    testWidgets('FriendsHubPage hiển thị Bạn bè, Lời mời (badge đỏ) & Thẻ QR SafeID', (tester) async {
      final provider = AppProvider();
      FriendService.instance.setTestState(
        myCard: {
          'safeId': 'SS-889999',
          'qrPayload': 'safesolo://connect?id=SS-889999&t=test',
        },
        friends: [
          {
            'connectionId': 'conn-1',
            'id': 'hero-1',
            'safeId': 'SS-843958',
            'fullName': 'Hiệp sĩ Hoàng',
            'phoneNumber': '0913843958',
            'relationshipType': 'GUARDIAN_SOS',
            'isOnline': true,
            'isSleeping': false,
            'isFavorite': true,
          },
        ],
        incomingRequests: [
          {
            'connectionId': 'req-1',
            'id': 'user-2',
            'safeId': 'SS-112233',
            'fullName': 'Lan Anh Hàng Xóm',
            'relationshipLabel': 'Hàng xóm / Cùng khu trọ',
          },
        ],
      );

      await tester.binding.setSurfaceSize(const Size(430, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: provider,
          child: const MaterialApp(home: FriendsHubPage()),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('friends_hub_page')), findsOneWidget);
      expect(find.text('Hiệp sĩ Hoàng'), findsOneWidget);
      expect(find.text('🛡️ Bảo hộ SOS'), findsOneWidget);
      expect(find.text('Hỏi thăm'), findsOneWidget);

      // Switch to tab 2 (QR & SafeID)
      await tester.tap(find.text('QR & SafeID'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('my_safeid_qr_card')), findsOneWidget);
      expect(find.text('SafeID: SS-889999'), findsOneWidget);
      expect(find.byKey(const Key('friend_lookup_input')), findsOneWidget);
    });

    testWidgets('SafetyPingDialog render đủ 4 nút trả lời 1 chạm và kích hoạt phản hồi', (tester) async {
      final provider = AppProvider();
      String? capturedReply;

      await tester.binding.setSurfaceSize(const Size(430, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: provider,
          child: MaterialApp(
            home: Scaffold(
              body: SafetyPingDialog(
                pingId: 'ping-1',
                fromUserId: 'hero-1',
                fromUserName: 'Hiệp sĩ Hoàng',
                message: 'Bạn về đến nhà an toàn chưa?',
                onQuickReplyOverride: (r) async {
                  capturedReply = r;
                },
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('safety_ping_dialog')), findsOneWidget);
      expect(find.byKey(const Key('ping_reply_ok')), findsOneWidget);
      expect(find.byKey(const Key('ping_reply_home')), findsOneWidget);
      expect(find.byKey(const Key('ping_reply_busy')), findsOneWidget);
      expect(find.byKey(const Key('ping_reply_call')), findsOneWidget);

      await tester.tap(find.byKey(const Key('ping_reply_ok')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      expect(capturedReply, contains('Mình ổn'));
    });

    testWidgets('QuickSafetyConvenienceDock render Speed Dial, Quét QR & Chế độ Ngủ 8h không tràn pixel', (tester) async {
      final provider = AppProvider();
      FriendService.instance.setTestState(
        speedDial: [
          {
            'id': 'hero-1',
            'fullName': 'Hiệp sĩ Hoàng',
            'phoneNumber': '0913843958',
            'isOnline': true,
            'isSleeping': false,
          },
        ],
      );

      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: provider,
          child: const MaterialApp(
            home: Scaffold(
              body: Padding(
                padding: EdgeInsets.all(16),
                child: QuickSafetyConvenienceDock(),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('quick_safety_convenience_dock')), findsOneWidget);
      expect(find.byKey(const Key('dock_scan_qr_btn')), findsOneWidget);
      expect(find.byKey(const Key('dock_sleep_toggle_btn')), findsOneWidget);
      expect(find.byKey(const Key('speed_dial_hero-1')), findsOneWidget);
    });

    testWidgets('UniversalQrScannerScreen render khung ngắm QR, Đèn pin, Ảnh QR & Nhập SafeID', (tester) async {
      final provider = AppProvider();
      await tester.binding.setSurfaceSize(const Size(430, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: provider,
          child: const MaterialApp(home: UniversalQrScannerScreen()),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('universal_qr_scanner_screen')), findsOneWidget);
      expect(find.byKey(const Key('qr_torch_btn')), findsOneWidget);
      expect(find.byKey(const Key('qr_gallery_btn')), findsOneWidget);
      expect(find.byKey(const Key('qr_my_code_btn')), findsOneWidget);
      expect(find.byKey(const Key('qr_manual_id_btn')), findsOneWidget);
    });
  });
}
