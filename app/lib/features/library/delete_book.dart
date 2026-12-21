import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/book_launcher_provider.dart';
import 'package:golpo/features/library/library_availability_providers.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/platform/documents/document_access_provider.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';

/// The file system deletes remove files with: `dart:io` in the app, replaced
/// in tests (real file I/O never completes inside `testWidgets`).
final libraryFileSystemProvider = Provider<ImportFileSystem>(
  (ref) => const IoImportFileSystem(),
);

/// The core deleter over the open library, the storage root and the player.
final libraryDeleterProvider = FutureProvider<LibraryDeleter>((ref) async {
  return LibraryDeleter(
    repository: await ref.watch(libraryRepositoryProvider.future),
    resolver: await ref.watch(storageResolverProvider.future),
    fileSystem: ref.watch(libraryFileSystemProvider),
    launcher: ref.watch(bookLauncherProvider),
    documentAccess: ref.watch(documentAccessProvider),
  );
});

/// Deletes the book or folder [itemId] with its files: the one path every
/// delete goes through (add-library design 14), so none can forget a step.
///
/// Through [LibraryDeleter.delete]:
/// 1. the player unloads every affected book that is loaded
///    (`BookLauncher.unload`: playback stops, the position is saved, the mini
///    player and the notification go away), before any file is touched, so a
///    folder that holds the loaded book is covered;
/// 2. each book's audio directory is removed, then its row with its progress
///    and feature data, then its cover; a file that cannot be removed leaves
///    the book in the library and the result says which one;
/// 3. for a linked book nothing is deleted outside Golpo's storage; the
///    grants no remaining part uses are released after the commit (a failed
///    release is retried by the leftover sweep);
/// 4. the availability result of every deleted book is forgotten.
///
/// The list is a live query, so it refreshes by itself. The confirmation and
/// the failure message are `confirmAndDelete` in `delete_flow.dart`. The
/// missing-file dialog's "Remove from library" (add-library task 1.10) calls
/// this with the book id.
///
/// [alsoDeleteText] (add-companion-texts D12, off by default) deletes the
/// companion text of every removed book too; otherwise the text stays on the
/// device as an unlinked text.
final deleteBookProvider =
    Provider<Future<DeleteResult> Function(String id, {bool alsoDeleteText})>((
      ref,
    ) {
      return (id, {bool alsoDeleteText = false}) async {
        final deleter = await ref.read(libraryDeleterProvider.future);
        final result = await deleter.delete(id, alsoDeleteText: alsoDeleteText);
        final gone = switch (result) {
          DeleteCompleted(:final deletedBookIds) => deletedBookIds,
          DeleteCompletedWithLeftovers(:final deletedBookIds) => deletedBookIds,
          DeleteFailed(:final deletedBookIds) => deletedBookIds,
        };
        final availability = await ref.read(libraryAvailabilityProvider.future);
        for (final bookId in gone) {
          availability.forget(bookId);
        }
        return result;
      };
    });

/// The same path for a folder (a folder and everything in it).
final deleteFolderProvider = deleteBookProvider;

/// Retries the leftovers of earlier deletes once per run, after the first
/// frame (the database provider waits for it). A failure is not fatal: the
/// next start tries again.
final deleteLeftoverSweepProvider = FutureProvider<void>((ref) async {
  try {
    final deleter = await ref.watch(libraryDeleterProvider.future);
    await deleter.sweepLeftovers();
  } on Object {
    // Leftovers are removed on the next start.
  }
});
