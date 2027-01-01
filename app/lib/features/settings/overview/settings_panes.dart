import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';
import 'package:golpo/features/settings/settings_screen.dart';
import 'package:golpo/shell/app_shell.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo/shell/shell_layout.dart';
import 'package:golpo/shell/sub_page_route.dart';
import 'package:golpo/shell/unsaved_input.dart';
import 'package:material_ui/material_ui.dart';

/// The overview beside the open page on a wide window (settings-overview
/// design D5); on any other window the pages alone.
///
/// It stands around the navigator of the Settings tab, so both layouts have
/// the same stack of pages: a new window size moves nothing in it, and every
/// page keeps its state. Only the first page of the tab differs: the overview
/// when alone, Appearance beside the list.
class SettingsPanes extends StatefulWidget {
  const SettingsPanes({required this.child, super.key});

  /// The navigator of the Settings tab.
  final Widget child;

  /// The list with its padding at both sides: 400 points of cards.
  static const double listWidth = 432;

  /// On a window where [listWidth] would leave the page too little.
  static const double minListWidth = 400;

  /// The least width of the page beside the list.
  static const double minPageWidth = 480;

  /// The width of the list beside the page, or null when the window of [size]
  /// with [contentWidth] next to its rail has no room for both.
  static double? listWidthIn(Size size, double contentWidth) {
    final list = contentWidth - minPageWidth;
    return ShellLayout.useRail(size) && list >= minListWidth
        ? list.clamp(minListWidth, listWidth)
        : null;
  }

  /// Whether [context] is in the Settings tab with the list beside the page.
  /// A page of a section then has no back button, for there is nothing to go
  /// back to.
  static bool isBeside(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_PanesScope>()?.isBeside ??
      false;

  /// The way back of the first page of a section: [button], or nothing when
  /// the page stands beside the list.
  static Widget? back(BuildContext context, Widget button) =>
      isBeside(context) ? null : button;

  @override
  State<SettingsPanes> createState() => _SettingsPanesState();
}

class _SettingsPanesState extends State<SettingsPanes> {
  /// Keeps the place of the overview when it moves from one layout to the
  /// other.
  final _places = PageStorageBucket();
  var _open = SettingsSection.appearance;

