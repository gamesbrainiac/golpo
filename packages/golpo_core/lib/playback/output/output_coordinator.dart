/// The "Play on" model: which outputs the listener can choose, which one is
/// current and which one was last used per kind (add-playback task 7.2).
///
/// Local outputs (speaker, wired, Bluetooth, car) come from a
/// [LocalOutputPort] (task 7.5 observes them, tasks 7.3 and 7.18 switch
/// them); Cast speakers come from an optional [RemoteTransport]. With no
/// transport the coordinator is the Android local-output picker alone.
library;

import 'dart:async';

import 'cast_client.dart';
import 'output_route.dart';
import 'remote_playback_session.dart';
import 'remote_transport.dart';

/// The operating system the picker follows (the platform rules differ).
enum OutputPlatform {
  /// Android: the picker lists every local output.
  android,

  /// iOS and iPadOS: Bluetooth and AirPlay go through the system picker, so
  /// Golpo lists only the current route and "This phone". There is no Cast on
  /// iOS (owner decision of 2026-12-26: AirPlay is enough).
  ios;

  /// Whether Golpo searches for Cast speakers and lists them. This is the one
  /// place that decides it: the coordinator drops any transport it is given
  /// where this is false and the app starts no discovery there.
  bool get offersCast => this == OutputPlatform.android;
}

/// One local output as the platform reports it.
final class LocalOutput {
  /// Creates a local output with a platform-stable [id].
  const LocalOutput({
    required this.id,
    required this.route,
    this.isCurrent = false,
  });

  /// The platform id of the device.
  final String id;

  /// Its kind and name.
  final OutputRoute route;

  /// Whether audio plays on it now.
  final bool isCurrent;

  @override
  bool operator ==(Object other) =>
      other is LocalOutput &&
      other.id == id &&
      other.route == route &&
      other.isCurrent == isCurrent;

  @override
  int get hashCode => Object.hash(id, route, isCurrent);

  @override
  String toString() => 'LocalOutput($id, $route, current: $isCurrent)';
}

/// How a switch to a local output ended.
enum OutputSwitchOutcome {
  /// Audio moved to the chosen output without Golpo pausing.
  moved,

  /// The platform cannot route programmatically: the system output switcher
  /// opened and the listener picks there.
  systemSwitcherOpened,

  /// The switch did not happen (the device vanished, the platform refused).
  failed,
}

/// The platform side of local output selection. Task 7.5 implements the
/// observation, tasks 7.3 and 7.18 the switch (MediaRouter2 or the system
/// output switcher on Android); [FakeLocalOutputPort] in `testing.dart`
/// stands in for tests.
abstract interface class LocalOutputPort {
  /// The outputs connected now, one marked current. Never throws: a platform
  /// failure gives the phone speaker alone.
  Future<List<LocalOutput>> outputs();

  /// The outputs after each change. A broadcast stream.
  Stream<List<LocalOutput>> get changes;

  /// Moves audio to the output [id] and does not pause or seek: the book
  /// keeps its position and play state. Never throws.
  Future<OutputSwitchOutcome> switchTo(String id);
}

/// One row of the "Play on" picker.
final class OutputChoice {
  /// Creates a row.
  const OutputChoice({
    required this.id,
    required this.route,
    this.isCurrent = false,
  });

  /// `local:<platform id>` or `remote:<receiver id>`.
  final String id;

  /// The icon kind and the name the row shows.
  final OutputRoute route;

  /// Whether this is the output audio plays on.
  final bool isCurrent;

  /// The kind of the row.
  OutputKind get kind => route.kind;

  /// Whether the row is a remote receiver.
  bool get isRemote => id.startsWith(OutputCoordinator.remotePrefix);

  @override
  bool operator ==(Object other) =>
      other is OutputChoice &&
      other.id == id &&
      other.route == route &&
      other.isCurrent == isCurrent;

  @override
  int get hashCode => Object.hash(id, route, isCurrent);

