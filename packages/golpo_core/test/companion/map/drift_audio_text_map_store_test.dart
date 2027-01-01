// The life of maps and words heard in the library database (follow-the-audio
// task 2.1, design D4): gone with the book, the link, the text and the audio,
// never used when out of date or damaged, and small to write.
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../../support/companion_backup_device.dart';
import '../../support/map_store_support.dart';

const _tables = ['audio_text_map_books', 'audio_text_maps', 'heard_pieces'];

void main() {
  late CompanionBackupDevice device;
  late LibraryDatabase db;
  late DriftAudioTextMapStore store;

  setUp(() {
    device = CompanionBackupDevice();
    db = device.db;
    store = DriftAudioTextMapStore(db);
  });
  tearDown(() => device.close());

  Future<List<int>> counts() async => [
    for (final t in _tables)
      (await db.customSelect('SELECT COUNT(*) AS n FROM $t').getSingle())
          .read<int>('n'),
  ];

  /// Book [id] with a linked text and one file of two minutes, half of which
  /// was listened to.
  Future<MapBasis> begun([String id = 'x']) async {
    await device.repo.createBook(
      NewBook(
        id: id,
        title: id,
        files: const [
          NewBookFile(relativePath: 'a.mp3', sizeBytes: 9, durationMs: 120000),
        ],
      ),
    );
    await device.link(id);
    final basis = (await store.basisOf(id))!;
    await store.keepHeard(basis, minuteOf(0, 0, 'secret words'));
    await store.keepMap(
      basis,
      BookAudioMap([evenMap(1, 90, durationMs: 120000, untilMs: 60000)]),
    );
    return basis;
  }

  Future<MapBasis> finished([String id = 'x']) async {
    final basis = await begun(id);
    await store.keepMap(
      basis,
      BookAudioMap([evenMap(1, 200, durationMs: 120000)]),
      done: {0},
    );
    return basis;
  }

  Future<BookAudioMap?> map([String id = 'x']) =>
      store.watchMap(id, textWords: 1000).first;

  group('goes away with', () {
    for (final (name, go) in <(String, Future<Object?> Function())>[
      ('the book', () => device.repo.delete('x')),
      (
        'the link',
        () => device.service.unlink('x', choice: UnlinkChoice.keepFile),
      ),
      (
        'the text',
        () => device.service.unlink('x', choice: UnlinkChoice.deleteFile),
      ),
      (
        'the link, when another text takes it',
        () async => device.service
            .link(
              await device.pick('o.txt', utf8.encode('Another text.\n')),
              bookId: 'x',
              replace: true,
            )
            .outcome,
      ),
    ]) {
      test(name, () async {
        await begun();
        await begun('y');
        expect(await counts(), [2, 2, 2]);
        await go();
        // Without the store being asked.
        expect(await counts(), [1, 1, 1]);
        expect(await map('y'), isNotNull);
      });
    }

    test('the audio, when the files of the book are replaced', () async {
      await finished();
      await device.repo.replaceBookContent(
        'x',
        contentHash: 'h',
        files: const [
          NewBookFile(relativePath: 'a.mp3', sizeBytes: 9, durationMs: 120000),
        ],
        chapters: const [],
      );
      expect((await counts()).skip(1), [0, 0]);
      expect(await map(), isNull);
    });
  });

  test('linking the same text again brings no map back', () async {
    await finished();
    final text = (await device.service.linkOf('x'))!;
    await device.service.unlink('x', choice: UnlinkChoice.keepFile);
    await device.service.linkUnlinkedText(text.id, bookId: 'x');
    expect(await map(), isNull);
  });

  group('is out of date, and removed when it is met, when', () {
    for (final (name, change) in [
      ('the audio file has another size', 'UPDATE book_parts SET size_bytes=8'),
      (
        'the audio file has another length',
        'UPDATE book_parts SET duration_ms = 120001',
      ),
      (
        'the text was converted again in another way',
        'UPDATE companion_texts SET converted_version = 99',
      ),
      ('the text is another file', "UPDATE companion_texts SET sha256 = 'o'"),
      ('the map is of an older form', 'UPDATE audio_text_maps SET version = 0'),
    ]) {
      for (final sweep in [false, true]) {
        test('$name${sweep ? ', at the start of the app' : ''}', () async {
          await finished();
          await db.customStatement(change);
          sweep ? await store.cleanUp() : expect(await map(), isNull);
          expect((await counts()).skip(1), [0, 0]);
          expect((await store.status('x')).state, BookMapState.notBegun);
        });
      }
    }

    test('only the file that changed', () async {
      await putMapBook(db, 'm', fileDurationsMs: [600000, 600000]);
      final basis = (await store.basisOf('m'))!;
      await store.keepMap(
        basis,
        BookAudioMap([evenMap(1, 500), evenMap(501, 1000)]),
        done: {0, 1},
      );
      await db.customStatement(
        "UPDATE book_parts SET size_bytes = 1 WHERE id = 'm-0'",
      );
      final left = (await map('m'))!;
      expect([for (final f in left.files) f != null], [false, true]);
      expect((await store.status('m')).state, isNot(BookMapState.done));
    });
  });

  test('the words heard outlive a new form of the map', () async {
    final basis = await begun();
    await db.customStatement('UPDATE audio_text_maps SET version = 0');
    expect(await map(), isNull);
    expect(await store.heard(basis), hasLength(1));
  });

  test('the same file under a new id keeps the map', () async {
    final basis = await finished();
    await db.customStatement("UPDATE companion_texts SET id = 'new-id'");
    expect(await map(), isNotNull);
    expect(
      await store.keepHeard(basis, minuteOf(0, 1)),
      isFalse,
      reason: 'a run that began before starts again',
    );
  });

  group('damaged bytes', () {
    Future<void> damage(String table) async {
      final body =
          (await db.customSelect('SELECT body FROM $table').getSingle())
              .read<Uint8List>('body');
      body[body.length ~/ 2] ^= 4;
      await db.customStatement('UPDATE $table SET body = ?', [body]);
    }

    test('of a finished map: the file is listened to again', () async {
      await finished();
      await damage('audio_text_maps');
      expect(await map(), isNull);
      expect((await store.status('x')).state, BookMapState.notBegun);
    });

    test('of a map in part: the words heard stay', () async {
      final basis = await begun();
      await damage('audio_text_maps');
      expect(await map(), isNull);
      expect(await store.heard(basis), hasLength(1));
      expect((await store.status('x')).state, BookMapState.inPart);
    });

    test('of words heard: that minute is listened to again', () async {
      final basis = await begun();
      await store.keepHeard(
        basis,
        const HeardPiece(file: 0, fromMs: 60000, toMs: 90000, words: []),
      );
      await db.customStatement(
        "UPDATE heard_pieces SET body = x'00' WHERE from_ms = 0",
      );
      expect([for (final p in await store.heard(basis)) p.fromMs], [60000]);
      expect((await store.status('x')).heardMs, 30000);
      expect(await store.keepHeard(basis, minuteOf(0, 0)), isTrue);
    });
  });

  test("the listener's own points and the places found by listening are not "
      'touched', () async {
    await begun();
    await device.seed('x');
    await db.customStatement(
      'INSERT INTO text_heard_points (book_id, audio_chapter_id, audio_ms, '
      "text_block, word_offset, created_at) VALUES ('x', '0', 5000, 6, 60, 1)",
    );
    Future<List<Object?>> points() async => [
      ...await db.select(db.textCorrectionPoints).get(),
      ...await db.select(db.textHeardPoints).get(),
    ];
    final before = await points();
    expect(before, hasLength(2));
    final basis = (await store.basisOf('x'))!;
    await store.keepMap(
      basis,
      BookAudioMap([evenMap(1, 200, durationMs: 120000)]),
      done: {0},
    );
    expect(await points(), before);
    await store.refuse(basis, MapRefusal.otherText);
    await store.forgetUnfinished();
    await store.askAgain('x');
    await store.cleanUp();
    expect(await points(), before);
  });

  test('an error of the database names no word', () async {
    final basis = await begun();
    await db.customStatement(
      'CREATE TRIGGER broken BEFORE INSERT ON heard_pieces BEGIN '
      "SELECT RAISE(ABORT, 'disk'); END",
    );
    Object? error;
    try {
      await store.keepHeard(basis, minuteOf(0, 1, 'secret'));
    } on Object catch (e) {
      error = e;
    }
    expect('$error', contains('disk'));
    expect('$error', isNot(contains('secret')));
    expect(
      '$error',
      isNot(contains('${utf8.encode('secret')}'.substring(1, 12))),
    );
  });
}
