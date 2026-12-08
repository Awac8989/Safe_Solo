import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/app_theme.dart';
import '../../../core/constants.dart';
import '../../../services/chat_service.dart';
import '../../../services/watch_sync_manager.dart';
import 'chat_message_enhancements.dart';

/// Nhóm 50: Hộp thoại Thông tin, Tìm kiếm, Kho Lưu trữ (Ảnh/Video/Link/Theo ngày) & 5 Chủ đề Phòng chat.
Future<void> showChatHistoryVaultSheet(
  BuildContext context, {
  required String roomId,
  required String roomTitle,
  required String currentThemeId,
  String? token,
  String? userId,
  Map<String, dynamic>? initialSummary,
  List<Map<String, dynamic>>? initialVaultItems,
  required void Function(String messageId) onJumpToMessage,
  required Future<void> Function(String themeId) onSelectTheme,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _ChatHistoryVaultSheet(
      roomId: roomId,
      roomTitle: roomTitle,
      currentThemeId: currentThemeId,
      token: token,
      userId: userId,
      initialSummary: initialSummary,
      initialVaultItems: initialVaultItems,
      onJumpToMessage: onJumpToMessage,
      onSelectTheme: onSelectTheme,
    ),
  );
}

class _ChatHistoryVaultSheet extends StatefulWidget {
  const _ChatHistoryVaultSheet({
    required this.roomId,
    required this.roomTitle,
    required this.currentThemeId,
    this.token,
    this.userId,
    this.initialSummary,
    this.initialVaultItems,
    required this.onJumpToMessage,
    required this.onSelectTheme,
  });

  final String roomId;
  final String roomTitle;
  final String currentThemeId;
  final String? token;
  final String? userId;
  final Map<String, dynamic>? initialSummary;
  final List<Map<String, dynamic>>? initialVaultItems;
  final void Function(String messageId) onJumpToMessage;
  final Future<void> Function(String themeId) onSelectTheme;

  @override
  State<_ChatHistoryVaultSheet> createState() => _ChatHistoryVaultSheetState();
}

