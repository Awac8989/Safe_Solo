import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../core/constants.dart';
import 'api_service.dart';
import 'native_alarm_bridge.dart';
import 'notification_service.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    WidgetsFlutterBinding.ensureInitialized();
    if (AppConstants.hasFirebaseConfig && Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: FirebaseOptions(
          apiKey: AppConstants.firebaseApiKey,
          appId: AppConstants.firebaseAppId,
          messagingSenderId: AppConstants.firebaseMessagingSenderId,
          projectId: AppConstants.firebaseProjectId,
          storageBucket: AppConstants.firebaseStorageBucket.isNotEmpty
              ? AppConstants.firebaseStorageBucket
              : null,
        ),
      );
    }

    final data = message.data;
    final type = (data['type'] ?? data['eventType'] ?? '').toString().toUpperCase();
    if (type == 'HERO_DISPATCH_REQUEST') {
      final dist = data['distanceMeters']?.toString() ?? '500';
      final incidentType = data['incidentType']?.toString() ?? 'KHẨN CẤP';
      final severity = data['severityLevel']?.toString() ?? 'P1_CRITICAL';
      final area = data['approxAddress']?.toString() ?? 'Khu vực lân cận';
      await NativeAlarmBridge.instance.showHeroDispatchFullScreenAlarm(
        title: '🆘 ĐIỀU PHỐI HIỆP SĨ ($severity)',
        body: '$incidentType cách ~${dist}m · $area. Mở ngay để nhận ca!',
        payload: Map<String, dynamic>.from(data),
      );
    } else if (type == 'GUARDIAN_SOS_ALERT' || type == 'GUARDIAN_SOS_ESCALATION' || type == 'SOS_ALERT') {
      final victimName = data['victimName']?.toString() ?? 'Người thân SafeSolo';
      final step = int.tryParse('${data['escalationStep'] ?? 1}') ?? 1;
      final isEsc = type == 'GUARDIAN_SOS_ESCALATION' || step > 1;
      final sbarHint = (data['sbarOneLiner'] ?? '').toString().trim();
      await NativeAlarmBridge.instance.showEmergencyFullScreenNotification(
        title: isEsc
            ? '🚨 NHẮC LẶP BƯỚC $step/3: $victimName CẦN CỨU GẤP!'
            : '🚨 CẢNH BÁO SOS KHẨN CẤP',
        body: sbarHint.isNotEmpty
            ? sbarHint
            : '$victimName vừa kích hoạt tín hiệu cứu nạn khẩn cấp!',
        action: 'GUARDIAN_SOS_ALERT',
        payload: Map<String, dynamic>.from(data),
      );
    } else {
      await NotificationService.instance.initialize();
      await NotificationService.instance.showRemoteMessage(message);
    }
  } catch (_) {
    // Background handler must never crash the isolate.
  }
}

class PushNotificationService {
  PushNotificationService._();

  static final PushNotificationService instance = PushNotificationService._();

  final ApiService _api = ApiService();
  StreamSubscription<String>? _tokenRefreshSubscription;
  StreamSubscription<RemoteMessage>? _foregroundMessageSubscription;
  StreamSubscription<RemoteMessage>? _openedAppSubscription;
  void Function(String type, Map<String, dynamic> data)? _rescuePushHandler;
  void Function(String roomId, {String? senderName})? _chatPushTapHandler;
  String? Function()? _activeChatRoomIdProvider;
  String? _currentToken;
  String? _lastSyncedUserId;
  bool _initialized = false;

  FirebaseMessaging get _messaging => FirebaseMessaging.instance;

  bool get isConfigured => AppConstants.firebasePushEnabled;

  void setRescuePushHandler(void Function(String type, Map<String, dynamic> data)? handler) {
    _rescuePushHandler = handler;
  }

  void setChatPushHandlers({
    void Function(String roomId, {String? senderName})? onTap,
    String? Function()? activeRoomIdProvider,
  }) {
    _chatPushTapHandler = onTap;
    _activeChatRoomIdProvider = activeRoomIdProvider;
  }

