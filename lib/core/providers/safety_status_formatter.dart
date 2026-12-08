/// Nhóm 64 (P2-A2): Helper định dạng trạng thái đếm ngược an toàn & tóm tắt người thân
/// tách gọn khỏi AppProvider để dễ kiểm thử đơn vị độc lập.
class SafetyStatusFormatter {
  const SafetyStatusFormatter._();

  static String formatDeadlineRemaining(DateTime nextDeadline, {DateTime? now}) {
    final diff = nextDeadline.difference(now ?? DateTime.now());
    if (diff.isNegative) return 'Quá hạn';
    final hours = diff.inHours;
    final mins = (diff.inMinutes % 60).toString().padLeft(2, '0');
    return '${hours}h ${mins}m';
  }

  static String formatGuardianSummaryLine({
    required String name,
    required int batteryLevel,
    required bool isCharging,
    required String relation,
  }) {
    final cleanName = name.trim().isEmpty ? 'Người thân' : name.trim();
    final cleanRel = relation.trim().isEmpty ? 'Bảo hộ' : relation.trim();
    final clampedBat = batteryLevel.clamp(0, 100);
    return '🟢 $cleanName: $clampedBat% ${isCharging ? '⚡' : '🔋'} • $cleanRel';
  }
}
