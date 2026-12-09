import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../../core/constants.dart';
import '../../core/providers/app_provider.dart';
import '../../core/widgets/app_shell.dart';
import '../../core/widgets/top_toast.dart';
import '../../core/widgets/voice_waveform.dart';
import '../../services/audio_note_service.dart';
import '../../services/chat_service.dart';
import '../../services/friend_service.dart';
import '../../services/safe_call_service.dart';
import '../../services/watch_sync_manager.dart';
import '../audio/fake_call_setup_sheet.dart';
import '../audio/walkie_talkie_dialog.dart';
import '../friends/friends_hub_page.dart';
import '../friends/universal_qr_scanner_screen.dart';
import 'widgets/chat_history_vault_sheet.dart';
import 'widgets/chat_message_enhancements.dart';
import 'widgets/chat_streak_widgets.dart';
import 'widgets/chat_video_widgets.dart';
import 'widgets/family_messenger_widgets.dart';
import 'widgets/messenger_active_notes_bar.dart';

class MessengerPage extends StatefulWidget {
  const MessengerPage({
    super.key,
    this.initialRooms,
    this.initialContacts,
    this.initialFamilyHub,
    this.initialNotes,
  });

  final List<Map<String, dynamic>>? initialRooms;
  final List<Map<String, dynamic>>? initialContacts;
  final Map<String, dynamic>? initialFamilyHub;
  final List<Map<String, dynamic>>? initialNotes;

  /// Nhóm 52: Lọc triệt để danh bạ kết nối, loại bỏ người chưa kết bạn 2 chiều
  /// (kể cả khi server chạy bản cũ chưa gắn cờ `isFriend: true`), đồng thời bổ sung
  /// các bạn bè `ACCEPTED` đã đồng bộ từ `FriendService` nếu bị thiếu.
  @visibleForTesting
  static List<Map<String, dynamic>> filterAcceptedContacts(
    List<Map<String, dynamic>> rawContacts, {
    required bool hasLoadedFriends,
    required bool Function(String userId) isAcceptedFriend,
    List<Map<String, dynamic>> acceptedFriendsFallback = const [],
    bool includeAdminDirect = false,
  }) {
    final result = <Map<String, dynamic>>[];
    final seenIds = <String>{};

    for (final raw in rawContacts) {
      final id = (raw['id'] ?? raw['_id'] ?? '').toString().trim();
      if (id.isEmpty || seenIds.contains(id)) continue;

      final relStatus = (raw['relationStatus'] ?? '').toString().trim().toUpperCase();
      if (relStatus == 'BLOCKED') continue;

      final isAdminDirect = raw['isAdminDirect'] == true || relStatus == 'ADMIN_DIRECT';
      if (includeAdminDirect && isAdminDirect) {
        seenIds.add(id);
        result.add(Map<String, dynamic>.from(raw));
        continue;
      }

      if (raw['isFriend'] == false) continue;
      if (relStatus.isNotEmpty && relStatus != 'ACCEPTED') continue;

      final flaggedFriend = raw['isFriend'] == true;
      final confirmedAccepted = hasLoadedFriends
          ? isAcceptedFriend(id)
          : flaggedFriend;
      if (!confirmedAccepted) continue;

      seenIds.add(id);
      result.add(Map<String, dynamic>.from(raw));
    }

    if (hasLoadedFriends) {
      for (final f in acceptedFriendsFallback) {
        final id = (f['id'] ?? f['_id'] ?? '').toString().trim();
        if (id.isEmpty || seenIds.contains(id)) continue;
        seenIds.add(id);
        final relType = (f['relationshipType'] ?? 'CLOSE_FRIEND').toString();
        result.add({
          'id': id,
          'fullName': (f['fullName'] ?? f['phoneNumber'] ?? 'Bạn bè').toString(),
          'phoneNumber': (f['phoneNumber'] ?? '').toString(),
          'avatar': f['avatar'],
          'isOnline': f['isOnline'] == true,
          'isSleeping': f['isSleeping'] == true,
          'relationshipType': relType,
          'roleLabel': f['roleLabel'],
          'isFriend': true,
          'relationStatus': 'ACCEPTED',
        });
      }
    }

    return result;
  }

  /// Nhóm 52: Xác định phòng DIRECT đã là bạn bè 2 chiều chưa.
  /// Khi server cũ không trả `isFriend` (`null`), đối chiếu `FriendService` nếu đã tải.
  @visibleForTesting
  static bool resolveDirectRoomIsFriend(
    Map<String, dynamic> room, {
    required String peerId,
    required bool hasLoadedFriends,
    required bool Function(String userId) isAcceptedFriend,
  }) {
    final roomType = (room['roomType'] ?? 'DIRECT').toString().toUpperCase();
    if (roomType != 'DIRECT') return true;
    final relStatus = (room['relationStatus'] ?? '').toString().trim().toUpperCase();
    if (relStatus != 'BLOCKED' &&
        (room['isAdminDirect'] == true ||
            room['canDirectCommunicate'] == true ||
            relStatus == 'ADMIN_DIRECT')) {
      return true;
    }
    if (room['isFriend'] is bool) return room['isFriend'] as bool;
    if (relStatus.isNotEmpty) return relStatus == 'ACCEPTED';
    final cleanPeerId = peerId.trim();
    if (hasLoadedFriends && cleanPeerId.isNotEmpty) {
      return isAcceptedFriend(cleanPeerId);
    }
    return true;
  }

  /// Nhóm 73: Xác định phòng DIRECT có thực sự là bạn bè đã kết bạn 2 chiều (`ACCEPTED`) không.
  /// Không bị ghi đè bởi `isAdminDirect`, nên phòng Admin chưa kết bạn vẫn bị tách khỏi mục Bạn bè.
  @visibleForTesting
  static bool resolveDirectRoomIsMutualFriend(
    Map<String, dynamic> room, {
    required String peerId,
    required bool hasLoadedFriends,
    required bool Function(String userId) isAcceptedFriend,
  }) {
    final roomType = (room['roomType'] ?? 'DIRECT').toString().toUpperCase();
    if (roomType != 'DIRECT') return false;
    final relStatus = (room['relationStatus'] ?? '').toString().trim().toUpperCase();
    if (relStatus == 'BLOCKED' || room['isBlocked'] == true) return false;
    if (room['isMutualFriend'] is bool) return room['isMutualFriend'] as bool;
    if (room['isFriend'] is bool) return room['isFriend'] as bool;
    if (relStatus.isNotEmpty) return relStatus == 'ACCEPTED';
    final cleanPeerId = peerId.trim();
    if (hasLoadedFriends && cleanPeerId.isNotEmpty) {
      return isAcceptedFriend(cleanPeerId);
    }
    // Legacy fallback cho payload widget test tối giản không có isFriend/relationStatus & chưa load FriendService
    return true;
  }

  /// Nhóm 73: Phân loại phòng chat vào 1 trong 5 nhóm chuẩn:
  /// `FRIENDS` | `FAMILY` | `SOS` | `UNFRIENDED` | `BLOCKED`.
  @visibleForTesting
  static String classifyInboxRoom(
    Map<String, dynamic> room, {
    required bool hasLoadedFriends,
    required bool Function(String userId) isAcceptedFriend,
  }) {
    final type = (room['roomType'] ?? 'DIRECT').toString().toUpperCase();
    if (type == 'INCIDENT' || room['isIncidentChannel'] == true) {
      return 'SOS';
    }
    if (room['isFamilyRoom'] == true || type == 'GROUP') {
      return 'FAMILY';
    }
    final relStatus = (room['relationStatus'] ?? '').toString().trim().toUpperCase();
    final serverCategory = (room['chatCategory'] ?? '').toString().trim().toUpperCase();
    if (relStatus == 'BLOCKED' || room['isBlocked'] == true || serverCategory == 'BLOCKED') {
      return 'BLOCKED';
    }
    final peer = room['peer'] is Map ? room['peer'] as Map : null;
    final peerId = (peer?['id'] ?? '').toString();
    final isMutual = resolveDirectRoomIsMutualFriend(
      room,
      peerId: peerId,
      hasLoadedFriends: hasLoadedFriends,
      isAcceptedFriend: isAcceptedFriend,
    );
    return isMutual ? 'FRIENDS' : 'UNFRIENDED';
  }

  /// Nhóm 52: Nhãn vai trò gọn dưới avatar chip, không cắt giữa từ ('Hiệp sĩ' -> 'Hiệp').
  @visibleForTesting
  static String formatContactRoleSubtitle(Map<String, dynamic> contact) {
    final relType = (contact['relationshipType'] ?? '').toString().trim().toUpperCase();
    switch (relType) {
      case 'ADMIN_SUPPORT':
        return 'Quản trị viên';
      case 'HERO_OPS':
        return 'Hiệp sĩ';
      case 'ADMIN_DIRECT':
        return 'Người dùng';
      case 'GUARDIAN_SOS':
        return 'Gia đình';
      case 'NEIGHBOR':
        return 'Hàng xóm';
      case 'CLOSE_FRIEND':
        return 'Bạn bè';
    }
    final rawLabel = (contact['roleLabel'] ?? '').toString().trim();
    if (rawLabel.isEmpty) return 'Bạn bè';
    final lower = rawLabel.toLowerCase();
    if (lower.contains('quản trị')) return 'Quản trị viên';
    if (lower.contains('bảo hộ') || lower.contains('gia đình')) return 'Gia đình';
    if (lower.contains('hàng xóm')) return 'Hàng xóm';
    if (lower.contains('bạn')) return 'Bạn bè';
    return rawLabel;
  }

  @override
  State<MessengerPage> createState() => _MessengerPageState();
}

class _MessengerPageState extends State<MessengerPage> {
  List<Map<String, dynamic>> _rooms = [];
  List<Map<String, dynamic>> _contacts = [];
  List<Map<String, dynamic>> _activeNotes = [];
  Map<String, dynamic>? _familyHub;
  String _inboxFilter = 'FRIENDS';
  bool _isLoading = false;
  bool _familyActionBusy = false;
  bool _handledPendingNav = false;
  Timer? _refreshDebounceTimer;

  @override
  void initState() {
    super.initState();
    if (widget.initialFamilyHub != null) {
      _familyHub = Map<String, dynamic>.from(widget.initialFamilyHub!);
    }
    if (widget.initialNotes != null) {
      _activeNotes = List<Map<String, dynamic>>.from(widget.initialNotes!);
    }
    if (widget.initialRooms != null || widget.initialContacts != null) {
      _rooms = List<Map<String, dynamic>>.from(widget.initialRooms ?? const []);
      _contacts = List<Map<String, dynamic>>.from(widget.initialContacts ?? const []);
    } else if (!WatchSyncManager.kIsTesting) {
      _refreshAll();
      ChatService.instance.addMessageListener(_onRealtimeMessage);
      ChatService.instance.addInboxListener(_onInboxEvent);
      ChatService.instance.addChatEventListener(_onChatEvent);
    }
  }

  @override
  void dispose() {
    _refreshDebounceTimer?.cancel();
    _refreshDebounceTimer = null;
    if (!WatchSyncManager.kIsTesting && widget.initialRooms == null) {
      ChatService.instance.removeMessageListener(_onRealtimeMessage);
      ChatService.instance.removeInboxListener(_onInboxEvent);
      ChatService.instance.removeChatEventListener(_onChatEvent);
    }
    super.dispose();
  }

  void _scheduleSilentRefresh() {
    if (!mounted || WatchSyncManager.kIsTesting) return;
    _refreshDebounceTimer?.cancel();
    _refreshDebounceTimer = Timer(const Duration(milliseconds: 350), () {
      if (!mounted || WatchSyncManager.kIsTesting) return;
      _refreshAll(silent: true);
    });
  }

  void _onRealtimeMessage(Map<String, dynamic> _) {
    _scheduleSilentRefresh();
  }

  void _onInboxEvent(String _, Map<String, dynamic> __) {
    _scheduleSilentRefresh();
  }

  void _onChatEvent(String eventName, Map<String, dynamic> _) {
    if (eventName == 'chat:pinned_updated' || eventName == 'chat:note_updated') {
      _scheduleSilentRefresh();
    }
  }

