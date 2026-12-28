import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/open_book.dart';
import 'package:golpo/features/player/player_announcer.dart';
import 'package:golpo/features/plugins/detail/plugin_account_card.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';
import 'package:golpo/features/plugins/providers/plugin_host_port.dart';
import 'package:golpo/features/plugins/providers/plugin_providers.dart';
import 'package:golpo/features/search/search_announcements.dart';
import 'package:golpo/features/search/search_filters.dart';
import 'package:golpo/features/search/search_providers.dart';
import 'package:golpo/features/search/search_recents.dart';
import 'package:golpo/features/search/search_refresh.dart';
import 'package:golpo/features/search/search_results.dart';
import 'package:golpo/features/search/search_sources_sheet.dart';
import 'package:golpo/features/search/search_text.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo/shell/keyboard_dismissal.dart';
import 'package:golpo/shell/placeholder_screen.dart';
import 'package:golpo/widgets/empty_state.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the search text field.
const searchFieldKey = ValueKey('search-field');

/// Key of the control that opens the sources sheet.
const searchSourcesButtonKey = ValueKey('search-sources-button');

/// Key of the clear control; shown only while the field has text.
const searchClearKey = ValueKey('search-clear');

/// Key of the control that closes the keyboard; iPhone and iPad only, shown
/// only while the field is in use.
const searchDoneKey = ValueKey('search-done');

/// Key of the offline banner.
const searchOfflineBannerKey = ValueKey('search-offline-banner');

/// Key of the "No results for ..." state.
const searchNoResultsKey = ValueKey('search-no-results');

