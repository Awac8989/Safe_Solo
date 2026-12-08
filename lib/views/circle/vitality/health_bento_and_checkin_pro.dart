import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/app_theme.dart';
import '../../../core/providers/app_provider.dart';
import '../../../core/widgets/top_toast.dart';
import '../../../services/sleep_apnea_haptic_service.dart';
import '../../../services/solo_health_guardian_service.dart';
import '../../../services/vitality_arena_service.dart';
import '../../../services/watch_sync_manager.dart';
import '../../../services/wear_os_service.dart';

/// Nhóm 51: Smart Check-in Pro 2.0 (Streak Ring, 7-Day Heatmap, 5 Moods, Energy 1-5)
/// và Bento Grid Sức khỏe 4 Ô (Uống nước +250ml, Watch 5 BioActive, Giấc ngủ, Tủ thuốc).
class SmartCheckinProCard extends StatefulWidget {
  const SmartCheckinProCard({
    super.key,
    required this.onShareCheckinStory,
  });

  final void Function({
    required int streakDays,
    required String moodLabel,
    required int energyLevel,
  }) onShareCheckinStory;

  @override
  State<SmartCheckinProCard> createState() => _SmartCheckinProCardState();
}

class _SmartCheckinProCardState extends State<SmartCheckinProCard> {
  static const _moodOptions = <({String key, String emoji, String label})>[
    (key: 'happy', emoji: '😊', label: 'Vui vẻ'),
    (key: 'calm', emoji: '😌', label: 'Bình an'),
    (key: 'energetic', emoji: '⚡', label: 'Sung sức'),
    (key: 'tired', emoji: '😴', label: 'Hơi mệt'),
    (key: 'stressed', emoji: '🫧', label: 'Cần nghỉ'),
  ];

  String _selectedMood = 'Bình an';
  int _energyLevel = 4;
  bool _submitting = false;

  Mood _toProviderMood(String label) {
    switch (label) {
      case 'Vui vẻ':
      case 'Sung sức':
        return Mood.happy;
      case 'Hơi mệt':
      case 'Cần nghỉ':
        return Mood.tired;
      case 'Bình an':
      default:
        return Mood.calm;
    }
  }

