import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../services/watch_sync_manager.dart';
import '../../../services/wear_os_service.dart';

/// ============================================================================
/// NHÓM 34 — VICTIM LIVE RESCUE HUD + THẺ Y TẾ I.C.E QR CẤP CỨU 115
/// Cho phép nạn nhân theo dõi Hiệp sĩ / Xe 115 trực tiếp và cho nhân viên 115
/// quét mã QR Y tế I.C.E ngay trên cổ tay nạn nhân bất tỉnh mà KHÔNG tắt SOS!
/// ============================================================================

class WatchVictimRescueHudOverlay extends StatelessWidget {
  const WatchVictimRescueHudOverlay({
    super.key,
    required this.side,
    required this.hPad,
    required this.rescueHud,
    required this.tocAckMessage,
    required this.onOpenMedicalIce,
    required this.onCancelSafe,
  });

  final double side;
  final double hPad;
  final Map<String, dynamic>? rescueHud;
  final String? tocAckMessage;
  final VoidCallback onOpenMedicalIce;
  final VoidCallback onCancelSafe;

  @override
  Widget build(BuildContext context) {
    final isCompact = side < 240;
    final wear = WearOsService.instance;
    final status = rescueHud?['status']?.toString().toUpperCase() ?? '';
    final heroName = rescueHud?['heroName']?.toString();
    final distanceM = (rescueHud?['distanceMeters'] as num?)?.round();
    final etaMin = (rescueHud?['etaMinutes'] as num?)?.round();
    final handshake = rescueHud?['handshakeCode']?.toString();
    final hospital = rescueHud?['recommendedHospital']?.toString();
    final guardianAckStatus = (rescueHud?['guardianAckStatus'] ?? '').toString().toUpperCase();
    final latestGuardianName = (rescueHud?['latestGuardianName'] ?? '').toString().trim();
    final escalationStep = (rescueHud?['guardianEscalationStep'] as num?)?.toInt() ?? 1;

    String? guardianHudPill;
    Color guardianPillBg = const Color(0xFF065F46);
    if (guardianAckStatus == 'ACK_CALLING') {
      guardianHudPill = latestGuardianName.isNotEmpty
          ? '✓ $latestGuardianName đang gọi'
          : '✓ Người thân đang gọi';
      guardianPillBg = const Color(0xFF0369A1);
    } else if (guardianAckStatus == 'ACK_EN_ROUTE') {
      guardianHudPill = latestGuardianName.isNotEmpty
          ? '✓ $latestGuardianName đang tới'
          : '✓ Người thân đang tới';
      guardianPillBg = const Color(0xFF065F46);
    } else if (guardianAckStatus == 'ACK_NEED_115') {
      guardianHudPill = '🚑 Người thân đã báo 115';
      guardianPillBg = const Color(0xFF9A3412);
    } else if (guardianAckStatus == 'ACK_SAFE') {
      guardianHudPill = '✓ Người thân đã xác nhận';
      guardianPillBg = const Color(0xFF065F46);
    } else if (escalationStep > 1) {
      guardianHudPill = 'Đang nhắc người thân (L$escalationStep/3)';
      guardianPillBg = const Color(0xFF92400E);
    }

    String headline = 'ĐÃ PHÁT TÍN HIỆU SOS';
    String subline = tocAckMessage ??
        'Đang gửi tọa độ & sinh tồn (${wear.heartRate > 0 ? '${wear.heartRate} BPM' : 'chờ PPG'}) tới người thân & 115.';
    Color bg = const Color(0xFF7F1D1D);

    if (status == 'ESCALATED_115') {
      headline = 'XE 115 ĐANG TIẾP CẬN';
      subline = hospital != null && hospital.isNotEmpty
          ? 'Đã kết nối $hospital · Người thân đang theo dõi'
          : (rescueHud?['message']?.toString() ?? 'Đã kết nối Cấp cứu 115 tự động!');
      bg = const Color(0xFF7C2D12);
    } else if (status == 'ON_SCENE') {
      headline = 'HIỆP SĨ ĐÃ CÓ MẶT!';
      subline = heroName != null && heroName.isNotEmpty
          ? '$heroName (KYC ✓) đã tới hiện trường'
          : 'Hiệp sĩ đã tới hiện trường hỗ trợ bạn';
      bg = const Color(0xFF064E3B);
    } else if (status == 'EN_ROUTE' && heroName != null && heroName.isNotEmpty) {
      headline = 'HIỆP SĨ ĐANG TỚI!';
      final distTxt = distanceM != null ? '$distanceM m' : 'đang di chuyển';
      final etaTxt = etaMin != null ? ' · ~$etaMin p' : '';
      subline = '$heroName (KYC ✓) · $distTxt$etaTxt';
      bg = const Color(0xFF1E3A8A);
    }

    return Container(
      key: const Key('watch_victim_rescue_hud_overlay'),
      color: bg,
      padding: EdgeInsets.symmetric(horizontal: hPad + 4, vertical: isCompact ? 18 : side * 0.11),
      child: Center(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                status == 'ON_SCENE' ? Icons.verified_user_rounded : Icons.emergency_share,
                color: Colors.white,
                size: isCompact ? 22 : 28,
              ),
              const SizedBox(height: 3),
              Text(
                headline,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: isCompact ? 12 : 13.5,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                subline,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: const Color(0xFFFEE2E2), fontSize: isCompact ? 10.5 : 11.5),
              ),
              if (handshake != null && handshake.isNotEmpty) ...[
                const SizedBox(height: 5),
                Container(
                  key: const Key('watch_rescue_handshake_code'),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.black38,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFF38BDF8)),
                  ),
                  child: Text(
                    'MÃ XÁC THỰC: $handshake',
                    style: TextStyle(
                      color: const Color(0xFF7DD3FC),
                      fontSize: isCompact ? 10.5 : 12,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.2,
                    ),
                  ),
                ),
              ],
              if (guardianHudPill != null) ...[
                const SizedBox(height: 5),
                Container(
                  key: const Key('watch_rescue_guardian_ack_pill'),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: guardianPillBg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.white38),
                  ),
                  child: Text(
                    guardianHudPill,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: isCompact ? 10.5 : 11.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 6),
              // Nút mở Hồ sơ Y tế I.C.E & Mã QR ngay trên màn hình SOS (KHÔNG hủy SOS!)
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  key: const Key('watch_sos_open_ice_qr_btn'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    backgroundColor: Colors.black26,
                    side: const BorderSide(color: Colors.white70),
                    minimumSize: Size(44, isCompact ? 34 : 38),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                  ),
                  onPressed: onOpenMedicalIce,
                  icon: Icon(Icons.qr_code_2_rounded, size: isCompact ? 15 : 17),
                  label: Text(
                    'Thẻ Y tế I.C.E (115)',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: isCompact ? 10.5 : 11.5, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              const SizedBox(height: 5),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF059669),
                    foregroundColor: Colors.white,
                    minimumSize: Size(44, isCompact ? 34 : 42),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                  ),
                  onPressed: onCancelSafe,
                  child: Text(
                    'ĐÃ AN TOÀN',
                    style: TextStyle(fontSize: isCompact ? 11.5 : 12.5, fontWeight: FontWeight.w900),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Thẻ Y tế I.C.E đầy đủ + Mã QR Offline cho Đội Cấp cứu 115 quét trên cổ tay
class WatchMedicalIceQrOverlay extends StatelessWidget {
  const WatchMedicalIceQrOverlay({
    super.key,
    required this.side,
    required this.hPad,
    required this.onClose,
  });

  final double side;
  final double hPad;
  final VoidCallback onClose;

  String _buildIceQrPayload(WatchSyncManager sync) {
    final buf = StringBuffer('SAFESOLO MEDICAL I.C.E\n');
    if (sync.medicalFullName.isNotEmpty) buf.writeln('Ho ten: ${sync.medicalFullName}');
    if (sync.medicalBirthYear.isNotEmpty) buf.writeln('Nam sinh: ${sync.medicalBirthYear}');
    if (sync.medicalBloodType.isNotEmpty) buf.writeln('Nhom mau: ${sync.medicalBloodType}');
    if (sync.medicalAllergies.isNotEmpty) buf.writeln('DI UNG: ${sync.medicalAllergies}');
    if (sync.medicalConditions.isNotEmpty) buf.writeln('Benh nen: ${sync.medicalConditions}');
    if (sync.medicalMedications.isNotEmpty) buf.writeln('Thuoc: ${sync.medicalMedications}');
    if (sync.medicalEmergencyPhone.isNotEmpty) {
      buf.writeln('Lien he khan: ${sync.medicalEmergencyName} ${sync.medicalEmergencyPhone}'.trim());
    }
    if (sync.medicalInsuranceNumber.isNotEmpty) {
      buf.writeln('BHYT: ${sync.medicalInsuranceProvider} ${sync.medicalInsuranceNumber}'.trim());
    }
    return buf.toString().trim();
  }

  @override
  Widget build(BuildContext context) {
    final sync = WatchSyncManager.instance;
    final isCompact = side < 240;
    final qrSize = math.min(118.0, side * 0.44);
    final hasAny = sync.medicalFullName.isNotEmpty ||
        sync.medicalBloodType.isNotEmpty ||
        sync.medicalAllergies.isNotEmpty ||
        sync.medicalEmergencyPhone.isNotEmpty;

    return Container(
      key: const Key('watch_medical_ice_qr_overlay'),
      color: const Color(0xFF090D16),
      padding: EdgeInsets.symmetric(horizontal: hPad + 4, vertical: isCompact ? 18 : 22),
      child: Center(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.medical_information_rounded, color: Color(0xFFF87171), size: 15),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      'THẺ Y TẾ I.C.E · 115',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: const Color(0xFFF87171),
                        fontSize: isCompact ? 10 : 11.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              if (sync.medicalBloodType.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFFDC2626),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    'NHÓM MÁU: ${sync.medicalBloodType}',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: isCompact ? 11.5 : 13,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              const SizedBox(height: 5),
              if (hasAny) ...[
                Container(
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: QrImageView(
                    data: _buildIceQrPayload(sync),
                    size: qrSize,
                    backgroundColor: Colors.white,
                  ),
                ),
                const SizedBox(height: 5),
                if (sync.medicalFullName.isNotEmpty)
                  Text(
                    '${sync.medicalFullName}${sync.medicalBirthYear.isNotEmpty ? ' (${sync.medicalBirthYear})' : ''}',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: isCompact ? 11 : 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                if (sync.medicalAllergies.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(top: 4),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFF7F1D1D),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '⚠ Dị ứng: ${sync.medicalAllergies}',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: const Color(0xFFFDE047),
                        fontSize: isCompact ? 10 : 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                if (sync.medicalConditions.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      'Bệnh nền: ${sync.medicalConditions}',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: const Color(0xFFCBD5E1), fontSize: isCompact ? 10 : 11),
                    ),
                  ),
                if (sync.medicalMedications.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      'Thuốc: ${sync.medicalMedications}',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: const Color(0xFF93C5FD), fontSize: isCompact ? 10 : 11),
                    ),
                  ),
                if (sync.medicalEmergencyPhone.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      'ICE: ${sync.medicalEmergencyName.isNotEmpty ? '${sync.medicalEmergencyName} · ' : ''}${sync.medicalEmergencyPhone}',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: const Color(0xFF34D399),
                        fontSize: isCompact ? 10.5 : 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
              ] else
                const Text(
                  'Chưa đồng bộ hồ sơ y tế từ điện thoại SafeSolo.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
                ),
              const SizedBox(height: 6),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF334155),
                  foregroundColor: Colors.white,
                  minimumSize: const Size(84, 34),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                ),
                onPressed: onClose,
                child: const Text('Đóng', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
