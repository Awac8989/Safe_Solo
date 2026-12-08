import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/app_theme.dart';

/// Nhóm 50: 5 Chủ đề màu nền phòng chat đồng bộ Light & Dark Mode (contrast >= 4.5:1).
class ChatRoomThemePalette {
  const ChatRoomThemePalette({
    required this.id,
    required this.name,
    required this.emoji,
    required this.lightBgStart,
    required this.lightBgEnd,
    required this.darkBgStart,
    required this.darkBgEnd,
    required this.myBubbleLight,
    required this.myBubbleDark,
    required this.accentColor,
  });

  final String id;
  final String name;
  final String emoji;
  final Color lightBgStart;
  final Color lightBgEnd;
  final Color darkBgStart;
  final Color darkBgEnd;
  final Color myBubbleLight;
  final Color myBubbleDark;
  final Color accentColor;

  static const List<ChatRoomThemePalette> all = [
    ChatRoomThemePalette(
      id: 'safesolo_emerald',
      name: 'SafeSolo Xanh Ngọc',
      emoji: '💚',
      lightBgStart: Color(0xFFF3FBF7),
      lightBgEnd: Color(0xFFEBF7F1),
      darkBgStart: Color(0xFF0B141A),
      darkBgEnd: Color(0xFF0F1E22),
      myBubbleLight: Color(0xFF059669),
      myBubbleDark: Color(0xFF047857),
      accentColor: Color(0xFF059669),
    ),
    ChatRoomThemePalette(
      id: 'warm_sunset',
      name: 'Hoàng Hôn Ấm Áp',
      emoji: '🌅',
      lightBgStart: Color(0xFFFFF7ED),
      lightBgEnd: Color(0xFFFEE2E2),
      darkBgStart: Color(0xFF1C1216),
      darkBgEnd: Color(0xFF231618),
      myBubbleLight: Color(0xFFEA580C),
      myBubbleDark: Color(0xFFC2410C),
      accentColor: Color(0xFFEA580C),
    ),
    ChatRoomThemePalette(
      id: 'starry_night',
      name: 'Đêm Sao Dịu Mắt',
      emoji: '🌌',
      lightBgStart: Color(0xFFEEF2FF),
      lightBgEnd: Color(0xFFE0E7FF),
      darkBgStart: Color(0xFF0B1026),
      darkBgEnd: Color(0xFF131B3A),
      myBubbleLight: Color(0xFF4F46E5),
      myBubbleDark: Color(0xFF4338CA),
      accentColor: Color(0xFF4F46E5),
    ),
    ChatRoomThemePalette(
      id: 'pine_forest',
      name: 'Rừng Thông An Yên',
      emoji: '🌲',
      lightBgStart: Color(0xFFECFDF5),
      lightBgEnd: Color(0xFFD1FAE5),
      darkBgStart: Color(0xFF081A14),
      darkBgEnd: Color(0xFF0D261D),
      myBubbleLight: Color(0xFF0F766E),
      myBubbleDark: Color(0xFF115E59),
      accentColor: Color(0xFF0F766E),
    ),
    ChatRoomThemePalette(
      id: 'family_hearth',
      name: 'Gia Đình Sum Vầy',
      emoji: '🏡',
      lightBgStart: Color(0xFFFEFCE8),
      lightBgEnd: Color(0xFFFFEDD5),
      darkBgStart: Color(0xFF1A160E),
      darkBgEnd: Color(0xFF241D12),
      myBubbleLight: Color(0xFFB45309),
      myBubbleDark: Color(0xFF92400E),
      accentColor: Color(0xFFD97706),
    ),
  ];

  static ChatRoomThemePalette byId(String? id) {
    final clean = (id ?? '').trim();
    return all.where((t) => t.id == clean).firstOrNull ?? all.first;
  }

  LinearGradient backgroundGradient(bool isDark) => LinearGradient(
        colors: isDark ? [darkBgStart, darkBgEnd] : [lightBgStart, lightBgEnd],
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
      );

  Color myBubbleColor(bool isDark) => isDark ? myBubbleDark : myBubbleLight;
}

