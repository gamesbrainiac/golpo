/// Turns keystrokes into stamped, cancellable search queries (pure Dart).
library;

import 'dart:async';

import '../../playback/clock.dart';
import 'cancel_token.dart';
import 'query_normalizer.dart';

/// How long the user must stop typing before a query is issued.
const Duration queryDebounce = Duration(milliseconds: 300);

/// What the controller tells its listener.
sealed class QueryEvent {
  const QueryEvent();
}

/// A query to run: normalised [text], a monotonically increasing [generation]
/// and a [cancel] token that is cancelled when a newer event supersedes this
/// query, or the controller is disposed.
final class QueryIssued extends QueryEvent {
  /// Creates the event.
  const QueryIssued(this.text, this.generation, this.cancel);

  /// The normalised query text.
  final String text;

  /// This query's generation (starts at 1).
  final int generation;

  /// Cancelled when this query is superseded.
  final CancelToken cancel;

  @override
  String toString() => 'QueryIssued($text, #$generation)';
}

/// The query fell below the minimum length (or was emptied): nothing runs, the
/// previous query was cancelled and the screen offers recent searches.
final class QueryCleared extends QueryEvent {
  /// Creates the event for [generation].
  const QueryCleared(this.generation);

  /// The generation stamped on this event; older results are stale.
  final int generation;

  @override
  String toString() => 'QueryCleared(#$generation)';
}

/// Normalises, debounces and stamps queries.
///
/// Judgement calls: an unchanged normalised query typed again does not
/// re-emit (the debounce just lapses) but [submit] always re-emits, and a
/// cleared state is not repeated while already cleared.
final class QueryController {
  /// Creates a controller whose events go to [listener], timed by [clock].
  QueryController({required this._clock, required this._listener});

  final Clock _clock;
  final void Function(QueryEvent) _listener;
  Timer? _timer;
  CancelToken? _token;
  String? _lastText;
  int _generation = 0;
  bool _disposed = false;

  /// The generation of the latest event (0 before any).
  int get generation => _generation;

  /// Whether [generation] is still the latest, so its results may be shown.
  bool isCurrent(int generation) => !_disposed && generation == _generation;

  /// The text field changed: wait [queryDebounce] after the last call, then
  /// emit. Below the floor the clear is immediate.
  void onChanged(String text) {
    if (_disposed) return;
    _timer?.cancel();
    final query = normalizeQuery(text);
    if (!isQueryable(query)) {
      _timer = null;
      _emit(null);
      return;
    }
    _timer = _clock.schedule(queryDebounce, () {
      _timer = null;
      if (query != _lastText) _emit(query);
    });
  }

  /// The keyboard search action: emit at once and drop any pending debounce.
  void submit(String text) {
    if (_disposed) return;
    _timer?.cancel();
    _timer = null;
    final query = normalizeQuery(text);
    _emit(isQueryable(query) ? query : null);
  }

  void _emit(String? query) {
    if (query == null && _lastText == null) return;
    _token?.cancel();
    _generation++;
    _lastText = query;
    if (query == null) {
      _token = null;
      _listener(QueryCleared(_generation));
    } else {
      final token = _token = CancelToken();
      _listener(QueryIssued(query, _generation, token));
    }
  }

  /// Cancels the pending debounce and the running query; nothing is emitted
  /// afterwards.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    _token?.cancel();
    _token = null;
  }
}
