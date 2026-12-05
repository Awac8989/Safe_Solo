import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/app_theme.dart';

/// Card Tương tác Gia đình ghim ngay đầu trang Tin nhắn (`MessengerPage`).
/// Hiển thị trạng thái sống của các thành viên Gia đình, cảnh báo Welfare Check,
/// và 4 nút hành động 1 chạm: Nhóm Gia đình, Báo bình an, Điểm danh nhà, Nhắc thuốc.
class FamilyMessengerHubCard extends StatelessWidget {
  const FamilyMessengerHubCard({
    super.key,
    required this.familyHub,
    this.pendingWelfareCheck,
    required this.onOpenFamilyGroup,
    required this.onQuickSafePulse,
    required this.onSendRollCall,
    required this.onSendMedReminder,
    required this.onOpenFamilyCircle,
    this.onTapMember,
    this.onCallWelfareTarget,
    this.onConfirmWelfareSafe,
    this.isBusy = false,
  });

  final Map<String, dynamic>? familyHub;
  final Map<String, dynamic>? pendingWelfareCheck;
  final VoidCallback onOpenFamilyGroup;
  final VoidCallback onQuickSafePulse;
  final VoidCallback onSendRollCall;
  final VoidCallback onSendMedReminder;
  final VoidCallback onOpenFamilyCircle;
  final void Function(Map<String, dynamic> member)? onTapMember;
  final void Function(Map<String, dynamic> welfare)? onCallWelfareTarget;
  final void Function(Map<String, dynamic> welfare)? onConfirmWelfareSafe;
  final bool isBusy;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final room = familyHub?['familyRoom'] is Map
        ? Map<String, dynamic>.from(familyHub!['familyRoom'] as Map)
        : null;
    final rawMembers = familyHub?['members'] is List ? familyHub!['members'] as List : const [];
    final members = rawMembers
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final onlineCount = (familyHub?['onlineCount'] as num?)?.toInt() ??
        members.where((m) => m['isOnline'] == true).length;
    final memberCount = (familyHub?['memberCount'] as num?)?.toInt() ?? (members.length + 1);
    final peaceScore = (familyHub?['peaceScore'] as num?)?.toInt() ?? 100;
    final unreadCount = (room?['unreadCount'] as num?)?.toInt() ?? 0;

    final rawAlerts = familyHub?['activeWelfareAlerts'] is List
        ? familyHub!['activeWelfareAlerts'] as List
        : const [];
    final Map<String, dynamic>? activeWelfare = pendingWelfareCheck ??
        (rawAlerts.isNotEmpty && rawAlerts.first is Map
            ? Map<String, dynamic>.from(rawAlerts.first as Map)
            : null);

