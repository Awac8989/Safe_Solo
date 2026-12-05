import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/app_theme.dart';
import '../../../core/providers/app_provider.dart';
import '../../../core/widgets/top_toast.dart';
import '../../../models/social_post_model.dart';
import '../../../services/chat_service.dart';
import '../../../services/social_feed_service.dart';

class SocialCommentsSheet extends StatefulWidget {
  const SocialCommentsSheet({
    super.key,
    required this.post,
    required this.onPostUpdated,
  });

  final SocialPostModel post;
  final ValueChanged<SocialPostModel> onPostUpdated;

  static Future<void> show(
    BuildContext context, {
    required SocialPostModel post,
    required ValueChanged<SocialPostModel> onPostUpdated,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SocialCommentsSheet(
        post: post,
        onPostUpdated: onPostUpdated,
      ),
    );
  }

  @override
  State<SocialCommentsSheet> createState() => _SocialCommentsSheetState();
}

class _SocialCommentsSheetState extends State<SocialCommentsSheet> {
  final TextEditingController _ctrl = TextEditingController();
  late SocialPostModel _post;
  bool _isSending = false;

  @override
  void initState() {
    super.initState();
    _post = widget.post;
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _submitComment() async {
    final text = _ctrl.text.trim();
    if (text.isEmpty || _isSending) return;

    setState(() => _isSending = true);
    try {
      final appProvider = context.read<AppProvider>();
      if (_post.isLocalLegacy) {
        await appProvider.replyToCirclePost(_post.id, text);
        final nextComments = [
          ..._post.comments,
          SocialCommentModel(
            id: 'local-${DateTime.now().microsecondsSinceEpoch}',
            userId: appProvider.user?.id ?? 'me',
            userName: appProvider.user?.name ?? 'Bạn',
            content: text,
            createdAt: DateTime.now(),
          ),
        ];
        final updated = _post.copyWith(
          comments: nextComments,
          commentsCount: nextComments.length,
        );
        if (!mounted) return;
        setState(() {
          _post = updated;
          _isSending = false;
        });
        _ctrl.clear();
        widget.onPostUpdated(updated);
        return;
      }

      final updated = await SocialFeedService.instance.addComment(
        _post.id,
        text,
        token: appProvider.authToken,
        userId: appProvider.user?.id,
      );
      if (!mounted) return;
      setState(() {
        _post = updated;
        _isSending = false;
      });
      _ctrl.clear();
      widget.onPostUpdated(updated);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSending = false);
      TopToast.show(
        context,
        message: 'Không thể gửi bình luận: $e',
        icon: Icons.error_outline_rounded,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? AppDarkColors.surface : AppColors.surface;
    final textPrimary = isDark ? AppDarkColors.textPrimary : AppColors.textPrimary;
    final textSecondary = isDark ? AppDarkColors.textSecondary : AppColors.textSecondary;
    final cardSoft = isDark ? AppDarkColors.cardSoft : const Color(0xFFF3F6F4);

    return Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.only(
        left: 18,
        right: 18,
        top: 12,
        bottom: MediaQuery.of(context).viewInsets.bottom + 18,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 44,
              height: 4,
              decoration: BoxDecoration(
                color: isDark ? AppDarkColors.border : AppColors.border,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'Bình luận (${_post.commentsCount})',
            style: AppTextStyles.h3.copyWith(color: textPrimary, fontSize: 18),
          ),
          const SizedBox(height: 10),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 280),
            child: _post.comments.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Text(
                      'Chưa có bình luận nào. Hãy là người đầu tiên nhắn gửi lời hay!',
                      style: AppTextStyles.body.copyWith(color: textSecondary),
                    ),
                  )
                : ListView.separated(
                    shrinkWrap: true,
                    itemCount: _post.comments.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final c = _post.comments[idx];
                      return Container(
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(
                          color: cardSoft,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              c.userName,
                              style: AppTextStyles.bodyStrong.copyWith(
                                color: textPrimary,
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              c.content,
                              style: AppTextStyles.body.copyWith(
                                color: textPrimary,
                                fontSize: 13.5,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _ctrl,
                  minLines: 1,
                  maxLines: 3,
                  style: TextStyle(color: textPrimary),
                  decoration: const InputDecoration(
                    hintText: 'Viết bình luận động viên hoặc góp ý...',
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: _isSending ? null : _submitComment,
                icon: _isSending
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.send_rounded, size: 19),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Bottom sheet chia sẻ nhanh bài viết SafeFeed vào phòng chat SafeSolo với bạn bè đã kết bạn.
class SocialShareToChatSheet extends StatefulWidget {
  const SocialShareToChatSheet({super.key, required this.post});
  final SocialPostModel post;

  static Future<void> show(BuildContext context, {required SocialPostModel post}) {
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => SocialShareToChatSheet(post: post),
    );
  }

  @override
  State<SocialShareToChatSheet> createState() => _SocialShareToChatSheetState();
}

class _SocialShareToChatSheetState extends State<SocialShareToChatSheet> {
  List<Map<String, dynamic>> _contacts = [];
  bool _loading = true;
  String? _sendingToId;

  @override
  void initState() {
    super.initState();
    _loadContacts();
  }

  Future<void> _loadContacts() async {
    final appProvider = context.read<AppProvider>();
    try {
      final list = await ChatService.instance.getContacts(
        token: appProvider.authToken,
        userId: appProvider.user?.id,
      );
      if (mounted) {
        setState(() {
          _contacts = list;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _sendToFriend(Map<String, dynamic> contact) async {
    final peerId = (contact['id'] ?? '').toString();
    final peerName = (contact['fullName'] ?? 'Bạn bè').toString();
    if (peerId.isEmpty || _sendingToId != null) return;
    setState(() => _sendingToId = peerId);

    final appProvider = context.read<AppProvider>();
    try {
      final room = await ChatService.instance.getOrCreateDirectRoom(
        token: appProvider.authToken,
        userId: appProvider.user?.id,
        targetUserId: peerId,
      );
      final roomId = (room['id'] ?? room['_id'] ?? '').toString();
      final post = widget.post;
      final summaryTitle = post.recipe?.dishName.isNotEmpty == true
          ? '🍳 ${post.recipe!.dishName}'
          : post.music?.title.isNotEmpty == true
              ? '🎵 ${post.music!.title}'
              : post.news?.headline.isNotEmpty == true
                  ? '📰 ${post.news!.headline}'
                  : (post.title.isNotEmpty ? post.title : post.content);
      await ChatService.instance.sendMessage(
        roomId: roomId,
        messageType: 'SOCIAL_SHARE',
        content: summaryTitle.trim().isNotEmpty ? summaryTitle.trim() : 'Bài viết từ SafeFeed',
        metadata: {
          'postId': post.id,
          'category': post.category.apiValue,
          'authorName': post.authorName,
          if (post.news?.url.isNotEmpty == true) 'url': post.news!.url,
          if (post.music?.sourceUrl.isNotEmpty == true) 'url': post.music!.sourceUrl,
        },
        token: appProvider.authToken,
        userId: appProvider.user?.id,
      );
      if (!mounted) return;
      Navigator.pop(context);
      TopToast.show(
        context,
        message: 'Đã chia sẻ bài viết cho $peerName!',
        icon: Icons.send_rounded,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _sendingToId = null);
      TopToast.show(
        context,
        message: 'Không thể gửi chia sẻ: $e',
        icon: Icons.error_outline_rounded,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? AppDarkColors.surface : AppColors.surface;
    final textPrimary = isDark ? AppDarkColors.textPrimary : AppColors.textPrimary;
    final textSecondary = isDark ? AppDarkColors.textSecondary : AppColors.textSecondary;

    return Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 44,
              height: 4,
              decoration: BoxDecoration(
                color: isDark ? AppDarkColors.border : AppColors.border,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'Chia sẻ vào Tin nhắn SafeSolo',
            style: AppTextStyles.h3.copyWith(color: textPrimary, fontSize: 18),
          ),
          const SizedBox(height: 10),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_contacts.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                'Hãy kết bạn 2 chiều trong mục Bạn bè để chia sẻ bài viết qua Tin nhắn.',
                style: AppTextStyles.body.copyWith(color: textSecondary),
              ),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 260),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: _contacts.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, idx) {
                  final c = _contacts[idx];
                  final id = (c['id'] ?? '').toString();
                  final name = (c['fullName'] ?? 'Bạn bè').toString();
                  final busy = _sendingToId == id;
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      backgroundColor: AppColors.primarySoft,
                      child: Text(
                        name.isNotEmpty ? name[0].toUpperCase() : 'B',
                        style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w800),
                      ),
                    ),
                    title: Text(name, style: TextStyle(color: textPrimary, fontWeight: FontWeight.w700)),
                    subtitle: Text(
                      (c['roleLabel'] ?? 'Bạn bè').toString(),
                      style: TextStyle(color: textSecondary, fontSize: 12),
                    ),
                    trailing: ElevatedButton(
                      onPressed: busy ? null : () => _sendToFriend(c),
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                        minimumSize: const Size(0, 34),
                      ),
                      child: busy
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Text('Gửi'),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}
