import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart' show openAppSettings;
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/providers/app_provider.dart';
import '../../services/fall_fusion_engine.dart';
import '../../services/pedometer_service.dart';
import '../../services/solo_health_guardian_service.dart';
import '../../services/stroke_defense_service.dart';
import '../../services/stroke_timelock_service.dart';
import '../../services/watch_hardware_sensor_service.dart';
import '../../services/watch_sync_manager.dart';
import '../../services/wear_os_service.dart';

/// 5 tile chính xoay vòng trên Galaxy Watch 5 + 2 overlay khẩn cấp toàn màn hình
enum WatchScreen {
  watchface, // Tile 1: WatchHomeTile (Giờ, Vòng an toàn, HR/Steps, SOS, Tôi ổn)
  dashboard, // Tile 2: WatchStepsTile (Bước chân hợp nhất, mục tiêu, kcal/km, nhịp bước)
  health,    // Tile 3: WatchHealthTile (HR, SpO2, đo 10s BioActive, Khiên ngủ đêm)
  stroke,    // Tile 4: WatchStrokeTile (BE-FAST Giơ tay, Giọng nói, Giờ Vàng 4.5h)
  medical,   // Tile 5: WatchMedicalAndLinkTile (Ghép nối Bluetooth/QR, Hồ sơ ICE, Cảm biến)
  checkin,   // Alias chuyển nhanh về check-in tâm trạng trên Home
  warning,   // Overlay 1: Đếm ngược té ngã 15s / Xác nhận an toàn
  sos,       // Overlay 2: Trạng thái đã phát SOS & điều phối TOC 115
}

const List<WatchScreen> kRoutineScreens = [
  WatchScreen.watchface,
  WatchScreen.dashboard,
  WatchScreen.health,
  WatchScreen.stroke,
  WatchScreen.medical,
];

const List<WatchScreen> kWatchScreens = [
  WatchScreen.watchface,
  WatchScreen.dashboard,
  WatchScreen.health,
  WatchScreen.stroke,
  WatchScreen.medical,
  WatchScreen.checkin,
  WatchScreen.warning,
  WatchScreen.sos,
];

const Map<WatchScreen, String> kScreenLabels = {
  WatchScreen.watchface: 'An toàn',
  WatchScreen.dashboard: 'Bước chân',
  WatchScreen.health: 'Sinh tồn',
  WatchScreen.stroke: 'Đột quỵ',
  WatchScreen.medical: 'Y tế & Kết nối',
  WatchScreen.checkin: 'Điểm danh',
  WatchScreen.warning: 'Cảnh báo',
  WatchScreen.sos: 'SOS Khẩn cấp',
};

class WearOsWatchPage extends StatefulWidget {
  const WearOsWatchPage({
    super.key,
    this.initialScreen = WatchScreen.watchface,
  });

  final WatchScreen initialScreen;

  @override
  State<WearOsWatchPage> createState() => _WearOsWatchPageState();
}

class _WearOsWatchPageState extends State<WearOsWatchPage> {
  late WatchScreen _screen;
  late PageController _pageController;
  Timer? _clockTimer;
  Timer? _graceTimer;
  Timer? _bannerTimer;
  DateTime _now = DateTime.now();
  int _graceSeconds = 15;

  String? _tocAckMessage;
  String? _statusBanner;
  bool _showQrModal = false;
  bool _showPinPad = false;
  String _enteredPin = '';
  String? _pinError;

