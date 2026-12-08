import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../core/app_theme.dart';
import '../../../core/providers/app_provider.dart';
import '../../../services/native_alarm_bridge.dart';

/// Mở bảng thiết lập / đổi mã PIN riêng cho Máy tính Ẩn & Két sắt sinh tử (Nhóm 49).
/// Trả về `true` nếu người dùng đã lưu PIN thành công (và xác nhận bật Máy tính Ẩn
/// trong trường hợp `activateStealthAfterSave == true`).
Future<bool> showStealthPinSetupSheet(
  BuildContext context, {
  bool activateStealthAfterSave = false,
  String? initialHint,
}) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetCtx) => _StealthPinSetupSheet(
      activateStealthAfterSave: activateStealthAfterSave,
      initialHint: initialHint,
    ),
  );
  return saved == true;
}

/// Mở bảng khôi phục mã PIN Máy tính Ẩn / Két sắt (Nhóm 49):
/// - Kênh chính (#1): Gửi mã OTP 6 chữ số về Gmail đã đăng ký & đặt lại PIN mới.
/// - Kênh dự phòng ngoại tuyến (#2): Xác thực Vân tay / Khuôn mặt / Khóa màn hình máy.
/// Trả về `true` nếu đã khôi phục & đặt lại PIN thành công.
Future<bool> showStealthGmailRecoverySheet(
  BuildContext context, {
  bool darkSurface = false,
}) async {
  final recovered = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetCtx) => _StealthGmailRecoverySheet(darkSurface: darkSurface),
  );
  return recovered == true;
}

class _StealthPinSetupSheet extends StatefulWidget {
  const _StealthPinSetupSheet({
    required this.activateStealthAfterSave,
    this.initialHint,
  });

  final bool activateStealthAfterSave;
  final String? initialHint;

  @override
  State<_StealthPinSetupSheet> createState() => _StealthPinSetupSheetState();
}

class _StealthPinSetupSheetState extends State<_StealthPinSetupSheet> {
  final _realPinCtrl = TextEditingController();
  final _confirmPinCtrl = TextEditingController();
  final _duressPinCtrl = TextEditingController();
  final _pinHintCtrl = TextEditingController();

