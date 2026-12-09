import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:image/image.dart' as img;
import 'package:test/test.dart';

import '../bdd/runner.dart' show findRepoRoot;
import '../support/fake_metadata_reader.dart';
import '../support/import_test_file_systems.dart';

final _audioDir =
    '${findRepoRoot().path}/packages/golpo_core/test/fixtures/audio';

/// A 2000x1000 JPEG, larger than the cover bound.
Uint8List bigJpeg() => Uint8List.fromList(
  img.encodeJpg(
    img.Image(width: 2000, height: 1000)..clear(img.ColorRgb8(200, 30, 30)),
  ),
);

/// A temp storage root, an input directory and an in-memory library.
final class _Env {
  _Env({this.limits = const FolderImportLimits(), ImportHooks? extraHooks}) {
    tmp = Directory.systemTemp.createTempSync('golpo_folder_');
    final real = tmp.resolveSymbolicLinksSync();
    root = Directory('$real/root')..createSync();
    input = Directory('$real/in')..createSync();
    outside = Directory('$real/outside')..createSync();
    db = LibraryDatabase(NativeDatabase.memory());
    repo = DriftLibraryRepository(db);
    reader = const TagMetadataReader();
    final preflight = ImportPreflight(fileSystem: fs, metadataReader: reader);
    pipeline = ImportPipeline(
      repository: repo,
      metadataReader: reader,
      storageRoot: FixedStorageRoot(root.path),
      fileSystem: hooked,
      copyEngine: InProcessCopyEngine(hooked),
      progressInterval: Duration.zero,
      hooks: ImportHooks(
        validateFile: preflight.check,
        beforePersist: extraHooks?.beforePersist,
      ),
    );
    importer = FolderImporter(
      pipeline: pipeline,
      repository: repo,
      lister: fs,
      limits: limits,
    );
  }

  final FolderImportLimits limits;
  late final Directory tmp;
  late final Directory root;
  late final Directory input;
  late final Directory outside;
  late final LibraryDatabase db;
  late final DriftLibraryRepository repo;
  late final MetadataReader reader;
  late final ImportPipeline pipeline;
  late final FolderImporter importer;
  final IoImportFileSystem fs = const IoImportFileSystem();
  late final HookedFileSystem hooked = HookedFileSystem(fs);

  /// Copies fixture [fixture] to [relative] below the input directory.
  String audio(String relative, [String fixture = 'tagged.mp3']) {
    final target = File('${input.path}/$relative')
      ..parent.createSync(recursive: true);
    return File('$_audioDir/$fixture').copySync(target.path).path;
  }

  String file(String relative, List<int> bytes) {
    final target = File('${input.path}/$relative')
      ..parent.createSync(recursive: true);
    target.writeAsBytesSync(bytes);
    return target.path;
  }

  Future<FolderImportResult> import(
    String relative, {
    ImportCancelToken? token,
  }) => importer.importFolder('${input.path}/$relative', cancelToken: token);

  /// Files (not directories) under the storage root, relative paths.
  List<String> rootFiles() => [
    for (final e in root.listSync(recursive: true))
      if (e is File) e.path.substring(root.path.length + 1),
  ]..sort();

  Future<void> dispose() async {
    await db.close();
    tmp.deleteSync(recursive: true);
  }
}

void main() {
  group('folder import', _folderTests);
  _tagRules();
}

