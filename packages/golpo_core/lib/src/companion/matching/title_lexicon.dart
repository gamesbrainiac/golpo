/// Word tables for chapter title normalisation (add-companion-texts design
/// D5 step 1: "the words chapter/part/book/section in the languages of the
/// plugin set (English first, extensible table)").
library;

/// What a numeral in a title numbers.
enum OrdinalKind {
  /// "Chapter 4".
  chapter,

  /// "Part Two".
  part,

  /// "Book III".
  book,

  /// "Section 2".
  section,

  /// "Volume 1".
  volume,

  /// "Act One", "Episode 3".
  episode,

  /// "Track 01", "file01.mp3", "Disc 2".
  track,

  /// A numeral at the start of the title with no keyword ("XII. The Storm",
  /// "4. the storm", "01 - The Lamp").
  bare,
}

/// One number word: a value, its role in the number grammar and whether it
/// is an ordinal word ("first").
class NumberWord {
  /// Creates a number word.
  const NumberWord(this.value, this.role, {this.ordinal = false});

  /// 0 to 19, tens 20 to 90, 100 or 1000.
  final int value;

  /// How the word combines with its neighbours.
  final NumberWordRole role;

  /// True for "first", "twentieth" and the like.
  final bool ordinal;
}

/// Roles of a number word in the additive grammar ("one hundred and
/// twenty-first").
enum NumberWordRole {
  /// zero.
  zero,

  /// 1 to 9.
  unit,

  /// 10 to 19.
  teen,

  /// 20, 30 to 90.
  tens,

  /// hundred.
  hundred,

  /// thousand.
  thousand,
}

/// The extensible word tables of one language (or of several merged).
///
/// All words are stored folded (lower case, no diacritics, no punctuation).
class TitleLexicon {
  /// Creates a lexicon.
  const TitleLexicon({
    required this.kindWords,
    required this.optionalKindWords,
    required this.noiseWords,
    required this.connectorWords,
    required this.numberWords,
    required this.andWords,
    required this.fileExtensions,
  });

  /// Keywords that name what is numbered ("chapter" to [OrdinalKind.chapter])
  /// and are dropped from the name when a numeral follows them.
  final Map<String, OrdinalKind> kindWords;

  /// Keywords that are also ordinary words ("act", "file"): they count as
  /// keywords only when a numeral follows, and stay name words otherwise.
  /// Every entry is also in [kindWords].
  final Set<String> optionalKindWords;

  /// Words dropped from every name ("the").
  final Set<String> noiseWords;

  /// Words that may stand between a keyword and its numeral ("no",
  /// "number", "the").
  final Set<String> connectorWords;

  /// Number words with their values.
  final Map<String, NumberWord> numberWords;

  /// The word joining hundreds to the rest ("one hundred and five").
  final Set<String> andWords;

  /// File name extensions removed from the end of a title ("mp3").
  final Set<String> fileExtensions;

  /// A lexicon with the entries of both; entries of [other] win.
  TitleLexicon merge(TitleLexicon other) => TitleLexicon(
    kindWords: {...kindWords, ...other.kindWords},
    optionalKindWords: {...optionalKindWords, ...other.optionalKindWords},
    noiseWords: {...noiseWords, ...other.noiseWords},
    connectorWords: {...connectorWords, ...other.connectorWords},
    numberWords: {...numberWords, ...other.numberWords},
    andWords: {...andWords, ...other.andWords},
    fileExtensions: {...fileExtensions, ...other.fileExtensions},
  );

  /// English: the only language shipped; others are added with [merge].
  static const english = TitleLexicon(
    kindWords: {
      'chapter': OrdinalKind.chapter,
      'chap': OrdinalKind.chapter,
      'chapters': OrdinalKind.chapter,
      // Dickens' "Stave One" and Dante's "Canto I" number the chapters of
      // a book exactly as "Chapter" does.
      'stave': OrdinalKind.chapter,
      'canto': OrdinalKind.chapter,
      'ch': OrdinalKind.chapter,
      'part': OrdinalKind.part,
      'pt': OrdinalKind.part,
      'parts': OrdinalKind.part,
      'book': OrdinalKind.book,
      'bk': OrdinalKind.book,
      'books': OrdinalKind.book,
      'section': OrdinalKind.section,
      'sec': OrdinalKind.section,
      'sections': OrdinalKind.section,
      'volume': OrdinalKind.volume,
      'vol': OrdinalKind.volume,
      'act': OrdinalKind.episode,
      'episode': OrdinalKind.episode,
      'track': OrdinalKind.track,
      'file': OrdinalKind.track,
      'disc': OrdinalKind.track,
      'disk': OrdinalKind.track,
      'cd': OrdinalKind.track,
    },
    optionalKindWords: {
      'ch',
      'sec',
      'pt',
      'bk',
      'act',
      'episode',
      'track',
      'file',
      'disc',
      'disk',
      'cd',
    },
    noiseWords: {'the', 'a', 'an'},
    connectorWords: {'the', 'no', 'nr', 'number'},
    andWords: {'and'},
    fileExtensions: {
      'mp3',
      'm4a',
      'm4b',
      'aac',
      'ogg',
      'opus',
      'flac',
      'wav',
      'wma',
      'txt',
    },
    numberWords: _englishNumbers,
  );
}

