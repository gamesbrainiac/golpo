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

  test('Anthropic is spoken to in its own protocol at its own address', () async {
    final company = AiCompany.anthropic;
    final harness = await HttpsHarness.start();
    addTearDown(harness.close);
    const base = 'https://api.anthropic.com/v1';
    harness
      ..ok(
        '$base/models',
        '{"data":[{"id":"claude-a"}],"has_more":false,"last_id":"claude-a"}',
      )
      ..ok('$base/models/claude-a', '{"id":"claude-a"}')
      ..ok(
        '$base/messages',
        '{"content":[{"type":"text","text":"He left."}],'
            '"stop_reason":"end_turn","usage":{"input_tokens":7}}',
      );
    AiServerClient clientWith(AiServerToken token) => AiServerClient(
      company.address,
      token: token,
      resolver: harness.resolver,
      connector: harness.connector,
      refusals: ReasoningRefusals(),
    );
    final client = clientWith(
      AiServerToken.parse('sk-secret', company.address),
    );
    expect(await client.models(), ['claude-a']);

    // The origin alone, as for a server of one's own, does not name Anthropic.
    for (final other in [
      AiServerConsent.consentFromStored(company.address.origin),
      AiServerConsent.givenFor(AiCompany.openAi.address),
    ]) {
      expect(
        () => client.model('claude-a', consent: other),
        throwsA(isA<AiServerException>()),
      );
    }
    final answer = await client
        .model('claude-a', consent: AiServerConsent.givenFor(company.address))
        .answer(instruction: 'Summarise.', text: 'the text');
    expect((answer.text, answer.readTokens), ('He left.', 7));

    final requests = harness.requestsTo('api.anthropic.com');
    expect(requests, hasLength(3));
    for (final request in requests) {
      expect(request.header('authorization'), 'Bearer sk-secret');
      expect(request.header('anthropic-version'), isNotNull);
    }
    expect(
      (jsonDecode(utf8.decode(requests.last.body)) as Map)['system'],
      'Summarise.',
    );
    expect(harness.relay.sniNames.toSet(), {'api.anthropic.com'});

    // The key of another company is not sent here.
    await clientWith(AiServerToken.parse('sk-other', AiCompany.openAi.address))
        .models();
    expect(
      harness.requestsTo('api.anthropic.com').last.header('authorization'),
      isNull,
    );
  });

  test('a company streams over TLS, and a request it refuses goes out twice '
      'at most', () async {
    final company = AiCompany.openAi;
    final harness = await HttpsHarness.start();
    addTearDown(harness.close);
    const url = 'https://api.openai.com/v1/chat/completions';
    final asked = AiServerClient(
      company.address,
      token: AiServerToken.parse('sk-secret', company.address),
      resolver: harness.resolver,
      connector: harness.connector,
      refusals: ReasoningRefusals(),
    ).model('gpt-a', consent: AiServerConsent.givenFor(company.address));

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
    final answer = await asked.answer(instruction: 'Short.', text: 'the text');
    expect((answer.text, answer.readTokens), ('He left.', 7));
    expect(harness.requests, hasLength(1));

    for (final (status, streamed) in [
      (422, [true]),
      (501, [true]),
      (400, [true, true]),
    ]) {
      harness
        ..requests.clear()
        ..on(url, (r) {
          r.response.statusCode = status;
          return r.response.close();
        });
      await expectLater(
        asked.answer(instruction: 'Short.', text: 'the text'),
        throwsA(isA<AiServerException>()),
      );
      expect([
        for (final request in harness.requests)
          (jsonDecode(utf8.decode(request.body)) as Map)['stream'],
      ], streamed);
    }
  });
}

final _badCertificate = isA<AiServerException>().having(
  (e) => e.failure,
  'failure',
  AiServerFailure.certificate,
);
