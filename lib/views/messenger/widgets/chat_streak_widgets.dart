import 'package:flutter/material.dart';

import '../../../core/app_theme.dart';

/// Nhóm 50: Huy hiệu Chuỗi ngày trò chuyện cùng nhau (`🔥 12` / `⌛ 12`)
/// hiển thị trên từng dòng Inbox và trên Header phòng chat.
class ChatStreakBadge extends StatelessWidget {
  const ChatStreakBadge({
    super.key,
    required this.streak,
    this.compact = false,
    this.onTap,
  });

  final Map<String, dynamic>? streak;
  final bool compact;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    if (streak == null) return const SizedBox.shrink();
    final count = (streak!['currentStreak'] as num?)?.toInt() ?? 0;
    final status = (streak!['status'] ?? 'INACTIVE').toString().toUpperCase();
    final lastBroken = (streak!['lastBrokenStreak'] as num?)?.toInt() ?? 0;
    final canRestore = streak!['canRestoreWithFreeze'] == true;

    if (count <= 0 && !canRestore) return const SizedBox.shrink();

    final isAtRisk = status == 'AT_RISK';
    final isRestorable = status == 'RESTORABLE' || (count <= 0 && canRestore);
    final tierIcon = (streak!['tierIcon'] ?? '🔥').toString();

    final Color bgColor;
    final Color fgColor;
    final String label;

    if (isRestorable) {
      bgColor = const Color(0xFF7C3AED).withValues(alpha: 0.14);
      fgColor = const Color(0xFF6D28D9);
      label = compact ? '🛡️ $lastBroken' : '🛡️ Khôi phục $lastBroken ngày';
    } else if (isAtRisk) {
      bgColor = const Color(0xFFF59E0B).withValues(alpha: 0.18);
      fgColor = const Color(0xFFB45309);
      label = compact ? '⌛ $count' : '⌛ $count ngày';
    } else {
      bgColor = const Color(0xFFEA580C).withValues(alpha: 0.14);
      fgColor = const Color(0xFFC2410C);
      label = compact ? '$tierIcon $count' : '$tierIcon $count ngày';
    }

    final pill = Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 7 : 9,
        vertical: compact ? 2 : 4,
      ),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: fgColor.withValues(alpha: 0.3)),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: fgColor,
          fontSize: compact ? 10.5 : 11.5,
          fontWeight: FontWeight.w800,
        ),
      ),
    );

    if (onTap == null) return pill;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: pill,
    );
  }
}

/// Mở Bảng Kỷ niệm & Chuỗi ngày trò chuyện cùng nhau (`ChatStreakDetailSheet`).
Future<void> showChatStreakDetailSheet(
  BuildContext context, {
  required String roomTitle,
  required Map<String, dynamic> streak,
  required Future<void> Function() onSendSpark,
  Future<Map<String, dynamic>?> Function()? onRestoreFreeze,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _ChatStreakDetailSheet(
      roomTitle: roomTitle,
      initialStreak: streak,
      onSendSpark: onSendSpark,
      onRestoreFreeze: onRestoreFreeze,
    ),
  );
}

class _ChatStreakDetailSheet extends StatefulWidget {
  const _ChatStreakDetailSheet({
    required this.roomTitle,
    required this.initialStreak,
    required this.onSendSpark,
    this.onRestoreFreeze,
  });

  final String roomTitle;
  final Map<String, dynamic> initialStreak;
  final Future<void> Function() onSendSpark;
  final Future<Map<String, dynamic>?> Function()? onRestoreFreeze;

  @override
  State<_ChatStreakDetailSheet> createState() => _ChatStreakDetailSheetState();
}

class _ChatStreakDetailSheetState extends State<_ChatStreakDetailSheet> {
  late Map<String, dynamic> _streak;
  bool _busy = false;
  String? _feedback;

  @override
  void initState() {
    super.initState();
    _streak = Map<String, dynamic>.from(widget.initialStreak);
  }

