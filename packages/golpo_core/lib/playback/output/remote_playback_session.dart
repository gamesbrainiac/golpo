/// The Cast session: starting, controlling, losing and ending it
/// (add-playback task 7.9; spec "Remote playback" to "Ending a remote
/// session").
library;

import 'dart:async';

import '../clock.dart';
import 'cast_session_limits.dart';
import 'output_audio_backend.dart';
import 'remote_audio_backend.dart';
import 'remote_transport.dart';

/// Where a [RemotePlaybackSession] is.
enum RemoteSessionPhase {
  /// The phone is the output.
  idle,

  /// A receiver was chosen; the phone is still the output.
  connecting,

  /// The receiver is the output.
  active,

  /// The receiver is the output and cannot be reached; Golpo waits for it.
  reconnecting,
}

/// Why a session that had started ended.
enum RemoteSessionEndReason {
  /// The listener chose another output.
  chosen,

  /// The receiver ended it: it was unplugged, stopped or taken over.
  endedByReceiver,

  /// The receiver could not be reached for
  /// [CastSessionLimits.reconnectTimeout].
  unreachable,
}

/// How a started session ended.
final class RemoteSessionEnd {
  /// Creates the end of a session on [device].
  const RemoteSessionEnd(this.device, this.reason);

  /// The receiver.
  final RemoteDevice device;

  /// Why it ended.
  final RemoteSessionEndReason reason;

  /// The explanation for the listener, or null when they ended it.
  String? get message => switch (reason) {
    RemoteSessionEndReason.chosen => null,
    RemoteSessionEndReason.endedByReceiver =>
      '${device.name} stopped playing. The book is paused on this phone.',
    RemoteSessionEndReason.unreachable =>
      'Golpo lost the connection to ${device.name}. '
          'The book is paused on this phone.',
  };

  @override
  bool operator ==(Object other) =>
      other is RemoteSessionEnd &&
      other.device == device &&
      other.reason == reason;

  @override
  int get hashCode => Object.hash(device, reason);

  @override
  String toString() => 'RemoteSessionEnd($device, ${reason.name})';
}

/// What the picker and the player show of the session.
final class RemoteSessionState {
  /// Creates a state.
  const RemoteSessionState({
    this.phase = RemoteSessionPhase.idle,
    this.device,
    this.volume = 1,
    this.reportedSpeed = 1,
    this.lastEnd,
  });

  /// Where the session is.
  final RemoteSessionPhase phase;

  /// The receiver, or null when [phase] is idle.
  final RemoteDevice? device;

  /// The receiver's volume from 0 to 1.
  final double volume;

  /// The speed the receiver plays at.
  final double reportedSpeed;

  /// How the last session ended; null before the first end and again once a
  /// new session is chosen.
  final RemoteSessionEnd? lastEnd;

  /// Whether the receiver is the output.
  bool get isRemote =>
      phase == RemoteSessionPhase.active ||
      phase == RemoteSessionPhase.reconnecting;

  /// "Reconnecting" while the receiver cannot be reached, else null.
  String? get statusText =>
      phase == RemoteSessionPhase.reconnecting ? 'Reconnecting' : null;

  /// The speed the speed control shows when the listener chose [chosen]: on a
  /// receiver what it reports.
  double shownSpeed(double chosen) => isRemote ? reportedSpeed : chosen;

  /// The note beside the speed control when the receiver does not play at
  /// [chosen], else null.
  String? speedNote(double chosen) =>
      isRemote &&
          (reportedSpeed - chosen).abs() > CastSessionLimits.rateTolerance
      ? 'Limited by this device'
      : null;

  @override
  bool operator ==(Object other) =>
      other is RemoteSessionState &&
      other.phase == phase &&
      other.device == device &&
      other.volume == volume &&
      other.reportedSpeed == reportedSpeed &&
      other.lastEnd == lastEnd;

  @override
  int get hashCode =>
      Object.hash(phase, device, volume, reportedSpeed, lastEnd);

  @override
  String toString() =>
      'RemoteSessionState(${phase.name}, $device, volume: $volume, '
      'speed: $reportedSpeed, $lastEnd)';
}

/// How [RemotePlaybackSession.start] ended.
enum RemoteStartOutcome {
  /// The receiver is the output.
  started,

  /// The receiver is not on the network any more.
  unavailable,

  /// The receiver did not accept the session or the book in time. The phone
  /// is still the output.
  failed,

  /// Another choice was made meanwhile.
  superseded,
}

/// Owns the one Cast session of the app, over the [OutputAudioBackend] the
/// engine plays through.
///
/// - [start] moves the book to a receiver, keeping position, speed and play
///   state. Until the receiver has it the phone plays on.
/// - However a session ends, the book returns to the phone **paused** at the
///   last position and nothing starts there by itself.
/// - When the connection drops, the transport tries to get the session back;
///   after [CastSessionLimits.reconnectTimeout] the session ends. A receiver
///   that comes back after that is stopped, so it does not play next to the
///   phone.
/// - Nothing is started at launch, and a session the transport brings along
///   is not taken over (spec "No automatic cast").
///
/// It must live as long as the engine, not as long as the picker.
final class RemotePlaybackSession {
  /// Creates an idle session.
  RemotePlaybackSession({
    required this.transport,
    required this.output,
    required this.addresses,
    this.clock = const SystemClock(),
  }) {
    _connections = transport.connectionChanges.listen(_onConnection);
  }

