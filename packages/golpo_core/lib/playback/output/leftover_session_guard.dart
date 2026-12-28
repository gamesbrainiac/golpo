/// Keeps the phone silent while a speaker may still play for an earlier run of
/// the app (add-playback task 7.24; spec "Remote playback").
library;

import 'dart:async';

import '../clock.dart';
import 'cast_client.dart';
import 'cast_session_limits.dart';

/// Android may kill the app while it casts. The speaker then plays on what it
/// has buffered, and a book restored on the phone would sound next to it.
///
/// The session is **ended**, not picked up: the file server died with the
/// app, so what the speaker had cannot go on anyway, and the spec wants no
/// remote playback at launch.
///
/// - [start] asks the platform to end it, once, when the engine is created.
/// - [maySound] is asked before the phone makes a sound and waits for that
///   answer. When the speaker did not confirm in time the first play is
///   refused and [blocked] says so, so that the app can explain it; the next
///   play is the listener's decision and goes ahead.
///
/// Without a session of an earlier run it answers yes at once.
final class LeftoverSessionGuard {
  /// Creates the guard; nothing is asked before [start].
  LeftoverSessionGuard({required this.client, required this.clock});

  /// The Cast client.
  final CastClient client;

  /// Time and timers.
  final Clock clock;

  final _changes = StreamController<bool>.broadcast();
  Future<CastLeftover>? _check;
  CastLeftover? _found;
  bool _refused = false;
  bool _blocked = false;
  bool _disposed = false;

  /// Whether the last play was refused because a speaker may still sound.
  bool get blocked => _blocked;

  /// [blocked] after each change. A broadcast stream.
  Stream<bool> get changes => _changes.stream;

  /// Asks the platform once. Never throws.
  Future<void> start() => _check ??= _ask();

  Future<CastLeftover> _ask() async {
    final done = Completer<CastLeftover>();
    void finish(CastLeftover found) {
      if (!done.isCompleted) done.complete(found);
    }

    final timer = clock.schedule(
      CastSessionLimits.commandTimeout,
      () => finish(CastLeftover.unconfirmed),
    );
    unawaited(
      Future.sync(
        client.endLeftover,
      ).then(finish, onError: (Object _) => finish(CastLeftover.unconfirmed)),
    );
    final found = await done.future;
    timer.cancel();
    return _found = found;
  }

  /// Whether the phone may make a sound now.
  Future<bool> maySound() async {
    if (_check != null && _found == null) await _check;
    if (_found == CastLeftover.unconfirmed && !_refused) {
      _refused = true;
      _setBlocked(true);
      return false;
    }
    _setBlocked(false);
    return true;
  }

  /// The explanation was dismissed.
  void dismiss() => _setBlocked(false);

  void _setBlocked(bool next) {
    if (_blocked == next || _disposed) return;
    _blocked = next;
    _changes.add(next);
  }

  /// Closes [changes].
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _changes.close();
  }
}
