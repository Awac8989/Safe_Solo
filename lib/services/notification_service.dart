import 'package:flutter/foundation.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../core/constants.dart';
import 'notification_center_service.dart';

class NotificationService {
  NotificationService._();

  static final NotificationService instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;
  bool _tzInitialized = false;
  void Function(String roomId, {String? senderName})? _chatTapHandler;
  String? _pendingColdStartPayload;

  static const int _medReminderBaseId = 4100;
  static const int _medReminderMaxSlots = 20;

  static const AndroidNotificationChannel _alertsChannel =
      AndroidNotificationChannel(
        'safesolo_alerts',
        'SafeSolo Alerts',
        description: 'Safety alerts, SOS escalation, and overdue check-ins',
        importance: Importance.max,
      );

  static const AndroidNotificationChannel _messagesChannel =
      AndroidNotificationChannel(
        'safesolo_messages',
        'SafeSolo Tin nhắn',
        description: 'Thông báo tin nhắn 2 chiều từ bạn bè, gia đình và kênh cứu hộ',
        importance: Importance.max,
        playSound: true,
        enableVibration: true,
        showBadge: true,
      );

  static const AndroidNotificationChannel _remindersChannel =
      AndroidNotificationChannel(
        'safesolo_reminders',
        'SafeSolo Reminders',
        description: 'Daily reminders, medication prompts, and automation events',
        importance: Importance.high,
      );

  static const AndroidNotificationChannel _backgroundSafetyChannel =
      AndroidNotificationChannel(
        'safesolo_background_safety',
        'SafeSolo Background Safety',
        description: 'Background geofence and safety monitoring',
        importance: Importance.low,
      );

  Future<void> initialize({bool requestPermission = true}) async {
    if (_initialized) {
      return;
    }

    try {
      const androidSettings = AndroidInitializationSettings(
        '@mipmap/ic_launcher',
      );
      const settings = InitializationSettings(android: androidSettings);
      await _plugin.initialize(
        settings: settings,
        onDidReceiveNotificationResponse: _handleNotificationTap,
      );

      final androidImplementation =
          _plugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      await androidImplementation?.createNotificationChannel(_alertsChannel);
      await androidImplementation?.createNotificationChannel(_messagesChannel);
      await androidImplementation?.createNotificationChannel(_remindersChannel);
      await androidImplementation?.createNotificationChannel(_backgroundSafetyChannel);
      if (requestPermission) {
        await androidImplementation?.requestNotificationsPermission();
      }
      final launchDetails = await _plugin.getNotificationAppLaunchDetails();
      if (launchDetails?.didNotificationLaunchApp == true) {
        final launchPayload = (launchDetails?.notificationResponse?.payload ?? '').trim();
        if (launchPayload.isNotEmpty) {
          _pendingColdStartPayload = launchPayload;
          if (_chatTapHandler != null) {
            final pending = _pendingColdStartPayload!;
            _pendingColdStartPayload = null;
            _dispatchPayload(pending);
          }
        }
      }
    } catch (_) {
      if (kDebugMode) {
        debugPrint(
          'NotificationService initialize skipped in current environment.',
        );
      }
    }

    _initialized = true;
  }

  void _ensureTimezone() {
    if (_tzInitialized) return;
    try {
      tz_data.initializeTimeZones();
      tz.setLocalLocation(tz.getLocation('Asia/Ho_Chi_Minh'));
      _tzInitialized = true;
    } catch (_) {}
  }

  void setChatNotificationTapHandler(
    void Function(String roomId, {String? senderName})? handler,
  ) {
    _chatTapHandler = handler;
    if (handler != null && _pendingColdStartPayload != null) {
      final pending = _pendingColdStartPayload!;
      _pendingColdStartPayload = null;
      _dispatchPayload(pending);
    }
  }

  void _handleNotificationTap(NotificationResponse response) {
    final payload = (response.payload ?? '').trim();
    if (payload.isEmpty) return;
    _dispatchPayload(payload);
  }

