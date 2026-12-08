import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/app_theme.dart';
import '../../../core/providers/app_provider.dart';
import '../../../core/widgets/top_toast.dart';
import '../../../services/chat_service.dart';
import '../../../services/native_share_receiver_service.dart';
import '../../../services/watch_sync_manager.dart';
import 'chat_streak_widgets.dart';

/// Nhóm 50: Bảng chọn người nhận khi chia sẻ Video / Link / Ảnh từ ứng dụng ngoài
/// (TikTok, YouTube, Facebook, Instagram, Chrome, Thư viện) sang SafeSolo.
Future<bool> showIncomingSharePickerSheet(
  BuildContext context, {
  required IncomingSharePayload payload,
  List<Map<String, dynamic>>? initialRooms,
  Map<String, dynamic>? initialPreview,
}) async {
  final sent = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _IncomingSharePickerSheet(
      payload: payload,
      initialRooms: initialRooms,
      initialPreview: initialPreview,
    ),
  );
  return sent == true;
}

class _IncomingSharePickerSheet extends StatefulWidget {
  const _IncomingSharePickerSheet({
    required this.payload,
    this.initialRooms,
    this.initialPreview,
  });

  final IncomingSharePayload payload;
  final List<Map<String, dynamic>>? initialRooms;
  final Map<String, dynamic>? initialPreview;

  @override
  State<_IncomingSharePickerSheet> createState() => _IncomingSharePickerSheetState();
}

