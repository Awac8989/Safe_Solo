import 'package:flutter/material.dart';

import '../../../core/app_theme.dart';
import '../../../core/providers/app_provider.dart';
import '../../../services/blood_type_guide.dart';

/// Thẻ Tóm tắt Hồ sơ Cấp cứu sống ngay đầu màn hình Hồ sơ Y tế.
/// Tự cập nhật trực tiếp khi người dùng chỉnh sửa thông tin bên dưới.
class EmergencyMedicalSummaryCard extends StatelessWidget {
  const EmergencyMedicalSummaryCard({
    super.key,
    required this.medical,
    required this.fallbackName,
    required this.medicationCount,
    required this.onOpenLockscreenCard,
    required this.onOpenDrugSafety,
  });

  final MedicalId medical;
  final String fallbackName;
  final int medicationCount;
  final VoidCallback onOpenLockscreenCard;
  final VoidCallback onOpenDrugSafety;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final displayName = medical.fullName.trim().isNotEmpty
        ? medical.fullName.trim()
        : (fallbackName.trim().isNotEmpty ? fallbackName.trim() : 'Chưa cập nhật họ tên');
    final bloodCode = BloodTypeGuide.displayCode(medical.bloodType);
    final isRareBlood = BloodTypeGuide.isRare(medical.bloodType);
    final hasKnownBlood = bloodCode != 'Chưa rõ';
    final percent = medical.completionPercent;
    final missing = medical.missingImportantFields;

    final metaParts = <String>[];
    if (medical.genderLabel.isNotEmpty) metaParts.add(medical.genderLabel);
    if (medical.birthYear.trim().isNotEmpty) {
      final age = medical.ageYears;
      metaParts.add(age != null ? '${medical.birthYear} ($age tuổi)' : 'Sinh ${medical.birthYear}');
    }
    final bmi = medical.bmi;
    if (medical.heightCm != null && medical.weightKg != null) {
      final h = medical.heightCm!.round();
      final w = medical.weightKg!.round();
      final bmiStr = bmi != null ? ' · BMI ${bmi.toStringAsFixed(1)} (${medical.bmiCategoryLabel})' : '';
      metaParts.add('${h}cm · ${w}kg$bmiStr');
    }

    final criticalFlags = <({String label, IconData icon})>[];
    if (medical.hasSevereAllergy) {
      criticalFlags.add((label: 'Dị ứng nặng (Sốc phản vệ)', icon: Icons.warning_amber_rounded));
    }
    if (medical.carriesEpiPen) {
      criticalFlags.add((label: 'Có mang bút tiêm cấp cứu', icon: Icons.vaccines_rounded));
    }
    if (medical.hasHighRiskMedication) {
      criticalFlags.add((label: 'Đang dùng thuốc lưu ý cấp cứu', icon: Icons.medication_rounded));
    }
    if (medical.hasPacemaker) {
      criticalFlags.add((label: 'Có máy tạo nhịp tim', icon: Icons.monitor_heart_rounded));
    }
    if (medical.isPregnantOrNursing) {
      criticalFlags.add((label: 'Đang mang thai / cho con bú', icon: Icons.child_friendly_rounded));
    }

    final surfaceColor = isDark ? const Color(0xFF132238) : Colors.white;
    final borderColor = isDark
        ? const Color(0xFF38BDF8).withValues(alpha: 0.25)
        : const Color(0xFFE2E8F0);
    final primaryText = isDark ? AppDarkColors.textPrimary : AppColors.textPrimary;
    final secondaryText = isDark ? AppDarkColors.textSecondary : AppColors.textSecondary;

    return Container(
      key: const Key('medical_live_summary_card'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: borderColor, width: 1.2),
        boxShadow: isDark ? const [] : AppShadows.card,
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
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEF4444).withValues(alpha: isDark ? 0.2 : 0.1),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.local_hospital_rounded, size: 12, color: Color(0xFFEF4444)),
                          SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              'THẺ Y TẾ CẤP CỨU',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFFDC2626),
                                letterSpacing: 0.4,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      displayName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.h3.copyWith(
                        fontSize: 18,
                        color: primaryText,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      metaParts.isNotEmpty
                          ? metaParts.join(' · ')
                          : 'Bổ sung năm sinh, chiều cao & cân nặng để bác sĩ tính liều chuẩn',
                      style: TextStyle(
                        fontSize: 12,
                        color: secondaryText,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Container(
                constraints: const BoxConstraints(minWidth: 74),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: hasKnownBlood
                        ? const [Color(0xFFEF4444), Color(0xFFB91C1C)]
                        : const [Color(0xFF64748B), Color(0xFF475569)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'NHÓM MÁU',
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w700,
                        color: Colors.white70,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      bloodCode,
                      style: TextStyle(
                        fontSize: hasKnownBlood ? 22 : 13,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                      ),
                    ),
                    if (isRareBlood) ...[
                      const SizedBox(height: 2),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.22),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Text(
                          'MÁU HIẾM',
                          style: TextStyle(
                            fontSize: 8.5,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ] else if (medical.bloodTypeVerified && hasKnownBlood) ...[
                      const SizedBox(height: 2),
                      const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.verified_rounded, size: 11, color: Colors.white),
                          SizedBox(width: 2),
                          Text(
                            'Đã XN',
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),

          if (criticalFlags.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final flag in criticalFlags)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEF4444).withValues(alpha: isDark ? 0.2 : 0.1),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: const Color(0xFFEF4444).withValues(alpha: 0.4),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(flag.icon, size: 13, color: const Color(0xFFDC2626)),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            flag.label,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: isDark ? const Color(0xFFFCA5A5) : const Color(0xFFB91C1C),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],

          const SizedBox(height: 12),
          // Thanh hoàn thiện hồ sơ cấp cứu
          Row(
            children: [
              Expanded(
                child: Text(
                  'Độ đầy đủ hồ sơ cấp cứu: $percent%',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: primaryText,
                  ),
                ),
              ),
              Text(
                '$medicationCount loại thuốc',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF0D9488),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: percent / 100.0,
              minHeight: 6,
              backgroundColor: isDark ? AppDarkColors.border : const Color(0xFFE2E8F0),
              valueColor: AlwaysStoppedAnimation<Color>(
                percent >= 75 ? const Color(0xFF10B981) : const Color(0xFFF59E0B),
              ),
            ),
          ),
          if (missing.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              'Nên bổ sung thêm: ${missing.take(2).join(', ')}',
              style: TextStyle(fontSize: 11, color: secondaryText),
            ),
          ],

          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonalIcon(
                onPressed: onOpenLockscreenCard,
                icon: const Icon(Icons.qr_code_2_rounded, size: 17),
                label: const Text('Thẻ màn hình khóa & QR', style: TextStyle(fontSize: 12.5)),
              ),
              OutlinedButton.icon(
                onPressed: onOpenDrugSafety,
                icon: const Icon(Icons.verified_user_outlined, size: 17),
                label: const Text('Kiểm tra an toàn thuốc', style: TextStyle(fontSize: 12.5)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
