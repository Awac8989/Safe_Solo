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
import '../../services/blood_type_guide.dart';
import '../../services/native_alarm_bridge.dart';
import '../../services/offline_sos_service.dart';
import '../../services/push_notification_service.dart';
import '../../services/watch_sync_manager.dart';
import '../emergency/solocare_ai_sheet.dart';
import '../health/health_history_page.dart';
import '../security/widgets/stealth_pin_setup_sheet.dart';
import 'widgets/checkin_ringtone_sheet.dart';
import 'widgets/settings_bento_grid.dart';
import 'widgets/settings_profile_header.dart';
import 'widgets/settings_tiles.dart';
import 'widgets/settings_widget_gallery_sheet.dart';
import 'widgets/telegram_hub_sheet.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  double? _graceHoursDraft;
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
    final isSearching = _searchQuery.trim().isNotEmpty;

    final quietStart = provider.user?.quietHoursStart ?? '23:00';
    final quietEnd = provider.user?.quietHoursEnd ?? '06:00';

    final bloodLabel = BloodTypeGuide.displayCode(provider.medical.bloodType);
    final medCount = provider.medical.structuredMedications.isNotEmpty
        ? provider.medical.structuredMedications.length
        : (provider.medical.medications.trim().isEmpty
            ? 0
            : provider.medical.medications.split(',').where((e) => e.trim().isNotEmpty).length);
    final medicalSummary = bloodLabel != 'Chưa rõ'
        ? (medCount > 0
            ? strings.text('Nhóm $bloodLabel · $medCount thuốc', '$bloodLabel · $medCount meds')
            : strings.text('Nhóm máu $bloodLabel', 'Blood $bloodLabel'))
        : strings.text('Chưa cập nhật', 'Not set');

    final guardianCount = provider.orbitMembers.isNotEmpty
        ? provider.orbitMembers.length
        : (provider.user?.emergencyContacts.length ?? 0);

    // --- Group 1: Điểm danh & Giấc ngủ (đã gộp nhắc nhở trùng lặp) ---
    final group1Items = <Widget>[
      if (_matchesQuery('nhac chuong giong noi am thanh ringtone mp3 bao thuc jazz piano classic co dien'))
        SettingsActionTile(
          tileKey: const Key('settings_ringtone_tile'),
          icon: Icons.music_note_rounded,
          accentColor: const Color(0xFF10B981),
          title: strings.text('Nhạc chuông & giọng nói nhắc', 'Check-in ringtone & voice'),
          valueText: checkinSoundStyleDisplayLabel(
            provider.user?.checkinSoundStyle ?? 'GENTLE_CHIME',
            customTitle: provider.customRingtoneTitle,
            soundUri: provider.user?.checkinSoundUri,
          ),
          onTap: () => showCheckinRingtoneSheet(context, runGuarded: _runGuarded),
        ),
      if (_matchesQuery('lich co dinh ho so mau diem danh nhac nho moi ngay schedule preset reminder'))
        SettingsActionTile(
          tileKey: const Key('settings_schedule_tile'),
          icon: Icons.event_repeat_rounded,
          accentColor: const Color(0xFF0284C7),
          title: strings.text('Lịch điểm danh hằng ngày', 'Daily check-in schedule'),
          subtitle: strings.text(
            'Chọn khung giờ quen thuộc & giờ nhắc mỗi ngày',
            'Pick routine check-in slots and daily reminder',
          ),
          valueText: (provider.user?.checkinEnabled == false)
              ? strings.text('Đang tắt', 'Off')
              : provider.isVacation
                  ? strings.text('Tạm nghỉ', 'Paused')
                  : provider.user?.checkinMode == 'INTERVAL'
                      ? strings.text(
                          'Chu kỳ ${_formatHours(strings, provider.graceHours)}',
                          'Every ${_formatHours(strings, provider.graceHours)}',
                        )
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
            final targetHours = value.round();
            final appProvider = context.read<AppProvider>();
            await _runGuarded(
              () => appProvider.setGraceHours(targetHours),
            );
            if (!mounted) return;
            setState(() => _graceHoursDraft = null);
            TopToast.show(
              this.context,
              message: strings.text(
                'Đã cập nhật hạn điểm danh: ${_formatHours(strings, targetHours)}',
                'Safety check-in window updated: ${_formatHours(strings, targetHours)}',
              ),
              icon: Icons.schedule_rounded,
            );
          },
        ),
      if (_matchesQuery('gio ngu yen tinh khong lam phien quiet hours'))
        SettingsActionTile(
          tileKey: const Key('settings_quiet_hours_tile'),
          icon: Icons.bedtime_outlined,
          accentColor: const Color(0xFF6366F1),
          title: strings.text('Giờ ngủ yên tĩnh', 'Quiet sleep hours'),
          subtitle: strings.text(
            'Không đổ chuông nhắc điểm danh trong khung giờ nghỉ ngơi',
            'Silence routine reminders while you sleep',
          ),
          valueText: '$quietStart – $quietEnd',
          onTap: () => _showQuietHoursSheet(context),
        ),
      if (_matchesQuery('bao ve giac ngu ban dem khien dem night shield'))
        SettingsSwitchTile(
          tileKey: const Key('settings_night_shield_switch'),
          icon: Icons.nightlight_round,
          accentColor: const Color(0xFF6366F1),
          title: strings.text('Bảo vệ giấc ngủ ban đêm', 'Overnight safety care'),
          subtitle: strings.text(
            'Theo dõi an toàn nhẹ nhàng suốt đêm, không làm phiền giấc ngủ',
            'Gentle overnight safety monitoring without disturbing sleep',
          ),
          value: provider.isNightShieldActive,
          onChanged: (val) => _runGuarded(() => provider.setNightShieldEnabled(val)),
        ),
      if (_matchesQuery('che do tam nghi nghi phep ve que vacation pause'))
        SettingsActionTile(
          icon: Icons.flight_takeoff_rounded,
          accentColor: const Color(0xFFF59E0B),
          title: strings.text('Chế độ tạm nghỉ', 'Pause check-ins'),
          subtitle: strings.text(
            'Tạm ngưng nhắc khi bạn đi du lịch hoặc ở cùng gia đình',
            'Temporarily pause reminders while traveling or with family',
          ),
          valueText: provider.isVacation
              ? strings.text('Đang nghỉ', 'Paused')
              : strings.text('Đang tắt', 'Off'),
          onTap: () => _showVacationDialog(context),
        ),
      if (_matchesQuery('ban kinh canh bao hiem hoa radar nguy hiem hazard radius'))
        Padding(
          key: const Key('settings_hazard_radius_tile'),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const SettingsLeadingBadge(
                    icon: Icons.radar_rounded,
                    accentColor: Color(0xFFEF4444),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          strings.text(
                            'Bán kính cảnh báo hiểm họa',
                            'Nearby hazard alert radius',
                          ),
                          style: AppTextStyles.title.copyWith(
                            fontSize: 14.5,
                            color: isDark ? AppDarkColors.textPrimary : AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          strings.text(
                            'Chỉ nhận thông báo khi điểm nguy hiểm nằm trong phạm vi đã chọn',
                            'Only receive alerts for hazards within this distance',
                          ),
                          style: AppTextStyles.caption.copyWith(
                            fontSize: 12,
                            color: isDark ? AppDarkColors.textSecondary : AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: const [
                  (300, '300m'),
                  (500, '500m'),
                  (1000, '1 km'),
                  (2000, '2 km'),
                ].map((opt) {
                  final selected = provider.hazardAlertRadiusMeters == opt.$1;
                  return ChoiceChip(
                    key: Key('hazard_radius_chip_${opt.$1}'),
                    label: Text(
                      opt.$2,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: selected
                            ? Colors.white
                            : (isDark ? AppDarkColors.textPrimary : AppColors.textPrimary),
                      ),
                    ),
                    selected: selected,
                    selectedColor: const Color(0xFFEF4444),
                    onSelected: (_) async {
                      await _runGuarded(() => provider.setHazardAlertRadiusMeters(opt.$1));
                      if (!mounted) return;
                      TopToast.show(
                        this.context,
                        message: strings.text(
                          'Đã đặt bán kính cảnh báo hiểm họa: ${opt.$2}',
                          'Hazard alert radius set to ${opt.$2}',
                        ),
                        icon: Icons.radar_rounded,
                      );
                    },
                  );
                }).toList(),
              ),
            ],
          ),
        ),
    ];

    // --- Group 2: Sức khỏe, Người thân & An toàn tự động ---
    final group2Items = <Widget>[
      if (_matchesQuery('ho so y te khan cap nhom mau di ung thuoc medical'))
        SettingsActionTile(
          tileKey: const Key('settings_medical_profile_tile'),
          icon: Icons.favorite_rounded,
          accentColor: const Color(0xFFEF4444),
          title: strings.text('Hồ sơ y tế & nhóm máu', 'Medical profile & blood type'),
          subtitle: strings.text(
            'Nhóm máu, dị ứng, bệnh nền, tủ thuốc & thẻ cấp cứu',
            'Blood type, allergies, conditions, meds & emergency card',
          ),
          valueText: medicalSummary,
          onTap: () => Navigator.pushNamed(context, '/medical'),
        ),
      if (_matchesQuery('nguoi than nhan canh bao nguoi bao ho guardians circle'))
        SettingsActionTile(
          icon: Icons.groups_2_rounded,
          accentColor: const Color(0xFF0EA5E9),
          title: strings.text('Người thân nhận cảnh báo', 'Emergency family contacts'),
          valueText: guardianCount > 0
              ? strings.text('$guardianCount người', '$guardianCount contacts')
              : strings.text('Chưa thêm', 'None yet'),
          onTap: () => Navigator.pushNamed(context, '/network'),
        ),
      if (_matchesQuery('tu thuoc nhac uong thuoc lich gio uong thuoc pill medication'))
        SettingsActionTile(
          tileKey: const Key('settings_medications_tile'),
          icon: Icons.medication_liquid_rounded,
          accentColor: const Color(0xFF0D9488),
          title: strings.text('Tủ thuốc & nhắc uống thuốc hằng ngày', 'Medications & daily reminders'),
          subtitle: strings.text(
            medCount > 0
                ? 'Đang theo dõi $medCount loại thuốc — bấm để xem giờ uống & kiểm tra kỵ thuốc'
                : 'Lưu thuốc đang dùng để nhắc đúng giờ và tránh uống nhầm thuốc kỵ',
            medCount > 0
                ? 'Tracking $medCount medications — tap to manage times and safety'
                : 'Track daily medications with timely reminders and safety checks',
          ),
          valueText: automation.pillReminder || medCount > 0
              ? strings.text('Đang bật', 'Active')
              : strings.text('Thiết lập', 'Set up'),
          onTap: () => Navigator.pushNamed(context, '/medical'),
        ),
      if (_matchesQuery('thiet bi deo dong ho thong minh smartwatch galaxy watch'))
        SettingsActionTile(
          icon: Icons.watch_rounded,
          accentColor: const Color(0xFF4F46E5),
          title: strings.text('Đồng hồ thông minh', 'Smartwatch'),
          valueText: WatchSyncManager.instance.isConnected
              ? '${WatchSyncManager.instance.deviceModel} · Đã kết nối'
              : strings.text('Chưa kết nối thiết bị', 'Not connected'),
          onTap: () => Navigator.pushNamed(context, '/smartwatch'),
        ),
      if (_matchesQuery('phat hien te nga fall detection cam bien'))
        SettingsSwitchTile(
          icon: Icons.monitor_heart_outlined,
          accentColor: const Color(0xFFEF4444),
          title: strings.text('Phát hiện té ngã tự động', 'Automatic fall detection'),
          subtitle: strings.text(
            'Hỏi thăm ngay khi có cú ngã mạnh và báo người thân nếu bạn không phản hồi',
            'Checks on you after a hard fall and alerts family if unresponsive',
          ),
          value: automation.fallDetection,
          onChanged: (value) => _saveAutomation(provider, fallDetection: value),
        ),
      if (_matchesQuery('lac dien thoai cau cuu lac may tao sos shake sos'))
        SettingsSwitchTile(
          icon: Icons.vibration_rounded,
          accentColor: const Color(0xFFEA580C),
          title: strings.text('Lắc điện thoại để cầu cứu', 'Shake phone for help'),
          subtitle: strings.text(
            'Lắc mạnh liên tiếp khi gặp nguy để mở màn hình cầu cứu nhanh',
            'Shake firmly in an emergency to trigger quick help',
          ),
          value: automation.shakeSos,
          onChanged: (value) => _saveAutomation(provider, shakeSos: value),
        ),
      if (_matchesQuery('tu dong diem danh khi ve nha geofence auto checkin'))
        SettingsSwitchTile(
          icon: Icons.home_work_outlined,
          title: strings.text('Tự điểm danh khi về tới nhà', 'Auto check-in at home'),
          value: automation.geofenceAutoCheckin,
          onChanged: (value) => _saveAutomation(provider, geofenceAutoCheckin: value),
        ),
      if (_matchesQuery('dem buoc chan calo van dong step tracking'))
        SettingsSwitchTile(
          icon: Icons.directions_walk_rounded,
          title: strings.text('Đếm bước chân mỗi ngày', 'Daily step counter'),
          value: automation.stepTrackingEnabled,
          onChanged: (value) => _toggleStepTracking(provider, value),
        ),
      if (_matchesQuery('lich su suc khoe nhip tim health history'))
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
    ];

    // --- Group 3: Trợ giúp & Hướng dẫn (giữ trước 2200px cho test nhom16 & app_user_guide) ---
    final group3Items = <Widget>[
      if (_matchesQuery('huong dan su dung safesolo user guide'))
        SettingsActionTile(
          icon: Icons.menu_book_rounded,
          accentColor: const Color(0xFF10B981),
          title: strings.text('Hướng dẫn sử dụng SafeSolo', 'SafeSolo User Guide'),
          subtitle: strings.text('Làm quen nhanh với 6 tính năng bảo vệ hằng ngày', 'Quick walkthrough of 6 everyday safety tools'),
          valueText: strings.text('Chi tiết', 'Read'),
          onTap: () => Navigator.pushNamed(context, '/user-guide'),
        ),
      if (_matchesQuery('cam nang an toan tinh huong safety guides camera taxi'))
        SettingsActionTile(
          icon: Icons.shield_outlined,
          accentColor: const Color(0xFF0284C7),
          title: strings.text('Cẩm nang an toàn tình huống', 'Situational safety guides'),
          subtitle: strings.text('Đi taxi đêm, bị bám đuôi, phòng cháy, kiểm tra phòng trọ', 'Night rides, stalking, fire safety, room check'),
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
      if (_matchesQuery('cam nang so cuu khan cap ep tim dot quy hoc di vat cpr fast heimlich first aid'))
        SettingsActionTile(
          icon: Icons.medical_services_outlined,
          accentColor: const Color(0xFFEF4444),
          title: strings.text('Cẩm nang sơ cứu khẩn cấp', 'Emergency first aid guide'),
          subtitle: strings.text(
            'Hướng dẫn ép tim, nhận biết đột quỵ & xử lý hóc dị vật',
            'Chest compressions, stroke signs & choking rescue steps',
          ),
          valueText: strings.text('Dễ làm', 'Guide'),
          onTap: () => Navigator.pushNamed(context, '/first-aid'),
        ),
    ];

    // --- Group 4: Giao diện & Trợ lý sức khỏe ---
    final group4Items = <Widget>[
      if (_matchesQuery('giao dien toi sang che do nen toi dark mode light theme'))
        SettingsSwitchTile(
          icon: provider.isDarkMode ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
          accentColor: const Color(0xFF8B5CF6),
          title: strings.text('Giao diện tối', 'Dark appearance'),
          subtitle: strings.text(
            provider.isDarkMode
                ? 'Dịu mắt vào ban đêm và tiết kiệm pin'
                : 'Nền sáng rõ nét, dễ đọc ban ngày',
            provider.isDarkMode
                ? 'Easier on the eyes at night and saves battery'
                : 'Bright and clear for daytime reading',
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
      if (_matchesQuery('tien ich ngoai man hinh chinh widget ghim home screen'))
        SettingsActionTile(
          tileKey: const Key('settings_home_widget_tile'),
          icon: Icons.widgets_rounded,
          accentColor: const Color(0xFF10B981),
          title: strings.text('Tiện ích ngoài màn hình chính', 'Home screen shortcut'),
          subtitle: strings.text(
            'Xem nhanh trạng thái & bấm an toàn không cần mở ứng dụng',
            'See status and check in right from your home screen',
          ),
          valueText: strings.text('Tùy chỉnh', 'Customize'),
          onTap: () => showSettingsHomeWidgetSheet(context),
        ),
      if (_matchesQuery('nut noi tro ly suc khoe solocare ai floating orb chatbot'))
        SettingsSwitchTile(
          tileKey: const Key('settings_ai_orb_switch'),
          icon: Icons.auto_awesome_rounded,
          accentColor: const Color(0xFF8B5CF6),
          title: strings.text('Nút trợ lý sức khỏe nổi', 'Floating assistant button'),
          subtitle: strings.text(
            'Hiện nút tròn nhỏ để hỏi nhanh cách xử lý ở mọi màn hình',
            'Show a floating helper button across screens',
          ),
          value: provider.aiFloatingOrbEnabled,
          onChanged: (val) => _runGuarded(() => provider.setAiFloatingOrbEnabled(val)),
        ),
      if (_matchesQuery('tu dong doc to huong dan bang giong noi ai tts speak voice'))
        SettingsSwitchTile(
          tileKey: const Key('settings_ai_tts_switch'),
          icon: Icons.record_voice_over_rounded,
          accentColor: const Color(0xFF8B5CF6),
          title: strings.text('Đọc to hướng dẫn bằng giọng nói', 'Read guidance aloud'),
          subtitle: strings.text(
            'Tự động đọc hướng dẫn sơ cứu và câu trả lời bằng tiếng Việt',
            'Speak first-aid steps and assistant replies aloud',
          ),
          value: provider.aiAutoSpeakEnabled,
          onChanged: (val) => _runGuarded(() => provider.setAiAutoSpeakEnabled(val)),
        ),
      if (_matchesQuery('xoa lich su tro chuyen tro ly ai clear chat history'))
        SettingsActionTile(
          tileKey: const Key('settings_clear_ai_history_tile'),
          icon: Icons.cleaning_services_rounded,
          accentColor: const Color(0xFF64748B),
          title: strings.text('Xóa lịch sử trò chuyện trợ lý', 'Clear assistant chat history'),
          valueText: strings.text('Làm mới', 'Clear'),
          onTap: () => _confirmClearAiHistory(context),
        ),
    ];

    // --- Group 5: Riêng tư, Bảo mật & Tin cậy khi khẩn cấp (đã gộp 2 nhóm trùng lặp) ---
    final group5Items = <Widget>[
      if (_matchesQuery('tai khoan mat khau ma pin an toan bao mat phien dang nhap 2fa duress security'))
        SettingsActionTile(
          icon: Icons.phonelink_lock_rounded,
          accentColor: const Color(0xFF0284C7),
          title: strings.text('Tài khoản, mật khẩu & mã PIN an toàn', 'Account, password & safety PIN'),
          subtitle: strings.text(
            'Đổi mật khẩu, xác minh 2 bước, mã khóa và mã PIN báo động kín',
            'Password, 2-step verification, unlock PIN & silent alarm PIN',
          ),
          onTap: () => Navigator.pushNamed(context, '/security'),
        ),
      if (_matchesQuery('ket sat thong tin rieng tu sinh tu ma hoa life vault'))
        SettingsActionTile(
          icon: Icons.inventory_2_outlined,
          accentColor: const Color(0xFF0D9488),
          title: strings.text('Két sắt thông tin riêng tư', 'Private safety vault'),
          subtitle: strings.text(
            'Lưu mã cửa, giấy tờ quan trọng — được khóa bảo mật riêng',
            'Store door codes and vital notes privately',
          ),
          valueText: provider.security.encryptionEnabled
              ? strings.text('Đang khóa', 'Locked')
              : strings.text('Mở xem', 'Open'),
          onTap: () => Navigator.pushNamed(context, '/vault'),
        ),
      if (_matchesQuery('tu xoa ket sat lau khong dung tu huy auto wipe vault'))
        SettingsActionTile(
          icon: Icons.delete_sweep_outlined,
          accentColor: const Color(0xFFEF4444),
          title: strings.text('Tự xóa két sắt nếu lâu không dùng', 'Auto-clear vault after inactivity'),
          valueText: security.autoWipeDays == 0
              ? strings.text('Đang tắt', 'Off')
              : strings.text('${security.autoWipeDays} ngày', '${security.autoWipeDays} days'),
          onTap: () => _showAutoWipeSheet(context),
        ),
      if (_matchesQuery('ma pin mat khau may tinh an ket sat khoi phuc gmail stealth pin'))
        SettingsActionTile(
          key: const Key('settings_stealth_pin_tile'),
          icon: Icons.pin_rounded,
          accentColor: const Color(0xFF0284C7),
          title: strings.text('Mã PIN Máy tính ẩn & Két sắt', 'Stealth Calculator & Vault PIN'),
          subtitle: strings.text(
            'Tự đặt mật khẩu riêng, mã PIN khẩn & Gmail khôi phục khi quên',
            'Set custom PIN, duress code & Gmail recovery',
          ),
          valueText: security.hasCustomPin
              ? strings.text('Đã đặt PIN', 'PIN set')
              : strings.text('Chưa đặt', 'Not set'),
          onTap: () => showStealthPinSetupSheet(context),
        ),
      if (_matchesQuery('nguy trang ung dung thanh may tinh che do an danh stealth calculator'))
        SettingsSwitchTile(
          key: const Key('settings_stealth_mode_switch'),
          icon: Icons.calculate_rounded,
          accentColor: const Color(0xFF64748B),
          title: strings.text('Ngụy trang thành máy tính', 'Disguise app as calculator'),
          subtitle: strings.text(
            security.hasCustomPin
                ? 'Hiển thị máy tính bỏ túi — gõ PIN của bạn + "=" để mở lại'
                : 'Cần tự đặt mã PIN riêng trước khi bật chế độ máy tính ẩn',
            security.hasCustomPin
                ? 'Show calculator screen — enter your PIN + "=" to unlock'
                : 'Set your own custom PIN before activating stealth calculator',
          ),
          value: security.stealthMode,
          onChanged: (value) async {
            if (value) {
              if (!provider.security.hasCustomPin) {
                final activated = await showStealthPinSetupSheet(
                  context,
                  activateStealthAfterSave: true,
                );
                if (activated && context.mounted) {
                  Navigator.pushNamedAndRemoveUntil(context, '/stealth', (_) => false);
                }
                return;
              }
              final maskedGmail = provider.maskedRecoveryGmail;
              final action = await showDialog<String>(
                context: context,
                builder: (dialogCtx) => AlertDialog(
                  key: const Key('settings_stealth_enter_confirm_dialog'),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                  title: const Text('Bật Máy tính ẩn?'),
                  content: Text(
                    maskedGmail.isNotEmpty
                        ? 'Ứng dụng sẽ chuyển thành màn hình Máy tính.\n\n• Mở lại: gõ mã PIN bạn đã đặt rồi bấm "=".\n• Nếu quên PIN: nhấn giữ chữ "Máy tính" góc trên trái để nhận mã OTP 6 số qua Gmail ($maskedGmail) hoặc dùng Vân tay.'
                        : 'Ứng dụng sẽ chuyển thành màn hình Máy tính.\n\n• Mở lại: gõ mã PIN bạn đã đặt rồi bấm "=".\n• Nếu quên PIN: nhấn giữ chữ "Máy tính" góc trên trái để mở bằng Vân tay / Khóa màn hình.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialogCtx, 'cancel'),
                      child: const Text('Hủy'),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(dialogCtx, 'change_pin'),
                      child: const Text('Đổi PIN'),
                    ),
                    ElevatedButton(
                      key: const Key('settings_stealth_confirm_enter_btn'),
                      onPressed: () => Navigator.pop(dialogCtx, 'enter'),
                      child: const Text('Bật ngay'),
                    ),
                  ],
                ),
              );
              if (!context.mounted) return;
              if (action == 'change_pin') {
                final activated = await showStealthPinSetupSheet(
                  context,
                  activateStealthAfterSave: true,
                );
                if (activated && context.mounted) {
                  Navigator.pushNamedAndRemoveUntil(context, '/stealth', (_) => false);
                }
                return;
              }
              if (action != 'enter') return;
              await _saveSecurity(provider, stealthMode: true);
              if (context.mounted) {
                Navigator.pushNamedAndRemoveUntil(context, '/stealth', (_) => false);
              }
              return;
            }
            await _saveSecurity(provider, stealthMode: false);
          },
        ),
      if (_matchesQuery('thong bao day khan cap canh bao push notifications'))
        SettingsSwitchTile(
          icon: Icons.notifications_active_outlined,
          title: strings.text('Thông báo đẩy khẩn cấp', 'Emergency push notifications'),
          subtitle: PushNotificationService.instance.isConfigured
              ? strings.text(
                  'Đang hoạt động bình thường — báo tức thì khi có sự cố',
                  'Active — instant alerts when an incident occurs',
                )
              : strings.text(
                  'Đang bảo vệ dự phòng qua tin nhắn điện thoại & email',
                  'Protected via backup text messages & email alerts',
                ),
          value: provider.fcmPushEnabled && PushNotificationService.instance.isConfigured,
          onChanged: (value) => _runGuarded(
            () => context.read<AppProvider>().setFcmPushEnabled(value),
          ),
        ),
      if (_matchesQuery('telegram bot ket noi qr thong bao nhac thuoc'))
        SettingsActionTile(
          icon: Icons.send_rounded,
          accentColor: const Color(0xFF0284C7),
          title: strings.text('Kết nối & Thông báo Telegram', 'Telegram connection & alerts'),
          subtitle: strings.text(
            'Quét mã QR để kết nối Bot, nhắc uống thuốc, báo động & nhận tin gia đình',
            'Scan QR to link Bot, get pill reminders, safety alerts & family pings',
          ),
          valueText: strings.text('Mã QR', 'QR Setup'),
          onTap: () => showTelegramHubSheet(context),
        ),
      if (_matchesQuery('tu dong goi cap cuu khan cap 115 nguoi than call phone'))
        SettingsSwitchTile(
          icon: Icons.phone_forwarded_rounded,
          accentColor: const Color(0xFFEF4444),
          title: strings.text('Tự động gọi cấp cứu khi gặp nạn', 'Auto-call emergency contacts'),
          subtitle: strings.text(
            'Tự quay số gọi 115 hoặc người thân ngay khi bạn không thể chạm điện thoại',
            'Automatically calls 115 or family when you cannot touch your phone',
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
                        'Chưa được cấp quyền gọi điện tự động. Ứng dụng sẽ mở sẵn màn hình gọi số khi cần.',
                        'Direct calling permission not granted. The app will open the dialer instead.',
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
      if (_matchesQuery('tu gui tin nhan cau cuu qua sim mat mang sms khan cap offline'))
        SettingsActionTile(
          icon: Icons.sms_failed_outlined,
          accentColor: const Color(0xFFEA580C),
          title: strings.text('Tự gửi tin nhắn cầu cứu qua SIM', 'Auto emergency SMS via SIM'),
          subtitle: strings.text(
            'Tự nhắn vị trí cho người thân ngay cả khi không có Wi-Fi hay mạng di động',
            'Automatically texts your location to family even without internet',
          ),
          valueText: strings.text('Kiểm tra quyền', 'Check'),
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
                              'Đã bật gửi tin nhắn cầu cứu qua SIM khi mất mạng.',
                              'Automatic emergency SMS via SIM is now enabled.',
                            )
                          : strings.text(
                              'Hãy chọn Cho phép quyền tin nhắn để điện thoại có thể tự báo người thân khi mất mạng.',
                              'Please allow SMS permission so your phone can alert family without internet.',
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
                      'Đã sẵn sàng — điện thoại sẽ tự gửi tin nhắn cầu cứu qua SIM khi mất mạng.',
                      'Ready — automatic emergency SMS via SIM is active.',
                    ),
                  ),
                ),
              );
            }
          },
        ),
      if (_matchesQuery('giam sat an toan chay ngam background monitor'))
        SettingsSwitchTile(
          icon: Icons.layers_outlined,
          title: strings.text('Giám sát an toàn chạy ngầm', 'Background safety monitor'),
          subtitle: strings.text(
            'Giữ lớp bảo vệ luôn thức ngay cả khi bạn đóng ứng dụng',
            'Keeps protection active even when the app is closed',
          ),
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
          subtitle: strings.text(
            'Tránh để điện thoại tự tắt cảnh báo khẩn cấp khi tiết kiệm pin',
            'Prevent the phone from pausing safety alerts to save battery',
          ),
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
                      'SafeSolo đã được cấp quyền hoạt động ổn định 24/7.',
                      'SafeSolo is already allowed to run reliably 24/7.',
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
        group5Items.length;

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
                  'Tìm nhanh: nhạc chuông, nhóm máu, thuốc, bảo mật...',
                  'Search: ringtone, blood type, meds, security...',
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
            AppSectionLabel(strings.text('Điểm danh & Giấc ngủ', 'Check-in & Sleep')),
            const SizedBox(height: 8),
            _buildGroupWithDividers(group1Items),
          ],

          if (group2Items.isNotEmpty) ...[
            const SizedBox(height: 16),
            AppSectionLabel(strings.text('Sức khỏe, Người thân & An toàn', 'Health, Family & Safety')),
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
            AppSectionLabel(strings.text('Giao diện & Trợ lý sức khỏe', 'Appearance & Assistant')),
            const SizedBox(height: 8),
            _buildGroupWithDividers(group4Items),
          ],

          if (group5Items.isNotEmpty) ...[
            const SizedBox(height: 16),
            AppSectionLabel(strings.text('Riêng tư, Bảo mật & Tin cậy 24/7', 'Privacy, Security & Reliability')),
            const SizedBox(height: 8),
            _buildGroupWithDividers(group5Items),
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
                      subtitle: const Text('Tự động nhắc theo khung giờ cố định hoặc chu kỳ giờ bạn chọn.'),
                      value: u?.checkinEnabled ?? true,
                      onChanged: (val) => _runGuarded(
                        () => provider.updateCheckinSchedule(checkinEnabled: val),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        ChoiceChip(
                          key: const Key('schedule_mode_scheduled_chip'),
                          label: const Text('Theo giờ cố định', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                          selected: (u?.checkinMode ?? 'SCHEDULED') != 'INTERVAL',
                          onSelected: (_) => _runGuarded(
                            () => provider.updateCheckinSchedule(checkinMode: 'SCHEDULED'),
                          ),
                        ),
                        ChoiceChip(
                          key: const Key('schedule_mode_interval_chip'),
                          label: Text(
                            'Theo chu kỳ (${provider.graceHours}h)',
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                          ),
                          selected: u?.checkinMode == 'INTERVAL',
                          onSelected: (_) => _runGuarded(
                            () => provider.updateCheckinSchedule(
                              checkinMode: 'INTERVAL',
                              timerIntervalMinutes: provider.graceHours * 60,
                            ),
                          ),
                        ),
                      ],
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
                            key: Key('schedule_slot_chip_$slot'),
                            avatar: const Icon(Icons.alarm_rounded, size: 16),
                            label: Text(slot, style: const TextStyle(fontWeight: FontWeight.w700)),
                            onPressed: () => _editFixedCheckinSlot(ctx, provider, slot),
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
                    const SizedBox(height: 6),
                    Text(
                      'Chạm vào mốc giờ để sửa trực tiếp, hoặc bấm "Thêm giờ" để thêm mốc phụ.',
                      style: TextStyle(
                        fontSize: 12,
                        color: dark ? AppDarkColors.textSecondary : AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 16),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.notifications_active_outlined, color: Color(0xFF0284C7)),
                      title: const Text('Giờ nhắc nhẹ mỗi ngày', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                      subtitle: const Text('Chỉ gửi thông báo nhắc phụ hằng ngày (không đổi hạn đếm ngược)', style: TextStyle(fontSize: 12)),
                      trailing: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0284C7).withValues(alpha: dark ? 0.2 : 0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          provider.automation.dailyReminderTime,
                          style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF0284C7)),
                        ),
                      ),
                      onTap: () => _pickReminderTime(ctx),
                    ),
                    const SizedBox(height: 10),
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

  Future<void> _editFixedCheckinSlot(
    BuildContext context,
    AppProvider provider,
    String oldSlot,
  ) async {
    final initial = _parseTimeOfDay(oldSlot);
    final picked = await showTimePicker(
      context: context,
      initialTime: initial,
      builder: (context, child) {
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
          child: child!,
        );
      },
    );
    if (picked == null || !mounted) return;
    final formatted = _formatTimeOfDay(picked);
    final current = List<String>.from(provider.user?.checkinScheduleTimes ?? const ['21:00']);
    final idx = current.indexOf(oldSlot);
    if (idx >= 0) {
      current[idx] = formatted;
    } else {
      current.add(formatted);
    }
    final deduped = current.toSet().toList()..sort();
    await _runGuarded(
      () => provider.updateCheckinSchedule(
        checkinMode: 'SCHEDULED',
        checkinScheduleTimes: deduped,
      ),
    );
    if (mounted) {
      TopToast.show(
        this.context,
        message: 'Đã đổi giờ điểm danh sang $formatted',
        icon: Icons.alarm_on_rounded,
      );
    }
  }

  Future<void> _addFixedCheckinSlot(BuildContext context, AppProvider provider) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 21, minute: 0),
      builder: (context, child) {
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
          child: child!,
        );
      },
    );
    if (picked == null || !mounted) return;
    final formatted = _formatTimeOfDay(picked);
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
    if (mounted) {
      TopToast.show(
        this.context,
        message: 'Đã thêm mốc điểm danh $formatted',
        icon: Icons.alarm_add_rounded,
      );
    }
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

  Future<void> _showAutoWipeSheet(BuildContext context) async {
    final provider = context.read<AppProvider>();
    final strings = _snapshotStrings();
    double draftDays = provider.security.autoWipeDays.toDouble();

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: Theme.of(context).brightness == Brightness.dark
          ? AppDarkColors.surface
          : AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final isDark = Theme.of(ctx).brightness == Brightness.dark;
            final rounded = draftDays.round();
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      strings.text('Tự xóa két sắt nếu lâu không dùng', 'Auto-clear vault after inactivity'),
                      style: AppTextStyles.h3.copyWith(
                        color: isDark ? AppDarkColors.textPrimary : AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      strings.text(
                        'Nếu bạn không mở ứng dụng quá số ngày đã chọn, thông tin trong két sắt sẽ tự động xóa để bảo vệ quyền riêng tư.',
                        'If you do not open the app for the selected number of days, vault notes are cleared automatically.',
                      ),
                      style: TextStyle(
                        fontSize: 12.5,
                        color: isDark ? AppDarkColors.textSecondary : AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      rounded == 0
                          ? strings.text('Đang tắt (Khuyên dùng)', 'Off (Recommended)')
                          : strings.text('Tự xóa sau $rounded ngày không mở máy', 'Clear after $rounded inactive days'),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: rounded == 0
                            ? (isDark ? AppDarkColors.primaryGlow : AppColors.primary)
                            : AppColors.destructive,
                      ),
                    ),
                    Slider(
                      value: draftDays.clamp(0, 60),
                      min: 0,
                      max: 60,
                      divisions: 60,
                      onChanged: (v) => setSheetState(() => draftDays = v),
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final preset in const [(0, 'Tắt'), (7, '7 ngày'), (30, '30 ngày'), (60, '60 ngày')])
                          ChoiceChip(
                            label: Text(preset.$2),
                            selected: rounded == preset.$1,
                            onSelected: (_) => setSheetState(() => draftDays = preset.$1.toDouble()),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: () async {
                          Navigator.pop(sheetCtx);
                          await _saveSecurity(provider, autoWipeDays: rounded);
                        },
                        child: Text(strings.text('Lưu thiết lập', 'Save setting')),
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
                    ? strings.text('Chế độ tạm nghỉ', 'Pause check-ins')
                    : strings.text('Bật chế độ tạm nghỉ', 'Pause check-ins'),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (provider.isVacation) ...[
                    Text(
                      strings.text(
                        'Đang tạm dừng nhắc điểm danh đến ${_formatDateTime(provider.user?.sleepModeUntil)}.',
                        'Reminders are paused until ${_formatDateTime(provider.user?.sleepModeUntil)}.',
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
                        child: Text(strings.text('Bật lại bảo vệ', 'Resume protection')),
                      ),
                    ),
                  ] else ...[
                    Text(
                      strings.text(
                        'Tạm dừng nhắc điểm danh và không báo động cho người thân trong khoảng thời gian bạn chọn.',
                        'Pause check-in reminders and family alerts for the selected duration.',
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
        current.copyWith(
          realPin: realPin,
          duressPin: duressPin,
          stealthMode: stealthMode,
          autoWipeDays: autoWipeDays,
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
    if (remainHours == 0) {
      return strings.text('${hours}h ($days ngày)', '${hours}h (${days}d)');
    }
    return strings.text(
      '${hours}h ($days ngày ${remainHours}h)',
      '${hours}h (${days}d ${remainHours}h)',
    );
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
