/// The words of the "Choose an audiobook" sheet (add-companion-texts task
/// 1.20).
library;

abstract final class ChooseAudiobookStrings {
  static const title = 'Choose an audiobook';
  static const linkAction = 'Link to this book';
  static const stateNone = 'No text';
  static const stateHasText = 'Has a text';
  static const stateDownloading = 'Text downloading';
  static const alreadyHere = 'This text is already linked to this audiobook';
  static const bestMatches = 'Best matches';
  static const otherBooks = 'Other audiobooks';
  static const yourBooks = 'Your audiobooks';
  static const emptyTitle = 'No audiobooks to link to';
  static const emptyBody =
      'A text needs an audiobook to link to. Add an audiobook to your '
      'library first.';
  static const emptyAction = 'Go to Library';
  static const noFormat = 'This text has no format the app can open.';
  static const loadFailed = 'The library could not be read. Try again.';
  static const retry = 'Try again';

  /// The spoken sentence of one row: "Dracula, by Bram Stoker, has a text".
  static String rowLabel(String title, String? author, String state) => [
    title,
    if (author != null && author.trim().isNotEmpty) 'by ${author.trim()}',
    state.toLowerCase(),
  ].join(', ');
}
