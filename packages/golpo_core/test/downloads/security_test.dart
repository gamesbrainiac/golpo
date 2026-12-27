/// Transfer network security (add-search-and-downloads task 3.7; downloads
/// spec "Transfer network security"): the production
/// [SecureTransferPolicy] with a scripted resolver (no real DNS), the real
/// engine on its pinned connections, header scoping against two fake range
/// servers, host-generated file names, and a scan of `lib/` for anything
/// that could relax the policy.
///
/// The TLS handshakes here always fail (the loopback peer hangs up): core
/// has no test certificate authority. Successful pinned downloads, SNI and
/// "no keep-alive reuse across pin sets" over real TLS are covered by
/// `packages/golpo_plugin_host/test/downloads/secure_transfer_tls_test.dart`
/// with the plugin host's HTTPS harness.
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';
import 'dart:isolate';

import 'package:golpo_core/downloads_io.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/download_manager_rig.dart';
import '../support/fake_range_server.dart';
import '../support/range_engine_rig.dart';
import '../support/secure_transfer_fakes.dart';

TransferRequest _request(
  Uri url, {
  List<String> allowlist = const ['example.org', 'cdn.example.net'],
  Map<String, String> headers = const {},
}) => TransferRequest(
  entryId: 'entry',
  ordinal: 0,
  url: url,
  partFile: '/nowhere/0.part',
  expectedBytes: 10,
  allowlist: DomainAllowlist.parse(allowlist, allowAnyHost: true),
  headers: headers,
);

