import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../../core/app_theme.dart';
import '../../../services/watch_sync_manager.dart';

/// Trình phát Video ngắn inline an toàn bộ nhớ (chỉ khởi tạo ExoPlayer khi người dùng bấm phát).
class SocialVideoPlayer extends StatefulWidget {
  const SocialVideoPlayer({
    super.key,
    required this.videoUrl,
    this.thumbnailUrl,
    this.durationSec = 0,
  });

  final String videoUrl;
  final String? thumbnailUrl;
  final int durationSec;

  @override
  State<SocialVideoPlayer> createState() => _SocialVideoPlayerState();
}

class _SocialVideoPlayerState extends State<SocialVideoPlayer> {
  VideoPlayerController? _controller;
  bool _isInitializing = false;
  bool _isMuted = false;
  String? _errorText;

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _initAndPlay() async {
    if (WatchSyncManager.kIsTesting) return;
    if (_controller != null && _controller!.value.isInitialized) {
      setState(() {
        if (_controller!.value.isPlaying) {
          _controller!.pause();
        } else {
          _controller!.play();
        }
      });
      return;
    }

    setState(() {
      _isInitializing = true;
      _errorText = null;
    });
    try {
      final ctrl = VideoPlayerController.networkUrl(Uri.parse(widget.videoUrl));
      await ctrl.initialize();
      await ctrl.setLooping(true);
      await ctrl.setVolume(_isMuted ? 0.0 : 1.0);
      await ctrl.play();
      ctrl.addListener(_onTick);
      if (!mounted) {
        await ctrl.dispose();
        return;
      }
      setState(() {
        _controller = ctrl;
        _isInitializing = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isInitializing = false;
        _errorText = 'Không thể phát video trực tiếp. Chạm để thử lại.';
      });
    }
  }

  void _onTick() {
    if (mounted) setState(() {});
  }

  void _toggleMute() {
    final ctrl = _controller;
    if (ctrl == null) return;
    setState(() {
      _isMuted = !_isMuted;
      ctrl.setVolume(_isMuted ? 0.0 : 1.0);
    });
  }

  void _openFullscreen() {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _FullscreenVideoViewer(controller: ctrl),
      ),
    );
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = _controller;
    final initialized = ctrl != null && ctrl.value.isInitialized;
    final isPlaying = initialized && ctrl.value.isPlaying;

    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Container(
        color: const Color(0xFF0F172A),
        child: AspectRatio(
          aspectRatio: initialized && ctrl.value.aspectRatio > 0.4
              ? ctrl.value.aspectRatio.clamp(0.75, 1.85)
              : 16 / 9,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (initialized)
                GestureDetector(
                  onTap: _initAndPlay,
                  child: VideoPlayer(ctrl),
                )
              else if (widget.thumbnailUrl != null && widget.thumbnailUrl!.isNotEmpty)
                Image.network(
                  widget.thumbnailUrl!,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => _buildPosterFallback(),
                )
              else
                _buildPosterFallback(),

              // Center play/loading overlay
              if (!isPlaying || _isInitializing || _errorText != null)
                GestureDetector(
                  onTap: _initAndPlay,
                  child: Container(
                    color: Colors.black.withValues(alpha: 0.32),
                    alignment: Alignment.center,
                    child: _isInitializing
                        ? const CircularProgressIndicator(color: Colors.white)
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 56,
                                height: 56,
                                decoration: BoxDecoration(
                                  color: AppColors.primary.withValues(alpha: 0.92),
                                  shape: BoxShape.circle,
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(alpha: 0.35),
                                      blurRadius: 12,
                                    ),
                                  ],
                                ),
                                child: const Icon(
                                  Icons.play_arrow_rounded,
                                  color: Colors.white,
                                  size: 34,
                                ),
                              ),
                              if (_errorText != null) ...[
                                const SizedBox(height: 8),
                                Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 16),
                                  child: Text(
                                    _errorText!,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                  ),
                ),

              // Top duration badge when not yet playing
              if (!initialized && widget.durationSec > 0)
                Positioned(
                  right: 10,
                  top: 10,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      _formatDuration(Duration(seconds: widget.durationSec)),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),

              // Bottom controls when initialized
              if (initialized)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        colors: [
                          Colors.black.withValues(alpha: 0.72),
                          Colors.transparent,
                        ],
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        VideoProgressIndicator(
                          ctrl,
                          allowScrubbing: true,
                          colors: const VideoProgressColors(
                            playedColor: AppColors.primary,
                            bufferedColor: Colors.white38,
                            backgroundColor: Colors.white24,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            InkWell(
                              onTap: _initAndPlay,
                              child: Icon(
                                isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                color: Colors.white,
                                size: 22,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '${_formatDuration(ctrl.value.position)} / ${_formatDuration(ctrl.value.duration)}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const Spacer(),
                            InkWell(
                              onTap: _toggleMute,
                              child: Icon(
                                _isMuted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                                color: Colors.white,
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 12),
                            InkWell(
                              onTap: _openFullscreen,
                              child: const Icon(
                                Icons.fullscreen_rounded,
                                color: Colors.white,
                                size: 22,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPosterFallback() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0F172A), Color(0xFF1E3A5F)],
        ),
      ),
      alignment: Alignment.center,
      child: const Icon(
        Icons.videocam_rounded,
        color: Colors.white30,
        size: 56,
      ),
    );
  }
}

class _FullscreenVideoViewer extends StatefulWidget {
  const _FullscreenVideoViewer({required this.controller});
  final VideoPlayerController controller;

  @override
  State<_FullscreenVideoViewer> createState() => _FullscreenVideoViewerState();
}

class _FullscreenVideoViewerState extends State<_FullscreenVideoViewer> {
  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: Center(
        child: GestureDetector(
          onTap: () {
            setState(() {
              if (ctrl.value.isPlaying) {
                ctrl.pause();
              } else {
                ctrl.play();
              }
            });
          },
          child: AspectRatio(
            aspectRatio: ctrl.value.aspectRatio > 0 ? ctrl.value.aspectRatio : 16 / 9,
            child: VideoPlayer(ctrl),
          ),
        ),
      ),
    );
  }
}
