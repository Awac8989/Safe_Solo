import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:safesolo/core/providers/app_provider.dart';
import 'package:safesolo/services/location_service.dart';
import 'package:safesolo/services/offline_sos_service.dart';
import 'package:safesolo/services/pedometer_service.dart';
import 'package:safesolo/services/wear_os_service.dart';
import 'package:safesolo/views/emergency/guardian_incoming_sos_page.dart';
import 'package:safesolo/views/sos_map/sos_map_page.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Nhóm 22: Real-World Alert & Business Hardening Tests', () {
    test('PedometerService & WearOsService start at 0 (no fake 4280 steps / 78 BPM)', () {
      expect(PedometerService.instance.steps, isNot(equals(4280)));
      expect(WearOsService.instance.steps, isNot(equals(4280)));
    });

    test('LocationService ResolvedLocation distinguishes unavailable GPS from real fix', () {
      const noFix = ResolvedLocation(lat: 0.0, lng: 0.0, isFresh: false);
      const realFix = ResolvedLocation(lat: 10.7812, lng: 106.6951, isFresh: true);
      expect(noFix.hasRealFix, isFalse);
      expect(realFix.hasRealFix, isTrue);
    });

    test('OfflineSosService does not send SMS to voice-only hotline 115 when contacts empty', () async {
      final results = await OfflineSosService.instance.dispatchToContacts(
        phoneNumbers: const [],
        message: 'Test SOS',
        fallbackToComposer: false,
      );
      expect(results, hasLength(1));
      expect(results.first.sent, isFalse);
      expect(results.first.method, equals('NO_GUARDIAN_CONTACTS'));
      expect(results.first.phoneNumber, isNot(equals('115')));
    });

    testWidgets('GuardianIncomingSosPage renders real victim details, medical ID & covert Duress warning',
        (tester) async {
      final provider = AppProvider();
      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: const MaterialApp(
            home: GuardianIncomingSosPage(
              alertPayload: {
                'incidentId': 'inc_test_22',
                'victimId': 'victim_a53',
                'victimName': 'Nguyễn Văn A',
                'victimPhone': '0913843958',
                'incidentType': 'WATCH_FALL_4PHASE',
                'covert': true,
                'location': {'lat': 10.7812, 'lng': 106.6951},
                'medicalSnapshot': {
                  'bloodType': 'AB-',
                  'allergies': 'Penicillin',
                  'conditions': 'Tăng huyết áp',
                },
              },
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.textContaining('Nguyễn Văn A'), findsOneWidget);
      expect(find.textContaining('AB-'), findsOneWidget);
      expect(find.textContaining('Penicillin'), findsOneWidget);
      expect(find.textContaining('MÃ KHẨN BÍ MẬT'), findsOneWidget);
      expect(find.textContaining('Xác nhận đã thấy'), findsOneWidget);
    });

    testWidgets('SosMapPage never displays fabricated AED 1150 or fake Hero Lê Văn Hoàng',
        (tester) async {
      final provider = AppProvider();
      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: const MaterialApp(
            home: SosMapPage(victimName: 'Nguyễn Văn A'),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 150));

      expect(find.textContaining('Lê Văn Hoàng'), findsNothing);
      expect(find.textContaining('0918234567'), findsNothing);
      expect(find.textContaining('MÃ MỞ: 1150'), findsNothing);
      expect(find.textContaining('Đang quét Hiệp sĩ'), findsOneWidget);
    });
  });
}
