// ============================================================================
// [TEN_NGHIEP_VU]: DANH_SACH_VA_KYC_HIEP_SI (HEROES_PAGE)
// [DUONG_DAN]: lib/views/heroes/heroes_page.dart
// [CHUC_NANG]: Danh sach Hiep si, Dang ky tham dinh KYC, Bai thi sat hach y te
// ============================================================================

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../../core/providers/app_provider.dart';
import '../../core/widgets/app_shell.dart';
import '../../services/api_service.dart';
import '../../services/watch_sync_manager.dart';
import 'hero_workspace_page.dart';
import 'widgets/hero_ai_copilot_panel.dart';
import 'widgets/hero_kyc_stepper_sheet.dart';
import 'widgets/hero_reputation_and_certificate_sheet.dart';

enum _HeroesFilter { ranking, nearby }

class HeroesPage extends StatefulWidget {
  const HeroesPage({super.key});

  @override
  State<HeroesPage> createState() => _HeroesPageState();
}

class _HeroesPageState extends State<HeroesPage> {
  _HeroesFilter _filter = _HeroesFilter.ranking;
  String _selectedSpecialty = 'ALL';
  bool _onlineOnly = false;
  Map<String, dynamic>? _impactSummary;
  Map<String, dynamic>? _kycStatusData;

  static const List<Map<String, String>> _specialtyOptions = [
    {'id': 'ALL', 'label': 'Tất cả'},
    {'id': 'ONLINE', 'label': '🟢 Đang trực'},
    {'id': 'MEDICAL_NURSE', 'label': '🏥 Y tế 115'},
    {'id': 'POLICE_SECURITY', 'label': '🛡️ An ninh'},
    {'id': 'FIRE_RESCUE', 'label': '🚒 PCCC/CNCH'},
    {'id': 'WILDERNESS_EXPLORER', 'label': '🧭 Dã ngoại'},
    {'id': 'COMMUNITY_VOLUNTEER', 'label': '🤝 Tình nguyện viên'},
  ];

