import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class OtpPinField extends StatefulWidget {
  const OtpPinField({
    super.key,
    this.length = 6,
    this.enabled = true,
    this.onChanged,
    this.onCompleted,
    this.accentColor = const Color(0xFF059669),
  });

  final int length;
  final bool enabled;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onCompleted;
  final Color accentColor;

  @override
  State<OtpPinField> createState() => OtpPinFieldState();
}

class OtpPinFieldState extends State<OtpPinField> {
  late final List<TextEditingController> _controllers;
  late final List<FocusNode> _focusNodes;
  bool _isDistributing = false;

  @override
  void initState() {
    super.initState();
    _controllers = List.generate(widget.length, (_) => TextEditingController());
    _focusNodes = List.generate(widget.length, (_) => FocusNode());
  }

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    for (final f in _focusNodes) {
      f.dispose();
    }
    super.dispose();
  }

  String get code => _controllers.map((c) => c.text.trim()).join();

  void clear() {
    _isDistributing = true;
    for (final c in _controllers) {
      c.clear();
    }
    _isDistributing = false;
    widget.onChanged?.call('');
    if (_focusNodes.isNotEmpty) {
      _focusNodes.first.requestFocus();
    }
    if (mounted) setState(() {});
  }

  void setCode(String raw) {
    final digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return;
    _isDistributing = true;
    for (var i = 0; i < widget.length; i++) {
      _controllers[i].text = i < digits.length ? digits[i] : '';
    }
    _isDistributing = false;
    final current = code;
    widget.onChanged?.call(current);
    if (current.length == widget.length) {
      FocusScope.of(context).unfocus();
      widget.onCompleted?.call(current);
    } else if (digits.length < widget.length) {
      _focusNodes[digits.length].requestFocus();
    }
    if (mounted) setState(() {});
  }

  void _handleTextChanged(int index, String value) {
    if (_isDistributing) return;
    final digits = value.replaceAll(RegExp(r'\D'), '');

    if (digits.length > 1) {
      // User pasted a multi-digit OTP string into a box
      setCode(digits);
      return;
    }

    if (digits.isEmpty) {
      _controllers[index].text = '';
      widget.onChanged?.call(code);
      if (index > 0) {
        _focusNodes[index - 1].requestFocus();
      }
      setState(() {});
      return;
    }

    _controllers[index].text = digits[0];
    _controllers[index].selection = const TextSelection.collapsed(offset: 1);

    final current = code;
    widget.onChanged?.call(current);

    if (index < widget.length - 1) {
      _focusNodes[index + 1].requestFocus();
    } else {
      FocusScope.of(context).unfocus();
    }

    if (current.length == widget.length) {
      widget.onCompleted?.call(current);
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fillColor = isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);
    final idleBorder = isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1);
    final textColor = isDark ? Colors.white : const Color(0xFF0F172A);

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: List.generate(widget.length, (index) {
        final hasChar = _controllers[index].text.isNotEmpty;
        final isFocused = _focusNodes[index].hasFocus;
        return Expanded(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: index == 0 || index == widget.length - 1 ? 2 : 3.5),
            child: Focus(
              onKeyEvent: (_, event) {
                if (event is KeyDownEvent &&
                    event.logicalKey == LogicalKeyboardKey.backspace &&
                    _controllers[index].text.isEmpty &&
                    index > 0) {
                  _controllers[index - 1].clear();
                  _focusNodes[index - 1].requestFocus();
                  widget.onChanged?.call(code);
                  setState(() {});
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                height: 54,
                decoration: BoxDecoration(
                  color: hasChar
                      ? widget.accentColor.withValues(alpha: isDark ? 0.16 : 0.08)
                      : fillColor,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isFocused
                        ? widget.accentColor
                        : (hasChar ? widget.accentColor.withValues(alpha: 0.6) : idleBorder),
                    width: isFocused ? 2.0 : 1.3,
                  ),
                ),
                child: Center(
                  child: TextField(
                    key: Key('otp_box_$index'),
                    controller: _controllers[index],
                    focusNode: _focusNodes[index],
                    enabled: widget.enabled,
                    textAlign: TextAlign.center,
                    keyboardType: TextInputType.number,
                    textInputAction:
                        index == widget.length - 1 ? TextInputAction.done : TextInputAction.next,
                    autofillHints: index == 0 ? const [AutofillHints.oneTimeCode] : null,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: textColor,
                      letterSpacing: 0.5,
                    ),
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      counterText: '',
                      contentPadding: EdgeInsets.zero,
                    ),
                    onTap: () => setState(() {}),
                    onChanged: (val) => _handleTextChanged(index, val),
                  ),
                ),
              ),
            ),
          ),
        );
      }),
    );
  }
}
