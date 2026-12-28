/// Asking every source again (SRD-422): pull the results down, the "Refresh
/// results" button, or Ctrl+R, Command+R and F5 on a hardware keyboard.
/// Shared by the Search tab and the Link a text screen.
library;

import 'package:flutter/services.dart';
import 'package:golpo/features/search/search_text.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the refresh button.
const searchRefreshKey = ValueKey('search-refresh');

/// Whether [state] has results of plugins to ask for again.
bool canRefreshSearch(SearchState state) =>
    state.sections.any((s) => s.source.kind != SearchSourceKind.library);

/// The button for keyboards, switches and screen readers, which cannot pull.
/// It keeps its place while there is nothing to refresh, so that the results
/// do not move when it comes.
class SearchRefreshButton extends StatelessWidget {
  const SearchRefreshButton({
    required this.visible,
    required this.onRefresh,
    super.key,
  });

  final bool visible;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 44,
    child: visible
        ? IconButton(
            key: searchRefreshKey,
            tooltip: SearchScreenText.refresh,
            icon: const Icon(Icons.refresh),
            onPressed: onRefresh,
          )
        : null,
  );
}

/// Lets [child] (a vertical list) be pulled down to refresh, also when it is
/// shorter than the screen. The sections show their own progress, so the
/// spinner goes at once. [onRefresh] null: nothing to refresh.
class SearchPullToRefresh extends StatelessWidget {
  const SearchPullToRefresh({
    required this.onRefresh,
    required this.child,
    super.key,
  });

  final VoidCallback? onRefresh;
  final Widget child;

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    // Not taken out of the tree when there is nothing to refresh: that would
    // build the list anew and lose its place.
    notificationPredicate: (n) => onRefresh != null && n.depth == 0,
    onRefresh: () async => onRefresh?.call(),
    child: ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(
        physics: AlwaysScrollableScrollPhysics(
          parent: ScrollConfiguration.of(context).getScrollPhysics(context),
        ),
      ),
      child: child,
    ),
  );
}

/// The refresh keys of a hardware keyboard over [child].
class SearchRefreshShortcuts extends StatelessWidget {
  const SearchRefreshShortcuts({
    required this.onRefresh,
    required this.child,
    super.key,
  });

  final VoidCallback? onRefresh;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final refresh = onRefresh;
    return CallbackShortcuts(
      bindings: {
        if (refresh != null) ...{
          const SingleActivator(LogicalKeyboardKey.f5): refresh,
          const SingleActivator(LogicalKeyboardKey.keyR, control: true):
              refresh,
          const SingleActivator(LogicalKeyboardKey.keyR, meta: true): refresh,
        },
      },
      child: child,
    );
  }
}