/// Nhóm 50: Định dạng mốc chia ngày tiếng Việt chuẩn (`Hôm nay`, `Hôm qua`, `Thứ 3, 08/12/2026`).
String formatChatDateHeader(DateTime dt) {
  final vn = dt.toUtc().add(const Duration(hours: 7));
  final nowVn = DateTime.now().toUtc().add(const Duration(hours: 7));
  final today = DateTime.utc(nowVn.year, nowVn.month, nowVn.day);
  final target = DateTime.utc(vn.year, vn.month, vn.day);
  final diff = today.difference(target).inDays;
  if (diff == 0) return 'Hôm nay';
  if (diff == 1) return 'Hôm qua';
  const weekdays = {
    1: 'Thứ 2',
    2: 'Thứ 3',
    3: 'Thứ 4',
    4: 'Thứ 5',
    5: 'Thứ 6',
    6: 'Thứ 7',
    7: 'Chủ nhật',
  };
  final wd = weekdays[vn.weekday] ?? '';
  final dd = vn.day.toString().padLeft(2, '0');
  final mm = vn.month.toString().padLeft(2, '0');
  return '$wd, $dd/$mm/${vn.year}';
}

String formatChatClockTime(DateTime dt) {
  final vn = dt.toUtc().add(const Duration(hours: 7));
  return '${vn.hour.toString().padLeft(2, '0')}:${vn.minute.toString().padLeft(2, '0')}';
}

/// Mốc chia ngày gọn giữa các ngày trong phòng chat (chạm vào để mở Jump-to-Date).
class DateDividerPill extends StatelessWidget {
  const DateDividerPill({
    super.key,
    required this.label,
    this.onTap,
  });

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0);
    final fg = isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569);

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.calendar_today_rounded, size: 11.5, color: fg),
                const SizedBox(width: 5),
                Text(
                  label,
                  style: TextStyle(color: fg, fontSize: 11.5, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Thanh hiển thị tin nhắn đã ghim ngay dưới AppBar phòng chat.
class PinnedMessagesBanner extends StatelessWidget {
  const PinnedMessagesBanner({
    super.key,
    required this.pinnedMessages,
    required this.onJumpToMessage,
    this.onUnpin,
  });

  final List<Map<String, dynamic>> pinnedMessages;
  final void Function(String messageId) onJumpToMessage;
  final void Function(String messageId)? onUnpin;

  @override
  Widget build(BuildContext context) {
    if (pinnedMessages.isEmpty) return const SizedBox.shrink();
    final top = pinnedMessages.first;
    final msgId = (top['id'] ?? top['_id'] ?? '').toString();
    final content = (top['content'] ?? '').toString().trim();
    final sender = (top['senderName'] ?? 'Tin đã ghim').toString();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? AppDarkColors.surfaceElevated : Colors.white;
    final borderCol = isDark ? AppDarkColors.border : AppColors.border;
    final textPri = AppTheme.textPrimary(context);
    final textSec = AppTheme.textSecondary(context);

    return Material(
      color: bg,
      child: InkWell(
        key: const Key('chat_pinned_banner'),
        onTap: () => onJumpToMessage(msgId),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: borderCol)),
          ),
          child: Row(
            children: [
              const Icon(Icons.push_pin_rounded, size: 16, color: Color(0xFFD97706)),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      pinnedMessages.length > 1
                          ? 'Tin nhắn đã ghim (${pinnedMessages.length}) · $sender'
                          : 'Tin nhắn đã ghim · $sender',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFFD97706),
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      content.isNotEmpty ? content : 'Đa phương tiện đã ghim',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: textPri, fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
              if (onUnpin != null)
                IconButton(
                  tooltip: 'Bỏ ghim',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                  onPressed: () => onUnpin!(msgId),
                  icon: Icon(Icons.close_rounded, size: 16, color: textSec),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Vuốt nhẹ sang phải để Trả lời trích dẫn (Swipe-to-Reply).
class SwipeToReplyWrapper extends StatelessWidget {
  const SwipeToReplyWrapper({
    super.key,
    required this.child,
    required this.onReply,
    this.enabled = true,
    this.itemKey,
  });

  final Widget child;
  final VoidCallback onReply;
  final bool enabled;
  final String? itemKey;

  @override
  Widget build(BuildContext context) {
    final fullWidthChild = SizedBox(width: double.infinity, child: child);
    if (!enabled) return fullWidthChild;
    final stableKey = (itemKey != null && itemKey!.isNotEmpty)
        ? itemKey!
        : '${child.hashCode}';
    return Dismissible(
      key: ValueKey('swipe_$stableKey'),
      direction: DismissDirection.startToEnd,
      dismissThresholds: const {DismissDirection.startToEnd: 0.25},
      confirmDismiss: (_) async {
        HapticFeedback.lightImpact();
        onReply();
        return false;
      },
      background: Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.only(left: 16),
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.14),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.reply_rounded, size: 18, color: AppColors.primary),
          ),
        ),
      ),
      child: fullWidthChild,
    );
  }
}

