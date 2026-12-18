// Tests for the package fetcher (task 5.15 of add-plugin-runtime; design
// D14): redirect chains, the http downgrade, loops, private targets and
// oversized bodies, against the loopback fake release server only.
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:plugin_fixtures/generator.dart' show firstPartyLabel;
import 'package:test/test.dart';

import '../support/fake_release_server.dart';
import '../support/https_harness.dart' show publicAddress;
import '../support/install_residue.dart';
import '../support/package_signer.dart';

const _asset = 'https://$fakeAssetHost/o/r/v1/store.golpo';

Matcher _refused(PackageFetchFailure failure) =>
    isA<PackageFetchException>().having((e) => e.failure, 'failure', failure);

final class _Ctx implements MigrationContext {
  _Ctx(this.db);
  final LibraryDatabase db;

  @override
  Future<void> execute(String sql, [List<Object?> parameters = const []]) =>
      db.customStatement(sql, parameters);

  @override
  Future<List<Map<String, Object?>>> select(
    String sql, [
    List<Object?> parameters = const [],
  ]) async => [for (final r in await db.customSelect(sql).get()) r.data];
}

void main() {
  late FakeReleaseServer server;
  late PackageFetcher fetcher;

  setUp(() async {
    server = await FakeReleaseServer.start();
    addTearDown(server.close);
    fetcher = server.fetcher();
  });

  List<String> paths() => [for (final r in server.requests) r.path];

  group('redirects', () {
    test('follows a chain of 2 HTTPS redirects to another host', () async {
      server.servePackage(_asset, 'unsigned-minimal');
      final first = server.redirectChain('https://example.org/dl', 2, _asset);

      final bytes = await fetcher.fetchBytes(first);

      expect(bytes, server.package('unsigned-minimal'));
      expect(paths(), ['/dl/hop1', '/dl/hop2', '/o/r/v1/store.golpo']);
    });

    test('follows exactly 5 redirects', () async {
      server.servePackage(_asset, 'unsigned-minimal');
      final first = server.redirectChain('https://example.org/dl', 5, _asset);

      final bytes = await fetcher.fetchBytes(first);

      expect(bytes, server.package('unsigned-minimal'));
    });

    test('refuses a sixth redirect without requesting its target', () async {
      server.servePackage(_asset, 'unsigned-minimal');
      final first = server.redirectChain('https://example.org/dl', 6, _asset);

      await expectLater(
        fetcher.fetchBytes(first),
        throwsA(_refused(PackageFetchFailure.redirectNotFollowed)),
      );
      expect(paths(), hasLength(6));
      expect(server.harness.requestsTo(fakeAssetHost), isEmpty);
    });

    test('resolves a relative Location against the current URL', () async {
      server
        ..redirect('https://example.org/dl/a', '../files/store.golpo')
        ..servePackage('https://example.org/files/store.golpo', 'unsigned');

      final bytes = await fetcher.fetchBytes('https://example.org/dl/a');

      expect(bytes, server.package('unsigned'));
    });

    test('refuses a loop without requesting a URL twice', () async {
      server
        ..redirect('https://example.org/a', 'https://example.net/b')
        ..redirect('https://example.net/b', 'https://example.org/a');

      await expectLater(
        fetcher.fetchBytes('https://example.org/a'),
        throwsA(_refused(PackageFetchFailure.redirectNotFollowed)),
      );
      expect(paths(), ['/a', '/b']);
    });

    test('refuses a redirect with an unusable target', () async {
      server.redirect('https://example.org/a', 'https://example.org:8443/b');

      await expectLater(
        fetcher.fetchBytes('https://example.org/a'),
        throwsA(_refused(PackageFetchFailure.redirectNotFollowed)),
      );
      expect(paths(), ['/a']);
    });
  });

  group('HTTPS only', () {
    test('refuses an http link before any lookup or request', () async {
      await expectLater(
        fetcher.fetchBytes('http://example.org/store.golpo'),
        throwsA(_refused(PackageFetchFailure.insecure)),
      );
      expect(server.harness.resolver.lookups, isEmpty);
      expect(server.requests, isEmpty);
    });

    test('refuses a redirect from https to http', () async {
      server.redirect(
        'https://example.org/dl/store.golpo',
        'http://files.example.org/store.golpo',
      );

      final error = await fetcher
          .fetchBytes('https://example.org/dl/store.golpo')
          .then<Object?>((_) => null, onError: (Object e) => e);

      expect(error, _refused(PackageFetchFailure.insecure));
      expect(
        (error! as PackageFetchException).userMessage,
        'Plugins can only be downloaded over a secure connection',
      );
      expect(server.harness.resolver.lookups, ['example.org']);
      expect(server.harness.requestsTo('files.example.org'), isEmpty);
    });

    test('refuses a redirect to another scheme', () async {
      server.redirect('https://example.org/a', 'ftp://example.org/b');

      await expectLater(
        fetcher.fetchBytes('https://example.org/a'),
        throwsA(_refused(PackageFetchFailure.insecure)),
      );
    });
  });

  group('private targets', () {
    test('refuses a host that resolves to a private address', () async {
      server.harness.resolver.answer('example.org', [
        InternetAddress('10.0.0.7'),
      ]);
      server.servePackage('https://example.org/store.golpo', 'unsigned');

      await expectLater(
        fetcher.fetchBytes('https://example.org/store.golpo'),
        throwsA(_refused(PackageFetchFailure.privateAddress)),
      );
      expect(server.harness.connector.connected, isEmpty);
      expect(server.requests, isEmpty);
    });

    test('refuses a redirect to a host with a loopback answer', () async {
      server.harness.resolver.answer(fakeAssetHost, [
        InternetAddress.loopbackIPv4,
      ]);
      server
        ..servePackage(_asset, 'unsigned')
        ..redirect('https://example.org/a', _asset);

      await expectLater(
        fetcher.fetchBytes('https://example.org/a'),
        throwsA(_refused(PackageFetchFailure.privateAddress)),
      );
      expect(server.harness.connector.connected, [publicAddress]);
      expect(server.harness.requestsTo(fakeAssetHost), isEmpty);
    });

    for (final literal in [
      'https://127.0.0.1/p.golpo',
      'https://10.1.2.3/p.golpo',
      'https://[::1]/p.golpo',
      'https://0x7f.0.0.1/p.golpo',
      'https://2130706433/p.golpo',
    ]) {
      test('refuses the address literal $literal unresolved', () async {
        await expectLater(
          fetcher.fetchBytes(literal),
          throwsA(_refused(PackageFetchFailure.privateAddress)),
        );
        expect(server.harness.resolver.lookups, isEmpty);
        expect(server.harness.connector.connected, isEmpty);
      });
    }

    test('refuses a redirect to a private address literal', () async {
      server.redirect('https://example.org/a', 'https://192.168.1.1/p.golpo');

      await expectLater(
        fetcher.fetchBytes('https://example.org/a'),
        throwsA(_refused(PackageFetchFailure.privateAddress)),
      );
      expect(server.harness.connector.connected, [publicAddress]);
    });
  });

  group('size budget', () {
    test('aborts an endless body without a declared length', () async {
      server.serveEndless('https://example.org/big.golpo');

      await expectLater(
        fetcher.fetchBytes('https://example.org/big.golpo'),
        throwsA(_refused(PackageFetchFailure.tooLarge)),
      );
    });

    test('never delivers a byte past the budget', () async {
      server.serveEndless('https://example.org/big.golpo');
      var delivered = 0;
      Object? error;

      try {
        await for (final chunk in fetcher.open(
          'https://example.org/big.golpo',
        )) {
          delivered += chunk.length;
        }
      } on PackageFetchException catch (e) {
        error = e;
      }

      expect(error, _refused(PackageFetchFailure.tooLarge));
      expect(delivered, lessThanOrEqualTo(maxArchiveBytes));
    });

    test('refuses a declared length past the budget before reading', () async {
      server.harness.on('https://example.org/big.golpo', (r) async {
        // The head goes out with the declared length; the body never
        // follows, so only a check of the head can end the request.
        r.response
          ..contentLength = maxArchiveBytes + 1
          ..add([0]);
        await r.response.flush();
        await r.response.done;
      });

      await expectLater(
        fetcher.fetchBytes('https://example.org/big.golpo'),
        throwsA(_refused(PackageFetchFailure.tooLarge)),
      );
    });

    test('accepts a body of exactly the budget', () async {
      server.serveOversized('https://example.org/full.golpo', maxArchiveBytes);

      final bytes = await fetcher.fetchBytes('https://example.org/full.golpo');

      expect(bytes, hasLength(maxArchiveBytes));
    });
  });

  group('other answers', () {
    test('404 is "not found"', () async {
      await expectLater(
        fetcher.fetchBytes('https://example.org/missing.golpo'),
        throwsA(_refused(PackageFetchFailure.notFound)),
      );
    });

    test('500 is "unavailable"', () async {
      server.harness.on('https://example.org/broken.golpo', (r) {
        r.response.statusCode = 500;
        return r.response.close();
      });

      await expectLater(
        fetcher.fetchBytes('https://example.org/broken.golpo'),
        throwsA(_refused(PackageFetchFailure.unavailable)),
      );
    });

    test('an unresolvable host is "unavailable"', () async {
      server.harness.resolver.answer('example.org', const []);

      await expectLater(
        fetcher.fetchBytes('https://example.org/store.golpo'),
        throwsA(_refused(PackageFetchFailure.unavailable)),
      );
    });

    test('nothing is requested until the stream is listened to', () async {
      server.servePackage('https://example.org/store.golpo', 'unsigned');

      fetcher.open('https://example.org/store.golpo');
      await Future<void>.delayed(Duration.zero);

      expect(server.harness.resolver.lookups, isEmpty);
    });
  });

  group('no secrets in errors or origins', () {
    test('errors name no path or query string', () async {
      const url = 'https://example.org/dl/p.golpo?token=s3cr3t-value';
      server.redirect(url, 'http://files.example.org/x?sig=0th3r-s3cr3t');

      final error = await fetcher
          .fetchBytes(url)
          .then<Object?>((_) => null, onError: (Object e) => e);

      final text = '$error ${(error! as PackageFetchException).userMessage}';
      expect(text, isNot(contains('s3cr3t')));
      expect(text, isNot(contains('/dl/')));
    });

    test('the source origin drops userinfo, query and fragment', () {
      final source = UrlPackageSource(
        'https://user:pw@example.org/dl/p.golpo?token=s3cr3t#frag',
        fetcher: fetcher,
      );

      expect(source.kind, InstallSourceKind.url);
      expect(source.origin, 'https://example.org/dl/p.golpo');
    });
  });

  group('through the installer', () {
    late Directory tmp;
    late LibraryDatabase db;
    late PluginInstaller installer;
    late List<InstallStage> stages;
    late List<ConsentRequest> consents;

    setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

    setUp(() async {
      tmp = Directory.systemTemp.createTempSync('golpo-package-fetch-');
      addTearDown(() => tmp.deleteSync(recursive: true));
      db = LibraryDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      for (final step in pluginLibraryFeature().steps) {
        await step.apply(_Ctx(db));
      }
      final fp = await TestSigningKey.fromLabel(firstPartyLabel);
      stages = [];
      consents = [];
      installer = PluginInstaller(
        db: db,
        trustStore: TrustStore(
          db,
          firstParty: FirstPartyKeys.of([fp.key], productBuild: false),
        ),
        root: tmp,
        storeSafe: false,
        onStage: (stage) async => stages.add(stage),
      );
    });

    Future<InstallOutcome> install(String url) => installer.install(
      UrlPackageSource(url, fetcher: fetcher),
      consent: (request) async {
        consents.add(request);
        return ConsentDecision.decline;
      },
    );

    test(
      'validates a redirected package and asks consent for the link',
      () async {
        server.servePackage(_asset, 'unsigned-minimal');
        final first = server.redirectChain('https://example.org/dl', 2, _asset);

        final outcome = await install(first);

        expect(outcome, isA<InstallCancelled>());
        expect(
          stages,
          containsAllInOrder([
            InstallStage.staging,
            InstallStage.validating,
            InstallStage.consent,
          ]),
        );
        expect(consents.single.sourceKind, InstallSourceKind.url);
        expect(consents.single.sourceOrigin, first);
      },
      skip: golpoStoreSafe ? 'link installs are compiled out' : false,
    );

    test('maps a refused download to its message, leaving nothing', () async {
      final before = await InstallState.capture(tmp, db);
      server.redirect(
        'https://example.org/dl/store.golpo',
        'http://files.example.org/store.golpo',
      );

      final outcome = await install('https://example.org/dl/store.golpo');

      expect(
        outcome,
        isA<PackageDownloadRefused>()
            .having((o) => o.failure, 'failure', PackageFetchFailure.insecure)
            .having(
              (o) => o.userMessage,
              'userMessage',
              'Plugins can only be downloaded over a secure connection',
            ),
      );
      expect(stages, isNot(contains(InstallStage.validating)));
      expect(consents, isEmpty);
      await expectNoResidue(tmp, db, before);
    }, skip: golpoStoreSafe ? 'link installs are compiled out' : false);

    test(
      'an oversized download is package.too-large, never validated',
      () async {
        final before = await InstallState.capture(tmp, db);
        server.serveEndless('https://example.org/big.golpo');

        final outcome = await install('https://example.org/big.golpo');

        expect(
          outcome,
          isA<PackageInvalid>().having(
            (o) => o.error.code,
            'code',
            PackageErrorCode.packageTooLarge,
          ),
        );
        expect(stages, [InstallStage.staging]);
        await expectNoResidue(tmp, db, before);
      },
      skip: golpoStoreSafe ? 'link installs are compiled out' : false,
    );
  });
}
