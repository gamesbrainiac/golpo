/// Signs a revocation list (task PLG-503; design D9) and writes the file the
/// app ships as `packages/golpo_plugin_host/assets/trust/revoked.json`.
///
/// ```
/// fvm dart run tools/plugin-fixtures/bin/sign_revocation_list.dart \
///   --list <list.json> (--test-first-party-key | --seed-file <file>) \
///   --out <revoked.json>
/// ```
///
/// `--list` is a JSON file holding the `list` object (`type`, `version`,
/// `sequence`, `packages`, `keys`, `plugins`), or a signed list file whose
/// `list` member is re-signed. `--test-first-party-key` signs with the TEST
/// ONLY first-party key (the development placeholder the app ships today);
/// `--seed-file` reads a 32-byte Ed25519 seed as 64 hex digits, for a throwaway
/// key. The file is not encrypted, so it is never the owner's key: the owner signs
/// with `tools/release/sign-first-party.sh revocations` (`docs/first-party-key.md`).
/// Signing is deterministic, so the same list and key give the same bytes.
/// The tool parses and verifies what it wrote before saving it.
library;

import 'dart:convert';
import 'dart:io';

import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:plugin_fixtures/generator.dart' show firstPartyLabel;
import 'package:plugin_fixtures/package_signer.dart';

const _usage =
    'usage: sign_revocation_list.dart --list <list.json> '
    '(--test-first-party-key | --seed-file <file>) --out <revoked.json>';

Future<void> main(List<String> args) async {
  String? listPath;
  String? seedPath;
  String? out;
  var testKey = false;
  for (var i = 0; i < args.length; i++) {
    final a = args[i];
    if (a == '--test-first-party-key') {
      testKey = true;
    } else if (i + 1 < args.length && a == '--list') {
      listPath = args[++i];
    } else if (i + 1 < args.length && a == '--seed-file') {
      seedPath = args[++i];
    } else if (i + 1 < args.length && a == '--out') {
      out = args[++i];
    } else {
      _fail(_usage);
    }
  }
  if (listPath == null || out == null || testKey == (seedPath != null)) {
    _fail(_usage);
  }

  final Object? input = jsonDecode(File(listPath).readAsStringSync());
  if (input is! Map<String, Object?>) _fail('--list is not a JSON object');
  final body = switch (input['list']) {
    final Map<String, Object?> inner => inner,
    _ => input,
  };

  final TestSigningKey key;
  if (testKey) {
    key = await TestSigningKey.fromLabel(firstPartyLabel);
  } else {
    final hex = File(seedPath!).readAsStringSync().trim();
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(hex)) {
      _fail('--seed-file must hold 64 lowercase hex digits');
    }
    key = await TestSigningKey.fromSeed([
      for (var i = 0; i < 64; i += 2)
        int.parse(hex.substring(i, i + 2), radix: 16),
    ]);
  }

  final bytes = await signRevocationList(body, key);
  final list = RevocationList.parse(bytes);
  final check = await list.verify(FirstPartyKeys.of([key.key]));
  if (check != null) _fail('the signed list does not verify: ${check.name}');
  File(out).writeAsBytesSync(bytes);
  stdout.writeln('wrote $list to $out');
}

Never _fail(String message) {
  stderr.writeln(message);
  exit(64);
}
