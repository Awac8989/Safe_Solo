import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../views/circle/circle_page.dart';
import '../../views/emergency/widgets/solocare_floating_orb.dart';
import '../../views/heroes/heroes_page.dart';
import '../../views/home/home_page.dart';
import '../../views/messenger/messenger_page.dart';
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
  void dispose() {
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