class _ChatHistoryVaultSheetState extends State<_ChatHistoryVaultSheet>
    with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;
  final _searchCtrl = TextEditingController();

  late String _selectedThemeId;
  Map<String, dynamic>? _summary;
  List<Map<String, dynamic>> _vaultItems = [];
  List<Map<String, dynamic>> _searchResults = [];
  bool _loadingVault = false;
  bool _searching = false;
  String _activeTab = 'MEDIA';

  @override
  void initState() {
    super.initState();
    _selectedThemeId = widget.currentThemeId;
    _summary = widget.initialSummary;
    _vaultItems = List<Map<String, dynamic>>.from(widget.initialVaultItems ?? const []);
    _tabCtrl = TabController(length: 4, vsync: this);
    _tabCtrl.addListener(() {
      if (_tabCtrl.indexIsChanging) return;
      final tabs = ['MEDIA', 'VIDEO', 'LINK', 'TIMELINE'];
      final next = tabs[_tabCtrl.index];
      if (next != _activeTab) {
        setState(() => _activeTab = next);
        if (next != 'TIMELINE') {
          _loadVaultTab(next);
        }
      }
    });
    if (!WatchSyncManager.kIsTesting && widget.initialSummary == null) {
      _loadInitial();
    }
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadInitial() async {
    setState(() => _loadingVault = true);
    try {
      final results = await Future.wait([
        ChatService.instance
            .getRoomHistorySummary(roomId: widget.roomId, token: widget.token, userId: widget.userId)
            .catchError((_) => <String, dynamic>{}),
        ChatService.instance
            .getRoomMediaVault(roomId: widget.roomId, tab: 'MEDIA', token: widget.token, userId: widget.userId)
            .catchError((_) => <Map<String, dynamic>>[]),
      ]);
      if (!mounted) return;
      setState(() {
        final s = results[0] as Map<String, dynamic>;
        if (s.isNotEmpty) _summary = s;
        _vaultItems = results[1] as List<Map<String, dynamic>>;
        _loadingVault = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingVault = false);
    }
  }

  Future<void> _loadVaultTab(String tab) async {
    if (WatchSyncManager.kIsTesting) return;
    setState(() => _loadingVault = true);
    try {
      final items = await ChatService.instance.getRoomMediaVault(
        roomId: widget.roomId,
        tab: tab,
        token: widget.token,
        userId: widget.userId,
      );
      if (!mounted) return;
      setState(() {
        _vaultItems = items;
        _loadingVault = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingVault = false);
    }
  }

  Future<void> _runSearch(String query) async {
    final clean = query.trim();
    if (clean.isEmpty) {
      setState(() {
        _searchResults = [];
        _searching = false;
      });
      return;
    }
    if (WatchSyncManager.kIsTesting) {
      setState(() {
        _searchResults = _vaultItems
            .where((m) => (m['content'] ?? '').toString().toLowerCase().contains(clean.toLowerCase()))
            .toList();
      });
      return;
    }
    setState(() => _searching = true);
    try {
      final res = await ChatService.instance.searchRoomMessages(
        roomId: widget.roomId,
        query: clean,
        token: widget.token,
        userId: widget.userId,
      );
      if (!mounted) return;
      setState(() {
        _searchResults = res;
        _searching = false;
      });
    } catch (_) {
      if (mounted) setState(() => _searching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? AppDarkColors.surfaceElevated : AppColors.surface;
    final cardBg = isDark ? AppDarkColors.input : AppColors.backgroundAlt;
    final borderCol = isDark ? AppDarkColors.border : AppColors.border;
    final textPri = AppTheme.textPrimary(context);
    final textSec = AppTheme.textSecondary(context);

    final totalMsgs = (_summary?['totalMessages'] as num?)?.toInt() ?? 0;
    final videoCount = (_summary?['videoCount'] as num?)?.toInt() ?? 0;
    final timelineDays = (_summary?['timelineDays'] as List?)
            ?.whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList() ??
        const <Map<String, dynamic>>[];

    return DraggableScrollableSheet(
      initialChildSize: 0.86,
      minChildSize: 0.5,
      maxChildSize: 0.96,
      expand: false,
      builder: (_, scrollCtrl) => Container(
        key: const Key('chat_history_vault_sheet'),
        decoration: BoxDecoration(
          color: sheetBg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border.all(color: borderCol),
        ),
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: borderCol,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Lịch sử & Kho lưu trữ',
                          style: AppTextStyles.h3.copyWith(color: textPri),
                        ),
                        Text(
                          '${widget.roomTitle} · $totalMsgs tin nhắn · $videoCount video',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.caption.copyWith(color: textSec),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close_rounded, color: textSec),
                  ),
                ],
              ),
            ),

            // Search bar
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                key: const Key('vault_search_input'),
                controller: _searchCtrl,
                style: TextStyle(color: textPri, fontSize: 13.5),
                onSubmitted: _runSearch,
                onChanged: (v) {
                  if (v.trim().isEmpty) {
                    setState(() => _searchResults = []);
                  }
                },
                decoration: InputDecoration(
                  hintText: 'Tìm tin nhắn cũ theo từ khóa...',
                  prefixIcon: const Icon(Icons.search_rounded, size: 20),
                  suffixIcon: IconButton(
                    onPressed: () => _runSearch(_searchCtrl.text),
                    icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                  ),
                  filled: true,
                  fillColor: cardBg,
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: borderCol),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),

            // 5 Chat Themes Picker
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SizedBox(
                key: const Key('chat_theme_picker'),
                height: 36,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: ChatRoomThemePalette.all.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, idx) {
                    final theme = ChatRoomThemePalette.all[idx];
                    final selected = theme.id == _selectedThemeId;
                    return ChoiceChip(
                      key: Key('chat_theme_chip_${theme.id}'),
                      label: Text(
                        '${theme.emoji} ${theme.name}',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: selected ? Colors.white : textPri,
                        ),
                      ),
                      selected: selected,
                      selectedColor: theme.accentColor,
                      onSelected: (_) async {
                        setState(() => _selectedThemeId = theme.id);
                        await widget.onSelectTheme(theme.id);
                      },
                    );
                  },
                ),
              ),
            ),
            const SizedBox(height: 8),

            // Search results override OR 4-tab Vault
            if (_searchCtrl.text.trim().isNotEmpty) ...[
              Expanded(
                child: _searching
                    ? const Center(child: CircularProgressIndicator())
                    : _searchResults.isEmpty
                        ? Center(
                            child: Text(
                              'Không tìm thấy tin nhắn khớp "${_searchCtrl.text.trim()}".',
                              style: TextStyle(color: textSec, fontSize: 13),
                            ),
                          )
                        : ListView.separated(
                            controller: scrollCtrl,
                            padding: const EdgeInsets.all(16),
                            itemCount: _searchResults.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 8),
                            itemBuilder: (_, idx) {
                              final m = _searchResults[idx];
                              final mid = (m['id'] ?? m['_id'] ?? '').toString();
                              final dt = DateTime.tryParse((m['createdAt'] ?? '').toString());
                              return ListTile(
                                tileColor: cardBg,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                title: Text(
                                  (m['content'] ?? '').toString(),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: textPri, fontSize: 13.5, fontWeight: FontWeight.w600),
                                ),
                                subtitle: Text(
                                  '${m['senderName'] ?? 'Thành viên'}${dt != null ? ' · ${formatChatDateHeader(dt)} ${formatChatClockTime(dt)}' : ''}',
                                  style: TextStyle(color: textSec, fontSize: 11.5),
                                ),
                                trailing: const Icon(Icons.subdirectory_arrow_right_rounded, size: 18),
                                onTap: () {
                                  Navigator.of(context).pop();
                                  widget.onJumpToMessage(mid);
                                },
                              );
                            },
                          ),
              ),
            ] else ...[
              TabBar(
                controller: _tabCtrl,
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                labelStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                tabs: const [
                  Tab(text: 'Ảnh & Video'),
                  Tab(text: 'Video chia sẻ'),
                  Tab(text: 'Liên kết'),
                  Tab(text: 'Theo ngày'),
                ],
              ),
              Expanded(
                child: _activeTab == 'TIMELINE'
                    ? _buildTimelineList(timelineDays, cardBg, textPri, textSec, scrollCtrl)
                    : _loadingVault
                        ? const Center(child: CircularProgressIndicator())
                        : _buildVaultItemsList(cardBg, borderCol, textPri, textSec, scrollCtrl),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildTimelineList(
    List<Map<String, dynamic>> days,
    Color cardBg,
    Color textPri,
    Color textSec,
    ScrollController scrollCtrl,
  ) {
    if (days.isEmpty) {
      return Center(
        child: Text(
          'Chưa có mốc lịch sử nào trong cuộc trò chuyện này.',
          style: TextStyle(color: textSec, fontSize: 13),
        ),
      );
    }
    return ListView.separated(
      controller: scrollCtrl,
      padding: const EdgeInsets.all(16),
      itemCount: days.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final d = days[idx];
        final dateStr = (d['date'] ?? '').toString();
        final count = (d['count'] as num?)?.toInt() ?? 0;
        final firstId = (d['firstMessageId'] ?? '').toString();
        return ListTile(
          tileColor: cardBg,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          leading: const CircleAvatar(
            radius: 18,
            backgroundColor: Color(0x22059669),
            child: Icon(Icons.history_rounded, color: AppColors.primary, size: 19),
          ),
          title: Text(dateStr, style: TextStyle(color: textPri, fontWeight: FontWeight.w800, fontSize: 14)),
          subtitle: Text('$count tin nhắn trong ngày', style: TextStyle(color: textSec, fontSize: 12)),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () {
            Navigator.of(context).pop();
            if (firstId.isNotEmpty) widget.onJumpToMessage(firstId);
          },
        );
      },
    );
  }

  Widget _buildVaultItemsList(
    Color cardBg,
    Color borderCol,
    Color textPri,
    Color textSec,
    ScrollController scrollCtrl,
  ) {
    if (_vaultItems.isEmpty) {
      return Center(
        child: Text(
          'Chưa có mục nào trong kho lưu trữ này.',
          style: TextStyle(color: textSec, fontSize: 13),
        ),
      );
    }

    if (_activeTab == 'MEDIA') {
      return GridView.builder(
        controller: scrollCtrl,
        padding: const EdgeInsets.all(14),
        itemCount: _vaultItems.length,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
        ),
        itemBuilder: (_, idx) {
          final m = _vaultItems[idx];
          final mid = (m['id'] ?? m['_id'] ?? '').toString();
          final type = (m['messageType'] ?? '').toString().toUpperCase();
          final url = AppConstants.resolveMediaUrl((m['content'] ?? '').toString());
          return InkWell(
            onTap: () {
              Navigator.of(context).pop();
              widget.onJumpToMessage(mid);
            },
            borderRadius: BorderRadius.circular(12),
            child: Container(
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: borderCol),
              ),
              clipBehavior: Clip.antiAlias,
              child: type == 'VIDEO'
                  ? const Center(child: Icon(Icons.play_circle_fill_rounded, size: 36, color: AppColors.primary))
                  : Image.network(
                      url,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const Icon(Icons.image_outlined, size: 28),
                    ),
            ),
          );
        },
      );
    }

    return ListView.separated(
      controller: scrollCtrl,
      padding: const EdgeInsets.all(16),
      itemCount: _vaultItems.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final m = _vaultItems[idx];
        final mid = (m['id'] ?? m['_id'] ?? '').toString();
        final meta = m['metadata'] is Map ? Map<String, dynamic>.from(m['metadata'] as Map) : const {};
        final title = (meta['title'] ?? m['content'] ?? 'Video / Liên kết').toString();
        final site = (meta['siteName'] ?? meta['platform'] ?? 'Liên kết').toString();
        final url = (meta['url'] ?? m['content'] ?? '').toString();
        return ListTile(
          tileColor: cardBg,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          leading: CircleAvatar(
            radius: 18,
            backgroundColor: AppColors.primary.withValues(alpha: 0.14),
            child: Icon(
              _activeTab == 'VIDEO' ? Icons.smart_display_rounded : Icons.link_rounded,
              color: AppColors.primary,
              size: 19,
            ),
          ),
          title: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: textPri, fontWeight: FontWeight.w700, fontSize: 13.5),
          ),
          subtitle: Text(
            '$site · ${m['senderName'] ?? ''}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: textSec, fontSize: 11.5),
          ),
          trailing: IconButton(
            icon: const Icon(Icons.open_in_new_rounded, size: 18),
            onPressed: () async {
              final uri = Uri.tryParse(url);
              if (uri != null && await canLaunchUrl(uri)) {
                await launchUrl(uri, mode: LaunchMode.externalApplication);
              }
            },
          ),
          onTap: () {
            Navigator.of(context).pop();
            widget.onJumpToMessage(mid);
          },
        );
      },
    );
  }
}
