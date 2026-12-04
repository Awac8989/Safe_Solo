import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:safesolo/models/watch_protocol.dart';
import 'package:safesolo/services/watch_cpr_dsp_engine.dart';
import 'package:safesolo/services/watch_sync_manager.dart';
import 'package:safesolo/services/wear_os_service.dart';
import 'package:safesolo/views/wear_os/wear_os_watch_page.dart';
import 'package:safesolo/views/wear_os/widgets/watch_checkin_and_journey_overlays.dart';
import 'package:safesolo/views/wear_os/widgets/watch_hero_and_cpr_views.dart';
import 'package:safesolo/views/wear_os/widgets/watch_rescue_and_ice_overlays.dart';

void main() {
  group('Nhóm 34 — Galaxy Watch 5 (SM-R900) Dual-Role Domain Workflows & Real 50Hz CPR DSP', () {
    setUp(() {
      WatchCprDspEngine.instance.resetState();
      WatchSyncManager.instance.setIsRunningOnWatch(true);
      WatchSyncManager.instance.clearActiveCheckinAlarm();
      WatchSyncManager.instance.clearActiveDisasterAlert();
      WatchSyncManager.instance.clearActiveHeroDispatch();
      WatchSyncManager.instance.clearActiveRouteDeviation();
      WatchSyncManager.instance.clearActiveHeroShieldPrompt();
    });

    tearDown(() {
      WatchCprDspEngine.instance.resetState();
    });

    test('[34F-1] WatchCprDspEngine accurately computes 110 BPM, ~5.5cm depth & 30:2 cycle on 50Hz sine physics wave', () {
      final cpr = WatchCprDspEngine.instance;
      cpr.startSession(incidentId: 'inc-34-cpr', enableTimers: false);

      // Generate 18 seconds of 50Hz sinusoidal chest compressions:
      // f = 110/60 = 1.8333 Hz, displacement D = 5.5 cm = 0.055 m
      // a(t) = (D/2) * (2*pi*f)^2 * sin(2*pi*f*t)
      const double fHz = 110.0 / 60.0;
      const double omega = 2.0 * math.pi * fHz;
      const double depthM = 0.055;
      const double ampMs2 = (depthM / 2.0) * omega * omega;
      const double g = 9.80665;

      // 17.5s * 50Hz = 875 samples (~32 compressions)
      for (int i = 0; i < 875; i++) {
        final tSec = i / 50.0;
        final aVertMs2 = ampMs2 * math.sin(omega * tSec);
        cpr.ingestAccelerometerSample(
          axG: 0.0,
          ayG: 0.0,
          azG: 1.0 + (aVertMs2 / g),
          timestampMs: i * 20,
          autoTriggerBreathingTimer: false,
        );
      }

      expect(cpr.totalCompressions, greaterThanOrEqualTo(30));
      expect(cpr.cyclesCount, greaterThanOrEqualTo(1));
      expect(cpr.currentRateBpm, inInclusiveRange(104.0, 116.0));
      expect(cpr.currentDepthCm, inInclusiveRange(4.7, 6.4));
      expect(cpr.recoilQualityPct, greaterThanOrEqualTo(80.0));
      expect(cpr.cprQualityScore, greaterThanOrEqualTo(80));
      expect(cpr.toTelemetryMap()['source'], 'WATCH_5_ACCEL_50HZ');
    });

    test('[34F-2] WatchCprDspEngine stays accurate with 30-degree tilted wrist (orientation-invariant gravity projection)', () {
      final cpr = WatchCprDspEngine.instance;
      cpr.startSession(enableTimers: false);

      const double fHz = 110.0 / 60.0;
      const double omega = 2.0 * math.pi * fHz;
      const double ampG = ((0.055 / 2.0) * omega * omega) / 9.80665;
      const double tiltRad = 30.0 * math.pi / 180.0;
      final sinT = math.sin(tiltRad);
      final cosT = math.cos(tiltRad);

      for (int i = 0; i < 400; i++) {
        final tSec = i / 50.0;
        final dynG = ampG * math.sin(omega * tSec);
        final totalAlongVert = 1.0 + dynG;
        cpr.ingestAccelerometerSample(
          axG: totalAlongVert * sinT,
          ayG: 0.0,
          azG: totalAlongVert * cosT,
          timestampMs: i * 20,
          autoTriggerBreathingTimer: false,
        );
      }

      expect(cpr.totalCompressions, greaterThanOrEqualTo(12));
      expect(cpr.currentRateBpm, inInclusiveRange(104.0, 116.0));
      expect(cpr.currentDepthCm, inInclusiveRange(4.6, 6.5));
    });

    test('[34F-3] sendAlertCancelled emits WatchSender.watch when running on Watch', () {
      final sync = WatchSyncManager.instance;
      sync.setIsRunningOnWatch(true);
      sync.sendAlertCancelled(reason: 'watch_cancel_test');
      expect(sync.lastPacket?.action, WatchAction.alertCancelled);
      expect(sync.lastPacket?.sender, WatchSender.watch);
    });

    testWidgets('[34F-4] Circular SM-R900 (192x192dp @ 1.15x) renders all 6 Tiles & 5 Overlays with ZERO overflow', (tester) async {
      await tester.binding.setSurfaceSize(const Size(192, 192));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final sync = WatchSyncManager.instance;
      await sync.sendMedicalProfileSync(
        fullName: 'Nguyen Minh An',
        birthYear: '1999',
        citizenId: '079099001234',
        bloodType: 'O+',
        allergies: 'Penicillin',
        conditions: 'Hen suyen nhe',
        medications: 'Ventolin',
        emergencyPhone: '0901234567',
        emergencyName: 'Me',
        insuranceProvider: 'BHYT',
        insuranceNumber: 'DN479001122',
      );

      Widget wrapWatch(Widget child) => MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(192, 192),
                textScaler: TextScaler.linear(1.15),
              ),
              child: Scaffold(backgroundColor: Colors.black, body: child),
            ),
          );

      // 1. Tile 2 (Context Mission Tile — calm state & Hero active state)
      await tester.pumpWidget(
        wrapWatch(
          WatchContextMissionTile(
            hPad: 16,
            onOpenCprCoach: () {},
            onOpenDisasterOverlay: () {},
            onTriggerSos: () {},
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('watch_open_cpr_coach_btn')), findsOneWidget);

      // 2. Check-in Alarm Overlay (L3 Overdue)
      await tester.pumpWidget(
        wrapWatch(
          WatchCheckinAlarmOverlay(
            side: 192,
            hPad: 16,
            alarm: const {'tier': 3, 'isOverdue': true, 'message': 'Quá hạn điểm danh 15 phút'},
            onCheckin: (_) {},
            onSnooze: (_) {},
            onDismiss: () {},
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('watch_checkin_alarm_overlay')), findsOneWidget);

      // 3. Live Journey Route Deviation 30s Overlay
      await tester.pumpWidget(
        wrapWatch(
          WatchRouteDeviationOverlay(
            side: 192,
            hPad: 16,
            deviation: const {'reason': 'Lệch lộ trình > 300m', 'graceSeconds': 30},
            onSafe: () {},
            onTriggerSos: () {},
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('watch_route_deviation_overlay')), findsOneWidget);

      // 4. Disaster Alert Overlay
      await tester.pumpWidget(
        wrapWatch(
          WatchDisasterAlertOverlay(
            side: 192,
            hPad: 16,
            alert: const {
              'alertId': 'd-34',
              'title': 'Ngập sâu Ngã Tư Địa Chất',
              'severity': 'CRITICAL',
              'address': 'TP. Hồ Chí Minh',
              'safetyAdvice': 'Di chuyển lên tầng cao',
            },
            onSafeAck: () {},
            onNeedHelp: () {},
            onDismiss: () {},
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('watch_disaster_alert_overlay')), findsOneWidget);

      // 5. Victim Live Rescue HUD Overlay + Medical ICE QR Overlay
      await tester.pumpWidget(
        wrapWatch(
          WatchVictimRescueHudOverlay(
            side: 192,
            hPad: 16,
            rescueHud: const {
              'status': 'EN_ROUTE',
              'heroName': 'Hiệp sĩ Minh',
              'distanceMeters': 240,
              'etaMinutes': 2,
              'handshakeCode': '4829',
            },
            tocAckMessage: null,
            onOpenMedicalIce: () {},
            onCancelSafe: () {},
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('watch_rescue_handshake_code')), findsOneWidget);
      expect(find.byKey(const Key('watch_sos_open_ice_qr_btn')), findsOneWidget);

      await tester.pumpWidget(
        wrapWatch(WatchMedicalIceQrOverlay(side: 192, hPad: 16, onClose: () {})),
      );
      await tester.pump();
      expect(find.byKey(const Key('watch_medical_ice_qr_overlay')), findsOneWidget);
      expect(find.textContaining('NHÓM MÁU: O+'), findsOneWidget);

      // 6. Hero Dispatch Overlay & Real 50Hz CPR Coach Overlay
      await tester.pumpWidget(
        wrapWatch(
          WatchHeroDispatchOverlay(
            side: 192,
            hPad: 16,
            dispatch: const {
              'incidentId': 'inc-h1',
              'incidentType': 'WATCH_FALL_4PHASE',
              'distanceKm': 0.8,
              'responderRoleOffered': 'PRIMARY',
              'approxAddress': 'Đường Yersin, Thủ Dầu Một',
            },
            onAccept: () {},
            onDecline: () {},
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('watch_hero_dispatch_overlay')), findsOneWidget);

      await tester.pumpWidget(
        wrapWatch(WatchCprCoachOverlay(side: 192, hPad: 16, incidentId: 'inc-h1', onClose: () {})),
      );
      await tester.pump();
      expect(find.byKey(const Key('watch_cpr_coach_overlay')), findsOneWidget);
    });

    testWidgets('[34F-5] 5 rapid taps on Watch clock triggers Covert DURESS_SOS silently without red SOS screen', (tester) async {
      await tester.binding.setSurfaceSize(const Size(396, 396));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final sync = WatchSyncManager.instance;
      sync.setCovertFiveTapEnabled(true);
      WearOsService.instance.cancelEmergency();

      await tester.pumpWidget(
        const MaterialApp(home: WearOsWatchPage(initialScreen: WatchScreen.watchface)),
      );
      await tester.pump();

      final clockFinder = find.byKey(const Key('watch_clock_covert_trigger'));
      expect(clockFinder, findsOneWidget);

      for (int i = 0; i < 5; i++) {
        await tester.tap(clockFinder);
        await tester.pump(const Duration(milliseconds: 120));
      }

      // Must emit covert packet while staying calmly on normal watchface (NO red SOS overlay!)
      expect(find.byKey(const Key('watch_victim_rescue_hud_overlay')), findsNothing);
      expect(find.text('An toàn'), findsOneWidget);
      expect(
        sync.recentPackets.any(
          (p) => p.action == WatchAction.duressSos || p.action == WatchAction.covertSosUpdate,
        ),
        isTrue,
      );
    });
  });
}
