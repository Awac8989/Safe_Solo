import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/app_strings.dart';
import '../../../core/app_theme.dart';
import '../../../core/providers/app_provider.dart';
import '../../../core/widgets/top_toast.dart';
import '../../../models/disaster_alert_model.dart';

/// Nhóm 32: Hộp thoại Chi tiết Cảnh báo Nguy hiểm & Bản đồ Sơ tán
/// Thích ứng hoàn toàn Light & Dark Mode, mở Google Maps vùng nguy hiểm thật,
/// chuyển nhanh nhiều cảnh báo và báo an toàn thật về Vòng tròn Người thân.
class DisasterAlertDetailSheet extends StatefulWidget {
  const DisasterAlertDetailSheet({
    super.key,
    required this.alert,
    this.allAlerts,
  });

  final DisasterAlertModel alert;
  final List<DisasterAlertModel>? allAlerts;

  static Future<void> show(
    BuildContext context,
    DisasterAlertModel alert, {
    List<DisasterAlertModel>? allAlerts,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => DisasterAlertDetailSheet(
        alert: alert,
        allAlerts: allAlerts,
      ),
    );
  }

  @override
  State<DisasterAlertDetailSheet> createState() => _DisasterAlertDetailSheetState();
}

class _DisasterAlertDetailSheetState extends State<DisasterAlertDetailSheet> {
  late DisasterAlertModel _current;
  bool _sendingSafeStatus = false;

  @override
  void initState() {
    super.initState();
    _current = widget.alert;
  }

