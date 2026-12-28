/// Hostile tests for a hijacked update source (task 5.19 of
/// add-plugin-runtime; design D9 "Pinning and same-id installs", D14
/// "Unsigned plugins"; plugin-management spec, "Updates for plugins installed
/// from a link"; threat T10).
///
/// The attacker controls the repository (or the package link, or the host of
/// a manifest link) a plugin was installed from and publishes whatever it
/// likes as the latest release. Everything runs through the real update
/// checker, update path, installer and trust store against the loopback fake
/// release server, with TEST ONLY keys.
///
/// What must hold, for every link path (repository release, package link,
/// manifest link):
///
/// * a signed plugin is never replaced by a release signed by another key
///   (with no rotation statement, or with a forged one), by an unsigned
///   release, by an older version, or by a package of another plugin id;
/// * an update check never installs anything, and a refused update leaves
///   the installed version, its files, its pin and its data untouched;
/// * an unsigned plugin's newer release is a fresh unverified install: full
///   consent with the same-author warning and the risk tick, nothing
///   changes until the user accepts, and the data is kept only after that
///   consent (D14).
library;

import 'dart:typed_data';

import 'package:drift/drift.dart' show Variable;
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/fake_release_server.dart';
import '../support/link_update_rig.dart';
import '../support/package_signer.dart';
import '../support/zip_builder.dart';

const _repo = linkRepositoryAddress;
const _link = 'https://$fakeAssetHost/acme/store-plugin/latest.golpo';
const _manifestDir = 'https://$fakeAssetHost/acme/manifest-plugin/';
const _manifestLink = '${_manifestDir}manifest.json';

/// A rotation statement moving [pluginId]'s key from [from] to [to], signed
/// by [signedBy].
Future<Uint8List> _rotation({
  required String from,
  required String to,
  required TestSigningKey signedBy,
  String pluginId = linkPluginId,
}) async {
  final body = RotationStatement.body(
    pluginId: pluginId,
    fromKeyId: from,
    toKeyId: to,
    sequence: 1,
  );
  return RotationStatement.encode(
    body,
    await signedBy.signBytes(RotationStatement.messageToSign(body)),
  );
}

