@TestOn('mac-os || linux')
library;

import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library/testing.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import '../bdd/runner.dart' show findRepoRoot;
import '../support/fake_metadata_reader.dart';

final _audioDir =
    '${findRepoRoot().path}/packages/golpo_core/test/fixtures/audio';

Uint8List _fixture(String name) => File('$_audioDir/$name').readAsBytesSync();

String _uri(String name) => 'content://docs/document/$name';

final class _Env {
  _Env({DocumentAccess? access, LinkedDocumentReader? reader}) {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    tmp = Directory.systemTemp.createTempSync('golpo_link_');
    root = tmp.resolveSymbolicLinksSync();
    db = LibraryDatabase(NativeDatabase.memory());
    repo = DriftLibraryRepository(db);
    this.access = access ?? fake;
    this.reader = reader ?? fakeReader;
  }

  late final Directory tmp;
  late final String root;
  late final LibraryDatabase db;
  late final DriftLibraryRepository repo;
  final FakeDocumentAccess fake = FakeDocumentAccess();
  late final FakeLinkedDocumentReader fakeReader = FakeLinkedDocumentReader(
    access: fake,
  );
  late final DocumentAccess access;
  late final LinkedDocumentReader reader;

  ImportPipeline pipeline({
    DuplicateResolver? resolver,
    MetadataReader? metadataReader,
  }) => ImportPipeline(
    repository: repo,
    metadataReader: metadataReader ?? FakeMetadataReader(),
    storageRoot: FixedStorageRoot(root),
    fileSystem: const IoImportFileSystem(),
    copyEngine: const InProcessCopyEngine(IoImportFileSystem()),
    progressInterval: Duration.zero,
    documentAccess: access,
    linkedReader: reader,
    duplicateResolver: resolver,
  );

  /// A picked document with fixture bytes, a grant and metadata.
  LinkedSource pick(
    String name, {
    String fixture = 'tagged.mp3',
    bool seekable = true,
    Object? metadata,
  }) {
    final bytes = _fixture(fixture);
    final uri = _uri(name);
    fake
      ..addDocument(
        uri,
        displayName: name,
        sizeBytes: bytes.length,
        lastModifiedMs: 1000,
        seekable: seekable,
        bytes: bytes,
      )
      ..seedGrant(uri);
    fakeReader.bytes[uri] = bytes;
    fakeReader.metadata[uri] =
        metadata ??
        AudioMetadata(
          format: AudioFormat.fromExtension(name)!,
          duration: const Duration(seconds: 30),
        );
    return LinkedSource(documentUri: uri, displayName: name, grantUri: uri);
  }

  Future<Set<String>> grants() async => {
    for (final g in await fake.persistedGrants()) g.uri,
  };

  List<String> storageFiles() => [
    for (final e in Directory(root).listSync(recursive: true))
      if (e is File) e.path,
  ];

  Future<void> dispose() async {
    await db.close();
    tmp.deleteSync(recursive: true);
  }
}

