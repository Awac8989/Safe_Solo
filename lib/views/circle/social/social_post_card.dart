import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/app_strings.dart';
import '../../../core/app_theme.dart';
import '../../../core/widgets/app_shell.dart';
import '../../../core/widgets/top_toast.dart';
import '../../../core/widgets/voice_waveform.dart';
import '../../../models/social_post_model.dart';
import '../../../services/social_feed_service.dart';
import '../../../services/solocare_voice_service.dart';
import '../../../services/watch_sync_manager.dart';
import 'social_video_player.dart';

class SocialPostCard extends StatefulWidget {
  const SocialPostCard({
    super.key,
    required this.post,
    required this.onReact,
    required this.onOpenComments,
    required this.onToggleBookmark,
    required this.onShareToChat,
    this.onDelete,
    this.onReport,
  });

  final SocialPostModel post;
  final ValueChanged<SocialReactionType> onReact;
  final VoidCallback onOpenComments;
  final VoidCallback onToggleBookmark;
  final VoidCallback onShareToChat;
  final VoidCallback? onDelete;
  final VoidCallback? onReport;

  @override
  State<SocialPostCard> createState() => _SocialPostCardState();
}

class _SocialPostCardState extends State<SocialPostCard> {
  AudioPlayer? _audioPlayer;
  bool _isAudioPlaying = false;
  Duration _audioPos = Duration.zero;
  Duration _audioDur = Duration.zero;
  bool _showReactionTray = false;
  bool _expandRecipeSteps = false;
  final Set<int> _checkedIngredients = {};
  bool _isReadingRecipe = false;

  @override
  void dispose() {
    if (_isReadingRecipe) {
      unawaited(SoloCareVoiceService.instance.stop());
    }
    _audioPlayer?.dispose();
    super.dispose();
  }

  Future<void> _toggleAudio(String rawUrl) async {
    if (WatchSyncManager.kIsTesting) return;
    final resolved = SocialFeedService.instance.resolveMediaUrl(rawUrl);
    if (resolved.isEmpty) return;

    _audioPlayer ??= AudioPlayer()
      ..onPositionChanged.listen((p) {
        if (mounted) setState(() => _audioPos = p);
      })
      ..onDurationChanged.listen((d) {
        if (mounted) setState(() => _audioDur = d);
      })
      ..onPlayerComplete.listen((_) {
        if (mounted) {
          setState(() {
            _isAudioPlaying = false;
            _audioPos = Duration.zero;
          });
        }
      });

    try {
      if (_isAudioPlaying) {
        await _audioPlayer!.pause();
        if (mounted) setState(() => _isAudioPlaying = false);
      } else {
        await _audioPlayer!.play(UrlSource(resolved));
        if (mounted) setState(() => _isAudioPlaying = true);
      }
    } catch (_) {
      if (mounted) {
        TopToast.show(
          context,
          message: 'Không thể phát âm thanh lúc này.',
          icon: Icons.volume_off_rounded,
        );
      }
    }
  }

