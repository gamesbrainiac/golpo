import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/widgets/book_highlight.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo_core/golpo_core.dart' hide BookProgress;

// The highlighted book of the library (add-library spec, "Highlighted book"):
// the one loaded in the player, else the most recently played one that is not
// finished. No such book means no highlighted tile.
//
// The engine reports a position several times a second. Everything here
// selects what the shelf needs, so a new position alone notifies no tile but
// the highlighted one.

/// The highlighted book: its id, how it is shown, and the book itself once
/// it is read (it may sit in any folder).
typedef HighlightedBook = ({
  String id,
  BookHighlight highlight,
  LibraryBook? book,
});

/// The most recently played book that is not finished, live: follows plays,
/// finishing, edits and deletion. Reads the database, so it answers only
/// after the first frame.
final lastUnfinishedBookProvider = StreamProvider.autoDispose<LibraryBook?>((
  ref,
) async* {
  final store = await ref.watch(progressStoreProvider.future);
  if (!ref.mounted) return;
  // Every progress write runs the query again; the provider drops equal books.
  await for (final book in store.watchLastPlayedBook()) {
    yield book;
  }
});

/// The book in the player and whether it sounds; null without one, and until
/// something else made the engine (the shelf never does).
final _loadedBookProvider = Provider.autoDispose<({String id, bool playing})?>((
  ref,
) {
  if (!ref.watch(playbackEngineProvider.exists)) return null;
  return ref.watch(
    playbackStateProvider.select((state) {
      final now = state.value;
      final id = now?.bookId;
      if (now == null || id == null) return null;
      // Waiting for a download is silence; a short buffering is not a
      // change the listener made.
      final playing =
          now.status == PlaybackStatus.playing ||
          now.status == PlaybackStatus.buffering;
      return (id: id, playing: playing);
    }),
  );
});

/// The library book with an id, live; null when the library has none (a book
/// that plays while it downloads, or one just deleted).
final _libraryBookProvider = StreamProvider.autoDispose
    .family<LibraryBook?, String>((ref, id) async* {
      final repo = await ref.watch(libraryRepositoryProvider.future);
      var moved = true;
      while (moved && ref.mounted) {
        // The library closing ends the stream below, and this one with it.
        moved = false;
        final item = await repo.getItem(id);
        if (item is! LibraryBook) {
          yield null;
          return;
        }
        await for (final siblings in repo.watchChildren(item.parentId)) {
          final now = siblings.where((i) => i.id == id).firstOrNull;
          if (now is LibraryBook) {
            yield now;
            continue;
          }
          // Moved or deleted. Said before this stream is left, so a deleted
          // book is not highlighted a moment longer than it is listed.
          final elsewhere = await repo.getItem(id);
          if (elsewhere is! LibraryBook) {
            yield null;
            return;
          }
          yield elsewhere;
          moved = true;
          break;
        }
      }
    });

/// Whether the book with an id is finished, live.
final _bookFinishedProvider = StreamProvider.autoDispose.family<bool, String>((
  ref,
  id,
) async* {
  final store = await ref.watch(progressStoreProvider.future);
  if (!ref.mounted) return;
  await for (final stored in store.watchProgress(id)) {
    yield stored?.finished ?? false;
  }
});

/// The highlighted book, or null.
///
/// The book in the player wins. When it is finished and silent, or the
/// library does not have it, the last unfinished book takes over, so there
/// is always something to go on with.
final highlightedBookProvider = Provider.autoDispose<HighlightedBook?>((ref) {
  final loaded = ref.watch(_loadedBookProvider);
  if (loaded != null) {
    final book = ref.watch(_libraryBookProvider(loaded.id));
    final gone = book.hasValue && book.value == null;
    final done =
        !loaded.playing &&
        (ref.watch(_bookFinishedProvider(loaded.id)).value ?? false);
    if (!gone && !done) {
      return (
        id: loaded.id,
        highlight: loaded.playing
            ? BookHighlight.playing
            : BookHighlight.continueListening,
        book: book.value,
      );
    }
  }
  final last = ref.watch(lastUnfinishedBookProvider).value;
  if (last == null) return null;
  return (id: last.id, highlight: BookHighlight.continueListening, book: last);
});

/// How the book with an id is highlighted; null for every other book.
final bookHighlightProvider = Provider.autoDispose
    .family<BookHighlight?, String>(
      (ref, id) => ref.watch(
        highlightedBookProvider.select(
          (book) => book?.id == id ? book?.highlight : null,
        ),
      ),
    );

/// How far the player is in the book with an id, 0 to 1 in steps of a
/// thousandth (finer than the progress bar shows); null when another book is
/// loaded. Watched only by the tile of the playing book: the stored progress
/// of every other tile is what counts.
final livePlaybackFractionProvider = Provider.autoDispose
    .family<double?, String>((ref, id) {
      if (!ref.watch(playbackEngineProvider.exists)) return null;
      return ref.watch(
        playbackStateProvider.select((state) {
          final now = state.value;
          final total = now?.total.inMilliseconds ?? 0;
          if (now == null || now.bookId != id || total <= 0) return null;
          final share = now.position.inMilliseconds / total;
          return (share.clamp(0.0, 1.0) * 1000).floor() / 1000;
        }),
      );
    });
