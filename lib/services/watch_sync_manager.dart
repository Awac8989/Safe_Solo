import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/constants.dart';
import '../models/watch_protocol.dart';
import 'api_service.dart';
import 'fall_fusion_engine.dart';
import 'blackbox_service.dart';
import 'pedometer_service.dart';
import 'solo_health_guardian_service.dart';
import 'stroke_defense_service.dart';
import 'watch_cpr_dsp_engine.dart';
import 'wear_os_service.dart';

enum WatchConnectionType {
  disconnected,
  inMemory,
  cloudRelay,
  localBle,
}

/// ============================================================================
/// SAFESOLO - WATCH SYNC MANAGER (ĐIỀU PHỐI ĐỒNG BỘ ĐA KÊNH WATCH <-> PHONE)
/// Phục vụ: Cảnh báo khẩn cấp tức thời & Đồng bộ sinh tồn hai chiều
/// ============================================================================
class WatchSyncManager extends ChangeNotifier {
  WatchSyncManager._();
  static final WatchSyncManager instance = WatchSyncManager._();

  static const String _storagePairedKey = 'safesolo_watch_paired';
  static const String _storageDeviceIdKey = 'safesolo_watch_device_id';
  static const String _storagePairingCodeKey = 'safesolo_watch_pairing_code';
  static const String _storageUserIdKey = 'safesolo_watch_user_id';
  static const String _storageWatchAuthTokenKey = 'safesolo_watch_auth_token';
  static const String _storageClaimSecretKey = 'safesolo_watch_claim_secret';

  http.Client _client = http.Client();
  bool _hasTestClient = false;
  String? _watchAuthToken;
  String? _authBearerToken;
  String? _pairingClaimSecret;
  DateTime? _lastTokenRotateAt;
  DateTime? _lastAuthRefreshReqAt;

  @visibleForTesting
  void setHttpClientForTest(http.Client? client) {
    if (client != null) {
      _client = client;
      _hasTestClient = true;
    } else {
      _client = http.Client();
      _hasTestClient = false;
    }
  }

  bool get _networkEnabled => !kIsTesting || _hasTestClient;

  String? get watchAuthToken => _watchAuthToken;
  String? get _effectiveBearerToken =>
      (_authBearerToken != null && _authBearerToken!.isNotEmpty)
          ? _authBearerToken
          : ApiService.currentAuthToken;
  String? get authBearerToken => _effectiveBearerToken;

  void setAuthBearerToken(String? token) {
    final clean = token?.trim();
    _authBearerToken = (clean != null && clean.isNotEmpty) ? clean : null;
  }

  void setWatchAuthToken(String? token) {
    final clean = token?.trim();
    _watchAuthToken = (clean != null && clean.isNotEmpty) ? clean : null;
    _savePersistedState();
    unawaited(_nativeTokenSaver?.call(_watchAuthToken));
  }

  Map<String, String> get _watchApiHeaders {
    final bearer = _effectiveBearerToken;
    return {
      'Content-Type': 'application/json',
      'x-api-key': 'android-app-key-abc',
      if (_watchAuthToken != null && _watchAuthToken!.isNotEmpty)
        'X-Watch-Token': _watchAuthToken!,
      if (bearer != null && bearer.isNotEmpty)
        'Authorization': 'Bearer $bearer',
    };
  }

  Future<http.Response> _authedRequest(
    Future<http.Response> Function() run,
  ) async {
    var res = await run();
    if (res.statusCode == 401) {
      if (!_isRunningOnWatch && ApiService.hasRefreshCapability) {
        final refreshed = await ApiService.refreshTokenSingleFlight();
        if (refreshed != null && refreshed.isNotEmpty) {
          _authBearerToken = refreshed;
          res = await run();
        }
      } else if (_isRunningOnWatch) {
        unawaited(_requestWatchAuthRefreshFromPhone());
      }
    }
    return res;
  }

  Future<void> _pushWatchAuthTokenToPeer() async {
    if (_isRunningOnWatch) return;
    final token = _watchAuthToken?.trim();
    if (token == null || token.isEmpty) return;

    try {
      await _wearConfigSync?.call(
        backendBaseUrl: AppConstants.backendBaseUrl,
        watchAuthToken: token,
        deviceId: _deviceId,
        userId: isPlaceholderUserId(_pairedUserId) ? null : _pairedUserId,
      );
    } catch (_) {}

    final sender = _wearDataLayerSender;
    if (sender != null) {
      try {
        final pkt = WatchPacket.create(
          sender: WatchSender.phone,
          type: WatchPacketType.command,
          action: WatchAction.watchAuthTokenSync,
          payload: {
            'deviceId': _deviceId,
            if (!isPlaceholderUserId(_pairedUserId)) 'userId': _pairedUserId,
            'watchAuthToken': token,
          },
        );
        await sender('/safesolo/cmd', jsonEncode(pkt.toJson()));
      } catch (_) {}
    }
  }

  Future<void> _requestWatchAuthRefreshFromPhone() async {
    if (!_isRunningOnWatch) return;
    final now = DateTime.now();
    if (_lastAuthRefreshReqAt != null &&
        now.difference(_lastAuthRefreshReqAt!).inSeconds < 30) {
      return;
    }
    _lastAuthRefreshReqAt = now;
    final sender = _wearDataLayerSender;
    if (sender == null) return;
    try {
      final pkt = WatchPacket.create(
        sender: WatchSender.watch,
        type: WatchPacketType.command,
        action: WatchAction.watchAuthRefreshReq,
        payload: {
          'deviceId': _deviceId,
          if (!isPlaceholderUserId(_pairedUserId)) 'userId': _pairedUserId,
        },
      );
      await sender('/safesolo/cmd', jsonEncode(pkt.toJson()));
    } catch (_) {}
  }

