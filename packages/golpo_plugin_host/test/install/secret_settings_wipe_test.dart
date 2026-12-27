// Secret setting values across removal and update (add-librivox-debrid task
// 1.5, design D1): the host deletes them from the keychain when the plugin
// is removed and when an update drops or retypes the setting.
//
// Values are the placeholder `TEST-KEY`, never a real key. Real installer,
// updater, state service and remover over an in-memory database and a
// scratch root; the in-memory secure store.
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:plugin_fixtures/generator.dart'
    show firstPartyLabel, pinnedLabel;
import 'package:test/test.dart';

import '../support/package_signer.dart';
import '../support/zip_builder.dart';

const _value = 'TEST-KEY';
const _id = 'org.example.debrid';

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

Map<String, Object?> _secret(String key) => {
  'key': key,
  'label': key,
  'type': 'secret',
  'default': '',
};

Map<String, Object?> _text(String key) => {
  'key': key,
  'label': key,
  'type': 'string',
  'default': '',
};

final class _Rig {
  _Rig._(this.tmp, this.root, this.db, this.signer, this.firstPartyKey);

  static Future<_Rig> start({bool canList = true}) async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final tmp = Directory.systemTemp.createTempSync('golpo-secret-wipe-');
    final root = Directory('${tmp.path}/root')..createSync();
    final db = LibraryDatabase(NativeDatabase.memory());
    for (final step in pluginLibraryFeature().steps) {
      await step.apply(_Ctx(db));
    }
    final rig = _Rig._(
      tmp,
      root,
      db,
      await TestSigningKey.fromLabel(pinnedLabel),
      await TestSigningKey.fromLabel(firstPartyLabel),
    );
    rig.keychain.canList = canList;
    rig._build();
    return rig;
  }

  final Directory tmp;
  final Directory root;
  final LibraryDatabase db;
  final TestSigningKey signer;
  final TestSigningKey firstPartyKey;
  final keychain = InMemorySecureKeyValueStore();
  final secrets = InMemorySecretRegistry();
  late PluginScheduler scheduler;
  late PluginStateService state;
  late LibraryPluginSettingsStore settings;
  late SecretSettingsStore secretSettings;
  late PluginUpdater updater;
  late PluginRemover remover;

  void _build() {
    final suspensions = LibrarySuspensionStore(db);
    scheduler = PluginScheduler(
      store: suspensions,
      signInFlavour: SignInFlavour.open,
    );
    state = PluginStateService(
      store: InstalledPluginStore(db),
      layout: InstallLayout(root),
      scheduler: scheduler,
      hostApi: const HostApiSupport(major: 1, minor: 5),
    );
    settings = LibraryPluginSettingsStore(
      db,
      declarations: (id) => state.manifestOf(id)?.settings,
    );
    secretSettings = SecretSettingsStore(
      store: keychain,
      secrets: secrets,
      declarations: (id) => state.manifestOf(id)?.settings,
    );
    final trust = TrustStore(
      db,
      firstParty: FirstPartyKeys.of([firstPartyKey.key], productBuild: false),
    );
    updater = PluginUpdater(
      db: db,
      trustStore: trust,
      root: root,
      hostApi: const HostApiSupport(major: 1, minor: 5),
      hooks: [
        PluginUpdateHook('state', (e) => state.refresh(e.pluginId)),
        secretSettingsUpdateHook(
          secretSettings: secretSettings,
          settings: settings,
        ),
      ],
    );
    final storage = PluginStorageService(db);
    final secure = PluginSecureStorageService(
      store: keychain,
      secrets: secrets,
    );
    remover = PluginRemover(
      db: db,
      root: root,
      trustStore: trust,
      scheduler: scheduler,
      wipes: standardWipes(
        secureStorage: secure,
        storage: storage,
        cookies: PluginCookieStore(db, secrets: secrets),
        settings: settings,
        logs: PluginLogStore(db, secrets: secrets),
        secretSettings: secretSettings,
        secrets: secrets,
      ),
    );
  }

  Future<InstallOutcome> publish(
    String id,
    List<Map<String, Object?>> fields, {
    String version = '1.0.0',
  }) async {
    final bytes = buildZip(
      await signedPackageEntries(
        signer,
        bundle: utf8.encode('function search() { return []; }'),
        overrides: {
          'id': id,
          'apiVersion': '1.1',
          'version': version,
          'capabilities': ['search'],
          'permissions': {
            'network': ['*.mockstore.test'],
            'secureStorage': true,
          },
          'settings': fields,
        },
      ),
    );
    final outcome = await updater.installer.install(
      PackageBytesSource(bytes, name: '$id.golpo'),
      consent: (_) async => ConsentDecision.accept,
    );
    await state.refresh(id);
    return outcome;
  }

  Future<void> removeAndRefresh(
    String id,
    void Function(RemoveOutcome) check,
  ) async {
    final outcome = await remover.remove(id);
    await state.refresh(id);
    check(outcome);
  }

  Iterable<String> secretNames(String id) =>
      keychain.items.keys.where((k) => k.startsWith(secretSettingPrefix(id)));

  Future<void> close() async {
    await state.dispose();
    await scheduler.dispose();
    await db.close();
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  }
}

