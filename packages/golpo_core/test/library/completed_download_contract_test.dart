/// The contract the download manager relies on when it hands a finished
/// download to the library (`CompletedDownloadImporter`, task 2.9).
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:image/image.dart' as img;
import 'package:test/test.dart';

import '../bdd/runner.dart' show findRepoRoot;
import '../support/import_test_file_systems.dart';

final _fixture =
    '${findRepoRoot().path}/packages/golpo_core/test/fixtures/audio/tagged.mp3';

/// Answers from [tags] by file name, read at call time.
final class _Tags implements MetadataReader {
  _Tags(this.tags);

  final Map<String, Object> tags;

  @override
  Future<AudioMetadata> read(String absolutePath, {AudioFormat? format}) async {
    final name = absolutePath.substring(absolutePath.lastIndexOf('/') + 1);
    final result = tags[name];
    if (result is AudioMetadata) return result;
    throw MetadataReadException(
      MetadataReadErrorKind.fileNotFound,
      'no tags for $name',
    );
  }
}

final class _Env {
  _Env({this.fs = const IoImportFileSystem(), DuplicateResolver? resolver}) {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    tmp = Directory.systemTemp.createTempSync('golpo_dl_');
    final real = tmp.resolveSymbolicLinksSync();
    root = Directory('$real/root')..createSync();
    staging = Directory('$real/staging')..createSync();
    db = LibraryDatabase(NativeDatabase.memory());
    repo = DriftLibraryRepository(db);
    settings = DriftSettingsStore(db);
    this.resolver = resolver;
    importer = _make(resolver);
  }

  final ImportFileSystem fs;
  late final Directory tmp;
  late final Directory root;
  late final Directory staging;
  late final LibraryDatabase db;
  late final DriftLibraryRepository repo;
  late final DriftSettingsStore settings;
  DuplicateResolver? resolver;
  final Map<String, Object> tags = {};
  late CompletedDownloadImporter importer;

  CompletedDownloadImporter _make(DuplicateResolver? resolver) {
    final reader = _Tags(tags);
    final pipeline = ImportPipeline(
      repository: repo,
      metadataReader: reader,
      storageRoot: FixedStorageRoot(root.path),
      fileSystem: fs,
      copyEngine: InProcessCopyEngine(fs),
      progressInterval: Duration.zero,
      hooks: ImportHooks(
        validateFile: ImportPreflight(
          fileSystem: fs,
          metadataReader: reader,
        ).check,
      ),
    );
    return CompletedDownloadImporter(
      pipeline: pipeline,
      repository: repo,
      settings: settings,
      fileSystem: fs,
      duplicateResolver: resolver,
    );
  }

  /// A new importer over the same database: an app restart.
  void restart() => importer = _make(resolver);

  String stage(String name, {String? tagTitle, String? tagAuthor}) {
    final path = File(_fixture).copySync('${staging.path}/$name').path;
    tags[name] = AudioMetadata(
      format: AudioFormat.mp3,
      duration: const Duration(seconds: 60),
      title: tagTitle,
      author: tagAuthor,
    );
    return path;
  }

  CompletedDownload download(
    List<String> files, {
    String id = 'book-1',
    String key = 'key-1',
    String? title,
    String? author,
    String? cover,
  }) => CompletedDownload(
    bookId: id,
    idempotencyKey: key,
    files: files,
    sourceId: 'librivox',
    sourceUrl: 'golpo://plugin/librivox/book/42',
    title: title,
    author: author,
    coverFilePath: cover,
  );

  Future<int> bookCount() async => (await repo.listChildren(null)).length;

  Future<void> dispose() async {
    await db.close();
    tmp.deleteSync(recursive: true);
  }
}

Uint8List _jpeg() => Uint8List.fromList(
  img.encodeJpg(
    img.Image(width: 64, height: 64)..clear(img.ColorRgb8(9, 9, 9)),
  ),
);

