import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/providers/app_provider.dart';
import '../../services/ghost_mode_service.dart';
import '../emergency/ghost_breadcrumbs_sheet.dart';
import '../security/widgets/stealth_pin_setup_sheet.dart';

/// CHẾ ĐỘ ẨN DANH / MÁY TÍNH NGỤY TRANG (STEALTH CALCULATOR VAULT)
/// Đề tài tốt nghiệp: SafeSolo - Hệ thống an toàn cá nhân & Cứu hộ độc hành
/// Sinh viên thực hiện: Đoàn Minh Quân - MSSV: 2224801030137 - Lớp: KTPM03
class StealthPage extends StatefulWidget {
  const StealthPage({super.key});

  @override
  State<StealthPage> createState() => _StealthPageState();
}

class _StealthPageState extends State<StealthPage> {
  // Bàn phím 20 phím chuẩn Casio / iOS (5 hàng x 4 cột)
  static const _keys = [
    'C', '±', '%', '÷',
    '7', '8', '9', '×',
    '4', '5', '6', '-',
    '1', '2', '3', '+',
    '0', '.', '⌫', '=',
  ];

  String _display = '0';
  String _rawPinBuffer = '';
  bool _pinBufferInvalidated = false;
  bool _resetOnNextInput = false;
  int _failedUnlockAttempts = 0;
  DateTime? _unlockLockedUntil;

  void _press(String key) {
    HapticFeedback.selectionClick();

    if (key == 'C') {
      setState(() {
        _display = '0';
        _rawPinBuffer = '';
        _pinBufferInvalidated = false;
        _resetOnNextInput = false;
      });
      return;
    }

    if (key == '⌫') {
      setState(() {
        if (!_pinBufferInvalidated && _rawPinBuffer.isNotEmpty) {
          _rawPinBuffer = _rawPinBuffer.substring(0, _rawPinBuffer.length - 1);
        }
        if (_display.length > 1) {
          _display = _display.substring(0, _display.length - 1);
        } else {
          _display = '0';
          if (_pinBufferInvalidated) {
            _rawPinBuffer = '';
            _pinBufferInvalidated = false;
          }
        }
      });
      return;
    }

    if (key == '±') {
      setState(() {
        _rawPinBuffer = '';
        _pinBufferInvalidated = true;
        if (_display == '0' || _display == 'Error') return;
        if (_display.startsWith('-')) {
          _display = _display.substring(1);
        } else {
          _display = '-$_display';
        }
      });
      return;
    }

    if (key == '%') {
      _applyPercentage();
      return;
    }

    if (key == '=') {
      _resolvePinOrCalc();
      return;
    }

    // Các toán tử số học
    if (['+', '-', '×', '÷'].contains(key)) {
      setState(() {
        _rawPinBuffer = '';
        _pinBufferInvalidated = true;
        _resetOnNextInput = false;
        if (_display == 'Error') {
          _display = '0';
        }
        final lastChar = _display.isEmpty ? '' : _display[_display.length - 1];
        if (['+', '-', '×', '÷'].contains(lastChar)) {
          // Thay thế toán tử liền trước
          _display = '${_display.substring(0, _display.length - 1)}$key';
        } else {
          _display += key;
        }
      });
      return;
    }

    // Phím dấu chấm thập phân
    if (key == '.') {
      setState(() {
        _rawPinBuffer = '';
        _pinBufferInvalidated = true;
        if (_resetOnNextInput) {
          _display = '0.';
          _resetOnNextInput = false;
          return;
        }
        // Kiểm tra xem số đang nhập đã có dấu chấm chưa
        final lastOperatorIdx = _display.lastIndexOf(RegExp(r'[+\-×÷]'));
        final currentToken = lastOperatorIdx == -1
            ? _display
            : _display.substring(lastOperatorIdx + 1);
        if (!currentToken.contains('.')) {
          _display += '.';
        }
      });
      return;
    }

    // Phím chữ số (0-9): giữ nguyên chuỗi số thô trong _rawPinBuffer để PIN bắt đầu bằng 0 (VD: 0000, 0123)
    // vẫn mở khóa chính xác trong khi màn hình máy tính vẫn hiển thị tự nhiên (chống nhìn trộm).
    setState(() {
      final wasFresh = _resetOnNextInput || _display == 'Error';
      if (wasFresh) {
        _rawPinBuffer = key;
        _pinBufferInvalidated = false;
        _display = key;
        _resetOnNextInput = false;
      } else {
        if (!_pinBufferInvalidated && _rawPinBuffer.length < 16) {
          _rawPinBuffer += key;
        }
        if (_display == '0') {
          _display = key;
        } else {
          _display += key;
        }
      }
    });
  }

