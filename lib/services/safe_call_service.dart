import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../core/constants.dart';
import '../core/widgets/top_toast.dart';
import '../views/messenger/safe_call_screen.dart';
import 'api_service.dart';
import 'chat_service.dart';
import 'friend_service.dart';
import 'native_alarm_bridge.dart';
import 'safe_call_webrtc_engine.dart';
import 'watch_sync_manager.dart';

enum SafeCallPhase { idle, outgoing, incoming, connected, ended }

enum SafeCallType { voice, video }

/// SafeCall 2.0 — Real-time 2-Way HD Voice & Video Call coordinator:
/// - Tầng 1 (Chính): WebRTC phần cứng (H.264/VP8 720p/1080p @ 30fps + Opus 48kHz AEC/NS + MAINTAIN_RESOLUTION).
/// - Tầng 2 (Tự động dự phòng sau 6s nếu NAT/UDP bị chặn): Camera2 HD 1-Pass (`FieldCameraStreamer.kt`)
///   gửi nhị phân `volatile` qua WebSocket (không nén đúp JPEG, bật lấy nét AF_CONTINUOUS_VIDEO).
class SafeCallService extends ChangeNotifier {
  SafeCallService._internal();
  static final SafeCallService instance = SafeCallService._internal();

  static const MethodChannel _nativeMethod = MethodChannel('com.example.safesolo/watch_native');
  static const EventChannel _callMediaEvents = EventChannel('com.example.safesolo/call_media_stream');

  final SafeCallWebRtcEngine _webrtc = SafeCallWebRtcEngine();
  final ValueNotifier<Uint8List?> remoteFrameNotifier = ValueNotifier<Uint8List?>(null);
  final ValueNotifier<Uint8List?> localFrameNotifier = ValueNotifier<Uint8List?>(null);

  SafeCallPhase _phase = SafeCallPhase.idle;
  SafeCallType _callType = SafeCallType.voice;
  String? _callId;
  String? _roomId;
  String? _peerId;
  String _peerName = 'Người thân';
  String _peerPhone = '';
  bool _isOutgoingCaller = false;
  bool _isMuted = false;
  bool _isSpeakerOn = false;
  bool _isVideoEnabled = false;
  bool _isFrontCamera = true;
  bool _isTorchOn = false;
  bool _isVideoFillCover = true;
  bool _remoteVideoEnabled = false;
  bool _calleeOnline = true;
  SafeCallVideoQuality _videoQuality = SafeCallVideoQuality.hd;
  bool _usingWebRtc = false;
  bool _usingFallbackCamera = false;
  bool _mediaSessionActive = false;
  String _statusSubtitle = '';
  String? _sosBannerText;
  String? _lastRejectReason;
  String? _lastRejectMessage;
  int _elapsedSeconds = 0;

  Map<String, dynamic>? _pendingRemoteOffer;
  final List<Map<String, dynamic>> _pendingEarlyIce = [];

  bool _bound = false;
  bool _screenOpen = false;
  StreamSubscription<dynamic>? _nativeEventSub;
  Timer? _durationTimer;
  Timer? _ringTimeoutTimer;
  Timer? _hapticRingTimer;

  SafeCallPhase get phase => _phase;
  SafeCallType get callType => _callType;
  String? get callId => _callId;
  String? get roomId => _roomId;
  String? get peerId => _peerId;
  String get peerName => _peerName;
  String get peerPhone => _peerPhone;
  bool get isMuted => _isMuted;
  bool get isSpeakerOn => _isSpeakerOn;
  bool get isVideoEnabled => _isVideoEnabled;
  bool get isFrontCamera => _isFrontCamera;
  bool get isTorchOn => _isTorchOn;
  bool get isVideoFillCover => _isVideoFillCover;
  bool get remoteVideoEnabled => _remoteVideoEnabled;
  bool get calleeOnline => _calleeOnline;
  SafeCallVideoQuality get videoQuality => _videoQuality;
  bool get usingWebRtc => _usingWebRtc;
  bool get usingFallbackCamera => _usingFallbackCamera;
  String get statusSubtitle => _statusSubtitle;
  String? get sosBannerText => _sosBannerText;
  String? get lastRejectReason => _lastRejectReason;
  String? get lastRejectMessage => _lastRejectMessage;
  Uint8List? get remoteVideoFrame => remoteFrameNotifier.value;
  Uint8List? get localVideoFrame => localFrameNotifier.value;
  int get elapsedSeconds => _elapsedSeconds;

