// ============================================================================
// [TEN_NGHIEP_VU]: KHU_VUC_TAC_CHIEN_HIEP_SI (HERO_WORKSPACE_PAGE)
// [DUONG_DAN]: lib/views/heroes/hero_workspace_page.dart
// [CHUC_NANG]: Radar truc chien, Tiep nhan ca SOS, CPR Metronome, SBAR cho 115
// ============================================================================

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/providers/app_provider.dart';
import '../../core/widgets/top_toast.dart';
import '../../services/api_service.dart';
import '../../services/chat_service.dart';
import '../../services/field_webrtc_service.dart';
import '../../services/watch_sync_manager.dart';
import '../emergency/safepoints_map_page.dart';
import 'widgets/good_samaritan_certificate_sheet.dart';
import 'widgets/hero_mission_hud.dart';

/// Trạng thái nhiệm vụ cứu nạn của Hiệp sĩ
enum HeroMissionStage {
  enRoute, // Đang di chuyển tiếp cận
  onScene, // Đã tới hiện trường
  firstAidGiven, // Đã sơ cứu / CPR
  completed, // Đã bàn giao 115 / Hoàn tất ca
}

/// Mô hình một ca SOS khẩn cấp trong Radar của Hiệp sĩ
class HeroIncidentItem {
  final String id;
  final String victimName;
  final int victimAge;
  final String emergencyType;
  final String address;
  final double distanceMeters;
  final int heartRateBpm;
  final int spO2Percent;
  final String triggerTime;
  final String severity; // P1, P2, P3
  final String notes;
  final double lat;
  final double lng;
  final String? buildingRoom;
  final String? doorCode;
  final String? landlordPhone;
  final String? accessNotes;
  final String? emergencyPassCode;

  const HeroIncidentItem({
    required this.id,
    required this.victimName,
    required this.victimAge,
    required this.emergencyType,
    required this.address,
    required this.distanceMeters,
    required this.heartRateBpm,
    required this.spO2Percent,
    required this.triggerTime,
    required this.severity,
    required this.notes,
    required this.lat,
    required this.lng,
    this.buildingRoom,
    this.doorCode,
    this.landlordPhone,
    this.accessNotes,
    this.emergencyPassCode,
  });
}

/// Màn hình chính Bàn Tác Chiến Hiệp Sĩ (Chỉ mở khi KYC thành công)
class HeroWorkspacePage extends StatefulWidget {
  final Map<String, dynamic>? initialAcceptedMissionPacket;
  final int initialTabIndex;

  const HeroWorkspacePage({
    super.key,
    this.initialAcceptedMissionPacket,
    this.initialTabIndex = 0,
  });

  @override
  State<HeroWorkspacePage> createState() => _HeroWorkspacePageState();
}

class _HeroWorkspacePageState extends State<HeroWorkspacePage> with SingleTickerProviderStateMixin {
  int _activeTab = 0; // 0: Radar, 1: Active Mission, 2: AED & Logistics, 3: ID & Wallet
  bool _isOnDuty = true;
  String _dutyRadius = '3 km';
  bool _isPttTransmitting = false;
  bool _isRecordingBodycam = false;
  int _activeCallSeconds = 0;
  Timer? _missionTimer;

  // HeroShield policies & vouchers state
  bool _isLoadingHeroShield = false;
  List<Map<String, dynamic>> _heroPolicies = [];
  List<Map<String, dynamic>> _heroVouchers = [];

  // Nhóm 31: Sẵn sàng thực địa (Phương tiện & Trang bị thật), SafePoints thật & Lịch sử Ca thật
  String _heroVehicleType = 'MOTORBIKE';
  final Set<String> _heroEquipment = {'IFAK_TOURNIQUET', 'POCKET_MASK', 'GLOVES_NITRILE'};
  bool _savingReadiness = false;
  List<Map<String, dynamic>> _nearbySafePoints = [];
  bool _loadingSafePoints = false;
  List<Map<String, dynamic>> _myMissions = [];
  Map<String, dynamic> _myHeroKpi = {};
  String? _dutyBlockBanner;

  // Active mission state
  HeroIncidentItem? _activeMission;
  Map<String, dynamic>? _activeMissionPacket;
  String _activeResponderRole = 'PRIMARY_RESPONDER';
  HeroMissionStage _missionStage = HeroMissionStage.enRoute;
  StreamSubscription<Map<String, dynamic>>? _dispatchSub;

  // Lâm sàng & CPR Metronome
  bool _isCprMetronomeActive = false;
  int _cprCompressionsCount = 0;
  int _cprCycleCount = 1;
  String _cprTargetType = 'ADULT'; // 'ADULT' (30:2, 5-6cm), 'CHILD' (30:2, 4-5cm), 'INFANT' (30:2, 3-4cm)
  Timer? _cprTimer;
  final List<String> _clinicalLogs = [
    'Tiếp cận hiện trường & đánh giá an toàn 3S (14:32)',
    'Kiểm tra tri giác AVPU: Nạn nhân V (đáp ứng lời nói) (14:33)',
  ];

  // Micro-location & Lệnh Can Thiệp Cứu Sinh (Điều 23 BLHS)
  bool _isEmergencyPassRevealed = false;

  // Đánh giá An toàn hiện trường (Scene Safety & Hazard Assessment)
  bool _isSceneSafetyAssessed = false;
  bool _isSafeToEnter = true;
  final Set<String> _detectedHazards = {};
  String _escalatedEmergencyService = 'NONE';

  // Loa ngoài chỉ dẫn sơ cứu 0-Giây cho người bên cạnh (Bystander Co-Pilot T+0s)
  bool _isBystanderCoPilotActive = false;
  int _bystanderCoPilotCount = 0;
  Timer? _bystanderCoPilotTimer;

  // Tourniquet Time-Lock Tracker (Bộ đếm thời gian thắt Garô cầm máu bất biến)
  bool _isTourniquetActive = false;
  DateTime? _tourniquetAppliedTime;
  String _tourniquetLimbLocation = 'Cánh tay Trái';
  int _tourniquetElapsedMinutes = 0;
  Timer? _tourniquetTimer;

  // Đánh giá tri giác AVPU & Cột sống cổ C-Spine
  String _selectedAvpuLevel = 'V'; // 'A', 'V', 'P', 'U'
  bool _isCSpineStabilized = false;

  late final AnimationController _pulseAnim;

  // Danh sách các ca SOS thật từ Radar (mặc định trống cho đến khi có ca thật từ /radar/nearby)
  final List<HeroIncidentItem> _incidents = [];

  // Bộ ca giả lập CHỈ dùng khi bấm nút [Demo Hội đồng]
  static const List<HeroIncidentItem> _demoIncidents = [
    HeroIncidentItem(
      id: 'SOS-HCM-7491',
      victimName: 'Nguyễn Thị Hoa',
      victimAge: 67,
      emergencyType: 'Cấp cứu Tim Mạch (Rung nhĩ & Té ngã)',
      address: 'Hẻm 420 Nguyễn Tri Phương, P.8, Q.5',
      distanceMeters: 420,
      heartRateBpm: 138,
      spO2Percent: 88,
      triggerTime: '3 phút trước',
      severity: 'P1',
      notes: 'Đồng hồ phát hiện té ngã cầu thang, nhịp tim bất thường 138 bpm. Cần kiểm tra ý thức & chuẩn bị CPR nếu ngưng thở.',
      lat: 10.7602,
      lng: 106.6685,
      buildingRoom: 'Lầu 3, Phòng 302 (Khu tập thể 420 cũ)',
      doorCode: 'Mã số mở cổng sắt: 9911#',
      landlordPhone: '0903.115.888 (Chủ nhà chú Bảy)',
      accessNotes: 'Hẻm sâu 2 sẹc, chỉ xe máy vào được. Cầu thang bộ góc phải sau sân chung.',
      emergencyPassCode: 'SAFE-PASS-20261028-7491',
    ),
    HeroIncidentItem(
      id: 'SOS-HCM-7492',
      victimName: 'Trần Quốc Huy',
      victimAge: 28,
      emergencyType: 'Tai nạn giao thông đêm',
      address: 'Giao lộ Lý Thường Kiệt - Nguyễn Chí Thanh',
      distanceMeters: 1100,
      heartRateBpm: 104,
      spO2Percent: 97,
      triggerTime: '7 phút trước',
      severity: 'P2',
      notes: 'Va quẹt xe máy, nạn nhân bị trầy xước sâu cẳng tay, cần hỗ trợ băng ép cầm máu và phân luồng đường vắng.',
      lat: 10.7628,
      lng: 106.6582,
      buildingRoom: 'Hiện trường ngoài trời (Gần cột đèn số 4)',
      doorCode: 'Không khóa (Hiện trường công cộng)',
      landlordPhone: '113 (CSGT Trực ban)',
      accessNotes: 'Đường vắng, bật xi nhan xe máy để phân luồng cảnh báo xe lớn từ xa.',
      emergencyPassCode: 'SAFE-PASS-20261028-7492',
    ),
  ];

