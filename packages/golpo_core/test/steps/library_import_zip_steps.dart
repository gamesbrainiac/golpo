/// Real steps for the zip import scenarios (LIB-208) of
/// `features/library-import/import-zip-archives.feature`.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import '../bdd/runner.dart' show findRepoRoot;
import '../support/zip_fixtures.dart';
import 'library_import_pipeline_steps.dart';
import 'registry.dart';

/// Decimal gigabytes, as the platform storage settings count them.
const _gb = 1000000000;

Uint8List _mp3() => File(
  '${findRepoRoot().path}/packages/golpo_core/test/fixtures/audio/tagged.mp3',
).readAsBytesSync();

List<ZipFixtureEntry> _tracks(int count) => [
  for (var i = 1; i <= count; i++)
    ZipFixtureEntry('${i.toString().padLeft(2, '0')}.mp3', _mp3()),
];

/// The scenario's archive.
ZipSource _source(ScenarioContext ctx) =>
    ctx['zipSource'] as ZipSource? ??
    (throw StateError('a step must describe the zip archive first'));

void _writeZip(
  ScenarioContext ctx,
  String name,
  List<ZipFixtureEntry> entries,
) {
  final w = ImportWorld.of(ctx);
  final path = '${w.diskSources}/$name';
  final bytes = buildZip(entries);
  File(path).writeAsBytesSync(bytes);
  ctx['zipSource'] = ZipSource(
    displayName: name,
    sizeBytes: bytes.length,
    open: () => w.fileSystem.openRead(path),
  );
}

ZipImportResult _result(ScenarioContext ctx) =>
    ctx['zipResult'] as ZipImportResult? ??
    (throw StateError('the zip archive has not been imported yet'));

/// Registers the zip import steps.
void registerLibraryImportZipSteps(StepRegistry registry) {
  registry
    ..define('a zip archive with {int} mp3 files', (ctx, args) {
      ImportWorld.of(ctx).realReader = true;
      _writeZip(ctx, 'Book.zip', _tracks(args[0]! as int));
    })
    ..define(
      'a zip archive with {int} mp3 files and an entry whose path escapes the '
      'extraction directory',
      (ctx, args) {
        ImportWorld.of(ctx).realReader = true;
        _writeZip(ctx, 'Book.zip', [
          ..._tracks(args[0]! as int),
          ZipFixtureEntry('../../escaped.mp3', _mp3()),
        ]);
      },
    )
    ..define('a zip archive that cannot be read', (ctx, args) {
      // The first file extracts, the second's data is damaged: extraction
      // has started when the archive turns out unreadable.
      ImportWorld.of(ctx).realReader = true;
      _writeZip(ctx, 'Broken.zip', [
        ZipFixtureEntry('01.mp3', _mp3()),
        ZipFixtureEntry('02.mp3', _mp3(), corruptData: true),
      ]);
    })
    ..define('a zip archive that extracts to {int} GB', (ctx, args) {
      // Two stored entries declaring the size between them; the archive is
      // served sparsely, so its gigabytes never exist.
      final total = (args[0]! as int) * _gb;
      final zip = SparseZip({
        '01.mp3': total ~/ 2,
        '02.mp3': total - total ~/ 2,
      }, displayName: 'Big.zip');
      ctx
        ..['sparseZip'] = zip
        ..['zipSource'] = zip.source;
    })
    ..define('the free space is {int} GB', (ctx, args) {
      ctx['freeBytes'] = (args[0]! as int) * _gb;
    })
    ..define('the zip archive is imported', (ctx, args) async {
      final w = ImportWorld.of(ctx);
      final free = ctx['freeBytes'] as int?;
      final importer = ZipImporter(
        pipelineFor: (engine) => w.pipeline(copyEngine: engine),
        copyEngine: InProcessCopyEngine(w.fileSystem),
        repository: w.library.repo,
        fileSystem: w.fileSystem,
        lister: const IoImportFileSystem(),
        storageRoot: FixedStorageRoot(w.rootPath),
        inflater: createIoZipInflater,
        freeSpaceBytes: () async => free,
      );
      final result = await importer.importZip(
        _source(ctx),
        cancelToken: w.token,
      );
      ctx
        ..['zipResult'] = result
        ..['folderResult'] = result.folder;
      w.summary = result.summary;
    })
    ..define('the import reports that {int} entry was skipped', (ctx, args) {
      final result = _result(ctx);
      final n = args[0]! as int;
      expect(result.skippedEntries, hasLength(n));
      expect(result.skippedNote, '$n entry was skipped');
      final w = ImportWorld.of(ctx);
      final everything = Directory(w.diskRoot).parent.listSync(recursive: true);
      expect(
        everything.where((e) => e.path.endsWith('escaped.mp3')),
        isEmpty,
        reason: 'the unsafe entry was never written',
      );
    })
    ..define('no partial extracted files remain', (ctx, args) {
      final w = ImportWorld.of(ctx);
      expect(_result(ctx).extractionStarted, isTrue);
      expect([
        for (final e in Directory(w.diskRoot).listSync(recursive: true))
          if (e is File) e.path,
      ], isEmpty);
      expect(
        Directory('${w.diskRoot}/${ZipImportLayout.stagingDirectory}')
            .existsSync(),
        isFalse,
      );
    })
    ..define('the import reports the file name with the reason {string}', (
      ctx,
      args,
    ) {
      final result = _result(ctx);
      expect(
        [for (final r in result.summary.rejected) r.description],
        ['${result.archiveName}: ${args[0]}'],
      );
    })
    ..define('extraction does not start', (ctx, args) {
      final w = ImportWorld.of(ctx);
      final result = _result(ctx);
      expect(result.extractionStarted, isFalse);
      expect(result.summary.imported, isEmpty);
      expect(
        (ctx['sparseZip']! as SparseZip).bytesRead,
        lessThan(1024 * 1024),
        reason: 'only the headers are read',
      );
      expect(Directory(w.diskRoot).listSync(), isEmpty);
    })
    ..define('the import reports that {int} GB more space is needed', (
      ctx,
      args,
    ) {
      final shortfall = _result(ctx).spaceShortfall;
      expect(shortfall, isNotNull);
      expect(shortfall!.missingBytes, (args[0]! as int) * _gb);
      expect(shortfall.message, '${args[0]} GB more space is needed');
    });
}
