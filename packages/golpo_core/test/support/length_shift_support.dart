/// Fixtures of the length check (add-companion-texts task 3.31).
library;

import 'package:golpo_core/golpo_core.dart';

/// Chapter lengths of a real recording and the words of its text: LibriVox
/// (public domain) and Project Gutenberg (public domain in the USA), from the
/// books of `docs/chapter-length-study.md`. Numbers only.
final class RealBook {
  const RealBook(this.title, this.librivoxId, this.seconds, this.words);

  final String title;
  final int librivoxId;

  /// Seconds per chapter.
  final List<int> seconds;

  /// Counted words per chapter.
  final List<int> words;
}

/// One reader.
const secretGarden = RealBook(
  'The Secret Garden',
  56,
  [
    808, 1056, 623, 2037, 859, 913, 822, 1067, 1264, 1556, 1059, 1125, 1728, //
    1443, 1491, 947, 984, 907, 1441, 1132, 1358, 731, 1700, 1559, 935, 1246,
    2114,
  ],
  [
    1908, 2709, 1470, 5334, 2241, 2274, 2006, 2736, 3130, 3760, 2464, 2593, //
    4221, 3708, 3931, 2380, 2328, 2216, 3544, 2550, 3285, 1628, 4047, 3947,
    2408, 3080, 5185,
  ],
);

/// Several readers.
const scarletLetter = RealBook(
  'The Scarlet Letter',
  952,
  [
    2807, 193, 1230, 1286, 1015, 1276, 1351, 973, 1113, 1328, 1388, 1053, //
    1553, 1213, 908, 930, 858, 1601, 843, 989, 1268, 1141, 1754, 1002, 884,
  ],
  [
    15112, 501, 3514, 3209, 2388, 3498, 3472, 2507, 3150, 3535, 3341, 2472, //
    3820, 2967, 2253, 2297, 2231, 3295, 2161, 2424, 3878, 3168, 3766, 3097,
    2119,
  ],
);

/// One reader, chapters of nearly equal length.
const treasureIsland = RealBook(
  'Treasure Island',
  7996,
  [
    952, 899, 851, 823, 720, 810, 754, 719, 758, 766, 900, 769, 709, 748, //
    907, 634, 569, 615, 778, 764, 797, 792, 627, 782, 689, 1150, 809, 1105,
    890, 939, 890, 814, 790, 740,
  ],
  [
    2229, 2262, 2175, 2155, 1862, 1977, 1849, 1791, 1726, 1946, 2088, 1853, //
    1806, 1936, 2249, 1653, 1487, 1490, 2025, 1914, 2024, 2103, 1598, 1993,
    1718, 2964, 2174, 2761, 2139, 2349, 2286, 1971, 2016, 1913,
  ],
);

/// An audiobook and its text as the check sees them.
final class ShiftCase {
  ShiftCase(this.audioTitles, this.seconds, this.textTitles, this.words);

  /// [book] with matching numbers on both sides.
  factory ShiftCase.right(RealBook book) => ShiftCase(
    _chapters(book.seconds.length),
    [...book.seconds],
    _chapters(book.words.length),
    [...book.words],
  );

  /// [book] whose text chapter [at] (from 0) has no number of its own, like
  /// 5.5; the audio counts on, so every match from there is one off.
  factory ShiftCase.half(RealBook book, int at, {String? title}) => ShiftCase(
    _chapters(book.seconds.length),
    [...book.seconds],
    _withExtra(book.words.length - 1, at, title ?? 'Chapter $at.5'),
    [...book.words],
  );

  /// [book] with a short interlude before chapter [at] on both sides; the
  /// audio counts it.
  factory ShiftCase.interlude(
    RealBook book,
    int at, {
    required int seconds,
    required int words,
  }) => ShiftCase(
    _chapters(book.seconds.length + 1),
    [...book.seconds]..insert(at, seconds),
    _withExtra(book.words.length, at, 'Interlude'),
    [...book.words]..insert(at, words),
  );

  /// [book] with an interlude in the text that is not read aloud: the
  /// matches by number are right.
  factory ShiftCase.unread(RealBook book, int at, {required int words}) =>
      ShiftCase(
        _chapters(book.seconds.length),
        [...book.seconds],
        _withExtra(book.words.length, at, 'Interlude'),
        [...book.words]..insert(at, words),
      );

  List<String> audioTitles;
  List<num?> seconds;
  List<String> textTitles;
  List<int> words;

  /// Keeps the first [n] audio chapters.
  void cutAudio(int n) {
    audioTitles = audioTitles.sublist(0, n);
    seconds = seconds.sublist(0, n);
  }

  List<Duration?> get lengths => [
    for (final s in seconds)
      s == null ? null : Duration(milliseconds: (s * 1000).round()),
  ];

  /// The matches the app itself makes, with [manual] rows.
  StoredMatches stored({Map<int, int?> manual = const {}}) {
    final a = alignChapters(audioTitles, textTitles, fixed: manual);
    return StoredMatches(
      rows: matchRowsOf(a, manual),
      meta: MatchMeta(
        fingerprint: 'fp',
        textId: 't',
        orderOnly: a.orderOnly,
        noChapters: a.noChapters,
        overLimit: a.overLimit,
        audioTitles: audioTitles,
        textTitles: textTitles,
      ),
    );
  }

  LengthShift? measure() => measureLengthShift(
    stored: stored(),
    audioLengths: lengths,
    textWords: words,
  );

  LengthShift? find({Map<int, int?> manual = const {}}) => findLengthShift(
    stored: stored(manual: manual),
    audioLengths: lengths,
    textWords: words,
  );
}

List<String> _chapters(int n) => [for (var i = 1; i <= n; i++) 'Chapter $i'];

List<String> _withExtra(int n, int at, String title) =>
    _chapters(n)..insert(at, title);

/// The audio side of a [ShiftCase] in the library.
final class ShiftAudio implements AudioChapterLibrary {
  ShiftAudio(this.book);

  ShiftCase book;

  @override
  Future<AudioBookFacts?> read(String bookId) async => AudioBookFacts(
    title: 'Book',
    files: [
      for (final (i, title) in book.audioTitles.indexed)
        AudioFileFacts(
          index: i,
          name: '$title.mp3',
          duration: book.lengths[i] ?? Duration.zero,
        ),
    ],
  );
}

/// The text side of a [ShiftCase]: titles and stored word counts.
final class ShiftText implements TextChapterTitles, TextChapterWords {
  ShiftText(this.book);

  ShiftCase book;

  /// No word counts are stored.
  bool noWords = false;

  /// How often the word counts were read.
  int wordReads = 0;

  @override
  Future<List<String>?> titlesOf(String textId) async => book.textTitles;

  @override
  Future<List<int>?> wordsOf(String textId) async {
    wordReads++;
    return noWords ? null : book.words;
  }
}
