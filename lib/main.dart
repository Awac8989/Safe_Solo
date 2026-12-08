import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'l10n/app_localizations.dart';

import 'core/app_theme.dart';
import 'core/constants.dart';
import 'core/providers/app_provider.dart';
import 'views/achievements/achievements_page.dart';
import 'views/auth/auth_page.dart';
import 'views/auth/profile_setup_page.dart';
import 'views/medical/medical_page.dart';
import 'views/messenger/messenger_page.dart';
import 'views/network/network_page.dart';
import 'views/onboarding/onboarding_page.dart';
import 'views/permissions/permissions_page.dart';
import 'views/security/security_page.dart';
import 'views/settings/settings_page.dart';
import 'views/stealth/stealth_page.dart';
import 'views/watch/smartwatch_connection_page.dart';
import 'views/wear_os/wear_os_watch_page.dart';
import 'views/vault/vault_page.dart';
import 'views/emergency/first_aid_guide_page.dart';
import 'views/emergency/solocare_ai_sheet.dart';
import 'views/emergency/checkin_alarm_page.dart';
import 'views/journey/active_journey_page.dart';
import 'views/community/hazard_feed_page.dart';
import 'views/community/safety_guides_page.dart';
import 'views/audio/fake_call_screen.dart';
import 'views/heroes/hero_workspace_page.dart';
import 'views/community/accident_report_page.dart';
import 'views/settings/app_user_guide_page.dart';
import 'views/settings/defense_demo_sandbox_page.dart';
import 'views/medical/lockscreen_medical_card_page.dart';
import 'views/medical/blood_relay_page.dart';
import 'views/emergency/safepoints_map_page.dart';
import 'views/notifications/notification_center_page.dart';
import 'views/medical/vneid_nfc_scan_page.dart';
import 'views/medical/drug_shield_page.dart';
import 'views/emergency/cpr_coach_screen.dart';
import 'views/circle/family_circle_hub_page.dart';
import 'services/widget_service.dart';
import 'services/tflite_ai_engine.dart';
import 'services/edge_ml_suite_service.dart';
import 'services/offline_sync_engine.dart';
import 'services/watch_sync_manager.dart';
import 'core/widgets/app_shell.dart';
import 'core/widgets/main_navigation.dart';

/// Nhóm 58 P0-3: Top-level FCM Background Handler khi ứng dụng bị tắt nền/khóa màn hình.
/// An toàn tuyệt đối nếu chưa cấu hình google-services.json (không crash).
@pragma('vm:entry-point')
Future<void> safesoloFcmBackgroundHandler(RemoteMessage message) async {
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp();
    }
    debugPrint('[FCM Background] type=${message.data['type']} id=${message.messageId}');
  } catch (e) {
    debugPrint('[FCM Background] Skipped safely (Firebase unconfigured): $e');
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!WatchSyncManager.kIsTesting) {
    try {
      FirebaseMessaging.onBackgroundMessage(safesoloFcmBackgroundHandler);
    } catch (e) {
      debugPrint('FCM background handler registration skipped: $e');
    }
  }
  await AppConstants.loadPersistedBaseUrl();
  unawaited(TfLiteAiEngine.instance.initialize());
  unawaited(EdgeMlSuiteService.instance.initialize());
  unawaited(OfflineSyncEngine.instance.initialize());
  if (!kIsWeb) {
    unawaited(
      const MethodChannel('com.example.safesolo/watch_native')
          .invokeMethod('syncWearServerConfig', {
            'backendBaseUrl': AppConstants.backendBaseUrl,
          })
          .catchError((_) => null),
    );
  }
  try {
    await WidgetService.initialize(onAction: (action) {
      final navContext = AppConstants.navigatorKey.currentContext;
      if (navContext != null) {
        final provider = navContext.read<AppProvider>();
        if (action == 'checkin') {
          provider.checkIn();
        } else if (action == 'sos') {
          unawaited(
            provider.triggerUnifiedSos(
              incidentType: 'WIDGET_SOS_P1',
              severityLevel: 'P1_CRITICAL',
              details: 'Kích hoạt SOS khẩn cấp trực tiếp từ Home Screen Widget',
              openSosMap: true,
            ),
          );
        } else if (action == 'circle' || action == 'ping_circle' || action == 'share_location') {
          AppConstants.navigatorKey.currentState?.pushNamed('/family-circle');
        } else if (action == 'medical') {
          AppConstants.navigatorKey.currentState?.pushNamed('/lockscreen-medical');
        }
      }
    });
  } catch (e) {
    debugPrint('WidgetService init failed: $e');
  }
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    debugPrint('FLUTTER GLOBAL ERROR: ${details.exceptionAsString()}');
    debugPrint('FLUTTER OVERFLOW SUMMARY: ${details.summary}');
    debugPrint('FLUTTER OVERFLOW CONTEXT: ${details.context}');
    debugPrint('FLUTTER STACK: ${details.stack}');
  };
  ErrorWidget.builder = (details) {
    debugPrint('FLUTTER BUILD ERROR: ${details.exceptionAsString()}');
    if (kDebugMode) {
      return Material(
        color: Colors.red.shade900,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: SingleChildScrollView(
            child: Text(
              'Lỗi giao diện:\n${details.exceptionAsString()}\n\n${details.stack}',
              style: const TextStyle(color: Colors.white, fontSize: 13),
            ),
          ),
        ),
      );
    }
    return const Material(
      color: Color(0xFF0F172A),
      child: Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.shield_outlined, color: Color(0xFF34D399), size: 40),
              SizedBox(height: 12),
              Text(
                'Đã xảy ra sự cố hiển thị tạm thời.\nVui lòng quay lại hoặc mở lại màn hình này.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white, fontSize: 14, height: 1.45),
              ),
            ],
          ),
        ),
      ),
    );
  };
  runApp(const SafeSoloApp());
}

