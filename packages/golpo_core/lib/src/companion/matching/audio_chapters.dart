/// The audio side of chapter matching (add-companion-texts task 3.6, design
/// D8): the chapter list of an audiobook, with where it came from.
///
/// The list is exactly the one the player shows: it is built by
/// [BookTimeline] from the library's stored files and chapters, so the
/// audio chapter indexes that match rows store are the indexes the player
/// reports. Three cases, in this order:
///
/// 1. the book has stored chapter metadata (usable after the timeline's
///    repairs: sorted, clamped, overlaps cut, duplicates dropped):
///    [AudioChapterOrigin.metadata];
/// 2. otherwise, several files: one chapter per file in play order, titled
///    by the file name without its extension ("Part N" when blank):
///    [AudioChapterOrigin.files];
/// 3. otherwise one chapter for the whole book:
///    [AudioChapterOrigin.wholeBook].
///
/// Nothing reads audio files or tags here. Never throws: a book that is gone
/// or unreadable is a typed [AudioChaptersOutcome].
library;

import '../../../library/library_repository.dart';
import '../../../playback/book_source.dart';
import '../../../playback/book_timeline.dart';
import '../../../playback/playback_state.dart' show fileDisplayName;

/// Bounds on what one read returns.
abstract final class AudioChapterLimits {
  /// Most files read for one book, and most chapters returned.
  static const int maxChapters = 5000;
}

/// Where an audio chapter list came from.
enum AudioChapterOrigin {
  /// Stored chapter metadata.
  metadata,

  /// One chapter per file (the book has several files and no metadata).
  files,

  /// One chapter for the whole book (one file, no metadata).
  wholeBook,
}

/// How a read ended.
enum AudioChaptersOutcome {
  /// [AudioChapterList.chapters] is filled in.
  ready,

  /// The book does not exist (deleted, possibly during the read).
  unknownBook,

  /// The book exists but has no audio files.
  noFiles,

  /// Reading the library failed.
  unreadable,
}

/// One audio chapter. [start] and [end] are offsets in the book timeline,
/// null when the durations they depend on are unknown.
final class AudioChapter {
  /// Creates a chapter.
  const AudioChapter({
    required this.index,
    required this.title,
    required this.start,
    required this.end,
  });

  /// Zero-based position in the list (the player's chapter index).
  final int index;

  /// Display title; never blank.
  final String title;

  /// Offset of the start from the start of the book, or null if unknown.
  final Duration? start;

  /// Offset of the end from the start of the book, or null if unknown.
  final Duration? end;

  @override
  bool operator ==(Object other) =>
      other is AudioChapter &&
      other.index == index &&
      other.title == title &&
      other.start == start &&
      other.end == end;

  @override
  int get hashCode => Object.hash(index, title, start, end);

  @override
  String toString() => 'AudioChapter($index, "$title", $start-$end)';
}

/// The audio chapters of one book.
final class AudioChapterList {
  /// A list that was read.
  AudioChapterList.ready({
    required this.origin,
    required List<AudioChapter> chapters,
    required this.titlesSynthetic,
    this.offsetsKnown = true,
    this.truncated = false,
    this.repairs = 0,
    this.skippedFiles = 0,
  }) : outcome = AudioChaptersOutcome.ready,
       chapters = List.unmodifiable(chapters);

  /// A read that produced no list.
  const AudioChapterList.failed(this.outcome)
    : origin = null,
      chapters = const [],
      titlesSynthetic = false,
      offsetsKnown = false,
      truncated = false,
      repairs = 0,
      skippedFiles = 0;

  /// How the read ended.
  final AudioChaptersOutcome outcome;

  /// Where the chapters came from; null unless [outcome] is ready.
  final AudioChapterOrigin? origin;

  /// The chapters in play order; empty unless [outcome] is ready.
  final List<AudioChapter> chapters;

  /// True when the titles carry no information of the book's own (file
  /// names, "Part N", the book title, or every stored title blank). Later
  /// stages prefer order-only matching then.
  final bool titlesSynthetic;

  /// False when file durations were unknown, so chapter offsets are null.
  final bool offsetsKnown;

  /// True when the book had more than [AudioChapterLimits.maxChapters]
  /// files or chapters and the list was cut.
  final bool truncated;

  /// How many repairs the timeline applied to stored chapters (reordered,
  /// clamped, overlaps cut, duplicates dropped).
  final int repairs;

  /// Files left out of a [AudioChapterOrigin.files] list because their
  /// duration is unknown while others are known (the player skips them too).
  final int skippedFiles;

  /// Whether [chapters] can be used.
  bool get isReady => outcome == AudioChaptersOutcome.ready;
}

/// One file of a book as the source needs it.
final class AudioFileFacts {
  /// Creates the facts.
  const AudioFileFacts({
    required this.index,
    required this.name,
    required this.duration,
  });

  /// Play order.
  final int index;

  /// File name or display path; the last segment, without its extension,
  /// titles the file's chapter.
  final String name;

  /// Duration; zero when unknown.
  final Duration duration;
}

/// What the library holds about a book's audio.
final class AudioBookFacts {
  /// Creates the facts.
  const AudioBookFacts({
    required this.title,
    required this.files,
    this.chapters = const [],
  });

