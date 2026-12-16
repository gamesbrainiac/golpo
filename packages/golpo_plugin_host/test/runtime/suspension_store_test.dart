// The Drift-backed SuspensionStore (task 8.2 of add-plugin-runtime, design
// W4): reasons that survive a restart live in `plugin_suspensions`.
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
  late LibrarySuspensionStore store;

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = LibraryDatabase(NativeDatabase.memory());
    for (final step in pluginLibraryFeature().steps) {
      await step.apply(_Ctx(db));
    }
    store = LibrarySuspensionStore(db);
  });
  tearDown(() => db.close());

  PluginSuspension drop(String id, DateTime since) => PluginSuspension(
    pluginId: id,
    reason: SuspensionReason.unexplainedCreditDrop,
    since: since,
  );

  test('a written suspension reads back with its reason and time', () async {
    expect(await store.read('org.example.a'), isNull);
    final since = DateTime.utc(2026, 12, 10, 8, 30, 15, 250);
    await store.write(drop('org.example.a', since));
    // A second store on the same database is the app after a restart.
    final again = await LibrarySuspensionStore(db).read('org.example.a');
    expect(again!.reason, SuspensionReason.unexplainedCreditDrop);
    expect(again.since, since);
    expect(again.since.isUtc, isTrue);
    expect(again.faults, isEmpty);
    expect(await store.read('org.example.b'), isNull);
  });

  test('a write replaces the earlier suspension of the plugin', () async {
    await store.write(drop('org.example.a', DateTime.utc(2026, 1, 1)));
    await store.write(drop('org.example.a', DateTime.utc(2026, 2, 2)));
    expect(
      (await store.read('org.example.a'))!.since,
      DateTime.utc(2026, 2, 2),
    );
    final n = await db
        .customSelect('SELECT COUNT(*) AS n FROM plugin_suspensions')
        .getSingle();
    expect(n.read<int>('n'), 1);
  });

  test('remove forgets only that plugin', () async {
    await store.write(drop('org.example.a', DateTime.utc(2026, 1, 1)));
    await store.write(drop('org.example.b', DateTime.utc(2026, 1, 1)));
    await store.remove('org.example.a');
    await store.remove('org.example.a');
    expect(await store.read('org.example.a'), isNull);
    expect(await store.read('org.example.b'), isNotNull);
  });

  test('a stored reason this build does not know reads as none, and a '
      'reason that does not survive restarts is never read back', () async {
    await db.customStatement(
      "INSERT INTO plugin_suspensions VALUES ('org.example.a', 'future', 1)",
    );
    await db.customStatement(
      "INSERT INTO plugin_suspensions VALUES ('org.example.b', "
      "'repeated-faults', 1)",
    );
    expect(await store.read('org.example.a'), isNull);
    expect(await store.read('org.example.b'), isNull);
  });

  test('the in-memory store keeps the same interface', () async {
    final memory = InMemorySuspensionStore();
    await memory.write(drop('org.example.a', DateTime.utc(2026, 1, 1)));
    expect(await memory.read('org.example.a'), isNotNull);
    await memory.remove('org.example.a');
    expect(await memory.read('org.example.a'), isNull);
  });
}
