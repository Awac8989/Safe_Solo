import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/app_theme.dart';
import '../../core/providers/app_provider.dart';
import '../../core/widgets/top_toast.dart';
import '../../services/friend_service.dart';
import '../../services/safe_call_service.dart';
import '../../services/watch_sync_manager.dart';
import 'universal_qr_scanner_screen.dart';

/// Nhóm 19 — Trung tâm Kết bạn thật (QR · SafeID · SĐT), Quản lý lời mời & Người bảo hộ SOS.
class FriendsHubPage extends StatefulWidget {
  const FriendsHubPage({super.key, this.initialTabIndex = 0});

  final int initialTabIndex;

  @override
  State<FriendsHubPage> createState() => _FriendsHubPageState();
}

class _FriendsHubPageState extends State<FriendsHubPage> with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  final TextEditingController _searchCtrl = TextEditingController();
  Map<String, dynamic>? _lookupResult;
  bool _isSearching = false;
  String? _searchError;
  String _selectedRelation = 'GUARDIAN_SOS';

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 2),
    );
    if (!WatchSyncManager.kIsTesting) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final app = context.read<AppProvider>();
        final uid = app.user?.id ?? '';
        if (uid.isNotEmpty) {
          FriendService.instance.bindSession(token: app.authToken, userId: uid);
          FriendService.instance.refreshAll(token: app.authToken, userId: uid);
        }
      });
    }
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _searchByIdOrPhone() async {
    final q = _searchCtrl.text.trim();
    if (q.isEmpty) return;
    final app = context.read<AppProvider>();
    setState(() {
      _isSearching = true;
      _searchError = null;
      _lookupResult = null;
    });
    try {
      final res = await FriendService.instance.lookupUser(
        q,
        token: app.authToken,
        userId: app.user?.id,
      );
      if (mounted) {
        setState(() {
          _lookupResult = res;
          _isSearching = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _searchError = e.toString().replaceFirst('Exception: ', '');
          _isSearching = false;
        });
      }
    }
  }

  void _callFriend(Map<String, dynamic> friend, SafeCallType type, {bool bypassFriendship = false}) {
    final me = context.read<AppProvider>().user;
    if (me == null) return;
    SafeCallService.instance.startOutgoingCall(
      callerId: me.id,
      callerName: me.name,
      callerPhone: me.phoneNumber,
      calleeId: (friend['id'] ?? '').toString(),
      calleeName: (friend['fullName'] ?? 'Người thân').toString(),
      calleePhone: (friend['phoneNumber'] ?? '').toString(),
      type: type,
      bypassFriendship: bypassFriendship || me.isAdmin,
      context: context,
    );
  }

  Future<void> _sendQuickPingSheet(Map<String, dynamic> friend) async {
    final me = context.read<AppProvider>().user;
    if (me == null) return;
    final friendId = (friend['id'] ?? '').toString();
    final friendName = (friend['fullName'] ?? 'Người thân').toString();

    const templates = [
      'Bạn đang ổn chứ? Chạm 1 lần báo bình an nhé! 💚',
      'Bạn đã về đến nhà an toàn chưa? 🏠',
      'Hôm nay nhớ uống thuốc & nghỉ ngơi đúng giờ nhé! 💊',
      'Mình vừa nhớ tới bạn, gửi một cái ôm ấm áp 🫂',
    ];

    final chosen = await showModalBottomSheet<String>(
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
              Text('👋 Hỏi thăm nhanh $friendName', style: AppTextStyles.title),
              const SizedBox(height: 4),
              Text(
                'Máy $friendName sẽ hiện thẻ trả lời 1 chạm mà không làm phiền',
                textAlign: TextAlign.center,
                style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
              ),
              const SizedBox(height: 12),
              for (final tpl in templates)
                ListTile(
                  leading: const Icon(Icons.waving_hand_rounded, color: AppColors.primary),
                  title: Text(tpl, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                  onTap: () => Navigator.pop(ctx, tpl),
                ),
            ],
          ),
        ),
      ),
    );

    if (chosen == null || !mounted) return;
    try {
      await FriendService.instance.sendSafetyPing(
        targetUserId: friendId,
        fromUserId: me.id,
        fromName: me.name,
        fromPhone: me.phoneNumber,
        message: chosen,
      );
      if (mounted) {
        TopToast.show(
          context,
          message: '👋 Đã gửi lời hỏi thăm tới $friendName!',
          icon: Icons.waving_hand_rounded,
        );
      }
    } catch (e) {
      if (mounted) {
        TopToast.show(context, message: 'Không thể gửi hỏi thăm: $e', icon: Icons.error_outline_rounded);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: FriendService.instance,
      builder: (context, _) {
        final svc = FriendService.instance;
        final pendingCount = svc.incomingRequests.length;
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final textPrimary = AppTheme.textPrimary(context);
        final textSecondary = AppTheme.textSecondary(context);

        return Scaffold(
          key: const Key('friends_hub_page'),
          backgroundColor: isDark ? AppDarkColors.background : AppColors.background,
          appBar: AppBar(
            backgroundColor: isDark ? AppDarkColors.surface : Colors.white,
            foregroundColor: textPrimary,
            iconTheme: IconThemeData(color: textPrimary),
            elevation: 0.5,
            title: Text(
              'Bạn bè & Người bảo hộ',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18, color: textPrimary),
            ),
            actions: [
              IconButton(
                key: const Key('friends_hub_scan_qr_btn'),
                tooltip: 'Quét mã QR kết bạn',
                icon: const Icon(Icons.qr_code_scanner_rounded, color: AppColors.primary),
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const UniversalQrScannerScreen()),
                  );
                },
              ),
            ],
            bottom: TabBar(
              controller: _tabCtrl,
              labelColor: AppColors.primary,
              unselectedLabelColor: textSecondary,
              indicatorColor: AppColors.primary,
              tabs: [
                Tab(text: 'Bạn bè (${svc.friends.length})'),
                Tab(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Flexible(
                        child: Text(
                          'Lời mời',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (pendingCount > 0) ...[
                        const SizedBox(width: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                          decoration: BoxDecoration(
                            color: AppColors.destructive,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '$pendingCount',
                            style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w800),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const Tab(text: 'QR & SafeID'),
              ],
            ),
          ),
          body: TabBarView(
            controller: _tabCtrl,
            children: [
              _buildFriendsListTab(svc),
              _buildRequestsTab(svc),
              _buildQrAndSearchTab(svc),
            ],
          ),
        );
      },
    );
  }

  Widget _buildFriendsListTab(FriendService svc) {
    if (svc.friends.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.qr_code_2_rounded, size: 58, color: AppColors.primary),
              const SizedBox(height: 12),
              Text('Chưa có bạn bè SafeSolo nào', style: AppTextStyles.title),
              const SizedBox(height: 6),
              Text(
                'Quét mã QR hoặc nhập SafeID / SĐT người thân để kết nối gọi điện, nhắn tin & bảo vệ nhau 24/7!',
                textAlign: TextAlign.center,
                style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: () => _tabCtrl.animateTo(2),
                icon: const Icon(Icons.person_add_alt_1_rounded),
                label: const Text('Kết bạn bằng QR / SafeID'),
              ),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: svc.refreshAll,
      child: ListView.separated(
        padding: const EdgeInsets.all(14),
        itemCount: svc.friends.length,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (_, idx) {
          final f = svc.friends[idx];
          final connId = (f['connectionId'] ?? '').toString();
          final name = (f['fullName'] ?? 'Người thân').toString();
          final safeId = (f['safeId'] ?? '').toString();
          final relType = (f['relationshipType'] ?? 'CLOSE_FRIEND').toString();
          final isOnline = f['isOnline'] == true;
          final isSleeping = f['isSleeping'] == true;
          final isFav = f['isFavorite'] == true;
          final badgeLabel = relType == 'GUARDIAN_SOS'
              ? '🛡️ Bảo hộ SOS'
              : relType == 'NEIGHBOR'
                  ? '🏘️ Hàng xóm'
                  : '🤝 Bạn thân';

          final isDark = Theme.of(context).brightness == Brightness.dark;
          return Container(
            key: Key('friend_card_${f['id']}'),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: isDark ? AppDarkColors.card : Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: relType == 'GUARDIAN_SOS'
                    ? AppColors.primary.withValues(alpha: 0.45)
                    : (isDark ? AppDarkColors.border : AppColors.border),
              ),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Stack(
                      children: [
                        CircleAvatar(
                          radius: 24,
                          backgroundColor: AppColors.primarySoft,
                          child: Text(
                            name.isNotEmpty ? name[0].toUpperCase() : 'S',
                            style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w800, fontSize: 18),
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
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTextStyles.title.copyWith(fontSize: 15.5),
                                ),
                              ),
                              if (isFav) ...[
                                const SizedBox(width: 4),
                                const Icon(Icons.star_rounded, color: Color(0xFFF59E0B), size: 16),
                              ],
                            ],
                          ),
                          const SizedBox(height: 3),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              _pill(badgeLabel, AppColors.primarySoft, AppColors.primary),
                              if (safeId.isNotEmpty)
                                _pill(safeId, const Color(0xFFF1F5F9), const Color(0xFF475569)),
                              if (isSleeping)
                                _pill('🌙 Đang ngủ', const Color(0xFFEDE9FE), const Color(0xFF6D28D9)),
                            ],
                          ),
                        ],
                      ),
                    ),
                    PopupMenuButton<String>(
                      iconColor: AppTheme.textSecondary(context),
                      onSelected: (value) async {
                        try {
                          if (value == 'toggle_fav') {
                            await svc.updateConnection(connectionId: connId, isFavorite: !isFav);
                          } else if (value == 'toggle_sos') {
                            await svc.updateConnection(
                              connectionId: connId,
                              relationshipType: relType == 'GUARDIAN_SOS' ? 'CLOSE_FRIEND' : 'GUARDIAN_SOS',
                            );
                          } else if (value == 'remove') {
                            await svc.removeConnection(connId);
                          }
                        } catch (e) {
                          if (mounted) {
                            TopToast.show(context, message: 'Lỗi cập nhật: $e', icon: Icons.error_outline_rounded);
                          }
                        }
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          value: 'toggle_fav',
                          child: Text(isFav ? 'Bỏ ghim Gọi nhanh Trang Chủ' : '⭐ Ghim lên Gọi nhanh Trang Chủ'),
                        ),
                        PopupMenuItem(
                          value: 'toggle_sos',
                          child: Text(
                            relType == 'GUARDIAN_SOS'
                                ? 'Chuyển thành Bạn thân'
                                : '🛡️ Đặt làm Người bảo hộ SOS',
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'remove',
                          child: Text('Hủy kết bạn', style: TextStyle(color: AppColors.destructive)),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    _actionChip(
                      icon: Icons.call_rounded,
                      label: 'Gọi',
                      color: const Color(0xFF10B981),
                      onTap: () => _callFriend(f, SafeCallType.voice),
                    ),
                    const SizedBox(width: 6),
                    _actionChip(
                      icon: Icons.videocam_rounded,
                      label: 'Video',
                      color: const Color(0xFF2563EB),
                      onTap: () => _callFriend(f, SafeCallType.video),
                    ),
                    const SizedBox(width: 6),
                    _actionChip(
                      icon: Icons.chat_bubble_rounded,
                      label: 'Nhắn',
                      color: const Color(0xFF0F172A),
                      onTap: () {
                        Navigator.of(context).pop();
                        context.read<AppProvider>().requestOpenMessagesTab(
                              targetUserId: (f['id'] ?? '').toString(),
                              targetName: name,
                            );
                      },
                    ),
                    const SizedBox(width: 6),
                    _actionChip(
                      icon: Icons.waving_hand_rounded,
                      label: 'Hỏi thăm',
                      color: const Color(0xFFD97706),
                      onTap: () => _sendQuickPingSheet(f),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildRequestsTab(FriendService svc) {
    if (svc.incomingRequests.isEmpty && svc.outgoingRequests.isEmpty) {
      return Center(
        child: Text(
          'Không có lời mời kết bạn nào đang chờ.',
          style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        if (svc.incomingRequests.isNotEmpty) ...[
          Text('Lời mời gửi đến bạn', style: AppTextStyles.title),
          const SizedBox(height: 10),
          for (final req in svc.incomingRequests) ...[
            Container(
              key: Key('incoming_req_${req['connectionId']}'),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Theme.of(context).brightness == Brightness.dark
                    ? AppDarkColors.card
                    : Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.primary.withValues(alpha: 0.4)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        backgroundColor: AppColors.primarySoft,
                        child: Text(
                          (req['fullName'] ?? 'S').toString()[0].toUpperCase(),
                          style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w800),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              (req['fullName'] ?? 'Người dùng').toString(),
                              style: AppTextStyles.title.copyWith(
                                color: AppTextStyles.textPrimary(context),
                              ),
                            ),
                            Text(
                              '${req['safeId'] ?? ''} · ${req['relationshipLabel'] ?? ''}',
                              style: AppTextStyles.caption.copyWith(
                                color: AppTextStyles.textSecondary(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => svc.respondToRequest(
                            connectionId: (req['connectionId'] ?? '').toString(),
                            action: 'REJECT',
                          ),
                          child: const Text('Từ chối'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton(
                          onPressed: () async {
                            await svc.respondToRequest(
                              connectionId: (req['connectionId'] ?? '').toString(),
                              action: 'ACCEPT',
                            );
                            if (mounted) {
                              TopToast.show(
                                context,
                                message: '✅ Đã chấp nhận kết bạn với ${req['fullName']}!',
                                icon: Icons.check_circle_rounded,
                              );
                            }
                          },
                          child: const Text('Chấp nhận'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],
        ],
        if (svc.outgoingRequests.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('Lời mời bạn đã gửi', style: AppTextStyles.title),
          const SizedBox(height: 8),
          for (final req in svc.outgoingRequests) ...[
            ListTile(
              tileColor: Theme.of(context).brightness == Brightness.dark ? AppDarkColors.card : Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                  color: Theme.of(context).brightness == Brightness.dark ? AppDarkColors.border : AppColors.border,
                ),
              ),
              title: Text(
                (req['fullName'] ?? '').toString(),
                style: TextStyle(fontWeight: FontWeight.w700, color: AppTheme.textPrimary(context)),
              ),
              subtitle: Text(
                '${req['safeId'] ?? ''} · Đang chờ xác nhận',
                style: TextStyle(color: AppTheme.textSecondary(context)),
              ),
              trailing: TextButton(
                onPressed: () => svc.removeConnection((req['connectionId'] ?? '').toString()),
                child: const Text('Thu hồi', style: TextStyle(color: AppColors.destructive)),
              ),
            ),
            const SizedBox(height: 8),
          ],
        ],
      ],
    );
  }

  Widget _buildQrAndSearchTab(FriendService svc) {
    final app = context.watch<AppProvider>();
    final me = app.user;
    final hasRealSafeId = svc.mySafeId.isNotEmpty;
    final safeId = hasRealSafeId ? svc.mySafeId : '';
    final qrData = svc.myQrPayload.isNotEmpty
        ? svc.myQrPayload
        : (hasRealSafeId ? 'safesolo://connect?id=$safeId' : '');

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (svc.lastError != null && !hasRealSafeId) ...[
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.destructive.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.destructive.withValues(alpha: 0.4)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  svc.lastError!,
                  style: const TextStyle(color: AppColors.destructive, fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    ElevatedButton.icon(
                      onPressed: () => svc.refreshAll(token: app.authToken, userId: me?.id),
                      icon: const Icon(Icons.refresh_rounded, size: 16),
                      label: const Text('Thử tải lại', style: TextStyle(fontSize: 12)),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: () async {
                        await app.signOut();
                        if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
                      },
                      icon: const Icon(Icons.logout_rounded, size: 16),
                      label: const Text('Đăng nhập lại', style: TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
        // Personal QR Card
        Container(
          key: const Key('my_safeid_qr_card'),
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF0F172A), Color(0xFF1E293B)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(26),
          ),
          child: Column(
            children: [
              Text(
                me?.name ?? 'Tài khoản SafeSolo',
                style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900),
              ),
              if (me?.phoneNumber.isNotEmpty == true) ...[
                const SizedBox(height: 2),
                Text(
                  me!.phoneNumber,
                  style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
              ],
              const SizedBox(height: 4),
              const Text(
                'Đưa mã QR này để người thân quét kết bạn & gọi ngay',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white60, fontSize: 12),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: qrData.isNotEmpty
                    ? QrImageView(
                        data: qrData,
                        version: QrVersions.auto,
                        size: 204,
                        backgroundColor: Colors.white,
                      )
                    : SizedBox(
                        width: 204,
                        height: 204,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const CircularProgressIndicator(color: AppColors.primary),
                            const SizedBox(height: 12),
                            TextButton(
                              onPressed: () => svc.refreshAll(token: app.authToken, userId: me?.id),
                              child: const Text('Đang tải mã QR... Bấm thử lại'),
                            ),
                          ],
                        ),
                      ),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      hasRealSafeId ? 'SafeID: $safeId' : 'Đang đồng bộ SafeID...',
                      key: const Key('my_safeid_text'),
                      style: const TextStyle(
                        color: Color(0xFF34D399),
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.0,
                      ),
                    ),
                  ),
                  if (hasRealSafeId) ...[
                    const SizedBox(width: 8),
                    IconButton(
                      tooltip: 'Sao chép SafeID',
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: safeId));
                        TopToast.show(context, message: 'Đã sao chép SafeID $safeId!', icon: Icons.copy_rounded);
                      },
                      icon: const Icon(Icons.copy_rounded, color: Colors.white70, size: 20),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  key: const Key('open_qr_scanner_from_card_btn'),
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => const UniversalQrScannerScreen()),
                    );
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  icon: const Icon(Icons.qr_code_scanner_rounded),
                  label: const Text('Quét mã QR bạn bè ngay', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        // Search by SafeID / Phone / Email
        Text('Tìm & Kết bạn theo SafeID, SĐT hoặc Email', style: AppTextStyles.title),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const Key('friend_lookup_input'),
                controller: _searchCtrl,
                style: TextStyle(color: AppTheme.textPrimary(context)),
                decoration: InputDecoration(
                  hintText: 'Nhập SafeID, SĐT hoặc Email...',
                  filled: true,
                  fillColor: Theme.of(context).brightness == Brightness.dark ? AppDarkColors.input : Colors.white,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                ),
                onSubmitted: (_) => _searchByIdOrPhone(),
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              key: const Key('friend_lookup_btn'),
              onPressed: _isSearching ? null : _searchByIdOrPhone,
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              child: _isSearching
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Tìm'),
            ),
          ],
        ),
        if (_searchError != null) ...[
          const SizedBox(height: 10),
          Text(_searchError!, style: const TextStyle(color: AppColors.destructive, fontSize: 13)),
        ],
        if (_lookupResult != null) ...[
          const SizedBox(height: 12),
          _buildLookupCard(_lookupResult!),
        ],
      ],
    );
  }

  Widget _buildLookupCard(Map<String, dynamic> lookup) {
    final u = Map<String, dynamic>.from(lookup['user'] as Map? ?? const {});
    final status = (lookup['relationStatus'] ?? 'NONE').toString();
    final isAdminDirect = (lookup['isAdminDirect'] == true ||
            lookup['canDirectCommunicate'] == true ||
            (context.read<AppProvider>().user?.isAdmin ?? false)) &&
        status != 'SELF' &&
        status != 'BLOCKED';
    final name = (u['fullName'] ?? 'Người dùng SafeSolo').toString();
    final safeId = (u['safeId'] ?? '').toString();
    final phone = (u['phoneNumber'] ?? '').toString();
    final email = (u['email'] ?? '').toString();
    final subLabel = [safeId, phone.isNotEmpty ? phone : email].where((e) => e.isNotEmpty).join(' · ');

    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? AppDarkColors.card : Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundColor: AppColors.primary,
                child: Text(name[0].toUpperCase(), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: AppTextStyles.title.copyWith(
                        color: AppTextStyles.textPrimary(context),
                      ),
                    ),
                    Text(
                      subLabel.isNotEmpty ? subLabel : safeId,
                      style: AppTextStyles.caption.copyWith(
                        color: AppTextStyles.textSecondary(context),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (status != 'ACCEPTED' && isAdminDirect) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(999),
              ),
              child: const Text(
                '🛡️ Đặc quyền Admin · Nhắn tin & gọi không cần kết bạn',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppColors.primary),
              ),
            ),
          ],
          if (status == 'ACCEPTED' || isAdminDirect)
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => _callFriend(u, SafeCallType.voice, bypassFriendship: isAdminDirect),
                    icon: const Icon(Icons.call_rounded, size: 17),
                    label: const Text('Gọi thoại'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.of(context).pop();
                      context.read<AppProvider>().requestOpenMessagesTab(
                            targetUserId: (u['id'] ?? '').toString(),
                            targetName: name,
                          );
                    },
                    icon: const Icon(Icons.chat_bubble_rounded, size: 17),
                    label: const Text('Nhắn tin'),
                  ),
                ),
              ],
            )
          else if (status == 'PENDING_OUTGOING')
            const Text('⏳ Đã gửi lời mời kết bạn, đang chờ xác nhận.', style: TextStyle(color: AppColors.warning, fontWeight: FontWeight.w700))
          else if (status != 'SELF') ...[
            Wrap(
              spacing: 6,
              children: [
                ChoiceChip(
                  label: const Text('🛡️ Bảo hộ SOS', style: TextStyle(fontSize: 11.5)),
                  selected: _selectedRelation == 'GUARDIAN_SOS',
                  onSelected: (_) => setState(() => _selectedRelation = 'GUARDIAN_SOS'),
                ),
                ChoiceChip(
                  label: const Text('🤝 Bạn thân', style: TextStyle(fontSize: 11.5)),
                  selected: _selectedRelation == 'CLOSE_FRIEND',
                  onSelected: (_) => setState(() => _selectedRelation = 'CLOSE_FRIEND'),
                ),
                ChoiceChip(
                  label: const Text('🏘️ Hàng xóm', style: TextStyle(fontSize: 11.5)),
                  selected: _selectedRelation == 'NEIGHBOR',
                  onSelected: (_) => setState(() => _selectedRelation = 'NEIGHBOR'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () async {
                  final app = context.read<AppProvider>();
                  try {
                    await FriendService.instance.sendFriendRequest(
                      targetUserId: (u['id'] ?? '').toString(),
                      relationshipType: _selectedRelation,
                      connectedVia: 'SAFE_ID',
                      token: app.authToken,
                      userId: app.user?.id,
                    );
                    if (mounted) {
                      TopToast.show(context, message: '📨 Đã gửi lời mời kết bạn tới $name!', icon: Icons.person_add_alt_1_rounded);
                      _searchByIdOrPhone();
                    }
                  } catch (e) {
                    if (mounted) {
                      TopToast.show(context, message: 'Lỗi: $e', icon: Icons.error_outline_rounded);
                    }
                  }
                },
                icon: const Icon(Icons.person_add_alt_1_rounded),
                label: const Text('Gửi lời mời kết bạn'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _pill(String label, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Text(label, style: TextStyle(color: fg, fontSize: 10.5, fontWeight: FontWeight.w700)),
    );
  }

  Widget _actionChip({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: color, size: 17),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: color, fontSize: 10.5, fontWeight: FontWeight.w800),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
