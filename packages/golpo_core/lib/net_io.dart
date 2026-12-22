/// The `dart:io` network safety pieces shared by the plugin host's secure
/// HTTP client and the download engine: address classification, name
/// resolution and pinned connects.
///
/// Kept out of `package:golpo_core/golpo_core.dart` so the pure core does not
/// pull in `dart:io`.
library;

export 'src/net/address_policy.dart';
export 'src/net/pinned_connect.dart';
export 'src/net/pinned_tls_socket.dart';