const _englishNumbers = <String, NumberWord>{
  'zero': NumberWord(0, NumberWordRole.zero),
  'one': NumberWord(1, NumberWordRole.unit),
  'two': NumberWord(2, NumberWordRole.unit),
  'three': NumberWord(3, NumberWordRole.unit),
  'four': NumberWord(4, NumberWordRole.unit),
  'five': NumberWord(5, NumberWordRole.unit),
  'six': NumberWord(6, NumberWordRole.unit),
  'seven': NumberWord(7, NumberWordRole.unit),
  'eight': NumberWord(8, NumberWordRole.unit),
  'nine': NumberWord(9, NumberWordRole.unit),
  'ten': NumberWord(10, NumberWordRole.teen),
  'eleven': NumberWord(11, NumberWordRole.teen),
  'twelve': NumberWord(12, NumberWordRole.teen),
  'thirteen': NumberWord(13, NumberWordRole.teen),
  'fourteen': NumberWord(14, NumberWordRole.teen),
  'fifteen': NumberWord(15, NumberWordRole.teen),
  'sixteen': NumberWord(16, NumberWordRole.teen),
  'seventeen': NumberWord(17, NumberWordRole.teen),
  'eighteen': NumberWord(18, NumberWordRole.teen),
  'nineteen': NumberWord(19, NumberWordRole.teen),
  'twenty': NumberWord(20, NumberWordRole.tens),
  'thirty': NumberWord(30, NumberWordRole.tens),
  'forty': NumberWord(40, NumberWordRole.tens),
  'fourty': NumberWord(40, NumberWordRole.tens),
  'fifty': NumberWord(50, NumberWordRole.tens),
  'sixty': NumberWord(60, NumberWordRole.tens),
  'seventy': NumberWord(70, NumberWordRole.tens),
  'eighty': NumberWord(80, NumberWordRole.tens),
  'ninety': NumberWord(90, NumberWordRole.tens),
  'hundred': NumberWord(100, NumberWordRole.hundred),
  'thousand': NumberWord(1000, NumberWordRole.thousand),
  'first': NumberWord(1, NumberWordRole.unit, ordinal: true),
  'second': NumberWord(2, NumberWordRole.unit, ordinal: true),
  'third': NumberWord(3, NumberWordRole.unit, ordinal: true),
  'fourth': NumberWord(4, NumberWordRole.unit, ordinal: true),
  'fifth': NumberWord(5, NumberWordRole.unit, ordinal: true),
  'sixth': NumberWord(6, NumberWordRole.unit, ordinal: true),
  'seventh': NumberWord(7, NumberWordRole.unit, ordinal: true),
  'eighth': NumberWord(8, NumberWordRole.unit, ordinal: true),
  'ninth': NumberWord(9, NumberWordRole.unit, ordinal: true),
  'tenth': NumberWord(10, NumberWordRole.teen, ordinal: true),
  'eleventh': NumberWord(11, NumberWordRole.teen, ordinal: true),
  'twelfth': NumberWord(12, NumberWordRole.teen, ordinal: true),
  'thirteenth': NumberWord(13, NumberWordRole.teen, ordinal: true),
  'fourteenth': NumberWord(14, NumberWordRole.teen, ordinal: true),
  'fifteenth': NumberWord(15, NumberWordRole.teen, ordinal: true),
  'sixteenth': NumberWord(16, NumberWordRole.teen, ordinal: true),
  'seventeenth': NumberWord(17, NumberWordRole.teen, ordinal: true),
  'eighteenth': NumberWord(18, NumberWordRole.teen, ordinal: true),
  'nineteenth': NumberWord(19, NumberWordRole.teen, ordinal: true),
  'twentieth': NumberWord(20, NumberWordRole.tens, ordinal: true),
  'thirtieth': NumberWord(30, NumberWordRole.tens, ordinal: true),
  'fortieth': NumberWord(40, NumberWordRole.tens, ordinal: true),
  'fiftieth': NumberWord(50, NumberWordRole.tens, ordinal: true),
  'sixtieth': NumberWord(60, NumberWordRole.tens, ordinal: true),
  'seventieth': NumberWord(70, NumberWordRole.tens, ordinal: true),
  'eightieth': NumberWord(80, NumberWordRole.tens, ordinal: true),
  'ninetieth': NumberWord(90, NumberWordRole.tens, ordinal: true),
  'hundredth': NumberWord(100, NumberWordRole.hundred, ordinal: true),
  'thousandth': NumberWord(1000, NumberWordRole.thousand, ordinal: true),
};
