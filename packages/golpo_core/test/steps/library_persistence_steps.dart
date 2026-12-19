/// Step definitions for the library-persistence domain features.
///
/// Steps owned by a finished task are real (see `library_repository_world.dart`
/// for the repository ones); every other step throws until the task named by
/// the scenario's `@LIB-1xx` tag implements it.
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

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
  registry.define('a library of {int} books', (ctx, args) {
    throw UnimplementedError('a library of {int} books');
  });
  registry.define('the Library tab is opened', (ctx, args) {
    throw UnimplementedError('the Library tab is opened');
  });
  registry.define(
    'the first screen of rows is shown within one second and scrolling is smooth',
    (ctx, args) {
      throw UnimplementedError(
        'the first screen of rows is shown within one second and scrolling is smooth',
      );
    },
  );
  registry.define('the user searches in a library of {int} books', (ctx, args) {
    throw UnimplementedError('the user searches in a library of {int} books');
  });
  registry.define('results update without blocking typing', (ctx, args) {
    throw UnimplementedError('results update without blocking typing');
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
      throw UnimplementedError(
        'the user chose the theme mode with the app shell setting before the settings store existed',
      );
    },
  );
  registry.define('the app first starts with the settings store', (ctx, args) {
    throw UnimplementedError('the app first starts with the settings store');
  });
  registry.define(
    'the same theme mode is kept and stored in the settings store',
    (ctx, args) {
      throw UnimplementedError(
        'the same theme mode is kept and stored in the settings store',
      );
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
