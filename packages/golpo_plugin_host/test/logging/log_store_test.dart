import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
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

PluginLogEntry _entry(
  String message, {
  String plugin = 'p1',
  PluginLogLevel level = PluginLogLevel.info,
  Map<String, Object?>? fields,
  int? callId,
  String? entryPoint,
  bool fromHost = false,
}) => PluginLogEntry(
  pluginId: plugin,
  time: DateTime.utc(2000),
  level: level,
  message: message,
  fields: fields,
  callId: callId,
  entryPoint: entryPoint,
  fromHost: fromHost,
);

/// A test redactor standing in for task 2.11's.
PluginLogEntry _redact(PluginLogEntry e) => PluginLogEntry(
  pluginId: e.pluginId,
  time: e.time,
  level: e.level,
  message: e.message.replaceAll('SECRET', '[redacted]'),
  fields: e.fields == null
      ? null
      : {
          for (final MapEntry(:key, :value) in e.fields!.entries)
            key: value is String
                ? value.replaceAll('SECRET', '[redacted]')
                : value,
        },
  callId: e.callId,
  entryPoint: e.entryPoint,
  fromHost: e.fromHost,
);

/// Adds [count] entries, flushing every 100 so the buffer never overflows.
Future<void> _fill(
  PluginLogStore store,
  int count,
  PluginLogEntry Function(int i) build,
) async {
  for (var i = 0; i < count; i++) {
    store.add(build(i));
    if (i % 100 == 99) await store.flush();
  }
  await store.flush();
}

