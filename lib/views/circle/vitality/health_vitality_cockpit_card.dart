import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/app_theme.dart';
import '../../../core/providers/app_provider.dart';
import '../../../services/pedometer_service.dart';
import '../../../services/solo_health_guardian_service.dart';
import '../../../services/vitality_arena_service.dart';
import '../../../services/watch_sync_manager.dart';
import '../../../services/wear_os_service.dart';

/// Nhóm 51: Buồng lái Sức khỏe Cao cấp kiểu Samsung Health × Xiaomi Mi Fitness
/// gồm Điểm Năng lượng (0–100), 3 Vòng Hoạt động Cầu vồng (CustomPainter + RepaintBoundary),
/// Biểu đồ cột bước chân 24h và nút Chạy bộ trực tiếp.
class HealthVitalityCockpitCard extends StatelessWidget {
  const HealthVitalityCockpitCard({
    super.key,
    required this.onStartRun,
    required this.onShareVitality,
  });

  final VoidCallback onStartRun;
  final VoidCallback onShareVitality;

  Future<void> _showStepGoalSheet(BuildContext context, PedometerService pedo, String? userId) async {
    const presets = [3000, 6000, 8000, 10000, 12000, 15000, 20000];
    int selected = pedo.dailyGoal;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Theme.of(context).brightness == Brightness.dark
          ? AppDarkColors.surface
          : AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Mục tiêu bước chân mỗi ngày',
                  style: AppTextStyles.h3.copyWith(color: AppTheme.textPrimary(ctx)),
                ),
                const SizedBox(height: 6),
                Text(
                  'Chọn mục tiêu phù hợp thể trạng — tự động đồng bộ Samsung Galaxy Watch 5.',
                  style: AppTextStyles.caption.copyWith(color: AppTheme.textSecondary(ctx)),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: presets.map((g) {
                    final active = selected == g;
                    return ChoiceChip(
                      label: Text('${(g / 1000).toStringAsFixed(0)}.000 bước'),
                      selected: active,
                      selectedColor: AppColors.primary,
                      labelStyle: TextStyle(
                        color: active ? Colors.white : AppTheme.textPrimary(ctx),
                        fontWeight: FontWeight.w700,
                      ),
                      onSelected: (_) => setModalState(() => selected = g),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    onPressed: () {
                      pedo.setDailyGoal(selected, syncToWatch: true, userId: userId);
                      Navigator.of(ctx).pop();
                    },
                    child: const Text('Lưu mục tiêu', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return AnimatedBuilder(
      animation: Listenable.merge([
        PedometerService.instance,
        VitalityArenaService.instance,
        WearOsService.instance,
        WatchSyncManager.instance,
      ]),
      builder: (context, _) {
        final pedo = PedometerService.instance;
        final vitSvc = VitalityArenaService.instance;
        final watchConnected = WatchSyncManager.instance.isConnected;
        final hr = watchConnected ? WearOsService.instance.heartRate : 0;
        final spo2 = watchConnected ? WearOsService.instance.spO2 : 0;

        final steps = math.max(provider.stepsToday, pedo.steps);
        final stepGoal = pedo.dailyGoal;
        final calories = pedo.caloriesBurned > 0
            ? pedo.caloriesBurned
            : provider.caloriesBurnedToday.round();
        final distanceKm = pedo.distanceKm > 0 ? pedo.distanceKm : (steps * 0.00072);

        final meds = SoloHealthGuardianService.instance.medications;
        final takenMeds = meds.where((m) => m.takenToday).length;
        final medRatio = meds.isEmpty ? 1.0 : takenMeds / meds.length;

        final checkedInToday = provider.lastCheckIn > 0 &&
            DateTime.fromMillisecondsSinceEpoch(provider.lastCheckIn)
                    .toLocal()
                    .day ==
                DateTime.now().day;

        final breakdown = vitSvc.computeVitalityBreakdown(
          steps: steps,
          stepGoal: stepGoal,
          checkedInToday: checkedInToday,
          streakDays: provider.streak,
          medAdherenceRatio: medRatio,
          nightShieldActive: provider.isNightShieldActive,
          watchConnected: watchConnected,
          heartRate: hr,
          spO2: spo2,
        );

        final stepPct = (steps / math.max(1000, stepGoal)).clamp(0.0, 1.0);
        final kcalPct = (calories / 350.0).clamp(0.0, 1.0);
        final distPct = (distanceKm / 5.0).clamp(0.0, 1.0);

        final cardBg = isDark ? const Color(0xFF151C28) : Colors.white;
        final borderCol = isDark ? const Color(0xFF263244) : const Color(0xFFE2E8F0);
        final textPri = AppTheme.textPrimary(context);
        final textSec = AppTheme.textSecondary(context);

        final scoreColor = breakdown.totalScore >= 80
            ? const Color(0xFF10B981)
            : (breakdown.totalScore >= 55 ? const Color(0xFFF97316) : const Color(0xFF0EA5E9));

        return Container(
          key: const Key('vitality_cockpit_card'),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: borderCol),
            boxShadow: isDark
                ? const []
                : [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.04),
                      blurRadius: 14,
                      offset: const Offset(0, 6),
                    ),
                  ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Top header: Samsung Health Energy Score badge
              Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: scoreColor.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.bolt_rounded, size: 15, color: scoreColor),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                'Năng lượng ${breakdown.totalScore}/100 · ${breakdown.gradeLabel}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: scoreColor,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  InkWell(
                    key: const Key('vitality_edit_step_goal_btn'),
                    onTap: () => _showStepGoalSheet(context, pedo, provider.user?.id),
                    borderRadius: BorderRadius.circular(10),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.tune_rounded, size: 15, color: AppColors.primary),
                          const SizedBox(width: 3),
                          Text(
                            'Mục tiêu',
                            style: TextStyle(
                              color: AppColors.primary,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Center: Xiaomi Mi Fitness Rainbow Rings + 3 Metric Columns
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  RepaintBoundary(
                    child: SizedBox(
                      width: 112,
                      height: 112,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          CustomPaint(
                            size: const Size(112, 112),
                            painter: _VitalityRainbowRingsPainter(
                              stepProgress: stepPct,
                              calorieProgress: kcalPct,
                              distanceProgress: distPct,
                              isDark: isDark,
                            ),
                          ),
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '${breakdown.totalScore}',
                                style: TextStyle(
                                  color: textPri,
                                  fontSize: 24,
                                  fontWeight: FontWeight.w900,
                                  height: 1.0,
                                ),
                              ),
                              Text(
                                'điểm',
                                style: TextStyle(
                                  color: textSec,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _RingStatLine(
                          color: const Color(0xFF10B981),
                          label: 'Bước chân',
                          value: '$steps / $stepGoal',
                          textPri: textPri,
                          textSec: textSec,
                        ),
                        const SizedBox(height: 8),
                        _RingStatLine(
                          color: const Color(0xFFF97316),
                          label: 'Calo chủ động',
                          value: '$calories kcal',
                          textPri: textPri,
                          textSec: textSec,
                        ),
                        const SizedBox(height: 8),
                        _RingStatLine(
                          color: const Color(0xFF0EA5E9),
                          label: 'Quãng đường',
                          value: '${distanceKm.toStringAsFixed(2)} km',
                          textPri: textPri,
                          textSec: textSec,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // 4-Pillar Mini Vitality Strip
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    _PillarMini(label: 'Vận động', pct: breakdown.movementPct, color: const Color(0xFF10B981)),
                    _PillarMini(label: 'Điểm danh', pct: breakdown.safetyPct, color: const Color(0xFF6366F1)),
                    _PillarMini(label: 'Nước uống', pct: breakdown.hydrationPct, color: const Color(0xFF0EA5E9)),
                    _PillarMini(label: 'Phục hồi', pct: breakdown.recoveryPct, color: const Color(0xFFF97316)),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // 24h Hourly Steps Sparkline
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Nhịp vận động 24 giờ',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: textSec, fontSize: 11.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    onTap: () => Navigator.pushNamed(context, '/health-history'),
                    child: Text(
                      'Biểu đồ chi tiết ›',
                      style: TextStyle(
                        color: AppColors.primary,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              _HourlyStepsSparkline(
                buckets: pedo.hourlyBuckets,
                isDark: isDark,
              ),
              const SizedBox(height: 14),

              // Action Row: Start Run + Share Vitality
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      key: const Key('vitality_start_run_btn'),
                      onPressed: onStartRun,
                      icon: const Icon(Icons.directions_run_rounded, size: 18),
                      label: const Text(
                        'Chạy / Đi bộ',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFF97316),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 10),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('vitality_share_status_btn'),
                      onPressed: onShareVitality,
                      icon: Icon(Icons.ios_share_rounded, size: 16, color: AppColors.primary),
                      label: Text(
                        'Chia sẻ thẻ',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: AppColors.primary.withValues(alpha: 0.45)),
                        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 10),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _RingStatLine extends StatelessWidget {
  const _RingStatLine({
    required this.color,
    required this.label,
    required this.value,
    required this.textPri,
    required this.textSec,
  });

  final Color color;
  final String label;
  final String value;
  final Color textPri;
  final Color textSec;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: textSec, fontSize: 11, fontWeight: FontWeight.w600),
              ),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: textPri, fontSize: 13.5, fontWeight: FontWeight.w800),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PillarMini extends StatelessWidget {
  const _PillarMini({
    required this.label,
    required this.pct,
    required this.color,
  });

  final String label;
  final int pct;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(
            '$pct%',
            style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: AppTheme.textSecondary(context),
              fontSize: 10,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _HourlyStepsSparkline extends StatelessWidget {
  const _HourlyStepsSparkline({
    required this.buckets,
    required this.isDark,
  });

  final List<int> buckets;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final safe = buckets.length == 24 ? buckets : List<int>.filled(24, 0);
    final maxVal = safe.fold<int>(100, (prev, v) => v > prev ? v : prev);
    final nowHour = DateTime.now().hour;

    return SizedBox(
      height: 36,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: List.generate(24, (i) {
          final ratio = (safe[i] / maxVal).clamp(0.08, 1.0);
          final isCurrent = i == nowHour;
          return Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 1),
              child: Align(
                alignment: Alignment.bottomCenter,
                child: FractionallySizedBox(
                  heightFactor: safe[i] > 0 ? ratio : 0.14,
                  child: Container(
                    decoration: BoxDecoration(
                      color: safe[i] > 0
                          ? (isCurrent ? const Color(0xFFF97316) : const Color(0xFF10B981))
                          : (isDark ? const Color(0xFF283548) : const Color(0xFFE2E8F0)),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}

class _VitalityRainbowRingsPainter extends CustomPainter {
  _VitalityRainbowRingsPainter({
    required this.stepProgress,
    required this.calorieProgress,
    required this.distanceProgress,
    required this.isDark,
  });

  final double stepProgress;
  final double calorieProgress;
  final double distanceProgress;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    const stroke = 8.5;
    const gap = 3.5;

    final trackColor = isDark ? const Color(0xFF263244) : const Color(0xFFE2E8F0);
    final rings = [
      (radius: size.width / 2 - stroke / 2, progress: stepProgress, color: const Color(0xFF10B981)),
      (
        radius: size.width / 2 - stroke * 1.5 - gap,
        progress: calorieProgress,
        color: const Color(0xFFF97316),
      ),
      (
        radius: size.width / 2 - stroke * 2.5 - gap * 2,
        progress: distanceProgress,
        color: const Color(0xFF0EA5E9),
      ),
    ];

    for (final ring in rings) {
      if (ring.radius <= 6) continue;
      final trackPaint = Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round;
      canvas.drawCircle(center, ring.radius, trackPaint);

      final sweep = math.max(0.08, ring.progress) * math.pi * 2;
      final progPaint = Paint()
        ..color = ring.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: ring.radius),
        -math.pi / 2,
        sweep,
        false,
        progPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _VitalityRainbowRingsPainter oldDelegate) {
    return oldDelegate.stepProgress != stepProgress ||
        oldDelegate.calorieProgress != calorieProgress ||
        oldDelegate.distanceProgress != distanceProgress ||
        oldDelegate.isDark != isDark;
  }
}
