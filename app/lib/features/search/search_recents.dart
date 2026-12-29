import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/search/search_providers.dart';
import 'package:golpo/features/search/search_text.dart';
import 'package:golpo/widgets/covered_scroll.dart';
import 'package:golpo/widgets/empty_state.dart';
import 'package:material_ui/material_ui.dart';

/// Key of one recent entry's row; the value is the query text.
ValueKey<String> recentSearchKey(String query) =>
    ValueKey('recent-search:$query');

/// Key of one recent entry's remove control.
ValueKey<String> recentRemoveKey(String query) =>
    ValueKey('recent-remove:$query');

/// Key of the "Clear all" control.
const recentClearAllKey = ValueKey('recent-clear-all');

/// The recent searches (up to 10, newest first): shown while the field holds
/// fewer than the minimum characters. Tapping an entry runs it at once
/// ([onRerun]); each entry can be removed and the list cleared after
/// confirming. With none, the tab's initial explanation shows instead; while
/// no plugin can search it says so and leads to the plugins ([onAddPlugin]).
class RecentSearchesList extends ConsumerWidget {
  const RecentSearchesList({
    required this.onRerun,
    required this.onAddPlugin,
    super.key,
  });

  final void Function(String query) onRerun;
  final VoidCallback onAddPlugin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recent = ref.watch(recentSearchesProvider).value ?? const <String>[];
    if (recent.isEmpty) {
      final libraryOnly = ref.watch(noPluginSearchesProvider);
      return EmptyState(
        icon: Icons.search,
        title: SearchScreenText.initialTitle,
        message: libraryOnly
            ? SearchScreenText.libraryOnlyMessage
            : SearchScreenText.initialMessage,
        actionLabel: libraryOnly ? SearchScreenText.addPlugin : null,
        onAction: libraryOnly ? onAddPlugin : null,
      );
    }
    final theme = Theme.of(context);
    return CoveredListView(
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  SearchScreenText.recentHeading,
                  style: theme.textTheme.titleMedium,
                ),
              ),
            ),
            TextButton(
              key: recentClearAllKey,
              style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
              onPressed: () => unawaited(_confirmClear(context, ref)),
              child: const Text(SearchScreenText.clearAll),
            ),
          ],
        ),
        for (final query in recent)
          _RecentRow(
            query: query,
            onRerun: () => onRerun(query),
            onRemove: () => unawaited(
              ref.read(recentSearchesProvider.notifier).remove(query),
            ),
          ),
      ],
    );
  }

  Future<void> _confirmClear(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text(SearchScreenText.clearAllTitle),
        content: const Text(SearchScreenText.clearAllBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text(SearchScreenText.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text(SearchScreenText.clearAll),
          ),
        ],
      ),
    );
    if (confirmed ?? false) {
      await ref.read(recentSearchesProvider.notifier).clear();
    }
  }
}

class _RecentRow extends StatelessWidget {
  const _RecentRow({
    required this.query,
    required this.onRerun,
    required this.onRemove,
  });

  final String query;
  final VoidCallback onRerun;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    // Plain text only: the query is the user's own, but it is never parsed.
    return Row(
      children: [
        Expanded(
          child: Semantics(
            button: true,
            label: SearchScreenText.recentLabel(query),
            excludeSemantics: true,
            onTap: onRerun,
            onTapHint: SearchScreenText.searchAgain,
            child: InkWell(
              key: recentSearchKey(query),
              onTap: onRerun,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Row(
                  children: [
                    const Icon(Icons.history),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        query,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        IconButton(
          key: recentRemoveKey(query),
          tooltip: SearchScreenText.removeLabel(query),
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          icon: const Icon(Icons.close),
          onPressed: onRemove,
        ),
      ],
    );
  }
}
