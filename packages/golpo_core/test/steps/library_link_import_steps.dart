/// Real step definitions for linked imports (LIB-221, add-library design
/// L1 to L4): picked documents are validated, hashed and read through
/// descriptors, persisted with their link and never copied; grants of
/// documents that do not become books are released.
///
/// The documents live in a [FakeDocumentAccess] (the system's grants and
/// documents) and their bytes and metadata in a [FakeLinkedDocumentReader];
/// the library and its storage root are real (drift on disk, a temp
/// directory), so "nothing is written" is checked on the real file system.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library/testing.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import '../bdd/runner.dart' show findRepoRoot;
import '../support/fake_metadata_reader.dart';
import 'library_import_pipeline_steps.dart';
import 'registry.dart';

/// The URI a picked document named [name] gets.
String linkedDocumentUri(String name) =>
    'content://com.android.externalstorage.documents/document/'
    'primary%3AAudiobooks%2F${Uri.encodeComponent(name)}';

/// Linked-import state of one scenario, on top of its [ImportWorld].
final class LinkWorld {
  LinkWorld._(this.import);

  /// The world of [ctx], created on first use.
  static LinkWorld of(ScenarioContext ctx) =>
      (ctx.state['linkWorld'] ??= LinkWorld._(ImportWorld.of(ctx)))
          as LinkWorld;

  /// The world of [ctx] when a linked step created one, else null; shared
  /// import steps use it to check the linked variant of a scenario.
  static LinkWorld? maybeOf(ScenarioContext ctx) =>
      ctx.state['linkWorld'] as LinkWorld?;

  final ImportWorld import;

  /// The system: documents and persisted grants.
  final FakeDocumentAccess access = FakeDocumentAccess();

  /// Bytes and metadata of the documents.
  late final FakeLinkedDocumentReader reader = FakeLinkedDocumentReader(
    access: access,
  );

  /// The reader the pipeline uses (a pausing wrapper, when a step sets one).
  LinkedDocumentReader? readerOverride;

  /// What the picker returned, in order.
  final List<LinkedSource> picked = [];

  /// Whether a running batch was set up by "a batch of N linked documents".
  bool batchRunning = false;

  /// Adds a picked document named [name] with the fixture's bytes, a
  /// persisted grant (as the picker takes one) and metadata whose title is
  /// [title] (none: the book is named after the file).
  void pick(String name, {String? title}) {
    final uri = linkedDocumentUri(name);
    final format = AudioFormat.fromExtension(name)!;
    final fixture = format == AudioFormat.mp3 ? 'tagged.mp3' : 'tagged.m4b';
    final bytes = File(
      '${findRepoRoot().path}/packages/golpo_core/test/fixtures/audio/'
      '$fixture',
    ).readAsBytesSync();
    access
      ..addDocument(
        uri,
        displayName: name,
        sizeBytes: bytes.length,
        lastModifiedMs: DateTime.utc(2026, 12, 1).millisecondsSinceEpoch,
        mimeType: format == AudioFormat.mp3 ? 'audio/mpeg' : 'audio/mp4',
      )
      ..seedGrant(uri);
    reader.bytes[uri] = Uint8List.fromList(bytes);
    reader.metadata[uri] = AudioMetadata(
      format: format,
      duration: const Duration(minutes: 1),
      title: title,
    );
    picked.add(
      LinkedSource(
        documentUri: uri,
        displayName: name,
        grantUri: uri,
        sizeBytes: bytes.length,
      ),
    );
  }

  /// Metadata of documents copied into storage, by file name (a copy is read
  /// like any copied file).
  final Map<String, Object> copiedMetadata = {};

  /// Adds a picked document named [name] that cannot be read in place (a
  /// cloud provider's pipe): only its stream works.
  void pickCloud(String name) {
    final uri = linkedDocumentUri(name);
    final format = AudioFormat.fromExtension(name)!;
    final bytes = File(
      '${findRepoRoot().path}/packages/golpo_core/test/fixtures/audio/'
      '${format == AudioFormat.mp3 ? 'tagged.mp3' : 'tagged.m4b'}',
    ).readAsBytesSync();
    access
      ..addDocument(
        uri,
        displayName: name,
        sizeBytes: bytes.length,
        mimeType: format == AudioFormat.mp3 ? 'audio/mpeg' : 'audio/mp4',
        seekable: false,
        bytes: Uint8List.fromList(bytes),
      )
      ..seedGrant(uri);
    copiedMetadata[name] = AudioMetadata(
      format: format,
      duration: const Duration(minutes: 1),
    );
    picked.add(
      LinkedSource(
        documentUri: uri,
        displayName: name,
        grantUri: uri,
        sizeBytes: bytes.length,
      ),
    );
  }