void main() {
  late LibraryDatabase db;
  late FakeClock clock;

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = LibraryDatabase(NativeDatabase.memory());
    clock = FakeClock();
    for (final step in pluginLibraryFeature().steps) {
      await step.apply(_Ctx(db));
    }
  });
  tearDown(() => db.close());

  PluginLogStore open({LogRedactor? redactor}) => PluginLogStore(
    db,
    secrets: InMemorySecretRegistry(),
    clock: clock,
    extraRedactor: redactor,
  );

  Future<int> rawCount([String? plugin]) async {
    final rows = await db
        .customSelect(
          plugin == null
              ? 'SELECT COUNT(*) AS n FROM plugin_logs'
              : "SELECT COUNT(*) AS n FROM plugin_logs WHERE plugin_id = '$plugin'",
        )
        .get();
    return rows.single.read<int>('n');
  }

  test('the feature registers with the library registry', () {
    final registry = LibraryFeatureRegistry()..register(pluginLibraryFeature());
    expect(registry.isEnabled(pluginFeatureId), isTrue);
    expect(registry.features.single.tables, [
      'plugin_logs',
      'plugin_kv',
      'plugin_key_pins',
      'plugin_cookies',
      'plugin_installs',
      'plugin_revocation_state',
      'plugin_bundled_seeded',
      'plugin_credit_ledger',
      'plugin_credit_alerts',
      'plugin_settings',
      'plugin_suspensions',
      'plugin_account_cache',
      'plugin_book_metadata',
      'plugin_update_checks',
    ]);
    expect(registry.features.single.backupSections, isEmpty);
  });

  group('round trip', () {
    test('keeps every field including call id and entry point', () async {
      final store = open();
      clock.advance(const Duration(minutes: 5));
      store.add(
        _entry(
          'page 2 loaded',
          level: PluginLogLevel.warn,
          fields: {'page': 2, 'ok': true},
          callId: 7,
          entryPoint: 'search',
        ),
      );
      store.add(_entry('loading', fromHost: true));
      final rows = await store.query('p1');
      expect(rows.map((r) => r.message), ['loading', 'page 2 loaded']);
      final r = rows.last;
      expect(r.level, PluginLogLevel.warn);
      expect(r.fields, {'page': 2, 'ok': true});
      expect(r.callId, 7);
      expect(r.entryPoint, 'search');
      expect(r.fromHost, isFalse);
      expect(r.time, clock.now());
      expect(rows.first.callId, isNull);
      expect(rows.first.entryPoint, isNull);
      expect(rows.first.fields, isNull);
      expect(rows.first.fromHost, isTrue);
      expect(rows.first.id, greaterThan(r.id));
    });

    test('byte size is message plus fields plus the row overhead', () async {
      final store = open();
      store.add(_entry('é' * 10, fields: {'k': 'é'}));
      final r = (await store.query('p1')).single;
      // 'é' is 2 bytes in UTF-8; fields are {"k":"é"}.
      expect(r.sizeBytes, 20 + 10 + logRowOverheadBytes);
      expect((await store.stats('p1')).bytes, r.sizeBytes);
    });
  });

  group('bounds', () {
    test(
      'exactly 1,000 entries are kept, the 1,001st evicts the oldest',
      () async {
        final store = open();
        await _fill(store, maxLogEntriesPerPlugin, (i) => _entry('m$i'));
        expect((await store.stats('p1')).entries, 1000);
        expect((await store.query('p1', limit: 2000)).last.message, 'm0');
        store.add(_entry('m1000'));
        final rows = await store.query('p1', limit: 2000);
        expect(rows, hasLength(1000));
        expect(rows.first.message, 'm1000');
        expect(rows.last.message, 'm1');
      },
    );

    test('5,000 entries leave the most recent 1,000', () async {
      final store = open();
      await _fill(store, 5000, (i) => _entry('m$i'));
      final rows = await store.query('p1', limit: 2000);
      expect(rows, hasLength(1000));
      expect(rows.first.message, 'm4999');
      expect(rows.last.message, 'm4000');
      expect(await rawCount(), 1000);
    });

    test('exactly 512 KB is kept, one byte more evicts the oldest', () async {
      final store = open();
      // 1,984 + 64 overhead = 2,048 bytes; 256 of them are 524,288 bytes.
      final body = 'a' * (2048 - logRowOverheadBytes);
      for (var i = 0; i < 256; i++) {
        store.add(_entry(body));
      }
      var stats = await store.stats('p1');
      expect(stats.entries, 256);
      expect(stats.bytes, maxLogBytesPerPlugin);
      store.add(_entry('b'));
      stats = await store.stats('p1');
      expect(stats.entries, 256);
      expect(stats.bytes, lessThanOrEqualTo(maxLogBytesPerPlugin));
      final rows = await store.query('p1', limit: 2000);
      expect(rows.first.message, 'b');
      expect(rows.where((r) => r.message == body), hasLength(255));
    });

    test('a large entry evicts as many old ones as it needs', () async {
      final store = open();
      final body = 'a' * (2048 - logRowOverheadBytes);
      for (var i = 0; i < 256; i++) {
        store.add(_entry(body));
      }
      // 2,000 characters of 3-byte text: 6,000 + 64 bytes, three old rows go.
      store.add(_entry('€' * maxLogMessageChars));
      final stats = await store.stats('p1');
      expect(stats.bytes, lessThanOrEqualTo(maxLogBytesPerPlugin));
      expect(stats.entries, 254);
    });

    test('a flood of one plugin never evicts another plugin', () async {
      final store = open();
      store.add(_entry('quiet 1', plugin: 'quiet'));
      store.add(_entry('quiet 2', plugin: 'quiet'));
      await _fill(store, 3000, (i) => _entry('noisy $i', plugin: 'noisy'));
      expect((await store.stats('noisy')).entries, 1000);
      expect((await store.query('quiet')).map((r) => r.message), [
        'quiet 2',
        'quiet 1',
      ]);
    });

    test('bounds hold after every flush', () async {
      final store = open();
      for (var round = 0; round < 15; round++) {
        for (var i = 0; i < 100; i++) {
          store.add(_entry('x' * 1500));
        }
        await store.flush();
        final s = await store.stats('p1');
        expect(s.entries, lessThanOrEqualTo(maxLogEntriesPerPlugin));
        expect(s.bytes, lessThanOrEqualTo(maxLogBytesPerPlugin));
      }
    });
  });

  group('buffering', () {
    test('add never blocks and memory stays bounded under a flood', () async {
      final store = open();
      var peak = 0;
      for (var i = 0; i < 20000; i++) {
        store.add(_entry('flood $i'));
        if (store.bufferedEntries > peak) peak = store.bufferedEntries;
      }
      expect(peak, lessThanOrEqualTo(maxBufferedLogEntries));
      expect(store.droppedByOverflow, greaterThan(0));
      await store.flush();
      final rows = await store.query('p1', limit: 2000);
      expect(rows.length, lessThanOrEqualTo(maxLogEntriesPerPlugin));
      expect(
        rows.where((r) => r.fromHost && r.message.contains('dropped')),
        isNotEmpty,
      );
      expect(rows.first.fromHost, isTrue);
      expect(rows.first.message, startsWith('19500 log entries'));
      expect(rows[1].message, 'flood 19999');
    });

    test('the delayed flush runs on the fake clock', () async {
      final store = open();
      store.add(_entry('later'));
      expect(await rawCount(), 0);
      clock.advance(logFlushDelay - const Duration(milliseconds: 1));
      await pumpEventQueue();
      expect(await rawCount(), 0);
      clock.advance(const Duration(milliseconds: 1));
      await pumpEventQueue();
      expect(await rawCount(), 1);
      await store.dispose();
    });

    test('dispose flushes what is buffered and stops accepting', () async {
      final store = open();
      store.add(_entry('one'));
      store.add(_entry('two'));
      await store.dispose();
      expect(await rawCount(), 2);
      store.add(_entry('three'));
      await store.flush();
      expect(await rawCount(), 2);
      await store.dispose();
    });
  });

  group('defensive handling', () {
    test('an oversized message is truncated again', () async {
      final store = open();
      store.add(_entry('a' * 10000));
      final r = (await store.query('p1')).single;
      expect(r.message.length, maxLogMessageChars);
      expect(r.message, endsWith('…'));
    });

    test('oversized fields are dropped and the message says so', () async {
      final store = open();
      store.add(_entry('hi', fields: {'k': 'v' * 5000}));
      final r = (await store.query('p1')).single;
      expect(r.fieldsJson, isNull);
      expect(r.message, 'hi [fields omitted]');
    });

    test('fields that are not JSON are dropped', () async {
      final store = open();
      store.add(_entry('hi', fields: {'k': Object()}));
      final r = (await store.query('p1')).single;
      expect(r.fieldsJson, isNull);
      expect(r.message, 'hi [fields omitted]');
    });

    test('invalid UTF-16 is replaced and a pair is never split', () async {
      final store = open();
      store.add(_entry('a\uD800b\uDC00c 😀'));
      store.add(_entry('${'a' * (maxLogMessageChars - 2)}😀😀'));
      final rows = await store.query('p1');
      expect(rows.last.message, 'a�b�c 😀');
      final cut = rows.first.message;
      expect(cut.length, lessThanOrEqualTo(maxLogMessageChars));
      expect(cut, endsWith('…'));
      expect(cut.contains('�'), isFalse);
    });

    test('a failing database is counted and never thrown', () async {
      final store = open();
      store.add(_entry('before'));
      await store.flush();
      await db.close();
      store.add(_entry('after 1'));
      store.add(_entry('after 2'));
      await store.flush();
      expect(store.failedWrites, 1);
      expect(store.lostEntries, 2);
      expect(store.bufferedEntries, 0);
      await store.dispose();
    });
  });

  group('reads', () {
    test('pages newest first with a cursor', () async {
      final store = open();
      for (var i = 0; i < 25; i++) {
        store.add(_entry('m$i'));
      }
      final first = await store.query('p1', limit: 10);
      expect(first.map((r) => r.message), [
        for (var i = 24; i >= 15; i--) 'm$i',
      ]);
      final second = await store.query(
        'p1',
        limit: 10,
        beforeId: first.last.id,
      );
      expect(second.map((r) => r.message), [
        for (var i = 14; i >= 5; i--) 'm$i',
      ]);
      final third = await store.query(
        'p1',
        limit: 10,
        beforeId: second.last.id,
      );
      expect(third, hasLength(5));
    });

    test('filters by level and by call id', () async {
      final store = open();
      store.add(_entry('d', level: PluginLogLevel.debug, callId: 1));
      store.add(_entry('i', callId: 1));
      store.add(_entry('w', level: PluginLogLevel.warn, callId: 2));
      store.add(_entry('e', level: PluginLogLevel.error, callId: 2));
      expect(
        (await store.query(
          'p1',
          levels: {PluginLogLevel.warn, PluginLogLevel.error},
        )).map((r) => r.message),
        ['e', 'w'],
      );
      expect((await store.query('p1', callId: 1)).map((r) => r.message), [
        'i',
        'd',
      ]);
      expect(
        (await store.query(
          'p1',
          callId: 2,
          levels: {PluginLogLevel.warn},
        )).map((r) => r.message),
        ['w'],
      );
      expect(await store.query('p1', levels: {}), isEmpty);
    });

    test('watch emits the current page and again after changes', () async {
      final store = open();
      final emissions = <List<String>>[];
      final sub = store
          .watch('p1')
          .listen((rows) => emissions.add([for (final r in rows) r.message]));
      await pumpEventQueue();
      expect(emissions, [<String>[]]);
      store.add(_entry('one'));
      store.add(_entry('other', plugin: 'p2'));
      await store.flush();
      await pumpEventQueue();
      expect(emissions.last, ['one']);
      await store.clear('p1');
      await pumpEventQueue();
      expect(emissions.last, isEmpty);
      final count = emissions.length;
      store.add(_entry('only p2', plugin: 'p2'));
      await store.flush();
      await pumpEventQueue();
      expect(emissions, hasLength(count));
      await sub.cancel();
      await store.dispose();
    });
  });

  group('removal', () {
    test('clear removes one plugin only', () async {
      final store = open();
      store.add(_entry('a'));
      store.add(_entry('b', plugin: 'p2'));
      await store.clear('p1');
      expect(await store.query('p1'), isEmpty);
      expect(await store.query('p2'), hasLength(1));
    });

    test('deleteForPlugin removes stored and buffered entries', () async {
      final store = open();
      store.add(_entry('stored'));
      await store.flush();
      store.add(_entry('buffered'));
      store.add(_entry('other', plugin: 'p2'));
      await store.deleteForPlugin('p1');
      await store.flush();
      expect(await rawCount('p1'), 0);
      expect(await rawCount('p2'), 1);
    });
  });

  group('redaction seam', () {
    test('is applied before anything reaches the table', () async {
      final store = open(redactor: _redact);
      store.add(_entry('token SECRET', fields: {'auth': 'SECRET'}));
      await store.flush();
      final raw = await db
          .customSelect('SELECT message, fields FROM plugin_logs')
          .getSingle();
      expect(raw.read<String>('message'), 'token [redacted]');
      expect(raw.read<String>('fields'), '{"auth":"[redacted]"}');
    });

    test('is applied again on export, oldest first', () async {
      final store = open();
      store.add(_entry('one SECRET'));
      store.add(_entry('two'));
      await store.flush();
      final exporting = PluginLogStore(
        db,
        secrets: InMemorySecretRegistry(),
        clock: clock,
        extraRedactor: _redact,
      );
      final out = await exporting.export('p1');
      expect(out.map((r) => r.message), ['one [redacted]', 'two']);
    });

    test('a throwing redactor withholds the entry', () async {
      final store = open(redactor: (_) => throw StateError('boom'));
      store.add(_entry('SECRET', fields: {'k': 'SECRET'}));
      final r = (await store.query('p1')).single;
      expect(r.message, isNot(contains('SECRET')));
      expect(r.fieldsJson, isNull);
      expect(r.fromHost, isTrue);
    });
  });
}
