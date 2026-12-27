/// One continuous timeline over a book's files and chapters.
library;

import 'book_source.dart';

/// A place inside one file: the backend's addressing ("file index, offset").
final class FilePosition {
  /// Creates a file position.
  const FilePosition(this.index, this.offset);

  /// Zero-based file index.
  final int index;

  /// Offset from the start of that file.
  final Duration offset;

  @override
  bool operator ==(Object other) =>
      other is FilePosition && other.index == index && other.offset == offset;

  @override
  int get hashCode => Object.hash(index, offset);

  @override
  String toString() => 'FilePosition($index, $offset)';
}

/// What kind of repair [BookTimeline] applied to bad data.
enum TimelineNormalisationKind {
  /// A negative file duration was treated as zero.
  negativeFileDuration,

  /// Chapters were not in start order and were sorted.
  chaptersReordered,

  /// A chapter started before 0 and was moved to 0.
  chapterStartClamped,

  /// A chapter started at or after the end of the book and was dropped.
  chapterBeyondEnd,

  /// A chapter started at the same time as the one before it and was dropped.
  chapterDuplicateStart,

  /// A chapter's declared end overlapped the next chapter and was cut.
  chapterOverlap,

  /// A gap between chapters (or before the first) was absorbed by the
  /// chapter before it (or the first chapter was moved to 0).
  chapterGap,

  /// Every chapter was unusable, so the fallback chapters are used.
  chaptersDiscarded,

  /// A later duration correction dropped a chapter that started in the part
  /// of a file that no longer exists.
  chapterRemovedByCorrection,

  /// A duration correction was applied.
  durationCorrected,
}

/// One repair, for diagnostics.
final class TimelineNormalisation {
  /// Creates a record.
  const TimelineNormalisation(this.kind, this.message);

  /// The kind of repair.
  final TimelineNormalisationKind kind;

  /// A human readable detail.
  final String message;

  @override
  String toString() => '${kind.name}: $message';
}

/// Maps a book's files and chapters onto one position axis.
///
/// A book position is a [Duration] from the start of the book across all
/// files. The timeline is immutable; a decoded duration that differs from the
/// stored one yields a new timeline via [withCorrectedDuration].
///
/// File boundary rule: file `i` covers `[start_i, start_i + duration_i)`. A
/// position exactly on a boundary maps to offset 0 of the next file (empty
/// files are skipped). Only the very end of the book (position equals
/// [total], or beyond it, as positions are clamped) maps to the end of the
/// last file: `FilePosition(lastIndex, lastDuration)`.
///
/// Chapter rules (applied on construction, see [normalisations]):
/// * Chapters are sorted by start. Each chapter ends where the next one
///   starts and the last ends at [total], so chapters tile the book with no
///   gaps, overlaps or empty chapters. Declared ends are only used to report
///   overlaps and gaps.
/// * The first chapter starts at 0. Chapters starting at or after [total], or
///   at the same time as the previous one, are dropped. Chapters are
///   renumbered 0..n-1.
/// * Chapter-less fallback: when the input has no usable chapters, a book
///   with several files gets one chapter per non-empty file (title from the
///   file title when given, else "Part N"); a book with a single file gets
///   one chapter for the whole book, titled with the book title (else
///   "Chapter 1"). A book with no audio at all has no chapters.
/// * A chapter start exactly on a chapter boundary belongs to the later
///   chapter; the end of the book belongs to the last chapter.
final class BookTimeline {
  /// Builds a timeline from file durations (zero when unknown) and chapters
  /// positioned on the book axis. Never throws on bad data; see the class
  /// documentation and [normalisations].
  ///
  /// [fileTitles] (same order as the files, optional) name the fallback
  /// chapters; [bookTitle] names the single-file fallback chapter.
  factory BookTimeline({
    required List<Duration> fileDurations,
    List<PlayableChapter> chapters = const [],
    List<String?> fileTitles = const [],
    String? bookTitle,
  }) {
    final notes = <TimelineNormalisation>[];
    final durations = <Duration>[];
    for (var i = 0; i < fileDurations.length; i++) {
      final d = fileDurations[i];
      if (d.isNegative) {
        notes.add(
          TimelineNormalisation(
            TimelineNormalisationKind.negativeFileDuration,
            'file $i had duration $d; treated as zero',
          ),
        );
        durations.add(Duration.zero);
      } else {
        durations.add(d);
      }
    }
    final titles = [
      for (var i = 0; i < durations.length; i++)
        i < fileTitles.length ? fileTitles[i] : null,
    ];
    return BookTimeline._build(
      durations: durations,
      titles: titles,
      bookTitle: bookTitle,
      input: chapters,
      notes: notes,
    );
  }

