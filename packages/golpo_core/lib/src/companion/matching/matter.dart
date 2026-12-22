/// Front and back matter classification (add-companion-texts task 3.3,
/// design D8 step 2): which chapter titles are not story chapters ("Title
/// page", "Contents", "Preface", licence, credits, Gutenberg markers) and
/// so stay out of ordinal alignment.
///
/// Pure, deterministic, never throws, linear in the title length. Titles
/// are untrusted: they arrive already normalised and bounded.
library;

import 'normalise.dart';
import 'title_lexicon.dart';

/// Where a chapter title sits in the book.
enum MatterPlacement {
  /// Story chapter: takes part in ordinal alignment.
  body,

  /// Before the story (title page, preface, opening credits).
  front,

  /// After the story (end credits, notes, index, licence at the end).
  back,
}

/// The kinds of front and back matter. Each kind has a default placement;
/// [flexible] kinds are placed by position in the list (first half front,
/// second half back).
enum MatterKind {
  /// "Title page", "Half title".
  titlePage(MatterPlacement.front),

  /// "Contents", "Table of contents".
  contents(MatterPlacement.front),

  /// "Preface", "Author's preface".
  preface(MatterPlacement.front),

  /// "Foreword".
  foreword(MatterPlacement.front),

  /// "Introduction", "Introduction by the reader" (audio).
  introduction(MatterPlacement.front),

  /// "Dedication".
  dedication(MatterPlacement.front),

  /// "Copyright", "Copyright notice".
  copyright(MatterPlacement.front),

  /// "Licence", "License", "The full Project Gutenberg License": placed by
  /// position.
  licence(MatterPlacement.front, flexible: true),

  /// "Opening credits" (audio).
  openingCredits(MatterPlacement.front),

  /// "End credits", "Closing credits" (audio).
  endCredits(MatterPlacement.back),

  /// "LibriVox disclaimer", "Disclaimer" (audio).
  disclaimer(MatterPlacement.front),

  /// "About this edition", "Transcriber's notes", "Publisher's note".
  aboutEdition(MatterPlacement.front),

  /// "Acknowledgements": placed by position.
  acknowledgements(MatterPlacement.back, flexible: true),

  /// Project Gutenberg header and footer titles ("The Project Gutenberg
  /// eBook of ...", "*** START OF ...", "*** END OF ..."): placed by
  /// position unless the title says start or end.
  gutenberg(MatterPlacement.front, flexible: true),

  /// "Afterword", "Afterward".
  afterword(MatterPlacement.back),

  /// "Appendix", "Appendices".
  appendix(MatterPlacement.back),

  /// "Notes", "Endnotes", "Footnotes".
  notes(MatterPlacement.back),

  /// "Glossary".
  glossary(MatterPlacement.back),

  /// "Index".
  bookIndex(MatterPlacement.back),

  /// "About the author".
  aboutAuthor(MatterPlacement.back);

  const MatterKind(this.defaultPlacement, {this.flexible = false});

  /// The placement when the kind is not [flexible].
  final MatterPlacement defaultPlacement;

  /// True when position in the list decides front or back.
  final bool flexible;
}

/// The classification of one chapter title.
class MatterClass {
  const MatterClass._(this.placement, this.kind);

  /// A story chapter.
  static const body = MatterClass._(MatterPlacement.body, null);

  /// Front or back matter of [kind] at [placement].
  const MatterClass.matter(MatterPlacement placement, MatterKind kind)
    : this._(placement, kind);

  /// Body, front or back.
  final MatterPlacement placement;

  /// The matter kind, or null for body.
  final MatterKind? kind;

  /// True for front and back matter.
  bool get isMatter => placement != MatterPlacement.body;

  @override
  bool operator ==(Object other) =>
      other is MatterClass &&
      other.placement == placement &&
      other.kind == kind;

  @override
  int get hashCode => Object.hash(placement, kind);

  @override
  String toString() =>
      kind == null ? placement.name : '${placement.name} ${kind!.name}';
}

/// The keyword table: folded phrases to matter kinds, plus the Gutenberg
/// marker words. Extensible like [TitleLexicon]: [merge] adds entries of
/// another language or source, and the entries of the other table win.
class MatterLexicon {
  MatterLexicon._(this._phrases);

  /// Builds a table from phrases written as people write them ("Table of
  /// contents", "Author's preface"). Each phrase is folded with [titles]
  /// (so noise words and case do not matter) and stored under its
  /// normalised name.
  factory MatterLexicon.fromPhrases(
    Map<String, MatterKind> phrases, {
    TitleLexicon titles = TitleLexicon.english,
  }) {
    final folded = <String, MatterKind>{};
    for (final entry in phrases.entries) {
      final key = normaliseChapterTitle(entry.key, lexicon: titles).name;
      if (key.isNotEmpty) folded[key] = entry.value;
    }
    return MatterLexicon._(Map.unmodifiable(folded));
  }

  /// Folded name to kind.
  final Map<String, MatterKind> _phrases;

  /// A table with the entries of both; entries of [other] win.
  MatterLexicon merge(MatterLexicon other) =>
      MatterLexicon._(Map.unmodifiable({..._phrases, ...other._phrases}));

  /// The number of phrases in the table.
  int get length => _phrases.length;

