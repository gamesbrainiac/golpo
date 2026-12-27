/// Which seconds of which file listening uses, for a position in the book
/// (change locate-by-listening, design D2).
library;

import '../../../playback/book_timeline.dart';
import '../matching/audio_chapters.dart' show AudioChapterOrigin;
import 'speech_window_recogniser.dart' show SpeechWindowRequest;

/// The window before a position: the same seconds on the clock of the FILE
/// (what the device recognises) and of the audio CHAPTER (what the search and
/// the correction points use). Both come from the player's own
/// [BookTimeline], so a corrected file length moves both.
final class ListeningWindow {
  const ListeningWindow._({
    required this.audioChapter,
    required this.origin,
    required this.chapterMs,
    required this.positionMs,
    required this.startMs,
    required this.fileIndex,
    required this.fileStart,
    required this.fileEnd,
  });

  /// The window of [length] that ends at book position [position], or null
  /// when the book has no chapter there (its length is unknown).
  ///
  /// It is cut at the start of the file, because one recognition reads one
  /// file, and at the start of the chapter: the end of the chapter before is
  /// another chapter's text, and would be found there.
  static ListeningWindow? before(
    BookTimeline timeline,
    Duration position, {
    Duration length = SpeechWindowRequest.usualLength,
  }) {
    final end = timeline.clampPosition(position);
    final index = timeline.chapterIndexAt(end);
    if (index == null) return null;
    final chapter = timeline.chapters[index];
    final file = timeline.toFilePosition(end);
    var used = length;
    if (file.offset < used) used = file.offset;
    if (end - chapter.start < used) used = end - chapter.start;
    return ListeningWindow._(
      audioChapter: index,
      origin: !timeline.usesFallbackChapters
          ? AudioChapterOrigin.metadata
          : timeline.fileCount > 1
          ? AudioChapterOrigin.files
          : AudioChapterOrigin.wholeBook,
      chapterMs: (chapter.end - chapter.start).inMilliseconds,
      positionMs: (end - chapter.start).inMilliseconds,
      startMs: (end - chapter.start - used).inMilliseconds,
      fileIndex: file.index,
      fileStart: file.offset - used,
      fileEnd: file.offset,
    );
  }

  /// The player's index of the audio chapter.
  final int audioChapter;

  /// Where the audio chapters come from.
  final AudioChapterOrigin origin;

  /// How long the audio chapter is.
  final int chapterMs;

  /// Where the window ends, in ms after the start of the audio chapter.
  final int positionMs;

  /// Where the window starts, in ms after the start of the audio chapter.
  final int startMs;

  /// The file, by its place in the book.
  final int fileIndex;

  /// Where the window starts in the file.
  final Duration fileStart;

  /// Where the window ends in the file.
  final Duration fileEnd;

  /// How long the window is.
  Duration get duration => fileEnd - fileStart;

  @override
  String toString() =>
      'ListeningWindow(chapter $audioChapter, $startMs to $positionMs ms, '
      'file $fileIndex, $fileStart to $fileEnd)';
}
