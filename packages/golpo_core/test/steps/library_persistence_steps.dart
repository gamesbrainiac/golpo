/// Step definitions for the library-persistence domain features.
///
/// Steps owned by a finished task are real (see `library_repository_world.dart`
/// for the repository ones); every other step throws until the task named by
/// the scenario's `@LIB-1xx` tag implements it.
library;

import 'package:golpo_bdd/performance_budget.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/large_library.dart';
import 'library_availability_steps.dart';
import 'library_backup_import_steps.dart';
import 'library_backup_steps.dart';
import 'library_feature_steps.dart';
import 'library_linked_storage_steps.dart';
import 'library_migration_steps.dart';
import 'library_path_steps.dart';
import 'library_progress_steps.dart';
import 'library_repository_world.dart';
import 'library_storage_steps.dart' show checkNoNetworkRequest;
import 'registry.dart';

/// Registers the library-persistence steps.
void registerLibraryPersistenceSteps(StepRegistry registry) {
  registerLibraryRepositorySteps(registry);
  registerLibraryProgressSteps(registry);
  registerLibraryPathSteps(registry);
  registerLibraryMigrationSteps(registry);
  registerLibraryBackupSteps(registry);
  registerLibraryBackupImportSteps(registry);
  registerLibraryFeatureSteps(registry);
  registerLibraryLinkedStorageSteps(registry);
  registry.define('no network request is made', (ctx, args) {
    checkNoNetworkRequest(ctx, 'no network request is made');
  });
  registry.define('a library of {int} books', (ctx, args) async {
    final w = LibraryWorld.of(ctx);
    w.memo['largeLibrary'] = await seedLargeLibrary(
      w.db,
      books: args[0]! as int,
    );
    // Reopen the file, so the queries start on a cold connection.
    await w.relaunch();
  });
  registry.define('the Library tab is opened', (ctx, args) async {
    final w = LibraryWorld.of(ctx);
    final sort = await LibrarySortPreference(DriftSettingsStore(w.db)).read();
    final watch = Stopwatch()..start();
    final first = await w.repo.listChildrenSorted(null, sort, limit: 30);
    w.memo['firstScreen'] = first;
    w.memo['firstScreenTime'] = watch.elapsed;
    // Scrolling reads further pages one after another.
    watch
      ..reset()
      ..start();
    var pages = 0;
    for (var offset = 30; offset <= 300; offset += 30) {
      await w.repo.listChildrenSorted(null, sort, offset: offset, limit: 30);
      pages++;
    }
    w.memo['scrollTime'] = watch.elapsed ~/ pages;
  });
  registry.define(
    'the first screen of rows is shown within one second and scrolling is smooth',
    (ctx, args) async {
      final w = LibraryWorld.of(ctx);
      try {
        expect(w.memo['firstScreen'], hasLength(30));
        expect(
          w.memo['firstScreenTime'] as Duration,
          lessThan(budget(const Duration(seconds: 1))),
        );
        // Smooth scrolling: each further page well inside one 60 Hz frame
        // budget times ten (a page is read off the main isolate's frame).
        expect(
          w.memo['scrollTime'] as Duration,
          lessThan(budget(const Duration(milliseconds: 160))),
        );
      } finally {
        await w.dispose();
      }
    },
  );
  registry.define('the user searches in a library of {int} books', (
    ctx,
    args,
  ) async {
    final w = LibraryWorld.of(ctx);
    await seedLargeLibrary(w.db, books: args[0]! as int);
    await w.relaunch();
    final times = <Duration>[];
    var hits = 0;
    // Typing "the silent" one letter at a time, a search per keystroke.
    const typed = 'the silent';
    for (var n = 1; n <= typed.length; n++) {
      final watch = Stopwatch()..start();
      final found = await w.repo.searchLibrary(
        typed.substring(0, n),
        limit: 30,
      );
      times.add(watch.elapsed);
      hits = found.length;
    }
    w.memo['searchTimes'] = times;
    w.memo['searchHits'] = hits;
  });
  registry.define('results update without blocking typing', (ctx, args) async {
    final w = LibraryWorld.of(ctx);
    try {
      expect(w.memo['searchHits'], greaterThan(0));
      final slowest = (w.memo['searchTimes']! as List<Duration>).reduce(
        (a, b) => a > b ? a : b,
      );
      expect(slowest, lessThan(budget(const Duration(milliseconds: 250))));
    } finally {
      await w.dispose();
    }
  });
  registerLibraryAvailabilitySteps(registry);
  registry.define('the user changes the theme and relaunches', (
    ctx,
    args,
  ) async {
    final w = LibraryWorld.of(ctx);
    await DriftSettingsStore(w.db).setString('theme_mode', 'dark');
    await w.relaunch();
  });
  registry.define('the theme is retained', (ctx, args) async {
    final w = LibraryWorld.of(ctx);
    try {
      expect(await DriftSettingsStore(w.db).getString('theme_mode'), 'dark');
    } finally {
      await w.dispose();
    }
  });
  registry.define(
    'the user chose the theme mode with the app shell setting before the settings store existed',
    (ctx, args) {
      LibraryWorld.of(ctx).memo['legacyTheme'] = 'dark';
    },
  );
  registry.define('the app first starts with the settings store', (
    ctx,
    args,
  ) async {
    final w = LibraryWorld.of(ctx);
    await adoptLegacyThemeMode(
      DriftSettingsStore(w.db),
      w.memo['legacyTheme'] as String?,
    );
  });
  registry.define(
    'the same theme mode is kept and stored in the settings store',
    (ctx, args) async {
      final w = LibraryWorld.of(ctx);
      try {
        expect(await DriftSettingsStore(w.db).getString('theme_mode'), 'dark');
      } finally {
        await w.dispose();
      }
    },
  );
  registry.define('the store contains a setting key the app does not know', (
    ctx,
    args,
  ) async {
    final w = LibraryWorld.of(ctx);
    await w.db
        .into(w.db.settings)
        .insert(
          SettingsCompanion.insert(key: 'future.layout', value: '{"v":2}'),
        );
  });
  registry.define('it is ignored and kept intact', (ctx, args) async {
    final w = LibraryWorld.of(ctx);
    try {
      final store = DriftSettingsStore(w.db);
      await store.setString('theme_mode', 'light');
      await store.remove('theme_mode');
      expect(await store.readAll(), {'future.layout': '{"v":2}'});
    } finally {
      await w.dispose();
    }
  });
}
