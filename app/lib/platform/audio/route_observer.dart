import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:golpo_core/golpo_core.dart';

/// One audio device as reported by the platform: [id] its platform id, [type] is the name of
/// audio_session's `AudioDeviceType` (see [outputKindOf]), [name] the product
/// name. Plain strings, because `AudioDeviceType` is marked experimental and
/// analysis forbids naming it in this app.
typedef PlatformOutput = ({String id, String type, String name, bool isOutput});

/// golpo_core's [OutputRouteSource] over audio_session's device lists.
///
/// **Laziness.** Nothing touches the platform until [current] is called or
/// [changes] gets its first listener.
///
/// **Sources.** On Android the list is every connected output
/// (`AudioManager.getDevices`), and [chooseOutputRoute] picks the one audio
/// plays on. On iOS it is the outputs of the current route
/// (`AVAudioSession.currentRoute`), so it already is the one in use.
///
/// **Names.** The device name is the platform's product name: it is
/// dropped for the phone's own speaker (it would be the phone model). On
/// Android 12 and later a Bluetooth device's name needs the `BLUETOOTH_CONNECT`
/// permission, which is not requested here (permissions come with the output
/// picker, group 7); without it the platform gives a generic or empty name,
/// and the player shows the kind ("Bluetooth") when the name is empty. A
/// generic name the platform makes up cannot be told from a real one.
///
/// **Failure.** A platform error never reaches callers: [current] answers the
/// phone speaker and [changes] keeps the last route.
final class AudioSessionRouteSource implements OutputRouteSource {
  /// Creates the source. [devices] and [deviceChanges] are the seam for
  /// tests; by default they use `AudioSession.instance`.
  AudioSessionRouteSource({
    Future<Iterable<PlatformOutput>> Function()? devices,
    Stream<Iterable<PlatformOutput>> Function()? deviceChanges,
  }) : _devices = devices ?? _sessionDevices,
       _deviceChanges = deviceChanges ?? _sessionDeviceChanges {
    _changes = StreamController<OutputRoute>.broadcast(
      onListen: _listen,
      onCancel: _stopListening,
    );
  }

  final Future<Iterable<PlatformOutput>> Function() _devices;
  final Stream<Iterable<PlatformOutput>> Function() _deviceChanges;
  late final StreamController<OutputRoute> _changes;
  StreamSubscription<Iterable<PlatformOutput>>? _subscription;
  OutputRoute? _last;

  @override
  Stream<OutputRoute> get changes => _changes.stream;

  @override
  Future<OutputRoute> current() async {
    try {
      return _last = outputRouteOf(await _devices());
    } on Object catch (error) {
      debugPrint('Output route not read: $error');
      return OutputRoute.phoneSpeaker;
    }
  }

  void _listen() {
    unawaited(_subscription?.cancel());
    try {
      _subscription = _deviceChanges().listen(
        (devices) {
          final route = outputRouteOf(devices);
          if (route == _last) return;
          _last = route;
          _changes.add(route);
        },
        onError: (Object error) =>
            debugPrint('Output route stream failed: $error'),
      );
    } on Object catch (error) {
      debugPrint('Output routes not observed: $error');
    }
  }

  void _stopListening() {
    final subscription = _subscription;
    _subscription = null;
    if (subscription != null) unawaited(subscription.cancel());
  }

  /// Stops listening and closes [changes].
  Future<void> dispose() async {
    _stopListening();
    await _changes.close();
  }
}

PlatformOutput _platformOutput(AudioDevice device) => (
  id: device.id,
  type: device.type.name,
  name: device.name,
  isOutput: device.isOutput,
);

Future<Iterable<PlatformOutput>> _sessionDevices() async {
  final session = await AudioSession.instance;
  final devices = await session.getDevices(includeInputs: false);
  return devices.map(_platformOutput);
}

Stream<Iterable<PlatformOutput>> _sessionDeviceChanges() async* {
  final session = await AudioSession.instance;
  yield* session.devicesStream.map(
    (devices) => devices.map(_platformOutput).toList(),
  );
}

/// golpo_core's [LocalOutputPort] over the same device lists as
/// [AudioSessionRouteSource] (task 7.5): the observing half. It reads the
/// platform only on the first [outputs] call or the first [changes] listener.
///
/// **Rows.** One row per connected output device, the phone's earpiece and
/// speaker folded into a single "phone" row, the row [chooseOutputRoute]
/// picks marked current. On iOS the list is the current route, so it is one
/// row. A Bluetooth name the platform withholds (Android 12 and later without
/// `BLUETOOTH_CONNECT`, which the picker asks for first, task 7.21) leaves the row without
/// a name, and the player shows the kind alone ("Bluetooth").
///
/// **Switching (the seam for task 7.18).** [switchTo] delegates to the
/// injected `switcher`; without one it answers
/// [OutputSwitchOutcome.failed]. Task 7.18 supplies the Android system output
/// switcher as that `switcher`.
final class AudioSessionLocalOutputPort implements LocalOutputPort {
  /// Creates the port; [devices] and [deviceChanges] are the test seam,
  /// [switcher] the seam of task 7.18.
  AudioSessionLocalOutputPort({
    Future<Iterable<PlatformOutput>> Function()? devices,
    Stream<Iterable<PlatformOutput>> Function()? deviceChanges,
    this._switcher,
  }) : _devices = devices ?? _sessionDevices,
       _deviceChanges = deviceChanges ?? _sessionDeviceChanges {
    _changes = StreamController<List<LocalOutput>>.broadcast(
      onListen: _listen,
      onCancel: _stopListening,
    );
  }

