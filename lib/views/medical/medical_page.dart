import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../../core/providers/app_provider.dart';
import '../../core/widgets/app_shell.dart';
import '../../services/ai_solocare_service.dart';
import '../../services/api_service.dart';
import '../emergency/solocare_ai_sheet.dart';
import '../../services/notification_service.dart';
import '../../services/solo_health_guardian_service.dart';
import '../../services/vneid_nfc_service.dart';
import '../../services/watch_sync_manager.dart';
import '../../services/widget_service.dart';
import 'drug_shield_page.dart';
import 'vneid_nfc_scan_page.dart';

class MedicalPage extends StatefulWidget {
  const MedicalPage({super.key});

  @override
  State<MedicalPage> createState() => _MedicalPageState();
}

class _MedicalPageState extends State<MedicalPage> {
  static const List<String> _bloodTypes = [
    'Chưa cập nhật',
    'A+',
    'A-',
    'B+',
    'B-',
    'AB+',
    'AB-',
    'O+',
    'O-',
  ];

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _fullNameController;
  late final TextEditingController _birthYearController;
  late final TextEditingController _citizenIdController;
  late final TextEditingController _permanentAddressController;
  late final TextEditingController _bloodTypeController;
  late final TextEditingController _allergiesController;
  late final TextEditingController _conditionsController;
  late final TextEditingController _medicationsController;
  late final TextEditingController _emergencyPhoneController;
  late final TextEditingController _insuranceProviderController;
  late final TextEditingController _insuranceNumberController;

  List<Map<String, dynamic>> _dailyMeds = [];
  bool _loadingMeds = false;

  @override
  void initState() {
    super.initState();
    final provider = context.read<AppProvider>();
    final medical = provider.medical;
    _fullNameController = TextEditingController(text: medical.fullName);
    _birthYearController = TextEditingController(text: medical.birthYear);
    _citizenIdController = TextEditingController(text: medical.citizenId);
    _permanentAddressController = TextEditingController(
      text: medical.permanentAddress,
    );
    _bloodTypeController = TextEditingController(
      text: medical.bloodType.trim().isEmpty ? 'Chưa cập nhật' : medical.bloodType,
    );
    _allergiesController = TextEditingController(text: medical.allergies);
    _conditionsController = TextEditingController(text: medical.conditions);
    _medicationsController = TextEditingController(text: medical.medications);
    _emergencyPhoneController = TextEditingController(text: medical.emergencyPhone);
    _insuranceProviderController = TextEditingController(
      text: medical.insuranceProvider,
    );
    _insuranceNumberController = TextEditingController(
      text: medical.insuranceNumber,
    );
    final userId = provider.user?.id;
    if (userId != null && userId.isNotEmpty && !WatchSyncManager.kIsTesting) {
      _loadDailyMeds(userId);
    }
  }

  String _medCacheKey(String userId) => 'safesolo_daily_meds_cache_$userId';

