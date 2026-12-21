/// Runs every eligible source for a query and merges their states.
library;

import 'dart:async';

import '../../playback/clock.dart';
import '../plugins/contracts/contracts.dart';
import 'cancel_token.dart';
import 'plugin_search_port.dart';
import 'query_controller.dart';
import 'search_connectivity.dart';
import 'search_result_vm.dart';
import 'search_source.dart';
import 'search_state.dart';
import 'source_searcher.dart';
import 'source_state.dart';

/// How long one source may take before its section shows "Taking too long"
/// (the plugin gateway's own deadline remains the hard limit).
const Duration searchSourceDeadline = Duration(seconds: 15);

/// Most rows one section collects over all its pages. The design sets no
/// limit; this stops a plugin that never runs out of pages from growing a
/// section without bound (judgement call). Reaching it ends paging.
const int searchSectionItemLimit = 1000;

/// Fans a query out to every eligible source at once and exposes one
/// immutable [SearchState] per change.
///
/// - Section order is fixed when the query is issued: the library, then
///   plugin sources, then text sources, each group in the order [candidates]
///   gives (the user's plugin order). Arrivals only replace a section's state.
/// - Each answer is emitted as soon as it arrives.
/// - Each source call gets its own [CancelToken], cancelled exactly once when
///   the call is superseded (newer query or clear), times out after
///   [sourceDeadline] on the injected clock, or the coordinator is disposed.
///   Anything a source answers after that is discarded.
/// - Results of an older generation never reach the state.
///
/// Paging: a page token lives in the section state of one (source, generation)
/// and nowhere else, so it can never reach another query or source. Hostile
/// plugins end paging instead of looping: an empty page (no new item), a
/// token already used in this query or one over the contract's size ends it,
/// as does [searchSectionItemLimit] rows.
///
/// Judgement calls: a candidate whose source id repeats an earlier one is
/// skipped; retry is ignored while that source is still running; a failing
/// candidate list yields a search with only the fallback library section
/// (none when no fallback was given).
final class SearchCoordinator {
  /// Creates a coordinator; `candidates` is read for every new query.
  SearchCoordinator({
    required this._clock,
    required this._candidates,
    this.sourceDeadline = searchSourceDeadline,
    this._fallbackLibrary,
    this._log,
    this._connectivity,
  }) {
    _connectivitySub = _connectivity?.changes.listen(_onConnectivity);
  }

  final Clock _clock;
  final List<SearchCandidate> Function() _candidates;

  /// The library, searched even when reading the candidate list fails (the
  /// library never depends on the plugin list).
  final SearchCandidate? _fallbackLibrary;

  /// Where cross-page duplicates are logged (counts only); optional.
  final PluginSearchLog? _log;

  /// Where connectivity comes from; null means always online (nothing
  /// supplies a real one until the app does).
  final SearchConnectivity? _connectivity;
  StreamSubscription<bool>? _connectivitySub;

  /// The per-source deadline.
  final Duration sourceDeadline;

  final StreamController<SearchState> _states =
      StreamController<SearchState>.broadcast();
  SearchState _state = SearchState.initial();
  final Map<String, SourceSearcher> _searchers = {};
  final Map<String, _Run> _running = {};

  /// Tokens already followed or held per source in the current query.
  final Map<String, Set<String>> _tokens = {};
  bool _disposed = false;

  /// Every new state, in order. Closed by [dispose].
  Stream<SearchState> get states => _states.stream;

  /// The latest state.
  SearchState get state => _state;

  /// Feeds a [QueryController] event (usable as its listener).
  void onQueryEvent(QueryEvent event) => switch (event) {
    QueryIssued() => search(event),
    QueryCleared() => clear(event),
  };

  /// Starts [query] on every eligible source, superseding the current one.
  /// An event whose generation is not newer than the current one is ignored.
  void search(QueryIssued query) {
    if (_disposed || query.generation <= _state.generation) return;
    _cancelAll();
    _searchers.clear();
    _tokens.clear();
    for (final c in _ordered(_safeCandidates())) {
      _searchers.putIfAbsent(c.searcher.source.id, () => c.searcher);
    }
    final generation = query.generation;
    final offline = !_isOnline;
    _emit(
      SearchState(
        query: query.text,
        generation: generation,
        offline: offline,
        sections: [
          for (final s in _searchers.values)
            SearchSection(
              s.source,
              offline && _needsNetwork(s)
                  ? const SourceState.offline()
                  : const SourceState.searching(),
            ),
        ],
      ),
    );
    // The controller cancels the query's token when it is superseded or
    // disposed; stop the sources too if nothing newer has done so.
    query.cancel.onCancel(() {
      if (!_disposed && _state.generation == generation) _cancelAll();
    });
    for (final searcher in _searchers.values.toList()) {
      if (_disposed || _state.generation != generation) return;
      if (offline && _needsNetwork(searcher)) continue;
      _start(searcher, query.text, generation);
    }
  }

