import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../../core/providers/app_provider.dart';
import '../../core/widgets/app_shell.dart';
import '../../models/social_post_model.dart';
import '../../services/ai_solocare_service.dart';
import '../../services/pedometer_service.dart';
import '../../services/vitality_arena_service.dart';
import '../../services/watch_sync_manager.dart';
import '../audio/walkie_talkie_dialog.dart';
import '../emergency/solocare_ai_sheet.dart';
import '../friends/friends_hub_page.dart';
import '../health/widgets/sleep_apnea_monitor_card.dart';
import 'social/social_feed_section.dart';
import 'vitality/health_bento_and_checkin_pro.dart';
import 'vitality/health_vitality_cockpit_card.dart';
import 'vitality/live_run_tracker_sheet.dart';
import 'vitality/safe_run_arena_section.dart';
import 'widgets/ai_safety_capsule_card.dart';
import 'widgets/circle_orbit_visualizer.dart';
import 'widgets/live_safety_cockpit_card.dart';
import 'widgets/locket_circle_section.dart';
import 'widgets/night_shield_bar.dart';

class CirclePage extends StatefulWidget {
  const CirclePage({super.key});

  @override
  State<CirclePage> createState() => _CirclePageState();
}

class _CirclePageState extends State<CirclePage> {
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _locketKey = GlobalKey();
  final GlobalKey _vitalityKey = GlobalKey();
  final GlobalKey _arenaKey = GlobalKey();
  final GlobalKey<SocialFeedSectionState> _socialFeedKey = GlobalKey<SocialFeedSectionState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final provider = context.read<AppProvider>();
      unawaited(
        VitalityArenaService.instance.init(
          userId: provider.user?.id,
          token: provider.authToken,
        ),
      );
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToSection(GlobalKey key) {
    final ctx = key.currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      duration: const Duration(milliseconds: 360),
      curve: Curves.easeOutCubic,
      alignment: 0.04,
    );
  }

  void _openRunTracker() {
    showLiveRunTrackerSheet(
      context,
      onShareWorkoutToFeed: (session) {
        final activity = SocialActivityAttachment(
          activityType: session.activityType,
          distanceKm: session.distanceKm,
          steps: session.steps,
          durationSec: session.durationSec,
          avgPaceMinPerKm: session.avgPaceMinPerKm,
          calories: session.calories,
          avgHeartRate: session.avgHeartRate,
          areaLabel: session.areaLabel,
          safetyShieldUsed: session.safetyShieldUsed,
          workoutSessionId: session.id,
        );
        _socialFeedKey.currentState?.openComposerWithPrefill(
          initialCategory: SocialPostCategory.activity,
          activityCard: activity,
          initialCaption:
              'Vừa hoàn thành ${session.activityLabelVi} ${session.distanceKm.toStringAsFixed(2)} km (${session.steps} bước) cùng SafeRun! 🏃🔥',
        );
      },
    );
  }

  void _shareVitalitySnapshot(
    AppProvider provider, {
    int? streakDays,
    String moodLabel = 'Bình an',
    int energyLevel = 4,
  }) {
    final pedo = PedometerService.instance;
    final vit = VitalityArenaService.instance;
    final steps = provider.stepsToday > pedo.steps ? provider.stepsToday : pedo.steps;
    final breakdown = vit.computeVitalityBreakdown(
      steps: steps,
      stepGoal: pedo.dailyGoal,
      checkedInToday: true,
      streakDays: streakDays ?? provider.streak,
      medAdherenceRatio: 1.0,
      nightShieldActive: provider.isNightShieldActive,
      watchConnected: WatchSyncManager.instance.isConnected,
      heartRate: WatchSyncManager.instance.heartRate,
      spO2: 0,
    );

    _socialFeedKey.currentState?.openComposerWithPrefill(
      initialCategory: SocialPostCategory.checkinStory,
      checkinStory: SocialCheckinStoryAttachment(
        streakDays: streakDays ?? provider.streak,
        vitalityScore: breakdown.totalScore,
        stepsToday: steps,
        stepGoal: pedo.dailyGoal,
        waterMl: vit.waterMl,
        waterGoalMl: vit.waterGoalMl,
        moodLabel: moodLabel,
        energyLevel: energyLevel,
      ),
      initialCaption:
          'Hôm nay mình đạt ${breakdown.totalScore}/100 điểm Năng lượng & chuỗi ${streakDays ?? provider.streak} ngày bình an! ✅',
    );
  }

  Widget _buildQuickJumpChip({
    required Key key,
    required String label,
    required Color color,
    required VoidCallback onTap,
    required bool isDark,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        key: key,
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          decoration: BoxDecoration(
            color: color.withValues(alpha: isDark ? 0.2 : 0.11),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: color.withValues(alpha: 0.35)),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: isDark ? color.withValues(alpha: 0.95) : color,
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildQuickActionCard({
    required BuildContext context,
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: isDark ? AppDarkColors.card : AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: isDark ? AppDarkColors.border : AppColors.border),
          boxShadow: isDark
              ? const []
              : [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.03),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: AppTextStyles.title.copyWith(
                    fontSize: 13,
                    color: isDark ? AppDarkColors.textPrimary : AppColors.textPrimary,
                  ),
                ),
                Text(
                  subtitle,
                  style: AppTextStyles.caption.copyWith(
                    color: isDark ? AppDarkColors.textSecondary : AppColors.textSecondary,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appProvider = context.watch<AppProvider>();
    final strings = AppStrings.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return AppPage(
      child: ListView(
        controller: _scrollController,
        cacheExtent: 1200,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.only(top: 14, bottom: 24),
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      strings.text('Khoảnh khắc', 'Moments'),
                      style: AppTextStyles.h2.copyWith(
                        fontSize: 26,
                        color: isDark ? AppDarkColors.textPrimary : AppColors.textPrimary,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      strings.text(
                        'Sức khỏe chuẩn Pro · Đua chạy · Mạng xã hội hoạt động & tin tức',
                        'Vitality Pro · Running Arena · Activity & Social Feed',
                      ),
                      style: AppTextStyles.caption.copyWith(
                        color: isDark ? AppDarkColors.textSecondary : AppColors.textSecondary,
                        fontSize: 12,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Tooltip(
                message: strings.text('Kết bạn qua QR / SafeID', 'Add friend via QR / SafeID'),
                child: AppRoundIconButton(
                  icon: Icons.qr_code_scanner_rounded,
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const FriendsHubPage(initialTabIndex: 2),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 8),
              Tooltip(
                message: strings.text('Mở Tin nhắn gia đình', 'Open family messages'),
                child: AppRoundIconButton(
                  key: const Key('khoanh_khac_open_chat_btn'),
                  icon: Icons.chat_bubble_outline_rounded,
                  onPressed: () => appProvider.requestOpenMessagesTab(),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Quick Section Jump Pills
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            child: Row(
              children: [
                _buildQuickJumpChip(
                  key: const Key('circle_jump_locket'),
                  label: '📸 Khoảnh khắc',
                  color: const Color(0xFF0EA5E9),
                  onTap: () => _scrollToSection(_locketKey),
                  isDark: isDark,
                ),
                _buildQuickJumpChip(
                  key: const Key('circle_jump_vitality'),
                  label: '❤️ Sức khỏe & Check-in',
                  color: const Color(0xFF10B981),
                  onTap: () => _scrollToSection(_vitalityKey),
                  isDark: isDark,
                ),
                _buildQuickJumpChip(
                  key: const Key('circle_jump_arena'),
                  label: '🏃 Đấu trường chạy',
                  color: const Color(0xFFF97316),
                  onTap: () => _scrollToSection(_arenaKey),
                  isDark: isDark,
                ),
                _buildQuickJumpChip(
                  key: const Key('circle_jump_feed'),
                  label: '📰 Bảng tin hoạt động',
                  color: const Color(0xFF8B5CF6),
                  onTap: () => _scrollToSection(_socialFeedKey),
                  isDark: isDark,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          KeyedSubtree(
            key: _locketKey,
            child: const LocketCircleSection(),
          ),
          const SizedBox(height: 16),

          AppSectionLabel(
            strings.text('Vòng tròn an toàn', 'Safety circle'),
          ),
          const SizedBox(height: 10),
          const NightShieldBar(),
          if (appProvider.isNightShieldActive && WatchSyncManager.instance.isConnected) ...[
            const SizedBox(height: 10),
            const SleepApneaMonitorCard(),
          ],
          const SizedBox(height: 12),

          const CircleOrbitVisualizer(),
          const SizedBox(height: 12),
          if (appProvider.activeCircleEscortJourney != null) ...[
            const LiveSafetyCockpitCard(),
            const SizedBox(height: 12),
          ],
          if (appProvider.dailySafetyCapsule != null) ...[
            const AiSafetyCapsuleCard(),
            const SizedBox(height: 12),
          ],

          const SizedBox(height: 4),
          AppSectionLabel(strings.text('Tiện ích cộng đồng', 'Community tools')),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            child: Row(
              children: [
                _buildQuickActionCard(
                  context: context,
                  icon: Icons.radar_rounded,
                  color: AppColors.warning,
                  title: strings.text('Bản tin nguy cơ', 'Hazard Radar'),
                  subtitle: strings.text('Cảnh báo xung quanh', 'Nearby alerts'),
                  onTap: () => Navigator.pushNamed(context, '/hazard-feed'),
                ),
                const SizedBox(width: 10),
                _buildQuickActionCard(
                  context: context,
                  icon: Icons.auto_awesome_rounded,
                  color: const Color(0xFF8B5CF6),
                  title: strings.text('Trợ lý SoloCare AI', 'SoloCare AI'),
                  subtitle: strings.text('Tâm sự & Hỏi đáp', 'Chat & Help'),
                  onTap: () => SoloCareAiSheet.show(
                    context,
                    initialMode: SoloCareMode.companion,
                  ),
                ),
                const SizedBox(width: 10),
                _buildQuickActionCard(
                  context: context,
                  icon: Icons.radio_rounded,
                  color: const Color(0xFF3B82F6),
                  title: strings.text('Bộ đàm PTT', 'Walkie-Talkie'),
                  subtitle: strings.text('Nói nhanh tức thì', 'Push to Talk'),
                  onTap: () {
                    showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      backgroundColor: Colors.transparent,
                      builder: (_) => const WalkieTalkieDialog(),
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),

          // Nhóm 51: Samsung Health × Xiaomi Mi Fitness Vitality Pro + Smart Check-in Pro 2.0 + Bento Grid
          KeyedSubtree(
            key: _vitalityKey,
            child: AppSectionLabel(
              strings.text('Sức khỏe Cao cấp · SafeVitality Pro', 'SafeVitality Pro Health'),
            ),
          ),
          const SizedBox(height: 10),
          HealthVitalityCockpitCard(
            onStartRun: _openRunTracker,
            onShareVitality: () => _shareVitalitySnapshot(appProvider),
          ),
          const SizedBox(height: 12),
          SmartCheckinProCard(
            onShareCheckinStory: ({required streakDays, required moodLabel, required energyLevel}) {
              _shareVitalitySnapshot(
                appProvider,
                streakDays: streakDays,
                moodLabel: moodLabel,
                energyLevel: energyLevel,
              );
            },
          ),
          const SizedBox(height: 12),
          const HealthBentoMetricsGrid(),
          const SizedBox(height: 16),

          // Nhóm 51: SafeRun Arena (Weekly Podium Leaderboard & Running Challenges)
          KeyedSubtree(
            key: _arenaKey,
            child: SafeRunArenaSection(onStartRun: _openRunTracker),
          ),
          const SizedBox(height: 20),

          // Nhóm 51: SafeFeed 2.0 (Social Activity, News, Safety Events, Polls & RSVP)
          SocialFeedSection(key: _socialFeedKey),
        ],
      ),
    );
  }
}
