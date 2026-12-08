import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:safesolo/core/providers/app_provider.dart';
import 'package:safesolo/views/messenger/messenger_page.dart';
import 'package:safesolo/views/messenger/widgets/chat_message_enhancements.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  AppProvider buildProvider() {
    final p = AppProvider();
    p.setUserForTest(
      const User(
        id: 'me-1',
        name: 'Đoàn Minh Quân',
        email: 'quan@gmail.com',
        phoneNumber: '0901234567',
        timerIntervalMinutes: 720,
        currentStatus: 'SAFE',
        quietHoursStart: '23:00',
        quietHoursEnd: '06:00',
        falseAlertGraceMinutes: 3,
      ),
    );
    return p;
  }

  group('Nhóm 52 — Bubble Alignment (Left vs Right) & Unaccepted Contact Filter', () {
    testWidgets('1. Peer bubble pins LEFT and own bubble pins RIGHT at pixel level (400x800)', (tester) async {
      final provider = buildProvider();
      addTearDown(provider.dispose);

      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final now = DateTime(2026, 12, 8, 15, 45);
      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: MaterialApp(
            home: RealChatRoomScreen(
              roomId: 'room-align-52',
              roomTitle: 'Truongsonvipro1 User',
              roomType: 'DIRECT',
              peerId: 'peer-1',
              isFriend: true,
              relationStatus: 'ACCEPTED',
              initialMessages: [
                {
                  'id': 'm-peer',
                  'roomId': 'room-align-52',
                  'senderId': 'peer-1',
                  'senderName': 'Truongsonvipro1 User',
                  'messageType': 'TEXT',
                  'content': 'Chào bạn',
                  'createdAt': now.toIso8601String(),
                },
                {
                  'id': 'm-mine',
                  'roomId': 'room-align-52',
                  'senderId': 'me-1',
                  'senderName': 'Đoàn Minh Quân',
                  'messageType': 'TEXT',
                  'content': 'oke',
                  'createdAt': now.add(const Duration(minutes: 1)).toIso8601String(),
                },
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final peerFinder = find.text('Chào bạn');
      final mineFinder = find.text('oke');
      expect(peerFinder, findsOneWidget);
      expect(mineFinder, findsOneWidget);

      final peerLeft = tester.getTopLeft(peerFinder).dx;
      final peerRight = tester.getTopRight(peerFinder).dx;
      final mineLeft = tester.getTopLeft(mineFinder).dx;
      final mineRight = tester.getTopRight(mineFinder).dx;

      expect(peerLeft, lessThan(60), reason: 'Tin nhắn của đối phương phải nằm bên TRÁI (left=$peerLeft)');
      expect(peerRight, lessThan(260), reason: 'Tin nhắn ngắn của đối phương không được tràn sang phải');
      expect(mineRight, greaterThan(300), reason: 'Tin nhắn của mình phải nằm sát bên PHẢI (right=$mineRight)');
      expect(mineLeft, greaterThan(peerLeft), reason: 'Tin nhắn của mình phải nằm bên phải tin của đối phương');
      expect(mineRight, greaterThan(peerRight), reason: 'Mép phải tin mình ($mineRight) phải lớn hơn mép phải tin đối phương ($peerRight)');
    });

    testWidgets('2. Deleted messages (SwipeToReplyWrapper disabled) keep LEFT vs RIGHT alignment', (tester) async {
      final provider = buildProvider();
      addTearDown(provider.dispose);

      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final now = DateTime(2026, 12, 8, 16, 0);
      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: MaterialApp(
            home: RealChatRoomScreen(
              roomId: 'room-del-52',
              roomTitle: 'Bạn thân',
              roomType: 'DIRECT',
              peerId: 'peer-1',
              isFriend: true,
              relationStatus: 'ACCEPTED',
              initialMessages: [
                {
                  'id': 'm-del-peer',
                  'roomId': 'room-del-52',
                  'senderId': 'peer-1',
                  'messageType': 'TEXT',
                  'content': '',
                  'isDeleted': true,
                  'createdAt': now.toIso8601String(),
                },
                {
                  'id': 'm-del-mine',
                  'roomId': 'room-del-52',
                  'senderId': 'me-1',
                  'messageType': 'TEXT',
                  'content': '',
                  'isDeleted': true,
                  'createdAt': now.add(const Duration(minutes: 1)).toIso8601String(),
                },
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final recalled = find.text('Tin nhắn đã được thu hồi');
      expect(recalled, findsNWidgets(2));

      final peerLeft = tester.getTopLeft(recalled.at(0)).dx;
      final mineRight = tester.getTopRight(recalled.at(1)).dx;
      expect(peerLeft, lessThan(60), reason: 'Tin thu hồi của đối phương vẫn nằm bên TRÁI');
      expect(mineRight, greaterThan(340), reason: 'Tin thu hồi của mình vẫn nằm bên PHẢI');
    });

    testWidgets('3. SwipeToReplyWrapper keeps stable Dismissible ValueKey across rebuilds', (tester) async {
      Widget buildWrapper(String label) => MaterialApp(
            home: Scaffold(
              body: SwipeToReplyWrapper(
                itemKey: 'msg-stable-1',
                onReply: () {},
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Text(label),
                ),
              ),
            ),
          );

      await tester.pumpWidget(buildWrapper('Lần 1'));
      final key1 = tester.widget<Dismissible>(find.byType(Dismissible)).key;
      expect(key1, const ValueKey('swipe_msg-stable-1'));

      await tester.pumpWidget(buildWrapper('Lần 2'));
      final key2 = tester.widget<Dismissible>(find.byType(Dismissible)).key;
      expect(key2, equals(key1));
    });

    test('4. filterAcceptedContacts drops unaccepted heroes/doctors and merges accepted friends fallback', () {
      final legacyServerContacts = [
        {
          'id': 'doc-1',
          'fullName': 'BS. CKII Nguyễn Văn A',
          'roleLabel': 'Hiệp sĩ',
          'isOnline': false,
        },
        {
          'id': 'doc-2',
          'fullName': 'BS. Trần Thị B',
          'roleLabel': 'Hiệp sĩ',
          'isFriend': false,
        },
        {
          'id': 'pending-1',
          'fullName': 'Doan Min',
          'relationStatus': 'PENDING',
          'isFriend': true,
        },
        {
          'id': 'friend-1',
          'fullName': 'Truongsonvipro1 User',
          'isOnline': true,
        },
      ];

      final acceptedIds = {'friend-1', 'friend-2'};

      // Scenario A: FriendService đã tải xong danh sách bạn bè ACCEPTED
      final filteredLoaded = MessengerPage.filterAcceptedContacts(
        legacyServerContacts,
        hasLoadedFriends: true,
        isAcceptedFriend: acceptedIds.contains,
        acceptedFriendsFallback: [
          {
            'id': 'friend-1',
            'fullName': 'Truongsonvipro1 User',
            'relationshipType': 'CLOSE_FRIEND',
          },
          {
            'id': 'friend-2',
            'fullName': 'Mẹ Hoa',
            'relationshipType': 'GUARDIAN_SOS',
            'isOnline': false,
          },
        ],
      );
      expect(filteredLoaded.map((e) => e['id']).toList(), ['friend-1', 'friend-2']);

      // Scenario B: FriendService chưa tải xong -> chỉ giữ contact có cờ isFriend == true hợp lệ
      final filteredNotLoaded = MessengerPage.filterAcceptedContacts(
        legacyServerContacts,
        hasLoadedFriends: false,
        isAcceptedFriend: (_) => false,
      );
      expect(filteredNotLoaded, isEmpty);
    });

    test('5. resolveDirectRoomIsFriend & formatContactRoleSubtitle handle legacy & modern payloads', () {
      // Legacy backend room (missing isFriend) + FriendService loaded -> cross-checks accepted set
      expect(
        MessengerPage.resolveDirectRoomIsFriend(
          {'roomType': 'DIRECT'},
          peerId: 'stranger-1',
          hasLoadedFriends: true,
          isAcceptedFriend: (id) => id == 'friend-1',
        ),
        isFalse,
      );
      expect(
        MessengerPage.resolveDirectRoomIsFriend(
          {'roomType': 'DIRECT'},
          peerId: 'friend-1',
          hasLoadedFriends: true,
          isAcceptedFriend: (id) => id == 'friend-1',
        ),
        isTrue,
      );
      // Legacy widget test (FriendService not loaded, isFriend null) -> preserves true
      expect(
        MessengerPage.resolveDirectRoomIsFriend(
          {'roomType': 'DIRECT'},
          peerId: 'hero-1',
          hasLoadedFriends: false,
          isAcceptedFriend: (_) => false,
        ),
        isTrue,
      );

      // Contact chip role subtitle formatting (never truncates 'Hiệp sĩ' -> 'Hiệp')
      expect(
        MessengerPage.formatContactRoleSubtitle({'relationshipType': 'GUARDIAN_SOS'}),
        'Gia đình',
      );
      expect(
        MessengerPage.formatContactRoleSubtitle({'relationshipType': 'NEIGHBOR'}),
        'Hàng xóm',
      );
      expect(
        MessengerPage.formatContactRoleSubtitle({'relationshipType': 'CLOSE_FRIEND'}),
        'Bạn bè',
      );
      expect(
        MessengerPage.formatContactRoleSubtitle({'roleLabel': '🛡️ Bảo hộ SOS'}),
        'Gia đình',
      );
      expect(
        MessengerPage.formatContactRoleSubtitle({'roleLabel': 'Hiệp sĩ SafeSolo'}),
        'Hiệp sĩ SafeSolo',
      );
    });
  });
}