  void _dispatchPayload(String payload) {
    if (payload.startsWith('chat:')) {
      final raw = payload.substring(5);
      final sepIdx = raw.indexOf('|');
      final roomId = (sepIdx == -1 ? raw : raw.substring(0, sepIdx)).trim();
      String? senderName;
      if (sepIdx != -1 && sepIdx + 1 < raw.length) {
        try {
          senderName = Uri.decodeComponent(raw.substring(sepIdx + 1));
        } catch (_) {
          senderName = raw.substring(sepIdx + 1);
        }
      }
      if (roomId.isNotEmpty) {
        if (_chatTapHandler != null) {
          _chatTapHandler!(roomId, senderName: senderName);
        } else {
          _pendingColdStartPayload = payload;
        }
      }
      return;
    }

    final nav = AppConstants.navigatorKey.currentState;
    if (nav == null) return;
    if (payload.startsWith('medication:')) {
      nav.pushNamed('/medical');
    } else if (payload == 'emergency_sos' || payload == 'guardian_sos') {
      nav.pushNamed('/notifications');
    }
  }

  /// Lập lịch thông báo nhắc uống thuốc hằng ngày thật bằng Android Alarm/zonedSchedule (kể cả khi đóng app)
  Future<int> scheduleDailyMedicationReminders(
    List<Map<String, dynamic>> medications, {
    bool isVietnamese = true,
  }) async {
    await initialize(requestPermission: false);
    _ensureTimezone();

    // Hủy các slot cũ trước khi lập lịch mới
    for (var i = 0; i < _medReminderMaxSlots; i++) {
      try {
        await _plugin.cancel(id: _medReminderBaseId + i);
      } catch (_) {}
    }

    if (!_tzInitialized || medications.isEmpty) return 0;

    int scheduledCount = 0;
    final now = tz.TZDateTime.now(tz.local);

    for (var i = 0; i < medications.length && i < _medReminderMaxSlots; i++) {
      final med = medications[i];
      final name = '${med['name'] ?? ''}'.trim();
      final dosage = '${med['dosage'] ?? ''}'.trim();
      final timeStr = '${med['timeHHmm'] ?? ''}'.trim();
      final parts = timeStr.split(':');
      if (name.isEmpty || parts.length != 2) continue;
      final hour = int.tryParse(parts[0]);
      final minute = int.tryParse(parts[1]);
      if (hour == null || minute == null || hour < 0 || hour > 23 || minute < 0 || minute > 59) {
        continue;
      }

      var target = tz.TZDateTime(tz.local, now.year, now.month, now.day, hour, minute);
      if (!target.isAfter(now)) {
        target = target.add(const Duration(days: 1));
      }

      final details = NotificationDetails(
        android: AndroidNotificationDetails(
          _remindersChannel.id,
          _remindersChannel.name,
          channelDescription: _remindersChannel.description,
          importance: Importance.high,
          priority: Priority.high,
        ),
      );

      final title = isVietnamese ? '💊 Đến giờ uống thuốc ($timeStr)' : '💊 Medication reminder ($timeStr)';
      final body = dosage.isNotEmpty
          ? (isVietnamese ? '$name · $dosage — Chạm để đánh dấu đã uống & gia hạn bình an.' : '$name · $dosage — Tap to mark taken.')
          : (isVietnamese ? '$name — Chạm để xác nhận đã uống.' : '$name — Tap to confirm taken.');

      try {
        await _plugin.zonedSchedule(
          id: _medReminderBaseId + i,
          title: title,
          body: body,
          scheduledDate: target,
          notificationDetails: details,
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
          matchDateTimeComponents: DateTimeComponents.time,
          payload: 'medication:${med['id'] ?? i}',
        );
        scheduledCount++;
      } catch (_) {
        try {
          await _plugin.zonedSchedule(
            id: _medReminderBaseId + i,
            title: title,
            body: body,
            scheduledDate: target,
            notificationDetails: details,
            androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
            matchDateTimeComponents: DateTimeComponents.time,
            payload: 'medication:${med['id'] ?? i}',
          );
          scheduledCount++;
        } catch (_) {}
      }
    }
    return scheduledCount;
  }

  Future<void> showOverdueCheckIn({required bool isVietnamese}) async {
    await _show(
      id: 3101,
      title: isVietnamese ? 'Cần điểm danh' : 'Check-in needed',
      body: isVietnamese
          ? 'Bạn đã quá hạn điểm danh. Hãy xác nhận an toàn ngay bây giờ.'
          : 'Your check-in is overdue. Please confirm you are safe now.',
      channelId: _alertsChannel.id,
      channelName: _alertsChannel.name,
      channelDescription: _alertsChannel.description ?? '',
    );
  }