  @override
  void initState() {
    super.initState();
    _loadCommunityImpact();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<AppProvider>().fetchHeroes();
      if (!WatchSyncManager.kIsTesting) {
        _loadKycStatus();
      }
    });
  }

  Future<void> _loadKycStatus() async {
    final userId = context.read<AppProvider>().user?.id;
    if (userId == null || userId.isEmpty) return;
    try {
      final data = await ApiService.instance.getKycStatus(userId: userId);
      if (mounted) {
        setState(() => _kycStatusData = data);
      }
    } catch (_) {}
  }

  Future<void> _applyFilter(String optionId) async {
    setState(() {
      if (optionId == 'ONLINE') {
        _onlineOnly = !_onlineOnly;
      } else {
        _selectedSpecialty = optionId;
        if (optionId == 'ALL') _onlineOnly = false;
      }
    });
    await context.read<AppProvider>().fetchHeroes(
          specialty: _selectedSpecialty,
          onlineOnly: _onlineOnly,
        );
  }

  Future<void> _showHeroProfileSheet(BuildContext context, HeroProfile hero) async {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0F172A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => FutureBuilder<Map<String, dynamic>>(
        future: hero.id.isNotEmpty
            ? ApiService.instance.getCommunityHeroDetail(
                heroId: hero.id,
                userId: context.read<AppProvider>().user?.id,
              )
            : Future.value({}),
        builder: (_, snapshot) {
          final detail = snapshot.data ?? {};
          final notes = (detail['receivedThankYouNotes'] as List? ?? [])
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
          final skills = (detail['heroSkills'] as List? ?? []).map((e) => e.toString()).toList();
          final bio = detail['heroBio']?.toString() ?? hero.heroBio;

          return DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.68,
            maxChildSize: 0.9,
            builder: (_, scrollCtrl) => ListView(
              controller: scrollCtrl,
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
              children: [
                Center(
                  child: Container(
                    width: 44,
                    height: 4,
                    decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(999)),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    CircleAvatar(
                      radius: 28,
                      backgroundColor: const Color(0xFF10B981).withValues(alpha: 0.2),
                      child: Text(
                        hero.name.trim().isNotEmpty ? hero.name.trim().substring(0, 1).toUpperCase() : 'H',
                        style: const TextStyle(color: Color(0xFF34D399), fontSize: 22, fontWeight: FontWeight.w900),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  hero.name,
                                  style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900),
                                ),
                              ),
                              if (hero.verified) ...[
                                const SizedBox(width: 6),
                                const Icon(Icons.verified_rounded, color: Color(0xFF38BDF8), size: 18),
                              ],
                            ],
                          ),
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF59E0B).withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '🏅 ${hero.heroRankTitle}',
                                  style: const TextStyle(color: Color(0xFFFBBF24), fontSize: 11, fontWeight: FontWeight.w700),
                                ),
                              ),
                              if (hero.isOnlineForRescue)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF10B981).withValues(alpha: 0.2),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    '🟢 Trực chiến (${hero.dutyRadiusKm}km)',
                                    style: const TextStyle(color: Color(0xFF34D399), fontSize: 11, fontWeight: FontWeight.w700),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  '📍 ${hero.location} · ⭐ ${hero.rating.toStringAsFixed(1)} · 🛡️ ${hero.rescues} ca hỗ trợ',
                  style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
                if (bio.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(bio, style: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.4)),
                ],
                if (skills.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: skills
                        .map((s) => Chip(
                              label: Text(s, style: const TextStyle(fontSize: 11, color: Colors.white)),
                              backgroundColor: const Color(0xFF1E293B),
                              visualDensity: VisualDensity.compact,
                            ))
                        .toList(),
                  ),
                ],
                const SizedBox(height: 18),
                Text(
                  '💌 Lời cảm ơn từ người được hỗ trợ (${notes.length})',
                  style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                if (snapshot.connectionState == ConnectionState.waiting)
                  const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator()))
                else if (notes.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E293B),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Text(
                      'Chưa có lời cảm ơn nào. Hãy là người đầu tiên gửi đánh giá nếu Hiệp sĩ đã giúp bạn!',
                      style: TextStyle(color: Colors.white60, fontSize: 12),
                    ),
                  )
                else
                  for (final n in notes.take(8))
                    Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1E293B),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.white10),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                (n['author'] is Map ? n['author']['fullName']?.toString() : null) ?? 'Người dùng SafeSolo',
                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12.5),
                              ),
                              const Spacer(),
                              Text(
                                '⭐ ${n['rating'] ?? 5}',
                                style: const TextStyle(color: Color(0xFFFBBF24), fontWeight: FontWeight.w800, fontSize: 12),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            n['content']?.toString() ?? '',
                            style: const TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.35),
                          ),
                        ],
                      ),
                    ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFF43F5E),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    icon: const Icon(Icons.favorite_rounded, size: 18),
                    label: const Text('Gửi lời cảm ơn & Đánh giá', style: TextStyle(fontWeight: FontWeight.w800)),
                    onPressed: () {
                      Navigator.pop(ctx);
                      _showThankYouDialog(context, hero);
                    },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildHeroProQuickPill({
    Key? key,
    required IconData icon,
    required String label,
    required Color accent,
    required VoidCallback onTap,
  }) {
    return InkWell(
      key: key,
      onTap: onTap,
      borderRadius: BorderRadius.circular(13),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: accent.withValues(alpha: 0.45)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: accent, size: 19),
            const SizedBox(height: 4),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(color: accent, fontSize: 11, fontWeight: FontWeight.w800),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _loadCommunityImpact() async {
    try {
      final data = await ApiService.instance.getCommunityImpactSummary();
      if (mounted) setState(() => _impactSummary = data);
    } catch (_) {}
  }

  // ignore: unused_element
  Future<void> _showKycBottomSheet(BuildContext context) async {
    final picker = ImagePicker();
    XFile? frontImage;
    XFile? backImage;
    XFile? certImage;
    String selectedCategory = 'MEDICAL_NURSE';
    String selectedTier = 'TIER_PARAMEDIC_MEDIC';
    final credentialNameController = TextEditingController(text: 'Chứng chỉ Hành nghề Khám bệnh, chữa bệnh (CCHN)');
    final certNumberController = TextEditingController();
    final issuingOrgController = TextEditingController(text: 'Bộ Y tế / Sở Y tế TP.HCM');
    final workingUnitController = TextEditingController(text: 'Bệnh viện Đa khoa / Trung tâm Cấp cứu 115');
    final yearsExpController = TextEditingController(text: '3');
    bool scopeAgreed = true;
    bool examTaken = false;
    int examScore = 20;
    bool isSubmitting = false;

    void updateCategoryDefaults(String cat, StateSetter setModalState) {
      setModalState(() {
        selectedCategory = cat;
        switch (cat) {
          case 'MEDICAL_NURSE':
            selectedTier = 'TIER_PARAMEDIC_MEDIC';
            credentialNameController.text = 'Chứng chỉ Hành nghề Khám bệnh, chữa bệnh (CCHN)';
            issuingOrgController.text = 'Bộ Y tế / Sở Y tế TP.HCM';
            workingUnitController.text = 'Bệnh viện Đa khoa / Trung tâm Cấp cứu 115';
            break;
          case 'POLICE_SECURITY':
            selectedTier = 'TIER_POLICE_SECURITY';
            credentialNameController.text = 'Thẻ ngành CAND / Giấy chứng minh CAND';
            issuingOrgController.text = 'Bộ Công an / Công an TP.HCM';
            workingUnitController.text = 'Công an Phường / Đội CSGT-TT / CSCĐ';
            break;
          case 'FIRE_RESCUE':
            selectedTier = 'TIER_FIRE_RESCUE';
            credentialNameController.text = 'Chứng nhận Huấn luyện Nghiệp vụ CNCH & PCCC';
            issuingOrgController.text = 'Cục Cảnh sát PCCC & CNCH';
            workingUnitController.text = 'Đội Cảnh sát PCCC & CNCH Khu vực';
            break;
          case 'WILDERNESS_EXPLORER':
            selectedTier = 'TIER_WILDERNESS_EXPLORER';
            credentialNameController.text = 'Chứng chỉ Cứu hộ Dã ngoại WFR (Wilderness First Responder)';
            issuingOrgController.text = 'Wilderness Medical Associates / WMA';
            workingUnitController.text = 'Đoàn Thám hiểm / Đội Cứu hộ Địa hình';
            break;
        }
      });
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (bottomSheetContext) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Container(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 20,
                bottom: MediaQuery.of(context).viewInsets.bottom + 24,
              ),
              decoration: const BoxDecoration(
                color: Color(0xFF1E293B),
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.white24,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        const Icon(Icons.shield_rounded, color: Color(0xFF10B981), size: 24),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Thẩm định Hiệp sĩ Nghiệp vụ Chuyên môn',
                            style: AppTextStyles.h3.copyWith(color: Colors.white, fontSize: 16),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0F172A),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFF38BDF8).withValues(alpha: 0.3)),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: const [
                          Icon(Icons.info_outline_rounded, color: Color(0xFF38BDF8), size: 16),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Quy định pháp lý & Điều 87 Luật Khám bệnh, chữa bệnh 2023: SafeSolo chỉ cấp quyền Hiệp sĩ phản ứng nhanh cho nhân sự thuộc 4 khối nghiệp vụ có bằng cấp / thẻ ngành chuyên môn.',
                              style: TextStyle(color: Colors.white70, fontSize: 11, height: 1.3),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // LỚP 1: CCCD 2 MẶT
                    const Text('1. ĐỊNH DANH CĂN CƯỚC CÔNG DÂN (eKYC LỚP 1)', style: TextStyle(color: Color(0xFF38BDF8), fontSize: 11, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    _buildImagePickerBox(
                      title: 'Mặt trước CCCD gắn chip',
                      image: frontImage,
                      onTap: () async {
                        final picked = await picker.pickImage(source: ImageSource.gallery);
                        if (picked != null) setModalState(() => frontImage = picked);
                      },
                    ),
                    const SizedBox(height: 10),
                    _buildImagePickerBox(
                      title: 'Mặt sau CCCD gắn chip',
                      image: backImage,
                      onTap: () async {
                        final picked = await picker.pickImage(source: ImageSource.gallery);
                        if (picked != null) setModalState(() => backImage = picked);
                      },
                    ),
                    const SizedBox(height: 16),

                    // LỚP 2: KHỐI NGÀNH CHUYÊN MÔN BẮT BUỘC (4 NHÓM)
                    const Text('2. KHỐI NGÀNH CHUYÊN MÔN BẮT BUỘC (BẰNG CẤP / THẺ NGÀNH)', style: TextStyle(color: Color(0xFF10B981), fontSize: 11, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),

                    DropdownButtonFormField<String>(
                      initialValue: selectedCategory,
                      isExpanded: true,
                      dropdownColor: const Color(0xFF0F172A),
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                      decoration: InputDecoration(
                        labelText: 'Nhóm nghiệp vụ chuyên môn (*)',
                        labelStyle: const TextStyle(color: Colors.white60, fontSize: 11),
                        filled: true,
                        fillColor: const Color(0xFF0F172A),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'MEDICAL_NURSE',
                          child: Text('🏥 Y tế & Cấp cứu Ngoại viện (Bác sĩ, Điều dưỡng, Paramedic)', maxLines: 1, overflow: TextOverflow.ellipsis),
                        ),
                        DropdownMenuItem(
                          value: 'POLICE_SECURITY',
                          child: Text('🛡️ Công an & Lực lượng An ninh Trật tự (CAND, CSGT, CSCĐ)', maxLines: 1, overflow: TextOverflow.ellipsis),
                        ),
                        DropdownMenuItem(
                          value: 'FIRE_RESCUE',
                          child: Text('🚒 Cảnh sát PCCC & Cứu nạn Cứu hộ (CNCH chuyên nghiệp)', maxLines: 1, overflow: TextOverflow.ellipsis),
                        ),
                        DropdownMenuItem(
                          value: 'WILDERNESS_EXPLORER',
                          child: Text('🧭 Thám hiểm & Cứu hộ Dã ngoại (Wilderness WFR, Sinh tồn)', maxLines: 1, overflow: TextOverflow.ellipsis),
                        ),
                      ],
                      onChanged: (val) {
                        if (val != null) updateCategoryDefaults(val, setModalState);
                      },
                    ),
                    const SizedBox(height: 10),

                    // Ảnh thẻ ngành / Chứng chỉ
                    _buildImagePickerBox(
                      title: 'Ảnh Thẻ ngành / Chứng chỉ Chuyên môn (*)',
                      image: certImage,
                      onTap: () async {
                        final picked = await picker.pickImage(source: ImageSource.gallery);
                        if (picked != null) setModalState(() => certImage = picked);
                      },
                    ),
                    const SizedBox(height: 10),

                    // Tên bằng cấp / thẻ ngành
                    TextField(
                      controller: credentialNameController,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                      decoration: InputDecoration(
                        labelText: 'Tên chứng chỉ / thẻ ngành',
                        labelStyle: const TextStyle(color: Colors.white60, fontSize: 11),
                        filled: true,
                        fillColor: const Color(0xFF0F172A),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                    const SizedBox(height: 8),

                    // Số hiệu & Cơ quan cấp
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: certNumberController,
                            style: const TextStyle(color: Colors.white, fontSize: 12),
                            decoration: InputDecoration(
                              labelText: 'Số hiệu thẻ / CCHN (*)',
                              labelStyle: const TextStyle(color: Colors.white60, fontSize: 11),
                              hintText: 'VD: CCHN-115/09',
                              hintStyle: const TextStyle(color: Colors.white30, fontSize: 11),
                              filled: true,
                              fillColor: const Color(0xFF0F172A),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: issuingOrgController,
                            style: const TextStyle(color: Colors.white, fontSize: 12),
                            decoration: InputDecoration(
                              labelText: 'Cơ quan cấp phép',
                              labelStyle: const TextStyle(color: Colors.white60, fontSize: 11),
                              filled: true,
                              fillColor: const Color(0xFF0F172A),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),

                    // Đơn vị công tác & Số năm kinh nghiệm
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: workingUnitController,
                            style: const TextStyle(color: Colors.white, fontSize: 12),
                            decoration: InputDecoration(
                              labelText: 'Đơn vị công tác hiện tại',
                              labelStyle: const TextStyle(color: Colors.white60, fontSize: 11),
                              filled: true,
                              fillColor: const Color(0xFF0F172A),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 1,
                          child: TextField(
                            controller: yearsExpController,
                            keyboardType: TextInputType.number,
                            style: const TextStyle(color: Colors.white, fontSize: 12),
                            decoration: InputDecoration(
                              labelText: 'Kinh nghiệm (năm)',
                              labelStyle: const TextStyle(color: Colors.white60, fontSize: 11),
                              filled: true,
                              fillColor: const Color(0xFF0F172A),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // SÁT HẠCH LÝ THUYẾT LÂM SÀNG
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0F172A),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: examTaken ? const Color(0xFF10B981) : Colors.white12),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            examTaken ? Icons.check_circle_rounded : Icons.quiz_rounded,
                            color: examTaken ? const Color(0xFF10B981) : const Color(0xFFF59E0B),
                            size: 22,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  examTaken ? 'Sát hạch lý thuyết: ĐẠT ($examScore/20)' : 'Sát hạch lý thuyết lâm sàng (20 câu)',
                                  style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                                ),
                                Text(
                                  examTaken ? 'Đủ điều kiện chuyên môn sơ cấp cứu ngoại viện' : 'Quy định tối thiểu đạt ≥18/20 câu (≥90%)',
                                  style: const TextStyle(color: Colors.white54, fontSize: 10.5),
                                ),
                              ],
                            ),
                          ),
                          TextButton(
                            onPressed: () async {
                              final resultScore = await _showClinicalExamDialog(context);
                              if (resultScore != null) {
                                setModalState(() {
                                  examTaken = resultScore >= 18;
                                  examScore = resultScore;
                                });
                              }
                            },
                            child: Text(
                              examTaken ? 'THI LẠI' : 'LÀM BÀI',
                              style: TextStyle(
                                color: examTaken ? const Color(0xFF10B981) : const Color(0xFF38BDF8),
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),

                    // Cam kết Ranh giới đỏ
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Checkbox(
                          value: scopeAgreed,
                          activeColor: const Color(0xFF10B981),
                          onChanged: (val) => setModalState(() => scopeAgreed = val ?? false),
                        ),
                        const Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(top: 8),
                            child: Text(
                              'Tôi cam kết tuân thủ Giới hạn hành nghề (Scope of Practice) theo Điều 87 Luật Khám bệnh, chữa bệnh 2023: Không tiêm truyền, không cho thuốc bừa bãi, không can thiệp xâm lấn trái thẩm quyền.',
                              style: TextStyle(color: Colors.white70, fontSize: 10.5, height: 1.3),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        key: const Key('hero_kyc_submit_btn'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF0284C7),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: (isSubmitting ||
                                frontImage == null ||
                                backImage == null ||
                                certImage == null ||
                                !examTaken ||
                                !scopeAgreed)
                            ? null
                            : () async {
                                setModalState(() => isSubmitting = true);
                                final appProvider = context.read<AppProvider>();
                                // Nhóm 29: Đáp án thật của 20 câu thi đã được chấm phía server ngay khi nộp bài thi!
                                final ok = await appProvider.submitKycDocuments(
                                      frontPath: frontImage!.path,
                                      backPath: backImage!.path,
                                      certificatePath: certImage?.path,
                                      certificateNumber: certNumberController.text.trim().isNotEmpty
                                          ? certNumberController.text.trim()
                                          : 'CERT-${DateTime.now().millisecondsSinceEpoch}',
                                      issuingOrganization: issuingOrgController.text.trim().isNotEmpty
                                          ? issuingOrgController.text.trim()
                                          : 'Cơ quan Thẩm quyền Cấp phép',
                                      specialtyTier: selectedTier,
                                      professionCategory: selectedCategory,
                                      credentialName: credentialNameController.text.trim(),
                                      workingUnit: workingUnitController.text.trim(),
                                      yearsOfExperience: int.tryParse(yearsExpController.text.trim()) ?? 2,
                                      scopeOfPracticeAgreed: scopeAgreed,
                                    );
                                if (!context.mounted) return;
                                setModalState(() => isSubmitting = false);
                                Navigator.of(bottomSheetContext).pop();
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    backgroundColor: ok ? const Color(0xFF059669) : Colors.red,
                                    content: Text(
                                      ok
                                          ? 'Hồ sơ Hiệp sĩ & Chứng chỉ Ngành đã gửi thành công! Cổng quản trị đang thẩm định.'
                                          : 'Gửi hồ sơ thất bại, vui lòng thử lại.',
                                    ),
                                  ),
                                );
                              },
                        child: isSubmitting
                            ? const SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(
                                  color: Colors.white,
                                  strokeWidth: 2,
                                ),
                              )
                            : const Text(
                                'NỘP HỒ SƠ THẨM ĐỊNH HIỆP SĨ',
                                style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: 0.5),
                              ),
                      ),
                    ),
                    if (frontImage == null || backImage == null || certImage == null || !examTaken || !scopeAgreed)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          'Cần đủ: Ảnh CCCD 2 mặt + Ảnh chứng chỉ hành nghề + Đạt sát hạch >=18/20 + Cam kết Điều 87.',
                          style: TextStyle(color: Colors.amber.shade200, fontSize: 10.5),
                          textAlign: TextAlign.center,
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

  Future<int?> _showClinicalExamDialog(BuildContext context) async {
    const questions = [
      (
        q: '1. Tiếp cận hiện trường tai nạn, nguyên tắc đầu tiên (3S Scene Safety) là gì?',
        opts: [
          'Lao vào bế nạn nhân ra ngay lập tức',
          'Đảm bảo hiện trường an toàn (điện hở, cháy nổ, xe cộ), không biến mình thành nạn nhân thứ 2',
          'Chụp ảnh hiện trường đăng mạng xã hội',
          'Tìm ví tiền và điện thoại của nạn nhân',
        ],
        ans: 1,
        note: 'Nguyên tắc vàng: An toàn cho người cứu hộ là ưu tiên số 1.',
      ),
      (
        q: '2. Trình tự hồi sinh tim phổi quốc tế DRSABCD bắt đầu với các bước nào?',
        opts: [
          'Thổi ngạt 5 lần ngay',
          'Tiêm thuốc trợ tim Adrenaline',
          'Danger (Nguy hiểm) -> Response (Tri giác) -> Send for help (Gọi trợ giúp)',
          'Đo huyết áp và điện tim',
        ],
        ans: 2,
        note: 'DRSABCD là chuỗi sinh tồn quốc tế trong hồi sức cấp cứu ngoại viện.',
      ),
      (
        q: '3. Tần số ép tim lồng ngực người lớn theo khuyến cáo chuẩn AHA là:',
        opts: [
          '60 - 80 nhịp/phút',
          '100 - 120 nhịp/phút (chuẩn Metronome quốc tế)',
          '140 - 160 nhịp/phút',
          'Càng nhanh càng tốt không giới hạn',
        ],
        ans: 1,
        note: 'Tần số chuẩn 100-120 bpm duy trì lưu lượng tưới máu não và vành.',
      ),
      (
        q: '4. Độ sâu ép tim lồng ngực người lớn khuyến cáo là bao nhiêu?',
        opts: [
          '1 - 2 cm',
          '5 - 6 cm và để lồng ngực nở hoàn toàn sau mỗi lần ép',
          '8 - 10 cm',
          'Ấn nhẹ trên xương sườn',
        ],
        ans: 1,
        note: 'Ép sâu 5-6cm và để ngực nở hoàn toàn tạo chênh áp bơm máu.',
      ),
      (
        q: '5. Tỷ lệ ép tim và thổi ngạt chuẩn cho người cứu hộ đơn độc là:',
        opts: [
          '15 lần ép : 2 lần thổi',
          '30 lần ép : 2 lần thổi ngạt (chu kỳ 30:2)',
          '50 lần ép : 1 lần thổi',
          'Chỉ thổi ngạt không ép tim',
        ],
        ans: 1,
        note: 'Tỷ lệ vàng 30:2 áp dụng cho người lớn ngưng tuần hoàn hô hấp.',
      ),
      (
        q: '6. Nghi ngờ nạn nhân chấn thương cột sống cổ, mở đường thở đúng cách là:',
        opts: [
          'Ngửa cổ tối đa ra sau',
          'Lắc mạnh đầu kiểm tra',
          'Kỹ thuật ấn góc hàm (Jaw-thrust) giữ thẳng trục đầu cổ',
          'Kê gối cao dưới gáy',
        ],
        ans: 2,
        note: 'Kỹ thuật Jaw-thrust mở đường thở mà không làm di lệch cột sống cổ.',
      ),
      (
        q: '7. Khi nào được phép tháo mũ bảo hiểm của nạn nhân tai nạn xe máy?',
        opts: [
          'Tháo ngay khi vừa tiếp cận',
          'Chỉ khi đường thở tắc nghẽn/ngưng thở và có 2 người phối hợp giữ trục cổ',
          'Khi người dân xung quanh yêu cầu',
          'Tuyệt đối không bao giờ được tháo',
        ],
        ans: 1,
        note: 'Chỉ tháo mũ khi bất khả kháng và bắt buộc có 2 người phối hợp.',
      ),
      (
        q: '8. Chỉ định bắt buộc để đặt garô chèn động mạch (CAT Tourniquet) là:',
        opts: [
          'Trầy xước da chảy máu rỉ',
          'Chảy máu động mạch phun thành tia hoặc đứt lìa chi không cầm được bằng băng ép',
          'Bầm tím dưới da',
          'Gãy xương kín không chảy máu',
        ],
        ans: 1,
        note: 'Garô chỉ dùng trong chảy máu động mạch ồ ạt đe dọa tính mạng.',
      ),
      (
        q: '9. Vị trí đặt garô chuẩn so với mép vết thương chảy máu là:',
        opts: [
          'Ngay trên mép vết thương',
          'Cách 5 - 7 cm về phía tim, không đặt đè lên khớp',
          'Đặt ở cổ nạn nhân',
          'Đặt cách vết thương 30 cm',
        ],
        ans: 1,
        note: 'Đặt cách 5-7cm về phía gốc chi (phía tim) và tránh vị trí khớp.',
      ),
      (
        q: '10. Khoảng thời gian nới garô khuyến cáo tránh hoại tử chi khi di chuyển xa:',
        opts: [
          'Mỗi 5 phút nới 1 lần',
          'Mỗi 60 phút nới 1-2 phút nếu thời gian vận chuyển kéo dài',
          'Không bao giờ nới cho đến khi vào phòng mổ',
          'Nới liên tục',
        ],
        ans: 1,
        note: 'Ghi rõ giờ đặt garô và cảnh báo nới mỗi 60 phút tránh hoại tử mô.',
      ),
      (
        q: '11. Nguyên tắc cố định gãy xương chi bằng nẹp chuyên dụng là:',
        opts: [
          'Bất động qua 2 khớp: 1 khớp trên và 1 khớp dưới ổ gãy',
          'Nắn chỉnh kéo thẳng xương đâm lòi ra ngoài',
          'Chỉ bó chặt ngay ổ gãy',
          'Cho nạn nhân đứng dậy đi thử',
        ],
        ans: 0,
        note: 'Bắt buộc cố định trên 1 khớp và dưới 1 khớp để ổ gãy không di lệch.',
      ),
      (
        q: '12. Khi dùng máy khử rung tim tự động AED, thao tác bắt buộc trước khi nhấn nút sốc là:',
        opts: [
          'Ôm chặt lấy nạn nhân',
          'Hô to "Tránh xa nạn nhân" và đảm bảo không ai chạm vào nạn nhân',
          'Đổ nước lên ngực nạn nhân',
          'Tắt kết nối mạng',
        ],
        ans: 1,
        note: 'Tuyệt đối không ai chạm vào nạn nhân khi AED phóng điện sốc.',
      ),
      (
        q: '13. Xử trí nạn nhân bất tỉnh nhưng còn tự thở đều và có mạch đập:',
        opts: [
          'Ép tim CPR liên tục',
          'Cho uống nước đường nóng',
          'Đặt nằm nghiêng an toàn (Recovery position) thông thoáng đường thở',
          'Dốc ngược đầu xuống đất',
        ],
        ans: 2,
        note: 'Tư thế nằm nghiêng an toàn chống tụt lưỡi và chống sặc dịch dạ dày.',
      ),
      (
        q: '14. Ép tim cho trẻ em từ 1 đến 8 tuổi chuẩn là:',
        opts: [
          'Ép bằng 1 gót bàn tay, độ sâu 4-5 cm (1/3 lồng ngực)',
          'Ép bằng 2 tay dùng hết sức như người lớn',
          'Không được ép tim cho trẻ em',
          'Chỉ xoa bóp bụng',
        ],
        ans: 0,
        note: 'Trẻ em dùng 1 gót bàn tay với lực vừa phải tránh gãy xương sườn.',
      ),
      (
        q: '15. Ép tim cho trẻ sơ sinh (< 1 tuổi) chuẩn là:',
        opts: [
          'Dùng cả bàn tay ấn mạnh',
          'Dùng 2 ngón tay hoặc kỹ thuật 2 ngón cái ôm lồng ngực, sâu 3-4 cm',
          'Cầm chân dốc ngược vỗ lưng',
          'Chỉ thổi ngạt',
        ],
        ans: 1,
        note: 'Trẻ sơ sinh chỉ dùng 2 ngón tay hoặc 2 ngón cái ôm quanh ngực.',
      ),
      (
        q: '16. Thủ thuật Heimlich tống dị vật đường thở cho người lớn tỉnh táo thực hiện ở đâu:',
        opts: [
          'Vỗ mạnh vào vùng thái dương',
          'Đặt nắm đấm trên rốn, dưới mũi xương ức, giật mạnh vào trong và lên trên',
          'Đấm sau lưng khi đang nằm',
          'Cho uống nhiều nước',
        ],
        ans: 1,
        note: 'Tạo luồng khí đẩy dị vật từ khí quản ra ngoài.',
      ),
      (
        q: '17. Nạn nhân co giật sùi bọt mép, hành động nào TUYỆT ĐỐI BỊ CẤM:',
        opts: [
          'Kê gối mềm dưới đầu',
          'Nghiêng đầu sang bên cho thoát đờm dãi',
          'Nhét thìa, đũa hoặc ngón tay vào miệng nạn nhân',
          'Nới lỏng cổ áo và thắt lưng',
        ],
        ans: 2,
        note: 'Cấm nhét vật cứng vào miệng vì có thể gãy răng gây hít sặc tắc thở.',
      ),
      (
        q: '18. Theo Điều 87 Luật Khám bệnh, chữa bệnh 2023, ranh giới đỏ đối với Hiệp sĩ sơ cứu là:',
        opts: [
          'Không tiêm truyền, không kê đơn dùng thuốc, không can thiệp phẫu thuật xâm lấn',
          'Không được ép tim CPR',
          'Không được gọi cấp cứu 115',
          'Không được băng bó vết thương',
        ],
        ans: 0,
        note: 'Hiệp sĩ cộng đồng tuyệt đối tuân thủ giới hạn hành nghề sơ cấp cứu.',
      ),
      (
        q: '19. Vết thương có dị vật cắm sâu (dao, thanh sắt), xử trí đúng là:',
        opts: [
          'Rút phắt dị vật ra ngay lập tức',
          'Giữ nguyên dị vật, chèn gạc/vải cố định xung quanh và băng ép cố định',
          'Rửa cồn đỏ trực tiếp vào vết đâm',
          'Xoay tròn dị vật kiểm tra độ sâu',
        ],
        ans: 1,
        note: 'Rút dị vật sâu sẽ gây chảy máu ồ ạt không thể kiểm soát ngoài viện.',
      ),
      (
        q: '20. Khi bàn giao cho kíp cấp cứu 115, cấu trúc báo cáo y tế chuẩn SBAR gồm:',
        opts: [
          'S (Tình huống), B (Tiền sử), A (Đánh giá lâm sàng), R (Xử trí & Đề xuất)',
          'Tên, Tuổi, Quê quán, Nghề nghiệp',
          'Số điện thoại người nhà và địa chỉ nhà',
          'Rời đi ngay không cần bàn giao',
        ],
        ans: 0,
        note: 'SBAR là chuẩn bàn giao thông tin lâm sàng bất biến trong y khoa.',
      ),
    ];

    final userAnswers = List<int?>.filled(questions.length, null);

    return showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (examCtx) {
        return StatefulBuilder(
          builder: (context, setExamState) {
            final answeredCount = userAnswers.where((a) => a != null).length;

            return Container(
              height: MediaQuery.of(context).size.height * 0.92,
              padding: const EdgeInsets.only(top: 16, left: 16, right: 16, bottom: 24),
              decoration: const BoxDecoration(
                color: Color(0xFF0F172A),
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Column(
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.quiz_rounded, color: Color(0xFF38BDF8), size: 24),
                          const SizedBox(width: 8),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'SÁT HẠCH LÂM SÀNG Y TẾ',
                                style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
                              ),
                              Text(
                                'Điều 87 Luật Khám bệnh, chữa bệnh · 20 câu hỏi',
                                style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 10),
                              ),
                            ],
                          ),
                        ],
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFF38BDF8).withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFF38BDF8).withValues(alpha: 0.3)),
                        ),
                        child: Text(
                          '$answeredCount / 20 câu',
                          style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 11, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: answeredCount / 20.0,
                      backgroundColor: Colors.white10,
                      valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF38BDF8)),
                      minHeight: 4,
                    ),
                  ),
                  const SizedBox(height: 12),

                  // DANH SÁCH 20 CÂU HỎI
                  Expanded(
                    child: ListView.separated(
                      itemCount: questions.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 14),
                      itemBuilder: (context, idx) {
                        final item = questions[idx];
                        final selected = userAnswers[idx];

                        return Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFF1E293B),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: selected != null ? const Color(0xFF38BDF8).withValues(alpha: 0.5) : Colors.white12,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.q,
                                style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.bold, height: 1.3),
                              ),
                              const SizedBox(height: 10),
                              ...List.generate(item.opts.length, (optIdx) {
                                final isChosen = selected == optIdx;
                                return InkWell(
                                  onTap: () {
                                    setExamState(() => userAnswers[idx] = optIdx);
                                  },
                                  borderRadius: BorderRadius.circular(8),
                                  child: Container(
                                    margin: const EdgeInsets.only(bottom: 6),
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                    decoration: BoxDecoration(
                                      color: isChosen
                                          ? const Color(0xFF0284C7).withValues(alpha: 0.25)
                                          : const Color(0xFF0F172A),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: isChosen ? const Color(0xFF38BDF8) : Colors.white10,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          isChosen ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                                          color: isChosen ? const Color(0xFF38BDF8) : Colors.white30,
                                          size: 16,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            item.opts[optIdx],
                                            style: TextStyle(
                                              color: isChosen ? Colors.white : Colors.white70,
                                              fontSize: 11.5,
                                              fontWeight: isChosen ? FontWeight.w600 : FontWeight.normal,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              }),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 12),

                  // NÚT NỘP BÀI THI
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: answeredCount == 20 ? const Color(0xFF10B981) : Colors.white24,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: answeredCount < 20
                          ? null
                          : () async {
                              int score = 0;
                              final answersList = <Map<String, dynamic>>[];
                              for (int i = 0; i < questions.length; i++) {
                                final isCorrect = userAnswers[i] == questions[i].ans;
                                if (isCorrect) score++;
                                answersList.add({
                                  'questionIndex': i,
                                  'selectedIndex': userAnswers[i],
                                  'correctIndex': questions[i].ans,
                                  'isCorrect': isCorrect,
                                });
                              }

                              final isPassed = score >= 18;
                              // Gửi kết quả thi lên server
                              try {
                                await context.read<AppProvider>().submitClinicalExam(
                                  answers: userAnswers.map((a) => a ?? 0).toList(),
                                  scopeOfPracticeAgreed: true,
                                );
                              } catch (_) {}

                              if (!context.mounted) return;
                              Navigator.pop(examCtx, score);

                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  backgroundColor: isPassed ? const Color(0xFF059669) : const Color(0xFFDC2626),
                                  content: Text(
                                    isPassed
                                        ? 'Chúc mừng! Bạn đạt $score/20 câu (≥90%) - Đủ điều kiện cấp chứng chỉ Hiệp Sĩ!'
                                        : 'Bạn đạt $score/20 câu (chưa đạt yêu cầu ≥18/20). Vui lòng ôn luyện và thi lại!',
                                    style: const TextStyle(fontWeight: FontWeight.bold),
                                  ),
                                ),
                              );
                            },
                      child: Text(
                        answeredCount < 20 ? 'VUI LÒNG HOÀN TẤT 20 CÂU ($answeredCount/20)' : 'NỘP BÀI THI LÂM SÀNG',
                        style: const TextStyle(fontWeight: FontWeight.bold, letterSpacing: 0.5),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildImagePickerBox({
    required String title,
    required XFile? image,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFF0F172A),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: image != null ? const Color(0xFF38BDF8) : Colors.white24,
            width: image != null ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            if (image != null && !kIsWeb)
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.file(
                  File(image.path),
                  width: 50,
                  height: 50,
                  fit: BoxFit.cover,
                ),
              )
            else
              Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  color: Colors.white10,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  image != null ? Icons.check_circle_rounded : Icons.camera_alt_outlined,
                  color: image != null ? const Color(0xFF38BDF8) : Colors.white60,
                ),
              ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    image != null ? 'Đã chọn: ${image.name}' : 'Nhấn để chọn ảnh từ thiết bị',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: image != null ? const Color(0xFF38BDF8) : Colors.white38,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              image != null ? Icons.check_circle_rounded : Icons.file_upload_outlined,
              color: image != null ? const Color(0xFF10B981) : Colors.white38,
              size: 20,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showThankYouDialog(BuildContext context, HeroProfile hero) async {
    int selectedRating = 5;
    final textController = TextEditingController(
      text: 'Cảm ơn bạn rất nhiều vì đã kịp thời hỗ trợ tôi khi gặp tình huống khẩn cấp!',
    );
    bool isSending = false;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              backgroundColor: const Color(0xFF1E293B),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              title: Row(
                children: [
                  const Icon(Icons.favorite_rounded, color: Color(0xFFF43F5E), size: 24),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Cảm ơn & Đánh giá',
                      style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Hiệp sĩ: ${hero.name} · ${hero.location}',
                      style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Chất lượng hỗ trợ:',
                      style: TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: List.generate(5, (index) {
                        final star = index + 1;
                        return IconButton(
                          iconSize: 32,
                          icon: Icon(
                            star <= selectedRating ? Icons.star_rounded : Icons.star_outline_rounded,
                            color: const Color(0xFFFBBF24),
                          ),
                          onPressed: () => setDialogState(() => selectedRating = star),
                        );
                      }),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: textController,
                      maxLines: 3,
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                      decoration: InputDecoration(
                        hintText: 'Nhập lời nhắn cảm ơn gửi tới Hiệp sĩ...',
                        hintStyle: const TextStyle(color: Colors.white38),
                        filled: true,
                        fillColor: const Color(0xFF0F172A),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: Colors.white24),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: Colors.white24),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: Color(0xFF38BDF8)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Đóng', style: TextStyle(color: Colors.white60)),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFF43F5E),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: isSending
                      ? null
                      : () async {
                          setDialogState(() => isSending = true);
                          final ok = await context.read<AppProvider>().sendHeroThankYou(
                                heroId: hero.effectiveId,
                                rating: selectedRating,
                                message: textController.text.trim(),
                              );
                          setDialogState(() => isSending = false);
                          if (!context.mounted) return;
                          Navigator.of(dialogContext).pop();
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              backgroundColor: ok ? const Color(0xFF059669) : Colors.red,
                              content: Text(
                                ok
                                    ? 'Đã gửi lời cảm ơn và đánh giá $selectedRating sao tới ${hero.name}!'
                                    : 'Gửi đánh giá thất bại, vui lòng thử lại.',
                              ),
                            ),
                          );
                        },
                  child: isSending
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Text('GỬI LỜI CẢM ƠN', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final provider = context.watch<AppProvider>();
    final user = provider.user;
    final isKycVerified = user?.isKycVerified ?? false;
    final heroes = provider.heroes;
    final rows = _filter == _HeroesFilter.ranking
        ? ([...heroes]..sort((a, b) => b.rescues.compareTo(a.rescues)))
        : ([...heroes]..sort((a, b) => a.distanceKm.compareTo(b.distanceKm)));

    return AppPage(
      child: ListView(
        padding: const EdgeInsets.only(top: 18, bottom: 24),
        children: [
          Row(
            children: [
              const Icon(
                Icons.workspace_premium_outlined,
                color: AppColors.warning,
                size: 24,
              ),
              const SizedBox(width: 8),
              Text(strings.text('Hiệp sĩ', 'Heroes'), style: AppTextStyles.h2.copyWith(fontSize: 28)),
              const Spacer(),
              const AppRoundIconButton(icon: Icons.shield_outlined),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            strings.text(
              'Bảng xếp hạng tình nguyện viên và những người có thể hỗ trợ quanh bạn.',
              'Ranking of volunteers and people who can help nearby.',
            ),
            style: AppTextStyles.bodyLarge.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 14),
          // Nhóm 15B: Bảng Tác Động An Toàn Cộng Đồng Khu Vực
          Container(
            key: const Key('community_impact_hub_card'),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF0F172A), Color(0xFF1E293B)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.35)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.public_rounded, color: Color(0xFF34D399), size: 18),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Tác Động An Toàn Cộng Đồng Quanh Bạn',
                        style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13.5),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _ImpactStatBox(
                        value: '${_impactSummary?['verifiedHazardsCount'] ?? 12}',
                        label: 'Cảnh báo hiểm họa',
                        color: const Color(0xFFFBBF24),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _ImpactStatBox(
                        value: '${_impactSummary?['readyAedCount'] ?? 6}',
                        label: 'Trạm AED sẵn sàng',
                        color: const Color(0xFF34D399),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _ImpactStatBox(
                        value: '${_impactSummary?['completedRescuesCount'] ?? 45}',
                        label: 'Ca hỗ trợ thành công',
                        color: const Color(0xFF38BDF8),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFFBBF24),
                          side: BorderSide(color: const Color(0xFFFBBF24).withValues(alpha: 0.5)),
                          padding: const EdgeInsets.symmetric(vertical: 8),
                        ),
                        onPressed: () => Navigator.pushNamed(context, '/hazard-feed'),
                        icon: const Icon(Icons.warning_amber_rounded, size: 15),
                        label: const Text('Báo điểm ngập/tối', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF34D399),
                          side: BorderSide(color: const Color(0xFF34D399).withValues(alpha: 0.5)),
                          padding: const EdgeInsets.symmetric(vertical: 8),
                        ),
                        onPressed: () => Navigator.pushNamed(context, '/safepoints-map'),
                        icon: const Icon(Icons.medical_services_outlined, size: 15),
                        label: const Text('Bản đồ Trạm AED', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Nhóm 17A: Thẻ Bảng Điều Khiển Trực Chiến Hiệp Sĩ 1 Chạm (On-Duty Toggle + Bán kính + Cấp bậc)
          Container(
            key: const Key('hero_duty_control_card'),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: provider.isHeroOnDuty
                    ? const [Color(0xFF064E3B), Color(0xFF0F172A)]
                    : const [Color(0xFF1E293B), Color(0xFF0F172A)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: provider.isHeroOnDuty
                    ? const Color(0xFF10B981)
                    : Colors.white24,
                width: 1.5,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: (provider.isHeroOnDuty ? const Color(0xFF10B981) : Colors.white24)
                            .withValues(alpha: 0.2),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        provider.isHeroOnDuty ? Icons.podcasts_rounded : Icons.bedtime_outlined,
                        color: provider.isHeroOnDuty ? const Color(0xFF34D399) : Colors.white70,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            provider.isHeroOnDuty
                                ? 'ĐANG TRỰC CHIẾN (${provider.heroDutyRadiusKm} km)'
                                : 'Chế độ Trực chiến Hiệp sĩ: Đang nghỉ',
                            style: TextStyle(
                              color: provider.isHeroOnDuty ? const Color(0xFF34D399) : Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 13.5,
                            ),
                          ),
                          Text(
                            provider.isHeroOnDuty
                                ? 'Radar đang mở — ưu tiên nhận ca SOS gần vị trí của bạn'
                                : 'Bật công tắc để sẵn sàng hỗ trợ người gặp nạn quanh đây',
                            style: const TextStyle(color: Colors.white60, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      key: const Key('hero_duty_switch'),
                      value: provider.isHeroOnDuty,
                      activeThumbColor: const Color(0xFF10B981),
                      onChanged: (val) async {
                        final res = await provider.setHeroDutyStatus(isOnline: val);
                        if (!context.mounted) return;
                        if (res['cooldownWarning'] == true) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(res['message']?.toString() ?? 'Bạn đang trong 24h nghỉ hồi phục tâm lý.'),
                              action: SnackBarAction(
                                label: 'Vẫn bật',
                                onPressed: () => provider.setHeroDutyStatus(isOnline: true, overrideCooldown: true),
                              ),
                            ),
                          );
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text('Bán kính nhận ca:', style: TextStyle(color: Colors.white70, fontSize: 11.5, fontWeight: FontWeight.w600)),
                    for (final km in const [1, 3, 5, 10])
                      ChoiceChip(
                        key: Key('hero_radius_$km'),
                        label: Text('$km km', style: TextStyle(fontSize: 11, color: provider.heroDutyRadiusKm == km ? Colors.black : Colors.white70)),
                        selected: provider.heroDutyRadiusKm == km,
                        selectedColor: const Color(0xFF34D399),
                        backgroundColor: const Color(0xFF0F172A),
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) => provider.setHeroDutyStatus(
                          isOnline: provider.isHeroOnDuty,
                          dutyRadiusKm: km,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Card Đăng ký Tình nguyện viên Hiệp sĩ & KYC
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF1E293B), Color(0xFF0F172A)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isKycVerified ? const Color(0xFF10B981) : const Color(0xFF0284C7).withValues(alpha: 0.5),
                width: 1.5,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: isKycVerified
                        ? const Color(0xFF10B981).withValues(alpha: 0.2)
                        : const Color(0xFF0284C7).withValues(alpha: 0.2),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    isKycVerified ? Icons.verified_user_rounded : Icons.shield_outlined,
                    color: isKycVerified ? const Color(0xFF10B981) : const Color(0xFF38BDF8),
                    size: 26,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isKycVerified
                            ? 'Hiệp sĩ đã xác thực danh tính'
                            : (_kycStatusData?['kycStatus'] == 'PENDING'
                                ? 'Hồ sơ KYC đang chờ TOC thẩm định'
                                : (_kycStatusData?['kycStatus'] == 'REJECTED'
                                    ? 'Hồ sơ KYC cần bổ sung lại'
                                    : 'Đăng ký làm Hiệp sĩ Cứu hộ')),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        isKycVerified
                            ? 'Tài khoản đã định danh đầy đủ, sẵn sàng nhận ca điều phối.'
                            : (_kycStatusData?['kycStatus'] == 'PENDING'
                                ? 'Trung tâm TOC đang đối chiếu CCCD & chứng chỉ hành nghề của bạn.'
                                : (_kycStatusData?['kycStatus'] == 'REJECTED'
                                    ? 'Lý do: ${_kycStatusData?['rejectionReason'] ?? 'Vui lòng chụp rõ CCCD & chứng chỉ'}.'
                                    : 'Xác minh CCCD, chứng chỉ & thi sát hạch >=18/20 để gia nhập đội cứu hộ.')),
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.7),
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!isKycVerified) ...[
                  const SizedBox(width: 8),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0284C7),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    onPressed: () => HeroKycStepperSheet.show(
                      context,
                      onSubmitted: _loadKycStatus,
                    ),
                    child: const Text('Nộp KYC', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                  ),
                ] else ...[
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute<void>(builder: (_) => const HeroWorkspacePage()),
                      );
                    },
                    icon: const Icon(Icons.radar_rounded, size: 14),
                    label: const Text('BÀN TÁC CHIẾN', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                  ),
                ],
              ],
            ),
          ),

          // NÚT KHỞI ĐỘNG TÁC CHIẾN HIỆP SĨ (BÀN TÁC CHIẾN CỨU HỘ THỰC ĐỊA)
          const SizedBox(height: 12),
          InkWell(
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => const HeroWorkspacePage()),
              );
            },
            borderRadius: BorderRadius.circular(16),
            child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF064E3B), Color(0xFF0F172A)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFF10B981), width: 1.5),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF10B981).withValues(alpha: 0.25),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: 0.2),
                        shape: BoxShape.circle,
                        border: Border.all(color: const Color(0xFF10B981), width: 1.2),
                      ),
                      child: const Icon(Icons.bolt_rounded, color: Color(0xFF10B981), size: 24),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: const [
                          Text(
                            'CHẾ ĐỘ TÁC CHIẾN HIỆP SĨ [SẴN SÀNG]',
                            style: TextStyle(
                              color: Color(0xFF34D399),
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 0.5,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Radar SOS · HUD cứu hộ hiện trường · Bộ đàm PTT · Thẻ định danh & Ví quỹ',
                            style: TextStyle(color: Colors.white70, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.arrow_forward_ios_rounded, color: Color(0xFF34D399), size: 16),
                  ],
                ),
              ),
            ),
          // Nhóm 35: Thanh công cụ Nghiệp vụ Hiệp sĩ (KYC 6 Ngạch · Giả lập AI +CME · Hồ sơ 360° & Bằng khen QR)
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _buildHeroProQuickPill(
                  key: const Key('heroes_open_kyc_6track_btn'),
                  icon: Icons.verified_user_rounded,
                  label: 'KYC 6 Ngạch',
                  accent: const Color(0xFF0EA5E9),
                  onTap: () => HeroKycStepperSheet.show(context, onSubmitted: _loadKycStatus),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildHeroProQuickPill(
                  key: const Key('heroes_open_ai_simulator_btn'),
                  icon: Icons.psychology_rounded,
                  label: 'Giả lập AI',
                  accent: const Color(0xFF8B5CF6),
                  onTap: () => HeroAiScenarioSimulatorSheet.show(
                    context,
                    initialProfession: _kycStatusData?['professionCategory']?.toString() ?? 'COMMUNITY_VOLUNTEER',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildHeroProQuickPill(
                  key: const Key('heroes_open_reputation_360_btn'),
                  icon: Icons.workspace_premium_rounded,
                  label: '360° & Thưởng',
                  accent: const Color(0xFFF59E0B),
                  onTap: () => HeroReputationAndCertificateSheet.show(context),
                ),
              ),
            ],
          ),
          // Nhóm 31: ÔN LUYỆN NGHIỆP VỤ SƠ CỨU & CPR 110 BPM
          const SizedBox(height: 12),
          Container(
            key: const Key('hero_training_drill_card'),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF0F172A),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFF1E3A5F)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.school_rounded, color: Color(0xFF38BDF8), size: 18),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'ÔN LUYỆN SƠ CỨU & DIỄN TẬP CPR 110 BPM',
                        style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                const Text(
                  'Giữ vững phản xạ vàng AHA/PHTLS giữa các ca trực chiến.',
                  style: TextStyle(color: Colors.white60, fontSize: 11),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF7DD3FC),
                          side: const BorderSide(color: Color(0xFF0284C7)),
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        onPressed: () => Navigator.pushNamed(context, '/first-aid'),
                        icon: const Icon(Icons.menu_book_rounded, size: 15),
                        label: const Text('Sổ tay Sơ cứu', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFDC2626),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        onPressed: () => Navigator.pushNamed(context, '/cpr-coach'),
                        icon: const Icon(Icons.favorite_rounded, size: 15),
                        label: const Text('Luyện CPR 110 BPM', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          if (rows.isNotEmpty)
            AppCard(
              child: Column(
                children: [
                  Row(
                    children: [
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Container(
                            width: 56,
                            height: 56,
                            alignment: Alignment.center,
                            decoration: const BoxDecoration(
                              color: AppColors.primarySoft,
                              shape: BoxShape.circle,
                            ),
                            child: Text(
                              rows.first.name.trim().isNotEmpty
                                  ? rows.first.name.trim().substring(0, 1).toUpperCase()
                                  : 'H',
                              style: AppTextStyles.h3.copyWith(
                                color: AppColors.primary,
                              ),
                            ),
                          ),
                          if (rows.first.verified)
                            Positioned(
                              right: -2,
                              bottom: -2,
                              child: Container(
                                width: 20,
                                height: 20,
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: Colors.white, width: 2),
                                ),
                                child: const Icon(
                                  Icons.verified_outlined,
                                  size: 14,
                                  color: Color(0xFF3A7AFE),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(rows.first.name, style: AppTextStyles.title),
                            const SizedBox(height: 4),
                            Text(
                              '${rows.first.location} · ${rows.first.rescues} lần hỗ trợ',
                              style: AppTextStyles.bodyStrong.copyWith(
                                color: AppColors.primary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.star_rounded,
                                size: 18,
                                color: AppColors.warning,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                rows.first.rating.toStringAsFixed(1),
                                style: AppTextStyles.title.copyWith(
                                  color: AppColors.warning,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text('${rows.first.distanceKm} km', style: AppTextStyles.caption),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFF43F5E),
                        side: const BorderSide(color: Color(0xFFF43F5E)),
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      icon: const Icon(Icons.favorite_rounded, size: 16),
                      label: const Text('Gửi lời cảm ơn & Đánh giá', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                      onPressed: () => _showThankYouDialog(context, rows.first),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 16),
          // Nhóm 17A: Bộ lọc chuyên môn & trạng thái trực chiến thật
          SingleChildScrollView(
            key: const Key('heroes_specialty_chips'),
            scrollDirection: Axis.horizontal,
            child: Row(
              children: _specialtyOptions.map((opt) {
                final id = opt['id']!;
                final isSelected = id == 'ONLINE' ? _onlineOnly : (_selectedSpecialty == id && !_onlineOnly || (id != 'ALL' && _selectedSpecialty == id));
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    label: Text(opt['label']!, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                    selected: isSelected,
                    selectedColor: AppColors.primary.withValues(alpha: 0.18),
                    onSelected: (_) => _applyFilter(id),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 14),
          AppSegmentedControl<_HeroesFilter>(
            value: _filter,
            items: const [
              AppSegmentItem(
                value: _HeroesFilter.ranking,
                label: 'Bảng vàng',
                icon: Icons.workspace_premium_outlined,
              ),
              AppSegmentItem(
                value: _HeroesFilter.nearby,
                label: 'Gần bạn',
                icon: Icons.map_outlined,
              ),
            ],
            onChanged: (value) => setState(() => _filter = value),
          ),
          const SizedBox(height: 18),
          if (provider.isLoadingHeroes)
            const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator()))
          else if (rows.isEmpty)
            AppCard(
              key: const Key('heroes_empty_state_card'),
              child: Column(
                children: [
                  const Icon(Icons.shield_outlined, size: 36, color: AppColors.textMuted),
                  const SizedBox(height: 8),
                  Text(
                    strings.text(
                      'Chưa có Hiệp sĩ nào khớp bộ lọc hiện tại.',
                      'No verified Heroes match the current filter yet.',
                    ),
                    style: AppTextStyles.bodyStrong,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 6),
                  TextButton.icon(
                    onPressed: () => _applyFilter('ALL'),
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                    label: const Text('Tải lại toàn bộ danh sách'),
                  ),
                ],
              ),
            )
          else
            for (var index = 0; index < rows.length; index++) ...[
              InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () => _showHeroProfileSheet(context, rows[index]),
                child: _HeroListRow(
                  hero: rows[index],
                  rank: index + 1,
                  nearby: _filter == _HeroesFilter.nearby,
                  onThankYou: () => _showThankYouDialog(context, rows[index]),
                ),
              ),
              const SizedBox(height: 14),
            ],
        ],
      ),
    );
  }
}

class _HeroListRow extends StatelessWidget {
  const _HeroListRow({
    required this.hero,
    required this.rank,
    required this.nearby,
    required this.onThankYou,
  });

  final HeroProfile hero;
  final int rank;
  final bool nearby;
  final VoidCallback onThankYou;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: rank == 1 ? const Color(0xFFFFF1D7) : AppColors.accent,
                  borderRadius: BorderRadius.circular(14),
                ),
                alignment: Alignment.center,
                child: Text(
                  '$rank',
                  style: AppTextStyles.title.copyWith(
                    color: rank == 1 ? AppColors.warning : AppColors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            hero.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.title,
                          ),
                        ),
                        if (hero.verified) ...[
                          const SizedBox(width: 6),
                          const Icon(
                            Icons.verified_outlined,
                            size: 16,
                            color: Color(0xFF3A7AFE),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      nearby
                          ? 'Cách bạn ${hero.distanceKm.toStringAsFixed(1)} km · ${hero.heroRankTitle}'
                          : '${hero.location} · ${hero.rescues} lần cứu · ${hero.heroRankTitle}',
                      style: AppTextStyles.body.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                    if (hero.isOnlineForRescue)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          '🟢 Đang trực chiến (${hero.dutyRadiusKm} km) · Chạm xem hồ sơ & ${hero.thankYouCount} lời cảm ơn',
                          style: const TextStyle(color: Color(0xFF059669), fontSize: 11, fontWeight: FontWeight.w700),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Row(
                children: [
                  const Icon(
                    Icons.star_rounded,
                    color: AppColors.warning,
                    size: 18,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    hero.rating.toStringAsFixed(1),
                    style: AppTextStyles.title.copyWith(color: AppColors.warning),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFFF43F5E),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              icon: const Icon(Icons.favorite_outline_rounded, size: 14),
              label: const Text('Cảm ơn & Đánh giá', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
              onPressed: onThankYou,
            ),
          ),
        ],
      ),
    );
  }
}

class _ImpactStatBox extends StatelessWidget {
  const _ImpactStatBox({
    required this.value,
    required this.label,
    required this.color,
  });

  final String value;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: color),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 10, color: Color(0xFFCBD5E1)),
          ),
        ],
      ),
    );
  }
}
