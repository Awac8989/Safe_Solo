import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:safesolo/models/watch_protocol.dart';
import 'package:safesolo/services/api_service.dart';
import 'package:safesolo/services/pedometer_service.dart';
import 'package:safesolo/services/solo_health_guardian_service.dart';
import 'package:safesolo/services/watch_sync_manager.dart';
import 'package:safesolo/services/wear_os_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late WatchSyncManager sync;
  late WearOsService wear;
  late PedometerService ped;
  late SoloHealthGuardianService guardian;

  setUp(() {
    sync = WatchSyncManager.instance;
    wear = WearOsService.instance;
    ped = PedometerService.instance;
    guardian = SoloHealthGuardianService.instance;
    sync.initialize();
    sync.setIsRunningOnWatch(false);
    sync.setHttpClientForTest(null);
    sync.setAuthBearerToken(null);
    sync.setWatchAuthToken(null);
    ApiService.setAuthToken(null);
    ApiService.setRefreshToken(null);
    ApiService.refreshHandlerOverrideForTest = null;
    wear.resetVitals();
    ped.resetForTesting();
  });

  tearDown(() {
    sync.setHttpClientForTest(null);
    sync.setIsRunningOnWatch(false);
    sync.setAuthBearerToken(null);
    sync.setWatchAuthToken(null);
    sync.registerWearBridgeHandlers(
      sender: null,
      nodeFinder: null,
      tileSync: null,
    );
    ApiService.setAuthToken(null);
    ApiService.setRefreshToken(null);
    ApiService.refreshHandlerOverrideForTest = null;
  });

  test('1. ApiService.setAuthToken automatically syncs Authorization Bearer into WatchSyncManager', () {
    ApiService.setAuthToken('jwt_user_live_123');
    expect(sync.authBearerToken, 'jwt_user_live_123');

    ApiService.setAuthToken(null);
    expect(sync.authBearerToken, isNull);
  });

  test('2. WatchSyncManager retries once after 401 via ApiService.refreshTokenSingleFlight on syncMyWatchFromCloud', () async {
    ApiService.setAuthToken('expired_jwt_1');
    int refreshCalls = 0;
    ApiService.refreshHandlerOverrideForTest = () async {
      refreshCalls++;
      return 'fresh_jwt_2';
    };

    final seenAuthHeaders = <String?>[];
    sync.setHttpClientForTest(MockClient((req) async {
      seenAuthHeaders.add(req.headers['Authorization']);
      if (req.url.path.endsWith('/watch/pair/my-watch')) {
        if (req.headers['Authorization'] == 'Bearer expired_jwt_1') {
          return http.Response(jsonEncode({'code': 'TOKEN_EXPIRED'}), 401);
        }
        return http.Response(
          jsonEncode({
            'success': true,
            'paired': true,
            'device': {
              'deviceId': 'watch_r900_dc17d7',
              'deviceModel': 'Samsung Galaxy Watch 5 (SM-R900)',
              'hasTokenHash': true,
              'isOnline': true,
              'vitals': {
                'heartRate': 78,
                'spO2': 99,
                'battery': 92,
                'steps': 3210,
                'isOffWrist': false,
                'skinTempC': 36.5,
                'pressureHpa': 1012.4,
              },
            },
          }),
          200,
        );
      }
      return http.Response('{}', 200);
    }));

    final ok = await sync.syncMyWatchFromCloud();
    expect(ok, isTrue);
    expect(refreshCalls, 1);
    expect(seenAuthHeaders, ['Bearer expired_jwt_1', 'Bearer fresh_jwt_2']);
    expect(sync.isPaired, isTrue);
    expect(sync.deviceId, 'watch_r900_dc17d7');
    expect(wear.heartRate, 78);
    expect(wear.spO2, 99);
    expect(wear.battery, 92);
    expect(ped.watchSteps, 3210);
    expect(guardian.skinTempC, 36.5);
    expect(guardian.pressureHpa, 1012.4);
  });

  test('3. Cloud-only pairing: Watch sends X-Watch-Claim-Secret and claims watchAuthToken once', () async {
    sync.setIsRunningOnWatch(true);
    String? savedNativeToken;
    sync.registerWearBridgeHandlers(
      nativeTokenSaver: (tok) async => savedNativeToken = tok,
    );

    String? receivedClaimHeader;
    sync.setHttpClientForTest(MockClient((req) async {
      if (req.url.path.endsWith('/watch/pair/request-code')) {
        return http.Response(
          jsonEncode({
            'success': true,
            'code': '654321',
            'claimSecret': 'claim_secret_xyz_9876543210',
            'deviceId': 'watch_r900_cloud_only',
            'qrPayload': 'safesolo://watch-pair?code=654321&deviceId=watch_r900_cloud_only',
          }),
          200,
        );
      }
      if (req.url.path.contains('/watch/pair/status/')) {
        receivedClaimHeader = req.headers['X-Watch-Claim-Secret'];
        return http.Response(
          jsonEncode({
            'paired': true,
            'deviceId': 'watch_r900_cloud_only',
            'userId': 'u_cloud_owner',
            'watchAuthToken': 'issued_watch_token_abc1234567890',
          }),
          200,
        );
      }
      return http.Response('{}', 200);
    }));

    final code = await sync.requestNewPairingCode(deviceId: 'watch_r900_cloud_only');
    expect(code, '654-321');

    final paired = await sync.checkWatchPairingStatus();
    expect(paired, isTrue);
    expect(receivedClaimHeader, 'claim_secret_xyz_9876543210');
    expect(sync.watchAuthToken, 'issued_watch_token_abc1234567890');
    expect(savedNativeToken, 'issued_watch_token_abc1234567890');
  });

  test('4. WATCH_AUTH_REFRESH_REQUIRED on Watch requests refresh over BT; Phone rotates and pushes WATCH_AUTH_TOKEN_SYNC', () async {
    // Part A: Watch receives WATCH_AUTH_REFRESH_REQUIRED -> sends WATCH_AUTH_REFRESH_REQ via BT
    sync.setIsRunningOnWatch(true);
    sync.configureHardwareIdentity(
      deviceId: 'watch_r900_bt_refresh',
      deviceModel: 'Samsung Galaxy Watch 5 (SM-R900)',
      isWatch: true,
    );
    final btMessagesFromWatch = <Map<String, String>>[];
    sync.registerWearBridgeHandlers(
      sender: (path, payloadJson) async {
        btMessagesFromWatch.add({'path': path, 'payload': payloadJson});
        return {'sent': true, 'nodeCount': 1};
      },
    );

    await sync.handleNativeWearBridgeEvent({
      'sensorType': 'WATCH_AUTH_REFRESH_REQUIRED',
      'statusCode': 401,
      'source': 'poll_commands',
    });

    expect(btMessagesFromWatch.length, 1);
    final reqDecoded = jsonDecode(btMessagesFromWatch.first['payload']!) as Map<String, dynamic>;
    expect(reqDecoded['action'], WatchAction.watchAuthRefreshReq);

    // Part B: Phone receives WATCH_AUTH_REFRESH_REQ -> calls /pair/rotate-token & pushes WATCH_AUTH_TOKEN_SYNC + config DataItem
    sync.setIsRunningOnWatch(false);
    ApiService.setAuthToken('owner_jwt_live');
    String? syncedConfigToken;
    final btMessagesFromPhone = <Map<String, String>>[];
    sync.registerWearBridgeHandlers(
      sender: (path, payloadJson) async {
        btMessagesFromPhone.add({'path': path, 'payload': payloadJson});
        return {'sent': true, 'nodeCount': 1};
      },
      wearConfigSync: ({
        required String backendBaseUrl,
        String? watchAuthToken,
        String? deviceId,
        String? userId,
      }) async {
        syncedConfigToken = watchAuthToken;
      },
    );

    bool httpPacketCalled = false;
    sync.setHttpClientForTest(MockClient((req) async {
      if (req.url.path.endsWith('/watch/packet')) {
        httpPacketCalled = true;
      }
      if (req.url.path.endsWith('/watch/pair/rotate-token')) {
        return http.Response(
          jsonEncode({
            'success': true,
            'deviceId': 'watch_r900_bt_refresh',
            'watchAuthToken': 'rotated_tok_fresh_001122334455',
          }),
          200,
        );
      }
      return http.Response('{}', 200);
    }));

    await sync.handleNativeWearBridgeEvent({
      'sensorType': 'WEAR_MESSAGE',
      'path': '/safesolo/cmd',
      'payloadJson': btMessagesFromWatch.first['payload']!,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });

    expect(httpPacketCalled, isFalse, reason: 'Auth refresh requests must stay local BT, never relay to HTTP /packet');
    expect(sync.watchAuthToken, 'rotated_tok_fresh_001122334455');
    expect(syncedConfigToken, 'rotated_tok_fresh_001122334455');
    expect(btMessagesFromPhone.isNotEmpty, isTrue);
    final pushed = jsonDecode(btMessagesFromPhone.first['payload']!) as Map<String, dynamic>;
    expect(pushed['action'], WatchAction.watchAuthTokenSync);
    expect((pushed['payload'] as Map)['watchAuthToken'], 'rotated_tok_fresh_001122334455');
  });

  test('5. Phone hydrates WearOsService, PedometerService & SoloHealthGuardianService from VITALS_UPDATE, HRV_CHECKUP_RESULT & AUTO_HANDSHAKE_ACK', () async {
    sync.setIsRunningOnWatch(false);
    sync.setBleConnected(
      deviceId: 'watch_r900_dc17d7',
      deviceModel: 'Samsung Galaxy Watch 5 (SM-R900)',
    );

    final vitalsPkt = WatchPacket.create(
      sender: WatchSender.watch,
      type: WatchPacketType.telemetry,
      action: WatchAction.vitalsUpdate,
      payload: {
        'deviceId': 'watch_r900_dc17d7',
        'heartRate': 82,
        'spO2': 97,
        'battery': 77,
        'steps': 4500,
        'isOffWrist': false,
        'skinTempC': 36.2,
        'pressureHpa': 1009.8,
        'hrvRmssdMs': 44.0,
        'stressScore': 31,
      },
    );
    await sync.handleNativeWearBridgeEvent({
      'sensorType': 'WEAR_MESSAGE',
      'path': '/safesolo/packet',
      'payloadJson': jsonEncode(vitalsPkt.toJson()),
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });

    expect(wear.heartRate, 82);
    expect(wear.spO2, 97);
    expect(wear.battery, 77);
    expect(ped.watchSteps, 4500);
    expect(guardian.skinTempC, 36.2);
    expect(guardian.pressureHpa, 1009.8);
    expect(guardian.latestCheckup?.hrvRmssdMs, 44.0);
    expect(guardian.latestCheckup?.stressScore, 31);

    final ackPkt = WatchPacket.create(
      sender: WatchSender.watch,
      type: WatchPacketType.pairing,
      action: WatchAction.autoHandshakeAck,
      payload: {
        'deviceId': 'watch_r900_dc17d7',
        'deviceModel': 'Samsung Galaxy Watch 5 (SM-R900)',
        'heartRate': 85,
        'spO2': 98,
        'battery': 76,
        'steps': 4620,
        'isOffWrist': false,
      },
    );
    await sync.handleNativeWearBridgeEvent({
      'sensorType': 'WEAR_MESSAGE',
      'path': '/safesolo/handshake',
      'payloadJson': jsonEncode(ackPkt.toJson()),
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });

    expect(wear.heartRate, 85);
    expect(wear.spO2, 98);
    expect(wear.battery, 76);
    expect(ped.watchSteps, 4620);
  });
}
