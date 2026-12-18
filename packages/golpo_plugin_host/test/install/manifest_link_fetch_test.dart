// Tests for manifest-link installs (task 5.23 of add-plugin-runtime; design
// D14, D15): the manifest is fetched through the package fetcher, the
// bundle is resolved beside it, one budget covers both, and the files go
// through the unpacked-source adapter into the installer's one code path.
// Against the loopback fake release server only.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:plugin_fixtures/generator.dart' show firstPartyLabel;
import 'package:test/test.dart';

import '../support/fake_release_server.dart';
import '../support/install_residue.dart';
import '../support/package_archive.dart' show bundleSource, manifestBytes;
import '../support/package_signer.dart';

const _link = 'https://$fakeAssetHost/acme/store-plugin/manifest.json';
const _bundleUrl = 'https://$fakeAssetHost/acme/store-plugin/plugin.js';
const _signatureUrl = 'https://$fakeAssetHost/acme/store-plugin/signature';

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

Matcher _invalid(PackageErrorCode code) =>
    isA<PackageInvalid>().having((o) => o.error.code, 'code', code);

Matcher _refused(PackageFetchFailure failure) =>
    isA<PackageDownloadRefused>().having((o) => o.failure, 'failure', failure);

void main() {
  late FakeReleaseServer server;
  late Directory tmp;
  late LibraryDatabase db;
  late PluginInstaller installer;
  late List<InstallStage> stages;
  late List<ConsentRequest> consents;
  late InstallState before;

  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  setUp(() async {
    server = await FakeReleaseServer.start();
    addTearDown(server.close);
    tmp = Directory.systemTemp.createTempSync('golpo-manifest-link-');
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
    before = await InstallState.capture(tmp, db);
  });

  Future<InstallOutcome> install(String url) => installer.install(
    ManifestLinkSource(url, fetcher: server.fetcher()),
    consent: (request) async {
      consents.add(request);
      return ConsentDecision.decline;
    },
  );

  List<String> urls() => [
    for (final r in server.requests) 'https://${r.host}${r.path}',
  ];

  group('a manifest link', () {
    test('stages manifest and bundle and asks consent for the link', () async {
      server.serveManifest(_link);

      final outcome = await install(_link);

      expect(outcome, isA<InstallCancelled>());
      expect(
        stages,
        containsAllInOrder([
          InstallStage.staging,
          InstallStage.validating,
          InstallStage.trust,
          InstallStage.consent,
        ]),
      );
      final request = consents.single;
      expect(request.sourceKind, InstallSourceKind.url);
      expect(request.sourceOrigin, _link);
      expect(request.trust, TrustLevel.unverified);
      expect(urls(), [_link, _bundleUrl, _signatureUrl]);
      await expectNoResidue(tmp, db, before);
    });

    test('records the link without its query string as the origin', () {
      final source = ManifestLinkSource(
        'https://user:pw@$fakeAssetHost/a/manifest.json?token=s3cr3t#f',
        fetcher: server.fetcher(),
      );

      expect(source.kind, InstallSourceKind.url);
      expect(source.origin, 'https://$fakeAssetHost/a/manifest.json');
    });

    test('a bundle that differs from the manifest hash is damaged', () async {
      server.serveManifest(_link, bundleBody: utf8.encode('// swapped\n'));

      final outcome = await install(_link);

      expect(outcome, _invalid(PackageErrorCode.packageHashMismatch));
      expect((outcome as InstallRefused).userMessage, damagedPackageMessage);
      expect(consents, isEmpty);
      await expectNoResidue(tmp, db, before);
    });
  });

  group('one code path after staging', () {
    test('an API version the host does not support is refused', () async {
      server
        ..serve(_link, manifestBytes(overrides: {'apiVersion': '99.0'}))
        ..serve(_bundleUrl, utf8.encode(bundleSource));

      final outcome = await install(_link);

      expect(
        outcome,
        isA<ApiIncompatibleRefused>().having(
          (o) => o.error.code,
          'code',
          PackageErrorCode.packageApiTooNew,
        ),
      );
      expect(consents, isEmpty);
      await expectNoResidue(tmp, db, before);
    });
  });

  group('redirects', () {
    test('follows redirects for the manifest and resolves the bundle beside '
        'the link', () async {
      const target = 'https://cdn.example.net/blobs/abc';
      server
        ..serve(target, manifestBytes())
        ..serve(_bundleUrl, utf8.encode(bundleSource));
      final first = server.redirectChain(
        'https://$fakeAssetHost/acme/store-plugin',
        2,
        target,
      );
      // The chain starts at .../hop1; the link must name a manifest file,
      // so the first hop is the manifest link itself.
      server.redirect(_link, first);

      final outcome = await install(_link);

      expect(outcome, isA<InstallCancelled>());
      expect(consents.single.sourceOrigin, _link);
      expect(urls(), contains(_bundleUrl));
      expect(server.harness.requestsTo('cdn.example.net'), hasLength(1));
    });

    test('refuses a manifest behind more than 5 redirects', () async {
      server.serve('https://cdn.example.net/m.json', manifestBytes());
      final first = server.redirectChain(
        'https://$fakeAssetHost/r',
        6,
        'https://cdn.example.net/m.json',
      );
      server.redirect(_link, first);

      final outcome = await install(_link);

      expect(outcome, _refused(PackageFetchFailure.redirectNotFollowed));
      expect(server.harness.requestsTo('cdn.example.net'), isEmpty);
      expect(urls(), isNot(contains(_bundleUrl)));
      await expectNoResidue(tmp, db, before);
    });

    test('refuses a bundle redirected to plain http', () async {
      server
        ..serve(_link, manifestBytes())
        ..redirect(_bundleUrl, 'http://cdn.example.net/plugin.js');

      final outcome = await install(_link);

      expect(outcome, _refused(PackageFetchFailure.insecure));
      expect(server.harness.requestsTo('cdn.example.net'), isEmpty);
      await expectNoResidue(tmp, db, before);
    });

    test('refuses a bundle redirected to a private address', () async {
      server
        ..serve(_link, manifestBytes())
        ..redirect(_bundleUrl, 'https://192.168.1.10/plugin.js');

      final outcome = await install(_link);

      expect(outcome, _refused(PackageFetchFailure.privateAddress));
      await expectNoResidue(tmp, db, before);
    });

    test('refuses an http manifest link without a request', () async {
      final outcome = await install(
        'http://$fakeAssetHost/acme/store-plugin/manifest.json',
      );

      expect(outcome, _refused(PackageFetchFailure.insecure));
      expect(server.requests, isEmpty);
    });
  });

  group('bundle beside the manifest', () {
    test('a missing bundle is a plain refusal', () async {
      server.serveManifest(_link, serveBundle: false);

      final outcome = await install(_link);

      expect(outcome, _invalid(PackageErrorCode.packageBundleMissing));
      expect(
        (outcome as InstallRefused).userMessage,
        'The plugin file named in this manifest was not found next to it',
      );
      expect(stages, [InstallStage.staging]);
      expect(consents, isEmpty);
      await expectNoResidue(tmp, db, before);
    });

    test('a bundle on another host is refused without contacting it', () async {
      server.serveManifest(
        _link,
        bundleName: 'https://files.example.com/acme/plugin.js',
      );

      final outcome = await install(_link);

      expect(outcome, _invalid(PackageErrorCode.packageBundleOtherHost));
      expect(
        (outcome as InstallRefused).userMessage,
        'The plugin file must be hosted next to its manifest',
      );
      expect(
        server.harness.resolver.lookups,
        isNot(contains('files.example.com')),
      );
      expect(server.harness.requestsTo('files.example.com'), isEmpty);
      expect(urls(), [_link]);
      await expectNoResidue(tmp, db, before);
    });

    test('an archive without its bundle keeps the archive wording', () {
      final archive = PackageInvalid(const [
        PackageError(PackageErrorCode.packageBundleMissing),
      ]);

      expect(
        archive.userMessage,
        PackageErrorCode.packageBundleMissing.userMessage,
      );
    });
  });

  group('one shared budget', () {
    test('an endless manifest stops at the manifest limit', () async {
      server.serveEndless(_link);

      final outcome = await install(_link);

      expect(outcome, _invalid(PackageErrorCode.packageTooLarge));
      expect(urls(), [_link]);
      await expectNoResidue(tmp, db, before);
    });

    test('an endless bundle stops at the package budget', () async {
      server
        ..serve(_link, manifestBytes())
        ..serveEndless(_bundleUrl);

      final outcome = await install(_link);

      expect(outcome, _invalid(PackageErrorCode.packageTooLarge));
      expect(stages, [InstallStage.staging]);
      await expectNoResidue(tmp, db, before);
    });

    test('manifest and bundle together may not pass the budget', () async {
      final manifest = manifestBytes();
      // Alone the bundle fits the budget; with the manifest it is one byte
      // over.
      final size = maxPackageBytes - manifest.length + 1;
      server
        ..serve(_link, manifest)
        ..serveOversized(_bundleUrl, size);

      final outcome = await install(_link);

      expect(outcome, _invalid(PackageErrorCode.packageTooLarge));
      await expectNoResidue(tmp, db, before);
    });

    test(
      'a declared length past what is left is refused before reading',
      () async {
        server
          ..serve(_link, manifestBytes())
          ..harness.on(_bundleUrl, (r) async {
            r.response
              ..contentLength = maxPackageBytes
              ..add([0]);
            await r.response.flush();
            await r.response.done;
          });

        final outcome = await install(_link);

        expect(outcome, _invalid(PackageErrorCode.packageTooLarge));
        await expectNoResidue(tmp, db, before);
      },
    );

    test('each request may read only what is left of the budget', () async {
      final manifest = manifestBytes();
      server
        ..serve(_link, manifest)
        ..serveEndless(_bundleUrl);
      final files = PackageLinkFileFetcher(server.fetcher());

      final first = await files.fetch(Uri.parse(_link));
      await (first as FetchedFile).body.drain<void>();
      final second = await files.fetch(Uri.parse(_bundleUrl));
      Object? error;
      try {
        await (second as FetchedFile).body.drain<void>();
      } on PackageFetchException catch (e) {
        error = e;
      }

      expect(error, isA<PackageFetchException>());
      expect(files.lastRefusal?.failure, PackageFetchFailure.tooLarge);
      expect(files.received, lessThanOrEqualTo(maxPackageBytes));
    });
  });

  group('no secrets in errors', () {
    test('a refusal names no path or query string', () async {
      const link =
          'https://$fakeAssetHost/acme/store-plugin/manifest.json?token=s3cr3t';
      server.serve(_link, manifestBytes());
      server.redirect(_bundleUrl, 'http://cdn.example.net/x?sig=0th3r-s3cr3t');

      final outcome = await install(link);

      expect(outcome, _refused(PackageFetchFailure.insecure));
      final text = '$outcome ${(outcome as InstallRefused).userMessage}';
      expect(text, isNot(contains('s3cr3t')));
      expect(text, isNot(contains('/acme/')));
    });
  });
}