  @override
  String toString() => 'OutputChoice($id, $route, current: $isCurrent)';
}

/// Remembers the last output that was current for each kind, so a picker or a
/// reconnect can offer "the Bluetooth device used last" even after it went
/// away.
final class LastOutputMemory {
  final _byKind = <OutputKind, OutputChoice>{};

  /// Records [choice] as the last output of its kind.
  void remember(OutputChoice choice) => _byKind[choice.kind] = choice;

  /// The last output of [kind] that was current, or null.
  OutputChoice? lastOf(OutputKind kind) => _byKind[kind];
}

/// The picker's model.
abstract interface class OutputCoordinator {
  /// The id prefix of local rows.
  static const localPrefix = 'local:';

  /// The id prefix of remote rows.
  static const remotePrefix = 'remote:';

  /// The platform whose rules the rows follow.
  OutputPlatform get platform;

  /// The rows now, in picker order, the current one marked. Empty before
  /// [start].
  List<OutputChoice> get choices;

  /// The rows after each change. A broadcast stream.
  Stream<List<OutputChoice>> get choicesChanges;

  /// The current row, or null when nothing plays anywhere.
  OutputChoice? get current;

  /// The current row each time it goes away without the listener choosing
  /// another output: its device disconnected or its remote session was lost
  /// (task 7.7). The row is as it was while current. A broadcast stream;
  /// `OutputLossController` pauses the book on it.
  Stream<OutputChoice> get lostOutputs;

  /// The last output of [kind] that was current, kept after it went away.
  OutputChoice? lastChoiceOfKind(OutputKind kind);

  /// Reads the outputs and starts following changes.
  Future<void> start();

  /// Moves audio to the row [id]. An id no row has is
  /// [OutputSwitchOutcome.failed].
  Future<OutputSwitchOutcome> select(String id);

  /// Stops following changes and closes [choicesChanges].
  Future<void> dispose();
}

/// The [OutputCoordinator] over a [LocalOutputPort] and an optional
/// [RemoteTransport].
///
/// Kind mapping: a local output keeps the kind the platform gave it, except
/// that AirPlay is dropped on Android (nothing there can offer it) and a
/// remote receiver is always [OutputKind.cast]. On iOS the rows are the
/// current local output and "This phone", never a Cast speaker (see
/// [OutputPlatform.offersCast]); on Android every local output and the Cast
/// speakers.
///
/// Choosing a remote row starts the [RemotePlaybackSession] there (task 7.9);
/// choosing a local row while a receiver plays ends it, which leaves the book
/// paused on the phone. Without a session a remote row is
/// [OutputSwitchOutcome.failed]. With a session the receiver counts as current
/// once the session says so: while it connects the phone still plays, and
/// while it reconnects the receiver stays current.
///
/// **Lost outputs** ([lostOutputs], task 7.7). Nothing is reported while a
/// [select] runs (a deliberate move is not a loss), and the phone itself is
/// never lost.
/// - A remote row is lost when it stops being current: the session ended
///   and the listener did not choose that. Without a session the transport's
///   `connected` tells, announced by a `devicesChanges` event.
/// - A local row is lost, on Android only, when its device leaves the
///   [LocalOutputPort] list: Android lists every connected output, so a
///   device that is still listed but no longer current was moved away from
///   on purpose (the system output switcher, a newly connected headset) and
///   playback goes on. The rule needs only the device id and the phone kind
///   of `outputKindOf`, not the other kinds. On iOS the list is the current
///   route alone, so a device leaving it may just be a system-picker switch;
///   there the platform's becoming-noisy signal (`oldDeviceUnavailable`,
///   handled by `AudioSessionController`) is the only disconnect signal.
final class DefaultOutputCoordinator implements OutputCoordinator {
  /// Creates a coordinator; [remote] and [session] are ignored where the
  /// platform does not offer Cast ([OutputPlatform.offersCast]) and null where
  /// Cast is not built. [remote] is the session's transport when left out.
  DefaultOutputCoordinator({
    required this.platform,
    required this.local,
    RemoteTransport? remote,
    RemotePlaybackSession? session,
    LastOutputMemory? memory,
  }) : remote = platform.offersCast ? remote ?? session?.transport : null,
       session = platform.offersCast ? session : null,
       _memory = memory ?? LastOutputMemory();

