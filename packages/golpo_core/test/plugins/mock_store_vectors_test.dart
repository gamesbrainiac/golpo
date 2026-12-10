import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

/// Cross-check between the mock store's content protection (task REF-410,
/// `tools/mock-store/test/vectors/golpo-mock-aes.json`, written by
/// `tools/mock-store/test/crypto.test.ts`) and the app's download descriptor
/// contract: the store's key and IV encodings, the per-file IV mode and the
/// ciphertext digests must be exactly what `validateDownloadDescriptor`
/// accepts, so the two sides cannot drift. The app's decryptor
/// (add-search-and-downloads 3.9) should also decrypt each case's
/// `ciphertextHex` to its `plaintextHex` from these vectors.
File _vectorFile() {
  var dir = Directory.current.absolute;
  while (true) {
    final candidate = File(
      '${dir.path}/tools/mock-store/test/vectors/golpo-mock-aes.json',
    );
    if (candidate.existsSync()) return candidate;
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError('golpo-mock-aes.json not found above the test');
    }
    dir = parent;
  }
}

List<int> _hex(String text) => [
  for (var i = 0; i < text.length; i += 2)
    int.parse(text.substring(i, i + 2), radix: 16),
];

void main() {
  final vectors =
      jsonDecode(_vectorFile().readAsStringSync()) as Map<String, Object?>;
  final descriptorJson = vectors['descriptor']! as Map<String, Object?>;
  final cases = (vectors['cases']! as List).cast<Map<String, Object?>>();
  final context = ContractContext(
    allowlist: DomainAllowlist.parse(['mock-store.golpo.test']),
    now: DateTime.utc(2026, 12, 10, 12),
  );

  test('the mock store descriptor is accepted by the app contract', () {
    final result = validateDownloadDescriptor(descriptorJson, context);
    expect(result, isA<ContractAccepted<DownloadDescriptor>>());
    final d = (result as ContractAccepted<DownloadDescriptor>).value;
    final key = d.contentKey!;
    expect(key.scheme, ContentKeyScheme.aes256Ctr);
    expect(key.perFile, isTrue);
    expect(key.key, _hex(vectors['contentKeyHex']! as String));
    expect(d.files, hasLength(cases.length));
    for (var i = 0; i < cases.length; i++) {
      final c = cases[i];
      final ciphertext = _hex(c['ciphertextHex']! as String);
      expect(d.ivForFile(i), _hex(c['ivHex']! as String));
      expect(d.files[i].sizeBytes, ciphertext.length);
      expect(d.files[i].sha256, sha256.convert(ciphertext).toString());
      expect(d.files[i].sha256, c['ciphertextSha256']);
      expect(_hex(c['plaintextHex']! as String), hasLength(ciphertext.length));
    }
  });
}
