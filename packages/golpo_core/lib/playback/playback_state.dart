/// The observable state of the playback engine.
library;

import 'book_source.dart';
import 'book_timeline.dart';

/// Where the engine is. Transitions (see `PlaybackEngine`):
///
/// ```text
/// idle -> loading -> ready | error
/// ready | paused -> playing (play)          playing | buffering -> paused (pause)
/// playing <-> buffering (backend waits for data, play intent kept)
/// playing -> waiting (end of the downloaded files, or a move into audio
///   that is not downloaded yet; play intent kept)
/// waiting -> playing (the file completes)   waiting -> paused (pause)
/// ready | paused -> waiting (play while the position is not downloaded)
/// playing -> completed (end of the last file)
/// completed -> paused (seek)                any -> loading (load of a book)
/// any loaded state -> error (backend failure); error -> paused (seek retries)
/// ```
enum PlaybackStatus {
  /// No book loaded.
  idle,

  /// A book is being opened and prepared.
  loading,

  /// Loaded and not yet started since the load.
  ready,

  /// Producing sound.
  playing,

  /// Stopped by the user (or by a seek out of `completed`); position kept.
  paused,

  /// Play was requested but the backend waits for data.
  buffering,

  /// Play was requested but the audio at the position is not downloaded
  /// yet (a book still downloading; see [PlaybackState.availability]). The
  /// position is held and playback resumes by itself when the file is
  /// complete; a pause cancels the wait. Distinct from [buffering] (the
  /// player waits for data of a file it has) and from [paused].
  waiting,

  /// The end of the book was reached.
  completed,

  /// The book could not be opened or a file failed; see
  /// [PlaybackState.error].
  error,
}

/// What kind of failure put the engine into [PlaybackStatus.error].
enum PlaybackErrorKind {
  /// The book source or the store does not know the book.
  unknownBook,

  /// The book has no audio files.
  noFiles,

  /// Files expected on disk are gone (reported by the book source).
  missingFiles,

  /// Linked files are still there, but only in a cloud service (reported by
  /// the book source): the user has to download them first.
  notDownloaded,

  /// The backend could not open a file.
  fileMissing,

  /// The backend could not decode a file.
  decode,

  /// The system interrupted playback (audio focus or route lost).
  interrupted,

  /// Anything else, including unexpected exceptions.
  unknown,
}

/// What the listener can do about a [PlaybackError].
enum PlaybackErrorAction {
  /// Try again: `PlaybackEngine.retry`.
  retry,

  /// Continue with the next file, past the broken one:
  /// `PlaybackEngine.skipFile`.
  skipFile,
}

/// What the listener can do while [PlaybackState.stalled].
enum WaitingAction {
  /// Keep waiting for the file: `PlaybackEngine.keepWaiting`.
  keepWaiting,

  /// Stop waiting, keeping the position: `PlaybackEngine.pause`.
  stop,
}

/// Which files of the loaded book are complete and playable, as the
/// `BookSource` last reported them.
///
/// The engine plays only the [playableFiles] leading files: a file that
/// completed out of order waits for the ones before it (downloads complete
/// in play order, so this is rare).
final class FileAvailability {
  /// Creates the availability of a book with [fileCount] files of which
  /// [files] are complete; indexes outside the book are dropped.
  FileAvailability(this.fileCount, Iterable<int> files)
    : files = Set.unmodifiable({
        for (final i in files)
          if (i >= 0 && i < fileCount) i,
      });

  /// How many files the book has.
  final int fileCount;

  /// Indexes of the complete files.
  final Set<int> files;

  /// How many leading files are complete: the files the engine can play.
  int get playableFiles {
    var n = 0;
    while (n < fileCount && files.contains(n)) {
      n++;
    }
    return n;
  }

  /// Whether every file is complete.
  bool get isComplete => files.length == fileCount;

  @override
  bool operator ==(Object other) =>
      other is FileAvailability &&
      other.fileCount == fileCount &&
      other.files.length == files.length &&
      other.files.containsAll(files);

  @override
  int get hashCode => Object.hash(fileCount, Object.hashAllUnordered(files));

  @override
  String toString() => 'FileAvailability($playableFiles/$fileCount, $files)';
}

/// A typed, immutable playback failure: everything the player needs to show
/// an inline error with its actions.
///
/// A file error names the file by [fileName] (the last path segment, never an
/// absolute path or URI) and [fileIndex], and the book by [bookTitle] when the
/// book was opened. [position] is where the book stands, on the book
/// timeline: for a file that fails during playback it is the end of the last
/// good audio (the start of the bad file at a file boundary), and it is the
/// position that was saved. [actions] says which buttons to offer; the engine
/// ignores an action that is not offered.
final class PlaybackError {
  /// Creates an error.
  const PlaybackError(
    this.kind, {
    required this.bookId,
    this.bookTitle,
    this.fileIndex,
    this.fileName,
    this.position,
    this.canRetry = false,
    this.canSkip = false,
    this.message,
    this.downloadStop,
  });

