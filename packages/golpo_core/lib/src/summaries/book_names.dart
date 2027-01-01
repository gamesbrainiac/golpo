/// The people and places of a book as the Recap tab shows them
/// (add-book-summaries design D20).
///
/// How a screen uses them:
///
/// - `SummaryService.recap` gives them with everything else (`RecapReady.names`)
///   and asks nobody. Every name occurs in the text heard, and no line comes
///   from a place beyond it.
/// - `SummaryService.findNames` makes what is missing. Start it when a story so
///   far has ended well: names never hold the story up. Read the recap again
///   when it has ended, however it ended, or after each step: finished chapters
///   are kept and are in the list at once.
/// - A tap on a [HeardName] asks for the summary of its [HeardName.subject].
///   Golpo then looks for all its names.
///
/// The names and lines were written by an AI and can be wrong, so the label of
/// a summary belongs on the list too.
library;

import 'name_query.dart';
import 'summary_store.dart';

/// A person or a place.
final class HeardName {
  /// Creates it.
  HeardName({
    required this.kind,
    required List<String> names,
    required this.line,
    required List<int> textChapters,
  }) : assert(names.isNotEmpty, 'an entry has a name'),
       names = List.unmodifiable(names),
       textChapters = List.unmodifiable(textChapters);

  /// [SummaryKind.character] or [SummaryKind.place].
  final SummaryKind kind;

  /// All names, the one to show first.
  final List<String> names;

  /// Who or what it is; null when the model did not say.
  final String? line;

  /// The text chapters in which it was found, in the order heard.
  final List<int> textChapters;

  /// What to ask for when the user taps it. Two entries can have the same one,
  /// when the book has two people of one name, so it is no key for a list.
  SummarySubject get subject => kind == SummaryKind.place
      ? SummarySubject.place(names.first)
      : SummarySubject.character(names.first);

  /// Whether [subject] is about this entry, under any of its names: a summary
  /// that is stored under another name than the first belongs here too.
  bool covers(SummarySubject subject) =>
      subject.kind == kind &&
      names.any((n) => NameQuery(n).key == NameQuery(subject.name ?? '').key);

  /// Without names, which are from the book.
  @override
  String toString() => 'HeardName(${kind.name}, ${names.length} names)';
}

/// See the library comment.
final class BookNames {
  /// Creates it.
  BookNames({
    required List<HeardName> entries,
    required List<int> missing,
    required this.isJoined,
    this.reaches,
    this.model,
  }) : entries = List.unmodifiable(entries),
       missing = List.unmodifiable(missing);

  /// No names, and none missing.
  const BookNames.none()
    : entries = const [],
      missing = const [],
      isJoined = true,
      reaches = null,
      model = null;

  /// People before places, and those with the most chapters first.
  final List<HeardName> entries;

  /// The text chapters whose names were not looked for yet, or only up to an
  /// earlier place. Chapters too short for a summary of their own are left out
  /// and not listed here.
  final List<int> missing;

  /// Whether the last request has joined the names of all the chapters in the
  /// list. Before that one person can stand in it twice.
  final bool isJoined;

  /// The furthest place the names come from; null when there are none yet.
  final SummaryPlace? reaches;

  /// The model that wrote the last of it, for the label.
  final String? model;

  /// Whether there is nothing left for `SummaryService.findNames` to do.
  bool get isComplete => missing.isEmpty && isJoined;

  @override
  String toString() =>
      'BookNames(${entries.length} entries, ${missing.length} chapters missing)';
}
