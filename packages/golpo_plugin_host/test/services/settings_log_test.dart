// `host.settings` (task 3.8 of add-plugin-runtime): declared defaults,
// stored values checked against the declaration, `all` order, argument
// validation, per-plugin isolation, called through a HostServiceRouter as
// the runtime does. `host.log` is notify-only (the worker never routes it
// through a router), so its tests run plugin code on the real QuickJS
// sandbox and read the entries back from a real PluginLogStore.
import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

/// Runs the feature's migration steps on a plain in-memory database.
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

Future<LibraryDatabase> _openDb() async {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final db = LibraryDatabase(NativeDatabase.memory());
  for (final step in pluginLibraryFeature().steps) {
    await step.apply(_Ctx(db));
  }
  return db;
}

HostRequest _request(String plugin, String member, List<Object?> args) =>
    HostRequest(
      pluginId: plugin,
      callId: 1,
      entryPoint: 'search',
      requestId: 1,
      member: member,
      args: List.unmodifiable(args),
      cancellation: HostCallCancellation(),
    );

Future<HostCallError> _failure(Future<Object?> call) async {
  try {
    await call;
  } on HostCallError catch (e) {
    return e;
  }
  fail('the call did not fail');
}

SettingField _string(String key, String value) => SettingField(
  key: key,
  label: key,
  type: SettingType.string,
  defaultValue: value,
);

SettingField _boolean(String key, {required bool value}) => SettingField(
  key: key,
  label: key,
  type: SettingType.boolean,
  defaultValue: value,
);

SettingField _integer(String key, int value) => SettingField(
  key: key,
  label: key,
  type: SettingType.integer,
  defaultValue: value,
);

SettingField _enum(String key, String value, List<String> options) =>
    SettingField(
      key: key,
      label: key,
      type: SettingType.enumeration,
      defaultValue: value,
      options: [for (final o in options) SettingOption(value: o, label: o)],
    );

const _plugin = 'org.example.settings';
const _other = 'org.example.other';

