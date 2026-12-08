import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:safesolo/services/api_service.dart';
import 'package:safesolo/services/offline_sync_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Nhóm 58 (Gói D): Priority offline queue, 401 retention, FCM & Messenger debounce', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await OfflineSyncEngine.instance.resetForTesting();
    });

    test('OfflineSyncEngine flushes CRITICAL SOS requests before NORMAL telemetry requests', () async {
      final flushedOrder = <String>[];
      OfflineSyncEngine.instance.requestSenderOverrideForTest = (req) async {
        flushedOrder.add('${req.method}:${req.endpoint}:p${req.priority}');
      };

      await OfflineSyncEngine.instance.enqueueRequest(
        endpoint: '/users/steps',
        method: 'PATCH',
        body: {'steps': 1200},
      );
      await OfflineSyncEngine.instance.enqueueRequest(
        endpoint: '/radar/broadcast',
        method: 'POST',
        body: {'incidentType': 'HARD_FALL'},
      );
      await OfflineSyncEngine.instance.enqueueRequest(
        endpoint: '/moments/m1',
        method: 'DELETE',
        body: {'userId': 'u1'},
      );

      final count = await OfflineSyncEngine.instance.flushQueue();
      expect(count, equals(3));
      expect(flushedOrder.first, equals('POST:/radar/broadcast:p0'));
      expect(flushedOrder, contains('PATCH:/users/steps:p1'));
      expect(flushedOrder, contains('DELETE:/moments/m1:p1'));
    });

    test('OfflineSyncEngine retains queued SOS on HTTP 401 but drops permanent HTTP 400', () async {
      OfflineSyncEngine.instance.requestSenderOverrideForTest = (req) async {
        if (req.endpoint == '/radar/broadcast') {
          throw const ApiHttpException(401, 'JWT expired');
        }
        throw const ApiHttpException(400, 'Bad payload');
      };

      await OfflineSyncEngine.instance.enqueueRequest(
        endpoint: '/radar/broadcast',
        method: 'POST',
        body: {'incidentType': 'MANUAL_SOS'},
      );
      await OfflineSyncEngine.instance.flushQueue();
      expect(OfflineSyncEngine.instance.pendingCount.value, equals(1),
          reason: '401 Unauthorized must retain SOS payload in queue for post-refresh retry');
      expect(OfflineSyncEngine.instance.authExpired.value, isTrue);
      expect(OfflineSyncEngine.instance.isOfflineMode.value, isFalse);

      await OfflineSyncEngine.instance.resetForTesting();
      OfflineSyncEngine.instance.requestSenderOverrideForTest = (req) async {
        throw const ApiHttpException(400, 'Malformed request');
      };
      await OfflineSyncEngine.instance.enqueueRequest(
        endpoint: '/users/steps',
        method: 'POST',
        body: {'steps': -1},
      );
      await OfflineSyncEngine.instance.flushQueue();
      expect(OfflineSyncEngine.instance.pendingCount.value, equals(0),
          reason: '400 Bad Request is a permanent client error and should be dropped');
    });

    test('FCM background handler, Messenger debounce & chat events, and SafeCall renegotiation exist', () {
      final mainSrc = File('lib/main.dart').readAsStringSync();
      expect(mainSrc, contains("@pragma('vm:entry-point')"));
      expect(mainSrc, contains('safesoloFcmBackgroundHandler'));
      expect(mainSrc, contains('FirebaseMessaging.onBackgroundMessage'));

      final msgSrc = File('lib/views/messenger/messenger_page.dart').readAsStringSync();
      expect(msgSrc, contains('_scheduleSilentRefresh'));
      expect(msgSrc, contains('chat:pinned_updated'));
      expect(msgSrc, contains('chat:note_updated'));

      final webrtcSrc = File('lib/services/safe_call_webrtc_engine.dart').readAsStringSync();
      expect(webrtcSrc, contains('enableVideoAndRenegotiate'));
    });
  });
}
