// Migration of the `plugin` feature to version 10 (`plugin_settings`, task
// 8.1 of add-plugin-runtime, design W4) from a version-9 database.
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

void main() {
  test('version 10 adds plugin_settings to a version-9 database and keeps '
      'its data', () async {
    final db = LibraryDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final steps = pluginLibraryFeature().steps;
    final index = steps.indexWhere((s) => s.toVersion == pluginSettingsVersion);
    expect(pluginSettingsVersion, 10);
    expect(pluginSettingsStepName, 'plugin_m0010_settings');
    expect(steps[index].name, pluginSettingsStepName);
    expect(steps[index - 1].toVersion, 9);
    // One step per version, in order.
    expect(
      [for (final s in steps) s.toVersion],
      [for (var v = 1; v <= steps.length; v++) v],
    );

    for (final step in steps.take(index)) {
      await step.apply(_Ctx(db));
    }
    await db.customStatement(
      "INSERT INTO plugin_kv VALUES ('org.example.a', 'k', 'v', 1)",
    );
    final before = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE name = 'plugin_settings'",
        )
        .get();
    expect(before, isEmpty);

    await steps[index].apply(_Ctx(db));

    final columns = await db
        .customSelect("SELECT name FROM pragma_table_info('plugin_settings')")
        .get();
    expect(columns.map((r) => r.read<String>('name')), [
      'plugin_id',
      'key',
      'value',
    ]);
    expect(
      (await db.customSelect('SELECT value FROM plugin_kv').getSingle())
          .read<String>('value'),
      'v',
    );
    final store = LibraryPluginSettingsStore(
      db,
      declarations: (_) => [
        SettingField(
          key: 'on',
          label: 'On',
          type: SettingType.boolean,
          defaultValue: false,
        ),
      ],
    );
    await store.set('org.example.a', 'on', true);
    expect(await store.valuesFor('org.example.a'), {'on': true});
    await store.close();
  });
}
