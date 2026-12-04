import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Nhóm 31: Màn hình Ngụy trang SOS Im lặng (Covert Decoy Mode).
/// Che toàn bộ giao diện SOS thành ứng dụng Ghi chú cá nhân hoàn toàn bình thường,
/// tắt còi & đèn nháy tại chỗ trong khi GPS ngầm + Hộp đen + Báo động P0_SILENT vẫn truyền về TOC & Người bảo hộ.
/// Nhấn giữ tiêu đề "Ghi chú hôm nay" 3 giây để hiện hộp thoát ngụy trang.
class CovertSosDecoyOverlay extends StatefulWidget {
  const CovertSosDecoyOverlay({
    super.key,
    required this.onExitDecoy,
  });

  final VoidCallback onExitDecoy;

  @override
  State<CovertSosDecoyOverlay> createState() => _CovertSosDecoyOverlayState();
}

class _CovertSosDecoyOverlayState extends State<CovertSosDecoyOverlay> {
  Timer? _holdTimer;
  final TextEditingController _noteCtrl = TextEditingController(
    text: '- Mua sữa tươi & bánh mì sáng mai\n- Gửi báo cáo tuần cho nhóm trước 17:00\n- Đóng tiền điện nước cuối tháng',
  );

  @override
  void dispose() {
    _holdTimer?.cancel();
    _noteCtrl.dispose();
    super.dispose();
  }

  void _startSecretHold() {
    _holdTimer?.cancel();
    _holdTimer = Timer(const Duration(seconds: 2), () {
      HapticFeedback.mediumImpact();
      if (mounted) widget.onExitDecoy();
    });
  }

  void _cancelSecretHold() {
    _holdTimer?.cancel();
  }

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: Material(
        key: const Key('covert_sos_decoy_overlay'),
        color: const Color(0xFFFFFDF7),
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Thanh tiêu đề giống ứng dụng Ghi chú bình thường
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                decoration: const BoxDecoration(
                  color: Color(0xFFFFFBEB),
                  border: Border(bottom: BorderSide(color: Color(0xFFFDE68A))),
                ),
                child: Row(
                  children: [
                    GestureDetector(
                      key: const Key('covert_decoy_unlock_trigger'),
                      onLongPressStart: (_) => _startSecretHold(),
                      onLongPressEnd: (_) => _cancelSecretHold(),
                      onDoubleTap: widget.onExitDecoy,
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.edit_note_rounded, color: Color(0xFFB45309), size: 24),
                          SizedBox(width: 8),
                          Text(
                            'Ghi chú hôm nay',
                            style: TextStyle(
                              color: Color(0xFF78350F),
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    // Chấm siêu nhỏ báo ngầm hệ thống vẫn đang truyền GPS/Hộp đen (không gây chú ý cho kẻ xấu)
                    Container(
                      width: 6,
                      height: 6,
                      decoration: const BoxDecoration(
                        color: Color(0xFFD97706),
                        shape: BoxShape.circle,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: TextField(
                    controller: _noteCtrl,
                    maxLines: null,
                    expands: true,
                    style: const TextStyle(
                      color: Color(0xFF292524),
                      fontSize: 15.5,
                      height: 1.6,
                    ),
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      hintText: 'Viết ghi chú nhanh...',
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
                child: Text(
                  'Đã tự động lưu lúc ${TimeOfDay.now().format(context)}',
                  style: const TextStyle(color: Color(0xFFA8A29E), fontSize: 11),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
