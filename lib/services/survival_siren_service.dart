import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'native_alarm_bridge.dart';

/// Dịch vụ Còi Hú, Đèn Flash LED SOS & Loa Phát Thanh Song Ngữ 100% Thật (Nhóm 22C/22D)
class SurvivalSirenService {
  SurvivalSirenService._();
  static final SurvivalSirenService instance = SurvivalSirenService._();

  Timer? _strobeTimer;
  Timer? _vibrateTimer;

  bool _isSirenActive = false;
  bool _isStrobeActive = false;
  bool _isBystanderVoiceActive = false;

  final ValueNotifier<bool> sirenActiveNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> strobeLightNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> bystanderVoiceNotifier = ValueNotifier<bool>(false);

  bool get isSirenActive => _isSirenActive;
  bool get isStrobeActive => _isStrobeActive;
  bool get isBystanderVoiceActive => _isBystanderVoiceActive;

  /// Bật/Tắt chế độ Loa Phát Thanh Trợ Giúp Người Qua Đường thật (Android TTS song ngữ + Còi + Flash)
  Future<void> toggleBystanderBroadcast({String? messageVi, String? messageEn}) async {
    if (_isBystanderVoiceActive) {
      await stopBystanderBroadcast();
    } else {
      await startBystanderBroadcast(messageVi: messageVi, messageEn: messageEn);
    }
  }

  Future<void> startBystanderBroadcast({String? messageVi, String? messageEn}) async {
    _isBystanderVoiceActive = true;
    bystanderVoiceNotifier.value = true;
    await NativeAlarmBridge.instance.startBystanderBroadcast(
      messageVi: messageVi,
      messageEn: messageEn,
    );
    startStrobe();
  }

  Future<void> stopBystanderBroadcast() async {
    _isBystanderVoiceActive = false;
    bystanderVoiceNotifier.value = false;
    await NativeAlarmBridge.instance.stopBystanderBroadcast();
  }

  /// Bật/Tắt Còi Hú Cứu Nạn Âm Lượng Cực Đại (Native AudioTrack STREAM_ALARM 880-1380Hz)
  Future<void> toggleSiren() async {
    if (_isSirenActive) {
      await stopSiren();
    } else {
      await startSiren();
    }
  }

  Future<void> startSiren() async {
    _isSirenActive = true;
    sirenActiveNotifier.value = true;

    final nativeOk = await NativeAlarmBridge.instance.startSiren(maxAlarmVolume: true);
    if (!nativeOk) {
      _startHapticSirenFallback();
    }
  }

  Future<void> stopSiren() async {
    _isSirenActive = false;
    sirenActiveNotifier.value = false;
    _vibrateTimer?.cancel();
    _vibrateTimer = null;
    await NativeAlarmBridge.instance.stopSiren();
  }

  void _startHapticSirenFallback() {
    _vibrateTimer?.cancel();
    _vibrateTimer = Timer.periodic(const Duration(milliseconds: 600), (_) {
      if (!_isSirenActive) {
        _vibrateTimer?.cancel();
        return;
      }
      try {
        HapticFeedback.heavyImpact();
      } catch (_) {}
    });
  }

  /// Bật/Tắt Chớp Đèn Flash LED sau Mã Morse SOS (... --- ...) + nháy màn hình
  void toggleStrobe() {
    if (_isStrobeActive) {
      stopStrobe();
    } else {
      startStrobe();
    }
  }

  void startStrobe() {
    _isStrobeActive = true;
    _strobeTimer?.cancel();
    unawaited(NativeAlarmBridge.instance.startTorchStrobe());

    // Đồng bộ nháy UI song song với đèn Flash LED phần cứng
    _strobeTimer = Timer.periodic(const Duration(milliseconds: 220), (_) {
      strobeLightNotifier.value = !strobeLightNotifier.value;
    });
  }

  void stopStrobe() {
    _isStrobeActive = false;
    _strobeTimer?.cancel();
    _strobeTimer = null;
    strobeLightNotifier.value = false;
    unawaited(NativeAlarmBridge.instance.stopTorchStrobe());
  }

  Future<void> stopAll() async {
    await stopSiren();
    stopStrobe();
    await stopBystanderBroadcast();
  }
}
