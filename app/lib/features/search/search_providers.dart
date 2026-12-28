/// The Search tab's services (task 1.10 of add-search-and-downloads; design
/// D1, D2, D4 and D15).
///
/// One [SearchCoordinator] per provider scope over the REAL sources: the
/// library, and every installed plugin that is enabled, searchable and not
/// excluded in the search preferences. The query controller (waits,
/// generations, cancellation) feeds it; [searchStateProvider] republishes its
/// states. Tests override the plugin port, the connectivity and the clock.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/book_detail/plugin_book_route.dart';
import 'package:golpo/features/companion_text/choose/choose_audiobook_sheet.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/plugins/host/plugin_host_providers.dart';
import 'package:golpo/features/plugins/providers/plugin_models.dart';
import 'package:golpo/features/plugins/providers/plugin_providers.dart';
import 'package:golpo/features/search/search_memory_provider.dart';
import 'package:golpo/platform/connectivity/connectivity_providers.dart';
import 'package:golpo/shell/root_navigator.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart' show GlobalKey, NavigatorState;

export 'package:golpo/features/search/search_memory_provider.dart'
    show searchClockProvider, searchMemoryProvider;

/// The connectivity the search reads: the app's one platform connectivity
/// ([platformConnectivityProvider]). Tests override this or that.
final searchConnectivityProvider = Provider<SearchConnectivity>(
  (ref) => ref.watch(platformConnectivityProvider),
);

/// How plugin search calls reach the plugins: the host's gateway once the
/// host is ready, a refusal while it is not. Tests override it.
final searchPluginPortProvider = Provider<PluginSearchPort>((ref) {
  final handle = ref.watch(pluginHostProvider).value;
  return handle is PluginHostReady
      ? GatewaySearchPort(handle.host.gateway)
      : const _UnavailablePluginSearchPort();
});

final class _UnavailablePluginSearchPort implements PagedPluginSearchPort {
  const _UnavailablePluginSearchPort();

  static const _refusal = PluginSearchRefusal(SourceStatus.failed);

  @override
  Future<PluginSearchAnswer> search(
    String pluginId,
    String query,
    CancelToken cancel,
  ) async => _refusal;

  @override
  Future<PluginSearchAnswer> searchPage(
    String pluginId,
    String query,
    String page,
    CancelToken cancel,
  ) async => _refusal;
}

/// How text search calls reach the texts plugins: the host's gateway once the
/// host is ready, a refusal while it is not. Tests override it.
final searchTextPortProvider = Provider<TextSearchPort>((ref) {
  final handle = ref.watch(pluginHostProvider).value;
  return handle is PluginHostReady
      ? GatewayTextSearchPort(handle.host.gateway)
      : const _UnavailableTextSearchPort();
});

final class _UnavailableTextSearchPort implements TextSearchPort {
  const _UnavailableTextSearchPort();

  @override
  Future<TextSearchAnswer> searchTexts(
    String pluginId,
    String query,
    String? page,
    CancelToken cancel,
  ) async => const TextSearchRefusal(SourceStatus.failed);
}

/// Where the host's search notes (truncation, repeats) go: the plugin's log.
/// Nothing when the host is not ready.
final searchLogProvider = Provider<PluginSearchLog?>((ref) {
  final handle = ref.watch(pluginHostProvider).value;
  return handle is PluginHostReady
      ? PluginLogSearchLog(handle.host.logs)
      : null;
});

/// The per-plugin "Include in search" choices, from the library settings.
final searchPreferencesProvider = FutureProvider<SearchPreferences>(
  (ref) async => SearchPreferences.load(
    DriftSettingsStore(await ref.watch(libraryDatabaseProvider.future)),
  ),
);

/// The recent-search store, over the library database.
final searchHistoryStoreProvider = FutureProvider<SearchHistoryStore>((
  ref,
) async {
  final db = await ref.watch(libraryDatabaseProvider.future);
  return DriftSearchHistoryStore(
    db,
    settings: DriftSettingsStore(db),
    clock: ref.watch(searchClockProvider),
  );
});

