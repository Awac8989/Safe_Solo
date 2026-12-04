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
import 'widgets/watch_checkin_and_journey_overlays.dart';
import 'widgets/watch_hero_and_cpr_views.dart';
import 'widgets/watch_rescue_and_ice_overlays.dart';

/// 6 tile chính xoay vòng trên Galaxy Watch 5 + 5 overlay ngữ cảnh khẩn cấp
enum WatchScreen {
  watchface, // Tile 1: An toàn (Countdown thật, Mood/Snooze, HR/Steps, SOS, Covert 5-tap)
  mission,   // Tile 2: Nhiệm vụ Hiệp sĩ (La bàn + HeroShield 5p) / Hành trình / CPR 50Hz
  dashboard, // Tile 3: Bước chân hợp nhất, mục tiêu, kcal/km, nhịp bước
  health,    // Tile 4: Sinh tồn (HR, SpO2, HRV, Barometer, đo 10s BioActive, Khiên ngủ đêm)
  stroke,    // Tile 5: Khiên Đột quỵ (BE-FAST Giơ tay, Giọng nói, Giờ Vàng 4.5h)
  medical,   // Tile 6: Y tế I.C.E QR (115), Tìm ĐT, Ghép nối Bluetooth/QR
  checkin,   // Alias chuyển nhanh về check-in tâm trạng trên Home
  warning,   // Overlay 1: Đếm ngược té ngã 15s / Xác nhận an toàn
  sos,       // Overlay 2: Victim Live Rescue HUD & điều phối TOC 115 + nút mở I.C.E QR
}

const List<WatchScreen> kRoutineScreens = [
  WatchScreen.watchface,
  WatchScreen.dashboard,
  WatchScreen.health,
  WatchScreen.stroke,
  WatchScreen.medical,
  WatchScreen.mission,
];

