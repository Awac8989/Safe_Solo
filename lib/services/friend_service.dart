import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../core/constants.dart';
import '../core/widgets/top_toast.dart';
import '../views/friends/safety_ping_dialog.dart';
import 'chat_service.dart';
import 'watch_sync_manager.dart';

/// Nhóm 19 — Real Friend Graph (QR / SafeID / Phone), Speed Dial & 1-Tap Safety Ping Service.
class FriendService extends ChangeNotifier {
  FriendService._internal();
  static final FriendService instance = FriendService._internal();

  final http.Client _client = http.Client();
  bool _bound = false;
  bool _pingDialogOpen = false;
  String? _userId;
  String? _token;

  Map<String, dynamic>? _myCard;
  List<Map<String, dynamic>> _friends = [];
  List<Map<String, dynamic>> _incomingRequests = [];
  List<Map<String, dynamic>> _outgoingRequests = [];
  List<Map<String, dynamic>> _speedDial = [];
  bool _isLoading = false;
  bool _hasLoadedFriends = false;
  String? _lastError;

  Map<String, dynamic>? get myCard => _myCard;
  String get mySafeId => (_myCard?['safeId'] ?? '').toString();
  String get myQrPayload => (_myCard?['qrPayload'] ?? '').toString();
  List<Map<String, dynamic>> get friends => List.unmodifiable(_friends);
  List<Map<String, dynamic>> get incomingRequests => List.unmodifiable(_incomingRequests);
  List<Map<String, dynamic>> get outgoingRequests => List.unmodifiable(_outgoingRequests);
  List<Map<String, dynamic>> get speedDial => List.unmodifiable(_speedDial);
  int get pendingRequestCount => _incomingRequests.length;
  bool get isLoading => _isLoading;
  bool get hasLoadedFriends => _hasLoadedFriends;
  String? get lastError => _lastError;

  bool isAcceptedFriend(String userId) {
    final clean = userId.trim();
    if (clean.isEmpty) return false;
    return _friends.any((f) => (f['id'] ?? '').toString() == clean);
  }

  String relationStatusFor(String userId) {
    final clean = userId.trim();
    if (clean.isEmpty) return 'NONE';
    if (_userId != null && _userId == clean) return 'SELF';
    if (_friends.any((f) => (f['id'] ?? '').toString() == clean)) return 'ACCEPTED';
    if (_incomingRequests.any((r) => (r['id'] ?? '').toString() == clean)) return 'PENDING_INCOMING';
    if (_outgoingRequests.any((r) => (r['id'] ?? '').toString() == clean)) return 'PENDING_OUTGOING';
    return 'NONE';
  }

  String? incomingConnectionIdFor(String userId) {
    final clean = userId.trim();
    for (final req in _incomingRequests) {
      if ((req['id'] ?? '').toString() == clean) {
        final cid = (req['connectionId'] ?? '').toString();
        return cid.isNotEmpty ? cid : null;
      }
    }
    return null;
  }

  @visibleForTesting
  void seedFriendsForTest({
    List<Map<String, dynamic>> friends = const [],
    List<Map<String, dynamic>> incomingRequests = const [],
    List<Map<String, dynamic>> outgoingRequests = const [],
    bool loaded = true,
  }) {
    _friends = List<Map<String, dynamic>>.from(friends);
    _incomingRequests = List<Map<String, dynamic>>.from(incomingRequests);
    _outgoingRequests = List<Map<String, dynamic>>.from(outgoingRequests);
    _hasLoadedFriends = loaded;
    notifyListeners();
  }

  void bindSession({String? token, required String userId}) {
    _token = token;
    _userId = userId;
    if (!_bound) {
      _bound = true;
      ChatService.instance.addSocialListener(_onSocialEvent);
    }
    if (!WatchSyncManager.kIsTesting && userId.isNotEmpty) {
      unawaited(refreshAll());
    }
  }

  void unbindSession() {
    if (_bound) {
      _bound = false;
      ChatService.instance.removeSocialListener(_onSocialEvent);
    }
    _token = null;
    _userId = null;
    _myCard = null;
    _friends = [];
    _incomingRequests = [];
    _outgoingRequests = [];
    _speedDial = [];
    _hasLoadedFriends = false;
    notifyListeners();
  }