  /// Builds a timeline from a [PlayableBook]: file titles come from the
  /// file names (without extension; [PlayableFile.name] for a linked file,
  /// whose location says nothing), the book title from the book.
  factory BookTimeline.fromBook(PlayableBook book) => BookTimeline(
    fileDurations: [for (final f in book.files) f.duration],
    chapters: book.chapters,
    fileTitles: [
      for (final f in book.files) _titleFromLocation(f.name ?? f.location),
    ],
    bookTitle: book.title,
  );

  BookTimeline._build({
    required List<Duration> durations,
    required List<String?> titles,
    required this.bookTitle,
    required List<PlayableChapter> input,
    required List<TimelineNormalisation> notes,
  }) : _durations = List.unmodifiable(durations),
       _titles = List.unmodifiable(titles),
       _starts = List.unmodifiable(_cumulative(durations)),
       total = durations.fold(Duration.zero, (a, b) => a + b) {
    final result = _normaliseChapters(input, total, notes);
    if (result.isNotEmpty) {
      chapters = List.unmodifiable(result);
      usesFallbackChapters = false;
    } else {
      if (input.isNotEmpty) {
        notes.add(
          const TimelineNormalisation(
            TimelineNormalisationKind.chaptersDiscarded,
            'no usable chapters; using fallback',
          ),
        );
      }
      chapters = List.unmodifiable(_fallbackChapters());
      usesFallbackChapters = true;
    }
    normalisations = List.unmodifiable(notes);
    _chapterStarts = [for (final c in chapters) c.start];
  }

  BookTimeline._corrected(
    BookTimeline from,
    List<Duration> durations,
    List<TimelineNormalisation> notes,
    List<PlayableChapter>? keep,
  ) : _durations = List.unmodifiable(durations),
      _titles = from._titles,
      bookTitle = from.bookTitle,
      _starts = List.unmodifiable(_cumulative(durations)),
      total = durations.fold(Duration.zero, (a, b) => a + b) {
    if (keep == null) {
      chapters = List.unmodifiable(_fallbackChapters());
      usesFallbackChapters = true;
    } else {
      chapters = List.unmodifiable(
        _normaliseChapters(keep, total, <TimelineNormalisation>[]),
      );
      usesFallbackChapters = false;
    }
    normalisations = List.unmodifiable(notes);
    _chapterStarts = [for (final c in chapters) c.start];
  }

  /// Corrections below this are ignored: decoders disagree with metadata by
  /// a few milliseconds all the time and rebuilding the timeline for that
  /// would only churn listeners.
  static const Duration correctionThreshold = Duration(milliseconds: 100);

  final List<Duration> _durations;
  final List<String?> _titles;

  /// Title used for the single-file fallback chapter.
  final String? bookTitle;
  final List<Duration> _starts;
  late final List<Duration> _chapterStarts;

  /// Total length of the book.
  final Duration total;

  /// The chapters, tiling `[0, total)` in order. Never empty unless [total]
  /// is zero.
  late final List<PlayableChapter> chapters;

  /// True when [chapters] are the generated fallback (one per file, or one
  /// for the whole book) rather than book metadata.
  late final bool usesFallbackChapters;

  /// Every repair applied to bad data (and every duration correction), in
  /// order, for diagnostics.
  late final List<TimelineNormalisation> normalisations;

  /// Number of files.
  int get fileCount => _durations.length;

  /// Duration of file [index]; zero when out of range.
  Duration fileDuration(int index) => index >= 0 && index < _durations.length
      ? _durations[index]
      : Duration.zero;

  /// Book position at which file [index] starts; clamped to the book.
  Duration fileStart(int index) {
    if (_starts.isEmpty) return Duration.zero;
    return _starts[index.clamp(0, _starts.length - 1)];
  }

  /// Maps a book [position] (clamped to `[0, total]`) to file and offset.
  FilePosition toFilePosition(Duration position) {
    if (_durations.isEmpty) return const FilePosition(0, Duration.zero);
    final p = clampPosition(position);
    if (p >= total) {
      final last = _durations.length - 1;
      return FilePosition(last, _durations[last]);
    }
    // Last file whose start is <= p; empty files share a start with their
    // successor, so searching for the last such start skips them.
    var lo = 0;
    var hi = _starts.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (_starts[mid] <= p) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return FilePosition(lo, p - _starts[lo]);
  }

  /// Maps file [index] and [offset] to a book position. An out-of-range
  /// index is clamped to the files; the offset is clamped to
  /// `[0, file duration]`. The end of a file equals the start of the next.
  Duration fromFilePosition(int index, Duration offset) {
    if (_durations.isEmpty) return Duration.zero;
    final i = index.clamp(0, _durations.length - 1);
    final o = offset.isNegative
        ? Duration.zero
        : (offset > _durations[i] ? _durations[i] : offset);
    return _starts[i] + o;
  }