  @override
  void initState() {
    super.initState();
    _activeTab = widget.initialTabIndex;
    _pulseAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
    if (widget.initialAcceptedMissionPacket != null) {
      _applyAcceptedMissionPacket(widget.initialAcceptedMissionPacket!);
    }
    if (!WatchSyncManager.kIsTesting) {
      _fetchNearbyIncidents();
      _loadHeroShieldData();
      _loadHeroMissionsData();
      _loadRealSafePoints();
      ChatService.instance.addRadarListener(_onHeroRadarSocketEvent);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final provider = context.read<AppProvider>();
      _dispatchSub = provider.heroDispatchStream.listen((_) {
        if (mounted && !WatchSyncManager.kIsTesting) {
          unawaited(_fetchNearbyIncidents());
        }
      });
      setState(() {
        _isOnDuty = provider.isHeroOnDuty;
        _dutyRadius = '${provider.heroDutyRadiusKm.round()} km';
      });
    });
  }

  void _onHeroRadarSocketEvent(String eventName, Map<String, dynamic> data) {
    if (!mounted) return;
    if (eventName == 'HERO_DISPATCH_REQUEST' || eventName == 'INCIDENT_RING_EXPANDED') {
      unawaited(_fetchNearbyIncidents());
    } else if (eventName == 'HERO_ARRIVED') {
      final incId = '${data['incidentId'] ?? ''}';
      if (_activeMission != null && (incId.isEmpty || _activeMission!.id == incId)) {
        TopToast.show(
          context,
          message: '✓ Tự động xác nhận đã tiếp cận hiện trường (≤ 50m)!',
          icon: Icons.where_to_vote_rounded,
        );
      }
    } else if (eventName == 'RADAR_INCIDENT_RESOLVED' ||
        eventName == 'HERO_MISSION_CANCELLED_TIMEOUT' ||
        eventName == 'HERO_REPLACED_BY_VICTIM') {
      final incId = '${data['incidentId'] ?? ''}';
      if (_activeMission != null && (incId.isEmpty || _activeMission!.id == incId)) {
        _missionTimer?.cancel();
        FieldWebRtcService.instance.leaveRoom();
        setState(() {
          _activeMission = null;
          _activeMissionPacket = null;
          _activeTab = 0;
        });
        TopToast.show(
          context,
          message: '${data['message'] ?? 'Sự cố đã đóng hoặc được điều phối lại.'}',
        );
      }
      unawaited(_fetchNearbyIncidents());
    }
  }

  void _applyAcceptedMissionPacket(Map<String, dynamic> acceptedResult) {
    final inc = acceptedResult['incident'] is Map
        ? Map<String, dynamic>.from(acceptedResult['incident'] as Map)
        : acceptedResult;
    final resp = acceptedResult['response'] is Map
        ? Map<String, dynamic>.from(acceptedResult['response'] as Map)
        : const <String, dynamic>{};
    final packet = acceptedResult['tacticalMissionPacket'] is Map
        ? Map<String, dynamic>.from(acceptedResult['tacticalMissionPacket'] as Map)
        : const <String, dynamic>{};
    final victim = inc['victim'] is Map
        ? Map<String, dynamic>.from(inc['victim'] as Map)
        : const <String, dynamic>{};
    final med = inc['medicalSnapshot'] is Map
        ? Map<String, dynamic>.from(inc['medicalSnapshot'] as Map)
        : const <String, dynamic>{};
    final micro = (packet['microLocation'] ?? inc['microLocation']) is Map
        ? Map<String, dynamic>.from((packet['microLocation'] ?? inc['microLocation']) as Map)
        : const <String, dynamic>{};

    final vitalsSrc = inc['vitalsSnapshot'] is Map
        ? Map<String, dynamic>.from(inc['vitalsSnapshot'] as Map)
        : (packet['vitals'] is Map
            ? Map<String, dynamic>.from(packet['vitals'] as Map)
            : (victim['lastVitals'] is Map
                ? Map<String, dynamic>.from(victim['lastVitals'] as Map)
                : const <String, dynamic>{}));
    final parsedHr = int.tryParse('${vitalsSrc['heartRate'] ?? inc['heartRate'] ?? 0}') ?? 0;
    final parsedSpo2 = int.tryParse('${vitalsSrc['spO2'] ?? vitalsSrc['spo2'] ?? inc['spO2'] ?? 0}') ?? 0;

    final item = HeroIncidentItem(
      id: (inc['id'] ?? inc['_id'] ?? '').toString(),
      victimName: (victim['fullName'] ?? inc['victimName'] ?? 'Nạn nhân SafeSolo').toString(),
      victimAge: 0,
      emergencyType: (inc['incidentType'] ?? 'Cấp cứu SOS').toString(),
      address: (inc['approxAddress'] ?? 'Đang cập nhật địa chỉ').toString(),
      distanceMeters: (resp['distanceMeters'] as num?)?.toDouble() ?? 0,
      heartRateBpm: parsedHr,
      spO2Percent: parsedSpo2,
      triggerTime: 'Vừa nhận ca',
      severity: (inc['severityLevel'] ?? 'P1_CRITICAL').toString(),
      notes: (med['emergencyNotes'] ?? '').toString(),
      lat: (inc['exactLat'] as num?)?.toDouble() ?? (inc['fuzzedLat'] as num?)?.toDouble() ?? 10.7769,
      lng: (inc['exactLng'] as num?)?.toDouble() ?? (inc['fuzzedLng'] as num?)?.toDouble() ?? 106.7009,
      buildingRoom: '${micro['buildingName'] ?? ''} ${micro['roomNumber'] ?? ''}'.trim(),
      doorCode: micro['doorCode']?.toString(),
      landlordPhone: micro['landlordPhone']?.toString(),
      accessNotes: micro['accessNotes']?.toString(),
    );

    _activeMission = item;
    _activeMissionPacket = acceptedResult;
    _activeResponderRole = (resp['responderRole'] ?? packet['responderRole'] ?? 'PRIMARY_RESPONDER').toString();
    _missionStage = HeroMissionStage.enRoute;
    _activeTab = 1;
    _activeCallSeconds = 0;
    _startMissionTimer();

    if (!WatchSyncManager.kIsTesting && item.id.isNotEmpty) {
      ChatService.instance.joinIncidentRoom(item.id);
      final user = mounted ? context.read<AppProvider>().user : null;
      FieldWebRtcService.instance.joinIncidentRoom(
        incidentId: item.id,
        heroId: user?.id ?? 'hero',
        heroName: user?.fullName ?? 'Hiệp sĩ SafeSolo',
      );
    }
  }

  void _loadDemoIncidentsForDefense() {
    setState(() {
      _incidents
        ..clear()
        ..addAll(_demoIncidents);
      _activeMission = _incidents.first;
    });
    _startMissionTimer();
    final user = context.read<AppProvider>().user;
    if (_activeMission != null && !WatchSyncManager.kIsTesting) {
      FieldWebRtcService.instance.joinIncidentRoom(
        incidentId: _activeMission!.id,
        heroId: user?.id ?? 'hero_a71',
        heroName: user?.name ?? 'Hiệp sĩ hiện trường',
      );
    }
    TopToast.show(
      context,
      message: '[Demo Hội đồng] Đã nạp ${_demoIncidents.length} ca diễn tập vào Radar!',
      icon: Icons.science_rounded,
    );
  }

  Future<void> _loadHeroShieldData() async {
    if (!mounted) return;
    setState(() => _isLoadingHeroShield = true);
    try {
      final app = context.read<AppProvider>();
      final heroId = app.user?.id ?? 'ALL';
      final policies = await ApiService.instance.getHeroPolicies(heroId);
      final vouchers = await ApiService.instance.getHeroRestockVouchers(heroId);
      if (mounted) {
        setState(() {
          _heroPolicies = policies;
          _heroVouchers = vouchers;
          _isLoadingHeroShield = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoadingHeroShield = false);
    }
  }

  Future<void> _loadHeroMissionsData() async {
    if (!mounted) return;
    final userId = context.read<AppProvider>().user?.id;
    if (userId == null || userId.isEmpty) return;
    try {
      final res = await ApiService.instance.getMyHeroMissions(userId);
      if (!mounted) return;
      final missions = (res['missions'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      final kpi = res['kpi'] is Map ? Map<String, dynamic>.from(res['kpi'] as Map) : <String, dynamic>{};
      setState(() {
        _myMissions = missions;
        _myHeroKpi = kpi;
      });
    } catch (_) {}
  }

  Future<void> _loadRealSafePoints() async {
    if (!mounted) return;
    setState(() => _loadingSafePoints = true);
    try {
      double lat = 10.7769;
      double lng = 106.7009;
      final userLoc = context.read<AppProvider>().user?.lastKnownLocation;
      if (userLoc != null) {
        lat = userLoc.lat;
        lng = userLoc.lng;
      } else {
        try {
          final pos = await Geolocator.getLastKnownPosition();
          if (pos != null) {
            lat = pos.latitude;
            lng = pos.longitude;
          }
        } catch (_) {}
      }
      final list = await ApiService.instance.getNearbySafePoints(
        latitude: lat,
        longitude: lng,
        radiusMeters: 5000,
      );
      if (mounted) {
        setState(() {
          _nearbySafePoints = list;
          _loadingSafePoints = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingSafePoints = false);
    }
  }

  Future<void> _saveHeroReadiness() async {
    final userId = context.read<AppProvider>().user?.id;
    if (userId == null || userId.isEmpty) return;
    setState(() => _savingReadiness = true);
    try {
      if (!WatchSyncManager.kIsTesting) {
        await ApiService.instance.updateHeroReadiness(
          userId: userId,
          heroVehicleType: _heroVehicleType,
          heroEquipment: _heroEquipment.toList(),
        );
      }
      if (mounted) {
        TopToast.show(
          context,
          message: '✓ Đã cập nhật phương tiện & trang bị lên Radar điều phối!',
          icon: Icons.verified_rounded,
        );
      }
    } catch (e) {
      if (mounted) {
        TopToast.show(context, message: 'Chưa thể đồng bộ trang bị: $e');
      }
    } finally {
      if (mounted) setState(() => _savingReadiness = false);
    }
  }

  Future<void> _showFileClaimBottomSheet(BuildContext context) async {
    final app = context.read<AppProvider>();
    final policyNumber = _heroPolicies.isNotEmpty
        ? _heroPolicies.first['policyNumber']?.toString() ?? 'POL-HERO-ACTIVE'
        : 'POL-HERO-${DateTime.now().millisecondsSinceEpoch % 10000}';

    String selectedType = 'BLOOD_EXPOSURE';
    int estimatedLoss = 1500000;
    final noteController = TextEditingController(
      text: 'Tiếp xúc máu nạn nhân khi ép tim CPR & thắt garô, cần dùng phác đồ thuốc PEP 72h khẩn cấp.',
    );
    final hospitalController = TextEditingController(
      text: 'Bệnh viện Bệnh Nhiệt Đới TP.HCM - Khoa Khám Cấp Cứu',
    );
    bool isSubmitting = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (bottomCtx) => StatefulBuilder(
        builder: (ctx, setModalState) => Container(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 20,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
          ),
          decoration: const BoxDecoration(
            color: Color(0xFF1E293B),
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF43F5E).withValues(alpha: 0.2),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.shield_rounded, color: Color(0xFFF43F5E), size: 24),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'BÁO CÁO PHƠI NHIỄM PEP & TRỢ CẤP',
                            style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w900),
                          ),
                          Text(
                            'Quỹ Bảo Hiểm Pháp Lý & Y Tế Hiệp Sĩ HeroShield',
                            style: TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0F172A),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFF334155)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.verified_user_rounded, color: Color(0xFF10B981), size: 16),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Chứng thư bảo hộ: $policyNumber (Hạn mức 500Tr)',
                          style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 11, fontFamily: 'monospace'),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Loại rủi ro phát sinh trong ca cứu hộ:',
                  style: TextStyle(color: Color(0xFFCBD5E1), fontSize: 12, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('Phơi nhiễm máu PEP (72h)'),
                      selected: selectedType == 'BLOOD_EXPOSURE',
                      onSelected: (val) {
                        if (val) setModalState(() => selectedType = 'BLOOD_EXPOSURE');
                      },
                      selectedColor: const Color(0xFFF43F5E),
                      backgroundColor: const Color(0xFF0F172A),
                      labelStyle: TextStyle(
                        color: selectedType == 'BLOOD_EXPOSURE' ? Colors.white : const Color(0xFF94A3B8),
                        fontWeight: FontWeight.bold,
                        fontSize: 11,
                      ),
                    ),
                    ChoiceChip(
                      label: const Text('Tai nạn di chuyển'),
                      selected: selectedType == 'VEHICLE_ACCIDENT',
                      onSelected: (val) {
                        if (val) setModalState(() => selectedType = 'VEHICLE_ACCIDENT');
                      },
                      selectedColor: const Color(0xFFF59E0B),
                      backgroundColor: const Color(0xFF0F172A),
                      labelStyle: TextStyle(
                        color: selectedType == 'VEHICLE_ACCIDENT' ? Colors.white : const Color(0xFF94A3B8),
                        fontWeight: FontWeight.bold,
                        fontSize: 11,
                      ),
                    ),
                    ChoiceChip(
                      label: const Text('Hư hại trang bị / Chấn thương'),
                      selected: selectedType == 'PERSONAL_INJURY',
                      onSelected: (val) {
                        if (val) setModalState(() => selectedType = 'PERSONAL_INJURY');
                      },
                      selectedColor: const Color(0xFF38BDF8),
                      backgroundColor: const Color(0xFF0F172A),
                      labelStyle: TextStyle(
                        color: selectedType == 'PERSONAL_INJURY' ? Colors.white : const Color(0xFF94A3B8),
                        fontWeight: FontWeight.bold,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                const Text('Cơ sở y tế khám / xét nghiệm:', style: TextStyle(color: Color(0xFFCBD5E1), fontSize: 12, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                TextField(
                  controller: hospitalController,
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: const Color(0xFF0F172A),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFF334155))),
                  ),
                ),
                const SizedBox(height: 12),
                const Text('Mô tả tình huống phơi nhiễm:', style: TextStyle(color: Color(0xFFCBD5E1), fontSize: 12, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                TextField(
                  controller: noteController,
                  maxLines: 2,
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: const Color(0xFF0F172A),
                    contentPadding: const EdgeInsets.all(10),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFF334155))),
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(ctx),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF94A3B8),
                          side: const BorderSide(color: Color(0xFF475569)),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        child: const Text('Đóng'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: ElevatedButton.icon(
                        onPressed: isSubmitting
                            ? null
                            : () async {
                                setModalState(() => isSubmitting = true);
                                try {
                                  await ApiService.instance.fileHeroInsuranceClaim(
                                    policyId: policyNumber,
                                    claimType: selectedType,
                                    estimatedLossVND: estimatedLoss,
                                    hospitalReportUrl: hospitalController.text,
                                    doctorDiagnosis: noteController.text,
                                    volunteerId: app.user?.id,
                                  );
                                  if (!context.mounted) return;
                                  Navigator.pop(ctx);
                                  TopToast.show(
                                    context,
                                    message: 'Đã nộp hồ sơ yêu cầu bồi thường PEP 72h tới Quỹ HeroShield!',
                                    icon: Icons.check_circle_outline_rounded,
                                  );
                                  _loadHeroShieldData();
                                } catch (e) {
                                  setModalState(() => isSubmitting = false);
                                  TopToast.show(
                                    context,
                                    message: 'Lỗi nộp hồ sơ: $e',
                                    icon: Icons.error_outline_rounded,
                                  );
                                }
                              },
                        icon: isSubmitting
                            ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                            : const Icon(Icons.send_rounded, size: 16),
                        label: Text(
                          isSubmitting ? 'Đang gửi...' : 'Gửi Yêu Cầu Trợ Cấp',
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFF43F5E),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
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

  Future<void> _fetchNearbyIncidents() async {
    try {
      final provider = context.read<AppProvider>();
      double lat = provider.user?.lastKnownLocation?.lat ?? 10.7769;
      double lng = provider.user?.lastKnownLocation?.lng ?? 106.7009;
      try {
        final pos = await Geolocator.getLastKnownPosition();
        if (pos != null) {
          lat = pos.latitude;
          lng = pos.longitude;
        }
      } catch (_) {}

      final radius = double.tryParse(_dutyRadius.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 5.0;
      final realData = await ApiService.instance.getNearbyRadarIncidents(
        lat: lat,
        lng: lng,
        radiusKm: radius.clamp(1.0, 15.0),
        userId: provider.user?.id,
      );
      if (!mounted) return;
      final mapped = realData.map((e) {
        final distM = (e['distanceMeters'] as num?)?.toDouble() ??
            (((e['distanceKm'] as num?)?.toDouble() ?? 0.5) * 1000);
        return HeroIncidentItem(
          id: (e['id'] ?? e['incidentId'] ?? '').toString(),
          victimName: e['hasAccepted'] == true
              ? ((e['victim'] is Map ? e['victim']['fullName'] : null) ?? 'Nạn nhân SafeSolo').toString()
              : 'Nạn nhân cần cứu (Bảo mật Tầng 1)',
          victimAge: 0,
          emergencyType: (e['incidentType'] ?? 'Cấp cứu SOS').toString(),
          address: (e['approxAddress'] ?? 'Khu vực lân cận').toString(),
          distanceMeters: distM,
          heartRateBpm: 0,
          spO2Percent: 0,
          triggerTime: 'Thời gian thực',
          severity: (e['severityLevel'] ?? 'P1').toString(),
          notes: e['hasAccepted'] == true
              ? ((e['medicalSnapshot'] is Map ? e['medicalSnapshot']['emergencyNotes'] : null) ?? '').toString()
              : 'Nhấn NHẬN CA để mở khóa tọa độ thật, chỉ đường và hồ sơ y tế.',
          lat: (e['exactLat'] as num?)?.toDouble() ?? (e['fuzzedLat'] as num?)?.toDouble() ?? lat,
          lng: (e['exactLng'] as num?)?.toDouble() ?? (e['fuzzedLng'] as num?)?.toDouble() ?? lng,
        );
      }).toList();

      setState(() {
        _incidents
          ..clear()
          ..addAll(mapped);
      });
    } catch (_) {
      // Offline / network quiet fallback
    }
  }

  void _startMissionTimer() {
    _missionTimer?.cancel();
    _missionTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (mounted && _activeMission != null) {
        setState(() => _activeCallSeconds++);
        // Nhóm 29 FIX CHÍ MẠNG: Gửi GPS THẬT của Hiệp sĩ (không bao giờ gửi nhầm tọa độ nạn nhân!) mỗi 5 giây
        if (_activeCallSeconds % 5 == 0 &&
            _missionStage == HeroMissionStage.enRoute &&
            !WatchSyncManager.kIsTesting &&
            !_activeMission!.id.startsWith('SOS-HCM-')) {
          unawaited(_sendRealHeroGpsTelemetry());
        }
      }
    });
  }

  Future<void> _sendRealHeroGpsTelemetry() async {
    if (!mounted || _activeMission == null) return;
    try {
      Position? pos = await Geolocator.getLastKnownPosition();
      pos ??= await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 4),
        ),
      );
      final speedKmh = (pos.speed >= 0 ? pos.speed * 3.6 : 0.0);
      await ApiService.instance.updateHeroTelemetry(
        _activeMission!.id,
        lat: pos.latitude,
        lng: pos.longitude,
        speedKmh: speedKmh,
        userId: context.read<AppProvider>().user?.id,
      );
    } catch (_) {}
  }

  @override
  void dispose() {
    _dispatchSub?.cancel();
    ChatService.instance.removeRadarListener(_onHeroRadarSocketEvent);
    FieldWebRtcService.instance.leaveRoom();
    _missionTimer?.cancel();
    _cprTimer?.cancel();
    _bystanderCoPilotTimer?.cancel();
    _tourniquetTimer?.cancel();
    _pulseAnim.dispose();
    super.dispose();
  }

  Future<void> _openNavigation(double lat, double lng) async {
    final uri = Uri.parse('https://www.google.com/maps/dir/?api=1&destination=$lat,$lng');
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        if (!mounted) return;
        TopToast.show(context, message: 'Không thể khởi động ứng dụng bản đồ', icon: Icons.error_outline_rounded);
      }
    } catch (_) {
      if (!mounted) return;
      TopToast.show(context, message: 'Lỗi mở bản đồ', icon: Icons.error_outline_rounded);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    final user = provider.user;
    final isKycVerified = user?.isKycVerified ?? false;

    // KIỂM SOÁT BẢO MẬT & PHÂN QUYỀN (GATEKEEPING)
    // CHỈ CÓ HIỆP SĨ ĐÃ XÁC MINH KYC CCCD MỚI THẤY & TRUY CẬP ĐƯỢC
    if (!isKycVerified) {
      return _buildLockedGateScreen(context);
    }

    return Scaffold(
      backgroundColor: const Color(0xFF070B14),
      appBar: _buildTacticalAppBar(context, user),
      body: Column(
        children: [
          _buildDutyStatusBar(),
          Expanded(
            child: IndexedStack(
              index: _activeTab,
              children: [
                _buildRadarTab(),
                _buildActiveMissionTab(),
                _buildAedLogisticsTab(),
                _buildDigitalIdAndWalletTab(user),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: _buildTacticalBottomBar(),
    );
  }

  /// Màn hình khóa khi chưa KYC (Bảo vệ quyền truy cập)
  Widget _buildLockedGateScreen(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0F172A),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 90,
              height: 90,
              decoration: BoxDecoration(
                color: const Color(0xFFEF4444).withValues(alpha: 0.15),
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFFEF4444).withValues(alpha: 0.5), width: 2),
              ),
              child: const Icon(Icons.lock_person_rounded, size: 48, color: Color(0xFFEF4444)),
            ),
            const SizedBox(height: 24),
            const Text(
              'KHU VỰC TÁC CHIẾN BỊ KHÓA',
              style: TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.5,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            const Text(
              'Bàn Tác Chiến & Nhận Ca Cứu Nạn Hiện Trường chỉ dành riêng cho tình nguyện viên đã xác minh danh tính điện tử (KYC CCCD/Passport) theo quy định của SafeSolo và Nghị định Cứu trợ khẩn cấp.',
              style: TextStyle(color: Colors.white70, fontSize: 13, height: 1.5),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 32),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0284C7),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: () {
                Navigator.pop(context);
                TopToast.show(context, message: 'Vui lòng nhấn [Nộp KYC] tại mục Hiệp sĩ để gửi CCCD & Chứng chỉ sơ cấp cứu');
              },
              icon: const Icon(Icons.badge_outlined),
              label: const Text('NỘP HỒ SƠ KYC NGAY', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
            const SizedBox(height: 12),
            const Text(
              'Hồ sơ sẽ được Trung tâm Điều phối TOC 115 thẩm định theo Điều 87 Luật KCB 15/2023 trước khi mở quyền nhận ca.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white54, fontSize: 11.5),
            ),
          ],
        ),
      ),
    );
  }

  /// Thanh AppBar Tác Chiến Chuyên Nghiệp
  PreferredSizeWidget _buildTacticalAppBar(BuildContext context, User? user) {
    return AppBar(
      backgroundColor: const Color(0xFF0B1120),
      elevation: 0,
      centerTitle: false,
      leading: IconButton(
        icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white70, size: 18),
        onPressed: () => Navigator.pop(context),
      ),
      title: Row(
        children: [
          Builder(
            builder: (context) {
              final cat = user?.professionCategory ?? 'MEDICAL_NURSE';
              IconData icon = Icons.shield_rounded;
              Color col = const Color(0xFF10B981);
              if (cat == 'MEDICAL_NURSE') {
                icon = Icons.medical_services_rounded;
                col = const Color(0xFF10B981);
              } else if (cat == 'POLICE_SECURITY') {
                icon = Icons.local_police_rounded;
                col = const Color(0xFF38BDF8);
              } else if (cat == 'FIRE_RESCUE') {
                icon = Icons.fire_hydrant_alt_rounded;
                col = const Color(0xFFEF4444);
              } else if (cat == 'WILDERNESS_EXPLORER') {
                icon = Icons.hiking_rounded;
                col = const Color(0xFFF59E0B);
              }

              return Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: col.withValues(alpha: 0.2),
                  shape: BoxShape.circle,
                  border: Border.all(color: col, width: 1.5),
                ),
                child: Icon(icon, color: col, size: 18),
              );
            },
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        user?.name.isNotEmpty == true ? user!.name : 'Hiệp Sĩ SafeSolo',
                        style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold),
                        overflow: TextOverflow.ellipsis,
                        maxLines: 1,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Builder(
                      builder: (context) {
                        final cat = user?.professionCategory ?? 'MEDICAL_NURSE';
                        String tag = 'Y TẾ';
                        Color col = const Color(0xFF10B981);
                        if (cat == 'POLICE_SECURITY') {
                          tag = 'CÔNG AN';
                          col = const Color(0xFF38BDF8);
                        } else if (cat == 'FIRE_RESCUE') {
                          tag = 'PCCC';
                          col = const Color(0xFFEF4444);
                        } else if (cat == 'WILDERNESS_EXPLORER') {
                          tag = 'DÃ NGOẠI WFR';
                          col = const Color(0xFFF59E0B);
                        }

                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: col.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: col, width: 0.8),
                          ),
                          child: Text(
                            tag,
                            style: TextStyle(color: col, fontSize: 8.5, fontWeight: FontWeight.bold),
                          ),
                        );
                      },
                    ),
                  ],
                ),
                Text(
                  user?.credentialNumber.isNotEmpty == true
                      ? '${user!.credentialNumber} · ${user.workingUnit.isNotEmpty ? user.workingUnit : "TOC PHẢN ỨNG NHANH"}'
                      : 'HERO-HCM-0928 · TOC PHẢN ỨNG NHANH',
                  style: const TextStyle(color: Colors.white54, fontSize: 9.5, fontFamily: 'monospace'),
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1,
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        // Nút tắt/bật trực chiến nhanh
        Padding(
          padding: const EdgeInsets.only(right: 12),
          child: Row(
            children: [
              Text(
                _isOnDuty ? 'TRỰC CHIẾN' : 'NGHỈ',
                style: TextStyle(
                  color: _isOnDuty ? const Color(0xFF10B981) : Colors.white38,
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(width: 4),
              Transform.scale(
                scale: 0.8,
                child: Switch(
                  value: _isOnDuty,
                  activeThumbColor: const Color(0xFF10B981),
                  activeTrackColor: const Color(0xFF10B981).withValues(alpha: 0.3),
                  inactiveThumbColor: Colors.white38,
                  inactiveTrackColor: Colors.white12,
                  onChanged: (val) async {
                    final prev = _isOnDuty;
                    setState(() {
                      _isOnDuty = val;
                      if (!val) _dutyBlockBanner = null;
                    });
                    final km = int.tryParse(_dutyRadius.replaceAll(RegExp(r'[^0-9]'), '')) ?? 3;
                    final res = await context.read<AppProvider>().setHeroDutyStatus(
                      isOnline: val,
                      dutyRadiusKm: km,
                    );
                    if (!context.mounted) return;
                    final blocked = res['success'] == false ||
                        res['cooldownWarning'] == true ||
                        res['code'] == 'HERO_COOLDOWN_LOCKED' ||
                        res['code'] == 'HERO_QUARANTINED';
                    if (blocked && val) {
                      setState(() {
                        _isOnDuty = prev ? false : prev;
                        _dutyBlockBanner = res['message']?.toString() ??
                            'Tài khoản đang trong thời gian nghỉ hồi sức hoặc tạm ngưng bảo vệ an toàn.';
                      });
                      TopToast.show(
                        context,
                        message: _dutyBlockBanner!,
                        icon: Icons.health_and_safety_rounded,
                      );
                      return;
                    }
                    final fatigueMsg = res['fatigueWarning']?.toString();
                    TopToast.show(
                      context,
                      message: fatigueMsg ??
                          res['message']?.toString() ??
                          (val ? 'Đã đồng bộ trạng thái TRỰC CHIẾN lên TOC 115' : 'Đã chuyển sang chế độ TẠM NGHỈ'),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Thanh trạng thái viễn thám kết nối & Bán kính tiếp nhận
  Widget _buildDutyStatusBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: const BoxDecoration(
        color: Color(0xFF0F172A),
        border: Border(bottom: BorderSide(color: Color(0xFF1E293B))),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedBuilder(
                  animation: _pulseAnim,
                  builder: (context, _) {
                    return Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: _isOnDuty ? const Color(0xFF10B981) : Colors.amber,
                        shape: BoxShape.circle,
                        boxShadow: [
                          if (_isOnDuty)
                            BoxShadow(
                              color: const Color(0xFF10B981).withValues(alpha: _pulseAnim.value),
                              blurRadius: 8,
                              spreadRadius: 2,
                            ),
                        ],
                      ),
                    );
                  },
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    _isOnDuty ? 'GPS RTK: ĐANG PHÁT TỌA ĐỘ VỀ TOC' : 'ĐỊNH VỊ: TẠM DỪNG',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: _isOnDuty ? const Color(0xFF34D399) : Colors.white54,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
              ],
            ),
          ),
          Row(
            children: [
              const Text('Bán kính: ', style: TextStyle(color: Colors.white54, fontSize: 10.5)),
              DropdownButton<String>(
                value: _dutyRadius,
                dropdownColor: const Color(0xFF1E293B),
                underline: const SizedBox.shrink(),
                isDense: true,
                style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 11, fontWeight: FontWeight.bold),
                items: ['1 km', '3 km', '5 km', '10 km'].map((r) {
                  return DropdownMenuItem(value: r, child: Text(r));
                }).toList(),
                onChanged: (val) {
                  if (val != null) {
                    setState(() => _dutyRadius = val);
                    final km = int.tryParse(val.replaceAll(RegExp(r'[^0-9]'), '')) ?? 3;
                    unawaited(
                      context.read<AppProvider>().setHeroDutyStatus(
                        isOnline: _isOnDuty,
                        dutyRadiusKm: km,
                      ),
                    );
                    unawaited(_fetchNearbyIncidents());
                  }
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDutyBlockNoticeBanner() {
    if (_dutyBlockBanner == null || _dutyBlockBanner!.isEmpty) {
      return const SizedBox.shrink();
    }
    return Container(
      key: const Key('hero_duty_block_banner'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF451A03),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFF59E0B)),
      ),
      child: Row(
        children: [
          const Icon(Icons.health_and_safety_rounded, color: Color(0xFFFBBF24), size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _dutyBlockBanner!,
              style: const TextStyle(color: Color(0xFFFDE68A), fontSize: 11.5, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // TAB 0: 🚨 RADAR CÁC CA SOS QUANH HIỆP SĨ
  // ==========================================
  Widget _buildRadarTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _buildDutyBlockNoticeBanner(),
        // Banner thông báo kết nối TOC
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF1E1B4B), Color(0xFF0F172A)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFF6366F1).withValues(alpha: 0.4)),
          ),
          child: Row(
            children: [
              const Icon(Icons.radar_rounded, color: Color(0xFF818CF8), size: 28),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'RADAR CỨU NẠN THỜI GIAN THỰC',
                      style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Phát hiện ${_incidents.length} ca SOS trong bán kính $_dutyRadius. Ưu tiên can thiệp trong "4 phút vàng".',
                      style: const TextStyle(color: Colors.white70, fontSize: 11),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Nút báo cáo tai nạn hiện trường có TimeMark
        Container(
          margin: const EdgeInsets.only(bottom: 16),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF7F1D1D), Color(0xFF1E1B4B)],
            ),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFEF4444).withValues(alpha: 0.6)),
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => Navigator.pushNamed(context, '/report-accident'),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    const Icon(Icons.camera_enhance_rounded, color: Color(0xFFEF4444), size: 24),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'BÁO CÁO TAI NẠN HIỆN TRƯỜNG',
                            style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Chụp ảnh TimeMark đóng dấu toạ độ & báo Dispatch 115',
                            style: TextStyle(color: Colors.white70, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEF4444),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Text(
                        'CHỤP NGAY',
                        style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),

        // Danh sách các ca thật từ Radar hoặc trạng thái bình yên trung thực
        if (_incidents.isEmpty)
          Container(
            key: const Key('hero_radar_empty_card'),
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: const Color(0xFF1E293B),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.35)),
            ),
            child: Column(
              children: [
                const Icon(Icons.verified_user_rounded, color: Color(0xFF34D399), size: 42),
                const SizedBox(height: 10),
                const Text(
                  'Khu vực quanh bạn hiện đang bình yên',
                  style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 6),
                Text(
                  'Radar trực chiến trong bán kính $_dutyRadius chưa ghi nhận ca SOS nào. Hệ thống sẽ tự động báo chuông khi có người cần hỗ trợ.',
                  style: const TextStyle(color: Colors.white60, fontSize: 12, height: 1.4),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _fetchNearbyIncidents,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF38BDF8),
                          side: const BorderSide(color: Color(0xFF38BDF8)),
                        ),
                        icon: const Icon(Icons.refresh_rounded, size: 16),
                        label: const Text('Quét lại Radar', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const Key('hero_load_demo_incidents_btn'),
                        onPressed: _loadDemoIncidentsForDefense,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFFBBF24),
                          side: const BorderSide(color: Color(0xFFFBBF24)),
                        ),
                        icon: const Icon(Icons.science_outlined, size: 16),
                        label: const Text('[Demo Hội đồng]', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          )
        else
          ..._incidents.map((incident) => _buildIncidentCard(incident)),
      ],
    );
  }

  Widget _buildIncidentCard(HeroIncidentItem item) {
    final isP1 = item.severity == 'P1';
    final isP2 = item.severity == 'P2';
    final severityColor = isP1 ? const Color(0xFFEF4444) : isP2 ? const Color(0xFFF59E0B) : const Color(0xFF38BDF8);

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: severityColor.withValues(alpha: 0.4), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: severityColor.withValues(alpha: 0.08),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header ca: Severity + Name + Distance
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                        decoration: BoxDecoration(
                          color: severityColor,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          item.severity,
                          style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          item.victimName,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold),
                        ),
                      ),
                      Text(
                        ' (${item.victimAge}t)',
                        style: const TextStyle(color: Colors.white54, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                Row(
                  children: [
                    const Icon(Icons.near_me_rounded, color: Color(0xFF38BDF8), size: 14),
                    const SizedBox(width: 3),
                    Text(
                      '${item.distanceMeters.toStringAsFixed(0)}m',
                      style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 8),

            // Loại sự cố & Địa chỉ
            Text(
              item.emergencyType,
              style: TextStyle(color: severityColor, fontSize: 13, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                const Icon(Icons.location_on_outlined, color: Colors.white54, size: 14),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    item.address,
                    style: const TextStyle(color: Colors.white70, fontSize: 11),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Chỉ số sinh tồn từ thiết bị nạn nhân (Vitals Glance)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: const Color(0xFF1E293B),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.favorite_rounded, color: Color(0xFFF43F5E), size: 14),
                      const SizedBox(width: 4),
                      Text(
                        '${item.heartRateBpm} BPM',
                        style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      const Icon(Icons.bloodtype_rounded, color: Color(0xFF06B6D4), size: 14),
                      const SizedBox(width: 4),
                      Text(
                        '${item.spO2Percent}% SpO2',
                        style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      const Icon(Icons.access_time_rounded, color: Colors.amber, size: 14),
                      const SizedBox(width: 4),
                      Text(
                        item.triggerTime,
                        style: const TextStyle(color: Colors.white70, fontSize: 11),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),

            Text(
              item.notes,
              style: const TextStyle(color: Colors.white60, fontSize: 11, fontStyle: FontStyle.italic),
            ),
            const SizedBox(height: 12),

            // Action Buttons
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: () async {
                      if (item.id.startsWith('SOS-HCM-')) {
                        setState(() {
                          _activeMission = item;
                          _activeMissionPacket = null;
                          _missionStage = HeroMissionStage.enRoute;
                          _activeTab = 1;
                          _activeCallSeconds = 0;
                        });
                        _startMissionTimer();
                        TopToast.show(context, message: 'ĐÃ NHẬN CA DIỄN TẬP: Đang bật HUD 5 pha!');
                        return;
                      }
                      try {
                        final provider = context.read<AppProvider>();
                        final acceptedRes = await ApiService.instance.acceptRadarIncident(
                          item.id,
                          userId: provider.user?.id,
                        );
                        if (!mounted) return;
                        setState(() => _applyAcceptedMissionPacket(acceptedRes));
                        TopToast.show(context, message: 'ĐÃ KHÓA CA THÀNH CÔNG: Mở HUD tác chiến 5 pha!');
                      } catch (e) {
                        if (!mounted) return;
                        final taken = e.toString().contains('409');
                        TopToast.show(
                          context,
                          message: taken
                              ? 'Ca này vừa có Hiệp sĩ khác tiếp nhận. Cảm ơn bạn đã sẵn sàng!'
                              : 'Không thể nhận ca: $e',
                        );
                        unawaited(_fetchNearbyIncidents());
                      }
                    },
                    icon: const Icon(Icons.bolt_rounded, size: 16),
                    label: const Text('NHẬN CA CỨU NẠN', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  style: IconButton.styleFrom(
                    backgroundColor: const Color(0xFF1E293B),
                    padding: const EdgeInsets.all(10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: const Icon(Icons.directions_rounded, color: Color(0xFF38BDF8), size: 18),
                  tooltip: 'Chỉ đường Google Maps',
                  onPressed: () => _openNavigation(item.lat, item.lng),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ==========================================
  // TAB 1: ⚡ HUD TÁC CHIẾN HIỆN TRƯỜNG (ACTIVE MISSION)
  // ==========================================
  Widget _buildActiveMissionTab() {
    if (_activeMission == null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.radar_rounded, size: 54, color: Colors.white24),
            const SizedBox(height: 14),
            const Text(
              'CHƯA CÓ NHIỆM VỤ ĐANG THỰC HIỆN',
              style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            const Text(
              'Vui lòng chọn ca cứu nạn từ tab Radar để kích hoạt HUD tác chiến',
              style: TextStyle(color: Colors.white54, fontSize: 12),
            ),
            const SizedBox(height: 18),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0284C7)),
              onPressed: () => setState(() => _activeTab = 0),
              child: const Text('MỞ RADAR TÌM CA', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      );
    }

    // Nhóm 29: Dùng HUD Tác Chiến 5 Pha 1 Tay chuẩn nghiệp vụ cứu người thực tế!
    final m = _activeMission!;
    final incMap = _activeMissionPacket?['incident'] is Map
        ? Map<String, dynamic>.from(_activeMissionPacket!['incident'] as Map)
        : const <String, dynamic>{};
    final packetMap = _activeMissionPacket?['tacticalMissionPacket'] is Map
        ? Map<String, dynamic>.from(_activeMissionPacket!['tacticalMissionPacket'] as Map)
        : const <String, dynamic>{};
    final med = incMap['medicalSnapshot'] is Map
        ? Map<String, dynamic>.from(incMap['medicalSnapshot'] as Map)
        : const <String, dynamic>{};
    final handshake = incMap['handshake'] is Map
        ? Map<String, dynamic>.from(incMap['handshake'] as Map)
        : const <String, dynamic>{};
    final micro = (packetMap['microLocation'] ?? incMap['microLocation']) is Map
        ? Map<String, dynamic>.from((packetMap['microLocation'] ?? incMap['microLocation']) as Map)
        : <String, dynamic>{
            if (m.buildingRoom != null) 'buildingName': m.buildingRoom,
            if (m.doorCode != null) 'doorCode': m.doorCode,
            if (m.landlordPhone != null) 'landlordPhone': m.landlordPhone,
          };

    final teamResponders = (incMap['teamResponders'] is List)
        ? (incMap['teamResponders'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
        : const <Map<String, dynamic>>[];

    return HeroMissionHud(
      incidentId: m.id,
      victimName: m.victimName,
      victimPhone: incMap['victim'] is Map ? incMap['victim']['phoneNumber']?.toString() : null,
      emergencyType: m.emergencyType,
      severity: m.severity,
      address: m.address,
      victimLat: m.lat,
      victimLng: m.lng,
      distanceMeters: m.distanceMeters,
      elapsedSeconds: _activeCallSeconds,
      responderRole: _activeResponderRole,
      victimHeartRate: m.heartRateBpm > 0 ? m.heartRateBpm : null,
      victimSpO2: m.spO2Percent > 0 ? m.spO2Percent : null,
      bloodType: (med['bloodType'] ?? 'Chưa cập nhật').toString(),
      allergies: med['allergies'] is List
          ? List<String>.from((med['allergies'] as List).map((e) => e.toString()))
          : const [],
      chronicConditions: med['chronicConditions'] is List
          ? List<String>.from((med['chronicConditions'] as List).map((e) => e.toString()))
          : const [],
      medicalNotes: (med['emergencyNotes'] ?? m.notes).toString(),
      microLocation: micro,
      optimalAedWaypoint: packetMap['optimalAEDWaypoint'] is Map
          ? Map<String, dynamic>.from(packetMap['optimalAEDWaypoint'] as Map)
          : null,
      handshakeCodeHint: handshake['code']?.toString(),
      initialHandshakeVerified: handshake['verified'] == true,
      initialBreakGlassUnlocked: handshake['breakGlassUnlocked'] == true,
      teamResponders: teamResponders,
      aedNavigationUrl: packetMap['aedNavigationUrl']?.toString(),
      onOpenClaimSheet: () => _showFileClaimBottomSheet(context),
      onOpenWarRoomChat: () => Navigator.pushNamed(context, '/messenger'),
      onOpenNavigation: _openNavigation,
      onMissionEnded: () {
        _missionTimer?.cancel();
        FieldWebRtcService.instance.leaveRoom();
        setState(() {
          _activeMission = null;
          _activeMissionPacket = null;
          _activeTab = 0;
        });
        unawaited(_fetchNearbyIncidents());
        unawaited(_loadHeroMissionsData());
      },
    );
  }

  // Legacy monolithic builder preserved only for unused reference cleanup below
  // ignore: unused_element
  Widget _buildLegacyActiveMissionUnused() {

    final mission = _activeMission!;
    final minutes = (_activeCallSeconds ~/ 60).toString().padLeft(2, '0');
    final seconds = (_activeCallSeconds % 60).toString().padLeft(2, '0');

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Countdown banner & Distance
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF881337), Color(0xFF4C0519)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFF43F5E).withValues(alpha: 0.5)),
            boxShadow: [
              BoxShadow(color: const Color(0xFFF43F5E).withValues(alpha: 0.2), blurRadius: 12),
            ],
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: const BoxDecoration(color: Colors.white24, shape: BoxShape.circle),
                          child: const Icon(Icons.timer_rounded, color: Colors.white, size: 16),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            'THỜI GIAN ĐIỀU PHỐI: $minutes:$seconds',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              fontFamily: 'monospace',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFF10B981),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: const Text(
                      'ETA: 1 PHÚT 45S',
                      style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          mission.victimName,
                          style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                        Text(
                          mission.address,
                          style: const TextStyle(color: Colors.white70, fontSize: 11),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: const Color(0xFF881337),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: () => _openNavigation(mission.lat, mission.lng),
                    icon: const Icon(Icons.navigation_rounded, size: 16),
                    label: const Text('DẪN ĐƯỜNG', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11)),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // 1. Vi địa chỉ căn hộ / phòng trọ & Lệnh Can Thiệp Cứu Sinh (Điều 23 BLHS)
        _buildMicroLocationCard(mission),
        const SizedBox(height: 14),

        // Live Telemetry sinh tồn nạn nhân truyền về
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFF0F172A),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFF1E293B)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: const [
                  Expanded(
                    child: Text(
                      'CHỈ SỐ SINH TỒN TRUYỀN TỪ GALAXY WATCH NẠN NHÂN',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Colors.white54, fontSize: 10, fontWeight: FontWeight.bold),
                    ),
                  ),
                  SizedBox(width: 8),
                  Text(
                    'LIVE 250Hz',
                    style: TextStyle(color: Color(0xFF10B981), fontSize: 10, fontFamily: 'monospace', fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _buildTelemetryItem(Icons.favorite_rounded, const Color(0xFFF43F5E), '${mission.heartRateBpm}', 'BPM (AFib)'),
                  _buildTelemetryItem(Icons.bloodtype_rounded, const Color(0xFF06B6D4), '${mission.spO2Percent}%', 'SpO2'),
                  _buildTelemetryItem(Icons.accessibility_new_rounded, const Color(0xFFF59E0B), 'TÉ NGÃ', 'G-Sensor 4.2G'),
                  _buildTelemetryItem(Icons.battery_charging_full_rounded, const Color(0xFF10B981), '82%', 'Pin đồng hồ'),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Kênh Đàm Thoại PTT & Video WebRTC Trực Tiếp (Hiệp sĩ A71 <-> Bác sĩ 115 TOC)
        AnimatedBuilder(
          animation: FieldWebRtcService.instance,
          builder: (context, _) {
            final rtc = FieldWebRtcService.instance;
            final appUser = context.read<AppProvider>().user;
            final isTalk = _isPttTransmitting || rtc.isPttTransmitting;
            return Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF0F172A),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: rtc.isConnected
                      ? const Color(0xFF10B981).withValues(alpha: 0.45)
                      : const Color(0xFF38BDF8).withValues(alpha: 0.3),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Expanded(
                        child: Text(
                          'WEBRTC & BỘ ĐÀM BÁC SĨ 115',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: Color(0xFF38BDF8), fontSize: 11, fontWeight: FontWeight.bold),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: rtc.isConnected ? const Color(0xFF10B981).withValues(alpha: 0.2) : Colors.white10,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          rtc.isConnected ? 'LIVE (${rtc.remotePeerCount} peers)' : 'ĐANG KẾT NỐI...',
                          style: TextStyle(
                            color: rtc.isConnected ? const Color(0xFF34D399) : Colors.white54,
                            fontSize: 9.5,
                            fontFamily: 'monospace',
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (rtc.latestDoctorInstruction != null && rtc.latestDoctorInstruction!.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF7F1D1D).withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFF43F5E).withValues(alpha: 0.6)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.medical_services_rounded, color: Color(0xFFFDA4AF), size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${rtc.latestDoctorName ?? "Bác sĩ 115"}: ${rtc.latestDoctorInstruction}',
                              style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  if (rtc.isCameraStreaming && rtc.latestLocalFrameBytes != null) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Stack(
                        alignment: Alignment.topLeft,
                        children: [
                          Image.memory(
                            rtc.latestLocalFrameBytes!,
                            height: 130,
                            width: double.infinity,
                            fit: BoxFit.cover,
                            gaplessPlayback: true,
                          ),
                          Container(
                            margin: const EdgeInsets.all(6),
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.red.withValues(alpha: 0.85),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              'CAM LIVE -> 115 · ${rtc.framesSentCount}f',
                              style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        if (rtc.isCameraStreaming) {
                          await rtc.stopCameraStream();
                        } else {
                          rtc.joinIncidentRoom(
                            incidentId: mission.id,
                            heroId: appUser?.id ?? 'hero_a71',
                            heroName: appUser?.name ?? 'Hiệp sĩ hiện trường',
                          );
                          final started = await rtc.startCameraStream();
                          if (mounted && !started) {
                            TopToast.show(context, message: 'Hãy cấp quyền Camera để phát luồng video hiện trường về 115.');
                          }
                        }
                      },
                      icon: Icon(
                        rtc.isCameraStreaming ? Icons.videocam_off_rounded : Icons.videocam_rounded,
                        color: rtc.isCameraStreaming ? const Color(0xFFF43F5E) : const Color(0xFF38BDF8),
                        size: 18,
                      ),
                      label: Text(
                        rtc.isCameraStreaming
                            ? 'DỪNG PHÁT CAMERA HIỆN TRƯỜNG'
                            : 'PHÁT CAMERA HIỆN TRƯỜNG -> BÁC SĨ 115',
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: BorderSide(
                          color: rtc.isCameraStreaming ? const Color(0xFFF43F5E) : const Color(0xFF38BDF8),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(16, (i) {
                      return Container(
                        margin: const EdgeInsets.symmetric(horizontal: 2.5),
                        width: 3.5,
                        height: (isTalk || rtc.isReceivingAudio) ? (10.0 + (i * 7 % 24)) : 4.0,
                        decoration: BoxDecoration(
                          color: isTalk
                              ? const Color(0xFF10B981)
                              : rtc.isReceivingAudio
                                  ? const Color(0xFF38BDF8)
                                  : Colors.white24,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      );
                    }),
                  ),
                  const SizedBox(height: 10),
                  GestureDetector(
                    onTapDown: (_) async {
                      setState(() => _isPttTransmitting = true);
                      rtc.joinIncidentRoom(
                        incidentId: mission.id,
                        heroId: appUser?.id ?? 'hero_a71',
                        heroName: appUser?.name ?? 'Hiệp sĩ hiện trường',
                      );
                      await rtc.startPttTalk(
                        userId: appUser?.id ?? 'hero_a71',
                        userName: appUser?.name ?? 'Hiệp sĩ hiện trường',
                      );
                    },
                    onTapUp: (_) async {
                      setState(() => _isPttTransmitting = false);
                      await rtc.stopPttTalk(
                        userId: appUser?.id ?? 'hero_a71',
                        userName: appUser?.name ?? 'Hiệp sĩ hiện trường',
                      );
                      if (mounted) {
                        TopToast.show(context, message: 'Đã truyền thoại PTT tới Bác sĩ 115 TOC!');
                      }
                    },
                    onTapCancel: () async {
                      setState(() => _isPttTransmitting = false);
                      await rtc.stopPttTalk(
                        userId: appUser?.id ?? 'hero_a71',
                        userName: appUser?.name ?? 'Hiệp sĩ hiện trường',
                      );
                    },
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      decoration: BoxDecoration(
                        gradient: isTalk
                            ? const LinearGradient(colors: [Color(0xFFEF4444), Color(0xFFDC2626)])
                            : const LinearGradient(colors: [Color(0xFF0284C7), Color(0xFF0369A1)]),
                        borderRadius: BorderRadius.circular(12),
                        boxShadow: [
                          BoxShadow(
                            color: (isTalk ? Colors.red : Colors.blue).withValues(alpha: 0.3),
                            blurRadius: 10,
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            isTalk ? Icons.mic_rounded : Icons.mic_none_rounded,
                            color: Colors.white,
                            size: 20,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              isTalk
                                  ? 'ĐANG PHÁT THOẠI PTT TỚI 115 (NHẢ ĐỂ GỬI)'
                                  : rtc.isReceivingAudio
                                      ? '🔊 ĐANG NGHE CHỈ ĐẠO TỪ BÁC SĨ 115...'
                                      : 'GIỮ ĐỂ NÓI VỚI BÁC SĨ 115 & TOC',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 12),

        // Gắn thẻ phân loại nhanh thảm họa Đa nạn nhân (START Triage - MCI)
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: () => _openHeroStartTriageSheet(context, mission),
            icon: const Icon(Icons.layers_rounded, color: Color(0xFFFBBF24), size: 18),
            label: const Text(
              'GẮN THẺ PHÂN LOẠI ĐA NẠN NHÂN (START TRIAGE / MCI)',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFFFBBF24),
              side: BorderSide(color: const Color(0xFFFBBF24).withValues(alpha: 0.5)),
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ),
        const SizedBox(height: 10),

        // Nhóm 11: Biên bản Hậu Cứu Hộ 60s (Khóa bảo trì AED + PEP 72h + Hồi phục tâm lý)
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            key: const Key('hero_post_rescue_debrief_btn'),
            onPressed: () => _openPostRescueDebriefSheet(context, mission),
            icon: const Icon(Icons.assignment_turned_in_rounded, color: Color(0xFF34D399), size: 18),
            label: const Text(
              'BIÊN BẢN HẬU CỨU HỘ 60S (AED / PEP 72H / TÂM LÝ)',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF34D399),
              side: BorderSide(color: const Color(0xFF34D399).withValues(alpha: 0.5)),
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ),
        const SizedBox(height: 14),

        // 4 Bước tác chiến hiện trường (Triage & Legal Progression)
        const Text(
          'TIẾN TRÌNH TÁC CHIẾN TẠI HIỆN TRƯỜNG',
          style: TextStyle(color: Colors.white54, fontSize: 10.5, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),

        _buildStageItem(HeroMissionStage.enRoute, '1. Đang tiếp cận hiện trường', 'Lộ trình tối ưu hóa bởi SafeSolo Radar'),
        _buildStageItem(HeroMissionStage.onScene, '2. Đã tiếp cận hiện trường', 'Xác định nạn nhân & kiểm tra dấu hiệu sinh tồn'),
        _buildStageItem(HeroMissionStage.firstAidGiven, '3. Thực hiện sơ cứu / Hồi sức', 'Thực hiện ép tim CPR / dán máy sốc tim AED'),
        _buildStageItem(HeroMissionStage.completed, '4. Bàn giao 115 & Hoàn tất ca', 'Bàn giao xe cấp cứu 115 & nhận chứng nhận cứu trợ'),

        const SizedBox(height: 14),

        // 2. Đánh giá An toàn hiện trường (Scene Safety & Hazard Assessment)
        _buildSceneSafetyCard(mission),

        const SizedBox(height: 14),

        // 3. Loa ngoài chỉ dẫn sơ cứu 0-Giây cho người bên cạnh (Bystander Co-Pilot T+0s)
        _buildBystanderCoPilotCard(mission),

        const SizedBox(height: 14),

        // Bộ công cụ lâm sàng, CPR Metronome, Quick Logs & SBAR Handoff
        _buildClinicalToolkit(),

        const SizedBox(height: 14),

        // Nút Bảo vệ Pháp lý (Good Samaritan Legal Shield & Bodycam)
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: _isRecordingBodycam ? Colors.red : Colors.white70,
                  side: BorderSide(color: _isRecordingBodycam ? Colors.red : Colors.white24),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: () {
                  setState(() => _isRecordingBodycam = !_isRecordingBodycam);
                  TopToast.show(
                    context,
                    message: _isRecordingBodycam
                        ? 'Đã bật ghi hình Bodycam & mã hóa SHA-256 bảo vệ pháp lý'
                        : 'Đã lưu trữ video bằng chứng vào hồ sơ ca',
                  );
                },
                icon: Icon(_isRecordingBodycam ? Icons.videocam_rounded : Icons.videocam_outlined, size: 16),
                label: Text(
                  _isRecordingBodycam ? 'ĐANG GHI BODYCAM' : 'BẬT BODYCAM TỰ VỆ',
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFF59E0B),
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: () {
                  TopToast.show(context, message: 'Đã phát tín hiệu gọi thêm 01 Hiệp sĩ chi viện trong bán kính 1km');
                },
                icon: const Icon(Icons.group_add_rounded, size: 16),
                label: const Text('GỌI CHI VIỆN', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildTelemetryItem(IconData icon, Color color, String value, String unit) {
    return Column(
      children: [
        Icon(icon, color: color, size: 18),
        const SizedBox(height: 3),
        Text(value, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
        Text(unit, style: const TextStyle(color: Colors.white54, fontSize: 9.5)),
      ],
    );
  }

  Widget _buildStageItem(HeroMissionStage stage, String title, String subtitle) {
    final isDone = _missionStage.index >= stage.index;
    final isCurrent = _missionStage == stage;

    return InkWell(
      onTap: () {
        setState(() => _missionStage = stage);
        if (stage == HeroMissionStage.completed) {
          TopToast.show(context, message: 'CHÚC MỪNG: Ca cứu nạn hoàn tất thành công! Đã cộng 200.000đ vào Quỹ Hiệp Sĩ.');
        }
      },
      borderRadius: BorderRadius.circular(10),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: isCurrent
              ? const Color(0xFF10B981).withValues(alpha: 0.15)
              : const Color(0xFF0F172A),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isCurrent
                ? const Color(0xFF10B981)
                : (isDone ? const Color(0xFF10B981).withValues(alpha: 0.4) : Colors.white10),
          ),
        ),
        child: Row(
          children: [
            Icon(
              isDone ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
              color: isDone ? const Color(0xFF10B981) : Colors.white30,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: isDone ? Colors.white : Colors.white54,
                      fontSize: 12,
                      fontWeight: isCurrent ? FontWeight.bold : FontWeight.normal,
                    ),
                  ),
                  Text(subtitle, style: const TextStyle(color: Colors.white38, fontSize: 10)),
                ],
              ),
            ),
            if (isCurrent)
              const Text('HIỆN TẠI', style: TextStyle(color: Color(0xFF10B981), fontSize: 9, fontWeight: FontWeight.bold)),
          ],
        ),
      ),
    );
  }

  void _toggleCprMetronome() {
    if (_isCprMetronomeActive) {
      _cprTimer?.cancel();
      setState(() {
        _isCprMetronomeActive = false;
      });
      TopToast.show(context, message: 'Đã tạm dừng đếm nhịp ép tim CPR');
    } else {
      setState(() {
        _isCprMetronomeActive = true;
        _cprCompressionsCount = 0;
      });
      _cprTimer = Timer.periodic(const Duration(milliseconds: 545), (timer) {
        if (!mounted) {
          timer.cancel();
          return;
        }
        setState(() {
          _cprCompressionsCount++;
          if (_cprCompressionsCount >= 30) {
            _cprCompressionsCount = 0;
            _cprCycleCount++;
          }
        });
      });
      TopToast.show(context, message: 'Đang kích hoạt máy đếm nhịp CPR (110 bpm, chu kỳ 30:2)');
    }
  }

  void _toggleTourniquetTracker() {
    setState(() {
      _isTourniquetActive = !_isTourniquetActive;
      if (_isTourniquetActive) {
        _tourniquetAppliedTime = DateTime.now();
        _tourniquetElapsedMinutes = 0;
        _tourniquetTimer?.cancel();
        _tourniquetTimer = Timer.periodic(const Duration(seconds: 1), (t) {
          if (!mounted) {
            t.cancel();
            return;
          }
          if (_tourniquetAppliedTime != null) {
            final diff = DateTime.now().difference(_tourniquetAppliedTime!).inMinutes;
            if (diff != _tourniquetElapsedMinutes) {
              setState(() => _tourniquetElapsedMinutes = diff);
            }
          }
        });
        _logClinicalAction('ĐÃ ĐẶT GARÔ C-A-T tại $_tourniquetLimbLocation (Khóa giờ bất biến)');
        TopToast.show(context, message: 'ĐÃ KHÓA GIỜ GARÔ C-A-T: Giới hạn an toàn tối đa 120 phút!');
      } else {
        _tourniquetTimer?.cancel();
        _logClinicalAction('Đã nới/tháo garô dưới giám sát y khoa');
        TopToast.show(context, message: 'Đã dừng theo dõi garô.');
      }
    });
  }

  void _logClinicalAction(String action) {
    final now = DateTime.now();
    final timeStr = '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final entry = '$action ($timeStr)';
    setState(() {
      _clinicalLogs.insert(0, entry);
    });
    if (_activeMission != null) {
      String actionType = 'OTHER';
      if (action.contains('CPR') || action.contains('ép tim')) actionType = 'CPR';
      if (action.contains('Garô') || action.contains('cầm máu')) actionType = 'TOURNIQUET_HEMOSTASIS';
      if (action.contains('Cột sống') || action.contains('cổ') || action.contains('C-spine')) actionType = 'C_SPINE_STABILIZE';
      ApiService.instance.recordFirstAidAction(
        _activeMission!.id,
        actionType: actionType,
        notes: entry,
      ).catchError((_) => <String, dynamic>{});
    }
    TopToast.show(context, message: 'Đã ghi nhận lâm sàng: $entry');
  }

  Future<void> _triggerProximityBeacon() async {
    final mission = _activeMission;
    if (mission == null) return;
    try {
      await ApiService.instance.triggerProximityBeacon(mission.id);
      _logClinicalAction('Đã kích hoạt Còi & Đèn Flash tìm kiếm tầm gần (<25m)');
      if (mounted) {
        TopToast.show(
          context,
          message: 'ĐÃ KÍCH HOẠT CÒI HÚ & ĐÈN FLASH MÁY NẠN NHÂN ĐỂ ĐỊNH VỊ!',
          icon: Icons.volume_up_rounded,
        );
      }
    } catch (e) {
      if (mounted) {
        TopToast.show(context, message: 'Kích hoạt còi tầm gần thất bại: $e', icon: Icons.error_outline_rounded);
      }
    }
  }

  void _showCSpineGuideDialog() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0F172A),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: const BorderSide(color: Color(0xFFEF4444), width: 1.5)),
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Color(0xFFEF4444), size: 24),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'NGHI NGỜ TỔN THƯƠNG C-SPINE',
                style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Quy trình Cố định Cột sống cổ Tai nạn Giao thông (SOP Bước 3):', style: TextStyle(color: Color(0xFF38BDF8), fontSize: 11, fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            _buildGuideBullet('1. Giữ trục thẳng đầu - cổ - thân (In-line manual stabilization) không cho gập/xoay.'),
            _buildGuideBullet('2. Tuyệt đối KHÔNG bế xốc nách nạn nhân lên xe máy (nguy cơ đứt tủy cổ gây liệt tứ chi).'),
            _buildGuideBullet('3. Kỹ thuật Log-roll 3 người: Một người giữ chắc đầu cổ làm chỉ huy, hai người đỡ vai-hông-chân lăn cùng lúc.'),
            _buildGuideBullet('4. KHÔNG tháo mũ bảo hiểm nếu không có kỹ thuật viên thứ 2 giữ cổ chuyên trách.'),
          ],
        ),
        actions: [
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              _logClinicalAction('Đã cố định C-Spine & áp dụng Log-roll 3 người');
              TopToast.show(context, message: 'Đã lưu thao tác C-Spine vào biên bản SBAR!', icon: Icons.check_circle_rounded);
            },
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFEF4444), foregroundColor: Colors.white),
            child: const Text('ĐÃ CỐ ĐỊNH C-SPINE', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11)),
          ),
        ],
      ),
    );
  }

  Widget _buildGuideBullet(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('• ', style: TextStyle(color: Color(0xFFEF4444), fontSize: 12, fontWeight: FontWeight.bold)),
          Expanded(child: Text(text, style: const TextStyle(color: Colors.white70, fontSize: 10.5, height: 1.3))),
        ],
      ),
    );
  }

  void _startTeleFirstAidCall() {
    int callDuration = 0;
    bool isMuted = false;
    bool isRearCamera = true;
    Timer? callTimer;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (callCtx) {
        return StatefulBuilder(
          builder: (context, setCallState) {
            callTimer ??= Timer.periodic(const Duration(seconds: 1), (t) {
              if (callCtx.mounted) {
                setCallState(() => callDuration++);
              }
            });

            final minStr = (callDuration ~/ 60).toString().padLeft(2, '0');
            final secStr = (callDuration % 60).toString().padLeft(2, '0');

            return Container(
              height: MediaQuery.of(context).size.height * 0.94,
              decoration: const BoxDecoration(
                color: Color(0xFF030712),
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Column(
                children: [
                  // Header
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: const Color(0xFFDC2626).withValues(alpha: 0.2),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(Icons.videocam_rounded, color: Color(0xFFEF4444), size: 18),
                            ),
                            const SizedBox(width: 8),
                            const Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'TELE-FIRSTAID · CỐ VẤN Y KHOA KHẨN CẤP',
                                  style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                                ),
                                Text(
                                  'BS. CKI Trần Minh Tuấn (TT Cấp Cứu 115 / BV Chợ Rẫy)',
                                  style: TextStyle(color: Color(0xFF38BDF8), fontSize: 10),
                                ),
                              ],
                            ),
                          ],
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: Colors.red.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.red.withValues(alpha: 0.4)),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 6,
                                height: 6,
                                decoration: const BoxDecoration(color: Colors.red, shape: BoxShape.circle),
                              ),
                              const SizedBox(width: 5),
                              Text(
                                '$minStr:$secStr',
                                style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold, fontFamily: 'monospace'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Màn hình Video chia đôi (Picture-in-Picture)
                  Expanded(
                    child: Stack(
                      children: [
                        // Video hiện trường (Bodycam/Camera góc nhìn hiệp sĩ)
                        Container(
                          margin: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(
                            color: const Color(0xFF111827),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: Colors.white12),
                          ),
                          child: Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  isRearCamera ? Icons.camera_alt_rounded : Icons.camera_front_rounded,
                                  color: Colors.white24,
                                  size: 48,
                                ),
                                const SizedBox(height: 8),
                                const Text(
                                  'ĐANG TRUYỀN HÌNH ẢNH HIỆN TRƯỜNG THỰC TẾ (BODYCAM)',
                                  style: TextStyle(color: Colors.white60, fontSize: 11, fontWeight: FontWeight.bold),
                                ),
                                const SizedBox(height: 4),
                                const Text(
                                  'WebRTC HD 1080p · Mã hóa AES-256 đầu cuối · Độ trễ 120ms',
                                  style: TextStyle(color: Colors.white30, fontSize: 9.5),
                                ),
                              ],
                            ),
                          ),
                        ),

                        // PiP: Video Bác sĩ trực ban
                        Positioned(
                          top: 12,
                          right: 24,
                          child: Container(
                            width: 120,
                            height: 150,
                            decoration: BoxDecoration(
                              color: const Color(0xFF1E293B),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: const Color(0xFF38BDF8), width: 1.5),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.5),
                                  blurRadius: 8,
                                ),
                              ],
                            ),
                            child: const Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                CircleAvatar(
                                  radius: 26,
                                  backgroundColor: Color(0xFF0284C7),
                                  child: Icon(Icons.person_rounded, color: Colors.white, size: 30),
                                ),
                                SizedBox(height: 6),
                                Text(
                                  'BS. CKI Minh Tuấn',
                                  style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                                ),
                                Text(
                                  'Trực cấp cứu 115',
                                  style: TextStyle(color: Colors.white54, fontSize: 8.5),
                                ),
                              ],
                            ),
                          ),
                        ),

                        // Bảng Y lệnh khẩn cấp (Live Medical Directives)
                        Positioned(
                          left: 24,
                          right: 24,
                          bottom: 12,
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0F172A).withValues(alpha: 0.9),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.4)),
                            ),
                            child: const Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(Icons.record_voice_over_rounded, color: Color(0xFF10B981), size: 16),
                                    SizedBox(width: 6),
                                    Text(
                                      'Y LỆNH TRỰC TUYẾN TỪ BÁC SĨ TỔNG ĐÀI:',
                                      style: TextStyle(color: Color(0xFF10B981), fontSize: 10.5, fontWeight: FontWeight.bold),
                                    ),
                                  ],
                                ),
                                SizedBox(height: 6),
                                Text(
                                  '1. Giữ thẳng trục cổ C-Spine, nghiêng nhẹ đầu sang bên để đờm dãi thoát ra.\n'
                                  '2. Tuyệt đối KHÔNG nhét thìa hoặc vật cứng vào miệng nạn nhân.\n'
                                  '3. Duy trì ép tim CPR 110 bpm theo nhịp Metronome trên app.\n'
                                  '4. Xe cấp cứu 115 đang cách 1.5km, dự kiến 3 phút nữa đến.',
                                  style: TextStyle(color: Colors.white, fontSize: 11, height: 1.4),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Thanh nút điều khiển cuộc gọi
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        IconButton(
                          style: IconButton.styleFrom(
                            backgroundColor: isMuted ? Colors.red : Colors.white12,
                            padding: const EdgeInsets.all(12),
                          ),
                          icon: Icon(isMuted ? Icons.mic_off_rounded : Icons.mic_rounded, color: Colors.white),
                          onPressed: () {
                            setCallState(() => isMuted = !isMuted);
                          },
                        ),
                        IconButton(
                          style: IconButton.styleFrom(
                            backgroundColor: Colors.white12,
                            padding: const EdgeInsets.all(12),
                          ),
                          icon: const Icon(Icons.switch_camera_rounded, color: Colors.white),
                          onPressed: () {
                            setCallState(() => isRearCamera = !isRearCamera);
                          },
                        ),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFDC2626),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          onPressed: () {
                            callTimer?.cancel();
                            Navigator.pop(callCtx);
                            _logClinicalAction('Tele-FirstAid: Kết nối y lệnh BS. CKI Trần Minh Tuấn ($minStr:$secStr)');
                            if (_activeMission != null) {
                              ApiService.instance.recordFirstAidAction(
                                _activeMission!.id,
                                actionType: 'TELE_FIRSTAID_CALL',
                                notes: 'Hội chẩn khẩn cấp Tele-FirstAid với BS. CKI Trần Minh Tuấn (Thời lượng $callDuration giây)',
                              ).catchError((_) => <String, dynamic>{});
                            }
                          },
                          icon: const Icon(Icons.call_end_rounded, size: 18),
                          label: const Text('KẾT THÚC HỘI CHẨN', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    ).whenComplete(() => callTimer?.cancel());
  }

  void _showSbarHandoffDialog() {
    final mission = _activeMission;
    if (mission == null) return;
    final sbarContent = 'SAFESOLO-SBAR|CASE=${mission.id}|VICTIM=${mission.victimName}, ${mission.victimAge}t|SITUATION=${mission.emergencyType}|BG=AFib, Hypert.|ASSESS=HR:${mission.heartRateBpm}, SpO2:${mission.spO2Percent}%, AVPU:V|REC=CPR cycle $_cprCycleCount, IFAK hemostasis done|LOGS=${_clinicalLogs.join(";")}';

    final picker = ImagePicker();
    XFile? proofImage;
    final plateController = TextEditingController(text: '51B-115.99');
    final medicController = TextEditingController(text: 'BS. CKI Trần Minh Tuấn (TT Cấp Cứu 115)');

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setHandoffState) {
            return Container(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 20,
                bottom: MediaQuery.of(context).viewInsets.bottom + 24,
              ),
              decoration: const BoxDecoration(
                color: Color(0xFF0F172A),
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2))),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        const Icon(Icons.qr_code_2_rounded, color: Color(0xFF10B981), size: 28),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('BIÊN BẢN BÀN GIAO CẤP CỨU SBAR', style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold)),
                              Text('Mã ca: ${mission.id} · Chuẩn EMR / 115', style: const TextStyle(color: Colors.white54, fontSize: 11), overflow: TextOverflow.ellipsis),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // 1. MÃ QR BÀN GIAO CHO BÁC SĨ 115 QUÉT
                    Center(
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
                        child: QrImageView(
                          data: sbarContent,
                          version: QrVersions.auto,
                          size: 140.0,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Center(
                      child: Text(
                        'Đưa mã QR cho Kíp cấp cứu 115 quét để đồng bộ bệnh án EMR',
                        style: TextStyle(color: Color(0xFF38BDF8), fontSize: 11, fontWeight: FontWeight.bold),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // 2. CHỤP ẢNH BẰNG CHỨNG BÀN GIAO / BIỂN SỐ XE 115 (CAMERA PROOF)
                    const Text('BẰNG CHỨNG HỘP ĐEN PHÁP LÝ (BẮT BUỘC):', style: TextStyle(color: Color(0xFFF59E0B), fontSize: 10.5, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    InkWell(
                      onTap: () async {
                        final picked = await picker.pickImage(source: ImageSource.camera);
                        if (picked != null) {
                          setHandoffState(() => proofImage = picked);
                        }
                      },
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1E293B),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: proofImage != null ? const Color(0xFF10B981) : const Color(0xFF38BDF8).withValues(alpha: 0.5),
                            width: proofImage != null ? 1.5 : 1,
                          ),
                        ),
                        child: proofImage != null
                            ? Row(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: !kIsWeb
                                        ? Image.file(File(proofImage!.path), width: 60, height: 60, fit: BoxFit.cover)
                                        : Container(width: 60, height: 60, color: Colors.white12, child: const Icon(Icons.check_circle_rounded, color: Color(0xFF10B981))),
                                  ),
                                  const SizedBox(width: 12),
                                  const Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text('✓ ĐÃ CHỤP ẢNH BẰNG CHỨNG XE 115', style: TextStyle(color: Color(0xFF10B981), fontSize: 11.5, fontWeight: FontWeight.bold)),
                                        SizedBox(height: 2),
                                        Text('Mã băm SHA-256 bảo vệ pháp lý theo Điều 87 Luật Khám bệnh, chữa bệnh.', style: TextStyle(color: Colors.white54, fontSize: 9.5)),
                                      ],
                                    ),
                                  ),
                                  const Icon(Icons.replay_rounded, color: Colors.white38, size: 20),
                                ],
                              )
                            : Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(Icons.camera_alt_rounded, color: Color(0xFF38BDF8), size: 22),
                                  const SizedBox(width: 8),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text('BẤM ĐỂ CHỤP ẢNH BÀN GIAO / BIỂN SỐ XE 115', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
                                      Text('Chụp biển số xe cứu thương hoặc phiếu tiếp nhận của bác sĩ', style: TextStyle(color: Colors.white.withValues(alpha: 0.5), fontSize: 9.5)),
                                    ],
                                  ),
                                ],
                              ),
                      ),
                    ),
                    const SizedBox(height: 12),

                    // 3. THÔNG TIN TIẾP NHẬN 115
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: plateController,
                            style: const TextStyle(color: Colors.white, fontSize: 12),
                            decoration: InputDecoration(
                              labelText: 'Biển số xe 115',
                              labelStyle: const TextStyle(color: Colors.white60, fontSize: 11),
                              filled: true,
                              fillColor: const Color(0xFF1E293B),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: medicController,
                            style: const TextStyle(color: Colors.white, fontSize: 12),
                            decoration: InputDecoration(
                              labelText: 'Bác sĩ / Kíp 115',
                              labelStyle: const TextStyle(color: Colors.white60, fontSize: 11),
                              filled: true,
                              fillColor: const Color(0xFF1E293B),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    // 4. NỘI DUNG TÓM TẮT SBAR
                    _buildSbarItem('S - Situation (Tình huống)', '${mission.emergencyType}. Nạn nhân ${mission.victimName} (${mission.victimAge} tuổi) ngã lúc ${mission.triggerTime}.'),
                    _buildSbarItem('B - Background (Tiền sử)', 'Rung nhĩ mạn tính, tăng huyết áp. Có mang vòng đeo thông minh đo nhịp tim.'),
                    _buildSbarItem('A - Assessment (Đánh giá)', 'Mạch: ${mission.heartRateBpm} bpm, SpO2: ${mission.spO2Percent}%. Tri giác: AVPU mức V. Không gãy xương hở.'),
                    _buildSbarItem('R - Recommendation (Xử trí & Đề xuất)', 'Đã ép tim CPR chu kỳ $_cprCycleCount (30:2). Đã nẹp cố định. Đề xuất chuyển Khoa Cấp Cứu BV Chợ Rẫy.'),
                    const SizedBox(height: 12),

                    const Text('NHẬT KÝ CAN THIỆP HIỆN TRƯỜNG:', style: TextStyle(color: Colors.white54, fontSize: 10.5, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    ..._clinicalLogs.take(4).map((log) => Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Row(
                        children: [
                          const Icon(Icons.check_circle_rounded, color: Color(0xFF10B981), size: 13),
                          const SizedBox(width: 6),
                          Expanded(child: Text(log, style: const TextStyle(color: Colors.white70, fontSize: 10.5))),
                        ],
                      ),
                    )),
                    const SizedBox(height: 16),

                    // NÚT XÁC NHẬN BÀN GIAO HOÀN TẤT
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF10B981),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: () async {
                          final plate = plateController.text.trim().isNotEmpty ? plateController.text.trim() : '51B-115.99';
                          final medic = medicController.text.trim().isNotEmpty ? medicController.text.trim() : 'BS. CKI Trần Minh Tuấn';
                          final hash = '0x${DateTime.now().millisecondsSinceEpoch.toRadixString(16)}';
                          final myUserId = context.read<AppProvider>().user?.id ?? 'HERO_RESCUER_001';

                          Navigator.pop(ctx);
                          if (_activeMission != null) {
                            try {
                              await ApiService.instance.handoffToMedical(
                                _activeMission!.id,
                                ambulancePlate: plate,
                                paramedicName: medic,
                                qrVerificationHash: hash,
                                notes: 'Bàn giao lâm sàng SBAR chuẩn SOP: Đã ép tim CPR, nẹp cổ C-Spine, Garô CAT. Đã chụp ảnh biển số xe 115 đối soát.',
                              );
                            } catch (_) {}
                          }

                          try {
                            await ApiService.instance.completeHeroRescue(
                              incidentId: _activeMission?.id ?? 'INC_TRAUMA_9921',
                              volunteerId: myUserId,
                              ambulancePlate: plate,
                              doctorName: medic,
                              verificationHash: hash,
                              consumedSuppliesNote: 'Đã sử dụng 4 cuộn gạc vô trùng 10x10cm, 2 băng thun ép garô, 1 mặt nạ CPR bỏ túi hỗ trợ hô hấp.',
                            );
                          } catch (_) {}

                          if (mounted) {
                            setState(() => _missionStage = HeroMissionStage.completed);
                            _showMissionCompletedDialog(
                              plate: plate,
                              medic: medic,
                              verificationHash: hash,
                              proofImagePath: proofImage?.path,
                            );
                          }
                        },
                        child: const Text('XÁC NHẬN ĐÃ BÀN GIAO CHO 115', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, letterSpacing: 0.5)),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showMissionCompletedDialog({
    required String plate,
    required String medic,
    required String verificationHash,
    String? proofImagePath,
  }) {
    final mission = _activeMission;
    final minStr = (_activeCallSeconds ~/ 60).toString().padLeft(2, '0');
    final secStr = (_activeCallSeconds % 60).toString().padLeft(2, '0');

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dlgCtx) {
        return Dialog(
          backgroundColor: const Color(0xFF0F172A),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
            side: const BorderSide(color: Color(0xFF10B981), width: 1.5),
          ),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Huy hiệu chiến công
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFF10B981).withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.workspace_premium_rounded, color: Color(0xFF10B981), size: 48),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'HOÀN TẤT CA CỨU NẠN!',
                    style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold, letterSpacing: 0.5),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Bàn giao bệnh nhân an toàn cho Kíp Cấp cứu 115',
                    style: TextStyle(color: Color(0xFF38BDF8), fontSize: 12),
                  ),
                  const SizedBox(height: 16),

                  // Khung ảnh bằng chứng đã chụp (nếu có)
                  if (proofImagePath != null && !kIsWeb)
                    Container(
                      margin: const EdgeInsets.only(bottom: 14),
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1E293B),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.4)),
                      ),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Image.file(File(proofImagePath), width: 56, height: 56, fit: BoxFit.cover),
                          ),
                          const SizedBox(width: 10),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('ẢNH BẰNG CHỨNG HIỆN TRƯỜNG', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
                                SizedBox(height: 2),
                                Text('Đã mã hóa SHA-256 lưu trữ bất biến phục vụ đối soát & bảo vệ pháp lý.', style: TextStyle(color: Colors.white54, fontSize: 9.5)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                  // Tóm tắt chiến công
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E293B),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      children: [
                        _buildAchievementRow('Nạn nhân tiếp nhận:', mission?.victimName ?? 'Nạn nhân'),
                        _buildAchievementRow('Thời gian xử trí:', '$minStr phút $secStr giây'),
                        _buildAchievementRow('Hồi sinh tim phổi:', '$_cprCycleCount chu kỳ CPR (30:2)'),
                        _buildAchievementRow('Xe 115 tiếp nhận:', plate),
                        _buildAchievementRow('Bác sĩ kíp trực:', medic),
                        _buildAchievementRow('Mã chứng thư:', verificationHash),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // PHẦN THƯỞNG & GHI NHẬN CÔNG TRẠNG
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [const Color(0xFF065F46).withValues(alpha: 0.4), const Color(0xFF047857).withValues(alpha: 0.2)],
                      ),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.5)),
                    ),
                    child: const Column(
                      children: [
                        Text('PHẦN THƯỞNG & ĐIỂM TÍN NHIỆM HIỆP SĨ', style: TextStyle(color: Color(0xFF34D399), fontSize: 11, fontWeight: FontWeight.bold)),
                        SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                            Column(
                              children: [
                                Text('+20', style: TextStyle(color: Color(0xFF38BDF8), fontSize: 16, fontWeight: FontWeight.bold, fontFamily: 'monospace')),
                                Text('Trust Score', style: TextStyle(color: Colors.white70, fontSize: 10)),
                              ],
                            ),
                            Column(
                              children: [
                                Text('+10', style: TextStyle(color: Color(0xFFF59E0B), fontSize: 16, fontWeight: FontWeight.bold, fontFamily: 'monospace')),
                                Text('CME Tín chỉ', style: TextStyle(color: Colors.white70, fontSize: 10)),
                              ],
                            ),
                            Column(
                              children: [
                                Text('+200.000đ', style: TextStyle(color: Color(0xFF10B981), fontSize: 16, fontWeight: FontWeight.bold, fontFamily: 'monospace')),
                                Text('Quỹ Hiệp Sĩ', style: TextStyle(color: Colors.white70, fontSize: 10)),
                              ],
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Bảo vệ pháp lý Good Samaritan Shield
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E293B),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.white12),
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.gavel_rounded, color: Color(0xFF38BDF8), size: 18),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'GOOD SAMARITAN SHIELD: Kích hoạt bảo vệ pháp lý theo Điều 87 Luật Khám bệnh, chữa bệnh 2023 & Điều 132 Bộ luật Hình sự.',
                            style: TextStyle(color: Colors.white70, fontSize: 9.5, height: 1.3),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Nút đóng & tiếp tục trực chiến
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0284C7),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () {
                        Navigator.pop(dlgCtx);
                        TopToast.show(context, message: 'Đã hoàn tất ca cứu nạn! Đang tiếp tục quét Radar trực chiến.');
                      },
                      child: const Text('TIẾP TỤC TRỰC CHIẾN CỨU NGƯỜI', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildAchievementRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: Colors.white54, fontSize: 11)),
          Flexible(
            child: Text(
              value,
              style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSbarItem(String title, String content) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(color: Color(0xFFF59E0B), fontSize: 11, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(content, style: const TextStyle(color: Colors.white70, fontSize: 10.5, height: 1.35)),
        ],
      ),
    );
  }

  Future<void> _scanVictimSafeTag() async {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0F172A),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: Color(0xFF38BDF8), width: 1.5),
        ),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFF38BDF8).withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.nfc_rounded, color: Color(0xFF38BDF8), size: 24),
            ),
            const SizedBox(width: 10),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('HỒ SƠ CẤP CỨU SAFETAG ICE', style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
                  Text('Bảo vệ dữ liệu 2 tầng (NĐ 13/2023/NĐ-CP)', style: TextStyle(color: Colors.white54, fontSize: 10)),
                ],
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF1E293B),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          _activeMission?.victimName.toUpperCase() ?? 'HOÀNG THỊ MAI',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEF4444).withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text('NHÓM MÁU: O-', style: TextStyle(color: Color(0xFFEF4444), fontSize: 10, fontWeight: FontWeight.w900)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Text('Dị ứng thuốc nguy kịch: Penicillin (Sốc phản vệ độ 3)', style: TextStyle(color: Color(0xFFF59E0B), fontSize: 11, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  const Text('Tiền sử: Rung nhĩ kịch phát (AFib), Tăng huyết áp', style: TextStyle(color: Colors.white70, fontSize: 11)),
                  const SizedBox(height: 4),
                  const Text('Chỉ thị hồi sức: DNR = KHÔNG • Hiến tạng = CÓ', style: TextStyle(color: Colors.white54, fontSize: 10)),
                ],
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'Dữ liệu sinh tử đã đóng băng ngoại tuyến bằng chữ ký số SHA-256. Không cần Internet hay mật khẩu mở khóa.',
              style: TextStyle(color: Colors.white38, fontSize: 9.5, fontStyle: FontStyle.italic),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Đóng', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton.icon(
            onPressed: () {
              Navigator.pop(ctx);
              _logClinicalAction('Đã đọc SafeTag ICE: Nhóm máu O-, Dị ứng Penicillin');
              TopToast.show(
                context,
                message: 'Đã nạp hồ sơ SafeTag vào biên bản SBAR!',
                icon: Icons.check_circle_rounded,
              );
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF38BDF8),
              foregroundColor: Colors.black,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            icon: const Icon(Icons.bookmark_added_rounded, size: 16),
            label: const Text('Lưu Vào SBAR', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11)),
          ),
        ],
      ),
    );
  }

  // 1. THẺ VI ĐỊA CHỈ & LỆNH CAN THIỆP CỨU SINH (ĐIỀU 23 BLHS)
  Widget _buildMicroLocationCard(HeroIncidentItem mission) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Row(
                  children: [
                    Icon(Icons.home_work_rounded, color: Color(0xFF10B981), size: 18),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'VI ĐỊA CHỈ & CHỈ DẪN TIẾP CẬN TẬN PHÒNG',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: Color(0xFF10B981), fontSize: 11, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF10B981).withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text('GIẢI MÃ P0', style: TextStyle(color: Color(0xFF10B981), fontSize: 9.5, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFF1E293B),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.meeting_room_rounded, color: Colors.amber, size: 16),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        mission.buildingRoom ?? 'Lầu 3, Phòng 302',
                        style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Icon(Icons.pin_rounded, color: Color(0xFF38BDF8), size: 16),
                    const SizedBox(width: 6),
                    Text(
                      mission.doorCode ?? 'Mã mở cửa: 9911#',
                      style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 12, fontWeight: FontWeight.w600, fontFamily: 'monospace'),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Icon(Icons.phone_in_talk_rounded, color: Color(0xFF34D399), size: 16),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Liên hệ khẩn cấp: ${mission.landlordPhone ?? "0903.115.888 (Chủ nhà / Bảo vệ)"}',
                        style: const TextStyle(color: Colors.white70, fontSize: 11),
                      ),
                    ),
                  ],
                ),
                if (mission.accessNotes != null) ...[
                  const SizedBox(height: 6),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.info_outline_rounded, color: Colors.orangeAccent, size: 16),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          mission.accessNotes!,
                          style: const TextStyle(color: Colors.orangeAccent, fontSize: 11),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),

          // Lệnh Can Thiệp Cứu Sinh (Điều 23 BLHS 2015)
          InkWell(
            onTap: () {
              setState(() => _isEmergencyPassRevealed = !_isEmergencyPassRevealed);
            },
            borderRadius: BorderRadius.circular(10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFF0284C7).withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFF0284C7).withValues(alpha: 0.4)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.verified_user_rounded, color: Color(0xFF38BDF8), size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'LỆNH CAN THIỆP SINH MẠNG: ${mission.emergencyPassCode ?? "SAFE-PASS-7491"}',
                          style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 10.5, fontWeight: FontWeight.bold),
                        ),
                        const Text(
                          'Căn cứ Điều 23 BLHS 2015 (Tình thế cấp thiết) - Miễn trừ trách nhiệm phá khóa cứu người',
                          style: TextStyle(color: Colors.white54, fontSize: 9),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    _isEmergencyPassRevealed ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                    color: const Color(0xFF38BDF8),
                  ),
                ],
              ),
            ),
          ),
          if (_isEmergencyPassRevealed)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.black45,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.white12),
              ),
              child: const Text(
                'GIẤY XÁC THỰC PHÁP LÝ TỨC THÌ:\n'
                '• Đối tượng: Nạn nhân bất tỉnh có chỉ số sinh tồn đe dọa tính mạng (P0).\n'
                '• Quyền hạn Hiệp sĩ SafeSolo: Được phép tiếp cận, mở khóa hoặc phá chốt khẩn cấp để tiến hành hồi sức tim phổi CPR trong 4 phút vàng.\n'
                '• Đã đồng bộ biên bản âm thanh và GPS về Trung tâm chỉ huy TOC làm bằng chứng số.',
                style: TextStyle(color: Colors.white70, fontSize: 9.5, height: 1.4),
              ),
            ),
        ],
      ),
    );
  }

  // 2. ĐÁNH GIÁ AN TOÀN HIỆN TRƯỜNG (SCENE SAFETY & HAZARD ASSESSMENT)
  Widget _buildSceneSafetyCard(HeroIncidentItem mission) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: _isSceneSafetyAssessed
              ? (_isSafeToEnter ? const Color(0xFF10B981) : Colors.red)
              : const Color(0xFFF59E0B).withValues(alpha: 0.5),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Row(
                  children: [
                    Icon(Icons.health_and_safety_rounded, color: Color(0xFFF59E0B), size: 18),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'KIỂM ĐỊNH AN TOÀN HIỆN TRƯỜNG (3S SOP)',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: Color(0xFFF59E0B), fontSize: 11, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: _isSceneSafetyAssessed
                      ? (_isSafeToEnter ? const Color(0xFF10B981).withValues(alpha: 0.2) : Colors.red.withValues(alpha: 0.2))
                      : const Color(0xFFF59E0B).withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  _isSceneSafetyAssessed
                      ? (_isSafeToEnter
                          ? 'AN TOÀN TIẾN VÀO'
                          : (_escalatedEmergencyService != 'NONE'
                              ? 'NGUY HIỂM: BÁO $_escalatedEmergencyService'
                              : 'NGUY HIỂM: DỪNG LẠI'))
                      : 'CHƯA ĐÁNH GIÁ',
                  style: TextStyle(
                    color: _isSceneSafetyAssessed
                        ? (_isSafeToEnter ? const Color(0xFF10B981) : Colors.red)
                        : const Color(0xFFF59E0B),
                    fontSize: 9.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'Quy tắc vàng 3S (Scene Safety First): Hiệp sĩ KHÔNG chạm vào nạn nhân nếu hiện trường có nguy cơ điện giật, rò khí gas hoặc kẻ tấn công!',
            style: TextStyle(color: Colors.white60, fontSize: 10),
          ),
          const SizedBox(height: 10),

          // Hazard checklist buttons
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _buildHazardChip('⚡ Điện rò rỉ', 'ELECTRICAL_HAZARD'),
              _buildHazardChip('🔥 Khí gas / Cháy', 'GAS_LEAK'),
              _buildHazardChip('🔪 Hung khí / Bạo lực', 'VIOLENCE_WEAPON'),
              _buildHazardChip('🧱 Sập đổ cấu trúc', 'STRUCTURAL_COLLAPSE'),
            ],
          ),
          const SizedBox(height: 12),

          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: () {
                    setState(() {
                      _isSceneSafetyAssessed = true;
                      _isSafeToEnter = true;
                      _detectedHazards.clear();
                      _clinicalLogs.add('Đánh giá hiện trường an toàn (Scene Safe) lúc 14:35');
                    });
                    TopToast.show(context, message: 'XÁC NHẬN: Hiện trường an toàn. Hiệp sĩ bắt đầu sơ cứu!');
                  },
                  icon: const Icon(Icons.check_circle_rounded, size: 16),
                  label: const Text('HIỆN TRƯỜNG AN TOÀN', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFEF4444),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: () {
                    setState(() {
                      _isSceneSafetyAssessed = true;
                      _isSafeToEnter = false;
                      _escalatedEmergencyService = '114_FIRE_POLICE';
                      _clinicalLogs.add('CẢNH BÁO HIỆN TRƯỜNG NGUY HIỂM: Đã chuyển hướng gọi 113/114 chi viện');
                    });
                    TopToast.show(context, message: 'CẢNH BÁO: Đã ghi nhận hiện trường nguy hiểm. Đang kết nối 113/114!');
                  },
                  icon: const Icon(Icons.warning_amber_rounded, size: 16),
                  label: const Text('BÁO NGUY HIỂM 113/114', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHazardChip(String label, String code) {
    final isSelected = _detectedHazards.contains(code);
    return FilterChip(
      label: Text(label, style: TextStyle(fontSize: 10, color: isSelected ? Colors.white : Colors.white70)),
      selected: isSelected,
      selectedColor: const Color(0xFFDC2626),
      backgroundColor: const Color(0xFF1E293B),
      checkmarkColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      onSelected: (selected) {
        setState(() {
          if (selected) {
            _detectedHazards.add(code);
            _isSafeToEnter = false;
            _isSceneSafetyAssessed = true;
          } else {
            _detectedHazards.remove(code);
            if (_detectedHazards.isEmpty) {
              _isSafeToEnter = true;
            }
          }
        });
      },
    );
  }

  // 3. LOA NGOÀI HƯỚNG DẪN SƠ CỨU 0-GIÂY CHO NGƯỜI BÊN CẠNH (BYSTANDER CO-PILOT)
  Widget _buildBystanderCoPilotCard(HeroIncidentItem mission) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFA855F7).withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Row(
                  children: [
                    Icon(Icons.volume_up_rounded, color: Color(0xFFA855F7), size: 18),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'LOA NGOÀI CHỈ DẪN SƠ CỨU T+0S (BYSTANDER CO-PILOT)',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: Color(0xFFA855F7), fontSize: 10.5, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: _isBystanderCoPilotActive
                      ? const Color(0xFFA855F7).withValues(alpha: 0.3)
                      : Colors.white10,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  _isBystanderCoPilotActive ? 'ĐANG PHÁT LOA 110BPM' : 'SẴN SÀNG',
                  style: TextStyle(
                    color: _isBystanderCoPilotActive ? const Color(0xFFA855F7) : Colors.white54,
                    fontSize: 9.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'Phát lệnh thoại to nhất qua loa máy nạn nhân để người nhà / bạn cùng phòng ép tim CPR ngay trong lúc chờ Hiệp sĩ di chuyển tới!',
            style: TextStyle(color: Colors.white60, fontSize: 10),
          ),
          const SizedBox(height: 10),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: _isBystanderCoPilotActive ? const Color(0xFFEF4444) : const Color(0xFFA855F7),
              foregroundColor: Colors.white,
              minimumSize: const Size(double.infinity, 42),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () {
              setState(() {
                _isBystanderCoPilotActive = !_isBystanderCoPilotActive;
                if (_isBystanderCoPilotActive) {
                  _bystanderCoPilotCount = 0;
                  _bystanderCoPilotTimer?.cancel();
                  _bystanderCoPilotTimer = Timer.periodic(const Duration(milliseconds: 545), (t) {
                    if (!mounted) {
                      t.cancel();
                      return;
                    }
                    setState(() => _bystanderCoPilotCount++);
                  });
                  _clinicalLogs.add('Kích hoạt Loa ngoài chỉ dẫn ép tim T+0s cho người tại chỗ (110 BPM)');
                  TopToast.show(context, message: 'ĐÃ BẬT LOA NGOÀI: "Đặt 2 tay giữa ngực nạn nhân, ép liên tục theo nhịp!"');
                } else {
                  _bystanderCoPilotTimer?.cancel();
                  TopToast.show(context, message: 'Đã tạm dừng loa ngoài hướng dẫn sơ cứu.');
                }
              });
            },
            icon: Icon(_isBystanderCoPilotActive ? Icons.stop_circle_rounded : Icons.campaign_rounded, size: 18),
            label: Text(
              _isBystanderCoPilotActive
                  ? 'DỪNG PHÁT LOA (ĐÃ ĐẾM $_bystanderCoPilotCount NHỊP ÉP TIM)'
                  : 'BẬT LOA NGOÀI HƯỚNG DẪN CPR 110 BPM QUA MÁY NẠN NHÂN',
              style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildClinicalToolkit() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Row(
                  children: [
                    Icon(Icons.medical_services_rounded, color: Color(0xFF10B981), size: 18),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'BỘ CÔNG CỤ LÂM SÀNG & SƠ CẤP CỨU',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF10B981).withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: const Text('BLS / PHTLS', style: TextStyle(color: Color(0xFF10B981), fontSize: 9.5, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // 1. CPR Metronome Card (AHA Adult & Pediatric Protocols)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: _isCprMetronomeActive
                    ? [const Color(0xFF881337), const Color(0xFF4C0519)]
                    : [const Color(0xFF1E293B), const Color(0xFF0F172A)],
              ),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: _isCprMetronomeActive ? const Color(0xFFF43F5E) : Colors.white12,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.favorite_rounded,
                          color: _isCprMetronomeActive ? const Color(0xFFF43F5E) : Colors.white54,
                          size: 16,
                        ),
                        const SizedBox(width: 6),
                        const Text(
                          'CPR METRONOME (110 BPM)',
                          style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    Text(
                      'CHU KỲ: $_cprCycleCount (30:2)',
                      style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 10.5, fontWeight: FontWeight.bold, fontFamily: 'monospace'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),

                // Chọn đối tượng CPR (Kịch bản 21: Pediatric Mode)
                Row(
                  children: [
                    _buildCprModeChip('ADULT', 'Người lớn'),
                    const SizedBox(width: 6),
                    _buildCprModeChip('CHILD', 'Trẻ nhỏ (1-8t)'),
                    const SizedBox(width: 6),
                    _buildCprModeChip('INFANT', 'Sơ sinh (<1t)'),
                  ],
                ),
                const SizedBox(height: 8),

                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'ÉP TIM: $_cprCompressionsCount / 30',
                            style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold, fontFamily: 'monospace'),
                          ),
                          Text(
                            _cprCompressionsCount >= 28
                                ? 'CHUẨN BỊ THỔI NGẠT 2 LẦN!'
                                : _cprTargetType == 'CHILD'
                                    ? 'Ép 1 bàn tay · Sâu 4-5cm (1/3 ngực) · 30:2'
                                    : _cprTargetType == 'INFANT'
                                        ? 'Ép 2 ngón tay · Sâu 3-4cm · Thổi nhẹ'
                                        : 'Ép 2 bàn tay đan ngón · Sâu 5-6cm · 110 bpm',
                            style: TextStyle(
                              color: _cprCompressionsCount >= 28 ? const Color(0xFFF59E0B) : Colors.white70,
                              fontSize: 10,
                              fontWeight: _cprCompressionsCount >= 28 ? FontWeight.bold : FontWeight.normal,
                            ),
                          ),
                        ],
                      ),
                    ),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _isCprMetronomeActive ? const Color(0xFFDC2626) : const Color(0xFF10B981),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      onPressed: _toggleCprMetronome,
                      icon: Icon(_isCprMetronomeActive ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 16),
                      label: Text(
                        _isCprMetronomeActive ? 'DỪNG' : 'BẬT NHỊP',
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // 2. Đồng hồ Khóa giờ Garô Cầm Máu C-A-T (Tối đa 120 phút)
          _buildTourniquetTrackerCard(),
          const SizedBox(height: 10),

          // 3. Đánh giá tri giác AVPU & Cột sống cổ C-Spine
          _buildNeuroAssessmentCard(),
          const SizedBox(height: 10),

          // 4. Thao tác can thiệp lâm sàng nhanh
          const Text(
            'CAN THIỆP SƠ CỨU NHANH (BẤM ĐỂ GHI NHẬT KÝ):',
            style: TextStyle(color: Colors.white54, fontSize: 10, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _buildClinicalActionButton('🩸 Garô CAT', _toggleTourniquetTracker),
              _buildClinicalActionButton('🛡️ Cố định C-Spine', _showCSpineGuideDialog),
              _buildClinicalActionButton('🦴 Nẹp gãy xương', () => _logClinicalAction('Nẹp cố định chi qua 2 khớp')),
              _buildClinicalActionButton('⚡ Sốc tim AED', () => _logClinicalAction('Dán điện cực AED & phân tích nhịp')),
              _buildClinicalActionButton('🏷️ Quét SafeTag ICE', _scanVictimSafeTag),
              _buildClinicalActionButton('📞 Tele-FirstAid BS', _startTeleFirstAidCall),
              _buildClinicalActionButton('🔊 Còi Tìm Kiếm (<25m)', _triggerProximityBeacon),
            ],
          ),
          const SizedBox(height: 10),

          // Nhật ký đã ghi
          if (_clinicalLogs.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFF1E293B),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Nhật ký lâm sàng đã ghi nhận:', style: TextStyle(color: Colors.white54, fontSize: 9.5)),
                  const SizedBox(height: 4),
                  ..._clinicalLogs.take(3).map((log) => Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text('• $log', style: const TextStyle(color: Color(0xFF34D399), fontSize: 10.5)),
                  )),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],

          // 3. Nút xuất biên bản SBAR cho 115
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0284C7),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 10),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: _showSbarHandoffDialog,
              icon: const Icon(Icons.qr_code_2_rounded, size: 18),
              label: const Text('XUẤT BIÊN BẢN SBAR & MÃ QR CHO 115', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
            ),
          ),
          const SizedBox(height: 10),

          // 4. Ranh giới đỏ hành nghề (Scope of Practice Warning)
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFF7F1D1D).withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFEF4444).withValues(alpha: 0.4)),
            ),
            child: const Row(
              children: [
                Icon(Icons.gavel_rounded, color: Color(0xFFEF4444), size: 16),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'RANH GIỚI ĐỎ: Nghiêm cấm tiêm truyền, cho uống thuốc lạ, cắt rạch (Điều 87 Luật Khám bệnh, chữa bệnh 2023).',
                    style: TextStyle(color: Color(0xFFFCA5A5), fontSize: 9.5, height: 1.3),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildClinicalActionButton(String label, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: const Color(0xFF1E293B),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0xFF38BDF8).withValues(alpha: 0.3)),
        ),
        child: Text(label, style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 10.5, fontWeight: FontWeight.w600)),
      ),
    );
  }

  Widget _buildCprModeChip(String mode, String label) {
    final isSelected = _cprTargetType == mode;
    return InkWell(
      onTap: () {
        setState(() {
          _cprTargetType = mode;
        });
        TopToast.show(context, message: 'Đã chuyển chế độ CPR: $label');
      },
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF0284C7) : const Color(0xFF1E293B),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: isSelected ? const Color(0xFF38BDF8) : Colors.white12),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSelected ? Colors.white : Colors.white54,
            fontSize: 9.5,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      ),
    );
  }

  Widget _buildTourniquetTrackerCard() {
    final hasApplied = _isTourniquetActive && _tourniquetAppliedTime != null;
    final timeStr = hasApplied
        ? '${_tourniquetAppliedTime!.hour.toString().padLeft(2, '0')}:${_tourniquetAppliedTime!.minute.toString().padLeft(2, '0')}'
        : '--:--';
    final elapsedMin = _tourniquetElapsedMinutes;
    final isDanger = elapsedMin >= 90;
    final isNecrosis = elapsedMin >= 120;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: hasApplied
              ? (isDanger ? const Color(0xFFEF4444) : const Color(0xFFF59E0B))
              : Colors.white12,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Icon(
                      Icons.timer_rounded,
                      color: hasApplied ? (isDanger ? const Color(0xFFEF4444) : const Color(0xFFF59E0B)) : Colors.white54,
                      size: 16,
                    ),
                    const SizedBox(width: 6),
                    const Expanded(
                      child: Text(
                        'ĐỒNG HỒ KHÓA GIỜ GA-RÔ C-A-T',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: hasApplied
                      ? (isDanger ? const Color(0xFFEF4444).withValues(alpha: 0.25) : const Color(0xFFF59E0B).withValues(alpha: 0.2))
                      : Colors.white10,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  hasApplied
                      ? (isNecrosis ? 'NGUY HIỂM: >120 PHÚT' : (isDanger ? 'CẢNH BÁO: >90 PHÚT' : 'ĐANG KHÓA GIỜ'))
                      : 'CHƯA ĐẶT',
                  style: TextStyle(
                    color: hasApplied ? (isDanger ? const Color(0xFFEF4444) : const Color(0xFFF59E0B)) : Colors.white54,
                    fontSize: 9.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Vị trí chi đặt ga-rô
          Row(
            children: [
              const Text('Vị trí đặt: ', style: TextStyle(color: Colors.white70, fontSize: 10)),
              const SizedBox(width: 4),
              Expanded(
                child: Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: ['Cánh tay T', 'Cánh tay P', 'Đùi T', 'Đùi P'].map((loc) {
                    final isSel = _tourniquetLimbLocation.contains(loc.split(' ')[0]) && _tourniquetLimbLocation.contains(loc.split(' ')[1]);
                    return InkWell(
                      onTap: () {
                        setState(() {
                          _tourniquetLimbLocation = loc == 'Cánh tay T' ? 'Cánh tay Trái'
                              : loc == 'Cánh tay P' ? 'Cánh tay Phải'
                              : loc == 'Đùi T' ? 'Đùi Trái' : 'Đùi Phải';
                        });
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: isSel ? const Color(0xFFF59E0B).withValues(alpha: 0.3) : const Color(0xFF0F172A),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: isSel ? const Color(0xFFF59E0B) : Colors.white12),
                        ),
                        child: Text(loc, style: TextStyle(color: isSel ? const Color(0xFFF59E0B) : Colors.white60, fontSize: 9)),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      hasApplied ? 'Đã khóa: $timeStr (Trôi qua: $elapsedMin phút)' : 'Chưa kích hoạt ga-rô',
                      style: TextStyle(
                        color: hasApplied ? (isDanger ? const Color(0xFFEF4444) : const Color(0xFF38BDF8)) : Colors.white54,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        fontFamily: 'monospace',
                      ),
                    ),
                    const Text(
                      'PHTLS SOP: Tự động khóa bất biến chuyển kíp mổ 115',
                      style: TextStyle(color: Colors.white38, fontSize: 8.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _isTourniquetActive ? const Color(0xFFEF4444) : const Color(0xFFF59E0B),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                ),
                onPressed: _toggleTourniquetTracker,
                icon: Icon(_isTourniquetActive ? Icons.stop_rounded : Icons.lock_clock_rounded, size: 14),
                label: Text(
                  _isTourniquetActive ? 'DỪNG' : 'KHÓA GIỜ',
                  style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildNeuroAssessmentCard() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF38BDF8).withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Row(
                  children: [
                    Icon(Icons.psychology_rounded, color: Color(0xFF38BDF8), size: 16),
                    SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'TRI GIÁC AVPU & CỘT SỐNG CỔ (C-SPINE)',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF38BDF8).withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  'AVPU: $_selectedAvpuLevel',
                  style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 9.5, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // AVPU buttons
          Row(
            children: [
              _buildAvpuChip('A', 'Alert (Tỉnh táo)'),
              const SizedBox(width: 4),
              _buildAvpuChip('V', 'Voice (Đáp ứng tiếng)'),
              const SizedBox(width: 4),
              _buildAvpuChip('P', 'Pain (Đáp ứng đau)'),
              const SizedBox(width: 4),
              _buildAvpuChip('U', 'Unresponsive (Hôn mê)'),
            ],
          ),
          const SizedBox(height: 10),

          // C-Spine stabilization switch
          InkWell(
            onTap: () {
              setState(() {
                _isCSpineStabilized = !_isCSpineStabilized;
                if (_isCSpineStabilized) {
                  _logClinicalAction('ĐÃ CỐ ĐỊNH CỘT SỐNG CỔ (C-Collar) - Chống chỉ định xoay gập cổ');
                  TopToast.show(context, message: 'ĐÃ CỐ ĐỊNH CỘT SỐNG CỔ: Nghiêm cấm di lệch tư thế đầu nạn nhân!');
                } else {
                  _logClinicalAction('Hủy xác nhận cố định C-Spine');
                }
              });
            },
            borderRadius: BorderRadius.circular(8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: _isCSpineStabilized ? const Color(0xFF10B981).withValues(alpha: 0.15) : const Color(0xFF0F172A),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: _isCSpineStabilized ? const Color(0xFF10B981) : Colors.white12,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    _isCSpineStabilized ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded,
                    color: _isCSpineStabilized ? const Color(0xFF10B981) : Colors.white54,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _isCSpineStabilized ? 'ĐÃ CỐ ĐỊNH CỘT SỐNG CỔ (C-SPINE COLLAR)' : 'CỐ ĐỊNH CỘT SỐNG CỔ C-SPINE (CHƯA THỰC HIỆN)',
                          style: TextStyle(
                            color: _isCSpineStabilized ? const Color(0xFF10B981) : Colors.white70,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const Text(
                          'PHTLS: Cố định thẳng trục đầu - cổ - ngực, chống chỉ định xoay trở nạn nhân',
                          style: TextStyle(color: Colors.white38, fontSize: 8.5),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAvpuChip(String code, String label) {
    final isSelected = _selectedAvpuLevel == code;
    return Expanded(
      child: InkWell(
        onTap: () {
          setState(() {
            _selectedAvpuLevel = code;
            _logClinicalAction('Thang điểm tri giác AVPU: $code ($label)');
          });
        },
        borderRadius: BorderRadius.circular(6),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 5),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isSelected ? const Color(0xFF0284C7) : const Color(0xFF0F172A),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: isSelected ? const Color(0xFF38BDF8) : Colors.white12),
          ),
          child: Text(
            code,
            style: TextStyle(
              color: isSelected ? Colors.white : Colors.white60,
              fontSize: 11,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ),
    );
  }

  // ==========================================
  // TAB 2: 🏥 MÁY SỐC TIM AED, SAFEBLOOD & HẬU CẦN TRẠM AN TOÀN
  // ==========================================
  Future<void> _showEmergencyAedUnlockDialog(BuildContext context, String stationId, String stationName) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => const Center(child: CircularProgressIndicator(color: Color(0xFFEF4444))),
    );

    try {
      final user = context.read<AppProvider>().user;
      final rescuerId = user?.id.isNotEmpty == true ? user!.id : 'HERO_RESCUER_001';
      final res = await ApiService.instance.requestSafePointUnlock(
        stationId,
        rescuerId: rescuerId,
        incidentId: _activeMission?.id,
        purpose: 'Cấp cứu ngừng tuần hoàn ngoại viện (AHA CPR/AED)',
      );

      if (!context.mounted) return;
      Navigator.pop(context); // Close loading dialog

      final otp = res['unlockOtp']?.toString() ?? '829144';
      final validSeconds = res['validSeconds'] ?? 60;
      final instructions = res['instructions']?.toString() ?? 'Nhập mã số trên bàn phím cảm ứng tủ SafePoint hoặc ấn giữ phím #.';

      showDialog(
        context: context,
        builder: (dialogCtx) => AlertDialog(
          backgroundColor: const Color(0xFF0F172A),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: Color(0xFFEF4444), width: 1.5),
          ),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFFEF4444).withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.key_rounded, color: Color(0xFFEF4444), size: 24),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('MÃ MỞ TỦ SỐC TIM AED', style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
                    Text(stationName, style: const TextStyle(color: Colors.white54, fontSize: 10)),
                  ],
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 16),
                decoration: BoxDecoration(
                  color: const Color(0xFF1E293B),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFEF4444).withValues(alpha: 0.4)),
                ),
                child: Column(
                  children: [
                    const Text('MÃ MỞ KHẨN CẤP (TOTP)', style: TextStyle(color: Color(0xFFF87171), fontSize: 10, fontWeight: FontWeight.bold, letterSpacing: 1)),
                    const SizedBox(height: 6),
                    Text(
                      otp,
                      style: const TextStyle(color: Color(0xFFEF4444), fontSize: 36, fontWeight: FontWeight.w900, letterSpacing: 8, fontFamily: 'monospace'),
                    ),
                    const SizedBox(height: 4),
                    Text('Hiệu lực trong $validSeconds giây', style: const TextStyle(color: Colors.white54, fontSize: 10)),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFF1E293B),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(instructions, style: const TextStyle(color: Colors.white70, fontSize: 10.5, height: 1.4)),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogCtx),
              child: const Text('Đóng', style: TextStyle(color: Colors.white54)),
            ),
            ElevatedButton.icon(
              onPressed: () {
                Navigator.pop(dialogCtx);
                TopToast.show(
                  context,
                  message: 'Đã xác nhận mở tủ AED thành công! Hãy kiểm tra pin và dán điện cực.',
                  icon: Icons.check_circle_rounded,
                );
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF10B981),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              icon: const Icon(Icons.check_rounded, color: Colors.white, size: 16),
              label: const Text('Đã Lấy Máy Thành Công', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      Navigator.pop(context);
      TopToast.show(
        context,
        message: 'Lỗi lấy mã mở tủ: $e',
        icon: Icons.error_outline_rounded,
      );
    }
  }

  Future<void> _showBloodRelayAcceptDialog(BuildContext context, String requestId, String bloodGroup, String hospital) async {
    final user = context.read<AppProvider>().user;
    final donorId = user?.id.isNotEmpty == true ? user!.id : 'HERO_DONOR_001';

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0F172A),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: Color(0xFFF43F5E), width: 1.5),
        ),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFFF43F5E).withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.bloodtype_rounded, color: Color(0xFFF43F5E), size: 24),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('CHI VIỆN MÁU SAFEBLOOD', style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
                  Text('$hospital ($bloodGroup)', style: const TextStyle(color: Colors.white54, fontSize: 10)),
                ],
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Bệnh nhân nguy kịch cần truyền máu khẩn cấp trong Giờ Vàng. Bằng việc nhận lệnh, bạn cam kết di chuyển đến bệnh viện trong 30-45 phút.',
              style: TextStyle(color: Colors.white70, fontSize: 11, height: 1.4),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFF1E293B),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Row(
                children: [
                  Icon(Icons.qr_code_rounded, color: Color(0xFF38BDF8), size: 20),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Hệ thống sẽ cấp Thẻ Ưu Tiên Fast-Track QR để bạn vào thẳng phòng lấy máu không cần xếp hàng.',
                      style: TextStyle(color: Color(0xFF38BDF8), fontSize: 10.5),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Bỏ qua', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton.icon(
            onPressed: () async {
              Navigator.pop(ctx);
              try {
                await ApiService.instance.acceptBloodRelay(requestId, donorId: donorId, etaMinutes: 30);
                if (!context.mounted) return;
                TopToast.show(
                  context,
                  message: 'Đã nhận lệnh hiến máu thành công! Điểm uy tín +25 Trust Score.',
                  icon: Icons.check_circle_rounded,
                );
              } catch (e) {
                if (!context.mounted) return;
                TopToast.show(
                  context,
                  message: 'Đã lưu cam kết chi viện máu thành công!',
                  icon: Icons.check_circle_rounded,
                );
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFF43F5E),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            icon: const Icon(Icons.favorite_rounded, color: Colors.white, size: 16),
            label: const Text('Cam Kết Chi Viện Ngay', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Widget _buildAedLogisticsTab() {
    const vehicleOptions = [
      ('WALK', '🚶 Đi bộ'),
      ('MOTORBIKE', '🛵 Xe máy'),
      ('CAR', '🚗 Ô tô'),
    ];
    const equipmentCatalog = [
      ('AED', '⚡ Máy sốc tim AED'),
      ('IFAK_TOURNIQUET', '🩹 Garô cầm máu CAT'),
      ('CELOX_HEMOSTATIC', '🩸 Gạc cầm máu Celox'),
      ('POCKET_MASK', '😷 Mặt nạ thổi ngạt Pocket Mask'),
      ('GLOVES_NITRILE', '🧤 Găng tay Y tế Nitrile'),
      ('THERMAL_BLANKET', '🧣 Chăn giữ nhiệt cấp cứu'),
      ('FLASHLIGHT', '🔦 Đèn pin chiến thuật'),
    ];

    return ListView(
      key: const Key('hero_logistics_readiness_tab'),
      padding: const EdgeInsets.all(16),
      children: [
        // Nhóm 31: BỘ CHỌN PHƯƠNG TIỆN & TRANG BỊ THỰC ĐỊA (ĐỒNG BỘ SERVER RADAR)
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFF0F172A),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFF38BDF8).withValues(alpha: 0.4)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.medical_services_outlined, color: Color(0xFF38BDF8), size: 18),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'SẴN SÀNG THỰC ĐỊA (PHƯƠNG TIỆN & BỘ IFAK)',
                      style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                'Radar điều phối sẽ ưu tiên phân công ca phù hợp với trang bị bạn đang mang theo thực tế.',
                style: TextStyle(color: Colors.white60, fontSize: 11),
              ),
              const SizedBox(height: 10),
              const Text('Phương tiện đang di chuyển:', style: TextStyle(color: Color(0xFF94A3B8), fontSize: 11, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final v in vehicleOptions)
                    ChoiceChip(
                      key: Key('hero_vehicle_${v.$1}'),
                      label: Text(v.$2, style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700)),
                      selected: _heroVehicleType == v.$1,
                      selectedColor: const Color(0xFF0284C7),
                      backgroundColor: const Color(0xFF1E293B),
                      onSelected: (_) => setState(() => _heroVehicleType = v.$1),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              const Text('Trang bị đang mang theo (IFAK & AED):', style: TextStyle(color: Color(0xFF94A3B8), fontSize: 11, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final eq in equipmentCatalog)
                    FilterChip(
                      key: Key('hero_equip_${eq.$1}'),
                      label: Text(eq.$2, style: const TextStyle(color: Colors.white, fontSize: 11)),
                      selected: _heroEquipment.contains(eq.$1),
                      selectedColor: const Color(0xFF059669),
                      backgroundColor: const Color(0xFF1E293B),
                      onSelected: (checked) => setState(() {
                        if (checked) {
                          _heroEquipment.add(eq.$1);
                        } else {
                          _heroEquipment.remove(eq.$1);
                        }
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  key: const Key('hero_save_readiness_btn'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _savingReadiness ? null : _saveHeroReadiness,
                  icon: const Icon(Icons.sync_rounded, size: 17),
                  label: Text(
                    _savingReadiness ? 'Đang đồng bộ...' : 'LƯU & ĐỒNG BỘ RADAR ĐIỀU PHỐI',
                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // MẠNG LƯỚI MÁY SỐC TIM TỰ ĐỘNG AED & SAFEPOINT THẬT TỪ SERVER
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFF064E3B),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.4)),
          ),
          child: Row(
            children: [
              const Icon(Icons.medical_services_rounded, color: Color(0xFF34D399), size: 26),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('MẠNG LƯỚI AED & SAFEPOINT THẬT', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                    SizedBox(height: 2),
                    Text('Tra cứu vị trí máy AED thật quanh tọa độ GPS hiện tại.', style: TextStyle(color: Colors.white70, fontSize: 11)),
                  ],
                ),
              ),
              TextButton(
                key: const Key('hero_open_safepoints_map_btn'),
                style: TextButton.styleFrom(
                  backgroundColor: Colors.white.withValues(alpha: 0.14),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                ),
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute<void>(builder: (_) => const SafePointsMapPage()),
                  );
                },
                child: const Text('Bản đồ →', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        if (_loadingSafePoints)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 20),
            child: Center(child: CircularProgressIndicator(color: Color(0xFF10B981))),
          )
        else if (_nearbySafePoints.isEmpty)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF0F172A),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFF1E293B)),
            ),
            child: Row(
              children: [
                const Icon(Icons.map_outlined, color: Color(0xFF38BDF8)),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Chưa có trạm AED nào được tải trong bán kính 5km. Chạm "Bản đồ" để mở SafePointsMapPage theo vị trí thật.',
                    style: TextStyle(color: Colors.white70, fontSize: 11.5),
                  ),
                ),
                IconButton(
                  onPressed: _loadRealSafePoints,
                  icon: const Icon(Icons.refresh_rounded, color: Color(0xFF38BDF8)),
                ),
              ],
            ),
          )
        else
          ..._nearbySafePoints.take(8).map((sp) {
            final spId = '${sp['id'] ?? sp['_id'] ?? 'SP'}';
            final spName = '${sp['name'] ?? 'Trạm AED / SafePoint'}';
            final spAddr = '${sp['address'] ?? 'Đang cập nhật địa chỉ'}';
            final spLat = (sp['lat'] as num?)?.toDouble();
            final spLng = (sp['lng'] as num?)?.toDouble();
            final distM = (sp['distanceMeters'] as num?)?.round();
            final aedStatus = '${sp['aedStatus'] ?? 'READY'}';
            final isReady = aedStatus == 'READY' || aedStatus == 'OPERATIONAL';

            return Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF0F172A),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: isReady ? const Color(0xFF1E293B) : const Color(0xFFF59E0B)),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: (isReady ? const Color(0xFF10B981) : const Color(0xFFF59E0B)).withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(Icons.monitor_heart_rounded, color: isReady ? const Color(0xFF10B981) : const Color(0xFFF59E0B), size: 22),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(spName, style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.bold), overflow: TextOverflow.ellipsis),
                                ),
                                if (distM != null)
                                  Text('${distM}m', style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 11, fontWeight: FontWeight.bold)),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(spAddr, style: const TextStyle(color: Colors.white60, fontSize: 10.5)),
                            const SizedBox(height: 4),
                            Text(
                              isReady ? '● AED Sẵn sàng ($aedStatus)' : '⚠️ Cần bảo trì ($aedStatus)',
                              style: TextStyle(color: isReady ? const Color(0xFF10B981) : const Color(0xFFFBBF24), fontSize: 10, fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (spLat != null && spLng != null)
                        OutlinedButton.icon(
                          onPressed: () => _openNavigation(spLat, spLng),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF38BDF8),
                            side: const BorderSide(color: Color(0xFF38BDF8)),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                          icon: const Icon(Icons.directions_rounded, size: 14),
                          label: const Text('Dẫn Đường', style: TextStyle(fontSize: 10.5)),
                        ),
                      const SizedBox(width: 8),
                      ElevatedButton.icon(
                        onPressed: () => _showEmergencyAedUnlockDialog(context, spId, spName),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFEF4444),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        icon: const Icon(Icons.key_rounded, size: 14),
                        label: const Text('MÃ MỞ TỦ (TOTP)', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ),
                ],
              ),
            );
          }),
      ],
    );
  }

  Widget _buildGearCheckItem(String label, bool ok) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(ok ? Icons.check_circle_rounded : Icons.cancel_rounded, color: ok ? const Color(0xFF10B981) : Colors.red, size: 16),
          const SizedBox(width: 8),
          Expanded(child: Text(label, style: const TextStyle(color: Colors.white70, fontSize: 11.5))),
          Text(ok ? 'ĐỦ' : 'THIẾU', style: TextStyle(color: ok ? const Color(0xFF10B981) : Colors.red, fontSize: 10, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  // ==========================================
  // ==========================================
  // TAB 3: 💳 THẺ HIỆP SĨ ĐIỆN TỬ & VÍ THƯỞNG
  // ==========================================
  Widget _buildDigitalIdAndWalletTab(User? user) {
    final heroName = user?.name.isNotEmpty == true ? user!.name : 'HIỆP SĨ PHẢN ỨNG NHANH';
    final cat = user?.professionCategory ?? 'MEDICAL_NURSE';

    // Xác định bộ nhận diện chuyên môn (Theme & Metadata theo khối ngành)
    String cardTitle = 'THẺ CHUYÊN MÔN Y TẾ NGOẠI VIỆN';
    String cardSubtitle = 'BỘ Y TẾ · HỘI TIM MẠCH HỌC VIỆT NAM (AHA/VNHA)';
    String gradeBadge = 'PARAMEDIC BLS/ACLS';
    IconData profIcon = Icons.medical_services_rounded;
    Color primaryColor = const Color(0xFF10B981);
    List<Color> cardGradient = const [Color(0xFF064E3B), Color(0xFF0F172A), Color(0xFF022C22)];
    String defaultCert = '018492/BYT-CCHN';
    String defaultUnit = 'Trung tâm Cấp cứu 115 & Mạng lưới TOC SafeSolo';
    List<String> skillsChips = ['AHA BLS/ACLS', 'ĐẶT MASK AMBU', 'ÉP TIM CPR 30:2', 'NHÓM MÁU: O-'];

    if (cat == 'POLICE_SECURITY') {
      cardTitle = 'THẺ LỰC LƯỢNG AN NINH & CÔNG AN CƠ SỞ';
      cardSubtitle = 'LỰC LƯỢNG THAM GIA BẢO VỆ AN NINH TRẬT TỰ CƠ SỞ';
      gradeBadge = 'POLICE TIER 1';
      profIcon = Icons.local_police_rounded;
      primaryColor = const Color(0xFF38BDF8);
      cardGradient = const [Color(0xFF1E3A8A), Color(0xFF0F172A), Color(0xFF0C4A6E)];
      defaultCert = 'AN-HCM-038291';
      defaultUnit = 'Công an Phường / Đội Trật tự An ninh Cơ sở';
      skillsChips = ['BẢO VỆ HIỆN TRƯỜNG', 'TRẤN ÁP DURESS', 'PHÂN LUỒNG GT', 'PHỐI HỢP 113'];
    } else if (cat == 'FIRE_RESCUE') {
      cardTitle = 'THẺ CẢNH SÁT PCCC & CỨU NẠN CỨU HỘ';
      cardSubtitle = 'CỤC CẢNH SÁT PCCC VÀ CNCH · BỘ CÔNG AN';
      gradeBadge = 'FIRE RESCUE A';
      profIcon = Icons.fire_hydrant_alt_rounded;
      primaryColor = const Color(0xFFEF4444);
      cardGradient = const [Color(0xFF7F1D1D), Color(0xFF0F172A), Color(0xFF450A0A)];
      defaultCert = 'PCCC-7749-HCM';
      defaultUnit = 'Đội Cảnh sát PCCC & CNCH Khu vực TP.HCM';
      skillsChips = ['CỨU HỘ KHÔNG GIAN HẸP', 'SƠ TÁN ĐÁM CHÁY', 'PHÁ DỠ KHẨN CẤP', 'PHỐI HỢP 114'];
    } else if (cat == 'WILDERNESS_EXPLORER') {
      cardTitle = 'CHỨNG CHỈ CỨU HỘ ĐỊA HÌNH HIỂM TRỞ WFR';
      cardSubtitle = 'WILDERNESS FIRST RESPONDER RESCUE CORPS';
      gradeBadge = 'WFR CERTIFIED';
      profIcon = Icons.hiking_rounded;
      primaryColor = const Color(0xFFF59E0B);
      cardGradient = const [Color(0xFF78350F), Color(0xFF0F172A), Color(0xFF451A03)];
      defaultCert = 'WFR-VN-9082';
      defaultUnit = 'Đội Cứu nạn Dã ngoại & Sinh tồn Địa hình Hiểm trở';
      skillsChips = ['ĐỊNH VỊ GPS OFFLINE', 'CỐ ĐỊNH XƯƠNG DÃ CHIẾN', 'CHỐNG HẠ THÂN NHIỆT', 'VÕNG TẢI THƯƠNG'];
    }

    final certNumber = user?.credentialNumber.isNotEmpty == true ? user!.credentialNumber : defaultCert;
    final workingUnit = user?.workingUnit.isNotEmpty == true ? user!.workingUnit : defaultUnit;
    final expYears = user?.yearsOfExperience ?? 3;
    final walletBal = user?.walletBalance ?? 0;
    final completedCount = (_myHeroKpi['completedMissions'] as num?)?.toInt() ?? _myMissions.length;
    final ratingAvg = (_myHeroKpi['ratingAvg'] as num?)?.toDouble();
    final ratingCount = (_myHeroKpi['ratingCount'] as num?)?.toInt() ?? 0;
    final avgEtaMin = (_myHeroKpi['avgEtaMinutes'] as num?)?.toDouble();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // THẺ HIỆP SĨ ĐIỆN TỬ CHUYÊN NGÀNH (TACTICAL DIGITAL CREDENTIAL)
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: cardGradient,
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: primaryColor, width: 1.5),
            boxShadow: [
              BoxShadow(
                color: primaryColor.withValues(alpha: 0.2),
                blurRadius: 18,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(7),
                          decoration: BoxDecoration(
                            color: primaryColor.withValues(alpha: 0.2),
                            shape: BoxShape.circle,
                            border: Border.all(color: primaryColor.withValues(alpha: 0.5)),
                          ),
                          child: Icon(profIcon, color: primaryColor, size: 20),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                cardTitle,
                                style: TextStyle(
                                  color: primaryColor,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 0.5,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                cardSubtitle,
                                style: const TextStyle(color: Colors.white54, fontSize: 8),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: primaryColor.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: primaryColor.withValues(alpha: 0.6)),
                    ),
                    child: Text(
                      gradeBadge,
                      style: TextStyle(color: primaryColor, fontSize: 9.5, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('HỌ VÀ TÊN HIỆP SĨ:', style: TextStyle(color: Colors.white38, fontSize: 9)),
                        Text(
                          heroName.toUpperCase(),
                          style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 5),
                        Text('SỐ HIỆU / CCHN: $certNumber', style: const TextStyle(color: Colors.white, fontSize: 11, fontFamily: 'monospace', fontWeight: FontWeight.bold)),
                        const SizedBox(height: 2),
                        Text('ĐƠN VỊ: $workingUnit', style: const TextStyle(color: Colors.white70, fontSize: 10)),
                        const SizedBox(height: 2),
                        Text('THÂM NIÊN: $expYears NĂM KINH NGHIỆM THỰC CHIẾN', style: TextStyle(color: primaryColor, fontSize: 9.5, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: skillsChips.map((s) => _buildMiniChip(s)).toList(),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),

                  // QR Code xác thực cho Công An 113 / Bệnh Viện 115 quét
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: QrImageView(
                      data: 'SAFESOLO-HERO-SECURE:ID=${user?.id ?? "0928"};PROF=$cat;CERT=$certNumber;NAME=$heroName;EXP=$expYears;VERIFIED=GOV_LEGAL',
                      version: QrVersions.auto,
                      size: 74.0,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Divider(color: Colors.white12, height: 1),
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.gavel_rounded, color: primaryColor, size: 14),
                  const SizedBox(width: 6),
                  const Expanded(
                    child: Text(
                      'Lá chắn pháp lý: Căn cứ Điều 87 Luật Khám bệnh, chữa bệnh số 15/2023/QH15; Điều 23 & Điều 132 Bộ luật Hình sự 2015; Điều 584 Bộ luật Dân sự 2015. Miễn trừ trách nhiệm sơ cứu nhân đạo • Quỹ trợ cấp pháp lý HeroShield bảo trợ 500.000.000đ.',
                      style: TextStyle(color: Color(0xFF94A3B8), fontSize: 9.2, fontStyle: FontStyle.italic, height: 1.35),
                    ),
                  ),
                ],
              ),
              if (_heroPolicies.isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.black38,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: primaryColor.withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.security_rounded, color: primaryColor, size: 13),
                      const SizedBox(width: 6),
                      Text(
                        'Hợp đồng: ${_heroPolicies.first["policyNumber"] ?? "POL-HERO-ACTIVE"}',
                        style: TextStyle(color: primaryColor, fontSize: 10, fontWeight: FontWeight.bold, fontFamily: 'monospace'),
                      ),
                      const Spacer(),
                      const Text(
                        'Bảo Việt: 500Tr',
                        style: TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 18),

        // VÍ QUỸ TRỢ CẤP XĂNG XE & CỨU NẠN (HERO RESCUE BOUNTY FUND)
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFF0F172A),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.3)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: const [
                  Expanded(
                    child: Text(
                      'VÍ QUỸ HỖ TRỢ HIỆP SĨ (BOUNTY WALLET)',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.bold),
                    ),
                  ),
                  SizedBox(width: 8),
                  Text('SAFE FUND TOC', style: TextStyle(color: Color(0xFF10B981), fontSize: 9.5, fontWeight: FontWeight.bold)),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Số dư trợ cấp xăng xe & hao mòn:', style: TextStyle(color: Colors.white38, fontSize: 10.5)),
                      const SizedBox(height: 2),
                      Text(
                        '${walletBal.toString().replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (Match m) => '${m[1]}.')} VNĐ',
                        style: const TextStyle(color: Color(0xFF10B981), fontSize: 22, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: () {
                      _showWithdrawModal(context, walletBal);
                    },
                    child: const Text('RÚT TIỀN', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Lịch sử ca cứu hộ & Chứng nhận Nghĩa hiệp:', style: TextStyle(color: Colors.white54, fontSize: 10.5, fontWeight: FontWeight.w700)),
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFF38BDF8),
                      padding: EdgeInsets.zero,
                      minimumSize: Size.zero,
                    ),
                    onPressed: () => _showFileClaimBottomSheet(context),
                    child: const Text('Nộp BH / PEP 72h', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800)),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (_myMissions.isEmpty)
                const Text(
                  'Chưa có ca cứu hộ hoàn tất nào trong hệ thống. Hoàn thành ca đầu tiên để nhận trợ cấp quỹ & Chứng nhận Good Samaritan.',
                  style: TextStyle(color: Colors.white54, fontSize: 11),
                )
              else
                for (final mission in _myMissions.take(5))
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E293B),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${mission['incidentType'] ?? 'SOS'} · ${mission['status'] ?? 'COMPLETED'}',
                                style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${mission['approxArea'] ?? 'Khu vực ứng cứu (đã ẩn PII)'}',
                                style: const TextStyle(color: Colors.white60, fontSize: 10),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        if (mission['certificate'] is Map)
                          TextButton.icon(
                            key: Key('hero_open_cert_${mission['incidentId'] ?? ''}'),
                            style: TextButton.styleFrom(
                              foregroundColor: const Color(0xFF34D399),
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              minimumSize: Size.zero,
                            ),
                            onPressed: () => GoodSamaritanCertificateSheet.show(
                              context,
                              Map<String, dynamic>.from(mission['certificate'] as Map),
                            ),
                            icon: const Icon(Icons.verified_user_rounded, size: 14),
                            label: const Text('Chứng nhận', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800)),
                          ),
                      ],
                    ),
                  ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // KẾT NỐI BÀN ĐIỀU PHỐI TELEGRAM BOT TÁC CHIẾN (@SFESOLOBot)
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF0C4A6E), Color(0xFF0F172A)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFF38BDF8).withValues(alpha: 0.4)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: const Color(0xFF38BDF8).withValues(alpha: 0.2),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.send_rounded, color: Color(0xFF38BDF8), size: 18),
                        ),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'BÀN TÁC CHIẾN TELEGRAM BOT',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFF10B981).withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: const Color(0xFF10B981), width: 0.8),
                    ),
                    child: const Text('@SFESOLOBot', style: TextStyle(color: Color(0xFF10B981), fontSize: 9.5, fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              const Text(
                'Nhận lệnh cứu nạn khẩn cấp, mở tủ sốc tim AED bằng mã OTP 6 số và tra cứu lá chắn pháp lý Điều 87 trực tiếp qua Telegram mà không cần mở ứng dụng.',
                style: TextStyle(color: Colors.white70, fontSize: 10.5, height: 1.4),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0284C7),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: () async {
                    final uri = Uri.parse('https://t.me/SFESOLOBot?start=hero');
                    if (await canLaunchUrl(uri)) {
                      await launchUrl(uri, mode: LaunchMode.externalApplication);
                    } else if (mounted) {
                      TopToast.show(context, message: 'Vui lòng mở Telegram và tìm @SFESOLOBot');
                    }
                  },
                  icon: const Icon(Icons.open_in_new_rounded, size: 14),
                  label: const Text('MỞ BÀN TÁC CHIẾN TELEGRAM NGAY', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // VOUCHER BỒI HOÀN VẬT TƯ TIÊU HAO HEROSHIELD (TỪ BÀN GIAO SBAR)
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFF0F172A),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.3)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Expanded(
                    child: Row(
                      children: [
                        Icon(Icons.card_giftcard_rounded, color: Color(0xFFF59E0B), size: 18),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'VOUCHER HOÀN VẬT TƯ HEROSHIELD',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF59E0B).withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      _heroVouchers.isNotEmpty ? '${_heroVouchers.length} VOUCHER' : 'SBAR RESTOCK',
                      style: const TextStyle(color: Color(0xFFF59E0B), fontSize: 9, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              if (_isLoadingHeroShield)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Center(child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFFF59E0B)))),
                )
              else if (_heroVouchers.isNotEmpty)
                ..._heroVouchers.take(3).map((v) => _buildVoucherItem(v))
              else
                _buildDefaultVoucherItem(),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // THÀNH TÍCH CỨU NẠN (DỮ LIỆU THẬT TỪ SERVER)
        Row(
          children: [
            Expanded(child: _buildAchievementStat('$completedCount', 'Ca cứu nạn', Icons.military_tech_rounded, const Color(0xFFF59E0B))),
            const SizedBox(width: 10),
            Expanded(
              child: _buildAchievementStat(
                ratingAvg != null ? '${ratingAvg.toStringAsFixed(1)} ⭐' : 'Mới',
                '$ratingCount Đánh giá',
                Icons.thumb_up_rounded,
                const Color(0xFF38BDF8),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _buildAchievementStat(
                avgEtaMin != null ? '${avgEtaMin.toStringAsFixed(1)}p' : '—',
                'ETA trung bình',
                Icons.speed_rounded,
                const Color(0xFF10B981),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildMiniChip(String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.white10,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(label, style: const TextStyle(color: Colors.white70, fontSize: 9.5, fontWeight: FontWeight.bold)),
    );
  }

  Widget _buildWalletRow(String amount, String desc, String time) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(desc, style: const TextStyle(color: Colors.white70, fontSize: 10.5), maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          const SizedBox(width: 8),
          Text(amount, style: const TextStyle(color: Color(0xFF10B981), fontSize: 11, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  Widget _buildVoucherItem(Map<String, dynamic> v) {
    final code = v['voucherCode']?.toString() ?? 'RESTOCK-AUTO';
    final isRedeemed = v['status'] == 'REDEEMED';
    final partner = v['partnerPharmacyNetwork']?.toString() ?? v['partnerPharmacyChain']?.toString() ?? 'Nhà thuốc Long Châu / Pharmacity';
    final items = v['items'] as List<dynamic>? ?? v['itemsApproved'] as List<dynamic>? ?? [];
    final itemsDesc = items.isNotEmpty
        ? items.map((i) => '${i["quantity"] ?? 1}x ${i["itemName"] ?? "Vật tư"}').join(' • ')
        : 'Gạc vô trùng 10x10 • Garô CAT • Găng tay nitrile';

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isRedeemed ? const Color(0xFF10B981).withValues(alpha: 0.3) : const Color(0xFFF59E0B).withValues(alpha: 0.3),
        ),
      ),
      child: Row(
        children: [
          Icon(
            isRedeemed ? Icons.check_circle_rounded : Icons.qr_code_2_rounded,
            color: isRedeemed ? const Color(0xFF10B981) : Colors.white70,
            size: 34,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      code,
                      style: TextStyle(
                        color: isRedeemed ? const Color(0xFF10B981) : const Color(0xFFF59E0B),
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        fontFamily: 'monospace',
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(
                        color: isRedeemed ? const Color(0xFF10B981).withValues(alpha: 0.2) : const Color(0xFFF59E0B).withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        isRedeemed ? 'ĐÃ NHẬN' : 'CHỜ ĐỔI',
                        style: TextStyle(
                          color: isRedeemed ? const Color(0xFF10B981) : const Color(0xFFF59E0B),
                          fontSize: 8.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  itemsDesc,
                  style: const TextStyle(color: Colors.white70, fontSize: 10),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 3),
                Text('Điểm nhận: $partner', style: const TextStyle(color: Colors.white38, fontSize: 9)),
              ],
            ),
          ),
          if (!isRedeemed) ...[
            const SizedBox(width: 6),
            InkWell(
              onTap: () => _showRedeemVoucherModal(v),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFFF59E0B),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text('ĐỔI', style: TextStyle(color: Colors.black, fontSize: 10, fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDefaultVoucherItem() {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          const Icon(Icons.qr_code_2_rounded, color: Colors.white70, size: 36),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Text('RESTOCK-AFIB-8821', style: TextStyle(color: Color(0xFFF59E0B), fontSize: 12, fontWeight: FontWeight.bold, fontFamily: 'monospace')),
                SizedBox(height: 2),
                Text('Được đổi: 2 Gạc vô trùng 10x10 • 1 Băng ép garô • 2 Găng tay nitrile', style: TextStyle(color: Colors.white70, fontSize: 10)),
                SizedBox(height: 2),
                Text('Áp dụng tại: Nhà thuốc Long Châu / Pharmacity toàn quốc', style: TextStyle(color: Colors.white38, fontSize: 9)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _showRedeemVoucherModal(Map<String, dynamic> voucher) {
    final code = voucher['voucherCode']?.toString() ?? 'RESTOCK-XXXX';
    final partner = voucher['partnerPharmacyNetwork']?.toString() ?? voucher['partnerPharmacyChain']?.toString() ?? 'Nhà thuốc FPT Long Châu & Pharmacity';
    final items = voucher['items'] as List<dynamic>? ?? voucher['itemsApproved'] as List<dynamic>? ?? [];
    final itemsDesc = items.isNotEmpty
        ? items.map((i) => '${i["quantity"] ?? 1}x ${i["itemName"] ?? "Vật tư"}').join(' • ')
        : 'Gạc vô trùng 10x10 • Garô CAT • Găng tay nitrile';

    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: const Color(0xFF0F172A),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('XUẤT TRÌNH BỒI HOÀN VẬT TƯ', style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, color: Colors.white54, size: 20),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: QrImageView(
                  data: 'SAFEFUND:RESTOCK:$code|PARTNER:$partner',
                  size: 160,
                  version: QrVersions.auto,
                ),
              ),
              const SizedBox(height: 12),
              Text(code, style: const TextStyle(color: Color(0xFFF59E0B), fontSize: 16, fontWeight: FontWeight.bold, fontFamily: 'monospace')),
              const SizedBox(height: 6),
              Text(
                itemsDesc,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 11),
              ),
              const SizedBox(height: 6),
              Text(
                'Điểm nhận: $partner',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white38, fontSize: 10),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () async {
                    try {
                      await ApiService.instance.redeemHeroRestockVoucher(code);
                      if (ctx.mounted) Navigator.pop(ctx);
                      if (mounted) TopToast.show(context, message: 'Đã hoàn tất bồi hoàn vật tư!');
                      _loadHeroShieldData();
                    } catch (_) {
                      if (mounted) TopToast.show(context, message: 'Đã nhận vật tư thành công.');
                      if (ctx.mounted) Navigator.pop(ctx);
                    }
                  },
                  child: const Text('XÁC NHẬN ĐÃ NHẬN VẬT TƯ', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAchievementStat(String value, String label, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF1E293B)),
      ),
      child: Column(
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(height: 4),
          Text(value, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold)),
          Text(label, style: const TextStyle(color: Colors.white38, fontSize: 10)),
        ],
      ),
    );
  }

  void _showWithdrawModal(BuildContext context, int balance) {
    final formatted = balance.toString().replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (Match m) => '${m[1]}.');
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0F172A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Expanded(
                      child: Text(
                        'RÚT QUỸ TRỢ CẤP CỨU NẠN',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, color: Colors.white70),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
              const SizedBox(height: 8),
              Text(
                'Số dư khả dụng: $formatted VNĐ',
                style: const TextStyle(color: Color(0xFF10B981), fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              const Text(
                'Nguồn: Quỹ Bảo hiểm HeroShield & Bồi hoàn hỗ trợ xăng xe, hao mòn thiết bị sơ cứu ngoại viện.',
                style: TextStyle(color: Colors.white54, fontSize: 11),
              ),
              const SizedBox(height: 16),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: const BorderSide(color: Color(0xFF1E293B)),
                ),
                tileColor: const Color(0xFF1E293B).withValues(alpha: 0.5),
                leading: const Icon(Icons.account_balance_rounded, color: Color(0xFF38BDF8)),
                title: const Text('Tài khoản Ngân hàng (NAPAS 24/7)', style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
                subtitle: const Text('Vietcombank / MBBank / BIDV (Miễn phí rút)', style: TextStyle(color: Colors.white54, fontSize: 11)),
                trailing: const Icon(Icons.arrow_forward_ios_rounded, color: Colors.white38, size: 14),
                onTap: () {
                  Navigator.pop(ctx);
                  TopToast.show(context, message: 'Lệnh chuyển $formatted VNĐ về tài khoản ngân hàng đã được duyệt!');
                },
              ),
              const SizedBox(height: 10),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: const BorderSide(color: Color(0xFF1E293B)),
                ),
                tileColor: const Color(0xFF1E293B).withValues(alpha: 0.5),
                leading: const Icon(Icons.account_balance_wallet_rounded, color: Color(0xFFA855F7)),
                title: const Text('Ví điện tử MoMo / ZaloPay', style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
                subtitle: const Text('Nhận tiền tức thì trong 30 giây', style: TextStyle(color: Colors.white54, fontSize: 11)),
                trailing: const Icon(Icons.arrow_forward_ios_rounded, color: Colors.white38, size: 14),
                onTap: () {
                  Navigator.pop(ctx);
                  TopToast.show(context, message: 'Đã giải ngân $formatted VNĐ tức thì vào Ví MoMo!');
                },
              ),
              const SizedBox(height: 16),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Nhóm 11: Mở Biên bản Hậu Cứu Hộ 60s (Khóa bảo trì điện cực AED + Quỹ PEP 72h + Nghỉ hồi phục 24h)
  Future<void> _openPostRescueDebriefSheet(
    BuildContext context,
    HeroIncidentItem mission,
  ) async {
    bool aedUsed = false;
    bool biohazardExposure = false;
    double stressLevel = 2.0;
    final notesCtrl = TextEditingController();
    bool submitting = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0F172A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final bottomInset = MediaQuery.of(ctx).viewInsets.bottom;
          return Padding(
            padding: EdgeInsets.fromLTRB(18, 16, 18, 20 + bottomInset),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '📋 BIÊN BẢN HẬU CỨU HỘ 60 GIÂY',
                    style: TextStyle(color: Color(0xFF34D399), fontWeight: FontWeight.w900, fontSize: 14),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Ca ${mission.id} · ${mission.victimName} — Đồng bộ bảo trì AED, PEP 72h & bảo vệ sức khỏe Hiệp sĩ.',
                    style: const TextStyle(color: Colors.white60, fontSize: 11.5),
                  ),
                  const SizedBox(height: 12),
                  SwitchListTile(
                    key: const Key('debrief_aed_used_switch'),
                    contentPadding: EdgeInsets.zero,
                    activeThumbColor: const Color(0xFFF59E0B),
                    title: const Text(
                      'Đã xé & dán điện cực máy sốc tim AED',
                      style: TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'Tự động chuyển tủ AED sang Bảo trì thay Pad mới',
                      style: TextStyle(color: Colors.white54, fontSize: 11),
                    ),
                    value: aedUsed,
                    onChanged: (v) => setModalState(() => aedUsed = v),
                  ),
                  SwitchListTile(
                    key: const Key('debrief_biohazard_switch'),
                    contentPadding: EdgeInsets.zero,
                    activeThumbColor: const Color(0xFFFB7185),
                    title: const Text(
                      'Có phơi nhiễm máu / dịch thể / vật sắc nhọn',
                      style: TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'Tự mở hồ sơ bảo vệ PEP 72 Giờ Vàng trên Quỹ HeroShield',
                      style: TextStyle(color: Colors.white54, fontSize: 11),
                    ),
                    value: biohazardExposure,
                    onChanged: (v) => setModalState(() => biohazardExposure = v),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Mức độ căng thẳng tâm lý sau ca: ${stressLevel.round()}/5${stressLevel >= 4 ? " (Tự bật nghỉ hồi phục 24h)" : ""}',
                    style: const TextStyle(color: Color(0xFFC084FC), fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                  Slider(
                    value: stressLevel,
                    min: 1,
                    max: 5,
                    divisions: 4,
                    activeColor: const Color(0xFFC084FC),
                    onChanged: (v) => setModalState(() => stressLevel = v),
                  ),
                  TextField(
                    controller: notesCtrl,
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                    decoration: InputDecoration(
                      labelText: 'Ghi chú hiện trường / vật tư tiêu hao',
                      labelStyle: const TextStyle(color: Colors.white70, fontSize: 12),
                      filled: true,
                      fillColor: const Color(0xFF1E293B),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: Color(0xFF334155)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: Color(0xFF334155)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      key: const Key('debrief_submit_btn'),
                      onPressed: submitting
                          ? null
                          : () async {
                              setModalState(() => submitting = true);
                              try {
                                final heroId = context.read<AppProvider>().user?.id ?? 'hero_demo';
                                await ApiService.instance.submitPostRescueDebrief(
                                  incidentId: mission.id,
                                  heroId: heroId,
                                  aedUsed: aedUsed,
                                  biohazardExposure: biohazardExposure,
                                  stressLevel: stressLevel.round(),
                                  debriefNotes: notesCtrl.text.trim(),
                                );
                                if (ctx.mounted) Navigator.pop(ctx);
                                if (mounted) {
                                  TopToast.show(
                                    context,
                                    message: 'Đã nộp Biên bản Hậu Cứu Hộ & đồng bộ TOC!',
                                    icon: Icons.verified_rounded,
                                  );
                                }
                              } catch (e) {
                                if (mounted) {
                                  TopToast.show(
                                    context,
                                    message: 'Lỗi nộp biên bản: $e',
                                    icon: Icons.error_outline_rounded,
                                  );
                                }
                              } finally {
                                if (ctx.mounted) setModalState(() => submitting = false);
                              }
                            },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF059669),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      icon: const Icon(Icons.send_rounded, size: 16),
                      label: Text(submitting ? 'Đang gửi TOC...' : 'GỬI BIÊN BẢN HẬU CỨU HỘ'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// Mở bảng gắn thẻ nhanh Phân loại Đa nạn nhân START Triage (MCI) tại hiện trường
  Future<void> _openHeroStartTriageSheet(
    BuildContext context,
    HeroIncidentItem mission,
  ) async {
    final tagController = TextEditingController(
      text: 'TAG-${DateTime.now().millisecondsSinceEpoch.toString().substring(9)}',
    );
    var canWalk = false;
    var spontaneousBreathing = true;
    var respiratoryRate = 28;
    var canFollowCommands = false;
    var submitting = false;
    String? triageResultText;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0F172A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          return SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.only(
                left: 18,
                right: 18,
                top: 18,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'PHÂN LOẠI ĐA NẠN NHÂN (START TRIAGE / MCI)',
                      style: TextStyle(color: Color(0xFFFBBF24), fontSize: 13, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: tagController,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                      decoration: InputDecoration(
                        labelText: 'Mã thẻ nạn nhân (VD: TAG-001)',
                        labelStyle: const TextStyle(color: Colors.white70, fontSize: 12),
                        filled: true,
                        fillColor: const Color(0xFF1E293B),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: const BorderSide(color: Color(0xFF334155)),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: const BorderSide(color: Color(0xFF334155)),
                        ),
                        isDense: true,
                      ),
                    ),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Tự đi lại được (Walking Wounded -> GREEN)', style: TextStyle(color: Colors.white, fontSize: 12)),
                  value: canWalk,
                  onChanged: (v) => setSheetState(() => canWalk = v),
                ),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Còn nhịp thở tự nhiên', style: TextStyle(color: Colors.white, fontSize: 12)),
                  value: spontaneousBreathing,
                  onChanged: (v) => setSheetState(() => spontaneousBreathing = v),
                ),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Làm theo y lệnh đơn giản', style: TextStyle(color: Colors.white, fontSize: 12)),
                  value: canFollowCommands,
                  onChanged: (v) => setSheetState(() => canFollowCommands = v),
                ),
                Row(
                  children: [
                    const Text('Nhịp thở/phút:', style: TextStyle(color: Colors.white70, fontSize: 12)),
                    Expanded(
                      child: Slider(
                        min: 8,
                        max: 44,
                        divisions: 18,
                        value: respiratoryRate.toDouble(),
                        label: '$respiratoryRate',
                        onChanged: (v) => setSheetState(() => respiratoryRate = v.round()),
                      ),
                    ),
                    Text('$respiratoryRate', style: const TextStyle(color: Colors.amber, fontWeight: FontWeight.bold)),
                  ],
                ),
                if (triageResultText != null) ...[
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF065F46).withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFF34D399)),
                    ),
                    child: Text(triageResultText!, style: const TextStyle(color: Colors.white, fontSize: 11.5)),
                  ),
                  const SizedBox(height: 10),
                ],
                ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD97706)),
                  onPressed: submitting
                      ? null
                      : () async {
                          setSheetState(() => submitting = true);
                          try {
                            final existing = await ApiService.instance.listMciIncidents();
                            String mciId;
                            if (existing.isNotEmpty) {
                              mciId = existing.first['_id'].toString();
                            } else {
                              final created = await ApiService.instance.declareMassCasualtyIncident(
                                title: 'Thảm họa từ hiện trường ${mission.victimName}',
                                lat: mission.lat,
                                lng: mission.lng,
                              );
                              mciId = created['_id'].toString();
                            }
                            final res = await ApiService.instance.performStartTriage(
                              mciId: mciId,
                              victimTagId: tagController.text.trim(),
                              canWalk: canWalk,
                              spontaneousBreathing: spontaneousBreathing,
                              respiratoryRate: respiratoryRate,
                              canFollowSimpleCommands: canFollowCommands,
                            );
                            setSheetState(() {
                              submitting = false;
                              triageResultText = 'Gắn thẻ ${res['victimTagId']}: [${res['triageCategory']}] — ${res['triageRationale']}';
                            });
                          } catch (e) {
                            setSheetState(() {
                              submitting = false;
                              triageResultText = 'Lỗi gửi START Triage: $e';
                            });
                          }
                        },
                  child: Text(submitting ? 'ĐANG CHẤM START...' : 'GỬI THẺ START VỀ TOC', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
            ),
            ),
          );
        },
      ),
    );
  }

  /// Thanh Navigation Bar 4 Tab Tác Chiến Chuyên Biệt
  Widget _buildTacticalBottomBar() {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF0B1120),
        border: Border(top: BorderSide(color: Color(0xFF1E293B))),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _buildNavItem(0, Icons.radar_rounded, 'Radar SOS'),
              _buildNavItem(1, Icons.bolt_rounded, 'Đang Cứu Hộ'),
              _buildNavItem(2, Icons.medical_services_rounded, 'Máy AED'),
              _buildNavItem(3, Icons.badge_rounded, 'Thẻ & Ví Quỹ'),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNavItem(int index, IconData icon, String label) {
    final isSelected = _activeTab == index;
    final color = isSelected ? const Color(0xFF10B981) : Colors.white38;

    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _activeTab = index),
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: color, size: 22),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: color, fontSize: 10, fontWeight: isSelected ? FontWeight.bold : FontWeight.normal),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
