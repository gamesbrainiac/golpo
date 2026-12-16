import 'dart:io';

import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import '../support/import_test_file_systems.dart';

const _root = '/data';
const _picks = '/picked';

/// An mp3-looking file: the ID3 header the preflight sniffs, then padding.
List<int> _mp3(int length) => [
  ...'ID3'.codeUnits,
  for (var i = 3; i < length; i++) i % 251,
];

AudioMetadata _meta(int seconds, {AudioFormat format = AudioFormat.mp3}) =>
    AudioMetadata(
      format: format,
      duration: Duration(seconds: seconds),
    );

/// Answers tags by file name; a [MetadataReadException] value is thrown.
final class _Reader implements MetadataReader {
  final Map<String, Object> byName = {};

  @override
  Future<AudioMetadata> read(String absolutePath, {AudioFormat? format}) async {
    final name = absolutePath.substring(absolutePath.lastIndexOf('/') + 1);
    final result = byName[name];
    if (result is AudioMetadata) return result;
    if (result is MetadataReadException) throw result;
    throw MetadataReadException(MetadataReadErrorKind.fileNotFound, name);
  }
}

final class _World {
  _World._(this.db, this.repo, this.mem, this.reader);

  final LibraryDatabase db;
  final DriftLibraryRepository repo;
  final MemoryImportFileSystem mem;
  final _Reader reader;

  static Future<_World> create() async {
    final db = LibraryDatabase(NativeDatabase.memory());
    return _World._(
      db,
      DriftLibraryRepository(db),
      MemoryImportFileSystem(),
      _Reader(),
    );
  }

  LibraryRelocator relocator({
    ImportFileSystem? fileSystem,
    int chunkSize = 8,
    LibraryAvailability? availability,
  }) => LibraryRelocator(
    repository: repo,
    resolver: const StorageResolver(FixedStorageRoot(_root)),
    fileSystem: fileSystem ?? mem,
    copyEngine: InProcessCopyEngine(fileSystem ?? mem),
    metadataReader: reader,
    chunkSize: chunkSize,
    availability: availability,
  );

  /// A book with [names] as parts of 100 s each. Parts in [present] are on
  /// disk, the others are missing.
  Future<LibraryBook> addBook(
    List<String> names, {
    Set<String> present = const {},
    String title = 'Dune',
  }) async {
    final book = await repo.createBook(
      NewBook(
        title: title,
        author: 'Frank Herbert',
        files: [
          for (final n in names)
            NewBookFile(relativePath: n, durationMs: 100000, sizeBytes: 64),
        ],
        chapters: const [
          NewBookChapter(title: 'One', startMs: 0, endMs: 100000),
        ],
      ),
    );
    for (final n in present) {
      mem.addFile('$_root/Books/${book.id}/$n', _mp3(64));
    }
    return book;
  }

  /// A file the user picks, with the tags the reader reports for it.
  String pick(String name, {int seconds = 100, int size = 40}) {
    final path = '$_picks/$name';
    mem.addFile(path, _mp3(size));
    reader.byName[name] = _meta(seconds);
    return path;
  }

  String stored(LibraryBook book, String name) =>
      '$_root/Books/${book.id}/$name';

  Future<void> close() => db.close();
}

