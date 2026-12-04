import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../core/app_strings.dart';
import '../../../core/app_theme.dart';
import '../../../core/providers/app_provider.dart';
import '../../../core/widgets/top_toast.dart';
import '../../../services/wear_os_service.dart';
import '../../../services/widget_service.dart';
import '../../home/widgets/widget_gallery_sheet.dart';

/// Nhóm 30: Gom toàn bộ cấu hình & đồng bộ Home Screen Widget từ Trang chủ về Cài đặt.
Future<void> showSettingsHomeWidgetSheet(BuildContext context) async {
  final isDark = Theme.of(context).brightness == Brightness.dark;

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: isDark ? AppDarkColors.surface : AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetCtx) {
      return Consumer<AppProvider>(
        builder: (ctx, appProvider, _) {
          final strings = AppStrings.of(ctx);
          final dark = Theme.of(ctx).brightness == Brightness.dark;
          final nextDeadline = appProvider.user?.nextDeadline ??
              DateTime.now().add(Duration(minutes: appProvider.user?.timerIntervalMinutes ?? 720));
          final diff = nextDeadline.difference(DateTime.now());
          final isOkay = !diff.isNegative;
          final diffStr = diff.isNegative
              ? strings.text('Quá hạn', 'Overdue')
              : '${diff.inHours}h ${(diff.inMinutes % 60).toString().padLeft(2, '0')}m';

          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: const Color(0xFF10B981).withValues(alpha: dark ? 0.2 : 0.14),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(Icons.widgets_rounded, color: Color(0xFF10B981), size: 22),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              strings.text('Tiện ích ngoài màn hình chính', 'Home Screen Shortcuts'),
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                                color: dark ? AppDarkColors.textPrimary : AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              strings.text(
                                'Bấm an toàn hoặc cầu cứu ngay ngoài màn hình không cần mở ứng dụng',
                                'Quick safety check-in and SOS right on your home screen',
                              ),
                              style: TextStyle(
                                fontSize: 12,
                                color: dark ? AppDarkColors.textSecondary : AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  // Preview card
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: dark ? const Color(0xFF0B132B) : const Color(0xFF1E293B),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: isOkay ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                        width: 1.2,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: (isOkay ? const Color(0xFF10B981) : const Color(0xFFEF4444))
                                      .withValues(alpha: 0.18),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  isOkay ? '● ĐANG AN TOÀN' : '● QUÁ HẠN ĐIỂM DANH',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: isOkay ? const Color(0xFF34D399) : const Color(0xFFEF4444),
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                appProvider.user?.name.isNotEmpty == true ? appProvider.user!.name : 'SafeSolo',
                                textAlign: TextAlign.end,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Colors.white60, fontSize: 11),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'HẠN ĐIỂM DANH AN TOÀN: $diffStr',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.4,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          WearOsService.instance.heartRate > 0
                              ? '❤️ ${WearOsService.instance.heartRate} nhịp/phút${WearOsService.instance.spO2 > 0 ? " • Oxy máu ${WearOsService.instance.spO2}%" : ""}'
                              : '⌚ Chưa kết nối đồng hồ thông minh',
                          style: const TextStyle(color: Color(0xFF93C5FD), fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF0284C7),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          onPressed: () {
                            HapticFeedback.lightImpact();
                            WidgetGallerySheet.show(ctx);
                          },
                          icon: const Icon(Icons.grid_view_rounded, size: 17),
                          label: Text(strings.text('4 mẫu hiển thị', '4 templates')),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF10B981),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          onPressed: () async {
                            HapticFeedback.mediumImpact();
                            final success = await WidgetService.requestPinSafeSoloWidget();
                            if (ctx.mounted) {
                              TopToast.show(
                                ctx,
                                message: success
                                    ? strings.text(
                                        'Đã gửi yêu cầu ghim tiện ích! Chạm "Thêm" để đặt ra màn hình chính.',
                                        'Pin request sent! Tap "Add" to place it on your Home screen.',
                                      )
                                    : strings.text(
                                        'Hãy nhấn giữ khoảng trống màn hình chính -> Tiện ích -> SafeSolo.',
                                        'Long-press your Home screen -> Widgets -> SafeSolo.',
                                      ),
                                icon: Icons.push_pin_rounded,
                              );
                            }
                          },
                          icon: const Icon(Icons.push_pin_rounded, size: 17),
                          label: Text(strings.text('Đưa ra màn hình', 'Add to Home')),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF10B981),
                        side: const BorderSide(color: Color(0xFF10B981)),
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () async {
                        HapticFeedback.lightImpact();
                        final activeMembers = appProvider.orbitMembers;
                        final emergency = appProvider.user?.emergencyContacts ?? const [];
                        final totalGuardians = activeMembers.isNotEmpty ? activeMembers.length : emergency.length;
                        final guardiansHeader = '🛡️ BẢO HỘ ONLINE ($totalGuardians)';
                        String g1 = '';
                        String g2 = '';
                        String g3 = '';
                        if (activeMembers.isNotEmpty) {
                          g1 = '🟢 ${activeMembers[0].name}: ${activeMembers[0].batteryLevel}% • ${activeMembers[0].relation}';
                          if (activeMembers.length > 1) {
                            g2 = '🟢 ${activeMembers[1].name}: ${activeMembers[1].batteryLevel}% • ${activeMembers[1].relation}';
                          }
                          if (activeMembers.length > 2) {
                            g3 = '🟢 ${activeMembers[2].name}: ${activeMembers[2].batteryLevel}% • ${activeMembers[2].locationLabel}';
                          }
                        } else if (emergency.isNotEmpty) {
                          g1 = '🟢 ${emergency[0].name} (${emergency[0].relation})';
                          if (emergency.length > 1) g2 = '🟢 ${emergency[1].name} (${emergency[1].relation})';
                        } else {
                          g1 = 'Chưa có người bảo hộ SOS';
                        }
                        await WidgetService.updateWidgetStatus(
                          isOkay: isOkay,
                          timeRemaining: diffStr,
                          heartRate: WearOsService.instance.heartRate > 0 ? WearOsService.instance.heartRate : null,
                          steps: appProvider.stepsToday > 0 ? appProvider.stepsToday : null,
                          batteryLevel: WearOsService.instance.battery > 0 ? WearOsService.instance.battery : null,
                          spo2: WearOsService.instance.spO2 > 0 ? WearOsService.instance.spO2 : null,
                          isVacation: appProvider.isVacation,
                          isNightShield: appProvider.isNightShieldActive,
                          userName: appProvider.user?.name.isNotEmpty == true ? appProvider.user!.name : 'SafeSolo',
                          guardiansHeader: guardiansHeader,
                          guardian1: g1,
                          guardian2: g2,
                          guardian3: g3,
                        );
                        if (ctx.mounted) {
                          TopToast.show(
                            ctx,
                            message: strings.text(
                              'Đã cập nhật trạng thái mới nhất ra màn hình chính!',
                              'Updated latest status on your Home screen!',
                            ),
                            icon: Icons.check_circle_rounded,
                          );
                        }
                      },
                      icon: const Icon(Icons.sync_rounded, size: 17),
                      label: Text(strings.text('Cập nhật trạng thái ngay', 'Refresh status now')),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: dark ? AppDarkColors.cardSoft : AppColors.cardSoft,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: dark ? AppDarkColors.border : AppColors.border),
                    ),
                    child: Text(
                      strings.text(
                        'Cách thêm thủ công:\n'
                        '1. Ra màn hình chính điện thoại, nhấn giữ vào khoảng trống.\n'
                        '2. Chọn mục "Tiện ích".\n'
                        '3. Tìm "SafeSolo" và kéo thả ra màn hình chính.',
                        'Manual guide:\n'
                        '1. Long-press an empty space on your phone Home Screen.\n'
                        '2. Tap "Widgets".\n'
                        '3. Find "SafeSolo" and drag it onto your screen.',
                      ),
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.45,
                        color: dark ? AppDarkColors.textSecondary : AppColors.textSecondary,
                      ),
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
