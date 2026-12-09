import 'package:go_router/go_router.dart';
import 'package:golpo/shell/golpo_navigation_bar.dart';
import 'package:material_ui/material_ui.dart';

/// Scaffold around the active branch with the primary navigation bar.
class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  void _select(int index) {
    final reselected = index == navigationShell.currentIndex;
    if (reselected) {
      // Also drops routes pushed imperatively onto the branch navigator.
      navigationShell.route.branches[index].navigatorKey.currentState?.popUntil(
        (route) => route.isFirst,
      );
    }
    navigationShell.goBranch(index, initialLocation: reselected);
  }

  @override
  Widget build(BuildContext context) {
    // Predictive-back compatible: at a non-default branch root (a pushed route
    // inside the branch pops first) system back switches to the default tab
    // instead of leaving the app; on the default tab it is not intercepted.
    return PopScope(
      canPop: navigationShell.currentIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) navigationShell.goBranch(0);
      },
      child: Scaffold(
        body: navigationShell,
        bottomNavigationBar: GolpoNavigationBar(
          selectedIndex: navigationShell.currentIndex,
          // Re-tapping the selected destination returns it to its root.
          onDestinationSelected: _select,
        ),
      ),
    );
  }
}
