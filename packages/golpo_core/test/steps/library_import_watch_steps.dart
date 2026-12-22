/// Real steps for the watched-folder scenarios (LIB-214) of
/// `features/library-import/watched-folder-import.feature`.
///
/// The folder is a [FakeWatchedFolder] (files appear, grow and are removed on
/// demand) backed by real audio fixtures; the import is the real pipeline and
/// library. Time is a manual clock: nothing here sleeps.
library;

import 'dart:async';
import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library/testing.dart';
import 'package:test/test.dart';

import '../support/epub_convert_support.dart' show ConvertedEpub;
import 'downloads_steps.dart' show hasDownloadManager, relaunchDownloads;
import 'library_import_pipeline_steps.dart';
import 'registry.dart';

final class _TestTimer implements Timer {
  _TestTimer(this.at, this.action);
  final DateTime at;
  final void Function() action;
  bool active = true;

  @override
  void cancel() => active = false;

  @override
  bool get isActive => active;

  @override
  int get tick => 0;
}

/// Watcher state of one scenario.
final class WatchWorld {
  WatchWorld._(this.import);

  static WatchWorld of(ScenarioContext ctx) =>
      (ctx.state['watchWorld'] ??= WatchWorld._(ImportWorld.of(ctx)))
          as WatchWorld;

  final ImportWorld import;
  final FakeWatchedFolder folder = FakeWatchedFolder();
  final List<ImportSummary> summaries = [];
  final List<WatchedFolderStatus> statuses = [];
  FolderWatcher? watcher;
  bool android = false;
  bool folderChosen = true;

  /// The file the scenario makes grow, and its listed size.
  String? growing;

  DateTime _now = DateTime.utc(2026, 12, 19);
  final List<_TestTimer> _timers = [];

  Timer _timer(Duration delay, void Function() action) {
    final t = _TestTimer(_now.add(delay), action);
    _timers.add(t);
    return t;
  }

  /// The "app launches": a fresh watcher with no memory of earlier ones.
  Future<void> launch({bool foreground = true}) async {
    await watcher?.dispose();
    _timers.clear();
    final w = watcher = FolderWatcher(
      folder: android && !folderChosen ? null : folder,
      // A pipeline per import: the fake metadata table gains each dropped file.
      importer: (requests) => ImportBatch(import.pipeline(preflight: true)).run(
        requests,
        duplicateResolver: const FixedDuplicateResolver(DuplicateChoice.skip),
      ),
      now: () => _now,
      timers: _timer,
    );
    w.summaries.listen(summaries.add);
    w.statuses.listen(statuses.add);
    await w.start(foreground: foreground);
  }

  /// Puts [name] in the folder, backed by a real audio file.
  void drop(String name) {
    final path = import.diskSource(name);
    folder.put(name, size: File(path).lengthSync(), path: path);
  }

  /// Advances the clock by [by], one second at a time, running due scans to
  /// completion.
  Future<void> elapse(Duration by) async {
    for (var s = 0; s < by.inSeconds; s++) {
      _now = _now.add(const Duration(seconds: 1));
      for (final t in List.of(_timers)) {
        if (t.active && !t.at.isAfter(_now)) {
          t.active = false;
          t.action();
        }
      }
      await watcher?.whenIdle();
    }
  }

  void grow() {
    final name = growing;
    if (name == null) return;
    final current = folder.sizeOf(name) ?? 0;
    folder.resize(name, current + 100);
  }

  Future<List<String>> titles() async => [
    for (final item in await import.library.repo.listChildren(null)) item.title,
  ];

  Future<void> expectBookWithin(String title, int seconds) async {
    for (var s = 0; s < seconds; s++) {
      if ((await titles()).contains(title)) return;
      await elapse(const Duration(seconds: 1));
    }
    expect(await titles(), contains(title));
  }
}