  /// What went wrong.
  final PlaybackErrorKind kind;

  /// The book being played or opened.
  final String bookId;

  /// The book's title, when the book could be opened.
  final String? bookTitle;

  /// The affected file, when the failure is about one file.
  final int? fileIndex;

  /// Display name of the affected file (no directories), when known.
  final String? fileName;

  /// The book position where playback stopped (or the saved position when the
  /// book could not be opened); null when unknown.
  final Duration? position;

  /// Whether `retry` is offered.
  final bool canRetry;

  /// Whether `skipFile` is offered: the failure is about one file and a later
  /// file exists.
  final bool canSkip;

  /// The actions to offer, in display order.
  List<PlaybackErrorAction> get actions => [
    if (canRetry) PlaybackErrorAction.retry,
    if (canSkip) PlaybackErrorAction.skipFile,
  ];

  /// Detail for logs, never shown to the user.
  final String? message;

  /// For an error because the download the book played from stopped: why
  /// (cancelled or failed); null otherwise. The text to show is
  /// `DownloadPlaybackStrings.forStop`.
  final DownloadStop? downloadStop;

  @override
  bool operator ==(Object other) =>
      other is PlaybackError &&
      other.kind == kind &&
      other.bookId == bookId &&
      other.bookTitle == bookTitle &&
      other.fileIndex == fileIndex &&
      other.fileName == fileName &&
      other.position == position &&
      other.canRetry == canRetry &&
      other.canSkip == canSkip &&
      other.message == message &&
      other.downloadStop == downloadStop;

  @override
  int get hashCode => Object.hash(
    kind,
    bookId,
    bookTitle,
    fileIndex,
    fileName,
    position,
    canRetry,
    canSkip,
    message,
    downloadStop,
  );

  @override
  String toString() =>
      'PlaybackError(${kind.name}, $bookId, file: $fileIndex $fileName, '
      '$position, $actions, $message)';
}

/// The display name of the file at [location]: its last path segment, without
/// query or fragment, decoded when it is a URI. Never a directory path.
String fileDisplayName(String location) {
  var text = location;
  final cut = text.indexOf(RegExp('[?#]'));
  if (cut >= 0) text = text.substring(0, cut);
  final slash = text.lastIndexOf(RegExp(r'[/\\]'));
  if (slash >= 0) text = text.substring(slash + 1);
  try {
    return Uri.decodeComponent(text);
  } on ArgumentError {
    return text;
  }
}

/// An immutable snapshot of the engine.
///
/// The per-chapter getters ([chapterIndex], [chapterTitle], [chapterStart],
/// [chapterDuration], [positionInChapter], [chapterCount]) are derived from
/// [timeline] and [position], so they always agree with them (also after a
/// duration correction).
///
/// [position] is on the book timeline (all files), always within
/// `[0, total]`. While a seek is in flight it is the seek target.
final class PlaybackState {
  /// Creates a snapshot.
  const PlaybackState({
    this.status = PlaybackStatus.idle,
    this.bookId,
    this.book,
    this.timeline,
    this.position = Duration.zero,
    this.fileIndex = 0,
    this.speed = 1.0,
    this.error,
    this.availability,
    this.stalled = false,
  });

  /// The state before anything is loaded.
  static const initial = PlaybackState();

  /// Where the engine is.
  final PlaybackStatus status;

  /// The book loaded or being loaded; null when idle.
  final String? bookId;

  /// The opened book; null while idle, loading or when opening failed.
  final PlayableBook? book;

  /// The book's timeline (files, chapters, corrected durations); null while
  /// idle, loading or when opening failed.
  final BookTimeline? timeline;

  /// Position from the start of the book.
  final Duration position;

  /// Index of the file holding [position].
  final int fileIndex;

  /// Playback speed.
  final double speed;

  /// Set only in [PlaybackStatus.error].
  final PlaybackError? error;

  /// Which files are complete; null while idle, loading or when opening
  /// failed. Complete for a local book.
  final FileAvailability? availability;

  /// Whether a wait ([PlaybackStatus.waiting]) has seen no download
  /// progress for `PlaybackLimits.waitingStallTimeout`; see
  /// [waitingActions]. Always false outside `waiting`.
  final bool stalled;

  /// Whether the book is still downloading (some file is not complete).
  bool get downloading => !(availability?.isComplete ?? true);

  /// Whether play can start: a book is open and its first file is complete
  /// (a downloading book with no complete file cannot play yet).
  bool get canPlay =>
      book != null &&
      status != PlaybackStatus.loading &&
      status != PlaybackStatus.error &&
      (availability?.playableFiles ?? 1) > 0;

