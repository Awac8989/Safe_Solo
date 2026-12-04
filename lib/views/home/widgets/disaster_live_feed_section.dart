import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/app_strings.dart';
import '../../../core/app_theme.dart';
import '../../../core/providers/app_provider.dart';
import '../../../models/disaster_alert_model.dart';
import '../../community/create_hazard_sheet.dart';
import 'disaster_alert_detail_sheet.dart';

/// Nhóm 32: Khu vực Cảnh báo Thiên tai & Ngập lụt gọn trên Trang chủ
/// - Khi yên bình (0 cảnh báo thật từ server): hiển thị 1 dải An toàn siêu gọn (~64px), KHÔNG bịa cảnh báo giả.
/// - Khi có cảnh báo: hiển thị 1 thẻ gọn nổi bật (thumbnail 64x64 thay vì ảnh 16:9 khổng lồ) + thanh pill chuyển nhanh
///   khi có >= 2 cảnh báo, kèm nút "Tất cả (N) →" mở Trung tâm Cảnh báo Radar hợp nhất.
class DisasterLiveFeedSection extends StatefulWidget {
  const DisasterLiveFeedSection({super.key});

  @override
  State<DisasterLiveFeedSection> createState() => _DisasterLiveFeedSectionState();
}

class _DisasterLiveFeedSectionState extends State<DisasterLiveFeedSection> {
  bool _isRefreshing = false;
  int _selectedIndex = 0;

