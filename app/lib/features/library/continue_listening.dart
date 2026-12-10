import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/library_availability_providers.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/open_book.dart';
import 'package:golpo/features/library/widgets/continue_card.dart';
import 'package:golpo_core/golpo_core.dart' hide BookProgress;
import 'package:material_ui/material_ui.dart';

// The continue-listening card of the Library root (add-library spec,
// "Continue listening card"): the most recently played book that is not
// finished, or the next most recent one when that is finished or deleted;
// no such book means no card.

/// The book to continue, live: follows plays, finishing and deletion.
/// Reads the database, so it is built only after the first frame.
final continueBookProvider = StreamProvider.autoDispose<LibraryBook?>((
  ref,
) async* {
  final store = await ref.watch(progressStoreProvider.future);
  var first = true;
  LibraryBook? previous;
  await for (final book in store.watchLastPlayedBook()) {
    // Every progress write re-runs the query; only a change of book counts.
    if (first || book != previous) yield book;
    first = false;
    previous = book;
  }
});

/// How far [book] is along and how much audio is left, live.
final continueProgressProvider = StreamProvider.autoDispose
    .family<({double fraction, Duration? left}), LibraryBook>((
      ref,
      book,
    ) async* {
      final repo = await ref.watch(libraryRepositoryProvider.future);
      final store = await ref.watch(progressStoreProvider.future);
      final durationMs =
          (await repo.getBook(book.id))?.files
              .fold<int>(0, (sum, f) => sum + f.durationMs) ??
          0;
      await for (final stored in store.watchProgress(book.id)) {
        final position = stored?.positionMs ?? 0;
        yield (
          fraction: stored?.fraction(durationMs) ?? 0,
          left: durationMs <= 0
              ? null
              : Duration(
                  milliseconds: (durationMs - position).clamp(0, durationMs),
                ),
        );
      }
    });

/// The card at the top of the Library root; nothing while there is no book
/// to continue (or while the library is still opening).
class ContinueListening extends ConsumerWidget {
  const ContinueListening({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final book = ref.watch(continueBookProvider).value;
    if (book == null) return const SizedBox.shrink();
    final progress = ref.watch(continueProgressProvider(book)).value;
    final coverPath = book.coverPath;
    // Large text or a short window scrolls the card instead of overflowing.
    final maxHeight = MediaQuery.sizeOf(context).height * 0.4;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.only(bottom: GolpoSpacing.lg),
          child: ContinueCard(
            title: book.title,
            author: book.author,
            imageBytes: coverPath == null
                ? null
                : ref.watch(coverBytesProvider(coverPath)).value,
            fraction: progress?.fraction ?? 0,
            timeLeft: progress?.left,
            availability: ref.watch(bookAvailabilityProvider(book.id)).value,
            onResume: () =>
                unawaited(openBook(context, ref, book, resume: true)),
          ),
        ),
      ),
    );
  }
}
