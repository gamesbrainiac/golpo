/// Files whose address carries a secret (add-librivox-debrid task 2.4,
/// design D11; downloads delta "Files whose address carries a secret"): a
/// file the gateway marked `secretBearing` is transferred with the plugin's
/// allowlist narrowed to the patterns under its URL's registrable domain,
/// and every redirect hop is checked against that narrowed list. The
/// redirect cases run the real Dart range engine against
/// `tools/fake-range-server/`.
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:golpo_core/downloads_io.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/download_manager_rig.dart';
import '../support/fake_range_server.dart';
import '../support/range_engine_rig.dart';
import '../support/secure_transfer_fakes.dart';

/// The LibriVox debrid allowlist of design D8, plus a second TorBox region.
const _plugin = [
  'librivox.org',
  'archive.org',
  '*.archive.org',
  '*.us.archive.org',
  'api.torbox.app',
  'www.premiumize.me',
  '*.energycdn.com',
  '*.weur.tb-cdn.st',
  '*.eus.tb-cdn.st',
];

const _key = 'TEST-KEY';

final _tokenUrl = Uri.parse(
  'https://nexus-1.weur.tb-cdn.st/dl/f1.mp3?token=$_key&file_id=3',
);

/// The repository root, whether the runner starts there or in the package.
Directory _repoRoot() {
  var dir = Directory.current.absolute;
  while (!Directory('${dir.path}/plugins/org.golpo.librivox').existsSync()) {
    if (dir.parent.path == dir.path) throw StateError('no repository root');
    dir = dir.parent;
  }
  return dir;
}