  /// A real-descriptor access that replaces [access] (the 1 GB sparse
  /// fixture), when a step sets one.
  DocumentAccess? accessOverride;

  /// The pipeline the app builds for linked imports.
  ImportPipeline pipeline() => ImportPipeline(
    repository: import.library.repo,
    metadataReader: FakeMetadataReader(copiedMetadata, true),
    storageRoot: FixedStorageRoot(import.diskRoot),
    fileSystem: const IoImportFileSystem(),
    copyEngine: const InProcessCopyEngine(IoImportFileSystem()),
    progressInterval: Duration.zero,
    documentAccess: accessOverride ?? access,
    linkedReader: readerOverride ?? reader,
  );

  /// The platform's grant limit and the headroom kept below it, when a step
  /// sets them (the app builds its batch the same way, design L2).
  int? grantLimit;
  int grantHeadroom = 16;

  /// Imports every picked document as its own book (one book per picked
  /// file, as "Add books" does).
  Future<ImportSummary> importPicked() async => import.summary =
      await ImportBatch(
        pipeline(),
        grantLimit: grantLimit,
        headroom: grantHeadroom,
      ).run([
        for (final s in picked) ImportRequest(linkedSources: [s]),
      ], cancelToken: import.token);

  /// Granted URIs right now.
  Future<Set<String>> grants() async => {
    for (final g in await access.persistedGrants()) g.uri,
  };

  /// Every audio file under the storage root.
  List<String> audioInStorage() {
    final root = Directory(import.diskRoot);
    if (!root.existsSync()) return const [];
    return [
      for (final e in root.listSync(recursive: true))
        if (e is File && AudioFormat.fromExtension(e.path) != null) e.path,
    ];
  }

  /// The one book titled [title] with its files.
  Future<BookDetails> book(String title) async {
    final books = [
      for (final i in await import.library.repo.listChildren(null))
        if (i is LibraryBook && i.title == title) i,
    ];
    expect(books, hasLength(1), reason: 'one book titled "$title"');
    return (await import.library.repo.getBook(books.single.id))!;
  }

  // ---- the shared cancel steps, linked variant ----------------------------

  /// "the user cancels during the third file".
  Future<void> cancelDuringThird(ScenarioContext ctx) async {
    await (ctx['reachedThird']! as Completer<void>).future;
    expect(
      access.openHandles,
      hasLength(1),
      reason: 'the third document is open and being read',
    );
    import.token.cancel();
    (ctx['release']! as Completer<void>).complete();
    await import.batch;
    expect(access.openHandles, isEmpty, reason: 'every handle is closed');
  }

  /// "the remaining files are not imported".
  Future<void> expectRemainingNotImported() async {
    final summary = import.summary!;
    expect(summary.cancelled, isTrue);
    expect(summary.imported, hasLength(2));
    expect(summary.notAttempted, ['Book 3.mp3', 'Book 4.mp3', 'Book 5.mp3']);
    for (final later in picked.skip(3)) {
      expect(reader.bytesRead, isNot(contains(later.documentUri)));
    }
    final titles = [
      for (final item in await import.library.repo.listChildren(null))
        item.title,
    ];
    expect(titles, isNot(contains('Book 3')));
    expect(titles, isNot(contains('Book 4')));
    expect(titles, isNot(contains('Book 5')));
  }

  /// "the first {int} books remain".
  Future<void> expectFirstBooksRemain(int n) async {
    final items = await import.library.repo.listChildren(null);
    expect(
      [for (final i in items) i.title],
      [for (var i = 1; i <= n; i++) 'Book $i'],
    );
    for (var i = 0; i < items.length; i++) {
      final details = (await import.library.repo.getBook(items[i].id))!;
      expect(details.book.isLinked, isTrue);
      expect(details.files.single.link?.documentUri, picked[i].documentUri);
    }
    expect(
      await grants(),
      containsAll([for (final s in picked.take(n)) s.grantUri]),
    );
    expect(audioInStorage(), isEmpty);
  }
}