void main() {
  late _Env env;
  setUp(() => env = _Env());
  tearDown(() => env.dispose());

  test('a linked document is persisted with its link and nothing is '
      'written', () async {
    final source = env.pick('story.mp3');
    final outcome = await env.pipeline().import(
      ImportRequest(linkedSources: [source]),
    );
    final ok = outcome as ImportSucceeded;
    expect(ok.book.title, 'story');
    expect(ok.book.isLinked, isTrue);
    final file = ok.files.single;
    expect(file.copy.bytes, 0);
    expect(file.link?.modifiedAt.millisecondsSinceEpoch, 1000);
    final details = (await env.repo.getBook(ok.bookId))!;
    expect(details.files.single.link?.documentUri, source.documentUri);
    expect(details.files.single.sizeBytes, _fixture('tagged.mp3').length);
    expect(env.storageFiles(), isEmpty);
    expect(env.fake.openHandles, isEmpty);
    expect(await env.grants(), {source.grantUri});
  });

  test(
    'a failed metadata read releases the grant and closes every handle',
    () async {
      final source = env.pick(
        'bad.mp3',
        metadata: const MetadataReadException(
          MetadataReadErrorKind.corruptFile,
          'broken',
        ),
      );
      final outcome = await env.pipeline().import(
        ImportRequest(linkedSources: [source]),
      );
      expect(
        (outcome as ImportFailed).failures.single.kind,
        ImportFailureKind.metadataUnreadable,
      );
      expect(await env.grants(), isEmpty);
      expect(env.fake.openHandles, isEmpty);
      expect(await env.repo.listChildren(null), isEmpty);
    },
  );

  test('a document that cannot be read in place is copied once from its '
      'stream into a normal book, and its grant released', () async {
    final source = env.pick('remote.mp3', seekable: false);
    final outcome = await env
        .pipeline(
          metadataReader: FakeMetadataReader({
            'remote.mp3': AudioMetadata(
              format: AudioFormat.mp3,
              duration: const Duration(seconds: 30),
            ),
          }, true),
        )
        .import(ImportRequest(linkedSources: [source]));
    final ok = outcome as ImportSucceeded;
    expect(ok.copiedFromDocuments, ['remote.mp3']);
    final details = (await env.repo.getBook(ok.bookId))!;
    expect(details.book.isLinked, isFalse);
    expect(details.files.single.link, isNull);
    expect(env.storageFiles().map((p) => p.split('/').last), ['remote.mp3']);
    expect(
      File(env.storageFiles().single).readAsBytesSync(),
      _fixture('tagged.mp3'),
    );
    expect(env.fake.streamed, [source.documentUri]);
    expect(env.fake.openStreams, 0);
    expect(env.fakeReader.bytesRead, isEmpty);
    expect(await env.grants(), isEmpty);
  });

  test('a shared document is copied once from its stream, never linked, and '
      'neither a grant nor a note is made', () async {
    final picked = env.pick('chapter.m4a', fixture: 'untagged.m4a');
    env.fake
      ..revoke(picked.grantUri)
      ..grantTemporarily(picked.documentUri);
    final source = LinkedSource(
      documentUri: picked.documentUri,
      displayName: picked.displayName,
      grantUri: picked.grantUri,
      copyOnce: true,
    );
    final outcome = await env
        .pipeline(
          metadataReader: FakeMetadataReader({
            'chapter.m4a': AudioMetadata(
              format: AudioFormat.m4a,
              duration: const Duration(seconds: 30),
            ),
          }, true),
        )
        .import(ImportRequest(linkedSources: [source]));
    final ok = outcome as ImportSucceeded;
    expect(ok.copiedFromDocuments, isEmpty);
    final details = (await env.repo.getBook(ok.bookId))!;
    expect(details.book.isLinked, isFalse);
    expect(details.files.single.link, isNull);
    expect(env.storageFiles().map((p) => p.split('/').last), ['chapter.m4a']);
    expect(
      File(env.storageFiles().single).readAsBytesSync(),
      _fixture('untagged.m4a'),
    );
    expect(env.fake.streamed, [source.documentUri]);
    expect(env.fakeReader.bytesRead, isEmpty);
    // The sender's permission is temporary: Golpo persisted none.
    expect(await env.grants(), isEmpty);
  });

  test('the budget refuses the last picks and releases their grants', () async {
    final sources = [for (var i = 1; i <= 5; i++) env.pick('b$i.mp3')];
    // Limit 8, headroom 2: a budget of 6, one tree grant already held.
    env.fake.seedGrant('content://docs/tree/folder');
    final summary =
        await ImportBatch(env.pipeline(), grantLimit: 8, headroom: 2).run([
          for (final s in sources) ImportRequest(linkedSources: [s]),
        ]);
    expect(
      [for (final e in summary.imported) e.title],
      ['b1', 'b2', 'b3', 'b4', 'b5'],
      reason: '${summary.rejected} ${summary.skipped}',
    );
    // 6 held (5 books + tree) is exactly the budget: a sixth file is refused.
    final extra = env.pick('b6.mp3');
    final second = await ImportBatch(env.pipeline(), grantLimit: 8, headroom: 2)
        .run([
          ImportRequest(linkedSources: [extra]),
        ]);
    expect(second.imported, isEmpty);
    expect(second.rejected.single.reason, RejectionReason.grantLimit);
    expect(await env.grants(), isNot(contains(extra.grantUri)));
    expect(
      await env.grants(),
      containsAll([for (final s in sources) s.grantUri]),
    );
    expect(env.storageFiles(), isEmpty);
  });

  test('grantsOverBudget keeps the first picks and never refuses a book '
      'grant', () {
    final over = grantsOverBudget(
      candidates: ['a', 'b', 'c', 'old'],
      held: {'t', 'a', 'b', 'c', 'old'},
      referenced: {'old'},
      limit: 18,
      headroom: 16,
    );
    // Budget 2; the tree and the book's grant hold 2 already, nothing left.
    expect(over, {'a', 'b', 'c'});
    expect(grantBudgetOf(128), 112);
    expect(grantBudgetOf(512), 496);
  });

  test('start-up releases grants no book refers to, and only then', () async {
    final kept = env.pick('kept.mp3');
    await env.pipeline().import(ImportRequest(linkedSources: [kept]));
    env.fake
      ..addDocument(_uri('orphan.mp3'), displayName: 'orphan.mp3')
      ..seedGrant(_uri('orphan.mp3'));
    final pipeline = env.pipeline();
    expect(await pipeline.releaseOrphanGrants(), isTrue);
    expect(await env.grants(), {kept.grantUri});

    env.fake.seedGrant(_uri('taken-by-import.mp3'));
    await pipeline.grantsOverLimit(const [], 512);
    expect(await pipeline.releaseOrphanGrants(), isFalse);
    expect(await env.grants(), contains(_uri('taken-by-import.mp3')));
  });

  test('start-up keeps a grant it was told to keep (watched folder)', () async {
    env.fake
      ..addDocument(_uri('watched'), displayName: 'watched')
      ..seedGrant(_uri('watched'))
      ..addDocument(_uri('orphan.mp3'), displayName: 'orphan.mp3')
      ..seedGrant(_uri('orphan.mp3'));
    expect(
      await env.pipeline().releaseOrphanGrants(keep: {_uri('watched')}),
      isTrue,
    );
    expect(await env.grants(), {_uri('watched')});
  });

  test('a header that does not fit the display name is rejected', () async {
    final source = env.pick('wrong.m4b');
    final outcome = await env.pipeline().import(
      ImportRequest(linkedSources: [source]),
    );
    expect(
      (outcome as ImportFailed).failures.single.kind,
      ImportFailureKind.contentMismatch,
    );
  });

  test('a file that is only in iCloud is not added and not copied, and the '
      'summary says what to do', () async {
    final source = env.pick('cloud.mp3');
    env.fake.addDocument(
      source.documentUri,
      displayName: 'cloud.mp3',
      downloaded: false,
    );
    final summary = await ImportBatch(env.pipeline()).run([
      ImportRequest(linkedSources: [source]),
    ]);
    expect(
      summary.rejected.single.description,
      'cloud.mp3: still in iCloud or another cloud service; '
      'download it in the Files app, then add it again',
    );
    expect(env.fake.streamed, isEmpty);
    expect(env.storageFiles(), isEmpty);
    expect(await env.grants(), isEmpty, reason: 'its access is given back');
  });

  test('a revoked grant fails the file without opening it', () async {
    final source = env.pick('gone.mp3');
    env.fake.revoke(source.grantUri);
    final summary = await ImportBatch(env.pipeline()).run([
      ImportRequest(linkedSources: [source]),
    ]);
    expect(summary.rejected.single.fileName, 'gone.mp3');
  });

  test('mixing paths and linked documents is refused', () async {
    final source = env.pick('a.mp3');
    final outcome = await env.pipeline().import(
      ImportRequest(sourcePaths: ['/x/a.mp3'], linkedSources: [source]),
    );
    expect(
      (outcome as ImportFailed).failures.single.kind,
      ImportFailureKind.invalidRequest,
    );
  });

  test('a duplicate of a linked book is found through descriptors; skip '
      'keeps the grant the existing book uses', () async {
    final source = env.pick('story.mp3');
    final first = await env.pipeline().import(
      ImportRequest(linkedSources: [source]),
    );
    expect(first, isA<ImportSucceeded>());
    final again = await env
        .pipeline(resolver: const FixedDuplicateResolver(DuplicateChoice.skip))
        .import(ImportRequest(linkedSources: [source]));
    expect(again, isA<ImportSkipped>());
    expect(await env.grants(), {source.grantUri});
    expect(env.fake.openHandles, isEmpty);
  });

  test('skipping a different document with the same bytes releases its '
      'grant', () async {
    final a = env.pick('a.mp3');
    await env.pipeline().import(ImportRequest(linkedSources: [a]));
    final b = env.pick('b.mp3');
    final again = await env
        .pipeline(resolver: const FixedDuplicateResolver(DuplicateChoice.skip))
        .import(ImportRequest(linkedSources: [b]));
    expect((again as ImportSkipped).duplicateOf?.title, 'a');
    expect(await env.grants(), {a.grantUri});
  });

  test('a stored linked file that is gone is no duplicate', () async {
    final a = env.pick('a.mp3');
    await env.pipeline().import(ImportRequest(linkedSources: [a]));
    env.fake.removeDocument(a.documentUri);
    final b = env.pick('b.mp3');
    final outcome = await env
        .pipeline(resolver: const FixedDuplicateResolver(DuplicateChoice.skip))
        .import(ImportRequest(linkedSources: [b]));
    expect(outcome, isA<ImportSucceeded>());
  });

  test('a cancelled batch releases the grants of documents never '
      'started', () async {
    final a = env.pick('a.mp3');
    final b = env.pick('b.mp3');
    final token = ImportCancelToken()..cancel();
    final summary = await ImportBatch(env.pipeline()).run([
      ImportRequest(linkedSources: [a]),
      ImportRequest(linkedSources: [b]),
    ], cancelToken: token);
    expect(summary.notAttempted, ['a.mp3', 'b.mp3']);
    expect(await env.grants(), isEmpty);
  });

  group('through real descriptors', () {
    late _FileDocumentAccess files;
    late _Env real;

    setUp(() {
      files = _FileDocumentAccess();
      real = _Env(
        access: files,
        reader: const FdLinkedDocumentReader(metadataInIsolate: true),
      );
    });
    tearDown(() => real.dispose());

    test('metadata, chapters and hash are read with pread, every '
        'descriptor is closed', () async {
      const name = 'chapters.m4b';
      final uri = files.add('$_audioDir/$name');
      final outcome = await real.pipeline().import(
        ImportRequest(
          linkedSources: [
            LinkedSource(documentUri: uri, displayName: name, grantUri: uri),
          ],
        ),
      );
      final ok = outcome as ImportSucceeded;
      final expected = await const TagMetadataReader().read('$_audioDir/$name');
      expect(ok.files.single.metadata, expected);
      expect(
        ok.files.single.contentHash,
        await partialContentHash(
          const IoImportFileSystem(),
          '$_audioDir/$name',
          File('$_audioDir/$name').lengthSync(),
        ),
      );
      expect(files.opened, greaterThan(0));
      expect(files.openFds, isEmpty);
      // Only the cover, which is Golpo's own, is written; no audio.
      expect(
        real.storageFiles().where((p) => AudioFormat.fromExtension(p) != null),
        isEmpty,
      );
    });
  });
}

