// Secret settings (add-librivox-debrid task 1.4, design D1): the host's
// keychain store of `secret` setting values and `host.settings.secret`.
//
// Values are the placeholder `TEST-KEY` (and longer variants of it), never
// a real key. The log redaction cases run a real QuickJS plugin under the
// real scheduler, with the real settings service as its host dispatcher
// and the real log store.
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/src/logging/secret_registry.dart'
    show RedactionWork;
import 'package:test/test.dart';

const _plugin = 'org.example.debrid';
const _value = 'TEST-KEY';

/// A value long enough to be matched by value in log redaction.
const _longValue = 'TEST-KEY-TEST-KEY-0001';

final _declared = [
  SettingField(
    key: 'downloadRoute',
    label: 'Route',
    type: SettingType.enumeration,
    defaultValue: 'direct',
    options: [
      const SettingOption(value: 'direct', label: 'Direct'),
      const SettingOption(value: 'torbox', label: 'TorBox'),
    ],
  ),
  SettingField(
    key: 'torboxApiKey',
    label: 'TorBox API key',
    type: SettingType.secret,
    defaultValue: '',
  ),
  SettingField(
    key: 'premiumizeApiKey',
    label: 'Premiumize API key',
    type: SettingType.secret,
    defaultValue: '',
  ),
];

final class _World {
  final keychain = InMemorySecureKeyValueStore();
  final registry = InMemorySecretRegistry();
  final settings = InMemoryPluginSettingsStore();
  final Map<String, List<SettingField>> declared = {_plugin: _declared};

  late final store = SecretSettingsStore(
    store: keychain,
    secrets: registry,
    declarations: (id) => declared[id],
  );

  late final service = PluginSettingsService(
    store: settings,
    declarations: (id) => declared[id],
    secrets: store,
  );

  late final router = HostServiceRouter()..addAll(service.hostMembers);

  Future<Object?> call(String member, List<Object?> args) => router.dispatch(
    HostRequest(
      pluginId: _plugin,
      callId: 1,
      entryPoint: 'getDownload',
      requestId: 1,
      member: member,
      args: List.unmodifiable(args),
      cancellation: HostCallCancellation(),
    ),
  );

  bool redacts(String text) =>
      registry.matcherFor(_plugin).hasMatch(text, RedactionWork(1 << 20));
}

/// Every text [x] carries outward.
String _texts(Object? x) => switch (x) {
  HostCallError() => '$x ${x.code} ${x.message} ${x.reason}',
  _ => '$x',
};

void _carriesNoValue(Object? error, String value) {
  final text = _texts(error);
  if (value.trim().isNotEmpty) {
    expect(text, isNot(contains(value.trim())), reason: text);
  }
  expect(text, isNot(contains(value)), reason: text);
  expect(text, isNot(contains('${value.length}')), reason: text);
  expect(text, isNot(contains('${value.trim().length}')), reason: text);
}

Matcher _rejected(SecretSettingProblem problem) =>
    isA<SecretSettingRejected>().having((e) => e.problem, 'problem', problem);

Matcher _hostError(String code, String reason) => isA<HostCallError>()
    .having((e) => e.code, 'code', code)
    .having((e) => e.reason, 'reason', reason);

