import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:safesolo/core/providers/app_provider.dart';
import 'package:safesolo/services/api_service.dart';
import 'package:safesolo/services/location_service.dart';

class _FakeFailingTelemetryApiService extends ApiService {
  bool interactionCalled = false;
  bool broadcastCalled = false;

  @override
  Future<void> createInteraction({
    required String userId,
    required String type,
    required String source,
    Map<String, dynamic>? metadata,
  }) async {
    interactionCalled = true;
    throw Exception('telemetry network timeout');
  }

  @override
  Future<Map<String, dynamic>> broadcastRadarSOS({
    required String incidentType,
    required double lat,
    required double lng,
    String? userId,
    int severity = 2,
    String severityLevel = 'P1_CRITICAL',
    String? approxAddress,
    String? medicalNotes,
  }) async {
    broadcastCalled = true;
    return {
      'success': true,
      'data': {
        'incident': {
          'id': 'inc-real-53',
          'victimId': userId ?? 'u-nhom53',
          'incidentType': incidentType,
          'status': 'DISPATCHING_R1',
          'exactLat': lat,
          'exactLng': lng,
          'severity': severity,
          'severityLevel': severityLevel,
        },
      },
    };
  }
}

class _FakeLocationService extends LocationService {
  @override
  Future<ResolvedLocation> getBestEffortLocation({
    double? fallbackLat,
    double? fallbackLng,
  }) async {
    return const ResolvedLocation(lat: 10.7765, lng: 106.7009, isFresh: true);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('P0-1: triggerEmergencyIncident still broadcasts radar SOS when createInteraction fails/times out', () async {
    final fakeApi = _FakeFailingTelemetryApiService();
    final provider = AppProvider(
      apiService: fakeApi,
      locationService: _FakeLocationService(),
    );
    addTearDown(provider.dispose);

    provider.setUserForTest(
      const User(
        id: 'u-nhom53',
        name: 'Đoàn Minh Quân',
        email: 'quan@safesolo.vn',
        phoneNumber: '0901234567',
        timerIntervalMinutes: 720,
        currentStatus: 'SAFE',
        quietHoursStart: '23:00',
        quietHoursEnd: '06:00',
        falseAlertGraceMinutes: 3,
      ),
    );

    final incident = await provider.triggerEmergencyIncident(
      incidentType: 'SOS_MANUAL',
      details: 'Kiểm thử P0-1 telemetry lỗi không chặn SOS',
      severity: 3,
      severityLevel: 'P1_CRITICAL',
    );

    expect(fakeApi.interactionCalled, isTrue, reason: 'Telemetry interaction should still be attempted');
    expect(fakeApi.broadcastCalled, isTrue, reason: 'broadcastRadarSOS MUST run even if createInteraction throws');
    expect(incident?.id, 'inc-real-53');
  });
}