  RTCVideoRenderer? get localWebRtcRenderer => _usingWebRtc ? _webrtc.localRenderer : null;
  RTCVideoRenderer? get remoteWebRtcRenderer => _usingWebRtc ? _webrtc.remoteRenderer : null;
  bool get isWebRtcLocalReady => _usingWebRtc && _webrtc.localRenderer != null && _webrtc.hasLocalVideo;
  bool get isWebRtcRemoteReady => _usingWebRtc && _webrtc.remoteRenderer != null && _webrtc.hasRemoteVideo;

  String get activeEngineLabel {
    if (_usingWebRtc && _webrtc.isIceConnected) return 'WebRTC HD P2P';
    if (_usingWebRtc) return 'WebRTC HD';
    if (_usingFallbackCamera) return 'Camera2 HD';
    return 'SafeCall HD';
  }

  String get videoQualityBadge {
    if (_usingWebRtc && _webrtc.liveResolution.isNotEmpty) {
      final fpsPart = _webrtc.liveFps > 0 ? ' · ${_webrtc.liveFps}fps' : '';
      return '${_webrtc.liveResolution}$fpsPart';
    }
    return _videoQuality.shortBadge;
  }

  String get formattedDuration {
    final mm = (_elapsedSeconds ~/ 60).toString().padLeft(2, '0');
    final ss = (_elapsedSeconds % 60).toString().padLeft(2, '0');
    return '$mm:$ss';
  }

  void bindSocket() {
    if (_bound) return;
    _bound = true;
    ChatService.instance.addCallListener(_handleSocketCallEvent);
  }

  void unbindSocket() {
    if (!_bound) return;
    _bound = false;
    ChatService.instance.removeCallListener(_handleSocketCallEvent);
    unawaited(_cleanupLocalMedia());
    _resetState();
  }

