import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_language.dart';
import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../../core/constants.dart';
import '../../core/providers/app_provider.dart';
import '../../services/native_auth_bridge.dart';
import '../friends/universal_qr_scanner_screen.dart';
import 'widgets/otp_pin_field.dart';

enum _AuthMethod { gmail, password, telegram }

class AuthPage extends StatefulWidget {
  const AuthPage({super.key});

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  // 0 = Login, 1 = Register
  int _portalMode = 0;
  _AuthMethod _method = _AuthMethod.gmail;

  // Gmail OTP state
  final _gmailController = TextEditingController();
  final _gmailOtpKey = GlobalKey<OtpPinFieldState>();
  int _gmailStep = 0; // 0 = enter Gmail, 1 = enter 6-digit OTP
  String _gmailOtpCode = '';
  String _gmailMaskedTarget = '';
  String _gmailDeliveryMode = '';
  bool _gmailTrustDevice = true;
  bool _isSendingGmailOtp = false;
  bool _isVerifyingGmailOtp = false;
  String? _gmailError;
  String? _gmailNotice;
  int _gmailResendCooldown = 0;
  int _gmailOtpExpirySeconds = 0;
  Timer? _gmailTimer;

  // Password login state
  final _pwdIdentifierController = TextEditingController();
  final _pwdPasswordController = TextEditingController();
  bool _obscurePassword = true;
  bool _pwdTrustDevice = true;
  bool _isLoggingInPassword = false;
  String? _passwordError;

  // Telegram OTP + 1-Tap QR Login state (Nhóm 42)
  final _teleIdController = TextEditingController();
  final _teleOtpKey = GlobalKey<OtpPinFieldState>();
  int _teleStep = 0;
  String _teleOtpCode = '';
  bool _isSendingTeleOtp = false;
  bool _isVerifyingTeleOtp = false;
  bool _showManualTeleOtp = false;
  String? _teleError;
  String? _teleNotice;
  String? _teleQrSessionId;
  String? _teleQrDeepLink;
  int _teleQrRemainingSec = 0;
  bool _isCreatingTeleQr = false;
  Timer? _teleQrTimer;

  // Trusted Biometric quick login state
  bool _isBiometricUnlocking = false;
  String? _biometricError;

  // 1-Tap Google / Gmail native login state
  bool _isGoogleOneTapBusy = false;

  // Registration state
  final _regFormKey = GlobalKey<FormState>();
  final _regNameController = TextEditingController();
  final _regEmailController = TextEditingController();
  final _regPhoneController = TextEditingController();
  final _regPasswordController = TextEditingController();
  final _regConfirmPwdController = TextEditingController();
  final _regEmergencyNameController = TextEditingController();
  final _regEmergencyPhoneController = TextEditingController();
  final _regAllergiesController = TextEditingController();
  bool _obscureRegPwd = true;
  bool _obscureRegConfirm = true;
  int _regIntervalMinutes = 1440; // 24h default
  bool _regShowEmergencyOptional = false;
  bool _regShowMedicalOptional = false;
  String? _regSelectedBloodType; // Mặc định null — không tự pick nhóm máu sẵn
  static const List<String> _regBloodTypes = ['A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-'];
  bool _isRegistering = false;
  String? _regError;

