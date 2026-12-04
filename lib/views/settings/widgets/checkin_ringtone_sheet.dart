import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/app_theme.dart';
import '../../../core/providers/app_provider.dart';
import '../../../core/widgets/top_toast.dart';
import '../../../services/native_alarm_bridge.dart';

String checkinSoundStyleDisplayLabel(String style, {String? customTitle}) {
  switch (style) {
    case 'CLASSIC_ALARM':
      return 'Báo thức chuẩn';
    case 'PHONE_RINGTONE':
      return 'Chuông ĐT';
    case 'CUSTOM_SYSTEM_RINGTONE':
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
    builder: (sheetCtx) {
      return Consumer<AppProvider>(
        builder: (ctx, provider, _) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final titleColor = isDark ? AppDarkColors.textPrimary : AppColors.textPrimary;
          final subColor = isDark ? AppDarkColors.textSecondary : AppColors.textSecondary;
          final u = provider.user;
          final activeStyle = u?.checkinSoundStyle ?? 'GENTLE_CHIME';
          final activeLabel = checkinSoundStyleDisplayLabel(
            activeStyle,
            customTitle: provider.customRingtoneTitle,
          );

          return SafeArea(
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
                            'Nhạc chuông đang dùng: $activeLabel',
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
                  const SizedBox(height: 12),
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
                            await execute(
                              () => provider.updateCheckinSchedule(
                                checkinSoundStyle: style.$1,
                              ),
                            );
                          },
                        ),
                      ChoiceChip(
                        label: const Text('🎵 Chuông hệ thống', style: TextStyle(fontSize: 12)),
                        selected: activeStyle == 'CUSTOM_SYSTEM_RINGTONE' &&
                            !(u?.checkinSoundUri ?? '').contains('safesolo_checkin_custom_music'),
                        onSelected: (_) async {
                          final picked = await NativeAlarmBridge.instance.pickSystemRingtone(
                            currentUri: u?.checkinSoundUri,
                          );
                          if (picked['selected'] == true && sheetCtx.mounted) {
                            final uri = '${picked['uri'] ?? ''}';
                            final title = '${picked['title'] ?? 'Nhạc chuông hệ thống'}';
                            await execute(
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
                            (u?.checkinSoundUri ?? '').contains('safesolo_checkin_custom_music'),
                        onSelected: (_) async {
                          final picked = await NativeAlarmBridge.instance.pickCustomMusicFile();
                          if (picked['selected'] == true && sheetCtx.mounted) {
                            final uri = '${picked['uri'] ?? ''}';
                            final title = '${picked['title'] ?? 'Nhạc tự chọn'}';
                            await execute(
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
                          } else if (picked['code'] == 'COPY_ERROR' && sheetCtx.mounted) {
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
                          NativeAlarmBridge.instance.previewCheckinSound(
                            soundStyle: activeStyle,
                            soundUri: u?.checkinSoundUri,
                            voicePrompt: u?.checkinVoicePrompt ?? false,
                            level: 2,
                          );
                        },
                        icon: const Icon(Icons.volume_up_rounded, size: 18),
                        label: const Text('Nghe thử chuông (5s)'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => NativeAlarmBridge.instance.stopCheckinSound(),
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
                              message: '🔔 Đã hẹn báo thức thử sau 10 giây! Hãy tắt màn hình hoặc thu nhỏ app để kiểm tra chuông thật.',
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
                        Navigator.pop(sheetCtx);
                        Navigator.pushNamed(context, '/checkin-alarm');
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
                    onChanged: (val) => execute(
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
                    onChanged: (val) => execute(
                      () => provider.updateCheckinSchedule(checkinBypassSilentOnOverdue: val),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}