void main() {
  group('host.settings', () {
    late InMemoryPluginSettingsStore store;
    late Map<String, List<SettingField>> declared;
    late HostServiceRouter router;

    void open() {
      final service = PluginSettingsService(
        store: store,
        declarations: (id) => declared[id],
      );
      router = HostServiceRouter()..addAll(service.hostMembers);
    }

    Future<Object?> call(String plugin, String member, List<Object?> args) =>
        router.dispatch(_request(plugin, member, args));

    setUp(() {
      store = InMemoryPluginSettingsStore();
      declared = {
        _plugin: [
          _string('region', 'us'),
          _boolean('subtitles', value: false),
          _integer('speed', 10),
          _enum('quality', 'high', ['low', 'high']),
        ],
      };
      open();
    });

    test('defaults are returned when nothing is stored', () async {
      expect(await call(_plugin, 'settings.get', ['region']), 'us');
      expect(await call(_plugin, 'settings.get', ['subtitles']), false);
      expect(await call(_plugin, 'settings.get', ['speed']), 10);
      expect(await call(_plugin, 'settings.get', ['quality']), 'high');
    });

    test('a stored value overrides the default', () async {
      store
        ..set(_plugin, 'region', 'uk')
        ..set(_plugin, 'subtitles', true)
        ..set(_plugin, 'speed', 3)
        ..set(_plugin, 'quality', 'low');
      expect(await call(_plugin, 'settings.get', ['region']), 'uk');
      expect(await call(_plugin, 'settings.get', ['subtitles']), true);
      expect(await call(_plugin, 'settings.get', ['speed']), 3);
      expect(await call(_plugin, 'settings.get', ['quality']), 'low');
    });

    test(
      'a stored value of the wrong type falls back to the default',
      () async {
        store
          ..set(_plugin, 'region', 5)
          ..set(_plugin, 'subtitles', 'yes')
          ..set(_plugin, 'speed', 2.5)
          ..set(_plugin, 'quality', null);
        expect(await call(_plugin, 'settings.get', ['region']), 'us');
        expect(await call(_plugin, 'settings.get', ['subtitles']), false);
        expect(await call(_plugin, 'settings.get', ['speed']), 10);
        expect(await call(_plugin, 'settings.get', ['quality']), 'high');
      },
    );

    test('an enum value that is not a declared option falls back', () async {
      store.set(_plugin, 'quality', 'ultra');
      expect(await call(_plugin, 'settings.get', ['quality']), 'high');
      expect(await call(_plugin, 'settings.all', []), {
        'region': 'us',
        'subtitles': false,
        'speed': 10,
        'quality': 'high',
      });
    });

    test('an undeclared key is null, even when a value is stored', () async {
      expect(await call(_plugin, 'settings.get', ['adminMode']), isNull);
      store.set(_plugin, 'adminMode', true);
      expect(await call(_plugin, 'settings.get', ['adminMode']), isNull);
    });

    test('all returns every declared key in declaration order', () async {
      declared[_plugin] = [
        _string('b', 'bee'),
        _string('a', 'ay'),
        _integer('c', 3),
      ];
      store
        ..set(_plugin, 'a', 'stored')
        ..set(_plugin, 'zzz', 'not declared');
      final all = await call(_plugin, 'settings.all', []);
      expect(all, {'b': 'bee', 'a': 'stored', 'c': 3});
      expect((all! as Map<String, Object?>).keys.toList(), ['b', 'a', 'c']);
    });

    test('a plugin that declares no settings gets null and empty', () async {
      expect(await call(_other, 'settings.get', ['region']), isNull);
      expect(await call(_other, 'settings.all', []), <String, Object?>{});
    });

    test('settings.get refuses a call of the wrong shape', () async {
      for (final args in <List<Object?>>[
        [],
        ['region', 'extra'],
        [1],
        [null],
        [
          ['region'],
        ],
        [
          {'key': 'region'},
        ],
      ]) {
        final e = await _failure(call(_plugin, 'settings.get', args));
        expect(e.code, 'plugin-fault', reason: '$args');
        expect(e.reason, 'invalid-argument', reason: '$args');
      }
    });

    test('settings.all refuses any argument', () async {
      for (final args in <List<Object?>>[
        ['region'],
        [null],
      ]) {
        final e = await _failure(call(_plugin, 'settings.all', args));
        expect(e.code, 'plugin-fault', reason: '$args');
        expect(e.reason, 'invalid-argument', reason: '$args');
      }
    });

    test('two plugins never see each other\'s settings', () async {
      declared[_other] = [_string('region', 'uk')];
      store
        ..set(_plugin, 'region', 'de')
        ..set(_other, 'region', 'fr');
      expect(await call(_plugin, 'settings.get', ['region']), 'de');
      expect(await call(_other, 'settings.get', ['region']), 'fr');
      expect(await call(_plugin, 'settings.all', []), {
        'region': 'de',
        'subtitles': false,
        'speed': 10,
        'quality': 'high',
      });
      // A plugin with no stored value gets its own default, not the other's.
      declared['org.example.third'] = [_string('region', 'it')];
      expect(await call('org.example.third', 'settings.get', ['region']), 'it');
    });
  });

  group('host.log', () {
    late LibraryDatabase db;
    late InMemorySecretRegistry secrets;
    late PluginLogStore store;
    late Directory dir;
    var n = 0;

    /// A loaded runtime whose `search` runs [body] (an async function body);
    /// its log entries go to [sink] (the shared store by default).
    Future<PluginRuntime> runtime(String body, {PluginLogSink? sink}) async {
      final file = File('${dir.path}/bundle-${n++}.js')
        ..writeAsStringSync('''
async function search() { $body }
async function getDetails(id) { return id; }
''');
      final rt = PluginRuntime(
        PluginBundle(
          pluginId: _plugin,
          capabilities: const {PluginCapability.search},
          bundlePath: file.path,
          sha256: _sha256Of(file),
        ),
        logSink: sink ?? store,
        signInFlavour: SignInFlavour.open,
      );
      addTearDown(rt.dispose);
      await rt.load();
      return rt;
    }

    setUp(() async {
      db = await _openDb();
      secrets = InMemorySecretRegistry();
      store = PluginLogStore(db, secrets: secrets);
      dir = Directory.systemTemp.createTempSync('golpo-log-');
    });

    tearDown(() async {
      await store.dispose();
      await db.close();
      dir.deleteSync(recursive: true);
    });

    test('each level stores an entry with its level and plugin id', () async {
      final rt = await runtime(
        "host.log.debug('d'); host.log.info('i'); "
        "host.log.warn('w'); host.log.error('e'); return 'ok';",
      );
      expect(await rt.call('search'), 'ok');
      final entries = (await store.query(_plugin)).reversed.toList();
      expect(
        [for (final e in entries) (e.level, e.message)],
        [
          (PluginLogLevel.debug, 'd'),
          (PluginLogLevel.info, 'i'),
          (PluginLogLevel.warn, 'w'),
          (PluginLogLevel.error, 'e'),
        ],
      );
      for (final e in entries) {
        expect(e.pluginId, _plugin);
        expect(e.entryPoint, 'search');
        expect(e.callId, isNotNull);
        expect(e.fromHost, isFalse);
      }
    });

    test('fields are stored with the message', () async {
      final rt = await runtime(
        "host.log.info('page 2', { page: 2 }); return 0;",
      );
      await rt.call('search');
      final entry = (await store.query(_plugin)).single;
      expect(entry.message, 'page 2');
      expect(entry.fields, {'page': 2});
    });

    test('a non-string message is stored as its JSON text', () async {
      final rt = await runtime("host.log.info({ an: 'object' }); return 0;");
      await rt.call('search');
      expect((await store.query(_plugin)).single.message, '{"an":"object"}');
    });

    test('a registered secret in a message is redacted when stored', () async {
      const secret = 'pw-secret-7731';
      secrets.add(_plugin, secret);
      final rt = await runtime("host.log.warn('token is $secret'); return 0;");
      await rt.call('search');
      final entry = (await store.query(_plugin)).single;
      expect(entry.message, 'token is $redactionMarker');
      expect(entry.message, isNot(contains(secret)));
    });

    test('an over-long message is truncated to the store limit', () async {
      final rt = await runtime("host.log.info('a'.repeat(10000)); return 0;");
      await rt.call('search');
      final message = (await store.query(_plugin)).single.message;
      expect(message.length, lessThanOrEqualTo(maxLogMessageChars));
      expect(message, endsWith('…'));
      expect(message, startsWith('aaaa'));
    });

    test('a failing log store does not fail the call', () async {
      // The store's database is closed, so every write fails.
      final failingDb = await _openDb();
      final failing = PluginLogStore(failingDb, secrets: secrets);
      addTearDown(failing.dispose);
      final rt = await runtime(
        "host.log.info('lost'); host.log.error('lost too'); return 'ok';",
        sink: failing,
      );
      await failingDb.close();
      expect(await rt.call('search'), 'ok');
      expect(await rt.call('search'), 'ok');
    });
  });
}

/// The SHA-256 of [file], as the runtime checks bundles.
String _sha256Of(File file) =>
    hexOf(const DartSha256().hashSync(file.readAsBytesSync()).bytes);
