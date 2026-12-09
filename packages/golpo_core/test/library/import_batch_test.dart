import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import '../bdd/runner.dart' show findRepoRoot;

final _audioDir =
    '${findRepoRoot().path}/packages/golpo_core/test/fixtures/audio';

/// A temp storage root, a sources directory and an in-memory library, with a
/// batch importer using the real tag reader and the preflight checks.
final class _Env {
  _Env() {
    tmp = Directory.systemTemp.createTempSync('golpo_batch_');
    final real = tmp.resolveSymbolicLinksSync();
    root = Directory('$real/root')..createSync();
    sources = Directory('$real/src')..createSync();
    db = LibraryDatabase(NativeDatabase.memory());
    repo = DriftLibraryRepository(db);
    const reader = TagMetadataReader();
    const fs = IoImportFileSystem();
    final preflight = ImportPreflight(fileSystem: fs, metadataReader: reader);
    batch = ImportBatch(
      ImportPipeline(
        repository: repo,
        metadataReader: reader,
        storageRoot: FixedStorageRoot(root.path),
        fileSystem: fs,
        copyEngine: const InProcessCopyEngine(fs),
        progressInterval: Duration.zero,
        hooks: ImportHooks(validateFile: preflight.check),
      ),
    );
  }

  late final Directory tmp;
  late final Directory root;
  late final Directory sources;
  late final LibraryDatabase db;
  late final DriftLibraryRepository repo;
  late final ImportBatch batch;

  String fixture(String fixture, [String? name]) =>
      File('$_audioDir/$fixture')
          .copySync('${sources.path}/${name ?? fixture}')
          .path;

  String bytes(String name, List<int> content) {
    final f = File('${sources.path}/$name')
      ..writeAsBytesSync(Uint8List.fromList(content));
    return f.path;
  }

  ImportRequest one(String path) => ImportRequest(sourcePaths: [path]);

