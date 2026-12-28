/// Hostile tests for an id takeover through a same-id install (task 5.30 of
/// add-plugin-runtime; design D9 "Pinning and same-id installs", D14
/// "Unsigned plugins"; plugin-management spec, "Installing a plugin id that
/// is already installed", "Bundled first-party plugins"; threat T10).
///
/// A package whose id is already installed, from ANY source (a file, a
/// package link, a repository release as a `.golpo` or as manifest and
/// bundle, a manifest link, a manifest file, a bundled package after an app
/// update), is an update of that plugin: the pinned key decides, an unsigned
/// package never replaces a signed plugin, a downgrade is refused, and a
/// permission change is shown. It never reaches the fresh-install commit,
/// so it never gets the installed plugin's data. Every refusal leaves the
/// installed plugin's row, pin, files, key-value storage and secure storage
/// byte-for-byte as they were, and asks nothing.
///
/// Everything runs through the real installer, update path, trust store,
/// bundled seeder and remover against the loopback fake release server,
/// with TEST ONLY keys.
library;

import 'dart:async';

import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/host_world.dart' show FolderBundledCatalog;
import '../support/package_signer.dart';
import '../support/same_id_rig.dart';

const _id = 'org.librivox.catalog';
const _otherId = 'org.example.second';

void main() {
  late SameIdRig rig;

  setUp(() async {
    rig = await SameIdRig.start();
    addTearDown(rig.close);
  });

  /// The key the installed plugin is pinned to: the first-party key for a
  /// bundled plugin, a third-party publisher otherwise.
  TestSigningKey pinnedFor(SameIdSource source) =>
      source == SameIdSource.bundled ? rig.firstParty : rig.publisher;

  /// Installs [_id] at 1.2.0 signed by [signer] and gives it data.
  Future<void> installWithData(TestSigningKey signer, {String id = _id}) async {
    await rig.installByFile(OfferedPackage(signer, version: '1.2.0', id: id));
    await rig.seedData(id);
  }

  /// Delivers [p] from [source] with a consent hook that would accept
  /// anything, and expects [matcher], nothing asked and nothing changed.
  Future<InstallOutcome?> expectRefusedUntouched(
    SameIdSource source,
    OfferedPackage p,
    Matcher matcher, {
    List<String> ids = const [_id],
    String? bundledEntryId,
    String? bundledEntryVersion,
  }) async {
    final before = [for (final id in ids) await rig.snapshot(id)];
    final delivery = await rig.deliver(
      source,
      p,
      bundledEntryId: bundledEntryId,
      bundledEntryVersion: bundledEntryVersion,
    );
    expect(delivery.outcome, matcher);
    expect(delivery.consents, isEmpty, reason: 'nothing is offered');
    expect([for (final id in ids) await rig.snapshot(id)], before);
    return delivery.outcome;
  }

  for (final source in SameIdSource.values) {
    group('from ${source.name}', () {
      setUp(() => installWithData(pinnedFor(source)));

      test('an unsigned package over a signed plugin is refused', () async {
        final outcome = await expectRefusedUntouched(
          source,
          const OfferedPackage(null, version: '9.0.0', id: _id),
          isA<PublisherRefused>().having(
            (o) => o.decision,
            'decision',
            isA<UnsignedReplacingSigned>(),
          ),
        );
        expect(
          (outcome! as InstallRefused).userMessage,
          differentPublisherInstalledMessage,
        );
      });

      test('a package signed by a different key is refused', () async {
        final outcome = await expectRefusedUntouched(
          source,
          OfferedPackage(rig.other, version: '9.0.0', id: _id),
          isA<PublisherRefused>().having(
            (o) => o.decision,
            'decision',
            isA<DifferentPublisher>(),
          ),
        );
        expect(
          (outcome! as InstallRefused).userMessage,
          differentPublisherUpdateMessage,
        );
      });

      test(
        'an older version signed by the pinned key is a downgrade',
        () async {
          await expectRefusedUntouched(
            source,
            OfferedPackage(pinnedFor(source), version: '1.1.0', id: _id),
            isA<UpdateRefused>().having(
              (o) => o.reason,
              'reason',
              UpdateRefusal.downgrade,
            ),
            // The seeder skips an entry listed as older without reading it;
            // listed as newer, the update path reads the real version.
            bundledEntryVersion: source == SameIdSource.bundled
                ? '2.0.0'
                : null,
          );
        },
      );

      if (source == SameIdSource.bundled) {
        test('an older listed bundled version is never read', () async {
          await expectRefusedUntouched(
            source,
            OfferedPackage(rig.firstParty, version: '1.1.0', id: _id),
            isNull,
          );
        });
      }

      test(
        'the same version signed by the pinned key changes nothing',
        () async {
          await expectRefusedUntouched(
            source,
            OfferedPackage(pinnedFor(source), version: '1.2.0', id: _id),
            anyOf(
              isA<UpdateRefused>().having(
                (o) => o.reason,
                'reason',
                UpdateRefusal.sameVersion,
              ),
              // The bundled seeder does not offer what is already installed.
              isNull,
            ),
          );
        },
      );

      test('a newer version signed by the pinned key is an update that '
          'keeps the data', () async {
        final before = await rig.snapshot(_id);
        final dataBefore = _dataLines(before);
        final delivery = await rig.deliver(
          source,
          OfferedPackage(pinnedFor(source), version: '1.3.0', id: _id),
        );
        expect(delivery.outcome, isA<Updated>());
        if (source == SameIdSource.bundled) {
          // A first-party bundled version with the same permissions is
          // applied at launch without asking.
          expect(delivery.consents, isEmpty);
        } else {
          final request = delivery.consents.single;
          expect(request.update, isNotNull, reason: 'shown as an update');
          expect(request.update!.installedVersion, '1.2.0');
          expect(request.update!.fullConsent, isFalse);
          expect(request.update!.diff.requiresConsent, isFalse);
        }
        final record = (await rig.installer.installed.byId(_id))!;
        expect(record.version, '1.3.0');
        expect(record.signerKeyId, pinnedFor(source).keyId);
        expect(
          (await rig.trustStore.pinFor(_id))!.key!.keyId,
          pinnedFor(source).keyId,
        );
        expect(_dataLines(await rig.snapshot(_id)), dataBefore);
      });

      if (source != SameIdSource.bundled) {
        test('a declined same-key update changes nothing', () async {
          final before = await rig.snapshot(_id);
          final delivery = await rig.deliver(
            source,
            OfferedPackage(rig.publisher, version: '1.3.0', id: _id),
            consent: ConsentDecision.decline,
          );
          expect(delivery.outcome, isA<InstallCancelled>());
          expect(delivery.consents.single.update, isNotNull);
          expect(await rig.snapshot(_id), before);
        });
      }
    });
  }

  group('the id of another installed plugin (T10)', () {
    for (final source in SameIdSource.values) {
      test('from ${source.name}: a package for plugin B signed by plugin A\'s '
          'key replaces neither', () async {
        final keyA = pinnedFor(source);
        final keyB = source == SameIdSource.bundled
            ? rig.firstParty
            : rig.other;
        await installWithData(keyA);
        await installWithData(keyB, id: _otherId);
        if (source == SameIdSource.bundled) {
          // Both first-party: the app's catalog lists the package as A, but
          // its verified manifest is B's.
          await expectRefusedUntouched(
            source,
            OfferedPackage(keyA, version: '2.0.0', id: _otherId),
            isA<UpdateRefused>().having(
              (o) => o.reason,
              'reason',
              UpdateRefusal.otherPlugin,
            ),
            ids: const [_id, _otherId],
            bundledEntryId: _id,
          );
          return;
        }
        await expectRefusedUntouched(
          source,
          OfferedPackage(keyA, version: '2.0.0', id: _otherId),
          isA<PublisherRefused>().having(
            (o) => o.decision,
            'decision',
            isA<DifferentPublisher>(),
          ),
          ids: const [_id, _otherId],
        );
      });
    }

    test('an update check of A delivering B is refused for both', () async {
      await installWithData(rig.publisher);
      await installWithData(rig.publisher, id: _otherId);
      final before = [await rig.snapshot(_id), await rig.snapshot(_otherId)];
      final consents = <ConsentRequest>[];
      final outcome = await rig.updater.update(
        _id,
        await rig.sourceFor(
          SameIdSource.url,
          OfferedPackage(rig.publisher, version: '2.0.0', id: _otherId),
        ),
        consent: (r) async {
          consents.add(r);
          return ConsentDecision.accept;
        },
        trigger: UpdateTrigger.updateCheck,
      );
      expect(
        outcome,
        isA<UpdateRefused>().having(
          (o) => o.reason,
          'reason',
          UpdateRefusal.otherPlugin,
        ),
      );
      expect(consents, isEmpty);
      expect([await rig.snapshot(_id), await rig.snapshot(_otherId)], before);
    });
  });

  group('a pending removal', () {
    PluginRemover remover({
      List<RemovalWipe>? wipes,
      RemoveStageObserver? onStage,
    }) => PluginRemover(
      db: rig.db,
      root: rig.link.scratch,
      trustStore: rig.trustStore,
      scheduler: PluginScheduler(signInFlavour: SignInFlavour.open),
      wipes:
          wipes ??
          standardWipes(
            secureStorage: rig.secure,
            storage: rig.storage,
            cookies: PluginCookieStore(rig.db, secrets: rig.secrets),
            settings: LibraryPluginSettingsStore(
              rig.db,
              declarations: (_) => null,
            ),
            logs: PluginLogStore(rig.db, secrets: rig.secrets),
          ),
      onStage: onStage,
    );

    for (final source in SameIdSource.values) {
      test('from ${source.name}: a reinstall while leftovers remain is '
          'refused and inherits nothing', () async {
        final key = pinnedFor(source);
        await installWithData(key);
        final removal = await remover(
          wipes: [
            RemovalWipe(removeStepSecureStorage, (_) async {
              throw StateError('keychain locked');
            }),
            RemovalWipe(removeStepStorage, (id) async {
              await rig.storage.deleteForPlugin(id);
            }),
          ],
        ).remove(_id);
        expect(removal, isA<RemovedWithLeftovers>());
        expect(await remover().isPending(_id), isTrue);
        // The token the failed wipe left behind.
        expect(rig.keychain.items.keys, contains('golpo.plugin.$_id.token'));

        await expectRefusedUntouched(
          source,
          OfferedPackage(key, version: '1.3.0', id: _id),
          isA<RemovalPending>(),
        );
        expect(await rig.installer.installed.contains(_id), isFalse);
        expect(await rig.trustStore.pinFor(_id), isNull);

        // The next start finishes the removal; then the id is free and the
        // new install starts with empty stores.
        expect(
          (await remover().finishPendingRemovals()).single,
          isA<Removed>(),
        );
        final delivery = await rig.deliver(
          source,
          OfferedPackage(key, version: '1.3.0', id: _id),
        );
        expect(delivery.outcome, isA<Installed>());
        expect(await rig.secure.get(_id, 'token'), isNull);
        expect(await rig.storage.keys(_id), isEmpty);
      });

      test('from ${source.name}: an update while the removal has begun is '
          'refused', () async {
        final key = pinnedFor(source);
        await installWithData(key);
        // A crash right after the tombstone: the row is still there.
        await expectLater(
          remover(
            onStage: (stage, _) async {
              if (stage == RemoveStage.tombstoned) throw StateError('crash');
            },
          ).remove(_id),
          throwsStateError,
        );
        expect(await rig.installer.installed.contains(_id), isTrue);

        await expectRefusedUntouched(
          source,
          OfferedPackage(key, version: '1.3.0', id: _id),
          isA<RemovalPending>(),
        );
      });
    }

    test('a removal that writes its tombstone while an update waits for '
        'consent wins; the update is refused', () async {
      await installWithData(rig.publisher);
      final asked = Completer<void>();
      final release = Completer<void>();
      final update = rig.deliver(
        SameIdSource.file,
        OfferedPackage(rig.publisher, version: '1.3.0', id: _id),
        whileAsked: () {
          asked.complete();
          return release.future;
        },
      );
      await asked.future;
      final removing = remover(
        onStage: (stage, _) async {
          if (stage == RemoveStage.tombstoned) throw StateError('crash');
        },
      ).remove(_id);
      await expectLater(removing, throwsStateError);
      final before = await rig.snapshot(_id);
      release.complete();
      expect((await update).outcome, isA<RemovalPending>());
      expect(await rig.snapshot(_id), before);
    });
  });

  group('two installs of the same id at once (T10)', () {
    test('two fresh installs: exactly one is installed, the other is a '
        'conflict and leaves nothing', () async {
      var waiting = 0;
      final both = Completer<void>();
      Future<void> gate() {
        if (++waiting == 2) both.complete();
        return both.future;
      }

      final results = await Future.wait([
        rig.deliver(
          SameIdSource.file,
          OfferedPackage(rig.publisher, version: '1.2.0', id: _id),
          whileAsked: gate,
        ),
        rig.deliver(
          SameIdSource.url,
          OfferedPackage(rig.other, version: '1.2.1', id: _id),
          whileAsked: gate,
        ),
      ]);
      final outcomes = [for (final r in results) r.outcome];
      expect(outcomes.whereType<Installed>(), hasLength(1));
      expect(outcomes.whereType<InstallConflict>(), hasLength(1));
      final winner = outcomes.whereType<Installed>().single.plugin;
      final record = (await rig.installer.installed.byId(_id))!;
      expect(record.version, winner.version);
      expect(
        (await rig.trustStore.pinFor(_id))!.key!.keyId,
        winner.signerKeyId,
      );
      expect(
        rig.installer.layout.pluginDir(_id).listSync().map((e) => e.path),
        [rig.installer.layout.versionDir(_id, winner.version).path],
      );
    });

    test('two same-key updates: exactly one is applied, the other is a '
        'conflict', () async {
      await installWithData(rig.publisher);
      var waiting = 0;
      final both = Completer<void>();
      Future<void> gate() {
        if (++waiting == 2) both.complete();
        return both.future;
      }

      final results = await Future.wait([
        rig.deliver(
          SameIdSource.file,
          OfferedPackage(rig.publisher, version: '1.3.0', id: _id),
          whileAsked: gate,
        ),
        rig.deliver(
          SameIdSource.manifestLink,
          OfferedPackage(rig.publisher, version: '1.4.0', id: _id),
          whileAsked: gate,
        ),
      ]);
      final outcomes = [for (final r in results) r.outcome];
      expect(outcomes.whereType<Updated>(), hasLength(1));
      expect(outcomes.whereType<InstallConflict>(), hasLength(1));
      final winner = outcomes.whereType<Updated>().single.plugin;
      expect(
        (await rig.installer.installed.byId(_id))!.version,
        winner.version,
      );
      expect(
        rig.installer.layout.pluginDir(_id).listSync().map((e) => e.path),
        [rig.installer.layout.versionDir(_id, winner.version).path],
      );
      expect(await rig.secure.get(_id, 'token'), 'secret-token-of-$_id');
    });

    test('an unsigned install racing a signed one never ends with the '
        'unsigned package over the signed pin', () async {
      var waiting = 0;
      final both = Completer<void>();
      Future<void> gate() {
        if (++waiting == 2) both.complete();
        return both.future;
      }

      final results = await Future.wait([
        rig.deliver(
          SameIdSource.repositoryPackage,
          OfferedPackage(rig.publisher, version: '1.2.0', id: _id),
          whileAsked: gate,
        ),
        rig.deliver(
          SameIdSource.manifestFile,
          const OfferedPackage(null, version: '1.2.0', id: _id),
          whileAsked: gate,
        ),
      ]);
      final outcomes = [for (final r in results) r.outcome];
      expect(outcomes.whereType<Installed>(), hasLength(1));
      expect(outcomes.whereType<InstallConflict>(), hasLength(1));
      final record = (await rig.installer.installed.byId(_id))!;
      final pin = (await rig.trustStore.pinFor(_id))!;
      expect(pin.key?.keyId, record.signerKeyId);
      expect(pin.isUnsigned, record.signerKeyId == null);
    });
  });

  // open-store-plugins design D6: the ids of the shipped bundled index.
  group('an id reserved for a Golpo plugin (T10)', () {
    const reserved = 'org.golpo.librivox';

    setUp(() {
      rig.link.reservedIds = FolderBundledCatalog.app().reservedIds;
    });

    Matcher refusesReserved(String id) => isA<ReservedPluginId>()
        .having((o) => o.pluginId, 'pluginId', id)
        .having(
          (o) => o.userMessage,
          'userMessage',
          'This plugin uses the id of a Golpo plugin, but it was not made by '
              'Golpo',
        );

    for (final source in SameIdSource.values) {
      for (final signed in [false, true]) {
        final kind = signed ? 'foreign-signed' : 'unsigned';
        test('from ${source.name}: an $kind package is refused before consent '
            'and nothing is stored', () async {
          for (final id in await rig.link.reservedIds()) {
            await expectRefusedUntouched(
              source,
              OfferedPackage(
                signed ? rig.publisher : null,
                version: '9.0.0',
                id: id,
              ),
              refusesReserved(id),
              ids: [id],
            );
            expect(await rig.installer.installed.contains(id), isFalse);
            expect(await rig.trustStore.pinFor(id), isNull);
            expect(rig.installer.layout.pluginDir(id).existsSync(), isFalse);
          }
        });
      }

      test('from ${source.name}: a first-party-signed package is '
          'installed', () async {
        final delivery = await rig.deliver(
          source,
          OfferedPackage(rig.firstParty, version: '9.0.0', id: reserved),
        );
        expect(delivery.outcome, isA<Installed>());
        expect(
          (delivery.outcome! as Installed).plugin.trust,
          TrustLevel.firstParty,
        );
      });

      if (source != SameIdSource.bundled) {
        test('from ${source.name}: the development-only '
            'org.golpo.mockstore can still be installed', () async {
          final delivery = await rig.deliver(
            source,
            const OfferedPackage(
              null,
              version: '1.0.0',
              id: 'org.golpo.mockstore',
            ),
          );
          expect(delivery.outcome, isA<Installed>());
          expect(delivery.consents.single.requiresRiskAcknowledgement, isTrue);
        });
      }
    }

    test('a stranger\'s plugin installed before its id was reserved is not '
        'updated by the stranger', () async {
      rig.link.reservedIds = () async => const {};
      await installWithData(rig.publisher, id: reserved);
      rig.link.reservedIds = () async => {reserved};
      await expectRefusedUntouched(
        SameIdSource.url,
        OfferedPackage(rig.publisher, version: '9.0.0', id: reserved),
        refusesReserved(reserved),
        ids: [reserved],
      );
    });

    test('reserved ids that cannot be read refuse every package that is not '
        'first-party', () async {
      rig.link.reservedIds = () async => throw StateError('no index');
      await expectRefusedUntouched(
        SameIdSource.file,
        OfferedPackage(rig.publisher, version: '1.0.0', id: _otherId),
        isA<InstallFailed>().having(
          (o) => o.failure,
          'failure',
          InstallFailure.reservedIdsUnreadable,
        ),
        ids: const [_otherId],
      );
      final own = await rig.deliver(
        SameIdSource.file,
        OfferedPackage(rig.firstParty, version: '1.0.0', id: _otherId),
      );
      expect(own.outcome, isA<Installed>());
    });
  });
}

/// The data lines of a snapshot (key-value rows and secure storage items):
/// what an applied update must keep.
List<String> _dataLines(String snapshot) => [
  for (final line in snapshot.split('\n'))
    if (line.startsWith('kv ') || line.startsWith('golpo.')) line,
];
