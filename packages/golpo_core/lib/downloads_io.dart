/// The `dart:io` side of downloads: the Dart range transfer engine.
///
/// Kept out of `package:golpo_core/golpo_core.dart` so the pure core does not
/// pull in `dart:io`. It needs a `TransferConnectionPolicy`; the production
/// one (HTTPS only, allowlist, private-address refusal) is task 3.7.
library;

export 'net_io.dart';
export 'src/downloads/io/http_range_engine.dart';
