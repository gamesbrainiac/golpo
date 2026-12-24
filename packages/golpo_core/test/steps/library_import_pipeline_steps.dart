/// Real step definitions for the import pipeline core (LIB-204): cancel,
/// chunked memory-bounded copy and a full device.
///
/// Small files go through the real `dart:io` file system in a temp storage
/// root; "a file of N GB" uses an in-memory file system whose generated
/// files cost no memory, so gigabytes move through the real pipeline and
/// copy loop without touching the disk.
library;

import 'dart:async';
import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import '../bdd/runner.dart' show findRepoRoot;
import '../support/fake_metadata_reader.dart';
import '../support/import_test_file_systems.dart';
import 'library_link_import_steps.dart';
import 'library_repository_world.dart';
import 'registry.dart';

/// Import state of one scenario, on top of its [LibraryWorld].
final class ImportWorld {
  ImportWorld._(this.library) {
    final tmp = Directory.systemTemp.createTempSync('golpo_bdd_import_');
    _tmp = tmp;
    final real = tmp.resolveSymbolicLinksSync();
    diskRoot = '$real/root';
    diskSources = '$real/sources';
    Directory(diskRoot).createSync();
    Directory(diskSources).createSync();
  }

  /// The world of [ctx], created on first use and disposed after the
  /// scenario.
  static ImportWorld of(ScenarioContext ctx) {
    final existing = ctx.state['importWorld'];
    if (existing is ImportWorld) return existing;
    final world = ImportWorld._(LibraryWorld.of(ctx));
    ctx.state['importWorld'] = world;
    addTearDown(world.dispose);
    return world;
  }

  final LibraryWorld library;
  late final Directory _tmp;

  /// Storage root and sources directory on disk.
  late final String diskRoot;
  late final String diskSources;

  /// In-memory file system, once a step needs one.
  MemoryImportFileSystem? memory;

  /// The file system imports use: the in-memory one when set, else disk.
  ImportFileSystem get fileSystem => hooked ?? memory ?? _disk;
  static const _disk = IoImportFileSystem();

  /// A fault- or pause-injecting wrapper, when a step installed one.
  HookedFileSystem? hooked;

  String get rootPath => memory == null ? diskRoot : '/root';

  /// Whether imports use the real tag reader instead of the fake.
  bool realReader = false;

  /// Metadata the fake reader answers, by file name.
  final Map<String, Object> metadata = {};

  /// Sources of the next import, in play order.
  final List<String> sources = [];

  int chunkSize = defaultCopyChunkSize;
  final ImportCancelToken token = ImportCancelToken();
  final List<ImportOutcome> outcomes = [];
  final List<ImportEvent> events = [];
  Future<void>? batch;

  /// Books the scenario put in the library before the import under test.
  int existingBooks = 0;

  /// The summary of the last [importBatch].
  ImportSummary? summary;

  ImportPipeline pipeline({bool preflight = false, CopyEngine? copyEngine}) {
    final MetadataReader reader = realReader
        ? const TagMetadataReader()
        : FakeMetadataReader(metadata, true);
    return _pipeline(
      reader,
      preflight
          ? ImportHooks(
              validateFile: ImportPreflight(
                fileSystem: fileSystem,
                metadataReader: reader,
              ).check,
            )
          : const ImportHooks(),
      copyEngine,
    );
  }

  /// Imports every source as its own book with the rejection checks on.
  Future<ImportSummary> importBatch() async {
    final batch = ImportBatch(pipeline(preflight: true));
    return summary = await batch.run([
      for (final s in sources) ImportRequest(sourcePaths: [s]),
    ], cancelToken: token);
  }

  ImportPipeline _pipeline(
    MetadataReader reader,
    ImportHooks hooks, [
    CopyEngine? copyEngine,
  ]) => ImportPipeline(
    repository: library.repo,
    metadataReader: reader,
    storageRoot: FixedStorageRoot(rootPath),
    fileSystem: fileSystem,
    copyEngine: copyEngine ?? InProcessCopyEngine(fileSystem),
    chunkSize: chunkSize,
    progressInterval: Duration.zero,
    hooks: hooks,
  );

  /// Imports [paths] as one book, recording events and the outcome.
  Future<ImportOutcome> importBook(List<String> paths) async {
    final task = pipeline().start(
      ImportRequest(sourcePaths: paths),
      cancelToken: token,
    );
    final sub = task.events.listen(events.add);
    try {
      final outcome = await task.outcome;
      outcomes.add(outcome);
      return outcome;
    } finally {
      await sub.cancel();
    }
  }

