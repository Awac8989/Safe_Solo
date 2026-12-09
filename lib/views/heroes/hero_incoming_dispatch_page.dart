import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/app_theme.dart';
import '../../core/providers/app_provider.dart';
import '../../services/api_service.dart';
import '../../services/native_alarm_bridge.dart';
import 'hero_workspace_page.dart';

/// Nhóm 29: Màn hình Đánh thức Toàn màn hình cho Hiệp sĩ khi nhận lệnh HERO_DISPATCH_REQUEST.
/// Hiển thị CHỈ thông tin Tầng 1 đã làm mờ (khoảng cách, khu vực, loại sự cố, mức độ, vai trò)
/// kèm đếm ngược 30 giây, nút NHẬN CA 1 chạm và nút TỪ CHỐI CÓ LÝ DO (0 phạt điểm -> chuyển lượt ngay).
class HeroIncomingDispatchPage extends StatefulWidget {
  final Map<String, dynamic> dispatchPayload;
  final VoidCallback? onAcceptedNavigate;

  const HeroIncomingDispatchPage({
    super.key,
    required this.dispatchPayload,
    this.onAcceptedNavigate,
  });

  @override
  State<HeroIncomingDispatchPage> createState() => _HeroIncomingDispatchPageState();
}

class _HeroIncomingDispatchPageState extends State<HeroIncomingDispatchPage> {
  static const int _initialSeconds = 30;
  late int _totalSeconds;
  late int _secondsLeft;
  Timer? _countdownTimer;
  bool _isSubmitting = false;
  bool _showDeclineReasons = false;
  String? _statusFeedback;

  int get _ambushRiskScore =>
      (num.tryParse('${widget.dispatchPayload['ambushRiskScore'] ?? 0}') ?? 0).round();

  bool get _isAmbushOrBuddyRequired =>
      _ambushRiskScore >= 60 || widget.dispatchPayload['isBuddyDispatchRequired'] == true;

  String? get _etaLabel {
    final eta = num.tryParse(
      '${widget.dispatchPayload['estimatedEtaMinutes'] ?? widget.dispatchPayload['predictedEtaMin'] ?? ''}',
    );
    if (eta != null && eta > 0) {
      return '~${eta.round()} phút';
    }
    return null;
  }

