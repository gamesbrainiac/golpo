/// Restoring the last book after the process was killed (or on any launch).
library;

import 'playback_engine.dart';
import 'playback_state.dart';
import 'playback_store.dart';

/// What [PlaybackRestorer.restore] did.
enum RestoreOutcome {
  /// The last book is loaded in the engine, paused at its saved position
  /// and speed.
  restored,

  /// The last book is loaded but could not be opened (its files are
  /// missing): the engine shows the error with Retry, as a tap on the book
  /// would. (Also a delete that lands between the store read and the open:
  /// the store read normally catches deleted books, see [bookGone].)
  restoredWithError,

  /// No book was ever played (or every played book is finished): nothing
  /// is loaded.
  noLastBook,

  /// The last played book no longer exists (deleted): nothing is loaded.
  bookGone,

  /// The last played book is marked finished: nothing is loaded.
  finished,

  /// The store could not be read: nothing is loaded.
  storeFailed,

  /// A book was already requested of the engine (the user tapped one, or a
  /// media button started one) before the restore could load: the user's
  /// choice stands and nothing is restored.
  superseded,
}

/// Puts the last played book back into the engine after the process was
/// killed, paused, so one tap (or one press of play on a headset or the
/// media notification) resumes it.
///
/// | Case | Outcome | Engine |
/// |---|---|---|
/// | last book exists, files present | [RestoreOutcome.restored] | loaded, `ready` (paused) at the saved position and speed |
/// | last book exists, files missing | [RestoreOutcome.restoredWithError] | `error` (missing files, Retry), as a tap would show |
/// | no book ever played, or only finished ones | [RestoreOutcome.noLastBook] | untouched (idle) |
/// | last book deleted (the store no longer knows it) | [RestoreOutcome.bookGone] | untouched (idle) |
/// | last book marked finished | [RestoreOutcome.finished] | untouched (idle) |
/// | store read fails (either read) | [RestoreOutcome.storeFailed] | untouched (idle) |
/// | a book was requested before the restore loads | [RestoreOutcome.superseded] | untouched by the restore |
///
/// **What is restored**: the book, its position and its speed: exactly what
/// [PlaybackEngine.load] reads from the store. Nothing else.
///
/// **What is not restored** (spec "Sleep timer is not restored"): the sleep
/// timer lives only in memory, in the engine's isolate, and is never written
/// to the store, so a new process starts without one; the restore creates
/// none.
///
/// **No writes.** Restoring never moves the saved position and never changes
/// the "last played" order: [PlaybackEngine.load] writes nothing (it opens
/// the position saver at the stored position), and a smart rewind is only
/// applied by the first `play`, from the pause time that was stored with
/// the position, so it counts the time the process was dead.
///
/// **Never throws**: every failure becomes an outcome, so it can run beside
/// startup.
final class PlaybackRestorer {
  /// Creates the restorer for [engine], reading [store].
  PlaybackRestorer({required this.engine, required this.store});

  /// The engine the book is loaded into.
  final PlaybackEngine engine;

  /// Where the last book, its position and its speed are read.
  final PlaybackStore store;

  /// Loads the last played book, paused. See the class table.
  Future<RestoreOutcome> restore() async {
    if (engine.loadRequested) return RestoreOutcome.superseded;
    final String? bookId;
    final SavedPlayback? saved;
    try {
      bookId = await store.lastPlayedBookId();
      if (bookId == null) return RestoreOutcome.noLastBook;
      saved = await store.load(bookId);
    } on Object {
      return RestoreOutcome.storeFailed;
    }
    if (saved == null) return RestoreOutcome.bookGone;
    if (saved.finished) return RestoreOutcome.finished;
    // Checked in the same synchronous step as the load: a load requested
    // while the store was read wins.
    if (engine.loadRequested) return RestoreOutcome.superseded;
    await engine.load(bookId);
    final state = engine.state;
    if (state.bookId != bookId) return RestoreOutcome.superseded;
    // An error (missing files; or, in the narrow race of a delete between
    // the store read and the open, an unknown book) stays visible with what
    // it offers, as a tap on the book would show it.
    return state.status == PlaybackStatus.error
        ? RestoreOutcome.restoredWithError
        : RestoreOutcome.restored;
  }
}
