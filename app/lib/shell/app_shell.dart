import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/audio_output/output_announcer.dart';
import 'package:golpo/features/player/mini_player.dart';
import 'package:golpo/features/updates/update_banner.dart';
import 'package:golpo/features/updates/update_check_policy.dart';
import 'package:golpo/shell/golpo_navigation_bar.dart';
import 'package:golpo/shell/golpo_navigation_rail.dart';
import 'package:golpo/shell/shell_layout.dart';
import 'package:golpo/shell/sub_page_route.dart';
import 'package:material_ui/material_ui.dart';

/// Scaffold around the active branch with the primary navigation: a bottom
/// bar or a leading rail, chosen by [ShellLayout.useRail].
class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  void _select(BuildContext context, int index) {
    if (index != navigationShell.currentIndex) {
      navigationShell.goBranch(index);
      return;
    }
    final open = GoRouter.of(context).routerDelegate.currentConfiguration;
    if (SubPageRoute.isHeld(open)) {
      unawaited(
        SubPageRoute.mayLeaveAll(open).then((mayLeave) {
          if (mayLeave && context.mounted) _toRoot(index);
        }),
      );
    } else {
      _toRoot(index);
    }
  }

  void _toRoot(int index) {
    // Also drops routes pushed imperatively onto the branch navigator.
    navigationShell.route.branches[index].navigatorKey.currentState?.popUntil(
      (route) => route.isFirst,
    );
    navigationShell.goBranch(index, initialLocation: true);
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
                onDestinationSelected: (index) => _select(context, index),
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
                // The mini player lies over the lower edge of the content:
                // above the bottom bar, or beside the rail. The content goes
                // on under its glass and is told its height as the bottom
                // padding. It is empty while no book is loaded.
                child: _OverContent(
                  over: const Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Open edition only; compiled out of store builds.
                      if (updateChecksCompiledIn) UpdateBanner(),
                      OutputChangeAnnouncer(child: MiniPlayer()),
                    ],
                  ),
                  child: ShellContentWidth(
                    width: ShellLayout.contentWidth(MediaQuery.of(context)),
                    child: navigationShell,
                  ),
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
                onDestinationSelected: (index) => _select(context, index),
              ),
          ],
        ),
      ),
    );
  }
}

/// The width of the window beside the rail, for the screens of the shell: the
/// insets under the rail are gone from their [MediaQuery].
class ShellContentWidth extends InheritedWidget {
  const ShellContentWidth({
    required this.width,
    required super.child,
    super.key,
  });

  final double width;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ShellContentWidth>()!.width;

  @override
  bool updateShouldNotify(ShellContentWidth old) => width != old.width;
}

/// [child] with [over] lying on its lower edge. The height of [over] is the
/// child's bottom padding, and none of it is view padding: that tells a screen
/// the mini player from a system bar. While [over] is empty the child has the
/// system's insets.
///
/// Not a `Scaffold` with `extendBody`: that builds its body during layout, so
/// a screen that rebuilds itself right after the first frame would leave a
/// callback waiting there (see `startup_test.dart`). Here a new height (a book
/// is loaded, an error line appears) reaches the child one frame after the
/// glass has it.
class _OverContent extends StatefulWidget {
  const _OverContent({required this.over, required this.child});

  final Widget over;
  final Widget child;

  @override
  State<_OverContent> createState() => _OverContentState();
}

class _OverContentState extends State<_OverContent> {
  double _height = 0;

  void _measured(double height) {
    if (mounted && height != _height) setState(() => _height = height);
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        MediaQuery(
          data: _height == 0
              ? media
              : media.copyWith(
                  padding: media.padding.copyWith(bottom: _height),
                  viewPadding: media.viewPadding.copyWith(bottom: 0),
                ),
          child: widget.child,
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: _Measured(onHeight: _measured, child: widget.over),
        ),
      ],
    );
  }
}

/// Reports the height of its child after each frame that changed it.
class _Measured extends SingleChildRenderObjectWidget {
  const _Measured({required this.onHeight, required Widget super.child});

  final ValueChanged<double> onHeight;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMeasured(onHeight);

  @override
  void updateRenderObject(BuildContext context, _RenderMeasured renderObject) =>
      renderObject.onHeight = onHeight;
}

class _RenderMeasured extends RenderProxyBox {
  _RenderMeasured(this.onHeight);

  ValueChanged<double> onHeight;
  double _reported = 0;

  @override
  void performLayout() {
    super.performLayout();
    if (size.height == _reported) return;
    final height = _reported = size.height;
    SchedulerBinding.instance.addPostFrameCallback((_) => onHeight(height));
  }
}