  void _applyPercentage() {
    try {
      final val = double.parse(_display);
      final res = val / 100.0;
      setState(() {
        _display = _formatNumber(res);
        _rawPinBuffer = '';
        _pinBufferInvalidated = true;
        _resetOnNextInput = true;
      });
    } catch (_) {
      // Nếu là biểu thức phức tạp, không xử lý phần trăm đơn
    }
  }

  Future<void> _resolvePinOrCalc() async {
    final provider = context.read<AppProvider>();
    final rawPin = (!_pinBufferInvalidated && _rawPinBuffer.isNotEmpty)
        ? _rawPinBuffer.trim()
        : '';
    final rawDisplay = _display.trim();

    final candidates = <String>[
      if (RegExp(r'^\d{4,8}$').hasMatch(rawPin)) rawPin,
      if (rawDisplay != rawPin && RegExp(r'^\d{4,8}$').hasMatch(rawDisplay)) rawDisplay,
    ];

    // Chỉ kiểm tra PIN khi chuỗi nhập vào là dãy số 4-8 chữ số (không lẫn toán tử số học)
    for (final candidate in candidates) {
      final matched = await provider.verifyStealthPin(candidate);
      if (!mounted) return;

      // 1. PIN CƯỠNG ÉP (Duress PIN): Kích hoạt Silent SOS & Ghost Mode ngầm (vẫn giữ màn hình máy tính vô hại!)
      if (matched == 'DURESS') {
        HapticFeedback.heavyImpact();
        unawaited(provider.triggerSilentSos());
        unawaited(GhostModeService.instance.startGhostMode(triggerSource: 'DURESS_PIN'));
        setState(() {
          _display = '0';
          _rawPinBuffer = '';
          _pinBufferInvalidated = false;
          _resetOnNextInput = true;
        });
        return;
      }

      // 2. PIN THẬT do chính người dùng đặt: Thoát Chế độ Ẩn danh (không có mã mặc định 1909 hay backdoor!)
      if (matched == 'REAL') {
        HapticFeedback.mediumImpact();
        _failedUnlockAttempts = 0;
        _unlockLockedUntil = null;
        _rawPinBuffer = '';
        _pinBufferInvalidated = false;
        await _performUnlock();
        return;
      }
    }

    // 3. Tính toán biểu thức máy tính thông thường
    try {
      final result = _evaluateArithmetic(_display);
      setState(() {
        _display = result;
        _rawPinBuffer = '';
        _pinBufferInvalidated = false;
        _resetOnNextInput = true;
      });
    } catch (_) {
      setState(() {
        _display = 'Error';
        _rawPinBuffer = '';
        _pinBufferInvalidated = false;
        _resetOnNextInput = true;
      });
    }
  }

  String _evaluateArithmetic(String input) {
    if (input.isEmpty) return '0';
    // Chuẩn hóa ký tự toán học
    final cleaned = input.replaceAll('×', '*').replaceAll('÷', '/');

    // Phân tách biểu thức thành các tokens (số và toán tử)
    final tokens = <String>[];
    var currentNum = '';

    for (int i = 0; i < cleaned.length; i++) {
      final ch = cleaned[i];
      if (ch == '+' || ch == '-' || ch == '*' || ch == '/') {
        // Xử lý dấu âm ở đầu biểu thức
        if (ch == '-' && currentNum.isEmpty && (tokens.isEmpty || ['+', '-', '*', '/'].contains(tokens.last))) {
          currentNum += '-';
          continue;
        }
        if (currentNum.isNotEmpty) {
          tokens.add(currentNum);
          currentNum = '';
        }
        tokens.add(ch);
      } else {
        currentNum += ch;
      }
    }
    if (currentNum.isNotEmpty) {
      tokens.add(currentNum);
    }

    if (tokens.isEmpty) return '0';
    if (tokens.length == 1) {
      final single = double.tryParse(tokens[0]);
      return single != null ? _formatNumber(single) : tokens[0];
    }

    // Bước 1: Xử lý nhân (*) và chia (/)
    final step1 = <String>[];
    int idx = 0;
    while (idx < tokens.length) {
      final token = tokens[idx];
      if (token == '*' || token == '/') {
        if (step1.isEmpty || idx + 1 >= tokens.length) {
          throw const FormatException('Invalid syntax');
        }
        final prevVal = double.parse(step1.removeLast());
        final nextVal = double.parse(tokens[idx + 1]);
        if (token == '/' && nextVal == 0) {
          throw const FormatException('Division by zero');
        }
        final res = token == '*' ? prevVal * nextVal : prevVal / nextVal;
        step1.add(res.toString());
        idx += 2;
      } else {
        step1.add(token);
        idx++;
      }
    }

    // Bước 2: Xử lý cộng (+) và trừ (-)
    if (step1.isEmpty) return '0';
    double total = double.parse(step1[0]);
    int step2Idx = 1;
    while (step2Idx < step1.length) {
      final op = step1[step2Idx];
      if (step2Idx + 1 >= step1.length) break;
      final val = double.parse(step1[step2Idx + 1]);
      if (op == '+') {
        total += val;
      } else if (op == '-') {
        total -= val;
      }
      step2Idx += 2;
    }

    return _formatNumber(total);
  }

