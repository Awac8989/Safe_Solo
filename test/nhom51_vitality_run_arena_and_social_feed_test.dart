import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:safesolo/core/app_theme.dart';
import 'package:safesolo/core/providers/app_provider.dart';
import 'package:safesolo/models/social_post_model.dart';
import 'package:safesolo/services/pedometer_service.dart';
import 'package:safesolo/services/vitality_arena_service.dart';
import 'package:safesolo/views/circle/social/social_feed_section.dart';
import 'package:safesolo/views/circle/vitality/health_bento_and_checkin_pro.dart';
import 'package:safesolo/views/circle/vitality/health_vitality_cockpit_card.dart';
import 'package:safesolo/views/circle/vitality/live_run_tracker_sheet.dart';
import 'package:safesolo/views/circle/vitality/safe_run_arena_section.dart';

Future<List<String>> _pumpWithScaleAndCollectErrors(
  WidgetTester tester,
  Widget child, {
  required bool isDark,
  Size surface = const Size(360, 780),
  double textScale = 1.3,
}) async {
  final errors = <String>[];
  final prevOnError = FlutterError.onError;
  FlutterError.onError = (details) {
    final full = details.toString().split('\n').take(6).join(' | ');
    errors.add(full);
  };

  await tester.binding.setSurfaceSize(surface);
  addTearDown(() => tester.binding.setSurfaceSize(null));

  final provider = AppProvider();
  try {
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: provider,
        child: MaterialApp(
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
          builder: (context, widget) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
            child: widget!,
          ),
          home: Scaffold(body: SingleChildScrollView(child: Padding(padding: const EdgeInsets.all(14), child: child))),
        ),
      ),
    );
    await tester.pump();
  } finally {
    FlutterError.onError = prevOnError;
  }
  return errors;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    VitalityArenaService.instance.resetForTesting();
    PedometerService.instance.resetForTesting();
  });

  group('Nhóm 51 — SafeVitality Pro, SafeRun Arena & SafeFeed 2.0 Tests', () {
    testWidgets(
      '1. HealthVitalityCockpitCard, SmartCheckinProCard & HealthBentoMetricsGrid render with 0 overflow (360x780 @ 1.3x Light & Dark) and +250ml hydration works',
      (tester) async {
        for (final isDark in [false, true]) {
          final errors = await _pumpWithScaleAndCollectErrors(
            tester,
            Column(
              children: [
                HealthVitalityCockpitCard(
                  onStartRun: () {},
                  onShareVitality: () {},
                ),
                const SizedBox(height: 12),
                SmartCheckinProCard(
                  onShareCheckinStory: ({required streakDays, required moodLabel, required energyLevel}) {},
                ),
                const SizedBox(height: 12),
                const HealthBentoMetricsGrid(),
              ],
            ),
            isDark: isDark,
          );
          expect(errors, isEmpty, reason: 'Vitality cards (isDark=$isDark) had layout errors: $errors');
          expect(find.byKey(const Key('vitality_cockpit_card')), findsOneWidget);
          expect(find.byKey(const Key('smart_checkin_pro_card')), findsOneWidget);
          expect(find.byKey(const Key('health_bento_grid')), findsOneWidget);
          // Honest unpaired Watch state (no fake heart rate!)
          expect(find.text('Chưa ghép Watch'), findsOneWidget);
        }

        // Tap +250 ml hydration button and verify live state update
        final addBtn = find.byKey(const Key('hydration_add_250_btn'));
        await tester.ensureVisible(addBtn);
        await tester.pump();
        await tester.tap(addBtn);
        await tester.pump();
        expect(VitalityArenaService.instance.waterMl, 250);
        expect(find.text('250 ml'), findsOneWidget);
      },
    );

    testWidgets(
      '2. SafeRunArenaSection, CreateRunChallengeSheet & LiveRunTrackerSheet work cleanly with 0 overflow (360x780 @ 1.3x Light & Dark)',
      (tester) async {
        VitalityArenaService.instance.seedForTesting(
          leaderboard: const [
            RunLeaderboardEntry(
              userId: 'u-1',
              fullName: 'Minh Quân',
              rank: 1,
              weeklySteps: 34200,
              weeklyDistanceKm: 24.5,
              workoutsCount: 4,
              dailyStepGoal: 6000,
              score: 34200,
              isMe: true,
            ),
            RunLeaderboardEntry(
              userId: 'u-2',
              fullName: 'Lan Anh',
              rank: 2,
              weeklySteps: 28900,
              weeklyDistanceKm: 20.1,
              workoutsCount: 3,
              dailyStepGoal: 6000,
              score: 28900,
              isMe: false,
            ),
          ],
          challenges: const [
            RunChallengeModel(
              id: 'ch-1',
              title: 'Đua 50.000 bước tuần này',
              mode: 'STEPS_RACE',
              scope: 'FRIENDS',
              targetValue: 50000,
              unit: 'STEPS',
              daysRemaining: 5,
              participantCount: 2,
              isJoined: true,
              myProgress: 34200,
              teamTotal: 63100,
            ),
          ],
        );

        for (final isDark in [false, true]) {
          final errors = await _pumpWithScaleAndCollectErrors(
            tester,
            SafeRunArenaSection(onStartRun: () {}),
            isDark: isDark,
          );
          expect(errors, isEmpty, reason: 'SafeRunArenaSection (isDark=$isDark) had errors: $errors');
          expect(find.byKey(const Key('safe_run_arena_section')), findsOneWidget);
          expect(find.byKey(const Key('arena_cheer_btn_u-2')), findsOneWidget);
        }

        // Test LiveRunTrackerSheet start -> finish -> share button
        WorkoutSessionModel? shared;
        final runErrors = await _pumpWithScaleAndCollectErrors(
          tester,
          LiveRunTrackerSheet(onShareWorkoutToFeed: (s) => shared = s),
          isDark: true,
        );
        expect(runErrors, isEmpty);
        expect(find.byKey(const Key('live_run_tracker_sheet')), findsOneWidget);
        await tester.ensureVisible(find.byKey(const Key('run_tracker_start_btn')));
        await tester.tap(find.byKey(const Key('run_tracker_start_btn')));
        await tester.pump(const Duration(seconds: 2));
        await tester.ensureVisible(find.byKey(const Key('run_tracker_finish_btn')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('run_tracker_finish_btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('run_tracker_share_feed_btn')), findsOneWidget);
        expect(VitalityArenaService.instance.recentWorkouts.length, 1);
        expect(shared, isNull);
      },
    );

    testWidgets(
      '3. SafeFeed 2.0 renders Activity, CheckinStory, SafetyTip RSVP & Interactive Poll with 0 overflow (360x780 @ 1.3x Light & Dark)',
      (tester) async {
        final posts = <SocialPostModel>[
          SocialPostModel(
            id: 'p-act',
            authorId: 'u-1',
            authorName: 'Minh Quân',
            category: SocialPostCategory.activity,
            visibility: SocialVisibility.friends,
            content: 'Buổi chạy sáng mát mẻ quanh công viên!',
            activityCard: const SocialActivityAttachment(
              activityType: 'RUN',
              distanceKm: 5.2,
              steps: 6400,
              durationSec: 1860,
              avgPaceMinPerKm: 5.96,
              calories: 320,
              areaLabel: 'Công viên Thủ Dầu Một',
              safetyShieldUsed: true,
            ),
            createdAt: DateTime.now(),
          ),
          SocialPostModel(
            id: 'p-chk',
            authorId: 'u-1',
            authorName: 'Minh Quân',
            category: SocialPostCategory.checkinStory,
            visibility: SocialVisibility.family,
            content: 'Mình khỏe mạnh và đã hoàn thành mục tiêu hôm nay!',
            checkinStory: const SocialCheckinStoryAttachment(
              streakDays: 12,
              vitalityScore: 91,
              stepsToday: 7200,
              stepGoal: 6000,
              waterMl: 2000,
              waterGoalMl: 2000,
              moodLabel: 'Sung sức',
              energyLevel: 5,
            ),
            createdAt: DateTime.now().subtract(const Duration(minutes: 5)),
          ),
          SocialPostModel(
            id: 'p-evt',
            authorId: 'u-2',
            authorName: 'Lan Anh',
            category: SocialPostCategory.safetyTip,
            visibility: SocialVisibility.community,
            content: 'Rủ mọi người tập huấn sơ cứu & chạy bộ cuối tuần!',
            domainEvent: const SocialDomainEventAttachment(
              eventType: 'GROUP_RUN',
              locationLabel: 'Phố đi bộ Bạch Đằng',
              scheduledAt: '06:00 Chủ nhật',
              priority: 'INFO',
              goingCount: 3,
              interestedCount: 5,
            ),
            poll: const SocialPollAttachment(
              question: 'Chọn khung giờ xuất phát?',
              totalVotes: 0,
              options: [
                SocialPollOption(id: 'opt_1', label: '05:30 sáng'),
                SocialPollOption(id: 'opt_2', label: '06:00 sáng'),
              ],
            ),
            createdAt: DateTime.now().subtract(const Duration(minutes: 10)),
          ),
        ];

        for (final isDark in [false, true]) {
          final errors = await _pumpWithScaleAndCollectErrors(
            tester,
            SocialFeedSection(initialPosts: posts),
            isDark: isDark,
          );
          expect(errors, isEmpty, reason: 'SafeFeed 2.0 (isDark=$isDark) had layout errors: $errors');
          expect(find.byKey(const Key('activity_card_p-act')), findsOneWidget);
          expect(find.byKey(const Key('checkin_story_card_p-chk')), findsOneWidget);
          expect(find.byKey(const Key('domain_event_card_p-evt')), findsOneWidget);
          expect(find.byKey(const Key('poll_card_p-evt')), findsOneWidget);
        }

        // Vote on Poll option 1 and toggle RSVP GOING
        final pollOpt = find.byKey(const Key('poll_opt_p-evt_opt_1'));
        await tester.ensureVisible(pollOpt);
        await tester.pump();
        await tester.tap(pollOpt);
        await tester.pump();
        expect(find.text('100%'), findsOneWidget);

        final rsvpBtn = find.byKey(const Key('rsvp_going_btn_p-evt'));
        await tester.ensureVisible(rsvpBtn);
        await tester.pump();
        await tester.tap(rsvpBtn);
        await tester.pump();
        expect(find.text('✓ Đã tham gia (4)'), findsOneWidget);

        // Filter by ACTIVITY category
        final actFilter = find.byKey(const Key('feed_filter_ACTIVITY'));
        await tester.ensureVisible(actFilter);
        await tester.pump();
        await tester.tap(actFilter);
        await tester.pump();
        expect(find.byKey(const Key('activity_card_p-act')), findsOneWidget);
        expect(find.byKey(const Key('domain_event_card_p-evt')), findsNothing);
      },
    );
  });
}
