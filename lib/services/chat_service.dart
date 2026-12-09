import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:socket_io_client/socket_io_client.dart' as io;
import '../core/constants.dart';
import 'watch_sync_manager.dart';

class FriendshipRequiredException implements Exception {
  const FriendshipRequiredException({
    required this.message,
    this.code = 'FRIENDSHIP_REQUIRED',
    this.relationStatus = 'NONE',
    this.targetUserId,
    this.connectionId,
  });

  final String message;
  final String code;
  final String relationStatus;
  final String? targetUserId;
  final String? connectionId;

  bool get isBlocked => code == 'BLOCKED_BY_USER' || relationStatus == 'BLOCKED';

  @override
  String toString() => message;
}

class ChatService {
  static final ChatService _instance = ChatService._internal();
  static ChatService get instance => _instance;

  ChatService._internal();

  io.Socket? _socket;
  String? _token;
  String? _userId;
  String? _connectedSocketUrl;
  String? get token => _token;
  String? get userId => _userId;
  bool get isConnected => _socket?.connected == true;
  final _client = http.Client();

  final List<Function(Map<String, dynamic>)> _messageListeners = [];
  final List<Function(Map<String, dynamic>)> _familyCardUpdateListeners = [];
  final List<Function(String, Map<String, dynamic>)> _chatEventListeners = [];
  final List<Function(String, Map<String, dynamic>)> _inboxListeners = [];
  final List<Function(Map<String, dynamic>)> _momentListeners = [];
  final List<Function(String, Map<String, dynamic>)> _momentUpdateListeners = [];
  final List<Function(String, Map<String, dynamic>)> _radarListeners = [];
  final List<Function(String, Map<String, dynamic>)> _callListeners = [];
  final List<Function(String, Map<String, dynamic>)> _socialListeners = [];
  final Set<String> _joinedRoomIds = {};

  void addInboxListener(Function(String eventName, Map<String, dynamic> payload) listener) {
    if (!_inboxListeners.contains(listener)) {
      _inboxListeners.add(listener);
    }
  }

  void removeInboxListener(Function(String eventName, Map<String, dynamic> payload) listener) {
    _inboxListeners.remove(listener);
  }

  void addSocialListener(Function(String eventName, Map<String, dynamic> payload) listener) {
    if (!_socialListeners.contains(listener)) {
      _socialListeners.add(listener);
    }
  }

  void removeSocialListener(Function(String eventName, Map<String, dynamic> payload) listener) {
    _socialListeners.remove(listener);
  }

  void addCallListener(Function(String eventName, Map<String, dynamic> payload) listener) {
    if (!_callListeners.contains(listener)) {
      _callListeners.add(listener);
    }
  }

  void removeCallListener(Function(String eventName, Map<String, dynamic> payload) listener) {
    _callListeners.remove(listener);
  }

  void addMomentUpdateListener(Function(String eventName, Map<String, dynamic> payload) listener) {
    if (!_momentUpdateListeners.contains(listener)) {
      _momentUpdateListeners.add(listener);
    }
  }

  void removeMomentUpdateListener(Function(String eventName, Map<String, dynamic> payload) listener) {
    _momentUpdateListeners.remove(listener);
  }

  void addRadarListener(Function(String eventName, Map<String, dynamic> payload) listener) {
    if (!_radarListeners.contains(listener)) {
      _radarListeners.add(listener);
    }
  }

  void removeRadarListener(Function(String eventName, Map<String, dynamic> payload) listener) {
    _radarListeners.remove(listener);
  }

  void addMomentListener(Function(Map<String, dynamic>) listener) {
    if (!_momentListeners.contains(listener)) {
      _momentListeners.add(listener);
    }
  }

  void removeMomentListener(Function(Map<String, dynamic>) listener) {
    _momentListeners.remove(listener);
  }

  void addMessageListener(Function(Map<String, dynamic>) listener) {
    if (!_messageListeners.contains(listener)) {
      _messageListeners.add(listener);
    }
  }

