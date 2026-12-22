@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

const _mb = 1024 * 1024;

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('companion text storage usage', () {
    late Directory root;
    late Directory outside;
    late LibraryDatabase db;
    late LibraryStorageUsage usage;

    setUp(() {
      root = Directory.systemTemp.createTempSync('golpo_text_usage_');
      outside = Directory.systemTemp.createTempSync('golpo_text_outside_');
      Directory('${root.path}/Texts').createSync();
      db = LibraryDatabase(NativeDatabase.memory());
      usage = LibraryStorageUsage(
        database: db,
        fileSystem: const IoImportFileSystem(),
        resolver: StorageResolver(FixedStorageRoot(root.path)),
      );
    });

    tearDown(() async {
      await db.close();
      root.deleteSync(recursive: true);
      outside.deleteSync(recursive: true);
    });

    Future<void> addBook(String id, {int audioBytes = 0}) async {
      await db
          .into(db.items)
          .insert(
            ItemsCompanion.insert(
              id: id,
              kind: ItemKind.book,
              title: id,
              addedAt: DateTime.utc(2026),
            ),
          );
      if (audioBytes > 0) {
        await db
            .into(db.bookParts)
            .insert(
              BookPartsCompanion.insert(
                id: 'part-$id',
                bookId: id,
                partIndex: 0,
                relativePath: 'Books/$id/01.mp3',
                sizeBytes: Value(audioBytes),
              ),
            );
      }
    }

    Future<void> addText(
      String textId, {
      String? bookId,
      required int recordedSize,
    }) async {
      await db
          .into(db.companionTexts)
          .insert(
            CompanionTextsCompanion.insert(
              id: textId,
              bookId: Value(bookId),
              format: 'txt',
              title: textId,
              sourceKind: 'device',
              size: recordedSize,
              sha256: '00',
              convertedVersion: 1,
              importedAt: DateTime.utc(2026),
            ),
          );
    }

    /// `Texts/<id>/original.txt` of [original] bytes and
    /// `chapters/1.json` of [cache] bytes.
    void writeTextFolder(String id, {required int original, int cache = 0}) {
      final dir = Directory('${root.path}/Texts/$id')..createSync();
      File('${dir.path}/original.txt')
          .writeAsBytesSync(List.filled(original, 0x61));
      if (cache > 0) {
        Directory('${dir.path}/chapters').createSync();
        File('${dir.path}/chapters/1.json')
            .writeAsBytesSync(List.filled(cache, 0x7b));
      }
    }

    test('a book shows its audio and its text folder separately', () async {
      await addBook('dracula', audioBytes: 300 * _mb);
      await addText('t-dracula', bookId: 'dracula', recordedSize: 2 * _mb);
      writeTextFolder('t-dracula', original: 2 * _mb, cache: 500);

      final book = await usage.bookUsage('dracula');
      expect(book, isNotNull);
      expect(book!.ownedBytes, 300 * _mb);
      expect(book.companionTextBytes, 2 * _mb + 500);
      expect(book.totalBytes, 302 * _mb + 500);
      expect(book.shownBytes, 302 * _mb + 500);
    });

    test('a missing text folder counts 0 and does not throw', () async {
      await addBook('emma');
      await addText('t-gone', bookId: 'emma', recordedSize: 4 * _mb);

      final book = await usage.bookUsage('emma');
      expect(book!.companionTextBytes, 0);
    });

    test('an entry linking outside Texts/ is not followed', () async {
      await addBook('persuasion');
      await addText('t-link', bookId: 'persuasion', recordedSize: 10);
      writeTextFolder('t-link', original: 100);
      final secret = File('${outside.path}/secret.bin')
        ..writeAsBytesSync(List.filled(9999, 0x20));
      Link('${root.path}/Texts/t-link/chapters').createSync(outside.path);
      // A file link inside the folder, pointing outside Texts/.
      Link('${root.path}/Texts/t-link/linked.bin').createSync(secret.path);

      final book = await usage.bookUsage('persuasion');
      expect(book!.companionTextBytes, 100);
    });

    test(
      'a text folder that is itself a link outside Texts/ counts 0',
      () async {
        await addBook('ulysses');
        await addText('t-outside', bookId: 'ulysses', recordedSize: 7);
        Link('${root.path}/Texts/t-outside').createSync(outside.path);

        final book = await usage.bookUsage('ulysses');
        expect(book!.companionTextBytes, 0);
      },
    );

    test('an unlinked kept text counts in the total, under no book', () async {
      await addBook('dubliners');
      await addText('t-kept', recordedSize: 1000);
      writeTextFolder('t-kept', original: 1000);
      await addText('t-linked', bookId: 'dubliners', recordedSize: 50);
      writeTextFolder('t-linked', original: 50);

      final summary = await usage.summary();
      expect(summary.companionTextBytes, 1050);
      expect(summary.totalGolpoBytes, summary.golpoBytes + 1050);
      final book = await usage.bookUsage('dubliners');
      expect(book!.companionTextBytes, 50);
    });
  });

  group('free space before linking', () {
    test('the estimate is the original plus the cache plus a margin', () {
      // TXT: cache at 200 percent, margin 16 MiB.
      expect(
        textSpaceNeededBytes(
          sourceBytes: 2 * _mb,
          format: CompanionSpaceFormat.txt,
        ),
        2 * _mb + 4 * _mb + 16 * _mb,
      );
      // EPUB: cache at 100 percent.
      expect(
        textSpaceNeededBytes(
          sourceBytes: 3 * _mb,
          format: CompanionSpaceFormat.epub,
        ),
        3 * _mb + 3 * _mb + 16 * _mb,
      );
    });

    test('an unknown format uses the largest factor', () {
      expect(
        textSpaceNeededBytes(sourceBytes: _mb),
        textSpaceNeededBytes(
          sourceBytes: _mb,
          format: CompanionSpaceFormat.txt,
        ),
      );
      expect(
        CompanionTextLimits.ingestSpaceEstimateBytes(_mb),
        textSpaceNeededBytes(sourceBytes: _mb),
      );
    });

    test('a short device refuses with the needed and available bytes', () {
      final needed = textSpaceNeededBytes(sourceBytes: 2 * _mb);
      final check = checkFreeSpace(neededBytes: needed, availableBytes: _mb);
      expect(check, isA<FreeSpaceShort>());
      expect(check.sufficient, isFalse);
      final short = check as FreeSpaceShort;
      expect(short.neededBytes, needed);
      expect(short.availableBytes, _mb);
      expect(short.missingBytes, needed - _mb);
    });

    test('enough space, or unknown space, is sufficient', () {
      expect(
        checkFreeSpace(neededBytes: 10, availableBytes: 10).sufficient,
        isTrue,
      );
      expect(
        checkFreeSpace(neededBytes: 10, availableBytes: null).sufficient,
        isTrue,
      );
    });
  });
}