void _folderTests() {
  late _Env env;
  tearDown(() => env.dispose());

  group('one folder, one book', () {
    setUp(() => env = _Env());

    test('parts in natural order and the duration is the sum', () async {
      env
        ..audio('Book/Part 2.mp3')
        ..audio('Book/Part 10.mp3')
        ..audio('Book/Part 1.mp3');
      final result = await env.import('Book');

      expect(result.summary.imported, hasLength(1));
      final details = (await env.repo.getBook(
        result.summary.imported.single.bookId,
      ))!;
      expect(
        [for (final f in details.files) f.relativePath],
        ['Part 1.mp3', 'Part 2.mp3', 'Part 10.mp3'],
      );
      expect(details.files.fold<int>(0, (s, f) => s + f.durationMs), 3000);
      expect(details.book.title, 'Fixture Album', reason: 'consistent album');
      expect(details.book.author, 'Fixture Author');
      expect(result.createdFolderIds, isEmpty);
    });

    test('a part without tags does not spoil a consistent album', () async {
      env
        ..audio('My Folder/1.mp3')
        ..audio('My Folder/2.mp3', 'untagged.mp3');
      final result = await env.import('My Folder');
      expect(result.summary.imported.single.title, 'Fixture Album');
    });

    test('untagged parts: the folder name is the title, no author', () async {
      env
        ..audio('Named/1.mp3', 'untagged.mp3')
        ..audio('Named/2.mp3', 'untagged.mp3');
      final result = await env.import('Named');
      expect(result.summary.imported.single.title, 'Named');
      final book = await env.repo.getItem(
        result.summary.imported.single.bookId,
      );
      expect((book! as LibraryBook).author, isNull);
    });

    test('junk files are ignored and reported', () async {
      env
        ..audio('B/1.mp3')
        ..file('B/.DS_Store', [1])
        ..file('B/Thumbs.db', [1])
        ..file('B/notes.txt', [1])
        ..file('B/empty.mp3', [])
        ..file('B/__MACOSX/1.mp3', [1, 2, 3]);
      final result = await env.import('B');
      expect(result.summary.imported, hasLength(1));
      final details = (await env.repo.getBook(
        result.summary.imported.single.bookId,
      ))!;
      expect(details.files, hasLength(1));
      expect(result.ignored.map((i) => i.reason).toSet(), {
        IgnoreReason.hidden,
        IgnoreReason.systemFile,
        IgnoreReason.notAudio,
        IgnoreReason.emptyFile,
      });
    });

    test('a folder without audio creates nothing', () async {
      env
        ..file('Docs/readme.txt', [1])
        ..file('Docs/cover.jpg', bigJpeg());
      final result = await env.import('Docs');
      expect(result.noAudioFound, isTrue);
      expect(result.summary.imported, isEmpty);
      expect(result.summary.rejected.single.fileName, 'Docs');
      expect(result.summary.rejected.single.reason.label, 'no audio found');
      expect(await env.repo.listChildren(null), isEmpty);
      expect(env.rootFiles(), isEmpty);
    });

    test('a missing folder is reported, not thrown', () async {
      final result = await env.import('Nope');
      expect(result.scanError?.kind, FolderScanErrorKind.notAFolder);
      expect(result.summary.rejected, hasLength(1));
      expect(await env.repo.listChildren(null), isEmpty);
    });
  });

  group('covers', () {
    setUp(() => env = _Env());

    test('a cover file is re-encoded and stored under Covers/', () async {
      env
        ..audio('B/1.mp3', 'untagged.mp3')
        ..file('B/cover.jpg', bigJpeg());
      final result = await env.import('B');
      final book =
          (await env.repo.getItem(result.summary.imported.single.bookId))!
              as LibraryBook;

      expect(book.coverPath, 'Covers/${book.id}.jpg');
      expect(RelativePath.tryParse(book.coverPath!), isNotNull);
      final stored = File('${env.root.path}/${book.coverPath}');
      expect(stored.existsSync(), isTrue);
      final decoded = img.decodeJpg(stored.readAsBytesSync())!;
      expect(decoded.width, CoverLimits.maxEdge);
      expect(decoded.height, 512);
      // The source image is untouched.
      expect(
        File('${env.input.path}/B/cover.jpg').readAsBytesSync(),
        bigJpeg(),
      );
      expect(env.rootFiles().where((f) => f.startsWith('Covers/')), [
        'Covers/${book.id}.jpg',
      ]);
    });

    test('an embedded cover wins over a cover file', () async {
      env
        ..audio('B/1.mp3', 'cover-small.mp3')
        ..file('B/cover.jpg', bigJpeg());
      final result = await env.import('B');
      final book =
          (await env.repo.getItem(result.summary.imported.single.bookId))!
              as LibraryBook;
      final embedded = (await env.reader.read('$_audioDir/cover-small.mp3'))
          .cover!;
      expect(
        File('${env.root.path}/${book.coverPath}').readAsBytesSync(),
        embedded.bytes,
      );
    });

    test('an embedded cover alone is persisted too', () async {
      env.audio('B/1.mp3', 'cover-small.mp3');
      final result = await env.import('B');
      final book =
          (await env.repo.getItem(result.summary.imported.single.bookId))!
              as LibraryBook;
      expect(book.coverPath, 'Covers/${book.id}.jpg');
      expect(
        File('${env.root.path}/${book.coverPath}').lengthSync(),
        greaterThan(0),
      );
    });

    test('no cover anywhere leaves the book without one', () async {
      env.audio('B/1.mp3', 'untagged.mp3');
      final result = await env.import('B');
      final book =
          (await env.repo.getItem(result.summary.imported.single.bookId))!
              as LibraryBook;
      expect(book.coverPath, isNull);
      expect(env.rootFiles().where((f) => f.startsWith('Covers/')), isEmpty);
    });

    test('a corrupt cover file is ignored, the book still imports', () async {
      env
        ..audio('B/1.mp3', 'untagged.mp3')
        ..file('B/cover.jpg', [1, 2, 3, 4]);
      final result = await env.import('B');
      expect(result.summary.imported, hasLength(1));
      final book =
          (await env.repo.getItem(result.summary.imported.single.bookId))!
              as LibraryBook;
      expect(book.coverPath, isNull);
    });
  });

  group('library folders', () {
    setUp(() => env = _Env());

    test('subfolders become a library folder of books', () async {
      env
        ..audio('Shelf/Book B/1.mp3')
        ..audio('Shelf/Book A/1.mp3');
      final result = await env.import('Shelf');
      expect(result.summary.imported, hasLength(2));
      expect(result.createdFolderIds, hasLength(1));
      final folder = (await env.repo.getItem(result.createdFolderIds.single))!;
      expect(folder, isA<LibraryFolder>());
      expect(folder.title, 'Shelf');
      expect(folder.parentId, isNull);
      final children = await env.repo.listChildren(folder.id);
      expect(children, hasLength(2));
      expect(children.every((c) => c is LibraryBook), isTrue);
    });

    test('nested folders mirror the structure', () async {
      env
        ..audio('Authors/Tolkien/Hobbit/1.mp3')
        ..audio('Authors/Tolkien/LotR/1.mp3')
        ..audio('Authors/Adams/Guide/1.mp3');
      final result = await env.import('Authors');
      expect(result.summary.imported, hasLength(3));
      expect(result.createdFolderIds, hasLength(3));
      final top = (await env.repo.listChildren(null)).single;
      expect(top.title, 'Authors');
      final authors = await env.repo.listChildren(top.id);
      expect([for (final a in authors) a.title], ['Adams', 'Tolkien']);
      for (final author in authors) {
        expect(author, isA<LibraryFolder>());
        expect(await env.repo.listChildren(author.id), isNotEmpty);
      }
    });

    test('disc folders are one book', () async {
      env
        ..audio('Big/CD2/01.mp3')
        ..audio('Big/CD1/02.mp3')
        ..audio('Big/CD1/01.mp3');
      final result = await env.import('Big');
      expect(result.createdFolderIds, isEmpty);
      final details = (await env.repo.getBook(
        result.summary.imported.single.bookId,
      ))!;
      expect(
        [for (final f in details.files) f.relativePath],
        ['01.mp3', '02.mp3', '01 (2).mp3'],
      );
    });

    test('mixed content: the loose book comes first', () async {
      env
        ..audio('Mixed/Alpha/1.mp3')
        ..audio('Mixed/loose.mp3', 'untagged.mp3');
      final result = await env.import('Mixed');
      final folder = result.createdFolderIds.single;
      final children = await env.repo.listChildren(folder);
      expect(children, hasLength(2));
      expect(children.first.title, 'Mixed');
      expect(children.last.title, 'Fixture Title');
    });

    test('imports into a given parent folder', () async {
      final parent = await env.repo.createFolder(title: 'Inbox');
      env.audio('B/1.mp3');
      final result = await env.importer.importFolder(
        '${env.input.path}/B',
        parentId: parent.id,
      );
      expect(
        (await env.repo.getItem(result.summary.imported.single.bookId))!
            .parentId,
        parent.id,
      );
    });

    test(
      'a folder whose books are all rejected leaves no empty folder',
      () async {
        env
          ..file('Shelf/A/1.mp3', [1, 2, 3])
          ..file('Shelf/B/1.mp3', [4, 5, 6]);
        final result = await env.import('Shelf');
        expect(result.summary.imported, isEmpty);
        expect(result.summary.rejected, isNotEmpty);
        expect(await env.repo.listChildren(null), isEmpty);
        expect(result.createdFolderIds, isEmpty);
        expect(env.rootFiles(), isEmpty);
      },
    );
  });

  group('limits', () {
    test('too deep: typed error and nothing created', () async {
      env = _Env(limits: const FolderImportLimits(maxDepth: 2));
      env.audio('A/B/C/D/1.mp3');
      final result = await env.import('A');
      expect(result.scanError?.kind, FolderScanErrorKind.tooDeep);
      expect(
        result.summary.rejected.single.reason,
        RejectionReason.folderTooLarge,
      );
      expect(await env.repo.listChildren(null), isEmpty);
    });

    test('too many entries: typed error and nothing created', () async {
      env = _Env(limits: const FolderImportLimits(maxEntries: 5));
      for (var i = 0; i < 6; i++) {
        env.audio('A/$i.mp3');
      }
      final result = await env.import('A');
      expect(result.scanError?.kind, FolderScanErrorKind.tooManyEntries);
      expect(await env.repo.listChildren(null), isEmpty);
    });
  });

  group('symlinks', () {
    setUp(() => env = _Env());

    test('links pointing outside are not followed', () async {
      File('$_audioDir/tagged.mp3').copySync('${env.outside.path}/secret.mp3');
      Directory('${env.outside.path}/Hidden Book').createSync();
      File('$_audioDir/tagged.mp3')
          .copySync('${env.outside.path}/Hidden Book/1.mp3');
      env.audio('Shelf/Real/1.mp3');
      Link('${env.input.path}/Shelf/Real/secret.mp3')
          .createSync('${env.outside.path}/secret.mp3');
      Link('${env.input.path}/Shelf/Linked')
          .createSync('${env.outside.path}/Hidden Book');

      final result = await env.import('Shelf');

      expect(result.summary.imported, hasLength(1));
      final details = (await env.repo.getBook(
        result.summary.imported.single.bookId,
      ))!;
      expect(details.files, hasLength(1));
      expect(
        result.ignored.where((i) => i.reason == IgnoreReason.symlink),
        hasLength(2),
      );
      expect(env.rootFiles().where((f) => f.contains('secret')), isEmpty);
    });
  });

  group('cancel and failure', () {
    setUp(() => env = _Env());

    test(
      'cancel in the second book keeps the first, nothing partial',
      () async {
        for (final name in ['A', 'B', 'C']) {
          env.audio('Shelf/$name/1.mp3');
          env.audio('Shelf/$name/2.mp3');
        }
        final token = ImportCancelToken();
        var creates = 0;
        env.hooked.beforeCreateWrite = (path) {
          // Marker files are created through createWrite too; the copies of
          // the second book are the 4th and later temp files.
          if (path.endsWith('.part') && ++creates == 3) token.cancel();
        };
        final result = await env.import('Shelf', token: token);

        expect(result.summary.cancelled, isTrue);
        expect(result.summary.imported, hasLength(1));
        expect(result.summary.notAttempted, isNotEmpty);
        final folder = result.createdFolderIds.single;
        final books = await env.repo.listChildren(folder);
        expect(books, hasLength(1), reason: 'only the finished book remains');
        // No stray file: only the finished book's files (and no markers/temps).
        final files = env.rootFiles();
        expect(files.where((f) => f.contains('.golpo-import')), isEmpty);
        expect(files.where((f) => f.startsWith('Books/')), hasLength(2));
        expect(
          files.every((f) => f.startsWith('Books/${books.single.id}/')),
          isTrue,
        );
      },
    );

    test('cancel in the first book leaves no folder and no files', () async {
      env
        ..audio('Shelf/A/1.mp3')
        ..audio('Shelf/B/1.mp3');
      final token = ImportCancelToken();
      env.hooked.beforeCreateWrite = (path) {
        if (path.endsWith('.part')) token.cancel();
      };
      final result = await env.import('Shelf', token: token);
      expect(result.summary.cancelled, isTrue);
      expect(result.summary.imported, isEmpty);
      expect(result.createdFolderIds, isEmpty);
      expect(await env.repo.listChildren(null), isEmpty);
      expect(env.rootFiles(), isEmpty);
    });

    test('cancelled before the start does nothing', () async {
      env.audio('B/1.mp3');
      final token = ImportCancelToken()..cancel();
      final result = await env.import('B', token: token);
      expect(result.summary.cancelled, isTrue);
      expect(await env.repo.listChildren(null), isEmpty);
      expect(env.rootFiles(), isEmpty);
    });

    test('a failing persist removes the book files and the cover', () async {
      await env.dispose();
      env = _Env(
        extraHooks: ImportHooks(
          beforePersist: (draft, files) => throw StateError('boom'),
        ),
      );
      env
        ..audio('B/1.mp3', 'untagged.mp3')
        ..file('B/cover.jpg', bigJpeg());
      final result = await env.import('B');
      expect(result.summary.imported, isEmpty);
      expect(result.summary.rejected, hasLength(1));
      expect(env.rootFiles(), isEmpty);
      expect(await env.repo.listChildren(null), isEmpty);
    });

    test('stale cover temp files are cleaned on start', () async {
      final covers = Directory('${env.root.path}/Covers')..createSync();
      File('${covers.path}/${ImportLayout.tempName('x', 0)}')
          .writeAsBytesSync([1]);
      File('${covers.path}/keep.jpg').writeAsBytesSync([1]);
      await env.pipeline.cleanUpStaleImports();
      expect(env.rootFiles(), ['Covers/keep.jpg']);
    });
  });
}