  void removeMessageListener(Function(Map<String, dynamic>) listener) {
    _messageListeners.remove(listener);
  }

  void addFamilyCardUpdateListener(Function(Map<String, dynamic>) listener) {
    if (!_familyCardUpdateListeners.contains(listener)) {
      _familyCardUpdateListeners.add(listener);
    }
  }

  void removeFamilyCardUpdateListener(Function(Map<String, dynamic>) listener) {
    _familyCardUpdateListeners.remove(listener);
  }

  /// Nhóm 50: Lắng nghe sự kiện realtime mở rộng của phòng chat
  /// (`chat:message_updated`, `chat:pinned_updated`, `chat:streak_updated`,
  ///  `chat:theme_updated`, `chat:typing`, `chat:read_receipt`, `chat:note_updated`).
  void addChatEventListener(Function(String eventName, Map<String, dynamic> payload) listener) {
    if (!_chatEventListeners.contains(listener)) {
      _chatEventListeners.add(listener);
    }
  }

  void removeChatEventListener(Function(String eventName, Map<String, dynamic> payload) listener) {
    _chatEventListeners.remove(listener);
  }

  void emitTyping(String roomId, bool isTyping, {String? fullName}) {
    if (roomId.isEmpty || _socket == null || !_socket!.connected) return;
    _socket?.emit('chat:typing', {
      'roomId': roomId,
      'isTyping': isTyping,
      if (fullName != null && fullName.isNotEmpty) 'fullName': fullName,
    });
  }

  String get _socketUrl {
    final base = AppConstants.backendBaseUrl;
    if (base.endsWith('/api')) {
      return base.substring(0, base.length - 4);
    }
    return base;
  }

  Map<String, String> _buildHeaders({
    String? token,
    String? userId,
    bool jsonContent = true,
  }) {
    final effectiveToken = (token != null && token.isNotEmpty) ? token : _token;
    final effectiveUserId = (userId != null && userId.isNotEmpty) ? userId : _userId;
    return {
      if (jsonContent) 'Content-Type': 'application/json',
      'x-api-key': 'android-app-key-abc',
      if (effectiveToken != null && effectiveToken.isNotEmpty)
        'Authorization': 'Bearer $effectiveToken',
      if (effectiveUserId != null && effectiveUserId.isNotEmpty)
        'x-user-id': effectiveUserId,
    };
  }

  void connect(String token, {String? userId}) {
    connectSession(token: token, userId: userId ?? _userId);
  }

