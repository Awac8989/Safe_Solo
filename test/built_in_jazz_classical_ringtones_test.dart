import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:safesolo/core/app_theme.dart';
import 'package:safesolo/core/built_in_ringtones.dart';
import 'package:safesolo/core/providers/app_provider.dart';
import 'package:safesolo/views/settings/widgets/checkin_ringtone_sheet.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Built-in Royalty-Free Jazz Piano & Classical Ringtones', () {
    test('Catalog chứa đủ 4 bài Jazz Piano + 4 bài Cổ điển và mọi tệp res/raw/*.m4a đều tồn tại hợp lệ', () {
      final jazz = builtInRingtonesByGenre(BuiltInRingtoneGenre.jazzPiano);
      final classic = builtInRingtonesByGenre(BuiltInRingtoneGenre.classical);
      expect(jazz.length, equals(4));
      expect(classic.length, equals(4));
      expect(kBuiltInRingtones.length, equals(8));

      final seenIds = <String>{};
      final seenRes = <String>{};
      for (final track in kBuiltInRingtones) {
        expect(seenIds.add(track.id), isTrue, reason: 'Duplicate track id: ${track.id}');
        expect(seenRes.add(track.resName), isTrue, reason: 'Duplicate resName: ${track.resName}');
        expect(track.resName, matches(RegExp(r'^[a-z0-9_]+$')));
        expect(track.uri, equals('builtin://${track.resName}'));
        expect(findBuiltInRingtoneByUri(track.uri)?.id, equals(track.id));
        expect(
          checkinSoundStyleDisplayLabel('CUSTOM_SYSTEM_RINGTONE', soundUri: track.uri),
          equals(track.title),
        );

        final file = File('android/app/src/main/res/raw/${track.resName}.m4a');
        expect(file.existsSync(), isTrue, reason: 'Missing Android raw audio file: ${file.path}');
        expect(
          file.lengthSync(),
          greaterThan(50 * 1024),
          reason: 'Audio file ${file.path} unexpectedly small',
        );
      }
    });

    testWidgets('showCheckinRingtoneSheet hiển thị 2 tab Jazz Piano & Cổ điển, chọn bài & không overflow ở 360x780 (Light & Dark)', (tester) async {
      for (final isDark in [false, true]) {
        SharedPreferences.setMockInitialValues({});
        final errors = <FlutterErrorDetails>[];
        final prevOnError = FlutterError.onError;
        FlutterError.onError = (details) => errors.add(details);

        try {
          await tester.binding.setSurfaceSize(const Size(360, 780));
          final provider = AppProvider();
          provider.setUserForTest(
            User(
              id: 'u-ringtone-test',
              name: 'Đoàn Minh Quân',
              email: 'quan@safesolo.vn',
              phoneNumber: '0913843958',
              timerIntervalMinutes: 120,
              currentStatus: 'SAFE',
              quietHoursStart: '22:00',
              quietHoursEnd: '06:30',
              falseAlertGraceMinutes: 3,
            ),
          );

          await tester.pumpWidget(
            ChangeNotifierProvider.value(
              key: ValueKey('ringtone_provider_$isDark'),
              value: provider,
              child: MaterialApp(
                key: ValueKey('ringtone_app_$isDark'),
                theme: AppTheme.light,
                darkTheme: AppTheme.dark,
                themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
                home: Scaffold(
                  body: Builder(
                    builder: (ctx) => Center(
                      child: ElevatedButton(
                        key: const Key('open_ringtone_sheet_btn'),
                        onPressed: () => showCheckinRingtoneSheet(ctx),
                        child: const Text('Mở nhạc chuông'),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );

          await tester.tap(find.byKey(const Key('open_ringtone_sheet_btn')));
          await tester.pumpAndSettle();

          expect(find.byKey(const Key('ringtone_tab_jazz')), findsOneWidget);
          expect(find.byKey(const Key('ringtone_tab_classic')), findsOneWidget);
          expect(find.byKey(const Key('ringtone_track_jazz_brunch')), findsOneWidget);
          expect(find.byKey(const Key('ringtone_track_jazz_heliotrope')), findsOneWidget);

          // Select Jazz Brunch
          await tester.tap(find.byKey(const Key('ringtone_track_jazz_brunch')));
          await tester.pump(const Duration(milliseconds: 200));
          expect(provider.user?.checkinSoundStyle, equals('CUSTOM_SYSTEM_RINGTONE'));
          expect(provider.user?.checkinSoundUri, equals('builtin://ringtone_jazz_brunch'));

          // Switch to Classical tab and select Clair de Lune
          await tester.tap(find.byKey(const Key('ringtone_tab_classic')));
          await tester.pump();
          expect(find.byKey(const Key('ringtone_track_classic_clair_de_lune')), findsOneWidget);
          expect(find.byKey(const Key('ringtone_track_classic_nocturne')), findsOneWidget);
          expect(find.byKey(const Key('ringtone_track_classic_gymnopedie')), findsOneWidget);
          expect(find.byKey(const Key('ringtone_track_classic_fur_elise')), findsOneWidget);

          await tester.tap(find.byKey(const Key('ringtone_track_classic_clair_de_lune')));
          await tester.pump(const Duration(milliseconds: 200));
          expect(provider.user?.checkinSoundUri, equals('builtin://ringtone_classic_clair_de_lune'));

          // Drain TopToast timer
          await tester.pump(const Duration(seconds: 3));
        } finally {
          FlutterError.onError = prevOnError;
          await tester.binding.setSurfaceSize(null);
        }

        expect(errors, isEmpty, reason: 'Ringtone sheet (isDark=$isDark) had layout errors: $errors');
      }
    });
  });
}