  /// Clamps [position] to `[0, total]`.
  Duration clampPosition(Duration position) {
    if (position.isNegative) return Duration.zero;
    return position > total ? total : position;
  }

  /// Index into [chapters] of the chapter holding [position] (clamped), or
  /// null when the book has no chapters.
  int? chapterIndexAt(Duration position) {
    if (chapters.isEmpty) return null;
    final p = clampPosition(position);
    var lo = 0;
    var hi = chapters.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (_chapterStarts[mid] <= p) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }

  /// The chapter holding [position], or null when the book has no chapters.
  PlayableChapter? chapterAt(Duration position) {
    final i = chapterIndexAt(position);
    return i == null ? null : chapters[i];
  }

  /// Start of the chapter after the one holding [position]; null in the last
  /// chapter.
  Duration? nextChapterStart(Duration position) {
    final i = chapterIndexAt(position);
    if (i == null || i + 1 >= chapters.length) return null;
    return chapters[i + 1].start;
  }

  /// Start of the chapter before the one holding [position]; null in the
  /// first chapter. (The "more than 3 seconds in restarts the current
  /// chapter" rule belongs to the engine; use [chapterAt]`.start` for it.)
  Duration? previousChapterStart(Duration position) {
    final i = chapterIndexAt(position);
    if (i == null || i == 0) return null;
    return chapters[i - 1].start;
  }

  /// Elapsed time inside the chapter holding [position].
  Duration positionInChapter(Duration position) {
    final c = chapterAt(position);
    return c == null ? Duration.zero : clampPosition(position) - c.start;
  }

  /// Length of the chapter holding [position].
  Duration chapterDurationAt(Duration position) {
    final c = chapterAt(position);
    return c == null ? Duration.zero : c.end - c.start;
  }

  /// Wall-clock time left in the chapter holding [position] at [speed].
  ///
  /// The raw remaining duration is divided by [speed] and rounded to the
  /// nearest microsecond. A [speed] that is not finite or not positive is
  /// treated as 1.0.
  Duration remainingInChapter(Duration position, {double speed = 1.0}) {
    final c = chapterAt(position);
    if (c == null) return Duration.zero;
    return _scale(c.end - clampPosition(position), speed);
  }

  /// Wall-clock time left in the book at [speed]; rounding as in
  /// [remainingInChapter].
  Duration remainingInBook(Duration position, {double speed = 1.0}) =>
      _scale(total - clampPosition(position), speed);

  /// Returns a timeline where file [fileIndex] lasts [actual], or this when
  /// nothing needs to change: an out-of-range index, a non-positive [actual]
  /// (unknown) or a difference below [correctionThreshold].
  ///
  /// Offsets keep their meaning: `(file, offset)` maps to the same audio
  /// before and after (offsets beyond a shortened file clamp to its end).
  /// Later files, and the chapters that start in them, shift by the
  /// difference. A chapter that starts inside the corrected file keeps its
  /// start; if the file got shorter, chapters starting in the removed tail
  /// are dropped (they would be empty), so no chapter is ever zero-length or
  /// negative. Fallback chapters are regenerated from the new durations.
  BookTimeline withCorrectedDuration(int fileIndex, Duration actual) {
    if (fileIndex < 0 || fileIndex >= _durations.length) return this;
    if (actual <= Duration.zero) return this;
    final old = _durations[fileIndex];
    final delta = actual - old;
    if (delta.abs() < correctionThreshold) return this;

    final durations = [..._durations]..[fileIndex] = actual;
    final notes = [
      ...normalisations,
      TimelineNormalisation(
        TimelineNormalisationKind.durationCorrected,
        'file $fileIndex $old -> $actual',
      ),
    ];
    if (usesFallbackChapters) {
      return BookTimeline._corrected(this, durations, notes, null);
    }
    final oldEnd = _starts[fileIndex] + old;
    final newEnd = _starts[fileIndex] + actual;
    final keep = <PlayableChapter>[];
    for (final c in chapters) {
      Duration start;
      if (c.start >= oldEnd) {
        start = c.start + delta;
      } else if (c.start >= newEnd) {
        notes.add(
          TimelineNormalisation(
            TimelineNormalisationKind.chapterRemovedByCorrection,
            'chapter "${c.title}" started at ${c.start}, beyond the new end '
            'of file $fileIndex',
          ),
        );
        continue;
      } else {
        start = c.start;
      }
      keep.add(
        PlayableChapter(
          index: keep.length,
          title: c.title,
          start: start,
          end: start,
        ),
      );
    }
    return BookTimeline._corrected(this, durations, notes, keep);
  }

