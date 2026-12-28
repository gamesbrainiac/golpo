/// Keeps the work a plugin's host calls cause off the picture (task 2.20 of
/// add-plugin-runtime; design D2). Host services live on the UI isolate, so
/// whatever they compute there delays the next frame. Three rules bound it:
///
/// 1. A pure computation on the plugin's own data runs in the plugin's
///    worker isolate and never reaches the UI isolate ([workerHostMembers]).
///    Its input stays out of the heap the isolates share, whose collections
///    stop the UI isolate too (task 2.22).
/// 2. Work whose cost grows with a large value (over [hostInlineWorkChars])
///    runs in a short-lived isolate of the app, one at a time per plugin
///    ([runOffUi]).
/// 3. Everything else a plugin causes (many small requests, log lines) takes
///    at most a share of the UI isolate's time ([UiShare]).
///
/// None of this moves a decision: grants, allowlists, quotas and redaction
/// are still checked on the UI isolate, where plugin code cannot reach.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:isolate';

import '../services/plugin_fetch_service.dart' show prepareFetchArguments;
import '../services/plugin_storage_service.dart' show prepareStorageSet;
import 'host_bridge.dart';

/// Largest value (host-call arguments, a result, a response body), in UTF-16
/// units or bytes, that the host decodes or encodes on the UI isolate: 16
/// KiB, well under a millisecond on a phone. Larger ones are handled in
/// another isolate, one at a time per plugin.
// not-a-limit: where the work runs; nothing is refused
const int hostInlineWorkChars = 16 * 1024;

/// UI isolate time one plugin's host calls and log lines may use in one go
/// before the rest waits its turn: 4 milliseconds, a quarter of a 60 Hz
/// frame.
// not-a-limit: when the work runs; nothing is refused
const Duration hostUiSlice = Duration(milliseconds: 4);

/// How long that plugin's work then rests, as a multiple of the time used.
// not-a-limit: when the work runs; nothing is refused
const int hostUiRestFactor = 3;

/// The async host members the plugin's own worker isolate computes. They use
/// nothing but their arguments: no secret, no permission, no app state.
const Set<String> workerHostMembers = {'crypto.sha256'};

/// A host result already encoded as the JSON array of one value that the
/// bridge carries, made off the UI isolate.
final class EncodedHostResult {
  EncodedHostResult(Object? value) : json = jsonEncode([value]);

  final String json;
}

/// Decodes the arguments of [member] and, for the members that encode them
/// again (a stored value, a request body), does that too, so that the UI
/// isolate gets the finished bytes. Throws [FormatException] when
/// [argsJson] is not a JSON array.
List<Object?> decodeHostArguments(
  String member,
  String argsJson, {
  bool prepare = false,
}) {
  final Object? args;
  try {
    args = jsonDecode(argsJson);
  } on FormatException {
    throw const FormatException('host arguments are not JSON');
  }
  if (args is! List<Object?>) {
    throw const FormatException('host arguments are not an array');
  }
  if (!prepare) return args;
  return switch (member) {
    'storage.set' => prepareStorageSet(args),
    'fetch' => prepareFetchArguments(args),
    _ => args,
  };
}

/// Called on the UI isolate with the name of the isolate that did a piece of
/// [runOffUi] work. For tests only.
void Function(String isolate)? onOffUiWorkForTesting;

/// The end of each plugin's queue of [runOffUi] work.
final _queues = <String, Future<void>>{};

/// Runs [work] in a short-lived isolate of the app and completes with its
/// result, or with what it threw. One piece at a time per plugin, in order,
/// so a plugin occupies at most one more thread. A piece whose
/// [cancellation] fired before its turn is not run.
///
/// [work] must capture only sendable values; its result is handed over
/// without a copy.
Future<R> runOffUi<R>(
  String pluginId,
  R Function() work, {
  HostCallCancellation? cancellation,
}) {
  final result = (_queues[pluginId] ?? Future<void>.value()).then((_) async {
    if (cancellation?.isCancelled ?? false) {
      throw const HostCallError(
        'plugin-fault',
        'the host call was cancelled',
        reason: 'host-error',
      );
    }
    final (isolate, value) = await _spawn(pluginId, work);
    onOffUiWorkForTesting?.call(isolate);
    return value;
  });
  final tail = result.then<void>((_) {}, onError: (Object _) {});
  _queues[pluginId] = tail;
  unawaited(
    tail.then((_) {
      if (identical(_queues[pluginId], tail)) _queues.remove(pluginId);
    }),
  );
  return result;
}

// Its own function: the closure sent to the isolate captures only these two.
Future<(String, R)> _spawn<R>(String pluginId, R Function() work) =>
    Isolate.run(
      () => (Isolate.current.debugName ?? '', work()),
      debugName: 'plugin $pluginId (host work)',
    );

/// One plugin's share of the UI isolate. Work runs at once while the plugin
/// has used less than [hostUiSlice] lately, and otherwise waits, in order,
/// until the UI isolate has been free of it for [hostUiRestFactor] times as
/// long as it was busy: about a quarter of the time at most, however much
/// the plugin asks for.
final class UiShare {
  final _queue = Queue<FutureOr<void> Function()>();
  final _clock = Stopwatch()..start();

  /// When the work done since [_since] has been rested off.
  Duration _since = Duration.zero;
  Duration _spent = Duration.zero;
  bool _running = false;
  Timer? _timer;
  Completer<void>? _idle;

  /// Whether nothing waits or runs.
  bool get isIdle => _queue.isEmpty && !_running;

  /// Completes when everything given to [run] so far is done.
  Future<void> get idle =>
      isIdle ? Future.value() : (_idle ??= Completer<void>()).future;

  /// Runs [work] now or in its turn. Only its synchronous part counts; the
  /// next piece waits for a future it returns. [work] must not throw.
  void run(FutureOr<void> Function() work) {
    _queue.add(work);
    if (!_running && _timer == null) _drain();
  }

  /// How long to wait before the next piece may run.
  Duration _rest() {
    if (_spent == Duration.zero) return Duration.zero;
    final due = _since + _spent * (1 + hostUiRestFactor);
    final now = _clock.elapsed;
    if (now >= due) {
      _spent = Duration.zero;
      return Duration.zero;
    }
    return _spent < hostUiSlice ? Duration.zero : due - now;
  }

  void _drain() {
    while (_queue.isNotEmpty) {
      final rest = _rest();
      if (rest > Duration.zero) {
        _timer = Timer(rest, () {
          _timer = null;
          _drain();
        });
        return;
      }
      final work = _queue.removeFirst();
      final started = _clock.elapsed;
      if (_spent == Duration.zero) _since = started;
      _running = true;
      final pending = work();
      _spent += _clock.elapsed - started;
      if (pending is Future<void>) {
        unawaited(
          pending.whenComplete(() {
            _running = false;
            _drain();
          }),
        );
        return;
      }
      _running = false;
    }
    _idle?.complete();
    _idle = null;
  }
}
