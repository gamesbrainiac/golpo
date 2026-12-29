/// Addresses for the files a simulated receiver plays.
library;

import 'dart:async';

import '../audio_backend.dart';
import '../output/cast_media.dart';
import '../output/remote_audio_backend.dart';
import '../output/remote_transport.dart';

/// Gives file `n` at location `/a/b.mp3` the address
/// `http://phone.test/<n>/a/b.mp3`.
final class FakeRemoteMediaAddresses implements RemoteMediaAddresses {
  /// The locations no address can be given for.
  final Set<String> refused = {};

  /// How many sessions were closed.
  int closed = 0;

  final _changes = StreamController<bool>.broadcast(sync: true);
  var _onNetwork = true;

  @override
  bool get onNetwork => _onNetwork;

  @override
  Stream<bool> get networkChanges => _changes.stream;

  /// The phone leaves the network: every address stops working.
  void leaveNetwork() {
    if (!_onNetwork) return;
    _onNetwork = false;
    _changes.add(false);
  }

  /// The phone is back on a network: new addresses work.
  void rejoinNetwork() {
    if (_onNetwork) return;
    _onNetwork = true;
    _changes.add(true);
  }

  /// The address of the file at [index] with [location].
  static Uri uriOf(int index, String location) =>
      Uri.parse('http://phone.test/$index$location');

  @override
  Future<List<String>> formatsOf(List<BackendSource> sources) async => [
    for (final source in sources)
      CastReceiverFormats.extensionOf(source.location).toLowerCase(),
  ];

  @override
  Future<Uri> addressOf(
    RemoteDevice receiver,
    List<BackendSource> sources,
    int index,
  ) async {
    final location = sources[index].location;
    if (refused.contains(location)) throw StateError('no address: $location');
    return uriOf(index, location);
  }

  @override
  Future<void> close() async => closed++;
}