  void _handleSocketCallEvent(String event, Map<String, dynamic> payload) {
    final incomingId = payload['callId']?.toString() ?? '';
    switch (event) {
      case 'call:incoming':
        if (_phase != SafeCallPhase.idle && _callId != incomingId) {
          return;
        }
        _callId = incomingId;
        _roomId = payload['roomId']?.toString();
        _peerId = payload['callerId']?.toString();
        _peerName = payload['callerName']?.toString() ?? 'Người thân SafeSolo';
        _peerPhone = payload['callerPhone']?.toString() ?? '';
        _isOutgoingCaller = false;
        _callType = payload['callType']?.toString().toUpperCase() == 'VIDEO'
            ? SafeCallType.video
            : SafeCallType.voice;
        _isVideoEnabled = _callType == SafeCallType.video;
        _remoteVideoEnabled = _callType == SafeCallType.video;
        _isSpeakerOn = _callType == SafeCallType.video;
        _isFrontCamera = true;
        _isTorchOn = false;
        _isMuted = false;
        _sosBannerText = null;
        _elapsedSeconds = 0;
        _pendingRemoteOffer = null;
        _pendingEarlyIce.clear();
        _phase = SafeCallPhase.incoming;
        _statusSubtitle = _callType == SafeCallType.video
            ? 'Cuộc gọi video HD SafeSolo đến...'
            : 'Cuộc gọi thoại SafeSolo đến...';
        notifyListeners();
        _startRingFeedback();
        _presentCallScreenIfNeeded();
        break;

      case 'call:ringing':
        if (incomingId != _callId) return;
        _calleeOnline = payload['calleeOnline'] != false;
        _statusSubtitle = _calleeOnline
            ? 'Đang đổ chuông trên máy $_peerName...'
            : '$_peerName hiện chưa mở app (bạn có thể gọi SIM)...';
        notifyListeners();
        break;

      case 'call:accepted':
        if (incomingId != _callId) return;
        // Chống khởi động media 2 lần nếu nhận call:accepted lặp lại
        if (_phase == SafeCallPhase.connected && _mediaSessionActive) return;
        _stopRingFeedback();
        _phase = SafeCallPhase.connected;
        _statusSubtitle = 'Đã kết nối · Mã hóa SafeSolo HD';
        _startElapsedTimer();
        notifyListeners();
        unawaited(_startLocalMedia());
        break;

      case 'call:busy':
        if (incomingId != _callId) return;
        _finishWithMessage('$_peerName đang bận cuộc gọi khác');
        break;

      case 'call:rejected':
        if (incomingId.isNotEmpty && _callId != null && incomingId != _callId) return;
        final reason = payload['reason']?.toString() ?? 'REJECTED';
        final serverMsg = payload['message']?.toString().trim() ?? '';
        _lastRejectReason = reason;
        final displayMsg = serverMsg.isNotEmpty
            ? serverMsg
            : reason == 'FRIENDSHIP_REQUIRED'
                ? 'Bạn cần kết bạn với $_peerName trước khi nghe gọi.'
                : reason == 'BLOCKED_BY_USER'
                    ? 'Không thể gọi điện vì một trong hai người đã chặn nhau.'
                    : '$_peerName đã từ chối cuộc gọi';
        _lastRejectMessage = displayMsg;
        _finishWithMessage(displayMsg);
        break;

      case 'call:ended':
        if (incomingId != _callId) return;
        _finishWithMessage('Cuộc gọi đã kết thúc');
        break;

      case 'call:webrtc_offer':
        if (incomingId != _callId) return;
        if (_usingWebRtc && _webrtc.isStarted) {
          final sdp = payload['sdp']?.toString() ?? '';
          if (sdp.isNotEmpty) {
            unawaited(
              _webrtc.handleRemoteOffer(
                callId: incomingId,
                sdp: sdp,
                emitSignal: ChatService.instance.emitRaw,
              ),
            );
          }
        } else {
          _pendingRemoteOffer = Map<String, dynamic>.from(payload);
        }
        break;

      case 'call:webrtc_answer':
        if (incomingId != _callId) return;
        final sdp = payload['sdp']?.toString() ?? '';
        if (sdp.isNotEmpty && _usingWebRtc) {
          unawaited(_webrtc.handleRemoteAnswer(callId: incomingId, sdp: sdp));
        }
        break;

      case 'call:webrtc_ice':
        if (incomingId != _callId) return;
        final cand = payload['candidate']?.toString() ?? '';
        if (cand.isEmpty) return;
        if (_usingWebRtc && _webrtc.isStarted) {
          unawaited(
            _webrtc.handleRemoteIceCandidate(
              callId: incomingId,
              candidate: cand,
              sdpMid: payload['sdpMid']?.toString(),
              sdpMLineIndex: (payload['sdpMLineIndex'] as num?)?.toInt() ?? 0,
            ),
          );
        } else {
          _pendingEarlyIce.add(Map<String, dynamic>.from(payload));
        }
        break;

      case 'call:quality_mode':
        if (incomingId != _callId) return;
        final nextQ = SafeCallVideoQualityX.fromCode(payload['quality']?.toString());
        if (nextQ != _videoQuality) {
          _videoQuality = nextQ;
          notifyListeners();
          if (_usingWebRtc) {
            unawaited(_webrtc.applyQuality(nextQ));
          } else if (_usingFallbackCamera && !WatchSyncManager.kIsTesting) {
            unawaited(_nativeMethod.invokeMethod('setFieldCameraQuality', {'quality': nextQ.code}).catchError((_) {}));
          }
        }
        break;

      case 'call:audio_chunk':
        if (incomingId != _callId || _phase != SafeCallPhase.connected || _usingWebRtc) return;
        final b64 = payload['pcmBase64']?.toString() ?? '';
        if (b64.isNotEmpty && !WatchSyncManager.kIsTesting) {
          _nativeMethod.invokeMethod('writeRemoteCallAudio', {'pcmBase64': b64}).catchError((_) {});
        }
        break;

      case 'call:video_frame':
        if (incomingId != _callId || _phase != SafeCallPhase.connected) return;
        // Nếu đang hiển thị mượt qua WebRTC P2P thì bỏ qua khung dự phòng
        if (_usingWebRtc && _webrtc.isIceConnected && _webrtc.hasRemoteVideo) return;
        Uint8List? decodedBytes;
        final rawBytes = payload['frameBytes'];
        if (rawBytes is Uint8List) {
          decodedBytes = rawBytes;
        } else if (rawBytes is List) {
          try {
            decodedBytes = Uint8List.fromList(rawBytes.cast<int>());
          } catch (_) {}
        }
        if (decodedBytes == null) {
          final frameB64 = payload['frameBase64']?.toString() ?? '';
          if (frameB64.isNotEmpty) {
            try {
              decodedBytes = base64Decode(frameB64);
            } catch (_) {}
          }
        }
        if (decodedBytes != null && decodedBytes.isNotEmpty) {
          final wasDisabled = !_remoteVideoEnabled || remoteFrameNotifier.value == null;
          _remoteVideoEnabled = true;
          remoteFrameNotifier.value = decodedBytes;
          // Chỉ notifyListeners toàn màn hình ở khung đầu tiên để chuyển UI sang video mode; các khung sau chỉ repaint đúng vùng ảnh!
          if (wasDisabled) notifyListeners();
        }
        break;

      case 'call:toggle_video':
        if (incomingId != _callId) return;
        _remoteVideoEnabled = payload['enabled'] == true;
        if (!_remoteVideoEnabled) remoteFrameNotifier.value = null;
        notifyListeners();
        break;

      case 'call:sos_alert':
        if (incomingId != _callId) return;
        final fromName = payload['fromName']?.toString() ?? _peerName;
        _sosBannerText = '🚨 $fromName vừa kích hoạt KHẨN CẤP SOS trong cuộc gọi!';
        HapticFeedback.heavyImpact();
        notifyListeners();
        break;
    }
  }

