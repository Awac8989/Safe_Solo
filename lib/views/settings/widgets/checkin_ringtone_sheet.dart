import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/app_theme.dart';
import '../../../core/built_in_ringtones.dart';
import '../../../core/providers/app_provider.dart';
import '../../../core/widgets/top_toast.dart';
import '../../../services/native_alarm_bridge.dart';

String checkinSoundStyleDisplayLabel(
  String style, {
  String? customTitle,
  String? soundUri,
}) {
  final builtin = findBuiltInRingtoneByUri(soundUri);
  if (builtin != null && (style == 'CUSTOM_SYSTEM_RINGTONE' || style == 'BUILTIN_MELODY')) {
    return builtin.title;
  }
  switch (style) {
    case 'CLASSIC_ALARM':
      return 'Báo thức chuẩn';
    case 'PHONE_RINGTONE':
      return 'Chuông ĐT';
    case 'CUSTOM_SYSTEM_RINGTONE':
    case 'BUILTIN_MELODY':
      final clean = customTitle?.trim() ?? '';
      return clean.isNotEmpty ? clean : 'Nhạc tự chọn';
    default:
      return 'Nhắc êm';
  }
}

Future<void> showCheckinRingtoneSheet(
  BuildContext context, {
  Future<void> Function(Future<void> Function() action)? runGuarded,
}) async {
  Future<void> execute(Future<void> Function() action) async {
    if (runGuarded != null) {
      await runGuarded(action);
      return;
    }
    try {
      await action();
    } catch (e) {
      if (context.mounted) {
        TopToast.show(context, message: 'Không thể lưu cài đặt: $e');
      }
    }
  }

  final isDarkSheet = Theme.of(context).brightness == Brightness.dark;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: isDarkSheet ? AppDarkColors.surface : AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetCtx) => _CheckinRingtoneSheetBody(
      parentContext: context,
      execute: execute,
    ),
  );
}

class _CheckinRingtoneSheetBody extends StatefulWidget {
  const _CheckinRingtoneSheetBody({
    required this.parentContext,
    required this.execute,
  });

  final BuildContext parentContext;
  final Future<void> Function(Future<void> Function() action) execute;

  @override
  State<_CheckinRingtoneSheetBody> createState() => _CheckinRingtoneSheetBodyState();
}

class _CheckinRingtoneSheetBodyState extends State<_CheckinRingtoneSheetBody> {
  BuiltInRingtoneGenre _selectedGenre = BuiltInRingtoneGenre.jazzPiano;
  String? _previewingUri;

  @override
  void initState() {
    super.initState();
    final activeUri = context.read<AppProvider>().user?.checkinSoundUri;
    final activeTrack = findBuiltInRingtoneByUri(activeUri);
    if (activeTrack != null) {
      _selectedGenre = activeTrack.genre;
    }
  }

  @override
  void dispose() {
    if (_previewingUri != null) {
      unawaited(NativeAlarmBridge.instance.stopCheckinSound());
    }
    super.dispose();
  }

  Future<void> _togglePreviewTrack(BuiltInRingtone track, AppProvider provider) async {
    if (_previewingUri == track.uri) {
      await NativeAlarmBridge.instance.stopCheckinSound();
      if (mounted) setState(() => _previewingUri = null);
      return;
    }
    setState(() => _previewingUri = track.uri);
    await NativeAlarmBridge.instance.previewCheckinSound(
      soundStyle: 'CUSTOM_SYSTEM_RINGTONE',
      soundUri: track.uri,
      voicePrompt: false,
      level: 2,
    );
  }

