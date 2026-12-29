/// The Cast session: starting, controlling, losing and ending it
/// (add-playback task 7.9; spec "Remote playback" to "Ending a remote
/// session").
library;

import 'dart:async';

import '../clock.dart';
import 'cast_media.dart';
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

/// Why moving the book to a receiver did not happen (spec "Output errors" and
/// "Serving local files to Cast"). The phone stays the output, playing or
/// paused as it was, at the same position.
enum RemoteStartFailureKind {
  /// The receiver is not on the network any more.
  unavailable,

  /// The receiver did not accept the session or the book in time, or refused
  /// it.
  connectionFailed,

  /// The receiver plays for another app.
  busy,

  /// A file of the book is in a format the receiver cannot play.
  unsupportedFormat,

  /// The phone is not on a network the receiver can reach.
  notOnNetwork,
}

/// A move to a receiver that did not happen, with the words for the listener
/// and the ways forward.
final class RemoteStartFailure {
  /// Creates the failure of the move to [device]. [format] names the format
  /// of [RemoteStartFailureKind.unsupportedFormat].
  const RemoteStartFailure(this.kind, this.device, {this.format});

  /// What went wrong.
  final RemoteStartFailureKind kind;

  /// The receiver that was chosen.
  final RemoteDevice device;

  /// The format the receiver cannot play, upper case ("WMA"), or null.
  final String? format;

  /// The plain-words message. It names the receiver (and the format) and
  /// says where the book is.
  String get message => switch (kind) {
    RemoteStartFailureKind.unavailable => '${device.name} is not available',
    RemoteStartFailureKind.connectionFailed =>
      'Golpo could not connect to ${device.name}. '
          'The book stays where it was.',
    RemoteStartFailureKind.busy =>
      '${device.name} is in use by another app. '
          'You can take it over or cancel.',
    RemoteStartFailureKind.unsupportedFormat =>
      format == null || format == 'unknown'
          ? '${device.name} cannot play this kind of file. '
                'The book stays on this phone.'
          : '${device.name} cannot play $format files. '
                'The book stays on this phone.',
    RemoteStartFailureKind.notOnNetwork =>
      'This phone is not on the same network as ${device.name}. '
          'The book stays on this phone.',
  };

  /// Whether Retry is offered: the same choice again can work. Not for a
  /// format the receiver cannot play.
  bool get canRetry =>
      kind != RemoteStartFailureKind.busy &&
      kind != RemoteStartFailureKind.unsupportedFormat;

  /// Whether "Take over" is offered.
  bool get canTakeOver => kind == RemoteStartFailureKind.busy;

  @override
  bool operator ==(Object other) =>
      other is RemoteStartFailure &&
      other.kind == kind &&
      other.device == device &&
      other.format == format;

  @override
  int get hashCode => Object.hash(kind, device, format);

  @override
  String toString() => 'RemoteStartFailure(${kind.name}, $device, $format)';
}

/// What the picker and the player show of the session.
final class RemoteSessionState {
  /// Creates a state.
  const RemoteSessionState({
    this.phase = RemoteSessionPhase.idle,
    this.device,
    this.volume = 1,
    this.reportedSpeed = 1,
    this.networkLost = false,
    this.lastEnd,
    this.failure,
  });

  /// Where the session is.
  final RemoteSessionPhase phase;

  /// The receiver, or null when [phase] is idle.
  final RemoteDevice? device;

  /// The receiver's volume from 0 to 1.
  final double volume;

  /// The speed the receiver plays at.
  final double reportedSpeed;

  /// Whether the phone left the network the receiver fetches the book from:
  /// the receiver is paused and plays again when the phone is back.
  final bool networkLost;

  /// How the last session ended; null before the first end and again once a
  /// new session is chosen.
  final RemoteSessionEnd? lastEnd;

  /// Why the last choice of a receiver did not start; null before the first
  /// and again once a new choice is made, [RemotePlaybackSession.dismissFailure]
  /// is called or a session starts. The phone is the output while it is set.
  final RemoteStartFailure? failure;

  /// Whether the receiver is the output.
  bool get isRemote =>
      phase == RemoteSessionPhase.active ||
      phase == RemoteSessionPhase.reconnecting;

  /// The words beside the output while it is not simply playing: the network
  /// message while the phone is off the receiver's network, "Reconnecting"
  /// while the receiver cannot be reached, else null.
  String? get statusText => !isRemote
      ? null
      : networkLost
      ? networkLostMessage
      : phase == RemoteSessionPhase.reconnecting
      ? 'Reconnecting'
      : null;