  /// Kiểm tra nhanh trạng thái kết bạn 2 chiều trước khi cho phép thực hiện cuộc gọi.
  bool isFriendshipRequiredForCall(
    String calleeId, {
    bool bypassFriendship = false,
  }) {
    if (bypassFriendship) return false;
    final friendSvc = FriendService.instance;
    if (!friendSvc.hasLoadedFriends) return false;
    return !friendSvc.isAcceptedFriend(calleeId);
  }

  /// Start an outgoing 2-way voice or HD video call to another SafeSolo user.
  Future<bool> startOutgoingCall({
    required String callerId,
    required String callerName,
    String callerPhone = '',
    required String calleeId,
    required String calleeName,
    String calleePhone = '',
    String? roomId,
    required SafeCallType type,
    bool bypassFriendship = false,
    BuildContext? context,
  }) async {
    _lastRejectReason = null;
    _lastRejectMessage = null;

    if (isFriendshipRequiredForCall(calleeId, bypassFriendship: bypassFriendship)) {
      final relStatus = FriendService.instance.relationStatusFor(calleeId);
      final targetLabel = calleeName.isNotEmpty ? calleeName : 'người dùng này';
      final msg = relStatus == 'PENDING_OUTGOING'
          ? 'Đã gửi lời mời kết bạn cho $targetLabel. Vui lòng đợi chấp nhận trước khi nghe gọi.'
          : relStatus == 'PENDING_INCOMING'
              ? '$targetLabel đã gửi lời mời kết bạn. Hãy chấp nhận kết bạn trước khi gọi điện.'
              : 'Bạn cần kết bạn với $targetLabel trước khi gọi thoại hoặc gọi video.';
      _lastRejectReason = 'FRIENDSHIP_REQUIRED';
      _lastRejectMessage = msg;
      notifyListeners();
      final toastCtx = context ?? AppConstants.navigatorKey.currentContext;
      if (toastCtx != null && toastCtx.mounted) {
        TopToast.show(
          toastCtx,
          message: msg,
          icon: Icons.person_add_alt_1_rounded,
          duration: const Duration(seconds: 4),
        );
      }
      return false;
    }

    final nav = context != null ? Navigator.of(context) : null;
    bindSocket();
    if (_phase != SafeCallPhase.idle) {
      await endCall();
    }

    final newCallId = 'call-${DateTime.now().millisecondsSinceEpoch}-${calleeId.hashCode.abs()}';
    _callId = newCallId;
    _roomId = roomId;
    _peerId = calleeId;
    _peerName = calleeName.isNotEmpty ? calleeName : 'Người thân';
    _peerPhone = calleePhone;
    _isOutgoingCaller = true;
    _callType = type;
    _isVideoEnabled = type == SafeCallType.video;
    _remoteVideoEnabled = type == SafeCallType.video;
    _isSpeakerOn = type == SafeCallType.video;
    _isFrontCamera = true;
    _isTorchOn = false;
    _isMuted = false;
    _calleeOnline = true;
    _sosBannerText = null;
    remoteFrameNotifier.value = null;
    localFrameNotifier.value = null;
    _pendingRemoteOffer = null;
    _pendingEarlyIce.clear();
    _elapsedSeconds = 0;
    _phase = SafeCallPhase.outgoing;
    _statusSubtitle = 'Đang kết nối tới $_peerName...';
    notifyListeners();

    ChatService.instance.emitRaw('call:invite', {
      'callId': newCallId,
      'roomId': roomId,
      'callerId': callerId,
      'callerName': callerName,
      'callerPhone': callerPhone,
      'calleeId': calleeId,
      'calleeName': _peerName,
      'calleePhone': calleePhone,
      'callType': type == SafeCallType.video ? 'VIDEO' : 'VOICE',
    });

    _ringTimeoutTimer?.cancel();
    _ringTimeoutTimer = Timer(const Duration(seconds: 35), () {
      if (_phase == SafeCallPhase.outgoing && _callId == newCallId) {
        endCall();
      }
    });

    _presentCallScreenIfNeeded(navigator: nav);
    return true;
  }

