/// Finds secrets in bytes in the forms a path could write them: as they are,
/// percent-encoded, in base64 and base64url (the three alignments a value
/// inside longer text can have) and in hex.
///
/// The host package has the same scan for the plugin-side proofs
/// (`SecretScan` in `golpo_plugin_host`'s test support); `golpo_core` cannot
/// import it, so this small copy serves the backup proof.
library;

import 'dart:convert';
import 'dart:io';

import 'backup_test_support.dart';

/// The forms of [secret] by name.
Map<String, String> secretForms(String secret) {
  final bytes = utf8.encode(secret);
  final hex = [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')]
      .join();
  final out = <String, String>{
    'raw': secret,
    'percent': Uri.encodeComponent(secret),
    'form': Uri.encodeQueryComponent(secret),
    'hex': hex,
    'HEX': hex.toUpperCase(),
  };
  for (var k = 0; k < 3; k++) {
    final padded = [...List.filled(k, 0x41), ...bytes];
    final start = (k * 8 + 5) ~/ 6;
    final end = (padded.length * 8) ~/ 6;
    out['base64+$k'] = base64.encode(padded).substring(start, end);
    out['base64url+$k'] = base64Url.encode(padded).substring(start, end);
  }
  return out;
}

/// Names (`secret/form`) of the forms of any of [secrets] found in [bytes].
List<String> findSecrets(List<int> bytes, Iterable<String> secrets) {
  final text = latin1.decode(bytes);
  return [
    for (final s in secrets)
      for (final f in secretForms(s).entries)
        if (f.value.length >= 6 &&
            text.contains(latin1.decode(utf8.encode(f.value))))
          '$s/${f.key}',
  ];
}

/// `path: form` for every file under [dir] that holds a secret, and
/// `path!entry: form` for every entry inside a zip file that does.
Future<List<String>> findSecretsInFiles(
  Directory dir,
  Iterable<String> secrets,
) async {
  final hits = <String>[];
  await for (final f in dir.list(recursive: true, followLinks: false)) {
    if (f is! File) continue;
    final bytes = await f.readAsBytes();
    final rel = f.path.substring(dir.path.length);
    for (final h in findSecrets(bytes, secrets)) {
      hits.add('$rel: $h');
    }
    if (bytes.length > 4 && bytes[0] == 0x50 && bytes[1] == 0x4b) {
      for (final e in readZip(bytes).values) {
        for (final h in findSecrets(e.bytes, secrets)) {
          hits.add('$rel!${e.name}: $h');
        }
      }
    }
  }
  return hits;
}
