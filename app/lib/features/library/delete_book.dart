import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/book_launcher_provider.dart';
import 'package:golpo/features/library/library_availability_providers.dart';
import 'package:golpo/features/library/library_providers.dart';

/// Deletes the book [bookId] from the library: the one path every delete
/// goes through, so none can forget a step (add-library design 14).
///
/// 1. The player unloads it when it is the loaded book (`BookLauncher.unload`:
///    playback stops, the position is saved, the mini player and the
///    notification go away).
/// 2. The repository deletes it (progress, files rows and chapters cascade).
/// 3. Its availability result is forgotten.
///
/// The delete UI with its confirmation, the removal of the audio files from
/// storage and the failure handling arrive with add-library task 3.12
/// (LIB-312), which calls this. For a folder, that task must unload a loaded
/// book inside it as well.
final deleteBookProvider = Provider<Future<void> Function(String bookId)>((
  ref,
) {
  return (bookId) async {
    await ref.read(bookLauncherProvider).unload(bookId);
    final repository = await ref.read(libraryRepositoryProvider.future);
    await repository.delete(bookId);
    final availability = await ref.read(libraryAvailabilityProvider.future);
    availability.forget(bookId);
  };
});