  @override
  final OutputPlatform platform;

  /// The platform's local outputs.
  final LocalOutputPort local;

  /// The Cast transport, or null where Cast is not built or not offered.
  final RemoteTransport? remote;

  /// The Cast session, which outlives this object (the picker), or null.
  final RemotePlaybackSession? session;

  final LastOutputMemory _memory;
  final _changes = StreamController<List<OutputChoice>>.broadcast();
  final _lost = StreamController<OutputChoice>.broadcast();
  var _selecting = 0;
  final _subscriptions = <StreamSubscription<Object?>>[];
  List<LocalOutput> _localOutputs = const [];
  List<OutputChoice> _choices = const [];

  @override
  List<OutputChoice> get choices => _choices;

  @override
  Stream<List<OutputChoice>> get choicesChanges => _changes.stream;

  @override
  OutputChoice? get current {
    for (final choice in _choices) {
      if (choice.isCurrent) return choice;
    }
    return null;
  }

  @override
  Stream<OutputChoice> get lostOutputs => _lost.stream;

  @override
  OutputChoice? lastChoiceOfKind(OutputKind kind) => _memory.lastOf(kind);

  @override
  Future<void> start() async {
    _localOutputs = await local.outputs();
    _rebuild(publish: false);
    _subscriptions.add(
      local.changes.listen((outputs) {
        final before = current;
        final gone = _localDeviceGone(outputs);
        _localOutputs = outputs;
        _rebuild();
        if (gone && before != null) _reportLost(before);
      }),
    );
    final remote = this.remote;
    if (remote != null) {
      _subscriptions.add(
        remote.devicesChanges.listen((_) => _onRemoteChange()),
      );
    }
    final session = this.session;
    if (session != null) {
      _subscriptions.add(session.changes.listen((_) => _onRemoteChange()));
    }
  }

  void _onRemoteChange() {
    final before = current;
    _rebuild();
    if (before == null || !before.isRemote || current?.id == before.id) return;
    // The session's news may arrive after the select that ended it returned.
    final end = session?.state.lastEnd;
    if (end?.reason == RemoteSessionEndReason.chosen) return;
    _reportLost(before);
  }

  /// The receiver that is the output now, or null while the phone is.
  RemoteDevice? get _remoteCurrent {
    final session = this.session;
    if (session == null) return remote?.connected;
    return session.state.isRemote ? session.state.device : null;
  }

  @override
  Future<OutputSwitchOutcome> select(String id) async {
    final choice = _choices.where((c) => c.id == id).firstOrNull;
    if (choice == null) return OutputSwitchOutcome.failed;
    final session = this.session;
    _selecting++;
    try {
      if (id.startsWith(OutputCoordinator.remotePrefix)) {
        if (session == null) return OutputSwitchOutcome.failed;
        final outcome = await session.start(
          id.substring(OutputCoordinator.remotePrefix.length),
          name: choice.route.name,
        );
        _rebuild();
        return outcome == RemoteStartOutcome.started
            ? OutputSwitchOutcome.moved
            : OutputSwitchOutcome.failed;
      }
      final localId = id.substring(OutputCoordinator.localPrefix.length);
      // Choosing a local output also dismisses the error of an earlier try.
      session?.dismissFailure();
      if (session != null && session.state.phase != RemoteSessionPhase.idle) {
        await session.end();
        _rebuild();
        // The phone's own output may be the chosen one already; asking the
        // platform for it again could open the system switcher.
        if (_localOutputs.any((o) => o.id == localId && o.isCurrent)) {
          return OutputSwitchOutcome.moved;
        }
      }
      return await local.switchTo(localId);
    } finally {
      _selecting--;
    }
  }

