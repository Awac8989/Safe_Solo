import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import 'api_service.dart';
import 'offline_sync_engine.dart';

String _encodeBlackboxBase64Isolate(Uint8List bytes) => base64Encode(bytes);

/// Dịch vụ Hộp đen Bằng chứng Thực địa (Real Emergency Blackbox Service)
/// Thu âm thanh môi trường thật (AudioRecorder), chụp khung hình Camera2 im lặng (Native Android),
/// kèm bộ đệm cảm biến 30 giây trước sự cố (Pre-Event Sensor Ring Buffer) và tự đẩy OfflineSyncEngine khi rớt mạng.
class BlackboxService {
  BlackboxService._();
  static final BlackboxService instance = BlackboxService._();

  static const MethodChannel _nativeChannel = MethodChannel('com.example.safesolo/watch_native');
  static const int maxPreBufferSamples = 30;

  final ApiService _api = ApiService.instance;
  final List<Map<String, dynamic>> _sensorRingBuffer = [];
  bool _isRecording = false;
  Timer? _continuousLoopTimer;
  bool _isContinuousLoopActive = false;
  bool _cycleInFlight = false;
  int _continuousCycleCount = 0;
  int _continuousMaxCycles = 10;
  final ValueNotifier<Map<String, dynamic>?> lastEvidenceStatusNotifier = ValueNotifier(null);

  bool get isRecording => _isRecording;
  bool get isContinuousLoopActive => _isContinuousLoopActive;
  int get continuousCycleCount => _continuousCycleCount;
  List<Map<String, dynamic>> get sensorPreBuffer => List.unmodifiable(_sensorRingBuffer);

  @visibleForTesting
  Future<String?> Function()? cameraCaptureOverrideForTest;
  @visibleForTesting
  Future<String?> Function()? audioCaptureOverrideForTest;
  @visibleForTesting
  Future<Map<String, dynamic>> Function(Map<String, dynamic> payload)? uploadOverrideForTest;

  /// Ghi nhận liên tục tín hiệu sinh tồn / IMU vào bộ đệm vòng 30 mẫu trước sự cố.
  void recordSensorSnapshot({
    double? svmG,
    int? heartRate,
    int? spO2,
    double? lat,
    double? lng,
    String source = 'SENSOR',
  }) {
    _sensorRingBuffer.add({
      'ts': DateTime.now().toIso8601String(),
      'source': source,
      if (svmG != null) 'svmG': double.parse(svmG.toStringAsFixed(2)),
      if (heartRate != null && heartRate > 0) 'heartRate': heartRate,
      if (spO2 != null && spO2 > 0) 'spO2': spO2,
      if (lat != null) 'lat': lat,
      if (lng != null) 'lng': lng,
    });
    while (_sensorRingBuffer.length > maxPreBufferSamples) {
      _sensorRingBuffer.removeAt(0);
    }
  }

  bool get _hasServicesBinding {
    try {
      ServicesBinding.instance;
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<String?> _captureSilentCameraFrame({bool allowNative = true}) async {
    if (cameraCaptureOverrideForTest != null) {
      return cameraCaptureOverrideForTest!();
    }
    if (!allowNative || kIsWeb || !_hasServicesBinding) return null;
    try {
      if (!Platform.isAndroid) return null;
      final frame = await _nativeChannel
          .invokeMethod<String>('captureBlackboxFrame')
          .timeout(const Duration(seconds: 4));
      if (frame != null && frame.isNotEmpty) return frame;
    } catch (e) {
      debugPrint('[BlackboxService] Silent Camera2 snap skipped: $e');
    }
    return null;
  }

  Future<String?> _captureAmbientAudio({int durationSeconds = 5}) async {
    if (audioCaptureOverrideForTest != null) {
      return audioCaptureOverrideForTest!();
    }
    if (kIsWeb || !_hasServicesBinding) return null;
    AudioRecorder? recorder;
    String? tempPath;
    try {
      recorder = AudioRecorder();
      final hasPerm = await recorder.hasPermission().timeout(const Duration(seconds: 2));
      if (!hasPerm) return null;

      final dir = await getTemporaryDirectory();
      tempPath = '${dir.path}/blackbox_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          bitRate: 32000,
          sampleRate: 16000,
        ),
        path: tempPath,
      );
      await Future.delayed(Duration(seconds: durationSeconds.clamp(1, 15)));
      final stoppedPath = await recorder.stop();
      final pathToRead = stoppedPath ?? tempPath;
      if (pathToRead != null && File(pathToRead).existsSync()) {
        final bytes = await File(pathToRead).readAsBytes();
        if (bytes.isNotEmpty && bytes.length < 2 * 1024 * 1024) {
          return bytes.length > 32 * 1024
              ? await compute(_encodeBlackboxBase64Isolate, bytes)
              : base64Encode(bytes);
        }
      }
    } catch (e) {
      debugPrint('[BlackboxService] Ambient AudioRecorder skipped: $e');
    } finally {
      try {
        await recorder?.dispose();
      } catch (_) {}
      if (tempPath != null) {
        try {
          final f = File(tempPath);
          if (f.existsSync()) await f.delete();
        } catch (_) {}
      }
    }
    return null;
  }

