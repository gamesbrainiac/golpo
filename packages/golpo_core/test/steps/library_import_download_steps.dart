/// Step definitions for the completed-download entry point (LIB-209): the
/// download manager's hand-off through `CompletedDownloadImporter`.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:image/image.dart' as img;
import 'package:test/test.dart';

import '../bdd/runner.dart' show findRepoRoot;
import 'library_import_pipeline_steps.dart';
import 'library_import_steps.dart' show InteractiveDuplicates;
import 'registry.dart';

const _sourceUrl = 'golpo://plugin/librivox/book/42';

/// What a scenario's download supplies and what the library answered.
final class _Download {
  String bookId = 'book-1';
  String key = 'key-1';
  String sourceId = 'librivox';
  String? title;
  String? author;
  String? coverPath;
  String fileName = 'download.mp3';

  /// Positions the player stored under book ids before the library book
  /// exists (they live outside the library database until hand-off).
  final Map<String, int> positions = {};

  final List<CompletedDownloadResult> results = [];
}

_Download _of(ScenarioContext ctx) =>
    (ctx.state['download'] ??= _Download()) as _Download;

String _stageFile(ImportWorld w, _Download d) {
  final dir = Directory('${w.diskSources}/downloads')
    ..createSync(recursive: true);
  final target = '${dir.path}/${d.fileName}';
  File(
    '${findRepoRoot().path}/packages/golpo_core/test/fixtures/audio/'
    'tagged.mp3',
  ).copySync(target);
  return target;
}

CompletedDownloadImporter _importer(
  ImportWorld w, {
  DuplicateResolver? resolver,
}) => CompletedDownloadImporter(
  pipeline: w.pipeline(preflight: true),
  repository: w.library.repo,
  settings: DriftSettingsStore(w.library.db),
  fileSystem: w.fileSystem,
  duplicateResolver: resolver,
);

/// Hands the scenario's download over once and records the outcome where the
/// shared "book title/author" steps look for it.
Future<CompletedDownloadResult> _submit(
  ScenarioContext ctx, {
  DuplicateResolver? resolver,
}) async {
  final w = ImportWorld.of(ctx);
  final d = _of(ctx);
  final result = await _importer(w, resolver: resolver).addCompletedDownload(
    CompletedDownload(
      bookId: d.bookId,
      idempotencyKey: d.key,
      files: ['${w.diskSources}/downloads/${d.fileName}'],
      sourceId: d.sourceId,
      sourceUrl: _sourceUrl,
      title: d.title,
      author: d.author,
      coverFilePath: d.coverPath,
    ),
  );
  _record(w, d, result);
  return result;
}

void _record(ImportWorld w, _Download d, CompletedDownloadResult result) {
  d.results.add(result);
  switch (result) {
    case CompletedDownloadAdded(:final outcome?):
      w.outcomes.add(outcome);
    case CompletedDownloadFailed(:final failures):
      w.outcomes.add(ImportFailed(failures));
    case _:
      break;
  }
}

LibraryBook _addedBook(ScenarioContext ctx) {
  final last = _of(ctx).results.last;
  if (last is! CompletedDownloadAdded) {
    throw StateError('the download was not added: $last');
  }
  return last.book;
}