  /// The message of spec "Phone leaves Wi-Fi".
  static const networkLostMessage = 'Phone is no longer on the same network';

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

  /// The note the picker shows while a receiver plays and volume boost is
  /// on ([boostOn]): boost is a local-only effect (the phone's gain), so it
  /// is left off on Cast and the setting stays on. Null on the phone, where
  /// boost applies, and while boost is off.
  String? boostNote({required bool boostOn}) =>
      isRemote && boostOn ? boostUnavailableNote : null;

  /// The words of [boostNote].
  static const boostUnavailableNote = 'Boost unavailable on this output';

  @override
  bool operator ==(Object other) =>
      other is RemoteSessionState &&
      other.phase == phase &&
      other.device == device &&
      other.volume == volume &&
      other.reportedSpeed == reportedSpeed &&
      other.networkLost == networkLost &&
      other.lastEnd == lastEnd &&
      other.failure == failure;

  @override
  int get hashCode => Object.hash(
    phase,
    device,
    volume,
    reportedSpeed,
    networkLost,
    lastEnd,
    failure,
  );

  @override
  String toString() =>
      'RemoteSessionState(${phase.name}, $device, volume: $volume, '
      'speed: $reportedSpeed, networkLost: $networkLost, $lastEnd, '
      '$failure)';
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

  /// The receiver plays for another app and was not taken over.
  busy,

  /// A file of the book is in a format the receiver cannot play.
  unsupportedFormat,

  /// The phone is not on a network the receiver can reach.
  notOnNetwork,

  /// Another choice was made meanwhile.
  superseded,
}

