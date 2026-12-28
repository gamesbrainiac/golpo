/// Recognises complete copies of one audiobook among the files of a book
/// (add-search-and-downloads task 4.10, design D17). Pure: only what the
/// library stores, no audio is read.
///
/// The chapter list is cut into equal runs that each start at a file border.
/// They are copies when every run has the same titles in the same order and
/// the same chapter lengths, and when those lengths say something (see
/// [BookCopyLimits.minDistinctLengths]). Anything else is "not sure", which
/// is null: a missed copy costs space, a wrong report could cost a book.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../models.dart';
import '../normalize.dart';

/// The limits of the rule; design D17 says why they are safe.
abstract final class BookCopyLimits {
  /// How far the lengths of one chapter may differ between two copies.
  static const int chapterToleranceMs = 2000;

  /// How far the total lengths of two copies may differ.
  static const int totalToleranceMs = 30000;

  /// Two chapter lengths closer than this count as the same length when the
  /// evidence is counted.
  static const int distinctLengthMs = 10000;

  /// How many clearly different chapter lengths a copy needs. Files cut into
  /// equal pieces, or lessons of a fixed length, never have them.
  static const int minDistinctLengths = 5;

  /// How much larger (in percent) a copy of the same format must be to be
  /// suggested for its sound.
  static const int largerByPercent = 1;
}

/// One complete copy: a run of files and the chapters in them.
final class BookCopy {
  BookCopy._({
    required this.index,
    required List<BookFile> files,
    required List<BookChapter> chapters,
    required this.startMs,
  }) : files = List.unmodifiable(files),
       chapters = List.unmodifiable(chapters);

  /// Zero-based order in the book.
  final int index;

  /// The files, in play order.
  final List<BookFile> files;

  /// The chapters, on the book's timeline.
  final List<BookChapter> chapters;

  /// Where the copy starts on the book's timeline.
  final int startMs;

  /// The length of the copy.
  int get durationMs => files.fold(0, (sum, f) => sum + f.durationMs);

  /// Where the copy ends on the book's timeline.
  int get endMs => startMs + durationMs;

  /// The size of all its files.
  int get sizeBytes => files.fold(0, (sum, f) => sum + f.sizeBytes);

  /// The size of the files Golpo stores itself: what deleting them frees.
  int get storedBytes =>
      files.fold(0, (sum, f) => f.link == null ? sum + f.sizeBytes : sum);

  /// Whether every file is the listener's own (never deleted).
  bool get isLinked => files.every((f) => f.link != null);

  /// Whether some file is the listener's own.
  bool get hasLinked => files.any((f) => f.link != null);

  /// The file format in capitals ("M4B"), or null when the files differ or
  /// have no extension.
  String? get format {
    final all = {for (final f in files) _formatOf(f)};
    return all.length == 1 ? all.single : null;
  }

  static final _extension = RegExp(r'\.([A-Za-z0-9]{1,5})$');

  static String? _formatOf(BookFile f) => _extension
      .firstMatch(f.link?.displayName ?? f.relativePath)
      ?.group(1)
      ?.toUpperCase();
}

/// Why a copy is suggested.
enum CopySuggestionReason {
  /// Same format, clearly more data for the same length.
  larger,

  /// Nothing sets the copies apart, so the first one.
  first,
}

/// The copies found in one book.
final class BookCopies {
  BookCopies._(List<BookCopy> copies)
    : copies = List.unmodifiable(copies),
      signature = _signatureOf(copies);

  /// The copies in book order, at least two. Together they are the book.
  final List<BookCopy> copies;

  /// Changes when the files or the number of chapters change; made of sizes
  /// and lengths, so it is the same after a restored backup.
  final String signature;

  /// The copy to preselect.
  int get suggested {
    if (suggestionReason == CopySuggestionReason.first) return 0;
    var best = 0;
    for (final c in copies) {
      if (c.sizeBytes > copies[best].sizeBytes) best = c.index;
    }
    return best;
  }

  /// Why [suggested] is suggested. Sizes are compared only within one known
  /// format: another codec needs another amount of data for the same sound.
  CopySuggestionReason get suggestionReason {
    final formats = {for (final c in copies) c.format};
    if (formats.length != 1 || formats.single == null) {
      return CopySuggestionReason.first;
    }
    final sizes = [for (final c in copies) c.sizeBytes]..sort();
    return sizes.first > 0 &&
            (sizes.last - sizes.first) * 100 >
                sizes.first * BookCopyLimits.largerByPercent
        ? CopySuggestionReason.larger
        : CopySuggestionReason.first;
  }

  /// What keeping only copy [kept] frees on the device.
  int freedBytes(int kept) =>
      copies.fold(0, (sum, c) => c.index == kept ? sum : sum + c.storedBytes);