  void connectSession({String? token, String? userId}) {
    if (WatchSyncManager.kIsTesting) return;
    final cleanToken = (token ?? '').trim();
    final cleanUserId = (userId ?? '').trim();
    if (cleanToken.isEmpty && cleanUserId.isEmpty) return;

    final targetUrl = _socketUrl;
    final sameCredentials =
        _socket != null &&
        _socket!.connected &&
        (_connectedSocketUrl ?? '') == targetUrl &&
        (_token ?? '') == cleanToken &&
        (_userId ?? '') == cleanUserId;
    if (sameCredentials) return;

    if (_socket != null) {
      _socket?.disconnect();
      _socket?.dispose();
      _socket = null;
    }

    _token = cleanToken.isNotEmpty ? cleanToken : null;
    _userId = cleanUserId.isNotEmpty ? cleanUserId : null;
    _connectedSocketUrl = targetUrl;

    final authMap = <String, dynamic>{
      'apiKey': 'android-app-key-abc',
      if (_token != null) 'token': _token,
      if (_userId != null) 'userId': _userId,
    };

    _socket = io.io(
      targetUrl,
      io.OptionBuilder()
          .setTransports(['websocket', 'polling'])
          .enableReconnection()
          .setReconnectionAttempts(9999)
          .setReconnectionDelay(1500)
          .setReconnectionDelayMax(6000)
          .disableAutoConnect()
          .setAuth(authMap)
          .build(),
    );

    _socket!.onConnect((_) {
      debugPrint('ChatService connected to socket ($targetUrl, userId=$_userId)');
      for (final roomId in List<String>.from(_joinedRoomIds)) {
        _socket?.emit('join_rescue_room', roomId);
      }
    });

    _socket!.onDisconnect((_) {
      debugPrint('ChatService disconnected from socket');
    });

    _socket!.on('new_message', (data) {
      if (data is Map) {
        final payload = Map<String, dynamic>.from(data);
        for (final listener in List.of(_messageListeners)) {
          listener(payload);
        }
      }
    });

    _socket!.on('new_moment', (data) {
      if (data is Map) {
        final payload = Map<String, dynamic>.from(data);
        for (final listener in List.of(_momentListeners)) {
          listener(payload);
        }
      }
    });

    for (final momentEv in const ['moment:reacted', 'moment:replied', 'moment:need_checkin_alert']) {
      _socket!.on(momentEv, (data) {
        if (data is Map) {
          final payload = Map<String, dynamic>.from(data);
          for (final listener in List.of(_momentUpdateListeners)) {
            listener(momentEv, payload);
          }
        }
      });
    }

    _socket!.on('message_sent', (data) {
      if (data is Map) {
        final payload = Map<String, dynamic>.from(data);
        for (final listener in List.of(_messageListeners)) {
          listener(payload);
        }
      }
    });

    _socket!.on('family:card_updated', (data) {
      if (data is Map) {
        final payload = Map<String, dynamic>.from(data);
        for (final listener in List.of(_familyCardUpdateListeners)) {
          listener(payload);
        }
      }
    });

    const nextGenChatEvents = [
      'chat:message_updated',
      'chat:pinned_updated',
      'chat:streak_updated',
      'chat:theme_updated',
      'chat:typing',
      'chat:read_receipt',
      'chat:note_updated',
    ];
    for (final ev in nextGenChatEvents) {
      _socket!.on(ev, (data) {
        final payload = data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
        for (final listener in List.of(_chatEventListeners)) {
          listener(ev, payload);
        }
      });
    }

    // SafeCall 2-Way Voice & Video Call Events (bao gồm WebRTC Signaling HD Nhóm 48)
    const callEvents = [
      'call:incoming',
      'call:ringing',
      'call:accepted',
      'call:rejected',
      'call:ended',
      'call:busy',
      'call:audio_chunk',
      'call:video_frame',
      'call:toggle_video',
      'call:sos_alert',
      'call:webrtc_offer',
      'call:webrtc_answer',
      'call:webrtc_ice',
      'call:quality_mode',
    ];
    for (final event in callEvents) {
      _socket!.on(event, (data) {
        final payload = data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
        for (final listener in List.of(_callListeners)) {
          listener(event, payload);
        }
      });
    }

    for (final inboxEv in const ['inbox:updated', 'inbox:read']) {
      _socket!.on(inboxEv, (data) {
        final payload = data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
        for (final listener in List.of(_inboxListeners)) {
          listener(inboxEv, payload);
        }
      });
    }

    // Real Friend Requests, 1-Tap Safety Ping & Mini Social Feed Events (Nhóm 19 & Nhóm 46)
    const socialEvents = [
      'friend:request_received',
      'friend:request_accepted',
      'friend:removed',
      'family:ping_received',
      'family:ping_responded',
      'toc:official_document_issued',
      'social:post_created',
      'social:post_reacted',
      'social:comment_added',
      'social:post_deleted',
    ];
    for (final event in socialEvents) {
      _socket!.on(event, (data) {
        final payload = data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
        for (final listener in List.of(_socialListeners)) {
          listener(event, payload);
        }
      });
    }

    // Real-time Business Logic Events
    const radarEvents = [
      'GUARDIAN_SOS_ALERT',
      'GUARDIAN_SOS_CANCELLED',
      'GUARDIAN_SOS_ESCALATION',
      'GUARDIAN_ACK_UPDATE',
      'sos:guardian_ack',
      'OMNICHANNEL_DISPATCH_UPDATE',
      'DISASTER_ALERT_CREATED',
      'DISASTER_ALERT_RESOLVED',
      'hazard:created',
      'hazard:updated',
      'hazard:resolved',
      'GUARDIAN_WELFARE_CHECK',
      'GUARDIAN_WELFARE_RESOLVED',
      'EMERGENCY_SOS',
      'PROXIMITY_BEACON_TRIGGERED',
      'HERO_DISPATCH_REQUEST',
      'HERO_MISSION_CANCELLED_TIMEOUT',
      'HERO_REASSIGNED',
      'INCIDENT_RING_EXPANDED',
      'INCIDENT_ESCALATED_115',
      'RADAR_INCIDENT_CREATED',
      'RADAR_INCIDENT_RESOLVED',
      'HERO_ACCEPTED',
      'BUDDY_PAIRED',
      'HERO_LOCATION_UPDATE',
      'VICTIM_LOCATION_UPDATE',
      'HANDSHAKE_VERIFIED',
      'BREAK_GLASS_UNLOCKED',
      'SCENE_SAFETY_UPDATED',
      'SCENE_HAZARD_ALERT',
      'HERO_BACKUP_REQUESTED',
      'CLINICAL_ASSESSMENT_UPDATED',
      'TOURNIQUET_ALERT',
      'FIRST_AID_RECORDED',
      'INCIDENT_HANDED_OVER',
      'HERO_ARRIVED',
      'DEVICE_SIGNAL_UPDATE',
    ];

    for (final event in radarEvents) {
      _socket!.on(event, (data) {
        final payload = data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
        for (final listener in List.of(_radarListeners)) {
          listener(event, payload);
        }
      });
    }

    _socket!.connect();
  }

