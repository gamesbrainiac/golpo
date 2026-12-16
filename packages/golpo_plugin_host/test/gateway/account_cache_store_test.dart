// The Drift-backed PluginAccountCache (task 8.2 of add-plugin-runtime, design
// W4): the last known account summary and its time, in
// `plugin_account_cache`.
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

void main() {
  late LibraryDatabase db;
  late LibraryPluginAccountCache cache;

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = LibraryDatabase(NativeDatabase.memory());
    for (final step in pluginLibraryFeature().steps) {
      await step.apply(_Ctx(db));
    }
    cache = LibraryPluginAccountCache(db);
  });
  tearDown(() => db.close());

  final time = DateTime.utc(2026, 12, 10, 8, 30, 15, 250);

  test('a signed-in summary and its time read back after a restart', () async {
    expect(await cache.load('org.example.a'), isNull);
    final snapshot = PluginAccountSnapshot(
      state: PluginAccountState.signedIn,
      summary: const PluginAccountSummary(
        signedIn: true,
        displayName: 'Rafi',
        creditBalance: 7,
        ownedCount: 12,
      ),
      updatedAt: time,
    );
    await cache.save('org.example.a', snapshot);
    expect(await LibraryPluginAccountCache(db).load('org.example.a'), snapshot);
  });

  test(
    'optional fields stay null and a missing summary stays missing',
    () async {
      final bare = PluginAccountSnapshot(
        state: PluginAccountState.signedIn,
        summary: const PluginAccountSummary(signedIn: true),
        updatedAt: time,
      );
      await cache.save('org.example.a', bare);
      expect(await cache.load('org.example.a'), bare);

      final out = PluginAccountSnapshot(
        state: PluginAccountState.signedOut,
        updatedAt: time,
      );
      await cache.save('org.example.b', out);
      final loaded = await cache.load('org.example.b');
      expect(loaded, out);
      expect(loaded!.summary, isNull);
    },
  );

  test('auth-required keeps the last summary with its old time', () async {
    final stale = PluginAccountSnapshot(
      state: PluginAccountState.authRequired,
      summary: const PluginAccountSummary(signedIn: true, creditBalance: 3),
      updatedAt: time,
    );
    await cache.save('org.example.a', stale);
    expect(await cache.load('org.example.a'), stale);
  });

  test('a save replaces and remove forgets only that plugin', () async {
    await cache.save(
      'org.example.a',
      PluginAccountSnapshot(
        state: PluginAccountState.signedOut,
        updatedAt: time,
      ),
    );
    await cache.save(
      'org.example.a',
      PluginAccountSnapshot(
        state: PluginAccountState.signedIn,
        summary: const PluginAccountSummary(signedIn: true),
        updatedAt: time,
      ),
    );
    await cache.save('org.example.b', PluginAccountSnapshot.unknown);
    expect(
      (await cache.load('org.example.a'))!.state,
      PluginAccountState.signedIn,
    );
    await cache.remove('org.example.a');
    expect(await cache.load('org.example.a'), isNull);
    expect(await cache.load('org.example.b'), PluginAccountSnapshot.unknown);
  });

  test('a row with an unknown state reads as nothing cached', () async {
    await db.customStatement(
      'INSERT INTO plugin_account_cache VALUES '
      "('org.example.a', 'future', NULL, NULL, NULL, NULL, NULL)",
    );
    expect(await cache.load('org.example.a'), isNull);
  });
}