  Future<void> acceptIncomingCall() async {
    if (_phase != SafeCallPhase.incoming || _callId == null) return;
    _stopRingFeedback();
    _phase = SafeCallPhase.connected;
    _statusSubtitle = 'Đã kết nối · Mã hóa SafeSolo HD';
    _startElapsedTimer();
    notifyListeners();

    ChatService.instance.emitRaw('call:accept', {'callId': _callId});
    await _startLocalMedia();
  }

  Future<void> rejectIncomingCall() async {
    final id = _callId;
    _stopRingFeedback();
    if (id != null) {
      ChatService.instance.emitRaw('call:reject', {
        'callId': id,
        'reason': 'REJECTED',
      });
    }
    _finishWithMessage('Đã từ chối cuộc gọi');
  }

  Future<void> endCall() async {
    final id = _callId;
    final dur = _elapsedSeconds;
    _stopRingFeedback();
    await _cleanupLocalMedia();
    if (id != null) {
      ChatService.instance.emitRaw('call:end', {
        'callId': id,
        'durationSeconds': dur,
      });
    }
    _finishWithMessage('Cuộc gọi đã kết thúc');
  }

  Future<void> toggleMute() async {
    _isMuted = !_isMuted;
    notifyListeners();
    if (_usingWebRtc) {
      _webrtc.setMuted(_isMuted);
    } else if (!WatchSyncManager.kIsTesting) {
      await _nativeMethod.invokeMethod('setCallMute', {'muted': _isMuted}).catchError((_) {});
    }
  }

  Future<void> toggleSpeaker() async {
    _isSpeakerOn = !_isSpeakerOn;
    notifyListeners();
    if (_usingWebRtc) {
      await _webrtc.setSpeakerphone(_isSpeakerOn);
    } else if (!WatchSyncManager.kIsTesting) {
      await _nativeMethod
          .invokeMethod('setCallSpeaker', {'speakerOn': _isSpeakerOn})
          .catchError((_) {});
    }
  }

  Future<void> toggleVideo() async {
    _isVideoEnabled = !_isVideoEnabled;
    if (!_isVideoEnabled) {
      localFrameNotifier.value = null;
      _isTorchOn = false;
    }
    notifyListeners();

    if (_callId != null) {
      ChatService.instance.emitRaw('call:toggle_video', {
        'callId': _callId,
        'enabled': _isVideoEnabled,
      });
    }

    if (WatchSyncManager.kIsTesting) return;
    if (_usingWebRtc) {
      if (_isVideoEnabled && !_webrtc.hasLocalVideo && _callId != null) {
        await _webrtc.enableVideoAndRenegotiate(
          callId: _callId!,
          frontCamera: _isFrontCamera,
          emitSignal: (ev, data) => ChatService.instance.emitRaw(ev, data),
        );
      } else {
        _webrtc.setVideoEnabled(_isVideoEnabled);
      }
      return;
    }
    if (_isVideoEnabled && _phase == SafeCallPhase.connected) {
      await _nativeMethod.invokeMethod('startFieldCameraStream', {
        'facing': _isFrontCamera ? 'front' : 'back',
        'quality': _videoQuality.code,
        'includeBase64': false,
      }).catchError((_) {});
    } else {
      await _nativeMethod.invokeMethod('stopFieldCameraStream').catchError((_) {});
    }
  }

  Future<void> switchCamera() async {
    if (!_isVideoEnabled) return;
    _isFrontCamera = !_isFrontCamera;
    if (_isFrontCamera) _isTorchOn = false;
    notifyListeners();
    if (WatchSyncManager.kIsTesting) return;
    if (_usingWebRtc) {
      await _webrtc.switchCamera();
    } else {
      await _nativeMethod.invokeMethod('switchFieldCamera').catchError((_) {});
    }
  }

