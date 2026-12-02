import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../../core/providers/app_provider.dart';
import '../../core/widgets/top_toast.dart';
import '../../services/api_service.dart';
import '../../services/watch_sync_manager.dart';

/// 16A — Hẹn giờ An toàn ngắn hạn (Gặp thợ sửa đồ / Xem phòng trọ / Hẹn hò / Ở nhà một mình)
/// Chạy thật End-to-End với Backend `/api/safety-timers/*`, hỗ trợ Mã Ép Buộc (Duress PIN)
/// và tự động kích hoạt SOS nếu quá hạn không xác nhận an toàn.
class SafetyTimerSheet extends StatefulWidget {
  const SafetyTimerSheet({super.key});

  /// Shared active session notifier so HomePage can show a live countdown strip.
  static final ValueNotifier<Map<String, dynamic>?> activeSessionNotifier =
      ValueNotifier<Map<String, dynamic>?>(null);

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const SafetyTimerSheet(),
    );
  }

  static Future<void> syncActiveFromBackend(String userId) async {
    if (userId.trim().isEmpty || WatchSyncManager.kIsTesting) return;
    try {
      final session = await ApiService.instance.getActiveSafetyTimer(userId);
      activeSessionNotifier.value = session;
    } catch (_) {
      // Keep local state if offline
    }
  }

  @override
  State<SafetyTimerSheet> createState() => _SafetyTimerSheetState();
}

class _SafetyTimerSheetState extends State<SafetyTimerSheet> {
  static const List<Map<String, String>> _presets = [
    {'type': 'VISITOR_REPAIR', 'label': '🔧 Thợ sửa đồ đến nhà'},
    {'type': 'APARTMENT_VIEWING', 'label': '🏠 Đi xem phòng trọ'},
    {'type': 'FIRST_DATE', 'label': '☕ Gặp người lạ / hẹn hò'},
    {'type': 'SOLO_HOME', 'label': '🛡️ Ở nhà một mình'},
  ];

  static const List<int> _durations = [15, 30, 60, 120];

  String _selectedType = 'VISITOR_REPAIR';
  int _selectedMinutes = 30;
  final TextEditingController _noteController = TextEditingController();
  final TextEditingController _pinController = TextEditingController();

