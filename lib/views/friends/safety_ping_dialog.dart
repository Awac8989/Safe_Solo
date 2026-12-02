import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/providers/app_provider.dart';
import '../../core/widgets/top_toast.dart';
import '../../services/friend_service.dart';
import '../../services/safe_call_service.dart';

/// Global 1-tap Safety Ping Dialog when a loved one taps "👋 Hỏi thăm".
/// Lets a solo-living user confirm safety in 1 tap (auto-extending Dead-Man timer
/// & sending a verified confirmation right back to the sender).
class SafetyPingDialog extends StatefulWidget {
  const SafetyPingDialog({
    super.key,
    required this.pingId,
    required this.fromUserId,
    required this.fromUserName,
    this.fromPhone = '',
    required this.message,
    this.onQuickReplyOverride,
  });

  final String pingId;
  final String fromUserId;
  final String fromUserName;
  final String fromPhone;
  final String message;
  final Future<void> Function(String reply)? onQuickReplyOverride;

  @override
  State<SafetyPingDialog> createState() => _SafetyPingDialogState();
}

class _SafetyPingDialogState extends State<SafetyPingDialog> {
  bool _isSubmitting = false;

  Future<void> _sendReply(String text, {bool alsoCallBack = false}) async {
    if (_isSubmitting) return;
    setState(() => _isSubmitting = true);
    try {
      if (widget.onQuickReplyOverride != null) {
        await widget.onQuickReplyOverride!(text);
      } else {
        final appProvider = context.read<AppProvider>();
        final me = appProvider.user;
        if (me != null) {
          await FriendService.instance.respondSafetyPing(
            myUserId: me.id,
            pingId: widget.pingId,
            responseMessage: text,
            fromUserId: widget.fromUserId,
            lat: me.lastKnownLocation?.lat,
            lng: me.lastKnownLocation?.lng,
          );
          await appProvider.refreshUser();
        }
      }

      if (!mounted) return;
      Navigator.of(context).pop();
      TopToast.show(
        context,
        message: '✅ Đã báo an toàn tới ${widget.fromUserName} & gia hạn đồng hồ bình an!',
        icon: Icons.verified_user_rounded,
      );

      if (alsoCallBack && widget.fromUserId.isNotEmpty) {
        final me = context.read<AppProvider>().user;
        if (me != null) {
          await SafeCallService.instance.startOutgoingCall(
            callerId: me.id,
            callerName: me.name,
            callerPhone: me.phoneNumber,
            calleeId: widget.fromUserId,
            calleeName: widget.fromUserName,
            calleePhone: widget.fromPhone,
            type: SafeCallType.voice,
          );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSubmitting = false);
        TopToast.show(context, message: 'Lỗi phản hồi: $e', icon: Icons.error_outline_rounded);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      key: const Key('safety_ping_dialog'),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
      backgroundColor: const Color(0xFF0F172A),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF10B981).withValues(alpha: 0.18),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.waving_hand_rounded, color: Color(0xFF34D399), size: 32),
            ),
            const SizedBox(height: 12),
            Text(
              '${widget.fromUserName} vừa hỏi thăm bạn',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 17,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                '"${widget.message}"',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 13.5, height: 1.35),
              ),
            ),
            const SizedBox(height: 14),
            _replyButton(
              key: const Key('ping_reply_ok'),
              label: '✅ Mình ổn, yên tâm nhé! (+Gia hạn)',
              color: const Color(0xFF10B981),
              onTap: () => _sendReply('✅ Mình ổn, yên tâm nhé!'),
            ),
            const SizedBox(height: 8),
            _replyButton(
              key: const Key('ping_reply_home'),
              label: '🏠 Đã về đến nhà an toàn rồi',
              color: const Color(0xFF059669),
              onTap: () => _sendReply('🏠 Đã về đến nhà an toàn rồi!'),
            ),
            const SizedBox(height: 8),
            _replyButton(
              key: const Key('ping_reply_busy'),
              label: '🚗 Đang bận / lái xe, lát gọi lại',
              color: const Color(0xFF334155),
              onTap: () => _sendReply('🚗 Đang bận / lái xe, lát mình gọi lại nhé!'),
            ),
            const SizedBox(height: 8),
            _replyButton(
              key: const Key('ping_reply_call'),
              label: '📞 Báo an toàn & Gọi lại ngay',
              color: const Color(0xFF2563EB),
              onTap: () => _sendReply('📞 Mình ổn, đang gọi lại cho bạn đây!', alsoCallBack: true),
            ),
            const SizedBox(height: 6),
            TextButton(
              onPressed: _isSubmitting ? null : () => Navigator.of(context).pop(),
              child: const Text('Để sau', style: TextStyle(color: Colors.white54)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _replyButton({
    required Key key,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton(
        key: key,
        onPressed: _isSubmitting ? null : onTap,
        style: ElevatedButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
        ),
      ),
    );
  }
}