void main() {
  group('keychain names', () {
    test('a secret is stored as golpo.plugin.<id>.setting.<key>', () async {
      final w = _World();
      await w.store.write(_plugin, 'torboxApiKey', _value);
      expect(w.keychain.items, {
        'golpo.plugin.org.example.debrid.setting.torboxApiKey': _value,
      });
      expect(
        secretSettingItemKey(_plugin, 'torboxApiKey'),
        'golpo.plugin.org.example.debrid.setting.torboxApiKey',
      );
    });

    test('ids whose last label is "setting" collide with secure storage '
        'names and are marked', () {
      expect(collidesWithSecretSettings('org.example.debrid.setting'), isTrue);
      expect(collidesWithSecretSettings('org.example.settings'), isFalse);
      expect(collidesWithSecretSettings(_plugin), isFalse);
    });
  });

  group('SecretSettingsStore', () {
    test('write trims, read returns the value, unset reads as null', () async {
      final w = _World();
      expect(await w.store.read(_plugin, 'torboxApiKey'), isNull);
      expect(await w.store.isSet(_plugin, 'torboxApiKey'), isFalse);
      await w.store.write(_plugin, 'torboxApiKey', '  $_value\n');
      expect(await w.store.read(_plugin, 'torboxApiKey'), _value);
      expect(await w.store.isSet(_plugin, 'torboxApiKey'), isTrue);
      expect(await w.store.read(_plugin, 'premiumizeApiKey'), isNull);
    });

    test('a blank value is refused and leaves the stored one', () async {
      final w = _World();
      await w.store.write(_plugin, 'torboxApiKey', _value);
      for (final blank in ['', '   ', '\t\n']) {
        await expectLater(
          w.store.write(_plugin, 'torboxApiKey', blank),
          throwsA(_rejected(SecretSettingProblem.blank)),
        );
      }
      expect(await w.store.read(_plugin, 'torboxApiKey'), _value);
    });

    test('at most secretSettingMaxChars characters after trimming', () async {
      final w = _World();
      const max = ManifestLimits.secretSettingMaxChars;
      expect(max, 1024);
      final atMax = 'K' * max;
      await w.store.write(_plugin, 'torboxApiKey', '  $atMax  ');
      expect(await w.store.read(_plugin, 'torboxApiKey'), atMax);
      final over = 'K' * (max + 1);
      await expectLater(
        w.store.write(_plugin, 'torboxApiKey', over),
        throwsA(_rejected(SecretSettingProblem.tooLong)),
      );
      expect(await w.store.read(_plugin, 'torboxApiKey'), atMax);
    });

    test('non-secret, undeclared and malformed keys and bad values are '
        'refused before the keychain is touched', () async {
      final w = _World();
      await expectLater(
        w.store.write(_plugin, 'downloadRoute', _value),
        throwsA(_rejected(SecretSettingProblem.notDeclared)),
      );
      await expectLater(
        w.store.write(_plugin, 'nope', _value),
        throwsA(_rejected(SecretSettingProblem.notDeclared)),
      );
      await expectLater(
        w.store.read('org.example.other', 'torboxApiKey'),
        throwsA(_rejected(SecretSettingProblem.notDeclared)),
      );
      await expectLater(
        w.store.write(_plugin, 'a.b', _value),
        throwsA(_rejected(SecretSettingProblem.malformedName)),
      );
      await expectLater(
        w.store.write(_plugin, 'torboxApiKey', 42),
        throwsA(_rejected(SecretSettingProblem.invalidText)),
      );
      await expectLater(
        w.store.write(_plugin, 'torboxApiKey', 'TEST-\uD800KEY'),
        throwsA(_rejected(SecretSettingProblem.invalidText)),
      );
      expect(w.keychain.journal, isEmpty);
    });

    test('an undecryptable item reads as unset and is deleted', () async {
      final w = _World();
      await w.store.write(_plugin, 'torboxApiKey', _value);
      w.keychain.corrupt(secretSettingItemKey(_plugin, 'torboxApiKey'));
      expect(await w.store.read(_plugin, 'torboxApiKey'), isNull);
      expect(w.keychain.items, isEmpty);
    });

    test('delete removes one key, also one the manifest no longer '
        'declares', () async {
      final w = _World();
      await w.store.write(_plugin, 'torboxApiKey', _value);
      await w.store.write(_plugin, 'premiumizeApiKey', _value);
      w.declared[_plugin] = [_declared.first, _declared.last];
      await w.store.delete(_plugin, 'torboxApiKey');
      await w.store.delete(_plugin, 'torboxApiKey');
      expect(w.keychain.items.keys, [
        secretSettingItemKey(_plugin, 'premiumizeApiKey'),
      ]);
    });

    test('deleteAll removes every secret of the plugin and nothing of other '
        'plugins or of its own secure storage', () async {
      final w = _World();
      await w.store.write(_plugin, 'torboxApiKey', _value);
      await w.store.write(_plugin, 'premiumizeApiKey', _value);
      // An item of a key the current manifest does not declare (an older
      // version's), found by the listing.
      w.keychain
        ..seed(secretSettingItemKey(_plugin, 'oldKey'), _value)
        // The plugin's own secure storage, another plugin whose id starts
        // with "<id>.setting.", and a plugin with a longer id.
        ..seed('golpo.plugin.$_plugin.torboxApiKey', _value)
        ..seed('golpo.plugin.$_plugin.setting.x.torboxApiKey', _value)
        ..seed('golpo.plugin.$_plugin.more.setting.torboxApiKey', _value)
        ..seed('golpo.pluginindex.$_plugin', '{}');
      await w.store.deleteAll(_plugin);
      expect(w.keychain.items.keys.toSet(), {
        'golpo.plugin.$_plugin.torboxApiKey',
        'golpo.plugin.$_plugin.setting.x.torboxApiKey',
        'golpo.plugin.$_plugin.more.setting.torboxApiKey',
        'golpo.pluginindex.$_plugin',
      });
    });

    test('deleteAll without a listing deletes the declared and known '
        'keys', () async {
      final w = _World()..keychain.canList = false;
      await w.store.write(_plugin, 'torboxApiKey', _value);
      w.keychain.seed(secretSettingItemKey(_plugin, 'oldKey'), _value);
      w.declared.remove(_plugin);
      await w.store.deleteAll(_plugin, knownKeys: ['torboxApiKey', 'oldKey']);
      expect(w.keychain.items, isEmpty);
    });

    test('deleteAll with a listing that fails on an undecryptable item still '
        'deletes the declared keys', () async {
      final w = _World();
      await w.store.write(_plugin, 'torboxApiKey', _value);
      await w.store.write(_plugin, 'premiumizeApiKey', _value);
      w.keychain.corrupt(secretSettingItemKey(_plugin, 'premiumizeApiKey'));
      await w.store.deleteAll(_plugin);
      expect(w.keychain.items, isEmpty);
    });

    test('deleteAll tries every item, then throws the first failure', () async {
      final w = _World();
      await w.store.write(_plugin, 'torboxApiKey', _value);
      await w.store.write(_plugin, 'premiumizeApiKey', _value);
      w.keychain.failNext(
        SecureStoreOperation.delete,
        SecureStoreFailure.unavailable,
      );
      await expectLater(
        w.store.deleteAll(_plugin),
        throwsA(isA<SecureStoreException>()),
      );
      expect(w.keychain.items, hasLength(1));
      await w.store.deleteAll(_plugin);
      expect(w.keychain.items, isEmpty);
    });
  });

  group('registration with the secret registry', () {
    test('a written value is registered before it is written', () async {
      final w = _World();
      w.keychain.failNext(
        SecureStoreOperation.write,
        SecureStoreFailure.unavailable,
      );
      await expectLater(
        w.store.write(_plugin, 'torboxApiKey', _longValue),
        throwsA(isA<SecureStoreException>()),
      );
      expect(w.redacts('x $_longValue y'), isTrue);
    });

    test('a read value is registered before it is returned', () async {
      final w = _World();
      w.keychain.seed(
        secretSettingItemKey(_plugin, 'torboxApiKey'),
        _longValue,
      );
      expect(w.redacts(_longValue), isFalse);
      expect(await w.call('settings.secret', ['torboxApiKey']), _longValue);
      expect(w.redacts(_longValue), isTrue);
      // Never for another plugin.
      expect(
        w.registry
            .matcherFor('org.example.other')
            .hasMatch(_longValue, RedactionWork(1 << 20)),
        isFalse,
      );
    });

    test('preloadSecrets registers every declared secret and never '
        'throws', () async {
      final w = _World();
      w.keychain
        ..seed(secretSettingItemKey(_plugin, 'torboxApiKey'), _longValue)
        ..seed(
          secretSettingItemKey(_plugin, 'premiumizeApiKey'),
          '$_longValue-2',
        );
      await w.store.preloadSecrets(_plugin);
      expect(w.redacts(_longValue), isTrue);
      expect(w.redacts('$_longValue-2'), isTrue);

      final locked = _World()..keychain.failure = SecureStoreFailure.locked;
      await locked.store.preloadSecrets(_plugin);
      await locked.store.preloadSecrets('not an id');
      await locked.store.preloadSecrets('org.example.unknown');
    });
  });

  group('host.settings', () {
    test('settings.secret resolves to the value, or null when unset', () async {
      final w = _World();
      expect(await w.call('settings.secret', ['premiumizeApiKey']), isNull);
      await w.store.write(_plugin, 'torboxApiKey', _value);
      expect(await w.call('settings.secret', ['torboxApiKey']), _value);
    });

    test('settings.secret of a non-secret or undeclared key, or with wrong '
        'arguments, is invalid-argument', () async {
      final w = _World();
      for (final args in [
        ['downloadRoute'],
        ['undeclared'],
        [42],
        <Object?>[],
        ['torboxApiKey', 'extra'],
      ]) {
        await expectLater(
          w.call('settings.secret', args),
          throwsA(_hostError('plugin-fault', 'invalid-argument')),
          reason: '$args',
        );
      }
      expect(w.keychain.journal, isEmpty);
    });

    test('get of a secret key is null and all leaves secret keys out, also '
        'when the settings table holds a value under the key', () async {
      final w = _World();
      await w.store.write(_plugin, 'torboxApiKey', _value);
      w.settings
        ..set(_plugin, 'torboxApiKey', _value)
        ..set(_plugin, 'downloadRoute', 'torbox');
      expect(await w.call('settings.get', ['torboxApiKey']), isNull);
      expect(await w.call('settings.get', ['premiumizeApiKey']), isNull);
      expect(await w.call('settings.get', ['downloadRoute']), 'torbox');
      expect(await w.call('settings.all', []), {'downloadRoute': 'torbox'});
    });

    test('a locked keychain is rate-limited, an unavailable one '
        'secure-storage-unavailable', () async {
      final w = _World();
      await w.store.write(_plugin, 'torboxApiKey', _value);
      w.keychain.failure = SecureStoreFailure.locked;
      await expectLater(
        w.call('settings.secret', ['torboxApiKey']),
        throwsA(_hostError('rate-limited', 'secure-storage-locked')),
      );
      w.keychain.failure = SecureStoreFailure.unavailable;
      await expectLater(
        w.call('settings.secret', ['torboxApiKey']),
        throwsA(_hostError('plugin-fault', 'secure-storage-unavailable')),
      );
      final without = PluginSettingsService(
        store: InMemoryPluginSettingsStore(),
        declarations: (_) => _declared,
      );
      await expectLater(
        without.secret(_plugin, 'torboxApiKey'),
        throwsA(_hostError('plugin-fault', 'secure-storage-unavailable')),
      );
    });
  });

  group('errors carry neither the value nor its length', () {
    test('every refusal and every keystore failure, on read and on '
        'write', () async {
      final values = [
        _longValue,
        '  $_longValue  ',
        'TEST-KEY-${'K' * 1500}',
        '   ',
        'TEST-\uD800KEY-TEST-KEY',
      ];
      final errors = <(Object, String)>[];
      for (final value in values) {
        for (final key in ['torboxApiKey', 'downloadRoute']) {
          for (final failure in [null, ...SecureStoreFailure.values]) {
            final w = _World();
            if (failure != null) {
              w.keychain
                ..seed(secretSettingItemKey(_plugin, key), value)
                ..failure = failure;
            }
            try {
              await w.store.write(_plugin, key, value);
            } on Object catch (e) {
              errors.add((e, value));
            }
            try {
              await w.call('settings.secret', [key]);
            } on Object catch (e) {
              errors.add((e, value));
            }
            if (failure != null) {
              try {
                await w.store.deleteAll(_plugin);
              } on Object catch (e) {
                errors.add((e, value));
              }
            }
            // A store never shows its contents.
            if (value.trim().isNotEmpty) {
              expect('${w.store} ${w.keychain}', isNot(contains(value.trim())));
            }
          }
        }
      }
      expect(errors, isNotEmpty);
      for (final (error, value) in errors) {
        _carriesNoValue(error, value);
      }
    });
  });

  group('the host API table', () {
    test('settings.secret exists from API 1.1, for every plugin', () {
      final member = hostApiMembers.singleWhere(
        (m) => m.name == 'settings.secret',
      );
      expect(member.since, const ApiVersion(1, 1));
      expect(member.kind, HostMemberKind.async);
      expect(member.grant, HostGrant.always);
      expect(HostApiSurface.current.problems(), isEmpty);
      List<String> granted(ApiVersion v) => HostApiSurface.current
          .grant(
            declared: v,
            capabilities: {PluginCapability.source},
            networkDomains: const [],
            secureStorage: false,
          )
          .asyncMembers;
      expect(granted(const ApiVersion(1, 1)), contains('settings.secret'));
      expect(
        granted(const ApiVersion(1, 0)),
        isNot(contains('settings.secret')),
      );
    });
  });

  group('log redaction through a real plugin', () {
    late Directory dir;
    late LibraryDatabase db;
    late _World w;
    late PluginLogStore logs;
    late PluginScheduler scheduler;

    setUp(() async {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      dir = Directory.systemTemp.createTempSync('golpo-secret-settings-');
      db = LibraryDatabase(NativeDatabase.memory());
      for (final step in pluginLibraryFeature().steps) {
        await step.apply(_Ctx(db));
      }
      w = _World();
      logs = PluginLogStore(db, secrets: w.registry);
      scheduler = PluginScheduler(
        hostDispatcher: w.router,
        logSink: logs,
        secrets: w.registry,
        beforeLoad: w.store.preloadSecrets,
        signInFlavour: SignInFlavour.open,
      );
    });

    tearDown(() async {
      await scheduler.dispose();
      await logs.dispose();
      await db.close();
      dir.deleteSync(recursive: true);
    });

    Future<void> install(String source) async {
      final file = File('${dir.path}/plugin.js')
        ..writeAsStringSync(
          '$source\nasync function getDetails(id) { return null; }\n',
        );
      await scheduler.register(
        PluginBundle(
          pluginId: _plugin,
          capabilities: const {PluginCapability.search},
          bundlePath: file.path,
          sha256: hexOf(
            const DartSha256().hashSync(file.readAsBytesSync()).bytes,
          ),
          apiVersion: const ApiVersion(1, 1),
        ),
      );
    }

    Future<String> stored() async {
      await logs.flush();
      final rows = await db.customSelect('SELECT * FROM plugin_logs').get();
      return rows.map((r) => r.data.toString()).join('\n');
    }

    test('a plugin that logs the secret it read has it redacted', () async {
      await w.store.write(_plugin, 'torboxApiKey', _longValue);
      await install(r'''
async function search(query) {
  const key = await host.settings.secret('torboxApiKey');
  host.log.info('the key is ' + key + ' ok');
  return { results: [], typeOfSecret: typeof host.settings.secret };
}
''');
      final result = await scheduler.call(
        _plugin,
        'search',
        args: [
          {'text': 'x'},
          null,
        ],
      );
      expect((result! as Map)['typeOfSecret'], 'function');
      final text = await stored();
      expect(text, contains('the key is [redacted] ok'));
      expect(text, isNot(contains(_longValue)));
    });

    test('a value the plugin did not read in this run is redacted because '
        'it was registered at load', () async {
      w.keychain.seed(
        secretSettingItemKey(_plugin, 'torboxApiKey'),
        _longValue,
      );
      // The plugin logs a copy it kept elsewhere (here: handed in), without
      // calling host.settings.secret.
      await install(r'''
async function search(query) {
  host.log.warn('cached ' + query.text);
  return { results: [] };
}
''');
      await scheduler.call(
        _plugin,
        'search',
        args: [
          {'text': _longValue},
          null,
        ],
      );
      final text = await stored();
      expect(text, contains('cached [redacted]'));
      expect(text, isNot(contains(_longValue)));
    });
  });

  group('secure storage does not reach secret settings', () {
    test('a plugin whose id ends in ".setting" gets no secure storage and '
        'its removal leaves the other plugin\'s secrets', () async {
      final w = _World();
      await w.store.write(_plugin, 'torboxApiKey', _value);
      final secure = PluginSecureStorageService(
        store: w.keychain,
        secrets: w.registry,
      );
      const evil = '$_plugin.setting';
      Future<Object?> as(String member, List<Object?> args) => secure.dispatch(
        HostRequest(
          pluginId: evil,
          callId: 1,
          entryPoint: 'search',
          requestId: 1,
          member: member,
          args: args,
          cancellation: HostCallCancellation(),
        ),
      );
      for (final (member, args) in [
        ('secureStorage.get', ['torboxApiKey']),
        ('secureStorage.set', ['torboxApiKey', 'other']),
        ('secureStorage.remove', ['torboxApiKey']),
      ]) {
        await expectLater(
          as(member, args),
          throwsA(isA<HostCallError>()),
          reason: member,
        );
      }
      await secure.preloadSecrets(evil);
      await secure.deleteForPlugin(evil);
      await secure.clear(evil);
      expect(await w.store.read(_plugin, 'torboxApiKey'), _value);
      // The plugin's own secure storage removal leaves its secrets too.
      await secure.deleteForPlugin(_plugin);
      expect(await w.store.read(_plugin, 'torboxApiKey'), _value);
    });
  });

  group('never in the settings table', () {
    test('the plugin_settings table refuses a secret', () async {
      final db = LibraryDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      for (final step in pluginLibraryFeature().steps) {
        await step.apply(_Ctx(db));
      }
      final table = LibraryPluginSettingsStore(
        db,
        declarations: (_) => _declared,
      );
      await expectLater(
        table.set(_plugin, 'torboxApiKey', _value),
        throwsA(isA<PluginSettingRejected>()),
      );
      final rows = await db.customSelect('SELECT * FROM plugin_settings').get();
      expect(rows, isEmpty);
    });
  });
}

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