/// The coordinator, built once per scope. It reads the installed plugins and
/// the preferences when a query is issued (never earlier), so enabling,
/// disabling or excluding a plugin applies to the next query.
final searchCoordinatorProvider = Provider<SearchCoordinator>((ref) {
  // Keep both alive without rebuilding the coordinator when they change.
  ref
    ..listen(installedPluginsProvider, (_, _) {})
    ..listen(searchPreferencesProvider, (_, _) {});
  final library = SearchCandidate.library(
    LibrarySearchSource(
      (query, {limit}) async =>
          (await ref.read(libraryRepositoryProvider.future))
              .searchLibrary(query, limit: limit),
    ),
  );
  // One library snapshot per query, shared by every plugin section, so the
  // duplicate hints cost one read of the library, not one per result.
  final snapshots = LibraryIndexSnapshots(
    loadBooks: () async =>
        allLibraryBooks(await ref.read(libraryRepositoryProvider.future)),
    clock: ref.read(searchClockProvider),
  );
  final cache = <String, ({String name, SourceSearcher source})>{};
  // The audiobook section of a plugin that has the `search` capability.
  SourceSearcher searchSectionOf(InstalledPluginView plugin) {
    final id = plugin.pluginId;
    final cached = cache[id];
    if (cached != null && cached.name == plugin.name) return cached.source;
    final plain = PluginSearchSource(
      source: SearchSource.plugin(id: id, displayName: plugin.name),
      port: ref.read(searchPluginPortProvider),
      clock: ref.read(searchClockProvider),
      log: ref.read(searchLogProvider),
    );
    final source = DuplicateHintingSearcher(plain, snapshots);
    cache[id] = (name: plugin.name, source: source);
    return source;
  }

  // The text section of a plugin that has the `texts` capability.
  SourceSearcher textSectionOf(InstalledPluginView plugin) {
    final section = textSectionFor(ref, plugin);
    final id = section.source.id;
    final cached = cache[id];
    if (cached != null && cached.name == section.source.displayName) {
      return cached.source;
    }
    cache[id] = (name: section.source.displayName, source: section);
    return section;
  }

  final coordinator = SearchCoordinator(
    clock: ref.read(searchClockProvider),
    connectivity: ref.read(searchConnectivityProvider),
    memory: ref.read(searchMemoryProvider),
    fallbackLibrary: library,
    candidates: () {
      final plugins = ref.read(installedPluginsProvider).value ?? const [];
      final prefs = ref.read(searchPreferencesProvider).value;
      // Preferences not read yet: the query goes to the library only, never
      // to a plugin the user may have excluded.
      if (prefs == null) return [library];
      return [
        library,
        ...applyIncludePreferences([
          for (final p in plugins) ...[
            if (p.capabilities.contains(PluginCapability.search))
              SearchCandidate.plugin(
                searchSectionOf(p),
                enabled: p.state.isEnabled && p.suspension == null,
                capabilities: p.capabilities,
                revision: p.version ?? '',
              ),
            if (p.capabilities.contains(PluginCapability.texts))
              SearchCandidate.plugin(
                textSectionOf(p),
                enabled: p.state.isEnabled && p.suspension == null,
                capabilities: p.capabilities,
                revision: p.version ?? '',
              ),
          ],
        ], prefs),
      ];
    },
  );
  ref.onDispose(coordinator.dispose);
  return coordinator;
});

/// The text section of a plugin that has the `texts` capability. A plugin
/// with both capabilities has two sections: its text section gets its own
/// id and name, and both follow the plugin's one "Include in search" choice.
/// Text results are not audiobooks: no library duplicate hints for them.
TextSearchSource textSectionFor(Ref ref, InstalledPluginView plugin) {
  final both = plugin.capabilities.contains(PluginCapability.search);
  final id = both
      ? SearchSource.textSourceIdOf(plugin.pluginId)
      : plugin.pluginId;
  final name = both ? SearchStrings.textSection(plugin.name) : plugin.name;
  return TextSearchSource(
    source: SearchSource.text(
      id: id,
      displayName: name,
      pluginId: plugin.pluginId,
    ),
    port: ref.read(searchTextPortProvider),
    clock: ref.read(searchClockProvider),
    log: ref.read(searchLogProvider),
  );
}