/// Registers the completed-download steps.
void registerLibraryImportDownloadSteps(StepRegistry registry) {
  registry
    ..define('a download of a book from the source {string} completes', (
      ctx,
      args,
    ) async {
      final w = ImportWorld.of(ctx);
      final d = _of(ctx)..sourceId = args[0]! as String;
      w.metadata[d.fileName] = AudioMetadata(
        format: AudioFormat.mp3,
        duration: const Duration(seconds: 1),
        title: 'Downloaded',
      );
      _stageFile(w, d);
      await _submit(ctx);
    })
    ..define('a book appears in the library with the source label {string}', (
      ctx,
      args,
    ) async {
      final book = _addedBook(ctx);
      expect(book.sourceId, args[0]);
      final w = ImportWorld.of(ctx);
      expect(await w.library.repo.getItem(book.id), isNotNull);
    })
    ..define('the book records its download link', (ctx, args) {
      expect(_addedBook(ctx).sourceUrl, _sourceUrl);
    })
    ..define('a completed download duplicates the book {string}', (
      ctx,
      args,
    ) async {
      final w = ImportWorld.of(ctx);
      final d = _of(ctx)
        ..fileName = '${args[0]! as String}.mp3'
        ..bookId = 'book-dl';
      _stageFile(w, d);
      final question = InteractiveDuplicates(
        autoAnswer: const DuplicateDecision(DuplicateChoice.skip),
      );
      ctx['interactive'] = question;
      await _submit(ctx, resolver: question);
    })
    ..define('the book id {string} was assigned at enqueue', (ctx, args) {
      _of(ctx).bookId = args[0]! as String;
    })
    ..define('positions and bookmarks are stored under {string}', (ctx, args) {
      _of(ctx).positions[args[0]! as String] = 500;
    })
    ..define('the download completes', (ctx, args) async {
      final w = ImportWorld.of(ctx);
      final d = _of(ctx);
      final file = '${w.diskSources}/downloads/${d.fileName}';
      if (!File(file).existsSync()) {
        w.metadata.putIfAbsent(
          d.fileName,
          () => AudioMetadata(
            format: AudioFormat.mp3,
            duration: const Duration(seconds: 1),
            title: 'Downloaded',
          ),
        );
        _stageFile(w, d);
      }
      await _submit(ctx);
    })
    ..define('the library book has the id {string}', (ctx, args) {
      expect(_addedBook(ctx).id, args[0]);
    })
    ..define('the book keeps those positions and bookmarks', (ctx, args) async {
      final w = ImportWorld.of(ctx);
      final d = _of(ctx);
      final id = _addedBook(ctx).id;
      // The positions were stored under this id; the book has it unchanged,
      // so they resolve to the library book, and its progress store takes
      // the id as it is.
      expect(d.positions[id], isNotNull);
      await w.library.store.setPosition(id, d.positions[id]!);
      await w.library.store.flush();
      expect((await w.library.store.getProgress(id))!.positionMs, 500);
    })
    ..define('the idempotency key {string} is submitted twice', (
      ctx,
      args,
    ) async {
      final w = ImportWorld.of(ctx);
      final d = _of(ctx)..key = args[0]! as String;
      w.metadata[d.fileName] = AudioMetadata(
        format: AudioFormat.mp3,
        duration: const Duration(seconds: 1),
        title: 'Downloaded',
      );
      _stageFile(w, d);
      await _submit(ctx);
      await _submit(ctx);
    })
    ..define('the library holds {int} book', (ctx, args) async {
      final w = ImportWorld.of(ctx);
      expect(
        await w.library.repo.listChildren(null),
        hasLength(args[0]! as int),
      );
    })
    ..define('the second call returns the first result', (ctx, args) {
      final results = _of(ctx).results;
      expect(results, hasLength(2));
      final first = results.first as CompletedDownloadAdded;
      final second = results.last as CompletedDownloadAdded;
      expect(second.repeated, isTrue);
      expect(second.book.id, first.book.id);
    })
    ..define(
      'the download file has the embedded title {string} and no embedded '
      'author',
      (ctx, args) {
        final w = ImportWorld.of(ctx);
        final d = _of(ctx);
        w.metadata[d.fileName] = AudioMetadata(
          format: AudioFormat.mp3,
          duration: const Duration(seconds: 1),
          title: args[0]! as String,
        );
        _stageFile(w, d);
      },
    )
    ..define(
      'the download supplies the title {string}, the author {string} and a '
      'cover image file',
      (ctx, args) {
        final w = ImportWorld.of(ctx);
        final d = _of(ctx)
          ..title = args[0]! as String
          ..author = args[1]! as String;
        final cover = File('${w.diskSources}/downloads/cover.jpg')
          ..writeAsBytesSync(
            Uint8List.fromList(
              img.encodeJpg(
                img.Image(width: 64, height: 64)
                  ..clear(img.ColorRgb8(20, 80, 160)),
              ),
            ),
          );
        d.coverPath = cover.path;
      },
    )
    ..define('the book uses the supplied cover', (ctx, args) {
      final w = ImportWorld.of(ctx);
      final cover = _addedBook(ctx).coverPath;
      expect(cover, isNotNull, reason: 'no cover stored');
      expect(File('${w.rootPath}/$cover').existsSync(), isTrue);
    })
    ..define('a completed download whose file is unreadable', (ctx, args) {
      final w = ImportWorld.of(ctx);
      final d = _of(ctx)..fileName = 'broken.mp3';
      w.realReader = true;
      Directory('${w.diskSources}/downloads').createSync(recursive: true);
      File('${w.diskSources}/downloads/${d.fileName}')
          .writeAsStringSync('plain text, not audio');
    })
    ..define('the caller receives a failure with the reason {string}', (
      ctx,
      args,
    ) {
      final last = _of(ctx).results.last;
      expect(last, isA<CompletedDownloadFailed>());
      expect((last as CompletedDownloadFailed).reason.label, args[0]);
    });
}