/// Registers the watched-folder steps.
void registerLibraryImportWatchSteps(StepRegistry registry) {
  registry
    ..define('the app is not running', (ctx, args) async {
      WatchWorld.of(ctx);
    })
    ..define('the app is running in the foreground', (ctx, args) async {
      await WatchWorld.of(ctx).launch();
    })
    ..define('the platform is Android', (ctx, args) async {
      WatchWorld.of(ctx).android = true;
    })
    ..define('no watched folder has been chosen', (ctx, args) async {
      WatchWorld.of(ctx).folderChosen = false;
    })
    ..define('the app launches', (ctx, args) async {
      await WatchWorld.of(ctx).launch();
    })
    ..define('the app launches again', (ctx, args) async {
      // Shared with the downloads restart scenarios (task 3.13).
      if (hasDownloadManager(ctx)) return relaunchDownloads(ctx);
      await WatchWorld.of(ctx).launch();
      await WatchWorld.of(ctx).elapse(const Duration(seconds: 10));
    })
    ..define('the file {string} is copied into the watched folder', (
      ctx,
      args,
    ) async {
      WatchWorld.of(ctx).drop(args[0]! as String);
    })
    ..define('the file {string} appears in the watched folder', (
      ctx,
      args,
    ) async {
      WatchWorld.of(ctx).drop(args[0]! as String);
    })
    ..define('a book titled {string} appears in the library', (
      ctx,
      args,
    ) async {
      final title = (args[0]! as String).replaceAll(RegExp(r'\.[^.]+$'), '');
      await WatchWorld.of(ctx).expectBookWithin(title, 30);
    })
    ..define(
      'a book titled {string} appears in the library within {int} seconds',
      (ctx, args) async {
        await WatchWorld.of(ctx).expectBookWithin(
          (args[0]! as String).replaceAll(RegExp(r'\.[^.]+$'), ''),
          args[1]! as int,
        );
      },
    )
    ..define('the file {string} in the watched folder is still growing', (
      ctx,
      args,
    ) async {
      final w = WatchWorld.of(ctx);
      final name = args[0]! as String;
      w.drop(name);
      w.growing = name;
    })
    ..define('the watcher checks the folder', (ctx, args) async {
      final w = WatchWorld.of(ctx);
      for (var i = 0; i < 4; i++) {
        w.grow();
        await w.elapse(const Duration(seconds: 2));
      }
    })
    ..define('the file {string} is not imported yet', (ctx, args) async {
      final w = WatchWorld.of(ctx);
      expect(await w.titles(), isEmpty);
      expect(w.folder.contains(args[0]! as String), isTrue);
    })
    ..define('the file {string} stops growing', (ctx, args) async {
      WatchWorld.of(ctx).growing = null;
    })
    ..define('the file {string} in the watched folder was imported', (
      ctx,
      args,
    ) async {
      final w = WatchWorld.of(ctx);
      // Android tree access cannot delete the source, so a second launch
      // must be stopped by the remembered content hash.
      w.folder.removable = false;
      w.drop(args[0]! as String);
      await w.launch();
      await w.elapse(const Duration(seconds: 6));
      expect(await w.titles(), hasLength(1));
      w.summaries.clear();
    })
    ..define(
      'the file {string} is no longer in the watched folder or its content '
      'hash is remembered',
      (ctx, args) async {
        final w = WatchWorld.of(ctx);
        final gone = !w.folder.contains(args[0]! as String);
        final remembered = w.summaries.any((s) => s.skipped.isNotEmpty);
        expect(gone || remembered, isTrue);
      },
    )
    ..define('no folder is scanned', (ctx, args) async {
      final w = WatchWorld.of(ctx);
      await w.elapse(const Duration(seconds: 10));
      expect(w.folder.listings, 0);
      expect(w.watcher!.status, WatchedFolderStatus.noFolder);
    })
    ..define('no error is reported', (ctx, args) async {
      // Shared with the EPUB conversion scenarios (task 2.23): when an EPUB
      // was converted, no error means no failed chapter.
      final epub = ctx.state['textReader.epubConverted'];
      if (epub != null) {
        final result = (epub as ConvertedEpub).result;
        expect(result, isA<EpubContentConverted>());
        expect((result as EpubContentConverted).failures, isEmpty);
        return;
      }
      final w = WatchWorld.of(ctx);
      expect(w.summaries, isEmpty);
      expect(w.statuses, isNot(contains(WatchedFolderStatus.unavailable)));
    });
}