  Future<void> _refreshAll({bool silent = false}) async {
    final appProvider = context.read<AppProvider>();
    final token = appProvider.authToken;
    final userId = appProvider.user?.id;
    if ((token == null || token.isEmpty) && (userId == null || userId.isEmpty)) {
      return;
    }

    if (!silent && mounted) setState(() => _isLoading = true);
    try {
      ChatService.instance.connectSession(token: token, userId: userId);
      SafeCallService.instance.bindSocket();
      final results = await Future.wait([
        ChatService.instance.getInbox(token: token, userId: userId).catchError((_) => <Map<String, dynamic>>[]),
        ChatService.instance.getContacts(token: token, userId: userId).catchError((_) => <Map<String, dynamic>>[]),
        ChatService.instance.getFamilyHub(token: token, userId: userId).catchError((_) => <String, dynamic>{}),
        ChatService.instance.getActiveNotes(token: token, userId: userId).catchError((_) => <Map<String, dynamic>>[]),
        FriendService.instance.refreshAll(token: token, userId: userId).catchError((_) {}),
      ]);
      if (!mounted) return;
      final rooms = results[0] as List<Map<String, dynamic>>;
      final rawContacts = results[1] as List<Map<String, dynamic>>;
      final contacts = MessengerPage.filterAcceptedContacts(
        rawContacts,
        hasLoadedFriends: FriendService.instance.hasLoadedFriends,
        isAcceptedFriend: FriendService.instance.isAcceptedFriend,
        acceptedFriendsFallback: FriendService.instance.friends,
      );
      final hub = results[2] as Map<String, dynamic>;
      final notes = results[3] as List<Map<String, dynamic>>;
      appProvider.syncUnreadFromInbox(rooms);
      setState(() {
        _rooms = rooms;
        _contacts = contacts;
        _activeNotes = notes;
        if (hub.isNotEmpty) _familyHub = hub;
        _isLoading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _openDirectRoomWith({
    required String targetUserId,
    required String targetName,
    String targetPhone = '',
  }) async {
    final appProvider = context.read<AppProvider>();
    final token = appProvider.authToken;
    final userId = appProvider.user?.id;
    try {
      final room = await ChatService.instance.getOrCreateDirectRoom(
        token: token,
        userId: userId,
        targetUserId: targetUserId,
      );
      if (!mounted) return;
      await _openRoomScreen(
        room,
        fallbackTitle: targetName,
        fallbackPeerId: targetUserId,
        fallbackPeerPhone: targetPhone,
      );
      unawaited(_refreshAll(silent: true));
    } on FriendshipRequiredException catch (e) {
      if (mounted) {
        await _showFriendshipRequiredDialog(
          targetUserId: e.targetUserId ?? targetUserId,
          targetName: targetName,
          relationStatus: e.relationStatus,
          connectionId: e.connectionId,
          message: e.message,
        );
      }
    } catch (e) {
      if (mounted) {
        TopToast.show(context, message: 'Không thể mở cuộc trò chuyện: $e', icon: Icons.error_outline_rounded);
      }
    }
  }

  Future<void> _showFriendshipRequiredDialog({
    required String targetUserId,
    required String targetName,
    String relationStatus = 'NONE',
    String? connectionId,
    String? message,
  }) async {
    final isIncoming = relationStatus == 'PENDING_INCOMING' && connectionId != null && connectionId.isNotEmpty;
    final isOutgoing = relationStatus == 'PENDING_OUTGOING';
    final isBlocked = relationStatus == 'BLOCKED';

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(
              isBlocked ? Icons.block_rounded : Icons.person_add_alt_1_rounded,
              color: isBlocked ? AppColors.destructive : AppColors.primary,
            ),
            const SizedBox(width: 8),
            const Expanded(
              child: Text('Cần kết bạn trước', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            ),
          ],
        ),
        content: Text(
          message ??
              'Bạn cần kết bạn 2 chiều với $targetName trước khi nhắn tin hoặc nghe gọi trên SafeSolo.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Đóng'),
          ),
          if (!isBlocked && !isOutgoing && targetUserId.isNotEmpty)
            ElevatedButton.icon(
              onPressed: () async {
                Navigator.pop(ctx);
                try {
                  if (isIncoming) {
                    await FriendService.instance.respondToRequest(
                      connectionId: connectionId,
                      action: 'ACCEPT',
                    );
                    if (mounted) {
                      TopToast.show(context, message: '✅ Đã kết bạn với $targetName! Bạn có thể nhắn tin & gọi ngay.');
                      unawaited(_refreshAll(silent: true));
                    }
                  } else {
                    await FriendService.instance.sendFriendRequest(targetUserId: targetUserId);
                    if (mounted) {
                      TopToast.show(context, message: '🤝 Đã gửi lời mời kết bạn tới $targetName!');
                    }
                  }
                } catch (err) {
                  if (mounted) {
                    TopToast.show(context, message: 'Không thể gửi yêu cầu: $err', icon: Icons.error_outline_rounded);
                  }
                }
              },
              icon: Icon(isIncoming ? Icons.check_rounded : Icons.person_add_rounded, size: 18),
              label: Text(isIncoming ? 'Chấp nhận kết bạn' : 'Gửi lời mời kết bạn'),
            ),
        ],
      ),
    );
  }

  Future<void> _openRoomScreen(
    Map<String, dynamic> room, {
    String? fallbackTitle,
    String? fallbackPeerId,
    String? fallbackPeerPhone,
  }) async {
    final roomId = (room['id'] ?? room['_id'] ?? '').toString();
    if (roomId.isEmpty) return;
    final peer = room['peer'] is Map ? Map<String, dynamic>.from(room['peer'] as Map) : null;
    final title = (room['displayTitle'] ?? peer?['fullName'] ?? room['title'] ?? fallbackTitle ?? 'Cuộc trò chuyện')
        .toString();
    final peerId = (peer?['id'] ?? fallbackPeerId ?? '').toString();
    final peerPhone = (peer?['phoneNumber'] ?? fallbackPeerPhone ?? '').toString();
    final peerOnline = peer?['isOnline'] == true;
    final roomType = (room['roomType'] ?? 'DIRECT').toString();
    final isDirect = roomType.toUpperCase() == 'DIRECT';
    final isMutualFriend = MessengerPage.resolveDirectRoomIsMutualFriend(
      room,
      peerId: peerId,
      hasLoadedFriends: FriendService.instance.hasLoadedFriends,
      isAcceptedFriend: FriendService.instance.isAcceptedFriend,
    );
    final isFriend = isDirect ? isMutualFriend : true;
    final relationStatus = (room['relationStatus'] ?? (isMutualFriend ? 'ACCEPTED' : 'NONE')).toString();
    final isAdminDirect = room['isAdminDirect'] == true ||
        relationStatus.trim().toUpperCase() == 'ADMIN_DIRECT';
    final isReadOnly = (room['status'] ?? 'ACTIVE').toString() == 'READ_ONLY' || room['canMessage'] == false;
    final friendConnId = room['friendConnectionId']?.toString();
    final isFamilyRoom = room['isFamilyRoom'] == true ||
        (roomType == 'GROUP' && (title.contains('Gia đình') || room['metadata']?['isFamilyCircle'] == true));
    final isFamilyContact = isMutualFriend &&
        (room['isFamilyContact'] == true ||
            (room['relationshipType']?.toString().toUpperCase() == 'GUARDIAN_SOS'));
    final rawParticipants = room['participants'] is List ? room['participants'] as List : const [];
    final participants = rawParticipants
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final memberCount = (room['memberCount'] as num?)?.toInt() ?? participants.length;
    final onlineCount = (room['onlineCount'] as num?)?.toInt() ?? 0;
    final streakMap = room['streak'] is Map ? Map<String, dynamic>.from(room['streak'] as Map) : null;
    final themeId = (room['themeId'] ?? 'safesolo_emerald').toString();

    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RealChatRoomScreen(
          roomId: roomId,
          roomTitle: title,
          roomType: roomType,
          peerId: peerId.isNotEmpty ? peerId : null,
          peerPhone: peerPhone,
          peerOnline: peerOnline,
          isFriend: isFriend,
          isAdminDirect: isAdminDirect,
          relationStatus: relationStatus,
          isReadOnly: isReadOnly,
          friendConnectionId: friendConnId,
          isFamilyRoom: isFamilyRoom,
          isFamilyContact: isFamilyContact,
          participants: participants,
          memberCount: memberCount,
          onlineCount: onlineCount,
          initialStreak: streakMap,
          initialThemeId: themeId,
        ),
      ),
    );
    if (mounted && !WatchSyncManager.kIsTesting) {
      unawaited(_refreshAll(silent: true));
    }
  }

  void _startCallWithPeer({
    required String peerId,
    required String peerName,
    String peerPhone = '',
    String? roomId,
    bool isAdminDirect = false,
    required SafeCallType type,
  }) {
    final me = context.read<AppProvider>().user;
    if (me == null || peerId.isEmpty) return;
    SafeCallService.instance.startOutgoingCall(
      callerId: me.id,
      callerName: me.name,
      callerPhone: me.phoneNumber,
      calleeId: peerId,
      calleeName: peerName,
      calleePhone: peerPhone,
      roomId: roomId,
      type: type,
      bypassFriendship: me.isAdmin || isAdminDirect,
      context: context,
    );
  }

  void _checkPendingDirectChatNavigation(AppProvider appProvider) {
    if (_handledPendingNav || WatchSyncManager.kIsTesting) return;
    final pending = appProvider.consumePendingChatTarget();
    final pendingRoomId = (pending['roomId'] ?? '').trim();
    final targetUserId = (pending['targetUserId'] ?? '').trim();
    final targetName = (pending['targetName'] ?? 'Người thân').trim();
    if (pendingRoomId.isNotEmpty) {
      _handledPendingNav = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        Map<String, dynamic>? matched = _rooms
            .where((r) => (r['id'] ?? r['_id'] ?? '').toString() == pendingRoomId)
            .firstOrNull;
        if (matched == null) {
          await _refreshAll(silent: true);
          if (!mounted) return;
          matched = _rooms
              .where((r) => (r['id'] ?? r['_id'] ?? '').toString() == pendingRoomId)
              .firstOrNull;
        }
        if (matched != null) {
          await _openRoomScreen(matched, fallbackTitle: targetName);
        } else {
          await _openRoomScreen(
            {
              'id': pendingRoomId,
              'displayTitle': targetName.isNotEmpty ? targetName : 'Cuộc trò chuyện',
              'roomType': 'DIRECT',
              'isFriend': true,
              'canMessage': true,
            },
            fallbackTitle: targetName,
          );
        }
        if (mounted) _handledPendingNav = false;
      });
      return;
    }
    if (targetUserId.isNotEmpty) {
      _handledPendingNav = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        await _openDirectRoomWith(targetUserId: targetUserId, targetName: targetName);
        if (mounted) _handledPendingNav = false;
      });
    }
  }

  Future<Map<String, dynamic>?> _ensureFamilyRoom() async {
    final cached = _familyHub?['familyRoom'];
    if (cached is Map && (cached['id'] ?? cached['_id'] ?? '').toString().isNotEmpty) {
      return Map<String, dynamic>.from(cached);
    }
    final appProvider = context.read<AppProvider>();
    final token = appProvider.authToken;
    final userId = appProvider.user?.id;
    if ((token == null || token.isEmpty) && (userId == null || userId.isEmpty)) {
      if (mounted) {
        TopToast.show(context, message: 'Vui lòng đăng nhập để dùng Nhóm Chat Gia đình!', icon: Icons.login_rounded);
      }
      return null;
    }
    final room = await ChatService.instance.getOrCreateFamilyRoom(token: token, userId: userId);
    if (mounted) {
      setState(() {
        _familyHub = {
          ...(_familyHub ?? const <String, dynamic>{}),
          'familyRoom': room,
        };
      });
    }
    return room;
  }

  Future<void> _openFamilyGroupRoom() async {
    if (_familyActionBusy) return;
    setState(() => _familyActionBusy = true);
    try {
      final room = await _ensureFamilyRoom();
      if (room != null && mounted) {
        await _openRoomScreen(room, fallbackTitle: 'Gia đình SafeSolo');
      }
    } catch (e) {
      if (mounted) {
        TopToast.show(context, message: 'Không thể mở Nhóm Gia đình: $e', icon: Icons.error_outline_rounded);
      }
    } finally {
      if (mounted) setState(() => _familyActionBusy = false);
    }
  }

  Future<void> _sendFamilyQuickSafePulse() async {
    if (_familyActionBusy) return;
    setState(() => _familyActionBusy = true);
    try {
      final room = await _ensureFamilyRoom();
      if (room == null || !mounted) return;
      final roomId = (room['id'] ?? room['_id'] ?? '').toString();
      final appProvider = context.read<AppProvider>();
      await ChatService.instance.sendMessage(
        roomId: roomId,
        messageType: 'SAFETY_CARD',
        content: 'Mình đang bình an nhé cả nhà! ✅',
        metadata: {
          'cardType': 'FAMILY_STATUS_PULSE',
          'emoji': '✅',
          'sentAt': DateTime.now().toIso8601String(),
        },
        token: appProvider.authToken,
        userId: appProvider.user?.id,
      );
      unawaited(appProvider.refreshUser());
      if (mounted) {
        TopToast.show(
          context,
          message: '✅ Đã báo bình an tới cả nhà & gia hạn đồng hồ an toàn!',
          icon: Icons.verified_user_rounded,
        );
        unawaited(_refreshAll(silent: true));
      }
    } catch (e) {
      if (mounted) {
        TopToast.show(context, message: 'Không thể gửi báo bình an: $e', icon: Icons.error_outline_rounded);
      }
    } finally {
      if (mounted) setState(() => _familyActionBusy = false);
    }
  }

  Future<void> _sendFamilyRollCall() async {
    if (_familyActionBusy) return;
    setState(() => _familyActionBusy = true);
    try {
      final room = await _ensureFamilyRoom();
      if (room == null || !mounted) return;
      final roomId = (room['id'] ?? room['_id'] ?? '').toString();
      final appProvider = context.read<AppProvider>();
      await ChatService.instance.sendMessage(
        roomId: roomId,
        messageType: 'SAFETY_CARD',
        content: 'Cả nhà ơi điểm danh bình an nào! Chạm 1 nút bên dưới nhé 👋',
        metadata: {
          'cardType': 'FAMILY_ROLLCALL',
          'sentAt': DateTime.now().toIso8601String(),
          'responses': <Map<String, dynamic>>[],
        },
        token: appProvider.authToken,
        userId: appProvider.user?.id,
      );
      if (mounted) {
        await _openRoomScreen(room, fallbackTitle: 'Gia đình SafeSolo');
      }
    } catch (e) {
      if (mounted) {
        TopToast.show(context, message: 'Không thể mở điểm danh gia đình: $e', icon: Icons.error_outline_rounded);
      }
    } finally {
      if (mounted) setState(() => _familyActionBusy = false);
    }
  }

  Future<void> _sendFamilyMedReminder() async {
    final result = await showFamilyMedicationReminderDialog(context);
    if (result == null || !mounted) return;
    setState(() => _familyActionBusy = true);
    try {
      final room = await _ensureFamilyRoom();
      if (room == null || !mounted) return;
      final roomId = (room['id'] ?? room['_id'] ?? '').toString();
      final appProvider = context.read<AppProvider>();
      final medName = result['medicationName'] ?? '';
      final dosage = result['dosage'] ?? '';
      final scheduleTime = result['scheduleTime'] ?? '';
      await ChatService.instance.sendMessage(
        roomId: roomId,
        messageType: 'SAFETY_CARD',
        content: 'Nhắc người thân uống thuốc: $medName${dosage.isNotEmpty ? " ($dosage)" : ""}',
        metadata: {
          'cardType': 'MEDICATION_REMINDER',
          'medicationName': medName,
          'dosage': dosage,
          'scheduleTime': scheduleTime,
          'completed': false,
          'responses': <Map<String, dynamic>>[],
        },
        token: appProvider.authToken,
        userId: appProvider.user?.id,
      );
      if (mounted) {
        await _openRoomScreen(room, fallbackTitle: 'Gia đình SafeSolo');
      }
    } catch (e) {
      if (mounted) {
        TopToast.show(context, message: 'Không thể gửi nhắc thuốc: $e', icon: Icons.error_outline_rounded);
      }
    } finally {
      if (mounted) setState(() => _familyActionBusy = false);
    }
  }

  Future<void> _handleWelfareCall(Map<String, dynamic> welfare) async {
    final phone = (welfare['targetPhone'] ?? welfare['phoneNumber'] ?? '').toString().replaceAll(RegExp(r'[^0-9+]'), '');
    if (phone.isNotEmpty) {
      final uri = Uri(scheme: 'tel', path: phone);
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri);
        return;
      }
    }
    final targetId = (welfare['targetUserId'] ?? welfare['userId'] ?? '').toString();
    final targetName = (welfare['targetName'] ?? welfare['fullName'] ?? 'Người thân').toString();
    if (targetId.isNotEmpty) {
      await _openDirectRoomWith(targetUserId: targetId, targetName: targetName);
    }
  }

  Future<void> _handleWelfareConfirmSafe(Map<String, dynamic> welfare) async {
    final targetId = (welfare['targetUserId'] ?? welfare['userId'] ?? '').toString();
    if (targetId.isEmpty) return;
    try {
      await context.read<AppProvider>().confirmGuardianWelfareSafe(targetId);
      if (mounted) {
        TopToast.show(context, message: '✅ Đã xác nhận người thân an toàn!', icon: Icons.verified_user_rounded);
        unawaited(_refreshAll(silent: true));
      }
    } catch (e) {
      if (mounted) {
        TopToast.show(context, message: 'Không thể xác nhận: $e', icon: Icons.error_outline_rounded);
      }
    }
  }

  List<Map<String, dynamic>> get _baseActiveRooms {
    return _rooms.where((r) {
      final type = (r['roomType'] ?? 'DIRECT').toString().toUpperCase();
      final status = (r['status'] ?? 'ACTIVE').toString().toUpperCase();
      final hasLastMsg = (r['lastMessageType'] != null &&
              r['lastMessageType'].toString().trim().isNotEmpty) ||
          (r['lastMessagePreview']?.toString().trim().isNotEmpty ?? false);
      final unread = (r['unreadCount'] as num?)?.toInt() ?? 0;
      if (type == 'INCIDENT' && status == 'READ_ONLY' && !hasLastMsg && unread == 0) {
        return false;
      }
      final category = MessengerPage.classifyInboxRoom(
        r,
        hasLoadedFriends: FriendService.instance.hasLoadedFriends,
        isAcceptedFriend: FriendService.instance.isAcceptedFriend,
      );
      if (category == 'BLOCKED') return false;
      return true;
    }).toList();
  }

  List<Map<String, dynamic>> _roomsForFilter(String filterCode) {
    final activeBase = _baseActiveRooms;
    return activeBase.where((r) {
      final category = MessengerPage.classifyInboxRoom(
        r,
        hasLoadedFriends: FriendService.instance.hasLoadedFriends,
        isAcceptedFriend: FriendService.instance.isAcceptedFriend,
      );
      final isDirectFamily = category == 'FRIENDS' &&
          (r['isFamilyContact'] == true ||
              (r['relationshipType']?.toString().toUpperCase() == 'GUARDIAN_SOS'));
      switch (filterCode) {
        case 'FRIENDS':
          return category == 'FRIENDS';
        case 'FAMILY':
          return category == 'FAMILY' || isDirectFamily;
        case 'SOS':
          return category == 'SOS';
        case 'UNFRIENDED':
          return category == 'UNFRIENDED';
        default:
          return category == 'FRIENDS';
      }
    }).toList();
  }

  Widget _buildInboxFilterChip(String code, String label, Key chipKey) {
    final selected = _inboxFilter == code;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        key: chipKey,
        showCheckmark: false,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 0),
        labelPadding: const EdgeInsets.symmetric(horizontal: 4),
        label: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: selected ? Colors.white : AppTheme.textPrimary(context),
          ),
        ),
        selected: selected,
        selectedColor: AppColors.primary,
        backgroundColor: isDark ? AppDarkColors.card : Colors.white,
        side: BorderSide(
          color: selected
              ? AppColors.primary
              : (isDark ? AppDarkColors.border : AppColors.border),
        ),
        visualDensity: VisualDensity.compact,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        onSelected: (_) => setState(() => _inboxFilter = code),
      ),
    );
  }

  String _formatTime(dynamic raw) {
    final dt = DateTime.tryParse(raw?.toString() ?? '');
    if (dt == null) return '';
    final diff = DateTime.now().difference(dt.toLocal());
    if (diff.inMinutes < 1) return 'Vừa xong';
    if (diff.inMinutes < 60) return '${diff.inMinutes}p';
    if (diff.inHours < 24) return '${diff.inHours}g';
    return '${diff.inDays}ng';
  }

  @override
  Widget build(BuildContext context) {
    final appProvider = context.watch<AppProvider>();
    final strings = AppStrings.of(context);
    _checkPendingDirectChatNavigation(appProvider);

    final fallbackThreads = appProvider.chatThreads;
    final hasRealBackendData = _rooms.isNotEmpty || _contacts.isNotEmpty;

    return AppPage(
      child: RefreshIndicator(
        onRefresh: _refreshAll,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
          padding: const EdgeInsets.only(top: 12, bottom: 24),
          children: [
            // Header
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        strings.text('Tin nhắn', 'Messages'),
                        style: AppTextStyles.h2.copyWith(fontSize: 27),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        strings.text(
                          'Nhắn tin 2 chiều, gửi ảnh, trả lời Khoảnh khắc & gọi thoại/video.',
                          '2-way chat, photos, Moment replies & voice/video calls.',
                        ),
                        style: AppTextStyles.caption.copyWith(
                          color: AppColors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                AnimatedBuilder(
                  animation: FriendService.instance,
                  builder: (_, __) {
                    final pending = FriendService.instance.pendingRequestCount;
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          key: const Key('messenger_scan_qr_btn'),
                          tooltip: 'Quét mã QR kết bạn',
                          onPressed: () {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(builder: (_) => const UniversalQrScannerScreen()),
                            );
                          },
                          icon: const Icon(Icons.qr_code_scanner_rounded, color: AppColors.primary),
                        ),
                        Stack(
                          clipBehavior: Clip.none,
                          children: [
                            IconButton(
                              key: const Key('messenger_friends_hub_btn'),
                              tooltip: 'Bạn bè & Mã QR SafeID',
                              onPressed: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(builder: (_) => const FriendsHubPage()),
                                );
                              },
                              icon: const Icon(Icons.person_add_alt_1_rounded, color: AppColors.primary),
                            ),
                            if (pending > 0)
                              Positioned(
                                right: 6,
                                top: 6,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: AppColors.destructive,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    '$pending',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
                IconButton(
                  tooltip: 'Làm mới hộp thư',
                  onPressed: _refreshAll,
                  icon: _isLoading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh_rounded, color: AppColors.primary),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Quick Audio Tools (Walkie-Talkie + Fake Call)
            Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    onTap: () {
                      showModalBottomSheet<void>(
                        context: context,
                        isScrollControlled: true,
                        backgroundColor: Colors.transparent,
                        builder: (_) => const WalkieTalkieDialog(),
                      );
                    },
                    child: Container(
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: const Color(0xFF161B22),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFF30363D)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(7),
                            decoration: const BoxDecoration(
                              color: Color(0xFF238636),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.radio_rounded, color: Colors.white, size: 18),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  strings.text('Bộ đàm PTT', 'Walkie-Talkie'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTextStyles.title.copyWith(color: Colors.white, fontSize: 12.5),
                                ),
                                Text(
                                  strings.text('Kênh thoại tức thì', 'Live voice'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTextStyles.caption.copyWith(color: Colors.white60, fontSize: 10.5),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: GestureDetector(
                    onTap: () {
                      showModalBottomSheet<void>(
                        context: context,
                        isScrollControlled: true,
                        backgroundColor: Theme.of(context).brightness == Brightness.dark
                            ? AppDarkColors.surface
                            : AppColors.surface,
                        shape: const RoundedRectangleBorder(
                          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                        ),
                        builder: (_) => const FakeCallSetupSheet(),
                      );
                    },
                    child: Container(
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: AppColors.primarySoft,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(7),
                            decoration: const BoxDecoration(
                              color: AppColors.primary,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.phone_callback_rounded, color: Colors.white, size: 18),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  strings.text('Cuộc gọi giả', 'Fake Call'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTextStyles.title.copyWith(color: AppColors.primary, fontSize: 12.5),
                                ),
                                Text(
                                  strings.text('Thoát tình huống', 'Safety exit'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary, fontSize: 10.5),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Nhóm 50: Dải Ghi chú trạng thái 24h (Active Notes kiểu Instagram / Messenger)
            MessengerActiveNotesBar(
              notes: _activeNotes,
              myName: appProvider.user?.name ?? 'Bạn',
              onCreateOrEditMyNote: () {
                final existing = _activeNotes.where((n) => n['isMe'] == true).firstOrNull;
                showActiveNoteComposerSheet(
                  context,
                  existingNote: existing,
                  onSave: (text, emoji, music) async {
                    if (!WatchSyncManager.kIsTesting) {
                      await ChatService.instance.upsertActiveNote(
                        text: text,
                        emoji: emoji,
                        musicTitle: music,
                        token: appProvider.authToken,
                        userId: appProvider.user?.id,
                      );
                      unawaited(_refreshAll(silent: true));
                    } else if (mounted) {
                      setState(() {
                        _activeNotes.removeWhere((n) => n['isMe'] == true);
                        _activeNotes.insert(0, {
                          'userId': appProvider.user?.id ?? 'me',
                          'isMe': true,
                          'fullName': appProvider.user?.name ?? 'Bạn',
                          'text': text,
                          'emoji': emoji,
                          'musicTitle': music,
                        });
                      });
                    }
                  },
                  onDelete: existing == null
                      ? null
                      : () async {
                          if (!WatchSyncManager.kIsTesting) {
                            await ChatService.instance.deleteActiveNote(
                              token: appProvider.authToken,
                              userId: appProvider.user?.id,
                            );
                            unawaited(_refreshAll(silent: true));
                          } else if (mounted) {
                            setState(() => _activeNotes.removeWhere((n) => n['isMe'] == true));
                          }
                        },
                );
              },
              onTapFriendNote: (note) {
                final uid = (note['userId'] ?? '').toString();
                final name = (note['fullName'] ?? 'Bạn bè').toString();
                if (uid.isNotEmpty) {
                  _openDirectRoomWith(targetUserId: uid, targetName: name);
                }
              },
            ),
            const SizedBox(height: 8),

            // Nhóm 48: Tương tác Gia đình ngay trên đầu trang Tin nhắn
            FamilyMessengerHubCard(
              familyHub: _familyHub,
              pendingWelfareCheck: appProvider.pendingWelfareCheck,
              isBusy: _familyActionBusy,
              onOpenFamilyGroup: _openFamilyGroupRoom,
              onQuickSafePulse: _sendFamilyQuickSafePulse,
              onSendRollCall: _sendFamilyRollCall,
              onSendMedReminder: _sendFamilyMedReminder,
              onOpenFamilyCircle: () => Navigator.of(context).pushNamed('/family-circle'),
              onTapMember: (member) {
                final id = (member['id'] ?? '').toString();
                final name = (member['fullName'] ?? 'Người thân').toString();
                if (id.isNotEmpty) {
                  _openDirectRoomWith(targetUserId: id, targetName: name);
                }
              },
              onCallWelfareTarget: _handleWelfareCall,
              onConfirmWelfareSafe: _handleWelfareConfirmSafe,
            ),
            const SizedBox(height: 10),

            // Online SafeSolo Friends Strip (chỉ hiển thị bạn bè đã kết bạn 2 chiều)
            Row(
              children: [
                const Icon(Icons.people_alt_rounded, color: AppColors.primary, size: 18),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    strings.text('Bạn bè đã kết nối (Nhắn tin & Nghe gọi)', 'Connected Friends'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.title.copyWith(fontSize: 14.5),
                  ),
                ),
                TextButton.icon(
                  key: const Key('messenger_add_friend_btn'),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () {
                    Navigator.of(context)
                        .push(MaterialPageRoute<void>(builder: (_) => const FriendsHubPage()))
                        .then((_) {
                      if (mounted && !WatchSyncManager.kIsTesting) {
                        unawaited(_refreshAll(silent: true));
                      }
                    });
                  },
                  icon: const Icon(Icons.person_add_alt_1_rounded, size: 16),
                  label: Text(
                    FriendService.instance.pendingRequestCount > 0
                        ? 'Kết bạn (${FriendService.instance.pendingRequestCount})'
                        : 'Kết bạn',
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (_contacts.isNotEmpty) ...[
              SizedBox(
                height: 106,
                child: ListView.separated(
                  key: const Key('messenger_contacts_strip'),
                  scrollDirection: Axis.horizontal,
                  itemCount: _contacts.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 10),
                  itemBuilder: (_, idx) {
                    final c = _contacts[idx];
                    final id = (c['id'] ?? '').toString();
                    final name = (c['fullName'] ?? 'Người thân').toString();
                    final phone = (c['phoneNumber'] ?? '').toString();
                    final isOnline = c['isOnline'] == true;
                    final initials = name.trim().isNotEmpty ? name.trim()[0].toUpperCase() : 'S';
                    final isDark = Theme.of(context).brightness == Brightness.dark;

                    return GestureDetector(
                      key: Key('contact_chip_$id'),
                      onTap: () => _openDirectRoomWith(
                        targetUserId: id,
                        targetName: name,
                        targetPhone: phone,
                      ),
                      child: Container(
                        width: 82,
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                        decoration: BoxDecoration(
                          color: isDark ? AppDarkColors.card : Colors.white,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: isOnline
                                ? AppColors.primary.withValues(alpha: 0.45)
                                : (isDark ? AppDarkColors.border : AppColors.border),
                          ),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Stack(
                              children: [
                                CircleAvatar(
                                  radius: 22,
                                  backgroundColor: isOnline
                                      ? AppColors.primary
                                      : const Color(0xFF64748B),
                                  child: Text(
                                    initials,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 16,
                                    ),
                                  ),
                                ),
                                Positioned(
                                  right: 0,
                                  bottom: 0,
                                  child: Container(
                                    width: 12,
                                    height: 12,
                                    decoration: BoxDecoration(
                                      color: isOnline ? const Color(0xFF22C55E) : const Color(0xFFCBD5E1),
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: isDark ? AppDarkColors.card : Colors.white,
                                        width: 2,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: AppTextStyles.caption.copyWith(
                                fontWeight: FontWeight.w700,
                                color: AppTheme.textPrimary(context),
                                fontSize: 11,
                              ),
                            ),
                            Text(
                              c['isSleeping'] == true
                                  ? '🌙 Ngủ'
                                  : isOnline
                                      ? 'Online'
                                      : MessengerPage.formatContactRoleSubtitle(c),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w600,
                                color: c['isSleeping'] == true
                                    ? const Color(0xFF8B5CF6)
                                    : isOnline
                                        ? const Color(0xFF16A34A)
                                        : AppTheme.textSecondary(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 16),
            ] else ...[
              AppCard(
                key: const Key('messenger_no_friends_banner'),
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.14),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.lock_person_rounded, color: AppColors.primary, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            strings.text('Kết bạn để nhắn tin & nghe gọi', 'Add friends to chat & call'),
                            style: AppTextStyles.bodyStrong,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            strings.text(
                              'SafeSolo yêu cầu kết bạn 2 chiều (QR, SafeID hoặc SĐT) trước khi nhắn tin và gọi thoại/video.',
                              'SafeSolo requires mutual friendship before messaging or calling.',
                            ),
                            style: AppTextStyles.caption.copyWith(color: AppTheme.textSecondary(context)),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],

            // Real Backend Inbox Rooms
            if (_rooms.isNotEmpty) ...[
              Builder(
                builder: (context) {
                  final friendsRooms = _roomsForFilter('FRIENDS');
                  final familyRooms = _roomsForFilter('FAMILY');
                  final sosRooms = _roomsForFilter('SOS');
                  final unfriendedRooms = _roomsForFilter('UNFRIENDED');
                  final effectiveFilter =
                      (_inboxFilter == 'UNFRIENDED' && unfriendedRooms.isEmpty) ? 'FRIENDS' : _inboxFilter;
                  final visibleRooms = _roomsForFilter(effectiveFilter);

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              strings.text('Cuộc trò chuyện', 'Chats'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.title.copyWith(fontSize: 15),
                            ),
                          ),
                          if (effectiveFilter == 'FRIENDS')
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: AppColors.primary.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                strings.text('Chỉ bạn bè', 'Friends only'),
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.primary,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        height: 38,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          children: [
                            _buildInboxFilterChip(
                              'FRIENDS',
                              friendsRooms.isNotEmpty ? '🤝 Bạn bè (${friendsRooms.length})' : '🤝 Bạn bè',
                              const Key('inbox_filter_friends'),
                            ),
                            _buildInboxFilterChip(
                              'FAMILY',
                              familyRooms.isNotEmpty ? '🏠 Gia đình (${familyRooms.length})' : '🏠 Gia đình',
                              const Key('inbox_filter_family'),
                            ),
                            _buildInboxFilterChip(
                              'SOS',
                              sosRooms.isNotEmpty ? '🚨 Khẩn cấp (${sosRooms.length})' : '🚨 Khẩn cấp',
                              const Key('inbox_filter_sos'),
                            ),
                            if (unfriendedRooms.isNotEmpty)
                              _buildInboxFilterChip(
                                'UNFRIENDED',
                                '🔒 Chưa kết bạn (${unfriendedRooms.length})',
                                const Key('inbox_filter_unfriended'),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (effectiveFilter == 'UNFRIENDED') ...[
                        AppCard(
                          key: const Key('inbox_unfriended_notice'),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          child: Row(
                            children: [
                              const Icon(Icons.lock_outline_rounded, color: Color(0xFFB45309), size: 18),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  strings.text(
                                    'Các cuộc trò chuyện chưa kết bạn 2 chiều đã được ẩn khỏi mục Bạn bè. Kết bạn để chuyển về hộp thư chính.',
                                    'Unfriended chats are hidden from Friends. Add friend to move them to Friends.',
                                  ),
                                  style: AppTextStyles.caption.copyWith(
                                    color: AppTheme.textSecondary(context),
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      if (visibleRooms.isEmpty)
                        AppCard(
                          key: effectiveFilter == 'FRIENDS'
                              ? const Key('inbox_friends_empty_card')
                              : null,
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            children: [
                              Text(
                                effectiveFilter == 'FAMILY'
                                    ? 'Chưa có phòng chat Gia đình trong bộ lọc này. Chạm "Nhóm Gia đình" ở trên để mở ngay!'
                                    : effectiveFilter == 'SOS'
                                        ? 'Không có phòng cứu hộ SOS nào.'
                                        : 'Chưa có cuộc trò chuyện với bạn bè đã kết bạn.',
                                textAlign: TextAlign.center,
                                style: AppTextStyles.caption.copyWith(
                                  color: AppTheme.textSecondary(context),
                                  fontSize: 12.5,
                                ),
                              ),
                              if (effectiveFilter == 'FRIENDS' && unfriendedRooms.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text(
                                  'Đã ẩn ${unfriendedRooms.length} cuộc trò chuyện chưa kết bạn.',
                                  textAlign: TextAlign.center,
                                  style: AppTextStyles.caption.copyWith(
                                    color: AppTheme.textSecondary(context),
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                              if (effectiveFilter == 'FRIENDS') ...[
                                const SizedBox(height: 10),
                                OutlinedButton.icon(
                                  onPressed: () {
                                    Navigator.of(context)
                                        .push(MaterialPageRoute<void>(builder: (_) => const FriendsHubPage()))
                                        .then((_) {
                                      if (mounted && !WatchSyncManager.kIsTesting) {
                                        unawaited(_refreshAll(silent: true));
                                      }
                                    });
                                  },
                                  icon: const Icon(Icons.person_add_alt_1_rounded, size: 16),
                                  label: const Text('Kết bạn ngay'),
                                ),
                              ],
                            ],
                          ),
                        )
                      else
                        for (final room in visibleRooms) ...[
                          _buildRealRoomTile(room),
                          const SizedBox(height: 10),
                        ],
                    ],
                  );
                },
              ),
            ] else if (!hasRealBackendData) ...[
              // Offline / Unauthenticated fallback threads so UI is always useful
              Text(
                strings.text('Hộp thư an toàn', 'Safety Inbox'),
                style: AppTextStyles.title.copyWith(fontSize: 15),
              ),
              const SizedBox(height: 10),
              for (final thread in fallbackThreads) ...[
                GestureDetector(
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => RealChatRoomScreen(
                        roomId: thread.id,
                        roomTitle: thread.name,
                        roomType: 'LOCAL',
                        localThreadId: thread.id,
                      ),
                    ),
                  ),
                  child: AppCard(
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 23,
                          backgroundColor: AppColors.primarySoft,
                          child: Text(
                            thread.name.isNotEmpty ? thread.name[0].toUpperCase() : 'S',
                            style: AppTextStyles.title.copyWith(color: AppColors.primary),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(thread.name, style: AppTextStyles.title),
                              const SizedBox(height: 3),
                              Text(
                                thread.messages.isNotEmpty
                                    ? thread.messages.last.content
                                    : thread.preview,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
                              ),
                            ],
                          ),
                        ),
                        const Icon(Icons.chevron_right_rounded, color: AppColors.textSecondary),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ],
            ] else ...[
              AppCard(
                child: Column(
                  children: [
                    const Icon(Icons.mark_chat_unread_outlined, color: AppColors.primary, size: 36),
                    const SizedBox(height: 8),
                    Text(
                      strings.text(
                        'Chạm vào một người thân ở trên để bắt đầu nhắn tin hoặc gọi điện 2 chiều ngay!',
                        'Tap any contact above to start 2-way chat or voice/video call!',
                      ),
                      textAlign: TextAlign.center,
                      style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildRealRoomTile(Map<String, dynamic> room) {
    final roomId = (room['id'] ?? room['_id'] ?? '').toString();
    final peer = room['peer'] is Map ? Map<String, dynamic>.from(room['peer'] as Map) : null;
    final title = (room['displayTitle'] ?? peer?['fullName'] ?? room['title'] ?? 'Gia đình').toString();
    final preview = (room['lastMessagePreview'] ?? 'Bắt đầu cuộc trò chuyện an toàn').toString();
    final timeStr = _formatTime(room['lastMessageAt']);
    final isOnline = peer?['isOnline'] == true;
    final peerId = (peer?['id'] ?? '').toString();
    final peerPhone = (peer?['phoneNumber'] ?? '').toString();
    final isIncident = (room['roomType'] ?? '').toString() == 'INCIDENT';
    final isDirect = (room['roomType'] ?? 'DIRECT').toString() == 'DIRECT';
    final isGroup = (room['roomType'] ?? '').toString() == 'GROUP';
    final isFamilyRoom = room['isFamilyRoom'] == true || isGroup;
    final memberCount = (room['memberCount'] as num?)?.toInt() ?? 0;
    final isMutualFriend = MessengerPage.resolveDirectRoomIsMutualFriend(
      room,
      peerId: peerId,
      hasLoadedFriends: FriendService.instance.hasLoadedFriends,
      isAcceptedFriend: FriendService.instance.isAcceptedFriend,
    );
    final isAdminDirect = room['isAdminDirect'] == true ||
        (room['relationStatus'] ?? '').toString().trim().toUpperCase() == 'ADMIN_DIRECT';
    final canCall = !isIncident &&
        !isGroup &&
        peerId.isNotEmpty &&
        (isMutualFriend || isAdminDirect) &&
        room['canCall'] != false;
    final initials = title.trim().isNotEmpty ? title.trim()[0].toUpperCase() : 'G';
    final appProvider = context.read<AppProvider>();
    final liveUnread = appProvider.unreadCountForRoom(roomId);
    final serverUnread = (room['unreadCount'] as num?)?.toInt() ?? 0;
    final unreadCount = liveUnread > 0 ? liveUnread : serverUnread;
    final hasUnread = unreadCount > 0;

    return GestureDetector(
      key: Key('inbox_room_$roomId'),
      onTap: () => _openRoomScreen(room),
      child: AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
        children: [
          Stack(
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: isIncident
                    ? AppColors.destructive.withValues(alpha: 0.14)
                    : isFamilyRoom
                        ? const Color(0xFF059669).withValues(alpha: 0.15)
                        : AppColors.primarySoft,
                child: isFamilyRoom
                    ? const Icon(Icons.family_restroom_rounded, color: Color(0xFF059669), size: 24)
                    : Text(
                        initials,
                        style: AppTextStyles.title.copyWith(
                          color: isIncident ? AppColors.destructive : AppColors.primary,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
              ),
              if (isOnline || (isFamilyRoom && ((room['onlineCount'] as num?)?.toInt() ?? 0) > 0))
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: const Color(0xFF22C55E),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.title.copyWith(
                                fontSize: 15,
                                fontWeight: hasUnread ? FontWeight.w800 : FontWeight.w700,
                              ),
                            ),
                          ),
                          if (isFamilyRoom) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                              decoration: BoxDecoration(
                                color: const Color(0xFF059669).withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                memberCount > 0 ? 'Gia đình · $memberCount' : 'Gia đình',
                                style: const TextStyle(
                                  color: Color(0xFF047857),
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                          if (room['streak'] is Map) ...[
                            const SizedBox(width: 5),
                            ChatStreakBadge(
                              streak: Map<String, dynamic>.from(room['streak'] as Map),
                              compact: true,
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (timeStr.isNotEmpty)
                      Text(
                        timeStr,
                        style: AppTextStyles.caption.copyWith(
                          color: hasUnread
                              ? AppColors.primary
                              : AppTextStyles.textSecondary(context),
                          fontWeight: hasUnread ? FontWeight.w700 : FontWeight.w500,
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                if (isDirect && !isMutualFriend && isAdminDirect) ...[
                  Container(
                    margin: const EdgeInsets.only(bottom: 3),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: const Text(
                      '🛡️ Quản trị viên',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppColors.primary,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        preview,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.body.copyWith(
                          color: hasUnread
                              ? AppTextStyles.textPrimary(context)
                              : AppTextStyles.textSecondary(context),
                          fontWeight: hasUnread ? FontWeight.w700 : FontWeight.w400,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    if (hasUnread) ...[
                      const SizedBox(width: 6),
                      Container(
                        key: Key('room_unread_badge_$roomId'),
                        constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppColors.destructive,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          unreadCount > 99 ? '99+' : '$unreadCount',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          if (canCall) ...[
            const SizedBox(width: 6),
            IconButton(
              tooltip: 'Gọi thoại',
              visualDensity: VisualDensity.compact,
              onPressed: () => _startCallWithPeer(
                peerId: peerId,
                peerName: title,
                peerPhone: peerPhone,
                roomId: roomId,
                isAdminDirect: isAdminDirect,
                type: SafeCallType.voice,
              ),
              icon: const Icon(Icons.call_rounded, color: AppColors.primary, size: 20),
            ),
            IconButton(
              tooltip: 'Gọi Video',
              visualDensity: VisualDensity.compact,
              onPressed: () => _startCallWithPeer(
                peerId: peerId,
                peerName: title,
                peerPhone: peerPhone,
                roomId: roomId,
                isAdminDirect: isAdminDirect,
                type: SafeCallType.video,
              ),
              icon: const Icon(Icons.videocam_rounded, color: Color(0xFF3B82F6), size: 21),
            ),
          ] else if (isDirect && !isMutualFriend && !isAdminDirect) ...[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.warning.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(999),
              ),
              child: const Text(
                'Cần kết bạn',
                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFFB45309)),
              ),
            ),
          ],
        ],
      ),
      ),
    );
  }
}

/// Real 2-Phone Chat Thread supporting TEXT, IMAGE, AUDIO, MOMENT_REPLY, SAFETY_CARD, CALL_LOG
/// plus 1-tap Voice & Video Calls (`SafeCallService`).
class RealChatRoomScreen extends StatefulWidget {
  const RealChatRoomScreen({
    super.key,
    required this.roomId,
    required this.roomTitle,
    this.roomType = 'DIRECT',
    this.peerId,
    this.peerPhone = '',
    this.peerOnline = false,
    this.localThreadId,
    this.initialMessages,
    this.isFriend = true,
    this.isAdminDirect = false,
    this.relationStatus = 'ACCEPTED',
    this.isReadOnly = false,
    this.friendConnectionId,
    this.isFamilyRoom = false,
    this.isFamilyContact = false,
    this.participants = const [],
    this.memberCount = 0,
    this.onlineCount = 0,
    this.initialStreak,
    this.initialThemeId,
    this.initialPinnedMessages,
  });

  final String roomId;
  final String roomTitle;
  final String roomType;
  final String? peerId;
  final String peerPhone;
  final bool peerOnline;
  final String? localThreadId;
  final List<Map<String, dynamic>>? initialMessages;
  final bool isFriend;
  final bool isAdminDirect;
  final String relationStatus;
  final bool isReadOnly;
  final String? friendConnectionId;
  final bool isFamilyRoom;
  final bool isFamilyContact;
  final List<Map<String, dynamic>> participants;
  final int memberCount;
  final int onlineCount;
  final Map<String, dynamic>? initialStreak;
  final String? initialThemeId;
  final List<Map<String, dynamic>>? initialPinnedMessages;

  @override
  State<RealChatRoomScreen> createState() => _RealChatRoomScreenState();
}

class _RealChatRoomScreenState extends State<RealChatRoomScreen> {
  final TextEditingController _textCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  final ImagePicker _imagePicker = ImagePicker();
  final AudioPlayer _audioPlayer = AudioPlayer();
  final AudioNoteService _audioNoteService = AudioNoteService();

  List<Map<String, dynamic>> _messages = [];
  List<Map<String, dynamic>> _pinnedMessages = [];
  Map<String, dynamic>? _streak;
  String _themeId = 'safesolo_emerald';
  Map<String, String> _readReceipts = {};
  bool _hasMoreHistory = false;
  String? _nextBefore;
  bool _loadingOlder = false;
  Map<String, dynamic>? _replyingTo;
  Map<String, dynamic>? _editingMessage;
  String? _typingPeerName;
  Timer? _typingClearTimer;
  DateTime? _lastTypingEmit;
  Map<String, dynamic>? _draftLinkPreview;
  bool _loadingLinkPreview = false;
  String _lastPreviewedUrl = '';
  Timer? _linkPreviewDebounce;
  String? _highlightedMsgId;

  final Set<String> _respondingMsgIds = {};
  bool _isLoading = false;
  bool _isSending = false;
  bool _isRecording = false;
  int _recordSeconds = 0;
  Timer? _recordTimer;
  String? _playingMsgId;
  late bool _isFriend;
  late String _relationStatus;
  late bool _isReadOnly;
  String? _friendConnectionId;
  bool _sendingFriendAction = false;
  AppProvider? _appProviderRef;

  bool get _isFamilyContext =>
      widget.roomType == 'GROUP' || widget.isFamilyRoom || widget.isFamilyContact;

  @override
  void initState() {
    super.initState();
    _isFriend = widget.isFriend;
    _relationStatus = widget.relationStatus;
    _isReadOnly = widget.isReadOnly;
    _friendConnectionId = widget.friendConnectionId;
    _streak = widget.initialStreak != null ? Map<String, dynamic>.from(widget.initialStreak!) : null;
    final rawTheme = (widget.initialThemeId ?? '').trim();
    _themeId = rawTheme.isEmpty ? 'safesolo_emerald' : rawTheme;
    if (widget.initialPinnedMessages != null) {
      _pinnedMessages = List<Map<String, dynamic>>.from(widget.initialPinnedMessages!);
    }
    _audioPlayer.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _playingMsgId = null);
    });

    if (widget.initialMessages != null) {
      _messages = List<Map<String, dynamic>>.from(widget.initialMessages!);
    } else if (widget.localThreadId != null) {
      _loadLocalFallback();
    } else if (!WatchSyncManager.kIsTesting) {
      _loadRemoteMessages();
      ChatService.instance.joinRoom(widget.roomId);
      ChatService.instance.addMessageListener(_onRealtimeMessage);
      ChatService.instance.addFamilyCardUpdateListener(_onFamilyCardUpdated);
      ChatService.instance.addChatEventListener(_onChatRoomEvent);
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _appProviderRef = context.read<AppProvider>();
      if (widget.localThreadId == null && widget.initialMessages == null) {
        _appProviderRef!.setActiveChatRoom(widget.roomId);
      } else if (widget.localThreadId != null) {
        unawaited(_appProviderRef!.markThreadRead(widget.localThreadId!));
      }
    });
  }

  @override
  void didUpdateWidget(covariant RealChatRoomScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.roomId != widget.roomId ||
        oldWidget.isFriend != widget.isFriend ||
        oldWidget.relationStatus != widget.relationStatus ||
        oldWidget.isReadOnly != widget.isReadOnly ||
        oldWidget.friendConnectionId != widget.friendConnectionId) {
      _isFriend = widget.isFriend;
      _relationStatus = widget.relationStatus;
      _isReadOnly = widget.isReadOnly;
      _friendConnectionId = widget.friendConnectionId;
    }
  }

  @override
  void dispose() {
    if (_appProviderRef?.activeChatRoomId == widget.roomId) {
      _appProviderRef!.setActiveChatRoom(null);
    }
    if (widget.localThreadId == null && widget.initialMessages == null && !WatchSyncManager.kIsTesting) {
      ChatService.instance.removeMessageListener(_onRealtimeMessage);
      ChatService.instance.removeFamilyCardUpdateListener(_onFamilyCardUpdated);
      ChatService.instance.removeChatEventListener(_onChatRoomEvent);
      ChatService.instance.emitTyping(widget.roomId, false);
      ChatService.instance.leaveRoom(widget.roomId);
    }
    _typingClearTimer?.cancel();
    _linkPreviewDebounce?.cancel();
    _recordTimer?.cancel();
    _audioNoteService.dispose();
    _audioPlayer.dispose();
    _textCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _loadLocalFallback() {
    final threads = context.read<AppProvider>().chatThreads;
    final found = threads.where((t) => t.id == widget.localThreadId).firstOrNull;
    if (found == null) return;
    final myId = context.read<AppProvider>().user?.id ?? 'me';
    _messages = found.messages.map((m) {
      final hasVoice = m.voicePath != null && m.voicePath!.isNotEmpty;
      return <String, dynamic>{
        'id': m.id,
        'roomId': widget.roomId,
        'senderId': m.mine ? myId : 'peer',
        'senderName': m.sender,
        'messageType': hasVoice ? 'AUDIO' : 'TEXT',
        'content': hasVoice ? m.voicePath! : m.content,
        if (m.voiceSeconds != null) 'metadata': {'durationSeconds': m.voiceSeconds},
        'createdAt': m.createdAt.toIso8601String(),
      };
    }).toList();
  }

  Future<void> _loadRemoteMessages({String? aroundMessageId}) async {
    final appProvider = context.read<AppProvider>();
    setState(() => _isLoading = true);
    try {
      final page = await ChatService.instance.getMessagesPage(
        roomId: widget.roomId,
        aroundMessageId: aroundMessageId,
        limit: 50,
        token: appProvider.authToken,
        userId: appProvider.user?.id,
      );
      if (!mounted) return;
      final list = (page['messages'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      final pinned = (page['pinnedMessages'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      final rawReceipts = page['readReceipts'] is Map ? page['readReceipts'] as Map : const {};
      setState(() {
        _messages = list;
        _pinnedMessages = pinned;
        _hasMoreHistory = page['hasMore'] == true;
        _nextBefore = page['nextBefore']?.toString();
        if (page['streak'] is Map) {
          _streak = Map<String, dynamic>.from(page['streak'] as Map);
        }
        if ((page['themeId'] ?? '').toString().isNotEmpty) {
          _themeId = page['themeId'].toString();
        }
        _readReceipts = {
          for (final entry in rawReceipts.entries)
            entry.key.toString(): entry.value.toString(),
        };
        _isLoading = false;
      });
      if (aroundMessageId == null) {
        _scrollToBottom();
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _loadOlderMessages() async {
    if (_loadingOlder || !_hasMoreHistory || _nextBefore == null || _nextBefore!.isEmpty) return;
    final appProvider = context.read<AppProvider>();
    setState(() => _loadingOlder = true);
    try {
      final page = await ChatService.instance.getMessagesPage(
        roomId: widget.roomId,
        before: _nextBefore,
        limit: 40,
        token: appProvider.authToken,
        userId: appProvider.user?.id,
      );
      if (!mounted) return;
      final older = (page['messages'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      final existingIds = _messages.map((m) => (m['id'] ?? m['_id']).toString()).toSet();
      final fresh = older.where((m) => !existingIds.contains((m['id'] ?? m['_id']).toString())).toList();
      setState(() {
        _messages = [...fresh, ..._messages];
        _hasMoreHistory = page['hasMore'] == true;
        _nextBefore = page['nextBefore']?.toString();
        _loadingOlder = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  void _onChatRoomEvent(String eventName, Map<String, dynamic> payload) {
    if (!mounted) return;
    final eventRoomId = (payload['roomId'] ?? '').toString();
    if (eventRoomId.isNotEmpty && eventRoomId != widget.roomId) return;
    final myId = _appProviderRef?.user?.id ?? '';

    switch (eventName) {
      case 'chat:message_updated':
        final updated = payload['message'] is Map
            ? Map<String, dynamic>.from(payload['message'] as Map)
            : null;
        if (updated == null) return;
        final uid = (updated['id'] ?? updated['_id'] ?? '').toString();
        setState(() {
          final idx = _messages.indexWhere((m) => (m['id'] ?? m['_id']).toString() == uid);
          if (idx >= 0) _messages[idx] = updated;
        });
        break;
      case 'chat:pinned_updated':
        final list = (payload['pinnedMessages'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        setState(() => _pinnedMessages = list);
        break;
      case 'chat:streak_updated':
        if (payload['streak'] is Map) {
          setState(() => _streak = Map<String, dynamic>.from(payload['streak'] as Map));
        }
        break;
      case 'chat:theme_updated':
        final tid = (payload['themeId'] ?? '').toString();
        if (tid.isNotEmpty) setState(() => _themeId = tid);
        break;
      case 'chat:typing':
        final sender = (payload['userId'] ?? '').toString();
        if (sender == myId) return;
        final isTyping = payload['isTyping'] == true;
        _typingClearTimer?.cancel();
        if (isTyping) {
          setState(() => _typingPeerName = (payload['fullName'] ?? widget.roomTitle).toString());
          _typingClearTimer = Timer(const Duration(seconds: 4), () {
            if (mounted) setState(() => _typingPeerName = null);
          });
        } else {
          setState(() => _typingPeerName = null);
        }
        break;
      case 'chat:read_receipt':
        final reader = (payload['userId'] ?? '').toString();
        final readAt = (payload['readAt'] ?? '').toString();
        if (reader.isNotEmpty && readAt.isNotEmpty) {
          setState(() => _readReceipts[reader] = readAt);
        }
        break;
    }
  }

  void _onComposerTextChanged(String text) {
    if (widget.localThreadId != null || WatchSyncManager.kIsTesting) return;
    // Throttled typing indicator
    final now = DateTime.now();
    if (_lastTypingEmit == null || now.difference(_lastTypingEmit!).inMilliseconds > 2200) {
      _lastTypingEmit = now;
      ChatService.instance.emitTyping(
        widget.roomId,
        text.trim().isNotEmpty,
        fullName: _appProviderRef?.user?.name,
      );
    }

    // Debounced auto-preview for TikTok / YouTube / Facebook / Instagram URLs
    final match = RegExp(r'https?://[^\s<>")\]]+').firstMatch(text);
    final url = match?.group(0) ?? '';
    if (url.isEmpty) {
      if (_draftLinkPreview != null || _loadingLinkPreview) {
        setState(() {
          _draftLinkPreview = null;
          _loadingLinkPreview = false;
          _lastPreviewedUrl = '';
        });
      }
      return;
    }
    if (url == _lastPreviewedUrl) return;
    _linkPreviewDebounce?.cancel();
    _linkPreviewDebounce = Timer(const Duration(milliseconds: 500), () async {
      if (!mounted) return;
      _lastPreviewedUrl = url;
      setState(() => _loadingLinkPreview = true);
      try {
        final preview = await ChatService.instance.fetchLinkPreview(
          url: url,
          token: _appProviderRef?.authToken,
          userId: _appProviderRef?.user?.id,
        );
        if (!mounted) return;
        setState(() {
          _draftLinkPreview = preview;
          _loadingLinkPreview = false;
        });
      } catch (_) {
        if (mounted) setState(() => _loadingLinkPreview = false);
      }
    });
  }

  Future<void> _jumpToMessage(String messageId) async {
    if (messageId.isEmpty) return;
    final idx = _messages.indexWhere((m) => (m['id'] ?? m['_id']).toString() == messageId);
    if (idx < 0 && !WatchSyncManager.kIsTesting) {
      await _loadRemoteMessages(aroundMessageId: messageId);
    }
    if (!mounted) return;
    setState(() => _highlightedMsgId = messageId);
    final targetIdx = _messages.indexWhere((m) => (m['id'] ?? m['_id']).toString() == messageId);
    if (targetIdx >= 0 && _scrollCtrl.hasClients) {
      final approxOffset = (targetIdx * 82.0).clamp(0.0, _scrollCtrl.position.maxScrollExtent);
      await _scrollCtrl.animateTo(
        approxOffset,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted && _highlightedMsgId == messageId) {
        setState(() => _highlightedMsgId = null);
      }
    });
  }

  Future<void> _handleReact(String msgId, String emoji) async {
    final app = context.read<AppProvider>();
    final myId = app.user?.id ?? 'me';
    if (widget.initialMessages != null || WatchSyncManager.kIsTesting) {
      setState(() {
        final idx = _messages.indexWhere((m) => (m['id'] ?? m['_id']).toString() == msgId);
        if (idx < 0) return;
        final copy = Map<String, dynamic>.from(_messages[idx]);
        final list = List<Map<String, dynamic>>.from(
          ((copy['reactions'] as List?) ?? const [])
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e)),
        );
        final existingIdx = list.indexWhere((r) => r['userId'] == myId && r['emoji'] == emoji);
        if (existingIdx >= 0) {
          list.removeAt(existingIdx);
        } else {
          list.add({'emoji': emoji, 'userId': myId});
        }
        copy['reactions'] = list;
        _messages[idx] = copy;
      });
      return;
    }
    try {
      final updated = await ChatService.instance.toggleReaction(
        roomId: widget.roomId,
        messageId: msgId,
        emoji: emoji,
        token: app.authToken,
        userId: app.user?.id,
      );
      _onChatRoomEvent('chat:message_updated', {'roomId': widget.roomId, 'message': updated});
    } catch (_) {}
  }

  Future<void> _handleTogglePin(String msgId) async {
    final app = context.read<AppProvider>();
    if (widget.initialMessages != null || WatchSyncManager.kIsTesting) {
      setState(() {
        final idx = _messages.indexWhere((m) => (m['id'] ?? m['_id']).toString() == msgId);
        if (idx < 0) return;
        final copy = Map<String, dynamic>.from(_messages[idx]);
        final next = copy['isPinned'] != true;
        copy['isPinned'] = next;
        _messages[idx] = copy;
        if (next) {
          _pinnedMessages.removeWhere((p) => (p['id'] ?? p['_id']).toString() == msgId);
          _pinnedMessages.insert(0, copy);
        } else {
          _pinnedMessages.removeWhere((p) => (p['id'] ?? p['_id']).toString() == msgId);
        }
      });
      return;
    }
    try {
      final res = await ChatService.instance.togglePinMessage(
        roomId: widget.roomId,
        messageId: msgId,
        token: app.authToken,
        userId: app.user?.id,
      );
      if (res['message'] is Map) {
        _onChatRoomEvent('chat:message_updated', {
          'roomId': widget.roomId,
          'message': Map<String, dynamic>.from(res['message'] as Map),
        });
      }
      if (res['pinnedMessages'] is List) {
        _onChatRoomEvent('chat:pinned_updated', {
          'roomId': widget.roomId,
          'pinnedMessages': res['pinnedMessages'],
        });
      }
    } catch (e) {
      if (mounted) TopToast.show(context, message: 'Không thể ghim tin nhắn: $e');
    }
  }

  Future<void> _handleDeleteMessage(String msgId) async {
    final app = context.read<AppProvider>();
    if (widget.initialMessages != null || WatchSyncManager.kIsTesting) {
      setState(() {
        final idx = _messages.indexWhere((m) => (m['id'] ?? m['_id']).toString() == msgId);
        if (idx >= 0) {
          final copy = Map<String, dynamic>.from(_messages[idx]);
          copy['isDeleted'] = true;
          copy['content'] = 'Tin nhắn đã được thu hồi';
          copy['reactions'] = const [];
          _messages[idx] = copy;
        }
      });
      return;
    }
    try {
      final updated = await ChatService.instance.deleteMessage(
        roomId: widget.roomId,
        messageId: msgId,
        token: app.authToken,
        userId: app.user?.id,
      );
      _onChatRoomEvent('chat:message_updated', {'roomId': widget.roomId, 'message': updated});
    } catch (e) {
      if (mounted) TopToast.show(context, message: 'Không thể thu hồi tin nhắn: $e');
    }
  }

  Future<void> _pickAndSendVideo(ImageSource source) async {
    final picked = await _imagePicker.pickVideo(
      source: source,
      maxDuration: const Duration(minutes: 2),
    );
    if (picked == null || !mounted) return;

    final appProvider = context.read<AppProvider>();
    setState(() => _isSending = true);
    try {
      final msg = await ChatService.instance.uploadVideo(
        roomId: widget.roomId,
        filePath: picked.path,
        token: appProvider.authToken,
        userId: appProvider.user?.id,
      );
      _onRealtimeMessage(msg);
      if (mounted) {
        TopToast.show(context, message: '🎬 Đã gửi video tới ${widget.roomTitle}!', icon: Icons.videocam_rounded);
      }
    } catch (e) {
      if (mounted) {
        TopToast.show(context, message: 'Lỗi gửi video: $e', icon: Icons.error_outline_rounded);
      }
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  void _openStreakSheet() {
    final app = context.read<AppProvider>();
    final data = _streak ??
        {
          'currentStreak': 0,
          'longestStreak': 0,
          'totalActiveDays': 0,
          'daysTogether': 1,
          'status': 'INACTIVE',
          'nextMilestone': 3,
          'milestoneLabel': 'Khởi đầu Tia lửa',
          'tierIcon': '🔥',
          'freezesRemaining': 1,
          'activeDaysHistory': const <String>[],
        };
    showChatStreakDetailSheet(
      context,
      roomTitle: widget.roomTitle,
      streak: data,
      onSendSpark: () async {
        _textCtrl.text = '🔥 Giữ lửa chuỗi trò chuyện hôm nay cùng nhau nha!';
        await _sendText();
      },
      onRestoreFreeze: () async {
        if (WatchSyncManager.kIsTesting) return null;
        final res = await ChatService.instance.restoreRoomStreak(
          roomId: widget.roomId,
          token: app.authToken,
          userId: app.user?.id,
        );
        if (res['streak'] is Map && mounted) {
          final next = Map<String, dynamic>.from(res['streak'] as Map);
          setState(() => _streak = next);
          return next;
        }
        return null;
      },
    );
  }

  void _openHistoryVault() {
    final app = context.read<AppProvider>();
    showChatHistoryVaultSheet(
      context,
      roomId: widget.roomId,
      roomTitle: widget.roomTitle,
      currentThemeId: _themeId,
      token: app.authToken,
      userId: app.user?.id,
      onJumpToMessage: _jumpToMessage,
      onSelectTheme: (themeId) async {
        setState(() => _themeId = themeId);
        if (!WatchSyncManager.kIsTesting && widget.localThreadId == null) {
          try {
            await ChatService.instance.updateRoomTheme(
              roomId: widget.roomId,
              themeId: themeId,
              token: app.authToken,
              userId: app.user?.id,
            );
          } catch (_) {}
        }
      },
    );
  }

  void _onRealtimeMessage(Map<String, dynamic> data) {
    if (!mounted) return;
    final incomingRoom = (data['roomId'] ?? '').toString();
    if (incomingRoom != widget.roomId) return;
    final id = (data['id'] ?? data['_id'] ?? '').toString();
    setState(() {
      if (id.isNotEmpty && _messages.any((m) => (m['id'] ?? m['_id']).toString() == id)) {
        return;
      }
      _messages.add(data);
    });
    final myId = _appProviderRef?.user?.id ?? '';
    final senderId = (data['senderId'] ?? '').toString();
    if (senderId.isNotEmpty && senderId != myId) {
      unawaited(_appProviderRef?.markChatRoomAsRead(widget.roomId) ?? Future<void>.value());
    }
    _scrollToBottom();
  }

  void _onFamilyCardUpdated(Map<String, dynamic> data) {
    if (!mounted) return;
    final roomId = (data['roomId'] ?? '').toString();
    if (roomId.isNotEmpty && roomId != widget.roomId) return;
    final updatedMsg = data['message'] is Map
        ? Map<String, dynamic>.from(data['message'] as Map)
        : null;
    if (updatedMsg == null) return;
    final updatedId = (updatedMsg['id'] ?? updatedMsg['_id'] ?? '').toString();
    if (updatedId.isEmpty) return;
    setState(() {
      final idx = _messages.indexWhere((m) => (m['id'] ?? m['_id']).toString() == updatedId);
      if (idx >= 0) {
        _messages[idx] = updatedMsg;
      }
    });
  }

  Future<void> _sendFamilyPulseCard(String emoji, String text) async {
    if (_isSending) return;
    final appProvider = context.read<AppProvider>();
    if (widget.localThreadId != null) {
      await appProvider.sendQuickMessage(widget.localThreadId!, '$emoji $text');
      if (mounted) setState(_loadLocalFallback);
      _scrollToBottom();
      return;
    }
    setState(() => _isSending = true);
    try {
      final msg = await ChatService.instance.sendMessage(
        roomId: widget.roomId,
        messageType: 'SAFETY_CARD',
        content: text,
        metadata: {
          'cardType': 'FAMILY_STATUS_PULSE',
          'emoji': emoji,
          'sentAt': DateTime.now().toIso8601String(),
        },
        token: appProvider.authToken,
        userId: appProvider.user?.id,
      );
      _onRealtimeMessage(msg);
      unawaited(appProvider.refreshUser());
    } catch (e) {
      if (mounted) {
        TopToast.show(context, message: 'Không thể gửi cập nhật bình an: $e', icon: Icons.error_outline_rounded);
      }
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  Future<void> _sendFamilyRollCallCard() async {
    if (_isSending) return;
    final appProvider = context.read<AppProvider>();
    setState(() => _isSending = true);
    try {
      final msg = await ChatService.instance.sendMessage(
        roomId: widget.roomId,
        messageType: 'SAFETY_CARD',
        content: 'Cả nhà ơi điểm danh bình an nào! Chạm 1 nút bên dưới nhé 👋',
        metadata: {
          'cardType': 'FAMILY_ROLLCALL',
          'sentAt': DateTime.now().toIso8601String(),
          'responses': <Map<String, dynamic>>[],
        },
        token: appProvider.authToken,
        userId: appProvider.user?.id,
      );
      _onRealtimeMessage(msg);
    } catch (e) {
      if (mounted) {
        TopToast.show(context, message: 'Không thể gửi thẻ điểm danh: $e', icon: Icons.error_outline_rounded);
      }
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  Future<void> _sendFamilyMedicationCard() async {
    final result = await showFamilyMedicationReminderDialog(context);
    if (result == null || !mounted || _isSending) return;
    final appProvider = context.read<AppProvider>();
    final medName = result['medicationName'] ?? '';
    final dosage = result['dosage'] ?? '';
    final scheduleTime = result['scheduleTime'] ?? '';
    setState(() => _isSending = true);
    try {
      final msg = await ChatService.instance.sendMessage(
        roomId: widget.roomId,
        messageType: 'SAFETY_CARD',
        content: 'Nhắc người thân uống thuốc: $medName${dosage.isNotEmpty ? " ($dosage)" : ""}',
        metadata: {
          'cardType': 'MEDICATION_REMINDER',
          'medicationName': medName,
          'dosage': dosage,
          'scheduleTime': scheduleTime,
          'completed': false,
          'responses': <Map<String, dynamic>>[],
        },
        token: appProvider.authToken,
        userId: appProvider.user?.id,
      );
      _onRealtimeMessage(msg);
    } catch (e) {
      if (mounted) {
        TopToast.show(context, message: 'Không thể gửi thẻ nhắc thuốc: $e', icon: Icons.error_outline_rounded);
      }
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  Future<void> _respondToFamilyCard(String msgId, String action, String label) async {
    if (msgId.isEmpty || _respondingMsgIds.contains(msgId)) return;
    final appProvider = context.read<AppProvider>();
    if (widget.initialMessages != null || WatchSyncManager.kIsTesting) {
      // Local optimistic update in test / offline preview mode
      setState(() {
        final idx = _messages.indexWhere((m) => (m['id'] ?? m['_id']).toString() == msgId);
        if (idx >= 0) {
          final current = Map<String, dynamic>.from(_messages[idx]);
          final meta = current['metadata'] is Map
              ? Map<String, dynamic>.from(current['metadata'] as Map)
              : <String, dynamic>{};
          final prev = meta['responses'] is List ? List<Map<String, dynamic>>.from(
            (meta['responses'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)),
          ) : <Map<String, dynamic>>[];
          final myId = appProvider.user?.id ?? 'me';
          prev.removeWhere((r) => (r['userId'] ?? '').toString() == myId);
          prev.add({
            'userId': myId,
            'userName': appProvider.user?.name ?? 'Bạn',
            'action': action,
            'label': label,
            'respondedAt': DateTime.now().toIso8601String(),
          });
          meta['responses'] = prev;
          if (action == 'MED_TAKEN') meta['completed'] = true;
          if (action == 'WELFARE_CONFIRMED') {
            meta['welfareResolved'] = true;
            meta['resolvedBy'] = appProvider.user?.name ?? 'Bạn';
          }
          current['metadata'] = meta;
          _messages[idx] = current;
        }
      });
      return;
    }

    setState(() => _respondingMsgIds.add(msgId));
    try {
      final res = await ChatService.instance.respondToFamilyCard(
        messageId: msgId,
        action: action,
        label: label,
        token: appProvider.authToken,
        userId: appProvider.user?.id,
      );
      if (!mounted) return;
      if (res['message'] is Map) {
        _onFamilyCardUpdated({
          'roomId': widget.roomId,
          'message': Map<String, dynamic>.from(res['message'] as Map),
        });
      }
      if (res['safetyDeadlineExtended'] == true) {
        unawaited(appProvider.refreshUser());
      }
      TopToast.show(context, message: '✅ Đã phản hồi: $label', icon: Icons.check_circle_rounded);
    } catch (e) {
      if (mounted) {
        TopToast.show(context, message: 'Không thể gửi phản hồi: $e', icon: Icons.error_outline_rounded);
      }
    } finally {
      if (mounted) setState(() => _respondingMsgIds.remove(msgId));
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollCtrl.hasClients) return;
      _scrollCtrl.animateTo(
        _scrollCtrl.position.maxScrollExtent + 120,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _sendText() async {
    final text = _textCtrl.text.trim();
    if (text.isEmpty || _isSending) return;
    final editing = _editingMessage;
    final replying = _replyingTo;
    final linkPreview = _draftLinkPreview;

    _textCtrl.clear();
    setState(() {
      _editingMessage = null;
      _replyingTo = null;
      _draftLinkPreview = null;
      _lastPreviewedUrl = '';
    });

    final appProvider = context.read<AppProvider>();
    if (widget.localThreadId != null) {
      await appProvider.sendQuickMessage(widget.localThreadId!, text);
      if (mounted) setState(_loadLocalFallback);
      _scrollToBottom();
      return;
    }

    // Chế độ chỉnh sửa tin nhắn cũ
    if (editing != null) {
      final editId = (editing['id'] ?? editing['_id'] ?? '').toString();
      setState(() => _isSending = true);
      try {
        final updated = await ChatService.instance.editMessage(
          roomId: widget.roomId,
          messageId: editId,
          content: text,
          token: appProvider.authToken,
          userId: appProvider.user?.id,
        );
        _onChatRoomEvent('chat:message_updated', {'roomId': widget.roomId, 'message': updated});
      } catch (e) {
        if (mounted) TopToast.show(context, message: 'Không thể sửa tin nhắn: $e');
      } finally {
        if (mounted) setState(() => _isSending = false);
      }
      return;
    }

    setState(() => _isSending = true);
    try {
      ChatService.instance.emitTyping(widget.roomId, false);
      final replyId = replying != null ? (replying['id'] ?? replying['_id'] ?? '').toString() : null;
      final isVideoShare = linkPreview != null &&
          (linkPreview['isVideo'] == true ||
              ['TIKTOK', 'YOUTUBE', 'YOUTUBE_SHORTS', 'FACEBOOK', 'INSTAGRAM']
                  .contains((linkPreview['platform'] ?? '').toString().toUpperCase()));

      final msg = isVideoShare
          ? await ChatService.instance.sendMessage(
              roomId: widget.roomId,
              messageType: 'EXTERNAL_VIDEO',
              content: (linkPreview['url'] ?? text).toString(),
              replyToMessageId: replyId,
              metadata: {
                'url': (linkPreview['url'] ?? text).toString(),
                'title': (linkPreview['title'] ?? text).toString(),
                'imageUrl': (linkPreview['imageUrl'] ?? '').toString(),
                'siteName': (linkPreview['siteName'] ?? 'Video chia sẻ').toString(),
                'authorName': (linkPreview['authorName'] ?? '').toString(),
                'platform': (linkPreview['platform'] ?? 'LINK').toString(),
                'aspectRatio': (linkPreview['aspectRatio'] ?? '16:9').toString(),
                if (text != (linkPreview['url'] ?? '').toString())
                  'caption': text.replaceAll((linkPreview['url'] ?? '').toString(), '').trim(),
              },
              token: appProvider.authToken,
              userId: appProvider.user?.id,
            )
          : await ChatService.instance.sendMessage(
              roomId: widget.roomId,
              messageType: 'TEXT',
              content: text,
              replyToMessageId: replyId,
              token: appProvider.authToken,
              userId: appProvider.user?.id,
            );
      _onRealtimeMessage(msg);
    } on FriendshipRequiredException catch (e) {
      if (mounted) {
        setState(() {
          _isFriend = false;
          _relationStatus = e.relationStatus;
          _isReadOnly = true;
          _friendConnectionId = e.connectionId ?? _friendConnectionId;
        });
        TopToast.show(context, message: e.message, icon: Icons.person_add_alt_1_rounded);
      }
    } catch (e) {
      if (mounted) {
        TopToast.show(context, message: 'Gửi tin nhắn thất bại: $e', icon: Icons.error_outline_rounded);
      }
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  Future<void> _pickAndSendImage(ImageSource source) async {
    final photo = await _imagePicker.pickImage(
      source: source,
      imageQuality: 75,
      maxWidth: 1280,
    );
    if (photo == null || !mounted) return;

    final appProvider = context.read<AppProvider>();
    setState(() => _isSending = true);
    try {
      final msg = await ChatService.instance.uploadImage(
        roomId: widget.roomId,
        filePath: photo.path,
        token: appProvider.authToken,
        userId: appProvider.user?.id,
      );
      _onRealtimeMessage(msg);
      if (mounted) {
        TopToast.show(context, message: '📷 Đã gửi ảnh tới ${widget.roomTitle}!', icon: Icons.image_rounded);
      }
    } catch (e) {
      if (mounted) {
        TopToast.show(context, message: 'Lỗi gửi ảnh: $e', icon: Icons.error_outline_rounded);
      }
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  Future<void> _toggleVoiceRecording() async {
    if (_isRecording) {
      _recordTimer?.cancel();
      final duration = _recordSeconds;
      setState(() {
        _isRecording = false;
        _recordSeconds = 0;
      });
      final recorded = await _audioNoteService.stop();
      if (recorded == null || !mounted) return;
      final appProvider = context.read<AppProvider>();
      setState(() => _isSending = true);
      try {
        final msg = await ChatService.instance.uploadVoice(
          roomId: widget.roomId,
          filePath: recorded.path,
          durationSeconds: recorded.durationSeconds > 0 ? recorded.durationSeconds : (duration > 0 ? duration : 1),
          token: appProvider.authToken,
          userId: appProvider.user?.id,
        );
        _onRealtimeMessage(msg);
      } catch (e) {
        if (mounted) {
          TopToast.show(context, message: 'Lỗi gửi tin nhắn thoại: $e', icon: Icons.mic_off_rounded);
        }
      } finally {
        if (mounted) setState(() => _isSending = false);
      }
      return;
    }

    final started = await _audioNoteService.start();
    if (!started) {
      if (mounted) {
        TopToast.show(context, message: 'Vui lòng cấp quyền Micro để ghi âm!', icon: Icons.mic_off_rounded);
      }
      return;
    }
    HapticFeedback.mediumImpact();
    setState(() {
      _isRecording = true;
      _recordSeconds = 0;
    });
    _recordTimer?.cancel();
    _recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _isRecording) {
        setState(() => _recordSeconds += 1);
      }
    });
  }

  Future<void> _sendSafetyCard(String cardType) async {
    final appProvider = context.read<AppProvider>();
    double? lat = appProvider.user?.lastKnownLocation?.lat;
    double? lng = appProvider.user?.lastKnownLocation?.lng;
    int? battery = int.tryParse(WatchSyncManager.instance.lastPacket?.payload['battery']?.toString() ?? '');
    int? hr = WatchSyncManager.instance.isConnected && WatchSyncManager.instance.heartRate > 0
        ? WatchSyncManager.instance.heartRate
        : null;

    if (!WatchSyncManager.kIsTesting) {
      try {
        const ch = MethodChannel('com.example.safesolo/watch_native');
        final b = await ch.invokeMethod<dynamic>('getBatteryLevel');
        final parsed = int.tryParse(b?.toString() ?? '');
        if (parsed != null && parsed >= 0 && parsed <= 100) battery = parsed;
      } catch (_) {}

      if (cardType == 'LOCATION') {
        try {
          final pos = await Geolocator.getLastKnownPosition();
          if (pos != null) {
            lat = pos.latitude;
            lng = pos.longitude;
          }
        } catch (_) {}
      }
    }

    final contentText = cardType == 'SAFE_CHECKIN'
        ? 'Tôi đang bình an & đã xác nhận check-in cùng SafeSolo ✅'
        : 'Vị trí & trạng thái an toàn hiện tại của tôi 📍';

    setState(() => _isSending = true);
    try {
      final msg = await ChatService.instance.sendMessage(
        roomId: widget.roomId,
        messageType: 'SAFETY_CARD',
        content: contentText,
        metadata: {
          'cardType': cardType,
          if (lat != null) 'lat': lat,
          if (lng != null) 'lng': lng,
          if (battery != null) 'batteryLevel': battery,
          if (hr != null) 'heartRateBpm': hr,
        },
        token: appProvider.authToken,
        userId: appProvider.user?.id,
      );
      _onRealtimeMessage(msg);
      if (cardType == 'SAFE_CHECKIN') {
        unawaited(appProvider.refreshUser());
      }
    } catch (e) {
      if (mounted) {
        TopToast.show(context, message: 'Không thể gửi thẻ an toàn: $e', icon: Icons.error_outline_rounded);
      }
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  void _openSafetyAttachmentSheet() {
    showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(999)),
              ),
              const SizedBox(height: 12),
              Text('Gửi ảnh & Thẻ An Toàn SafeSolo', style: AppTextStyles.title),
              const SizedBox(height: 10),
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFF10B981),
                  child: Icon(Icons.my_location_rounded, color: Colors.white),
                ),
                title: const Text('Gửi Vị trí GPS & % Pin hiện tại', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('Người thân chạm 1 lần để mở Google Maps chỉ đường'),
                onTap: () {
                  Navigator.pop(ctx);
                  _sendSafetyCard('LOCATION');
                },
              ),
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFF059669),
                  child: Icon(Icons.verified_user_rounded, color: Colors.white),
                ),
                title: const Text('Gửi Thẻ Check-in Bình An', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('Xác nhận bình an & tự động gia hạn đồng hồ Dead-Man'),
                onTap: () {
                  Navigator.pop(ctx);
                  _sendSafetyCard('SAFE_CHECKIN');
                },
              ),
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFF4F46E5),
                  child: Icon(Icons.waving_hand_rounded, color: Colors.white),
                ),
                title: const Text('Điểm danh Gia đình (Roll-Call)', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('Gửi thẻ điểm danh để mọi người chạm 1 nút báo bình an'),
                onTap: () {
                  Navigator.pop(ctx);
                  _sendFamilyRollCallCard();
                },
              ),
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFF0D9488),
                  child: Icon(Icons.medication_rounded, color: Colors.white),
                ),
                title: const Text('Nhắc người thân uống thuốc', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('Gửi thẻ thuốc có nút xác nhận "Đã uống xong"'),
                onTap: () {
                  Navigator.pop(ctx);
                  _sendFamilyMedicationCard();
                },
              ),
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFF3B82F6),
                  child: Icon(Icons.camera_alt_rounded, color: Colors.white),
                ),
                title: const Text('Chụp ảnh gửi ngay', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('Chụp trực tiếp từ camera gửi sang máy kia'),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickAndSendImage(ImageSource.camera);
                },
              ),
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFF8B5CF6),
                  child: Icon(Icons.photo_library_rounded, color: Colors.white),
                ),
                title: const Text('Chọn ảnh từ Thư viện', style: TextStyle(fontWeight: FontWeight.w700)),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickAndSendImage(ImageSource.gallery);
                },
              ),
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFFEC4899),
                  child: Icon(Icons.video_library_rounded, color: Colors.white),
                ),
                title: const Text('Gửi Video từ Thư viện (tối đa 30MB)', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('Phát video trực tiếp trong khung chat'),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickAndSendVideo(ImageSource.gallery);
                },
              ),
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFFF97316),
                  child: Icon(Icons.videocam_rounded, color: Colors.white),
                ),
                title: const Text('Quay Video ngắn gửi ngay', style: TextStyle(fontWeight: FontWeight.w700)),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickAndSendVideo(ImageSource.camera);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _toggleAudioPlayback(String msgId, String rawContent) async {
    if (_playingMsgId == msgId) {
      await _audioPlayer.stop();
      setState(() => _playingMsgId = null);
      return;
    }
    try {
      await _audioPlayer.stop();
      if (rawContent.startsWith('/') && File(rawContent).existsSync()) {
        await _audioPlayer.play(DeviceFileSource(rawContent));
      } else {
        final resolvedUrl = AppConstants.resolveMediaUrl(rawContent);
        await _audioPlayer.play(UrlSource(resolvedUrl));
      }
      setState(() => _playingMsgId = msgId);
    } catch (e) {
      if (mounted) {
        TopToast.show(context, message: 'Không thể phát âm thanh: $e', icon: Icons.volume_off_rounded);
      }
    }
  }

  void _openFullscreenPhoto(String url) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            title: Text(widget.roomTitle),
          ),
          body: Center(
            child: InteractiveViewer(
              minScale: 0.8,
              maxScale: 4.0,
              child: Image.network(
                url,
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_rounded, color: Colors.white54, size: 64),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _startCall(SafeCallType type) {
    final me = context.read<AppProvider>().user;
    final peerId = widget.peerId;
    if (me == null || peerId == null || peerId.isEmpty) {
      TopToast.show(
        context,
        message: 'Chọn hội thoại 1-1 với người thân để bắt đầu gọi!',
        icon: Icons.call_rounded,
      );
      return;
    }
    SafeCallService.instance.startOutgoingCall(
      callerId: me.id,
      callerName: me.name,
      callerPhone: me.phoneNumber,
      calleeId: peerId,
      calleeName: widget.roomTitle,
      calleePhone: widget.peerPhone,
      roomId: widget.roomId,
      type: type,
      bypassFriendship: me.isAdmin || widget.isAdminDirect,
      context: context,
    );
  }

  bool get _canCommunicateInDirectRoom {
    if (widget.roomType != 'DIRECT') return !_isReadOnly;
    return (_isFriend || widget.isAdminDirect) && !_isReadOnly;
  }

  Future<void> _handleAddOrAcceptFriend() async {
    final peerId = widget.peerId;
    if (peerId == null || peerId.isEmpty || _sendingFriendAction) return;
    setState(() => _sendingFriendAction = true);
    try {
      if (_relationStatus == 'PENDING_INCOMING' &&
          _friendConnectionId != null &&
          _friendConnectionId!.isNotEmpty) {
        await FriendService.instance.respondToRequest(
          connectionId: _friendConnectionId!,
          action: 'ACCEPT',
        );
        if (mounted) {
          setState(() {
            _isFriend = true;
            _relationStatus = 'ACCEPTED';
            _isReadOnly = false;
          });
          TopToast.show(context, message: '✅ Đã kết bạn với ${widget.roomTitle}! Bạn có thể nhắn tin & gọi ngay.');
        }
      } else {
        final res = await FriendService.instance.sendFriendRequest(targetUserId: peerId);
        final accepted = res['autoAccepted'] == true;
        if (mounted) {
          setState(() {
            _isFriend = accepted;
            _relationStatus = accepted ? 'ACCEPTED' : 'PENDING_OUTGOING';
            _isReadOnly = !accepted;
          });
          TopToast.show(
            context,
            message: accepted
                ? '✅ Đã kết bạn với ${widget.roomTitle}!'
                : '🤝 Đã gửi lời mời kết bạn tới ${widget.roomTitle}!',
          );
        }
      }
    } catch (e) {
      if (mounted) {
        TopToast.show(context, message: 'Không thể kết bạn: $e', icon: Icons.error_outline_rounded);
      }
    } finally {
      if (mounted) setState(() => _sendingFriendAction = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rawProviderUid = (context.watch<AppProvider>().user?.id ?? '').trim();
    final myUserId = rawProviderUid.isNotEmpty
        ? rawProviderUid
        : (ChatService.instance.userId ?? '').trim();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textPrimary = AppTheme.textPrimary(context);
    final textSecondary = AppTheme.textSecondary(context);
    final isIncident = widget.roomType == 'INCIDENT';
    final canCallPeer = !isIncident && widget.peerId != null && widget.peerId!.isNotEmpty && _canCommunicateInDirectRoom;
    final themePalette = ChatRoomThemePalette.byId(_themeId);

    // Tìm tin nhắn mới nhất của chính mình để gắn ReadReceiptFooter
    int lastOwnIdx = -1;
    for (int i = _messages.length - 1; i >= 0; i--) {
      final sid = (_messages[i]['senderId'] ?? '').toString().trim();
      final mine = myUserId.isNotEmpty ? sid == myUserId : sid == 'me';
      if (mine && (_messages[i]['messageType'] ?? '') != 'SYSTEM') {
        lastOwnIdx = i;
        break;
      }
    }
    String? peerReadAtIso;
    if (lastOwnIdx >= 0) {
      final lastMsgTime = DateTime.tryParse((_messages[lastOwnIdx]['createdAt'] ?? '').toString());
      for (final entry in _readReceipts.entries) {
        if (entry.key == myUserId) continue;
        final readDt = DateTime.tryParse(entry.value);
        if (readDt != null && (lastMsgTime == null || !readDt.isBefore(lastMsgTime))) {
          peerReadAtIso = entry.value;
          break;
        }
      }
    }

    return Scaffold(
      backgroundColor: isDark ? AppDarkColors.background : AppColors.background,
      appBar: AppBar(
        backgroundColor: isDark ? AppDarkColors.surface : Colors.white,
        foregroundColor: textPrimary,
        iconTheme: IconThemeData(color: textPrimary),
        elevation: 0.5,
        titleSpacing: 0,
        title: InkWell(
          onTap: _openStreakSheet,
          borderRadius: BorderRadius.circular(12),
          child: Row(
            children: [
              CircleAvatar(
                radius: 17,
                backgroundColor: (widget.isFamilyRoom || widget.roomType == 'GROUP')
                    ? const Color(0xFF059669).withValues(alpha: 0.16)
                    : (isDark ? AppDarkColors.primarySoft : AppColors.primarySoft),
                child: (widget.isFamilyRoom || widget.roomType == 'GROUP')
                    ? const Icon(Icons.family_restroom_rounded, color: Color(0xFF059669), size: 19)
                    : Text(
                        widget.roomTitle.trim().isNotEmpty ? widget.roomTitle.trim()[0].toUpperCase() : 'S',
                        style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w800),
                      ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            widget.roomTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.title.copyWith(fontSize: 15, color: textPrimary),
                          ),
                        ),
                        if (_streak != null) ...[
                          const SizedBox(width: 5),
                          ChatStreakBadge(
                            key: const Key('chat_header_streak_badge'),
                            streak: _streak,
                            compact: true,
                            onTap: _openStreakSheet,
                          ),
                        ],
                      ],
                    ),
                    Text(
                      widget.roomType == 'GROUP'
                          ? (widget.memberCount > 0 || widget.participants.isNotEmpty
                              ? '${widget.memberCount > 0 ? widget.memberCount : widget.participants.length} thành viên · ${widget.onlineCount} online'
                              : 'Nhóm Gia đình SafeSolo · Mã hóa')
                          : widget.roomType == 'DIRECT' && !_isFriend && !widget.isAdminDirect
                              ? '🔒 Chưa kết bạn · Chỉ xem'
                              : widget.isAdminDirect && widget.roomType == 'DIRECT'
                                  ? (widget.peerOnline
                                      ? '● Đang hoạt động · Quản trị viên'
                                      : '🛡️ Quản trị viên · Liên hệ trực tiếp')
                                  : widget.peerOnline
                                      ? '● Đang hoạt động'
                                      : 'SafeSolo Messenger · Mã hóa',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: widget.roomType == 'DIRECT' && !_isFriend && !widget.isAdminDirect
                            ? const Color(0xFFD97706)
                            : (widget.peerOnline ||
                                    widget.isAdminDirect ||
                                    (widget.roomType == 'GROUP' && widget.onlineCount > 0))
                                ? const Color(0xFF16A34A)
                                : textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          IconButton(
            key: const Key('chat_open_history_vault_btn'),
            tooltip: 'Tìm kiếm, Lịch sử & Chủ đề',
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            padding: EdgeInsets.zero,
            icon: Icon(Icons.manage_search_rounded, color: themePalette.accentColor, size: 22),
            onPressed: _openHistoryVault,
          ),
          if (widget.roomType == 'GROUP' || widget.isFamilyRoom) ...[
            IconButton(
              key: const Key('chat_family_rollcall_btn'),
              tooltip: 'Điểm danh cả nhà',
              icon: const Icon(Icons.waving_hand_rounded, color: Color(0xFF4F46E5)),
              onPressed: _isSending ? null : _sendFamilyRollCallCard,
            ),
            IconButton(
              key: const Key('chat_family_members_btn'),
              tooltip: 'Thành viên gia đình',
              icon: const Icon(Icons.groups_rounded, color: Color(0xFF059669)),
              onPressed: () => showFamilyMembersSheet(
                context,
                participants: widget.participants,
                onCallVoice: (m) {
                  final me = context.read<AppProvider>().user;
                  final id = (m['id'] ?? '').toString();
                  if (me == null || id.isEmpty) return;
                  SafeCallService.instance.startOutgoingCall(
                    callerId: me.id,
                    callerName: me.name,
                    callerPhone: me.phoneNumber,
                    calleeId: id,
                    calleeName: (m['fullName'] ?? 'Người thân').toString(),
                    type: SafeCallType.voice,
                    context: context,
                  );
                },
                onCallVideo: (m) {
                  final me = context.read<AppProvider>().user;
                  final id = (m['id'] ?? '').toString();
                  if (me == null || id.isEmpty) return;
                  SafeCallService.instance.startOutgoingCall(
                    callerId: me.id,
                    callerName: me.name,
                    callerPhone: me.phoneNumber,
                    calleeId: id,
                    calleeName: (m['fullName'] ?? 'Người thân').toString(),
                    type: SafeCallType.video,
                    context: context,
                  );
                },
                onDirectMessage: (m) async {
                  final id = (m['id'] ?? '').toString();
                  final name = (m['fullName'] ?? 'Người thân').toString();
                  if (id.isEmpty) return;
                  final appProvider = context.read<AppProvider>();
                  try {
                    final room = await ChatService.instance.getOrCreateDirectRoom(
                      token: appProvider.authToken,
                      userId: appProvider.user?.id,
                      targetUserId: id,
                    );
                    if (!context.mounted) return;
                    final rid = (room['id'] ?? room['_id'] ?? '').toString();
                    if (rid.isEmpty) return;
                    await Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => RealChatRoomScreen(
                          roomId: rid,
                          roomTitle: name,
                          roomType: 'DIRECT',
                          peerId: id,
                          peerOnline: m['isOnline'] == true,
                          isFamilyContact: true,
                        ),
                      ),
                    );
                  } catch (e) {
                    if (context.mounted) {
                      TopToast.show(context, message: 'Không thể mở chat 1-1: $e', icon: Icons.error_outline_rounded);
                    }
                  }
                },
              ),
            ),
          ],
          if (canCallPeer) ...[
            IconButton(
              key: const Key('chat_safety_ping_btn'),
              tooltip: 'Hỏi thăm nhanh (Bạn ổn không?)',
              icon: const Icon(Icons.waving_hand_rounded, color: Color(0xFFD97706)),
              onPressed: () async {
                final me = context.read<AppProvider>().user;
                if (me == null) return;
                try {
                  await FriendService.instance.sendSafetyPing(
                    targetUserId: widget.peerId!,
                    fromUserId: me.id,
                    fromName: me.name,
                    fromPhone: me.phoneNumber,
                    message: 'Bạn đang ổn chứ? Chạm 1 lần báo bình an nhé! 💚',
                  );
                  if (!context.mounted) return;
                  TopToast.show(
                    context,
                    message: '👋 Đã gửi thẻ hỏi thăm 1 chạm tới ${widget.roomTitle}!',
                    icon: Icons.waving_hand_rounded,
                  );
                } catch (e) {
                  if (!context.mounted) return;
                  TopToast.show(context, message: 'Không thể gửi hỏi thăm: $e', icon: Icons.error_outline_rounded);
                }
              },
            ),
            IconButton(
              key: const Key('chat_voice_call_btn'),
              tooltip: 'Gọi thoại 2 chiều',
              icon: const Icon(Icons.call_rounded, color: AppColors.primary),
              onPressed: () => _startCall(SafeCallType.voice),
            ),
            IconButton(
              key: const Key('chat_video_call_btn'),
              tooltip: 'Gọi Video 2 chiều',
              icon: const Icon(Icons.videocam_rounded, color: Color(0xFF3B82F6)),
              onPressed: () => _startCall(SafeCallType.video),
            ),
          ],
        ],
      ),
      body: Container(
        decoration: BoxDecoration(
          gradient: themePalette.backgroundGradient(isDark),
        ),
        child: Column(
          children: [
            // Thanh tin nhắn đã ghim (Nhóm 50)
            PinnedMessagesBanner(
              pinnedMessages: _pinnedMessages,
              onJumpToMessage: _jumpToMessage,
              onUnpin: (mid) => _handleTogglePin(mid),
            ),

            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _messages.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'Hãy gửi lời chào, video hoặc chia sẻ bình an để bắt đầu chuỗi ngày cùng ${widget.roomTitle}!',
                                  textAlign: TextAlign.center,
                                  style: AppTextStyles.body.copyWith(color: textSecondary),
                                ),
                                const SizedBox(height: 12),
                                OutlinedButton.icon(
                                  onPressed: _openStreakSheet,
                                  icon: const Icon(Icons.local_fire_department_rounded, color: Color(0xFFEA580C), size: 18),
                                  label: const Text('Xem Chuỗi ngày & Kỷ niệm'),
                                ),
                              ],
                            ),
                          ),
                        )
                      : ListView.builder(
                          controller: _scrollCtrl,
                          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                          itemCount: _messages.length + (_hasMoreHistory ? 1 : 0) + (_typingPeerName != null ? 1 : 0),
                          itemBuilder: (_, rawIdx) {
                            var idx = rawIdx;
                            if (_hasMoreHistory) {
                              if (idx == 0) {
                                return Center(
                                  child: Padding(
                                    padding: const EdgeInsets.only(bottom: 10),
                                    child: OutlinedButton.icon(
                                      key: const Key('chat_load_older_btn'),
                                      onPressed: _loadingOlder ? null : _loadOlderMessages,
                                      icon: _loadingOlder
                                          ? const SizedBox(
                                              width: 14,
                                              height: 14,
                                              child: CircularProgressIndicator(strokeWidth: 2),
                                            )
                                          : const Icon(Icons.history_rounded, size: 16),
                                      label: Text(
                                        _loadingOlder ? 'Đang tải lịch sử...' : 'Tải thêm tin nhắn cũ hơn',
                                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                                      ),
                                    ),
                                  ),
                                );
                              }
                              idx -= 1;
                            }

                            if (_typingPeerName != null && idx == _messages.length) {
                              return TypingIndicatorBubble(typingName: _typingPeerName!);
                            }

                            final msg = _messages[idx];
                            final senderId = (msg['senderId'] ?? '').toString().trim();
                            final isMine = myUserId.isNotEmpty
                                ? senderId == myUserId
                                : senderId == 'me';
                            final msgDt = DateTime.tryParse((msg['createdAt'] ?? '').toString());
                            String? dateHeader;
                            if (msgDt != null) {
                              final curLabel = formatChatDateHeader(msgDt);
                              if (idx == 0) {
                                dateHeader = curLabel;
                              } else {
                                final prevDt = DateTime.tryParse((_messages[idx - 1]['createdAt'] ?? '').toString());
                                if (prevDt == null || formatChatDateHeader(prevDt) != curLabel) {
                                  dateHeader = curLabel;
                                }
                              }
                            }

                            final showReadReceipt = idx == lastOwnIdx && isMine;
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (dateHeader != null)
                                  DateDividerPill(
                                    label: dateHeader,
                                    onTap: _openHistoryVault,
                                  ),
                                _buildMessageBubble(msg, isMine, themePalette: themePalette),
                                if (showReadReceipt)
                                  Align(
                                    alignment: Alignment.centerRight,
                                    child: ReadReceiptFooter(
                                      isRead: peerReadAtIso != null,
                                      readAtIso: peerReadAtIso,
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
            ),

          // Recording Banner
          if (_isRecording)
            Container(
              color: AppColors.destructive.withValues(alpha: 0.1),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  const Icon(Icons.fiber_manual_record_rounded, color: AppColors.destructive, size: 16),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Đang ghi âm giọng nói... 00:${_recordSeconds.toString().padLeft(2, '0')} (Chạm nút Mic để gửi)',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: AppColors.destructive, fontWeight: FontWeight.w700, fontSize: 12.5),
                    ),
                  ),
                ],
              ),
            ),

          // Thanh trả lời trích dẫn / chỉnh sửa tin nhắn & xem trước link video (Nhóm 50)
          if (_replyingTo != null || _editingMessage != null)
            Container(
              key: const Key('chat_reply_edit_bar'),
              margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: isDark ? AppDarkColors.surfaceElevated : Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border(
                  left: BorderSide(color: themePalette.accentColor, width: 3.5),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _editingMessage != null
                              ? 'Đang chỉnh sửa tin nhắn'
                              : 'Đang trả lời ${_replyingTo?['senderName'] ?? 'Người thân'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: themePalette.accentColor,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          (_editingMessage?['content'] ?? _replyingTo?['content'] ?? '').toString(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: textSecondary, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                    onPressed: () => setState(() {
                      _replyingTo = null;
                      _editingMessage = null;
                    }),
                    icon: Icon(Icons.close_rounded, size: 17, color: textSecondary),
                  ),
                ],
              ),
            ),

          if (_draftLinkPreview != null || _loadingLinkPreview)
            LinkPreviewDraftBar(
              preview: _draftLinkPreview,
              loading: _loadingLinkPreview,
              onDismiss: () => setState(() {
                _draftLinkPreview = null;
                _loadingLinkPreview = false;
              }),
            ),

          // Thanh tương tác gia đình 1 chạm (trong Nhóm Gia đình hoặc chat với Người bảo hộ)
          if (_isFamilyContext && _canCommunicateInDirectRoom)
            FamilyQuickActionBar(
              disabled: _isSending,
              onQuickPulse: _sendFamilyPulseCard,
              onRollCall: _sendFamilyRollCallCard,
              onMedReminder: _sendFamilyMedicationCard,
              onShareLocation: () => _sendSafetyCard('LOCATION'),
            ),

          // Composer Bar hoặc Khóa yêu cầu kết bạn
          SafeArea(
            top: false,
            child: !_canCommunicateInDirectRoom
                ? Container(
                    key: const Key('chat_friendship_required_banner'),
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                    decoration: BoxDecoration(
                      color: isDark ? AppDarkColors.surfaceElevated : Colors.white,
                      border: Border(
                        top: BorderSide(color: isDark ? AppDarkColors.border : AppColors.border),
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Icon(
                              _relationStatus == 'BLOCKED' ? Icons.block_rounded : Icons.person_add_alt_1_rounded,
                              color: _relationStatus == 'BLOCKED' ? AppColors.destructive : const Color(0xFFD97706),
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _relationStatus == 'BLOCKED'
                                    ? 'Kết nối này đang bị chặn — không thể nhắn tin hoặc gọi điện.'
                                    : _relationStatus == 'PENDING_OUTGOING'
                                        ? 'Đã gửi lời mời kết bạn cho ${widget.roomTitle}. Đợi chấp nhận để nhắn tin & gọi điện.'
                                        : _relationStatus == 'PENDING_INCOMING'
                                            ? '${widget.roomTitle} đã gửi lời mời kết bạn. Chấp nhận để mở khóa nhắn tin & gọi điện.'
                                            : 'Hai bạn chưa kết bạn trên SafeSolo. Hãy kết bạn trước khi nhắn tin và gọi điện.',
                                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: textPrimary),
                              ),
                            ),
                          ],
                        ),
                        if (_relationStatus != 'BLOCKED' &&
                            _relationStatus != 'PENDING_OUTGOING' &&
                            widget.peerId != null &&
                            widget.peerId!.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              key: const Key('chat_send_friend_request_btn'),
                              onPressed: _sendingFriendAction ? null : _handleAddOrAcceptFriend,
                              icon: _sendingFriendAction
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                    )
                                  : Icon(
                                      _relationStatus == 'PENDING_INCOMING'
                                          ? Icons.check_rounded
                                          : Icons.person_add_rounded,
                                      size: 18,
                                    ),
                              label: Text(
                                _relationStatus == 'PENDING_INCOMING'
                                    ? 'Chấp nhận kết bạn ngay'
                                    : 'Gửi lời mời kết bạn',
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  )
                : Container(
                    padding: const EdgeInsets.fromLTRB(8, 8, 10, 10),
                    decoration: BoxDecoration(
                      color: isDark ? AppDarkColors.surface : Colors.white,
                      border: Border(
                        top: BorderSide(
                          color: (isDark ? AppDarkColors.border : AppColors.border).withValues(alpha: 0.7),
                        ),
                      ),
                    ),
                    child: Row(
                      children: [
                        IconButton(
                          key: const Key('chat_safety_attach_btn'),
                          tooltip: 'Gửi vị trí / Check-in / Ảnh',
                          icon: const Icon(Icons.add_circle_rounded, color: AppColors.primary, size: 26),
                          onPressed: _isSending ? null : _openSafetyAttachmentSheet,
                        ),
                        IconButton(
                          key: const Key('chat_gallery_btn'),
                          tooltip: 'Gửi ảnh',
                          icon: Icon(Icons.image_outlined, color: textSecondary, size: 23),
                          onPressed: _isSending ? null : () => _pickAndSendImage(ImageSource.gallery),
                        ),
                        Expanded(
                          child: TextField(
                            key: const Key('chat_composer_input'),
                            controller: _textCtrl,
                            style: TextStyle(color: textPrimary),
                            minLines: 1,
                            maxLines: 4,
                            onChanged: _onComposerTextChanged,
                            decoration: InputDecoration(
                              hintText: _editingMessage != null
                                  ? 'Chỉnh sửa tin nhắn...'
                                  : 'Nhắn tin hoặc dán link video...',
                              filled: true,
                              fillColor: isDark ? AppDarkColors.input : const Color(0xFFF1F5F9),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(22),
                                borderSide: BorderSide.none,
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(22),
                                borderSide: BorderSide.none,
                              ),
                            ),
                            onSubmitted: (_) => _sendText(),
                          ),
                        ),
                        const SizedBox(width: 4),
                        IconButton(
                          key: const Key('chat_voice_btn'),
                          tooltip: _isRecording ? 'Dừng & gửi voice' : 'Ghi âm voice',
                          icon: Icon(
                            _isRecording ? Icons.stop_circle_rounded : Icons.mic_rounded,
                            color: _isRecording ? AppColors.destructive : textSecondary,
                            size: 24,
                          ),
                          onPressed: _isSending ? null : _toggleVoiceRecording,
                        ),
                        CircleAvatar(
                          radius: 20,
                          backgroundColor: AppColors.primary,
                          child: IconButton(
                            key: const Key('chat_send_btn'),
                            icon: _isSending
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                  )
                                : const Icon(Icons.send_rounded, color: Colors.white, size: 18),
                            onPressed: _isSending ? null : _sendText,
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
        ),
      ),
    );
  }

  Widget _buildMessageBubble(
    Map<String, dynamic> msg,
    bool isMine, {
    ChatRoomThemePalette? themePalette,
  }) {
    final palette = themePalette ?? ChatRoomThemePalette.byId(_themeId);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final type = (msg['messageType'] ?? 'TEXT').toString().toUpperCase();
    final content = (msg['content'] ?? '').toString();
    final msgId = (msg['id'] ?? msg['_id'] ?? '${msg.hashCode}').toString();
    final meta = msg['metadata'] is Map ? Map<String, dynamic>.from(msg['metadata'] as Map) : <String, dynamic>{};
    final isDeleted = msg['isDeleted'] == true;
    final isEdited = msg['editedAt'] != null && msg['editedAt'].toString().isNotEmpty;
    final isPinned = msg['isPinned'] == true;
    final isHighlighted = _highlightedMsgId != null && _highlightedMsgId == msgId;
    final reactions = msg['reactions'] is List ? msg['reactions'] as List : const [];
    final replySnapshot = meta['replySnapshot'] is Map
        ? Map<String, dynamic>.from(meta['replySnapshot'] as Map)
        : null;
    final msgDt = DateTime.tryParse((msg['createdAt'] ?? '').toString());
    final clockText = msgDt != null ? formatChatClockTime(msgDt) : '';

    if (type == 'CALL_LOG') {
      return _buildCallLogBubble(content, meta);
    }

    if (type == 'SYSTEM') {
      return Center(
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            content,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569),
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      );
    }

    final align = isMine ? CrossAxisAlignment.end : CrossAxisAlignment.start;
    final bubbleColor = isMine
        ? palette.myBubbleColor(isDark)
        : (isDark ? AppDarkColors.surfaceElevated : Colors.white);
    final textColor = isMine ? Colors.white : AppTheme.textPrimary(context);
    final rawUid = (context.read<AppProvider>().user?.id ?? '').trim();
    final fallbackChatUid = (ChatService.instance.userId ?? '').trim();
    final myUserId = rawUid.isNotEmpty
        ? rawUid
        : (fallbackChatUid.isNotEmpty ? fallbackChatUid : 'me');

    Widget body;
    if (isDeleted) {
      body = Container(
        constraints: const BoxConstraints(maxWidth: 250),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
        decoration: BoxDecoration(
          color: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: isDark ? AppDarkColors.border : AppColors.border),
        ),
        child: Text(
          'Tin nhắn đã được thu hồi',
          style: TextStyle(
            color: AppTheme.textSecondary(context),
            fontSize: 12.5,
            fontStyle: FontStyle.italic,
          ),
        ),
      );
    } else {
      switch (type) {
      case 'VIDEO':
        body = InlineChatVideoBubble(
          msgId: msgId,
          videoUrl: content,
          caption: (meta['caption'] ?? '').toString(),
          durationSec: (meta['durationSeconds'] as num?)?.toInt() ?? 0,
          isMine: isMine,
        );
        break;
      case 'EXTERNAL_VIDEO':
        body = ExternalVideoMessageCard(
          msgId: msgId,
          content: content,
          meta: meta,
          isMine: isMine,
        );
        break;
      case 'IMAGE':
        final resolvedUrl = AppConstants.resolveMediaUrl(content);
        final caption = (meta['caption'] ?? '').toString();
        body = GestureDetector(
          key: Key('msg_image_$msgId'),
          onTap: () => _openFullscreenPhoto(resolvedUrl),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 235),
            decoration: BoxDecoration(
              color: bubbleColor,
              borderRadius: BorderRadius.circular(18),
              border: isMine ? null : Border.all(color: AppColors.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AspectRatio(
                  aspectRatio: 1.15,
                  child: Image.network(
                    resolvedUrl,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Container(
                      color: const Color(0xFF1E293B),
                      child: const Icon(Icons.image_not_supported_rounded, color: Colors.white54, size: 42),
                    ),
                  ),
                ),
                if (caption.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.all(10),
                    child: Text(caption, style: TextStyle(color: textColor, fontSize: 13.5)),
                  ),
              ],
            ),
          ),
        );
        break;

      case 'MOMENT_REPLY':
        final photoUrl = meta['momentPhotoUrl'] != null
            ? AppConstants.resolveMediaUrl(meta['momentPhotoUrl'].toString())
            : null;
        final momentCaption = (meta['momentCaption'] ?? 'Khoảnh khắc an toàn').toString();
        final authorName = (meta['momentAuthorName'] ?? 'Người thân').toString();
        body = Container(
          key: Key('msg_moment_reply_$msgId'),
          constraints: const BoxConstraints(maxWidth: 270),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: bubbleColor,
            borderRadius: BorderRadius.circular(18),
            border: isMine ? null : Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '📸 Đã trả lời Khoảnh khắc của $authorName',
                style: TextStyle(
                  color: isMine ? Colors.white70 : AppColors.textSecondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: isMine ? Colors.black.withValues(alpha: 0.18) : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: SizedBox(
                        width: 48,
                        height: 48,
                        child: photoUrl != null
                            ? Image.network(
                                photoUrl,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => Container(
                                  color: const Color(0xFF1E293B),
                                  child: const Icon(Icons.photo_camera_front_rounded, color: Colors.white54, size: 22),
                                ),
                              )
                            : Container(
                                color: const Color(0xFF1E293B),
                                child: const Icon(Icons.photo_camera_front_rounded, color: Colors.white54, size: 22),
                              ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        momentCaption,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: isMine ? Colors.white : AppColors.textPrimary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                content,
                style: TextStyle(color: textColor, fontSize: 14.5, height: 1.35),
              ),
            ],
          ),
        );
        break;

      case 'SOCIAL_SHARE':
        final shareCategory = (meta['category'] ?? 'STATUS').toString().toUpperCase();
        final shareAuthor = (meta['authorName'] ?? 'SafeFeed').toString();
        final shareUrl = (meta['url'] ?? '').toString().trim();
        body = Container(
          key: Key('msg_social_share_$msgId'),
          constraints: const BoxConstraints(maxWidth: 270),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFF5F3FF),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFF7C3AED).withValues(alpha: 0.45)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.auto_awesome_rounded, color: Color(0xFF7C3AED), size: 17),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Chia sẻ từ SafeFeed · $shareCategory',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF5B21B6),
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                content,
                style: const TextStyle(
                  color: Color(0xFF1E293B),
                  fontWeight: FontWeight.w700,
                  fontSize: 13.5,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Đăng bởi $shareAuthor',
                style: const TextStyle(color: Color(0xFF64748B), fontSize: 11.5),
              ),
              if (shareUrl.isNotEmpty) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final uri = Uri.tryParse(shareUrl);
                      if (uri != null && await canLaunchUrl(uri)) {
                        await launchUrl(uri, mode: LaunchMode.externalApplication);
                      }
                    },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF6D28D9),
                      side: const BorderSide(color: Color(0xFF7C3AED)),
                      padding: const EdgeInsets.symmetric(vertical: 6),
                    ),
                    icon: const Icon(Icons.open_in_new_rounded, size: 15),
                    label: const Text('Mở liên kết', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  ),
                ),
              ],
            ],
          ),
        );
        break;
      case 'SAFETY_CARD':
        final myUserId = context.read<AppProvider>().user?.id ?? 'me';
        body = InteractiveFamilyCardBubble(
          msgId: msgId,
          content: content,
          meta: meta,
          myUserId: myUserId,
          isResponding: _respondingMsgIds.contains(msgId),
          onRespond: (action, label) => _respondToFamilyCard(msgId, action, label),
          onOpenSos: () => Navigator.of(context).pushNamed('/sos'),
        );
        break;

      case 'AUDIO':
      case 'VOICE_NOTE':
        final isPlaying = _playingMsgId == msgId;
        final dur = int.tryParse(meta['durationSeconds']?.toString() ?? '') ?? 0;
        body = Container(
          key: Key('msg_audio_$msgId'),
          constraints: const BoxConstraints(maxWidth: 240),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: bubbleColor,
            borderRadius: BorderRadius.circular(18),
            border: isMine ? null : Border.all(color: AppColors.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              InkWell(
                onTap: () => _toggleAudioPlayback(msgId, content),
                child: CircleAvatar(
                  radius: 17,
                  backgroundColor: isMine ? Colors.white.withValues(alpha: 0.22) : AppColors.primarySoft,
                  child: Icon(
                    isPlaying ? Icons.stop_rounded : Icons.play_arrow_rounded,
                    color: isMine ? Colors.white : AppColors.primary,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: VoiceWaveform(
                  bars: 14,
                  progress: isPlaying ? 0.75 : 0.35,
                  height: 20,
                  barWidth: 2,
                  gap: 3,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                dur > 0 ? '0:${dur.toString().padLeft(2, '0')}' : 'Voice',
                style: TextStyle(color: textColor, fontSize: 11.5, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        );
        break;

      default:
        body = Container(
          constraints: const BoxConstraints(maxWidth: 270),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: bubbleColor,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(18),
              topRight: const Radius.circular(18),
              bottomLeft: Radius.circular(isMine ? 18 : 4),
              bottomRight: Radius.circular(isMine ? 4 : 18),
            ),
            border: isMine ? null : Border.all(color: isDark ? AppDarkColors.border : AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (replySnapshot != null)
                ReplyQuotePreview(
                  replySnapshot: replySnapshot,
                  isMine: isMine,
                  onTap: () {
                    final origId = (replySnapshot['id'] ?? '').toString();
                    if (origId.isNotEmpty) _jumpToMessage(origId);
                  },
                ),
              Text(
                content,
                style: TextStyle(color: textColor, fontSize: 14.5, height: 1.38),
              ),
              if (clockText.isNotEmpty || isEdited || isPinned) ...[
                const SizedBox(height: 4),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isPinned) ...[
                      Icon(
                        Icons.push_pin_rounded,
                        size: 11,
                        color: isMine ? Colors.white70 : const Color(0xFFD97706),
                      ),
                      const SizedBox(width: 4),
                    ],
                    if (isEdited)
                      Text(
                        'đã sửa · ',
                        style: TextStyle(
                          color: isMine ? Colors.white70 : AppTheme.textSecondary(context),
                          fontSize: 10,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    if (clockText.isNotEmpty)
                      Text(
                        clockText,
                        style: TextStyle(
                          color: isMine ? Colors.white70 : AppTheme.textSecondary(context),
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        );
      }
    }

    final showGroupSender = !isMine && (widget.roomType == 'GROUP' || widget.roomType == 'INCIDENT');
    final senderName = (msg['senderName'] ?? msg['sender']?['fullName'] ?? 'Thành viên').toString();
    final senderInitial = senderName.trim().isNotEmpty ? senderName.trim()[0].toUpperCase() : 'G';

    final bubbleWidget = AnimatedContainer(
      duration: const Duration(milliseconds: 280),
      width: double.infinity,
      alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
      padding: EdgeInsets.only(
        bottom: 10,
        left: isHighlighted ? 6 : 0,
        right: isHighlighted ? 6 : 0,
        top: isHighlighted ? 4 : 0,
      ),
      decoration: isHighlighted
          ? BoxDecoration(
              color: palette.accentColor.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(18),
            )
          : null,
      child: Column(
        crossAxisAlignment: align,
        children: [
          if (showGroupSender)
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircleAvatar(
                    radius: 10,
                    backgroundColor: const Color(0xFF059669).withValues(alpha: 0.16),
                    child: Text(
                      senderInitial,
                      style: const TextStyle(
                        color: Color(0xFF047857),
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    senderName,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textSecondary(context),
                    ),
                  ),
                ],
              ),
            ),
          GestureDetector(
            onLongPress: isDeleted || !_canCommunicateInDirectRoom
                ? null
                : () {
                    HapticFeedback.mediumImpact();
                    showMessageActionsSheet(
                      context,
                      message: msg,
                      isMine: isMine,
                      onReact: (emoji) => _handleReact(msgId, emoji),
                      onReply: () => setState(() {
                        _editingMessage = null;
                        _replyingTo = msg;
                      }),
                      onTogglePin: () => _handleTogglePin(msgId),
                      onEdit: isMine && type == 'TEXT'
                          ? () {
                              setState(() {
                                _replyingTo = null;
                                _editingMessage = msg;
                                _textCtrl.text = content;
                              });
                            }
                          : null,
                      onDelete: isMine ? () => _handleDeleteMessage(msgId) : null,
                    );
                  },
            child: body,
          ),
          if (!isDeleted && reactions.isNotEmpty)
            ReactionBadgesRow(
              reactions: reactions,
              myUserId: myUserId,
              alignment: isMine ? WrapAlignment.end : WrapAlignment.start,
              onToggleEmoji: (emoji) => _handleReact(msgId, emoji),
            ),
        ],
      ),
    );

    final stableSwipeKey = msgId.isNotEmpty
        ? msgId
        : '${msg['createdAt'] ?? ''}_${content.hashCode}';

    return SwipeToReplyWrapper(
      enabled: !isDeleted && _canCommunicateInDirectRoom,
      itemKey: stableSwipeKey,
      onReply: () => setState(() {
        _editingMessage = null;
        _replyingTo = msg;
      }),
      child: bubbleWidget,
    );
  }

  Widget _buildCallLogBubble(String content, Map<String, dynamic> meta) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isVideo = (meta['callType'] ?? '').toString().toUpperCase() == 'VIDEO';
    final status = (meta['status'] ?? 'COMPLETED').toString().toUpperCase();
    final missed = status == 'MISSED' || status == 'REJECTED';

    return Center(
      child: Container(
        key: Key('msg_call_log_${meta['callId'] ?? content.hashCode}'),
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: isDark ? AppDarkColors.card : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: missed
                ? AppColors.destructive.withValues(alpha: 0.4)
                : (isDark ? AppDarkColors.border : AppColors.border),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              missed
                  ? Icons.phone_missed_rounded
                  : (isVideo ? Icons.videocam_rounded : Icons.call_rounded),
              color: missed ? AppColors.destructive : AppColors.primary,
              size: 18,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                content.isNotEmpty ? content : (isVideo ? 'Cuộc gọi video' : 'Cuộc gọi thoại'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: missed ? AppColors.destructive : AppTextStyles.textPrimary(context),
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (widget.peerId != null && widget.peerId!.isNotEmpty) ...[
              const SizedBox(width: 10),
              InkWell(
                onTap: () => _startCall(isVideo ? SafeCallType.video : SafeCallType.voice),
                child: const Text(
                  'Gọi lại',
                  style: TextStyle(
                    color: AppColors.primary,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
