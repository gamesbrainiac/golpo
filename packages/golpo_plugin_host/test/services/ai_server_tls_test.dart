/// The client for the user's AI server over real TLS (add-book-summaries D2),
/// here because this package has the test certificates. The rest of its tests
/// are in `golpo_core`'s `test/summaries/`.
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/summaries_io.dart';
import 'package:test/test.dart';

import '../support/https_harness.dart';
import '../support/test_certificates.dart';

void main() {
  setUpAll(() {
    // The client uses the default context (the platform's roots); this test
    // isolate also trusts the TEST ONLY CA.
    SecurityContext.defaultContext.setTrustedCertificatesBytes(
      TestCertificates.instance.caPem,
    );
  });

  final address = AiServerAddress.parse('https://example.org/v1');

  Future<(HttpsHarness, AiServerClient)> start({
    String certificate = 'example',
    AiServerAddress? to,
  }) async {
    final harness = await HttpsHarness.start(certificate: certificate);
    addTearDown(harness.close);
    harness.ok('https://example.org/v1/models', '{"data":[{"id":"gemma"}]}');
    return (
      harness,
      AiServerClient(
        to ?? address,
        token: AiServerToken.parse('sk-secret', to ?? address),
        resolver: harness.resolver,
        connector: harness.connector,
      ),
    );
  }

  test('HTTPS reaches a public address with the token', () async {
    final (harness, client) = await start();
    expect(await client.models(), ['gemma']);
    expect(harness.connector.connected, [publicAddress]);
    expect(harness.relay.sniNames, ['example.org']);
    expect(
      harness.requestsTo('example.org').single.header('authorization'),
      'Bearer sk-secret',
    );
  });

  test('HTTPS reaches an address at home as well', () async {
    final (harness, client) = await start();
    harness.resolver.answer('example.org', [InternetAddress('192.168.1.20')]);
    expect(await client.models(), ['gemma']);
  });

  test('a certificate nobody vouches for is refused, also at home', () async {
    final (harness, client) = await start(certificate: 'untrusted');
    harness.resolver.answer('example.org', [InternetAddress('192.168.1.20')]);
    await expectLater(client.models(), throwsA(_badCertificate));
    expect(harness.requests, isEmpty);
  });

  test('a certificate for another name is refused', () async {
    final (harness, client) = await start(
      to: AiServerAddress.parse('https://other.test/v1'),
    );
    await expectLater(client.models(), throwsA(_badCertificate));
    expect(harness.requests, isEmpty);
  });
}

final _badCertificate = isA<AiServerException>().having(
  (e) => e.failure,
  'failure',
  AiServerFailure.certificate,
);
