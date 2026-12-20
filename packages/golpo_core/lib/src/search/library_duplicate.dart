/// Is a plugin result already in the library? (pure Dart, no search UI types,
/// so the cost authority can reuse it for its `inLibrary` input.)
library;

import '../../library/models.dart';
import '../../library/normalize.dart';

/// How sure a duplicate match is.
enum LibraryMatchKind {
  /// The book records this plugin and item id as its source: it IS the book.
  exact,

  /// Only a normalised title and author match: a hint, never ownership.
  possible,
}

/// A library book a plugin result matches.
final class LibraryMatch {
  const LibraryMatch(this.kind, this.bookId);

  final LibraryMatchKind kind;
  final String bookId;

  @override
  bool operator ==(Object other) =>
      other is LibraryMatch && other.kind == kind && other.bookId == bookId;

  @override
  int get hashCode => Object.hash(kind, bookId);

  @override
  String toString() => 'LibraryMatch(${kind.name}, $bookId)';
}

/// The canonical source link a plugin book is recorded with at acquisition:
/// `golpo://plugin/<pluginId>/book/<itemId>` (design: hand-off).
String pluginBookSourceUrl(String pluginId, String itemId) => Uri(
  scheme: 'golpo',
  host: 'plugin',
  pathSegments: [pluginId, 'book', itemId],
).toString();

/// The (plugin id, item id) a [pluginBookSourceUrl] holds, or null when
/// [url] is not exactly that shape.
({String pluginId, String itemId})? parsePluginBookSourceUrl(String? url) {
  if (url == null) return null;
  final Uri uri;
  try {
    uri = Uri.parse(url);
  } on FormatException {
    return null;
  }
  final s = uri.pathSegments;
  if (uri.scheme != 'golpo' ||
      uri.host != 'plugin' ||
      s.length != 3 ||
      s[1] != 'book' ||
      s[0].isEmpty ||
      s[2].isEmpty) {
    return null;
  }
  return (pluginId: s[0], itemId: s[2]);
}

/// The fuzzy key of a title or author: the library's own normaliser
/// (`normalizeTitle`: case, Latin diacritics, whitespace) plus punctuation
/// treated as a space. Nothing else is folded: no articles, no subtitles, no
/// "unabridged" suffixes and no name reordering, so "Dracula: A Novel" and
/// "Stoker, Bram" do NOT match "Dracula" and "Bram Stoker".
String duplicateKey(String text) =>
    normalizeTitle(text)
        .replaceAll(_nonWord, ' ')
        .replaceAll(_spaces, ' ')
        .trim();

final RegExp _nonWord = RegExp(r'[^\p{L}\p{N}\s]+', unicode: true);
final RegExp _spaces = RegExp(r'\s+');

/// Most authors of one result looked at (bounded work on hostile input).
const int _maxAuthorsChecked = 5;

/// An index over a library snapshot: built once per query in one pass, then
/// every lookup is a hash lookup (no per-result query).
///
/// False-positive stance: when unsure, no hint. A hint needs BOTH a non-empty
/// title key and a non-empty author key to be equal; a title alone or an
/// author alone never matches.
final class LibraryDuplicateIndex {
  LibraryDuplicateIndex._(this._exact, this._fuzzy);

  /// Indexes [books]; when two books collide the first one given wins.
  factory LibraryDuplicateIndex.fromBooks(Iterable<LibraryBook> books) {
    final exact = <String, String>{};
    final fuzzy = <String, String>{};
    for (final b in books) {
      final source = parsePluginBookSourceUrl(b.sourceUrl);
      if (source != null && source.pluginId == b.sourceId) {
        exact.putIfAbsent(_pair(source.pluginId, source.itemId), () => b.id);
      }
      final title = duplicateKey(b.title);
      final author = duplicateKey(b.author ?? '');
      if (title.isNotEmpty && author.isNotEmpty) {
        fuzzy.putIfAbsent(_pair(title, author), () => b.id);
      }
    }
    return LibraryDuplicateIndex._(exact, fuzzy);
  }

  /// An index of nothing.
  static final LibraryDuplicateIndex empty = LibraryDuplicateIndex._(
    const {},
    const {},
  );

  final Map<String, String> _exact;
  final Map<String, String> _fuzzy;

  /// The library book a plugin result is or may be, or null.
  LibraryMatch? match({
    required String pluginId,
    required String itemId,
    required String title,
    List<String> authors = const [],
  }) {
    final id = _exact[_pair(pluginId, itemId)];
    if (id != null) return LibraryMatch(LibraryMatchKind.exact, id);
    final t = duplicateKey(title);
    if (t.isEmpty) return null;
    for (final a in authors.take(_maxAuthorsChecked)) {
      final k = duplicateKey(a);
      if (k.isEmpty) continue;
      final hit = _fuzzy[_pair(t, k)];
      if (hit != null) return LibraryMatch(LibraryMatchKind.possible, hit);
    }
    return null;
  }
}

String _pair(String a, String b) => '$a\u0000$b';
