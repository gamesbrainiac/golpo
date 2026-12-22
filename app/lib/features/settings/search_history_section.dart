import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/search/search_providers.dart';
import 'package:golpo/features/settings/search_history_text.dart';
import 'package:material_ui/material_ui.dart';

/// Keys of the parts of the section, for tests.
const searchHistoryClearKey = ValueKey('search-history-clear');
const searchHistoryMessageKey = ValueKey('search-history-message');

/// Smallest target: 44 pt (the iOS minimum; Android's 48 dp is met by the row).
const double _minTarget = 44;

/// The Settings section for search history: an explanation and one button
/// that clears the recent searches after a confirmation. There is no switch
/// for saving history (spec unified-search, "Recent searches").
class SearchHistorySection extends ConsumerStatefulWidget {
  const SearchHistorySection({super.key});

  @override
  ConsumerState<SearchHistorySection> createState() =>
      _SearchHistorySectionState();
}

class _SearchHistorySectionState extends ConsumerState<SearchHistorySection> {
  String? _message;

  Future<void> _confirmAndClear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text(searchHistoryConfirmTitle),
        content: const Text(searchHistoryConfirmBody),
        actions: [
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text(searchHistoryCancel),
          ),
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text(searchHistoryConfirm),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(recentSearchesProvider.notifier).clear();
    if (mounted) setState(() => _message = searchHistoryCleared);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 4),
          child: Semantics(
            header: true,
            child: Text(
              searchHistoryHeading,
              style: theme.textTheme.titleMedium,
            ),
          ),
        ),
        Text(searchHistoryExplanation, style: theme.textTheme.bodySmall),
        if (_message != null)
          Semantics(
            liveRegion: true,
            child: Text(
              _message!,
              key: searchHistoryMessageKey,
              style: theme.textTheme.bodySmall,
            ),
          ),
        Semantics(
          button: true,
          label: searchHistoryClearAction,
          container: true,
          excludeSemantics: true,
          onTap: () => unawaited(_confirmAndClear()),
          child: InkWell(
            key: searchHistoryClearKey,
            onTap: () => unawaited(_confirmAndClear()),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: _minTarget),
              child: const Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(searchHistoryClearAction),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
