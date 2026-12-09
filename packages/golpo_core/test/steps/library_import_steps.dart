/// Failing step definitions for the `library-import` domain features. Each
/// step throws until the task named by the scenario's `@wip` tag implements it.
library;

import 'dart:async';
import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../bdd/runner.dart' show findRepoRoot;
import 'library_import_pipeline_steps.dart';
import 'registry.dart';

void _pending(StepRegistry registry, Pattern pattern, String text) {
  registry.define(pattern, (ctx, args) {
    throw UnimplementedError(text);
  });
}

/// Copies the audio fixture [fixture] into the scenario's sources as [name],
/// to be imported with the real tag reader.
void _stageFile(ScenarioContext ctx, String name, String fixture) {
  final w = ImportWorld.of(ctx);
  final source = File(
    '${findRepoRoot().path}/packages/golpo_core/test/fixtures/audio/$fixture',
  );
  w.realReader = true;
  w.sources.add(source.copySync('${w.diskSources}/$name').path);
}

/// A duplicate resolver that waits for the test to answer, like a dialog.
final class _Interactive implements DuplicateResolver {
  final List<DuplicateInfo> asked = [];
  final Completer<void> firstAsked = Completer<void>();
  final List<Completer<DuplicateDecision>> _pending = [];

  @override
  Future<DuplicateDecision> resolve(DuplicateInfo info) {
    asked.add(info);
    final answer = Completer<DuplicateDecision>();
    _pending.add(answer);
    if (!firstAsked.isCompleted) firstAsked.complete();
    return answer.future;
  }

  void answer(DuplicateDecision decision) =>
      _pending.removeAt(0).complete(decision);
}

_Interactive _interactive(ScenarioContext ctx) =>
    ctx['interactive']! as _Interactive;

Map<String, String> _books(ScenarioContext ctx) =>
    (ctx.state['bookIds'] ??= <String, String>{}) as Map<String, String>;

String _bookId(ScenarioContext ctx, String title) =>
    _books(ctx)[title] ?? (throw StateError('no book "$title" was imported'));

/// Copies the audio fixture to the sources as [name] and tells the fake
/// metadata reader it is a one-hour book (also under the numbered names a
/// replaced copy gets).
String _stageDuplicate(ImportWorld w, String name) {
  final stem = name.substring(0, name.lastIndexOf('.'));
  for (final n in [name, '$stem (2).mp3', '$stem (3).mp3']) {
    w.metadata[n] = AudioMetadata(
      format: AudioFormat.mp3,
      duration: const Duration(hours: 1),
      title: stem,
    );
  }
  final source = File(
    '${findRepoRoot().path}/packages/golpo_core/test/fixtures/audio/'
    'tagged.mp3',
  );
  return source.copySync('${w.diskSources}/$name').path;
}

/// Starts importing the world's sources as a batch that asks the test about
/// every duplicate; the batch runs on in the background.
void _startBatch(ScenarioContext ctx, ImportWorld w) {
  final question = _Interactive();
  ctx['interactive'] = question;
  final batch = ImportBatch(w.pipeline());
  w.batch = batch
      .run(
        [
          for (final s in w.sources) ImportRequest(sourcePaths: [s]),
        ],
        cancelToken: w.token,
        duplicateResolver: question,
      )
      .then((summary) {
        w.summary = summary;
      });
}

Future<void> _answer(ScenarioContext ctx, DuplicateDecision decision) async {
  final w = ImportWorld.of(ctx);
  final question = _interactive(ctx);
  await question.firstAsked.future.timeout(const Duration(seconds: 10));
  question.answer(decision);
  await w.batch;
}

LibraryBook _book(ScenarioContext ctx) {
  final outcome = ImportWorld.of(ctx).lastOutcome;
  if (outcome is! ImportSucceeded) {
    throw StateError('the import did not add a book: $outcome');
  }
  return outcome.book;
}

