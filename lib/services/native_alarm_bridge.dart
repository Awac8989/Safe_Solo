import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Nhóm 22C: Cầu nối Native Android cho Còi hú thật (STREAM_ALARM), Đèn Flash LED SOS Morse,
/// Loa TTS song ngữ, Chuông cuộc gọi, Chế độ đánh thức màn hình khóa và Gọi khẩn cấp.
class NativeAlarmBridge {
  NativeAlarmBridge._();
  static final NativeAlarmBridge instance = NativeAlarmBridge._();

  static const MethodChannel _channel = MethodChannel('com.example.safesolo/alarm_native');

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
}
