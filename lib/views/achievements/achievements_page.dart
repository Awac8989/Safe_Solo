import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/app_theme.dart';
import '../../core/providers/app_provider.dart';
import '../../core/widgets/top_toast.dart';
import '../../services/api_service.dart';
import '../emergency/sos_dry_run_drill_sheet.dart';
import '../journey/live_journey_setup_sheet.dart';

/// Nhóm 14A: Trung Tâm Bình An, Lá Chắn Bảo Vệ 0-100%, Báo Cáo Tuần Gia Đình & 10 Huy Hiệu
class AchievementsPage extends StatefulWidget {
  const AchievementsPage({super.key});

  @override
  State<AchievementsPage> createState() => _AchievementsPageState();
}

class _AchievementsPageState extends State<AchievementsPage> {
  Map<String, dynamic>? _digest;
  bool _loading = true;
  bool _sendingDigest = false;

  @override
  void initState() {
    super.initState();
    _loadDigest();
  }

  Future<void> _loadDigest() async {
    final provider = context.read<AppProvider>();
    final userId = provider.user?.id;
    if (userId == null || userId.isEmpty) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final data = await ApiService.instance.getWeeklyDigest(userId);
      if (mounted) {
        setState(() {
          _digest = data;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<Map<String, dynamic>> _fallbackBadges(AppProvider provider) {
    final unlocked = provider.badges.toSet();
    final streak = provider.streak;
    return [
      {
        'id': 'shield100',
        'title': 'Lá Chắn 100%',
        'description': 'Hoàn tất đủ 6 trụ cột an toàn cá nhân',
        'progress': _localReadinessScore(provider),
        'target': 100,
        'unlocked': _localReadinessScore(provider) >= 100,
      },
      {
        'id': 'sos_drill_master',
        'title': 'Bình Tĩnh Ứng Phó',
        'description': 'Hoàn thành Diễn tập SOS An toàn 30 giây',
        'progress': unlocked.contains('sos_drill_master') ? 1 : 0,
        'target': 1,
        'unlocked': unlocked.contains('sos_drill_master'),
      },
      {
        'id': 'streak7',
        'title': 'Nhịp Bình An 7 Ngày',
        'description': 'Duy trì điểm danh đều đặn suốt 1 tuần',
        'progress': streak.clamp(0, 7),
        'target': 7,
        'unlocked': unlocked.contains('streak7') || streak >= 7,
      },
      {
        'id': 'streak30',
        'title': 'Bền Bỉ 30 Ngày',
        'description': 'Một tháng liên tục giữ kết nối bình an',
        'progress': streak.clamp(0, 30),
        'target': 30,
        'unlocked': unlocked.contains('streak30') || streak >= 30,
      },
      {
        'id': 'streak100',
        'title': 'Kiên Trì 100 Lần',
        'description': 'Đạt mốc 100 lượt điểm danh an toàn',
        'progress': streak.clamp(0, 100),
        'target': 100,
        'unlocked': unlocked.contains('streak100') || streak >= 100,
      },
      {
        'id': 'night_guardian',
        'title': 'Đi Đêm An Toàn',
        'description': 'Hoàn thành chuyến đi hộ tống Safe Ride',
        'progress': provider.activeJourney != null ? 1 : 0,
        'target': 1,
        'unlocked': unlocked.contains('night_guardian'),
      },
      {
        'id': 'break_glass_ready',
        'title': 'Thông tin Mở Cửa Khẩn Cấp',
        'description': 'Lưu khóa bảo mật mã cửa & ghi chú thú cưng',
        'progress': 0,
        'target': 1,
        'unlocked': unlocked.contains('break_glass_ready'),
      },
      {
        'id': 'medical',
        'title': 'Hồ Sơ Y Tế 115',
        'description': 'Cập nhật nhóm máu, dị ứng & bệnh nền',
        'progress': unlocked.contains('medical') ? 1 : 0,
        'target': 1,
        'unlocked': unlocked.contains('medical'),
      },
      {
        'id': 'hazard_scout',
        'title': 'Mắt Thần Cộng Đồng',
        'description': 'Báo cáo điểm ngập/ngõ tối giúp mọi người né tránh',
        'progress': 0,
        'target': 3,
        'unlocked': unlocked.contains('hazard_scout'),
      },
      {
        'id': 'automation',
        'title': 'Hiệp Sĩ Cộng Đồng',
        'description': 'Xác minh KYC hoặc hỗ trợ cứu hộ thực tế',
        'progress': provider.isKycVerified ? 1 : 0,
        'target': 1,
        'unlocked': unlocked.contains('automation') || provider.isKycVerified,
      },
    ];
  }

  int _localReadinessScore(AppProvider provider) {
    int score = 15; // Dead-man mặc định
    if ((provider.user?.emergencyContacts.isNotEmpty ?? false)) score += 20;
    if (provider.medical.bloodType.isNotEmpty) score += 20;
    if (provider.badges.contains('sos_drill_master')) score += 15;
    return score.clamp(0, 100);
  }

  List<Map<String, dynamic>> _fallbackChecklist(AppProvider provider) {
    final hasContacts = provider.user?.emergencyContacts.isNotEmpty ?? false;
    final hasMed = provider.medical.bloodType.isNotEmpty;
    final hasDrill = provider.badges.contains('sos_drill_master');
    return [
      {
        'key': 'medical_ice',
        'title': 'Hồ sơ Y tế 115 (Nhóm máu & Dị ứng)',
        'points': 20,
        'completed': hasMed,
        'actionRoute': '/medical',
      },
      {
        'key': 'guardian_circle',
        'title': 'Thêm & Mời Người bảo hộ xác nhận',
        'points': 20,
        'completed': hasContacts,
        'actionRoute': '/network',
      },
      {
        'key': 'break_glass_vault',
        'title': 'Thông tin mở cửa khẩn cấp & Thú cưng',
        'points': 20,
        'completed': false,
        'actionRoute': '/vault',
      },
      {
        'key': 'persona_deadman',
        'title': 'Gói bảo vệ & Lịch điểm danh bình an',
        'points': 15,
        'completed': true,
        'actionRoute': '/settings',
      },
      {
        'key': 'sos_drill',
        'title': 'Diễn tập SOS An toàn 30 giây (Không báo động thật)',
        'points': 15,
        'completed': hasDrill,
        'actionRoute': 'DRILL_MODAL',
      },
      {
        'key': 'favorite_route_or_watch',
        'title': 'Lối về quen thuộc 1 chạm hoặc Đồng hồ thông minh',
        'points': 10,
        'completed': false,
        'actionRoute': '/live-journey-setup',
      },
    ];
  }

  IconData _iconForBadge(String id) {
    switch (id) {
      case 'shield100':
        return Icons.verified_user_rounded;
      case 'sos_drill_master':
        return Icons.health_and_safety_rounded;
      case 'streak7':
        return Icons.favorite_rounded;
      case 'streak30':
        return Icons.shield_rounded;
      case 'streak100':
        return Icons.local_fire_department_rounded;
      case 'night_guardian':
        return Icons.nightlight_round;
      case 'break_glass_ready':
        return Icons.key_rounded;
      case 'medical':
        return Icons.medical_services_rounded;
      case 'hazard_scout':
        return Icons.radar_rounded;
      default:
        return Icons.workspace_premium_rounded;
    }
  }

  Future<void> _handleChecklistAction(String route) async {
    if (route == 'DRILL_MODAL') {
      final done = await SosDryRunDrillSheet.show(context);
      if (done == true && mounted) {
        await _loadDigest();
      }
      return;
    }
    if (route == '/live-journey-setup') {
      await LiveJourneySetupSheet.show(context);
      if (mounted) await _loadDigest();
      return;
    }
    await Navigator.pushNamed(context, route);
    if (mounted) await _loadDigest();
  }

  Future<void> _sendWeeklyDigestTelegram(String shareMessage) async {
    final userId = context.read<AppProvider>().user?.id;
    setState(() => _sendingDigest = true);
    try {
      if (userId != null && userId.isNotEmpty) {
        await ApiService.instance.sendWeeklyDigestTelegram(userId, customMessage: shareMessage);
      }
      if (mounted) {
        TopToast.show(context, message: '💚 Đã gửi Báo Cáo Tuần Bình An tới Người Bảo Hộ!');
      }
    } catch (_) {
      Clipboard.setData(ClipboardData(text: shareMessage));
      if (mounted) {
        TopToast.show(context, message: 'Đã sao chép Báo Cáo Tuần Bình An để gửi Bố/Mẹ!');
      }
    } finally {
      if (mounted) setState(() => _sendingDigest = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    final readiness = _digest?['readiness'] as Map<String, dynamic>?;
    final score = (readiness?['score'] as num?)?.toInt() ?? _localReadinessScore(provider);
    final checklist = (readiness?['items'] as List<dynamic>?)
            ?.map((e) => Map<String, dynamic>.from(e as Map))
            .toList() ??
        _fallbackChecklist(provider);
    final badges = (_digest?['badgeProgress'] as List<dynamic>?)
            ?.map((e) => Map<String, dynamic>.from(e as Map))
            .toList() ??
        _fallbackBadges(provider);

    final streakDays = (_digest?['streakDays'] as num?)?.toInt() ?? provider.streak;
    final shieldLeft = (_digest?['streakShieldsRemaining'] as num?)?.toInt() ?? 1;
    final checkIns7d = (_digest?['checkIns7d'] as num?)?.toInt() ?? provider.streak.clamp(1, 7);
    final journeys7d = (_digest?['safeJourneysCompleted7d'] as num?)?.toInt() ?? 0;
    final avgHr = (_digest?['avgHeartRate7d'] as num?)?.toInt() ?? 74;
    final shareMessage = (_digest?['shareableFamilyMessage'] as String?) ??
        '💚 Báo Cáo Tuần Bình An — SafeSolo\n'
            '• ${provider.user?.name ?? 'Con'} vẫn an toàn & ổn định trong 7 ngày qua.\n'
            '• Điểm danh an toàn: $checkIns7d lượt (Chuỗi $streakDays ngày)\n'
            '• Chỉ số lá chắn bảo vệ: $score%\n'
            'Cả nhà yên tâm nhé! 🛡️';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Nhật Ký Bình An & Thành Tựu'),
        actions: [
          IconButton(
            tooltip: 'Diễn tập SOS 30s',
            icon: const Icon(Icons.health_and_safety_outlined),
            onPressed: () => _handleChecklistAction('DRILL_MODAL'),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadDigest,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            // 1. Vòng tròn Chỉ Số Sẵn Sàng Bảo Vệ (Safety Readiness 0-100%)
            Container(
              key: const Key('achievements_readiness_card'),
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                gradient: score >= 90 ? AppColors.safeGradient : AppColors.backgroundGradient,
                color: AppColors.card,
                borderRadius: BorderRadius.circular(AppRadius.xl),
                border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
                boxShadow: AppShadows.card,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      SizedBox(
                        width: 68,
                        height: 68,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            CircularProgressIndicator(
                              value: (score / 100).clamp(0.0, 1.0),
                              strokeWidth: 7,
                              backgroundColor: AppColors.border,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                score >= 90 ? Colors.white : AppColors.primary,
                              ),
                            ),
                            Center(
                              child: Text(
                                '$score%',
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w900,
                                  color: score >= 90 ? Colors.white : AppColors.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Chỉ Số Sẵn Sàng Bảo Vệ',
                              style: AppTextStyles.title.copyWith(
                                color: score >= 90 ? Colors.white : AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              score >= 100
                                  ? 'Tuyệt vời! Mọi lớp lá chắn cứu hộ của bạn đã sẵn sàng 100%.'
                                  : 'Hoàn tất các mục bên dưới để đạt Lá Chắn 100% cho người sống 1 mình.',
                              style: AppTextStyles.caption.copyWith(
                                color: score >= 90 ? Colors.white.withValues(alpha: 0.9) : AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  ...checklist.map((item) {
                    final done = item['completed'] == true;
                    final pts = (item['points'] as num?)?.toInt() ?? 10;
                    final route = (item['actionRoute'] ?? '/settings').toString();
                    return InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => _handleChecklistAction(route),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            Icon(
                              done ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                              size: 20,
                              color: done
                                  ? (score >= 90 ? Colors.white : AppColors.success)
                                  : (score >= 90 ? Colors.white70 : AppColors.textMuted),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                (item['title'] ?? '').toString(),
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: score >= 90 ? Colors.white : AppColors.textPrimary,
                                  decoration: done ? TextDecoration.lineThrough : null,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: done
                                    ? AppColors.success.withValues(alpha: 0.15)
                                    : AppColors.primary.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                done ? 'Xong' : '+$pts%',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: done ? AppColors.success : AppColors.primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // 2. Thẻ Chuỗi Bình An & Báo Cáo Tuần Cho Gia Đình
            Container(
              key: const Key('weekly_family_digest_card'),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Theme.of(context).brightness == Brightness.dark ? AppDarkColors.card : AppColors.card,
                borderRadius: BorderRadius.circular(AppRadius.xl),
                border: Border.all(
                  color: Theme.of(context).brightness == Brightness.dark ? AppDarkColors.border : AppColors.border,
                ),
                boxShadow: Theme.of(context).brightness == Brightness.dark ? const [] : AppShadows.card,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.family_restroom_rounded, color: AppColors.primary, size: 22),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Báo Cáo Tuần Bình An Cho Gia Đình',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppTheme.textPrimary(context)),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '🛡️ Khiên chuỗi: $shieldLeft/1',
                          style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Color(0xFFB45309)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      _DigestStatPill(label: 'Điểm danh 7 ngày', value: '$checkIns7d lượt', color: AppColors.primary),
                      const SizedBox(width: 8),
                      _DigestStatPill(label: 'Chuyến đi đêm', value: '$journeys7d chuyến', color: Colors.indigo),
                      const SizedBox(width: 8),
                      _DigestStatPill(label: 'Nhịp tim TB', value: '$avgHr BPM', color: AppColors.success),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          key: const Key('send_weekly_digest_telegram_btn'),
                          onPressed: _sendingDigest ? null : () => _sendWeeklyDigestTelegram(shareMessage),
                          icon: const Icon(Icons.send_rounded, size: 16),
                          label: Text(
                            _sendingDigest ? 'Đang gửi...' : 'Gửi Bố/Mẹ (Telegram)',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        key: const Key('copy_weekly_digest_btn'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppTheme.textPrimary(context),
                        ),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: shareMessage));
                          TopToast.show(context, message: 'Đã sao chép Báo Cáo Tuần Bình An để dán vào Zalo!');
                        },
                        icon: const Icon(Icons.copy_rounded, size: 16),
                        label: const Text('Zalo'),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    '10 Huy Hiệu Thực Chiến',
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.title,
                  ),
                ),
                const SizedBox(width: 8),
                if (_loading)
                  const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                else
                  Text(
                    'Đã mở ${badges.where((b) => b['unlocked'] == true).length}/${badges.length}',
                    style: AppTextStyles.caption.copyWith(color: AppColors.primary, fontWeight: FontWeight.w700),
                  ),
              ],
            ),
            const SizedBox(height: 12),

            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: badges.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 0.86,
              ),
              itemBuilder: (context, index) {
                final isDark = Theme.of(context).brightness == Brightness.dark;
                final badge = badges[index];
                final id = (badge['id'] ?? '').toString();
                final title = (badge['title'] ?? '').toString();
                final desc = (badge['description'] ?? '').toString();
                final unlocked = badge['unlocked'] == true;
                final progress = (badge['progress'] as num?)?.toInt() ?? 0;
                final target = ((badge['target'] as num?)?.toInt() ?? 1).clamp(1, 999);
                final ratio = (progress / target).clamp(0.0, 1.0);

                return Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: isDark ? AppDarkColors.card : AppColors.card,
                    borderRadius: BorderRadius.circular(AppRadius.xl),
                    boxShadow: unlocked ? AppShadows.safe : AppShadows.card,
                    border: Border.all(
                      color: unlocked
                          ? AppColors.primary.withValues(alpha: 0.45)
                          : (isDark ? AppDarkColors.border : AppColors.border),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              gradient: unlocked
                                  ? AppColors.safeGradient
                                  : (isDark ? AppDarkColors.backgroundGradient : AppColors.backgroundGradient),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Icon(
                              _iconForBadge(id),
                              color: unlocked ? Colors.white : AppTextStyles.textMuted(context),
                              size: 22,
                            ),
                          ),
                          if (unlocked)
                            const Icon(Icons.verified_rounded, color: AppColors.success, size: 20),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.bodyStrong.copyWith(
                          fontSize: 13.5,
                          color: AppTextStyles.textPrimary(context),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Expanded(
                        child: Text(
                          desc,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.caption.copyWith(
                            fontSize: 12,
                            color: AppTextStyles.textSecondary(context),
                          ),
                        ),
                      ),
                      LinearProgressIndicator(
                        value: ratio,
                        minHeight: 5,
                        borderRadius: BorderRadius.circular(999),
                        backgroundColor: isDark ? AppDarkColors.border : AppColors.border,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          unlocked ? AppColors.success : AppColors.primary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        unlocked ? 'Đã mở khóa ($progress/$target)' : 'Tiến độ: $progress/$target',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: unlocked ? AppColors.success : AppTextStyles.textMuted(context),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _DigestStatPill extends StatelessWidget {
  const _DigestStatPill({required this.label, required this.value, required this.color});

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.2)),
        ),
        child: Column(
          children: [
            Text(value, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: color)),
            const SizedBox(height: 2),
            Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: AppTextStyles.textSecondary(context)),
            ),
          ],
        ),
      ),
    );
  }
}
