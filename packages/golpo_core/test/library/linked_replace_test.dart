@TestOn('mac-os || linux')
library;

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

Uint8List _bytes() => File(
  '${findRepoRoot().path}/packages/golpo_core/test/fixtures/audio/tagged.mp3',
).readAsBytesSync();

String _uri(String name) => 'content://docs/document/$name';

AudioMetadata _meta() => AudioMetadata(
  format: AudioFormat.mp3,
  duration: const Duration(seconds: 30),
);

void main() {
  late Directory tmp;
  late String root;
  late LibraryDatabase db;
  late DriftLibraryRepository repo;
  late FakeDocumentAccess fake;
  late FakeLinkedDocumentReader reader;

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    tmp = Directory.systemTemp.createTempSync('golpo_replace_');
    root = tmp.resolveSymbolicLinksSync();
    Directory('$root/storage').createSync();
    Directory('$root/src').createSync();
    db = LibraryDatabase(NativeDatabase.memory());
    repo = DriftLibraryRepository(db);
    fake = FakeDocumentAccess();
    reader = FakeLinkedDocumentReader(access: fake);
  });
  tearDown(() async {
    await db.close();
    tmp.deleteSync(recursive: true);
  });

  ImportPipeline pipeline([DuplicateChoice? choice]) => ImportPipeline(
    repository: repo,
    metadataReader: FakeMetadataReader({
      'story.mp3': _meta(),
      'story-copy.mp3': _meta(),
      'remote.mp3': _meta(),
    }, true),
    storageRoot: FixedStorageRoot('$root/storage'),
    fileSystem: const IoImportFileSystem(),
    copyEngine: const InProcessCopyEngine(IoImportFileSystem()),
    progressInterval: Duration.zero,
    documentAccess: fake,
    linkedReader: reader,
    duplicateResolver: choice == null ? null : FixedDuplicateResolver(choice),
  );

  LinkedSource pick(String name, {bool seekable = true}) {
    final bytes = _bytes();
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
    reader.bytes[uri] = bytes;
    reader.metadata[uri] = _meta();
    return LinkedSource(documentUri: uri, displayName: name, grantUri: uri);
  }

  Future<String> importLinked(String name) async {
    final out = await pipeline().import(
      ImportRequest(linkedSources: [pick(name)]),
    );
    return (out as ImportSucceeded).bookId;
  }

  Future<String> importCopied(String name) async {
    final path = '$root/src/$name';
    File(path).writeAsBytesSync(_bytes());
    final out = await pipeline().import(ImportRequest(sourcePaths: [path]));
    return (out as ImportSucceeded).bookId;
  }

  Future<Set<String>> grants() async => {
    for (final g in await fake.persistedGrants()) g.uri,
  };

  List<String> stored() => [
    for (final e in Directory('$root/storage').listSync(recursive: true))
      if (e is File) e.path.substring('$root/storage/'.length),
  ];

  ImportReplaced replaced(ImportOutcome o) {
    if (o is ImportFailed) {
      fail(o.failures.map((f) => '${f.kind}: ${f.message}').join('; '));
    }
    return o as ImportReplaced;
  }

  Future<ImportReplaced> replace(LinkedSource source) async => replaced(
    await pipeline(DuplicateChoice.replace)
        .import(ImportRequest(linkedSources: [source])),
  );

  test('linked replaces linked: the old grant goes, the old document '
      'stays', () async {
    final id = await importLinked('story.mp3');
    final out = await replace(pick('story-copy.mp3'));
    expect(out.book.id, id);
    final details = (await repo.getBook(id))!;
    expect(details.files.single.link?.documentUri, _uri('story-copy.mp3'));
    expect(await grants(), {_uri('story-copy.mp3')});
    expect(fake.hasDocument(_uri('story.mp3')), isTrue);
    expect(fake.openHandles, isEmpty);
  });

  test('linked replaces copied: the old copy leaves Books/', () async {
    final id = await importCopied('story.mp3');
    expect(stored().where((f) => f.endsWith('story.mp3')), hasLength(1));
    final out = await replace(pick('story-copy.mp3'));
    expect(out.book.id, id);
    final details = (await repo.getBook(id))!;
    expect(details.files.single.link?.documentUri, _uri('story-copy.mp3'));
    expect(stored(), isEmpty);
    expect(await grants(), {_uri('story-copy.mp3')});
  });

  test('copied replaces linked: the old grant is released, the user file '
      'is untouched', () async {
    final id = await importLinked('story.mp3');
    final path = '$root/src/story-copy.mp3';
    File(path).writeAsBytesSync(_bytes());
    final out = replaced(
      await pipeline(DuplicateChoice.replace)
          .import(ImportRequest(sourcePaths: [path])),
    );
    expect(out.book.id, id);
    final details = (await repo.getBook(id))!;
    expect(details.files.single.link, isNull);
    expect(stored().map((f) => f.split('/').last), ['story-copy.mp3']);
    expect(await grants(), isEmpty);
    expect(fake.hasDocument(_uri('story.mp3')), isTrue);
  });

  test('copied replaces copied keeps working', () async {
    final id = await importCopied('story.mp3');
    final path = '$root/src/story-copy.mp3';
    File(path).writeAsBytesSync(_bytes());
    final out = replaced(
      await pipeline(DuplicateChoice.replace)
          .import(ImportRequest(sourcePaths: [path])),
    );
    expect(out.book.id, id);
    expect(stored().map((f) => f.split('/').last), ['story-copy.mp3']);
  });

  test('a document that cannot be read in place replaces a linked book as '
      'a copy', () async {
    final id = await importLinked('story.mp3');
    final out = await replace(pick('remote.mp3', seekable: false));
    expect(out.book.id, id);
    final details = (await repo.getBook(id))!;
    expect(details.files.single.link, isNull);
    expect(stored().map((f) => f.split('/').last), ['remote.mp3']);
    expect(stored().single.startsWith('Books/$id/'), isTrue);
    expect(await grants(), isEmpty);
    expect(fake.hasDocument(_uri('story.mp3')), isTrue);
    expect(fake.openStreams, 0);
  });

  test('skip releases the grant just taken and keeps the old one', () async {
    await importLinked('story.mp3');
    final out = await pipeline(DuplicateChoice.skip)
        .import(ImportRequest(linkedSources: [pick('story-copy.mp3')]));
    expect(out, isA<ImportSkipped>());
    expect(await grants(), {_uri('story.mp3')});
  });
}
