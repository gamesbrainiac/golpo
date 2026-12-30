/// Data of the library-audiobook detail screen (task TXT-113).
library;

import 'package:flutter/widgets.dart' show Widget;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/companion_text/companion_text_card.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo_core/golpo_core.dart';

/// The details of the library book [bookId], live: the book, its files and
/// chapters. Re-read whenever its folder changes (an edit, a relocation),
/// and null once the book is gone (deleted while the screen is open).
final libraryBookDetailProvider = StreamProvider.autoDispose
    .family<BookDetails?, String>((ref, bookId) async* {
      final repo = await ref.watch(libraryRepositoryProvider.future);
      if (!ref.mounted) return;
      var details = await repo.getBook(bookId);
      yield details;
      if (details == null) return;
      await for (final _ in repo.watchChildren(details.book.parentId)) {
        details = await repo.getBook(bookId);
        yield details;
        if (details == null) return;
      }
    });

/// The stored progress of [bookId], live; null until anything is stored.
final libraryBookProgressProvider = StreamProvider.autoDispose
    .family<BookProgress?, String>((ref, bookId) async* {
      final store = await ref.watch(progressStoreProvider.future);
      yield* store.watchProgress(bookId);
    });

/// The Companion text card of [bookId] (add-companion-texts task 1.14); null
/// shows nothing. The screen's own `companionTextSlot` parameter wins when it
/// is given.
final libraryBookCompanionSlotProvider = Provider.family<Widget?, String>(
  (ref, bookId) => CompanionTextCard(bookId: bookId),
);

/// The details of [bookId] besides the title, with where each came from.
/// Read again whenever the book itself is.
final libraryBookMetadataProvider = FutureProvider.autoDispose
    .family<BookMetadata?, String>((ref, bookId) async {
      final repo = await ref.watch(libraryRepositoryProvider.future);
      // The book's own stream tells when a detail may have changed.
      ref.watch(libraryBookDetailProvider(bookId));
      return repo.getMetadata(bookId);
    });
