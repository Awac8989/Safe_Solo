import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// ============================================================================
/// NHÓM 34 — OVERLAYS SMART CHECK-IN 4 TẦNG, LIVE JOURNEY 30S & THIÊN TAI
/// Tối ưu cho mặt đồng hồ tròn Samsung Galaxy Watch 5 (SM-R900 · 192–225dp).
/// ============================================================================

class WatchCheckinAlarmOverlay extends StatefulWidget {
  const WatchCheckinAlarmOverlay({
    super.key,
    required this.side,
    required this.hPad,
    required this.alarm,
    required this.onCheckin,
    required this.onSnooze,
    required this.onDismiss,
  });

  final double side;
  final double hPad;
  final Map<String, dynamic> alarm;
  final void Function(String mood) onCheckin;
  final void Function(int minutes) onSnooze;
  final VoidCallback onDismiss;

  @override
  State<WatchCheckinAlarmOverlay> createState() => _WatchCheckinAlarmOverlayState();
}

class _WatchCheckinAlarmOverlayState extends State<WatchCheckinAlarmOverlay> {
  String _selectedMood = 'calm';

  @override
  Widget build(BuildContext context) {
    final isCompact = widget.side < 240;
    final tier = (widget.alarm['tier'] as num?)?.toInt() ?? 1;
    final isOverdue = widget.alarm['isOverdue'] == true || tier >= 3;
    final message = widget.alarm['message']?.toString() ??
        (isOverdue ? 'Quá hạn điểm danh an toàn!' : 'Đến giờ điểm danh an toàn');
    final accent = isOverdue ? const Color(0xFFEF4444) : const Color(0xFFF59E0B);

    return Container(
      key: const Key('watch_checkin_alarm_overlay'),
      color: isOverdue ? const Color(0xFF3B0A0A) : const Color(0xFF1F1606),
      padding: EdgeInsets.symmetric(horizontal: widget.hPad + 4, vertical: isCompact ? 18 : 22),
      child: Center(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isOverdue ? Icons.notifications_active_rounded : Icons.schedule_rounded,
                color: accent,
                size: isCompact ? 20 : 26,
              ),
              const SizedBox(height: 3),
              Text(
                isOverdue ? 'QUÁ HẠN ĐIỂM DANH (L3)' : 'NHẮC ĐIỂM DANH (L$tier)',
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: accent,
                  fontSize: isCompact ? 10.5 : 11.5,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                message,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: Colors.white, fontSize: isCompact ? 11 : 12),
              ),
              const SizedBox(height: 5),
              // Chọn nhanh tâm trạng 1 chạm
              Wrap(
                spacing: 4,
                runSpacing: 4,
                alignment: WrapAlignment.center,
                children: [
                  _moodChip('happy', '😊 Ổn', isCompact),
                  _moodChip('tired', '😴 Mệt', isCompact),
                  _moodChip('sick', '🤒 Bất ổn', isCompact),
                ],
              ),
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  key: const Key('watch_checkin_alarm_confirm_btn'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    minimumSize: Size(44, isCompact ? 34 : 40),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                  ),
                  onPressed: () {
                    HapticFeedback.mediumImpact();
                    widget.onCheckin(_selectedMood);
                  },
                  child: Text(
                    '✓ TÔI AN TOÀN',
                    style: TextStyle(fontSize: isCompact ? 11 : 12, fontWeight: FontWeight.w900),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      key: const Key('watch_checkin_alarm_snooze_btn'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFFDE047),
                        side: const BorderSide(color: Color(0xFFF59E0B)),
                        minimumSize: Size(40, isCompact ? 30 : 36),
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      ),
                      onPressed: () => widget.onSnooze(30),
                      child: Text(
                        '+30p Hoãn',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: isCompact ? 10 : 11, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  SizedBox(
                    height: isCompact ? 30 : 36,
                    child: TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white70,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                      ),
                      onPressed: widget.onDismiss,
                      child: Text('Ẩn', style: TextStyle(fontSize: isCompact ? 10 : 11)),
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

  Widget _moodChip(String key, String label, bool isCompact) {
    final active = _selectedMood == key;
    return InkWell(
      onTap: () => setState(() => _selectedMood = key),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: isCompact ? 6 : 8, vertical: 3),
        decoration: BoxDecoration(
          color: active ? const Color(0xFF0EA5E9) : const Color(0xFF1E293B),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: active ? Colors.white : const Color(0xFF334155)),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: Colors.white,
            fontSize: isCompact ? 9.5 : 10.5,
            fontWeight: active ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class WatchRouteDeviationOverlay extends StatefulWidget {
  const WatchRouteDeviationOverlay({
    super.key,
    required this.side,
    required this.hPad,
    required this.deviation,
    required this.onSafe,
    required this.onTriggerSos,
  });

  final double side;
  final double hPad;
  final Map<String, dynamic> deviation;
  final VoidCallback onSafe;
  final VoidCallback onTriggerSos;

  @override
  State<WatchRouteDeviationOverlay> createState() => _WatchRouteDeviationOverlayState();
}

class _WatchRouteDeviationOverlayState extends State<WatchRouteDeviationOverlay> {
  late int _secondsLeft;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _secondsLeft = (widget.deviation['graceSeconds'] as num?)?.toInt() ?? 30;
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_secondsLeft > 1) {
        setState(() => _secondsLeft--);
      } else {
        t.cancel();
        widget.onTriggerSos();
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isCompact = widget.side < 240;
    final reason = widget.deviation['reason']?.toString() ?? 'Phát hiện lệch tuyến / dừng bất thường';

    return Container(
      key: const Key('watch_route_deviation_overlay'),
      color: const Color(0xFF1E1B4B),
      padding: EdgeInsets.symmetric(horizontal: widget.hPad + 4, vertical: isCompact ? 18 : 22),
      child: Center(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.alt_route_rounded, color: const Color(0xFFFBBF24), size: isCompact ? 20 : 26),
              const SizedBox(height: 2),
              Text(
                'BẠN VẪN ỔN CHỨ?',
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: isCompact ? 11.5 : 13,
                  fontWeight: FontWeight.w900,
                ),
              ),
              Text(
                '$_secondsLeft s',
                style: TextStyle(
                  color: const Color(0xFFFDE047),
                  fontSize: isCompact ? 18 : 24,
                  fontWeight: FontWeight.w900,
                ),
              ),
              Text(
                reason,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: const Color(0xFFCBD5E1), fontSize: isCompact ? 10 : 11),
              ),
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  key: const Key('watch_journey_check_safe_btn'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    minimumSize: Size(44, isCompact ? 34 : 40),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                  ),
                  onPressed: widget.onSafe,
                  child: Text(
                    '✓ TÔI VẪN ỔN',
                    style: TextStyle(fontSize: isCompact ? 11 : 12, fontWeight: FontWeight.w900),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFDC2626),
                    foregroundColor: Colors.white,
                    minimumSize: Size(44, isCompact ? 32 : 36),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                  ),
                  onPressed: widget.onTriggerSos,
                  child: Text(
                    '🚨 GỌI SOS NGAY',
                    style: TextStyle(fontSize: isCompact ? 10.5 : 11.5, fontWeight: FontWeight.w800),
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

class WatchDisasterAlertOverlay extends StatelessWidget {
  const WatchDisasterAlertOverlay({
    super.key,
    required this.side,
    required this.hPad,
    required this.alert,
    required this.onSafeAck,
    required this.onNeedHelp,
    required this.onDismiss,
  });

  final double side;
  final double hPad;
  final Map<String, dynamic> alert;
  final VoidCallback onSafeAck;
  final VoidCallback onNeedHelp;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final isCompact = side < 240;
    final severity = alert['severity']?.toString().toUpperCase() ?? 'CRITICAL';
    final isCritical = severity == 'CRITICAL';
    final title = alert['title']?.toString() ?? 'Cảnh báo thiên tai khẩn cấp';
    final advice = alert['safetyAdvice']?.toString() ?? 'Di chuyển tới nơi cao ráo, tránh khu vực ngập sâu.';
    final address = alert['address']?.toString() ?? '';

    return Container(
      key: const Key('watch_disaster_alert_overlay'),
      color: isCritical ? const Color(0xFF450A0A) : const Color(0xFF422006),
      padding: EdgeInsets.symmetric(horizontal: hPad + 4, vertical: isCompact ? 18 : 22),
      child: Center(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.flood_rounded,
                    color: isCritical ? const Color(0xFFFCA5A5) : const Color(0xFFFCD34D),
                    size: isCompact ? 16 : 20,
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      'ADMIN 115/114',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: isCritical ? const Color(0xFFFCA5A5) : const Color(0xFFFCD34D),
                        fontSize: isCompact ? 10 : 11,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                title,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: isCompact ? 11.5 : 12.5,
                  fontWeight: FontWeight.w900,
                ),
              ),
              if (address.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  address,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: const Color(0xFFCBD5E1), fontSize: isCompact ? 9.5 : 10.5),
                ),
              ],
              const SizedBox(height: 3),
              Text(
                advice,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: const Color(0xFFFEE2E2), fontSize: isCompact ? 10 : 11),
              ),
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  key: const Key('watch_disaster_safe_btn'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF059669),
                    foregroundColor: Colors.white,
                    minimumSize: Size(44, isCompact ? 34 : 38),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                  ),
                  onPressed: onSafeAck,
                  child: Text(
                    '✓ TÔI AN TOÀN',
                    style: TextStyle(fontSize: isCompact ? 11 : 12, fontWeight: FontWeight.w900),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton(
                      key: const Key('watch_disaster_need_help_btn'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFDC2626),
                        foregroundColor: Colors.white,
                        minimumSize: Size(40, isCompact ? 30 : 34),
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      ),
                      onPressed: onNeedHelp,
                      child: Text(
                        '🚨 Cần cứu hộ',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: isCompact ? 10 : 11, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  SizedBox(
                    height: isCompact ? 30 : 34,
                    child: TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white70,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                      ),
                      onPressed: onDismiss,
                      child: Text('Đóng', style: TextStyle(fontSize: isCompact ? 10 : 11)),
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
