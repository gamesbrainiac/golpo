import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/platform/documents/document_access_provider.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_availability_io.dart';

// Missing-file detection for the Library tab: the one `LibraryAvailability`,
// the scan that fills it after launch, and the per-row state.

/// Checks files for the whole-library scan: on a worker isolate, so
/// thousands of files never block the UI isolate. Overridden in tests.
final scanExistenceCheckerProvider = Provider<FileExistenceChecker>(
  (ref) => const IsolateExistenceChecker(),
);

/// Checks the files of one book (on tap): in this isolate, which is cheap
/// for one book. Overridden in tests.
final bookExistenceCheckerProvider = Provider<FileExistenceChecker>(
  (ref) => const InProcessExistenceChecker(),
);

/// The missing-file tracker over the library. Like the database it is only
/// built after the first frame.
final libraryAvailabilityProvider = FutureProvider<LibraryAvailability>((
  ref,
) async {
  final availability = LibraryAvailability(
    await ref.watch(libraryRepositoryProvider.future),
    await ref.watch(storageResolverProvider.future),
    scanChecker: ref.watch(scanExistenceCheckerProvider),
    bookChecker: ref.watch(bookExistenceCheckerProvider),
    documents: ref.watch(documentAccessProvider),
  );
  ref.onDispose(() => unawaited(availability.dispose()));
  return availability;
});

/// Scans the whole library for missing files, once per run. Read after the
/// first frame (the Library screen starts it), never at startup: the
/// availability provider waits for the database, which waits for the first
/// frame. A failed scan is not fatal; the next start and every tap check
/// again.
final libraryAvailabilityScanProvider = FutureProvider<void>((ref) async {
  try {
    final availability = await ref.watch(libraryAvailabilityProvider.future);
    await availability.scanAll();
  } on Object {
    // Rows stay "available" until a tap checks the book.
  }
});

/// What is known about the files of [bookId], live; null while it was never
/// checked (shown as available).
final bookAvailabilityProvider = StreamProvider.autoDispose
    .family<BookAvailability?, String>((ref, bookId) async* {
      // A tile that scrolled away before this started is gone with its ref.
      if (!ref.mounted) return;
      final availability = await ref.watch(libraryAvailabilityProvider.future);
      if (!ref.mounted) return;
      yield* availability.watchBook(bookId);
    });
