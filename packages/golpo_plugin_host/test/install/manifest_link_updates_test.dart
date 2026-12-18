// Tests for updates of plugins installed from the unpacked form (task 5.24 of
// add-plugin-runtime; design D14, D15): a manifest-link plugin, and a
// repository plugin whose release has `manifest.json` and a bundle, are
// checked and updated through the manifest path instead of being fetched as
// archives. Real update checker, update path and installer against the
// loopback fake release server; no real network.
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/fake_release_server.dart';
import '../support/link_update_rig.dart';

const _link = 'https://$fakeAssetHost/acme/manifest-plugin/manifest.json';
const _repo = linkRepositoryAddress;

void main() {
  late LinkUpdateRig rig;

  setUp(() async {
    rig = await LinkUpdateRig.start();
    addTearDown(rig.close);
  });

  Future<UpdateCheckResult> check() =>
      rig.checker.check(linkPluginId, trigger: UpdateCheckTrigger.byHand);

  group('a plugin installed from a manifest link', () {
    test('records the link as its manifest update source', () async {
      final plugin = await rig.installFromManifestLink(_link);

      expect(plugin.sourceKind, InstallSourceKind.url);
      expect(plugin.sourceValue, _link);
      expect(plugin.sourceUnpacked, isTrue);
      expect(plugin.updateSource?.unpacked, isTrue);
    });

    test('a package link stays a package source', () async {
      final plugin = await rig.installFromLink(
        'https://$fakeAssetHost/acme/store-plugin/latest.golpo',
      );

      expect(plugin.sourceUnpacked, isFalse);
      expect(plugin.updateSource?.unpacked, isFalse);
    });

    test('is up to date while the manifest has the same version', () async {
      await rig.installFromManifestLink(_link);

      expect(await check(), isA<UpToDate>());
    });

    test('sees a newer manifest and applies it', () async {
      await rig.installFromManifestLink(_link);
      await rig.serveManifestFiles(_link, version: '1.3.0');

      final found = await check();
      expect(found, isA<UpdateAvailable>());
      expect((found as UpdateAvailable).availableVersion, '1.3.0');
      expect(found.source.unpacked, isTrue);
      expect((await rig.current()).version, '1.2.0');

      final consents = RecordedConsent();
      final outcome = await rig.checker.applyUpdate(
        linkPluginId,
        consent: consents.accept,
      );

      expect(outcome, isA<Updated>());
      final record = await rig.current();
      expect(record.version, '1.3.0');
      expect(record.sourceKind, InstallSourceKind.url);
      expect(record.sourceValue, _link);
      expect(record.sourceUnpacked, isTrue);
      // An unsigned plugin's update asks the full unverified consent again.
      expect(consents.requests, hasLength(1));
      expect(await check(), isA<UpToDate>());
    });

    test('an update that cannot be fetched fails safe', () async {
      await rig.installFromManifestLink(_link);
      rig.server.harness.routes.remove(
        '$fakeAssetHost${Uri.parse(_link).path}',
      );

      final found = await check();

      expect(found, isA<CheckFailed>());
      expect((await rig.current()).version, '1.2.0');
    });
  });

  group('a plugin installed from a repository release with manifest.json', () {
    test('keeps the repository address as its update source', () async {
      final plugin = await rig.installFromManifestRelease(_repo);

      expect(plugin.sourceKind, InstallSourceKind.repo);
      expect(plugin.sourceValue, _repo);
      expect(plugin.sourceUnpacked, isTrue);
    });

    test('sees a newer release and applies it', () async {
      await rig.installFromManifestRelease(_repo);
      expect(await check(), isA<UpToDate>());
      await rig.serveManifestRelease(_repo, '1.3.0');

      final found = await check();
      expect(found, isA<UpdateAvailable>());
      expect((found as UpdateAvailable).availableVersion, '1.3.0');

      final outcome = await rig.checker.applyUpdate(
        linkPluginId,
        consent: RecordedConsent().accept,
      );

      expect(outcome, isA<Updated>());
      final record = await rig.current();
      expect(record.version, '1.3.0');
      expect(record.sourceKind, InstallSourceKind.repo);
      expect(record.sourceValue, _repo);
    });

    test(
      'follows the precedence when the release gains a .golpo asset',
      () async {
        await rig.installFromManifestRelease(_repo);
        rig.serveRelease(
          _repo,
          '1.4.0',
          await rig.package(null, version: '1.4.0'),
        );

        final found = await check();
        expect(found, isA<UpdateAvailable>());
        final outcome = await rig.checker.applyUpdate(
          linkPluginId,
          consent: RecordedConsent().accept,
        );

        expect(outcome, isA<Updated>());
        final record = await rig.current();
        expect(record.version, '1.4.0');
        expect(record.sourceUnpacked, isFalse);
      },
    );
  });
}
