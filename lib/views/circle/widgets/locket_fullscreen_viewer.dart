import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../core/app_theme.dart';
import '../../../core/constants.dart';
import '../../../core/providers/app_provider.dart';
import '../../../core/widgets/top_toast.dart';
import '../../../models/safe_moment.dart';
import '../../../services/friend_service.dart';
import '../../../services/safe_call_service.dart';

/// Màn hình xem Khoảnh khắc Toàn Màn Hình — Vuốt dọc (Vertical Snap Pager)
/// Giống trải nghiệm Locket + tem xác thực an toàn SafeSolo + Gọi / Nhắn riêng tác giả ngay trên Story.
class LocketFullscreenViewer extends StatefulWidget {
  const LocketFullscreenViewer({
    super.key,
    required this.moments,
    required this.initialIndex,
    required this.onReact,
    required this.onReply,
    required this.onDelete,
    this.onOpenDirectChat,
  });

  final List<SafeMoment> moments;
  final int initialIndex;
  final Future<void> Function(SafeMoment moment, String emoji) onReact;
  final Future<void> Function(SafeMoment moment, String message) onReply;
  final Future<void> Function(SafeMoment moment) onDelete;
  final void Function(SafeMoment moment)? onOpenDirectChat;

  static Future<void> open(
    BuildContext context, {
    required List<SafeMoment> moments,
    required int initialIndex,
    required Future<void> Function(SafeMoment moment, String emoji) onReact,
    required Future<void> Function(SafeMoment moment, String message) onReply,
    required Future<void> Function(SafeMoment moment) onDelete,
    void Function(SafeMoment moment)? onOpenDirectChat,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => LocketFullscreenViewer(
          moments: moments,
          initialIndex: initialIndex,
          onReact: onReact,
          onReply: onReply,
          onDelete: onDelete,
          onOpenDirectChat: onOpenDirectChat,
        ),
      ),
    );
  }

  @override
  State<LocketFullscreenViewer> createState() => _LocketFullscreenViewerState();
}

class _LocketFullscreenViewerState extends State<LocketFullscreenViewer> {
  static const List<String> _emojis = ['❤️', '🔥', '🥺', '👏', '😂'];

  late final PageController _pageController;
  late List<SafeMoment> _items;
  int _currentIndex = 0;
  final TextEditingController _replyCtrl = TextEditingController();
  final List<_FloatingEmojiBurst> _bursts = [];
  int _burstSeq = 0;

  @override
  void initState() {
    super.initState();
    _items = List<SafeMoment>.from(widget.moments);
    _currentIndex = widget.initialIndex.clamp(0, math.max(0, _items.length - 1));
    _pageController = PageController(initialPage: _currentIndex);
  }

  @override
  void dispose() {
    _pageController.dispose();
    _replyCtrl.dispose();
    super.dispose();
  }

  String _formatRelativeTime(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'Vừa xong';
    if (diff.inMinutes < 60) return '${diff.inMinutes} phút trước';
    if (diff.inHours < 24) return '${diff.inHours} giờ trước';
    return '${diff.inDays} ngày trước';
  }

  void _spawnEmojiBurst(String emoji) {
    final rng = math.Random();
    final newItems = List.generate(4, (i) {
      return _FloatingEmojiBurst(
        id: ++_burstSeq,
        emoji: emoji,
        leftFraction: 0.22 + rng.nextDouble() * 0.56,
        delayMs: i * 90,
      );
    });
    setState(() => _bursts.addAll(newItems));
    Timer(const Duration(milliseconds: 1200), () {
      if (!mounted) return;
      final ids = newItems.map((e) => e.id).toSet();
      setState(() => _bursts.removeWhere((b) => ids.contains(b.id)));
    });
  }

  Future<void> _handleReact(SafeMoment moment, String emoji) async {
    HapticFeedback.lightImpact();
    _spawnEmojiBurst(emoji);
    await widget.onReact(moment, emoji);
    if (!mounted) return;
    final user = context.read<AppProvider>().user;
    setState(() {
      final idx = _items.indexWhere((m) => m.id == moment.id);
      if (idx >= 0) {
        final updatedReactions = [
          ..._items[idx].reactions,
          SafeMomentReaction(
            userId: user?.id ?? 'me',
            userName: user?.name ?? 'Bạn',
            emoji: emoji,
            createdAt: DateTime.now(),
          ),
        ];
        _items[idx] = _items[idx].copyWith(reactions: updatedReactions);
      }
    });
  }

