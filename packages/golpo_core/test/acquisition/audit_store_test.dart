import 'package:drift/native.dart';
import 'package:golpo_core/acquisition/testing.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

/// Stands in for the plugin log's `SecretRedactor.redactText` (the host test
/// `acquisition_audit_redaction_test.dart` uses the real one).
String _redact(String pluginId, String text) =>
    text.replaceAll(RegExp(r'Bearer \S+'), 'Bearer [redacted]');

const _denied = [
  'token',
  'secret',
  'cookie',
  'authorization',
  'password',
  'header',
];

void main() {
  test('the table has no column that could hold a secret', () async {
    final db = LibraryDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final columns = db.acquisitionAttempts.$columns.map((c) => c.name);
    expect(columns, isNotEmpty);
    for (final name in columns) {
      for (final word in _denied) {
        expect(name, isNot(contains(word)), reason: 'column $name');
      }
    }
    // The column list is exactly the audited facts.
    expect(columns.toList(), [
      'id',
      'plugin_id',
      'plugin_name',
      'source_id',
      'title',
      'method',
      'credit_cost',
      'confirmation_kind',
      'outcome',
      'error_code',
      'error_message',
      'started_at',
      'finished_at',
      'library_book_id',
    ]);
    // The real database agrees with the Dart table.
    final real = await db
        .customSelect('PRAGMA table_info(acquisition_attempts)')
        .get();
    expect([for (final r in real) r.read<String>('name')], columns.toList());
  });

  test('the table has no foreign key', () async {
    final db = LibraryDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final keys = await db
        .customSelect('PRAGMA foreign_key_list(acquisition_attempts)')
        .get();
    expect(keys, isEmpty);
  });

  test('records survive deleting the plugin registry rows', () async {
    final db = LibraryDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    // A stand-in for the plugin host's registry tables (the host keeps its
    // own `plugin_*` tables in this database).
    await db.customStatement(
      'CREATE TABLE plugin_installs (plugin_id TEXT NOT NULL PRIMARY KEY)',
    );
    await db.customStatement(
      "INSERT INTO plugin_installs (plugin_id) VALUES ('test.account.credit')",
    );
    final store = DriftAcquisitionAuditStore(
      db,
      redact: (_, t) => t,
      newId: () => 'a1',
    );
    final a = await store.start(
      pluginId: 'test.account.credit',
      pluginName: 'Credit Store',
      sourceId: 'dracula',
      title: 'Dracula',
      creditCost: 1,
    );
    await store.complete(a.id, libraryBookId: 'book-1');

    await db.customStatement('PRAGMA foreign_keys = ON');
    await db.customStatement('DELETE FROM plugin_installs');
    await db.customStatement('DROP TABLE plugin_installs');

    final kept = await store.list(pluginId: 'test.account.credit');
    expect(kept, hasLength(1));
    expect(kept.single.pluginName, 'Credit Store');
    expect(kept.single.title, 'Dracula');
    expect(kept.single.outcome, AcquisitionOutcome.completed);
  });

  group('Drift store', () => _storeTests(_drift));
  group('in-memory fake', () => _storeTests(_memory));
}

typedef _Make = Future<AcquisitionAuditStore> Function(
  DateTime Function() clock,
  String Function() newId,
);

Future<AcquisitionAuditStore> _drift(
  DateTime Function() clock,
  String Function() newId,
) async {
  final db = LibraryDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  return DriftAcquisitionAuditStore(
    db,
    redact: _redact,
    newId: newId,
    clock: clock,
  );
}

Future<AcquisitionAuditStore> _memory(
  DateTime Function() clock,
  String Function() newId,
) async =>
    InMemoryAcquisitionAuditStore(redact: _redact, newId: newId, clock: clock);

