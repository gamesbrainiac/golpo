import 'dart:async';

import 'package:golpo/platform/audio/system_volume_port.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';

/// A [RemoteTransport] over the scripted [FakeCastClient]: the picker's Cast
/// rows follow the client's devices.
final class FakeRemoteTransport implements RemoteTransport {
  /// Creates a transport over [client].
  FakeRemoteTransport(this.client);

  /// The scripted Cast client behind it.
  final FakeCastClient client;

  RemoteDevice _device(FakeCastDevice d) =>
      RemoteDevice(id: d.id, name: d.name);

  @override
  List<RemoteDevice> get devices => client.devices.map(_device).toList();

  @override
  Stream<List<RemoteDevice>> get devicesChanges =>
      client.devicesChanges.map((list) => list.map(_device).toList());

  @override
  RemoteDevice? get connected {
    final device = client.connected;
    return device == null ? null : _device(device);
  }

  @override
  RemoteConnection get connection => connected == null
      ? RemoteConnection.disconnected
      : RemoteConnection.connected;
  @override
  Stream<RemoteConnection> get connectionChanges => const Stream.empty();
  @override
  Future<RemoteStatus?> requestStatus() async => null;
  @override
  Stream<RemoteStatus> get status => client.status.map(
    (s) => RemoteStatus(
      position: s.position,
      playing: s.playing,
      rate: s.rate,
      volume: s.volume,
    ),
  );

  @override
  Future<void> connect(String id, {bool takeOver = false}) =>
      client.connect(id, takeOver: takeOver);

  @override
  Future<void> load(Uri url, Duration position, {String? contentType}) =>
      client.load(url, position, contentType: contentType);

  @override
  Future<void> play() => client.play();

  @override
  Future<void> pause() => client.pause();

  @override
  Future<void> seek(Duration position) => client.seek(position);

  @override
  Future<void> setRate(double rate) => client.setRate(rate);

  @override
  Future<void> setVolume(double volume) => client.setVolume(volume);

  @override
  Future<void> disconnect({bool stopReceiver = true}) =>
      client.disconnect(stopReceiver: stopReceiver);
}

/// A [SystemVolumePort] holding a number.
final class FakeSystemVolumePort implements SystemVolumePort {
  /// The volume now; null makes the port unavailable.
  double? volume = 0.4;

  /// The values passed to [setVolume], in order.
  final List<double> sets = [];

  @override
  Future<double?> current() async => volume;

  @override
  Future<void> setVolume(double value) async {
    sets.add(value);
    volume = value;
  }
}
