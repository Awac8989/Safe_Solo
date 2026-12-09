import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Kịch bản SOS nhanh hỗ trợ chuyển đổi ngay trong cửa sổ đếm ngược 3 giây
class SosScenarioOption {
  const SosScenarioOption({
    required this.code,
    required this.label,
    required this.subtitle,
    required this.reason,
    required this.icon,
    required this.accentColor,
    this.covert = false,
  });

  final String code;
  final String label;
  final String subtitle;
  final String reason;
  final IconData icon;
  final Color accentColor;
  final bool covert;
}

const List<SosScenarioOption> kSosScenarioOptions = [
  SosScenarioOption(
    code: 'MEDICAL_115',
    label: 'Y tế 115',
    subtitle: 'Cấp cứu · SBAR',
    reason: 'Khẩn cấp Y tế / Cần Cấp cứu 115 & sơ cứu ngay',
    icon: Icons.medical_services_rounded,
    accentColor: Color(0xFFE11D48),
  ),
  SosScenarioOption(
    code: 'ACCIDENT',
    label: 'Tai nạn',
    subtitle: 'Chấn thương · GPS',
    reason: 'Tai nạn giao thông / Chấn thương cần cứu hộ khẩn',
    icon: Icons.car_crash_rounded,
    accentColor: Color(0xFFEA580C),
  ),
  SosScenarioOption(
    code: 'THREAT_COVERT',
    label: 'Bị đe dọa',
    subtitle: 'Kín đáo · Không còi',
    reason: 'Bị đe dọa / Theo dõi — Kích hoạt SOS im lặng P0_SILENT',
    icon: Icons.visibility_off_rounded,
    accentColor: Color(0xFF7C3AED),
    covert: true,
  ),
  SosScenarioOption(
    code: 'MANUAL_SOS_P1',
    label: 'SOS Chung',
    subtitle: 'Đa kênh · 5 vòng',
    reason: 'Kích hoạt SOS khẩn cấp thủ công / Phím cứng',
    icon: Icons.sos_rounded,
    accentColor: Color(0xFFDC2626),
  ),
];

/// ============================================================================
/// NHÓM 66 — BẢNG ĐẾM NGƯỢC SOS 3 GIÂY CHỐNG BẤM NHẦM (PANIC-PROOF)
/// - Tương phản WCAG AA cả Light & Dark, nút >= 52dp, tabularFigures, Semantics
/// - Cho phép đổi kịch bản (Y tế / Tai nạn / Kín đáo / Chung), HỦY NGAY hoặc GỬI NGAY
/// ============================================================================
class SosCountdownSheet extends StatefulWidget {
  const SosCountdownSheet({
    super.key,
    required this.onConfirmSos,
    this.initialScenarioCode = 'MANUAL_SOS_P1',
    this.triggerLabel = 'Kích hoạt SOS Khẩn cấp',
    this.countdownSeconds = 3,
    this.onCancel,
  });

  final void Function(SosScenarioOption scenario) onConfirmSos;
  final String initialScenarioCode;
  final String triggerLabel;
  final int countdownSeconds;
  final VoidCallback? onCancel;

  static Future<void> show(
    BuildContext context, {
    required void Function(SosScenarioOption scenario) onConfirmSos,
    String initialScenarioCode = 'MANUAL_SOS_P1',
    String triggerLabel = 'Kích hoạt SOS Khẩn cấp',
    int countdownSeconds = 3,
    VoidCallback? onCancel,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      builder: (_) => SosCountdownSheet(
        onConfirmSos: onConfirmSos,
        initialScenarioCode: initialScenarioCode,
        triggerLabel: triggerLabel,
        countdownSeconds: countdownSeconds,
        onCancel: onCancel,
      ),
    );
  }

  @override
  State<SosCountdownSheet> createState() => _SosCountdownSheetState();
}

class _SosCountdownSheetState extends State<SosCountdownSheet> {
  late int _secondsLeft;
  late SosScenarioOption _selected;
  Timer? _timer;
  bool _completed = false;

  @override
  void initState() {
    super.initState();
    _secondsLeft = widget.countdownSeconds.clamp(1, 10);
    _selected = kSosScenarioOptions.firstWhere(
      (opt) => opt.code == widget.initialScenarioCode,
      orElse: () => kSosScenarioOptions.last,
    );
    _startCountdown();
  }

