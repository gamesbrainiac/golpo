/// Writer of the language-neutral vector files (task PLG-120):
/// `manifest.json`, `allowlist.json` and `package.json`, plus
/// `fetch-safety.json` (task PLG-313), `canonical.json` (task REF-108) and
/// `sandbox-results.json` (task REF-111) and `host-services.json` (task
/// REF-113),
/// read by the Dart tests of `golpo_core` and `golpo_plugin_host` and by the
/// plugin SDK.
///
/// The cases are written by hand in `vectors_manifest.dart`,
/// `vectors_allowlist.dart`, `vectors_package.dart` and
/// `vectors_fetch_safety.dart`, from the spec; this
/// library only serialises them, deterministically. `package.json` also lists
/// every file of the committed fixture set (`good.json`, `corpus.json`).
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'vectors_allowlist.dart';
import 'vectors_canonical.dart';
import 'vectors_contracts.dart';
import 'vectors_fetch_safety.dart';
import 'vectors_host_services.dart';
import 'vectors_manifest.dart';
import 'vectors_package.dart';
import 'vectors_sandbox.dart';

export 'vectors_allowlist.dart' show maxAllowlistPatterns;
export 'vectors_contracts.dart' show contractLimits;
export 'vectors_fetch_safety.dart' show fetchSafetyLimits;
export 'vectors_host_services.dart' show hostServicesLimits;
export 'vectors_manifest.dart' show hostApiVersion, manifestLimits;
export 'vectors_package.dart' show fixtureBase, packageLimits;
export 'vectors_sandbox.dart'
    show sandboxForbiddenGlobals, sandboxGlobals, sandboxValueLimits;

/// The vector files, as relative path to bytes. [fixtureRoot] is the
/// committed fixture set directory.
Map<String, Uint8List> generateVectors(Directory fixtureRoot) {
  Uint8List encode(Object? value) => Uint8List.fromList(
    utf8.encode('${const JsonEncoder.withIndent('  ').convert(value)}\n'),
  );
  return {
    'allowlist.json': encode(allowlistVectors()),
    'canonical.json': encode(canonicalVectors()),
    'contracts.json': _asciiJson(contractVectors()),
    'fetch-safety.json': _asciiOnly(encode(fetchSafetyVectors())),
    'host-services.json': _asciiJson(hostServicesVectors()),
    'manifest.json': encode(manifestVectors()),
    'package.json': encode(packageVectors(fixtureRoot)),
    'sandbox-results.json': encode(sandboxResultVectors()),
  };
}

/// [json] with every character outside printable ASCII written as a
/// `\uXXXX` escape (UTF-16 code units), so DEL, U+2028 and look-alike
/// letters are visible in the file and survive any tool. Only string
/// contents can hold such characters, so the escapes keep the same value.
Uint8List _asciiOnly(Uint8List json) {
  final out = StringBuffer();
  for (final unit in utf8.decode(json).codeUnits) {
    if (unit == 0x0A || (unit >= 0x20 && unit <= 0x7E)) {
      out.writeCharCode(unit);
    } else {
      out.write('\\u${unit.toRadixString(16).padLeft(4, '0')}');
    }
  }
  return Uint8List.fromList(ascii.encode(out.toString()));
}

/// [value] as indented JSON with every UTF-16 code unit outside printable
/// ASCII written as a `\uXXXX` escape. Unlike [_asciiOnly] it escapes before
/// encoding to bytes, so lone surrogates (which UTF-8 cannot carry) survive
/// as escapes that every JSON reader turns back into the same code unit.
Uint8List _asciiJson(Object? value) {
  final text = '${const JsonEncoder.withIndent('  ').convert(value)}\n';
  final out = StringBuffer();
  for (final unit in text.codeUnits) {
    if (unit == 0x0A || (unit >= 0x20 && unit <= 0x7E)) {
      out.writeCharCode(unit);
    } else {
      out.write('\\u${unit.toRadixString(16).padLeft(4, '0')}');
    }
  }
  return Uint8List.fromList(ascii.encode(out.toString()));
}