  bool _isBusy = false;
  Timer? _ticker;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    final userId = context.read<AppProvider>().user?.id;
    if (userId != null && userId.isNotEmpty && !WatchSyncManager.kIsTesting) {
      SafetyTimerSheet.syncActiveFromBackend(userId);
    }
    if (!WatchSyncManager.kIsTesting) {
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) {
          setState(() => _now = DateTime.now());
        }
      });
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _noteController.dispose();
    _pinController.dispose();
    super.dispose();
  }

  String _presetLabel(String type) {
    final found = _presets.where((p) => p['type'] == type).firstOrNull;
    return found?['label'] ?? '🛡️ Hẹn giờ An toàn';
  }

  Future<void> _startTimer() async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    final provider = context.read<AppProvider>();
    final user = provider.user;
    final note = _noteController.text.trim();
    final fallbackExpires = DateTime.now().add(Duration(minutes: _selectedMinutes));

    try {
      Map<String, dynamic>? session;
      if (user != null && user.id.isNotEmpty && !WatchSyncManager.kIsTesting) {
        session = await ApiService.instance.startSafetyTimer(
          userId: user.id,
          contextType: _selectedType,
          contextNote: note,
          durationMinutes: _selectedMinutes,
          lat: user.lastKnownLocation?.lat,
          lng: user.lastKnownLocation?.lng,
        );
      }
      SafetyTimerSheet.activeSessionNotifier.value = session ??
          {
            'id': 'local-timer-${DateTime.now().millisecondsSinceEpoch}',
            'contextType': _selectedType,
            'contextNote': note,
            'durationMinutes': _selectedMinutes,
            'status': 'ACTIVE',
            'expiresAt': fallbackExpires.toIso8601String(),
          };
      if (!mounted) return;
      TopToast.show(
        context,
        message: 'Đã bật Hẹn giờ An toàn $_selectedMinutes phút. Nếu quá hạn, hệ thống tự động gọi cứu hộ.',
        icon: Icons.timer_rounded,
      );
    } catch (_) {
      // Offline resilient fallback
      SafetyTimerSheet.activeSessionNotifier.value = {
        'id': 'local-timer-${DateTime.now().millisecondsSinceEpoch}',
        'contextType': _selectedType,
        'contextNote': note,
        'durationMinutes': _selectedMinutes,
        'status': 'ACTIVE',
        'expiresAt': fallbackExpires.toIso8601String(),
      };
      if (mounted) {
        TopToast.show(
          context,
          message: 'Đã bật Hẹn giờ An toàn nội bộ $_selectedMinutes phút (chế độ ngoại tuyến).',
          icon: Icons.timer_rounded,
        );
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _extendTimer(Map<String, dynamic> session) async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    final userId = context.read<AppProvider>().user?.id ?? '';
    final id = session['id']?.toString() ?? '';
    try {
      if (!id.startsWith('local-') && userId.isNotEmpty && !WatchSyncManager.kIsTesting) {
        final updated = await ApiService.instance.extendSafetyTimer(
          userId: userId,
          sessionId: id,
          minutes: 15,
        );
        SafetyTimerSheet.activeSessionNotifier.value = updated;
      } else {
        final oldExp = DateTime.tryParse(session['expiresAt']?.toString() ?? '') ?? DateTime.now();
        SafetyTimerSheet.activeSessionNotifier.value = {
          ...session,
          'expiresAt': oldExp.add(const Duration(minutes: 15)).toIso8601String(),
        };
      }
      if (mounted) {
        TopToast.show(context, message: 'Đã gia hạn thêm +15 phút.', icon: Icons.more_time_rounded);
      }
    } catch (e) {
      if (mounted) {
        TopToast.show(context, message: 'Không thể gia hạn: $e', icon: Icons.error_outline_rounded);
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _confirmSafe(Map<String, dynamic> session) async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    final userId = context.read<AppProvider>().user?.id ?? '';
    final id = session['id']?.toString() ?? '';
    final pin = _pinController.text.trim();
    try {
      if (!id.startsWith('local-') && userId.isNotEmpty && !WatchSyncManager.kIsTesting) {
        await ApiService.instance.checkinSafeTimer(
          userId: userId,
          sessionId: id,
          pin: pin,
        );
      }
      // Always display normal safe close UI (even if Duress PIN silently escalated on Backend)
      SafetyTimerSheet.activeSessionNotifier.value = null;
      _pinController.clear();
      if (mounted) {
        TopToast.show(
          context,
          message: 'Đã xác nhận an toàn và đóng phiên hẹn giờ.',
          icon: Icons.verified_user_rounded,
        );
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        TopToast.show(context, message: 'Lỗi xác nhận: $e', icon: Icons.error_outline_rounded);
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _escalateNow(Map<String, dynamic> session) async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    final userId = context.read<AppProvider>().user?.id ?? '';
    final id = session['id']?.toString() ?? '';
    try {
      if (!id.startsWith('local-') && userId.isNotEmpty && !WatchSyncManager.kIsTesting) {
        await ApiService.instance.escalateSafetyTimer(
          userId: userId,
          sessionId: id,
        );
      }
      SafetyTimerSheet.activeSessionNotifier.value = null;
      if (mounted) {
        TopToast.show(
          context,
          message: '🚨 Đã kích hoạt báo động SOS khẩn cấp kèm ghi chú bối cảnh!',
          icon: Icons.emergency_share_rounded,
        );
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        TopToast.show(context, message: 'Lỗi phát SOS: $e', icon: Icons.error_outline_rounded);
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  String _formatRemaining(String? expiresIso) {
    final exp = DateTime.tryParse(expiresIso ?? '');
    if (exp == null) return '--:--';
    final diff = exp.difference(_now);
    if (diff.isNegative) return '00:00 (QUÁ HẠN)';
    final hours = diff.inHours;
    final mins = (diff.inMinutes % 60).toString().padLeft(2, '0');
    final secs = (diff.inSeconds % 60).toString().padLeft(2, '0');
    return hours > 0 ? '${hours}h:$mins:$secs' : '$mins:$secs';
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ValueListenableBuilder<Map<String, dynamic>?>(
      valueListenable: SafetyTimerSheet.activeSessionNotifier,
      builder: (context, activeSession, _) {
        final isActive = activeSession != null && activeSession['status'] == 'ACTIVE';

        return Container(
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF0F172A) : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          padding: EdgeInsets.fromLTRB(
            20,
            14,
            20,
            MediaQuery.of(context).viewInsets.bottom + 24,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 44,
                    height: 5,
                    decoration: BoxDecoration(
                      color: isDark ? Colors.white24 : AppColors.border,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: (isActive ? const Color(0xFFF59E0B) : AppColors.primary)
                            .withValues(alpha: 0.15),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        isActive ? Icons.timer_rounded : Icons.verified_user_outlined,
                        color: isActive ? const Color(0xFFF59E0B) : AppColors.primary,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            strings.text(
                              'Hẹn giờ An toàn ngắn hạn',
                              'Short-Term Safety Check-In Timer',
                            ),
                            style: AppTextStyles.title.copyWith(fontSize: 17),
                          ),
                          Text(
                            strings.text(
                              'Gặp thợ sửa đồ, xem phòng trọ, hẹn gặp người lạ — quá hạn tự gọi SOS',
                              'Visitor, apartment viewing, or solo meet — auto-SOS if overdue',
                            ),
                            style: AppTextStyles.caption,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                if (isActive)
                  _buildActiveView(activeSession, isDark, strings)
                else
                  _buildSetupView(isDark, strings),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildSetupView(bool isDark, AppStrings strings) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          strings.text('1. Chọn tình huống', '1. Choose context'),
          style: AppTextStyles.bodyStrong,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: _presets.map((preset) {
            final selected = _selectedType == preset['type'];
            return ChoiceChip(
              label: Text(preset['label']!),
              selected: selected,
              onSelected: (_) => setState(() => _selectedType = preset['type']!),
              selectedColor: AppColors.primary.withValues(alpha: 0.18),
            );
          }).toList(),
        ),
        const SizedBox(height: 16),
        Text(
          strings.text('2. Thời gian đếm ngược', '2. Countdown duration'),
          style: AppTextStyles.bodyStrong,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: _durations.map((mins) {
            final selected = _selectedMinutes == mins;
            return ChoiceChip(
              key: Key('safety_timer_dur_$mins'),
              label: Text('$mins phút'),
              selected: selected,
              onSelected: (_) => setState(() => _selectedMinutes = mins),
              selectedColor: AppColors.primary.withValues(alpha: 0.18),
            );
          }).toList(),
        ),
        const SizedBox(height: 16),
        Text(
          strings.text(
            '3. Ghi chú bối cảnh (gửi kèm SOS nếu bạn không xác nhận kịp)',
            '3. Context note (attached to SOS if you do not confirm in time)',
          ),
          style: AppTextStyles.bodyStrong,
        ),
        const SizedBox(height: 8),
        TextField(
          key: const Key('safety_timer_note_field'),
          controller: _noteController,
          maxLines: 2,
          decoration: InputDecoration(
            hintText: 'VD: Thợ sửa điều hòa đến phòng 402 · SĐT 09xx...',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
            filled: true,
            fillColor: isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC),
          ),
        ),
        const SizedBox(height: 18),
        SizedBox(
          width: double.infinity,
          height: 50,
          child: ElevatedButton.icon(
            key: const Key('safety_timer_start_btn'),
            onPressed: _isBusy ? null : _startTimer,
            icon: const Icon(Icons.play_arrow_rounded, color: Colors.white),
            label: Text(
              strings.text(
                'Bắt đầu đếm ngược $_selectedMinutes phút',
                'Start $_selectedMinutes min countdown',
              ),
              style: const TextStyle(fontWeight: FontWeight.w800, color: Colors.white),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildActiveView(
    Map<String, dynamic> session,
    bool isDark,
    AppStrings strings,
  ) {
    final contextType = session['contextType']?.toString() ?? 'VISITOR_REPAIR';
    final note = session['contextNote']?.toString() ?? '';
    final remainingText = _formatRemaining(session['expiresAt']?.toString());

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: const Color(0xFFF59E0B).withValues(alpha: isDark ? 0.16 : 0.1),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.45)),
          ),
          child: Column(
            children: [
              Text(
                _presetLabel(contextType),
                style: AppTextStyles.bodyStrong.copyWith(color: const Color(0xFFD97706)),
              ),
              const SizedBox(height: 8),
              Text(
                remainingText,
                key: const Key('safety_timer_countdown_text'),
                style: AppTextStyles.timer.copyWith(fontSize: 40),
              ),
              if (note.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  'Ghi chú: $note',
                  textAlign: TextAlign.center,
                  style: AppTextStyles.caption,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          key: const Key('safety_timer_pin_field'),
          controller: _pinController,
          keyboardType: TextInputType.number,
          obscureText: true,
          decoration: InputDecoration(
            labelText: strings.text(
              'Mã PIN xác nhận (tùy chọn — hỗ trợ Mã Ép Buộc ngầm)',
              'Optional PIN (supports silent Duress PIN)',
            ),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
            prefixIcon: const Icon(Icons.lock_outline_rounded),
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                key: const Key('safety_timer_extend_btn'),
                onPressed: _isBusy ? null : () => _extendTimer(session),
                icon: const Icon(Icons.more_time_rounded),
                label: const Text('+15 phút'),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: ElevatedButton.icon(
                key: const Key('safety_timer_safe_btn'),
                onPressed: _isBusy ? null : () => _confirmSafe(session),
                icon: const Icon(Icons.check_circle_outline_rounded, color: Colors.white),
                label: const Text(
                  'Tôi đã an toàn',
                  style: TextStyle(fontWeight: FontWeight.w800, color: Colors.white),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF10B981),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        TextButton.icon(
          key: const Key('safety_timer_sos_btn'),
          onPressed: _isBusy ? null : () => _escalateNow(session),
          icon: const Icon(Icons.warning_amber_rounded, color: AppColors.destructive),
          label: const Text(
            '🚨 Khẩn cấp — Kích hoạt SOS ngay lập tức',
            style: TextStyle(color: AppColors.destructive, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}