/// Title and author of a multi-part book when the tags disagree.
void _tagRules() {
  group('book title and author from tags', () {
    late Directory tmp;
    late LibraryDatabase db;
    late DriftLibraryRepository repo;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('golpo_tags_');
      db = LibraryDatabase(NativeDatabase.memory());
      repo = DriftLibraryRepository(db);
    });
    tearDown(() async {
      await db.close();
      tmp.deleteSync(recursive: true);
    });

    AudioMetadata tags({String? album, String? author}) => AudioMetadata(
      format: AudioFormat.mp3,
      duration: const Duration(minutes: 1),
      album: album,
      author: author,
    );

    Future<LibraryBook> importWith(
      Map<String, Object> metadata, {
      String? folderName,
    }) async {
      final real = tmp.resolveSymbolicLinksSync();
      Directory('$real/root').createSync();
      const fs = IoImportFileSystem();
      final sources = [
        for (final name in metadata.keys)
          File('$_audioDir/tagged.mp3').copySync('$real/$name').path,
      ];
      final pipeline = ImportPipeline(
        repository: repo,
        metadataReader: FakeMetadataReader(metadata, true),
        storageRoot: FixedStorageRoot('$real/root'),
        fileSystem: fs,
        copyEngine: const InProcessCopyEngine(fs),
        progressInterval: Duration.zero,
      );
      final outcome = await pipeline.import(
        ImportRequest(sourcePaths: sources, title: folderName),
      );
      return (outcome as ImportSucceeded).book;
    }

    test('the same album and author: used', () async {
      final book = await importWith({
        '1.mp3': tags(album: ' The Album ', author: 'Ann'),
        '2.mp3': tags(album: 'the album', author: 'ANN'),
      }, folderName: 'Folder');
      expect(book.title, 'The Album');
      expect(book.author, 'Ann');
    });

    test(
      'different albums: the folder name; different authors: none',
      () async {
        final book = await importWith({
          '1.mp3': tags(album: 'One', author: 'Ann'),
          '2.mp3': tags(album: 'Two', author: 'Bob'),
        }, folderName: 'Folder');
        expect(book.title, 'Folder');
        expect(book.author, isNull);
      },
    );
  });
}
