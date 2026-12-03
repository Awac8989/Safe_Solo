import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import '../../core/app_language.dart';
import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../../core/constants.dart';
import '../../core/providers/app_provider.dart';
import '../../core/widgets/app_shell.dart';
import '../../services/native_alarm_bridge.dart';
import '../../services/offline_sos_service.dart';
import '../../services/push_notification_service.dart';
import '../../services/watch_sync_manager.dart';
import '../health/health_history_page.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  double? _graceHoursDraft;
  double? _autoWipeDaysDraft;
  bool _devModeEnabled = false;
  int _versionTapCount = 0;

  void _onVersionTap(AppStrings strings) {
    final hasScaffold = Scaffold.maybeOf(context) != null;

    if (_devModeEnabled) {
      if (hasScaffold) {
        ScaffoldMessenger.of(context).clearSnackBars();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text(
              strings.text(
                'Tùy chọn nhà phát triển đang được hiển thị bên dưới.',
                'Developer options are already active below.',
              ),
            ),
            duration: const Duration(seconds: 1),
          ),
        );
      }
      return;
    }

    setState(() {
      _versionTapCount++;
    });

    if (_versionTapCount >= 7) {
      setState(() {
        _devModeEnabled = true;
        _versionTapCount = 0;
      });
      if (hasScaffold) {
        ScaffoldMessenger.of(context).clearSnackBars();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            backgroundColor: AppColors.primary,
            content: Row(
              children: [
                const Icon(Icons.developer_mode_rounded, color: Colors.white, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    strings.text(
                      'Đã kích hoạt Tùy chọn Nhà phát triển!',
                      'Developer options activated!',
                    ),
                    style: const TextStyle(fontWeight: FontWeight.w600, color: Colors.white),
                  ),
                ),
              ],
            ),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } else if (_versionTapCount >= 4 && hasScaffold) {
      final remaining = 7 - _versionTapCount;
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(
            strings.text(
              'Nhấn thêm $remaining lần để bật Tùy chọn Nhà phát triển.',
              'Tap $remaining more times to enable Developer options.',
            ),
          ),
          duration: const Duration(milliseconds: 700),
        ),
      );
    }
  }

  AppStrings _snapshotStrings() {
    final language = context.read<AppProvider>().language;
    return AppStrings(language);
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    final user = provider.user;
    final strings = AppStrings.of(context);
    final automation = provider.automation;
    final security = provider.security;
    final graceValue = _graceHoursDraft ?? provider.graceHours.toDouble();
    final autoWipeValue = _autoWipeDaysDraft ?? security.autoWipeDays.toDouble();

    return AppPage(
      safeBottom: true,
      child: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.only(top: 18, bottom: 120),
        children: [
          Row(
            children: [
              Text(
                strings.text('Cài đặt', 'Settings'),
                style: AppTextStyles.h2.copyWith(fontSize: 28),
              ),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.help_outline_rounded, color: AppColors.primary, size: 24),
                tooltip: strings.text('Hướng dẫn sử dụng', 'User Guide'),
                onPressed: () => Navigator.pushNamed(context, '/user-guide'),
              ),
            ],
          ),
          const SizedBox(height: 18),
          _ProfileCard(
            name: user?.name.isNotEmpty == true
                ? user!.name
                : strings.text('Người dùng', 'User'),
            subtitle: user?.email.isNotEmpty == true
                ? user!.email
                : (user?.phoneNumber ?? ''),
            onTap: () => Navigator.pushNamed(context, '/profile-setup'),
          ),
          const SizedBox(height: 22),
          AppSectionLabel(strings.text('Điểm danh hằng ngày', 'Daily check-in')),
          const SizedBox(height: 10),
          _SectionCard(
            children: [
              _ActionRow(
                icon: Icons.event_repeat_rounded,
                title: strings.text('Lịch cố định & Hồ sơ mẫu', 'Fixed schedule & Presets'),
                valueText: (provider.user?.checkinEnabled == false)
                    ? strings.text('Đang tắt', 'Off')
                    : provider.isVacation
                        ? strings.text('Tạm nghỉ', 'Paused')
                        : (provider.user?.checkinScheduleTimes.join(', ') ?? '21:00'),
                onTap: () => _showSmartScheduleSheet(context),
              ),
              const _SectionDivider(),
              _ActionRow(
                icon: Icons.music_note_rounded,
                title: strings.text('Nhạc chuông & Giọng nói nhắc', 'Check-in ringtone & voice'),
                valueText: _soundStyleLabel(provider.user?.checkinSoundStyle ?? 'GENTLE_CHIME'),
                onTap: () => _showRingtoneSheet(context),
              ),
              const _SectionDivider(),
              _SliderRow(
                icon: Icons.access_time_rounded,
                title: strings.text('Hạn điểm danh an toàn', 'Safety check-in window'),
                valueText: _formatHours(strings, graceValue.round()),
                minLabel: '1h',
                maxLabel: '72h',
                min: 1,
                max: 72,
                divisions: 71,
                value: graceValue.clamp(1, 72),
                onChanged: (value) => setState(() => _graceHoursDraft = value),
                onChangeEnd: (value) async {
                  await _runGuarded(
                    () => context.read<AppProvider>().setGraceHours(value.round()),
                  );
                  if (mounted) {
                    setState(() => _graceHoursDraft = null);
                  }
                },
              ),
              const _SectionDivider(),
              _ActionRow(
                icon: Icons.notifications_active_outlined,
                title: strings.text('Nhắc nhở mỗi ngày', 'Daily reminder'),
                valueText: automation.dailyReminderTime,
                onTap: () => _pickReminderTime(context),
              ),
              const _SectionDivider(),
              _ActionRow(
                icon: Icons.flight_takeoff_rounded,
                title: strings.text('Chế độ nghỉ phép', 'Vacation mode'),
                valueText: provider.isVacation
                    ? strings.text('Đang bật', 'On')
                    : strings.text('Đang tắt', 'Off'),
                onTap: () => _showVacationDialog(context),
              ),
              const _SectionDivider(),
              _ActionRow(
                icon: Icons.bedtime_outlined,
                title: strings.text('Bắt đầu giờ yên tĩnh', 'Quiet hours start'),
                valueText: provider.user?.quietHoursStart ?? '23:00',
                onTap: () => _pickQuietHours(context, isStart: true),
              ),
              const _SectionDivider(),
              _ActionRow(
                icon: Icons.wb_sunny_outlined,
                title: strings.text('Kết thúc giờ yên tĩnh', 'Quiet hours end'),
                valueText: provider.user?.quietHoursEnd ?? '06:00',
                onTap: () => _pickQuietHours(context, isStart: false),
              ),
              const _SectionDivider(),
              _SwitchRow(
                icon: Icons.directions_walk_rounded,
                title: strings.text('Đếm bước chân & calo', 'Steps & calories'),
                value: automation.stepTrackingEnabled,
                onChanged: (value) => _toggleStepTracking(provider, value),
              ),
            ],
          ),
          const SizedBox(height: 22),
          AppSectionLabel(strings.text('Tự động hóa và cảm biến', 'Automation & sensors')),
          const SizedBox(height: 10),
          _SectionCard(
            children: [
              _SwitchRow(
                icon: Icons.monitor_heart_outlined,
                title: strings.text('Phát hiện té ngã', 'Fall detection'),
                value: automation.fallDetection,
                onChanged: (value) => _saveAutomation(provider, fallDetection: value),
              ),
              const _SectionDivider(),
              _SwitchRow(
                icon: Icons.vibration_rounded,
                title: strings.text('Lắc máy tạo SOS', 'Shake for SOS'),
                value: automation.shakeSos,
                onChanged: (value) => _saveAutomation(provider, shakeSos: value),
              ),
              const _SectionDivider(),
              _SwitchRow(
                icon: Icons.home_work_outlined,
                title: strings.text('Tự động điểm danh khi về nhà', 'Auto check-in at home'),
                value: automation.geofenceAutoCheckin,
                onChanged: (value) => _saveAutomation(provider, geofenceAutoCheckin: value),
              ),
              const _SectionDivider(),
              _SwitchRow(
                icon: Icons.medication_liquid_outlined,
                title: strings.text('Nhắc uống thuốc', 'Medication reminder'),
                value: automation.pillReminder,
                onChanged: (value) => _saveAutomation(provider, pillReminder: value),
              ),
              const _SectionDivider(),
              _ActionRow(
                icon: Icons.alarm_rounded,
                title: strings.text('Lịch & giờ uống thuốc hằng ngày', 'Daily medication schedule'),
                valueText: strings.text('Cài đặt giờ', 'Set times'),
                onTap: () => Navigator.pushNamed(context, '/medical'),
              ),
            ],
          ),
          const SizedBox(height: 22),
          AppSectionLabel(strings.text('Hồ sơ và thành tựu', 'Profile & achievements')),
          const SizedBox(height: 10),
          _SectionCard(
            children: [
              _ActionRow(
                icon: Icons.favorite_border_rounded,
                title: strings.text('Hồ sơ y tế khẩn cấp', 'Emergency medical profile'),
                onTap: () => Navigator.pushNamed(context, '/medical'),
              ),
              const _SectionDivider(),
              _ActionRow(
                icon: Icons.query_stats_rounded,
                title: strings.text('Lịch sử sức khỏe', 'Health history'),
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const HealthHistoryPage(),
                    ),
                  );
                },
              ),
              const _SectionDivider(),
              _ActionRow(
                icon: Icons.watch_rounded,
                title: strings.text('Thiết bị đeo & Đồng hồ thông minh', 'Wearable & Smartwatch'),
                valueText: WatchSyncManager.instance.isConnected
                    ? '${WatchSyncManager.instance.deviceModel} · Đã kết nối'
                    : strings.text('Chưa kết nối thiết bị', 'Not connected'),
                onTap: () => Navigator.pushNamed(context, '/smartwatch'),
              ),
              const _SectionDivider(),
              _ActionRow(
                icon: Icons.groups_2_outlined,
                title: strings.text('Người bảo hộ', 'Guardians'),
                onTap: () => Navigator.pushNamed(context, '/network'),
              ),
              const _SectionDivider(),
              _ActionRow(
                icon: Icons.workspace_premium_outlined,
                title: strings.text('Huy hiệu của tôi', 'My achievements'),
                onTap: () => Navigator.pushNamed(context, '/achievements'),
              ),
            ],
          ),
          const SizedBox(height: 22),
          AppSectionLabel(strings.text('Trợ giúp & Hướng dẫn', 'Help & Guides')),
          const SizedBox(height: 10),
          _SectionCard(
            children: [
              _ActionRow(
                icon: Icons.menu_book_rounded,
                title: strings.text('Hướng dẫn sử dụng SafeSolo', 'SafeSolo User Guide'),
                subtitle: strings.text('Làm chủ 6 tính năng bảo vệ sự sống cá nhân', 'Master 6 personal life-protection features'),
                valueText: strings.text('Chi tiết', 'Details'),
                onTap: () => Navigator.pushNamed(context, '/user-guide'),
              ),
              const _SectionDivider(),
              _ActionRow(
                icon: Icons.shield_outlined,
                title: strings.text('Cẩm nang an toàn tình huống', 'Situational safety guides'),
                subtitle: strings.text('Dò camera, bám đuôi, taxi đêm, hỏa hoạn', 'Hidden cameras, stalking, night taxi, fire exit'),
                valueText: strings.text('12 mẹo', '12 tips'),
                onTap: () => Navigator.pushNamed(context, '/safety-guides'),
              ),
              if (provider.committeeDemoModeEnabled) ...[
                const _SectionDivider(),
                _ActionRow(
                  icon: Icons.science_rounded,
                  title: strings.text('Hộp Cát Trình Diễn [Dành cho Hội đồng]', 'Defense Demo Sandbox [Committee]'),
                  subtitle: strings.text('Công cụ giả lập kịch bản kiểm thử khi bảo vệ khóa luận', 'Simulation sandbox for live thesis committee demo'),
                  valueText: strings.text('Hội đồng', 'Demo'),
                  onTap: () => Navigator.pushNamed(context, '/demo-sandbox'),
                ),
              ],
              const _SectionDivider(),
              _ActionRow(
                icon: Icons.medical_services_outlined,
                title: strings.text('Cẩm nang sơ cứu khẩn cấp', 'Emergency first aid guide'),
                subtitle: strings.text('Ép tim CPR Metronome, đột quỵ FAST, Heimlich', 'CPR Metronome, stroke FAST, Heimlich choking'),
                valueText: strings.text('Chuẩn y tế', 'Medical standard'),
                onTap: () => Navigator.pushNamed(context, '/first-aid'),
              ),
            ],
          ),
          const SizedBox(height: 22),
          AppSectionLabel(strings.text('Giao diện & Hiển thị', 'Appearance & Theme')),
          const SizedBox(height: 10),
          _SectionCard(
            children: [
              _SwitchRow(
                icon: provider.isDarkMode ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
                title: strings.text('Chế độ nền tối (Dark Mode)', 'Dark Mode (OLED)'),
                subtitle: strings.text(
                  provider.isDarkMode
                      ? 'Nền đen sâu OLED · Giảm mỏi mắt & tiết kiệm pin'
                      : 'Nền sáng chuẩn thanh lịch · Dễ nhìn ban ngày',
                  provider.isDarkMode
                      ? 'Deep black OLED · Eye comfort & battery saving'
                      : 'Clean bright light mode · Crisp daytime reading',
                ),
                value: provider.isDarkMode,
                onChanged: (value) => _runGuarded(
                  () => context.read<AppProvider>().setDarkMode(value),
                ),
              ),
              const _SectionDivider(),
              _ActionRow(
                icon: Icons.translate_rounded,
                title: strings.text('Ngôn ngữ', 'Language'),
                valueText: provider.language == AppLanguage.vi ? 'Tiếng Việt' : 'English',
                onTap: () => _showLanguageDialog(context),
              ),
            ],
          ),
          const SizedBox(height: 22),
          AppSectionLabel(strings.text('Bảo mật nâng cao', 'Advanced security')),
          const SizedBox(height: 10),
          _SectionCard(
            children: [
              _ActionRow(
                icon: Icons.phonelink_lock_rounded,
                title: strings.text('Bảo mật tài khoản & Phiên đăng nhập', 'Account security & Active sessions'),
                subtitle: strings.text('Đổi mật khẩu, 2FA, quản lý thiết bị đang đăng nhập', 'Password, 2FA, session management'),
                onTap: () => Navigator.pushNamed(context, '/security'),
              ),
              const _SectionDivider(),
              _ActionRow(
                icon: Icons.key_rounded,
                title: strings.text('Mã PIN thật và PIN giả', 'Real PIN & duress PIN'),
                onTap: () => Navigator.pushNamed(context, '/security'),
              ),
              const _SectionDivider(),
              _SwitchRow(
                icon: Icons.auto_awesome_rounded,
                title: strings.text('Chế độ ẩn danh (Calculator)', 'Stealth mode (Calculator)'),
                value: security.stealthMode,
                onChanged: (value) async {
                  await _saveSecurity(provider, stealthMode: value);
                  if (value && context.mounted) {
                    Navigator.pushNamedAndRemoveUntil(context, '/stealth', (_) => false);
                  }
                },
              ),
              const _SectionDivider(),
              _SliderRow(
                icon: Icons.delete_sweep_outlined,
                title: strings.text('Tự hủy Két sắt', 'Vault auto-wipe'),
                valueText: autoWipeValue.round() == 0
                    ? strings.text('Tắt', 'Off')
                    : strings.text('${autoWipeValue.round()} ngày', '${autoWipeValue.round()} days'),
                minLabel: strings.text('Tắt', 'Off'),
                maxLabel: strings.text('60 ngày', '60 days'),
                min: 0,
                max: 60,
                divisions: 60,
                value: autoWipeValue.clamp(0, 60),
                onChanged: (value) => setState(() => _autoWipeDaysDraft = value),
                onChangeEnd: (value) async {
                  await _saveSecurity(provider, autoWipeDays: value.round());
                  if (mounted) {
                    setState(() => _autoWipeDaysDraft = null);
                  }
                },
              ),
              const _SectionDivider(),
              _ActionRow(
                icon: Icons.lock_person_outlined,
                title: strings.text('Mã hóa AES-256 E2E', 'AES-256 E2E encryption'),
                valueText: provider.security.encryptionEnabled
                    ? strings.text('Đang bật', 'Enabled')
                    : strings.text('Đang tắt', 'Disabled'),
                onTap: () => Navigator.pushNamed(context, '/vault'),
              ),
              const _SectionDivider(),
              _ActionRow(
                icon: Icons.inventory_2_outlined,
                title: strings.text('Két sắt sinh tử', 'Life vault'),
                onTap: () => Navigator.pushNamed(context, '/vault'),
              ),
            ],
          ),
          const SizedBox(height: 22),
          AppSectionLabel(strings.text('Thông báo & chạy ngầm 24/7', 'Notifications & background 24/7')),
          const SizedBox(height: 10),
          _SectionCard(
            children: [
              _SwitchRow(
                icon: Icons.notifications_active_outlined,
                title: strings.text('Thông báo đẩy khẩn cấp', 'Emergency push notifications'),
                subtitle: PushNotificationService.instance.isConfigured
                    ? strings.text('Firebase FCM + Socket Realtime đang hoạt động', 'Firebase FCM + Realtime Socket active')
                    : strings.text('Chưa cấu hình FCM — đang bảo vệ qua Socket Realtime, Gmail SMTP & SMS Native', 'FCM unconfigured — protected via Realtime Socket, Gmail & Native SMS'),
                value: provider.fcmPushEnabled && PushNotificationService.instance.isConfigured,
                onChanged: (value) => _runGuarded(
                  () => context.read<AppProvider>().setFcmPushEnabled(value),
                ),
              ),
              const _SectionDivider(),
              _SwitchRow(
                icon: Icons.phone_forwarded_rounded,
                title: strings.text('Tự động gọi thẳng khẩn cấp (CALL_PHONE)', 'Direct Auto-Call Emergency (CALL_PHONE)'),
                subtitle: strings.text(
                  'Bật để gọi thẳng 115 / người bảo hộ không cần chạm (dành cho người cao tuổi / ngất xỉu). Mặc định mở màn hình quay số an toàn.',
                  'Enable zero-touch direct call to 115 / guardians when incapacitated. Default opens dialer safely.',
                ),
                value: provider.directCallEmergencyEnabled,
                onChanged: (value) async {
                  if (value) {
                    final granted = await NativeAlarmBridge.instance.requestCallPermission();
                    if (!context.mounted) return;
                    if (granted) {
                      await provider.setDirectCallEmergencyEnabled(true);
                    } else {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            strings.text(
                              'Chưa cấp quyền gọi điện (CALL_PHONE). Hệ thống giữ chế độ mở màn hình quay số an toàn.',
                              'CALL_PHONE permission denied. Keeping safe dialer mode.',
                            ),
                          ),
                        ),
                      );
                    }
                  } else {
                    await provider.setDirectCallEmergencyEnabled(false);
                  }
                },
              ),
              const _SectionDivider(),
              _SwitchRow(
                icon: Icons.layers_outlined,
                title: strings.text('Giám sát an toàn chạy ngầm', 'Background safety monitor'),
                value: provider.backgroundMonitorEnabled,
                onChanged: (value) => _runGuarded(
                  () => context.read<AppProvider>().setBackgroundMonitorEnabled(value),
                ),
              ),
              const _SectionDivider(),
              _ActionRow(
                icon: Icons.battery_saver_rounded,
                title: strings.text('Tối ưu pin nền 24/7', '24/7 Battery Optimization'),
                valueText: strings.text('Kiểm tra', 'Check'),
                onTap: () async {
                  final status = await Permission.ignoreBatteryOptimizations.status;
                  if (!status.isGranted) {
                    await Permission.ignoreBatteryOptimizations.request();
                  } else if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          strings.text(
                            'SafeSolo đã được cấp quyền chạy ngầm không giới hạn 24/7.',
                            'SafeSolo is already granted unrestricted 24/7 background execution.',
                          ),
                        ),
                      ),
                    );
                  }
                },
              ),
              const _SectionDivider(),
              _ActionRow(
                icon: Icons.sms_failed_outlined,
                title: strings.text('SMS khẩn cấp tự động (SEND_SMS)', 'Auto Emergency SMS (SEND_SMS)'),
                subtitle: strings.text(
                  'Tự gửi tin nhắn offline qua SmsManager khi Duress PIN 9999, Dead-Man quá hạn hoặc ngất xỉu',
                  'Sends SMS via SmsManager without tapping UI on Duress PIN, Dead-Man expiry or unconscious fall',
                ),
                valueText: strings.text('Kiểm tra / Cấp quyền', 'Check / Grant'),
                onTap: () async {
                  final hasPerm = await OfflineSosService.instance.hasDirectSmsPermission();
                  if (!hasPerm) {
                    final granted = await OfflineSosService.instance.requestDirectSmsPermission();
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            granted
                                ? strings.text(
                                    'Đã cấp quyền SEND_SMS! SafeSolo có thể tự gửi SMS khi ngoại tuyến/Duress.',
                                    'SEND_SMS permission granted! Auto emergency SMS is ready.',
                                  )
                                : strings.text(
                                    'Hãy chọn Cho phép quyền SMS trong hộp thoại hệ thống để bật gửi tự động.',
                                    'Please grant SMS permission in system dialog to enable automatic offline SOS.',
                                  ),
                          ),
                        ),
                      );
                    }
                  } else if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          strings.text(
                            'Quyền SEND_SMS đã sẵn sàng — chế độ tự gửi không cần chạm đang hoạt động.',
                            'SEND_SMS permission is active — zero-touch emergency SMS is ready.',
                          ),
                        ),
                      ),
                    );
                  }
                },
              ),
            ],
          ),
          if (_devModeEnabled) ...[
            const SizedBox(height: 22),
            Row(
              children: [
                const Icon(Icons.developer_mode_rounded, size: 18, color: AppColors.textSecondary),
                const SizedBox(width: 6),
                AppSectionLabel(strings.text('Tùy chọn nhà phát triển', 'Developer options')),
                const Spacer(),
                TextButton(
                  onPressed: () => setState(() => _devModeEnabled = false),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  child: Text(
                    strings.text('Ẩn chế độ Dev', 'Hide Dev'),
                    style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _SectionCard(
              children: [
                _ActionRow(
                  icon: Icons.dns_rounded,
                  title: strings.text('Địa chỉ máy chủ API', 'API Server URL'),
                  valueText: AppConstants.backendBaseUrl,
                  onTap: () => _showServerConfigDialog(context),
                ),

                const _SectionDivider(),
                _SwitchRow(
                  icon: Icons.auto_awesome_rounded,
                  title: strings.text(
                    'Hiện công cụ Trình diễn Hội đồng trên Trang chủ',
                    'Show Thesis Committee Demo tools on Home',
                  ),
                  subtitle: strings.text(
                    'Hiển thị nút mô phỏng 7 cơ chế Check-in để báo cáo đồ án',
                    'Shows 7 Check-in simulator button for thesis defense',
                  ),
                  value: provider.committeeDemoModeEnabled,
                  onChanged: (value) => provider.setCommitteeDemoModeEnabled(value),
                ),
                const _SectionDivider(),
                _ActionRow(
                  icon: Icons.biotech_rounded,
                  title: strings.text(
                    'Hộp cát Trình diễn Hội đồng (Defense Demo Sandbox)',
                    'Defense Demo Sandbox (Thesis Presentation)',
                  ),
                  valueText: strings.text('Mở thao trường', 'Open Sandbox'),
                  onTap: () => Navigator.pushNamed(context, '/demo-sandbox'),
                ),
              ],
            ),
          ],
          const SizedBox(height: 24),
          OutlinedButton.icon(
            onPressed: () => context.read<AppProvider>().signOut(),
            icon: const Icon(Icons.logout_rounded),
            label: Text(strings.text('Đăng xuất', 'Sign out')),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.destructive,
              side: const BorderSide(color: Color(0xFFFFB8B8)),
              padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.lg),
              ),
            ),
          ),
          const SizedBox(height: 24),
          Center(
            child: InkWell(
              key: const ValueKey('version_footer_inkwell'),
              borderRadius: BorderRadius.circular(AppRadius.md),
              onTap: () => _onVersionTap(strings),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'SafeSolo v1.0.0 (Build 2026)',
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.textMuted,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      strings.text(
                        'Bảo vệ an toàn cá nhân & Cứu hộ khẩn cấp 24/7',
                        'Personal Safety & Emergency Rescue 24/7',
                      ),
                      style: AppTextStyles.caption.copyWith(
                        fontSize: 11,
                        color: AppColors.textMuted.withValues(alpha: 0.7),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _soundStyleLabel(String style) {
    switch (style) {
      case 'CLASSIC_ALARM':
        return 'Báo thức chuẩn';
      case 'PHONE_RINGTONE':
        return 'Chuông ĐT';
      case 'CUSTOM_SYSTEM_RINGTONE':
        return 'Nhạc máy';
      default:
        return 'Nhắc êm';
    }
  }

  Future<void> _showSmartScheduleSheet(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetCtx) {
        return Consumer<AppProvider>(
          builder: (ctx, provider, _) {
            final u = provider.user;
            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Lịch Điểm Danh Thông Minh',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 6),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Bật bảo vệ điểm danh định kỳ', style: TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: const Text('Tự động nhắc theo khung giờ cố định, không làm phiền giờ ngủ.'),
                      value: u?.checkinEnabled ?? true,
                      onChanged: (val) => _runGuarded(
                        () => provider.updateCheckinSchedule(checkinEnabled: val),
                      ),
                    ),
                    const Divider(),
                    const Text('1. Chọn Hồ sơ mẫu (1 chạm)', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final preset in const [
                          ('ELDERLY', '👴 Người cao tuổi (3 mốc)'),
                          ('SINGLE_YOUTH', '🧑 Sống một mình (21:00)'),
                          ('NIGHT_SHIFT', '🌙 Ca đêm (07:30, 19:30)'),
                          ('SOLO_TRAVELER', '🎒 Du lịch (09:00, 21:00)'),
                        ])
                          ChoiceChip(
                            label: Text(preset.$2, style: const TextStyle(fontSize: 12)),
                            selected: (u?.personaType ?? 'SINGLE_YOUTH') == preset.$1,
                            onSelected: (_) => _runGuarded(
                              () => provider.updateCheckinSchedule(
                                personaType: preset.$1,
                                applyPersonaPreset: true,
                                checkinMode: 'SCHEDULED',
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            '2. Khung giờ điểm danh cố định',
                            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () => _addFixedCheckinSlot(ctx, provider),
                          icon: const Icon(Icons.add_alarm_rounded, size: 18),
                          label: const Text('Thêm giờ'),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final slot in (u?.checkinScheduleTimes ?? const ['21:00']))
                          InputChip(
                            avatar: const Icon(Icons.alarm_rounded, size: 16),
                            label: Text(slot, style: const TextStyle(fontWeight: FontWeight.w700)),
                            onDeleted: (u?.checkinScheduleTimes.length ?? 1) > 1
                                ? () {
                                    final next = List<String>.from(u?.checkinScheduleTimes ?? const ['21:00'])
                                      ..remove(slot);
                                    _runGuarded(
                                      () => provider.updateCheckinSchedule(
                                        checkinMode: 'SCHEDULED',
                                        checkinScheduleTimes: next,
                                      ),
                                    );
                                  }
                                : null,
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      '3. Tạm nghỉ nhanh (Về quê / Ở cùng gia đình)',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        if (provider.isVacation)
                          ActionChip(
                            avatar: const Icon(Icons.play_arrow_rounded, size: 16, color: Color(0xFF10B981)),
                            label: const Text('Bật lại ngay'),
                            onPressed: () => _runGuarded(
                              () => provider.updateCheckinSchedule(clearPause: true, checkinPauseReason: ''),
                            ),
                          ),
                        ActionChip(
                          label: const Text('Tạm nghỉ 24h'),
                          onPressed: () => _runGuarded(
                            () => provider.updateCheckinSchedule(
                              pauseDurationHours: 24,
                              checkinPauseReason: 'Tạm nghỉ 24 giờ',
                            ),
                          ),
                        ),
                        ActionChip(
                          label: const Text('3 ngày'),
                          onPressed: () => _runGuarded(
                            () => provider.updateCheckinSchedule(
                              pauseDurationHours: 72,
                              checkinPauseReason: 'Nghỉ 3 ngày cùng gia đình',
                            ),
                          ),
                        ),
                        ActionChip(
                          label: const Text('7 ngày'),
                          onPressed: () => _runGuarded(
                            () => provider.updateCheckinSchedule(
                              pauseDurationHours: 168,
                              checkinPauseReason: 'Nghỉ phép / Du lịch 7 ngày',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _showRingtoneSheet(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetCtx) {
        return Consumer<AppProvider>(
          builder: (ctx, provider, _) {
            final u = provider.user;
            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Nhạc Chuông & Báo Thức Điểm Danh',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Âm lượng tăng dần êm ái — tách biệt hoàn toàn còi hú khẩn cấp SOS.',
                      style: TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final style in const [
                          ('GENTLE_CHIME', '🔔 Nhắc êm'),
                          ('CLASSIC_ALARM', '⏰ Báo thức chuẩn'),
                          ('PHONE_RINGTONE', '📞 Chuông ĐT'),
                          ('CUSTOM_SYSTEM_RINGTONE', '🎵 Chọn nhạc từ máy'),
                        ])
                          ChoiceChip(
                            label: Text(style.$2, style: const TextStyle(fontSize: 12)),
                            selected: (u?.checkinSoundStyle ?? 'GENTLE_CHIME') == style.$1,
                            onSelected: (_) async {
                              if (style.$1 == 'CUSTOM_SYSTEM_RINGTONE') {
                                final picked = await NativeAlarmBridge.instance.pickSystemRingtone(
                                  currentUri: u?.checkinSoundUri,
                                );
                                if (picked['selected'] == true && mounted) {
                                  await _runGuarded(
                                    () => provider.updateCheckinSchedule(
                                      checkinSoundStyle: 'CUSTOM_SYSTEM_RINGTONE',
                                      checkinSoundUri: '${picked['uri'] ?? ''}',
                                      customRingtoneTitle: '${picked['title'] ?? 'Nhạc chuông máy'}',
                                    ),
                                  );
                                }
                              } else {
                                await _runGuarded(
                                  () => provider.updateCheckinSchedule(checkinSoundStyle: style.$1),
                                );
                              }
                            },
                          ),
                      ],
                    ),
                    if (provider.customRingtoneTitle != null &&
                        u?.checkinSoundStyle == 'CUSTOM_SYSTEM_RINGTONE')
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          'Nhạc đang chọn: ${provider.customRingtoneTitle}',
                          style: const TextStyle(fontSize: 12, color: Color(0xFF10B981), fontWeight: FontWeight.w700),
                        ),
                      ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        ElevatedButton.icon(
                          onPressed: () {
                            NativeAlarmBridge.instance.previewCheckinSound(
                              soundStyle: u?.checkinSoundStyle ?? 'GENTLE_CHIME',
                              soundUri: u?.checkinSoundUri,
                              voicePrompt: u?.checkinVoicePrompt ?? false,
                              level: 2,
                            );
                          },
                          icon: const Icon(Icons.volume_up_rounded, size: 18),
                          label: const Text('Nghe thử chuông (5s)'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => NativeAlarmBridge.instance.stopCheckinSound(),
                          icon: const Icon(Icons.stop_circle_outlined, size: 18),
                          label: const Text('Dừng'),
                        ),
                        TextButton.icon(
                          onPressed: () {
                            Navigator.pop(sheetCtx);
                            Navigator.pushNamed(context, '/checkin-alarm');
                          },
                          icon: const Icon(Icons.alarm_on_rounded, size: 18),
                          label: const Text('Mở thử màn hình báo thức'),
                        ),
                      ],
                    ),
                    const Divider(height: 24),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Giọng nói Tiếng Việt nhắc điểm danh'),
                      subtitle: const Text('Đọc "Đã đến giờ điểm danh an toàn SafeSolo..." — rất hữu ích cho người cao tuổi.'),
                      value: u?.checkinVoicePrompt ?? false,
                      onChanged: (val) => _runGuarded(
                        () => provider.updateCheckinSchedule(checkinVoicePrompt: val),
                      ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Vượt chế độ Im lặng khi quá hạn Cấp 3'),
                      subtitle: const Text('Phát qua kênh Báo thức (STREAM_ALARM) sau 15 phút không phản hồi.'),
                      value: u?.checkinBypassSilentOnOverdue ?? true,
                      onChanged: (val) => _runGuarded(
                        () => provider.updateCheckinSchedule(checkinBypassSilentOnOverdue: val),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _addFixedCheckinSlot(BuildContext context, AppProvider provider) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 21, minute: 0),
    );
    if (picked == null || !mounted) return;
    final formatted =
        '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
    final current = List<String>.from(provider.user?.checkinScheduleTimes ?? const ['21:00']);
    if (!current.contains(formatted)) {
      current.add(formatted);
      current.sort();
    }
    await _runGuarded(
      () => provider.updateCheckinSchedule(
        checkinMode: 'SCHEDULED',
        checkinScheduleTimes: current,
      ),
    );
  }

  Future<void> _pickQuietHours(BuildContext context, {required bool isStart}) async {
    final provider = context.read<AppProvider>();
    final currentStr = isStart
        ? (provider.user?.quietHoursStart ?? '23:00')
        : (provider.user?.quietHoursEnd ?? '06:00');
    final current = _parseTimeOfDay(currentStr);
    final picked = await showTimePicker(
      context: context,
      initialTime: current,
      builder: (context, child) {
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
          child: child!,
        );
      },
    );
    if (picked == null) {
      return;
    }

    final formatted = _formatTimeOfDay(picked);
    final newStart = isStart ? formatted : (provider.user?.quietHoursStart ?? '23:00');
    final newEnd = isStart ? (provider.user?.quietHoursEnd ?? '06:00') : formatted;

    await _runGuarded(
      () => provider.setQuietHours(
        start: newStart,
        end: newEnd,
        falseAlertGraceMinutes: provider.user?.falseAlertGraceMinutes ?? 3,
      ),
    );
  }

  Future<void> _pickReminderTime(BuildContext context) async {
    final provider = context.read<AppProvider>();
    final current = _parseTimeOfDay(provider.automation.dailyReminderTime);
    final picked = await showTimePicker(
      context: context,
      initialTime: current,
      builder: (context, child) {
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
          child: child!,
        );
      },
    );
    if (picked == null) {
      return;
    }

    await _saveAutomation(provider, dailyReminderTime: _formatTimeOfDay(picked));
  }

  Future<void> _showVacationDialog(BuildContext context) async {
    final provider = context.read<AppProvider>();
    final strings = _snapshotStrings();
    double selectedHours = provider.isVacation ? 24 : 12;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              title: Text(
                provider.isVacation
                    ? strings.text('Chế độ nghỉ phép', 'Vacation mode')
                    : strings.text('Bật nghỉ phép', 'Turn on vacation mode'),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (provider.isVacation) ...[
                    Text(
                      strings.text(
                        'Đang tạm dừng cảnh báo đến ${_formatDateTime(provider.user?.sleepModeUntil)}.',
                        'Alerts are paused until ${_formatDateTime(provider.user?.sleepModeUntil)}.',
                      ),
                      style: AppTextStyles.body,
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: () async {
                          Navigator.pop(dialogContext);
                          await _runGuarded(() => provider.endVacation());
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.destructive,
                        ),
                        child: Text(strings.text('Tắt nghỉ phép', 'Turn off')),
                      ),
                    ),
                  ] else ...[
                    Text(
                      strings.text(
                        'Tạm dừng countdown và escalation trong khoảng thời gian bạn chọn.',
                        'Pause countdown and escalation for the selected duration.',
                      ),
                      style: AppTextStyles.body,
                    ),
                    const SizedBox(height: 18),
                    Text(
                      _formatHours(strings, selectedHours.round()),
                      style: AppTextStyles.h2.copyWith(
                        fontSize: 32,
                        color: AppColors.primary,
                      ),
                    ),
                    Slider(
                      value: selectedHours,
                      min: 1,
                      max: 24,
                      divisions: 23,
                      onChanged: (value) => setState(() => selectedHours = value),
                    ),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: Text(strings.text('Đóng', 'Close')),
                ),
                if (!provider.isVacation)
                  ElevatedButton(
                    onPressed: () async {
                      Navigator.pop(dialogContext);
                      await _runGuarded(
                        () => provider.setSleepModeHours(selectedHours.round()),
                      );
                    },
                    child: Text(strings.text('Bắt đầu', 'Start')),
                  ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _showLanguageDialog(BuildContext context) async {
    final provider = context.read<AppProvider>();
    final strings = _snapshotStrings();

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(strings.text('Ngôn ngữ', 'Language')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _LanguageOption(
                label: 'Tiếng Việt',
                selected: provider.language == AppLanguage.vi,
                onTap: () async {
                  await provider.setLanguage(AppLanguage.vi);
                  if (dialogContext.mounted) {
                    Navigator.pop(dialogContext);
                  }
                },
              ),
              _LanguageOption(
                label: 'English',
                selected: provider.language == AppLanguage.en,
                onTap: () async {
                  await provider.setLanguage(AppLanguage.en);
                  if (dialogContext.mounted) {
                    Navigator.pop(dialogContext);
                  }
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showServerConfigDialog(BuildContext context) async {
    final strings = _snapshotStrings();
    final provider = context.read<AppProvider>();
    final controller = TextEditingController(text: AppConstants.backendBaseUrl);
    String? healthCheckStatus;
    bool? healthCheckOk;
    bool testingHealth = false;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          Future<void> pingServer() async {
            final parsed = AppConstants.parseServerPayload(controller.text) ??
                AppConstants.backendBaseUrl;
            setDialogState(() {
              testingHealth = true;
              healthCheckStatus = strings.text('Đang kiểm tra /health...', 'Checking /health...');
              healthCheckOk = null;
            });
            try {
              final sw = Stopwatch()..start();
              final res = await http
                  .get(Uri.parse('$parsed/health'))
                  .timeout(const Duration(seconds: 5));
              sw.stop();
              if (res.statusCode == 200) {
                final data = jsonDecode(res.body);
                final ips = (data is Map && data['lanIps'] is List)
                    ? (data['lanIps'] as List).join(', ')
                    : '';
                setDialogState(() {
                  testingHealth = false;
                  healthCheckOk = true;
                  healthCheckStatus = strings.text(
                    'OK (${sw.elapsedMilliseconds}ms)${ips.isNotEmpty ? ' · LAN: $ips' : ''}',
                    'OK (${sw.elapsedMilliseconds}ms)${ips.isNotEmpty ? ' · LAN: $ips' : ''}',
                  );
                });
              } else {
                setDialogState(() {
                  testingHealth = false;
                  healthCheckOk = false;
                  healthCheckStatus = 'HTTP ${res.statusCode}';
                });
              }
            } catch (e) {
              setDialogState(() {
                testingHealth = false;
                healthCheckOk = false;
                healthCheckStatus = strings.text('Không kết nối được: $e', 'Unreachable: $e');
              });
            }
          }

          return AlertDialog(
            title: Text(strings.text('Cấu hình Máy chủ Backend', 'Backend Server URL')),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    strings.text(
                      'Nhập IP LAN (vd: 192.168.1.5), URL HTTPS, JSON hoặc URI safesolo://server?url=... sao chép từ Topbar Web Admin.',
                      'Enter LAN IP, HTTPS URL, JSON or safesolo://server?url=... copied from Web Admin Topbar.',
                    ),
                    style: const TextStyle(fontSize: 12.5, color: Colors.black87),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: controller,
                    decoration: const InputDecoration(
                      hintText: 'safesolo://server?url=http://192.168.1.5:4000/api',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      OutlinedButton.icon(
                        onPressed: () async {
                          final clip = await Clipboard.getData(Clipboard.kTextPlain);
                          final text = clip?.text?.trim() ?? '';
                          if (text.isNotEmpty) {
                            final parsed = AppConstants.parseServerPayload(text);
                            controller.text = parsed ?? text;
                            await pingServer();
                          }
                        },
                        icon: const Icon(Icons.content_paste, size: 15),
                        label: Text(strings.text('Dán URI', 'Paste'), style: const TextStyle(fontSize: 12)),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: testingHealth ? null : pingServer,
                        icon: const Icon(Icons.network_check, size: 15),
                        label: Text(strings.text('Test /health', 'Test'), style: const TextStyle(fontSize: 12)),
                      ),
                    ],
                  ),
                  if (healthCheckStatus != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      healthCheckStatus!,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: healthCheckOk == true
                            ? Colors.green.shade700
                            : (healthCheckOk == false ? Colors.red.shade700 : Colors.blueGrey),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () async {
                  await provider.setCustomServerUrl('');
                  if (dialogContext.mounted) {
                    Navigator.pop(dialogContext);
                  }
                },
                child: Text(strings.text('Mặc định', 'Default')),
              ),
              ElevatedButton(
                onPressed: () async {
                  final parsed = AppConstants.parseServerPayload(controller.text) ??
                      controller.text.trim();
                  await provider.setCustomServerUrl(parsed);
                  if (dialogContext.mounted) {
                    Navigator.pop(dialogContext);
                  }
                },
                child: Text(strings.text('Lưu', 'Save')),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _saveAutomation(
    AppProvider provider, {
    bool? shakeSos,
    int? shakeSensitivity,
    bool? fallDetection,
    bool? geofenceAutoCheckin,
    String? dailyReminderTime,
    bool? pillReminder,
    String? pillTime,
    bool? stepTrackingEnabled,
  }) async {
    final current = provider.automation;
    await _runGuarded(
      () => provider.setAutomation(
        Automation(
          dailyReminderTime: dailyReminderTime ?? current.dailyReminderTime,
          shakeSos: shakeSos ?? current.shakeSos,
          shakeSensitivity: shakeSensitivity ?? current.shakeSensitivity,
          fallDetection: fallDetection ?? current.fallDetection,
          geofenceAutoCheckin: geofenceAutoCheckin ?? current.geofenceAutoCheckin,
          pillReminder: pillReminder ?? current.pillReminder,
          pillTime: pillTime ?? current.pillTime,
          stepTrackingEnabled:
              stepTrackingEnabled ?? current.stepTrackingEnabled,
        ),
      ),
    );
  }

  Future<void> _toggleStepTracking(
    AppProvider provider,
    bool enabled,
  ) async {
    final strings = _snapshotStrings();
    if (!enabled) {
      await _saveAutomation(provider, stepTrackingEnabled: false);
      return;
    }

    var status = await Permission.activityRecognition.status;
    if (!status.isGranted) {
      status = await Permission.activityRecognition.request();
    }

    if (!status.isGranted) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            strings.text(
              'SafeSolo cần quyền nhận diện hoạt động để đếm bước chân.',
              'SafeSolo needs activity recognition permission to count steps.',
            ),
          ),
          action: status.isPermanentlyDenied
              ? SnackBarAction(
                  label: strings.text('Mở cài đặt', 'Open settings'),
                  onPressed: openAppSettings,
                )
              : null,
        ),
      );
      return;
    }

    await _saveAutomation(provider, stepTrackingEnabled: true);
  }

  Future<void> _saveSecurity(
    AppProvider provider, {
    String? realPin,
    String? duressPin,
    bool? stealthMode,
    int? autoWipeDays,
  }) async {
    final current = provider.security;
    await _runGuarded(
      () => provider.setSecurity(
        Security(
          realPin: realPin ?? current.realPin,
          duressPin: duressPin ?? current.duressPin,
          stealthMode: stealthMode ?? current.stealthMode,
          autoWipeDays: autoWipeDays ?? current.autoWipeDays,
          encryptionEnabled: current.encryptionEnabled,
        ),
      ),
    );
  }

  Future<void> _runGuarded(Future<void> Function() action) async {
    try {
      await action();
    } catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString())),
      );
    }
  }

  static String _formatHours(AppStrings strings, int hours) {
    final days = hours ~/ 24;
    final remainHours = hours % 24;
    if (days == 0) {
      return '${hours}h';
    }
    if (remainHours == 0) {
      return strings.text('$days ngày', '$days days');
    }
    return strings.text('$days ngày $remainHours h', '$days days $remainHours h');
  }

  static TimeOfDay _parseTimeOfDay(String value) {
    final parts = value.split(':');
    if (parts.length != 2) {
      return const TimeOfDay(hour: 8, minute: 0);
    }
    return TimeOfDay(
      hour: int.tryParse(parts[0]) ?? 8,
      minute: int.tryParse(parts[1]) ?? 0,
    );
  }

  static String _formatTimeOfDay(TimeOfDay time) {
    final hour = time.hour.toString().padLeft(2, '0');
    final minute = time.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  static String _formatDateTime(DateTime? value) {
    if (value == null) {
      return '--';
    }
    final hour = value.hour.toString().padLeft(2, '0');
    final minute = value.minute.toString().padLeft(2, '0');
    final day = value.day.toString().padLeft(2, '0');
    final month = value.month.toString().padLeft(2, '0');
    return '$hour:$minute $day/$month/${value.year}';
  }
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({required this.name, required this.subtitle, this.onTap});

  final String name;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: AppCard(
        child: Row(
          children: [
            Container(
              width: 50,
              height: 50,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: AppColors.safeGradient,
              ),
              alignment: Alignment.center,
              child: Text(
                name.trim().isNotEmpty ? name.trim().substring(0, 1).toUpperCase() : 'U',
                style: AppTextStyles.h3.copyWith(color: Colors.white),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: AppTextStyles.title.copyWith(
                      color: isDark ? AppDarkColors.textPrimary : AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: AppTextStyles.body.copyWith(
                      color: isDark ? AppDarkColors.textSecondary : AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              color: isDark ? AppDarkColors.textMuted : AppColors.textMuted,
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(children: children),
    );
  }
}

class _SectionDivider extends StatelessWidget {
  const _SectionDivider();

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Divider(
      height: 1,
      thickness: 1,
      color: isDark ? AppDarkColors.border : AppColors.border,
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.icon,
    required this.title,
    this.subtitle,
    this.valueText,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final String? valueText;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            _LeadingIcon(icon: icon),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: AppTextStyles.title.copyWith(
                      color: isDark ? AppDarkColors.textPrimary : AppColors.textPrimary,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      style: AppTextStyles.caption.copyWith(
                        color: isDark ? AppDarkColors.textSecondary : AppColors.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (valueText != null) ...[
              Flexible(
                child: Text(
                  valueText!,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.bodyStrong.copyWith(
                    color: isDark ? AppDarkColors.primaryGlow : AppColors.primary,
                  ),
                ),
              ),
              const SizedBox(width: 6),
            ],
            Icon(
              Icons.chevron_right_rounded,
              color: isDark ? AppDarkColors.textMuted : AppColors.textMuted,
            ),
          ],
        ),
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.icon,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          _LeadingIcon(icon: icon),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: AppTextStyles.title.copyWith(
                    color: isDark ? AppDarkColors.textPrimary : AppColors.textPrimary,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: AppTextStyles.caption.copyWith(
                      color: isDark ? AppDarkColors.textSecondary : AppColors.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          Switch.adaptive(
            value: value,
            onChanged: onChanged,
            activeThumbColor: AppColors.primary,
            activeTrackColor: isDark ? AppDarkColors.primarySoft : AppColors.primarySoft,
            thumbColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.selected)) {
                return isDark ? AppDarkColors.primary : AppColors.primary;
              }
              return isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
            }),
            trackColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.selected)) {
                return isDark ? AppDarkColors.primarySoft : AppColors.primarySoft;
              }
              return isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0);
            }),
            trackOutlineColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.selected)) {
                return Colors.transparent;
              }
              return isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1);
            }),
          ),
        ],
      ),
    );
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.icon,
    required this.title,
    required this.valueText,
    required this.minLabel,
    required this.maxLabel,
    required this.min,
    required this.max,
    required this.divisions,
    required this.value,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final IconData icon;
  final String title;
  final String valueText;
  final String minLabel;
  final String maxLabel;
  final double min;
  final double max;
  final int divisions;
  final double value;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      child: Column(
        children: [
          Row(
            children: [
              _LeadingIcon(icon: icon),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  title,
                  style: AppTextStyles.title.copyWith(
                    color: isDark ? AppDarkColors.textPrimary : AppColors.textPrimary,
                  ),
                ),
              ),
              Text(
                valueText,
                style: AppTextStyles.title.copyWith(
                  color: isDark ? AppDarkColors.primaryGlow : AppColors.primary,
                ),
              ),
            ],
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: isDark ? AppDarkColors.primary : AppColors.primary,
              inactiveTrackColor: isDark ? AppDarkColors.border : const Color(0xFFE2E8F0),
              thumbColor: isDark ? Colors.white : AppColors.primary,
              overlayColor: (isDark ? AppDarkColors.primary : AppColors.primary).withValues(alpha: 0.15),
              trackHeight: 5,
            ),
            child: Slider(
              value: value,
              min: min,
              max: max,
              divisions: divisions,
              onChanged: onChanged,
              onChangeEnd: onChangeEnd,
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                minLabel,
                style: AppTextStyles.caption.copyWith(
                  color: isDark ? AppDarkColors.textMuted : AppColors.textMuted,
                ),
              ),
              Text(
                maxLabel,
                style: AppTextStyles.caption.copyWith(
                  color: isDark ? AppDarkColors.textMuted : AppColors.textMuted,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LeadingIcon extends StatelessWidget {
  const _LeadingIcon({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: isDark ? AppDarkColors.primarySoft : AppColors.primarySoft,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Icon(
        icon,
        color: isDark ? AppDarkColors.primaryGlow : AppColors.primary,
      ),
    );
  }
}

class _LanguageOption extends StatelessWidget {
  const _LanguageOption({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: AppTextStyles.bodyLarge.copyWith(
                  color: isDark ? AppDarkColors.textPrimary : AppColors.textPrimary,
                ),
              ),
            ),
            Icon(
              selected
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              color: selected
                  ? (isDark ? AppDarkColors.primaryGlow : AppColors.primary)
                  : (isDark ? AppDarkColors.textMuted : AppColors.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}
