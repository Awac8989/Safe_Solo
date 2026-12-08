import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../services/api_service.dart';
import '../../services/native_share_receiver_service.dart';
import '../../services/offline_sync_engine.dart';
import '../../views/circle/circle_page.dart';
import '../../views/emergency/widgets/solocare_floating_orb.dart';
import '../../views/heroes/heroes_page.dart';
import '../../views/home/home_page.dart';
import '../../views/messenger/messenger_page.dart';
import '../../views/messenger/widgets/incoming_share_picker_sheet.dart';
import '../../views/settings/settings_page.dart';
import '../providers/app_provider.dart';
import 'custom_bottom_nav.dart';

class MainNavigation extends StatefulWidget {
  const MainNavigation({super.key});

  @override
  State<MainNavigation> createState() => _MainNavigationState();
}

class _MainNavigationState extends State<MainNavigation> {
  final PageController _pageController = PageController();
  BottomTab _active = BottomTab.home;

  late final List<Widget> _pages = const [
    HomePage(),
    CirclePage(),
    MessengerPage(),
    HeroesPage(),
    SettingsPage(),
  ];

  @override
  void initState() {
    super.initState();
    NativeShareReceiverService.instance.attach(_onIncomingCrossAppShare);
  }

  void _onIncomingCrossAppShare(IncomingSharePayload payload) {
    if (!mounted) return;
    final provider = context.read<AppProvider>();
    // Bảo vệ tuyệt đối Máy tính Ẩn (Nhóm 49): không bao giờ bung Share Sheet khi đang Stealth Mode
    if (provider.security.stealthMode) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showIncomingSharePickerSheet(context, payload: payload);
    });
  }

  @override
  void dispose() {
    NativeShareReceiverService.instance.detach();
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _changeTab(BottomTab tab) async {
    setState(() => _active = tab);
    await _pageController.animateToPage(
      BottomTab.values.indexOf(tab),
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final requestedIdx = context.select<AppProvider, int?>((p) => p.requestedTabIndex);
    if (requestedIdx != null && requestedIdx >= 0 && requestedIdx < BottomTab.values.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final consumed = context.read<AppProvider>().consumeRequestedTabIndex();
        if (consumed != null && consumed >= 0 && consumed < BottomTab.values.length) {
          _changeTab(BottomTab.values[consumed]);
        }
      });
    }

    return Scaffold(
      extendBody: false,
      body: Stack(
        children: [
          PageView(
            controller: _pageController,
            physics: const NeverScrollableScrollPhysics(),
            children: _pages,
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: ValueListenableBuilder<bool>(
              valueListenable: OfflineSyncEngine.instance.authExpired,
              builder: (context, isAuthExpired, _) {
                if (isAuthExpired) {
                  return SafeArea(
                    bottom: false,
                    child: Semantics(
                      liveRegion: true,
                      label: 'Phiên đăng nhập đã hết hạn, cần gia hạn hoặc đăng nhập lại',
                      child: Material(
                        key: const Key('global_auth_expired_banner'),
                        color: const Color(0xFF991B1B),
                        elevation: 2,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          child: Row(
                            children: [
                              const Icon(Icons.lock_clock_rounded, color: Colors.white, size: 16),
                              const SizedBox(width: 8),
                              const Expanded(
                                child: Text(
                                  'Phiên đăng nhập hết hạn · Cần gia hạn để đồng bộ an toàn',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              TextButton(
                                onPressed: () async {
                                  final fresh = await ApiService.refreshTokenSingleFlight();
                                  if (fresh != null && fresh.isNotEmpty) {
                                    OfflineSyncEngine.instance.authExpired.value = false;
                                    await OfflineSyncEngine.instance.flushQueue();
                                  }
                                },
                                style: TextButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  minimumSize: const Size(48, 28),
                                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                ),
                                child: const Text(
                                  'Gia hạn',
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }
                return ValueListenableBuilder<bool>(
                  valueListenable: OfflineSyncEngine.instance.isOfflineMode,
                  builder: (context, isOffline, _) {
                    return ValueListenableBuilder<int>(
                      valueListenable: OfflineSyncEngine.instance.pendingCount,
                      builder: (context, pending, _) {
                        if (!isOffline && pending <= 0) {
                          return const SizedBox.shrink();
                        }
                        return SafeArea(
                          bottom: false,
                          child: Semantics(
                            liveRegion: true,
                            label: isOffline
                                ? 'Đang ngoại tuyến, $pending mục chờ đồng bộ'
                                : 'Đang đồng bộ $pending mục ngoại tuyến',
                            child: Material(
                              key: const Key('global_offline_banner'),
                              color: const Color(0xFF92400E),
                              elevation: 2,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                child: Row(
                                  children: [
                                    const Icon(Icons.wifi_off_rounded, color: Colors.white, size: 16),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        isOffline
                                            ? (pending > 0
                                                ? 'Ngoại tuyến · $pending thao tác chờ đồng bộ'
                                                : 'Đang ngoại tuyến · Đang dùng dữ liệu lưu tạm')
                                            : 'Đang đồng bộ $pending mục đã xếp hàng...',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    TextButton(
                                      onPressed: () => OfflineSyncEngine.instance.flushQueue(),
                                      style: TextButton.styleFrom(
                                        foregroundColor: Colors.white,
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                        minimumSize: const Size(48, 28),
                                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                      ),
                                      child: const Text(
                                        'Thử lại',
                                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    );
                  },
                );
              },
            ),
          ),
          SoloCareFloatingOrb(activeTab: _active),
        ],
      ),
      bottomNavigationBar: CustomBottomNav(
        active: _active,
        onChanged: _changeTab,
      ),
    );
  }
}