  Future<void> _cacheAndScheduleMeds(String userId, List<Map<String, dynamic>> list) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_medCacheKey(userId), jsonEncode(list));
    } catch (_) {}
    if (!WatchSyncManager.kIsTesting) {
      await NotificationService.instance.scheduleDailyMedicationReminders(list);
      SoloHealthGuardianService.instance.setMedicationsFromJsonList(list);
      WatchSyncManager.instance.emitMedicationSync(list);
    }
  }

  Future<void> _loadDailyMeds(String userId) async {
    setState(() => _loadingMeds = true);
    // Đọc đệm cục bộ trước để hiển thị được cả khi mất mạng
    try {
      final prefs = await SharedPreferences.getInstance();
      final cachedRaw = prefs.getString(_medCacheKey(userId));
      if (cachedRaw != null && cachedRaw.isNotEmpty) {
        final decoded = jsonDecode(cachedRaw);
        if (decoded is List) {
          final cachedList = decoded
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
          if (mounted && cachedList.isNotEmpty) {
            setState(() => _dailyMeds = cachedList);
          }
        }
      }
    } catch (_) {}

    try {
      final res = await ApiService.instance.getDailyMedications(userId);
      final list = (res['medications'] as List? ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      await _cacheAndScheduleMeds(userId, list);
      if (mounted) {
        setState(() {
          _dailyMeds = list;
          _loadingMeds = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingMeds = false);
    }
  }

  Future<void> _saveDailyMedsList(List<Map<String, dynamic>> nextList) async {
    final userId = context.read<AppProvider>().user?.id ?? '';
    setState(() => _dailyMeds = nextList);
    if (userId.isNotEmpty) {
      await _cacheAndScheduleMeds(userId, nextList);
    }
    if (userId.isEmpty || WatchSyncManager.kIsTesting) return;
    try {
      final res = await ApiService.instance.saveDailyMedications(
        userId: userId,
        medications: nextList,
      );
      final saved = (res['medications'] as List? ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      await _cacheAndScheduleMeds(userId, saved);
      if (mounted) {
        setState(() => _dailyMeds = saved);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Đã lưu & đặt chuông nhắc hằng ngày cho ${saved.length} lịch thuốc (kể cả khi đóng app).'),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Đã lưu lịch thuốc & đặt chuông cục bộ (sẽ đồng bộ máy chủ khi có mạng).'),
          ),
        );
      }
    }
  }

  Future<void> _markMedTaken(Map<String, dynamic> med) async {
    final provider = context.read<AppProvider>();
    final userId = provider.user?.id ?? '';
    final medId = med['id']?.toString() ?? '';
    if (medId.isEmpty) return;

    if (userId.isNotEmpty && !WatchSyncManager.kIsTesting) {
      try {
        final res = await ApiService.instance.markMedicationTaken(
          userId: userId,
          medId: medId,
        );
        final updated = (res['medications'] as List? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        if (mounted) {
          setState(() => _dailyMeds = updated);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                '✓ Đã xác nhận uống ${med['name']} & tự động gia hạn đồng hồ điểm danh!',
              ),
            ),
          );
        }
        await provider.refreshUser();
        return;
      } catch (_) {
        // Fallback local update
      }
    }

    setState(() {
      _dailyMeds = _dailyMeds.map((item) {
        if (item['id'] == medId) {
          return {...item, 'takenToday': true, 'lastTakenAt': DateTime.now().toIso8601String()};
        }
        return item;
      }).toList();
    });
  }

  Future<void> _showAddMedDialog() async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => const _AddMedicationDialog(),
    );

    if (result != null && mounted) {
      await _saveDailyMedsList([..._dailyMeds, result]);
    }
  }

  @override
  void dispose() {
    _fullNameController.dispose();
    _birthYearController.dispose();
    _citizenIdController.dispose();
    _permanentAddressController.dispose();
    _bloodTypeController.dispose();
    _allergiesController.dispose();
    _conditionsController.dispose();
    _medicationsController.dispose();
    _emergencyPhoneController.dispose();
    _insuranceProviderController.dispose();
    _insuranceNumberController.dispose();
    super.dispose();
  }

  AppStrings _strings() => AppStrings(context.read<AppProvider>().language);

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          strings.text('Thông tin y tế', 'Medical ID'),
          style: TextStyle(
            color: AppTheme.textPrimary(context),
            fontWeight: FontWeight.w700,
            fontSize: 18,
          ),
        ),
        actions: [
          IconButton(
            key: const Key('medical_ask_ai_btn'),
            tooltip: strings.text('Hỏi SoloCare AI về thuốc & dị ứng', 'Ask SoloCare AI'),
            icon: const Icon(Icons.auto_awesome_rounded, color: Color(0xFF8B5CF6)),
            onPressed: () => SoloCareAiSheet.show(
              context,
              initialMode: SoloCareMode.medication,
              activeTab: 'Hồ sơ y tế',
            ),
          ),
          TextButton(
            onPressed: _showQrCode,
            child: Text(strings.text('Tạo QR', 'Create QR')),
          ),
          TextButton(
            onPressed: _saveMedicalInfo,
            child: Text(strings.text('Lưu', 'Save')),
          ),
        ],
      ),
      body: AppPage(
        safeBottom: true,
        child: Form(
          key: _formKey,
          child: ListView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.only(top: 8, bottom: 120),
            children: [
              AppCard(
                color: AppColors.cardSoft,
                shadow: const [],
                border: Border.all(color: AppColors.border),
                child: Text(
                  strings.text(
                    'Thông tin này được dùng để hỗ trợ nhanh trong tình huống khẩn cấp. Mã QR sẽ được tối ưu để dễ quét hơn trên điện thoại.',
                    'This information is used for faster support in emergencies. The QR code is optimized to be easier to scan on phones.',
                  ),
                  style: AppTextStyles.bodyLarge.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              InkWell(
                borderRadius: BorderRadius.circular(AppRadius.lg),
                onTap: () => Navigator.pushNamed(context, '/lockscreen-medical'),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF0F172A), Color(0xFF1E293B)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                    border: Border.all(
                      color: const Color(0xFFEF4444).withValues(alpha: 0.4),
                      width: 1.2,
                    ),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x18EF4444),
                        blurRadius: 10,
                        offset: Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: const BoxDecoration(
                          color: Color(0xFFEF4444),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.emergency_rounded,
                          color: Colors.white,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              strings.text(
                                'Thẻ Cấp Cứu Màn Hình Khóa & Mã QR',
                                'Lockscreen Medical Card & Emergency QR',
                              ),
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              strings.text(
                                'Dành cho Bác sĩ 115 & Cứu trợ tiếp cận không cần mở máy',
                                'For 115 Paramedics & Responders without unlocking phone',
                              ),
                              style: const TextStyle(
                                fontSize: 11,
                                color: Color(0xFF94A3B8),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(
                        Icons.arrow_forward_ios_rounded,
                        color: Color(0xFF94A3B8),
                        size: 14,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(AppRadius.lg),
                      onTap: () => Navigator.pushNamed(context, '/blood-relay'),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1E293B),
                          borderRadius: BorderRadius.circular(AppRadius.lg),
                          border: Border.all(color: const Color(0xFFEF4444).withValues(alpha: 0.3)),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(7),
                              decoration: const BoxDecoration(
                                color: Color(0xFFEF4444),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(Icons.bloodtype_rounded, color: Colors.white, size: 16),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    strings.text('Máu hiếm SafeBlood', 'SafeBlood Relay'),
                                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: Colors.white),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  Text(
                                    strings.text('Tiếp ứng khẩn STAT', 'Urgent Blood Relay'),
                                    style: const TextStyle(fontSize: 10, color: Color(0xFF94A3B8)),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(AppRadius.lg),
                      onTap: () => Navigator.pushNamed(context, '/safepoints-map'),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1E293B),
                          borderRadius: BorderRadius.circular(AppRadius.lg),
                          border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.3)),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(7),
                              decoration: const BoxDecoration(
                                color: Color(0xFF10B981),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(Icons.shield_rounded, color: Colors.white, size: 16),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    strings.text('Trạm sốc tim AED', 'SafePoint OpenAED'),
                                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: Colors.white),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  Text(
                                    strings.text('Mở tủ TOTP 300s', 'TOTP Cabinet Unlock'),
                                    style: const TextStyle(fontSize: 10, color: Color(0xFF94A3B8)),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(AppRadius.lg),
                      onTap: () async {
                        final result = await Navigator.push<CccdNfcResult>(
                          context,
                          MaterialPageRoute(
                            builder: (context) => VneidNfcScanPage(
                              onSuccess: (res) {
                                setState(() {
                                  _fullNameController.text = res.displayFullName;
                                  _citizenIdController.text = res.documentNumber;
                                  if (res.birthYear.isNotEmpty) {
                                    _birthYearController.text = res.birthYear;
                                  }
                                  if (res.permanentAddress.isNotEmpty) {
                                    _permanentAddressController.text = res.permanentAddress;
                                  }
                                });
                              },
                            ),
                          ),
                        );
                        if (result != null) {
                          setState(() {
                            _fullNameController.text = result.displayFullName;
                            _citizenIdController.text = result.documentNumber;
                            if (result.birthYear.isNotEmpty) {
                              _birthYearController.text = result.birthYear;
                            }
                            if (result.permanentAddress.isNotEmpty) {
                              _permanentAddressController.text = result.permanentAddress;
                            }
                          });
                        }
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1E293B),
                          borderRadius: BorderRadius.circular(AppRadius.lg),
                          border: Border.all(color: const Color(0xFF3B82F6).withValues(alpha: 0.3)),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(7),
                              decoration: const BoxDecoration(
                                color: Color(0xFF3B82F6),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(Icons.nfc_rounded, color: Colors.white, size: 16),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    strings.text('Quét CCCD NFC VNeID', 'VNeID NFC AutoFill'),
                                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: Colors.white),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  Text(
                                    strings.text('Điền hồ sơ tự động', 'Instant Auto-Fill'),
                                    style: const TextStyle(fontSize: 10, color: Color(0xFF94A3B8)),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(AppRadius.lg),
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (context) => const DrugShieldPage()),
                        );
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1E293B),
                          borderRadius: BorderRadius.circular(AppRadius.lg),
                          border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.3)),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(7),
                              decoration: const BoxDecoration(
                                color: Color(0xFFF59E0B),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(Icons.medication_liquid_rounded, color: Colors.white, size: 16),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    strings.text('Khóa thuốc Drug Shield', 'Drug Contraindication'),
                                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: Colors.white),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  Text(
                                    strings.text('Chống sốc phản vệ', 'Allergy Interlock'),
                                    style: const TextStyle(fontSize: 10, color: Color(0xFF94A3B8)),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              _buildDailyMedicationsCard(context, strings),
              const SizedBox(height: 18),
              _SectionTitle(strings.text('Thông tin cá nhân', 'Personal information')),
              const SizedBox(height: 10),
              AppCard(
                child: Column(
                  children: [
                    TextFormField(
                      controller: _fullNameController,
                      textCapitalization: TextCapitalization.words,
                      style: TextStyle(
                        color: AppTheme.textPrimary(context),
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                      decoration: InputDecoration(
                        labelText: strings.text('Họ và tên', 'Full name'),
                        prefixIcon: const Icon(Icons.person_outline_rounded),
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _birthYearController,
                      keyboardType: TextInputType.number,
                      style: TextStyle(
                        color: AppTheme.textPrimary(context),
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                      decoration: InputDecoration(
                        labelText: strings.text('Năm sinh', 'Birth year'),
                        prefixIcon: const Icon(Icons.cake_outlined),
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _citizenIdController,
                      keyboardType: TextInputType.number,
                      style: TextStyle(
                        color: AppTheme.textPrimary(context),
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                      decoration: InputDecoration(
                        labelText: strings.text('CCCD', 'Citizen ID'),
                        prefixIcon: const Icon(Icons.badge_outlined),
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _permanentAddressController,
                      maxLines: 2,
                      style: TextStyle(
                        color: AppTheme.textPrimary(context),
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                      decoration: InputDecoration(
                        labelText: strings.text('Địa chỉ thường trú', 'Permanent address'),
                        prefixIcon: const Icon(Icons.home_work_outlined),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              _SectionTitle(strings.text('Thông tin y tế', 'Medical information')),
              const SizedBox(height: 10),
              AppCard(
                child: Column(
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: _normalizedBloodType,
                      dropdownColor: Theme.of(context).cardColor,
                      style: TextStyle(
                        color: AppTheme.textPrimary(context),
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                      decoration: InputDecoration(
                        labelText: strings.text('Nhóm máu', 'Blood type'),
                        prefixIcon: const Icon(Icons.bloodtype_outlined),
                      ),
                      items: _bloodTypes
                          .map(
                            (type) => DropdownMenuItem<String>(
                              value: type,
                              child: Text(
                                type,
                                style: TextStyle(
                                  color: AppTheme.textPrimary(context),
                                  fontSize: 15,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (value) =>
                          _bloodTypeController.text = value ?? 'Chưa cập nhật',
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _allergiesController,
                      maxLines: 2,
                      style: TextStyle(
                        color: AppTheme.textPrimary(context),
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                      decoration: InputDecoration(
                        labelText: strings.text('Dị ứng', 'Allergies'),
                        prefixIcon: const Icon(Icons.warning_amber_rounded),
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _conditionsController,
                      maxLines: 2,
                      style: TextStyle(
                        color: AppTheme.textPrimary(context),
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                      decoration: InputDecoration(
                        labelText: strings.text('Bệnh nền', 'Conditions'),
                        prefixIcon: const Icon(Icons.favorite_border_rounded),
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _medicationsController,
                      maxLines: 2,
                      style: TextStyle(
                        color: AppTheme.textPrimary(context),
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                      decoration: InputDecoration(
                        labelText: strings.text('Thuốc đang dùng', 'Current medications'),
                        prefixIcon: const Icon(Icons.medication_outlined),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              _SectionTitle(strings.text('Liên hệ khẩn cấp', 'Emergency contact')),
              const SizedBox(height: 10),
              AppCard(
                child: TextFormField(
                  controller: _emergencyPhoneController,
                  keyboardType: TextInputType.phone,
                  style: TextStyle(
                    color: AppTheme.textPrimary(context),
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                  ),
                  decoration: InputDecoration(
                    labelText: strings.text(
                      'Số điện thoại khẩn cấp',
                      'Emergency phone number',
                    ),
                    prefixIcon: const Icon(Icons.phone_in_talk_outlined),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              _SectionTitle(strings.text('Thông tin bảo hiểm', 'Insurance information')),
              const SizedBox(height: 10),
              AppCard(
                child: Column(
                  children: [
                    TextFormField(
                      controller: _insuranceProviderController,
                      style: TextStyle(
                        color: AppTheme.textPrimary(context),
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                      decoration: InputDecoration(
                        labelText: strings.text('Nhà bảo hiểm', 'Insurance provider'),
                        prefixIcon: const Icon(Icons.shield_outlined),
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _insuranceNumberController,
                      style: TextStyle(
                        color: AppTheme.textPrimary(context),
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                      decoration: InputDecoration(
                        labelText: strings.text('Số hợp đồng', 'Policy number'),
                        prefixIcon: const Icon(Icons.confirmation_number_outlined),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String get _normalizedBloodType {
    final value = _bloodTypeController.text.trim();
    if (value.isEmpty || !_bloodTypes.contains(value)) {
      return 'Chưa cập nhật';
    }
    return value;
  }

  String _fallback(String value, String fallback) {
    final trimmed = value.trim();
    return trimmed.isEmpty ? fallback : trimmed;
  }

  String _qrPayload() {
    final strings = _strings();
    final notUpdated = strings.text('Chưa cập nhật', 'Not updated');
    final none = strings.text('Không', 'None');
    final blood = _normalizedBloodType == 'Chưa cập nhật'
        ? notUpdated
        : _normalizedBloodType;

    if (strings.isVietnamese) {
      return [
        'THẺ THÔNG TIN Y TẾ SOS',
        'Họ và tên: ${_fallback(_fullNameController.text.toUpperCase(), notUpdated)}',
        'Năm sinh: ${_fallback(_birthYearController.text, notUpdated)}',
        'CCCD: ${_fallback(_citizenIdController.text, notUpdated)}',
        'Địa chỉ thường trú: ${_fallback(_permanentAddressController.text, notUpdated)}',
        'Nhóm máu: $blood',
        'Dị ứng: ${_fallback(_allergiesController.text, none)}',
        'Bệnh nền: ${_fallback(_conditionsController.text, none)}',
        'Thuốc đang dùng: ${_fallback(_medicationsController.text, none)}',
        'Số điện thoại khẩn cấp: ${_fallback(_emergencyPhoneController.text, notUpdated)}',
        'Nhà bảo hiểm: ${_fallback(_insuranceProviderController.text, none)}',
        'Số hợp đồng: ${_fallback(_insuranceNumberController.text, none)}',
        'Thông tin này hỗ trợ cho tình huống khẩn cấp.',
      ].join('\n');
    }

    return [
      'SOS MEDICAL INFO CARD',
      'Full name: ${_fallback(_fullNameController.text.toUpperCase(), notUpdated)}',
      'Birth year: ${_fallback(_birthYearController.text, notUpdated)}',
      'Citizen ID: ${_fallback(_citizenIdController.text, notUpdated)}',
      'Permanent address: ${_fallback(_permanentAddressController.text, notUpdated)}',
      'Blood type: $blood',
      'Allergies: ${_fallback(_allergiesController.text, none)}',
      'Conditions: ${_fallback(_conditionsController.text, none)}',
      'Current medications: ${_fallback(_medicationsController.text, none)}',
      'Emergency phone number: ${_fallback(_emergencyPhoneController.text, notUpdated)}',
      'Insurance provider: ${_fallback(_insuranceProviderController.text, none)}',
      'Policy number: ${_fallback(_insuranceNumberController.text, none)}',
      'This information supports emergency assistance.',
    ].join('\n');
  }

  Future<void> _saveMedicalInfo() async {
    final medical = MedicalId(
      fullName: _fullNameController.text.trim(),
      birthYear: _birthYearController.text.trim(),
      citizenId: _citizenIdController.text.trim(),
      permanentAddress: _permanentAddressController.text.trim(),
      bloodType: _normalizedBloodType == 'Chưa cập nhật' ? '' : _normalizedBloodType,
      allergies: _allergiesController.text.trim(),
      conditions: _conditionsController.text.trim(),
      medications: _medicationsController.text.trim(),
      emergencyPhone: _emergencyPhoneController.text.trim(),
      insuranceProvider: _insuranceProviderController.text.trim(),
      insuranceNumber: _insuranceNumberController.text.trim(),
    );

    final provider = context.read<AppProvider>();
    bool syncedCloud = true;
    try {
      await provider.setMedical(medical);
    } catch (_) {
      syncedCloud = false;
    }

    final primaryContact = provider.user?.emergencyContacts.isNotEmpty == true
        ? provider.user!.emergencyContacts.first
        : null;
    await WidgetService.updateMedicalWidget(
      userName: medical.fullName.isNotEmpty ? medical.fullName : (provider.user?.name ?? 'SafeSolo'),
      bloodType: medical.bloodType,
      allergies: medical.allergies,
      conditions: medical.conditions,
      guardianName: primaryContact?.name ?? '',
      guardianPhone: medical.emergencyPhone.isNotEmpty
          ? medical.emergencyPhone
          : (primaryContact?.phone ?? ''),
    );

    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          syncedCloud
              ? _strings().text('Đã lưu thông tin y tế & đồng bộ Widget màn hình khóa.', 'Medical info saved & synced to widget.')
              : _strings().text('Đã lưu cục bộ (mất kết nối máy chủ).', 'Saved locally (offline).'),
        ),
      ),
    );
    Navigator.pop(context);
  }

  Widget _buildDailyMedicationsCard(BuildContext context, AppStrings strings) {
    return AppCard(
      key: const Key('medical_daily_meds_card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.medication_rounded, color: Color(0xFFF59E0B), size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      strings.text('Lịch Uống Thuốc Hằng Ngày', 'Daily Medication Tracker'),
                      style: AppTextStyles.title.copyWith(fontSize: 16),
                    ),
                    Text(
                      strings.text(
                        'Bấm "Đã uống" tự động ghi nhận điểm danh an toàn',
                        'Tapping "Taken" automatically extends your safety check-in',
                      ),
                      style: AppTextStyles.caption,
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                key: const Key('medical_add_med_btn'),
                onPressed: _showAddMedDialog,
                icon: const Icon(Icons.add_circle_outline_rounded, size: 18),
                label: const Text('Thêm'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_loadingMeds)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(12),
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else if (_dailyMeds.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.cardSoft,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.border),
              ),
              child: Text(
                strings.text(
                  'Chưa có thuốc nào trong lịch hằng ngày. Nhấn "+ Thêm" để cài đặt nhắc uống thuốc thật.',
                  'No daily medications scheduled yet. Tap "+ Add" to configure real reminders.',
                ),
                style: AppTextStyles.caption,
              ),
            )
          else
            for (final med in _dailyMeds) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: med['takenToday'] == true
                      ? const Color(0xFFECFDF5)
                      : AppColors.cardSoft,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: med['takenToday'] == true
                        ? const Color(0xFF10B981).withValues(alpha: 0.4)
                        : AppColors.border,
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            med['name']?.toString() ?? 'Thuốc',
                            style: AppTextStyles.bodyStrong,
                          ),
                          Text(
                            '${med['dosage']?.toString().isNotEmpty == true ? '${med['dosage']} · ' : ''}Giờ: ${med['timeHHmm']?.toString() ?? ((med['times'] is List && (med['times'] as List).isNotEmpty) ? (med['times'] as List).join(', ') : '08:00')}',
                            style: AppTextStyles.caption,
                          ),
                        ],
                      ),
                    ),
                    if (med['takenToday'] == true)
                      const Chip(
                        label: Text(
                          '✓ Đã uống',
                          style: TextStyle(fontSize: 11.5, color: Color(0xFF059669), fontWeight: FontWeight.w700),
                        ),
                        backgroundColor: Color(0xFFD1FAE5),
                        visualDensity: VisualDensity.compact,
                      )
                    else
                      ElevatedButton(
                        onPressed: () => _markMedTaken(med),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF10B981),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: const Text('✓ Đã uống', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                      ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline_rounded, size: 18, color: AppColors.textMuted),
                      tooltip: 'Xóa thuốc',
                      onPressed: () {
                        final id = med['id']?.toString();
                        _saveDailyMedsList(_dailyMeds.where((m) => m['id'] != id).toList());
                      },
                    ),
                  ],
                ),
              ),
            ],
        ],
      ),
    );
  }

  Future<void> _showQrCode() async {
    final strings = _strings();
    final payload = _qrPayload();

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(strings.text('Mã QR cấp cứu', 'Emergency QR')),
        content: SizedBox(
          width: 280,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                  border: Border.all(color: AppColors.border),
                ),
                child: QrImageView(
                  data: payload,
                  size: 220,
                  backgroundColor: Colors.white,
                  version: QrVersions.auto,
                  gapless: false,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                strings.text(
                  'Mã QR này đã được rút gọn để điện thoại quét dễ hơn nhưng vẫn hiển thị đủ thông tin cứu hộ.',
                  'This QR has been shortened to scan more easily while still showing key emergency details.',
                ),
                textAlign: TextAlign.center,
                style: AppTextStyles.body,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(strings.text('Đóng', 'Close')),
          ),
        ],
      ),
    );
  }
}

class _AddMedicationDialog extends StatefulWidget {
  const _AddMedicationDialog();

  @override
  State<_AddMedicationDialog> createState() => _AddMedicationDialogState();
}

class _AddMedicationDialogState extends State<_AddMedicationDialog> {
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _dosageCtrl = TextEditingController();
  final TextEditingController _timeCtrl = TextEditingController(text: '08:00');

  @override
  void dispose() {
    _nameCtrl.dispose();
    _dosageCtrl.dispose();
    _timeCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Thêm thuốc uống hằng ngày'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const Key('add_med_name_field'),
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Tên thuốc *',
                hintText: 'VD: Amlodipine, Metformin...',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('add_med_dosage_field'),
              controller: _dosageCtrl,
              decoration: const InputDecoration(
                labelText: 'Liều lượng',
                hintText: 'VD: 5mg · 1 viên sau ăn sáng',
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('add_med_time_field'),
                    controller: _timeCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Giờ nhắc (HH:mm)',
                      hintText: '08:00',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: 'Chọn giờ nhắc',
                  icon: const Icon(Icons.access_time_rounded),
                  onPressed: () async {
                    final parts = _timeCtrl.text.trim().split(':');
                    final initHour = parts.length == 2 ? (int.tryParse(parts[0]) ?? 8) : 8;
                    final initMin = parts.length == 2 ? (int.tryParse(parts[1]) ?? 0) : 0;
                    final picked = await showTimePicker(
                      context: context,
                      initialTime: TimeOfDay(
                        hour: initHour.clamp(0, 23),
                        minute: initMin.clamp(0, 59),
                      ),
                    );
                    if (picked != null && mounted) {
                      setState(() {
                        _timeCtrl.text =
                            '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
                      });
                    }
                  },
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Hủy'),
        ),
        ElevatedButton(
          key: const Key('add_med_save_btn'),
          onPressed: () {
            final name = _nameCtrl.text.trim();
            if (name.isEmpty) return;
            Navigator.pop(context, {
              'id': 'med-${DateTime.now().millisecondsSinceEpoch}',
              'name': name,
              'dosage': _dosageCtrl.text.trim(),
              'timeHHmm': _timeCtrl.text.trim().isEmpty ? '08:00' : _timeCtrl.text.trim(),
              'notes': '',
              'takenToday': false,
            });
          },
          child: const Text('Lưu thuốc'),
        ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: AppTextStyles.title.copyWith(
        fontSize: 19,
        color: AppTheme.textPrimary(context),
      ),
    );
  }
}
