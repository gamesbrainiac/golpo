// Tests for update checks of plugins installed from a link (task 5.18 of
// add-plugin-runtime; design D14). A fake clock, a fake connectivity and the
// loopback fake release server stand in for time and network; every key is a
// TEST ONLY fixture key.
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/fake_release_server.dart';
import '../support/link_update_rig.dart';
import '../support/package_signer.dart';

const _link = 'https://cdn.example.org/plugins/latest/store.golpo';

void main() {
  late LinkUpdateRig rig;

  setUp(() async {
    rig = await LinkUpdateRig.start();
  });
  tearDown(() async => rig.close());

  int requestsTo(String host) => rig.server.harness.requestsTo(host).length;

  Future<UpdateCheckResult> check([
    UpdateCheckTrigger trigger = UpdateCheckTrigger.scheduled,
  ]) => rig.checker.check(linkPluginId, trigger: trigger);

  Future<void> offer(
    String version, {
    TestSigningKey? signer,
    List<String> network = const ['librivox.org'],
    String? etag,
  }) async => rig.serveRelease(
    linkRepositoryAddress,
    version,
    await rig.package(signer, version: version, network: network),
    etag: etag,
  );

  group('repository source', () {
    test('a newer release is reported with its version and permission diff, '
        'and nothing is installed', () async {
      final plugin = await rig.installFromRepository(linkRepositoryAddress);
      expect(plugin.sourceKind, InstallSourceKind.repo);
      expect(plugin.sourceValue, linkRepositoryAddress);
      await offer('1.3.0', network: ['librivox.org', 'analytics.example.com']);

      final result = await check();

      expect(result, isA<UpdateAvailable>());
      final update = result as UpdateAvailable;
      expect(update.installedVersion, '1.2.0');
      expect(update.availableVersion, '1.3.0');
      expect(update.diff.addedNetworkDomains, ['analytics.example.com']);
      expect(update.diff.requiresConsent, isTrue);
      expect(update.fullConsent, isTrue, reason: 'unsigned plugin');
      expect(update.source.value, linkRepositoryAddress);
      // Never installed: same row, same directory, no new directory.
      expect((await rig.current()).version, '1.2.0');
      final layout = rig.updater.installer.layout;
      expect(layout.versionDir(linkPluginId, '1.2.0').existsSync(), isTrue);
      expect(layout.versionDir(linkPluginId, '1.3.0').existsSync(), isFalse);
    });

    test('the same version, an older release and a rebuilt release are up '
        'to date', () async {
      await rig.installFromRepository(linkRepositoryAddress);
      await offer('1.2.0');
      expect(await check(), isA<UpToDate>());
      rig.clock.advance(const Duration(days: 2));
      await offer('1.1.0');
      expect(await check(), isA<UpToDate>());
      rig.clock.advance(const Duration(days: 2));
      await offer('1.2.0+build.7');
      expect(await check(), isA<UpToDate>());
    });

    test('a signed plugin gets a diff-free update to confirm with one tap, '
        'a pre-release counts as newer', () async {
      await rig.installFromRepository(
        linkRepositoryAddress,
        signer: rig.publisher,
      );
      await offer('1.3.0-beta.1', signer: rig.publisher);
      final result = await check() as UpdateAvailable;
      expect(result.availableVersion, '1.3.0-beta.1');
      expect(result.diff.requiresConsent, isFalse);
      expect(result.fullConsent, isFalse);
    });

    test('a release signed by another key is refused with the update '
        'path text and nothing is offered', () async {
      await rig.installFromRepository(
        linkRepositoryAddress,
        signer: rig.publisher,
      );
      await offer('1.3.0', signer: rig.other);
      final result = await check() as CheckFailed;
      expect(result.failure, UpdateCheckFailure.refused);
      expect(result.userMessage, 'This update is from a different publisher');
      expect(result.quiet, isFalse);
    });

    test('an unsigned release of a signed plugin is refused', () async {
      await rig.installFromRepository(
        linkRepositoryAddress,
        signer: rig.publisher,
      );
      await offer('1.3.0');
      final result = await check() as CheckFailed;
      expect(
        result.userMessage,
        "This update is not signed by the plugin's publisher",
      );
    });

    test('Update re-reads the source, shows only the permission change, '
        'keeps the old version until approved and then applies it', () async {
      await rig.installFromRepository(linkRepositoryAddress);
      await offer('1.3.0', network: ['librivox.org', 'analytics.example.com']);
      expect(await check(), isA<UpdateAvailable>());

      final declined = RecordedConsent();
      final outcome = await rig.checker.applyUpdate(
        linkPluginId,
        consent: declined.decline,
      );
      expect(outcome, isA<InstallCancelled>());
      expect(declined.requests, hasLength(1));
      expect(declined.requests.single.update!.diff.addedNetworkDomains, [
        'analytics.example.com',
      ]);
      expect((await rig.current()).version, '1.2.0');

      final accepted = RecordedConsent();
      final applied = await rig.checker.applyUpdate(
        linkPluginId,
        consent: accepted.accept,
      );
      expect(applied, isA<Updated>());
      expect((await rig.current()).version, '1.3.0');
      expect((await rig.current()).sourceKind, InstallSourceKind.repo);
    });

    test('Update of a plugin signed by another key is refused and the '
        'installed version is unchanged', () async {
      await rig.installFromRepository(
        linkRepositoryAddress,
        signer: rig.publisher,
      );
      await offer('1.3.0', signer: rig.other);
      final consent = RecordedConsent();
      final outcome = await rig.checker.applyUpdate(
        linkPluginId,
        consent: consent.accept,
      );
      expect(outcome, isA<UpdateRefused>());
      expect(
        (outcome as UpdateRefused).userMessage,
        'This update is from a different publisher',
      );
      expect(consent.requests, isEmpty);
      expect((await rig.current()).version, '1.2.0');
    });

    test('a release with several packages cannot be decided', () async {
      await rig.installFromRepository(linkRepositoryAddress);
      rig.server.serveLatestRelease(
        'acme',
        'store-plugin',
        tag: 'v1.3.0',
        assets: const ['a.golpo', 'b.golpo'],
      );
      final result = await check() as CheckFailed;
      expect(result.failure, UpdateCheckFailure.severalPackages);
    });

    test('rate limiting and server errors are quiet; a missing release is '
        'not', () async {
      await rig.installFromRepository(linkRepositoryAddress);
      rig.server.failApi('acme', 'store-plugin', 429);
      var result = await check() as CheckFailed;
      expect(result.failure, UpdateCheckFailure.unavailable);
      expect(result.quiet, isTrue);

      rig.server.failApi('acme', 'store-plugin', 500);
      result = await check(UpdateCheckTrigger.byHand) as CheckFailed;
      expect(result.quiet, isTrue);

      rig.server.failApi('acme', 'store-plugin', 403);
      result = await check(UpdateCheckTrigger.byHand) as CheckFailed;
      expect(result.quiet, isTrue);

      rig.server.failApi('acme', 'store-plugin', 404);
      result = await check(UpdateCheckTrigger.byHand) as CheckFailed;
      expect(result.failure, UpdateCheckFailure.noPackage);
      expect(result.quiet, isFalse);
    });

    test('no token, cookie or account is sent', () async {
      await rig.installFromRepository(linkRepositoryAddress);
      await offer('1.3.0');
      await check();
      for (final request in rig.server.requests) {
        expect(request.header('authorization'), isNull);
        expect(request.header('cookie'), isNull);
      }
    });
  });

  group('throttle and Wi-Fi rule', () {
    setUp(() async {
      await rig.installFromRepository(linkRepositoryAddress);
      await offer('1.3.0');
    });

    test('a scheduled check runs once a day, by the clock', () async {
      expect(await check(), isA<UpdateAvailable>());
      final asked = requestsTo(fakeApiHost);

      rig.clock.advance(const Duration(hours: 23, minutes: 59));
      var result = await check();
      expect(result, isA<CheckSkipped>());
      expect((result as CheckSkipped).reason, UpdateCheckSkip.checkedRecently);
      expect(requestsTo(fakeApiHost), asked);

      rig.clock.advance(const Duration(minutes: 1));
      expect(await check(), isA<UpdateAvailable>());
      expect(requestsTo(fakeApiHost), asked + 1);

      // A clock set back does not lock the plugin out.
      rig.clock.advance(const Duration(days: -3));
      result = await check();
      expect(result, isA<UpdateAvailable>());
    });

    test('the throttle survives a restart', () async {
      await check();
      final asked = requestsTo(fakeApiHost);
      rig.restart();
      final result = await check() as CheckSkipped;
      expect(result.reason, UpdateCheckSkip.checkedRecently);
      expect(requestsTo(fakeApiHost), asked);
    });

    test('a check by hand ignores the throttle and the Wi-Fi rule', () async {
      await check();
      rig.network.wifi = false;
      expect(await check(UpdateCheckTrigger.byHand), isA<UpdateAvailable>());
    });

    test(
      'a scheduled check waits for Wi-Fi and does not use up the day',
      () async {
        rig.network.wifi = false;
        final asked = requestsTo(fakeApiHost);
        final result = await check() as CheckSkipped;
        expect(result.reason, UpdateCheckSkip.notOnWifi);
        expect(requestsTo(fakeApiHost), asked);
        rig.network.wifi = true;
        expect(await check(), isA<UpdateAvailable>());
      },
    );

    test('a failed request still counts as the day\'s check', () async {
      rig.server.failApi('acme', 'store-plugin', 500);
      await check();
      final asked = requestsTo(fakeApiHost);
      expect(await check(), isA<CheckSkipped>());
      expect(requestsTo(fakeApiHost), asked);
    });
  });

  group('conditional requests', () {
    test(
      'a repository answer of 304 means up to date without downloading',
      () async {
        await rig.installFromRepository(linkRepositoryAddress, etag: '"r1"');
        expect(await check(), isA<UpToDate>());
        final assets = requestsTo(fakeAssetHost);

        rig.clock.advance(const Duration(days: 1));
        final result = await check() as UpToDate;
        expect(result.notModified, isTrue);
        final sent = rig.server.requests
            .where((r) => r.host == fakeApiHost)
            .last;
        expect(sent.header('if-none-match'), '"r1"');
        expect(requestsTo(fakeAssetHost), assets);
      },
    );

    test('a changed repository release is downloaded and compared', () async {
      await rig.installFromRepository(linkRepositoryAddress, etag: '"r1"');
      await check();
      rig.clock.advance(const Duration(days: 1));
      await offer('1.3.0', etag: '"r2"');
      expect(await check(), isA<UpdateAvailable>());
    });

    test(
      'an update found is found again: validators are not kept for it',
      () async {
        await rig.installFromRepository(linkRepositoryAddress, etag: '"r1"');
        await check();
        rig.clock.advance(const Duration(days: 1));
        await offer('1.3.0', etag: '"r2"');
        expect(await check(), isA<UpdateAvailable>());
        rig.clock.advance(const Duration(days: 1));
        expect(await check(), isA<UpdateAvailable>());
        final sent = rig.server.requests
            .where((r) => r.host == fakeApiHost)
            .last;
        expect(sent.header('if-none-match'), isNull);
      },
    );

    test('validators of an older installed version are not sent', () async {
      await rig.installFromRepository(linkRepositoryAddress, etag: '"r1"');
      await check();
      // The plugin is updated by hand to 1.3.0.
      await offer('1.3.0', etag: '"r2"');
      rig.clock.advance(const Duration(days: 1));
      await rig.checker.applyUpdate(
        linkPluginId,
        consent: RecordedConsent().accept,
      );
      expect((await rig.current()).version, '1.3.0');
      rig.clock.advance(const Duration(days: 1));
      expect(await check(), isA<UpToDate>());
      final sent = rig.server.requests.where((r) => r.host == fakeApiHost).last;
      expect(sent.header('if-none-match'), isNull);
    });

    test('a link uses If-None-Match and If-Modified-Since and finds a newer '
        'package behind the same link', () async {
      final plugin = await rig.installFromLink(
        _link,
        etag: '"v1"',
        lastModified: 'Wed, 16 Dec 2026 10:00:00 GMT',
      );
      expect(plugin.sourceKind, InstallSourceKind.url);
      expect(await check(), isA<UpToDate>());

      rig.clock.advance(const Duration(days: 1));
      final same = await check() as UpToDate;
      expect(same.notModified, isTrue);
      final sent = rig.server.requests.where((r) => r.path.endsWith('.golpo'));
      expect(sent.last.header('if-none-match'), '"v1"');
      expect(
        sent.last.header('if-modified-since'),
        'Wed, 16 Dec 2026 10:00:00 GMT',
      );

      rig.server.serveConditional(
        _link,
        await rig.package(null, version: '1.4.0'),
        etag: '"v2"',
      );
      rig.clock.advance(const Duration(days: 1));
      final result = await check() as UpdateAvailable;
      expect(result.availableVersion, '1.4.0');
      expect((await rig.current()).version, '1.2.0');
    });

    test('a link that offers nothing newer is up to date', () async {
      await rig.installFromLink(_link);
      expect(await check(), isA<UpToDate>());
    });

    test(
      'a link that is gone is reported without alarm for server errors',
      () async {
        await rig.installFromLink(_link);
        rig.server.harness.on(_link, (r) {
          r.response.statusCode = 503;
          return r.response.close();
        });
        final result = await check() as CheckFailed;
        expect(result.quiet, isTrue);
      },
    );
  });

  group('off switches and plugins without a source', () {
    setUp(() async {
      await rig.installFromRepository(linkRepositoryAddress);
      await offer('1.3.0');
    });

    test('the per-plugin flag stops every request, by hand too', () async {
      await rig.installed.setUpdateChecks(linkPluginId, enabled: false);
      final before = rig.server.requests.length;
      for (final trigger in UpdateCheckTrigger.values) {
        final result = await check(trigger) as CheckSkipped;
        expect(result.reason, UpdateCheckSkip.checksTurnedOff);
      }
      await rig.checker.checkAll();
      expect(rig.server.requests.length, before);
    });

    test('the global switch stops every request', () async {
      rig.checksEnabled = false;
      final before = rig.server.requests.length;
      final result = await check(UpdateCheckTrigger.byHand) as CheckSkipped;
      expect(result.reason, UpdateCheckSkip.checksTurnedOff);
      expect(rig.server.requests.length, before);
      rig.checksEnabled = true;
      expect(await check(), isA<UpdateAvailable>());
    });

    test(
      'a plugin installed from a file has no source and is not asked',
      () async {
        final fileRig = await LinkUpdateRig.start();
        addTearDown(fileRig.close);
        final outcome = await fileRig.updater.installer.install(
          PackageBytesSource(await fileRig.package(null), name: 'store.golpo'),
          consent: (_) async => ConsentDecision.accept,
        );
        expect(outcome, isA<Installed>());
        final before = fileRig.server.requests.length;
        final result =
            await fileRig.checker.check(linkPluginId) as CheckSkipped;
        expect(result.reason, UpdateCheckSkip.noUpdateSource);
        expect(fileRig.server.requests.length, before);
        expect(fileRig.network.asked, 0);
      },
    );

    test('an unknown plugin is skipped', () async {
      final result =
          await rig.checker.check('org.example.nope') as CheckSkipped;
      expect(result.reason, UpdateCheckSkip.notInstalled);
    });

    test('checkAll reports one result per installed plugin', () async {
      final results = await rig.checker.checkAll();
      expect(results.single, isA<UpdateAvailable>());
    });
  });
}