    return Container(
      key: const Key('messenger_family_hub_card'),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isDark
              ? const [Color(0xFF0F2922), Color(0xFF132238)]
              : const [Color(0xFFECFDF5), Color(0xFFEFF6FF)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: activeWelfare != null
              ? const Color(0xFFF59E0B)
              : (isDark
                  ? const Color(0xFF10B981).withValues(alpha: 0.35)
                  : const Color(0xFF10B981).withValues(alpha: 0.45)),
          width: activeWelfare != null ? 1.4 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Header row
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: const Color(0xFF059669).withValues(alpha: isDark ? 0.28 : 0.14),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.family_restroom_rounded,
                  color: Color(0xFF059669),
                  size: 19,
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Tương tác Gia đình',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.textPrimary(context),
                      ),
                    ),
                    Text(
                      members.isEmpty
                          ? 'Gắn Bảo hộ SOS để tự lập nhóm gia đình'
                          : '$memberCount thành viên · $onlineCount đang hoạt động · An tâm $peaceScore%',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textSecondary(context),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              InkWell(
                key: const Key('family_hub_circle_btn'),
                onTap: onOpenFamilyCircle,
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                  decoration: BoxDecoration(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.08)
                        : Colors.white.withValues(alpha: 0.85),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: isDark ? AppDarkColors.border : const Color(0xFFCBD5E1),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.shield_outlined,
                        size: 13,
                        color: isDark ? const Color(0xFF34D399) : const Color(0xFF047857),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Vòng tròn',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: isDark ? const Color(0xFF34D399) : const Color(0xFF047857),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          // Active Welfare Check Banner (when someone in family is overdue!)
          if (activeWelfare != null) ...[
            const SizedBox(height: 10),
            Container(
              key: const Key('family_hub_welfare_banner'),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF451A03).withValues(alpha: 0.85)
                    : const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFF59E0B)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.notifications_active_rounded, color: Color(0xFFD97706), size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '💛 ${activeWelfare['targetName'] ?? activeWelfare['fullName'] ?? 'Người thân'} '
                      '${activeWelfare['overdueMinutes'] != null ? "quá hạn ${activeWelfare['overdueMinutes']}p" : "cần hỏi thăm"}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: isDark ? const Color(0xFFFDE68A) : const Color(0xFF92400E),
                      ),
                    ),
                  ),
                  if (onCallWelfareTarget != null) ...[
                    const SizedBox(width: 6),
                    InkWell(
                      onTap: () => onCallWelfareTarget!(activeWelfare),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                        decoration: BoxDecoration(
                          color: const Color(0xFFD97706),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          'Gọi',
                          style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                  ],
                  if (onConfirmWelfareSafe != null) ...[
                    const SizedBox(width: 4),
                    InkWell(
                      onTap: () => onConfirmWelfareSafe!(activeWelfare),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                        decoration: BoxDecoration(
                          color: const Color(0xFF059669),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          'Đã ổn',
                          style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],

          // Live Family Member Avatars Strip (compact)
          if (members.isNotEmpty) ...[
            const SizedBox(height: 10),
            SizedBox(
              height: 54,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: members.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, idx) {
                  final m = members[idx];
                  final name = (m['fullName'] ?? 'Người thân').toString();
                  final shortName = name.trim().split(' ').last;
                  final status = (m['currentStatus'] ?? 'SAFE').toString().toUpperCase();
                  final isSleeping = m['isSleeping'] == true;
                  final isOnline = m['isOnline'] == true;
                  final battery = m['batteryLevel'];
                  final ringColor = status == 'SOS'
                      ? const Color(0xFFEF4444)
                      : status == 'WARNING'
                          ? const Color(0xFFF59E0B)
                          : isSleeping
                              ? const Color(0xFF8B5CF6)
                              : isOnline
                                  ? const Color(0xFF22C55E)
                                  : const Color(0xFF94A3B8);

                  return InkWell(
                    onTap: onTapMember != null ? () => onTapMember!(m) : null,
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                      decoration: BoxDecoration(
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.06)
                            : Colors.white.withValues(alpha: 0.9),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: ringColor.withValues(alpha: 0.65)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircleAvatar(
                            radius: 15,
                            backgroundColor: ringColor.withValues(alpha: 0.18),
                            child: Text(
                              name.trim().isNotEmpty ? name.trim()[0].toUpperCase() : 'G',
                              style: TextStyle(
                                color: ringColor,
                                fontWeight: FontWeight.w800,
                                fontSize: 13,
                              ),
                            ),
                          ),
                          const SizedBox(width: 7),
                          Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 84),
                                child: Text(
                                  shortName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: AppTheme.textPrimary(context),
                                  ),
                                ),
                              ),
                              Text(
                                status == 'SOS'
                                    ? '🚨 SOS'
                                    : isSleeping
                                        ? '🌙 Ngủ'
                                        : battery != null
                                            ? '🔋 $battery%'
                                            : (isOnline ? '● Hoạt động' : 'Ngoại tuyến'),
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                  color: ringColor,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],

          // 4 1-tap Family Interaction Buttons (2 rows x 2 Expanded -> zero overflow!)
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _HubActionButton(
                  key: const Key('family_open_group_btn'),
                  icon: Icons.forum_rounded,
                  label: unreadCount > 0 ? 'Nhóm nhà ($unreadCount)' : 'Nhóm Gia đình',
                  accent: const Color(0xFF059669),
                  filled: true,
                  onTap: isBusy ? null : onOpenFamilyGroup,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _HubActionButton(
                  key: const Key('family_quick_safe_btn'),
                  icon: Icons.verified_user_rounded,
                  label: 'Báo bình an',
                  accent: const Color(0xFF10B981),
                  filled: false,
                  onTap: isBusy ? null : onQuickSafePulse,
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Row(
            children: [
              Expanded(
                child: _HubActionButton(
                  key: const Key('family_rollcall_btn'),
                  icon: Icons.waving_hand_rounded,
                  label: 'Điểm danh nhà',
                  accent: const Color(0xFF2563EB),
                  filled: false,
                  onTap: isBusy ? null : onSendRollCall,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _HubActionButton(
                  key: const Key('family_med_remind_btn'),
                  icon: Icons.medication_rounded,
                  label: 'Nhắc uống thuốc',
                  accent: const Color(0xFF0D9488),
                  filled: false,
                  onTap: isBusy ? null : onSendMedReminder,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HubActionButton extends StatelessWidget {
  const _HubActionButton({
    super.key,
    required this.icon,
    required this.label,
    required this.accent,
    required this.filled,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final Color accent;
  final bool filled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: filled
          ? accent
          : (isDark ? Colors.white.withValues(alpha: 0.08) : Colors.white),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: filled
                ? null
                : Border.all(
                    color: accent.withValues(alpha: isDark ? 0.5 : 0.35),
                  ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 15,
                color: filled ? Colors.white : accent,
              ),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: filled
                        ? Colors.white
                        : (isDark ? Colors.white : AppColors.textPrimary),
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

/// Thanh chip tương tác gia đình 1 chạm ngay phía trên ô nhập tin nhắn trong phòng chat Gia đình.
class FamilyQuickActionBar extends StatelessWidget {
  const FamilyQuickActionBar({
    super.key,
    required this.onQuickPulse,
    required this.onRollCall,
    required this.onMedReminder,
    required this.onShareLocation,
    this.disabled = false,
  });

  final void Function(String emoji, String text) onQuickPulse;
  final VoidCallback onRollCall;
  final VoidCallback onMedReminder;
  final VoidCallback onShareLocation;
  final bool disabled;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      key: const Key('chat_family_quick_bar'),
      height: 44,
      decoration: BoxDecoration(
        color: isDark ? AppDarkColors.surface : const Color(0xFFF8FAFC),
        border: Border(
          top: BorderSide(
            color: (isDark ? AppDarkColors.border : AppColors.border).withValues(alpha: 0.7),
          ),
        ),
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        children: [
          _QuickChip(
            key: const Key('family_chip_safe_ok'),
            label: '✅ Mình ổn',
            color: const Color(0xFF059669),
            onTap: disabled ? null : () => onQuickPulse('✅', 'Mình đang bình an nhé cả nhà!'),
          ),
          _QuickChip(
            key: const Key('family_chip_home_safe'),
            label: '🏠 Đã về nhà',
            color: const Color(0xFF2563EB),
            onTap: disabled ? null : () => onQuickPulse('🏠', 'Mình đã về đến nhà an toàn rồi!'),
          ),
          _QuickChip(
            key: const Key('family_chip_ate'),
            label: '🍚 Đã ăn cơm',
            color: const Color(0xFFD97706),
            onTap: disabled ? null : () => onQuickPulse('🍚', 'Mình vừa ăn cơm xong rồi, cả nhà yên tâm!'),
          ),
          _QuickChip(
            key: const Key('family_chip_goodnight'),
            label: '🌙 Ngủ ngon',
            color: const Color(0xFF7C3AED),
            onTap: disabled ? null : () => onQuickPulse('🌙', 'Mình đi ngủ đây, chúc cả nhà ngủ ngon!'),
          ),
          _QuickChip(
            key: const Key('family_chip_rollcall'),
            label: '👋 Điểm danh cả nhà',
            color: const Color(0xFF0284C7),
            onTap: disabled ? null : onRollCall,
          ),
          _QuickChip(
            key: const Key('family_chip_med'),
            label: '💊 Nhắc thuốc',
            color: const Color(0xFF0D9488),
            onTap: disabled ? null : onMedReminder,
          ),
          _QuickChip(
            key: const Key('family_chip_location'),
            label: '📍 Vị trí + Pin',
            color: const Color(0xFF16A34A),
            onTap: disabled ? null : onShareLocation,
          ),
        ],
      ),
    );
  }
}

class _QuickChip extends StatelessWidget {
  const _QuickChip({
    super.key,
    required this.label,
    required this.color,
    this.onTap,
  });

  final String label;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.only(right: 7),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: color.withValues(alpha: isDark ? 0.2 : 0.1),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: color.withValues(alpha: isDark ? 0.55 : 0.35)),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: isDark ? Colors.white : color,
            ),
          ),
        ),
      ),
    );
  }
}

/// Thẻ Tương tác Gia đình đa dạng chạy trên `messageType: 'SAFETY_CARD'`:
/// - `FAMILY_ROLLCALL` (Điểm danh cả nhà + tiến độ + 3 nút 1 chạm)
/// - `CARE_PING` (Hỏi thăm người thân + 2 nút phản hồi)
/// - `MEDICATION_REMINDER` / `MEDICATION_TAKEN` (Nhắc uống thuốc + nút xác nhận)
/// - `FAMILY_STATUS_PULSE` (Báo bình an / đã về nhà / ăn cơm / ngủ ngon)
/// - `WELFARE_CHECK` (Hỏi thăm quá hạn check-in + Gọi & Xác nhận an toàn)
/// - `SOS_EMERGENCY_CARD` (Thẻ SOS ĐỎ đọc chuẩn `meta['location']['lat/lng']` + Hồ sơ y tế)
/// - `SAFE_CHECKIN` / `SAFETY_TIMER` / `LOCATION` (giữ tương thích 100% với luồng cũ)
class InteractiveFamilyCardBubble extends StatelessWidget {
  const InteractiveFamilyCardBubble({
    super.key,
    required this.msgId,
    required this.content,
    required this.meta,
    required this.myUserId,
    this.onRespond,
    this.onOpenSos,
    this.isResponding = false,
  });

  final String msgId;
  final String content;
  final Map<String, dynamic> meta;
  final String myUserId;
  final void Function(String action, String label)? onRespond;
  final VoidCallback? onOpenSos;
  final bool isResponding;

  double? _extractLat() {
    final nested = meta['location'];
    if (nested is Map) {
      final v = double.tryParse(nested['lat']?.toString() ?? '');
      if (v != null) return v;
    }
    return double.tryParse(meta['lat']?.toString() ?? '');
  }

  double? _extractLng() {
    final nested = meta['location'];
    if (nested is Map) {
      final v = double.tryParse(nested['lng']?.toString() ?? '');
      if (v != null) return v;
    }
    return double.tryParse(meta['lng']?.toString() ?? '');
  }

  List<Map<String, dynamic>> _extractResponses() {
    final raw = meta['responses'];
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  Future<void> _openMaps(double lat, double lng) async {
    final uri = Uri.parse('https://www.google.com/maps/search/?api=1&query=$lat,$lng');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _dialPhone(String phone) async {
    final clean = phone.replaceAll(RegExp(r'[^0-9+]'), '');
    if (clean.isEmpty) return;
    final uri = Uri(scheme: 'tel', path: clean);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cardType = (meta['cardType'] ?? 'LOCATION').toString().toUpperCase();
    final lat = _extractLat();
    final lng = _extractLng();
    final battery = meta['batteryLevel'];
    final hr = meta['heartRateBpm'];
    final responses = _extractResponses();

    Color bg = const Color(0xFFEFF6FF);
    Color border = const Color(0xFF3B82F6);
    Color headerColor = const Color(0xFF1E3A8A);
    Color iconColor = const Color(0xFF2563EB);
    IconData icon = Icons.my_location_rounded;
    String title = 'Vị trí & Trạng thái An Toàn';

    switch (cardType) {
      case 'SOS_EMERGENCY_CARD':
        bg = const Color(0xFFFEF2F2);
        border = const Color(0xFFDC2626);
        headerColor = const Color(0xFF991B1B);
        iconColor = const Color(0xFFDC2626);
        icon = Icons.emergency_share_rounded;
        title = '🚨 KHẨN CẤP SOS GIA ĐÌNH';
        break;
      case 'WELFARE_CHECK':
        bg = const Color(0xFFFFFBEB);
        border = const Color(0xFFF59E0B);
        headerColor = const Color(0xFF92400E);
        iconColor = const Color(0xFFD97706);
        icon = Icons.notifications_active_rounded;
        title = '💛 Yêu cầu Hỏi thăm Quá hạn';
        break;
      case 'FAMILY_ROLLCALL':
        bg = const Color(0xFFEEF2FF);
        border = const Color(0xFF4F46E5);
        headerColor = const Color(0xFF312E81);
        iconColor = const Color(0xFF4F46E5);
        icon = Icons.waving_hand_rounded;
        title = '👋 Điểm danh Gia đình';
        break;
      case 'CARE_PING':
        bg = const Color(0xFFFFF7ED);
        border = const Color(0xFFEA580C);
        headerColor = const Color(0xFF9A3412);
        iconColor = const Color(0xFFEA580C);
        icon = Icons.favorite_rounded;
        title = '💌 Lời hỏi thăm người thân';
        break;
      case 'MEDICATION_REMINDER':
      case 'MEDICATION_TAKEN':
        final done = cardType == 'MEDICATION_TAKEN' || meta['completed'] == true;
        bg = done ? const Color(0xFFECFDF5) : const Color(0xFFF0FDFA);
        border = done ? const Color(0xFF10B981) : const Color(0xFF0D9488);
        headerColor = done ? const Color(0xFF065F46) : const Color(0xFF115E59);
        iconColor = done ? const Color(0xFF059669) : const Color(0xFF0D9488);
        icon = done ? Icons.check_circle_rounded : Icons.medication_rounded;
        title = done ? '✅ Đã uống thuốc đúng giờ' : '💊 Nhắc lịch uống thuốc';
        break;
      case 'FAMILY_STATUS_PULSE':
        bg = const Color(0xFFECFDF5);
        border = const Color(0xFF10B981);
        headerColor = const Color(0xFF065F46);
        iconColor = const Color(0xFF059669);
        icon = Icons.favorite_outline_rounded;
        title = '${meta['emoji'] ?? '💚'} Cập nhật Bình An';
        break;
      case 'SAFE_CHECKIN':
        bg = const Color(0xFFECFDF5);
        border = const Color(0xFF10B981);
        headerColor = const Color(0xFF065F46);
        iconColor = const Color(0xFF059669);
        icon = Icons.verified_user_rounded;
        title = 'Thẻ Check-in Bình An';
        break;
      case 'SAFETY_TIMER':
        bg = const Color(0xFFF5F3FF);
        border = const Color(0xFF7C3AED);
        headerColor = const Color(0xFF4C1D95);
        iconColor = const Color(0xFF7C3AED);
        icon = Icons.timer_rounded;
        title = '⏱️ Hẹn giờ An toàn';
        break;
    }

    final medName = (meta['medicationName'] ?? '').toString().trim();
    final dosage = (meta['dosage'] ?? '').toString().trim();
    final scheduleTime = (meta['scheduleTime'] ?? '').toString().trim();
    final medDone = cardType == 'MEDICATION_TAKEN' || meta['completed'] == true;
    final welfareResolved = meta['welfareResolved'] == true;
    final targetPhone = (meta['targetPhone'] ?? meta['phoneNumber'] ?? '').toString().trim();
    final approxAddress = (meta['approxAddress'] ?? '').toString().trim();
    final medicalSnapshot = meta['medicalSnapshot'] is Map
        ? Map<String, dynamic>.from(meta['medicalSnapshot'] as Map)
        : null;

    return Container(
      key: Key('msg_safety_card_$msgId'),
      constraints: const BoxConstraints(maxWidth: 285),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: border,
          width: cardType == 'SOS_EMERGENCY_CARD' ? 1.8 : 1.1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: iconColor, size: 18),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: headerColor,
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
          if (content.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              content,
              style: const TextStyle(color: Color(0xFF1E293B), fontSize: 13, height: 1.35),
            ),
          ],

          // Medication details
          if (medName.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                _chip('💊 $medName'),
                if (dosage.isNotEmpty) _chip('⚖️ $dosage'),
                if (scheduleTime.isNotEmpty) _chip('⏰ $scheduleTime'),
              ],
            ),
          ],

          // Medical snapshot on SOS Emergency Card
          if (cardType == 'SOS_EMERGENCY_CARD' && medicalSnapshot != null) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                if ((medicalSnapshot['bloodType'] ?? '').toString().isNotEmpty &&
                    medicalSnapshot['bloodType'].toString() != 'UNKNOWN')
                  _chip('🩸 Nhóm máu ${medicalSnapshot['bloodType']}'),
                if (medicalSnapshot['allergies'] is List && (medicalSnapshot['allergies'] as List).isNotEmpty)
                  _chip('⚠️ Dị ứng: ${(medicalSnapshot['allergies'] as List).join(', ')}'),
              ],
            ),
          ],

          // Telemetry / Address chips
          if (battery != null || hr != null || (lat != null && lng != null) || approxAddress.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                if (battery != null) _chip('🔋 Pin $battery%'),
                if (hr != null) _chip('❤️ $hr BPM'),
                if (approxAddress.isNotEmpty) _chip('📍 $approxAddress'),
                if (lat != null && lng != null)
                  _chip('📍 ${lat.toStringAsFixed(4)}, ${lng.toStringAsFixed(4)}'),
              ],
            ),
          ],

          // Responses summary (for ROLLCALL / CARE_PING / MED / WELFARE)
          if (responses.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: border.withValues(alpha: 0.3)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Đã phản hồi (${responses.length}):',
                    style: TextStyle(
                      color: headerColor,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  for (final r in responses)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Text(
                        '• ${r['userName'] ?? 'Người thân'}: ${r['label'] ?? r['action'] ?? 'Đã phản hồi'}',
                        style: const TextStyle(
                          color: Color(0xFF334155),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],

          // Interactive buttons per cardType
          if (cardType == 'FAMILY_ROLLCALL' && onRespond != null) ...[
            const SizedBox(height: 9),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _actionBtn(
                  key: Key('card_action_${msgId}_SAFE_OK'),
                  label: '✅ Mình ổn',
                  color: const Color(0xFF059669),
                  onTap: isResponding ? null : () => onRespond!('SAFE_OK', 'Mình ổn ✅'),
                ),
                _actionBtn(
                  key: Key('card_action_${msgId}_HOME_SAFE'),
                  label: '🏠 Đã về nhà',
                  color: const Color(0xFF2563EB),
                  onTap: isResponding ? null : () => onRespond!('HOME_SAFE', 'Đã về nhà 🏠'),
                ),
                _actionBtn(
                  key: Key('card_action_${msgId}_BUSY_CALL_LATER'),
                  label: '⏰ Đang bận',
                  color: const Color(0xFFD97706),
                  onTap: isResponding ? null : () => onRespond!('BUSY_CALL_LATER', 'Đang bận, gọi lại sau ⏰'),
                ),
              ],
            ),
          ] else if (cardType == 'CARE_PING' && onRespond != null) ...[
            const SizedBox(height: 9),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _actionBtn(
                  key: Key('card_action_${msgId}_PING_REPLY_OK'),
                  label: '💚 Mình vẫn ổn',
                  color: const Color(0xFF059669),
                  onTap: isResponding ? null : () => onRespond!('PING_REPLY_OK', 'Mình vẫn ổn nè 💚'),
                ),
                _actionBtn(
                  key: Key('card_action_${msgId}_BUSY_CALL_LATER'),
                  label: '📞 Gọi lại sau',
                  color: const Color(0xFFEA580C),
                  onTap: isResponding ? null : () => onRespond!('BUSY_CALL_LATER', 'Đang bận, gọi lại sau 📞'),
                ),
              ],
            ),
          ] else if (cardType == 'MEDICATION_REMINDER' && !medDone && onRespond != null) ...[
            const SizedBox(height: 9),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _actionBtn(
                  key: Key('card_action_${msgId}_MED_TAKEN'),
                  label: '💊 Đã uống thuốc xong',
                  color: const Color(0xFF059669),
                  onTap: isResponding ? null : () => onRespond!('MED_TAKEN', 'Đã uống thuốc xong 💊'),
                ),
                _actionBtn(
                  key: Key('card_action_${msgId}_MED_SNOOZE'),
                  label: '⏱️ Nhắc lại 15p',
                  color: const Color(0xFF0D9488),
                  onTap: isResponding ? null : () => onRespond!('MED_SNOOZE', 'Nhắc lại sau 15 phút ⏱️'),
                ),
              ],
            ),
          ] else if (cardType == 'WELFARE_CHECK') ...[
            const SizedBox(height: 9),
            if (welfareResolved)
              _chip('✅ Đã xác nhận an toàn bởi ${meta['resolvedBy'] ?? 'Người thân'}')
            else
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  if (targetPhone.isNotEmpty)
                    _actionBtn(
                      key: Key('card_action_${msgId}_CALL_WELFARE'),
                      label: '📞 Gọi ngay',
                      color: const Color(0xFFD97706),
                      onTap: () => _dialPhone(targetPhone),
                    ),
                  if (onRespond != null)
                    _actionBtn(
                      key: Key('card_action_${msgId}_WELFARE_CONFIRMED'),
                      label: '✅ Đã gọi — An toàn',
                      color: const Color(0xFF059669),
                      onTap: isResponding
                          ? null
                          : () => onRespond!('WELFARE_CONFIRMED', 'Đã gọi xác nhận an toàn ✅'),
                    ),
                  if (onOpenSos != null)
                    _actionBtn(
                      key: Key('card_action_${msgId}_OPEN_SOS'),
                      label: '🚨 Mở SOS',
                      color: const Color(0xFFDC2626),
                      onTap: onOpenSos,
                    ),
                ],
              ),
          ],

          // Google Maps button whenever lat/lng available
          if (lat != null && lng != null) ...[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () => _openMaps(lat, lng),
                style: ElevatedButton.styleFrom(
                  backgroundColor: cardType == 'SOS_EMERGENCY_CARD'
                      ? const Color(0xFFDC2626)
                      : const Color(0xFF2563EB),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                icon: const Icon(Icons.map_rounded, size: 16),
                label: Text(
                  cardType == 'SOS_EMERGENCY_CARD'
                      ? 'Mở Google Maps cứu hộ ngay'
                      : 'Mở Google Maps',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _chip(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: const Color(0xFFCBD5E1)),
      ),
      child: Text(
        text,
        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF334155)),
      ),
    );
  }

  Widget _actionBtn({
    Key? key,
    required String label,
    required Color color,
    VoidCallback? onTap,
  }) {
    return InkWell(
      key: key,
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

/// Dialog tạo thẻ Nhắc uống thuốc cho người thân trong Gia đình.
Future<Map<String, String>?> showFamilyMedicationReminderDialog(BuildContext context) async {
  final medCtrl = TextEditingController();
  final doseCtrl = TextEditingController(text: '1 viên sau ăn');
  final timeCtrl = TextEditingController(text: 'Ngay bây giờ');
  const presets = ['Thuốc huyết áp', 'Thuốc tiểu đường', 'Vitamin / Bổ sung', 'Thuốc buổi tối'];

  final result = await showDialog<Map<String, String>>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.medication_rounded, color: Color(0xFF0D9488)),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'Nhắc người thân uống thuốc',
              style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: presets
                  .map(
                    (p) => ActionChip(
                      label: Text(p, style: const TextStyle(fontSize: 11.5)),
                      onPressed: () => medCtrl.text = p,
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('med_dialog_name_input'),
              controller: medCtrl,
              decoration: const InputDecoration(
                labelText: 'Tên thuốc *',
                hintText: 'VD: Thuốc huyết áp sáng',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: doseCtrl,
              decoration: const InputDecoration(
                labelText: 'Liều lượng / Ghi chú',
                hintText: 'VD: 1 viên sau ăn sáng',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: timeCtrl,
              decoration: const InputDecoration(
                labelText: 'Khung giờ',
                hintText: 'VD: 08:00 sáng',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Hủy'),
        ),
        ElevatedButton.icon(
          key: const Key('med_dialog_send_btn'),
          onPressed: () {
            final name = medCtrl.text.trim();
            if (name.isEmpty) return;
            Navigator.pop(ctx, {
              'medicationName': name,
              'dosage': doseCtrl.text.trim(),
              'scheduleTime': timeCtrl.text.trim(),
            });
          },
          icon: const Icon(Icons.send_rounded, size: 16),
          label: const Text('Gửi thẻ nhắc'),
        ),
      ],
    ),
  );

  medCtrl.dispose();
  doseCtrl.dispose();
  timeCtrl.dispose();
  return result;
}

/// Bottom sheet hiển thị thành viên Nhóm Gia đình trong phòng chat + nút gọi thoại/video/nhắn riêng.
void showFamilyMembersSheet(
  BuildContext context, {
  required List<Map<String, dynamic>> participants,
  required void Function(Map<String, dynamic> member) onCallVoice,
  required void Function(Map<String, dynamic> member) onCallVideo,
  required void Function(Map<String, dynamic> member) onDirectMessage,
}) {
  showModalBottomSheet<void>(
    context: context,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Thành viên Gia đình (${participants.length})',
              style: AppTextStyles.title,
            ),
            const SizedBox(height: 10),
            if (participants.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text('Chưa có thêm thành viên gia đình. Hãy gắn bạn bè thành Bảo hộ SOS!'),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: participants.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, idx) {
                    final m = participants[idx];
                    final name = (m['fullName'] ?? 'Thành viên').toString();
                    final isMe = m['isMe'] == true;
                    final isOnline = m['isOnline'] == true;
                    final battery = m['batteryLevel'];
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        backgroundColor: isOnline
                            ? const Color(0xFF10B981).withValues(alpha: 0.16)
                            : AppColors.primarySoft,
                        child: Text(
                          name.trim().isNotEmpty ? name.trim()[0].toUpperCase() : 'G',
                          style: const TextStyle(
                            color: AppColors.primary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      title: Text(
                        isMe ? '$name (Bạn)' : name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        '${isOnline ? "● Đang hoạt động" : "Ngoại tuyến"}'
                        '${battery != null ? " · 🔋 $battery%" : ""}',
                        style: TextStyle(
                          fontSize: 12,
                          color: isOnline ? const Color(0xFF16A34A) : AppTheme.textSecondary(ctx),
                        ),
                      ),
                      trailing: isMe
                          ? null
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: 'Nhắn 1-1',
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(Icons.chat_bubble_outline_rounded, size: 20),
                                  onPressed: () {
                                    Navigator.pop(ctx);
                                    onDirectMessage(m);
                                  },
                                ),
                                IconButton(
                                  tooltip: 'Gọi thoại',
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(Icons.call_rounded, color: AppColors.primary, size: 20),
                                  onPressed: () {
                                    Navigator.pop(ctx);
                                    onCallVoice(m);
                                  },
                                ),
                                IconButton(
                                  tooltip: 'Gọi Video HD',
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(Icons.videocam_rounded, color: Color(0xFF3B82F6), size: 21),
                                  onPressed: () {
                                    Navigator.pop(ctx);
                                    onCallVideo(m);
                                  },
                                ),
                              ],
                            ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
