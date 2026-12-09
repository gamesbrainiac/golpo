import 'dart:io';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

void main() {
  late LibraryDatabase db;
  late DriftSettingsStore store;

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = LibraryDatabase(NativeDatabase.memory());
    store = DriftSettingsStore(db);
  });
  tearDown(() => db.close());

  Future<void> insertRaw(String key, String value) => db
      .into(db.settings)
      .insert(SettingsCompanion.insert(key: key, value: value));

  Future<Map<String, String>> rawRows() async => {
    for (final row in await db.select(db.settings).get()) row.key: row.value,
  };

  group('typed round trips', () {
    test('string', () async {
      await store.setString('sort.order', 'title');
      expect(await store.getString('sort.order'), 'title');
    });

    test('the empty string is a valid value', () async {
      await store.setString('filter.text', '');
      expect(await store.getString('filter.text'), '');
    });

    test('int', () async {
      await store.setInt('grid.columns', -3);
      expect(await store.getInt('grid.columns'), -3);
    });

    test('bool', () async {
      await store.setBool('theme.dark', false);
      expect(await store.getBool('theme.dark'), isFalse);
      await store.setBool('theme.dark', true);
      expect(await store.getBool('theme.dark'), isTrue);
    });

    test('double', () async {
      await store.setDouble('ui.scale', 1.25);
      expect(await store.getDouble('ui.scale'), 1.25);
    });

    test('a missing key reads as null', () async {
      expect(await store.getString('nope'), isNull);
      expect(await store.getInt('nope'), isNull);
      expect(await store.getBool('nope'), isNull);
      expect(await store.getDouble('nope'), isNull);
    });

    test(
      'an unparseable value reads as null from typed getters only',
      () async {
        await store.setString('volume', 'loud');
        expect(await store.getInt('volume'), isNull);
        expect(await store.getBool('volume'), isNull);
        expect(await store.getDouble('volume'), isNull);
        expect(await store.getString('volume'), 'loud');
      },
    );

    test('a non-finite double is not stored', () async {
      await expectLater(
        store.setDouble('ui.scale', double.nan),
        throwsArgumentError,
      );
      await expectLater(
        store.setDouble('ui.scale', double.infinity),
        throwsArgumentError,
      );
      await insertRaw('ui.scale', 'NaN');
      expect(await store.getDouble('ui.scale'), isNull);
    });
  });

  test('overwrite keeps a single row', () async {
    await store.setString('k', 'one');
    await store.setString('k', 'two');
    expect(await store.getString('k'), 'two');
    expect(await rawRows(), {'k': 'two'});
  });

  test('remove deletes only that key', () async {
    await store.setString('a', '1');
    await store.setString('b', '2');
    await store.remove('a');
    expect(await store.getString('a'), isNull);
    expect(await rawRows(), {'b': '2'});
    await store.remove('missing');
    expect(await rawRows(), {'b': '2'});
  });

  test('unknown keys survive writes, removes and reads unchanged', () async {
    await insertRaw('future.layout', '{"v":2,"grid":[1,2]}');
    await insertRaw('future.flag', '');
    await store.setString('known', 'x');
    final before = await rawRows();

    await store.setString('known', 'y');
    await store.setString('other', 'z');
    await store.setInt('count', 4);
    await store.remove('other');
    await store.readAll();

    final after = await rawRows();
    expect(after['future.layout'], '{"v":2,"grid":[1,2]}');
    expect(after['future.flag'], '');
    expect(after['known'], 'y');
    expect(before.keys.toSet().difference(after.keys.toSet()), isEmpty);
    expect(await store.readAll(), after);
    expect(await store.readAll(), containsPair('future.flag', ''));
  });

  test('readAll returns every row, including unknown keys', () async {
    await store.setString('known', 'v');
    await insertRaw('future.key', 'w');
    expect(await store.readAll(), {'known': 'v', 'future.key': 'w'});
  });

  test('watchString emits the current value and then each change', () async {
    final seen = <String?>[];
    final subscription = store.watchString('theme').listen(seen.add);
    await pumpEventQueue();
    await store.setString('theme', 'dark');
    await pumpEventQueue();
    await store.setString('theme', 'light');
    await pumpEventQueue();
    await store.remove('theme');
    await pumpEventQueue();
    await subscription.cancel();
    expect(seen.first, isNull);
    expect(seen.last, isNull);
    expect(seen, containsAllInOrder([null, 'dark', 'light', null]));
  });

  group('invalid keys', () {
    final invalid = <String, String>{
      'empty': '',
      'too long': 'k' * (maxSettingKeyLength + 1),
      'newline': 'a\nb',
      'tab': 'a\tb',
      'NUL': 'a\u0000b',
      'DEL': 'a\u007Fb',
    };
    for (final entry in invalid.entries) {
      test('${entry.key} throws ArgumentError on every operation', () async {
        final key = entry.value;
        await expectLater(store.setString(key, 'v'), throwsArgumentError);
        await expectLater(store.getString(key), throwsArgumentError);
        await expectLater(store.remove(key), throwsArgumentError);
        expect(() => store.watchString(key), throwsArgumentError);
      });
    }

    test('a key of exactly the maximum length is accepted', () async {
      final key = 'k' * maxSettingKeyLength;
      await store.setString(key, 'v');
      expect(await store.getString(key), 'v');
    });
  });

  test('values survive closing and reopening a file-backed database', () async {
    final dir = Directory.systemTemp.createTempSync('golpo_settings_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/library.sqlite');

    final first = LibraryDatabase(NativeDatabase(file));
    final firstStore = DriftSettingsStore(first);
    await firstStore.setString('text', 'hello');
    await firstStore.setInt('int', 7);
    await firstStore.setBool('bool', true);
    await firstStore.setDouble('double', 0.5);
    await first
        .into(first.settings)
        .insert(SettingsCompanion.insert(key: 'future.key', value: 'kept'));
    await first.close();

    final second = LibraryDatabase(NativeDatabase(file));
    addTearDown(second.close);
    final secondStore = DriftSettingsStore(second);
    expect(await secondStore.getString('text'), 'hello');
    expect(await secondStore.getInt('int'), 7);
    expect(await secondStore.getBool('bool'), isTrue);
    expect(await secondStore.getDouble('double'), 0.5);
    expect(await secondStore.readAll(), containsPair('future.key', 'kept'));
  });
}