void main() {
  late _Rig rig;

  Future<void> setUpRig({bool canList = true}) async {
    rig = await _Rig.start(canList: canList);
  }

  tearDown(() => rig.close());

  group('removal', () {
    setUp(setUpRig);

    test('deletes every secret value of the plugin and only those', () async {
      expect(
        await rig.publish(_id, [_secret('torboxApiKey'), _secret('other')]),
        isA<Installed>(),
      );
      expect(
        await rig.publish('org.example.debrid2', [_secret('torboxApiKey')]),
        isA<Installed>(),
      );
      await rig.secretSettings.write(_id, 'torboxApiKey', _value);
      await rig.secretSettings.write(_id, 'other', _value);
      await rig.secretSettings.write(
        'org.example.debrid2',
        'torboxApiKey',
        _value,
      );
      // A name no manifest declares (an older version's setting).
      rig.keychain.seed(secretSettingItemKey(_id, 'oldKey'), _value);

      await rig.removeAndRefresh(_id, (o) => expect(o, isA<Removed>()));

      expect(rig.secretNames(_id), isEmpty);
      expect(rig.secretNames('org.example.debrid2'), hasLength(1));
    });

    test(
      'a keystore that cannot list still loses the declared values',
      () async {
        await rig.close();
        await setUpRig(canList: false);
        await rig.publish(_id, [_secret('torboxApiKey')]);
        await rig.secretSettings.write(_id, 'torboxApiKey', _value);

        await rig.removeAndRefresh(_id, (o) => expect(o, isA<Removed>()));

        expect(rig.secretNames(_id), isEmpty);
      },
    );

    test(
      'a locked keychain leaves a pending removal that finishes later',
      () async {
        await rig.publish(_id, [_secret('torboxApiKey')]);
        await rig.secretSettings.write(_id, 'torboxApiKey', _value);

        rig.keychain.failure = SecureStoreFailure.locked;
        late RemoveOutcome outcome;
        await rig.removeAndRefresh(_id, (o) => outcome = o);

        // Uninstalled and stopped, never half-removed silently: the outcome
        // names the failed wipe and carries no value.
        expect(outcome, isA<RemovedWithLeftovers>());
        final left = outcome as RemovedWithLeftovers;
        expect(left.report.failedSteps, contains(removeStepSecretSettings));
        expect(left.toString(), isNot(contains(_value)));
        expect(left.report.toString(), isNot(contains(_value)));
        expect(await InstalledPluginStore(rig.db).contains(_id), isFalse);
        expect(await rig.remover.isPending(_id), isTrue);

        rig.keychain.failure = null;
        final finished = await rig.remover.finishPendingRemovals();
        expect(finished.single, isA<Removed>());
        expect(rig.secretNames(_id), isEmpty);
        expect(await rig.remover.isPending(_id), isFalse);
      },
    );

    test('a failing delete does not stop the other secret values', () async {
      await rig.publish(_id, [_secret('a'), _secret('b')]);
      await rig.secretSettings.write(_id, 'a', _value);
      await rig.secretSettings.write(_id, 'b', _value);

      // The first delete belongs to the secure-storage wipe that runs
      // first, the second to the first secret setting.
      for (var i = 0; i < 2; i++) {
        rig.keychain.failNext(
          SecureStoreOperation.delete,
          SecureStoreFailure.unavailable,
        );
      }
      late RemoveOutcome outcome;
      await rig.removeAndRefresh(_id, (o) => outcome = o);

      expect(outcome, isA<RemovedWithLeftovers>());
      expect(rig.secretNames(_id), hasLength(1));
      expect(await rig.remover.finishPendingRemovals(), hasLength(1));
      expect(rig.secretNames(_id), isEmpty);
    });

    test('a reinstall after removal starts with no secret set', () async {
      await rig.publish(_id, [_secret('torboxApiKey')], version: '2.0.0');
      await rig.secretSettings.write(_id, 'torboxApiKey', _value);
      await rig.removeAndRefresh(_id, (o) => expect(o, isA<Removed>()));

      // The older version, installed fresh.
      await rig.publish(_id, [_secret('torboxApiKey')], version: '1.0.0');

      expect(await rig.secretSettings.read(_id, 'torboxApiKey'), isNull);
      expect(await rig.secretSettings.isSet(_id, 'torboxApiKey'), isFalse);
    });

    test('removing the plugin clears its redaction entries', () async {
      await rig.publish(_id, [_secret('torboxApiKey')]);
      await rig.secretSettings.write(_id, 'torboxApiKey', _value);
      expect(rig.secrets.matcherFor(_id), isNot(SecretMatcher.empty));

      await rig.removeAndRefresh(_id, (o) => expect(o, isA<Removed>()));

      expect(rig.secrets.matcherFor(_id), SecretMatcher.empty);
    });

    test('a plugin id ending in .setting is refused at install', () async {
      // `org.example`'s secret `x` is named `golpo.plugin.org.example.setting.x`,
      // inside the secure-storage namespace of `org.example.setting`; the
      // manifest validator refuses that id (PLG-122), and the collision guard
      // in the secure storage service stays as defence in depth.
      await rig.publish('org.example', [_secret('x')]);
      await rig.secretSettings.write('org.example', 'x', _value);

      final outcome = await rig.publish('org.example.setting', [_secret('y')]);

      expect(outcome, isA<PackageInvalid>());
      expect((outcome as PackageInvalid).error.field, 'id');
      expect(rig.secretNames('org.example.setting'), isEmpty);
      expect(await rig.secretSettings.read('org.example', 'x'), _value);
    });
  });

  group('update', () {
    setUp(setUpRig);

    Future<void> seedV1() async {
      await rig.publish(_id, [
        _secret('kept'),
        _secret('dropped'),
        _secret('retyped'),
        _text('promoted'),
      ]);
      await rig.secretSettings.write(_id, 'kept', _value);
      await rig.secretSettings.write(_id, 'dropped', _value);
      await rig.secretSettings.write(_id, 'retyped', _value);
      await rig.settings.set(_id, 'promoted', 'ordinary-value');
    }

    test('deletes dropped and retyped secrets, keeps the kept one', () async {
      await seedV1();

      final outcome = await rig.publish(_id, [
        _secret('kept'),
        _text('retyped'),
        _secret('promoted'),
      ], version: '1.1.0');

      expect(outcome, isA<Updated>());
      expect((outcome as Updated).failedHooks, isEmpty);
      expect(rig.secretNames(_id), [secretSettingItemKey(_id, 'kept')]);
      expect(await rig.secretSettings.read(_id, 'kept'), _value);
    });

    test('a key that becomes secret starts unset and its ordinary value '
        'is removed from the settings table', () async {
      await seedV1();
      // A stale keychain item under the new secret's name.
      rig.keychain.seed(secretSettingItemKey(_id, 'promoted'), _value);

      await rig.publish(_id, [
        _secret('kept'),
        _secret('promoted'),
      ], version: '1.1.0');

      expect(await rig.secretSettings.read(_id, 'promoted'), isNull);
      expect(await rig.settings.valuesFor(_id), isEmpty);
      // Retyped back to ordinary, the old value does not come back.
      await rig.publish(_id, [_text('promoted')], version: '1.2.0');
      expect(await rig.settings.valuesFor(_id), isEmpty);
    });

    test('an update that keeps every secret deletes nothing', () async {
      await seedV1();

      await rig.publish(_id, [
        _secret('kept'),
        _secret('dropped'),
        _secret('retyped'),
        _text('promoted'),
      ], version: '1.1.0');

      expect(rig.secretNames(_id), hasLength(3));
      expect(await rig.settings.valuesFor(_id), {'promoted': 'ordinary-value'});
    });

    test('redaction of a deleted value stays until the process ends', () async {
      await seedV1();

      await rig.publish(_id, [_secret('kept')], version: '1.1.0');

      expect(rig.secrets.matcherFor(_id), isNot(SecretMatcher.empty));
    });

    test('a failed deletion stays committed, is named, and is finished '
        'by the next load', () async {
      await rig.publish(_id, [_secret('dropped')]);
      await rig.secretSettings.write(_id, 'dropped', _value);

      rig.keychain.failNext(
        SecureStoreOperation.delete,
        SecureStoreFailure.unavailable,
      );
      final outcome = await rig.publish(_id, [
        _text('other'),
      ], version: '1.1.0');

      expect(outcome, isA<Updated>());
      expect((outcome as Updated).failedHooks, [updateStepSecretSettings]);
      expect(rig.secretNames(_id), hasLength(1));
      // The leftover is no longer readable as a secret.
      await expectLater(
        rig.secretSettings.read(_id, 'dropped'),
        throwsA(isA<SecretSettingRejected>()),
      );

      await rig.secretSettings.deleteUndeclared(_id);
      expect(rig.secretNames(_id), isEmpty);
    });

    test(
      'deleteUndeclared does nothing for a plugin with no manifest',
      () async {
        rig.keychain.seed(
          secretSettingItemKey('org.example.gone', 'k'),
          _value,
        );

        await rig.secretSettings.deleteUndeclared('org.example.gone');

        expect(rig.secretNames('org.example.gone'), hasLength(1));
      },
    );
  });
}
