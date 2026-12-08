import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import 'watch_sync_manager.dart';

/// 3 mức chất lượng hình ảnh Video Call có thể chuyển đổi tức thì trong cuộc gọi SafeCall 2.0.
enum SafeCallVideoQuality { sd, hd, ultra }

extension SafeCallVideoQualityX on SafeCallVideoQuality {
  String get code {
    switch (this) {
      case SafeCallVideoQuality.sd:
        return 'SD';
      case SafeCallVideoQuality.hd:
        return 'HD';
      case SafeCallVideoQuality.ultra:
        return 'ULTRA';
    }
  }

  String get shortBadge {
    switch (this) {
      case SafeCallVideoQuality.sd:
        return 'SD 480p';
      case SafeCallVideoQuality.hd:
        return 'HD 720p';
      case SafeCallVideoQuality.ultra:
        return 'FHD 1080p';
    }
  }

  String get labelVi {
    switch (this) {
      case SafeCallVideoQuality.sd:
        return 'SD 480p (Tiết kiệm 4G)';
      case SafeCallVideoQuality.hd:
        return 'HD 720p (Sắc nét)';
      case SafeCallVideoQuality.ultra:
        return 'Full HD 1080p (Siêu nét)';
    }
  }

  int get width {
    switch (this) {
      case SafeCallVideoQuality.sd:
        return 640;
      case SafeCallVideoQuality.hd:
        return 1280;
      case SafeCallVideoQuality.ultra:
        return 1920;
    }
  }

  int get height {
    switch (this) {
      case SafeCallVideoQuality.sd:
        return 480;
      case SafeCallVideoQuality.hd:
        return 720;
      case SafeCallVideoQuality.ultra:
        return 1080;
    }
  }

  int get fps {
    switch (this) {
      case SafeCallVideoQuality.sd:
        return 24;
      case SafeCallVideoQuality.hd:
        return 30;
      case SafeCallVideoQuality.ultra:
        return 30;
    }
  }

  int get maxBitrateBps {
    switch (this) {
      case SafeCallVideoQuality.sd:
        return 900000;
      case SafeCallVideoQuality.hd:
        return 2200000;
      case SafeCallVideoQuality.ultra:
        return 3500000;
    }
  }

  int get minBitrateBps {
    switch (this) {
      case SafeCallVideoQuality.sd:
        return 300000;
      case SafeCallVideoQuality.hd:
        return 550000;
      case SafeCallVideoQuality.ultra:
        return 900000;
    }
  }

  int get startBitrateKbps {
    switch (this) {
      case SafeCallVideoQuality.sd:
        return 550;
      case SafeCallVideoQuality.hd:
        return 1200;
      case SafeCallVideoQuality.ultra:
        return 2000;
    }
  }

  SafeCallVideoQuality get next {
    switch (this) {
      case SafeCallVideoQuality.sd:
        return SafeCallVideoQuality.hd;
      case SafeCallVideoQuality.hd:
        return SafeCallVideoQuality.ultra;
      case SafeCallVideoQuality.ultra:
        return SafeCallVideoQuality.sd;
    }
  }

  static SafeCallVideoQuality fromCode(String? raw) {
    switch ((raw ?? '').trim().toUpperCase()) {
      case 'SD':
      case 'LOW':
        return SafeCallVideoQuality.sd;
      case 'ULTRA':
      case 'FHD':
      case '1080P':
        return SafeCallVideoQuality.ultra;
      default:
        return SafeCallVideoQuality.hd;
    }
  }
}

/// Tầng 1 SafeCall 2.0 — Động cơ WebRTC phần cứng (H.264/VP8 720p@30fps + Opus 48kHz AEC/NS).
/// Tự tối ưu SDP bitrate, khóa MAINTAIN_RESOLUTION (không làm nhòe hình), render GPU zero-copy
/// và tự báo failover sang Tầng 2 (Camera2 HD 1-Pass) nếu mạng chặn UDP/NAT sau 6 giây.
class SafeCallWebRtcEngine {
  RTCVideoRenderer? _localRenderer;
  RTCVideoRenderer? _remoteRenderer;
  RTCPeerConnection? _pc;
  MediaStream? _localStream;
  MediaStream? _remoteStream;

  final List<RTCIceCandidate> _pendingRemoteCandidates = [];
  bool _remoteDescriptionSet = false;
  bool _isStarted = false;
  bool _isIceConnected = false;
  bool _disposing = false;
  bool _hasFiredFallback = false;
  String? _activeCallId;
  SafeCallVideoQuality _quality = SafeCallVideoQuality.hd;