  /// Nhóm 48: Chuyển nhanh chất lượng video SD (480p) -> HD (720p) -> Siêu nét (1080p) ngay khi đang gọi.
  Future<void> cycleVideoQuality() async {
    await setVideoQuality(_videoQuality.next);
  }

  Future<void> setVideoQuality(SafeCallVideoQuality next) async {
    if (_videoQuality == next) return;
    _videoQuality = next;
    notifyListeners();
    if (_callId != null) {
      ChatService.instance.emitRaw('call:quality_mode', {
        'callId': _callId,
        'quality': next.code,
      });
    }
    if (WatchSyncManager.kIsTesting) return;
    if (_usingWebRtc) {
      await _webrtc.applyQuality(next);
    } else if (_usingFallbackCamera) {
      await _nativeMethod
          .invokeMethod('setFieldCameraQuality', {'quality': next.code})
          .catchError((_) {});
    }
  }

  /// Nhóm 48: Bật/tắt đèn pin Flash khi dùng camera sau trong môi trường thiếu sáng.
  Future<void> toggleTorch() async {
    if (_isFrontCamera || !_isVideoEnabled) return;
    _isTorchOn = !_isTorchOn;
    notifyListeners();
    if (WatchSyncManager.kIsTesting) return;
    if (_usingWebRtc) {
      await _webrtc.setTorch(_isTorchOn);
    } else if (_usingFallbackCamera) {
      await _nativeMethod
          .invokeMethod('setFieldCameraTorch', {'enabled': _isTorchOn})
          .catchError((_) {});
    }
  }

  /// Nhóm 48: Chuyển tỷ lệ hiển thị Toàn màn hình (Cover) <-> Vừa khung (Contain — không cắt mất cạnh hình).
  void toggleVideoFitMode() {
    _isVideoFillCover = !_isVideoFillCover;
    notifyListeners();
  }

  void sendSosInCall({required String fromName, double? lat, double? lng}) {
    if (_callId == null) return;
    _sosBannerText = '🚨 Đã phát cảnh báo SOS tới $_peerName!';
    notifyListeners();
    ChatService.instance.emitRaw('call:sos_alert', {
      'callId': _callId,
      'fromName': fromName,
      if (lat != null) 'lat': lat,
      if (lng != null) 'lng': lng,
    });
  }

  Future<void> _startLocalMedia() async {
    if (WatchSyncManager.kIsTesting || _mediaSessionActive || _callId == null) return;
    _mediaSessionActive = true;
    final activeCallId = _callId!;

    await _nativeMethod
        .invokeMethod('setCallKeepScreenOn', {'enabled': true})
        .catchError((_) {});

    // 1. Ưu tiên Tầng 1: WebRTC phần cứng (H.264/VP8 720p@30fps + Opus 48kHz)
    final iceServers = await ApiService.instance.getCallIceServers();
    if (_phase != SafeCallPhase.connected || _callId != activeCallId) return;

    final webrtcOk = await _webrtc.start(
      callId: activeCallId,
      isCaller: _isOutgoingCaller,
      videoEnabled: _isVideoEnabled,
      frontCamera: _isFrontCamera,
      quality: _videoQuality,
      iceServers: iceServers,
      emitSignal: ChatService.instance.emitRaw,
      onStateChanged: () {
        if (_phase == SafeCallPhase.connected) notifyListeners();
      },
      onIceConnected: () {
        _statusSubtitle = 'WebRTC HD · Mã hóa trực tiếp';
        unawaited(_webrtc.setSpeakerphone(_isSpeakerOn));
        _webrtc.setMuted(_isMuted);
        notifyListeners();
      },
      onFallbackNeeded: () {
        if (_phase == SafeCallPhase.connected && _callId == activeCallId && !_usingFallbackCamera) {
          unawaited(_switchToCamera2Fallback(activeCallId));
        }
      },
    );

    if (webrtcOk && _phase == SafeCallPhase.connected && _callId == activeCallId) {
      _usingWebRtc = true;
      _usingFallbackCamera = false;
      await _webrtc.setSpeakerphone(_isSpeakerOn);
      _webrtc.setMuted(_isMuted);
      notifyListeners();

      // Tiêu thụ offer/ICE đến sớm trong khi callee đang mở camera WebRTC
      if (_pendingRemoteOffer != null && _pendingRemoteOffer!['callId']?.toString() == activeCallId) {
        final offerSdp = _pendingRemoteOffer!['sdp']?.toString() ?? '';
        _pendingRemoteOffer = null;
        if (offerSdp.isNotEmpty) {
          await _webrtc.handleRemoteOffer(
            callId: activeCallId,
            sdp: offerSdp,
            emitSignal: ChatService.instance.emitRaw,
          );
        }
      }
      if (_pendingEarlyIce.isNotEmpty) {
        final queued = List<Map<String, dynamic>>.from(_pendingEarlyIce);
        _pendingEarlyIce.clear();
        for (final p in queued) {
          if (p['callId']?.toString() != activeCallId) continue;
          final cand = p['candidate']?.toString() ?? '';
          if (cand.isNotEmpty) {
            await _webrtc.handleRemoteIceCandidate(
              callId: activeCallId,
              candidate: cand,
              sdpMid: p['sdpMid']?.toString(),
              sdpMLineIndex: (p['sdpMLineIndex'] as num?)?.toInt() ?? 0,
            );
          }
        }
      }
      return;
    }

    // 2. Dự phòng tức thì sang Tầng 2 (Camera2 HD 1-Pass + Binary WebSocket) nếu WebRTC lỗi phần cứng
    await _switchToCamera2Fallback(activeCallId);
  }