  /// Where [positionMs] of the whole book is once only copy [kept] is left:
  /// the same chapter and the same offset in it, cut to the kept chapter.
  int mapPosition(int positionMs, {required int kept}) {
    final to = copies[kept];
    if (positionMs <= 0) return 0;
    final from = copies.lastWhere(
      (c) => c.startMs <= positionMs,
      orElse: () => copies.first,
    );
    if (positionMs >= from.endMs) return to.durationMs;
    if (from.index == kept) return positionMs - to.startMs;
    final a = _anchors(from);
    final b = _anchors(to);
    var i = a.length - 2;
    while (i > 0 && a[i] > positionMs) {
      i--;
    }
    final room = b[i + 1] - b[i];
    final offset = positionMs - a[i];
    final mapped = b[i] + (offset < room ? offset : (room > 0 ? room - 1 : 0));
    return mapped - to.startMs;
  }

  /// Start of the copy, start of every chapter, end of the copy.
  static List<int> _anchors(BookCopy c) => [
    c.startMs,
    for (final chapter in c.chapters) chapter.startMs,
    c.endMs,
  ];

  static String _signatureOf(List<BookCopy> copies) {
    final facts = [
      copies.length,
      copies.first.chapters.length,
      for (final c in copies)
        for (final f in c.files) '${f.sizeBytes}:${f.durationMs}',
    ].join('\n');
    return sha256.convert(utf8.encode(facts)).toString();
  }
}

/// The complete copies in [book], or null when it holds none or when it is
/// not certain.
BookCopies? findBookCopies(BookDetails book) {
  final files = [...book.files]..sort((a, b) => a.index.compareTo(b.index));
  final chapters = [...book.chapters]
    ..sort((a, b) => a.index.compareTo(b.index));
  final total = chapters.length;
  if (files.length < 2 || total < 2 * BookCopyLimits.minDistinctLengths) {
    return null;
  }
  // Without every length the borders are unknown.
  if (files.any((f) => f.durationMs <= 0)) return null;
  final titles = [for (final c in chapters) normalizeTitle(c.title)];
  for (var i = 0; i < total; i++) {
    if (titles[i].isEmpty || chapters[i].endMs <= chapters[i].startMs) {
      return null;
    }
    if (i > 0 && chapters[i].startMs <= chapters[i - 1].startMs) return null;
  }
  // The most copies first: four copies are also two times two.
  final most = total ~/ BookCopyLimits.minDistinctLengths;
  for (var n = files.length < most ? files.length : most; n >= 2; n--) {
    if (total % n != 0) continue;
    final copies = _cut(files, chapters, n);
    if (copies != null && _areCopies(copies, titles)) {
      return BookCopies._(copies);
    }
  }
  return null;
}

/// [chapters] in [n] equal runs that each start at a file border, or null.
List<BookCopy>? _cut(List<BookFile> files, List<BookChapter> chapters, int n) {
  final length = chapters.length ~/ n;
  final starts = <int>[];
  var at = 0;
  for (final f in files) {
    starts.add(at);
    at += f.durationMs;
  }
  final firstFiles = [0];
  for (var run = 1; run < n; run++) {
    final first = chapters[run * length];
    final before = chapters[run * length - 1];
    final file = starts.lastIndexWhere((s) => s <= first.startMs);
    if (file <= firstFiles.last ||
        starts[file] <= before.startMs ||
        before.endMs - starts[file] > BookCopyLimits.chapterToleranceMs) {
      return null;
    }
    firstFiles.add(file);
  }
  return [
    for (var run = 0; run < n; run++)
      BookCopy._(
        index: run,
        files: files.sublist(
          firstFiles[run],
          run + 1 < n ? firstFiles[run + 1] : files.length,
        ),
        chapters: chapters.sublist(run * length, (run + 1) * length),
        startMs: starts[firstFiles[run]],
      ),
  ];
}

bool _areCopies(List<BookCopy> copies, List<String> titles) {
  final first = copies.first;
  final length = first.chapters.length;
  final lengths = [for (final c in first.chapters) c.endMs - c.startMs];
  if (!_lengthsSaySomething(lengths)) return false;
  for (final copy in copies.skip(1)) {
    if ((copy.durationMs - first.durationMs).abs() >
        BookCopyLimits.totalToleranceMs) {
      return false;
    }
    for (var i = 0; i < length; i++) {
      final a = first.chapters[i];
      final b = copy.chapters[i];
      if (titles[i] != titles[copy.index * length + i]) return false;
      if ((b.endMs - b.startMs - lengths[i]).abs() >
          BookCopyLimits.chapterToleranceMs) {
        return false;
      }
      // Gaps between chapters must agree too.
      if ((b.startMs - copy.startMs - a.startMs + first.startMs).abs() >
          BookCopyLimits.totalToleranceMs) {
        return false;
      }
    }
  }
  return true;
}

/// Whether [lengths] hold enough clearly different values to be a proof.
bool _lengthsSaySomething(List<int> lengths) {
  final sorted = [...lengths]..sort();
  var distinct = 0;
  int? last;
  for (final l in sorted) {
    if (last == null || l - last > BookCopyLimits.distinctLengthMs) {
      distinct++;
      last = l;
    }
  }
  return distinct >= BookCopyLimits.minDistinctLengths;
}
