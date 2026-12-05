import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../core/app_theme.dart';
import '../../../core/providers/app_provider.dart';
import '../../../core/widgets/top_toast.dart';
import '../../../services/friend_service.dart';
import '../../../services/safe_call_service.dart';
import '../../friends/friends_hub_page.dart';
import '../../friends/universal_qr_scanner_screen.dart';

/// Nhóm 19C — Cụm Tiện Ích Sống Một Mình 1 Chạm trên Trang Chủ:
/// 1. Dải Gọi Nhanh Người Thân (Speed Dial) + Kết bạn QR / SafeID
/// 2. Nút 1 chạm "🌙 Tôi đi ngủ (8h)" / "☀️ Đã thức dậy" đồng bộ trạng thái sang danh bạ người thân
/// 3. Nút 1 chạm "📷 Quét QR" (Kết bạn, SafeTag Y tế, LAN Server)
class QuickSafetyConvenienceDock extends StatefulWidget {
  const QuickSafetyConvenienceDock({super.key});

  @override
  State<QuickSafetyConvenienceDock> createState() => _QuickSafetyConvenienceDockState();
}

class _QuickSafetyConvenienceDockState extends State<QuickSafetyConvenienceDock> {
  bool _isSleepOn = false;
  bool _togglingSleep = false;

  Future<void> _toggleSleepMode() async {
    if (_togglingSleep) return;
    final appProvider = context.read<AppProvider>();
    final me = appProvider.user;
    if (me == null || me.id.isEmpty) return;

    HapticFeedback.mediumImpact();
    setState(() => _togglingSleep = true);
    final nextOn = !_isSleepOn;
    try {
      await FriendService.instance.setSleepMode(
        myUserId: me.id,
        minutes: nextOn ? 480 : 0,
      );
      if (!mounted) return;
      setState(() {
        _isSleepOn = nextOn;
        _togglingSleep = false;
      });
      TopToast.show(
        context,
        message: nextOn
            ? '🌙 Đã bật Chế độ Ngủ (8h) — Người thân sẽ thấy bạn đang nghỉ ngơi!'
            : '☀️ Chào buổi sáng! Đã tắt Chế độ Ngủ & khôi phục giám sát bình thường.',
        icon: nextOn ? Icons.bedtime_rounded : Icons.wb_sunny_rounded,
      );
    } catch (e) {
      if (mounted) {
        setState(() => _togglingSleep = false);
        TopToast.show(context, message: 'Không thể cập nhật chế độ ngủ: $e', icon: Icons.error_outline_rounded);
      }
    }
  }