  Future<void> _switchToCamera2Fallback(String expectedCallId) async {
    if (WatchSyncManager.kIsTesting || _phase != SafeCallPhase.connected || _callId != expectedCallId) return;
    _usingWebRtc = false;
    _usingFallbackCamera = true;
    await _webrtc.dispose();
    _statusSubtitle = 'Camera2 HD · Kết nối ổn định';
    notifyListeners();

    await _nativeEventSub?.cancel();
    _nativeEventSub = _callMediaEvents.receiveBroadcastStream().listen(
      (event) {
        if (_phase != SafeCallPhase.connected || _callId != expectedCallId) return;
        if (event is! Map) return;
        final type = event['sensorType']?.toString() ?? '';
        if (type == 'VOICE_CALL_AUDIO_CHUNK') {
          final pcm = event['pcmBase64']?.toString() ?? '';
          if (pcm.isNotEmpty && !_isMuted) {
            ChatService.instance.emitRaw('call:audio_chunk', {
              'callId': expectedCallId,
              'pcmBase64': pcm,
              'sampleRate': 16000,
            });
          }
        } else if (type == 'FIELD_CAMERA_FRAME' && _isVideoEnabled) {
          Uint8List? bytes;
          final rawBytes = event['frameBytes'];
          if (rawBytes is Uint8List) {
            bytes = rawBytes;
          } else if (rawBytes is List) {
            try {
              bytes = Uint8List.fromList(rawBytes.cast<int>());
            } catch (_) {}
          }
          if (bytes == null) {
            final b64 = event['frameBase64']?.toString() ?? '';
            if (b64.isNotEmpty) {
              try {
                bytes = base64Decode(b64);
              } catch (_) {}
            }
          }
          if (bytes != null && bytes.isNotEmpty) {
            final hadLocal = localFrameNotifier.value != null;
            localFrameNotifier.value = bytes;
            if (!hadLocal) notifyListeners();
            // Gửi nhị phân trực tiếp qua WebSocket volatile (giảm 33% băng thông so với Base64!)
            ChatService.instance.emitRaw('call:video_frame', {
              'callId': expectedCallId,
              'frameBytes': bytes,
              'facing': _isFrontCamera ? 'front' : 'back',
              'quality': _videoQuality.code,
            });
          }
        }
      },
      onError: (_) {},
    );

    try {
      await _nativeMethod.invokeMethod('startVoiceCallEngine', {
        'speakerOn': _isSpeakerOn,
      });
    } catch (_) {}

    if (_isVideoEnabled) {
      try {
        await _nativeMethod.invokeMethod('startFieldCameraStream', {
          'facing': _isFrontCamera ? 'front' : 'back',
          'quality': _videoQuality.code,
          'includeBase64': false,
        });
      } catch (_) {}
    }
  }

