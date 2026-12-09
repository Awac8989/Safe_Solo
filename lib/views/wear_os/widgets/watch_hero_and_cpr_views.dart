import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../services/watch_cpr_dsp_engine.dart';
import '../../../services/watch_hardware_sensor_service.dart';
import '../../../services/watch_sync_manager.dart';

/// ============================================================================
/// NHÓM 34 — HIỆP SĨ WRIST HUD, LA BÀN YAW, HEROSHIELD 5P & CPR 50HZ THẬT
/// ============================================================================

class WatchHeroDispatchOverlay extends StatefulWidget {
  const WatchHeroDispatchOverlay({
    super.key,
    required this.side,
    required this.hPad,
    required this.dispatch,
    required this.onAccept,
    required this.onDecline,
  });

  final double side;
  final double hPad;
  final Map<String, dynamic> dispatch;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  @override
  State<WatchHeroDispatchOverlay> createState() => _WatchHeroDispatchOverlayState();
}

class _WatchHeroDispatchOverlayState extends State<WatchHeroDispatchOverlay> {
  int _secondsLeft = 30;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    final exp = DateTime.tryParse('${widget.dispatch['expiresAt'] ?? ''}');
    if (exp != null) {
      final diffSec = exp.difference(DateTime.now()).inSeconds;
      if (diffSec >= 5 && diffSec <= 45) {
        _secondsLeft = diffSec;
      }
    }
    try {
      HapticFeedback.heavyImpact();
    } catch (_) {}
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_secondsLeft > 1) {
        setState(() => _secondsLeft--);
      } else {
        t.cancel();
        widget.onDecline();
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
    final incType = widget.dispatch['incidentType']?.toString() ?? 'CẤP CỨU SOS';
    final distKm = (widget.dispatch['distanceKm'] as num?)?.toDouble();
    final role = widget.dispatch['responderRoleOffered']?.toString() ?? 'PRIMARY';
    final address = widget.dispatch['approxAddress']?.toString() ?? 'Khu vực lân cận';
    final ambushScore = (widget.dispatch['ambushRiskScore'] as num?)?.toInt() ?? 0;
    final isAmbushWarning = ambushScore >= 60 || widget.dispatch['isBuddyDispatchRequired'] == true;
    final aiCue = widget.dispatch['aiCue']?.toString();
    final etaMin = (widget.dispatch['estimatedEtaMinutes'] as num?)?.round();
    final rawGear = widget.dispatch['recommendedGear'];
    final firstGear = rawGear is List && rawGear.isNotEmpty ? rawGear.first.toString() : null;

    return Container(
      key: const Key('watch_hero_dispatch_overlay'),
      color: isAmbushWarning ? const Color(0xFF450A0A) : const Color(0xFF172554),
      padding: EdgeInsets.symmetric(horizontal: widget.hPad + 4, vertical: isCompact ? 18 : 22),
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
                    isAmbushWarning ? Icons.gpp_maybe_rounded : Icons.local_police_rounded,
                    color: const Color(0xFFFDE047),
                    size: 15,
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      isAmbushWarning
                          ? 'NGHI BẪY · ĐI ĐÔI · ${_secondsLeft}s'
                          : 'ĐIỀU PHỐI HIỆP SĨ · ${_secondsLeft}s',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: const Color(0xFFFDE047),
                        fontSize: isCompact ? 9.5 : 11,
                        fontWeight: FontWeight.w900,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
              if (aiCue != null && aiCue.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  aiCue,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFFFCA5A5),
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
              const SizedBox(height: 3),
              Text(
                incType,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: isCompact ? 12 : 13,
                  fontWeight: FontWeight.w900,
                ),
              ),
              Text(
                '${distKm != null ? '${distKm.toStringAsFixed(1)} km · ' : ''}${etaMin != null && etaMin > 0 ? '~${etaMin}p · ' : ''}$role',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: const Color(0xFF7DD3FC),
                  fontSize: isCompact ? 10.5 : 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (firstGear != null && firstGear.isNotEmpty)
                Text(
                  'Mang: $firstGear',
                  key: const Key('watch_hero_gear_hint'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: const Color(0xFF6EE7B7),
                    fontSize: isCompact ? 9.5 : 10.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              Text(
                address,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: const Color(0xFFCBD5E1), fontSize: isCompact ? 9.5 : 10.5),
              ),
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  key: const Key('watch_hero_accept_btn'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    minimumSize: Size(44, isCompact ? 34 : 40),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                  ),
                  onPressed: widget.onAccept,
                  child: Text(
                    '✓ NHẬN CA CỨU HỘ',
                    style: TextStyle(fontSize: isCompact ? 11 : 12, fontWeight: FontWeight.w900),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  key: const Key('watch_hero_decline_btn'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white70,
                    side: const BorderSide(color: Colors.white30),
                    minimumSize: Size(44, isCompact ? 30 : 34),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  onPressed: widget.onDecline,
                  child: Text('Bỏ qua', style: TextStyle(fontSize: isCompact ? 10.5 : 11.5)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Tile 2 Ngữ cảnh động: Hero Mission + Compass + HeroShield 5p / Live Journey / Thiên tai / CPR
class WatchContextMissionTile extends StatelessWidget {
  const WatchContextMissionTile({
    super.key,
    required this.hPad,
    required this.onOpenCprCoach,
    required this.onOpenDisasterOverlay,
    required this.onTriggerSos,
  });

  final double hPad;
  final VoidCallback onOpenCprCoach;
  final VoidCallback onOpenDisasterOverlay;
  final VoidCallback onTriggerSos;

  @override
  Widget build(BuildContext context) {
    final sync = WatchSyncManager.instance;
    final hw = WatchHardwareSensorService.instance;
    final heroMission = sync.activeHeroMission;
    final heroShield = sync.activeHeroShieldPrompt;
    final tourniquet = sync.activeTourniquetAlert;
    final journey = sync.activeJourneySnapshot;
    final disaster = sync.activeDisasterAlert;

    return SingleChildScrollView(
      key: const Key('watch_context_mission_tile'),
      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 2),
      child: Column(
        children: [
          const Text(
            'Nhiệm vụ & Hành trình',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Color(0xFF38BDF8),
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 5),

          // 1. CHẾ ĐỘ HIỆP SĨ ĐANG LÀM NHIỆM VỤ
          if (heroMission != null) ...[
            _buildHeroMissionCard(heroMission, heroShield, tourniquet, hw.compassHeadingDeg, sync),
          ]
          // 2. CHẾ ĐỘ LIVE JOURNEY ĐANG ĐI ĐƯỜNG
          else if (journey != null) ...[
            _buildJourneyCard(journey, sync),
          ]
          // 3. CẢNH BÁO THIÊN TAI ĐANG HIỆU LỰC
          else if (disaster != null) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFF450A0A),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFEF4444)),
              ),
              child: Column(
                children: [
                  Text(
                    disaster['title']?.toString() ?? 'Cảnh báo thiên tai',
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 5),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFDC2626),
                      foregroundColor: Colors.white,
                      minimumSize: const Size(double.infinity, 34),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    onPressed: onOpenDisasterOverlay,
                    child: const Text('Xem & Báo An toàn', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                  ),
                ],
              ),
            ),
          ]
          // 4. TRẠNG THÁI BÌNH AN — LỐI MỞ NHANH CPR 50HZ THẬT
          else ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFF0F172A),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFF1E293B)),
              ),
              child: const Column(
                children: [
                  Icon(Icons.verified_user_rounded, color: Color(0xFF10B981), size: 22),
                  SizedBox(height: 3),
                  Text(
                    'Sẵn sàng Hiệp sĩ & Hành trình',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'Tự động hiện khi có ca cứu hộ, lộ trình đêm hoặc cảnh báo 115/114',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Color(0xFF94A3B8), fontSize: 10),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 6),
          // Nút mở nhanh Huấn luyện viên Ép tim CPR 110 BPM cảm biến trục Z 50Hz thật
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              key: const Key('watch_open_cpr_coach_btn'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFBE123C),
                foregroundColor: Colors.white,
                minimumSize: const Size(44, 36),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              onPressed: onOpenCprCoach,
              icon: const Icon(Icons.favorite_rounded, size: 15),
              label: const Text(
                'CPR 110 BPM (50Hz)',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeroMissionCard(
    Map<String, dynamic> mission,
    Map<String, dynamic>? heroShield,
    Map<String, dynamic>? tourniquet,
    double compassHeadingDeg,
    WatchSyncManager sync,
  ) {
    final incId = mission['incidentId']?.toString() ?? '';
    final status = mission['status']?.toString().toUpperCase() ?? 'EN_ROUTE';
    final address = mission['address']?.toString() ?? 'Đang tới hiện trường';
    final handshake = mission['handshakeCode']?.toString();
    final distanceM = (mission['distanceMeters'] as num?)?.round();
    final etaMin = (mission['etaMinutes'] as num?)?.round();
    final inAutoArriveZone = distanceM != null && distanceM <= 50;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF38BDF8)),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Transform.rotate(
                angle: -compassHeadingDeg * math.pi / 180.0,
                child: const Icon(Icons.navigation_rounded, color: Color(0xFF38BDF8), size: 18),
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  status == 'ON_SCENE' ? 'TẠI HIỆN TRƯỜNG' : 'ĐANG TỚI NẠN NHÂN',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 10.5, fontWeight: FontWeight.w900),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            address,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontSize: 11),
          ),
          if (distanceM != null)
            Container(
              key: const Key('watch_hero_distance_eta_pill'),
              margin: const EdgeInsets.only(top: 3),
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: inAutoArriveZone ? const Color(0xFF065F46) : const Color(0xFF1E293B),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: inAutoArriveZone ? const Color(0xFF34D399) : const Color(0xFF38BDF8),
                ),
              ),
              child: Text(
                inAutoArriveZone
                    ? '✓ Trong vùng ≤50m (${distanceM}m)'
                    : '${distanceM}m${etaMin != null && etaMin > 0 ? ' · ~${etaMin}p' : ''}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: inAutoArriveZone ? const Color(0xFFA7F3D0) : const Color(0xFFBAE6FD),
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          if (handshake != null && handshake.isNotEmpty)
            Text(
              'Mã khớp: $handshake',
              style: const TextStyle(color: Color(0xFFFDE047), fontSize: 10.5, fontWeight: FontWeight.w800),
            ),
          if (tourniquet != null)
            Container(
              margin: const EdgeInsets.only(top: 4),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xFF7F1D1D),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                '⚠ Garô ${tourniquet['elapsedMinutes']}p (${tourniquet['limbLocation'] ?? 'chi'})',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Color(0xFFFDE047), fontSize: 10, fontWeight: FontWeight.w800),
              ),
            ),
          const SizedBox(height: 5),
          if (status != 'ON_SCENE')
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                key: const Key('watch_hero_arrived_btn'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0284C7),
                  foregroundColor: Colors.white,
                  minimumSize: const Size(44, 32),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: () => sync.emitHeroArrivedScene(incId),
                child: const Text('✓ Đã đến hiện trường', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800)),
              ),
            ),
          const SizedBox(height: 4),
          // HeroShield 5 phút & Hero Panic P0 trên cổ tay
          Row(
            children: [
              Expanded(
                child: ElevatedButton(
                  key: const Key('watch_heroshield_checkin_btn'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: heroShield?['overdue'] == true
                        ? const Color(0xFFF59E0B)
                        : const Color(0xFF059669),
                    foregroundColor: Colors.white,
                    minimumSize: const Size(40, 32),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: () async {
                    final gps = await WatchHardwareSensorService.instance.getWatchSingleFixLocation();
                    sync.emitHeroShieldCheckin(incId, lat: gps?['lat'], lng: gps?['lng']);
                  },
                  child: const Text(
                    'An toàn +5p',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: ElevatedButton(
                  key: const Key('watch_hero_panic_btn'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFDC2626),
                    foregroundColor: Colors.white,
                    minimumSize: const Size(40, 32),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: () async {
                    HapticFeedback.heavyImpact();
                    final gps = await WatchHardwareSensorService.instance.getWatchSingleFixLocation();
                    sync.emitHeroPanicSos(incId, lat: gps?['lat'], lng: gps?['lng']);
                  },
                  child: const Text(
                    'PANIC P0',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildJourneyCard(Map<String, dynamic> journey, WatchSyncManager sync) {
    final dest = journey['destinationLabel']?.toString() ?? 'Đang di chuyển an toàn';
    final plate = journey['licensePlate']?.toString() ?? '';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF10B981)),
      ),
      child: Column(
        children: [
          const Text(
            'HÀNH TRÌNH ĐANG BẢO VỆ',
            style: TextStyle(color: Color(0xFF34D399), fontSize: 10, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 2),
          Text(
            dest,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700),
          ),
          if (plate.isNotEmpty)
            Text('Biển số: $plate', style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10)),
          const SizedBox(height: 5),
          Row(
            children: [
              Expanded(
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF059669),
                    foregroundColor: Colors.white,
                    minimumSize: const Size(40, 32),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: () => sync.emitJourneyCheckSafe(),
                  child: const Text('✓ Đã ổn', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800)),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFDC2626),
                    foregroundColor: Colors.white,
                    minimumSize: const Size(40, 32),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: onTriggerSos,
                  child: const Text('SOS', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Overlay toàn màn hình: Huấn luyện viên Ép tim CPR 110 BPM & Đo Độ sâu Trục Z 50Hz Thật
class WatchCprCoachOverlay extends StatefulWidget {
  const WatchCprCoachOverlay({
    super.key,
    required this.side,
    required this.hPad,
    required this.incidentId,
    required this.onClose,
  });

  final double side;
  final double hPad;
  final String? incidentId;
  final VoidCallback onClose;

  @override
  State<WatchCprCoachOverlay> createState() => _WatchCprCoachOverlayState();
}

class _WatchCprCoachOverlayState extends State<WatchCprCoachOverlay> {
  final _cpr = WatchCprDspEngine.instance;

  @override
  void initState() {
    super.initState();
    _cpr.addListener(_refresh);
    _cpr.onHapticPattern = (pattern) {
      WatchHardwareSensorService.instance.triggerWatchHapticPattern(pattern);
    };
    _cpr.onEmitTelemetry = (telemetry, {bool isSummary = false}) {
      WatchSyncManager.instance.emitCprTelemetry(telemetry, isSummary: isSummary);
    };
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _toggleSession() async {
    if (_cpr.isActive) {
      _cpr.stopSession();
      await WatchHardwareSensorService.instance.setWatchCprHighRateMode(false);
    } else {
      await WatchHardwareSensorService.instance.setWatchCprHighRateMode(true);
      _cpr.startSession(incidentId: widget.incidentId);
    }
  }

  @override
  void dispose() {
    _cpr.removeListener(_refresh);
    if (_cpr.isActive) {
      _cpr.stopSession();
      WatchHardwareSensorService.instance.setWatchCprHighRateMode(false);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isCompact = widget.side < 240;
    final bpm = _cpr.currentRateBpm;
    final depth = _cpr.currentDepthCm;
    final bpmGood = bpm >= 100 && bpm <= 120;
    final depthGood = depth >= 5.0 && depth <= 6.0;
    final bpmColor = bpm == 0
        ? const Color(0xFF94A3B8)
        : (bpmGood ? const Color(0xFF34D399) : const Color(0xFFFBBF24));
    final depthColor = depth == 0
        ? const Color(0xFF94A3B8)
        : (depthGood ? const Color(0xFF34D399) : const Color(0xFFF97316));

    return Container(
      key: const Key('watch_cpr_coach_overlay'),
      color: _cpr.isBreathingPause ? const Color(0xFF0C4A6E) : const Color(0xFF1F0710),
      padding: EdgeInsets.symmetric(horizontal: widget.hPad + 4, vertical: isCompact ? 18 : 22),
      child: Center(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _cpr.isBreathingPause
                    ? 'THỔI NGẠT 2 NHỊP'
                    : 'CPR 110 · 50HZ',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: _cpr.isBreathingPause ? const Color(0xFF7DD3FC) : const Color(0xFFFDA4AF),
                  fontSize: isCompact ? 10 : 11,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _metricPill(
                    label: 'NHỊP (BPM)',
                    value: bpm > 0 ? bpm.round().toString() : '--',
                    color: bpmColor,
                    isCompact: isCompact,
                  ),
                  const SizedBox(width: 6),
                  _metricPill(
                    label: 'SÂU (CM)',
                    value: depth > 0 ? depth.toStringAsFixed(1) : '--',
                    color: depthColor,
                    isCompact: isCompact,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Chu kỳ ${_cpr.cyclesCount + 1}: ${_cpr.compressionsInCycle}/30 · Tổng ${_cpr.totalCompressions}',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: isCompact ? 10.5 : 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                _cpr.doctorDirective ?? _cpr.liveCoachingCue,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: const Color(0xFFFDE047),
                  fontSize: isCompact ? 10 : 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton(
                      key: const Key('watch_cpr_toggle_btn'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _cpr.isActive
                            ? const Color(0xFFDC2626)
                            : const Color(0xFF10B981),
                        foregroundColor: Colors.white,
                        minimumSize: Size(44, isCompact ? 34 : 38),
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                      ),
                      onPressed: _toggleSession,
                      child: Text(
                        _cpr.isActive ? 'Dừng CPR' : 'Bắt đầu',
                        style: TextStyle(fontSize: isCompact ? 11 : 12, fontWeight: FontWeight.w900),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  SizedBox(
                    height: isCompact ? 34 : 38,
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white70,
                        side: const BorderSide(color: Colors.white30),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                      ),
                      onPressed: () {
                        if (_cpr.isActive) {
                          _cpr.stopSession();
                          WatchHardwareSensorService.instance.setWatchCprHighRateMode(false);
                        }
                        widget.onClose();
                      },
                      child: Text('Đóng', style: TextStyle(fontSize: isCompact ? 10.5 : 11)),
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

  Widget _metricPill({
    required String label,
    required String value,
    required Color color,
    required bool isCompact,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 6),
        decoration: BoxDecoration(
          color: Colors.black38,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.7)),
        ),
        child: Column(
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: const Color(0xFF94A3B8), fontSize: isCompact ? 8.5 : 9.5),
            ),
            Text(
              value,
              style: TextStyle(
                color: color,
                fontSize: isCompact ? 18 : 22,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
