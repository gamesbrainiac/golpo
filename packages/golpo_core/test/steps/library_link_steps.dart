/// Failing step definitions for the link-in-place scenarios (owner decision
/// of 2026-12-15, add-library design L1 to L11) across `library-import`,
/// `library-organization` and `library-persistence`. Each step throws until
/// the task named by the scenario's `@wip` tag implements it.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Variable;
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library/testing.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import '../bdd/runner.dart' show findRepoRoot;
import '../support/fake_metadata_reader.dart';
import '../support/sparse_linked_fixture.dart';
import 'library_link_import_steps.dart' show LinkWorld, linkedDocumentUri;
import 'library_repository_world.dart';
import 'registry.dart';

void _pending(StepRegistry registry, String pattern) {
  registry.define(pattern, (ctx, args) {
    throw UnimplementedError(pattern);
  });
}

const _docsKey = 'linkPlayback.documents';
const _idsKey = 'linkPlayback.ids';
const _openKey = 'linkPlayback.opened';
const _causeKey = 'linkPlayback.cause';

/// A disk with no copied files: the book's parts are all linked.
final class _NothingOnDisk implements FileExistenceChecker {
  const _NothingOnDisk();

  @override
  Future<ExistenceReport?> check(
    List<String> paths, {
    ImportCancelToken? cancelToken,
  }) async => ExistenceReport(missing: paths.toSet(), workerName: null);
}

Future<LibraryBook> _createLinkedBook(ScenarioContext ctx, String name) async {
  final uri = _documentUri(name);
  _documents(ctx)
    ..addDocument(uri, displayName: name, sizeBytes: 1000)
    ..seedGrant(uri);
  final book = await LibraryWorld.of(ctx).repo.createBook(
    NewBook(
      title: name.split('.').first,
      contentHash: 'test-hash-of-$name',
      files: [
        NewBookFile(
          relativePath: name,
          sizeBytes: 1000,
          durationMs: 3600000,
          link: LinkedLocation(
            documentUri: uri,
            grantUri: uri,
            displayName: name,
            modifiedAt: DateTime.utc(2026, 1, 1),
          ),
        ),
      ],
    ),
  );
  ((ctx.state[_idsKey] ??= <String, String>{})
          as Map<String, String>)[book.title] =
      book.id;
  return book;
}

FakeDocumentAccess _documents(ScenarioContext ctx) =>
    (ctx.state[_docsKey] ??= FakeDocumentAccess()) as FakeDocumentAccess;

String _documentUri(String name) => 'content://docs.test/document/$name';

/// State of the "Replace a linked book" scenario, kept in the context under
/// [linkReplaceKey]; the shared "access ... is released" and "document ...
/// still exists" steps of the delete scenarios read [grantsAfter] and
/// [documentsAfter] from it.
const linkReplaceKey = 'linkReplace';

/// The URI of the document [name] in the replace scenario.
String linkReplaceUri(String name) => _documentUri(name);

final class LinkReplaceState {
  LinkReplaceState(this.storage, this.reader, this.oldBookId, this.incoming);

  final Directory storage;
  final FakeLinkedDocumentReader reader;
  final String oldBookId;
  final LinkedSource incoming;
  String? oldParentId;
  ImportOutcome? outcome;
  Set<String> grantsAfter = {};
  Set<String> documentsAfter = {};

  /// Removes the scratch storage directory.
  void dispose() {
    if (storage.existsSync()) storage.deleteSync(recursive: true);
  }
}

LinkReplaceState _replace(ScenarioContext ctx) =>
    ctx.state[linkReplaceKey]! as LinkReplaceState;