/// Khung trích dẫn tin nhắn gốc hiển thị bên trong bong bóng tin nhắn trả lời.
class ReplyQuotePreview extends StatelessWidget {
  const ReplyQuotePreview({
    super.key,
    required this.replySnapshot,
    required this.isMine,
    this.onTap,
  });

  final Map<String, dynamic> replySnapshot;
  final bool isMine;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final sender = (replySnapshot['senderName'] ?? 'Người thân').toString();
    final preview = (replySnapshot['preview'] ?? '').toString();
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
          color: isMine
              ? Colors.black.withValues(alpha: 0.16)
              : AppColors.primary.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border(
            left: BorderSide(
              color: isMine ? Colors.white70 : AppColors.primary,
              width: 3,
            ),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              sender,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: isMine ? Colors.white : AppColors.primary,
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              preview,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: isMine ? Colors.white.withValues(alpha: 0.88) : AppTheme.textSecondary(context),
                fontSize: 11.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Dãy huy hiệu cảm xúc (Emoji Reactions) gắn dưới bong bóng tin nhắn.
class ReactionBadgesRow extends StatelessWidget {
  const ReactionBadgesRow({
    super.key,
    required this.reactions,
    required this.myUserId,
    required this.onToggleEmoji,
    this.alignment = WrapAlignment.start,
  });

  final List<dynamic> reactions;
  final String myUserId;
  final void Function(String emoji) onToggleEmoji;
  final WrapAlignment alignment;

  @override
  Widget build(BuildContext context) {
    if (reactions.isEmpty) return const SizedBox.shrink();
    final grouped = <String, int>{};
    final mineSet = <String>{};
    for (final raw in reactions) {
      if (raw is! Map) continue;
      final emoji = (raw['emoji'] ?? '').toString();
      if (emoji.isEmpty) continue;
      grouped[emoji] = (grouped[emoji] ?? 0) + 1;
      if ((raw['userId'] ?? '').toString() == myUserId) {
        mineSet.add(emoji);
      }
    }
    if (grouped.isEmpty) return const SizedBox.shrink();

    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Wrap(
        alignment: alignment,
        spacing: 4,
        runSpacing: 4,
        children: grouped.entries.map((entry) {
          final isMineEmoji = mineSet.contains(entry.key);
          return InkWell(
            onTap: () => onToggleEmoji(entry.key),
            borderRadius: BorderRadius.circular(999),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: isMineEmoji
                    ? AppColors.primary.withValues(alpha: 0.16)
                    : (isDark ? AppDarkColors.surfaceElevated : Colors.white),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: isMineEmoji
                      ? AppColors.primary.withValues(alpha: 0.6)
                      : (isDark ? AppDarkColors.border : AppColors.border),
                ),
              ),
              child: Text(
                entry.value > 1 ? '${entry.key} ${entry.value}' : entry.key,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textPrimary(context),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

/// Menu nhấn giữ bong bóng chat kiểu Messenger / Zalo: 7 Emoji + Trả lời / Ghim / Sao chép / Sửa / Thu hồi.
Future<void> showMessageActionsSheet(
  BuildContext context, {
  required Map<String, dynamic> message,
  required bool isMine,
  required void Function(String emoji) onReact,
  required VoidCallback onReply,
  required VoidCallback onTogglePin,
  VoidCallback? onEdit,
  VoidCallback? onDelete,
}) async {
  const emojis = ['❤️', '😂', '😮', '😢', '🙏', '🔥', '👍'];
  final isPinned = message['isPinned'] == true;
  final type = (message['messageType'] ?? 'TEXT').toString().toUpperCase();
  final content = (message['content'] ?? '').toString();

  await showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      final isDark = Theme.of(ctx).brightness == Brightness.dark;
      final sheetBg = isDark ? AppDarkColors.surfaceElevated : AppColors.surface;
      final borderCol = isDark ? AppDarkColors.border : AppColors.border;
      final textPri = AppTheme.textPrimary(ctx);

      return Padding(
        padding: const EdgeInsets.all(12),
        child: Container(
          key: const Key('message_actions_sheet'),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          decoration: BoxDecoration(
            color: sheetBg,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: borderCol),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 7 Emoji quick bar
              Wrap(
                spacing: 6,
                runSpacing: 6,
                alignment: WrapAlignment.center,
                children: emojis.map((emoji) {
                  return InkWell(
                    key: Key('react_emoji_$emoji'),
                    onTap: () {
                      Navigator.pop(ctx);
                      onReact(emoji);
                    },
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: isDark ? AppDarkColors.input : AppColors.backgroundAlt,
                        shape: BoxShape.circle,
                      ),
                      child: Text(emoji, style: const TextStyle(fontSize: 22)),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 10),
              const Divider(height: 1),
              ListTile(
                dense: true,
                leading: const Icon(Icons.reply_rounded, color: AppColors.primary),
                title: Text('Trả lời trích dẫn', style: TextStyle(color: textPri, fontWeight: FontWeight.w600)),
                onTap: () {
                  Navigator.pop(ctx);
                  onReply();
                },
              ),
              ListTile(
                dense: true,
                leading: Icon(
                  isPinned ? Icons.push_pin_outlined : Icons.push_pin_rounded,
                  color: const Color(0xFFD97706),
                ),
                title: Text(
                  isPinned ? 'Bỏ ghim tin nhắn' : 'Ghim tin nhắn quan trọng',
                  style: TextStyle(color: textPri, fontWeight: FontWeight.w600),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  onTogglePin();
                },
              ),
              if (content.isNotEmpty)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.copy_rounded, color: Color(0xFF0284C7)),
                  title: Text('Sao chép nội dung', style: TextStyle(color: textPri, fontWeight: FontWeight.w600)),
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: content));
                    Navigator.pop(ctx);
                  },
                ),
              if (isMine && type == 'TEXT' && onEdit != null)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.edit_outlined, color: Color(0xFF059669)),
                  title: Text('Chỉnh sửa tin nhắn', style: TextStyle(color: textPri, fontWeight: FontWeight.w600)),
                  onTap: () {
                    Navigator.pop(ctx);
                    onEdit();
                  },
                ),
              if (isMine && onDelete != null)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.undo_rounded, color: AppColors.destructive),
                  title: const Text(
                    'Thu hồi tin nhắn',
                    style: TextStyle(color: AppColors.destructive, fontWeight: FontWeight.w700),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    onDelete();
                  },
                ),
            ],
          ),
        ),
      );
    },
  );
}

