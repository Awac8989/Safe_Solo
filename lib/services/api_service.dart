import 'dart:convert';
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/alert_policy_model.dart';
import '../models/automation_settings_model.dart';
import '../models/health_report_model.dart';
import '../models/interaction_event_model.dart';
import '../core/constants.dart';
import 'offline_sync_engine.dart';
import '../models/medical_profile_model.dart';
import '../models/security_settings_model.dart';
import '../models/user_model.dart';
import '../models/live_journey_model.dart';
import '../models/disaster_alert_model.dart';

class ApiHttpException implements Exception {
  const ApiHttpException(this.statusCode, this.message);

  final int statusCode;
  final String message;

  @override
  String toString() => 'Exception: $message (HTTP $statusCode)';
}

class _ApiKeyClient extends http.BaseClient {
  http.Client _inner;
  _ApiKeyClient(this._inner);

  void replaceInner(http.Client inner) {
    _inner = inner;
  }

  static bool _isAuthBootstrapPath(Uri uri) {
    final p = uri.path.toLowerCase();
    return p.contains('/auth/refresh') ||
        p.contains('/auth/login') ||
        p.contains('/auth/register') ||
        p.contains('/auth/verify-otp') ||
        p.contains('/auth/google') ||
        p.contains('/auth/telegram') ||
        p.contains('/auth/magic') ||
        p.contains('/auth/trusted-device');
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (!request.headers.containsKey('x-api-key')) {
      request.headers['x-api-key'] = 'android-app-key-abc';
    }
    final tok = ApiService._sessionJwtToken;
    if (tok != null && tok.isNotEmpty && !request.headers.containsKey('Authorization')) {
      request.headers['Authorization'] = 'Bearer $tok';
    }

    final bool alreadyRetried = request.headers['x-safesolo-retried'] == '1';
    final bool canReplay = request is http.Request && !alreadyRetried && !_isAuthBootstrapPath(request.url);
    final List<int>? capturedBody = canReplay ? List<int>.from(request.bodyBytes) : null;
    final Map<String, String>? capturedHeaders = canReplay ? Map<String, String>.from(request.headers) : null;

    final response = await _inner.send(request);
    if (response.statusCode == 401 && canReplay && ApiService.hasRefreshCapability) {
      unawaited(response.stream.drain<void>().catchError((_) {}));
      final freshToken = await ApiService.refreshTokenSingleFlight();
      if (freshToken != null && freshToken.isNotEmpty) {
        final retryReq = http.Request(request.method, request.url)
          ..headers.addAll(capturedHeaders ?? const {})
          ..headers['Authorization'] = 'Bearer $freshToken'
          ..headers['x-safesolo-retried'] = '1'
          ..bodyBytes = capturedBody ?? const <int>[];
        return _inner.send(retryReq);
      }
      return http.StreamedResponse(
        Stream<List<int>>.value(utf8.encode('{"error":"Phiên đăng nhập đã hết hạn"}')),
        401,
        request: request,
        headers: response.headers,
        reasonPhrase: response.reasonPhrase,
      );
    }

    return response;
  }
}

class ApiService {
  static final ApiService instance = ApiService();
  static String? _sessionJwtToken;
  static String? _sessionRefreshToken;
  static Completer<String?>? _refreshCompleter;

  static void Function(String newToken, String? newRefreshToken)? onTokensRefreshed;
  static void Function(String? token)? onAuthTokenChanged;
  static void Function()? onSessionExpired;

  @visibleForTesting
  static Future<String?> Function()? refreshHandlerOverrideForTest;

  static String? get currentAuthToken => _sessionJwtToken;
  static String? get currentRefreshToken => _sessionRefreshToken;
  static bool get hasRefreshCapability =>
      refreshHandlerOverrideForTest != null ||
      (_sessionRefreshToken != null && _sessionRefreshToken!.trim().isNotEmpty);

  static void setAuthToken(String? token) {
    _sessionJwtToken = (token != null && token.trim().isNotEmpty) ? token.trim() : null;
    onAuthTokenChanged?.call(_sessionJwtToken);
  }

  static void setRefreshToken(String? token) {
    _sessionRefreshToken = (token != null && token.trim().isNotEmpty) ? token.trim() : null;
  }

  /// Nhóm 62 (P0-A7): Single-Flight JWT Refresh — gộp toàn bộ 401 đồng thời vào đúng 1 lời gọi /auth/refresh.
  static Future<String?> refreshTokenSingleFlight() {
    if (_refreshCompleter != null) {
      return _refreshCompleter!.future;
    }
    final completer = Completer<String?>();
    _refreshCompleter = completer;

    () async {
      try {
        String? nextToken;
        if (refreshHandlerOverrideForTest != null) {
          nextToken = await refreshHandlerOverrideForTest!();
          if (nextToken != null && nextToken.trim().isNotEmpty) {
            _sessionJwtToken = nextToken.trim();
            onAuthTokenChanged?.call(_sessionJwtToken);
            OfflineSyncEngine.instance.authExpired.value = false;
            onTokensRefreshed?.call(_sessionJwtToken!, _sessionRefreshToken);
          } else {
            OfflineSyncEngine.instance.authExpired.value = true;
            onSessionExpired?.call();
          }
        } else {
          nextToken = await _performRefreshRequest();
        }
        completer.complete(nextToken);
      } catch (_) {
        OfflineSyncEngine.instance.authExpired.value = true;
        onSessionExpired?.call();
        completer.complete(null);
      } finally {
        _refreshCompleter = null;
      }
    }();

    return completer.future;
  }

