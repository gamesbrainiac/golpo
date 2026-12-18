/// The `dart:io` side of audio output: the local file server for Cast
/// (add-playback task 7.10).
///
/// Kept out of `package:golpo_core/golpo_core.dart` so the pure core does not
/// pull in `dart:io`. The Cast session (task 7.9) starts a
/// [LocalFileServer] session per Cast session and loads its URLs.
library;

export 'playback/output/local_file_server.dart';
