import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:safesolo/services/blackbox_service.dart';
import 'package:safesolo/services/offline_sync_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Nhóm 7.1 — Real Blackbox Pre-Buffer & Hardware Capture Hooks', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      BlackboxService.instance.resetForTesting();
      await OfflineSyncEngine.instance.resetForTesting();
    });

    test('recordSensorSnapshot enforces 30-sample circular pre-buffer and attaches to metadata', () async {
      final bb = BlackboxService.instance;
      for (int i = 1; i <= 35; i++) {
        bb.recordSensorSnapshot(
          svmG: 1.0 + i * 0.05,
          heartRate: 70 + i,
          spO2: 98,
          lat: 10.77,
          lng: 106.70,
          source: 'WATCH5',
        );
      }

      expect(bb.sensorPreBuffer.length, BlackboxService.maxPreBufferSamples);
      expect(bb.sensorPreBuffer.first['heartRate'], 76); // Oldest 5 samples evicted (71..75)
      expect(bb.sensorPreBuffer.last['heartRate'], 105);

      Map<String, dynamic>? capturedPayload;
      bb.cameraCaptureOverrideForTest = () async => base64Encode([0xFF, 0xD8, 0xFF, 0xE0]);
      bb.audioCaptureOverrideForTest = () async => base64Encode([0x41, 0x41, 0x43, 0x01]);
      bb.uploadOverrideForTest = (payload) async {
        capturedPayload = payload;
        return {'success': true, 'data': {'_id': 'ev_real_1'}};
      };

      final res = await bb.captureAndUploadEvidence(
        userId: 'user_blackbox_1',
        incidentId: 'inc_1',
        triggerSource: 'DURESS_PIN',
        batteryLevel: 65,
      );

      expect(res['success'], isTrue);
      expect(res['realPhotoCaptured'], isTrue);
      expect(res['realAudioCaptured'], isTrue);
      expect(res['preBufferCount'], 30);
      expect(capturedPayload, isNotNull);
      expect(utf8.decode(base64Decode(capturedPayload!['photoBase64'] as String), allowMalformed: true), isNot(contains('SAFESOLO_BLACKBOX_FRAME')));
      expect((capturedPayload!['metadata'] as Map)['preBufferCount'], 30);
    });

    test('BlackboxService queues evidence into OfflineSyncEngine when networkError is returned', () async {
      final bb = BlackboxService.instance;
      bb.recordSensorSnapshot(svmG: 3.4, heartRate: 132, spO2: 89);
      bb.cameraCaptureOverrideForTest = () async => base64Encode([1, 2, 3, 4]);
      bb.audioCaptureOverrideForTest = () async => null;
      bb.uploadOverrideForTest = (_) async => {'success': false, 'networkError': true, 'error': 'SocketException'};

      final res = await bb.captureAndUploadEvidence(
        userId: 'user_offline_bb',
        triggerSource: 'FALL_DETECTED',
      );

      expect(res['success'], isTrue);
      expect(res['queuedOffline'], isTrue);
      expect(OfflineSyncEngine.instance.pendingCount.value, 1);
      expect(OfflineSyncEngine.instance.isOfflineMode.value, isTrue);
    });
  });

  group('Nhóm 7.2 — OfflineSyncEngine Persistent FIFO Queue & Auto-Flush', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await OfflineSyncEngine.instance.resetForTesting();
    });

    test('enqueueRequest normalizes /api prefix, persists FIFO order, and flushQueue drains on recovery', () async {
      final engine = OfflineSyncEngine.instance;
      await engine.enqueueRequest(
        endpoint: '/api/emergencies/evidence/upload',
        method: 'POST',
        body: {'userId': 'u1', 'triggerSource': 'DURESS_PIN'},
      );
      await engine.enqueueRequest(
        endpoint: '/journeys/start',
        method: 'POST',
        body: {'userId': 'u1', 'durationMinutes': 20},
      );

      expect(engine.pendingCount.value, 2);

      final flushedEndpoints = <String>[];
      engine.requestSenderOverrideForTest = (req) async {
        flushedEndpoints.add(req.endpoint);
      };

      final count = await engine.flushQueue();
      expect(count, 2);
      expect(flushedEndpoints, ['/emergencies/evidence/upload', '/journeys/start']);
      expect(engine.pendingCount.value, 0);
    });

    test('flushQueue drops 404 permanent errors while halting on transient errors', () async {
      final engine = OfflineSyncEngine.instance;
      await engine.enqueueRequest(endpoint: '/bad-route', body: {'seq': 1});
      await engine.enqueueRequest(endpoint: '/emergencies/evidence/upload', body: {'seq': 2});

      var callIdx = 0;
      engine.requestSenderOverrideForTest = (_) async {
        callIdx++;
        if (callIdx == 1) {
          throw Exception('HTTP 404 Route not found');
        }
        throw Exception('SocketException: Network is unreachable');
      };

      await engine.flushQueue();
      expect(engine.pendingCount.value, 1); // 404 dropped, network-error item preserved
      expect(engine.isOfflineMode.value, isTrue);
    });
  });
}
