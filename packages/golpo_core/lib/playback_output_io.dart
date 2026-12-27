/// The `dart:io` side of audio output: the local file server for Cast
/// (add-playback task 7.10).
///
/// Kept out of `package:golpo_core/golpo_core.dart` so the pure core does not
/// pull in `dart:io`. `ServedMediaAddresses` (task 7.11) gives the Cast
/// session the URLs of the one file it plays.
library;

export 'playback/output/local_file_server.dart';
export 'playback/output/served_media_addresses.dart';
