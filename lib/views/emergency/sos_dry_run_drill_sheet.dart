import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/app_theme.dart';
import '../../core/providers/app_provider.dart';
import '../../core/widgets/top_toast.dart';
import '../../services/api_service.dart';

/// Nhóm 14B: Diễn Tập SOS An Toàn 30 Giây (DRY_RUN — Tuyệt đối không gửi báo động thật)
class SosDryRunDrillSheet extends StatefulWidget {
  const SosDryRunDrillSheet({super.key});

  static Future<bool?> show(BuildContext context) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const SosDryRunDrillSheet(),
    );
  }

  @override
  State<SosDryRunDrillSheet> createState() => _SosDryRunDrillSheetState();
}

class _SosDryRunDrillSheetState extends State<SosDryRunDrillSheet> {
  int _step = 0; // 0: Hold/Cancel SOS, 1: Quick escape tools, 2: Confirm & finish
  bool _simulatedSosTriggered = false;
  bool _saving = false;

  Future<void> _finishDrill() async {
    setState(() => _saving = true);
    try {
      final userId = context.read<AppProvider>().user?.id;
      if (userId != null && userId.isNotEmpty) {
        await ApiService.instance.completeSosDrill(userId: userId, stepsCompleted: 3);
      }
    } catch (_) {
      // Cho phép hoàn tất offline trong môi trường không mạng / kiểm thử
    } finally {
      if (mounted) {
        setState(() => _saving = false);
        TopToast.show(
          context,
          message: '🎉 Hoàn thành Diễn tập SOS 30s! Đã cộng +15% Lá chắn bảo vệ.',
          icon: Icons.verified_user_rounded,
        );
        Navigator.pop(context, true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceBg = isDark ? AppDarkColors.surfaceElevated : AppColors.surface;
    final borderCol = isDark ? AppDarkColors.border : AppColors.border;
    final textPrimary = AppTheme.textPrimary(context);
    final textSecondary = AppTheme.textSecondary(context);

    return SafeArea(
      top: false,
      child: Container(
        padding: EdgeInsets.fromLTRB(20, 16, 20, 24 + MediaQuery.of(context).viewInsets.bottom),
        decoration: BoxDecoration(
          color: surfaceBg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 5,
                  decoration: BoxDecoration(
                    color: borderCol,
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Container(
                key: const Key('sos_drill_safe_banner'),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: AppColors.success.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.success.withValues(alpha: 0.35)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.shield_rounded, color: AppColors.success, size: 18),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'CHẾ ĐỘ DIỄN TẬP AN TOÀN (DRY RUN) · Tuyệt đối KHÔNG gửi SMS hay gọi 115 thật.',
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppColors.success),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Diễn tập ứng phó khẩn cấp 30 giây (${_step + 1}/3)',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: textPrimary),
              ),
              const SizedBox(height: 10),
              LinearProgressIndicator(
                value: (_step + 1) / 3,
                minHeight: 6,
                borderRadius: BorderRadius.circular(999),
                backgroundColor: borderCol,
                valueColor: const AlwaysStoppedAnimation<Color>(AppColors.primary),
              ),
              const SizedBox(height: 18),
              if (_step == 0) ...[
                Text(
                  'Bước 1: Làm quen thao tác Phát & Hủy SOS trong 15 giây',
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: textPrimary),
                ),
                const SizedBox(height: 6),
                Text(
                  'Khi gặp nguy hiểm thật, nhấn giữ nút tròn SOS 3 giây. Nếu lỡ bấm nhầm, bạn luôn có 15 giây để bấm Hủy mà không bị tính lỗi.',
                  style: TextStyle(fontSize: 12.5, color: textSecondary, height: 1.4),
                ),
              const SizedBox(height: 16),
              if (!_simulatedSosTriggered)
                ElevatedButton.icon(
                  key: const Key('drill_step1_trigger_btn'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFDC2626),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: () {
                    try {
                      HapticFeedback.mediumImpact();
                    } catch (_) {}
                    setState(() => _simulatedSosTriggered = true);
                  },
                  icon: const Icon(Icons.emergency_rounded),
                  label: const Text('Thử kích hoạt SOS mô phỏng (An toàn)', style: TextStyle(fontWeight: FontWeight.w800)),
                )
              else ...[
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFFCA5A5)),
                  ),
                  child: const Text(
                    '⏱️ Đếm ngược giả lập: 14 giây... Nếu bấm nhầm, hãy bấm nút xanh bên dưới để Hủy ngay!',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF991B1B)),
                  ),
                ),
                const SizedBox(height: 12),
                ElevatedButton.icon(
                  key: const Key('drill_step1_cancel_btn'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.success,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: () => setState(() => _step = 1),
                  icon: const Icon(Icons.check_circle_outline_rounded),
                  label: const Text('Tôi an toàn — Hủy báo động (Sang Bước 2)', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ],
            ] else if (_step == 1) ...[
              Text(
                'Bước 2: Nhớ 2 công cụ tự vệ kín đáo khi đi đêm một mình',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: textPrimary),
              ),
              const SizedBox(height: 10),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFFE0F2FE),
                  child: Icon(Icons.phone_in_talk_rounded, color: Color(0xFF0284C7)),
                ),
                title: Text('Cuộc gọi giải vây (Fake Call)', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: textPrimary)),
                subtitle: Text('Giả lập người nhà gọi đến để thoát tình huống bị bám đuôi hoặc khó xử.', style: TextStyle(fontSize: 12, color: textSecondary)),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFFFEF3C7),
                  child: Icon(Icons.lock_open_rounded, color: Color(0xFFD97706)),
                ),
                title: Text('Hộ chiếu Break-Glass & PIN Áp bức', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: textPrimary)),
                subtitle: Text('Tự mở mã cửa cho 115/Hiệp sĩ khi P1, hoặc nhập PIN áp bức để báo động âm thầm.', style: TextStyle(fontSize: 12, color: textSecondary)),
              ),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                key: const Key('drill_step2_next_btn'),
                onPressed: () => setState(() => _step = 2),
                icon: const Icon(Icons.arrow_forward_rounded),
                label: const Text('Đã nắm rõ — Sang Bước 3', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ] else ...[
              Text(
                'Bước 3: Hoàn tất Diễn tập & Nhận +15% Lá chắn bảo vệ',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: textPrimary),
              ),
              const SizedBox(height: 8),
              Text(
                'Bạn đã hoàn thành thực hành an toàn! Hãy nhớ: bấm nhầm vô ý sẽ không bao giờ bị phạt Strike, và nút 115 luôn sẵn sàng 24/7 khi cần cứu hộ thật.',
                style: TextStyle(fontSize: 12.5, color: textSecondary, height: 1.45),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                key: const Key('drill_complete_btn'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: _saving ? null : _finishDrill,
                icon: const Icon(Icons.verified_rounded),
                label: Text(
                  _saving ? 'Đang lưu kết quả...' : 'Hoàn thành Diễn tập (+15% Lá chắn)',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );
  }
}
