import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/app_theme.dart';
import '../../../core/providers/app_provider.dart';
import '../../../core/widgets/top_toast.dart';
import '../../../services/pedometer_service.dart';
import '../../../services/vitality_arena_service.dart';
import '../../friends/friends_hub_page.dart';

/// Nhóm 51: Đấu trường Thi đấu Chạy & Bước chân (Samsung Health Together Style)
/// gồm Bảng xếp hạng Tuần (Top 1-3 Podium), Nút Cổ vũ realtime & Cuộc đua Đa thể thức.
class SafeRunArenaSection extends StatelessWidget {
  const SafeRunArenaSection({
    super.key,
    required this.onStartRun,
  });

  final VoidCallback onStartRun;

  Future<void> _openCreateChallengeSheet(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const CreateRunChallengeSheet(),
    );
  }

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
        PedometerService.instance,
      ]),
      builder: (context, _) {
        final vit = VitalityArenaService.instance;
        final pedo = PedometerService.instance;
        final mySteps = provider.stepsToday > pedo.steps ? provider.stepsToday : pedo.steps;
        final myDist = pedo.distanceKm > 0 ? pedo.distanceKm : (mySteps * 0.00072);

        // Honest entries: server leaderboard if available, else just real current user (0 fake peers!)
        final List<RunLeaderboardEntry> entries = vit.leaderboard.isNotEmpty
            ? vit.leaderboard
            : [
                RunLeaderboardEntry(
                  userId: provider.user?.id ?? 'me',
                  fullName: provider.user?.name ?? 'Bạn',
                  rank: 1,
                  weeklySteps: mySteps,
                  weeklyDistanceKm: double.parse(myDist.toStringAsFixed(2)),
                  workoutsCount: vit.recentWorkouts.length,
                  dailyStepGoal: pedo.dailyGoal,
                  score: vit.selectedLeaderboardMetric == 'DISTANCE'
                      ? double.parse(myDist.toStringAsFixed(2))
                      : mySteps.toDouble(),
                  isMe: true,
                ),
              ];

        final maxScore = entries.fold<double>(
          1000,
          (prev, e) => e.score > prev ? e.score : prev,
        );

        return Container(
          key: const Key('safe_run_arena_section'),
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: borderCol),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF97316).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.emoji_events_rounded, color: Color(0xFFF97316), size: 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Đấu trường Chạy & Bước chân',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: textPri, fontSize: 15, fontWeight: FontWeight.w900),
                        ),
                        Text(
                          'Thi đua lành mạnh cùng gia đình & bạn bè',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: textSec, fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                  InkWell(
                    key: const Key('arena_create_challenge_btn'),
                    onTap: () => _openCreateChallengeSheet(context),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppColors.primary,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Text(
                        '+ Tạo đua',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Scope filter pills
              Row(
                children: [
                  _ArenaScopeChip(
                    chipKey: const Key('arena_scope_FRIENDS'),
                    label: 'Bạn bè',
                    active: vit.selectedLeaderboardScope == 'FRIENDS',
                    onTap: () => vit.setLeaderboardFilter(
                      scope: 'FRIENDS',
                      token: provider.authToken,
                      userId: provider.user?.id,
                    ),
                  ),
                  const SizedBox(width: 6),
                  _ArenaScopeChip(
                    chipKey: const Key('arena_scope_FAMILY'),
                    label: 'Gia đình',
                    active: vit.selectedLeaderboardScope == 'FAMILY',
                    onTap: () => vit.setLeaderboardFilter(
                      scope: 'FAMILY',
                      token: provider.authToken,
                      userId: provider.user?.id,
                    ),
                  ),
                  const SizedBox(width: 6),
                  _ArenaScopeChip(
                    chipKey: const Key('arena_scope_COMMUNITY'),
                    label: 'Cộng đồng',
                    active: vit.selectedLeaderboardScope == 'COMMUNITY',
                    onTap: () => vit.setLeaderboardFilter(
                      scope: 'COMMUNITY',
                      token: provider.authToken,
                      userId: provider.user?.id,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Leaderboard rows (Top 5)
              ...entries.take(5).map((entry) {
                final medal = entry.rank == 1
                    ? '🥇'
                    : (entry.rank == 2 ? '🥈' : (entry.rank == 3 ? '🥉' : '#${entry.rank}'));
                final pct = (entry.score / maxScore).clamp(0.06, 1.0);
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                  decoration: BoxDecoration(
                    color: entry.isMe
                        ? AppColors.primary.withValues(alpha: isDark ? 0.16 : 0.08)
                        : (isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC)),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: entry.isMe ? AppColors.primary.withValues(alpha: 0.4) : borderCol,
                    ),
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 28,
                        child: Text(
                          medal,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              entry.isMe ? '${entry.fullName} (Bạn)' : entry.fullName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: textPri,
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${entry.weeklySteps} bước · ${entry.weeklyDistanceKm.toStringAsFixed(1)} km',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFFF97316),
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 5),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(999),
                              child: LinearProgressIndicator(
                                value: pct,
                                minHeight: 5,
                                backgroundColor: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                                valueColor: AlwaysStoppedAnimation(
                                  entry.rank == 1 ? const Color(0xFFF97316) : const Color(0xFF10B981),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (!entry.isMe) ...[
                        const SizedBox(width: 8),
                        InkWell(
                          key: Key('arena_cheer_btn_${entry.userId}'),
                          onTap: () {
                            vit.cheerUser(
                              'leaderboard',
                              entry.userId,
                              token: provider.authToken,
                              userId: provider.user?.id,
                            );
                            TopToast.show(
                              context,
                              message: '👏 Đã gửi lời cổ vũ tới ${entry.fullName}!',
                              icon: Icons.celebration_rounded,
                            );
                          },
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                            decoration: BoxDecoration(
                              color: entry.cheered
                                  ? const Color(0xFF10B981).withValues(alpha: 0.16)
                                  : const Color(0xFFF97316).withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              entry.cheered ? 'Đã cổ vũ' : '👏 Cổ vũ',
                              style: TextStyle(
                                color: entry.cheered
                                    ? const Color(0xFF10B981)
                                    : const Color(0xFFF97316),
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              }),

              // Honest invite banner when racing solo
              if (entries.length <= 1)
                Container(
                  margin: const EdgeInsets.only(top: 2, bottom: 10),
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF0FDF4),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.group_add_rounded, color: Color(0xFF10B981), size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Kết bạn qua QR để đua bước chân & cổ vũ nhau mỗi tuần.',
                          style: TextStyle(color: textSec, fontSize: 11.5),
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const FriendsHubPage(initialTabIndex: 2),
                            ),
                          );
                        },
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: const Text('Mời QR', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                      ),
                    ],
                  ),
                ),

              // Active Running Challenges
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Thử thách đang diễn ra (${vit.challenges.length})',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: textPri, fontSize: 13, fontWeight: FontWeight.w800),
                    ),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    onTap: onStartRun,
                    child: const Text(
                      'Ghi buổi chạy ›',
                      style: TextStyle(
                        color: Color(0xFFF97316),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              if (vit.challenges.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: borderCol),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.flag_circle_rounded, color: Color(0xFFF97316), size: 22),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Chưa có cuộc đua nào. Tạo thử thách 5 km, 50.000 bước hoặc Hợp lực Gia đình ngay!',
                          style: TextStyle(color: textSec, fontSize: 11.5),
                        ),
                      ),
                    ],
                  ),
                )
              else
                SizedBox(
                  height: 128,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: vit.challenges.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 10),
                    itemBuilder: (context, idx) {
                      final ch = vit.challenges[idx];
                      final targetStr = ch.unit == 'KM'
                          ? '${ch.targetValue.toStringAsFixed(0)} km'
                          : '${ch.targetValue.toInt()} bước';
                      final progStr = ch.unit == 'KM'
                          ? '${ch.displayProgress.toStringAsFixed(1)} km'
                          : '${ch.displayProgress.toInt()}';
                      return Container(
                        width: 248,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: borderCol),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF97316).withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      ch.modeLabelVi,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Color(0xFFF97316),
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'Còn ${ch.daysRemaining}ng',
                                  style: TextStyle(color: textSec, fontSize: 10.5),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              ch.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: textPri, fontSize: 13, fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(height: 6),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(999),
                              child: LinearProgressIndicator(
                                value: ch.progressRatio,
                                minHeight: 5,
                                backgroundColor: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                                valueColor: const AlwaysStoppedAnimation(Color(0xFF10B981)),
                              ),
                            ),
                            const Spacer(),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '$progStr / $targetStr',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: textSec, fontSize: 10.5, fontWeight: FontWeight.w700),
                                  ),
                                ),
                                if (!ch.isJoined)
                                  InkWell(
                                    onTap: () => vit.joinChallenge(
                                      ch.id,
                                      userId: provider.user?.id ?? 'me',
                                      fullName: provider.user?.name ?? 'Bạn',
                                      token: provider.authToken,
                                    ),
                                    child: Text(
                                      'Tham gia',
                                      style: TextStyle(
                                        color: AppColors.primary,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  )
                                else
                                  const Text(
                                    '✓ Đang đua',
                                    style: TextStyle(
                                      color: Color(0xFF10B981),
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _ArenaScopeChip extends StatelessWidget {
  const _ArenaScopeChip({
    required this.chipKey,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final Key chipKey;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Expanded(
      child: InkWell(
        key: chipKey,
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(vertical: 7),
          decoration: BoxDecoration(
            color: active
                ? AppColors.primary
                : (isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9)),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: active ? Colors.white : AppTheme.textPrimary(context),
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }
}

class CreateRunChallengeSheet extends StatefulWidget {
  const CreateRunChallengeSheet({super.key});

  @override
  State<CreateRunChallengeSheet> createState() => _CreateRunChallengeSheetState();
}

class _CreateRunChallengeSheetState extends State<CreateRunChallengeSheet> {
  final TextEditingController _titleCtrl = TextEditingController(text: 'Đua 50.000 bước tuần này');
  String _mode = 'STEPS_RACE';
  String _scope = 'FRIENDS';
  double _targetValue = 50000;
  String _unit = 'STEPS';
  bool _saving = false;

  @override
  void dispose() {
    _titleCtrl.dispose();
    super.dispose();
  }

  void _selectMode(String mode) {
    setState(() {
      _mode = mode;
      if (mode == 'DISTANCE_RACE') {
        _unit = 'KM';
        _targetValue = 10;
        _titleCtrl.text = 'Thử thách chạy 10 km tuần này';
      } else if (mode == 'COOP_TEAM_GOAL') {
        _unit = 'STEPS';
        _targetValue = 100000;
        _scope = 'FAMILY';
        _titleCtrl.text = 'Gia đình hợp lực 100.000 bước';
      } else {
        _unit = 'STEPS';
        _targetValue = 50000;
        _titleCtrl.text = 'Đua 50.000 bước tuần này';
      }
    });
  }

  Future<void> _submit(AppProvider provider) async {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty || _saving) return;
    setState(() => _saving = true);
    try {
      await VitalityArenaService.instance.createChallenge(
        title: title,
        mode: _mode,
        scope: _scope,
        targetValue: _targetValue,
        unit: _unit,
        creatorId: provider.user?.id ?? 'me',
        creatorName: provider.user?.name ?? 'Bạn',
        token: provider.authToken,
      );
      if (mounted) {
        Navigator.of(context).pop();
        TopToast.show(
          context,
          message: '🏆 Đã tạo cuộc đua "$title"!',
          icon: Icons.emoji_events_rounded,
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? const Color(0xFF0F172A) : Colors.white;
    final cardBg = isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC);
    final borderCol = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final textPri = AppTheme.textPrimary(context);
    final textSec = AppTheme.textSecondary(context);

    final targetPresets = _unit == 'KM' ? <double>[5, 10, 21, 42] : <double>[30000, 50000, 70000, 100000];

    return Container(
      key: const Key('create_run_challenge_sheet'),
      decoration: BoxDecoration(
        color: sheetBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            18,
            14,
            18,
            18 + MediaQuery.of(context).viewInsets.bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.emoji_events_rounded, color: Color(0xFFF97316), size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Tạo Cuộc đua SafeRun',
                      style: TextStyle(color: textPri, fontSize: 17, fontWeight: FontWeight.w900),
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close_rounded, color: textSec),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text('Thể thức thi đấu', style: TextStyle(color: textSec, fontSize: 12, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('Đua bước chân'),
                    selected: _mode == 'STEPS_RACE',
                    onSelected: (_) => _selectMode('STEPS_RACE'),
                  ),
                  ChoiceChip(
                    label: const Text('Đua quãng đường'),
                    selected: _mode == 'DISTANCE_RACE',
                    onSelected: (_) => _selectMode('DISTANCE_RACE'),
                  ),
                  ChoiceChip(
                    label: const Text('Hợp lực gia đình'),
                    selected: _mode == 'COOP_TEAM_GOAL',
                    onSelected: (_) => _selectMode('COOP_TEAM_GOAL'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _titleCtrl,
                style: TextStyle(color: textPri, fontSize: 13.5),
                decoration: InputDecoration(
                  labelText: 'Tên cuộc đua',
                  filled: true,
                  fillColor: cardBg,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: borderCol),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text('Mục tiêu 7 ngày', style: TextStyle(color: textSec, fontSize: 12, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: targetPresets.map((v) {
                  final active = _targetValue == v;
                  final lbl = _unit == 'KM' ? '${v.toInt()} km' : '${(v / 1000).toInt()}.000 bước';
                  return ChoiceChip(
                    label: Text(lbl),
                    selected: active,
                    onSelected: (_) => setState(() => _targetValue = v),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              Text('Phạm vi tham gia', style: TextStyle(color: textSec, fontSize: 12, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('Bạn bè'),
                    selected: _scope == 'FRIENDS',
                    onSelected: (_) => setState(() => _scope = 'FRIENDS'),
                  ),
                  ChoiceChip(
                    label: const Text('Gia đình'),
                    selected: _scope == 'FAMILY',
                    onSelected: (_) => setState(() => _scope = 'FAMILY'),
                  ),
                  ChoiceChip(
                    label: const Text('Cộng đồng'),
                    selected: _scope == 'COMMUNITY',
                    onSelected: (_) => setState(() => _scope = 'COMMUNITY'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  key: const Key('create_challenge_submit_btn'),
                  onPressed: _saving ? null : () => _submit(provider),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFF97316),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: Text(
                    _saving ? 'Đang khởi tạo...' : 'Khởi động cuộc đua ngay',
                    style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14),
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