  /// Kích hoạt thu thập bằng chứng khẩn cấp thật (Camera2 + Micro + Pre-Buffer 30 mẫu) và đẩy lên backend
  Future<Map<String, dynamic>> captureAndUploadEvidence({
    required String userId,
    String? incidentId,
    required String triggerSource,
    Position? position,
    int? batteryLevel,
    int audioDurationSeconds = 5,
    bool captureCamera = true,
  }) async {
    _isRecording = true;
    try {
      debugPrint('[BlackboxService] Triggering REAL blackbox evidence for trigger: $triggerSource');
      final preBufferSnapshot = List<Map<String, dynamic>>.from(_sensorRingBuffer);

      final results = await Future.wait<String?>([
        _captureSilentCameraFrame(allowNative: captureCamera),
        _captureAmbientAudio(durationSeconds: audioDurationSeconds),
      ]);
      final photoBase64 = results[0];
      final audioBase64 = results[1];

      final metadata = <String, dynamic>{
        'capturedAt': DateTime.now().toIso8601String(),
        'realPhotoCaptured': photoBase64 != null,
        'realAudioCaptured': audioBase64 != null,
        'preBufferCount': preBufferSnapshot.length,
        'sensorPreBuffer': preBufferSnapshot,
        if (batteryLevel != null) 'batteryLevel': batteryLevel,
      };

      final payload = <String, dynamic>{
        'userId': userId,
        'incidentId': incidentId,
        'photoBase64': photoBase64,
        'audioBase64': audioBase64,
        'triggerSource': triggerSource,
        'lat': position?.latitude,
        'lng': position?.longitude,
        'metadata': metadata,
      };

      final Map<String, dynamic> uploadResult;
      if (uploadOverrideForTest != null) {
        uploadResult = await uploadOverrideForTest!(payload);
      } else {
        uploadResult = await _api.uploadEmergencyEvidence(
          userId: userId,
          incidentId: incidentId,
          photoBase64: photoBase64,
          audioBase64: audioBase64,
          triggerSource: triggerSource,
          lat: position?.latitude,
          lng: position?.longitude,
          metadata: metadata,
        );
      }

      if (uploadResult['success'] != true && uploadResult['networkError'] == true) {
        await OfflineSyncEngine.instance.enqueueRequest(
          endpoint: '/emergencies/evidence/upload',
          method: 'POST',
          body: payload,
        );
        final queuedStatus = {
          'success': true,
          'sealed': true,
          'queuedOffline': true,
          'incidentId': incidentId,
          'realPhotoCaptured': photoBase64 != null,
          'realAudioCaptured': audioBase64 != null,
          'preBufferCount': preBufferSnapshot.length,
          'capturedAt': DateTime.now().toIso8601String(),
        };
        lastEvidenceStatusNotifier.value = queuedStatus;
        return queuedStatus;
      }

      debugPrint('[BlackboxService] Evidence result: $uploadResult');
      final evData = uploadResult['evidence'] is Map
          ? Map<String, dynamic>.from(uploadResult['evidence'] as Map)
          : const <String, dynamic>{};
      final sealedStatus = {
        ...uploadResult,
        'sealed': uploadResult['success'] == true || evData['evidenceHash'] != null,
        'incidentId': incidentId,
        'evidenceHash': evData['evidenceHash'] ?? uploadResult['evidenceHash'],
        'serverHmac': evData['serverHmac'] ?? uploadResult['serverHmac'],
        'realPhotoCaptured': photoBase64 != null,
        'realAudioCaptured': audioBase64 != null,
        'preBufferCount': preBufferSnapshot.length,
        'capturedAt': DateTime.now().toIso8601String(),
      };
      lastEvidenceStatusNotifier.value = sealedStatus;
      return sealedStatus;
    } catch (e) {
      debugPrint('[BlackboxService] Evidence capture/upload error: $e');
      return {'success': false, 'error': e.toString()};
    } finally {
      _isRecording = false;
    }
  }

