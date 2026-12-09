/// Real step definitions for importing a folder as a book (LIB-207).
///
/// Folders are built on disk in the scenario's sources directory with copies
/// of the audio fixture; the fake metadata reader answers per file name with
/// the durations a scenario names.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:image/image.dart' as img;
import 'package:test/test.dart';

import '../bdd/runner.dart' show findRepoRoot;
import 'library_import_pipeline_steps.dart';
import 'registry.dart';

const _folderName = 'Folder';

/// The audio fixture bytes every staged audio file is a copy of.
File get _fixture => File(
  '${findRepoRoot().path}/packages/golpo_core/test/fixtures/audio/tagged.mp3',
);

/// The names inside the double quotes of [text], in order.
List<String> _quoted(String text) => [
  for (final m in RegExp('"([^"]*)"').allMatches(text)) m[1]!,
];

/// Writes the file [name] below [dir]: audio names get the fixture bytes and
/// a fake-reader entry of [duration], images a real JPEG, anything else text.
void _stage(
  ImportWorld w,
  Directory dir,
  String name, {
  Duration duration = const Duration(minutes: 1),
}) {
  final path = '${dir.path}/$name';
  if (AudioFormat.fromExtension(name) != null) {
    _fixture.copySync(path);
    w.metadata[name] = AudioMetadata(
      format: AudioFormat.mp3,
      duration: duration,
    );
  } else if (name.endsWith('.jpg')) {
    File(path).writeAsBytesSync(
      Uint8List.fromList(
        img.encodeJpg(
          img.Image(width: 1500, height: 1500)
            ..clear(img.ColorRgb8(20, 120, 200)),
        ),
      ),
    );
  } else {
    File(path).writeAsStringSync('text');
  }
}

Directory _folder(ImportWorld w, [String name = _folderName]) =>
    Directory('${w.diskSources}/$name')..createSync(recursive: true);

FolderImportResult _result(ScenarioContext ctx) {
  final result = ctx['folderResult'];
  if (result is! FolderImportResult) {
    throw StateError('the folder has not been imported yet');
  }
  return result;
}

Future<BookDetails> _book(ScenarioContext ctx) async {
  final result = _result(ctx);
  expect(result.summary.imported, hasLength(1), reason: 'one book expected');
  final details = await ImportWorld.of(ctx).library.repo
      .getBook(result.summary.imported.single.bookId);
  return details!;
}

/// Registers the folder import steps.
void registerLibraryImportFolderSteps(StepRegistry registry) {
  registry
    ..define(RegExp(r'^a folder with the files (.+)$'), (ctx, args) {
      final w = ImportWorld.of(ctx);
      final dir = _folder(w);
      for (final name in _quoted(args[0]! as String)) {
        _stage(w, dir, name);
      }
      ctx['folderPath'] = dir.path;
    })
    ..define('a folder with {int} parts that last {int}, {int} and {int} '
        'minutes', (ctx, args) {
      final w = ImportWorld.of(ctx);
      expect(args[0], 3, reason: 'the step names three durations');
      final dir = _folder(w);
      for (var i = 0; i < 3; i++) {
        _stage(
          w,
          dir,
          'Part ${i + 1}.mp3',
          duration: Duration(minutes: args[i + 1]! as int),
        );
      }
      ctx['folderPath'] = dir.path;
    })
    ..define(
      'a folder with the subfolders {string} and {string} that each hold '
      'audio files',
      (ctx, args) {
        final w = ImportWorld.of(ctx);
        final dir = _folder(w, 'Shelf');
        for (final book in [args[0]! as String, args[1]! as String]) {
          final sub = Directory('${dir.path}/$book')..createSync();
          _stage(w, sub, '$book 1.mp3');
          _stage(w, sub, '$book 2.mp3');
        }
        ctx['folderPath'] = dir.path;
      },
    )
    ..define('the folder is imported', (ctx, args) async {
      final w = ImportWorld.of(ctx);
      const fs = IoImportFileSystem();
      final importer = FolderImporter(
        pipeline: w.pipeline(),
        repository: w.library.repo,
        lister: fs,
      );
      ctx['folderResult'] = await importer.importFolder(
        ctx['folderPath']! as String,
      );
    })
    ..define(RegExp(r'^the book plays the parts in the order (.+)$'), (
      ctx,
      args,
    ) async {
      final details = await _book(ctx);
      expect([
        for (final f in details.files) f.relativePath,
      ], _quoted(args[0]! as String));
    })
    ..define('the book has {int} parts', (ctx, args) async {
      expect((await _book(ctx)).files, hasLength(args[0]! as int));
    })
    ..define('the book cover is {string}', (ctx, args) async {
      final w = ImportWorld.of(ctx);
      final book = (await _book(ctx)).book;
      expect(book.coverPath, 'Covers/${book.id}.jpg');
      final source = File('${ctx['folderPath']}/${args[0]}').readAsBytesSync();
      final expected = reencodeCover(source)!;
      expect(
        File('${w.diskRoot}/${book.coverPath}').readAsBytesSync(),
        expected.bytes,
      );
    })
    ..define('the book duration is {int} minutes', (ctx, args) async {
      final details = await _book(ctx);
      final totalMs = details.files.fold<int>(0, (s, f) => s + f.durationMs);
      expect(totalMs, (args[0]! as int) * Duration.millisecondsPerMinute);
    })
    ..define('no book is created', (ctx, args) async {
      final w = ImportWorld.of(ctx);
      expect(_result(ctx).summary.imported, isEmpty);
      expect(await w.library.repo.listChildren(null), isEmpty);
    })
    ..define('the import reports that no audio was found', (ctx, args) {
      final result = _result(ctx);
      expect(result.noAudioFound, isTrue);
      expect(result.summary.rejected.single.reason.label, 'no audio found');
    })
    ..define('a library folder is created', (ctx, args) async {
      final w = ImportWorld.of(ctx);
      final ids = _result(ctx).createdFolderIds;
      expect(ids, hasLength(1));
      final folder = await w.library.repo.getItem(ids.single);
      expect(folder, isA<LibraryFolder>());
      expect(folder!.title, 'Shelf');
    })
    ..define('the library folder holds {int} books', (ctx, args) async {
      final w = ImportWorld.of(ctx);
      final children = await w.library.repo.listChildren(
        _result(ctx).createdFolderIds.single,
      );
      expect(children.whereType<LibraryBook>(), hasLength(args[0]! as int));
    });
}