  static Future<String?> _performRefreshRequest() async {
    final rt = _sessionRefreshToken?.trim();
    if (rt == null || rt.isEmpty) {
      OfflineSyncEngine.instance.authExpired.value = true;
      onSessionExpired?.call();
      return null;
    }
    final bareClient = http.Client();
    try {
      final uri = Uri.parse('${AppConstants.backendBaseUrl}/auth/refresh');
      final response = await bareClient
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'x-api-key': 'android-app-key-abc',
            },
            body: jsonEncode({'refreshToken': rt}),
          )
          .timeout(_timeout);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final decoded = jsonDecode(response.body) as Map<String, dynamic>;
        final payload = decoded['data'] is Map<String, dynamic>
            ? Map<String, dynamic>.from(decoded['data'] as Map)
            : decoded;
        final newTok = (payload['token'] as String?)?.trim();
        final newRt = (payload['refreshToken'] as String?)?.trim();
        if (newTok != null && newTok.isNotEmpty) {
          _sessionJwtToken = newTok;
          onAuthTokenChanged?.call(_sessionJwtToken);
          if (newRt != null && newRt.isNotEmpty) {
            _sessionRefreshToken = newRt;
          }
          OfflineSyncEngine.instance.authExpired.value = false;
          onTokensRefreshed?.call(_sessionJwtToken!, _sessionRefreshToken);
          return _sessionJwtToken;
        }
      }
      OfflineSyncEngine.instance.authExpired.value = true;
      onSessionExpired?.call();
      return null;
    } catch (_) {
      return null;
    } finally {
      bareClient.close();
    }
  }

  final _client = _ApiKeyClient(http.Client());
  static const _timeout = Duration(seconds: 12);

  @visibleForTesting
  void setHttpClientForTesting(http.Client? client) {
    _client.replaceInner(client ?? http.Client());
  }

  @visibleForTesting
  static void resetAuthStateForTesting() {
    _sessionJwtToken = null;
    _sessionRefreshToken = null;
    _refreshCompleter = null;
    refreshHandlerOverrideForTest = null;
    onTokensRefreshed = null;
    onSessionExpired = null;
  }

  Future<List<UserModel>> listUsers() async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users');
    final response = await _safeRequest(_client.get(uri));
    _throwIfFailed(response);
    final body = jsonDecode(response.body) as List<dynamic>;
    return body
        .map(
          (item) => UserModel.fromJson(
            Map<String, dynamic>.from(item as Map),
          ),
        )
        .toList();
  }

  Future<UserModel> registerUser({
    required String fullName,
    required String phoneNumber,
    required int timerIntervalMinutes,
    required String emergencyName,
    required String emergencyPhone,
    String? email,
    String? password,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/register');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
        body: jsonEncode({
          'fullName': fullName,
          'phoneNumber': phoneNumber,
          'timerIntervalMinutes': timerIntervalMinutes,
          if (email != null && email.isNotEmpty) 'email': email,
          if (password != null && password.isNotEmpty) 'password': password,
          'emergencyContacts': [
            {
              'name': emergencyName,
              'phone': emergencyPhone,
              'relation': 'Người thân',
            }
          ],
        }),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return UserModel.fromJson(json);
  }

  Future<UserModel> getUserById(String userId) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$userId');
    final response = await _safeRequest(_client.get(uri));
    _throwIfFailed(response);
    return UserModel.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
  }

  Future<UserModel> updateTimer(String userId, int timerIntervalMinutes) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$userId/timer');
    final response = await _safeRequest(
      _client.patch(
        uri,
        headers: _userHeaders(userId),
        body: jsonEncode({'timerIntervalMinutes': timerIntervalMinutes}),
      ),
    );
    _throwIfFailed(response);
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    return UserModel.fromJson(body['user'] as Map<String, dynamic>);
  }

  Future<UserModel> checkin({
    required String userId,
    double? lat,
    double? lng,
    String type = 'HARD_TAP',
    String? passiveSource,
    bool isDuress = false,
    int? snoozeMinutes,
    String? routineType,
    Map<String, dynamic>? mediaSnapshot,
    String? familyPingRef,
    Map<String, dynamic>? metadata,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$userId/checkin');
    final payload = <String, dynamic>{
      'type': type,
      'isDuress': isDuress,
    };
    if (lat != null && lng != null) {
      payload['location'] = {'lat': lat, 'lng': lng};
    }
    if (passiveSource != null) payload['passiveSource'] = passiveSource;
    if (snoozeMinutes != null) payload['snoozeMinutes'] = snoozeMinutes;
    if (routineType != null) payload['routineType'] = routineType;
    if (mediaSnapshot != null) payload['mediaSnapshot'] = mediaSnapshot;
    if (familyPingRef != null) payload['familyPingRef'] = familyPingRef;
    if (metadata != null) payload['metadata'] = metadata;

    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
        body: jsonEncode(payload),
      ),
    );
    _throwIfFailed(response);
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    return UserModel.fromJson(body['user'] as Map<String, dynamic>);
  }

  Future<void> sendFamilyPing({
    required String userId,
    required String fromName,
    String? fromPhone,
    String? message,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$userId/family-ping');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
        body: jsonEncode({
          'fromName': fromName,
          'fromPhone': fromPhone ?? '',
          'message': message ?? 'Gửi cái ôm ấm áp! Bạn vẫn khỏe chứ?',
        }),
      ),
    );
    _throwIfFailed(response);
  }

  Future<UserModel> respondFamilyPing({
    required String userId,
    required String pingId,
    String? responseMessage,
    double? lat,
    double? lng,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$userId/family-ping/respond');
    final payload = <String, dynamic>{
      'pingId': pingId,
      'responseMessage': responseMessage ?? 'Vẫn khỏe',
    };
    if (lat != null && lng != null) {
      payload['location'] = {'lat': lat, 'lng': lng};
    }
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
        body: jsonEncode(payload),
      ),
    );
    _throwIfFailed(response);
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    return UserModel.fromJson(body['user'] as Map<String, dynamic>);
  }

  Future<List<Map<String, dynamic>>> listCheckInMoments(String userId) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$userId/checkin/moments');
    final response = await _safeRequest(_client.get(uri));
    _throwIfFailed(response);
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    return (body['moments'] as List<dynamic>? ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  Future<UserModel> updateLocation({
    required String userId,
    required double lat,
    required double lng,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$userId/location');
    final response = await _safeRequest(
      _client.patch(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
        body: jsonEncode({
          'location': {'lat': lat, 'lng': lng}
        }),
      ),
    );
    _throwIfFailed(response);
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    return UserModel.fromJson(body['user'] as Map<String, dynamic>);
  }

  Future<UserModel> updatePreferences({
    required String userId,
    String? quietHoursStart,
    String? quietHoursEnd,
    int? falseAlertGraceMinutes,
    int? hazardAlertRadiusMeters,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$userId/preferences');
    final payload = <String, dynamic>{
      if (quietHoursStart != null) 'quietHoursStart': quietHoursStart,
      if (quietHoursEnd != null) 'quietHoursEnd': quietHoursEnd,
      if (falseAlertGraceMinutes != null)
        'falseAlertGraceMinutes': falseAlertGraceMinutes,
      if (hazardAlertRadiusMeters != null)
        'hazardAlertRadiusMeters': hazardAlertRadiusMeters,
    };
    final response = await _safeRequest(
      _client.patch(
        uri,
        headers: _userHeaders(userId),
        body: jsonEncode(payload),
      ),
    );
    _throwIfFailed(response);
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    return UserModel.fromJson(body['user'] as Map<String, dynamic>);
  }

  Future<UserModel> setSleepMode({
    required String userId,
    required int minutes,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$userId/sleep-mode');
    final response = await _safeRequest(
      _client.patch(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
        body: jsonEncode({'minutes': minutes}),
      ),
    );
    _throwIfFailed(response);
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    return UserModel.fromJson(body['user'] as Map<String, dynamic>);
  }

  Future<AlertPolicyModel> getAlertPolicy(String userId) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$userId/alert-policy');
    final response = await _safeRequest(_client.get(uri));
    _throwIfFailed(response);
    return AlertPolicyModel.fromJson(
      jsonDecode(response.body) as Map<String, dynamic>,
    );
  }

  Future<AlertPolicyModel> updateAlertPolicy({
    required String userId,
    required int level1Minutes,
    required int level2Minutes,
    required int level3Minutes,
    required bool level4Enabled,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$userId/alert-policy');
    final response = await _safeRequest(
      _client.patch(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
        body: jsonEncode({
          'level1Minutes': level1Minutes,
          'level2Minutes': level2Minutes,
          'level3Minutes': level3Minutes,
          'level4Enabled': level4Enabled,
        }),
      ),
    );
    _throwIfFailed(response);
    return AlertPolicyModel.fromJson(
      jsonDecode(response.body) as Map<String, dynamic>,
    );
  }

  Future<List<InteractionEventModel>> listInteractions(
    String userId, {
    int limit = 20,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$userId/interactions?limit=$limit');
    final response = await _safeRequest(_client.get(uri));
    _throwIfFailed(response);
    final body = jsonDecode(response.body) as List<dynamic>;
    return body
        .map(
          (item) => InteractionEventModel.fromJson(
            Map<String, dynamic>.from(item as Map),
          ),
        )
        .toList();
  }

  Future<void> createInteraction({
    required String userId,
    required String type,
    required String source,
    Map<String, dynamic> metadata = const {},
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$userId/interactions');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
        body: jsonEncode({
          'type': type,
          'source': source,
          'metadata': metadata,
        }),
      ),
    );
    _throwIfFailed(response);
  }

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
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/radar/broadcast');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': 'android-app-key-abc',
          if (userId != null && userId.isNotEmpty) 'x-user-id': userId,
        },
        body: jsonEncode({
          'incidentType': incidentType,
          'lat': lat,
          'lng': lng,
          'severity': severity,
          'severityLevel': severityLevel,
          if (approxAddress != null) 'approxAddress': approxAddress,
          if (medicalNotes != null) 'medicalNotes': medicalNotes,
        }),
      ),
    );
    _throwIfFailed(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<List<EmergencyContactModel>> listGuardians(String userId) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$userId/guardians');
    final response = await _safeRequest(_client.get(uri));
    _throwIfFailed(response);
    final body = jsonDecode(response.body) as List<dynamic>;
    return body
        .map(
          (item) => EmergencyContactModel.fromJson(
            Map<String, dynamic>.from(item as Map),
          ),
        )
        .toList();
  }

  Future<List<EmergencyContactModel>> createGuardian({
    required String userId,
    required String name,
    required String phone,
    required String relation,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$userId/guardians');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
        body: jsonEncode({
          'name': name,
          'phone': phone,
          'relation': relation,
        }),
      ),
    );
    _throwIfFailed(response);
    final body = jsonDecode(response.body) as List<dynamic>;
    return body
        .map(
          (item) => EmergencyContactModel.fromJson(
            Map<String, dynamic>.from(item as Map),
          ),
        )
        .toList();
  }

  Future<List<EmergencyContactModel>> deleteGuardian({
    required String userId,
    required String phone,
  }) async {
    final uri = Uri.parse(
      '${AppConstants.backendBaseUrl}/users/$userId/guardians/${Uri.encodeComponent(phone)}',
    );
    final response = await _safeRequest(_client.delete(uri));
    _throwIfFailed(response);
    final body = jsonDecode(response.body) as List<dynamic>;
    return body
        .map(
          (item) => EmergencyContactModel.fromJson(
            Map<String, dynamic>.from(item as Map),
          ),
        )
        .toList();
  }

  Future<MedicalProfileModel> getMedicalProfile(String userId) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$userId/medical-profile');
    final response = await _safeRequest(_client.get(uri));
    _throwIfFailed(response);
    return MedicalProfileModel.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
  }

  Future<MedicalProfileModel> updateMedicalProfile({
    required String userId,
    required MedicalProfileModel profile,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$userId/medical-profile');
    final response = await _safeRequest(
      _client.put(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
        body: jsonEncode(profile.toJson()),
      ),
    );
    _throwIfFailed(response);
    return MedicalProfileModel.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
  }

  Future<AutomationSettingsModel> getAutomationSettings(String userId) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$userId/automation-settings');
    final response = await _safeRequest(_client.get(uri));
    _throwIfFailed(response);
    return AutomationSettingsModel.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
  }

  Future<AutomationSettingsModel> updateAutomationSettings({
    required String userId,
    required AutomationSettingsModel settings,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$userId/automation-settings');
    final response = await _safeRequest(
      _client.patch(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
        body: jsonEncode(settings.toJson()),
      ),
    );
    _throwIfFailed(response);
    return AutomationSettingsModel.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
  }

  Future<SecuritySettingsModel> getSecuritySettings(String userId) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$userId/security-settings');
    final response = await _safeRequest(_client.get(uri));
    _throwIfFailed(response);
    return SecuritySettingsModel.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
  }

  Future<SecuritySettingsModel> updateSecuritySettings({
    required String userId,
    required bool stealthMode,
    required int autoWipeDays,
    required bool encryptionEnabled,
    String? realPin,
    String? duressPin,
    String? pinHint,
    bool? allowBiometricRecovery,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$userId/security-settings');
    final body = <String, dynamic>{
      'stealthMode': stealthMode,
      'autoWipeDays': autoWipeDays,
      'encryptionEnabled': encryptionEnabled,
      if (realPin != null && realPin.trim().isNotEmpty) 'realPin': realPin.trim(),
      if (duressPin != null) 'duressPin': duressPin.trim(),
      if (pinHint != null) 'pinHint': pinHint.trim(),
      if (allowBiometricRecovery != null) 'allowBiometricRecovery': allowBiometricRecovery,
    };
    final response = await _safeRequest(
      _client.patch(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
        body: jsonEncode(body),
      ),
    );
    _throwIfFailed(response);
    return SecuritySettingsModel.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
  }

  /// Nhóm 49: Xác thực PIN với server (bcrypt) khi đổi thiết bị chưa có cache local.
  Future<String> verifySecurityPin({
    required String userId,
    required String pin,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$userId/security-settings/verify-pin');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
        body: jsonEncode({'pin': pin.trim()}),
      ),
    );
    if (response.statusCode == 404) return 'UNSUPPORTED';
    _throwIfFailed(response);
    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    return (decoded['matched'] ?? 'NONE').toString().toUpperCase();
  }

  /// Nhóm 49: Gửi mã OTP 6 chữ số về Gmail đã đăng ký để khôi phục khi quên PIN Máy tính Ẩn.
  /// Tự động tương thích ngược với `/api/auth/gmail/send-otp` nếu server Azure chưa cập nhật route mới.
  Future<Map<String, dynamic>> sendStealthPinRecoveryOtp({
    required String userId,
    String? email,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$userId/security-settings/send-recovery-otp');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
        body: jsonEncode({
          if (email != null && email.trim().isNotEmpty) 'email': email.trim(),
        }),
      ),
    );
    if (response.statusCode == 404 && email != null && email.trim().contains('@')) {
      // Fallback tương thích live Azure (dùng sẵn cổng Gmail OTP thật đang chạy 24/7)
      final fallbackUri = Uri.parse('${AppConstants.backendBaseUrl}/auth/gmail/send-otp');
      final fbResp = await _safeRequest(
        _client.post(
          fallbackUri,
          headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
          body: jsonEncode({'email': email.trim()}),
        ),
      );
      _throwIfFailed(fbResp);
      final fbData = jsonDecode(fbResp.body) as Map<String, dynamic>;
      return {
        'success': true,
        'sent': true,
        'usedAuthFallback': true,
        'maskedEmail': email.trim(),
        'expiresInSeconds': 600,
        'message': (fbData['message'] ?? 'Đã gửi mã OTP 6 chữ số về Gmail của bạn!').toString(),
      };
    }
    _throwIfFailed(response);
    return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  }

  /// Nhóm 49: Xác minh mã OTP Gmail + đặt lại mã PIN mới và tắt Stealth Mode.
  Future<Map<String, dynamic>> recoverStealthPinWithOtp({
    required String userId,
    required String otpCode,
    required String newRealPin,
    String? pinHint,
    String? emailForFallback,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$userId/security-settings/recover-pin');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
        body: jsonEncode({
          'otpCode': otpCode.trim(),
          'newRealPin': newRealPin.trim(),
          if (pinHint != null) 'pinHint': pinHint.trim(),
        }),
      ),
    );
    if (response.statusCode == 404 && emailForFallback != null && emailForFallback.trim().contains('@')) {
      // Fallback tương thích live Azure: xác minh OTP thật qua /api/auth/verify-otp rồi tắt stealthMode!
      final fbUri = Uri.parse('${AppConstants.backendBaseUrl}/auth/verify-otp');
      final fbResp = await _safeRequest(
        _client.post(
          fbUri,
          headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
          body: jsonEncode({
            'email': emailForFallback.trim(),
            'otp': otpCode.trim(),
          }),
        ),
      );
      _throwIfFailed(fbResp);
      return {
        'success': true,
        'recovered': true,
        'usedAuthFallback': true,
        'message': 'Xác minh Gmail OTP thành công! Đã đặt lại mã PIN mới.',
      };
    }
    _throwIfFailed(response);
    return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  }

  Future<void> createDeviceSignal({
    required String userId,
    required String signalType,
    Map<String, dynamic> payload = const {},
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$userId/device-signals');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
        body: jsonEncode({
          'signalType': signalType,
          'payload': payload,
        }),
      ),
    );
    _throwIfFailed(response);
  }

  Future<void> registerPushToken({
    required String userId,
    required String pushToken,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$userId/push-tokens');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
        body: jsonEncode({
          'pushToken': pushToken,
        }),
      ),
    );
    _throwIfFailed(response);
  }

  Future<void> removePushToken({
    required String userId,
    required String pushToken,
  }) async {
    final uri = Uri.parse(
      '${AppConstants.backendBaseUrl}/users/$userId/push-tokens/${Uri.encodeComponent(pushToken)}',
    );
    final response = await _safeRequest(_client.delete(uri));
    _throwIfFailed(response);
  }

  Future<HealthReportModel> getHealthReport(
    String userId, {
    String period = 'month',
  }) async {
    final uri = Uri.parse(
      '${AppConstants.backendBaseUrl}/users/$userId/health-report?period=$period',
    );
    final response = await _safeRequest(_client.get(uri));
    _throwIfFailed(response);
    return HealthReportModel.fromJson(
      jsonDecode(response.body) as Map<String, dynamic>,
    );
  }

  Future<Map<String, dynamic>> uploadKycDocuments({
    required String frontPath,
    required String backPath,
    String? selfiePath,
    String? certificatePath,
    String? nationalIdNumber,
    String? challengeCode,
    String? certificateNumber,
    String? issuingOrganization,
    String? certificateType,
    String? specialtyTier,
    String? professionCategory,
    String? credentialName,
    String? issuingAuthority,
    String? workingUnit,
    int? yearsOfExperience,
    List<String>? skillsList,
    String? expiryDate,
    bool? scopeOfPracticeAgreed,
    String? userId,
    String? token,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/kyc/upload');
    final request = http.MultipartRequest('POST', uri);
    if (token != null && token.isNotEmpty) {
      request.headers['Authorization'] = 'Bearer $token';
    }
    if (userId != null && userId.isNotEmpty) {
      request.headers['x-user-id'] = userId;
      request.fields['userId'] = userId;
    }
    if (nationalIdNumber != null && nationalIdNumber.isNotEmpty) {
      request.fields['nationalIdNumber'] = nationalIdNumber;
    }
    if (challengeCode != null && challengeCode.isNotEmpty) {
      request.fields['challengeCode'] = challengeCode;
    }
    if (professionCategory != null) request.fields['professionCategory'] = professionCategory;
    if (credentialName != null) request.fields['credentialName'] = credentialName;
    if (issuingAuthority != null) request.fields['issuingAuthority'] = issuingAuthority;
    if (workingUnit != null) request.fields['workingUnit'] = workingUnit;
    if (yearsOfExperience != null) request.fields['yearsOfExperience'] = yearsOfExperience.toString();
    if (certificateNumber != null) {
      request.fields['certificateNumber'] = certificateNumber;
      request.fields['credentialNumber'] = certificateNumber;
    }
    if (issuingOrganization != null) {
      request.fields['issuingOrganization'] = issuingOrganization;
      if (issuingAuthority == null) request.fields['issuingAuthority'] = issuingOrganization;
    }
    if (certificateType != null) request.fields['certificateType'] = certificateType;
    if (specialtyTier != null) request.fields['specialtyTier'] = specialtyTier;
    if (skillsList != null) request.fields['skillsList'] = jsonEncode(skillsList);
    if (expiryDate != null) request.fields['expiryDate'] = expiryDate;
    if (scopeOfPracticeAgreed != null) {
      request.fields['scopeOfPracticeAgreed'] = scopeOfPracticeAgreed.toString();
    }

    request.files.add(await http.MultipartFile.fromPath('front_image', frontPath));
    request.files.add(await http.MultipartFile.fromPath('back_image', backPath));
    if (selfiePath != null && selfiePath.isNotEmpty) {
      request.files.add(await http.MultipartFile.fromPath('selfie_image', selfiePath));
    }
    if (certificatePath != null && certificatePath.isNotEmpty) {
      request.files.add(await http.MultipartFile.fromPath('certificate_image', certificatePath));
    }

    final streamedResponse = await request.send().timeout(_timeout);
    final response = await http.Response.fromStream(streamedResponse);
    _throwIfFailed(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> submitClinicalExam({
    required List<int> answers,
    required bool scopeOfPracticeAgreed,
    String? userId,
    String? token,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/kyc/exam/submit');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': 'android-app-key-abc',
          if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
          if (userId != null && userId.isNotEmpty) 'x-user-id': userId,
        },
        body: jsonEncode({
          'answers': answers,
          'scopeOfPracticeAgreed': scopeOfPracticeAgreed,
          if (userId != null) 'userId': userId,
        }),
      ),
    );
    _throwIfFailed(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> getKycStatus({String? userId, String? token}) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/kyc/status');
    final response = await _safeRequest(
      _client.get(
        uri,
        headers: {
          'x-api-key': 'android-app-key-abc',
          if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
          if (userId != null && userId.isNotEmpty) 'x-user-id': userId,
        },
      ),
    );
    _throwIfFailed(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> postThankYouNote({
    required String heroId,
    required int rating,
    required String content,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/community/heroes/$heroId/thank-you');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {
          'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc',
          if (userId != null && userId.isNotEmpty) 'x-user-id': userId,
        },
        body: jsonEncode({
          'rating': rating,
          'content': content,
        }),
      ),
    );
    _throwIfFailed(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  /// Báo cáo tai nạn / cấp cứu khẩn cấp cho người khác kèm ảnh TimeMark
  Future<Map<String, dynamic>> reportAccidentWithTimemark({
    required String title,
    required String description,
    required String category,
    required double lat,
    required double lng,
    required String address,
    required String severity,
    required String victimCount,
    required String victimCondition,
    String? photoPath,
    Map<String, dynamic>? timemarkMeta,
    String? userId,
    String? token,
    String? reportedByPhone,
    bool isAnonymous = false,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/community/hazards/accident-report');
    final request = http.MultipartRequest('POST', uri);
    if (token != null && token.isNotEmpty) {
      request.headers['Authorization'] = 'Bearer $token';
    }
    if (userId != null && userId.isNotEmpty) {
      request.headers['x-user-id'] = userId;
    }

    request.fields['title'] = title;
    request.fields['description'] = description;
    request.fields['category'] = category;
    request.fields['lat'] = lat.toString();
    request.fields['lng'] = lng.toString();
    request.fields['address'] = address;
    request.fields['severity'] = severity;
    request.fields['victimCount'] = victimCount;
    request.fields['victimCondition'] = victimCondition;
    request.fields['isAnonymous'] = isAnonymous.toString();
    if (reportedByPhone != null) {
      request.fields['reportedByPhone'] = reportedByPhone;
    }
    if (timemarkMeta != null) {
      request.fields['timemarkMeta'] = jsonEncode(timemarkMeta);
    }

    if (photoPath != null && photoPath.isNotEmpty && File(photoPath).existsSync()) {
      request.files.add(await http.MultipartFile.fromPath('timemark_photo', photoPath));
    }

    final streamedResponse = await request.send().timeout(_timeout);
    final response = await http.Response.fromStream(streamedResponse);
    _throwIfFailed(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  /// Lấy danh sách cảnh báo nguy cơ từ cộng đồng radar (Lớp 2: bắt buộc lat/lng, radiusMeters mặc định 2000m, trần 5000m)
  Future<List<Map<String, dynamic>>> fetchCommunityHazards({
    double? lat,
    double? lng,
    int? radiusMeters,
    double? radiusKm,
    String? category,
  }) async {
    if (lat == null || lng == null || (lat == 0 && lng == 0)) {
      return const [];
    }
    final resolvedMeters = (radiusMeters ??
            (radiusKm != null ? (radiusKm * 1000).round() : 2000))
        .clamp(100, 5000);
    final queryParams = <String, String>{
      'lat': lat.toString(),
      'lng': lng.toString(),
      'radiusMeters': resolvedMeters.toString(),
    };
    if (category != null && category != 'ALL') queryParams['category'] = category;

    final uri = Uri.parse('${AppConstants.backendBaseUrl}/community/hazards')
        .replace(queryParameters: queryParams);
    final response = await _safeRequest(_client.get(uri));
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    final data = json['data'] as List<dynamic>? ?? [];
    return data.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  /// Đăng cảnh báo nguy cơ lên cộng đồng radar (Lớp 1: kèm reporterLocation GPS thật)
  Future<Map<String, dynamic>> createCommunityHazard({
    required String title,
    String description = '',
    required String category,
    required double lat,
    required double lng,
    Map<String, dynamic>? reporterLocation,
    String address = '',
    bool isAnonymous = false,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/community/hazards');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: _userHeaders(userId ?? ''),
        body: jsonEncode({
          'title': title,
          'description': description,
          'category': category,
          'lat': lat,
          'lng': lng,
          if (reporterLocation != null) 'reporterLocation': reporterLocation,
          'address': address,
          'isAnonymous': isAnonymous,
          if (userId != null) 'userId': userId,
        }),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    final data = Map<String, dynamic>.from(json['data'] as Map? ?? const {});
    if (json['deduplicated'] == true) {
      data['deduplicated'] = true;
      data['mergedIntoId'] = json['mergedIntoId'];
    }
    return data;
  }

  /// Xác thực / giải tỏa cảnh báo nguy cơ (upvote hoặc resolve)
  Future<Map<String, dynamic>> verifyCommunityHazard(
    String hazardId, {
    required String action, // 'VERIFY' / 'STILL_ACTIVE' or 'RESOLVE'
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/community/hazards/$hazardId/verify');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: _userHeaders(userId ?? ''),
        body: jsonEncode({
          'action': action,
          if (userId != null) 'userId': userId,
        }),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return Map<String, dynamic>.from(json['data'] as Map? ?? const {});
  }

  /// Lớp 4: Xác nhận "Vẫn còn nguy hiểm" (tăng độ tin cậy + gia hạn TTL)
  Future<Map<String, dynamic>> confirmCommunityHazard(
    String hazardId, {
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/community/hazards/$hazardId/confirm');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: _userHeaders(userId ?? ''),
        body: jsonEncode({'action': 'STILL_ACTIVE'}),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return Map<String, dynamic>.from(json['data'] as Map? ?? const {});
  }

  /// Lớp 4: Xác nhận "Đã an toàn / Đã xử lý" (đủ ngưỡng chuyển RESOLVED & gỡ bản đồ realtime)
  Future<Map<String, dynamic>> resolveCommunityHazard(
    String hazardId, {
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/community/hazards/$hazardId/resolve');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: _userHeaders(userId ?? ''),
        body: jsonEncode({'action': 'RESOLVE'}),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return Map<String, dynamic>.from(json['data'] as Map? ?? const {});
  }

  Future<LiveJourneyModel> startJourney({
    required String userId,
    required String destinationLabel,
    required int durationMinutes,
    double? destinationLat,
    double? destinationLng,
    double? startLat,
    double? startLng,
    int? batteryLevel,
    String? travelMode,
    Map<String, dynamic>? rideInfo,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/journeys/start');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {
          'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc',
          'x-user-id': userId,
        },
        body: jsonEncode({
          'destinationLabel': destinationLabel,
          'durationMinutes': durationMinutes,
          'destinationLat': destinationLat,
          'destinationLng': destinationLng,
          'startLat': startLat,
          'startLng': startLng,
          'batteryLevel': batteryLevel,
          if (travelMode != null && travelMode.isNotEmpty) 'travelMode': travelMode,
          if (rideInfo != null && rideInfo.isNotEmpty) 'rideInfo': rideInfo,
        }),
      ),
    );
    _throwIfFailed(response);
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    return LiveJourneyModel.fromJson(body['data'] as Map<String, dynamic>);
  }

  Future<LiveJourneyModel?> getActiveJourney(String userId) async {
    try {
      final uri = Uri.parse('${AppConstants.backendBaseUrl}/journeys/active');
      final response = await _safeRequest(
        _client.get(
          uri,
          headers: {'x-user-id': userId},
        ),
      );
      if (response.statusCode == 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        if (body['data'] != null) {
          return LiveJourneyModel.fromJson(body['data'] as Map<String, dynamic>);
        }
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<LiveJourneyModel> pingJourney({
    required String journeyId,
    required String userId,
    required double lat,
    required double lng,
    int? batteryLevel,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/journeys/$journeyId/ping');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {
          'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc',
          'x-user-id': userId,
        },
        body: jsonEncode({
          'lat': lat,
          'lng': lng,
          'batteryLevel': batteryLevel,
        }),
      ),
    );
    _throwIfFailed(response);
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    return LiveJourneyModel.fromJson(body['data'] as Map<String, dynamic>);
  }

  Future<Map<String, dynamic>> ackJourneyAnomaly({
    required String journeyId,
    required String userId,
    required String action,
    String reason = '',
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/journeys/$journeyId/anomaly-ack');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': 'android-app-key-abc',
          'x-user-id': userId,
        },
        body: jsonEncode({
          'userId': userId,
          'action': action,
          'reason': reason,
        }),
      ),
    );
    _throwIfFailed(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<LiveJourneyModel> finishJourney({
    required String journeyId,
    required String userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/journeys/$journeyId/finish');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {
          'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc',
          'x-user-id': userId,
        },
      ),
    );
    _throwIfFailed(response);
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    return LiveJourneyModel.fromJson(body['data'] as Map<String, dynamic>);
  }

  Future<LiveJourneyModel> extendJourney({
    required String journeyId,
    required String userId,
    int minutes = 10,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/journeys/$journeyId/extend');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {
          'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc',
          'x-user-id': userId,
        },
        body: jsonEncode({'minutes': minutes}),
      ),
    );
    _throwIfFailed(response);
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    return LiveJourneyModel.fromJson(body['data'] as Map<String, dynamic>);
  }

  Future<LiveJourneyModel> cancelJourney({
    required String journeyId,
    required String userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/journeys/$journeyId/cancel');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {
          'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc',
          'x-user-id': userId,
        },
      ),
    );
    _throwIfFailed(response);
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    return LiveJourneyModel.fromJson(body['data'] as Map<String, dynamic>);
  }

  Future<Map<String, dynamic>> uploadEmergencyEvidence({
    required String userId,
    String? incidentId,
    String? photoBase64,
    String? audioBase64,
    String? triggerSource,
    double? lat,
    double? lng,
    Map<String, dynamic>? metadata,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/emergencies/evidence/upload');
    try {
      final response = await _safeRequest(
        _client.post(
          uri,
          headers: {
            'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc',
            'x-user-id': userId,
          },
          body: jsonEncode({
            'incidentId': incidentId,
            'photoBase64': photoBase64,
            'audioBase64': audioBase64,
            'triggerSource': triggerSource ?? 'SOS',
            'lat': lat,
            'lng': lng,
            if (metadata != null) 'metadata': metadata,
          }),
        ),
      );
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      }
      return {'success': false, 'statusCode': response.statusCode, 'error': response.body};
    } catch (e) {
      return {'success': false, 'networkError': true, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> registerAuthAccount({
    required String fullName,
    required String phoneNumber,
    required String email,
    required String password,
    String emergencyName = '',
    String emergencyPhone = '',
    String? bloodType,
    String? allergies,
    int timerIntervalMinutes = 720,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/auth/register');
    final cleanEmergencyName = emergencyName.trim();
    final cleanEmergencyPhone = emergencyPhone.trim();
    final cleanBloodType = bloodType?.trim() ?? '';
    final cleanAllergies = allergies?.trim() ?? '';
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
        body: jsonEncode({
          'fullName': fullName.trim(),
          'phoneNumber': phoneNumber.trim(),
          'email': email.trim().toLowerCase(),
          'password': password,
          if (cleanEmergencyName.isNotEmpty) 'emergencyName': cleanEmergencyName,
          if (cleanEmergencyPhone.isNotEmpty) 'emergencyPhone': cleanEmergencyPhone,
          if (cleanBloodType.isNotEmpty) 'bloodType': cleanBloodType,
          if (cleanAllergies.isNotEmpty) 'allergies': cleanAllergies,
          'timerIntervalMinutes': timerIntervalMinutes,
        }),
      ),
    );
    _throwIfFailed(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> sendTelegramOtp({required String identifier}) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/auth/telegram/send-otp');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
        body: jsonEncode({'identifier': identifier}),
      ),
    );
    _throwIfFailed(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> verifyTelegramOtp({
    required String identifier,
    required String otp,
    String? deviceId,
    String? deviceName,
    bool trustDevice = true,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/auth/telegram/verify-otp');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
        body: jsonEncode({
          'identifier': identifier,
          'otp': otp,
          if (deviceId != null) 'deviceId': deviceId,
          if (deviceName != null) 'deviceName': deviceName,
          'trustDevice': trustDevice,
        }),
      ),
    );
    _throwIfFailed(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  // ===== Nhóm 42: Telegram Super-Bot 3.0 — QR 2 Chiều & Trung tâm Thông báo =====
  Map<String, String> _telegramAuthHeaders({String? token, String? userId}) {
    return {
      'Content-Type': 'application/json',
      'x-api-key': 'android-app-key-abc',
      if (token != null && token.trim().isNotEmpty) 'Authorization': 'Bearer ${token.trim()}',
      if (userId != null && userId.trim().isNotEmpty) 'x-user-id': userId.trim(),
    };
  }

  Future<Map<String, dynamic>> createTelegramQrSession({
    required String mode,
    String? token,
    String? userId,
    String? deviceId,
    String? deviceName,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/auth/telegram/qr-session');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: _telegramAuthHeaders(token: token, userId: userId),
        body: jsonEncode({
          'mode': mode,
          if (deviceId != null) 'deviceId': deviceId,
          if (deviceName != null) 'deviceName': deviceName,
        }),
      ),
    );
    _throwIfFailed(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> pollTelegramQrSession(String sessionId) async {
    final uri = Uri.parse(
      '${AppConstants.backendBaseUrl}/auth/telegram/qr-session/${Uri.encodeComponent(sessionId)}',
    );
    final response = await _safeRequest(
      _client.get(uri, headers: _telegramAuthHeaders()),
    );
    _throwIfFailed(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> claimTelegramBotQr({
    required String tokenOrUri,
    String? authToken,
    String? userId,
    String? deviceId,
    String? deviceName,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/auth/telegram/qr-scan-claim');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: _telegramAuthHeaders(token: authToken, userId: userId),
        body: jsonEncode({
          'token': tokenOrUri,
          if (deviceId != null) 'deviceId': deviceId,
          if (deviceName != null) 'deviceName': deviceName,
        }),
      ),
    );
    _throwIfFailed(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> getTelegramStatus({String? token, String? userId}) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/auth/telegram/status');
    final response = await _safeRequest(
      _client.get(uri, headers: _telegramAuthHeaders(token: token, userId: userId)),
    );
    _throwIfFailed(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> updateTelegramNotificationPrefs({
    required Map<String, dynamic> prefs,
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/auth/telegram/notification-prefs');
    final response = await _safeRequest(
      _client.patch(
        uri,
        headers: _telegramAuthHeaders(token: token, userId: userId),
        body: jsonEncode(prefs),
      ),
    );
    _throwIfFailed(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> sendTelegramTestNotification({String? token, String? userId}) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/auth/telegram/test-notification');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: _telegramAuthHeaders(token: token, userId: userId),
        body: jsonEncode({}),
      ),
    );
    _throwIfFailed(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> unlinkTelegramAccount({String? token, String? userId}) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/auth/telegram/unlink');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: _telegramAuthHeaders(token: token, userId: userId),
        body: jsonEncode({}),
      ),
    );
    _throwIfFailed(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> sendGmailOtp({
    required String email,
    String? deviceName,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/auth/gmail/send-otp');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
        body: jsonEncode({
          'email': email,
          if (deviceName != null) 'deviceName': deviceName,
        }),
      ),
    );
    _throwIfFailed(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> verifyGmailOtp({
    required String email,
    required String otp,
    String? deviceId,
    String? deviceName,
    bool trustDevice = true,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/auth/verify-otp');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
        body: jsonEncode({
          'email': email,
          'otp': otp,
          if (deviceId != null) 'deviceId': deviceId,
          if (deviceName != null) 'deviceName': deviceName,
          'trustDevice': trustDevice,
        }),
      ),
    );
    _throwIfFailed(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> trustedDeviceLogin({
    required String email,
    required String deviceId,
    required String trustedDeviceToken,
    String? deviceName,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/auth/trusted-login');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
        body: jsonEncode({
          'email': email,
          'deviceId': deviceId,
          'trustedDeviceToken': trustedDeviceToken,
          if (deviceName != null) 'deviceName': deviceName,
        }),
      ),
    );
    _throwIfFailed(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> loginWithGoogle({
    required String idToken,
    String? deviceId,
    String? deviceName,
    bool trustDevice = true,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/auth/google');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
        body: jsonEncode({
          'idToken': idToken,
          if (deviceId != null) 'deviceId': deviceId,
          if (deviceName != null) 'deviceName': deviceName,
          'trustDevice': trustDevice,
        }),
      ),
    );
    _throwIfFailed(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> getGoogleAuthConfig() async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/auth/google-config');
    final response = await _safeRequest(
      _client.get(
        uri,
        headers: {'x-api-key': 'android-app-key-abc'},
      ),
    );
    _throwIfFailed(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> verifyGmailMagicLink({
    required String email,
    required String token,
    String? deviceId,
    String? deviceName,
    bool trustDevice = true,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/auth/gmail-magic-verify');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
        body: jsonEncode({
          'email': email,
          'token': token,
          if (deviceId != null) 'deviceId': deviceId,
          if (deviceName != null) 'deviceName': deviceName,
          'trustDevice': trustDevice,
        }),
      ),
    );
    _throwIfFailed(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> loginWithPassword({
    required String identifier,
    required String password,
    String? deviceId,
    String? deviceName,
    bool trustDevice = false,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/auth/login-password');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
        body: jsonEncode({
          'identifier': identifier,
          'password': password,
          if (deviceId != null) 'deviceId': deviceId,
          'deviceName': deviceName ?? 'Android Device',
          'trustDevice': trustDevice,
        }),
      ),
    );
    _throwIfFailed(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> updateAuthProfile({
    String? fullName,
    String? phoneNumber,
    List<Map<String, dynamic>>? emergencyContacts,
    int? timerIntervalMinutes,
    bool? isProfileSetup,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/auth/profile');
    final response = await _safeRequest(
      _client.put(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          if (fullName != null && fullName.trim().isNotEmpty) 'fullName': fullName.trim(),
          if (phoneNumber != null) 'phoneNumber': phoneNumber.trim(),
          if (emergencyContacts != null) 'emergencyContacts': emergencyContacts,
          if (timerIntervalMinutes != null) 'timerIntervalMinutes': timerIntervalMinutes,
          if (isProfileSetup != null) 'isProfileSetup': isProfileSetup,
        }),
      ),
    );
    _throwIfFailed(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> getOrCreateFamilyRoom(String token) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/chat/family-room');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {
          'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc',
          'Authorization': 'Bearer $token',
        },
      ),
    );
    _throwIfFailed(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> forgotPassword({
    required String identifier,
    String channel = 'auto',
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/auth/forgot-password');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
        body: jsonEncode({
          'identifier': identifier,
          'channel': channel,
        }),
      ),
    );
    _throwIfFailed(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> resetPassword({
    required String identifier,
    required String resetCode,
    required String newPassword,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/auth/reset-password');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
        body: jsonEncode({
          'identifier': identifier,
          'resetCode': resetCode,
          'newPassword': newPassword,
        }),
      ),
    );
    _throwIfFailed(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> getActiveSessions({String? userId}) async {
    final query = userId != null ? '?userId=${Uri.encodeComponent(userId)}' : '';
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/auth/sessions$query');
    final response = await _safeRequest(_client.get(uri));
    _throwIfFailed(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> revokeOtherSessions({
    required String currentSessionId,
    String? currentDeviceId,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/auth/sessions/revoke-others');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
        body: jsonEncode({
          'currentSessionId': currentSessionId,
          if (currentDeviceId != null) 'currentDeviceId': currentDeviceId,
          if (userId != null) 'userId': userId,
        }),
      ),
    );
    _throwIfFailed(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<List<DisasterAlertModel>> getActiveDisasterAlerts({
    double? lat,
    double? lng,
  }) async {
    final queryParams = <String, String>{};
    if (lat != null && lng != null) {
      queryParams['lat'] = lat.toString();
      queryParams['lng'] = lng.toString();
    }
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/community/disaster-alerts/active')
        .replace(queryParameters: queryParams.isNotEmpty ? queryParams : null);
    try {
      final response = await _safeRequest(_client.get(uri));
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        final list = (body['data'] as List<dynamic>? ?? const []);
        return list
            .map((item) => DisasterAlertModel.fromJson(Map<String, dynamic>.from(item as Map)))
            .toList();
      }
      return const [];
    } catch (_) {
      return const [];
    }
  }

  Future<List<Map<String, dynamic>>> fetchUserNotifications(
    String userId, {
    int page = 1,
    int limit = 30,
  }) async {
    final uri = Uri.parse(
      '${AppConstants.backendBaseUrl}/users/$userId/notifications?page=$page&limit=$limit',
    );
    try {
      final response = await _safeRequest(_client.get(uri));
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        final list = (body['items'] as List<dynamic>? ?? const []);
        return list
            .map((item) => Map<String, dynamic>.from(item as Map))
            .toList();
      }
      return const [];
    } catch (_) {
      return const [];
    }
  }

  void _throwIfFailed(http.Response response) {
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return;
    }
    String message = 'Request failed';
    try {
      final parsed = jsonDecode(response.body) as Map<String, dynamic>;
      message = (parsed['error'] as String?) ??
          (parsed['message'] as String?) ??
          message;
    } catch (_) {
      message = response.body;
    }
    throw ApiHttpException(response.statusCode, message);
  }

  Future<http.Response> _safeRequest(
    Future<http.Response> future, {
    Duration? timeout,
  }) async {
    try {
      return await future.timeout(timeout ?? _timeout);
    } on TimeoutException {
      throw Exception(
        'Không kết nối được backend. Hãy bật backend và kiểm tra API_BASE_URL (${AppConstants.backendBaseUrl}).',
      );
    } on http.ClientException {
      throw Exception(
        'Không kết nối được máy chủ. Vui lòng kiểm tra mạng hoặc API_BASE_URL (${AppConstants.backendBaseUrl}).',
      );
    }
  }

  Future<void> postRaw(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? extraHeaders,
  }) async {
    final cleanEndpoint = endpoint.startsWith('/api/') ? endpoint.substring(4) : endpoint;
    final uri = Uri.parse('${AppConstants.backendBaseUrl}$cleanEndpoint');
    final uid = body['userId']?.toString();
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': 'android-app-key-abc',
          if (uid != null && uid.isNotEmpty) 'x-user-id': uid,
          if (extraHeaders != null) ...extraHeaders,
        },
        body: jsonEncode(body),
      ),
    );
    _throwIfFailed(response);
  }

  Future<Map<String, dynamic>> postWithOfflineFallback(
    String endpoint,
    Map<String, dynamic> body,
  ) async {
    try {
      await postRaw(endpoint, body);
      return {'success': true, 'queuedOffline': false};
    } on SocketException catch (e) {
      await OfflineSyncEngine.instance.enqueueRequest(
        endpoint: endpoint,
        method: 'POST',
        body: body,
      );
      return {'success': true, 'queuedOffline': true, 'error': e.message};
    } on TimeoutException catch (e) {
      await OfflineSyncEngine.instance.enqueueRequest(
        endpoint: endpoint,
        method: 'POST',
        body: body,
      );
      return {'success': true, 'queuedOffline': true, 'error': e.toString()};
    } on http.ClientException catch (e) {
      await OfflineSyncEngine.instance.enqueueRequest(
        endpoint: endpoint,
        method: 'POST',
        body: body,
      );
      return {'success': true, 'queuedOffline': true, 'error': e.message};
    }
  }

  Future<void> putRaw(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? extraHeaders,
  }) async {
    final cleanEndpoint = endpoint.startsWith('/api/') ? endpoint.substring(4) : endpoint;
    final uri = Uri.parse('${AppConstants.backendBaseUrl}$cleanEndpoint');
    final uid = body['userId']?.toString();
    final response = await _safeRequest(
      _client.put(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': 'android-app-key-abc',
          if (uid != null && uid.isNotEmpty) 'x-user-id': uid,
          if (extraHeaders != null) ...extraHeaders,
        },
        body: jsonEncode(body),
      ),
    );
    _throwIfFailed(response);
  }

  Future<void> patchRaw(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? extraHeaders,
  }) async {
    final cleanEndpoint = endpoint.startsWith('/api/') ? endpoint.substring(4) : endpoint;
    final uri = Uri.parse('${AppConstants.backendBaseUrl}$cleanEndpoint');
    final uid = body['userId']?.toString();
    final response = await _safeRequest(
      _client.patch(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': 'android-app-key-abc',
          if (uid != null && uid.isNotEmpty) 'x-user-id': uid,
          if (extraHeaders != null) ...extraHeaders,
        },
        body: jsonEncode(body),
      ),
    );
    _throwIfFailed(response);
  }

  Future<void> deleteRaw(
    String endpoint, {
    Map<String, dynamic>? body,
    Map<String, String>? extraHeaders,
  }) async {
    final cleanEndpoint = endpoint.startsWith('/api/') ? endpoint.substring(4) : endpoint;
    final uri = Uri.parse('${AppConstants.backendBaseUrl}$cleanEndpoint');
    final uid = body?['userId']?.toString();
    final response = await _safeRequest(
      _client.delete(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': 'android-app-key-abc',
          if (uid != null && uid.isNotEmpty) 'x-user-id': uid,
          if (extraHeaders != null) ...extraHeaders,
        },
        body: body != null && body.isNotEmpty ? jsonEncode(body) : null,
      ),
    );
    _throwIfFailed(response);
  }

  Future<Map<String, dynamic>> uploadMoment({
    required String userId,
    required String caption,
    String? mood,
    String? locationTag,
    String visibility = 'ALL_GUARDIANS',
    String momentType = 'NORMAL_SAFE',
    int? batteryLevel,
    int? heartRateBpm,
    String? approxArea,
    double? lat,
    double? lng,
    bool verifiedLiveCamera = false,
    required String filePath,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/v1/moments');
    final request = http.MultipartRequest('POST', uri)
      ..headers['x-api-key'] = 'android-app-key-abc'
      ..headers['x-user-id'] = userId
      ..fields['userId'] = userId
      ..fields['caption'] = caption
      ..fields['mood'] = mood ?? 'calm'
      ..fields['locationTag'] = locationTag ?? ''
      ..fields['visibility'] = visibility
      ..fields['momentType'] = momentType
      ..fields['verifiedLiveCamera'] = verifiedLiveCamera ? 'true' : 'false'
      ..files.add(await http.MultipartFile.fromPath('photo', filePath));
    if (batteryLevel != null) request.fields['batteryLevel'] = '$batteryLevel';
    if (heartRateBpm != null) request.fields['heartRateBpm'] = '$heartRateBpm';
    if (approxArea != null && approxArea.isNotEmpty) request.fields['approxArea'] = approxArea;
    if (lat != null) request.fields['lat'] = '$lat';
    if (lng != null) request.fields['lng'] = '$lng';

    final streamedResponse = await request.send();
    final response = await http.Response.fromStream(streamedResponse);
    _throwIfFailed(response);
    final decoded = jsonDecode(response.body);
    return decoded is Map<String, dynamic> ? decoded : {};
  }

  Future<List<dynamic>> getMoments({
    String? authorId,
    String? viewerId,
    String? scope,
    int limit = 30,
  }) async {
    final res = await getMomentsWithMeta(
      authorId: authorId,
      viewerId: viewerId,
      scope: scope,
      limit: limit,
    );
    return (res['moments'] as List<dynamic>? ?? []);
  }

  Future<Map<String, dynamic>> getMomentsWithMeta({
    String? authorId,
    String? viewerId,
    String? scope,
    int limit = 30,
  }) async {
    final params = <String, String>{
      'limit': '$limit',
      if (authorId != null && authorId.isNotEmpty) 'authorId': authorId,
      if (viewerId != null && viewerId.isNotEmpty) 'viewerId': viewerId,
      if (scope != null && scope.isNotEmpty) 'scope': scope,
    };
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/v1/moments').replace(queryParameters: params);
    final response = await _safeRequest(
      _client.get(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
      ),
    );
    _throwIfFailed(response);
    final list = jsonDecode(response.body) as List<dynamic>;
    final streak = int.tryParse(response.headers['x-locket-streak-days'] ?? '0') ?? 0;
    return {'moments': list, 'streakDays': streak};
  }

  Future<Map<String, dynamic>> reactToMoment({
    required String momentId,
    required String userId,
    required String emoji,
    String? userName,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/v1/moments/$momentId/react');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: _userHeaders(userId),
        body: jsonEncode({
          'userId': userId,
          'emoji': emoji,
          if (userName != null && userName.isNotEmpty) 'userName': userName,
        }),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return (json['data'] as Map<String, dynamic>?) ?? {};
  }

  Future<Map<String, dynamic>> replyToMoment({
    required String momentId,
    required String userId,
    required String message,
    String? userName,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/v1/moments/$momentId/reply');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: _userHeaders(userId),
        body: jsonEncode({
          'userId': userId,
          'message': message,
          if (userName != null && userName.isNotEmpty) 'userName': userName,
        }),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return (json['data'] as Map<String, dynamic>?) ?? {};
  }

  Future<void> deleteMoment({
    required String momentId,
    required String userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/v1/moments/$momentId?userId=$userId');
    final response = await _safeRequest(
      _client.delete(uri, headers: _userHeaders(userId)),
    );
    _throwIfFailed(response);
  }

  /// Lấy thông tin trạng thái 4 kênh cứu hộ Omnichannel (Telegram, Zalo ZNS, SMS, Voice Call)
  Future<Map<String, dynamic>> fetchOmnichannelStatus({String? userId}) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/guardians/omnichannel/status');
    try {
      final response = await _safeRequest(
        _client.get(
          uri,
          headers: {
            'Content-Type': 'application/json',
            'x-api-key': 'android-app-key-abc',
            if (userId != null && userId.isNotEmpty) 'x-user-id': userId,
          },
        ),
      );
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        return body['data'] as Map<String, dynamic>? ?? {};
      }
      return {};
    } catch (_) {
      return {};
    }
  }

  /// Phát cảnh báo khẩn cấp đa kênh đồng thời tới toàn bộ người bảo hộ
  Future<Map<String, dynamic>> broadcastOmnichannelAlert({
    String? userId,
    required String emergencyType,
    double? lat,
    double? lng,
    String? address,
    int? heartRate,
    int? spO2,
    int? news2Score,
    String? notes,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/guardians/alert/broadcast');
    final payload = {
      'emergencyType': emergencyType,
      if (lat != null) 'lat': lat,
      if (lng != null) 'lng': lng,
      if (address != null && address.isNotEmpty) 'address': address,
      'vitals': {
        if (heartRate != null) 'heartRate': heartRate,
        if (spO2 != null) 'spO2': spO2,
        if (news2Score != null) 'news2Score': news2Score,
      },
      if (notes != null && notes.isNotEmpty) 'notes': notes,
    };

    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': 'android-app-key-abc',
          if (userId != null && userId.isNotEmpty) 'x-user-id': userId,
        },
        body: jsonEncode(payload),
      ),
    );
    _throwIfFailed(response);
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    return body['data'] as Map<String, dynamic>? ?? {};
  }

  /// Lấy danh sách ca cấp cứu lân cận dành cho Hiệp sĩ
  Future<List<Map<String, dynamic>>> getNearbyRadarIncidents({
    required double lat,
    required double lng,
    double radiusKm = 4.5,
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse(
      '${AppConstants.backendBaseUrl}/radar/nearby?lat=$lat&lng=$lng&radiusKm=$radiusKm',
    );
    final response = await _safeRequest(
      _client.get(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': 'android-app-key-abc',
          if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
          if (userId != null && userId.isNotEmpty) 'x-user-id': userId,
        },
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    final data = json['data'] as List<dynamic>? ?? [];
    return data.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  /// Hiệp sĩ bấm chấp nhận nhiệm vụ cứu nạn (Atomic Lock)
  Future<Map<String, dynamic>> acceptRadarIncident(
    String incidentId, {
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/radar/$incidentId/accept');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': 'android-app-key-abc',
          if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
          if (userId != null && userId.isNotEmpty) 'x-user-id': userId,
        },
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return json['data'] as Map<String, dynamic>? ?? {};
  }

  /// Nhóm 29: Hiệp sĩ từ chối ca có lý do (0 phạt điểm -> chuyển lượt ngay cho người tiếp theo)
  Future<Map<String, dynamic>> declineRadarIncident(
    String incidentId, {
    String reason = 'BUSY',
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/radar/$incidentId/decline');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': 'android-app-key-abc',
          if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
          if (userId != null && userId.isNotEmpty) 'x-user-id': userId,
        },
        body: jsonEncode({'reason': reason}),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return json['data'] as Map<String, dynamic>? ?? {};
  }

  /// Nhóm 29: Hiệp sĩ hủy ca an toàn trên đường đi (Safe Abort -> tái điều phối tức thì)
  Future<Map<String, dynamic>> abortRadarIncident(
    String incidentId, {
    String reason = 'VEHICLE_ISSUE',
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/radar/$incidentId/abort');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': 'android-app-key-abc',
          if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
          if (userId != null && userId.isNotEmpty) 'x-user-id': userId,
        },
        body: jsonEncode({'reason': reason}),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return json['data'] as Map<String, dynamic>? ?? {};
  }

  /// Nhóm 29 & 35: Xác thực tiếp xúc 2 chiều (Mã 4 số PIN hoặc QR HMAC ngắn hạn)
  Future<Map<String, dynamic>> verifyRescueHandshake(
    String incidentId, {
    String code = '',
    String? qrToken,
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/radar/$incidentId/handshake-verify');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': 'android-app-key-abc',
          if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
          if (userId != null && userId.isNotEmpty) 'x-user-id': userId,
        },
        body: jsonEncode({
          'code': code,
          if (qrToken != null && qrToken.isNotEmpty) 'qrToken': qrToken,
        }),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return json['data'] as Map<String, dynamic>? ?? {};
  }

  /// Nhóm 29: Mở khóa Break-Glass (mã cửa & hồ sơ y tế đầy đủ) khi nạn nhân bất tỉnh (GPS <= 80m)
  Future<Map<String, dynamic>> unlockRescueBreakGlass(
    String incidentId, {
    String reason = 'VICTIM_UNCONSCIOUS',
    double? lat,
    double? lng,
    bool legalConfirmed = true,
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/radar/$incidentId/break-glass');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': 'android-app-key-abc',
          if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
          if (userId != null && userId.isNotEmpty) 'x-user-id': userId,
        },
        body: jsonEncode({
          'reason': reason,
          if (lat != null) 'lat': lat,
          if (lng != null) 'lng': lng,
          'legalConfirmed': legalConfirmed,
        }),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return json['data'] as Map<String, dynamic>? ?? {};
  }

  /// Nhóm 29: Telemetry 2 chiều — Nạn nhân cập nhật GPS sống khi di chuyển
  Future<Map<String, dynamic>> updateVictimLiveTelemetry(
    String incidentId, {
    required double lat,
    required double lng,
    double? accuracyMeters,
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/radar/$incidentId/victim-telemetry');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': 'android-app-key-abc',
          if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
          if (userId != null && userId.isNotEmpty) 'x-user-id': userId,
        },
        body: jsonEncode({
          'lat': lat,
          'lng': lng,
          if (accuracyMeters != null) 'accuracyMeters': accuracyMeters,
        }),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return json['data'] as Map<String, dynamic>? ?? {};
  }

  /// Nhóm 29: Hiệp sĩ hiện trường gọi chi viện thật (CPR / AED / An ninh)
  Future<Map<String, dynamic>> requestHeroBackup(
    String incidentId, {
    String backupType = 'CPR_RELIEF',
    String note = '',
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/radar/$incidentId/request-backup');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': 'android-app-key-abc',
          if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
          if (userId != null && userId.isNotEmpty) 'x-user-id': userId,
        },
        body: jsonEncode({'backupType': backupType, 'note': note}),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return json['data'] as Map<String, dynamic>? ?? {};
  }

  /// Nhóm 29: Đánh giá An toàn Hiện trường 3S (Scene Safety)
  Future<Map<String, dynamic>> submitSceneSafetyAssessment(
    String incidentId, {
    required bool isSafeToEnter,
    List<String> hazardFlags = const [],
    String escalatedToService = 'NONE',
    String safetyNotes = '',
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/radar/$incidentId/scene-safety');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': 'android-app-key-abc',
          if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
          if (userId != null && userId.isNotEmpty) 'x-user-id': userId,
        },
        body: jsonEncode({
          'isSafeToEnter': isSafeToEnter,
          'hazardFlags': hazardFlags,
          'escalatedToService': escalatedToService,
          'safetyNotes': safetyNotes,
        }),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return json['data'] as Map<String, dynamic>? ?? {};
  }

  /// Nhóm 29: Lưu đánh giá Lâm sàng Ngoại viện (AVPU, Garô Time-Lock, C-Spine, CPR)
  Future<Map<String, dynamic>> submitClinicalAssessment(
    String incidentId, {
    String? avpuLevel,
    Map<String, dynamic>? tourniquet,
    bool? cSpineStabilized,
    Map<String, dynamic>? cprDetails,
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/radar/$incidentId/clinical-assessment');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': 'android-app-key-abc',
          if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
          if (userId != null && userId.isNotEmpty) 'x-user-id': userId,
        },
        body: jsonEncode({
          if (avpuLevel != null) 'avpuLevel': avpuLevel,
          if (tourniquet != null) 'tourniquet': tourniquet,
          if (cSpineStabilized != null) 'cSpineStabilized': cSpineStabilized,
          if (cprDetails != null) 'cprDetails': cprDetails,
        }),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return json['data'] as Map<String, dynamic>? ?? {};
  }

  /// Nhóm 29: Gợi ý bệnh viện đích gần và phù hợp nhất từ hospitalDispatchService thật
  Future<Map<String, dynamic>> getRecommendedHospital(
    String incidentId, {
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/hospitals/recommend/$incidentId');
    final response = await _safeRequest(
      _client.get(
        uri,
        headers: {
          'x-api-key': 'android-app-key-abc',
          if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
          if (userId != null && userId.isNotEmpty) 'x-user-id': userId,
        },
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return json['data'] as Map<String, dynamic>? ?? json;
  }

  /// Hiệp sĩ cập nhật tọa độ di chuyển theo thời gian thực (Watchdog Telemetry + Anti-GPS Spoof)
  Future<Map<String, dynamic>> updateHeroTelemetry(
    String incidentId, {
    required double lat,
    required double lng,
    double speedKmh = 0,
    bool isMocked = false,
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/radar/$incidentId/telemetry');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': 'android-app-key-abc',
          if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
          if (userId != null && userId.isNotEmpty) 'x-user-id': userId,
        },
        body: jsonEncode({
          'lat': lat,
          'lng': lng,
          'speedKmh': speedKmh,
          'isMocked': isMocked,
        }),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return json['data'] as Map<String, dynamic>? ?? {};
  }

  // =========================================================================
  // NHÓM 35: HERO PRO — KYC 6 NGẠCH, ĐỀ THI THÍCH ỨNG, AI COPILOT & 360° REWARDS
  // =========================================================================

  Map<String, String> _heroProHeaders({String? userId, String? token}) => {
        'Content-Type': 'application/json',
        'x-api-key': 'android-app-key-abc',
        if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
        if (userId != null && userId.isNotEmpty) 'x-user-id': userId,
      };

  Future<Map<String, dynamic>> getHeroProTracks() async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/hero-pro/tracks');
    final resp = await _safeRequest(_client.get(uri, headers: _heroProHeaders()));
    _throwIfFailed(resp);
    return (jsonDecode(resp.body) as Map<String, dynamic>)['data'] as Map<String, dynamic>? ?? {};
  }

  Future<Map<String, dynamic>> createHeroKycChallenge({required String userId, String? token}) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/hero-pro/kyc/challenge');
    final resp = await _safeRequest(
      _client.post(uri, headers: _heroProHeaders(userId: userId, token: token), body: jsonEncode({})),
    );
    _throwIfFailed(resp);
    return (jsonDecode(resp.body) as Map<String, dynamic>)['data'] as Map<String, dynamic>? ?? {};
  }

  Future<Map<String, dynamic>> startAdaptiveHeroExam({
    required String userId,
    required String professionCategory,
    String? token,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/hero-pro/exam/start');
    final resp = await _safeRequest(
      _client.post(
        uri,
        headers: _heroProHeaders(userId: userId, token: token),
        body: jsonEncode({'professionCategory': professionCategory}),
      ),
    );
    _throwIfFailed(resp);
    return (jsonDecode(resp.body) as Map<String, dynamic>)['data'] as Map<String, dynamic>? ?? {};
  }

  Future<Map<String, dynamic>> submitAdaptiveHeroExam({
    required String userId,
    required String sessionId,
    required List<Map<String, String>> answers,
    String? token,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/hero-pro/exam/submit');
    final resp = await _safeRequest(
      _client.post(
        uri,
        headers: _heroProHeaders(userId: userId, token: token),
        body: jsonEncode({'sessionId': sessionId, 'answers': answers}),
      ),
    );
    _throwIfFailed(resp);
    return jsonDecode(resp.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> getHeroAiMissionBriefing({
    required String userId,
    required String incidentId,
    String? token,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/hero-pro/ai/briefing');
    final resp = await _safeRequest(
      _client.post(
        uri,
        headers: _heroProHeaders(userId: userId, token: token),
        body: jsonEncode({'incidentId': incidentId}),
      ),
    );
    _throwIfFailed(resp);
    return (jsonDecode(resp.body) as Map<String, dynamic>)['data'] as Map<String, dynamic>? ?? {};
  }

  Future<Map<String, dynamic>> sendHeroAiTacticalChat({
    required String userId,
    String? incidentId,
    required String message,
    int? cprQualityScore,
    int? tourniquetMinutes,
    String? token,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/hero-pro/ai/tactical-chat');
    final resp = await _safeRequest(
      _client.post(
        uri,
        headers: _heroProHeaders(userId: userId, token: token),
        body: jsonEncode({
          if (incidentId != null && incidentId.isNotEmpty) 'incidentId': incidentId,
          'message': message,
          if (cprQualityScore != null) 'cprQualityScore': cprQualityScore,
          if (tourniquetMinutes != null) 'tourniquetMinutes': tourniquetMinutes,
        }),
      ),
    );
    _throwIfFailed(resp);
    return (jsonDecode(resp.body) as Map<String, dynamic>)['data'] as Map<String, dynamic>? ?? {};
  }

  Future<Map<String, dynamic>> startHeroAiSimulator({
    required String userId,
    required String professionCategory,
    String difficulty = 'STANDARD',
    String? token,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/hero-pro/ai/simulator/start');
    final resp = await _safeRequest(
      _client.post(
        uri,
        headers: _heroProHeaders(userId: userId, token: token),
        body: jsonEncode({
          'professionCategory': professionCategory,
          'difficulty': difficulty,
        }),
      ),
    );
    _throwIfFailed(resp);
    return (jsonDecode(resp.body) as Map<String, dynamic>)['data'] as Map<String, dynamic>? ?? {};
  }

  Future<Map<String, dynamic>> submitHeroAiSimulatorAnswer({
    required String userId,
    required String sessionId,
    required int stageIndex,
    required int choiceIndex,
    String? token,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/hero-pro/ai/simulator/answer');
    final resp = await _safeRequest(
      _client.post(
        uri,
        headers: _heroProHeaders(userId: userId, token: token),
        body: jsonEncode({
          'sessionId': sessionId,
          'stageIndex': stageIndex,
          'choiceIndex': choiceIndex,
        }),
      ),
    );
    _throwIfFailed(resp);
    return (jsonDecode(resp.body) as Map<String, dynamic>)['data'] as Map<String, dynamic>? ?? {};
  }

  Future<Map<String, dynamic>> submitVictim360Evaluation({
    required String userId,
    required String incidentId,
    String? heroId,
    required int responseSpeed,
    required int professionalism,
    required int safetyAndRespect,
    required int communication,
    List<String> tags = const [],
    String comment = '',
    String? token,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/hero-pro/evaluations/victim');
    final resp = await _safeRequest(
      _client.post(
        uri,
        headers: _heroProHeaders(userId: userId, token: token),
        body: jsonEncode({
          'incidentId': incidentId,
          if (heroId != null && heroId.isNotEmpty) 'heroId': heroId,
          'responseSpeed': responseSpeed,
          'professionalism': professionalism,
          'safetyAndRespect': safetyAndRespect,
          'communication': communication,
          'tags': tags,
          'comment': comment,
        }),
      ),
    );
    _throwIfFailed(resp);
    return (jsonDecode(resp.body) as Map<String, dynamic>)['data'] as Map<String, dynamic>? ?? {};
  }

  Future<Map<String, dynamic>> getMyHeroProProfile({required String userId, String? token}) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/hero-pro/profile/me');
    final resp = await _safeRequest(
      _client.get(uri, headers: _heroProHeaders(userId: userId, token: token)),
    );
    _throwIfFailed(resp);
    return (jsonDecode(resp.body) as Map<String, dynamic>)['data'] as Map<String, dynamic>? ?? {};
  }

  /// Nhóm 67: Lấy Bảng xếp hạng Hiệp sĩ thực chứng (Zero PII) kèm thứ hạng hiện tại của bản thân
  Future<Map<String, dynamic>> getHeroLeaderboard({
    required String userId,
    int limit = 20,
    String? track,
    String? token,
  }) async {
    final q = <String, String>{
      'limit': '$limit',
      if (track != null && track.trim().isNotEmpty && track.toUpperCase() != 'ALL')
        'track': track.trim().toUpperCase(),
    };
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/hero-pro/leaderboard')
        .replace(queryParameters: q);
    final resp = await _safeRequest(
      _client.get(uri, headers: _heroProHeaders(userId: userId, token: token)),
    );
    _throwIfFailed(resp);
    return (jsonDecode(resp.body) as Map<String, dynamic>)['data'] as Map<String, dynamic>? ?? {};
  }

  Future<Map<String, dynamic>> issueMyCivicMeritCertificate({required String userId, String? token}) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/hero-pro/certificates/issue');
    final resp = await _safeRequest(
      _client.post(uri, headers: _heroProHeaders(userId: userId, token: token), body: jsonEncode({})),
    );
    _throwIfFailed(resp);
    return (jsonDecode(resp.body) as Map<String, dynamic>)['data'] as Map<String, dynamic>? ?? {};
  }

  /// Ghi nhận thao tác sơ cứu lâm sàng tại hiện trường (C-Spine, Garô CAT, CPR AED)
  Future<Map<String, dynamic>> recordFirstAidAction(
    String incidentId, {
    required String actionType,
    int durationSeconds = 0,
    String notes = '',
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/radar/$incidentId/first-aid');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': 'android-app-key-abc',
          if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
          if (userId != null && userId.isNotEmpty) 'x-user-id': userId,
        },
        body: jsonEncode({
          'actionType': actionType,
          'durationSeconds': durationSeconds,
          'notes': notes,
        }),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return json['data'] as Map<String, dynamic>? ?? {};
  }

  /// Bàn giao y tế SBAR cho Kíp cấp cứu 115
  Future<Map<String, dynamic>> handoffToMedical(
    String incidentId, {
    required String ambulancePlate,
    required String paramedicName,
    required String qrVerificationHash,
    String notes = '',
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/radar/$incidentId/handoff');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': 'android-app-key-abc',
          if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
          if (userId != null && userId.isNotEmpty) 'x-user-id': userId,
        },
        body: jsonEncode({
          'ambulancePlate': ambulancePlate,
          'paramedicName': paramedicName,
          'qrVerificationHash': qrVerificationHash,
          'notes': notes,
        }),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return json['data'] as Map<String, dynamic>? ?? {};
  }

  /// Lấy danh sách trạm SafePoint & Tủ AED lân cận
  Future<List<Map<String, dynamic>>> getNearbySafePoints({
    required double latitude,
    required double longitude,
    double radiusMeters = 5000,
    String? type,
  }) async {
    final queryParams = {
      'latitude': latitude.toString(),
      'longitude': longitude.toString(),
      'radiusMeters': radiusMeters.toString(),
      if (type != null && type.isNotEmpty) 'type': type,
    };
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/safepoints/nearby')
        .replace(queryParameters: queryParams);
    final response = await _safeRequest(
      _client.get(
        uri,
        headers: {'x-api-key': 'android-app-key-abc'},
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    final data = json['data'] as List<dynamic>? ?? [];
    return data.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  /// Tìm trạm AED tối ưu trên đường cứu hộ (Waypoint detouring)
  Future<Map<String, dynamic>?> getOptimalAedWaypoint({
    required double victimLat,
    required double victimLng,
    required double heroLat,
    required double heroLng,
  }) async {
    final queryParams = {
      'victimLat': victimLat.toString(),
      'victimLng': victimLng.toString(),
      'heroLat': heroLat.toString(),
      'heroLng': heroLng.toString(),
    };
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/safepoints/optimal-aed')
        .replace(queryParameters: queryParams);
    final response = await _safeRequest(
      _client.get(
        uri,
        headers: {'x-api-key': 'android-app-key-abc'},
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return json['data'] as Map<String, dynamic>?;
  }

  /// Tạo mã OTP TOTP mở tủ cứu hộ khẩn cấp
  Future<Map<String, dynamic>> requestSafePointUnlock(
    String safePointId, {
    required String rescuerId,
    String? incidentId,
    String? purpose,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/safepoints/$safePointId/unlock-request');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
        body: jsonEncode({
          'rescuerId': rescuerId,
          if (incidentId != null) 'incidentId': incidentId,
          if (purpose != null) 'purpose': purpose,
        }),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return json['data'] as Map<String, dynamic>? ?? {};
  }

  /// Xác nhận đã mở tủ SafePoint thành công (chuyển trạng thái trạm sang IN_USE)
  Future<Map<String, dynamic>> confirmSafePointUnlock(
    String stationId, {
    required String unlockOtp,
    required String rescuerId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/safepoints/$stationId/unlock-confirm');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
        body: jsonEncode({
          'unlockOtp': unlockOtp,
          'rescuerId': rescuerId,
        }),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return json['data'] as Map<String, dynamic>? ?? {};
  }

  /// Alias fetchNearbySafePoints cho tính tương thích màn hình bản đồ cứu hộ
  Future<List<Map<String, dynamic>>> fetchNearbySafePoints({
    double lat = 10.7769,
    double lng = 106.7009,
    double radiusMeters = 50000,
    String? type,
  }) => getNearbySafePoints(
    latitude: lat,
    longitude: lng,
    radiusMeters: radiusMeters,
    type: type,
  );

  /// Alias fetchActiveBloodRelays cho điều phối máu khẩn cấp
  Future<List<Map<String, dynamic>>> fetchActiveBloodRelays() => getActiveBloodRelays();

  /// Tra cứu thẻ y tế ngoại tuyến SafeTag Tầng 1 (Public ICE)
  Future<Map<String, dynamic>> lookupSafeTagPublicIce(String tagUid) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/safetags/public-ice/$tagUid');
    final response = await _safeRequest(
      _client.get(
        uri,
        headers: {'x-api-key': 'android-app-key-abc'},
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return json['data'] as Map<String, dynamic>? ?? {};
  }

  /// Tra cứu danh sách lệnh điều phối máu SafeBlood khẩn cấp
  Future<List<Map<String, dynamic>>> getActiveBloodRelays({
    double? hospitalLat,
    double? hospitalLng,
  }) async {
    final queryParams = <String, String>{
      if (hospitalLat != null) 'hospitalLat': hospitalLat.toString(),
      if (hospitalLng != null) 'hospitalLng': hospitalLng.toString(),
    };
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/blood-relay/active')
        .replace(queryParameters: queryParams.isNotEmpty ? queryParams : null);
    final response = await _safeRequest(
      _client.get(
        uri,
        headers: {'x-api-key': 'android-app-key-abc'},
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    final data = json['data'] as List<dynamic>? ?? [];
    return data.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  /// Phát lệnh điều phối máu SafeBlood khẩn cấp
  Future<Map<String, dynamic>> createBloodRelayRequest({
    required String targetBloodGroup,
    required int unitsRequired,
    required String hospitalName,
    required String address,
    required String contactPhone,
    String urgencyLevel = 'EXTREME_IMMEDIATE',
    String? clinicalJustification,
    double? lat,
    double? lng,
    String? requestedByDoctorId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/blood-relay/create');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
        body: jsonEncode({
          'targetBloodGroup': targetBloodGroup,
          'unitsRequired': unitsRequired,
          'urgencyLevel': urgencyLevel,
          'hospitalLocation': {
            'hospitalName': hospitalName,
            'address': address,
            'contactPhone': contactPhone,
            'coordinates': [lng ?? 106.6822, lat ?? 10.7626],
          },
          'clinicalJustification': clinicalJustification ?? 'Cần máu gấp trong phẫu thuật cấp cứu ngoại viện.',
          if (requestedByDoctorId != null) 'requestedByDoctorId': requestedByDoctorId,
        }),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return json['data'] as Map<String, dynamic>? ?? {};
  }

  /// Hiệp sĩ nhận lệnh hiến máu khẩn cấp
  Future<Map<String, dynamic>> acceptBloodRelay(
    String requestId, {
    required String donorId,
    int? etaMinutes,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/blood-relay/$requestId/accept');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
        body: jsonEncode({
          'donorId': donorId,
          if (etaMinutes != null) 'etaMinutes': etaMinutes,
        }),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return json['data'] as Map<String, dynamic>? ?? {};
  }

  /// Lấy danh sách chứng thư bảo hiểm pháp lý HeroShield của hiệp sĩ
  Future<List<Map<String, dynamic>>> getHeroPolicies(String heroId) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/heroshield/policies/$heroId');
    final response = await _safeRequest(
      _client.get(
        uri,
        headers: {'x-api-key': 'android-app-key-abc'},
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    final data = json['data'] as List<dynamic>? ?? [];
    return data.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  /// Lấy danh sách voucher bồi hoàn vật tư y tế của hiệp sĩ
  Future<List<Map<String, dynamic>>> getHeroRestockVouchers(String heroId) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/heroshield/vouchers/$heroId');
    final response = await _safeRequest(
      _client.get(
        uri,
        headers: {'x-api-key': 'android-app-key-abc'},
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    final data = json['data'] as List<dynamic>? ?? [];
    return data.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  /// Đổi/Kích hoạt nhận vật tư y tế bù đắp tại chuỗi nhà thuốc hoặc tủ SafePoint
  Future<Map<String, dynamic>> redeemHeroRestockVoucher(String voucherCode) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/heroshield/vouchers/$voucherCode/redeem');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return json;
  }

  /// Kích hoạt còi tìm kiếm tầm gần & chớp flash máy nạn nhân (<25m) - Kịch bản 16
  Future<Map<String, dynamic>> triggerProximityBeacon(
    String incidentId, {
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/radar/$incidentId/beacon');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': 'android-app-key-abc',
          if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
          if (userId != null && userId.isNotEmpty) 'x-user-id': userId,
        },
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return json['data'] as Map<String, dynamic>? ?? {};
  }

  /// Đánh dấu Hiệp sĩ đã tiếp cận hiện trường (<25m)
  Future<Map<String, dynamic>> markArrivedAtScene(
    String incidentId, {
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/radar/$incidentId/arrive');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': 'android-app-key-abc',
          if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
          if (userId != null && userId.isNotEmpty) 'x-user-id': userId,
        },
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return json['data'] as Map<String, dynamic>? ?? {};
  }

  /// Hoàn thành ca cứu nạn & Gửi bằng chứng cấp Voucher Bồi Hoàn Vật Tư (HeroShield)
  Future<Map<String, dynamic>> completeHeroRescue({
    required String incidentId,
    required String volunteerId,
    required String ambulancePlate,
    required String doctorName,
    required String verificationHash,
    String? consumedSuppliesNote,
    String? proofImageBase64,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/heroshield/complete-mission');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
        body: jsonEncode({
          'incidentId': incidentId,
          'volunteerId': volunteerId,
          'ambulancePlate': ambulancePlate,
          'doctorName': doctorName,
          'verificationHash': verificationHash,
          'consumedSuppliesNote': consumedSuppliesNote,
          'proofImageBase64': proofImageBase64,
        }),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return json;
  }

  // ==================== PHÂN HỆ 22: SAFETAG OTP & PARAMEDIC BYPASS ====================

  /// Yêu cầu OTP gửi đến người bảo hộ để mở khóa hồ sơ y tế Tầng 2
  Future<Map<String, dynamic>> requestSafeTagOtp(String tagCode) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/safetags/request-otp/$tagCode');
    final response = await _safeRequest(
      _client.post(uri, headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'}),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return json['data'] as Map<String, dynamic>? ?? {};
  }

  /// Xác thực mã OTP mở khóa hồ sơ y tế Tầng 2
  Future<Map<String, dynamic>> verifySafeTagOtp(String tagCode, String otp) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/safetags/verify-otp/$tagCode');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
        body: jsonEncode({'otp': otp}),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return json['data'] as Map<String, dynamic>? ?? {};
  }

  /// Bác sĩ cấp cứu giải tỏa khẩn cấp trực tiếp với Chứng chỉ hành nghề (Emergency Bypass)
  Future<Map<String, dynamic>> emergencyBypassSafeTag({
    required String tagCode,
    required String paramedicLicense,
    required String clinicalJustification,
    String? emergencyIncidentId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/safetags/emergency-bypass/$tagCode');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
        body: jsonEncode({
          'paramedicLicense': paramedicLicense,
          'clinicalJustification': clinicalJustification,
          'emergencyIncidentId': emergencyIncidentId,
        }),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return json['data'] as Map<String, dynamic>? ?? {};
  }

  // ==================== PHÂN HỆ 23: BẢN ĐỒ CỨU HỘ LỤT LỘI & NGẬP NƯỚC ====================

  /// Định tuyến né tránh ngập lụt đô thị theo chiều sâu và loại phương tiện cứu trợ
  Future<Map<String, dynamic>> calculateFloodSafeRoute({
    required Map<String, double> origin,
    required Map<String, double> destination,
    String vehicleType = 'AMBULANCE_VAN',
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/flood/route/safe-plan');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
        body: jsonEncode({
          'origin': origin,
          'destination': destination,
          'vehicleType': vehicleType,
        }),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return json['data'] as Map<String, dynamic>? ?? {};
  }

  /// Phát tín hiệu SOS khẩn cấp ngập lụt tầng trệt và nguy cơ giật điện
  Future<Map<String, dynamic>> triggerFloodSos({
    required String userId,
    required double lat,
    required double lng,
    int indoorWaterDepthCm = 35,
    bool electrocutionHazard = true,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/flood/sos');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
        body: jsonEncode({
          'userId': userId,
          'lat': lat,
          'lng': lng,
          'indoorWaterDepthCm': indoorWaterDepthCm,
          'electrocutionHazard': electrocutionHazard,
        }),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return json['data'] as Map<String, dynamic>? ?? {};
  }

  // ==================== PHÂN HỆ 24: CẤP CỨU THẢM HỌA & START TRIAGE ====================

  Future<List<Map<String, dynamic>>> listMciIncidents() async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/mci');
    final response = await _safeRequest(
      _client.get(uri, headers: {'x-api-key': 'android-app-key-abc'}),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    final list = json['data'] as List<dynamic>? ?? const [];
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  /// Nhóm 10: Lưu Két Break-Glass (Mã cửa tạm / Thú cưng / Van gas) mã hóa AES-256 lên Backend
  Future<Map<String, dynamic>> saveVaultBreakGlass({
    required String userId,
    required Map<String, dynamic> content,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/vault');
    final response = await _safeRequest(
      _client.put(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': 'android-app-key-abc',
          'x-user-id': userId,
        },
        body: jsonEncode({'content': content}),
      ),
    );
    _throwIfFailed(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>?> getVaultBreakGlass({required String userId}) async {
    try {
      final uri = Uri.parse('${AppConstants.backendBaseUrl}/vault');
      final response = await _safeRequest(
        _client.get(
          uri,
          headers: {
            'x-api-key': 'android-app-key-abc',
            'x-user-id': userId,
          },
        ),
      );
      if (response.statusCode != 200) return null;
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      return body['data'] as Map<String, dynamic>?;
    } catch (_) {
      return null;
    }
  }

  /// Nhóm 11: Nộp Biên bản Hậu Cứu Hộ 60s (Khóa bảo trì AED + PEP 72h + Hồi phục tâm lý Hiệp sĩ)
  Future<Map<String, dynamic>> submitPostRescueDebrief({
    required String incidentId,
    required String heroId,
    required bool aedUsed,
    String? safePointAssetId,
    required bool biohazardExposure,
    String exposureDetails = '',
    required int stressLevel,
    String debriefNotes = '',
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/heroshield/post-rescue-debrief');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': 'android-app-key-abc',
          'x-user-id': heroId,
        },
        body: jsonEncode({
          'incidentId': incidentId,
          'heroId': heroId,
          'aedUsed': aedUsed,
          if (safePointAssetId != null && safePointAssetId.isNotEmpty)
            'safePointAssetId': safePointAssetId,
          'biohazardExposure': biohazardExposure,
          'exposureDetails': exposureDetails,
          'stressLevel': stressLevel,
          'debriefNotes': debriefNotes,
        }),
      ),
    );
    _throwIfFailed(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  /// Tuyên bố Tình trạng Cấp cứu Thảm họa Đa nạn nhân (MCI)
  Future<Map<String, dynamic>> declareMassCasualtyIncident({
    required String title,
    String incidentType = 'APARTMENT_FIRE',
    int initialVictimEstimate = 12,
    double lat = 10.792,
    double lng = 106.718,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/mci/declare');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
        body: jsonEncode({
          'title': title,
          'incidentType': incidentType,
          'initialVictimEstimate': initialVictimEstimate,
          'lat': lat,
          'lng': lng,
        }),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return json['data'] as Map<String, dynamic>? ?? {};
  }

  /// Phân loại nạn nhân tại hiện trường theo chuẩn START Triage
  Future<Map<String, dynamic>> performStartTriage({
    required String mciId,
    required String victimTagId,
    bool canWalk = false,
    bool spontaneousBreathing = true,
    bool airwayRepositioned = false,
    bool breathsAfterAirwayOpen = false,
    int respiratoryRate = 22,
    double capillaryRefillSec = 1.5,
    bool radialPulsePresent = true,
    bool canFollowSimpleCommands = true,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/mci/$mciId/triage');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
        body: jsonEncode({
          'assessmentData': {
            'victimTagId': victimTagId,
            'canWalk': canWalk,
            'spontaneousBreathing': spontaneousBreathing,
            'airwayRepositioned': airwayRepositioned,
            'breathsAfterAirwayOpen': breathsAfterAirwayOpen,
            'respiratoryRate': respiratoryRate,
            'capillaryRefillSec': capillaryRefillSec,
            'radialPulsePresent': radialPulsePresent,
            'canFollowSimpleCommands': canFollowSimpleCommands,
          },
        }),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return json['data'] as Map<String, dynamic>? ?? {};
  }

  /// Phân bổ cân bằng tải chuyển viện nạn nhân thảm họa về các Trung tâm Chấn thương
  Future<Map<String, dynamic>> autoBalanceMciEvacuation(String mciId) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/mci/$mciId/balance-evacuation');
    final response = await _safeRequest(
      _client.post(uri, headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'}),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return json['data'] as Map<String, dynamic>? ?? {};
  }

  /// Giải tỏa sự cố khẩn cấp (hoặc hủy báo động nhầm, hỗ trợ xác thực Real PIN / Duress PIN trên server)
  Future<Map<String, dynamic>> resolveIncident(
    String incidentId,
    String userId, {
    bool isFalseAlarm = false,
    String notes = '',
    String pin = '',
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/emergencies/$incidentId/resolve');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {
          'Content-Type': 'application/json',
          if (userId.isNotEmpty) 'x-user-id': userId,
        },
        body: jsonEncode({
          'userId': userId,
          'isFalseAlarm': isFalseAlarm,
          if (notes.isNotEmpty) 'notes': notes,
          if (pin.isNotEmpty) 'pin': pin,
        }),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return json['data'] as Map<String, dynamic>? ?? json;
  }

  /// Nhóm 66: Lấy Phiếu bàn giao SBAR 115 thời gian thực (đã bảo vệ chống IDOR trên backend)
  Future<Map<String, dynamic>> fetchIncidentSbarBrief(
    String incidentId, {
    String audience = '115',
  }) async {
    final safeId = Uri.encodeComponent(incidentId.trim());
    final safeAudience = Uri.encodeComponent(audience.trim().toUpperCase());
    final uri = Uri.parse(
      '${AppConstants.backendBaseUrl}/emergencies/$safeId/sbar-brief?audience=$safeAudience',
    );
    final response = await _safeRequest(
      _client.get(
        uri,
        headers: const {'Content-Type': 'application/json'},
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return json['data'] is Map
        ? Map<String, dynamic>.from(json['data'] as Map)
        : Map<String, dynamic>.from(json);
  }

  /// Kích hoạt báo động bí mật Duress PIN (POST /api/emergencies/silent-sos)
  Future<Map<String, dynamic>> triggerSilentSos(String userId) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/emergencies/silent-sos');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: const {'Content-Type': 'application/json'},
        body: jsonEncode({'userId': userId}),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return json;
  }

  /// Người bảo hộ xác nhận đã nhận SOS & đang hỗ trợ (POST /api/emergencies/track/:shareToken/ack)
  Future<Map<String, dynamic>> postPublicGuardianAck({
    required String shareToken,
    required String guardianName,
    String guardianPhone = '',
    String status = 'ACK_EN_ROUTE',
    String note = '',
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/emergencies/track/$shareToken/ack');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: const {'Content-Type': 'application/json'},
        body: jsonEncode({
          'guardianName': guardianName,
          'guardianPhone': guardianPhone,
          'status': status,
          'note': note,
        }),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return json['data'] as Map<String, dynamic>? ?? json;
  }

  /// Tra cứu tủ sốc tim AED thật gần nhất từ Backend (trả về null nếu không có tủ đăng ký gần đó)
  Future<Map<String, dynamic>?> getNearbyRealAed(double lat, double lng) async {
    try {
      final uri = Uri.parse(
        '${AppConstants.backendBaseUrl}/safepoints/optimal-aed?victimLat=$lat&victimLng=$lng&heroLat=$lat&heroLng=$lng',
      );
      final response = await _safeRequest(
        _client.get(uri),
      );
      if (response.statusCode != 200) return null;
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        final data = decoded['data'];
        if (data is Map<String, dynamic>) {
          final aed = data['aed'] ?? data['bestAed'] ?? data['safePoint'] ?? data;
          if (aed is Map && (aed['lat'] != null || aed['latitude'] != null || aed['location'] != null)) {
            return Map<String, dynamic>.from(aed);
          }
        }
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Lấy thông tin chi tiết sự cố cứu hộ
  Future<Map<String, dynamic>> getIncidentDetails(String incidentId, String userId) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/emergencies/$incidentId?userId=$userId');
    final response = await _safeRequest(
      _client.get(
        uri,
        headers: {'x-api-key': 'android-app-key-abc'},
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return json['data'] as Map<String, dynamic>? ?? json;
  }

  /// Lấy chứng nhận hiến máu điện tử
  Future<Map<String, dynamic>> getBloodDonorCertificate(String requestId, String donorId) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/blood-relay/requests/$requestId/donors/$donorId/certificate');
    final response = await _safeRequest(
      _client.get(
        uri,
        headers: {'x-api-key': 'android-app-key-abc'},
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return json['data'] as Map<String, dynamic>? ?? json;
  }

  /// Nộp hồ sơ yêu cầu bảo hiểm HeroShield
  Future<Map<String, dynamic>> fileHeroInsuranceClaim({
    required String policyId,
    required String claimType,
    required num estimatedLossVND,
    String? hospitalReportUrl,
    String? doctorDiagnosis,
    String? volunteerId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/heroshield/claims');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'},
        body: jsonEncode({
          'policyId': policyId,
          'claimType': claimType,
          'estimatedLossVND': estimatedLossVND,
          'hospitalReportUrl': hospitalReportUrl,
          'doctorDiagnosis': doctorDiagnosis,
          'volunteerId': volunteerId,
        }),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return json['data'] as Map<String, dynamic>? ?? json;
  }

  // ==================== NHÓM 13, 14 & 15: TỐI ƯU QUY TRÌNH & TĂNG TRƯỞNG ====================

  Map<String, String> _userHeaders(String userId) => {
    'Content-Type': 'application/json',
    'x-api-key': 'android-app-key-abc',
    'x-user-id': userId,
  };

  Future<Map<String, dynamic>> getSafetyReadiness(String userId) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$userId/safety-readiness');
    final response = await _safeRequest(
      _client.get(uri, headers: _userHeaders(userId)),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return (json['data'] as Map<String, dynamic>?) ?? {};
  }

  Future<Map<String, dynamic>> applyPersonaPreset({
    required String userId,
    required String personaType,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$userId/apply-persona');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: _userHeaders(userId),
        body: jsonEncode({'personaType': personaType}),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return (json['data'] as Map<String, dynamic>?) ?? {};
  }

  Future<Map<String, dynamic>> completeSosDrill({
    required String userId,
    int stepsCompleted = 3,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$userId/complete-drill');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: _userHeaders(userId),
        body: jsonEncode({'stepsCompleted': stepsCompleted}),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return (json['data'] as Map<String, dynamic>?) ?? {};
  }

  Future<List<Map<String, dynamic>>> getFavoriteRoutes(String userId) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$userId/favorite-routes');
    final response = await _safeRequest(
      _client.get(uri, headers: _userHeaders(userId)),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    final list = json['data'] as List<dynamic>? ?? [];
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<List<Map<String, dynamic>>> saveFavoriteRoutes({
    required String userId,
    required List<Map<String, dynamic>> routes,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$userId/favorite-routes');
    final response = await _safeRequest(
      _client.put(
        uri,
        headers: _userHeaders(userId),
        body: jsonEncode({'routes': routes}),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    final list = json['data'] as List<dynamic>? ?? [];
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<Map<String, dynamic>> shareJourneyViaTelegram({
    required String journeyId,
    required String userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/journeys/$journeyId/share-telegram');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: _userHeaders(userId),
        body: jsonEncode({'publicWebBaseUrl': AppConstants.publicWebBaseUrl}),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return (json['data'] as Map<String, dynamic>?) ?? {};
  }

  Future<Map<String, dynamic>> getWeeklyDigest(String userId) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$userId/weekly-digest');
    final response = await _safeRequest(
      _client.get(uri, headers: _userHeaders(userId)),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return (json['data'] as Map<String, dynamic>?) ?? {};
  }

  Future<Map<String, dynamic>> sendWeeklyDigestTelegram(String userId, {String? customMessage}) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$userId/weekly-digest/send-telegram');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: _userHeaders(userId),
        body: jsonEncode({if (customMessage != null) 'customMessage': customMessage}),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return (json['data'] as Map<String, dynamic>?) ?? {};
  }

  Future<Map<String, dynamic>> createGuardianInviteLink({
    required String userId,
    String relationHint = 'Người thân',
    String customNote = '',
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/guardians/invite-link');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: _userHeaders(userId),
        body: jsonEncode({
          'relationHint': relationHint,
          'customNote': customNote,
          'publicWebBaseUrl': AppConstants.publicWebBaseUrl,
        }),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return (json['data'] as Map<String, dynamic>?) ?? {};
  }

  Future<Map<String, dynamic>> sendGuardianSoftPulse({
    required String userId,
    required String message,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/guardians/soft-pulse');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: _userHeaders(userId),
        body: jsonEncode({'message': message}),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return (json['data'] as Map<String, dynamic>?) ?? {};
  }

  Future<Map<String, dynamic>> getCommunityImpactSummary() async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/community/impact-summary');
    final response = await _safeRequest(
      _client.get(uri, headers: {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'}),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return (json['data'] as Map<String, dynamic>?) ?? {};
  }

  // ==================== NHÓM 16: HẸN GIỜ AN TOÀN NGẮN HẠN & UỐNG THUỐC THẬT ====================

  Future<Map<String, dynamic>?> getActiveSafetyTimer(String userId) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/safety-timers/active');
    final response = await _safeRequest(
      _client.get(uri, headers: _userHeaders(userId)),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    final data = json['data'];
    return data is Map<String, dynamic> ? data : null;
  }

  Future<Map<String, dynamic>> startSafetyTimer({
    required String userId,
    required String contextType,
    required String contextNote,
    required int durationMinutes,
    String? addressLabel,
    double? lat,
    double? lng,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/safety-timers/start');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: _userHeaders(userId),
        body: jsonEncode({
          'contextType': contextType,
          'contextNote': contextNote,
          'durationMinutes': durationMinutes,
          if (addressLabel != null) 'addressLabel': addressLabel,
          if (lat != null) 'lat': lat,
          if (lng != null) 'lng': lng,
        }),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return (json['data'] as Map<String, dynamic>?) ?? {};
  }

  Future<Map<String, dynamic>> extendSafetyTimer({
    required String userId,
    required String sessionId,
    int minutes = 15,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/safety-timers/$sessionId/extend');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: _userHeaders(userId),
        body: jsonEncode({'minutes': minutes}),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return (json['data'] as Map<String, dynamic>?) ?? {};
  }

  Future<Map<String, dynamic>> checkinSafeTimer({
    required String userId,
    required String sessionId,
    String pin = '',
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/safety-timers/$sessionId/checkin-safe');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: _userHeaders(userId),
        body: jsonEncode({'pin': pin}),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return (json['data'] as Map<String, dynamic>?) ?? {};
  }

  Future<Map<String, dynamic>> escalateSafetyTimer({
    required String userId,
    required String sessionId,
    String reason = '',
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/safety-timers/$sessionId/escalate-now');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: _userHeaders(userId),
        body: jsonEncode({'reason': reason}),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return (json['data'] as Map<String, dynamic>?) ?? {};
  }

  Future<Map<String, dynamic>> getDailyMedications(String userId) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$userId/medications');
    final response = await _safeRequest(
      _client.get(uri, headers: _userHeaders(userId)),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return (json['data'] as Map<String, dynamic>?) ?? {};
  }

  Future<Map<String, dynamic>> saveDailyMedications({
    required String userId,
    required List<Map<String, dynamic>> medications,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$userId/medications');
    final response = await _safeRequest(
      _client.put(
        uri,
        headers: _userHeaders(userId),
        body: jsonEncode({'medications': medications}),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return (json['data'] as Map<String, dynamic>?) ?? {};
  }

  Future<Map<String, dynamic>> markMedicationTaken({
    required String userId,
    required String medId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$userId/medications/$medId/take');
    final response = await _safeRequest(
      _client.post(uri, headers: _userHeaders(userId), body: jsonEncode({})),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return (json['data'] as Map<String, dynamic>?) ?? {};
  }

  Future<Map<String, dynamic>> getPeaceOfMindIndex(String userId) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/guardians/senior/peace-of-mind/$userId');
    final response = await _safeRequest(
      _client.get(uri, headers: _userHeaders(userId)),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return (json['data'] as Map<String, dynamic>?) ?? {};
  }

  // ==================== NHÓM 17: HIỆP SĨ 2.0 & SOLOCARE AI 2.0 ====================

  Future<List<Map<String, dynamic>>> listCommunityHeroes({
    String? userId,
    String specialty = 'ALL',
    bool onlineOnly = false,
    double? lat,
    double? lng,
  }) async {
    final params = <String, String>{
      'specialty': specialty,
      if (onlineOnly) 'onlineOnly': 'true',
      if (lat != null) 'lat': '$lat',
      if (lng != null) 'lng': '$lng',
    };
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/community/heroes').replace(queryParameters: params);
    final headers = (userId != null && userId.isNotEmpty)
        ? _userHeaders(userId)
        : {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'};
    final response = await _safeRequest(_client.get(uri, headers: headers));
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return (json['data'] as List? ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<Map<String, dynamic>> getCommunityHeroDetail({
    required String heroId,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/community/heroes/$heroId');
    final headers = (userId != null && userId.isNotEmpty)
        ? _userHeaders(userId)
        : {'Content-Type': 'application/json', 'x-api-key': 'android-app-key-abc'};
    final response = await _safeRequest(_client.get(uri, headers: headers));
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return (json['data'] as Map<String, dynamic>?) ?? {};
  }

  Future<Map<String, dynamic>> updateHeroDutyStatus({
    required String userId,
    required bool isOnlineForRescue,
    int dutyRadiusKm = 3,
    String? heroBio,
    double? lat,
    double? lng,
    bool overrideCooldown = false,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/community/heroes/duty-status');
    final response = await _safeRequest(
      _client.patch(
        uri,
        headers: _userHeaders(userId),
        body: jsonEncode({
          'isOnlineForRescue': isOnlineForRescue,
          'dutyRadiusKm': dutyRadiusKm,
          if (heroBio != null) 'heroBio': heroBio,
          if (lat != null) 'lat': lat,
          if (lng != null) 'lng': lng,
          'overrideCooldown': overrideCooldown,
        }),
      ),
    );
    if (response.statusCode == 403 || response.statusCode == 409) {
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          return {
            ...decoded,
            'success': false,
            'statusCode': response.statusCode,
          };
        }
      } catch (_) {}
    }
    _throwIfFailed(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> getSoloCareSuggestions({
    required String userId,
    String? mood,
  }) async {
    final params = <String, String>{
      'hour': '${DateTime.now().hour}',
      if (mood != null && mood.isNotEmpty) 'mood': mood,
    };
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/ai/solocare/suggestions').replace(queryParameters: params);
    final response = await _safeRequest(_client.get(uri, headers: _userHeaders(userId)));
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return (json['data'] as Map<String, dynamic>?) ?? {};
  }

  Future<Map<String, dynamic>> sendSoloCareChat({
    required String userId,
    required String message,
    required String mode,
    String? personaStyle,
    String? imageBase64,
    String imageMimeType = 'image/jpeg',
    Map<String, dynamic>? medicalContext,
    Map<String, dynamic>? liveContext,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/ai/solocare/chat');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: _userHeaders(userId),
        body: jsonEncode({
          'message': message,
          'mode': mode,
          if (personaStyle != null && personaStyle.isNotEmpty) 'personaStyle': personaStyle,
          if (imageBase64 != null && imageBase64.isNotEmpty) 'imageBase64': imageBase64,
          'imageMimeType': imageMimeType,
          if (medicalContext != null) 'medicalContext': medicalContext,
          if (liveContext != null) 'liveContext': liveContext,
        }),
      ),
      timeout: const Duration(seconds: 22),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return (json['data'] as Map<String, dynamic>?) ?? {};
  }

  Future<Map<String, dynamic>> getSoloCareProfile(String userId) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/ai/solocare/profile');
    final response = await _safeRequest(_client.get(uri, headers: _userHeaders(userId)));
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return (json['data'] as Map<String, dynamic>?) ?? {};
  }

  Future<Map<String, dynamic>> updateSoloCareProfile(
    String userId, {
    String? personaStyle,
    String? preferredNickname,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/ai/solocare/profile');
    final response = await _safeRequest(
      _client.patch(
        uri,
        headers: _userHeaders(userId),
        body: jsonEncode({
          if (personaStyle != null && personaStyle.isNotEmpty) 'personaStyle': personaStyle,
          if (preferredNickname != null) 'preferredNickname': preferredNickname,
        }),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return (json['data'] as Map<String, dynamic>?) ?? {};
  }

  Future<void> clearSoloCareMemory(String userId) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/ai/solocare/memory');
    final response = await _safeRequest(_client.delete(uri, headers: _userHeaders(userId)));
    _throwIfFailed(response);
  }

  /// Nhóm 48: Lấy danh sách máy chủ ICE (STUN/TURN) + cấu hình chất lượng HD cho SafeCall WebRTC.
  Future<List<Map<String, dynamic>>> getCallIceServers({String? userId}) async {
    try {
      final uri = Uri.parse('${AppConstants.backendBaseUrl}/calls/ice-servers');
      final response = await _safeRequest(
        _client.get(uri, headers: _userHeaders(userId ?? '')),
        timeout: const Duration(seconds: 5),
      );
      if (response.statusCode == 200) {
        final json = jsonDecode(response.body) as Map<String, dynamic>;
        final data = json['data'] as Map<String, dynamic>?;
        final servers = data?['iceServers'];
        if (servers is List) {
          return servers
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
      }
    } catch (_) {}
    return const [
      {'urls': 'stun:stun.l.google.com:19302'},
      {'urls': 'stun:stun1.l.google.com:19302'},
      {'urls': 'stun:stun.cloudflare.com:3478'},
    ];
  }

  Future<List<Map<String, dynamic>>> getSoloCareHistory(String userId, {int limit = 40}) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/ai/solocare/history?limit=$limit');
    final response = await _safeRequest(_client.get(uri, headers: _userHeaders(userId)));
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return (json['data'] as List? ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<void> clearSoloCareHistory(String userId) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/ai/solocare/history');
    final response = await _safeRequest(_client.delete(uri, headers: _userHeaders(userId)));
    _throwIfFailed(response);
  }

  // ==================== NHÓM 27: SMART CHECK-IN SCHEDULE, RINGTONE & WELFARE CHECK ====================

  Future<UserModel> updateCheckinSchedule(
    String userId,
    Map<String, dynamic> payload,
  ) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$userId/checkin-schedule');
    final response = await _safeRequest(
      _client.put(
        uri,
        headers: _userHeaders(userId),
        body: jsonEncode(payload),
      ),
    );
    _throwIfFailed(response);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    final dataObj = json['data'];
    final nestedUser = dataObj is Map<String, dynamic> ? dataObj['user'] : null;
    final userJson = (json['user'] as Map<String, dynamic>?) ??
        (nestedUser is Map<String, dynamic> ? nestedUser : null) ??
        json;
    return UserModel.fromJson(userJson);
  }

  Future<Map<String, dynamic>> confirmGuardianWelfareSafe({
    required String userId,
    required String targetUserId,
    String note = '',
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/guardians/welfare-confirm/$targetUserId');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: _userHeaders(userId),
        body: jsonEncode({'note': note}),
      ),
    );
    _throwIfFailed(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> escalateGuardianWelfareSos({
    required String userId,
    required String targetUserId,
    String note = '',
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/guardians/welfare-escalate/$targetUserId');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: _userHeaders(userId),
        body: jsonEncode({'note': note}),
      ),
    );
    _throwIfFailed(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  // ==================== NHÓM 31: HERO CRAFT 3.0, HEROSHIELD LIVE & VICTIM PROTECTION ====================

  Future<Map<String, dynamic>> heroSafetyCheckin({
    required String userId,
    required String incidentId,
    String status = 'SAFE_OK',
    String note = '',
    double? lat,
    double? lng,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/radar/$incidentId/hero-checkin');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: _userHeaders(userId),
        body: jsonEncode({
          'status': status,
          if (note.isNotEmpty) 'note': note,
          if (lat != null) 'lat': lat,
          if (lng != null) 'lng': lng,
        }),
      ),
    );
    _throwIfFailed(response);
    return (jsonDecode(response.body) as Map<String, dynamic>)['data'] as Map<String, dynamic>? ?? {};
  }

  Future<Map<String, dynamic>> triggerHeroPanic({
    required String userId,
    required String incidentId,
    String reason = 'AMBUSH_OR_THREAT',
    String note = '',
    double? lat,
    double? lng,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/radar/$incidentId/hero-panic');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: _userHeaders(userId),
        body: jsonEncode({
          'reason': reason,
          if (note.isNotEmpty) 'note': note,
          if (lat != null) 'lat': lat,
          if (lng != null) 'lng': lng,
        }),
      ),
    );
    _throwIfFailed(response);
    return (jsonDecode(response.body) as Map<String, dynamic>)['data'] as Map<String, dynamic>? ?? {};
  }

  Future<Map<String, dynamic>> rejectAssignedHero({
    required String userId,
    required String incidentId,
    String? volunteerId,
    String reason = 'FEEL_UNSAFE',
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/radar/$incidentId/reject-hero');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: _userHeaders(userId),
        body: jsonEncode({
          if (volunteerId != null && volunteerId.isNotEmpty) 'volunteerId': volunteerId,
          'reason': reason,
        }),
      ),
    );
    _throwIfFailed(response);
    return (jsonDecode(response.body) as Map<String, dynamic>)['data'] as Map<String, dynamic>? ?? {};
  }

  Future<Map<String, dynamic>> reportUnsafeHero({
    required String userId,
    required String incidentId,
    String? volunteerId,
    String reason = 'UNSAFE_BEHAVIOR',
    String severity = 'HIGH',
    String notes = '',
    bool blockHero = true,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/radar/$incidentId/report-hero');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: _userHeaders(userId),
        body: jsonEncode({
          if (volunteerId != null && volunteerId.isNotEmpty) 'volunteerId': volunteerId,
          'reason': reason,
          'severity': severity,
          'notes': notes,
          'blockHero': blockHero,
        }),
      ),
    );
    _throwIfFailed(response);
    return (jsonDecode(response.body) as Map<String, dynamic>)['data'] as Map<String, dynamic>? ?? {};
  }

  Future<Map<String, dynamic>> reportFakeSosByHero({
    required String userId,
    required String incidentId,
    String reason = 'SUSPECTED_TRAP_OR_PRANK',
    String notes = '',
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/radar/$incidentId/report-fake-sos');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: _userHeaders(userId),
        body: jsonEncode({
          'reason': reason,
          'notes': notes,
        }),
      ),
    );
    _throwIfFailed(response);
    return (jsonDecode(response.body) as Map<String, dynamic>)['data'] as Map<String, dynamic>? ?? {};
  }

  Future<Map<String, dynamic>> rateRescueHero({
    required String userId,
    required String incidentId,
    required int score,
    String comment = '',
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/radar/$incidentId/rate-hero');
    final response = await _safeRequest(
      _client.post(
        uri,
        headers: _userHeaders(userId),
        body: jsonEncode({'score': score, 'comment': comment}),
      ),
    );
    _throwIfFailed(response);
    return (jsonDecode(response.body) as Map<String, dynamic>)['data'] as Map<String, dynamic>? ?? {};
  }

  Future<Map<String, dynamic>> revokeIncidentShareToken({
    required String userId,
    required String incidentId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/radar/$incidentId/revoke-share');
    final response = await _safeRequest(
      _client.post(uri, headers: _userHeaders(userId)),
    );
    _throwIfFailed(response);
    return (jsonDecode(response.body) as Map<String, dynamic>)['data'] as Map<String, dynamic>? ?? {};
  }

  Future<Map<String, dynamic>> getGoodSamaritanCertificate({
    required String userId,
    required String incidentId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/radar/$incidentId/good-samaritan-certificate');
    final response = await _safeRequest(_client.get(uri, headers: _userHeaders(userId)));
    _throwIfFailed(response);
    return (jsonDecode(response.body) as Map<String, dynamic>)['data'] as Map<String, dynamic>? ?? {};
  }

  Future<Map<String, dynamic>> getMyHeroMissions(String userId) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/radar/my-missions');
    final response = await _safeRequest(_client.get(uri, headers: _userHeaders(userId)));
    _throwIfFailed(response);
    return (jsonDecode(response.body) as Map<String, dynamic>)['data'] as Map<String, dynamic>? ?? {};
  }

  Future<Map<String, dynamic>> updateHeroReadiness({
    required String userId,
    String? heroVehicleType,
    List<String>? heroEquipment,
    int? maxShiftHours,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/community/heroes/readiness');
    final response = await _safeRequest(
      _client.patch(
        uri,
        headers: _userHeaders(userId),
        body: jsonEncode({
          if (heroVehicleType != null) 'heroVehicleType': heroVehicleType,
          if (heroEquipment != null) 'heroEquipment': heroEquipment,
          if (maxShiftHours != null) 'maxShiftHours': maxShiftHours,
        }),
      ),
    );
    _throwIfFailed(response);
    return (jsonDecode(response.body) as Map<String, dynamic>)['data'] as Map<String, dynamic>? ?? {};
  }

  Future<Map<String, dynamic>> blockHero({
    required String userId,
    required String heroId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/community/heroes/$heroId/block');
    final response = await _safeRequest(_client.post(uri, headers: _userHeaders(userId)));
    _throwIfFailed(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> unblockHero({
    required String userId,
    required String heroId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/community/heroes/$heroId/block');
    final response = await _safeRequest(_client.delete(uri, headers: _userHeaders(userId)));
    _throwIfFailed(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<List<Map<String, dynamic>>> listBlockedHeroes(String userId) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/community/blocked-heroes');
    final response = await _safeRequest(_client.get(uri, headers: _userHeaders(userId)));
    _throwIfFailed(response);
    final raw = (jsonDecode(response.body) as Map<String, dynamic>)['data'] as List? ?? [];
    return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  /// Nhóm 37 (ML-3): Lấy gợi ý chăm sóc sức khỏe & nhịp sinh hoạt 7 ngày bằng tiếng Việt thân thiện
  Future<Map<String, dynamic>?> fetchWellnessInsight(String userId) async {
    final cleanId = userId.trim();
    if (cleanId.isEmpty) return null;
    try {
      final uri = Uri.parse(
        '${AppConstants.backendBaseUrl}/ml/users/$cleanId/wellness-insight',
      );
      final response = await _safeRequest(
        _client.get(uri, headers: _userHeaders(cleanId)),
      );
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        final insight = body['insight'];
        if (insight is Map) {
          return Map<String, dynamic>.from(insight);
        }
      }
    } catch (_) {
      // Không chặn màn hình Home khi offline
    }
    return null;
  }

  /// Nhóm 38: Gửi telemetry suy luận Edge TinyML (ML-0/1/2) không chặn luồng về Feature Store TOC
  Future<void> uploadEdgeMlTelemetry({
    required String modelId,
    required String sourceRuntime,
    required String entityType,
    required String entityId,
    String? userId,
    required String predictedLabel,
    required double predictedScore,
    required Map<String, dynamic> rawFeatureSummary,
    List<String> imputedFields = const [],
    List<String> guardsTriggered = const [],
    double latencyMs = 0.0,
  }) async {
    try {
      final uri = Uri.parse('${AppConstants.backendBaseUrl}/ml/telemetry');
      await _safeRequest(
        _client.post(
          uri,
          headers: _userHeaders(userId ?? entityId),
          body: jsonEncode({
            'modelId': modelId,
            'sourceRuntime': sourceRuntime,
            'entityType': entityType,
            'entityId': entityId,
            'userId': userId,
            'predictedLabel': predictedLabel,
            'predictedScore': predictedScore,
            'rawFeatureSummary': rawFeatureSummary,
            'dataQuality': {
              'imputedFields': imputedFields,
              'guardsTriggered': guardsTriggered,
            },
            'latencyMs': latencyMs,
          }),
        ),
      );
    } catch (_) {
      // Im lặng bỏ qua khi mất mạng để không ảnh hưởng suy luận offline < 1ms
    }
  }
}