class _IncomingSharePickerSheetState extends State<_IncomingSharePickerSheet> {
  final _captionCtrl = TextEditingController();
  List<Map<String, dynamic>> _rooms = [];
  final Set<String> _selectedRoomIds = {};
  Map<String, dynamic>? _linkPreview;
  bool _loading = false;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _linkPreview = widget.initialPreview;
    if (widget.initialRooms != null) {
      _rooms = List<Map<String, dynamic>>.from(widget.initialRooms!);
      if (_rooms.isNotEmpty) {
        final firstId = (_rooms.first['id'] ?? _rooms.first['_id'] ?? '').toString();
        if (firstId.isNotEmpty) _selectedRoomIds.add(firstId);
      }
    } else if (!WatchSyncManager.kIsTesting) {
      _loadTargetsAndPreview();
    }
  }

  @override
  void dispose() {
    _captionCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadTargetsAndPreview() async {
    final app = context.read<AppProvider>();
    final token = app.authToken;
    final userId = app.user?.id;
    setState(() => _loading = true);
    try {
      final futures = <Future<dynamic>>[
        ChatService.instance
            .getInbox(token: token, userId: userId)
            .catchError((_) => <Map<String, dynamic>>[]),
      ];
      if (widget.payload.hasUrl) {
        futures.add(
          ChatService.instance
              .fetchLinkPreview(url: widget.payload.url, token: token, userId: userId)
              .catchError((_) => <String, dynamic>{}),
        );
      }
      final results = await Future.wait(futures);
      if (!mounted) return;
      final fetchedRooms = (results[0] as List<Map<String, dynamic>>)
          .where((r) => r['canMessage'] != false)
          .toList();
      // Pin Family room first
      fetchedRooms.sort((a, b) {
        final af = a['isFamilyRoom'] == true;
        final bf = b['isFamilyRoom'] == true;
        if (af != bf) return af ? -1 : 1;
        return 0;
      });
      setState(() {
        _rooms = fetchedRooms;
        if (fetchedRooms.isNotEmpty) {
          final fid = (fetchedRooms.first['id'] ?? fetchedRooms.first['_id'] ?? '').toString();
          if (fid.isNotEmpty) _selectedRoomIds.add(fid);
        }
        if (results.length > 1 && results[1] is Map && (results[1] as Map).isNotEmpty) {
          _linkPreview = Map<String, dynamic>.from(results[1] as Map);
        }
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _sendToSelected() async {
    if (_selectedRoomIds.isEmpty) return;
    final app = context.read<AppProvider>();
    final token = app.authToken;
    final userId = app.user?.id;
    final caption = _captionCtrl.text.trim();

    setState(() => _sending = true);
    try {
      if (!WatchSyncManager.kIsTesting) {
        for (final roomId in _selectedRoomIds) {
          if (widget.payload.isVideoFile) {
            for (final filePath in widget.payload.filePaths) {
              await ChatService.instance.uploadVideo(
                roomId: roomId,
                filePath: filePath,
                caption: caption,
                token: token,
                userId: userId,
              );
            }
          } else if (widget.payload.isImageFile) {
            for (final filePath in widget.payload.filePaths) {
              await ChatService.instance.uploadImage(
                roomId: roomId,
                filePath: filePath,
                caption: caption,
                token: token,
                userId: userId,
              );
            }
          } else if (widget.payload.hasUrl) {
            final preview = _linkPreview ?? <String, dynamic>{};
            await ChatService.instance.sendMessage(
              roomId: roomId,
              messageType: 'EXTERNAL_VIDEO',
              content: widget.payload.url,
              metadata: {
                'url': widget.payload.url,
                'title': (preview['title'] ?? widget.payload.subject).toString().isNotEmpty
                    ? (preview['title'] ?? widget.payload.subject).toString()
                    : widget.payload.url,
                'imageUrl': (preview['imageUrl'] ?? '').toString(),
                'siteName': (preview['siteName'] ?? 'Video chia sẻ').toString(),
                'authorName': (preview['authorName'] ?? '').toString(),
                'platform': (preview['platform'] ?? 'LINK').toString(),
                'aspectRatio': (preview['aspectRatio'] ?? '16:9').toString(),
                if (caption.isNotEmpty) 'caption': caption,
              },
              token: token,
              userId: userId,
            );
          } else {
            final merged = caption.isNotEmpty
                ? '$caption\n${widget.payload.text}'
                : widget.payload.text;
            await ChatService.instance.sendMessage(
              roomId: roomId,
              messageType: 'TEXT',
              content: merged,
              token: token,
              userId: userId,
            );
          }
        }
      }

      if (!mounted) return;
      TopToast.show(
        context,
        message: '🎬 Đã chia sẻ tới ${_selectedRoomIds.length} cuộc trò chuyện!',
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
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
    final sheetBg = isDark ? AppDarkColors.surfaceElevated : AppColors.surface;
    final cardBg = isDark ? AppDarkColors.input : AppColors.backgroundAlt;
    final borderCol = isDark ? AppDarkColors.border : AppColors.border;
    final textPri = AppTheme.textPrimary(context);
    final textSec = AppTheme.textSecondary(context);

    final previewTitle = (_linkPreview?['title'] ??
            (widget.payload.isVideoFile
                ? 'Video từ thiết bị (${widget.payload.filePaths.length} tệp)'
                : widget.payload.isImageFile
                    ? 'Ảnh từ thiết bị (${widget.payload.filePaths.length} ảnh)'
                    : widget.payload.subject.isNotEmpty
                        ? widget.payload.subject
                        : widget.payload.url.isNotEmpty
                            ? widget.payload.url
                            : widget.payload.text))
        .toString();
    final previewSite = (_linkPreview?['siteName'] ??
            (widget.payload.isVideoFile
                ? 'Video chia sẻ'
                : widget.payload.isImageFile
                    ? 'Ảnh chia sẻ'
                    : 'Liên kết từ ứng dụng khác'))
        .toString();

    return Padding(
      padding: EdgeInsets.only(
        left: 12,
        right: 12,
        top: 12,
        bottom: MediaQuery.of(context).viewInsets.bottom + 12,
      ),
      child: Container(
        key: const Key('incoming_share_picker_sheet'),
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85),
        decoration: BoxDecoration(
          color: sheetBg,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: borderCol),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(color: borderCol, borderRadius: BorderRadius.circular(99)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
              child: Row(
                children: [
                  const Icon(Icons.share_rounded, color: AppColors.primary, size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Chia sẻ vào Tin nhắn SafeSolo',
                      style: AppTextStyles.h3.copyWith(color: textPri),
                    ),
                  ),
                ],
              ),
            ),

            // Shared content preview card
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: borderCol),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        widget.payload.isImageFile
                            ? Icons.image_rounded
                            : Icons.smart_display_rounded,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            previewSite,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppColors.primary,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            previewTitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: textPri,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),

            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: TextField(
                key: const Key('share_picker_caption_input'),
                controller: _captionCtrl,
                style: TextStyle(color: textPri, fontSize: 13.5),
                decoration: InputDecoration(
                  hintText: 'Viết lời nhắn kèm theo (tùy chọn)...',
                  filled: true,
                  fillColor: cardBg,
                  isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ),
            const SizedBox(height: 10),

            Flexible(
              child: _loading
                  ? const Padding(
                      padding: EdgeInsets.all(24),
                      child: CircularProgressIndicator(),
                    )
                  : _rooms.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            'Chưa có cuộc trò chuyện nào. Hãy kết bạn hoặc mở Nhóm Gia đình trong Tin nhắn.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: textSec, fontSize: 13),
                          ),
                        )
                      : ListView.separated(
                          shrinkWrap: true,
                          padding: const EdgeInsets.symmetric(horizontal: 18),
                          itemCount: _rooms.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 6),
                          itemBuilder: (_, idx) {
                            final r = _rooms[idx];
                            final rid = (r['id'] ?? r['_id'] ?? '').toString();
                            final title = (r['displayTitle'] ?? r['title'] ?? 'Cuộc trò chuyện').toString();
                            final isFamily = r['isFamilyRoom'] == true;
                            final selected = _selectedRoomIds.contains(rid);
                            final streak = r['streak'] is Map
                                ? Map<String, dynamic>.from(r['streak'] as Map)
                                : null;

                            return InkWell(
                              key: Key('share_target_room_$rid'),
                              onTap: () {
                                setState(() {
                                  if (selected) {
                                    _selectedRoomIds.remove(rid);
                                  } else {
                                    _selectedRoomIds.add(rid);
                                  }
                                });
                              },
                              borderRadius: BorderRadius.circular(14),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                decoration: BoxDecoration(
                                  color: selected
                                      ? AppColors.primary.withValues(alpha: 0.12)
                                      : cardBg,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: selected ? AppColors.primary : borderCol,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      selected
                                          ? Icons.check_circle_rounded
                                          : Icons.radio_button_unchecked_rounded,
                                      color: selected ? AppColors.primary : textSec,
                                      size: 20,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        isFamily ? '🏠 $title' : title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: textPri,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 13.5,
                                        ),
                                      ),
                                    ),
                                    if (streak != null) ...[
                                      const SizedBox(width: 6),
                                      ChatStreakBadge(streak: streak, compact: true),
                                    ],
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
            ),

            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _sending ? null : () => Navigator.of(context).pop(false),
                      child: const Text('Hủy'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton.icon(
                      key: const Key('share_picker_send_btn'),
                      onPressed: (_sending || _selectedRoomIds.isEmpty) ? null : _sendToSelected,
                      icon: _sending
                          ? const SizedBox(
                              width: 15,
                              height: 15,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.send_rounded, size: 17),
                      label: Text('Gửi ngay (${_selectedRoomIds.length})'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