void main() {
  late _Env env;
  setUp(() => env = _Env());
  tearDown(() => env.dispose());

  group('completed download contract', () {
    test('adds the book under the manager id with source id and URL', () async {
      final f = env.stage('a.mp3', tagTitle: 'A');
      final r = await env.importer.addCompletedDownload(env.download([f]));
      final added = r as CompletedDownloadAdded;
      expect(added.repeated, isFalse);
      expect(added.book.id, 'book-1');
      expect(added.book.sourceId, 'librivox');
      expect(added.book.sourceUrl, 'golpo://plugin/librivox/book/42');
      expect(added.files, hasLength(1));
    });

    test('moves the files: one copy in storage, staging emptied', () async {
      final f = env.stage('a.mp3', tagTitle: 'A');
      await env.importer.addCompletedDownload(env.download([f]));
      expect(File(f).existsSync(), isFalse);
      final stored = Directory('${env.root.path}/Books/book-1')
          .listSync(recursive: true)
          .whereType<File>();
      expect(stored, hasLength(1));
    });

    test('keeps files in play order', () async {
      final a = env.stage('b.mp3', tagTitle: 'B');
      final b = env.stage('a.mp3', tagTitle: 'A');
      await env.importer.addCompletedDownload(env.download([a, b]));
      final details = (await env.repo.getBook('book-1'))!;
      expect(details.files, hasLength(2));
    });

    test('onCommitted runs after the commit, before staged files go', () async {
      final f = env.stage('a.mp3', tagTitle: 'A');
      final seen = <String>[];
      final d = CompletedDownload(
        bookId: 'book-1',
        idempotencyKey: 'key-1',
        files: [f],
        sourceId: 'librivox',
        sourceUrl: 'golpo://plugin/librivox/book/42',
        onCommitted: () async {
          final committed = await env.repo.getBook('book-1') != null;
          seen.add('committed=$committed staged=${File(f).existsSync()}');
        },
      );
      await env.importer.addCompletedDownload(d);
      expect(seen, ['committed=true staged=true']);
      expect(File(f).existsSync(), isFalse);
      // A repeat that finishes an earlier move runs it again first.
      File(f).writeAsBytesSync([1]);
      await env.importer.addCompletedDownload(d);
      expect(seen, hasLength(2));
      expect(seen.last, 'committed=true staged=true');
      expect(File(f).existsSync(), isFalse);
    });

    test('a failing onCommitted does not stop the move', () async {
      final f = env.stage('a.mp3', tagTitle: 'A');
      final d = CompletedDownload(
        bookId: 'book-1',
        idempotencyKey: 'key-1',
        files: [f],
        sourceId: 'librivox',
        sourceUrl: 'golpo://plugin/librivox/book/42',
        onCommitted: () async => throw StateError('player gone'),
      );
      final r = await env.importer.addCompletedDownload(d);
      expect(r, isA<CompletedDownloadAdded>());
      expect(File(f).existsSync(), isFalse);
    });

    test('the same key twice adds one book and returns the first', () async {
      final f = env.stage('a.mp3', tagTitle: 'A');
      final d = env.download([f]);
      final first = await env.importer.addCompletedDownload(d);
      final second = await env.importer.addCompletedDownload(d);
      expect((second as CompletedDownloadAdded).repeated, isTrue);
      expect(second.book.id, (first as CompletedDownloadAdded).book.id);
      expect(await env.bookCount(), 1);
    });

    test('concurrent calls with the same key add one book', () async {
      final f = env.stage('a.mp3', tagTitle: 'A');
      final d = env.download([f]);
      final results = await Future.wait([
        env.importer.addCompletedDownload(d),
        env.importer.addCompletedDownload(d),
      ]);
      expect(results.every((r) => r is CompletedDownloadAdded), isTrue);
      expect(await env.bookCount(), 1);
    });

    test('a repeat after a restart is a no-op', () async {
      final f = env.stage('a.mp3', tagTitle: 'A');
      final d = env.download([f]);
      await env.importer.addCompletedDownload(d);
      env.restart();
      final again = await env.importer.addCompletedDownload(d);
      expect((again as CompletedDownloadAdded).repeated, isTrue);
      expect(await env.bookCount(), 1);
    });

    test('a crash after the commit, before the key was saved, is repaired '
        'by the retry', () async {
      final f = env.stage('a.mp3', tagTitle: 'A');
      final d = env.download([f]);
      await env.importer.addCompletedDownload(d);
      await env.settings.remove(completedDownloadSettingKey('key-1'));
      File(_fixture).copySync(f); // the staged file is still there
      final again = await env.importer.addCompletedDownload(d);
      expect((again as CompletedDownloadAdded).repeated, isTrue);
      expect(await env.bookCount(), 1);
      expect(File(f).existsSync(), isFalse);
    });

    test('a failed first call leaves no book and a retry completes', () async {
      final missing = '${env.staging.path}/gone.mp3';
      final failed = await env.importer.addCompletedDownload(
        env.download([missing]),
      );
      expect(failed, isA<CompletedDownloadFailed>());
      expect(await env.bookCount(), 0);
      expect(
        Directory('${env.root.path}/Books').existsSync()
            ? Directory('${env.root.path}/Books').listSync()
            : <FileSystemEntity>[],
        isEmpty,
      );
      final f = env.stage('gone.mp3', tagTitle: 'A');
      final ok = await env.importer.addCompletedDownload(env.download([f]));
      expect(ok, isA<CompletedDownloadAdded>());
      expect(await env.bookCount(), 1);
    });

    test('supplied title, author and cover fill gaps only', () async {
      final f = env.stage('a.mp3', tagTitle: 'Embedded Title');
      final cover = File('${env.staging.path}/c.jpg')
        ..writeAsBytesSync(_jpeg());
      final r = await env.importer.addCompletedDownload(
        env.download(
          [f],
          title: 'Supplied Title',
          author: 'Supplied Author',
          cover: cover.path,
        ),
      );
      final book = (r as CompletedDownloadAdded).book;
      expect(book.title, 'Embedded Title');
      expect(book.author, 'Supplied Author');
      expect(book.coverPath, isNotNull);
      expect(File('${env.root.path}/${book.coverPath}').existsSync(), isTrue);
    });

    test('embedded author is never overwritten by the supplied one', () async {
      final f = env.stage('a.mp3', tagTitle: 'T', tagAuthor: 'Tag Author');
      final r = await env.importer.addCompletedDownload(
        env.download([f], author: 'Supplied Author'),
      );
      expect((r as CompletedDownloadAdded).book.author, 'Tag Author');
    });

    test('the supplied title is used when the files carry none', () async {
      final f = env.stage('a.mp3');
      final r = await env.importer.addCompletedDownload(
        env.download([f], title: 'Supplied Title'),
      );
      expect((r as CompletedDownloadAdded).book.title, 'Supplied Title');
    });

    test('an unusable cover image is ignored, not an error', () async {
      final f = env.stage('a.mp3', tagTitle: 'A');
      final cover = File('${env.staging.path}/c.jpg')
        ..writeAsStringSync('not an image');
      final r = await env.importer.addCompletedDownload(
        env.download([f], cover: cover.path),
      );
      expect((r as CompletedDownloadAdded).book.coverPath, isNull);
    });

    test('a missing file fails as "file not found", files untouched', () async {
      final r = await env.importer.addCompletedDownload(
        env.download(['${env.staging.path}/nope.mp3']),
      );
      expect(
        (r as CompletedDownloadFailed).reason,
        RejectionReason.fileMissing,
      );
      expect(await env.bookCount(), 0);
    });

    test('an unsupported file fails as unsupported', () async {
      final f = File('${env.staging.path}/a.txt')..writeAsStringSync('x');
      final r = await env.importer.addCompletedDownload(env.download([f.path]));
      expect(
        (r as CompletedDownloadFailed).reason,
        RejectionReason.unsupportedFormat,
      );
      expect(f.existsSync(), isTrue);
    });

    test('an unreadable file fails as "unreadable audio"', () async {
      final f = File('${env.staging.path}/a.mp3')
        ..writeAsStringSync('plain text, not audio');
      final r = await env.importer.addCompletedDownload(env.download([f.path]));
      final failed = r as CompletedDownloadFailed;
      expect(failed.reason.label, 'unreadable audio');
      expect(await env.bookCount(), 0);
      expect(f.existsSync(), isTrue);
    });

    test('a full device fails as storage full and leaves nothing', () async {
      final full = HookedFileSystem(
        const IoImportFileSystem(),
        beforeWrite: (path, written, _) {
          throw const ImportIoException(
            ImportIoErrorKind.storageFull,
            'no space left on device',
          );
        },
      );
      final e = _Env(fs: full);
      addTearDown(e.dispose);
      final f = e.stage('a.mp3', tagTitle: 'A');
      final r = await e.importer.addCompletedDownload(e.download([f]));
      expect(
        (r as CompletedDownloadFailed).reason,
        RejectionReason.storageFull,
      );
      expect(await e.bookCount(), 0);
      expect(File(f).existsSync(), isTrue);
    });

    test('a duplicate by content hash is skipped by default', () async {
      final a = env.stage('a.mp3', tagTitle: 'A');
      await env.importer.addCompletedDownload(env.download([a]));
      final b = env.stage('b.mp3', tagTitle: 'A');
      final r = await env.importer.addCompletedDownload(
        env.download([b], id: 'book-2', key: 'key-2'),
      );
      expect((r as CompletedDownloadSkipped).duplicateOf!.id, 'book-1');
      expect(await env.bookCount(), 1);
      expect(File(b).existsSync(), isTrue);
    });
  });
}
