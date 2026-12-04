import 'package:flutter/material.dart';

import '../../../core/app_theme.dart';
import '../../../services/blood_type_guide.dart';

/// Bộ chọn Nhóm máu chuyên nghiệp 8 nhóm ABO+Rh kèm tùy chọn Chưa rõ,
/// đánh dấu đã xét nghiệm và bảng tương thích truyền máu trực quan.
class BloodTypeSelectorCard extends StatelessWidget {
  const BloodTypeSelectorCard({
    super.key,
    required this.selectedBloodType,
    required this.isVerified,
    required this.onSelectBloodType,
    required this.onToggleVerified,
    required this.onOpenRareBloodNetwork,
  });

  final String selectedBloodType;
  final bool isVerified;
  final ValueChanged<String> onSelectBloodType;
  final ValueChanged<bool> onToggleVerified;
  final VoidCallback onOpenRareBloodNetwork;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final normalized = BloodTypeGuide.normalize(selectedBloodType);
    final info = BloodTypeGuide.infoOf(normalized);
    final primaryText = isDark ? AppDarkColors.textPrimary : AppColors.textPrimary;
    final secondaryText = isDark ? AppDarkColors.textSecondary : AppColors.textSecondary;

    return Container(
      key: const Key('medical_blood_type_card'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? AppDarkColors.card : AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? AppDarkColors.border : AppColors.border,
        ),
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
                  color: const Color(0xFFEF4444).withValues(alpha: isDark ? 0.2 : 0.12),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: const Icon(Icons.bloodtype_rounded, color: Color(0xFFEF4444), size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Nhóm máu của bạn',
                      style: AppTextStyles.title.copyWith(color: primaryText, fontSize: 15.5),
                    ),
                    Text(
                      'Chọn đúng nhóm máu hoặc chọn "Chưa rõ" nếu bạn chưa xét nghiệm',
                      style: TextStyle(fontSize: 11.5, color: secondaryText),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Lưới 8 nhóm máu ABO + Rh (4 cột x 2 hàng, tự co giãn không bao giờ tràn)
          LayoutBuilder(
            builder: (context, constraints) {
              const spacing = 8.0;
              final tileWidth = (constraints.maxWidth - spacing * 3) / 4;
              return Wrap(
                spacing: spacing,
                runSpacing: spacing,
                children: [
                  for (final code in BloodTypeGuide.standardTypes)
                    SizedBox(
                      width: tileWidth,
                      child: _BloodTypeTile(
                        code: code,
                        selected: normalized == code,
                        isRare: BloodTypeGuide.isRare(code),
                        isDark: isDark,
                        onTap: () => onSelectBloodType(code),
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 10),

          // Tùy chọn "Chưa rõ nhóm máu"
          InkWell(
            key: const Key('blood_type_unknown_chip'),
            onTap: () => onSelectBloodType(BloodTypeGuide.unknownCode),
            borderRadius: BorderRadius.circular(12),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: normalized == BloodTypeGuide.unknownCode
                    ? (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0))
                    : (isDark ? AppDarkColors.cardSoft : const Color(0xFFF8FAFC)),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: normalized == BloodTypeGuide.unknownCode
                      ? const Color(0xFF475569)
                      : (isDark ? AppDarkColors.border : AppColors.border),
                  width: normalized == BloodTypeGuide.unknownCode ? 1.5 : 1,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    normalized == BloodTypeGuide.unknownCode
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 18,
                    color: secondaryText,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Tôi chưa rõ nhóm máu (chưa đi xét nghiệm)',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: normalized == BloodTypeGuide.unknownCode
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: primaryText,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          if (info != null) ...[
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              value: isVerified,
              onChanged: onToggleVerified,
              title: Text(
                'Đã xét nghiệm xác nhận tại bệnh viện / cơ sở y tế',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: primaryText,
                ),
              ),
              subtitle: Text(
                'Giúp bác sĩ cấp cứu tin cậy hơn khi xem thẻ y tế của bạn',
                style: TextStyle(fontSize: 11.5, color: secondaryText),
              ),
            ),
            const SizedBox(height: 8),

            // Bảng tương thích truyền máu trực quan
            Container(
              key: const Key('medical_blood_compatibility_box'),
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: info.isRareInVietnam
                    ? const Color(0xFFFEF2F2).withValues(alpha: isDark ? 0.12 : 1.0)
                    : (isDark ? AppDarkColors.cardSoft : const Color(0xFFF8FAFC)),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: info.isRareInVietnam
                      ? const Color(0xFFEF4444).withValues(alpha: 0.45)
                      : (isDark ? AppDarkColors.border : const Color(0xFFE2E8F0)),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        info.isRareInVietnam
                            ? Icons.priority_high_rounded
                            : Icons.info_outline_rounded,
                        size: 16,
                        color: info.isRareInVietnam
                            ? const Color(0xFFDC2626)
                            : const Color(0xFF0284C7),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          info.shortHighlight,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: info.isRareInVietnam
                                ? (isDark ? const Color(0xFFFCA5A5) : const Color(0xFFB91C1C))
                                : primaryText,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _CompatibilityRow(
                    label: 'Có thể nhận máu từ:',
                    groups: info.canReceiveFrom,
                    accentColor: const Color(0xFF059669),
                    isDark: isDark,
                  ),
                  const SizedBox(height: 6),
                  _CompatibilityRow(
                    label: 'Có thể hiến máu cho:',
                    groups: info.canDonateTo,
                    accentColor: const Color(0xFF0284C7),
                    isDark: isDark,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    info.guidance,
                    style: TextStyle(fontSize: 11.5, color: secondaryText, height: 1.35),
                  ),
                  if (info.isRareInVietnam) ...[
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton(
                        key: const Key('medical_rare_blood_cta'),
                        onPressed: onOpenRareBloodNetwork,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFDC2626),
                          side: const BorderSide(color: Color(0xFFEF4444)),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.volunteer_activism_rounded, size: 17),
                            SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                'Mở mạng lưới hỗ trợ nhóm máu hiếm',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _BloodTypeTile extends StatelessWidget {
  const _BloodTypeTile({
    required this.code,
    required this.selected,
    required this.isRare,
    required this.isDark,
    required this.onTap,
  });

  final String code;
  final bool selected;
  final bool isRare;
  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bg = selected
        ? const Color(0xFFEF4444)
        : (isDark ? AppDarkColors.cardSoft : const Color(0xFFF8FAFC));
    final fg = selected
        ? Colors.white
        : (isDark ? AppDarkColors.textPrimary : AppColors.textPrimary);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: Key('blood_type_tile_$code'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? const Color(0xFFDC2626)
                  : (isRare
                      ? const Color(0xFFEF4444).withValues(alpha: 0.35)
                      : (isDark ? AppDarkColors.border : const Color(0xFFE2E8F0))),
              width: selected ? 1.8 : 1,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                code,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                  color: fg,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                isRare ? 'Hiếm' : 'Phổ biến',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w700,
                  color: selected
                      ? Colors.white.withValues(alpha: 0.9)
                      : (isRare
                          ? const Color(0xFFDC2626)
                          : (isDark ? AppDarkColors.textMuted : AppColors.textMuted)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CompatibilityRow extends StatelessWidget {
  const _CompatibilityRow({
    required this.label,
    required this.groups,
    required this.accentColor,
    required this.isDark,
  });

  final String label;
  final List<String> groups;
  final Color accentColor;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: isDark ? AppDarkColors.textPrimary : AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 5,
          runSpacing: 5,
          children: [
            for (final g in groups)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: isDark ? 0.2 : 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  g,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: isDark ? Colors.white : accentColor,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
