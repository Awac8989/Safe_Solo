import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safesolo/core/constants.dart';
import 'package:safesolo/services/ble_mesh_relay_service.dart';
import 'package:safesolo/services/cpr_metronome_service.dart';
import 'package:safesolo/services/field_webrtc_service.dart';
import 'package:safesolo/services/tflite_ai_engine.dart';
import 'package:safesolo/services/vneid_nfc_service.dart';
import 'package:safesolo/services/watch_sync_manager.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Nhóm 5.1 — Real TinyML TFLite Model & Neural Inference', () {
    test('safesolo_ai.tflite is a valid TFL3 FlatBuffer and neural engine discriminates risks', () async {
      final rawBytes = await rootBundle.load('assets/models/safesolo_ai.tflite');
      final bytes = rawBytes.buffer.asUint8List();
      expect(bytes.length, greaterThan(500));
      // Verify it is no longer the 18-byte dummy file and contains TFL3 FlatBuffer identifier
      expect(utf8.decode(bytes.sublist(0, 8), allowMalformed: true), isNot('TFLITE_D'));
      expect(String.fromCharCodes(bytes.sublist(4, 8)), 'TFL3');

      final engine = TfLiteAiEngine.instance;
      await engine.initialize();
      expect(engine.isAnyNeuralModelLoaded, isTrue);
      expect(engine.modelMetadata['accuracy'], greaterThanOrEqualTo(0.95));

      // Resting baseline
      final pSafe = engine.predictRiskProbability(
        currentHr: 72,
        currentSpo2: 98,
        baselineHr: 72,
        baselineSpo2: 98,
        svmPeakG: 1.0,
        stillnessRatio: 0.1,
      );
      expect(pSafe, lessThan(0.2));

      // Vigorous jogging (high HR, high movement, good SpO2 -> no false alarm!)
      final pExercise = engine.predictRiskProbability(
        currentHr: 142,
        currentSpo2: 97,
        baselineHr: 72,
        baselineSpo2: 98,
        svmPeakG: 1.65,
        stillnessRatio: 0.05,
      );
      expect(pExercise, lessThan(0.5));

      // Severe unconscious fall + hypoxia + immobile stillness
      final pCritical = engine.predictRiskProbability(
        currentHr: 146,
        currentSpo2: 84,
        baselineHr: 72,
        baselineSpo2: 98,
        svmPeakG: 3.6,
        stillnessRatio: 0.92,
      );
      expect(pCritical, greaterThan(0.85));
      expect(engine.lastInferenceLatencyUs, greaterThanOrEqualTo(0));
    });

    test('predictOptimalCheckinInterval scales down on high activity and widens on rest', () {
      final engine = TfLiteAiEngine.instance;
      expect(engine.predictOptimalCheckinInterval([0.85, 0.9], 60), 30);
      expect(engine.predictOptimalCheckinInterval([0.1, 0.12], 60), 120);
      expect(engine.predictOptimalCheckinInterval([], 60), 60);
    });
  });

  group('Nhóm 5.2 & 5.3 — BLE Mesh 16-Byte 0xFE9F Beacon & NFC Sandbox Separation', () {
    test('BleMeshRelayService.decodeCompactBeacon matches Kotlin Little-Endian 16B layout', () {
      final buffer = ByteData(16);
      buffer.setInt32(0, 0x12345678, Endian.little);
      buffer.setInt32(4, (10.76262 * 100000).round(), Endian.little);
      buffer.setInt32(8, (106.66017 * 100000).round(), Endian.little);
      buffer.setUint8(12, 128); // HR 128 BPM
      buffer.setUint8(13, 88); // SpO2 88%
      buffer.setUint8(14, 5); // TTL 5
      buffer.setUint8(15, 2); // Code 2 = BLE_FALL_DETECTED

      final pkt = BleMeshRelayService.decodeCompactBeacon(
        buffer.buffer.asUint8List(),
        sourceNodeName: 'Galaxy A71',
      );
      expect(pkt, isNotNull);
      expect(pkt!.lat, closeTo(10.76262, 0.0001));
      expect(pkt.lng, closeTo(106.66017, 0.0001));
      expect(pkt.heartRate, 128);
      expect(pkt.spO2, 88);
      expect(pkt.ttl, 5);
      expect(pkt.incidentType, 'BLE_FALL_DETECTED');
      expect(BleMeshRelayService.meshServiceUuid, '0000FE9F-0000-1000-8000-00805F9B34FB');
    });

    test('VneidNfcService separates explicit SANDBOX_DEMO from hardware disabled check', () async {
      final nfc = VneidNfcService.instance;
      final hwStrict = await nfc.scanAndAutoFill(allowDemoFallback: false);
      expect(hwStrict.success, isFalse);

      final demo = await nfc.runSandboxDemoScan();
      expect(demo.success, isTrue);
      expect(demo.verificationMode, 'SANDBOX_DEMO');
    });
  });

  group('Nhóm 6.1 & 6.2 — Server Payload Parser & CPR 110 BPM Auto-Sync', () {
    test('AppConstants.parseServerPayload supports deep-link URI, JSON, IPv4, HTTPS', () {
      expect(
        AppConstants.parseServerPayload('safesolo://server?url=http%3A%2F%2F192.168.1.55%3A4000%2Fapi'),
        'http://192.168.1.55:4000/api',
      );
      expect(
        AppConstants.parseServerPayload('{"apiUrl":"https://api.safesolo.vn"}'),
        'https://api.safesolo.vn/api',
      );
      expect(
        AppConstants.parseServerPayload('192.168.1.55'),
        'http://192.168.1.55:4000/api',
      );
      expect(AppConstants.parseServerPayload('   '), isNull);
    });

    test('FieldWebRtcService CPR_PACE_110 starts CprMetronomeService & notifies Watch 5 CPR_SYNC', () async {
      final syncMgr = WatchSyncManager.instance;
      syncMgr.initialize();
      syncMgr.setIsRunningOnWatch(true);

      int? syncedBpm;
      bool? syncedActive;
      syncMgr.onCprSyncReceived = (payload) {
        syncedBpm = int.tryParse('${payload['bpm']}');
        syncedActive = payload['active'] as bool?;
      };

      final rtc = FieldWebRtcService.instance;
      rtc.handleDoctorDirective({
        'doctorName': 'BS. CKI Trần Minh Tuấn',
        'instructionType': 'CPR_PACE_110',
        'message': 'Bắt đầu ép tim CPR 110 nhịp/phút',
      });
      await Future<void>.delayed(Duration.zero);

      expect(CprMetronomeService.instance.isRunning, isTrue);
      expect(CprMetronomeService.instance.state.bpm, 110);
      expect(syncedBpm, 110);
      expect(syncedActive, isTrue);

      rtc.handleDoctorDirective({
        'doctorName': 'BS. CKI Trần Minh Tuấn',
        'instructionType': 'CPR_STOP',
        'message': 'Ngưng ép tim, bệnh nhân có mạch tự nhiên',
      });
      await Future<void>.delayed(Duration.zero);

      expect(CprMetronomeService.instance.isRunning, isFalse);
      expect(syncedActive, isFalse);
      syncMgr.setIsRunningOnWatch(false);
    });
  });
}
