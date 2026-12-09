/// Real step definitions backed by a per-scenario library database.
///
/// The database lives in a temp directory so "force-quit and relaunch" means
/// closing it and opening the same file again. Each scenario gets its own
/// [LibraryWorld] (created on first use, stored in the scenario context).
library;

import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import 'fake_timers.dart';
import 'registry.dart';

/// The database file, repository and bookkeeping of one scenario.
class LibraryWorld {
  LibraryWorld._(this._dir) : _file = File('${_dir.path}/library.sqlite') {
    _open();
  }

  /// The world of [ctx], created on first use.
  static LibraryWorld of(ScenarioContext ctx) {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    return (ctx.state['libraryWorld'] ??= LibraryWorld._(
          Directory.systemTemp.createTempSync('golpo_bdd_lib_'),
        ))
        as LibraryWorld;
  }

  final Directory _dir;
  final File _file;
  late LibraryDatabase db;
  late DriftLibraryRepository repo;
  late DriftProgressStore store;

  /// Fake timers driving the progress store's write debounce.
  FakeTimers timers = FakeTimers();

  /// The progress store's clock; steps move it to place events in time.
  DateTime now = DateTime(2026, 12, 9, 12);

  /// Named values remembered between steps.
  final Map<String, Object?> memo = {};

  void _open({WriteStepHook? hook}) {
    db = LibraryDatabase(NativeDatabase(_file));
    repo = DriftLibraryRepository(db, writeStepHook: hook);
    timers = FakeTimers();
    store = DriftProgressStore(db, clock: () => now, timers: timers.create);
  }

  /// Closes the database and opens the same file again (an app restart).
  Future<void> relaunch() async {
    // Backgrounding flushes pending positions before the process ends.
    await store.close();
    await db.close();
    _open();
  }

  /// Opens the database with a repository that dies after [step].
  Future<void> relaunchCrashingAfter(String step) async {
    await db.close();
    _open(
      hook: (s) {
        if (s == step) throw StateError('app killed after $s');
      },
    );
  }

  /// Closes the database and removes the temp directory.
  Future<void> dispose() async {
    await db.close();
    if (_dir.existsSync()) _dir.deleteSync(recursive: true);
  }

  /// The whole tree as `parent/title@order` lines, depth first.
  Future<List<String>> outline([String? parentId, String prefix = '']) async {
    final lines = <String>[];
    for (final item in await repo.listChildren(parentId)) {
      lines.add('$prefix${item.title}@${item.sortOrder}');
      if (item is LibraryFolder) {
        lines.addAll(await outline(item.id, '$prefix${item.title}/'));
      }
    }
    return lines;
  }
}

/// Registers the steps backed by [LibraryRepository].
void registerLibraryRepositorySteps(StepRegistry registry) {
  registry.define('a library with nested folders and edited titles', (
    ctx,
    args,
  ) async {
    final w = LibraryWorld.of(ctx);
    final series = await w.repo.createFolder(title: 'Series');
    final inner = await w.repo.createFolder(
      title: 'Inner',
      parentId: series.id,
    );
    final first = await w.repo.createBook(
      NewBook(
        title: 'Original',
        parentId: series.id,
        files: const [NewBookFile(relativePath: 'a.mp3', durationMs: 1000)],
      ),
    );
    await w.repo.createBook(NewBook(title: 'Deep', parentId: inner.id));
    await w.repo.createBook(const NewBook(title: 'Loose'));
    await w.repo.rename(first.id, 'Édited Title');
    await w.repo.reorder(series.id, [first.id, inner.id]);
    await w.repo.reorder(null, [
      for (final i in (await w.repo.listChildren(null)).reversed) i.id,
    ]);
    w.memo['outline'] = await w.outline();
  });

  registry.define('the app is force-quit and relaunched', (ctx, args) async {
    await LibraryWorld.of(ctx).relaunch();
  });

  registry.define('the same structure, titles and order are shown', (
    ctx,
    args,
  ) async {
    final w = LibraryWorld.of(ctx);
    try {
      final expected = w.memo['outline']! as List<String>;
      expect(expected, isNotEmpty);
      expect(expected, contains('Series/Édited Title@0'));
      expect(await w.outline(), expected);
    } finally {
      await w.dispose();
    }
  });

  registry.define('the app is killed while a library change is being saved', (
    ctx,
    args,
  ) async {
    final w = LibraryWorld.of(ctx);
    await w.repo.createBook(const NewBook(title: 'Existing'));
    w.memo['before'] = await w.outline();
    await w.relaunchCrashingAfter('files-inserted');
    await expectLater(
      w.repo.createBook(
        const NewBook(
          title: 'Half saved',
          files: [
            NewBookFile(relativePath: 'a.mp3'),
            NewBookFile(relativePath: 'b.mp3'),
          ],
          chapters: [NewBookChapter(title: 'c', startMs: 0, endMs: 1)],
        ),
      ),
      throwsStateError,
    );
    // The process dies here: nothing is closed gracefully by the app, the
    // next launch opens the file again.
    await w.relaunch();
  });

  registry.define(
    'on relaunch the library reflects either the whole change or none of it',
    (ctx, args) async {
      final w = LibraryWorld.of(ctx);
      try {
        final before = w.memo['before']! as List<String>;
        final after = await w.outline();
        if (after.length == before.length) {
          expect(after, before);
          expect(await w.db.select(w.db.bookParts).get(), isEmpty);
          expect(await w.db.select(w.db.chapters).get(), isEmpty);
        } else {
          expect(after, [...before, 'Half saved@${before.length}']);
          expect(await w.db.select(w.db.bookParts).get(), hasLength(2));
          expect(await w.db.select(w.db.chapters).get(), hasLength(1));
        }
      } finally {
        await w.dispose();
      }
    },
  );

  registry.define('a book is renamed and moved to another folder', (
    ctx,
    args,
  ) async {
    final w = LibraryWorld.of(ctx);
    final from = await w.repo.createFolder(title: 'From');
    final to = await w.repo.createFolder(title: 'To');
    final book = await w.repo.createBook(
      NewBook(title: 'Old name', parentId: from.id),
    );
    await w.db
        .into(w.db.progress)
        .insert(
          ProgressCompanion.insert(
            bookId: book.id,
            positionMs: const Value(4321),
          ),
        );
    w.memo['bookId'] = book.id;
    w.memo['toId'] = to.id;
    await w.repo.rename(book.id, 'New name');
    await w.repo.move(book.id, newParentId: to.id);
  });

  registry.define('its identifier and progress are unchanged', (
    ctx,
    args,
  ) async {
    final w = LibraryWorld.of(ctx);
    try {
      final id = w.memo['bookId']! as String;
      final item = await w.repo.getItem(id);
      expect(item, isNotNull);
      expect(item!.id, id);
      expect(item.title, 'New name');
      expect(item.parentId, w.memo['toId']);
      final progress = await w.db.select(w.db.progress).getSingle();
      expect(progress.bookId, id);
      expect(progress.positionMs, 4321);
    } finally {
      await w.dispose();
    }
  });
}