void main() {
  late ScriptedResolver resolver;
  late RecordingConnector connector;
  late SecureTransferPolicy policy;

  setUp(() {
    resolver = ScriptedResolver();
    connector = RecordingConnector(1);
    policy = SecureTransferPolicy(resolver: resolver, connector: connector);
  });

  Future<ConnectionDecision> check(String url, {int hop = 0}) {
    final uri = Uri.parse(url);
    return policy.check(_request(uri), uri, hop: hop);
  }

  group('URL rules, before any lookup', () {
    for (final (url, why) in [
      ('http://example.org/a.mp3', 'plain http'),
      ('ftp://example.org/a.mp3', 'another scheme'),
      ('https://user:secret@example.org/a.mp3', 'userinfo'),
      ('https://example.org:8443/a.mp3', 'a non-default port'),
      ('https://example.org:80/a.mp3', 'port 80'),
      ('https://evil.example.com/a.mp3', 'a host off the allowlist'),
      ('https://sub.example.org/a.mp3', 'a subdomain not declared'),
      ('https://93.184.215.14/a.mp3', 'an IPv4 literal'),
      ('https://[2606:2800:21f:cb07:6820:80da:af6b:8b2c]/a', 'an IPv6 literal'),
      ('https://[::1]/a.mp3', 'IPv6 loopback literal'),
      ('https://2130706433/a.mp3', 'a decimal IPv4 shorthand'),
      ('https://0x7f.1/a.mp3', 'a hex IPv4 shorthand'),
      ('https://localhost/a.mp3', 'localhost'),
    ]) {
      test('refuses $why', () async {
        expect(await check(url), isA<ConnectionRefused>());
        expect(resolver.lookups, isEmpty);
        expect(connector.connected, isEmpty);
      });
    }

    test('normalises the host before it is checked and pinned', () async {
      final decision = await check('https://EXAMPLE.org./a.mp3');
      expect(decision, isA<PinnedConnectionAllowed>());
      expect((decision as PinnedConnectionAllowed).host, 'example.org');
      expect(resolver.lookups, ['example.org']);
      expect(
        decision.pinnedUrl(Uri.parse('https://EXAMPLE.org./a.mp3')).host,
        'example.org',
      );
    });

    test('applies to every redirect hop, not only the first', () async {
      expect(await check('https://example.org/a', hop: 0), isA<Pinned>());
      expect(
        await check('https://evil.example.com/a', hop: 1),
        isA<ConnectionRefused>(),
      );
      expect(await check('http://example.org/a', hop: 3), isA<Refused>());
      expect(resolver.lookups, ['example.org']);
    });
  });

  // A plugin whose allowlist is `*` (allow-any-host): any public host name,
  // every other rule as before.
  group('any-website access', () {
    Future<ConnectionDecision> any(String url, {int hop = 0}) {
      final uri = Uri.parse(url);
      return policy.check(_request(uri, allowlist: ['*']), uri, hop: hop);
    }

    test('a host nobody listed is allowed and pinned, on every hop', () async {
      for (final (hop, host) in [(0, 'x7.cdn.net'), (1, 'node.other.com')]) {
        final decision = await any('https://$host/f', hop: hop);
        expect((decision as PinnedConnectionAllowed).host, host);
        expect(decision.addresses, isNotEmpty);
      }
    });

    for (final (url, why) in [
      ('http://example.net/a', 'plain http'),
      ('https://user:secret@example.net/a', 'userinfo'),
      ('https://example.net:8443/a', 'another port'),
      ('https://93.184.215.14/a', 'an IPv4 literal'),
      ('https://[2606:2800:21f:cb07:6820:80da:af6b:8b2c]/a', 'an IPv6 literal'),
      ('https://[::1]/a', 'IPv6 loopback'),
      ('https://2130706433/a', 'a decimal IPv4'),
      ('https://0x7f000001/a', 'a hex IPv4'),
      ('https://0177.0.0.1/a', 'an octal IPv4'),
      ('https://127%2E0%2E0%2E1/a', 'an escaped IPv4'),
      ('https://localhost/a', 'localhost'),
      ('https://printer/a', 'a single label'),
      ('https://router.local/a', 'a .local name'),
      ('https://nas.home.arpa/a', 'a home network name'),
      ('https://mock-store.golpo.test/a', 'a development name'),
    ]) {
      test('refuses $why on every hop', () async {
        for (final hop in [0, 1, 5]) {
          expect(await any(url, hop: hop), isA<ConnectionRefused>());
        }
        expect(resolver.lookups, isEmpty);
        expect(connector.connected, isEmpty);
      });
    }

    test('refuses a host with any non-public address', () async {
      for (final address in [
        '127.0.0.1',
        '10.1.2.3',
        '192.168.1.1',
        '100.64.0.1',
        '169.254.169.254',
        '224.0.0.1',
        '0.0.0.0',
        '::1',
        'fe80::1',
        'fc00::1',
        '::ffff:10.0.0.1',
        '64:ff9b::a00:1',
        '2002:c0a8:101::1',
      ]) {
        final own = ScriptedResolver()
          ..answer('nas.example.net', [
            [firstPublic, InternetAddress(address)],
          ]);
        final uri = Uri.parse('https://nas.example.net/a');
        final decision = await SecureTransferPolicy(
          resolver: own,
          connector: connector,
        ).check(_request(uri, allowlist: ['*']), uri, hop: 1);
        expect(decision, isA<ConnectionRefused>(), reason: address);
      }
      expect(connector.connected, isEmpty);
    });
  });

  group('resolved addresses', () {
    final refused = {
      'unspecified IPv4': '0.0.0.0',
      'this network': '0.1.2.3',
      'loopback': '127.0.0.1',
      'loopback (other)': '127.5.6.7',
      'private 10/8': '10.1.2.3',
      'private 172.16/12': '172.16.0.1',
      'private 192.168/16': '192.168.1.1',
      'CGNAT 100.64/10': '100.64.0.1',
      'link-local (cloud metadata)': '169.254.169.254',
      'multicast': '224.0.0.1',
      'broadcast': '255.255.255.255',
      'reserved 240/4': '240.0.0.1',
      'documentation': '192.0.2.1',
      'benchmarking': '198.18.0.1',
      'unspecified IPv6': '::',
      'IPv6 loopback': '::1',
      'IPv6 link-local': 'fe80::1',
      'IPv6 unique local': 'fc00::1',
      'IPv6 site-local': 'fec0::1',
      'IPv6 multicast': 'ff02::1',
      'IPv4-mapped loopback': '::ffff:127.0.0.1',
      'IPv4-mapped private': '::ffff:10.0.0.1',
      'IPv4-compatible private': '::192.168.0.1',
      'NAT64 to private': '64:ff9b::a00:1',
      '6to4 of private': '2002:c0a8:101::1',
      'Teredo with private server': '2001:0:a00:1::1',
      'IPv6 outside global unicast': '4000::1',
    };
    for (final MapEntry(key: name, value: address) in refused.entries) {
      test('refuses a host resolving to $name ($address)', () async {
        resolver.answer('example.org', [
          [InternetAddress(address)],
        ]);
        final decision = await check('https://example.org/a.mp3');
        expect(decision, isA<ConnectionRefused>());
        expect(connector.connected, isEmpty);
      });
    }

    test('one private address among public ones refuses the hop', () async {
      resolver.answer('example.org', [
        [firstPublic, InternetAddress('10.0.0.8'), secondPublic],
      ]);
      expect(await check('https://example.org/a.mp3'), isA<Refused>());
      expect(connector.connected, isEmpty);
    });

    test('public addresses are pinned in the resolver order', () async {
      resolver.answer('example.org', [
        [firstPublic, secondPublic],
      ]);
      final decision = await check('https://example.org/a.mp3');
      expect((decision as PinnedConnectionAllowed).addresses, [
        firstPublic,
        secondPublic,
      ]);
    });

    test('a failed or empty lookup is a network error, not a refusal', () {
      resolver.answer('example.org', [[]]);
      expect(check('https://example.org/a'), throwsA(isA<SocketException>()));
      resolver.failure = StateError('resolver broke');
      expect(check('https://example.org/a'), throwsA(isA<SocketException>()));
    });
  });

  group('pinned connections (DNS rebinding)', () {
    late HangUpPeer peer;
    late HttpRangeEngine engine;
    final events = <TransferEvent>[];

    setUp(() async {
      peer = await HangUpPeer.start();
      connector.port = peer.port;
      events.clear();
      engine = HttpRangeEngine(policy: policy, clock: InstantClock());
      engine.events.listen(events.add);
      addTearDown(engine.close);
    });

    Future<TransferEvent> run(TransferRequest request) async {
      final done = engine.events.firstWhere(
        (e) => e is TransferCompleted || e is TransferFailed,
      );
      await engine.start(request);
      return done;
    }

    test('connects to the checked address, never to a second answer', () async {
      // First answer public, every later one private: a client that
      // resolved again to connect would reach the private address.
      resolver.answer('example.org', [
        [firstPublic],
        [InternetAddress('127.0.0.1')],
      ]);
      final dir = await Directory.systemTemp.createTemp('golpo-sec-');
      addTearDown(() => dir.delete(recursive: true));
      final last = await run(
        TransferRequest(
          entryId: 'e1',
          ordinal: 0,
          url: Uri.parse('https://example.org/book.mp3'),
          partFile: '${dir.path}/0.part',
          expectedBytes: 10,
          allowlist: DomainAllowlist.parse(['example.org']),
        ),
      );
      expect(resolver.lookups, ['example.org']);
      expect(connector.connected, [firstPublic]);
      expect(connector.ports, [443]);
      // The TLS ClientHello was for the checked name (SNI), then the peer
      // hung up: a TLS failure is an unsafe link, never retried in clear.
      expect(peer.accepted, 1);
      expect(peer.helloNames(0, 'example.org'), isTrue);
      expect(last, isA<TransferFailed>());
      expect((last as TransferFailed).kind, TransferFailureKind.unsafeLink);
    });

    test(
      'a later attempt that now resolves privately never connects',
      () async {
        resolver.answer('example.org', [
          [InternetAddress('192.168.0.10')],
        ]);
        final dir = await Directory.systemTemp.createTemp('golpo-sec-');
        addTearDown(() => dir.delete(recursive: true));
        final last = await run(
          TransferRequest(
            entryId: 'e2',
            ordinal: 0,
            url: Uri.parse('https://example.org/book.mp3'),
            partFile: '${dir.path}/0.part',
            expectedBytes: 10,
            allowlist: DomainAllowlist.parse(['example.org']),
          ),
        );
        expect(connector.connected, isEmpty);
        expect(peer.accepted, 0);
        expect((last as TransferFailed).kind, TransferFailureKind.unsafeLink);
      },
    );

    test('each transfer connects afresh to its own pins', () async {
      resolver.answer('example.org', [
        [firstPublic],
        [secondPublic],
      ]);
      final dir = await Directory.systemTemp.createTemp('golpo-sec-');
      addTearDown(() => dir.delete(recursive: true));
      for (final id in ['a', 'b']) {
        await run(
          TransferRequest(
            entryId: id,
            ordinal: 0,
            url: Uri.parse('https://example.org/book.mp3'),
            partFile: '${dir.path}/$id.part',
            expectedBytes: 10,
            allowlist: DomainAllowlist.parse(['example.org']),
          ),
        );
      }
      expect(connector.connected, [firstPublic, secondPublic]);
      expect(peer.accepted, 2);
    });

    test('a failed lookup is retried as a network error', () async {
      resolver.failure = const SocketException('no network');
      final dir = await Directory.systemTemp.createTemp('golpo-sec-');
      addTearDown(() => dir.delete(recursive: true));
      final last = await run(
        TransferRequest(
          entryId: 'e3',
          ordinal: 0,
          url: Uri.parse('https://example.org/book.mp3'),
          partFile: '${dir.path}/0.part',
          expectedBytes: 10,
          allowlist: DomainAllowlist.parse(['example.org']),
        ),
      );
      expect(resolver.lookups.length, greaterThan(1));
      expect((last as TransferFailed).kind, TransferFailureKind.network);
      expect(connector.connected, isEmpty);
    });

    test('a hop client hands over one connection, for its host only', () async {
      final decision =
          await check('https://example.org/a') as PinnedConnectionAllowed;
      final client = decision.newClient();
      addTearDown(() => client.close(force: true));
      Future<Object> failure(String url) async {
        try {
          final request = await client.getUrl(Uri.parse(url));
          await request.close();
        } on Object catch (e) {
          return e;
        }
        fail('$url was fetched');
      }

      bool unvetted(Object e) =>
          e is SocketException && e.message.contains('unvetted');
      for (final url in [
        'https://cdn.example.net/a',
        'http://example.org/a',
        'https://example.org:8443/a',
      ]) {
        expect(unvetted(await failure(url)), isTrue, reason: url);
      }
      expect(connector.connected, isEmpty);
      // The one connection: to the pin, failing at the TLS handshake.
      expect(unvetted(await failure('https://example.org/a')), isFalse);
      // A second connection (what a keep-alive pool would open for another
      // pin set) is refused: the client serves one hop and is closed.
      expect(unvetted(await failure('https://example.org/b')), isTrue);
      expect(connector.connected, [firstPublic]);
    });
  });

  group('redirect re-check through the engine', () {
    late FakeRangeServer server;
    late RangeEngineRig rig;
    late LoopbackStandInPolicy standIn;

    setUp(() async {
      server = await FakeRangeServer.start();
      standIn = LoopbackStandInPolicy([server.base], policy);
      rig = await RangeEngineRig.start(
        server: server,
        connectionPolicy: standIn,
      );
    });

    for (final (location, why) in [
      ('https://evil.example.com/book.mp3', 'a domain not declared'),
      ('http://example.org/book.mp3', 'a downgrade to http'),
      ('https://127.0.0.1/book.mp3', 'an address literal'),
      ('https://user:pw@example.org/book.mp3', 'userinfo'),
      ('https://example.org:444/book.mp3', 'another port'),
    ]) {
      test('does not follow a redirect to $why', () async {
        final request = rig.request(
          'book.bin',
          size: 1000,
          params: {'redirect': location},
        );
        final last = await rig.run(request);
        expect((last as TransferFailed).kind, TransferFailureKind.unsafeLink);
        expect(resolver.lookups, isEmpty);
        expect(connector.connected, isEmpty);
        expect(await server.requestsFor('book.bin'), hasLength(1));
        expect(standIn.checks.map((c) => c.hop), [0, 1]);
      });
    }

    test('does not follow a redirect to an allowlisted host that resolves '
        'to a private address', () async {
      resolver.answer('example.org', [
        [InternetAddress('10.0.0.5')],
      ]);
      final last = await rig.run(
        rig.request(
          'book.bin',
          size: 1000,
          params: {'redirect': 'https://example.org/book.mp3'},
        ),
      );
      expect((last as TransferFailed).kind, TransferFailureKind.unsafeLink);
      expect(resolver.lookups, ['example.org']);
      expect(connector.connected, isEmpty);
    });
  });

  group('descriptor headers stay on their host', () {
    late FakeRangeServer first;
    late FakeRangeServer second;
    late RangeEngineRig rig;

    setUp(() async {
      first = await FakeRangeServer.start();
      second = await FakeRangeServer.start();
      rig = await RangeEngineRig.start(
        server: first,
        connectionPolicy: LoopbackStandInPolicy([
          first.base,
          second.base,
        ], policy),
      );
    });

    test('Authorization and Cookie are not sent to a redirect on another '
        'origin', () async {
      final elsewhere = second.file('book.bin', {'size': 1000});
      final last = await rig.run(
        rig.request(
          'book.bin',
          size: 1000,
          params: {'redirect': '$elsewhere'},
          headers: {
            'Authorization': 'Bearer secret-token',
            'Cookie': 'session=secret',
            'X-Store-Key': 'secret-key',
          },
        ),
      );
      expect(last, isA<TransferCompleted>());
      final there = await first.requestsFor('book.bin');
      final here = await second.requestsFor('book.bin');
      expect(there.single['authorization'], 'Bearer secret-token');
      expect(here, hasLength(1));
      expect(here.single['authorization'], isNull);
    });

    test('they are sent to the file host itself on every request', () async {
      final last = await rig.run(
        rig.request(
          'book.bin',
          size: 1000,
          params: {'hops': 2},
          headers: {'Authorization': 'Bearer secret-token'},
        ),
      );
      expect(last, isA<TransferCompleted>());
      final log = await first.requestsFor('book.bin');
      expect(log, hasLength(3));
      expect(
        log.map((r) => r['authorization']),
        everyElement('Bearer secret-token'),
      );
    });
  });

  group('host-generated file names', () {
    final paths = DownloadPaths('/data/downloads');

    for (final hostile in [
      '../../library.db',
      '..',
      '.',
      '',
      '/etc/passwd',
      'a/b',
      r'a\b',
      'a\u0000b',
      'library.db',
      'x' * 65,
    ]) {
      test(
        'refuses the entry id ${hostile.length > 20 ? 'of 65 chars' : '"$hostile"'}',
        () {
          expect(() => paths.entryDirectory(hostile), throwsArgumentError);
          expect(() => paths.partFile(hostile, 0), throwsArgumentError);
          expect(
            () => paths.stagedFile(hostile, 0, 'mp3'),
            throwsArgumentError,
          );
        },
      );
    }

    test('a hostile name in the URL or headers never reaches a path', () async {
      final rig = DownloadManagerRig(downloadsRoot: '/data/downloads');
      addTearDown(rig.close);
      await rig.enqueue(
        '../../library.db',
        descriptor: DownloadDescriptor(
          files: [
            DownloadFile(
              url: Uri.https(rigFileHost, '/files/..%2F..%2Flibrary.db'),
              sizeBytes: 1000,
              mimeType: 'audio/mpeg',
              headers: {
                'Content-Disposition':
                    'attachment; filename="../../library.db"',
              },
            ),
          ],
        ),
        itemId: '../../library.db',
      );
      final started = rig.engine.started.single;
      final id = rig.idOf('../../library.db');
      expect(started.partFile, '/data/downloads/$id/0.part');
      await rig.finishTitle('../../library.db');
      final staged = rig.audiobooks.requests.single.files.single.path;
      expect(staged, '/data/downloads/$id/staged/0.mp3');
      for (final path in [started.partFile, staged]) {
        expect(path, isNot(contains('..')));
        expect(path, isNot(contains('library.db')));
      }
    });
  });

  group('nothing in lib/ relaxes the policy', () {
    // The package's own lib/, wherever the tests run from.
    final lib = File.fromUri(
      Isolate.resolvePackageUriSync(
        Uri.parse('package:golpo_core/golpo_core.dart'),
      )!,
    ).parent;
    final sources = {
      for (final f in lib.listSync(recursive: true))
        if (f is File && f.path.endsWith('.dart'))
          'lib/${f.path.substring(lib.path.length + 1)}': f,
    };

    test('there is one production policy and nothing else implements it', () {
      final implementers = [
        for (final MapEntry(key: path, value: f) in sources.entries)
          if (f.readAsStringSync().contains(
            'implements TransferConnectionPolicy',
          ))
            path,
      ];
      expect(implementers, [
        'lib/src/downloads/io/secure_transfer_policy.dart',
      ]);
    });

    test('no switch, environment value or trust override in the network '
        'and download code', () {
      final guarded = {
        for (final MapEntry(key: path, value: f) in sources.entries)
          if (path.startsWith('lib/src/downloads/') ||
              path.startsWith('lib/src/net/'))
            path: f,
      };
      expect(guarded, isNotEmpty);
      final forbidden = RegExp(
        r'fromEnvironment|Platform\.environment|kDebugMode|kReleaseMode|'
        r'ForTesting|allowInsecure|allowHttp|insecure\s*[:=]|'
        r'badCertificateCallback|setTrustedCertificates|'
        r'useCertificateChain|withTrustedRoots:\s*false|'
        r'onBadCertificate:\s*\(\s*_\s*\)\s*=>\s*true|'
        r'content-disposition|contentDisposition',
        caseSensitive: false,
      );
      for (final MapEntry(key: path, value: f) in guarded.entries) {
        final hits = forbidden.allMatches(f.readAsStringSync()).toList();
        expect(
          hits.map((m) => m[0]),
          isEmpty,
          reason: '$path contains a policy switch',
        );
      }
    });
  });
}

typedef Pinned = PinnedConnectionAllowed;
typedef Refused = ConnectionRefused;