Future<void> _pickSameContent(ScenarioContext ctx, String name) async {
  final w = LibraryWorld.of(ctx);
  final docs = _documents(ctx);
  final oldId = (ctx.state[_idsKey]! as Map<String, String>).values.single;
  final details = (await w.repo.getBook(oldId))!;
  final bytes = Uint8List.fromList(
    File(
      '${findRepoRoot().path}/packages/golpo_core/test/fixtures/audio/'
      'tagged.m4b',
    ).readAsBytesSync(),
  );
  final reader = FakeLinkedDocumentReader(access: docs);
  final metadata = AudioMetadata(
    format: AudioFormat.m4b,
    duration: const Duration(hours: 1),
  );
  void add(String uri, String displayName) {
    docs
      ..addDocument(
        uri,
        displayName: displayName,
        sizeBytes: bytes.length,
        lastModifiedMs: 1000,
        mimeType: 'audio/mp4',
        bytes: bytes,
      )
      ..seedGrant(uri);
    reader.bytes[uri] = bytes;
    reader.metadata[uri] = metadata;
  }

  // The book's own document gets real bytes so the two can be compared.
  final old = details.files.single.link!;
  add(old.documentUri, old.displayName);
  // The stored book carries the content hash an import would have given it.
  final opened = await docs.open(old.documentUri);
  final chunks = reader.chunks(old.documentUri, opened);
  final hash = await partialContentHashOf(chunks, opened.sizeBytes);
  await chunks.close();
  await docs.close(opened.handle);
  await w.db.customUpdate(
    'UPDATE items SET content_hash = ? WHERE id = ?',
    variables: [Variable.withString(hash), Variable.withString(oldId)],
    updates: {w.db.items},
  );
  final uri = _documentUri(name);
  add(uri, name);
  ctx.state[linkReplaceKey] = LinkReplaceState(
    Directory.systemTemp.createTempSync('golpo_bdd_replace_'),
    reader,
    oldId,
    LinkedSource(documentUri: uri, displayName: name, grantUri: uri),
  )..oldParentId = details.book.parentId;
}

Future<void> _importAndReplace(ScenarioContext ctx) async {
  final w = LibraryWorld.of(ctx);
  final docs = _documents(ctx);
  final r = _replace(ctx);
  final pipeline = ImportPipeline(
    repository: w.repo,
    metadataReader: FakeMetadataReader(),
    storageRoot: FixedStorageRoot(r.storage.path),
    fileSystem: const IoImportFileSystem(),
    copyEngine: const InProcessCopyEngine(IoImportFileSystem()),
    progressInterval: Duration.zero,
    documentAccess: docs,
    linkedReader: r.reader,
    duplicateResolver: const FixedDuplicateResolver(DuplicateChoice.replace),
  );
  r.outcome = await pipeline.import(ImportRequest(linkedSources: [r.incoming]));
  r.grantsAfter = {for (final g in await docs.persistedGrants()) g.uri};
  r.documentsAfter = {
    for (final uri in [
      _documentUri('story.m4b'),
      _documentUri('story-copy.m4b'),
    ])
      if (docs.hasDocument(uri)) uri,
  };
}

Future<void> _expectLinkedReplace(ScenarioContext ctx, String name) async {
  final w = LibraryWorld.of(ctx);
  final r = _replace(ctx);
  final outcome = r.outcome;
  expect(
    outcome,
    isA<ImportReplaced>(),
    reason: outcome is ImportFailed
        ? [for (final f in outcome.failures) f.message].join('; ')
        : '$outcome',
  );
  final replaced = (outcome! as ImportReplaced).book;
  expect(replaced.id, r.oldBookId, reason: 'the book keeps its id');
  expect(replaced.parentId, r.oldParentId);
  final details = (await w.repo.getBook(r.oldBookId))!;
  expect(details.files.single.link?.documentUri, _documentUri(name));
  expect((await w.store.getProgress(r.oldBookId))!.positionMs, 600000);
}

