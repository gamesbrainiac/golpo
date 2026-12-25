import 'package:go_router/go_router.dart';
import 'package:golpo/features/audio_output/output_announcer.dart';
import 'package:golpo/features/player/mini_player.dart';
import 'package:golpo/features/updates/update_banner.dart';
import 'package:golpo/features/updates/update_check_policy.dart';
import 'package:golpo/shell/golpo_navigation_bar.dart';
import 'package:golpo/shell/golpo_navigation_rail.dart';
import 'package:golpo/shell/shell_layout.dart';
import 'package:material_ui/material_ui.dart';

/// Scaffold around the active branch with the primary navigation: a bottom
/// bar or a leading rail, chosen by [ShellLayout.useRail].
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
    final rail = ShellLayout.useRail(MediaQuery.sizeOf(context));
    final rtl = Directionality.of(context) == TextDirection.rtl;
    // Predictive-back compatible: at a non-default branch root (a pushed route
    // inside the branch pops first) system back switches to the default tab
    // instead of leaving the app; on the default tab it is not intercepted.
    return PopScope(
      canPop: navigationShell.currentIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) navigationShell.goBranch(0);
      },
      child: Scaffold(
        // The content keeps its key and its place among the children when the
        // rail or the bar comes and goes, so rotating or resizing the window
        // keeps the selected tab, each branch's stack and scroll offsets.
        body: Flex(
          direction: rail ? Axis.horizontal : Axis.vertical,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (rail)
              GolpoNavigationRail(
                key: const ValueKey('shell-rail'),
                selectedIndex: navigationShell.currentIndex,
                onDestinationSelected: _select,
              ),
            Expanded(
              key: const ValueKey('shell-content'),
              // The rail or bar consumes the inset it sits under, so the
              // screens do not add it a second time.
              child: MediaQuery.removePadding(
                context: context,
                removeLeft: rail && !rtl,
                removeRight: rail && rtl,
                removeBottom: !rail,
                // The mini player sits under the content: above the bottom
                // bar, or at the content's bottom beside the rail. It is
                // empty while no book is loaded.
                child: Column(
                  children: [
                    Expanded(child: navigationShell),
                    // Open edition only; compiled out of store builds.
                    if (updateChecksCompiledIn) const UpdateBanner(),
                    const OutputChangeAnnouncer(child: MiniPlayer()),
                  ],
                ),
              ),
            ),
            // The bar would ride up above the on-screen keyboard and take the
            // room the content needs (search with 200% text on a 320 pt phone).
            if (!rail && MediaQuery.viewInsetsOf(context).bottom == 0)
              GolpoNavigationBar(
                key: const ValueKey('shell-bar'),
                selectedIndex: navigationShell.currentIndex,
                // Re-tapping the selected destination returns it to its root.
                onDestinationSelected: _select,
              ),
          ],
        ),
      ),
    );
  }
}
