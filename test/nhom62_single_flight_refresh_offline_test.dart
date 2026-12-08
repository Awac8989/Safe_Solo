import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:safesolo/services/api_service.dart';
import 'package:safesolo/services/offline_sync_engine.dart';
import 'package:safesolo/services/secure_credential_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ApiService.resetAuthStateForTesting();
    ApiService.instance.setHttpClientForTesting(null);
    await OfflineSyncEngine.instance.resetForTesting();
    await SecureCredentialStore.instance.clearAll();
  });

  tearDown(() async {
    ApiService.resetAuthStateForTesting();
    ApiService.instance.setHttpClientForTesting(null);
    await OfflineSyncEngine.instance.resetForTesting();
  });

  test('Nhóm 62 (P0-A7): Single-Flight refresh collapses 5 concurrent 401 requests into 1 refresh and replays all 5', () async {
    int refreshCalls = 0;
    final replayedAuthHeaders = <String>[];

    ApiService.setAuthToken('expired-jwt-token');
    ApiService.setRefreshToken('valid-refresh-token');
    ApiService.refreshHandlerOverrideForTest = () async {
      refreshCalls += 1;
      await Future<void>.delayed(const Duration(milliseconds: 30));
      return 'fresh-jwt-token-v2';
    };

    ApiService.instance.setHttpClientForTesting(
      MockClient((request) async {
        final auth = request.headers['Authorization'] ?? '';
        if (auth == 'Bearer expired-jwt-token') {
          return http.Response(
            jsonEncode({'error': 'Token expired'}),
            401,
            headers: {'content-type': 'application/json'},
          );
        }
        replayedAuthHeaders.add(auth);
        return http.Response(
          jsonEncode({'ok': true}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );

    await Future.wait(
      List.generate(
        5,
        (i) => ApiService.instance.postRaw('/users/u1/checkin', {'seq': i}),
      ),
    );

    expect(refreshCalls, 1, reason: 'Concurrent 401 burst must trigger only 1 refresh call');
    expect(replayedAuthHeaders.length, 5);
    expect(replayedAuthHeaders.every((h) => h == 'Bearer fresh-jwt-token-v2'), isTrue);
    expect(ApiService.currentAuthToken, 'fresh-jwt-token-v2');
  });

  test('Nhóm 62 (P0-A7): _throwIfFailed surfaces backend error field when message is absent', () async {
    ApiService.instance.setHttpClientForTesting(
      MockClient((_) async {
        return http.Response(
          jsonEncode({'error': 'Phiên đăng nhập đã bị thu hồi'}),
          403,
          headers: {'content-type': 'application/json'},
        );
      }),
    );

    await expectLater(
      () => ApiService.instance.postRaw('/users/u1/checkin', {}),
      throwsA(
        isA<ApiHttpException>()
            .having((e) => e.statusCode, 'statusCode', 403)
            .having((e) => e.message, 'message', contains('Phiên đăng nhập đã bị thu hồi')),
      ),
    );
  });

  test('Nhóm 62 (P0-A7): OfflineSyncEngine separates 401 authExpired from offline mode and generates unique IDs', () async {
    final engine = OfflineSyncEngine.instance;
    final seenIds = <String>[];

    await engine.enqueueRequest(endpoint: '/sos/trigger', body: {'userId': 'u1'});
    await engine.enqueueRequest(endpoint: '/sos/trigger', body: {'userId': 'u1'});

    expect(engine.pendingCount.value, 2);

    // Lần 1 gặp 401 -> giữ nguyên hàng đợi, bật authExpired=true, tắt isOfflineMode=false
    engine.requestSenderOverrideForTest = (req) async {
      seenIds.add(req.id);
      throw const ApiHttpException(401, 'Unauthorized');
    };
    final processed1 = await engine.flushQueue();
    expect(processed1, 0);
    expect(engine.pendingCount.value, 2);
    expect(engine.authExpired.value, isTrue);
    expect(engine.isOfflineMode.value, isFalse);

    // Lần 2 sau khi gia hạn token -> xả sạch hàng đợi, tắt authExpired=false, ID 2 request khác nhau
    seenIds.clear();
    engine.requestSenderOverrideForTest = (req) async {
      seenIds.add(req.id);
    };
    final processed2 = await engine.flushQueue();
    expect(processed2, 2);
    expect(engine.pendingCount.value, 0);
    expect(engine.authExpired.value, isFalse);
    expect(seenIds.toSet().length, 2, reason: 'QueuedRequest IDs must be strictly unique');
  });

  test('Nhóm 62: SecureCredentialStore persists and clears refresh token', () async {
    await SecureCredentialStore.instance.writeRefreshToken('rt-secret-123');
    expect(await SecureCredentialStore.instance.readRefreshToken(), 'rt-secret-123');
    await SecureCredentialStore.instance.clearRefreshToken();
    expect(await SecureCredentialStore.instance.readRefreshToken(), isNull);
  });
}
