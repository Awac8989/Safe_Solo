import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/providers/app_provider.dart';
import '../../../core/widgets/top_toast.dart';
import '../../../services/api_service.dart';
import '../../../services/watch_sync_manager.dart';

/// ============================================================================
/// NHÓM 35 — ĐÁNH GIÁ CHUYÊN MÔN 360° (4 TIÊU CHÍ) & THẺ XÁC THỰC QR HANDSHAKE
/// ============================================================================

class Hero360EvaluationSheet extends StatefulWidget {
  const Hero360EvaluationSheet({
    super.key,
    required this.incidentId,
    required this.heroId,
    required this.heroName,
  });

  final String incidentId;
  final String heroId;
  final String heroName;

  static Future<bool?> show(
    BuildContext context, {
    required String incidentId,
    required String heroId,
    required String heroName,
  }) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => Hero360EvaluationSheet(
        incidentId: incidentId,
        heroId: heroId,
        heroName: heroName,
      ),
    );
  }

  @override
  State<Hero360EvaluationSheet> createState() => _Hero360EvaluationSheetState();
}

class _Hero360EvaluationSheetState extends State<Hero360EvaluationSheet> {
  int _speed = 5;
  int _prof = 5;
  int _safety = 5;
  int _comm = 5;
  final Set<String> _selectedTags = {'Sơ cứu chuẩn xác'};
  final TextEditingController _commentCtrl = TextEditingController();
  bool _submitting = false;

  static const _praiseTags = [
    'Sơ cứu chuẩn xác',
    'Tiếp cận rất nhanh',
    'Giữ bình tĩnh tốt',
    'Tôn trọng riêng tư',
    'Xác thực QR minh bạch',
  ];

  @override
  void dispose() {
    _commentCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      final userId = context.read<AppProvider>().user?.id ?? 'demo-victim';
      if (!WatchSyncManager.kIsTesting) {
        await ApiService.instance.submitVictim360Evaluation(
          userId: userId,
          incidentId: widget.incidentId,
          heroId: widget.heroId,
          responseSpeed: _speed,
          professionalism: _prof,
          safetyAndRespect: _safety,
          communication: _comm,
          tags: _selectedTags.toList(),
          comment: _commentCtrl.text.trim(),
        );
      }
      if (!mounted) return;
      TopToast.show(
        context,
        message: 'Đã gửi đánh giá 360° cho ${widget.heroName}! Cảm ơn bạn đã góp phần giữ mạng lưới minh bạch.',
        icon: Icons.verified_rounded,
      );
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        TopToast.show(context, message: 'Lỗi gửi đánh giá 360°: $e', icon: Icons.error_outline_rounded);
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF0F172A) : Colors.white;
    final fg = isDark ? Colors.white : const Color(0xFF0F172A);
    final muted = isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569);

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        key: const Key('hero_360_evaluation_sheet'),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: EdgeInsets.fromLTRB(18, 12, 18, 18 + MediaQuery.of(context).padding.bottom),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: muted.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Đánh giá Chuyên môn 360° · ${widget.heroName}',
                style: TextStyle(color: fg, fontSize: 15.5, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 4),
              Text(
                'Điểm đánh giá của bạn (35%) kết hợp với Telemetry SLA (30%), TOC (20%) & Đồng đội (15%) để thăng bậc và phát hiện vi phạm.',
                style: TextStyle(color: muted, fontSize: 11.5, height: 1.3),
              ),
              const SizedBox(height: 12),
              _starRow('1. Tốc độ tiếp cận & đúng hẹn', _speed, (v) => setState(() => _speed = v), fg),
              _starRow('2. Kỹ năng sơ cứu & chuyên môn', _prof, (v) => setState(() => _prof = v), fg),
              _starRow('3. An toàn, chuẩn mực & tôn trọng riêng tư', _safety, (v) => setState(() => _safety = v), fg),
              _starRow('4. Giao tiếp trấn an rõ ràng', _comm, (v) => setState(() => _comm = v), fg),
              if (_safety <= 2)
                Container(
                  margin: const EdgeInsets.only(top: 6),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEF4444).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Text(
                    '⚠️ Điểm An toàn ≤ 2★ sẽ tự động mở cờ kiểm tra bảo vệ nạn nhân trên trung tâm TOC.',
                    style: TextStyle(color: Color(0xFFEF4444), fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: _praiseTags
                    .map(
                      (tag) => FilterChip(
                        label: Text(tag, style: const TextStyle(fontSize: 11.5)),
                        selected: _selectedTags.contains(tag),
                        onSelected: (sel) => setState(() {
                          if (sel) {
                            _selectedTags.add(tag);
                          } else {
                            _selectedTags.remove(tag);
                          }
                        }),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _commentCtrl,
                maxLines: 2,
                style: TextStyle(color: fg, fontSize: 12.5),
                decoration: InputDecoration(
                  hintText: 'Gửi lời cảm ơn hoặc góp ý chuyên môn (không bắt buộc)...',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                key: const Key('hero_360_submit_btn'),
                onPressed: _submitting ? null : _submit,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF10B981),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                icon: const Icon(Icons.verified_rounded, size: 18),
                label: Text(_submitting ? 'Đang ghi nhận 360°...' : 'Gửi Đánh giá Chuyên môn 360°'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _starRow(String label, int value, ValueChanged<int> onChanged, Color fg) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w700)),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: List.generate(5, (i) {
              final star = i + 1;
              return InkWell(
                onTap: () => onChanged(star),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Icon(
                    star <= value ? Icons.star_rounded : Icons.star_border_rounded,
                    color: const Color(0xFFF59E0B),
                    size: 22,
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }
}

/// Thẻ Xác thực Danh tính 2 Chiều bằng Ephemeral QR HMAC (Chống Kẻ gian Giả danh Hiệp sĩ)
class HeroEphemeralHandshakeQrCard extends StatelessWidget {
  const HeroEphemeralHandshakeQrCard({
    super.key,
    required this.heroName,
    required this.heroTrackLabel,
    required this.handshakeCode,
    required this.qrToken,
  });

  final String heroName;
  final String heroTrackLabel;
  final String handshakeCode;
  final String qrToken;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('hero_ephemeral_qr_handshake_card'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF0A1628),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.6)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
            ),
            child: QrImageView(
              data: qrToken,
              size: 76,
              version: QrVersions.auto,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '🛡️ THẺ XÁC THỰC HIỆP SĨ (QR HMAC)',
                  style: TextStyle(color: Color(0xFF34D399), fontSize: 10.5, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 3),
                Text(
                  heroName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w900),
                ),
                Text(
                  heroTrackLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
                ),
                const SizedBox(height: 4),
                Text(
                  'PIN 2 chiều: $handshakeCode · TTL 20p',
                  style: const TextStyle(color: Color(0xFFFDE047), fontSize: 11.5, fontWeight: FontWeight.w800),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
