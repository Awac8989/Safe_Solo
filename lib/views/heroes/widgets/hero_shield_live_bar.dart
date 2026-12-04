import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/providers/app_provider.dart';
import '../../../core/widgets/top_toast.dart';
import '../../../services/api_service.dart';
import '../../../services/blackbox_service.dart';
import '../../../services/watch_sync_manager.dart';

/// Nhóm 31: Thanh Bảo vệ HeroShield Live đặt ngay đầu `HeroMissionHud`.
/// - Đếm ngược Check-in an toàn 5 phút + 1 chạm "✓ Tôi an toàn"
/// - Nút "🆘 Hero Panic" báo động Đỏ Priority 0 lên TOC + gọi chi viện/113
/// - Công tắc "● Hộp đen" ghi âm/ảnh thật gắn đúng `incidentId`
/// - Lối mở nhanh hồ sơ Bảo hiểm PEP 72h / Tai nạn hiện trường
class HeroShieldLiveBar extends StatefulWidget {
  const HeroShieldLiveBar({
    super.key,
    required this.incidentId,
    this.onOpenClaimSheet,
  });

  final String incidentId;
  final VoidCallback? onOpenClaimSheet;

  @override
  State<HeroShieldLiveBar> createState() => _HeroShieldLiveBarState();
}

class _HeroShieldLiveBarState extends State<HeroShieldLiveBar> {
  static const int _checkinCycleSeconds = 300; // 5 phút
  int _secondsLeft = _checkinCycleSeconds;
  Timer? _countdownTimer;
  bool _checkingIn = false;
  bool _panicActive = false;
  bool _blackboxRecording = false;
  int _checkinCount = 0;