  Future<void> _selectBuiltInTrack(BuiltInRingtone track, AppProvider provider) async {
    await widget.execute(
      () => provider.updateCheckinSchedule(
        checkinSoundStyle: 'CUSTOM_SYSTEM_RINGTONE',
        checkinSoundUri: track.uri,
        customRingtoneTitle: track.displayTitle,
      ),
    );
    if (!mounted) return;
    setState(() => _previewingUri = track.uri);
    TopToast.show(
      context,
      message: '🎹 Đã cài nhạc chuông: ${track.title} (${track.composer})',
      icon: Icons.music_note_rounded,
    );
    unawaited(
      NativeAlarmBridge.instance.previewCheckinSound(
        soundStyle: 'CUSTOM_SYSTEM_RINGTONE',
        soundUri: track.uri,
        voicePrompt: false,
        level: 2,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<AppProvider>(
      builder: (ctx, provider, _) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final titleColor = isDark ? AppDarkColors.textPrimary : AppColors.textPrimary;
        final subColor = isDark ? AppDarkColors.textSecondary : AppColors.textSecondary;
        final u = provider.user;
        final activeStyle = u?.checkinSoundStyle ?? 'GENTLE_CHIME';
        final activeUri = u?.checkinSoundUri ?? '';
        final activeBuiltIn = findBuiltInRingtoneByUri(activeUri);
        final activeLabel = checkinSoundStyleDisplayLabel(
          activeStyle,
          customTitle: provider.customRingtoneTitle,
          soundUri: activeUri,
        );
        final tracks = builtInRingtonesByGenre(_selectedGenre);

        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.88,
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Nhạc Chuông & Báo Thức Điểm Danh',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: titleColor),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Âm lượng tăng dần êm ái — tách biệt hoàn toàn còi hú khẩn cấp SOS.',
                    style: TextStyle(fontSize: 12, color: subColor),
                  ),
                  const SizedBox(height: 10),

                  // Banner nhạc chuông đang dùng
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF10B981).withValues(alpha: isDark ? 0.16 : 0.12),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: const Color(0xFF10B981).withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.music_note_rounded, size: 18, color: Color(0xFF10B981)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Đang dùng: $activeLabel${activeBuiltIn != null ? " (${activeBuiltIn.composer})" : ""}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: isDark ? AppDarkColors.primaryGlow : const Color(0xFF059669),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // ── Thư viện Nhạc chuông Không bản quyền (Jazz Piano & Cổ điển) ──
                  Row(
                    children: [
                      const Icon(Icons.piano_rounded, size: 18, color: AppColors.primary),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Thư viện Jazz Piano & Cổ điển (Không bản quyền)',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: titleColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  // 2 nút chọn thể loại: Jazz Piano / Cổ điển
                  Row(
                    children: [
                      Expanded(
                        child: _GenreTabButton(
                          key: const Key('ringtone_tab_jazz'),
                          label: '🎹 Jazz Piano (4)',
                          selected: _selectedGenre == BuiltInRingtoneGenre.jazzPiano,
                          onTap: () => setState(() => _selectedGenre = BuiltInRingtoneGenre.jazzPiano),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _GenreTabButton(
                          key: const Key('ringtone_tab_classic'),
                          label: '🎼 Cổ điển (4)',
                          selected: _selectedGenre == BuiltInRingtoneGenre.classical,
                          onTap: () => setState(() => _selectedGenre = BuiltInRingtoneGenre.classical),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // Danh sách 4 bản nhạc của thể loại đang chọn
                  for (final track in tracks) ...[
                    _BuiltInTrackTile(
                      track: track,
                      isSelected: activeStyle == 'CUSTOM_SYSTEM_RINGTONE' &&
                          activeUri.toLowerCase() == track.uri.toLowerCase(),
                      isPreviewing: _previewingUri == track.uri,
                      onPreview: () => _togglePreviewTrack(track, provider),
                      onSelect: () => _selectBuiltInTrack(track, provider),
                    ),
                    const SizedBox(height: 8),
                  ],

                  SwitchListTile(
                    key: const Key('ringtone_sync_call_switch'),
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Dùng luôn làm nhạc chuông cuộc gọi SafeCall',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      'Khi có cuộc gọi thoại / video SafeCall đến cũng phát bản nhạc bạn đã chọn.',
                      style: TextStyle(fontSize: 11.5, color: subColor),
                    ),
                    value: provider.useCheckinMelodyForCalls,
                    onChanged: (val) => provider.setUseCheckinMelodyForCalls(val),
                  ),

                  const Divider(height: 18),
                  Text(
                    'Chuông hệ thống & Tệp nhạc trong máy',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: titleColor,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final style in const [
                        ('GENTLE_CHIME', '🔔 Nhắc êm'),
                        ('CLASSIC_ALARM', '⏰ Báo thức chuẩn'),
                        ('PHONE_RINGTONE', '📞 Chuông ĐT'),
                      ])
                        ChoiceChip(
                          label: Text(style.$2, style: const TextStyle(fontSize: 12)),
                          selected: activeStyle == style.$1,
                          onSelected: (_) async {
                            setState(() => _previewingUri = null);
                            await widget.execute(
                              () => provider.updateCheckinSchedule(
                                checkinSoundStyle: style.$1,
                                checkinSoundUri: '',
                              ),
                            );
                          },
                        ),
                      ChoiceChip(
                        label: const Text('🎵 Chuông hệ thống', style: TextStyle(fontSize: 12)),
                        selected: activeStyle == 'CUSTOM_SYSTEM_RINGTONE' &&
                            activeBuiltIn == null &&
                            !activeUri.contains('safesolo_checkin_custom_music'),
                        onSelected: (_) async {
                          final picked = await NativeAlarmBridge.instance.pickSystemRingtone(
                            currentUri: u?.checkinSoundUri,
                          );
                          if (picked['selected'] == true && mounted) {
                            final uri = '${picked['uri'] ?? ''}';
                            final title = '${picked['title'] ?? 'Nhạc chuông hệ thống'}';
                            await widget.execute(
                              () => provider.updateCheckinSchedule(
                                checkinSoundStyle: 'CUSTOM_SYSTEM_RINGTONE',
                                checkinSoundUri: uri,
                                customRingtoneTitle: title,
                              ),
                            );
                            unawaited(
                              NativeAlarmBridge.instance.previewCheckinSound(
                                soundStyle: 'CUSTOM_SYSTEM_RINGTONE',
                                soundUri: uri,
                                voicePrompt: u?.checkinVoicePrompt ?? false,
                                level: 2,
                              ),
                            );
                          }
                        },
                      ),
                      ChoiceChip(
                        label: const Text('🎶 Chọn bài nhạc có sẵn trong máy', style: TextStyle(fontSize: 12)),
                        selected: activeStyle == 'CUSTOM_SYSTEM_RINGTONE' &&
                            activeUri.contains('safesolo_checkin_custom_music'),
                        onSelected: (_) async {
                          final picked = await NativeAlarmBridge.instance.pickCustomMusicFile();
                          if (picked['selected'] == true && mounted) {
                            final uri = '${picked['uri'] ?? ''}';
                            final title = '${picked['title'] ?? 'Nhạc tự chọn'}';
                            await widget.execute(
                              () => provider.updateCheckinSchedule(
                                checkinSoundStyle: 'CUSTOM_SYSTEM_RINGTONE',
                                checkinSoundUri: uri,
                                customRingtoneTitle: title,
                              ),
                            );
                            if (ctx.mounted) {
                              TopToast.show(ctx, message: '🎶 Đã chọn nhạc: $title');
                            }
                            unawaited(
                              NativeAlarmBridge.instance.previewCheckinSound(
                                soundStyle: 'CUSTOM_SYSTEM_RINGTONE',
                                soundUri: uri,
                                voicePrompt: u?.checkinVoicePrompt ?? false,
                                level: 2,
                              ),
                            );
                          } else if (picked['code'] == 'COPY_ERROR' && ctx.mounted) {
                            TopToast.show(ctx, message: 'Không đọc được tệp âm thanh này.');
                          }
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ElevatedButton.icon(
                        onPressed: () {
                          setState(() => _previewingUri = activeUri.isNotEmpty ? activeUri : activeStyle);
                          NativeAlarmBridge.instance.previewCheckinSound(
                            soundStyle: activeStyle,
                            soundUri: u?.checkinSoundUri,
                            voicePrompt: u?.checkinVoicePrompt ?? false,
                            level: 2,
                          );
                        },
                        icon: const Icon(Icons.volume_up_rounded, size: 18),
                        label: const Text('Nghe thử chuông'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () {
                          setState(() => _previewingUri = null);
                          NativeAlarmBridge.instance.stopCheckinSound();
                        },
                        icon: const Icon(Icons.stop_circle_outlined, size: 18),
                        label: const Text('Dừng'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.tonalIcon(
                      onPressed: () async {
                        final res = await NativeAlarmBridge.instance.scheduleTestCheckinAlarm(
                          delaySeconds: 10,
                          level: 3,
                          soundStyle: activeStyle,
                          soundUri: u?.checkinSoundUri,
                          voicePrompt: u?.checkinVoicePrompt ?? false,
                          bypassSilent: u?.checkinBypassSilentOnOverdue ?? true,
                        );
                        if (ctx.mounted) {
                          if (res['scheduled'] == true) {
                            TopToast.show(
                              ctx,
                              message:
                                  '🔔 Đã hẹn báo thức thử sau 10 giây! Hãy tắt màn hình hoặc thu nhỏ app để kiểm tra chuông thật.',
                            );
                          } else {
                            TopToast.show(ctx, message: 'Không đặt được lịch hẹn thử trên thiết bị này.');
                          }
                        }
                      },
                      icon: const Icon(Icons.notifications_active_rounded, size: 18),
                      label: const Text('Thử báo thức khóa màn hình (sau 10 giây)'),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        Navigator.pushNamed(widget.parentContext, '/checkin-alarm');
                      },
                      icon: const Icon(Icons.alarm_on_rounded, size: 18),
                      label: const Text('Mở thử màn hình báo thức ngay'),
                    ),
                  ),
                  const Divider(height: 20),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Giọng nói Tiếng Việt nhắc điểm danh'),
                    subtitle: const Text(
                      'Đọc "Đã đến giờ điểm danh an toàn SafeSolo..." — rất hữu ích cho người cao tuổi.',
                    ),
                    value: u?.checkinVoicePrompt ?? false,
                    onChanged: (val) => widget.execute(
                      () => provider.updateCheckinSchedule(checkinVoicePrompt: val),
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Vẫn đổ chuông khi máy im lặng'),
                    subtitle: const Text(
                      'Tự động phát chuông báo thức to rõ dù điện thoại đang im lặng để bạn luôn nghe thấy.',
                    ),
                    value: u?.checkinBypassSilentOnOverdue ?? true,
                    onChanged: (val) => widget.execute(
                      () => provider.updateCheckinSchedule(checkinBypassSilentOnOverdue: val),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _GenreTabButton extends StatelessWidget {
  const _GenreTabButton({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: selected
          ? AppColors.primary
          : (isDark ? AppDarkColors.card : const Color(0xFFF1F5F9)),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: selected
                ? null
                : Border.all(
                    color: isDark ? AppDarkColors.border : AppColors.border,
                  ),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: selected ? Colors.white : AppTheme.textPrimary(context),
            ),
          ),
        ),
      ),
    );
  }
}

class _BuiltInTrackTile extends StatelessWidget {
  const _BuiltInTrackTile({
    required this.track,
    required this.isSelected,
    required this.isPreviewing,
    required this.onPreview,
    required this.onSelect,
  });

  final BuiltInRingtone track;
  final bool isSelected;
  final bool isPreviewing;
  final VoidCallback onPreview;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textPrimary = AppTheme.textPrimary(context);
    final textSecondary = AppTheme.textSecondary(context);

    return Material(
      color: isSelected
          ? AppColors.primary.withValues(alpha: isDark ? 0.18 : 0.10)
          : (isDark ? AppDarkColors.card : Colors.white),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        key: Key('ringtone_track_${track.id}'),
        onTap: onSelect,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isSelected
                  ? AppColors.primary
                  : (isDark ? AppDarkColors.border : AppColors.border),
              width: isSelected ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              // Nút nghe thử / dừng tức thì ngay trên từng bài
              InkWell(
                key: Key('ringtone_preview_${track.id}'),
                onTap: onPreview,
                borderRadius: BorderRadius.circular(999),
                child: CircleAvatar(
                  radius: 19,
                  backgroundColor: isPreviewing
                      ? AppColors.primary
                      : AppColors.primary.withValues(alpha: isDark ? 0.22 : 0.12),
                  child: Icon(
                    isPreviewing ? Icons.stop_rounded : Icons.play_arrow_rounded,
                    color: isPreviewing ? Colors.white : AppColors.primary,
                    size: 20,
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
                        Expanded(
                          child: Text(
                            track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.08)
                                : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            track.licenseLabel,
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${track.composer} · ${track.mood}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.2,
                        color: textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              isSelected
                  ? const Icon(Icons.check_circle_rounded, color: AppColors.primary, size: 22)
                  : Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: isDark ? 0.22 : 0.12),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        'Chọn',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: isDark ? AppDarkColors.primaryGlow : const Color(0xFF047857),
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
