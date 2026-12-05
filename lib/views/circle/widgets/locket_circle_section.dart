import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../../core/app_theme.dart';
import '../../../core/constants.dart';
import '../../../core/providers/app_provider.dart';
import '../../../core/widgets/top_toast.dart';
import '../../../models/safe_moment.dart';
import '../../../services/api_service.dart';
import '../../../services/chat_service.dart';
import '../../../services/friend_service.dart';
import '../../../services/safe_call_service.dart';
import '../../../services/watch_sync_manager.dart';
import '../../../services/widget_service.dart';
import '../../friends/friends_hub_page.dart';
import 'locket_fullscreen_viewer.dart';

/// Nhóm 18A — Khoảnh khắc chuẩn Locket tích hợp Chuyên môn Nghiệp vụ An toàn SafeSolo:
/// - Khung ảnh vuông bo góc 1:1, vuốt chuyển ảnh, chạm xem toàn màn hình vuốt dọc.
/// - 3 Chế độ Khoảnh khắc Nghiệp vụ: Bình an (NORMAL_SAFE), Đã về nhà (SAFE_ARRIVAL), Cần để ý (NEED_CHECK_IN).
/// - Tem xác thực sống thật (Camera thật, % pin, nhịp tim BPM, gia hạn Dead-Man).
/// - Trả lời Story đồng bộ thẳng vào Tin nhắn 1-1 (MOMENT_REPLY) + nút Gọi thoại / Video / Nhắn riêng!
class LocketCircleSection extends StatefulWidget {
  const LocketCircleSection({super.key, this.initialMoments});

  final List<SafeMoment>? initialMoments;

  @override
  State<LocketCircleSection> createState() => _LocketCircleSectionState();
}

class _LocketCircleSectionState extends State<LocketCircleSection> {
  static const List<String> _quickEmojis = ['❤️', '🔥', '🥺', '👏', '😂'];

  final ImagePicker _picker = ImagePicker();
  final PageController _pageController = PageController();
  final TextEditingController _replyController = TextEditingController();

  List<SafeMoment> _moments = [];
  int _streakDays = 0;
  int _activeIndex = 0;
  String _selectedAuthorFilter = 'ALL'; // 'ALL' | 'MINE' | userId
  bool _isLoading = true;
  bool _isUploading = false;
  String? _floatingEmojiText;
  Timer? _floatingClearTimer;

  @override
  void initState() {
    super.initState();
    if (widget.initialMoments != null) {
      _moments = List<SafeMoment>.from(widget.initialMoments!);
      _isLoading = false;
    } else if (WatchSyncManager.kIsTesting) {
      _isLoading = false;
    } else {
      _fetchMoments();
      ChatService.instance.addMomentListener(_onNewMoment);
      ChatService.instance.addMomentUpdateListener(_onMomentUpdated);
    }
  }

  @override
  void dispose() {
    if (!WatchSyncManager.kIsTesting && widget.initialMoments == null) {
      ChatService.instance.removeMomentListener(_onNewMoment);
      ChatService.instance.removeMomentUpdateListener(_onMomentUpdated);
    }
    _floatingClearTimer?.cancel();
    _pageController.dispose();
    _replyController.dispose();
    super.dispose();
  }

  void _onNewMoment(Map<String, dynamic> data) {
    if (!mounted) return;
    final incoming = SafeMoment.fromJson(data);
    setState(() {
      _moments.removeWhere((m) => m.id == incoming.id);
      _moments.insert(0, incoming);
      _activeIndex = 0;
    });
    _syncAndroidLocketWidget(incoming);
  }

  void _onMomentUpdated(String eventName, Map<String, dynamic> payload) {
    if (!mounted) return;
    if (eventName == 'moment:need_checkin_alert') {
      final name = payload['authorName']?.toString() ?? 'Người thân';
      TopToast.show(
        context,
        message: '💛 $name vừa chia sẻ Khoảnh khắc "Cần người thân để ý"!',
        icon: Icons.favorite_rounded,
      );
      return;
    }

    final momentId = payload['momentId']?.toString() ?? '';
    if (momentId.isEmpty) return;
    final idx = _moments.indexWhere((m) => m.id == momentId);
    if (idx < 0) return;

    setState(() {
      if (eventName == 'moment:reacted' && payload['reactions'] is List) {
        final list = (payload['reactions'] as List)
            .whereType<Map>()
            .map((e) => SafeMomentReaction.fromJson(Map<String, dynamic>.from(e)))
            .toList();
        _moments[idx] = _moments[idx].copyWith(reactions: list);
      } else if (eventName == 'moment:replied' && payload['replies'] is List) {
        final list = (payload['replies'] as List)
            .whereType<Map>()
            .map((e) => SafeMomentReply.fromJson(Map<String, dynamic>.from(e)))
            .toList();
        _moments[idx] = _moments[idx].copyWith(replies: list);
      }
    });
  }

  Future<void> _syncAndroidLocketWidget(SafeMoment moment) async {
    if (WatchSyncManager.kIsTesting) return;
    await WidgetService.updateLocketWidget(
      author: moment.authorName,
      caption: moment.locationTag.isNotEmpty
          ? '${moment.locationTag} · ${moment.caption}'
          : moment.caption,
      imageUrl: moment.photoUrl != null ? AppConstants.resolveMediaUrl(moment.photoUrl!) : null,
      timeLabel: _formatRelativeTime(moment.createdAt),
      reactionCount: moment.reactions.length,
    );
  }