  Future<void> _handleReply(SafeMoment moment) async {
    final text = _replyCtrl.text.trim();
    if (text.isEmpty) return;
    _replyCtrl.clear();
    HapticFeedback.selectionClick();
    await widget.onReply(moment, text);
    if (!mounted) return;
    final user = context.read<AppProvider>().user;
    setState(() {
      final idx = _items.indexWhere((m) => m.id == moment.id);
      if (idx >= 0) {
        final updatedReplies = [
          ..._items[idx].replies,
          SafeMomentReply(
            id: 'local-${DateTime.now().millisecondsSinceEpoch}',
            userId: user?.id ?? 'me',
            userName: user?.name ?? 'Bạn',
            message: text,
            createdAt: DateTime.now(),
          ),
        ];
        _items[idx] = _items[idx].copyWith(replies: updatedReplies);
      }
    });
    TopToast.show(
      context,
      message: 'Đã gửi trả lời vào Tin nhắn với ${moment.authorName}!',
      icon: Icons.send_rounded,
    );
  }

  void _callAuthor(SafeMoment moment, SafeCallType type) {
    final me = context.read<AppProvider>().user;
    if (me == null || moment.userId.isEmpty || moment.userId == me.id) return;
    if (FriendService.instance.hasLoadedFriends && !FriendService.instance.isAcceptedFriend(moment.userId)) {
      TopToast.show(
        context,
        message: 'Bạn cần kết bạn với ${moment.authorName} trước khi nghe gọi.',
        icon: Icons.person_add_alt_1_rounded,
      );
      return;
    }
    SafeCallService.instance.startOutgoingCall(
      callerId: me.id,
      callerName: me.name,
      callerPhone: me.phoneNumber,
      calleeId: moment.userId,
      calleeName: moment.authorName,
      type: type,
      context: context,
    );
  }

