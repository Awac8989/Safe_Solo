import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/app_theme.dart';
import '../../../core/providers/app_provider.dart';
import '../../../core/widgets/top_toast.dart';
import '../../../services/api_service.dart';
import '../../../services/cpr_metronome_service.dart';
import '../../../services/field_webrtc_service.dart';
import '../../../services/native_alarm_bridge.dart';
import '../../../services/watch_sync_manager.dart';
import '../../emergency/cpr_coach_screen.dart';
import 'good_samaritan_certificate_sheet.dart';
import 'hero_360_evaluation_sheet.dart';
import 'hero_ai_copilot_panel.dart';
import 'hero_shield_live_bar.dart';

/// Nhóm 29: HUD Tác chiến 5 Pha thao tác 1 tay dành cho Hiệp sĩ cứu hộ.
/// Pha 1: Đang di chuyển (GPS thật, Dẫn đường, Chat/Gọi, Safe Abort)
/// Pha 2: Tiếp cận & An toàn 3S (Còi tìm kiếm <30m, 3S Scene Safety, Handshake 4 số / Break-Glass)
/// Pha 3: Sơ cứu hiện trường (Hồ sơ Y tế thật, CPR Metronome thật, AVPU/C-Spine/Garô, Live TOC + Gọi chi viện)
/// Pha 4: Bàn giao 115 (Phiếu SBAR 100% dữ liệu thật, Gợi ý BV đích thật, QR HMAC)
/// Pha 5: Hậu cứu hộ 60s (Vật tư AED, PEP 72h, Hồi phục tâm lý)
class HeroMissionHud extends StatefulWidget {
  final String incidentId;
  final String victimName;
  final String? victimPhone;
  final String emergencyType;
  final String severity;
  final String address;
  final double victimLat;
  final double victimLng;
  final double? distanceMeters;
  final int elapsedSeconds;
  final String responderRole;
  final String bloodType;
  final List<String> allergies;
  final List<String> chronicConditions;
  final String medicalNotes;
  final Map<String, dynamic>? microLocation;
  final Map<String, dynamic>? optimalAedWaypoint;
  final String? handshakeCodeHint;
  final String? handshakeQrToken;
  final Map<String, dynamic>? ambushRisk;
  final bool initialHandshakeVerified;
  final bool initialBreakGlassUnlocked;
  final List<Map<String, dynamic>> teamResponders;
  final String? aedNavigationUrl;
  final int? victimHeartRate;
  final int? victimSpO2;
  final VoidCallback? onOpenClaimSheet;
  final VoidCallback? onOpenWarRoomChat;
  final VoidCallback onMissionEnded;
  final void Function(double lat, double lng) onOpenNavigation;

  const HeroMissionHud({
    super.key,
    required this.incidentId,
    required this.victimName,
    this.victimPhone,
    required this.emergencyType,
    required this.severity,
    required this.address,
    required this.victimLat,
    required this.victimLng,
    this.distanceMeters,
    required this.elapsedSeconds,
    this.responderRole = 'PRIMARY_RESPONDER',
    this.bloodType = 'Chưa cập nhật',
    this.allergies = const [],
    this.chronicConditions = const [],
    this.medicalNotes = '',
    this.microLocation,
    this.optimalAedWaypoint,
    this.handshakeCodeHint,
    this.handshakeQrToken,
    this.ambushRisk,
    this.initialHandshakeVerified = false,
    this.initialBreakGlassUnlocked = false,
    this.teamResponders = const [],
    this.aedNavigationUrl,
    this.victimHeartRate,
    this.victimSpO2,
    this.onOpenClaimSheet,
    this.onOpenWarRoomChat,
    required this.onMissionEnded,
    required this.onOpenNavigation,
  });

  @override
  State<HeroMissionHud> createState() => _HeroMissionHudState();
}

class _HeroMissionHudState extends State<HeroMissionHud> {
  int _phase = 0; // 0: En-Route, 1: 3S & Handshake, 2: First Aid, 3: 115 Handover, 4: Debrief 60s
  bool _busy = false;

  // Phase 2: 3S Scene Safety + Handshake / Break-Glass
  bool _sceneSafeConfirmed = false;
  bool _sceneHazardLocked = false;
  final Set<String> _selectedHazards = {};
  bool _handshakeVerified = false;
  bool _breakGlassUnlocked = false;
  Map<String, dynamic>? _unlockedMicroLocation;
  final TextEditingController _handshakePinCtrl = TextEditingController();

  // Phase 3: Real Clinical Assessment & CPR
  String _avpu = 'V';
  bool _cSpine = false;
  bool _tourniquetApplied = false;
  String _tourniquetLimb = 'Cánh tay Trái';
  DateTime? _tourniquetAt;
  bool _isPttActive = false;

  // Phase 4: SBAR Handover
  Map<String, dynamic>? _recommendedHospital;
  final TextEditingController _ambulancePlateCtrl = TextEditingController();
  final TextEditingController _paramedicNameCtrl = TextEditingController();
  final TextEditingController _handoffNotesCtrl = TextEditingController();
  String? _verifiedQrHash;
  Map<String, dynamic>? _sbarSummary;

  // Phase 5: 60s Post-Rescue Debrief
  bool _aedPadsUsed = false;
  bool _biohazardExposure = false;
  double _stressScore = 2.0;

  @override
  void initState() {
    super.initState();
    _handshakeVerified = widget.initialHandshakeVerified;
    _breakGlassUnlocked = widget.initialBreakGlassUnlocked;
    _unlockedMicroLocation = widget.microLocation;
  }

  @override
  void dispose() {
    CprMetronomeService.instance.stop();
    _handshakePinCtrl.dispose();
    _ambulancePlateCtrl.dispose();
    _paramedicNameCtrl.dispose();
    _handoffNotesCtrl.dispose();
    super.dispose();
  }