  Future<void> _cleanupLocalMedia() async {
    _mediaSessionActive = false;
    _usingWebRtc = false;
    _usingFallbackCamera = false;
    _pendingRemoteOffer = null;
    _pendingEarlyIce.clear();
    _durationTimer?.cancel();
    _durationTimer = null;
    _ringTimeoutTimer?.cancel();
    _ringTimeoutTimer = null;
    await _nativeEventSub?.cancel();
    _nativeEventSub = null;
    await _webrtc.dispose();
    if (!WatchSyncManager.kIsTesting) {
      await _nativeMethod.invokeMethod('stopVoiceCallEngine').catchError((_) {});
      await _nativeMethod.invokeMethod('stopFieldCameraStream').catchError((_) {});
      await _nativeMethod.invokeMethod('setCallKeepScreenOn', {'enabled': false}).catchError((_) {});
    }
  }

  void _startElapsedTimer() {
    _durationTimer?.cancel();
    _elapsedSeconds = 0;
    _durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_phase == SafeCallPhase.connected) {
        _elapsedSeconds += 1;
        notifyListeners();
      }
    });
  }

  void _startRingFeedback() {
    _hapticRingTimer?.cancel();
    unawaited(NativeAlarmBridge.instance.startRingtone());
    HapticFeedback.heavyImpact();
    _hapticRingTimer = Timer.periodic(const Duration(milliseconds: 1400), (_) {
      if (_phase == SafeCallPhase.incoming) {
        HapticFeedback.heavyImpact();
      } else {
        _hapticRingTimer?.cancel();
      }
    });
  }

  void _stopRingFeedback() {
    _hapticRingTimer?.cancel();
    _hapticRingTimer = null;
    _ringTimeoutTimer?.cancel();
    _ringTimeoutTimer = null;
    unawaited(NativeAlarmBridge.instance.stopRingtone());
  }

  void _finishWithMessage(String message) {
    _stopRingFeedback();
    unawaited(_cleanupLocalMedia());
    _phase = SafeCallPhase.ended;
    _statusSubtitle = message;
    notifyListeners();

    Future<void>.delayed(const Duration(milliseconds: 900), () {
      if (_phase == SafeCallPhase.ended) {
        _closeCallScreenIfOpen();
        _resetState();
      }
    });
  }

  void _resetState() {
    _phase = SafeCallPhase.idle;
    _callId = null;
    _roomId = null;
    _peerId = null;
    _isOutgoingCaller = false;
    _isTorchOn = false;
    remoteFrameNotifier.value = null;
    localFrameNotifier.value = null;
    _sosBannerText = null;
    _elapsedSeconds = 0;
    notifyListeners();
  }

  void _presentCallScreenIfNeeded({NavigatorState? navigator}) {
    if (_screenOpen) return;
    final nav = navigator ?? AppConstants.navigatorKey.currentState;
    if (nav == null) return;
    _screenOpen = true;
    nav
        .push(
          MaterialPageRoute<void>(
            fullscreenDialog: true,
            builder: (_) => const SafeCallScreen(),
          ),
        )
        .whenComplete(() {
      _screenOpen = false;
    });
  }

  void _closeCallScreenIfOpen() {
    if (!_screenOpen) return;
    final nav = AppConstants.navigatorKey.currentState;
    if (nav != null && nav.canPop()) {
      nav.pop();
    }
    _screenOpen = false;
  }

  /// Helper for widget tests to inspect UI states cleanly.
  @visibleForTesting
  void setTestState({
    required SafeCallPhase phase,
    SafeCallType type = SafeCallType.voice,
    String peerName = 'Minh Anh',
    String peerPhone = '0913843958',
    int elapsedSeconds = 0,
    bool isMuted = false,
    bool isSpeakerOn = false,
    bool isVideoEnabled = false,
    bool isFrontCamera = true,
    SafeCallVideoQuality videoQuality = SafeCallVideoQuality.hd,
    String? statusSubtitle,
  }) {
    _phase = phase;
    _callType = type;
    _peerName = peerName;
    _peerPhone = peerPhone;
    _elapsedSeconds = elapsedSeconds;
    _isMuted = isMuted;
    _isSpeakerOn = isSpeakerOn;
    _isVideoEnabled = isVideoEnabled;
    _remoteVideoEnabled = isVideoEnabled;
    _isFrontCamera = isFrontCamera;
    _videoQuality = videoQuality;
    _statusSubtitle = statusSubtitle ??
        (phase == SafeCallPhase.incoming
            ? 'Cuộc gọi SafeSolo đến...'
            : phase == SafeCallPhase.connected
                ? 'Đã kết nối · Mã hóa SafeSolo HD'
                : 'Đang đổ chuông...');
    notifyListeners();
  }
}
