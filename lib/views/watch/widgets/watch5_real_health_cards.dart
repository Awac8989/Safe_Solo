import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/app_theme.dart';
import '../../../core/providers/app_provider.dart';
import '../../../services/fall_fusion_engine.dart';
import '../../../services/solo_health_guardian_service.dart';
import '../../../services/stroke_defense_service.dart';
import '../../../services/watch_hardware_sensor_service.dart';
import '../../../services/watch_sync_manager.dart';

/// ============================================================================
/// NHÓM 21: CÁC THẺ SỨC KHỎE, TÉ NGÃ 4 PHA & ĐỘT QUỴ THẬT TỪ GALAXY WATCH 5
/// Hiển thị trên màn hình SmartwatchConnectionPage của Điện thoại
/// ============================================================================

class Watch5HrvAndSleepShieldCard extends StatelessWidget {
  const Watch5HrvAndSleepShieldCard({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppDarkColors.card : Colors.white;
    final borderColor = isDark ? AppDarkColors.border : const Color(0xFFE2E8F0);
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary = isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569);

    return AnimatedBuilder(
      animation: Listenable.merge([
        StrokeDefenseService.instance,
        SoloHealthGuardianService.instance,
      ]),
      builder: (context, _) {
        final stroke = StrokeDefenseService.instance;
        final health = SoloHealthGuardianService.instance;
        final dueMed = health.dueMedication;

        return Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF059669).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.monitor_heart_rounded, color: Color(0xFF059669), size: 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'HRV · Loạn Nhịp · Khiên Ngủ Đêm (Watch 5)',
                          style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: textPrimary),
                        ),
                        Text(
                          'Nền nhịp tim nghỉ: ${health.restingHrBaseline.round()} BPM · Nguồn: ${stroke.rhythmSourceLabel}',
                          style: TextStyle(fontSize: 11.5, color: textSecondary),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // 3 metric tiles: HRV RMSSD | Stress | Rhythm Screening
              Row(
                children: [
                  Expanded(
                    child: _MetricChip(
                      label: 'HRV RMSSD',
                      value: stroke.rmssdMs > 0 ? '${stroke.rmssdMs.toStringAsFixed(0)} ms' : '--',
                      color: const Color(0xFF0284C7),
                      isDark: isDark,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _MetricChip(
                      label: 'Căng thẳng',
                      value: stroke.stressScore > 0 ? '${stroke.stressScore}/100' : '--',
                      color: stroke.stressScore >= 70 ? const Color(0xFFDC2626) : const Color(0xFF059669),
                      isDark: isDark,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _MetricChip(
                      label: 'Nhịp tim nghỉ',
                      value: health.isRestingHrAnomalyActive ? 'BẤT THƯỜNG' : 'Ổn định',
                      color: health.isRestingHrAnomalyActive ? const Color(0xFFDC2626) : const Color(0xFF10B981),
                      isDark: isDark,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Irregular Rhythm + Sleep Shield + Skin Temp strip
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  _StatusPill(
                    icon: stroke.isAfibDetected ? Icons.warning_amber_rounded : Icons.verified_rounded,
                    label: stroke.isAfibDetected
                        ? 'Nghi ngờ loạn nhịp (Poincaré SD1/SD2=${stroke.sdRatio})'
                        : 'Sàng lọc nhịp: Chưa thấy loạn nhịp (${stroke.rrSampleCount} nhịp)',
                    color: stroke.isAfibDetected ? const Color(0xFFD97706) : const Color(0xFF059669),
                  ),
                  _StatusPill(
                    icon: Icons.nightlight_round,
                    label: health.isNightSleepShieldActive
                        ? 'Khiên Giấc Ngủ Đêm: ĐANG BẬT'
                        : 'Khiên Giấc Ngủ Đêm: Tự bật 22:30–06:30',
                    color: const Color(0xFF6366F1),
                  ),
                  _StatusPill(
                    icon: Icons.thermostat_rounded,
                    label: health.skinTempC != null
                        ? 'Nhiệt độ da: ${health.skinTempC!.toStringAsFixed(1)}°C'
                        : 'Nhiệt độ da: Chờ cảm biến ROM Watch 5',
                    color: const Color(0xFF0EA5E9),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Medication Wrist Guard sync row
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: borderColor),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.medication_rounded, color: Color(0xFF0284C7), size: 22),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Nhắc uống thuốc trên cổ tay Watch 5',
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: textPrimary),
                          ),
                          Text(
                            dueMed != null
                                ? 'Sắp tới: ${dueMed.name} (${dueMed.dosage.isNotEmpty ? dueMed.dosage : "Theo đơn"}) lúc ${dueMed.timeHHmm}'
                                : 'Đồng bộ danh sách thuốc để bấm "✅ Đã uống" 1 chạm trên Watch',
                            style: TextStyle(fontSize: 11.5, color: textSecondary),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: () {
                        final provider = context.read<AppProvider>();
                        final rawMeds = provider.medical.medications
                            .split(RegExp(r'[,;\n]+'))
                            .map((s) => s.trim())
                            .where((s) => s.isNotEmpty)
                            .toList();
                        final pillTime = provider.automation.pillTime.isNotEmpty
                            ? provider.automation.pillTime
                            : '08:00';
                        if (rawMeds.isEmpty) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              backgroundColor: Color(0xFFF59E0B),
                              content: Text('Chưa có thuốc trong Hồ sơ Y tế. Hãy thêm thuốc trước khi đồng bộ sang Watch 5.'),
                            ),
                          );
                          return;
                        }
                        final toSync = rawMeds
                            .asMap()
                            .entries
                            .map((entry) => {
                                  'id': 'med_watch_${entry.key}',
                                  'name': entry.value,
                                  'dosage': 'Theo đơn',
                                  'timeHHmm': pillTime,
                                  'takenDates': const [],
                                })
                            .toList();
                        SoloHealthGuardianService.instance.setMedicationsFromJsonList(toSync);
                        WatchSyncManager.instance.emitMedicationSync(toSync);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            backgroundColor: const Color(0xFF059669),
                            content: Text('Đã đồng bộ ${toSync.length} lịch thuốc sang Galaxy Watch 5!'),
                          ),
                        );
                      },
                      child: const Text('Đồng bộ', style: TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class Watch5FallSensitivityAnd4PhaseCard extends StatelessWidget {
  const Watch5FallSensitivityAnd4PhaseCard({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppDarkColors.card : Colors.white;
    final borderColor = isDark ? AppDarkColors.border : const Color(0xFFE2E8F0);
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary = isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569);

    return AnimatedBuilder(
      animation: Listenable.merge([
        FallFusionEngine.instance,
        StrokeDefenseService.instance,
      ]),
      builder: (context, _) {
        final fusion = FallFusionEngine.instance;
        final stroke = StrokeDefenseService.instance;

        return Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEA580C).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.shield_moon_rounded, color: Color(0xFFEA580C), size: 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Té Ngã 4 Pha & Đột Quỵ BE-FAST (Watch 5)',
                          style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: textPrimary),
                        ),
                        Text(
                          'Accel + Gyro + Barometer + Off-Body · Tự hủy khi đi bộ 5 bước',
                          style: TextStyle(fontSize: 11.5, color: textSecondary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              Text(
                'MỨC ĐỘ NHẠY TÉ NGÃ ĐỒNG BỘ WATCH 5',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                  color: textSecondary,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  for (final opt in const [
                    (FallSensitivityProfile.elderlyHigh, 'Nhạy cao'),
                    (FallSensitivityProfile.standard, 'Tiêu chuẩn'),
                    (FallSensitivityProfile.sportStrict, 'Thể thao'),
                  ])
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: ChoiceChip(
                          label: SizedBox(
                            width: double.infinity,
                            child: Text(opt.$2, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12)),
                          ),
                          selected: fusion.sensitivityProfile == opt.$1,
                          selectedColor: const Color(0xFF059669).withValues(alpha: 0.2),
                          onSelected: (_) {
                            WatchHardwareSensorService.instance.setNativeFallSensitivity(opt.$1);
                            WatchSyncManager.instance.emitFallSensitivitySync(opt.$1);
                          },
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),

              // Real-time 4-phase sensor readouts
              Row(
                children: [
                  Expanded(
                    child: _MetricChip(
                      label: 'Gia tốc SVM',
                      value: '${fusion.currentSvmG.toStringAsFixed(2)} G',
                      color: const Color(0xFFEA580C),
                      isDark: isDark,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _MetricChip(
                      label: 'Xoay Gyro',
                      value: '${fusion.currentGyroDegPerSec.toStringAsFixed(0)} °/s',
                      color: const Color(0xFF7C3AED),
                      isDark: isDark,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _MetricChip(
                      label: 'Áp kế Δh',
                      value: fusion.hasBarometerSamples
                          ? '${fusion.baroAltitudeDeltaM.toStringAsFixed(2)} m'
                          : 'Chờ Baro',
                      color: const Color(0xFF0284C7),
                      isDark: isDark,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  _StatusPill(
                    icon: Icons.block_rounded,
                    label: 'Báo động giả đã chặn: ${fusion.falseAlarmsBlockedCount}',
                    color: const Color(0xFF059669),
                  ),
                  _StatusPill(
                    icon: Icons.accessibility_new_rounded,
                    label:
                        'BE-FAST Tay: Sụp ${stroke.maxArmDriftDeg.toStringAsFixed(0)}° / Xoay ${stroke.maxPronationDriftDeg.toStringAsFixed(0)}°',
                    color: stroke.isPronatorDriftFailed ? const Color(0xFFDC2626) : const Color(0xFF0284C7),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                StrokeDefenseService.samdLegalDisclaimer,
                style: TextStyle(fontSize: 10.5, fontStyle: FontStyle.italic, color: textSecondary),
              ),
            ],
          ),
        );
      },
    );
  }
}

class Watch5SensorDiagnosticsCard extends StatelessWidget {
  const Watch5SensorDiagnosticsCard({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppDarkColors.card : Colors.white;
    final borderColor = isDark ? AppDarkColors.border : const Color(0xFFE2E8F0);
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary = isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569);

    return AnimatedBuilder(
      animation: SoloHealthGuardianService.instance,
      builder: (context, _) {
        final health = SoloHealthGuardianService.instance;
        final sensors = health.sensorList;
        final availableCount = sensors.where((s) => s['available'] == true).length;

        return Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.memory_rounded, color: Color(0xFF0284C7), size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Chẩn đoán Phần cứng Cảm biến (${sensors.isNotEmpty ? "$availableCount/${sensors.length}" : "Đang chờ"})',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: textPrimary),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => WatchHardwareSensorService.instance.fetchHardwareSensorInventory(),
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                    label: const Text('Quét lại', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
              if (sensors.isEmpty)
                Text(
                  'Bấm "Quét lại" hoặc mở ứng dụng trên Samsung Galaxy Watch 5 để đối soát trực tiếp từng cảm biến thật trên ROM.',
                  style: TextStyle(fontSize: 12, color: textSecondary),
                )
              else
                Column(
                  children: sensors.map((s) {
                    final ok = s['available'] == true;
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: [
                          Icon(
                            ok ? Icons.check_circle_rounded : Icons.remove_circle_outline_rounded,
                            size: 16,
                            color: ok ? const Color(0xFF059669) : const Color(0xFF94A3B8),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              (s['label'] ?? s['key'] ?? '').toString(),
                              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: textPrimary),
                            ),
                          ),
                          Flexible(
                            child: Text(
                              ok ? (s['name'] ?? 'Khả dụng').toString() : 'ROM hạn chế',
                              style: TextStyle(
                                fontSize: 11,
                                color: ok ? const Color(0xFF059669) : textSecondary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.right,
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _MetricChip extends StatelessWidget {
  const _MetricChip({
    required this.label,
    required this.value,
    required this.color,
    required this.isDark,
  });

  final String label;
  final String value;
  final Color color;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.14 : 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: color),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              color: isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569),
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
