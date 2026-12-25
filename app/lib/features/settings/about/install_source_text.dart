// The words of the open edition's install source and update path in About
// (add-open-distribution task 1.8). Open edition only.
//
// Store binaries: every function here answers null or a text only when
// [installSourceCompiledIn] is true, a compile-time constant that is false in
// every store build. The strings are then dead code (they are only returned
// behind that constant) and the tree shaker drops them. Nothing here is
// reachable from a store build, and the store About widget never calls it.

import 'package:golpo/features/settings/about/install_source.dart';
import 'package:golpo/flavour/flavour.dart' show golpoFlavourDefine;
import 'package:golpo_plugin_host/golpo_plugin_host.dart' show golpoStoreSafe;

/// Whether this build contains the install source and update path text: only
/// an open build does. False in every store build.
const bool installSourceCompiledIn =
    !golpoStoreSafe && golpoFlavourDefine != 'store';

/// The installer line for [source], or null (the line is omitted).
String? installerLine(InstallSource source) {
  if (!installSourceCompiledIn) return null;
  return switch (source.kind) {
    InstallSourceKind.unknown => null,
    InstallSourceKind.direct => 'Installed directly from a downloaded file.',
    InstallSourceKind.named => 'Installed from ${source.name}.',
  };
}

/// The update path on Android: the in-app check and the releases page.
String androidUpdatePathLine() => !installSourceCompiledIn
    ? ''
    : 'Updates are announced in the app and published on the releases page.';

/// The update path on iOS.
String iosUpdatePathLine() => !installSourceCompiledIn
    ? ''
    : 'Updates arrive through the AltStore source.';

/// The refresh note on iOS: a sideloaded app signed with a personal Apple ID
/// needs a refresh about every 7 days (open-distribution-ios, "Refresh
/// constraint is stated and supported"). Empty in a store build.
String iosRefreshNoteLine() => !installSourceCompiledIn
    ? ''
    : 'AltStore must refresh this app about every 7 days. '
          'It works normally until the signature expires.';

/// The AltStore source address of the releases repository [repo]
/// (`owner/name`): `altstore/source.json` on its default branch, at the raw
/// address (design D4). Null when there is no repository.
String? altStoreSourceAddress(String? repo) {
  if (!installSourceCompiledIn || repo == null) return null;
  return 'https://raw.githubusercontent.com/$repo/main/altstore/source.json';
}

/// The line showing the source address [address].
String altStoreSourceAddressLine(String address) =>
    'AltStore source address: $address';