  /// The query fell below the floor: cancel everything and show no sections.
  void clear(QueryCleared event) {
    if (_disposed || event.generation <= _state.generation) return;
    _cancelAll();
    _searchers.clear();
    _tokens.clear();
    _emit(
      SearchState(query: '', generation: event.generation, sections: const []),
    );
  }

  /// Queries one source again for the current query ("Try again"). Returns
  /// whether it started: a stale [generation], an unknown source or one that
  /// is still running is ignored.
  bool retry(String sourceId, {required int generation}) {
    if (_disposed || generation != _state.generation) return false;
    final searcher = _searchers[sourceId];
    if (searcher == null || _running.containsKey(sourceId)) return false;
    if (_state.stateOf(sourceId)?.status == SourceStatus.offline &&
        _needsNetwork(searcher)) {
      // An offline section re-checks connectivity before anything else.
      if (!_isOnline) return false;
      if (_state.offline) {
        _resumeOnline();
        return true;
      }
    }
    _tokens.remove(sourceId);
    _emit(_state.withSourceState(sourceId, const SourceState.searching()));
    _start(searcher, _state.query, generation);
    return true;
  }

  /// Loads the next page of one section ("Show more", or "Try again" after a
  /// failed page, which repeats the same page). Returns whether a request
  /// started: it does not for a stale [generation], an unknown source, a
  /// section without a token (or without paging support), or one that is
  /// already loading (a double tap sends one request).
  ///
  /// The token is read from the current section state, so it is always the
  /// one this source gave for this query.
  bool loadMore(String sourceId, {required int generation}) {
    if (_disposed || generation != _state.generation) return false;
    final searcher = _searchers[sourceId];
    final current = _state.stateOf(sourceId);
    if (searcher is! PagedSourceSearcher ||
        current == null ||
        _running.containsKey(sourceId)) {
      return false;
    }
    final token = current.nextPage;
    if (current.status != SourceStatus.results ||
        token == null ||
        current.loadingMore) {
      return false;
    }
    _emit(_state.withSourceState(sourceId, current.withLoadingMore()));
    _start(searcher, _state.query, generation, page: token);
    return true;
  }