  List<DateTime> _last28Days() {
    final nowVn = DateTime.now().toUtc().add(const Duration(hours: 7));
    final today = DateTime.utc(nowVn.year, nowVn.month, nowVn.day);
    return List.generate(28, (i) => today.subtract(Duration(days: 27 - i)));
  }

  String _dayKey(DateTime dt) =>
      '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? AppDarkColors.surfaceElevated : AppColors.surface;
    final cardBg = isDark ? AppDarkColors.input : AppColors.backgroundAlt;
    final borderCol = isDark ? AppDarkColors.border : AppColors.border;
    final textPri = AppTheme.textPrimary(context);
    final textSec = AppTheme.textSecondary(context);

    final current = (_streak['currentStreak'] as num?)?.toInt() ?? 0;
    final longest = (_streak['longestStreak'] as num?)?.toInt() ?? current;
    final totalDays = (_streak['totalActiveDays'] as num?)?.toInt() ?? 0;
    final daysTogether = (_streak['daysTogether'] as num?)?.toInt() ?? 1;
    final nextMilestone = (_streak['nextMilestone'] as num?)?.toInt() ?? 3;
    final milestoneLabel = (_streak['milestoneLabel'] ?? 'Khởi đầu Tia lửa').toString();
    final tierIcon = (_streak['tierIcon'] ?? '🔥').toString();
    final status = (_streak['status'] ?? 'INACTIVE').toString().toUpperCase();
    final hoursLeft = (_streak['hoursLeftToday'] as num?)?.toInt() ?? 12;
    final canRestore = _streak['canRestoreWithFreeze'] == true;
    final freezesLeft = (_streak['freezesRemaining'] as num?)?.toInt() ?? 1;
    final lastBroken = (_streak['lastBrokenStreak'] as num?)?.toInt() ?? 0;
    final activeSet = ((_streak['activeDaysHistory'] as List?) ?? const [])
        .map((e) => e.toString())
        .toSet();

    final progress = nextMilestone > 0 ? (current / nextMilestone).clamp(0.0, 1.0) : 0.0;
    final days28 = _last28Days();

    String statusLine;
    Color statusColor;
    if (status == 'COMPLETED_TODAY') {
      statusLine = 'Hôm nay hai bên đã giữ lửa thành công! Tiếp tục ngày mai nhé.';
      statusColor = const Color(0xFF10B981);
    } else if (status == 'WAITING_PEER') {
      statusLine = 'Bạn đã nhắn hôm nay — chỉ cần người kia phản hồi để chốt chuỗi!';
      statusColor = const Color(0xFF0284C7);
    } else if (status == 'AT_RISK') {
      statusLine = '⏳ Còn $hoursLeft giờ nữa hết ngày VN! Nhắn tin ngay kẻo đứt chuỗi $current ngày.';
      statusColor = const Color(0xFFD97706);
    } else if (status == 'RESTORABLE') {
      statusLine = 'Chuỗi $lastBroken ngày vừa gián đoạn 1 ngày. Bạn có $freezesLeft Khiên để khôi phục!';
      statusColor = const Color(0xFF7C3AED);
    } else {
      statusLine = 'Cùng nhắn tin mỗi ngày để thắp lửa chuỗi kỷ niệm với ${widget.roomTitle}!';
      statusColor = textSec;
    }

