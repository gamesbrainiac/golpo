/// The words of the Review chapter matches screen and its picker.
library;

abstract final class ChapterReviewText {
  /// The screen's title and the card's action.
  static const title = 'Review chapter matches';

  /// The footer action.
  static const reset = 'Reset to automatic';

  /// The picker entry that unmatches a chapter.
  static const noMatch = 'No match';

  /// What a row without a text chapter says.
  static const notMatched = 'Not matched';

  /// The marker of an uncertain row.
  static const toCheck = 'To check';

  /// The marker of a row the user set.
  static const changedByYou = 'Changed by you';

  /// The hint of a row.
  static const changeHint = 'Change match';

  static const retry = 'Retry';
  static const loadFailed =
      'The chapter matches could not be loaded. Try again.';
  static const noText = 'This book has no linked text.';
  static const noChaptersExplained =
      'There are no audio chapters to match. Read the text on its own from '
      'the Text tab.';
  static const orderOnly =
      'Titles did not help, so chapters were matched in order. Check that '
      'they line up.';
  static const overLimit =
      'This audiobook or text has too many chapters to compare titles, so '
      'chapters were matched in order. Check the ones you care about.';
  static const saveFailed = 'That change could not be saved. Try again.';
  static const resetFailed = 'The matches could not be reset. Try again.';
  static const resetUnavailable =
      'Nothing to reset: you have not changed any match.';
  static const resetTitle = 'Reset to automatic?';
  static const cancel = 'Cancel';
  static const confirmReset = 'Reset';
  static const pickerTitle = 'Choose the text chapter';
  static const pickerCurrent = 'Current match';
  static const saving = 'Saving';

  /// "3 of your changes will be discarded..." for the reset dialog.
  static String resetBody(int manual) =>
      '${manual == 1 ? '1 change you made is' : '$manual changes you made are'}'
      ' discarded and every chapter is matched again automatically.';

  /// The reset's result, announced.
  static String resetDone(String summary) =>
      'Matches reset to automatic. $summary';

  /// "Audio chapter 3, The Garden, matched to text chapter, Chapter III, to
  /// check".
  static String rowSentence({
    required int number,
    required String audioTitle,
    required String? textTitle,
    required bool uncertain,
    required bool manual,
  }) {
    final parts = [
      'Audio chapter $number',
      audioTitle,
      textTitle == null ? 'not matched' : 'matched to text chapter, $textTitle',
      if (uncertain) 'to check',
      if (manual) 'changed by you',
    ];
    return parts.join(', ');
  }

  /// "Chapter 4 of 24, The Garden".
  static String position(int index, int count, String title) =>
      'Chapter ${index + 1} of $count, $title';

  /// What the picker says of a text chapter another row uses.
  static String usedBy(int audioNumber, {required bool manual}) => manual
      ? 'Set by you for audio chapter $audioNumber'
      : 'Matched to audio chapter $audioNumber';

  /// The refusal for a text chapter another manual row holds.
  static String taken(int? audioNumber) => audioNumber == null
      ? 'Another chapter you set already uses that text chapter. Choose '
            'another, or set that one to No match first.'
      : 'You already set audio chapter $audioNumber to that text chapter. '
            'Choose another, or set that one to No match first.';

  /// Announced after an edit.
  static String changedTo(int number, String? textTitle) => textTitle == null
      ? 'Audio chapter $number set to no match'
      : 'Audio chapter $number matched to $textTitle';

  /// Announced when an automatic row lost its text chapter to an edit.
  static String lostChapter(int number) =>
      'Audio chapter $number now has no match, because its text chapter '
      'went to the chapter you changed';

  /// Takes the last change back.
  static const undo = 'Undo';

  /// The same, as an action of the changed row for screen readers.
  static const undoAction = 'Undo this change';

  /// Said after a change, so a screen reader user knows where Undo is.
  static const undoWhere =
      'To take it back, use Undo at the bottom of the screen';

  static const undoFailed = 'The change could not be undone. Try again.';
  static const undoExpired =
      'This change can no longer be undone, because the matches have changed '
      'since.';

  /// The undo bar's first sentence.
  static String changed(int number) => 'Audio chapter $number changed';

  /// "12 later chapters moved too".
  static String movedLater(int count) => count == 1
      ? '1 later chapter moved too'
      : '$count later chapters moved too';

  /// "2 other chapters now have no match".
  static String lostCount(int count) => count == 1
      ? '1 other chapter now has no match'
      : '$count other chapters now have no match';

  /// Announced after Undo.
  static String undone(String summary) => 'Change undone. $summary';
}