void _storeTests(_Make make) {
  late AcquisitionAuditStore store;
  var now = DateTime.utc(2026, 3, 5, 10);
  var counter = 0;

  Future<AcquisitionAttempt> start({
    String pluginId = 'test.account.credit',
    String sourceId = 'dracula',
    String title = 'Dracula',
  }) => store.start(
    pluginId: pluginId,
    pluginName: 'Credit Store',
    sourceId: sourceId,
    title: title,
    creditCost: 1,
  );

  setUp(() async {
    now = DateTime.utc(2026, 3, 5, 10);
    counter = 0;
    store = await make(() => now, () => 'a${++counter}');
  });

  test('a started attempt is pending with the audited facts', () async {
    final a = await start();
    expect(a.id, 'a1');
    expect(a.outcome, AcquisitionOutcome.pending);
    expect(a.pluginName, 'Credit Store');
    expect(a.method, 'credit');
    expect(a.creditCost, 1);
    expect(a.confirmationKind, 'sheet');
    expect(a.startedAt, now);
    expect(a.finishedAt, isNull);
    expect(await store.find('a1'), isNotNull);
    expect(await store.find('missing'), isNull);
  });

  test('completed keeps the library book id', () async {
    final a = await start();
    now = now.add(const Duration(minutes: 1));
    final done = await store.complete(a.id, libraryBookId: 'book-1');
    expect(done.outcome, AcquisitionOutcome.completed);
    expect(done.libraryBookId, 'book-1');
    expect(done.finishedAt, now);
    expect(done.startedAt, a.startedAt);
    expect((await store.find(a.id))!.libraryBookId, 'book-1');
  });

  test('failed keeps the code and the message', () async {
    final a = await start();
    final f = await store.fail(
      a.id,
      errorCode: 'not-entitled',
      errorMessage: 'No credits left',
    );
    expect(f.outcome, AcquisitionOutcome.failed);
    expect(f.errorCode, 'not-entitled');
    expect(f.errorMessage, 'No credits left');
  });

  test('cancelled, unknown and unverified are recorded', () async {
    final c = await store.cancel((await start()).id);
    expect(c.outcome, AcquisitionOutcome.cancelled);
    final u = await store.resolve(
      (await start()).id,
      AcquisitionOutcome.unknown,
      errorCode: 'plugin-fault',
    );
    expect(u.outcome, AcquisitionOutcome.unknown);
    expect(u.errorCode, 'plugin-fault');
    final v = await store.resolve(
      (await start()).id,
      AcquisitionOutcome.unverified,
    );
    expect(v.outcome, AcquisitionOutcome.unverified);
  });

  test('pending and unknown attempts can still complete later', () async {
    final u = await store.resolve(
      (await start()).id,
      AcquisitionOutcome.unknown,
    );
    final done = await store.complete(u.id, libraryBookId: 'b');
    expect(done.outcome, AcquisitionOutcome.completed);
  });

  test('a final attempt cannot change and pending is not a target', () async {
    final a = await start();
    await store.cancel(a.id);
    await expectLater(store.complete(a.id), throwsStateError);
    await expectLater(store.complete('missing'), throwsStateError);
    final b = await start();
    await expectLater(
      store.resolve(b.id, AcquisitionOutcome.pending),
      throwsArgumentError,
    );
  });

  test('lists newest first, all, per plugin and per book', () async {
    Future<void> at(int minute, String plugin, String book) async {
      now = DateTime.utc(2026, 3, 5, 10, minute);
      await start(pluginId: plugin, sourceId: book, title: book);
    }

    await at(1, 'p1', 'bookA');
    await at(3, 'p2', 'bookA');
    await at(2, 'p1', 'bookB');
    await at(3, 'p1', 'bookA'); // same minute as a2: later insert is newer

    List<String> ids(List<AcquisitionAttempt> l) => [for (final a in l) a.id];
    expect(ids(await store.list()), ['a4', 'a2', 'a3', 'a1']);
    expect(ids(await store.list(pluginId: 'p1')), ['a4', 'a3', 'a1']);
    expect(ids(await store.list(sourceId: 'bookA')), ['a4', 'a2', 'a1']);
    expect(ids(await store.list(pluginId: 'p1', sourceId: 'bookA')), [
      'a4',
      'a1',
    ]);
    expect(await store.list(pluginId: 'nobody'), isEmpty);
  });

  test('a bearer token in a message is redacted before storage', () async {
    final a = await start(title: 'Dracula Bearer abc123def456');
    final f = await store.fail(
      a.id,
      errorCode: 'plugin-fault',
      errorMessage: 'GET failed with Authorization: Bearer sk-live-999999',
    );
    final all = [
      (await store.find(a.id))!,
      f,
      ...await store.list(),
    ].map((x) => '${x.title} ${x.errorCode} ${x.errorMessage}').join('\n');
    expect(all, isNot(contains('sk-live-999999')));
    expect(all, isNot(contains('abc123def456')));
    expect(all, contains('Bearer [redacted]'));
  });

  test('a very long message is cut', () async {
    final a = await start();
    final f = await store.fail(
      a.id,
      errorCode: 'plugin-fault',
      errorMessage: 'x' * 5000,
    );
    expect(f.errorMessage!.length, maxAuditMessageChars);
  });
}
