import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/providers/app_provider.dart';
import '../../services/api_service.dart';
import '../../services/native_alarm_bridge.dart';
import '../../services/survival_siren_service.dart';

/// Nhóm 22D: Màn hình Báo Động Đỏ Toàn Màn Hình dành riêng cho Người Bảo Hộ thật
/// khi nhận tín hiệu GUARDIAN_SOS_ALERT từ người thân / bạn bè bảo hộ.
class GuardianIncomingSosPage extends StatefulWidget {
  const GuardianIncomingSosPage({
    super.key,
    required this.alertPayload,
  });

  final Map<String, dynamic> alertPayload;

  @override
  State<GuardianIncomingSosPage> createState() => _GuardianIncomingSosPageState();
}

class _GuardianIncomingSosPageState extends State<GuardianIncomingSosPage> {
  bool _isMuted = false;
  String? _selectedAckStatus;
  bool _isSendingAck = false;
  String? _ackStatusText;
  Timer? _elapsedTimer;
  late DateTime _sosStartedAt;
  Duration _elapsed = Duration.zero;

  @override
  void initState() {
    super.initState();
    final parsedStart = DateTime.tryParse('${widget.alertPayload['triggeredAt'] ?? ''}');
    _sosStartedAt = parsedStart ?? DateTime.now();
    _elapsed = DateTime.now().difference(_sosStartedAt);
    if (_elapsed.isNegative) _elapsed = Duration.zero;
    _elapsedTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final diff = DateTime.now().difference(_sosStartedAt);
      setState(() {
        _elapsed = diff.isNegative ? Duration.zero : diff;
      });
    });
    NativeAlarmBridge.instance.setEmergencyLockScreenMode(true);
    SurvivalSirenService.instance.startSiren();
  }

  @override
  void dispose() {
    _elapsedTimer?.cancel();
    SurvivalSirenService.instance.stopSiren();
    NativeAlarmBridge.instance.setEmergencyLockScreenMode(false);
    super.dispose();
  }

  String _formatElapsed(Duration d) {
    final mins = d.inMinutes.toString().padLeft(2, '0');
    final secs = (d.inSeconds % 60).toString().padLeft(2, '0');
    return 'T+$mins:$secs';
  }

  String _incidentLabel(String raw) {
    switch (raw.toUpperCase()) {
      case 'WATCH_FALL_4PHASE':
      case 'FALL_DETECTED':
        return 'Phát hiện té ngã (Watch 5 / Điện thoại)';
      case 'SOFT_COLLAPSE_DETECTED':
        return 'Phát hiện gục mềm nghi đột quỵ (Watch 5)';
      case 'STROKE_BEFAST_EMERGENCY':
      case 'STROKE_GOLDEN_HOUR_EMERGENCY':
        return 'Cảnh báo Đột quỵ BE-FAST (Giờ Vàng 4.5h)';
      case 'DURESS_SILENT_SOS':
      case 'DURESS_PIN':
        return 'Cảnh báo bí mật (Nạn nhân đang bị đe dọa)';
      case 'DEADMAN_EXPIRED':
        return 'Quá hạn điểm danh bình an';
      case 'SAFETY_TIMER_OVERDUE':
        return 'Quá hạn Hẹn giờ An toàn không phản hồi';
      case 'WATCH_HARDWARE_SOS':
        return 'Bấm nút SOS khẩn cấp trên Galaxy Watch 5';
      case 'RESTING_HR_ANOMALY':
        return 'Nhịp tim nghỉ bất thường trên Watch 5';
      default:
        return 'Tín hiệu SOS Khẩn Cấp';
    }
  }

  Future<void> _toggleMute() async {
    setState(() => _isMuted = !_isMuted);
    if (_isMuted) {
      await SurvivalSirenService.instance.stopSiren();
    } else {
      await SurvivalSirenService.instance.startSiren();
    }
  }

  Future<void> _sendGuardianAck({
    required String status,
    required String labelVi,
  }) async {
    if (_isSendingAck) return;
    setState(() => _isSendingAck = true);
    await SurvivalSirenService.instance.stopSiren();
    _isMuted = true;

    final shareToken = '${widget.alertPayload['shareToken'] ?? ''}'.trim();
    final incidentId = '${widget.alertPayload['incidentId'] ?? ''}'.trim();
    final ackKey = shareToken.isNotEmpty ? shareToken : incidentId;
    final provider = context.read<AppProvider>();
    final guardianName = provider.user?.name ?? 'Người bảo hộ SafeSolo';
    final guardianPhone = provider.user?.phoneNumber ?? '';

    try {
      if (ackKey.isNotEmpty) {
        await ApiService.instance.postPublicGuardianAck(
          shareToken: ackKey,
          guardianName: guardianName,
          guardianPhone: guardianPhone,
          status: status,
          note: '$guardianName: $labelVi',
        );
      }
      if (!mounted) return;
      setState(() {
        _selectedAckStatus = status;
        _isSendingAck = false;
        _ackStatusText = '✓ Đã báo "$labelVi" tới nạn nhân & Trung tâm điều phối!';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _selectedAckStatus = status;
        _isSendingAck = false;
        _ackStatusText = 'Đã ghi nhận "$labelVi" cục bộ (hãy gọi ngay cho nạn nhân).';
      });
    }
  }

  Future<void> _openGuardianSbarSheet(String incidentId, String victimName) async {
    Map<String, dynamic>? sbar;
    if (incidentId.isNotEmpty) {
      try {
        sbar = await ApiService.instance.fetchIncidentSbarBrief(incidentId, audience: '115');
      } catch (_) {
        sbar = null;
      }
    }
    if (!mounted) return;
    final preview = widget.alertPayload['sbarPreview'] is Map
        ? Map<String, dynamic>.from(widget.alertPayload['sbarPreview'] as Map)
        : const <String, dynamic>{};
    final body = (sbar?['radioScript30s'] ??
            preview['radioScript30s'] ??
            preview['familySummaryVi'] ??
            widget.alertPayload['sbarOneLiner'] ??
            'Nạn nhân $victimName đang cần Cấp cứu 115 khẩn cấp. Hãy đọc ngay vị trí GPS & nhóm máu trên màn hình cho tổng đài viên 115.')
        .toString();

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF0F172A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.assignment_rounded, color: Color(0xFFFBBF24)),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'BẢN TIN BÀN GIAO SBAR 115',
                      style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w900),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    icon: const Icon(Icons.close_rounded, color: Colors.white70),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFF1E293B),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: SelectableText(
                  body,
                  style: const TextStyle(color: Colors.white, fontSize: 13.5, height: 1.5),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 46,
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: body));
                          Navigator.of(ctx).pop();
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Colors.white54),
                        ),
                        icon: const Icon(Icons.copy_rounded, size: 18),
                        label: const Text('Sao chép SBAR'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: SizedBox(
                      height: 46,
                      child: ElevatedButton.icon(
                        onPressed: () => _callVictim('115'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFDC2626),
                          foregroundColor: Colors.white,
                        ),
                        icon: const Icon(Icons.call_rounded, size: 18),
                        label: const Text('Gọi 115'),
                      ),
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

  Future<void> _callVictim(String phone) async {
    final clean = phone.replaceAll(RegExp(r'[^0-9+]'), '');
    if (clean.isEmpty) return;
    await SurvivalSirenService.instance.stopSiren();
    final directAllowed = context.read<AppProvider>().directCallEmergencyEnabled;
    final nativeRes = await NativeAlarmBridge.instance.placeEmergencyCall(
      clean,
      directIfAllowed: directAllowed,
    );
    if (nativeRes['started'] != true) {
      await launchUrl(Uri(scheme: 'tel', path: clean), mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _openGoogleMaps(double lat, double lng) async {
    final uri = Uri.parse('https://www.google.com/maps/dir/?api=1&destination=$lat,$lng');
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _openTrackingUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    final cancelledInfo = provider.lastCancelledGuardianSos;
    final incidentId = '${widget.alertPayload['incidentId'] ?? ''}';
    final isCancelled = cancelledInfo != null &&
        ('${cancelledInfo['incidentId'] ?? ''}' == incidentId ||
            '${cancelledInfo['victimId'] ?? ''}' == '${widget.alertPayload['victimId'] ?? ''}');

    if (isCancelled && !_isMuted) {
      _isMuted = true;
      SurvivalSirenService.instance.stopSiren();
    }

    final victimName = '${widget.alertPayload['victimName'] ?? 'Người thân SafeSolo'}';
    final victimPhone = '${widget.alertPayload['victimPhone'] ?? ''}';
    final incidentType = '${widget.alertPayload['incidentType'] ?? 'SOS_EMERGENCY'}';
    final trackingUrl = '${widget.alertPayload['trackingUrl'] ?? ''}';
    final covert = widget.alertPayload['covert'] == true;
    final loc = widget.alertPayload['location'] is Map
        ? Map<String, dynamic>.from(widget.alertPayload['location'] as Map)
        : null;
    final lat = (loc?['lat'] as num?)?.toDouble();
    final lng = (loc?['lng'] as num?)?.toDouble();
    final hasGps = lat != null && lng != null && (lat != 0 || lng != 0);
    final med = widget.alertPayload['medicalSnapshot'] is Map
        ? Map<String, dynamic>.from(widget.alertPayload['medicalSnapshot'] as Map)
        : const <String, dynamic>{};
    final bloodType = '${med['bloodType'] ?? 'Chưa cập nhật'}';
    final allergies = '${med['allergies'] ?? 'Chưa ghi nhận'}';
    final conditions = '${med['conditions'] ?? 'Chưa ghi nhận'}';

    final vitalsMap = widget.alertPayload['vitals'] is Map
        ? Map<String, dynamic>.from(widget.alertPayload['vitals'] as Map)
        : const <String, dynamic>{};
    final hrVal = int.tryParse('${widget.alertPayload['heartRate'] ?? vitalsMap['heartRate'] ?? ''}');
    final spo2Val = int.tryParse('${widget.alertPayload['spO2'] ?? widget.alertPayload['spo2'] ?? vitalsMap['spO2'] ?? vitalsMap['spo2'] ?? ''}');
    final batteryVal = int.tryParse('${widget.alertPayload['battery'] ?? vitalsMap['battery'] ?? ''}');
    final escalationStep =
        int.tryParse('${widget.alertPayload['guardianEscalationStep'] ?? widget.alertPayload['escalationStep'] ?? 1}') ?? 1;
    final hasAnyVitals = (hrVal != null && hrVal > 0) ||
        (spo2Val != null && spo2Val > 0) ||
        (batteryVal != null && batteryVal >= 0);

    final bgTop = isCancelled ? const Color(0xFF065F46) : const Color(0xFF991B1B);
    final bgBottom = isCancelled ? const Color(0xFF022C22) : const Color(0xFF450A0A);
    final liveRescue = provider.getGuardianLiveRescueState(incidentId);

    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [bgTop, bgBottom],
          ),
        ),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              isCancelled ? Icons.verified_user_rounded : Icons.warning_amber_rounded,
                              color: Colors.white,
                              size: 16,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                isCancelled
                                    ? 'ĐÃ HỦY BÁO ĐỘNG · AN TOÀN'
                                    : (covert ? 'CẢNH BÁO BÍ MẬT KHẨN CẤP' : 'KHẨN CẤP NGƯỜI BẢO HỘ'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 11.5,
                                  letterSpacing: 0.4,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    if (!isCancelled)
                      Container(
                        key: const Key('guardian_sos_elapsed_timer'),
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: Colors.white30),
                        ),
                        child: Text(
                          _formatElapsed(_elapsed),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    if (!isCancelled)
                      IconButton(
                        onPressed: _toggleMute,
                        tooltip: _isMuted ? 'Bật lại còi báo' : 'Tắt còi báo',
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
                        padding: const EdgeInsets.all(6),
                        icon: Icon(
                          _isMuted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                          color: Colors.white,
                          size: 21,
                        ),
                      ),
                    IconButton(
                      onPressed: () {
                        SurvivalSirenService.instance.stopSiren();
                        provider.clearIncomingGuardianSos();
                        Navigator.of(context).maybePop();
                      },
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
                      padding: const EdgeInsets.all(6),
                      icon: const Icon(Icons.close_rounded, color: Colors.white, size: 22),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Center(
                  child: Container(
                    width: 86,
                    height: 86,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: 0.18),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.45), width: 2.5),
                    ),
                    child: Icon(
                      isCancelled ? Icons.check_circle_rounded : Icons.sos_rounded,
                      color: Colors.white,
                      size: 46,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  isCancelled
                      ? '$victimName đã xác nhận AN TOÀN!'
                      : '$victimName ĐANG CẦN CỨU HỘ GẤP!',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  isCancelled
                      ? (cancelledInfo['isFalseAlarm'] == true
                          ? 'Nạn nhân vừa hủy báo động nhầm. Còi cảnh báo đã tự tắt.'
                          : 'Sự cố khẩn cấp đã được đóng lại an toàn.')
                      : _incidentLabel(incidentType),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.9),
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (escalationStep >= 2 && !isCancelled) ...[
                  const SizedBox(height: 10),
                  Container(
                    key: const Key('guardian_escalation_banner'),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    decoration: BoxDecoration(
                      color: const Color(0xFFB45309),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFFDE68A), width: 1.4),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.notifications_active_rounded, color: Color(0xFFFDE68A), size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'LEO THANG BƯỚC $escalationStep/3 — CHƯA CÓ NGƯỜI THÂN XÁC NHẬN!',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (hasAnyVitals && !isCancelled) ...[
                  const SizedBox(height: 12),
                  Container(
                    key: const Key('guardian_watch_vitals_strip'),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.32),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.white24),
                    ),
                    child: Wrap(
                      alignment: WrapAlignment.spaceAround,
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        if (hrVal != null && hrVal > 0)
                          _vitalChip(Icons.favorite_rounded, '$hrVal BPM', 'Nhịp tim', const Color(0xFFFB7185)),
                        if (spo2Val != null && spo2Val > 0)
                          _vitalChip(Icons.air_rounded, '$spo2Val%', 'SpO₂', const Color(0xFF38BDF8)),
                        if (batteryVal != null && batteryVal >= 0)
                          _vitalChip(Icons.battery_std_rounded, '$batteryVal%', 'Pin máy', const Color(0xFF34D399)),
                      ],
                    ),
                  ),
                ],
                if (covert && !isCancelled) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFFBBF24)),
                    ),
                    child: const Text(
                      '⚠️ Nạn nhân đã nhập MÃ KHẨN BÍ MẬT khi bị đe dọa. KHÔNG gọi lại gây lộ nếu nghi ngờ có kẻ xấu bên cạnh — hãy gọi 113 hoặc kiểm tra vị trí ngay!',
                      style: TextStyle(color: Color(0xFFFDE68A), fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                // Thẻ vị trí & Hồ sơ y tế thật
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.28),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _infoRow(
                        Icons.location_on_rounded,
                        'Vị trí GPS',
                        hasGps
                            ? '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}'
                            : 'Chưa lấy được GPS (hãy gọi xác minh)',
                      ),
                      const Divider(color: Colors.white24, height: 18),
                      _infoRow(Icons.bloodtype_rounded, 'Nhóm máu', bloodType),
                      const SizedBox(height: 6),
                      _infoRow(Icons.medical_information_rounded, 'Dị ứng', allergies),
                      const SizedBox(height: 6),
                      _infoRow(Icons.monitor_heart_rounded, 'Bệnh nền', conditions),
                      if (victimPhone.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        _infoRow(Icons.phone_rounded, 'Số điện thoại', victimPhone),
                      ],
                    ],
                  ),
                ),
                // Nhóm 31: Tiến trình Hiệp sĩ & Cứu hộ trực tiếp theo thời gian thực
                if (!isCancelled) ...[
                  const SizedBox(height: 12),
                  _buildLiveHeroProgressCard(liveRescue),
                ],
                if (_ackStatusText != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF10B981).withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFF34D399)),
                    ),
                    child: Text(
                      _ackStatusText!,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                if (!isCancelled) ...[
                  const Text(
                    'Xác nhận đã thấy · Phản hồi 1-chạm (dừng nhắc lặp 60s)',
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.3,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _buildAckActionButton(
                    key: const Key('guardian_ack_calling_btn'),
                    ackStatus: 'ACK_CALLING',
                    label: 'Đang gọi nạn nhân',
                    icon: Icons.phone_in_talk_rounded,
                    activeColor: const Color(0xFF0284C7),
                  ),
                  const SizedBox(height: 8),
                  _buildAckActionButton(
                    key: const Key('guardian_ack_enroute_btn'),
                    ackStatus: 'ACK_EN_ROUTE',
                    label: 'Đang tới hỗ trợ',
                    icon: Icons.directions_run_rounded,
                    activeColor: const Color(0xFF059669),
                  ),
                  const SizedBox(height: 8),
                  _buildAckActionButton(
                    key: const Key('guardian_ack_115_btn'),
                    ackStatus: 'ACK_NEED_115',
                    label: 'Đã báo Cấp cứu 115',
                    icon: Icons.local_hospital_rounded,
                    activeColor: const Color(0xFFEA580C),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 48,
                    child: OutlinedButton.icon(
                      key: const Key('guardian_open_sbar_btn'),
                      onPressed: () => _openGuardianSbarSheet(incidentId, victimName),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFFDE68A),
                        backgroundColor: Colors.black.withValues(alpha: 0.25),
                        side: const BorderSide(color: Color(0xFFFBBF24), width: 1.4),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: const Icon(Icons.assignment_rounded, size: 18),
                      label: const Text(
                        'Xem Bản tin SBAR 115 (Đọc cho Tổng đài)',
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      if (victimPhone.isNotEmpty)
                        Expanded(
                          child: SizedBox(
                            height: 48,
                            child: OutlinedButton.icon(
                              onPressed: () => _callVictim(victimPhone),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                side: const BorderSide(color: Colors.white70),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                              icon: const Icon(Icons.call_rounded, size: 18),
                              label: const Text('Gọi nạn nhân', style: TextStyle(fontWeight: FontWeight.w800)),
                            ),
                          ),
                        ),
                      if (victimPhone.isNotEmpty && hasGps) const SizedBox(width: 10),
                      if (hasGps)
                        Expanded(
                          child: SizedBox(
                            height: 48,
                            child: OutlinedButton.icon(
                              onPressed: () => _openGoogleMaps(lat, lng),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                side: const BorderSide(color: Colors.white70),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                              icon: const Icon(Icons.directions_rounded, size: 18),
                              label: const Text('Chỉ đường GPS', style: TextStyle(fontWeight: FontWeight.w800)),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 46,
                          child: OutlinedButton.icon(
                            onPressed: () => _callVictim('115'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFFFDE68A),
                              side: const BorderSide(color: Color(0xFFFBBF24)),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            icon: const Icon(Icons.local_hospital_rounded, size: 18),
                            label: const Text('Gọi 115', style: TextStyle(fontWeight: FontWeight.w800)),
                          ),
                        ),
                      ),
                      if (trackingUrl.isNotEmpty) ...[
                        const SizedBox(width: 10),
                        Expanded(
                          child: SizedBox(
                            height: 46,
                            child: OutlinedButton.icon(
                              onPressed: () => _openTrackingUrl(trackingUrl),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                side: const BorderSide(color: Colors.white54),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                              icon: const Icon(Icons.radar_rounded, size: 18),
                              label: const Text('Link theo dõi', style: TextStyle(fontWeight: FontWeight.w800)),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ] else ...[
                  SizedBox(
                    height: 52,
                    child: ElevatedButton.icon(
                      onPressed: () {
                        provider.clearIncomingGuardianSos();
                        Navigator.of(context).maybePop();
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: const Color(0xFF065F46),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      icon: const Icon(Icons.check_rounded),
                      label: const Text('Đóng màn hình thông báo', style: TextStyle(fontWeight: FontWeight.w900)),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _vitalChip(IconData icon, String value, String label, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: color, size: 18),
        const SizedBox(width: 5),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              value,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13.5,
                fontWeight: FontWeight.w900,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            Text(
              label,
              style: const TextStyle(color: Colors.white70, fontSize: 11.5),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildAckActionButton({
    required Key key,
    required String ackStatus,
    required String label,
    required IconData icon,
    required Color activeColor,
  }) {
    final isSelected = _selectedAckStatus == ackStatus;
    return SizedBox(
      height: 50,
      child: ElevatedButton.icon(
        key: key,
        onPressed: _isSendingAck
            ? null
            : () => _sendGuardianAck(status: ackStatus, labelVi: label),
        style: ElevatedButton.styleFrom(
          backgroundColor: isSelected ? activeColor : Colors.white,
          foregroundColor: isSelected ? Colors.white : const Color(0xFF0F172A),
          disabledBackgroundColor: activeColor.withValues(alpha: 0.7),
          disabledForegroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          elevation: 0,
        ),
        icon: Icon(isSelected ? Icons.check_circle_rounded : icon),
        label: Text(
          _isSendingAck && isSelected
              ? 'Đang gửi...'
              : (isSelected ? '✓ Đã xác nhận: $label' : label),
          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14.5),
        ),
      ),
    );
  }

  Widget _buildLiveHeroProgressCard(Map<String, dynamic>? liveRescue) {
    final status = '${liveRescue?['status'] ?? 'SCANNING'}';
    final heroName = liveRescue?['heroName']?.toString();
    final etaMin = liveRescue?['etaMinutes'];
    final distM = (liveRescue?['distanceMeters'] as num?)?.round();
    final isHazard = liveRescue?['sceneHazard'] == true || status == 'SCENE_HAZARD_HOLD';
    final isHandedOver = liveRescue?['handedOver115'] == true || status == 'HANDED_OVER_115';
    final isHandshake = liveRescue?['handshakeVerified'] == true || status == 'HANDSHAKE_VERIFIED';

    Color accent = const Color(0xFF38BDF8);
    IconData icon = Icons.radar_rounded;
    String headline = 'Đang quét & điều phối Hiệp sĩ gần nhất...';
    String detail = 'Hệ thống tự động cập nhật khi Hiệp sĩ nhận ca, di chuyển và bàn giao 115.';

    if (isHandedOver) {
      accent = const Color(0xFF34D399);
      icon = Icons.local_hospital_rounded;
      headline = '✓ ĐÃ BÀN GIAO CHO KÍP CẤP CỨU 115';
      detail = 'Hiệp sĩ ${heroName ?? ''} đã hoàn tất ký số hồ sơ SBAR với đội ngũ y tế.';
    } else if (isHazard) {
      accent = const Color(0xFFFBBF24);
      icon = Icons.warning_amber_rounded;
      headline = '⚠️ CẢNH BÁO HIỆN TRƯỜNG NGUY HIỂM 3S';
      detail = 'Hiệp sĩ đã báo nguy cơ hiện trường và đang phối hợp lực lượng 113/114/115.';
    } else if (isHandshake) {
      accent = const Color(0xFF34D399);
      icon = Icons.verified_user_rounded;
      headline = '✓ HIỆP SĨ ĐÃ TIẾP XÚC & XÁC THỰC MÃ 4 SỐ';
      detail = '${heroName ?? 'Hiệp sĩ SafeSolo'} đang trực tiếp sơ cứu tại hiện trường.';
    } else if (liveRescue?['heroArrived'] == true || status == 'ON_SCENE') {
      accent = const Color(0xFF60A5FA);
      icon = Icons.flag_rounded;
      headline = 'HIỆP SĨ ĐÃ TỚI HIỆN TRƯỜNG';
      detail = '${heroName ?? 'Hiệp sĩ SafeSolo'} đã đến vị trí nạn nhân.';
    } else if (heroName != null && heroName.isNotEmpty) {
      accent = const Color(0xFF34D399);
      icon = Icons.directions_run_rounded;
      headline = '🦸 HIỆP SĨ $heroName ĐANG TỚI!';
      final distPart = distM != null ? 'Cách ${distM}m' : 'Đang di chuyển';
      final etaPart = etaMin != null ? ' · ETA ~$etaMin phút' : '';
      detail = '$distPart$etaPart · Đồng bộ GPS trực tiếp với Trung tâm TOC.';
    }

    return Container(
      key: const Key('guardian_live_rescue_card'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.34),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withValues(alpha: 0.7), width: 1.2),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: accent, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  headline,
                  style: TextStyle(color: accent, fontSize: 12.5, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 3),
                Text(
                  detail,
                  style: const TextStyle(color: Colors.white, fontSize: 12, height: 1.35),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _infoRow(IconData icon, String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: Colors.white70, size: 17),
        const SizedBox(width: 8),
        SizedBox(
          width: 96,
          child: Text(
            label,
            style: const TextStyle(color: Colors.white70, fontSize: 12.5, fontWeight: FontWeight.w600),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}
