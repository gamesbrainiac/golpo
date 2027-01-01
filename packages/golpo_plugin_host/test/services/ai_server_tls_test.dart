/// The client for the user's AI server over real TLS (add-book-summaries D2),
/// here because this package has the test certificates. The rest of its tests
/// are in `golpo_core`'s `test/summaries/`.
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert' show jsonDecode, utf8;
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

  group('a question over TLS', () {
    const url = 'https://example.org/v1/chat/completions';

    Future<(HttpsHarness, AiServerClient Function(AiServerToken))>
    startAnswering() async {
      final (harness, _) = await start();
      return (
        harness,
        (AiServerToken token) => AiServerClient(
          address,
          token: token,
          resolver: harness.resolver,
          connector: harness.connector,
          refusals: ReasoningRefusals(),
        ),
      );
    }

    test('is answered as a stream, with the token of this address', () async {
      final (harness, clientWith) = await startAnswering();
      harness.on(url, (r) {
        r.response
          ..headers.set('content-type', 'text/event-stream')
          ..write(
            'data: {"choices":[{"delta":{"content":"He left."}}]}\n\n'
            'data: {"choices":[{"delta":{},"finish_reason":"stop"}]}\n\n'
            'data: {"choices":[],"usage":{"prompt_tokens":7}}\n\n'
            'data: [DONE]\n\n',
          );
        return r.response.close();
      });
      final answer = await clientWith(AiServerToken.parse('sk-secret', address))
          .model('gemma', consent: AiServerConsent.givenFor(address))
          .answer(instruction: 'Short.', text: 'the text');
      expect((answer.text, answer.readTokens), ('He left.', 7));
      final request = harness.requests.single;
      expect(request.header('authorization'), 'Bearer sk-secret');
      expect(harness.relay.sniNames.toSet(), {'example.org'});
    });

    test('goes out with neither the consent nor the token of another '
        'address', () async {
      final (harness, clientWith) = await startAnswering();
      final other = AiServerAddress.parse('https://other.test/v1');
      final client = clientWith(AiServerToken.parse('sk-other', other));
      expect(
        () => client.model('gemma', consent: AiServerConsent.givenFor(other)),
        throwsA(isA<AiServerException>()),
      );
      expect(harness.requests, isEmpty);
      await client.models();
      expect(harness.requests.single.header('authorization'), isNull);
    });

    test('that is refused goes out without the field and then without the '
        'stream', () async {
      final (harness, clientWith) = await startAnswering();
      final model = clientWith(AiServerToken.parse('sk-secret', address))
          .model('gemma', consent: AiServerConsent.givenFor(address));
      for (final status in [400, 422, 501]) {
        harness
          ..requests.clear()
          ..on(url, (r) {
            r.response.statusCode = status;
            return r.response.close();
          });
        await expectLater(
          model.answer(instruction: 'Short.', text: 'the text'),
          throwsA(isA<AiServerException>()),
        );
        expect(
          [
            for (final request in harness.requests)
              switch (jsonDecode(utf8.decode(request.body))) {
                final Map<String, Object?> body => (
                  body['stream'],
                  body['reasoning_effort'],
                ),
                _ => null,
              },
          ],
          [(true, 'none'), (true, null), (false, null)],
        );
      }
    });
  });
}

final _badCertificate = isA<AiServerException>().having(
  (e) => e.failure,
  'failure',
  AiServerFailure.certificate,
);
