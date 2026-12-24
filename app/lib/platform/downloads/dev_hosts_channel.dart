/// The development names a native download engine receives over its
/// platform channel (add-reference-plugins design D9 point 2; task 4.19).
/// DEVELOPMENT ONLY.
///
/// In every build without `--dart-define=GOLPO_DEV_HOSTS=true` (every
/// store, release and open release target, and the normal debug build)
/// [devHostStartArgs] returns an empty map at once: the branch behind the
/// constant is dead code, so no name and no address is ever sent. With the
/// define, a `start` map carries:
///
/// - `devHostNames`: the fixed list of development names
///   (`devHostNames` of `golpo_plugin_host`; nothing a plugin, manifest or
///   server sends can add one);
/// - `devHostAddress`: the one loopback or private address configured at
///   build time (`GOLPO_DEV_HOST_ADDRESS`, for example `10.0.2.2` on the
///   emulator, `127.0.0.1` on the iOS simulator).
///
/// The Android engine (`DevHostExemptions.kt`, debug source set only)
/// skips its private-address refusal only for a listed name whose resolved
/// address is exactly that address, and ignores both keys in a build that
/// is not debuggable. The iOS engine (`DevHostExemption.swift`, inside
/// `#if DEBUG`; task 4.20) does the same at pre-resolution and in its
/// per-hop audit of the connection metrics, and has no such code in a
/// release or profile compile. The defines are read only in `golpo_plugin_host`'s
/// `policy.dart`.
library;

import 'package:golpo_plugin_host/golpo_plugin_host.dart';

/// The `start` map key of the listed names.
const devHostNamesKey = 'devHostNames';

/// The `start` map key of the configured address.
const devHostAddressKey = 'devHostAddress';

/// See the library comment. [overrides] replaces the build defines for
/// tests; it changes nothing when [golpoDevHosts] is false.
Map<String, Object?> devHostStartArgs([DevHostOverrides? overrides]) {
  if (!golpoDevHosts) return const {};
  final dev = devHostsForPlatform(overrides);
  if (dev == null) return const {};
  return {devHostNamesKey: dev.names, devHostAddressKey: dev.address};
}
