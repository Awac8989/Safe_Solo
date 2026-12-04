import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_theme.dart';
import '../../core/providers/app_provider.dart';
import '../../services/drug_shield_service.dart';

/// Màn hình Kiểm tra an toàn thuốc 4 chiều (Dị ứng + Bệnh nền + Thuốc đang uống + Thai kỳ).
/// Tự thích ứng giao diện Sáng / Tối, 100% tiếng Việt đời thường, dễ hiểu.
class DrugShieldPage extends StatefulWidget {
  const DrugShieldPage({super.key});

  @override
  State<DrugShieldPage> createState() => _DrugShieldPageState();
}

class _DrugShieldPageState extends State<DrugShieldPage> {
  final TextEditingController _drugCtrl = TextEditingController();
  DrugSafetyCheckResult? _result;
  bool _showDoctorNote = false;

  static const List<String> _commonDrugs = [
    'Paracetamol',
    'Ibuprofen',
    'Aspirin',
    'Amoxicillin',
    'Augmentin',
    'Diclofenac',
    'Cephalexin',
    'Thuốc cản quang',
  ];

  void _checkDrug(String drugName, AppProvider provider) {
    final trimmed = drugName.trim();
    if (trimmed.isEmpty) return;

    final med = provider.medical;
    final res = DrugShieldService.instance.checkDrugSafety(
      drugName: trimmed,
      victimAllergies: med.allergies,
      victimConditions: med.conditions,
      victimMedications: med.medications,
      isPregnantOrNursing: med.isPregnantOrNursing,
    );

    setState(() {
      _drugCtrl.text = trimmed;
      _result = res;
      _showDoctorNote = false;
    });
  }

  @override
  void dispose() {
    _drugCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    final med = provider.medical;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final bgColor = isDark ? AppDarkColors.background : AppColors.background;
    final cardColor = isDark ? AppDarkColors.card : AppColors.surface;
    final borderColor = isDark ? AppDarkColors.border : AppColors.border;
    final primaryText = isDark ? AppDarkColors.textPrimary : AppColors.textPrimary;
    final secondaryText = isDark ? AppDarkColors.textSecondary : AppColors.textSecondary;

    final allergiesText = med.allergies.trim().isNotEmpty ? med.allergies.trim() : 'Chưa khai báo';
    final conditionsText = med.conditions.trim().isNotEmpty ? med.conditions.trim() : 'Chưa khai báo';
    final medsText = med.medications.trim().isNotEmpty ? med.medications.trim() : 'Chưa khai báo';

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        title: const Text('Kiểm tra an toàn thuốc'),
        backgroundColor: isDark ? AppDarkColors.surface : AppColors.surface,
        foregroundColor: primaryText,
        elevation: 0,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. Thẻ tóm tắt hồ sơ sức khỏe dùng để đối chiếu
            Container(
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(
                color: cardColor,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: borderColor),
                boxShadow: isDark ? const [] : AppShadows.card,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: const Color(0xFF0EA5E9).withValues(alpha: isDark ? 0.2 : 0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(Icons.fact_check_rounded, color: Color(0xFF0284C7), size: 19),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Đang đối chiếu với hồ sơ của bạn',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                color: primaryText,
                              ),
                            ),
                            Text(
                              'Kiểm tra cùng lúc dị ứng, bệnh nền và thuốc đang uống',
                              style: TextStyle(fontSize: 11.5, color: secondaryText),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _ProfileCheckRow(
                    icon: Icons.warning_amber_rounded,
                    color: const Color(0xFFEF4444),
                    label: 'Dị ứng đã lưu',
                    value: allergiesText,
                    isDark: isDark,
                  ),
                  const SizedBox(height: 7),
                  _ProfileCheckRow(
                    icon: Icons.favorite_outline_rounded,
                    color: const Color(0xFFF59E0B),
                    label: 'Bệnh nền',
                    value: conditionsText,
                    isDark: isDark,
                  ),
                  const SizedBox(height: 7),
                  _ProfileCheckRow(
                    icon: Icons.medication_outlined,
                    color: const Color(0xFF0D9488),
                    label: 'Thuốc đang uống',
                    value: medsText,
                    isDark: isDark,
                  ),
                  if (med.isPregnantOrNursing) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEC4899).withValues(alpha: isDark ? 0.2 : 0.1),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.child_friendly_rounded, size: 16, color: Color(0xFFDB2777)),
                          SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Đang bật chế độ bảo vệ cho mẹ bầu / cho con bú',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFFDB2777),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 18),