  void disconnect() {
    _socket?.disconnect();
    _socket?.dispose();
    _socket = null;
    _token = null;
    _userId = null;
    _joinedRoomIds.clear();
  }

  void emitRaw(String event, dynamic payload) {
    if (_socket != null && _socket!.connected) {
      _socket!.emit(event, payload);
    }
  }

  void joinRoom(String roomId) {
    final clean = roomId.trim();
    if (clean.isEmpty) return;
    _joinedRoomIds.add(clean);
    if (_socket != null && _socket!.connected) {
      _socket!.emit('join_rescue_room', clean);
    }
  }

  void leaveRoom(String roomId) {
    final clean = roomId.trim();
    if (clean.isEmpty) return;
    _joinedRoomIds.remove(clean);
    if (_socket != null && _socket!.connected) {
      _socket!.emit('leave_rescue_room', clean);
    }
  }

  void joinIncidentRoom(String incidentId) {
    final clean = incidentId.trim();
    if (clean.isNotEmpty && _socket != null && _socket!.connected) {
      _socket!.emit('incident:join', clean);
    }
  }

  void leaveIncidentRoom(String incidentId) {
    final clean = incidentId.trim();
    if (clean.isNotEmpty && _socket != null && _socket!.connected) {
      _socket!.emit('incident:leave', clean);
    }
  }

  void sendMessageSocket(
    String roomId,
    String messageType,
    String content, {
    Map<String, dynamic>? metadata,
  }) {
    if (_socket != null && _socket!.connected) {
      _socket!.emit('send_message', {
        'roomId': roomId,
        'messageType': messageType,
        'content': content,
        if (metadata != null) 'metadata': metadata,
      });
    }
  }

