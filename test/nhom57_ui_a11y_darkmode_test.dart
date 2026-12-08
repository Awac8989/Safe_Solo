import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:safesolo/core/app_theme.dart';
import 'package:safesolo/core/providers/app_provider.dart';
import 'package:safesolo/core/widgets/main_navigation.dart';
import 'package:safesolo/services/offline_sync_engine.dart';

double _relativeLuminance(Color c) {
  double linearize(double ch) {
    return ch <= 0.03928
        ? ch / 12.92
        : math.pow((ch + 0.055) / 1.055, 2.4).toDouble();
  }

  final r = linearize(c.r);
  final g = linearize(c.g);
  final b = linearize(c.b);
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

double _contrastRatio(Color a, Color b) {
  final l1 = _relativeLuminance(a);
  final l2 = _relativeLuminance(b);
  final lighter = math.max(l1, l2);
  final darker = math.min(l1, l2);
  return (lighter + 0.05) / (darker + 0.05);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Nhóm 57 (Gói C): WCAG AA contrast, Dark Mode, High Contrast & A11y', () {
    test('AppColors.primary & textSecondary meet WCAG AA (>= 4.5:1) contrast', () {
      final primaryOnWhite = _contrastRatio(AppColors.primary, Colors.white);
      final secondaryOnBg = _contrastRatio(AppColors.textSecondary, AppColors.background);
      final mutedOnBg = _contrastRatio(AppColors.textMuted, AppColors.background);

      expect(primaryOnWhite, greaterThanOrEqualTo(4.5),
          reason: 'AppColors.primary on white must pass WCAG AA (>= 4.5:1)');
      expect(secondaryOnBg, greaterThanOrEqualTo(4.5),
          reason: 'AppColors.textSecondary on background must pass WCAG AA');
      expect(mutedOnBg, greaterThanOrEqualTo(4.5),
          reason: 'AppColors.textMuted on background must pass WCAG AA');
    });

    test('AppTheme.highContrast is a real high-contrast black theme distinct from dark', () {
      final hc = AppTheme.highContrast;
      final dark = AppTheme.dark;

      expect(hc.scaffoldBackgroundColor, equals(Colors.black));
      expect(hc.scaffoldBackgroundColor, isNot(equals(dark.scaffoldBackgroundColor)));
      expect(hc.colorScheme.onSurface, equals(Colors.white));
    });

    test('AppTextStyles.timer enforces tabular figures to prevent countdown jitter', () {
      final features = AppTextStyles.timer.fontFeatures;
      expect(features, isNotNull);
      expect(features, contains(const FontFeature.tabularFigures()));
    });

    test('Release ErrorWidget guard, Home SOS Semantics, and Web Admin A11y hooks exist', () {
      final mainSrc = File('lib/main.dart').readAsStringSync();
      expect(mainSrc, contains('if (kDebugMode)'));

      final homeSrc = File('lib/views/home/home_page.dart').readAsStringSync();
      expect(homeSrc, contains('Semantics('));
      expect(homeSrc, contains('disableAnimations'));

      final stylesCss = File('web-admin/src/styles.css').readAsStringSync();
      expect(stylesCss, contains('prefers-reduced-motion: reduce'));
      expect(stylesCss, contains('focus-visible'));

      final disasterModal =
          File('web-admin/src/components/DisasterBroadcastModal.tsx').readAsStringSync();
      expect(disasterModal, contains('role="dialog"'));
      expect(disasterModal, contains('aria-modal="true"'));
      expect(disasterModal, contains('"Escape"'));
    });

    testWidgets('MainNavigation displays global offline banner when offline and hides when online',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      OfflineSyncEngine.instance.isOfflineMode.value = false;
      OfflineSyncEngine.instance.pendingCount.value = 0;

      final provider = AppProvider();
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: provider,
          child: const MaterialApp(home: MainNavigation()),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('global_offline_banner')), findsNothing);

      OfflineSyncEngine.instance.isOfflineMode.value = true;
      OfflineSyncEngine.instance.pendingCount.value = 2;
      await tester.pump();

      expect(find.byKey(const Key('global_offline_banner')), findsOneWidget);
      expect(find.textContaining('2 thao tác chờ đồng bộ'), findsOneWidget);

      OfflineSyncEngine.instance.isOfflineMode.value = false;
      OfflineSyncEngine.instance.pendingCount.value = 0;
      await tester.pump();

      expect(find.byKey(const Key('global_offline_banner')), findsNothing);
    });
  });
}