  Future<void> _handleCheckin(AppProvider provider) async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      await provider.checkIn(
        mood: _toProviderMood(_selectedMood),
        metadata: {
          'note': 'Điểm danh Bình an ($_selectedMood · Năng lượng $_energyLevel/5)',
          'energyLevel': _energyLevel,
        },
      );
      await VitalityArenaService.instance.recordCheckinToday(energyLevel: _energyLevel);
      if (mounted) {
        TopToast.show(
          context,
          message: '✅ Điểm danh Bình an thành công! Chuỗi ${provider.streak} ngày.',
          icon: Icons.verified_rounded,
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF151C28) : Colors.white;
    final borderCol = isDark ? const Color(0xFF263244) : const Color(0xFFE2E8F0);
    final textPri = AppTheme.textPrimary(context);
    final textSec = AppTheme.textSecondary(context);

    final checkedInToday = provider.lastCheckIn > 0 &&
        DateTime.fromMillisecondsSinceEpoch(provider.lastCheckIn).toLocal().day ==
            DateTime.now().day;

    return AnimatedBuilder(
      animation: VitalityArenaService.instance,
      builder: (context, _) {
        final heatmap = VitalityArenaService.instance.buildCheckinHeatmap7d(
          checkedInTodayOverride: checkedInToday,
        );

        return Container(
          key: const Key('smart_checkin_pro_card'),
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: borderCol),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF10B981).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.verified_user_rounded, color: Color(0xFF10B981), size: 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Điểm danh Bình an Pro',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: textPri, fontSize: 14.5, fontWeight: FontWeight.w800),
                        ),
                        Text(
                          checkedInToday
                              ? 'Hôm nay đã xác nhận bình an'
                              : 'Chạm 1 lần để cập nhật trạng thái cho gia đình',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: textSec, fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF97316).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '🔥 ${provider.streak} ngày',
                      style: const TextStyle(
                        color: Color(0xFFF97316),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // 7-Day Check-in Heatmap
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: heatmap.map((cell) {
                  return Expanded(
                    child: Column(
                      children: [
                        Container(
                          width: 26,
                          height: 26,
                          decoration: BoxDecoration(
                            color: cell.checkedIn
                                ? const Color(0xFF10B981)
                                : (isDark ? const Color(0xFF222D3D) : const Color(0xFFF1F5F9)),
                            shape: BoxShape.circle,
                            border: cell.isToday
                                ? Border.all(color: const Color(0xFFF97316), width: 2)
                                : null,
                          ),
                          child: Icon(
                            cell.checkedIn ? Icons.check_rounded : Icons.circle_outlined,
                            size: 14,
                            color: cell.checkedIn
                                ? Colors.white
                                : (isDark ? Colors.white30 : Colors.black26),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          cell.shortLabel,
                          style: TextStyle(
                            color: cell.isToday ? AppColors.primary : textSec,
                            fontSize: 10,
                            fontWeight: cell.isToday ? FontWeight.w800 : FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),

              // Mood selector chips
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: _moodOptions.map((m) {
                    final active = _selectedMood == m.label;
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text('${m.emoji} ${m.label}', style: const TextStyle(fontSize: 11.5)),
                        selected: active,
                        selectedColor: AppColors.primary.withValues(alpha: 0.18),
                        backgroundColor: isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC),
                        side: BorderSide(
                          color: active ? AppColors.primary : borderCol,
                        ),
                        labelStyle: TextStyle(
                          color: active ? AppColors.primary : textPri,
                          fontWeight: FontWeight.w700,
                        ),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        onSelected: (_) => setState(() => _selectedMood = m.label),
                      ),
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: 10),

              // Energy 1-5 + Share link (Wrap prevents overflow under 1.3x scale)
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Năng lượng:',
                        style: TextStyle(color: textSec, fontSize: 11.5, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(width: 4),
                      ...List.generate(5, (i) {
                        final lvl = i + 1;
                        final on = lvl <= _energyLevel;
                        return InkWell(
                          onTap: () {
                            setState(() => _energyLevel = lvl);
                            VitalityArenaService.instance.setMoodEnergy(lvl);
                          },
                          borderRadius: BorderRadius.circular(8),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 1.5, vertical: 2),
                            child: Icon(
                              Icons.bolt_rounded,
                              size: 18,
                              color: on ? const Color(0xFFF59E0B) : textSec.withValues(alpha: 0.35),
                            ),
                          ),
                        );
                      }),
                    ],
                  ),
                  InkWell(
                    key: const Key('smart_checkin_share_btn'),
                    onTap: () => widget.onShareCheckinStory(
                      streakDays: provider.streak,
                      moodLabel: _selectedMood,
                      energyLevel: _energyLevel,
                    ),
                    borderRadius: BorderRadius.circular(10),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                      child: Text(
                        'Đăng bảng tin',
                        style: TextStyle(
                          color: AppColors.primary,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  key: const Key('smart_checkin_pro_btn'),
                  onPressed: _submitting ? null : () => _handleCheckin(provider),
                  icon: Icon(
                    checkedInToday ? Icons.check_circle_rounded : Icons.fingerprint_rounded,
                    size: 18,
                  ),
                  label: Text(
                    checkedInToday ? 'Cập nhật Điểm danh Bình an' : 'Điểm danh Bình an ngay',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class HealthBentoMetricsGrid extends StatelessWidget {
  const HealthBentoMetricsGrid({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF151C28) : Colors.white;
    final borderCol = isDark ? const Color(0xFF263244) : const Color(0xFFE2E8F0);
    final textPri = AppTheme.textPrimary(context);
    final textSec = AppTheme.textSecondary(context);

    return AnimatedBuilder(
      animation: Listenable.merge([
        VitalityArenaService.instance,
        WearOsService.instance,
        WatchSyncManager.instance,
        SoloHealthGuardianService.instance,
        SleepApneaHapticService.instance,
      ]),
      builder: (context, _) {
        final vit = VitalityArenaService.instance;
        final watchConnected = WatchSyncManager.instance.isConnected;
        final hr = watchConnected ? WearOsService.instance.heartRate : 0;
        final spo2 = watchConnected ? WearOsService.instance.spO2 : 0;
        final guardian = SoloHealthGuardianService.instance;
        final apnea = SleepApneaHapticService.instance;

        final meds = guardian.medications;
        final takenMeds = meds.where((m) => m.takenToday).length;

        return Column(
          key: const Key('health_bento_grid'),
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Tile 1: Hydration Tracker
                Expanded(
                  child: Container(
                    key: const Key('bento_hydration_card'),
                    padding: const EdgeInsets.all(13),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: borderCol),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.water_drop_rounded, color: Color(0xFF0EA5E9), size: 18),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                'Uống nước',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: textSec, fontSize: 11.5, fontWeight: FontWeight.w700),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '${vit.waterMl} ml',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: textPri, fontSize: 17, fontWeight: FontWeight.w900),
                        ),
                        Text(
                          'Mục tiêu ${vit.waterGoalMl} ml',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: textSec, fontSize: 10.5),
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            value: vit.waterProgress,
                            minHeight: 6,
                            backgroundColor: isDark ? const Color(0xFF243042) : const Color(0xFFE0F2FE),
                            valueColor: const AlwaysStoppedAnimation(Color(0xFF0EA5E9)),
                          ),
                        ),
                        const SizedBox(height: 9),
                        Row(
                          children: [
                            Expanded(
                              flex: 2,
                              child: InkWell(
                                onTap: () => vit.addWater(
                                  -250,
                                  token: provider.authToken,
                                  userId: provider.user?.id,
                                ),
                                borderRadius: BorderRadius.circular(8),
                                child: Container(
                                  alignment: Alignment.center,
                                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: isDark ? const Color(0xFF222D3D) : const Color(0xFFF1F5F9),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    '-250',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: textSec, fontSize: 11, fontWeight: FontWeight.w700),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 5),
                            Expanded(
                              flex: 3,
                              child: InkWell(
                                key: const Key('hydration_add_250_btn'),
                                onTap: () => vit.addWater(
                                  250,
                                  token: provider.authToken,
                                  userId: provider.user?.id,
                                ),
                                borderRadius: BorderRadius.circular(8),
                                child: Container(
                                  alignment: Alignment.center,
                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF0EA5E9),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: const Text(
                                    '+250 ml',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),

                // Tile 2: Watch 5 BioActive (Honest zero/unpaired state!)
                Expanded(
                  child: Container(
                    key: const Key('bento_bioactive_card'),
                    padding: const EdgeInsets.all(13),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: borderCol),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.favorite_rounded, color: Color(0xFFEF4444), size: 18),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                'BioActive',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: textSec, fontSize: 11.5, fontWeight: FontWeight.w700),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          watchConnected && hr > 0 ? '$hr BPM' : 'Chưa ghép Watch',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: textPri,
                            fontSize: watchConnected && hr > 0 ? 17 : 13.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        Text(
                          watchConnected
                              ? (spo2 > 0 ? 'SpO₂ $spo2% · Đang đồng bộ' : 'Watch 5 đang kết nối')
                              : 'Kết nối Galaxy Watch 5',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: textSec, fontSize: 10.5),
                        ),
                        const SizedBox(height: 15),
                        SizedBox(
                          width: double.infinity,
                          child: InkWell(
                            onTap: () {
                              if (watchConnected) {
                                guardian.start30sBioActiveCheckup();
                                TopToast.show(
                                  context,
                                  message: '🫀 Bắt đầu đo BioActive 30 giây trên Watch 5...',
                                  icon: Icons.monitor_heart_rounded,
                                );
                              } else {
                                Navigator.pushNamed(context, '/smartwatch');
                              }
                            },
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              alignment: Alignment.center,
                              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEF4444).withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                watchConnected
                                    ? (guardian.isCheckupRunning
                                        ? 'Đang đo ${guardian.checkupSecondsRemaining}s'
                                        : 'Đo 30s ngay')
                                    : 'Kết nối đồng hồ',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Color(0xFFEF4444),
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),

            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Tile 3: Sleep & Recovery
                Expanded(
                  child: Container(
                    key: const Key('bento_sleep_card'),
                    padding: const EdgeInsets.all(13),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: borderCol),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.bedtime_rounded, color: Color(0xFF8B5CF6), size: 18),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                'Giấc ngủ',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: textSec, fontSize: 11.5, fontWeight: FontWeight.w700),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          vit.sleepQuality == 'GREAT'
                              ? 'Ngủ sâu · Tốt'
                              : (vit.sleepQuality == 'TIRED'
                                  ? 'Hơi thiếu ngủ'
                                  : (provider.isNightShieldActive ? 'Khiên đêm bật' : 'Chưa chấm điểm')),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: textPri, fontSize: 13.5, fontWeight: FontWeight.w800),
                        ),
                        Text(
                          guardian.sleepAvgHr > 0
                              ? 'HR ngủ TB ${guardian.sleepAvgHr} · ODI ${apnea.odiScore.toStringAsFixed(1)}'
                              : 'Đánh giá sáng hôm nay',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: textSec, fontSize: 10.5),
                        ),
                        const SizedBox(height: 9),
                        Row(
                          children: [
                            _SleepPill(
                              label: 'Tốt',
                              active: vit.sleepQuality == 'GREAT',
                              onTap: () => vit.setSleepQuality(
                                'GREAT',
                                hours: 7.5,
                                token: provider.authToken,
                                userId: provider.user?.id,
                              ),
                            ),
                            const SizedBox(width: 4),
                            _SleepPill(
                              label: 'Ổn',
                              active: vit.sleepQuality == 'OK',
                              onTap: () => vit.setSleepQuality(
                                'OK',
                                hours: 6.5,
                                token: provider.authToken,
                                userId: provider.user?.id,
                              ),
                            ),
                            const SizedBox(width: 4),
                            _SleepPill(
                              label: 'Mệt',
                              active: vit.sleepQuality == 'TIRED',
                              onTap: () => vit.setSleepQuality(
                                'TIRED',
                                hours: 5.0,
                                token: provider.authToken,
                                userId: provider.user?.id,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),

                // Tile 4: Daily Medications
                Expanded(
                  child: Container(
                    key: const Key('bento_meds_card'),
                    padding: const EdgeInsets.all(13),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: borderCol),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.medication_rounded, color: Color(0xFF10B981), size: 18),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                'Tủ thuốc',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: textSec, fontSize: 11.5, fontWeight: FontWeight.w700),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          meds.isEmpty ? 'Chưa có lịch' : '$takenMeds / ${meds.length} liều',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: textPri, fontSize: 15, fontWeight: FontWeight.w900),
                        ),
                        Text(
                          meds.isEmpty ? 'Quản lý đơn thuốc ngày' : 'Tuân thủ uống thuốc hôm nay',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: textSec, fontSize: 10.5),
                        ),
                        const SizedBox(height: 11),
                        SizedBox(
                          width: double.infinity,
                          child: InkWell(
                            onTap: () => Navigator.pushNamed(context, '/medical'),
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              alignment: Alignment.center,
                              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
                              decoration: BoxDecoration(
                                color: const Color(0xFF10B981).withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Text(
                                'Mở Hồ sơ Y tế',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Color(0xFF10B981),
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _SleepPill extends StatelessWidget {
  const _SleepPill({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(vertical: 5),
          decoration: BoxDecoration(
            color: active
                ? const Color(0xFF8B5CF6)
                : (isDark ? const Color(0xFF222D3D) : const Color(0xFFF3E8FF)),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: active ? Colors.white : const Color(0xFF8B5CF6),
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }
}