  Future<void> showDailyReminder(
    String hhmm, {
    required bool isVietnamese,
  }) async {
    await _show(
      id: 3201,
      title: isVietnamese ? 'Nhắc điểm danh hằng ngày' : 'Daily check-in reminder',
      body: isVietnamese
          ? 'Đã đến giờ $hhmm. Hãy mở SafeSolo và xác nhận bạn vẫn ổn.'
          : 'It is $hhmm. Open SafeSolo and confirm you are okay.',
      channelId: _remindersChannel.id,
      channelName: _remindersChannel.name,
      channelDescription: _remindersChannel.description ?? '',
    );
  }

  Future<void> showMedicationReminder(
    String hhmm, {
    required bool isVietnamese,
  }) async {
    await _show(
      id: 3202,
      title: isVietnamese ? 'Nhắc uống thuốc' : 'Medication reminder',
      body: isVietnamese
          ? 'Đã đến giờ $hhmm. Hãy kiểm tra thuốc và cập nhật trạng thái.'
          : 'It is $hhmm. Please check your medication and update your status.',
      channelId: _remindersChannel.id,
      channelName: _remindersChannel.name,
      channelDescription: _remindersChannel.description ?? '',
    );
  }

  Future<void> showHomeArrivalAutoCheckIn({
    required bool isVietnamese,
  }) async {
    await _show(
      id: 3203,
      title: isVietnamese ? 'Đã về vùng an toàn' : 'Back in your safe zone',
      body: isVietnamese
          ? 'SafeSolo đã phát hiện bạn về gần nhà và gửi check-in tự động.'
          : 'SafeSolo detected that you are back near home and sent an automatic check-in.',
      channelId: _remindersChannel.id,
      channelName: _remindersChannel.name,
      channelDescription: _remindersChannel.description ?? '',
    );
  }

  Future<void> showFallDetected({required bool isVietnamese}) async {
    await _show(
      id: 3204,
      title: isVietnamese ? 'Phát hiện té ngã' : 'Fall detected',
      body: isVietnamese
          ? 'SafeSolo đã ghi nhận va chạm mạnh và đang kích hoạt quy trình an toàn.'
          : 'SafeSolo detected a strong impact and is starting the safety flow.',
      channelId: _alertsChannel.id,
      channelName: _alertsChannel.name,
      channelDescription: _alertsChannel.description ?? '',
    );
  }

  Future<void> showShakeSosTriggered({required bool isVietnamese}) async {
    await _show(
      id: 3205,
      title: isVietnamese
          ? 'Đã kích hoạt SOS bằng lắc máy'
          : 'Shake SOS triggered',
      body: isVietnamese
          ? 'SafeSolo đã gửi tín hiệu SOS khẩn cấp từ cảm biến thiết bị.'
          : 'SafeSolo sent an emergency SOS signal from the device sensor.',
      channelId: _alertsChannel.id,
      channelName: _alertsChannel.name,
      channelDescription: _alertsChannel.description ?? '',
    );
  }

  Future<void> showNotification({
    required String title,
    required String body,
    int? id,
  }) async {
    await _show(
      id: id ?? 3999,
      title: title,
      body: body,
      channelId: _alertsChannel.id,
      channelName: _alertsChannel.name,
      channelDescription: _alertsChannel.description ?? '',
    );
  }

  Future<void> showChatMessageNotification({
    required String roomId,
    required String senderName,
    required String preview,
    String? messageId,
    String? roomTitle,
    bool isGroupOrIncident = false,
  }) async {
    final cleanRoomId = roomId.trim();
    if (cleanRoomId.isEmpty) return;
    final cleanSender = senderName.trim().isNotEmpty ? senderName.trim() : 'Người thân SafeSolo';
    final cleanPreview = preview.trim().isNotEmpty ? preview.trim() : 'Bạn có tin nhắn mới';
    final title = (isGroupOrIncident && roomTitle != null && roomTitle.trim().isNotEmpty)
        ? '$cleanSender · ${roomTitle.trim()}'
        : cleanSender;
    final notifId = 5100 + (cleanRoomId.hashCode.abs() % 800);
    final payload = 'chat:$cleanRoomId|${Uri.encodeComponent(cleanSender)}';

    await _show(
      id: notifId,
      title: title,
      body: cleanPreview,
      channelId: _messagesChannel.id,
      channelName: _messagesChannel.name,
      channelDescription: _messagesChannel.description ?? '',
      payload: payload,
      notifTypeOverride: 'CHAT',
      groupKey: 'safesolo_chat_$cleanRoomId',
      metadata: {
        'roomId': cleanRoomId,
        'senderName': cleanSender,
        if (messageId != null && messageId.isNotEmpty) 'messageId': messageId,
      },
    );
  }

