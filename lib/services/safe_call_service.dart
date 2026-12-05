import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/constants.dart';
import '../core/widgets/top_toast.dart';
import '../views/messenger/safe_call_screen.dart';
import 'chat_service.dart';
import 'friend_service.dart';
import 'native_alarm_bridge.dart';
import 'watch_sync_manager.dart';

enum SafeCallPhase { idle, outgoing, incoming, connected, ended }

enum SafeCallType { voice, video }

/// Real-time 2-Way Voice & Video Call coordinator between two SafeSolo phones
/// (e.g., Galaxy A53 <-> Galaxy A71) over Socket.IO + Android Native AudioRecord/Track
/// and Camera2 (`FieldCameraStreamer`).
class SafeCallService extends ChangeNotifier {
  SafeCallService._internal();
  static final SafeCallService instance = SafeCallService._internal();

  static const MethodChannel _nativeMethod = MethodChannel('com.example.safesolo/watch_native');
  static const EventChannel _nativeEvents = EventChannel('com.example.safesolo/watch_sensors');

  SafeCallPhase _phase = SafeCallPhase.idle;
  SafeCallType _callType = SafeCallType.voice;
  String? _callId;
  String? _roomId;
  String? _peerId;
  String _peerName = 'Người thân';
  String _peerPhone = '';
  bool _isMuted = false;
  bool _isSpeakerOn = false;
  bool _isVideoEnabled = false;
  bool _isFrontCamera = true;
  bool _remoteVideoEnabled = false;
  bool _calleeOnline = true;
  String _statusSubtitle = '';
  String? _sosBannerText;
  String? _lastRejectReason;
  String? _lastRejectMessage;
  Uint8List? _remoteVideoFrame;
  Uint8List? _localVideoFrame;
  int _elapsedSeconds = 0;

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
  bool get remoteVideoEnabled => _remoteVideoEnabled;
  bool get calleeOnline => _calleeOnline;
  String get statusSubtitle => _statusSubtitle;
  String? get sosBannerText => _sosBannerText;
  String? get lastRejectReason => _lastRejectReason;
  String? get lastRejectMessage => _lastRejectMessage;
  Uint8List? get remoteVideoFrame => _remoteVideoFrame;
  Uint8List? get localVideoFrame => _localVideoFrame;
  int get elapsedSeconds => _elapsedSeconds;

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
    _cleanupLocalMedia();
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
        _callType = payload['callType']?.toString().toUpperCase() == 'VIDEO'
            ? SafeCallType.video
            : SafeCallType.voice;
        _isVideoEnabled = _callType == SafeCallType.video;
        _remoteVideoEnabled = _callType == SafeCallType.video;
        _isSpeakerOn = _callType == SafeCallType.video;
        _isMuted = false;
        _sosBannerText = null;
        _elapsedSeconds = 0;
        _phase = SafeCallPhase.incoming;
        _statusSubtitle = _callType == SafeCallType.video
            ? 'Cuộc gọi video SafeSolo đến...'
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
        _stopRingFeedback();
        _phase = SafeCallPhase.connected;
        _statusSubtitle = 'Đã kết nối · Mã hóa SafeSolo';
        _startElapsedTimer();
        notifyListeners();
        _startLocalMedia();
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

      case 'call:audio_chunk':
        if (incomingId != _callId || _phase != SafeCallPhase.connected) return;
        final b64 = payload['pcmBase64']?.toString() ?? '';
        if (b64.isNotEmpty && !WatchSyncManager.kIsTesting) {
          _nativeMethod.invokeMethod('writeRemoteCallAudio', {'pcmBase64': b64}).catchError((_) {});
        }
        break;

      case 'call:video_frame':
        if (incomingId != _callId || _phase != SafeCallPhase.connected) return;
        final frameB64 = payload['frameBase64']?.toString() ?? '';
        if (frameB64.isNotEmpty) {
          try {
            _remoteVideoFrame = base64Decode(frameB64);
            _remoteVideoEnabled = true;
            notifyListeners();
          } catch (_) {}
        }
        break;

      case 'call:toggle_video':
        if (incomingId != _callId) return;
        _remoteVideoEnabled = payload['enabled'] == true;
        if (!_remoteVideoEnabled) _remoteVideoFrame = null;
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
  bool isFriendshipRequiredForCall(String calleeId) {
    final friendSvc = FriendService.instance;
    if (!friendSvc.hasLoadedFriends) return false;
    return !friendSvc.isAcceptedFriend(calleeId);
  }