/// The Link a text screen's own coordinator (add-companion-texts task 1.17):
/// every enabled texts plugin and nothing else, so the Search tab's query and
/// results are never touched. The user's "Include in search" choices do not
/// apply: this screen searches all enabled `texts` plugins.
final linkTextCoordinatorProvider = Provider.autoDispose<SearchCoordinator>((
  ref,
) {
  ref.listen(installedPluginsProvider, (_, _) {});
  final coordinator = SearchCoordinator(
    clock: ref.read(searchClockProvider),
    connectivity: ref.read(searchConnectivityProvider),
    memory: ref.read(searchMemoryProvider),
    candidates: () => [
      for (final p
          in ref.read(installedPluginsProvider).value ??
              const <InstalledPluginView>[])
        if (p.capabilities.contains(PluginCapability.texts))
          SearchCandidate.plugin(
            textSectionFor(ref, p),
            enabled: p.state.isEnabled && p.suspension == null,
            capabilities: p.capabilities,
            revision: p.version ?? '',
          ),
    ],
  );
  ref.onDispose(coordinator.dispose);
  return coordinator;
});

/// The query controller feeding the coordinator.
final searchQueryControllerProvider = Provider<QueryController>((ref) {
  final controller = QueryController(
    clock: ref.read(searchClockProvider),
    listener: ref.read(searchCoordinatorProvider).onQueryEvent,
  );
  ref.onDispose(controller.dispose);
  return controller;
});

/// The coordinator's state, republished.
final searchStateProvider = NotifierProvider<SearchStateNotifier, SearchState>(
  SearchStateNotifier.new,
);

class SearchStateNotifier extends Notifier<SearchState> {
  @override
  SearchState build() {
    final coordinator = ref.watch(searchCoordinatorProvider);
    final sub = coordinator.states.listen((s) => state = s);
    ref.onDispose(() => unawaited(sub.cancel()));
    return coordinator.state;
  }
}

/// The recent searches, newest first, with the operations of the list.
final recentSearchesProvider =
    AsyncNotifierProvider<RecentSearches, List<String>>(RecentSearches.new);

class RecentSearches extends AsyncNotifier<List<String>> {
  @override
  Future<List<String>> build() async =>
      (await ref.watch(searchHistoryStoreProvider.future)).list();

  Future<void> _then(Future<Object?> Function(SearchHistoryStore s) op) async {
    final store = await ref.read(searchHistoryStoreProvider.future);
    await op(store);
    if (ref.mounted) state = AsyncData(await store.list());
  }

  /// Records [query] as run (a no-op while history is off).
  Future<void> record(String query) => _then((s) => s.record(query));

  Future<void> remove(String query) => _then((s) => s.remove(query));

  Future<void> clear() => _then((s) => s.clear());
}

/// What choosing a PLUGIN result does: opens the book detail screen of
/// `features/book_detail/` (task SRD-209) with the result as its instant
/// header. Tests override it with a recorder.
typedef PluginResultOpener = void Function(SearchResultVm result);

/// Opens the plugin book detail route on the app router whose root
/// navigator is [navigator].
PluginResultOpener openPluginResultOnRouter(
  GlobalKey<NavigatorState> navigator,
) {
  return (result) {
    final context = navigator.currentContext;
    if (context == null) return;
    unawaited(
      GoRouter.of(context).pushNamed<void>(
        pluginBookRouteName,
        pathParameters: {'pluginId': result.source.id, 'itemId': result.itemId},
        extra: result,
      ),
    );
  };
}

/// The navigation hook for plugin results: the book detail route.
final pluginResultOpenerProvider = Provider<PluginResultOpener>(
  (ref) => openPluginResultOnRouter(ref.watch(rootNavigatorKeyProvider)),
);

/// What choosing a TEXT result does: opens the "Choose an audiobook" sheet
/// (add-companion-texts task 1.20). A text result never opens the audiobook
/// detail screen.
typedef TextResultOpener = void Function(SearchResultVm result);

/// The navigation hook for text results: the Choose an audiobook sheet.
final textResultOpenerProvider = Provider<TextResultOpener>(
  (ref) => openChooseAudiobookOn(ref.watch(rootNavigatorKeyProvider)),
);

/// Whether the plugins are known and none of them can search now: the Search
/// tab then looks in the library only. False while they load and when they
/// could not start, because adding one would not help then.
final noPluginSearchesProvider = Provider.autoDispose<bool>((ref) {
  final plugins = ref.watch(installedPluginsProvider).value;
  if (plugins == null) return false;
  return !plugins.any(
    (p) =>
        p.state.isEnabled &&
        p.suspension == null &&
        (p.capabilities.contains(PluginCapability.search) ||
            p.capabilities.contains(PluginCapability.texts)),
  );
});
