import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../../core/providers/app_provider.dart';
import '../../core/widgets/app_shell.dart';
import '../../core/widgets/top_toast.dart';
import '../../core/widgets/voice_waveform.dart';
import '../audio/walkie_talkie_dialog.dart';
import '../emergency/solocare_ai_sheet.dart';
import '../friends/friends_hub_page.dart';
import '../../services/ai_solocare_service.dart';
import '../../services/watch_sync_manager.dart';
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
  CircleScope _filter = CircleScope.family;

  AppStrings _snapshotStrings() {
    return AppStrings(context.read<AppProvider>().language);
  }

  Future<void> _openComposer() async {
    final strings = _snapshotStrings();
    final controller = TextEditingController();
    Mood selectedMood = Mood.calm;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setState) {
            final isDark = Theme.of(context).brightness == Brightness.dark;
            final textColor = AppTheme.textPrimary(context);
            return AlertDialog(
              title: Text(strings.text('Đăng trạng thái', 'Post status')),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: controller,
                      maxLines: 4,
                      decoration: InputDecoration(
                        hintText: strings.text(
                          'Bạn muốn cả nhà biết điều gì hôm nay?',
                          'What would you like everyone to know today?',
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<Mood>(
                      isExpanded: true,
                      initialValue: selectedMood,
                      dropdownColor: isDark ? AppDarkColors.surfaceElevated : AppColors.surface,
                      style: AppTextStyles.bodyLarge.copyWith(color: textColor),
                      borderRadius: BorderRadius.circular(AppRadius.lg),
                      decoration: InputDecoration(
                        labelText: strings.text('Cảm xúc', 'Mood'),
                      ),
                      items: Mood.values
                          .map(
                            (mood) => DropdownMenuItem<Mood>(
                              value: mood,
                              child: Text(
                                strings.moodLabel(mood),
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyles.bodyLarge.copyWith(color: textColor),
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (value) {
                        setState(() => selectedMood = value ?? Mood.calm);
                      },
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: Text(strings.text('Hủy', 'Cancel')),
                ),
                ElevatedButton(
                  onPressed: () async {
                    final text = controller.text.trim();
                    if (text.isEmpty) {
                      return;
                    }
                    await dialogContext.read<AppProvider>().createCirclePost(
                      message: text,
                      mood: selectedMood,
                      scope: _filter,
                    );
                    if (!dialogContext.mounted) {
                      return;
                    }
                    Navigator.pop(dialogContext);
                    TopToast.show(
                      context,
                      message: strings.text('Đã đăng trạng thái mới.', 'Status posted.'),
                    );
                  },
                  child: Text(strings.text('Đăng', 'Post')),
                ),
              ],
            );
          },
        );
      },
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
    final userName = appProvider.user?.name ?? strings.text('Bạn', 'You');
    final posts = appProvider.postsFor(_filter);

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
                        'Cập nhật bình an bằng ảnh cùng người thân',
                        'Share live safety moments with loved ones',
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
          // Community Quick Action Cards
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
          AppSectionLabel(strings.text('Bảng tin trạng thái', 'Status feed')),
          const SizedBox(height: 10),
          AppSegmentedControl<CircleScope>(
            value: _filter,
            items: [
              AppSegmentItem(
                value: CircleScope.family,
                label: strings.text('Gia đình', 'Family'),
                icon: Icons.groups_2_outlined,
              ),
              AppSegmentItem(
                value: CircleScope.community,
                label: strings.text('Cộng đồng', 'Community'),
                icon: Icons.workspace_premium_outlined,
              ),
            ],
            onChanged: (value) => setState(() => _filter = value),
          ),
          const SizedBox(height: 18),
          GestureDetector(
            onTap: _openComposer,
            child: AppCard(
              child: Row(
                children: [
                  Container(
                    width: 50,
                    height: 50,
                    decoration: const BoxDecoration(
                      color: Color(0xFF3DC87D),
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      userName.trim().isNotEmpty ? userName.trim().substring(0, 1).toUpperCase() : 'U',
                      style: AppTextStyles.title.copyWith(color: Colors.white),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          strings.text('Chia sẻ trạng thái nhanh', 'Post a quick status'),
                          style: AppTextStyles.title,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          strings.text(
                            'Chạm để chia sẻ cảm xúc, điểm danh hoặc tin nhắn ngắn',
                            'Tap to share a mood, check-in, or short message',
                          ),
                          style: AppTextStyles.body.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.edit_note_rounded,
                    color: AppColors.warning,
                    size: 30,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          for (final post in posts) ...[
            _CirclePostCard(
              post: post,
              onCheer: () async {
                await context.read<AppProvider>().toggleCircleCheer(post.id);
                if (!context.mounted) {
                  return;
                }
                TopToast.show(
                  context,
                  message: strings.text('Đã gửi cái ôm.', 'Support sent.'),
                  icon: Icons.favorite_rounded,
                );
              },
              onReply: () => _openReplySheet(context, post),
            ),
            const SizedBox(height: 16),
          ],
          if (posts.isEmpty)
            AppCard(
              child: Text(
                strings.text(
                  'Chưa có bài đăng nào. Hãy chia sẻ trạng thái đầu tiên của bạn.',
                  'No posts yet. Share your first update.',
                ),
                style: AppTextStyles.bodyLarge,
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _openReplySheet(BuildContext context, CirclePost post) async {
    final strings = AppStrings(context.read<AppProvider>().language);
    final controller = TextEditingController();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        return Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 10,
            bottom: MediaQuery.of(sheetContext).viewInsets.bottom + 20,
          ),
          child: Consumer<AppProvider>(
            builder: (context, provider, _) {
              final livePost = provider.circlePosts
                  .where((item) => item.id == post.id)
                  .firstOrNull;

              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 48,
                      height: 5,
                      decoration: BoxDecoration(
                        color: AppColors.border,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(strings.text('Phản hồi bài đăng', 'Reply to post'), style: AppTextStyles.h3),
                  const SizedBox(height: 6),
                  Text(
                    livePost?.message ?? post.message,
                    style: AppTextStyles.body.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  if ((livePost?.replyItems ?? post.replyItems).isNotEmpty) ...[
                    SizedBox(
                      height: 220,
                      child: ListView.separated(
                        itemCount: (livePost?.replyItems ?? post.replyItems).length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final reply = (livePost?.replyItems ?? post.replyItems)[index];
                          return AppCard(
                            padding: const EdgeInsets.all(14),
                            color: reply.mine ? AppColors.primarySoft : AppColors.accent,
                            shadow: const [],
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(reply.author, style: AppTextStyles.bodyStrong),
                                const SizedBox(height: 4),
                                Text(reply.message, style: AppTextStyles.bodyLarge),
                                const SizedBox(height: 4),
                                Text(
                                  _formatRelativeTime(reply.createdAt, strings),
                                  style: AppTextStyles.caption,
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                  TextField(
                    controller: controller,
                    minLines: 2,
                    maxLines: 4,
                    decoration: InputDecoration(
                      hintText: strings.text(
                        'Gửi lời nhắn động viên hoặc trao đổi nhanh...',
                        'Send a quick reply or encouragement...',
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () async {
                        final text = controller.text.trim();
                        if (text.isEmpty) {
                          return;
                        }
                        await sheetContext.read<AppProvider>().replyToCirclePost(
                          post.id,
                          text,
                        );
                        controller.clear();
                        if (!sheetContext.mounted) {
                          return;
                        }
                        TopToast.show(
                          context,
                          message: strings.text('Đã gửi phản hồi.', 'Reply sent.'),
                          icon: Icons.reply_rounded,
                        );
                      },
                      child: Text(strings.text('Gửi phản hồi', 'Send reply')),
                    ),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }

  String _formatRelativeTime(DateTime value, AppStrings strings) {
    final difference = DateTime.now().difference(value);
    if (difference.inMinutes < 1) {
      return strings.text('Vừa xong', 'Just now');
    }
    if (difference.inMinutes < 60) {
      return strings.text('${difference.inMinutes} phút trước', '${difference.inMinutes} min ago');
    }
    if (difference.inHours < 24) {
      return strings.text('${difference.inHours} giờ trước', '${difference.inHours}h ago');
    }
    return strings.text('${difference.inDays} ngày trước', '${difference.inDays}d ago');
  }
}

class _CirclePostCard extends StatelessWidget {
  const _CirclePostCard({
    required this.post,
    required this.onCheer,
    required this.onReply,
  });

  final CirclePost post;
  final VoidCallback onCheer;
  final VoidCallback onReply;

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textPrimary = isDark ? AppDarkColors.textPrimary : AppColors.textPrimary;
    final textSecondary = isDark ? AppDarkColors.textSecondary : AppColors.textSecondary;
    final accentBg = isDark ? AppDarkColors.cardSoft : AppColors.accent;
    final primarySoft = isDark ? AppDarkColors.primarySoft : AppColors.primarySoft;
    final primaryAccent = isDark ? AppDarkColors.primary : AppColors.primary;

    return AppCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: post.mine
                      ? (isDark ? const Color(0xFF1E3A5F) : const Color(0xFFE3F0FF))
                      : primarySoft,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Text(
                  post.author.trim().isNotEmpty ? post.author.trim().substring(0, 1).toUpperCase() : 'U',
                  style: AppTextStyles.title.copyWith(color: primaryAccent),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(post.author, style: AppTextStyles.title.copyWith(color: textPrimary)),
                    Text(
                      _formatRelativeTime(post.createdAt, strings),
                      style: AppTextStyles.caption.copyWith(color: textSecondary),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: primarySoft,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  post.scope == CircleScope.family
                      ? strings.text('Gia đình', 'Family')
                      : strings.text('Cộng đồng', 'Community'),
                  style: AppTextStyles.caption.copyWith(color: primaryAccent),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              const Icon(
                Icons.sentiment_satisfied_alt_rounded,
                color: AppColors.warning,
                size: 40,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  post.moodLabel,
                  style: AppTextStyles.h3.copyWith(fontSize: 20, color: textPrimary),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            post.message,
            style: AppTextStyles.bodyLarge.copyWith(
              color: textPrimary,
              height: 1.55,
            ),
          ),
          if (post.voiceNote) ...[
            const SizedBox(height: 18),
            AppCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              color: accentBg,
              shadow: const [],
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: primaryAccent,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.play_arrow_rounded, color: Colors.white),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: VoiceWaveform(
                      bars: 18,
                      progress: 0.45,
                      height: 24,
                      barWidth: 2,
                      gap: 4,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '0:15',
                    style: AppTextStyles.bodyStrong.copyWith(
                      color: textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (post.replyItems.isNotEmpty) ...[
            const SizedBox(height: 16),
            AppCard(
              padding: const EdgeInsets.all(14),
              color: accentBg,
              shadow: const [],
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    strings.text('Phản hồi mới nhất', 'Latest reply'),
                    style: AppTextStyles.bodyStrong.copyWith(color: textPrimary),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${post.replyItems.last.author}: ${post.replyItems.last.message}',
                    style: AppTextStyles.body.copyWith(color: textSecondary),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 18),
          const Divider(),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _ActionPill(
                  icon: post.cheeredByMe
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  iconColor: post.cheeredByMe
                      ? AppColors.destructive
                      : textPrimary,
                  label: strings.text('Gửi cái ôm · ${post.cheers}', 'Support · ${post.cheers}'),
                  onTap: onCheer,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _ActionPill(
                  icon: Icons.reply_rounded,
                  label: strings.text('Phản hồi · ${post.replies}', 'Reply · ${post.replies}'),
                  onTap: onReply,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _formatRelativeTime(DateTime value, AppStrings strings) {
    final difference = DateTime.now().difference(value);
    if (difference.inMinutes < 1) {
      return strings.text('Vừa xong', 'Just now');
    }
    if (difference.inMinutes < 60) {
      return strings.text('${difference.inMinutes} phút trước', '${difference.inMinutes} min ago');
    }
    if (difference.inHours < 24) {
      return strings.text('${difference.inHours} giờ trước', '${difference.inHours}h ago');
    }
    return strings.text('${difference.inDays} ngày trước', '${difference.inDays}d ago');
  }
}

class _ActionPill extends StatelessWidget {
  const _ActionPill({
    required this.icon,
    required this.label,
    required this.onTap,
    this.iconColor,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? AppDarkColors.textPrimary : AppColors.textPrimary;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: isDark ? AppDarkColors.secondary : AppColors.secondary,
            borderRadius: BorderRadius.circular(AppRadius.lg),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 18, color: iconColor ?? fg),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.bodyStrong.copyWith(color: fg),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
