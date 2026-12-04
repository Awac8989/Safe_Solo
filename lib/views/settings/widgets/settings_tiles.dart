import 'package:flutter/material.dart';

import '../../../core/app_theme.dart';

/// Card nhóm cài đặt đồng bộ Light/Dark (SafeSolo Design System).
class SettingsGroupCard extends StatelessWidget {
  const SettingsGroupCard({
    super.key,
    required this.children,
  });

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      decoration: BoxDecoration(
        color: isDark ? AppDarkColors.card : AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? AppDarkColors.border : AppColors.border,
          width: 1,
        ),
        boxShadow: isDark ? const [] : AppShadows.card,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: children,
        ),
      ),
    );
  }
}

class SettingsDivider extends StatelessWidget {
  const SettingsDivider({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Divider(
      height: 1,
      thickness: 1,
      indent: 66,
      color: isDark
          ? AppDarkColors.border.withValues(alpha: 0.75)
          : AppColors.border.withValues(alpha: 0.75),
    );
  }
}

class SettingsLeadingBadge extends StatelessWidget {
  const SettingsLeadingBadge({
    super.key,
    required this.icon,
    this.accentColor,
  });

  final IconData icon;
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final baseColor = accentColor ?? (isDark ? AppDarkColors.primaryGlow : AppColors.primary);
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: baseColor.withValues(alpha: isDark ? 0.16 : 0.11),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, color: baseColor, size: 20),
    );
  }
}

/// Dòng hành động không bị bóp nghẹt chữ tiếng Việt nhờ giới hạn chiều rộng value pill.
class SettingsActionTile extends StatelessWidget {
  const SettingsActionTile({
    super.key,
    this.tileKey,
    required this.icon,
    required this.title,
    this.subtitle,
    this.valueText,
    this.accentColor,
    this.valueColor,
    required this.onTap,
  });

  final Key? tileKey;
  final IconData icon;
  final String title;
  final String? subtitle;
  final String? valueText;
  final Color? accentColor;
  final Color? valueColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? AppDarkColors.textPrimary : AppColors.textPrimary;
    final subColor = isDark ? AppDarkColors.textSecondary : AppColors.textSecondary;
    final valColor = valueColor ?? (isDark ? AppDarkColors.primaryGlow : AppColors.primary);

    return InkWell(
      key: tileKey,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            SettingsLeadingBadge(icon: icon, accentColor: accentColor),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.title.copyWith(
                      fontSize: 14.5,
                      color: titleColor,
                      height: 1.25,
                    ),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.caption.copyWith(
                        fontSize: 12,
                        color: subColor,
                        height: 1.3,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (valueText != null && valueText!.isNotEmpty) ...[
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 116),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: valColor.withValues(alpha: isDark ? 0.14 : 0.09),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    valueText!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: valColor,
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(width: 4),
            Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: isDark ? AppDarkColors.textMuted : AppColors.textMuted,
            ),
          ],
        ),
      ),
    );
  }
}

class SettingsSwitchTile extends StatelessWidget {
  const SettingsSwitchTile({
    super.key,
    this.tileKey,
    required this.icon,
    required this.title,
    this.subtitle,
    this.accentColor,
    required this.value,
    required this.onChanged,
  });

  final Key? tileKey;
  final IconData icon;
  final String title;
  final String? subtitle;
  final Color? accentColor;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      key: tileKey,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      child: Row(
        children: [
          SettingsLeadingBadge(icon: icon, accentColor: accentColor),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.title.copyWith(
                    fontSize: 14.5,
                    color: isDark ? AppDarkColors.textPrimary : AppColors.textPrimary,
                    height: 1.25,
                  ),
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.caption.copyWith(
                      fontSize: 12,
                      color: isDark ? AppDarkColors.textSecondary : AppColors.textSecondary,
                      height: 1.3,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 6),
          Switch.adaptive(
            value: value,
            onChanged: onChanged,
            activeThumbColor: AppColors.primary,
            activeTrackColor: isDark ? AppDarkColors.primarySoft : AppColors.primarySoft,
            thumbColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.selected)) {
                return isDark ? AppDarkColors.primary : AppColors.primary;
              }
              return isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
            }),
            trackColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.selected)) {
                return isDark ? AppDarkColors.primarySoft : AppColors.primarySoft;
              }
              return isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0);
            }),
            trackOutlineColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.selected)) {
                return Colors.transparent;
              }
              return isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1);
            }),
          ),
        ],
      ),
    );
  }
}

class SettingsSliderPreset {
  const SettingsSliderPreset(this.value, this.label);
  final double value;
  final String label;
}

class SettingsSliderTile extends StatelessWidget {
  const SettingsSliderTile({
    super.key,
    required this.icon,
    required this.title,
    required this.valueText,
    required this.minLabel,
    required this.maxLabel,
    required this.min,
    required this.max,
    required this.divisions,
    required this.value,
    this.accentColor,
    this.presets = const [],
    required this.onChanged,
    required this.onChangeEnd,
  });

  final IconData icon;
  final String title;
  final String valueText;
  final String minLabel;
  final String maxLabel;
  final double min;
  final double max;
  final int divisions;
  final double value;
  final Color? accentColor;
  final List<SettingsSliderPreset> presets;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeColor = accentColor ?? (isDark ? AppDarkColors.primaryGlow : AppColors.primary);

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 11, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SettingsLeadingBadge(icon: icon, accentColor: accentColor),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.title.copyWith(
                    fontSize: 14.5,
                    color: isDark ? AppDarkColors.textPrimary : AppColors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: activeColor.withValues(alpha: isDark ? 0.16 : 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  valueText,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: activeColor,
                  ),
                ),
              ),
            ],
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: isDark ? AppDarkColors.primary : AppColors.primary,
              inactiveTrackColor: isDark ? AppDarkColors.border : const Color(0xFFE2E8F0),
              thumbColor: isDark ? Colors.white : AppColors.primary,
              overlayColor: activeColor.withValues(alpha: 0.15),
              trackHeight: 4,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
            ),
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              divisions: divisions,
              onChanged: onChanged,
              onChangeEnd: onChangeEnd,
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                minLabel,
                style: AppTextStyles.caption.copyWith(
                  fontSize: 11,
                  color: isDark ? AppDarkColors.textMuted : AppColors.textMuted,
                ),
              ),
              if (presets.isNotEmpty)
                Flexible(
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    alignment: WrapAlignment.center,
                    children: presets.map((p) {
                      final selected = (value - p.value).abs() < 0.5;
                      return InkWell(
                        onTap: () {
                          onChanged(p.value);
                          onChangeEnd(p.value);
                        },
                        borderRadius: BorderRadius.circular(999),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: selected
                                ? activeColor
                                : (isDark ? AppDarkColors.cardSoft : AppColors.cardSoft),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: selected
                                  ? activeColor
                                  : (isDark ? AppDarkColors.border : AppColors.border),
                            ),
                          ),
                          child: Text(
                            p.label,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: selected
                                  ? Colors.white
                                  : (isDark ? AppDarkColors.textSecondary : AppColors.textSecondary),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              Text(
                maxLabel,
                style: AppTextStyles.caption.copyWith(
                  fontSize: 11,
                  color: isDark ? AppDarkColors.textMuted : AppColors.textMuted,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
