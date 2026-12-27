/// Loads the shipped first-party public key (PLG-502; design D9) from the
/// app's asset bundle. The plugin host package is pure Dart and cannot read
/// Flutter assets, so the app loads the bytes and the host parses them.
///
/// In a release build, `FirstPartyKeys.ofApp` throws
/// `PlaceholderFirstPartyKeyError` while the asset still holds the TEST ONLY
/// development placeholder. Any other build also trusts that key, for plugins
/// that changed after the owner signed them (docs/first-party-key.md).
library;

import 'package:flutter/services.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

/// The first-party keys from [bundle] (default: the root bundle).
Future<FirstPartyKeys> loadFirstPartyKeys([AssetBundle? bundle]) async {
  final data = await (bundle ?? rootBundle).load(firstPartyKeysAssetKey);
  return FirstPartyKeys.ofApp(
    data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
  );
}