  Future<List<Map<String, dynamic>>> getInbox({String? token, String? userId}) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/chat/inbox');
    final response = await _client.get(
      uri,
      headers: _buildHeaders(token: token, userId: userId),
    );
    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body);
      if (data['success'] == true) {
        return List<Map<String, dynamic>>.from(
          (data['data']['rooms'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)),
        );
      }
    }
    throw Exception('Failed to load inbox: ${response.statusCode}');
  }

  Future<void> markRoomAsRead(
    String roomId, {
    String? token,
    String? userId,
  }) async {
    final clean = roomId.trim();
    if (clean.isEmpty) return;
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/chat/$clean/read');
    await _client.post(
      uri,
      headers: _buildHeaders(token: token, userId: userId),
    );
  }

  Future<List<Map<String, dynamic>>> getContacts({String? token, String? userId}) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/chat/contacts');
    final response = await _client.get(
      uri,
      headers: _buildHeaders(token: token, userId: userId),
    );
    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body);
      if (data['success'] == true) {
        return List<Map<String, dynamic>>.from(
          (data['data']['contacts'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)),
        );
      }
    }
    throw Exception('Failed to load contacts: ${response.statusCode}');
  }

  void _throwIfFriendshipError(http.Response response) {
    if (response.statusCode != 403) return;
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map) {
        final details = decoded['details'] is Map
            ? Map<String, dynamic>.from(decoded['details'] as Map)
            : <String, dynamic>{};
        final code = (decoded['code'] ?? details['code'] ?? '').toString();
        if (code == 'FRIENDSHIP_REQUIRED' || code == 'BLOCKED_BY_USER') {
          throw FriendshipRequiredException(
            message: (decoded['error'] ?? decoded['message'] ?? 'Bạn cần kết bạn trước khi nhắn tin và gọi điện.')
                .toString(),
            code: code,
            relationStatus: (decoded['relationStatus'] ?? details['relationStatus'] ?? 'NONE').toString(),
            targetUserId: (details['targetUserId'] ?? decoded['targetUserId'])?.toString(),
            connectionId: (details['connectionId'] ?? decoded['connectionId'])?.toString(),
          );
        }
      }
    } catch (e) {
      if (e is FriendshipRequiredException) rethrow;
    }
  }

  Future<Map<String, dynamic>> getOrCreateDirectRoom({
    String? token,
    String? userId,
    String? targetUserId,
    String? targetPhone,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/chat/direct-room');
    final response = await _client.post(
      uri,
      headers: _buildHeaders(token: token, userId: userId),
      body: jsonEncode({
        if (targetUserId != null && targetUserId.isNotEmpty) 'targetUserId': targetUserId,
        if (targetPhone != null && targetPhone.isNotEmpty) 'targetPhone': targetPhone,
      }),
    );
    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body);
      if (data['success'] == true && data['data']?['room'] is Map) {
        return Map<String, dynamic>.from(data['data']['room'] as Map);
      }
    }
    _throwIfFriendshipError(response);
    throw Exception('Failed to open direct room: ${response.body}');
  }

  Future<Map<String, dynamic>> getOrCreateFamilyRoom({String? token, String? userId}) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/chat/family-room');
    final response = await _client.post(
      uri,
      headers: _buildHeaders(token: token, userId: userId),
    );
    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body);
      if (data['success'] == true && data['data']?['room'] is Map) {
        return Map<String, dynamic>.from(data['data']['room'] as Map);
      }
    }
    throw Exception('Failed to open family room: ${response.body}');
  }

  Future<Map<String, dynamic>> getFamilyHub({String? token, String? userId}) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/chat/family-hub');
    final response = await _client.get(
      uri,
      headers: _buildHeaders(token: token, userId: userId),
    );
    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body);
      if (data['success'] == true && data['data'] is Map) {
        return Map<String, dynamic>.from(data['data'] as Map);
      }
    }
    throw Exception('Failed to load family hub: ${response.statusCode}');
  }

  Future<Map<String, dynamic>> respondToFamilyCard({
    required String messageId,
    required String action,
    String? label,
    String? note,
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/chat/family-card/$messageId/respond');
    final response = await _client.post(
      uri,
      headers: _buildHeaders(token: token, userId: userId),
      body: jsonEncode({
        'action': action,
        if (label != null && label.isNotEmpty) 'label': label,
        if (note != null && note.isNotEmpty) 'note': note,
      }),
    );
    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body);
      if (data['success'] == true && data['data'] is Map) {
        return Map<String, dynamic>.from(data['data'] as Map);
      }
    }
    _throwIfFriendshipError(response);
    throw Exception('Failed to respond to family card: ${response.body}');
  }

  Future<List<Map<String, dynamic>>> getMessages(
    String roomId,
    String? token, {
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/chat/$roomId/messages');
    final response = await _client.get(
      uri,
      headers: _buildHeaders(token: token, userId: userId),
    );

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body);
      if (data['success'] == true) {
        return List<Map<String, dynamic>>.from(
          (data['data']['messages'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)),
        );
      }
    }
    throw Exception('Failed to get messages: ${response.body}');
  }

  Future<Map<String, dynamic>> sendMessage({
    required String roomId,
    required String messageType,
    String content = '',
    Map<String, dynamic>? metadata,
    String? replyToMessageId,
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/chat/$roomId/messages');
    final response = await _client.post(
      uri,
      headers: _buildHeaders(token: token, userId: userId),
      body: jsonEncode({
        'messageType': messageType,
        'content': content,
        if (metadata != null) 'metadata': metadata,
        if (replyToMessageId != null && replyToMessageId.isNotEmpty)
          'replyToMessageId': replyToMessageId,
      }),
    );
    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body);
      if (data['success'] == true && data['data']?['message'] is Map) {
        return Map<String, dynamic>.from(data['data']['message'] as Map);
      }
    }
    _throwIfFriendshipError(response);
    throw Exception('Failed to send message: ${response.body}');
  }

  Future<Map<String, dynamic>> uploadImage({
    required String roomId,
    required String filePath,
    String? caption,
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/chat/$roomId/upload-image');
    final request = http.MultipartRequest('POST', uri)
      ..headers.addAll(_buildHeaders(token: token, userId: userId, jsonContent: false))
      ..files.add(await http.MultipartFile.fromPath('image', filePath));
    if (caption != null && caption.trim().isNotEmpty) {
      request.fields['caption'] = caption.trim();
    }
    final streamed = await request.send();
    final response = await http.Response.fromStream(streamed);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body);
      if (data['success'] == true && data['data']?['message'] is Map) {
        return Map<String, dynamic>.from(data['data']['message'] as Map);
      }
    }
    _throwIfFriendshipError(response);
    throw Exception('Failed to upload image: ${response.body}');
  }

  Future<Map<String, dynamic>> uploadVoice({
    required String roomId,
    required String filePath,
    int? durationSeconds,
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/chat/$roomId/upload-voice');
    final request = http.MultipartRequest('POST', uri)
      ..headers.addAll(_buildHeaders(token: token, userId: userId, jsonContent: false))
      ..files.add(await http.MultipartFile.fromPath('voice', filePath));
    if (durationSeconds != null) {
      request.fields['durationSeconds'] = '$durationSeconds';
    }
    final streamed = await request.send();
    final response = await http.Response.fromStream(streamed);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body);
      if (data['success'] == true && data['data']?['message'] is Map) {
        return Map<String, dynamic>.from(data['data']['message'] as Map);
      }
    }
    _throwIfFriendshipError(response);
    throw Exception('Failed to upload voice: ${response.body}');
  }

  // ==================== NHÓM 50: SAFEMESSENGER 3.0 NEXT-GEN ====================

  Future<Map<String, dynamic>> getMessagesPage({
    required String roomId,
    String? before,
    int limit = 50,
    String? aroundMessageId,
    String? token,
    String? userId,
  }) async {
    final query = <String, String>{
      'limit': '$limit',
      if (before != null && before.isNotEmpty) 'before': before,
      if (aroundMessageId != null && aroundMessageId.isNotEmpty)
        'aroundMessageId': aroundMessageId,
    };
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/chat/$roomId/messages')
        .replace(queryParameters: query);
    final response = await _client.get(uri, headers: _buildHeaders(token: token, userId: userId));
    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body);
      if (data['success'] == true && data['data'] is Map) {
        return Map<String, dynamic>.from(data['data'] as Map);
      }
    }
    _throwIfFriendshipError(response);
    throw Exception('Failed to load messages page: ${response.body}');
  }

  Future<Map<String, dynamic>> fetchLinkPreview({
    required String url,
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/chat/link-preview');
    final response = await _client.post(
      uri,
      headers: _buildHeaders(token: token, userId: userId),
      body: jsonEncode({'url': url}),
    );
    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body);
      if (data['success'] == true && data['data']?['preview'] is Map) {
        return Map<String, dynamic>.from(data['data']['preview'] as Map);
      }
    }
    throw Exception('Không thể xem trước liên kết');
  }

  Future<Map<String, dynamic>> uploadVideo({
    required String roomId,
    required String filePath,
    String? caption,
    int? durationSeconds,
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/chat/$roomId/upload-video');
    final request = http.MultipartRequest('POST', uri)
      ..headers.addAll(_buildHeaders(token: token, userId: userId, jsonContent: false))
      ..files.add(await http.MultipartFile.fromPath('video', filePath));
    if (caption != null && caption.trim().isNotEmpty) {
      request.fields['caption'] = caption.trim();
    }
    if (durationSeconds != null && durationSeconds > 0) {
      request.fields['durationSeconds'] = '$durationSeconds';
    }
    final streamed = await request.send();
    final response = await http.Response.fromStream(streamed);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body);
      if (data['success'] == true && data['data']?['message'] is Map) {
        return Map<String, dynamic>.from(data['data']['message'] as Map);
      }
    }
    _throwIfFriendshipError(response);
    throw Exception('Failed to upload video: ${response.body}');
  }

  Future<Map<String, dynamic>> getRoomStreak({
    required String roomId,
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/chat/$roomId/streak');
    final response = await _client.get(uri, headers: _buildHeaders(token: token, userId: userId));
    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body);
      if (data['success'] == true && data['data']?['streak'] is Map) {
        return Map<String, dynamic>.from(data['data']['streak'] as Map);
      }
    }
    throw Exception('Failed to load room streak');
  }

  Future<Map<String, dynamic>> restoreRoomStreak({
    required String roomId,
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/chat/$roomId/streak/restore');
    final response = await _client.post(uri, headers: _buildHeaders(token: token, userId: userId));
    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body);
      if (data['success'] == true && data['data'] is Map) {
        return Map<String, dynamic>.from(data['data'] as Map);
      }
    }
    try {
      final err = jsonDecode(response.body);
      throw Exception(err['message'] ?? err['error'] ?? 'Không thể khôi phục chuỗi');
    } catch (_) {
      throw Exception('Không thể khôi phục chuỗi');
    }
  }

  Future<Map<String, dynamic>> getRoomHistorySummary({
    required String roomId,
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/chat/$roomId/history-summary');
    final response = await _client.get(uri, headers: _buildHeaders(token: token, userId: userId));
    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body);
      if (data['success'] == true && data['data'] is Map) {
        return Map<String, dynamic>.from(data['data'] as Map);
      }
    }
    throw Exception('Failed to load history summary');
  }

  Future<List<Map<String, dynamic>>> getRoomMediaVault({
    required String roomId,
    String tab = 'MEDIA',
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/chat/$roomId/media-vault')
        .replace(queryParameters: {'tab': tab});
    final response = await _client.get(uri, headers: _buildHeaders(token: token, userId: userId));
    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body);
      if (data['success'] == true && data['data']?['items'] is List) {
        return (data['data']['items'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
    }
    return const [];
  }

  Future<List<Map<String, dynamic>>> searchRoomMessages({
    required String roomId,
    String query = '',
    String? date,
    String? token,
    String? userId,
  }) async {
    final params = <String, String>{
      if (query.trim().isNotEmpty) 'q': query.trim(),
      if (date != null && date.trim().isNotEmpty) 'date': date.trim(),
    };
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/chat/$roomId/search')
        .replace(queryParameters: params);
    final response = await _client.get(uri, headers: _buildHeaders(token: token, userId: userId));
    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body);
      if (data['success'] == true && data['data']?['results'] is List) {
        return (data['data']['results'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
    }
    return const [];
  }

  Future<Map<String, dynamic>> toggleReaction({
    required String roomId,
    required String messageId,
    required String emoji,
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/chat/$roomId/messages/$messageId/react');
    final response = await _client.post(
      uri,
      headers: _buildHeaders(token: token, userId: userId),
      body: jsonEncode({'emoji': emoji}),
    );
    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body);
      if (data['success'] == true && data['data']?['message'] is Map) {
        return Map<String, dynamic>.from(data['data']['message'] as Map);
      }
    }
    _throwIfFriendshipError(response);
    throw Exception('Failed to toggle reaction');
  }

  Future<Map<String, dynamic>> togglePinMessage({
    required String roomId,
    required String messageId,
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/chat/$roomId/messages/$messageId/pin');
    final response = await _client.post(uri, headers: _buildHeaders(token: token, userId: userId));
    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body);
      if (data['success'] == true && data['data'] is Map) {
        return Map<String, dynamic>.from(data['data'] as Map);
      }
    }
    _throwIfFriendshipError(response);
    throw Exception('Failed to pin message');
  }

  Future<Map<String, dynamic>> editMessage({
    required String roomId,
    required String messageId,
    required String content,
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/chat/$roomId/messages/$messageId');
    final response = await _client.patch(
      uri,
      headers: _buildHeaders(token: token, userId: userId),
      body: jsonEncode({'content': content}),
    );
    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body);
      if (data['success'] == true && data['data']?['message'] is Map) {
        return Map<String, dynamic>.from(data['data']['message'] as Map);
      }
    }
    throw Exception('Không thể chỉnh sửa tin nhắn');
  }

  Future<Map<String, dynamic>> deleteMessage({
    required String roomId,
    required String messageId,
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/chat/$roomId/messages/$messageId');
    final response = await _client.delete(uri, headers: _buildHeaders(token: token, userId: userId));
    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body);
      if (data['success'] == true && data['data']?['message'] is Map) {
        return Map<String, dynamic>.from(data['data']['message'] as Map);
      }
    }
    throw Exception('Không thể thu hồi tin nhắn');
  }

  Future<String> updateRoomTheme({
    required String roomId,
    required String themeId,
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/chat/$roomId/theme');
    final response = await _client.patch(
      uri,
      headers: _buildHeaders(token: token, userId: userId),
      body: jsonEncode({'themeId': themeId}),
    );
    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body);
      return (data['data']?['themeId'] ?? themeId).toString();
    }
    throw Exception('Không thể đổi chủ đề phòng chat');
  }

  Future<List<Map<String, dynamic>>> getActiveNotes({
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/chat/notes');
    final response = await _client.get(uri, headers: _buildHeaders(token: token, userId: userId));
    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body);
      if (data['success'] == true && data['data']?['notes'] is List) {
        return (data['data']['notes'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
    }
    return const [];
  }

  Future<void> upsertActiveNote({
    required String text,
    String emoji = '✨',
    String musicTitle = '',
    String moodColor = 'emerald',
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/chat/notes');
    final response = await _client.post(
      uri,
      headers: _buildHeaders(token: token, userId: userId),
      body: jsonEncode({
        'text': text,
        'emoji': emoji,
        'musicTitle': musicTitle,
        'moodColor': moodColor,
      }),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Không thể đăng ghi chú 24h');
    }
  }

  Future<void> deleteActiveNote({String? token, String? userId}) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/chat/notes');
    await _client.delete(uri, headers: _buildHeaders(token: token, userId: userId));
  }
}
