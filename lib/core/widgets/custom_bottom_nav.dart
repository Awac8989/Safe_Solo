import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_theme.dart';
import '../app_strings.dart';
import '../providers/app_provider.dart';

enum BottomTab { home, circle, messages, heroes, settings }

class CustomBottomNav extends StatelessWidget {
  const CustomBottomNav({
    super.key,
    required this.active,
    required this.onChanged,
  });

  final BottomTab active;
  final ValueChanged<BottomTab> onChanged;

  static const List<_NavItem> _items = [
    _NavItem(
      BottomTab.home,
      BottomNavLabel.home,
      Icons.home_outlined,
      Icons.home_rounded,
    ),
    _NavItem(
      BottomTab.circle,
      BottomNavLabel.circle,
      Icons.photo_camera_front_outlined,
      Icons.photo_camera_front_rounded,
    ),
    _NavItem(
      BottomTab.messages,
      BottomNavLabel.messages,
      Icons.chat_bubble_outline_rounded,
      Icons.chat_bubble_rounded,
    ),
    _NavItem(
      BottomTab.heroes,
      BottomNavLabel.heroes,
      Icons.workspace_premium_outlined,
      Icons.workspace_premium_rounded,
    ),
    _NavItem(
      BottomTab.settings,
      BottomNavLabel.settings,
      Icons.settings_outlined,
      Icons.settings_rounded,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final appProvider = context.watch<AppProvider>();
    final unreadChatCount = appProvider.totalUnreadChatCount;
    final strings = AppStrings.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final navBg = isDark
        ? AppDarkColors.background
        : AppColors.surface;
    final navBorder = isDark
        ? AppDarkColors.border
        : AppColors.border.withValues(alpha: 0.55);
    final activeBg = isDark
        ? AppDarkColors.primarySoft
        : AppColors.primarySoft;
    final activeColor = isDark
        ? AppDarkColors.primaryGlow
        : AppColors.primary;
    final inactiveColor = isDark
        ? const Color(0xFF94A3B8)
        : const Color(0xFF475569);

    return SafeArea(
      top: false,
      child: Container(
        decoration: BoxDecoration(
          color: navBg,
          border: Border(
            top: BorderSide(color: navBorder),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.3 : 0.05),
              blurRadius: 10,
              offset: const Offset(0, -3),
            ),
          ],
        ),
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
        child: Row(
          children: _items.map((item) {
            final isActive = item.tab == active;
            final label = strings.bottomTab(item.labelKey);
            return Expanded(
              child: Semantics(
                button: true,
                selected: isActive,
                label: label,
                child: InkWell(
                  onTap: () => onChanged(item.tab),
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 58),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          AnimatedScale(
                            scale: isActive ? 0.95 : 1,
                            duration: const Duration(milliseconds: 180),
                            curve: Curves.easeOut,
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 180),
                              curve: Curves.easeOut,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 7,
                              ),
                              decoration: BoxDecoration(
                                color: isActive
                                    ? activeBg
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(18),
                                boxShadow: isActive && !isDark ? AppShadows.card : const [],
                                border: isActive && isDark
                                    ? Border.all(color: AppDarkColors.border)
                                    : null,
                              ),
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  Icon(
                                    isActive ? item.activeIcon : item.icon,
                                    size: 22,
                                    color: isActive
                                        ? activeColor
                                        : inactiveColor,
                                  ),
                                  if (item.tab == BottomTab.messages && unreadChatCount > 0)
                                    Positioned(
                                      right: -10,
                                      top: -6,
                                      child: Container(
                                        key: const Key('bottom_nav_messages_unread_badge'),
                                        constraints: const BoxConstraints(minWidth: 17, minHeight: 17),
                                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                        decoration: BoxDecoration(
                                          color: AppColors.destructive,
                                          borderRadius: BorderRadius.circular(999),
                                          border: Border.all(
                                            color: navBg,
                                            width: 1.5,
                                          ),
                                        ),
                                        alignment: Alignment.center,
                                        child: Text(
                                          unreadChatCount > 99 ? '99+' : '$unreadChatCount',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w800,
                                            height: 1.1,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 10.5,
                              letterSpacing: 0.1,
                              color: isActive
                                  ? activeColor
                                  : inactiveColor,
                              fontWeight: isActive
                                  ? FontWeight.w700
                                  : FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }
}

class _NavItem {
  const _NavItem(this.tab, this.labelKey, this.icon, this.activeIcon);

  final BottomTab tab;
  final BottomNavLabel labelKey;
  final IconData icon;
  final IconData activeIcon;
}
