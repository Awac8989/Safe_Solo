import 'package:flutter/material.dart';

import '../../../core/app_theme.dart';
import '../../../models/disaster_alert_model.dart';
import 'disaster_alert_detail_sheet.dart';

/// Nhóm 32: Compact Alert Pill Banner đầu Trang chủ
/// Thích ứng hoàn toàn Light & Dark Mode, bố cục thoáng 2 dòng không cắt cụt tiêu đề,
/// kèm pill khoảng cách và badge "+N khác" dẫn tới Trung tâm Cảnh báo Radar.
class DisasterAlertCard extends StatefulWidget {
  const DisasterAlertCard({
    super.key,
    required this.alerts,
  });

  final List<DisasterAlertModel> alerts;

  @override
  State<DisasterAlertCard> createState() => _DisasterAlertCardState();
}

class _DisasterAlertCardState extends State<DisasterAlertCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat(reverse: true);

  late final Animation<double> _pulseAnimation = Tween<double>(begin: 0.75, end: 1.15).animate(
    CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
  );

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  String _formatDistance(double km) {
    if (km <= 0) return '';
    if (km < 1.0) return '${(km * 1000).round()} m';
    return '${km.toStringAsFixed(1)} km';
  }

  @override
  Widget build(BuildContext context) {
    if (widget.alerts.isEmpty) return const SizedBox.shrink();

    final alert = widget.alerts.first;
    final extraCount = widget.alerts.length - 1;
    final isCritical = alert.isCritical;
    final alertColor = alert.severityColor;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final cardBg = isDark
        ? (isCritical ? const Color(0xFF1E1216) : const Color(0xFF1F1910))
        : (isCritical ? const Color(0xFFFFF5F5) : const Color(0xFFFFFBEB));
    final borderColor = isDark
        ? alertColor.withValues(alpha: 0.45)
        : (isCritical ? const Color(0xFFFECACA) : const Color(0xFFFDE68A));
    final titleColor = isDark
        ? Colors.white
        : (isCritical ? const Color(0xFF991B1B) : const Color(0xFF92400E));
    final subColor = isDark
        ? AppDarkColors.textSecondary
        : const Color(0xFF64748B);

    final distLabel = _formatDistance(alert.distanceKm);
    final subtitle = alert.address.isNotEmpty
        ? alert.address
        : (alert.safetyAdvice.isNotEmpty ? alert.safetyAdvice : alert.description);

    return Container(
      key: const Key('disaster_alert_compact_banner'),
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderColor, width: 1.2),
        boxShadow: isDark
            ? const []
            : [
                BoxShadow(
                  color: alertColor.withValues(alpha: 0.10),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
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
            allAlerts: widget.alerts,
          ),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Thanh nhấn màu trái tinh tế 4px
                Container(width: 4, color: alertColor),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        // Icon tròn mềm gọn 36x36
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: alertColor.withValues(alpha: isDark ? 0.20 : 0.12),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(alert.categoryIcon, color: alertColor, size: 18),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // Hàng 1: Badge nguồn + Khoảng cách + "+N khác"
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      ScaleTransition(
                                        scale: _pulseAnimation,
                                        child: Container(
                                          width: 7,
                                          height: 7,
                                          decoration: BoxDecoration(
                                            color: alertColor,
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 5),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                        decoration: BoxDecoration(
                                          color: alertColor.withValues(alpha: isDark ? 0.25 : 0.14),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          'ADMIN 115/114',
                                          style: TextStyle(
                                            color: isDark ? Colors.white : alertColor,
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: 0.2,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (distLabel.isNotEmpty)
                                    Text(
                                      '· $distLabel',
                                      style: TextStyle(
                                        color: isDark ? const Color(0xFF7DD3FC) : const Color(0xFF0369A1),
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  if (extraCount > 0)
                                    InkWell(
                                      key: const Key('disaster_banner_more_pill'),
                                      borderRadius: BorderRadius.circular(99),
                                      onTap: () => Navigator.pushNamed(context, '/hazard-feed'),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                        decoration: BoxDecoration(
                                          color: isDark ? Colors.white12 : Colors.black.withValues(alpha: 0.06),
                                          borderRadius: BorderRadius.circular(99),
                                        ),
                                        child: Text(
                                          '+$extraCount khác',
                                          style: TextStyle(
                                            color: isDark ? Colors.white70 : titleColor,
                                            fontSize: 10,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              // Hàng 2: Tiêu đề đủ 2 dòng không cắt cụt khó chịu
                              Text(
                                alert.title,
                                style: TextStyle(
                                  color: titleColor,
                                  fontSize: 13.2,
                                  fontWeight: FontWeight.w800,
                                  height: 1.25,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              if (subtitle.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  subtitle,
                                  style: TextStyle(color: subColor, fontSize: 11.5, height: 1.25),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: alertColor.withValues(alpha: isDark ? 0.25 : 0.14),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.chevron_right_rounded,
                            color: alertColor,
                            size: 20,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