  /// Nhóm 66: Bắt đầu vòng lặp ghi bằng chứng Hộp đen liên tục trong suốt ca SOS
  /// (mặc định mỗi 45 giây, tối đa 10 chu kỳ, tự queue offline khi mất mạng, dừng sạch khi kết thúc SOS).
  Future<void> startContinuousCaptureLoop({
    required String userId,
    String? incidentId,
    String triggerSource = 'SOS',
    Duration interval = const Duration(seconds: 45),
    int maxCycles = 10,
    Position? Function()? positionProvider,
    Position? initialPosition,
    int audioDurationSeconds = 5,
    bool allowNativeCamera = true,
  }) async {
    stopContinuousCaptureLoop();
    _isContinuousLoopActive = true;
    _continuousCycleCount = 0;
    _continuousMaxCycles = maxCycles.clamp(1, 30);

    Future<void> runOneCycle() async {
      if (!_isContinuousLoopActive || _cycleInFlight) return;
      if (_continuousCycleCount >= _continuousMaxCycles) {
        stopContinuousCaptureLoop();
        return;
      }
      _cycleInFlight = true;
      _continuousCycleCount += 1;
      final currentCycle = _continuousCycleCount;
      lastEvidenceStatusNotifier.value = {
        ...(lastEvidenceStatusNotifier.value ?? const <String, dynamic>{}),
        'loopActive': true,
        'cycleCount': currentCycle,
        'maxCycles': _continuousMaxCycles,
        'incidentId': incidentId,
        'updatedAt': DateTime.now().toIso8601String(),
      };
      try {
        final pos = positionProvider?.call() ?? initialPosition;
        final res = await captureAndUploadEvidence(
          userId: userId,
          incidentId: incidentId,
          triggerSource: '${triggerSource}_CYCLE_$currentCycle',
          position: pos,
          audioDurationSeconds: audioDurationSeconds,
          captureCamera: allowNativeCamera,
        );
        final prev = lastEvidenceStatusNotifier.value ?? res;
        lastEvidenceStatusNotifier.value = {
          ...prev,
          'loopActive': _isContinuousLoopActive && currentCycle < _continuousMaxCycles,
          'cycleCount': currentCycle,
          'maxCycles': _continuousMaxCycles,
          'updatedAt': DateTime.now().toIso8601String(),
        };
      } finally {
        _cycleInFlight = false;
        if (_continuousCycleCount >= _continuousMaxCycles) {
          stopContinuousCaptureLoop();
        }
      }
    }

    unawaited(runOneCycle());
    _continuousLoopTimer = Timer.periodic(interval, (_) {
      unawaited(runOneCycle());
    });
  }

  /// Dừng vòng lặp ghi Hộp đen liên tục khi sự cố SOS được hủy hoặc bàn giao an toàn.
  void stopContinuousCaptureLoop() {
    _continuousLoopTimer?.cancel();
    _continuousLoopTimer = null;
    _isContinuousLoopActive = false;
    _cycleInFlight = false;
    final prev = lastEvidenceStatusNotifier.value;
    if (prev != null && prev['loopActive'] == true) {
      lastEvidenceStatusNotifier.value = {
        ...prev,
        'loopActive': false,
        'updatedAt': DateTime.now().toIso8601String(),
      };
    }
  }

  @visibleForTesting
  void resetForTesting() {
    stopContinuousCaptureLoop();
    _continuousCycleCount = 0;
    _continuousMaxCycles = 10;
    _sensorRingBuffer.clear();
    cameraCaptureOverrideForTest = null;
    audioCaptureOverrideForTest = null;
    uploadOverrideForTest = null;
    _isRecording = false;
    lastEvidenceStatusNotifier.value = null;
  }
}
