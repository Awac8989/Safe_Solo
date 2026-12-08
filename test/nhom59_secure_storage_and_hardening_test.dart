import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:safesolo/core/providers/step_persistence_helper.dart';
import 'package:safesolo/services/secure_credential_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Nhóm 59 (Gói E): SecureCredentialStore, StepPersistenceHelper & Android Manifest Hardening', () {
    test('SecureCredentialStore stores, reads, and clears authToken & PINs without plaintext SharedPreferences', () async {
      SharedPreferences.setMockInitialValues({});
      await SecureCredentialStore.instance.clearAll();

      expect(await SecureCredentialStore.instance.readAuthToken(), isNull);
      await SecureCredentialStore.instance.writeAuthToken('jwt-secure-token-59');
      await SecureCredentialStore.instance.writePin(SecureCredentialStore.keyDuressPin, '2580');

      expect(await SecureCredentialStore.instance.readAuthToken(), equals('jwt-secure-token-59'));
      expect(
        await SecureCredentialStore.instance.readPin(SecureCredentialStore.keyDuressPin),
        equals('2580'),
      );

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys(), isEmpty, reason: 'Credentials must not be written to plaintext SharedPreferences');

      await SecureCredentialStore.instance.writeAuthToken(null);
      expect(await SecureCredentialStore.instance.readAuthToken(), isNull);
    });

    test('StepPersistenceHelper restores today steps and ignores stale day records', () async {
      SharedPreferences.setMockInitialValues({});
      final now = DateTime(2026, 12, 8, 14, 0);
      await StepPersistenceHelper.save(
        StepSnapshot(
          stepsToday: 3450,
          caloriesBurnedToday: StepPersistenceHelper.estimateCalories(3450),
          stepBaseline: 1000,
          stepBaselineDayKey: StepPersistenceHelper.dayKeyOf(now),
          lastRawStepCount: 4450,
        ),
      );

      final prefs = await SharedPreferences.getInstance();
      final loadedToday = await StepPersistenceHelper.loadToday(prefs, now: now);
      expect(loadedToday, isNotNull);
      expect(loadedToday!.stepsToday, equals(3450));

      final loadedTomorrow = await StepPersistenceHelper.loadToday(
        prefs,
        now: now.add(const Duration(days: 1)),
      );
      expect(loadedTomorrow, isNull);
    });

    test('Plaintext PIN logging removed and AndroidManifest hardened', () {
      final watchSync = File('lib/services/watch_sync_manager.dart').readAsStringSync();
      expect(watchSync, isNot(contains('safePin=\$sPin')));
      expect(watchSync, isNot(contains('duressPin=\$dPin')));

      final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(manifest, contains('android:usesCleartextTraffic="false"'));
      expect(manifest, contains('android:allowBackup="false"'));
      expect(manifest, contains('android:networkSecurityConfig="@xml/network_security_config"'));
      expect(
        File('android/app/src/main/res/xml/network_security_config.xml').existsSync(),
        isTrue,
      );
    });
  });
}
