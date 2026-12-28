/// Finding and keeping copies of one audiobook in a book (add-search-and-
/// downloads task 4.10, design D18).
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/book_launcher_provider.dart';
import 'package:golpo/features/library/delete_book.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/relocate_flow.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/platform/documents/document_access_provider.dart';
import 'package:golpo_core/golpo_core.dart';

/// The one keeper over the open library, the storage root and the player.
final bookCopyKeeperProvider = FutureProvider<BookCopyKeeper>((ref) async {
  final keeper = BookCopyKeeper(
    database: await ref.watch(libraryDatabaseProvider.future),
    repository: await ref.watch(libraryRepositoryProvider.future),
    resolver: await ref.watch(storageResolverProvider.future),
    fileSystem: ref.watch(libraryFileSystemProvider),
    features: ref.watch(libraryFeatureRegistryProvider),
    documents: ref.watch(documentAccessProvider),
    linkedReader: ref.watch(relocateLinkedReaderProvider),
    release: (bookId) async {
      // No player yet, so it holds no book.
      if (!ref.read(playbackEngineProvider.exists)) return () async {};
      final release = releaseFromEngine(
        await ref.read(playbackEngineProvider.future),
        launcher: ref.read(bookLauncherProvider),
      );
      return release(bookId);
    },
  );
  ref.onDispose(() => unawaited(keeper.dispose()));
  return keeper;
});

/// The books that hold copies the listener was not asked about, by id, live.
/// The first rows of the library start it, so it never delays the start; it
/// looks again when book files change (a download, an import).
final undecidedCopiesProvider = StreamProvider<Map<String, BookCopies>>((
  ref,
) async* {
  final keeper = await ref.watch(bookCopyKeeperProvider.future);
  yield* keeper.watchUndecided();
});

/// Deletes what a removed copy left when the app was killed, once per run.
final copyLeftoverSweepProvider = FutureProvider<void>((ref) async {
  try {
    await (await ref.watch(bookCopyKeeperProvider.future)).sweep();
  } on Object {
    // Tried again at the next start.
  }
});