  void _startCountdown() {
    _timer?.cancel();
    if (!_selected.covert) {
      HapticFeedback.heavyImpact();
    }
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted || _completed) {
        timer.cancel();
        return;
      }
      if (_secondsLeft <= 1) {
        timer.cancel();
        _confirmNow();
      } else {
        setState(() {
          _secondsLeft -= 1;
        });
        if (!_selected.covert) {
          HapticFeedback.heavyImpact();
        }
      }
    });
  }

  void _confirmNow() {
    if (_completed) return;
    _completed = true;
    _timer?.cancel();
    if (mounted && Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
    widget.onConfirmSos(_selected);
  }

  void _cancelNow() {
    if (_completed) return;
    _completed = true;
    _timer?.cancel();
    if (mounted && Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
    widget.onCancel?.call();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF0F172A) : Colors.white;
    final primaryText = isDark ? Colors.white : const Color(0xFF0F172A);
    final secondaryText = isDark ? const Color(0xFFCBD5E1) : const Color(0xFF334155);
    final cardSurface = isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC);
    final borderDefault = isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1);
    final accent = _selected.accentColor;

    return SafeArea(
      top: false,
      child: Container(
        key: const Key('sos_countdown_sheet'),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border.all(color: accent.withValues(alpha: 0.6), width: 1.5),
          boxShadow: [
            BoxShadow(
              color: accent.withValues(alpha: 0.25),
              blurRadius: 24,
              offset: const Offset(0, -6),
            ),
          ],
        ),
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header + đồng hồ đếm ngược lớn
              Row(
                children: [
                  Semantics(
                    liveRegion: true,
                    label: 'Đếm ngược gửi SOS còn $_secondsLeft giây',
                    child: Container(
                      key: const Key('sos_countdown_number'),
                      width: 60,
                      height: 60,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: accent,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: accent.withValues(alpha: 0.45),
                            blurRadius: 14,
                          ),
                        ],
                      ),
                      child: Text(
                        '$_secondsLeft',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 30,
                          fontWeight: FontWeight.w900,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.triggerLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: accent,
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.3,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _selected.covert
                              ? 'Sẽ phát SOS KÍN ĐÁO (không còi) sau $_secondsLeft giây'
                              : 'Sẽ phát SOS đa kênh sau $_secondsLeft giây',
                          style: TextStyle(
                            color: primaryText,
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Bấm HỦY bên dưới nếu bạn chạm nhầm.',
                          style: TextStyle(
                            color: secondaryText,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              // Lưới 2x2 chọn kịch bản
              GridView.count(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: 2,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 2.35,
                children: kSosScenarioOptions.map((option) {
                  final selected = option.code == _selected.code;
                  return Semantics(
                    button: true,
                    selected: selected,
                    label: 'Chọn kịch bản ${option.label}: ${option.subtitle}',
                    child: InkWell(
                      key: Key('sos_scenario_${option.code}'),
                      onTap: () => setState(() => _selected = option),
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: selected
                              ? option.accentColor.withValues(alpha: isDark ? 0.25 : 0.12)
                              : cardSurface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: selected ? option.accentColor : borderDefault,
                            width: selected ? 2 : 1,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              option.icon,
                              size: 20,
                              color: selected ? option.accentColor : secondaryText,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    option.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: primaryText,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  Text(
                                    option.subtitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: secondaryText,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
              // Nút GỬI SOS NGAY (>= 54dp)
              SizedBox(
                height: 54,
                child: ElevatedButton.icon(
                  key: const Key('sos_countdown_confirm_now_btn'),
                  onPressed: _confirmNow,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    elevation: 0,
                  ),
                  icon: Icon(_selected.covert ? Icons.visibility_off_rounded : Icons.sos_rounded),
                  label: Text(
                    _selected.covert ? 'GỬI SOS KÍN ĐÁO NGAY' : 'GỬI SOS NGAY',
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900, letterSpacing: 0.4),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              // Nút HỦY — TÔI AN TOÀN (>= 52dp)
              SizedBox(
                height: 52,
                child: OutlinedButton.icon(
                  key: const Key('sos_countdown_cancel_btn'),
                  onPressed: _cancelNow,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: primaryText,
                    side: BorderSide(color: borderDefault, width: 1.5),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  icon: const Icon(Icons.close_rounded),
                  label: const Text(
                    'HỦY — TÔI AN TOÀN',
                    style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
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