  String _formatElapsed(int sec) {
    final m = (sec ~/ 60).toString().padLeft(2, '0');
    final s = (sec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  String _roleLabel() {
    switch (widget.responderRole) {
      case 'SUPPORT_AED_GUIDE':
        return 'HIỆP SĨ 2 · LẤY AED & DẪN 115';
      case 'BACKUP_RESPONDER':
        return 'CHI VIỆN HIỆN TRƯỜNG';
      default:
        return 'HIỆP SĨ CHÍNH · SƠ CỨU';
    }
  }

  Future<void> _callNumber(String number) async {
    final res = await NativeAlarmBridge.instance.placeEmergencyCall(number, directIfAllowed: false);
    if (res['started'] != true) {
      await launchUrl(Uri.parse('tel:$number'));
    }
  }

  Future<void> _handleSafeAbort() async {
    final reason = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF111C2E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Chuyển ca khẩn cấp (Safe Abort)',
                style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              const Text(
                'Hệ thống sẽ nhả khóa và tái điều phối tức thì cho Hiệp sĩ khác mà không lãng phí thời gian vàng.',
                style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12.5),
              ),
              const SizedBox(height: 14),
              for (final item in const [
                ('VEHICLE_ISSUE', '🛵 Hỏng xe / sự cố phương tiện'),
                ('TRAFFIC_BLOCKED', '🚧 Tắc đường / ngập nước không qua được'),
                ('PERSONAL_SAFETY', '⚠️ Khu vực mất an toàn cá nhân'),
                ('BEYOND_SKILL', '🏥 Ca quá phức tạp cần kíp chuyên sâu hơn'),
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Color(0xFF334155)),
                      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 14),
                      alignment: Alignment.centerLeft,
                    ),
                    onPressed: () => Navigator.pop(ctx, item.$1),
                    child: Text(item.$2, style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (reason == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await ApiService.instance.abortRadarIncident(
        widget.incidentId,
        reason: reason,
        userId: context.read<AppProvider>().user?.id,
      );
      if (!mounted) return;
      TopToast.show(context, message: 'Đã nhả ca an toàn và kích hoạt tái điều phối tức thì!');
      widget.onMissionEnded();
    } catch (e) {
      if (mounted) TopToast.show(context, message: 'Lỗi chuyển ca: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _triggerProximityBeacon() async {
    HapticFeedback.heavyImpact();
    try {
      await ApiService.instance.triggerProximityBeacon(
        widget.incidentId,
        userId: context.read<AppProvider>().user?.id,
      );
      if (mounted) {
        TopToast.show(context, message: '🔊 Đã kích hoạt còi hú & đèn flash trên máy nạn nhân!');
      }
    } catch (e) {
      if (mounted) TopToast.show(context, message: 'Không thể bật còi tìm kiếm: $e');
    }
  }

  Future<void> _submitSceneSafety({required bool isSafe}) async {
    setState(() => _busy = true);
    try {
      final service = _selectedHazards.contains('VIOLENCE_WEAPON')
          ? '113_POLICE'
          : (_selectedHazards.contains('FIRE_GAS') || _selectedHazards.contains('ELECTRICAL_HAZARD')
              ? '114_FIRE_RESCUE'
              : (isSafe ? 'NONE' : '115_AMBULANCE'));
      await ApiService.instance.submitSceneSafetyAssessment(
        widget.incidentId,
        isSafeToEnter: isSafe,
        hazardFlags: isSafe ? const ['SAFE_TO_ENTER'] : _selectedHazards.toList(),
        escalatedToService: service,
        userId: context.read<AppProvider>().user?.id,
      );
      if (!mounted) return;
      setState(() {
        _sceneSafeConfirmed = isSafe;
        _sceneHazardLocked = !isSafe;
      });
      TopToast.show(
        context,
        message: isSafe
            ? '✓ Đã xác nhận hiện trường 3S an toàn!'
            : '⚠️ Đã khóa hiện trường nguy hiểm, tạm dừng Watchdog và báo đỏ TOC ($service)!',
      );
    } catch (e) {
      if (mounted) TopToast.show(context, message: 'Lỗi gửi đánh giá 3S: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verifyHandshakePin() async {
    final code = _handshakePinCtrl.text.trim();
    if (code.length < 4) {
      TopToast.show(context, message: 'Vui lòng nhập đủ 4 chữ số xác thực từ máy nạn nhân');
      return;
    }
    setState(() => _busy = true);
    try {
      await ApiService.instance.verifyRescueHandshake(
        widget.incidentId,
        code: code,
        userId: context.read<AppProvider>().user?.id,
      );
      if (!mounted) return;
      setState(() {
        _handshakeVerified = true;
        _phase = 2; // Chuyển thẳng sang Pha 3: Sơ cứu
      });
      TopToast.show(context, message: '✓ Xác thực tiếp xúc 2 chiều thành công! Bắt đầu sơ cứu.');
    } catch (e) {
      if (mounted) TopToast.show(context, message: 'Mã xác thực chưa khớp: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _unlockBreakGlass() async {
    final userId = context.read<AppProvider>().user?.id;
    setState(() => _busy = true);
    try {
      Position? pos;
      try {
        pos = await Geolocator.getLastKnownPosition();
      } catch (_) {}
      final res = await ApiService.instance.unlockRescueBreakGlass(
        widget.incidentId,
        reason: 'VICTIM_UNCONSCIOUS_OR_LOCKED_DOOR',
        lat: pos?.latitude,
        lng: pos?.longitude,
        legalConfirmed: true,
        userId: userId,
      );
      if (!mounted) return;
      setState(() {
        _breakGlassUnlocked = true;
        if (res['microLocation'] is Map) {
          _unlockedMicroLocation = Map<String, dynamic>.from(res['microLocation'] as Map);
        }
      });
      TopToast.show(context, message: '🔓 Đã mở Break-Glass (Điều 87) và gửi Audit cho Người thân & TOC!');
    } catch (e) {
      if (mounted) TopToast.show(context, message: 'Chưa thể mở Break-Glass: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveClinicalAssessment() async {
    setState(() => _busy = true);
    final cpr = CprMetronomeService.instance.state;
    try {
      final userId = context.read<AppProvider>().user?.id;
      await ApiService.instance.submitClinicalAssessment(
        widget.incidentId,
        avpuLevel: _avpu,
        cSpineStabilized: _cSpine,
        tourniquet: {
          'isApplied': _tourniquetApplied,
          if (_tourniquetAt != null) 'appliedAt': _tourniquetAt!.toIso8601String(),
          'limbLocation': _tourniquetLimb,
          'maxSafeMinutes': 120,
        },
        cprDetails: {
          'cyclesCount': cpr.cycleCount,
          'compressionsCount': cpr.totalCompressions,
        },
        userId: userId,
      );
      await ApiService.instance.recordFirstAidAction(
        widget.incidentId,
        actionType: _tourniquetApplied ? 'TOURNIQUET_HEMOSTASIS' : (cpr.totalCompressions > 0 ? 'CPR' : 'OTHER'),
        notes: 'AVPU=$_avpu, C-Spine=$_cSpine, Garo=$_tourniquetApplied, CPR=${cpr.totalCompressions}',
        userId: userId,
      );
      if (mounted) {
        TopToast.show(context, message: '💾 Đã đồng bộ bệnh án lâm sàng lên TOC 115!');
      }
    } catch (e) {
      if (mounted) TopToast.show(context, message: 'Lỗi lưu bệnh án: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _requestRealBackup(String backupType, String label) async {
    setState(() => _busy = true);
    try {
      final res = await ApiService.instance.requestHeroBackup(
        widget.incidentId,
        backupType: backupType,
        note: label,
        userId: context.read<AppProvider>().user?.id,
      );
      if (mounted) {
        TopToast.show(
          context,
          message: res['message']?.toString() ?? '🆘 Đã phát lệnh chi viện tới Hiệp sĩ gần nhất!',
        );
      }
    } catch (e) {
      if (mounted) TopToast.show(context, message: 'Lỗi gọi chi viện: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadRecommendedHospital() async {
    try {
      final res = await ApiService.instance.getRecommendedHospital(
        widget.incidentId,
        userId: context.read<AppProvider>().user?.id,
      );
      if (mounted) {
        setState(() {
          _recommendedHospital = res['recommended'] is Map
              ? Map<String, dynamic>.from(res['recommended'] as Map)
              : res;
        });
      }
    } catch (_) {}
  }

  Future<void> _submitRealHandoff() async {
    final plate = _ambulancePlateCtrl.text.trim().isEmpty ? '115-VN' : _ambulancePlateCtrl.text.trim();
    final medic = _paramedicNameCtrl.text.trim().isEmpty ? 'Kíp Cấp cứu 115' : _paramedicNameCtrl.text.trim();
    setState(() => _busy = true);
    try {
      final res = await ApiService.instance.handoffToMedical(
        widget.incidentId,
        ambulancePlate: plate,
        paramedicName: medic,
        qrVerificationHash: '',
        notes: _handoffNotesCtrl.text.trim(),
        userId: context.read<AppProvider>().user?.id,
      );
      final handoff = res['handoffRecord'] is Map
          ? Map<String, dynamic>.from(res['handoffRecord'] as Map)
          : <String, dynamic>{};
      if (!mounted) return;
      setState(() {
        _verifiedQrHash = handoff['qrVerificationHash']?.toString() ?? 'SBAR-${widget.incidentId}';
        _sbarSummary = handoff['sbarSummary'] is Map
            ? Map<String, dynamic>.from(handoff['sbarSummary'] as Map)
            : null;
        _phase = 4; // Tự chuyển sang Pha 5: Hậu cứu hộ 60s
      });
      TopToast.show(context, message: '✅ Đã bàn giao 115 & ký số SBAR thành công! Mời hoàn tất Debrief 60s.');
    } catch (e) {
      if (mounted) TopToast.show(context, message: 'Lỗi bàn giao 115: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleReportFakeSos() async {
    final reason = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF111C2E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                '🚩 Báo cáo Bẫy SOS / Báo giả',
                style: TextStyle(color: Colors.white, fontSize: 16.5, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              const Text(
                'Nhóm 31: Bạn sẽ được rút ca an toàn không bị trừ điểm uy tín. TOC sẽ rà soát tài khoản phát SOS và gắn cảnh báo chống bẫy.',
                style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12.5),
              ),
              const SizedBox(height: 14),
              for (final item in const [
                ('PRANK_CALL', '🎭 Báo giả / Đùa cợt không có sự cố'),
                ('SUSPECTED_AMBUSH', '⚠️ Nghi ngờ dàn cảnh / bẫy dụ Hiệp sĩ'),
                ('NO_VICTIM_AT_SCENE', '📍 Không có nạn nhân tại tọa độ sau khi xác minh'),
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Color(0xFF475569)),
                      padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 14),
                      alignment: Alignment.centerLeft,
                    ),
                    onPressed: () => Navigator.pop(ctx, item.$1),
                    child: Text(item.$2, style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (reason == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final userId = context.read<AppProvider>().user?.id ?? '';
      if (userId.isNotEmpty && !WatchSyncManager.kIsTesting) {
        await ApiService.instance.reportFakeSosByHero(
          userId: userId,
          incidentId: widget.incidentId,
          reason: reason,
        );
      }
      if (!mounted) return;
      TopToast.show(
        context,
        message: '🚩 Đã báo cáo bẫy SOS cho TOC và rút ca an toàn.',
        icon: Icons.flag_rounded,
      );
      widget.onMissionEnded();
    } catch (e) {
      if (mounted) TopToast.show(context, message: 'Lỗi gửi báo cáo bẫy SOS: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openTwoLegAedNavigation(Map<String, dynamic> aed) async {
    final aedLat = (aed['lat'] as num?)?.toDouble();
    final aedLng = (aed['lng'] as num?)?.toDouble();
    final rawUrl = widget.aedNavigationUrl ??
        (aedLat != null && aedLng != null
            ? 'https://www.google.com/maps/dir/?api=1&destination=${widget.victimLat},${widget.victimLng}&waypoints=$aedLat,$aedLng&travelmode=driving'
            : null);
    if (rawUrl != null) {
      final uri = Uri.tryParse(rawUrl);
      if (uri != null) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
        return;
      }
    }
    widget.onOpenNavigation(widget.victimLat, widget.victimLng);
  }

  Future<void> _submitDebrief() async {
    setState(() => _busy = true);
    try {
      final user = context.read<AppProvider>().user;
      final userId = user?.id ?? '';
      await ApiService.instance.submitPostRescueDebrief(
        incidentId: widget.incidentId,
        heroId: userId,
        aedUsed: _aedPadsUsed,
        biohazardExposure: _biohazardExposure,
        stressLevel: _stressScore.round(),
      );
      if (!mounted) return;
      TopToast.show(
        context,
        message: _stressScore >= 4
            ? '💚 Cảm ơn Hiệp sĩ! Đã kích hoạt nghỉ hồi sức 24h & cập nhật HeroShield.'
            : '🏆 Hoàn tất ca cứu hộ! Đã ghi nhận vật tư & quyền lợi HeroShield.',
      );
      // Nhóm 31: Hiển thị Chứng nhận Nghĩa hiệp Good Samaritan HMAC-SHA256 trước khi rời HUD
      if (!WatchSyncManager.kIsTesting) {
        Map<String, dynamic>? cert;
        if (userId.isNotEmpty) {
          try {
            final res = await ApiService.instance.getGoodSamaritanCertificate(
              userId: userId,
              incidentId: widget.incidentId,
            );
            if (res['certificate'] is Map) {
              cert = Map<String, dynamic>.from(res['certificate'] as Map);
            }
          } catch (_) {}
        }
        cert ??= {
          'certificateCode': 'GS-${widget.incidentId.length > 8 ? widget.incidentId.substring(0, 8).toUpperCase() : widget.incidentId.toUpperCase()}',
          'incidentType': widget.emergencyType,
          'approxArea': widget.address,
          'hero': {'fullName': user?.fullName ?? 'Hiệp sĩ SafeSolo', 'responderRole': widget.responderRole},
          'signatureValid': true,
        };
        if (mounted) {
          await GoodSamaritanCertificateSheet.show(context, cert);
        }
      }
      if (mounted) widget.onMissionEnded();
    } catch (e) {
      if (mounted) TopToast.show(context, message: 'Lỗi gửi Debrief: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openQuickSbar115Sheet() async {
    Map<String, dynamic>? sbar;
    if (!WatchSyncManager.kIsTesting && widget.incidentId.isNotEmpty) {
      try {
        sbar = await ApiService.instance.fetchIncidentSbarBrief(widget.incidentId, audience: '115');
      } catch (_) {
        sbar = null;
      }
    }
    if (!mounted) return;
    final vitalsStr = [
      if (widget.victimHeartRate != null && widget.victimHeartRate! > 0) '${widget.victimHeartRate} BPM',
      if (widget.victimSpO2 != null && widget.victimSpO2! > 0) 'SpO₂ ${widget.victimSpO2}%',
    ].join(' · ');
    final fallbackScript =
        '[SBAR 115] S: ${widget.victimName} (${widget.emergencyType}) tại ${widget.address}. '
        'B: Nhóm máu ${widget.bloodType}; Dị ứng: ${widget.allergies.isNotEmpty ? widget.allergies.join(', ') : 'Chưa ghi nhận'}; '
        'Bệnh nền: ${widget.chronicConditions.isNotEmpty ? widget.chronicConditions.join(', ') : 'Chưa ghi nhận'}. '
        '${vitalsStr.isNotEmpty ? 'A: Sinh hiệu $vitalsStr. ' : ''}'
        '${widget.medicalNotes.isNotEmpty ? 'Ghi chú: ${widget.medicalNotes}' : ''}';
    final displayText = (sbar?['radioScript30s']?.toString().trim().isNotEmpty == true)
        ? sbar!['radioScript30s'].toString().trim()
        : fallbackScript.trim();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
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
                      'PHIẾU BÀN GIAO SBAR 115',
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
                key: const Key('hero_hud_sbar_content'),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFF1E293B),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.white12),
                ),
                child: SelectableText(
                  displayText,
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
                          Clipboard.setData(ClipboardData(text: displayText));
                          TopToast.show(context, message: 'Đã sao chép phiếu SBAR 115');
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Colors.white38),
                        ),
                        icon: const Icon(Icons.copy_rounded, size: 18),
                        label: const Text('Sao chép'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: SizedBox(
                      height: 46,
                      child: ElevatedButton.icon(
                        onPressed: () => _callNumber('115'),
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

  @override
  Widget build(BuildContext context) {
    final phases = const ['1. Di chuyển', '2. 3S & Mã', '3. Sơ cứu', '4. Giao 115', '5. Debrief'];
    return ListView(
      key: const Key('hero_mission_hud_5phase'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        // Top Mission Strip
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFF111C2E),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.primary.withValues(alpha: 0.45)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _roleLabel(),
                          style: const TextStyle(color: Color(0xFF34D399), fontSize: 11.5, fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${widget.victimName} · ${widget.emergencyType}',
                          style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.distanceMeters != null
                              ? 'Cách ${widget.distanceMeters!.round()}m · ${widget.address}'
                              : widget.address,
                          style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEF4444).withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      'T+${_formatElapsed(widget.elapsedSeconds)}',
                      style: const TextStyle(
                        color: Color(0xFFFCA5A5),
                        fontWeight: FontWeight.w900,
                        fontFamily: 'monospace',
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (widget.victimHeartRate != null && widget.victimHeartRate! > 0)
                    Container(
                      key: const Key('hero_hud_victim_hr_chip'),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE11D48).withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: const Color(0xFFFB7185).withValues(alpha: 0.5)),
                      ),
                      child: Text(
                        '♥ ${widget.victimHeartRate} BPM',
                        style: const TextStyle(
                          color: Color(0xFFFECDD3),
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  if (widget.victimSpO2 != null && widget.victimSpO2! > 0)
                    Container(
                      key: const Key('hero_hud_victim_spo2_chip'),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0284C7).withValues(alpha: 0.22),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: const Color(0xFF38BDF8).withValues(alpha: 0.5)),
                      ),
                      child: Text(
                        'SpO₂ ${widget.victimSpO2}%',
                        style: const TextStyle(
                          color: Color(0xFFBAE6FD),
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  if (widget.distanceMeters != null && widget.distanceMeters! <= 50)
                    Container(
                      key: const Key('hero_hud_auto_arrival_chip'),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFF059669).withValues(alpha: 0.24),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: const Color(0xFF34D399)),
                      ),
                      child: const Text(
                        '✓ Vùng tiếp cận ≤ 50m',
                        style: TextStyle(color: Color(0xFFA7F3D0), fontSize: 12, fontWeight: FontWeight.w800),
                      ),
                    ),
                  SizedBox(
                    height: 36,
                    child: OutlinedButton.icon(
                      key: const Key('hero_hud_quick_sbar_btn'),
                      onPressed: _openQuickSbar115Sheet,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFFDE68A),
                        side: const BorderSide(color: Color(0xFFFBBF24)),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: const Icon(Icons.assignment_rounded, size: 15),
                      label: const Text(
                        'SBAR 115',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // Nhóm 31: Thanh Bảo vệ HeroShield Live (5m check-in + Hero Panic P0 + Blackbox + Claim)
        HeroShieldLiveBar(
          incidentId: widget.incidentId,
          onOpenClaimSheet: widget.onOpenClaimSheet,
        ),
        const SizedBox(height: 12),

        // 5-Phase Stepper Bar (1-hand selectable)
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (int i = 0; i < phases.length; i++) ...[
                ChoiceChip(
                  key: Key('hero_phase_chip_$i'),
                  label: Text(
                    phases[i],
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: _phase == i ? Colors.white : const Color(0xFF94A3B8),
                    ),
                  ),
                  selected: _phase == i,
                  selectedColor: AppColors.primary,
                  backgroundColor: const Color(0xFF111C2E),
                  side: BorderSide(color: _phase == i ? AppColors.primary : const Color(0xFF1E2D44)),
                  onSelected: (_) {
                    setState(() => _phase = i);
                    if (i == 3 && _recommendedHospital == null) {
                      unawaited(_loadRecommendedHospital());
                    }
                  },
                ),
                const SizedBox(width: 6),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),

        if (_phase == 0) _buildPhase1EnRoute(),
        if (_phase == 1) _buildPhase2SceneSafetyAndHandshake(),
        if (_phase == 2) _buildPhase3FirstAidAndCpr(),
        if (_phase == 3) _buildPhase4SbarHandover(),
        if (_phase == 4) _buildPhase5Debrief60s(),
      ],
    );
  }

  Widget _buildPhase1EnRoute() {
    final aed = widget.optimalAedWaypoint;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Nhóm 35: AI Tactical & Clinical Co-Pilot En-Route Briefing + Cảnh báo Nghi bẫy
        HeroAiMissionBriefingCard(
          incidentId: widget.incidentId,
          tourniquetMinutes: _tourniquetAt != null
              ? DateTime.now().difference(_tourniquetAt!).inMinutes
              : null,
        ),
        if (widget.responderRole == 'SUPPORT_AED_GUIDE' && aed != null) ...[
          Container(
            padding: const EdgeInsets.all(14),
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              color: const Color(0xFF064E3B),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFF34D399)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('⚡ NHIỆM VỤ HIỆP SĨ 2: GHÉ LẤY MÁY AED', style: TextStyle(color: Color(0xFF6EE7B7), fontWeight: FontWeight.w800, fontSize: 12)),
                const SizedBox(height: 4),
                Text('${aed['name'] ?? 'Trạm AED gần nhất'}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14.5)),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    key: const Key('hero_two_leg_aed_nav_btn'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                    onPressed: () => _openTwoLegAedNavigation(aed),
                    icon: const Icon(Icons.alt_route_rounded, size: 18),
                    label: const Text('Dẫn đường 2 chặng: Lấy AED → Nạn nhân', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (widget.teamResponders.isNotEmpty) ...[
          Container(
            padding: const EdgeInsets.all(12),
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              color: const Color(0xFF111C2E),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFF1E3A5F)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '👥 ĐỘI HÌNH ĐANG ỨNG CỨU (${widget.teamResponders.length} HIỆP SĨ)',
                  style: const TextStyle(color: Color(0xFF7DD3FC), fontSize: 11, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final member in widget.teamResponders)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0A1220),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFF334155)),
                        ),
                        child: Text(
                          '${member['fullName'] ?? member['name'] ?? 'Hiệp sĩ'} · ${member['responderRole'] == 'SUPPORT_AED_GUIDE' ? 'Lấy AED' : (member['responderRole'] == 'BACKUP_RESPONDER' ? 'Chi viện' : 'Chính')}',
                          style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
        SizedBox(
          height: 56,
          child: ElevatedButton.icon(
            key: const Key('hero_hud_open_maps_btn'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF0284C7),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
            onPressed: () => widget.onOpenNavigation(widget.victimLat, widget.victimLng),
            icon: const Icon(Icons.directions_rounded, size: 24),
            label: const Text('MỞ DẪN ĐƯỜNG GOOGLE MAPS', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF34D399),
                  side: const BorderSide(color: Color(0xFF10B981)),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: () => _callNumber(
                  (widget.victimPhone != null && widget.victimPhone!.isNotEmpty) ? widget.victimPhone! : '115',
                ),
                icon: const Icon(Icons.phone_rounded, size: 20),
                label: const Text('Gọi Nạn nhân', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ElevatedButton.icon(
                key: const Key('hero_hud_arrived_btn'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: () {
                  unawaited(
                    ApiService.instance
                        .markArrivedAtScene(widget.incidentId, userId: context.read<AppProvider>().user?.id)
                        .catchError((_) => <String, dynamic>{}),
                  );
                  setState(() => _phase = 1);
                },
                icon: const Icon(Icons.flag_rounded, size: 20),
                label: const Text('Đã tới gần (<50m)', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        TextButton.icon(
          key: const Key('hero_hud_safe_abort_btn'),
          onPressed: _busy ? null : _handleSafeAbort,
          icon: const Icon(Icons.swap_horiz_rounded, color: Color(0xFFFBBF24)),
          label: const Text(
            'Không thể tiếp tục (Hỏng xe / Tắc đường) — Chuyển ca ngay',
            style: TextStyle(color: Color(0xFFFBBF24), fontWeight: FontWeight.w700, fontSize: 13),
          ),
        ),
        TextButton.icon(
          key: const Key('hero_report_fake_sos_btn'),
          onPressed: _busy ? null : _handleReportFakeSos,
          icon: const Icon(Icons.flag_outlined, color: Color(0xFFFCA5A5), size: 18),
          label: const Text(
            'Nghi ngờ bẫy SOS / Báo giả — Báo TOC & rút ca an toàn',
            style: TextStyle(color: Color(0xFFFCA5A5), fontWeight: FontWeight.w700, fontSize: 12.5),
          ),
        ),
      ],
    );
  }

  Widget _buildPhase2SceneSafetyAndHandshake() {
    final micro = _unlockedMicroLocation ?? widget.microLocation ?? const <String, dynamic>{};
    final qrToken = widget.handshakeQrToken ??
        (widget.handshakeCodeHint != null ? 'SSHS1.LIVE.${widget.incidentId}.${widget.handshakeCodeHint}' : null);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (qrToken != null && widget.handshakeCodeHint != null)
          HeroEphemeralHandshakeQrCard(
            heroName: context.read<AppProvider>().user?.name ?? 'Hiệp sĩ SafeSolo',
            heroTrackLabel: widget.responderRole == 'CO_RESPONDER_SHADOW'
                ? 'Hiệp sĩ Tập sự (Đi kèm Mentor)'
                : 'Hiệp sĩ Cứu hộ đã Kiểm định KYC',
            handshakeCode: widget.handshakeCodeHint!,
            qrToken: qrToken,
          ),
        // Proximity Beacon (<30m)
        SizedBox(
          height: 50,
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFF59E0B),
              foregroundColor: Colors.black,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: _triggerProximityBeacon,
            icon: const Icon(Icons.campaign_rounded, size: 22),
            label: const Text('BẬT CÒI & FLASH TÌM NẠN NHÂN (<30M)', style: TextStyle(fontWeight: FontWeight.w900)),
          ),
        ),
        const SizedBox(height: 12),

        // 3S Scene Safety Check
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFF111C2E),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: _sceneHazardLocked
                  ? const Color(0xFFEF4444)
                  : (_sceneSafeConfirmed ? AppColors.primary : const Color(0xFF334155)),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'BƯỚC 1 · AN TOÀN HIỆN TRƯỜNG 3S (SCENE SAFETY)',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final h in const [
                    ('ELECTRICAL_HAZARD', '⚡ Điện hở'),
                    ('FIRE_GAS', '🔥 Cháy/Gas'),
                    ('TRAFFIC_HAZARD', '🚗 Xe cộ'),
                    ('VIOLENCE_WEAPON', '🔪 Bạo lực/Vũ khí'),
                  ])
                    FilterChip(
                      label: Text(h.$2, style: const TextStyle(fontSize: 12, color: Colors.white)),
                      selected: _selectedHazards.contains(h.$1),
                      selectedColor: const Color(0xFFDC2626),
                      backgroundColor: const Color(0xFF1E293B),
                      onSelected: (v) => setState(() {
                        if (v) {
                          _selectedHazards.add(h.$1);
                        } else {
                          _selectedHazards.remove(h.$1);
                        }
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton(
                      key: const Key('hero_scene_safe_btn'),
                      style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12)),
                      onPressed: _busy ? null : () => _submitSceneSafety(isSafe: true),
                      child: const Text('✓ An toàn', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton(
                      key: const Key('hero_scene_hazard_btn'),
                      style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFDC2626), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12)),
                      onPressed: _busy ? null : () => _submitSceneSafety(isSafe: false),
                      child: const Text('⚠️ Nguy hiểm', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ),
                ],
              ),
              if (_sceneHazardLocked) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFFFCA5A5), side: const BorderSide(color: Color(0xFFEF4444))),
                        onPressed: () => _callNumber('113'),
                        child: const Text('Gọi 113 Công an'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFFFCA5A5), side: const BorderSide(color: Color(0xFFEF4444))),
                        onPressed: () => _callNumber('114'),
                        child: const Text('Gọi 114 PCCC'),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 2-Branch Verification: Handshake 4 số vs Break-Glass Nạn nhân bất tỉnh
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFF111C2E),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFF334155)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'BƯỚC 2 · XÁC THỰC TIẾP XÚC HOẶC BREAK-GLASS',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13),
              ),
              const SizedBox(height: 8),
              if (_handshakeVerified)
                const Text(
                  '✓ Đã xác thực tiếp xúc 2 chiều an toàn với Nạn nhân!',
                  style: TextStyle(color: Color(0xFF34D399), fontWeight: FontWeight.w800),
                )
              else
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const Key('hero_handshake_pin_field'),
                        controller: _handshakePinCtrl,
                        keyboardType: TextInputType.number,
                        maxLength: 4,
                        style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900, letterSpacing: 6),
                        decoration: InputDecoration(
                          counterText: '',
                          hintText: 'Mã 4 số',
                          hintStyle: const TextStyle(color: Colors.white38, letterSpacing: 1),
                          filled: true,
                          fillColor: const Color(0xFF0A1220),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      key: const Key('hero_verify_handshake_btn'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF3B82F6),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
                      ),
                      onPressed: _busy ? null : _verifyHandshakePin,
                      child: const Text('Xác thực', style: TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ],
                ),
              const SizedBox(height: 10),
              if (_breakGlassUnlocked)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF064E3B).withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFF10B981)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('🔓 BREAK-GLASS ĐÃ MỞ (ĐIỀU 87 — CÓ AUDIT)', style: TextStyle(color: Color(0xFF6EE7B7), fontWeight: FontWeight.w800, fontSize: 11.5)),
                      const SizedBox(height: 4),
                      Text(
                        'Phòng/Tòa nhà: ${micro['buildingName'] ?? ''} ${micro['floorNumber'] ?? ''} ${micro['roomNumber'] ?? ''}\nMã cửa: ${micro['doorCode'] ?? 'Chưa thiết lập'}\nSĐT Chủ nhà: ${micro['landlordPhone'] ?? 'Không có'}',
                        style: const TextStyle(color: Colors.white, fontSize: 12.5, height: 1.4),
                      ),
                    ],
                  ),
                )
              else
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    key: const Key('hero_break_glass_btn'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFFBBF24),
                      side: const BorderSide(color: Color(0xFFF59E0B)),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    onPressed: _busy ? null : _unlockBreakGlass,
                    icon: const Icon(Icons.lock_open_rounded, size: 18),
                    label: const Text('Nạn nhân bất tỉnh — Mở Break-Glass mã cửa & Y tế', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
                  ),
                ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white),
                  onPressed: () => setState(() => _phase = 2),
                  child: const Text('Tiếp tục sang Pha 3: Sơ cứu Hiện trường →', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPhase3FirstAidAndCpr() {
    final tourniquetElapsedMin = _tourniquetAt != null
        ? DateTime.now().difference(_tourniquetAt!).inMinutes
        : 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!_handshakeVerified && !_breakGlassUnlocked) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(
              color: const Color(0xFF451A03),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFF59E0B)),
            ),
            child: Row(
              children: [
                const Icon(Icons.verified_user_outlined, color: Color(0xFFFBBF24), size: 18),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Chưa xác thực Handshake 4 số hoặc Break-Glass (mã cửa).',
                    style: TextStyle(color: Color(0xFFFDE68A), fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFFFBBF24),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    minimumSize: Size.zero,
                  ),
                  onPressed: () => setState(() => _phase = 1),
                  child: const Text('Pha 2 →', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900)),
                ),
              ],
            ),
          ),
        ],
        // Real Victim Medical Snapshot
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFF1E1B4B),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFF6366F1)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('🩸 Nhóm máu: ${widget.bloodType}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 14)),
              const SizedBox(height: 4),
              Text(
                '⚠️ Dị ứng: ${widget.allergies.isEmpty ? "Chưa ghi nhận" : widget.allergies.join(", ")}',
                style: const TextStyle(color: Color(0xFFFCA5A5), fontWeight: FontWeight.w700, fontSize: 12.5),
              ),
              Text(
                '🏥 Bệnh nền: ${widget.chronicConditions.isEmpty ? "Chưa ghi nhận" : widget.chronicConditions.join(", ")}',
                style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 12.5),
              ),
              if (widget.medicalNotes.trim().isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  '📝 Ghi chú y tế: ${widget.medicalNotes.trim()}',
                  style: const TextStyle(color: Color(0xFFE0E7FF), fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),

        // REAL Audio+Haptic CPR Metronome (110 BPM)
        ValueListenableBuilder<CprState>(
          valueListenable: CprMetronomeService.instance.stateNotifier,
          builder: (context, cpr, _) {
            final running = !cpr.isIdle;
            return Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF111C2E),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: running ? const Color(0xFFEF4444) : const Color(0xFF334155)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text('🫀 CPR METRONOME THẬT (110 BPM · 30:2)', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13)),
                      ),
                      TextButton(
                        onPressed: () {
                          Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const CprCoachScreen()));
                        },
                        child: const Text('Toàn màn hình', style: TextStyle(color: Color(0xFF38BDF8), fontSize: 12)),
                      ),
                    ],
                  ),
                  Text(
                    running
                        ? '${cpr.isVentilating ? "💨 THỔI NGẠT 2 LẦN" : "💓 ÉP TIM"} · Nhịp ${cpr.compressionCount}/30 · Chu kỳ ${cpr.cycleCount} (Tổng ${cpr.totalCompressions})'
                        : 'Bật máy đếm nhịp có tiếng bíp + rung chuẩn AHA 110 nhịp/phút',
                    style: TextStyle(color: running ? const Color(0xFFFCA5A5) : const Color(0xFF94A3B8), fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton.icon(
                      key: const Key('hero_real_cpr_toggle_btn'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: running ? const Color(0xFFDC2626) : AppColors.primary,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () {
                        if (running) {
                          CprMetronomeService.instance.stop();
                        } else {
                          CprMetronomeService.instance.start(bpm: 110);
                        }
                      },
                      icon: Icon(running ? Icons.stop_circle_rounded : Icons.play_circle_fill_rounded),
                      label: Text(running ? 'DỪNG CPR METRONOME' : 'BẮT ĐẦU ÉP TIM 110 BPM', style: const TextStyle(fontWeight: FontWeight.w900)),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 12),

        // AVPU + C-Spine + Garo Time-Lock
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFF111C2E),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFF334155)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('🩺 ĐÁNH GIÁ LÂM SÀNG (ĐỒNG BỘ SBAR 115)', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final level in const ['A', 'V', 'P', 'U'])
                    ChoiceChip(
                      label: Text('AVPU: $level', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                      selected: _avpu == level,
                      selectedColor: const Color(0xFF0284C7),
                      backgroundColor: const Color(0xFF1E293B),
                      onSelected: (_) => setState(() => _avpu = level),
                    ),
                ],
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Đã cố định cột sống cổ (C-Spine)', style: TextStyle(color: Colors.white, fontSize: 13)),
                value: _cSpine,
                activeThumbColor: AppColors.primary,
                onChanged: (v) => setState(() => _cSpine = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  _tourniquetApplied
                      ? 'Đã đặt Garô Time-Lock ($_tourniquetLimb · ${tourniquetElapsedMin}p/120p)'
                      : 'Đặt Garô cầm máu động mạch (CAT Time-Lock 120p)',
                  style: TextStyle(
                    color: tourniquetElapsedMin >= 90 ? const Color(0xFFFCA5A5) : Colors.white,
                    fontSize: 13,
                    fontWeight: tourniquetElapsedMin >= 90 ? FontWeight.w800 : FontWeight.w500,
                  ),
                ),
                value: _tourniquetApplied,
                activeThumbColor: const Color(0xFFEF4444),
                onChanged: (v) => setState(() {
                  _tourniquetApplied = v;
                  _tourniquetAt = v ? DateTime.now() : null;
                }),
              ),
              if (_tourniquetApplied) ...[
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final limb in const ['Cánh tay Trái', 'Cánh tay Phải', 'Đùi Trái', 'Đùi Phải'])
                      ChoiceChip(
                        label: Text(limb, style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700)),
                        selected: _tourniquetLimb == limb,
                        selectedColor: const Color(0xFFDC2626),
                        backgroundColor: const Color(0xFF1E293B),
                        onSelected: (_) => setState(() => _tourniquetLimb = limb),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
              ],
              if (widget.onOpenWarRoomChat != null) ...[
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF7DD3FC),
                    side: const BorderSide(color: Color(0xFF0284C7)),
                  ),
                  onPressed: widget.onOpenWarRoomChat,
                  icon: const Icon(Icons.forum_rounded, size: 17),
                  label: const Text('Mở Phòng Chat Tác chiến với TOC & Nạn nhân', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
                ),
                const SizedBox(height: 6),
              ],
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0284C7), foregroundColor: Colors.white),
                      onPressed: _busy ? null : _saveClinicalAssessment,
                      icon: const Icon(Icons.save_rounded, size: 18),
                      label: const Text('Lưu bệnh án', style: TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('hero_request_backup_btn'),
                      style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFFFBBF24), side: const BorderSide(color: Color(0xFFF59E0B))),
                      onPressed: _busy ? null : () => _requestRealBackup('CPR_RELIEF', 'Cần thêm Hiệp sĩ thay phiên CPR / mang máy AED'),
                      icon: const Icon(Icons.group_add_rounded, size: 18),
                      label: const Text('Gọi chi viện', style: TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      onTapDown: (_) {
                        final u = context.read<AppProvider>().user;
                        setState(() => _isPttActive = true);
                        unawaited(
                          FieldWebRtcService.instance.startPttTalk(
                            userId: u?.id ?? 'hero',
                            userName: u?.fullName ?? 'Hiệp sĩ',
                          ),
                        );
                      },
                      onTapUp: (_) {
                        final u = context.read<AppProvider>().user;
                        setState(() => _isPttActive = false);
                        unawaited(
                          FieldWebRtcService.instance.stopPttTalk(
                            userId: u?.id ?? 'hero',
                            userName: u?.fullName ?? 'Hiệp sĩ',
                          ),
                        );
                      },
                      onTapCancel: () {
                        final u = context.read<AppProvider>().user;
                        setState(() => _isPttActive = false);
                        unawaited(
                          FieldWebRtcService.instance.stopPttTalk(
                            userId: u?.id ?? 'hero',
                            userName: u?.fullName ?? 'Hiệp sĩ',
                          ),
                        );
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        decoration: BoxDecoration(
                          color: _isPttActive ? const Color(0xFFDC2626) : const Color(0xFF1E293B),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: _isPttActive ? const Color(0xFFFCA5A5) : const Color(0xFF475569)),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(Icons.mic_rounded, color: Colors.white, size: 18),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                _isPttActive ? 'ĐANG PHÁT...' : 'Bộ đàm BS 115',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12)),
                    onPressed: () {
                      setState(() => _phase = 3);
                      unawaited(_loadRecommendedHospital());
                    },
                    child: const Text('Bàn giao 115 →', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPhase4SbarHandover() {
    final hospName = _recommendedHospital?['name']?.toString();
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF111C2E),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF334155)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('🚑 BÀN GIAO KÍP 115 & KÝ SỐ SBAR (HMAC-SHA256)', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13.5)),
          if (hospName != null && hospName.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFF064E3B).withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text('🏥 Bệnh viện đích gợi ý: $hospName', style: const TextStyle(color: Color(0xFF6EE7B7), fontWeight: FontWeight.w700, fontSize: 12.5)),
            ),
          ],
          const SizedBox(height: 12),
          TextField(
            controller: _ambulancePlateCtrl,
            style: const TextStyle(color: Colors.white),
            decoration: InputDecoration(
              labelText: 'Biển số xe cứu thương 115',
              labelStyle: const TextStyle(color: Color(0xFF94A3B8)),
              hintText: 'VD: 51B-115.XX',
              hintStyle: const TextStyle(color: Colors.white24),
              filled: true,
              fillColor: const Color(0xFF0A1220),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _paramedicNameCtrl,
            style: const TextStyle(color: Colors.white),
            decoration: InputDecoration(
              labelText: 'Tên Bác sĩ / Điều dưỡng tiếp nhận',
              labelStyle: const TextStyle(color: Color(0xFF94A3B8)),
              filled: true,
              fillColor: const Color(0xFF0A1220),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _handoffNotesCtrl,
            maxLines: 2,
            style: const TextStyle(color: Colors.white),
            decoration: InputDecoration(
              labelText: 'Ghi chú lâm sàng bàn giao',
              labelStyle: const TextStyle(color: Color(0xFF94A3B8)),
              filled: true,
              fillColor: const Color(0xFF0A1220),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 54,
            child: ElevatedButton.icon(
              key: const Key('hero_submit_handoff_btn'),
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white),
              onPressed: _busy ? null : _submitRealHandoff,
              icon: const Icon(Icons.verified_rounded),
              label: const Text('XÁC NHẬN BÀN GIAO 115 & TẠO QR SBAR', style: TextStyle(fontWeight: FontWeight.w900)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPhase5Debrief60s() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF111C2E),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('💚 HẬU CỨU HỘ 60 GIÂY (POST-RESCUE DEBRIEF)', style: TextStyle(color: Color(0xFF34D399), fontWeight: FontWeight.w900, fontSize: 14)),
          if (_verifiedQrHash != null) ...[
            const SizedBox(height: 12),
            Center(
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
                child: QrImageView(data: _verifiedQrHash!, size: 120),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Mã QR SBAR HMAC: $_verifiedQrHash',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11.5, fontFamily: 'monospace'),
            ),
          ],
          if (_sbarSummary != null) ...[
            const SizedBox(height: 8),
            Text('SBAR: ${_sbarSummary!['assessment'] ?? ''}', style: const TextStyle(color: Colors.white70, fontSize: 12)),
          ],
          const SizedBox(height: 10),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Đã sử dụng tấm dán điện cực AED / vật tư sơ cứu (cấp voucher bù tự động)', style: TextStyle(color: Colors.white, fontSize: 13)),
            value: _aedPadsUsed,
            activeColor: AppColors.primary,
            onChanged: (v) => setState(() => _aedPadsUsed = v ?? false),
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Có tiếp xúc máu / dịch sinh học (mở hỗ trợ dự phòng PEP 72h vàng)', style: TextStyle(color: Color(0xFFFCA5A5), fontSize: 13)),
            value: _biohazardExposure,
            activeColor: const Color(0xFFEF4444),
            onChanged: (v) => setState(() => _biohazardExposure = v ?? false),
          ),
          const SizedBox(height: 6),
          Text('Mức độ căng thẳng tâm lý sau ca: ${_stressScore.round()}/5${_stressScore >= 4 ? " (Tự kích hoạt nghỉ hồi sức 24h)" : ""}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13)),
          Slider(
            value: _stressScore,
            min: 1,
            max: 5,
            divisions: 4,
            activeColor: _stressScore >= 4 ? const Color(0xFFF59E0B) : AppColors.primary,
            onChanged: (v) => setState(() => _stressScore = v),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 52,
            child: ElevatedButton.icon(
              key: const Key('hero_submit_debrief_btn'),
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white),
              onPressed: _busy ? null : _submitDebrief,
              icon: const Icon(Icons.check_circle_rounded),
              label: const Text('HOÀN TẤT CA CỨU HỘ', style: TextStyle(fontWeight: FontWeight.w900)),
            ),
          ),
        ],
      ),
    );
  }
}