  @override
  Future<void> dispose() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    await _changes.close();
    await _lost.close();
  }

  /// Whether the local output that was current (and not the phone, and not
  /// hidden behind a remote session) has left the device list: Android only,
  /// see the class documentation.
  bool _localDeviceGone(List<LocalOutput> next) {
    if (platform != OutputPlatform.android) return false;
    if (_remoteCurrent != null) return false;
    final was = _localOutputs.where((o) => o.isCurrent).firstOrNull;
    if (was == null || was.route.kind == OutputKind.phoneSpeaker) return false;
    return !next.any((o) => o.id == was.id);
  }

  void _reportLost(OutputChoice row) {
    if (_selecting > 0 || row.kind == OutputKind.phoneSpeaker) return;
    if (!_lost.isClosed) _lost.add(row);
  }

  void _rebuild({bool publish = true}) {
    final remote = this.remote;
    final connected = _remoteCurrent;
    final remoteCurrent = connected?.id;
    final found = remote?.devices ?? const <RemoteDevice>[];
    final rows = <OutputChoice>[
      ..._localRows(remoteActive: remoteCurrent != null),
      if (remote != null)
        for (final device in _castOrder(
          labelCastDevices([
            ...found,
            // A receiver that plays keeps its row when discovery stops.
            if (connected != null && !found.any((d) => d.id == remoteCurrent))
              connected,
          ]),
        ))
          OutputChoice(
            id: '${OutputCoordinator.remotePrefix}${device.id}',
            route: OutputRoute(kind: OutputKind.cast, name: device.name),
            isCurrent: device.id == remoteCurrent,
          ),
    ];
    for (final row in rows) {
      if (row.isCurrent) _memory.remember(row);
    }
    if (_sameRows(rows, _choices)) return;
    _choices = List.unmodifiable(rows);
    if (publish && !_changes.isClosed) _changes.add(_choices);
  }

  /// The receivers with the last one used first (spec "Remember the last
  /// output"), the others in the order found.
  List<RemoteDevice> _castOrder(List<RemoteDevice> devices) {
    final lastId = _memory
        .lastOf(OutputKind.cast)
        ?.id
        .substring(OutputCoordinator.remotePrefix.length);
    if (lastId == null) return devices;
    return [
      ...devices.where((d) => d.id == lastId),
      ...devices.where((d) => d.id != lastId),
    ];
  }

  Iterable<OutputChoice> _localRows({required bool remoteActive}) sync* {
    final usable = _localOutputs.where(
      (o) => o.route.available && o.route.kind != _hiddenLocalKind,
    );
    switch (platform) {
      case OutputPlatform.android:
        for (final output in usable) {
          yield _row(output, remoteActive);
        }
      case OutputPlatform.ios:
        // The current local route (when it is not the phone itself), then
        // "This phone"; other Bluetooth and AirPlay devices belong to the
        // system picker.
        final phone = usable
            .where((o) => o.route.kind == OutputKind.phoneSpeaker)
            .firstOrNull;
        final current = usable.where((o) => o.isCurrent).firstOrNull;
        if (current != null && current.route.kind != OutputKind.phoneSpeaker) {
          yield _row(current, remoteActive);
        }
        if (phone != null) yield _row(phone, remoteActive);
    }
  }

  OutputKind? get _hiddenLocalKind =>
      platform == OutputPlatform.android ? OutputKind.airPlay : null;

  OutputChoice _row(LocalOutput output, bool remoteActive) => OutputChoice(
    id: '${OutputCoordinator.localPrefix}${output.id}',
    route: output.route,
    isCurrent: output.isCurrent && !remoteActive,
  );

  static bool _sameRows(List<OutputChoice> a, List<OutputChoice> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