void main() {
  final plugin = DomainAllowlist.parse(_plugin);

  group('DomainAllowlist.narrowedToDomainOf', () {
    test('keeps only the patterns under the URL\'s registrable domain', () {
      expect(registrableDomain('nexus-1.weur.tb-cdn.st'), 'tb-cdn.st');
      expect(plugin.narrowedToDomainOf(_tokenUrl).patterns, [
        '*.weur.tb-cdn.st',
        '*.eus.tb-cdn.st',
      ]);
    });

    test('only ever removes: the result is a subset in the same order, '
        'and every host it allows the original allows too', () {
      for (final url in [
        _tokenUrl,
        Uri.parse('https://0-cdn2-ovh-fra.energycdn.com/f?x=1'),
        Uri.parse('https://ia800.us.archive.org/f'),
        Uri.parse('https://api.torbox.app/v1/api/x'),
      ]) {
        final narrowed = plugin.narrowedToDomainOf(url).patterns;
        expect(
          narrowed,
          orderedEquals(plugin.patterns.where(narrowed.contains)),
          reason: '$url',
        );
        expect(narrowed.length, lessThan(plugin.patterns.length));
      }
      // The domain of a TorBox API link is not the CDN's.
      expect(
        plugin
            .narrowedToDomainOf(Uri.parse('https://api.torbox.app/x'))
            .patterns,
        ['api.torbox.app'],
      );
      expect(
        plugin
            .narrowedToDomainOf(Uri.parse('https://ia800.us.archive.org/f'))
            .patterns,
        ['archive.org', '*.archive.org', '*.us.archive.org'],
      );
    });

    test('a wildcard keeps its one-label rule', () {
      final narrowed = plugin.narrowedToDomainOf(_tokenUrl);
      expect(narrowed.allowsHost('nexus-2.weur.tb-cdn.st'), isTrue);
      expect(narrowed.allowsHost('a.nexus-2.weur.tb-cdn.st'), isFalse);
      expect(narrowed.allowsHost('weur.tb-cdn.st'), isFalse);
      expect(narrowed.allowsHost('tb-cdn.st'), isFalse);
      expect(narrowed.allowsHost('nexus-9.other.tb-cdn.st'), isFalse);
      expect(narrowed.allowsHost('archive.org'), isFalse);
      expect(narrowed.allowsHost('api.torbox.app'), isFalse);
    });

    test('nothing under the domain gives an empty list', () {
      final list = DomainAllowlist.parse(['archive.org', '*.archive.org']);
      final narrowed = list.narrowedToDomainOf(_tokenUrl);
      expect(narrowed.isEmpty, isTrue);
      expect(narrowed.allowsUri(_tokenUrl), isFalse);
    });

    test('a list already inside the domain is returned unchanged', () {
      final list = DomainAllowlist.parse(['*.weur.tb-cdn.st']);
      expect(identical(list.narrowedToDomainOf(_tokenUrl), list), isTrue);
    });

    test('a host with no registrable domain keeps only an exact entry equal '
        'to it, never a wildcard', () {
      // `test` is not on the public suffix list's ICANN section, so the
      // normaliser treats `golpo.test` as a registrable name; an IP literal,
      // `localhost` and a public suffix have none.
      for (final host in ['127.0.0.1', 'localhost', 'co.uk', 'st']) {
        final url = Uri.parse('https://$host/f?token=$_key');
        expect(registrableDomain(host), isNull, reason: host);
        expect(plugin.narrowedToDomainOf(url).isEmpty, isTrue, reason: host);
      }
      final withExact = DomainAllowlist.parse(['example.org', '*.example.org']);
      final odd = Uri.parse('https://[::1]/f');
      expect(withExact.narrowedToDomainOf(odd).isEmpty, isTrue);
    });

    group('with any-website access', () {
      DomainAllowlist list(List<String> patterns) =>
          DomainAllowlist.parse(patterns, allowAnyHost: true);

      test('* becomes names inside the domain of the link', () {
        final narrowed = list(['*']).narrowedToDomainOf(_tokenUrl);
        expect(narrowed.patterns, [
          '*.weur.tb-cdn.st',
          '*.tb-cdn.st',
          'tb-cdn.st',
        ]);
        expect(narrowed.allowsAnyHost, isFalse);
        expect(narrowed.allowsUri(_tokenUrl), isTrue);
        for (final host in ['archive.org', 'example.net', 'evil-tb-cdn.st']) {
          expect(narrowed.allowsHost(host), isFalse, reason: host);
        }
      });

      test('named entries of the domain stay, others go', () {
        expect(
          list(['archive.org', '*', '*.eus.tb-cdn.st'])
              .narrowedToDomainOf(_tokenUrl)
              .patterns,
          ['*.eus.tb-cdn.st', '*.weur.tb-cdn.st', '*.tb-cdn.st', 'tb-cdn.st'],
        );
      });

      test('a link on the domain itself', () {
        expect(
          list(['*'])
              .narrowedToDomainOf(Uri.parse('https://example.net/f'))
              .patterns,
          ['example.net', '*.example.net'],
        );
      });

      test('a public suffix that is a host keeps exactly that host', () {
        final url = Uri.parse('https://s3.amazonaws.com/bucket/f');
        expect(registrableDomain('s3.amazonaws.com'), isNull);
        expect(list(['*']).narrowedToDomainOf(url).patterns, [
          's3.amazonaws.com',
        ]);
      });

      test('a host that * does not cover gives nothing', () {
        for (final host in [
          'localhost',
          'nas.local',
          '127.0.0.1',
          'mock-store.golpo.test',
        ]) {
          expect(
            list(['*'])
                .narrowedToDomainOf(Uri.parse('https://$host/f'))
                .isEmpty,
            isTrue,
            reason: host,
          );
        }
      });

      test('a full list and a very deep host stay within the limit and keep '
          'the link reachable', () {
        final full = list([
          '*',
          for (var i = 0; i < DomainAllowlist.maxPatterns - 1; i++)
            'h$i.example.net',
        ]);
        final deep = '${'a.' * 100}example.net';
        for (final l in [
          full,
          list(['*']),
        ]) {
          final narrowed = l.narrowedToDomainOf(Uri.parse('https://$deep/f'));
          expect(
            narrowed.patterns.length,
            lessThanOrEqualTo(DomainAllowlist.maxPatterns),
          );
          expect(narrowed.allowsHost(deep), isTrue);
        }
      });
    });

    test('the host is normalised before it is compared', () {
      expect(
        plugin
            .narrowedToDomainOf(Uri.parse('https://NEXUS-1.WEUR.TB-CDN.ST./f'))
            .patterns,
        ['*.weur.tb-cdn.st', '*.eus.tb-cdn.st'],
      );
    });
  });

  group('DownloadDescriptor.markSecretBearingFiles', () {
    final descriptor = DownloadDescriptor(
      files: [
        DownloadFile(url: _tokenUrl, sizeBytes: 10, mimeType: 'audio/mpeg'),
        DownloadFile(
          url: Uri.parse('https://archive.org/download/x/f2.mp3'),
          sizeBytes: 10,
          mimeType: 'audio/mpeg',
        ),
      ],
    );

    test('marks only the files the test says carry a secret', () {
      final marked = descriptor.markSecretBearingFiles(
        (u) => u.query.contains(_key),
      );
      expect(marked.files.map((f) => f.secretBearing), [true, false]);
      expect(marked.files[0].url, _tokenUrl);
      expect(marked, isNot(descriptor));
    });

    test('returns the same descriptor when nothing is marked, and never '
        'unmarks', () {
      expect(
        identical(descriptor.markSecretBearingFiles((_) => false), descriptor),
        isTrue,
      );
      final once = descriptor.markSecretBearingFiles((u) => true);
      expect(
        once
            .markSecretBearingFiles((_) => false)
            .files
            .map((f) => f.secretBearing),
        [true, true],
      );
    });

    test('the mark puts no URL or token in toString', () {
      final marked = descriptor.markSecretBearingFiles((_) => true);
      for (final text in ['$marked', for (final f in marked.files) '$f']) {
        expect(text, isNot(contains(_key)));
        expect(text, isNot(contains('/dl/')));
      }
    });
  });

  group('the manager narrows a marked file\'s transfer', () {
    late DownloadManagerRig rig;

    setUp(() => rig = DownloadManagerRig(allowlist: _plugin));
    tearDown(() => rig.close());

    DownloadDescriptor one(Uri url, {bool marked = false}) =>
        DownloadDescriptor(
          files: [
            DownloadFile(
              url: url,
              sizeBytes: 1000,
              mimeType: 'audio/mpeg',
              secretBearing: marked,
            ),
          ],
        );

    test('a marked file starts with the narrowed allowlist', () async {
      await rig.enqueue('Torbox', descriptor: one(_tokenUrl, marked: true));
      final request = rig.engine.started.single;
      expect(request.url, _tokenUrl);
      expect(request.allowlist.patterns, [
        '*.weur.tb-cdn.st',
        '*.eus.tb-cdn.st',
      ]);
    });

    test('an ordinary archive.org transfer keeps the plugin\'s whole '
        'allowlist', () async {
      await rig.enqueue(
        'Direct',
        descriptor: one(Uri.parse('https://archive.org/download/x/f1.mp3')),
      );
      expect(rig.engine.started.single.allowlist.patterns, _plugin);
    });

    test('a marked file with no plugin pattern under its domain is refused '
        'before any request', () async {
      final elsewhere = Uri.parse(
        'https://nexus-1.weur.other-cdn.example/f.mp3?token=$_key',
      );
      await rig.enqueue('Refused', descriptor: one(elsewhere, marked: true));
      expect(rig.engine.started, isEmpty);
      final record = (await rig.store.find(rig.idOf('Refused')))!;
      expect(record.files.single.state, DownloadFileState.failed);
      expect(record.files.single.errorCode, 'unsafe-link');
      expect(record.entry.stateReason, 'unsafe-link');
      // Nothing written names the URL or the token.
      final rows =
          '${record.entry.metadataJson} ${record.entry.stateReason} '
          '${record.files.single.errorCode} ${record.entry.title}';
      expect(rows, isNot(contains(_key)));
      expect(rows, isNot(contains('other-cdn')));
    });

    test('a refreshed descriptor whose new URL is marked is narrowed the '
        'same way', () async {
      final archive = Uri.parse('https://archive.org/download/x/f1.mp3');
      await rig.enqueue('Switch', descriptor: one(archive));
      final first = rig.engine.started.single;
      expect(first.allowlist.patterns, _plugin);
      rig.refreshSource.answer(one(_tokenUrl, marked: true));
      rig.engine.fail(first.id, TransferFailureKind.linkRejected);
      await rig.settle();
      final again = rig.engine.started.last;
      expect(again, isNot(same(first)));
      expect(again.url, _tokenUrl);
      expect(again.allowlist.patterns, ['*.weur.tb-cdn.st', '*.eus.tb-cdn.st']);
    });
  });

  group('redirects of a marked transfer, against the fake range server', () {
    late FakeRangeServer nexus1;
    late FakeRangeServer nexus2;
    late FakeRangeServer archive;
    late ScriptedResolver resolver;
    late RecordingConnector connector;
    late NamedStandInPolicy policy;
    late RangeEngineRig rig;
    final printed = <String>[];

    setUp(() async {
      printed.clear();
      nexus1 = await FakeRangeServer.start();
      nexus2 = await FakeRangeServer.start();
      archive = await FakeRangeServer.start();
      resolver = ScriptedResolver();
      connector = RecordingConnector(1);
      policy = NamedStandInPolicy({
        nexus1.base: 'nexus-1.weur.tb-cdn.st',
        nexus2.base: 'nexus-2.weur.tb-cdn.st',
        archive.base: 'archive.org',
      }, SecureTransferPolicy(resolver: resolver, connector: connector));
      rig = await RangeEngineRig.start(
        server: nexus1,
        connectionPolicy: policy,
      );
    });

    /// A transfer of `book.bin` from the nexus-1 stand-in, its URL carrying
    /// the key, redirecting to [location]; its allowlist is what the manager
    /// gives a marked file ([narrowed]) or an unmarked one.
    TransferRequest tokenRequest(String location, {bool narrowed = true}) {
      final url = nexus1.file('book.bin', {
        'size': 1000,
        'token': _key,
        'redirect': location,
      });
      final base = rig.request('book.bin', size: 1000, url: url);
      return TransferRequest(
        entryId: base.entryId,
        ordinal: base.ordinal,
        url: url,
        partFile: base.partFile,
        expectedBytes: base.expectedBytes,
        allowlist: narrowed ? plugin.narrowedToDomainOf(_tokenUrl) : plugin,
      );
    }

    Future<TransferEvent> run(TransferRequest request) => runZoned(
      () => rig.run(request),
      zoneSpecification: ZoneSpecification(
        print: (self, parent, zone, line) => printed.add(line),
      ),
    );

    Future<List<String>> urlsAt(FakeRangeServer s) async => [
      for (final r in await s.requests()) r['url']! as String,
    ];

    test('an off-domain redirect is refused and no request reaches the '
        'off-domain host', () async {
      final last = await run(
        tokenRequest('${archive.file('book.bin', {'size': 1000})}'),
      );
      expect((last as TransferFailed).kind, TransferFailureKind.unsafeLink);
      expect(await archive.requests(), isEmpty);
      expect(await urlsAt(nexus1), hasLength(1));
      expect(policy.checks.map((c) => c.hop), [0, 1]);
      expect(policy.checks[1].checked.host, 'archive.org');
      expect(policy.checks[1].decision, isA<ConnectionRefused>());
      expect(resolver.lookups, isEmpty);
      expect(connector.connected, isEmpty);
    });

    test('an off-domain redirect by real host name is refused before any '
        'lookup or connection', () async {
      for (final location in [
        'https://archive.org/download/x/f1.mp3',
        'https://ia800.us.archive.org/f1.mp3',
        'https://0-cdn2-ovh-fra.energycdn.com/f1.mp3',
        'https://api.torbox.app/v1/api/torrents/requestdl',
      ]) {
        final last = await run(tokenRequest(location));
        expect(
          (last as TransferFailed).kind,
          TransferFailureKind.unsafeLink,
          reason: location,
        );
      }
      expect(resolver.lookups, isEmpty);
      expect(connector.connected, isEmpty);
    });

    test('without the mark the same redirect is followed (the narrowing is '
        'what refuses it)', () async {
      final last = await run(
        tokenRequest(
          '${archive.file('book.bin', {'size': 1000})}',
          narrowed: false,
        ),
      );
      expect(last, isA<TransferCompleted>());
      expect(await archive.requests(), hasLength(1));
    });

    test('a same-domain redirect is followed, and the token is not carried '
        'to the Location-derived request', () async {
      final last = await run(
        tokenRequest('${nexus2.file('book.bin', {'size': 1000})}'),
      );
      expect(last, isA<TransferCompleted>());
      expect(policy.checks.map((c) => c.checked.host), [
        'nexus-1.weur.tb-cdn.st',
        'nexus-2.weur.tb-cdn.st',
      ]);
      expect(
        policy.checks.map((c) => c.decision),
        everyElement(isA<ConnectionAllowed>()),
      );
      final there = await urlsAt(nexus2);
      expect(there, hasLength(1));
      expect(there.single, isNot(contains(_key)));
      expect((await urlsAt(nexus1)).single, contains('token=$_key'));
    });

    test('a same-domain redirect by real host name goes through the '
        'production checks (lookup and pinned connection)', () async {
      final last = await run(
        tokenRequest('https://nexus-2.weur.tb-cdn.st/dl/f1.mp3'),
      );
      // The loopback peer is no TLS server: the hop was followed and then
      // failed at the connection, not refused.
      expect(
        (last as TransferFailed).kind,
        isNot(TransferFailureKind.unsafeLink),
      );
      // Once per attempt (the engine retries a failed connection).
      expect(resolver.lookups, isNotEmpty);
      expect(resolver.lookups, everyElement('nexus-2.weur.tb-cdn.st'));
      expect(connector.connected, isNotEmpty);
    });

    test('the refusal, the engine\'s events and any printed line hold '
        'neither the token nor the full URL', () async {
      final request = tokenRequest(
        '${archive.file('book.bin', {'size': 1000})}',
      );
      final last = await run(request) as TransferFailed;
      final texts = [
        last.detail,
        '$last',
        for (final e in rig.eventsOf(request.id)) '$e',
        '$request',
        '${request.allowlist.patterns}',
        ...printed,
      ];
      for (final text in texts) {
        expect(text, isNot(contains(_key)), reason: text);
        expect(text, isNot(contains('/files/book.bin')), reason: text);
        expect(text, isNot(contains('${request.url}')), reason: text);
      }
    });
  });

  // Owner decision of 2026-12-27: LibriVox accepts a TorBox link on a server
  // nobody listed, and the key in it goes to that server and no other.
  group('a TorBox link on an unlisted host, with the list LibriVox ships', () {
    final shipped = PluginManifest.fromJson(
      jsonDecode(
        File('${_repoRoot().path}/plugins/org.golpo.librivox/manifest.json')
            .readAsStringSync(),
      ) as Map<String, Object?>,
    );
    final list = DomainAllowlist.fromManifest(
      (shipped as ManifestParsed).manifest,
    );
    final link = Uri.parse(
      'https://node-3.cdn-of-the-day.net/dl/f1.mp3?token=$_key',
    );

    test(
      'the manager starts the marked file with its own domain only',
      () async {
        final rig = DownloadManagerRig(allowlist: list.patterns);
        addTearDown(rig.close);
        await rig.enqueue(
          'Unlisted',
          descriptor: DownloadDescriptor(
            files: [
              DownloadFile(
                url: link,
                sizeBytes: 1000,
                mimeType: 'audio/mpeg',
                secretBearing: true,
              ),
            ],
          ),
        );
        expect(rig.engine.started.single.allowlist.patterns, [
          '*.cdn-of-the-day.net',
          'cdn-of-the-day.net',
        ]);
      },
    );

    test('a redirect to another domain is refused and the key is not sent '
        'there, even when the server puts it in the Location', () async {
      final first = await FakeRangeServer.start();
      final sibling = await FakeRangeServer.start();
      // One stand-in per domain a plugin with `*` could otherwise reach:
      // another public host, a TorBox server and LibriVox's own archive.org.
      final others = {
        for (final name in [
          'collector.example.net',
          'nexus-1.weur.tb-cdn.st',
          'archive.org',
        ])
          name: await FakeRangeServer.start(),
      };
      final connector = RecordingConnector(1);
      final policy = NamedStandInPolicy(
        {
          first.base: link.host,
          sibling.base: 'node-4.cdn-of-the-day.net',
          for (final MapEntry(:key, :value) in others.entries) value.base: key,
        },
        SecureTransferPolicy(
          resolver: ScriptedResolver(),
          connector: connector,
        ),
      );
      final rig = await RangeEngineRig.start(
        server: first,
        connectionPolicy: policy,
      );
      TransferRequest to(FakeRangeServer target) {
        final url = first.file('book.bin', {
          'size': 1000,
          'token': _key,
          'redirect':
              '${target.file('book.bin', {'size': 1000, 'token': _key})}',
        });
        final base = rig.request('book.bin', size: 1000, url: url);
        return TransferRequest(
          entryId: base.entryId,
          ordinal: base.ordinal,
          url: url,
          partFile: base.partFile,
          expectedBytes: base.expectedBytes,
          allowlist: list.narrowedToDomainOf(link),
        );
      }

      for (final MapEntry(key: name, value: server) in others.entries) {
        final last = await rig.run(to(server));
        expect(
          (last as TransferFailed).kind,
          TransferFailureKind.unsafeLink,
          reason: name,
        );
        expect(await server.requests(), isEmpty, reason: name);
        expect('$last ${last.detail}', isNot(contains(_key)));
      }
      expect(connector.connected, isEmpty);
      // Inside the link's own domain the redirect is followed.
      expect(await rig.run(to(sibling)), isA<TransferCompleted>());
      expect(await sibling.requests(), hasLength(1));
    });
  });
}
