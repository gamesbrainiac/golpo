/// The download engine's production policy over real TLS
/// (add-search-and-downloads task 3.7), using the plugin host's HTTPS
/// harness: a loopback HTTPS server presenting a TEST ONLY certificate, a
/// relay that records SNI and connections, a scripted resolver and a
/// connector that records every vetted address. Core's
/// `test/downloads/security_test.dart` covers the rules; this file proves
/// the pinned connections work end to end: SNI, headers across hosts, and
/// no keep-alive reuse across pin sets.
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:golpo_core/downloads_io.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/https_harness.dart';
import '../support/test_certificates.dart';

const _body = 'pinned transfer body, 41 bytes long......';

void main() {
  late HttpsHarness harness;
  late HttpRangeEngine engine;
  late Directory dir;
  var transfers = 0;

  setUpAll(() {
    // The policy verifies against the default context (the platform's
    // roots); this test isolate also trusts the TEST ONLY CA.
    SecurityContext.defaultContext.setTrustedCertificatesBytes(
      TestCertificates.instance.caPem,
    );
  });

  setUp(() async {
    harness = await HttpsHarness.start();
    addTearDown(harness.close);
    engine = HttpRangeEngine(
      policy: SecureTransferPolicy(
        resolver: harness.resolver,
        connector: harness.connector,
      ),
    );
    addTearDown(engine.close);
    dir = await Directory.systemTemp.createTemp('golpo-tls-');
    addTearDown(() => dir.delete(recursive: true));
  });

  Future<TransferEvent> run(
    String url, {
    Map<String, String> headers = const {},
    List<String> allowlist = const ['example.org', 'cdn.example.org'],
  }) async {
    final request = TransferRequest(
      entryId: 'e${++transfers}',
      ordinal: 0,
      url: Uri.parse(url),
      partFile: '${dir.path}/$transfers.part',
      expectedBytes: _body.length,
      allowlist: DomainAllowlist.parse(allowlist),
      headers: headers,
    );
    final done = engine.events.firstWhere(
      (e) =>
          e.id == request.id && (e is TransferCompleted || e is TransferFailed),
    );
    await engine.start(request);
    return done;
  }

  test('a pinned transfer completes, with SNI for the checked host', () async {
    harness.ok('https://example.org/book.mp3', _body);
    final last = await run('https://EXAMPLE.org./book.mp3');
    expect(last, isA<TransferCompleted>());
    expect(File('${dir.path}/$transfers.part').readAsStringSync(), _body);
    expect(harness.resolver.lookups, ['example.org']);
    expect(harness.connector.connected, [publicAddress]);
    expect(harness.connector.ports, [443]);
    expect(harness.relay.sniNames, ['example.org']);
    expect(harness.requestsTo('example.org'), hasLength(1));
  });

  test('a redirect to another allowlisted host gets its own pinned '
      'connection and no descriptor headers', () async {
    harness
      ..redirect(
        'https://example.org/book.mp3',
        'https://cdn.example.org/book.mp3',
      )
      ..ok('https://cdn.example.org/book.mp3', _body)
      ..resolver.answer('cdn.example.org', [otherPublicAddress]);
    final last = await run(
      'https://example.org/book.mp3',
      headers: {'Authorization': 'Bearer secret', 'Cookie': 'session=secret'},
    );
    expect(last, isA<TransferCompleted>());
    final first = harness.requestsTo('example.org').single;
    final second = harness.requestsTo('cdn.example.org').single;
    expect(first.header('authorization'), 'Bearer secret');
    expect(first.header('cookie'), 'session=secret');
    expect(second.header('authorization'), isNull);
    expect(second.header('cookie'), isNull);
    expect(harness.connector.connected, [publicAddress, otherPublicAddress]);
    expect(harness.relay.sniNames, ['example.org', 'cdn.example.org']);
    expect(harness.relay.accepted, 2);
  });

  test('a redirect to an allowlisted host resolving privately is refused '
      'before it connects', () async {
    harness
      ..redirect(
        'https://example.org/book.mp3',
        'https://cdn.example.org/book.mp3',
      )
      ..resolver.answer('cdn.example.org', [InternetAddress('10.0.0.9')]);
    final last = await run('https://example.org/book.mp3');
    expect((last as TransferFailed).kind, TransferFailureKind.unsafeLink);
    expect(harness.connector.connected, [publicAddress]);
    expect(harness.requestsTo('cdn.example.org'), isEmpty);
  });

  test('a keep-alive connection is never reused for a host whose pin set '
      'differs', () async {
    harness.ok('https://example.org/book.mp3', _body);
    var lookups = 0;
    harness.resolver.answers['example.org'] = () =>
        ++lookups == 1 ? [publicAddress] : [otherPublicAddress];
    expect(await run('https://example.org/book.mp3'), isA<TransferCompleted>());
    // The hop's connection is not kept for later use.
    await harness.relay.allClosed;
    expect(await run('https://example.org/book.mp3'), isA<TransferCompleted>());
    await harness.relay.allClosed;
    expect(harness.connector.connected, [publicAddress, otherPublicAddress]);
    expect(harness.relay.accepted, 2);
    expect(harness.requestsTo('example.org'), hasLength(2));
  });

  test('an untrusted certificate fails as an unsafe link', () async {
    final untrusted = await HttpsHarness.start(certificate: 'untrusted');
    addTearDown(untrusted.close);
    final other = HttpRangeEngine(
      policy: SecureTransferPolicy(
        resolver: untrusted.resolver,
        connector: untrusted.connector,
      ),
    );
    addTearDown(other.close);
    untrusted.ok('https://example.org/book.mp3', _body);
    final request = TransferRequest(
      entryId: 'untrusted',
      ordinal: 0,
      url: Uri.parse('https://example.org/book.mp3'),
      partFile: '${dir.path}/untrusted.part',
      expectedBytes: _body.length,
      allowlist: DomainAllowlist.parse(['example.org']),
    );
    final done = other.events.firstWhere(
      (e) => e is TransferCompleted || e is TransferFailed,
    );
    await other.start(request);
    final last = await done;
    expect((last as TransferFailed).kind, TransferFailureKind.unsafeLink);
    expect(untrusted.requests, isEmpty);
  });
}
