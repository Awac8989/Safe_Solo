import 'package:flutter/material.dart';

import '../../../core/app_strings.dart';
import '../../../core/app_theme.dart';
import '../../../core/providers/app_provider.dart';
import 'checkin_ringtone_sheet.dart';

/// Lưới Bento 2×2 thao tác nhanh cho 4 thiết lập dùng thường xuyên nhất trong Cài đặt.
class SettingsBentoGrid extends StatelessWidget {
  const SettingsBentoGrid({
    super.key,
    required this.provider,
    required this.onOpenRingtone,
    required this.onOpenSchedule,
    required this.onToggleDarkMode,
    required this.onToggleNightShield,
  });

  final AppProvider provider;
  final VoidCallback onOpenRingtone;
  final VoidCallback onOpenSchedule;
  final VoidCallback onToggleDarkMode;
  final VoidCallback onToggleNightShield;

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final u = provider.user;

    final ringtoneLabel = checkinSoundStyleDisplayLabel(
      u?.checkinSoundStyle ?? 'GENTLE_CHIME',
      customTitle: provider.customRingtoneTitle,
      soundUri: u?.checkinSoundUri,
    );
    final scheduleLabel = (u?.checkinEnabled == false)
        ? strings.text('Đang tắt', 'Off')
        : provider.isVacation
            ? strings.text('Tạm nghỉ', 'Paused')
            : u?.checkinMode == 'INTERVAL'
                ? strings.text(
                    'Chu kỳ ${provider.graceHours}h',
                    'Every ${provider.graceHours}h',
                  )
                : (u?.checkinScheduleTimes.join(', ') ?? '21:00');

    return Column(
      key: const Key('settings_bento_grid'),
      children: [
        Row(
          children: [
            Expanded(
              child: _BentoCard(
                cardKey: const Key('settings_bento_ringtone'),
                icon: Icons.music_note_rounded,
                accentColor: const Color(0xFF10B981),
                title: strings.text('Nhạc chuông', 'Ringtone'),
                statusText: ringtoneLabel,
                isActive: true,
                onTap: onOpenRingtone,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _BentoCard(
                cardKey: const Key('settings_bento_schedule'),
                icon: Icons.event_repeat_rounded,
                accentColor: const Color(0xFF0284C7),
                title: strings.text('Lịch nhắc', 'Schedule'),
                statusText: scheduleLabel,
                isActive: u?.checkinEnabled != false && !provider.isVacation,
                onTap: onOpenSchedule,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _BentoCard(
                cardKey: const Key('settings_bento_theme'),
                icon: provider.isDarkMode ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
                accentColor: const Color(0xFF8B5CF6),
                title: strings.text('Giao diện', 'Theme'),
                statusText: provider.isDarkMode
                    ? strings.text('Nền tối', 'Dark')
                    : strings.text('Nền sáng', 'Light'),
                isActive: provider.isDarkMode,
                onTap: onToggleDarkMode,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _BentoCard(
                cardKey: const Key('settings_bento_nightshield'),
                icon: Icons.bedtime_rounded,
                accentColor: const Color(0xFF6366F1),
                title: strings.text('Bảo vệ đêm', 'Night care'),
                statusText: provider.isNightShieldActive
                    ? strings.text('Đang bật', 'Active')
                    : strings.text('Đang tắt', 'Off'),
                isActive: provider.isNightShieldActive,
                onTap: onToggleNightShield,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _BentoCard extends StatelessWidget {
  const _BentoCard({
    this.cardKey,
    required this.icon,
    required this.accentColor,
    required this.title,
    required this.statusText,
    required this.isActive,
    required this.onTap,
  });

  final Key? cardKey;
  final IconData icon;
  final Color accentColor;
  final String title;
  final String statusText;
  final bool isActive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: cardKey,
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(
            color: isDark ? AppDarkColors.card : AppColors.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isActive
                  ? accentColor.withValues(alpha: isDark ? 0.42 : 0.32)
                  : (isDark ? AppDarkColors.border : AppColors.border),
              width: 1.1,
            ),
            boxShadow: isDark ? const [] : AppShadows.card,
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: isDark ? 0.18 : 0.12),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(icon, color: accentColor, size: 18),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: isDark ? AppDarkColors.textPrimary : AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      statusText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: isActive
                            ? accentColor
                            : (isDark ? AppDarkColors.textSecondary : AppColors.textSecondary),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
