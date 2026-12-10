/// The playback side of the library's [BookLauncher] seam.
library;

import '../library/book_launcher.dart';
import 'book_source.dart';
import 'playback_engine.dart';
import 'playback_state.dart';

/// Opens, resumes and unloads books on the one [PlaybackEngine] (add-playback
/// task 3.12). The library reaches playback only through this; the media
/// button's "play the last book" goes through it too.
///
/// - [open]: a book that is already loaded (or loading) just plays, without
///   reloading or losing its position. Any other book is checked with the
///   [BookSource] first: an unknown book answers
///   [BookLaunchResult.notFound] and a book with nothing to play (every
///   file missing, or no files) answers [BookLaunchResult.missingFiles]; in
///   both cases the engine is not touched, so a book that is playing goes
///   on. Otherwise the engine loads it at its saved position and speed,
///   `beforePlay` runs, and it plays. A partly missing book is opened: the
///   engine shows the missing file with retry and skip.
/// - [resume] is [open]: a loaded book only starts playing.
/// - [unload] unloads the book from the engine when it is the loaded one (or
///   the one being opened) and cancels an [open] of it still in progress.
///
/// Last request wins: when several [open]s overlap (a double tap, a second
/// book tapped while the first is loading) only the newest one loads and
/// plays; the older ones stop where they are and answer
/// [BookLaunchResult.opened] (the player has a book; the newest one).
final class PlaybackBookLauncher implements BookLauncher {
  /// Creates the launcher. `beforePlay` runs after a load and before every
  /// play this launcher starts: the app connects the platform media session,
  /// the audio session and the notification permission policy there. It
  /// must not throw.
  PlaybackBookLauncher({
    required this.engine,
    required this._source,
    this._beforePlay,
  });

  /// The engine the books play on.
  final PlaybackEngine engine;

  final BookSource _source;
  final Future<void> Function()? _beforePlay;

  /// Bumped by every [open] and by an [unload] that cancels one.
  int _request = 0;

  /// The book of the newest [open] still in progress or done.
  String? _requestedBookId;

  /// The book whose engine load this launcher is waiting for.
  String? _loadingBookId;

  @override
  Future<BookLaunchResult> open(String bookId) async {
    final request = ++_request;
    _requestedBookId = bookId;
    if (!_isLoaded(bookId)) {
      final refused = await _check(bookId);
      if (refused != null) return refused;
      if (request != _request) return BookLaunchResult.opened;
      _loadingBookId = bookId;
      try {
        await engine.load(bookId);
      } finally {
        if (_loadingBookId == bookId) _loadingBookId = null;
      }
      if (request != _request) return BookLaunchResult.opened;
      final failed = _openFailure(bookId);
      if (failed != null) {
        // The book went away between the check and the load: leave no
        // half-opened book behind.
        await engine.unload(bookId);
        return failed;
      }
    }
    await _beforePlay?.call();
    if (request != _request) return BookLaunchResult.opened;
    await engine.play();
    return BookLaunchResult.opened;
  }

  @override
  Future<BookLaunchResult> resume(String bookId) => open(bookId);

  @override
  Future<void> unload(String bookId) async {
    if (_requestedBookId == bookId) {
      _request++;
      _requestedBookId = null;
    }
    await engine.unload(bookId);
  }

  /// Whether [bookId] is the engine's book (loaded, or being loaded) in a
  /// state that playing can continue from.
  bool _isLoaded(String bookId) {
    if (_loadingBookId == bookId) return true;
    final s = engine.state;
    return s.bookId == bookId && s.status != PlaybackStatus.error;
  }

  /// The result for a book with nothing to play; null when the engine
  /// should open it (also partly missing, and when the check itself failed:
  /// then the engine reports what it finds).
  Future<BookLaunchResult?> _check(String bookId) async {
    try {
      await _source.open(bookId);
      return null;
    } on BookSourceException catch (e) {
      return switch (e.failure) {
        BookSourceFailure.unknownBook => BookLaunchResult.notFound,
        BookSourceFailure.noFiles => BookLaunchResult.missingFiles,
        BookSourceFailure.missingFiles =>
          e.allFilesMissing ? BookLaunchResult.missingFiles : null,
      };
    } on Object {
      return null;
    }
  }

  /// The result when the engine could not open [bookId]; null otherwise.
  BookLaunchResult? _openFailure(String bookId) {
    final s = engine.state;
    if (s.bookId != bookId || s.status != PlaybackStatus.error) return null;
    // Missing files stay in the engine's error (with retry), like a partly
    // missing book.
    return switch (s.error?.kind) {
      PlaybackErrorKind.unknownBook => BookLaunchResult.notFound,
      PlaybackErrorKind.noFiles => BookLaunchResult.missingFiles,
      _ => null,
    };
  }
}
