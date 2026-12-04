import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/providers/app_provider.dart';
import '../../../core/widgets/top_toast.dart';
import '../../../services/api_service.dart';
import '../../../services/watch_sync_manager.dart';
import '../../heroes/widgets/hero_360_evaluation_sheet.dart';

/// Nhóm 31: Bộ 3 Bottom Sheet bảo vệ Quyền Chủ động của Nạn nhân đối với Hiệp sĩ:
/// 1. Đổi Hiệp sĩ khác giữa chừng (KHÔNG cần hủy SOS)
/// 2. Báo cáo & Chặn vĩnh viễn Hiệp sĩ mất an toàn (tự động báo TOC & Auto-Quarantine)
/// 3. Đánh giá / Cảm ơn sau khi kết thúc cứu hộ

class RejectHeroSheet extends StatefulWidget {
  const RejectHeroSheet({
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
      builder: (_) => RejectHeroSheet(incidentId: incidentId, heroId: heroId, heroName: heroName),
    );
  }

  @override
  State<RejectHeroSheet> createState() => _RejectHeroSheetState();
}

class _RejectHeroSheetState extends State<RejectHeroSheet> {
  String _selectedReason = 'FEEL_UNSAFE';
  bool _submitting = false;

  static const _reasons = [
    ('FEEL_UNSAFE', 'Cảm thấy không an toàn / nghi ngờ danh tính'),
    ('WRONG_PERSON_MISMATCH', 'Người đến không đúng ảnh/thông tin Hiệp sĩ'),
    ('TOO_SLOW_ETA', 'Di chuyển quá lâu, cần người gần hơn'),
    ('NEED_MEDICAL_PRO', 'Cần nhân viên y tế chuyên môn cao hơn'),
  ];

  Future<void> _submit() async {
    if (_submitting) return;
    setState(() => _submitting = true);
    final userId = context.read<AppProvider>().user?.id;
    try {
      if (userId != null && userId.isNotEmpty && !WatchSyncManager.kIsTesting) {
        await ApiService.instance.rejectAssignedHero(
          userId: userId,
          incidentId: widget.incidentId,
          volunteerId: widget.heroId,
          reason: _selectedReason,
        );
      }
      if (!mounted) return;
      TopToast.show(
        context,
        message: 'Đã hủy ghép ${widget.heroName} và đang điều phối Hiệp sĩ khác gần bạn ngay!',
        icon: Icons.swap_horiz_rounded,
      );
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        TopToast.show(context, message: 'Lỗi đổi Hiệp sĩ: $e', icon: Icons.error_outline_rounded);
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      key: const Key('victim_reject_hero_sheet'),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + MediaQuery.of(context).padding.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(color: Colors.grey.withValues(alpha: 0.4), borderRadius: BorderRadius.circular(2)),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'Đổi Hiệp sĩ khác (Giữ nguyên SOS)',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w900,
              color: isDark ? Colors.white : const Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Hủy ghép ${widget.heroName} và điều phối ngay Hiệp sĩ gần nhất kế tiếp. Quyền đọc tọa độ & phòng chat của người cũ sẽ bị thu hồi lập tức.',
            style: TextStyle(fontSize: 12.5, color: isDark ? Colors.white60 : const Color(0xFF475569)),
          ),
          const SizedBox(height: 12),
          for (final item in _reasons)
            InkWell(
              onTap: () => setState(() => _selectedReason = item.$1),
              borderRadius: BorderRadius.circular(12),
              child: Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: _selectedReason == item.$1
                      ? const Color(0xFFF59E0B).withValues(alpha: 0.14)
                      : (isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC)),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: _selectedReason == item.$1
                        ? const Color(0xFFF59E0B)
                        : (isDark ? Colors.white12 : const Color(0xFFE2E8F0)),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      _selectedReason == item.$1 ? Icons.radio_button_checked : Icons.radio_button_off,
                      size: 18,
                      color: _selectedReason == item.$1 ? const Color(0xFFD97706) : Colors.grey,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        item.$2,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: isDark ? Colors.white : const Color(0xFF0F172A),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
          ElevatedButton.icon(
            key: const Key('victim_confirm_reject_hero_btn'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFD97706),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: _submitting ? null : _submit,
            icon: const Icon(Icons.swap_horiz_rounded),
            label: Text(_submitting ? 'Đang chuyển ca...' : 'Xác nhận đổi Hiệp sĩ ngay'),
          ),
        ],
      ),
    );
  }
}

