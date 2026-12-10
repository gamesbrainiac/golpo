/// Loads the shipped revocation list (PLG-503; design D9, D18) from the
/// app's asset bundle. The plugin host package is pure Dart and cannot read
/// Flutter assets, so the app loads the bytes and hands them to
/// `RevocationService.load`, which verifies them against the first-party
/// keys and falls back to the last verified list on any failure.
library;

import 'package:flutter/foundation.dart' show FlutterError;
import 'package:flutter/services.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

/// The bytes of the shipped revocation list from [bundle] (default: the
/// root bundle), or null when the asset is missing (the loader then reports
/// `RevocationListFailure.missing` and keeps the last verified list).
Future<Uint8List?> loadShippedRevocationList([AssetBundle? bundle]) async {
  final ByteData data;
  try {
    data = await (bundle ?? rootBundle).load(revocationListAssetKey);
  } on FlutterError {
    return null;
  }
  return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
}
