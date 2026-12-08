import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/app_strings.dart';
import '../../../core/app_theme.dart';
import '../../../core/providers/app_provider.dart';
import '../../../core/widgets/app_shell.dart';
import '../../../core/widgets/top_toast.dart';
import '../../../models/social_post_model.dart';
import '../../../services/chat_service.dart';
import '../../../services/social_feed_service.dart';
import '../../../services/watch_sync_manager.dart';
import 'social_comments_sheet.dart';
import 'social_composer_sheet.dart';
import 'social_post_card.dart';

/// Mạng xã hội mini SafeFeed tích hợp trực tiếp trong tab Khoảnh khắc (`CirclePage`).
/// Hỗ trợ 6 định dạng: Trạng thái, Ảnh, Video ngắn, Chia sẻ Nhạc, Công thức nấu ăn, Tin tức.
class SocialFeedSection extends StatefulWidget {
  const SocialFeedSection({
    super.key,
    this.initialPosts,
  });

  final List<SocialPostModel>? initialPosts;

  @override
  State<SocialFeedSection> createState() => SocialFeedSectionState();
}

class SocialFeedSectionState extends State<SocialFeedSection> {
  CircleScope _scope = CircleScope.family;
  String _selectedCategory = 'ALL'; // ALL | MUSIC | VIDEO | RECIPE | NEWS | PHOTO | STATUS | SAVED
  bool _showSearch = false;
  final TextEditingController _searchCtrl = TextEditingController();
  Timer? _searchDebounce;

  List<SocialPostModel> _remotePosts = [];
  bool _isLoading = false;
  bool _isLoadingMore = false;
  bool _hasMore = false;
  String? _nextCursor;

