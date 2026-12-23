import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import '../bdd/runner.dart' show findRepoRoot;
import '../support/fake_metadata_reader.dart';
import '../support/import_test_file_systems.dart';

final _audioDir =
    '${findRepoRoot().path}/packages/golpo_core/test/fixtures/audio';

AudioMetadata _meta({
  String? title,
  String? author,
  String? album,
  int ms = 1000,
  List<EmbeddedChapter> chapters = const [],
}) => AudioMetadata(
  format: AudioFormat.mp3,
  duration: Duration(milliseconds: ms),
  title: title,
  author: author,
  album: album,
  chapters: chapters,
);

/// A temp storage root, a sources directory and an in-memory library.
final class _Env {
  _Env() {
    tmp = Directory.systemTemp.createTempSync('golpo_import_');
    root = Directory('${tmp.resolveSymbolicLinksSync()}/root')..createSync();
    sources = Directory('${tmp.resolveSymbolicLinksSync()}/src')..createSync();
    db = LibraryDatabase(NativeDatabase.memory());
    repo = DriftLibraryRepository(db);
  }

  late final Directory tmp;
  late final Directory root;
  late final Directory sources;
  late final LibraryDatabase db;
  late final DriftLibraryRepository repo;

  String get books => '${root.path}/Books';

  /// Copies fixture [fixture] into the sources directory as [name].
  String source(String fixture, [String? name, String? subdir]) {
    final dir = subdir == null ? sources.path : '${sources.path}/$subdir';
    Directory(dir).createSync(recursive: true);
    return File('$_audioDir/$fixture').copySync('$dir/${name ?? fixture}').path;
  }

  /// Writes [length] pattern bytes as a source file.
  String generated(String name, int length) {
    final bytes = Uint8List(length);
    for (var i = 0; i < length; i++) {
      bytes[i] = (i * 31 + 7) & 0xff;
    }
    final f = File('${sources.path}/$name')..writeAsBytesSync(bytes);
    return f.path;
  }

  ImportPipeline pipeline({
    ImportFileSystem? fs,
    CopyEngine? engine,
    MetadataReader? reader,
    int chunkSize = 1024,
    Duration progressInterval = Duration.zero,
    ImportHooks hooks = const ImportHooks(),
    String? rootPath,
  }) {
    final fileSystem = fs ?? const IoImportFileSystem();
    return ImportPipeline(
      repository: repo,
      metadataReader: reader ?? _reader(),
      storageRoot: FixedStorageRoot(rootPath ?? root.path),
      fileSystem: fileSystem,
      copyEngine: engine ?? InProcessCopyEngine(fileSystem),
      chunkSize: chunkSize,
      progressInterval: progressInterval,
      hooks: hooks,
    );
  }

  /// Everything under the books directory (relative), files and dirs.
  List<String> booksTree() {
    final dir = Directory(books);
    if (!dir.existsSync()) return const [];
    return [
      for (final e in dir.listSync(recursive: true))
        e.path.substring(books.length + 1),
    ]..sort();
  }

  Future<List<LibraryItem>> items() => repo.listChildren(null);

  Future<void> dispose() async {
    await db.close();
    tmp.deleteSync(recursive: true);
  }
}

FakeMetadataReader _reader([Map<String, Object>? extra]) => FakeMetadataReader({
  'tagged.mp3': _meta(title: 'Fixture Title', author: 'Fixture Author'),
  'untagged.mp3': _meta(),
  'big.mp3': _meta(title: 'Big'),
  'corrupt.mp3': const MetadataReadException(
    MetadataReadErrorKind.corruptFile,
    'unreadable audio',
  ),
  ...?extra,
}, true);

Matcher _failedWith(ImportFailureKind kind) => isA<ImportFailed>().having(
  (f) => f.failures.map((e) => e.kind),
  'kinds',
  contains(kind),
);

