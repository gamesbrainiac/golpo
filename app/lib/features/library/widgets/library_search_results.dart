import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/library_list.dart';
import 'package:golpo/features/library/library_search.dart';
import 'package:golpo/widgets/covered_scroll.dart';
import 'package:golpo/widgets/empty_state.dart';
import 'package:golpo_core/golpo_core.dart' hide BookProgress;
import 'package:material_ui/material_ui.dart';

/// Key of the list of search results.
const librarySearchResultsKey = ValueKey('library-search-results');

/// Key of the state shown when a search matches nothing.
const librarySearchNoResultsKey = ValueKey('library-search-no-results');

/// A "nothing matches" state: [title] and [message] explain it and, when
/// [actionLabel] and [onAction] are given, a button offers to clear whatever
/// narrowed the list. Search uses it; the status filters can reuse it.
class LibraryNoMatches extends StatelessWidget {
  const LibraryNoMatches({
    super.key,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => EmptyState(
    icon: Icons.search_off,
    title: title,
    message: message,
    actionLabel: actionLabel,
    onAction: onAction,
  );
}

/// The results of the search typed on the screen of [parentId]: every match
/// from any folder, each row preceded by the folder path it sits in.
class LibrarySearchResults extends ConsumerWidget {
  const LibrarySearchResults({super.key, required this.parentId});

  final String? parentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = ref.watch(librarySearchQueryProvider(parentId));
    final window = ref.watch(librarySearchWindowProvider(parentId));
    return ref
        .watch(librarySearchResultsProvider(parentId))
        .when(
          skipLoadingOnReload: true,
          loading: () => const LibraryLoading(),
          error: (_, _) => LibraryError(parentId: parentId),
          data: (hits) {
            if (hits.isEmpty) {
              return LibraryNoMatches(
                key: librarySearchNoResultsKey,
                title: 'No results',
                message: 'Nothing in your library matches "${query.trim()}".',
                actionLabel: 'Clear search',
                onAction: ref
                    .read(librarySearchQueryProvider(parentId).notifier)
                    .clear,
              );
            }
            final count = hits.length < window ? hits.length : window;
            return NotificationListener<ScrollNotification>(
              onNotification: (n) {
                if (n.metrics.axis == Axis.vertical &&
                    n.metrics.extentAfter < 600 &&
                    hits.length > window) {
                  ref
                      .read(librarySearchWindowProvider(parentId).notifier)
                      .loadMore();
                }
                return false;
              },
              child: CoveredListView.builder(
                key: librarySearchResultsKey,
                itemCount: count,
                itemBuilder: (context, i) => _Result(hit: hits[i]),
              ),
            );
          },
        );
  }
}

class _Result extends StatelessWidget {
  const _Result({required this.hit});

  final LibrarySearchHit hit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final path = hit.pathLabel.isEmpty ? 'Library' : hit.pathLabel;
    return Column(
      key: ValueKey('search-hit-${hit.item.id}'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          label: 'In $path',
          excludeSemantics: true,
          child: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              path,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
        // At least a row high, and as high as large text makes the row.
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: libraryRowHeight),
          child: LibraryRow(item: hit.item),
        ),
      ],
    );
  }
}
