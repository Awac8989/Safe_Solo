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

class MessengerPage extends StatefulWidget {
  const MessengerPage({
    super.key,
    this.initialRooms,
    this.initialContacts,
  });

  final List<Map<String, dynamic>>? initialRooms;
  final List<Map<String, dynamic>>? initialContacts;

  @override
  State<MessengerPage> createState() => _MessengerPageState();
}

class _MessengerPageState extends State<MessengerPage> {
  List<Map<String, dynamic>> _rooms = [];
  List<Map<String, dynamic>> _contacts = [];
  bool _isLoading = false;
  bool _handledPendingNav = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialRooms != null || widget.initialContacts != null) {
      _rooms = List<Map<String, dynamic>>.from(widget.initialRooms ?? const []);
      _contacts = List<Map<String, dynamic>>.from(widget.initialContacts ?? const []);
    } else if (!WatchSyncManager.kIsTesting) {
      _refreshAll();
      ChatService.instance.addMessageListener(_onRealtimeMessage);
    }
  }

  @override
  void dispose() {
    if (!WatchSyncManager.kIsTesting && widget.initialRooms == null) {
      ChatService.instance.removeMessageListener(_onRealtimeMessage);
    }
    super.dispose();
  }

  void _onRealtimeMessage(Map<String, dynamic> _) {
    if (!mounted || WatchSyncManager.kIsTesting) return;
    _refreshAll(silent: true);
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
      ]);
      if (!mounted) return;
      setState(() {
        _rooms = results[0];
        _contacts = results[1];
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
    } catch (e) {
      if (mounted) {
        TopToast.show(context, message: 'Không thể mở cuộc trò chuyện: $e', icon: Icons.error_outline_rounded);
      }
    }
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

    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RealChatRoomScreen(
          roomId: roomId,
          roomTitle: title,
          roomType: (room['roomType'] ?? 'DIRECT').toString(),
          peerId: peerId.isNotEmpty ? peerId : null,
          peerPhone: peerPhone,
          peerOnline: peerOnline,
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
      context: context,
    );
  }

  void _checkPendingDirectChatNavigation(AppProvider appProvider) {
    if (_handledPendingNav || WatchSyncManager.kIsTesting) return;
    final pending = appProvider.consumePendingChatTarget();
    final targetUserId = pending['targetUserId'];
    final targetName = pending['targetName'] ?? 'Người thân';
    if (targetUserId != null && targetUserId.isNotEmpty) {
      _handledPendingNav = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        await _openDirectRoomWith(targetUserId: targetUserId, targetName: targetName);
        if (mounted) _handledPendingNav = false;
      });
    }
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
          padding: const EdgeInsets.only(top: 18, bottom: 26),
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
            const SizedBox(height: 14),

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
            const SizedBox(height: 18),

            // Online SafeSolo Contacts Strip (1-tap chat or voice call between 2 phones!)
            if (_contacts.isNotEmpty) ...[
              Row(
                children: [
                  const Icon(Icons.people_alt_rounded, color: AppColors.primary, size: 18),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      strings.text('Người thân & Liên hệ SafeSolo', 'SafeSolo Contacts'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.title.copyWith(fontSize: 14.5),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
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
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: isOnline ? AppColors.primary.withValues(alpha: 0.45) : AppColors.border,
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
                                      border: Border.all(color: Colors.white, width: 2),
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
                                color: AppColors.textPrimary,
                                fontSize: 11,
                              ),
                            ),
                            Text(
                              c['isSleeping'] == true
                                  ? '🌙 Ngủ'
                                  : isOnline
                                      ? 'Online'
                                      : (c['roleLabel']?.toString().split(' ').first ?? 'SafeSolo'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w600,
                                color: c['isSleeping'] == true
                                    ? const Color(0xFF6D28D9)
                                    : isOnline
                                        ? const Color(0xFF16A34A)
                                        : AppColors.textSecondary,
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
            ],

            // Real Backend Inbox Rooms
            if (_rooms.isNotEmpty) ...[
              Text(
                strings.text('Cuộc trò chuyện trực tiếp', 'Direct & Family Chats'),
                style: AppTextStyles.title.copyWith(fontSize: 15),
              ),
              const SizedBox(height: 10),
              for (final room in _rooms) ...[
                _buildRealRoomTile(room),
                const SizedBox(height: 10),
              ],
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
    final initials = title.trim().isNotEmpty ? title.trim()[0].toUpperCase() : 'G';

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
                    : AppColors.primarySoft,
                child: Text(
                  initials,
                  style: AppTextStyles.title.copyWith(
                    color: isIncident ? AppColors.destructive : AppColors.primary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (isOnline)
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
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.title.copyWith(fontSize: 15),
                      ),
                    ),
                    if (timeStr.isNotEmpty)
                      Text(
                        timeStr,
                        style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary, fontSize: 11),
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  preview,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.body.copyWith(color: AppColors.textSecondary, fontSize: 13),
                ),
              ],
            ),
          ),
          if (peerId.isNotEmpty) ...[
            const SizedBox(width: 6),
            IconButton(
              tooltip: 'Gọi thoại',
              visualDensity: VisualDensity.compact,
              onPressed: () => _startCallWithPeer(
                peerId: peerId,
                peerName: title,
                peerPhone: peerPhone,
                roomId: roomId,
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
                type: SafeCallType.video,
              ),
              icon: const Icon(Icons.videocam_rounded, color: Color(0xFF3B82F6), size: 21),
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
  });

  final String roomId;
  final String roomTitle;
  final String roomType;
  final String? peerId;
  final String peerPhone;
  final bool peerOnline;
  final String? localThreadId;
  final List<Map<String, dynamic>>? initialMessages;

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
  bool _isLoading = false;
  bool _isSending = false;
  bool _isRecording = false;
  int _recordSeconds = 0;
  Timer? _recordTimer;
  String? _playingMsgId;

  @override
  void initState() {
    super.initState();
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
    }
  }

  @override
  void dispose() {
    if (widget.localThreadId == null && widget.initialMessages == null && !WatchSyncManager.kIsTesting) {
      ChatService.instance.removeMessageListener(_onRealtimeMessage);
      ChatService.instance.leaveRoom(widget.roomId);
    }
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

  Future<void> _loadRemoteMessages() async {
    final appProvider = context.read<AppProvider>();
    setState(() => _isLoading = true);
    try {
      final list = await ChatService.instance.getMessages(
        widget.roomId,
        appProvider.authToken,
        userId: appProvider.user?.id,
      );
      if (!mounted) return;
      setState(() {
        _messages = list;
        _isLoading = false;
      });
      _scrollToBottom();
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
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
    _scrollToBottom();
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
    _textCtrl.clear();

    final appProvider = context.read<AppProvider>();
    if (widget.localThreadId != null) {
      await appProvider.sendQuickMessage(widget.localThreadId!, text);
      if (mounted) setState(_loadLocalFallback);
      _scrollToBottom();
      return;
    }

    setState(() => _isSending = true);
    try {
      final msg = await ChatService.instance.sendMessage(
        roomId: widget.roomId,
        messageType: 'TEXT',
        content: text,
        token: appProvider.authToken,
        userId: appProvider.user?.id,
      );
      _onRealtimeMessage(msg);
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
      context: context,
    );
  }

  @override
  Widget build(BuildContext context) {
    final myUserId = context.watch<AppProvider>().user?.id ?? '';

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0.5,
        titleSpacing: 0,
        title: Row(
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: AppColors.primarySoft,
              child: Text(
                widget.roomTitle.trim().isNotEmpty ? widget.roomTitle.trim()[0].toUpperCase() : 'S',
                style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w800),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.roomTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.title.copyWith(fontSize: 15.5),
                  ),
                  Text(
                    widget.peerOnline ? '● Đang hoạt động' : 'SafeSolo Messenger · Mã hóa',
                    style: TextStyle(
                      fontSize: 11,
                      color: widget.peerOnline ? const Color(0xFF16A34A) : AppColors.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          if (widget.peerId != null && widget.peerId!.isNotEmpty) ...[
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
      body: Column(
        children: [
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _messages.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            'Hãy gửi lời chào, ảnh chụp hoặc chia sẻ vị trí bình an với ${widget.roomTitle}!',
                            textAlign: TextAlign.center,
                            style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
                          ),
                        ),
                      )
                    : ListView.builder(
                        controller: _scrollCtrl,
                        padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
                        itemCount: _messages.length,
                        itemBuilder: (_, idx) {
                          final msg = _messages[idx];
                          final senderId = (msg['senderId'] ?? '').toString();
                          final isMine = myUserId.isNotEmpty
                              ? senderId == myUserId
                              : senderId == 'me';
                          return _buildMessageBubble(msg, isMine);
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
                  Text(
                    'Đang ghi âm giọng nói... 00:${_recordSeconds.toString().padLeft(2, '0')} (Chạm nút Mic để gửi)',
                    style: const TextStyle(color: AppColors.destructive, fontWeight: FontWeight.w700, fontSize: 12.5),
                  ),
                ],
              ),
            ),

          // Composer Bar
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(8, 8, 10, 10),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: AppColors.border.withValues(alpha: 0.7))),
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
                    icon: const Icon(Icons.image_outlined, color: AppColors.textSecondary, size: 23),
                    onPressed: _isSending ? null : () => _pickAndSendImage(ImageSource.gallery),
                  ),
                  Expanded(
                    child: TextField(
                      key: const Key('chat_composer_input'),
                      controller: _textCtrl,
                      minLines: 1,
                      maxLines: 4,
                      decoration: InputDecoration(
                        hintText: 'Nhập tin nhắn...',
                        filled: true,
                        fillColor: const Color(0xFFF1F5F9),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                        border: OutlineInputBorder(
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
                      color: _isRecording ? AppColors.destructive : AppColors.textSecondary,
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
    );
  }

  Widget _buildMessageBubble(Map<String, dynamic> msg, bool isMine) {
    final type = (msg['messageType'] ?? 'TEXT').toString().toUpperCase();
    final content = (msg['content'] ?? '').toString();
    final msgId = (msg['id'] ?? msg['_id'] ?? '${msg.hashCode}').toString();
    final meta = msg['metadata'] is Map ? Map<String, dynamic>.from(msg['metadata'] as Map) : <String, dynamic>{};

    if (type == 'CALL_LOG') {
      return _buildCallLogBubble(content, meta);
    }

    if (type == 'SYSTEM') {
      return Center(
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: const Color(0xFFE2E8F0),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            content,
            style: const TextStyle(color: Color(0xFF475569), fontSize: 11.5, fontWeight: FontWeight.w600),
          ),
        ),
      );
    }

    final align = isMine ? CrossAxisAlignment.end : CrossAxisAlignment.start;
    final bubbleColor = isMine ? AppColors.primary : Colors.white;
    final textColor = isMine ? Colors.white : AppColors.textPrimary;

    Widget body;
    switch (type) {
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

      case 'SAFETY_CARD':
        final cardType = (meta['cardType'] ?? 'LOCATION').toString();
        final lat = double.tryParse(meta['lat']?.toString() ?? '');
        final lng = double.tryParse(meta['lng']?.toString() ?? '');
        final battery = meta['batteryLevel'];
        final hr = meta['heartRateBpm'];
        final isCheckin = cardType == 'SAFE_CHECKIN';
        body = Container(
          key: Key('msg_safety_card_$msgId'),
          constraints: const BoxConstraints(maxWidth: 270),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: isCheckin ? const Color(0xFFECFDF5) : const Color(0xFFEFF6FF),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isCheckin ? const Color(0xFF10B981) : const Color(0xFF3B82F6),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    isCheckin ? Icons.verified_user_rounded : Icons.my_location_rounded,
                    color: isCheckin ? const Color(0xFF059669) : const Color(0xFF2563EB),
                    size: 18,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      isCheckin ? 'Thẻ Check-in Bình An' : 'Vị trí & Trạng thái An Toàn',
                      style: TextStyle(
                        color: isCheckin ? const Color(0xFF065F46) : const Color(0xFF1E3A8A),
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                content,
                style: const TextStyle(color: Color(0xFF1E293B), fontSize: 13),
              ),
              if (battery != null || hr != null || (lat != null && lng != null)) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    if (battery != null) _miniChip('🔋 Pin $battery%'),
                    if (hr != null) _miniChip('❤️ $hr BPM'),
                    if (lat != null && lng != null)
                      _miniChip('📍 ${lat.toStringAsFixed(4)}, ${lng.toStringAsFixed(4)}'),
                  ],
                ),
              ],
              if (lat != null && lng != null) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () async {
                      final uri = Uri.parse('https://www.google.com/maps/search/?api=1&query=$lat,$lng');
                      if (await canLaunchUrl(uri)) {
                        await launchUrl(uri, mode: LaunchMode.externalApplication);
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF2563EB),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.map_rounded, size: 16),
                    label: const Text('Mở Google Maps', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  ),
                ),
              ],
            ],
          ),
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
            border: isMine ? null : Border.all(color: AppColors.border),
          ),
          child: Text(
            content,
            style: TextStyle(color: textColor, fontSize: 14.5, height: 1.38),
          ),
        );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: align,
        children: [
          body,
        ],
      ),
    );
  }

  Widget _buildCallLogBubble(String content, Map<String, dynamic> meta) {
    final isVideo = (meta['callType'] ?? '').toString().toUpperCase() == 'VIDEO';
    final status = (meta['status'] ?? 'COMPLETED').toString().toUpperCase();
    final missed = status == 'MISSED' || status == 'REJECTED';

    return Center(
      child: Container(
        key: Key('msg_call_log_${meta['callId'] ?? content.hashCode}'),
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: missed ? AppColors.destructive.withValues(alpha: 0.4) : AppColors.border,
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
                  color: missed ? AppColors.destructive : AppColors.textPrimary,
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

  Widget _miniChip(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: const Color(0xFFCBD5E1)),
      ),
      child: Text(
        text,
        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF334155)),
      ),
    );
  }
}