  @override
  void initState() {
    super.initState();
    if (widget.initialPosts != null) {
      _remotePosts = List<SocialPostModel>.from(widget.initialPosts!);
    } else if (!WatchSyncManager.kIsTesting) {
      _loadFeed(reset: true);
      ChatService.instance.addSocialListener(_onSocialSocketEvent);
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    if (widget.initialPosts == null && !WatchSyncManager.kIsTesting) {
      ChatService.instance.removeSocialListener(_onSocialSocketEvent);
    }
    super.dispose();
  }

  void _onSocialSocketEvent(String eventName, Map<String, dynamic> payload) {
    if (!mounted) return;
    if (eventName == 'social:post_created' && payload['post'] is Map) {
      final post = SocialPostModel.fromJson(
        Map<String, dynamic>.from(payload['post'] as Map),
      );
      if (!_remotePosts.any((p) => p.id == post.id)) {
        setState(() => _remotePosts.insert(0, post));
      }
      return;
    }
    if (eventName == 'social:post_deleted') {
      final postId = (payload['postId'] ?? '').toString();
      if (postId.isNotEmpty) {
        setState(() => _remotePosts.removeWhere((p) => p.id == postId));
      }
      return;
    }
    if (eventName == 'social:post_reacted') {
      final postId = (payload['postId'] ?? '').toString();
      final idx = _remotePosts.indexWhere((p) => p.id == postId);
      if (idx != -1) {
        final rawCounts = payload['reactionCounts'] is Map
            ? Map<String, dynamic>.from(payload['reactionCounts'] as Map)
            : const <String, dynamic>{};
        final counts = <String, int>{
          for (final e in rawCounts.entries) e.key: (e.value as num?)?.toInt() ?? 0,
        };
        setState(() {
          _remotePosts[idx] = _remotePosts[idx].copyWith(
            reactionCounts: counts,
            reactionsCount: (payload['reactionsCount'] as num?)?.toInt() ??
                _remotePosts[idx].reactionsCount,
          );
        });
      }
      return;
    }
    if (eventName == 'social:comment_added') {
      final postId = (payload['postId'] ?? '').toString();
      final idx = _remotePosts.indexWhere((p) => p.id == postId);
      if (idx != -1 && payload['comment'] is Map) {
        final comment = SocialCommentModel.fromJson(
          Map<String, dynamic>.from(payload['comment'] as Map),
        );
        final existing = _remotePosts[idx].comments;
        if (!existing.any((c) => c.id == comment.id)) {
          setState(() {
            _remotePosts[idx] = _remotePosts[idx].copyWith(
              comments: [...existing, comment],
              commentsCount: (payload['commentsCount'] as num?)?.toInt() ??
                  (existing.length + 1),
            );
          });
        }
      }
      return;
    }
    if (eventName == 'social:post_poll_voted' && payload['poll'] is Map) {
      final postId = (payload['postId'] ?? '').toString();
      final idx = _remotePosts.indexWhere((p) => p.id == postId);
      if (idx != -1) {
        setState(() {
          _remotePosts[idx] = _remotePosts[idx].copyWith(
            poll: SocialPollAttachment.fromJson(
              Map<String, dynamic>.from(payload['poll'] as Map),
            ),
          );
        });
      }
      return;
    }
    if (eventName == 'social:post_rsvp_updated' && payload['domainEvent'] is Map) {
      final postId = (payload['postId'] ?? '').toString();
      final idx = _remotePosts.indexWhere((p) => p.id == postId);
      if (idx != -1) {
        setState(() {
          _remotePosts[idx] = _remotePosts[idx].copyWith(
            domainEvent: SocialDomainEventAttachment.fromJson(
              Map<String, dynamic>.from(payload['domainEvent'] as Map),
            ),
          );
        });
      }
    }
  }

  Future<void> _loadFeed({bool reset = false}) async {
    if (widget.initialPosts != null || WatchSyncManager.kIsTesting) return;
    final appProvider = context.read<AppProvider>();
    final token = appProvider.authToken;
    final uid = appProvider.user?.id;
    if ((token == null || token.isEmpty) && (uid == null || uid.isEmpty)) return;

    if (reset) {
      setState(() => _isLoading = true);
    } else {
      if (_isLoadingMore || !_hasMore) return;
      setState(() => _isLoadingMore = true);
    }

    try {
      final isSaved = _selectedCategory == 'SAVED';
      final page = await SocialFeedService.instance.fetchFeed(
        scope: _scope == CircleScope.community ? 'COMMUNITY' : 'FRIENDS',
        category: (!isSaved && _selectedCategory != 'ALL') ? _selectedCategory : null,
        bookmarkedOnly: isSaved,
        query: _searchCtrl.text.trim(),
        cursor: reset ? null : _nextCursor,
        limit: 15,
        token: token,
        userId: uid,
      );
      if (!mounted) return;
      setState(() {
        if (reset) {
          _remotePosts = page.items;
        } else {
          final existingIds = _remotePosts.map((e) => e.id).toSet();
          _remotePosts.addAll(page.items.where((p) => !existingIds.contains(p.id)));
        }
        _hasMore = page.hasMore;
        _nextCursor = page.nextCursor;
        _isLoading = false;
        _isLoadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _isLoadingMore = false;
      });
    }
  }

  Future<void> openComposerWithPrefill({
    required SocialPostCategory initialCategory,
    SocialActivityAttachment? activityCard,
    SocialCheckinStoryAttachment? checkinStory,
    String initialCaption = '',
  }) async {
    final created = await SocialComposerSheet.show(
      context,
      initialCategory: initialCategory,
      initialVisibility: _scope == CircleScope.community
          ? SocialVisibility.community
          : SocialVisibility.friends,
      initialActivityCard: activityCard,
      initialCheckinStory: checkinStory,
      initialCaption: initialCaption,
    );
    if (!mounted) return;
    if (created != null) {
      setState(() {
        _remotePosts.removeWhere((p) => p.id == created.id);
        _remotePosts.insert(0, created);
      });
      TopToast.show(
        context,
        message: 'Đã đăng ${created.category.emoji} ${created.category.labelVi} lên SafeFeed!',
        icon: Icons.check_circle_rounded,
      );
    }
  }

  Future<void> _openComposer(SocialPostCategory initialCategory) {
    return openComposerWithPrefill(initialCategory: initialCategory);
  }

  Future<void> _handleVotePoll(SocialPostModel post, String optionId) async {
    final poll = post.poll;
    if (poll == null) return;
    // Optimistic local update (works smoothly offline & in widget tests)
    final prevMyOpt = poll.myOptionId;
    final newOpts = poll.options.map((o) {
      int v = o.votes;
      if (prevMyOpt == o.id && v > 0) v -= 1;
      if (o.id == optionId) v += 1;
      return SocialPollOption(id: o.id, label: o.label, votes: v, percent: 0);
    }).toList();
    final total = newOpts.fold<int>(0, (s, o) => s + o.votes);
    final updatedLocal = post.copyWith(
      poll: SocialPollAttachment(
        question: poll.question,
        totalVotes: total,
        myOptionId: optionId,
        options: newOpts
            .map((o) => SocialPollOption(
                  id: o.id,
                  label: o.label,
                  votes: o.votes,
                  percent: total > 0 ? ((o.votes / total) * 100).round() : 0,
                ))
            .toList(),
      ),
    );
    _replacePost(updatedLocal);

    if (post.isLocalLegacy || post.id.startsWith('local_') || WatchSyncManager.kIsTesting) return;
    final appProvider = context.read<AppProvider>();
    try {
      final remote = await SocialFeedService.instance.votePoll(
        post.id,
        optionId,
        token: appProvider.authToken,
        userId: appProvider.user?.id,
      );
      if (mounted) _replacePost(remote);
    } catch (_) {}
  }

  Future<void> _handleToggleRsvp(SocialPostModel post, String status) async {
    final ev = post.domainEvent;
    if (ev == null) return;
    final prev = ev.myRsvpStatus;
    int going = ev.goingCount;
    int interested = ev.interestedCount;
    if (prev == 'GOING' && going > 0) going -= 1;
    if (prev == 'INTERESTED' && interested > 0) interested -= 1;
    final nextStatus = prev == status ? null : status;
    if (nextStatus == 'GOING') going += 1;
    if (nextStatus == 'INTERESTED') interested += 1;

    _replacePost(
      post.copyWith(
        domainEvent: ev.copyWith(
          goingCount: going,
          interestedCount: interested,
          myRsvpStatus: nextStatus,
          clearMyRsvp: nextStatus == null,
        ),
      ),
    );

    if (post.isLocalLegacy || post.id.startsWith('local_') || WatchSyncManager.kIsTesting) return;
    final appProvider = context.read<AppProvider>();
    try {
      final remote = await SocialFeedService.instance.toggleEventRsvp(
        post.id,
        nextStatus ?? 'NONE',
        token: appProvider.authToken,
        userId: appProvider.user?.id,
      );
      if (mounted) _replacePost(remote);
    } catch (_) {}
  }

  Future<void> _handleRepost(SocialPostModel post) async {
    final appProvider = context.read<AppProvider>();
    _replacePost(post.copyWith(repostCount: post.repostCount + 1));
    if (post.isLocalLegacy || post.id.startsWith('local_') || WatchSyncManager.kIsTesting) {
      if (mounted) {
        TopToast.show(context, message: '🔁 Đã đăng lại bài viết lên tường của bạn!', icon: Icons.repeat_rounded);
      }
      return;
    }
    try {
      final created = await SocialFeedService.instance.repostPost(
        post.id,
        visibility: _scope == CircleScope.community
            ? SocialVisibility.community
            : SocialVisibility.friends,
        token: appProvider.authToken,
        userId: appProvider.user?.id,
      );
      if (!mounted) return;
      setState(() {
        _remotePosts.removeWhere((p) => p.id == created.id);
        _remotePosts.insert(0, created);
      });
      TopToast.show(context, message: '🔁 Đã chia sẻ lại lên SafeFeed!', icon: Icons.repeat_rounded);
    } catch (_) {}
  }

  Future<void> _handleReact(SocialPostModel post, SocialReactionType type) async {
    final appProvider = context.read<AppProvider>();
    if (post.isLocalLegacy) {
      await appProvider.toggleCircleCheer(post.id);
      if (mounted) {
        TopToast.show(context, message: 'Đã gửi cái ôm động viên.', icon: Icons.favorite_rounded);
      }
      return;
    }

    try {
      final updated = await SocialFeedService.instance.toggleReaction(
        post.id,
        type,
        token: appProvider.authToken,
        userId: appProvider.user?.id,
      );
      if (!mounted) return;
      _replacePost(updated);
    } catch (_) {}
  }

  Future<void> _handleBookmark(SocialPostModel post) async {
    if (post.isLocalLegacy) return;
    final appProvider = context.read<AppProvider>();
    try {
      final updated = await SocialFeedService.instance.toggleBookmark(
        post.id,
        token: appProvider.authToken,
        userId: appProvider.user?.id,
      );
      if (!mounted) return;
      _replacePost(updated);
      TopToast.show(
        context,
        message: updated.isBookmarked ? 'Đã lưu vào mục Đã lưu 🔖' : 'Đã bỏ lưu bài viết',
        icon: updated.isBookmarked ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
      );
    } catch (_) {}
  }

  Future<void> _handleDelete(SocialPostModel post) async {
    if (post.isLocalLegacy) return;
    final appProvider = context.read<AppProvider>();
    try {
      await SocialFeedService.instance.deletePost(
        post.id,
        token: appProvider.authToken,
        userId: appProvider.user?.id,
      );
      if (!mounted) return;
      setState(() => _remotePosts.removeWhere((p) => p.id == post.id));
      TopToast.show(context, message: 'Đã xóa bài viết.');
    } catch (e) {
      if (mounted) {
        TopToast.show(context, message: 'Không thể xóa: $e', icon: Icons.error_outline_rounded);
      }
    }
  }

  Future<void> _handleReport(SocialPostModel post) async {
    if (post.isLocalLegacy) return;
    final appProvider = context.read<AppProvider>();
    try {
      await SocialFeedService.instance.reportPost(
        post.id,
        'Nội dung cần kiểm duyệt từ cộng đồng',
        token: appProvider.authToken,
        userId: appProvider.user?.id,
      );
      if (!mounted) return;
      TopToast.show(context, message: 'Đã gửi báo cáo. Cảm ơn bạn giữ SafeFeed lành mạnh!');
    } catch (_) {}
  }

  void _replacePost(SocialPostModel updated) {
    final idx = _remotePosts.indexWhere((p) => p.id == updated.id);
    if (idx != -1) {
      setState(() => _remotePosts[idx] = updated);
    }
  }

  List<SocialPostModel> _buildVisiblePosts(AppProvider appProvider) {
    final merged = <SocialPostModel>[..._remotePosts];

    // Preserve automated safety posts (NightShield, MorningCheckin, DailySafetyCapsule)
    if (_selectedCategory == 'ALL' || _selectedCategory == 'STATUS') {
      final legacy = appProvider
          .postsFor(_scope)
          .map(SocialPostModel.fromLegacyCirclePost)
          .toList();
      final existingIds = merged.map((p) => p.id).toSet();
      for (final lp in legacy) {
        if (!existingIds.contains(lp.id)) {
          merged.add(lp);
        }
      }
    }

    // Apply client-side filter when initialPosts or merged legacy posts are displayed
    final q = _searchCtrl.text.trim().toLowerCase();
    return merged.where((p) {
      if (_selectedCategory == 'SAVED' && !p.isBookmarked) return false;
      if (_selectedCategory != 'ALL' &&
          _selectedCategory != 'SAVED' &&
          p.category.apiValue != _selectedCategory) {
        return false;
      }
      if (q.isNotEmpty) {
        final hay = '${p.title} ${p.content} ${p.authorName} '
                '${p.recipe?.dishName ?? ''} ${p.music?.title ?? ''} ${p.news?.headline ?? ''} '
                '${p.tags.join(' ')}'
            .toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  @override
  Widget build(BuildContext context) {
    final appProvider = context.watch<AppProvider>();
    final strings = AppStrings.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textPrimary = isDark ? AppDarkColors.textPrimary : AppColors.textPrimary;
    final textSecondary = isDark ? AppDarkColors.textSecondary : AppColors.textSecondary;
    final cardSoft = isDark ? AppDarkColors.cardSoft : const Color(0xFFF4F7F5);
    final userName = appProvider.user?.name ?? strings.text('Bạn', 'You');
    final visiblePosts = _buildVisiblePosts(appProvider);

    const categoryFilters = [
      ('ALL', 'Tất cả', '🌐'),
      ('ACTIVITY', 'Hoạt động', '🏃'),
      ('CHECKIN_STORY', 'Điểm danh', '✅'),
      ('NEWS', 'Tin tức', '📰'),
      ('SAFETY_TIP', 'An toàn', '🛡️'),
      ('MUSIC', 'Nhạc', '🎵'),
      ('VIDEO', 'Video', '🎬'),
      ('RECIPE', 'Nấu ăn', '🍳'),
      ('PHOTO', 'Ảnh', '📷'),
      ('STATUS', 'Trạng thái', '✨'),
      ('SAVED', 'Đã lưu', '🔖'),
    ];

    return Column(
      key: const Key('social_feed_section'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Header + Search Toggle + Refresh
        Row(
          children: [
            Expanded(
              child: AppSectionLabel(
                strings.text('Mạng xã hội mini · SafeFeed', 'Mini Social · SafeFeed'),
              ),
            ),
            IconButton(
              tooltip: 'Tìm kiếm bài viết',
              visualDensity: VisualDensity.compact,
              onPressed: () {
                setState(() {
                  _showSearch = !_showSearch;
                  if (!_showSearch && _searchCtrl.text.isNotEmpty) {
                    _searchCtrl.clear();
                    _loadFeed(reset: true);
                  }
                });
              },
              icon: Icon(
                _showSearch ? Icons.search_off_rounded : Icons.search_rounded,
                color: textSecondary,
                size: 20,
              ),
            ),
            IconButton(
              tooltip: 'Làm mới bảng tin',
              visualDensity: VisualDensity.compact,
              onPressed: () => _loadFeed(reset: true),
              icon: Icon(Icons.refresh_rounded, color: textSecondary, size: 20),
            ),
          ],
        ),

        if (_showSearch) ...[
          const SizedBox(height: 6),
          TextField(
            controller: _searchCtrl,
            style: TextStyle(color: textPrimary),
            onChanged: (_) {
              _searchDebounce?.cancel();
              _searchDebounce = Timer(const Duration(milliseconds: 350), () {
                _loadFeed(reset: true);
              });
              setState(() {});
            },
            decoration: const InputDecoration(
              hintText: 'Tìm bài hát, món ăn, tin tức, hashtag...',
              prefixIcon: Icon(Icons.search_rounded, size: 19),
              isDense: true,
            ),
          ),
        ],

        const SizedBox(height: 10),
        AppSegmentedControl<CircleScope>(
          value: _scope,
          items: [
            AppSegmentItem(
              value: CircleScope.family,
              label: strings.text('Bạn bè & Gia đình', 'Friends & Family'),
              icon: Icons.groups_2_outlined,
            ),
            AppSegmentItem(
              value: CircleScope.community,
              label: strings.text('Cộng đồng', 'Community'),
              icon: Icons.public_rounded,
            ),
          ],
          onChanged: (value) {
            setState(() => _scope = value);
            _loadFeed(reset: true);
          },
        ),
        const SizedBox(height: 12),

        // Category Filter Pills
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          child: Row(
            children: categoryFilters.map((f) {
              final selected = _selectedCategory == f.$1;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  key: Key('feed_filter_${f.$1}'),
                  selected: selected,
                  onSelected: (_) {
                    setState(() => _selectedCategory = f.$1);
                    _loadFeed(reset: true);
                  },
                  showCheckmark: false,
                  label: Text(
                    '${f.$3} ${f.$2}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: selected ? Colors.white : textPrimary,
                    ),
                  ),
                  selectedColor: AppColors.primary,
                  backgroundColor: cardSoft,
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 14),

        // Upgraded Quick Composer Card with 4 1-tap Rich Content Shortcuts
        AppCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              InkWell(
                key: const Key('social_quick_composer_trigger'),
                borderRadius: BorderRadius.circular(14),
                onTap: () => _openComposer(SocialPostCategory.status),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: const BoxDecoration(
                        color: AppColors.primary,
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        userName.trim().isNotEmpty
                            ? userName.trim()[0].toUpperCase()
                            : 'U',
                        style: AppTextStyles.title.copyWith(color: Colors.white),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: cardSoft,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          strings.text(
                            'Chia sẻ nhạc, video, món ngon hay tin tức...',
                            'Share music, video, recipes or news...',
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.body.copyWith(
                            color: textSecondary,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  _composerShortcut(
                    key: const Key('shortcut_music'),
                    emoji: '🎵',
                    label: 'Nhạc',
                    color: const Color(0xFF7C3AED),
                    onTap: () => _openComposer(SocialPostCategory.music),
                    isDark: isDark,
                  ),
                  const SizedBox(width: 6),
                  _composerShortcut(
                    key: const Key('shortcut_video'),
                    emoji: '🎬',
                    label: 'Video',
                    color: const Color(0xFFEC4899),
                    onTap: () => _openComposer(SocialPostCategory.video),
                    isDark: isDark,
                  ),
                  const SizedBox(width: 6),
                  _composerShortcut(
                    key: const Key('shortcut_recipe'),
                    emoji: '🍳',
                    label: 'Nấu ăn',
                    color: const Color(0xFFEA580C),
                    onTap: () => _openComposer(SocialPostCategory.recipe),
                    isDark: isDark,
                  ),
                  const SizedBox(width: 6),
                  _composerShortcut(
                    key: const Key('shortcut_news'),
                    emoji: '📰',
                    label: 'Tin tức',
                    color: const Color(0xFF0284C7),
                    onTap: () => _openComposer(SocialPostCategory.news),
                    isDark: isDark,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  _composerShortcut(
                    key: const Key('shortcut_activity'),
                    emoji: '🏃',
                    label: 'Hoạt động',
                    color: const Color(0xFFF97316),
                    onTap: () => _openComposer(SocialPostCategory.activity),
                    isDark: isDark,
                  ),
                  const SizedBox(width: 6),
                  _composerShortcut(
                    key: const Key('shortcut_safety_tip'),
                    emoji: '🛡️',
                    label: 'Sự kiện / An toàn',
                    color: const Color(0xFFDC2626),
                    onTap: () => _openComposer(SocialPostCategory.safetyTip),
                    isDark: isDark,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        if (_isLoading && visiblePosts.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 28),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (visiblePosts.isEmpty)
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _selectedCategory == 'SAVED'
                      ? 'Chưa có bài viết nào được lưu 🔖'
                      : 'Chưa có bài viết nào trong mục này',
                  style: AppTextStyles.title.copyWith(color: textPrimary),
                ),
                const SizedBox(height: 6),
                Text(
                  'Hãy chia sẻ một bản nhạc hay, công thức nấu ăn nhanh hoặc tin tức hữu ích cho bạn bè cùng xem!',
                  style: AppTextStyles.body.copyWith(color: textSecondary),
                ),
              ],
            ),
          )
        else ...[
          for (final post in visiblePosts) ...[
            SocialPostCard(
              post: post,
              onReact: (r) => _handleReact(post, r),
              onOpenComments: () => SocialCommentsSheet.show(
                context,
                post: post,
                onPostUpdated: _replacePost,
              ),
              onToggleBookmark: () => _handleBookmark(post),
              onShareToChat: () => SocialShareToChatSheet.show(context, post: post),
              onVotePoll: post.poll != null ? (optId) => _handleVotePoll(post, optId) : null,
              onToggleRsvp: post.domainEvent != null ? (st) => _handleToggleRsvp(post, st) : null,
              onRepost: !post.isLocalLegacy ? () => _handleRepost(post) : null,
              onDelete: post.isMine ? () => _handleDelete(post) : null,
              onReport: !post.isMine ? () => _handleReport(post) : null,
            ),
            const SizedBox(height: 14),
          ],
          if (_hasMore)
            Center(
              child: OutlinedButton.icon(
                onPressed: _isLoadingMore ? null : () => _loadFeed(reset: false),
                icon: _isLoadingMore
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.expand_more_rounded, size: 18),
                label: Text(_isLoadingMore ? 'Đang tải...' : 'Xem thêm bài viết'),
              ),
            ),
        ],
      ],
    );
  }

  Widget _composerShortcut({
    required Key key,
    required String emoji,
    required String label,
    required Color color,
    required VoidCallback onTap,
    required bool isDark,
  }) {
    return Expanded(
      child: InkWell(
        key: key,
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          decoration: BoxDecoration(
            color: color.withValues(alpha: isDark ? 0.20 : 0.10),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(emoji, style: const TextStyle(fontSize: 13.5)),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: isDark ? color.withValues(alpha: 0.95) : color,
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
