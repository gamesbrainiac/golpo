import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/src/runtime/host_work.dart';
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

/// What the plugin receives: a large answer comes already encoded.
Object? _value(Object? answer) => answer is EncodedHostResult
    ? (jsonDecode(answer.json) as List).single
    : answer;

void main() {
  late LibraryDatabase db;
  late PluginStorageService storage;
  late HostServiceRouter router;

  void open() {
    storage = PluginStorageService(db);
    router = HostServiceRouter()..addAll(storage.hostMembers);
  }

  Future<Object?> call(
    String plugin,
    String member,
    List<Object?> args,
  ) async => _value(await router.dispatch(_request(plugin, member, args)));

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = LibraryDatabase(NativeDatabase.memory());
    for (final step in pluginLibraryFeature().steps) {
      await step.apply(_Ctx(db));
    }
    open();
  });
  tearDown(() => db.close());

  group('values', () {
    test('every JSON value type round trips', () async {
      final values = <Object?>[
        null,
        true,
        false,
        0,
        -7,
        9007199254740991,
        1.5,
        '',
        'text with "quotes", \\ and \n newline',
        '🙂 and é',
        <Object?>[],
        [1, 'a', null, <Object?>[]],
        <String, Object?>{},
        {
          'a': 1,
          'b': {
            'c': [true, null, 'x'],
          },
        },
      ];
      for (var i = 0; i < values.length; i++) {
        await call('p', 'storage.set', ['k$i', values[i]]);
      }
      for (var i = 0; i < values.length; i++) {
        expect(await call('p', 'storage.get', ['k$i']), values[i]);
      }
    });

    test('get returns a fresh value each time', () async {
      await call('p', 'storage.set', [
        'k',
        {
          'list': [1],
        },
      ]);
      final first =
          (await call('p', 'storage.get', ['k']))! as Map<String, Object?>;
      (first['list']! as List<Object?>).add(2);
      expect(await call('p', 'storage.get', ['k']), {
        'list': [1],
      });
    });

    test('a missing key is null', () async {
      expect(await call('p', 'storage.get', ['nope']), isNull);
    });

    test('set overwrites and remove deletes', () async {
      await call('p', 'storage.set', ['k', 'one']);
      await call('p', 'storage.set', ['k', 'two']);
      expect(await call('p', 'storage.get', ['k']), 'two');
      expect(await call('p', 'storage.keys', []), ['k']);
      expect(await call('p', 'storage.remove', ['k']), isNull);
      expect(await call('p', 'storage.get', ['k']), isNull);
      // Removing an absent key is not an error.
      expect(await call('p', 'storage.remove', ['k']), isNull);
    });

    test('values that are not JSON are refused', () async {
      for (final bad in <Object?>[
        double.nan,
        double.infinity,
        DateTime(2000),
        {1: 'x'},
        '\ud800',
        ['ok', '\udc00'],
      ]) {
        final e = await _failure(call('p', 'storage.set', ['k', bad]));
        expect(e.code, 'plugin-fault');
        expect(e.reason, 'invalid-argument');
      }
      expect(await call('p', 'storage.keys', []), isEmpty);
    });

    test('values nested deeper than the sandbox limit are refused', () async {
      Object? nested = 1;
      for (var i = 0; i < maxPluginValueDepth + 2; i++) {
        nested = [nested];
      }
      final e = await _failure(call('p', 'storage.set', ['k', nested]));
      expect(e.reason, 'invalid-argument');
    });
  });

  group('keys', () {
    test('keys come back in code unit order', () async {
      for (final k in ['b', 'B', 'a', '￮', '🙂', '10', '9', 'é']) {
        await call('p', 'storage.set', [k, 1]);
      }
      // U+FFEE sorts before the surrogate pair of U+1F642 by code units
      // (0xFFEE > 0xD83D, so the emoji comes first).
      expect(await call('p', 'storage.keys', []), [
        '10',
        '9',
        'B',
        'a',
        'b',
        'é',
        '🙂',
        '￮',
      ]);
    });

    test('keys are case-sensitive and stored exactly', () async {
      await call('p', 'storage.set', ['Key', 1]);
      await call('p', 'storage.set', ['key', 2]);
      await call('p', 'storage.set', [' key ', 3]);
      expect(await call('p', 'storage.get', ['Key']), 1);
      expect(await call('p', 'storage.get', ['key']), 2);
      expect(await call('p', 'storage.get', [' key ']), 3);
      expect(await call('p', 'storage.get', ['KEY']), isNull);
    });

    test('length boundaries: 255, 256 pass; 257 and empty fail', () async {
      for (final n in [1, 255, 256]) {
        await call('p', 'storage.set', ['k' * n, n]);
        expect(await call('p', 'storage.get', ['k' * n]), n);
      }
      for (final bad in ['k' * 257, '']) {
        for (final member in ['storage.get', 'storage.remove']) {
          final e = await _failure(call('p', member, [bad]));
          expect((e.code, e.reason), ('plugin-fault', 'invalid-argument'));
        }
        final e = await _failure(call('p', 'storage.set', [bad, 1]));
        expect(e.reason, 'invalid-argument');
      }
      // Characters count as UTF-16 code units: 128 emoji are 256 units.
      await call('p', 'storage.set', ['🙂' * 128, 1]);
      final e = await _failure(call('p', 'storage.set', ['🙂' * 129, 1]));
      expect(e.reason, 'invalid-argument');
    });

    test('lone surrogates, NUL and non-strings are refused', () async {
      for (final bad in <Object?>[
        '\ud800',
        'a\udc00',
        '\ud83d',
        'a\u0000b',
        1,
        null,
        true,
        ['k'],
        {'k': 1},
      ]) {
        final e = await _failure(call('p', 'storage.get', [bad]));
        expect(e.reason, 'invalid-argument', reason: '$bad');
      }
    });
  });

  group('quota', () {
    /// A value whose entry costs exactly [cost] bytes with a one-byte key.
    String valueCosting(int cost) =>
        'x' * (cost - 1 - storageEntryOverheadBytes - 2);

    test('the accounting is key + JSON value + overhead', () async {
      await call('p', 'storage.set', ['é', 'ab']);
      // 2 (é) + 4 ("ab" with quotes) + overhead.
      expect(await storage.usedBytes('p'), 2 + 4 + storageEntryOverheadBytes);
    });

    test('exactly 1 MB fits, one byte more does not', () async {
      // Two entries: one of 600000 bytes, one filling the rest exactly.
      await call('p', 'storage.set', ['a', valueCosting(600000)]);
      const rest = pluginStorageQuotaBytes - 600000;
      await call('p', 'storage.set', ['b', valueCosting(rest)]);
      expect(await storage.usedBytes('p'), pluginStorageQuotaBytes);

      final over = await _failure(call('p', 'storage.set', ['c', 1]));
      expect((over.code, over.reason), ('plugin-fault', 'storage-quota'));
      expect(await storage.usedBytes('p'), pluginStorageQuotaBytes);

      // One byte more on b fails and changes nothing.
      final grow = await _failure(
        call('p', 'storage.set', ['b', valueCosting(rest + 1)]),
      );
      expect(grow.reason, 'storage-quota');
      expect(
        (await call('p', 'storage.get', ['b']))! as String,
        valueCosting(rest),
      );
    });

    test('a single value above the quota is refused', () async {
      final e = await _failure(
        call('p', 'storage.set', ['big', 'x' * pluginStorageQuotaBytes]),
      );
      expect(e.reason, 'storage-quota');
      expect(await call('p', 'storage.keys', []), isEmpty);
    });

    test('replacing a value counts only the difference', () async {
      await call('p', 'storage.set', ['a', valueCosting(900000)]);
      // Replacing 900000 bytes with 1000000 fits although 1.9 MB in total
      // would not.
      await call('p', 'storage.set', ['a', valueCosting(1000000)]);
      expect(await storage.usedBytes('p'), 1000000);
      // Shrinking frees the room again.
      await call('p', 'storage.set', ['a', 'small']);
      await call('p', 'storage.set', ['b', valueCosting(900000)]);
    });

    test('removing frees quota', () async {
      await call('p', 'storage.set', [
        'a',
        valueCosting(pluginStorageQuotaBytes),
      ]);
      expect(
        (await _failure(call('p', 'storage.set', ['b', 1]))).reason,
        'storage-quota',
      );
      await call('p', 'storage.remove', ['a']);
      await call('p', 'storage.set', ['b', 1]);
    });

    test('quota is per plugin', () async {
      await call('a', 'storage.set', [
        'k',
        valueCosting(pluginStorageQuotaBytes),
      ]);
      await call('b', 'storage.set', [
        'k',
        valueCosting(pluginStorageQuotaBytes),
      ]);
    });

    test('concurrent sets cannot exceed the quota', () async {
      final results = await Future.wait([
        for (var i = 0; i < 10; i++)
          call('p', 'storage.set', ['k$i', valueCosting(300000)]).then<Object?>(
            (_) => 'ok',
            onError: (Object e) => (e as HostCallError).reason,
          ),
      ]);
      expect(results.where((r) => r == 'ok'), hasLength(3));
      expect(results.where((r) => r == 'storage-quota'), hasLength(7));
      expect(
        await storage.usedBytes('p'),
        lessThanOrEqualTo(pluginStorageQuotaBytes),
      );
      expect(await call('p', 'storage.keys', []), hasLength(3));
    });

    test(
      'at most $maxStorageEntries entries; existing keys can change',
      () async {
        for (var i = 0; i < maxStorageEntries; i++) {
          await call('p', 'storage.set', ['k$i', 1]);
        }
        final e = await _failure(call('p', 'storage.set', ['one-more', 1]));
        expect(e.reason, 'storage-quota');
        await call('p', 'storage.set', ['k0', 2]);
        expect(
          await call('p', 'storage.keys', []),
          hasLength(maxStorageEntries),
        );
      },
    );

    test('an error message never contains the value', () async {
      final e = await _failure(
        call('p', 'storage.set', [
          'secret-key',
          'SECRET${'x' * pluginStorageQuotaBytes}',
        ]),
      );
      expect('${e.message} ${e.reason}', isNot(contains('SECRET')));
      expect(e.message, isNot(contains('secret-key')));
    });
  });

  group('isolation and persistence', () {
    test('plugins cannot see each other', () async {
      await call('a', 'storage.set', ['lastPage', 3]);
      expect(await call('b', 'storage.get', ['lastPage']), isNull);
      expect(await call('b', 'storage.keys', []), isEmpty);
      await call('b', 'storage.remove', ['lastPage']);
      expect(await call('a', 'storage.get', ['lastPage']), 3);
      await call('b', 'storage.set', ['lastPage', 9]);
      expect(await call('a', 'storage.get', ['lastPage']), 3);
    });

    test('another plugin id passed as an argument is not an id', () async {
      await call('a', 'storage.set', ['k', 'a-secret']);
      // Extra arguments are refused, not interpreted.
      final e = await _failure(call('b', 'storage.get', ['k', 'a']));
      expect(e.reason, 'invalid-argument');
      // As a key it is just a key in b's own namespace.
      expect(await call('b', 'storage.get', ['a']), isNull);
      expect(
        await call('b', 'storage.get', [
          'a\u0000k',
        ]).onError((_, _) => 'refused'),
        'refused',
      );
      expect(await call('b', 'storage.keys', []), isEmpty);
    });

    test('plugin ids that look alike stay apart', () async {
      await call('org.example', 'storage.set', ['k', 1]);
      await call('org.example.', 'storage.set', ['k', 2]);
      await call('ORG.EXAMPLE', 'storage.set', ['k', 3]);
      expect(await call('org.example', 'storage.get', ['k']), 1);
      expect(await call('org.example.', 'storage.get', ['k']), 2);
      expect(await call('ORG.EXAMPLE', 'storage.get', ['k']), 3);
    });

    test('data survives reopening the store on the same database', () async {
      await call('p', 'storage.set', ['lastPage', '3']);
      open();
      expect(await call('p', 'storage.get', ['lastPage']), '3');
    });

    test('deleteForPlugin wipes one plugin only', () async {
      await call('a', 'storage.set', ['k1', 1]);
      await call('a', 'storage.set', ['k2', 2]);
      await call('b', 'storage.set', ['k1', 3]);
      expect(await storage.deleteForPlugin('a'), 2);
      expect(await call('a', 'storage.keys', []), isEmpty);
      expect(await storage.usedBytes('a'), 0);
      expect(await call('b', 'storage.get', ['k1']), 3);
      expect(await storage.deleteForPlugin('a'), 0);
    });
  });

  group('dispatcher argument validation', () {
    test('wrong argument counts and types are plugin-faults', () async {
      final calls = <(String, List<Object?>)>[
        ('storage.get', []),
        ('storage.get', ['a', 'b']),
        ('storage.set', ['a']),
        ('storage.set', ['a', 1, 2]),
        ('storage.remove', []),
        ('storage.remove', ['a', 'b']),
        ('storage.keys', ['prefix']),
        ('storage.get', [1]),
        ('storage.set', [null, 1]),
      ];
      for (final (member, args) in calls) {
        final e = await _failure(call('p', member, args));
        expect(e.code, 'plugin-fault', reason: '$member $args');
        expect(e.reason, 'invalid-argument', reason: '$member $args');
      }
    });

    test('unknown members are plugin-faults', () async {
      final e = await _failure(call('p', 'storage.clear', []));
      expect((e.code, e.reason), ('plugin-fault', 'unknown-member'));
    });

    test('a router refuses a member routed twice', () {
      expect(() => router.addAll(storage.hostMembers), throwsStateError);
    });

    test('a database failure becomes a generic host error', () async {
      await db.customStatement('DROP TABLE plugin_kv');
      final e = await _failure(call('p', 'storage.get', ['k']));
      expect((e.code, e.reason), ('plugin-fault', 'host-error'));
      expect(e.message, isNot(contains('plugin_kv')));
    });
  });

  group('migration', () {
    test('version 1 with logs becomes version 2 and keeps the logs', () async {
      final fresh = LibraryDatabase(NativeDatabase.memory());
      addTearDown(fresh.close);
      final steps = pluginLibraryFeature().steps;
      expect(steps.map((s) => s.toVersion).take(2), [1, 2]);
      expect(steps[1].name, pluginKvStepName);
      await steps.first.apply(_Ctx(fresh));
      await fresh.customStatement(
        'INSERT INTO plugin_logs (plugin_id, time_us, level, message, '
        'from_host, size_bytes) VALUES (?, ?, ?, ?, ?, ?)',
        ['p', 1, 'info', 'hello', 0, 70],
      );
      await steps[1].apply(_Ctx(fresh));

      final logs = await fresh
          .customSelect('SELECT message FROM plugin_logs')
          .get();
      expect(logs.single.read<String>('message'), 'hello');
      final upgraded = PluginStorageService(fresh);
      await upgraded.set('p', 'k', {'v': 1});
      expect(await upgraded.get('p', 'k'), {'v': 1});
      expect(await upgraded.keys('p'), ['k']);
    });

    test('the feature registers plugin_kv under the plugin prefix', () {
      final feature = pluginLibraryFeature();
      expect(feature.tables, contains('plugin_kv'));
      expect(
        feature.tables.every((t) => t.startsWith('${feature.id}_')),
        isTrue,
      );
    });
  });

  test('stored JSON text is compact and per-plugin', () async {
    await call('p', 'storage.set', [
      'k',
      {
        'a': [1, 2],
      },
    ]);
    final row = await db
        .customSelect("SELECT value FROM plugin_kv WHERE plugin_id = 'p'")
        .getSingle();
    expect(
      row.read<String>('value'),
      jsonEncode({
        'a': [1, 2],
      }),
    );
  });
}
