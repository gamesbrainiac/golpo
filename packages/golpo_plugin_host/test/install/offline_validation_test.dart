/// A package file signed by a key generated at test time validates through
/// the full pipeline (archive reader, then verifier with an injected keyring)
/// with network access impossible: any HttpClient creation fails the test.
library;

import 'dart:io';

import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/package_signer.dart';
import '../support/zip_builder.dart';

final class _NoNetwork extends HttpOverrides {
  int attempts = 0;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    attempts++;
    throw StateError('network is not available');
  }
}

void main() {
  test('a file signed by an on-device key validates offline', () async {
    final signer = await TestSigningKey.generate();
    final scratch = Directory.systemTemp.createTempSync('golpo_offline_');
    addTearDown(() => scratch.deleteSync(recursive: true));
    final file = File('${scratch.path}/plugin.golpo')
      ..writeAsBytesSync(buildZip(await signedPackageEntries(signer)));
    final staging = Directory('${scratch.path}/staging')..createSync();
    final overrides = _NoNetwork();

    final verified = await HttpOverrides.runWithHttpOverrides(() async {
      final staged = await ArchiveReader(stagingBase: staging).readFile(file);
      return PackageVerifier(
        keyring: InMemoryKeyring([
          KeyringEntry(signer.key, TrustLevel.unverified),
        ]),
      ).verify(staged);
    }, overrides);

    expect(overrides.attempts, 0);
    final trust = verified.trust;
    expect(trust, isA<PublisherSigned>());
    expect((trust as PublisherSigned).knownKey, isTrue);
    expect(trust.publisherKey, signer.key);
  });
}
