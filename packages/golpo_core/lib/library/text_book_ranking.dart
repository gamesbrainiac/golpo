/// Ranks library books against a text result for the "Choose an audiobook"
/// sheet of add-companion-texts (task 1.20). Pure and deterministic.
///
/// The rule, in order:
///  1. Keys: the library's own `normalizeTitle`, then punctuation read as a
///     space; words are the runs of letters and digits.
///  2. Title score: 1.0 when the keys are equal (an exact normalised match);
///     0.9 when one title's words appear whole and in a row inside the other
///     ("Dracula" in "Dracula A Novel"); otherwise 0.8 times the Jaccard
///     overlap of the word sets (0 when they share no word).
///  3. Author score: the best Jaccard overlap of the word sets of the book's
///     author against each author of the text, so "Stoker, Bram" equals
///     "Bram Stoker"; 0 when either side has no author.
///  4. Order: title score (high first), then author score (high first), then
///     the book's normalised title (a to z), then its id.
/// A book is "similar" when either score is above 0; the others follow the
/// similar ones, in the same order.
library;

import 'normalize.dart';

/// What the ranking needs of a library book.
typedef RankableBook = ({String id, String title, String? author});

/// How one book scored against a text.
final class RankedBook {
  const RankedBook({
    required this.id,
    required this.titleScore,
    required this.authorScore,
  });

  final String id;

  /// 1.0 exact, 0.9 contained, below 0.8 for a partial word overlap, 0 none.
  final double titleScore;

  /// 0 to 1.
  final double authorScore;

  /// Whether the title is an exact normalised match.
  bool get isExactTitle => titleScore == 1.0;

  /// Whether the book resembles the text in title or author.
  bool get isSimilar => titleScore > 0 || authorScore > 0;
}

final RegExp _nonWord = RegExp(r'[^\p{L}\p{N}\s]+', unicode: true);

List<String> _words(String text) {
  final key = normalizeTitle(text).replaceAll(_nonWord, ' ').trim();
  return key.isEmpty ? const [] : key.split(RegExp(r'\s+'));
}

bool _containsRun(List<String> outer, List<String> inner) {
  if (inner.isEmpty || inner.length > outer.length) return false;
  for (var i = 0; i + inner.length <= outer.length; i++) {
    var all = true;
    for (var j = 0; j < inner.length; j++) {
      if (outer[i + j] != inner[j]) {
        all = false;
        break;
      }
    }
    if (all) return true;
  }
  return false;
}

double _jaccard(Set<String> a, Set<String> b) {
  if (a.isEmpty || b.isEmpty) return 0;
  final shared = a.intersection(b).length;
  return shared / (a.length + b.length - shared);
}

double _titleScore(List<String> text, List<String> book) {
  if (text.isEmpty || book.isEmpty) return 0;
  if (text.join(' ') == book.join(' ')) return 1;
  if (_containsRun(text, book) || _containsRun(book, text)) return 0.9;
  return 0.8 * _jaccard(text.toSet(), book.toSet());
}

/// [books] ranked against a text called [title] by [authors], best first.
List<RankedBook> rankBooksForText({
  required String title,
  required List<String> authors,
  required Iterable<RankableBook> books,
}) {
  final textTitle = _words(title);
  final textAuthors = [
    for (final a in authors)
      if (_words(a).isNotEmpty) _words(a).toSet(),
  ];
  final scored = <(RankedBook, String)>[];
  for (final b in books) {
    final author = b.author == null ? <String>{} : _words(b.author!).toSet();
    var authorScore = 0.0;
    for (final a in textAuthors) {
      final s = _jaccard(a, author);
      if (s > authorScore) authorScore = s;
    }
    scored.add((
      RankedBook(
        id: b.id,
        titleScore: _titleScore(textTitle, _words(b.title)),
        authorScore: authorScore,
      ),
      normalizeTitle(b.title),
    ));
  }
  scored.sort((x, y) {
    final t = y.$1.titleScore.compareTo(x.$1.titleScore);
    if (t != 0) return t;
    final a = y.$1.authorScore.compareTo(x.$1.authorScore);
    if (a != 0) return a;
    final n = x.$2.compareTo(y.$2);
    return n != 0 ? n : x.$1.id.compareTo(y.$1.id);
  });
  return [for (final s in scored) s.$1];
}