const List<WatchScreen> kWatchScreens = [
  WatchScreen.watchface,
  WatchScreen.mission,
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
  WatchScreen.mission: 'Nhiệm vụ',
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
  bool _showMedicalIceQr = false;
  bool _showCprCoach = false;
  bool _dismissedDisasterOverlay = false;
  bool _dismissedCheckinOverlay = false;
  bool _showPinPad = false;
  String _enteredPin = '';
  String? _pinError;

  // Nhóm 34: Covert Duress 5-tap & Rotary Bezel / Double-Twist subscriptions
  final List<DateTime> _covertTapTimestamps = [];
  StreamSubscription<double>? _rotarySub;
  StreamSubscription<DateTime>? _doubleTwistSub;
  DateTime _lastRotaryNavAt = DateTime.fromMillisecondsSinceEpoch(0);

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
      unawaited(WatchSyncManager.instance.fetchActiveWatchContext());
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

  void _showTransientBanner(String text, {int seconds = 3}) {
    if (!mounted) return;
    setState(() => _statusBanner = text);
    _bannerTimer?.cancel();
    _bannerTimer = Timer(Duration(seconds: seconds), () {
      if (mounted) setState(() => _statusBanner = null);
    });
  }

  void _handleClockCovertTap() {
    final sync = WatchSyncManager.instance;
    if (!sync.covertFiveTapEnabled) return;
    final now = DateTime.now();
    _covertTapTimestamps.removeWhere((t) => now.difference(t).inMilliseconds > 2500);
    _covertTapTimestamps.add(now);
    if (_covertTapTimestamps.length >= 5) {
      _covertTapTimestamps.clear();
      // Kích hoạt Covert Duress SOS ngầm — chỉ rung 1 nhịp siêu nhẹ 30ms, GIỮ NGUYÊN mặt đồng hồ bình thường!
      WatchHardwareSensorService.instance.triggerWatchHapticPattern('covert_ack');
      WearOsService.instance.triggerDuressSilentSos(userId: sync.pairedUserId);
      unawaited(() async {
        final gps = await WatchHardwareSensorService.instance.getWatchSingleFixLocation();
        sync.emitCovertSosUpdate(
          lat: gps?['lat'],
          lng: gps?['lng'],
          heartRate: WearOsService.instance.heartRate,
        );
      }());
    }
  }

  void _wireCallbacks() {
    final sync = WatchSyncManager.instance;
    final wear = WearOsService.instance;
    final ped = PedometerService.instance;
    final stroke = StrokeDefenseService.instance;
    final guardian = SoloHealthGuardianService.instance;
    final fusion = FallFusionEngine.instance;
    final timelock = StrokeTimelockService.instance;
    final hw = WatchHardwareSensorService.instance;

    sync.addListener(_onServiceChanged);
    wear.addListener(_onServiceChanged);
    ped.addListener(_onServiceChanged);
    stroke.addListener(_onServiceChanged);
    guardian.addListener(_onServiceChanged);
    fusion.addListener(_onServiceChanged);
    timelock.addListener(_onServiceChanged);

    _rotarySub = hw.rotaryScrollStream.listen((delta) {
      if (!mounted) return;
      if (_screen == WatchScreen.warning ||
          _screen == WatchScreen.sos ||
          _showCprCoach ||
          _showMedicalIceQr ||
          _showQrModal) {
        return;
      }
      final now = DateTime.now();
      if (now.difference(_lastRotaryNavAt).inMilliseconds < 240) return;
      _lastRotaryNavAt = now;
      final idx = kRoutineScreens.indexOf(
        kRoutineScreens.contains(_screen) ? _screen : WatchScreen.watchface,
      );
      if (delta > 0 && idx < kRoutineScreens.length - 1) {
        _nav(kRoutineScreens[idx + 1]);
      } else if (delta < 0 && idx > 0) {
        _nav(kRoutineScreens[idx - 1]);
      }
    });

    _doubleTwistSub = hw.doubleTwistStream.listen((_) {
      if (!mounted || !sync.doubleTwistCheckinEnabled) return;
      if (_screen == WatchScreen.warning || _screen == WatchScreen.sos) return;
      hw.triggerWatchHapticPattern('checkin_l1');
      sync.clearActiveCheckinAlarm();
      sync.emitDeadmanCheckin(
        mood: 'Cử chỉ lắc cổ tay (DOUBLE_TWIST)',
        userId: sync.pairedUserId,
      );
      _showTransientBanner('✓ Điểm danh rảnh tay (Lắc cổ tay)!');
    });

    sync.onTimerSyncReceived = (_, __) {
      if (mounted) setState(() {});
    };

    sync.onCheckinAlarmReceived = (alarm) {
      if (!mounted) return;
      final isOverdue = alarm['isOverdue'] == true;
      hw.triggerWatchHapticPattern(isOverdue ? 'checkin_l3_alarm' : 'checkin_l1');
      setState(() => _dismissedCheckinOverlay = false);
    };

    sync.onRouteDeviationCheckReceived = (_) {
      if (!mounted) return;
      hw.triggerWatchHapticPattern('checkin_l3_alarm');
      setState(() {});
    };

    sync.onDisasterAlertReceived = (_) {
      if (!mounted) return;
      hw.triggerWatchHapticPattern('disaster_alert');
      setState(() => _dismissedDisasterOverlay = false);
    };

    sync.onHeroDispatchReceived = (_) {
      if (!mounted) return;
      hw.triggerWatchHapticPattern('hero_dispatch');
      setState(() {});
    };

    sync.onRescueHudUpdated = (hud) {
      if (!mounted) return;
      final status = hud['status']?.toString().toUpperCase() ?? '';
      if (status == 'ON_SCENE' || status == 'ESCALATED_115') {
        hw.triggerWatchHapticPattern('hero_arriving');
      }
      setState(() {});
    };

    sync.onCprSyncReceived = (_) {
      if (!mounted) return;
      setState(() => _showCprCoach = true);
    };

    sync.onAlertCancelledReceived = () {
      if (!mounted) return;
      _graceTimer?.cancel();
      if (_screen == WatchScreen.warning || _screen == WatchScreen.sos) {
        _nav(WatchScreen.watchface);
      }
      _showTransientBanner('Đã hủy cảnh báo an toàn');
    };

    sync.onOpenMedicalIceRequested = () {
      if (!mounted) return;
      setState(() => _showMedicalIceQr = true);
    };

    sync.onCovertSosAckReceived = (_) {
      hw.triggerWatchHapticPattern('covert_ack');
    };

    sync.onTocDispatchAckReceived = (payload) {
      if (!mounted) return;
      final unit = payload['ambulanceUnit']?.toString();
      final msg = payload['message']?.toString() ??
          (unit != null && unit.isNotEmpty
              ? 'Cứu hộ $unit đã tiếp nhận tín hiệu SOS!'
              : 'Trung tâm 115 / Người thân đã tiếp nhận tín hiệu SOS!');
      setState(() {
        _tocAckMessage = msg;
      });
      _showTransientBanner(msg, seconds: 4);
    };

    sync.onFindWatchPingReceived = () {
      if (!mounted) return;
      hw.triggerWatchHapticPattern('hero_dispatch');
      _showTransientBanner('Điện thoại đang tìm đồng hồ!', seconds: 4);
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
    _rotarySub?.cancel();
    _doubleTwistSub?.cancel();
    _pageController.dispose();
    WatchSyncManager.instance.removeListener(_onServiceChanged);
    WearOsService.instance.removeListener(_onServiceChanged);
    PedometerService.instance.removeListener(_onServiceChanged);
    StrokeDefenseService.instance.removeListener(_onServiceChanged);
    SoloHealthGuardianService.instance.removeListener(_onServiceChanged);
    FallFusionEngine.instance.removeListener(_onServiceChanged);
    StrokeTimelockService.instance.removeListener(_onServiceChanged);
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

                    // Nhóm 34: 5 Dynamic Context Overlays (ưu tiên từ thấp đến cao)
                    if (_screen != WatchScreen.warning &&
                        _screen != WatchScreen.sos &&
                        WatchSyncManager.instance.activeCheckinAlarm != null &&
                        !_dismissedCheckinOverlay)
                      WatchCheckinAlarmOverlay(
                        side: side,
                        hPad: horizontalPad,
                        alarm: WatchSyncManager.instance.activeCheckinAlarm!,
                        onCheckin: (mood) {
                          WatchSyncManager.instance.clearActiveCheckinAlarm();
                          WatchSyncManager.instance.emitDeadmanCheckin(
                            mood: mood,
                            userId: WatchSyncManager.instance.pairedUserId,
                          );
                          _showTransientBanner('✓ Đã điểm danh ($mood)!');
                        },
                        onSnooze: (mins) {
                          WatchSyncManager.instance.emitDeadmanSnooze(snoozeMinutes: mins);
                          _showTransientBanner('Đã hoãn +$mins phút');
                        },
                        onDismiss: () => setState(() => _dismissedCheckinOverlay = true),
                      ),

                    if (_screen != WatchScreen.warning &&
                        _screen != WatchScreen.sos &&
                        WatchSyncManager.instance.activeDisasterAlert != null &&
                        !_dismissedDisasterOverlay)
                      WatchDisasterAlertOverlay(
                        side: side,
                        hPad: horizontalPad,
                        alert: WatchSyncManager.instance.activeDisasterAlert!,
                        onSafeAck: () async {
                          final alertId = WatchSyncManager.instance.activeDisasterAlert?['alertId']?.toString() ?? '';
                          final gps = await WatchHardwareSensorService.instance.getWatchSingleFixLocation();
                          WatchSyncManager.instance.emitDisasterSafeAck(
                            alertId: alertId,
                            status: 'SAFE',
                            lat: gps?['lat'],
                            lng: gps?['lng'],
                          );
                          _showTransientBanner('✓ Đã báo An toàn tới Người thân!');
                        },
                        onNeedHelp: () async {
                          final alertId = WatchSyncManager.instance.activeDisasterAlert?['alertId']?.toString() ?? '';
                          final gps = await WatchHardwareSensorService.instance.getWatchSingleFixLocation();
                          WatchSyncManager.instance.emitDisasterSafeAck(
                            alertId: alertId,
                            status: 'NEED_HELP',
                            lat: gps?['lat'],
                            lng: gps?['lng'],
                          );
                          _triggerImmediateSos();
                        },
                        onDismiss: () => setState(() => _dismissedDisasterOverlay = true),
                      ),

                    if (_screen != WatchScreen.warning &&
                        _screen != WatchScreen.sos &&
                        WatchSyncManager.instance.activeRouteDeviation != null)
                      WatchRouteDeviationOverlay(
                        side: side,
                        hPad: horizontalPad,
                        deviation: WatchSyncManager.instance.activeRouteDeviation!,
                        onSafe: () {
                          WatchSyncManager.instance.clearActiveRouteDeviation();
                          WatchSyncManager.instance.emitJourneyCheckSafe();
                          _showTransientBanner('✓ Đã xác nhận hành trình an toàn!');
                        },
                        onTriggerSos: () {
                          WatchSyncManager.instance.clearActiveRouteDeviation();
                          _triggerImmediateSos();
                        },
                      ),

                    if (WatchSyncManager.instance.activeHeroDispatch != null)
                      WatchHeroDispatchOverlay(
                        side: side,
                        hPad: horizontalPad,
                        dispatch: WatchSyncManager.instance.activeHeroDispatch!,
                        onAccept: () async {
                          final incId = WatchSyncManager.instance.activeHeroDispatch?['incidentId']?.toString() ?? '';
                          final gps = await WatchHardwareSensorService.instance.getWatchSingleFixLocation();
                          WatchSyncManager.instance.emitHeroAcceptIncident(
                            incId,
                            lat: gps?['lat'],
                            lng: gps?['lng'],
                          );
                          _nav(WatchScreen.mission);
                          _showTransientBanner('✓ Đã nhận ca cứu hộ!');
                        },
                        onDecline: () {
                          final incId = WatchSyncManager.instance.activeHeroDispatch?['incidentId']?.toString() ?? '';
                          WatchSyncManager.instance.emitHeroDeclineIncident(incId);
                        },
                      ),

                    if (_showCprCoach)
                      WatchCprCoachOverlay(
                        side: side,
                        hPad: horizontalPad,
                        incidentId: WatchSyncManager.instance.activeHeroMission?['incidentId']?.toString(),
                        onClose: () => setState(() => _showCprCoach = false),
                      ),

                    if (_showMedicalIceQr)
                      WatchMedicalIceQrOverlay(
                        side: side,
                        hPad: horizontalPad,
                        onClose: () => setState(() => _showMedicalIceQr = false),
                      ),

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
              WatchContextMissionTile(
                hPad: hPad,
                onOpenCprCoach: () => setState(() => _showCprCoach = true),
                onOpenDisasterOverlay: () => setState(() => _dismissedDisasterOverlay = false),
                onTriggerSos: () => _nav(WatchScreen.warning),
              ),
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
        GestureDetector(
          key: const Key('watch_clock_covert_trigger'),
          behavior: HitTestBehavior.opaque,
          onTap: _handleClockCovertTap,
          child: Text(
            '$hh:$mm',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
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
    final deadline = sync.syncedNextDeadline ?? app?.effectiveNextDeadline;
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
              'Đọc to: "${StrokeDefenseService.speechPromptSentence}" (${stroke.speechSecondsLeft}s)',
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
          const SizedBox(height: 5),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  key: const Key('watch_tile_open_ice_qr_btn'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFDC2626),
                    foregroundColor: Colors.white,
                    minimumSize: const Size(44, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: () => setState(() => _showMedicalIceQr = true),
                  icon: const Icon(Icons.qr_code_2_rounded, size: 14),
                  label: const Text(
                    'QR I.C.E',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('watch_find_phone_btn'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF7DD3FC),
                    side: const BorderSide(color: Color(0xFF0284C7)),
                    minimumSize: const Size(44, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: () {
                    sync.sendFindPhonePing();
                    _showTransientBanner('Đang đổ chuông tìm ĐT...');
                  },
                  icon: const Icon(Icons.phone_android_rounded, size: 14),
                  label: const Text(
                    'Tìm ĐT',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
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
    final side = math.min(MediaQuery.sizeOf(context).width, MediaQuery.sizeOf(context).height);
    final isCompact = side < 240;
    final btnW = isCompact ? 38.0 : 44.0;
    final btnH = isCompact ? 29.0 : 38.0;

    return Container(
      key: const Key('watch_pin_pad_overlay'),
      color: Colors.black,
      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: isCompact ? 6 : 10),
      child: Center(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Nhập PIN hủy SOS',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: isCompact ? 11 : 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                _enteredPin.padRight(4, '•'),
                style: TextStyle(
                  color: const Color(0xFF38BDF8),
                  fontSize: isCompact ? 15 : 18,
                  letterSpacing: 4,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (_pinError != null)
                Text(_pinError!, style: TextStyle(color: const Color(0xFFF87171), fontSize: isCompact ? 10 : 12)),
              const SizedBox(height: 3),
              for (final row in [
                ['1', '2', '3'],
                ['4', '5', '6'],
                ['7', '8', '9'],
                ['←', '0', '✕'],
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: row.map((k) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: SizedBox(
                          width: btnW,
                          height: btnH,
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF1E293B),
                              foregroundColor: Colors.white,
                              padding: EdgeInsets.zero,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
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
                            child: Text(k, style: TextStyle(fontSize: isCompact ? 12 : 14)),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // OVERLAY 2: VICTIM LIVE RESCUE HUD + THẺ Y TẾ I.C.E QR CẤP CỨU 115
  // ---------------------------------------------------------------------------
  Widget _buildActiveSosOverlay(double side, double hPad) {
    final wear = WearOsService.instance;
    final sync = WatchSyncManager.instance;
    return WatchVictimRescueHudOverlay(
      side: side,
      hPad: hPad,
      rescueHud: sync.activeVictimRescueHud,
      tocAckMessage: _tocAckMessage,
      onOpenMedicalIce: () => setState(() => _showMedicalIceQr = true),
      onCancelSafe: () {
        wear.cancelEmergency();
        sync.sendAlertCancelled();
        _nav(WatchScreen.watchface);
      },
    );
  }
}
