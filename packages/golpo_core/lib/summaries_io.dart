/// The `dart:io` side of the summaries: the client for the user's AI server.
///
/// Kept out of `package:golpo_core/golpo_core.dart` so the pure core does not
/// pull in `dart:io`, and because this client alone may use plain HTTP on the
/// home network: `test/summaries/plain_http_guard_test.dart` lists every file
/// that may import this library.
library;

export 'src/summaries/ai_server_client.dart';