/// The Search tab: one field over the library and every enabled plugin, with
/// the results grouped by source (design D1, D2, D15; spec "unified-search").
///
/// The field feeds the query controller (the library answers while typing,
/// plugins are asked once it stops, see [QueryController]); the screen only
/// renders the coordinator's state. Result rows are minimal here: covers, badges and
/// duplicate hints, the filter chips, the sources sheet and sign-in, and the
/// accessibility pass belong to later tasks.
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _text = TextEditingController();
  final _announcements = SearchAnnouncementPolicy();

  /// The chip choice: a source id, or null for "All". Reset whenever the
  /// query text changes.
  String? _filter;

  /// Whether the field or a control beside it has the focus.
  bool _editing = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  bool get _queryable => isQueryable(normalizeQuery(_text.text));

  void _changed(String text) {
    _filter = null;
    ref.read(searchQueryControllerProvider).onChanged(text);
    setState(() {});
  }

  /// Runs [text] now (the keyboard action or a recent entry) and remembers it.
  void _submit(String text) {
    if (normalizeQuery(text) != ref.read(searchStateProvider).query) {
      _filter = null;
    }
    ref.read(searchQueryControllerProvider).submit(text);
    if (isQueryable(normalizeQuery(text))) {
      unawaited(ref.read(recentSearchesProvider.notifier).record(text));
    }
    setState(() {});
  }

  /// Asks every source again for the text of the field.
  void _refresh() =>
      ref.read(searchQueryControllerProvider).refresh(_text.text);

  void _rerun(String query) {
    _text.value = TextEditingValue(
      text: query,
      selection: TextSelection.collapsed(offset: query.length),
    );
    _submit(query);
  }

  void _clear() {
    _filter = null;
    _text.clear();
    ref.read(searchQueryControllerProvider).submit('');
    setState(() {});
  }

  /// Starts the plugin's sign-in through the account orchestration (the same
  /// launcher the plugin screens use). When it signed in, the section asks
  /// again; a cancel or a failure leaves the section as it is.
  Future<void> _signIn(String pluginId, int generation, String sourceId) async {
    final launcher = ref.read(pluginAccountLauncherProvider);
    if (launcher == null) return;
    final port = ref.read(pluginHostPortProvider);
    final before = await port.account(pluginId);
    await launcher.signIn(pluginId);
    final after = await port.account(pluginId);
    final signedIn =
        after.state == PluginAccountState.signedIn ||
        (after != before && after.state == PluginAccountState.unknown);
    if (!signedIn || !mounted) return;
    ref.read(searchCoordinatorProvider).retry(sourceId, generation: generation);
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
    if (result.isText) {
      ref.read(textResultOpenerProvider)(result);
      return;
    }
    ref.read(pluginResultOpenerProvider)(result);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(searchStateProvider);
    // Polite announcements, once per change (see SearchAnnouncementPolicy).
    ref.listen(searchStateProvider, (_, next) {
      for (final line in _announcements.update(next)) {
        announceToScreenReader(context, line);
      }
    });
    final theme = Theme.of(context);
    final canRefresh = _queryable && canRefreshSearch(state);
    return SearchRefreshShortcuts(
      onRefresh: canRefresh ? _refresh : null,
      child: _screen(theme, state, canRefresh: canRefresh),
    );
  }

  Widget _screen(
    ThemeData theme,
    SearchState state, {
    required bool canRefresh,
  }) {
    return PlaceholderScreen(
      title: 'Search',
      trailing: SearchRefreshButton(visible: canRefresh, onRefresh: _refresh),
      // With the keyboard up the field and the results need the room more
      // than the title does.
      showTitle: MediaQuery.viewInsetsOf(context).bottom == 0,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          // Only listens, so the focus may move from the field to a control
          // of the row (Tab on a hardware keyboard) without "Done" leaving.
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            includeSemantics: false,
            onFocusChange: (focused) => setState(() => _editing = focused),
            child: Row(
              children: [
                Expanded(child: _field()),
                IconButton(
                  key: searchSourcesButtonKey,
                  tooltip: SearchScreenText.sourcesButton,
                  constraints: const BoxConstraints(
                    minWidth: 44,
                    minHeight: 44,
                  ),
                  icon: const Icon(Icons.tune),
                  onPressed: () => unawaited(showSearchSourcesSheet(context)),
                ),
                if (_editing && ref.watch(keyboardNeedsAWayOutProvider))
                  _done(context),
              ],
            ),
          ),
        ),
        if (state.banner case final banner?) _banner(theme, banner),
        Expanded(child: _body(state)),
      ],
    );
  }

  /// The visible way out of the keyboard, which hides the tab bar: a touch
  /// outside the field does the same, but nobody using VoiceOver or Switch
  /// Control would find that. It says "Done" and not "Cancel" because the
  /// query and its results stay; the field's own button clears them.
  Widget _done(BuildContext context) {
    void leave() => FocusManager.instance.primaryFocus?.unfocus();
    // Large text on a narrow phone: the word would leave the field no room.
    final compact =
        MediaQuery.textScalerOf(context).scale(14) > 20 &&
        MediaQuery.sizeOf(context).width < 480;
    if (compact) {
      return IconButton(
        key: searchDoneKey,
        tooltip: SearchScreenText.doneLabel,
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        icon: const Icon(Icons.keyboard_hide),
        onPressed: leave,
      );
    }
    return TextButton(
      key: searchDoneKey,
      style: TextButton.styleFrom(
        minimumSize: const Size(44, 44),
        padding: const EdgeInsets.symmetric(horizontal: 8),
      ),
      onPressed: leave,
      child: const Text(
        SearchScreenText.done,
        semanticsLabel: SearchScreenText.doneLabel,
      ),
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
    container: true,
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
    // Until the library has been asked (a moment after the first letters) the
    // recent searches stay: never an empty page.
    if (!_queryable || state.sections.isEmpty) {
      return RecentSearchesList(onRerun: _rerun, onAddPlugin: _openPlugins);
    }
    final allEmpty =
        state.isComplete &&
        state.sections.every((s) => s.state.status == SourceStatus.empty);
    final onRefresh = canRefreshSearch(state) ? _refresh : null;
    if (allEmpty) {
      return SearchPullToRefresh(
        onRefresh: onRefresh,
        child: _noResults(state.query),
      );
    }
    final filter = state.sections.any((s) => s.source.id == _filter)
        ? _filter
        : null;
    final list = SearchResultsList(
      state: state,
      onlySourceId: filter,
      onSignIn: (id) => unawaited(
        _signIn(
          // A text section of a searching plugin has its own section id.
          state.sections.firstWhere((s) => s.source.id == id).source.pluginId,
          state.generation,
          id,
        ),
      ),
      onRetry: (id) => ref
          .read(searchCoordinatorProvider)
          .retry(id, generation: state.generation),
      onLoadMore: (id) => ref
          .read(searchCoordinatorProvider)
          .loadMore(id, generation: state.generation),
      onOpen: (result) => unawaited(_open(result, state.query)),
      onAddPlugin: _openPlugins,
      onSearchNow: () => _submit(_text.text),
    );
    return Column(
      children: [
        // The chips make room for the results while the keyboard is up.
        if (MediaQuery.viewInsetsOf(context).bottom == 0)
          SearchFilterChips(
            sections: state.sections,
            selected: filter,
            onSelected: (id) => setState(() => _filter = id),
          ),
        Expanded(
          child: SearchPullToRefresh(onRefresh: onRefresh, child: list),
        ),
      ],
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