  @override
  void initState() {
    super.initState();
    NativeAuthBridge.registerMagicLinkHandler(_handleMagicLinkLogin);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final provider = context.read<AppProvider>();
      if (_gmailController.text.isEmpty && provider.recentGmailAccounts.isNotEmpty) {
        setState(() {
          _gmailController.text = provider.recentGmailAccounts.first;
        });
      }
      final pending = await NativeAuthBridge.consumePendingAuthMagicLink();
      if (pending != null && mounted) {
        _handleMagicLinkLogin(pending['email']!, pending['token']!);
      }
    });
  }

  @override
  void dispose() {
    NativeAuthBridge.registerMagicLinkHandler(null);
    _gmailTimer?.cancel();
    _teleQrTimer?.cancel();
    _gmailController.dispose();
    _pwdIdentifierController.dispose();
    _pwdPasswordController.dispose();
    _teleIdController.dispose();
    _regNameController.dispose();
    _regEmailController.dispose();
    _regPhoneController.dispose();
    _regPasswordController.dispose();
    _regConfirmPwdController.dispose();
    _regEmergencyNameController.dispose();
    _regEmergencyPhoneController.dispose();
    _regAllergiesController.dispose();
    super.dispose();
  }

  AppStrings _strings(BuildContext context) {
    return AppStrings(context.read<AppProvider>().language);
  }

  String _friendlyError(Object err) {
    var msg = err.toString().trim();
    msg = msg.replaceFirst(RegExp(r'^Exception:\s*'), '');
    msg = msg.replaceFirst(RegExp(r'^ApiException\(\d+\):\s*'), '');
    if (msg.contains('SocketException') || msg.contains('ClientException') || msg.contains('Connection refused')) {
      return 'Không thể kết nối máy chủ SafeSolo (${AppConstants.backendBaseUrl}). Hãy kiểm tra Wi-Fi hoặc bấm biểu tượng cài đặt máy chủ góc trên.';
    }
    if (msg.contains('TimeoutException')) {
      return 'Kết nối máy chủ quá thời gian chờ. Vui lòng thử lại.';
    }
    return msg;
  }

  bool _isValidEmail(String value) {
    final trimmed = value.trim();
    return RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$').hasMatch(trimmed);
  }

  String _maskEmailLocal(String email) {
    final clean = email.trim().toLowerCase();
    final parts = clean.split('@');
    if (parts.length != 2) return clean;
    final local = parts[0];
    if (local.length <= 2) return '${local.isEmpty ? '*' : local[0]}***@${parts[1]}';
    return '${local.substring(0, 2)}***${local.substring(local.length - 1)}@${parts[1]}';
  }

  void _startGmailCountdowns({int cooldown = 60, int expiry = 300}) {
    _gmailTimer?.cancel();
    setState(() {
      _gmailResendCooldown = cooldown;
      _gmailOtpExpirySeconds = expiry;
    });
    _gmailTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() {
        if (_gmailResendCooldown > 0) _gmailResendCooldown -= 1;
        if (_gmailOtpExpirySeconds > 0) _gmailOtpExpirySeconds -= 1;
        if (_gmailResendCooldown <= 0 && _gmailOtpExpirySeconds <= 0) {
          timer.cancel();
        }
      });
    });
  }

  String _formatMmSs(int totalSeconds) {
    final s = totalSeconds < 0 ? 0 : totalSeconds;
    final m = (s ~/ 60).toString().padLeft(2, '0');
    final rem = (s % 60).toString().padLeft(2, '0');
    return '$m:$rem';
  }

  void _switchMethod(_AuthMethod next) {
    if (_method == next) return;
    // Sync entered email conveniently between Gmail & Password tabs
    if (next == _AuthMethod.password &&
        _pwdIdentifierController.text.trim().isEmpty &&
        _gmailController.text.trim().isNotEmpty) {
      _pwdIdentifierController.text = _gmailController.text.trim();
    } else if (next == _AuthMethod.gmail &&
        _gmailController.text.trim().isEmpty &&
        _pwdIdentifierController.text.trim().contains('@')) {
      _gmailController.text = _pwdIdentifierController.text.trim();
    }
    setState(() {
      _method = next;
      _gmailError = null;
      _passwordError = null;
      _teleError = null;
    });
  }

  Future<void> _sendGmailOtp() async {
    final email = _gmailController.text.trim().toLowerCase();
    if (!_isValidEmail(email)) {
      setState(() {
        _gmailError = 'Vui lòng nhập địa chỉ Gmail hợp lệ (ví dụ: tenban@gmail.com).';
      });
      return;
    }

    setState(() {
      _isSendingGmailOtp = true;
      _gmailError = null;
      _gmailNotice = null;
    });

    try {
      final provider = context.read<AppProvider>();
      final res = await provider.sendGmailOtp(email);
      final data = res['data'] as Map<String, dynamic>? ?? res;
      final masked = (data['maskedEmail'] ?? _maskEmailLocal(email)).toString();
      final cooldown = (data['cooldownSeconds'] as num?)?.toInt() ?? 60;
      final expiry = (data['expiresInSeconds'] as num?)?.toInt() ?? 300;
      final delivery = data['emailDelivery'] as Map<String, dynamic>?;
      final mode = (delivery?['mode'] ?? '').toString();

      if (!mounted) return;
      setState(() {
        _gmailStep = 1;
        _gmailOtpCode = '';
        _gmailMaskedTarget = masked;
        _gmailDeliveryMode = mode;
        _gmailNotice = (data['message'] ?? 'Đã gửi mã OTP 6 số tới $masked').toString();
      });
      _gmailOtpKey.currentState?.clear();
      _startGmailCountdowns(cooldown: cooldown, expiry: expiry);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _gmailError = _friendlyError(e);
      });
    } finally {
      if (mounted) setState(() => _isSendingGmailOtp = false);
    }
  }

  Future<void> _handleMagicLinkLogin(String email, String token) async {
    if (!mounted || _isVerifyingGmailOtp || _isGoogleOneTapBusy) return;
    setState(() {
      _portalMode = 0;
      _method = _AuthMethod.gmail;
      _gmailController.text = email;
      _isVerifyingGmailOtp = true;
      _gmailError = null;
      _gmailNotice = 'Đang tự động xác thực Gmail $email...';
    });
    try {
      await context.read<AppProvider>().verifyGmailMagicLink(
        email: email,
        token: token,
        trustDevice: _gmailTrustDevice,
      );
      _gmailTimer?.cancel();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFF059669),
          content: Text('Đăng nhập 1 chạm Gmail thành công!'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _gmailError = _friendlyError(e));
    } finally {
      if (mounted) setState(() => _isVerifyingGmailOtp = false);
    }
  }

  Future<void> _handleOneTapGoogleSignIn() async {
    if (_isGoogleOneTapBusy || _isSendingGmailOtp) return;
    setState(() {
      _isGoogleOneTapBusy = true;
      _gmailError = null;
      _gmailNotice = null;
    });

    try {
      final provider = context.read<AppProvider>();

      // Engine 1: Native Android Credential Manager (Google One-Tap Sign-In -> 1 chạm vào thẳng app)
      final webClientId = await provider.fetchGoogleWebClientId();
      if (webClientId.isNotEmpty) {
        final googleRes = await NativeAuthBridge.signInWithGoogle(
          webClientId: webClientId,
        );
        if (googleRes.success && (googleRes.idToken ?? '').isNotEmpty) {
          await provider.loginWithGoogleIdToken(
            idToken: googleRes.idToken!,
            fallbackEmail: googleRes.email ?? '',
            trustDevice: _gmailTrustDevice,
          );
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: const Color(0xFF059669),
              content: Text('Chào mừng ${googleRes.displayName ?? googleRes.email ?? 'bạn'} quay lại SafeSolo!'),
            ),
          );
          return;
        }
        if (googleRes.code == 'CANCELLED') {
          return;
        }
      }

      // Engine 2: Native Android Google Account Chooser (chọn Gmail sẵn trên máy không cần gõ tay)
      // + tự gửi nút Đăng nhập 1 chạm về Gmail
      final picked = await NativeAuthBridge.pickGoogleAccount();
      if (!mounted) return;
      if (picked.selected && (picked.email ?? '').isNotEmpty) {
        setState(() {
          _gmailController.text = picked.email!;
          _gmailError = null;
          _isGoogleOneTapBusy = false;
        });
        await _sendGmailOtp();
        return;
      }
      if (picked.code != 'CANCELLED') {
        setState(() {
          _gmailError = 'Máy chưa có tài khoản Google khả dụng hoặc chưa cấp Google OAuth. Hãy nhập nhanh Gmail ở bên dưới.';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _gmailError = _friendlyError(e));
    } finally {
      if (mounted) setState(() => _isGoogleOneTapBusy = false);
    }
  }

  Future<void> _verifyGmailOtp([String? submittedCode]) async {
    final email = _gmailController.text.trim().toLowerCase();
    final otp = (submittedCode ?? _gmailOtpCode).replaceAll(RegExp(r'\D'), '');
    if (otp.length != 6) {
      setState(() => _gmailError = 'Vui lòng nhập đủ 6 chữ số OTP được gửi trong Gmail.');
      return;
    }
    if (_isVerifyingGmailOtp) return;

    setState(() {
      _isVerifyingGmailOtp = true;
      _gmailError = null;
    });

    try {
      final provider = context.read<AppProvider>();
      await provider.verifyGmailOtp(
        email: email,
        otp: otp,
        trustDevice: _gmailTrustDevice,
      );
      _gmailTimer?.cancel();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFF059669),
          content: Text('Đăng nhập Gmail an toàn thành công!'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _gmailError = _friendlyError(e);
      });
      _gmailOtpKey.currentState?.clear();
      _gmailOtpCode = '';
    } finally {
      if (mounted) setState(() => _isVerifyingGmailOtp = false);
    }
  }

  Future<void> _pasteOtpToField(GlobalKey<OtpPinFieldState> fieldKey) async {
    final clip = await Clipboard.getData(Clipboard.kTextPlain);
    final raw = clip?.text ?? '';
    final match = RegExp(r'\d{6}').firstMatch(raw);
    if (match == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Không tìm thấy mã 6 chữ số nào trong bộ nhớ tạm.')),
      );
      return;
    }
    fieldKey.currentState?.setCode(match.group(0)!);
  }

  Future<void> _openGmailInbox() async {
    final opened = await NativeAuthBridge.openGmailApp();
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Hãy mở ứng dụng Gmail trên điện thoại để lấy mã 6 số.')),
      );
    }
  }

  Future<void> _handleTrustedBiometricLogin() async {
    if (_isBiometricUnlocking) return;
    setState(() {
      _isBiometricUnlocking = true;
      _biometricError = null;
    });

    try {
      await context.read<AppProvider>().loginWithTrustedDevice();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFF059669),
          content: Text('Mở khóa thiết bị tin cậy thành công!'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _biometricError = _friendlyError(e);
      });
    } finally {
      if (mounted) setState(() => _isBiometricUnlocking = false);
    }
  }

  Future<void> _handlePasswordLogin() async {
    final id = _pwdIdentifierController.text.trim();
    final pwd = _pwdPasswordController.text;
    if (id.isEmpty) {
      setState(() => _passwordError = 'Vui lòng nhập Gmail hoặc Số điện thoại.');
      return;
    }
    if (pwd.isEmpty) {
      setState(() => _passwordError = 'Vui lòng nhập mật khẩu.');
      return;
    }

    setState(() {
      _isLoggingInPassword = true;
      _passwordError = null;
    });

    try {
      await context.read<AppProvider>().loginWithPassword(
        identifier: id,
        password: pwd,
        rememberMe: true,
        trustDevice: _pwdTrustDevice,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFF059669),
          content: Text('Đăng nhập tài khoản thành công!'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _passwordError = _friendlyError(e));
    } finally {
      if (mounted) setState(() => _isLoggingInPassword = false);
    }
  }

  Future<void> _startTelegramQrLoginSession() async {
    if (_isCreatingTeleQr) return;
    _teleQrTimer?.cancel();
    setState(() {
      _isCreatingTeleQr = true;
      _teleError = null;
      _teleNotice = null;
    });
    try {
      final data = await context.read<AppProvider>().createTelegramQrSession(mode: 'LOGIN');
      if (!mounted) return;
      final sid = data['sessionId']?.toString();
      final link = data['deepLink']?.toString();
      final ttl = (data['ttlSeconds'] as num?)?.toInt() ?? 300;
      setState(() {
        _teleQrSessionId = sid;
        _teleQrDeepLink = link;
        _teleQrRemainingSec = ttl;
        _isCreatingTeleQr = false;
      });
      if (sid != null && sid.isNotEmpty) {
        _teleQrTimer = Timer.periodic(const Duration(seconds: 3), (_) async {
          if (!mounted || _teleQrSessionId == null) {
            _teleQrTimer?.cancel();
            return;
          }
          try {
            final res = await context.read<AppProvider>().pollTelegramQrSession(_teleQrSessionId!);
            if (!mounted) return;
            final status = (res['status'] ?? '').toString().toUpperCase();
            final rem = (res['remainingSeconds'] as num?)?.toInt() ?? 0;
            setState(() => _teleQrRemainingSec = rem);
            if (status == 'APPROVED' && res['data'] is Map) {
              _teleQrTimer?.cancel();
              await context.read<AppProvider>().completeTelegramQrLogin(
                Map<String, dynamic>.from(res['data'] as Map),
              );
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  backgroundColor: Color(0xFF059669),
                  content: Text('Đăng nhập 1 chạm qua Telegram thành công!'),
                ),
              );
            } else if (status == 'REJECTED') {
              _teleQrTimer?.cancel();
              setState(() {
                _teleQrSessionId = null;
                _teleQrDeepLink = null;
                _teleError = 'Yêu cầu đăng nhập đã bị từ chối trên Telegram.';
              });
            } else if (status == 'EXPIRED') {
              _teleQrTimer?.cancel();
              setState(() {
                _teleQrSessionId = null;
                _teleQrDeepLink = null;
              });
            }
          } catch (_) {}
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isCreatingTeleQr = false;
        _teleError = _friendlyError(e);
      });
    }
  }

  Future<void> _openTelegramQrDeepLink() async {
    if (_teleQrDeepLink == null) {
      await _startTelegramQrLoginSession();
    }
    final link = _teleQrDeepLink;
    if (link == null || link.isEmpty) return;
    final uri = Uri.tryParse(link);
    if (uri != null && await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else if (mounted) {
      setState(() {
        _teleNotice = 'Hãy quét mã QR phía trên bằng camera hoặc mở Telegram @SFESOLOBot.';
      });
    }
  }

  Future<void> _openTelegramQrScanner() async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const UniversalQrScannerScreen()),
    );
  }

  Future<void> _sendTelegramOtp() async {
    final id = _teleIdController.text.trim();
    if (id.isEmpty) {
      setState(() => _teleError = 'Vui lòng nhập tên Telegram (@username) hoặc số điện thoại đã liên kết.');
      return;
    }
    setState(() {
      _isSendingTeleOtp = true;
      _teleError = null;
      _teleNotice = null;
    });
    try {
      final res = await context.read<AppProvider>().sendTelegramOtp(id);
      final data = res['data'] as Map<String, dynamic>? ?? res;
      if (!mounted) return;
      setState(() {
        _teleStep = 1;
        _teleOtpCode = '';
        _teleNotice = (data['message'] ?? 'Mã OTP 6 số đã được gửi qua @SFESOLOBot.').toString();
      });
      _teleOtpKey.currentState?.clear();
    } catch (e) {
      if (!mounted) return;
      setState(() => _teleError = _friendlyError(e));
    } finally {
      if (mounted) setState(() => _isSendingTeleOtp = false);
    }
  }

  Future<void> _verifyTelegramOtp([String? submittedCode]) async {
    final id = _teleIdController.text.trim();
    final otp = (submittedCode ?? _teleOtpCode).replaceAll(RegExp(r'\D'), '');
    if (otp.length != 6) {
      setState(() => _teleError = 'Vui lòng nhập đủ 6 chữ số OTP từ Telegram.');
      return;
    }
    if (_isVerifyingTeleOtp) return;

    setState(() {
      _isVerifyingTeleOtp = true;
      _teleError = null;
    });
    try {
      await context.read<AppProvider>().verifyTelegramOtp(
        identifier: id,
        otp: otp,
        trustDevice: true,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFF0284C7),
          content: Text('Đăng nhập qua Telegram thành công!'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _teleError = _friendlyError(e));
      _teleOtpKey.currentState?.clear();
      _teleOtpCode = '';
    } finally {
      if (mounted) setState(() => _isVerifyingTeleOtp = false);
    }
  }

  Future<void> _handleRegister() async {
    if (!(_regFormKey.currentState?.validate() ?? false)) return;
    final emName = _regEmergencyNameController.text.trim();
    final emPhone = _regEmergencyPhoneController.text.trim();
    if ((emName.isNotEmpty && emPhone.replaceAll(RegExp(r'\D'), '').length < 9) ||
        (emPhone.isNotEmpty && emName.isEmpty)) {
      setState(() {
        _regShowEmergencyOptional = true;
        _regError = 'Nếu thêm người bảo hộ ngay, vui lòng nhập đủ cả Tên và SĐT hợp lệ (hoặc để trống cả 2 để thêm sau).';
      });
      return;
    }
    setState(() {
      _isRegistering = true;
      _regError = null;
    });

    try {
      await context.read<AppProvider>().registerNewAccount(
        fullName: _regNameController.text.trim(),
        email: _regEmailController.text.trim().toLowerCase(),
        phoneNumber: _regPhoneController.text.trim(),
        password: _regPasswordController.text,
        emergencyName: emName,
        emergencyPhone: emPhone,
        bloodType: _regSelectedBloodType,
        allergies: _regAllergiesController.text.trim(),
        timerIntervalMinutes: _regIntervalMinutes,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFF059669),
          content: Text('Tạo tài khoản & kích hoạt bảo vệ SafeSolo thành công!'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _regError = _friendlyError(e));
    } finally {
      if (mounted) setState(() => _isRegistering = false);
    }
  }

  void _openForgotPasswordSheet() {
    final identifierCtrl = TextEditingController(
      text: _pwdIdentifierController.text.trim().isNotEmpty
          ? _pwdIdentifierController.text.trim()
          : _gmailController.text.trim(),
    );
    final codeCtrl = TextEditingController();
    final newPwdCtrl = TextEditingController();
    String channel = 'email';
    int step = 0;
    bool busy = false;
    String? errorMsg;
    String? infoMsg;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        final isDark = Theme.of(sheetCtx).brightness == Brightness.dark;
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return Padding(
              padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
              child: Container(
                decoration: BoxDecoration(
                  color: isDark ? AppDarkColors.surface : Colors.white,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
                ),
                padding: const EdgeInsets.fromLTRB(22, 16, 22, 26),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 44,
                          height: 4,
                          decoration: BoxDecoration(
                            color: Colors.grey.withValues(alpha: 0.35),
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0284C7).withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: const Icon(Icons.lock_reset_rounded, color: Color(0xFF0284C7)),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Khôi phục mật khẩu an toàn',
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w800,
                                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                                  ),
                                ),
                                Text(
                                  step == 0
                                      ? 'Bước 1: Nhập Gmail hoặc SĐT đã đăng ký'
                                      : 'Bước 2: Nhập mã 6 số & mật khẩu mới',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: isDark ? Colors.white70 : const Color(0xFF64748B),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      if (step == 0) ...[
                        TextField(
                          controller: identifierCtrl,
                          keyboardType: TextInputType.emailAddress,
                          decoration: InputDecoration(
                            labelText: 'Gmail hoặc Số điện thoại',
                            hintText: 'ví dụ: tenban@gmail.com',
                            prefixIcon: const Icon(Icons.alternate_email_rounded),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: _ChannelChip(
                                label: 'Hộp thư Gmail',
                                icon: Icons.mail_outline_rounded,
                                selected: channel == 'email',
                                onTap: () => setSheetState(() => channel = 'email'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _ChannelChip(
                                label: 'Telegram Bot',
                                icon: Icons.send_rounded,
                                selected: channel == 'telegram',
                                onTap: () => setSheetState(() => channel = 'telegram'),
                              ),
                            ),
                          ],
                        ),
                      ] else ...[
                        if (infoMsg != null)
                          _InlineBanner(
                            text: infoMsg!,
                            isError: false,
                          ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: codeCtrl,
                          keyboardType: TextInputType.number,
                          maxLength: 6,
                          decoration: InputDecoration(
                            labelText: 'Mã xác thực 6 số',
                            counterText: '',
                            prefixIcon: const Icon(Icons.pin_outlined),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: newPwdCtrl,
                          obscureText: true,
                          decoration: InputDecoration(
                            labelText: 'Mật khẩu mới (tối thiểu 6 ký tự)',
                            prefixIcon: const Icon(Icons.lock_outline_rounded),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                        ),
                      ],
                      if (errorMsg != null) ...[
                        const SizedBox(height: 12),
                        _InlineBanner(text: errorMsg!, isError: true),
                      ],
                      const SizedBox(height: 18),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF0284C7),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        onPressed: busy
                            ? null
                            : () async {
                                final id = identifierCtrl.text.trim();
                                if (step == 0) {
                                  if (id.isEmpty) {
                                    setSheetState(() => errorMsg = 'Vui lòng nhập Gmail hoặc SĐT.');
                                    return;
                                  }
                                  setSheetState(() {
                                    busy = true;
                                    errorMsg = null;
                                  });
                                  try {
                                    final msg = await context.read<AppProvider>().forgotPassword(
                                      identifier: id,
                                      channel: channel,
                                    );
                                    setSheetState(() {
                                      step = 1;
                                      infoMsg = msg;
                                      busy = false;
                                    });
                                  } catch (e) {
                                    setSheetState(() {
                                      errorMsg = _friendlyError(e);
                                      busy = false;
                                    });
                                  }
                                } else {
                                  final code = codeCtrl.text.trim();
                                  final newPwd = newPwdCtrl.text;
                                  if (code.length != 6) {
                                    setSheetState(() => errorMsg = 'Vui lòng nhập đủ mã 6 số.');
                                    return;
                                  }
                                  if (newPwd.length < 6) {
                                    setSheetState(() => errorMsg = 'Mật khẩu mới cần ít nhất 6 ký tự.');
                                    return;
                                  }
                                  setSheetState(() {
                                    busy = true;
                                    errorMsg = null;
                                  });
                                  try {
                                    await context.read<AppProvider>().resetPassword(
                                      identifier: id,
                                      resetCode: code,
                                      newPassword: newPwd,
                                    );
                                    if (ctx.mounted) Navigator.pop(ctx);
                                    if (mounted) {
                                      _pwdIdentifierController.text = id;
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(
                                          backgroundColor: Color(0xFF059669),
                                          content: Text('Đặt lại mật khẩu thành công! Hãy đăng nhập lại.'),
                                        ),
                                      );
                                    }
                                  } catch (e) {
                                    setSheetState(() {
                                      errorMsg = _friendlyError(e);
                                      busy = false;
                                    });
                                  }
                                }
                              },
                        child: busy
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : Text(
                                step == 0
                                    ? (channel == 'email'
                                        ? 'Gửi mã OTP về Gmail'
                                        : 'Gửi mã OTP về Telegram')
                                    : 'Cập nhật mật khẩu mới',
                                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _openServerConfigDialog() {
    final ctrl = TextEditingController(text: AppConstants.backendBaseUrl);
    showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Row(
            children: [
              Icon(Icons.dns_rounded, color: Color(0xFF059669)),
              SizedBox(width: 10),
              Expanded(child: Text('Cấu hình Máy chủ SafeSolo', style: TextStyle(fontSize: 17))),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Nhập địa chỉ IP LAN (ví dụ 192.168.1.10:4000) hoặc URL máy chủ Backend:',
                  style: TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: ctrl,
                  decoration: InputDecoration(
                    hintText: 'http://192.168.1.10:4000/api',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                await AppConstants.setCustomBaseUrl('');
                if (dialogCtx.mounted) Navigator.pop(dialogCtx);
                if (mounted) {
                  setState(() {});
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Đã đặt lại máy chủ mặc định: ${AppConstants.backendBaseUrl}')),
                  );
                }
              },
              child: const Text('Mặc định'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF059669),
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                final applied = await AppConstants.parseAndApplyServerPayload(ctrl.text);
                if (dialogCtx.mounted) Navigator.pop(dialogCtx);
                if (mounted) {
                  setState(() {});
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        applied != null
                            ? 'Đã lưu máy chủ: $applied'
                            : 'Địa chỉ máy chủ không hợp lệ.',
                      ),
                    ),
                  );
                }
              },
              child: const Text('Lưu cấu hình'),
            ),
          ],
        );
      },
    );
  }

  int _passwordStrengthScore(String password) {
    if (password.isEmpty) return 0;
    var score = 0;
    if (password.length >= 6) score++;
    if (password.length >= 10) score++;
    if (RegExp(r'[A-Z]').hasMatch(password) && RegExp(r'[a-z]').hasMatch(password)) score++;
    if (RegExp(r'\d').hasMatch(password)) score++;
    if (RegExp(r'[^A-Za-z0-9]').hasMatch(password)) score++;
    return score;
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    final strings = _strings(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final bgGradient = isDark
        ? const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF070B14), Color(0xFF0F172A), Color(0xFF071B16)],
          )
        : const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFF0FDF4), Color(0xFFF8FAFC), Color(0xFFEFF6FF)],
          );

    final cardColor = isDark ? AppDarkColors.card : Colors.white;
    final borderColor = isDark ? AppDarkColors.border : const Color(0xFFE2E8F0);
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary = isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569);

    return Scaffold(
      body: Container(
        decoration: BoxDecoration(gradient: bgGradient),
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 32),
            children: [
              // 1. Top Utility Bar: Brand + Language + Server Settings
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF059669), Color(0xFF0284C7)],
                      ),
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF059669).withValues(alpha: 0.28),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: const Icon(Icons.shield_rounded, color: Colors.white, size: 24),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'SafeSolo',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                            color: textPrimary,
                            letterSpacing: -0.4,
                          ),
                        ),
                        Text(
                          strings.text(
                            'Cổng đăng nhập bảo mật 2 lớp',
                            '2-Layer Secure Sign-In Portal',
                          ),
                          style: TextStyle(fontSize: 12, color: textSecondary),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () {
                      final next = provider.language == AppLanguage.vi
                          ? AppLanguage.en
                          : AppLanguage.vi;
                      provider.setLanguage(next);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                      decoration: BoxDecoration(
                        color: cardColor,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: borderColor),
                      ),
                      child: Text(
                        provider.language == AppLanguage.vi ? 'VI' : 'EN',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: textPrimary,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    key: const Key('auth_server_config_btn'),
                    borderRadius: BorderRadius.circular(12),
                    onTap: _openServerConfigDialog,
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: cardColor,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: borderColor),
                      ),
                      child: Icon(Icons.dns_outlined, size: 18, color: textSecondary),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // 2. Security Assurance Strip
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: const Color(0xFF059669).withValues(alpha: isDark ? 0.14 : 0.08),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: const Color(0xFF059669).withValues(alpha: 0.25),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.verified_user_rounded, size: 17, color: Color(0xFF059669)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        strings.text(
                          'Mã xác nhận bảo mật · Tự khóa sau 5 lần sai · Cảnh báo thiết bị lạ qua Gmail',
                          'Secure verification code · 5-attempt lockout · New-device Gmail security alerts',
                        ),
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: isDark ? const Color(0xFF6EE7B7) : const Color(0xFF065F46),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // 3. Trusted Device 1-Tap Biometric Card (only when a verified session was trusted on this phone)
              if (_portalMode == 0 && provider.hasTrustedQuickLogin) ...[
                _buildTrustedQuickLoginCard(provider, isDark, cardColor, borderColor, textPrimary, textSecondary),
                const SizedBox(height: 16),
              ],

              // 4. Primary Mode Switcher: ĐĂNG NHẬP | ĐĂNG KÝ TÀI KHOẢN
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0).withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: _ModeTabButton(
                        label: strings.text('ĐĂNG NHẬP', 'SIGN IN'),
                        selected: _portalMode == 0,
                        isDark: isDark,
                        onTap: () => setState(() => _portalMode = 0),
                      ),
                    ),
                    Expanded(
                      child: _ModeTabButton(
                        label: strings.text('ĐĂNG KÝ TÀI KHOẢN', 'CREATE ACCOUNT'),
                        selected: _portalMode == 1,
                        isDark: isDark,
                        onTap: () => setState(() => _portalMode = 1),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // 5. Main Elevated Auth Card
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: cardColor,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: borderColor),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.30 : 0.05),
                      blurRadius: 24,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: _portalMode == 0
                    ? _buildLoginPortal(provider, strings, isDark, textPrimary, textSecondary)
                    : _buildRegisterPortal(strings, isDark, textPrimary, textSecondary),
              ),

              const SizedBox(height: 18),
              Center(
                child: Text(
                  strings.text(
                    'SafeSolo bảo vệ riêng tư hồ sơ y tế & vị trí của bạn bằng chuẩn mã hóa ngân hàng.',
                    'SafeSolo protects your medical profile & location with bank-grade encryption.',
                  ),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11.5, color: textSecondary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTrustedQuickLoginCard(
    AppProvider provider,
    bool isDark,
    Color cardColor,
    Color borderColor,
    Color textPrimary,
    Color textSecondary,
  ) {
    final profile = provider.trustedDeviceProfile!;
    final email = (profile['email'] ?? '').toString();
    final name = (profile['name'] ?? email.split('@').first).toString();
    final initial = name.isNotEmpty ? name[0].toUpperCase() : 'G';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFF059669).withValues(alpha: 0.45), width: 1.4),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF059669).withValues(alpha: 0.10),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: const Color(0xFF059669).withValues(alpha: 0.15),
                child: Text(
                  initial,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF059669),
                  ),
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
                            name,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: textPrimary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xFF059669).withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: const Text(
                            'Thiết bị tin cậy',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF059669),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _maskEmailLocal(email),
                      style: TextStyle(fontSize: 12.5, color: textSecondary),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Gỡ thiết bị tin cậy',
                onPressed: () => provider.clearTrustedDevice(),
                icon: Icon(Icons.close_rounded, size: 19, color: textSecondary),
              ),
            ],
          ),
          if (_biometricError != null) ...[
            const SizedBox(height: 10),
            _InlineBanner(text: _biometricError!, isError: true),
          ],
          const SizedBox(height: 12),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF059669),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 13),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              elevation: 0,
            ),
            onPressed: _isBiometricUnlocking ? null : _handleTrustedBiometricLogin,
            icon: _isBiometricUnlocking
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : const Icon(Icons.fingerprint_rounded, size: 22),
            label: const Text(
              'Mở khóa nhanh bằng Vân tay / Khuôn mặt',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLoginPortal(
    AppProvider provider,
    AppStrings strings,
    bool isDark,
    Color textPrimary,
    Color textSecondary,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Method pills: Gmail (Primary) | Mật khẩu | Telegram
        Row(
          children: [
            Expanded(
              child: _MethodPill(
                label: 'Gmail',
                badge: 'Nhanh',
                icon: Icons.mail_rounded,
                activeColor: const Color(0xFFEA4335),
                selected: _method == _AuthMethod.gmail,
                isDark: isDark,
                onTap: () => _switchMethod(_AuthMethod.gmail),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _MethodPill(
                label: 'Mật khẩu',
                icon: Icons.password_rounded,
                activeColor: const Color(0xFF059669),
                selected: _method == _AuthMethod.password,
                isDark: isDark,
                onTap: () => _switchMethod(_AuthMethod.password),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _MethodPill(
                label: 'Telegram',
                icon: Icons.send_rounded,
                activeColor: const Color(0xFF0284C7),
                selected: _method == _AuthMethod.telegram,
                isDark: isDark,
                onTap: () => _switchMethod(_AuthMethod.telegram),
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),

        if (_method == _AuthMethod.gmail)
          _buildGmailTab(provider, isDark, textPrimary, textSecondary)
        else if (_method == _AuthMethod.password)
          _buildPasswordTab(isDark, textPrimary, textSecondary)
        else
          _buildTelegramTab(isDark, textPrimary, textSecondary),
      ],
    );
  }

  Widget _buildGmailTab(
    AppProvider provider,
    bool isDark,
    Color textPrimary,
    Color textSecondary,
  ) {
    final currentText = _gmailController.text.trim();
    final showGmailSuffixChip =
        _gmailStep == 0 && currentText.isNotEmpty && !currentText.contains('@');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Gmail Hero Header
        Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: const Color(0xFFEA4335).withValues(alpha: 0.11),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFEA4335).withValues(alpha: 0.25)),
              ),
              child: const Center(
                child: Text(
                  'G',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFFEA4335),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Đăng nhập bằng Gmail',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _gmailStep == 0
                        ? 'Không cần nhớ mật khẩu · Xác thực OTP 6 số gửi về hộp thư thật'
                        : 'Nhập mã 6 số vừa gửi tới $_gmailMaskedTarget',
                    style: TextStyle(fontSize: 12.5, color: textSecondary, height: 1.3),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),

        if (_gmailStep == 0) ...[
          // Nút chính 1 chạm chọn tài khoản Google / Gmail có sẵn trên máy
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF4285F4).withValues(alpha: isDark ? 0.22 : 0.14),
                  blurRadius: 14,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            child: ElevatedButton(
              key: const Key('google_one_tap_btn'),
              style: ElevatedButton.styleFrom(
                backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
                foregroundColor: isDark ? Colors.white : const Color(0xFF0F172A),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(
                    color: isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1),
                    width: 1.3,
                  ),
                ),
                elevation: 0,
              ),
              onPressed: (_isGoogleOneTapBusy || _isSendingGmailOtp)
                  ? null
                  : _handleOneTapGoogleSignIn,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (_isGoogleOneTapBusy)
                    const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2.2, color: Color(0xFFEA4335)),
                    )
                  else
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: const Color(0xFFEA4335).withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: const Center(
                        child: Text(
                          'G',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFFEA4335),
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _isGoogleOneTapBusy
                              ? 'Đang mở danh sách Gmail trên máy...'
                              : 'Tiếp tục bằng Google / Gmail',
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                        ),
                        Text(
                          'Chạm chọn Gmail có sẵn trên điện thoại · Không cần nhập tay',
                          style: TextStyle(fontSize: 11.5, color: textSecondary),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(Icons.arrow_forward_ios_rounded, size: 15, color: textSecondary),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(child: Divider(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0))),
              Flexible(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Text(
                    'hoặc nhập Gmail thủ công',
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: textSecondary),
                  ),
                ),
              ),
              Expanded(child: Divider(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0))),
            ],
          ),
          const SizedBox(height: 14),

          // Recent verified Gmail chips (1-tap fill, still requires real OTP)
          if (provider.recentGmailAccounts.isNotEmpty) ...[
            Text(
              'GMAIL ĐÃ DÙNG GẦN ĐÂY',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
                color: textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: provider.recentGmailAccounts.map((mail) {
                final selected = _gmailController.text.trim().toLowerCase() == mail;
                return InputChip(
                  avatar: Icon(
                    Icons.mail_outline_rounded,
                    size: 16,
                    color: selected ? const Color(0xFF059669) : textSecondary,
                  ),
                  label: Text(
                    mail,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                  selected: selected,
                  onPressed: () {
                    setState(() {
                      _gmailController.text = mail;
                      _gmailError = null;
                    });
                  },
                  onDeleted: () => provider.removeRecentGmail(mail),
                  deleteIconColor: textSecondary,
                  backgroundColor: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
                  selectedColor: const Color(0xFF059669).withValues(alpha: 0.14),
                );
              }).toList(),
            ),
            const SizedBox(height: 14),
          ],

          TextField(
            key: const Key('gmail_email_input'),
            controller: _gmailController,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.done,
            autofillHints: const [AutofillHints.email],
            onChanged: (_) => setState(() => _gmailError = null),
            onSubmitted: (_) => _sendGmailOtp(),
            decoration: InputDecoration(
              labelText: 'Địa chỉ Gmail của bạn',
              hintText: 'ví dụ: nguyenvana@gmail.com',
              prefixIcon: const Icon(Icons.mail_outline_rounded),
              suffixIcon: _gmailController.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear_rounded, size: 18),
                      onPressed: () {
                        _gmailController.clear();
                        setState(() => _gmailError = null);
                      },
                    )
                  : null,
              filled: true,
              fillColor: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: Color(0xFF059669), width: 1.8),
              ),
            ),
          ),

          if (showGmailSuffixChip) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: ActionChip(
                avatar: const Icon(Icons.auto_fix_high_rounded, size: 15, color: Color(0xFF059669)),
                label: Text('$currentText@gmail.com', style: const TextStyle(fontSize: 12.5)),
                onPressed: () {
                  setState(() {
                    _gmailController.text = '$currentText@gmail.com';
                    _gmailError = null;
                  });
                },
              ),
            ),
          ],

          const SizedBox(height: 12),

          // Trust device switch for 1-tap fingerprint unlock next time
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => setState(() => _gmailTrustDevice = !_gmailTrustDevice),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: _gmailTrustDevice
                      ? const Color(0xFF059669).withValues(alpha: 0.4)
                      : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                ),
              ),
              child: Row(
                children: [
                  Checkbox(
                    value: _gmailTrustDevice,
                    activeColor: const Color(0xFF059669),
                    visualDensity: VisualDensity.compact,
                    onChanged: (v) => setState(() => _gmailTrustDevice = v ?? true),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Tin cậy thiết bị này',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: textPrimary,
                          ),
                        ),
                        Text(
                          'Cho phép mở khóa nhanh bằng Vân tay / Khuôn mặt cho lần sau',
                          style: TextStyle(fontSize: 11.5, color: textSecondary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          if (_gmailError != null) ...[
            const SizedBox(height: 12),
            _InlineBanner(text: _gmailError!, isError: true),
          ],

          const SizedBox(height: 16),
          ElevatedButton.icon(
            key: const Key('gmail_send_otp_btn'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF059669),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 15),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              elevation: 0,
            ),
            onPressed: _isSendingGmailOtp ? null : _sendGmailOtp,
            icon: _isSendingGmailOtp
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : const Icon(Icons.mark_email_read_rounded, size: 20),
            label: Text(
              _isSendingGmailOtp ? 'Đang gửi mã qua Gmail...' : 'Gửi mã OTP 6 số về Gmail',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
            ),
          ),
        ] else ...[
          // Step 1: 6-Box OTP Verification
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF059669).withValues(alpha: isDark ? 0.14 : 0.08),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFF059669).withValues(alpha: 0.3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.mark_email_unread_rounded, size: 18, color: Color(0xFF059669)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _gmailNotice ?? 'Mã OTP 6 số đã được gửi tới $_gmailMaskedTarget',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: isDark ? const Color(0xFFA7F3D0) : const Color(0xFF065F46),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _MiniBadge(
                      icon: Icons.timer_outlined,
                      label: _gmailOtpExpirySeconds > 0
                          ? 'Hết hạn sau ${_formatMmSs(_gmailOtpExpirySeconds)}'
                          : 'Mã đã hết hạn',
                      color: _gmailOtpExpirySeconds > 30
                          ? const Color(0xFF059669)
                          : const Color(0xFFDC2626),
                    ),
                    if (_gmailDeliveryMode == 'gmail-live')
                      const _MiniBadge(
                        icon: Icons.check_circle_outline_rounded,
                        label: 'Đã gửi tới hộp thư Gmail của bạn',
                        color: Color(0xFF0284C7),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEA4335),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 13),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              elevation: 0,
            ),
            onPressed: _openGmailInbox,
            icon: const Icon(Icons.mark_email_read_rounded, size: 19),
            label: const Text(
              'Mở ứng dụng Gmail → Chạm nút Đăng nhập 1 chạm',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(height: 14),
          Center(
            child: Text(
              'Hoặc nhập mã OTP 6 số trong email',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: textSecondary),
            ),
          ),
          const SizedBox(height: 10),

          OtpPinField(
            key: _gmailOtpKey,
            enabled: !_isVerifyingGmailOtp,
            onChanged: (val) => setState(() {
              _gmailOtpCode = val;
              _gmailError = null;
            }),
            onCompleted: (val) {
              _gmailOtpCode = val;
              _verifyGmailOtp(val);
            },
          ),
          const SizedBox(height: 14),

          // Convenience row: Open Gmail App + Paste OTP
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFEA4335),
                    side: BorderSide(color: const Color(0xFFEA4335).withValues(alpha: 0.4)),
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _openGmailInbox,
                  icon: const Icon(Icons.open_in_new_rounded, size: 17),
                  label: const Text('Mở hộp thư Gmail', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF059669),
                  side: BorderSide(color: const Color(0xFF059669).withValues(alpha: 0.4)),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: () => _pasteOtpToField(_gmailOtpKey),
                icon: const Icon(Icons.content_paste_rounded, size: 17),
                label: const Text('Dán mã', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
              ),
            ],
          ),

          if (_gmailError != null) ...[
            const SizedBox(height: 12),
            _InlineBanner(text: _gmailError!, isError: true),
          ],

          const SizedBox(height: 16),
          ElevatedButton.icon(
            key: const Key('gmail_verify_otp_btn'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF059669),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 15),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              elevation: 0,
            ),
            onPressed: _isVerifyingGmailOtp ? null : () => _verifyGmailOtp(),
            icon: _isVerifyingGmailOtp
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : const Icon(Icons.verified_rounded, size: 20),
            label: Text(
              _isVerifyingGmailOtp ? 'Đang xác thực bảo mật...' : 'Xác nhận & Đăng nhập',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
            ),
          ),
          const SizedBox(height: 12),

          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              TextButton.icon(
                onPressed: () {
                  _gmailTimer?.cancel();
                  setState(() {
                    _gmailStep = 0;
                    _gmailError = null;
                    _gmailNotice = null;
                  });
                },
                icon: const Icon(Icons.arrow_back_rounded, size: 16),
                label: const Text('Đổi Gmail'),
              ),
              TextButton(
                onPressed: (_gmailResendCooldown > 0 || _isSendingGmailOtp) ? null : _sendGmailOtp,
                child: Text(
                  _gmailResendCooldown > 0
                      ? 'Gửi lại sau ${_gmailResendCooldown}s'
                      : 'Gửi lại mã mới',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: _gmailResendCooldown > 0 ? textSecondary : const Color(0xFF0284C7),
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildPasswordTab(
    bool isDark,
    Color textPrimary,
    Color textSecondary,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Đăng nhập bằng Mật khẩu',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: textPrimary),
        ),
        const SizedBox(height: 4),
        Text(
          'Dùng Gmail hoặc Số điện thoại đã tạo mật khẩu trên SafeSolo',
          style: TextStyle(fontSize: 12.5, color: textSecondary),
        ),
        const SizedBox(height: 16),

        TextField(
          key: const Key('pwd_identifier_input'),
          controller: _pwdIdentifierController,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          onChanged: (_) => setState(() => _passwordError = null),
          decoration: InputDecoration(
            labelText: 'Gmail hoặc Số điện thoại',
            hintText: 'tenban@gmail.com hoặc 0912345678',
            prefixIcon: const Icon(Icons.person_outline_rounded),
            filled: true,
            fillColor: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
        const SizedBox(height: 12),

        TextField(
          key: const Key('pwd_password_input'),
          controller: _pwdPasswordController,
          obscureText: _obscurePassword,
          textInputAction: TextInputAction.done,
          onChanged: (_) => setState(() => _passwordError = null),
          onSubmitted: (_) => _handlePasswordLogin(),
          decoration: InputDecoration(
            labelText: 'Mật khẩu',
            prefixIcon: const Icon(Icons.lock_outline_rounded),
            suffixIcon: IconButton(
              icon: Icon(
                _obscurePassword ? Icons.visibility_off_outlined : Icons.visibility_outlined,
              ),
              onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
            ),
            filled: true,
            fillColor: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
        const SizedBox(height: 8),

        Row(
          children: [
            Checkbox(
              value: _pwdTrustDevice,
              activeColor: const Color(0xFF059669),
              visualDensity: VisualDensity.compact,
              onChanged: (v) => setState(() => _pwdTrustDevice = v ?? true),
            ),
            Expanded(
              child: Text(
                'Tin cậy thiết bị này',
                style: TextStyle(fontSize: 13, color: textPrimary),
              ),
            ),
            TextButton(
              onPressed: _openForgotPasswordSheet,
              child: const Text(
                'Quên mật khẩu?',
                style: TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF0284C7)),
              ),
            ),
          ],
        ),

        if (_passwordError != null) ...[
          const SizedBox(height: 8),
          _InlineBanner(text: _passwordError!, isError: true),
        ],

        const SizedBox(height: 14),
        ElevatedButton.icon(
          key: const Key('pwd_login_btn'),
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF059669),
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 15),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            elevation: 0,
          ),
          onPressed: _isLoggingInPassword ? null : _handlePasswordLogin,
          icon: _isLoggingInPassword
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : const Icon(Icons.login_rounded, size: 20),
          label: const Text(
            'Đăng nhập an toàn',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
          ),
        ),
      ],
    );
  }

  Widget _buildTelegramTab(
    bool isDark,
    Color textPrimary,
    Color textSecondary,
  ) {
    final borderCol = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final boxBg = isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: const Color(0xFF0284C7).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(Icons.send_rounded, color: Color(0xFF0284C7), size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Đăng nhập qua @SFESOLOBot',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: textPrimary),
                  ),
                  Text(
                    'Quét mã QR hoặc mở Telegram xác nhận 1 chạm — không cần nhớ mã số',
                    style: TextStyle(fontSize: 12, color: textSecondary),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        // Cách 1: Đăng nhập 1 chạm hoặc Quét QR qua Telegram
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: boxBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderCol),
          ),
          child: Column(
            children: [
              if (_teleQrDeepLink != null) ...[
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFF0284C7).withValues(alpha: 0.35)),
                  ),
                  child: QrImageView(
                    data: _teleQrDeepLink!,
                    size: 152,
                    backgroundColor: Colors.white,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  _teleQrRemainingSec > 0
                      ? 'Đang chờ bạn bấm Chấp nhận trên Telegram (${_teleQrRemainingSec ~/ 60}:${(_teleQrRemainingSec % 60).toString().padLeft(2, '0')})'
                      : 'Mã xác nhận đã hết hạn',
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF0284C7)),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 10),
              ],
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  key: const Key('telegram_1tap_login_btn'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0284C7),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    elevation: 0,
                  ),
                  onPressed: _isCreatingTeleQr ? null : _openTelegramQrDeepLink,
                  icon: _isCreatingTeleQr
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.qr_code_2_rounded, size: 20),
                  label: Text(
                    _teleQrDeepLink == null
                        ? 'Tạo mã QR & Mở Telegram đăng nhập'
                        : 'Mở Telegram xác nhận ngay',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  key: const Key('telegram_scan_bot_qr_btn'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF059669),
                    side: const BorderSide(color: Color(0xFF059669)),
                    padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: _openTelegramQrScanner,
                  icon: const Icon(Icons.qr_code_scanner_rounded, size: 19),
                  label: const Text(
                    'Quét mã QR từ Bot Telegram (/qr)',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                  ),
                ),
              ),
            ],
          ),
        ),

        if (_teleError != null) ...[
          const SizedBox(height: 10),
          _InlineBanner(text: _teleError!, isError: true),
        ],
        if (_teleNotice != null) ...[
          const SizedBox(height: 10),
          _InlineBanner(text: _teleNotice!, isError: false),
        ],

        // Cách 2 (thu gọn): Nhận mã 6 số truyền thống
        const SizedBox(height: 10),
        InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() => _showManualTeleOtp = !_showManualTeleOtp),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    _showManualTeleOtp
                        ? 'Ẩn phần nhập tên Telegram / số điện thoại'
                        : 'Hoặc nhập tên Telegram / SĐT nhận mã 6 số',
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: textSecondary),
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  _showManualTeleOtp ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                  size: 18,
                  color: textSecondary,
                ),
              ],
            ),
          ),
        ),

        if (_showManualTeleOtp) ...[
          const SizedBox(height: 8),
          if (_teleStep == 0) ...[
            TextField(
              controller: _teleIdController,
              onChanged: (_) => setState(() => _teleError = null),
              decoration: InputDecoration(
                labelText: 'Tên Telegram (@username) hoặc Số điện thoại',
                hintText: 'ví dụ: @ten_telegram hoặc 0912345678',
                prefixIcon: const Icon(Icons.alternate_email_rounded),
                filled: true,
                fillColor: boxBg,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
            const SizedBox(height: 12),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0284C7),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                elevation: 0,
              ),
              onPressed: _isSendingTeleOtp ? null : _sendTelegramOtp,
              icon: _isSendingTeleOtp
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.send_rounded, size: 18),
              label: const Text(
                'Gửi mã xác minh 6 số qua Telegram',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
              ),
            ),
          ] else ...[
            OtpPinField(
              key: _teleOtpKey,
              accentColor: const Color(0xFF0284C7),
              enabled: !_isVerifyingTeleOtp,
              onChanged: (val) => setState(() {
                _teleOtpCode = val;
                _teleError = null;
              }),
              onCompleted: (val) {
                _teleOtpCode = val;
                _verifyTelegramOtp(val);
              },
            ),
            const SizedBox(height: 14),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0284C7),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                elevation: 0,
              ),
              onPressed: _isVerifyingTeleOtp ? null : () => _verifyTelegramOtp(),
              child: _isVerifyingTeleOtp
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Text(
                      'Xác nhận mã Telegram',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                    ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(() {
                  _teleStep = 0;
                  _teleError = null;
                }),
                icon: const Icon(Icons.arrow_back_rounded, size: 16),
                label: const Text('Đổi tài khoản Telegram'),
              ),
            ),
          ],
        ],
      ],
    );
  }

  Widget _buildRegisterPortal(
    AppStrings strings,
    bool isDark,
    Color textPrimary,
    Color textSecondary,
  ) {
    final pwdStrength = _passwordStrengthScore(_regPasswordController.text);
    final strengthLabel = pwdStrength <= 1
        ? 'Yếu'
        : (pwdStrength <= 3 ? 'Trung bình' : 'Mạnh');
    final strengthColor = pwdStrength <= 1
        ? const Color(0xFFDC2626)
        : (pwdStrength <= 3 ? const Color(0xFFD97706) : const Color(0xFF059669));

    return Form(
      key: _regFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Tạo tài khoản SafeSolo',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: textPrimary),
          ),
          const SizedBox(height: 4),
          Text(
            'Liên kết Gmail thật để đăng nhập nhanh bằng OTP & khôi phục tài khoản an toàn.',
            style: TextStyle(fontSize: 12.5, color: textSecondary),
          ),
          const SizedBox(height: 18),

          _SectionHeader(title: 'Thông tin cá nhân', icon: Icons.badge_outlined, color: const Color(0xFF059669)),
          const SizedBox(height: 10),
          TextFormField(
            controller: _regNameController,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: 'Họ và tên *',
              prefixIcon: const Icon(Icons.person_outline_rounded),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
            ),
            validator: (v) => (v == null || v.trim().isEmpty) ? 'Vui lòng nhập họ và tên' : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _regEmailController,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: 'Địa chỉ Gmail xác thực *',
              hintText: 'tenban@gmail.com',
              prefixIcon: const Icon(Icons.mail_outline_rounded),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
            ),
            validator: (v) {
              if (v == null || !_isValidEmail(v)) {
                return 'Vui lòng nhập địa chỉ Gmail hợp lệ';
              }
              return null;
            },
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _regPhoneController,
            keyboardType: TextInputType.phone,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: 'Số điện thoại *',
              hintText: '09xxxxxxxx',
              prefixIcon: const Icon(Icons.phone_outlined),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
            ),
            validator: (v) {
              final clean = (v ?? '').replaceAll(RegExp(r'\D'), '');
              if (clean.length < 9) return 'Số điện thoại không hợp lệ';
              return null;
            },
          ),

          const SizedBox(height: 18),
          _SectionHeader(title: 'Mật khẩu bảo mật', icon: Icons.lock_outline_rounded, color: const Color(0xFF0284C7)),
          const SizedBox(height: 10),
          TextFormField(
            controller: _regPasswordController,
            obscureText: _obscureRegPwd,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Mật khẩu (tối thiểu 6 ký tự) *',
              prefixIcon: const Icon(Icons.password_rounded),
              suffixIcon: IconButton(
                icon: Icon(_obscureRegPwd ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                onPressed: () => setState(() => _obscureRegPwd = !_obscureRegPwd),
              ),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
            ),
            validator: (v) => (v == null || v.length < 6) ? 'Mật khẩu phải có ít nhất 6 ký tự' : null,
          ),
          if (_regPasswordController.text.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: (pwdStrength / 5).clamp(0.15, 1.0),
                      minHeight: 6,
                      backgroundColor: Colors.grey.withValues(alpha: 0.2),
                      color: strengthColor,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  'Độ mạnh: $strengthLabel',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: strengthColor),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          TextFormField(
            controller: _regConfirmPwdController,
            obscureText: _obscureRegConfirm,
            decoration: InputDecoration(
              labelText: 'Xác nhận mật khẩu *',
              prefixIcon: const Icon(Icons.lock_clock_outlined),
              suffixIcon: IconButton(
                icon: Icon(_obscureRegConfirm ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                onPressed: () => setState(() => _obscureRegConfirm = !_obscureRegConfirm),
              ),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
            ),
            validator: (v) {
              if (v != _regPasswordController.text) return 'Mật khẩu xác nhận không khớp';
              return null;
            },
          ),

          const SizedBox(height: 18),
          // Thẻ ẩn/hiện #1: Người bảo hộ khẩn cấp (Tùy chọn — có thể thêm sau)
          Container(
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: _regShowEmergencyOptional
                    ? const Color(0xFFDC2626).withValues(alpha: 0.45)
                    : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InkWell(
                  key: const Key('reg_toggle_emergency_btn'),
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => setState(() => _regShowEmergencyOptional = !_regShowEmergencyOptional),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    child: Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: const Color(0xFFDC2626).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.health_and_safety_outlined, color: Color(0xFFDC2626), size: 18),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Người thân khẩn cấp (Tùy chọn)',
                                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: textPrimary),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _regShowEmergencyOptional
                                    ? 'Nhập ngay hoặc thu gọn để thêm sau trong mục Mạng lưới'
                                    : 'Chưa bắt buộc ngay — nhấn để thêm ngay hoặc bổ sung sau',
                                style: TextStyle(fontSize: 11.5, color: textSecondary),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          _regShowEmergencyOptional ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                          color: textSecondary,
                        ),
                      ],
                    ),
                  ),
                ),
                AnimatedCrossFade(
                  duration: const Duration(milliseconds: 200),
                  crossFadeState: _regShowEmergencyOptional ? CrossFadeState.showSecond : CrossFadeState.showFirst,
                  firstChild: const SizedBox.shrink(),
                  secondChild: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                    child: Column(
                      children: [
                        const SizedBox(height: 4),
                        TextFormField(
                          controller: _regEmergencyNameController,
                          textInputAction: TextInputAction.next,
                          decoration: InputDecoration(
                            labelText: 'Tên người thân / Bảo hộ',
                            hintText: 'VD: Mẹ, Bố, Bạn thân...',
                            prefixIcon: const Icon(Icons.favorite_border_rounded),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextFormField(
                          controller: _regEmergencyPhoneController,
                          keyboardType: TextInputType.phone,
                          decoration: InputDecoration(
                            labelText: 'SĐT người bảo hộ khẩn cấp',
                            hintText: '09xxxxxxxx',
                            prefixIcon: const Icon(Icons.call_outlined),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),
          // Thẻ ẩn/hiện #2: Hồ sơ Y tế (Nhóm máu & Dị ứng — Mặc định ẩn & KHÔNG pick sẵn nhóm máu)
          Container(
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: _regShowMedicalOptional
                    ? const Color(0xFF059669).withValues(alpha: 0.45)
                    : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InkWell(
                  key: const Key('reg_toggle_medical_btn'),
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => setState(() => _regShowMedicalOptional = !_regShowMedicalOptional),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    child: Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: const Color(0xFF059669).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.medical_services_outlined, color: Color(0xFF059669), size: 18),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Hồ sơ Y tế: Nhóm máu & Dị ứng (Tùy chọn)',
                                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: textPrimary),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _regSelectedBloodType != null
                                    ? 'Đã chọn nhóm máu $_regSelectedBloodType · Có thể sửa bất kỳ lúc nào'
                                    : 'Khoan chọn nếu chưa nhớ — bổ sung từ từ sau khi vào ứng dụng',
                                style: TextStyle(fontSize: 11.5, color: textSecondary),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          _regShowMedicalOptional ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                          color: textSecondary,
                        ),
                      ],
                    ),
                  ),
                ),
                AnimatedCrossFade(
                  duration: const Duration(milliseconds: 200),
                  crossFadeState: _regShowMedicalOptional ? CrossFadeState.showSecond : CrossFadeState.showFirst,
                  firstChild: const SizedBox.shrink(),
                  secondChild: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 4),
                        Text(
                          'Nhóm máu (không bắt buộc — chạm lại để bỏ chọn):',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: textSecondary),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            ChoiceChip(
                              key: const Key('reg_blood_unknown_chip'),
                              label: const Text('Chưa rõ / Để sau'),
                              selected: _regSelectedBloodType == null,
                              backgroundColor: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0),
                              selectedColor: const Color(0xFF059669).withValues(alpha: isDark ? 0.28 : 0.16),
                              labelStyle: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: _regSelectedBloodType == null
                                    ? (isDark ? const Color(0xFF6EE7B7) : const Color(0xFF047857))
                                    : textPrimary,
                              ),
                              onSelected: (_) => setState(() => _regSelectedBloodType = null),
                            ),
                            ..._regBloodTypes.map((type) {
                              final selected = _regSelectedBloodType == type;
                              return ChoiceChip(
                                key: Key('reg_blood_chip_$type'),
                                label: Text(type),
                                selected: selected,
                                backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
                                selectedColor: const Color(0xFFEF4444).withValues(alpha: isDark ? 0.28 : 0.15),
                                labelStyle: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: selected
                                      ? (isDark ? const Color(0xFFFCA5A5) : const Color(0xFFB91C1C))
                                      : textPrimary,
                                ),
                                onSelected: (val) => setState(() => _regSelectedBloodType = val ? type : null),
                              );
                            }),
                          ],
                        ),
                        const SizedBox(height: 10),
                        TextFormField(
                          controller: _regAllergiesController,
                          decoration: InputDecoration(
                            labelText: 'Dị ứng thuốc / Bệnh nền (nếu có)',
                            hintText: 'VD: Dị ứng Penicillin, hen suyễn...',
                            prefixIcon: const Icon(Icons.health_and_safety_outlined),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 18),
          _SectionHeader(
            title: 'Chu kỳ nhắc điểm danh bình an',
            icon: Icons.timer_outlined,
            color: const Color(0xFFD97706),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (final opt in const [
                (720, '12 giờ'),
                (1440, '24 giờ'),
                (2880, '48 giờ'),
              ])
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: ChoiceChip(
                      label: SizedBox(
                        width: double.infinity,
                        child: Text(opt.$2, textAlign: TextAlign.center),
                      ),
                      selected: _regIntervalMinutes == opt.$1,
                      selectedColor: const Color(0xFF059669).withValues(alpha: 0.18),
                      onSelected: (_) => setState(() => _regIntervalMinutes = opt.$1),
                    ),
                  ),
                ),
            ],
          ),

          if (_regError != null) ...[
            const SizedBox(height: 14),
            _InlineBanner(text: _regError!, isError: true),
          ],

          const SizedBox(height: 20),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF059669),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 15),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              elevation: 0,
            ),
            onPressed: _isRegistering ? null : _handleRegister,
            icon: _isRegistering
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : const Icon(Icons.verified_user_rounded, size: 20),
            label: const Text(
              'TẠO TÀI KHOẢN & KÍCH HOẠT',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Đã có tài khoản? ', style: TextStyle(color: textSecondary, fontSize: 13)),
              TextButton(
                onPressed: () => setState(() => _portalMode = 0),
                child: const Text(
                  'Đăng nhập ngay',
                  style: TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF059669)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ModeTabButton extends StatelessWidget {
  const _ModeTabButton({
    required this.label,
    required this.selected,
    required this.isDark,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: selected
              ? (isDark ? const Color(0xFF0F172A) : Colors.white)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.06),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            color: selected
                ? const Color(0xFF059669)
                : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
          ),
        ),
      ),
    );
  }
}