  final Future<Iterable<PlatformOutput>> Function() _devices;
  final Stream<Iterable<PlatformOutput>> Function() _deviceChanges;
  final Future<OutputSwitchOutcome> Function(String id)? _switcher;
  late final StreamController<List<LocalOutput>> _changes;
  StreamSubscription<Iterable<PlatformOutput>>? _subscription;
  List<LocalOutput>? _last;

  @override
  Stream<List<LocalOutput>> get changes => _changes.stream;

  @override
  Future<List<LocalOutput>> outputs() async {
    try {
      return _last = localOutputsOf(await _devices());
    } on Object catch (error) {
      debugPrint('Local outputs not read: $error');
      return _phoneOnly;
    }
  }

  @override
  Future<OutputSwitchOutcome> switchTo(String id) async {
    final switcher = _switcher;
    if (switcher == null) return OutputSwitchOutcome.failed;
    try {
      return await switcher(id);
    } on Object catch (error) {
      debugPrint('Output switch failed: $error');
      return OutputSwitchOutcome.failed;
    }
  }

  void _listen() {
    unawaited(_subscription?.cancel());
    try {
      _subscription = _deviceChanges().listen(
        (devices) {
          final outputs = localOutputsOf(devices);
          if (listEquals(outputs, _last)) return;
          _last = outputs;
          _changes.add(outputs);
        },
        onError: (Object error) =>
            debugPrint('Local outputs stream failed: $error'),
      );
    } on Object catch (error) {
      debugPrint('Local outputs not observed: $error');
    }
  }

  void _stopListening() {
    final subscription = _subscription;
    _subscription = null;
    if (subscription != null) unawaited(subscription.cancel());
  }

  /// Stops listening and closes [changes].
  Future<void> dispose() async {
    _stopListening();
    await _changes.close();
  }
}

const _phoneOnly = [
  LocalOutput(id: 'phone', route: OutputRoute.phoneSpeaker, isCurrent: true),
];

/// The local outputs among [devices] (inputs are ignored): the phone's own
/// outputs are one row, and the row of [outputRouteOf] is current. No output
/// device gives an empty list.
List<LocalOutput> localOutputsOf(Iterable<PlatformOutput> devices) {
  final rows = <LocalOutput>[];
  final routes = <OutputRoute>[];
  var phoneSeen = false;
  for (final device in devices) {
    if (!device.isOutput) continue;
    final route = _routeOf(device);
    if (route.kind == OutputKind.phoneSpeaker) {
      if (phoneSeen) continue;
      phoneSeen = true;
    }
    rows.add(LocalOutput(id: device.id, route: route));
    routes.add(route);
  }
  final chosen = chooseOutputRoute(routes);
  final currentIndex = chosen.available ? routes.indexOf(chosen) : -1;
  return List.unmodifiable([
    for (var i = 0; i < rows.length; i++)
      LocalOutput(
        id: rows[i].id,
        route: rows[i].route,
        isCurrent: i == currentIndex,
      ),
  ]);
}

/// The route audio plays on among [devices] (inputs are ignored). No output
/// device gives [OutputRoute.none].
OutputRoute outputRouteOf(Iterable<PlatformOutput> devices) =>
    chooseOutputRoute([
      for (final device in devices)
        if (device.isOutput) _routeOf(device),
    ]);

OutputRoute _routeOf(PlatformOutput device) {
  final kind = outputKindOf(device.type);
  final name = device.name.trim();
  return OutputRoute(
    kind: kind,
    name: name.isEmpty || kind == OutputKind.phoneSpeaker ? null : name,
  );
}

/// The output kind of an `AudioDeviceType` by its [type] name. Total: a type
/// with no kind of its own (HDMI, docks, microphones, virtual devices) and a
/// name this app has never heard of (a newer audio_session) are
/// [OutputKind.unknown]; it never throws.
OutputKind outputKindOf(String type) => switch (type) {
  'builtInEarpiece' ||
  'builtInSpeaker' ||
  'builtInSpeakerSafe' => OutputKind.phoneSpeaker,
  'wiredHeadset' ||
  'wiredHeadphones' ||
  'headsetMic' ||
  'lineAnalog' ||
  'lineDigital' ||
  'auxLine' ||
  'usbAudio' => OutputKind.wiredHeadphones,
  'bluetoothSco' ||
  'bluetoothA2dp' ||
  'bluetoothLe' ||
  'hearingAid' => OutputKind.bluetooth,
  'carAudio' => OutputKind.car,
  'airPlay' => OutputKind.airPlay,
  _ => OutputKind.unknown,
};