  /// The way to the receivers.
  final RemoteTransport transport;

  /// The engine's backend.
  final OutputAudioBackend output;

  /// Where receivers fetch the book's files.
  final RemoteMediaAddresses addresses;

  /// Time and timers.
  final Clock clock;

  late final StreamSubscription<RemoteConnection> _connections;
  final _changes = StreamController<RemoteSessionState>.broadcast();
  var _state = const RemoteSessionState();

  RemoteAudioBackend? _backend;
  final _backendSubscriptions = <StreamSubscription<void>>[];

  /// The receiver of a session that ended without reaching it.
  String? _abandoned;
  bool _lostWhileStarting = false;
  int _attempt = 0;
  Completer<void>? _cancelConnect;
  Timer? _reconnectTimer;
  Future<void> _queue = Future.value();
  bool _disposed = false;

  /// The state now.
  RemoteSessionState get state => _state;

  /// [state] after each change. A broadcast stream.
  Stream<RemoteSessionState> get changes => _changes.stream;

  /// Completes when every start and end asked for so far is done.
  Future<void> get idle => _queue;

  void _set(RemoteSessionState next) {
    if (_disposed || next == _state) return;
    _state = next;
    _changes.add(next);
  }

  Future<T> _serial<T>(Future<T> Function() body) {
    final result = _queue.then((_) => body());
    _queue = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  /// Moves the book to the receiver [id]. A session on another receiver ends
  /// first, which pauses the book, and it stays paused on the new one.
  Future<RemoteStartOutcome> start(String id) async {
    if (_disposed) return RemoteStartOutcome.superseded;
    if (_state.isRemote && _state.device?.id == id) {
      return RemoteStartOutcome.started;
    }
    final attempt = _supersede();
    return _serial(() => _start(id, attempt));
  }

  /// Ends the session, or a [start] under way: the receiver stops and the
  /// book is on the phone, paused at the same position. Does nothing when
  /// there is none.
  Future<void> end() {
    _supersede();
    return _serial(() => _finish(RemoteSessionEndReason.chosen));
  }

  int _supersede() {
    final cancel = _cancelConnect;
    if (cancel != null && !cancel.isCompleted) cancel.complete();
    return ++_attempt;
  }

  Future<RemoteStartOutcome> _start(String id, int attempt) async {
    bool stale() => _disposed || attempt != _attempt;
    if (stale()) return RemoteStartOutcome.superseded;
    final device = transport.devices.where((d) => d.id == id).firstOrNull;
    if (device == null) return RemoteStartOutcome.unavailable;
    await _finish(RemoteSessionEndReason.chosen);
    if (stale()) return RemoteStartOutcome.superseded;
    _abandoned = null;
    _lostWhileStarting = false;
    _set(
      RemoteSessionState(phase: RemoteSessionPhase.connecting, device: device),
    );
    if (!await _connect(id) || stale()) {
      await _disconnect();
      _set(const RemoteSessionState());
      return stale()
          ? RemoteStartOutcome.superseded
          : RemoteStartOutcome.failed;
    }
    final backend = _backend = RemoteAudioBackend(
      transport: transport,
      receiver: device,
      addresses: addresses,
      clock: clock,
    );
    if (transport.connection != RemoteConnection.connected) {
      _lostWhileStarting = true;
      backend.connectionLost();
    }
    final moved = await output.moveToRemote(backend, abandon: _disconnect);
    if (!moved) {
      _backend = null;
      await backend.dispose();
      await addresses.close();
      _set(const RemoteSessionState());
      return stale()
          ? RemoteStartOutcome.superseded
          : RemoteStartOutcome.failed;
    }
    _backendSubscriptions
      ..add(backend.reports.listen((_) => _publish()))
      ..add(backend.takeovers.listen((_) => _lose(stopReceiver: false)));
    _publish(phase: RemoteSessionPhase.active);
    if (_lostWhileStarting) _onConnection(transport.connection);
    return RemoteStartOutcome.started;
  }

  void _publish({RemoteSessionPhase? phase}) {
    final backend = _backend;
    if (backend == null) return;
    _set(
      RemoteSessionState(
        phase: phase ?? _state.phase,
        device: backend.receiver,
        volume: backend.receiverVolume,
        reportedSpeed: backend.reportedRate,
      ),
    );
  }

  /// Connects within [CastSessionLimits.connectTimeout]; false when it fails
  /// or another choice is made.
  Future<bool> _connect(String id) async {
    final done = Completer<bool>();
    void finish(bool ok) {
      if (!done.isCompleted) done.complete(ok);
    }

    final cancel = _cancelConnect = Completer<void>();
    unawaited(cancel.future.then((_) => finish(false)));
    final timer = clock.schedule(
      CastSessionLimits.connectTimeout,
      () => finish(false),
    );
    unawaited(
      Future.sync(() => transport.connect(id)).then((_) {
        if (!done.isCompleted) return finish(true);
        // Too late: nobody waits for this session any more.
        if (_state.phase == RemoteSessionPhase.idle) unawaited(_disconnect());
      }, onError: (Object _) => finish(false)),
    );
    final ok = await done.future;
    timer.cancel();
    _cancelConnect = null;
    return ok;
  }

  /// Ends the transport's session; whether it confirmed.
  Future<bool> _disconnect({bool stopReceiver = true}) async {
    final done = Completer<bool>();
    void finish(bool ok) {
      if (!done.isCompleted) done.complete(ok);
    }

    final timer = clock.schedule(
      CastSessionLimits.commandTimeout,
      () => finish(false),
    );
    unawaited(
      Future.sync(() => transport.disconnect(stopReceiver: stopReceiver))
          .then((_) => finish(true), onError: (Object _) => finish(false)),
    );
    final ok = await done.future;
    timer.cancel();
    return ok;
  }

  void _onConnection(RemoteConnection connection) {
    if (_disposed) return;
    final backend = _backend;
    if (backend == null) {
      final back = transport.connected?.id;
      if (connection == RemoteConnection.connected &&
          back != null &&
          back == _abandoned) {
        _abandoned = null;
        unawaited(_disconnect());
      }
      return;
    }
    if (!_state.isRemote) {
      // Still moving the book over: the move fails or, when it was nearly
      // done, this is looked at again after it.
      if (connection != RemoteConnection.connected) {
        _lostWhileStarting = true;
        backend.connectionLost();
      }
      return;
    }
    switch (connection) {
      case RemoteConnection.reconnecting:
        backend.connectionLost();
        _publish(phase: RemoteSessionPhase.reconnecting);
        _reconnectTimer ??= clock.schedule(
          CastSessionLimits.reconnectTimeout,
          () => _lose(reason: RemoteSessionEndReason.unreachable),
        );
      case RemoteConnection.connected:
        if (transport.connected?.id != backend.receiver.id) {
          _lose();
          return;
        }
        _reconnectTimer?.cancel();
        _reconnectTimer = null;
        _publish(phase: RemoteSessionPhase.active);
        unawaited(backend.connectionRestored());
      case RemoteConnection.disconnected:
        _lose();
    }
  }

  /// The session is gone without the listener's doing.
  void _lose({
    RemoteSessionEndReason reason = RemoteSessionEndReason.endedByReceiver,
    bool stopReceiver = true,
  }) {
    final backend = _backend;
    if (backend == null) return;
    // At once: nothing more goes to the receiver and the position holds.
    backend.connectionLost();
    unawaited(
      _serial(() async {
        if (!identical(backend, _backend)) return;
        await _finish(reason, stopReceiver: stopReceiver);
      }),
    );
  }

  Future<void> _finish(
    RemoteSessionEndReason reason, {
    bool stopReceiver = true,
  }) async {
    final backend = _backend;
    if (backend == null) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    final reachable = _state.phase == RemoteSessionPhase.active;
    if (reason == RemoteSessionEndReason.chosen) {
      // Stop the sound first; the pause also fixes the position.
      await backend.pause();
    }
    _backend = null;
    for (final s in _backendSubscriptions) {
      await s.cancel();
    }
    _backendSubscriptions.clear();
    await output.moveToLocal();
    final confirmed = await _disconnect(stopReceiver: stopReceiver);
    if (stopReceiver && (!confirmed || !reachable)) {
      _abandoned = backend.receiver.id;
    }
    await backend.dispose();
    await addresses.close();
    _set(
      RemoteSessionState(lastEnd: RemoteSessionEnd(backend.receiver, reason)),
    );
  }

  // Volume.

  /// Sets the receiver's volume, from 0 to 1. Without a session it does
  /// nothing.
  Future<void> setVolume(double volume) async {
    if (_state.isRemote) await _backend?.setReceiverVolume(volume);
  }

  /// A press of a hardware volume button. Returns whether the session took
  /// it: then the phone's media volume must not change, also while the
  /// receiver cannot be reached.
  bool handleVolumeButton({required bool up}) {
    final backend = _backend;
    if (backend == null || !_state.isRemote) return false;
    const step = CastSessionLimits.volumeStep;
    unawaited(
      backend.setReceiverVolume(backend.receiverVolume + (up ? step : -step)),
    );
    return true;
  }

  /// Ends the session and stops listening. The transport and the output are
  /// left to their owners.
  Future<void> dispose() async {
    if (_disposed) return;
    await end();
    _disposed = true;
    await _connections.cancel();
    await _changes.close();
  }
}