  bool _obscureReal = true;
  bool _obscureConfirm = true;
  bool _obscureDuress = true;
  bool _allowBiometricRecovery = true;
  bool _saving = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    final sec = context.read<AppProvider>().security;
    _pinHintCtrl.text = widget.initialHint ?? sec.pinHint;
    _allowBiometricRecovery = sec.allowBiometricRecovery;
  }

  @override
  void dispose() {
    _realPinCtrl.dispose();
    _confirmPinCtrl.dispose();
    _duressPinCtrl.dispose();
    _pinHintCtrl.dispose();
    super.dispose();
  }

  String? _validateInputs() {
    final real = _realPinCtrl.text.trim();
    final confirm = _confirmPinCtrl.text.trim();
    final duress = _duressPinCtrl.text.trim();

    if (!RegExp(r'^\d{4,8}$').hasMatch(real)) {
      return 'Mã PIN thật phải gồm từ 4 đến 8 chữ số.';
    }
    if (real != confirm) {
      return 'Mã PIN xác nhận không khớp với mã PIN thật.';
    }
    if (duress.isNotEmpty) {
      if (!RegExp(r'^\d{4,8}$').hasMatch(duress)) {
        return 'Mã PIN khẩn bí mật (nếu đặt) phải gồm từ 4 đến 8 chữ số.';
      }
      if (duress == real) {
        return 'Mã PIN khẩn bí mật tuyệt đối không được trùng với mã PIN thật!';
      }
    }
    final hint = _pinHintCtrl.text.trim();
    if (hint.isNotEmpty && hint.contains(real)) {
      return 'Không nên ghi trực tiếp mã PIN thật vào ô gợi ý để tránh lộ mật khẩu.';
    }
    return null;
  }

  Future<void> _handleSave() async {
    final validationError = _validateInputs();
    if (validationError != null) {
      setState(() => _errorText = validationError);
      return;
    }

    setState(() {
      _saving = true;
      _errorText = null;
    });

    final provider = context.read<AppProvider>();
    final current = provider.security;
    final real = _realPinCtrl.text.trim();
    final duress = _duressPinCtrl.text.trim();
    final hint = _pinHintCtrl.text.trim();

    try {
      // Lưu PIN mới trước (chưa ép bật stealthMode cho tới khi người dùng đọc hướng dẫn nếu đang kích hoạt mới)
      await provider.setSecurity(
        current.copyWith(
          realPin: real,
          duressPin: duress.isNotEmpty ? duress : current.duressPin,
          stealthMode: widget.activateStealthAfterSave ? false : current.stealthMode,
          pinHint: hint,
          allowBiometricRecovery: _allowBiometricRecovery,
          hasRemoteRealPin: true,
          hasRemoteDuressPin: duress.isNotEmpty || current.hasRemoteDuressPin,
        ),
      );

      if (!mounted) return;

      if (!widget.activateStealthAfterSave) {
        Navigator.of(context).pop(true);
        return;
      }

      // Hiện hộp thoại xác nhận hướng dẫn mở khóa ngắn gọn trước khi chuyển sang Máy tính Ẩn
      final maskedGmail = provider.maskedRecoveryGmail;
      final confirmEnter = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogCtx) => AlertDialog(
          key: const Key('stealth_activation_guide_dialog'),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: const Row(
            children: [
              Icon(Icons.calculate_rounded, color: AppColors.primary, size: 24),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Đã lưu mã PIN riêng!',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Cách mở lại SafeSolo từ Máy tính ẩn:',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                ),
                const SizedBox(height: 6),
                const Text(
                  '• Gõ mã PIN bạn vừa đặt trên màn hình máy tính rồi bấm dấu "=".',
                  style: TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Nếu lỡ quên mã PIN:',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                ),
                const SizedBox(height: 4),
                Text(
                  maskedGmail.isNotEmpty
                      ? '• Nhấn giữ chữ "Máy tính" ở góc trên bên trái màn hình để nhận mã OTP 6 số qua Gmail ($maskedGmail) hoặc mở bằng Vân tay / Khóa màn hình máy.'
                      : '• Nhấn giữ chữ "Máy tính" ở góc trên bên trái màn hình để mở khóa bằng Vân tay / Khóa màn hình máy.',
                  style: const TextStyle(fontSize: 13),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(false),
              child: const Text('Lưu PIN, chưa bật'),
            ),
            ElevatedButton(
              key: const Key('stealth_confirm_enter_btn'),
              onPressed: () => Navigator.of(dialogCtx).pop(true),
              child: const Text('Bật Máy tính ẩn ngay'),
            ),
          ],
        ),
      );

      if (!mounted) return;
      if (confirmEnter == true) {
        await provider.setSecurity(
          provider.security.copyWith(stealthMode: true),
        );
        if (!mounted) return;
        Navigator.of(context).pop(true);
      } else {
        Navigator.of(context).pop(false);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorText = e.toString().replaceFirst('Exception: ', '');
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? AppDarkColors.surfaceElevated : AppColors.surface;
    final inputBg = isDark ? AppDarkColors.input : AppColors.backgroundAlt;
    final borderCol = isDark ? AppDarkColors.border : AppColors.border;
    final textPri = AppTheme.textPrimary(context);
    final textSec = AppTheme.textSecondary(context);
    final provider = context.watch<AppProvider>();
    final maskedGmail = provider.maskedRecoveryGmail;
    final hasExistingPin = provider.security.hasCustomPin;

    return Padding(
      padding: EdgeInsets.only(
        left: 12,
        right: 12,
        top: 12,
        bottom: MediaQuery.of(context).viewInsets.bottom + 12,
      ),
      child: Container(
        decoration: BoxDecoration(
          color: sheetBg,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: borderCol),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: borderCol,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(
                      Icons.pin_rounded,
                      color: AppColors.primary,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          hasExistingPin
                              ? 'Đổi mã PIN Máy tính ẩn & Két sắt'
                              : 'Thiết lập mã PIN Máy tính ẩn',
                          style: AppTextStyles.h3.copyWith(color: textPri),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Tự chọn mật khẩu 4–8 chữ số của riêng bạn thay vì dùng mã mặc định.',
                          style: AppTextStyles.caption.copyWith(color: textSec),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Banner Gmail khôi phục
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: (isDark ? const Color(0xFF0C4A6E) : const Color(0xFFE0F2FE))
                      .withValues(alpha: isDark ? 0.35 : 0.7),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: const Color(0xFF0284C7).withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.mark_email_read_outlined,
                      color: Color(0xFF0284C7),
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        maskedGmail.isNotEmpty
                            ? 'Gmail khôi phục khi quên PIN: $maskedGmail. Bạn luôn có thể nhấn giữ chữ "Máy tính" để nhận mã OTP 6 số về Gmail này.'
                            : 'Tài khoản chưa liên kết Gmail. Hãy bật mục Vân tay / Khóa màn hình bên dưới để mở khóa nếu lỡ quên PIN.',
                        style: AppTextStyles.caption.copyWith(
                          color: isDark ? const Color(0xFFBAE6FD) : const Color(0xFF0C4A6E),
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              _buildPinField(
                fieldKey: const Key('stealth_setup_real_pin'),
                controller: _realPinCtrl,
                label: 'Mã PIN thật (4–8 chữ số) *',
                hint: 'VD: 250899',
                obscure: _obscureReal,
                onToggleObscure: () => setState(() => _obscureReal = !_obscureReal),
                inputBg: inputBg,
                borderCol: borderCol,
                textPri: textPri,
              ),
              const SizedBox(height: 12),

              _buildPinField(
                fieldKey: const Key('stealth_setup_confirm_pin'),
                controller: _confirmPinCtrl,
                label: 'Nhập lại mã PIN thật *',
                hint: 'Gõ lại giống mã PIN ở trên',
                obscure: _obscureConfirm,
                onToggleObscure: () => setState(() => _obscureConfirm = !_obscureConfirm),
                inputBg: inputBg,
                borderCol: borderCol,
                textPri: textPri,
              ),
              const SizedBox(height: 12),

              _buildPinField(
                fieldKey: const Key('stealth_setup_duress_pin'),
                controller: _duressPinCtrl,
                label: 'Mã PIN khẩn bí mật (tùy chọn)',
                hint: 'Khác mã PIN thật — gửi SOS ngầm nếu bị ép',
                obscure: _obscureDuress,
                onToggleObscure: () => setState(() => _obscureDuress = !_obscureDuress),
                inputBg: inputBg,
                borderCol: borderCol,
                textPri: textPri,
                prefixIcon: Icons.shield_outlined,
              ),
              const SizedBox(height: 12),

              TextField(
                key: const Key('stealth_setup_pin_hint'),
                controller: _pinHintCtrl,
                maxLength: 60,
                style: TextStyle(color: textPri, fontSize: 14),
                decoration: InputDecoration(
                  labelText: 'Gợi ý nhớ mã PIN (tùy chọn)',
                  hintText: 'VD: Ngày sinh mẹ hoặc 6 số cuối biển xe',
                  prefixIcon: const Icon(Icons.lightbulb_outline_rounded, size: 20),
                  counterText: '',
                  filled: true,
                  fillColor: inputBg,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: borderCol),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: borderCol),
                  ),
                ),
              ),
              const SizedBox(height: 10),

              SwitchListTile.adaptive(
                key: const Key('stealth_setup_biometric_switch'),
                contentPadding: EdgeInsets.zero,
                value: _allowBiometricRecovery,
                onChanged: (v) => setState(() => _allowBiometricRecovery = v),
                title: Text(
                  'Cho phép mở bằng Vân tay / Khóa máy khi mất mạng',
                  style: AppTextStyles.bodyStrong.copyWith(color: textPri, fontSize: 13.5),
                ),
                subtitle: Text(
                  'Dự phòng an toàn nếu điện thoại không có Internet để nhận Gmail OTP.',
                  style: AppTextStyles.caption.copyWith(color: textSec),
                ),
              ),

              if (_errorText != null) ...[
                const SizedBox(height: 8),
                Container(
                  key: const Key('stealth_setup_error_text'),
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.destructive.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppColors.destructive.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Text(
                    _errorText!,
                    style: const TextStyle(
                      color: AppColors.destructive,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],

              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _saving ? null : () => Navigator.of(context).pop(false),
                      child: const Text('Hủy'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton.icon(
                      key: const Key('stealth_setup_save_btn'),
                      onPressed: _saving ? null : _handleSave,
                      icon: _saving
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.check_circle_outline_rounded, size: 18),
                      label: Text(
                        widget.activateStealthAfterSave
                            ? 'Lưu PIN & Tiếp tục'
                            : 'Lưu mã PIN',
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPinField({
    required Key fieldKey,
    required TextEditingController controller,
    required String label,
    required String hint,
    required bool obscure,
    required VoidCallback onToggleObscure,
    required Color inputBg,
    required Color borderCol,
    required Color textPri,
    IconData prefixIcon = Icons.lock_outline_rounded,
  }) {
    return TextField(
      key: fieldKey,
      controller: controller,
      keyboardType: TextInputType.number,
      obscureText: obscure,
      maxLength: 8,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      style: TextStyle(
        color: textPri,
        fontSize: 16,
        letterSpacing: obscure ? 4 : 2,
        fontWeight: FontWeight.w600,
      ),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        counterText: '',
        prefixIcon: Icon(prefixIcon, size: 20),
        suffixIcon: IconButton(
          onPressed: onToggleObscure,
          icon: Icon(
            obscure ? Icons.visibility_off_outlined : Icons.visibility_outlined,
            size: 20,
          ),
        ),
        filled: true,
        fillColor: inputBg,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: borderCol),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: borderCol),
        ),
      ),
    );
  }
}

class _StealthGmailRecoverySheet extends StatefulWidget {
  const _StealthGmailRecoverySheet({required this.darkSurface});

  final bool darkSurface;

  @override
  State<_StealthGmailRecoverySheet> createState() => _StealthGmailRecoverySheetState();
}

class _StealthGmailRecoverySheetState extends State<_StealthGmailRecoverySheet> {
  final _otpCtrl = TextEditingController();
  final _newPinCtrl = TextEditingController();
  final _confirmPinCtrl = TextEditingController();
  final _hintCtrl = TextEditingController();

  bool _sendingOtp = false;
  bool _submitting = false;
  bool _otpSent = false;
  bool _biometricVerified = false;
  bool _obscurePin = true;
  int _resendSeconds = 0;
  Timer? _cooldownTimer;
  String? _statusMessage;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _hintCtrl.text = context.read<AppProvider>().security.pinHint;
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _otpCtrl.dispose();
    _newPinCtrl.dispose();
    _confirmPinCtrl.dispose();
    _hintCtrl.dispose();
    super.dispose();
  }

  void _startCooldown([int seconds = 60]) {
    _cooldownTimer?.cancel();
    setState(() => _resendSeconds = seconds);
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_resendSeconds <= 1) {
        timer.cancel();
        setState(() => _resendSeconds = 0);
      } else {
        setState(() => _resendSeconds -= 1);
      }
    });
  }

  Future<void> _sendGmailOtp() async {
    setState(() {
      _sendingOtp = true;
      _errorMessage = null;
      _statusMessage = null;
    });
    try {
      final res = await context.read<AppProvider>().sendStealthRecoveryGmailOtp();
      if (!mounted) return;
      final masked = (res['maskedEmail'] ?? context.read<AppProvider>().maskedRecoveryGmail).toString();
      final msg = (res['message'] ?? '').toString().trim();
      setState(() {
        _otpSent = true;
        _sendingOtp = false;
        _statusMessage = msg.isNotEmpty
            ? msg
            : 'Đã gửi mã OTP 6 chữ số về Gmail $masked (hiệu lực 10 phút).';
      });
      _startCooldown(60);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _sendingOtp = false;
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _submitGmailReset() async {
    final otp = _otpCtrl.text.trim();
    final newPin = _newPinCtrl.text.trim();
    final confirmPin = _confirmPinCtrl.text.trim();

    if (!RegExp(r'^\d{6}$').hasMatch(otp)) {
      setState(() => _errorMessage = 'Vui lòng nhập đủ 6 chữ số mã OTP đã gửi về Gmail.');
      return;
    }
    if (!RegExp(r'^\d{4,8}$').hasMatch(newPin)) {
      setState(() => _errorMessage = 'Mã PIN mới phải gồm từ 4 đến 8 chữ số.');
      return;
    }
    if (newPin != confirmPin) {
      setState(() => _errorMessage = 'Mã PIN xác nhận không khớp.');
      return;
    }

    setState(() {
      _submitting = true;
      _errorMessage = null;
    });
    try {
      await context.read<AppProvider>().recoverStealthPinWithGmailOtp(
        otpCode: otp,
        newRealPin: newPin,
        newPinHint: _hintCtrl.text.trim(),
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _authenticateWithBiometric() async {
    setState(() {
      _errorMessage = null;
      _statusMessage = null;
    });
    final result = await NativeAlarmBridge.instance.authenticateDeviceOwner(
      title: 'Mở khóa SafeSolo bằng thiết bị',
      subtitle: 'Xác nhận Vân tay, Khuôn mặt hoặc Mật khẩu màn hình để đặt lại PIN',
    );
    if (!mounted) return;

    if (result['authenticated'] == true) {
      setState(() {
        _biometricVerified = true;
        _statusMessage = 'Đã xác minh chủ máy thành công! Hãy đặt mã PIN mới để mở khóa.';
      });
      return;
    }

    final code = (result['code'] ?? '').toString();
    if (code == 'USER_CANCELLED') return;

    final friendly = switch (code) {
      'NO_DEVICE_CREDENTIAL' =>
        'Điện thoại này chưa bật khóa màn hình / vân tay. Hãy dùng kênh mã OTP Gmail ở trên.',
      'UNAVAILABLE' || 'WEB' =>
        'Thiết bị không hỗ trợ xác thực sinh trắc học. Hãy dùng mã OTP Gmail ở trên.',
      _ =>
        'Chưa xác minh được bằng Vân tay / Khóa máy. Vui lòng thử lại hoặc dùng mã OTP Gmail.',
    };
    setState(() => _errorMessage = friendly);
  }

  Future<void> _submitBiometricReset() async {
    final newPin = _newPinCtrl.text.trim();
    final confirmPin = _confirmPinCtrl.text.trim();

    if (!RegExp(r'^\d{4,8}$').hasMatch(newPin)) {
      setState(() => _errorMessage = 'Mã PIN mới phải gồm từ 4 đến 8 chữ số.');
      return;
    }
    if (newPin != confirmPin) {
      setState(() => _errorMessage = 'Mã PIN xác nhận không khớp.');
      return;
    }

    setState(() {
      _submitting = true;
      _errorMessage = null;
    });
    try {
      await context.read<AppProvider>().completeBiometricPinReset(
        newRealPin: newPin,
        newPinHint: _hintCtrl.text.trim(),
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.darkSurface || Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? const Color(0xFF1E293B) : AppColors.surface;
    final inputBg = isDark ? const Color(0xFF0F172A) : AppColors.backgroundAlt;
    final borderCol = isDark ? const Color(0xFF334155) : AppColors.border;
    final textPri = isDark ? Colors.white : AppColors.textPrimary;
    final textSec = isDark ? const Color(0xFF94A3B8) : AppColors.textSecondary;

    final provider = context.watch<AppProvider>();
    final maskedGmail = provider.maskedRecoveryGmail;
    final allowBiometric = provider.security.allowBiometricRecovery;

    return Padding(
      padding: EdgeInsets.only(
        left: 12,
        right: 12,
        top: 12,
        bottom: MediaQuery.of(context).viewInsets.bottom + 12,
      ),
      child: Container(
        decoration: BoxDecoration(
          color: sheetBg,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: borderCol),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: borderCol,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0284C7).withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(
                      Icons.mark_email_unread_rounded,
                      color: Color(0xFF38BDF8),
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Khôi phục mật khẩu Máy tính ẩn',
                          style: TextStyle(
                            color: textPri,
                            fontSize: 16.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Ưu tiên nhận mã OTP 6 số qua Gmail, dự phòng Vân tay khi mất mạng.',
                          style: TextStyle(color: textSec, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              if (_statusMessage != null) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(11),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: const Color(0xFF10B981).withValues(alpha: 0.45),
                    ),
                  ),
                  child: Text(
                    _statusMessage!,
                    style: TextStyle(
                      color: isDark ? const Color(0xFF6EE7B7) : const Color(0xFF065F46),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],

              if (_errorMessage != null) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(11),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: AppColors.destructive.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppColors.destructive.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Text(
                    _errorMessage!,
                    style: TextStyle(
                      color: isDark ? const Color(0xFFFCA5A5) : AppColors.destructive,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],

              if (!_biometricVerified) ...[
                // Kênh chính #1: Gmail OTP 6 chữ số
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: inputBg,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: borderCol),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.email_rounded, color: Color(0xFF38BDF8), size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Cách 1: Nhận mã OTP 6 số qua Gmail',
                              style: TextStyle(
                                color: textPri,
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        maskedGmail.isNotEmpty
                            ? 'Gmail đăng ký: $maskedGmail'
                            : 'Tài khoản chưa có địa chỉ Gmail đăng ký.',
                        style: TextStyle(color: textSec, fontSize: 12.5),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          key: const Key('recovery_send_gmail_otp_btn'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF0284C7),
                            foregroundColor: Colors.white,
                          ),
                          onPressed: (maskedGmail.isEmpty || _sendingOtp || _resendSeconds > 0)
                              ? null
                              : _sendGmailOtp,
                          icon: _sendingOtp
                              ? const SizedBox(
                                  width: 15,
                                  height: 15,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.send_rounded, size: 17),
                          label: Text(
                            _resendSeconds > 0
                                ? 'Gửi lại mã sau ${_resendSeconds}s'
                                : (_otpSent ? 'Gửi lại mã OTP về Gmail' : 'Gửi mã OTP 6 số về Gmail'),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const Key('recovery_otp_input'),
                        controller: _otpCtrl,
                        keyboardType: TextInputType.number,
                        maxLength: 6,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        style: TextStyle(
                          color: textPri,
                          fontSize: 18,
                          letterSpacing: 6,
                          fontWeight: FontWeight.w700,
                        ),
                        decoration: InputDecoration(
                          labelText: 'Mã OTP 6 số từ Gmail',
                          labelStyle: TextStyle(color: textSec),
                          hintText: 'Nhập 6 chữ số...',
                          hintStyle: TextStyle(color: textSec.withValues(alpha: 0.6), letterSpacing: 0),
                          counterText: '',
                          filled: true,
                          fillColor: sheetBg,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                      const SizedBox(height: 10),
                      _buildNewPinFields(
                        sheetBg: sheetBg,
                        textPri: textPri,
                        textSec: textSec,
                        newPinKey: const Key('recovery_new_pin_input'),
                        confirmPinKey: const Key('recovery_confirm_pin_input'),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          key: const Key('recovery_submit_gmail_btn'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF10B981),
                            foregroundColor: Colors.white,
                          ),
                          onPressed: _submitting ? null : _submitGmailReset,
                          icon: _submitting
                              ? const SizedBox(
                                  width: 15,
                                  height: 15,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.verified_user_rounded, size: 18),
                          label: const Text('Xác minh Gmail & Đặt lại PIN'),
                        ),
                      ),
                    ],
                  ),
                ),

                if (allowBiometric) ...[
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(child: Divider(color: borderCol)),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Text(
                          'Hoặc khi không có mạng',
                          style: TextStyle(color: textSec, fontSize: 11.5),
                        ),
                      ),
                      Expanded(child: Divider(color: borderCol)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      key: const Key('recovery_biometric_btn'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: isDark ? const Color(0xFFBAE6FD) : AppColors.primary,
                        side: BorderSide(color: borderCol),
                        padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 14),
                      ),
                      onPressed: _submitting ? null : _authenticateWithBiometric,
                      icon: const Icon(Icons.fingerprint_rounded, size: 22),
                      label: const Text('Mở bằng Vân tay / Khóa màn hình máy'),
                    ),
                  ),
                ],
              ] else ...[
                // Đã xác thực Vân tay / Khóa máy thành công -> Đặt PIN mới ngay
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: inputBg,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.5)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Đặt mã PIN mới sau khi xác minh chủ máy',
                        style: TextStyle(
                          color: textPri,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                      _buildNewPinFields(
                        sheetBg: sheetBg,
                        textPri: textPri,
                        textSec: textSec,
                        newPinKey: const Key('recovery_bio_new_pin_input'),
                        confirmPinKey: const Key('recovery_bio_confirm_pin_input'),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          key: const Key('recovery_bio_save_btn'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF10B981),
                            foregroundColor: Colors.white,
                          ),
                          onPressed: _submitting ? null : _submitBiometricReset,
                          icon: const Icon(Icons.lock_open_rounded, size: 18),
                          label: const Text('Lưu PIN mới & Mở khóa'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: Text('Đóng', style: TextStyle(color: textSec)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNewPinFields({
    required Color sheetBg,
    required Color textPri,
    required Color textSec,
    required Key newPinKey,
    required Key confirmPinKey,
  }) {
    return Column(
      children: [
        TextField(
          key: newPinKey,
          controller: _newPinCtrl,
          keyboardType: TextInputType.number,
          obscureText: _obscurePin,
          maxLength: 8,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          style: TextStyle(
            color: textPri,
            fontSize: 16,
            letterSpacing: _obscurePin ? 4 : 2,
          ),
          decoration: InputDecoration(
            labelText: 'Mã PIN mới (4–8 chữ số)',
            labelStyle: TextStyle(color: textSec),
            counterText: '',
            filled: true,
            fillColor: sheetBg,
            suffixIcon: IconButton(
              onPressed: () => setState(() => _obscurePin = !_obscurePin),
              icon: Icon(
                _obscurePin ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                color: textSec,
                size: 20,
              ),
            ),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          key: confirmPinKey,
          controller: _confirmPinCtrl,
          keyboardType: TextInputType.number,
          obscureText: _obscurePin,
          maxLength: 8,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          style: TextStyle(
            color: textPri,
            fontSize: 16,
            letterSpacing: _obscurePin ? 4 : 2,
          ),
          decoration: InputDecoration(
            labelText: 'Nhập lại mã PIN mới',
            labelStyle: TextStyle(color: textSec),
            counterText: '',
            filled: true,
            fillColor: sheetBg,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const Key('recovery_new_hint_input'),
          controller: _hintCtrl,
          maxLength: 60,
          style: TextStyle(color: textPri, fontSize: 13.5),
          decoration: InputDecoration(
            labelText: 'Gợi ý nhớ mã PIN (tùy chọn)',
            labelStyle: TextStyle(color: textSec),
            counterText: '',
            filled: true,
            fillColor: sheetBg,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
      ],
    );
  }
}
