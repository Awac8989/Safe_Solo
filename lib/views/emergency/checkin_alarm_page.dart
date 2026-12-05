import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/providers/app_provider.dart';
import '../../core/widgets/top_toast.dart';
import '../../services/native_alarm_bridge.dart';
import '../sos_map/sos_map_page.dart';

/// Nhóm 27: Màn hình Báo thức Điểm danh An toàn toàn màn hình (đánh thức màn hình khóa).
/// Thiết kế tông hổ phách / ngọc lục bảo êm ái như báo thức sáng — tách biệt hoàn toàn màn hình đỏ SOS.
class CheckinAlarmPage extends StatefulWidget {
  const CheckinAlarmPage({
    super.key,
    this.alarmPayload = const {},
  });

  final Map<String, dynamic> alarmPayload;

  @override
  State<CheckinAlarmPage> createState() => _CheckinAlarmPageState();
}

class _CheckinAlarmPageState extends State<CheckinAlarmPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;
  Timer? _clockTimer;
  DateTime _now = DateTime.now();
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
    unawaited(NativeAlarmBridge.instance.setEmergencyLockScreenMode(true));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.alarmPayload['alreadyRinging'] == true) return;
      final user = context.read<AppProvider>().user;
      unawaited(
        NativeAlarmBridge.instance.playCheckinSound(
          soundStyle: '${widget.alarmPayload['soundStyle'] ?? user?.checkinSoundStyle ?? 'CLASSIC_ALARM'}',
          soundUri: user?.checkinSoundUri,
          voicePrompt: user?.checkinVoicePrompt ?? false,
          bypassSilent: user?.checkinBypassSilentOnOverdue ?? true,
          level: (widget.alarmPayload['level'] as num?)?.toInt() ?? 2,
        ),
      );
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _pulseCtrl.dispose();
    unawaited(NativeAlarmBridge.instance.stopCheckinSound());
    unawaited(NativeAlarmBridge.instance.setEmergencyLockScreenMode(false));
    super.dispose();
  }

  Future<void> _confirmSafe() async {
    if (_submitting) return;
    setState(() => _submitting = true);
    unawaited(NativeAlarmBridge.instance.stopCheckinSound());
    try {
      await context.read<AppProvider>().checkIn(type: 'HARD_TAP');
      if (!mounted) return;
      TopToast.show(context, message: '✅ Đã xác nhận an toàn & tắt chuông báo thức!');
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() => _submitting = false);
        TopToast.show(context, message: 'Không đồng bộ được ngay: $e');
      }
    }
  }

  Future<void> _snooze30() async {
    if (_submitting) return;
    setState(() => _submitting = true);
    unawaited(NativeAlarmBridge.instance.stopCheckinSound());
    try {
      await context.read<AppProvider>().checkIn(type: 'SNOOZE', snoozeMinutes: 30);
      if (!mounted) return;
      TopToast.show(context, message: '⏰ Đã hoãn điểm danh thêm 30 phút.');
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() => _submitting = false);
        TopToast.show(context, message: 'Lỗi hoãn điểm danh: $e');
      }
    }
  }

  Future<void> _openRealSos() async {
    if (_submitting) return;
    setState(() => _submitting = true);
    unawaited(NativeAlarmBridge.instance.stopCheckinSound());
    final provider = context.read<AppProvider>();
    unawaited(
      provider.triggerUnifiedSos(
        incidentType: 'CHECKIN_ALARM_SOS_P1',
        severityLevel: 'P1_CRITICAL',
        details: 'Người dùng bấm SOS khẩn cấp ngay từ màn hình báo thức điểm danh',
        openSosMap: false,
      ),
    );
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(builder: (_) => const SosMapPage()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final slotLabel = '${widget.alarmPayload['slotLabel'] ?? ''}'.trim();
    final overdueMin = (widget.alarmPayload['overdueMinutes'] as num?)?.toInt() ?? 0;
    final hh = _now.hour.toString().padLeft(2, '0');
    final mm = _now.minute.toString().padLeft(2, '0');

    return Scaffold(
      body: Container(
        width: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(0xFF0F2942),
              Color(0xFF143D38),
              Color(0xFF0B1926),
            ],
          ),
        ),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight - 40),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                          decoration: BoxDecoration(
                            color: Colors.amber.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: Colors.amberAccent.withValues(alpha: 0.5)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.notifications_active_rounded, color: Colors.amberAccent, size: 18),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  overdueMin > 0
                                      ? 'QUÁ HẠN ĐIỂM DANH $overdueMin PHÚT'
                                      : 'ĐẾN GIỜ ĐIỂM DANH AN TOÀN',
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.amberAccent,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12,
                                    letterSpacing: 0.6,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 22),
                        Text(
                          '$hh:$mm',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 72,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 2,
                            height: 1.0,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          slotLabel.isNotEmpty
                              ? 'Mốc điểm danh cố định: $slotLabel'
                              : 'SafeSolo kiểm tra bình an định kỳ',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.85),
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Chạm nút xanh bên dưới để tắt chuông và báo với người thân rằng bạn vẫn đang an toàn.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.72),
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    Column(
                      children: [
                        ScaleTransition(
                          scale: Tween<double>(begin: 0.97, end: 1.03).animate(
                            CurvedAnimation(parent: _pulseCtrl, curve: Curves.easeInOut),
                          ),
                          child: SizedBox(
                            width: double.infinity,
                            height: 76,
                            child: ElevatedButton.icon(
                              onPressed: _submitting ? null : _confirmSafe,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF10B981),
                                foregroundColor: Colors.white,
                                elevation: 10,
                                shadowColor: const Color(0xFF10B981).withValues(alpha: 0.5),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(24),
                                ),
                              ),
                              icon: _submitting
                                  ? const SizedBox(
                                      width: 24,
                                      height: 24,
                                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5),
                                    )
                                  : const Icon(Icons.verified_user_rounded, size: 30),
                              label: const Text(
                                'TÔI AN TOÀN (TẮT CHUÔNG)',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          height: 56,
                          child: OutlinedButton.icon(
                            onPressed: _submitting ? null : _snooze30,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.amberAccent,
                              side: BorderSide(color: Colors.amberAccent.withValues(alpha: 0.7), width: 1.6),
                              backgroundColor: Colors.amber.withValues(alpha: 0.12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(18),
                              ),
                            ),
                            icon: const Icon(Icons.snooze_rounded, size: 22),
                            label: const Text(
                              'Hoãn 30 phút (Đang bận)',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    TextButton.icon(
                      onPressed: _openRealSos,
                      style: TextButton.styleFrom(
                        foregroundColor: const Color(0xFFFCA5A5),
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                      ),
                      icon: const Icon(Icons.sos_rounded, size: 20),
                      label: const Text(
                        'Tôi đang gặp nguy hiểm — Mở SOS Khẩn Cấp',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
