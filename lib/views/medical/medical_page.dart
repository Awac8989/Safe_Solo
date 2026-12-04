import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../../core/providers/app_provider.dart';
import '../../core/widgets/app_shell.dart';
import '../../models/medical_profile_model.dart';
import '../../services/ai_solocare_service.dart';
import '../../services/api_service.dart';
import '../../services/blood_type_guide.dart';
import '../../services/drug_shield_service.dart';
import '../../services/notification_service.dart';
import '../../services/solo_health_guardian_service.dart';
import '../../services/vneid_nfc_service.dart';
import '../../services/watch_sync_manager.dart';
import '../../services/widget_service.dart';
import '../emergency/solocare_ai_sheet.dart';
import 'drug_shield_page.dart';
import 'vneid_nfc_scan_page.dart';
import 'widgets/blood_type_selector_card.dart';
import 'widgets/emergency_medical_summary_card.dart';

class MedicalPage extends StatefulWidget {
  const MedicalPage({super.key});

  @override
  State<MedicalPage> createState() => _MedicalPageState();
}

class _MedicalPageState extends State<MedicalPage> {
  static const List<({String name, String category})> _commonAllergens = [
    (name: 'Penicillin / Amoxicillin', category: 'DRUG'),
    (name: 'Aspirin / Ibuprofen', category: 'DRUG'),
    (name: 'Kháng sinh Sulfa', category: 'DRUG'),
    (name: 'Thuốc cản quang', category: 'DRUG'),
    (name: 'Thuốc tê / Thuốc mê', category: 'DRUG'),
    (name: 'Hải sản (Tôm, cua)', category: 'FOOD'),
    (name: 'Đậu phộng / Hạt', category: 'FOOD'),
    (name: 'Sữa / Trứng', category: 'FOOD'),
    (name: 'Ong đốt / Côn trùng', category: 'OTHER'),
  ];

  static const List<String> _commonConditions = [
    'Tăng huyết áp',
    'Tiểu đường',
    'Bệnh tim mạch',
    'Hen suyễn',
    'Viêm loét dạ dày',
    'Rối loạn đông máu',
    'Động kinh',
    'Bệnh thận mạn',
    'Tiền sử đột quỵ',
  ];

  static const List<String> _commonImplants = [
    'Máy tạo nhịp tim',
    'Stent mạch vành',
    'Van tim nhân tạo',
    'Khớp nhân tạo',
  ];

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _fullNameController;
  late final TextEditingController _birthYearController;
  late final TextEditingController _citizenIdController;
  late final TextEditingController _permanentAddressController;
  late final TextEditingController _heightController;
  late final TextEditingController _weightController;
  late final TextEditingController _allergiesNoteController;
  late final TextEditingController _conditionsNoteController;
  late final TextEditingController _emergencyPhoneController;
  late final TextEditingController _preferredHospitalController;
  late final TextEditingController _doctorNameController;
  late final TextEditingController _doctorPhoneController;
  late final TextEditingController _insuranceProviderController;
  late final TextEditingController _insuranceNumberController;

  late String _bloodType;
  late bool _bloodTypeVerified;
  late String _gender;
  late bool _isPregnantOrNursing;
  late bool _organDonor;
  late bool _carriesEpiPen;
  late List<String> _selectedImplants;
  late List<AllergyEntry> _structuredAllergies;
  late List<String> _selectedConditions;

  List<Map<String, dynamic>> _dailyMeds = [];
  bool _loadingMeds = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final provider = context.read<AppProvider>();
    final medical = provider.medical;

    _fullNameController = TextEditingController(text: medical.fullName);
    _birthYearController = TextEditingController(text: medical.birthYear);
    _citizenIdController = TextEditingController(text: medical.citizenId);
    _permanentAddressController = TextEditingController(text: medical.permanentAddress);
    _heightController = TextEditingController(
      text: medical.heightCm != null ? medical.heightCm!.round().toString() : '',
    );
    _weightController = TextEditingController(
      text: medical.weightKg != null ? medical.weightKg!.round().toString() : '',
    );
    _emergencyPhoneController = TextEditingController(text: medical.emergencyPhone);
    _preferredHospitalController = TextEditingController(text: medical.preferredHospital);
    _doctorNameController = TextEditingController(text: medical.doctorName);
    _doctorPhoneController = TextEditingController(text: medical.doctorPhone);
    _insuranceProviderController = TextEditingController(text: medical.insuranceProvider);
    _insuranceNumberController = TextEditingController(text: medical.insuranceNumber);

    _bloodType = BloodTypeGuide.normalize(medical.bloodType);
    _bloodTypeVerified = medical.bloodTypeVerified;
    _gender = medical.gender;
    _isPregnantOrNursing = medical.isPregnantOrNursing;
    _organDonor = medical.organDonor;
    _carriesEpiPen = medical.carriesEpiPen;
    _selectedImplants = List<String>.from(medical.implants);
    _structuredAllergies = List<AllergyEntry>.from(medical.structuredAllergies);
    _selectedConditions = List<String>.from(medical.structuredConditions);

    // Khởi tạo ô ghi chú thêm (giữ lại dữ liệu văn bản cũ nếu chưa tách chip)
    final residualAllergies = _extractResidualText(
      medical.allergies,
      _structuredAllergies.map((a) => a.name).toList(),
    );
    final residualConditions = _extractResidualText(
      medical.conditions,
      _selectedConditions,
    );
    _allergiesNoteController = TextEditingController(text: residualAllergies);
    _conditionsNoteController = TextEditingController(text: residualConditions);

    // Khởi tạo Tủ thuốc hợp nhất từ hồ sơ đã lưu
    if (medical.structuredMedications.isNotEmpty) {
      _dailyMeds = medical.structuredMedications.map((m) => m.toJson()).toList();
    } else if (medical.medications.trim().isNotEmpty) {
      final parts = medical.medications
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      _dailyMeds = [
        for (int i = 0; i < parts.length; i++)
          StructuredMedication.fromJson({
            'id': 'legacy-med-$i',
            'name': parts[i],
            'dosage': '',
            'timeHHmm': '08:00',
          }).toJson(),
      ];
    }

