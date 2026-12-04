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
import '../../core/widgets/top_toast.dart';
import '../../services/ai_solocare_service.dart';
import '../../services/native_alarm_bridge.dart';
import '../../services/offline_sos_service.dart';
import '../../services/push_notification_service.dart';
import '../../services/watch_sync_manager.dart';
import '../emergency/solocare_ai_sheet.dart';
import '../health/health_history_page.dart';
import 'widgets/checkin_ringtone_sheet.dart';
import 'widgets/settings_bento_grid.dart';
import 'widgets/settings_profile_header.dart';
import 'widgets/settings_tiles.dart';
import 'widgets/settings_widget_gallery_sheet.dart';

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
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  static String _normalizeForSearch(String input) {
    var s = input.toLowerCase().trim();
    const map = {
      'à': 'a', 'á': 'a', 'ạ': 'a', 'ả': 'a', 'ã': 'a',
      'â': 'a', 'ầ': 'a', 'ấ': 'a', 'ậ': 'a', 'ẩ': 'a', 'ẫ': 'a',
      'ă': 'a', 'ằ': 'a', 'ắ': 'a', 'ặ': 'a', 'ẳ': 'a', 'ẵ': 'a',
      'è': 'e', 'é': 'e', 'ẹ': 'e', 'ẻ': 'e', 'ẽ': 'e',
      'ê': 'e', 'ề': 'e', 'ế': 'e', 'ệ': 'e', 'ể': 'e', 'ễ': 'e',
      'ì': 'i', 'í': 'i', 'ị': 'i', 'ỉ': 'i', 'ĩ': 'i',
      'ò': 'o', 'ó': 'o', 'ọ': 'o', 'ỏ': 'o', 'õ': 'o',
      'ô': 'o', 'ồ': 'o', 'ố': 'o', 'ộ': 'o', 'ổ': 'o', 'ỗ': 'o',
      'ơ': 'o', 'ờ': 'o', 'ớ': 'o', 'ợ': 'o', 'ở': 'o', 'ỡ': 'o',
      'ù': 'u', 'ú': 'u', 'ụ': 'u', 'ủ': 'u', 'ũ': 'u',
      'ư': 'u', 'ừ': 'u', 'ứ': 'u', 'ự': 'u', 'ử': 'u', 'ữ': 'u',
      'ỳ': 'y', 'ý': 'y', 'ỵ': 'y', 'ỷ': 'y', 'ỹ': 'y',
      'đ': 'd',
    };
    map.forEach((k, v) => s = s.replaceAll(k, v));
    return s;
  }

  bool _matchesQuery(String keywords) {
    final q = _normalizeForSearch(_searchQuery);
    if (q.isEmpty) return true;
    return _normalizeForSearch(keywords).contains(q);
  }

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

  Widget _buildGroupWithDividers(List<Widget> items) {
    final spaced = <Widget>[];
    for (int i = 0; i < items.length; i++) {
      spaced.add(items[i]);
      if (i < items.length - 1) {
        spaced.add(const SettingsDivider());
      }
    }
    return SettingsGroupCard(children: spaced);
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    final strings = AppStrings.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final automation = provider.automation;
    final security = provider.security;
    final graceValue = _graceHoursDraft ?? provider.graceHours.toDouble();
    final autoWipeValue = _autoWipeDaysDraft ?? security.autoWipeDays.toDouble();
    final isSearching = _searchQuery.trim().isNotEmpty;

    final quietStart = provider.user?.quietHoursStart ?? '23:00';
    final quietEnd = provider.user?.quietHoursEnd ?? '06:00';

    // --- Group 1: Điểm danh & Nhạc chuông (đã gom từ Home) ---
    final group1Items = <Widget>[
      if (_matchesQuery('nhac chuong giong noi am thanh ringtone mp3 bao thuc'))
        SettingsActionTile(
          tileKey: const Key('settings_ringtone_tile'),
          icon: Icons.music_note_rounded,
          accentColor: const Color(0xFF10B981),
          title: strings.text('Nhạc chuông & Giọng nói nhắc', 'Check-in ringtone & voice'),
          valueText: checkinSoundStyleDisplayLabel(
            provider.user?.checkinSoundStyle ?? 'GENTLE_CHIME',
            customTitle: provider.customRingtoneTitle,
          ),
          onTap: () => showCheckinRingtoneSheet(context, runGuarded: _runGuarded),
        ),
      if (_matchesQuery('lich co dinh ho so mau diem danh schedule preset'))
        SettingsActionTile(
          tileKey: const Key('settings_schedule_tile'),
          icon: Icons.event_repeat_rounded,
          accentColor: const Color(0xFF0284C7),
          title: strings.text('Lịch cố định & Hồ sơ mẫu', 'Fixed schedule & Presets'),
          valueText: (provider.user?.checkinEnabled == false)
              ? strings.text('Đang tắt', 'Off')
              : provider.isVacation
                  ? strings.text('Tạm nghỉ', 'Paused')
                  : (provider.user?.checkinScheduleTimes.join(', ') ?? '21:00'),
          onTap: () => _showSmartScheduleSheet(context),
        ),
      if (_matchesQuery('han diem danh an toan chu ky thoi gian grace hours'))
        SettingsSliderTile(
          icon: Icons.access_time_rounded,
          title: strings.text('Hạn điểm danh an toàn', 'Safety check-in window'),
          valueText: _formatHours(strings, graceValue.round()),
          minLabel: '1h',
          maxLabel: '72h',
          min: 1,
          max: 72,
          divisions: 71,
          value: graceValue.clamp(1, 72),
          presets: const [
            SettingsSliderPreset(6, '6h'),
            SettingsSliderPreset(12, '12h'),
            SettingsSliderPreset(24, '24h'),
            SettingsSliderPreset(48, '48h'),
          ],
          onChanged: (value) => setState(() => _graceHoursDraft = value),
          onChangeEnd: (value) async {
            await _runGuarded(
              () => context.read<AppProvider>().setGraceHours(value.round()),
            );
            if (mounted) setState(() => _graceHoursDraft = null);
          },
        ),
      if (_matchesQuery('nhac nho moi ngay daily reminder'))
        SettingsActionTile(
          icon: Icons.notifications_active_outlined,
          title: strings.text('Nhắc nhở mỗi ngày', 'Daily reminder'),
          valueText: automation.dailyReminderTime,
          onTap: () => _pickReminderTime(context),
        ),
      if (_matchesQuery('gio yen tinh khong lam phien ngu quiet hours'))
        SettingsActionTile(
          tileKey: const Key('settings_quiet_hours_tile'),
          icon: Icons.bedtime_outlined,
          accentColor: const Color(0xFF6366F1),
          title: strings.text('Giờ yên tĩnh (Không làm phiền)', 'Quiet hours'),
          valueText: '$quietStart – $quietEnd',
          onTap: () => _showQuietHoursSheet(context),
        ),
      if (_matchesQuery('khien dem bao ve giac ngu night shield'))
        SettingsSwitchTile(
          tileKey: const Key('settings_night_shield_switch'),
          icon: Icons.nightlight_round,
          accentColor: const Color(0xFF6366F1),
          title: strings.text('Khiên Đêm (Night Shield)', 'Night Shield'),
          subtitle: strings.text('Giám sát giấc ngủ thụ động & bảo vệ ban đêm', 'Passive sleep & overnight protection'),
          value: provider.isNightShieldActive,
          onChanged: (val) => _runGuarded(() => provider.setNightShieldEnabled(val)),
        ),
      if (_matchesQuery('che do nghi phep tam dung vacation pause'))
        SettingsActionTile(
          icon: Icons.flight_takeoff_rounded,
          accentColor: const Color(0xFFF59E0B),
          title: strings.text('Chế độ nghỉ phép', 'Vacation mode'),
          valueText: provider.isVacation
              ? strings.text('Đang bật', 'On')
              : strings.text('Đang tắt', 'Off'),
          onTap: () => _showVacationDialog(context),
        ),
      if (_matchesQuery('dem buoc chan calo step tracking'))
        SettingsSwitchTile(
          icon: Icons.directions_walk_rounded,
          title: strings.text('Đếm bước chân & calo', 'Steps & calories'),
          value: automation.stepTrackingEnabled,
          onChanged: (value) => _toggleStepTracking(provider, value),
        ),
    ];

    // --- Group 2: Thiết bị, Hồ sơ & Cảm biến ---
    final group2Items = <Widget>[
      if (_matchesQuery('thiet bi deo dong ho thong minh smartwatch galaxy watch'))
        SettingsActionTile(
          icon: Icons.watch_rounded,
          accentColor: const Color(0xFF4F46E5),
          title: strings.text('Thiết bị đeo & Đồng hồ thông minh', 'Wearable & Smartwatch'),
          valueText: WatchSyncManager.instance.isConnected
              ? '${WatchSyncManager.instance.deviceModel} · Đã kết nối'
              : strings.text('Chưa kết nối thiết bị', 'Not connected'),
          onTap: () => Navigator.pushNamed(context, '/smartwatch'),
        ),
      if (_matchesQuery('ho so y te khan cap nhom mau di ung medical'))
        SettingsActionTile(
          icon: Icons.favorite_border_rounded,
          accentColor: const Color(0xFFEF4444),
          title: strings.text('Hồ sơ y tế khẩn cấp', 'Emergency medical profile'),
          onTap: () => Navigator.pushNamed(context, '/medical'),
        ),
      if (_matchesQuery('nguoi bao ho nguoi than guardians circle'))
        SettingsActionTile(
          icon: Icons.groups_2_outlined,
          accentColor: const Color(0xFF0EA5E9),
          title: strings.text('Người bảo hộ', 'Guardians'),
          onTap: () => Navigator.pushNamed(context, '/network'),
        ),
      if (_matchesQuery('lich su suc khoe health history'))
        SettingsActionTile(
          icon: Icons.query_stats_rounded,
          title: strings.text('Lịch sử sức khỏe', 'Health history'),
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const HealthHistoryPage()),
            );
          },
        ),
      if (_matchesQuery('huy hieu cua toi thanh tuu achievements badges'))
        SettingsActionTile(
          icon: Icons.workspace_premium_outlined,
          accentColor: const Color(0xFFF59E0B),
          title: strings.text('Huy hiệu của tôi', 'My achievements'),
          onTap: () => Navigator.pushNamed(context, '/achievements'),
        ),
      if (_matchesQuery('phat hien te nga fall detection cam bien'))
        SettingsSwitchTile(
          icon: Icons.monitor_heart_outlined,
          accentColor: const Color(0xFFEF4444),
          title: strings.text('Phát hiện té ngã', 'Fall detection'),
          value: automation.fallDetection,
          onChanged: (value) => _saveAutomation(provider, fallDetection: value),
        ),
      if (_matchesQuery('lac may tao sos shake sos'))
        SettingsSwitchTile(
          icon: Icons.vibration_rounded,
          accentColor: const Color(0xFFEA580C),
          title: strings.text('Lắc máy tạo SOS', 'Shake for SOS'),
          value: automation.shakeSos,
          onChanged: (value) => _saveAutomation(provider, shakeSos: value),
        ),
      if (_matchesQuery('tu dong diem danh khi ve nha geofence auto checkin'))
        SettingsSwitchTile(
          icon: Icons.home_work_outlined,
          title: strings.text('Tự động điểm danh khi về nhà', 'Auto check-in at home'),
          value: automation.geofenceAutoCheckin,
          onChanged: (value) => _saveAutomation(provider, geofenceAutoCheckin: value),
        ),
      if (_matchesQuery('nhac uong thuoc lich thuoc pill medication'))
        SettingsSwitchTile(
          icon: Icons.medication_liquid_outlined,
          accentColor: const Color(0xFF0D9488),
          title: strings.text('Nhắc uống thuốc', 'Medication reminder'),
          value: automation.pillReminder,
          onChanged: (value) => _saveAutomation(provider, pillReminder: value),
        ),
      if (_matchesQuery('lich gio uong thuoc hang ngay daily medication schedule'))
        SettingsActionTile(
          icon: Icons.alarm_rounded,
          accentColor: const Color(0xFF0D9488),
          title: strings.text('Lịch & giờ uống thuốc hằng ngày', 'Daily medication schedule'),
          valueText: strings.text('Cài đặt giờ', 'Set times'),
          onTap: () => Navigator.pushNamed(context, '/medical'),
        ),
    ];

    // --- Group 3: Trợ giúp & Hướng dẫn (đặt trước 2200px cho test nhom16 & app_user_guide) ---
    final group3Items = <Widget>[
      if (_matchesQuery('huong dan su dung safesolo user guide'))
        SettingsActionTile(
          icon: Icons.menu_book_rounded,
          accentColor: const Color(0xFF10B981),
          title: strings.text('Hướng dẫn sử dụng SafeSolo', 'SafeSolo User Guide'),
          subtitle: strings.text('Làm chủ 6 tính năng bảo vệ sự sống cá nhân', 'Master 6 personal life-protection features'),
          valueText: strings.text('Chi tiết', 'Details'),
          onTap: () => Navigator.pushNamed(context, '/user-guide'),
        ),
      if (_matchesQuery('cam nang an toan tinh huong safety guides camera taxi'))
        SettingsActionTile(
          icon: Icons.shield_outlined,
          accentColor: const Color(0xFF0284C7),
          title: strings.text('Cẩm nang an toàn tình huống', 'Situational safety guides'),
          subtitle: strings.text('Dò camera, bám đuôi, taxi đêm, hỏa hoạn', 'Hidden cameras, stalking, night taxi, fire exit'),
          valueText: strings.text('12 mẹo', '12 tips'),
          onTap: () => Navigator.pushNamed(context, '/safety-guides'),
        ),
      if (provider.committeeDemoModeEnabled && _matchesQuery('hop cat trinh dien hoi dong defense demo sandbox'))
        SettingsActionTile(
          icon: Icons.science_rounded,
          accentColor: const Color(0xFF8B5CF6),
          title: strings.text('Hộp Cát Trình Diễn [Dành cho Hội đồng]', 'Defense Demo Sandbox [Committee]'),
          subtitle: strings.text('Công cụ giả lập kịch bản kiểm thử khi bảo vệ khóa luận', 'Simulation sandbox for live thesis committee demo'),
          valueText: strings.text('Hội đồng', 'Demo'),
          onTap: () => Navigator.pushNamed(context, '/demo-sandbox'),
        ),
      if (_matchesQuery('cam nang so cuu khan cap cpr fast heimlich first aid'))
        SettingsActionTile(
          icon: Icons.medical_services_outlined,
          accentColor: const Color(0xFFEF4444),
          title: strings.text('Cẩm nang sơ cứu khẩn cấp', 'Emergency first aid guide'),
          subtitle: strings.text('Ép tim CPR Metronome, đột quỵ FAST, Heimlich', 'CPR Metronome, stroke FAST, Heimlich choking'),
          valueText: strings.text('Chuẩn y tế', 'Medical'),
          onTap: () => Navigator.pushNamed(context, '/first-aid'),
        ),
    ];

    // --- Group 4: SoloCare AI & Hiển thị (gom Widget + AI Controls) ---
    final group4Items = <Widget>[
      if (_matchesQuery('che do nen toi dark mode light giao dien theme'))
        SettingsSwitchTile(
          icon: provider.isDarkMode ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
          accentColor: const Color(0xFF8B5CF6),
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
      if (_matchesQuery('ngon ngu language tieng viet english'))
        SettingsActionTile(
          icon: Icons.translate_rounded,
          accentColor: const Color(0xFF0EA5E9),
          title: strings.text('Ngôn ngữ', 'Language'),
          valueText: provider.language == AppLanguage.vi ? 'Tiếng Việt' : 'English',
          onTap: () => _showLanguageDialog(context),
        ),
      if (_matchesQuery('widget man hinh chinh tien ich ghim home screen widget'))
        SettingsActionTile(
          tileKey: const Key('settings_home_widget_tile'),
          icon: Icons.widgets_rounded,
          accentColor: const Color(0xFF10B981),
          title: strings.text('Widget Màn hình chính', 'Home Screen Widget'),
          subtitle: strings.text('4 mẫu widget, ghim nhanh & đồng bộ trạng thái 1 chạm', '4 templates, quick pin & 1-tap sync'),
          valueText: strings.text('Tùy chỉnh', 'Customize'),
          onTap: () => showSettingsHomeWidgetSheet(context),
        ),
      if (_matchesQuery('nut noi tro ly solocare ai floating orb chatbot'))
        SettingsSwitchTile(
          tileKey: const Key('settings_ai_orb_switch'),
          icon: Icons.auto_awesome_rounded,
          accentColor: const Color(0xFF8B5CF6),
          title: strings.text('Nút nổi Trợ lý SoloCare AI', 'SoloCare AI Floating Orb'),
          subtitle: strings.text('Hiển thị bóng trợ lý thông minh theo ngữ cảnh mọi màn hình', 'Show context-aware AI assistant orb across screens'),
          value: provider.aiFloatingOrbEnabled,
          onChanged: (val) => _runGuarded(() => provider.setAiFloatingOrbEnabled(val)),
        ),
      if (_matchesQuery('tu dong doc huong dan ai tts giong noi speak voice'))
        SettingsSwitchTile(
          tileKey: const Key('settings_ai_tts_switch'),
          icon: Icons.record_voice_over_rounded,
          accentColor: const Color(0xFF8B5CF6),
          title: strings.text('Tự động đọc hướng dẫn AI (TTS)', 'Auto-speak AI replies (TTS)'),
          subtitle: strings.text('Đọc to hướng dẫn sơ cứu & trả lời AI bằng giọng tiếng Việt', 'Read first-aid guidance and AI replies aloud'),
          value: provider.aiAutoSpeakEnabled,
          onChanged: (val) => _runGuarded(() => provider.setAiAutoSpeakEnabled(val)),
        ),
      if (_matchesQuery('xoa lich su tro chuyen ai clear chat history'))
        SettingsActionTile(
          tileKey: const Key('settings_clear_ai_history_tile'),
          icon: Icons.cleaning_services_rounded,
          accentColor: const Color(0xFF64748B),
          title: strings.text('Xóa lịch sử trò chuyện AI', 'Clear AI chat history'),
          valueText: strings.text('Làm mới', 'Clear'),
          onTap: () => _confirmClearAiHistory(context),
        ),
    ];

    // --- Group 5: Bảo mật nâng cao ---
    final group5Items = <Widget>[
      if (_matchesQuery('bao mat tai khoan phien dang nhap mat khau 2fa security'))
        SettingsActionTile(
          icon: Icons.phonelink_lock_rounded,
          accentColor: const Color(0xFF0284C7),
          title: strings.text('Bảo mật tài khoản & Phiên đăng nhập', 'Account security & Active sessions'),
          subtitle: strings.text('Đổi mật khẩu, 2FA, quản lý thiết bị đang đăng nhập', 'Password, 2FA, session management'),
          onTap: () => Navigator.pushNamed(context, '/security'),
        ),
      if (_matchesQuery('ma pin that pin gia cuong ep duress pin'))
        SettingsActionTile(
          icon: Icons.key_rounded,
          accentColor: const Color(0xFFF59E0B),
          title: strings.text('Mã PIN thật và PIN giả', 'Real PIN & duress PIN'),
          onTap: () => Navigator.pushNamed(context, '/security'),
        ),
      if (_matchesQuery('che do an danh may tinh stealth mode calculator'))
        SettingsSwitchTile(
          icon: Icons.calculate_rounded,
          accentColor: const Color(0xFF64748B),
          title: strings.text('Chế độ ẩn danh (Calculator)', 'Stealth mode (Calculator)'),
          value: security.stealthMode,
          onChanged: (value) async {
            await _saveSecurity(provider, stealthMode: value);
            if (value && context.mounted) {
              Navigator.pushNamedAndRemoveUntil(context, '/stealth', (_) => false);
            }
          },
        ),
      if (_matchesQuery('tu huy ket sat auto wipe vault'))
        SettingsSliderTile(
          icon: Icons.delete_sweep_outlined,
          accentColor: const Color(0xFFEF4444),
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
          presets: const [
            SettingsSliderPreset(0, 'Tắt'),
            SettingsSliderPreset(7, '7n'),
            SettingsSliderPreset(30, '30n'),
            SettingsSliderPreset(60, '60n'),
          ],
          onChanged: (value) => setState(() => _autoWipeDaysDraft = value),
          onChangeEnd: (value) async {
            await _saveSecurity(provider, autoWipeDays: value.round());
            if (mounted) setState(() => _autoWipeDaysDraft = null);
          },
        ),
      if (_matchesQuery('ma hoa aes 256 e2e encryption'))
        SettingsActionTile(
          icon: Icons.lock_person_outlined,
          title: strings.text('Mã hóa AES-256 E2E', 'AES-256 E2E encryption'),
          valueText: provider.security.encryptionEnabled
              ? strings.text('Đang bật', 'Enabled')
              : strings.text('Đang tắt', 'Disabled'),
          onTap: () => Navigator.pushNamed(context, '/vault'),
        ),
      if (_matchesQuery('ket sat sinh tu life vault'))
        SettingsActionTile(
          icon: Icons.inventory_2_outlined,
          title: strings.text('Két sắt sinh tử', 'Life vault'),
          onTap: () => Navigator.pushNamed(context, '/vault'),
        ),
    ];

    // --- Group 6: Thông báo & chạy ngầm 24/7 ---
    final group6Items = <Widget>[
      if (_matchesQuery('thong bao day khan cap fcm push notifications'))
        SettingsSwitchTile(
          icon: Icons.notifications_active_outlined,
          title: strings.text('Thông báo đẩy khẩn cấp', 'Emergency push notifications'),
          subtitle: PushNotificationService.instance.isConfigured
              ? strings.text('Firebase FCM + Socket Realtime đang hoạt động', 'Firebase FCM + Realtime Socket active')
              : strings.text(
                  'Chưa cấu hình FCM — đang bảo vệ qua Socket Realtime, Gmail SMTP & SMS Native',
                  'FCM unconfigured — protected via Realtime Socket, Gmail & Native SMS',
                ),
          value: provider.fcmPushEnabled && PushNotificationService.instance.isConfigured,
          onChanged: (value) => _runGuarded(
            () => context.read<AppProvider>().setFcmPushEnabled(value),
          ),
        ),
      if (_matchesQuery('tu dong goi thang khan cap call phone 115'))
        SettingsSwitchTile(
          icon: Icons.phone_forwarded_rounded,
          accentColor: const Color(0xFFEF4444),
          title: strings.text('Tự động gọi thẳng khẩn cấp (CALL_PHONE)', 'Direct Auto-Call Emergency (CALL_PHONE)'),
          subtitle: strings.text(
            'Gọi thẳng 115 / người bảo hộ không cần chạm khi bất tỉnh. Mặc định mở màn hình quay số.',
            'Zero-touch direct call to 115 / guardians when incapacitated.',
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
      if (_matchesQuery('giam sat an toan chay ngam background monitor'))
        SettingsSwitchTile(
          icon: Icons.layers_outlined,
          title: strings.text('Giám sát an toàn chạy ngầm', 'Background safety monitor'),
          value: provider.backgroundMonitorEnabled,
          onChanged: (value) => _runGuarded(
            () => context.read<AppProvider>().setBackgroundMonitorEnabled(value),
          ),
        ),
      if (_matchesQuery('toi uu pin nen 24/7 battery optimization'))
        SettingsActionTile(
          icon: Icons.battery_saver_rounded,
          accentColor: const Color(0xFF10B981),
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
      if (_matchesQuery('sms khan cap tu dong send sms offline'))
        SettingsActionTile(
          icon: Icons.sms_failed_outlined,
          accentColor: const Color(0xFFEA580C),
          title: strings.text('SMS khẩn cấp tự động (SEND_SMS)', 'Auto Emergency SMS (SEND_SMS)'),
          subtitle: strings.text(
            'Tự gửi tin nhắn offline qua SmsManager khi Duress PIN, quá hạn hoặc ngất xỉu',
            'Auto offline SMS via SmsManager on Duress PIN, Dead-Man expiry or fall',
          ),
          valueText: strings.text('Cấp quyền', 'Check'),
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
    ];

    final totalVisible = group1Items.length +
        group2Items.length +
        group3Items.length +
        group4Items.length +
        group5Items.length +
        group6Items.length;

    return AppPage(
      safeBottom: true,
      child: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.only(top: 14, bottom: 120),
        children: [
          // Header Row (Fixed Dark Mode text color!)
          Row(
            children: [
              Expanded(
                child: Text(
                  strings.text('Cài đặt', 'Settings'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.h2.copyWith(
                    fontSize: 24,
                    color: isDark ? AppDarkColors.textPrimary : AppColors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Tooltip(
                message: strings.text('Hỏi SoloCare AI thiết lập nhanh', 'Ask SoloCare AI'),
                child: InkWell(
                  key: const Key('settings_header_ai_btn'),
                  onTap: () => SoloCareAiSheet.show(
                    context,
                    initialMode: SoloCareMode.copilot,
                    activeTab: 'Cài đặt',
                  ),
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF8B5CF6).withValues(alpha: isDark ? 0.2 : 0.12),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: const Color(0xFF8B5CF6).withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.auto_awesome_rounded, size: 15, color: Color(0xFF8B5CF6)),
                        const SizedBox(width: 4),
                        Text(
                          'AI',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: isDark ? const Color(0xFFC4B5FD) : const Color(0xFF7C3AED),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                icon: Icon(
                  Icons.help_outline_rounded,
                  color: isDark ? AppDarkColors.primaryGlow : AppColors.primary,
                  size: 23,
                ),
                tooltip: strings.text('Hướng dẫn sử dụng', 'User Guide'),
                onPressed: () => Navigator.pushNamed(context, '/user-guide'),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Instant Search Bar
          Container(
            decoration: BoxDecoration(
              color: isDark ? AppDarkColors.card : AppColors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: isDark ? AppDarkColors.border : AppColors.border),
            ),
            child: TextField(
              key: const Key('settings_search_field'),
              controller: _searchController,
              onChanged: (v) => setState(() => _searchQuery = v),
              style: TextStyle(
                fontSize: 13.5,
                color: isDark ? AppDarkColors.textPrimary : AppColors.textPrimary,
              ),
              decoration: InputDecoration(
                isDense: true,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                hintText: strings.text(
                  'Tìm cài đặt: nhạc chuông, khiên đêm, widget, PIN...',
                  'Search: ringtone, night shield, widget, PIN...',
                ),
                hintStyle: TextStyle(
                  fontSize: 13,
                  color: isDark ? AppDarkColors.textMuted : AppColors.textMuted,
                ),
                prefixIcon: Icon(
                  Icons.search_rounded,
                  size: 19,
                  color: isDark ? AppDarkColors.textSecondary : AppColors.textSecondary,
                ),
                suffixIcon: isSearching
                    ? IconButton(
                        icon: Icon(
                          Icons.close_rounded,
                          size: 18,
                          color: isDark ? AppDarkColors.textMuted : AppColors.textMuted,
                        ),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _searchQuery = '');
                        },
                      )
                    : null,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              ),
            ),
          ),

          if (!isSearching) ...[
            const SizedBox(height: 12),
            SettingsProfileHeader(
              provider: provider,
              onEditProfile: () => Navigator.pushNamed(context, '/profile-setup'),
              onFixAction: (route) => Navigator.pushNamed(context, route),
            ),
            const SizedBox(height: 12),
            SettingsBentoGrid(
              provider: provider,
              onOpenRingtone: () => showCheckinRingtoneSheet(context, runGuarded: _runGuarded),
              onOpenSchedule: () => _showSmartScheduleSheet(context),
              onToggleDarkMode: () => _runGuarded(
                () => provider.setDarkMode(!provider.isDarkMode),
              ),
              onToggleNightShield: () => _runGuarded(
                () => provider.toggleNightShield(),
              ),
            ),
          ],

          if (isSearching && totalVisible == 0) ...[
            const SizedBox(height: 24),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: isDark ? AppDarkColors.card : AppColors.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: isDark ? AppDarkColors.border : AppColors.border),
              ),
              child: Column(
                children: [
                  Icon(
                    Icons.search_off_rounded,
                    size: 40,
                    color: isDark ? AppDarkColors.textMuted : AppColors.textMuted,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    strings.text('Không tìm thấy mục cài đặt phù hợp', 'No matching setting found'),
                    style: AppTextStyles.title.copyWith(
                      color: isDark ? AppDarkColors.textPrimary : AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    onPressed: () => SoloCareAiSheet.show(
                      context,
                      initialMode: SoloCareMode.companion,
                    ),
                    icon: const Icon(Icons.auto_awesome_rounded, size: 17),
                    label: Text(strings.text('Nhờ SoloCare AI tìm giúp', 'Ask SoloCare AI')),
                  ),
                ],
              ),
            ),
          ],

          if (group1Items.isNotEmpty) ...[
            const SizedBox(height: 16),
            AppSectionLabel(strings.text('Điểm danh & Nhạc chuông', 'Check-in & Ringtone')),
            const SizedBox(height: 8),
            _buildGroupWithDividers(group1Items),
          ],

          if (group2Items.isNotEmpty) ...[
            const SizedBox(height: 16),
            AppSectionLabel(strings.text('Thiết bị, Hồ sơ & Cảm biến', 'Devices, Profile & Sensors')),
            const SizedBox(height: 8),
            _buildGroupWithDividers(group2Items),
          ],

          if (group3Items.isNotEmpty) ...[
            const SizedBox(height: 16),
            AppSectionLabel(strings.text('Trợ giúp & Hướng dẫn', 'Help & Guides')),
            const SizedBox(height: 8),
            _buildGroupWithDividers(group3Items),
          ],

          if (group4Items.isNotEmpty) ...[
            const SizedBox(height: 16),
            AppSectionLabel(strings.text('SoloCare AI & Hiển thị', 'SoloCare AI & Display')),
            const SizedBox(height: 8),
            _buildGroupWithDividers(group4Items),
          ],

          if (group5Items.isNotEmpty) ...[
            const SizedBox(height: 16),
            AppSectionLabel(strings.text('Bảo mật nâng cao', 'Advanced security')),
            const SizedBox(height: 8),
            _buildGroupWithDividers(group5Items),
          ],

          if (group6Items.isNotEmpty) ...[
            const SizedBox(height: 16),
            AppSectionLabel(strings.text('Thông báo & chạy ngầm 24/7', 'Notifications & background 24/7')),
            const SizedBox(height: 8),
            _buildGroupWithDividers(group6Items),
          ],

          if (_devModeEnabled) ...[
            const SizedBox(height: 18),
            Row(
              children: [
                Icon(
                  Icons.developer_mode_rounded,
                  size: 18,
                  color: isDark ? AppDarkColors.textSecondary : AppColors.textSecondary,
                ),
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
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark ? AppDarkColors.textMuted : AppColors.textMuted,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _buildGroupWithDividers([
              SettingsActionTile(
                icon: Icons.dns_rounded,
                title: strings.text('Địa chỉ máy chủ API', 'API Server URL'),
                valueText: AppConstants.backendBaseUrl,
                onTap: () => _showServerConfigDialog(context),
              ),
              SettingsSwitchTile(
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
              SettingsActionTile(
                icon: Icons.biotech_rounded,
                title: strings.text(
                  'Hộp cát Trình diễn Hội đồng (Defense Demo Sandbox)',
                  'Defense Demo Sandbox (Thesis Presentation)',
                ),
                valueText: strings.text('Mở thao trường', 'Open Sandbox'),
                onTap: () => Navigator.pushNamed(context, '/demo-sandbox'),
              ),
            ]),
          ],

          const SizedBox(height: 20),
          OutlinedButton.icon(
            onPressed: () => context.read<AppProvider>().signOut(),
            icon: const Icon(Icons.logout_rounded),
            label: Text(strings.text('Đăng xuất', 'Sign out')),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.destructive,
              side: BorderSide(
                color: isDark
                    ? AppColors.destructive.withValues(alpha: 0.45)
                    : const Color(0xFFFFB8B8),
              ),
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.lg),
              ),
            ),
          ),
          const SizedBox(height: 16),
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
                        color: isDark ? AppDarkColors.textMuted : AppColors.textMuted,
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
                        color: (isDark ? AppDarkColors.textMuted : AppColors.textMuted)
                            .withValues(alpha: 0.75),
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

  Future<void> _confirmClearAiHistory(BuildContext context) async {
    final strings = _snapshotStrings();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text(strings.text('Xóa lịch sử trò chuyện AI?', 'Clear AI chat history?')),
        content: Text(
          strings.text(
            'Toàn bộ tin nhắn trò chuyện với SoloCare AI trên thiết bị và máy chủ sẽ được làm mới. Hồ sơ y tế của bạn vẫn giữ nguyên.',
            'All SoloCare AI messages will be cleared. Your medical profile remains intact.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: Text(strings.text('Hủy', 'Cancel')),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.destructive),
            onPressed: () => Navigator.pop(dialogCtx, true),
            child: Text(strings.text('Xóa lịch sử', 'Clear')),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      final userId = context.read<AppProvider>().user?.id;
      await SoloCareAiService.instance.clearHistory(userId);
      if (context.mounted) {
        TopToast.show(
          context,
          message: strings.text('Đã làm mới lịch sử trò chuyện SoloCare AI.', 'SoloCare AI chat history cleared.'),
          icon: Icons.check_circle_rounded,
        );
      }
    }
  }

  Future<void> _showQuietHoursSheet(BuildContext context) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: isDark ? AppDarkColors.surface : AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return Consumer<AppProvider>(
          builder: (ctx, provider, _) {
            final strings = AppStrings.of(ctx);
            final dark = Theme.of(ctx).brightness == Brightness.dark;
            final start = provider.user?.quietHoursStart ?? '23:00';
            final end = provider.user?.quietHoursEnd ?? '06:00';
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      strings.text('Giờ yên tĩnh (Không làm phiền)', 'Quiet Hours (Do Not Disturb)'),
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: dark ? AppDarkColors.textPrimary : AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      strings.text(
                        'Tạm tắt chuông nhắc điểm danh nhẹ trong khung giờ ngủ. Báo động SOS khẩn cấp vẫn luôn hoạt động.',
                        'Silences gentle check-in reminders during sleep. Emergency SOS always stays active.',
                      ),
                      style: TextStyle(
                        fontSize: 12.5,
                        color: dark ? AppDarkColors.textSecondary : AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 16),
                    SettingsGroupCard(
                      children: [
                        SettingsActionTile(
                          icon: Icons.bedtime_outlined,
                          accentColor: const Color(0xFF6366F1),
                          title: strings.text('Bắt đầu giờ yên tĩnh', 'Quiet hours start'),
                          valueText: start,
                          onTap: () => _pickQuietHours(ctx, isStart: true),
                        ),
                        const SettingsDivider(),
                        SettingsActionTile(
                          icon: Icons.wb_sunny_outlined,
                          accentColor: const Color(0xFFF59E0B),
                          title: strings.text('Kết thúc giờ yên tĩnh', 'Quiet hours end'),
                          valueText: end,
                          onTap: () => _pickQuietHours(ctx, isStart: false),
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

  Future<void> _showSmartScheduleSheet(BuildContext context) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: isDark ? AppDarkColors.surface : AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return Consumer<AppProvider>(
          builder: (ctx, provider, _) {
            final u = provider.user;
            final dark = Theme.of(ctx).brightness == Brightness.dark;
            final titleColor = dark ? AppDarkColors.textPrimary : AppColors.textPrimary;
            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Lịch Điểm Danh Thông Minh',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: titleColor),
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
                    Text('1. Chọn Hồ sơ mẫu (1 chạm)', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: titleColor)),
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
                        Expanded(
                          child: Text(
                            '2. Khung giờ điểm danh cố định',
                            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: titleColor),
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
                    Text(
                      '3. Tạm nghỉ nhanh (Về quê / Ở cùng gia đình)',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: titleColor),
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
    if (picked == null) return;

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
    if (picked == null) return;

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
            final isDark = Theme.of(context).brightness == Brightness.dark;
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
                      style: AppTextStyles.body.copyWith(
                        color: isDark ? AppDarkColors.textSecondary : AppColors.textSecondary,
                      ),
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
                      style: AppTextStyles.body.copyWith(
                        color: isDark ? AppDarkColors.textSecondary : AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      _formatHours(strings, selectedHours.round()),
                      style: AppTextStyles.h2.copyWith(
                        fontSize: 32,
                        color: isDark ? AppDarkColors.primaryGlow : AppColors.primary,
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
                  if (dialogContext.mounted) Navigator.pop(dialogContext);
                },
              ),
              _LanguageOption(
                label: 'English',
                selected: provider.language == AppLanguage.en,
                onTap: () async {
                  await provider.setLanguage(AppLanguage.en);
                  if (dialogContext.mounted) Navigator.pop(dialogContext);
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
          final isDark = Theme.of(context).brightness == Brightness.dark;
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
                  healthCheckStatus = 'OK (${sw.elapsedMilliseconds}ms)${ips.isNotEmpty ? ' · LAN: $ips' : ''}';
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
                    style: TextStyle(
                      fontSize: 12.5,
                      color: isDark ? AppDarkColors.textSecondary : AppColors.textSecondary,
                    ),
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
                            ? Colors.green.shade600
                            : (healthCheckOk == false ? Colors.red.shade600 : Colors.blueGrey),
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
                  if (dialogContext.mounted) Navigator.pop(dialogContext);
                },
                child: Text(strings.text('Mặc định', 'Default')),
              ),
              ElevatedButton(
                onPressed: () async {
                  final parsed = AppConstants.parseServerPayload(controller.text) ??
                      controller.text.trim();
                  await provider.setCustomServerUrl(parsed);
                  if (dialogContext.mounted) Navigator.pop(dialogContext);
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
          stepTrackingEnabled: stepTrackingEnabled ?? current.stepTrackingEnabled,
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
      if (!mounted) return;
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
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString())),
      );
    }
  }

  static String _formatHours(AppStrings strings, int hours) {
    final days = hours ~/ 24;
    final remainHours = hours % 24;
    if (days == 0) return '${hours}h';
    if (remainHours == 0) return strings.text('$days ngày', '$days days');
    return strings.text('$days ngày $remainHours h', '$days days $remainHours h');
  }

  static TimeOfDay _parseTimeOfDay(String value) {
    final parts = value.split(':');
    if (parts.length != 2) return const TimeOfDay(hour: 8, minute: 0);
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
    if (value == null) return '--';
    final hour = value.hour.toString().padLeft(2, '0');
    final minute = value.minute.toString().padLeft(2, '0');
    final day = value.day.toString().padLeft(2, '0');
    final month = value.month.toString().padLeft(2, '0');
    return '$hour:$minute $day/$month/${value.year}';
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
