import 'package:flutter/material.dart';

import '../../../core/app_theme.dart';

/// Nhóm 50: Dải Ghi chú 24h (Active Notes kiểu Instagram / Messenger Notes)
/// hiển thị trên đầu màn hình Tin nhắn.
class MessengerActiveNotesBar extends StatelessWidget {
  const MessengerActiveNotesBar({
    super.key,
    required this.notes,
    required this.myName,
    required this.onCreateOrEditMyNote,
    required this.onTapFriendNote,
  });

  final List<Map<String, dynamic>> notes;
  final String myName;
  final VoidCallback onCreateOrEditMyNote;
  final void Function(Map<String, dynamic> note) onTapFriendNote;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bubbleBg = isDark ? AppDarkColors.surfaceElevated : Colors.white;
    final borderCol = isDark ? AppDarkColors.border : AppColors.border;
    final textPri = AppTheme.textPrimary(context);
    final textSec = AppTheme.textSecondary(context);

    final myNote = notes.where((n) => n['isMe'] == true).firstOrNull;
    final otherNotes = notes.where((n) => n['isMe'] != true).toList();

    return SizedBox(
      key: const Key('messenger_active_notes_bar'),
      height: 100,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 2),
        itemCount: 1 + otherNotes.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          if (index == 0) {
            final hasMyNote = myNote != null && (myNote['text'] ?? '').toString().isNotEmpty;
            final labelText = hasMyNote
                ? '${myNote['emoji'] ?? '✨'} ${myNote['text']}'
                : 'Ghi chú 24h...';
            return _NoteBubbleItem(
              itemKey: const Key('active_note_my_tile'),
              bubbleText: labelText,
              displayName: 'Bạn',
              avatarInitial: myName.trim().isNotEmpty ? myName.trim()[0].toUpperCase() : 'B',
              isMe: true,
              hasNote: hasMyNote,
              bubbleBg: bubbleBg,
              borderCol: borderCol,
              textPri: textPri,
              textSec: textSec,
              onTap: onCreateOrEditMyNote,
            );
          }

          final note = otherNotes[index - 1];
          final name = (note['fullName'] ?? 'Bạn bè').toString();
          final shortName = name.trim().split(' ').last;
          final emoji = (note['emoji'] ?? '✨').toString();
          final text = (note['text'] ?? '').toString();
          return _NoteBubbleItem(
            itemKey: Key('active_note_peer_${note['userId'] ?? index}'),
            bubbleText: '$emoji $text',
            displayName: shortName,
            avatarInitial: name.trim().isNotEmpty ? name.trim()[0].toUpperCase() : 'N',
            isMe: false,
            hasNote: true,
            bubbleBg: bubbleBg,
            borderCol: borderCol,
            textPri: textPri,
            textSec: textSec,
            onTap: () => onTapFriendNote(note),
          );
        },
      ),
    );
  }
}

class _NoteBubbleItem extends StatelessWidget {
  const _NoteBubbleItem({
    required this.itemKey,
    required this.bubbleText,
    required this.displayName,
    required this.avatarInitial,
    required this.isMe,
    required this.hasNote,
    required this.bubbleBg,
    required this.borderCol,
    required this.textPri,
    required this.textSec,
    required this.onTap,
  });

