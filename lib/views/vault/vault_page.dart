import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_theme.dart';
import '../../core/providers/app_provider.dart';
import '../../core/widgets/top_toast.dart';
import '../../services/api_service.dart';
import '../../services/native_alarm_bridge.dart';
import '../security/widgets/stealth_pin_setup_sheet.dart';

class VaultPage extends StatefulWidget {
  const VaultPage({super.key});

  @override
  State<VaultPage> createState() => _VaultPageState();
}

class _VaultPageState extends State<VaultPage> {
  bool _unlocked = false;

  static const _icons = <String, IconData>{
    'checklist': Icons.task_alt_rounded,
    'farewell': Icons.favorite_outline_rounded,
    'passwords': Icons.key_rounded,
    'funeral': Icons.local_florist_outlined,
    'medical': Icons.medical_information_outlined,
    'pets': Icons.pets_outlined,
    'insurance': Icons.shield_outlined,
    'assets': Icons.account_balance_wallet_outlined,
    'other': Icons.note_alt_outlined,
  };

  Future<void> _unlock() async {
    final provider = context.read<AppProvider>();
    final security = provider.security;

    // Nếu chưa đặt mã PIN riêng, mở luôn bảng thiết lập PIN thay vì dùng mã mặc định '1909'
    if (!security.hasCustomPin) {
      final created = await showStealthPinSetupSheet(context);
      if (created && mounted) {
        setState(() => _unlocked = true);
      }
      return;
    }

    final controller = TextEditingController();
    var wrongPin = false;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Mở két sắt sinh tử'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  key: const Key('vault_unlock_pin_input'),
                  controller: controller,
                  keyboardType: TextInputType.number,
                  obscureText: true,
                  maxLength: 8,
                  decoration: InputDecoration(
                    labelText: 'Nhập PIN chính (4–8 số)',
                    counterText: '',
                    errorText: wrongPin ? 'Mã PIN không đúng.' : null,
                  ),
                ),
                if (security.pinHint.trim().isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Gợi ý nhớ PIN: ${security.pinHint}',
                    style: AppTextStyles.caption,
                  ),
                ],
                const SizedBox(height: 10),
                Text(
                  'Két chỉ mở bằng mã PIN thật bạn đã đặt. Mã PIN khẩn bí mật không mở két sắt.',
                  style: AppTextStyles.caption,
                ),
                if (security.allowBiometricRecovery) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      key: const Key('vault_biometric_unlock_btn'),
                      onPressed: () async {
                        final res = await NativeAlarmBridge.instance.authenticateDeviceOwner(
                          title: 'Mở Két sắt sinh tử SafeSolo',
                          subtitle: 'Dùng vân tay, khuôn mặt hoặc khóa màn hình để mở két',
                        );
                        if (!dialogContext.mounted) return;
                        if (res['authenticated'] == true) {
                          setState(() => _unlocked = true);
                          Navigator.pop(dialogContext);
                        }
                      },
                      icon: const Icon(Icons.fingerprint_rounded, size: 18),
                      label: const Text('Mở nhanh bằng Vân tay / Khóa máy'),
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: const Key('vault_forgot_pin_btn'),
                    onPressed: () async {
                      Navigator.pop(dialogContext);
                      final recovered = await showStealthGmailRecoverySheet(context);
                      if (recovered && mounted) {
                        setState(() => _unlocked = true);
                      }
                    },
                    icon: const Icon(Icons.mark_email_unread_outlined, size: 17),
                    label: const Text('Quên PIN? Khôi phục qua Gmail'),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Huỷ'),
            ),
            ElevatedButton(
              key: const Key('vault_unlock_submit_btn'),
              onPressed: () async {
                final match = await context.read<AppProvider>().verifyStealthPin(
                  controller.text.trim(),
                );
                if (!dialogContext.mounted) return;
                if (match == 'REAL') {
                  setState(() => _unlocked = true);
                  Navigator.pop(dialogContext);
                  return;
                }
                setDialogState(() => wrongPin = true);
              },
              child: const Text('Xác thực'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _editEntry(VaultEntry entry) async {
    if (!_unlocked) {
      await _unlock();
      if (!_unlocked || !mounted) {
        return;
      }
    }

    final controller = TextEditingController(text: entry.content);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final isDark = Theme.of(sheetContext).brightness == Brightness.dark;
        final sheetBg = isDark ? AppDarkColors.surfaceElevated : AppColors.surface;
        final inputBg = isDark ? AppDarkColors.input : AppColors.backgroundAlt;
        final borderCol = isDark ? AppDarkColors.border : AppColors.border;
        final textPri = AppTheme.textPrimary(sheetContext);
        return SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.only(
              left: 16,
              right: 16,
              top: 16,
              bottom: MediaQuery.of(sheetContext).viewInsets.bottom + 16,
            ),
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: sheetBg,
                borderRadius: BorderRadius.circular(AppRadius.xl),
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(entry.title, style: AppTextStyles.h3.copyWith(color: textPri)),
                    const SizedBox(height: 8),
                    Text(entry.hint, style: AppTextStyles.body.copyWith(color: AppTheme.textSecondary(sheetContext))),
                    const SizedBox(height: 16),
                    TextField(
                      controller: controller,
                      style: TextStyle(color: textPri),
                      minLines: 6,
                      maxLines: 12,
                      decoration: InputDecoration(
                        hintText: 'Nhập nội dung cần Guardian nhận được...',
                        filled: true,
                        fillColor: inputBg,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(AppRadius.md),
                          borderSide: BorderSide(color: borderCol),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(AppRadius.md),
                          borderSide: BorderSide(color: borderCol),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: () async {
                          await context.read<AppProvider>().saveVaultEntry(
                            entryId: entry.id,
                            content: controller.text,
                          );
                          if (sheetContext.mounted) {
                            Navigator.pop(sheetContext);
                          }
                        },
                        child: const Text('Lưu vào két'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _openBreakGlassConfigSheet() async {
    final app = context.read<AppProvider>();
    final userId = app.user?.id ?? 'demo_user';
    final doorCtrl = TextEditingController();
    final keyLocCtrl = TextEditingController();
    final bqlPhoneCtrl = TextEditingController();
    final petNamesCtrl = TextEditingController();
    final petGuideCtrl = TextEditingController();
    final gasCtrl = TextEditingController();
    bool hasPets = false;
    bool allowToc = true;
    bool saving = false;

    final existing = await ApiService.instance.getVaultBreakGlass(userId: userId);
    final content = existing?['content'] as Map<String, dynamic>?;
    if (content != null) {
      final home = content['homeAccess'] as Map<String, dynamic>? ?? {};
      final pet = content['petCare'] as Map<String, dynamic>? ?? {};
      final util = content['utilitiesChecklist'] as Map<String, dynamic>? ?? {};
      final pol = content['breakGlassPolicy'] as Map<String, dynamic>? ?? {};
      doorCtrl.text = (home['temporaryDoorCode'] ?? '').toString();
      keyLocCtrl.text = (home['spareKeyLocation'] ?? '').toString();
      bqlPhoneCtrl.text = (home['buildingManagementPhone'] ?? '').toString();
      hasPets = pet['hasPets'] == true;
      petNamesCtrl.text = (pet['petNames'] ?? '').toString();
      petGuideCtrl.text = (pet['feedingInstructions'] ?? '').toString();
      gasCtrl.text = (util['gasValveLocation'] ?? '').toString();
      allowToc = pol['allowTocOnP1'] != false;
    }

    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final bottomInset = MediaQuery.of(ctx).viewInsets.bottom;
          return Padding(
            padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + bottomInset),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Hộ chiếu Break-Glass (Người sống 1 mình)', style: AppTextStyles.title),
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('vault_door_code_field'),
                    controller: doorCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Mã cửa điện tử tạm thời (4 Phút Vàng)',
                      hintText: 'VD: 882419# (cấp quyền mở 1 lần)',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: keyLocCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Vị trí chìa khóa dự phòng / Bảo vệ',
                      hintText: 'VD: Gửi quầy lễ tân Block B',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: bqlPhoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'SĐT Ban Quản Lý / Chủ trọ',
                      hintText: 'VD: 02839991111',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: gasCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Vị trí van gas / Cầu dao điện / Thẻ BHYT',
                      hintText: 'VD: Van gas dưới kệ bếp, BHYT ngăn tủ đầu giường',
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Có thú cưng ở nhà cần chăm khi nhập viện'),
                    value: hasPets,
                    onChanged: (v) => setModalState(() => hasPets = v),
                  ),
                  if (hasPets) ...[
                    TextField(
                      controller: petNamesCtrl,
                      decoration: const InputDecoration(labelText: 'Tên & loài thú cưng (VD: Mèo Mướp)'),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: petGuideCtrl,
                      decoration: const InputDecoration(labelText: 'Hướng dẫn cho ăn / SĐT gửi hộ'),
                    ),
                  ],
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Cho phép TOC & Hiệp sĩ mở Break-Glass khi gặp ca P1'),
                    value: allowToc,
                    onChanged: (v) => setModalState(() => allowToc = v),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      key: const Key('vault_save_break_glass_btn'),
                      onPressed: saving
                          ? null
                          : () async {
                              setModalState(() => saving = true);
                              try {
                                await ApiService.instance.saveVaultBreakGlass(
                                  userId: userId,
                                  content: {
                                    'homeAccess': {
                                      'temporaryDoorCode': doorCtrl.text.trim(),
                                      'spareKeyLocation': keyLocCtrl.text.trim(),
                                      'buildingManagementPhone': bqlPhoneCtrl.text.trim(),
                                    },
                                    'petCare': {
                                      'hasPets': hasPets,
                                      'petNames': petNamesCtrl.text.trim(),
                                      'feedingInstructions': petGuideCtrl.text.trim(),
                                    },
                                    'utilitiesChecklist': {
                                      'gasValveLocation': gasCtrl.text.trim(),
                                    },
                                    'breakGlassPolicy': {
                                      'allowTocOnP1': allowToc,
                                      'allowAssignedHeroOnP1': allowToc,
                                      'allowAckGuardian': true,
                                      'autoExpireMinutes': 120,
                                    },
                                  },
                                );
                                if (ctx.mounted) Navigator.pop(ctx);
                                if (mounted) {
                                  TopToast.show(
                                    context,
                                    message: 'Đã khóa bảo mật & lưu thông tin mở cửa khẩn cấp!',
                                    icon: Icons.verified_user_rounded,
                                  );
                                }
                              } catch (e) {
                                if (mounted) {
                                  TopToast.show(
                                    context,
                                    message: 'Lưu Break-Glass thất bại: $e',
                                    icon: Icons.error_outline_rounded,
                                  );
                                }
                              } finally {
                                if (ctx.mounted) setModalState(() => saving = false);
                              }
                            },
                      child: Text(saving ? 'Đang lưu bảo mật...' : 'Lưu thông tin mở cửa khẩn'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppProvider>();
    final user = app.user;
    final guardians = user?.emergencyContacts.length ?? 0;
    final entries = app.vaultEntries;
    final releaseAt = app.vaultUnlockAt;

    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Két sắt sinh tử'),
        actions: [
          TextButton(
            onPressed: _unlocked ? () => setState(() => _unlocked = false) : _unlock,
            child: Text(_unlocked ? 'Khoá' : 'Mở'),
          ),
        ],
      ),
      body: Container(
        decoration: BoxDecoration(
          gradient: isDark
              ? AppDarkColors.backgroundGradient
              : AppColors.backgroundGradient,
        ),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            _VaultSummaryCard(
              unlocked: _unlocked,
              guardians: guardians,
              graceHours: app.graceHours,
              lastCheckIn: user?.lastCheckinTime,
              releaseAt: releaseAt,
              releasedAt: app.vaultReleaseAt,
              autoWipeAt: app.vaultAutoWipeAt,
              isVacation: app.isVacation,
            ),
            const SizedBox(height: 16),
            Card(
              key: const Key('vault_break_glass_card'),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.key_rounded, color: AppColors.primary),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Hộ chiếu mở cửa & Thú cưng (Break-Glass)',
                            style: AppTextStyles.title,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Được bảo mật riêng tư tuyệt đối. Chỉ tự động mở tạm trong 2 giờ cho đội cứu hộ khi bạn gặp nguy kịch (không lộ mật khẩu cá nhân).',
                      style: AppTextStyles.caption,
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        key: const Key('vault_open_break_glass_config_btn'),
                        onPressed: _openBreakGlassConfigSheet,
                        icon: const Icon(Icons.lock_open_rounded, size: 18),
                        label: const Text('Cấu hình Mở Cửa & Chăm Thú Cưng'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Cơ chế công tắc an toàn', style: AppTextStyles.title),
                    const SizedBox(height: 8),
                    Text(
                      'Mỗi lần bạn điểm danh, đồng hồ an toàn được đặt lại. Nếu quá ${app.graceHours} giờ mà không điểm danh và không ở chế độ nghỉ phép, hệ thống coi là mất liên lạc. Sau 72 giờ mất liên lạc liên tiếp, két tự mở và gửi nội dung cho Người bảo hộ.',
                      style: AppTextStyles.body,
                    ),
                  ],
                ),
              ),
            ),
            if (app.isVaultAutoWiped) ...[
              const SizedBox(height: 16),
              Card(
                color: AppColors.destructive.withValues(alpha: 0.08),
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.warning_amber_rounded, color: AppColors.destructive),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Auto-wipe đã xoá dữ liệu nhạy cảm cục bộ trên máy vào ${_formatDateTime(app.vaultAutoWipeAt)}. Nội dung mới cần được nhập lại nếu bạn muốn lưu tiếp.',
                          style: AppTextStyles.bodyStrong.copyWith(color: AppColors.destructive),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 16),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: entries.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 14,
                crossAxisSpacing: 14,
                childAspectRatio: 0.92,
              ),
              itemBuilder: (context, index) {
                final entry = entries[index];
                final accent = index % 3 == 0
                    ? AppColors.safeGradient
                    : index % 3 == 1
                    ? AppColors.warnGradient
                    : AppColors.dangerGradient;
                return InkWell(
                  borderRadius: BorderRadius.circular(AppRadius.xl),
                  onTap: () => _editEntry(entry),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadius.xl),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Container(decoration: BoxDecoration(gradient: accent)),
                        BackdropFilter(
                          filter: ImageFilter.blur(
                            sigmaX: _unlocked ? 0 : 10,
                            sigmaY: _unlocked ? 0 : 10,
                          ),
                          child: Container(
                            color: Colors.white.withValues(alpha: _unlocked ? 0.08 : 0.44),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                _icons[entry.id] ?? Icons.folder_outlined,
                                size: 28,
                                color: Colors.white,
                              ),
                              const Spacer(),
                              Text(
                                entry.title,
                                style: AppTextStyles.title.copyWith(color: Colors.white),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                _unlocked
                                    ? (entry.hasContent ? entry.content : entry.hint)
                                    : 'Nội dung được mã hoá cho đến khi nhập đúng PIN.',
                                maxLines: 4,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyles.caption.copyWith(
                                  color: Colors.white.withValues(alpha: 0.96),
                                ),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                _unlocked
                                    ? (entry.updatedAt == null
                                        ? 'Chưa có dữ liệu'
                                        : 'Cập nhật ${_formatDateTime(entry.updatedAt)}')
                                    : 'Chạm để mở kho',
                                style: AppTextStyles.caption.copyWith(color: Colors.white),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _VaultSummaryCard extends StatelessWidget {
  const _VaultSummaryCard({
    required this.unlocked,
    required this.guardians,
    required this.graceHours,
    required this.lastCheckIn,
    required this.releaseAt,
    required this.releasedAt,
    required this.autoWipeAt,
    required this.isVacation,
  });

  final bool unlocked;
  final int guardians;
  final int graceHours;
  final DateTime? lastCheckIn;
  final DateTime? releaseAt;
  final DateTime? releasedAt;
  final DateTime? autoWipeAt;
  final bool isVacation;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    gradient: AppColors.dangerGradient,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: const Icon(Icons.lock_clock_outlined, color: Colors.white),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Trạng thái Két sắt', style: AppTextStyles.title),
                      const SizedBox(height: 4),
                      Text(
                        releasedAt != null
                            ? 'Đã phát hành cho Guardian'
                            : unlocked
                            ? 'Đã mở cục bộ bằng PIN chính'
                            : 'Đang khoá và chờ điều kiện mở',
                        style: AppTextStyles.body,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                _StatusPill(label: 'Người bảo hộ', value: '$guardians người'),
                _StatusPill(label: 'Hạn điểm danh', value: '$graceHours giờ'),
                _StatusPill(
                  label: 'Điểm danh cuối',
                  value: lastCheckIn == null ? 'Chưa có' : _formatDateTime(lastCheckIn),
                ),
                _StatusPill(
                  label: 'Tự mở',
                  value: isVacation
                      ? 'Đang tạm dừng'
                      : releaseAt == null
                      ? 'Chưa xác định'
                      : _formatDateTime(releaseAt),
                ),
                if (autoWipeAt != null)
                  _StatusPill(label: 'Auto-wipe', value: _formatDateTime(autoWipeAt)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.cardSoft,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: AppTextStyles.caption),
          const SizedBox(height: 4),
          Text(value, style: AppTextStyles.bodyStrong),
        ],
      ),
    );
  }
}

String _formatDateTime(DateTime? value) {
  if (value == null) {
    return 'Chưa có';
  }
  final hour = value.hour.toString().padLeft(2, '0');
  final minute = value.minute.toString().padLeft(2, '0');
  final day = value.day.toString().padLeft(2, '0');
  final month = value.month.toString().padLeft(2, '0');
  return '$hour:$minute $day/$month/${value.year}';
}
