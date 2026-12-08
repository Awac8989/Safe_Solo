import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../core/providers/app_provider.dart';
import '../../../core/widgets/custom_bottom_nav.dart';
import '../../../services/ai_solocare_service.dart';
import '../solocare_ai_sheet.dart';

/// Nhóm 30: Nút nổi Trợ lý SoloCare AI kéo thả & tự hít mép trái/phải.
/// Tự ẩn khi người dùng tắt trong Cài đặt (`aiFloatingOrbEnabled == false`).
class SoloCareFloatingOrb extends StatefulWidget {
  const SoloCareFloatingOrb({
    super.key,
    required this.activeTab,
  });

  final BottomTab activeTab;

  @override
  State<SoloCareFloatingOrb> createState() => _SoloCareFloatingOrbState();
}

class _SoloCareFloatingOrbState extends State<SoloCareFloatingOrb>
    with SingleTickerProviderStateMixin {
  static const double _orbSize = 54;
  static const double _edgeMargin = 14;

  bool _dockRight = true;
  double _verticalFraction = 0.68;
  bool _isDragging = false;
  Offset? _dragOffset;

  late final AnimationController _haloController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _haloController.dispose();
    super.dispose();
  }

  SoloCareMode _recommendedModeForTab(BottomTab tab) {
    switch (tab) {
      case BottomTab.settings:
        return SoloCareMode.copilot;
      case BottomTab.heroes:
        return SoloCareMode.wound;
      case BottomTab.home:
      case BottomTab.circle:
      case BottomTab.messages:
        return SoloCareMode.companion;
    }
  }

  String _tabContextLabel(BottomTab tab) {
    switch (tab) {
      case BottomTab.home:
        return 'Trang chủ';
      case BottomTab.circle:
        return 'Khoảnh khắc';
      case BottomTab.messages:
        return 'Tin nhắn';
      case BottomTab.heroes:
        return 'Hiệp sĩ';
      case BottomTab.settings:
        return 'Cài đặt';
    }
  }

  void _openAi({SoloCareMode? overrideMode}) {
    HapticFeedback.lightImpact();
    SoloCareAiSheet.show(
      context,
      initialMode: overrideMode ?? _recommendedModeForTab(widget.activeTab),
      activeTab: _tabContextLabel(widget.activeTab),
    );
  }

  Future<void> _showQuickMenu() async {
    HapticFeedback.mediumImpact();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final provider = context.read<AppProvider>();

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: isDark ? const Color(0xFF0F172A) : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.auto_awesome_rounded, color: Color(0xFF0284C7)),
              title: const Text('Mở Trợ lý Điều khiển App', style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: const Text('Điểm danh, nhạc chuông, chu kỳ, chế độ tối bằng 1 chạm'),
              onTap: () {
                Navigator.pop(ctx);
                _openAi(overrideMode: SoloCareMode.copilot);
              },
            ),
            ListTile(
              leading: const Icon(Icons.visibility_off_outlined, color: Color(0xFF64748B)),
              title: const Text('Ẩn nút nổi SoloCare AI', style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: const Text('Bạn luôn có thể bật lại trong Cài đặt → Giao diện & Trợ lý AI'),
              onTap: () {
                Navigator.pop(ctx);
                provider.setAiFloatingOrbEnabled(false);
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final enabled = context.select<AppProvider, bool>((p) => p.aiFloatingOrbEnabled);
    if (!enabled) return const SizedBox.shrink();

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth;
        final maxH = constraints.maxHeight;
        if (maxW <= _orbSize + 20 || maxH <= _orbSize + 40) {
          return const SizedBox.shrink();
        }

        final reduceMotion = MediaQuery.of(context).disableAnimations;
        final minY = MediaQuery.of(context).padding.top + 68;
        final maxY = (maxH - _orbSize - 76).clamp(minY, maxH - _orbSize);
        final snappedLeft = _dockRight ? (maxW - _orbSize - _edgeMargin) : _edgeMargin;
        final snappedTop = (minY + (maxY - minY) * _verticalFraction).clamp(minY, maxY);

        final currentLeft = _isDragging && _dragOffset != null
            ? _dragOffset!.dx.clamp(6.0, maxW - _orbSize - 6.0)
            : snappedLeft;
        final currentTop = _isDragging && _dragOffset != null
            ? _dragOffset!.dy.clamp(minY, maxY)
            : snappedTop;

        return Stack(
          children: [
            AnimatedPositioned(
              duration: (_isDragging || reduceMotion)
                  ? Duration.zero
                  : const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              left: currentLeft,
              top: currentTop,
              child: Semantics(
                button: true,
                label: 'Mở Trợ lý SoloCare AI',
                hint: 'Nhấn giữ để ẩn nút nổi',
                child: GestureDetector(
                onPanStart: (_) {
                  setState(() {
                    _isDragging = true;
                    _dragOffset = Offset(snappedLeft, snappedTop);
                  });
                },
                onPanUpdate: (details) {
                  setState(() {
                    final base = _dragOffset ?? Offset(snappedLeft, snappedTop);
                    _dragOffset = base + details.delta;
                  });
                },
                onPanEnd: (_) {
                  final pos = _dragOffset ?? Offset(snappedLeft, snappedTop);
                  final centerX = pos.dx + _orbSize / 2;
                  final span = (maxY - minY).abs() < 1 ? 1.0 : (maxY - minY);
                  setState(() {
                    _dockRight = centerX >= maxW / 2;
                    _verticalFraction = ((pos.dy - minY) / span).clamp(0.0, 1.0);
                    _isDragging = false;
                    _dragOffset = null;
                  });
                },
                onLongPress: _showQuickMenu,
                child: Tooltip(
                  message: 'Trợ lý SoloCare AI (giữ để ẩn)',
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      key: const Key('solocare_floating_orb'),
                      customBorder: const CircleBorder(),
                      onTap: _openAi,
                      child: AnimatedBuilder(
                        animation: _haloController,
                        builder: (context, child) {
                          final glow = reduceMotion ? 0.24 : 0.20 + (_haloController.value * 0.16);
                          return Container(
                            width: _orbSize,
                            height: _orbSize,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: const LinearGradient(
                                colors: [Color(0xFF059669), Color(0xFF0D9488), Color(0xFF0284C7)],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.75),
                                width: 1.6,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFF10B981).withValues(alpha: glow),
                                  blurRadius: 16,
                                  spreadRadius: 2,
                                ),
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.22),
                                  blurRadius: 10,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: child,
                          );
                        },
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            const Icon(
                              Icons.auto_awesome_rounded,
                              color: Colors.white,
                              size: 24,
                            ),
                            Positioned(
                              right: 9,
                              top: 9,
                              child: Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: const Color(0xFF6EE7B7),
                                  shape: BoxShape.circle,
                                  border: Border.all(color: Colors.white, width: 1.2),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              ),
            ),
          ],
        );
      },
    );
  }
}