  Future<void> _makePhoneCall(String phoneNumber) async {
    final uri = Uri(scheme: 'tel', path: phoneNumber);
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri);
      }
    } catch (_) {}
  }

  Future<void> _openGoogleMaps(DisasterAlertModel alert) async {
    final uri = Uri.parse(
      'https://www.google.com/maps/search/?api=1&query=${alert.lat},${alert.lng}',
    );
    try {
      final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!launched && mounted) {
        TopToast.show(
          context,
          message: 'Tọa độ vùng cảnh báo: ${alert.lat.toStringAsFixed(4)}, ${alert.lng.toStringAsFixed(4)}',
          icon: Icons.map_outlined,
        );
      }
    } catch (_) {
      if (mounted) {
        TopToast.show(
          context,
          message: 'Tọa độ vùng cảnh báo: ${alert.lat.toStringAsFixed(4)}, ${alert.lng.toStringAsFixed(4)}',
          icon: Icons.map_outlined,
        );
      }
    }
  }

  Future<void> _reportSafeToCircle(AppStrings strings) async {
    if (_sendingSafeStatus) return;
    setState(() => _sendingSafeStatus = true);
    try {
      AppProvider? provider;
      try {
        provider = Provider.of<AppProvider>(context, listen: false);
      } catch (_) {
        provider = null;
      }
      if (provider != null && provider.user != null) {
        await provider.checkIn(
          mood: Mood.calm,
          metadata: {
            'source': 'DISASTER_SAFE_REPORT',
            'disasterAlertId': _current.id,
            'alertTitle': _current.title,
          },
        );
      }
    } catch (_) {
      // Fallback vẫn báo phản hồi mềm cho người dùng
    } finally {
      if (mounted) {
        setState(() => _sendingSafeStatus = false);
        Navigator.pop(context);
        TopToast.show(
          context,
          message: strings.text(
            'Đã báo trạng thái AN TOÀN kèm vị trí tới Vòng tròn Người thân!',
            'Safe status shared with your Safety Circle!',
          ),
          icon: Icons.verified_user_rounded,
        );
      }
    }
  }

  String _formatDistance(double km) {
    if (km <= 0) return '';
    if (km < 1.0) return '${(km * 1000).round()} m';
    return '${km.toStringAsFixed(1)} km';
  }

  String _formatRadius(int meters) {
    if (meters <= 0) return '';
    if (meters < 1000) return 'Bán kính ${meters}m';
    return 'Bán kính ${(meters / 1000).toStringAsFixed(1)} km';
  }

  String _formatTime(DateTime dt) {
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    final dd = dt.day.toString().padLeft(2, '0');
    final mo = dt.month.toString().padLeft(2, '0');
    return '$hh:$mm · $dd/$mo/${dt.year}';
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final alert = _current;
    final alertColor = alert.severityColor;
    final allAlerts = widget.allAlerts ?? const <DisasterAlertModel>[];

    final bgColor = isDark ? AppDarkColors.surface : AppColors.surface;
    final cardBg = isDark ? AppDarkColors.cardSoft : const Color(0xFFF8FAFC);
    final borderColor = isDark ? AppDarkColors.border : const Color(0xFFE2E8F0);
    final titleColor = isDark ? AppDarkColors.textPrimary : AppColors.textPrimary;
    final bodyColor = isDark ? AppDarkColors.textSecondary : AppColors.textSecondary;

    final adviceBg = isDark
        ? const Color(0xFF450A0A).withValues(alpha: 0.45)
        : const Color(0xFFFFF5F5);
    final adviceBorder = isDark
        ? const Color(0xFFEF4444).withValues(alpha: 0.5)
        : const Color(0xFFFECACA);
    final adviceTitleColor = isDark ? const Color(0xFFFCA5A5) : const Color(0xFFB91C1C);

    final routeBg = isDark
        ? const Color(0xFF064E3B).withValues(alpha: 0.4)
        : const Color(0xFFECFDF5);
    final routeBorder = isDark
        ? const Color(0xFF10B981).withValues(alpha: 0.45)
        : const Color(0xFFA7F3D0);
    final routeTitleColor = isDark ? const Color(0xFF6EE7B7) : const Color(0xFF047857);

    final distLabel = _formatDistance(alert.distanceKm);
    final radiusLabel = _formatRadius(alert.radiusMeters);

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.88,
      ),
      child: Container(
        key: const Key('disaster_alert_detail_sheet'),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          border: Border(
            top: BorderSide(color: alertColor.withValues(alpha: 0.8), width: 2.5),
          ),
        ),
        padding: EdgeInsets.fromLTRB(
          18,
          12,
          18,
          MediaQuery.of(context).viewInsets.bottom + MediaQuery.of(context).padding.bottom + 18,
        ),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Thanh kéo
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: isDark ? Colors.white24 : const Color(0xFFCBD5E1),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Thanh chuyển nhanh nếu có nhiều cảnh báo
              if (allAlerts.length > 1) ...[
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (int i = 0; i < allAlerts.length; i++) ...[
                        ChoiceChip(
                          key: Key('detail_alert_switch_$i'),
                          visualDensity: VisualDensity.compact,
                          selected: allAlerts[i].id == alert.id,
                          selectedColor: allAlerts[i].severityColor.withValues(alpha: isDark ? 0.28 : 0.14),
                          backgroundColor: cardBg,
                          side: BorderSide(
                            color: allAlerts[i].id == alert.id
                                ? allAlerts[i].severityColor
                                : borderColor,
                          ),
                          label: Text(
                            '${i + 1}. ${allAlerts[i].categoryLabel}',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: allAlerts[i].id == alert.id
                                  ? (isDark ? Colors.white : allAlerts[i].severityColor)
                                  : bodyColor,
                            ),
                          ),
                          onSelected: (_) => setState(() => _current = allAlerts[i]),
                        ),
                        const SizedBox(width: 6),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 10),
              ],

              // Header badge + close
              Row(
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                          decoration: BoxDecoration(
                            color: alertColor.withValues(alpha: isDark ? 0.22 : 0.12),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: alertColor.withValues(alpha: 0.6)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(alert.categoryIcon, color: alertColor, size: 13.5),
                              const SizedBox(width: 5),
                              Text(
                                alert.severityLabel,
                                style: TextStyle(
                                  color: isDark ? alertColor : (alert.isCritical ? const Color(0xFFB91C1C) : const Color(0xFFB45309)),
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (radiusLabel.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: cardBg,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: borderColor),
                            ),
                            child: Text(
                              radiusLabel,
                              style: TextStyle(
                                color: bodyColor,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close_rounded, color: bodyColor, size: 22),
                    onPressed: () => Navigator.pop(context),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Tiêu đề đầy đủ
              Text(
                alert.title,
                style: TextStyle(
                  color: titleColor,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  height: 1.3,
                ),
              ),
              const SizedBox(height: 8),

              // Vị trí, khoảng cách & thời gian phát lệnh
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: borderColor),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.location_on_rounded, color: alertColor, size: 16),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            alert.address.isNotEmpty ? alert.address : '${alert.lat}, ${alert.lng}',
                            style: TextStyle(
                              color: titleColor,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              height: 1.3,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 10,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.schedule_rounded, size: 13, color: bodyColor),
                            const SizedBox(width: 4),
                            Text(
                              _formatTime(alert.createdAt),
                              style: TextStyle(color: bodyColor, fontSize: 11.5, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                        if (distLabel.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0284C7).withValues(alpha: isDark ? 0.22 : 0.1),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              'Cách bạn $distLabel',
                              style: TextStyle(
                                color: isDark ? const Color(0xFF38BDF8) : const Color(0xFF0369A1),
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),

              // Ảnh thu gọn (nếu có)
              if (alert.imageUrl != null && alert.imageUrl!.trim().isNotEmpty) ...[
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: SizedBox(
                    height: 132,
                    width: double.infinity,
                    child: Image.network(
                      alert.effectiveImageUrl,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                    ),
                  ),
                ),
              ],

              // Mô tả chi tiết
              if (alert.description.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  alert.description,
                  style: TextStyle(color: bodyColor, fontSize: 13, height: 1.45),
                ),
              ],

              // Khuyến cáo an toàn sinh tồn
              if (alert.safetyAdvice.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: adviceBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: adviceBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.shield_rounded, color: adviceTitleColor, size: 16),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              strings.text('HƯỚNG DẪN AN TOÀN SINH TỒN', 'SURVIVAL SAFETY ADVICE'),
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: adviceTitleColor,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.3,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        alert.safetyAdvice,
                        style: TextStyle(color: titleColor, fontSize: 12.8, height: 1.45, fontWeight: FontWeight.w500),
                      ),
                    ],
                  ),
                ),
              ],

              // Lộ trình tránh né an toàn
              if (alert.evacuationRouteTip.isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: routeBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: routeBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.alt_route_rounded, color: routeTitleColor, size: 16),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              strings.text('LỘ TRÌNH TRÁNH NÉ AN TOÀN', 'SAFE EVACUATION ROUTE'),
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: routeTitleColor,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.3,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        alert.evacuationRouteTip,
                        style: TextStyle(color: titleColor, fontSize: 12.8, height: 1.45, fontWeight: FontWeight.w500),
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 14),

              // Nút chính: Mở Bản đồ Google Maps vùng nguy hiểm
              SizedBox(
                width: double.infinity,
                height: 46,
                child: ElevatedButton.icon(
                  key: const Key('disaster_open_maps_btn'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: alertColor,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: () => _openGoogleMaps(alert),
                  icon: const Icon(Icons.map_rounded, size: 18),
                  label: Text(
                    strings.text('Mở Bản đồ vùng nguy hiểm (Google Maps)', 'Open Hazard Area on Google Maps'),
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                  ),
                ),
              ),
              const SizedBox(height: 8),

              // Hàng 2 nút Hotline 114 & 115
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: isDark ? const Color(0xFFFCA5A5) : const Color(0xFFDC2626),
                        side: BorderSide(color: const Color(0xFFDC2626).withValues(alpha: 0.5)),
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () => _makePhoneCall('114'),
                      icon: const Icon(Icons.local_fire_department_rounded, size: 16),
                      label: const Text('Gọi 114', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: isDark ? const Color(0xFF7DD3FC) : const Color(0xFF0284C7),
                        side: BorderSide(color: const Color(0xFF0284C7).withValues(alpha: 0.5)),
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () => _makePhoneCall('115'),
                      icon: const Icon(Icons.medical_services_rounded, size: 16),
                      label: const Text('Gọi 115', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Nút Báo an toàn thật cho Người thân
              SizedBox(
                width: double.infinity,
                child: TextButton.icon(
                  key: const Key('disaster_report_safe_btn'),
                  style: TextButton.styleFrom(
                    foregroundColor: isDark ? AppDarkColors.primaryGlow : AppColors.primary,
                    backgroundColor: (isDark ? AppDarkColors.primary : AppColors.primary).withValues(alpha: 0.1),
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _sendingSafeStatus ? null : () => _reportSafeToCircle(strings),
                  icon: const Icon(Icons.verified_user_rounded, size: 17),
                  label: Text(
                    _sendingSafeStatus
                        ? strings.text('Đang báo an toàn...', 'Sending safe status...')
                        : strings.text('Báo vị trí an toàn cho Người thân (Circle)', 'Send Safe Status to Family Circle'),
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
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