class _MethodPill extends StatelessWidget {
  const _MethodPill({
    required this.label,
    required this.icon,
    required this.activeColor,
    required this.selected,
    required this.isDark,
    required this.onTap,
    this.badge,
  });

  final String label;
  final String? badge;
  final IconData icon;
  final Color activeColor;
  final bool selected;
  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bg = selected
        ? activeColor.withValues(alpha: isDark ? 0.22 : 0.10)
        : (isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC));
    final border = selected
        ? activeColor
        : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0));
    final fg = selected
        ? activeColor
        : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569));

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: border, width: selected ? 1.6 : 1),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 19, color: fg),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                      color: fg,
                    ),
                  ),
                ),
                if (badge != null && selected) ...[
                  const SizedBox(width: 3),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                    decoration: BoxDecoration(
                      color: activeColor,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      badge!,
                      style: const TextStyle(
                        fontSize: 8.5,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    required this.icon,
    required this.color,
  });

  final String title;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 17, color: color),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ),
      ],
    );
  }
}

class _ChannelChip extends StatelessWidget {
  const _ChannelChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? const Color(0xFF0284C7) : const Color(0xFF64748B);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 10),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF0284C7).withValues(alpha: 0.12) : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: selected ? 0.8 : 0.35)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniBadge extends StatelessWidget {
  const _MiniBadge({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color),
          ),
        ],
      ),
    );
  }
}

class _InlineBanner extends StatelessWidget {
  const _InlineBanner({required this.text, required this.isError});

  final String text;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final color = isError ? const Color(0xFFDC2626) : const Color(0xFF059669);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isError ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded,
            size: 18,
            color: color,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: color,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