  /// Start an outgoing 2-way voice or video call to another SafeSolo user.
  /// Strictly enforces mutual friendship (`FriendConnection.ACCEPTED`) on both client & server.
  Future<bool> startOutgoingCall({
    required String callerId,
    required String callerName,
    String callerPhone = '',
    required String calleeId,
    required String calleeName,
    String calleePhone = '',
    String? roomId,
    required SafeCallType type,
    BuildContext? context,
  }) async {
    _lastRejectReason = null;
    _lastRejectMessage = null;

    if (isFriendshipRequiredForCall(calleeId)) {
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
    _callType = type;
    _isVideoEnabled = type == SafeCallType.video;
    _remoteVideoEnabled = type == SafeCallType.video;
    _isSpeakerOn = type == SafeCallType.video;
    _isFrontCamera = true;
    _isMuted = false;
    _calleeOnline = true;
    _sosBannerText = null;
    _remoteVideoFrame = null;
    _localVideoFrame = null;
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
    _statusSubtitle = 'Đã kết nối · Mã hóa SafeSolo';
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
    if (!WatchSyncManager.kIsTesting) {
      await _nativeMethod.invokeMethod('setCallMute', {'muted': _isMuted}).catchError((_) {});
    }
  }

  Future<void> toggleSpeaker() async {
    _isSpeakerOn = !_isSpeakerOn;
    notifyListeners();
    if (!WatchSyncManager.kIsTesting) {
      await _nativeMethod
          .invokeMethod('setCallSpeaker', {'speakerOn': _isSpeakerOn})
          .catchError((_) {});
    }
  }

  Future<void> toggleVideo() async {
    _isVideoEnabled = !_isVideoEnabled;
    if (!_isVideoEnabled) {
      _localVideoFrame = null;
    }
    notifyListeners();

    if (_callId != null) {
      ChatService.instance.emitRaw('call:toggle_video', {
        'callId': _callId,
        'enabled': _isVideoEnabled,
      });
    }

    if (WatchSyncManager.kIsTesting) return;
    if (_isVideoEnabled && _phase == SafeCallPhase.connected) {
      await _nativeMethod.invokeMethod('startFieldCameraStream', {
        'facing': _isFrontCamera ? 'front' : 'back',
      }).catchError((_) {});
    } else {
      await _nativeMethod.invokeMethod('stopFieldCameraStream').catchError((_) {});
    }
  }

  Future<void> switchCamera() async {
    if (!_isVideoEnabled) return;
    _isFrontCamera = !_isFrontCamera;
    notifyListeners();
    if (!WatchSyncManager.kIsTesting) {
      await _nativeMethod.invokeMethod('switchFieldCamera').catchError((_) {});
    }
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
    if (WatchSyncManager.kIsTesting) return;

    await _nativeEventSub?.cancel();
    _nativeEventSub = _nativeEvents.receiveBroadcastStream().listen(
      (event) {
        if (_phase != SafeCallPhase.connected || _callId == null) return;
        if (event is! Map) return;
        final type = event['sensorType']?.toString() ?? '';
        if (type == 'VOICE_CALL_AUDIO_CHUNK') {
          final pcm = event['pcmBase64']?.toString() ?? '';
          if (pcm.isNotEmpty && !_isMuted) {
            ChatService.instance.emitRaw('call:audio_chunk', {
              'callId': _callId,
              'pcmBase64': pcm,
              'sampleRate': 16000,
            });
          }
        } else if (type == 'FIELD_CAMERA_FRAME' && _isVideoEnabled) {
          final b64 = event['frameBase64']?.toString() ?? '';
          if (b64.isNotEmpty) {
            try {
              _localVideoFrame = base64Decode(b64);
              notifyListeners();
            } catch (_) {}
            ChatService.instance.emitRaw('call:video_frame', {
              'callId': _callId,
              'frameBase64': b64,
              'facing': _isFrontCamera ? 'front' : 'back',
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
        });
      } catch (_) {}
    }
  }

  Future<void> _cleanupLocalMedia() async {
    _durationTimer?.cancel();
    _durationTimer = null;
    _ringTimeoutTimer?.cancel();
    _ringTimeoutTimer = null;
    await _nativeEventSub?.cancel();
    _nativeEventSub = null;
    if (!WatchSyncManager.kIsTesting) {
      await _nativeMethod.invokeMethod('stopVoiceCallEngine').catchError((_) {});
      await _nativeMethod.invokeMethod('stopFieldCameraStream').catchError((_) {});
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
    _cleanupLocalMedia();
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
    _remoteVideoFrame = null;
    _localVideoFrame = null;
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
    _statusSubtitle = statusSubtitle ??
        (phase == SafeCallPhase.incoming
            ? 'Cuộc gọi SafeSolo đến...'
            : phase == SafeCallPhase.connected
                ? 'Đã kết nối · Mã hóa SafeSolo'
                : 'Đang đổ chuông...');
    notifyListeners();
  }
}