  Future<void> _openExternalUrl(String rawUrl) async {
    final clean = rawUrl.trim();
    if (clean.isEmpty) return;
    final uri = Uri.tryParse(clean);
    if (uri == null) return;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      if (mounted) {
        TopToast.show(
          context,
          message: 'Không thể mở liên kết ngoài.',
          icon: Icons.link_off_rounded,
        );
      }
    }
  }

  Future<void> _toggleReadRecipeHandsFree(SocialRecipeAttachment recipe) async {
    if (_isReadingRecipe) {
      await SoloCareVoiceService.instance.stop();
      if (mounted) setState(() => _isReadingRecipe = false);
      return;
    }

    final buffer = StringBuffer()
      ..write('Hướng dẫn nấu món ${recipe.dishName}. ');
    if (recipe.ingredients.isNotEmpty) {
      buffer.write('Nguyên liệu gồm: ${recipe.ingredients.join(', ')}. ');
    }
    for (var i = 0; i < recipe.steps.length; i++) {
      buffer.write('Bước ${i + 1}: ${recipe.steps[i]}. ');
    }

    setState(() => _isReadingRecipe = true);
    if (WatchSyncManager.kIsTesting) return;

    final ok = await SoloCareVoiceService.instance.speakClinicalCue(
      buffer.toString(),
      profile: SoloCareVoiceProfile.generalCare,
      keyTag: 'recipe_${widget.post.id}',
    );
    if (!ok && mounted) {
      setState(() => _isReadingRecipe = false);
      TopToast.show(
        context,
        message: 'Không thể đọc giọng nói trên thiết bị này.',
        icon: Icons.volume_off_rounded,
      );
    }
  }

  void _openImageViewer(String resolvedUrl) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(12),
        child: Stack(
          children: [
            InteractiveViewer(
              child: Center(
                child: Image.network(
                  resolvedUrl,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const Icon(
                    Icons.broken_image_outlined,
                    color: Colors.white54,
                    size: 56,
                  ),
                ),
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton(
                onPressed: () => Navigator.pop(ctx),
                icon: const Icon(Icons.close_rounded, color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Color _categoryColor(SocialPostCategory category) {
    switch (category) {
      case SocialPostCategory.music:
        return const Color(0xFF7C3AED);
      case SocialPostCategory.video:
        return const Color(0xFFEC4899);
      case SocialPostCategory.recipe:
        return const Color(0xFFEA580C);
      case SocialPostCategory.news:
        return const Color(0xFF0284C7);
      case SocialPostCategory.photo:
        return const Color(0xFF10B981);
      case SocialPostCategory.status:
        return AppColors.primary;
    }
  }

  String _formatRelativeTime(DateTime value, AppStrings strings) {
    final diff = DateTime.now().difference(value);
    if (diff.inMinutes < 1) return strings.text('Vừa xong', 'Just now');
    if (diff.inMinutes < 60) {
      return strings.text('${diff.inMinutes} phút trước', '${diff.inMinutes}m ago');
    }
    if (diff.inHours < 24) {
      return strings.text('${diff.inHours} giờ trước', '${diff.inHours}h ago');
    }
    return strings.text('${diff.inDays} ngày trước', '${diff.inDays}d ago');
  }

  String _formatClock(Duration d) {
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final post = widget.post;
    final strings = AppStrings.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textPrimary = isDark ? AppDarkColors.textPrimary : AppColors.textPrimary;
    final textSecondary = isDark ? AppDarkColors.textSecondary : AppColors.textSecondary;
    final cardSoft = isDark ? AppDarkColors.cardSoft : const Color(0xFFF4F7F5);
    final borderColor = isDark ? AppDarkColors.border : AppColors.border;
    final catColor = _categoryColor(post.category);

    final imageItems = post.media.where((m) => m.type == 'IMAGE').toList();
    final videoItems = post.media.where((m) => m.type == 'VIDEO').toList();
    final audioItems = post.media.where((m) => m.type == 'AUDIO').toList();

    return AppCard(
      key: Key('social_post_card_${post.id}'),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Header: Avatar, Author, Meta, Category Pill, Bookmark & Menu
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 21,
                backgroundColor: catColor.withValues(alpha: 0.16),
                child: Text(
                  post.authorName.trim().isNotEmpty
                      ? post.authorName.trim()[0].toUpperCase()
                      : 'S',
                  style: AppTextStyles.title.copyWith(
                    color: catColor,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            post.authorName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.title.copyWith(
                              fontSize: 14.5,
                              color: textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: catColor.withValues(alpha: isDark ? 0.22 : 0.12),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '${post.category.emoji} ${post.category.labelVi}',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: isDark ? catColor.withValues(alpha: 0.95) : catColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${_formatRelativeTime(post.createdAt, strings)} · ${post.visibility.labelVi}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.caption.copyWith(
                        color: textSecondary,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              if (!post.isLocalLegacy) ...[
                IconButton(
                  tooltip: strings.text('Lưu bài viết', 'Bookmark'),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                  onPressed: widget.onToggleBookmark,
                  icon: Icon(
                    post.isBookmarked ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
                    size: 20,
                    color: post.isBookmarked ? AppColors.warning : textSecondary,
                  ),
                ),
                PopupMenuButton<String>(
                  padding: EdgeInsets.zero,
                  icon: Icon(Icons.more_horiz_rounded, color: textSecondary, size: 20),
                  onSelected: (action) {
                    if (action == 'delete') widget.onDelete?.call();
                    if (action == 'report') widget.onReport?.call();
                  },
                  itemBuilder: (_) => [
                    if (post.isMine)
                      const PopupMenuItem(
                        value: 'delete',
                        child: Row(
                          children: [
                            Icon(Icons.delete_outline_rounded, size: 18, color: AppColors.destructive),
                            SizedBox(width: 8),
                            Text('Xóa bài viết'),
                          ],
                        ),
                      ),
                    if (!post.isMine)
                      const PopupMenuItem(
                        value: 'report',
                        child: Row(
                          children: [
                            Icon(Icons.flag_outlined, size: 18, color: AppColors.warning),
                            SizedBox(width: 8),
                            Text('Báo cáo nội dung'),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),

          // Safety badge / Mood pill
          if (post.safetyBadge != null || post.mood.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (post.safetyBadge != null && !post.safetyBadge!.isEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: isDark ? 0.22 : 0.12),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      post.safetyBadge!.label,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: isDark ? AppDarkColors.primaryGlow : AppColors.primary,
                      ),
                    ),
                  ),
                if (post.mood.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppColors.warning.withValues(alpha: isDark ? 0.2 : 0.12),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '😊 ${post.mood}',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: isDark ? const Color(0xFFFDE68A) : const Color(0xFFB45309),
                      ),
                    ),
                  ),
              ],
            ),
          ],

          // Title & Content
          if (post.title.isNotEmpty && post.category != SocialPostCategory.recipe) ...[
            const SizedBox(height: 10),
            Text(
              post.title,
              style: AppTextStyles.title.copyWith(
                fontSize: 16,
                color: textPrimary,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
          if (post.content.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              post.content,
              style: AppTextStyles.bodyLarge.copyWith(
                color: textPrimary,
                height: 1.5,
                fontSize: 14.5,
              ),
            ),
          ],

          // 2. Category-specific Rich Cards
          if (post.music != null && !post.music!.isEmpty) ...[
            const SizedBox(height: 12),
            _buildMusicCard(post.music!, isDark, textPrimary, textSecondary, borderColor),
          ],

          if (post.recipe != null && !post.recipe!.isEmpty) ...[
            const SizedBox(height: 12),
            _buildRecipeCard(post.recipe!, isDark, textPrimary, textSecondary, cardSoft, borderColor),
          ],

          if (post.news != null && !post.news!.isEmpty) ...[
            const SizedBox(height: 12),
            _buildNewsCard(post.news!, isDark, textPrimary, textSecondary, cardSoft, borderColor),
          ],

          // 3. Video Attachment
          if (videoItems.isNotEmpty) ...[
            const SizedBox(height: 12),
            SocialVideoPlayer(
              videoUrl: SocialFeedService.instance.resolveMediaUrl(videoItems.first.url),
              thumbnailUrl: videoItems.first.thumbnailUrl != null
                  ? SocialFeedService.instance.resolveMediaUrl(videoItems.first.thumbnailUrl!)
                  : null,
              durationSec: videoItems.first.durationSec,
            ),
          ],

          // 4. Multi-Image Grid
          if (imageItems.isNotEmpty) ...[
            const SizedBox(height: 12),
            _buildImageGrid(imageItems),
          ],

          // 5. Real Voice Note Audio Player (replaces old fake 0:15!)
          if (audioItems.isNotEmpty &&
              (post.music == null || post.music!.audioUrl.isEmpty)) ...[
            const SizedBox(height: 12),
            _buildVoiceNoteBar(
              audioItems.first,
              isDark,
              textPrimary,
              textSecondary,
              cardSoft,
            ),
          ],

          // 6. Hashtags
          if (post.tags.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: post.tags
                  .map(
                    (tag) => Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: cardSoft,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: borderColor),
                      ),
                      child: Text(
                        '#$tag',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: isDark ? AppDarkColors.primaryGlow : AppColors.primary,
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ],

          // 7. Latest Comment Preview
          if (post.comments.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: cardSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '${post.comments.last.userName}: ${post.comments.last.content}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.body.copyWith(
                  color: textSecondary,
                  fontSize: 12.5,
                ),
              ),
            ),
          ],

          // 8. Reaction Picker Tray (when expanded)
          if (_showReactionTray) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: cardSoft,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: borderColor),
              ),
              child: Wrap(
                alignment: WrapAlignment.spaceEvenly,
                spacing: 4,
                runSpacing: 4,
                children: SocialReactionType.values.map((r) {
                  final active = post.myReaction == r;
                  return InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () {
                      setState(() => _showReactionTray = false);
                      widget.onReact(r);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: active
                            ? AppColors.primary.withValues(alpha: 0.16)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '${r.emoji} ${r.labelVi}',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                          color: textPrimary,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ],

          const SizedBox(height: 12),
          Divider(height: 1, color: borderColor),
          const SizedBox(height: 10),

          // 9. Action Footer (React / Comment / Share)
          Row(
            children: [
              Expanded(
                child: _SocialFooterButton(
                  icon: post.myReaction != null
                      ? null
                      : Icons.favorite_border_rounded,
                  emoji: post.myReaction?.emoji,
                  label: post.reactionsCount > 0
                      ? '${post.myReaction?.labelVi ?? 'Thích'} · ${post.reactionsCount}'
                      : (post.myReaction?.labelVi ?? 'Thích'),
                  highlighted: post.myReaction != null,
                  onTap: () => widget.onReact(post.myReaction ?? SocialReactionType.heart),
                  onLongPress: () => setState(() => _showReactionTray = !_showReactionTray),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _SocialFooterButton(
                  icon: Icons.mode_comment_outlined,
                  label: post.commentsCount > 0
                      ? 'Bình luận · ${post.commentsCount}'
                      : 'Bình luận',
                  onTap: widget.onOpenComments,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _SocialFooterButton(
                  icon: Icons.send_rounded,
                  label: 'Gửi bạn',
                  onTap: widget.onShareToChat,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMusicCard(
    SocialMusicAttachment music,
    bool isDark,
    Color textPrimary,
    Color textSecondary,
    Color borderColor,
  ) {
    final hasDirectAudio = music.audioUrl.isNotEmpty;
    final hasSourceLink = music.sourceUrl.isNotEmpty;
    final resolvedCover = SocialFeedService.instance.resolveMediaUrl(music.coverUrl);

    return Container(
      key: Key('music_card_${widget.post.id}'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [const Color(0xFF2E1065), const Color(0xFF1E1B4B)]
              : [const Color(0xFFF5F3FF), const Color(0xFFEEF2FF)],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color(0xFF7C3AED).withValues(alpha: isDark ? 0.45 : 0.25),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: resolvedCover.isNotEmpty
                    ? Image.network(
                        resolvedCover,
                        width: 58,
                        height: 58,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => _musicIconBox(),
                      )
                    : _musicIconBox(),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      music.title.isNotEmpty ? music.title : 'Bài hát được chia sẻ',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.title.copyWith(
                        fontSize: 14.5,
                        color: textPrimary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (music.artist.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        music.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.caption.copyWith(
                          color: textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFF7C3AED).withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        music.provider,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: isDark ? const Color(0xFFDDD6FE) : const Color(0xFF6D28D9),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (hasDirectAudio)
                IconButton(
                  onPressed: () => _toggleAudio(music.audioUrl),
                  style: IconButton.styleFrom(
                    backgroundColor: const Color(0xFF7C3AED),
                    foregroundColor: Colors.white,
                  ),
                  icon: Icon(_isAudioPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded),
                ),
            ],
          ),
          if (hasDirectAudio && (_isAudioPlaying || _audioDur.inSeconds > 0)) ...[
            const SizedBox(height: 10),
            LinearProgressIndicator(
              value: _audioDur.inMilliseconds > 0
                  ? (_audioPos.inMilliseconds / _audioDur.inMilliseconds).clamp(0.0, 1.0)
                  : 0.0,
              backgroundColor: const Color(0xFF7C3AED).withValues(alpha: 0.2),
              color: const Color(0xFF7C3AED),
              minHeight: 4,
              borderRadius: BorderRadius.circular(99),
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(_formatClock(_audioPos), style: TextStyle(fontSize: 11, color: textSecondary)),
                Text(
                  _audioDur.inSeconds > 0
                      ? _formatClock(_audioDur)
                      : _formatClock(Duration(seconds: music.durationSec)),
                  style: TextStyle(fontSize: 11, color: textSecondary),
                ),
              ],
            ),
          ],
          if (hasSourceLink) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => _openExternalUrl(music.sourceUrl),
                style: OutlinedButton.styleFrom(
                  foregroundColor: isDark ? const Color(0xFFDDD6FE) : const Color(0xFF6D28D9),
                  side: BorderSide(
                    color: const Color(0xFF7C3AED).withValues(alpha: 0.45),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
                ),
                icon: const Icon(Icons.headphones_rounded, size: 17),
                label: const Text(
                  'Mở nghe bài hát',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _musicIconBox() {
    return Container(
      width: 58,
      height: 58,
      decoration: BoxDecoration(
        color: const Color(0xFF7C3AED),
        borderRadius: BorderRadius.circular(12),
      ),
      child: const Icon(Icons.music_note_rounded, color: Colors.white, size: 30),
    );
  }

  Widget _buildRecipeCard(
    SocialRecipeAttachment recipe,
    bool isDark,
    Color textPrimary,
    Color textSecondary,
    Color cardSoft,
    Color borderColor,
  ) {
    final totalMin = recipe.prepMinutes + recipe.cookMinutes;
    final shownSteps = _expandRecipeSteps
        ? recipe.steps
        : recipe.steps.take(3).toList();

    return Container(
      key: Key('recipe_card_${widget.post.id}'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF2A1810) : const Color(0xFFFFF7ED),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color(0xFFEA580C).withValues(alpha: isDark ? 0.45 : 0.28),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.restaurant_menu_rounded, color: Color(0xFFEA580C), size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  recipe.dishName.isNotEmpty ? recipe.dishName : 'Công thức nấu ăn',
                  style: AppTextStyles.title.copyWith(
                    fontSize: 16,
                    color: textPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (totalMin > 0)
                _recipeMetaChip('⏱️ $totalMin phút', isDark),
              _recipeMetaChip('🍽️ ${recipe.servings} phần', isDark),
              _recipeMetaChip('🔥 ${recipe.difficultyLabelVi}', isDark),
            ],
          ),
          if (recipe.ingredients.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              'Nguyên liệu (chạm để tích đã chuẩn bị):',
              style: AppTextStyles.bodyStrong.copyWith(
                fontSize: 12.5,
                color: textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            for (var i = 0; i < recipe.ingredients.length; i++)
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () {
                  setState(() {
                    if (_checkedIngredients.contains(i)) {
                      _checkedIngredients.remove(i);
                    } else {
                      _checkedIngredients.add(i);
                    }
                  });
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        _checkedIngredients.contains(i)
                            ? Icons.check_box_rounded
                            : Icons.check_box_outline_blank_rounded,
                        size: 18,
                        color: _checkedIngredients.contains(i)
                            ? AppColors.primary
                            : const Color(0xFFEA580C),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          recipe.ingredients[i],
                          style: TextStyle(
                            fontSize: 13,
                            color: _checkedIngredients.contains(i)
                                ? textSecondary
                                : textPrimary,
                            decoration: _checkedIngredients.contains(i)
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
          if (recipe.steps.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              'Cách làm từng bước:',
              style: AppTextStyles.bodyStrong.copyWith(
                fontSize: 12.5,
                color: textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            for (var i = 0; i < shownSteps.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 22,
                      height: 22,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(
                        color: Color(0xFFEA580C),
                        shape: BoxShape.circle,
                      ),
                      child: Text(
                        '${i + 1}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        shownSteps[i],
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.4,
                          color: textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (recipe.steps.length > 3)
              TextButton(
                onPressed: () => setState(() => _expandRecipeSteps = !_expandRecipeSteps),
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(0, 28),
                ),
                child: Text(
                  _expandRecipeSteps
                      ? 'Thu gọn bước làm'
                      : 'Xem thêm ${recipe.steps.length - 3} bước nữa',
                  style: const TextStyle(
                    color: Color(0xFFEA580C),
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5,
                  ),
                ),
              ),
          ],
          if (recipe.nutritionNote.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              '💡 Mẹo dinh dưỡng: ${recipe.nutritionNote}',
              style: TextStyle(
                fontSize: 12,
                fontStyle: FontStyle.italic,
                color: textSecondary,
              ),
            ),
          ],
          if (recipe.steps.isNotEmpty) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                key: Key('recipe_tts_btn_${widget.post.id}'),
                onPressed: () => _toggleReadRecipeHandsFree(recipe),
                style: OutlinedButton.styleFrom(
                  foregroundColor: isDark ? const Color(0xFFFDBA74) : const Color(0xFFC2410C),
                  side: BorderSide(
                    color: const Color(0xFFEA580C).withValues(alpha: 0.45),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
                ),
                icon: Icon(
                  _isReadingRecipe ? Icons.stop_circle_outlined : Icons.record_voice_over_rounded,
                  size: 18,
                ),
                label: Text(
                  _isReadingRecipe ? 'Dừng đọc công thức' : 'Đọc từng bước rảnh tay (Voice)',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _recipeMetaChip(String label, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFFEA580C).withValues(alpha: isDark ? 0.24 : 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: isDark ? const Color(0xFFFDBA74) : const Color(0xFFC2410C),
        ),
      ),
    );
  }

  Widget _buildNewsCard(
    SocialNewsAttachment news,
    bool isDark,
    Color textPrimary,
    Color textSecondary,
    Color cardSoft,
    Color borderColor,
  ) {
    final resolvedImg = SocialFeedService.instance.resolveMediaUrl(news.imageUrl);
    return InkWell(
      key: Key('news_card_${widget.post.id}'),
      borderRadius: BorderRadius.circular(16),
      onTap: news.url.isNotEmpty ? () => _openExternalUrl(news.url) : null,
      child: Container(
        decoration: BoxDecoration(
          color: cardSoft,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: borderColor),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (resolvedImg.isNotEmpty)
              AspectRatio(
                aspectRatio: 16 / 9,
                child: Image.network(
                  resolvedImg,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.public_rounded, size: 14, color: Color(0xFF0284C7)),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          news.sourceName.isNotEmpty ? news.sourceName : 'Tin tức SafeSolo',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: isDark ? const Color(0xFF7DD3FC) : const Color(0xFF0369A1),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    news.headline.isNotEmpty ? news.headline : news.url,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.title.copyWith(
                      fontSize: 14.5,
                      color: textPrimary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (news.summary.isNotEmpty) ...[
                    const SizedBox(height: 5),
                    Text(
                      news.summary,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.body.copyWith(
                        fontSize: 12.5,
                        color: textSecondary,
                        height: 1.4,
                      ),
                    ),
                  ],
                  if (news.url.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Text(
                          'Đọc bài viết gốc',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: isDark ? const Color(0xFF7DD3FC) : const Color(0xFF0284C7),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.open_in_new_rounded,
                          size: 14,
                          color: isDark ? const Color(0xFF7DD3FC) : const Color(0xFF0284C7),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildImageGrid(List<SocialMediaItem> images) {
    if (images.length == 1) {
      final resolved = SocialFeedService.instance.resolveMediaUrl(images.first.url);
      return GestureDetector(
        onTap: () => _openImageViewer(resolved),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: AspectRatio(
            aspectRatio: 4 / 3,
            child: Image.network(
              resolved,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => Container(
                color: Colors.black12,
                alignment: Alignment.center,
                child: const Icon(Icons.image_not_supported_outlined),
              ),
            ),
          ),
        ),
      );
    }

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: images.length > 4 ? 4 : images.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 6,
        mainAxisSpacing: 6,
        childAspectRatio: 1.15,
      ),
      itemBuilder: (_, idx) {
        final resolved = SocialFeedService.instance.resolveMediaUrl(images[idx].url);
        return GestureDetector(
          onTap: () => _openImageViewer(resolved),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.network(
              resolved,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => Container(
                color: Colors.black12,
                alignment: Alignment.center,
                child: const Icon(Icons.image_not_supported_outlined),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildVoiceNoteBar(
    SocialMediaItem audio,
    bool isDark,
    Color textPrimary,
    Color textSecondary,
    Color cardSoft,
  ) {
    final progress = _audioDur.inMilliseconds > 0
        ? (_audioPos.inMilliseconds / _audioDur.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;
    final totalDuration = _audioDur.inSeconds > 0
        ? _audioDur
        : Duration(seconds: audio.durationSec > 0 ? audio.durationSec : 0);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: cardSoft,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          InkWell(
            onTap: () => _toggleAudio(audio.url),
            borderRadius: BorderRadius.circular(999),
            child: Container(
              width: 38,
              height: 38,
              decoration: const BoxDecoration(
                color: AppColors.primary,
                shape: BoxShape.circle,
              ),
              child: Icon(
                _isAudioPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: VoiceWaveform(
              bars: 18,
              progress: _isAudioPlaying ? progress : 0.25,
              height: 22,
              barWidth: 2,
              gap: 3.5,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            _isAudioPlaying
                ? _formatClock(_audioPos)
                : (totalDuration.inSeconds > 0 ? _formatClock(totalDuration) : 'Voice'),
            style: AppTextStyles.caption.copyWith(
              color: textSecondary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _SocialFooterButton extends StatelessWidget {
  const _SocialFooterButton({
    this.icon,
    this.emoji,
    required this.label,
    required this.onTap,
    this.onLongPress,
    this.highlighted = false,
  });

  final IconData? icon;
  final String? emoji;
  final String label;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = highlighted
        ? AppColors.primary.withValues(alpha: isDark ? 0.22 : 0.12)
        : (isDark ? AppDarkColors.secondary : AppColors.secondary);
    final fg = highlighted
        ? (isDark ? AppDarkColors.primaryGlow : AppColors.primary)
        : (isDark ? AppDarkColors.textPrimary : AppColors.textPrimary);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(12),
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (emoji != null)
                Text(emoji!, style: const TextStyle(fontSize: 14))
              else if (icon != null)
                Icon(icon, size: 16, color: fg),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: fg,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