  /// Book title.
  final String title;

  /// Files (any order; sorted by index on read).
  final List<AudioFileFacts> files;

  /// Stored chapters on the book timeline.
  final List<PlayableChapter> chapters;
}

/// Reads a book's audio facts from the library. Returns null when the book
/// does not exist; may throw.
abstract interface class AudioChapterLibrary {
  /// The facts of [bookId], or null.
  Future<AudioBookFacts?> read(String bookId);
}

/// [AudioChapterLibrary] over [LibraryRepository].
final class LibraryAudioChapterLibrary implements AudioChapterLibrary {
  /// Creates the adapter.
  const LibraryAudioChapterLibrary(this._repo);

  final LibraryRepository _repo;

  @override
  Future<AudioBookFacts?> read(String bookId) async {
    final details = await _repo.getBook(bookId);
    if (details == null) return null;
    return AudioBookFacts(
      title: details.book.title,
      files: [
        for (final f in details.files)
          AudioFileFacts(
            index: f.index,
            name: f.relativePath,
            duration: Duration(milliseconds: f.durationMs),
          ),
      ],
      chapters: [
        for (final c in details.chapters)
          PlayableChapter(
            index: c.index,
            title: c.title,
            start: Duration(milliseconds: c.startMs),
            end: Duration(milliseconds: c.endMs),
          ),
      ],
    );
  }
}

/// Produces the audio chapter list for matching.
final class AudioChapterSource {
  /// Creates the source.
  const AudioChapterSource(this._library);

  final AudioChapterLibrary _library;

  /// The audio chapters of [bookId]. Never throws.
  Future<AudioChapterList> chaptersOf(String bookId) async {
    final AudioBookFacts? facts;
    try {
      facts = await _library.read(bookId);
    } on Object {
      return const AudioChapterList.failed(AudioChaptersOutcome.unreadable);
    }
    if (facts == null) {
      return const AudioChapterList.failed(AudioChaptersOutcome.unknownBook);
    }
    if (facts.files.isEmpty) {
      return const AudioChapterList.failed(AudioChaptersOutcome.noFiles);
    }
    try {
      return _build(facts);
    } on Object {
      return const AudioChapterList.failed(AudioChaptersOutcome.unreadable);
    }
  }

  AudioChapterList _build(AudioBookFacts facts) {
    const cap = AudioChapterLimits.maxChapters;
    final sorted = [...facts.files]..sort((a, b) => a.index.compareTo(b.index));
    var truncated = sorted.length > cap;
    final files = truncated ? sorted.sublist(0, cap) : sorted;
    final timeline = BookTimeline(
      fileDurations: [for (final f in files) f.duration],
      chapters: facts.chapters,
      fileTitles: [for (final f in files) _titleOf(f.name)],
      bookTitle: facts.title,
    );
    if (timeline.chapters.isEmpty) {
      // Every duration is unknown: the player has no chapters either. Give
      // one chapter per file (or one for the book) with unknown offsets.
      return _unknownOffsets(facts, files, truncated);
    }
    var list = timeline.chapters;
    if (list.length > cap) {
      list = list.sublist(0, cap);
      truncated = true;
    }
    final fallback = timeline.usesFallbackChapters;
    final origin = !fallback
        ? AudioChapterOrigin.metadata
        : files.length > 1
        ? AudioChapterOrigin.files
        : AudioChapterOrigin.wholeBook;
    final blank = !fallback && list.every((c) => c.title.trim().isEmpty);
    final chapters = [
      for (final c in list)
        AudioChapter(
          index: c.index,
          title: c.title.trim().isEmpty ? 'Chapter ${c.index + 1}' : c.title,
          start: c.start,
          end: c.end,
        ),
    ];
    return AudioChapterList.ready(
      origin: origin,
      chapters: chapters,
      titlesSynthetic: fallback || blank,
      truncated: truncated,
      repairs: timeline.normalisations.length,
      skippedFiles: origin == AudioChapterOrigin.files
          ? files.length - list.length
          : 0,
    );
  }

  AudioChapterList _unknownOffsets(
    AudioBookFacts facts,
    List<AudioFileFacts> files,
    bool truncated,
  ) {
    if (files.length == 1) {
      final t = facts.title.trim();
      return AudioChapterList.ready(
        origin: AudioChapterOrigin.wholeBook,
        chapters: [
          AudioChapter(
            index: 0,
            title: t.isEmpty ? 'Chapter 1' : t,
            start: null,
            end: null,
          ),
        ],
        titlesSynthetic: true,
        offsetsKnown: false,
        truncated: truncated,
      );
    }
    return AudioChapterList.ready(
      origin: AudioChapterOrigin.files,
      chapters: [
        for (var i = 0; i < files.length; i++)
          AudioChapter(
            index: i,
            title: _titleOf(files[i].name).trim().isEmpty
                ? 'Part ${i + 1}'
                : _titleOf(files[i].name).trim(),
            start: null,
            end: null,
          ),
      ],
      titlesSynthetic: true,
      offsetsKnown: false,
      truncated: truncated,
    );
  }

  static String _titleOf(String name) {
    var base = fileDisplayName(name);
    final dot = base.lastIndexOf('.');
    if (dot > 0) base = base.substring(0, dot);
    return base;
  }
}
