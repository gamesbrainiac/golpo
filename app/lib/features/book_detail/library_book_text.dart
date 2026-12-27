/// The words of the library-audiobook mode of the book detail screen.
library;

abstract final class LibraryBookText {
  static const back = 'Back';
  static const loading = 'Loading book';
  static const chaptersHeading = 'Chapters';
  static const notFound = 'This book is no longer in your library.';
  static const loadFailed = 'Could not load this book.';
  static const tryAgain = 'Try again';
  static const play = 'Play';
  static const resume = 'Resume';
  static const fileMissing = 'File missing';
  static const accessRemoved = 'Access to the file was removed';
  static const notDownloaded = 'Not downloaded to this device';
  static const partlyMissing = 'Some files are missing';
  static const currentChapter = 'current chapter';
  static const current = 'Now';
  static const finished = 'Finished';
  static const notStarted = 'Not started';
  static const editDetails = 'Edit details';
  static const markFinished = 'Mark finished';
  static const markUnfinished = 'Mark unfinished';
  static const resetProgress = 'Reset progress';
  static const findFile = 'Find the file';
  static const remove = 'Remove from library';
  static const delete = 'Delete';

  /// "Chapters (24)".
  static String chaptersTitle(int count) => '$chaptersHeading ($count)';

  /// "42% listened".
  static String listened(int percent) => '$percent% listened';

  /// "By Bram Stoker".
  static String authors(String name) => name;

  /// A chapter row's spoken label.
  static String chapterSpoken(
    int number,
    String title,
    String? spokenDuration, {
    required bool current,
  }) => [
    'Chapter $number',
    title,
    ?spokenDuration,
    if (current) currentChapter,
  ].join(', ');

  /// "Play Dune" and the like: the action's spoken name for [title].
  static String spoken(String action, String title) => '$action $title';
}