  final Key itemKey;
  final String bubbleText;
  final String displayName;
  final String avatarInitial;
  final bool isMe;
  final bool hasNote;
  final Color bubbleBg;
  final Color borderCol;
  final Color textPri;
  final Color textSec;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: itemKey,
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        width: 84,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Container(
              width: 84,
              constraints: const BoxConstraints(minHeight: 32, maxHeight: 38),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: bubbleBg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: hasNote
                      ? AppColors.primary.withValues(alpha: 0.35)
                      : borderCol,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.05),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Text(
                bubbleText,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: hasNote ? textPri : textSec,
                  fontSize: 10,
                  height: 1.15,
                  fontWeight: hasNote ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(height: 3),
            Stack(
              clipBehavior: Clip.none,
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: isMe
                      ? AppColors.primary.withValues(alpha: 0.16)
                      : const Color(0xFF0284C7).withValues(alpha: 0.16),
                  child: Text(
                    avatarInitial,
                    style: TextStyle(
                      color: isMe ? AppColors.primary : const Color(0xFF0284C7),
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                ),
                if (isMe)
                  Positioned(
                    right: -2,
                    bottom: -2,
                    child: Container(
                      width: 18,
                      height: 18,
                      decoration: BoxDecoration(
                        color: AppColors.primary,
                        shape: BoxShape.circle,
                        border: Border.all(color: bubbleBg, width: 2),
                      ),
                      child: const Icon(Icons.add_rounded, size: 12, color: Colors.white),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 3),
            Text(
              displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: textSec,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Hộp thoại tạo / sửa Ghi chú 24h với 5 mẫu nhanh SafeSolo.
Future<void> showActiveNoteComposerSheet(
  BuildContext context, {
  Map<String, dynamic>? existingNote,
  required Future<void> Function(String text, String emoji, String musicTitle) onSave,
  Future<void> Function()? onDelete,
}) async {
  final textCtrl = TextEditingController(text: (existingNote?['text'] ?? '').toString());
  final musicCtrl = TextEditingController(text: (existingNote?['musicTitle'] ?? '').toString());
  var selectedEmoji = (existingNote?['emoji'] ?? '✨').toString();
  var saving = false;

  const presets = <({String emoji, String text})>[
    (emoji: '🏠', text: 'Đã về nhà an toàn'),
    (emoji: '☕', text: 'Đang cà phê thư giãn'),
    (emoji: '🍜', text: 'Đang ăn cơm nha'),
    (emoji: '🎧', text: 'Nghe nhạc chill chút'),
    (emoji: '😴', text: 'Chuẩn bị đi ngủ'),
  ];

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setModalState) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final sheetBg = isDark ? AppDarkColors.surfaceElevated : AppColors.surface;
        final borderCol = isDark ? AppDarkColors.border : AppColors.border;
        final textPri = AppTheme.textPrimary(ctx);
        final textSec = AppTheme.textSecondary(ctx);

        return Padding(
          padding: EdgeInsets.only(
            left: 12,
            right: 12,
            top: 12,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 12,
          ),
          child: Container(
            key: const Key('active_note_composer_sheet'),
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            decoration: BoxDecoration(
              color: sheetBg,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: borderCol),
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: borderCol,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Ghi chú trạng thái 24h',
                    style: AppTextStyles.h3.copyWith(color: textPri),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Chia sẻ suy nghĩ nhanh với Gia đình & Bạn bè — tự ẩn sau 24 giờ.',
                    style: AppTextStyles.caption.copyWith(color: textSec),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: presets.map((p) {
                      return ActionChip(
                        label: Text('${p.emoji} ${p.text}', style: const TextStyle(fontSize: 12)),
                        onPressed: () {
                          setModalState(() {
                            selectedEmoji = p.emoji;
                            textCtrl.text = p.text;
                          });
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('active_note_text_input'),
                    controller: textCtrl,
                    maxLength: 60,
                    style: TextStyle(color: textPri),
                    decoration: InputDecoration(
                      prefixText: '$selectedEmoji  ',
                      labelText: 'Bạn đang làm gì thế? (tối đa 60 ký tự)',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: musicCtrl,
                    maxLength: 60,
                    style: TextStyle(color: textPri, fontSize: 13),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.music_note_rounded, size: 18),
                      labelText: 'Bài hát / Tâm trạng kèm theo (tùy chọn)',
                      counterText: '',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      if (existingNote != null && onDelete != null) ...[
                        TextButton(
                          onPressed: saving
                              ? null
                              : () async {
                                  setModalState(() => saving = true);
                                  await onDelete();
                                  if (ctx.mounted) Navigator.pop(ctx);
                                },
                          child: const Text(
                            'Xóa ghi chú',
                            style: TextStyle(color: AppColors.destructive),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: ElevatedButton.icon(
                          key: const Key('active_note_save_btn'),
                          onPressed: saving
                              ? null
                              : () async {
                                  final txt = textCtrl.text.trim();
                                  if (txt.isEmpty) return;
                                  setModalState(() => saving = true);
                                  await onSave(txt, selectedEmoji, musicCtrl.text.trim());
                                  if (ctx.mounted) Navigator.pop(ctx);
                                },
                          icon: const Icon(Icons.send_rounded, size: 17),
                          label: const Text('Đăng ghi chú 24h'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}
