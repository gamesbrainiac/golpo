// The preparing entry in the download queue store (add-librivox-debrid task
// 7.4; design D15): no schema change (the `state` column has no CHECK), a
// preparing entry is created, updated and given its files in ONE
// transaction under the same id and book id.
@Timeout(Duration(seconds: 30))
library;

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:test/test.dart';

void main() {
  late LibraryDatabase db;
  late FakeClock clock;
  late DriftDownloadStore store;

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = LibraryDatabase(NativeDatabase.memory());
    clock = FakeClock(DateTime.utc(2026, 12, 25, 12));
    store = DriftDownloadStore(db, clock: clock);
  });
  tearDown(() => db.close());

  Future<DownloadEntry> create({
    String id = 'e1',
    String bookId = 'b1',
    PreparingDetail? detail,
    DateTime? at,
  }) => store.createPreparing(
    id: id,
    bookId: bookId,
    pluginId: 'org.golpo.librivox',
    itemId: 'beacon',
    title: 'Beacon Second Reader',
    author: 'A. Author',
    metadataJson: PreparingMetadata.encode(detail),
    at: at,
  );

  const files = [
    NewDownloadFile(sizeBytes: 1000, mimeType: 'audio/mpeg'),
    NewDownloadFile(sizeBytes: 2000, mimeType: 'audio/mpeg'),
  ];

  group('schema', () {
    test('the downloads table has no CHECK on the entry state', () async {
      final row = await db
          .customSelect(
            "SELECT sql FROM sqlite_master WHERE name = 'downloads'",
          )
          .getSingle();
      final sql = row.read<String>('sql');
      // The two CHECKs that exist are on `cellular_once` and `kind`.
      final checks = RegExp(r'CHECK\s*\(([^)]*)\)').allMatches(sql);
      expect(checks, isNotEmpty);
      for (final check in checks) {
        expect(check.group(1), isNot(contains('"state"')));
      }
      expect(sql, isNot(contains("'preparing'")));
      expect(
        db.schemaVersion,
        10,
        reason: 'preparing added no version (8, 9 and 10 are other tables)',
      );
    });

    test('every state, preparing included, is stored and read back', () async {
      for (final state in DownloadEntryState.values) {
        final id = 'e-${state.name}';
        await create(id: id, bookId: 'b-${state.name}');
        await store.update(id, entry: DownloadEntryPatch(state: state));
        expect((await store.find(id))!.entry.state, state);
      }
    });
  });

  group('create', () {
    test(
      'a preparing entry has no files and the first answer\'s time',
      () async {
        final at = DateTime.utc(2026, 12, 25, 11, 30);
        final entry = await create(
          at: at,
          detail: const PreparingDetail(provider: 'Premiumize', progress: 0.42),
        );
        expect(entry.state, DownloadEntryState.preparing);
        expect(entry.enqueuedAt, at);
        expect(entry.kind, DownloadKind.audiobook);
        expect(await store.files('e1'), isEmpty);
        final detail = PreparingMetadata.decode(entry.metadataJson);
        expect(detail?.provider, 'Premiumize');
        expect(detail?.percent, 42);
      },
    );

    test('it is an open entry of its title and is queued last', () async {
      await create();
      final open = await store.findOpenByTitle('org.golpo.librivox', 'beacon');
      expect(open.map((e) => e.id), ['e1']);
      expect(
        (await store.queue(states: {DownloadEntryState.preparing})).single.id,
        'e1',
      );
    });

    test('a used id is refused', () async {
      await create();
      expect(() => create(bookId: 'other'), throwsStateError);
    });
  });

  group('update', () {
    test('the detail is replaced at each poll, the time stays', () async {
      final first = await create(
        detail: const PreparingDetail(provider: 'Premiumize', progress: 0.42),
      );
      clock.advance(const Duration(seconds: 30));
      final next = await store.update(
        'e1',
        entry: DownloadEntryPatch(
          metadataJson: Patch.set(
            PreparingMetadata.encode(
              const PreparingDetail(provider: 'Premiumize', progress: 0.6),
            ),
          ),
        ),
      );
      expect(PreparingMetadata.decode(next.entry.metadataJson)?.percent, 60);
      expect(next.entry.enqueuedAt, first.enqueuedAt);
    });

    test('"Try again" can move enqueued_at', () async {
      await create();
      final later = DateTime.utc(2026, 12, 25, 13);
      final entry = await store.update(
        'e1',
        entry: DownloadEntryPatch(enqueuedAt: later),
      );
      expect(entry.entry.enqueuedAt, later);
    });
  });

  group('attach', () {
    test(
      'the files join the SAME entry: id, book id, queued, one entry',
      () async {
        final created = await create(
          detail: const PreparingDetail(provider: 'TorBox'),
        );
        final record = await store.attachPreparing(
          'e1',
          files: files,
          encryptionScheme: 'aes-256-ctr',
          metadataJson: '{"sourceUrl":"golpo://plugin/p/book/beacon"}',
        );
        expect(record.entry.id, created.id);
        expect(record.entry.bookId, created.bookId);
        expect(record.entry.state, DownloadEntryState.queued);
        expect(record.entry.encryptionScheme, 'aes-256-ctr');
        expect(
          record.files.map((f) => f.state),
          everyElement(DownloadFileState.pending),
        );
        expect(record.files.map((f) => f.sizeBytes), [1000, 2000]);
        // The hand-off metadata replaced the kept detail.
        expect(PreparingMetadata.decode(record.entry.metadataJson), isNull);
        expect(record.entry.metadataJson, contains('sourceUrl'));
        expect(await store.queue(), hasLength(1));
      },
    );

    test('it goes to the end of the queue', () async {
      await create();
      await store.enqueue(
        id: 'other',
        kind: DownloadKind.audiobook,
        bookId: 'ob',
        pluginId: 'p',
        itemId: 'i',
        title: 'Other',
        files: files,
      );
      final record = await store.attachPreparing('e1', files: files);
      final other = (await store.find('other'))!;
      expect(record.entry.queueOrder, greaterThan(other.entry.queueOrder));
    });

    test(
      'it is one transaction: a failure leaves the entry preparing',
      () async {
        await create();
        // The second file cannot be stored, after the entry row changed.
        await db.customStatement(
          'CREATE TRIGGER no_second_file BEFORE INSERT ON download_files '
          "WHEN NEW.ordinal = 1 BEGIN SELECT RAISE(ABORT, 'boom'); END",
        );
        await expectLater(
          store.attachPreparing('e1', files: files),
          throwsA(isA<Object>()),
        );
        final after = (await store.find('e1'))!;
        expect(after.entry.state, DownloadEntryState.preparing);
        expect(after.files, isEmpty);
      },
    );

    test('only a preparing entry takes files', () async {
      await create();
      await store.attachPreparing('e1', files: files);
      expect(() => store.attachPreparing('e1', files: files), throwsStateError);
      expect(
        () => store.attachPreparing('missing', files: files),
        throwsStateError,
      );
      await create(id: 'e2', bookId: 'b2');
      expect(
        () => store.attachPreparing('e2', files: const []),
        throwsStateError,
      );
    });
  });

  group('metadata', () {
    test('only what passes is read back', () {
      expect(PreparingMetadata.encode(null), isNull);
      expect(PreparingMetadata.encode(const PreparingDetail()), isNull);
      expect(PreparingMetadata.decode(null), isNull);
      expect(PreparingMetadata.decode('not json'), isNull);
      expect(PreparingMetadata.decode('{"sourceUrl":"x"}'), isNull);
      // A damaged row: out-of-range progress, odd stage, long label.
      final damaged = PreparingMetadata.decode(
        '{"preparing":{"provider":"${'x' * 41}","progress":2,"stage":"done"}}',
      );
      expect(damaged, isNull);
      final kept = PreparingMetadata.decode(
        '{"preparing":{"provider":"TorBox","progress":0.999,"stage":"fetching"}}',
      );
      expect(kept?.provider, 'TorBox');
      expect(kept?.percent, 99, reason: 'never 100% while preparing');
      expect(kept?.stage, PreparingStage.fetching);
    });

    test('an entry of an older app has no figureSince; the next answer '
        'starts it (task 7.9)', () {
      const old =
          '{"preparing":{"provider":"TorBox","progress":0.93,"stage":"queued"}}';
      final detail = PreparingMetadata.decode(old);
      expect(detail?.percent, 93);
      final since = PreparingMetadata.decodeFigureSince(old);
      expect(since, isNull);
      final now = DateTime.utc(2026, 12, 27, 6);
      expect(
        preparingStandsStill(detail, figureSince: since, now: now),
        isFalse,
      );
      final next = preparingFigureSince(
        detail,
        at: now,
        before: detail,
        since: since,
      );
      expect(next, now);
      expect(
        PreparingMetadata.decodeFigureSince(
          PreparingMetadata.replaceDetail(old, detail, figureSince: next),
        ),
        now,
      );
      // Damaged values are no value.
      for (final bad in ['5', '"soon"', 'null', '{}']) {
        expect(
          PreparingMetadata.decodeFigureSince(
            '{"preparing":{"progress":0.5,"figureSince":$bad}}',
          ),
          isNull,
        );
      }
    });
  });
}
