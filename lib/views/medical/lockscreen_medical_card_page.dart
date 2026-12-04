import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_theme.dart';
import '../../core/providers/app_provider.dart';
import '../../core/widgets/top_toast.dart';
import '../../services/blood_type_guide.dart';
import '../../services/native_alarm_bridge.dart';
import '../../services/watch_sync_manager.dart';

/// ============================================================================
/// SAFESOLO — THẺ Y TẾ CẤP CỨU MÀN HÌNH KHÓA & MÃ QR 115
/// Giúp bác sĩ 115 và người cứu hộ đọc nhanh thông tin sinh tử không cần mở khóa.
/// ============================================================================

class LockscreenMedicalCardPage extends StatefulWidget {
  const LockscreenMedicalCardPage({super.key});

  @override
  State<LockscreenMedicalCardPage> createState() => _LockscreenMedicalCardPageState();
}

class _LockscreenMedicalCardPageState extends State<LockscreenMedicalCardPage> {
  @override
  void initState() {
    super.initState();
    if (!WatchSyncManager.kIsTesting) {
      NativeAlarmBridge.instance.setEmergencyLockScreenMode(true);
    }
  }

  @override
  void dispose() {
    if (!WatchSyncManager.kIsTesting) {
      NativeAlarmBridge.instance.setEmergencyLockScreenMode(false);
    }
    super.dispose();
  }

  String _maskCitizenId(String raw) {
    final clean = raw.trim();
    if (clean.isEmpty) return 'Chưa cập nhật';
    if (clean.length <= 6) {
      return '***${clean.substring(clean.length > 2 ? clean.length - 2 : 0)}';
    }
    return '${clean.substring(0, 3)}***${clean.substring(clean.length - 4)}';
  }

