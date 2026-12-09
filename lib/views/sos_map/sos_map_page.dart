import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_strings.dart';
import '../../core/constants.dart';
import '../../core/maptiler_tile_provider.dart';
import '../../core/providers/app_provider.dart';
import '../../core/widgets/push_to_talk_button.dart';
import '../../core/widgets/top_toast.dart';
import '../../core/widgets/voice_waveform.dart';
import '../../models/rescue_incident_model.dart';
import '../../services/api_service.dart';
import '../../services/audio_note_service.dart';
import '../../services/blackbox_service.dart';
import '../../services/chat_service.dart';
import '../../services/ghost_mode_service.dart';
import '../../services/native_alarm_bridge.dart';
import '../../services/survival_siren_service.dart';
import '../../services/watch_sync_manager.dart';
import '../../services/wear_os_service.dart';
import '../emergency/emergency_ice_sheet.dart';
import '../emergency/first_aid_guide_page.dart';
import '../emergency/offline_emergency_sheet.dart';
import 'widgets/covert_sos_decoy_overlay.dart';
import 'widgets/victim_hero_safety_sheets.dart';

/// ============================================================================
/// SAFESOLO - BÀN TÁC CHIẾN CỨU NẠN THỜI GIAN THỰC (EMERGENCY WAR ROOM)
/// Phục vụ: Giám sát toàn diện người bị nạn, kết nối Hiệp sĩ & Tổng đài 115
/// Tác giả: Đoàn Minh Quân - SafeSolo Safety System
/// ============================================================================

class SosMapPage extends StatefulWidget {
  const SosMapPage({
    super.key,
    this.victimName,
    this.incident,
  });

  final String? victimName;
  final RescueIncidentModel? incident;

  @override
  State<SosMapPage> createState() => _SosMapPageState();
}

