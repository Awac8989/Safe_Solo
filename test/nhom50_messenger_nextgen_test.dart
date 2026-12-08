import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:safesolo/core/providers/app_provider.dart';
import 'package:safesolo/services/native_share_receiver_service.dart';
import 'package:safesolo/views/messenger/messenger_page.dart';
import 'package:safesolo/views/messenger/widgets/chat_history_vault_sheet.dart';
import 'package:safesolo/views/messenger/widgets/chat_streak_widgets.dart';
import 'package:safesolo/views/messenger/widgets/incoming_share_picker_sheet.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  AppProvider buildProvider() {
    final p = AppProvider();
    p.setUserForTest(
      const User(
        id: 'u-nhom50',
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

  group('Nhóm 50 — SafeMessenger 3.0 Next-Gen Widget & Overflow Tests', () {
    testWidgets('1. MessengerPage renders Active Notes 24h bar & ChatStreak badges with 0 overflow (360x780 @ 1.3x Light & Dark)', (tester) async {
      final provider = buildProvider();
      addTearDown(provider.dispose);

      for (final brightness in [Brightness.light, Brightness.dark]) {
        final overflows = <FlutterErrorDetails>[];
        final prev = FlutterError.onError;
        FlutterError.onError = (d) {
          if (d.exceptionAsString().contains('overflowed') ||
              d.exceptionAsString().contains('RenderFlex')) {
            overflows.add(d);
          }
        };

        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;

        try {
          await tester.pumpWidget(
            ChangeNotifierProvider<AppProvider>.value(
              value: provider,
              child: MaterialApp(
                theme: brightness == Brightness.dark
                    ? ThemeData.dark(useMaterial3: true)
                    : ThemeData.light(useMaterial3: true),
                builder: (ctx, child) => MediaQuery(
                  data: MediaQuery.of(ctx).copyWith(textScaler: const TextScaler.linear(1.3)),
                  child: child!,
                ),
                home: const MessengerPage(
                  initialNotes: [
                    {
                      'userId': 'u-nhom50',
                      'isMe': true,
                      'fullName': 'Đoàn Minh Quân',
                      'emoji': '🏠',
                      'text': 'Đã về nhà an toàn',
                    },
                    {
                      'userId': 'u-peer-1',
                      'isMe': false,
                      'fullName': 'Nguyễn Thu Hà',
                      'emoji': '☕',
                      'text': 'Đang cà phê cuối tuần',
                    },
                  ],
                  initialRooms: [
                    {
                      'id': 'room-1',
                      'roomType': 'DIRECT',
                      'displayTitle': 'Nguyễn Thu Hà',
                      'canMessage': true,
                      'canCall': true,
                      'isFriend': true,
                      'unreadCount': 2,
                      'lastMessagePreview': '🎬 TikTok: Mèo nhảy vui nhộn',
                      'streak': {
                        'currentStreak': 14,
                        'longestStreak': 21,
                        'status': 'AT_RISK',
                        'tierIcon': '⚡',
                        'hoursLeftToday': 4,
                      },
                    },
                  ],
                  initialContacts: [],
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byKey(const Key('messenger_active_notes_bar')), findsOneWidget);
          expect(find.textContaining('Đã về nhà'), findsWidgets);
          await tester.scrollUntilVisible(
            find.textContaining('⌛ 14'),
            240,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          expect(find.textContaining('⌛ 14'), findsOneWidget);
          expect(overflows, isEmpty, reason: 'Overflow in MessengerPage ($brightness)');
        } finally {
          FlutterError.onError = prev;
          tester.view.reset();
        }
      }
    });

    testWidgets('2. RealChatRoomScreen renders Date dividers, Pinned banner, External Video card (TikTok/YouTube), Reactions, Reply & Streak badge with 0 overflow', (tester) async {
      final provider = buildProvider();
      addTearDown(provider.dispose);

      final overflows = <FlutterErrorDetails>[];
      final prev = FlutterError.onError;
      FlutterError.onError = (d) {
        if (d.exceptionAsString().contains('overflowed') ||
            d.exceptionAsString().contains('RenderFlex')) {
          overflows.add(d);
        }
      };
      addTearDown(() => FlutterError.onError = prev);

      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final now = DateTime.now();
      final yesterday = now.subtract(const Duration(days: 1));

      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: MaterialApp(
            home: RealChatRoomScreen(
              roomId: 'room-50',
              roomTitle: 'Nguyễn Thu Hà',
              roomType: 'DIRECT',
              peerId: 'u-peer-1',
              peerOnline: true,
              initialThemeId: 'warm_sunset',
              initialStreak: {
                'currentStreak': 30,
                'longestStreak': 30,
                'totalActiveDays': 45,
                'daysTogether': 90,
                'status': 'COMPLETED_TODAY',
                'tierIcon': '💎',
                'nextMilestone': 60,
                'milestoneLabel': 'Kim Cương 30 Ngày',
                'freezesRemaining': 1,
                'activeDaysHistory': const ['2026-12-08'],
              },
              initialPinnedMessages: [
                {
                  'id': 'm1',
                  'senderName': 'Nguyễn Thu Hà',
                  'content': 'Hẹn 7h tối ăn lẩu nha!',
                },
              ],
              initialMessages: [
                {
                  'id': 'm1',
                  'roomId': 'room-50',
                  'senderId': 'u-peer-1',
                  'senderName': 'Nguyễn Thu Hà',
                  'messageType': 'TEXT',
                  'content': 'Hẹn 7h tối ăn lẩu nha!',
                  'isPinned': true,
                  'reactions': const [
                    {'emoji': '❤️', 'userId': 'u-nhom50'},
                    {'emoji': '🔥', 'userId': 'u-peer-1'},
                  ],
                  'createdAt': yesterday.toIso8601String(),
                },
                {
                  'id': 'm2',
                  'roomId': 'room-50',
                  'senderId': 'u-nhom50',
                  'senderName': 'Đoàn Minh Quân',
                  'messageType': 'EXTERNAL_VIDEO',
                  'content': 'https://vt.tiktok.com/ZS2demo/',
                  'metadata': const {
                    'url': 'https://vt.tiktok.com/ZS2demo/',
                    'platform': 'TIKTOK',
                    'siteName': 'TikTok',
                    'title': 'Công thức nấu phở bò 15 phút siêu ngon',
                    'authorName': '@bepnhaquan',
                    'caption': 'Cuối tuần làm món này nha!',
                  },
                  'createdAt': now.toIso8601String(),
                },
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('chat_pinned_banner')), findsOneWidget);
      expect(find.byKey(const Key('chat_header_streak_badge')), findsOneWidget);
      expect(find.byKey(const Key('chat_open_history_vault_btn')), findsOneWidget);
      expect(find.byKey(const Key('msg_ext_video_m2')), findsOneWidget);
      expect(find.text('Hôm qua'), findsOneWidget);
      expect(find.text('Hôm nay'), findsOneWidget);
      expect(find.text('Xem trên TikTok'), findsOneWidget);
      expect(find.text('❤️'), findsOneWidget);
      expect(overflows, isEmpty);
    });

    testWidgets('3. ChatStreakDetailSheet, IncomingSharePickerSheet & ChatHistoryVaultSheet render cleanly with 0 overflow', (tester) async {
      final provider = buildProvider();
      addTearDown(provider.dispose);

      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      var selectedTheme = '';

      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: MaterialApp(
            home: Builder(
              builder: (ctx) => Scaffold(
                body: Column(
                  children: [
                    ElevatedButton(
                      key: const Key('btn_open_streak'),
                      onPressed: () => showChatStreakDetailSheet(
                        ctx,
                        roomTitle: 'Gia đình SafeSolo',
                        streak: {
                          'currentStreak': 0,
                          'longestStreak': 14,
                          'totalActiveDays': 20,
                          'daysTogether': 60,
                          'status': 'RESTORABLE',
                          'canRestoreWithFreeze': true,
                          'lastBrokenStreak': 14,
                          'freezesRemaining': 1,
                          'nextMilestone': 3,
                          'milestoneLabel': 'Khởi đầu Tia lửa',
                          'tierIcon': '🔥',
                          'activeDaysHistory': const ['2026-12-06'],
                        },
                        onSendSpark: () async {},
                        onRestoreFreeze: () async => null,
                      ),
                      child: const Text('Streak'),
                    ),
                    ElevatedButton(
                      key: const Key('btn_open_share'),
                      onPressed: () => showIncomingSharePickerSheet(
                        ctx,
                        payload: const IncomingSharePayload(
                          kind: 'LINK',
                          url: 'https://www.youtube.com/shorts/abc12345678',
                          subject: 'Clip sơ cứu hay',
                        ),
                        initialPreview: const {
                          'siteName': 'YouTube Shorts',
                          'title': 'Hướng dẫn sơ cứu hóc dị vật 60 giây',
                        },
                        initialRooms: const [
                          {
                            'id': 'fam-1',
                            'displayTitle': 'Gia đình SafeSolo',
                            'isFamilyRoom': true,
                            'streak': {'currentStreak': 7, 'status': 'COMPLETED_TODAY', 'tierIcon': '🔥'},
                          },
                        ],
                      ),
                      child: const Text('Share'),
                    ),
                    ElevatedButton(
                      key: const Key('btn_open_vault'),
                      onPressed: () => showChatHistoryVaultSheet(
                        ctx,
                        roomId: 'fam-1',
                        roomTitle: 'Gia đình SafeSolo',
                        currentThemeId: 'safesolo_emerald',
                        initialSummary: const {
                          'totalMessages': 128,
                          'videoCount': 6,
                          'timelineDays': [
                            {'date': '2026-12-08', 'count': 12, 'firstMessageId': 'm1'},
                          ],
                        },
                        initialVaultItems: const [],
                        onJumpToMessage: (_) {},
                        onSelectTheme: (t) async => selectedTheme = t,
                      ),
                      child: const Text('Vault'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 3a. Streak Detail Sheet with Heatmap & Freeze Restore button
      await tester.tap(find.byKey(const Key('btn_open_streak')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('chat_streak_heatmap')), findsOneWidget);
      expect(find.byKey(const Key('streak_restore_freeze_btn')), findsOneWidget);
      expect(find.byKey(const Key('streak_send_spark_btn')), findsOneWidget);
      await tester.ensureVisible(find.text('Đóng'));
      await tester.tap(find.text('Đóng'));
      await tester.pumpAndSettle();

      // 3b. Incoming Share Picker Sheet
      await tester.tap(find.byKey(const Key('btn_open_share')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('incoming_share_picker_sheet')), findsOneWidget);
      expect(find.textContaining('YouTube Shorts'), findsOneWidget);
      expect(find.byKey(const Key('share_picker_send_btn')), findsOneWidget);
      await tester.tap(find.text('Hủy'));
      await tester.pumpAndSettle();

      // 3c. Chat History Vault Sheet & Theme picker
      await tester.tap(find.byKey(const Key('btn_open_vault')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('chat_history_vault_sheet')), findsOneWidget);
      expect(find.byKey(const Key('vault_search_input')), findsOneWidget);
      final themeChipFinder = find.byKey(const Key('chat_theme_chip_starry_night'));
      await tester.scrollUntilVisible(
        themeChipFinder,
        160,
        scrollable: find.descendant(
          of: find.byKey(const Key('chat_theme_picker')),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.ensureVisible(themeChipFinder);
      await tester.pumpAndSettle();
      await tester.tap(themeChipFinder);
      await tester.pumpAndSettle();
      expect(selectedTheme, 'starry_night');
    });
  });
}
