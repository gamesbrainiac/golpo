/// The [AudioBackend] the engine drives when the sound can move to a remote
/// output (add-playback task 7.9; design decision 15).
library;

import 'dart:async';

import '../audio_backend.dart';
import 'remote_audio_backend.dart';

/// Passes every call to the phone's player ([local]) or, after
/// [moveToRemote], to a [RemoteAudioBackend], so the engine, the position
/// saver, the sleep timer and the bookmarks see one player all the time.
///
/// Rules of a move:
///
/// - The phone and the receiver never sound together: the phone is paused
///   before the receiver starts, and [moveToLocal] always leaves the phone
///   paused.
/// - The receiver opens the file while the phone still plays, so a receiver
///   that refuses costs the listener nothing.
/// - Calls made during the hand-over itself wait and then reach the new
///   output. The status shows `buffering` with the play intent meanwhile, so
///   the hand-over is not taken for a pause.
/// - Decoded durations come from the phone's player alone. A receiver only
///   estimates the length of some files, and a changed file length would move
///   the book positions already saved.
/// - The gain ([setVolume]: boost, ducking, fade) is a local-only effect. It
///   is kept while a receiver plays and applied again on the phone, as is the
///   chosen speed.
final class OutputAudioBackend
    implements UpdatableAudioBackend, ExternallyMovedBackend {
  /// Creates the backend over the phone's player [local]. [dispose] also
  /// disposes [local] unless [ownsLocal] is false.
  OutputAudioBackend(this.local, {this.ownsLocal = true})
    : _active = local,
      _last = local.status {
    _follow(local);
  }

  /// The phone's player.
  final UpdatableAudioBackend local;

  /// Whether [local] ends with this object.
  final bool ownsLocal;

  UpdatableAudioBackend _active;
  final _localSubscriptions = <StreamSubscription<Object?>>[];
  final _remoteSubscriptions = <StreamSubscription<Object?>>[];
  final _statuses = StreamController<BackendStatus>.broadcast(sync: true);
  final _positions = StreamController<Duration>.broadcast(sync: true);
  final _indexes = StreamController<int>.broadcast(sync: true);
  final _durations = StreamController<FileDuration>.broadcast(sync: true);
  final _errors = StreamController<BackendError>.broadcast(sync: true);
  final _moves = StreamController<void>.broadcast(sync: true);

  List<BackendSource> _sources = const [];
  double _speed = 1;
  double _gain = 1;
  double _localGain = 1;

  /// What is shown while a hand-over runs, instead of the players.
  ({BackendStatus status, int index, Duration position})? _shown;
  BackendStatus _last;

  Future<void>? _transfer;
  int _calls = 0;
  Completer<void>? _callsDone;
  bool _disposed = false;

  /// The files of the book that is open, in order; empty when none is.
  List<BackendSource> get sources => List.unmodifiable(_sources);

  /// The receiver's player, or null while the phone plays.
  RemoteAudioBackend? get remote => switch (_active) {
    final RemoteAudioBackend r => r,
    _ => null,
  };

  @override
  BackendStatus get status => _shown?.status ?? _active.status;
  @override
  Stream<BackendStatus> get statuses => _statuses.stream;
  @override
  Duration get position => _shown?.position ?? _active.position;
  @override
  Stream<Duration> get positions => _positions.stream;
  @override
  int get currentIndex => _shown?.index ?? _active.currentIndex;
  @override
  Stream<int> get currentIndexes => _indexes.stream;
  @override
  Stream<FileDuration> get durations => _durations.stream;
  @override
  Stream<BackendError> get errors => _errors.stream;
  @override
  Stream<void> get externalMoves => _moves.stream;
  @override
  double get maxVolume => local.maxVolume;

  void _follow(AudioBackend from) {
    bool live() => !_disposed && identical(from, _active) && _shown == null;
    (identical(from, local) ? _localSubscriptions : _remoteSubscriptions)
        .addAll([
          if (from is ExternallyMovedBackend)
            from.externalMoves.listen((_) {
              if (live()) _moves.add(null);
            }),
          from.statuses.listen((_) {
            if (live()) _publishStatus();
          }),
          from.positions.listen((p) {
            if (live()) _positions.add(p);
          }),
          from.currentIndexes.listen((i) {
            if (live()) _indexes.add(i);
          }),
          from.errors.listen((e) {
            if (live()) _errors.add(e);
          }),
          if (identical(from, local))
            from.durations.listen((d) {
              if (!_disposed) _durations.add(d);
            }),
        ]);
  }

  void _publishStatus() {
    final now = status;
    if (_disposed || now == _last) return;
    _last = now;
    _statuses.add(now);
  }

  // Calls.

  /// Runs [call] on the current output, after a hand-over under way. Without
  /// one it runs at once.
  Future<void> _use(Future<void> Function(UpdatableAudioBackend b) call) async {
    while (_transfer != null) {
      await _transfer;
    }
    _calls++;
    try {
      await call(_active);
    } finally {
      if (--_calls == 0) {
        _callsDone?.complete();
        _callsDone = null;
      }
    }
  }

  /// Runs [body] with no call under way and holds new ones back.
  Future<void> _handOver(Future<void> Function() body) async {
    while (_transfer != null) {
      await _transfer;
    }
    final done = Completer<void>();
    _transfer = done.future;
    try {
      if (_calls > 0) await (_callsDone ??= Completer<void>()).future;
      if (!_disposed) await body();
    } finally {
      _shown = null;
      _transfer = null;
      done.complete();
      _publishStatus();
    }
  }

  @override
  Future<void> load(
    List<BackendSource> sources, {
    int index = 0,
    Duration position = Duration.zero,
  }) => _use((b) {
    // The list counts from the call on (a move during a slow load takes the
    // new book), unless the arguments are refused.
    if (!_disposed && index >= 0 && index < sources.length) {
      _sources = List.of(sources);
    }
    return b.load(sources, index: index, position: position);
  });

  @override
  Future<void> updateSources(List<BackendSource> sources) => _use((b) async {
    await b.updateSources(sources);
    _sources = List.of(sources);
  });

  @override
  Future<void> play() => _use((b) => b.play());

  @override
  Future<void> pause() => _use((b) => b.pause());

  @override
  Future<void> seek(int index, Duration position) =>
      _use((b) => b.seek(index, position));

  @override
  Future<void> setSpeed(double speed) => _use((b) async {
    await b.setSpeed(speed);
    _speed = speed;
  });

  @override
  Future<void> setVolume(double volume) => _use((b) async {
    if (identical(b, local)) {
      await b.setVolume(volume);
      _localGain = volume;
    } else if (volume < 0 || volume > maxVolume) {
      throw ArgumentError.value(volume, 'volume');
    }
    _gain = volume;
  });

  @override
  Future<void> stop() => _use((b) async {
    await b.stop();
    _sources = const [];
  });

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    for (final s in [..._localSubscriptions, ..._remoteSubscriptions]) {
      await s.cancel();
    }
    await _statuses.close();
    await _positions.close();
    await _indexes.close();
    await _durations.close();
    await _errors.close();
    await _moves.close();
    if (ownsLocal) await local.dispose();
  }

  // Moves.

  /// Moves the sound to [to] at the same position and speed, playing when
  /// the phone was playing. Returns whether it did.
  ///
  /// When it did not, the phone plays on as before; [abandon] is called first
  /// to end the session and says whether the receiver is certain to be
  /// silent. If it is not, a phone that had already stopped stays paused.
  Future<bool> moveToRemote(
    RemoteAudioBackend to, {
    required Future<bool> Function() abandon,
  }) async {
    if (_disposed || !identical(_active, local)) return false;
    // Open the file while the phone plays on.
    var opened = _sources;
    if (opened.isNotEmpty) {
      await to.setSpeed(_speed);
      await to.load(
        opened,
        index: local.currentIndex,
        position: local.position,
      );
      if (to.status.phase != BackendPhase.ready) {
        await abandon();
        return false;
      }
    }
    var moved = false;
    await _handOver(() async {
      final playing = local.status.playing;
      if (_sources.isNotEmpty) {
        _show(
          BackendStatus(BackendPhase.buffering, playing: playing),
          local.currentIndex,
          local.position,
        );
        if (playing) await local.pause();
        final index = local.currentIndex;
        final position = local.position;
        _show(_shown!.status, index, position);
        await to.setSpeed(_speed);
        if (identical(opened, _sources)) {
          await to.seek(index, position);
        } else {
          opened = _sources;
          await to.load(opened, index: index, position: position);
        }
        if (playing && to.status.phase == BackendPhase.ready) await to.play();
        if (to.status.phase != BackendPhase.ready ||
            to.status.playing != playing) {
          final silent = await abandon();
          if (playing && silent && !_disposed) await local.play();
          return;
        }
      } else {
        // The book was closed while the receiver opened it.
        if (opened.isNotEmpty) await to.stop();
        await to.setSpeed(_speed);
      }
      if (_disposed) return;
      _active = to;
      _follow(to);
      moved = true;
      // Nothing of the book stays open on the phone, so nothing there can
      // sound while the receiver plays.
      await local.stop();
    });
    return moved;
  }

  /// Brings the book back to the phone, paused, at the last position the
  /// receiver confirmed.
  Future<void> moveToLocal() => _handOver(() async {
    final from = remote;
    if (from == null) return;
    final index = from.currentIndex;
    final position = from.status.isSounding
        ? from.position
        : from.confirmedPosition;
    _show(
      _sources.isEmpty
          ? BackendStatus.idle
          : const BackendStatus(BackendPhase.buffering),
      index,
      position,
    );
    for (final s in _remoteSubscriptions) {
      unawaited(s.cancel());
    }
    _remoteSubscriptions.clear();
    _active = local;
    await local.setSpeed(_speed);
    if (_localGain != _gain) {
      await local.setVolume(_gain);
      _localGain = _gain;
    }
    if (_sources.isNotEmpty) {
      BackendError? failure;
      final errors = local.errors.listen((e) => failure = e);
      await local.load(_sources, index: index, position: position);
      await errors.cancel();
      _shown = null;
      final e = failure;
      if (e != null && !_disposed) _errors.add(e);
    }
    _shown = null;
    if (_disposed) return;
    // The state may stand a little past the last confirmed position.
    _moves.add(null);
    _publishStatus();
    _positions.add(this.position);
  });

  void _show(BackendStatus status, int index, Duration position) {
    _shown = (status: status, index: index, position: position);
    _publishStatus();
  }
}