void main() {
  late _Env env;
  setUp(() => env = _Env());
  tearDown(() => env.dispose());

  Future<void> expectNothingLeft() async {
    expect(await env.items(), isEmpty, reason: 'no book rows');
    expect(env.booksTree(), isEmpty, reason: 'no files or directories');
  }

  group('happy path', () {
    test('imports one file through the real isolate engine', () async {
      final src = env.source('tagged.mp3');
      final outcome = await env
          .pipeline(
            engine: const IsolateCopyEngine(),
            chunkSize: defaultCopyChunkSize,
          )
          .import(ImportRequest(sourcePaths: [src]));

      expect(outcome, isA<ImportSucceeded>());
      final ok = outcome as ImportSucceeded;
      final details = (await env.repo.getBook(ok.bookId))!;
      expect(details.book.title, 'Fixture Title');
      expect(details.book.author, 'Fixture Author');
      expect(details.book.contentHash, startsWith('v1:2473:'));
      expect(details.files.single.relativePath, 'tagged.mp3');
      expect(details.files.single.sizeBytes, 2473);
      expect(details.files.single.durationMs, 1000);
      expect(ok.files.single.relativePath, 'Books/${ok.bookId}/tagged.mp3');
      final copied = File('${env.books}/${ok.bookId}/tagged.mp3');
      expect(copied.readAsBytesSync(), File(src).readAsBytesSync());
      expect(env.booksTree(), [ok.bookId, '${ok.bookId}/tagged.mp3']);
      expect(File(src).existsSync(), isTrue, reason: 'source is kept');
    });

    test('imports a multi-file book in order with offset chapters', () async {
      final a = env.source('tagged.mp3', 'Part 1.mp3');
      final b = env.source('untagged.mp3', 'same.mp3', 'x');
      final c = env.source('untagged.mp3', 'same.mp3', 'y');
      final reader = _reader({
        'Part 1.mp3': _meta(
          album: 'The Album',
          author: 'A. Writer',
          ms: 2000,
          chapters: [
            const EmbeddedChapter(
              title: 'One',
              start: Duration.zero,
              end: Duration(seconds: 2),
            ),
          ],
        ),
        'same.mp3': _meta(
          ms: 3000,
          chapters: [
            const EmbeddedChapter(
              title: 'Two',
              start: Duration.zero,
              end: Duration(seconds: 3),
            ),
          ],
        ),
        'same (2).mp3': _meta(ms: 1000),
      });
      final outcome = await env
          .pipeline(reader: reader)
          .import(ImportRequest(sourcePaths: [a, b, c], title: 'Folder'));

      final ok = outcome as ImportSucceeded;
      final details = (await env.repo.getBook(ok.bookId))!;
      expect(details.book.title, 'The Album');
      expect(details.book.author, 'A. Writer');
      expect(details.files.map((f) => f.relativePath), [
        'Part 1.mp3',
        'same.mp3',
        'same (2).mp3',
      ]);
      expect(details.files.map((f) => f.durationMs), [2000, 3000, 1000]);
      expect(details.chapters.map((c) => (c.title, c.startMs, c.endMs)), [
        ('One', 0, 2000),
        ('Two', 2000, 5000),
        // A part without chapters in a book with chapters is one chapter
        // named after its file (LIB-217).
        ('same', 5000, 6000),
      ]);
      expect(details.book.contentHash, startsWith('v1m:${2473 + 2 * 2384}:'));
      expect(env.booksTree(), hasLength(4));
    });

    test('a download names its chapters by the source titles, never by the '
        'staged file names, and keeps the source title', () async {
      final a = env.source('untagged.mp3', '0.mp3', 'a');
      final b = env.source('untagged.mp3', '1.mp3', 'b');
      final c = env.source('untagged.mp3', '2.mp3', 'c');
      final reader = _reader({
        '0.mp3': _meta(album: 'The Album', ms: 1000),
        '1.mp3': _meta(album: 'The Album', ms: 1000),
        '2.mp3': _meta(album: 'The Album', ms: 1000),
      });
      final outcome = await env
          .pipeline(reader: reader)
          .import(
            ImportRequest(
              sourcePaths: [a, b, c],
              title: 'Plugin Title',
              requestedTitleWins: true,
              fileTitles: const ['Preface', null, 'Chapter Two'],
            ),
          );
      final details = (await env.repo.getBook(
        (outcome as ImportSucceeded).bookId,
      ))!;
      expect(details.book.title, 'Plugin Title');
      expect(details.chapters.map((c) => (c.title, c.startMs, c.endMs)), [
        ('Preface', 0, 1000),
        ('Part 2', 1000, 2000),
        ('Chapter Two', 2000, 3000),
      ]);
    });

    test(
      'keeps a pre-assigned book id and echoes the idempotency key',
      () async {
        final src = env.source('untagged.mp3');
        const id = '0f8fad5b-d9cb-469f-a165-70867728950e';
        final outcome = await env.pipeline().import(
          ImportRequest(
            sourcePaths: [src],
            bookId: id,
            idempotencyKey: 'key-1',
            sourceId: 'librivox',
            sourceUrl: 'https://example.org/book.zip',
          ),
        );
        final ok = outcome as ImportSucceeded;
        expect(ok.bookId, id);
        expect(ok.idempotencyKey, 'key-1');
        expect(
          ok.book.title,
          'untagged',
          reason: 'falls back to the file name',
        );
        expect(ok.book.sourceId, 'librivox');
        expect(File('${env.books}/$id/untagged.mp3').existsSync(), isTrue);
      },
    );

    test('the isolate engine stops a running copy when cancelled', () async {
      final src = env.generated('big.mp3', 2 * 1024 * 1024);
      final token = ImportCancelToken();
      final task = env
          .pipeline(
            engine: const IsolateCopyEngine(fileSystem: _slowFileSystem),
            chunkSize: 32 * 1024,
          )
          .start(ImportRequest(sourcePaths: [src]), cancelToken: token);
      task.events.listen((e) {
        if (e is ImportProgress &&
            e.stage == ImportStage.copying &&
            e.fileBytesCopied > 0) {
          token.cancel();
        }
      });
      final outcome = await task.outcome;
      expect(outcome, isA<ImportCancelled>());
      expect((outcome as ImportCancelled).stage, ImportStage.copying);
      await expectNothingLeft();
    });
  });

  group('io layer', () {
    test('maps OS errors to import error kinds', () {
      expect(
        importIoErrorKindOf(const OSError('No space left on device', 28)),
        Platform.isWindows
            ? ImportIoErrorKind.other
            : ImportIoErrorKind.storageFull,
      );
      expect(
        importIoErrorKindOf(const OSError('No such file', 2)),
        ImportIoErrorKind.notFound,
      );
      expect(importIoErrorKindOf(null), ImportIoErrorKind.other);
    });

    test('the isolate engine reports a missing source as a failure', () async {
      final result = await const IsolateCopyEngine().copy(
        CopyJob(
          source: '${env.sources.path}/gone.mp3',
          destination: '${env.root.path}/out.part',
          expectedBytes: 10,
        ),
        cancelToken: ImportCancelToken(),
      );
      expect(
        result,
        isA<CopyFailed>()
            .having((f) => f.duringRead, 'duringRead', isTrue)
            .having((f) => f.error.kind, 'kind', ImportIoErrorKind.notFound),
      );
      expect(File('${env.root.path}/out.part').existsSync(), isFalse);
    });
  });

  group('content hash', () {
    test('is stable and equal for identical content', () async {
      final a = env.generated('a.mp3', 300 * 1024);
      final b = env.generated('b.mp3', 300 * 1024);
      const fs = IoImportFileSystem();
      final ha = await partialContentHash(fs, a, 300 * 1024);
      expect(await partialContentHash(fs, a, 300 * 1024), ha);
      expect(await partialContentHash(fs, b, 300 * 1024), ha);
      expect(ha, matches(RegExp(r'^v1:307200:[0-9a-f]{64}$')));

      final bytes = File(b).readAsBytesSync();
      bytes[bytes.length - 1] ^= 0xff;
      File(b).writeAsBytesSync(bytes);
      expect(await partialContentHash(fs, b, 300 * 1024), isNot(ha));
    });

    test('reads at most two windows of a big file', () async {
      final fs = MemoryImportFileSystem()
        ..addGeneratedFile('/src/huge.mp3', 3 * 1024 * 1024 * 1024);
      final hash = await partialContentHash(
        fs,
        '/src/huge.mp3',
        3 * 1024 * 1024 * 1024,
      );
      expect(hash, startsWith('v1:${3 * 1024 * 1024 * 1024}:'));
      expect(fs.bytesRead['/src/huge.mp3'], 2 * contentHashWindow);
    });

    test('identical imports get the same book hash', () async {
      final a = env.source('tagged.mp3', 'a.mp3');
      final b = env.source('tagged.mp3', 'b.mp3');
      final reader = _reader({'a.mp3': _meta(), 'b.mp3': _meta()});
      final p = env.pipeline(reader: reader);
      final first = await p.import(ImportRequest(sourcePaths: [a]));
      final second = await p.import(ImportRequest(sourcePaths: [b]));
      expect(
        (first as ImportSucceeded).book.contentHash,
        (second as ImportSucceeded).book.contentHash,
      );
      expect(bookContentHash(['v1:1:aa', 'v1:2:bb']), startsWith('v1m:3:'));
      expect(
        bookContentHash(['v1:1:aa', 'v1:2:bb']),
        isNot(bookContentHash(['v1:2:bb', 'v1:1:aa'])),
      );
    });
  });

  group('cancel', () {
    test('before the start leaves nothing', () async {
      final token = ImportCancelToken()..cancel();
      final outcome = await env.pipeline().import(
        ImportRequest(sourcePaths: [env.source('tagged.mp3')]),
        cancelToken: token,
      );
      expect((outcome as ImportCancelled).stage, ImportStage.validating);
      await expectNothingLeft();
    });

    test('while validating leaves nothing', () async {
      final token = ImportCancelToken();
      final outcome = await env
          .pipeline(
            hooks: ImportHooks(
              validateFile: (_) {
                token.cancel();
                return null;
              },
            ),
          )
          .import(
            ImportRequest(
              sourcePaths: [
                env.source('tagged.mp3'),
                env.source('untagged.mp3'),
              ],
            ),
            cancelToken: token,
          );
      expect((outcome as ImportCancelled).stage, ImportStage.validating);
      await expectNothingLeft();
    });

    test('while hashing leaves nothing', () async {
      final token = ImportCancelToken();
      final fs = HookedFileSystem(
        const IoImportFileSystem(),
        beforeRead: (_, _) => token.cancel(),
      );
      final outcome = await env
          .pipeline(fs: fs)
          .import(
            ImportRequest(
              sourcePaths: [
                env.source('tagged.mp3'),
                env.source('untagged.mp3'),
              ],
            ),
            cancelToken: token,
          );
      expect((outcome as ImportCancelled).stage, ImportStage.hashing);
      await expectNothingLeft();
    });

    test('while copying the second file removes the first copy, the temp '
        'file and the book directory', () async {
      final token = ImportCancelToken();
      final second = env.source('untagged.mp3');
      String? firstTemp;
      final fs = HookedFileSystem(
        const IoImportFileSystem(),
        beforeWrite: (path, written, _) {
          firstTemp ??= path;
          if (path != firstTemp && written > 0) {
            // Partway through the second file's temp copy.
            expect(
              Directory(env.books).listSync(recursive: true).map((e) => e.path),
              contains(endsWith(ImportLayout.tempSuffix)),
            );
            token.cancel();
          }
        },
      );
      final outcome = await env
          .pipeline(fs: fs, chunkSize: 512)
          .import(
            ImportRequest(sourcePaths: [env.source('tagged.mp3'), second]),
            cancelToken: token,
          );
      expect((outcome as ImportCancelled).stage, ImportStage.copying);
      await expectNothingLeft();
      expect(Directory(env.books).existsSync(), isTrue);
    });

    test('while reading metadata removes the copied files', () async {
      final token = ImportCancelToken();
      final reader = _CancellingReader(token, _reader());
      final outcome = await env
          .pipeline(reader: reader)
          .import(
            ImportRequest(
              sourcePaths: [
                env.source('tagged.mp3'),
                env.source('untagged.mp3'),
              ],
            ),
            cancelToken: token,
          );
      expect((outcome as ImportCancelled).stage, ImportStage.readingMetadata);
      await expectNothingLeft();
    });

    test('after persisting began the import completes', () async {
      final token = ImportCancelToken();
      final outcome = await env
          .pipeline(
            hooks: ImportHooks(
              beforePersist: (draft, _) {
                token.cancel();
                return draft;
              },
            ),
          )
          .import(
            ImportRequest(sourcePaths: [env.source('tagged.mp3')]),
            cancelToken: token,
          );
      final ok = outcome as ImportSucceeded;
      expect(await env.repo.getBook(ok.bookId), isNotNull);
      expect(env.booksTree(), [ok.bookId, '${ok.bookId}/tagged.mp3']);
    });
  });

  group('failures', () {
    test('a full disk mid-copy fails as storage full and cleans up', () async {
      final fs = HookedFileSystem(
        const IoImportFileSystem(),
        beforeWrite: (path, written, _) {
          if (written >= 1024) {
            throw const ImportIoException(
              ImportIoErrorKind.storageFull,
              'No space left on device',
            );
          }
        },
      );
      final outcome = await env
          .pipeline(fs: fs, chunkSize: 512)
          .import(ImportRequest(sourcePaths: [env.source('tagged.mp3')]));
      expect(outcome, _failedWith(ImportFailureKind.storageFull));
      await expectNothingLeft();
    });

    test('a failing rename fails and cleans up', () async {
      final fs = HookedFileSystem(
        const IoImportFileSystem(),
        beforeRename: (_, _) => throw const ImportIoException(
          ImportIoErrorKind.permissionDenied,
          'rename refused',
        ),
      );
      final outcome = await env
          .pipeline(fs: fs)
          .import(ImportRequest(sourcePaths: [env.source('tagged.mp3')]));
      expect(outcome, _failedWith(ImportFailureKind.writeFailed));
      await expectNothingLeft();
    });

    test('a source deleted mid-copy fails as missing', () async {
      final src = env.source('tagged.mp3');
      var copyReads = 0;
      final fs = HookedFileSystem(
        const IoImportFileSystem(),
        beforeCreateWrite: (_) => copyReads = 1,
        beforeRead: (path, chunk) {
          if (copyReads > 0 && copyReads++ == 2) {
            File(path).deleteSync();
            throw ImportIoException(ImportIoErrorKind.notFound, path);
          }
        },
      );
      final outcome = await env
          .pipeline(fs: fs, chunkSize: 512)
          .import(ImportRequest(sourcePaths: [src]));
      expect(outcome, _failedWith(ImportFailureKind.sourceMissing));
      await expectNothingLeft();
    });

    test('a source truncated mid-copy fails as changed', () async {
      final src = env.source('tagged.mp3');
      var copying = false;
      final fs = HookedFileSystem(
        const IoImportFileSystem(),
        beforeCreateWrite: (_) => copying = true,
        beforeRead: (path, chunk) {
          if (copying && chunk == 1) {
            File(path).writeAsBytesSync(const [1, 2, 3]);
          }
        },
      );
      final outcome = await env
          .pipeline(fs: fs, chunkSize: 512)
          .import(ImportRequest(sourcePaths: [src]));
      expect(outcome, _failedWith(ImportFailureKind.sourceChanged));
      await expectNothingLeft();
    });

    test('unreadable metadata is a typed per-file failure', () async {
      final bad = env.source('corrupt.mp3');
      final outcome = await env.pipeline().import(
        ImportRequest(sourcePaths: [env.source('tagged.mp3'), bad]),
      );
      final failed = outcome as ImportFailed;
      expect(failed.failures.single.kind, ImportFailureKind.metadataUnreadable);
      expect(failed.failures.single.sourcePath, bad);
      expect(
        failed.failures.single.metadataErrorKind,
        MetadataReadErrorKind.corruptFile,
      );
      await expectNothingLeft();
    });

    test('unsupported and missing files are listed before anything is '
        'written', () async {
      final txt = File('${env.sources.path}/notes.txt')..writeAsStringSync('x');
      final outcome = await env.pipeline().import(
        ImportRequest(
          sourcePaths: [
            env.source('tagged.mp3'),
            txt.path,
            '${env.sources.path}/gone.mp3',
            env.sources.path,
          ],
        ),
      );
      final failed = outcome as ImportFailed;
      expect(failed.failures.map((f) => f.kind), [
        ImportFailureKind.unsupportedFormat,
        ImportFailureKind.sourceMissing,
        ImportFailureKind.unsupportedFormat,
      ]);
      await expectNothingLeft();
      expect(Directory(env.books).existsSync(), isFalse);
    });

    test(
      'an existing book directory is a collision and is left alone',
      () async {
        const id = '6f1c2b7e-0000-4000-8000-000000000001';
        final existing = Directory('${env.books}/$id')
          ..createSync(recursive: true);
        File('${existing.path}/keep.mp3').writeAsStringSync('keep');
        final outcome = await env.pipeline().import(
          ImportRequest(sourcePaths: [env.source('tagged.mp3')], bookId: id),
        );
        expect(outcome, _failedWith(ImportFailureKind.destinationCollision));
        expect(File('${existing.path}/keep.mp3').readAsStringSync(), 'keep');
      },
    );

    test('a book id already in the library is a collision', () async {
      final book = await env.repo.createBook(const NewBook(title: 'Taken'));
      final outcome = await env.pipeline().import(
        ImportRequest(sourcePaths: [env.source('tagged.mp3')], bookId: book.id),
      );
      expect(outcome, _failedWith(ImportFailureKind.destinationCollision));
      expect(env.booksTree(), isEmpty);
    });

    test('an unusable book id is refused', () async {
      final outcome = await env.pipeline().import(
        ImportRequest(sourcePaths: [env.source('tagged.mp3')], bookId: '../x'),
      );
      expect(outcome, _failedWith(ImportFailureKind.invalidRequest));
      await expectNothingLeft();
    });

    test('a refused persist removes the copied files', () async {
      final outcome = await env.pipeline().import(
        ImportRequest(
          sourcePaths: [env.source('tagged.mp3')],
          parentId: 'no-such-folder',
        ),
      );
      expect(outcome, _failedWith(ImportFailureKind.persistFailed));
      await expectNothingLeft();
    });
  });

  group('memory-bounded copy', () {
    test('copies through one chunk-sized buffer', () async {
      const size = 64 * 1024 * 1024;
      const chunk = 64 * 1024;
      final fs = MemoryImportFileSystem()
        ..addGeneratedFile('/src/big.mp3', size);
      final outcome = await ImportPipeline(
        repository: env.repo,
        metadataReader: _reader(),
        storageRoot: const FixedStorageRoot('/root'),
        fileSystem: fs,
        copyEngine: InProcessCopyEngine(fs),
        chunkSize: chunk,
      ).import(ImportRequest(sourcePaths: ['/src/big.mp3']));

      final ok = outcome as ImportSucceeded;
      final stats = ok.files.single.copy;
      expect(stats.bytes, size);
      expect(stats.chunks, size ~/ chunk);
      expect(stats.bufferSize, chunk);
      expect(fs.maxReadRequest, lessThanOrEqualTo(chunk));
      expect(fs.maxWriteLength, chunk);
      expect(fs.writeCalls, size ~/ chunk);
      // One buffer for hashing (64 KiB) and one for copying: nothing grows
      // with the file.
      expect(fs.readBuffers.length, lessThanOrEqualTo(2));
      for (final b in fs.readBuffers) {
        expect(b.length, lessThanOrEqualTo(chunk));
      }
      expect(fs.lengthOf('/root/Books/${ok.bookId}/big.mp3'), size);
    });

    test('a 3 GB file does not grow the heap', () async {
      const size = 3 * 1024 * 1024 * 1024;
      final fs = MemoryImportFileSystem()
        ..addGeneratedFile('/src/big.mp3', size);
      final before = ProcessInfo.currentRss;
      final outcome = await ImportPipeline(
        repository: env.repo,
        metadataReader: _reader(),
        storageRoot: const FixedStorageRoot('/root'),
        fileSystem: fs,
        copyEngine: InProcessCopyEngine(fs),
      ).import(ImportRequest(sourcePaths: ['/src/big.mp3']));
      final grown = ProcessInfo.currentRss - before;

      final stats = (outcome as ImportSucceeded).files.single.copy;
      expect(stats.bytes, size);
      expect(stats.chunks, size ~/ defaultCopyChunkSize);
      expect(stats.bufferSize, defaultCopyChunkSize);
      expect(fs.readBuffers.length, lessThanOrEqualTo(2));
      expect(grown, lessThan(256 * 1024 * 1024));
    });

    test('copyInChunks reuses a single buffer', () async {
      final fs = MemoryImportFileSystem()..addGeneratedFile('/a', 10000);
      final reader = await fs.openRead('/a');
      await fs.createDirectory('/out');
      final writer = await fs.createWrite('/out/b');
      final stats = await copyInChunks(
        reader: reader,
        writer: writer,
        expectedBytes: 10000,
        chunkSize: 1000,
      );
      expect(stats!.chunks, 10);
      expect(fs.readBuffers, hasLength(1));
      expect(fs.lengthOf('/out/b'), 10000);
    });

    test('a full device stops the copy and removes the partial file', () async {
      final fs = MemoryImportFileSystem(capacityBytes: 8 * 1024 * 1024)
        ..addGeneratedFile('/src/big.mp3', 64 * 1024 * 1024);
      final outcome = await ImportPipeline(
        repository: env.repo,
        metadataReader: _reader(),
        storageRoot: const FixedStorageRoot('/root'),
        fileSystem: fs,
        copyEngine: InProcessCopyEngine(fs),
      ).import(ImportRequest(sourcePaths: ['/src/big.mp3']));
      expect(outcome, _failedWith(ImportFailureKind.storageFull));
      expect(fs.filesUnder('/root'), isEmpty);
      expect(fs.directoriesUnder('/root/Books'), isEmpty);
      expect(fs.usedBytes, 0);
      expect(await env.items(), isEmpty);
    });
  });

  group('stale imports', () {
    test('cleanUpStaleImports removes unfinished imports only', () async {
      final committed = await env.repo.createBook(const NewBook(title: 'Done'));
      void file(String rel, [String text = 'x']) {
        File('${env.books}/$rel')
          ..createSync(recursive: true)
          ..writeAsStringSync(text);
      }

      const orphan = '11111111-1111-4111-8111-111111111111';
      const plain = '22222222-2222-4222-8222-222222222222';
      file('$orphan/${ImportLayout.inProgressMarker}');
      file('$orphan/${ImportLayout.tempName('i1', 0)}');
      file('$orphan/a.mp3');
      file('${committed.id}/${ImportLayout.inProgressMarker}');
      file('${committed.id}/a.mp3');
      file('${committed.id}/${ImportLayout.tempName('i2', 1)}');
      file('$plain/a.mp3');
      file('$plain/${ImportLayout.tempName('i3', 0)}');

      final report = await env.pipeline().cleanUpStaleImports();

      expect(report.removedBookDirectories, ['Books/$orphan']);
      expect(report.completedBooks, [committed.id]);
      expect(report.removedTempFiles, hasLength(2));
      expect(
        env.booksTree(),
        [committed.id, '${committed.id}/a.mp3', plain, '$plain/a.mp3']..sort(),
      );
    });

    test(
      'an import that dies before persisting is removed on next start',
      () async {
        final hang = Completer<NewBook>();
        final first = env.pipeline(
          hooks: ImportHooks(beforePersist: (_, _) => hang.future),
        );
        final events = <ImportProgress>[];
        final task = first.start(
          ImportRequest(sourcePaths: [env.source('tagged.mp3')]),
        );
        task.events.listen((e) {
          if (e is ImportProgress) events.add(e);
        });
        while (events.isEmpty || events.last.stage != ImportStage.persisting) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        // The process dies here: the book directory holds the marker and the
        // file, the database has no row.
        expect(
          env.booksTree(),
          contains(endsWith('/${ImportLayout.inProgressMarker}')),
        );

        final report = await env.pipeline().cleanUpStaleImports();
        expect(report.removedBookDirectories, hasLength(1));
        await expectNothingLeft();
      },
    );

    test('directories of running imports are skipped', () async {
      final hang = Completer<void>();
      final p = env.pipeline(
        hooks: ImportHooks(
          beforePersist: (draft, _) async {
            await hang.future;
            return draft;
          },
        ),
      );
      final task = p.start(
        ImportRequest(sourcePaths: [env.source('tagged.mp3')]),
      );
      var persisting = false;
      task.events.listen((e) {
        if (e is ImportProgress && e.stage == ImportStage.persisting) {
          persisting = true;
        }
      });
      while (!persisting) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      final report = await p.cleanUpStaleImports();
      expect(report.removedBookDirectories, isEmpty);
      hang.complete();
      final ok = await task.outcome as ImportSucceeded;
      expect(env.booksTree(), [ok.bookId, '${ok.bookId}/tagged.mp3']);
    });
  });

  group('progress', () {
    test('events follow the stages and end with the outcome', () async {
      final task = env
          .pipeline(chunkSize: 256)
          .start(
            ImportRequest(
              sourcePaths: [
                env.source('tagged.mp3'),
                env.source('untagged.mp3'),
              ],
            ),
          );
      final events = <ImportEvent>[];
      task.events.listen(events.add);
      final outcome = await task.outcome;

      expect(events.last, isA<ImportFinished>());
      expect((events.last as ImportFinished).outcome, same(outcome));
      final progress = events.whereType<ImportProgress>().toList();
      expect(events.whereType<ImportFinished>(), hasLength(1));
      expect(progress.first.stage, ImportStage.validating);
      for (var i = 1; i < progress.length; i++) {
        expect(
          progress[i].stage.index,
          greaterThanOrEqualTo(progress[i - 1].stage.index),
        );
      }
      expect(progress.map((p) => p.stage).toSet(), ImportStage.values.toSet());
      final copying = progress
          .where((p) => p.stage == ImportStage.copying)
          .toList();
      for (var i = 1; i < copying.length; i++) {
        expect(
          copying[i].bytesCopied,
          greaterThanOrEqualTo(copying[i - 1].bytesCopied),
        );
      }
      expect(copying.last.bytesCopied, 2473 + 2384);
      expect(copying.last.bytesTotal, 2473 + 2384);
      expect(copying.last.fileIndex, 1);
      expect(copying.last.fileCount, 2);
      expect(copying.last.fileBytesCopied, copying.last.fileBytesTotal);
      expect(
        copying.where((p) => p.fileIndex == 0 && p.fileBytesCopied > 0).length,
        greaterThan(5),
        reason: 'with no interval every chunk is reported',
      );
    });

    test('byte progress is throttled', () async {
      final fs = MemoryImportFileSystem()
        ..addGeneratedFile('/src/big.mp3', 1024 * 1024);
      final task = ImportPipeline(
        repository: env.repo,
        metadataReader: _reader(),
        storageRoot: const FixedStorageRoot('/root'),
        fileSystem: fs,
        copyEngine: InProcessCopyEngine(fs),
        chunkSize: 4096,
        progressInterval: const Duration(hours: 1),
      ).start(ImportRequest(sourcePaths: ['/src/big.mp3']));
      final copying = <ImportProgress>[];
      task.events.listen((e) {
        if (e is ImportProgress && e.stage == ImportStage.copying) {
          copying.add(e);
        }
      });
      expect(await task.outcome, isA<ImportSucceeded>());
      // 256 chunks, but only: file start, first chunk, last chunk, renamed.
      expect(copying.length, lessThanOrEqualTo(4));
      expect(copying.last.fileBytesCopied, 1024 * 1024);
    });
  });
}

/// A file system for the worker isolate whose reads are slow, so a cancel
/// arrives while the copy is still running.
ImportFileSystem _slowFileSystem() => HookedFileSystem(
  const IoImportFileSystem(),
  beforeRead: (_, _) => Future<void>.delayed(const Duration(milliseconds: 10)),
);

final class _CancellingReader implements MetadataReader {
  _CancellingReader(this.token, this.inner);
  final ImportCancelToken token;
  final MetadataReader inner;

  @override
  Future<AudioMetadata> read(String absolutePath, {AudioFormat? format}) {
    token.cancel();
    return inner.read(absolutePath);
  }
}