  /// The English table.
  static final MatterLexicon english = MatterLexicon.fromPhrases({
    'title page': MatterKind.titlePage,
    'half title': MatterKind.titlePage,
    'contents': MatterKind.contents,
    'table of contents': MatterKind.contents,
    'preface': MatterKind.preface,
    "author's preface": MatterKind.preface,
    'foreword': MatterKind.foreword,
    'introduction': MatterKind.introduction,
    'dedication': MatterKind.dedication,
    'copyright': MatterKind.copyright,
    'copyright notice': MatterKind.copyright,
    'licence': MatterKind.licence,
    'license': MatterKind.licence,
    'opening credits': MatterKind.openingCredits,
    'opening credit': MatterKind.openingCredits,
    'end credits': MatterKind.endCredits,
    'closing credits': MatterKind.endCredits,
    'closing credit': MatterKind.endCredits,
    'librivox disclaimer': MatterKind.disclaimer,
    'disclaimer': MatterKind.disclaimer,
    'about this edition': MatterKind.aboutEdition,
    'about this recording': MatterKind.aboutEdition,
    "transcriber's note": MatterKind.aboutEdition,
    "transcriber's notes": MatterKind.aboutEdition,
    "publisher's note": MatterKind.aboutEdition,
    "publisher's notes": MatterKind.aboutEdition,
    'acknowledgements': MatterKind.acknowledgements,
    'acknowledgments': MatterKind.acknowledgements,
    'acknowledgement': MatterKind.acknowledgements,
    'acknowledgment': MatterKind.acknowledgements,
    'afterword': MatterKind.afterword,
    'afterward': MatterKind.afterword,
    'appendix': MatterKind.appendix,
    'appendices': MatterKind.appendix,
    'notes': MatterKind.notes,
    'endnotes': MatterKind.notes,
    'footnotes': MatterKind.notes,
    'glossary': MatterKind.glossary,
    'index': MatterKind.bookIndex,
    'about the author': MatterKind.aboutAuthor,
    'about the authors': MatterKind.aboutAuthor,
    'about author': MatterKind.aboutAuthor,
  });
}

/// Folded words of the Gutenberg markers.
const _gutenbergName = ['project', 'gutenberg'];
const _licenceWords = {'licence', 'license'};

/// Classifies one normalised chapter [title] at [index] of [count] titles
/// in list order. Rules, in order:
///
/// 1. A numbered title is body. A chapter, part, book, section, volume or
///    episode numeral makes it body, so "Chapter 3: The Index Case" is body.
///    Bare numerals ("01 - Opening Credits") and track numbers do not.
/// 2. A Project Gutenberg marker: "start of" or "end of" the Project
///    Gutenberg eBook is front or back; a licence (the word licence or
///    license) is a licence, placed by position; any other title naming the
///    Project Gutenberg is a gutenberg header or footer, placed by position.
/// 3. The keyword table: the whole name equals a phrase, or the name is a
///    phrase followed by "by" ("Introduction by Jane Doe", "Foreword by
///    the translator"). Phrases never match inside a longer title
///    ("Introduction to the Storm" is body).
/// 4. Anything else is body.
///
/// Position is used only for flexible kinds; keywords decide everything
/// else. Prologue and epilogue are body (they are story chapters).
MatterClass classifyMatter(
  NormalisedTitle title, {
  required int index,
  required int count,
  MatterLexicon? lexicon,
}) {
  final table = lexicon ?? MatterLexicon.english;
  for (final o in title.ordinals) {
    if (o.kind != OrdinalKind.bare && o.kind != OrdinalKind.track) {
      return MatterClass.body;
    }
  }
  final names = title.nameTokens;
  if (names.isEmpty) return MatterClass.body;

  final gutenberg = _indexOfSequence(names, _gutenbergName);
  if (gutenberg >= 0) {
    // "start of" or "end of" in the two words before "project gutenberg".
    final before = names.sublist(gutenberg < 2 ? 0 : gutenberg - 2, gutenberg);
    if (before.contains('end')) {
      return const MatterClass.matter(
        MatterPlacement.back,
        MatterKind.gutenberg,
      );
    }
    if (before.contains('start')) {
      return const MatterClass.matter(
        MatterPlacement.front,
        MatterKind.gutenberg,
      );
    }
    if (names.any(_licenceWords.contains)) {
      return _place(MatterKind.licence, index, count);
    }
    return _place(MatterKind.gutenberg, index, count);
  }

  final kind = _keyword(names, table);
  if (kind == null) return MatterClass.body;
  return _place(kind, index, count);
}

/// Classifies every title of one list. Same as [classifyMatter] for each
/// title, with its index and the list length.
List<MatterClass> classifyMatterAll(
  List<NormalisedTitle> titles, {
  MatterLexicon? lexicon,
}) => [
  for (var i = 0; i < titles.length; i++)
    classifyMatter(titles[i], index: i, count: titles.length, lexicon: lexicon),
];

MatterClass _place(MatterKind kind, int index, int count) {
  final MatterPlacement placement;
  if (!kind.flexible) {
    placement = kind.defaultPlacement;
  } else if (count <= 1 || 2 * index < count) {
    placement = MatterPlacement.front;
  } else {
    placement = MatterPlacement.back;
  }
  return MatterClass.matter(placement, kind);
}

/// The keyword kind for [names], or null. Tries the whole name, then the
/// part before the first "by".
MatterKind? _keyword(List<String> names, MatterLexicon lexicon) {
  final whole = lexicon._phrases[names.join(' ')];
  if (whole != null) return whole;
  final by = names.indexOf('by');
  if (by > 0) {
    return lexicon._phrases[names.sublist(0, by).join(' ')];
  }
  return null;
}

/// First index where [pattern] occurs in [tokens], or -1. Linear in the
/// token count for the short fixed patterns used here.
int _indexOfSequence(List<String> tokens, List<String> pattern) {
  for (var i = 0; i + pattern.length <= tokens.length; i++) {
    var ok = true;
    for (var j = 0; j < pattern.length; j++) {
      if (tokens[i + j] != pattern[j]) {
        ok = false;
        break;
      }
    }
    if (ok) return i;
  }
  return -1;
}