  Future<void> _fetchMoments() async {
    try {
      final meId = context.read<AppProvider>().user?.id ?? '';
      final res = await ApiService.instance.getMomentsWithMeta(
        limit: 30,
        viewerId: meId.isNotEmpty ? meId : null,
        scope: meId.isNotEmpty ? 'friends' : null,
      );
      final rawList = (res['moments'] as List<dynamic>? ?? []);
      final parsed = rawList
          .whereType<Map>()
          .map((e) => SafeMoment.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      final streak = (res['streakDays'] as int?) ?? 0;

      if (!mounted) return;
      setState(() {
        _moments = parsed;
        _streakDays = streak;
        _isLoading = false;
        if (_activeIndex >= _moments.length) _activeIndex = 0;
      });
      if (_moments.isNotEmpty) {
        _syncAndroidLocketWidget(_moments.first);
      }
    } catch (e) {
      debugPrint('LocketCircle fetch error: $e');
      if (mounted) setState(() => _isLoading = false);
    }
  }

  List<SafeMoment> _filteredMoments(String currentUserId) {
    if (_selectedAuthorFilter == 'ALL') return _moments;
    if (_selectedAuthorFilter == 'MINE') {
      return _moments.where((m) => m.userId == currentUserId).toList();
    }
    return _moments.where((m) => m.userId == _selectedAuthorFilter).toList();
  }

  String _formatRelativeTime(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'Vừa xong';
    if (diff.inMinutes < 60) return '${diff.inMinutes}p';
    if (diff.inHours < 24) return '${diff.inHours}g';
    return '${diff.inDays}ng';
  }

  Future<void> _handlePinLocketWidget() async {
    HapticFeedback.mediumImpact();
    final ok = await WidgetService.requestPinLocketWidget();
    if (!mounted) return;
    TopToast.show(
      context,
      message: ok
          ? '📌 Đã gửi yêu cầu ghim Khoảnh khắc SafeSolo 2x2 ra Màn hình chính!'
          : 'Hãy nhấn giữ màn hình chính Android → Tiện ích → SafeSolo Locket.',
      icon: Icons.push_pin_rounded,
    );
  }

  Future<Map<String, dynamic>> _collectLiveSafetySnapshot(AppProvider appProvider) async {
    int? batteryLevel;
    int? heartRateBpm;
    double? lat = appProvider.user?.lastKnownLocation?.lat;
    double? lng = appProvider.user?.lastKnownLocation?.lng;

    if (WatchSyncManager.instance.isConnected) {
      final hr = WatchSyncManager.instance.heartRate;
      if (hr > 0) heartRateBpm = hr;
      final wb = int.tryParse(WatchSyncManager.instance.lastPacket?.payload['battery']?.toString() ?? '');
      if (wb != null && wb > 0) batteryLevel = wb;
    }

    if (!WatchSyncManager.kIsTesting) {
      try {
        const ch = MethodChannel('com.example.safesolo/watch_native');
        final nativeBat = await ch.invokeMethod<dynamic>('getBatteryLevel');
        final parsedBat = int.tryParse(nativeBat?.toString() ?? '');
        if (parsedBat != null && parsedBat >= 0 && parsedBat <= 100) {
          batteryLevel = parsedBat;
        }
      } catch (_) {}

      if (lat == null || lng == null) {
        try {
          final pos = await Geolocator.getLastKnownPosition();
          if (pos != null) {
            lat = pos.latitude;
            lng = pos.longitude;
          }
        } catch (_) {}
      }
    }

    return {
      'batteryLevel': batteryLevel,
      'heartRateBpm': heartRateBpm,
      'lat': lat,
      'lng': lng,
    };
  }

  Future<void> _openCaptureFlow(
    AppProvider appProvider, {
    String initialMomentType = 'NORMAL_SAFE',
  }) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? AppDarkColors.surface : AppColors.surface;
    final textPrimary = isDark ? AppDarkColors.textPrimary : AppColors.textPrimary;
    final textSecondary = isDark ? AppDarkColors.textSecondary : AppColors.textSecondary;
    final handleColor = isDark ? Colors.white24 : AppColors.border;

    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: sheetBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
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
                decoration: BoxDecoration(color: handleColor, borderRadius: BorderRadius.circular(999)),
              ),
              const SizedBox(height: 14),
              Text(
                'Chụp Khoảnh khắc An Toàn gửi gia đình',
                style: TextStyle(color: textPrimary, fontSize: 16, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(
                'Ảnh chụp trực tiếp sẽ gắn tem "✓ Camera thật", % pin, vị trí & gia hạn đồng hồ bình an',
                style: TextStyle(color: textSecondary, fontSize: 12),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 14),
              ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                tileColor: isDark ? AppDarkColors.cardSoft : AppColors.cardSoft,
                leading: const CircleAvatar(
                  backgroundColor: AppColors.primary,
                  child: Icon(Icons.camera_alt_rounded, color: Colors.white),
                ),
                title: Text('Chụp trực tiếp (Xác thực Camera thật)', style: TextStyle(color: textPrimary, fontWeight: FontWeight.w700, fontSize: 14)),
                subtitle: Text('Đính tem sống thật & cập nhật Widget nhà tức thì', style: TextStyle(color: textSecondary, fontSize: 11.5)),
                onTap: () => Navigator.pop(ctx, ImageSource.camera),
              ),
              const SizedBox(height: 8),
              ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                tileColor: isDark ? AppDarkColors.cardSoft : AppColors.cardSoft,
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFF0284C7),
                  child: Icon(Icons.photo_library_rounded, color: Colors.white),
                ),
                title: Text('Chọn từ thư viện ảnh', style: TextStyle(color: textPrimary, fontWeight: FontWeight.w700, fontSize: 14)),
                subtitle: Text('Chia sẻ khoảnh khắc vừa chụp trong ngày', style: TextStyle(color: textSecondary, fontSize: 11.5)),
                onTap: () => Navigator.pop(ctx, ImageSource.gallery),
              ),
            ],
          ),
        ),
      ),
    );
    if (source == null || !mounted) return;

    final XFile? photo = await _picker.pickImage(
      source: source,
      preferredCameraDevice: CameraDevice.front,
      imageQuality: 72,
      maxWidth: 1080,
    );
    if (photo == null || !mounted) return;

    final draft = await showModalBottomSheet<Map<String, String>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _LocketCaptureComposerSheet(
        photoPath: photo.path,
        initialMomentType: initialMomentType,
        verifiedLiveCamera: source == ImageSource.camera,
      ),
    );
    if (draft == null || !mounted) return;

    setState(() => _isUploading = true);
    try {
      final userId = appProvider.user?.id ?? 'guest_user';
      final telemetry = await _collectLiveSafetySnapshot(appProvider);
      final chosenType = draft['momentType'] ?? 'NORMAL_SAFE';

      await ApiService.instance.uploadMoment(
        userId: userId,
        caption: draft['caption'] ?? 'Tôi đang bình an ✨',
        locationTag: draft['locationTag'] ?? '',
        visibility: draft['visibility'] ?? 'ALL_GUARDIANS',
        momentType: chosenType,
        batteryLevel: telemetry['batteryLevel'] as int?,
        heartRateBpm: telemetry['heartRateBpm'] as int?,
        approxArea: draft['locationTag'] ?? '',
        lat: telemetry['lat'] as double?,
        lng: telemetry['lng'] as double?,
        verifiedLiveCamera: source == ImageSource.camera,
        mood: chosenType == 'NEED_CHECK_IN' ? 'tired' : (appProvider.mood?.name ?? 'calm'),
        filePath: photo.path,
      );
      await _fetchMoments();
      await appProvider.refreshUser();
      if (mounted) {
        final msg = chosenType == 'SAFE_ARRIVAL'
            ? '🏠 Đã gửi Khoảnh khắc "Về đến nhà an toàn" & gia hạn điểm danh!'
            : chosenType == 'NEED_CHECK_IN'
                ? '💛 Đã báo tín hiệu "Cần người thân để ý" kèm ảnh Khoảnh khắc!'
                : '📸 Đã gửi Khoảnh khắc & tự động gia hạn điểm danh bình an!';
        TopToast.show(context, message: msg, icon: Icons.verified_rounded);
      }
    } catch (e) {
      if (mounted) {
        TopToast.show(context, message: 'Lỗi gửi Khoảnh khắc: $e', icon: Icons.error_outline_rounded);
      }
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  Future<void> _reactToMoment(SafeMoment moment, String emoji) async {
    HapticFeedback.lightImpact();
    setState(() => _floatingEmojiText = emoji);
    _floatingClearTimer?.cancel();
    _floatingClearTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _floatingEmojiText = null);
    });

    final user = context.read<AppProvider>().user;
    final userId = user?.id ?? 'anonymous';
    final userName = user?.name ?? 'Bạn';

    setState(() {
      final idx = _moments.indexWhere((m) => m.id == moment.id);
      if (idx >= 0) {
        _moments[idx] = _moments[idx].copyWith(
          reactions: [
            ..._moments[idx].reactions,
            SafeMomentReaction(
              userId: userId,
              userName: userName,
              emoji: emoji,
              createdAt: DateTime.now(),
            ),
          ],
        );
      }
    });

    if (WatchSyncManager.kIsTesting) return;
    try {
      await ApiService.instance.reactToMoment(
        momentId: moment.id,
        userId: userId,
        emoji: emoji,
        userName: userName,
      );
    } catch (_) {}
  }

  Future<void> _replyToMoment(SafeMoment moment, String text) async {
    final clean = text.trim();
    if (clean.isEmpty) return;
    final appProvider = context.read<AppProvider>();
    final user = appProvider.user;
    final userId = user?.id ?? 'anonymous';
    final userName = user?.name ?? 'Bạn';

    setState(() {
      final idx = _moments.indexWhere((m) => m.id == moment.id);
      if (idx >= 0) {
        _moments[idx] = _moments[idx].copyWith(
          replies: [
            ..._moments[idx].replies,
            SafeMomentReply(
              id: 'local-${DateTime.now().millisecondsSinceEpoch}',
              userId: userId,
              userName: userName,
              message: clean,
              createdAt: DateTime.now(),
            ),
          ],
        );
      }
    });

    if (WatchSyncManager.kIsTesting) return;
    try {
      await ApiService.instance.replyToMoment(
        momentId: moment.id,
        userId: userId,
        message: clean,
        userName: userName,
      );
    } catch (_) {}
  }

  Future<void> _deleteMoment(SafeMoment moment) async {
    final userId = context.read<AppProvider>().user?.id ?? '';
    setState(() {
      _moments.removeWhere((m) => m.id == moment.id);
      if (_activeIndex >= _moments.length) {
        _activeIndex = math.max(0, _moments.length - 1);
      }
    });
    if (WatchSyncManager.kIsTesting || userId.isEmpty) return;
    try {
      await ApiService.instance.deleteMoment(momentId: moment.id, userId: userId);
    } catch (_) {}
  }

  void _openDirectChatForMoment(SafeMoment moment) {
    final appProvider = context.read<AppProvider>();
    final meId = appProvider.user?.id ?? '';
    if (moment.userId.isEmpty || moment.userId == 'anonymous' || moment.userId == meId) {
      appProvider.requestOpenMessagesTab();
      return;
    }
    if (FriendService.instance.hasLoadedFriends && !FriendService.instance.isAcceptedFriend(moment.userId)) {
      TopToast.show(
        context,
        message: 'Bạn cần kết bạn với ${moment.authorName} trước khi nhắn tin trực tiếp.',
        icon: Icons.person_add_alt_1_rounded,
      );
      return;
    }
    appProvider.requestOpenMessagesTab(
      targetUserId: moment.userId,
      targetName: moment.authorName,
    );
  }

  void _callMomentAuthor(SafeMoment moment, SafeCallType type) {
    final appProvider = context.read<AppProvider>();
    final me = appProvider.user;
    if (me == null || moment.userId.isEmpty || moment.userId == 'anonymous' || moment.userId == me.id) {
      TopToast.show(
        context,
        message: 'Chọn Khoảnh khắc của bạn bè để bắt đầu gọi nhé!',
        icon: Icons.call_rounded,
      );
      return;
    }
    SafeCallService.instance.startOutgoingCall(
      callerId: me.id,
      callerName: me.name,
      callerPhone: me.phoneNumber,
      calleeId: moment.userId,
      calleeName: moment.authorName,
      type: type,
      context: context,
    );
  }

  void _openGridHistory(List<SafeMoment> visibleList) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? AppDarkColors.surface : AppColors.surface;
    final textPrimary = isDark ? AppDarkColors.textPrimary : AppColors.textPrimary;
    final textSecondary = isDark ? AppDarkColors.textSecondary : AppColors.textSecondary;
    final placeholderBg = isDark ? AppDarkColors.cardSoft : AppColors.cardSoft;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: sheetBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.72,
        maxChildSize: 0.92,
        builder: (_, scrollCtrl) => Column(
          children: [
            const SizedBox(height: 12),
            Container(
              width: 44,
              height: 4,
              decoration: BoxDecoration(
                color: isDark ? Colors.white24 : AppColors.border,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
              child: Row(
                children: [
                  const Icon(Icons.grid_view_rounded, color: AppColors.primary, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Lịch sử Khoảnh khắc 7 ngày (${visibleList.length} ảnh)',
                      style: TextStyle(color: textPrimary, fontSize: 16, fontWeight: FontWeight.w800),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: visibleList.isEmpty
                  ? Center(
                      child: Text('Chưa có ảnh nào trong 7 ngày qua.', style: TextStyle(color: textSecondary)),
                    )
                  : GridView.builder(
                      controller: scrollCtrl,
                      padding: const EdgeInsets.all(14),
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 3,
                        crossAxisSpacing: 8,
                        mainAxisSpacing: 8,
                      ),
                      itemCount: visibleList.length,
                      itemBuilder: (_, idx) {
                        final m = visibleList[idx];
                        final url = m.photoUrl != null ? AppConstants.resolveMediaUrl(m.photoUrl!) : null;
                        return GestureDetector(
                          onTap: () {
                            Navigator.pop(ctx);
                            LocketFullscreenViewer.open(
                              context,
                              moments: visibleList,
                              initialIndex: idx,
                              onReact: _reactToMoment,
                              onReply: _replyToMoment,
                              onDelete: _deleteMoment,
                              onOpenDirectChat: _openDirectChatForMoment,
                            );
                          },
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(16),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                if (url != null)
                                  Image.network(
                                    url,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) => Container(color: placeholderBg),
                                  )
                                else
                                  Container(color: placeholderBg),
                                if (m.isNeedCheckIn || m.isSafeArrival)
                                  Positioned(
                                    top: 5,
                                    right: 5,
                                    child: Container(
                                      padding: const EdgeInsets.all(4),
                                      decoration: BoxDecoration(
                                        color: m.isNeedCheckIn
                                            ? const Color(0xFFD97706)
                                            : const Color(0xFF059669),
                                        shape: BoxShape.circle,
                                      ),
                                      child: Icon(
                                        m.isNeedCheckIn ? Icons.favorite_rounded : Icons.home_rounded,
                                        size: 10,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                Positioned(
                                  left: 4,
                                  right: 4,
                                  bottom: 4,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: Colors.black54,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      m.authorName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSafetyStampOverlay(SafeMoment m) {
    final snap = m.safetySnapshot;
    final chips = <String>[];
    if (m.isSafeArrival) {
      chips.add('🏠 Đã về nhà');
    } else if (m.isNeedCheckIn) {
      chips.add('💛 Cần để ý');
    }
    if (snap.verifiedLiveCamera) chips.add('✓ Camera thật');
    if (snap.batteryLevel != null) chips.add('🔋 ${snap.batteryLevel}%');
    if (snap.heartRateBpm != null && snap.heartRateBpm! > 0) chips.add('❤️ ${snap.heartRateBpm} BPM');
    if (m.autoCheckedIn && chips.isEmpty) chips.add('🛡️ Đã gia hạn bình an');
    if (chips.isEmpty) return const SizedBox.shrink();

    final pillBg = m.isNeedCheckIn
        ? const Color(0xFFD97706).withValues(alpha: 0.9)
        : m.isSafeArrival
            ? const Color(0xFF059669).withValues(alpha: 0.88)
            : Colors.black.withValues(alpha: 0.62);

    return Container(
      key: Key('moment_safety_stamp_${m.id}'),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: pillBg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white24),
      ),
      child: Text(
        chips.join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appProvider = context.watch<AppProvider>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final currentUserId = appProvider.user?.id ?? '';
    final visibleMoments = _filteredMoments(currentUserId);
    final activeMoment = visibleMoments.isNotEmpty
        ? visibleMoments[_activeIndex.clamp(0, visibleMoments.length - 1)]
        : null;
    final isViewingOtherPerson = activeMoment != null &&
        activeMoment.userId.isNotEmpty &&
        activeMoment.userId != 'anonymous' &&
        activeMoment.userId != currentUserId;

    final authorsMap = <String, String>{};
    for (final m in _moments) {
      if (m.userId.isNotEmpty && m.userId != currentUserId) {
        authorsMap[m.userId] = m.authorName;
      }
    }

    final cardBg = isDark ? AppDarkColors.card : AppColors.surface;
    final softBg = isDark ? AppDarkColors.cardSoft : AppColors.cardSoft;
    final borderColor = activeMoment?.isNeedCheckIn == true
        ? const Color(0xFFF59E0B)
        : (isDark ? AppDarkColors.border : AppColors.border);
    final textPrimary = isDark ? AppDarkColors.textPrimary : AppColors.textPrimary;
    final textSecondary = isDark ? AppDarkColors.textSecondary : AppColors.textSecondary;
    final primaryAccent = isDark ? AppDarkColors.primary : AppColors.primary;
    final primarySoft = isDark ? AppDarkColors.primarySoft : AppColors.primarySoft;

    return Container(
      key: const Key('locket_circle_section'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(
          color: borderColor,
          width: activeMoment?.isNeedCheckIn == true ? 1.8 : 1.1,
        ),
        boxShadow: isDark ? const [] : AppShadows.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Compact SafeSolo Locket Toolbar (no duplicate big heading!)
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: primarySoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Icons.photo_camera_front_rounded, color: primaryAccent, size: 16),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Khoảnh khắc Locket',
                      style: TextStyle(color: textPrimary, fontSize: 14, fontWeight: FontWeight.w800),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      _streakDays > 0
                          ? '🔥 Chuỗi $_streakDays ngày gửi ảnh bình an'
                          : 'Chụp 1 ảnh = Xác nhận an toàn & cập nhật Widget',
                      style: TextStyle(color: textSecondary, fontSize: 11),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              IconButton(
                key: const Key('locket_grid_btn'),
                tooltip: 'Lịch sử Khoảnh khắc 7 ngày',
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.grid_view_rounded, color: textSecondary, size: 20),
                onPressed: () => _openGridHistory(visibleMoments),
              ),
              TextButton.icon(
                key: const Key('locket_pin_widget_btn'),
                onPressed: _handlePinLocketWidget,
                style: TextButton.styleFrom(
                  backgroundColor: primarySoft,
                  foregroundColor: primaryAccent,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                ),
                icon: const Icon(Icons.push_pin_rounded, size: 13),
                label: const Text('Ghim', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Row 1: Clean Family / Author Filter Pills (separated from quick capture presets!)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            child: Row(
              children: [
                _filterPill('ALL', 'Mọi người (${_moments.length})', isDark: isDark),
                const SizedBox(width: 6),
                _filterPill('MINE', 'Của bạn', isDark: isDark),
                for (final entry in authorsMap.entries) ...[
                  const SizedBox(width: 6),
                  _filterPill(entry.key, entry.value, isDark: isDark),
                ],
                const SizedBox(width: 6),
                _quickPresetPill(
                  key: const Key('locket_add_friend_qr_pill'),
                  label: '📷 + Bạn QR',
                  color: primaryAccent,
                  isDark: isDark,
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const FriendsHubPage(initialTabIndex: 2),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Main 1:1 Rounded Square Locket Frame
          if (_isLoading)
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: AspectRatio(
                  aspectRatio: 1.0,
                  child: Container(
                    decoration: BoxDecoration(
                      color: softBg,
                      borderRadius: BorderRadius.circular(28),
                    ),
                    child: Center(child: CircularProgressIndicator(color: primaryAccent)),
                  ),
                ),
              ),
            )
          else if (visibleMoments.isEmpty)
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: AspectRatio(
                  aspectRatio: 1.0,
                  child: InkWell(
                    key: const Key('locket_empty_shutter_area'),
                    borderRadius: BorderRadius.circular(28),
                    onTap: _isUploading ? null : () => _openCaptureFlow(appProvider),
                    child: Container(
                      decoration: BoxDecoration(
                        color: softBg,
                        borderRadius: BorderRadius.circular(28),
                        border: Border.all(
                          color: isDark ? AppDarkColors.border : AppColors.border,
                          width: 1.4,
                        ),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 74,
                            height: 74,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(color: primaryAccent, width: 3.5),
                            ),
                            padding: const EdgeInsets.all(5),
                            child: Container(
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: AppColors.safeGradient,
                              ),
                              child: const Icon(Icons.camera_alt_rounded, color: Colors.white, size: 30),
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'Chụp Khoảnh khắc An Toàn đầu tiên',
                            style: TextStyle(color: textPrimary, fontSize: 15, fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 6),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 24),
                            child: Text(
                              'Ảnh đính tem Camera thật + % pin + gia hạn đồng hồ bình an và hiển thị ngay trên máy người thân ✨',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: textSecondary, fontSize: 12, height: 1.35),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            )
          else
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: AspectRatio(
                  aspectRatio: 1.0,
                  child: Stack(
                    children: [
                      PageView.builder(
                        controller: _pageController,
                        itemCount: visibleMoments.length,
                        onPageChanged: (i) => setState(() => _activeIndex = i),
                        itemBuilder: (_, idx) {
                          final m = visibleMoments[idx];
                          final url = m.photoUrl != null ? AppConstants.resolveMediaUrl(m.photoUrl!) : null;
                          return GestureDetector(
                            onTap: () => LocketFullscreenViewer.open(
                              context,
                              moments: visibleMoments,
                              initialIndex: idx,
                              onReact: _reactToMoment,
                              onReply: _replyToMoment,
                              onDelete: _deleteMoment,
                              onOpenDirectChat: _openDirectChatForMoment,
                            ),
                            child: Container(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(28),
                                border: Border.all(
                                  color: m.isNeedCheckIn
                                      ? const Color(0xFFF59E0B)
                                      : m.isSafeArrival
                                          ? primaryAccent
                                          : (isDark ? AppDarkColors.border : AppColors.border),
                                  width: m.isNeedCheckIn || m.isSafeArrival ? 2.2 : 1,
                                ),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(26.5),
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    if (url != null)
                                      Image.network(
                                        url,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, __, ___) => Container(
                                          color: softBg,
                                          child: Icon(Icons.broken_image_rounded, color: textSecondary, size: 50),
                                        ),
                                      )
                                    else
                                      Container(
                                        color: softBg,
                                        child: Icon(Icons.photo_rounded, color: textSecondary, size: 50),
                                      ),
                                    // Subtle top & bottom readability gradient (keeps photo crisp!)
                                    Positioned.fill(
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          gradient: LinearGradient(
                                            begin: Alignment.topCenter,
                                            end: Alignment.bottomCenter,
                                            colors: [
                                              Colors.black.withValues(alpha: 0.42),
                                              Colors.transparent,
                                              Colors.transparent,
                                              Colors.black.withValues(alpha: 0.55),
                                            ],
                                            stops: const [0.0, 0.28, 0.68, 1.0],
                                          ),
                                        ),
                                      ),
                                    ),
                                    // Top Author + Time + Location
                                    Positioned(
                                      top: 12,
                                      left: 12,
                                      right: 12,
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                                decoration: BoxDecoration(
                                                  color: Colors.black.withValues(alpha: 0.48),
                                                  borderRadius: BorderRadius.circular(999),
                                                ),
                                                child: Row(
                                                  mainAxisSize: MainAxisSize.min,
                                                  children: [
                                                    Text(
                                                      m.authorName,
                                                      style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800),
                                                    ),
                                                    const SizedBox(width: 6),
                                                    Text(
                                                      _formatRelativeTime(m.createdAt),
                                                      style: const TextStyle(color: Colors.white70, fontSize: 11),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              const Spacer(),
                                              if (m.locationTag.isNotEmpty)
                                                Flexible(
                                                  child: Container(
                                                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                                                    decoration: BoxDecoration(
                                                      color: AppColors.primary.withValues(alpha: 0.9),
                                                      borderRadius: BorderRadius.circular(999),
                                                    ),
                                                    child: Text(
                                                      m.locationTag,
                                                      maxLines: 1,
                                                      overflow: TextOverflow.ellipsis,
                                                      style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w700),
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                          const SizedBox(height: 6),
                                          _buildSafetyStampOverlay(m),
                                        ],
                                      ),
                                    ),
                                    // Clean Frosted Caption Pill
                                    Positioned(
                                      left: 14,
                                      right: 14,
                                      bottom: 14,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                                        decoration: BoxDecoration(
                                          color: Colors.black.withValues(alpha: 0.50),
                                          borderRadius: BorderRadius.circular(18),
                                          border: Border.all(color: Colors.white12),
                                        ),
                                        child: Text(
                                          m.caption,
                                          textAlign: TextAlign.center,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                      if (_floatingEmojiText != null)
                        Center(
                          child: TweenAnimationBuilder<double>(
                            key: ValueKey('$_floatingEmojiText-${DateTime.now().millisecond}'),
                            tween: Tween(begin: 0.4, end: 1.5),
                            duration: const Duration(milliseconds: 600),
                            builder: (_, scale, __) => Transform.scale(
                              scale: scale,
                              child: Text(_floatingEmojiText!, style: const TextStyle(fontSize: 54)),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),

          // Pager indicator dots (SafeSolo Emerald)
          if (visibleMoments.length > 1) ...[
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(math.min(visibleMoments.length, 8), (i) {
                final active = i == _activeIndex;
                return AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: active ? 18 : 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: active ? primaryAccent : (isDark ? Colors.white24 : AppColors.border),
                    borderRadius: BorderRadius.circular(999),
                  ),
                );
              }),
            ),
          ],

          // Direct Safety Action Bar when viewing another person's Moment
          if (isViewingOtherPerson) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: activeMoment.isNeedCheckIn
                    ? const Color(0xFFF59E0B).withValues(alpha: isDark ? 0.20 : 0.14)
                    : softBg,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: activeMoment.isNeedCheckIn
                      ? const Color(0xFFF59E0B).withValues(alpha: 0.55)
                      : (isDark ? AppDarkColors.border : AppColors.border),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextButton.icon(
                      key: const Key('locket_call_author_btn'),
                      onPressed: () => _callMomentAuthor(activeMoment, SafeCallType.voice),
                      style: TextButton.styleFrom(
                        foregroundColor: isDark ? const Color(0xFF34D399) : const Color(0xFF059669),
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      icon: const Icon(Icons.call_rounded, size: 16),
                      label: Text(
                        activeMoment.isNeedCheckIn ? 'Gọi hỏi thăm' : 'Gọi thoại',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  Expanded(
                    child: TextButton.icon(
                      key: const Key('locket_video_author_btn'),
                      onPressed: () => _callMomentAuthor(activeMoment, SafeCallType.video),
                      style: TextButton.styleFrom(
                        foregroundColor: isDark ? const Color(0xFF60A5FA) : const Color(0xFF0284C7),
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      icon: const Icon(Icons.videocam_rounded, size: 16),
                      label: const Text(
                        'Video',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  Expanded(
                    child: TextButton.icon(
                      key: const Key('locket_dm_author_btn'),
                      onPressed: () => _openDirectChatForMoment(activeMoment),
                      style: TextButton.styleFrom(
                        foregroundColor: isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309),
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      icon: const Icon(Icons.chat_bubble_rounded, size: 15),
                      label: const Text(
                        'Nhắn riêng',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 10),

          // Reaction Emoji Row + Recent Reply (Light & Dark Adaptive)
          if (activeMoment != null) ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: _quickEmojis.map((emoji) {
                final count = activeMoment.reactions.where((r) => r.emoji == emoji).length;
                return InkWell(
                  key: Key('locket_react_$emoji'),
                  borderRadius: BorderRadius.circular(999),
                  onTap: () => _reactToMoment(activeMoment, emoji),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: count > 0 ? primarySoft : softBg,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: count > 0
                            ? primaryAccent.withValues(alpha: 0.4)
                            : (isDark ? AppDarkColors.border : AppColors.border),
                      ),
                    ),
                    child: Text(
                      count > 0 ? '$emoji $count' : emoji,
                      style: TextStyle(fontSize: 14.5, color: textPrimary, fontWeight: FontWeight.w600),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 10),
            if (activeMoment.replies.isNotEmpty) ...[
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _openDirectChatForMoment(activeMoment),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: softBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: isDark ? AppDarkColors.border : AppColors.border),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '💬 ${activeMoment.replies.last.userName}: ${activeMoment.replies.last.message}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: textSecondary, fontSize: 12),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Mở chat →',
                        style: TextStyle(color: primaryAccent, fontSize: 11.5, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ],

          // Bottom Action Row: Quick Story Reply Input + Iconic SafeSolo Emerald Shutter Button
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('locket_reply_field'),
                  controller: _replyController,
                  enabled: activeMoment != null,
                  style: TextStyle(color: textPrimary, fontSize: 13),
                  decoration: InputDecoration(
                    hintText: activeMoment != null
                        ? 'Trả lời Khoảnh khắc của ${activeMoment.authorName}...'
                        : 'Chụp Khoảnh khắc đầu tiên để bắt đầu...',
                    hintStyle: TextStyle(color: textSecondary.withValues(alpha: 0.75), fontSize: 12.5),
                    filled: true,
                    fillColor: isDark ? AppDarkColors.input : AppColors.input,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24),
                      borderSide: BorderSide(color: isDark ? AppDarkColors.border : AppColors.border),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24),
                      borderSide: BorderSide(color: primaryAccent, width: 1.5),
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24),
                      borderSide: BorderSide(color: isDark ? AppDarkColors.border : AppColors.border),
                    ),
                    suffixIcon: activeMoment != null
                        ? IconButton(
                            icon: Icon(Icons.send_rounded, color: primaryAccent, size: 18),
                            onPressed: () {
                              final txt = _replyController.text.trim();
                              if (txt.isEmpty) return;
                              _replyController.clear();
                              _replyToMoment(activeMoment, txt);
                              TopToast.show(
                                context,
                                message: 'Đã trả lời Story & đồng bộ sang Tin nhắn với ${activeMoment.authorName}!',
                                icon: Icons.chat_bubble_rounded,
                              );
                            },
                          )
                        : null,
                  ),
                  onSubmitted: (val) {
                    if (activeMoment == null || val.trim().isEmpty) return;
                    _replyController.clear();
                    _replyToMoment(activeMoment, val);
                  },
                ),
              ),
              const SizedBox(width: 10),
              // SafeSolo Emerald Shutter Button
              GestureDetector(
                key: const Key('locket_capture_btn'),
                onTap: _isUploading ? null : () => _openCaptureFlow(appProvider),
                child: Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: primaryAccent, width: 2.8),
                  ),
                  padding: const EdgeInsets.all(3),
                  child: Container(
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: AppColors.safeGradient,
                    ),
                    child: _isUploading
                        ? const Padding(
                            padding: EdgeInsets.all(10),
                            child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                          )
                        : const Icon(Icons.camera_alt_rounded, color: Colors.white, size: 23),
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 10),

          // Row 2: Dedicated Quick Safety Capture Presets (visually distinct from author filters)
          Row(
            children: [
              Expanded(
                child: _quickPresetPill(
                  key: const Key('locket_preset_arrival'),
                  label: '🏠 Báo đã về nhà',
                  color: const Color(0xFF10B981),
                  isDark: isDark,
                  centered: true,
                  onTap: () => _openCaptureFlow(appProvider, initialMomentType: 'SAFE_ARRIVAL'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _quickPresetPill(
                  key: const Key('locket_preset_need_checkin'),
                  label: '💛 Hơi mệt · Cần để ý',
                  color: const Color(0xFFF59E0B),
                  isDark: isDark,
                  centered: true,
                  onTap: () => _openCaptureFlow(appProvider, initialMomentType: 'NEED_CHECK_IN'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _quickPresetPill({
    Key? key,
    required String label,
    required Color color,
    required bool isDark,
    bool centered = false,
    required VoidCallback onTap,
  }) {
    final isEmerald = color == const Color(0xFF10B981) || color == AppColors.primary;
    final fg = isEmerald
        ? (isDark ? const Color(0xFF6EE7B7) : const Color(0xFF047857))
        : (isDark ? const Color(0xFFFDE68A) : const Color(0xFFB45309));
    return GestureDetector(
      key: key,
      onTap: _isUploading ? null : onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: isDark ? 0.18 : 0.11),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: isDark ? 0.5 : 0.35)),
        ),
        alignment: centered ? Alignment.center : null,
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: fg,
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }

  Widget _filterPill(String id, String label, {required bool isDark}) {
    final selected = _selectedAuthorFilter == id;
    final primaryAccent = isDark ? AppDarkColors.primary : AppColors.primary;
    return GestureDetector(
      onTap: () => setState(() {
        _selectedAuthorFilter = id;
        _activeIndex = 0;
      }),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? primaryAccent : (isDark ? AppDarkColors.cardSoft : AppColors.cardSoft),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected ? primaryAccent : (isDark ? AppDarkColors.border : AppColors.border),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : (isDark ? AppDarkColors.textSecondary : AppColors.textSecondary),
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _LocketCaptureComposerSheet extends StatefulWidget {
  const _LocketCaptureComposerSheet({
    required this.photoPath,
    this.initialMomentType = 'NORMAL_SAFE',
    this.verifiedLiveCamera = false,
  });

  final String photoPath;
  final String initialMomentType;
  final bool verifiedLiveCamera;

  @override
  State<_LocketCaptureComposerSheet> createState() => _LocketCaptureComposerSheetState();
}

class _LocketCaptureComposerSheetState extends State<_LocketCaptureComposerSheet> {
  static const List<String> _safetyTags = [
    '🏠 Về tới nhà',
    '🍜 Đang ăn tối',
    '🛵 Đang trên đường về',
    '💊 Đã uống thuốc',
    '🌙 Chúc ngủ ngon',
  ];

  late String _momentType;
  late TextEditingController _captionCtrl;
  String _selectedTag = '🏠 Về tới nhà';
  String _visibility = 'ALL_GUARDIANS';

  @override
  void initState() {
    super.initState();
    _momentType = widget.initialMomentType;
    final defaultCaption = _momentType == 'SAFE_ARRIVAL'
        ? 'Đã về đến nhà an toàn rồi nhé 🏠✨'
        : _momentType == 'NEED_CHECK_IN'
            ? 'Hôm nay hơi mệt, người thân để ý mình nhé 💛'
            : 'Tôi đang bình an ✨';
    _captionCtrl = TextEditingController(text: defaultCaption);
    if (_momentType == 'NEED_CHECK_IN') {
      _selectedTag = '💊 Đã uống thuốc';
    }
  }

  @override
  void dispose() {
    _captionCtrl.dispose();
    super.dispose();
  }

  void _selectMomentType(String type) {
    setState(() {
      _momentType = type;
      if (type == 'SAFE_ARRIVAL') {
        _selectedTag = '🏠 Về tới nhà';
        _captionCtrl.text = 'Đã về đến nhà an toàn rồi nhé 🏠✨';
      } else if (type == 'NEED_CHECK_IN') {
        _captionCtrl.text = 'Hôm nay hơi mệt, người thân để ý mình nhé 💛';
      } else {
        _captionCtrl.text = 'Tôi đang bình an ✨';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? AppDarkColors.surface : AppColors.surface;
    final softBg = isDark ? AppDarkColors.cardSoft : AppColors.cardSoft;
    final borderColor = isDark ? AppDarkColors.border : AppColors.border;
    final textPrimary = isDark ? AppDarkColors.textPrimary : AppColors.textPrimary;
    final textSecondary = isDark ? AppDarkColors.textSecondary : AppColors.textSecondary;
    final badgeColor = _momentType == 'NEED_CHECK_IN'
        ? const Color(0xFFD97706)
        : AppColors.primary;

    return Container(
      decoration: BoxDecoration(
        color: sheetBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        14,
        20,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 44,
              height: 4,
              decoration: BoxDecoration(
                color: isDark ? Colors.white24 : AppColors.border,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Gửi Khoảnh khắc An Toàn',
              style: TextStyle(color: textPrimary, fontSize: 17, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            // 3 SafeSolo Safety Moment Mode Selector
            Row(
              children: [
                _modeChip('NORMAL_SAFE', '🟢 Bình an', AppColors.primary, isDark),
                const SizedBox(width: 6),
                _modeChip('SAFE_ARRIVAL', '🏠 Đã về nhà', const Color(0xFF059669), isDark),
                const SizedBox(width: 6),
                _modeChip('NEED_CHECK_IN', '💛 Cần để ý', const Color(0xFFF59E0B), isDark),
              ],
            ),
            const SizedBox(height: 12),
            // Square 1:1 preview with live safety stamp & caption pill
            AspectRatio(
              aspectRatio: 1.0,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(28),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (!kIsWeb)
                      Image.file(File(widget.photoPath), fit: BoxFit.cover)
                    else
                      Container(color: softBg),
                    Positioned(
                      top: 12,
                      left: 12,
                      right: 12,
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: badgeColor.withValues(alpha: 0.92),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              _selectedTag,
                              style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700),
                            ),
                          ),
                          if (widget.verifiedLiveCamera)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.6),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: const Text(
                                '✓ Camera thật',
                                style: TextStyle(color: Color(0xFF6EE7B7), fontSize: 11, fontWeight: FontWeight.w700),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Positioned(
                      left: 14,
                      right: 14,
                      bottom: 14,
                      child: TextField(
                        controller: _captionCtrl,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700),
                        decoration: InputDecoration(
                          hintText: 'Thêm lời nhắn bình an...',
                          hintStyle: const TextStyle(color: Colors.white60),
                          filled: true,
                          fillColor: Colors.black.withValues(alpha: 0.56),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(20),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _safetyTags.map((tag) {
                final selected = _selectedTag == tag;
                return ChoiceChip(
                  label: Text(
                    tag,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: selected ? Colors.white : textSecondary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  selected: selected,
                  selectedColor: AppColors.primary,
                  backgroundColor: softBg,
                  side: BorderSide(color: selected ? AppColors.primary : borderColor),
                  onSelected: (_) => setState(() => _selectedTag = tag),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: ChoiceChip(
                    label: const Text('Tất cả người bảo hộ'),
                    selected: _visibility == 'ALL_GUARDIANS',
                    selectedColor: isDark ? AppDarkColors.primarySoft : AppColors.primarySoft,
                    onSelected: (_) => setState(() => _visibility = 'ALL_GUARDIANS'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ChoiceChip(
                    label: const Text('Chỉ gia đình'),
                    selected: _visibility == 'FAMILY_ONLY',
                    selectedColor: isDark ? AppDarkColors.primarySoft : AppColors.primarySoft,
                    onSelected: (_) => setState(() => _visibility = 'FAMILY_ONLY'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _momentType == 'NEED_CHECK_IN'
                      ? const Color(0xFFF59E0B)
                      : AppColors.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                ),
                onPressed: () {
                  Navigator.pop(context, {
                    'caption': _captionCtrl.text.trim().isEmpty
                        ? 'Tôi đang bình an ✨'
                        : _captionCtrl.text.trim(),
                    'locationTag': _selectedTag,
                    'visibility': _visibility,
                    'momentType': _momentType,
                  });
                },
                icon: const Icon(Icons.send_rounded),
                label: Text(
                  _momentType == 'NEED_CHECK_IN'
                      ? 'Gửi tín hiệu Cần để ý tới người thân'
                      : 'Gửi Khoảnh khắc & Gia hạn điểm danh',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _modeChip(String type, String label, Color accent, bool isDark) {
    final selected = _momentType == type;
    return Expanded(
      child: GestureDetector(
        onTap: () => _selectMomentType(type),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            color: selected ? accent : (isDark ? AppDarkColors.cardSoft : AppColors.cardSoft),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? accent : (isDark ? AppDarkColors.border : AppColors.border),
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: selected ? Colors.white : (isDark ? AppDarkColors.textSecondary : AppColors.textSecondary),
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }
}