  Timer? _iceFallbackTimer;
  Timer? _statsTimer;
  int _prevVideoBytes = 0;
  int _prevStatsMs = 0;

  String liveResolution = '';
  int liveFps = 0;
  int liveBitrateKbps = 0;
  String networkQuality = 'Tốt';

  RTCVideoRenderer? get localRenderer => _localRenderer;
  RTCVideoRenderer? get remoteRenderer => _remoteRenderer;
  bool get isStarted => _isStarted;
  bool get isIceConnected => _isIceConnected;
  bool get hasLocalVideo =>
      _localStream != null && _localStream!.getVideoTracks().any((t) => t.enabled);
  bool get hasRemoteVideo =>
      _remoteStream != null && _remoteStream!.getVideoTracks().isNotEmpty;
  SafeCallVideoQuality get quality => _quality;

  /// Tạo ràng buộc capture HD 16:9 + âm thanh Opus khử vọng âm chuẩn.
  static Map<String, dynamic> buildMediaConstraints({
    required bool videoEnabled,
    required bool frontCamera,
    required SafeCallVideoQuality quality,
  }) {
    return <String, dynamic>{
      'audio': <String, dynamic>{
        'echoCancellation': true,
        'noiseSuppression': true,
        'autoGainControl': true,
        'sampleRate': 48000,
      },
      'video': videoEnabled
          ? <String, dynamic>{
              'facingMode': frontCamera ? 'user' : 'environment',
              'width': <String, dynamic>{
                'ideal': quality.width,
                'min': 640,
              },
              'height': <String, dynamic>{
                'ideal': quality.height,
                'min': 480,
              },
              'frameRate': <String, dynamic>{
                'ideal': quality.fps,
                'min': 15,
                'max': quality.fps,
              },
            }
          : false,
    };
  }

  /// Tối ưu SDP: ưu tiên codec phần cứng H.264 trên dòng m=video, chèn b=AS và x-google-*-bitrate
  /// giúp video sắc nét ngay từ giây đầu tiên thay vì bị mờ trong pha dò băng thông WebRTC.
  static String optimizeSdpForSharpVideo(String sdp, SafeCallVideoQuality quality) {
    if (sdp.trim().isEmpty) return sdp;
    final lineSep = sdp.contains('\r\n') ? '\r\n' : '\n';
    final lines = sdp.split(RegExp(r'\r?\n'));

    final videoStartIdx = lines.indexWhere((l) => l.startsWith('m=video '));
    if (videoStartIdx < 0) return sdp;
    var videoEndIdx = lines.indexWhere((l) => l.startsWith('m='), videoStartIdx + 1);
    if (videoEndIdx < 0) videoEndIdx = lines.length;

    // 1. Tìm payload type của H264 (ưu tiên phần cứng MediaCodec Android) và VP8
    final h264Pts = <String>[];
    final vp8Pts = <String>[];
    final rtpMapRegex = RegExp(r'^a=rtpmap:(\d+)\s+([A-Za-z0-9_-]+)/');
    for (var i = videoStartIdx + 1; i < videoEndIdx; i++) {
      final m = rtpMapRegex.firstMatch(lines[i]);
      if (m == null) continue;
      final pt = m.group(1)!;
      final codec = m.group(2)!.toUpperCase();
      if (codec == 'H264') {
        h264Pts.add(pt);
      } else if (codec == 'VP8') {
        vp8Pts.add(pt);
      }
    }

    // Đẩy H264 lên đầu m=video (giữ nguyên toàn bộ payload còn lại để tương thích mọi thiết bị)
    if (h264Pts.isNotEmpty) {
      final parts = lines[videoStartIdx].split(' ');
      if (parts.length > 3) {
        final header = parts.sublist(0, 3);
        final payloads = parts.sublist(3);
        final preferred = [...h264Pts.where(payloads.contains)];
        final rest = payloads.where((p) => !preferred.contains(p)).toList();
        lines[videoStartIdx] = [...header, ...preferred, ...rest].join(' ');
      }
    }

    // 2. Chèn b=AS:<maxKbps> ngay sau dòng c=IN trong khối m=video
    final maxKbps = quality.maxBitrateBps ~/ 1000;
    final minKbps = quality.minBitrateBps ~/ 1000;
    final startKbps = quality.startBitrateKbps;

    var hasBandwidthLine = false;
    var cLineIdx = -1;
    for (var i = videoStartIdx + 1; i < videoEndIdx; i++) {
      if (lines[i].startsWith('b=AS:')) {
        lines[i] = 'b=AS:$maxKbps';
        hasBandwidthLine = true;
      } else if (lines[i].startsWith('c=IN ') && cLineIdx < 0) {
        cLineIdx = i;
      }
    }
    if (!hasBandwidthLine && cLineIdx >= 0) {
      lines.insert(cLineIdx + 1, 'b=AS:$maxKbps');
      videoEndIdx += 1;
    }

    // 3. Bổ sung x-google-min/start/max-bitrate cho H264 / VP8 fmtp
    final targetPts = {...h264Pts, ...vp8Pts};
    for (final pt in targetPts) {
      final fmtpPrefix = 'a=fmtp:$pt ';
      final fmtpIdx = lines.indexWhere(
        (l) => l.startsWith(fmtpPrefix),
        videoStartIdx + 1,
      );
      final bitrateParams =
          'x-google-min-bitrate=$minKbps;x-google-start-bitrate=$startKbps;x-google-max-bitrate=$maxKbps';
      if (fmtpIdx >= 0 && fmtpIdx < videoEndIdx) {
        if (!lines[fmtpIdx].contains('x-google-min-bitrate')) {
          lines[fmtpIdx] = '${lines[fmtpIdx]};$bitrateParams';
        }
      } else {
        final rtpmapIdx = lines.indexWhere(
          (l) => l.startsWith('a=rtpmap:$pt '),
          videoStartIdx + 1,
        );
        if (rtpmapIdx >= 0 && rtpmapIdx < videoEndIdx) {
          lines.insert(rtpmapIdx + 1, 'a=fmtp:$pt $bitrateParams');
          videoEndIdx += 1;
        }
      }
    }

    return lines.join(lineSep);
  }