/// Registers the link-in-place steps (the playback ones are real, LIB-223;
/// the rest pending).
void registerLibraryLinkSteps(StepRegistry registry) {
  registry
    ..define('the library holds a book linked to the document {string}', (
      ctx,
      args,
    ) async {
      await _createLinkedBook(ctx, args[0]! as String);
    })
    ..define(
      'the library holds a book linked to the document {string} at 10:00',
      (ctx, args) async {
        final book = await _createLinkedBook(ctx, args[0]! as String);
        final store = LibraryWorld.of(ctx).store;
        await store.setPosition(book.id, 600000);
        await store.flush();
      },
    )
    ..define(
      'the picker returns the linked document {string} with the same content',
      (ctx, args) => _pickSameContent(ctx, args[0]! as String),
    )
    ..define(
      'the linked documents are imported and the user chooses replace',
      (ctx, args) => _importAndReplace(ctx),
    )
    ..define(
      'the book links the document {string} at 10:00 in the same folder',
      (ctx, args) => _expectLinkedReplace(ctx, args[0]! as String),
    )
    ..define('the document {string} is moved or deleted outside Golpo', (
      ctx,
      args,
    ) {
      _documents(ctx).removeDocument(_documentUri(args[0]! as String));
      ctx.state[_causeKey] = 'gone';
    })
    ..define('the book {string} is flagged missing', (ctx, args) async {
      final w = LibraryWorld.of(ctx);
      final id = (ctx.state[_idsKey]! as Map<String, String>)[args[0]]!;
      final availability = LibraryAvailability(
        w.repo,
        const StorageResolver(FixedStorageRoot('/golpo-root-not-used')),
        scanChecker: const _NothingOnDisk(),
        documents: _documents(ctx),
        statBatch: 1,
      );
      try {
        expect(await availability.scanAll(), ScanOutcome.completed);
        final found = availability.availabilityOf(id);
        expect(found?.status, AvailabilityStatus.missing);
        // The screen reader text names which: removed access or a gone file.
        expect(found!.accessRemoved, ctx.state[_causeKey] == 'revoked');
      } finally {
        await availability.dispose();
      }
    })
    ..define('the book {string} keeps its position 10:00', (ctx, args) async {
      final w = LibraryWorld.of(ctx);
      final id = (ctx.state[_idsKey]! as Map<String, String>)[args[0]]!;
      try {
        expect((await w.store.getProgress(id))!.positionMs, 600000);
      } finally {
        await w.dispose();
      }
    })
    ..define("Golpo's access to the document {string} is removed", (ctx, args) {
      _documents(ctx).revoke(_documentUri(args[0]! as String));
      ctx.state[_causeKey] = 'revoked';
    })
    ..define('the book {string} is opened for playback', (ctx, args) async {
      final w = LibraryWorld.of(ctx);
      final id = (ctx.state[_idsKey]! as Map<String, String>)[args[0]]!;
      final source = LibraryBookSource(
        w.repo,
        const StorageResolver(FixedStorageRoot('/golpo-root-not-used')),
        documents: _documents(ctx),
      );
      try {
        ctx.state[_openKey] = await source.open(id);
      } on BookSourceException catch (e) {
        ctx.state[_openKey] = e;
      }
    })
    ..define('the player receives the document reference of {string}', (
      ctx,
      args,
    ) async {
      try {
        final opened = ctx.state[_openKey];
        expect(opened, isA<PlayableBook>(), reason: 'opening failed: $opened');
        expect((opened! as PlayableBook).files.map((f) => f.location), [
          _documentUri(args[0]! as String),
        ]);
      } finally {
        await LibraryWorld.of(ctx).dispose();
      }
    })
    ..define('the opening fails as missing files', (ctx, args) async {
      try {
        final opened = ctx.state[_openKey];
        expect(opened, isA<BookSourceException>());
        expect(
          (opened! as BookSourceException).failure,
          BookSourceFailure.missingFiles,
        );
      } finally {
        await LibraryWorld.of(ctx).dispose();
      }
    });

  _registerBoundSteps(registry);

  const patterns = [
    'a 1 GB m4b on the Galaxy Tab S8',
    'the user picks it with {string}',
    'the book is in the library within {int} seconds of the picker closing',
    'Golpo holds as many file grants as the platform keeps, less the reserved headroom',
    'the summary suggests adding the folder of {string} instead',
    'every earlier linked book still has access to its file',
    'the library holds the copied book {string} of {int} bytes and the linked book {string} of {int} bytes',
    '{string} is listed as stored in your files',
    'the space Golpo uses is shown as {string}',
    'a backup holds a book linked to the document {string}',
    'Golpo holds access to the document {string} with the same size and content',
    'the user imports the backup',
    'the book {string} is linked to the document {string} again',
    'Golpo holds no access to the document {string}',
    'the book {string} is restored as {string} with progress kept',
  ];
  for (final pattern in patterns) {
    _pending(registry, pattern);
  }
}