/// Chỉ báo "Đang nhập..." mượt mà.
class TypingIndicatorBubble extends StatelessWidget {
  const TypingIndicatorBubble({super.key, required this.typingName});

  final String typingName;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: isDark ? AppDarkColors.surfaceElevated : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: isDark ? AppDarkColors.border : AppColors.border),
        ),
        child: Text(
          '💬 $typingName đang nhập...',
          style: TextStyle(
            color: AppTheme.textSecondary(context),
            fontSize: 12,
            fontStyle: FontStyle.italic,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

/// Dòng trạng thái `✓ Đã gửi` / `✓✓ Đã xem lúc HH:mm` dưới tin nhắn mới nhất của mình.
class ReadReceiptFooter extends StatelessWidget {
  const ReadReceiptFooter({
    super.key,
    required this.isRead,
    this.readAtIso,
  });

  final bool isRead;
  final String? readAtIso;

  @override
  Widget build(BuildContext context) {
    String text = isRead ? '✓✓ Đã xem' : '✓ Đã gửi';
    if (isRead && readAtIso != null && readAtIso!.isNotEmpty) {
      final parsed = DateTime.tryParse(readAtIso!);
      if (parsed != null) {
        text = '✓✓ Đã xem lúc ${formatChatClockTime(parsed)}';
      }
    }
    return Padding(
      padding: const EdgeInsets.only(top: 3, right: 4),
      child: Text(
        text,
        style: TextStyle(
          color: isRead ? AppColors.primary : AppTheme.textSecondary(context),
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