class SafeSoloApp extends StatelessWidget {
  const SafeSoloApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => AppProvider(),
      child: Selector<AppProvider, ({bool isDarkMode, String languageName})>(
        selector: (_, provider) => (
          isDarkMode: provider.isDarkMode,
          languageName: provider.language.name,
        ),
        builder: (context, themeLocale, _) {
          return MaterialApp(
            navigatorKey: AppConstants.navigatorKey,
            debugShowCheckedModeBanner: false,
            title: 'SafeSolo',
            theme: AppTheme.light,
            darkTheme: AppTheme.dark,
            themeMode: themeLocale.isDarkMode ? ThemeMode.dark : ThemeMode.light,
            localizationsDelegates: [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: const [
              Locale('vi'),
              Locale('en'),
            ],
            locale: themeLocale.languageName == 'vi'
                ? const Locale('vi')
                : const Locale('en'),
            home: const _AppGate(),
            routes: {
              '/auth': (_) => const AuthPage(),
              '/profile-setup': (_) => const ProfileSetupPage(),
              '/onboarding': (_) => const OnboardingPage(),
              '/permissions': (_) => const PermissionsPage(),
              '/medical': (_) => const MedicalPage(),
              '/messenger': (_) => const MessengerPage(),
              '/network': (_) => const NetworkPage(),
              '/security': (_) => const SecurityPage(),
              '/stealth': (_) => const StealthPage(),
              '/vault': (_) => const VaultPage(),
              '/achievements': (_) => const AchievementsPage(),
              '/settings': (_) => const SettingsPage(),
              '/smartwatch': (_) => const SmartwatchConnectionPage(),
              '/watch-details': (_) => const SmartwatchConnectionPage(),
              '/watch-simulator': (_) => const SmartwatchConnectionPage(),
              '/wear-os': (_) => const SmartwatchConnectionPage(),
              '/first-aid': (_) => const FirstAidGuidePage(),
              '/checkin-alarm': (_) => const CheckinAlarmPage(),
              '/live-journey': (_) => const ActiveJourneyPage(),
              '/hazard-feed': (_) => const HazardFeedPage(),
              '/safety-guides': (_) => const SafetyGuidesPage(),
              '/fake-call': (_) => const FakeCallScreen(),
              '/hero-workspace': (_) => const HeroWorkspacePage(),
              '/report-accident': (_) => const AccidentReportPage(),
              '/user-guide': (_) => const AppUserGuidePage(),
              '/demo-sandbox': (_) => const DefenseDemoSandboxPage(),
              '/lockscreen-medical': (_) => const LockscreenMedicalCardPage(),
              '/lockscreen-medical-card': (_) => const LockscreenMedicalCardPage(),
              '/blood-relay': (_) => const BloodRelayPage(),
              '/safepoints-map': (_) => const SafePointsMapPage(),
              '/notifications': (_) => const NotificationCenterPage(),
              '/cpr-coach': (_) => const CprCoachScreen(),
              '/family-circle': (_) => const FamilyCircleHubPage(),
              '/circle': (_) => const FamilyCircleHubPage(),
              '/drug-shield': (_) => const DrugShieldPage(),
              '/vneid-nfc': (_) => const VneidNfcScanPage(),
              '/solocare-ai': (_) => const SoloCareAiSheet(fullScreen: true),
            },
            onGenerateRoute: (settings) {
              if (settings.name == '/' || settings.name == null) {
                return MaterialPageRoute<void>(
                  settings: settings,
                  builder: (_) => const _AppGate(),
                );
              }
              return null;
            },
            onUnknownRoute: (_) => MaterialPageRoute<void>(
              builder: (_) => const _AppGate(),
            ),
          );
        },
      ),
    );
  }
}