/// Registers the steps of `features/library-import` tagged `@domain`.
void registerLibraryImportSteps(StepRegistry registry) {
  registerLibraryImportPipelineSteps(registry);

  // Watched folder.
  for (final text in [
    'the app is not running',
    'the app launches',
    'the app is running in the foreground',
    'the watcher checks the folder',
    'the app launches again',
    'the platform is Android',
    'no watched folder has been chosen',
    'no folder is scanned',
    'no error is reported',
  ]) {
    _pending(registry, text, text);
  }
  _pending(
    registry,
    'the file {string} is copied into the watched folder',
    'the file {string} is copied into the watched folder',
  );
  _pending(
    registry,
    'a book titled {string} appears in the library',
    'a book titled {string} appears in the library',
  );
  _pending(
    registry,
    'the file {string} appears in the watched folder',
    'the file {string} appears in the watched folder',
  );
  _pending(
    registry,
    'a book titled {string} appears in the library within {int} seconds',
    'a book titled {string} appears in the library within {int} seconds',
  );
  _pending(
    registry,
    'the file {string} in the watched folder is still growing',
    'the file {string} in the watched folder is still growing',
  );
  _pending(
    registry,
    'the file {string} is not imported yet',
    'the file {string} is not imported yet',
  );
  _pending(
    registry,
    'the file {string} stops growing',
    'the file {string} stops growing',
  );
  _pending(
    registry,
    'the file {string} in the watched folder was imported',
    'the file {string} in the watched folder was imported',
  );
  _pending(
    registry,
    'the file {string} is no longer in the watched folder or its content '
        'hash is remembered',
    'the file {string} is no longer in the watched folder or its content '
        'hash is remembered',
  );
  _pending(
    registry,
    'the library holds {int} book',
    'the library holds {int} book',
  );

  // Folder import.
  _pending(
    registry,
    RegExp(r'^a folder with the files (.+)$'),
    'a folder with the files <list>',
  );
  _pending(registry, 'the folder is imported', 'the folder is imported');
  _pending(
    registry,
    RegExp(r'^the book plays the parts in the order (.+)$'),
    'the book plays the parts in the order <list>',
  );
  _pending(registry, 'the book has {int} parts', 'the book has {int} parts');
  _pending(
    registry,
    'the book cover is {string}',
    'the book cover is {string}',
  );
  _pending(registry, 'no book is created', 'no book is created');
  _pending(
    registry,
    'the import reports that no audio was found',
    'the import reports that no audio was found',
  );
  _pending(
    registry,
    'a folder with the subfolders {string} and {string} that each hold audio '
        'files',
    'a folder with the subfolders {string} and {string} that each hold audio '
        'files',
  );
  _pending(
    registry,
    'a library folder is created',
    'a library folder is created',
  );
  _pending(
    registry,
    'the library folder holds {int} books',
    'the library folder holds {int} books',
  );

  // Zip import.
  _pending(
    registry,
    'a zip archive with {int} mp3 files',
    'a zip archive with {int} mp3 files',
  );
  _pending(
    registry,
    'a zip archive with {int} mp3 files and an entry whose path escapes the '
        'extraction directory',
    'a zip archive with {int} mp3 files and an entry whose path escapes the '
        'extraction directory',
  );
  _pending(
    registry,
    'the zip archive is imported',
    'the zip archive is imported',
  );
  registry.define('{int} book is added', (ctx, args) {
    final w = ImportWorld.of(ctx);
    expect(w.lastOutcome, isA<ImportSucceeded>());
    expect(w.outcomes.whereType<ImportSucceeded>(), hasLength(args[0]! as int));
  });
  _pending(
    registry,
    'the import reports that {int} entry was skipped',
    'the import reports that {int} entry was skipped',
  );
  _pending(
    registry,
    'a zip archive that cannot be read',
    'a zip archive that cannot be read',
  );
  _pending(
    registry,
    'no partial extracted files remain',
    'no partial extracted files remain',
  );
  _pending(
    registry,
    'the import reports the file name with the reason {string}',
    'the import reports the file name with the reason {string}',
  );
  _pending(
    registry,
    'a zip archive that extracts to {int} GB',
    'a zip archive that extracts to {int} GB',
  );
  _pending(
    registry,
    'the free space is {int} GB',
    'the free space is {int} GB',
  );
  _pending(registry, 'extraction does not start', 'extraction does not start');
  _pending(
    registry,
    'the import reports that {int} GB more space is needed',
    'the import reports that {int} GB more space is needed',
  );

  // Embedded metadata.
  for (final text in [
    'the book uses the embedded cover',
    'the book uses the supplied cover',
  ]) {
    _pending(registry, text, text);
  }
  _pending(
    registry,
    'an m4b file with the title {string}, the author {string}, a cover image '
        'and {int} chapter markers',
    'an m4b file with the title {string}, the author {string}, a cover image '
        'and {int} chapter markers',
  );
  _pending(
    registry,
    'the book author is {string}',
    'the book author is {string}',
  );
  _pending(
    registry,
    'the book exposes {int} chapters',
    'the book exposes {int} chapters',
  );
  _pending(
    registry,
    'a folder with {int} parts that last {int}, {int} and {int} minutes',
    'a folder with {int} parts that last {int}, {int} and {int} minutes',
  );
  _pending(
    registry,
    'the book duration is {int} minutes',
    'the book duration is {int} minutes',
  );

  registry
    ..define('the file {string} has no tags', (ctx, args) {
      _stageFile(ctx, args[0]! as String, 'untagged.mp3');
    })
    ..define('the file {string} has tags in an unreadable encoding', (
      ctx,
      args,
    ) {
      _stageFile(ctx, args[0]! as String, 'badtags.mp3');
    })
    ..define('the book title is {string}', (ctx, args) {
      expect(_book(ctx).title, args[0]);
    })
    ..define('the book author is empty', (ctx, args) {
      expect(_book(ctx).author ?? '', isEmpty);
    })
    ..define('the book uses a typographic fallback cover', (ctx, args) {
      expect(_book(ctx).coverPath, isNull);
    });

  // Duplicates.
  registry
    ..define('the file {string} has been imported', (ctx, args) async {
      final w = ImportWorld.of(ctx);
      final path = _stageDuplicate(w, args[0]! as String);
      final outcome = await w.pipeline().import(
        ImportRequest(sourcePaths: [path]),
      );
      if (outcome is! ImportSucceeded) {
        throw StateError('the first import failed: $outcome');
      }
      _books(ctx)[outcome.book.title] = outcome.book.id;
      w.existingBooks++;
    })
    ..define('the identical file {string} is imported again', (
      ctx,
      args,
    ) async {
      final w = ImportWorld.of(ctx);
      w.sources.add('${w.diskSources}/${args[0]! as String}');
      _startBatch(ctx, w);
    })
    ..define('the user is asked to skip, keep both or replace', (
      ctx,
      args,
    ) async {
      final question = _interactive(ctx);
      await question.firstAsked.future.timeout(const Duration(seconds: 10));
      expect(question.asked, hasLength(1));
      expect(question.asked.single.existing.title, 'story');
      expect(question.asked.single.incomingFileNames, ['story.mp3']);
    })
    ..define('the user chooses to skip the duplicate', (ctx, args) async {
      await _answer(ctx, const DuplicateDecision(DuplicateChoice.skip));
    })
    ..define('the user chooses to replace the duplicate', (ctx, args) async {
      await _answer(ctx, const DuplicateDecision(DuplicateChoice.replace));
    })
    ..define('the book {string} has a playback position of {int} minutes', (
      ctx,
      args,
    ) async {
      final w = ImportWorld.of(ctx);
      final id = _bookId(ctx, args[0]! as String);
      await w.library.store.setPosition(id, (args[1]! as int) * 60000);
      await w.library.store.flush();
    })
    ..define('the playback position of {string} is still {int} minutes', (
      ctx,
      args,
    ) async {
      final w = ImportWorld.of(ctx);
      final progress = await w.library.store.getProgress(
        _bookId(ctx, args[0]! as String),
      );
      expect(progress!.positionMs, (args[1]! as int) * 60000);
    })
    ..define('the book {string} is in the folder {string}', (ctx, args) async {
      final w = ImportWorld.of(ctx);
      final folder = await w.library.repo.createFolder(
        title: args[1]! as String,
      );
      await w.library.repo.move(
        _bookId(ctx, args[0]! as String),
        newParentId: folder.id,
      );
    })
    ..define('the book {string} is still in the folder {string}', (
      ctx,
      args,
    ) async {
      final w = ImportWorld.of(ctx);
      final book = await w.library.repo.getItem(
        _bookId(ctx, args[0]! as String),
      );
      final parent = await w.library.repo.getItem(book!.parentId!);
      expect(parent!.title, args[1]);
    })
    ..define('the content of the book {string} is the incoming file', (
      ctx,
      args,
    ) async {
      final w = ImportWorld.of(ctx);
      final id = _bookId(ctx, args[0]! as String);
      final files = (await w.library.repo.getBook(id))!.files;
      expect(files, hasLength(1));
      final stored = File(
        '${w.diskRoot}/Books/$id/${files.single.relativePath}',
      );
      expect(stored.readAsBytesSync(), File(w.sources.last).readAsBytesSync());
      // The replaced copy is the only file left in the book's directory.
      expect(
        Directory('${w.diskRoot}/Books/$id').listSync().map((e) => e.path),
        [stored.path],
      );
      expect(w.summary!.replaced.map((r) => r.bookId), [id]);
    })
    ..define('an import in which {int} files are duplicates', (
      ctx,
      args,
    ) async {
      final w = ImportWorld.of(ctx);
      for (var i = 1; i <= (args[0]! as int); i++) {
        final path = _stageDuplicate(w, 'story $i.mp3');
        await w.pipeline().import(ImportRequest(sourcePaths: [path]));
        w.existingBooks++;
        w.sources.add(path);
      }
    })
    ..define('the user applies the choice {string} to all duplicates', (
      ctx,
      args,
    ) async {
      final w = ImportWorld.of(ctx);
      _startBatch(ctx, w);
      final choice = DuplicateChoice.values.byName(args[0]! as String);
      await _answer(ctx, DuplicateDecision(choice, applyToAll: true));
    })
    ..define('the choice is applied to all {int} duplicates', (
      ctx,
      args,
    ) async {
      final summary = ImportWorld.of(ctx).summary!;
      final decided =
          summary.skipped.length +
          summary.replaced.length +
          summary.keptBoth.length;
      expect(decided, args[0]);
      expect(summary.skipped, hasLength(args[0]! as int));
    })
    ..define('the user is asked no further duplicate question', (
      ctx,
      args,
    ) async {
      expect(_interactive(ctx).asked, hasLength(1));
    });

  // Unsupported and corrupt files.
  registry
    ..define('the import runs', (ctx, args) async {
      await ImportWorld.of(ctx).importBatch();
    })
    ..define('the file {string} is part of an import', (ctx, args) {
      final w = ImportWorld.of(ctx);
      final name = args[0]! as String;
      w.realReader = true;
      w.sources.add(
        (File(
          '${w.diskSources}/$name',
        )..writeAsStringSync('plain text, not audio')).path,
      );
    })
    ..define('the file {string} is skipped', (ctx, args) async {
      final w = ImportWorld.of(ctx);
      final name = args[0]! as String;
      expect(w.summary!.rejected.map((r) => r.fileName), contains(name));
      expect(w.summary!.imported, isEmpty);
    })
    ..define('the summary lists {string} as unsupported', (ctx, args) {
      final rejected = ImportWorld.of(ctx).summary!.rejected
          .singleWhere((r) => r.fileName == args[0]);
      expect(rejected.reason, RejectionReason.unsupportedFormat);
      expect(rejected.reason.label, 'unsupported');
    })
    ..define(
      'the mp3 file {string} with an unreadable header is part of an import',
      (ctx, args) {
        _stageFile(ctx, args[0]! as String, 'corrupt.mp3');
      },
    )
    ..define('the summary names {string} with the reason {string}', (
      ctx,
      args,
    ) {
      final rejected = ImportWorld.of(ctx).summary!.rejected
          .singleWhere((r) => r.fileName == args[0]);
      expect(rejected.reason.label, args[1]);
    })
    ..define('a batch with {int} good files and {int} corrupt file', (
      ctx,
      args,
    ) {
      final good = args[0]! as int;
      for (var i = 1; i <= good; i++) {
        _stageFile(ctx, 'good $i.mp3', 'tagged.mp3');
      }
      for (var i = 1; i <= (args[1]! as int); i++) {
        _stageFile(ctx, 'corrupt $i.mp3', 'corrupt.mp3');
      }
    })
    ..define('{int} books are added', (ctx, args) async {
      final w = ImportWorld.of(ctx);
      expect(w.summary!.imported, hasLength(args[0]! as int));
      expect(
        await w.library.repo.listChildren(null),
        hasLength(args[0]! as int),
      );
    })
    ..define('the summary lists {int} failure', (ctx, args) {
      expect(ImportWorld.of(ctx).summary!.rejected, hasLength(args[0]! as int));
    })
    ..define('no book is added', (ctx, args) async {
      final w = ImportWorld.of(ctx);
      expect(w.outcomes.whereType<ImportSucceeded>(), isEmpty);
      expect(w.summary?.imported ?? const [], isEmpty);
      expect(
        await w.library.repo.listChildren(null),
        hasLength(w.existingBooks),
      );
    });

  // Cancel, large files and storage: real steps in
  // library_import_pipeline_steps.dart.

  // Completed downloads.
  for (final text in [
    'the book records its download link',
    'the download completes',
    'the book keeps those positions and bookmarks',
    'the second call returns the first result',
    'a completed download whose file is unreadable',
  ]) {
    _pending(registry, text, text);
  }
  _pending(
    registry,
    'a download of a book from the source {string} completes',
    'a download of a book from the source {string} completes',
  );
  _pending(
    registry,
    'a book appears in the library with the source label {string}',
    'a book appears in the library with the source label {string}',
  );
  _pending(
    registry,
    'a completed download duplicates the book {string}',
    'a completed download duplicates the book {string}',
  );
  _pending(
    registry,
    'the book id {string} was assigned at enqueue',
    'the book id {string} was assigned at enqueue',
  );
  _pending(
    registry,
    'positions and bookmarks are stored under {string}',
    'positions and bookmarks are stored under {string}',
  );
  _pending(
    registry,
    'the library book has the id {string}',
    'the library book has the id {string}',
  );
  _pending(
    registry,
    'the idempotency key {string} is submitted twice',
    'the idempotency key {string} is submitted twice',
  );
  _pending(
    registry,
    'the download file has the embedded title {string} and no embedded author',
    'the download file has the embedded title {string} and no embedded '
        'author',
  );
  _pending(
    registry,
    'the download supplies the title {string}, the author {string} and a cover '
        'image file',
    'the download supplies the title {string}, the author {string} and a '
        'cover image file',
  );
  _pending(
    registry,
    'the caller receives a failure with the reason {string}',
    'the caller receives a failure with the reason {string}',
  );
}
