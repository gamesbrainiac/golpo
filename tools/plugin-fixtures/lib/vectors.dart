/// Writer of the language-neutral vector files (task PLG-120):
/// `manifest.json`, `allowlist.json`, `package.json` and `canonical.json`
/// (REF-108), read by the Dart
/// tests of `golpo_core` and `golpo_plugin_host` and by the plugin SDK.
///
/// The cases are written by hand in `vectors_manifest.dart`,
/// `vectors_allowlist.dart` and `vectors_package.dart`, from the spec; this
/// library only serialises them, deterministically. `package.json` also lists
/// every file of the committed fixture set (`good.json`, `corpus.json`).
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'vectors_allowlist.dart';
import 'vectors_canonical.dart';
import 'vectors_manifest.dart';
import 'vectors_package.dart';

export 'vectors_allowlist.dart' show maxAllowlistPatterns;
export 'vectors_manifest.dart' show hostApiVersion, manifestLimits;
export 'vectors_package.dart' show fixtureBase, packageLimits;

/// The vector files, as relative path to bytes. [fixtureRoot] is the
/// committed fixture set directory.
Map<String, Uint8List> generateVectors(Directory fixtureRoot) {
  Uint8List encode(Object? value) => Uint8List.fromList(
    utf8.encode('${const JsonEncoder.withIndent('  ').convert(value)}\n'),
  );
  return {
    'allowlist.json': encode(allowlistVectors()),
    'canonical.json': encode(canonicalVectors()),
    'manifest.json': encode(manifestVectors()),
    'package.json': encode(packageVectors(fixtureRoot)),
  };
}