  /// Nhóm 65: Chủ sở hữu tự khôi phục thông tin đồng hồ đã ghép trên Azure Cloud (thay thế /watch/devices vốn chỉ dành cho Admin)
  Future<bool> syncMyWatchFromCloud() async {
    if (!_networkEnabled || _isRunningOnWatch) return false;
    if (_effectiveBearerToken == null || _effectiveBearerToken!.isEmpty) return false;
    try {
      final uri = Uri.parse('${AppConstants.backendBaseUrl}/watch/pair/my-watch');
      final res = await _authedRequest(
        () => _client.get(uri, headers: _watchApiHeaders).timeout(const Duration(seconds: 4)),
      );
      if (res.statusCode != 200) return false;
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      if (data['paired'] != true || data['device'] is! Map) return false;
      final dev = Map<String, dynamic>.from(data['device'] as Map);
      final devId = dev['deviceId']?.toString().trim() ?? '';
      if (devId.isEmpty) return false;
      final devModel = dev['deviceModel']?.toString().trim();
      final hasTokenHash = dev['hasTokenHash'] == true;
      final isOnline = dev['isOnline'] == true;

      _deviceId = devId;
      if (devModel != null && devModel.isNotEmpty) {
        _deviceModel = devModel;
      }
      _isPaired = true;
      if (!_isWearDataLayerConnected) {
        _connectionType = WatchConnectionType.cloudRelay;
      }
      if (isOnline) {
        _lastHeartbeatAt = DateTime.now();
      }
      WearOsService.instance.setPaired(true);
      PedometerService.instance.setPaired(true);

      if (dev['vitals'] is Map) {
        _applyVitalsMap(Map<String, dynamic>.from(dev['vitals'] as Map));
      }

      _savePersistedState();
      notifyListeners();

      // Tự nâng cấp các bản ghi WatchDeviceBinding cũ (hasTokenHash=false) hoặc đồng bộ token sang Watch qua Bluetooth
      if (!hasTokenHash ||
          ((_watchAuthToken == null || _watchAuthToken!.isEmpty) && _isWearDataLayerConnected)) {
        unawaited(rotateAndPushWatchAuthToken());
      } else if (_watchAuthToken != null && _watchAuthToken!.isNotEmpty && _isWearDataLayerConnected) {
        unawaited(_pushWatchAuthTokenToPeer());
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Nhóm 65: Xoay/cấp mới X-Watch-Token bằng Owner JWT rồi đẩy thẳng sang Watch qua Bluetooth Wear DataLayer
  Future<bool> rotateAndPushWatchAuthToken({bool force = false}) async {
    if (!_networkEnabled || _isRunningOnWatch) return false;
    if (_effectiveBearerToken == null || _effectiveBearerToken!.isEmpty) return false;
    if (_deviceId.isEmpty || _deviceId == 'watch_r900_unpaired') return false;
    final now = DateTime.now();
    if (!force &&
        _lastTokenRotateAt != null &&
        now.difference(_lastTokenRotateAt!).inSeconds < 15) {
      return false;
    }
    _lastTokenRotateAt = now;
    try {
      final uri = Uri.parse('${AppConstants.backendBaseUrl}/watch/pair/rotate-token');
      final res = await _authedRequest(
        () => _client
            .post(
              uri,
              headers: _watchApiHeaders,
              body: jsonEncode({'deviceId': _deviceId}),
            )
            .timeout(const Duration(seconds: 4)),
      );
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final newToken = data['watchAuthToken']?.toString().trim();
        if (newToken != null && newToken.isNotEmpty) {
          setWatchAuthToken(newToken);
          await _pushWatchAuthTokenToPeer();
          return true;
        }
      }
    } catch (_) {}
    return false;
  }

  void _applyVitalsMap(Map<String, dynamic> p) {
    final rawHr = (p['heartRate'] as num?)?.toInt();
    final rawSpo2 = (p['spO2'] as num?)?.toInt();
    final st = (p['steps'] as num?)?.toInt();
    final bat = (p['battery'] as num?)?.toInt();
    final off = p['isOffWrist'] as bool?;
    final svmVal = (p['svmG'] as num?)?.toDouble();
    final skinTemp = (p['skinTempC'] as num?)?.toDouble();
    final pressureHpa = (p['pressureHpa'] as num?)?.toDouble();
    final altitudeMeters = (p['altitudeMeters'] as num?)?.toDouble();
    final sensorInv = p['sensorInventory'] is Map
        ? Map<String, dynamic>.from(p['sensorInventory'] as Map)
        : (p['inventory'] is Map ? Map<String, dynamic>.from(p['inventory'] as Map) : null);

    // Giữ số đo HR/SpO2 thật gần nhất nếu gói heartbeat gửi 0 khi chưa đo xong, chỉ xóa về 0 khi off-wrist == true
    final effectiveHr = (off == true) ? 0 : (rawHr != null && rawHr > 0 ? rawHr : null);
    final effectiveSpo2 = (off == true) ? 0 : (rawSpo2 != null && rawSpo2 > 0 ? rawSpo2 : null);

    if (svmVal != null || effectiveHr != null || effectiveSpo2 != null) {
      BlackboxService.instance.recordSensorSnapshot(
        svmG: svmVal,
        heartRate: effectiveHr,
        spO2: effectiveSpo2,
        source: 'WATCH5',
      );
    }

    WearOsService.instance.updateMetrics(
      heartRate: effectiveHr,
      spO2: effectiveSpo2,
      steps: st,
      battery: (bat != null && bat >= 0) ? bat : null,
      isOffWrist: off,
      broadcast: false,
    );
    PedometerService.instance.updateFromWatch(
      steps: st,
      heartRate: effectiveHr,
      spO2: effectiveSpo2,
      battery: (bat != null && bat >= 0) ? bat : null,
      isOffWrist: off,
    );
    FallFusionEngine.instance.updateVitals(
      heartRate: effectiveHr ?? WearOsService.instance.heartRate,
      spO2: effectiveSpo2 ?? WearOsService.instance.spO2,
      isOffWrist: off ?? WearOsService.instance.isOffWrist,
    );
    SoloHealthGuardianService.instance.updateTelemetrySnapshot(
      skinTempC: skinTemp,
      pressureHpa: pressureHpa,
      altitudeMeters: altitudeMeters,
      sensorInventory: sensorInv,
    );
    final hrvRmssd = (p['hrvRmssdMs'] as num?)?.toDouble() ?? 0.0;
    final stress = (p['stressScore'] as num?)?.toInt() ?? 0;
    if (hrvRmssd > 0 || stress > 0) {
      SoloHealthGuardianService.instance.ingestRemoteCheckup(p);
    }
  }
  final StreamController<WatchPacket> _packetController =
      StreamController<WatchPacket>.broadcast();

  static bool get kIsTesting =>
      const bool.fromEnvironment('flutter.testing') ||
      (!kIsWeb && Platform.environment.containsKey('FLUTTER_TEST'));

  // Trạng thái ghép nối và thiết bị (không gán giá trị giả lập)
  bool _isPaired = false;
  WatchConnectionType _connectionType = WatchConnectionType.disconnected;
  String _deviceId = 'watch_r900_unpaired';
  String _deviceModel = 'Samsung Galaxy Watch 5 (SM-R900)';
  String _pairingCode = '';
  String? _qrPayload;
  int _latencyMs = 0;
  DateTime? _lastHeartbeatAt;
  int _fallCountdownSecondsRemaining = 0;
  Future<bool> Function()? _autoHandshakeInvoker;

  void setBleConnected({
    required String deviceId,
    required String deviceModel,
  }) {
    _deviceId = deviceId;
    _deviceModel = deviceModel;
    _isPaired = true;
    _connectionType = WatchConnectionType.localBle;
    _lastHeartbeatAt = DateTime.now();
    _latencyMs = 12;
    WearOsService.instance.setPaired(true);
    PedometerService.instance.setPaired(true);
    notifyListeners();
  }
  bool _isSyncing = false;
  bool _isCheckingStatus = false;
  bool _isAutoLinking = false;
  String? _pairedUserId;
  String? _lastPairingError;
  String? get lastPairingError => _lastPairingError;
  String? get qrPayload => _qrPayload;
  DateTime? get lastHeartbeatAt => _lastHeartbeatAt;
  int get fallCountdownSecondsRemaining => _fallCountdownSecondsRemaining;
  bool get isAutoLinking => _isAutoLinking;

  static bool isPlaceholderUserId(String? userId) {
    final clean = userId?.trim() ?? '';
    return clean.isEmpty ||
        clean == 'anonymous' ||
        clean == 'user_default' ||
        clean == 'sandbox_user';
  }

  // Lịch sử gói tin truyền thông
  WatchPacket? _lastPacket;
  final List<WatchPacket> _recentPackets = [];
  final Set<String> _processedMessageIds = <String>{};
  final List<String> _processedMessageOrder = <String>[];
  Timer? _cloudPollTimer;

  // Hồ sơ y tế thực tế đồng bộ hai chiều (Real Medical Profile - trống khi chưa nhập)
  String _medicalFullName = '';
  String _medicalBirthYear = '';
  String _medicalCitizenId = '';
  String _medicalBloodType = '';
  String _medicalAllergies = '';
  String _medicalConditions = '';
  String _medicalMedications = '';
  String _medicalEmergencyPhone = '';
  String _medicalEmergencyName = '';
  String _medicalInsuranceProvider = '';
  String _medicalInsuranceNumber = '';

  // Nhóm 34: Trạng thái phản ứng cho 7 Nghiệp vụ Đồng hồ Mở rộng
  DateTime? _syncedNextDeadline;
  int? _syncedRemainingSeconds;
  Map<String, dynamic>? _activeCheckinAlarm;
  Map<String, dynamic>? _activeJourneySnapshot;
  Map<String, dynamic>? _activeRouteDeviation;
  Map<String, dynamic>? _activeVictimRescueHud;
  Map<String, dynamic>? _activeHeroDispatch;
  Map<String, dynamic>? _activeHeroMission;
  Map<String, dynamic>? _activeHeroShieldPrompt;
  Map<String, dynamic>? _activeTourniquetAlert;
  Map<String, dynamic>? _activeDisasterAlert;
  bool _doubleTwistCheckinEnabled = true;
  bool _covertFiveTapEnabled = true;
  Future<void> Function(String profile)? _nativeSensitivityPersister;

  // Nhóm 34 Callbacks
  VoidCallback? onOpenMedicalIceRequested;
  void Function(Map<String, dynamic> alarm)? onCheckinAlarmReceived;
  void Function(Map<String, dynamic> alert)? onDisasterAlertReceived;
  void Function(Map<String, dynamic> dispatch)? onHeroDispatchReceived;
  void Function(Map<String, dynamic> hud)? onRescueHudUpdated;
  void Function(int minutes)? onWatchSnoozeReceived;
  void Function(Map<String, dynamic> ack)? onWatchDisasterSafeAckReceived;
  void Function(String action, Map<String, dynamic> payload)? onWatchHeroActionReceived;
  void Function(Map<String, dynamic> telemetry)? onWatchCprTelemetryReceived;
  void Function(Map<String, dynamic> ack)? onCovertSosAckReceived;

  DateTime? get syncedNextDeadline => _syncedNextDeadline;
  int? get syncedRemainingSeconds => _syncedRemainingSeconds;
  Map<String, dynamic>? get activeCheckinAlarm => _activeCheckinAlarm;
  Map<String, dynamic>? get activeJourneySnapshot => _activeJourneySnapshot;
  Map<String, dynamic>? get activeRouteDeviation => _activeRouteDeviation;
  Map<String, dynamic>? get activeVictimRescueHud => _activeVictimRescueHud;
  Map<String, dynamic>? get activeHeroDispatch => _activeHeroDispatch;
  Map<String, dynamic>? get activeHeroMission => _activeHeroMission;
  Map<String, dynamic>? get activeHeroShieldPrompt => _activeHeroShieldPrompt;
  Map<String, dynamic>? get activeTourniquetAlert => _activeTourniquetAlert;
  Map<String, dynamic>? get activeDisasterAlert => _activeDisasterAlert;
  bool get doubleTwistCheckinEnabled => _doubleTwistCheckinEnabled;
  bool get covertFiveTapEnabled => _covertFiveTapEnabled;

  void setDoubleTwistCheckinEnabled(bool enabled) {
    _doubleTwistCheckinEnabled = enabled;
    notifyListeners();
  }

  void setCovertFiveTapEnabled(bool enabled) {
    _covertFiveTapEnabled = enabled;
    notifyListeners();
  }

  void clearActiveCheckinAlarm() {
    _activeCheckinAlarm = null;
    notifyListeners();
  }

  void clearActiveRouteDeviation() {
    _activeRouteDeviation = null;
    notifyListeners();
  }

  void clearActiveDisasterAlert() {
    _activeDisasterAlert = null;
    notifyListeners();
  }

  void clearActiveHeroDispatch() {
    _activeHeroDispatch = null;
    notifyListeners();
  }

  void clearActiveHeroShieldPrompt() {
    _activeHeroShieldPrompt = null;
    notifyListeners();
  }

  void setNativeSensitivityPersister(Future<void> Function(String profile) persister) {
    _nativeSensitivityPersister = persister;
  }

  // Getters
  bool get isPaired => _isPaired;
  bool get isConnected =>
      _isPaired &&
      (_connectionType == WatchConnectionType.localBle ||
          _connectionType == WatchConnectionType.inMemory ||
          (_lastHeartbeatAt != null &&
              DateTime.now().difference(_lastHeartbeatAt!).inSeconds < 45));
  int get heartRate => isConnected ? WearOsService.instance.heartRate : 0;
  WatchConnectionType get connectionType => _connectionType;
  String get deviceId => _deviceId;
  String get deviceModel => _deviceModel;
  String get pairingCode => _pairingCode;
  int get latencyMs => _latencyMs;
  bool get isSyncing => _isSyncing;
  String? get pairedUserId => _pairedUserId;
  WatchPacket? get lastPacket => _lastPacket;
  List<WatchPacket> get recentPackets => List.unmodifiable(_recentPackets);
  Stream<WatchPacket> get packetStream => _packetController.stream;

  String get medicalFullName => _medicalFullName;
  String get medicalBirthYear => _medicalBirthYear;
  String get medicalCitizenId => _medicalCitizenId;
  String get medicalBloodType => _medicalBloodType;
  String get medicalAllergies => _medicalAllergies;
  String get medicalConditions => _medicalConditions;
  String get medicalMedications => _medicalMedications;
  String get medicalEmergencyPhone => _medicalEmergencyPhone;
  String get medicalEmergencyName => _medicalEmergencyName;
  String get medicalInsuranceProvider => _medicalInsuranceProvider;
  String get medicalInsuranceNumber => _medicalInsuranceNumber;

  String get connectionStatusLabel {
    if (!_isPaired) {
      if (_wearNodeCount > 0 && _isWearDataLayerConnected) {
        return 'Tìm thấy đồng hồ gần đây — Sẵn sàng tự ghép';
      }
      return 'Chưa ghép nối';
    }
    if (_connectionType == WatchConnectionType.localBle && _isWearDataLayerConnected) {
      return 'Bluetooth trực tiếp (<100ms)';
    }
    if (isConnected) {
      return _connectionType == WatchConnectionType.localBle
          ? 'Bluetooth trực tiếp'
          : 'Cloud Azure 24/7';
    }
    return 'Đang chờ đồng hồ trực tuyến';
  }

  // Chế độ chạy: Trên Đồng hồ hay Điện thoại
  bool _isRunningOnWatch = false;
  bool get isRunningOnWatch => _isRunningOnWatch;
  void setIsRunningOnWatch(bool val) {
    _isRunningOnWatch = val;
  }

  /// Định danh phần cứng duy nhất cho Galaxy Watch (SM-R900 / Wear OS) để ghép 1-1
  void configureHardwareIdentity({
    required String deviceId,
    required String deviceModel,
    required bool isWatch,
  }) {
    _isRunningOnWatch = isWatch;
    if (deviceId.isNotEmpty) {
      _deviceId = deviceId;
    }
    if (deviceModel.isNotEmpty) {
      _deviceModel = deviceModel;
    }
    _savePersistedState();
    notifyListeners();
  }

  /// Gắn userId nạn nhân thực tế vào đồng hồ để đồng bộ với TOC Web Admin
  void setActiveUserId(String? userId) {
    if (isPlaceholderUserId(userId)) return;
    if (_pairedUserId != userId) {
      // Nếu điện thoại vừa đổi sang tài khoản khác với chủ đồng hồ trước đó -> hủy trạng thái ghép cũ
      if (!_isRunningOnWatch && _isPaired && !isPlaceholderUserId(_pairedUserId)) {
        _isPaired = false;
        _connectionType = WatchConnectionType.disconnected;
        WearOsService.instance.setPaired(false);
        PedometerService.instance.setPaired(false);
      }
      _pairedUserId = userId;
      _savePersistedState();
      notifyListeners();
      if (!_isRunningOnWatch && _networkEnabled) {
        unawaited(syncMyWatchFromCloud());
      }
    }
  }

  // Các sự kiện đồng bộ tương tác thực tế 2 chiều (Bidirectional Event Callbacks)
  Future<void> Function(String mood)? onWatchCheckinReceived;
  void Function(String action, Map<String, dynamic> payload)? onWatchEmergencyReceived;
  Future<void> Function(String action, Map<String, dynamic> payload)? onOfflineEmergencyFallback;

  @visibleForTesting
  Future<bool> Function(WatchPacket packet)? cloudRelayOverrideForTest;
  void Function()? onAlertCancelledReceived;
  void Function(int remainingSeconds, String deadline)? onTimerSyncReceived;
  void Function()? onFindWatchPingReceived;
  void Function()? onFindPhonePingReceived;
  void Function()? onInstantMeasureReqReceived;
  void Function(int heartRate, int spO2)? onPrecisionMeasureResultReceived;
  void Function(Map<String, dynamic> payload)? onTocDispatchAckReceived;
  void Function(Map<String, dynamic> payload)? onRouteDeviationCheckReceived;
  void Function(Map<String, dynamic> payload)? onJourneyCheckSafeReceived;
  void Function(Map<String, dynamic> payload)? onCprSyncReceived;

  // Wear OS Data Layer & Tile native delegates (registered by WatchHardwareSensorService)
  Future<Map<String, dynamic>> Function(String path, String payloadJson)? _wearDataLayerSender;
  Future<List<Map<String, dynamic>>> Function()? _wearNodeFinder;
  Future<void> Function({
    String? deviceId,
    String? pairedUserId,
    String? userName,
    bool? isPaired,
    DateTime? nextDeadline,
  })? _wearTileSync;
  Future<void> Function(String? token)? _nativeTokenSaver;
  Future<String?> Function()? _nativeTokenReader;
  Future<void> Function({
    required String backendBaseUrl,
    String? watchAuthToken,
    String? deviceId,
    String? userId,
  })? _wearConfigSync;

  bool _isWearDataLayerConnected = false;
  int _wearNodeCount = 0;
  List<String> _wearNodeNames = const [];
  bool _fusionWired = false;

  bool get isWearDataLayerConnected => _isWearDataLayerConnected;
  int get wearNodeCount => _wearNodeCount;
  List<String> get wearNodeNames => List.unmodifiable(_wearNodeNames);

  void registerWearBridgeHandlers({
    Future<Map<String, dynamic>> Function(String path, String payloadJson)? sender,
    Future<List<Map<String, dynamic>>> Function()? nodeFinder,
    Future<void> Function({
      String? deviceId,
      String? pairedUserId,
      String? userName,
      bool? isPaired,
      DateTime? nextDeadline,
    })? tileSync,
    Future<bool> Function()? autoHandshakeInvoker,
    Future<void> Function(String? token)? nativeTokenSaver,
    Future<String?> Function()? nativeTokenReader,
    Future<void> Function({
      required String backendBaseUrl,
      String? watchAuthToken,
      String? deviceId,
      String? userId,
    })? wearConfigSync,
  }) {
    _wearDataLayerSender = sender;
    _wearNodeFinder = nodeFinder;
    _wearTileSync = tileSync;
    if (autoHandshakeInvoker != null) {
      _autoHandshakeInvoker = autoHandshakeInvoker;
    }
    if (nativeTokenSaver != null) {
      _nativeTokenSaver = nativeTokenSaver;
    }
    if (nativeTokenReader != null) {
      _nativeTokenReader = nativeTokenReader;
    }
    if (wearConfigSync != null) {
      _wearConfigSync = wearConfigSync;
    }
  }

  Future<void> refreshWearConnectedNodes() async {
    final finder = _wearNodeFinder;
    if (finder == null) return;
    try {
      final nodes = await finder();
      _wearNodeCount = nodes.length;
      _wearNodeNames = nodes
          .map((n) => n['displayName']?.toString() ?? n['id']?.toString() ?? 'WearNode')
          .toList();
      _isWearDataLayerConnected = nodes.isNotEmpty;
      if (_isWearDataLayerConnected && _isPaired && _connectionType == WatchConnectionType.disconnected) {
        _connectionType = WatchConnectionType.localBle;
        _lastHeartbeatAt = DateTime.now();
      }
      notifyListeners();
    } catch (_) {}
  }

  /// Ghép nối tự động không cần nhập mã/IP qua Wear Data Layer Bluetooth (Galaxy Watch 5)
  Future<bool> tryAutoHandshakeWithConnectedWatch({
    String? userId,
    int? dailyStepGoal,
  }) async {
    if (_isAutoLinking) return false;
    _isAutoLinking = true;
    _lastPairingError = null;
    notifyListeners();

    try {
      if (!isPlaceholderUserId(userId)) {
        _pairedUserId = userId;
      }
      await refreshWearConnectedNodes();

      if (_autoHandshakeInvoker != null && !_isRunningOnWatch) {
        await _autoHandshakeInvoker!();
      }

      if (_wearDataLayerSender != null) {
        final packet = WatchPacket.create(
          sender: WatchSender.phone,
          type: WatchPacketType.pairing,
          action: WatchAction.autoHandshakeHello,
          payload: {
            if (!isPlaceholderUserId(_pairedUserId)) 'userId': _pairedUserId,
            'backendBaseUrl': AppConstants.backendBaseUrl,
            if (_watchAuthToken != null && _watchAuthToken!.isNotEmpty)
              'watchAuthToken': _watchAuthToken,
            'dailyStepGoal': dailyStepGoal ?? PedometerService.instance.dailyGoal,
            'medicalProfile': {
              'fullName': _medicalFullName,
              'birthYear': _medicalBirthYear,
              'bloodType': _medicalBloodType,
              'allergies': _medicalAllergies,
              'conditions': _medicalConditions,
              'medications': _medicalMedications,
              'emergencyPhone': _medicalEmergencyPhone,
              'emergencyName': _medicalEmergencyName,
            },
          },
        );
        final res = await _wearDataLayerSender!(
          '/safesolo/handshake',
          jsonEncode(packet.toJson()),
        );
        if (res['sent'] == true) {
          _isWearDataLayerConnected = true;
          _lastHeartbeatAt = DateTime.now();
          if (_isPaired) {
            _connectionType = WatchConnectionType.localBle;
          }
          notifyListeners();
          return true;
        }
      }

      // Fallback nếu chưa có Bluetooth Data Layer: thử tìm thiết bị Watch cùng user trên Cloud Relay
      if (!kIsTesting && !isPlaceholderUserId(_pairedUserId)) {
        final discovered = await _discoverAvailableWatchDeviceId();
        if (discovered != null && discovered.isNotEmpty) {
          return await quickPairDevice(userId: _pairedUserId, deviceId: discovered);
        }
      }
      return false;
    } catch (e) {
      _lastPairingError = 'Không thể bắt tay tự động qua Bluetooth: $e';
      return false;
    } finally {
      _isAutoLinking = false;
      notifyListeners();
    }
  }

  StreamSubscription<WatchPacket>? _packetSub;

  void initialize() {
    _packetSub ??= _packetController.stream.listen(_handleIncomingPacket);
    ApiService.onAuthTokenChanged = (t) {
      setAuthBearerToken(t);
    };
    if ((_authBearerToken == null || _authBearerToken!.isEmpty) &&
        ApiService.currentAuthToken != null &&
        ApiService.currentAuthToken!.isNotEmpty) {
      _authBearerToken = ApiService.currentAuthToken;
    }
    PedometerService.instance.onDailyGoalChangedSync = (goal) {
      sendStepGoalSync(goal);
    };
    _ensureFusionWired();
    loadPersistedState().then((_) async {
      if (!kIsTesting) {
        if (!_isRunningOnWatch) {
          await syncMyWatchFromCloud();
        }
        _startPeriodicHealthCheck();
        _fetchLatestVitals();
        fetchMedicalProfileFromBackend();
      }
    });
  }

  void _ensureFusionWired() {
    if (_fusionWired) return;
    _fusionWired = true;
    final fusion = FallFusionEngine.instance;
    fusion.onPhase3CountdownStarted = (sec, peakSvmG, ppgNote) {
      HapticFeedback.heavyImpact();
      emitVitalsTelemetry(
        heartRate: fusion.heartRate,
        spO2: fusion.spO2,
        steps: PedometerService.instance.steps,
        battery: WearOsService.instance.battery,
        isOffWrist: fusion.isOffWrist,
        svmG: peakSvmG,
        tiltAngle: fusion.impactTiltAngle,
      );
    };
    fusion.onFalseAlarmBlocked = (phase, reason) {
      debugPrint('[WatchSyncManager] 3-Phase Fusion BLOCKED false alarm: $reason');
      emitVitalsTelemetry(
        heartRate: fusion.heartRate,
        spO2: fusion.spO2,
        steps: PedometerService.instance.steps,
        battery: WearOsService.instance.battery,
        isOffWrist: fusion.isOffWrist,
        svmG: fusion.currentSvmG,
        tiltAngle: fusion.impactTiltAngle,
      );
    };
    fusion.onConfirmedFall = (event) {
      debugPrint('[WatchSyncManager] 3-Phase Fusion CONFIRMED FALL: ${event.peakSvmG}G conf=${event.fusionConfidence}');
      WearOsService.instance.updateMetrics(
        heartRate: event.heartRateAtImpact,
        spO2: event.spO2AtImpact,
        isOffWrist: event.isOffWrist,
        broadcast: false,
      );
      emitFallAlert(
        svm: event.peakSvmG,
        tilt: event.tiltAngleDegrees,
        isSimulated: false,
        gForceWaveform: event.gForceWaveform,
        ppgWaveform: event.ppgWaveform,
        fusionMetadata: fusion.toFusionPayload(),
      );
    };
  }

  /// Khôi phục trạng thái ghép nối từ SharedPreferences
  Future<void> loadPersistedState() async {
    if (kIsTesting) return;
    try {
      await _loadMedicalState();
      final prefs = await SharedPreferences.getInstance();
      final paired = prefs.getBool(_storagePairedKey) ?? false;
      final devId = prefs.getString(_storageDeviceIdKey);
      final pCode = prefs.getString(_storagePairingCodeKey);
      final uId = prefs.getString(_storageUserIdKey);
      final wToken = prefs.getString(_storageWatchAuthTokenKey);
      final claimSecret = prefs.getString(_storageClaimSecretKey);
      final jwt = ApiService.currentAuthToken ??
          prefs.getString('safesolo_jwt_token') ??
          prefs.getString('auth_token');

      if (devId != null && devId.isNotEmpty) _deviceId = devId;
      if (pCode != null && pCode.isNotEmpty) _pairingCode = pCode;
      if (uId != null && uId.isNotEmpty) _pairedUserId = uId;
      if (wToken != null && wToken.isNotEmpty) _watchAuthToken = wToken;
      if (claimSecret != null && claimSecret.isNotEmpty) _pairingClaimSecret = claimSecret;
      if (jwt != null && jwt.isNotEmpty) _authBearerToken = jwt;

      if (_isRunningOnWatch && (_watchAuthToken == null || _watchAuthToken!.isEmpty)) {
        final nativeToken = await _nativeTokenReader?.call();
        if (nativeToken != null && nativeToken.isNotEmpty) {
          _watchAuthToken = nativeToken;
        }
      } else if (_watchAuthToken != null && _watchAuthToken!.isNotEmpty) {
        unawaited(_nativeTokenSaver?.call(_watchAuthToken));
      }

      if (paired) {
        _isPaired = true;
        _connectionType = WatchConnectionType.cloudRelay;
        WearOsService.instance.setPaired(true);
        PedometerService.instance.setPaired(true);
      }
      notifyListeners();
    } catch (e) {
      debugPrint('[WatchSyncManager] Error loading persisted state: $e');
    }
  }

  /// Lưu trạng thái ghép nối xuống SharedPreferences
  Future<void> _savePersistedState() async {
    if (kIsTesting) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_storagePairedKey, _isPaired);
      await prefs.setString(_storageDeviceIdKey, _deviceId);
      await prefs.setString(_storagePairingCodeKey, _pairingCode);
      if (_pairedUserId != null) {
        await prefs.setString(_storageUserIdKey, _pairedUserId!);
      } else {
        await prefs.remove(_storageUserIdKey);
      }
      if (_watchAuthToken != null && _watchAuthToken!.isNotEmpty) {
        await prefs.setString(_storageWatchAuthTokenKey, _watchAuthToken!);
      } else {
        await prefs.remove(_storageWatchAuthTokenKey);
      }
      if (_pairingClaimSecret != null && _pairingClaimSecret!.isNotEmpty) {
        await prefs.setString(_storageClaimSecretKey, _pairingClaimSecret!);
      } else {
        await prefs.remove(_storageClaimSecretKey);
      }
    } catch (e) {
      debugPrint('[WatchSyncManager] Error saving persisted state: $e');
    }
  }

