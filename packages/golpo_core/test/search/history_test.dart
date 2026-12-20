import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:test/test.dart';

import '../support/search_fakes.dart';

void main() {
  group('SearchHistoryStore', () {
    for (final kind in ['drift', 'in-memory']) {
      group(kind, () {
        late FakeClock clock;
        late LibraryDatabase db;
        late _Disk disk;
        late SearchHistoryStore store;

        SearchHistoryStore open() => kind == 'drift'
            ? DriftSearchHistoryStore(
                db,
                settings: DriftSettingsStore(db),
                clock: clock,
              )
            : InMemorySearchHistoryStore(clock: clock, state: disk.state);

        setUp(() {
          clock = FakeClock();
          db = LibraryDatabase(NativeDatabase.memory());
          disk = _Disk();
          store = open();
        });
        tearDown(() => db.close());

        test('lists newest first', () async {
          await store.record('dracula');
          await store.record('emma');
          await store.record('ulysses');
          expect(await store.list(), ['ulysses', 'emma', 'dracula']);
        });

        test('records in the same instant keep their order', () async {
          for (final q in ['aa', 'bb', 'cc']) {
            expect(await store.record(q), isTrue);
          }
          expect(await store.list(), ['cc', 'bb', 'aa']);
        });

        test(
          'a repeat moves to the top once, case and spaces ignored',
          () async {
            for (final q in ['dracula', 'emma', 'ulysses']) {
              await store.record(q);
              clock.advance(const Duration(seconds: 1));
            }
            await store.record('  DRACULA ');
            expect(await store.list(), ['DRACULA', 'ulysses', 'emma']);
            await store.record('Bram   Stoker');
            await store.record('bram stoker');
            expect(await store.list(), [
              'bram stoker',
              'DRACULA',
              'ulysses',
              'emma',
            ]);
          },
        );

        test('diacritics are not folded', () async {
          await store.record('émile');
          await store.record('emile');
          expect(await store.list(), ['emile', 'émile']);
        });

        test('normalises what it stores', () async {
          await store.record('  bram   stoker ');
          expect(await store.list(), ['bram stoker']);
          await store.record('x' * 300);
          expect((await store.list()).first, hasLength(maxQueryLength));
        });

        test('only queries at the 2 character floor are recorded', () async {
          expect(await store.record('a'), isFalse);
          expect(await store.record('   '), isFalse);
          expect(await store.record(' b '), isFalse);
          expect(await store.list(), isEmpty);
          expect(await store.record('ab'), isTrue);
          expect(await store.list(), ['ab']);
        });

        test('keeps the ten most recent and drops the oldest', () async {
          for (var i = 0; i < 12; i++) {
            await store.record('query $i');
            clock.advance(const Duration(seconds: 1));
          }
          final list = await store.list();
          expect(maxRecentSearches, 10);
          expect(list, hasLength(10));
          expect(list.first, 'query 11');
          expect(list.last, 'query 2');
          // A repeat of a kept entry does not push another one out.
          await store.record('query 5');
          expect(await store.list(), hasLength(10));
          expect((await store.list()).first, 'query 5');
          expect(await store.list(), contains('query 2'));
        });

        test('remove deletes one entry, whatever its spelling', () async {
          for (final q in ['dracula', 'emma', 'ulysses']) {
            await store.record(q);
          }
          await store.remove('EMMA ');
          expect(await store.list(), ['ulysses', 'dracula']);
          await store.remove('not there');
          expect(await store.list(), ['ulysses', 'dracula']);
        });

        test('clear empties the list', () async {
          await store.record('dracula');
          await store.clear();
          expect(await store.list(), isEmpty);
          await store.record('emma');
          expect(await store.list(), ['emma']);
        });

        test('history is on by default', () async {
          expect(await store.isEnabled(), isTrue);
        });

        test(
          'turning history off deletes the entries and stops recording',
          () async {
            await store.record('dracula');
            await store.record('emma');
            await store.setEnabled(false);
            expect(await store.isEnabled(), isFalse);
            expect(await store.list(), isEmpty);
            expect(await store.record('carmilla'), isFalse);
            expect(await store.list(), isEmpty);
            await store.setEnabled(true);
            expect(await store.list(), isEmpty, reason: 'nothing comes back');
            expect(await store.record('carmilla'), isTrue);
            expect(await store.list(), ['carmilla']);
          },
        );

        test('survives a restart', () async {
          await store.record('dracula');
          await store.record('emma');
          await store.setEnabled(false);
          await store.setEnabled(true);
          await store.record('ulysses');
          final again = open();
          expect(await again.list(), ['ulysses']);
          await again.setEnabled(false);
          expect(await open().isEnabled(), isFalse);
          expect(await open().record('carmilla'), isFalse);
        });

        test('clear survives a restart', () async {
          await store.record('dracula');
          await store.clear();
          expect(await open().list(), isEmpty);
        });
      });
    }

    test('the drift table stores only the query text and when', () async {
      final clock = FakeClock();
      final db = LibraryDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final store = DriftSearchHistoryStore(
        db,
        settings: DriftSettingsStore(db),
        clock: clock,
      );
      await store.record('Dracula');
      final rows = await db.select(db.recentSearches).get();
      expect(rows.single.query, 'Dracula');
      expect(rows.single.foldKey, 'dracula');
      expect(rows.single.lastUsed, clock.now().microsecondsSinceEpoch);
    });

    test('the settings keys of search stay out of backups', () {
      expect(
        isBackupSettingExcluded(historyEnabledSettingKey, 'false'),
        isTrue,
      );
      expect(
        isBackupSettingExcluded(
          includeInSearchSettingKey('mock-store'),
          'false',
        ),
        isTrue,
      );
      expect(isBackupSettingExcluded('playback.speed', '1.0'), isFalse);
    });
  });

  group('SearchPreferences', () {
    late LibraryDatabase db;
    late DriftSettingsStore settings;

    setUp(() {
      db = LibraryDatabase(NativeDatabase.memory());
      settings = DriftSettingsStore(db);
    });
    tearDown(() => db.close());

    test('every plugin is included until the user switches it off', () async {
      final prefs = await SearchPreferences.load(settings);
      expect(prefs.isIncluded('mock-store'), isTrue);
    });

    test('round trip, and a restart sees the choice', () async {
      final prefs = await SearchPreferences.load(settings);
      await prefs.setIncluded('mock-store', false);
      expect(prefs.isIncluded('mock-store'), isFalse);
      expect(prefs.isIncluded('other'), isTrue);

      final again = await SearchPreferences.load(settings);
      expect(again.isIncluded('mock-store'), isFalse);
      expect(again.isIncluded('other'), isTrue);

      await again.setIncluded('mock-store', true);
      expect(
        (await SearchPreferences.load(settings)).isIncluded('mock-store'),
        isTrue,
      );
      // Back on stores nothing: the default is on.
      expect(await settings.readAll(), isEmpty);
    });

    test('forgetting a removed plugin drops its row', () async {
      final prefs = await SearchPreferences.load(settings);
      await prefs.setIncluded('mock-store', false);
      await prefs.setIncluded('keeper', false);
      await prefs.forgetPlugin('mock-store');
      expect(prefs.isIncluded('mock-store'), isTrue);
      expect(await settings.readAll(), {
        includeInSearchSettingKey('keeper'): 'false',
      });
    });

    test('unknown or malformed values count as included', () async {
      await settings.setString(includeInSearchSettingKey('x'), 'maybe');
      final prefs = await SearchPreferences.load(settings);
      expect(prefs.isIncluded('x'), isTrue);
    });

    test('an excluded plugin is not a query candidate', () async {
      final prefs = await SearchPreferences.load(settings);
      await prefs.setIncluded('off-store', false);
      final clock = FakeClock();
      FakeSearcher fake(SearchSource source) =>
          FakeSearcher(source, clock: clock);
      FakeSearcher plugin(String id) =>
          fake(SearchSource.plugin(id: id, displayName: id));
      final candidates = applyIncludePreferences([
        SearchCandidate.plugin(
          plugin('on-store'),
          enabled: true,
          capabilities: const {PluginCapability.search},
        ),
        SearchCandidate.plugin(
          plugin('off-store'),
          enabled: true,
          capabilities: const {PluginCapability.search},
        ),
        SearchCandidate.library(fake(SearchSource.library)),
      ], prefs);
      expect(
        [for (final c in candidates) c.searcher.source.id],
        ['on-store', 'off-store', SearchSource.library.id],
      );
      expect([for (final c in candidates) c.isEligible], [true, false, true]);
    });
  });
}

/// State shared by in-memory stores that "restart" (a new store object).
final class _Disk {
  final InMemorySearchHistoryState state = InMemorySearchHistoryState();
}
