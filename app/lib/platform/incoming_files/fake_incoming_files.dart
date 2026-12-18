import 'dart:async';

import 'incoming_files.dart';

/// An [IncomingFilesPort] the test drives: [initial] is what the launching
/// intent carried, [deliver] a share into the running app.
final class FakeIncomingFiles implements IncomingFilesPort {
  /// What [takeInitial] answers (once).
  List<IncomingFile> initial = [];

  /// How many times [takeInitial] was called.
  int initialTaken = 0;

  final _arrivals = StreamController<List<IncomingFile>>.broadcast(sync: true);

  @override
  Future<List<IncomingFile>> takeInitial() async {
    initialTaken++;
    final files = initial;
    initial = [];
    return files;
  }

  @override
  Stream<List<IncomingFile>> get arrivals => _arrivals.stream;

  /// Another app shares [files] while the app runs.
  void deliver(List<IncomingFile> files) => _arrivals.add(files);
}
