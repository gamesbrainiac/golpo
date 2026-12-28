/// Turns keystrokes into stamped, cancellable search queries, the library's
/// sooner than the plugins' (pure Dart).
library;

import 'dart:async';

import '../../playback/clock.dart';
import 'cancel_token.dart';
import 'query_normalizer.dart';

/// How long the user must stop typing before the library is searched. The
/// library uses no web service, so this only spares the database.
const Duration libraryQueryDelay = Duration(milliseconds: 300);

/// How long the user must stop typing before plugins are asked: they call web
/// services, which must not be asked for every pause (owner, 2026-12-28).
const Duration pluginQueryDelay = Duration(seconds: 2);

/// What the controller tells its listener.
sealed class QueryEvent {
  const QueryEvent();
}

/// A query to run: normalised [text], a monotonically increasing [generation]
/// and a [cancel] token that is cancelled when a newer event supersedes this
/// query, or the controller is disposed.
final class QueryIssued extends QueryEvent {
  /// Creates the event.
  const QueryIssued(
    this.text,
    this.generation,
    this.cancel, {
    this.asksPlugins = true,
  });

  /// The normalised query text.
  final String text;

  /// This query's generation (starts at 1).
  final int generation;

  /// Cancelled when this query is superseded.
  final CancelToken cancel;

  /// Whether plugins are asked now. When false only the library is, and a
  /// [PluginsAsked] of the same generation may follow.
  final bool asksPlugins;

  @override
  String toString() => 'QueryIssued($text, #$generation)';
}

/// Why plugins are asked for the query that is already shown.
enum PluginAskReason {
  /// The typing stopped for [pluginQueryDelay].
  pause,

  /// The user pressed Search (or ran a recent search) for the same query.
  submit,

  /// The user asked for fresh results.
  refresh,
}

/// Plugins are asked for the query already issued as [generation]; the
/// library's results stay in place.
final class PluginsAsked extends QueryEvent {
  /// Creates the event.
  const PluginsAsked(this.generation, this.reason);

  /// The generation of the query they are asked for.
  final int generation;
  final PluginAskReason reason;

  @override
  String toString() => 'PluginsAsked(#$generation, ${reason.name})';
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

/// Normalises, delays and stamps queries.
///
/// Typing issues a query for the library after [libraryQueryDelay] and asks
/// the plugins for it after [pluginQueryDelay], both counted from the last
/// keystroke; a query of fewer than [minPluginQueryLetters] letters waits for
/// [submit]. [submit] issues and asks at once.
///
/// Judgement calls: an unchanged normalised query never gets a new
/// generation, so its results stay where they are; submitting it again only
/// says so ([PluginsAsked]), and the coordinator asks the sources that have
/// no answer to show. A cleared state is not repeated while already cleared.
final class QueryController {
  /// Creates a controller whose events go to [listener], timed by [clock].
  QueryController({required this._clock, required this._listener});

  final Clock _clock;
  final void Function(QueryEvent) _listener;
  Timer? _libraryTimer;
  Timer? _pluginTimer;
  CancelToken? _token;
  String? _lastText;
  bool _pluginsAsked = false;
  int _generation = 0;
  bool _disposed = false;

  /// The generation of the latest event (0 before any).
  int get generation => _generation;

  /// Whether [generation] is still the latest, so its results may be shown.
  bool isCurrent(int generation) => !_disposed && generation == _generation;

  /// The text field changed: both waits start again. Below the floor the
  /// clear is immediate.
  void onChanged(String text) {
    if (_disposed) return;
    _cancelTimers();
    final query = normalizeQuery(text);
    if (!isQueryable(query)) {
      _emit(null);
      return;
    }
    if (query != _lastText) {
      _libraryTimer = _clock.schedule(libraryQueryDelay, () {
        _libraryTimer = null;
        _emit(query, asksPlugins: false);
      });
    } else if (_pluginsAsked) {
      return;
    }
    if (!asksPluginsByItself(query)) return;
    _pluginTimer = _clock.schedule(pluginQueryDelay, () {
      _pluginTimer = null;
      _ask(PluginAskReason.pause);
    });
  }

  /// The keyboard search action, or a recent search: every source is asked at
  /// once and no pending wait asks again.
  void submit(String text) => _now(text, PluginAskReason.submit);

  /// The user wants fresh results for [text]: plugins are asked even when
  /// their results are remembered. A text that is not the shown query yet is
  /// submitted.
  void refresh(String text) => _now(text, PluginAskReason.refresh);

  void _now(String text, PluginAskReason reason) {
    if (_disposed) return;
    _cancelTimers();
    final query = normalizeQuery(text);
    if (!isQueryable(query)) {
      _emit(null);
    } else if (query == _lastText) {
      _ask(reason);
    } else {
      _emit(query);
    }
  }

  void _ask(PluginAskReason reason) {
    _pluginsAsked = true;
    _listener(PluginsAsked(_generation, reason));
  }

  void _emit(String? query, {bool asksPlugins = true}) {
    if (query == null && _lastText == null) return;
    _token?.cancel();
    _generation++;
    _lastText = query;
    _pluginsAsked = query != null && asksPlugins;
    if (query == null) {
      _token = null;
      _listener(QueryCleared(_generation));
    } else {
      final token = _token = CancelToken();
      _listener(
        QueryIssued(query, _generation, token, asksPlugins: asksPlugins),
      );
    }
  }

  void _cancelTimers() {
    _libraryTimer?.cancel();
    _libraryTimer = null;
    _pluginTimer?.cancel();
    _pluginTimer = null;
  }

  /// Cancels the pending waits and the running query; nothing is emitted
  /// afterwards.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _cancelTimers();
    _token?.cancel();
    _token = null;
  }
}
