/// The words of the choice between copies of one audiobook (add-search-and-
/// downloads task 4.10).
library;

import 'package:golpo/features/search/search_text.dart';
import 'package:golpo_core/golpo_core.dart';

abstract final class CopiesText {
  static const action = 'Choose a copy to keep';
  static const title = 'Which copy do you want to keep?';
  static const cancel = 'Cancel';
  static const keepOne = 'Keep this copy';

  /// "Choose a copy of Dune to keep".
  static String actionSpoken(String book) => 'Choose a copy of $book to keep';

  static String _times(int n) => n == 2 ? 'twice' : '$n times';

  /// The second line of the book's row: "2 copies", which has room on a
  /// narrow phone with large text.
  static String rowNotice(int n) => '$n copies';

  /// [rowNotice] for a screen reader.
  static String rowNoticeSpoken(int n) => 'Same audiobook ${_times(n)}';

  /// The notice on the book's page.
  static String bookNotice(int n) =>
      'This book holds the same audiobook ${_times(n)}. That makes it too '
      'long and takes more space than it needs.';

  /// The first line of the choice.
  static String intro(String book, int n) =>
      '"$book" holds the same audiobook ${_times(n)}.';

  static const _ordinals = ['First', 'Second', 'Third', 'Fourth', 'Fifth'];

  /// "First copy".
  static String name(int index) => index < _ordinals.length
      ? '${_ordinals[index]} copy'
      : 'Copy ${index + 1}';

  /// "M4B, 1.25 GB, 23 h 26 min" or "MP3, 24 files, ...".
  static String facts(BookCopy copy) =>
      _facts(copy, SearchScreenText.duration((copy.durationMs / 1000).round()));

  /// [facts] with the length in words.
  static String factsSpoken(BookCopy copy) => _facts(
    copy,
    SearchScreenText.durationSpoken((copy.durationMs / 1000).round()),
  );

  static String _facts(BookCopy copy, String duration) => [
    copy.format ?? 'Audio',
    if (copy.files.length > 1) '${copy.files.length} files',
    if (copy.sizeBytes > 0) formatBookSize(copy.sizeBytes),
    duration,
  ].join(', ');

  /// Why a copy is preselected.
  static String suggestion(CopySuggestionReason reason) => switch (reason) {
    CopySuggestionReason.larger => 'Suggested: the larger one',
    CopySuggestionReason.first => 'Suggested: the first one',
  };

  /// "Keep both" or "Keep all 3".
  static String keepAll(int n) => n == 2 ? 'Keep both' : 'Keep all $n';

  static const keepAllFacts = 'The book stays as it is.';

  /// What confirming does. [kept] null is "Keep both".
  static String effect(BookCopies copies, int? kept) {
    if (kept == null) {
      return 'Nothing is removed, and Golpo does not ask about this book '
          'again.';
    }
    final others = [
      for (final c in copies.copies)
        if (c.index != kept) c,
    ];
    final one = others.length == 1;
    final other = one ? 'The other copy' : 'The other copies';
    final leaves = one ? 'leaves' : 'leave';
    final freed = copies.freedBytes(kept);
    final linked = others.every((c) => c.isLinked);
    final some = others.any((c) => c.hasLinked);
    return [
      'Your place, bookmarks and text matches move to the copy you keep.',
      if (linked)
        '$other $leaves this book. The files stay in your folder.'
      else ...[
        '$other ${one ? 'is' : 'are'} deleted from this device, which frees '
            '${formatBookSize(freed)}.',
        if (some) 'Files in your own folder stay there.',
      ],
      'This cannot be undone.',
    ].join(' ');
  }

  /// After a copy was kept.
  static String done(int kept, KeepCopyDone result) => [
    '${name(kept)} kept.',
    if (result.freedBytes > 0) '${formatBookSize(result.freedBytes)} freed.',
    if (result.leftovers > 0)
      'Some files could not be deleted yet. Golpo tries again at the next '
          'start.',
  ].join(' ');

  /// Why nothing was changed.
  static String refused(KeepCopyRefusal reason) => switch (reason) {
    KeepCopyRefusal.notFound => 'This book is no longer in your library.',
    KeepCopyRefusal.changed =>
      'The files of this book have changed. Nothing was removed.',
    KeepCopyRefusal.downloading =>
      'This book is still being downloaded. Try again when it is finished. '
          'Nothing was removed.',
    KeepCopyRefusal.keptFileMissing =>
      'A file of the copy you chose is not on this device. Nothing was '
          'removed.',
    KeepCopyRefusal.failed =>
      'The copy could not be removed. Your book is unchanged.',
  };
}