const _boundKey = 'linkBound';

/// State of the "reads only what it needs" scenario.
final class _Bound {
  _Bound(this.sys, this.expected, this.fixture);

  final CountingFdSyscalls sys;
  final AudioMetadata expected;
  final File fixture;
}

/// The 1 GB linked-import bound (design L10, task 2.29): a sparse file read
/// through the real fd reader with every `pread` counted.
void _registerBoundSteps(StepRegistry registry) {
  registry
    ..define(
      'the picker returns a linked 1 GB m4b with title, author, cover and '
      'chapters',
      (ctx, args) async {
        final source =
            '${findRepoRoot().path}/packages/golpo_core/test/fixtures/audio/'
            'chapters.m4b';
        final tmp = Directory.systemTemp.createTempSync('golpo_sparse_');
        addTearDown(() => tmp.deleteSync(recursive: true));
        final file = File('${tmp.path}/story.m4b');
        writeSparseM4b(source, file.path);
        final expected = await const TagMetadataReader().read(source);
        expect(expected.cover, isNotNull);
        expect(expected.chapters, isNotEmpty);
        expect(expected.author, isNotNull);
        final sys = CountingFdSyscalls();
        final w = LinkWorld.of(ctx);
        final uri = linkedDocumentUri('story.m4b');
        w
          ..accessOverride = FileDocumentAccess(uri, file.path)
          // In-process, so the counter sees every read.
          ..readerOverride = FdLinkedDocumentReader(
            metadataInIsolate: false,
            syscalls: sys,
          );
        w.picked.add(
          LinkedSource(
            documentUri: uri,
            displayName: 'story.m4b',
            grantUri: uri,
            sizeBytes: sparseFixtureBytes,
          ),
        );
        ctx.state[_boundKey] = _Bound(sys, expected, file);
      },
    )
    ..define(
      "the book's title, author, cover, chapters and content hash are stored",
      (ctx, args) async {
        final w = LinkWorld.of(ctx);
        final bound = ctx.state[_boundKey]! as _Bound;
        expect(w.import.summary!.imported, hasLength(1));
        final expected = bound.expected;
        final details = await w.book(expected.title!);
        expect(details.book.isLinked, isTrue);
        expect((w.accessOverride! as FileDocumentAccess).openFds, isEmpty);
        expect(details.book.author, expected.author);
        expect(details.book.contentHash, startsWith('v1:'));
        expect(details.chapters, hasLength(expected.chapters.length));
        final cover = details.book.coverPath;
        expect(cover, isNotNull);
        expect(File('${w.import.diskRoot}/$cover').existsSync(), isTrue);
        expect(details.files.single.sizeBytes, sparseFixtureBytes);
        // Nothing but the cover (and the database) was written; no audio.
        expect(w.audioInStorage(), isEmpty);
        expect(w.import.booksTree().where((p) => p.endsWith('.m4b')), isEmpty);
        expect(bytesUnder(w.import.diskRoot), lessThan(2 * 1024 * 1024));
      },
    )
    ..define('less than {int} MB of the document is read', (ctx, args) {
      final sys = (ctx.state[_boundKey]! as _Bound).sys;
      final limit = (args[0]! as int) * 1024 * 1024;
      stdout.writeln(
        'linked import read ${sys.bytesRead} bytes in ${sys.calls} preads',
      );
      expect(sys.calls, greaterThan(0), reason: 'the reads were counted');
      expect(sys.bytesRead, lessThan(limit));
    });
}