  Future<bool> start({
    required String callId,
    required bool isCaller,
    required bool videoEnabled,
    required bool frontCamera,
    required SafeCallVideoQuality quality,
    required List<Map<String, dynamic>> iceServers,
    required void Function(String event, Map<String, dynamic> data) emitSignal,
    required VoidCallback onStateChanged,
    required VoidCallback onIceConnected,
    required VoidCallback onFallbackNeeded,
  }) async {
    if (WatchSyncManager.kIsTesting) return false;
    await dispose();

    _disposing = false;
    _hasFiredFallback = false;
    _isIceConnected = false;
    _remoteDescriptionSet = false;
    _pendingRemoteCandidates.clear();
    _activeCallId = callId;
    _quality = quality;

    try {
      _localRenderer = RTCVideoRenderer();
      _remoteRenderer = RTCVideoRenderer();
      await _localRenderer!.initialize();
      await _remoteRenderer!.initialize();

      final constraints = buildMediaConstraints(
        videoEnabled: videoEnabled,
        frontCamera: frontCamera,
        quality: quality,
      );
      _localStream = await navigator.mediaDevices.getUserMedia(constraints);
      _localRenderer!.srcObject = _localStream;

      final config = <String, dynamic>{
        'iceServers': iceServers.isNotEmpty
            ? iceServers
            : <Map<String, dynamic>>[
                {'urls': 'stun:stun.l.google.com:19302'},
                {'urls': 'stun:stun1.l.google.com:19302'},
                {'urls': 'stun:stun.cloudflare.com:3478'},
              ],
        'sdpSemantics': 'unified-plan',
        'bundlePolicy': 'max-bundle',
        'rtcpMuxPolicy': 'require',
      };

      _pc = await createPeerConnection(config);

      for (final track in _localStream!.getTracks()) {
        await _pc!.addTrack(track, _localStream!);
      }

      _pc!.onTrack = (RTCTrackEvent event) {
        if (_disposing) return;
        if (event.streams.isNotEmpty) {
          _remoteStream = event.streams.first;
          _remoteRenderer?.srcObject = _remoteStream;
        } else {
          _remoteStream ??= event.streams.isNotEmpty ? event.streams.first : null;
        }
        onStateChanged();
      };

      _pc!.onAddStream = (MediaStream stream) {
        if (_disposing) return;
        _remoteStream = stream;
        _remoteRenderer?.srcObject = stream;
        onStateChanged();
      };

      _pc!.onIceCandidate = (RTCIceCandidate candidate) {
        if (_disposing || candidate.candidate == null || _activeCallId != callId) return;
        emitSignal('call:webrtc_ice', {
          'callId': callId,
          'candidate': candidate.candidate,
          'sdpMid': candidate.sdpMid,
          'sdpMLineIndex': candidate.sdpMLineIndex ?? 0,
        });
      };

      _pc!.onIceConnectionState = (RTCIceConnectionState state) {
        if (_disposing || _activeCallId != callId) return;
        if (state == RTCIceConnectionState.RTCIceConnectionStateConnected ||
            state == RTCIceConnectionState.RTCIceConnectionStateCompleted) {
          _isIceConnected = true;
          _iceFallbackTimer?.cancel();
          _applySenderEncodingParameters(_quality);
          _startStatsMonitor(onStateChanged);
          onIceConnected();
          onStateChanged();
        } else if (state == RTCIceConnectionState.RTCIceConnectionStateFailed) {
          _triggerFallbackOnce(onFallbackNeeded);
        }
      };

      _isStarted = true;
      onStateChanged();

      if (isCaller) {
        final offer = await _pc!.createOffer({
          'offerToReceiveAudio': true,
          'offerToReceiveVideo': true,
        });
        final tunedSdp = optimizeSdpForSharpVideo(offer.sdp ?? '', _quality);
        final tunedOffer = RTCSessionDescription(tunedSdp, offer.type);
        await _pc!.setLocalDescription(tunedOffer);
        await _applySenderEncodingParameters(_quality);

        emitSignal('call:webrtc_offer', {
          'callId': callId,
          'sdp': tunedOffer.sdp,
          'type': tunedOffer.type,
          'quality': _quality.code,
        });
      }

      // Bộ đếm dự phòng 6 giây: nếu NAT/CGNAT chặn P2P UDP và chưa bật TURN -> tự rơi êm sang Camera2 HD 1-Pass
      _iceFallbackTimer?.cancel();
      _iceFallbackTimer = Timer(const Duration(seconds: 6), () {
        if (!_disposing && !_isIceConnected && _activeCallId == callId) {
          _triggerFallbackOnce(onFallbackNeeded);
        }
      });

      return true;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[SafeCallWebRtcEngine] Start failed, falling back to Camera2 HD: $e');
      }
      await dispose();
      return false;
    }
  }

  void _triggerFallbackOnce(VoidCallback onFallbackNeeded) {
    if (_hasFiredFallback || _disposing) return;
    _hasFiredFallback = true;
    onFallbackNeeded();
  }

  Future<void> handleRemoteOffer({
    required String callId,
    required String sdp,
    required void Function(String event, Map<String, dynamic> data) emitSignal,
  }) async {
    if (_pc == null || _disposing || _activeCallId != callId) return;
    try {
      await _pc!.setRemoteDescription(RTCSessionDescription(sdp, 'offer'));
      _remoteDescriptionSet = true;
      await _flushPendingCandidates();

      final answer = await _pc!.createAnswer({
        'offerToReceiveAudio': true,
        'offerToReceiveVideo': true,
      });
      final tunedSdp = optimizeSdpForSharpVideo(answer.sdp ?? '', _quality);
      final tunedAnswer = RTCSessionDescription(tunedSdp, answer.type);
      await _pc!.setLocalDescription(tunedAnswer);
      await _applySenderEncodingParameters(_quality);

      emitSignal('call:webrtc_answer', {
        'callId': callId,
        'sdp': tunedAnswer.sdp,
        'type': tunedAnswer.type,
        'quality': _quality.code,
      });
    } catch (e) {
      if (kDebugMode) debugPrint('[SafeCallWebRtcEngine] handleRemoteOffer error: $e');
    }
  }

  Future<void> handleRemoteAnswer({
    required String callId,
    required String sdp,
  }) async {
    if (_pc == null || _disposing || _activeCallId != callId) return;
    try {
      await _pc!.setRemoteDescription(RTCSessionDescription(sdp, 'answer'));
      _remoteDescriptionSet = true;
      await _flushPendingCandidates();
      await _applySenderEncodingParameters(_quality);
    } catch (e) {
      if (kDebugMode) debugPrint('[SafeCallWebRtcEngine] handleRemoteAnswer error: $e');
    }
  }

  Future<void> handleRemoteIceCandidate({
    required String callId,
    required String candidate,
    String? sdpMid,
    int sdpMLineIndex = 0,
  }) async {
    if (_pc == null || _disposing || _activeCallId != callId) return;
    final ice = RTCIceCandidate(candidate, sdpMid, sdpMLineIndex);
    if (!_remoteDescriptionSet) {
      _pendingRemoteCandidates.add(ice);
      return;
    }
    try {
      await _pc!.addCandidate(ice);
    } catch (_) {}
  }

  Future<void> _flushPendingCandidates() async {
    if (_pc == null || _pendingRemoteCandidates.isEmpty) return;
    final queued = List<RTCIceCandidate>.from(_pendingRemoteCandidates);
    _pendingRemoteCandidates.clear();
    for (final c in queued) {
      try {
        await _pc!.addCandidate(c);
      } catch (_) {}
    }
  }

  Future<void> _applySenderEncodingParameters(SafeCallVideoQuality quality) async {
    final pc = _pc;
    if (pc == null || _disposing) return;
    try {
      final senders = await pc.getSenders();
      for (final sender in senders) {
        if (sender.track?.kind != 'video') continue;
        final params = sender.parameters;
        params.degradationPreference = RTCDegradationPreference.MAINTAIN_RESOLUTION;
        final encodings = params.encodings;
        if (encodings != null && encodings.isNotEmpty) {
          for (final enc in encodings) {
            enc.maxBitrate = quality.maxBitrateBps;
            enc.minBitrate = quality.minBitrateBps;
            enc.maxFramerate = quality.fps;
            enc.scaleResolutionDownBy = 1.0;
          }
        } else {
          params.encodings = [
            RTCRtpEncoding(
              maxBitrate: quality.maxBitrateBps,
              minBitrate: quality.minBitrateBps,
              maxFramerate: quality.fps,
              scaleResolutionDownBy: 1.0,
            ),
          ];
        }
        await sender.setParameters(params);
      }
    } catch (e) {
      if (kDebugMode) debugPrint('[SafeCallWebRtcEngine] setParameters skipped: $e');
    }
  }

  Future<void> applyQuality(SafeCallVideoQuality quality) async {
    _quality = quality;
    if (_disposing || !_isStarted) return;
    await _applySenderEncodingParameters(quality);
    try {
      final tracks = _localStream?.getVideoTracks() ?? const [];
      for (final t in tracks) {
        await t.applyConstraints({
          'width': quality.width,
          'height': quality.height,
          'frameRate': quality.fps,
        });
      }
    } catch (_) {}
  }

  void setMuted(bool muted) {
    final tracks = _localStream?.getAudioTracks() ?? const [];
    for (final t in tracks) {
      t.enabled = !muted;
    }
  }

  Future<void> setSpeakerphone(bool speakerOn) async {
    if (WatchSyncManager.kIsTesting) return;
    try {
      await Helper.setSpeakerphoneOn(speakerOn);
    } catch (_) {}
  }

  void setVideoEnabled(bool enabled) {
    final tracks = _localStream?.getVideoTracks() ?? const [];
    for (final t in tracks) {
      t.enabled = enabled;
    }
  }

  /// Nhóm 58 P1-7: Bật camera giữa cuộc gọi thoại bằng cách gắn video track mới và tái thương lượng SDP offer.
  Future<bool> enableVideoAndRenegotiate({
    required String callId,
    required bool frontCamera,
    required void Function(String event, Map<String, dynamic> data) emitSignal,
  }) async {
    final pc = _pc;
    if (pc == null || _disposing || WatchSyncManager.kIsTesting) return false;
    final existingTracks = _localStream?.getVideoTracks() ?? const [];
    if (existingTracks.isNotEmpty) {
      for (final t in existingTracks) {
        t.enabled = true;
      }
      return true;
    }
    try {
      final videoConstraints = buildMediaConstraints(
        videoEnabled: true,
        frontCamera: frontCamera,
        quality: _quality,
      );
      final videoStream = await navigator.mediaDevices.getUserMedia({
        'audio': false,
        'video': videoConstraints['video'],
      });
      final tracks = videoStream.getVideoTracks();
      if (tracks.isEmpty) return false;
      final track = tracks.first;
      _localStream ??= videoStream;
      if (_localStream != videoStream) {
        await _localStream!.addTrack(track);
      }
      if (_localRenderer != null) {
        _localRenderer!.srcObject = _localStream;
      }
      await pc.addTrack(track, _localStream!);
      final offer = await pc.createOffer({
        'offerToReceiveAudio': true,
        'offerToReceiveVideo': true,
      });
      final tunedSdp = optimizeSdpForSharpVideo(offer.sdp ?? '', _quality);
      final tunedOffer = RTCSessionDescription(tunedSdp, offer.type);
      await pc.setLocalDescription(tunedOffer);
      await _applySenderEncodingParameters(_quality);
      emitSignal('call:webrtc_offer', {
        'callId': callId,
        'sdp': tunedOffer.sdp,
        'type': tunedOffer.type,
        'quality': _quality.code,
        'renegotiate': true,
      });
      return true;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[SafeCallWebRtcEngine] enableVideoAndRenegotiate error: $e');
      }
      return false;
    }
  }

  Future<bool> switchCamera() async {
    final tracks = _localStream?.getVideoTracks() ?? const [];
    if (tracks.isEmpty) return false;
    try {
      return await Helper.switchCamera(tracks.first);
    } catch (_) {
      return false;
    }
  }

  Future<bool> setTorch(bool enabled) async {
    final tracks = _localStream?.getVideoTracks() ?? const [];
    if (tracks.isEmpty) return false;
    try {
      final supported = await tracks.first.hasTorch();
      if (!supported) return false;
      await tracks.first.setTorch(enabled);
      return true;
    } catch (_) {
      return false;
    }
  }

  void _startStatsMonitor(VoidCallback onStateChanged) {
    _statsTimer?.cancel();
    _prevVideoBytes = 0;
    _prevStatsMs = DateTime.now().millisecondsSinceEpoch;
    _statsTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
      final pc = _pc;
      if (pc == null || _disposing) return;
      try {
        final stats = await pc.getStats();
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        for (final report in stats) {
          if (report.type == 'inbound-rtp' && report.values['mediaType'] == 'video' ||
              report.type == 'inbound-rtp' && report.values['kind'] == 'video') {
            final w = (report.values['frameWidth'] as num?)?.toInt() ?? 0;
            final h = (report.values['frameHeight'] as num?)?.toInt() ?? 0;
            final fps = (report.values['framesPerSecond'] as num?)?.toInt() ?? 0;
            final bytes = (report.values['bytesReceived'] as num?)?.toInt() ?? 0;
            if (w > 0 && h > 0) {
              final shortSide = w < h ? w : h;
              liveResolution = '${shortSide}p';
            }
            if (fps > 0) liveFps = fps;
            if (bytes > _prevVideoBytes && nowMs > _prevStatsMs) {
              final deltaBits = (bytes - _prevVideoBytes) * 8;
              final deltaSec = (nowMs - _prevStatsMs) / 1000.0;
              liveBitrateKbps = (deltaBits / deltaSec / 1000.0).round();
              networkQuality = liveBitrateKbps >= 900
                  ? 'Rất tốt'
                  : liveBitrateKbps >= 400
                      ? 'Ổn định'
                      : 'Mạng yếu';
            }
            _prevVideoBytes = bytes;
            _prevStatsMs = nowMs;
            onStateChanged();
            break;
          }
        }
      } catch (_) {}
    });
  }

  Future<void> dispose() async {
    _disposing = true;
    _isStarted = false;
    _isIceConnected = false;
    _remoteDescriptionSet = false;
    _activeCallId = null;
    _pendingRemoteCandidates.clear();
    _iceFallbackTimer?.cancel();
    _iceFallbackTimer = null;
    _statsTimer?.cancel();
    _statsTimer = null;
    liveResolution = '';
    liveFps = 0;
    liveBitrateKbps = 0;

    try {
      _localStream?.getTracks().forEach((t) => t.stop());
      await _localStream?.dispose();
    } catch (_) {}
    _localStream = null;

    try {
      await _remoteStream?.dispose();
    } catch (_) {}
    _remoteStream = null;

    try {
      await _pc?.close();
    } catch (_) {}
    _pc = null;

    try {
      if (_localRenderer != null) {
        _localRenderer!.srcObject = null;
        await _localRenderer!.dispose();
      }
    } catch (_) {}
    _localRenderer = null;

    try {
      if (_remoteRenderer != null) {
        _remoteRenderer!.srcObject = null;
        await _remoteRenderer!.dispose();
      }
    } catch (_) {}
    _remoteRenderer = null;
  }
}