class ReportHeroSheet extends StatefulWidget {
  const ReportHeroSheet({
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
      builder: (_) => ReportHeroSheet(incidentId: incidentId, heroId: heroId, heroName: heroName),
    );
  }

  @override
  State<ReportHeroSheet> createState() => _ReportHeroSheetState();
}

class _ReportHeroSheetState extends State<ReportHeroSheet> {
  String _severity = 'CRITICAL';
  String _reason = 'UNSAFE_BEHAVIOR';
  bool _blockHero = true;
  bool _submitting = false;
  final _notesCtrl = TextEditingController();

  @override
  void dispose() {
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    setState(() => _submitting = true);
    final userId = context.read<AppProvider>().user?.id;
    try {
      if (userId != null && userId.isNotEmpty && !WatchSyncManager.kIsTesting) {
        await ApiService.instance.reportUnsafeHero(
          userId: userId,
          incidentId: widget.incidentId,
          volunteerId: widget.heroId,
          reason: _reason,
          severity: _severity,
          notes: _notesCtrl.text.trim(),
          blockHero: _blockHero,
        );
      }
      if (!mounted) return;
      TopToast.show(
        context,
        message: 'Đã gửi báo cáo khẩn tới TOC và chặn vĩnh viễn ${widget.heroName}!',
        icon: Icons.gpp_bad_rounded,
      );
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        TopToast.show(context, message: 'Lỗi gửi báo cáo: $e', icon: Icons.error_outline_rounded);
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      key: const Key('victim_report_hero_sheet'),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        14,
        20,
        20 + MediaQuery.of(context).viewInsets.bottom + MediaQuery.of(context).padding.bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Row(
              children: [
                Icon(Icons.report_gmailerrorred_rounded, color: Color(0xFFDC2626)),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Báo cáo Hiệp sĩ mất an toàn',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Color(0xFFDC2626)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Báo cáo mức NGHIÊM TRỌNG sẽ lập tức tạm đình chỉ (Auto-Quarantine) tài khoản Hiệp sĩ ${widget.heroName} và chuyển thẳng lên bàn kiểm duyệt TOC.',
              style: TextStyle(fontSize: 12, color: isDark ? Colors.white70 : const Color(0xFF475569)),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                ChoiceChip(
                  label: const Text('🚨 Đe dọa / Xâm phạm (CRITICAL)'),
                  selected: _severity == 'CRITICAL',
                  onSelected: (_) => setState(() {
                    _severity = 'CRITICAL';
                    _reason = 'THREAT_OR_HARASSMENT';
                  }),
                ),
                ChoiceChip(
                  label: const Text('💸 Đòi tiền / Vi phạm đạo đức (HIGH)'),
                  selected: _severity == 'HIGH',
                  onSelected: (_) => setState(() {
                    _severity = 'HIGH';
                    _reason = 'DEMANDED_MONEY_OR_MISCONDUCT';
                  }),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _notesCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                hintText: 'Mô tả ngắn sự việc để TOC xử lý nhanh...',
                border: OutlineInputBorder(),
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Chặn vĩnh viễn không bao giờ ghép lại', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
              value: _blockHero,
              onChanged: (v) => setState(() => _blockHero = v),
            ),
            ElevatedButton.icon(
              key: const Key('victim_confirm_report_hero_btn'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: _submitting ? null : _submit,
              icon: const Icon(Icons.gpp_bad_rounded),
              label: Text(_submitting ? 'Đang gửi báo cáo...' : 'Gửi báo cáo & Tạm khóa Hiệp sĩ'),
            ),
          ],
        ),
      ),
    );
  }
}

