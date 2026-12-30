import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/import/import_flow.dart';
import 'package:golpo/features/library/import/library_importer.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/platform/documents/document_access_provider.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';

// The one-time reading of narrator, series and ISBN from the files of the
// books that were there before Golpo kept those details
// (complete-book-details task 2.3).

/// How the tags of the existing books are read. Overridden in tests.
final fileDetailsReaderProvider = Provider<MetadataReader>(
  (ref) => const IsolateMetadataReader(TagMetadataReader()),
);

/// Reads the files of the books that are not done yet, a few at a time and
/// never while a book is being imported, once per run. Read after the first
/// frame (the Library screen starts it): the database it needs waits for the
/// frame, and nothing here may delay it or the player. A failure is not
/// fatal; books not done are tried again on the next start.
final fileDetailsBackfillProvider = FutureProvider<void>((ref) async {
  try {
    final backfill = FileDetailsBackfill(
      repository: await ref.watch(libraryRepositoryProvider.future),
      resolver: await ref.watch(storageResolverProvider.future),
      settings: DriftSettingsStore(
        await ref.watch(libraryDatabaseProvider.future),
      ),
      reader: ref.watch(fileDetailsReaderProvider),
      documents: ref.read(documentAccessProvider),
      linkedReader: const FdLinkedDocumentReader(),
      untilFree: () => _untilNoImport(ref),
    );
    final stop = ImportCancelToken();
    ref.onDispose(stop.cancel);
    await backfill.run(cancelToken: stop);
  } on Object {
    // The books stay as they are until the next start.
  }
});

/// Completes when no import is running: at once when none is, else on the
/// change that ends it. No timer is involved.
Future<void> _untilNoImport(Ref ref) {
  if (!ref.mounted || !ref.read(importFlowProvider).busy) {
    return Future.value();
  }
  final done = Completer<void>();
  final sub = ref.listen(importFlowProvider, (_, next) {
    if (!next.busy && !done.isCompleted) done.complete();
  });
  ref.onDispose(() {
    if (!done.isCompleted) done.complete();
  });
  return done.future.whenComplete(sub.close);
}
