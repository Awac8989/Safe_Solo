import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:safesolo/core/app_theme.dart';
import 'package:safesolo/core/providers/app_provider.dart';
import 'package:safesolo/services/friend_service.dart';
import 'package:safesolo/views/messenger/messenger_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FriendService.instance.seedFriendsForTest(
      friends: const [
        {'id': 'u-friend-1', 'fullName': 'Cát Tường', 'relationshipType': 'CLOSE_FRIEND'},
        {'id': 'u-friend-fam', 'fullName': 'Mẹ Hoa', 'relationshipType': 'GUARDIAN_SOS'},
      ],
      loaded: true,
    );
  });

  group('Nhóm 73 — Phân loại Chat sạch & Chỉ hiển thị bạn bè đã kết bạn 2 chiều', () {
    test('1. filterAcceptedContacts strictly hides non-friends (including ADMIN_DIRECT) by default', () {
      final raw = <Map<String, dynamic>>[
        {'id': 'u-friend-1', 'fullName': 'Cát Tường', 'isFriend': true, 'relationStatus': 'ACCEPTED'},
        {'id': 'u-admin', 'fullName': 'SafeSolo Admin', 'isFriend': false, 'isAdminDirect': true, 'relationStatus': 'ADMIN_DIRECT'},
        {'id': 'u-stranger', 'fullName': 'Người Lạ', 'isFriend': false, 'relationStatus': 'NONE'},
        {'id': 'u-pending', 'fullName': 'Đang Chờ', 'isFriend': false, 'relationStatus': 'PENDING_OUTGOING'},
        {'id': 'u-blocked', 'fullName': 'Bị Chặn', 'isFriend': false, 'relationStatus': 'BLOCKED'},
      ];

      final filtered = MessengerPage.filterAcceptedContacts(
        raw,
        hasLoadedFriends: true,
        isAcceptedFriend: (id) => id == 'u-friend-1',
      );
      expect(filtered.map((e) => e['id']).toList(), ['u-friend-1']);
    });

    test('2. resolveDirectRoomIsMutualFriend & classifyInboxRoom cleanly separate all 5 categories', () {
      bool isAccepted(String id) => id == 'u-friend-1' || id == 'u-friend-fam';

      expect(
        MessengerPage.classifyInboxRoom(
          {
            'roomType': 'DIRECT',
            'isFriend': true,
            'relationStatus': 'ACCEPTED',
            'peer': {'id': 'u-friend-1'},
          },
          hasLoadedFriends: true,
          isAcceptedFriend: isAccepted,
        ),
        'FRIENDS',
      );
      expect(
        MessengerPage.classifyInboxRoom(
          {
            'roomType': 'DIRECT',
            'isFriend': true,
            'isFamilyContact': true,
            'relationshipType': 'GUARDIAN_SOS',
            'relationStatus': 'ACCEPTED',
            'peer': {'id': 'u-friend-fam'},
          },
          hasLoadedFriends: true,
          isAcceptedFriend: isAccepted,
        ),
        'FRIENDS',
      );
      expect(
        MessengerPage.classifyInboxRoom(
          {
            'roomType': 'DIRECT',
            'isFriend': false,
            'isAdminDirect': true,
            'relationStatus': 'ADMIN_DIRECT',
            'peer': {'id': 'u-admin'},
          },
          hasLoadedFriends: true,
          isAcceptedFriend: isAccepted,
        ),
        'UNFRIENDED',
      );
      expect(
        MessengerPage.classifyInboxRoom(
          {
            'roomType': 'DIRECT',
            'isFriend': false,
            'relationStatus': 'NONE',
            'peer': {'id': 'u-stranger'},
          },
          hasLoadedFriends: true,
          isAcceptedFriend: isAccepted,
        ),
        'UNFRIENDED',
      );
      expect(
        MessengerPage.classifyInboxRoom(
          {
            'roomType': 'DIRECT',
            'isFriend': false,
            'relationStatus': 'BLOCKED',
            'peer': {'id': 'u-blocked'},
          },
          hasLoadedFriends: true,
          isAcceptedFriend: isAccepted,
        ),
        'BLOCKED',
      );
      expect(
        MessengerPage.classifyInboxRoom(
          {'roomType': 'GROUP', 'isFamilyRoom': true},
          hasLoadedFriends: true,
          isAcceptedFriend: isAccepted,
        ),
        'FAMILY',
      );
      expect(
        MessengerPage.classifyInboxRoom(
          {'roomType': 'INCIDENT', 'isIncidentChannel': true},
          hasLoadedFriends: true,
          isAcceptedFriend: isAccepted,
        ),
        'SOS',
      );
    });

    testWidgets('3. MessengerPage defaults to FRIENDS tab, hides strangers/SOS/blocked & renders 0 overflow (Light & Dark @ 1.3x)', (tester) async {
      final rooms = <Map<String, dynamic>>[
        {
          'id': 'r-friend',
          'roomType': 'DIRECT',
          'displayTitle': 'Cát Tường',
          'isFriend': true,
          'isMutualFriend': true,
          'relationStatus': 'ACCEPTED',
          'relationshipType': 'CLOSE_FRIEND',
          'lastMessagePreview': 'Hôm nay đi đâu không?',
          'peer': {'id': 'u-friend-1', 'fullName': 'Cát Tường', 'isOnline': true},
        },
        {
          'id': 'r-friend-fam',
          'roomType': 'DIRECT',
          'displayTitle': 'Mẹ Hoa',
          'isFriend': true,
          'isMutualFriend': true,
          'isFamilyContact': true,
          'relationStatus': 'ACCEPTED',
          'relationshipType': 'GUARDIAN_SOS',
          'lastMessagePreview': 'Con ăn cơm chưa?',
          'peer': {'id': 'u-friend-fam', 'fullName': 'Mẹ Hoa', 'isOnline': true},
        },
        {
          'id': 'r-stranger',
          'roomType': 'DIRECT',
          'displayTitle': 'Bà Hoàng Thị Mai',
          'isFriend': false,
          'isMutualFriend': false,
          'relationStatus': 'NONE',
          'lastMessagePreview': 'Xin chào',
          'peer': {'id': 'u-stranger', 'fullName': 'Bà Hoàng Thị Mai'},
        },
        {
          'id': 'r-admin-unfriended',
          'roomType': 'DIRECT',
          'displayTitle': 'SafeSolo Admin',
          'isFriend': false,
          'isMutualFriend': false,
          'isAdminDirect': true,
          'relationStatus': 'ADMIN_DIRECT',
          'lastMessagePreview': 'Hỗ trợ từ Admin',
          'peer': {'id': 'u-admin', 'fullName': 'SafeSolo Admin'},
        },
        {
          'id': 'r-blocked',
          'roomType': 'DIRECT',
          'displayTitle': 'Người Bị Chặn',
          'isFriend': false,
          'isBlocked': true,
          'relationStatus': 'BLOCKED',
          'lastMessagePreview': 'Tin bị chặn',
          'peer': {'id': 'u-blocked', 'fullName': 'Người Bị Chặn'},
        },
        {
          'id': 'r-family-group',
          'roomType': 'GROUP',
          'displayTitle': 'Gia đình SafeSolo',
          'isFamilyRoom': true,
          'memberCount': 3,
          'onlineCount': 2,
          'lastMessagePreview': 'Cả nhà bình an nhé!',
        },
        {
          'id': 'r-sos-1',
          'roomType': 'INCIDENT',
          'displayTitle': 'Phòng Cứu Hộ SOS',
          'isIncidentChannel': true,
          'lastMessagePreview': '🚨 Cần hỗ trợ gấp!',
        },
      ];

      for (final isDark in [false, true]) {
        final errors = <FlutterErrorDetails>[];
        final prev = FlutterError.onError;
        FlutterError.onError = (d) => errors.add(d);

        await tester.binding.setSurfaceSize(const Size(360, 780));
        final provider = AppProvider();

        try {
          await tester.pumpWidget(
            ChangeNotifierProvider<AppProvider>.value(
              value: provider,
              child: MaterialApp(
                theme: AppTheme.light,
                darkTheme: AppTheme.dark,
                themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
                builder: (ctx, child) => MediaQuery(
                  data: MediaQuery.of(ctx).copyWith(textScaler: const TextScaler.linear(1.3)),
                  child: child!,
                ),
                home: MessengerPage(
                  key: ValueKey('messenger_page_$isDark'),
                  initialNotes: const [
                    {
                      'userId': 'u-me',
                      'isMe': true,
                      'fullName': 'Bạn',
                      'emoji': '🏠',
                      'text': 'Đã về nhà an toàn',
                    },
                  ],
                  initialRooms: rooms,
                  initialContacts: const [
                    {'id': 'u-friend-1', 'fullName': 'Cát Tường', 'isFriend': true, 'relationStatus': 'ACCEPTED', 'isOnline': true},
                  ],
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Scroll down to inbox section
          await tester.scrollUntilVisible(
            find.byKey(const Key('inbox_filter_friends')),
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();

          // Default tab = FRIENDS: ONLY accepted friends (including GUARDIAN_SOS friend) are visible!
          expect(find.byKey(const Key('inbox_room_r-friend')), findsOneWidget);
          expect(find.byKey(const Key('inbox_room_r-friend-fam')), findsOneWidget);
          expect(find.byKey(const Key('inbox_room_r-stranger')), findsNothing);
          expect(find.byKey(const Key('inbox_room_r-admin-unfriended')), findsNothing);
          expect(find.byKey(const Key('inbox_room_r-blocked')), findsNothing);
          expect(find.byKey(const Key('inbox_room_r-family-group')), findsNothing);
          expect(find.byKey(const Key('inbox_room_r-sos-1')), findsNothing);

          // Tap FAMILY tab: Family group + GUARDIAN_SOS friend appear; CLOSE_FRIEND hidden
          final familyChip = find.byKey(const Key('inbox_filter_family'));
          await tester.ensureVisible(familyChip);
          await tester.pumpAndSettle();
          await tester.tap(familyChip);
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('inbox_room_r-family-group')), findsOneWidget);
          expect(find.byKey(const Key('inbox_room_r-friend-fam')), findsOneWidget);
          expect(find.byKey(const Key('inbox_room_r-friend')), findsNothing);

          // Tap SOS tab: only incident room appears
          final sosChip = find.byKey(const Key('inbox_filter_sos'));
          await tester.ensureVisible(sosChip);
          await tester.pumpAndSettle();
          await tester.tap(sosChip);
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('inbox_room_r-sos-1')), findsOneWidget);
          expect(find.byKey(const Key('inbox_room_r-friend')), findsNothing);

          // Tap UNFRIENDED tab: stranger & non-friend admin appear with notice; BLOCKED still hidden
          final unfriendedChip = find.byKey(const Key('inbox_filter_unfriended'));
          await tester.ensureVisible(unfriendedChip);
          await tester.pumpAndSettle();
          await tester.tap(unfriendedChip);
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('inbox_unfriended_notice')), findsOneWidget);
          expect(find.byKey(const Key('inbox_room_r-stranger')), findsOneWidget);
          expect(find.byKey(const Key('inbox_room_r-admin-unfriended')), findsOneWidget);
          expect(find.byKey(const Key('inbox_room_r-blocked')), findsNothing);
          expect(find.byKey(const Key('inbox_room_r-friend')), findsNothing);

          expect(errors, isEmpty, reason: 'Layout/overflow errors (isDark=$isDark): $errors');
        } finally {
          FlutterError.onError = prev;
          provider.dispose();
          await tester.binding.setSurfaceSize(null);
        }
      }
    });

    test('4. AppProvider.syncUnreadFromInbox ignores unread counts from hidden UNFRIENDED/BLOCKED rooms', () {
      final provider = AppProvider();
      addTearDown(provider.dispose);

      provider.syncUnreadFromInbox([
        {'id': 'r-friend', 'roomType': 'DIRECT', 'isFriend': true, 'chatCategory': 'FRIENDS', 'unreadCount': 2},
        {'id': 'r-fam', 'roomType': 'GROUP', 'isFamilyRoom': true, 'chatCategory': 'FAMILY', 'unreadCount': 1},
        {'id': 'r-stranger', 'roomType': 'DIRECT', 'isFriend': false, 'chatCategory': 'UNFRIENDED', 'unreadCount': 9},
        {'id': 'r-blocked', 'roomType': 'DIRECT', 'isFriend': false, 'relationStatus': 'BLOCKED', 'unreadCount': 4},
      ]);

      expect(provider.totalUnreadChatCount, 3);
      expect(provider.unreadCountForRoom('r-friend'), 2);
      expect(provider.unreadCountForRoom('r-fam'), 1);
      expect(provider.unreadCountForRoom('r-stranger'), 0);
      expect(provider.unreadCountForRoom('r-blocked'), 0);
    });
  });
}
