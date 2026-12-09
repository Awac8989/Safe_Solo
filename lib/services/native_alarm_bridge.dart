import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Nhóm 22C: Cầu nối Native Android cho Còi hú thật (STREAM_ALARM), Đèn Flash LED SOS Morse,
/// Loa TTS song ngữ, Chuông cuộc gọi, Chế độ đánh thức màn hình khóa và Gọi khẩn cấp.
class NativeAlarmBridge {
  NativeAlarmBridge._();
  static final NativeAlarmBridge instance = NativeAlarmBridge._();

  static const MethodChannel _channel = MethodChannel('com.example.safesolo/alarm_native');

  void Function(Map<String, dynamic> payload)? _checkinAlarmCallback;
  void Function(Map<String, dynamic> payload)? _emergencyLaunchCallback;
  final List<void Function(Map<String, dynamic> event)> _aiTtsListeners = [];
  final List<void Function(Map<String, dynamic> event)> _hardwareSosListeners = [];
  bool _handlerBound = false;

  void addAiTtsListener(void Function(Map<String, dynamic> event) listener) {
    _ensureMethodCallHandler();
    if (!_aiTtsListeners.contains(listener)) {
      _aiTtsListeners.add(listener);
    }
  }

  void removeAiTtsListener(void Function(Map<String, dynamic> event) listener) {
    _aiTtsListeners.remove(listener);
  }

  /// Nhóm 66: Lắng nghe sự kiện phím cứng Giảm âm lượng 5 lần mở bảng đếm ngược SOS 3s.
  void addHardwareSosListener(void Function(Map<String, dynamic> event) listener) {
    _ensureMethodCallHandler();
    if (!_hardwareSosListeners.contains(listener)) {
      _hardwareSosListeners.add(listener);
    }
  }

  void removeHardwareSosListener(void Function(Map<String, dynamic> event) listener) {
    _hardwareSosListeners.remove(listener);
  }

