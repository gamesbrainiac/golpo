/// Steps of `features/library-persistence/missing-files.feature` for partial
/// books and the background check (LIB-109).
library;

import 'dart:async';
import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_availability_io.dart';
import 'package:test/test.dart';

import 'library_repository_world.dart';
import 'registry.dart';

/// Remembers which isolate answered each batch.
final class _RecordingChecker implements FileExistenceChecker {
  final List<String?> workers = [];

  @override
  Future<ExistenceReport?> check(
    List<String> paths, {
    ImportCancelToken? cancelToken,
  }) async {
    final report = await const IsolateExistenceChecker().check(
      paths,
      cancelToken: cancelToken,
    );
    if (report != null) workers.add(report.workerName);
    return report;
  }
}

final class _Disk {
  _Disk() : dir = Directory.systemTemp.createTempSync('golpo_bdd_avail_');

  final Directory dir;
  late final String root = dir.resolveSymbolicLinksSync();
  late final StorageResolver resolver = StorageResolver(FixedStorageRoot(root));
  final recorder = _RecordingChecker();
  Future<ScanOutcome>? scan;
  LibraryAvailability? availability;
  bool listShownBeforeScanEnded = false;

  Future<void> addBook(LibraryWorld w, String id, int parts) async {
    await w.repo.createBook(
      NewBook(
        id: id,
        title: id,
        files: [
          for (var i = 1; i <= parts; i++)
            NewBookFile(relativePath: 'part$i.mp3', durationMs: 1000),
        ],
      ),
    );
    for (var i = 1; i <= parts; i++) {
      File('$root/Books/$id/part$i.mp3')
        ..createSync(recursive: true)
        ..writeAsBytesSync([1, 2, 3]);
    }
  }
}

_Disk _diskOf(ScenarioContext ctx) =>
    (ctx.state['availabilityDisk'] ??= _Disk()) as _Disk;

Future<void> _cleanUp(ScenarioContext ctx) async {
  final disk = _diskOf(ctx);
  await disk.availability?.dispose();
  disk.dir.deleteSync(recursive: true);
  await LibraryWorld.of(ctx).dispose();
}

/// Registers the missing-file detection steps.
void registerLibraryAvailabilitySteps(StepRegistry registry) {
  registry
    ..define('one part of a multi-file book is missing', (ctx, args) async {
      final w = LibraryWorld.of(ctx);
      final disk = _diskOf(ctx);
      await disk.addBook(w, 'serial', 3);
      File('${disk.root}/Books/serial/part2.mp3').deleteSync();
      final availability = disk.availability = LibraryAvailability(
        w.repo,
        disk.resolver,
        scanChecker: const IsolateExistenceChecker(),
      );
      expect(await availability.scanAll(), ScanOutcome.completed);
    })
    ..define('the book is flagged partial and available parts remain listed', (
      ctx,
      args,
    ) async {
      final w = LibraryWorld.of(ctx);
      try {
        final result = _diskOf(ctx).availability!.availabilityOf('serial')!;
        expect(result.status, AvailabilityStatus.partial);
        expect(result.missingFileIndexes, [1]);
        final details = await w.repo.getBook('serial');
        expect(
          [for (final f in details!.files) f.index],
          [0, 1, 2],
          reason: 'every part stays listed; only the status says which is gone',
        );
        expect(
          [
            for (final f in details.files)
              if (!result.missingFileIndexes.contains(f.index)) f.index,
          ],
          [0, 2],
        );
      } finally {
        await _cleanUp(ctx);
      }
    })
    ..define('the library holds many books', (ctx, args) async {
      final w = LibraryWorld.of(ctx);
      final disk = _diskOf(ctx);
      for (var i = 0; i < 60; i++) {
        await disk.addBook(w, 'book$i', 3);
      }
      File('${disk.root}/Books/book5/part1.mp3').deleteSync();
      final availability = disk.availability = LibraryAvailability(
        w.repo,
        disk.resolver,
        scanChecker: disk.recorder,
        batchFiles: 50,
      );
      final scan = disk.scan = availability.scanAll();
      var scanDone = false;
      unawaited(scan.whenComplete(() => scanDone = true));
      // The list is read while the scan is still running.
      final list = await w.repo.listChildren(null);
      expect(list, hasLength(60));
      disk.listShownBeforeScanEnded = !scanDone;
    })
    ..define(
      'the missing-file check runs in the background and the list appears immediately',
      (ctx, args) async {
        final disk = _diskOf(ctx);
        try {
          expect(disk.listShownBeforeScanEnded, isTrue);
          expect(await disk.scan, ScanOutcome.completed);
          expect(disk.recorder.workers, isNotEmpty);
          expect(disk.recorder.workers.toSet(), {availabilityIsolateName});
          expect(
            disk.availability!.availabilityOf('book5')!.status,
            AvailabilityStatus.partial,
          );
        } finally {
          await _cleanUp(ctx);
        }
      },
    );
}
