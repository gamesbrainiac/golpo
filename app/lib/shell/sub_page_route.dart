import 'package:go_router/go_router.dart';
import 'package:golpo/shell/unsaved_input.dart';
import 'package:material_ui/material_ui.dart';

/// The route of a page that opens inside a tab, on top of another page.
///
/// It gives the page a solid background. Most screens have none of their own:
/// they stand on the one of the shell. Without this, the page underneath shows
/// through while the new one slides in or is swiped away, which on iPhone is
/// the whole width of the window. Every route below a tab's first page must be
/// one of these; `sub_page_background_test.dart` checks that.
///
/// A page with an [UnsavedInput] is not left without its question, wherever
/// the router is sent.
class SubPageRoute extends GoRoute {
  SubPageRoute({
    required String path,
    required String name,
    required GoRouterWidgetBuilder builder,
    List<RouteBase> routes = const [],
    SubPageBuilder? pageBuilder,
  }) : this._(
         path: path,
         name: name,
         builder: builder,
         routes: routes,
         pageBuilder: pageBuilder,
         hold: PageHold(),
       );

  SubPageRoute._({
    required super.path,
    required super.name,
    required GoRouterWidgetBuilder builder,
    required super.routes,
    required SubPageBuilder? pageBuilder,
    required this.hold,
  }) : super(
         builder: (context, state) => PageHoldScope(
           hold: hold,
           child: HeldPageSwipe(
             child: SubPageBackground(child: builder(context, state)),
           ),
         ),
         pageBuilder: pageBuilder == null
             ? null
             : (context, state) => pageBuilder(
                 context,
                 state,
                 PageHoldScope(
                   hold: hold,
                   child: SubPageBackground(
                     child: Builder(
                       builder: (context) => builder(context, state),
                     ),
                   ),
                 ),
               ),
       );

  /// What is typed on this page and not saved.
  final PageHold hold;

  /// Only while the page is held: with an `onExit`, go_router takes every page
  /// away a moment later than without.
  @override
  ExitCallback? get onExit => hold.isHolding ? (_, _) => hold.mayLeave() : null;

  /// Whether one of the pages of [open] is held.
  static bool isHeld(RouteMatchList open) => _heldIn(open).isNotEmpty;

  /// Asks, if need be, whether all pages of [open] may be left.
  static Future<bool> mayLeaveAll(RouteMatchList open) async {
    for (final hold in _heldIn(open).reversed) {
      if (!await hold.mayLeave()) return false;
    }
    return true;
  }

  static List<PageHold> _heldIn(RouteMatchList open) {
    Iterable<RouteMatchBase> leaves(List<RouteMatchBase> matches) =>
        matches.expand(
          (match) => match is ShellRouteMatch ? leaves(match.matches) : [match],
        );
    return [
      for (final match in leaves(open.matches))
        if (match.route case SubPageRoute(:final hold) when hold.isHolding)
          hold,
    ];
  }
}

/// Makes the page of a [SubPageRoute] around its [child].
typedef SubPageBuilder = Page<void> Function(
  BuildContext context,
  GoRouterState state,
  Widget child,
);

/// The solid background of a page inside a tab.
///
/// A [Material] and not a coloured box, so that the touch ripples of the page
/// are painted on it and not hidden behind it.
class SubPageBackground extends StatelessWidget {
  const SubPageBackground({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Material(color: Theme.of(context).scaffoldBackgroundColor, child: child);
}
