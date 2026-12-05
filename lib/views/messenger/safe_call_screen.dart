import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_theme.dart';
import '../../core/providers/app_provider.dart';
import '../../core/widgets/top_toast.dart';
import '../../services/safe_call_service.dart';
import '../../services/safe_call_webrtc_engine.dart';

/// Full-screen 2-Way HD Voice & Video Call interface (`SafeCall 2.0`):
/// - Render GPU zero-copy qua `RTCVideoView` (Tầng 1 WebRTC H.264 720p/1080p @ 30fps)
/// - Tự động dự phòng mượt qua `ValueListenableBuilder<Uint8List?>` (Tầng 2 Camera2 HD 1-Pass)
/// - Bộ điều khiển HD ngay trong cuộc gọi: Chọn độ nét (SD/HD/FHD), Vừa khung/Toàn màn hình, Đèn Flash & SOS.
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

  Widget _buildRemoteVideoSurface(SafeCallService call) {
    final boxFit = call.isVideoFillCover ? BoxFit.cover : BoxFit.contain;
    final rtcFit = call.isVideoFillCover
        ? RTCVideoViewObjectFit.RTCVideoViewObjectFitCover
        : RTCVideoViewObjectFit.RTCVideoViewObjectFitContain;

    if (call.isWebRtcRemoteReady && call.remoteWebRtcRenderer != null) {
      return Container(
        color: Colors.black,
        child: RTCVideoView(
          call.remoteWebRtcRenderer!,
          objectFit: rtcFit,
          mirror: false,
          filterQuality: FilterQuality.medium,
        ),
      );
    }

    return ValueListenableBuilder<Uint8List?>(
      valueListenable: call.remoteFrameNotifier,
      builder: (_, frameBytes, __) {
        if (frameBytes != null && frameBytes.isNotEmpty) {
          return Container(
            color: Colors.black,
            child: Image.memory(
              frameBytes,
              fit: boxFit,
              filterQuality: FilterQuality.medium,
              gaplessPlayback: true,
            ),
          );
        }
        return Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF0F172A), Color(0xFF1E293B), Color(0xFF0B1120)],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
          ),
        );
      },
    );
  }

  Widget _buildLocalPipPreview(SafeCallService call) {
    if (!call.isVideoEnabled) return const SizedBox.shrink();

    Widget? inner;
    if (call.isWebRtcLocalReady && call.localWebRtcRenderer != null) {
      inner = RTCVideoView(
        call.localWebRtcRenderer!,
        objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
        mirror: call.isFrontCamera,
        filterQuality: FilterQuality.medium,
      );
    } else {
      inner = ValueListenableBuilder<Uint8List?>(
        valueListenable: call.localFrameNotifier,
        builder: (_, bytes, __) {
          if (bytes == null || bytes.isEmpty) return const SizedBox.shrink();
          final img = Image.memory(
            bytes,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.medium,
            gaplessPlayback: true,
          );
          // Lật gương chỉ ở khung xem bản thân cho camera trước; phía người nhận luôn đọc đúng chiều!
          return call.isFrontCamera ? Transform.flip(flipX: true, child: img) : img;
        },
      );
    }

    return Positioned(
      top: 112,
      right: 14,
      child: GestureDetector(
        onTap: call.switchCamera,
        child: Container(
          width: 102,
          height: 142,
          decoration: BoxDecoration(
            color: const Color(0xFF0F172A),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.white60, width: 1.8),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.45),
                blurRadius: 12,
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Stack(
              fit: StackFit.expand,
              children: [
                inner,
                Positioned(
                  right: 5,
                  bottom: 5,
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.55),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.cameraswitch_rounded, color: Colors.white, size: 13),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: SafeCallService.instance,
      builder: (context, _) {
        final call = SafeCallService.instance;
        final hasLiveRemoteVideo =
            call.phase == SafeCallPhase.connected &&
            (call.isWebRtcRemoteReady || (call.remoteVideoEnabled && call.remoteVideoFrame != null));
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
                // Background: Hardware WebRTC or HD Camera2 Video
                if (isVideoMode)
                  _buildRemoteVideoSurface(call)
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

                // Lighter readability gradient when live video is active so faces remain bright & crisp
                IgnorePointer(
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Colors.black.withValues(alpha: hasLiveRemoteVideo ? 0.34 : 0.55),
                          Colors.transparent,
                          Colors.black.withValues(alpha: hasLiveRemoteVideo ? 0.54 : 0.78),
                        ],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                    ),
                  ),
                ),

                SafeArea(
                  child: Column(
                    children: [
                      // Top Bar: SafeSolo Encryption Pill + SIM Fallback
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
                        child: Row(
                          children: [
                            Flexible(
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.35),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(color: Colors.white24),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      call.callType == SafeCallType.video
                                          ? Icons.hd_rounded
                                          : Icons.shield_rounded,
                                      color: const Color(0xFF34D399),
                                      size: 16,
                                    ),
                                    const SizedBox(width: 5),
                                    Flexible(
                                      child: Text(
                                        call.phase == SafeCallPhase.connected
                                            ? 'SafeCall · ${call.formattedDuration}'
                                            : 'SafeCall An Toàn',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            if (call.peerPhone.isNotEmpty)
                              TextButton.icon(
                                key: const Key('call_sim_fallback_btn'),
                                onPressed: () => _callViaSim(call.peerPhone),
                                style: TextButton.styleFrom(
                                  backgroundColor: Colors.black.withValues(alpha: 0.35),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  minimumSize: Size.zero,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(999),
                                    side: const BorderSide(color: Colors.white24),
                                  ),
                                ),
                                icon: const Icon(Icons.phone_forwarded_rounded, size: 14),
                                label: const Text('Gọi SIM', style: TextStyle(fontSize: 11.5)),
                              ),
                          ],
                        ),
                      ),

                      // Nhóm 48: Thanh điều khiển độ nét HD / Tỷ lệ khung / Đèn Flash (cuộn ngang chống tràn 360dp)
                      if (call.phase == SafeCallPhase.connected &&
                          (call.callType == SafeCallType.video || call.isVideoEnabled))
                        Padding(
                          key: const Key('call_hd_controls_bar'),
                          padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: [
                                  _CallVideoChip(
                                    key: const Key('call_quality_btn'),
                                    icon: Icons.high_quality_rounded,
                                    label: '${call.videoQualityBadge} · ${call.activeEngineLabel}',
                                    active: call.videoQuality != SafeCallVideoQuality.sd,
                                    accentColor: const Color(0xFF34D399),
                                    onTap: () {
                                      call.cycleVideoQuality();
                                      TopToast.show(
                                        context,
                                        message: 'Độ nét video: ${call.videoQuality.labelVi}',
                                        icon: Icons.hd_rounded,
                                      );
                                    },
                                  ),
                                  const SizedBox(width: 6),
                                  _CallVideoChip(
                                    key: const Key('call_fit_mode_btn'),
                                    icon: call.isVideoFillCover
                                        ? Icons.fit_screen_rounded
                                        : Icons.fullscreen_rounded,
                                    label: call.isVideoFillCover ? 'Vừa khung' : 'Toàn màn hình',
                                    active: !call.isVideoFillCover,
                                    accentColor: const Color(0xFF38BDF8),
                                    onTap: call.toggleVideoFitMode,
                                  ),
                                  if (call.isVideoEnabled && !call.isFrontCamera) ...[
                                    const SizedBox(width: 6),
                                    _CallVideoChip(
                                      key: const Key('call_torch_btn'),
                                      icon: call.isTorchOn
                                          ? Icons.flashlight_on_rounded
                                          : Icons.flashlight_off_rounded,
                                      label: call.isTorchOn ? 'Tắt Flash' : 'Bật Flash',
                                      active: call.isTorchOn,
                                      accentColor: const Color(0xFFFBBF24),
                                      onTap: call.toggleTorch,
                                    ),
                                  ],
                                ],
                              ),
                            ),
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
                        child: hasLiveRemoteVideo
                            ? Align(
                                alignment: Alignment.topLeft,
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(16, 8, 128, 8),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        call.peerName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 19,
                                          fontWeight: FontWeight.w800,
                                          shadows: [Shadow(color: Colors.black54, blurRadius: 8)],
                                        ),
                                      ),
                                      Text(
                                        call.formattedDuration,
                                        style: const TextStyle(
                                          color: Color(0xFF34D399),
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                          shadows: [Shadow(color: Colors.black54, blurRadius: 6)],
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
                                  Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 20),
                                    child: Text(
                                      call.peerName,
                                      textAlign: TextAlign.center,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 25,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 20),
                                    child: Text(
                                      call.phase == SafeCallPhase.connected
                                          ? '${call.formattedDuration} · ${call.statusSubtitle}'
                                          : call.statusSubtitle,
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        color: Color(0xFFCBD5E1),
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                      ),

                      // Bottom Controls
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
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
                                  if (call.phase == SafeCallPhase.connected) ...[
                                    SizedBox(
                                      width: double.infinity,
                                      child: OutlinedButton.icon(
                                        key: const Key('call_sos_btn'),
                                        onPressed: () => _triggerSosDuringCall(context, call),
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: const Color(0xFFFCA5A5),
                                          backgroundColor:
                                              AppColors.destructive.withValues(alpha: 0.22),
                                          side: BorderSide(
                                            color: AppColors.destructive.withValues(alpha: 0.65),
                                          ),
                                          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(16),
                                          ),
                                        ),
                                        icon: const Icon(Icons.sos_rounded, size: 18),
                                        label: const Text(
                                          'Bật SOS Khẩn Cấp ngay trong cuộc gọi',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 14),
                                  ],
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                                    children: [
                                      Flexible(
                                        child: _CallActionCircle(
                                          key: const Key('call_mute_btn'),
                                          icon: call.isMuted
                                              ? Icons.mic_off_rounded
                                              : Icons.mic_rounded,
                                          label: call.isMuted ? 'Đang tắt' : 'Mic',
                                          backgroundColor: call.isMuted
                                              ? Colors.white
                                              : Colors.white.withValues(alpha: 0.16),
                                          iconColor: call.isMuted
                                              ? const Color(0xFF0F172A)
                                              : Colors.white,
                                          onTap: call.toggleMute,
                                        ),
                                      ),
                                      Flexible(
                                        child: _CallActionCircle(
                                          key: const Key('call_speaker_btn'),
                                          icon: call.isSpeakerOn
                                              ? Icons.volume_up_rounded
                                              : Icons.hearing_rounded,
                                          label: call.isSpeakerOn ? 'Loa ngoài' : 'Loa thoại',
                                          backgroundColor: call.isSpeakerOn
                                              ? Colors.white
                                              : Colors.white.withValues(alpha: 0.16),
                                          iconColor: call.isSpeakerOn
                                              ? const Color(0xFF0F172A)
                                              : Colors.white,
                                          onTap: call.toggleSpeaker,
                                        ),
                                      ),
                                      Flexible(
                                        child: _CallActionCircle(
                                          key: const Key('call_video_toggle_btn'),
                                          icon: call.isVideoEnabled
                                              ? Icons.videocam_rounded
                                              : Icons.videocam_off_rounded,
                                          label: call.isVideoEnabled ? 'Tắt Cam' : 'Bật Video',
                                          backgroundColor: call.isVideoEnabled
                                              ? const Color(0xFF3B82F6)
                                              : Colors.white.withValues(alpha: 0.16),
                                          onTap: call.toggleVideo,
                                        ),
                                      ),
                                      if (call.isVideoEnabled)
                                        Flexible(
                                          child: _CallActionCircle(
                                            key: const Key('call_switch_cam_btn'),
                                            icon: Icons.cameraswitch_rounded,
                                            label: 'Đổi Cam',
                                            backgroundColor: Colors.white.withValues(alpha: 0.16),
                                            onTap: call.switchCamera,
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 16),
                                  _CallActionCircle(
                                    key: const Key('call_end_btn'),
                                    icon: Icons.call_end_rounded,
                                    label: 'Kết thúc',
                                    backgroundColor: AppColors.destructive,
                                    size: 64,
                                    onTap: call.endCall,
                                  ),
                                ],
                              ),
                      ),
                    ],
                  ),
                ),

                // Local Camera PiP preview (GPU WebRTC or HD Camera2)
                if (call.isVideoEnabled && (call.isWebRtcLocalReady || call.localVideoFrame != null))
                  _buildLocalPipPreview(call),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _CallVideoChip extends StatelessWidget {
  const _CallVideoChip({
    super.key,
    required this.icon,
    required this.label,
    required this.active,
    required this.accentColor,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final Color accentColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: active
              ? accentColor.withValues(alpha: 0.24)
              : Colors.black.withValues(alpha: 0.38),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: active ? accentColor.withValues(alpha: 0.85) : Colors.white24,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: active ? accentColor : Colors.white),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                color: active ? Colors.white : Colors.white70,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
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
    this.size = 54,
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
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Colors.white70,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