  /// Every entry under the storage root.
  List<String> strayFiles() => [
    for (final e in root.listSync(recursive: true))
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

  test('mixed batch: exact summary, only valid books, no stray files', () async {
    final mp3 = env.fixture('tagged.mp3', 'Good one.mp3');
    final m4b = env.fixture('tagged.m4b', 'Good two.m4b');
    final txt = env.bytes('notes.txt', 'just notes'.codeUnits);
    final fake = env.bytes('fake.mp3', 'this is not audio at all'.codeUnits);
    final corrupt = env.fixture('corrupt.mp3');
    final empty = env.bytes('empty.mp3', const []);
    final gone = env.bytes('gone.mp3', const [1, 2, 3]);
    File(gone).deleteSync();

    final summary = await env.batch.run([
      for (final p in [txt, mp3, fake, corrupt, m4b, empty, gone]) env.one(p),
    ]);

    expect(summary.imported.map((b) => b.title), hasLength(2));
    expect(summary.imported.map((b) => b.requestIndex), [1, 4]);
    expect(summary.rejected, const [
      RejectedFile(
        fileName: 'notes.txt',
        reason: RejectionReason.unsupportedFormat,
        requestIndex: 0,
      ),
      RejectedFile(
        fileName: 'fake.mp3',
        reason: RejectionReason.contentMismatch,
        requestIndex: 2,
      ),
      RejectedFile(
        fileName: 'corrupt.mp3',
        reason: RejectionReason.contentMismatch,
        requestIndex: 3,
      ),
      RejectedFile(
        fileName: 'empty.mp3',
        reason: RejectionReason.emptyFile,
        requestIndex: 5,
      ),
      RejectedFile(
        fileName: 'gone.mp3',
        reason: RejectionReason.fileMissing,
        requestIndex: 6,
      ),
    ]);
    expect(summary.skipped, isEmpty);
    expect(summary.notAttempted, isEmpty);
    expect(summary.cancelled, isFalse);
    expect(summary.hasProblems, isTrue);
    expect(
      summary.announcement,
      '2 books imported, 5 files could not be imported',
    );
    for (final r in summary.rejected) {
      expect(r.description, isNot(contains('/')));
    }

    final items = await env.repo.listChildren(null);
    expect(items.map((i) => i.id).toSet(), {
      for (final b in summary.imported) b.bookId,
    });
    // Only the two books' files exist under the root, no part or partial copy.
    final files = env.strayFiles().map((p) => p.split('/').last).toList()
      ..sort();
    expect(files, ['Good one.mp3', 'Good two.m4b']);
  });

  test('a truncated flac is rejected before copying, as unreadable', () async {
    final truncated = env.fixture('truncated.flac');
    final summary = await env.batch.run([env.one(truncated)]);
    expect(summary.rejected.single.reason, RejectionReason.unreadableAudio);
    expect(
      summary.rejected.single.description,
      'truncated.flac: unreadable audio',
    );
    expect(await env.repo.listChildren(null), isEmpty);
    expect(env.root.listSync(recursive: true), isEmpty);
  });

  test(
    'real reader on corrupt.mp3 reports the typed corrupt failure',
    () async {
      // The sniff already catches all-zero content; with a reader-only pipeline
      // the typed failure maps to the same user-facing reason.
      final corrupt = env.fixture('corrupt.mp3');
      const fs = IoImportFileSystem();
      final pipeline = ImportPipeline(
        repository: env.repo,
        metadataReader: const TagMetadataReader(),
        storageRoot: FixedStorageRoot(env.root.path),
        fileSystem: fs,
        copyEngine: const InProcessCopyEngine(fs),
      );
      final summary = await ImportBatch(pipeline).run([env.one(corrupt)]);
      expect(summary.rejected.single.reason, RejectionReason.unreadableAudio);
      expect(summary.rejected.single.reason.label, 'unreadable audio');
      // Failed after the copy: cleaned up.
      expect(env.root.listSync(recursive: true).whereType<File>(), isEmpty);
    },
  );

  test('a corrupt part rejects the whole multi-file book', () async {
    final good = env.fixture('tagged.mp3', 'part1.mp3');
    final bad = env.fixture('truncated.flac', 'part2.flac');
    final other = env.fixture('untagged.mp3', 'solo.mp3');
    final summary = await env.batch.run([
      ImportRequest(sourcePaths: [good, bad]),
      env.one(other),
    ]);
    expect(summary.rejected, const [
      RejectedFile(
        fileName: 'part2.flac',
        reason: RejectionReason.unreadableAudio,
        requestIndex: 0,
      ),
    ]);
    expect(summary.imported.single.requestIndex, 1);
    expect(await env.repo.listChildren(null), hasLength(1));
    expect(env.strayFiles().map((p) => p.split('/').last), ['solo.mp3']);
  });

  test('cancel mid-batch reports imported and not attempted', () async {
    final a = env.fixture('tagged.mp3', 'a.mp3');
    final b = env.fixture('untagged.mp3', 'b.mp3');
    final c = env.fixture('untagged.wav', 'c.wav');
    final d = env.fixture('untagged.flac', 'd.flac');
    final token = ImportCancelToken();
    final progress = <ImportBatchProgress>[];
    final summary = await env.batch.run(
      [
        for (final p in [a, b, c, d]) env.one(p),
      ],
      cancelToken: token,
      onProgress: (p) {
        progress.add(p);
        if (p.requestIndex == 1 && p.current != null) token.cancel();
      },
    );
    expect(summary.cancelled, isTrue);
    expect(summary.imported.map((e) => e.requestIndex), [0]);
    expect(summary.notAttempted, ['b.mp3', 'c.wav', 'd.flac']);
    expect(summary.rejected, isEmpty);
    expect(summary.hasProblems, isTrue);
    expect(
      summary.announcement,
      '1 book imported, 3 files not imported because the import was cancelled',
    );
    expect(await env.repo.listChildren(null), hasLength(1));
    expect(env.strayFiles(), hasLength(1));
    // Progress aggregates over the batch and never goes backwards.
    expect(progress.first.requestCount, 4);
    var last = 0.0;
    for (final p in progress) {
      expect(p.fraction, greaterThanOrEqualTo(last));
      last = p.fraction;
    }
  });

  test('a batch that is already cancelled attempts nothing', () async {
    final a = env.fixture('tagged.mp3', 'a.mp3');
    final token = ImportCancelToken()..cancel();
    final summary = await env.batch.run([env.one(a)], cancelToken: token);
    expect(summary.imported, isEmpty);
    expect(summary.notAttempted, ['a.mp3']);
    expect(env.strayFiles(), isEmpty);
  });

  group('summary sentence', () {
    ImportedBookEntry book(int i) =>
        ImportedBookEntry(bookId: 'b$i', title: 'T$i', requestIndex: i);
    RejectedFile bad(int i) => RejectedFile(
      fileName: 'f$i.txt',
      reason: RejectionReason.unsupportedFormat,
      requestIndex: i,
    );

    test('singular and plural', () {
      expect(
        ImportSummary(imported: [book(0)]).announcement,
        '1 book imported',
      );
      expect(
        ImportSummary(
          imported: [book(0), book(1), book(2)],
          rejected: [bad(3), bad(4)],
        ).announcement,
        '3 books imported, 2 files could not be imported',
      );
      expect(
        ImportSummary(imported: [book(0)], rejected: [bad(1)]).announcement,
        '1 book imported, 1 file could not be imported',
      );
      expect(ImportSummary().announcement, '0 books imported');
      expect(
        ImportSummary(
          skipped: const [
            SkippedItem(
              fileName: 'x.mp3',
              reason: 'duplicate',
              requestIndex: 0,
            ),
          ],
        ).announcement,
        '0 books imported, 1 duplicate skipped',
      );
    });

    test('value equality and hasProblems', () {
      expect(
        ImportSummary(imported: [book(0)], rejected: [bad(1)]),
        ImportSummary(imported: [book(0)], rejected: [bad(1)]),
      );
      expect(ImportSummary(imported: [book(0)]).hasProblems, isFalse);
      expect(ImportSummary(rejected: [bad(0)]).hasProblems, isTrue);
    });
  });

  test('every supported fixture passes the header sniff', () {
    for (final entry in {
      'tagged.mp3': AudioFormat.mp3,
      'tagged.m4a': AudioFormat.m4a,
      'tagged.m4b': AudioFormat.m4b,
      'tagged.flac': AudioFormat.flac,
      'tagged.opus': AudioFormat.opus,
      'tagged.wav': AudioFormat.wav,
      'tagged.aac': AudioFormat.aac,
      'untagged-noxing.mp3': AudioFormat.mp3,
    }.entries) {
      final head = File('$_audioDir/${entry.key}').readAsBytesSync();
      expect(headerMatchesFormat(entry.value, head), isTrue, reason: entry.key);
    }
    expect(headerMatchesFormat(AudioFormat.mp3, Uint8List(64)), isFalse);
  });
}
