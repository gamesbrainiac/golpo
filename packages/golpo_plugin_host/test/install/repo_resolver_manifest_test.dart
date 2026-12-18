// Tests for the repository resolver's asset precedence (task 5.24 of
// add-plugin-runtime; design D15): a `.golpo` asset first, then
// `manifest.json` plus its bundle, against the recorded API documents under
// test/fixtures/github/ for both forms, one form and a missing bundle. The
// install runs through the real installer and the loopback fake release
// server; no real network.
import 'dart:io';

import 'package:golpo_core/golpo_core.dart' show PackageErrorCode;
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/fake_release_server.dart';
import '../support/link_update_rig.dart';

const _api = 'https://$fakeApiHost/repos/acme/store-plugin/releases/latest';
const _assets = 'https://$fakeAssetHost/acme/store-plugin/v1.3.0';
const _manifestAsset = '$_assets/manifest.json';

List<int> _fixture(String name) {
  for (final base in [
    'test/fixtures/github',
    'packages/golpo_plugin_host/test/fixtures/github',
  ]) {
    final file = File('$base/$name');
    if (file.existsSync()) return file.readAsBytesSync();
  }
  throw StateError('fixture $name not found');
}

final _acme = RepositoryAddress.tryParse(
  'https://github.com/acme/store-plugin',
)!;

void main() {
  late LinkUpdateRig rig;

  setUp(() async {
    rig = await LinkUpdateRig.start();
    addTearDown(rig.close);
  });

  Future<RepositoryRelease> lookup(String fixture) async {
    rig.server.serve(_api, _fixture(fixture));
    return rig.server.resolver().latestRelease(_acme);
  }

  List<String> requested() => [
    for (final r in rig.server.requests) 'https://${r.host}${r.path}',
  ];

  group('a release with manifest.json and the bundle only', () {
    test('is an unpacked release whose only asset is the manifest', () async {
      final release = await lookup('latest-release-manifest.json');

      expect(release.unpacked, isTrue);
      expect(release.version, '1.3.0');
      expect([for (final a in release.assets) a.name], ['manifest.json']);
      expect(release.onlyAsset?.url, _manifestAsset);
    });

    test('installs through the manifest path, naming the repository', () async {
      final release = await lookup('latest-release-manifest.json');
      await rig.serveManifestFiles(_manifestAsset);
      final consents = RecordedConsent();

      final outcome = await rig.updater.installer.install(
        release.source(release.onlyAsset!, rig.server.fetcher()),
        consent: consents.accept,
      );

      expect(outcome, isA<Installed>());
      final request = consents.requests.single;
      expect(request.sourceKind, InstallSourceKind.repo);
      expect(request.sourceOrigin, 'https://github.com/acme/store-plugin');
      expect(request.trust, TrustLevel.unverified);
      expect(request.disclosesUpdateChecks, isTrue);
      expect(requested(), contains('$_assets/plugin.js'));
      final record = await rig.current();
      expect(record.sourceKind, InstallSourceKind.repo);
      expect(record.sourceValue, 'https://github.com/acme/store-plugin');
      expect(record.sourceUnpacked, isTrue);
      expect(record.updateSource?.kind, InstallSourceKind.repo);
    });
  });

  group('a release with both forms', () {
    test('uses the .golpo asset and never asks for the manifest', () async {
      final release = await lookup('latest-release-both.json');
      rig.server.servePackage(
        '$_assets/store-plugin.golpo',
        'unsigned-minimal',
      );
      final consents = RecordedConsent();

      final outcome = await rig.updater.installer.install(
        release.source(release.onlyAsset!, rig.server.fetcher()),
        consent: consents.decline,
      );

      expect(release.unpacked, isFalse);
      expect([for (final a in release.assets) a.name], ['store-plugin.golpo']);
      expect(outcome, isA<InstallCancelled>());
      expect(consents.requests.single.sourceKind, InstallSourceKind.repo);
      final urls = requested();
      expect(urls, contains('$_assets/store-plugin.golpo'));
      expect(urls.where((u) => u.endsWith('manifest.json')), isEmpty);
      expect(urls.where((u) => u.endsWith('plugin.js')), isEmpty);
    });
  });

  group('a release with manifest.json but not its bundle', () {
    test('is refused with the plain "plugin file not found" message', () async {
      final release = await lookup('latest-release-manifest-no-bundle.json');
      rig.server.serveManifest(_manifestAsset, serveBundle: false);
      final consents = RecordedConsent();

      final outcome = await rig.updater.installer.install(
        release.source(release.onlyAsset!, rig.server.fetcher()),
        consent: consents.accept,
      );

      expect(release.unpacked, isTrue);
      expect(outcome, isA<PackageInvalid>());
      expect(
        (outcome as PackageInvalid).error.code,
        PackageErrorCode.packageBundleMissing,
      );
      expect(
        outcome.userMessage,
        'The plugin file named in this manifest was not found next to it',
      );
      expect(consents.requests, isEmpty);
      expect(await rig.installed.all(), isEmpty);
      expect(rig.scratch.listSync(recursive: true).whereType<File>(), isEmpty);
    });
  });

  group('a release with neither form', () {
    test('is still "no package"', () async {
      rig.server.serve(_api, _fixture('latest-release-no-package.json'));

      expect(
        rig.server.resolver().latestRelease(_acme),
        throwsA(
          isA<RepositoryLookupException>().having(
            (e) => e.failure,
            'failure',
            RepositoryLookupFailure.noPackage,
          ),
        ),
      );
    });
  });
}