  Future<void> _makeCall(BuildContext context, String phone) async {
    final cleanPhone = phone.replaceAll(RegExp(r'[^0-9+]'), '');
    if (cleanPhone.isEmpty) {
      TopToast.show(
        context,
        message: 'Chưa cập nhật số điện thoại liên hệ.',
        icon: Icons.error_outline_rounded,
      );
      return;
    }
    final uri = Uri(scheme: 'tel', path: cleanPhone);
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri);
      } else {
        if (!context.mounted) return;
        TopToast.show(
          context,
          message: 'Không thể mở trình quay số: $cleanPhone',
          icon: Icons.phone_disabled_rounded,
        );
      }
    } catch (e) {
      if (!context.mounted) return;
      TopToast.show(
        context,
        message: 'Lỗi quay số: $e',
        icon: Icons.error_outline_rounded,
      );
    }
  }

  String _buildQrMedicalPayload(MedicalId med, User? user) {
    final name = med.fullName.isNotEmpty
        ? med.fullName.toUpperCase()
        : (user?.name ?? 'NGƯỜI DÙNG SAFESOLO');
    final blood = BloodTypeGuide.displayCode(med.bloodType);
    final bloodNote = med.bloodTypeVerified ? '$blood (Đã xét nghiệm)' : blood;
    final allergy = med.allergies.isNotEmpty ? med.allergies : 'Không có';
    final condition = med.conditions.isNotEmpty ? med.conditions : 'Không có';
    final meds = med.medications.isNotEmpty ? med.medications : 'Không có';
    final icePhone = med.emergencyPhone.isNotEmpty
        ? med.emergencyPhone
        : (user?.emergencyContacts.isNotEmpty == true
            ? user!.emergencyContacts.first.phone
            : '115');

    final lines = <String>[
      'THẺ Y TẾ CẤP CỨU 115 — SAFESOLO',
      'HỌ TÊN: $name',
      if (med.genderLabel.isNotEmpty) 'GIỚI TÍNH: ${med.genderLabel}',
      'NĂM SINH: ${med.birthYear.isNotEmpty ? med.birthYear : "Chưa rõ"}',
      if (med.heightCm != null && med.weightKg != null)
        'THỂ TRẠNG: ${med.heightCm!.round()}cm / ${med.weightKg!.round()}kg',
      'NHÓM MÁU: $bloodNote',
      'DỊ ỨNG KHẨN CẤP: $allergy',
      if (med.carriesEpiPen) 'LƯU Ý: Có mang bút tiêm cấp cứu chống sốc',
      if (med.implants.isNotEmpty) 'THIẾT BỊ CẤY GHÉP: ${med.implants.join(", ")}',
      if (med.isPregnantOrNursing) 'ĐẶC BIỆT: Đang mang thai / cho con bú',
      'BỆNH NỀN: $condition',
      'THUỐC ĐANG DÙNG: $meds',
      'SĐT NGƯỜI THÂN KHẨN CẤP: $icePhone',
      if (med.preferredHospital.isNotEmpty) 'BỆNH VIỆN QUEN THUỘC: ${med.preferredHospital}',
      if (med.doctorName.isNotEmpty)
        'BÁC SĨ THEO DÕI: ${med.doctorName}${med.doctorPhone.isNotEmpty ? " (${med.doctorPhone})" : ""}',
      if (med.insuranceProvider.isNotEmpty || med.insuranceNumber.isNotEmpty)
        'BẢO HIỂM Y TẾ: ${med.insuranceProvider} ${med.insuranceNumber}'.trim(),
    ];
    return lines.join('\n');
  }

  void _copyEmergencyData(BuildContext context, String payload) {
    Clipboard.setData(ClipboardData(text: payload));
    TopToast.show(
      context,
      message: 'Đã sao chép toàn bộ hồ sơ y tế cấp cứu!',
      icon: Icons.copy_rounded,
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppProvider>();
    final med = app.medical;
    final user = app.user;

    final victimName = med.fullName.isNotEmpty
        ? med.fullName.toUpperCase()
        : (user?.name.toUpperCase() ?? 'NGƯỜI DÙNG SAFESOLO');
    final bloodDisplay = BloodTypeGuide.displayCode(med.bloodType);
    final isRareBlood = BloodTypeGuide.isRare(med.bloodType);
    final allergies = med.allergies.trim().isNotEmpty
        ? med.allergies.trim()
        : 'Không có ghi nhận dị ứng';
    final hasAllergyWarning =
        allergies.toLowerCase() != 'không có ghi nhận dị ứng' &&
            allergies.toLowerCase() != 'không có';
    final icePhone = med.emergencyPhone.trim().isNotEmpty
        ? med.emergencyPhone.trim()
        : (user?.emergencyContacts.isNotEmpty == true
            ? user!.emergencyContacts.first.phone
            : '');
    final iceGuardianName = user?.emergencyContacts.isNotEmpty == true
        ? user!.emergencyContacts.first.name
        : 'Người thân';

    final highRiskMeds = med.structuredMedications.where((m) => m.isHighRisk).toList();
    final qrPayload = _buildQrMedicalPayload(med, user);

    return Scaffold(
      backgroundColor: const Color(0xFF0F172A),
      appBar: AppBar(
        backgroundColor: const Color(0xFF1E293B),
        foregroundColor: Colors.white,
        iconTheme: const IconThemeData(color: Colors.white),
        elevation: 0,
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Color(0xFFEF4444),
              ),
              child: const Icon(Icons.medical_services_rounded, color: Colors.white, size: 16),
            ),
            const SizedBox(width: 8),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'THẺ Y TẾ CẤP CỨU 115',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.6,
                      color: Colors.white,
                    ),
                  ),
                  Text(
                    'Hiển thị nhanh cho bác sĩ & người cứu hộ',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10.5, color: Color(0xFF94A3B8)),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Sao chép Hồ sơ Y tế',
            icon: const Icon(Icons.copy_rounded, color: Colors.white70),
            onPressed: () => _copyEmergencyData(context, qrPayload),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
          children: [
            // KHỐI 1: THÔNG TIN ĐỊNH DANH & NHÓM MÁU
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF1E293B), Color(0xFF172554)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: const Color(0xFF38BDF8).withValues(alpha: 0.25),
                  width: 1.2,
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
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEF4444).withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: const Color(0xFFEF4444).withValues(alpha: 0.5),
                                ),
                              ),
                              child: const Text(
                                'HỒ SƠ CẤP CỨU KHẨN CẤP',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFFFCA5A5),
                                  letterSpacing: 0.4,
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              victimName,
                              style: const TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w900,
                                color: Colors.white,
                                letterSpacing: 0.4,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Năm sinh: ${med.birthYear.isNotEmpty ? med.birthYear : "Chưa cập nhật"}  •  CCCD: ${_maskCitizenId(med.citizenId)}',
                              key: const Key('lockscreen_masked_cccd_text'),
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF94A3B8),
                              ),
                            ),
                            if (med.genderLabel.isNotEmpty ||
                                (med.heightCm != null && med.weightKg != null)) ...[
                              const SizedBox(height: 4),
                              Text(
                                [
                                  if (med.genderLabel.isNotEmpty) med.genderLabel,
                                  if (med.heightCm != null) '${med.heightCm!.round()}cm',
                                  if (med.weightKg != null) '${med.weightKg!.round()}kg',
                                  if (med.bmi != null) 'BMI ${med.bmi!.toStringAsFixed(1)}',
                                ].join(' · '),
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFFCBD5E1),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
                        decoration: BoxDecoration(
                          color: bloodDisplay == 'Chưa rõ'
                              ? const Color(0xFF475569)
                              : const Color(0xFFEF4444),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Column(
                          children: [
                            const Icon(Icons.water_drop_rounded, color: Colors.white, size: 17),
                            const SizedBox(height: 2),
                            const Text(
                              'NHÓM MÁU',
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w700,
                                color: Colors.white70,
                              ),
                            ),
                            Text(
                              bloodDisplay,
                              style: TextStyle(
                                fontSize: bloodDisplay == 'Chưa rõ' ? 12 : 19,
                                fontWeight: FontWeight.w900,
                                color: Colors.white,
                              ),
                            ),
                            if (isRareBlood)
                              const Text(
                                'HIẾM',
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFFFEF08A),
                                ),
                              )
                            else if (med.bloodTypeVerified && bloodDisplay != 'Chưa rõ')
                              const Text(
                                '✓ Đã XN',
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (med.permanentAddress.isNotEmpty) ...[
                    const Divider(color: Colors.white12, height: 22),
                    Row(
                      children: [
                        const Icon(Icons.home_rounded, color: Color(0xFF94A3B8), size: 15),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            med.permanentAddress,
                            style: const TextStyle(fontSize: 11.5, color: Color(0xFFCBD5E1)),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),

            // KHỐI 2: NÚT GỌI CẤP CỨU NHANH
            Row(
              children: [
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => _makeCall(context, '115'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFEF4444),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.emergency_rounded, size: 17),
                        SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'GỌI 115',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton(
                    onPressed: icePhone.isNotEmpty ? () => _makeCall(context, icePhone) : null,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: Colors.white12,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.phone_in_talk_rounded, size: 17),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'GỌI $iceGuardianName',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // KHỐI 3: CẢNH BÁO ĐẶC BIỆT (DỊ ỨNG + THUỐC NGUY CƠ CAO + CẤY GHÉP)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: hasAllergyWarning
                    ? const Color(0xFFEF4444).withValues(alpha: 0.16)
                    : const Color(0xFF1E293B),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: hasAllergyWarning
                      ? const Color(0xFFEF4444).withValues(alpha: 0.6)
                      : Colors.white12,
                  width: hasAllergyWarning ? 1.5 : 1,
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    hasAllergyWarning
                        ? Icons.warning_amber_rounded
                        : Icons.check_circle_outline_rounded,
                    color: hasAllergyWarning
                        ? const Color(0xFFEF4444)
                        : const Color(0xFF10B981),
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          hasAllergyWarning
                              ? 'CẢNH BÁO DỊ ỨNG — KIỂM TRA TRƯỚC KHI TIÊM THUỐC'
                              : 'TIỀN SỬ DỊ ỨNG THUỐC & THỰC PHẨM',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: hasAllergyWarning
                                ? const Color(0xFFFCA5A5)
                                : const Color(0xFF94A3B8),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          allergies,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: hasAllergyWarning ? FontWeight.w800 : FontWeight.normal,
                            color: hasAllergyWarning ? Colors.white : const Color(0xFFCBD5E1),
                          ),
                        ),
                        if (med.carriesEpiPen) ...[
                          const SizedBox(height: 6),
                          const Text(
                            '• Người dùng có mang theo bút tiêm cấp cứu chống sốc trong túi/người.',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFFFDE047),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),

            if (highRiskMeds.isNotEmpty || med.implants.isNotEmpty || med.isPregnantOrNursing) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF59E0B).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.55)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.priority_high_rounded, size: 18, color: Color(0xFFFBBF24)),
                        SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'LƯU Ý ĐẶC BIỆT CHO BÁC SĨ CẤP CỨU',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFFFDE68A),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    for (final m in highRiskMeds)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          '• Đang dùng ${m.name} ${m.dosage}: ${m.highRiskReason}',
                          style: const TextStyle(fontSize: 12.5, color: Colors.white, height: 1.35),
                        ),
                      ),
                    if (med.implants.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          '• Thiết bị cấy ghép trong cơ thể: ${med.implants.join(', ')}',
                          style: const TextStyle(fontSize: 12.5, color: Colors.white, height: 1.35),
                        ),
                      ),
                    if (med.isPregnantOrNursing)
                      const Text(
                        '• Đang mang thai hoặc cho con bú — cần cân nhắc thuốc an toàn cho mẹ và bé.',
                        style: TextStyle(fontSize: 12.5, color: Colors.white, height: 1.35),
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 14),

            // KHỐI 4: BỆNH NỀN, THUỐC ĐANG DÙNG, BÁC SĨ & BẢO HIỂM
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF1E293B),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildInfoSection(
                    icon: Icons.healing_rounded,
                    title: 'BỆNH NỀN ĐANG ĐIỀU TRỊ',
                    content: med.conditions.isNotEmpty
                        ? med.conditions
                        : 'Không có ghi nhận bệnh mạn tính',
                  ),
                  const Divider(color: Colors.white12, height: 20),
                  _buildInfoSection(
                    icon: Icons.medication_rounded,
                    title: 'THUỐC ĐANG DÙNG HẰNG NGÀY',
                    content: med.medications.isNotEmpty
                        ? med.medications
                        : 'Không dùng thuốc thường xuyên',
                  ),
                  if (med.preferredHospital.isNotEmpty || med.doctorName.isNotEmpty) ...[
                    const Divider(color: Colors.white12, height: 20),
                    _buildInfoSection(
                      icon: Icons.local_hospital_rounded,
                      title: 'BỆNH VIỆN & BÁC SĨ THEO DÕI',
                      content: [
                        if (med.preferredHospital.isNotEmpty) med.preferredHospital,
                        if (med.doctorName.isNotEmpty)
                          'Bác sĩ ${med.doctorName}${med.doctorPhone.isNotEmpty ? " · ${med.doctorPhone}" : ""}',
                      ].join('\n'),
                    ),
                    if (med.doctorPhone.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () => _makeCall(context, med.doctorPhone),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF38BDF8),
                          side: const BorderSide(color: Color(0xFF38BDF8)),
                        ),
                        icon: const Icon(Icons.call_rounded, size: 16),
                        label: const Text('Gọi bác sĩ theo dõi'),
                      ),
                    ],
                  ],
                  if (med.insuranceProvider.isNotEmpty || med.insuranceNumber.isNotEmpty) ...[
                    const Divider(color: Colors.white12, height: 20),
                    _buildInfoSection(
                      icon: Icons.card_membership_rounded,
                      title: 'BẢO HIỂM Y TẾ / BẢO HIỂM SỨC KHỎE',
                      content:
                          '${med.insuranceProvider.isNotEmpty ? med.insuranceProvider : "BHYT"} · Số thẻ: ${med.insuranceNumber.isNotEmpty ? med.insuranceNumber : "Chưa nhập"}',
                    ),
                  ],
                  if (med.organDonor) ...[
                    const Divider(color: Colors.white12, height: 20),
                    _buildInfoSection(
                      icon: Icons.volunteer_activism_rounded,
                      title: 'NGUYỆN VỌNG HIẾN TẠNG',
                      content: 'Đã đăng ký nguyện vọng hiến mô, tạng nhân đạo',
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 18),

            // KHỐI 5: MÃ QR CẤP CỨU 115
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.qr_code_scanner_rounded,
                          color: Color(0xFF0F172A), size: 20),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          'QUÉT MÃ QR HỒ SƠ CẤP CỨU 115',
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.title.copyWith(
                            color: const Color(0xFF0F172A),
                            fontSize: 15,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Bác sĩ hoặc người cứu hộ dùng camera điện thoại quét mã này để đọc toàn bộ hồ sơ y tế không cần mật khẩu.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 11.5, color: Color(0xFF475569), height: 1.35),
                  ),
                  const SizedBox(height: 14),
                  Center(
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFE2E8F0), width: 2),
                      ),
                      child: QrImageView(
                        data: qrPayload,
                        size: 210,
                        backgroundColor: Colors.white,
                        version: QrVersions.auto,
                        gapless: false,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.shield_rounded, size: 14, color: Color(0xFF059669)),
                        SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'Thẻ Y tế Khẩn cấp • Bảo vệ thông tin cá nhân theo Nghị định 13/2023',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF059669),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // KHỐI 6: LIÊN KẾT NHANH MẠNG LƯỚI CẤP CỨU
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => Navigator.pushNamed(context, '/blood-relay'),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF881337).withValues(alpha: 0.3),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFEF4444).withValues(alpha: 0.5)),
                      ),
                      child: const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.bloodtype_rounded, color: Color(0xFFEF4444), size: 18),
                          SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'Hỗ trợ nhóm máu hiếm',
                              style: TextStyle(
                                  color: Colors.white, fontWeight: FontWeight.w800, fontSize: 11.5),
                              overflow: TextOverflow.ellipsis,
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
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => Navigator.pushNamed(context, '/safepoints-map'),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF064E3B).withValues(alpha: 0.3),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.5)),
                      ),
                      child: const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.flash_on_rounded, color: Color(0xFF10B981), size: 18),
                          SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'Máy sốc tim gần đây',
                              style: TextStyle(
                                  color: Colors.white, fontWeight: FontWeight.w800, fontSize: 11.5),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // KHỐI 7: CHIA SẺ HỒ SƠ CHO NGƯỜI THÂN
            OutlinedButton(
              onPressed: () => _copyEmergencyData(context, qrPayload),
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: Color(0xFF38BDF8), width: 1.5),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.share_rounded, color: Color(0xFF38BDF8), size: 18),
                  SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'SAO CHÉP HỒ SƠ GỬI CHO NGƯỜI THÂN',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 12.5,
                        color: Color(0xFF38BDF8),
                      ),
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

  Widget _buildInfoSection({
    required IconData icon,
    required String title,
    required String content,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 14, color: const Color(0xFF38BDF8)),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF94A3B8),
                  letterSpacing: 0.4,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          content,
          style: const TextStyle(
            fontSize: 13.5,
            color: Colors.white,
            fontWeight: FontWeight.w600,
            height: 1.4,
          ),
        ),
      ],
    );
  }
}