  Widget _buildSafetyStamp(SafeMoment moment) {
    final snap = moment.safetySnapshot;
    final parts = <String>[];
    if (moment.isSafeArrival) {
      parts.add('🏠 Đã về nhà');
    } else if (moment.isNeedCheckIn) {
      parts.add('💛 Cần để ý');
    }
    if (snap.verifiedLiveCamera) parts.add('✓ Camera thật');
    if (snap.batteryLevel != null) parts.add('🔋 ${snap.batteryLevel}%');
    if (snap.heartRateBpm != null && snap.heartRateBpm! > 0) parts.add('❤️ ${snap.heartRateBpm}');
    if (parts.isEmpty) return const SizedBox.shrink();

    final bgColor = moment.isNeedCheckIn
        ? const Color(0xFFD97706).withValues(alpha: 0.88)
        : moment.isSafeArrival
            ? const Color(0xFF059669).withValues(alpha: 0.88)
            : Colors.black.withValues(alpha: 0.62);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white24),
      ),
      child: Text(
        parts.join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentUserId = context.read<AppProvider>().user?.id ?? '';
    final activeMoment = _items.isNotEmpty
        ? _items[_currentIndex.clamp(0, _items.length - 1)]
        : null;
    final canCallActive = activeMoment != null &&
        activeMoment.userId.isNotEmpty &&
        activeMoment.userId != 'anonymous' &&
        activeMoment.userId != currentUserId;

    return Scaffold(
      backgroundColor: const Color(0xFF070B14),
      body: SafeArea(
        child: _items.isEmpty
            ? Center(
                child: TextButton.icon(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                  label: const Text('Quay lại Khoảnh khắc', style: TextStyle(color: Colors.white)),
                ),
              )
            : Stack(
                children: [
                  PageView.builder(
                    controller: _pageController,
                    scrollDirection: Axis.vertical,
                    itemCount: _items.length,
                    onPageChanged: (i) => setState(() => _currentIndex = i),
                    itemBuilder: (context, index) {
                      final moment = _items[index];
                      final url = moment.photoUrl != null
                          ? AppConstants.resolveMediaUrl(moment.photoUrl!)
                          : null;
                      final isOwner = currentUserId.isNotEmpty && moment.userId == currentUserId;

                      return Padding(
                        padding: const EdgeInsets.fromLTRB(18, 56, 18, 16),
                        child: Column(
                          children: [
                            // Large Locket 1:1 rounded photo frame
                            Expanded(
                              child: Center(
                                child: AspectRatio(
                                  aspectRatio: 1.0,
                                  child: Container(
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(38),
                                      border: Border.all(
                                        color: moment.isNeedCheckIn
                                            ? const Color(0xFFF59E0B)
                                            : moment.isSafeArrival
                                                ? const Color(0xFF10B981)
                                                : Colors.white12,
                                        width: moment.isNeedCheckIn || moment.isSafeArrival ? 2.5 : 1,
                                      ),
                                    ),
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(36),
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          if (url != null)
                                            Image.network(
                                              url,
                                              fit: BoxFit.cover,
                                              errorBuilder: (_, __, ___) => Container(
                                                color: const Color(0xFF1E293B),
                                                child: const Icon(Icons.photo_rounded, color: Colors.white38, size: 64),
                                              ),
                                            )
                                          else
                                            Container(
                                              decoration: const BoxDecoration(
                                                gradient: LinearGradient(
                                                  colors: [Color(0xFF1E293B), Color(0xFF0F172A)],
                                                  begin: Alignment.topLeft,
                                                  end: Alignment.bottomRight,
                                                ),
                                              ),
                                              child: const Icon(Icons.photo_camera_front_rounded, color: Colors.white24, size: 72),
                                            ),
                                          // Top Safety Telemetry Stamp + location tag
                                          Positioned(
                                            top: 14,
                                            left: 14,
                                            right: 14,
                                            child: Wrap(
                                              spacing: 6,
                                              runSpacing: 6,
                                              children: [
                                                _buildSafetyStamp(moment),
                                                if (moment.locationTag.isNotEmpty)
                                                  Container(
                                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                                    decoration: BoxDecoration(
                                                      color: Colors.black.withValues(alpha: 0.58),
                                                      borderRadius: BorderRadius.circular(999),
                                                      border: Border.all(color: Colors.white24),
                                                    ),
                                                    child: Text(
                                                      moment.locationTag,
                                                      style: const TextStyle(
                                                        color: Colors.white,
                                                        fontSize: 11.5,
                                                        fontWeight: FontWeight.w700,
                                                      ),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                          // Frosted Caption Pill at bottom of square photo
                                          Positioned(
                                            left: 14,
                                            right: 14,
                                            bottom: 14,
                                            child: Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                              decoration: BoxDecoration(
                                                color: Colors.black.withValues(alpha: 0.62),
                                                borderRadius: BorderRadius.circular(20),
                                                border: Border.all(color: Colors.white12),
                                              ),
                                              child: Text(
                                                moment.caption,
                                                textAlign: TextAlign.center,
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.w600,
                                                  height: 1.3,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 14),
                            // Author + Time + Direct Message button
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                CircleAvatar(
                                  radius: 14,
                                  backgroundColor: AppColors.primary,
                                  child: Text(
                                    moment.authorName.trim().isNotEmpty
                                        ? moment.authorName.trim().substring(0, 1).toUpperCase()
                                        : 'S',
                                    style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    moment.authorName,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  _formatRelativeTime(moment.createdAt),
                                  style: const TextStyle(color: Colors.white54, fontSize: 12),
                                ),
                                if (isOwner) ...[
                                  const SizedBox(width: 6),
                                  IconButton(
                                    icon: const Icon(Icons.delete_outline_rounded, color: Colors.white54, size: 18),
                                    onPressed: () async {
                                      await widget.onDelete(moment);
                                      if (!mounted) return;
                                      setState(() {
                                        _items.removeWhere((m) => m.id == moment.id);
                                      });
                                    },
                                  ),
                                ] else if (widget.onOpenDirectChat != null) ...[
                                  const SizedBox(width: 8),
                                  TextButton.icon(
                                    onPressed: () {
                                      Navigator.pop(context);
                                      widget.onOpenDirectChat?.call(moment);
                                    },
                                    style: TextButton.styleFrom(
                                      backgroundColor: Colors.white.withValues(alpha: 0.12),
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                      minimumSize: Size.zero,
                                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                                    ),
                                    icon: const Icon(Icons.chat_bubble_outline_rounded, size: 13),
                                    label: const Text('Nhắn riêng', style: TextStyle(fontSize: 11)),
                                  ),
                                ],
                              ],
                            ),
                            // Recent replies strip
                            if (moment.replies.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.07),
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Text(
                                  '💬 ${moment.replies.last.userName}: ${moment.replies.last.message}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                                ),
                              ),
                            ],
                            const SizedBox(height: 12),
                            // Emoji reactions bar
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: _emojis.map((emoji) {
                                final count = moment.reactions.where((r) => r.emoji == emoji).length;
                                return InkWell(
                                  borderRadius: BorderRadius.circular(999),
                                  onTap: () => _handleReact(moment, emoji),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                                    decoration: BoxDecoration(
                                      color: Colors.white.withValues(alpha: 0.1),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      count > 0 ? '$emoji $count' : emoji,
                                      style: const TextStyle(fontSize: 16, color: Colors.white),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                            const SizedBox(height: 10),
                            // Reply composer -> sends directly into 1-1 Messenger thread!
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _replyCtrl,
                                    style: const TextStyle(color: Colors.white, fontSize: 13.5),
                                    decoration: InputDecoration(
                                      hintText: 'Trả lời Khoảnh khắc của ${moment.authorName}...',
                                      hintStyle: const TextStyle(color: Colors.white38, fontSize: 13),
                                      filled: true,
                                      fillColor: const Color(0xFF1E293B),
                                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(24),
                                        borderSide: BorderSide.none,
                                      ),
                                    ),
                                    onSubmitted: (_) => _handleReply(moment),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                CircleAvatar(
                                  backgroundColor: AppColors.primary,
                                  child: IconButton(
                                    icon: const Icon(Icons.send_rounded, color: Colors.white, size: 18),
                                    onPressed: () => _handleReply(moment),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  // Top Bar (close + counter + direct Call/Video buttons)
                  Positioned(
                    top: 8,
                    left: 12,
                    right: 12,
                    child: Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.keyboard_arrow_down_rounded, color: Colors.white, size: 30),
                          onPressed: () => Navigator.pop(context),
                        ),
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            'Khoảnh khắc ${_currentIndex + 1}/${_items.length}',
                            style: const TextStyle(color: Colors.white70, fontSize: 11.5, fontWeight: FontWeight.w600),
                          ),
                        ),
                        const Spacer(),
                        if (canCallActive) ...[
                          IconButton(
                            tooltip: 'Gọi thoại hỏi thăm',
                            icon: const Icon(Icons.call_rounded, color: Color(0xFF34D399), size: 22),
                            onPressed: () => _callAuthor(activeMoment, SafeCallType.voice),
                          ),
                          IconButton(
                            tooltip: 'Gọi Video',
                            icon: const Icon(Icons.videocam_rounded, color: Color(0xFF60A5FA), size: 22),
                            onPressed: () => _callAuthor(activeMoment, SafeCallType.video),
                          ),
                        ] else
                          const SizedBox(width: 44),
                      ],
                    ),
                  ),
                  // Floating Emoji Burst Animation Overlay
                  for (final burst in _bursts)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: _AnimatedFloatingEmoji(
                          key: ValueKey(burst.id),
                          emoji: burst.emoji,
                          leftFraction: burst.leftFraction,
                          delayMs: burst.delayMs,
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

class _FloatingEmojiBurst {
  final int id;
  final String emoji;
  final double leftFraction;
  final int delayMs;

  const _FloatingEmojiBurst({
    required this.id,
    required this.emoji,
    required this.leftFraction,
    required this.delayMs,
  });
}

class _AnimatedFloatingEmoji extends StatefulWidget {
  const _AnimatedFloatingEmoji({
    super.key,
    required this.emoji,
    required this.leftFraction,
    required this.delayMs,
  });

  final String emoji;
  final double leftFraction;
  final int delayMs;

  @override
  State<_AnimatedFloatingEmoji> createState() => _AnimatedFloatingEmojiState();
}

class _AnimatedFloatingEmojiState extends State<_AnimatedFloatingEmoji>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 950),
  );

  @override
  void initState() {
    super.initState();
    Future<void>.delayed(Duration(milliseconds: widget.delayMs), () {
      if (mounted) _ctrl.forward();
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return AnimatedBuilder(
          animation: _ctrl,
          builder: (_, __) {
            final t = Curves.easeOut.transform(_ctrl.value);
            final y = constraints.maxHeight * (0.72 - (t * 0.42));
            final opacity = t < 0.7 ? 1.0 : (1.0 - (t - 0.7) / 0.3).clamp(0.0, 1.0);
            return Stack(
              children: [
                Positioned(
                  left: constraints.maxWidth * widget.leftFraction,
                  top: y,
                  child: Opacity(
                    opacity: opacity,
                    child: Transform.scale(
                      scale: 0.8 + (t * 0.65),
                      child: Text(widget.emoji, style: const TextStyle(fontSize: 32)),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
