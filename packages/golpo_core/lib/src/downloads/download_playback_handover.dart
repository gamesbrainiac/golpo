/// The switch of a book playing from its staged download to the library
/// copy at hand-off (add-search-and-downloads task 3.15; design D14: "at
/// hand-off the library moves the files and the source is swapped by book
/// id"; downloads spec "Seamless library switch").
///
/// Ordering: the library deletes the staged files right after it commits the
/// book, before the manager learns of the confirmation. Waiting for the
/// manager's `finished` state would leave the player pointing at deleted
/// staged paths in between (a file not yet opened, or a reload, would then
/// fail). So the switch runs inside the hand-off: the audiobook handler's
/// `onLibraryCommitted` calls [DownloadPlaybackHandover.libraryCommitted],
/// which the library awaits after the commit and before it deletes anything.
///
/// Wiring:
/// `AudiobookHandoffHandler(..., onLibraryCommitted: handover.libraryCommitted)`.
library;

import 'dart:async';

import '../../playback/book_source.dart';
import '../../playback/clock.dart';
import '../../playback/playback_engine.dart';
import 'download_book_source.dart' show DownloadPlaybackStrings;
import 'download_limits.dart';

/// What one switch came to.
final class PlaybackHandoverResult {
  const PlaybackHandoverResult({
    required this.bookId,
    required this.switched,
    this.message,
  });

  /// The book that was handed to the library.
  final String bookId;

  /// Whether the player now plays the library copy.
  final bool switched;

  /// What to show when it did not switch (the player paused);
  /// [DownloadPlaybackStrings.switchFailed].
  final String? message;
}

/// Moves the engine onto the library copy of a handed-off book it plays.
final class DownloadPlaybackHandover {
  /// [librarySource] gives the source to switch to (the library's, or a
  /// `DownloadBookSource` wrapping it, which already answers from the
  /// library for a committed book and keeps serving other downloads).
  DownloadPlaybackHandover({
    required this._engine,
    required this._librarySource,
    required this._clock,
  });

  final PlaybackEngine _engine;
  final BookSource Function() _librarySource;
  final Clock _clock;
  final StreamController<PlaybackHandoverResult> _results =
      StreamController.broadcast();

  /// One result per switch attempted (a handed-off book that was loaded).
  Stream<PlaybackHandoverResult> get results => _results.stream;

  /// Closes [results].
  Future<void> dispose() => _results.close();

  /// The library committed [bookId] and is about to delete its staged files.
  /// When the engine has that book loaded it is moved onto the library copy
  /// (position and play state kept). When the engine refuses the switch, or
  /// it takes longer than [DownloadLimits.playbackHandoverTimeout], the
  /// engine pauses instead of playing files that are being deleted, and the
  /// result carries [DownloadPlaybackStrings.switchFailed]. Never throws.
  Future<void> libraryCommitted(String bookId) async {
    if (_engine.state.bookId != bookId) return;
    var switched = false;
    try {
      switched = await _withTimeout(_engine.replaceSource(_librarySource()));
    } on Object {
      switched = false;
    }
    if (!switched && _engine.state.bookId == bookId) {
      try {
        await _engine.pause();
      } on Object {
        // Nothing more can be done; the result still says so.
      }
    }
    if (_results.isClosed) return;
    _results.add(
      PlaybackHandoverResult(
        bookId: bookId,
        switched: switched,
        message: switched ? null : DownloadPlaybackStrings.switchFailed,
      ),
    );
  }

  Future<bool> _withTimeout(Future<bool> replace) {
    final done = Completer<bool>();
    final timer = _clock.schedule(DownloadLimits.playbackHandoverTimeout, () {
      if (!done.isCompleted) done.complete(false);
    });
    unawaited(
      replace.then(
        (ok) {
          timer.cancel();
          if (!done.isCompleted) done.complete(ok);
        },
        onError: (Object _) {
          timer.cancel();
          if (!done.isCompleted) done.complete(false);
        },
      ),
    );
    return done.future;
  }
}
