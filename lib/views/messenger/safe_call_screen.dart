import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_theme.dart';
import '../../core/providers/app_provider.dart';
import '../../core/widgets/top_toast.dart';
import '../../services/safe_call_service.dart';

/// Full-screen 2-Way Voice & Video Call interface (`SafeCall`) with built-in
/// SafeSolo emergency controls (SOS in call + GSM SIM fallback).
class SafeCallScreen extends StatefulWidget {
  const SafeCallScreen({super.key});

  @override
  State<SafeCallScreen> createState() => _SafeCallScreenState();
}

class _SafeCallScreenState extends State<SafeCallScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  )..repeat();

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  Future<void> _callViaSim(String phone) async {
    final clean = phone.trim();
    if (clean.isEmpty) return;
    final uri = Uri(scheme: 'tel', path: clean);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    }
  }

  Future<void> _triggerSosDuringCall(BuildContext context, SafeCallService callService) async {
    final appProvider = context.read<AppProvider>();
    final loc = appProvider.user?.lastKnownLocation;
    callService.sendSosInCall(
      fromName: appProvider.user?.name ?? 'Người dùng SafeSolo',
      lat: loc?.lat,
      lng: loc?.lng,
    );
    try {
      await appProvider.triggerEmergencyIncident(
        incidentType: 'MANUAL_SOS_IN_CALL',
        details: 'Kích hoạt SOS ngay trong cuộc gọi SafeCall',
      );
    } catch (_) {}
    if (!context.mounted) return;
    TopToast.show(
      context,
      message: '🚨 Đã kích hoạt SOS khẩn cấp & báo ngay tới đầu dây bên kia!',
      icon: Icons.warning_amber_rounded,
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: SafeCallService.instance,
      builder: (context, _) {
        final call = SafeCallService.instance;
        final isVideoMode =
            call.phase == SafeCallPhase.connected && (call.remoteVideoEnabled || call.isVideoEnabled);
        final initials = call.peerName.trim().isNotEmpty
            ? call.peerName.trim().substring(0, 1).toUpperCase()
            : 'S';

        return PopScope(
          canPop: call.phase == SafeCallPhase.idle || call.phase == SafeCallPhase.ended,
          child: Scaffold(
            key: const Key('safe_call_screen'),
            backgroundColor: const Color(0xFF090F1E),
            body: Stack(
              fit: StackFit.expand,
              children: [
                // Background: Remote Video or Soft Gradient
                if (isVideoMode && call.remoteVideoFrame != null)
                  Image.memory(
                    call.remoteVideoFrame!,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                  )
                else
                  Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        colors: [Color(0xFF0F172A), Color(0xFF1E293B), Color(0xFF0B1120)],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                    ),
                  ),

                // Subtle dark overlay for legibility over video
                Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Colors.black.withValues(alpha: 0.55),
                        Colors.transparent,
                        Colors.black.withValues(alpha: 0.78),
                      ],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    ),
                  ),
                ),

                SafeArea(
                  child: Column(
                    children: [
                      // Top Bar: SafeSolo Encryption Pill + SIM Fallback + Switch Cam
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: Colors.white12),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    call.callType == SafeCallType.video
                                        ? Icons.videocam_rounded
                                        : Icons.shield_rounded,
                                    color: const Color(0xFF34D399),
                                    size: 15,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    call.phase == SafeCallPhase.connected
                                        ? 'SafeCall · ${call.formattedDuration}'
                                        : 'SafeCall An Toàn',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Spacer(),
                            if (call.peerPhone.isNotEmpty)
                              TextButton.icon(
                                key: const Key('call_sim_fallback_btn'),
                                onPressed: () => _callViaSim(call.peerPhone),
                                style: TextButton.styleFrom(
                                  backgroundColor: Colors.white.withValues(alpha: 0.12),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                ),
                                icon: const Icon(Icons.phone_forwarded_rounded, size: 15),
                                label: const Text('Gọi SIM', style: TextStyle(fontSize: 11.5)),
                              ),
                          ],
                        ),
                      ),

                      // Emergency SOS Banner inside Call
                      if (call.sosBannerText != null)
                        Container(
                          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: AppColors.destructive.withValues(alpha: 0.92),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.warning_amber_rounded, color: Colors.white, size: 20),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  call.sosBannerText!,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),

                      // Center Caller Identity (shown when voice mode or before remote video arrives)
                      Expanded(
                        child: isVideoMode && call.remoteVideoFrame != null
                            ? Align(
                                alignment: Alignment.topLeft,
                                child: Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        call.peerName,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 20,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      Text(
                                        call.formattedDuration,
                                        style: const TextStyle(
                                          color: Color(0xFF34D399),
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            : Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  AnimatedBuilder(
                                    animation: _pulseCtrl,
                                    builder: (_, child) {
                                      final scale = 1.0 + (_pulseCtrl.value * 0.28);
                                      final alpha = (1.0 - _pulseCtrl.value) * 0.35;
                                      return Stack(
                                        alignment: Alignment.center,
                                        children: [
                                          if (call.phase == SafeCallPhase.incoming ||
                                              call.phase == SafeCallPhase.outgoing)
                                            Transform.scale(
                                              scale: scale,
                                              child: Container(
                                                width: 126,
                                                height: 126,
                                                decoration: BoxDecoration(
                                                  shape: BoxShape.circle,
                                                  color: const Color(0xFF10B981)
                                                      .withValues(alpha: alpha),
                                                ),
                                              ),
                                            ),
                                          child!,
                                        ],
                                      );
                                    },
                                    child: Container(
                                      width: 112,
                                      height: 112,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        gradient: const LinearGradient(
                                          colors: [Color(0xFF10B981), Color(0xFF047857)],
                                        ),
                                        border: Border.all(color: Colors.white24, width: 3),
                                      ),
                                      alignment: Alignment.center,
                                      child: Text(
                                        initials,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 44,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 22),
                                  Text(
                                    call.peerName,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 26,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    call.phase == SafeCallPhase.connected
                                        ? '${call.formattedDuration} · ${call.statusSubtitle}'
                                        : call.statusSubtitle,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: Color(0xFFCBD5E1),
                                      fontSize: 14,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                      ),

                      // Bottom Controls
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 26),
                        child: call.phase == SafeCallPhase.incoming
                            ? Row(
                                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                                children: [
                                  _CallActionCircle(
                                    key: const Key('call_reject_btn'),
                                    icon: Icons.call_end_rounded,
                                    label: 'Từ chối',
                                    backgroundColor: AppColors.destructive,
                                    size: 68,
                                    onTap: call.rejectIncomingCall,
                                  ),
                                  _CallActionCircle(
                                    key: const Key('call_accept_btn'),
                                    icon: call.callType == SafeCallType.video
                                        ? Icons.videocam_rounded
                                        : Icons.call_rounded,
                                    label: 'Nghe máy',
                                    backgroundColor: const Color(0xFF10B981),
                                    size: 68,
                                    onTap: call.acceptIncomingCall,
                                  ),
                                ],
                              )
                            : Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  // Safety Action Pill: Emergency SOS inside active call
                                  if (call.phase == SafeCallPhase.connected) ...[
                                    SizedBox(
                                      width: double.infinity,
                                      child: OutlinedButton.icon(
                                        key: const Key('call_sos_btn'),
                                        onPressed: () => _triggerSosDuringCall(context, call),
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: const Color(0xFFFCA5A5),
                                          backgroundColor:
                                              AppColors.destructive.withValues(alpha: 0.18),
                                          side: BorderSide(
                                            color: AppColors.destructive.withValues(alpha: 0.6),
                                          ),
                                          padding: const EdgeInsets.symmetric(vertical: 10),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(16),
                                          ),
                                        ),
                                        icon: const Icon(Icons.sos_rounded, size: 18),
                                        label: const Text(
                                          'Bật SOS Khẩn Cấp ngay trong cuộc gọi',
                                          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 16),
                                  ],
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                                    children: [
                                      _CallActionCircle(
                                        key: const Key('call_mute_btn'),
                                        icon: call.isMuted
                                            ? Icons.mic_off_rounded
                                            : Icons.mic_rounded,
                                        label: call.isMuted ? 'Đang tắt' : 'Mic',
                                        backgroundColor: call.isMuted
                                            ? Colors.white
                                            : Colors.white.withValues(alpha: 0.15),
                                        iconColor: call.isMuted
                                            ? const Color(0xFF0F172A)
                                            : Colors.white,
                                        onTap: call.toggleMute,
                                      ),
                                      _CallActionCircle(
                                        key: const Key('call_speaker_btn'),
                                        icon: call.isSpeakerOn
                                            ? Icons.volume_up_rounded
                                            : Icons.hearing_rounded,
                                        label: call.isSpeakerOn ? 'Loa ngoài' : 'Loa thoại',
                                        backgroundColor: call.isSpeakerOn
                                            ? Colors.white
                                            : Colors.white.withValues(alpha: 0.15),
                                        iconColor: call.isSpeakerOn
                                            ? const Color(0xFF0F172A)
                                            : Colors.white,
                                        onTap: call.toggleSpeaker,
                                      ),
                                      _CallActionCircle(
                                        key: const Key('call_video_toggle_btn'),
                                        icon: call.isVideoEnabled
                                            ? Icons.videocam_rounded
                                            : Icons.videocam_off_rounded,
                                        label: call.isVideoEnabled ? 'Tắt Cam' : 'Bật Video',
                                        backgroundColor: call.isVideoEnabled
                                            ? const Color(0xFF3B82F6)
                                            : Colors.white.withValues(alpha: 0.15),
                                        onTap: call.toggleVideo,
                                      ),
                                      if (call.isVideoEnabled)
                                        _CallActionCircle(
                                          key: const Key('call_switch_cam_btn'),
                                          icon: Icons.cameraswitch_rounded,
                                          label: 'Đổi Cam',
                                          backgroundColor: Colors.white.withValues(alpha: 0.15),
                                          onTap: call.switchCamera,
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 18),
                                  _CallActionCircle(
                                    key: const Key('call_end_btn'),
                                    icon: Icons.call_end_rounded,
                                    label: 'Kết thúc',
                                    backgroundColor: AppColors.destructive,
                                    size: 66,
                                    onTap: call.endCall,
                                  ),
                                ],
                              ),
                      ),
                    ],
                  ),
                ),

                // Local Camera PiP preview in top-right when video enabled
                if (call.isVideoEnabled && call.localVideoFrame != null)
                  Positioned(
                    top: 94,
                    right: 16,
                    child: GestureDetector(
                      onTap: call.switchCamera,
                      child: Container(
                        width: 102,
                        height: 138,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: Colors.white54, width: 2),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.45),
                              blurRadius: 12,
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: Image.memory(
                            call.localVideoFrame!,
                            fit: BoxFit.cover,
                            gaplessPlayback: true,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _CallActionCircle extends StatelessWidget {
  const _CallActionCircle({
    super.key,
    required this.icon,
    required this.label,
    required this.backgroundColor,
    required this.onTap,
    this.iconColor = Colors.white,
    this.size = 56,
  });

  final IconData icon;
  final String label;
  final Color backgroundColor;
  final Color iconColor;
  final double size;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: backgroundColor,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
              width: size,
              height: size,
              child: Icon(icon, color: iconColor, size: size * 0.46),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: const TextStyle(
            color: Colors.white70,
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
