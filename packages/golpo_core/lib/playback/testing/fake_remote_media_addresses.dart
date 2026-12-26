/// Addresses for the files a simulated receiver plays.
library;

import '../audio_backend.dart';
import '../output/remote_audio_backend.dart';
import '../output/remote_transport.dart';

/// Gives file `n` at location `/a/b.mp3` the address
/// `http://phone.test/<n>/a/b.mp3`.
final class FakeRemoteMediaAddresses implements RemoteMediaAddresses {
  /// The locations no address can be given for.
  final Set<String> refused = {};

  /// How many sessions were closed.
  int closed = 0;

  /// The address of the file at [index] with [location].
  static Uri uriOf(int index, String location) =>
      Uri.parse('http://phone.test/$index$location');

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
