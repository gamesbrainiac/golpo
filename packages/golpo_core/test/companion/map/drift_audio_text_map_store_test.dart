// The life of maps and words heard in the library database (follow-the-audio
// task 2.1, design D4): gone with the book, the link, the text and the audio,
// never used when out of date or damaged, and small to write.
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import '../../support/companion_backup_device.dart';
import '../../support/map_store_support.dart';

const _tables = ['audio_text_map_books', 'audio_text_maps'];

void main() {
  late CompanionBackupDevice device;
  late LibraryDatabase db;
  late DriftAudioTextMapStore store;
  late Directory words;
  late _Files files;

  setUp(() {
    device = CompanionBackupDevice();
    db = device.db;
    words = heardWordsDirectory();
    files = _Files(IoHeardWordFiles(words.path));
    store = DriftAudioTextMapStore(db, files);
  });
  tearDown(() => device.close());

  /// Rows of the two tables, and files with words.
  Future<List<int>> counts() async => [
    for (final t in _tables)
      (await db.customSelect('SELECT COUNT(*) AS n FROM $t').getSingle())
          .read<int>('n'),
    filesIn(words).length,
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
        // Without the store being asked: the rows at once, the file when the
        // store hears of it.
        expect((await counts()).take(2), [1, 1]);
        while (filesIn(words).length > 1) {
          await Future<void>.delayed(const Duration(milliseconds: 1));
        }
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
    Future<void> damage() async {
      final body = (await db.select(db.audioTextMaps).getSingle()).body!;
      body[body.length ~/ 2] ^= 4;
      await db.customStatement('UPDATE audio_text_maps SET body = ?', [body]);
    }

    test('of a finished map: the file is listened to again', () async {
      await finished();
      await damage();
      expect(await map(), isNull);
      expect((await store.status('x')).state, BookMapState.notBegun);
    });

    test('of a map in part: the words heard stay', () async {
      final basis = await begun();
      await damage();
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
      final file = words.listSync().single as File;
      final bytes = file.readAsBytesSync();
      bytes[latin1.decode(bytes).indexOf('secret')] ^= 1;
      file.writeAsBytesSync(bytes);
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

  group('the database has no word', () {
    test('in any of its bytes', () async {
      await begun();
      final copy = '${words.parent.path}/copy.sqlite';
      await db.customStatement('VACUUM INTO ?', [copy]);
      final bytes = latin1.decode(File(copy).readAsBytesSync());
      expect(bytes, contains('audio_text_maps'));
      expect(bytes, isNot(contains('secret')));
      final MapEntry(key: name, value: kept) = filesIn(words).entries.single;
      expect(latin1.decode(kept), contains('secret'));
      expect(name, matches(RegExp(r'^[0-9a-f]{32}$')));
      expect(bytes, contains(name));
    });

    test('and when it comes back without the files, the audio is listened to '
        'again', () async {
      final basis = await begun();
      words.deleteSync(recursive: true);
      store = DriftAudioTextMapStore(db, files);
      expect(await store.heard(basis), isEmpty);
      expect((await store.status('x')).heardMs, 0);
      expect(await store.keepHeard(basis, minuteOf(0, 0, 'again')), isTrue);
      expect(await store.heard(basis), hasLength(1));
    });
  });

  group('an app that was killed', () {
    /// The next start, with the files as they were before in [lost].
    Future<void> restart([Map<String, Uint8List> lost = const {}]) async {
      await store.close();
      for (final MapEntry(key: name, value: bytes) in lost.entries) {
        File('${words.path}/$name').writeAsBytesSync(bytes);
      }
      store = DriftAudioTextMapStore(db, files);
    }

    for (final (name, go) in <(String, Future<void> Function(MapBasis))>[
      (
        'the map was done',
        (basis) => store.keepMap(
          basis,
          BookAudioMap([evenMap(1, 200, durationMs: 120000)]),
          done: {0},
        ),
      ),
      ('the book was deleted', (_) => device.repo.delete('y')),
      (
        'text and audio did not fit',
        (basis) => store.refuse(basis, MapRefusal.otherText),
      ),
      ('the feature was turned off', (_) => store.forgetUnfinished()),
    ]) {
      test('between the two steps when $name: the words are never read again '
          'and go at the start', () async {
        final basis = await begun('y');
        final before = filesIn(words);
        expect(before, hasLength(1));
        await go(basis);
        await restart(before);
        expect(await store.heard(basis), isEmpty);
        expect(filesIn(words), hasLength(1));
        await store.cleanUp();
        expect(filesIn(words), isEmpty);
      });
    }

    test('before the row of a new file was there', () async {
      final basis = await begun();
      await restart({'0123456789abcdef0123456789abcdef': Uint8List(50)});
      await store.cleanUp();
      expect(filesIn(words), hasLength(1));
      expect(await store.heard(basis), hasLength(1));
    });

    test('in the middle of a piece loses that piece only', () async {
      final basis = await begun();
      final file = words.listSync().single as File;
      final first = file.lengthSync();
      await store.keepHeard(basis, minuteOf(0, 1, 'second minute'));
      final whole = file.readAsBytesSync();
      for (var n = first; n < whole.length; n++) {
        await restart({
          file.uri.pathSegments.last: Uint8List.sublistView(whole, 0, n),
        });
        expect(
          [for (final p in await store.heard(basis)) p.fromMs],
          [0],
          reason: '$n of ${whole.length} bytes',
        );
        await store.keepHeard(basis, minuteOf(0, 1, 'second minute'));
        expect(file.readAsBytesSync(), whole);
      }
    });
  });

  group('when the disk is full', () {
    test('in the middle of a piece, the ones before stay and it can be kept '
        'later', () async {
      final basis = await begun();
      final before = filesIn(words);
      for (final cutBack in [true, false]) {
        files
          ..room = 20
          ..canCutBack = cutBack;
        await expectLater(
          store.keepHeard(basis, minuteOf(0, 1, 'secret')),
          throwsA(
            isA<FileSystemException>().having(
              (e) => '$e',
              'text',
              isNot(contains('secret')),
            ),
          ),
        );
        if (cutBack) expect(filesIn(words), before);
        expect(await store.heard(basis), hasLength(1));
        expect((await store.status('x')).heardMs, 60000);
      }
      files
        ..room = null
        ..canCutBack = true;
      expect(await store.keepHeard(basis, minuteOf(0, 1)), isTrue);
      expect(await store.heard(basis), hasLength(2));
    });

    test('for the database only, the piece is not kept either', () async {
      final basis = await begun();
      final before = filesIn(words);
      // Inside the transaction of the piece: its commit fails.
      files.after = () async {
        await db.customStatement('PRAGMA defer_foreign_keys = ON');
        await db.customStatement(
          "UPDATE audio_text_maps SET book_id = 'nobody'",
        );
      };
      await expectLater(
        store.keepHeard(basis, minuteOf(0, 1)),
        throwsA(anything),
      );
      files.after = null;
      expect(filesIn(words), before);
      expect(await store.keepHeard(basis, minuteOf(0, 1)), isTrue);
      expect(await store.heard(basis), hasLength(2));
    });

    test(
      'a file that cannot be deleted does not count, and goes later',
      () async {
        final basis = await begun();
        files.canDelete = false;
        await store.forgetUnfinished();
        expect(await store.heard(basis), isEmpty);
        expect(filesIn(words), hasLength(1));
        files.canDelete = true;
        await store.cleanUp();
        expect(filesIn(words), isEmpty);
      },
    );
  });

  test('a minute costs one small write, however much is there', () async {
    const hours = 20;
    await putMapBook(db, 'long', fileDurationsMs: [hours * 3600000]);
    final basis = (await store.basisOf('long'))!;
    await store.keepHeard(basis, minuteOf(0, 0));
    files.calls.clear();
    for (var m = 1; m < hours * 60; m++) {
      await store.keepHeard(basis, minuteOf(0, m));
    }
    expect(files.calls.where((c) => c.startsWith('read')), isEmpty);
    final sizes = {
      for (final c in files.calls.where((c) => c.startsWith('write'))) c,
    };
    expect(files.calls.where((c) => c.startsWith('write')), hasLength(1199));
    // The numbers in a piece grow by a byte or two with the time.
    expect(sizes.length, lessThan(4));
    expect((await store.status('long')).heardMs, hours * 3600000);
    expect(files.calls.where((c) => c.startsWith('read')), isEmpty);
  });
}

/// The real files, with faults.
final class _Files implements HeardWordFiles {
  _Files(this._real);

  final HeardWordFiles _real;
  final List<String> calls = [];

  /// How many bytes of a write still fit; null for all.
  int? room;
  bool canCutBack = true;
  bool canDelete = true;

  /// Runs after each write.
  Future<void> Function()? after;

  @override
  Future<int?> length(String name) => _real.length(name);

  @override
  Future<Uint8List?> read(String name) {
    calls.add('read');
    return _real.read(name);
  }

  @override
  Future<void> write(String name, int at, Uint8List bytes) async {
    calls.add('write ${bytes.length}');
    if (bytes.isEmpty && !canCutBack) throw const FileSystemException('full');
    if (room case final room? when bytes.length > room) {
      await _real.write(name, at, Uint8List.sublistView(bytes, 0, room));
      throw const FileSystemException('full');
    }
    await _real.write(name, at, bytes);
    if (bytes.isNotEmpty) await after?.call();
  }

  @override
  Future<void> delete(String name) async {
    if (!canDelete) throw const FileSystemException('busy');
    await _real.delete(name);
  }

  @override
  Future<List<String>> names() => _real.names();
}
