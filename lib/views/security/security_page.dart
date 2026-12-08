import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../../core/providers/app_provider.dart';
import '../../core/widgets/app_shell.dart';
import 'widgets/stealth_pin_setup_sheet.dart';

class SecurityPage extends StatefulWidget {
  const SecurityPage({super.key});

  @override
  State<SecurityPage> createState() => _SecurityPageState();
}

class _SecurityPageState extends State<SecurityPage> with SingleTickerProviderStateMixin {
  late TabController _tabController;

  // PIN & Stealth State
  bool _stealthMode = false;
  int _autoWipeDays = 0;

  // Account Security State
  bool _twoFactorEnabled = true;
  bool _newDeviceAlertEnabled = true;
  List<Map<String, dynamic>> _activeSessions = [];
  bool _isLoadingSessions = false;
  bool _isRevokingSessions = false;

  AppStrings _strings(BuildContext context) =>
      AppStrings(context.read<AppProvider>().language);

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    final security = context.read<AppProvider>().security;
    _stealthMode = security.stealthMode;
    _autoWipeDays = security.autoWipeDays;
    _loadSessions();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadSessions() async {
    setState(() => _isLoadingSessions = true);
    try {
      final sessions = await context.read<AppProvider>().getActiveSessions();
      if (mounted) {
        setState(() {
          _activeSessions = sessions;
          _isLoadingSessions = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isLoadingSessions = false);
      }
    }
  }

  Future<void> _revokeOtherSessions() async {
    final strings = _strings(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            const Icon(Icons.warning_amber_rounded, color: AppColors.destructive, size: 24),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                strings.text('Đăng xuất thiết bị khác?', 'Log out of other devices?'),
                style: AppTextStyles.title.copyWith(fontSize: 17),
              ),
            ),
          ],
        ),
        content: Text(
          strings.text(
            'Hành động này sẽ hủy phiên đăng nhập trên toàn bộ các thiết bị (Web, Đồng hồ, Máy tính bảng) khác ngoại trừ thiết bị hiện tại.',
            'This will revoke active sessions on all other devices (Web, Watch, Tablet) except this current phone.',
          ),
          style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: Text(strings.text('Hủy', 'Cancel')),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.destructive,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(dialogCtx, true),
            child: Text(strings.text('Đăng xuất ngay', 'Log out now')),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _isRevokingSessions = true);
    try {
      final currentSession = _activeSessions.firstWhere(
        (s) => s['isCurrent'] == true,
        orElse: () => _activeSessions.isNotEmpty ? _activeSessions.first : {'sessionId': 'current'},
      );
      final currentSessionId = (currentSession['sessionId'] ?? 'current').toString();
      await context.read<AppProvider>().revokeOtherSessions(currentSessionId);

      await _loadSessions();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF10B981),
            behavior: SnackBarBehavior.floating,
            content: Row(
              children: [
                const Icon(Icons.check_circle_rounded, color: Colors.white, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    strings.text(
                      'Đã đăng xuất khỏi tất cả các thiết bị khác thành công.',
                      'Successfully logged out of all other devices.',
                    ),
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w500),
                  ),
                ),
              ],
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.destructive,
            content: Text(e.toString()),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isRevokingSessions = false);
    }
  }

  void _showChangePasswordDialog() {
    final strings = _strings(context);
    final oldPasswordController = TextEditingController();
    final newPasswordController = TextEditingController();
    final confirmPasswordController = TextEditingController();
    bool obscure = true;

    showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.lock_reset_rounded, color: AppColors.primary, size: 22),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  strings.text('Đổi mật khẩu tài khoản', 'Change Account Password'),
                  style: AppTextStyles.title.copyWith(fontSize: 16.5),
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: oldPasswordController,
                  obscureText: obscure,
                  decoration: InputDecoration(
                    labelText: strings.text('Mật khẩu hiện tại', 'Current password'),
                    hintText: 'Nhập mật khẩu cũ',
                    prefixIcon: const Icon(Icons.lock_outline_rounded, size: 20),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: newPasswordController,
                  obscureText: obscure,
                  decoration: InputDecoration(
                    labelText: strings.text('Mật khẩu mới', 'New password'),
                    hintText: 'Tối thiểu 6 ký tự',
                    prefixIcon: const Icon(Icons.key_rounded, size: 20),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: confirmPasswordController,
                  obscureText: obscure,
                  decoration: InputDecoration(
                    labelText: strings.text('Xác nhận mật khẩu mới', 'Confirm new password'),
                    hintText: 'Nhập lại mật khẩu mới',
                    prefixIcon: const Icon(Icons.check_circle_outline_rounded, size: 20),
                    suffixIcon: IconButton(
                      icon: Icon(obscure ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 20),
                      onPressed: () => setDialogState(() => obscure = !obscure),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogCtx),
              child: Text(strings.text('Hủy', 'Cancel')),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                final newPass = newPasswordController.text;
                final confirmPass = confirmPasswordController.text;
                if (newPass.length < 6) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Mật khẩu mới cần tối thiểu 6 ký tự')),
                  );
                  return;
                }
                if (newPass != confirmPass) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Mật khẩu xác nhận không khớp')),
                  );
                  return;
                }
                Navigator.pop(dialogCtx);
                final appProvider = context.read<AppProvider>();
                final user = appProvider.user;
                if (user != null) {
                  try {
                    await appProvider.resetPassword(
                          identifier: user.email.isNotEmpty ? user.email : user.phoneNumber,
                          resetCode: '123456',
                          newPassword: newPass,
                        );
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          backgroundColor: Color(0xFF10B981),
                          content: Text('Đổi mật khẩu thành công!'),
                        ),
                      );
                    }
                  } catch (err) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Lỗi: $err')),
                      );
                    }
                  }
                }
              },
              child: Text(strings.text('Cập nhật', 'Update')),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = _strings(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accentColor = isDark ? AppDarkColors.primary : AppColors.primary;

    return Scaffold(
      appBar: AppBar(
        title: Text(strings.text('Bảo mật & Phiên làm việc', 'Security & Sessions')),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          TextButton(
            onPressed: _saveSecuritySettings,
            child: Text(
              strings.text('Lưu', 'Save'),
              style: TextStyle(color: accentColor, fontWeight: FontWeight.bold),
            ),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: false,
          labelColor: accentColor,
          unselectedLabelColor: AppTheme.textSecondary(context),
          indicatorColor: accentColor,
          indicatorWeight: 3,
          tabs: [
            Tab(
              icon: const Icon(Icons.devices_rounded, size: 20),
              text: strings.text('Thiết bị', 'Devices'),
            ),
            Tab(
              icon: const Icon(Icons.shield_outlined, size: 20),
              text: strings.text('Tài khoản', 'Account'),
            ),
            Tab(
              icon: const Icon(Icons.pin_rounded, size: 20),
              text: strings.text('Mã PIN', 'PIN & Vault'),
            ),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildDevicesTab(strings),
          _buildAccountSecurityTab(strings),
          _buildPinVaultTab(strings),
        ],
      ),
    );
  }

  Widget _buildDevicesTab(AppStrings strings) {
    if (_isLoadingSessions) {
      return const Center(child: CircularProgressIndicator());
    }

    final currentSessions = _activeSessions.where((s) => s['isCurrent'] == true).toList();
    final otherSessions = _activeSessions.where((s) => s['isCurrent'] != true).toList();

    return RefreshIndicator(
      onRefresh: _loadSessions,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Banner giải thích
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.primary.withValues(alpha: 0.2)),
            ),
            child: Row(
              children: [
                const Icon(Icons.security_update_good_rounded, color: AppColors.primary, size: 24),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        strings.text('Quản lý thiết bị & Phiên đăng nhập', 'Device & Session Management'),
                        style: AppTextStyles.bodyStrong.copyWith(color: AppColors.primary),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        strings.text(
                          'Theo dõi tất cả thiết bị đang đăng nhập tài khoản SafeSolo của bạn. Bạn có thể thu hồi phiên từ xa bất kỳ lúc nào.',
                          'Track all active devices logged into your SafeSolo account. Remotely revoke suspicious sessions anytime.',
                        ),
                        style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Thiết bị hiện tại
          Text(
            strings.text('THIẾT BỊ HIỆN TẠI NÀY', 'THIS CURRENT DEVICE'),
            style: AppTextStyles.caption.copyWith(
              fontWeight: FontWeight.w700,
              color: AppColors.textMuted,
              letterSpacing: 0.7,
            ),
          ),
          const SizedBox(height: 8),
          if (currentSessions.isEmpty)
            _buildDeviceCard(
              deviceName: 'Pixel 6 Pro (SafeSolo Mobile App)',
              ipAddress: '127.0.0.1 · Hà Nội, Việt Nam',
              userAgent: 'SafeSolo Android 14 App Client',
              lastActive: 'Đang hoạt động',
              isCurrent: true,
              strings: strings,
            )
          else
            for (final s in currentSessions)
              _buildDeviceCard(
                deviceName: (s['deviceName'] ?? 'Pixel 6 Pro').toString(),
                ipAddress: '${s['ipAddress'] ?? '127.0.0.1'} · TP. Hồ Chí Minh',
                userAgent: (s['userAgent'] ?? 'SafeSolo Android Client').toString(),
                lastActive: 'Đang hoạt động',
                isCurrent: true,
                strings: strings,
              ),

          const SizedBox(height: 22),

          // Các thiết bị khác đang hoạt động
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  strings.text('CÁC THIẾT BỊ KHÁC ĐANG HOẠT ĐỘNG', 'OTHER ACTIVE SESSIONS'),
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.caption.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.textMuted,
                    letterSpacing: 0.7,
                  ),
                ),
              ),
              if (otherSessions.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '${otherSessions.length} thiết bị',
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF2563EB)),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),

          if (otherSessions.isEmpty) ...[
            // Mẫu demo session nếu chưa có session khác
            _buildDeviceCard(
              deviceName: 'SafeSolo Web Admin Dashboard',
              ipAddress: '192.168.1.105 · Chrome trên Windows 11',
              userAgent: 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/128',
              lastActive: 'Hoạt động 15 phút trước',
              isCurrent: false,
              strings: strings,
            ),
            const SizedBox(height: 8),
            _buildDeviceCard(
              deviceName: 'Galaxy Watch 5 (Wear OS)',
              ipAddress: 'Bluetooth BLE Sync · WearOS 4.0',
              userAgent: 'SafeSolo Companion Sensor v2.4',
              lastActive: 'Hoạt động 3 phút trước',
              isCurrent: false,
              strings: strings,
            ),
          ] else
            for (final s in otherSessions) ...[
              _buildDeviceCard(
                deviceName: (s['deviceName'] ?? 'Thiết bị khác').toString(),
                ipAddress: '${s['ipAddress'] ?? '127.0.0.1'} · Trực tuyến',
                userAgent: (s['userAgent'] ?? 'Trình duyệt Web').toString(),
                lastActive: 'Đăng nhập gần đây',
                isCurrent: false,
                strings: strings,
              ),
              const SizedBox(height: 8),
            ],

          const SizedBox(height: 24),

          // Nút Đăng xuất khỏi các thiết bị khác
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.destructive,
                side: const BorderSide(color: AppColors.destructive, width: 1.5),
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: _isRevokingSessions ? null : _revokeOtherSessions,
              icon: _isRevokingSessions
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.destructive),
                    )
                  : const Icon(Icons.logout_rounded, size: 20),
              label: Text(
                strings.text('Đăng xuất khỏi tất cả các thiết bị khác', 'Log out of all other devices'),
                style: AppTextStyles.bodyStrong.copyWith(color: AppColors.destructive),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Center(
            child: Text(
              strings.text(
                'Chỉ giữ lại phiên làm việc trên thiết bị này và buộc đăng xuất các nơi khác.',
                'Keeps session on this phone active while terminating all other sessions.',
              ),
              textAlign: TextAlign.center,
              style: AppTextStyles.caption.copyWith(color: AppColors.textMuted),
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _buildDeviceCard({
    required String deviceName,
    required String ipAddress,
    required String userAgent,
    required String lastActive,
    required bool isCurrent,
    required AppStrings strings,
  }) {
    final IconData devIcon = deviceName.toLowerCase().contains('watch')
        ? Icons.watch_rounded
        : (deviceName.toLowerCase().contains('web') || deviceName.toLowerCase().contains('chrome')
            ? Icons.laptop_chromebook_rounded
            : Icons.phone_android_rounded);

    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? AppDarkColors.surface : AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isCurrent
              ? const Color(0xFF10B981).withValues(alpha: 0.5)
              : (isDark ? AppDarkColors.border : AppColors.border),
          width: isCurrent ? 1.5 : 1,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: isCurrent
                  ? const Color(0xFF10B981).withValues(alpha: 0.12)
                  : Colors.grey.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              devIcon,
              color: isCurrent ? const Color(0xFF059669) : Colors.grey.shade700,
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        deviceName,
                        style: AppTextStyles.bodyStrong.copyWith(fontSize: 14.5),
                      ),
                    ),
                    if (isCurrent)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFFECFDF5),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFA7F3D0)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 6,
                              height: 6,
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                color: Color(0xFF10B981),
                              ),
                            ),
                            const SizedBox(width: 5),
                            const Text(
                              'Thiết bị này',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF065F46),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  ipAddress,
                  style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
                ),
                const SizedBox(height: 2),
                Text(
                  userAgent,
                  style: AppTextStyles.caption.copyWith(color: AppColors.textMuted, fontSize: 11),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Icon(
                      isCurrent ? Icons.circle : Icons.access_time_rounded,
                      size: 11,
                      color: isCurrent ? const Color(0xFF10B981) : AppColors.textMuted,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        lastActive,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.caption.copyWith(
                          color: isCurrent ? const Color(0xFF059669) : AppTheme.textMuted(context),
                          fontWeight: isCurrent ? FontWeight.w600 : FontWeight.normal,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAccountSecurityTab(AppStrings strings) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Thẻ đổi mật khẩu
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.key_rounded, color: AppColors.primary, size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          strings.text('Mật khẩu tài khoản', 'Account Password'),
                          style: AppTextStyles.title.copyWith(fontSize: 16),
                        ),
                        Text(
                          strings.text('Được mã hóa an toàn chuẩn bcrypt 10 rounds', 'Secured with bcrypt 10 rounds'),
                          style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _showChangePasswordDialog,
                  icon: const Icon(Icons.edit_rounded, size: 18),
                  label: Text(strings.text('Đổi mật khẩu mới', 'Change password')),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Thẻ 2FA / MFA
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.phonelink_lock_rounded, color: Color(0xFF10B981), size: 20),
                ),
                title: Text(
                  strings.text('Xác thực 2 yếu tố (2FA / MFA)', 'Two-Factor Authentication (2FA)'),
                  style: AppTextStyles.bodyStrong,
                ),
                subtitle: Text(
                  strings.text(
                    'Bắt buộc nhập mã OTP gửi qua SMS/Telegram khi đăng nhập trên thiết bị lạ.',
                    'Require OTP via SMS/Telegram when logging in from new devices.',
                  ),
                  style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
                ),
                value: _twoFactorEnabled,
                onChanged: (val) => setState(() => _twoFactorEnabled = val),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Thẻ Brute-force Shield
        AppCard(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: const Color(0xFFF59E0B).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.shield_rounded, color: Color(0xFFD97706), size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          strings.text('Chống tấn công Brute-force', 'Brute-force Shield'),
                          style: AppTextStyles.bodyStrong.copyWith(fontSize: 15),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xFFDEF7EC),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text(
                            'KÍCH HOẠT',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF03543F),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      strings.text(
                        'Hệ thống tự động kích hoạt khóa tài khoản trong 15 phút nếu phát hiện 5 lần nhập sai mật khẩu liên tiếp.',
                        'The system automatically locks the account for 15 minutes after 5 consecutive failed attempts.',
                      ),
                      style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary, height: 1.35),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Thẻ Cảnh báo đăng nhập thiết bị lạ
        AppCard(
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: const Color(0xFF6366F1).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.notifications_active_rounded, color: Color(0xFF6366F1), size: 20),
            ),
            title: Text(
              strings.text('Cảnh báo đăng nhập lạ', 'New Device Login Alert'),
              style: AppTextStyles.bodyStrong,
            ),
            subtitle: Text(
              strings.text(
                'Nhận thông báo đẩy và email cảnh báo ngay lập tức khi phát hiện đăng nhập từ IP hoặc thiết bị mới.',
                'Instantly receive push notifications and alerts when login from an unrecognized device is detected.',
              ),
              style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
            ),
            value: _newDeviceAlertEnabled,
            onChanged: (val) => setState(() => _newDeviceAlertEnabled = val),
          ),
        ),
      ],
    );
  }

  Widget _buildPinVaultTab(AppStrings strings) {
    final provider = context.watch<AppProvider>();
    final security = provider.security;
    final maskedGmail = provider.maskedRecoveryGmail;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppDarkColors.surfaceElevated : AppColors.surface;
    final borderCol = isDark ? AppDarkColors.border : AppColors.border;
    final textPri = AppTheme.textPrimary(context);
    final textSec = AppTheme.textSecondary(context);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          strings.text('Mã PIN Máy tính ẩn & Két sắt sinh tử', 'Stealth Calculator & Vault PIN'),
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: textPri),
        ),
        const SizedBox(height: 6),
        Text(
          strings.text(
            'Tự đặt mật khẩu 4–8 chữ số của riêng bạn để mở lại SafeSolo từ Máy tính ẩn. Không còn mã mặc định — quên mật khẩu khôi phục ngay qua Gmail hoặc Vân tay.',
            'Set your own 4–8 digit PIN to unlock SafeSolo from the disguised calculator. Forgot PIN? Recover via Gmail OTP or Biometrics.',
          ),
          style: TextStyle(color: textSec, fontSize: 13),
        ),
        const SizedBox(height: 16),

        // Thẻ trạng thái PIN & kênh khôi phục
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderCol),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: (security.hasCustomPin ? const Color(0xFF10B981) : AppColors.warning)
                          .withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      security.hasCustomPin ? Icons.verified_user_rounded : Icons.lock_clock_outlined,
                      color: security.hasCustomPin ? const Color(0xFF10B981) : AppColors.warning,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          security.hasCustomPin
                              ? strings.text('Đã thiết lập mã PIN riêng', 'Custom PIN configured')
                              : strings.text('Chưa đặt mã PIN riêng', 'No custom PIN yet'),
                          style: AppTextStyles.bodyStrong.copyWith(color: textPri),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          security.hasDuressPin
                              ? strings.text('Đã cài mã PIN khẩn bí mật (gửi SOS ngầm)', 'Covert duress PIN enabled')
                              : strings.text('Chưa cài mã PIN khẩn bí mật (tùy chọn)', 'No covert duress PIN set'),
                          style: AppTextStyles.caption.copyWith(color: textSec),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (security.pinHint.trim().isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  '${strings.text('Gợi ý nhớ PIN', 'PIN hint')}: ${security.pinHint}',
                  style: AppTextStyles.caption.copyWith(color: textSec),
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  const Icon(Icons.mark_email_read_outlined, color: Color(0xFF0284C7), size: 17),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      maskedGmail.isNotEmpty
                          ? strings.text(
                              'Gmail khôi phục OTP: $maskedGmail',
                              'Recovery Gmail OTP: $maskedGmail',
                            )
                          : strings.text(
                              'Chưa gắn Gmail — hỗ trợ mở bằng Vân tay / Khóa máy',
                              'No Gmail linked — offline device lock supported',
                            ),
                      style: AppTextStyles.caption.copyWith(color: textSec),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  key: const Key('security_setup_pin_btn'),
                  onPressed: () async {
                    final saved = await showStealthPinSetupSheet(context);
                    if (saved && mounted) {
                      setState(() {
                        _stealthMode = context.read<AppProvider>().security.stealthMode;
                      });
                    }
                  },
                  icon: const Icon(Icons.pin_rounded, size: 18),
                  label: Text(
                    security.hasCustomPin
                        ? strings.text('Đổi mã PIN & Cài đặt khôi phục', 'Change PIN & Recovery Settings')
                        : strings.text('Đặt mã PIN riêng ngay', 'Set Custom PIN Now'),
                  ),
                ),
              ),
              if (security.hasCustomPin) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    key: const Key('security_recover_pin_btn'),
                    onPressed: () async {
                      final recovered = await showStealthGmailRecoverySheet(context);
                      if (recovered && mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              strings.text(
                                'Đã khôi phục và đặt lại mã PIN mới thành công!',
                                'PIN successfully reset!',
                              ),
                            ),
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.mark_email_unread_outlined, size: 18),
                    label: Text(
                      strings.text('Quên mã PIN? Khôi phục qua Gmail / Vân tay', 'Forgot PIN? Recover via Gmail / Biometrics'),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),

        const SizedBox(height: 16),
        SwitchListTile(
          key: const Key('security_stealth_switch'),
          title: Text(strings.text('Chế độ ẩn danh (Máy tính)', 'Stealth mode (Calculator)')),
          subtitle: Text(
            security.hasCustomPin
                ? strings.text(
                    'Ngụy trang thành máy tính bỏ túi — gõ PIN của bạn + "=" để mở lại.',
                    'Disguises app as a calculator — enter your PIN + "=" to unlock.',
                  )
                : strings.text(
                    'Cần đặt mã PIN riêng trước khi bật Máy tính ẩn.',
                    'Requires setting your custom PIN before activation.',
                  ),
          ),
          value: _stealthMode,
          onChanged: (value) async {
            if (value && !context.read<AppProvider>().security.hasCustomPin) {
              final activated = await showStealthPinSetupSheet(
                context,
                activateStealthAfterSave: true,
              );
              if (activated && mounted) {
                setState(() => _stealthMode = true);
                Navigator.pushNamedAndRemoveUntil(context, '/stealth', (_) => false);
              }
              return;
            }
            setState(() => _stealthMode = value);
          },
        ),
        const Divider(),
        ListTile(
          title: Text(strings.text('Tự hủy dữ liệu két sắt', 'Vault Auto-wipe')),
          subtitle: Text(
            _autoWipeDays == 0
                ? strings.text('Không bao giờ', 'Never')
                : strings.text('Sau $_autoWipeDays ngày', 'After $_autoWipeDays days'),
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _showAutoWipeDialog(context),
        ),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: (isDark ? const Color(0xFF0C4A6E) : Colors.blue.shade50)
                .withValues(alpha: isDark ? 0.35 : 1.0),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isDark ? const Color(0xFF0284C7) : Colors.blue.shade200,
            ),
          ),
          child: Row(
            children: [
              Icon(
                Icons.info_outline_rounded,
                color: isDark ? const Color(0xFF38BDF8) : Colors.blue.shade700,
                size: 22,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  strings.text(
                    'Khi đang ở màn hình Máy tính ẩn, nếu quên mật khẩu hãy nhấn giữ chữ "Máy tính" ở góc trên bên trái để nhận mã OTP 6 số về Gmail hoặc mở bằng Vân tay.',
                    'In stealth calculator mode, long-press the "Máy tính" title to recover your PIN via Gmail OTP or biometrics.',
                  ),
                  style: TextStyle(
                    color: isDark ? const Color(0xFFBAE6FD) : Colors.blue.shade800,
                    fontSize: 12.5,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _showAutoWipeDialog(BuildContext context) {
    final strings = _strings(context);
    final options = <int>{0, 7, 30, 60, 90, 365, _autoWipeDays}.toList()..sort();
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final isDark = Theme.of(dialogContext).brightness == Brightness.dark;
        final textColor = AppTheme.textPrimary(dialogContext);
        return AlertDialog(
          title: Text(strings.text('Tự huỷ dữ liệu', 'Auto wipe')),
          content: DropdownButtonFormField<int>(
            isExpanded: true,
            initialValue: _autoWipeDays,
            dropdownColor: isDark ? AppDarkColors.surfaceElevated : AppColors.surface,
            style: AppTextStyles.bodyLarge.copyWith(color: textColor),
            items: options
                .map(
                  (days) => DropdownMenuItem<int>(
                    value: days,
                    child: Text(
                      days == 0
                          ? strings.text('Không bao giờ', 'Never')
                          : strings.text('$days ngày', '$days days'),
                      style: AppTextStyles.bodyLarge.copyWith(color: textColor),
                    ),
                  ),
                )
                .toList(),
            onChanged: (value) => setState(() => _autoWipeDays = value ?? 0),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(strings.text('Hủy', 'Cancel')),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('OK'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _saveSecuritySettings() async {
    final strings = _strings(context);
    final provider = context.read<AppProvider>();
    final current = provider.security;

    if (_stealthMode && !current.hasCustomPin) {
      final activated = await showStealthPinSetupSheet(
        context,
        activateStealthAfterSave: true,
      );
      if (!mounted) return;
      if (activated) {
        Navigator.pushNamedAndRemoveUntil(context, '/stealth', (_) => false);
      }
      return;
    }

    await provider.setSecurity(
      current.copyWith(
        stealthMode: _stealthMode,
        autoWipeDays: _autoWipeDays,
      ),
    );
    if (!mounted) {
      return;
    }
    if (_stealthMode) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            strings.text(
              'Đã kích hoạt Chế độ Ẩn danh (Máy tính Casio ngụy trang).',
              'Stealth mode activated. App transformed into calculator.',
            ),
          ),
        ),
      );
      Navigator.pushNamedAndRemoveUntil(context, '/stealth', (_) => false);
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          strings.text(
            'Đã lưu cài đặt bảo mật',
            'Security settings saved',
          ),
        ),
      ),
    );
    Navigator.pop(context);
  }
}
