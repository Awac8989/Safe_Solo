import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:safesolo/core/app_theme.dart';
import 'package:safesolo/core/providers/app_provider.dart';
import 'package:safesolo/models/user_model.dart';
import 'package:safesolo/services/friend_service.dart';
import 'package:safesolo/services/safe_call_service.dart';
import 'package:safesolo/views/messenger/messenger_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Nhóm 68 — Admin Direct Messaging & Calling Privilege', () {
    test('1. UserModel & User parse role and expose isAdmin accurately', () {
      final adminModel = UserModel.fromJson({
        '_id': 'u_admin',
        'fullName': 'SafeSolo companyVN',
        'phoneNumber': '0917747837',
        'role': 'admin',
        'timerIntervalMinutes': 720,
        'currentStatus': 'SAFE',
        'quietHoursStart': '23:00',
        'quietHoursEnd': '06:00',
        'falseAlertGraceMinutes': 3,
        'emergencyContacts': const [],
      });
      expect(adminModel.role, 'admin');
      expect(adminModel.isAdmin, isTrue);

      final adminUser = User.fromUserModel(adminModel, email: 'safesolocompanyvn@gmail.com');
      expect(adminUser.isAdmin, isTrue);
      expect(User.fromJson(adminUser.toJson()).isAdmin, isTrue);

      final heroModel = UserModel.fromJson({
        '_id': 'u_hero',
        'fullName': 'minhquandoan66 User',
        'phoneNumber': '',
        'role': 'hero',
        'isHero': true,
        'timerIntervalMinutes': 720,
        'currentStatus': 'SAFE',
        'quietHoursStart': '23:00',
        'quietHoursEnd': '06:00',
        'falseAlertGraceMinutes': 3,
        'emergencyContacts': const [],
      });
      expect(heroModel.isAdmin, isFalse);
      expect(User.fromUserModel(heroModel).isAdmin, isFalse);
    });

    test('2. SafeCallService bypassFriendship allows calling non-friends while default remains strict', () {
      FriendService.instance.seedFriendsForTest(
        friends: const [
          {'id': 'friend_bob', 'fullName': 'Trần Bob', 'relationshipType': 'CLOSE_FRIEND'},
        ],
        loaded: true,
      );
      final callSvc = SafeCallService.instance;

      expect(callSvc.isFriendshipRequiredForCall('stranger_99'), isTrue);
      expect(callSvc.isFriendshipRequiredForCall('stranger_99', bypassFriendship: true), isFalse);
      expect(callSvc.isFriendshipRequiredForCall('friend_bob'), isFalse);
    });

    test('3. MessengerPage contact & direct-room helpers unlock Admin-Direct while blocking normal strangers', () {
      final rawContacts = [
        {
          'id': 'admin-1',
          'fullName': 'SafeSolo companyVN',
          'roleLabel': '🛡️ Quản trị viên',
          'relationshipType': 'ADMIN_SUPPORT',
          'isFriend': false,
          'isAdminDirect': true,
          'relationStatus': 'ADMIN_DIRECT',
        },
        {
          'id': 'stranger-1',
          'fullName': 'Người Lạ',
          'roleLabel': 'Hiệp sĩ',
          'isFriend': false,
          'relationStatus': 'NONE',
        },
        {
          'id': 'blocked-admin',
          'fullName': 'Blocked',
          'isFriend': false,
          'isAdminDirect': true,
          'relationStatus': 'BLOCKED',
        },
        {
          'id': 'friend-1',
          'fullName': 'Bạn Thân',
          'isFriend': true,
          'relationStatus': 'ACCEPTED',
        },
      ];

      // Nhóm 73: Default filterAcceptedContacts strictly keeps accepted mutual friends only
      final filteredDefault = MessengerPage.filterAcceptedContacts(
        rawContacts,
        hasLoadedFriends: true,
        isAcceptedFriend: (id) => id == 'friend-1',
      );
      expect(filteredDefault.map((e) => e['id']).toList(), ['friend-1']);

      // Opt-in includeAdminDirect=true still unlocks Admin-Direct contact entry
      final filteredWithAdmin = MessengerPage.filterAcceptedContacts(
        rawContacts,
        hasLoadedFriends: true,
        isAcceptedFriend: (id) => id == 'friend-1',
        includeAdminDirect: true,
      );
      expect(filteredWithAdmin.map((e) => e['id']).toList(), ['admin-1', 'friend-1']);

      expect(
        MessengerPage.resolveDirectRoomIsFriend(
          {
            'roomType': 'DIRECT',
            'isFriend': false,
            'isAdminDirect': true,
            'relationStatus': 'ADMIN_DIRECT',
          },
          peerId: 'admin-1',
          hasLoadedFriends: true,
          isAcceptedFriend: (_) => false,
        ),
        isTrue,
      );
      expect(
        MessengerPage.resolveDirectRoomIsFriend(
          {
            'roomType': 'DIRECT',
            'isFriend': false,
            'isAdminDirect': false,
            'relationStatus': 'NONE',
          },
          peerId: 'stranger-1',
          hasLoadedFriends: true,
          isAcceptedFriend: (_) => false,
        ),
        isFalse,
      );

      expect(
        MessengerPage.formatContactRoleSubtitle({'relationshipType': 'ADMIN_SUPPORT'}),
        'Quản trị viên',
      );
      expect(
        MessengerPage.formatContactRoleSubtitle({'relationshipType': 'HERO_OPS'}),
        'Hiệp sĩ',
      );
    });

    testWidgets('4. RealChatRoomScreen unlocks call buttons and hides friendship banner for Admin-Direct room',
        (tester) async {
      final provider = AppProvider();
      provider.setUserForTest(
        const User(
          id: 'u_hero',
          name: 'minhquandoan66 User',
          email: 'minhquandoan66@gmail.com',
          phoneNumber: '',
          role: 'hero',
          isHero: true,
          isKycVerified: true,
          timerIntervalMinutes: 120,
          currentStatus: 'SAFE',
          quietHoursStart: '22:00',
          quietHoursEnd: '06:00',
          falseAlertGraceMinutes: 3,
          isProfileSetup: true,
        ),
      );

      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: MaterialApp(
            theme: AppTheme.light,
            home: const RealChatRoomScreen(
              roomId: 'room_admin_direct',
              roomTitle: 'SafeSolo companyVN',
              roomType: 'DIRECT',
              peerId: 'u_admin',
              isFriend: false,
              isAdminDirect: true,
              relationStatus: 'ADMIN_DIRECT',
              isReadOnly: false,
              initialMessages: [],
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byKey(const Key('chat_friendship_required_banner')), findsNothing);
      expect(find.byKey(const Key('chat_voice_call_btn')), findsOneWidget);
      expect(find.byKey(const Key('chat_video_call_btn')), findsOneWidget);
      expect(find.textContaining('Quản trị viên'), findsOneWidget);
    });
  });
}
