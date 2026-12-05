import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:safesolo/core/app_theme.dart';
import 'package:safesolo/core/providers/app_provider.dart';
import 'package:safesolo/core/widgets/custom_bottom_nav.dart';
import 'package:safesolo/models/social_post_model.dart';
import 'package:safesolo/services/fall_fusion_engine.dart';
import 'package:safesolo/services/notification_center_service.dart';
import 'package:safesolo/services/phone_motion_guard.dart';
import 'package:safesolo/services/watch_sync_manager.dart';
import 'package:safesolo/services/wear_os_service.dart';
import 'package:safesolo/views/circle/social/social_feed_section.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    NotificationCenterService.instance.clearAll();
    WatchSyncManager.instance.setIsRunningOnWatch(false);
    FallFusionEngine.instance.resetForTesting();
  });

  // ═══════════════════════════════════════════════════════════════════════════
  // PILLAR 1: CHAT MESSAGE NOTIFICATIONS & UNREAD BADGES
  // ═══════════════════════════════════════════════════════════════════════════
  group('Nhóm 46 Pillar 1 — Chat Message Notifications & Unread Badges', () {
    test('Real backend room message increments unread, logs CHAT notification, deduplicates & ignores own messages', () {
      final provider = AppProvider();
      provider.setUserForTest(
        User(
          id: 'user-me',
          name: 'Minh Quân',
          email: 'quan@safesolo.app',
          phoneNumber: '0901111222',
          timerIntervalMinutes: 720,
          currentStatus: 'SAFE',
          quietHoursStart: '22:00',
          quietHoursEnd: '07:00',
          falseAlertGraceMinutes: 15,
        ),
      );

      // Incoming message from a real backend room (NOT in mock _chatThreads)
      provider.handleIncomingChatMessageForTest({
        'id': 'msg-real-101',
        'roomId': 'room-backend-uuid-999',
        'senderId': 'user-friend-1',
        'senderName': 'Lan Anh',
        'messageType': 'TEXT',
        'content': 'Cậu về tới nhà an toàn chưa?',
      });

      expect(provider.unreadCountForRoom('room-backend-uuid-999'), 1);
      expect(provider.totalUnreadChatCount, 1);

      // Duplicate messageId must NOT double-increment
      provider.handleIncomingChatMessageForTest({
        'id': 'msg-real-101',
        'roomId': 'room-backend-uuid-999',
        'senderId': 'user-friend-1',
        'senderName': 'Lan Anh',
        'messageType': 'TEXT',
        'content': 'Cậu về tới nhà an toàn chưa?',
      });
      expect(provider.unreadCountForRoom('room-backend-uuid-999'), 1);

      // Own message must NOT increment unread
      provider.handleIncomingChatMessageForTest({
        'id': 'msg-real-102',
        'roomId': 'room-backend-uuid-999',
        'senderId': 'user-me',
        'senderName': 'Minh Quân',
        'messageType': 'TEXT',
        'content': 'Mình về tới rồi nha!',
      });
      expect(provider.unreadCountForRoom('room-backend-uuid-999'), 1);

      // Active room suppresses unread increments & clears existing unread
      provider.setActiveChatRoom('room-backend-uuid-999');
      expect(provider.unreadCountForRoom('room-backend-uuid-999'), 0);
      expect(provider.totalUnreadChatCount, 0);

      provider.handleIncomingChatMessageForTest({
        'id': 'msg-real-103',
        'roomId': 'room-backend-uuid-999',
        'senderId': 'user-friend-1',
        'senderName': 'Lan Anh',
        'messageType': 'TEXT',
        'content': 'Tuyệt vời!',
      });
      expect(provider.unreadCountForRoom('room-backend-uuid-999'), 0);

      // Notification center captured the CHAT notification with roomId metadata
      final chatNotifs = NotificationCenterService.instance.filterByType('CHAT');
      expect(chatNotifs, isNotEmpty);
      expect(chatNotifs.first.metadata?['roomId'], 'room-backend-uuid-999');
    });

    testWidgets('CustomBottomNav displays unread badge when totalUnreadChatCount > 0 and hides when cleared', (tester) async {
      final provider = AppProvider();
      provider.setUserForTest(
        User(
          id: 'user-me',
          name: 'Minh Quân',
          email: 'quan@safesolo.app',
          phoneNumber: '0901111222',
          timerIntervalMinutes: 720,
          currentStatus: 'SAFE',
          quietHoursStart: '22:00',
          quietHoursEnd: '07:00',
          falseAlertGraceMinutes: 15,
        ),
      );

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: provider,
          child: MaterialApp(
            home: Scaffold(
              bottomNavigationBar: CustomBottomNav(
                active: BottomTab.home,
                onChanged: (_) {},
              ),
            ),
          ),
        ),
      );

      expect(find.byKey(const Key('bottom_nav_messages_unread_badge')), findsNothing);

      provider.syncUnreadFromInbox([
        {'id': 'room-1', 'unreadCount': 3},
        {'id': 'room-2', 'unreadCount': 2},
      ]);
      await tester.pump();

      expect(find.byKey(const Key('bottom_nav_messages_unread_badge')), findsOneWidget);
      expect(find.text('5'), findsOneWidget);

      await provider.markChatRoomAsRead('room-1', notifyServer: false);
      await provider.markChatRoomAsRead('room-2', notifyServer: false);
      await tester.pump();

      expect(find.byKey(const Key('bottom_nav_messages_unread_badge')), findsNothing);
    });
  });

  // ═══════════════════════════════════════════════════════════════════════════
  // PILLAR 2: PHONE FALL & SHAKE FALSE POSITIVE GUARD (5-LAYER PHYSICS)
  // ═══════════════════════════════════════════════════════════════════════════
  group('Nhóm 46 Pillar 2 — PhoneMotionGuard & FallFusion Anti-Shake Verification', () {
    test('Gentle phone shaking (10–19 m/s²) triggers ZERO fall and ZERO shake SOS at default sensitivity 3', () {
      var now = DateTime(2026, 12, 5, 16, 0, 0);
      final guard = PhoneMotionGuard(clock: () => now);

      // Upright phone baseline (1g on Y axis)
      for (var i = 0; i < 4; i++) {
        guard.ingestTotalAccelerometer(
          ax: 0,
          ay: 9.81,
          az: 0,
          fallDetectionEnabled: true,
          timestamp: now,
        );
        now = now.add(const Duration(milliseconds: 100));
      }

      // Simulate 6 gentle/moderate back-and-forth shakes (12–19 m/s²) then putting phone still
      final shakeVectors = [15.0, -16.5, 18.2, -17.0, 14.5, -18.8];
      for (final x in shakeVectors) {
        final t1 = guard.ingestTotalAccelerometer(
          ax: x,
          ay: 9.81,
          az: 0.5,
          fallDetectionEnabled: true,
          timestamp: now,
        );
        final t2 = guard.ingestUserAccelerometer(
          ux: x,
          uy: 1.0,
          uz: 0.5,
          fallDetectionEnabled: true,
          shakeSosEnabled: true,
          shakeSensitivity: 3,
          timestamp: now,
        );
        expect(t1, isNull);
        expect(t2, isNull);
        now = now.add(const Duration(milliseconds: 220));
      }

      // Phone rests still for 6 seconds after gentle shake -> still ZERO alerts!
      for (var i = 0; i < 12; i++) {
        final t1 = guard.ingestTotalAccelerometer(
          ax: 0.1,
          ay: 9.8,
          az: 0.2,
          fallDetectionEnabled: true,
          timestamp: now,
        );
        final t2 = guard.ingestUserAccelerometer(
          ux: 0.1,
          uy: 0.1,
          uz: 0.1,
          fallDetectionEnabled: true,
          shakeSosEnabled: true,
          shakeSensitivity: 3,
          timestamp: now,
        );
        expect(t1, isNull);
        expect(t2, isNull);
        now = now.add(const Duration(milliseconds: 500));
      }
      expect(guard.hasPendingFallCandidate, isFalse);
    });

    test('Genuine 5-layer phone fall (free-fall + 3.6g impact + 85° flip + 4s stillness) triggers FALL_DETECTED with true peak', () {
      var now = DateTime(2026, 12, 5, 16, 10, 0);
      final guard = PhoneMotionGuard(clock: () => now);

      // 1. Baseline standing upright (gravity along Y)
      for (var i = 0; i < 4; i++) {
        guard.ingestTotalAccelerometer(
          ax: 0,
          ay: 9.81,
          az: 0,
          fallDetectionEnabled: true,
          timestamp: now,
        );
        now = now.add(const Duration(milliseconds: 100));
      }

      // 2. Free-fall phase (< 0.58g for 160ms)
      for (var i = 0; i < 3; i++) {
        guard.ingestTotalAccelerometer(
          ax: 1.0,
          ay: 1.5,
          az: 1.0,
          fallDetectionEnabled: true,
          timestamp: now,
        );
        now = now.add(const Duration(milliseconds: 80));
      }

      // 3. Hard ground impact (~3.6g = 35.3 m/s²)
      guard.ingestTotalAccelerometer(
        ax: 32.0,
        ay: 10.0,
        az: 11.0,
        fallDetectionEnabled: true,
        timestamp: now,
      );
      expect(guard.hasPendingFallCandidate, isTrue);

      // 4. Phone lands flat on ground (gravity now along Z -> ~90° orientation change) & stays still for 5.2s
      PhoneMotionTrigger? triggered;
      for (var ms = 400; ms <= 5400; ms += 500) {
        final ts = now.add(Duration(milliseconds: ms));
        final t1 = guard.ingestTotalAccelerometer(
          ax: 0.2,
          ay: 0.3,
          az: 9.81,
          fallDetectionEnabled: true,
          timestamp: ts,
        );
        final t2 = guard.ingestUserAccelerometer(
          ux: 0.1,
          uy: 0.1,
          uz: 0.1,
          fallDetectionEnabled: true,
          shakeSosEnabled: true,
          shakeSensitivity: 3,
          timestamp: ts,
        );
        triggered ??= t1 ?? t2;
      }

      expect(triggered, isNotNull);
      expect(triggered!.type, PhoneMotionAlertType.fallDetected);
      expect(triggered.hadFreeFall, isTrue);
      expect(triggered.peakTotalG, greaterThanOrEqualTo(3.4));
      expect(triggered.orientationDeltaDeg, greaterThanOrEqualTo(75.0));
      expect(triggered.stillnessRatio, greaterThanOrEqualTo(0.8));
    });

    test('Calibrated Shake-SOS requires direction reversals & respects shakeSensitivity 1..5', () {
      var now = DateTime(2026, 12, 5, 16, 20, 0);
      final guard = PhoneMotionGuard(clock: () => now);

      // One-directional bumps (same +X sign) MUST NOT trigger Shake SOS
      for (var i = 0; i < 5; i++) {
        final res = guard.ingestUserAccelerometer(
          ux: 28.0,
          uy: 0,
          uz: 0,
          fallDetectionEnabled: false,
          shakeSosEnabled: true,
          shakeSensitivity: 3,
          timestamp: now,
        );
        expect(res, isNull);
        now = now.add(const Duration(milliseconds: 250));
      }

      // Reset window cleanly after one-directional bumps
      now = now.add(const Duration(seconds: 3));

      // 4 deliberate strong alternating shakes (>= 26 m/s²) at default level 3 -> triggers SHAKE_SOS
      PhoneMotionTrigger? shakeResult;
      final alternating = [26.5, -27.2, 26.8, -28.0];
      for (final x in alternating) {
        now = now.add(const Duration(milliseconds: 250));
        shakeResult ??= guard.ingestUserAccelerometer(
          ux: x,
          uy: 0,
          uz: 0,
          fallDetectionEnabled: false,
          shakeSosEnabled: true,
          shakeSensitivity: 3,
          timestamp: now,
        );
      }
      expect(shakeResult, isNotNull);
      expect(shakeResult!.type, PhoneMotionAlertType.shakeSos);
      expect(shakeResult.peakLinearMs2, greaterThanOrEqualTo(26.5));
    });

    test('FallFusionEngine blocks rhythmic wrist-shaking (3 high-G peaks in 1.2s without free-fall) & WearOsService stays idle on phone', () {
      var now = DateTime(2026, 12, 5, 16, 30, 0);
      final engine = FallFusionEngine.testable(clock: () => now);
      engine.updateVitals(heartRate: 76, spO2: 98, isOffWrist: false);

      // 3 rhythmic wrist-shake peaks (2.1G -> 2.3G -> 2.8G) in 600ms without free-fall/baro drop
      engine.ingestAccelerometer(axG: 2.1, ayG: 0.2, azG: 0.2, timestamp: now);
      now = now.add(const Duration(milliseconds: 220));
      engine.ingestAccelerometer(axG: -2.3, ayG: 0.2, azG: 0.2, timestamp: now);
      now = now.add(const Duration(milliseconds: 220));
      engine.ingestAccelerometer(axG: 2.8, ayG: 0.2, azG: 0.2, timestamp: now);

      expect(engine.phase, FallFusionPhase.rejectedLowRotationBump);
      expect(engine.falseAlarmsBlockedCount, greaterThanOrEqualTo(1));

      // Verify WearOsService never triggers phone countdown on startMotionMonitoring when on phone
      WatchSyncManager.instance.setIsRunningOnWatch(false);
      WearOsService.instance.startMotionMonitoring();
      expect(WearOsService.instance.isCountdownActive, isFalse);
    });
  });

  // ═══════════════════════════════════════════════════════════════════════════
  // PILLAR 3: MINI SOCIAL SAFEFEED UI (LIGHT & DARK MODE, 360x780 ZERO OVERFLOW)
  // ═══════════════════════════════════════════════════════════════════════════
  group('Nhóm 46 Pillar 3 — Mini Social SafeFeed UI (Music, Video, Recipe, News)', () {
    List<SocialPostModel> buildSamplePosts() {
      final now = DateTime.now();
      return [
        SocialPostModel(
          id: 'p-music',
          authorId: 'u1',
          authorName: 'Minh Quân',
          category: SocialPostCategory.music,
          visibility: SocialVisibility.friends,
          content: 'Buổi tối nghe bản nhạc nhẹ nhàng cho dễ ngủ nhé cả nhà!',
          tags: const ['nhacchill', 'buoitoi'],
          music: const SocialMusicAttachment(
            title: 'Có Chàng Trai Viết Lên Cây',
            artist: 'Phan Mạnh Quỳnh',
            sourceUrl: 'https://youtu.be/dQw4w9WgXcQ',
            provider: 'YOUTUBE',
          ),
          reactionsCount: 4,
          commentsCount: 1,
          createdAt: now,
        ),
        SocialPostModel(
          id: 'p-recipe',
          authorId: 'u2',
          authorName: 'Mẹ Lan',
          category: SocialPostCategory.recipe,
          visibility: SocialVisibility.family,
          content: 'Công thức canh bí đỏ nấu tôm cực nhanh cho con nấu bữa tối!',
          recipe: const SocialRecipeAttachment(
            dishName: 'Canh bí đỏ nấu tôm',
            prepMinutes: 10,
            cookMinutes: 20,
            servings: 2,
            difficulty: 'EASY',
            ingredients: ['300g bí đỏ', '150g tôm tươi', 'Hành ngò'],
            steps: [
              'Gọt bí rửa sạch và cắt miếng vừa ăn.',
              'Phi thơm hành tím, xào sơ tôm rồi thêm 700ml nước.',
              'Nước sôi cho bí đỏ vào nấu mềm 12 phút, nêm vừa ăn.',
            ],
            nutritionNote: 'Giàu vitamin A và dễ tiêu hóa buổi tối',
          ),
          reactionsCount: 7,
          createdAt: now.subtract(const Duration(minutes: 10)),
        ),
        SocialPostModel(
          id: 'p-video',
          authorId: 'u3',
          authorName: 'Chị Hà',
          category: SocialPostCategory.video,
          visibility: SocialVisibility.community,
          title: 'Góc tập giãn cơ 5 phút tại phòng',
          content: 'Chia sẻ bài giãn cơ cổ vai gáy cho ai ngồi máy tính nhiều.',
          media: const [
            SocialMediaItem(
              type: 'VIDEO',
              url: '/uploads/social-media/stretch.mp4',
              durationSec: 45,
            ),
          ],
          createdAt: now.subtract(const Duration(minutes: 25)),
        ),
        SocialPostModel(
          id: 'p-news',
          authorId: 'u4',
          authorName: 'Hiệp sĩ Nam',
          category: SocialPostCategory.news,
          visibility: SocialVisibility.community,
          content: 'Tin thời tiết & kỹ năng phòng chống ngập an toàn cho sinh viên.',
          news: const SocialNewsAttachment(
            url: 'https://vnexpress.net/thoi-su',
            headline: 'Cảnh báo mưa lớn chiều tối và hướng dẫn di chuyển an toàn',
            summary: 'Tránh các tuyến đường ngập sâu, bật chia sẻ hành trình cho người thân.',
            sourceName: 'VnExpress',
          ),
          createdAt: now.subtract(const Duration(hours: 1)),
        ),
      ];
    }

    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('Renders all 4 Mini Social card types & Recipe interactions cleanly in $mode on 360x780 without overflow', (tester) async {
        final errors = <FlutterErrorDetails>[];
        final prevOnError = FlutterError.onError;
        FlutterError.onError = (details) => errors.add(details);
        addTearDown(() => FlutterError.onError = prevOnError);

        await tester.binding.setSurfaceSize(const Size(360, 780));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final provider = AppProvider();
        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: provider,
            child: MaterialApp(
              theme: AppTheme.light,
              darkTheme: AppTheme.dark,
              themeMode: mode,
              home: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(14),
                  child: SocialFeedSection(initialPosts: buildSamplePosts()),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.byKey(const Key('music_card_p-music')), findsOneWidget);
        expect(find.byKey(const Key('recipe_card_p-recipe')), findsOneWidget);
        expect(find.byKey(const Key('news_card_p-news')), findsOneWidget);
        expect(find.text('Có Chàng Trai Viết Lên Cây'), findsOneWidget);
        expect(find.text('Canh bí đỏ nấu tôm'), findsOneWidget);

        // Scroll horizontal filter bar & filter by RECIPE -> only recipe post stays visible
        await tester.ensureVisible(find.byKey(const Key('feed_filter_RECIPE')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('feed_filter_RECIPE')));
        await tester.pump();
        expect(find.byKey(const Key('recipe_card_p-recipe')), findsOneWidget);
        expect(find.byKey(const Key('music_card_p-music')), findsNothing);

        // Tick an ingredient & trigger hands-free recipe TTS button
        await tester.ensureVisible(find.text('300g bí đỏ'));
        await tester.pump();
        await tester.tap(find.text('300g bí đỏ'));
        await tester.pump();
        expect(find.byIcon(Icons.check_box_rounded), findsOneWidget);

        await tester.ensureVisible(find.byKey(const Key('recipe_tts_btn_p-recipe')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('recipe_tts_btn_p-recipe')));
        await tester.pump();
        expect(find.text('Dừng đọc công thức'), findsOneWidget);

        // Open SocialComposerSheet directly on Recipe tab via shortcut
        await tester.ensureVisible(find.byKey(const Key('shortcut_recipe')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('shortcut_recipe')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('social_composer_sheet')), findsOneWidget);
        expect(find.byKey(const Key('composer_recipe_dish_input')), findsOneWidget);

        // Restore error handler before asserting so test binding never complains
        FlutterError.onError = prevOnError;
        expect(errors, isEmpty, reason: 'Unexpected layout/overflow errors in $mode: $errors');
      });
    }
  });
}
