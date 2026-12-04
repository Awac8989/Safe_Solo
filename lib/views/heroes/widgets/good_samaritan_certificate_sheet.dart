import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/widgets/top_toast.dart';

/// Nhóm 31: Chứng nhận Nghĩa hiệp Good Samaritan có chữ ký số HMAC-SHA256 & QR kiểm chứng
/// Dẫn chiếu Điều 87 Luật Khám bệnh, chữa bệnh 2023 & Điều 23 Bộ luật Hình sự 2015.
class GoodSamaritanCertificateSheet extends StatelessWidget {
  const GoodSamaritanCertificateSheet({
    super.key,
    required this.certificate,
  });

  final Map<String, dynamic> certificate;

  static Future<void> show(BuildContext context, Map<String, dynamic> certificate) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => GoodSamaritanCertificateSheet(certificate: certificate),
    );
  }

  @override
  Widget build(BuildContext context) {
    final code = certificate['certificateCode']?.toString() ?? 'GS-VERIFIED';
    final sig = certificate['signatureHash']?.toString() ?? '';
    final legalBasis = certificate['legalBasis']?.toString() ??
        'Điều 87 Luật Khám bệnh, chữa bệnh 2023 & Điều 23 Bộ luật Hình sự 2015';
    final heroMap = certificate['hero'] is Map ? Map<String, dynamic>.from(certificate['hero'] as Map) : {};
    final heroName = heroMap['fullName']?.toString() ?? 'Hiệp sĩ SafeSolo';
    final role = heroMap['responderRole']?.toString() ?? 'PRIMARY_RESPONDER';
    final area = certificate['approxArea']?.toString() ?? 'Khu vực ứng cứu';
    final incidentType = certificate['incidentType']?.toString() ?? 'SOS';
    final valid = certificate['signatureValid'] != false;

    return Container(
      key: const Key('good_samaritan_certificate_sheet'),
      decoration: const BoxDecoration(
        color: Color(0xFF0B1329),
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.fromLTRB(20, 14, 20, 24 + MediaQuery.of(context).padding.bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 44,
              height: 4,
              decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFF10B981).withValues(alpha: 0.16),
                border: Border.all(color: const Color(0xFF10B981), width: 1.8),
              ),
              child: const Icon(Icons.verified_user_rounded, color: Color(0xFF34D399), size: 34),
            ),
            const SizedBox(height: 12),
            const Text(
              'CHỨNG NHẬN NGHĨA HIỆP GOOD SAMARITAN',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900, letterSpacing: 0.4),
            ),
            const SizedBox(height: 4),
            Text(
              valid ? '✓ Chữ ký số HMAC-SHA256 hợp lệ · Bảo hộ pháp lý' : 'Chứng nhận ghi nhận nhiệm vụ',
              style: const TextStyle(color: Color(0xFF34D399), fontSize: 12, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF111C2E),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFF1E3A5F)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _infoRow('Mã chứng nhận', code),
                  _infoRow('Hiệp sĩ thực hiện', heroName),
                  _infoRow('Vai trò ứng cứu', role),
                  _infoRow('Loại sự cố', incidentType),
                  _infoRow('Khu vực (đã ẩn PII)', area),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF064E3B).withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.45)),
                    ),
                    child: Text(
                      '⚖️ Căn cứ pháp lý: $legalBasis',
                      style: const TextStyle(color: Color(0xFFD1FAE5), fontSize: 11.5, height: 1.4),
                    ),
                  ),
                  if (sig.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Center(
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: QrImageView(
                          data: 'SAFESOLO-GS|$code|${sig.substring(0, sig.length > 24 ? 24 : sig.length)}',
                          size: 110,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'HMAC-SHA256: ${sig.length > 32 ? "${sig.substring(0, 32)}..." : sig}',
                      style: const TextStyle(color: Color(0xFF64748B), fontSize: 10, fontFamily: 'monospace'),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF34D399),
                      side: const BorderSide(color: Color(0xFF10B981)),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: '$code | $sig'));
                      if (context.mounted) {
                        TopToast.show(context, message: 'Đã sao chép mã chứng nhận pháp lý.', icon: Icons.copy_rounded);
                      }
                    },
                    icon: const Icon(Icons.copy_rounded, size: 16),
                    label: const Text('Sao chép mã', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Hoàn tất', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 125,
            child: Text(label, style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12)),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}
