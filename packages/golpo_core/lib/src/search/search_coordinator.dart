/// Runs every eligible source for a query and merges their states.
library;

import 'dart:async';

import '../../playback/clock.dart';
import 'cancel_token.dart';
import 'query_controller.dart';
import 'search_source.dart';
import 'search_state.dart';
import 'source_searcher.dart';
import 'source_state.dart';

/// How long one source may take before its section shows "Taking too long"
/// (the plugin gateway's own deadline remains the hard limit).
const Duration searchSourceDeadline = Duration(seconds: 15);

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
  });

  final Clock _clock;
  final List<SearchCandidate> Function() _candidates;

  /// The library, searched even when reading the candidate list fails (the
  /// library never depends on the plugin list).
  final SearchCandidate? _fallbackLibrary;

  /// The per-source deadline.
  final Duration sourceDeadline;

  final StreamController<SearchState> _states =
      StreamController<SearchState>.broadcast();
  SearchState _state = SearchState.initial();
  final Map<String, SourceSearcher> _searchers = {};
  final Map<String, _Run> _running = {};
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
    for (final c in _ordered(_safeCandidates())) {
      _searchers.putIfAbsent(c.searcher.source.id, () => c.searcher);
    }
    final generation = query.generation;
    _emit(
      SearchState(
        query: query.text,
        generation: generation,
        sections: [
          for (final s in _searchers.values)
            SearchSection(s.source, const SourceState.searching()),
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
      _start(searcher, query.text, generation);
    }
  }

  /// The query fell below the floor: cancel everything and show no sections.
  void clear(QueryCleared event) {
    if (_disposed || event.generation <= _state.generation) return;
    _cancelAll();
    _searchers.clear();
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
    _emit(_state.withSourceState(sourceId, const SourceState.searching()));
    _start(searcher, _state.query, generation);
    return true;
  }

  /// Cancels every running call and closes [states]; nothing is emitted
  /// afterwards.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _cancelAll();
    _searchers.clear();
    unawaited(_states.close());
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

  void _start(SourceSearcher searcher, String query, int generation) {
    final id = searcher.source.id;
    final run = _Run(generation, id, CancelToken());
    _running[id] = run;
    run.deadline = _clock.schedule(sourceDeadline, () {
      if (_settle(run, const SourceState.timedOut())) run.token.cancel();
    });
    try {
      unawaited(
        searcher
            .search(query, run.token)
            .then(
              (r) => _settle(run, SourceState.done(r.items)),
              onError: (Object e) => _settle(run, _stateFor(e)),
            ),
      );
    } on Object catch (e) {
      _settle(run, _stateFor(e));
    }
  }

  static SourceState _stateFor(Object error) =>
      error is SearchSourceFailure ? error.state : const SourceState.failed();

  /// Applies [state] for [run] once; returns whether it was applied.
  bool _settle(_Run run, SourceState state) {
    if (run.settled || _disposed) return false;
    run.settled = true;
    run.deadline?.cancel();
    if (_running[run.sourceId] != run) return false;
    _running.remove(run.sourceId);
    if (run.generation != _state.generation) return false;
    _emit(_state.withSourceState(run.sourceId, state));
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