void main() {
  late _World w;
  setUp(() async => w = await _World.create());
  tearDown(() => w.close());

  test('relocating copies the file into place and keeps rows, progress and '
      'chapters', () async {
    final book = await w.addBook(['a.mp3']);
    final store = DriftProgressStore(w.db, interval: const Duration(days: 1));
    await store.setPosition(book.id, 42000);
    await store.flush();
    final before = await w.repo.getBook(book.id);
    final pick = w.pick('a.mp3');

    final report = await w.relocator().relocate(
      bookId: book.id,
      sources: [pick],
    );

    expect(report.items.single.outcome, isA<RelocatedPart>());
    expect(w.mem.lengthOf(w.stored(book, 'a.mp3')), 40);
    final after = await w.repo.getBook(book.id);
    expect(after!.book.title, before!.book.title);
    expect(after.files, before.files);
    expect(after.chapters.map((c) => c.title), ['One']);
    expect((await store.getProgress(book.id))!.positionMs, 42000);
    // The pick itself is untouched and no temp copy is left.
    expect(w.mem.lengthOf(pick), 40);
    expect(
      (await w.mem.list('$_root/Books/${book.id}'))
          .where(ImportLayout.isTempName),
      isEmpty,
    );
  });

  test('the file name match ignores case; any name needs a plausible '
      'duration', () async {
    final book = await w.addBook(['Part1.MP3']);
    final byName = w.pick('part1.mp3', seconds: 5);
    final report = await w.relocator().relocate(
      bookId: book.id,
      sources: [byName],
    );
    expect(report.items.single.outcome, isA<RelocatedPart>());
  });

  test('a differently named file of the same duration is accepted', () async {
    final book = await w.addBook(['a.mp3']);
    final pick = w.pick('renamed.mp3', seconds: 101);
    final report = await w.relocator().relocate(
      bookId: book.id,
      sources: [pick],
    );
    expect(report.items.single.outcome, isA<RelocatedPart>());
    expect(w.mem.lengthOf(w.stored(book, 'a.mp3')), 40);
  });

  test('a different name and duration needs the user\'s confirmation first; '
      'nothing is copied until then', () async {
    final book = await w.addBook(['a.mp3']);
    final pick = w.pick('other.mp3', seconds: 3000);
    final relocator = w.relocator();

    final first = await relocator.relocate(bookId: book.id, sources: [pick]);
    expect(first.needingConfirmation, hasLength(1));
    expect(first.items.single.outcome, isA<RelocateNeedsConfirmation>());
    expect(w.mem.lengthOf(w.stored(book, 'a.mp3')), isNull);

    final second = await relocator.relocate(
      bookId: book.id,
      sources: [pick],
      confirmed: {pick},
    );
    expect(second.items.single.outcome, isA<RelocatedPart>());
    expect(w.mem.lengthOf(w.stored(book, 'a.mp3')), 40);
  });

  group('rejected files change nothing', () {
    test('unsupported extension', () async {
      final book = await w.addBook(['a.mp3']);
      w.mem.addFile('$_picks/notes.txt', _mp3(30));
      final report = await w.relocator().relocate(
        bookId: book.id,
        sources: ['$_picks/notes.txt'],
      );
      final outcome = report.items.single.outcome as RelocateRejected;
      expect(outcome.reason, RejectionReason.unsupportedFormat);
      expect(w.mem.lengthOf(w.stored(book, 'a.mp3')), isNull);
    });

    test('unreadable audio (a text file named .mp3)', () async {
      final book = await w.addBook(['a.mp3']);
      w.mem.addFile('$_picks/a.mp3', 'hello, not audio at all'.codeUnits);
      final report = await w.relocator().relocate(
        bookId: book.id,
        sources: ['$_picks/a.mp3'],
      );
      final outcome = report.items.single.outcome as RelocateRejected;
      expect(outcome.reason.label, 'unreadable audio');
      expect(w.mem.lengthOf(w.stored(book, 'a.mp3')), isNull);
    });

    test('tags the reader cannot parse', () async {
      final book = await w.addBook(['a.mp3']);
      w.mem.addFile('$_picks/a.mp3', _mp3(30));
      w.reader.byName['a.mp3'] = const MetadataReadException(
        MetadataReadErrorKind.corruptFile,
        'truncated',
      );
      final report = await w.relocator().relocate(
        bookId: book.id,
        sources: ['$_picks/a.mp3'],
      );
      expect(
        (report.items.single.outcome as RelocateRejected).reason.label,
        'unreadable audio',
      );
      expect(w.mem.lengthOf(w.stored(book, 'a.mp3')), isNull);
    });

    test('a different audio format than the part it replaces', () async {
      final book = await w.addBook(['a.mp3']);
      w.mem.addFile('$_picks/a.flac', [...'fLaC'.codeUnits, 1, 2, 3, 4]);
      w.reader.byName['a.flac'] = _meta(100, format: AudioFormat.flac);
      final report = await w.relocator().relocate(
        bookId: book.id,
        sources: ['$_picks/a.flac'],
      );
      expect(report.items.single.outcome, isA<RelocateRejected>());
      expect(w.mem.lengthOf(w.stored(book, 'a.mp3')), isNull);
    });

    test('a pick that vanished', () async {
      final book = await w.addBook(['a.mp3']);
      final report = await w.relocator().relocate(
        bookId: book.id,
        sources: ['$_picks/gone.mp3'],
      );
      expect(report.items.single.outcome, isA<RelocateRejected>());
    });
  });

  test('a file that is present is never overwritten', () async {
    final book = await w.addBook(['a.mp3'], present: {'a.mp3'});
    final pick = w.pick('a.mp3', size: 20);
    final report = await w.relocator().relocate(
      bookId: book.id,
      sources: [pick],
    );
    expect(report.items.single.outcome, isA<RelocateUnmatched>());
    expect(w.mem.lengthOf(w.stored(book, 'a.mp3')), 64);
  });

  test('a file that appears during the copy is not replaced', () async {
    final book = await w.addBook(['a.mp3']);
    final pick = w.pick('a.mp3');
    final target = w.stored(book, 'a.mp3');
    final fs = HookedFileSystem(
      w.mem,
      beforeRead: (path, chunk) {
        if (path == pick && chunk == 1) w.mem.addFile(target, _mp3(7));
      },
    );
    final report = await w
        .relocator(fileSystem: fs)
        .relocate(bookId: book.id, sources: [pick]);
    expect(report.items.single.outcome, isA<RelocateUnmatched>());
    expect(w.mem.lengthOf(target), 7);
    expect(
      (await w.mem.list('$_root/Books/${book.id}'))
          .where(ImportLayout.isTempName),
      isEmpty,
    );
  });

  group('failures are atomic', () {
    test('out of space leaves no partial file', () async {
      final book = await w.addBook(['a.mp3']);
      final pick = w.pick('a.mp3', size: 40);
      w.mem.capacityBytes = w.mem.usedBytes + 16;
      final report = await w.relocator().relocate(
        bookId: book.id,
        sources: [pick],
      );
      final outcome = report.items.single.outcome as RelocateFailed;
      expect(outcome.reason, RejectionReason.storageFull);
      expect(w.mem.filesUnder('$_root/Books/${book.id}'), isEmpty);
      expect(w.mem.lengthOf(pick), 40);
    });

    test('a write error leaves no partial file', () async {
      final book = await w.addBook(['a.mp3']);
      final pick = w.pick('a.mp3');
      final fs = HookedFileSystem(
        w.mem,
        beforeWrite: (path, written, length) {
          if (written >= 16) {
            throw const ImportIoException(
              ImportIoErrorKind.other,
              'disk error',
            );
          }
        },
      );
      final report = await w
          .relocator(fileSystem: fs)
          .relocate(bookId: book.id, sources: [pick]);
      expect(report.items.single.outcome, isA<RelocateFailed>());
      expect(w.mem.filesUnder('$_root/Books/${book.id}'), isEmpty);
    });

    test('a failed rename removes the temp copy', () async {
      final book = await w.addBook(['a.mp3']);
      final pick = w.pick('a.mp3');
      final fs = HookedFileSystem(
        w.mem,
        beforeRename: (from, to) =>
            throw const ImportIoException(ImportIoErrorKind.other, 'rename'),
      );
      final report = await w
          .relocator(fileSystem: fs)
          .relocate(bookId: book.id, sources: [pick]);
      expect(report.items.single.outcome, isA<RelocateFailed>());
      expect(w.mem.filesUnder('$_root/Books/${book.id}'), isEmpty);
    });
  });

  test('cancelling stops at a chunk and leaves nothing behind', () async {
    final book = await w.addBook(['a.mp3']);
    final pick = w.pick('a.mp3', size: 40);
    final token = ImportCancelToken();
    final fs = HookedFileSystem(
      w.mem,
      beforeRead: (path, chunk) {
        if (path == pick && chunk == 2) token.cancel();
      },
    );
    final progress = <int>[];
    final report = await w
        .relocator(fileSystem: fs)
        .relocate(
          bookId: book.id,
          sources: [pick],
          cancelToken: token,
          onProgress: (p) => progress.add(p.bytesDone),
        );
    expect(report.wasCancelled, isTrue);
    expect(report.relocatedCount, 0);
    expect(w.mem.filesUnder('$_root/Books/${book.id}'), isEmpty);
    expect(progress, isNotEmpty);
    expect(progress.last, lessThan(40));
  });

  group('multi-file books', () {
    test('picked files are matched to the missing parts by name', () async {
      final book = await w.addBook(
        ['p1.mp3', 'p2.mp3', 'p3.mp3'],
        present: {'p2.mp3'},
      );
      final p3 = w.pick('P3.mp3');
      final p1 = w.pick('p1.mp3');
      final report = await w.relocator().relocate(
        bookId: book.id,
        sources: [p3, p1],
      );
      expect(report.relocatedCount, 2);
      expect(
        [for (final i in report.items) (i.outcome as RelocatedPart).fileIndex],
        [2, 0],
      );
      expect(w.mem.lengthOf(w.stored(book, 'p1.mp3')), 40);
      expect(w.mem.lengthOf(w.stored(book, 'p3.mp3')), 40);
      // The part that was present is untouched.
      expect(w.mem.lengthOf(w.stored(book, 'p2.mp3')), 64);
    });

    test('unmatched picks are reported and do not stop the others', () async {
      final book = await w.addBook(['p1.mp3', 'p2.mp3']);
      final stray = w.pick('stray.mp3');
      final p2 = w.pick('p2.mp3');
      final report = await w.relocator().relocate(
        bookId: book.id,
        sources: [stray, p2],
      );
      expect(report.items[0].outcome, isA<RelocateUnmatched>());
      expect(report.items[1].outcome, isA<RelocatedPart>());
      expect(report.problems.single.fileName, 'stray.mp3');
      expect(w.mem.lengthOf(w.stored(book, 'p1.mp3')), isNull);
    });

    test('two picks of one name fill the part once', () async {
      final book = await w.addBook(['p1.mp3', 'p2.mp3']);
      final a = w.pick('p1.mp3');
      w.mem.addFile('/other/p1.mp3', _mp3(30));
      final report = await w.relocator().relocate(
        bookId: book.id,
        sources: [a, '/other/p1.mp3'],
      );
      expect(report.relocatedCount, 1);
      expect(report.items[1].outcome, isA<RelocateUnmatched>());
    });

    test('a single differently named pick with several parts missing goes to '
        'the part of the same duration, else it is unmatched', () async {
      final book = await w.addBook(['p1.mp3', 'p2.mp3']);
      // Both parts last 100 s, so a 100 s pick is ambiguous.
      final ambiguous = w.pick('x.mp3', seconds: 100);
      final report = await w.relocator().relocate(
        bookId: book.id,
        sources: [ambiguous],
      );
      expect(report.items.single.outcome, isA<RelocateUnmatched>());
    });
  });

  test('a book that does not exist reports so', () async {
    final report = await w.relocator().relocate(
      bookId: 'nope',
      sources: ['$_picks/a.mp3'],
    );
    expect(report.bookFound, isFalse);
  });

  test('works on a real directory with the isolate copy engine', () async {
    final tmp = Directory.systemTemp.createTempSync('golpo_relocate_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final root = tmp.resolveSymbolicLinksSync();
    final book = await w.addBook(['a.mp3']);
    final source = File('$root/pick/a.mp3')
      ..createSync(recursive: true)
      ..writeAsBytesSync(_mp3(5000));
    w.reader.byName['a.mp3'] = _meta(100);
    final relocator = LibraryRelocator(
      repository: w.repo,
      resolver: StorageResolver(FixedStorageRoot('$root/storage')),
      fileSystem: const IoImportFileSystem(),
      copyEngine: const IsolateCopyEngine(),
      metadataReader: w.reader,
    );
    final report = await relocator.relocate(
      bookId: book.id,
      sources: [source.path],
    );
    expect(report.items.single.outcome, isA<RelocatedPart>());
    final copy = File('$root/storage/Books/${book.id}/a.mp3');
    expect(copy.readAsBytesSync(), source.readAsBytesSync());
    expect(copy.parent.listSync().map((e) => e.path.split('/').last), [
      'a.mp3',
    ]);
  });
}
