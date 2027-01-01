import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// The route of a page that opens inside a tab, on top of another page.
///
/// It gives the page a solid background. Most screens have none of their own:
/// they stand on the one of the shell. Without this, the page underneath shows
/// through while the new one slides in or is swiped away, which on iPhone is
/// the whole width of the window. Every route below a tab's first page must be
/// one of these; `sub_page_background_test.dart` checks that.
class SubPageRoute extends GoRoute {
  SubPageRoute({
    required super.path,
    required super.name,
    required GoRouterWidgetBuilder builder,
    super.routes,
    Page<void> Function(
      BuildContext context,
      GoRouterState state,
      Widget child,
    )?
    pageBuilder,
  }) : super(
         builder: (context, state) =>
             SubPageBackground(child: builder(context, state)),
         pageBuilder: pageBuilder == null
             ? null
             : (context, state) => pageBuilder(
                 context,
                 state,
                 SubPageBackground(
                   child: Builder(
                     builder: (context) => builder(context, state),
                   ),
                 ),
               ),
       );
}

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