  /// Cancels every running call and closes [states]; nothing is emitted
  /// afterwards.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    unawaited(_connectivitySub?.cancel());
    _cancelAll();
    _searchers.clear();
    _tokens.clear();
    unawaited(_states.close());
  }

  bool get _isOnline => _connectivity?.isOnline ?? true;

  /// Whether [searcher] needs the network (everything but the library).
  static bool _needsNetwork(SourceSearcher searcher) =>
      searcher.source.kind != SearchSourceKind.library;

  void _onConnectivity(bool online) {
    if (_disposed || !online || !_state.offline) return;
    _resumeOnline();
  }

  /// Connectivity is back for an offline query: drop the banner and query
  /// every section that was skipped, without user action.
  void _resumeOnline() {
    final generation = _state.generation;
    final query = _state.query;
    final skipped = [
      for (final section in _state.sections)
        if (section.state.status == SourceStatus.offline &&
            _needsNetwork(_searchers[section.source.id]!) &&
            !_running.containsKey(section.source.id))
          _searchers[section.source.id]!,
    ];
    var next = _state.withOffline(value: false);
    for (final s in skipped) {
      next = next.withSourceState(s.source.id, const SourceState.searching());
    }
    _emit(next);
    for (final s in skipped) {
      if (_disposed || _state.generation != generation) return;
      _start(s, query, generation);
    }
  }

  List<SearchCandidate> _safeCandidates() {
    try {
      return _candidates();
    } on Object {
      final library = _fallbackLibrary;
      return library == null ? const [] : [library];
    }
  }

  static List<SearchCandidate> _ordered(List<SearchCandidate> all) {
    final eligible = all.where((c) => c.isEligible).toList();
    Iterable<SearchCandidate> of(SearchSourceKind k) =>
        eligible.where((c) => c.searcher.source.kind == k);
    return [
      ...of(SearchSourceKind.library),
      ...of(SearchSourceKind.plugin),
      ...of(SearchSourceKind.text),
    ];
  }

  void _start(
    SourceSearcher searcher,
    String query,
    int generation, {
    String? page,
  }) {
    final id = searcher.source.id;
    final run = _Run(generation, id, CancelToken());
    _running[id] = run;
    final paging = page != null && searcher is PagedSourceSearcher;
    run.deadline = _clock.schedule(sourceDeadline, () {
      final applied = _settle(
        run,
        (current) => paging
            ? current.withPagingFailure(SourceStatus.timedOut)
            : const SourceState.timedOut(),
      );
      if (applied) run.token.cancel();
    });
    try {
      final call = paging
          ? searcher.searchPage(query, page, run.token)
          : searcher.search(query, run.token);
      unawaited(
        call.then(
          (r) => _settle(
            run,
            (current) => paging ? _appended(id, current, r) : _first(id, r),
          ),
          onError: (Object e) => _settle(run, (c) => _failed(c, e, paging)),
        ),
      );
    } on Object catch (e) {
      _settle(run, (c) => _failed(c, e, paging));
    }
  }

  static SourceState _failed(SourceState current, Object error, bool paging) {
    final state = error is SearchSourceFailure
        ? error.state
        : const SourceState.failed();
    return paging
        ? current.withPagingFailure(
            state.status,
            retryAfterSeconds: state.retryAfterSeconds,
          )
        : state;
  }

  /// The token to keep for [source] after [token] arrived, or null when
  /// paging ends (none, unusable, size over the contract limit, or repeated
  /// in this query).
  String? _usable(String sourceId, String? token) {
    if (token == null ||
        token.isEmpty ||
        token.length > ContractLimits.pageTokenMaxLength) {
      return null;
    }
    return _tokens.putIfAbsent(sourceId, () => {}).add(token) ? token : null;
  }

  SourceState _first(String sourceId, SourceResults r) =>
      SourceState.done(r.items, nextPage: _usable(sourceId, r.nextPage));

  SourceState _appended(
    String sourceId,
    SourceState current,
    SourceResults page,
  ) {
    final seen = {for (final r in current.results) r.itemId};
    final fresh = <SearchResultVm>[];
    for (final row in page.items) {
      if (seen.add(row.itemId)) fresh.add(row);
    }
    final duplicates = page.items.length - fresh.length;
    if (duplicates > 0) {
      _log?.add(
        sourceId,
        PluginSearchLogLevel.warn,
        'search page repeated items already shown; first kept',
        counts: {'duplicates': duplicates},
      );
    }
    final all = [...current.results, ...fresh];
    // An empty page (nothing new) or a full section ends paging.
    final next = fresh.isEmpty || all.length >= searchSectionItemLimit
        ? null
        : _usable(sourceId, page.nextPage);
    if (fresh.isEmpty && page.nextPage != null) {
      _log?.add(
        sourceId,
        PluginSearchLogLevel.warn,
        'search page had nothing new; paging ends',
      );
    }
    return current.withPage(all, nextPage: next);
  }

  /// Applies the state [make] builds for [run] once; returns whether it was
  /// applied.
  bool _settle(_Run run, SourceState Function(SourceState current) make) {
    if (run.settled || _disposed) return false;
    run.settled = true;
    run.deadline?.cancel();
    if (_running[run.sourceId] != run) return false;
    _running.remove(run.sourceId);
    if (run.generation != _state.generation) return false;
    final current = _state.stateOf(run.sourceId);
    if (current == null) return false;
    _emit(_state.withSourceState(run.sourceId, make(current)));
    return true;
  }

  void _cancelAll() {
    final runs = _running.values.toList();
    _running.clear();
    for (final run in runs) {
      if (run.settled) continue;
      run
        ..settled = true
        ..deadline?.cancel()
        ..token.cancel();
    }
  }

  void _emit(SearchState next) {
    _state = next;
    if (!_disposed) _states.add(next);
  }
}

/// One source call.
final class _Run {
  _Run(this.generation, this.sourceId, this.token);

  final int generation;
  final String sourceId;
  final CancelToken token;
  Timer? deadline;
  bool settled = false;
}