    return Padding(
      padding: EdgeInsets.only(
        left: 12,
        right: 12,
        top: 12,
        bottom: MediaQuery.of(context).viewInsets.bottom + 12,
      ),
      child: Container(
        key: const Key('chat_streak_detail_sheet'),
        decoration: BoxDecoration(
          color: sheetBg,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: borderCol),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: borderCol,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Hero card
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFFEA580C), Color(0xFFF59E0B)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(tierIcon, style: const TextStyle(fontSize: 32)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Chuỗi $current ngày liên tiếp',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 19,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              Text(
                                '$milestoneLabel · ${widget.roomTitle}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.92),
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 7,
                        backgroundColor: Colors.white.withValues(alpha: 0.28),
                        valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Mốc tiếp theo: $nextMilestone ngày (${(progress * 100).round()}%)',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.92),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Status Banner
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: statusColor.withValues(alpha: 0.3)),
                ),
                child: Text(
                  statusLine,
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // 3 stats row
              Row(
                children: [
                  Expanded(
                    child: _StatTile(
                      label: 'Kỷ lục',
                      value: '$longest ngày',
                      bg: cardBg,
                      border: borderCol,
                      textPri: textPri,
                      textSec: textSec,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _StatTile(
                      label: 'Đã nhắn',
                      value: '$totalDays ngày',
                      bg: cardBg,
                      border: borderCol,
                      textPri: textPri,
                      textSec: textSec,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _StatTile(
                      label: 'Bên nhau',
                      value: '$daysTogether ngày',
                      bg: cardBg,
                      border: borderCol,
                      textPri: textPri,
                      textSec: textSec,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // 28-day Heatmap
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Lịch giữ lửa 28 ngày gần nhất',
                      style: AppTextStyles.bodyStrong.copyWith(color: textPri, fontSize: 13.5),
                    ),
                  ),
                  Text(
                    '🛡️ Khiên còn: $freezesLeft/tháng',
                    style: AppTextStyles.caption.copyWith(color: textSec),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Container(
                key: const Key('chat_streak_heatmap'),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: borderCol),
                ),
                child: GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: days28.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 7,
                    mainAxisSpacing: 6,
                    crossAxisSpacing: 6,
                    childAspectRatio: 1.25,
                  ),
                  itemBuilder: (_, idx) {
                    final dt = days28[idx];
                    final key = _dayKey(dt);
                    final active = activeSet.contains(key);
                    return Container(
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: active
                            ? const Color(0xFFEA580C)
                            : (isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0)),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        active ? '🔥' : '${dt.day}',
                        style: TextStyle(
                          fontSize: active ? 12 : 10.5,
                          fontWeight: FontWeight.w700,
                          color: active ? Colors.white : textSec,
                        ),
                      ),
                    );
                  },
                ),
              ),

              if (_feedback != null) ...[
                const SizedBox(height: 10),
                Text(
                  _feedback!,
                  style: const TextStyle(
                    color: Color(0xFF10B981),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
              const SizedBox(height: 14),

              // Actions
              if (canRestore && widget.onRestoreFreeze != null) ...[
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    key: const Key('streak_restore_freeze_btn'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF7C3AED),
                      foregroundColor: Colors.white,
                    ),
                    onPressed: _busy
                        ? null
                        : () async {
                            setState(() => _busy = true);
                            try {
                              final updated = await widget.onRestoreFreeze!();
                              if (!mounted) return;
                              setState(() {
                                if (updated != null) _streak = updated;
                                _feedback = '🛡️ Đã khôi phục chuỗi thành công!';
                                _busy = false;
                              });
                            } catch (e) {
                              if (!mounted) return;
                              setState(() {
                                _feedback = e.toString().replaceFirst('Exception: ', '');
                                _busy = false;
                              });
                            }
                          },
                    icon: const Icon(Icons.shield_rounded, size: 18),
                    label: Text('Dùng Khiên khôi phục chuỗi $lastBroken ngày'),
                  ),
                ),
                const SizedBox(height: 8),
              ],

              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Đóng'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton.icon(
                      key: const Key('streak_send_spark_btn'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFEA580C),
                        foregroundColor: Colors.white,
                      ),
                      onPressed: _busy
                          ? null
                          : () async {
                              setState(() => _busy = true);
                              await widget.onSendSpark();
                              if (context.mounted) Navigator.of(context).pop();
                            },
                      icon: const Icon(Icons.local_fire_department_rounded, size: 18),
                      label: const Text('Gửi tia lửa giữ chuỗi'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.label,
    required this.value,
    required this.bg,
    required this.border,
    required this.textPri,
    required this.textSec,
  });

  final String label;
  final String value;
  final Color bg;
  final Color border;
  final Color textPri;
  final Color textSec;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border),
      ),
      child: Column(
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: textPri, fontSize: 13.5, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: textSec, fontSize: 11),
          ),
        ],
      ),
    );
  }
}