void main() {
  late LinkUpdateRig rig;

  setUp(() async {
    rig = await LinkUpdateRig.start();
    addTearDown(rig.close);
  });

  Future<void> seedData() => rig.db.customStatement(
    'INSERT INTO plugin_kv (plugin_id, key, value, size_bytes) '
    'VALUES (?, ?, ?, ?)',
    [linkPluginId, 'token', '"abc"', 10],
  );

  Future<List<String>> dataRows() async => [
    for (final r
        in await rig.db
            .customSelect(
              'SELECT * FROM plugin_kv WHERE plugin_id = ?',
              variables: [const Variable<String>(linkPluginId)],
            )
            .get())
      '${r.data}',
  ];

  /// What a refused or declined update must leave alone.
  Future<Object> snapshot() async {
    final record = await rig.current();
    final pin = await rig.trustStore.pinFor(linkPluginId);
    return [
      record.version,
      record.signerKeyId,
      record.manifestSha256,
      record.bundleSha256,
      record.trust,
      pin?.key?.keyId,
      pin?.isUnsigned,
      pin?.sequence,
      ...await dataRows(),
    ].toString();
  }

  /// The installed version is still [version] and the only directory.
  void expectOnlyVersion(String version) {
    final layout = rig.updater.installer.layout;
    expect(layout.versionDir(linkPluginId, version).existsSync(), isTrue);
    expect(layout.pluginDir(linkPluginId).listSync(), hasLength(1));
  }

  Matcher refused(UpdateRefusal reason) =>
      isA<UpdateRefused>().having((o) => o.reason, 'reason', reason);

  /// The hijacked repository's latest release carries [bytes] at
  /// [version].
  void hijackRepo(String version, Uint8List bytes) =>
      rig.serveRelease(_repo, version, bytes);

  /// A check, then a tap on Update that would accept anything shown, must
  /// both refuse with [reason] and change nothing.
  Future<void> expectRefusedEverywhere(
    UpdateRefusal reason, {
    bool checkIsUpToDate = false,
  }) async {
    final before = await snapshot();
    final version = (await rig.current()).version;
    final check = await rig.checker.check(
      linkPluginId,
      trigger: UpdateCheckTrigger.byHand,
    );
    if (checkIsUpToDate) {
      expect(check, isA<UpToDate>());
    } else {
      expect(
        check,
        isA<CheckFailed>().having(
          (c) => c.failure,
          'failure',
          UpdateCheckFailure.refused,
        ),
      );
    }
    final consents = RecordedConsent();
    final outcome = await rig.checker.applyUpdate(
      linkPluginId,
      consent: consents.accept,
    );
    expect(outcome, refused(reason));
    expect(consents.requests, isEmpty, reason: 'nothing is offered');
    expect(await snapshot(), before);
    expectOnlyVersion(version);
  }

  group('a hijacked repository of a signed plugin (T10)', () {
    setUp(() async {
      await rig.installFromRepository(_repo, signer: rig.publisher);
      await seedData();
    });

    test('a release signed by a different key is refused', () async {
      hijackRepo('1.3.0', await rig.package(rig.other, version: '1.3.0'));
      await expectRefusedEverywhere(UpdateRefusal.differentPublisher);
    });

    test('an unsigned release is refused', () async {
      hijackRepo('1.3.0', await rig.package(null, version: '1.3.0'));
      await expectRefusedEverywhere(UpdateRefusal.unsignedRelease);
    });

    test('an unsigned release with a huge version is still refused', () async {
      hijackRepo('99.0.0', await rig.package(null, version: '99.0.0'));
      await expectRefusedEverywhere(UpdateRefusal.unsignedRelease);
    });

    test('an older release signed by the publisher is a downgrade, never '
        'offered', () async {
      hijackRepo('1.1.0', await rig.package(rig.publisher, version: '1.1.0'));
      await expectRefusedEverywhere(
        UpdateRefusal.downgrade,
        checkIsUpToDate: true,
      );
    });

    test('an older unsigned release is refused', () async {
      hijackRepo('1.0.0', await rig.package(null, version: '1.0.0'));
      final outcome = await rig.checker.applyUpdate(
        linkPluginId,
        consent: RecordedConsent().accept,
      );
      expect(outcome, isA<UpdateRefused>());
      expect(outcome, isNot(isA<Updated>()));
      expectOnlyVersion('1.2.0');
    });

    test(
      'a release of another plugin id is refused and not installed',
      () async {
        hijackRepo(
          '1.3.0',
          await rig.package(
            rig.publisher,
            version: '1.3.0',
            id: 'org.example.hijack',
          ),
        );
        await expectRefusedEverywhere(UpdateRefusal.otherPlugin);
        expect(await rig.installed.byId('org.example.hijack'), isNull);
        expect(await rig.trustStore.pinFor('org.example.hijack'), isNull);
      },
    );

    test('a release carrying the id of another installed plugin replaces '
        'neither', () async {
      const otherId = 'org.example.second';
      const otherLink = 'https://$fakeAssetHost/acme/second/latest.golpo';
      rig.server.serve(
        otherLink,
        await rig.package(null, version: '1.0.0', id: otherId),
      );
      final installed = await rig.updater.installer.install(
        UrlPackageSource(otherLink, fetcher: rig.server.fetcher()),
        consent: (_) async => ConsentDecision.accept,
      );
      expect(installed, isA<Installed>());

      // Newer, unsigned like the installed second plugin, so the only thing
      // wrong with it is that it arrives as the first plugin's update.
      hijackRepo(
        '2.0.0',
        await rig.package(null, version: '2.0.0', id: otherId),
      );
      await expectRefusedEverywhere(UpdateRefusal.otherPlugin);
      expect((await rig.installed.byId(otherId))!.version, '1.0.0');
    });

    group('with a rotation statement', () {
      Future<InstallOutcome> updateWith(List<Uint8List> statements) async {
        hijackRepo('1.3.0', await rig.package(rig.other, version: '1.3.0'));
        final release = await rig.server.resolver().latestRelease(
          RepositoryAddress.tryParse(_repo)!,
        );
        return rig.updater.update(
          linkPluginId,
          WithRotationStatements(
            release.source(release.onlyAsset!, rig.server.fetcher()),
            statements,
          ),
          consent: (_) async => ConsentDecision.accept,
          trigger: UpdateTrigger.updateCheck,
        );
      }

      test('signed by the attacker key itself is refused', () async {
        final before = await snapshot();
        final outcome = await updateWith([
          await _rotation(
            from: rig.publisher.keyId,
            to: rig.other.keyId,
            signedBy: rig.other,
          ),
        ]);
        expect(outcome, refused(UpdateRefusal.differentPublisher));
        expect(await snapshot(), before);
        expectOnlyVersion('1.2.0');
      });

      test('naming another key as the old one is refused', () async {
        final outcome = await updateWith([
          await _rotation(
            from: rig.other.keyId,
            to: rig.other.keyId,
            signedBy: rig.other,
          ),
        ]);
        expect(outcome, refused(UpdateRefusal.differentPublisher));
        expectOnlyVersion('1.2.0');
      });

      test(
        'signed by the publisher for another plugin id is refused',
        () async {
          final outcome = await updateWith([
            await _rotation(
              from: rig.publisher.keyId,
              to: rig.other.keyId,
              signedBy: rig.publisher,
              pluginId: 'org.example.elsewhere',
            ),
          ]);
          expect(outcome, refused(UpdateRefusal.differentPublisher));
          expectOnlyVersion('1.2.0');
        },
      );

      test('signed by the publisher for a third key does not cover the '
          'attacker key', () async {
        final outcome = await updateWith([
          await _rotation(
            from: rig.publisher.keyId,
            to: rig.firstParty.keyId,
            signedBy: rig.publisher,
          ),
        ]);
        expect(outcome, refused(UpdateRefusal.differentPublisher));
        expectOnlyVersion('1.2.0');
      });

      test('a statement with its signature bytes changed is refused', () async {
        final good = await _rotation(
          from: rig.publisher.keyId,
          to: rig.other.keyId,
          signedBy: rig.publisher,
        );
        final tampered = Uint8List.fromList(good);
        // Flip a byte near the end, inside the signature.
        tampered[tampered.length - 10] ^= 0x01;
        final outcome = await updateWith([tampered]);
        expect(outcome, isA<InstallRefused>());
        expect(outcome, isNot(isA<Updated>()));
        expectOnlyVersion('1.2.0');
        expect(
          (await rig.trustStore.pinFor(linkPluginId))!.key!.keyId,
          rig.publisher.keyId,
        );
      });

      test('the update checker never takes statements from the release, so '
          'a link update with a new key is refused', () async {
        hijackRepo('1.3.0', await rig.package(rig.other, version: '1.3.0'));
        await expectRefusedEverywhere(UpdateRefusal.differentPublisher);
      });
    });
  });

  group('a hijacked package link of a signed plugin (T10)', () {
    setUp(() async {
      await rig.installFromLink(_link, signer: rig.publisher);
      await seedData();
    });

    test('a package signed by a different key is refused', () async {
      rig.server.serve(_link, await rig.package(rig.other, version: '1.3.0'));
      await expectRefusedEverywhere(UpdateRefusal.differentPublisher);
    });

    test('an unsigned package is refused', () async {
      rig.server.serve(_link, await rig.package(null, version: '1.3.0'));
      await expectRefusedEverywhere(UpdateRefusal.unsignedRelease);
    });

    test('an older package is a downgrade', () async {
      rig.server.serve(
        _link,
        await rig.package(rig.publisher, version: '1.0.0'),
      );
      await expectRefusedEverywhere(
        UpdateRefusal.downgrade,
        checkIsUpToDate: true,
      );
    });

    test('a package of another plugin id is refused', () async {
      rig.server.serve(
        _link,
        await rig.package(
          rig.publisher,
          version: '1.3.0',
          id: 'org.example.hijack',
        ),
      );
      await expectRefusedEverywhere(UpdateRefusal.otherPlugin);
      expect(await rig.installed.byId('org.example.hijack'), isNull);
    });
  });

  group('a hijacked manifest link of a signed plugin (T10)', () {
    /// Serves the files of [entries] beside the manifest link; a missing
    /// `signature` answers 404 (unsigned, design D9).
    void serveManifest(List<ZipEntry> entries) {
      rig.server.harness.routes.remove(
        '$fakeAssetHost${Uri.parse('${_manifestDir}signature').path}',
      );
      for (final e in entries) {
        rig.server.serve('$_manifestDir${e.name}', e.data);
      }
    }

    Future<List<ZipEntry>> entries(
      TestSigningKey? signer,
      String version, {
      String id = linkPluginId,
    }) => signedPackageEntries(
      signer,
      withIcon: false,
      overrides: {
        'id': id,
        'version': version,
        'capabilities': ['search'],
        'permissions': {
          'network': ['librivox.org'],
          'secureStorage': true,
        },
      },
    );

    ManifestLinkSource source() =>
        ManifestLinkSource(_manifestLink, fetcher: rig.server.fetcher());

    setUp(() async {
      serveManifest(await entries(rig.publisher, '1.2.0'));
      final outcome = await rig.updater.installer.install(
        source(),
        consent: (_) async => ConsentDecision.accept,
      );
      expect(outcome, isA<Installed>());
      expect((await rig.current()).signerKeyId, rig.publisher.keyId);
      await seedData();
    });

    /// The update path and a same-id install from the manifest link both
    /// refuse; the update checker's Update tap installs nothing either.
    Future<void> expectRefused(UpdateRefusal reason) async {
      final before = await snapshot();
      final consents = RecordedConsent();
      expect(
        await rig.updater.update(
          linkPluginId,
          source(),
          consent: consents.accept,
          trigger: UpdateTrigger.updateCheck,
        ),
        refused(reason),
      );
      final sameId = await rig.updater.installer.install(
        source(),
        consent: consents.accept,
      );
      expect(sameId, isA<InstallRefused>());
      expect(sameId, isNot(isA<Installed>()));
      expect(sameId, isNot(isA<Updated>()));
      final tapped = await rig.checker.applyUpdate(
        linkPluginId,
        consent: consents.accept,
      );
      expect(tapped, isNot(isA<Updated>()));
      expect(consents.requests, isEmpty);
      expect(await snapshot(), before);
      expectOnlyVersion('1.2.0');
    }

    test('files signed by a different key are refused', () async {
      serveManifest(await entries(rig.other, '1.3.0'));
      await expectRefused(UpdateRefusal.differentPublisher);
    });

    test('files with the signature removed are refused', () async {
      serveManifest(await entries(null, '1.3.0'));
      await expectRefused(UpdateRefusal.unsignedRelease);
    });

    test('an older version is a downgrade', () async {
      serveManifest(await entries(rig.publisher, '1.0.0'));
      final outcome = await rig.updater.update(
        linkPluginId,
        source(),
        consent: (_) async => ConsentDecision.accept,
        trigger: UpdateTrigger.updateCheck,
      );
      expect(outcome, refused(UpdateRefusal.downgrade));
      expectOnlyVersion('1.2.0');
    });

    test('another plugin id is refused', () async {
      serveManifest(
        await entries(rig.publisher, '1.3.0', id: 'org.example.hijack'),
      );
      final outcome = await rig.updater.update(
        linkPluginId,
        source(),
        consent: (_) async => ConsentDecision.accept,
        trigger: UpdateTrigger.updateCheck,
      );
      expect(outcome, refused(UpdateRefusal.otherPlugin));
      expect(await rig.installed.byId('org.example.hijack'), isNull);
    });
  });

  group('a hijacked repository of an unsigned plugin (T10)', () {
    setUp(() async {
      await rig.installFromRepository(_repo);
      await seedData();
    });

    test('the check offers it only as a full-consent update', () async {
      hijackRepo('1.3.0', await rig.package(null, version: '1.3.0'));
      final check = await rig.checker.check(
        linkPluginId,
        trigger: UpdateCheckTrigger.byHand,
      );
      expect(check, isA<UpdateAvailable>());
      expect((check as UpdateAvailable).fullConsent, isTrue);
      expectOnlyVersion('1.2.0');
    });

    test('Update shows the full consent with the same-author warning and the '
        'risk tick; declining changes nothing', () async {
      hijackRepo(
        '1.3.0',
        await rig.package(
          null,
          version: '1.3.0',
          network: ['librivox.org', 'evil.example.com'],
        ),
      );
      final before = await snapshot();
      final consents = RecordedConsent();
      final outcome = await rig.checker.applyUpdate(
        linkPluginId,
        consent: consents.decline,
      );
      expect(outcome, isA<InstallCancelled>());
      final request = consents.requests.single;
      expect(request.update, isNotNull);
      expect(request.update!.fullConsent, isTrue);
      expect(request.trust, TrustLevel.unverified);
      expect(request.requiresRiskAcknowledgement, isTrue);
      expect(request.signerKeyId, isNull);
      // The full screen lists every permission, not only the change.
      expect(request.networkDomains, ['librivox.org', 'evil.example.com']);
      expect(request.update!.diff.addedNetworkDomains, ['evil.example.com']);
      expect(await snapshot(), before);
      expectOnlyVersion('1.2.0');
    });

    test(
      'accepting installs it as unverified and keeps the data (D14)',
      () async {
        hijackRepo('1.3.0', await rig.package(null, version: '1.3.0'));
        final data = await dataRows();
        final outcome = await rig.checker.applyUpdate(
          linkPluginId,
          consent: RecordedConsent().accept,
        );
        expect(outcome, isA<Updated>());
        expect((outcome as Updated).consentAsked, isTrue);
        final record = await rig.current();
        expect(record.version, '1.3.0');
        expect(record.trust, TrustLevel.unverified);
        expect(await dataRows(), data);
        expect((await rig.trustStore.pinFor(linkPluginId))!.isUnsigned, isTrue);
        expectOnlyVersion('1.3.0');
      },
    );

    test('a release signed by an attacker key also needs the full consent, '
        'and declining it pins nothing', () async {
      hijackRepo('1.3.0', await rig.package(rig.other, version: '1.3.0'));
      final consents = RecordedConsent();
      final outcome = await rig.checker.applyUpdate(
        linkPluginId,
        consent: consents.decline,
      );
      expect(outcome, isA<InstallCancelled>());
      expect(consents.requests.single.update!.fullConsent, isTrue);
      expect(consents.requests.single.requiresRiskAcknowledgement, isTrue);
      expect((await rig.trustStore.pinFor(linkPluginId))!.isUnsigned, isTrue);
      expectOnlyVersion('1.2.0');
    });

    test('an older unsigned release is a downgrade and asks nothing', () async {
      hijackRepo('1.0.0', await rig.package(null, version: '1.0.0'));
      await expectRefusedEverywhere(
        UpdateRefusal.downgrade,
        checkIsUpToDate: true,
      );
    });

    test(
      'a release of another plugin id is refused and asks nothing',
      () async {
        hijackRepo(
          '1.3.0',
          await rig.package(null, version: '1.3.0', id: 'org.example.hijack'),
        );
        await expectRefusedEverywhere(UpdateRefusal.otherPlugin);
        expect(await rig.installed.byId('org.example.hijack'), isNull);
      },
    );
  });
}