  Map<String, String> _headers({String? token, String? userId}) {
    final effToken = (token != null && token.isNotEmpty)
        ? token
        : (_token ?? ChatService.instance.token);
    final effUserId = (userId != null && userId.isNotEmpty)
        ? userId
        : (_userId ?? ChatService.instance.userId);
    return {
      'Content-Type': 'application/json',
      'x-api-key': 'android-app-key-abc',
      if (effToken != null && effToken.isNotEmpty) 'Authorization': 'Bearer $effToken',
      if (effUserId != null && effUserId.isNotEmpty) 'x-user-id': effUserId,
    };
  }

  void _onSocialEvent(String eventName, Map<String, dynamic> payload) {
    final ctx = AppConstants.navigatorKey.currentContext;
    switch (eventName) {
      case 'friend:request_received':
        final name = (payload['requesterName'] ?? 'Ai đó').toString();
        HapticFeedback.mediumImpact();
        unawaited(refreshFriends());
        if (ctx != null && ctx.mounted) {
          TopToast.show(
            ctx,
            message: '🤝 $name vừa gửi lời mời kết bạn trên SafeSolo!',
            icon: Icons.person_add_alt_1_rounded,
          );
        }
        break;

      case 'friend:request_accepted':
        final reqName = (payload['requester']?['fullName'] ?? '').toString();
        final recName = (payload['recipient']?['fullName'] ?? '').toString();
        final myId = _userId ?? ChatService.instance.userId ?? '';
        final peerName = (payload['requester']?['id']?.toString() == myId) ? recName : reqName;
        HapticFeedback.lightImpact();
        unawaited(refreshFriends());
        if (ctx != null && ctx.mounted && peerName.isNotEmpty) {
          TopToast.show(
            ctx,
            message: '✅ Đã kết nối bạn bè an toàn với $peerName!',
            icon: Icons.verified_user_rounded,
          );
        }
        break;

      case 'friend:removed':
        unawaited(refreshFriends());
        break;

      case 'family:ping_received':
        HapticFeedback.heavyImpact();
        _presentSafetyPingDialog(payload);
        break;

      case 'family:ping_responded':
        final responder = (payload['responderName'] ?? 'Người thân').toString();
        final reply = (payload['responseMessage'] ?? 'Mình ổn!').toString();
        HapticFeedback.lightImpact();
        if (ctx != null && ctx.mounted) {
          TopToast.show(
            ctx,
            message: '✅ $responder vừa báo an toàn: "$reply"',
            icon: Icons.check_circle_rounded,
            duration: const Duration(seconds: 4),
          );
        }
        break;
    }
  }

  void _presentSafetyPingDialog(Map<String, dynamic> payload) {
    if (_pingDialogOpen) return;
    final ctx = AppConstants.navigatorKey.currentContext;
    if (ctx == null || !ctx.mounted) return;
    _pingDialogOpen = true;
    showDialog<void>(
      context: ctx,
      barrierDismissible: true,
      builder: (_) => SafetyPingDialog(
        pingId: (payload['pingId'] ?? payload['ping']?['id'] ?? '').toString(),
        fromUserId: (payload['fromUserId'] ?? payload['ping']?['fromUserId'] ?? '').toString(),
        fromUserName: (payload['fromUserName'] ?? payload['ping']?['fromUserName'] ?? 'Người thân').toString(),
        fromPhone: (payload['fromPhone'] ?? payload['ping']?['fromPhone'] ?? '').toString(),
        message: (payload['message'] ?? payload['ping']?['message'] ?? 'Bạn đang ổn chứ?').toString(),
      ),
    ).whenComplete(() {
      _pingDialogOpen = false;
    });
  }

  Future<void> refreshAll({String? token, String? userId}) async {
    if (WatchSyncManager.kIsTesting) return;
    if (token != null && token.isNotEmpty) _token = token;
    if (userId != null && userId.isNotEmpty) _userId = userId;
    await Future.wait([
      fetchMyCard(token: token, userId: userId).catchError((_) => null),
      refreshFriends(token: token, userId: userId).catchError((_) {}),
    ]);
  }