  static Duration _scale(Duration d, double speed) {
    final s = (speed.isFinite && speed > 0) ? speed : 1.0;
    return Duration(microseconds: (d.inMicroseconds / s).round());
  }

  static List<Duration> _cumulative(List<Duration> durations) {
    final out = <Duration>[];
    var at = Duration.zero;
    for (final d in durations) {
      out.add(at);
      at += d;
    }
    return out;
  }

  List<PlayableChapter> _fallbackChapters() {
    if (total == Duration.zero) return const [];
    if (_durations.length == 1) {
      final t = bookTitle?.trim();
      return [
        PlayableChapter(
          index: 0,
          title: (t == null || t.isEmpty) ? 'Chapter 1' : t,
          start: Duration.zero,
          end: total,
        ),
      ];
    }
    final out = <PlayableChapter>[];
    for (var i = 0; i < _durations.length; i++) {
      if (_durations[i] == Duration.zero) continue;
      final t = _titles[i]?.trim();
      out.add(
        PlayableChapter(
          index: out.length,
          title: (t == null || t.isEmpty) ? 'Part ${i + 1}' : t,
          start: _starts[i],
          end: _starts[i] + _durations[i],
        ),
      );
    }
    return out;
  }

  static List<PlayableChapter> _normaliseChapters(
    List<PlayableChapter> input,
    Duration total,
    List<TimelineNormalisation> notes,
  ) {
    if (input.isEmpty || total == Duration.zero) return const [];
    final sorted = [...input];
    var ordered = true;
    for (var i = 1; i < sorted.length; i++) {
      if (sorted[i].start < sorted[i - 1].start) ordered = false;
    }
    if (!ordered) {
      // List.sort is not stable; break ties by the original index order.
      final positions = {for (var i = 0; i < input.length; i++) input[i]: i};
      sorted.sort((a, b) {
        final c = a.start.compareTo(b.start);
        return c != 0 ? c : positions[a]!.compareTo(positions[b]!);
      });
      notes.add(
        const TimelineNormalisation(
          TimelineNormalisationKind.chaptersReordered,
          'chapters were not sorted by start',
        ),
      );
    }
    final kept = <PlayableChapter>[];
    for (final c in sorted) {
      var start = c.start;
      if (start.isNegative) {
        notes.add(
          TimelineNormalisation(
            TimelineNormalisationKind.chapterStartClamped,
            'chapter "${c.title}" started at $start; moved to 0',
          ),
        );
        start = Duration.zero;
      }
      if (start >= total) {
        notes.add(
          TimelineNormalisation(
            TimelineNormalisationKind.chapterBeyondEnd,
            'chapter "${c.title}" starts at $start, at or after $total',
          ),
        );
        continue;
      }
      if (kept.isNotEmpty && start == kept.last.start) {
        notes.add(
          TimelineNormalisation(
            TimelineNormalisationKind.chapterDuplicateStart,
            'chapter "${c.title}" shares the start $start with '
            '"${kept.last.title}"',
          ),
        );
        continue;
      }
      if (kept.isNotEmpty) {
        final prev = kept.last;
        final declaredEnd = prev.end;
        if (declaredEnd > start) {
          notes.add(
            TimelineNormalisation(
              TimelineNormalisationKind.chapterOverlap,
              'chapter "${prev.title}" ends at $declaredEnd, after the '
              'next start $start; cut',
            ),
          );
        } else if (declaredEnd < start && declaredEnd > prev.start) {
          notes.add(
            TimelineNormalisation(
              TimelineNormalisationKind.chapterGap,
              'gap from $declaredEnd to $start absorbed by "${prev.title}"',
            ),
          );
        }
      }
      kept.add(
        PlayableChapter(index: 0, title: c.title, start: start, end: c.end),
      );
    }
    if (kept.isEmpty) return const [];
    if (kept.first.start > Duration.zero) {
      notes.add(
        TimelineNormalisation(
          TimelineNormalisationKind.chapterGap,
          'first chapter starts at ${kept.first.start}; moved to 0',
        ),
      );
    }
    return [
      for (var i = 0; i < kept.length; i++)
        PlayableChapter(
          index: i,
          title: kept[i].title,
          start: i == 0 ? Duration.zero : kept[i].start,
          end: i + 1 < kept.length ? kept[i + 1].start : total,
        ),
    ];
  }

  static String _titleFromLocation(String location) {
    var name = location.split(RegExp(r'[\\/]')).last;
    final dot = name.lastIndexOf('.');
    if (dot > 0) name = name.substring(0, dot);
    return name;
  }
}