class _SosMapPageState extends State<SosMapPage> with TickerProviderStateMixin {
  late final AnimationController _blink = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 800),
  )..repeat(reverse: true);

  late final AnimationController _radarWave = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2000),
  )..repeat();

  GoogleMapController? _mapController;
  Timer? _elapsedTicker;
  Timer? _backendSyncTicker;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;
  bool _isOffline = false;
  int _elapsedSeconds = 0;
  Map<String, dynamic>? _realNearbyAed;
  bool _aedLookupDone = false;
  double? _lastSentVictimLat;
  double? _lastSentVictimLng;
  bool _verifyingHandshake = false;
  bool _covertDecoyActive = false;
  String? _joinedChatRoomId;
  AppProvider? _appProviderRef;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _appProviderRef = context.read<AppProvider>();
  }

  final SurvivalSirenService _sirenService = SurvivalSirenService.instance;

  final List<_EmergencyMessage> _messages = [];
  RecordedAudioNote? _voiceNote;
  final TextEditingController _chatController = TextEditingController();

  @override
  void initState() {
    super.initState();
    NativeAlarmBridge.instance.setEmergencyLockScreenMode(true);
    // Khởi tạo tin nhắn hệ thống thực tế
    _messages.add(
      _EmergencyMessage(
        author: 'Hệ thống SafeSolo',
        text: '🚨 Báo động khẩn cấp đã kích hoạt. Hệ thống đang phát cảnh báo tới Người bảo hộ và quét Hiệp sĩ đang trực gần bạn.',
        system: true,
      ),
    );

    // Đồng hồ đếm thời gian thật từ T+00:00
    _elapsedTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(() => _elapsedSeconds++);
      }
    });

    // Định kỳ đồng bộ trạng thái sự cố + đẩy GPS sống của nạn nhân lên server mỗi 6 giây
    _backendSyncTicker = Timer.periodic(const Duration(seconds: 6), (_) {
      if (mounted) {
        context.read<AppProvider>().syncActiveIncidentFromBackend();
        unawaited(_pushVictimLiveGpsIfMoved());
      }
    });

    if (!WatchSyncManager.kIsTesting) {
      ChatService.instance.addMessageListener(_onIncomingChatMessage);
      _connectivitySub = Connectivity().onConnectivityChanged.listen((results) {
        final offline = results.isEmpty || results.every((r) => r == ConnectivityResult.none);
        if (mounted && offline != _isOffline) {
          setState(() => _isOffline = offline);
        }
      });
    }

    WidgetsBinding.instance.addPostFrameCallback((_) => _initRealIncidentContext());
  }

  void _onIncomingChatMessage(Map<String, dynamic> msg) {
    if (!mounted) return;
    final roomId = (msg['roomId'] ?? '').toString();
    if (_joinedChatRoomId != null && roomId.isNotEmpty && roomId != _joinedChatRoomId) {
      return;
    }
    final provider = context.read<AppProvider>();
    final senderId = (msg['senderId'] ?? '').toString();
    if (senderId.isNotEmpty && senderId == provider.user?.id) {
      return; // đã append cục bộ khi gửi
    }
    final senderName = (msg['senderName'] ??
            (msg['sender'] is Map ? msg['sender']['fullName'] : null) ??
            'Hiệp sĩ / Người thân')
        .toString();
    final content = (msg['content'] ?? '').toString();
    final type = (msg['messageType'] ?? 'TEXT').toString().toUpperCase();
    final text = content.isNotEmpty
        ? content
        : (type == 'VOICE' ? '🎤 Tin nhắn thoại hiện trường' : 'Tin nhắn khẩn cấp');
    setState(() {
      _messages.add(_EmergencyMessage(author: senderName, text: text));
    });
  }

  Future<void> _pushVictimLiveGpsIfMoved() async {
    if (!mounted || WatchSyncManager.kIsTesting || _isOffline) return;
    final provider = context.read<AppProvider>();
    final incident = provider.activeRescueIncident ?? widget.incident;
    if (incident == null ||
        !incident.isActive ||
        incident.id.startsWith('INC-') ||
        incident.id.startsWith('OFFLINE-')) {
      return;
    }
    try {
      final pos = await Geolocator.getLastKnownPosition();
      if (pos == null) return;
      if (_lastSentVictimLat != null && _lastSentVictimLng != null) {
        final movedM = Geolocator.distanceBetween(
          _lastSentVictimLat!,
          _lastSentVictimLng!,
          pos.latitude,
          pos.longitude,
        );
        if (movedM < 10) return;
      }
      _lastSentVictimLat = pos.latitude;
      _lastSentVictimLng = pos.longitude;
      await ApiService.instance.updateVictimLiveTelemetry(
        incident.id,
        lat: pos.latitude,
        lng: pos.longitude,
        accuracyMeters: pos.accuracy,
        userId: provider.user?.id,
      );
    } catch (_) {}
  }

  Future<void> _initRealIncidentContext() async {
    if (!mounted || WatchSyncManager.kIsTesting) return;
    final provider = context.read<AppProvider>();
    final incident = provider.activeRescueIncident ?? widget.incident;
    if (incident != null && !incident.id.startsWith('INC-') && !incident.id.startsWith('OFFLINE-')) {
      ChatService.instance.joinIncidentRoom(incident.id);
      if (incident.chatRoomId != null && incident.chatRoomId!.isNotEmpty) {
        _joinedChatRoomId = incident.chatRoomId;
        ChatService.instance.joinRoom(incident.chatRoomId!);
        try {
          final history = await ChatService.instance.getMessages(
            incident.chatRoomId!,
            provider.authToken,
            userId: provider.user?.id,
          );
          if (mounted && history.isNotEmpty) {
            setState(() {
              for (final item in history) {
                final sName = (item['senderName'] ??
                        (item['sender'] is Map ? item['sender']['fullName'] : null) ??
                        'Thành viên')
                    .toString();
                final content = (item['content'] ?? '').toString();
                if (content.isNotEmpty) {
                  _messages.add(_EmergencyMessage(author: sName, text: content));
                }
              }
            });
          }
        } catch (_) {}
      }
    }
    final lat = incident?.exactLat ?? provider.user?.lastKnownLocation?.lat;
    final lng = incident?.exactLng ?? provider.user?.lastKnownLocation?.lng;
    if (lat != null && lng != null && (lat != 0 || lng != 0)) {
      final aed = await ApiService.instance.getNearbyRealAed(lat, lng);
      if (mounted) {
        setState(() {
          _realNearbyAed = aed;
          _aedLookupDone = true;
        });
      }
    } else if (mounted) {
      setState(() => _aedLookupDone = true);
    }
  }

  @override
  void dispose() {
    _blink.dispose();
    _radarWave.dispose();
    _elapsedTicker?.cancel();
    _backendSyncTicker?.cancel();
    _connectivitySub?.cancel();
    ChatService.instance.removeMessageListener(_onIncomingChatMessage);
    _chatController.dispose();
    // Nhóm 29: KHÔNG tắt còi hú khi thu nhỏ về Home nếu ca SOS vẫn đang hoạt động!
    final stillActive = _appProviderRef?.activeRescueIncident?.isActive ?? false;
    if (!stillActive) {
      _sirenService.stopAll();
      NativeAlarmBridge.instance.setEmergencyLockScreenMode(false);
    }
    super.dispose();
  }

  AppStrings _strings(BuildContext context) =>
      AppStrings(context.read<AppProvider>().language);

  String _formatElapsed(int seconds) {
    final m = (seconds ~/ 60).toString().padLeft(2, '0');
    final s = (seconds % 60).toString().padLeft(2, '0');
    return 'T+$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final appProvider = context.watch<AppProvider>();
    final user = appProvider.user;
    final strings = _strings(context);

    // Lấy thông tin sự cố hiện tại (ưu tiên từ state provider, rồi đến widget param)
    final incident = appProvider.activeRescueIncident ?? widget.incident;

    final displayName = widget.victimName ??
        (user?.fullName.isNotEmpty == true ? user!.fullName : 'Nạn nhân (Bạn)');

    final double? realLat = (incident?.exactLat != null && incident!.exactLat != 0)
        ? incident.exactLat
        : user?.lastKnownLocation?.lat;
    final double? realLng = (incident?.exactLng != null && incident!.exactLng != 0)
        ? incident.exactLng
        : user?.lastKnownLocation?.lng;
    final bool hasRealGps = realLat != null && realLng != null && (realLat != 0 || realLng != 0);
    // Nếu chưa có GPS thật chỉ dùng tâm bản đồ Việt Nam để hiển thị nền bản đồ (không báo là tọa độ nạn nhân)
    final victim = LatLng(realLat ?? 10.7769, realLng ?? 106.7009);

    // Chỉ hiển thị Marker Hiệp sĩ khi có tọa độ telemetry thật từ Backend (HERO_LOCATION_UPDATE)
    final double? liveHeroLat = appProvider.liveHeroLat;
    final double? liveHeroLng = appProvider.liveHeroLng;
    final LatLng? heroLocation =
        (liveHeroLat != null && liveHeroLng != null) ? LatLng(liveHeroLat, liveHeroLng) : null;

    // Chỉ hiển thị Marker Tủ AED khi Backend trả về tủ đăng ký thật gần nhất
    LatLng? aedLocation;
    if (_realNearbyAed != null) {
      final aLat = (_realNearbyAed!['lat'] ?? _realNearbyAed!['latitude'] ?? (_realNearbyAed!['location'] is Map ? _realNearbyAed!['location']['lat'] : null)) as num?;
      final aLng = (_realNearbyAed!['lng'] ?? _realNearbyAed!['longitude'] ?? (_realNearbyAed!['location'] is Map ? _realNearbyAed!['location']['lng'] : null)) as num?;
      if (aLat != null && aLng != null) {
        aedLocation = LatLng(aLat.toDouble(), aLng.toDouble());
      }
    }

    final batteryPercent = incident?.batteryLevel ??
        (WearOsService.instance.isPaired && WearOsService.instance.battery > 0
            ? WearOsService.instance.battery
            : 100);

    return Scaffold(
      backgroundColor: const Color(0xFF0A0F1D),
      body: Stack(
        children: [
          SafeArea(
            child: Column(
              children: [
                // 1. BANNER CHỈ HUY KHẨN CẤP ĐA TẦNG (TACTICAL MISSION HEADER)
                _buildMissionHeader(
              context,
              strings: strings,
              displayName: displayName,
              incident: incident,
              batteryPercent: batteryPercent,
              hasRealGps: hasRealGps,
            ),

            // 1.1 BANNER CHỈ ĐƯỜNG TỦ SỐC TIM AED THẬT (CHỈ HIỆN KHI CÓ TỦ ĐĂNG KÝ THẬT)
            _buildAedProximityBanner(context, aedLocation: aedLocation),

            // 2. BẢN ĐỒ TÁC CHIẾN TƯƠNG TÁC CAO & CÔNG CỤ SINH TỒN
            Expanded(
              child: Stack(
                children: [
                  GoogleMap(
                    initialCameraPosition: CameraPosition(
                      target: victim,
                      zoom: hasRealGps ? 15.5 : 13.0,
                    ),
                    onMapCreated: (ctrl) => _mapController = ctrl,
                    mapToolbarEnabled: false,
                    myLocationButtonEnabled: false,
                    myLocationEnabled: true,
                    compassEnabled: true,
                    tileOverlays: AppConstants.hasMapTiler
                        ? {
                            TileOverlay(
                              tileOverlayId: const TileOverlayId('maptiler_sos'),
                              tileProvider: MapTilerTileProvider(),
                              transparency: 0.05,
                              zIndex: 1,
                            ),
                          }
                        : {},
                    markers: {
                      if (hasRealGps)
                        Marker(
                          markerId: const MarkerId('victim'),
                          position: victim,
                          infoWindow: InfoWindow(
                            title: 'Vị trí nạn nhân ($displayName)',
                            snippet: '${victim.latitude.toStringAsFixed(5)}, ${victim.longitude.toStringAsFixed(5)}',
                          ),
                          icon: BitmapDescriptor.defaultMarkerWithHue(
                            BitmapDescriptor.hueRed,
                          ),
                        ),
                      if (heroLocation != null)
                        Marker(
                          markerId: const MarkerId('hero'),
                          position: heroLocation,
                          infoWindow: InfoWindow(
                            title: incident?.assignedVolunteerName ?? 'Hiệp sĩ đang tiếp cận',
                            snippet: incident?.heroEtaMinutes != null
                                ? 'ETA ~${incident!.heroEtaMinutes} phút'
                                : 'Đang di chuyển tới hiện trường',
                          ),
                          icon: BitmapDescriptor.defaultMarkerWithHue(
                            BitmapDescriptor.hueAzure,
                          ),
                        ),
                      if (aedLocation != null)
                        Marker(
                          markerId: const MarkerId('aed_point'),
                          position: aedLocation,
                          infoWindow: InfoWindow(
                            title: '${_realNearbyAed?['name'] ?? 'Tủ sốc tim AED đã đăng ký'}',
                            snippet: '${_realNearbyAed?['address'] ?? 'SafePoint 24/7'}',
                          ),
                          icon: BitmapDescriptor.defaultMarkerWithHue(
                            BitmapDescriptor.hueGreen,
                          ),
                        ),
                    },
                    polylines: {
                      if (hasRealGps && heroLocation != null)
                        Polyline(
                          polylineId: const PolylineId('hero_route'),
                          points: [heroLocation, victim],
                          color: const Color(0xFF38BDF8),
                          width: 5,
                          patterns: [
                            PatternItem.dash(20),
                            PatternItem.gap(10),
                          ],
                        ),
                    },
                    circles: {
                      Circle(
                        circleId: const CircleId('radar_inner'),
                        center: victim,
                        radius: 70,
                        fillColor: const Color(0xFFEF4444).withValues(alpha: 0.35),
                        strokeColor: const Color(0xFFEF4444),
                        strokeWidth: 2,
                      ),
                      Circle(
                        circleId: const CircleId('radar_outer'),
                        center: victim,
                        radius: 200,
                        fillColor: const Color(0xFFEF4444).withValues(alpha: 0.1),
                        strokeColor: const Color(0xFFEF4444).withValues(alpha: 0.4),
                        strokeWidth: 1,
                      ),
                    },
                  ),

                  // Nút định tâm vị trí (Recenter Button)
                  Positioned(
                    top: 16,
                    right: 16,
                    child: FloatingActionButton.small(
                      heroTag: 'recenter_map',
                      backgroundColor: const Color(0xFF1E293B),
                      foregroundColor: Colors.white,
                      onPressed: () {
                        _mapController?.animateCamera(
                          CameraUpdate.newLatLngZoom(victim, 16.0),
                        );
                      },
                      child: const Icon(Icons.my_location_rounded),
                    ),
                  ),

                  // Thanh Công Cụ Sinh Tồn 1-Chạm Nổi (Floating Survival Action Bar)
                  Positioned(
                    top: 16,
                    left: 16,
                    child: _buildFloatingSurvivalTools(context, incident: incident),
                  ),

                  // 3. BOTTOM SHEET TIẾN TRÌNH CỨU NẠN & KÊNH TÁC CHIẾN
                  DraggableScrollableSheet(
                    initialChildSize: 0.40,
                    minChildSize: 0.22,
                    maxChildSize: 0.88,
                    builder: (sheetContext, scrollController) {
                      return _buildTacticalCockpit(
                        sheetContext,
                        scrollController,
                        strings: strings,
                        incident: incident,
                        displayName: displayName,
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
          if (_covertDecoyActive)
            CovertSosDecoyOverlay(
              onExitDecoy: () => setState(() => _covertDecoyActive = false),
            ),
        ],
      ),
    );
  }

  /// 1. Header Chỉ Huy Tác Chiến Đa Tầng
  Widget _buildMissionHeader(
    BuildContext context, {
    required AppStrings strings,
    required String displayName,
    required RescueIncidentModel? incident,
    required int batteryPercent,
    bool hasRealGps = true,
  }) {
    return FadeTransition(
      opacity: Tween(begin: 0.75, end: 1.0).animate(_blink),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFFDC2626), Color(0xFF991B1B)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.red.withValues(alpha: 0.4),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          children: [
            Row(
              children: [
                // Pulse Siren Icon
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.2),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.emergency_rounded,
                    color: Colors.white,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              displayName,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          // Timer T+00:00
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.35),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              _formatElapsed(_elapsedSeconds),
                              style: const TextStyle(
                                color: Colors.amberAccent,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          const Icon(Icons.bolt_rounded, color: Colors.amberAccent, size: 14),
                          const SizedBox(width: 2),
                          Expanded(
                            child: Text(
                              hasRealGps
                                  ? 'Pin $batteryPercent% · Đã đồng bộ vị trí GPS thật · Đồng bộ 6s/lần'
                                  : 'Pin $batteryPercent% · Chưa có GPS (hãy bật Định vị hoặc gọi 115)',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.9),
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                // Nút Mở Thẻ Y Tế I.C.E
                IconButton(
                  tooltip: 'Thẻ Y tế Sinh tồn I.C.E & SBAR',
                  icon: const Icon(Icons.medical_information_rounded, color: Colors.white),
                  onPressed: () => EmergencyIceSheet.show(context, incident: incident),
                ),

                // Nút Đóng / Thoát
                IconButton(
                  tooltip: 'Đóng Bàn tác chiến',
                  icon: const Icon(Icons.close_rounded, color: Colors.white),
                  onPressed: () => _handleSafeExitPrompt(context),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// 1.1 Banner Chỉ Đường Tủ Sốc Tim AED Thật (chỉ hiển thị tủ thật từ Backend, không bịa tọa độ/mã mở)
  Widget _buildAedProximityBanner(BuildContext context, {required LatLng? aedLocation}) {
    if (aedLocation == null || _realNearbyAed == null) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: const BoxDecoration(
          color: Color(0xFF1E293B),
          border: Border(bottom: BorderSide(color: Colors.white12)),
        ),
        child: Row(
          children: [
            const Icon(Icons.info_outline_rounded, color: Color(0xFF94A3B8), size: 16),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _aedLookupDone
                    ? 'Chưa có tủ sốc tim AED đăng ký gần vị trí này · Gọi 115 ngay nếu nạn nhân ngừng tim.'
                    : 'Đang tra cứu điểm sơ cứu SafePoint / AED thật gần bạn...',
                style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 11.5),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      );
    }

    final aedName = '${_realNearbyAed?['name'] ?? 'Tủ sốc tim AED gần nhất'}';
    final aedPin = '${_realNearbyAed?['accessCode'] ?? _realNearbyAed?['unlockCode'] ?? ''}'.trim();
    final distM = (_realNearbyAed?['distanceMeters'] as num?)?.round();
    final subLine = distM != null
        ? 'Cách ${distM}m · ${_realNearbyAed?['address'] ?? 'SafePoint 24/7'}'
        : '${_realNearbyAed?['address'] ?? 'Điểm sơ cứu SafePoint đã xác thực'}';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF064E3B), // Emerald 900
        border: Border(
          bottom: BorderSide(
            color: const Color(0xFF10B981).withValues(alpha: 0.5),
            width: 1.2,
          ),
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: const Color(0xFF10B981),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(Icons.flash_on_rounded, color: Colors.white, size: 18),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        aedName.toUpperCase(),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.3,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (aedPin.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(
                          color: Colors.amber.withValues(alpha: 0.25),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: Colors.amber, width: 0.8),
                        ),
                        child: Text(
                          'MÃ MỞ: $aedPin',
                          style: const TextStyle(
                            color: Colors.amberAccent,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 1),
                Text(
                  subLine,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.85),
                    fontSize: 11,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF10B981),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              visualDensity: VisualDensity.compact,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            icon: const Icon(Icons.directions_walk_rounded, size: 14),
            label: const Text(
              'Chỉ đường',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
            ),
            onPressed: () {
              final url = Uri.parse(
                'https://www.google.com/maps/dir/?api=1&destination=${aedLocation.latitude},${aedLocation.longitude}&travelmode=walking',
              );
              launchUrl(url, mode: LaunchMode.externalApplication);
            },
          ),
        ],
      ),
    );
  }

  /// 2. Thanh Công Cụ Sinh Tồn Nổi 1-Chạm (Quick Survival Bar)
  Widget _buildFloatingSurvivalTools(BuildContext context, {required RescueIncidentModel? incident}) {
    return ValueListenableBuilder<bool>(
      valueListenable: _sirenService.sirenActiveNotifier,
      builder: (context, isSirenOn, _) {
        return Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: const Color(0xFF0F172A).withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white12),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.4),
                blurRadius: 10,
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Nút 1: Gọi 115 Trực tiếp
              _QuickActionCircleButton(
                icon: Icons.phone_in_talk_rounded,
                color: const Color(0xFFEF4444),
                tooltip: 'Gọi Cấp cứu 115',
                onTap: () => launchUrl(Uri.parse('tel:115')),
              ),
              const SizedBox(height: 8),

              // Nút 2: Còi Hú & Chớp Đèn Morse SOS
              _QuickActionCircleButton(
                icon: isSirenOn ? Icons.volume_up_rounded : Icons.campaign_rounded,
                color: isSirenOn ? Colors.amber : const Color(0xFF38BDF8),
                tooltip: isSirenOn ? 'Tắt Còi Sinh Tồn' : 'Bật Còi Hú & Chớp Đèn SOS',
                onTap: () {
                  _sirenService.toggleSiren();
                  _sirenService.toggleStrobe();
                  TopToast.show(
                    context,
                    message: isSirenOn
                        ? 'Đã tắt còi hú và đèn flash sinh tồn.'
                        : '🚨 ĐÃ BẬT CÒI HÚ & CHỚP ĐÈN SINH TỒN ĐỊNH VỊ NẠN NHÂN!',
                    icon: Icons.notifications_active_rounded,
                  );
                },
              ),
              const SizedBox(height: 8),

              // Nút 3: Loa Báo Động Quần Chúng Cứu Trợ (Bystander Broadcast)
              ValueListenableBuilder<bool>(
                valueListenable: _sirenService.bystanderVoiceNotifier,
                builder: (context, isVoiceOn, _) {
                  return _QuickActionCircleButton(
                    icon: isVoiceOn ? Icons.record_voice_over_rounded : Icons.voice_over_off_rounded,
                    color: isVoiceOn ? const Color(0xFFF43F5E) : const Color(0xFF64748B),
                    tooltip: isVoiceOn ? 'Tắt Loa Cứu Viện Quần Chúng' : 'Bật Loa Cứu Viện Quần Chúng (Song ngữ)',
                    onTap: () {
                      _sirenService.toggleBystanderBroadcast();
                      TopToast.show(
                        context,
                        message: _sirenService.bystanderVoiceNotifier.value
                            ? '📢 ĐÃ BẬT LOA BÁO ĐỘNG QUẦN CHÚNG XUNG QUANH HỖ TRỢ CẤP CỨU!'
                            : 'Đã tắt phát loa cứu viện quần chúng.',
                        icon: Icons.record_voice_over_rounded,
                      );
                    },
                  );
                },
              ),
              const SizedBox(height: 8),

              // Nút 4: Cẩm Nang Ép Tim CPR & Đột Quỵ FAST
              _QuickActionCircleButton(
                icon: Icons.favorite_rounded,
                color: const Color(0xFF10B981),
                tooltip: 'Sơ cứu CPR & FAST Metronome',
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute<void>(builder: (_) => const FirstAidGuidePage()),
                  );
                },
              ),
              const SizedBox(height: 8),

              // Nhóm 31: Nút Ngụy trang SOS Im lặng (Covert Decoy Mode)
              _QuickActionCircleButton(
                key: const Key('sos_covert_decoy_btn'),
                icon: Icons.visibility_off_rounded,
                color: const Color(0xFFF59E0B),
                tooltip: 'Ngụy trang Im lặng (Màn hình Ghi chú, tắt còi, giữ GPS & Hộp đen)',
                onTap: () {
                  unawaited(_sirenService.stopAll());
                  setState(() => _covertDecoyActive = true);
                },
              ),
              const SizedBox(height: 8),

              // Nút 5: Thẻ Y Tế I.C.E
              _QuickActionCircleButton(
                icon: Icons.badge_rounded,
                color: const Color(0xFFA855F7),
                tooltip: 'Mở Thẻ Y tế I.C.E & SBAR QR',
                onTap: () => EmergencyIceSheet.show(context, incident: incident),
              ),
            ],
          ),
        );
      },
    );
  }

  /// 3. Bàn Tác Chiến Dưới Cùng (Cockpit & Chat)
  Widget _buildTacticalCockpit(
    BuildContext sheetContext,
    ScrollController scrollController, {
    required AppStrings strings,
    required RescueIncidentModel? incident,
    required String displayName,
  }) {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF0F172A),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: [
          BoxShadow(
            color: Colors.black54,
            blurRadius: 20,
            offset: Offset(0, -4),
          ),
        ],
      ),
      child: ListView(
        controller: scrollController,
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
        children: [
          // Drag handle
          Center(
            child: Container(
              width: 48,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
          const SizedBox(height: 14),

          // TIẾN TRÌNH CỨU NẠN ĐA TẦNG (4-STAGE LIFECYCLE STEPPER)
          _buildDispatchStepper(incident),

          const SizedBox(height: 16),

          if (_isOffline) ...[
            Container(
              key: const Key('sos_offline_fallback_banner'),
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF59E0B).withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFF59E0B)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.wifi_off_rounded, color: Color(0xFFFBBF24), size: 20),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Mất Internet — Dùng SMS GPS ngoại tuyến & phát sóng BLE Mesh ngay!',
                      style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                  ),
                  TextButton(
                    onPressed: () => OfflineEmergencySheet.show(context),
                    child: const Text('MỞ NGAY', style: TextStyle(color: Color(0xFFFBBF24), fontWeight: FontWeight.w900)),
                  ),
                ],
              ),
            ),
          ],

          // THÔNG TIN HIỆP SĨ TIẾP CẬN (HERO STATUS CARD + HANDSHAKE 4 SỐ + TỔ 2 HIỆP SĨ)
          _buildHeroDispatchCard(incident),

          const SizedBox(height: 10),

          // Nhóm 66: HUD Đa kênh phát SOS, Xác nhận Người thân & Bản tin SBAR 115
          _buildOmnichannelAndGuardianHud(incident),

          const SizedBox(height: 12),

          // NÚT LỚN "TÔI ĐÃ AN TOÀN" (SAFE RESOLUTION BUTTON)
          _buildSafeResolveButton(sheetContext),

          const SizedBox(height: 20),
          const Divider(color: Colors.white12, height: 1),
          const SizedBox(height: 16),

          // KÊNH GIAO TIẾP TÁC CHIẾN & BỘ ĐÀM PTT
          Row(
            children: [
              const Icon(Icons.forum_rounded, color: Color(0xFF38BDF8), size: 18),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'KÊNH THÔNG TIN TÁC CHIẾN (WAR ROOM)',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.5,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              TextButton.icon(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.wifi_off_rounded, size: 14, color: Colors.amber),
                label: const Text('SMS Dự phòng', style: TextStyle(color: Colors.amber, fontSize: 12)),
                onPressed: () => OfflineEmergencySheet.show(context),
              ),
            ],
          ),

          const SizedBox(height: 10),

          // Danh sách tin nhắn khẩn cấp
          for (final msg in _messages) ...[
            _EmergencyMessageTile(item: msg),
            const SizedBox(height: 8),
          ],

          const SizedBox(height: 12),

          // Hộp Voice Note PTT rảnh tay
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF1E293B),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white10),
            ),
            child: Row(
              children: [
                const Icon(Icons.mic_rounded, color: Color(0xFF38BDF8)),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Giữ nút Bộ đàm để gửi voice note âm thanh hiện trường tới người thân và Hiệp sĩ:',
                    style: TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                ),
                const SizedBox(width: 8),
                PushToTalkButton(
                  size: PushToTalkSize.medium,
                  onSend: (note) {
                    setState(() {
                      _voiceNote = note;
                      _messages.add(
                        _EmergencyMessage(
                          author: 'Bạn (Nạn nhân)',
                          text: '🎤 Đã gửi ghi âm hiện trường (${note.durationSeconds}s)',
                          voiceSeconds: note.durationSeconds,
                        ),
                      );
                    });
                    // Nhóm 29: Tải thật file voice note lên War Room Chat để Hiệp sĩ & Người thân nghe trực tiếp!
                    final provider = context.read<AppProvider>();
                    final roomId = _joinedChatRoomId ?? provider.activeRescueIncident?.chatRoomId;
                    if (roomId != null && roomId.isNotEmpty && note.path.isNotEmpty) {
                      unawaited(
                        ChatService.instance
                            .uploadVoice(
                              roomId: roomId,
                              filePath: note.path,
                              durationSeconds: note.durationSeconds,
                              token: provider.authToken,
                              userId: provider.user?.id,
                            )
                            .catchError((_) => <String, dynamic>{}),
                      );
                    }
                  },
                ),
              ],
            ),
          ),

          if (_voiceNote != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFF0284C7).withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFF0284C7).withValues(alpha: 0.4)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.graphic_eq_rounded, color: Color(0xFF38BDF8)),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: VoiceWaveform(
                      bars: 26,
                      progress: 0.45,
                      height: 20,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '${_voiceNote!.durationSeconds}s',
                    style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 12),

          // Ô nhập tin nhắn nhanh
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _chatController,
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    hintText: 'Nhắn tình trạng cho Hiệp sĩ & Người thân...',
                    hintStyle: const TextStyle(color: Colors.white38, fontSize: 13),
                    filled: true,
                    fillColor: const Color(0xFF1E293B),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                style: IconButton.styleFrom(
                  backgroundColor: const Color(0xFF38BDF8),
                  foregroundColor: const Color(0xFF0F172A),
                ),
                icon: const Icon(Icons.send_rounded),
                onPressed: () {
                  final text = _chatController.text.trim();
                  if (text.isEmpty) return;
                  final provider = context.read<AppProvider>();
                  final activeInc = provider.activeRescueIncident ?? widget.incident;
                  if (activeInc?.chatRoomId != null && activeInc!.chatRoomId!.isNotEmpty) {
                    ChatService.instance.sendMessageSocket(activeInc.chatRoomId!, 'TEXT', text);
                  } else {
                    unawaited(
                      provider.reportDeviceSignal(
                        signalType: 'WAR_ROOM_NOTE',
                        payload: {
                          'incidentId': activeInc?.id,
                          'message': text,
                          'sentAt': DateTime.now().toIso8601String(),
                        },
                      ).catchError((_) {}),
                    );
                  }
                  setState(() {
                    _messages.add(
                      _EmergencyMessage(
                        author: 'Bạn (Nạn nhân)',
                        text: text,
                      ),
                    );
                    _chatController.clear();
                  });
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Tiến trình cứu nạn 4 bước chuẩn
  Widget _buildDispatchStepper(RescueIncidentModel? incident) {
    int currentStep = 1; // 0: Alerted, 1: Dispatching, 2: En Route, 3: On Scene
    if (incident != null) {
      if (incident.status == RescueIncidentStatus.onScene ||
          incident.status == RescueIncidentStatus.handedOver115) {
        currentStep = 3;
      } else if (incident.status == RescueIncidentStatus.enRoute ||
          incident.status == RescueIncidentStatus.accepted) {
        currentStep = 2;
      } else if (incident.status == RescueIncidentStatus.dispatchingR1 ||
          incident.status == RescueIncidentStatus.dispatchingR2) {
        currentStep = 1;
      } else {
        currentStep = 0;
      }
    }

    final steps = [
      '1. Phát lệnh',
      '2. Quét Hiệp sĩ',
      '3. Đang tiếp cận',
      '4. Sơ cứu / 115',
    ];

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  incident?.statusTitleVi ?? 'ĐANG ĐIỀU PHỐI HIỆP SĨ CỨU TRỢ',
                  style: TextStyle(
                    color: incident?.statusColor ?? const Color(0xFFEF4444),
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.radar_rounded, color: Color(0xFF38BDF8), size: 16),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (int i = 0; i < steps.length; i++) ...[
                Expanded(
                  child: Column(
                    children: [
                      Container(
                        width: double.infinity,
                        height: 4,
                        decoration: BoxDecoration(
                          color: i <= currentStep
                              ? const Color(0xFF10B981)
                              : Colors.white12,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        steps[i],
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: i <= currentStep ? Colors.white : Colors.white38,
                          fontSize: 10,
                          fontWeight: i == currentStep ? FontWeight.bold : FontWeight.normal,
                        ),
                      ),
                    ],
                  ),
                ),
                if (i < steps.length - 1) const SizedBox(width: 4),
              ],
            ],
          ),
        ],
      ),
    );
  }

  /// Nhóm 66: Thẻ HUD Đa kênh phát SOS + Xác nhận Người thân + Nút Bản tin SBAR 115
  Widget _buildOmnichannelAndGuardianHud(RescueIncidentModel? incident) {
    final provider = context.watch<AppProvider>();
    final channels = provider.activeSosChannels;
    final ackStatus = provider.activeSosGuardianAckStatus.toUpperCase();
    final step = provider.activeSosEscalationStep;
    final responses = provider.activeSosGuardianResponses;
    final latestName = responses.isNotEmpty
        ? (responses.last['guardianName']?.toString().trim() ?? '')
        : '';

    IconData ackIcon = Icons.schedule_rounded;
    Color ackColor = const Color(0xFFF59E0B);
    String ackText = 'Đang chờ người thân xác nhận · Bước $step/3';
    if (ackStatus == 'ACK_CALLING') {
      ackIcon = Icons.phone_in_talk_rounded;
      ackColor = const Color(0xFF38BDF8);
      ackText = latestName.isNotEmpty ? '$latestName đang gọi cho bạn' : 'Người thân đang gọi cho bạn';
    } else if (ackStatus == 'ACK_EN_ROUTE') {
      ackIcon = Icons.directions_run_rounded;
      ackColor = const Color(0xFF10B981);
      ackText = latestName.isNotEmpty ? '$latestName đang tới hỗ trợ' : 'Người thân đang tới hỗ trợ';
    } else if (ackStatus == 'ACK_NEED_115') {
      ackIcon = Icons.local_hospital_rounded;
      ackColor = const Color(0xFFF43F5E);
      ackText = latestName.isNotEmpty ? '$latestName đã báo Cấp cứu 115' : 'Người thân đã báo Cấp cứu 115';
    } else if (ackStatus == 'ACK_SAFE') {
      ackIcon = Icons.verified_rounded;
      ackColor = const Color(0xFF10B981);
      ackText = 'Người thân đã xác nhận nhận tin';
    }

    String shortChannelName(String raw) {
      final lower = raw.toLowerCase();
      if (lower.contains('realtime')) return 'App';
      if (lower.contains('chat')) return 'Chat 1-1';
      if (lower.contains('fcm')) return 'FCM';
      if (lower.contains('telegram')) return 'Telegram';
      if (lower.contains('gmail') || lower.contains('email')) return 'Gmail';
      if (lower.contains('sms')) return 'SMS';
      return raw;
    }

    final displayChannels = channels.where((c) {
      final n = (c['name'] ?? '').toString().toLowerCase();
      return !n.contains('zalo') && !n.contains('voice auto');
    }).toList();

    return Container(
      key: const Key('sos_omnichannel_hud'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A).withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: ackColor.withValues(alpha: 0.55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(ackIcon, size: 17, color: ackColor),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  ackText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: ackColor,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              SizedBox(
                height: 36,
                child: OutlinedButton.icon(
                  key: const Key('sos_open_sbar_btn'),
                  onPressed: () => _openSbar115Sheet(incident),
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
          if (displayChannels.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: displayChannels.map((ch) {
                final st = (ch['status'] ?? '').toString().toUpperCase();
                final ok = st == 'DELIVERED' || st == 'SENT' || st == 'QUEUED';
                final fallback = st.contains('FALLBACK') || st == 'UNCONFIGURED' || st == 'NO_TOKEN';
                final chipColor = ok
                    ? const Color(0xFF10B981)
                    : (fallback ? const Color(0xFFF59E0B) : const Color(0xFF94A3B8));
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: chipColor.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: chipColor.withValues(alpha: 0.55)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        ok
                            ? Icons.check_circle_rounded
                            : (fallback ? Icons.schedule_rounded : Icons.info_outline_rounded),
                        size: 13,
                        color: chipColor,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        shortChannelName((ch['name'] ?? '').toString()),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _openSbar115Sheet(RescueIncidentModel? incident) async {
    final provider = context.read<AppProvider>();
    final sbar = await provider.fetchActiveIncidentSbarBrief(
      incidentId: incident?.id,
      audience: '115',
    );
    if (!mounted) return;
    final radioScript = (sbar?['radioScript30s'] ?? '').toString().trim();
    final fallbackText =
        'Nạn nhân: ${widget.victimName ?? provider.user?.name ?? 'Người dùng SafeSolo'} · '
        'Nhóm máu: ${incident?.bloodType ?? 'Chưa rõ'} · '
        'Dị ứng: ${(incident?.allergies.isNotEmpty ?? false) ? incident!.allergies.join(', ') : 'Chưa ghi nhận'} · '
        'Sinh hiệu Watch 5: ${WearOsService.instance.heartRate > 0 ? '${WearOsService.instance.heartRate} BPM' : 'Đang đo'}';
    final displayBody = radioScript.isNotEmpty ? radioScript : fallbackText;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0F172A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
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
                  const Icon(Icons.medical_information_rounded, color: Color(0xFFFBBF24)),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'BẢN TIN BÀN GIAO SBAR 115',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                      ),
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
                  border: Border.all(color: Colors.white12),
                ),
                child: SelectableText(
                  displayBody,
                  style: const TextStyle(color: Colors.white, fontSize: 13.5, height: 1.5),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 48,
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: displayBody));
                          TopToast.show(
                            context,
                            message: 'Đã sao chép bản tin SBAR 115',
                            icon: Icons.copy_rounded,
                          );
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Colors.white38),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        icon: const Icon(Icons.copy_rounded, size: 18),
                        label: const Text('Sao chép', style: TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: SizedBox(
                      height: 48,
                      child: ElevatedButton.icon(
                        onPressed: () => launchUrl(
                          Uri(scheme: 'tel', path: '115'),
                          mode: LaunchMode.externalApplication,
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFDC2626),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        icon: const Icon(Icons.call_rounded, size: 18),
                        label: const Text('Gọi 115 ngay', style: TextStyle(fontWeight: FontWeight.w900)),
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

  /// Thẻ thông tin Hiệp sĩ thật minh bạch + Hỗ trợ Tổ 2 Hiệp sĩ + Mã Xác Thực Tiếp Xúc 4 số
  Widget _buildHeroDispatchCard(RescueIncidentModel? incident) {
    final team = incident?.teamResponders ?? const <RescueTeamHeroCard>[];
    final hasRealHero = team.isNotEmpty ||
        (incident?.assignedVolunteerName != null && incident!.assignedVolunteerName!.trim().isNotEmpty);
    final isHazardHold = incident?.status == RescueIncidentStatus.sceneHazardHold;
    final handshakeCode = incident?.handshakeCode;
    final isVerified = incident?.handshakeVerified == true;

    final heroName = team.isNotEmpty
        ? team.first.fullName
        : (hasRealHero
            ? incident!.assignedVolunteerName!.trim()
            : 'Đang quét Hiệp sĩ đang trực gần bạn...');
    final heroPhone = team.isNotEmpty
        ? (team.first.phoneNumber ?? '').trim()
        : (hasRealHero ? (incident!.assignedVolunteerPhone ?? '').trim() : '');
    final heroSkill = team.isNotEmpty ? team.first.heroTier : (incident?.assignedVolunteerSkillTier ?? '');
    final distMeters = team.isNotEmpty ? (team.first.distanceMeters ?? incident?.heroDistanceMeters) : incident?.heroDistanceMeters;
    final etaMin = team.isNotEmpty ? (team.first.etaMinutes ?? incident?.heroEtaMinutes) : incident?.heroEtaMinutes;

    final statusSubtitle = isHazardHold
        ? '⚠️ Hiện trường có nguy cơ 3S — Hiệp sĩ đang phối hợp 113/114/115 tiếp ứng!'
        : hasRealHero
            ? (incident!.status == RescueIncidentStatus.onScene
                ? 'Hiệp sĩ đã tới hiện trường!'
                : (distMeters != null
                    ? 'Đang tiếp cận · Cách ${distMeters.round()}m${etaMin != null ? " (ETA ~$etaMin phút)" : ""}'
                    : 'Hiệp sĩ đã nhận ca cứu hộ và đang di chuyển tới bạn'))
            : 'Đã phát cảnh báo tới Người bảo hộ & đang mở rộng bán kính 1.5km → 5.0km';

    final primaryHeroId = team.isNotEmpty
        ? team.first.id
        : (incident?.assignedVolunteerId ?? '').trim();
    final primaryKycVerified = team.isEmpty || team.first.isKycVerified;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Nhóm 31 + 66: Trạng thái niêm phong & ghi liên tục Hộp đen Bằng chứng
        ValueListenableBuilder<Map<String, dynamic>?>(
          valueListenable: BlackboxService.instance.lastEvidenceStatusNotifier,
          builder: (context, bbStatus, _) {
            final sealed = bbStatus?['sealed'] == true;
            final queued = bbStatus?['queuedOffline'] == true;
            final loopActive = bbStatus?['loopActive'] == true;
            final cycleCount = (bbStatus?['cycleCount'] as num?)?.toInt() ?? 0;
            final maxCycles = (bbStatus?['maxCycles'] as num?)?.toInt() ?? 10;
            final badgeText = loopActive
                ? '● Hộp đen ghi liên tục · Chu kỳ $cycleCount/$maxCycles (HMAC-SHA256)'
                : (sealed
                    ? (queued
                        ? '● Hộp đen đã niêm phong cục bộ (sẽ đồng bộ ngay khi có mạng)'
                        : '● Hộp đen đã niêm phong HMAC-SHA256 lên Trung tâm TOC')
                    : '● Hộp đen đang sẵn sàng ghi nhận & bảo vệ bằng chứng');
            return Container(
              key: const Key('sos_blackbox_badge'),
              margin: const EdgeInsets.only(bottom: 5),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: (sealed || loopActive ? const Color(0xFF064E3B) : const Color(0xFF1E293B))
                    .withValues(alpha: 0.78),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: (sealed || loopActive ? const Color(0xFF10B981) : const Color(0xFF475569))
                      .withValues(alpha: 0.65),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    sealed ? Icons.verified_user_rounded : Icons.fiber_manual_record_rounded,
                    size: 15,
                    color: sealed ? const Color(0xFF34D399) : const Color(0xFFF87171),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      badgeText,
                      style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                (isHazardHold
                        ? const Color(0xFFDC2626)
                        : (hasRealHero ? const Color(0xFF0284C7) : const Color(0xFFB45309)))
                    .withValues(alpha: 0.18),
                const Color(0xFF1E293B),
              ],
            ),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: (isHazardHold
                      ? const Color(0xFFEF4444)
                      : (hasRealHero ? const Color(0xFF38BDF8) : const Color(0xFFF59E0B)))
                  .withValues(alpha: 0.4),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: hasRealHero ? const Color(0xFF0284C7) : const Color(0xFFD97706),
                    backgroundImage: (team.isNotEmpty && (team.first.avatar?.startsWith('http') ?? false))
                        ? NetworkImage(team.first.avatar!)
                        : null,
                    child: (team.isEmpty || !(team.first.avatar?.startsWith('http') ?? false))
                        ? Icon(
                            hasRealHero ? Icons.verified_user_rounded : Icons.radar_rounded,
                            color: Colors.white,
                            size: 25,
                          )
                        : null,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                heroName,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.bold,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (hasRealHero && heroSkill.isNotEmpty) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF10B981).withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  heroSkill.replaceAll('TIER_', 'T'),
                                  style: const TextStyle(
                                    color: Color(0xFF34D399),
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                            if (hasRealHero && primaryKycVerified) ...[
                              const SizedBox(width: 5),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF0284C7).withValues(alpha: 0.25),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: const Text(
                                  '✓ KYC',
                                  style: TextStyle(color: Color(0xFF7DD3FC), fontSize: 9.5, fontWeight: FontWeight.w800),
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (team.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            '${team.first.roleLabelVi} · Uy tín ${team.first.trustScore.round()}/100 · ${team.first.rescuesCount} ca cứu${team.first.credentialNumber.isNotEmpty ? " · CC: ${team.first.credentialNumber}" : ""}',
                            style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 10.5),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                        const SizedBox(height: 2),
                        Text(
                          statusSubtitle,
                          style: TextStyle(
                            color: isHazardHold
                                ? const Color(0xFFFCA5A5)
                                : (hasRealHero ? const Color(0xFF38BDF8) : const Color(0xFFFDE68A)),
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton.filled(
                    style: IconButton.styleFrom(
                      backgroundColor: hasRealHero ? const Color(0xFF10B981) : const Color(0xFFDC2626),
                      foregroundColor: Colors.white,
                    ),
                    tooltip: hasRealHero && heroPhone.isNotEmpty ? 'Gọi Hiệp sĩ' : 'Gọi cấp cứu 115',
                    icon: const Icon(Icons.phone_in_talk_rounded, size: 20),
                    onPressed: () {
                      final target = (hasRealHero && heroPhone.isNotEmpty) ? heroPhone : '115';
                      final direct = context.read<AppProvider>().directCallEmergencyEnabled;
                      NativeAlarmBridge.instance
                          .placeEmergencyCall(target, directIfAllowed: direct)
                          .then((res) {
                        if (res['started'] != true) {
                          launchUrl(Uri.parse('tel:$target'));
                        }
                      });
                    },
                  ),
                ],
              ),

              // Nhóm 31: Quyền Chủ động của Nạn nhân — Đổi Hiệp sĩ / Báo cáo Mất an toàn (không cần hủy SOS)
              if (hasRealHero && primaryHeroId.isNotEmpty && incident != null) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const Key('sos_reject_hero_btn'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFFBBF24),
                          side: const BorderSide(color: Color(0xFFD97706)),
                          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        onPressed: () async {
                          final changed = await RejectHeroSheet.show(
                            context,
                            incidentId: incident.id,
                            heroId: primaryHeroId,
                            heroName: heroName,
                          );
                          if (changed == true && mounted) {
                            unawaited(context.read<AppProvider>().syncActiveIncidentFromBackend());
                          }
                        },
                        icon: const Icon(Icons.swap_horiz_rounded, size: 15),
                        label: const Text('Đổi Hiệp sĩ', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const Key('sos_report_hero_btn'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFFCA5A5),
                          side: const BorderSide(color: Color(0xFFDC2626)),
                          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        onPressed: () async {
                          final reported = await ReportHeroSheet.show(
                            context,
                            incidentId: incident.id,
                            heroId: primaryHeroId,
                            heroName: heroName,
                          );
                          if (reported == true && mounted) {
                            unawaited(context.read<AppProvider>().syncActiveIncidentFromBackend());
                          }
                        },
                        icon: const Icon(Icons.report_gmailerrorred_rounded, size: 15),
                        label: const Text('Báo cáo', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ],
                ),
              ],

              // Nếu là Tổ 2 Hiệp sĩ (Hiệp sĩ 2 đi lấy AED / dẫn đường 115)
              if (team.length > 1) ...[
                const SizedBox(height: 10),
                const Divider(color: Colors.white12, height: 1),
                const SizedBox(height: 8),
                for (final support in team.skip(1))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      children: [
                        const Icon(Icons.medical_services_rounded, color: Color(0xFF34D399), size: 16),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${support.fullName} · ${support.roleLabelVi}',
                            style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ],
          ),
        ),

        // KHUNG MÃ XÁC THỰC TIẾP XÚC 4 SỐ (MUTUAL SAFETY HANDSHAKE — CHỐNG GIẢ DANH HIỆP SĨ)
        if (hasRealHero && handshakeCode != null && handshakeCode.isNotEmpty) ...[
          const SizedBox(height: 10),
          Container(
            key: const Key('victim_handshake_card'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: (isVerified ? const Color(0xFF10B981) : const Color(0xFF3B82F6)).withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: (isVerified ? const Color(0xFF10B981) : const Color(0xFF60A5FA)).withValues(alpha: 0.45),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  isVerified ? Icons.verified_rounded : Icons.pin_rounded,
                  color: isVerified ? const Color(0xFF34D399) : const Color(0xFF60A5FA),
                  size: 22,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isVerified
                            ? '✓ ĐÃ XÁC THỰC ĐÚNG HIỆP SĨ AN TOÀN'
                            : 'MÃ XÁC THỰC TIẾP XÚC: ${handshakeCode.split('').join(' ')}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 13,
                          letterSpacing: 0.6,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        isVerified
                            ? 'Hiệp sĩ đã được xác nhận danh tính và đang hỗ trợ bạn.'
                            : 'Chỉ mở cửa khi Hiệp sĩ đọc đúng 4 số này (chống người lạ giả danh).',
                        style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 11),
                      ),
                    ],
                  ),
                ),
                if (!isVerified && incident != null)
                  ElevatedButton(
                    key: const Key('victim_confirm_handshake_btn'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      minimumSize: Size.zero,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: _verifyingHandshake
                        ? null
                        : () async {
                            final provider = context.read<AppProvider>();
                            setState(() => _verifyingHandshake = true);
                            try {
                              await ApiService.instance.verifyRescueHandshake(
                                incident.id,
                                code: handshakeCode,
                                userId: provider.user?.id,
                              );
                              await provider.syncActiveIncidentFromBackend();
                              if (mounted) {
                                TopToast.show(context, message: '✓ Đã xác thực tiếp xúc an toàn với Hiệp sĩ!');
                              }
                            } catch (_) {}
                            if (mounted) setState(() => _verifyingHandshake = false);
                          },
                    child: const Text('Đúng người', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  /// Nút Lớn "TÔI ĐÃ AN TOÀN"
  Widget _buildSafeResolveButton(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: ElevatedButton.icon(
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF10B981),
          foregroundColor: Colors.white,
          elevation: 4,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        icon: const Icon(Icons.check_circle_rounded, size: 22),
        label: const Text(
          'TÔI ĐÃ AN TOÀN (NHẬP PIN HỦY SOS)',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.bold,
            letterSpacing: 0.5,
          ),
        ),
        onPressed: () => _showPinDeescalationModal(context),
      ),
    );
  }

  /// Hộp thoại nhập mã PIN giải trừ an toàn (Real PIN vs Duress PIN)
  void _showPinDeescalationModal(BuildContext context) {
    final pinController = TextEditingController();

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) {
        return AlertDialog(
          backgroundColor: const Color(0xFF1E293B),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Row(
            children: [
              Icon(Icons.lock_rounded, color: Color(0xFF38BDF8), size: 22),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Xác nhận Giải trừ SOS',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Nhập mã PIN an toàn để thông báo kết thúc ca cứu nạn hoặc mã ngụy trang khẩn cấp:',
                  style: TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: pinController,
                  obscureText: true,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    letterSpacing: 6,
                  ),
                  textAlign: TextAlign.center,
                  decoration: InputDecoration(
                    counterText: '',
                    hintText: '••••',
                    hintStyle: const TextStyle(color: Colors.white24),
                    filled: true,
                    fillColor: const Color(0xFF0F172A),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(),
              child: const Text('QUAY LẠI', style: TextStyle(color: Colors.white54)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF10B981),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: () async {
                final input = pinController.text.trim();
                Navigator.of(dialogCtx).pop();

                // Nhóm 29: Giao toàn bộ kiểm tra Real PIN & Duress PIN (kể cả server bcrypt) cho resolveActiveRescueIncident!
                try {
                  final activeIncBeforeClose =
                      widget.incident ?? context.read<AppProvider>().activeRescueIncident;
                  final isSafeRealCancel =
                      await context.read<AppProvider>().resolveActiveRescueIncident(pin: input);
                  await _sirenService.stopAll();
                  await NativeAlarmBridge.instance.setEmergencyLockScreenMode(false);
                  if (!isSafeRealCancel) {
                    // Duress PIN đã kích hoạt P0_SILENT ngầm + rút Hiệp sĩ dân sự an toàn!
                    unawaited(GhostModeService.instance.startGhostMode(triggerSource: 'DURESS_PIN'));
                    if (!context.mounted) return;
                    TopToast.show(
                      context,
                      message: 'Đã hủy báo động an toàn.',
                      icon: Icons.check_circle_outline_rounded,
                    );
                    Navigator.of(context).pop();
                    return;
                  }
                  if (!context.mounted) return;
                  final assignedHeroId = activeIncBeforeClose?.teamResponders.isNotEmpty == true
                      ? activeIncBeforeClose!.teamResponders.first.id
                      : (activeIncBeforeClose?.assignedVolunteerId ?? '');
                  final assignedHeroName = activeIncBeforeClose?.teamResponders.isNotEmpty == true
                      ? activeIncBeforeClose!.teamResponders.first.fullName
                      : (activeIncBeforeClose?.assignedVolunteerName ?? 'Hiệp sĩ SafeSolo');
                  if (!WatchSyncManager.kIsTesting &&
                      activeIncBeforeClose != null &&
                      assignedHeroId.isNotEmpty) {
                    await PostRescueReviewSheet.show(
                      context,
                      incidentId: activeIncBeforeClose.id,
                      heroId: assignedHeroId,
                      heroName: assignedHeroName,
                    );
                  }
                  if (!context.mounted) return;
                  TopToast.show(
                    context,
                    message: 'Đã hoàn tất ca cứu hộ. Trạng thái người dùng chuyển về AN TOÀN!',
                    icon: Icons.verified_user_rounded,
                  );
                  Navigator.of(context).pop();
                } catch (e) {
                  if (!context.mounted) return;
                  TopToast.show(
                    context,
                    message: e.toString().replaceAll('Exception: ', ''),
                    icon: Icons.error_outline_rounded,
                  );
                }
              },
              child: const Text('XÁC NHẬN AN TOÀN'),
            ),
          ],
        );
      },
    );
  }

  void _handleSafeExitPrompt(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        return AlertDialog(
          backgroundColor: const Color(0xFF1E293B),
          title: const Text('Thoát Bàn Tác Chiến?', style: TextStyle(color: Colors.white)),
          content: const Text(
            'Báo động SOS vẫn đang hoạt động chạy ngầm dưới nền để bảo vệ bạn. Bạn có muốn thu nhỏ màn hình bản đồ?',
            style: TextStyle(color: Color(0xFF94A3B8)),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(),
              child: const Text('Ở LẠI', style: TextStyle(color: Colors.white54)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF38BDF8)),
              onPressed: () {
                Navigator.of(dialogCtx).pop();
                Navigator.of(context).pop();
              },
              child: const Text('THU NHỎ VỀ HOME', style: TextStyle(color: Color(0xFF0F172A))),
            ),
          ],
        );
      },
    );
  }
}