class _AppGate extends StatelessWidget {
  const _AppGate();

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    final media = MediaQuery.of(context);
    final view = View.of(context);

    // Tính kích thước màn hình từ View.of(context).physicalSize để phát hiện smartwatch ngay frame 0
    final dpr = view.devicePixelRatio > 0
        ? view.devicePixelRatio
        : (media.devicePixelRatio > 0 ? media.devicePixelRatio : 1.0);
    final width = view.physicalSize.width > 0 ? view.physicalSize.width / dpr : media.size.width;
    final height = view.physicalSize.height > 0 ? view.physicalSize.height / dpr : media.size.height;

    // Màn hình đồng hồ Wear OS (màn hình tròn/vuông nhỏ, kích thước <= 320dp và tỉ lệ xấp xỉ 1:1)
    // hoặc khi build chuyên biệt cho Wear OS qua flag --dart-define=WEAR_OS=true
    const isExplicitWearOs = bool.fromEnvironment('WEAR_OS', defaultValue: false);
    final isNativeWatchHardware = width > 0 &&
        height > 0 &&
        width <= 454 &&
        height <= 454 &&
        (width / height) >= 0.8 &&
        (width / height) <= 1.25;
    final isWatchScreen = isExplicitWearOs || isNativeWatchHardware;

    debugPrint('MAIN _AppGate: width=$width, height=$height, isWatchScreen=$isWatchScreen');

    // Tự động chuyển thẳng vào Chế độ Đồng hồ WearOS nếu chạy trên thiết bị Smartwatch thật
    if (isWatchScreen) {
      return const WearOsWatchPage();
    }

    // Nếu kích thước chưa xác định (frame 0), giữ màn hình nền đen chờ frame tiếp theo có kích thước
    if (width <= 0 || height <= 0) {
      return const ColoredBox(color: Colors.black);
    }

    if (provider.isInitializing) {
      return const _SplashScreen();
    }

    if (!provider.onboarded) {
      return const OnboardingPage();
    }

    if (!provider.permissionsGranted) {
      return const PermissionsPage();
    }

    if (provider.user == null) {
      return const AuthPage();
    }

    if (!provider.hasCompletedProfile) {
      return const ProfileSetupPage();
    }

    if (provider.security.stealthMode) {
      return const StealthPage();
    }

    return const MainNavigation();
  }
}

class _SplashScreen extends StatelessWidget {
  const _SplashScreen();

  @override
  Widget build(BuildContext context) {
    return const AppPage(
      child: Center(
        child: SizedBox(
          width: 52,
          height: 52,
          child: CircularProgressIndicator(strokeWidth: 3),
        ),
      ),
    );
  }
}