/// How a connect ended.
enum _Connect { ok, failed, busy }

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
    _remember(transport.devices);
    _devices = transport.devicesChanges.listen(_remember);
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
  late final StreamSubscription<List<RemoteDevice>> _devices;

  /// The receivers seen so far, so that a receiver that went offline can still
  /// be called by its name in "Kitchen is not available".
  final _known = <String, RemoteDevice>{};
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

  void _remember(List<RemoteDevice> devices) {
    for (final device in devices) {
      _known[device.id] = device;
    }
  }

  /// Moves the book to the receiver [id]. A session on another receiver ends
  /// first, which pauses the book, and it stays paused on the new one.
  ///
  /// When the move does not happen, [RemoteSessionState.failure] says why and
  /// the phone stays the output, playing or paused as it was, at the same
  /// position; nothing about the book changes. [name] is how the choice is
  /// called in messages (the picker row); it defaults to what discovery
  /// reported. With [takeOver] a receiver that plays for another app is taken
  /// from it.
  Future<RemoteStartOutcome> start(
    String id, {
    String? name,
    bool takeOver = false,
  }) async {
    if (_disposed) return RemoteStartOutcome.superseded;
    if (_state.isRemote && _state.device?.id == id) {
      return RemoteStartOutcome.started;
    }
    final attempt = _supersede();
    return _serial(() => _start(id, attempt, name, takeOver));
  }

  /// Tries the choice that failed again (the "Retry" of a connection that
  /// failed or a receiver that was not available).
  Future<RemoteStartOutcome> retry() {
    final failure = _state.failure;
    if (failure == null || !failure.canRetry) {
      return Future.value(RemoteStartOutcome.superseded);
    }
    return start(failure.device.id, name: failure.device.name);
  }

  /// Takes the receiver that plays for another app (the "Take over" of a busy
  /// receiver).
  Future<RemoteStartOutcome> takeOver() {
    final failure = _state.failure;
    if (failure == null || !failure.canTakeOver) {
      return Future.value(RemoteStartOutcome.superseded);
    }
    return start(failure.device.id, name: failure.device.name, takeOver: true);
  }

  /// Clears [RemoteSessionState.failure] (the "Cancel" of every error): the
  /// phone stays the output, as it already is.
  void dismissFailure() {
    if (_state.failure != null) _set(_stateWith(failure: null));
  }

  RemoteSessionState _stateWith({required RemoteStartFailure? failure}) =>
      RemoteSessionState(
        phase: _state.phase,
        device: _state.device,
        volume: _state.volume,
        reportedSpeed: _state.reportedSpeed,
        networkLost: _state.networkLost,
        lastEnd: _state.lastEnd,
        failure: failure,
      );

  RemoteStartOutcome _refuse(
    RemoteStartFailureKind kind,
    RemoteDevice device, {
    String? format,
  }) {
    _set(_stateWith(failure: RemoteStartFailure(kind, device, format: format)));
    return switch (kind) {
      RemoteStartFailureKind.unavailable => RemoteStartOutcome.unavailable,
      RemoteStartFailureKind.connectionFailed => RemoteStartOutcome.failed,
      RemoteStartFailureKind.busy => RemoteStartOutcome.busy,
      RemoteStartFailureKind.unsupportedFormat =>
        RemoteStartOutcome.unsupportedFormat,
      RemoteStartFailureKind.notOnNetwork => RemoteStartOutcome.notOnNetwork,
    };
  }

  /// Ends the session, or a [start] under way: the receiver stops and the
  /// book is on the phone, paused at the same position. Does nothing when
  /// there is none.
  Future<void> end() {
    _supersede();
    dismissFailure();
    return _serial(() => _finish(RemoteSessionEndReason.chosen));
  }

  int _supersede() {
    final cancel = _cancelConnect;
    if (cancel != null && !cancel.isCompleted) cancel.complete();
    return ++_attempt;
  }

  Future<RemoteStartOutcome> _start(
    String id,
    int attempt,
    String? name,
    bool takeOver,
  ) async {
    bool stale() => _disposed || attempt != _attempt;
    if (stale()) return RemoteStartOutcome.superseded;
    // A new choice clears the last error.
    dismissFailure();
    _remember(transport.devices);
    final found = transport.devices.where((d) => d.id == id).firstOrNull;
    final shown = RemoteDevice(
      id: id,
      name: name ?? found?.name ?? _known[id]?.name ?? 'That speaker',
    );
    // Everything that can be known before the receiver is asked comes first:
    // nothing is connected and nothing changes for the listener.
    if (found == null) {
      return _refuse(RemoteStartFailureKind.unavailable, shown);
    }
    final sources = output.sources;
    final formats = await addresses.formatsOf(sources);
    if (stale()) return RemoteStartOutcome.superseded;
    const playable = CastReceiverFormats.defaultMediaReceiver;
    for (final format in formats) {
      if (!playable.contentTypes.containsKey(format)) {
        return _refuse(
          RemoteStartFailureKind.unsupportedFormat,
          shown,
          format: UnsupportedCastFormat('.$format').format,
        );
      }
    }
    if (sources.isNotEmpty && !addresses.onNetwork) {
      return _refuse(RemoteStartFailureKind.notOnNetwork, shown);
    }
    final device = found;
    await _finish(RemoteSessionEndReason.chosen);
    if (stale()) return RemoteStartOutcome.superseded;
    _abandoned = null;
    _lostWhileStarting = false;
    _set(
      RemoteSessionState(phase: RemoteSessionPhase.connecting, device: device),
    );
    final connected = await _connect(id, takeOver: takeOver);
    if (connected != _Connect.ok || stale()) {
      await _disconnect();
      _set(const RemoteSessionState());
      if (stale()) return RemoteStartOutcome.superseded;
      return _refuse(
        connected == _Connect.busy
            ? RemoteStartFailureKind.busy
            : RemoteStartFailureKind.connectionFailed,
        shown,
      );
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
      if (stale()) return RemoteStartOutcome.superseded;
      return _refuse(
        addresses.onNetwork
            ? RemoteStartFailureKind.connectionFailed
            : RemoteStartFailureKind.notOnNetwork,
        shown,
      );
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
        networkLost: backend.networkLost,
      ),
    );
  }

  /// Connects within [CastSessionLimits.connectTimeout]; not ok when it
  /// fails, the receiver is busy or another choice is made.
  Future<_Connect> _connect(String id, {required bool takeOver}) async {
    final done = Completer<_Connect>();
    void finish(_Connect result) {
      if (!done.isCompleted) done.complete(result);
    }

    final cancel = _cancelConnect = Completer<void>();
    unawaited(cancel.future.then((_) => finish(_Connect.failed)));
    final timer = clock.schedule(
      CastSessionLimits.connectTimeout,
      () => finish(_Connect.failed),
    );
    unawaited(
      Future.sync(() => transport.connect(id, takeOver: takeOver)).then(
        (_) {
          if (!done.isCompleted) return finish(_Connect.ok);
          // Too late: nobody waits for this session any more.
          if (_state.phase == RemoteSessionPhase.idle) {
            unawaited(_disconnect());
          }
        },
        onError: (Object error) => finish(
          error is RemoteReceiverBusy ? _Connect.busy : _Connect.failed,
        ),
      ),
    );
    final result = await done.future;
    timer.cancel();
    _cancelConnect = null;
    return result;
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
    await _devices.cancel();
    await _changes.close();
  }
}