  Future<Map<String, dynamic>?> fetchMyCard({String? token, String? userId}) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/friends/me-card');
    try {
      final res = await _client
          .get(uri, headers: _headers(token: token, userId: userId))
          .timeout(const Duration(seconds: 8));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        if (decoded['success'] == true && decoded['data'] is Map) {
          _myCard = Map<String, dynamic>.from(decoded['data'] as Map);
          _lastError = null;
          notifyListeners();
          return _myCard;
        }
      } else if (res.statusCode == 401) {
        _lastError = 'Phiên đăng nhập không hợp lệ (401). Hãy đăng xuất và đăng nhập lại bằng SĐT!';
        notifyListeners();
      } else {
        _lastError = 'Không thể tải thẻ SafeID (HTTP ${res.statusCode}).';
        notifyListeners();
      }
    } catch (e) {
      _lastError = 'Không kết nối được máy chủ (${AppConstants.backendBaseUrl}): $e';
      notifyListeners();
    }
    return _myCard;
  }

  Future<void> refreshFriends({String? token, String? userId}) async {
    _isLoading = true;
    // Defer loading notification to microtask so calling from initState/build never throws!
    Future.microtask(notifyListeners);
    try {
      final uri = Uri.parse('${AppConstants.backendBaseUrl}/friends');
      final res = await _client
          .get(uri, headers: _headers(token: token, userId: userId))
          .timeout(const Duration(seconds: 8));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        if (decoded['success'] == true && decoded['data'] is Map) {
          final data = decoded['data'] as Map;
          _friends = (data['friends'] as List? ?? [])
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
          _incomingRequests = (data['incomingRequests'] as List? ?? [])
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
          _outgoingRequests = (data['outgoingRequests'] as List? ?? [])
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
          _speedDial = (data['speedDial'] as List? ?? [])
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
          _hasLoadedFriends = true;
          _lastError = null;
        }
      } else if (res.statusCode == 401) {
        _lastError = 'Phiên đăng nhập đã cũ (401). Hãy đăng nhập lại bằng SĐT để đồng bộ kết bạn!';
      }
    } catch (e) {
      _lastError = 'Lỗi kết nối máy chủ: $e';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<Map<String, dynamic>> lookupUser(String query, {String? token, String? userId}) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/friends/lookup')
        .replace(queryParameters: {'q': query.trim()});
    final res = await _client
        .get(uri, headers: _headers(token: token, userId: userId))
        .timeout(const Duration(seconds: 8));
    Map<String, dynamic> decoded = {};
    try {
      decoded = Map<String, dynamic>.from(jsonDecode(res.body) as Map);
    } catch (_) {}
    if (res.statusCode == 401) {
      throw Exception('Phiên đăng nhập đã hết hạn (401) — Vui lòng đăng xuất và đăng nhập lại bằng SĐT!');
    }
    if (res.statusCode >= 200 && res.statusCode < 300 && decoded['success'] == true) {
      return Map<String, dynamic>.from(decoded['data'] as Map);
    }
    throw Exception(decoded['error'] ?? decoded['message'] ?? 'Không tìm thấy tài khoản SafeSolo');
  }

  Future<Map<String, dynamic>> sendFriendRequest({
    String? targetUserId,
    String? query,
    String relationshipType = 'CLOSE_FRIEND',
    String connectedVia = 'SAFE_ID',
    String? qrToken,
    String? note,
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/friends/request');
    final res = await _client.post(
      uri,
      headers: _headers(token: token, userId: userId),
      body: jsonEncode({
        if (targetUserId != null && targetUserId.isNotEmpty) 'targetUserId': targetUserId,
        if (query != null && query.isNotEmpty) 'query': query,
        'relationshipType': relationshipType,
        'connectedVia': connectedVia,
        if (qrToken != null && qrToken.isNotEmpty) 'qrToken': qrToken,
        if (note != null && note.isNotEmpty) 'note': note,
      }),
    );
    final decoded = jsonDecode(res.body);
    if (res.statusCode >= 200 && res.statusCode < 300 && decoded['success'] == true) {
      unawaited(refreshFriends(token: token, userId: userId));
      return Map<String, dynamic>.from(decoded['data'] as Map);
    }
    throw Exception(decoded['error'] ?? decoded['message'] ?? 'Không thể gửi lời mời kết bạn');
  }

  Future<Map<String, dynamic>> respondToRequest({
    required String connectionId,
    required String action, // 'ACCEPT' | 'REJECT'
    String? relationshipType,
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/friends/respond');
    final res = await _client.post(
      uri,
      headers: _headers(token: token, userId: userId),
      body: jsonEncode({
        'connectionId': connectionId,
        'action': action,
        if (relationshipType != null) 'relationshipType': relationshipType,
      }),
    );
    final decoded = jsonDecode(res.body);
    if (res.statusCode >= 200 && res.statusCode < 300 && decoded['success'] == true) {
      await refreshFriends(token: token, userId: userId);
      return Map<String, dynamic>.from(decoded['data'] as Map);
    }
    throw Exception(decoded['error'] ?? decoded['message'] ?? 'Không thể xử lý lời mời');
  }

  Future<void> updateConnection({
    required String connectionId,
    String? relationshipType,
    bool? isFavorite,
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/friends/$connectionId');
    final res = await _client.patch(
      uri,
      headers: _headers(token: token, userId: userId),
      body: jsonEncode({
        if (relationshipType != null) 'relationshipType': relationshipType,
        if (isFavorite != null) 'isFavorite': isFavorite,
      }),
    );
    if (res.statusCode >= 200 && res.statusCode < 300) {
      await refreshFriends(token: token, userId: userId);
      return;
    }
    throw Exception('Cập nhật quan hệ thất bại: ${res.statusCode}');
  }

  Future<void> removeConnection(String connectionId, {String? token, String? userId}) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/friends/$connectionId');
    final res = await _client.delete(uri, headers: _headers(token: token, userId: userId));
    if (res.statusCode >= 200 && res.statusCode < 300) {
      await refreshFriends(token: token, userId: userId);
      return;
    }
    throw Exception('Xóa kết bạn thất bại: ${res.statusCode}');
  }

  Future<Map<String, dynamic>> sendSafetyPing({
    required String targetUserId,
    required String fromUserId,
    required String fromName,
    String fromPhone = '',
    required String message,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$targetUserId/family-ping');
    final res = await _client.post(
      uri,
      headers: _headers(userId: fromUserId),
      body: jsonEncode({
        'fromUserId': fromUserId,
        'fromName': fromName,
        'fromPhone': fromPhone,
        'message': message,
      }),
    );
    final decoded = jsonDecode(res.body);
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return Map<String, dynamic>.from(decoded as Map);
    }
    throw Exception(decoded['message'] ?? 'Không thể gửi lời hỏi thăm');
  }

  Future<Map<String, dynamic>> respondSafetyPing({
    required String myUserId,
    required String pingId,
    required String responseMessage,
    String? fromUserId,
    double? lat,
    double? lng,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$myUserId/family-ping/respond');
    final res = await _client.post(
      uri,
      headers: _headers(userId: myUserId),
      body: jsonEncode({
        'pingId': pingId,
        'responseMessage': responseMessage,
        if (fromUserId != null && fromUserId.isNotEmpty) 'fromUserId': fromUserId,
        if (lat != null && lng != null) 'location': {'lat': lat, 'lng': lng},
      }),
    );
    final decoded = jsonDecode(res.body);
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return Map<String, dynamic>.from(decoded as Map);
    }
    throw Exception(decoded['message'] ?? 'Không thể phản hồi lời hỏi thăm');
  }

  Future<void> setSleepMode({
    required String myUserId,
    required int minutes,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/users/$myUserId/sleep-mode');
    final res = await _client.patch(
      uri,
      headers: _headers(userId: myUserId),
      body: jsonEncode({'minutes': minutes}),
    );
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Cập nhật chế độ ngủ thất bại: ${res.statusCode}');
    }
  }

  @visibleForTesting
  void setTestState({
    Map<String, dynamic>? myCard,
    List<Map<String, dynamic>>? friends,
    List<Map<String, dynamic>>? incomingRequests,
    List<Map<String, dynamic>>? speedDial,
  }) {
    if (myCard != null) _myCard = myCard;
    if (friends != null) _friends = friends;
    if (incomingRequests != null) _incomingRequests = incomingRequests;
    if (speedDial != null) _speedDial = speedDial;
    notifyListeners();
  }
}
