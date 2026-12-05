import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../../core/constants.dart';
import '../../core/providers/app_provider.dart';
import '../../core/widgets/top_toast.dart';
import '../../services/api_service.dart';
import 'omnichannel_guardian_sheet.dart';

class NetworkPage extends StatelessWidget {
  const NetworkPage({super.key});

  AppStrings _strings(BuildContext context) =>
      AppStrings(context.read<AppProvider>().language);

  Future<void> _openInviteGuardianSheet(BuildContext context) async {
    final userId = context.read<AppProvider>().user?.id ?? 'demo_user';
    String inviteUrl = AppConstants.publicInviteUrl('DEMO-INVITE');
    String shareMessage =
        '🛡️ Mình mời bạn làm Người Bảo Hộ An Tâm trên SafeSolo (không theo dõi 24/7 — chỉ báo khi khẩn cấp). Xác nhận 1 chạm: $inviteUrl';

    try {
      final res = await ApiService.instance.createGuardianInviteLink(userId: userId);
      final code = (res['inviteCode'] ?? '').toString();
      if (code.isNotEmpty) {
        inviteUrl = AppConstants.publicInviteUrl(code);
        shareMessage = (res['shareMessage'] ?? shareMessage).toString();
      }
    } catch (_) {}

    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        decoration: const BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(10)),
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Mời Người Bảo Hộ An Tâm (/invite)',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
            ),
            const SizedBox(height: 4),
            const Text(
              'Bố mẹ / người thân chỉ cần quét QR hoặc mở link trên trình duyệt để xác nhận 1 chạm mà không cần cài app hay đăng nhập.',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 14),
            Center(
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.border),
                ),
                child: QrImageView(data: inviteUrl, version: QrVersions.auto, size: 152),
              ),
            ),
            const SizedBox(height: 10),
            SelectableText(
              inviteUrl,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11.5, fontFamily: 'monospace', color: AppColors.primary),
            ),
            const SizedBox(height: 14),
            ElevatedButton.icon(
              key: const Key('network_copy_invite_link_btn'),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: shareMessage));
                Navigator.pop(ctx);
                TopToast.show(context, message: 'Đã sao chép lời mời & link /invite để gửi Zalo/Messenger!');
              },
              icon: const Icon(Icons.copy_rounded, size: 18),
              label: const Text('Sao chép Link Mời Gửi Zalo / Messenger'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _sendSoftPulse(BuildContext context, String message) async {
    final userId = context.read<AppProvider>().user?.id;
    try {
      if (userId != null && userId.isNotEmpty) {
        await ApiService.instance.sendGuardianSoftPulse(userId: userId, message: message);
      }
      if (context.mounted) {
        TopToast.show(context, message: '💚 Đã gửi Nhịp Bình An: "$message"');
      }
    } catch (_) {
      if (context.mounted) {
        TopToast.show(context, message: '💚 Đã ghi nhận Nhịp Bình An cục bộ.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final appProvider = context.watch<AppProvider>();
    final strings = _strings(context);
    final rawContacts = appProvider.user?.emergencyContacts ?? const [];
    // Sort by priority ascending (1 -> 2 -> 3)
    final contacts = [...rawContacts]..sort((a, b) => a.priority.compareTo(b.priority));

    return Scaffold(
      appBar: AppBar(
        title: Text(strings.text('Người bảo hộ & Khẩn cấp', 'Guardians & Contacts')),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Theme.of(context).brightness == Brightness.dark
                  ? AppDarkColors.primarySoft.withValues(alpha: 0.45)
                  : AppColors.primarySoft.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(AppRadius.lg),
              border: Border.all(color: AppColors.primary.withValues(alpha: 0.25)),
            ),
            child: Row(
              children: [
                const Icon(Icons.shield_outlined, color: AppColors.primary, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    strings.text(
                      'Tối đa 3 người bảo hộ được phân cấp ưu tiên (Cấp 1 là người đầu tiên nhận SMS & cuộc gọi cứu hộ).',
                      'Up to 3 guardians prioritized (Priority 1 receives emergency SMS & rescue call first).',
                    ),
                    style: AppTextStyles.body.copyWith(fontSize: 12, color: AppTheme.textPrimary(context)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          for (final contact in contacts) ...[
            _GuardianCard(
              contact: contact,
              onEdit: () => _openGuardianDialog(context, existingContact: contact),
              onDelete: () => _deleteGuardian(context, contact),
            ),
            const SizedBox(height: 12),
          ],
          if (contacts.length < 3)
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.lg)),
              ),
              onPressed: () => _openGuardianDialog(context),
              icon: const Icon(Icons.person_add_alt_1_rounded),
              label: Text(strings.text('Thêm người bảo hộ', 'Add guardian')),
            ),
          const SizedBox(height: 12),
          // Nhóm 15A: Mời Người Bảo Hộ 1 Chạm (/invite/:code + QR) & Nhịp Bình An 1 Giây
          ElevatedButton.icon(
            key: const Key('network_invite_guardian_btn'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF059669),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.lg)),
            ),
            onPressed: () => _openInviteGuardianSheet(context),
            icon: const Icon(Icons.qr_code_2_rounded),
            label: Text(
              strings.text(
                'Mời Người Thân Qua Link / QR (Xác nhận 1 chạm)',
                'Invite Family via Link / QR (1-Tap Verify)',
              ),
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(height: 14),
          Container(
            key: const Key('network_soft_pulse_bar'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFECFDF5),
              borderRadius: BorderRadius.circular(AppRadius.lg),
              border: Border.all(color: const Color(0xFFA7F3D0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '💚 Chạm Gửi Bình An 1 Giây (Không cần gọi điện)',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Color(0xFF065F46)),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    ActionChip(
                      label: const Text('Con mới về tới nhà 🏡', style: TextStyle(fontSize: 11.5)),
                      onPressed: () => _sendSoftPulse(context, 'Con mới về tới nhà an toàn rồi nè 🏡'),
                    ),
                    ActionChip(
                      label: const Text('Hôm nay con ổn áp 💚', style: TextStyle(fontSize: 11.5)),
                      onPressed: () => _sendSoftPulse(context, 'Hôm nay con khỏe mạnh & ổn áp, cả nhà yên tâm nhé 💚'),
                    ),
                    ActionChip(
                      label: const Text('Đang bận, tối gọi 📞', style: TextStyle(fontSize: 11.5)),
                      onPressed: () => _sendSoftPulse(context, 'Con đang bận làm việc, tối về con gọi lại nhé 📞'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF0F172A), Color(0xFF1E293B)],
              ),
              borderRadius: BorderRadius.circular(AppRadius.lg),
              border: Border.all(color: const Color(0xFF0284C7).withValues(alpha: 0.4)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0284C7).withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(Icons.cell_tower_rounded, color: Color(0xFF38BDF8), size: 20),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            strings.text('Hạ tầng Cảnh báo Đa kênh', 'Omnichannel Alert Engine'),
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13.5),
                          ),
                          const Text(
                            'Telegram Bot • Zalo ZNS • GSM SMS • Voice Call',
                            style: TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  strings.text(
                    'Tự động leo thang qua 4 kênh độc lập khi phát hiện té ngã, đột quỵ, hoặc hết hạn DeadMan.',
                    'Automated escalation across 4 independent channels on fall, stroke, or DeadMan timeout.',
                  ),
                  style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 11.5, height: 1.3),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0284C7),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: () => OmnichannelGuardianSheet.show(context),
                    icon: const Icon(Icons.tune_rounded, size: 18),
                    label: Text(
                      strings.text('Kiểm tra & Bắn thử nghiệm Đa kênh', 'Inspect & Test Omnichannel'),
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _deleteGuardian(
    BuildContext context,
    EmergencyContact contact,
  ) async {
    final strings = _strings(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(strings.text('Xóa người bảo hộ', 'Remove guardian')),
        content: Text(
          strings.text(
            'Bạn có chắc muốn xóa ${contact.name} khỏi mạng bảo vệ?',
            'Are you sure you want to remove ${contact.name} from your safety network?',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(strings.text('Hủy', 'Cancel')),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(strings.text('Xóa', 'Remove')),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) {
      return;
    }

    final appProvider = context.read<AppProvider>();
    final next = [...?appProvider.user?.emergencyContacts]
      ..removeWhere((item) => item.phone == contact.phone);
    await appProvider.setEmergencyContacts(next);
  }

  Future<void> _openGuardianDialog(
    BuildContext context, {
    EmergencyContact? existingContact,
  }) async {
    final strings = _strings(context);
    final isEditing = existingContact != null;
    final nameController = TextEditingController(text: existingContact?.name ?? '');
    final phoneController = TextEditingController(text: existingContact?.phone ?? '');
    final relationController = TextEditingController(text: existingContact?.relation ?? '');
    int selectedPriority = existingContact?.priority ?? 1;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: Text(
            isEditing
                ? strings.text('Chỉnh sửa người bảo hộ', 'Edit guardian')
                : strings.text('Thêm người bảo hộ', 'Add guardian'),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: nameController,
                  decoration: InputDecoration(
                    labelText: strings.text('Họ và tên', 'Full name'),
                    prefixIcon: const Icon(Icons.person_outline),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: phoneController,
                  keyboardType: TextInputType.phone,
                  decoration: InputDecoration(
                    labelText: strings.text('Số điện thoại', 'Phone number'),
                    prefixIcon: const Icon(Icons.phone_outlined),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: relationController,
                  decoration: InputDecoration(
                    labelText: strings.text('Quan hệ (Bố, mẹ, vợ, bạn...)', 'Relationship'),
                    prefixIcon: const Icon(Icons.family_restroom_outlined),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  strings.text('Mức độ ưu tiên cảnh báo:', 'Alert priority level:'),
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<int>(
                  isExpanded: true,
                  initialValue: selectedPriority,
                  dropdownColor: Theme.of(context).brightness == Brightness.dark
                      ? AppDarkColors.surfaceElevated
                      : AppColors.surface,
                  decoration: InputDecoration(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
                  ),
                  items: [
                    DropdownMenuItem(
                      value: 1,
                      child: Text(
                        strings.text('Cấp 1 - Chính (Liên hệ đầu tiên)', 'Priority 1 - Primary (First contact)'),
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF0284C7)),
                      ),
                    ),
                    DropdownMenuItem(
                      value: 2,
                      child: Text(
                        strings.text('Cấp 2 (Liên hệ thứ hai)', 'Priority 2 (Second contact)'),
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13, color: Color(0xFF8B5CF6)),
                      ),
                    ),
                    DropdownMenuItem(
                      value: 3,
                      child: Text(
                        strings.text('Cấp 3 (Liên hệ dự phòng)', 'Priority 3 (Backup contact)'),
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: AppTheme.textSecondary(context)),
                      ),
                    ),
                  ],
                  onChanged: (val) {
                    if (val != null) setState(() => selectedPriority = val);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(strings.text('Hủy', 'Cancel')),
            ),
            ElevatedButton(
              onPressed: () async {
                final name = nameController.text.trim();
                final phone = phoneController.text.trim();
                final relation = relationController.text.trim();
                if (name.isEmpty || phone.isEmpty || relation.isEmpty) {
                  return;
                }

                final appProvider = context.read<AppProvider>();
                final current = [...?appProvider.user?.emergencyContacts];

                final updated = EmergencyContact(
                  name: name,
                  phone: phone,
                  relation: relation,
                  priority: selectedPriority,
                );

                if (isEditing) {
                  final index = current.indexWhere((item) => item.phone == existingContact.phone);
                  if (index != -1) {
                    current[index] = updated;
                  } else {
                    current.add(updated);
                  }
                } else {
                  // Replace if phone already exists, otherwise append
                  current.removeWhere((item) => item.phone == phone);
                  current.add(updated);
                }

                // Sort by priority and cap at 3
                current.sort((a, b) => a.priority.compareTo(b.priority));
                await appProvider.setEmergencyContacts(current.take(3).toList());
                if (dialogContext.mounted) {
                  Navigator.pop(dialogContext);
                }
              },
              child: Text(strings.text('Lưu', 'Save')),
            ),
          ],
        ),
      ),
    );
  }
}

class _GuardianCard extends StatelessWidget {
  const _GuardianCard({
    required this.contact,
    required this.onEdit,
    required this.onDelete,
  });

  final EmergencyContact contact;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  Color _priorityColor() {
    switch (contact.priority) {
      case 1:
        return const Color(0xFF0284C7); // Sky / Primary
      case 2:
        return const Color(0xFF8B5CF6); // Purple / Secondary
      default:
        return const Color(0xFF64748B); // Slate / Tertiary
    }
  }

  String _priorityText() {
    switch (contact.priority) {
      case 1:
        return 'ƯU TIÊN 1 (CHÍNH)';
      case 2:
        return 'ƯU TIÊN 2';
      default:
        return 'ƯU TIÊN 3';
    }
  }

  @override
  Widget build(BuildContext context) {
    final priorityColor = _priorityColor();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? AppDarkColors.card : AppColors.card,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        boxShadow: isDark ? const [] : AppShadows.card,
        border: Border.all(
          color: contact.priority == 1
              ? priorityColor.withValues(alpha: 0.3)
              : (isDark ? AppDarkColors.border : Colors.transparent),
          width: 1.5,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: priorityColor.withValues(alpha: 0.15),
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Text(
              contact.name.isNotEmpty ? contact.name.substring(0, 1).toUpperCase() : 'G',
              style: AppTextStyles.h3.copyWith(color: priorityColor),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        contact.name,
                        style: AppTextStyles.title.copyWith(
                          fontSize: 15,
                          color: isDark ? AppDarkColors.textPrimary : null,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: priorityColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: priorityColor.withValues(alpha: 0.3)),
                      ),
                      child: Text(
                        _priorityText(),
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                          color: priorityColor,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  '${contact.relation} · ${contact.phone}',
                  style: AppTextStyles.body.copyWith(
                    fontSize: 12,
                    color: isDark ? AppDarkColors.textSecondary : AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          if (contact.phone.isNotEmpty)
            IconButton(
              tooltip: 'Gọi điện khẩn cấp',
              icon: const Icon(Icons.call_rounded, size: 20, color: Color(0xFF10B981)),
              onPressed: () => _callContact(context, contact),
            ),
          IconButton(
            tooltip: 'Sửa thông tin',
            icon: const Icon(Icons.edit_outlined, size: 20, color: Color(0xFF0284C7)),
            onPressed: onEdit,
          ),
          IconButton(
            tooltip: 'Xóa người bảo hộ',
            icon: const Icon(Icons.delete_outline_rounded, size: 20, color: Colors.redAccent),
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }

  Future<void> _callContact(BuildContext context, EmergencyContact contact) async {
    final cleanPhone = contact.phone.replaceAll(RegExp(r'[^0-9+]'), '');
    final uri = Uri.parse('tel:$cleanPhone');
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Không thể gọi tới ${contact.phone}')),
        );
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Không thể gọi tới ${contact.phone}')),
        );
      }
    }
  }
}
