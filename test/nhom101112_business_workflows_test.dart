import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:safesolo/core/providers/app_provider.dart';
import 'package:safesolo/views/journey/live_journey_setup_sheet.dart';
import 'package:safesolo/views/vault/vault_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  group('Nhóm 10, 11 & 12 — Business Workflow Flutter Tests', () {
    testWidgets('Nhóm 10: VaultPage displays Zero-Trust Break-Glass card & trigger button', (tester) async {
      final provider = AppProvider();

      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: const MaterialApp(
            home: VaultPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('vault_break_glass_card')), findsOneWidget);
      expect(find.byKey(const Key('vault_open_break_glass_config_btn')), findsOneWidget);
      expect(find.textContaining('Break-Glass'), findsWidgets);
    });

    testWidgets('Nhóm 12B: LiveJourneySetupSheet renders Safe Ride plate/provider/companion fields', (tester) async {
      final provider = AppProvider();

      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: LiveJourneySetupSheet(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final plateFinder = find.byKey(const Key('journey_license_plate_field'));
      final providerFinder = find.widgetWithText(TextField, 'Hãng xe (Grab / Be / Taxi)');
      final companionFinder = find.widgetWithText(TextField, 'Tên tài xế hoặc người hẹn gặp (tùy chọn)');

      expect(plateFinder, findsOneWidget);
      expect(providerFinder, findsOneWidget);
      expect(companionFinder, findsOneWidget);

      await tester.enterText(plateFinder, '51K-882.19');
      await tester.enterText(providerFinder, 'GrabCar');
      await tester.enterText(companionFinder, 'Nguyễn Văn Tài');
      await tester.pump();

      expect(find.text('51K-882.19'), findsOneWidget);
      expect(find.text('GrabCar'), findsOneWidget);
      expect(find.text('Nguyễn Văn Tài'), findsOneWidget);
    });

    test('Nhóm 12B: AppProvider.startLiveJourney accepts travelMode & rideInfo metadata cleanly', () async {
      final provider = AppProvider();

      final journey = await provider.startLiveJourney(
        destination: 'Chung cư Sunrise City Quận 7',
        durationMinutes: 25,
        travelMode: 'CAR_TAXI',
        rideInfo: const {
          'licensePlate': '51K-882.19',
          'transportProvider': 'GrabCar',
          'driverOrCompanionName': 'Nguyễn Văn Tài',
        },
      );

      expect(journey, isNotNull);
      expect(provider.activeJourney, isNotNull);
      expect(provider.activeJourney!.destinationLabel, 'Chung cư Sunrise City Quận 7');
      expect(provider.activeJourney!.isInTransit, isTrue);

      await provider.cancelLiveJourney();
    });
  });
}