            // 2. Ô nhập tên thuốc cần kiểm tra
            Text(
              'Nhập tên thuốc bạn định uống',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: primaryText,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('drug_shield_input_field'),
                    controller: _drugCtrl,
                    textInputAction: TextSearchAction.doneAction,
                    style: TextStyle(color: primaryText, fontSize: 14.5),
                    decoration: InputDecoration(
                      hintText: 'Ví dụ: Ibuprofen, Amoxicillin, Aspirin...',
                      hintStyle: TextStyle(color: secondaryText, fontSize: 13.5),
                      filled: true,
                      fillColor: cardColor,
                      prefixIcon: Icon(Icons.search_rounded, color: secondaryText),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: borderColor),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: borderColor),
                      ),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                    ),
                    onSubmitted: (val) => _checkDrug(val, provider),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  key: const Key('drug_shield_check_btn'),
                  onPressed: () => _checkDrug(_drugCtrl.text, provider),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0284C7),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: const Text('Kiểm tra', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // 3. Chip thuốc thông dụng bấm kiểm tra nhanh
            Text(
              'Hoặc chọn nhanh thuốc thường gặp:',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: secondaryText),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _commonDrugs.map((drug) {
                return ActionChip(
                  label: Text(drug, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                  backgroundColor: cardColor,
                  side: BorderSide(color: borderColor),
                  onPressed: () => _checkDrug(drug, provider),
                );
              }).toList(),
            ),
            const SizedBox(height: 20),

            // 4. Kết quả kiểm tra 3 cấp độ trực quan
            if (_result != null) _buildResultCard(_result!, isDark, primaryText, secondaryText),

            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDark ? AppDarkColors.cardSoft : const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline_rounded, size: 16, color: secondaryText),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Kết quả giúp bạn cảnh giác sớm dựa trên hồ sơ đã nhập, không thay thế đơn thuốc hoặc tư vấn trực tiếp của bác sĩ.',
                      style: TextStyle(fontSize: 11.5, color: secondaryText, height: 1.4),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildResultCard(
    DrugSafetyCheckResult result,
    bool isDark,
    Color primaryText,
    Color secondaryText,
  ) {
    final Color accent;
    final Color bg;
    final IconData icon;
    final String headline;

    switch (result.status) {
      case DrugSafetyStatus.contraindicated:
        accent = const Color(0xFFDC2626);
        bg = isDark ? const Color(0xFF450A0A) : const Color(0xFFFEF2F2);
        icon = Icons.dangerous_rounded;
        headline = 'Không nên tự ý dùng';
      case DrugSafetyStatus.warning:
        accent = const Color(0xFFD97706);
        bg = isDark ? const Color(0xFF451A03) : const Color(0xFFFFFBEB);
        icon = Icons.warning_amber_rounded;
        headline = 'Cần hỏi bác sĩ / dược sĩ trước';
      case DrugSafetyStatus.safe:
        accent = const Color(0xFF059669);
        bg = isDark ? const Color(0xFF064E3B) : const Color(0xFFECFDF5);
        icon = Icons.check_circle_rounded;
        headline = 'Chưa thấy điểm kỵ với hồ sơ của bạn';
    }

    return Container(
      key: const Key('drug_shield_result_card'),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: accent.withValues(alpha: 0.6), width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: accent, size: 28),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      headline,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        color: isDark ? Colors.white : accent,
                      ),
                    ),
                    Text(
                      'Thuốc đang kiểm tra: ${result.drugName}',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: isDark ? Colors.white70 : secondaryText,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            result.reason,
            style: TextStyle(
              fontSize: 13.5,
              height: 1.45,
              fontWeight: FontWeight.w600,
              color: primaryText,
            ),
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: isDark ? Colors.black.withValues(alpha: 0.25) : Colors.white.withValues(alpha: 0.85),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Lời khuyên dành cho bạn:',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: accent,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  result.recommendedAlternative,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: primaryText,
                  ),
                ),
              ],
            ),
          ),
          if (result.doctorNote.isNotEmpty) ...[
            const SizedBox(height: 8),
            InkWell(
              onTap: () => setState(() => _showDoctorNote = !_showDoctorNote),
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _showDoctorNote ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                      size: 18,
                      color: secondaryText,
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        'Ghi chú tham khảo cho bác sĩ / dược sĩ',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: secondaryText,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_showDoctorNote)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  result.doctorNote,
                  style: TextStyle(fontSize: 12, color: secondaryText, height: 1.35),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class TextSearchAction {
  static const TextInputAction doneAction = TextInputAction.search;
}

class _ProfileCheckRow extends StatelessWidget {
  const _ProfileCheckRow({
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
    required this.isDark,
  });

  final IconData icon;
  final Color color;
  final String label;
  final String value;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 15, color: color),
        const SizedBox(width: 7),
        Expanded(
          child: Text.rich(
            TextSpan(
              style: TextStyle(
                fontSize: 12.5,
                height: 1.35,
                color: isDark ? AppDarkColors.textPrimary : AppColors.textPrimary,
              ),
              children: [
                TextSpan(
                  text: '$label: ',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: isDark ? AppDarkColors.textSecondary : AppColors.textSecondary,
                  ),
                ),
                TextSpan(text: value),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
