/// The words of "Find missing details" (complete-book-details task 3.2).
library;

import 'package:golpo/features/plugins/enrichment/details_search.dart';

abstract final class DetailsSearchText {
  static const action = 'Find missing details';
  static const cancel = 'Cancel';
  static const start = 'Start';
  static const hide = 'Hide';
  static const stop = 'Stop';
  static const goOn = 'Go on';
  static const done = 'Done';
  static const tryAgain = 'Try again';
  static const openPlugins = 'Open plugins';

  static const runningTitle = 'Finding missing details';
  static const stoppedTitle = 'Search stopped';
  static const finishedTitle = 'Search finished';

  static const noBooks = 'There are no books here.';
  static const noSource =
      'No plugin that can look up book details is turned on. Add one or turn '
      'one on under Plugins, then try again. Nothing was sent.';

  static String books(int n) => n == 1 ? '1 book' : '$n books';

  static String what(int n) =>
      'Golpo looks for what is missing, such as the narrator, the description '
      'or the cover, for ${n == 1 ? 'this book' : '$n books, one at a time'}. '
      'What you entered and what your files say stays as it is.';

  /// What leaves the device (design D5).
  static String sent(int n) =>
      '${n == 1 ? 'The' : "Each book's"} title and author are sent, and the '
      'ISBN if Golpo knows it. File names and your place in a book are never '
      'sent.';
  static const sentTo = 'Sent to';

  static String progress(int done, int total) =>
      '$done of ${books(total)} looked up';

  /// [at] is the time of day the wait ends.
  static String waiting(String plugin, String at) =>
      '$plugin asked Golpo to wait. The search goes on by itself at $at.';

  static String stopped(DetailsSearchStop reason) => switch (reason) {
    DetailsSearchStop.user => 'The details found so far stay.',
    DetailsSearchStop.noAnswer =>
      'No plugin gave an answer. Check your connection, then go on. The '
          'details found so far stay.',
    DetailsSearchStop.noSource =>
      'None of the plugins of this search can be asked now. The details '
          'found so far stay.',
  };

  static String signIn(String plugin) =>
      '$plugin needs you to sign in. Sign in on its plugin page, then search '
      'again.';
  static String openPlugin(String plugin) => 'Open $plugin';

  static String leftOut(String plugin) =>
      '$plugin asked Golpo to wait too often and was left out.';

  static String filled(int n) => 'Details added to ${books(n)}';
  static String nothingMissing(int n) => n == 1
      ? '1 book had all its details already'
      : '$n books had all their details already';
  static String choose(int n) => 'Choose a match for ${books(n)}';
  static const chooseLater =
      'Or choose later with "Review details" in the menu of a book.';
  static String nothingFound(int n) => 'Nothing found for ${books(n)}';
  static String failed(int n) => 'No answer for ${books(n)}';

  /// The line in the library while there is a search.
  static String strip(DetailsSearchState s) => switch (s.phase) {
    DetailsSearchPhase.running when s.waiting != null =>
      '$runningTitle: waiting for ${s.nameOf(s.waiting!.pluginId)}',
    DetailsSearchPhase.running =>
      '$runningTitle: ${s.done.length} of ${s.books.length}',
    DetailsSearchPhase.stopped =>
      'Search for details stopped: ${s.done.length} of ${s.books.length}',
    _ => 'Search for details finished',
  };
}
