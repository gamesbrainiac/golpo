import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo_core/golpo_core.dart';

// What the Text tab's auto-scroll reads from the app (add-companion-texts task
// 3.21): the playing chapter and its position, the estimate of that chapter
// and a monotonic clock. Each is a provider tests replace.

/// What the sampler needs of playback at one moment, for the audio chapter
/// being played. Positions are media time inside the chapter, so the playback
/// speed cannot reach them; [speed] only says how fast the marker grows.
final class AutoScrollPlayback {
  const AutoScrollPlayback({
    required this.audioChapter,
    required this.positionMs,
    required this.durationMs,
    required this.origin,
    required this.playing,
    bool? advancing,
    this.speed = 1,
  }) : advancing = advancing ?? playing;

  /// The player's chapter index.
  final int audioChapter;

  /// How far into the chapter the audio is, in milliseconds.
  final int positionMs;

  /// The chapter's length in milliseconds (0 when unknown).
  final int durationMs;

  /// Whether the chapters are the book's own, one per file or the whole book
  /// as one.
  final AudioChapterOrigin origin;

  /// Whether sound is wanted (playing, buffering or waiting for a download).
  final bool playing;

  /// Whether sound comes out: [playing], and not waiting for data.
  final bool advancing;

  /// The playback speed.
  final double speed;

  @override
  bool operator ==(Object other) =>
      other is AutoScrollPlayback &&
      other.audioChapter == audioChapter &&
      other.positionMs == positionMs &&
      other.durationMs == durationMs &&
      other.origin == origin &&
      other.playing == playing &&
      other.advancing == advancing &&
      other.speed == speed;

  @override
  int get hashCode => Object.hash(
    audioChapter,
    positionMs,
    durationMs,
    origin,
    playing,
    advancing,
    speed,
  );

  @override
  String toString() =>
      'AutoScrollPlayback(chapter $audioChapter, ${positionMs}ms of '
      '${durationMs}ms, ${playing ? 'playing' : 'paused'})';
}

/// [state] as the sampler reads it, or null when [bookId] is not the book
/// loaded or the book has no chapter at the position.
AutoScrollPlayback? autoScrollPlaybackOf(PlaybackState? state, String bookId) {
  if (state == null || state.bookId != bookId) return null;
  final timeline = state.timeline;
  final chapter = state.chapterIndex;
  if (timeline == null || chapter == null) return null;
  final origin = !timeline.usesFallbackChapters
      ? AudioChapterOrigin.metadata
      : timeline.fileCount > 1
      ? AudioChapterOrigin.files
      : AudioChapterOrigin.wholeBook;
  return AutoScrollPlayback(
    audioChapter: chapter,
    positionMs: state.positionInChapter.inMilliseconds,
    durationMs: state.chapterDuration.inMilliseconds,
    origin: origin,
    playing: state.isPlaying,
    advancing: state.status == PlaybackStatus.playing,
    speed: state.speed,
  );
}

/// The playback of [bookId] as the sampler reads it, live (null when another
/// book or none is loaded).
final autoScrollPlaybackProvider = Provider.autoDispose
    .family<AutoScrollPlayback?, String>(
      (ref, bookId) =>
          autoScrollPlaybackOf(ref.watch(playbackStateProvider).value, bookId),
    );

/// The estimates of one audio chapter, now and whenever its correction points
/// or the whole-book switch change (`ChapterEstimateSource.watch`).
typedef EstimateWatcher = Stream<ChapterEstimate> Function({
  required String bookId,
  required int audioChapter,
  required WordIndex? index,
  required AudioChapterOrigin origin,
  required int durationMs,
  required int? textChapter,
});

/// The estimates over the library database.
final autoScrollEstimateWatcherProvider = Provider<EstimateWatcher>(
  (ref) =>
      ({
        required bookId,
        required audioChapter,
        required index,
        required origin,
        required durationMs,
        required textChapter,
      }) async* {
        final db = await ref.read(libraryDatabaseProvider.future);
        yield* ChapterEstimateSource(db).watch(
          bookId: bookId,
          audioChapter: audioChapter,
          index: index,
          origin: origin,
          durationMs: durationMs,
          textChapter: textChapter,
        );
      },
);

/// A monotonic clock for the scroll policy's 2 second rule. Tests replace it
/// with one they advance together with the fake time.
final autoScrollClockProvider = Provider<Duration Function()>((ref) {
  final watch = Stopwatch()..start();
  return () => watch.elapsed;
});
