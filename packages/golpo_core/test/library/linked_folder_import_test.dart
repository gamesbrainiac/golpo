@TestOn('mac-os || linux')
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library/testing.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:image/image.dart' as img;
import 'package:test/test.dart';

import '../bdd/runner.dart' show findRepoRoot;
import '../support/fake_metadata_reader.dart';

const _tree = 'content://docs/tree/MyBook';

void main() {
  late Directory tmp;
  late LibraryDatabase db;
  late DriftLibraryRepository repo;
  late FakeDocumentAccess access;
  late FakeLinkedDocumentReader reader;
  late Uint8List mp3;

  FolderImporter importer({
    FolderImportLimits limits = const FolderImportLimits(),
  }) => FolderImporter(
    limits: limits,
    pipeline: ImportPipeline(
      repository: repo,
      metadataReader: FakeMetadataReader(),
      storageRoot: FixedStorageRoot(tmp.resolveSymbolicLinksSync()),
      fileSystem: const IoImportFileSystem(),
      copyEngine: const InProcessCopyEngine(IoImportFileSystem()),
      progressInterval: Duration.zero,
      documentAccess: access,
      linkedReader: reader,
    ),
    repository: repo,
    documentAccess: access,
  );

  void add(String relative, {Uint8List? bytes, String? tree}) {
    final uri = '${tree ?? _tree}/document/${Uri.encodeComponent(relative)}';
    final name = relative.split('/').last;
    final isAudio = AudioFormat.fromExtension(name) != null;
    final data = bytes ?? (isAudio ? mp3 : Uint8List(4));
    access.addDocument(
      uri,
      displayName: name,
      sizeBytes: data.length,
      parentTree: tree ?? _tree,
      relativePath: relative,
    );
    reader.bytes[uri] = data;
    if (isAudio) {
      reader.metadata[uri] = AudioMetadata(
        format: AudioFormat.mp3,
        duration: const Duration(minutes: 1),
      );
    }
  }

  void addDir(String relative) {
    final uri = '$_tree/document/${Uri.encodeComponent(relative)}';
    access.addDocument(
      uri,
      displayName: relative.split('/').last,
      parentTree: _tree,
      relativePath: relative,
      mimeType: 'vnd.android.document/directory',
    );
  }

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    tmp = Directory.systemTemp.createTempSync('golpo_linkfolder_');
    db = LibraryDatabase(NativeDatabase.memory());
    repo = DriftLibraryRepository(db);
    access = FakeDocumentAccess()
      ..addTree(_tree)
      ..seedGrant(_tree);
    reader = FakeLinkedDocumentReader(access: access);
    mp3 = File(
      '${findRepoRoot().path}/packages/golpo_core/test/fixtures/audio/'
      'tagged.mp3',
    ).readAsBytesSync();
  });
  tearDown(() async {
    await db.close();
    tmp.deleteSync(recursive: true);
  });

  Future<Set<String>> grants() async => {
    for (final g in await access.persistedGrants()) g.uri,
  };

  test('disc folders merge into one linked book with display paths', () async {
    addDir('Disc 1');
    addDir('Disc 2');
    add('Disc 1/01.mp3');
    add('Disc 1/02.mp3');
    add('Disc 2/01.mp3');
    final result = await importer().importLinkedFolder(
      _tree,
      displayName: 'My Book',
    );
    expect(result.summary.imported, hasLength(1));
    final details = (await repo.getBook(
      result.summary.imported.single.bookId,
    ))!;
    expect(details.book.title, 'My Book');
    expect(
      [for (final f in details.files) f.relativePath],
      ['Disc 1/01.mp3', 'Disc 1/02.mp3', 'Disc 2/01.mp3'],
    );
    expect({for (final f in details.files) f.link?.grantUri}, {_tree});
    expect(await grants(), {_tree});
    expect(access.openHandles, isEmpty);
  });

  test('the cover image is read through the descriptor reader', () async {
    add('01.mp3');
    add(
      'Cover.png',
      bytes: img.encodePng(
        img.Image(width: 40, height: 40)..clear(img.ColorRgb8(10, 120, 200)),
      ),
    );
    final result = await importer().importLinkedFolder(
      _tree,
      displayName: 'My Book',
    );
    final details = (await repo.getBook(
      result.summary.imported.single.bookId,
    ))!;
    expect(details.book.coverPath, isNotNull);
    expect(access.openHandles, isEmpty);
  });

  test('a linked folder over the limits is rejected as too large', () async {
    for (var i = 0; i < 6; i++) {
      add('$i.mp3');
    }
    final result = await importer(
      limits: const FolderImportLimits(maxEntries: 5),
    ).importLinkedFolder(_tree, displayName: 'My Book');
    expect(result.scanError?.kind, FolderScanErrorKind.tooManyEntries);
    expect(
      result.summary.rejected.single.reason,
      RejectionReason.folderTooLarge,
    );
    expect(await repo.listChildren(null), isEmpty);
    expect(await grants(), isEmpty);
  });

  test('a folder with no audio releases the tree grant', () async {
    add('notes.txt');
    final result = await importer().importLinkedFolder(
      _tree,
      displayName: 'My Book',
    );
    expect(result.noAudioFound, isTrue);
    expect(await grants(), isEmpty);
  });

  test('a cancelled folder import releases the tree grant', () async {
    add('01.mp3');
    final token = ImportCancelToken()..cancel();
    final result = await importer().importLinkedFolder(
      _tree,
      displayName: 'My Book',
      cancelToken: token,
    );
    expect(result.summary.imported, isEmpty);
    expect(await grants(), isEmpty);
  });

  test('a tree a book refers to is kept when a later import finds no audio, '
      'and a scan failure releases the grant', () async {
    add('01.mp3');
    await importer().importLinkedFolder(_tree, displayName: 'My Book');
    await importer().importLinkedFolder(_tree, displayName: 'My Book');
    expect(await grants(), {_tree});

    const missing = 'content://docs/tree/Gone';
    access.seedGrant(missing);
    final result = await importer().importLinkedFolder(
      missing,
      displayName: 'Gone',
    );
    expect(result.scanError, isNotNull);
    expect(await grants(), {_tree});
  });
}
