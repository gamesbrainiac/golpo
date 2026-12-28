/// How a search source is searched, and which sources take part.
library;

import '../plugins/plugin_manifest.dart';
import 'cancel_token.dart';
import 'search_result_vm.dart';
import 'search_source.dart';
import 'source_state.dart';

/// Something the coordinator can search: the library, a plugin or a texts
/// plugin. Adapters (`LibrarySearchSource`, `PluginSearchSource`,
/// `TextSearchSource`) implement this.
///
/// Contract:
/// - [search] starts work at once and answers with [SourceResults], or fails
///   with a [SearchSourceFailure] naming the section state (any other error,
///   synchronous or asynchronous, shows as [SourceStatus.failed]).
/// - When [cancel] fires (newer query, clear, the per-source deadline or
///   dispose) the source should stop and abort its pending host operations;
///   whatever it answers afterwards is ignored.
abstract interface class SourceSearcher {
  /// The section this searcher fills; its id must be unique per search.
  SearchSource get source;

  /// Searches for the normalised [query].
  Future<SourceResults> search(String query, CancelToken cancel);
}

/// A searcher that can also load later pages. Kept apart from
/// [SourceSearcher] so searchers without paging need no change: the
/// coordinator pages only searchers of this type that returned a token.
abstract interface class PagedSourceSearcher implements SourceSearcher {
  /// Loads the page [page] (the opaque `nextPage` of an earlier answer for the
  /// same [query]) with the same contract as [search].
  Future<SourceResults> searchPage(
    String query,
    String page,
    CancelToken cancel,
  );
}

/// A searcher that adds to its rows what only the host knows (the library
/// hints). Rows shown again from memory pass through [annotate], so they say
/// what is true now; it asks no plugin and never fails.
abstract interface class AnnotatingSearcher implements SourceSearcher {
  /// [rows] (as the plugin gave them), annotated; same rows, same order.
  Future<List<SearchResultVm>> annotate(List<SearchResultVm> rows);
}

/// The rows one source answered (already validated and mapped).
final class SourceResults {
  /// Creates the answer; an empty list shows as "No matches".
  const SourceResults(
    this.items, {
    this.nextPage,
    List<SearchResultVm>? plainItems,
  }) : plainItems = plainItems ?? items;

  final List<SearchResultVm> items;

  /// The same rows without the annotations of an [AnnotatingSearcher]: what
  /// may be remembered.
  final List<SearchResultVm> plainItems;

  /// The opaque token of the next page, or null on the last page (and for a
  /// searcher without paging). Only meaningful for the query that produced it.
  final String? nextPage;
}

/// A source failed in a way the section shows specifically.
final class SearchSourceFailure implements Exception {
  /// Creates the failure; [status] should be a problem state ([failed],
  /// [rateLimited], [needsSignIn], [offline], [timedOut] or [invalidResponse]). Debug builds
  /// assert it; any other status shows as [SourceStatus.failed].
  const SearchSourceFailure(this.status, {this.retryAfterSeconds})
    : assert(
        status == SourceStatus.failed ||
            status == SourceStatus.rateLimited ||
            status == SourceStatus.needsSignIn ||
            status == SourceStatus.offline ||
            status == SourceStatus.timedOut ||
            status == SourceStatus.invalidResponse,
        'SearchSourceFailure needs a problem state',
      );

  final SourceStatus status;

  /// The plugin's back-off hint for [SourceStatus.rateLimited].
  final int? retryAfterSeconds;

  /// The section state this failure shows.
  SourceState get state => switch (status) {
    SourceStatus.rateLimited => SourceState.rateLimited(
      retryAfterSeconds: retryAfterSeconds,
    ),
    SourceStatus.needsSignIn => const SourceState.needsSignIn(),
    SourceStatus.offline => const SourceState.offline(),
    SourceStatus.timedOut => const SourceState.timedOut(),
    SourceStatus.invalidResponse => const SourceState.invalidResponse(),
    _ => const SourceState.failed(),
  };

  @override
  String toString() => 'SearchSourceFailure(${status.name})';
}

/// A source that may take part in a search, with what decides eligibility.
///
/// Eligible (spec "Single search box over all sources"): the library always;
/// a plugin only when it is enabled, declares the `search` or `texts`
/// capability and the user has not switched "Include in search" off.
final class SearchCandidate {
  /// The library; always eligible.
  const SearchCandidate.library(this.searcher)
    : enabled = true,
      capabilities = const {},
      includedInSearch = true,
      revision = '';

  /// A plugin (or texts plugin) with its management state.
  const SearchCandidate.plugin(
    this.searcher, {
    required this.enabled,
    required this.capabilities,
    this.includedInSearch = true,
    this.revision = '',
  });

  final SourceSearcher searcher;
  final bool enabled;
  final Set<PluginCapability> capabilities;

  /// The user's "Include in search" choice (defaults to on).
  final bool includedInSearch;

  /// The plugin's version: answers of another version are not shown again.
  final String revision;

  /// Whether this candidate is queried.
  bool get isEligible =>
      searcher.source.kind == SearchSourceKind.library ||
      (enabled &&
          includedInSearch &&
          (capabilities.contains(PluginCapability.search) ||
              capabilities.contains(PluginCapability.texts)));
}
