import 'dart:async';
import 'dart:io' show Platform;
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

enum WalkieTalkieRole { idle, transmitting, receiving }

class WalkieTalkieState {
  const WalkieTalkieState({
    required this.role,
    required this.channelId,
    required this.channelName,
    this.activeSpeaker,
    this.talkSeconds = 0,
    this.audioWave = const [0.2, 0.4, 0.3, 0.5, 0.2],
    this.lastRecordedPath,
    this.isHardwareRecording = false,
  });

  final WalkieTalkieRole role;
  final String channelId;
  final String channelName;
  final String? activeSpeaker;
  final int talkSeconds;
  final List<double> audioWave;
  final String? lastRecordedPath;
  final bool isHardwareRecording;

  bool get isTransmitting => role == WalkieTalkieRole.transmitting;
  bool get isReceiving => role == WalkieTalkieRole.receiving;
  bool get isIdle => role == WalkieTalkieRole.idle;

  WalkieTalkieState copyWith({
    WalkieTalkieRole? role,
    String? channelId,
    String? channelName,
    String? activeSpeaker,
    int? talkSeconds,
    List<double>? audioWave,
    String? lastRecordedPath,
    bool? isHardwareRecording,
  }) {
    return WalkieTalkieState(
      role: role ?? this.role,
      channelId: channelId ?? this.channelId,
      channelName: channelName ?? this.channelName,
      activeSpeaker: activeSpeaker,
      talkSeconds: talkSeconds ?? this.talkSeconds,
      audioWave: audioWave ?? this.audioWave,
      lastRecordedPath: lastRecordedPath ?? this.lastRecordedPath,
      isHardwareRecording: isHardwareRecording ?? this.isHardwareRecording,
    );
  }
}

/// Dịch vụ Bộ đàm & Ghi âm Thoại Khẩn Cấp Thật (Push-To-Talk với AudioRecorder .m4a + AudioPlayer)
class WalkieTalkieService {
  WalkieTalkieService._();
  static final WalkieTalkieService instance = WalkieTalkieService._();

  final ValueNotifier<WalkieTalkieState> stateNotifier = ValueNotifier(
    const WalkieTalkieState(
      role: WalkieTalkieRole.idle,
      channelId: 'channel_emergency_main',
      channelName: 'Kênh Cứu hộ Tác chiến',
    ),
  );

  WalkieTalkieState get state => stateNotifier.value;

  Timer? _talkTimer;
  int _seconds = 0;
  AudioRecorder? _recorder;
  AudioPlayer? _player;

  bool get _canUseNativeAudio {
    if (kIsWeb) return false;
    try {
      return Platform.isAndroid || Platform.isIOS;
    } catch (_) {
      return false;
    }
  }

  void joinChannel({required String channelId, required String channelName}) {
    stateNotifier.value = state.copyWith(
      channelId: channelId,
      channelName: channelName,
      role: WalkieTalkieRole.idle,
    );
  }

  /// Nhấn giữ để thu âm micro thật (.m4a) và đo biên độ âm thanh thật
  void startTalking({String? speakerName}) {
    if (state.isTransmitting) return;

    try {
      HapticFeedback.mediumImpact();
    } catch (_) {}

    _seconds = 0;
    _talkTimer?.cancel();

    stateNotifier.value = state.copyWith(
      role: WalkieTalkieRole.transmitting,
      activeSpeaker: speakerName ?? 'Bạn',
      talkSeconds: 0,
      isHardwareRecording: false,
    );

    if (_canUseNativeAudio) {
      _beginRealMicRecording();
    }

    _talkTimer = Timer.periodic(const Duration(seconds: 1), (_) async {
      _seconds++;
      List<double> wave = const [0.3, 0.5, 0.7, 0.45, 0.35];
      if (_canUseNativeAudio && _recorder != null) {
        try {
          final amp = await _recorder!.getAmplitude();
          // amp.current thường từ -60 dB (yên lặng) đến 0 dB (rất to)
          final norm = ((amp.current + 60.0) / 60.0).clamp(0.12, 1.0);
          wave = [
            (norm * 0.7).clamp(0.1, 1.0),
            (norm * 0.95).clamp(0.15, 1.0),
            norm,
            (norm * 0.85).clamp(0.15, 1.0),
            (norm * 0.65).clamp(0.1, 1.0),
          ];
        } catch (_) {}
      }
      if (state.isTransmitting) {
        stateNotifier.value = state.copyWith(
          talkSeconds: _seconds,
          audioWave: wave,
        );
      }
    });
  }

  Future<void> _beginRealMicRecording() async {
    try {
      _recorder ??= AudioRecorder();
      if (await _recorder!.hasPermission()) {
        final dir = await getTemporaryDirectory();
        final filePath = '${dir.path}/safesolo_ptt_${DateTime.now().millisecondsSinceEpoch}.m4a';
        await _recorder!.start(
          const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 64000, sampleRate: 16000),
          path: filePath,
        );
        if (state.isTransmitting) {
          stateNotifier.value = state.copyWith(isHardwareRecording: true);
        }
      }
    } catch (_) {}
  }

  /// Buông tay để kết thúc thu âm thật và lưu file .m4a sẵn sàng phát lại / gửi đi
  void stopTalking() {
    if (!state.isTransmitting) return;

    _talkTimer?.cancel();
    _talkTimer = null;

    try {
      HapticFeedback.lightImpact();
      SystemSound.play(SystemSoundType.click);
    } catch (_) {}

    if (_canUseNativeAudio && _recorder != null) {
      _stopRealMicRecording();
    }

    stateNotifier.value = state.copyWith(
      role: WalkieTalkieRole.idle,
      activeSpeaker: null,
      talkSeconds: 0,
      isHardwareRecording: false,
    );
  }

  Future<void> _stopRealMicRecording() async {
    try {
      final path = await _recorder?.stop();
      if (path != null && path.isNotEmpty) {
        stateNotifier.value = state.copyWith(lastRecordedPath: path);
      }
    } catch (_) {}
  }

  /// Phát lại đoạn thoại vừa thu âm bằng phần cứng thật
  Future<bool> playLastRecording() async {
    final path = state.lastRecordedPath;
    if (path == null || path.isEmpty) return false;
    try {
      _player ??= AudioPlayer();
      stateNotifier.value = state.copyWith(
        role: WalkieTalkieRole.receiving,
        activeSpeaker: 'Phát lại đoạn thu âm của bạn',
      );
      await _player!.play(DeviceFileSource(path));
      _player!.onPlayerComplete.first.then((_) {
        if (state.isReceiving) {
          stateNotifier.value = state.copyWith(role: WalkieTalkieRole.idle, activeSpeaker: null);
        }
      });
      return true;
    } catch (_) {
      stateNotifier.value = state.copyWith(role: WalkieTalkieRole.idle, activeSpeaker: null);
      return false;
    }
  }
}
