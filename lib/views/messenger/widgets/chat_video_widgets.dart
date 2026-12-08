import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/app_theme.dart';
import '../../../core/constants.dart';
import '../../circle/social/social_video_player.dart';

/// Nhóm 50: Thẻ bong bóng Video chia sẻ từ ứng dụng khác (TikTok, YouTube, Shorts, Facebook, Instagram...).
class ExternalVideoMessageCard extends StatelessWidget {
  const ExternalVideoMessageCard({
    super.key,
    required this.msgId,
    required this.content,
    required this.meta,
    required this.isMine,
  });

  final String msgId;
  final String content;
  final Map<String, dynamic> meta;
  final bool isMine;

  ({String label, Color color, IconData icon}) _platformBadge(String rawPlatform, String url) {
    final p = rawPlatform.toUpperCase();
    final lower = url.toLowerCase();
    if (p.contains('TIKTOK') || lower.contains('tiktok.com')) {
      return (label: 'TikTok', color: const Color(0xFF111827), icon: Icons.music_video_rounded);
    }
    if (p.contains('YOUTUBE') || lower.contains('youtube.com') || lower.contains('youtu.be')) {
      final isShort = p.contains('SHORTS') || lower.contains('/shorts/');
      return (
        label: isShort ? 'YouTube Shorts' : 'YouTube',
        color: const Color(0xFFDC2626),
        icon: Icons.play_circle_fill_rounded,
      );
    }
    if (p.contains('FACEBOOK') || lower.contains('facebook.com') || lower.contains('fb.watch')) {
      return (label: 'Facebook Video', color: const Color(0xFF1877F2), icon: Icons.ondemand_video_rounded);
    }
    if (p.contains('INSTAGRAM') || lower.contains('instagram.com')) {
      return (label: 'Instagram Reels', color: const Color(0xFFE1306C), icon: Icons.video_collection_rounded);
    }
    if (p.contains('VIMEO') || lower.contains('vimeo.com')) {
      return (label: 'Vimeo', color: const Color(0xFF0EA5E9), icon: Icons.videocam_rounded);
    }
    return (label: (meta['siteName'] ?? 'Video chia sẻ').toString(), color: const Color(0xFF4F46E5), icon: Icons.link_rounded);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final url = (meta['url'] ?? content).toString().trim();
    final title = (meta['title'] ?? '').toString().trim();
    final author = (meta['authorName'] ?? '').toString().trim();
    final caption = (meta['caption'] ?? '').toString().trim();
    final thumb = (meta['imageUrl'] ?? '').toString().trim();
    final platform = (meta['platform'] ?? meta['provider'] ?? '').toString();
    final badge = _platformBadge(platform, url);

    final cardBg = isDark ? AppDarkColors.surfaceElevated : Colors.white;
    final borderCol = isDark ? AppDarkColors.border : AppColors.border;
    final textPri = AppTheme.textPrimary(context);
    final textSec = AppTheme.textSecondary(context);

    return Container(
      key: Key('msg_ext_video_$msgId'),
      constraints: const BoxConstraints(maxWidth: 268),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderCol),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Thumbnail + Play overlay + Platform pill
          InkWell(
            onTap: () => _openExternalUrl(url),
            child: Stack(
              alignment: Alignment.center,
              children: [
                AspectRatio(
                  aspectRatio: 16 / 9,
                  child: thumb.isNotEmpty
                      ? Image.network(
                          thumb,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => _FallbackThumb(color: badge.color, icon: badge.icon),
                        )
                      : _FallbackThumb(color: badge.color, icon: badge.icon),
                ),
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.62),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                  child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 30),
                ),
                Positioned(
                  left: 10,
                  top: 10,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
                    decoration: BoxDecoration(
                      color: badge.color.withValues(alpha: 0.92),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(badge.icon, color: Colors.white, size: 12),
                        const SizedBox(width: 4),
                        Text(
                          badge.label,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (caption.isNotEmpty) ...[
                  Text(
                    caption,
                    style: TextStyle(
                      color: textPri,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                ],
                Text(
                  title.isNotEmpty ? title : url,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: textPri,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    height: 1.3,
                  ),
                ),
                if (author.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    author,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: textSec, fontSize: 11.5),
                  ),
                ],
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => _openExternalUrl(url),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: badge.color,
                      side: BorderSide(color: badge.color.withValues(alpha: 0.5)),
                      padding: const EdgeInsets.symmetric(vertical: 6),
                    ),
                    icon: const Icon(Icons.open_in_new_rounded, size: 15),
                    label: Text(
                      'Xem trên ${badge.label}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openExternalUrl(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri != null && await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }
}

class _FallbackThumb extends StatelessWidget {
  const _FallbackThumb({required this.color, required this.icon});

  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [color.withValues(alpha: 0.85), const Color(0xFF0F172A)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      alignment: Alignment.center,
      child: Icon(icon, color: Colors.white24, size: 52),
    );
  }
}

/// Nhóm 50: Bong bóng Video tải lên trực tiếp trong chat (tái sử dụng `SocialVideoPlayer`).
class InlineChatVideoBubble extends StatelessWidget {
  const InlineChatVideoBubble({
    super.key,
    required this.msgId,
    required this.videoUrl,
    required this.caption,
    required this.durationSec,
    required this.isMine,
  });

  final String msgId;
  final String videoUrl;
  final String caption;
  final int durationSec;
  final bool isMine;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bubbleBg = isMine
        ? AppColors.primary
        : (isDark ? AppDarkColors.surfaceElevated : Colors.white);
    final textColor = isMine ? Colors.white : AppTheme.textPrimary(context);
    final resolved = AppConstants.resolveMediaUrl(videoUrl);

    return Container(
      key: Key('msg_video_$msgId'),
      constraints: const BoxConstraints(maxWidth: 262),
      decoration: BoxDecoration(
        color: bubbleBg,
        borderRadius: BorderRadius.circular(18),
        border: isMine ? null : Border.all(color: isDark ? AppDarkColors.border : AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SocialVideoPlayer(
            videoUrl: resolved,
            durationSec: durationSec,
          ),
          if (caption.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(10),
              child: Text(
                caption,
                style: TextStyle(color: textColor, fontSize: 13, fontWeight: FontWeight.w500),
              ),
            ),
        ],
      ),
    );
  }
}

/// Thanh xem trước gọn khi người dùng dán link TikTok / YouTube / Facebook / Instagram vào ô chat.
class LinkPreviewDraftBar extends StatelessWidget {
  const LinkPreviewDraftBar({
    super.key,
    required this.preview,
    required this.loading,
    required this.onDismiss,
  });

  final Map<String, dynamic>? preview;
  final bool loading;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? AppDarkColors.surfaceElevated : const Color(0xFFF1F5F9);
    final borderCol = isDark ? AppDarkColors.border : AppColors.border;
    final textPri = AppTheme.textPrimary(context);
    final textSec = AppTheme.textSecondary(context);

    return Container(
      key: const Key('link_preview_draft_bar'),
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderCol),
      ),
      child: Row(
        children: [
          Icon(
            Icons.smart_display_rounded,
            color: AppColors.primary,
            size: 22,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: loading
                ? Text(
                    'Đang tải xem trước video/liên kết...',
                    style: TextStyle(color: textSec, fontSize: 12),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        (preview?['siteName'] ?? preview?['platform'] ?? 'Video chia sẻ').toString(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.primary,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        (preview?['title'] ?? preview?['url'] ?? '').toString(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: textPri,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            onPressed: onDismiss,
            icon: Icon(Icons.close_rounded, size: 17, color: textSec),
          ),
        ],
      ),
    );
  }
}