typedef _OpenC = Int Function(Pointer<Uint8>, Int);
typedef _OpenDart = int Function(Pointer<Uint8>, int);
typedef _CloseC = Int Function(Int);
typedef _CloseDart = int Function(int);

final _libc = DynamicLibrary.process();
final _open = _libc.lookupFunction<_OpenC, _OpenDart>('open');
final _close = _libc.lookupFunction<_CloseC, _CloseDart>('close');

/// A [DocumentAccess] over real files: `open` returns a real descriptor,
/// as the Android channel does.
final class _FileDocumentAccess implements DocumentAccess {
  final Map<String, String> _paths = {};
  final Map<int, int> openFds = {};
  int opened = 0;
  int _next = 1;

  String add(String path) {
    final uri = 'file-doc://${_paths.length}';
    _paths[uri] = path;
    return uri;
  }

  @override
  Future<List<DocumentGrant>> persistedGrants() async => [
    for (final uri in _paths.keys) DocumentGrant(uri),
  ];

  @override
  Future<void> takeGrant(String uri) async {}

  @override
  Future<void> releaseGrant(String uri) async {}

  @override
  Future<List<DocumentStat>> stat(List<String> uris) async => [
    for (final uri in uris)
      DocumentStat.ok(
        uri: uri,
        displayName: _paths[uri]!.split('/').last,
        sizeBytes: File(_paths[uri]!).lengthSync(),
      ),
  ];

  @override
  Future<List<DocumentEntry>> listTree(
    String treeUri, {
    FolderImportLimits limits = const FolderImportLimits(),
  }) => throw UnimplementedError();

  @override
  Future<OpenedDocument> open(String uri) async {
    final path = _paths[uri]!;
    final sys = LibcFdSyscalls.instance;
    final bytes = Uint8List.fromList([...path.codeUnits, 0]);
    final cPath = sys.allocate(bytes.length);
    final int fd;
    try {
      cPath.asTypedList(bytes.length).setAll(0, bytes);
      fd = _open(cPath, 0);
    } finally {
      sys.free(cPath);
    }
    if (fd < 0) throw const DocumentException(DocumentErrorKind.other);
    final handle = _next++;
    openFds[handle] = fd;
    opened++;
    return OpenedDocument(
      handle: handle,
      fd: fd,
      sizeBytes: File(path).lengthSync(),
    );
  }

  @override
  Future<DocumentByteStream> openStream(String uri) =>
      throw UnimplementedError();

  @override
  Future<void> close(int handle) async {
    final fd = openFds.remove(handle);
    if (fd != null) _close(fd);
  }
}