  List<String> get _matchReasons {
    final raw = widget.dispatchPayload['matchReasons'];
    if (raw is List) {
      return raw.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).take(3).toList();
    }
    return const [];
  }

  List<String> get _recommendedGear {
    final raw = widget.dispatchPayload['recommendedGear'];
    if (raw is List) {
      return raw.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).take(3).toList();
    }
    return const [];
  }

  String get _incidentId =>
      (widget.dispatchPayload['incidentId'] ?? widget.dispatchPayload['id'] ?? '').toString();

  String get _severityLevel =>
      (widget.dispatchPayload['severityLevel'] ?? 'P1_CRITICAL').toString().toUpperCase();

  String get _incidentType =>
      (widget.dispatchPayload['incidentType'] ?? 'SOS_KHAN_CAP').toString();

  String get _responderRole =>
      (widget.dispatchPayload['responderRoleOffered'] ?? 'PRIMARY_RESPONDER').toString();

  String get _approxArea =>
      (widget.dispatchPayload['approxAddress'] ?? 'Khu vực lân cận (tọa độ làm mờ)').toString();

  String get _distanceLabel {
    final meters = num.tryParse('${widget.dispatchPayload['distanceMeters'] ?? ''}');
    if (meters != null && meters > 0) {
      return meters >= 1000
          ? '${(meters / 1000).toStringAsFixed(1)} km'
          : '${meters.round()} m';
    }
    final km = num.tryParse('${widget.dispatchPayload['distanceKm'] ?? ''}');
    if (km != null && km > 0) {
      return km < 1 ? '${(km * 1000).round()} m' : '${km.toStringAsFixed(1)} km';
    }
    return 'Gần bạn';
  }

  String get _roleBadgeLabel {
    switch (_responderRole) {
      case 'SUPPORT_AED_GUIDE':
        return 'VAI TRÒ: HIỆP SĨ 2 · LẤY AED & DẪN 115';
      case 'BACKUP_RESPONDER':
        return 'VAI TRÒ: CHI VIỆN HIỆN TRƯỜNG KHẨN';
      default:
        return 'VAI TRÒ: HIỆP SĨ CHÍNH · SƠ CỨU TRỰC TIẾP';
    }
  }

  @override
  void initState() {
    super.initState();
    int initialLeft = _initialSeconds;
    final exp = DateTime.tryParse('${widget.dispatchPayload['expiresAt'] ?? ''}');
    if (exp != null) {
      final diffSec = exp.difference(DateTime.now()).inSeconds;
      if (diffSec >= 5 && diffSec <= 45) {
        initialLeft = diffSec;
      }
    }
    _totalSeconds = initialLeft;
    _secondsLeft = initialLeft;
    unawaited(NativeAlarmBridge.instance.setEmergencyLockScreenMode(true));
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_secondsLeft <= 1) {
        timer.cancel();
        unawaited(NativeAlarmBridge.instance.stopHeroDispatchChime());
        unawaited(NativeAlarmBridge.instance.setEmergencyLockScreenMode(false));
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop(false);
        }
      } else {
        setState(() => _secondsLeft -= 1);
      }
    });
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    unawaited(NativeAlarmBridge.instance.stopHeroDispatchChime());
    unawaited(NativeAlarmBridge.instance.setEmergencyLockScreenMode(false));
    super.dispose();
  }

  Future<void> _handleAccept() async {
    if (_isSubmitting || _incidentId.isEmpty) return;
    HapticFeedback.heavyImpact();
    _countdownTimer?.cancel();
    unawaited(NativeAlarmBridge.instance.stopHeroDispatchChime());
    setState(() {
      _isSubmitting = true;
      _statusFeedback = 'Đang khóa ca cứu nạn nguyên tử...';
    });

    try {
      final provider = context.read<AppProvider>();
      final result = await ApiService.instance.acceptRadarIncident(
        _incidentId,
        userId: provider.user?.id,
      );
      if (!mounted) return;
      final nav = Navigator.of(context);
      if (widget.onAcceptedNavigate != null) {
        nav.pop(true);
        widget.onAcceptedNavigate!();
        return;
      }
      nav.pushReplacement(
        MaterialPageRoute(
          builder: (_) => HeroWorkspacePage(
            initialAcceptedMissionPacket: result,
            initialTabIndex: 1,
          ),
        ),
      );
    } catch (err) {
      if (!mounted) return;
      final msg = err.toString();
      final isTaken = msg.contains('409') || msg.contains('đã được tiếp nhận');
      setState(() {
        _isSubmitting = false;
        _statusFeedback = isTaken
            ? 'Hiệp sĩ khác vừa nhận ca này — cảm ơn bạn đã sẵn sàng!'
            : 'Không thể nhận ca: $msg';
      });
      if (isTaken) {
        await Future.delayed(const Duration(seconds: 2));
        if (mounted && Navigator.of(context).canPop()) {
          Navigator.of(context).pop(false);
        }
      }
    }
  }

  Future<void> _handleDecline(String reasonCode, String reasonLabel) async {
    if (_isSubmitting) return;
    HapticFeedback.mediumImpact();
    _countdownTimer?.cancel();
    unawaited(NativeAlarmBridge.instance.stopHeroDispatchChime());
    setState(() {
      _isSubmitting = true;
      _statusFeedback = 'Đang chuyển lượt cho Hiệp sĩ gần nhất ($reasonLabel)...';
    });
    try {
      final provider = context.read<AppProvider>();
      if (_incidentId.isNotEmpty) {
        await ApiService.instance.declineRadarIncident(
          _incidentId,
          reason: reasonCode,
          userId: provider.user?.id,
        );
      }
    } catch (_) {
      // Non-blocking decline
    }
    if (mounted && Navigator.of(context).canPop()) {
      Navigator.of(context).pop(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isP1 = _severityLevel.contains('P1');
    final accent = isP1 ? const Color(0xFFEF4444) : const Color(0xFFF59E0B);

    return PopScope(
      canPop: false,
      child: Scaffold(
        key: const Key('hero_incoming_dispatch_page'),
        backgroundColor: const Color(0xFF0A1220),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Header badge + countdown ring
                Row(
                  children: [
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: accent, width: 1.5),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.emergency_share_rounded, color: accent, size: 15),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                isP1 ? 'P1 · NGUY KỊCH' : _severityLevel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: accent,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12,
                                  letterSpacing: 0.4,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.45)),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.notifications_active_rounded, color: Color(0xFF34D399), size: 13),
                          SizedBox(width: 4),
                          Text(
                            'DND',
                            style: TextStyle(
                              color: Color(0xFF34D399),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        '${_secondsLeft}s',
                        key: const Key('hero_dispatch_countdown_text'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 16,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: (_secondsLeft / (_totalSeconds > 0 ? _totalSeconds : 1)).clamp(0.0, 1.0),
                    minHeight: 5,
                    backgroundColor: Colors.white12,
                    valueColor: AlwaysStoppedAnimation<Color>(accent),
                  ),
                ),
                const SizedBox(height: 14),

                // Main Dispatch Card (Tier-1 Fuzzed Info ONLY — Zero PII Leak)
                Expanded(
                  child: SingleChildScrollView(
                    child: Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: const Color(0xFF111C2E),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: accent.withValues(alpha: 0.5), width: 1.5),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: AppColors.primary.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              _roleBadgeLabel,
                              style: const TextStyle(
                                color: Color(0xFF34D399),
                                fontWeight: FontWeight.w800,
                                fontSize: 11.5,
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'CÓ NGƯỜI GẶP NẠN CẦN CỨU!',
                            style: TextStyle(
                              color: accent,
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.8,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _incidentType.replaceAll('_', ' '),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 24,
                              fontWeight: FontWeight.w900,
                              height: 1.2,
                            ),
                          ),
                          const SizedBox(height: 18),
                          Row(
                            children: [
                              Expanded(
                                child: _MetricPill(
                                  icon: Icons.near_me_rounded,
                                  label: 'Khoảng cách',
                                  value: _distanceLabel,
                                  color: const Color(0xFF34D399),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: _MetricPill(
                                  icon: _etaLabel != null ? Icons.timer_rounded : Icons.shield_outlined,
                                  label: _etaLabel != null ? 'Dự kiến ETA' : 'Bảo mật Tầng 1',
                                  value: _etaLabel ?? 'Tọa độ làm mờ',
                                  color: const Color(0xFF60A5FA),
                                ),
                              ),
                            ],
                          ),
                          if (_isAmbushOrBuddyRequired) ...[
                            const SizedBox(height: 12),
                            Container(
                              key: const Key('hero_dispatch_ambush_banner'),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFF7F1D1D).withValues(alpha: 0.55),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: const Color(0xFFF87171), width: 1.4),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Icon(Icons.gpp_maybe_rounded, color: Color(0xFFFDE047), size: 19),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'CẢNH BÁO AN TOÀN 3S (Rủi ro $_ambushRiskScore/100): Yêu cầu đi đôi Buddy-Pair, không tiến vào một mình khi chưa xác minh!',
                                      style: const TextStyle(
                                        color: Color(0xFFFEE2E2),
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          if (_matchReasons.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: _matchReasons
                                  .map(
                                    (reason) => Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF38BDF8).withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(999),
                                        border: Border.all(color: const Color(0xFF38BDF8).withValues(alpha: 0.45)),
                                      ),
                                      child: Text(
                                        '✓ $reason',
                                        style: const TextStyle(
                                          color: Color(0xFFBAE6FD),
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  )
                                  .toList(),
                            ),
                          ],
                          if (_recommendedGear.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Container(
                              key: const Key('hero_dispatch_recommended_gear'),
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                              decoration: BoxDecoration(
                                color: const Color(0xFF065F46).withValues(alpha: 0.25),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.45)),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Icon(Icons.medical_services_rounded, color: Color(0xFF34D399), size: 17),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Trang bị gợi ý: ${_recommendedGear.join(" · ")}',
                                      style: const TextStyle(
                                        color: Color(0xFFD1FAE5),
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 14),
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.05),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(Icons.location_on_outlined, color: Color(0xFFFBBF24), size: 20),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'Khu vực sự cố (số nhà & mã cửa chỉ mở sau khi nhận ca)',
                                        style: TextStyle(color: Color(0xFF94A3B8), fontSize: 11.5),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        _approxArea,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 14.5,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (widget.dispatchPayload['backupNote'] != null) ...[
                            const SizedBox(height: 12),
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF59E0B).withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                '🆘 Yêu cầu chi viện: ${widget.dispatchPayload['backupNote']}',
                                style: const TextStyle(
                                  color: Color(0xFFFDE68A),
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ],
                          if (_statusFeedback != null) ...[
                            const SizedBox(height: 14),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                _statusFeedback!,
                                style: const TextStyle(color: Colors.white, fontSize: 13),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 16),

                // Primary 1-Hand Accept CTA
                SizedBox(
                  height: 60,
                  child: ElevatedButton.icon(
                    key: const Key('hero_dispatch_accept_btn'),
                    onPressed: _isSubmitting ? null : _handleAccept,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                      elevation: 0,
                    ),
                    icon: _isSubmitting
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                          )
                        : const Icon(Icons.check_circle_rounded, size: 26),
                    label: const Text(
                      'NHẬN CA CỨU NẠN NGAY',
                      style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900, letterSpacing: 0.4),
                    ),
                  ),
                ),

                const SizedBox(height: 12),

                // Decline with Reason (0 penalty -> instant handoff to next hero)
                if (!_showDeclineReasons)
                  SizedBox(
                    height: 50,
                    child: OutlinedButton.icon(
                      key: const Key('hero_dispatch_decline_toggle_btn'),
                      onPressed: _isSubmitting
                          ? null
                          : () => setState(() => _showDeclineReasons = true),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFCBD5E1),
                        side: const BorderSide(color: Color(0xFF475569)),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      ),
                      icon: const Icon(Icons.swap_horiz_rounded, size: 20),
                      label: const Text(
                        'Từ chối — Chuyển ngay Hiệp sĩ khác (0 phạt)',
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                  )
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _DeclineChip(
                        label: '🚗 Đang lái xe',
                        onTap: () => _handleDecline('DRIVING', 'Đang lái xe'),
                      ),
                      _DeclineChip(
                        label: '📍 Quá xa / Tắc đường',
                        onTap: () => _handleDecline('TOO_FAR', 'Quá xa'),
                      ),
                      _DeclineChip(
                        label: '👨‍👩‍👧 Đang bận việc gấp',
                        onTap: () => _handleDecline('BUSY', 'Đang bận'),
                      ),
                      _DeclineChip(
                        label: '🧰 Thiếu dụng cụ sơ cứu',
                        onTap: () => _handleDecline('NO_GEAR', 'Thiếu dụng cụ'),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MetricPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color color;

  const _MetricPill({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 16),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: color, fontSize: 11.5, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}

class _DeclineChip extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _DeclineChip({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return ActionChip(
      label: Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
      backgroundColor: const Color(0xFF1E293B),
      side: const BorderSide(color: Color(0xFF475569)),
      onPressed: onTap,
    );
  }
}