  @override
  Widget build(BuildContext context) {
    final list = SettingsPanes.listWidthIn(
      MediaQuery.sizeOf(context),
      ShellContentWidth.of(context),
    );
    _open =
        _sectionOf(GoRouter.of(context).routerDelegate.currentConfiguration) ??
        _open;
    final isBeside = list != null;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return _PanesScope(
      isBeside: isBeside,
      places: _places,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isBeside)
            SizedBox(
              key: const ValueKey('settings-list'),
              width: list,
              child: MediaQuery.removePadding(
                context: context,
                removeLeft: rtl,
                removeRight: !rtl,
                // One node each, so that a screen reader reads the whole list
                // before the page.
                child: Semantics(
                  container: true,
                  explicitChildNodes: true,
                  child: SettingsScreen(open: _open),
                ),
              ),
            ),
          Expanded(
            key: const ValueKey('settings-page'),
            child: MediaQuery.removePadding(
              context: context,
              removeLeft: isBeside && !rtl,
              removeRight: isBeside && rtl,
              child: Semantics(
                container: true,
                explicitChildNodes: true,
                child: widget.child,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The section whose page, or a page below it, is open in the Settings tab;
  /// null while another tab is open.
  static SettingsSection? _sectionOf(RouteMatchList configuration) {
    final pages = configuration.matches
        .whereType<ShellRouteMatch>()
        .firstOrNull
        ?.matches;
    // Another tab can have a page of a plugin over its own.
    if (pages?.firstOrNull?.matchedLocation != AppRoutes.settings) return null;
    final location = pages!.last.matchedLocation;
    for (final section in SettingsSection.values) {
      if (location == section.location ||
          location.startsWith('${section.location}/')) {
        return section;
      }
    }
    return SettingsSection.appearance;
  }
}

class _PanesScope extends InheritedWidget {
  const _PanesScope({
    required this.isBeside,
    required this.places,
    required super.child,
  });

  final bool isBeside;
  final PageStorageBucket places;

  @override
  bool updateShouldNotify(_PanesScope old) => isBeside != old.isBeside;
}

/// Gives the overview the same remembered place in both layouts.
class SettingsPlace extends StatelessWidget {
  const SettingsPlace({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final places = context.getInheritedWidgetOfExactType<_PanesScope>()?.places;
    return places == null ? child : PageStorage(bucket: places, child: child);
  }
}

/// Opens the page of [section], from its row in the overview.
///
/// A page beside the list that holds on to its place (a plugin that is being
/// removed, a sheet with something typed) is asked as with Back, and stays. One
/// with an [UnsavedInput] asks the listener, and then the row's page opens.
void openSectionFromRow(BuildContext context, SettingsSection section) {
  if (SettingsPanes.isBeside(context)) {
    final shell = StatefulNavigationShell.of(context);
    final navigator =
        shell.route.branches[shell.currentIndex].navigatorKey.currentState;
    Route<void>? top;
    navigator?.popUntil((route) {
      top = route;
      return true;
    });
    final open = GoRouter.of(context).routerDelegate.currentConfiguration;
    final asksItself = switch (open.last.route) {
      SubPageRoute(:final hold) => hold.isHolding,
      _ => false,
    };
    if (top case final top?
        when top.settings is! _SectionPage &&
            !(top.settings is Page && asksItself) &&
            !top.isFirst &&
            top.popDisposition == RoutePopDisposition.doNotPop) {
      unawaited(navigator!.maybePop());
      return;
    }
  }
  context.go(section.location);
}

/// The route of the first page of a section.
///
/// Beside the list it takes the place of the page before at once, without a
/// slide, and Back on it leaves Settings as on the first page of any tab.
class SettingsSectionRoute extends SubPageRoute {
  SettingsSectionRoute({
    required super.path,
    required super.name,
    required GoRouterWidgetBuilder builder,
    super.routes,
  }) : super(
         builder: (context, state) =>
             _SectionFrame(child: builder(context, state)),
         pageBuilder: (context, state, child) => _SectionPage(
           key: state.pageKey,
           name: state.name,
           arguments: {...state.pathParameters, ...state.uri.queryParameters},
           restorationId: state.pageKey.value,
           child: child,
         ),
       );
}

class _SectionPage extends MaterialPage<void> {
  const _SectionPage({
    required super.child,
    super.key,
    super.name,
    super.arguments,
    super.restorationId,
  });

  @override
  Route<void> createRoute(BuildContext context) => _SectionPageRoute(this);
}

class _SectionPageRoute extends PageRoute<void>
    with MaterialRouteTransitionMixin<void> {
  _SectionPageRoute(_SectionPage page) : super(settings: page);

  bool get _isBeside =>
      navigator!.context
          .getInheritedWidgetOfExactType<_PanesScope>()
          ?.isBeside ??
      false;

  @override
  Widget buildContent(BuildContext context) => (settings as _SectionPage).child;

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration =>
      _isBeside ? Duration.zero : super.transitionDuration;

  @override
  Duration get reverseTransitionDuration =>
      _isBeside ? Duration.zero : super.reverseTransitionDuration;
}

class _SectionFrame extends StatefulWidget {
  const _SectionFrame({required this.child});

  final Widget child;

  @override
  State<_SectionFrame> createState() => _SectionFrameState();
}

class _SectionFrameState extends State<_SectionFrame> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _focusHeading());
  }

  /// The row that was tapped is still there beside the page, so a screen
  /// reader would stay on it: it goes to the heading of the page instead.
  void _focusHeading() {
    if (!mounted || !SettingsPanes.isBeside(context)) return;
    RenderSemanticsAnnotations? heading;
    void visit(RenderObject object) {
      if (heading != null) return;
      if (object is RenderSemanticsAnnotations &&
          (object.properties.header ?? false)) {
        heading = object;
      } else {
        object.visitChildren(visit);
      }
    }

    context.findRenderObject()?.visitChildren(visit);
    heading?.sendSemanticsEvent(const FocusSemanticEvent());
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !SettingsPanes.isBeside(context),
    onPopInvokedWithResult: (didPop, _) {
      // Blocked by the page itself, which goes back again when it may.
      if (didPop || (PageHold.maybeOf(context)?.isHolding ?? false)) return;
      if (SettingsPanes.isBeside(context)) {
        StatefulNavigationShell.of(context).goBranch(0);
      }
    },
    child: HeldPageSwipe(
      // Beside the list there is no page below to swipe to.
      isEnabled: !SettingsPanes.isBeside(context),
      child: widget.child,
    ),
  );
}
