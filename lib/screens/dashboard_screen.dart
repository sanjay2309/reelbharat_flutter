import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/widgets/exit_confirm_dialog.dart';
import '../widgets/home_bottom_nav.dart';
import 'home_screen.dart';
import 'search_screen.dart';
import 'create_reel_screen.dart';
import 'chat_list_screen.dart';
import 'profile_screen.dart';

/// Single dashboard with common bottom bar. Tab change = only content change, no new screen.
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key, this.initialIndex = 0});

  final int initialIndex;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  late int _currentIndex;

  @override
  void initState() {
    super.initState();
    var idx = widget.initialIndex.clamp(0, 4);
    // Index 2 is the Create tab: body is empty (create opens as a pushed route).
    // Deep-linking with initialIndex: 2 would otherwise show a blank screen.
    if (idx == 2) {
      _currentIndex = 0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _openCreateReel();
      });
    } else {
      _currentIndex = idx;
    }
  }

  void _goToTab(int index) {
    if (index == 2) {
      _openCreateReel();
      return;
    }
    if (index >= 0 && index <= 4) {
      setState(() => _currentIndex = index);
    }
  }

  void _openCreateReel() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => const CreateReelScreen(embedInDashboard: false),
      ),
    );
  }

  Future<void> _onPopInvoked(bool didPop) async {
    if (didPop) return;
    if (_currentIndex != 0) {
      setState(() => _currentIndex = 0);
      return;
    }
    final shouldExit = await ExitConfirmDialog.show();
    if (shouldExit == true && mounted) {
      SystemNavigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) => _onPopInvoked(didPop),
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: IndexedStack(
          index: _currentIndex,
          children: [
            HomeScreen(embedInDashboard: true, tabActive: _currentIndex == 0),
            SearchScreen(embedInDashboard: true, onSwitchTab: _goToTab),
            const SizedBox.shrink(),
            ChatListScreen(embedInDashboard: true, onSwitchTab: _goToTab),
            ProfileScreen(
              embedInDashboard: true,
              onSwitchTab: _goToTab,
              tabActive: _currentIndex == 4,
            ),
          ],
        ),
        bottomNavigationBar: HomeBottomNav(
          currentIndex: _currentIndex,
          onTabSelected: (index) {
            if (index == 2) {
              _openCreateReel();
              return;
            }
            setState(() => _currentIndex = index);
          },
        ),
      ),
    );
  }
}