  void _updateMedicalProfileFromMap(Map<String, dynamic> data) {
    if (data['fullName'] != null && (data['fullName'] as String).isNotEmpty) {
      _medicalFullName = data['fullName'] as String;
    }
    if (data['birthYear'] != null && (data['birthYear'] as String).isNotEmpty) {
      _medicalBirthYear = data['birthYear'] as String;
    }
    if (data['citizenId'] != null && (data['citizenId'] as String).isNotEmpty) {
      _medicalCitizenId = data['citizenId'] as String;
    }
    if (data['bloodType'] != null && (data['bloodType'] as String).isNotEmpty) {
      _medicalBloodType = data['bloodType'] as String;
    }
    if (data['allergies'] != null && (data['allergies'] as String).isNotEmpty) {
      _medicalAllergies = data['allergies'] as String;
    }
    if (data['conditions'] != null && (data['conditions'] as String).isNotEmpty) {
      _medicalConditions = data['conditions'] as String;
    }
    if (data['medications'] != null && (data['medications'] as String).isNotEmpty) {
      _medicalMedications = data['medications'] as String;
    }
    if (data['emergencyPhone'] != null && (data['emergencyPhone'] as String).isNotEmpty) {
      _medicalEmergencyPhone = data['emergencyPhone'] as String;
    } else if (data['emergencyContactPhone'] != null && (data['emergencyContactPhone'] as String).isNotEmpty) {
      _medicalEmergencyPhone = data['emergencyContactPhone'] as String;
    }
    if (data['emergencyName'] != null && (data['emergencyName'] as String).isNotEmpty) {
      _medicalEmergencyName = data['emergencyName'] as String;
    } else if (data['emergencyContactName'] != null && (data['emergencyContactName'] as String).isNotEmpty) {
      _medicalEmergencyName = data['emergencyContactName'] as String;
    }
    if (data['insuranceProvider'] != null && (data['insuranceProvider'] as String).isNotEmpty) {
      _medicalInsuranceProvider = data['insuranceProvider'] as String;
    }
    if (data['insuranceNumber'] != null && (data['insuranceNumber'] as String).isNotEmpty) {
      _medicalInsuranceNumber = data['insuranceNumber'] as String;
    }
    _saveMedicalState();
    notifyListeners();
  }