  String _formatNumber(double val) {
    if (val.isNaN || val.isInfinite) return 'Error';
    if (val == val.roundToDouble()) {
      return val.toInt().toString();
    }
    // Giới hạn tối đa 6 chữ số thập phân
    final str = val.toStringAsFixed(6);
    return str.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
  }

  Future<void> _performUnlock() async {
    final provider = context.read<AppProvider>();
    final sec = provider.security;
    try {
      await provider.setSecurity(
        sec.copyWith(stealthMode: false),
      );
    } catch (e) {
      debugPrint('[StealthPage._performUnlock] error: $e');
    }
    if (mounted) {
      Navigator.of(context).pushNamedAndRemoveUntil('/', (route) => false);
    }
  }

  void _showMasterUnlockDialog() {
    final controller = TextEditingController();
    var showHint = false;
    var verifying = false;
    String? inlineError;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dialogCtx, setDialogState) {
          final provider = context.watch<AppProvider>();
          final sec = provider.security;
          final now = DateTime.now();
          final lockRemaining = _unlockLockedUntil != null && _unlockLockedUntil!.isAfter(now)
              ? _unlockLockedUntil!.difference(now).inSeconds + 1
              : 0;
          final isLocked = lockRemaining > 0;

          return AlertDialog(
            backgroundColor: const Color(0xFF1E293B),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: const Row(
              children: [
                Icon(Icons.lock_open_rounded, color: Color(0xFF38BDF8)),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Mở khóa SafeSolo',
                    style: TextStyle(color: Colors.white, fontSize: 16.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    sec.hasCustomPin
                        ? 'Nhập mã PIN riêng bạn đã thiết lập để thoát Máy tính ẩn về SafeSolo:'
                        : 'Bạn chưa đặt mã PIN riêng cho máy tính ẩn. Hãy chọn khôi phục qua Gmail hoặc Vân tay bên dưới để đặt PIN mới.',
                    style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12.5, height: 1.35),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('stealth_unlock_pin_input'),
                    controller: controller,
                    keyboardType: TextInputType.number,
                    obscureText: true,
                    maxLength: 8,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    style: const TextStyle(color: Colors.white, fontSize: 18, letterSpacing: 4),
                    decoration: InputDecoration(
                      hintText: 'Nhập mã PIN (4–8 số)...',
                      hintStyle: const TextStyle(color: Colors.white38, letterSpacing: 0, fontSize: 14),
                      counterText: '',
                      filled: true,
                      fillColor: const Color(0xFF0F172A),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                  if (sec.pinHint.trim().isNotEmpty) ...[
                    const SizedBox(height: 8),
                    InkWell(
                      key: const Key('stealth_show_hint_btn'),
                      onTap: () => setDialogState(() => showHint = !showHint),
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            const Icon(Icons.lightbulb_outline_rounded, color: Color(0xFFFBBF24), size: 16),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                showHint
                                    ? 'Gợi ý của bạn: ${sec.pinHint}'
                                    : 'Xem gợi ý nhớ mã PIN',
                                style: const TextStyle(
                                  color: Color(0xFFFDE68A),
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  if (isLocked) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Nhập sai quá 5 lần. Vui lòng thử lại sau ${lockRemaining}s hoặc dùng kênh khôi phục Gmail bên dưới.',
                      style: const TextStyle(color: Color(0xFFFCA5A5), fontSize: 12),
                    ),
                  ] else if (inlineError != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      inlineError!,
                      style: const TextStyle(color: Color(0xFFFCA5A5), fontSize: 12),
                    ),
                  ],
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      key: const Key('stealth_forgot_pin_btn'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF38BDF8),
                        side: const BorderSide(color: Color(0xFF334155)),
                        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 10),
                      ),
                      onPressed: () async {
                        Navigator.pop(dialogCtx);
                        final recovered = await showStealthGmailRecoverySheet(
                          context,
                          darkSurface: true,
                        );
                        if (recovered && mounted) {
                          Navigator.of(context).pushNamedAndRemoveUntil('/', (route) => false);
                        }
                      },
                      icon: const Icon(Icons.mark_email_unread_rounded, size: 18),
                      label: const Text(
                        'Quên mật khẩu? Khôi phục qua Gmail / Vân tay',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogCtx),
                child: const Text('Hủy', style: TextStyle(color: Colors.white60)),
              ),
              ElevatedButton(
                key: const Key('stealth_unlock_submit_btn'),
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0284C7)),
                onPressed: (verifying || !sec.hasCustomPin)
                    ? null
                    : () async {
                        final pin = controller.text.trim();
                        if (pin.isEmpty) {
                          setDialogState(() => inlineError = 'Vui lòng nhập mã PIN.');
                          return;
                        }
                        // Luôn kiểm tra Duress PIN kể cả khi đang tạm khóa chống dò
                        final appProvider = context.read<AppProvider>();
                        final matched = await appProvider.verifyStealthPin(pin);
                        if (!dialogCtx.mounted || !mounted) return;

                        if (matched == 'DURESS') {
                          Navigator.pop(dialogCtx);
                          unawaited(appProvider.triggerSilentSos());
                          unawaited(GhostModeService.instance.startGhostMode(triggerSource: 'DURESS_PIN'));
                          return;
                        }
                        if (isLocked) {
                          setDialogState(() {
                            inlineError = 'Đang tạm khóa chống dò mật khẩu. Hãy chờ vài giây hoặc khôi phục qua Gmail.';
                          });
                          return;
                        }
                        setDialogState(() => verifying = true);
                        if (matched == 'REAL') {
                          _failedUnlockAttempts = 0;
                          _unlockLockedUntil = null;
                          Navigator.pop(dialogCtx);
                          await _performUnlock();
                          return;
                        }
                        _failedUnlockAttempts += 1;
                        if (_failedUnlockAttempts >= 5) {
                          _unlockLockedUntil = DateTime.now().add(const Duration(seconds: 30));
                          _failedUnlockAttempts = 0;
                        }
                        setDialogState(() {
                          verifying = false;
                          inlineError = 'Mã PIN không chính xác!';
                        });
                      },
                child: const Text('Xác nhận', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Column(
            children: [
              const SizedBox(height: 12),

              // Thanh tiêu đề ngụy trang (Chạm hoặc ấn giữ để mở khóa khẩn cấp)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: GestureDetector(
                        key: const Key('stealth_header_title'),
                        // Chạm đơn không lộ hộp thoại mở khóa; chỉ nhấn giữ tiêu đề "Máy tính" mới mở xác thực PIN thật & khôi phục Gmail
                        onLongPress: _showMasterUnlockDialog,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.transparent,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.calculate_rounded, color: Colors.white54, size: 20),
                              SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  'Máy tính',
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.white54,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        GestureDetector(
                          onTap: () => HapticFeedback.selectionClick(),
                          onLongPress: () => GhostBreadcrumbsSheet.show(context),
                          child: const Icon(Icons.history_rounded, color: Colors.white30, size: 20),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              const Spacer(),

              // Màn hình hiển thị kết quả tính toán / PIN
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    reverse: true,
                    child: Text(
                      _display,
                      maxLines: 1,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: _display.length > 9
                            ? 38
                            : _display.length > 6
                                ? 48
                                : 60,
                        fontWeight: FontWeight.w300,
                        letterSpacing: -1,
                      ),
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 4),

              // Gợi ý kín đáo
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 24),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    'Nhập phép tính rồi bấm =',
                    style: TextStyle(
                      color: Colors.white24,
                      fontSize: 12,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 16),

              // Bàn phím 20 nút đầy đủ (5 hàng x 4 cột)
              Expanded(
                flex: 4,
                child: GridView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _keys.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 4,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 1.15,
                  ),
                  itemBuilder: (context, index) {
                    final key = _keys[index];
                    final isOperator = ['÷', '×', '-', '+', '='].contains(key);
                    final isUtility = ['C', '±', '%', '⌫'].contains(key);

                    final Color btnColor = isOperator
                        ? const Color(0xFFFF9F0A)
                        : isUtility
                            ? const Color(0xFF3F3F46)
                            : const Color(0xFF1E1E24);

                    final Color txtColor = isOperator
                        ? Colors.white
                        : isUtility
                            ? const Color(0xFFE4E4E7)
                            : Colors.white;

                    return Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () => _press(key),
                        borderRadius: BorderRadius.circular(24),
                        child: Ink(
                          decoration: BoxDecoration(
                            color: btnColor,
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.05),
                            ),
                          ),
                          child: Center(
                            child: key == '⌫'
                                ? const Icon(Icons.backspace_outlined, color: Color(0xFFE4E4E7), size: 22)
                                : Text(
                                    key,
                                    style: TextStyle(
                                      color: txtColor,
                                      fontSize: 26,
                                      fontWeight: isOperator ? FontWeight.w600 : FontWeight.w400,
                                    ),
                                  ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 10),
            ],
          ),
        ),
      ),
    );
  }
}
