// LibraryPluginSettingsStore (task 8.1 of add-plugin-runtime, design W4):
// the plugin_settings table behind PluginSettingsStore, the validated write
// and reset path, the per-plugin change stream and the wipe.
import 'dart:async';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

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

const _a = 'org.example.alpha';
const _b = 'org.example.beta';

List<SettingField>? _declared(String id) => id == 'org.example.ghost'
    ? null
    : [
        SettingField(
          key: 'name',
          label: 'Name',
          type: SettingType.string,
          defaultValue: 'x',
        ),
        SettingField(
          key: 'on',
          label: 'On',
          type: SettingType.boolean,
          defaultValue: false,
        ),
        SettingField(
          key: 'count',
          label: 'Count',
          type: SettingType.integer,
          defaultValue: 1,
        ),
        SettingField(
          key: 'apiKey',
          label: 'API key',
          type: SettingType.secret,
          defaultValue: '',
        ),
        SettingField(
          key: 'quality',
          label: 'Quality',
          type: SettingType.enumeration,
          defaultValue: 'high',
          options: const [
            SettingOption(value: 'high', label: 'High'),
            SettingOption(value: 'low', label: 'Low'),
          ],
        ),
      ];

void main() {
  late LibraryDatabase db;
  late LibraryPluginSettingsStore store;

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = LibraryDatabase(NativeDatabase.memory());
    for (final step in pluginLibraryFeature().steps) {
      await step.apply(_Ctx(db));
    }
    store = LibraryPluginSettingsStore(db, declarations: _declared);
  });

  tearDown(() async {
    await store.close();
    await db.close();
  });

  Future<PluginSettingRejected> refused(Future<void> write) async {
    try {
      await write;
    } on PluginSettingRejected catch (e) {
      return e;
    }
    fail('the write was accepted');
  }

  test('values of every type round trip and stay per plugin', () async {
    await store.set(_a, 'name', 'Ann');
    await store.set(_a, 'on', true);
    await store.set(_a, 'count', 7);
    await store.set(_a, 'quality', 'low');
    await store.set(_b, 'name', 'Bo');
    expect(await store.valuesFor(_a), {
      'name': 'Ann',
      'on': true,
      'count': 7,
      'quality': 'low',
    });
    expect(await store.valuesFor(_b), {'name': 'Bo'});
    await store.set(_a, 'name', 'Anna');
    expect((await store.valuesFor(_a))['name'], 'Anna');
  });

  test('the settings service reads what was written', () async {
    final service = PluginSettingsService(
      store: store,
      declarations: _declared,
    );
    await store.set(_a, 'quality', 'low');
    expect(await service.get(_a, 'quality'), 'low');
    expect(await service.get(_b, 'quality'), 'high');
  });

  test('an undeclared key is refused and nothing is written', () async {
    final e = await refused(store.set(_a, 'nope', 'x'));
    expect(e.key, 'nope');
    await refused(store.set('org.example.ghost', 'name', 'x'));
    await refused(store.reset(_a, 'nope'));
    expect(await store.valuesFor(_a), isEmpty);
  });

  test('a value that does not fit the declaration is refused', () async {
    await refused(store.set(_a, 'name', 3));
    await refused(
      store.set(_a, 'name', 'x' * (ManifestLimits.stringDefaultMaxLength + 1)),
    );
    await refused(store.set(_a, 'on', 'true'));
    await refused(store.set(_a, 'count', 1.5));
    await refused(store.set(_a, 'count', ManifestLimits.maxSafeInteger + 1));
    await refused(store.set(_a, 'quality', 'medium'));
    await refused(store.set(_a, 'quality', null));
    expect(await store.valuesFor(_a), isEmpty);
    await store.set(_a, 'name', 'x' * ManifestLimits.stringDefaultMaxLength);
  });

  test('a secret is never written to the settings table', () async {
    await refused(store.set(_a, 'apiKey', 'TEST-KEY'));
    await refused(store.set(_a, 'apiKey', ''));
    expect(await store.valuesFor(_a), isEmpty);
    final service = PluginSettingsService(
      store: InMemoryPluginSettingsStore({
        _a: {'apiKey': 'TEST-KEY'},
      }),
      declarations: _declared,
    );
    expect(await service.get(_a, 'apiKey'), isNot('TEST-KEY'));
    expect((await service.all(_a)).values, isNot(contains('TEST-KEY')));
  });

  test('reset restores the declared default', () async {
    final service = PluginSettingsService(
      store: store,
      declarations: _declared,
    );
    await store.set(_a, 'count', 9);
    expect(await service.get(_a, 'count'), 9);
    await store.reset(_a, 'count');
    expect(await store.valuesFor(_a), isEmpty);
    expect(await service.get(_a, 'count'), 1);
  });

  test('the change stream of a plugin fires for its writes only', () async {
    var a = 0;
    var b = 0;
    final subA = store.changes(_a).listen((_) => a++);
    final subB = store.changes(_b).listen((_) => b++);
    await store.set(_a, 'on', true);
    await store.reset(_a, 'on');
    await store.deleteForPlugin(_a);
    await pumpEventQueue();
    expect((a, b), (3, 0));
    await refused(store.set(_a, 'nope', 1));
    await pumpEventQueue();
    expect(a, 3);
    await subA.cancel();
    await subB.cancel();
  });

  test('deleteForPlugin wipes one plugin only', () async {
    await store.set(_a, 'on', true);
    await store.set(_b, 'on', true);
    await store.deleteForPlugin(_a);
    expect(await store.valuesFor(_a), isEmpty);
    expect(await store.valuesFor(_b), {'on': true});
  });

  test('a corrupt stored value is ignored', () async {
    await db.customStatement(
      "INSERT INTO plugin_settings VALUES ('$_a', 'on', '{oops')",
    );
    expect(await store.valuesFor(_a), isEmpty);
  });
}