  /// Adds a fixture copy named [name] to the disk sources.
  String diskSource(String name) {
    final fixture =
        '${findRepoRoot().path}/packages/golpo_core/test/fixtures/audio/'
        'tagged.mp3';
    metadata[name] = AudioMetadata(
      format: AudioFormat.mp3,
      duration: const Duration(seconds: 1),
      title: name.substring(0, name.lastIndexOf('.')),
    );
    return File(fixture).copySync('$diskSources/$name').path;
  }

  /// Every file and directory under the library's `Books` directory.
  List<String> booksTree() {
    final m = memory;
    final books = '$rootPath/${ImportLayout.booksDirectory}';
    if (m != null) {
      return [...m.directoriesUnder(books), ...m.filesUnder(books)];
    }
    final dir = Directory(books);
    if (!dir.existsSync()) return const [];
    return [for (final e in dir.listSync(recursive: true)) e.path];
  }

  ImportOutcome get lastOutcome {
    expect(outcomes, isNotEmpty, reason: 'no import has run');
    return outcomes.last;
  }

  Future<void> dispose() async {
    token.cancel();
    await batch?.catchError((Object _) {});
    await library.dispose();
    if (_tmp.existsSync()) _tmp.deleteSync(recursive: true);
  }
}

/// Registers the import pipeline steps.
void registerLibraryImportPipelineSteps(StepRegistry registry) {
  // ---- generic import -----------------------------------------------------

  registry.define('the file is imported', (ctx, args) async {
    final w = ImportWorld.of(ctx);
    expect(w.sources, isNotEmpty, reason: 'a step must name the file first');
    await w.importBook(List.of(w.sources));
  });

  // ---- cancel -------------------------------------------------------------

  registry.define('a batch of {int} files is importing', (ctx, args) async {
    final w = ImportWorld.of(ctx);
    final count = args[0]! as int;
    for (var i = 1; i <= count; i++) {
      w.sources.add(w.diskSource('Book $i.mp3'));
    }
    w.chunkSize = 512;
    final reachedThird = Completer<void>();
    final release = Completer<void>();
    final temps = <String>[];
    w.hooked = HookedFileSystem(
      const IoImportFileSystem(),
      beforeWrite: (path, written, _) async {
        if (!temps.contains(path)) temps.add(path);
        if (temps.length == 3 && written > 0 && !reachedThird.isCompleted) {
          reachedThird.complete();
          await release.future;
        }
      },
    );
    ctx['reachedThird'] = reachedThird;
    ctx['release'] = release;
    // One book per file, one token for the batch.
    w.batch = () async {
      for (final source in w.sources) {
        final outcome = await w.importBook([source]);
        if (outcome is ImportCancelled) break;
      }
    }();
  });

  registry.define('the user cancels during the third file', (ctx, args) async {
    final link = LinkWorld.maybeOf(ctx);
    if (link != null) return link.cancelDuringThird(ctx);
    final w = ImportWorld.of(ctx);
    await (ctx['reachedThird']! as Completer<void>).future;
    expect(
      w.booksTree().where((p) => ImportLayout.isTempName(p.split('/').last)),
      hasLength(1),
      reason: 'the third file is partially copied',
    );
    w.token.cancel();
    (ctx['release']! as Completer<void>).complete();
    await w.batch;
  });

  registry.define('the remaining files are not imported', (ctx, args) async {
    final link = LinkWorld.maybeOf(ctx);
    if (link != null) return link.expectRemainingNotImported();
    final w = ImportWorld.of(ctx);
    expect(w.outcomes, hasLength(3));
    expect(w.outcomes[2], isA<ImportCancelled>());
    for (final later in w.sources.skip(3)) {
      expect(w.hooked!.opened, isNot(contains(later)));
    }
    final titles = [
      for (final item in await w.library.repo.listChildren(null)) item.title,
    ];
    expect(titles, isNot(contains('Book 3')));
    expect(titles, isNot(contains('Book 4')));
    expect(titles, isNot(contains('Book 5')));
  });

  registry.define('the partially copied file is removed', (ctx, args) async {
    final w = ImportWorld.of(ctx);
    final tree = w.booksTree();
    expect(
      tree.where((p) {
        final name = p.split('/').last;
        return ImportLayout.isTempName(name) ||
            name == ImportLayout.inProgressMarker;
      }),
      isEmpty,
    );
    // Only the two finished books have a directory, each with one file.
    expect(tree.where((p) => p.endsWith('.mp3')), hasLength(2));
    expect(tree, hasLength(4));
  });

  registry.define('the first {int} books remain', (ctx, args) async {
    final n = args[0]! as int;
    final link = LinkWorld.maybeOf(ctx);
    if (link != null) return link.expectFirstBooksRemain(n);
    final w = ImportWorld.of(ctx);
    final items = await w.library.repo.listChildren(null);
    expect(
      [for (final i in items) i.title],
      [for (var i = 1; i <= n; i++) 'Book $i'],
    );
    for (final item in items) {
      final details = (await w.library.repo.getBook(item.id))!;
      final file = File(
        '${w.diskRoot}/${ImportLayout.bookDirectory(item.id)}/'
        '${details.files.single.relativePath}',
      );
      expect(file.existsSync(), isTrue);
    }
  });

  // ---- large files --------------------------------------------------------

  registry.define('a file of {int} GB', (ctx, args) {
    final w = ImportWorld.of(ctx);
    final size = (args[0]! as int) * 1024 * 1024 * 1024;
    final fs = w.memory = MemoryImportFileSystem();
    const path = '/sources/Large book.m4b';
    fs.addGeneratedFile(path, size);
    w.metadata['Large book.m4b'] = AudioMetadata(
      format: AudioFormat.m4b,
      duration: const Duration(hours: 50),
      title: 'Large book',
    );
    w.sources
      ..clear()
      ..add(path);
    ctx['size'] = size;
  });

  registry.define('the file is processed in chunks', (ctx, args) async {
    final w = ImportWorld.of(ctx);
    final size = ctx['size']! as int;
    final ok = w.lastOutcome as ImportSucceeded;
    final stats = ok.files.single.copy;
    expect(stats.bytes, size);
    expect(stats.bufferSize, w.chunkSize);
    expect(stats.chunks, (size + w.chunkSize - 1) ~/ w.chunkSize);
    expect(stats.chunks, greaterThan(1));
    expect(w.memory!.writeCalls, stats.chunks);
    expect(w.memory!.maxWriteLength, lessThanOrEqualTo(w.chunkSize));
    expect(w.memory!.lengthOf('/root/${ok.files.single.relativePath}'), size);
  });

  registry.define('the file is never fully loaded into memory', (
    ctx,
    args,
  ) async {
    final w = ImportWorld.of(ctx);
    final fs = w.memory!;
    // One hashing buffer and one copy buffer, both far below the file size.
    expect(fs.readBuffers.length, lessThanOrEqualTo(2));
    for (final b in fs.readBuffers) {
      expect(b.length, lessThanOrEqualTo(w.chunkSize));
    }
    expect(fs.maxReadRequest, lessThanOrEqualTo(w.chunkSize));
    // Everything the pipeline ever buffered, summed, stays a few chunks: far
    // below the 3 GB file. Counted at the file-system seam, so other tests in
    // the same process cannot move it.
    final total = fs.totalBufferedBytes;
    expect(
      total,
      lessThanOrEqualTo(4 * w.chunkSize),
      reason: 'buffered $total bytes of a ${ctx['size']} byte file',
    );
    expect(total, lessThan(8 * 1024 * 1024));
  });

  // ---- storage full -------------------------------------------------------

  registry.define('the device runs out of storage during the copy', (
    ctx,
    args,
  ) {
    final w = ImportWorld.of(ctx);
    w.memory!.capacityBytes = (ctx['size']! as int) ~/ 2;
  });

  registry.define('the import stops', (ctx, args) async {
    final w = ImportWorld.of(ctx);
    expect(w.lastOutcome, isA<ImportFailed>());
    final source = w.sources.single;
    expect(w.memory!.bytesRead[source], lessThan(ctx['size']! as int));
    expect(await w.library.repo.listChildren(null), isEmpty);
  });

  registry.define('no partial copied files remain', (ctx, args) async {
    final w = ImportWorld.of(ctx);
    expect(w.booksTree(), isEmpty);
    expect(w.memory!.filesUnder(w.rootPath), isEmpty);
    expect(w.memory!.usedBytes, 0);
  });

  registry.define('the import reports that storage is full', (ctx, args) {
    final w = ImportWorld.of(ctx);
    final failed = w.lastOutcome as ImportFailed;
    expect(failed.failures.map((f) => f.kind), [ImportFailureKind.storageFull]);
  });
}