  Future<void> showRemoteMessage(RemoteMessage message) async {
    final data = message.data;
    final type = (data['type'] ?? data['eventType'] ?? '').toString().toUpperCase();
    final notification = message.notification;

    if (type == 'CHAT_MESSAGE') {
      final roomId = (data['roomId'] ?? '').toString().trim();
      final senderName = (data['senderName'] ?? notification?.title ?? 'Người thân SafeSolo').toString();
      final preview = (data['preview'] ?? notification?.body ?? data['body'] ?? 'Bạn có tin nhắn mới').toString();
      final roomTitle = data['roomTitle']?.toString();
      final roomType = (data['roomType'] ?? 'DIRECT').toString().toUpperCase();
      if (roomId.isNotEmpty) {
        await showChatMessageNotification(
          roomId: roomId,
          senderName: senderName,
          preview: preview,
          messageId: data['messageId']?.toString(),
          roomTitle: roomTitle,
          isGroupOrIncident: roomType == 'GROUP' || roomType == 'INCIDENT',
        );
        return;
      }
    }

    final title = (notification?.title ?? data['title']?.toString())?.trim();
    final body = (notification?.body ?? data['body']?.toString() ?? data['message']?.toString())?.trim();
    if ((title == null || title.isEmpty) && (body == null || body.isEmpty)) {
      return;
    }

    await _show(
      id: message.hashCode,
      title: title?.isNotEmpty == true ? title! : 'SafeSolo',
      body: body?.isNotEmpty == true ? body! : '',
      channelId: _alertsChannel.id,
      channelName: _alertsChannel.name,
      channelDescription: _alertsChannel.description ?? '',
      metadata: data.isNotEmpty ? Map<String, dynamic>.from(data) : null,
    );
  }

  Future<void> showAlert({
    required int id,
    required String title,
    required String body,
  }) async {
    await _show(
      id: id,
      title: title,
      body: body,
      channelId: _alertsChannel.id,
      channelName: _alertsChannel.name,
      channelDescription: _alertsChannel.description ?? '',
    );
  }

  Future<void> _show({
    required int id,
    required String title,
    required String body,
    required String channelId,
    required String channelName,
    required String channelDescription,
    String? payload,
    String? notifTypeOverride,
    Map<String, dynamic>? metadata,
    String? groupKey,
  }) async {
    // Record into notification center
    String notifType = notifTypeOverride ?? 'SYSTEM';
    if (notifTypeOverride == null) {
      final lowerTitle = title.toLowerCase();
      if (channelId == _messagesChannel.id) {
        notifType = 'CHAT';
      } else if (channelId == _alertsChannel.id || lowerTitle.contains('sos') || lowerTitle.contains('ngã') || lowerTitle.contains('fall')) {
        notifType = 'SOS';
      } else if (channelId == _remindersChannel.id || lowerTitle.contains('điểm danh') || lowerTitle.contains('check-in')) {
        notifType = 'CHECKIN';
      }
    }
    NotificationCenterService.instance.addNotification(
      title: title,
      body: body,
      type: notifType,
      metadata: metadata,
    );

    await initialize();
    try {
      final details = NotificationDetails(
        android: AndroidNotificationDetails(
          channelId,
          channelName,
          channelDescription: channelDescription,
          importance: Importance.max,
          priority: Priority.high,
          playSound: true,
          enableVibration: true,
          groupKey: groupKey,
        ),
      );
      await _plugin.show(
        id: id,
        title: title,
        body: body,
        notificationDetails: details,
        payload: payload,
      );
    } catch (_) {
      if (kDebugMode) {
        debugPrint('NotificationService show skipped in current environment.');
      }
    }
  }
}
