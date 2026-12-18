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

  test('versions 11 and 12 add plugin_suspensions and plugin_account_cache to '
      'a version-10 database and keep its data', () async {
    final db = LibraryDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final steps = pluginLibraryFeature().steps;
    expect(pluginSuspensionsVersion, 11);
    expect(pluginSuspensionsStepName, 'plugin_m0011_suspensions');
    expect(pluginAccountCacheVersion, 12);
    expect(pluginAccountCacheStepName, 'plugin_m0012_account_cache');
    expect(steps[10].toVersion, 11);
    expect(steps[10].name, pluginSuspensionsStepName);
    expect(steps[11].toVersion, 12);
    expect(steps[11].name, pluginAccountCacheStepName);

    // The version-10 fixture: every earlier step, with data in it.
    for (final step in steps.take(10)) {
      await step.apply(_Ctx(db));
    }
    await db.customStatement(
      "INSERT INTO plugin_kv VALUES ('org.example.a', 'k', 'v', 1)",
    );
    await db.customStatement(
      "INSERT INTO plugin_settings VALUES ('org.example.a', 'on', 'true')",
    );
    Future<List<String>> tables() async => [
      for (final r
          in await db
              .customSelect(
                'SELECT name FROM sqlite_master WHERE name IN '
                "('plugin_suspensions', 'plugin_account_cache')",
              )
              .get())
        r.read<String>('name'),
    ];
    expect(await tables(), isEmpty);

    await steps[10].apply(_Ctx(db));
    await steps[11].apply(_Ctx(db));

    expect(
      await tables(),
      unorderedEquals(['plugin_suspensions', 'plugin_account_cache']),
    );
    Future<List<String>> columns(String table) async => [
      for (final r
          in await db
              .customSelect("SELECT name FROM pragma_table_info('$table')")
              .get())
        r.read<String>('name'),
    ];
    expect(await columns('plugin_suspensions'), [
      'plugin_id',
      'reason',
      'since_us',
    ]);
    expect(await columns('plugin_account_cache'), [
      'plugin_id',
      'state',
      'signed_in',
      'display_name',
      'credit_balance',
      'owned_count',
      'updated_us',
    ]);
    expect(
      (await db.customSelect('SELECT value FROM plugin_kv').getSingle())
          .read<String>('value'),
      'v',
    );
    expect(
      (await db.customSelect('SELECT value FROM plugin_settings').getSingle())
          .read<String>('value'),
      'true',
    );

    await LibrarySuspensionStore(db).write(
      PluginSuspension(
        pluginId: 'org.example.a',
        reason: SuspensionReason.unexplainedCreditDrop,
        since: DateTime.utc(2026, 12, 10),
      ),
    );
    await LibraryPluginAccountCache(db).save(
      'org.example.a',
      PluginAccountSnapshot(
        state: PluginAccountState.signedIn,
        summary: const PluginAccountSummary(signedIn: true, creditBalance: 4),
        updatedAt: DateTime.utc(2026, 12, 10),
      ),
    );
    expect(await LibrarySuspensionStore(db).read('org.example.a'), isNotNull);
    expect(
      (await LibraryPluginAccountCache(db).load('org.example.a'))!
          .summary!
          .creditBalance,
      4,
    );
  });

  test('version 13 adds plugin_book_metadata to a version-12 database, '
      'removes rows with their book and keeps its data', () async {
    final db = LibraryDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final steps = pluginLibraryFeature().steps;
    expect(pluginBookMetadataVersion, 13);
    expect(pluginBookMetadataStepName, 'plugin_m0013_book_metadata');
    expect(steps, hasLength(pluginSourceUnpackedVersion));
    expect(steps[12].toVersion, 13);
    expect(steps[12].name, pluginBookMetadataStepName);
    expect(pluginLibraryFeature().bookTables, {
      'plugin_book_metadata': 'book_id',
    });

    for (final step in steps.take(12)) {
      await step.apply(_Ctx(db));
    }
    await db.customStatement(
      "INSERT INTO plugin_kv VALUES ('org.example.a', 'k', 'v', 1)",
    );
    await steps[12].apply(_Ctx(db));

    final columns = await db
        .customSelect(
          "SELECT name FROM pragma_table_info('plugin_book_metadata')",
        )
        .get();
    expect(columns.map((r) => r.read<String>('name')), [
      'book_id',
      'plugin_id',
      'state',
      'candidates',
      'updated_us',
    ]);
    expect(
      (await db.customSelect('SELECT value FROM plugin_kv').getSingle())
          .read<String>('value'),
      'v',
    );
  });
}
