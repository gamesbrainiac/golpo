/// Lets a book go and takes it back while its files change under it
/// (add-search-and-downloads task 4.10, design D17).
library;

import '../library/book_launcher.dart';
import '../library/copies/book_copy_keeper.dart' show ReleaseBook;
import 'playback_engine.dart';
import 'playback_state.dart';

/// [ReleaseBook] over [engine]: unloads the book (the place is durable when
/// that completes) and, when it was loaded, opens it again at the stored
/// place, playing when it was playing. A book the listener opened meanwhile
/// is left alone.
ReleaseBook releaseFromEngine(
  PlaybackEngine engine, {
  required BookLauncher launcher,
}) => (bookId) async {
  final before = engine.state;
  final loaded = before.bookId == bookId;
  final playing =
      loaded &&
      const {
        PlaybackStatus.playing,
        PlaybackStatus.buffering,
        PlaybackStatus.waiting,
      }.contains(before.status);
  await launcher.unload(bookId);
  return () async {
    final now = engine.state.bookId;
    if (!loaded || (now != null && now != bookId)) return;
    if (playing) {
      await launcher.open(bookId);
    } else {
      await engine.load(bookId);
    }
  };
};