/// Blocks the metadata read of the third document until released.
final class _PausingReader implements LinkedDocumentReader {
  _PausingReader(this._inner, this._third, this._reached, this._release);

  final LinkedDocumentReader _inner;
  final String _third;
  final Completer<void> _reached;
  final Completer<void> _release;

  @override
  ChunkReader chunks(String uri, OpenedDocument document) =>
      _inner.chunks(uri, document);

  @override
  Future<AudioMetadata> readMetadata(
    String uri,
    OpenedDocument document,
    AudioFormat format,
  ) async {
    if (uri == _third && !_reached.isCompleted) {
      _reached.complete();
      await _release.future;
    }
    return _inner.readMetadata(uri, document, format);
  }
}

/// Registers the linked-import steps.
void registerLibraryLinkImportSteps(StepRegistry registry) {
  registry.define('the picker returns the linked document {string}', (
    ctx,
    args,
  ) {
    LinkWorld.of(ctx).pick(args[0]! as String);
  });

  // The fake keeps 8 grants (design L2 test); 2 of them are headroom, so the
  // budget is 6, and the library already holds 6 linked books.
  registry.define(
    'Golpo holds as many file grants as the platform keeps, less the reserved '
    'headroom',
    (ctx, args) async {
      final w = LinkWorld.of(ctx);
      w.access.grantLimit = 8;
      w
        ..grantLimit = await w.access.platformGrantLimit()
        ..grantHeadroom = 2;
      for (var i = 1; i <= 6; i++) {
        w.pick('Earlier $i.mp3', title: 'Earlier $i');
      }
      await w.importPicked();
      expect(w.import.summary!.imported, hasLength(6));
      expect(await w.grants(), hasLength(6));
      w.picked.clear();
      w.import.existingBooks = 6;
    },
  );

  registry.define(
    'the summary suggests adding the folder of {string} instead',
    (ctx, args) async {
      final w = LinkWorld.of(ctx);
      final name = args[0]! as String;
      final rejected = w.import.summary!.rejected;
      expect(rejected, hasLength(1));
      expect(rejected.single.fileName, name);
      expect(rejected.single.reason, RejectionReason.grantLimit);
      expect(rejected.single.description, contains('"Folder"'));
      // Not copied either, and the grant just taken is given back.
      expect(w.audioInStorage(), isEmpty);
      expect(await w.grants(), isNot(contains(linkedDocumentUri(name))));
    },
  );

  registry.define('every earlier linked book still has access to its file', (
    ctx,
    args,
  ) async {
    final w = LinkWorld.of(ctx);
    final lib = w.import.library;
    final books = [
      for (final i in await lib.repo.listChildren(null))
        if (i is LibraryBook) i,
    ];
    expect(books, hasLength(6));
    final grants = await w.grants();
    for (final b in books) {
      final link = (await lib.repo.getBook(b.id))!.files.single.link!;
      expect(grants, contains(link.grantUri), reason: b.title);
      final stat = (await w.access.stat([link.documentUri])).single;
      expect(stat.isOk, isTrue, reason: b.title);
    }
  });

  registry.define(
    'the picker returns the cloud document {string} that cannot be read in place',
    (ctx, args) {
      LinkWorld.of(ctx).pickCloud(args[0]! as String);
    },
  );

  registry.define(
    "a book titled {string} is added whose audio is a copy in Golpo's storage",
    (ctx, args) async {
      final w = LinkWorld.of(ctx);
      expect(w.import.summary!.imported, hasLength(1));
      final details = await w.book(args[0]! as String);
      expect(details.book.isLinked, isFalse);
      final file = details.files.single;
      expect(file.link, isNull);
      final copy = File(
        '${w.import.diskRoot}/Books/${details.book.id}/'
        '${file.relativePath}',
      );
      expect(copy.existsSync(), isTrue);
      expect(
        copy.readAsBytesSync(),
        w.access.documentBytes(w.picked.single.documentUri),
      );
      // Read once, straight from the stream; no staging file is left and
      // the grant the picker took is given back.
      expect(w.access.streamed, hasLength(1));
      expect(w.access.openStreams, 0);
      expect(w.access.openHandles, isEmpty);
      expect(await w.grants(), isNot(contains(w.picked.single.grantUri)));
      expect(await w.import.library.repo.referencedGrantUris(), isEmpty);
      expect(w.import.booksTree().where((e) => e.endsWith('.part')), isEmpty);
    },
  );

  registry.define('the summary says {string} was copied', (ctx, args) {
    final w = LinkWorld.of(ctx);
    expect(w.import.summary!.copiedNotes, [
      '"${args[0]! as String}" was copied because it is not stored on this '
          'device',
    ]);
  });

  registry.define('the linked documents are imported', (ctx, args) async {
    final w = LinkWorld.of(ctx);
    expect(w.picked, isNotEmpty, reason: 'a step must pick documents first');
    await w.importPicked();
    expect(w.access.openHandles, isEmpty, reason: 'every handle is closed');
  });

  registry.define(
    'a book titled {string} is added whose file is the document {string}',
    (ctx, args) async {
      final w = LinkWorld.of(ctx);
      final name = args[1]! as String;
      expect(w.import.summary!.imported, hasLength(1));
      final details = await w.book(args[0]! as String);
      expect(details.book.isLinked, isTrue);
      final file = details.files.single;
      expect(file.link?.documentUri, linkedDocumentUri(name));
      expect(file.link?.grantUri, linkedDocumentUri(name));
      expect(file.link?.displayName, name);
      expect(file.relativePath, name);
      expect(file.sizeBytes, w.reader.bytes[linkedDocumentUri(name)]!.length);
      // Hashed through the descriptor, like a copied file would be.
      expect(details.book.contentHash, startsWith('v1:'));
    },
  );

  registry.define("no audio is written to Golpo's storage", (ctx, args) {
    final w = LinkWorld.of(ctx);
    expect(w.audioInStorage(), isEmpty);
    expect(w.import.booksTree(), isEmpty);
  });

  registry.define('the library is reopened', (ctx, args) async {
    await LinkWorld.of(ctx).import.library.relaunch();
  });

  registry.define('Golpo holds read access to the document {string}', (
    ctx,
    args,
  ) async {
    final w = LinkWorld.of(ctx);
    final uri = linkedDocumentUri(args[0]! as String);
    expect(await w.grants(), contains(uri));
    final stat = (await w.access.stat([uri])).single;
    expect(stat.isOk, isTrue);
  });

  registry.define(
    'the book {string} is still linked to the document {string}',
    (ctx, args) async {
      final w = LinkWorld.of(ctx);
      final uri = linkedDocumentUri(args[1]! as String);
      final details = await w.book(args[0]! as String);
      expect(details.book.isLinked, isTrue);
      expect(details.files.single.link?.documentUri, uri);
      final lib = w.import.library;
      expect(await lib.repo.referencedGrantUris(), {uri});
      final recorded = await lib.db.select(lib.db.linkedGrants).get();
      expect([for (final g in recorded) (g.uri, g.kind)], [(uri, 'document')]);
    },
  );

  registry.define('a batch of {int} linked documents is importing', (
    ctx,
    args,
  ) {
    final w = LinkWorld.of(ctx);
    final count = args[0]! as int;
    for (var i = 1; i <= count; i++) {
      w.pick('Book $i.mp3', title: 'Book $i');
    }
    final reachedThird = Completer<void>();
    final release = Completer<void>();
    w
      ..readerOverride = _PausingReader(
        w.reader,
        w.picked[2].documentUri,
        reachedThird,
        release,
      )
      ..batchRunning = true;
    ctx['reachedThird'] = reachedThird;
    ctx['release'] = release;
    w.import.batch = w.importPicked();
  });

  registry.define('the access taken for the cancelled documents is released', (
    ctx,
    args,
  ) async {
    final w = LinkWorld.of(ctx);
    final grants = await w.grants();
    for (final s in w.picked.skip(2)) {
      expect(grants, isNot(contains(s.grantUri)), reason: s.displayName);
    }
    for (final s in w.picked.take(2)) {
      expect(grants, contains(s.grantUri), reason: s.displayName);
    }
    expect(w.access.openHandles, isEmpty);
  });
}
