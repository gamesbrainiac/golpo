/// What the download pipeline is built from and what tests replace
/// ([DownloadsOptions]), and the one observed download store of the scope
/// (task 3.21 of add-search-and-downloads): the manager writes through it and
/// the player's `DownloadBookSource` reads its change feed, so a book that
/// plays while it downloads sees every file that completes.
///
/// Moved out of `downloads_composition.dart` so the player's providers can
/// read the store without importing the composition (which calls the player
/// for the hand-off to the library copy).
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/import/library_importer.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/platform/storage/free_space.dart';
import 'package:golpo/platform/storage/free_space_provider.dart';
import 'package:golpo_core/downloads_io.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:path/path.dart' as p;

/// The downloads directory inside the storage root, beside `Books/` and
/// `Covers/` (so it is private and excluded from platform backups).
const downloadsDirectoryName = 'Downloads';

/// What tests replace; production uses the defaults.
final class DownloadsOptions {
  const DownloadsOptions({
    this.transferPolicy = const SecureTransferPolicy(),
    this.clock = const SystemClock(),
    this.freeSpace,
    this.freeSpaceProbe,
    this.progressBytes = DownloadLimits.transferProgressBytes,
    this.metadataReader = const IsolateMetadataReader(TagMetadataReader()),
    this.interceptHandoff,
    this.partFiles = const IoPartFileSystem(),
  });

  /// Decides every connection (allowlist, HTTPS, private addresses).
  final TransferConnectionPolicy transferPolicy;

  /// The manager's, the engine's and the refresher's clock.
  final Clock clock;

  /// Free space on the device; null: unknown (storage never blocks). Wins
  /// over [freeSpaceProbe] (tests).
  final DownloadFreeSpaceProbe? freeSpace;

  /// The platform probe, measured at the storage root (task 3.39).
  final DeviceFreeSpace? freeSpaceProbe;

  /// The engine's progress step.
  final int progressBytes;

  /// Reads the tags of a handed-off book.
  final MetadataReader metadataReader;

  /// TEST ONLY: wraps the library's `addCompletedDownload` (to hold a
  /// hand-off open). Null in production.
  final AddCompletedDownload Function(AddCompletedDownload library)?
  interceptHandoff;

  /// Where the Dart engine writes part files; tests put a full disk here.
  final PartFileSystem partFiles;
}

/// The options of this scope. Tests override it.
final downloadsOptionsProvider = Provider<DownloadsOptions>(
  (ref) => DownloadsOptions(freeSpaceProbe: ref.watch(freeSpaceProbeProvider)),
);

/// Where the downloads of this scope live (`<storage root>/Downloads`).
final downloadPathsProvider = FutureProvider<DownloadPaths>((ref) async {
  final root = await ref.watch(storageRootProvider.future);
  return DownloadPaths(p.join(root.path, downloadsDirectoryName));
});

/// The clock of the download store's timestamps. Separate from
/// [downloadsOptionsProvider] so that opening the player never builds the
/// downloads options (which need the platform free-space probe). Tests that
/// replace the options clock replace this one too.
final downloadsStoreClockProvider = Provider<Clock>(
  (ref) => const SystemClock(),
);

/// The ONE download store of the scope, observed: the manager and the
/// Downloads tab use it, and the book source of the player follows its
/// changes. Closed with the scope.
final downloadsObservedStoreProvider = FutureProvider<ObservedDownloadStore>((
  ref,
) async {
  final database = await ref.watch(libraryDatabaseProvider.future);
  final store = ObservedDownloadStore(
    DriftDownloadStore(database, clock: ref.watch(downloadsStoreClockProvider)),
  );
  ref.onDispose(() => unawaited(store.close()));
  return store;
});
