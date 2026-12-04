import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/providers/app_provider.dart';
import '../../../services/api_service.dart';
import '../../../services/watch_sync_manager.dart';

/// Thẻ Gợi ý Chăm sóc Sức khỏe Hàng ngày (ML-3 trên máy chủ) — 100% tiếng Việt thân thiện,
/// tuyệt đối không chứa thuật ngữ chuyên môn / kỹ thuật (không MLP, K-Means, AI model, Z-Score...).
class SmartWellnessInsightCard extends StatefulWidget {
  const SmartWellnessInsightCard({
    super.key,
    this.initialInsight,
    this.onOpenMedication,
    this.onOpenSchedule,
    this.onCheckInNow,
  });

  final Map<String, dynamic>? initialInsight;
  final VoidCallback? onOpenMedication;
  final VoidCallback? onOpenSchedule;
  final VoidCallback? onCheckInNow;

  @override
  State<SmartWellnessInsightCard> createState() =>
      _SmartWellnessInsightCardState();
}

class _SmartWellnessInsightCardState extends State<SmartWellnessInsightCard> {
  Map<String, dynamic>? _insight;
  bool _loading = false;
  bool _dismissed = false;

  @override
  void initState() {
    super.initState();
    _insight = widget.initialInsight;
    if (_insight == null && !WatchSyncManager.kIsTesting) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _fetchInsight());
    }
  }

  Future<void> _fetchInsight() async {
    if (!mounted || _loading) return;
    final user = context.read<AppProvider>().user;
    if (user == null || user.id.trim().isEmpty) return;

    setState(() => _loading = true);
    try {
      final data = await ApiService.instance.fetchWellnessInsight(user.id);
      if (mounted && data != null) {
        setState(() => _insight = data);
      }
    } catch (_) {
      // Im lặng giữ giao diện gọn gàng khi mất mạng
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  void _handleAction(String actionId) {
    switch (actionId) {
      case 'OPEN_MEDICATION':
        if (widget.onOpenMedication != null) {
          widget.onOpenMedication!();
        } else {
          Navigator.pushNamed(context, '/medical');
        }
        break;
      case 'OPEN_SCHEDULE':
        if (widget.onOpenSchedule != null) {
          widget.onOpenSchedule!();
        } else {
          Navigator.pushNamed(context, '/settings');
        }
        break;
      case 'CHECK_IN_NOW':
        if (widget.onCheckInNow != null) {
          widget.onCheckInNow!();
        }
        break;
      default:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_dismissed || _insight == null) {
      return const SizedBox.shrink();
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final riskLevel = (_insight!['riskLevel'] ?? 'STABLE').toString().toUpperCase();
    final title = (_insight!['friendlyTitle'] ??
            'Chăm sóc sức khỏe hôm nay')
        .toString();
    final message = (_insight!['friendlyMessage'] ??
            'Nhịp sinh hoạt mấy ngày qua của bạn rất đều đặn. Tiếp tục giữ gìn sức khỏe nhé!')
        .toString();

    final personaMap = _insight!['personaCluster'] as Map?;
    final personaLabel = (personaMap?['labelVi'] ?? '').toString();
    final recTimes = (personaMap?['recommendedCheckinTimes'] as List? ?? [])
        .map((e) => e.toString())
        .toList();

    final rawActions = (_insight!['friendlyActions'] as List? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();

    final Color accentColor;
    final Color bgColor;
    final IconData leadingIcon;

    if (riskLevel == 'ATTENTION') {
      accentColor = isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706);
      bgColor = isDark
          ? const Color(0xFF2D2212)
          : const Color(0xFFFFFBEB);
      leadingIcon = Icons.favorite_rounded;
    } else if (riskLevel == 'WATCH') {
      accentColor = isDark ? const Color(0xFF93C5FD) : const Color(0xFF2563EB);
      bgColor = isDark
          ? const Color(0xFF17223B)
          : const Color(0xFFEFF6FF);
      leadingIcon = Icons.wb_sunny_rounded;
    } else {
      accentColor = isDark ? const Color(0xFF6EE7B7) : const Color(0xFF059669);
      bgColor = isDark
          ? const Color(0xFF102A22)
          : const Color(0xFFECFDF5);
      leadingIcon = Icons.spa_rounded;
    }

    final borderColor = accentColor.withValues(alpha: isDark ? 0.35 : 0.25);
    final titleColor = isDark ? Colors.white : const Color(0xFF0F172A);
    final bodyColor = isDark ? const Color(0xFFD1D5DB) : const Color(0xFF374151);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(leadingIcon, color: accentColor, size: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: titleColor,
                  ),
                ),
              ),
              IconButton(
                onPressed: () => setState(() => _dismissed = true),
                tooltip: 'Ẩn gợi ý này',
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                padding: EdgeInsets.zero,
                icon: Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: bodyColor.withValues(alpha: 0.7),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            message,
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              color: bodyColor,
            ),
          ),
          if (personaLabel.isNotEmpty || recTimes.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (personaLabel.isNotEmpty)
                  _buildSoftPill(
                    icon: Icons.schedule_rounded,
                    text: personaLabel,
                    accentColor: accentColor,
                    isDark: isDark,
                  ),
                if (recTimes.isNotEmpty)
                  _buildSoftPill(
                    icon: Icons.notifications_active_outlined,
                    text: 'Gợi ý nhắc: ${recTimes.join(' · ')}',
                    accentColor: accentColor,
                    isDark: isDark,
                  ),
              ],
            ),
          ],
          if (rawActions.isNotEmpty && riskLevel != 'STABLE') ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: rawActions.take(2).map((act) {
                final id = (act['id'] ?? '').toString();
                final label = (act['label'] ?? 'Xem thêm').toString();
                return InkWell(
                  onTap: () => _handleAction(id),
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: accentColor.withValues(alpha: isDark ? 0.22 : 0.14),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: accentColor.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: accentColor,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSoftPill({
    required IconData icon,
    required String text,
    required Color accentColor,
    required bool isDark,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.06)
            : Colors.white.withValues(alpha: 0.75),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: accentColor),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: isDark ? const Color(0xFFE5E7EB) : const Color(0xFF0F172A),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