  Future<void> _saveMedicalState() async {
    if (kIsTesting) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('safesolo_med_name', _medicalFullName);
      await prefs.setString('safesolo_med_birth', _medicalBirthYear);
      await prefs.setString('safesolo_med_citizen', _medicalCitizenId);
      await prefs.setString('safesolo_med_blood', _medicalBloodType);
      await prefs.setString('safesolo_med_allergy', _medicalAllergies);
      await prefs.setString('safesolo_med_cond', _medicalConditions);
      await prefs.setString('safesolo_med_drugs', _medicalMedications);
      await prefs.setString('safesolo_med_phone', _medicalEmergencyPhone);
      await prefs.setString('safesolo_med_ename', _medicalEmergencyName);
      await prefs.setString('safesolo_med_ins_prov', _medicalInsuranceProvider);
      await prefs.setString('safesolo_med_ins_num', _medicalInsuranceNumber);
    } catch (_) {}
  }

  Future<void> _loadMedicalState() async {
    if (kIsTesting) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      _medicalFullName = prefs.getString('safesolo_med_name') ?? _medicalFullName;
      _medicalBirthYear = prefs.getString('safesolo_med_birth') ?? _medicalBirthYear;
      _medicalCitizenId = prefs.getString('safesolo_med_citizen') ?? _medicalCitizenId;
      _medicalBloodType = prefs.getString('safesolo_med_blood') ?? _medicalBloodType;
      _medicalAllergies = prefs.getString('safesolo_med_allergy') ?? _medicalAllergies;
      _medicalConditions = prefs.getString('safesolo_med_cond') ?? _medicalConditions;
      _medicalMedications = prefs.getString('safesolo_med_drugs') ?? _medicalMedications;
      _medicalEmergencyPhone = prefs.getString('safesolo_med_phone') ?? _medicalEmergencyPhone;
      _medicalEmergencyName = prefs.getString('safesolo_med_ename') ?? _medicalEmergencyName;
      _medicalInsuranceProvider = prefs.getString('safesolo_med_ins_prov') ?? _medicalInsuranceProvider;
      _medicalInsuranceNumber = prefs.getString('safesolo_med_ins_num') ?? _medicalInsuranceNumber;
    } catch (_) {}
  }

  /// Tải hồ sơ y tế từ Backend Cloud Relay
  Future<void> fetchMedicalProfileFromBackend() async {
    if (!_networkEnabled) return;
    try {
      final uri = Uri.parse('${AppConstants.backendBaseUrl}/watch/medical-profile/$_deviceId');
      final res = await _authedRequest(
        () => _client.get(uri, headers: _watchApiHeaders).timeout(const Duration(seconds: 3)),
      );
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final med = data['medical'] as Map<String, dynamic>?;
        if (med != null) {
          _updateMedicalProfileFromMap(med);
        }
      }
    } catch (_) {}
  }

  /// Gửi hồ sơ y tế từ Điện thoại sang Đồng hồ
  Future<void> sendMedicalProfileSync({
    required String fullName,
    required String birthYear,
    required String citizenId,
    required String bloodType,
    required String allergies,
    required String conditions,
    required String medications,
    required String emergencyPhone,
    required String emergencyName,
    required String insuranceProvider,
    required String insuranceNumber,
  }) async {
    final payload = {
      'fullName': fullName,
      'birthYear': birthYear,
      'citizenId': citizenId,
      'bloodType': bloodType,
      'allergies': allergies,
      'conditions': conditions,
      'medications': medications,
      'emergencyPhone': emergencyPhone,
      'emergencyName': emergencyName,
      'insuranceProvider': insuranceProvider,
      'insuranceNumber': insuranceNumber,
    };
    _updateMedicalProfileFromMap(payload);

    await sendPacket(WatchPacket.create(
      sender: WatchSender.phone,
      type: WatchPacketType.command,
      action: WatchAction.medicalProfileSync,
      payload: payload,
    ));

    if (_networkEnabled) {
      try {
        final uri = Uri.parse('${AppConstants.backendBaseUrl}/watch/medical-profile/$_deviceId');
        await _authedRequest(
          () => _client
              .post(
                uri,
                headers: _watchApiHeaders,
                body: jsonEncode({'medical': payload}),
              )
              .timeout(const Duration(seconds: 3)),
        );
      } catch (_) {}
    }
  }

  /// Đo độ trễ RTT thực tế tới Host IP
  Future<bool> pingHost([String? targetUrl]) async {
    final start = DateTime.now().millisecondsSinceEpoch;
    try {
      final url = targetUrl ?? '${AppConstants.backendBaseUrl}/health';
      final res = await _client
          .get(Uri.parse(url), headers: _watchApiHeaders)
          .timeout(const Duration(seconds: 3));
      final end = DateTime.now().millisecondsSinceEpoch;
      _latencyMs = (end - start).clamp(5, 999);
      notifyListeners();
      return res.statusCode >= 200 && res.statusCode < 400;
    } catch (_) {
      final end = DateTime.now().millisecondsSinceEpoch;
      _latencyMs = (end - start).clamp(50, 999);
      notifyListeners();
      return false;
    }
  }

  void _startPeriodicHealthCheck() {
    _cloudPollTimer?.cancel();
    if (kIsTesting) return;
    _cloudPollTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      _fetchLatestVitals();
    });
  }

  Future<void> _fetchLatestVitals() async {
    if (!_networkEnabled) return;
    // Chặn lỗi ghép ngầm: Điện thoại chưa ghép nối 1-1 thì không tự ý poll & nhận nhầm đồng hồ khác
    if (!_isRunningOnWatch && !_isPaired) return;
    if (_isRunningOnWatch) {
      await checkWatchPairingStatus();
    }
    final start = DateTime.now().millisecondsSinceEpoch;
    try {
      final uri = Uri.parse('${AppConstants.backendBaseUrl}/watch/vitals/$_deviceId');
      final res = await _authedRequest(
        () => _client.get(uri, headers: _watchApiHeaders).timeout(const Duration(seconds: 3)),
      );
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final end = DateTime.now().millisecondsSinceEpoch;
        _latencyMs = (end - start).clamp(12, 450);

        final vitals = data['vitals'] as Map<String, dynamic>?;
        final serverPaired = data['paired'] == true;
        final isOnline = vitals?['isOnline'] == true;
        if (vitals != null && (serverPaired || _isRunningOnWatch)) {
          _applyVitalsMap(vitals);
          if (_isPaired) {
            if (isOnline) {
              _lastHeartbeatAt = DateTime.now();
              if (!_isWearDataLayerConnected) {
                _connectionType = WatchConnectionType.cloudRelay;
              }
            } else if (_connectionType != WatchConnectionType.localBle) {
              _lastHeartbeatAt = null;
            }
          }
        }
        notifyListeners();
      }

      // 2. Lấy các lệnh chờ điều phối hai chiều từ Backend (Command Queue Polling)
      final target = _isRunningOnWatch ? 'watch' : 'phone';
      final cmdUri = Uri.parse('${AppConstants.backendBaseUrl}/watch/commands/$_deviceId?target=$target');
      final cmdRes = await _authedRequest(
        () => _client.get(cmdUri, headers: _watchApiHeaders).timeout(const Duration(seconds: 2)),
      );
      if (cmdRes.statusCode == 200) {
        final cmdData = jsonDecode(cmdRes.body) as Map<String, dynamic>;
        final commands = cmdData['commands'] as List<dynamic>? ?? [];
        for (final raw in commands) {
          if (raw is Map<String, dynamic>) {
            final packet = WatchPacket.fromJson(raw);
            _handleIncomingPacket(packet);
          }
        }
        if (_isRunningOnWatch && cmdData['timer'] != null) {
          final timerMap = cmdData['timer'] as Map<String, dynamic>;
          final remaining = timerMap['remainingSeconds'] as int?;
          final deadline = timerMap['deadline'] as String?;
          if (remaining != null) {
            onTimerSyncReceived?.call(remaining, deadline ?? '');
          }
        }
      }
    } catch (_) {}
  }

  void stopPeriodicChecks() {
    _cloudPollTimer?.cancel();
    _cloudPollTimer = null;
  }

  /// 1. TẠO MÃ GHÉP NỐI + QR THẬT TRÊN ĐỒNG HỒ
  Future<String> requestNewPairingCode({String? deviceId}) async {
    if (deviceId != null) _deviceId = deviceId;
    _isSyncing = true;
    _lastPairingError = null;
    notifyListeners();

    if (!_networkEnabled) {
      final rnd = (100000 + DateTime.now().microsecond % 900000).toString();
      _pairingCode = '${rnd.substring(0, 3)}-${rnd.substring(3)}';
      _qrPayload = 'safesolo://watch-pair?code=$rnd&deviceId=$_deviceId';
      _connectionType = WatchConnectionType.inMemory;
      _isSyncing = false;
      notifyListeners();
      return _pairingCode;
    }

    try {
      final uri = Uri.parse('${AppConstants.backendBaseUrl}/watch/pair/request-code');
      final res = await _client.post(
        uri,
        headers: _watchApiHeaders,
        body: jsonEncode({
          'deviceId': _deviceId,
          'deviceModel': _deviceModel,
        }),
      ).timeout(const Duration(seconds: 4));

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final rawCode = data['code']?.toString() ?? '';
        final claimSecret = data['claimSecret']?.toString().trim();
        if (claimSecret != null && claimSecret.isNotEmpty) {
          _pairingClaimSecret = claimSecret;
          _savePersistedState();
        }
        if (rawCode.length >= 6) {
          _pairingCode = '${rawCode.substring(0, 3)}-${rawCode.substring(3)}';
          _qrPayload = data['qrPayload']?.toString() ??
              'safesolo://watch-pair?code=$rawCode&deviceId=$_deviceId';
          _connectionType = WatchConnectionType.cloudRelay;
        }
      } else {
        _lastPairingError = 'Không thể cấp mã ghép nối (HTTP ${res.statusCode}).';
      }
    } catch (e) {
      _lastPairingError = 'Không kết nối được máy chủ Azure để tạo mã QR/PIN.';
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
    return _pairingCode;
  }

  /// 2. ĐIỆN THOẠI XÁC NHẬN MÃ GHÉP NỐI TỪ ĐỒNG HỒ (RÀNG BUỘC 1-1 NGHIÊM NGẶT)
  Future<bool> verifyPairingCode(String code, {required String userId}) async {
    _isSyncing = true;
    _lastPairingError = null;
    notifyListeners();

    if (!_networkEnabled) {
      _isPaired = true;
      _pairedUserId = userId;
      _connectionType = WatchConnectionType.inMemory;
      _lastHeartbeatAt = DateTime.now();
      _pairingCode = code;
      WearOsService.instance.setPaired(true);
      PedometerService.instance.setPaired(true);
      _broadcastInternal(WatchPacket.create(
        sender: WatchSender.phone,
        type: WatchPacketType.pairing,
        action: WatchAction.pairConfirmed,
        payload: {'userId': userId, 'deviceId': _deviceId},
      ));
      _isSyncing = false;
      notifyListeners();
      return true;
    }

    final cleanCode = code.replaceAll('-', '').trim();
    if (cleanCode.length != 6) {
      _lastPairingError = 'Mã ghép nối phải gồm đúng 6 chữ số.';
      _isSyncing = false;
      notifyListeners();
      return false;
    }

    try {
      final uri = Uri.parse('${AppConstants.backendBaseUrl}/watch/pair/verify-code');
      final res = await _authedRequest(
        () => _client
            .post(
              uri,
              headers: _watchApiHeaders,
              body: jsonEncode({
                'code': cleanCode,
                'userId': userId,
              }),
            )
            .timeout(const Duration(seconds: 5)),
      );

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        _isPaired = true;
        _pairedUserId = userId;
        _connectionType = WatchConnectionType.cloudRelay;
        _lastHeartbeatAt = DateTime.now();
        _deviceId = data['deviceId'] as String? ?? _deviceId;
        final issuedWatchToken = data['watchAuthToken'] as String?;
        if (issuedWatchToken != null && issuedWatchToken.isNotEmpty) {
          setWatchAuthToken(issuedWatchToken);
          unawaited(_pushWatchAuthTokenToPeer());
        }
        _latencyMs = 32;

        WearOsService.instance.setPaired(true);
        PedometerService.instance.setPaired(true);

        _broadcastInternal(WatchPacket.create(
          sender: WatchSender.phone,
          type: WatchPacketType.pairing,
          action: WatchAction.pairConfirmed,
          payload: {'userId': userId, 'deviceId': _deviceId},
        ));

        _savePersistedState();
        _isSyncing = false;
        notifyListeners();
        _startPeriodicHealthCheck();
        _fetchLatestVitals();
        return true;
      }

      try {
        final errData = jsonDecode(res.body) as Map<String, dynamic>;
        _lastPairingError = errData['message'] as String? ?? 'Mã ghép nối không hợp lệ hoặc đã hết hạn.';
      } catch (_) {
        _lastPairingError = 'Mã ghép nối không hợp lệ hoặc đã hết hạn.';
      }
      _isSyncing = false;
      notifyListeners();
      return false;
    } catch (_) {
      _lastPairingError = 'Không kết nối được máy chủ Azure để xác thực mã ghép nối.';
      _isSyncing = false;
      notifyListeners();
      return false;
    }
  }

  /// Tự động tìm deviceId đồng hồ thật đang phát OTP / online để ghép nối chính xác 1-1
  Future<String?> _discoverAvailableWatchDeviceId() async {
    try {
      final discoverUri = Uri.parse('${AppConstants.backendBaseUrl}/watch/pair/discover');
      final dRes = await _client.get(discoverUri, headers: _watchApiHeaders).timeout(const Duration(seconds: 2));
      if (dRes.statusCode == 200) {
        final dJson = jsonDecode(dRes.body) as Map<String, dynamic>;
        final devs = dJson['devices'] as List<dynamic>? ?? [];
        final free = devs.cast<Map>().where((d) => d['alreadyPaired'] != true).toList();
        if (free.isNotEmpty) {
          return free.first['deviceId']?.toString();
        }
      }
    } catch (_) {}

    try {
      final myUri = Uri.parse('${AppConstants.backendBaseUrl}/watch/pair/my-watch');
      final mRes = await _authedRequest(
        () => _client.get(myUri, headers: _watchApiHeaders).timeout(const Duration(seconds: 2)),
      );
      if (mRes.statusCode == 200) {
        final mJson = jsonDecode(mRes.body) as Map<String, dynamic>;
        final dev = mJson['device'];
        if (mJson['paired'] == true && dev is Map && dev['deviceId'] != null) {
          return dev['deviceId'].toString();
        }
      }
    } catch (_) {}
    return null;
  }

  /// 2b. GHÉP NỐI NHANH 1-CHẠM (QUICK PAIR 1-1)
  Future<bool> quickPairDevice({String? userId, String? deviceId}) async {
    _isSyncing = true;
    _lastPairingError = null;
    notifyListeners();

    if (deviceId != null) _deviceId = deviceId;
    final uId = userId ?? _pairedUserId ?? 'user_default';
    _pairedUserId = uId;

    if (!_networkEnabled) {
      _isPaired = true;
      _connectionType = WatchConnectionType.inMemory;
      _lastHeartbeatAt = DateTime.now();
      WearOsService.instance.setPaired(true);
      PedometerService.instance.setPaired(true);
      _isSyncing = false;
      _broadcastInternal(WatchPacket.create(
        sender: WatchSender.phone,
        type: WatchPacketType.pairing,
        action: WatchAction.pairConfirmed,
        payload: {'userId': uId, 'deviceId': _deviceId, 'auto': true},
      ));
      _savePersistedState();
      notifyListeners();
      return true;
    }

    if (deviceId == null || deviceId.isEmpty) {
      final discovered = await _discoverAvailableWatchDeviceId();
      if (discovered != null && discovered.isNotEmpty) {
        _deviceId = discovered;
      } else {
        _lastPairingError = 'Không tìm thấy Galaxy Watch 5 trực tuyến hoặc Bluetooth để ghép nối.';
        _isSyncing = false;
        notifyListeners();
        return false;
      }
    }

    try {
      final uri = Uri.parse('${AppConstants.backendBaseUrl}/watch/pair/auto-pair');
      final res = await _authedRequest(
        () => _client
            .post(
              uri,
              headers: _watchApiHeaders,
              body: jsonEncode({
                'deviceId': _deviceId,
                'deviceModel': _deviceModel,
                'userId': uId,
              }),
            )
            .timeout(const Duration(seconds: 5)),
      );

      if (res.statusCode == 200) {
        try {
          final data = jsonDecode(res.body) as Map<String, dynamic>;
          final issuedWatchToken = data['watchAuthToken'] as String?;
          if (issuedWatchToken != null && issuedWatchToken.isNotEmpty) {
            setWatchAuthToken(issuedWatchToken);
            unawaited(_pushWatchAuthTokenToPeer());
          }
        } catch (_) {}
        _isPaired = true;
        _lastHeartbeatAt = DateTime.now();
        _connectionType = _isWearDataLayerConnected
            ? WatchConnectionType.localBle
            : WatchConnectionType.cloudRelay;
        _latencyMs = _isWearDataLayerConnected ? 18 : 24;
      } else {
        try {
          final errData = jsonDecode(res.body) as Map<String, dynamic>;
          _lastPairingError = errData['message'] as String? ?? 'Không thể ghép nối đồng hồ (HTTP ${res.statusCode}).';
        } catch (_) {
          _lastPairingError = 'Không thể ghép nối đồng hồ với tài khoản hiện tại.';
        }
        _isPaired = false;
        _isSyncing = false;
        notifyListeners();
        return false;
      }
    } catch (_) {
      // Nếu Bluetooth Data Layer đang kết nối thật thì vẫn cho phép đồng bộ cục bộ
      if (_isWearDataLayerConnected) {
        _isPaired = true;
        _connectionType = WatchConnectionType.localBle;
        _lastHeartbeatAt = DateTime.now();
      } else {
        _lastPairingError = 'Không kết nối được máy chủ Azure hoặc Bluetooth đồng hồ.';
        _isSyncing = false;
        notifyListeners();
        return false;
      }
    }

    WearOsService.instance.setPaired(true);
    PedometerService.instance.setPaired(true);
    _savePersistedState();
    _isSyncing = false;

    _broadcastInternal(WatchPacket.create(
      sender: WatchSender.phone,
      type: WatchPacketType.pairing,
      action: WatchAction.pairConfirmed,
      payload: {'userId': uId, 'deviceId': _deviceId, 'auto': true},
    ));

    notifyListeners();
    _startPeriodicHealthCheck();
    _fetchLatestVitals();
    return true;
  }

  /// 2c. HỦY GHÉP NỐI THIẾT BỊ (CHÍNH CHỦ)
  Future<void> unpairDevice() async {
    final prevOwnerId = _pairedUserId;
    final prevWatchToken = _watchAuthToken;
    _isPaired = false;
    _connectionType = WatchConnectionType.disconnected;
    stopPeriodicChecks();
    WearOsService.instance.setPaired(false);
    PedometerService.instance.setPaired(false);

    if (_networkEnabled) {
      try {
        final uri = Uri.parse('${AppConstants.backendBaseUrl}/watch/pair/unpair');
        await _authedRequest(
          () => _client
              .post(
                uri,
                headers: {
                  ..._watchApiHeaders,
                  if (prevWatchToken != null && prevWatchToken.isNotEmpty)
                    'X-Watch-Token': prevWatchToken,
                },
                body: jsonEncode({
                  'deviceId': _deviceId,
                  if (!isPlaceholderUserId(prevOwnerId)) 'userId': prevOwnerId,
                }),
              )
              .timeout(const Duration(seconds: 2)),
        );
      } catch (_) {}
    }

    _pairingClaimSecret = null;
    setWatchAuthToken(null);

    _broadcastInternal(WatchPacket.create(
      sender: WatchSender.phone,
      type: WatchPacketType.pairing,
      action: WatchAction.alertCancelled,
      payload: {'deviceId': _deviceId, 'unpaired': true},
    ));

    notifyListeners();
  }

  /// 2d. ĐỒNG HỒ KIỂM TRA TRẠNG THÁI GHÉP NỐI TỪ BACKEND (TỰ ĐỒNG BỘ CHỦ SỞ HỮU 1-1 + CLAIM X-WATCH-TOKEN 1 LẦN)
  Future<bool> checkWatchPairingStatus() async {
    if (!_networkEnabled) return _isPaired;
    if (_isCheckingStatus) return _isPaired;
    _isCheckingStatus = true;
    try {
      final uri = Uri.parse('${AppConstants.backendBaseUrl}/watch/pair/status/$_deviceId');
      final headers = <String, String>{
        ..._watchApiHeaders,
        if (_pairingClaimSecret != null && _pairingClaimSecret!.isNotEmpty)
          'X-Watch-Claim-Secret': _pairingClaimSecret!,
      };
      final res = await _client
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 2));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final paired = data['paired'] as bool? ?? false;
        final serverUserId = data['userId']?.toString();
        final claimedToken = data['watchAuthToken']?.toString().trim();
        bool changed = false;
        if (claimedToken != null && claimedToken.isNotEmpty) {
          _pairingClaimSecret = null;
          setWatchAuthToken(claimedToken);
          changed = true;
        }
        if (!isPlaceholderUserId(serverUserId) && _pairedUserId != serverUserId) {
          _pairedUserId = serverUserId;
          changed = true;
          fetchMedicalProfileFromBackend();
        }
        if (_isPaired != paired) {
          _isPaired = paired;
          _connectionType = paired ? WatchConnectionType.cloudRelay : WatchConnectionType.disconnected;
          WearOsService.instance.setPaired(paired);
          PedometerService.instance.setPaired(paired);
          changed = true;
        }
        if (changed) {
          _savePersistedState();
          notifyListeners();
          if (claimedToken != null && claimedToken.isNotEmpty && _isRunningOnWatch) {
            unawaited(fetchActiveWatchContext());
            unawaited(fetchMedicalProfileFromBackend());
          }
        }
        return _isPaired;
      }
    } catch (_) {
    } finally {
      _isCheckingStatus = false;
    }
    return _isPaired;
  }

  /// 3. GỬI GÓI TIN SSWP ĐI (Ưu tiên Wear OS Data Layer Bluetooth < 100ms, song song Cloud Relay)
  Future<void> sendPacket(WatchPacket packet) async {
    final enrichedPayload = <String, dynamic>{
      ...packet.payload,
      if (!packet.payload.containsKey('deviceId')) 'deviceId': _deviceId,
      if (_pairedUserId != null && !packet.payload.containsKey('userId')) 'userId': _pairedUserId,
    };
    final outgoing = WatchPacket(
      protocol: packet.protocol,
      messageId: packet.messageId,
      timestamp: packet.timestamp,
      sender: packet.sender,
      type: packet.type,
      action: packet.action,
      payload: enrichedPayload,
    );
    _lastPacket = outgoing;
    _addPacketToHistory(outgoing);

    // Phát nội bộ trước để UI phản hồi ngay (0ms latency)
    _packetController.add(outgoing);

    final serialized = jsonEncode(outgoing.toJson());

    // Tầng ưu tiên 1 (< 100ms): Wear OS Data Layer (MessageClient) trực tiếp qua Bluetooth
    if (!kIsTesting && _wearDataLayerSender != null) {
      try {
        final btRes = await _wearDataLayerSender!('/safesolo/packet', serialized);
        if (btRes['sent'] == true) {
          _isWearDataLayerConnected = true;
          _connectionType = WatchConnectionType.localBle;
          final latVal = btRes['latencyMs'];
          if (latVal is int && latVal >= 0) {
            _latencyMs = latVal;
          }
        }
      } catch (e) {
        debugPrint('[WatchSyncManager] Wear Data Layer BT send error: $e');
      }
    }

    // Tầng 2: Đồng bộ lên Cloud Relay (nếu Watch đang mất Wi-Fi ngoài đường, Phone đã nhận qua BT sẽ tự relay bước dưới)
    if (_networkEnabled &&
        outgoing.action != WatchAction.watchAuthTokenSync &&
        outgoing.action != WatchAction.watchAuthRefreshReq) {
      try {
        final uri = Uri.parse('${AppConstants.backendBaseUrl}/watch/packet');
        await _authedRequest(
          () => _client
              .post(
                uri,
                headers: _watchApiHeaders,
                body: serialized,
              )
              .timeout(const Duration(seconds: 3)),
        );
      } catch (e) {
        debugPrint('[WatchSyncManager] Error sending packet to backend: $e');
      }
    }

    notifyListeners();
  }

  /// Tiếp nhận gói tin trực tiếp từ Android Wear OS Data Layer / Watch Tile
  Future<void> handleNativeWearBridgeEvent(Map<String, dynamic> event) async {
    final sensorType = event['sensorType'] as String?;
    if (sensorType == 'WEAR_TILE_ACTION' || sensorType == 'WEAR_LAUNCH_ACTION') {
      final action = event['action'] as String? ?? '';
      if (action == WatchAction.deadmanCheckin) {
        emitDeadmanCheckin(mood: 'Wear OS Tile 1-chạm', userId: _pairedUserId);
      } else if (action == WatchAction.hardwareSos) {
        emitHardwareSos(userId: _pairedUserId);
      } else if (action == 'OPEN_MEDICAL_ICE') {
        onOpenMedicalIceRequested?.call();
      }
      return;
    }

    if (sensorType == 'FALL_COUNTDOWN_STARTED') {
      final sec = (event['countdownSec'] as num?)?.toInt() ?? 15;
      final peakG = (event['peakSvmG'] as num?)?.toDouble() ?? 2.8;
      _fallCountdownSecondsRemaining = sec;
      if (_isRunningOnWatch) {
        emitFallCountdownStarted(countdownSec: sec, peakSvmG: peakG);
      }
      notifyListeners();
      return;
    }

    if (sensorType == 'FALL_FUSION_CANCELLED') {
      _fallCountdownSecondsRemaining = 0;
      notifyListeners();
      return;
    }

    if (sensorType == 'WATCH_AUTH_TOKEN_SYNCED') {
      final token = event['watchAuthToken']?.toString().trim();
      final uid = event['userId']?.toString().trim();
      final watchDevId = event['deviceId']?.toString().trim();
      if (watchDevId != null && watchDevId.isNotEmpty) _deviceId = watchDevId;
      if (!isPlaceholderUserId(uid)) _pairedUserId = uid;
      if (token != null && token.isNotEmpty) {
        _pairingClaimSecret = null;
        setWatchAuthToken(token);
      }
      _isPaired = true;
      _isWearDataLayerConnected = true;
      _connectionType = WatchConnectionType.localBle;
      _lastHeartbeatAt = DateTime.now();
      WearOsService.instance.setPaired(true);
      PedometerService.instance.setPaired(true);
      _savePersistedState();
      notifyListeners();
      if (_isRunningOnWatch) {
        unawaited(fetchActiveWatchContext());
        unawaited(fetchMedicalProfileFromBackend());
      }
      return;
    }

    if (sensorType == 'WATCH_AUTH_REFRESH_REQUIRED') {
      if (_isRunningOnWatch) {
        await _requestWatchAuthRefreshFromPhone();
      }
      return;
    }

    if (sensorType == 'AUTO_HANDSHAKE_RECEIVED') {
      final watchDevId = event['deviceId']?.toString() ?? '';
      final uId = event['userId']?.toString();
      if (watchDevId.isNotEmpty) _deviceId = watchDevId;
      if (!isPlaceholderUserId(uId)) _pairedUserId = uId;
      _isPaired = true;
      _isWearDataLayerConnected = true;
      _connectionType = WatchConnectionType.localBle;
      _lastHeartbeatAt = DateTime.now();
      WearOsService.instance.setPaired(true);
      PedometerService.instance.setPaired(true);
      _savePersistedState();
      notifyListeners();
      return;
    }

    final payloadJson = event['payloadJson'] as String?;
    if (payloadJson == null || payloadJson.isEmpty) return;

    try {
      final decoded = jsonDecode(payloadJson);
      if (decoded is! Map) return;
      final packet = WatchPacket.fromJson(Map<String, dynamic>.from(decoded));

      _isWearDataLayerConnected = true;
      _connectionType = WatchConnectionType.localBle;
      _lastHeartbeatAt = DateTime.now();
      final rawTs = event['timestamp'] as int?;
      if (rawTs != null) {
        _latencyMs = (DateTime.now().millisecondsSinceEpoch - rawTs).clamp(1, 200);
      }

      // Xử lý nội bộ gói đồng bộ/xin lại X-Watch-Token (KHÔNG đẩy lên Cloud / KHÔNG lưu vào _recentPackets)
      if (packet.action == WatchAction.watchAuthTokenSync) {
        if (_isRunningOnWatch) {
          final incomingTok = packet.payload['watchAuthToken']?.toString().trim();
          final incomingUid = packet.payload['userId']?.toString().trim();
          final incomingDev = packet.payload['deviceId']?.toString().trim();
          if (incomingDev != null && incomingDev.isNotEmpty) _deviceId = incomingDev;
          if (!isPlaceholderUserId(incomingUid)) _pairedUserId = incomingUid;
          if (incomingTok != null && incomingTok.isNotEmpty) {
            _pairingClaimSecret = null;
            setWatchAuthToken(incomingTok);
          }
          _isPaired = true;
          WearOsService.instance.setPaired(true);
          PedometerService.instance.setPaired(true);
          notifyListeners();
        }
        return;
      }

      if (packet.action == WatchAction.watchAuthRefreshReq) {
        if (!_isRunningOnWatch) {
          final reqDevId = packet.payload['deviceId']?.toString().trim();
          if (reqDevId != null && reqDevId.isNotEmpty && _deviceId == 'watch_r900_unpaired') {
            _deviceId = reqDevId;
          }
          final rotated = await rotateAndPushWatchAuthToken();
          if (!rotated && _watchAuthToken != null && _watchAuthToken!.isNotEmpty) {
            await _pushWatchAuthTokenToPeer();
          }
        }
        return;
      }

      // 1. Đẩy vào luồng xử lý sự kiện Watch <-> Phone ngay lập tức (< 100ms BT)
      _broadcastInternal(packet);
      _handleIncomingPacket(packet);

      // 2. Nếu đây là Điện thoại nhận gói tin từ Watch qua Bluetooth ngoài đường:
      //    Tự động chuyển tiếp (relay) lên Backend; nếu mất mạng hoàn toàn & là SOS -> kích hoạt SMS fallback!
      if (!_isRunningOnWatch && packet.sender == WatchSender.watch && (_networkEnabled || cloudRelayOverrideForTest != null)) {
        bool relayOk = false;
        try {
          if (cloudRelayOverrideForTest != null) {
            relayOk = await cloudRelayOverrideForTest!(packet);
          } else {
            final uri = Uri.parse('${AppConstants.backendBaseUrl}/watch/packet');
            final resp = await _authedRequest(
              () => _client
                  .post(
                    uri,
                    headers: _watchApiHeaders,
                    body: jsonEncode(packet.toJson()),
                  )
                  .timeout(const Duration(seconds: 3)),
            );
            relayOk = resp.statusCode >= 200 && resp.statusCode < 300;
          }
        } catch (e) {
          debugPrint('[WatchSyncManager] BT->Cloud relay offline ($e)');
        }

        const emergencyActions = {
          WatchAction.fallDetected,
          WatchAction.softCollapseDetected,
          WatchAction.accidentCrash,
          WatchAction.freeFallImpact,
          WatchAction.hardwareSos,
          WatchAction.duressSos,
          WatchAction.cardiacDistress,
          WatchAction.restingHrAnomaly,
          WatchAction.strokeGoldenHourEmergency,
          WatchAction.hypoxiaRisk,
        };
        if (!relayOk && emergencyActions.contains(packet.action)) {
          debugPrint('[WatchSyncManager] Offline BT SOS -> invoking Phone SmsManager fallback!');
          await onOfflineEmergencyFallback?.call(packet.action, packet.payload);
        }
      }
    } catch (e) {
      debugPrint('[WatchSyncManager] handleNativeWearBridgeEvent parse error: $e');
    }
  }

  void _addPacketToHistory(WatchPacket packet) {
    _recentPackets.insert(0, packet);
    if (_recentPackets.length > 30) {
      _recentPackets.removeLast();
    }
  }

  void _broadcastInternal(WatchPacket packet) {
    _lastPacket = packet;
    _addPacketToHistory(packet);
    _packetController.add(packet);
    notifyListeners();
  }

  bool _markMessageProcessed(String messageId) {
    if (messageId.isEmpty) return true;
    if (!_processedMessageIds.add(messageId)) {
      return false;
    }
    _processedMessageOrder.add(messageId);
    if (_processedMessageOrder.length > 150) {
      final oldest = _processedMessageOrder.removeAt(0);
      _processedMessageIds.remove(oldest);
    }
    return true;
  }

  /// 4. XỬ LÝ GÓI TIN ĐẾN (INCOMING PACKET HANDLER)
  void _handleIncomingPacket(WatchPacket packet) {
    // Chỉ xử lý gói tin từ thiết bị đối tác
    if (_isRunningOnWatch && packet.sender == WatchSender.watch) {
      return; // Bỏ qua gói tin do chính đồng hồ vừa phát ra
    }
    if (!_isRunningOnWatch && packet.sender == WatchSender.phone) {
      return; // Bỏ qua gói tin do chính điện thoại vừa phát ra
    }
    // Nhóm 46 Fix: Chặn vòng lặp nội bộ trên điện thoại khi chưa ghép đồng hồ thật (trừ kịch bản giả lập chủ động)
    final isSimulatedPacket = packet.payload['isSimulated'] == true;
    final isWatchEmergencyAction = packet.action == WatchAction.fallDetected ||
        packet.action == WatchAction.accidentCrash ||
        packet.action == WatchAction.freeFallImpact;
    if (!_isRunningOnWatch &&
        packet.sender == WatchSender.watch &&
        isWatchEmergencyAction &&
        !isSimulatedPacket &&
        !_isPaired) {
      debugPrint('[WatchSyncManager] Blocked unpaired phone loopback watch emergency packet: ${packet.action}');
      return;
    }
    if (!_markMessageProcessed(packet.messageId)) {
      return; // Bỏ qua gói tin trùng lặp (đã xử lý qua kênh nội bộ/poll khác)
    }

    final wearOs = WearOsService.instance;

    switch (packet.action) {
      // Nhận lệnh từ điện thoại: Tìm đồng hồ (Rung Haptic trên đồng hồ)
      case WatchAction.findWatchPing:
        HapticFeedback.heavyImpact();
        for (int i = 1; i <= 4; i++) {
          Future.delayed(Duration(milliseconds: i * 400), () => HapticFeedback.heavyImpact());
        }
        onFindWatchPingReceived?.call();
        if (packet.sender == WatchSender.toc) {
          emitCommandAck(
            ackAction: WatchAction.findWatchPing,
            status: 'VIBRATING_ON_WATCH',
            note: 'Galaxy Watch 5 đã rung chuông kiểm tra phản xạ từ lệnh TOC',
          );
        }
        debugPrint('[WatchSyncManager] Received FIND_WATCH_PING: triggering haptic vibration on watch!');
        break;

      // Nhận lệnh từ đồng hồ: Tìm điện thoại (Rung Haptic & Chuông trên điện thoại)
      case WatchAction.findPhonePing:
        HapticFeedback.heavyImpact();
        for (int i = 1; i <= 4; i++) {
          Future.delayed(Duration(milliseconds: i * 400), () => HapticFeedback.heavyImpact());
        }
        onFindPhonePingReceived?.call();
        debugPrint('[WatchSyncManager] Received FIND_PHONE_PING from watch: ringing phone!');
        break;

      // Nhận lệnh từ điện thoại: Bắt đầu chu trình đo BioActive PPG chuẩn xác
      case WatchAction.instantMeasureReq:
      case WatchAction.precisionMeasureStart:
        if (onInstantMeasureReqReceived != null) {
          onInstantMeasureReqReceived?.call();
        } else {
          wearOs.startPrecisionMeasurement(force: true);
        }
        if (packet.sender == WatchSender.toc) {
          emitCommandAck(
            ackAction: WatchAction.instantMeasureReq,
            status: 'MEASURING_BIOACTIVE_PPG',
            note: 'Galaxy Watch 5 đã nhận lệnh TOC và bắt đầu đo nhịp tim/SpO2',
          );
        }
        debugPrint('[WatchSyncManager] Received INSTANT_MEASURE_REQ: BioActive PPG measurement triggered!');
        break;

      // Nhận xác nhận điều phối cứu hộ từ Trung tâm Chỉ huy TOC lên Đồng hồ
      case WatchAction.tocDispatchAck:
        HapticFeedback.heavyImpact();
        for (int i = 1; i <= 3; i++) {
          Future.delayed(Duration(milliseconds: i * 350), () => HapticFeedback.heavyImpact());
        }
        onTocDispatchAckReceived?.call(packet.payload);
        if (packet.sender == WatchSender.toc) {
          emitCommandAck(
            ackAction: WatchAction.tocDispatchAck,
            status: 'DISPLAYED_ON_WATCH',
            note: 'Đã hiển thị thông báo cứu hộ TOC trên màn hình đồng hồ',
          );
        }
        debugPrint('[WatchSyncManager] Received TOC_DISPATCH_ACK: ${packet.payload}');
        break;

      // Xác nhận đồng hồ đã thực thi lệnh
      case WatchAction.watchCommandAck:
        debugPrint('[WatchSyncManager] Watch ACK received: ${packet.payload}');
        break;

      // Nhận kết quả đo chuẩn xác từ đồng hồ
      case WatchAction.precisionMeasureResult:
        final p = packet.payload;
        final bpm = (p['heartRate'] as num?)?.toInt();
        final spo2 = (p['spO2'] as num?)?.toInt();
        if (bpm != null || spo2 != null) {
          wearOs.updateMetrics(
            heartRate: bpm,
            spO2: spo2,
            broadcast: false,
          );
          PedometerService.instance.updateFromWatch(
            heartRate: bpm,
            spO2: spo2,
            isOffWrist: false,
          );
        }
        onPrecisionMeasureResultReceived?.call(bpm ?? 0, spo2 ?? 0);
        debugPrint('[WatchSyncManager] Received PRECISION_MEASURE_RESULT: BPM=$bpm, SpO2=$spo2%');
        break;

      // Nhận sự kiện từ đồng hồ: Điểm danh Deadman thành công
      case WatchAction.deadmanCheckin:
        final mood = packet.payload['mood'] as String? ?? 'Tuyệt vời';
        debugPrint('[WatchSyncManager] Received DEADMAN_CHECKIN from watch: resetting phone timer! Mood: $mood');
        PedometerService.instance.notifyListeners();
        onWatchCheckinReceived?.call(mood);
        break;

      // Nhận sự kiện từ đồng hồ: Té ngã / Khuỵu đột quỵ / Nhịp tim nghỉ / Giờ Vàng Đột Quỵ
      case WatchAction.fallDetected:
      case WatchAction.softCollapseDetected:
      case WatchAction.restingHrAnomaly:
      case WatchAction.strokeGoldenHourEmergency:
        debugPrint('[WatchSyncManager] Received ${packet.action} from watch: ${packet.payload}');
        onWatchEmergencyReceived?.call(packet.action, packet.payload);
        break;

      // Đồng bộ danh sách thuốc từ Phone -> Watch 5
      case WatchAction.medicationSync:
        final rawMeds = packet.payload['medications'];
        if (rawMeds is List) {
          SoloHealthGuardianService.instance.setMedicationsFromJsonList(rawMeds);
        }
        break;

      // Xác nhận đã uống thuốc từ cổ tay Watch 5 -> Phone
      case WatchAction.medicationTaken:
        final medName = packet.payload['medicationName']?.toString() ?? 'Thuốc định kỳ';
        onWatchCheckinReceived?.call('Đã uống thuốc: $medName');
        break;

      // Đồng bộ mức nhạy té ngã từ Phone -> Watch 5
      case WatchAction.fallSensitivitySync:
        final code = packet.payload['profile']?.toString().toUpperCase() ?? 'STANDARD';
        final profile = code == 'ELDERLY_HIGH'
            ? FallSensitivityProfile.elderlyHigh
            : (code == 'SPORT_STRICT'
                ? FallSensitivityProfile.sportStrict
                : FallSensitivityProfile.standard);
        FallFusionEngine.instance.setSensitivityProfile(profile);
        if (_isRunningOnWatch && _nativeSensitivityPersister != null) {
          unawaited(_nativeSensitivityPersister!(code));
        }
        break;

      // Đồng bộ bảng chẩn đoán phần cứng cảm biến Watch 5 -> Phone
      case WatchAction.sensorInventorySync:
        if (packet.payload['inventory'] is Map) {
          SoloHealthGuardianService.instance.updateSensorInventory(
            Map<String, dynamic>.from(packet.payload['inventory'] as Map),
          );
        }
        break;

      // Kết quả đo HRV/Stress 30s & BE-FAST từ Watch 5 -> Phone
      case WatchAction.hrvCheckupResult:
        SoloHealthGuardianService.instance.ingestRemoteCheckup(packet.payload);
        debugPrint('[WatchSyncManager] Received HRV_CHECKUP_RESULT');
        notifyListeners();
        break;
      case WatchAction.strokeBefastResult:
        debugPrint('[WatchSyncManager] Received ${packet.action}: ${packet.payload}');
        notifyListeners();
        break;

      // Nhận sự kiện từ đồng hồ: Tai nạn giao thông / Va chạm mạnh
      case WatchAction.accidentCrash:
      case WatchAction.freeFallImpact:
      case WatchAction.cardiacDistress:
      case WatchAction.hypoxiaRisk:
        debugPrint('[WatchSyncManager] Received ${packet.action} from watch: ${packet.payload}');
        onWatchEmergencyReceived?.call(packet.action, packet.payload);
        break;

      // Nhận sự kiện từ đồng hồ: SOS khẩn cấp
      case WatchAction.hardwareSos:
        debugPrint('[WatchSyncManager] Received HARDWARE_SOS from watch');
        onWatchEmergencyReceived?.call(packet.action, packet.payload);
        break;

      // Nhận sự kiện từ đồng hồ: Duress SOS ngầm (Silent Duress Alarm)
      case WatchAction.duressSos:
        debugPrint('[WatchSyncManager] Received DURESS_SOS from watch: Silent emergency triggered!');
        onWatchEmergencyReceived?.call(packet.action, packet.payload);
        break;

      // Nhận đồng bộ cấu hình PIN từ điện thoại sang đồng hồ
      case WatchAction.pinConfigSync:
        final sPin = packet.payload['safePin'] as String?;
        final dPin = packet.payload['duressPin'] as String?;
        wearOs.setPins(safePin: sPin, duressPin: dPin);
        debugPrint(
          '[WatchSyncManager] Received PIN_CONFIG_SYNC: '
          'safePinConfigured=${sPin != null && sPin.isNotEmpty}, '
          'duressPinConfigured=${dPin != null && dPin.isNotEmpty}',
        );
        break;

      // Nhận đồng bộ hồ sơ y tế thực tế từ điện thoại sang đồng hồ
      case WatchAction.medicalProfileSync:
        final p = packet.payload;
        if (p.isNotEmpty) {
          _updateMedicalProfileFromMap(p);
          debugPrint('[WatchSyncManager] Received MEDICAL_PROFILE_SYNC: name=${p['fullName']}, blood=${p['bloodType']}');
        }
        break;

      // Nhận đồng bộ thời gian từ điện thoại sang đồng hồ
      case WatchAction.timerSync:
        final rem = (packet.payload['remainingSeconds'] as num?)?.toInt();
        final dl = packet.payload['deadline'] as String? ?? '';
        if (rem != null) {
          _syncedRemainingSeconds = rem;
          _syncedNextDeadline = DateTime.tryParse(dl) ??
              DateTime.now().add(Duration(seconds: rem));
          onTimerSyncReceived?.call(rem, dl);
          notifyListeners();
        }
        break;

      // Nhận cập nhật sinh tồn định kỳ
      case WatchAction.vitalsUpdate:
        if (packet.sender == WatchSender.watch && _isRunningOnWatch) {
          break; // Bỏ qua gói tin do chính đồng hồ vừa phát ra nếu đang chạy trên đồng hồ
        }
        _lastHeartbeatAt = DateTime.now();
        _applyVitalsMap(packet.payload);
        notifyListeners();
        break;

      // Đếm ngược té ngã 15s trên đồng hồ trước khi phát SOS thật
      case WatchAction.fallCountdownStarted:
        _fallCountdownSecondsRemaining =
            (packet.payload['countdownSec'] as num?)?.toInt() ?? 15;
        notifyListeners();
        break;

      // Đồng bộ mục tiêu bước chân Phone <-> Watch 5
      case WatchAction.stepGoalSync:
        final goal = (packet.payload['dailyGoal'] as num?)?.toInt();
        if (goal != null && goal >= 500) {
          PedometerService.instance.setDailyGoal(goal, syncToWatch: false);
        }
        break;

      // Bắt tay không chạm: Watch nhận HELLO từ Phone -> tự đăng ký & gửi ACK
      case WatchAction.autoHandshakeHello:
        if (_isRunningOnWatch) {
          final incomingUid = packet.payload['userId']?.toString();
          final incomingWatchToken = packet.payload['watchAuthToken']?.toString().trim();
          if (incomingWatchToken != null && incomingWatchToken.isNotEmpty) {
            _pairingClaimSecret = null;
            setWatchAuthToken(incomingWatchToken);
          }
          if (!isPlaceholderUserId(incomingUid)) {
            _pairedUserId = incomingUid;
            _isPaired = true;
            _connectionType = WatchConnectionType.localBle;
            _lastHeartbeatAt = DateTime.now();
            WearOsService.instance.setPaired(true);
            PedometerService.instance.setPaired(true);
          }
          final incomingGoal = (packet.payload['dailyStepGoal'] as num?)?.toInt();
          if (incomingGoal != null && incomingGoal >= 500) {
            PedometerService.instance.setDailyGoal(incomingGoal, syncToWatch: false);
          }
          if (packet.payload['medicalProfile'] is Map) {
            _updateMedicalProfileFromMap(
              Map<String, dynamic>.from(packet.payload['medicalProfile'] as Map),
            );
          }
          _savePersistedState();
          final guardian = SoloHealthGuardianService.instance;
          final stroke = StrokeDefenseService.instance;
          sendPacket(WatchPacket.create(
            sender: WatchSender.watch,
            type: WatchPacketType.pairing,
            action: WatchAction.autoHandshakeAck,
            payload: {
              'deviceId': _deviceId,
              'deviceModel': _deviceModel,
              if (!isPlaceholderUserId(_pairedUserId)) 'userId': _pairedUserId,
              'steps': PedometerService.instance.steps,
              'heartRate': WearOsService.instance.heartRate,
              'spO2': WearOsService.instance.spO2,
              'battery': WearOsService.instance.battery,
              'isOffWrist': WearOsService.instance.isOffWrist,
              if (guardian.skinTempC != null) 'skinTempC': guardian.skinTempC,
              if (guardian.pressureHpa > 0) 'pressureHpa': guardian.pressureHpa,
              if (stroke.rmssdMs > 0) 'hrvRmssdMs': stroke.rmssdMs,
              if (stroke.stressScore > 0) 'stressScore': stroke.stressScore,
            },
          ));
        }
        break;

      // Bắt tay không chạm: Phone nhận ACK từ Watch 5 -> xác nhận ghép nối & đăng ký Cloud 1-1
      case WatchAction.autoHandshakeAck:
        if (!_isRunningOnWatch) {
          final p = packet.payload;
          final watchDevId = p['deviceId']?.toString();
          final watchModel = p['deviceModel']?.toString();

          if (watchDevId != null && watchDevId.isNotEmpty) {
            _deviceId = watchDevId;
          }
          if (watchModel != null && watchModel.isNotEmpty) {
            _deviceModel = watchModel;
          }
          _isPaired = true;
          _isWearDataLayerConnected = true;
          _connectionType = WatchConnectionType.localBle;
          _lastHeartbeatAt = DateTime.now();
          WearOsService.instance.setPaired(true);
          PedometerService.instance.setPaired(true);
          _applyVitalsMap(p);
          _savePersistedState();
          if (_networkEnabled && !isPlaceholderUserId(_pairedUserId) && _deviceId != 'watch_r900_unpaired') {
            quickPairDevice(userId: _pairedUserId, deviceId: _deviceId);
          }
          notifyListeners();
        }
        break;

      // Nhận lệnh hủy cảnh báo ("Tôi ổn")
      case WatchAction.alertCancelled:
        wearOs.cancelEmergency();
        _activeVictimRescueHud = null;
        onAlertCancelledReceived?.call();
        notifyListeners();
        break;

      // Nhận lệnh hỏi thăm khi lệch tuyến > 300m hoặc đứng im > 3 phút (Phone/Backend -> Watch 5)
      case WatchAction.routeDeviationCheck:
        HapticFeedback.heavyImpact();
        _activeRouteDeviation = Map<String, dynamic>.from(packet.payload);
        onRouteDeviationCheckReceived?.call(packet.payload);
        notifyListeners();
        debugPrint('[WatchSyncManager] Received ROUTE_DEVIATION_CHECK: ${packet.payload['reason']}');
        break;

      // Nhận xác nhận "Tôi ổn" từ Watch 5 -> Phone dừng đếm ngược 30s Lệch tuyến
      case WatchAction.journeyCheckSafe:
        _activeRouteDeviation = null;
        onJourneyCheckSafeReceived?.call(packet.payload);
        notifyListeners();
        debugPrint('[WatchSyncManager] Received JOURNEY_CHECK_SAFE from Watch 5!');
        break;

      // Nhận lệnh đồng bộ nhịp ép tim CPR (Phone/Doctor 115 -> Watch 5 rung theo nhịp)
      case WatchAction.cprSync:
        HapticFeedback.heavyImpact();
        onCprSyncReceived?.call(packet.payload);
        debugPrint('[WatchSyncManager] Received CPR_SYNC: ${packet.payload['bpm']} BPM (active=${packet.payload['active']})');
        break;

      // Nhóm 34: Báo thức nhắc / quá hạn điểm danh 4 tầng trên đồng hồ
      case WatchAction.checkinReminder:
      case WatchAction.checkinOverdue:
        _activeCheckinAlarm = {
          ...packet.payload,
          'tier': packet.action == WatchAction.checkinOverdue
              ? 3
              : ((packet.payload['tier'] as num?)?.toInt() ?? 1),
          'isOverdue': packet.action == WatchAction.checkinOverdue,
        };
        onCheckinAlarmReceived?.call(_activeCheckinAlarm!);
        notifyListeners();
        break;

      case WatchAction.deadmanSnooze:
        final mins = (packet.payload['snoozeMinutes'] as num?)?.toInt() ?? 30;
        _activeCheckinAlarm = null;
        onWatchSnoozeReceived?.call(mins);
        notifyListeners();
        break;

      // Nhóm 34: Đồng bộ trạng thái Live Journey -> Watch 5
      case WatchAction.journeyStatusSync:
        final st = packet.payload['status']?.toString().toUpperCase() ?? '';
        if (st == 'COMPLETED' || st == 'ARRIVED_SAFE' || st == 'CANCELLED') {
          _activeJourneySnapshot = null;
          _activeRouteDeviation = null;
        } else {
          _activeJourneySnapshot = Map<String, dynamic>.from(packet.payload);
        }
        notifyListeners();
        break;

      // Nhóm 34: Đồng bộ Victim Live Rescue HUD -> Watch 5
      case WatchAction.rescueHudSync:
        _activeVictimRescueHud = Map<String, dynamic>.from(packet.payload);
        onRescueHudUpdated?.call(_activeVictimRescueHud!);
        notifyListeners();
        break;

      case WatchAction.incidentResolvedSync:
        _activeVictimRescueHud = null;
        _activeHeroMission = null;
        _activeHeroDispatch = null;
        _activeHeroShieldPrompt = null;
        _activeTourniquetAlert = null;
        wearOs.cancelEmergency();
        onAlertCancelledReceived?.call();
        notifyListeners();
        break;

      // Nhóm 34: Hiệp sĩ 3.0 & HeroShield trên cổ tay Watch 5
      case WatchAction.heroDispatchAlert:
        _activeHeroDispatch = Map<String, dynamic>.from(packet.payload);
        onHeroDispatchReceived?.call(_activeHeroDispatch!);
        notifyListeners();
        break;

      case WatchAction.heroMissionSync:
        _activeHeroDispatch = null;
        _activeHeroMission = Map<String, dynamic>.from(packet.payload);
        notifyListeners();
        break;

      case WatchAction.heroShieldCheckinDue:
      case WatchAction.heroShieldCheckinOverdue:
      case WatchAction.heroWelfarePing:
        _activeHeroShieldPrompt = {
          ...packet.payload,
          'overdue': packet.action == WatchAction.heroShieldCheckinOverdue,
          'isWelfarePing': packet.action == WatchAction.heroWelfarePing,
        };
        notifyListeners();
        break;

      case WatchAction.tourniquetAlert:
        _activeTourniquetAlert = Map<String, dynamic>.from(packet.payload);
        notifyListeners();
        break;

      case WatchAction.heroAcceptIncident:
      case WatchAction.heroDeclineIncident:
      case WatchAction.heroArrivedScene:
      case WatchAction.heroShieldCheckin:
      case WatchAction.heroPanicSos:
      case WatchAction.heroWelfareAck:
        onWatchHeroActionReceived?.call(packet.action, packet.payload);
        break;

      // Nhóm 34: Cảnh báo Thiên tai / Nguy cơ -> Watch 5 & Phản hồi Tôi An Toàn
      case WatchAction.disasterAlert:
        _activeDisasterAlert = Map<String, dynamic>.from(packet.payload);
        onDisasterAlertReceived?.call(_activeDisasterAlert!);
        notifyListeners();
        break;

      case WatchAction.disasterAlertResolved:
        final resolvedId = packet.payload['alertId']?.toString();
        if (resolvedId == null || _activeDisasterAlert?['alertId']?.toString() == resolvedId) {
          _activeDisasterAlert = null;
          notifyListeners();
        }
        break;

      case WatchAction.disasterSafeAck:
        onWatchDisasterSafeAckReceived?.call(packet.payload);
        break;

      // Nhóm 34: Chỉ đạo CPR từ Bác sĩ 115 -> Watch 5 & Telemetry CPR -> Phone
      case WatchAction.cprCoachDirective:
        final directive = packet.payload['directive']?.toString();
        WatchCprDspEngine.instance.setDoctorDirective(directive);
        onCprSyncReceived?.call(packet.payload);
        notifyListeners();
        break;

      case WatchAction.cprTelemetry:
      case WatchAction.cprSessionSummary:
        onWatchCprTelemetryReceived?.call(packet.payload);
        break;

      case WatchAction.covertSosAck:
        onCovertSosAckReceived?.call(packet.payload);
        break;
    }
  }

  // ===========================================================================
  // CÁC HÀM TIỆN ÍCH DÀNH CHO CẢ WATCH & PHONE
  // ===========================================================================

  /// Watch phát gói tin sinh tồn (Telemetry) kèm sóng IMU / PPG 3 pha
  void emitVitalsTelemetry({
    required int heartRate,
    required int spO2,
    required int steps,
    required int battery,
    required bool isOffWrist,
    double? svmG,
    double? tiltAngle,
    List<double>? gForceWaveform,
    List<double>? ppgWaveform,
    Map<String, dynamic>? fusionMetadata,
  }) {
    if (!kIsTesting && !_isRunningOnWatch && (!_isPaired || isPlaceholderUserId(_pairedUserId))) {
      return; // Chặn điện thoại chưa ghép 1-1 phát nhầm telemetry Watch
    }
    final fusion = FallFusionEngine.instance;
    final guardian = SoloHealthGuardianService.instance;
    final stroke = StrokeDefenseService.instance;
    final effectiveGForce = gForceWaveform ?? fusion.gForceWaveform;
    final effectivePpg = ppgWaveform ?? fusion.ppgWaveform;
    final effectiveFusion = fusionMetadata ?? fusion.toFusionPayload();
    final vitalsBody = <String, dynamic>{
      'deviceId': _deviceId,
      if (_pairedUserId != null) 'userId': _pairedUserId,
      'heartRate': heartRate,
      'spO2': spO2,
      'steps': steps,
      'battery': battery,
      'isOffWrist': isOffWrist,
      if (svmG != null) 'svmG': svmG,
      if (tiltAngle != null) 'tiltAngle': tiltAngle,
      if (guardian.skinTempC != null) 'skinTempC': guardian.skinTempC,
      if (guardian.pressureHpa > 0) 'pressureHpa': guardian.pressureHpa,
      if (guardian.altitudeMeters != 0.0) 'altitudeMeters': guardian.altitudeMeters,
      if (stroke.rmssdMs > 0) 'hrvRmssdMs': stroke.rmssdMs,
      if (stroke.sdnnMs > 0) 'hrvSdnnMs': stroke.sdnnMs,
      if (stroke.stressScore > 0) 'stressScore': stroke.stressScore,
      'irregularRhythmSuspected': stroke.isAfibDetected,
      'gForceWaveform': effectiveGForce,
      'ppgWaveform': effectivePpg,
      'fusion': effectiveFusion,
    };

    if (_networkEnabled) {
      _wearTileSync?.call(
        deviceId: _deviceId,
        pairedUserId: _pairedUserId,
        userName: _medicalFullName,
        isPaired: _isPaired,
      );
      try {
        final uri = Uri.parse('${AppConstants.backendBaseUrl}/watch/vitals');
        unawaited(
          _authedRequest(
            () => _client
                .post(
                  uri,
                  headers: _watchApiHeaders,
                  body: jsonEncode(vitalsBody),
                )
                .timeout(const Duration(seconds: 2)),
          ).catchError((_) => http.Response('', 500)),
        );
      } catch (_) {}
    }

    // Đồng thời phát gói tin SSWP (qua Wear Data Layer BT + Cloud)
    sendPacket(WatchPacket.create(
      sender: WatchSender.watch,
      type: WatchPacketType.telemetry,
      action: WatchAction.vitalsUpdate,
      payload: vitalsBody,
    ));
  }

  /// Watch phát sự kiện Té ngã (đính kèm bằng chứng Fusion 3 pha & sóng G-Force/PPG)
  void emitFallAlert({
    required double svm,
    required double tilt,
    bool isSimulated = false,
    List<double>? gForceWaveform,
    List<double>? ppgWaveform,
    Map<String, dynamic>? fusionMetadata,
  }) {
    // Nhóm 46 Fix: Điện thoại không bao giờ tự phát gói tin WatchSender.watch thật (trừ demo giả lập)
    if (!_isRunningOnWatch && !isSimulated && !kIsTesting) {
      return;
    }
    final fusion = FallFusionEngine.instance;
    sendPacket(WatchPacket.create(
      sender: WatchSender.watch,
      type: WatchPacketType.emergency,
      action: WatchAction.fallDetected,
      payload: {
        'deviceId': _deviceId,
        'svmG': svm,
        'tiltAngle': tilt,
        'isSimulated': isSimulated,
        'gForceWaveform': gForceWaveform ?? fusion.gForceWaveform,
        'ppgWaveform': ppgWaveform ?? fusion.ppgWaveform,
        'fusion': fusionMetadata ?? fusion.toFusionPayload(),
        'alert': 'Phát hiện va đập $svm g và góc nghiêng $tilt° từ Samsung Galaxy Watch 5',
      },
    ));
  }

  /// Watch phát sự kiện Tai nạn va chạm giao thông xung lực mạnh
  void emitAccidentCrashAlert({
    required double svm,
    required double tilt,
    required int heartRate,
    required int spO2,
    String? accidentType,
    bool isSimulated = false,
  }) {
    // Nhóm 46 Fix: Điện thoại không bao giờ tự phát gói tin WatchSender.watch thật (trừ demo giả lập)
    if (!_isRunningOnWatch && !isSimulated && !kIsTesting) {
      return;
    }
    sendPacket(WatchPacket.create(
      sender: WatchSender.watch,
      type: WatchPacketType.emergency,
      action: WatchAction.accidentCrash,
      payload: {
        'deviceId': _deviceId,
        'svmG': svm,
        'tiltAngle': tilt,
        'heartRate': heartRate,
        'spO2': spO2,
        'accidentType': accidentType ?? 'VEHICULAR_CRASH',
        'isSimulated': isSimulated,
        'title': '🚨 PHÁT HIỆN TAI NẠN VA CHẠM TỪ GALAXY WATCH 5',
        'alert': 'Cảm biến IMU phát hiện va chạm cực mạnh ($svm g) và góc nghiêng $tilt°!',
        'timestamp': DateTime.now().toIso8601String(),
      },
    ));
  }

  /// Watch phát sự kiện Rơi tự do & Va đập độ cao
  void emitFreeFallAlert({
    required double svm,
    required double tilt,
    required int heartRate,
    bool isSimulated = false,
  }) {
    sendPacket(WatchPacket.create(
      sender: WatchSender.watch,
      type: WatchPacketType.emergency,
      action: WatchAction.freeFallImpact,
      payload: {
        'deviceId': _deviceId,
        'svmG': svm,
        'tiltAngle': tilt,
        'heartRate': heartRate,
        'accidentType': 'FREE_FALL_IMPACT',
        'isSimulated': isSimulated,
        'title': '⚠️ PHÁT HIỆN RƠI TỰ DO & VA ĐẬP TỪ GALAXY WATCH 5',
        'alert': 'Cảm biến phát hiện rơi ngã độ cao/cầu thang với lực va chạm $svm g!',
        'timestamp': DateTime.now().toIso8601String(),
      },
    ));
  }

  /// Watch phát sự kiện Rủi ro nhịp tim / SpO2 cấp tính
  void emitCardiacDistressAlert({
    required int heartRate,
    required int spO2,
    required String condition,
    bool isSimulated = false,
  }) {
    sendPacket(WatchPacket.create(
      sender: WatchSender.watch,
      type: WatchPacketType.emergency,
      action: WatchAction.cardiacDistress,
      payload: {
        'deviceId': _deviceId,
        'heartRate': heartRate,
        'spO2': spO2,
        'condition': condition,
        'isSimulated': isSimulated,
        'title': '💓 CẢNH BÁO RỦI RO SINH TỒN NGUY CẤP (GALAXY WATCH 5)',
        'alert': 'Cảm biến BioActive phát hiện $condition: Nhịp tim $heartRate BPM, SpO2 $spO2%!',
        'timestamp': DateTime.now().toIso8601String(),
      },
    ));
  }

  /// Watch phát phím cứng SOS
  void emitHardwareSos({String? userId}) {
    sendPacket(WatchPacket.create(
      sender: WatchSender.watch,
      type: WatchPacketType.emergency,
      action: WatchAction.hardwareSos,
      payload: {
        'deviceId': _deviceId,
        'userId': userId,
        'alert': 'Kích hoạt phím SOS phần cứng trên Samsung Galaxy Watch 5',
      },
    ));
  }

  /// Watch phát tín hiệu Duress SOS ngầm (Mã PIN cưỡng bức 9999)
  void emitDuressSos({String? userId}) {
    sendPacket(WatchPacket.create(
      sender: WatchSender.watch,
      type: WatchPacketType.emergency,
      action: WatchAction.duressSos,
      payload: {
        'deviceId': _deviceId,
        'userId': userId,
        'isDuress': true,
        'silent': true,
        'alert': 'BÁO ĐỘNG CƯỠNG BỨC (DURESS): Người dùng bị ép nhập mã PIN giải phóng trên đồng hồ!',
        'timestamp': DateTime.now().toIso8601String(),
      },
    ));
  }

  /// Phone gửi lệnh đồng bộ cấu hình PIN sang đồng hồ
  void sendPinConfigSync({required String safePin, required String duressPin}) {
    sendPacket(WatchPacket.create(
      sender: WatchSender.phone,
      type: WatchPacketType.command,
      action: WatchAction.pinConfigSync,
      payload: {
        'deviceId': _deviceId,
        'safePin': safePin,
        'duressPin': duressPin,
      },
    ));
  }

  /// Watch phát điểm danh thành công
  void emitDeadmanCheckin({String mood = 'Tuyệt vời', String? userId}) {
    sendPacket(WatchPacket.create(
      sender: WatchSender.watch,
      type: WatchPacketType.telemetry,
      action: WatchAction.deadmanCheckin,
      payload: {
        'deviceId': _deviceId,
        'userId': userId,
        'mood': mood,
        'timestamp': DateTime.now().toIso8601String(),
      },
    ));
  }

  /// Phone đẩy ping rung xuống Watch 5 hỏi "Bạn ổn chứ?" khi Lệch tuyến >300m / Đứng im >3p
  void sendRouteDeviationCheck({
    required String journeyId,
    required String reason,
    String anomalyType = 'ROUTE_DEVIATION',
    double? deviationMeters,
    int? stationarySeconds,
  }) {
    sendPacket(WatchPacket.create(
      sender: WatchSender.phone,
      type: WatchPacketType.command,
      action: WatchAction.routeDeviationCheck,
      payload: {
        'deviceId': _deviceId,
        'journeyId': journeyId,
        'anomalyType': anomalyType,
        'reason': reason,
        'prompt': 'Bạn ổn chứ?',
        if (deviationMeters != null) 'deviationMeters': deviationMeters.round(),
        if (stationarySeconds != null) 'stationarySeconds': stationarySeconds,
        'responseTimeoutSeconds': 30,
        'timestamp': DateTime.now().toIso8601String(),
      },
    ));
  }

  /// Watch 5 xác nhận "Tôi ổn" trả lời ping Lệch tuyến / Đứng im
  void emitJourneyCheckSafe({String? journeyId, String? userId}) {
    sendPacket(WatchPacket.create(
      sender: WatchSender.watch,
      type: WatchPacketType.ack,
      action: WatchAction.journeyCheckSafe,
      payload: {
        'deviceId': _deviceId,
        if (userId != null) 'userId': userId,
        if (journeyId != null) 'journeyId': journeyId,
        'status': 'SAFE_CONFIRMED',
        'timestamp': DateTime.now().toIso8601String(),
      },
    ));
  }

  /// Phone đồng bộ nhịp ép tim CPR 110 BPM xuống Watch 5 để rung dẫn nhịp
  void sendCprSyncToWatch({
    required int bpm,
    required bool active,
    String? instruction,
  }) {
    sendPacket(WatchPacket.create(
      sender: WatchSender.phone,
      type: WatchPacketType.command,
      action: WatchAction.cprSync,
      payload: {
        'deviceId': _deviceId,
        'bpm': bpm,
        'active': active,
        if (instruction != null) 'instruction': instruction,
        'timestamp': DateTime.now().toIso8601String(),
      },
    ));
  }

  /// Phone gửi lệnh tìm đồng hồ (Rung)
  void sendFindWatchPing() {
    HapticFeedback.heavyImpact();
    sendPacket(WatchPacket.create(
      sender: WatchSender.phone,
      type: WatchPacketType.command,
      action: WatchAction.findWatchPing,
      payload: {
        'deviceId': _deviceId,
        'vibratePattern': [500, 200, 500],
      },
    ));
  }

  /// Phone gửi lệnh đo nhịp tim tức thì
  void sendInstantMeasureRequest() {
    sendPacket(WatchPacket.create(
      sender: WatchSender.phone,
      type: WatchPacketType.command,
      action: WatchAction.instantMeasureReq,
      payload: {
        'deviceId': _deviceId,
        'sensor': 'BIOACTIVE_PPG',
      },
    ));
  }

  /// Đồng bộ hẹn giờ Dead-man's switch từ Phone sang Watch
  void sendTimerSync({required int remainingSeconds, required String deadline}) {
    sendPacket(WatchPacket.create(
      sender: WatchSender.phone,
      type: WatchPacketType.command,
      action: WatchAction.timerSync,
      payload: {
        'deviceId': _deviceId,
        'remainingSeconds': remainingSeconds,
        'deadline': deadline,
      },
    ));
  }

  /// Watch phát kết quả đo chuẩn xác BioActive PPG 10s
  void emitPrecisionMeasureResult({
    required int heartRate,
    required int spO2,
  }) {
    sendPacket(WatchPacket.create(
      sender: WatchSender.watch,
      type: WatchPacketType.telemetry,
      action: WatchAction.precisionMeasureResult,
      payload: {
        'deviceId': _deviceId,
        'heartRate': heartRate,
        'spO2': spO2,
        'protocol': 'BIOACTIVE_CLINICAL_10S',
        'timestamp': DateTime.now().toIso8601String(),
      },
    ));
  }

  /// Watch gửi lệnh tìm điện thoại (Rung & Chuông trên điện thoại)
  void sendFindPhonePing() {
    HapticFeedback.heavyImpact();
    sendPacket(WatchPacket.create(
      sender: WatchSender.watch,
      type: WatchPacketType.command,
      action: WatchAction.findPhonePing,
      payload: {
        'deviceId': _deviceId,
        'action': 'RING_PHONE_NOW',
        'timestamp': DateTime.now().toIso8601String(),
      },
    ));
  }

  /// Hủy cảnh báo ("Tôi an toàn") — Nhóm 34 Fix: dùng đúng sender thực tế (watch hoặc phone)
  void sendAlertCancelled({String? reason}) {
    sendPacket(WatchPacket.create(
      sender: _isRunningOnWatch ? WatchSender.watch : WatchSender.phone,
      type: WatchPacketType.command,
      action: WatchAction.alertCancelled,
      payload: {
        'deviceId': _deviceId,
        'by': _isRunningOnWatch ? 'watch_user_confirm' : 'phone_user_confirm',
        if (reason != null) 'reason': reason,
      },
    ));
  }

  /// Đồng hồ gửi xác nhận (ACK) đã nhận & thực thi lệnh từ TOC / Phone
  void emitCommandAck({
    required String ackAction,
    String status = 'EXECUTED',
    String? note,
  }) {
    sendPacket(WatchPacket.create(
      sender: WatchSender.watch,
      type: WatchPacketType.ack,
      action: WatchAction.watchCommandAck,
      payload: {
        'deviceId': _deviceId,
        if (_pairedUserId != null) 'userId': _pairedUserId,
        'ackAction': ackAction,
        'status': status,
        if (note != null) 'note': note,
        'heartRate': WearOsService.instance.heartRate,
        'spO2': WearOsService.instance.spO2,
        'battery': WearOsService.instance.battery,
        'isOffWrist': WearOsService.instance.isOffWrist,
        'acknowledgedAt': DateTime.now().toIso8601String(),
      },
    ));
  }

  /// Watch gửi kết quả kiểm tra chủ động BE-FAST (Pronator Drift + Giọng nói)
  void emitStrokeBefastResult(Map<String, dynamic> summary) {
    sendPacket(WatchPacket.create(
      sender: WatchSender.watch,
      type: WatchPacketType.telemetry,
      action: WatchAction.strokeBefastResult,
      payload: {
        'deviceId': _deviceId,
        if (_pairedUserId != null) 'userId': _pairedUserId,
        ...summary,
      },
    ));
  }

  /// Watch phát cảnh báo cấp cứu Giờ Vàng Đột Quỵ (TLKW 4.5h)
  void emitStrokeGoldenHourEmergency(Map<String, dynamic> payload) {
    sendPacket(WatchPacket.create(
      sender: WatchSender.watch,
      type: WatchPacketType.emergency,
      action: WatchAction.strokeGoldenHourEmergency,
      payload: {
        'deviceId': _deviceId,
        if (_pairedUserId != null) 'userId': _pairedUserId,
        'heartRate': WearOsService.instance.heartRate,
        'spO2': WearOsService.instance.spO2,
        ...payload,
      },
    ));
  }

  /// Watch gửi kết quả đo BioActive HRV/Stress/AFib 30s
  void emitHrvCheckupResult(Map<String, dynamic> checkupPayload) {
    sendPacket(WatchPacket.create(
      sender: WatchSender.watch,
      type: WatchPacketType.telemetry,
      action: WatchAction.hrvCheckupResult,
      payload: {
        'deviceId': _deviceId,
        if (_pairedUserId != null) 'userId': _pairedUserId,
        ...checkupPayload,
      },
    ));
  }

  /// Watch cảnh báo Nhịp tim khi nghỉ bất thường (>122 hoặc <44 BPM kéo dài >60s)
  void emitRestingHrAnomaly({
    required int heartRate,
    required int restingBaseline,
    required String reason,
  }) {
    sendPacket(WatchPacket.create(
      sender: WatchSender.watch,
      type: WatchPacketType.emergency,
      action: WatchAction.restingHrAnomaly,
      payload: {
        'deviceId': _deviceId,
        if (_pairedUserId != null) 'userId': _pairedUserId,
        'heartRate': heartRate,
        'restingBaseline': restingBaseline,
        'alert': reason,
      },
    ));
  }

  /// Phone đồng bộ lịch uống thuốc hằng ngày xuống cổ tay Watch 5
  void emitMedicationSync(List<Map<String, dynamic>> medications) {
    sendPacket(WatchPacket.create(
      sender: WatchSender.phone,
      type: WatchPacketType.command,
      action: WatchAction.medicationSync,
      payload: {
        'deviceId': _deviceId,
        if (_pairedUserId != null) 'userId': _pairedUserId,
        'medications': medications,
      },
    ));
  }

  /// Watch báo đã uống thuốc 1 chạm ngay trên cổ tay -> cập nhật DB & gia hạn Dead-Man
  void emitMedicationTaken({
    required String medicationId,
    required String medicationName,
    String dosage = '',
  }) {
    sendPacket(WatchPacket.create(
      sender: WatchSender.watch,
      type: WatchPacketType.telemetry,
      action: WatchAction.medicationTaken,
      payload: {
        'deviceId': _deviceId,
        if (_pairedUserId != null) 'userId': _pairedUserId,
        'medicationId': medicationId,
        'medicationName': medicationName,
        'dosage': dosage,
        'takenAt': DateTime.now().toIso8601String(),
      },
    ));
  }

  /// Phone đồng bộ mức độ nhạy té ngã xuống Watch 5
  void emitFallSensitivitySync(FallSensitivityProfile profile) {
    FallFusionEngine.instance.setSensitivityProfile(profile);
    sendPacket(WatchPacket.create(
      sender: WatchSender.phone,
      type: WatchPacketType.command,
      action: WatchAction.fallSensitivitySync,
      payload: {
        'deviceId': _deviceId,
        if (_pairedUserId != null) 'userId': _pairedUserId,
        'profile': FallFusionEngine.instance.sensitivityApiCode,
      },
    ));
  }

  /// Watch gửi danh sách kiểm tra phần cứng cảm biến thật lên Phone & TOC
  void emitSensorInventorySync(Map<String, dynamic> inventory) {
    sendPacket(WatchPacket.create(
      sender: WatchSender.watch,
      type: WatchPacketType.telemetry,
      action: WatchAction.sensorInventorySync,
      payload: {
        'deviceId': _deviceId,
        if (_pairedUserId != null) 'userId': _pairedUserId,
        'inventory': inventory,
      },
    ));
  }

  /// Đồng bộ mục tiêu bước chân hằng ngày giữa Phone & Watch 5
  void sendStepGoalSync(int dailyGoal) {
    sendPacket(WatchPacket.create(
      sender: _isRunningOnWatch ? WatchSender.watch : WatchSender.phone,
      type: WatchPacketType.command,
      action: WatchAction.stepGoalSync,
      payload: {
        'deviceId': _deviceId,
        if (_pairedUserId != null) 'userId': _pairedUserId,
        'dailyGoal': dailyGoal,
      },
    ));
  }

  /// Watch phát thông báo bắt đầu đếm ngược 15s xác nhận té ngã (chưa gửi SOS)
  void emitFallCountdownStarted({
    required int countdownSec,
    required double peakSvmG,
  }) {
    _fallCountdownSecondsRemaining = countdownSec;
    sendPacket(WatchPacket.create(
      sender: WatchSender.watch,
      type: WatchPacketType.telemetry,
      action: WatchAction.fallCountdownStarted,
      payload: {
        'deviceId': _deviceId,
        if (_pairedUserId != null) 'userId': _pairedUserId,
        'countdownSec': countdownSec,
        'peakSvmG': peakSvmG,
      },
    ));
    notifyListeners();
  }

  // ===========================================================================
  // NHÓM 34: CÁC HÀM PHÁT & ĐỒNG BỘ 7 NGHIỆP VỤ ĐỒNG HỒ MỞ RỘNG
  // ===========================================================================

  /// Watch: Hoãn điểm danh nhanh (+15p/+30p) từ cổ tay
  void emitDeadmanSnooze({int snoozeMinutes = 30}) {
    _activeCheckinAlarm = null;
    sendPacket(WatchPacket.create(
      sender: WatchSender.watch,
      type: WatchPacketType.command,
      action: WatchAction.deadmanSnooze,
      payload: {
        'deviceId': _deviceId,
        if (_pairedUserId != null) 'userId': _pairedUserId,
        'snoozeMinutes': snoozeMinutes,
        'source': 'WATCH_5_SNOOZE',
      },
    ));
    notifyListeners();
  }

  /// Watch: Phản hồi Cảnh báo Thiên tai ('SAFE' hoặc 'NEED_HELP') kèm GPS đồng hồ
  void emitDisasterSafeAck({
    required String alertId,
    required String status,
    double? lat,
    double? lng,
  }) {
    _activeDisasterAlert = null;
    sendPacket(WatchPacket.create(
      sender: WatchSender.watch,
      type: status == 'NEED_HELP' ? WatchPacketType.emergency : WatchPacketType.ack,
      action: WatchAction.disasterSafeAck,
      payload: {
        'deviceId': _deviceId,
        if (_pairedUserId != null) 'userId': _pairedUserId,
        'alertId': alertId,
        'status': status,
        if (lat != null) 'lat': lat,
        if (lng != null) 'lng': lng,
        'source': 'WATCH_5',
      },
    ));
    notifyListeners();
  }

  /// Watch: Hiệp sĩ nhận / từ chối / báo đến hiện trường / check-in HeroShield 5p / Panic P0
  void emitHeroAcceptIncident(String incidentId, {double? lat, double? lng}) {
    final prev = _activeHeroDispatch;
    _activeHeroDispatch = null;
    if (prev != null) {
      _activeHeroMission = {
        ...prev,
        'incidentId': incidentId,
        'status': 'EN_ROUTE',
      };
    }
    sendPacket(WatchPacket.create(
      sender: WatchSender.watch,
      type: WatchPacketType.command,
      action: WatchAction.heroAcceptIncident,
      payload: {
        'deviceId': _deviceId,
        if (_pairedUserId != null) 'userId': _pairedUserId,
        'incidentId': incidentId,
        if (lat != null) 'lat': lat,
        if (lng != null) 'lng': lng,
      },
    ));
    notifyListeners();
  }

  void emitHeroDeclineIncident(String incidentId, {String reason = 'WATCH_BUSY'}) {
    _activeHeroDispatch = null;
    sendPacket(WatchPacket.create(
      sender: WatchSender.watch,
      type: WatchPacketType.command,
      action: WatchAction.heroDeclineIncident,
      payload: {
        'deviceId': _deviceId,
        if (_pairedUserId != null) 'userId': _pairedUserId,
        'incidentId': incidentId,
        'reason': reason,
      },
    ));
    notifyListeners();
  }

  void emitHeroArrivedScene(String incidentId) {
    if (_activeHeroMission != null) {
      _activeHeroMission = {..._activeHeroMission!, 'status': 'ON_SCENE'};
    }
    sendPacket(WatchPacket.create(
      sender: WatchSender.watch,
      type: WatchPacketType.command,
      action: WatchAction.heroArrivedScene,
      payload: {
        'deviceId': _deviceId,
        if (_pairedUserId != null) 'userId': _pairedUserId,
        'incidentId': incidentId,
      },
    ));
    notifyListeners();
  }

  void emitHeroShieldCheckin(String incidentId, {double? lat, double? lng}) {
    _activeHeroShieldPrompt = null;
    sendPacket(WatchPacket.create(
      sender: WatchSender.watch,
      type: WatchPacketType.ack,
      action: WatchAction.heroShieldCheckin,
      payload: {
        'deviceId': _deviceId,
        if (_pairedUserId != null) 'userId': _pairedUserId,
        'incidentId': incidentId,
        'heartRate': WearOsService.instance.heartRate,
        if (lat != null) 'lat': lat,
        if (lng != null) 'lng': lng,
      },
    ));
    notifyListeners();
  }

  void emitHeroPanicSos(String incidentId, {double? lat, double? lng}) {
    _activeHeroShieldPrompt = null;
    sendPacket(WatchPacket.create(
      sender: WatchSender.watch,
      type: WatchPacketType.emergency,
      action: WatchAction.heroPanicSos,
      payload: {
        'deviceId': _deviceId,
        if (_pairedUserId != null) 'userId': _pairedUserId,
        'incidentId': incidentId,
        'reason': 'HERO_WRIST_PANIC_P0',
        if (lat != null) 'lat': lat,
        if (lng != null) 'lng': lng,
      },
    ));
    notifyListeners();
  }

  /// Watch: Gửi telemetry ép tim CPR trục Z 50Hz thật lên Phone & Web TOC
  void emitCprTelemetry(Map<String, dynamic> telemetry, {bool isSummary = false}) {
    sendPacket(WatchPacket.create(
      sender: WatchSender.watch,
      type: WatchPacketType.telemetry,
      action: isSummary ? WatchAction.cprSessionSummary : WatchAction.cprTelemetry,
      payload: {
        'deviceId': _deviceId,
        if (_pairedUserId != null) 'userId': _pairedUserId,
        ...telemetry,
      },
    ));
  }

  /// Watch: Gửi cập nhật GPS/HR ngầm trong chế độ Covert SOS
  void emitCovertSosUpdate({double? lat, double? lng, int? heartRate}) {
    sendPacket(WatchPacket.create(
      sender: WatchSender.watch,
      type: WatchPacketType.emergency,
      action: WatchAction.covertSosUpdate,
      payload: {
        'deviceId': _deviceId,
        if (_pairedUserId != null) 'userId': _pairedUserId,
        if (lat != null) 'lat': lat,
        if (lng != null) 'lng': lng,
        if (heartRate != null && heartRate > 0) 'heartRate': heartRate,
        'covert': true,
      },
    ));
  }

  /// Phone -> Watch: Đẩy đồng bộ tiến trình cứu hộ Nạn nhân / Nhiệm vụ Hiệp sĩ / Hành trình / Thiên tai
  void sendRescueHudSync(Map<String, dynamic> hudPayload) {
    if (!_isPaired) return;
    sendPacket(WatchPacket.create(
      sender: WatchSender.phone,
      type: WatchPacketType.command,
      action: WatchAction.rescueHudSync,
      payload: {'deviceId': _deviceId, 'replaceKey': 'RESCUE_HUD', ...hudPayload},
    ));
  }

  void sendIncidentResolvedToWatch({String? incidentId}) {
    if (!_isPaired) return;
    sendPacket(WatchPacket.create(
      sender: WatchSender.phone,
      type: WatchPacketType.command,
      action: WatchAction.incidentResolvedSync,
      payload: {'deviceId': _deviceId, if (incidentId != null) 'incidentId': incidentId},
    ));
  }

  void sendHeroDispatchToWatch(Map<String, dynamic> dispatchPayload) {
    if (!_isPaired) return;
    sendPacket(WatchPacket.create(
      sender: WatchSender.phone,
      type: WatchPacketType.command,
      action: WatchAction.heroDispatchAlert,
      payload: {'deviceId': _deviceId, ...dispatchPayload},
    ));
  }

  void sendHeroMissionToWatch(Map<String, dynamic> missionPayload) {
    if (!_isPaired) return;
    sendPacket(WatchPacket.create(
      sender: WatchSender.phone,
      type: WatchPacketType.command,
      action: WatchAction.heroMissionSync,
      payload: {'deviceId': _deviceId, 'replaceKey': 'HERO_MISSION', ...missionPayload},
    ));
  }

  void sendDisasterAlertToWatch(Map<String, dynamic> alertPayload) {
    if (!_isPaired) return;
    sendPacket(WatchPacket.create(
      sender: WatchSender.phone,
      type: WatchPacketType.command,
      action: WatchAction.disasterAlert,
      payload: {'deviceId': _deviceId, ...alertPayload},
    ));
  }

  void sendJourneyStatusToWatch(Map<String, dynamic> journeyPayload) {
    if (!_isPaired) return;
    sendPacket(WatchPacket.create(
      sender: WatchSender.phone,
      type: WatchPacketType.command,
      action: WatchAction.journeyStatusSync,
      payload: {'deviceId': _deviceId, 'replaceKey': 'JOURNEY_STATUS', ...journeyPayload},
    ));
  }

  /// Watch: Khôi phục tức thời toàn cảnh ngữ cảnh hoạt động từ Backend (/active-context/:deviceId)
  Future<void> fetchActiveWatchContext() async {
    if (!_networkEnabled || !_isRunningOnWatch) return;
    try {
      final q = _pairedUserId != null ? '?userId=$_pairedUserId' : '';
      final uri = Uri.parse('${AppConstants.backendBaseUrl}/watch/active-context/$_deviceId$q');
      final res = await _authedRequest(
        () => _client.get(uri, headers: _watchApiHeaders).timeout(const Duration(seconds: 3)),
      );
      if (res.statusCode != 200) return;
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      if (data['timer'] is Map) {
        final t = Map<String, dynamic>.from(data['timer'] as Map);
        final rem = (t['remainingSeconds'] as num?)?.toInt();
        final dl = t['deadline']?.toString() ?? '';
        if (rem != null) {
          _syncedRemainingSeconds = rem;
          _syncedNextDeadline = DateTime.tryParse(dl) ?? DateTime.now().add(Duration(seconds: rem));
          onTimerSyncReceived?.call(rem, dl);
        }
      }
      if (data['activeVictimIncident'] is Map) {
        _activeVictimRescueHud = Map<String, dynamic>.from(data['activeVictimIncident'] as Map);
      }
      if (data['activeHeroMission'] is Map) {
        _activeHeroMission = Map<String, dynamic>.from(data['activeHeroMission'] as Map);
      }
      if (data['activeDisasterAlert'] is Map) {
        _activeDisasterAlert = Map<String, dynamic>.from(data['activeDisasterAlert'] as Map);
      }
      notifyListeners();
    } catch (_) {}
  }

  @override
  void dispose() {
    _cloudPollTimer?.cancel();
    _packetController.close();
    _client.close();
    super.dispose();
  }
}