  void _routeIncomingRemoteMessage(RemoteMessage message, {bool fromUserTap = false}) {
    final data = Map<String, dynamic>.from(message.data);
    final type = (data['type'] ?? data['eventType'] ?? '').toString().toUpperCase();
    if (type == 'CHAT_MESSAGE') {
      final roomId = (data['roomId'] ?? '').toString().trim();
      final senderName = (data['senderName'] ?? message.notification?.title ?? 'Người thân SafeSolo').toString();
      if (fromUserTap) {
        if (roomId.isNotEmpty) {
          _chatPushTapHandler?.call(roomId, senderName: senderName);
        }
        return;
      }
      final activeRoomId = _activeChatRoomIdProvider?.call();
      if (roomId.isNotEmpty && activeRoomId == roomId) {
        return; // User is currently viewing this chat room
      }
      unawaited(NotificationService.instance.showRemoteMessage(message));
      return;
    }
    if (type == 'HERO_DISPATCH_REQUEST' ||
        type == 'GUARDIAN_SOS_ALERT' ||
        type == 'GUARDIAN_SOS_ESCALATION' ||
        type == 'SOS_ALERT') {
      _rescuePushHandler?.call(type, data);
      if (!fromUserTap && type == 'HERO_DISPATCH_REQUEST') {
        final dist = data['distanceMeters']?.toString() ?? '500';
        final incidentType = data['incidentType']?.toString() ?? 'KHẨN CẤP';
        final area = data['approxAddress']?.toString() ?? 'Khu vực lân cận';
        unawaited(NativeAlarmBridge.instance.showHeroDispatchFullScreenAlarm(
          title: '🆘 ĐIỀU PHỐI HIỆP SĨ KHẨN CẤP',
          body: '$incidentType cách ~${dist}m · $area',
          payload: data,
        ));
      } else if (!fromUserTap && (type == 'GUARDIAN_SOS_ALERT' || type == 'GUARDIAN_SOS_ESCALATION')) {
        final victimName = data['victimName']?.toString() ?? 'Người thân SafeSolo';
        final step = int.tryParse('${data['escalationStep'] ?? 1}') ?? 1;
        final isEsc = type == 'GUARDIAN_SOS_ESCALATION' || step > 1;
        unawaited(NativeAlarmBridge.instance.showEmergencyFullScreenNotification(
          title: isEsc
              ? '🚨 NHẮC LẶP BƯỚC $step/3: $victimName CẦN CỨU GẤP!'
              : '🚨 CẢNH BÁO SOS KHẨN CẤP',
          body: (data['sbarOneLiner']?.toString().trim().isNotEmpty == true)
              ? data['sbarOneLiner'].toString().trim()
              : '$victimName đang cần hỗ trợ khẩn cấp!',
          action: 'GUARDIAN_SOS_ALERT',
          payload: data,
        ));
      }
      return;
    }
    if (!fromUserTap) {
      unawaited(NotificationService.instance.showRemoteMessage(message));
    }
  }

  Future<bool> initialize() async {
    if (!isConfigured) {
      return false;
    }

    try {
      if (!_initialized) {
        if (Firebase.apps.isEmpty) {
          await Firebase.initializeApp(
            options: FirebaseOptions(
              apiKey: AppConstants.firebaseApiKey,
              appId: AppConstants.firebaseAppId,
              messagingSenderId: AppConstants.firebaseMessagingSenderId,
              projectId: AppConstants.firebaseProjectId,
              storageBucket: AppConstants.firebaseStorageBucket.isNotEmpty
                  ? AppConstants.firebaseStorageBucket
                  : null,
            ),
          );
        }

        await _messaging.requestPermission(
          alert: true,
          announcement: false,
          badge: true,
          carPlay: false,
          criticalAlert: true,
          provisional: false,
          sound: true,
        );

        await NotificationService.instance.initialize();

        _foregroundMessageSubscription ??= FirebaseMessaging.onMessage.listen(
          (message) => _routeIncomingRemoteMessage(message, fromUserTap: false),
        );

        _openedAppSubscription ??= FirebaseMessaging.onMessageOpenedApp.listen(
          (message) => _routeIncomingRemoteMessage(message, fromUserTap: true),
        );

        final initialMsg = await _messaging.getInitialMessage();
        if (initialMsg != null) {
          _routeIncomingRemoteMessage(initialMsg, fromUserTap: true);
        }

        _tokenRefreshSubscription ??= _messaging.onTokenRefresh.listen((token) {
          _currentToken = token;
          final uid = _lastSyncedUserId;
          if (uid != null && uid.isNotEmpty && token.isNotEmpty) {
            unawaited(_api.registerPushToken(userId: uid, pushToken: token).catchError((_) {}));
          }
        });

        FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
        _initialized = true;
      }

      _currentToken ??= await _messaging.getToken();
      return _currentToken?.isNotEmpty == true;
    } catch (error) {
      if (kDebugMode) {
        debugPrint('Firebase push init skipped: $error');
      }
      return false;
    }
  }

  Future<String?> getToken() async {
    try {
      await initialize();
      _currentToken ??= await _messaging.getToken();
      return _currentToken;
    } catch (_) {
      return null;
    }
  }

  Future<void> syncTokenForUser(String? userId) async {
    if (userId == null || userId.isEmpty || !isConfigured) {
      return;
    }
    _lastSyncedUserId = userId;

    final token = await getToken();
    if (token == null || token.isEmpty) {
      return;
    }

    try {
      await _api.registerPushToken(userId: userId, pushToken: token);
    } catch (error) {
      if (kDebugMode) {
        debugPrint('Push token sync failed: $error');
      }
    }
  }

  Future<void> removeTokenForUser(String? userId) async {
    if (userId == null || userId.isEmpty || !isConfigured) {
      return;
    }

    final token = _currentToken ?? await _messaging.getToken();
    if (token == null || token.isEmpty) {
      return;
    }

    try {
      await _api.removePushToken(userId: userId, pushToken: token);
    } catch (error) {
      if (kDebugMode) {
        debugPrint('Push token remove failed: $error');
      }
    }
  }

  Future<void> dispose() async {
    await _tokenRefreshSubscription?.cancel();
    _tokenRefreshSubscription = null;
    await _foregroundMessageSubscription?.cancel();
    _foregroundMessageSubscription = null;
    await _openedAppSubscription?.cancel();
    _openedAppSubscription = null;
  }
}
