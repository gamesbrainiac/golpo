/// Runs every eligible source for a query and merges their states.
library;

import 'dart:async';

import '../../playback/clock.dart';
import '../plugins/contracts/contracts.dart';
import 'cancel_token.dart';
import 'plugin_search_port.dart';
import 'query_controller.dart';
import 'search_connectivity.dart';
import 'search_memory.dart';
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

/// Runs a query on the eligible sources and exposes one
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
/// Asking plugins less often: a query may come for the library only
/// ([QueryIssued.asksPlugins] false). The sections of the network sources are
/// then [SourceStatus.idle] until [askPlugins], and the library's section
/// stays as it is when they are asked. With a [SearchMemory], a source whose
/// answer to this query is remembered shows it without a call; only finished
/// answers go in. "Try again" and a refresh always ask.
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
    this._memory,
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

  /// The answers shown again without asking; null remembers nothing.
  final SearchMemory? _memory;

  /// The per-source deadline.
  final Duration sourceDeadline;

  final StreamController<SearchState> _states =
      StreamController<SearchState>.broadcast();
  SearchState _state = SearchState.initial();
  final Map<String, SourceSearcher> _searchers = {};
  final Map<String, String> _revisions = {};
  final Map<String, _Run> _running = {};

  /// Tokens already followed or held per source in the current query.
  final Map<String, Set<String>> _tokens = {};

  /// The rows of each section as its source gave them, without annotations.
  final Map<String, List<SearchResultVm>> _plainRows = {};

  /// The sections shown from memory: their page token may be too old.
  final Set<String> _recalled = {};

  /// Whether plugins were asked for the current query.
  bool _asked = false;
  bool _disposed = false;

  /// Every new state, in order. Closed by [dispose].
  Stream<SearchState> get states => _states.stream;

  /// The latest state.
  SearchState get state => _state;

  /// Feeds a [QueryController] event (usable as its listener).
  void onQueryEvent(QueryEvent event) => switch (event) {
    QueryIssued() => search(event),
    PluginsAsked() => askPlugins(event),
    QueryCleared() => clear(event),
  };

  /// Starts [query], superseding the current one: on every eligible source,
  /// or only on the library when the query does not ask plugins yet. An event
  /// whose generation is not newer than the current one is ignored.
  void search(QueryIssued query) {
    if (_disposed || query.generation <= _state.generation) return;
    _cancelAll();
    _forgetQuery();
    _asked = query.asksPlugins;
    _readCandidates();
    final generation = query.generation;
    final offline = !_isOnline;
    final steps = {
      for (final s in _searchers.values)
        s: _firstStep(s, query.text, offline: offline),
    };
    _emit(
      SearchState(
        query: query.text,
        generation: generation,
        offline: offline,
        sections: [
          for (final MapEntry(key: s, value: step) in steps.entries)
            SearchSection(s.source, _opening(step)),
        ],
      ),
    );
    // The controller cancels the query's token when it is superseded or
    // disposed; stop the sources too if nothing newer has done so.
    query.cancel.onCancel(() {
      if (!_disposed && _state.generation == generation) _cancelAll();
    });
    _run(steps, query.text, generation);
  }

  /// Asks the plugins for the query already shown. The library's section
  /// stays in place, and so does every section that needs no call:
  ///
  /// - after a pause in typing, only sources not asked yet are asked;
  /// - when the user submitted the same query again, also those that failed
  ///   and those whose answer is no longer remembered;
  /// - on a refresh all of them, except one whose call is still running.
  ///
  /// The candidates are read again, so a source that was switched on is
  /// added and one that was switched off goes, without asking the others.
  void askPlugins(PluginsAsked event) {
    if (_disposed ||
        event.generation != _state.generation ||
        _state.query.isEmpty) {
      return;
    }
    final byUser = event.reason != PluginAskReason.pause;
    final generation = _state.generation;
    final query = _state.query;
    final offline = !_isOnline;
    final before = _state;
    final oldRevisions = Map.of(_revisions);
    _asked = true;
    _searchers.clear();
    _revisions.clear();
    _readCandidates();
    for (final id in _running.keys.toList()) {
      if (_revisions[id] != oldRevisions[id]) _cancelRun(id);
    }
    final steps = <SourceSearcher, _Step>{};
    final states = <String, SourceState>{};
    for (final s in _searchers.values) {
      final id = s.source.id;
      final shown = before.stateOf(id);
      if (event.reason == PluginAskReason.refresh &&
          (shown?.loadingMore ?? false)) {
        _cancelRun(id);
      }
      final running = _running.containsKey(id);
      if (shown != null &&
          (running ||
              _keeps(s, shown, query, event.reason, offline: offline))) {
        states[id] = shown;
        // The library costs nothing: read it again behind its rows.
        if (byUser && !running && !_needsNetwork(s)) steps[s] = _Step.behind;
        continue;
      }
      if (event.reason == PluginAskReason.refresh && !offline) {
        _memory?.forget(_keyOf(id, query));
      }
      final step = steps[s] = _firstStep(s, query, offline: offline);
      states[id] = _opening(step);
    }
    final next = SearchState(
      query: query,
      generation: generation,
      offline: offline,
      sections: [
        for (final s in _searchers.values)
          SearchSection(s.source, states[s.source.id]!),
      ],
    );
    if (next != _state) _emit(next);
    _run(steps, query, generation);
  }

  /// Whether the section [shown] of [s], whose call is over, stays as it is
  /// when plugins are asked.
  bool _keeps(
    SourceSearcher s,
    SourceState shown,
    String query,
    PluginAskReason reason, {
    required bool offline,
  }) {
    // A call that was given up (another version of the plugin) left it so.
    if (shown.status == SourceStatus.searching || shown.loadingMore) {
      return false;
    }
    if (!_needsNetwork(s)) return true;
    if (offline || shown.status == SourceStatus.idle) return false;
    final answered =
        shown.status == SourceStatus.results ||
        shown.status == SourceStatus.empty;
    return switch (reason) {
      PluginAskReason.pause => shown.status != SourceStatus.offline,
      PluginAskReason.submit =>
        answered && (_memory?.holds(_keyOf(s.source.id, query)) ?? false),
      PluginAskReason.refresh => false,
    };
  }

  /// How the section of [s] starts for [query].
  _Step _firstStep(SourceSearcher s, String query, {required bool offline}) {
    if (!_needsNetwork(s)) return _Step.ask;
    if (offline) return _Step.offline;
    if (_memory?.holds(_keyOf(s.source.id, query)) ?? false) {
      return _Step.recall;
    }
    return _asked ? _Step.ask : _Step.wait;
  }

  static SourceState _opening(_Step step) => switch (step) {
    _Step.wait => const SourceState.idle(),
    _Step.offline => const SourceState.offline(),
    _Step.ask || _Step.recall || _Step.behind => const SourceState.searching(),
  };

  void _run(Map<SourceSearcher, _Step> steps, String query, int generation) {
    for (final MapEntry(key: s, value: step) in steps.entries) {
      if (_disposed || _state.generation != generation) return;
      switch (step) {
        case _Step.ask:
          _start(s, query, generation, _Call.first);
        case _Step.behind:
          _start(s, query, generation, _Call.behind);
        case _Step.recall:
          _recall(s, query, generation);
        case _Step.wait || _Step.offline:
          break;
      }
    }
  }

  /// Shows the remembered answer of [s]; the source is not called.
  void _recall(SourceSearcher s, String query, int generation) {
    final id = s.source.id;
    final remembered = _memory?.recall(_keyOf(id, query));
    if (remembered == null) {
      _start(s, query, generation, _Call.first);
      return;
    }
    final rows = remembered.rows;
    _plainRows[id] = rows;
    _tokens[id] = {...remembered.usedPages};
    _recalled.add(id);
    final run = _Run(generation, id, CancelToken());
    _running[id] = run;
    void show(List<SearchResultVm> shown) => _settle(
      run,
      (_) => SourceState.done(shown, nextPage: remembered.nextPage),
    );
    if (s is! AnnotatingSearcher) {
      show(rows);
      return;
    }
    unawaited(s.annotate(rows).then(show, onError: (Object _) => show(rows)));
  }

  SearchMemoryKey _keyOf(String sourceId, String query) =>
      (query: query, sourceId: sourceId, revision: _revisions[sourceId] ?? '');

  void _readCandidates() {
    for (final c in _ordered(_safeCandidates())) {
      final id = c.searcher.source.id;
      if (_searchers.containsKey(id)) continue;
      _searchers[id] = c.searcher;
      _revisions[id] = c.revision;
    }
  }

  /// Drops everything kept for the current query.
  void _forgetQuery() {
    _searchers.clear();
    _revisions.clear();
    _tokens.clear();
    _plainRows.clear();
    _recalled.clear();
    _asked = false;
  }

  /// The query fell below the floor: cancel everything and show no sections.
  void clear(QueryCleared event) {
    if (_disposed || event.generation <= _state.generation) return;
    _cancelAll();
    _forgetQuery();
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
        _asked = true;
        _resumeOnline();
        return true;
      }
    }
    _emit(_state.withSourceState(sourceId, const SourceState.searching()));
    _start(searcher, _state.query, generation, _Call.first);
    return true;
  }

  /// Loads the next page of one section ("Show more", or "Try again" after a
  /// failed page, which repeats the same page). Returns whether a request
  /// started: it does not for a stale [generation], an unknown source, a
  /// section without a token (or without paging support), or one that is
  /// already loading (a double tap sends one request).
  ///
  /// The token is read from the current section state, so it is always the
  /// one this source gave for this query. When a section shown from memory
  /// could not load its next page, its token may be too old: "Try again" then
  /// asks for the first page again, and its answer replaces the rows.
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
    final tooOld =
        _recalled.contains(sourceId) &&
        (current.pagingFailure == SourceStatus.failed ||
            current.pagingFailure == SourceStatus.invalidResponse);
    _emit(_state.withSourceState(sourceId, current.withLoadingMore()));
    if (tooOld) {
      _memory?.forget(_keyOf(sourceId, _state.query));
      _start(searcher, _state.query, generation, _Call.again);
    } else {
      _start(searcher, _state.query, generation, _Call.page, page: token);
    }
    return true;
  }

  /// Cancels every running call and closes [states]; nothing is emitted
  /// afterwards.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    unawaited(_connectivitySub?.cancel());
    _cancelAll();
    _forgetQuery();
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
  /// every section that was skipped, without user action. When plugins were
  /// not due yet, their sections go back to waiting.
  void _resumeOnline() {
    final generation = _state.generation;
    final query = _state.query;
    final steps = {
      for (final section in _state.sections)
        if (section.state.status == SourceStatus.offline &&
            _needsNetwork(_searchers[section.source.id]!) &&
            !_running.containsKey(section.source.id))
          _searchers[section.source.id]!: _firstStep(
            _searchers[section.source.id]!,
            query,
            offline: false,
          ),
    };
    var next = _state.withOffline(value: false);
    for (final MapEntry(key: s, value: step) in steps.entries) {
      next = next.withSourceState(s.source.id, _opening(step));
    }
    _emit(next);
    _run(steps, query, generation);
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
    int generation,
    _Call call, {
    String? page,
  }) {
    final id = searcher.source.id;
    final run = _Run(generation, id, CancelToken());
    _running[id] = run;
    final pluginId = searcher.source.pluginId;
    final stamp = _memory?.stampOf(pluginId);
    void remember(SourceState state) {
      if (stamp == null || !_needsNetwork(searcher)) return;
      final section = RememberedSection(
        _plainRows[id] ?? const [],
        nextPage: state.nextPage,
        usedPages: _tokens[id] ?? const {},
      );
      final key = _keyOf(id, query);
      if (call == _Call.page) {
        _memory?.extend(key, pluginId, section, stamp);
      } else {
        _memory?.remember(key, pluginId, section, stamp);
      }
    }

    run.deadline = _clock.schedule(sourceDeadline, () {
      final applied = _settle(
        run,
        (current) => _failed(current, const SourceState.timedOut(), call),
      );
      if (applied) run.token.cancel();
    });
    void fail(Object error) => _settle(
      run,
      (current) => _failed(
        current,
        error is SearchSourceFailure ? error.state : const SourceState.failed(),
        call,
      ),
    );
    try {
      final answer = page != null && searcher is PagedSourceSearcher
          ? searcher.searchPage(query, page, run.token)
          : searcher.search(query, run.token);
      unawaited(
        answer.then(
          (r) => _settle(run, (current) {
            final next = call == _Call.page
                ? _appended(id, current, r)
                : _first(id, r);
            remember(next);
            return next;
          }),
          onError: fail,
        ),
      );
    } on Object catch (e) {
      fail(e);
    }
  }

  /// What the section shows when [call] ended in [failure]: a later page and
  /// a fresh start behind rows keep the rows.
  static SourceState _failed(
    SourceState current,
    SourceState failure,
    _Call call,
  ) => switch (call) {
    _Call.first => failure,
    _Call.behind => current,
    _Call.page || _Call.again => current.withPagingFailure(
      failure.status,
      retryAfterSeconds: failure.retryAfterSeconds,
    ),
  };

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

  SourceState _first(String sourceId, SourceResults r) {
    _tokens.remove(sourceId);
    _recalled.remove(sourceId);
    _plainRows[sourceId] = r.plainItems;
    return SourceState.done(r.items, nextPage: _usable(sourceId, r.nextPage));
  }

  SourceState _appended(
    String sourceId,
    SourceState current,
    SourceResults page,
  ) {
    final seen = {for (final r in current.results) r.itemId};
    final fresh = <SearchResultVm>[];
    final plain = <SearchResultVm>[...?_plainRows[sourceId]];
    for (final (i, row) in page.items.indexed) {
      if (!seen.add(row.itemId)) continue;
      fresh.add(row);
      plain.add(page.plainItems[i]);
    }
    _plainRows[sourceId] = plain;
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

  void _cancelAll() => _running.keys.toList().forEach(_cancelRun);

  void _cancelRun(String sourceId) {
    final run = _running.remove(sourceId);
    if (run == null || run.settled) return;
    run
      ..settled = true
      ..deadline?.cancel()
      ..token.cancel();
  }

  void _emit(SearchState next) {
    _state = next;
    if (!_disposed) _states.add(next);
  }
}

/// How a section starts, or goes on when plugins are asked.
enum _Step {
  /// Call the source.
  ask,

  /// Call it behind the rows it shows.
  behind,

  /// Show the remembered answer.
  recall,

  /// Not asked yet.
  wait,

  /// Not asked: there is no network.
  offline,
}

/// What a source is called for.
enum _Call {
  /// The first page of a section that shows no rows.
  first,

  /// The first page again behind the rows of the library.
  behind,

  /// The next page.
  page,

  /// The first page again because the token of a remembered section failed.
  again,
}

/// One source call (or one look into the memory).
final class _Run {
  _Run(this.generation, this.sourceId, this.token);

  final int generation;
  final String sourceId;
  final CancelToken token;
  Timer? deadline;
  bool settled = false;
}