  void _openFriendQuickActionSheet(Map<String, dynamic> friend) {
    final me = context.read<AppProvider>().user;
    final friendId = (friend['id'] ?? '').toString();
    final friendName = (friend['fullName'] ?? 'Người thân').toString();
    final friendPhone = (friend['phoneNumber'] ?? '').toString();
    final isSleeping = friend['isSleeping'] == true;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final chatBtnColor = isDark ? const Color(0xFF38BDF8) : const Color(0xFF0F172A);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: isDark ? AppDarkColors.border : AppColors.border,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  friendName,
                  style: AppTextStyles.title.copyWith(
                    fontSize: 17,
                    color: AppTheme.textPrimary(ctx),
                  ),
                ),
                if (isSleeping)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '🌙 Hiện đang bật chế độ ngủ — Nên dùng "Hỏi thăm nhẹ" thay vì gọi nếu không gấp',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: isDark ? const Color(0xFFC4B5FD) : const Color(0xFF6D28D9),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    _sheetActionBtn(
                      icon: Icons.call_rounded,
                      label: 'Gọi thoại',
                      color: const Color(0xFF10B981),
                      onTap: () {
                        Navigator.pop(ctx);
                        if (me == null) return;
                        SafeCallService.instance.startOutgoingCall(
                          callerId: me.id,
                          callerName: me.name,
                          callerPhone: me.phoneNumber,
                          calleeId: friendId,
                          calleeName: friendName,
                          calleePhone: friendPhone,
                          type: SafeCallType.voice,
                        );
                      },
                    ),
                    const SizedBox(width: 8),
                    _sheetActionBtn(
                      icon: Icons.videocam_rounded,
                      label: 'Video',
                      color: const Color(0xFF2563EB),
                      onTap: () {
                        Navigator.pop(ctx);
                        if (me == null) return;
                        SafeCallService.instance.startOutgoingCall(
                          callerId: me.id,
                          callerName: me.name,
                          callerPhone: me.phoneNumber,
                          calleeId: friendId,
                          calleeName: friendName,
                          calleePhone: friendPhone,
                          type: SafeCallType.video,
                        );
                      },
                    ),
                    const SizedBox(width: 8),
                    _sheetActionBtn(
                      icon: Icons.waving_hand_rounded,
                      label: 'Hỏi thăm',
                      color: const Color(0xFFD97706),
                      onTap: () async {
                        Navigator.pop(ctx);
                        if (me == null) return;
                        try {
                          await FriendService.instance.sendSafetyPing(
                            targetUserId: friendId,
                            fromUserId: me.id,
                            fromName: me.name,
                            fromPhone: me.phoneNumber,
                            message: 'Bạn đang ổn chứ? Chạm 1 lần báo bình an nhé! 💚',
                          );
                          if (mounted) {
                            TopToast.show(context, message: '👋 Đã gửi hỏi thăm tới $friendName!', icon: Icons.waving_hand_rounded);
                          }
                        } catch (_) {}
                      },
                    ),
                    const SizedBox(width: 8),
                    _sheetActionBtn(
                      icon: Icons.chat_bubble_rounded,
                      label: 'Nhắn tin',
                      color: chatBtnColor,
                      onTap: () {
                        Navigator.pop(ctx);
                        context.read<AppProvider>().requestOpenMessagesTab(
                              targetUserId: friendId,
                              targetName: friendName,
                            );
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _sheetActionBtn({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            children: [
              Icon(icon, color: color, size: 22),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w800),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: FriendService.instance,
      builder: (context, _) {
        final svc = FriendService.instance;
        final speedDial = svc.speedDial;
        final pendingCount = svc.pendingRequestCount;

        final isDark = Theme.of(context).brightness == Brightness.dark;
        return Container(
          key: const Key('quick_safety_convenience_dock'),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: isDark ? AppDarkColors.card : Colors.white,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: isDark ? AppDarkColors.border : AppColors.border),
            boxShadow: isDark
                ? const []
                : [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.04),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header + Pending Friend Badge
              Row(
                children: [
                  const Icon(Icons.bolt_rounded, color: AppColors.primary, size: 19),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      'Kết nối & Tiện ích 1 chạm',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.title.copyWith(fontSize: 14.5),
                    ),
                  ),
                  TextButton.icon(
                    key: const Key('dock_friends_hub_btn'),
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(builder: (_) => const FriendsHubPage()),
                      );
                    },
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: const Icon(Icons.group_add_rounded, size: 16),
                    label: Text(
                      pendingCount > 0 ? 'Bạn bè ($pendingCount mới)' : 'Bạn bè & QR',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // 2 Instant Utility Buttons: Scan QR & Sleep Mode (8h)
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      key: const Key('dock_scan_qr_btn'),
                      borderRadius: BorderRadius.circular(14),
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(builder: (_) => const UniversalQrScannerScreen()),
                        );
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                        decoration: BoxDecoration(
                          color: AppColors.primarySoft,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
                        ),
                        child: const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.qr_code_scanner_rounded, color: AppColors.primary, size: 18),
                            SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                'Quét QR kết bạn',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: AppColors.primary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: InkWell(
                      key: const Key('dock_sleep_toggle_btn'),
                      borderRadius: BorderRadius.circular(14),
                      onTap: _togglingSleep ? null : _toggleSleepMode,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                        decoration: BoxDecoration(
                          color: _isSleepOn ? const Color(0xFF4C1D95) : const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: _isSleepOn ? const Color(0xFF7C3AED) : AppColors.border,
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              _isSleepOn ? Icons.wb_sunny_rounded : Icons.bedtime_rounded,
                              color: _isSleepOn ? const Color(0xFFFDE68A) : const Color(0xFF475569),
                              size: 18,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                _isSleepOn ? 'Đang ngủ · Tắt' : 'Tôi đi ngủ (8h)',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: _isSleepOn ? Colors.white : AppColors.textPrimary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),

              // Speed Dial Pinned Friends Strip
              if (speedDial.isNotEmpty) ...[
                const SizedBox(height: 12),
                SizedBox(
                  height: 76,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: speedDial.length + 1,
                    separatorBuilder: (_, __) => const SizedBox(width: 10),
                    itemBuilder: (_, idx) {
                      if (idx == speedDial.length) {
                        return GestureDetector(
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const FriendsHubPage(initialTabIndex: 2),
                              ),
                            );
                          },
                          child: Container(
                            width: 68,
                            decoration: BoxDecoration(
                              color: const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: const Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.qr_code_2_rounded, color: AppColors.primary, size: 22),
                                SizedBox(height: 4),
                                Text(
                                  'Mã QR',
                                  style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
                                ),
                              ],
                            ),
                          ),
                        );
                      }
                      final f = speedDial[idx];
                      final name = (f['fullName'] ?? 'Bạn').toString();
                      final isOnline = f['isOnline'] == true;
                      final isSleeping = f['isSleeping'] == true;
                      return GestureDetector(
                        key: Key('speed_dial_${f['id']}'),
                        onTap: () => _openFriendQuickActionSheet(f),
                        child: Container(
                          width: 72,
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: isOnline ? AppColors.primary.withValues(alpha: 0.4) : AppColors.border,
                            ),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Stack(
                                children: [
                                  CircleAvatar(
                                    radius: 18,
                                    backgroundColor: AppColors.primary,
                                    child: Text(
                                      name.isNotEmpty ? name[0].toUpperCase() : 'S',
                                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14),
                                    ),
                                  ),
                                  Positioned(
                                    right: 0,
                                    bottom: 0,
                                    child: Container(
                                      width: 10,
                                      height: 10,
                                      decoration: BoxDecoration(
                                        color: isSleeping
                                            ? const Color(0xFF7C3AED)
                                            : isOnline
                                                ? const Color(0xFF22C55E)
                                                : const Color(0xFFCBD5E1),
                                        shape: BoxShape.circle,
                                        border: Border.all(color: Colors.white, width: 1.5),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