  /// Whether [total] (and the remaining times and fallback chapters derived
  /// from it) misses files whose length is not known yet: a file that is
  /// not downloaded and has no stored duration counts as zero.
  bool get totalIsPartial {
    final a = availability;
    final t = timeline;
    if (a == null || t == null || a.isComplete) return false;
    for (var i = 0; i < t.fileCount; i++) {
      if (!a.files.contains(i) && t.fileDuration(i) == Duration.zero) {
        return true;
      }
    }
    return false;
  }

  /// The actions to offer while [stalled], in display order; empty
  /// otherwise.
  List<WaitingAction> get waitingActions => stalled
      ? const [WaitingAction.keepWaiting, WaitingAction.stop]
      : const [];

  /// Length of the book; zero until the timeline is known.
  Duration get total => timeline?.total ?? Duration.zero;

  /// The chapter holding [position], or null without a timeline.
  PlayableChapter? get chapter => timeline?.chapterAt(position);

  /// Number of chapters (the fallback chapters for a book without
  /// metadata); zero without a timeline or audio.
  int get chapterCount => timeline?.chapters.length ?? 0;

  /// Index of the chapter holding [position], or null when there is none.
  int? get chapterIndex => timeline?.chapterIndexAt(position);

  /// Title of the chapter holding [position].
  String? get chapterTitle => chapter?.title;

  /// Book position at which the current chapter starts.
  Duration get chapterStart => chapter?.start ?? Duration.zero;

  /// Length of the current chapter.
  Duration get chapterDuration =>
      timeline?.chapterDurationAt(position) ?? Duration.zero;

  /// Elapsed time inside the current chapter.
  Duration get positionInChapter =>
      timeline?.positionInChapter(position) ?? Duration.zero;

  /// Wall-clock time left in the current chapter at the current [speed]
  /// (the raw remaining audio divided by [speed], rounded to the nearest
  /// microsecond by the timeline); zero without a timeline. Derived from
  /// [timeline], [position] and [speed], so it follows every change of them.
  Duration get remainingInChapter =>
      timeline?.remainingInChapter(position, speed: speed) ?? Duration.zero;

  /// Wall-clock time left in the book at the current [speed]; see
  /// [remainingInChapter].
  Duration get remainingInBook =>
      timeline?.remainingInBook(position, speed: speed) ?? Duration.zero;

  /// Audio left in the current chapter, independent of [speed] (as at
  /// 1.0x).
  Duration get audioRemainingInChapter =>
      timeline?.remainingInChapter(position) ?? Duration.zero;

  /// Audio left in the book, independent of [speed] (as at 1.0x).
  Duration get audioRemainingInBook =>
      timeline?.remainingInBook(position) ?? Duration.zero;

  /// Whether sound is wanted (playing, buffering or waiting for a
  /// download), so the player offers pause.
  bool get isPlaying =>
      status == PlaybackStatus.playing ||
      status == PlaybackStatus.buffering ||
      status == PlaybackStatus.waiting;

  /// A copy with the given fields replaced. [error] is always replaced (pass
  /// it again to keep it); [stalled] is kept unless given.
  PlaybackState copyWith({
    PlaybackStatus? status,
    Duration? position,
    int? fileIndex,
    double? speed,
    PlayableBook? book,
    BookTimeline? timeline,
    PlaybackError? error,
    FileAvailability? availability,
    bool? stalled,
  }) => PlaybackState(
    status: status ?? this.status,
    bookId: bookId,
    book: book ?? this.book,
    timeline: timeline ?? this.timeline,
    position: position ?? this.position,
    fileIndex: fileIndex ?? this.fileIndex,
    speed: speed ?? this.speed,
    error: error,
    availability: availability ?? this.availability,
    stalled: stalled ?? this.stalled,
  );

  @override
  bool operator ==(Object other) =>
      other is PlaybackState &&
      other.status == status &&
      other.bookId == bookId &&
      identical(other.book, book) &&
      identical(other.timeline, timeline) &&
      other.position == position &&
      other.fileIndex == fileIndex &&
      other.speed == speed &&
      other.error == error &&
      other.availability == availability &&
      other.stalled == stalled;

  @override
  int get hashCode => Object.hash(
    status,
    bookId,
    identityHashCode(book),
    identityHashCode(timeline),
    position,
    fileIndex,
    speed,
    error,
    availability,
    stalled,
  );

  @override
  String toString() =>
      'PlaybackState(${status.name}, $bookId, $position / $total, '
      'file $fileIndex, ${speed}x${error == null ? '' : ', $error'}'
      '${downloading ? ', $availability' : ''}${stalled ? ', stalled' : ''})';
}
