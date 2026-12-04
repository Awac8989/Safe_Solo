import 'package:flutter/material.dart';

import '../../../core/app_strings.dart';
import '../../../core/app_theme.dart';
import '../../../core/providers/app_provider.dart';
import '../../../services/watch_sync_manager.dart';

/// Thẻ hồ sơ người dùng kèm thanh "Mức độ sẵn sàng an toàn" (Safety Readiness 0-5).
class SettingsProfileHeader extends StatelessWidget {
  const SettingsProfileHeader({
    super.key,
    required this.provider,
    required this.onEditProfile,
    required this.onFixAction,
  });

  final AppProvider provider;
  final VoidCallback onEditProfile;
  final void Function(String route) onFixAction;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final strings = AppStrings.of(context);
    final user = provider.user;
    final name = user?.name.isNotEmpty == true ? user!.name : strings.text('Người dùng', 'User');
    final subtitle = user?.email.isNotEmpty == true
        ? user!.email
        : (user?.phoneNumber ?? '');

    final hasGuardians = (user?.emergencyContacts.isNotEmpty ?? false) || provider.orbitMembers.isNotEmpty;
    final hasMedical = (provider.medical.bloodType.trim().isNotEmpty &&
            provider.medical.bloodType.trim().toUpperCase() != 'UNKNOWN') ||
        provider.medical.allergies.trim().isNotEmpty ||
        provider.medical.conditions.trim().isNotEmpty;
    final hasCheckin = user?.checkinEnabled ?? true;
    final hasBackground = provider.backgroundMonitorEnabled;
    final hasWatchOrPin = WatchSyncManager.instance.isConnected ||
        provider.security.realPin.trim().isNotEmpty;

    final score = [hasGuardians, hasMedical, hasCheckin, hasBackground, hasWatchOrPin]
        .where((e) => e)
        .length;
    final progress = score / 5.0;

    String? fixLabel;
    String? fixRoute;
    if (!hasGuardians) {
      fixLabel = strings.text('+ Người thân', '+ Add family');
      fixRoute = '/network';
    } else if (!hasMedical) {
      fixLabel = strings.text('+ Hồ sơ y tế', '+ Medical ID');
      fixRoute = '/medical';
    } else if (!hasWatchOrPin) {
      fixLabel = strings.text('+ Đồng hồ / PIN', '+ Watch / PIN');
      fixRoute = '/smartwatch';
    }

    final badgeColor = score >= 4
        ? (isDark ? AppDarkColors.primaryGlow : AppColors.primary)
        : const Color(0xFFF59E0B);

    return Container(
      key: const Key('settings_profile_header'),
      decoration: BoxDecoration(
        color: isDark ? AppDarkColors.card : AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? AppDarkColors.border : AppColors.border,
        ),
        boxShadow: isDark ? const [] : AppShadows.card,
      ),
      child: Column(
        children: [
          InkWell(
            onTap: onEditProfile,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 12, 10),
              child: Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: AppColors.safeGradient,
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      name.trim().isNotEmpty ? name.trim().substring(0, 1).toUpperCase() : 'U',
                      style: AppTextStyles.h3.copyWith(color: Colors.white, fontSize: 19),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyles.title.copyWith(
                                  fontSize: 15.5,
                                  color: isDark ? AppDarkColors.textPrimary : AppColors.textPrimary,
                                ),
                              ),
                            ),
                            if (user?.isKycVerified == true || user?.isHero == true) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF0EA5E9).withValues(alpha: isDark ? 0.2 : 0.12),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  strings.text('Đã xác minh', 'Verified'),
                                  style: const TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF0284C7),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (subtitle.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 12,
                              color: isDark ? AppDarkColors.textSecondary : AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  Tooltip(
                    message: strings.text('Huy hiệu của tôi', 'My achievements'),
                    child: InkWell(
                      key: const Key('settings_profile_achievements_btn'),
                      onTap: () => onFixAction('/achievements'),
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF59E0B).withValues(alpha: isDark ? 0.18 : 0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          Icons.workspace_premium_rounded,
                          size: 18,
                          color: Color(0xFFF59E0B),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: isDark ? AppDarkColors.textMuted : AppColors.textMuted,
                  ),
                ],
              ),
            ),
          ),
          Divider(
            height: 1,
            color: isDark ? AppDarkColors.border : AppColors.border,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 9, 14, 10),
            child: Row(
              children: [
                Icon(Icons.verified_user_rounded, size: 16, color: badgeColor),
                const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        strings.text('Sẵn sàng an toàn: $score/5', 'Safety readiness: $score/5'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: isDark ? AppDarkColors.textPrimary : AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 5,
                          backgroundColor: isDark ? AppDarkColors.border : AppColors.border,
                          valueColor: AlwaysStoppedAnimation<Color>(badgeColor),
                        ),
                      ),
                    ],
                  ),
                ),
                if (fixLabel != null && fixRoute != null) ...[
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 135),
                    child: InkWell(
                      onTap: () => onFixAction(fixRoute!),
                      borderRadius: BorderRadius.circular(999),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: badgeColor.withValues(alpha: isDark ? 0.16 : 0.12),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          fixLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: badgeColor,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
