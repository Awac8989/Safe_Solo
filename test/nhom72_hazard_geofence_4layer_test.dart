import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:safesolo/core/providers/app_provider.dart';
import 'package:safesolo/models/hazard_report_model.dart';
import 'package:safesolo/models/live_journey_model.dart';
import 'package:safesolo/models/user_model.dart';
import 'package:safesolo/services/hazard_geofence_guard.dart';
import 'package:safesolo/views/community/hazard_feed_page.dart';
import 'package:safesolo/views/settings/settings_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  User buildUser({
    double lat = 10.9715,
    double lng = 106.6864,
    int hazardAlertRadiusMeters = 500,
    DateTime? locUpdatedAt,
  }) {
    return User(
      id: 'u_nhom72',
      name: 'Minh Quân',
      email: 'minhquandoan66@gmail.com',
      phoneNumber: '0900000001',
      timerIntervalMinutes: 720,
      currentStatus: 'SAFE',
      quietHoursStart: '23:00',
      quietHoursEnd: '06:30',
      falseAlertGraceMinutes: 3,
      hazardAlertRadiusMeters: hazardAlertRadiusMeters,
      lastKnownLocation: AppLocation(
        lat: lat,
        lng: lng,
        updatedAt: locUpdatedAt ?? DateTime.now(),
      ),
    );
  }

  group('Nhóm 72 (Lớp 3) — HazardGeofenceGuard, Realtime Socket Guard & UI', () {
    test('1. HazardGeofenceGuard blocks expired & out-of-radius hazards, allows nearby & forward LiveJourney corridor', () {
      final now = DateTime(2026, 12, 9, 14, 0);
      final userLoc = AppLocation(lat: 10.9715, lng: 106.6864, updatedAt: now);

      // 300m north (~0.0027 deg) -> allowed within 500m
      final nearHazard = HazardReportModel(
        id: 'h_near',
        authorName: 'A',
        title: 'Cây đổ cách 300m',
        category: HazardCategory.roadHazard,
        lat: 10.9742,
        lng: 106.6864,
        createdAt: now,
        expiresAt: now.add(const Duration(hours: 4)),
      );
      final dNear = HazardGeofenceGuard.evaluateBanner(
        hazard: nearHazard,
        userLocation: userLoc,
        userAlertRadiusMeters: 500,
        now: now,
      );
      expect(dNear.allowed, isTrue);
      expect(dNear.reason, 'PROXIMITY');
      expect(dNear.actualDistanceMeters, inInclusiveRange(250, 350));

      // 3km north -> blocked even if payload falsely claimed distanceKm: 0.2
      final farHazard = nearHazard.copyWith(
        id: 'h_far',
        lat: 10.9985,
        distanceKm: 0.2,
      );
      final dFar = HazardGeofenceGuard.evaluateBanner(
        hazard: farHazard,
        userLocation: userLoc,
        userAlertRadiusMeters: 500,
        now: now,
      );
      expect(dFar.allowed, isFalse);
      expect(dFar.reason, 'OUT_OF_RADIUS');

      // Expired hazard even 50m away -> blocked
      final expiredHazard = nearHazard.copyWith(
        id: 'h_exp',
        lat: 10.9719,
        expiresAt: now.subtract(const Duration(minutes: 1)),
      );
      final dExp = HazardGeofenceGuard.evaluateBanner(
        hazard: expiredHazard,
        userLocation: userLoc,
        userAlertRadiusMeters: 500,
        now: now,
      );
      expect(dExp.allowed, isFalse);
      expect(dExp.reason, 'EXPIRED');

      // LiveJourney heading north from (10.9715) to (10.9950): hazard 1.2km ahead on route -> allowed via JOURNEY_CORRIDOR
      final journey = LiveJourneyModel(
        id: 'j_1',
        destinationLabel: 'Nhà',
        currentLat: 10.9715,
        currentLng: 106.6864,
        destinationLat: 10.9950,
        destinationLng: 106.6864,
        durationMinutes: 20,
        startedAt: now,
        expectedArrivalAt: now.add(const Duration(minutes: 20)),
        status: 'IN_TRANSIT',
        shareToken: 'tok',
      );
      final aheadHazard = nearHazard.copyWith(id: 'h_ahead', lat: 10.9823); // ~1.2km north
      final dAhead = HazardGeofenceGuard.evaluateBanner(
        hazard: aheadHazard,
        userLocation: userLoc,
        userAlertRadiusMeters: 500,
        activeJourney: journey,
        now: now,
      );
      expect(dAhead.allowed, isTrue);
      expect(dAhead.reason, 'JOURNEY_CORRIDOR');

      // Hazard 1.2km BEHIND (south) -> blocked
      final behindHazard = nearHazard.copyWith(id: 'h_behind', lat: 10.9607);
      final dBehind = HazardGeofenceGuard.evaluateBanner(
        hazard: behindHazard,
        userLocation: userLoc,
        userAlertRadiusMeters: 500,
        activeJourney: journey,
        now: now,
      );
      expect(dBehind.allowed, isFalse);
    });

    test('2. AppProvider filters incoming Socket hazard:created by Haversine & removes immediately on hazard:resolved', () async {
      final provider = AppProvider();
      final now = DateTime.now();
      provider.setUserForTest(buildUser(lat: 10.9715, lng: 106.6864, hazardAlertRadiusMeters: 500));

      // 1) Distant hazard 10km away -> MUST be ignored completely (no banner, not added to feed)
      provider.handleIncomingHazardEvent('hazard:created', {
        'hazard': {
          'id': 'h_distant',
          'title': 'Ngập ở quận khác 10km',
          'category': 'FLOODING',
          'severity': 'P1_CRITICAL',
          'lat': 11.0615,
          'lng': 106.6864,
          'status': 'ACTIVE',
          'expiresAt': now.add(const Duration(hours: 4)).toIso8601String(),
        },
      });
      expect(provider.nearbyHazards, isEmpty);
      expect(provider.activeNearbyHazardBanner, isNull);

      // 2) Nearby hazard 250m away -> accepted into feed & triggers banner
      provider.handleIncomingHazardEvent('hazard:created', {
        'hazard': {
          'id': 'h_local_250',
          'title': 'Cây đổ cách 250m',
          'category': 'ROAD_HAZARD',
          'severity': 'P2_URGENT',
          'lat': 10.9737,
          'lng': 106.6864,
          'status': 'ACTIVE',
          'expiresAt': now.add(const Duration(hours: 4)).toIso8601String(),
        },
      });
      expect(provider.nearbyHazards.length, 1);
      expect(provider.activeNearbyHazardBanner?.id, 'h_local_250');

      // 3) Socket hazard:resolved -> immediately removes from feed & hides banner
      provider.handleIncomingHazardEvent('hazard:resolved', {
        'hazard': {'id': 'h_local_250', 'status': 'RESOLVED'},
      });
      expect(provider.nearbyHazards, isEmpty);
      expect(provider.activeNearbyHazardBanner, isNull);

      // 4) User changes alert radius setting to 1000m / 2000m / 300m
      await provider.setHazardAlertRadiusMeters(1000);
      expect(provider.hazardAlertRadiusMeters, 1000);
      await provider.setHazardAlertRadiusMeters(300);
      expect(provider.hazardAlertRadiusMeters, 300);
    });

    testWidgets('3. SettingsPage renders 4 hazard radius chips (300m, 500m, 1 km, 2 km) and updates provider', (tester) async {
      final provider = AppProvider();
      provider.setUserForTest(buildUser(hazardAlertRadiusMeters: 500));

      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: const MaterialApp(home: SettingsPage()),
        ),
      );
      await tester.pumpAndSettle();

      final tile = find.byKey(const Key('settings_hazard_radius_tile'));
      await tester.scrollUntilVisible(tile, 200, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('hazard_radius_chip_300')), findsOneWidget);
      expect(find.byKey(const Key('hazard_radius_chip_500')), findsOneWidget);
      expect(find.byKey(const Key('hazard_radius_chip_1000')), findsOneWidget);
      expect(find.byKey(const Key('hazard_radius_chip_2000')), findsOneWidget);

      await tester.tap(find.byKey(const Key('hazard_radius_chip_1000')));
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(provider.hazardAlertRadiusMeters, 1000);
    });

    testWidgets('4. HazardFeedPage shows nearby realtime hazard with TTL & crowd confirm/resolve actions', (tester) async {
      final provider = AppProvider();
      final now = DateTime.now();
      provider.setUserForTest(buildUser(lat: 10.9715, lng: 106.6864, hazardAlertRadiusMeters: 1000));
      provider.handleIncomingHazardEvent('hazard:created', {
        'hazard': {
          'id': 'h_feed_1',
          'authorName': 'Hiệp sĩ Minh',
          'title': 'Đường ngập sâu 50cm',
          'category': 'FLOODING',
          'severity': 'P1_CRITICAL',
          'lat': 10.9735,
          'lng': 106.6864,
          'confirmCount': 2,
          'resolvedCount': 1,
          'status': 'ACTIVE',
          'expiresAt': now.add(const Duration(hours: 3, minutes: 30)).toIso8601String(),
        },
      });

      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: const MaterialApp(home: HazardFeedPage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Đường ngập sâu 50cm'), findsOneWidget);
      expect(find.textContaining('Vẫn còn nguy hiểm (2)'), findsOneWidget);
      expect(find.textContaining('Đã an toàn (1)'), findsOneWidget);
      expect(find.byKey(const Key('hazard_feed_radius_2000')), findsOneWidget);
    });
  });
}
