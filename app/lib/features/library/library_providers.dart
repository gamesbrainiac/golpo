import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/platform/storage_root.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_db_io.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart'
    show pluginLibraryFeature;

// Data wiring of the Library tab: the database, the repository, the progress
// store and the storage root, all asynchronous so a screen can show a loading
// state. Tests override [storageRootProvider] and [libraryDatabaseProvider]
// (see `test/support/library_harness.dart`).

/// The storage root of the running app. Overridden in tests with a
/// [FixedStorageRoot].
final storageRootProvider = FutureProvider<StorageRoot>(
  (ref) => AppStorageRoot.resolve(),
);

/// Resolves stored relative paths against [storageRootProvider].
final storageResolverProvider = FutureProvider<StorageResolver>((ref) async {
  return StorageResolver(await ref.watch(storageRootProvider.future));
});

/// The open library database.
///
/// Opened lazily, and only after the first frame has been drawn
/// (`bootstrap` never reads this provider; `test/startup_test.dart` checks
/// the order). A failure to open surfaces as an error state of this provider;
/// the screens offer a retry that invalidates it.
///
/// Seam for task 1.8: a database from a newer app version or one whose
/// migration failed will open the library read-only instead of erroring; that
/// recovery mode replaces the error state the Library screens show today.
final libraryDatabaseProvider = FutureProvider<LibraryDatabase>((ref) async {
  await ref.watch(firstFrameProvider.future);
  final root = await ref.watch(storageRootProvider.future);
  final db = await ref.read(libraryDatabaseOpenerProvider)(root);
  if (!ref.mounted) {
    unawaited(db.close());
    return db;
  }
  ref.onDispose(() => unawaited(db.close()));
  return db;
});

/// Completes after the first frame has been drawn.
///
/// A post-frame callback rather than `endOfFrame`, which would schedule a
/// frame of its own.
final firstFrameProvider = FutureProvider<void>((ref) {
  final drawn = Completer<void>();
  SchedulerBinding.instance.addPostFrameCallback((_) {
    if (!drawn.isCompleted) drawn.complete();
  });
  return drawn.future;
});

/// The features that add their own tables to the library database: the
/// playback settings (`playback_settings`) and the plugin host (`plugin_*`,
/// design W4 of add-plugin-runtime). Built before the database is opened;
/// the same registry goes to the migration runner (through
/// [libraryDatabaseOpenerProvider]) and to the repository. A database made
/// before a feature was registered gets that feature's tables at the next
/// open (`test/features/plugins/host/plugin_feature_upgrade_test.dart`).
/// Test harnesses create those tables on their in-memory databases
/// themselves.
final Provider<LibraryFeatureRegistry> libraryFeatureRegistryProvider =
    Provider<LibraryFeatureRegistry>((ref) {
      return LibraryFeatureRegistry()
        ..register(
          playbackLibraryFeature(
            // Read when a backup is exported, long after the database opened.
            database: () => ref.read(libraryDatabaseProvider).requireValue,
          ),
        )
        ..register(pluginLibraryFeature())
        ..register(
          companionLibraryFeature(
            database: () => ref.read(libraryDatabaseProvider).requireValue,
          ),
        );
    });

/// Opens the library database file under a storage root.
typedef LibraryDatabaseOpener = Future<LibraryDatabase> Function(
  StorageRoot root,
);

/// Opens the database with drift's native executor on a background isolate,
/// so queries never run on the UI thread. Overridden in tests.
final libraryDatabaseOpenerProvider = Provider<LibraryDatabaseOpener>((ref) {
  final features = ref.watch(libraryFeatureRegistryProvider);
  return (root) async {
    if (root is! AppStorageRoot) {
      throw StateError('The library database needs an AppStorageRoot.');
    }
    // Prepared by the migration runner on first use; a database that cannot
    // be opened (newer schema, failed migration, corrupt) fails every query
    // with a LibraryOpenException. Task 1.8 shows the recovery screens.
    final db = openLibraryDatabase(root.databasePath, features: features);
    try {
      // Opens the file and runs the schema setup now, so an unreadable
      // database fails here rather than on the first screen query.
      await db.customSelect('SELECT 1').get();
    } on Object {
      // Not awaited: closing a connection that never opened can wait forever.
      unawaited(db.close().then((_) {}, onError: (Object _) {}));
      rethrow;
    }
    return db;
  };
});

/// The library repository over [libraryDatabaseProvider].
final libraryRepositoryProvider = FutureProvider<LibraryRepository>((
  ref,
) async {
  return DriftLibraryRepository(
    await ref.watch(libraryDatabaseProvider.future),
    features: ref.watch(libraryFeatureRegistryProvider),
  );
});

/// The playback progress store over [libraryDatabaseProvider].
final progressStoreProvider = FutureProvider<ProgressStore>((ref) async {
  final store = DriftProgressStore(
    await ref.watch(libraryDatabaseProvider.future),
  );
  ref.onDispose(() => unawaited(store.flush()));
  return store;
});

/// Reads a cover file; null when it does not exist or cannot be read.
typedef CoverFileReader = Future<Uint8List?> Function(String absolutePath);

/// Reads cover images from disk. Overridden in tests.
final coverFileReaderProvider = Provider<CoverFileReader>((ref) {
  return (absolutePath) async {
    try {
      final file = File(absolutePath);
      return await file.exists() ? await file.readAsBytes() : null;
    } on FileSystemException {
      return null;
    }
  };
});

/// The bytes of the cover at [coverPath] (relative to the storage root), or
/// null when there is none, so the row shows the typographic fallback.
final coverBytesProvider = FutureProvider.autoDispose
    .family<Uint8List?, String>((ref, coverPath) async {
      final resolver = await ref.watch(storageResolverProvider.future);
      final absolute = resolver.tryResolveStored(coverPath);
      if (absolute == null) return null;
      return ref.watch(coverFileReaderProvider)(absolute);
    });

/// The library's sort choice, kept in the settings store and shared by every
/// level. Reads the stored choice (the default until one is picked); [choose]
/// updates it at once and stores it.
final librarySortProvider =
    AsyncNotifierProvider<LibrarySortChoice, LibrarySort>(
      LibrarySortChoice.new,
    );

class LibrarySortChoice extends AsyncNotifier<LibrarySort> {
  @override
  Future<LibrarySort> build() async =>
      _preference(await ref.watch(libraryDatabaseProvider.future)).read();

  /// Applies [sort] now and stores it.
  Future<void> choose(LibrarySort sort) async {
    final db = await ref.read(libraryDatabaseProvider.future);
    state = AsyncData(sort);
    await _preference(db).write(sort);
  }

  LibrarySortPreference _preference(LibraryDatabase db) =>
      LibrarySortPreference(DriftSettingsStore(db));
}

/// The library's status filter, kept in the settings store like the sort and
/// shared by every level. [choose] updates it at once and stores it.
final libraryFilterProvider =
    AsyncNotifierProvider<LibraryFilterChoice, LibraryStatusFilter>(
      LibraryFilterChoice.new,
    );

class LibraryFilterChoice extends AsyncNotifier<LibraryStatusFilter> {
  @override
  Future<LibraryStatusFilter> build() async =>
      _preference(await ref.watch(libraryDatabaseProvider.future)).read();

  /// Applies [filter] now and stores it.
  Future<void> choose(LibraryStatusFilter filter) async {
    final db = await ref.read(libraryDatabaseProvider.future);
    state = AsyncData(filter);
    await _preference(db).write(filter);
  }

  LibraryFilterPreference _preference(LibraryDatabase db) =>
      LibraryFilterPreference(DriftSettingsStore(db));
}