  @override
  void initState() {
    super.initState();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (_secondsLeft > 0) {
        setState(() => _secondsLeft--);
      }
    });
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    super.dispose();
  }

  String _formatMinSec(int secs) {
    final m = (secs ~/ 60).toString().padLeft(2, '0');
    final s = (secs % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Future<void> _sendSafetyCheckin() async {
    if (_checkingIn) return;
    HapticFeedback.mediumImpact();
    setState(() => _checkingIn = true);
    final userId = context.read<AppProvider>().user?.id;
    try {
      if (userId != null && userId.isNotEmpty && !WatchSyncManager.kIsTesting) {
        await ApiService.instance.heroSafetyCheckin(
          userId: userId,
          incidentId: widget.incidentId,
          status: 'SAFE_OK',
        );
      }
      if (!mounted) return;
      setState(() {
        _secondsLeft = _checkinCycleSeconds;
        _panicActive = false;
        _checkinCount++;
      });
      TopToast.show(
        context,
        message: 'HeroShield: Đã xác nhận bạn an toàn (+5 phút).',
        icon: Icons.verified_user_rounded,
      );
    } catch (e) {
      if (mounted) {
        TopToast.show(context, message: 'Chưa đồng bộ check-in: $e', icon: Icons.warning_amber_rounded);
      }
    } finally {
      if (mounted) setState(() => _checkingIn = false);
    }
  }

  Future<void> _confirmAndTriggerHeroPanic() async {
    HapticFeedback.heavyImpact();
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('hero_panic_confirm_dialog'),
        backgroundColor: const Color(0xFF0F172A),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Icons.sos_rounded, color: Color(0xFFEF4444)),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'BÁO ĐỘNG ĐỎ HEROSHIELD P0',
                style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w900),
              ),
            ),
          ],
        ),
        content: const Text(
          'Phát tín hiệu KHẨN CẤP bảo vệ chính bạn tới Trung tâm TOC, tự động điều đồng đội lân cận hỗ trợ và khóa hiện trường an ninh (113).',
          style: TextStyle(color: Color(0xFFCBD5E1), fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Hủy', style: TextStyle(color: Color(0xFF94A3B8))),
          ),
          ElevatedButton.icon(
            key: const Key('hero_panic_confirm_submit_btn'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, 'AMBUSH_OR_THREAT'),
            icon: const Icon(Icons.warning_amber_rounded, size: 16),
            label: const Text('PHÁT HERO PANIC NGAY'),
          ),
        ],
      ),
    );
    if (reason == null || !mounted) return;

    final userId = context.read<AppProvider>().user?.id;
    setState(() => _panicActive = true);
    try {
      if (userId != null && userId.isNotEmpty && !WatchSyncManager.kIsTesting) {
        await ApiService.instance.triggerHeroPanic(
          userId: userId,
          incidentId: widget.incidentId,
          reason: reason,
        );
      }
      if (!mounted) return;
      TopToast.show(
        context,
        message: '🆘 Đã phát cảnh báo Đỏ P0 tới TOC & đồng đội! Lùi ra khu vực an toàn.',
        icon: Icons.sos_rounded,
      );
    } catch (_) {}
  }

  Future<void> _toggleBlackboxCapture() async {
    HapticFeedback.lightImpact();
    if (_blackboxRecording) {
      setState(() => _blackboxRecording = false);
      return;
    }
    setState(() => _blackboxRecording = true);
    final userId = context.read<AppProvider>().user?.id;
    if (userId != null && userId.isNotEmpty && !WatchSyncManager.kIsTesting) {
      unawaited(
        BlackboxService.instance
            .captureAndUploadEvidence(
              userId: userId,
              incidentId: widget.incidentId,
              triggerSource: 'MANUAL',
            )
            .catchError((_) => <String, dynamic>{}),
      );
    }
    if (mounted) {
      TopToast.show(
        context,
        message: '● Hộp đen HeroShield đang ghi nhận & niêm phong bằng chứng hiện trường.',
        icon: Icons.fiber_manual_record_rounded,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isWarning = _secondsLeft <= 60 || _panicActive;
    final borderColor = _panicActive
        ? const Color(0xFFEF4444)
        : isWarning
            ? const Color(0xFFF59E0B)
            : const Color(0xFF10B981).withValues(alpha: 0.45);

    return Container(
      key: const Key('hero_shield_live_bar'),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: _panicActive ? const Color(0xFF450A0A) : const Color(0xFF0D1B2A),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor, width: _panicActive ? 1.8 : 1.1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                _panicActive ? Icons.sos_rounded : Icons.shield_rounded,
                color: _panicActive ? const Color(0xFFFCA5A5) : const Color(0xFF34D399),
                size: 16,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _panicActive
                      ? 'HERO PANIC P0 ĐANG KÍCH HOẠT · CHỜ TOC/113'
                      : 'HEROSHIELD LIVE · Check-in sau ${_formatMinSec(_secondsLeft)}${_checkinCount > 0 ? " (✓$_checkinCount)" : ""}',
                  style: TextStyle(
                    color: _panicActive ? const Color(0xFFFECACA) : const Color(0xFFA7F3D0),
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (_panicActive)
                TextButton(
                  style: TextButton.styleFrom(
                    backgroundColor: const Color(0xFFDC2626),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    minimumSize: Size.zero,
                  ),
                  onPressed: () => launchUrl(Uri(scheme: 'tel', path: '113')),
                  child: const Text('GỌI 113', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900)),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _chipButton(
                key: const Key('hero_shield_checkin_btn'),
                icon: Icons.check_circle_rounded,
                label: _checkingIn ? 'Đang gửi...' : 'Tôi an toàn',
                bg: const Color(0xFF059669),
                onTap: _sendSafetyCheckin,
              ),
              _chipButton(
                key: const Key('hero_shield_panic_btn'),
                icon: Icons.warning_amber_rounded,
                label: 'Hero Panic',
                bg: const Color(0xFFDC2626),
                onTap: _confirmAndTriggerHeroPanic,
              ),
              _chipButton(
                key: const Key('hero_shield_blackbox_btn'),
                icon: _blackboxRecording ? Icons.fiber_manual_record_rounded : Icons.videocam_outlined,
                label: _blackboxRecording ? 'Đang ghi Hộp đen' : 'Ghi Hộp đen',
                bg: _blackboxRecording ? const Color(0xFFB91C1C) : const Color(0xFF1E293B),
                onTap: _toggleBlackboxCapture,
              ),
              if (widget.onOpenClaimSheet != null)
                _chipButton(
                  key: const Key('hero_shield_claim_btn'),
                  icon: Icons.health_and_safety_outlined,
                  label: 'PEP / Bảo hiểm',
                  bg: const Color(0xFF1E3A5F),
                  onTap: widget.onOpenClaimSheet!,
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _chipButton({
    Key? key,
    required IconData icon,
    required String label,
    required Color bg,
    required VoidCallback onTap,
  }) {
    return InkWell(
      key: key,
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13.5, color: Colors.white),
            const SizedBox(width: 5),
            Text(
              label,
              style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800),
            ),
          ],
        ),
      ),
    );
  }
}