class PostRescueReviewSheet extends StatefulWidget {
  const PostRescueReviewSheet({
    super.key,
    required this.incidentId,
    required this.heroId,
    required this.heroName,
  });

  final String incidentId;
  final String heroId;
  final String heroName;

  static Future<void> show(
    BuildContext context, {
    required String incidentId,
    required String heroId,
    required String heroName,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => PostRescueReviewSheet(
        incidentId: incidentId,
        heroId: heroId,
        heroName: heroName,
      ),
    );
  }

  @override
  State<PostRescueReviewSheet> createState() => _PostRescueReviewSheetState();
}

class _PostRescueReviewSheetState extends State<PostRescueReviewSheet> {
  int _stars = 5;
  final _commentCtrl = TextEditingController();
  bool _submitting = false;

  @override
  void dispose() {
    _commentCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    setState(() => _submitting = true);
    final userId = context.read<AppProvider>().user?.id;
    try {
      if (userId != null && userId.isNotEmpty && !WatchSyncManager.kIsTesting) {
        await ApiService.instance.rateRescueHero(
          userId: userId,
          incidentId: widget.incidentId,
          score: _stars,
          comment: _commentCtrl.text.trim(),
        );
      }
      if (!mounted) return;
      TopToast.show(context, message: 'Cảm ơn đánh giá của bạn dành cho ${widget.heroName}!', icon: Icons.favorite_rounded);
      Navigator.pop(context);
    } catch (_) {
      if (mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      key: const Key('victim_post_rescue_review_sheet'),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        16,
        20,
        20 + MediaQuery.of(context).viewInsets.bottom + MediaQuery.of(context).padding.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.verified_user_rounded, color: Color(0xFF10B981), size: 36),
          const SizedBox(height: 8),
          Text(
            'Mừng bạn đã an toàn! 💚',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: isDark ? Colors.white : const Color(0xFF0F172A)),
          ),
          const SizedBox(height: 4),
          Text(
            'Đánh giá chất lượng hỗ trợ của Hiệp sĩ ${widget.heroName} (hoặc báo cáo nếu có vấn đề an toàn).',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, color: isDark ? Colors.white70 : const Color(0xFF475569)),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(5, (i) {
              final starIdx = i + 1;
              return IconButton(
                onPressed: () => setState(() => _stars = starIdx),
                icon: Icon(
                  starIdx <= _stars ? Icons.star_rounded : Icons.star_border_rounded,
                  color: const Color(0xFFF59E0B),
                  size: 34,
                ),
              );
            }),
          ),
          TextField(
            controller: _commentCtrl,
            decoration: const InputDecoration(
              hintText: 'Gửi lời cảm ơn hoặc góp ý...',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: const Key('victim_open_360_eval_btn'),
              onPressed: () {
                Navigator.pop(context);
                Hero360EvaluationSheet.show(
                  context,
                  incidentId: widget.incidentId,
                  heroId: widget.heroId,
                  heroName: widget.heroName,
                );
              },
              icon: const Icon(Icons.verified_outlined, size: 17),
              label: const Text(
                'Đánh giá Chuyên môn 360° (4 tiêu chí)',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              TextButton.icon(
                onPressed: () {
                  Navigator.pop(context);
                  ReportHeroSheet.show(
                    context,
                    incidentId: widget.incidentId,
                    heroId: widget.heroId,
                    heroName: widget.heroName,
                  );
                },
                icon: const Icon(Icons.flag_outlined, color: Color(0xFFDC2626), size: 16),
                label: const Text('Báo cáo sự cố', style: TextStyle(color: Color(0xFFDC2626), fontWeight: FontWeight.w700)),
              ),
              const Spacer(),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF10B981),
                  foregroundColor: Colors.white,
                ),
                onPressed: _submitting ? null : _submit,
                child: const Text('Gửi đánh giá', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
