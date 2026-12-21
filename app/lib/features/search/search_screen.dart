import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/open_book.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';
import 'package:golpo/features/search/search_providers.dart';
import 'package:golpo/features/search/search_recents.dart';
import 'package:golpo/features/search/search_results.dart';
import 'package:golpo/features/search/search_text.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo/shell/placeholder_screen.dart';
import 'package:golpo/widgets/empty_state.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the search text field.
const searchFieldKey = ValueKey('search-field');

/// Key of the clear control; shown only while the field has text.
const searchClearKey = ValueKey('search-clear');

/// Key of the offline banner.
const searchOfflineBannerKey = ValueKey('search-offline-banner');

/// Key of the "No results for ..." state.
const searchNoResultsKey = ValueKey('search-no-results');

/// The Search tab: one field over the library and every enabled plugin, with
/// the results grouped by source (design D1, D2, D15; spec "unified-search").
///
/// The field feeds the query controller (300 ms debounce, minimum length,
/// cancellation of the previous query); the screen only renders the
/// coordinator's state. Result rows are minimal here: covers, badges and
/// duplicate hints, the filter chips, the sources sheet and sign-in, and the
/// accessibility pass belong to later tasks.
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  bool get _queryable => isQueryable(normalizeQuery(_text.text));

  void _changed(String text) {
    ref.read(searchQueryControllerProvider).onChanged(text);
    setState(() {});
  }

  /// Runs [text] now (the keyboard action or a recent entry) and remembers it.
  void _submit(String text) {
    ref.read(searchQueryControllerProvider).submit(text);
    if (isQueryable(normalizeQuery(text))) {
      unawaited(ref.read(recentSearchesProvider.notifier).record(text));
    }
    setState(() {});
  }

  void _rerun(String query) {
    _text.value = TextEditingValue(
      text: query,
      selection: TextSelection.collapsed(offset: query.length),
    );
    _submit(query);
  }

  void _clear() {
    _text.clear();
    ref.read(searchQueryControllerProvider).submit('');
    setState(() {});
  }

  void _openPlugins() => context.go('${AppRoutes.settings}/$pluginsRoutePath');

  Future<void> _open(SearchResultVm result, String query) async {
    // A result the user opened counts as a search worth remembering.
    unawaited(ref.read(recentSearchesProvider.notifier).record(query));
    final bookId = result.libraryBookId;
    if (bookId != null && result.source.kind == SearchSourceKind.library) {
      final repository = await ref.read(libraryRepositoryProvider.future);
      final details = await repository.getBook(bookId);
      if (details == null || !mounted) return;
      await openBook(context, ref, details.book);
      return;
    }
    ref.read(pluginResultOpenerProvider)(result);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(searchStateProvider);
    final theme = Theme.of(context);
    return PlaceholderScreen(
      title: 'Search',
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: _field(),
        ),
        if (state.banner case final banner?) _banner(theme, banner),
        Expanded(child: _body(state)),
      ],
    );
  }

  Widget _field() => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 44),
    child: TextField(
      key: searchFieldKey,
      controller: _text,
      textInputAction: TextInputAction.search,
      onChanged: _changed,
      onSubmitted: _submit,
      decoration: InputDecoration(
        labelText: SearchScreenText.fieldLabel,
        prefixIcon: const Icon(Icons.search),
        suffixIcon: _text.text.isEmpty
            ? null
            : IconButton(
                key: searchClearKey,
                tooltip: SearchScreenText.clear,
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                icon: const Icon(Icons.clear),
                onPressed: _clear,
              ),
        border: const OutlineInputBorder(),
      ),
    ),
  );

  Widget _banner(ThemeData theme, String text) => Semantics(
    liveRegion: true,
    child: Container(
      key: searchOfflineBannerKey,
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(Icons.cloud_off, color: theme.colorScheme.onSecondaryContainer),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSecondaryContainer,
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _body(SearchState state) {
    if (!_queryable) {
      return RecentSearchesList(onRerun: _rerun);
    }
    if (state.sections.isEmpty) {
      // Inside the debounce window nothing has been issued yet.
      return const SizedBox.shrink();
    }
    final allEmpty =
        state.isComplete &&
        state.sections.every((s) => s.state.status == SourceStatus.empty);
    if (allEmpty) {
      return _noResults(state.query);
    }
    return SearchResultsList(
      state: state,
      onRetry: (id) => ref
          .read(searchCoordinatorProvider)
          .retry(id, generation: state.generation),
      onLoadMore: (id) => ref
          .read(searchCoordinatorProvider)
          .loadMore(id, generation: state.generation),
      onOpen: (result) => unawaited(_open(result, state.query)),
      onAddPlugin: _openPlugins,
    );
  }

  Widget _noResults(String query) => EmptyState(
    key: searchNoResultsKey,
    icon: Icons.search_off,
    title: SearchScreenText.noResults(query),
    message: SearchScreenText.checkSpelling,
    actionLabel: SearchScreenText.addPlugin,
    onAction: _openPlugins,
  );
}