class _QuickActionCircleButton extends StatelessWidget {
  const _QuickActionCircleButton({
    super.key,
    required this.icon,
    required this.color,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: color.withValues(alpha: 0.4)),
          ),
          child: Icon(icon, color: color, size: 22),
        ),
      ),
    );
  }
}

class _EmergencyMessage {
  const _EmergencyMessage({
    required this.author,
    required this.text,
    this.system = false,
    this.voiceSeconds,
  });

  final String author;
  final String text;
  final bool system;
  final int? voiceSeconds;
}

class _EmergencyMessageTile extends StatelessWidget {
  const _EmergencyMessageTile({required this.item});

  final _EmergencyMessage item;

  @override
  Widget build(BuildContext context) {
    if (item.system) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xFF1E293B),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.white10),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.info_outline_rounded, color: Color(0xFF38BDF8), size: 16),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                item.text,
                style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
              ),
            ),
          ],
        ),
      );
    }

    final isMe = item.author.contains('Bạn');
    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.75),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: isMe ? const Color(0xFF0284C7) : const Color(0xFF334155),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              item.author,
              style: TextStyle(
                color: isMe ? Colors.white70 : const Color(0xFF38BDF8),
                fontSize: 10,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              item.text,
              style: const TextStyle(color: Colors.white, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}