    // Lắng nghe thay đổi input để cập nhật Thẻ Tóm tắt Cấp cứu sống
    for (final c in [
      _fullNameController,
      _birthYearController,
      _heightController,
      _weightController,
      _emergencyPhoneController,
      _allergiesNoteController,
      _conditionsNoteController,
    ]) {
      c.addListener(_onLiveFieldChanged);
    }

    final userId = provider.user?.id;
    if (userId != null && userId.isNotEmpty && !WatchSyncManager.kIsTesting) {
      _loadDailyMeds(userId);
    }
  }

  void _onLiveFieldChanged() {
    if (mounted) setState(() {});
  }

  String _extractResidualText(String raw, List<String> structuredNames) {
    if (raw.trim().isEmpty) return '';
    if (structuredNames.isEmpty) return raw.trim();
    final lowerSet = structuredNames.map((e) => e.toLowerCase()).toSet();
    final leftovers = raw
        .split(',')
        .map((e) => e.trim())
        .where((e) {
          if (e.isEmpty) return false;
          final clean = e.replaceAll('(Nặng)', '').replaceAll('(Trung bình)', '').trim().toLowerCase();
          return !lowerSet.contains(clean);
        })
        .toList();
    return leftovers.join(', ');
  }

  String _composeAllergiesFlat() {
    final parts = <String>[
      for (final a in _structuredAllergies)
        a.isSevere ? '${a.name} (Nặng)' : a.name,
      if (_allergiesNoteController.text.trim().isNotEmpty)
        _allergiesNoteController.text.trim(),
    ];
    return parts.join(', ');
  }

  String _composeConditionsFlat() {
    final parts = <String>[
      ..._selectedConditions,
      if (_conditionsNoteController.text.trim().isNotEmpty)
        _conditionsNoteController.text.trim(),
    ];
    return parts.join(', ');
  }

  String _composeMedicationsFlat() {
    return _dailyMeds
        .map((m) {
          final name = (m['name'] ?? '').toString().trim();
          final dosage = (m['dosage'] ?? '').toString().trim();
          return [name, dosage].where((e) => e.isNotEmpty).join(' ');
        })
        .where((e) => e.isNotEmpty)
        .join(', ');
  }

  MedicalId _buildDraftMedical() {
    final structuredMeds = _dailyMeds
        .map((m) => StructuredMedication.fromJson(Map<String, dynamic>.from(m)))
        .where((m) => m.name.isNotEmpty)
        .toList();
    return MedicalId(
      fullName: _fullNameController.text.trim(),
      birthYear: _birthYearController.text.trim(),
      citizenId: _citizenIdController.text.trim(),
      permanentAddress: _permanentAddressController.text.trim(),
      bloodType: _bloodType == BloodTypeGuide.unknownCode ? '' : _bloodType,
      bloodTypeVerified: _bloodTypeVerified && _bloodType != BloodTypeGuide.unknownCode,
      gender: _gender,
      heightCm: double.tryParse(_heightController.text.trim()),
      weightKg: double.tryParse(_weightController.text.trim()),
      isPregnantOrNursing: _isPregnantOrNursing,
      organDonor: _organDonor,
      carriesEpiPen: _carriesEpiPen,
      implants: List<String>.from(_selectedImplants),
      allergies: _composeAllergiesFlat(),
      conditions: _composeConditionsFlat(),
      medications: _composeMedicationsFlat(),
      structuredAllergies: List<AllergyEntry>.from(_structuredAllergies),
      structuredConditions: List<String>.from(_selectedConditions),
      structuredMedications: structuredMeds,
      emergencyPhone: _emergencyPhoneController.text.trim(),
      insuranceProvider: _insuranceProviderController.text.trim(),
      insuranceNumber: _insuranceNumberController.text.trim(),
      doctorName: _doctorNameController.text.trim(),
      doctorPhone: _doctorPhoneController.text.trim(),
      preferredHospital: _preferredHospitalController.text.trim(),
    );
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
          if (list.isNotEmpty) _dailyMeds = list;
          _loadingMeds = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingMeds = false);
    }
  }

  void _syncMedsIntoProviderMemory(List<Map<String, dynamic>> nextList) {
    final provider = context.read<AppProvider>();
    final structured = nextList
        .map((m) => StructuredMedication.fromJson(Map<String, dynamic>.from(m)))
        .where((m) => m.name.isNotEmpty)
        .toList();
    provider.medical.structuredMedications = structured;
    provider.medical.medications = structured
        .map((m) => [m.name, m.dosage].where((e) => e.isNotEmpty).join(' '))
        .join(', ');
  }

  Future<void> _saveDailyMedsList(List<Map<String, dynamic>> nextList) async {
    final userId = context.read<AppProvider>().user?.id ?? '';
    setState(() => _dailyMeds = nextList);
    _syncMedsIntoProviderMemory(nextList);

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
        _syncMedsIntoProviderMemory(saved);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Đã cập nhật tủ thuốc & hẹn chuông nhắc hằng ngày cho ${saved.length} loại thuốc.',
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Đã lưu tủ thuốc trên máy (sẽ tự đồng bộ khi có mạng).'),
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
          _syncMedsIntoProviderMemory(updated);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                '✓ Đã ghi nhận uống ${med['name']} & tự gia hạn an toàn cho bạn!',
              ),
            ),
          );
        }
        await provider.refreshUser();
        return;
      } catch (_) {}
    }

    setState(() {
      _dailyMeds = _dailyMeds.map((item) {
        if (item['id'] == medId) {
          return {
            ...item,
            'takenToday': true,
            'lastTakenAt': DateTime.now().toIso8601String(),
          };
        }
        return item;
      }).toList();
    });
    _syncMedsIntoProviderMemory(_dailyMeds);
  }

  Future<void> _showAddMedDialog() async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _AddMedicationDialog(
        currentAllergies: _composeAllergiesFlat(),
        currentConditions: _composeConditionsFlat(),
        currentMedications: _composeMedicationsFlat(),
        isPregnantOrNursing: _isPregnantOrNursing,
      ),
    );

    if (result != null && mounted) {
      await _saveDailyMedsList([..._dailyMeds, result]);
    }
  }

  Future<void> _scanCccd() async {
    final result = await Navigator.push<CccdNfcResult>(
      context,
      MaterialPageRoute(
        builder: (context) => VneidNfcScanPage(
          onSuccess: (res) {
            if (!mounted) return;
            setState(() {
              _fullNameController.text = res.displayFullName;
              _citizenIdController.text = res.documentNumber;
              if (res.birthYear.isNotEmpty) _birthYearController.text = res.birthYear;
              if (res.permanentAddress.isNotEmpty) {
                _permanentAddressController.text = res.permanentAddress;
              }
            });
          },
        ),
      ),
    );
    if (result != null && mounted) {
      setState(() {
        _fullNameController.text = result.displayFullName;
        _citizenIdController.text = result.documentNumber;
        if (result.birthYear.isNotEmpty) _birthYearController.text = result.birthYear;
        if (result.permanentAddress.isNotEmpty) {
          _permanentAddressController.text = result.permanentAddress;
        }
      });
    }
  }

  void _toggleAllergen(String name, String category) {
    final idx = _structuredAllergies.indexWhere(
      (a) => a.name.toLowerCase() == name.toLowerCase(),
    );
    setState(() {
      if (idx >= 0) {
        _structuredAllergies.removeAt(idx);
      } else {
        _structuredAllergies.add(
          AllergyEntry(name: name, category: category, severity: 'MODERATE'),
        );
      }
    });
  }

  void _setAllergySeverity(int index, String severity) {
    final current = _structuredAllergies[index];
    setState(() {
      _structuredAllergies[index] = AllergyEntry(
        name: current.name,
        category: current.category,
        severity: severity,
        reaction: current.reaction,
      );
    });
  }

  void _toggleCondition(String name) {
    setState(() {
      if (_selectedConditions.contains(name)) {
        _selectedConditions.remove(name);
      } else {
        _selectedConditions.add(name);
      }
    });
  }

  void _toggleImplant(String name) {
    setState(() {
      if (_selectedImplants.contains(name)) {
        _selectedImplants.remove(name);
      } else {
        _selectedImplants.add(name);
      }
    });
  }

  String _qrPayload() {
    final draft = _buildDraftMedical();
    final blood = BloodTypeGuide.displayCode(draft.bloodType);
    return [
      'THẺ Y TẾ CẤP CỨU 115',
      'Họ và tên: ${draft.fullName.isNotEmpty ? draft.fullName.toUpperCase() : "Chưa cập nhật"}',
      if (draft.genderLabel.isNotEmpty) 'Giới tính: ${draft.genderLabel}',
      'Năm sinh: ${draft.birthYear.isNotEmpty ? draft.birthYear : "Chưa cập nhật"}',
      if (draft.heightCm != null && draft.weightKg != null)
        'Thể trạng: ${draft.heightCm!.round()}cm · ${draft.weightKg!.round()}kg',
      'Nhóm máu: $blood${draft.bloodTypeVerified ? " (Đã xét nghiệm)" : ""}',
      'Dị ứng: ${draft.allergies.isNotEmpty ? draft.allergies : "Không"}',
      if (draft.carriesEpiPen) 'Lưu ý: Có mang bút tiêm cấp cứu chống sốc',
      if (draft.implants.isNotEmpty) 'Thiết bị cấy ghép: ${draft.implants.join(", ")}',
      if (draft.isPregnantOrNursing) 'Đặc biệt: Đang mang thai / cho con bú',
      'Bệnh nền: ${draft.conditions.isNotEmpty ? draft.conditions : "Không"}',
      'Thuốc đang dùng: ${draft.medications.isNotEmpty ? draft.medications : "Không"}',
      'SĐT người thân khẩn cấp: ${draft.emergencyPhone.isNotEmpty ? draft.emergencyPhone : "Chưa cập nhật"}',
      if (draft.preferredHospital.isNotEmpty) 'Bệnh viện quen thuộc: ${draft.preferredHospital}',
      if (draft.doctorName.isNotEmpty)
        'Bác sĩ theo dõi: ${draft.doctorName} ${draft.doctorPhone}'.trim(),
      if (draft.insuranceProvider.isNotEmpty || draft.insuranceNumber.isNotEmpty)
        'Bảo hiểm y tế: ${draft.insuranceProvider} ${draft.insuranceNumber}'.trim(),
    ].join('\n');
  }

  Future<void> _showQrCode() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Mã QR Hồ sơ Y tế'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: QrImageView(
                data: _qrPayload(),
                size: 210,
                backgroundColor: Colors.white,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Bác sĩ hoặc người hỗ trợ có thể quét mã này để xem ngay nhóm máu, dị ứng và thuốc bạn đang dùng.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: isDark ? AppDarkColors.textSecondary : AppColors.textSecondary,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Đóng'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              Navigator.pushNamed(context, '/lockscreen-medical');
            },
            child: const Text('Xem thẻ màn hình khóa'),
          ),
        ],
      ),
    );
  }

  Future<void> _saveMedicalInfo() async {
    if (_saving) return;
    setState(() => _saving = true);
    final medical = _buildDraftMedical();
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

    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          syncedCloud
              ? 'Đã lưu Hồ sơ Y tế & đồng bộ lên Thẻ màn hình khóa.'
              : 'Đã lưu Hồ sơ Y tế trên máy (sẽ tự đồng bộ khi có mạng).',
        ),
      ),
    );
    Navigator.pop(context);
  }

  @override
  void dispose() {
    _fullNameController.dispose();
    _birthYearController.dispose();
    _citizenIdController.dispose();
    _permanentAddressController.dispose();
    _heightController.dispose();
    _weightController.dispose();
    _allergiesNoteController.dispose();
    _conditionsNoteController.dispose();
    _emergencyPhoneController.dispose();
    _preferredHospitalController.dispose();
    _doctorNameController.dispose();
    _doctorPhoneController.dispose();
    _insuranceProviderController.dispose();
    _insuranceNumberController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final provider = context.watch<AppProvider>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final draft = _buildDraftMedical();
    final primaryText = isDark ? AppDarkColors.textPrimary : AppColors.textPrimary;
    final secondaryText = isDark ? AppDarkColors.textSecondary : AppColors.textSecondary;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          strings.text('Hồ sơ y tế', 'Medical ID'),
          style: TextStyle(
            color: primaryText,
            fontWeight: FontWeight.w800,
            fontSize: 18,
          ),
        ),
        actions: [
          IconButton(
            key: const Key('medical_ask_ai_btn'),
            tooltip: 'Hỏi trợ lý sức khỏe về thuốc & dị ứng',
            icon: const Icon(Icons.auto_awesome_rounded, color: Color(0xFF8B5CF6)),
            onPressed: () => SoloCareAiSheet.show(
              context,
              initialMode: SoloCareMode.medication,
              activeTab: 'Hồ sơ y tế',
            ),
          ),
          IconButton(
            tooltip: 'Xem mã QR',
            icon: const Icon(Icons.qr_code_rounded),
            onPressed: _showQrCode,
          ),
          TextButton(
            onPressed: _saving ? null : _saveMedicalInfo,
            child: const Text('Lưu', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ],
      ),
      body: AppPage(
        safeBottom: true,
        child: Form(
          key: _formKey,
          child: ListView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.only(top: 8, bottom: 110),
            children: [
              // 1. THẺ TÓM TẮT CẤP CỨU SỐNG
              EmergencyMedicalSummaryCard(
                medical: draft,
                fallbackName: provider.user?.name ?? '',
                medicationCount: _dailyMeds.length,
                onOpenLockscreenCard: () => Navigator.pushNamed(context, '/lockscreen-medical'),
                onOpenDrugSafety: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const DrugShieldPage()),
                ),
              ),
              const SizedBox(height: 12),

              // 2. BỘ TIỆN ÍCH Y TẾ NHANH (KHÔNG DÙNG TỪ CHUYÊN MÔN)
              Row(
                children: [
                  Expanded(
                    child: _QuickMedicalTile(
                      icon: Icons.contact_mail_rounded,
                      accentColor: const Color(0xFF0284C7),
                      title: 'Quét thẻ Căn cước',
                      subtitle: 'Tự điền họ tên',
                      onTap: _scanCccd,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _QuickMedicalTile(
                      icon: Icons.flash_on_rounded,
                      accentColor: const Color(0xFF10B981),
                      title: 'Máy sốc tim gần đây',
                      subtitle: 'Bản đồ cấp cứu',
                      onTap: () => Navigator.pushNamed(context, '/safepoints-map'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _QuickMedicalTile(
                      icon: Icons.bloodtype_rounded,
                      accentColor: const Color(0xFFEF4444),
                      title: 'Nhóm máu hiếm',
                      subtitle: 'Kết nối hiến máu',
                      onTap: () => Navigator.pushNamed(context, '/blood-relay'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _QuickMedicalTile(
                      icon: Icons.verified_user_rounded,
                      accentColor: const Color(0xFFF59E0B),
                      title: 'An toàn thuốc',
                      subtitle: 'Tránh kỵ thuốc',
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const DrugShieldPage()),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // 3. NHÓM MÁU & BẢNG TƯƠNG THÍCH TRUYỀN MÁU CHUYÊN NGHIỆP
              BloodTypeSelectorCard(
                selectedBloodType: _bloodType,
                isVerified: _bloodTypeVerified,
                onSelectBloodType: (code) => setState(() {
                  _bloodType = code;
                  if (code == BloodTypeGuide.unknownCode) {
                    _bloodTypeVerified = false;
                  }
                }),
                onToggleVerified: (val) => setState(() => _bloodTypeVerified = val),
                onOpenRareBloodNetwork: () => Navigator.pushNamed(context, '/blood-relay'),
              ),
              const SizedBox(height: 16),

              // 4. TỦ THUỐC ĐANG DÙNG & LỊCH UỐNG THUỐC HẰNG NGÀY (HỢP NHẤT 1 NGUỒN DUY NHẤT)
              _buildDailyMedicationsCard(context, strings, isDark, primaryText, secondaryText),
              const SizedBox(height: 16),

              // 5. DỊ ỨNG (PHÂN LOẠI & 3 MỨC ĐỘ NGHIÊM TRỌNG)
              _SectionCard(
                icon: Icons.warning_amber_rounded,
                accentColor: const Color(0xFFEF4444),
                title: 'Dị ứng thuốc & thực phẩm',
                subtitle: 'Chọn nhanh các chất từng làm bạn ngứa, nổi mẩn hoặc khó thở',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 7,
                      runSpacing: 7,
                      children: [
                        for (final item in _commonAllergens)
                          FilterChip(
                            label: Text(item.name, style: const TextStyle(fontSize: 12)),
                            selected: _structuredAllergies.any(
                              (a) => a.name.toLowerCase() == item.name.toLowerCase(),
                            ),
                            selectedColor: const Color(0xFFEF4444).withValues(alpha: 0.16),
                            checkmarkColor: const Color(0xFFDC2626),
                            onSelected: (_) => _toggleAllergen(item.name, item.category),
                          ),
                      ],
                    ),
                    if (_structuredAllergies.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        'Mức độ phản ứng với từng dị ứng đã chọn:',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: primaryText,
                        ),
                      ),
                      const SizedBox(height: 8),
                      for (int i = 0; i < _structuredAllergies.length; i++)
                        _AllergySeverityRow(
                          entry: _structuredAllergies[i],
                          isDark: isDark,
                          onSelectSeverity: (sev) => _setAllergySeverity(i, sev),
                          onRemove: () => setState(() => _structuredAllergies.removeAt(i)),
                        ),
                    ],
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _allergiesNoteController,
                      decoration: const InputDecoration(
                        labelText: 'Dị ứng khác (nếu có)',
                        hintText: 'Ví dụ: Phấn hoa, lông mèo, thuốc khác...',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 6),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: _carriesEpiPen,
                      onChanged: (v) => setState(() => _carriesEpiPen = v),
                      title: Text(
                        'Tôi có mang theo bút tiêm cấp cứu chống sốc',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: primaryText,
                        ),
                      ),
                      subtitle: Text(
                        'Sẽ hiển thị nổi bật trên Thẻ màn hình khóa để người hỗ trợ tìm ngay trong túi bạn',
                        style: TextStyle(fontSize: 11.5, color: secondaryText),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // 6. BỆNH NỀN & THIẾT BỊ CẤY GHÉP
              _SectionCard(
                icon: Icons.healing_rounded,
                accentColor: const Color(0xFF0EA5E9),
                title: 'Bệnh nền & lưu ý đặc biệt',
                subtitle: 'Giúp bác sĩ tránh thuốc kỵ và chọn đúng hướng cấp cứu',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 7,
                      runSpacing: 7,
                      children: [
                        for (final cond in _commonConditions)
                          FilterChip(
                            label: Text(cond, style: const TextStyle(fontSize: 12)),
                            selected: _selectedConditions.contains(cond),
                            selectedColor: const Color(0xFF0EA5E9).withValues(alpha: 0.16),
                            checkmarkColor: const Color(0xFF0284C7),
                            onSelected: (_) => _toggleCondition(cond),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _conditionsNoteController,
                      decoration: const InputDecoration(
                        labelText: 'Bệnh nền hoặc lưu ý sức khỏe khác',
                        hintText: 'Ví dụ: Tiền sử phẫu thuật, bệnh tuyến giáp...',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Thiết bị cấy ghép trong cơ thể (nếu có):',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: primaryText,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 7,
                      runSpacing: 7,
                      children: [
                        for (final imp in _commonImplants)
                          FilterChip(
                            label: Text(imp, style: const TextStyle(fontSize: 12)),
                            selected: _selectedImplants.contains(imp),
                            selectedColor: const Color(0xFFF59E0B).withValues(alpha: 0.18),
                            checkmarkColor: const Color(0xFFD97706),
                            onSelected: (_) => _toggleImplant(imp),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: _isPregnantOrNursing,
                      onChanged: (v) => setState(() => _isPregnantOrNursing = v),
                      title: Text(
                        'Đang mang thai hoặc cho con bú',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: primaryText,
                        ),
                      ),
                      subtitle: Text(
                        'Tự động cảnh báo các loại thuốc cần tránh cho mẹ và bé',
                        style: TextStyle(fontSize: 11.5, color: secondaryText),
                      ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: _organDonor,
                      onChanged: (v) => setState(() => _organDonor = v),
                      title: Text(
                        'Đã đăng ký nguyện vọng hiến mô, tạng',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: primaryText,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // 7. THÔNG TIN CÁ NHÂN & THỂ TRẠNG (CHIỀU CAO, CÂN NẶNG, BMI)
              _SectionCard(
                icon: Icons.person_outline_rounded,
                accentColor: const Color(0xFF6366F1),
                title: 'Thông tin cá nhân & thể trạng',
                subtitle: 'Cân nặng và chiều cao giúp bác sĩ tính đúng liều thuốc cấp cứu',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextFormField(
                      controller: _fullNameController,
                      decoration: const InputDecoration(
                        labelText: 'Họ và tên đầy đủ',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Giới tính',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: secondaryText),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final g in const [('MALE', 'Nam'), ('FEMALE', 'Nữ'), ('OTHER', 'Khác')])
                          ChoiceChip(
                            label: Text(g.$2),
                            selected: _gender == g.$1,
                            onSelected: (_) => setState(() => _gender = g.$1),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _birthYearController,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Năm sinh',
                              hintText: '1995',
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextFormField(
                            controller: _heightController,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Chiều cao (cm)',
                              hintText: '165',
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextFormField(
                            controller: _weightController,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Cân nặng (kg)',
                              hintText: '58',
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (draft.bmi != null) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: const Color(0xFF10B981).withValues(alpha: isDark ? 0.18 : 0.1),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          'Chỉ số thể trạng BMI: ${draft.bmi!.toStringAsFixed(1)} (${draft.bmiCategoryLabel})',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: isDark ? const Color(0xFF6EE7B7) : const Color(0xFF047857),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _emergencyPhoneController,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'Số điện thoại người thân gọi gấp khi cấp cứu',
                        hintText: '09xx xxx xxx',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _citizenIdController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Số Căn cước công dân (được ẩn bớt trên màn hình khóa)',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _permanentAddressController,
                      decoration: const InputDecoration(
                        labelText: 'Địa chỉ nơi ở',
                        isDense: true,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // 8. BỆNH VIỆN QUEN THUỘC, BÁC SĨ THEO DÕI & BẢO HIỂM Y TẾ
              _SectionCard(
                icon: Icons.local_hospital_outlined,
                accentColor: const Color(0xFF0D9488),
                title: 'Bệnh viện, bác sĩ & Bảo hiểm y tế',
                subtitle: 'Giúp người thân và đội cấp cứu làm thủ tục nhập viện nhanh hơn',
                child: Column(
                  children: [
                    TextFormField(
                      controller: _preferredHospitalController,
                      decoration: const InputDecoration(
                        labelText: 'Bệnh viện hay khám hoặc gần nhà',
                        hintText: 'Ví dụ: Bệnh viện Chợ Rẫy, Bệnh viện Đa khoa tỉnh...',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _doctorNameController,
                            decoration: const InputDecoration(
                              labelText: 'Tên bác sĩ theo dõi',
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextFormField(
                            controller: _doctorPhoneController,
                            keyboardType: TextInputType.phone,
                            decoration: const InputDecoration(
                              labelText: 'SĐT bác sĩ',
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _insuranceProviderController,
                            decoration: const InputDecoration(
                              labelText: 'Bảo hiểm Y tế / Sức khỏe',
                              hintText: 'BHYT, Bảo Việt...',
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextFormField(
                            controller: _insuranceNumberController,
                            decoration: const InputDecoration(
                              labelText: 'Mã số thẻ BHYT',
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // NÚT LƯU HỒ SƠ CHÍNH
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  key: const Key('medical_save_profile_btn'),
                  onPressed: _saving ? null : _saveMedicalInfo,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF059669),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (_saving)
                        const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      else
                        const Icon(Icons.save_rounded, size: 19),
                      const SizedBox(width: 8),
                      const Flexible(
                        child: Text(
                          'Lưu Hồ sơ Y tế & Cập nhật Thẻ cấp cứu',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDailyMedicationsCard(
    BuildContext context,
    AppStrings strings,
    bool isDark,
    Color primaryText,
    Color secondaryText,
  ) {
    final takenCount = _dailyMeds.where((m) => m['takenToday'] == true).length;
    final totalCount = _dailyMeds.length;

    return Container(
      key: const Key('medical_daily_meds_card'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? AppDarkColors.card : AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: isDark ? AppDarkColors.border : AppColors.border),
        boxShadow: isDark ? const [] : AppShadows.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: const Color(0xFF0D9488).withValues(alpha: isDark ? 0.2 : 0.12),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: const Icon(Icons.medication_rounded, color: Color(0xFF0D9488), size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      strings.text('Lịch Uống Thuốc Hằng Ngày', 'Daily Medication Tracker'),
                      style: AppTextStyles.title.copyWith(fontSize: 15.5, color: primaryText),
                    ),
                    Text(
                      'Tự đồng bộ lên Thẻ cấp cứu & Kiểm tra an toàn thuốc',
                      style: TextStyle(fontSize: 11.5, color: secondaryText),
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                key: const Key('medical_add_med_btn'),
                onPressed: _showAddMedDialog,
                icon: const Icon(Icons.add_circle_outline_rounded, size: 18),
                label: const Text('Thêm', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ],
          ),

          if (totalCount > 0) ...[
            const SizedBox(height: 10),
            Text(
              'Hôm nay: đã uống $takenCount/$totalCount loại thuốc',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: takenCount == totalCount ? const Color(0xFF059669) : secondaryText,
              ),
            ),
            const SizedBox(height: 5),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: takenCount / totalCount,
                minHeight: 6,
                backgroundColor: isDark ? AppDarkColors.border : const Color(0xFFE2E8F0),
                valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF10B981)),
              ),
            ),
          ],

          const SizedBox(height: 12),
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
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: isDark ? AppDarkColors.cardSoft : const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: isDark ? AppDarkColors.border : const Color(0xFFE2E8F0)),
              ),
              child: Text(
                'Chưa có thuốc nào trong tủ thuốc. Bấm "+ Thêm" để lưu thuốc đang uống, đặt giờ nhắc và tự động cảnh báo thuốc kỵ nhau.',
                style: TextStyle(fontSize: 12.5, color: secondaryText, height: 1.4),
              ),
            )
          else
            for (final med in _dailyMeds) _buildMedRow(med, isDark, primaryText, secondaryText),
        ],
      ),
    );
  }

  Widget _buildMedRow(
    Map<String, dynamic> med,
    bool isDark,
    Color primaryText,
    Color secondaryText,
  ) {
    final parsed = StructuredMedication.fromJson(Map<String, dynamic>.from(med));
    final taken = med['takenToday'] == true;
    final timesDisplay = parsed.times.join(', ');

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: taken
            ? const Color(0xFF10B981).withValues(alpha: isDark ? 0.14 : 0.08)
            : (isDark ? AppDarkColors.cardSoft : const Color(0xFFF8FAFC)),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: parsed.isHighRisk
              ? const Color(0xFFEF4444).withValues(alpha: 0.45)
              : (taken
                  ? const Color(0xFF10B981).withValues(alpha: 0.4)
                  : (isDark ? AppDarkColors.border : const Color(0xFFE2E8F0))),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          parsed.name,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                            color: primaryText,
                          ),
                        ),
                        if (parsed.category.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0284C7).withValues(alpha: isDark ? 0.22 : 0.12),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              parsed.category,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: isDark ? const Color(0xFF7DD3FC) : const Color(0xFF0369A1),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      [
                        if (parsed.dosage.isNotEmpty) parsed.dosage,
                        parsed.mealTimingLabel,
                        'Giờ: $timesDisplay',
                      ].join(' · '),
                      style: TextStyle(fontSize: 12, color: secondaryText),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              if (taken)
                const Chip(
                  label: Text(
                    '✓ Đã uống',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: Color(0xFF059669),
                      fontWeight: FontWeight.w700,
                    ),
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
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text(
                    '✓ Đã uống',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                ),
              IconButton(
                icon: Icon(Icons.delete_outline_rounded, size: 18, color: secondaryText),
                tooltip: 'Xóa thuốc',
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                padding: EdgeInsets.zero,
                onPressed: () {
                  final id = med['id']?.toString();
                  _saveDailyMedsList(_dailyMeds.where((m) => m['id'] != id).toList());
                },
              ),
            ],
          ),
          if (parsed.isHighRisk && parsed.highRiskReason.isNotEmpty) ...[
            const SizedBox(height: 7),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFFEF4444).withValues(alpha: isDark ? 0.18 : 0.09),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.priority_high_rounded, size: 15, color: Color(0xFFDC2626)),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      parsed.highRiskReason,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: isDark ? const Color(0xFFFCA5A5) : const Color(0xFFB91C1C),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _QuickMedicalTile extends StatelessWidget {
  const _QuickMedicalTile({
    required this.icon,
    required this.accentColor,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color accentColor;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: isDark ? AppDarkColors.card : AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: accentColor.withValues(alpha: isDark ? 0.35 : 0.25),
            ),
            boxShadow: isDark ? const [] : AppShadows.card,
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: isDark ? 0.2 : 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: accentColor, size: 18),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.2,
                        fontWeight: FontWeight.w800,
                        color: isDark ? AppDarkColors.textPrimary : AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        color: isDark ? AppDarkColors.textSecondary : AppColors.textSecondary,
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
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.icon,
    required this.accentColor,
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final IconData icon;
  final Color accentColor;
  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? AppDarkColors.card : AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: isDark ? AppDarkColors.border : AppColors.border),
        boxShadow: isDark ? const [] : AppShadows.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: isDark ? 0.2 : 0.12),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(icon, color: accentColor, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: AppTextStyles.title.copyWith(
                        fontSize: 15.5,
                        color: isDark ? AppDarkColors.textPrimary : AppColors.textPrimary,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: isDark ? AppDarkColors.textSecondary : AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _AllergySeverityRow extends StatelessWidget {
  const _AllergySeverityRow({
    required this.entry,
    required this.isDark,
    required this.onSelectSeverity,
    required this.onRemove,
  });

  final AllergyEntry entry;
  final bool isDark;
  final ValueChanged<String> onSelectSeverity;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: entry.isSevere
            ? const Color(0xFFEF4444).withValues(alpha: isDark ? 0.16 : 0.08)
            : (isDark ? AppDarkColors.cardSoft : const Color(0xFFF8FAFC)),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: entry.isSevere
              ? const Color(0xFFEF4444).withValues(alpha: 0.45)
              : (isDark ? AppDarkColors.border : const Color(0xFFE2E8F0)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  entry.name,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: isDark ? AppDarkColors.textPrimary : AppColors.textPrimary,
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close_rounded, size: 17),
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                padding: EdgeInsets.zero,
                onPressed: onRemove,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final s in const [
                ('MILD', 'Nhẹ'),
                ('MODERATE', 'Trung bình'),
                ('SEVERE', 'Nặng · Sốc phản vệ'),
              ])
                ChoiceChip(
                  label: Text(s.$2, style: const TextStyle(fontSize: 11)),
                  visualDensity: VisualDensity.compact,
                  selected: entry.severity == s.$1,
                  selectedColor: s.$1 == 'SEVERE'
                      ? const Color(0xFFEF4444).withValues(alpha: 0.25)
                      : null,
                  onSelected: (_) => onSelectSeverity(s.$1),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AddMedicationDialog extends StatefulWidget {
  const _AddMedicationDialog({
    required this.currentAllergies,
    required this.currentConditions,
    required this.currentMedications,
    required this.isPregnantOrNursing,
  });

  final String currentAllergies;
  final String currentConditions;
  final String currentMedications;
  final bool isPregnantOrNursing;

  @override
  State<_AddMedicationDialog> createState() => _AddMedicationDialogState();
}

class _AddMedicationDialogState extends State<_AddMedicationDialog> {
  static const List<({String name, String defaultDose, String category})> _quickMeds = [
    (name: 'Amlodipine', defaultDose: '5mg · 1 viên', category: 'Huyết áp'),
    (name: 'Losartan', defaultDose: '50mg · 1 viên', category: 'Huyết áp'),
    (name: 'Metformin', defaultDose: '500mg · 1 viên', category: 'Tiểu đường'),
    (name: 'Insulin', defaultDose: 'Theo đơn bác sĩ', category: 'Tiểu đường'),
    (name: 'Aspirin', defaultDose: '81mg · 1 viên', category: 'Chống đông máu'),
    (name: 'Warfarin', defaultDose: 'Theo đơn', category: 'Chống đông máu'),
    (name: 'Clopidogrel', defaultDose: '75mg · 1 viên', category: 'Tim mạch'),
    (name: 'Atorvastatin', defaultDose: '20mg · 1 viên', category: 'Mỡ máu'),
    (name: 'Omeprazole', defaultDose: '20mg · 1 viên', category: 'Dạ dày'),
  ];

  static const List<String> _categories = [
    'Huyết áp',
    'Tiểu đường',
    'Tim mạch',
    'Chống đông máu',
    'Mỡ máu',
    'Dạ dày',
    'Hô hấp',
    'Khác',
  ];

  static const List<({String label, String time})> _timeSlots = [
    (label: 'Sáng (07:30)', time: '07:30'),
    (label: 'Trưa (12:00)', time: '12:00'),
    (label: 'Chiều (17:30)', time: '17:30'),
    (label: 'Tối (21:00)', time: '21:00'),
  ];

  final _nameCtrl = TextEditingController();
  final _doseCtrl = TextEditingController();
  final List<String> _selectedTimes = ['08:00'];
  String _mealTiming = 'AFTER_MEAL';
  String _category = '';
  DrugSafetyCheckResult? _liveConflict;

  @override
  void initState() {
    super.initState();
    _nameCtrl.addListener(_evaluateLiveSafety);
  }

  void _evaluateLiveSafety() {
    final text = _nameCtrl.text.trim();
    if (text.length < 3) {
      if (_liveConflict != null) setState(() => _liveConflict = null);
      return;
    }
    final check = DrugShieldService.instance.checkDrugSafety(
      drugName: text,
      victimAllergies: widget.currentAllergies,
      victimConditions: widget.currentConditions,
      victimMedications: widget.currentMedications,
      isPregnantOrNursing: widget.isPregnantOrNursing,
    );
    setState(() {
      _liveConflict = check.status == DrugSafetyStatus.safe ? null : check;
    });
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _doseCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickCustomTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 8, minute: 0),
    );
    if (picked == null || !mounted) return;
    final formatted =
        '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
    setState(() {
      if (!_selectedTimes.contains(formatted)) {
        _selectedTimes.add(formatted);
        _selectedTimes.sort();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final riskInfo = StructuredMedication.detectHighRisk(_nameCtrl.text.trim());

    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
      title: const Text('Thêm thuốc vào tủ thuốc'),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Chọn nhanh thuốc thường gặp:',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final q in _quickMeds)
                    ActionChip(
                      label: Text(q.name, style: const TextStyle(fontSize: 11.5)),
                      visualDensity: VisualDensity.compact,
                      onPressed: () {
                        setState(() {
                          _nameCtrl.text = q.name;
                          if (_doseCtrl.text.trim().isEmpty) {
                            _doseCtrl.text = q.defaultDose;
                          }
                          _category = q.category;
                        });
                      },
                    ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('add_med_name_field'),
                controller: _nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Tên thuốc',
                  hintText: 'Ví dụ: Amlodipine, Metformin...',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('add_med_dosage_field'),
                controller: _doseCtrl,
                decoration: const InputDecoration(
                  labelText: 'Liều lượng mỗi lần uống',
                  hintText: 'Ví dụ: 5mg · 1 viên',
                  isDense: true,
                ),
              ),

              if (_liveConflict != null) ...[
                const SizedBox(height: 10),
                Container(
                  key: const Key('add_med_live_conflict_banner'),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: _liveConflict!.isBlocked
                        ? const Color(0xFFEF4444).withValues(alpha: isDark ? 0.22 : 0.1)
                        : const Color(0xFFF59E0B).withValues(alpha: isDark ? 0.22 : 0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _liveConflict!.isBlocked
                          ? const Color(0xFFEF4444)
                          : const Color(0xFFD97706),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _liveConflict!.isBlocked
                            ? '⚠️ Cảnh báo kỵ thuốc với hồ sơ của bạn'
                            : '⚠️ Lưu ý thận trọng khi dùng thuốc này',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: _liveConflict!.isBlocked
                              ? const Color(0xFFDC2626)
                              : const Color(0xFFB45309),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _liveConflict!.reason,
                        style: const TextStyle(fontSize: 11.5, height: 1.35),
                      ),
                    ],
                  ),
                ),
              ],

              if (riskInfo.isHighRisk) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF2F2).withValues(alpha: isDark ? 0.15 : 1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    'Lưu ý cấp cứu tự động gắn kèm: ${riskInfo.reason}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: isDark ? const Color(0xFFFCA5A5) : const Color(0xFFB91C1C),
                    ),
                  ),
                ),
              ],

              const SizedBox(height: 12),
              const Text(
                'Uống vào lúc nào so với bữa ăn:',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final m in const [
                    ('BEFORE_MEAL', 'Trước ăn'),
                    ('AFTER_MEAL', 'Sau ăn'),
                    ('EMPTY_STOMACH', 'Khi đói'),
                    ('ANYTIME', 'Bất kỳ'),
                  ])
                    ChoiceChip(
                      label: Text(m.$2, style: const TextStyle(fontSize: 11.5)),
                      visualDensity: VisualDensity.compact,
                      selected: _mealTiming == m.$1,
                      onSelected: (_) => setState(() => _mealTiming = m.$1),
                    ),
                ],
              ),

              const SizedBox(height: 12),
              const Text(
                'Mục đích điều trị:',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final cat in _categories)
                    ChoiceChip(
                      label: Text(cat, style: const TextStyle(fontSize: 11.5)),
                      visualDensity: VisualDensity.compact,
                      selected: _category == cat,
                      onSelected: (sel) => setState(() => _category = sel ? cat : ''),
                    ),
                ],
              ),

              const SizedBox(height: 12),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Giờ nhắc uống mỗi ngày:',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _pickCustomTime,
                    icon: const Icon(Icons.add_alarm_rounded, size: 16),
                    label: const Text('Giờ khác', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final slot in _timeSlots)
                    FilterChip(
                      label: Text(slot.label, style: const TextStyle(fontSize: 11.5)),
                      visualDensity: VisualDensity.compact,
                      selected: _selectedTimes.contains(slot.time),
                      onSelected: (sel) {
                        setState(() {
                          if (sel) {
                            _selectedTimes.remove('08:00');
                            _selectedTimes.add(slot.time);
                            _selectedTimes.sort();
                          } else if (_selectedTimes.length > 1) {
                            _selectedTimes.remove(slot.time);
                          }
                        });
                      },
                    ),
                ],
              ),
            ],
          ),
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
            final times = _selectedTimes.isNotEmpty ? List<String>.from(_selectedTimes) : ['08:00'];
            final risk = StructuredMedication.detectHighRisk(name);
            Navigator.pop(context, {
              'id': 'med-${DateTime.now().millisecondsSinceEpoch}',
              'name': name,
              'dosage': _doseCtrl.text.trim(),
              'timeHHmm': times.first,
              'times': times,
              'mealTiming': _mealTiming,
              'category': _category,
              'isHighRisk': risk.isHighRisk,
              'highRiskReason': risk.reason,
              'takenToday': false,
            });
          },
          child: const Text('Lưu thuốc'),
        ),
      ],
    );
  }
}