  void _ensureMethodCallHandler() {
    if (kIsWeb || _handlerBound) return;
    _handlerBound = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onCheckinAlarmTriggered') {
        final raw = Map<String, dynamic>.from(call.arguments as Map? ?? const {});
        _checkinAlarmCallback?.call(_decodeAlarmPayload(raw));
      } else if (call.method == 'onEmergencyLaunchAction') {
        final raw = Map<String, dynamic>.from(call.arguments as Map? ?? const {});
        _emergencyLaunchCallback?.call(_decodeAlarmPayload(raw));
      } else if (call.method == 'onAiTtsEvent') {
        final raw = Map<String, dynamic>.from(call.arguments as Map? ?? const {});
        for (final listener in List.of(_aiTtsListeners)) {
          listener(raw);
        }
      } else if (call.method == 'onHardwareSosKeyTriggered') {
        final raw = Map<String, dynamic>.from(call.arguments as Map? ?? const {});
        for (final listener in List.of(_hardwareSosListeners)) {
          listener(raw);
        }
      }
    });
  }

  Future<bool> startSiren({bool maxAlarmVolume = true}) async {
    if (kIsWeb) return false;
    try {
      final res = await _channel.invokeMethod<bool>(
        'startSiren',
        {'maxAlarmVolume': maxAlarmVolume},
      );
      return res == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> stopSiren() async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod('stopSiren');
    } catch (_) {}
  }

  Future<bool> startTorchStrobe() async {
    if (kIsWeb) return false;
    try {
      final res = await _channel.invokeMethod<bool>('startStrobe');
      return res == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> stopTorchStrobe() async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod('stopStrobe');
    } catch (_) {}
  }

  Future<bool> startBystanderBroadcast({String? messageVi, String? messageEn}) async {
    if (kIsWeb) return false;
    try {
      final res = await _channel.invokeMethod<bool>('startBystanderBroadcast', {
        if (messageVi != null) 'messageVi': messageVi,
        if (messageEn != null) 'messageEn': messageEn,
      });
      return res == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> stopBystanderBroadcast() async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod('stopBystanderBroadcast');
    } catch (_) {}
  }

  Future<bool> startRingtone() async {
    if (kIsWeb) return false;
    try {
      final res = await _channel.invokeMethod<bool>('startRingtone');
      return res == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> stopRingtone() async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod('stopRingtone');
    } catch (_) {}
  }

  /// Đặt nhạc chuông cuộc gọi SafeCall (hỗ trợ `builtin://ringtone_*` hoặc file/URI tùy chọn; truyền null/rỗng để về mặc định máy).
  Future<bool> setCallRingtone(String? uri) async {
    if (kIsWeb) return false;
    try {
      final res = await _channel.invokeMethod<bool>('setCallRingtone', {
        'uri': uri ?? '',
      });
      return res == true;
    } catch (_) {
      return false;
    }
  }

  Future<String?> getCallRingtone() async {
    if (kIsWeb) return null;
    try {
      final res = await _channel.invokeMethod<String>('getCallRingtone');
      return (res != null && res.trim().isNotEmpty) ? res.trim() : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> setEmergencyLockScreenMode(bool enabled) async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod('setEmergencyLockScreenMode', {'enabled': enabled});
    } catch (_) {}
  }

  Future<void> showEmergencyFullScreenNotification({
    required String title,
    required String body,
    String action = 'GUARDIAN_SOS_ALERT',
    Map<String, dynamic> payload = const {},
  }) async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod('showEmergencyFullScreenNotification', {
        'title': title,
        'body': body,
        'action': action,
        'payloadJson': jsonEncode(payload),
      });
    } catch (_) {}
  }

  Future<bool> hasCallPermission() async {
    if (kIsWeb) return false;
    try {
      return await _channel.invokeMethod<bool>('hasCallPermission') == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> requestCallPermission() async {
    if (kIsWeb) return false;
    try {
      return await _channel.invokeMethod<bool>('requestCallPermission') == true;
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, dynamic>> placeEmergencyCall(
    String phoneNumber, {
    bool directIfAllowed = false,
  }) async {
    if (kIsWeb) return {'started': false, 'mode': 'WEB'};
    try {
      final res = await _channel.invokeMethod<Map>('placeDirectCall', {
        'phoneNumber': phoneNumber,
        'directIfAllowed': directIfAllowed,
      });
      return Map<String, dynamic>.from(res ?? const {'started': false});
    } catch (_) {
      return {'started': false, 'mode': 'UNAVAILABLE'};
    }
  }

  /// Nhóm 29: Đánh thức toàn màn hình + phát chuông điều phối USAGE_ALARM cho Hiệp sĩ.
  Future<void> showHeroDispatchFullScreenAlarm({
    required String title,
    required String body,
    Map<String, dynamic> payload = const {},
  }) async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod('showHeroDispatchFullScreenAlarm', {
        'title': title,
        'body': body,
        'payloadJson': jsonEncode(payload),
      });
    } catch (_) {}
  }

  Future<void> stopHeroDispatchChime() async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod('stopHeroDispatchChime');
    } catch (_) {}
  }

  /// Nhóm 27: Đăng ký listener khi Android mở app từ Full-Screen Check-in Alarm.
  void setCheckinAlarmListener(void Function(Map<String, dynamic> payload) onTriggered) {
    if (kIsWeb) return;
    _checkinAlarmCallback = onTriggered;
    _ensureMethodCallHandler();
  }

  /// Nhóm 29: Đăng ký listener khi Android mở app từ Hero Dispatch hoặc Guardian SOS Full-Screen Notification.
  void setEmergencyLaunchListener(void Function(Map<String, dynamic> payload) onTriggered) {
    if (kIsWeb) return;
    _emergencyLaunchCallback = onTriggered;
    _ensureMethodCallHandler();
  }

  Future<Map<String, dynamic>?> consumePendingCheckinAlarm() async {
    if (kIsWeb) return null;
    try {
      final res = await _channel.invokeMethod<Map>('consumePendingCheckinAlarm');
      if (res == null) return null;
      return _decodeAlarmPayload(Map<String, dynamic>.from(res));
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>?> consumePendingEmergencyAction() async {
    if (kIsWeb) return null;
    try {
      final res = await _channel.invokeMethod<Map>('consumePendingEmergencyAction');
      if (res == null) return null;
      return _decodeAlarmPayload(Map<String, dynamic>.from(res));
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic> _decodeAlarmPayload(Map<String, dynamic> raw) {
    final result = Map<String, dynamic>.from(raw);
    final jsonStr = raw['payloadJson']?.toString();
    if (jsonStr != null && jsonStr.isNotEmpty) {
      try {
        final decoded = jsonDecode(jsonStr);
        if (decoded is Map) {
          result.addAll(Map<String, dynamic>.from(decoded));
        }
      } catch (_) {}
    }
    return result;
  }

  Future<Map<String, dynamic>> scheduleCheckinAlarms({
    required bool enabled,
    required DateTime? nextDeadline,
    required String soundStyle,
    String? soundUri,
    required bool voicePrompt,
    required bool bypassSilent,
    required String quietStart,
    required String quietEnd,
    DateTime? pausedUntil,
    int reminderBeforeMinutes = 15,
    String slotLabel = '',
    String userId = '',
    String apiBaseUrl = '',
    String authToken = '',
    String apiKey = 'android-app-key-abc',
  }) async {
    if (kIsWeb) return {'scheduled': false, 'reason': 'WEB'};
    try {
      final res = await _channel.invokeMethod<Map>('scheduleCheckinAlarms', {
        'enabled': enabled,
        'nextDeadlineMs': nextDeadline?.millisecondsSinceEpoch ?? 0,
        'reminderBeforeMinutes': reminderBeforeMinutes,
        'soundStyle': soundStyle,
        'soundUri': soundUri ?? '',
        'voicePrompt': voicePrompt,
        'bypassSilent': bypassSilent,
        'quietStart': quietStart,
        'quietEnd': quietEnd,
        'pausedUntilMs': pausedUntil?.millisecondsSinceEpoch ?? 0,
        'slotLabel': slotLabel,
        'userId': userId,
        'apiBaseUrl': apiBaseUrl,
        'authToken': authToken,
        'apiKey': apiKey,
      });
      return Map<String, dynamic>.from(res ?? const {'scheduled': false});
    } catch (_) {
      return {'scheduled': false, 'reason': 'ERROR'};
    }
  }

  Future<void> cancelCheckinAlarms({bool disableInPrefs = false}) async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod('cancelCheckinAlarms', {
        'disableInPrefs': disableInPrefs,
      });
    } catch (_) {}
  }

  Future<bool> previewCheckinSound({
    required String soundStyle,
    String? soundUri,
    required bool voicePrompt,
    int level = 2,
  }) async {
    if (kIsWeb) return false;
    try {
      final res = await _channel.invokeMethod<bool>('previewCheckinSound', {
        'soundStyle': soundStyle,
        'soundUri': soundUri ?? '',
        'voicePrompt': voicePrompt,
        'level': level,
      });
      return res == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> playCheckinSound({
    required String soundStyle,
    String? soundUri,
    required bool voicePrompt,
    bool bypassSilent = true,
    int level = 2,
  }) async {
    if (kIsWeb) return false;
    try {
      final res = await _channel.invokeMethod<bool>('playCheckinSound', {
        'soundStyle': soundStyle,
        'soundUri': soundUri ?? '',
        'voicePrompt': voicePrompt,
        'bypassSilent': bypassSilent,
        'level': level,
      });
      return res == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> stopCheckinSound() async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod('stopCheckinSound');
    } catch (_) {}
  }

  Future<Map<String, dynamic>> pickSystemRingtone({String? currentUri}) async {
    if (kIsWeb) return {'selected': false, 'code': 'WEB'};
    try {
      final res = await _channel.invokeMethod<Map>('pickSystemRingtone', {
        if (currentUri != null) 'currentUri': currentUri,
      });
      return Map<String, dynamic>.from(res ?? const {'selected': false});
    } catch (_) {
      return {'selected': false, 'code': 'ERROR'};
    }
  }

  Future<Map<String, dynamic>> pickCustomMusicFile() async {
    if (kIsWeb) return {'selected': false, 'code': 'WEB'};
    try {
      final res = await _channel.invokeMethod<Map>('pickCustomMusicFile');
      return Map<String, dynamic>.from(res ?? const {'selected': false});
    } catch (_) {
      return {'selected': false, 'code': 'ERROR'};
    }
  }

  Future<Map<String, dynamic>> scheduleTestCheckinAlarm({
    int delaySeconds = 10,
    int level = 3,
    String? soundStyle,
    String? soundUri,
    bool? voicePrompt,
    bool? bypassSilent,
  }) async {
    if (kIsWeb) return {'scheduled': false, 'reason': 'WEB'};
    try {
      final res = await _channel.invokeMethod<Map>('scheduleTestCheckinAlarm', {
        'delaySeconds': delaySeconds,
        'level': level,
        if (soundStyle != null) 'soundStyle': soundStyle,
        if (soundUri != null) 'soundUri': soundUri,
        if (voicePrompt != null) 'voicePrompt': voicePrompt,
        if (bypassSilent != null) 'bypassSilent': bypassSilent,
      });
      return Map<String, dynamic>.from(res ?? const {'scheduled': false});
    } catch (_) {
      return {'scheduled': false, 'reason': 'ERROR'};
    }
  }

  /// Nhóm 44: Đọc phản hồi SoloCare AI bằng Android TextToSpeech theo ngữ cảnh chuyên môn.
  Future<bool> speakAiText(
    String text, {
    String language = 'vi-VN',
    double speechRate = 0.94,
    double pitch = 0.98,
    int pauseMs = 320,
    String? voiceName,
    String usageType = 'clinical',
    List<String>? chunks,
  }) async {
    if (kIsWeb || (text.trim().isEmpty && (chunks == null || chunks.isEmpty))) return false;
    _ensureMethodCallHandler();
    try {
      final res = await _channel.invokeMethod<bool>('speakAiText', {
        'text': text,
        'language': language,
        'speechRate': speechRate,
        'pitch': pitch,
        'pauseMs': pauseMs,
        if (voiceName != null && voiceName.isNotEmpty) 'voiceName': voiceName,
        'usageType': usageType,
        if (chunks != null && chunks.isNotEmpty) 'chunks': chunks,
      });
      return res == true;
    } catch (_) {
      return false;
    }
  }

  /// Lấy danh sách giọng đọc tiếng Việt có sẵn trên hệ thống Android TTS.
  Future<List<Map<String, dynamic>>> getAvailableAiVoices({String language = 'vi-VN'}) async {
    if (kIsWeb) return const [];
    try {
      final res = await _channel.invokeMethod<List<dynamic>>('getAvailableAiVoices', {
        'language': language,
      });
      return (res ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  /// Nhóm 30: Dừng giọng đọc SoloCare AI (không ảnh hưởng còi hú/loa SOS).
  Future<void> stopAiSpeech() async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod('stopAiSpeech');
    } catch (_) {}
  }

  /// Nhóm 30: Mở nhận diện giọng nói tiếng Việt Native (RecognizerIntent) cho ô nhập SoloCare AI.
  Future<Map<String, dynamic>> startVoiceDictation({
    String prompt = 'Nói câu hỏi cho SoloCare AI...',
    String language = 'vi-VN',
  }) async {
    if (kIsWeb) return {'ok': false, 'code': 'WEB'};
    try {
      final res = await _channel.invokeMethod<Map>('startVoiceDictation', {
        'prompt': prompt,
        'language': language,
      });
      return Map<String, dynamic>.from(res ?? const {'ok': false, 'code': 'EMPTY'});
    } catch (_) {
      return {'ok': false, 'code': 'UNAVAILABLE'};
    }
  }

  /// Nhóm 49: Kiểm tra thiết bị có bật khóa màn hình / vân tay / khuôn mặt để làm lớp khôi phục ngoại tuyến hay không.
  Future<bool> canAuthenticateDeviceOwner() async {
    if (kIsWeb) return false;
    try {
      return await _channel.invokeMethod<bool>('canAuthenticateDeviceOwner') == true;
    } catch (_) {
      return false;
    }
  }

  /// Nhóm 49: Xác thực chủ máy bằng Vân tay / Khuôn mặt / Khóa màn hình hệ thống (chạy 100% ngoại tuyến).
  Future<Map<String, dynamic>> authenticateDeviceOwner({
    String title = 'Xác minh chủ máy SafeSolo',
    String subtitle = 'Dùng vân tay, khuôn mặt hoặc mật khẩu màn hình để mở khóa & đặt lại PIN',
  }) async {
    if (kIsWeb) return {'authenticated': false, 'code': 'WEB'};
    try {
      final res = await _channel.invokeMethod<Map>('authenticateDeviceOwner', {
        'title': title,
        'subtitle': subtitle,
      });
      return Map<String, dynamic>.from(res ?? const {'authenticated': false, 'code': 'EMPTY'});
    } catch (_) {
      return {'authenticated': false, 'code': 'UNAVAILABLE'};
    }
  }

  /// Nhóm 66: Kiểm tra và mở cài đặt quyền bỏ qua Không Làm Phiền (DND) + công tắc phím cứng SOS.
  Future<bool> canBypassDnd() async {
    if (kIsWeb) return false;
    try {
      return await _channel.invokeMethod<bool>('canBypassDnd') == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openDndSettings() async {
    if (kIsWeb) return false;
    try {
      return await _channel.invokeMethod<bool>('openDndSettings') == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> getHardwareKeySosEnabled() async {
    if (kIsWeb) return true;
    try {
      return await _channel.invokeMethod<bool>('getHardwareKeySosEnabled') ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<bool> setHardwareKeySosEnabled(bool enabled) async {
    if (kIsWeb) return false;
    try {
      return await _channel.invokeMethod<bool>('setHardwareKeySosEnabled', {'enabled': enabled}) == true;
    } catch (_) {
      return false;
    }
  }
}
