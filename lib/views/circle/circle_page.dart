import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../../core/providers/app_provider.dart';
import '../../core/widgets/app_shell.dart';
import '../audio/walkie_talkie_dialog.dart';
import '../emergency/solocare_ai_sheet.dart';
import '../friends/friends_hub_page.dart';
import '../../services/ai_solocare_service.dart';
import '../../services/watch_sync_manager.dart';
import 'social/social_feed_section.dart';
import 'widgets/locket_circle_section.dart';
import 'widgets/night_shield_bar.dart';
import 'widgets/circle_orbit_visualizer.dart';
import 'widgets/live_safety_cockpit_card.dart';
import 'widgets/ai_safety_capsule_card.dart';
import '../health/widgets/sleep_apnea_monitor_card.dart';

class CirclePage extends StatefulWidget {
  const CirclePage({super.key});

  @override
  State<CirclePage> createState() => _CirclePageState();
}

class _CirclePageState extends State<CirclePage> {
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
                        'Bình an cùng người thân · Chia sẻ nhạc, video, món ngon & tin tức',
                        'Stay safe & share music, videos, recipes & news',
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
          const SizedBox(height: 14),
          const LocketCircleSection(),
          const SizedBox(height: 20),
          AppSectionLabel(strings.text('Vòng tròn an toàn', 'Safety circle')),
          const SizedBox(height: 10),
          const NightShieldBar(),
          if (appProvider.isNightShieldActive && WatchSyncManager.instance.isConnected) ...[
            const SizedBox(height: 10),
            const SleepApneaMonitorCard(),
          ],
          const SizedBox(height: 14),
          const CircleOrbitVisualizer(),
          const SizedBox(height: 14),
          if (appProvider.activeCircleEscortJourney != null) ...[
            const LiveSafetyCockpitCard(),
            const SizedBox(height: 14),
          ],
          if (appProvider.dailySafetyCapsule != null) ...[
            const AiSafetyCapsuleCard(),
            const SizedBox(height: 14),
          ],
          const SizedBox(height: 6),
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
          const SizedBox(height: 20),
          // Upgraded Mini Social Network (SafeFeed): Status, Photos, Videos, Music, Cooking Recipes, News
          const SocialFeedSection(),
        ],
      ),
    );
  }
}