  @override
  void initState() {
    super.initState();
    _screen = widget.initialScreen == WatchScreen.checkin
        ? WatchScreen.watchface
        : widget.initialScreen;
    final initialIdx = kRoutineScreens.contains(_screen)
        ? kRoutineScreens.indexOf(_screen)
        : 0;
    _pageController = PageController(initialPage: initialIdx);

    if (!WatchSyncManager.kIsTesting) {
      WatchSyncManager.instance.setIsRunningOnWatch(true);
      WatchSyncManager.instance.initialize();
      WatchHardwareSensorService.instance.initialize();
      PedometerService.instance.init();
    }

    _wireCallbacks();

    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final n = DateTime.now();
      if (n.minute != _now.minute || n.second != _now.second) {
        setState(() => _now = n);
      }
    });
  }

  void _wireCallbacks() {
    final sync = WatchSyncManager.instance;
    final wear = WearOsService.instance;
    final ped = PedometerService.instance;
    final stroke = StrokeDefenseService.instance;
    final guardian = SoloHealthGuardianService.instance;
    final fusion = FallFusionEngine.instance;

    sync.addListener(_onServiceChanged);
    wear.addListener(_onServiceChanged);
    ped.addListener(_onServiceChanged);
    stroke.addListener(_onServiceChanged);
    guardian.addListener(_onServiceChanged);
    fusion.addListener(_onServiceChanged);

    sync.onTocDispatchAckReceived = (payload) {
      if (!mounted) return;
      final unit = payload['ambulanceUnit']?.toString();
      final msg = payload['message']?.toString() ??
          (unit != null && unit.isNotEmpty
              ? 'Cứu hộ $unit đã tiếp nhận tín hiệu SOS!'
              : 'Trung tâm 115 / Người thân đã tiếp nhận tín hiệu SOS!');
      setState(() {
        _tocAckMessage = msg;
        _statusBanner = msg;
      });
    };

    sync.onFindWatchPingReceived = () {
      if (!mounted) return;
      setState(() => _statusBanner = 'Điện thoại đang tìm đồng hồ!');
      _bannerTimer?.cancel();
      _bannerTimer = Timer(const Duration(seconds: 4), () {
        if (mounted) setState(() => _statusBanner = null);
      });
    };

    sync.onInstantMeasureReqReceived = () {
      if (!mounted) return;
      _nav(WatchScreen.health);
      WearOsService.instance.startPrecisionMeasurement(force: true);
    };
  }

  void _onServiceChanged() {
    if (!mounted) return;
    final wear = WearOsService.instance;
    final sync = WatchSyncManager.instance;
    final stroke = StrokeDefenseService.instance;

    if ((wear.isCountdownActive || sync.fallCountdownSecondsRemaining > 0) &&
        _screen != WatchScreen.warning &&
        _screen != WatchScreen.sos) {
      _startGraceCountdown(
        sync.fallCountdownSecondsRemaining > 0
            ? sync.fallCountdownSecondsRemaining
            : 15,
      );
      _nav(WatchScreen.warning);
      return;
    }

    if (stroke.state != StrokeVerificationState.monitoring &&
        _screen != WatchScreen.stroke &&
        _screen != WatchScreen.warning &&
        _screen != WatchScreen.sos) {
      _nav(WatchScreen.stroke);
      return;
    }

    setState(() {});
  }

  void _startGraceCountdown(int seconds) {
    _graceTimer?.cancel();
    _graceSeconds = seconds;
    _graceTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || _screen != WatchScreen.warning) {
        t.cancel();
        return;
      }
      if (_graceSeconds > 1) {
        setState(() => _graceSeconds--);
      } else {
        t.cancel();
        _triggerImmediateSos();
      }
    });
  }

  void _nav(WatchScreen target) {
    final resolved = target == WatchScreen.checkin ? WatchScreen.watchface : target;
    setState(() {
      _screen = resolved;
      _showQrModal = false;
      _showPinPad = false;
      _enteredPin = '';
      _pinError = null;
      if (resolved == WatchScreen.warning) {
        _startGraceCountdown(
          WatchSyncManager.instance.fallCountdownSecondsRemaining > 0
              ? WatchSyncManager.instance.fallCountdownSecondsRemaining
              : 15,
        );
      } else {
        _graceTimer?.cancel();
      }
    });
    final idx = kRoutineScreens.indexOf(resolved);
    if (idx >= 0 && _pageController.hasClients) {
      _pageController.animateToPage(
        idx,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _triggerImmediateSos() {
    _graceTimer?.cancel();
    HapticFeedback.heavyImpact();
    WatchSyncManager.instance.emitHardwareSos(
      userId: WatchSyncManager.instance.pairedUserId,
    );
    WearOsService.instance.forceEmergencyDispatch(
      userId: WatchSyncManager.instance.pairedUserId,
    );
    _nav(WatchScreen.sos);
  }

  void _handleConfirmSafe() {
    final wear = WearOsService.instance;
    if (wear.safePin.isNotEmpty && _screen == WatchScreen.warning && !_showPinPad) {
      setState(() {
        _showPinPad = true;
        _enteredPin = '';
        _pinError = null;
      });
      return;
    }
    _graceTimer?.cancel();
    wear.cancelEmergency();
    WatchSyncManager.instance.sendAlertCancelled();
    setState(() {
      _showPinPad = false;
      _enteredPin = '';
      _pinError = null;
      _statusBanner = 'Đã xác nhận an toàn';
    });
    _nav(WatchScreen.watchface);
    _bannerTimer?.cancel();
    _bannerTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _statusBanner = null);
    });
  }

  void _onPinDigit(String d) {
    if (_enteredPin.length >= 4) return;
    HapticFeedback.selectionClick();
    setState(() {
      _enteredPin += d;
      _pinError = null;
    });
    if (_enteredPin.length == 4) {
      final wear = WearOsService.instance;
      if (wear.duressPin.isNotEmpty && _enteredPin == wear.duressPin) {
        wear.triggerDuressSilentSos(
          userId: WatchSyncManager.instance.pairedUserId,
        );
        _graceTimer?.cancel();
        _nav(WatchScreen.watchface);
      } else if (_enteredPin == wear.safePin) {
        _graceTimer?.cancel();
        wear.cancelEmergency();
        WatchSyncManager.instance.sendAlertCancelled();
        setState(() {
          _showPinPad = false;
          _enteredPin = '';
        });
        _nav(WatchScreen.watchface);
      } else {
        setState(() {
          _enteredPin = '';
          _pinError = 'Sai mã PIN';
        });
      }
    }
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _graceTimer?.cancel();
    _bannerTimer?.cancel();
    _pageController.dispose();
    WatchSyncManager.instance.removeListener(_onServiceChanged);
    WearOsService.instance.removeListener(_onServiceChanged);
    PedometerService.instance.removeListener(_onServiceChanged);
    StrokeDefenseService.instance.removeListener(_onServiceChanged);
    SoloHealthGuardianService.instance.removeListener(_onServiceChanged);
    FallFusionEngine.instance.removeListener(_onServiceChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.sizeOf(context);
    final side = math.min(screenSize.width, screenSize.height);
    final isSmallWatch = side < 260;
    final horizontalPad = isSmallWatch ? side * 0.085 : side * 0.09;

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Center(
          child: SizedBox(
            width: side,
            height: side,
            child: ClipOval(
              child: Container(
                color: Colors.black,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (_screen == WatchScreen.warning)
                      _buildFallCountdownOverlay(side, horizontalPad)
                    else if (_screen == WatchScreen.sos)
                      _buildActiveSosOverlay(side, horizontalPad)
                    else
                      _buildRoutineCarousel(side, horizontalPad, isSmallWatch),

                    if (_showQrModal) _buildQrModalOverlay(side),

                    if (_statusBanner != null)
                      Positioned(
                        top: side * 0.09,
                        left: horizontalPad,
                        right: horizontalPad,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: const Color(0xFF059669),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Text(
                            _statusBanner!,
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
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

  Widget _buildRoutineCarousel(double side, double hPad, bool isSmallWatch) {
    final currentIdx = kRoutineScreens.indexOf(
      kRoutineScreens.contains(_screen) ? _screen : WatchScreen.watchface,
    );

    return Column(
      children: [
        Padding(
          padding: EdgeInsets.only(top: side * 0.055, left: hPad, right: hPad),
          child: _buildWatchStatusBar(),
        ),
        Expanded(
          child: PageView(
            controller: _pageController,
            onPageChanged: (idx) {
              HapticFeedback.selectionClick();
              setState(() => _screen = kRoutineScreens[idx]);
            },
            children: [
              _buildHomeTile(hPad),
              _buildStepsTile(hPad),
              _buildHealthTile(hPad),
              _buildStrokeTile(hPad),
              _buildMedicalAndLinkTile(hPad),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.only(bottom: side * 0.035, left: hPad, right: hPad),
          child: _buildBottomNavBar(currentIdx),
        ),
      ],
    );
  }

  Widget _buildWatchStatusBar() {
    final sync = WatchSyncManager.instance;
    final wear = WearOsService.instance;
    final hh = _now.hour.toString().padLeft(2, '0');
    final mm = _now.minute.toString().padLeft(2, '0');
    final Color linkDot = sync.isWearDataLayerConnected
        ? const Color(0xFF10B981)
        : (sync.isConnected ? const Color(0xFF38BDF8) : const Color(0xFFF59E0B));

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: linkDot, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(
          '$hh:$mm',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (wear.battery >= 0) ...[
          const SizedBox(width: 6),
          Text(
            '${wear.battery}%',
            style: const TextStyle(
              color: Color(0xFF94A3B8),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildBottomNavBar(int currentIdx) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        SizedBox(
          width: 36,
          height: 36,
          child: IconButton(
            padding: EdgeInsets.zero,
            tooltip: 'Trước',
            onPressed: currentIdx > 0
                ? () => _nav(kRoutineScreens[currentIdx - 1])
                : null,
            icon: Icon(
              Icons.chevron_left,
              color: currentIdx > 0 ? Colors.white70 : Colors.white24,
              size: 20,
            ),
          ),
        ),
        Flexible(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: List.generate(kRoutineScreens.length, (i) {
              final active = i == currentIdx;
              return AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                margin: const EdgeInsets.symmetric(horizontal: 2),
                width: active ? 9 : 5,
                height: 5,
                decoration: BoxDecoration(
                  color: active ? const Color(0xFF38BDF8) : Colors.white24,
                  borderRadius: BorderRadius.circular(3),
                ),
              );
            }),
          ),
        ),
        SizedBox(
          width: 36,
          height: 36,
          child: IconButton(
            padding: EdgeInsets.zero,
            tooltip: 'Tiếp',
            onPressed: currentIdx < kRoutineScreens.length - 1
                ? () => _nav(kRoutineScreens[currentIdx + 1])
                : null,
            icon: Icon(
              Icons.chevron_right,
              color: currentIdx < kRoutineScreens.length - 1
                  ? Colors.white70
                  : Colors.white24,
              size: 20,
            ),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // TILE 1: TRANG CHỦ AN TOÀN (TIME / DEAD-MAN / VITALS / TÔI ỔN & SOS)
  // ---------------------------------------------------------------------------
  AppProvider? _maybeAppProvider(BuildContext context) {
    try {
      return Provider.of<AppProvider>(context);
    } catch (_) {
      return null;
    }
  }

  Widget _buildHomeTile(double hPad) {
    final wear = WearOsService.instance;
    final ped = PedometerService.instance;
    final sync = WatchSyncManager.instance;
    final guardian = SoloHealthGuardianService.instance;
    final app = _maybeAppProvider(context);
    final deadline = app?.effectiveNextDeadline;
    String deadmanStr = '--:--';
    if (deadline != null) {
      final diff = deadline.difference(_now);
      if (diff.isNegative) {
        deadmanStr = 'Quá hạn';
      } else {
        deadmanStr = '${diff.inHours}h ${(diff.inMinutes % 60).toString().padLeft(2, '0')}m';
      }
    }

    final dueMed = guardian.dueMedication;

    return SingleChildScrollView(
      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 2),
      child: Column(
        children: [
          Text(
            kScreenLabels[WatchScreen.watchface]!,
            style: const TextStyle(
              color: Color(0xFF38BDF8),
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 3),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: const Color(0xFF0F172A),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: sync.isConnected
                    ? const Color(0xFF10B981)
                    : const Color(0xFF334155),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.shield_outlined, size: 14, color: Color(0xFF10B981)),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    'Hẹn giờ: $deadmanStr',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 5),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _miniVitalChip(
                Icons.favorite,
                wear.heartRate > 0 ? '${wear.heartRate}' : '--',
                const Color(0xFFF43F5E),
              ),
              const SizedBox(width: 6),
              _miniVitalChip(
                Icons.directions_walk,
                '${ped.steps}',
                const Color(0xFF38BDF8),
              ),
            ],
          ),
          if (dueMed != null) ...[
            const SizedBox(height: 5),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFD97706),
                  foregroundColor: Colors.white,
                  minimumSize: const Size(44, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: () {
                  guardian.markMedicationTakenOnWrist(dueMed.id);
                },
                child: Text(
                  'Uống ${dueMed.name}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF059669),
                    foregroundColor: Colors.white,
                    minimumSize: const Size(44, 46),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(22),
                    ),
                  ),
                  onPressed: () {
                    HapticFeedback.mediumImpact();
                    sync.emitDeadmanCheckin(
                      mood: 'An toàn từ Watch 5',
                      userId: sync.pairedUserId,
                    );
                    setState(() => _statusBanner = 'Đã điểm danh an toàn!');
                    _bannerTimer?.cancel();
                    _bannerTimer = Timer(const Duration(seconds: 3), () {
                      if (mounted) setState(() => _statusBanner = null);
                    });
                  },
                  child: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'TÔI ỔN',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFDC2626),
                    foregroundColor: Colors.white,
                    minimumSize: const Size(44, 46),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(22),
                    ),
                  ),
                  onPressed: () => _nav(WatchScreen.warning),
                  child: const Text(
                    'SOS',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900),
                  ),
                ),
              ),
            ],
          ),
          if (!sync.isPaired) ...[
            const SizedBox(height: 5),
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
              onPressed: () => _nav(WatchScreen.medical),
              child: const Text(
                'Ghép nối điện thoại →',
                style: TextStyle(
                  color: Color(0xFFFBBF24),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _miniVitalChip(IconData icon, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF111827),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // TILE 2: BƯỚC CHÂN HỢP NHẤT & VẬN ĐỘNG (WATCH + PHONE REAL STEP TRACKER)
  // ---------------------------------------------------------------------------
  Widget _buildStepsTile(double hPad) {
    final ped = PedometerService.instance;
    final pct = (ped.goalProgress * 100).round();

    return SingleChildScrollView(
      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 2),
      child: Column(
        children: [
          const Text(
            'Bước chân hôm nay',
            style: TextStyle(
              color: Color(0xFF38BDF8),
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Stack(
            alignment: Alignment.center,
            children: [
              SizedBox(
                width: 82,
                height: 82,
                child: CircularProgressIndicator(
                  value: ped.goalProgress,
                  strokeWidth: 7,
                  backgroundColor: const Color(0xFF1E293B),
                  valueColor: AlwaysStoppedAnimation<Color>(
                    ped.goalProgress >= 1.0
                        ? const Color(0xFF10B981)
                        : const Color(0xFF38BDF8),
                  ),
                ),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${ped.steps}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    '/ ${ped.dailyGoal}',
                    style: const TextStyle(
                      color: Color(0xFF94A3B8),
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            '${ped.distanceKm.toStringAsFixed(2)} km • ${ped.caloriesBurned} kcal • $pct%',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Color(0xFFCBD5E1),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            ped.isWalking
                ? 'Nhịp ${ped.cadenceSpm.round()} bước/phút'
                : 'Watch ${ped.watchSteps} • ĐT ${ped.phoneSteps}',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
          ),
          const SizedBox(height: 5),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _goalAdjustButton('-500', () {
                ped.setDailyGoal(ped.dailyGoal - 500);
              }),
              const SizedBox(width: 8),
              _goalAdjustButton('+500', () {
                ped.setDailyGoal(ped.dailyGoal + 500);
              }),
            ],
          ),
        ],
      ),
    );
  }

  Widget _goalAdjustButton(String label, VoidCallback onTap) {
    return OutlinedButton(
      style: OutlinedButton.styleFrom(
        foregroundColor: Colors.white,
        side: const BorderSide(color: Color(0xFF334155)),
        minimumSize: const Size(52, 44),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      onPressed: onTap,
      child: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
    );
  }

  // ---------------------------------------------------------------------------
  // TILE 3: SINH TỒN BIOACTIVE THẬT (HR / SPO2 / NGỦ ĐÊM)
  // ---------------------------------------------------------------------------
  Widget _buildHealthTile(double hPad) {
    final wear = WearOsService.instance;
    final guardian = SoloHealthGuardianService.instance;
    final stroke = StrokeDefenseService.instance;
    final hrStr = wear.heartRate > 0 ? '${wear.heartRate} BPM' : '-- BPM';
    final spo2Str = wear.spO2 > 0 ? '${wear.spO2}%' : '-- %';

    return SingleChildScrollView(
      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 2),
      child: Column(
        children: [
          const Text(
            'Sinh tồn cổ tay',
            style: TextStyle(
              color: Color(0xFFF43F5E),
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (wear.isOffWrist)
            Container(
              margin: const EdgeInsets.only(top: 4),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: const Color(0xFF78350F),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Text(
                'Đang tháo khỏi tay',
                style: TextStyle(color: Colors.white, fontSize: 12),
              ),
            ),
          const SizedBox(height: 5),
          Row(
            children: [
              Expanded(
                child: _metricBox('Nhịp tim', hrStr, const Color(0xFFF43F5E)),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _metricBox('SpO2', spo2Str, const Color(0xFF38BDF8)),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            stroke.hasTrueIbiSensor
                ? 'HRV (RMSSD): ${stroke.rmssdMs.toStringAsFixed(0)} ms'
                : (guardian.restingHrBaseline > 0
                    ? 'Nhịp nghỉ nền: ${guardian.restingHrBaseline.round()} BPM'
                    : 'Chờ tín hiệu BioActive ổn định'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 12),
          ),
          if (guardian.sleepAvgHr > 0)
            Text(
              'Ngủ đêm: TB ${guardian.sleepAvgHr.round()} (${guardian.sleepMinHr}-${guardian.sleepMaxHr}) BPM',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
            ),
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: wear.isPrecisionMeasuring
                    ? const Color(0xFF334155)
                    : const Color(0xFFE11D48),
                foregroundColor: Colors.white,
                minimumSize: const Size(44, 46),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
              ),
              onPressed: wear.isPrecisionMeasuring
                  ? null
                  : () {
                      HapticFeedback.mediumImpact();
                      wear.startPrecisionMeasurement(force: true);
                    },
              child: Text(
                wear.isPrecisionMeasuring
                    ? 'Đang đo ${(wear.precisionMeasureProgress * 100).round()}%...'
                    : 'Đo BioActive 10s',
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
              ),
            ),
          ),
          if (wear.precisionMeasureStatus.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              wear.precisionMeasureStatus,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }

  Widget _metricBox(String label, String value, Color accent) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 6),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withValues(alpha: 0.4)),
      ),
      child: Column(
        children: [
          Text(label, style: TextStyle(color: accent, fontSize: 12, fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // TILE 4: KHIÊN ĐỘT QUỴ BE-FAST & GIỜ VÀNG 4.5H
  // ---------------------------------------------------------------------------
  Widget _buildStrokeTile(double hPad) {
    final stroke = StrokeDefenseService.instance;
    final timelock = StrokeTimelockService.instance;
    final tlSnapshot = timelock.snapshot;

    return SingleChildScrollView(
      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 2),
      child: Column(
        children: [
          const Text(
            'Khiên Đột Quỵ BE-FAST',
            style: TextStyle(
              color: Color(0xFFF59E0B),
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            stroke.statusHeadline,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          if (timelock.state == StrokeTimerState.running)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFF7F1D1D),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                'Giờ vàng tPA: còn ${tlSnapshot.remainingMinutes} phút',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            )
          else if (stroke.needsMicPermission)
            Column(
              children: [
                Text(
                  stroke.speechPermissionError ?? 'Cần cấp quyền Micro để kiểm tra nói.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Color(0xFFFBBF24), fontSize: 12),
                ),
                const SizedBox(height: 4),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFD97706),
                    foregroundColor: Colors.white,
                    minimumSize: const Size(44, 44),
                  ),
                  onPressed: () {
                    openAppSettings();
                  },
                  child: const Text(
                    'Cấp quyền Micro',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            )
          else if (stroke.isPreparingArmDrift ||
              stroke.state == StrokeVerificationState.pronatorDriftTest)
            Text(
              stroke.isPreparingArmDrift
                  ? 'Chuẩn bị giơ hai tay ngang vai...'
                  : 'Giữ vững tay còn ${stroke.armDriftSecondsLeft}s',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 13),
            )
          else if (stroke.state == StrokeVerificationState.speechCheckTest)
            Text(
              'Đọc to: "Tôi đang ở nhà an toàn" (${stroke.speechSecondsLeft}s)',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 12),
            ),
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0284C7),
                foregroundColor: Colors.white,
                minimumSize: const Size(44, 44),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              ),
              onPressed: () {
                HapticFeedback.mediumImpact();
                stroke.startPronatorDriftTest();
              },
              child: const Text(
                'Kiểm tra Giơ tay',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
              ),
            ),
          ),
          const SizedBox(height: 5),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: Color(0xFF475569)),
                minimumSize: const Size(44, 44),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              ),
              onPressed: () {
                HapticFeedback.mediumImpact();
                stroke.startSpeechCheckTest();
              },
              child: const Text(
                'Kiểm tra Giọng nói',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // TILE 5: Y TẾ KHẨN CẤP (ICE) & GHÉP NỐI TỰ ĐỘNG / QR + CẢM BIẾN
  // ---------------------------------------------------------------------------
  Widget _buildMedicalAndLinkTile(double hPad) {
    final sync = WatchSyncManager.instance;
    final hasMed = sync.medicalFullName.isNotEmpty ||
        sync.medicalBloodType.isNotEmpty ||
        sync.medicalEmergencyPhone.isNotEmpty;

    return SingleChildScrollView(
      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 2),
      child: Column(
        children: [
          const Text(
            'Kết nối & Hồ sơ ICE',
            style: TextStyle(
              color: Color(0xFF10B981),
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            sync.connectionStatusLabel,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 5),
          Row(
            children: [
              Expanded(
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF059669),
                    foregroundColor: Colors.white,
                    minimumSize: const Size(44, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  onPressed: sync.isAutoLinking
                      ? null
                      : () async {
                          await sync.tryAutoHandshakeWithConnectedWatch();
                        },
                  child: const Text(
                    'Tự ghép BT',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Color(0xFF38BDF8)),
                    minimumSize: const Size(44, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  onPressed: () async {
                    await sync.requestNewPairingCode();
                    if (mounted) {
                      setState(() => _showQrModal = true);
                    }
                  },
                  child: const Text(
                    'Mã QR',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFF0F172A),
              borderRadius: BorderRadius.circular(14),
            ),
            child: hasMed
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (sync.medicalFullName.isNotEmpty)
                        Text(
                          sync.medicalFullName,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      if (sync.medicalBloodType.isNotEmpty)
                        Text(
                          'Nhóm máu: ${sync.medicalBloodType}',
                          style: const TextStyle(color: Color(0xFFF87171), fontSize: 12),
                        ),
                      if (sync.medicalAllergies.isNotEmpty)
                        Text(
                          'Dị ứng: ${sync.medicalAllergies}',
                          style: const TextStyle(color: Color(0xFFFBBF24), fontSize: 12),
                        ),
                      if (sync.medicalEmergencyPhone.isNotEmpty)
                        Text(
                          'ICE: ${sync.medicalEmergencyName.isNotEmpty ? '${sync.medicalEmergencyName} - ' : ''}${sync.medicalEmergencyPhone}',
                          style: const TextStyle(color: Color(0xFF34D399), fontSize: 12),
                        ),
                    ],
                  )
                : const Text(
                    'Chưa có hồ sơ ICE — hãy cập nhật trên điện thoại để tự đồng bộ.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                  ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // QR PAIRING MODAL (<= 148dp cho màn hình tròn Watch 5)
  // ---------------------------------------------------------------------------
  Widget _buildQrModalOverlay(double side) {
    final sync = WatchSyncManager.instance;
    final qrSize = math.min(144.0, side * 0.48);
    final payload = sync.qrPayload ??
        'safesolo://watch-pair?code=${sync.pairingCode.replaceAll('-', '')}&deviceId=${sync.deviceId}';

    return Container(
      color: Colors.black.withValues(alpha: 0.96),
      padding: EdgeInsets.all(side * 0.08),
      child: Center(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Quét QR từ SafeSolo ĐT',
                style: TextStyle(
                  color: Color(0xFF38BDF8),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              if (sync.pairingCode.isNotEmpty) ...[
                Container(
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: QrImageView(
                    data: payload,
                    size: qrSize,
                    backgroundColor: Colors.white,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  'Mã: ${sync.pairingCode}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ] else
                Text(
                  sync.lastPairingError ?? 'Đang lấy mã ghép nối...',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Color(0xFFFBBF24), fontSize: 12),
                ),
              const SizedBox(height: 6),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF334155),
                  foregroundColor: Colors.white,
                  minimumSize: const Size(80, 44),
                ),
                onPressed: () => setState(() => _showQrModal = false),
                child: const Text('Đóng', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // OVERLAY 1: ĐẾM NGƯỢC TÉ NGÃ / KHẨN CẤP 15s (KHÔNG CHẠY DEMO)
  // ---------------------------------------------------------------------------
  Widget _buildFallCountdownOverlay(double side, double hPad) {
    if (_showPinPad) {
      return _buildPinPadOverlay(hPad);
    }
    final isCompact = side < 240;

    return Container(
      color: const Color(0xFF450A0A),
      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: isCompact ? 10 : side * 0.09),
      child: Center(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.warning_amber_rounded, color: const Color(0xFFFCA5A5), size: isCompact ? 20 : 30),
              const SizedBox(height: 2),
              Text(
                'PHÁT HIỆN NGUY CƠ TÉ NGÃ',
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: isCompact ? 12 : 13,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '$_graceSeconds s',
                style: TextStyle(
                  color: const Color(0xFFFDE047),
                  fontSize: isCompact ? 20 : 28,
                  fontWeight: FontWeight.w900,
                ),
              ),
              SizedBox(height: isCompact ? 4 : 6),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    minimumSize: Size(44, isCompact ? 38 : 46),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                  ),
                  onPressed: _handleConfirmSafe,
                  child: Text(
                    'TÔI ỔN (HỦY SOS)',
                    style: TextStyle(fontSize: isCompact ? 12 : 13, fontWeight: FontWeight.w900),
                  ),
                ),
              ),
              SizedBox(height: isCompact ? 4 : 6),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFDC2626),
                    foregroundColor: Colors.white,
                    minimumSize: Size(44, isCompact ? 38 : 44),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                  ),
                  onPressed: _triggerImmediateSos,
                  child: Text(
                    'GỬI SOS NGAY',
                    style: TextStyle(fontSize: isCompact ? 12 : 13, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPinPadOverlay(double hPad) {
    return Container(
      color: Colors.black,
      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 10),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Nhập PIN hủy SOS',
              style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              _enteredPin.padRight(4, '•'),
              style: const TextStyle(
                color: Color(0xFF38BDF8),
                fontSize: 18,
                letterSpacing: 4,
                fontWeight: FontWeight.w800,
              ),
            ),
            if (_pinError != null)
              Text(_pinError!, style: const TextStyle(color: Color(0xFFF87171), fontSize: 12)),
            const SizedBox(height: 4),
            for (final row in [
              ['1', '2', '3'],
              ['4', '5', '6'],
              ['7', '8', '9'],
              ['←', '0', '✕'],
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: row.map((k) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: SizedBox(
                        width: 44,
                        height: 40,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF1E293B),
                            foregroundColor: Colors.white,
                            padding: EdgeInsets.zero,
                          ),
                          onPressed: () {
                            if (k == '✕') {
                              setState(() => _showPinPad = false);
                            } else if (k == '←') {
                              if (_enteredPin.isNotEmpty) {
                                setState(() {
                                  _enteredPin = _enteredPin.substring(0, _enteredPin.length - 1);
                                });
                              }
                            } else {
                              _onPinDigit(k);
                            }
                          },
                          child: Text(k, style: const TextStyle(fontSize: 14)),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // OVERLAY 2: ĐANG PHÁT SOS KHẨN CẤP THẬT
  // ---------------------------------------------------------------------------
  Widget _buildActiveSosOverlay(double side, double hPad) {
    final wear = WearOsService.instance;
    return Container(
      color: const Color(0xFF7F1D1D),
      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: side * 0.09),
      child: Center(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.emergency_share, color: Colors.white, size: 32),
              const SizedBox(height: 5),
              const Text(
                'ĐÃ PHÁT TÍN HIỆU SOS',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _tocAckMessage ??
                    'Đang gửi tọa độ & sinh tồn (${wear.heartRate > 0 ? '${wear.heartRate} BPM' : 'chờ PPG'}) tới người thân & 115.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFFFEE2E2), fontSize: 12),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF059669),
                    foregroundColor: Colors.white,
                    minimumSize: const Size(44, 46),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
                  ),
                  onPressed: () {
                    wear.cancelEmergency();
                    WatchSyncManager.instance.sendAlertCancelled();
                    _nav(WatchScreen.watchface);
                  },
                  child: const Text(
                    'ĐÃ AN TOÀN',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900),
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