  Future<void> _handleRefresh(BuildContext context) async {
    setState(() => _isRefreshing = true);
    final strings = AppStrings.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await context.read<AppProvider>().refreshDisasterAlerts();
      if (mounted && messenger != null) {
        messenger.hideCurrentSnackBar();
        messenger.showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text(
              strings.text(
                'Đã đồng bộ cảnh báo mới nhất từ Ban Chỉ Huy Admin.',
                'Disaster alerts updated from Admin command center.',
              ),
            ),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (_) {
    } finally {
      if (mounted) {
        setState(() => _isRefreshing = false);
      }
    }
  }

  List<DisasterAlertModel> _sortAlerts(List<DisasterAlertModel> raw) {
    final sorted = List<DisasterAlertModel>.from(raw);
    sorted.sort((a, b) {
      if (a.isCritical != b.isCritical) return a.isCritical ? -1 : 1;
      if (a.distanceKm > 0 && b.distanceKm > 0 && a.distanceKm != b.distanceKm) {
        return a.distanceKm.compareTo(b.distanceKm);
      }
      return b.createdAt.compareTo(a.createdAt);
    });
    return sorted;
  }

  String _formatTime(DateTime dateTime) {
    final hour = dateTime.hour.toString().padLeft(2, '0');
    final minute = dateTime.minute.toString().padLeft(2, '0');
    final day = dateTime.day.toString().padLeft(2, '0');
    final month = dateTime.month.toString().padLeft(2, '0');
    final year = dateTime.year;
    return '$hour:$minute · $day/$month/$year';
  }

  @override
  Widget build(BuildContext context) {
    final appProvider = context.watch<AppProvider>();
    final strings = AppStrings.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final alerts = _sortAlerts(appProvider.activeDisasterAlerts);

    // Chế độ An toàn (Calm-when-Safe): 0 cảnh báo giả lập, chỉ 1 thanh gọn ~64px
    if (alerts.isEmpty) {
      return Container(
        key: const Key('disaster_safe_calm_card'),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: isDark ? AppDarkColors.card : AppColors.card,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: isDark ? AppDarkColors.border : AppColors.border),
          boxShadow: isDark
              ? const []
              : const [
                  BoxShadow(
                    color: AppColors.shadowSafe,
                    blurRadius: 12,
                    offset: Offset(0, 4),
                  ),
                ],
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: (isDark ? AppDarkColors.primary : AppColors.primary).withValues(alpha: 0.14),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.verified_user_rounded,
                color: isDark ? AppDarkColors.primaryGlow : AppColors.primary,
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    strings.text('Khu vực quanh bạn hiện bình an', 'Your area is currently safe'),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: isDark ? AppDarkColors.textPrimary : AppColors.textPrimary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    strings.text(
                      'Chưa có cảnh báo bão lũ / ngập lụt nào từ Ban Chỉ Huy',
                      'No active flood or disaster alerts nearby',
                    ),
                    style: TextStyle(
                      fontSize: 11,
                      color: isDark ? AppDarkColors.textSecondary : AppColors.textSecondary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            InkWell(
              key: const Key('disaster_calm_open_radar_btn'),
              borderRadius: BorderRadius.circular(10),
              onTap: () => Navigator.pushNamed(context, '/hazard-feed'),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: (isDark ? AppDarkColors.primary : AppColors.primary).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  strings.text('Radar →', 'Radar →'),
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: isDark ? AppDarkColors.primaryGlow : AppColors.primary,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    final safeIdx = _selectedIndex.clamp(0, alerts.length - 1);
    final selectedAlert = alerts[safeIdx];

    return Column(
      key: const Key('disaster_live_feed_compact_section'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Header gọn 1 hàng
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: const Color(0xFFEF4444).withValues(alpha: isDark ? 0.2 : 0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.radar_rounded,
                color: Color(0xFFEF4444),
                size: 18,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    strings.text(
                      'CẢNH BÁO BÃO LŨ & NGẬP LỤT',
                      'FLOOD & STORM DISASTER ALERTS',
                    ),
                    style: AppTextStyles.caption.copyWith(
                      color: isDark ? const Color(0xFFFCA5A5) : const Color(0xFFB91C1C),
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.3,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    strings.text(
                      'Cập nhật trực tiếp từ Ban Chỉ Huy Admin SafeSolo 115/114',
                      'Live broadcast from SafeSolo Disaster Admin Center',
                    ),
                    style: AppTextStyles.caption.copyWith(
                      fontSize: 10.5,
                      color: isDark ? AppDarkColors.textSecondary : AppColors.textMuted,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            // Nút làm mới gọn
            IconButton(
              tooltip: strings.text('Làm mới', 'Refresh'),
              visualDensity: VisualDensity.compact,
              onPressed: _isRefreshing ? null : () => _handleRefresh(context),
              icon: _isRefreshing
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary),
                    )
                  : Icon(
                      Icons.refresh_rounded,
                      size: 18,
                      color: isDark ? AppDarkColors.primaryGlow : AppColors.primary,
                    ),
            ),
            // Nút mở Trung tâm Radar hợp nhất
            InkWell(
              key: const Key('disaster_section_view_all_btn'),
              borderRadius: BorderRadius.circular(10),
              onTap: () => Navigator.pushNamed(context, '/hazard-feed'),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: (isDark ? AppDarkColors.primary : AppColors.primary).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${strings.text('Tất cả', 'All')} (${alerts.length})',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: isDark ? AppDarkColors.primaryGlow : AppColors.primary,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),

        // Chỉ hiển thị 1 thẻ gọn nổi bật (không kéo dài 2000px trên Trang chủ)
        _CompactDisasterFeaturedCard(
          alert: selectedAlert,
          allAlerts: alerts,
          timeFormatted: _formatTime(selectedAlert.createdAt),
        ),

        // Thanh pill chuyển nhanh ngay tại chỗ khi có từ 2 cảnh báo trở lên
        if (alerts.length > 1) ...[
          const SizedBox(height: 8),
          SizedBox(
            height: 32,
            child: ListView.separated(
              key: const Key('disaster_switcher_bar'),
              scrollDirection: Axis.horizontal,
              itemCount: alerts.length,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (context, idx) {
                final item = alerts[idx];
                final active = idx == safeIdx;
                final color = item.severityColor;
                final cleanTitle = item.title
                    .replaceFirst(RegExp(r'^\[[^\]]+\]\s*'), '')
                    .trim();
                return InkWell(
                  key: Key('disaster_switcher_pill_$idx'),
                  borderRadius: BorderRadius.circular(99),
                  onTap: () => setState(() => _selectedIndex = idx),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    constraints: const BoxConstraints(maxWidth: 164),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: active
                          ? color.withValues(alpha: isDark ? 0.25 : 0.14)
                          : (isDark ? AppDarkColors.cardSoft : const Color(0xFFF1F5F9)),
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(
                        color: active
                            ? color
                            : (isDark ? AppDarkColors.border : const Color(0xFFE2E8F0)),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            '${idx + 1}. $cleanTitle',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                              color: active
                                  ? (isDark ? Colors.white : (item.isCritical ? const Color(0xFF991B1B) : const Color(0xFF92400E)))
                                  : (isDark ? AppDarkColors.textSecondary : AppColors.textSecondary),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ],
    );
  }
}

class _CompactDisasterFeaturedCard extends StatelessWidget {
  const _CompactDisasterFeaturedCard({
    required this.alert,
    required this.allAlerts,
    required this.timeFormatted,
  });

  final DisasterAlertModel alert;
  final List<DisasterAlertModel> allAlerts;
  final String timeFormatted;

  @override
  Widget build(BuildContext context) {
    final alertColor = alert.severityColor;
    final strings = AppStrings.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final adviceText = alert.safetyAdvice.isNotEmpty ? alert.safetyAdvice : alert.description;

    return Container(
      key: const Key('disaster_featured_compact_card'),
      decoration: BoxDecoration(
        color: isDark ? AppDarkColors.card : AppColors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: alert.isCritical
              ? alertColor.withValues(alpha: isDark ? 0.45 : 0.35)
              : (isDark ? AppDarkColors.border : AppColors.border),
          width: alert.isCritical ? 1.3 : 1.0,
        ),
        boxShadow: isDark
            ? const []
            : [
                BoxShadow(
                  color: alert.isCritical
                      ? alertColor.withValues(alpha: 0.08)
                      : AppColors.shadowSafe,
                  blurRadius: 14,
                  offset: const Offset(0, 5),
                ),
              ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => DisasterAlertDetailSheet.show(
            context,
            alert,
            allAlerts: allAlerts,
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Hàng 1: Thumbnail 64x64 gọn + Badge + Tiêu đề + Thời gian
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: SizedBox(
                        width: 64,
                        height: 64,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Image.network(
                              alert.effectiveImageUrl,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => Container(
                                color: alertColor.withValues(alpha: isDark ? 0.22 : 0.12),
                                child: Icon(alert.categoryIcon, color: alertColor, size: 28),
                              ),
                            ),
                            Positioned(
                              bottom: 4,
                              left: 4,
                              child: Container(
                                padding: const EdgeInsets.all(3),
                                decoration: BoxDecoration(
                                  color: alertColor,
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(alert.categoryIcon, color: Colors.white, size: 11),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: alertColor.withValues(alpha: isDark ? 0.24 : 0.12),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  alert.isCritical
                                      ? strings.text('BÁO ĐỘNG ĐỎ', 'CRITICAL')
                                      : strings.text('CẢNH BÁO', 'WARNING'),
                                  style: TextStyle(
                                    color: isDark ? Colors.white : (alert.isCritical ? const Color(0xFFB91C1C) : const Color(0xFFB45309)),
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              if (alert.distanceKm > 0)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF0284C7).withValues(alpha: isDark ? 0.22 : 0.10),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    '${alert.distanceKm.toStringAsFixed(1)} km',
                                    style: TextStyle(
                                      color: isDark ? const Color(0xFF7DD3FC) : const Color(0xFF0369A1),
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              if (alert.radiusMeters > 0)
                                Text(
                                  alert.radiusMeters < 1000
                                      ? 'R ${alert.radiusMeters}m'
                                      : 'R ${(alert.radiusMeters / 1000).toStringAsFixed(1)}km',
                                  style: TextStyle(
                                    color: isDark ? AppDarkColors.textMuted : AppColors.textMuted,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          Text(
                            alert.title,
                            style: TextStyle(
                              color: isDark ? AppDarkColors.textPrimary : AppColors.textPrimary,
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              height: 1.25,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${strings.text('Thời gian phát lệnh:', 'Broadcast time:')} $timeFormatted',
                            style: TextStyle(
                              fontSize: 10.5,
                              color: isDark ? AppDarkColors.textSecondary : AppColors.textSecondary,
                              fontWeight: FontWeight.w500,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // Địa chỉ gọn
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.location_on_rounded, size: 15, color: alertColor),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        alert.address.isNotEmpty
                            ? alert.address
                            : strings.text('Khu vực cảnh báo diện rộng', 'Wide alert area'),
                        style: TextStyle(
                          fontSize: 12.2,
                          fontWeight: FontWeight.w700,
                          color: isDark ? AppDarkColors.textPrimary : AppColors.textPrimary,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),

                // Khung khuyến cáo siêu gọn (tối đa 2 dòng + lộ trình 1 dòng)
                if (adviceText.isNotEmpty || alert.evacuationRouteTip.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: isDark ? AppDarkColors.surface : const Color(0xFFF6FAF8),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isDark ? AppDarkColors.border : const Color(0xFFDCEAE2),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (adviceText.isNotEmpty)
                          Text(
                            adviceText,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: isDark ? AppDarkColors.textSecondary : AppColors.textPrimary,
                              height: 1.35,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        if (alert.evacuationRouteTip.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            '➔ ${alert.evacuationRouteTip}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: isDark ? const Color(0xFF7DD3FC) : const Color(0xFF0369A1),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 10),

                // Hàng hành động gọn 2 nút
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 38,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: alertColor,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          icon: const Icon(Icons.map_rounded, size: 15),
                          label: Text(
                            strings.text('Xem bản đồ sơ tán', 'Evacuation Map'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                          ),
                          onPressed: () => DisasterAlertDetailSheet.show(
                            context,
                            alert,
                            allAlerts: allAlerts,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      height: 38,
                      child: OutlinedButton.icon(
                        key: const Key('disaster_quick_report_hazard_btn'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: isDark ? AppDarkColors.textPrimary : AppColors.textPrimary,
                          side: BorderSide(color: isDark ? AppDarkColors.border : AppColors.border),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: () => CreateHazardSheet.show(context),
                        icon: const Icon(Icons.add_alert_outlined, size: 15),
                        label: Text(
                          strings.text('Báo điểm', 'Report'),
                          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
