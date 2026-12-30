/// The words of the details block of the library book screen and of the
/// detail fields of the edit screen (complete-book-details task 3.3).
library;

import 'package:golpo_core/golpo_core.dart';

abstract final class BookDetailsText {
  static const heading = 'Details';
  static const showMore = 'Show more';
  static const showLess = 'Show less';
  static const fromFile = 'From the file';
  static const fromYou = 'Edited by you';
  static const fromUnknownPlugin = 'From a plugin';
  static const fromRemovedPlugin = 'From a plugin that is no longer installed';

  static const clearedHint =
      'Leave a detail empty to remove it. It will not be filled in again.';
  static const narratorsHint = 'One name on each line';
  static const releaseDateHint = 'Year, year and month, or a full date';
  static const languageHint = 'A language code, such as en or pt-BR';

  static const seriesNeedsName = 'Enter the name of the series too.';

  /// The label of [field] on the screen and in the edit form.
  static String label(MissingDetail field) => switch (field) {
    MissingDetail.author => 'Author',
    MissingDetail.cover => 'Cover',
    MissingDetail.narrators => 'Narrators',
    MissingDetail.series => 'Series',
    MissingDetail.description => 'Description',
    MissingDetail.publisher => 'Publisher',
    MissingDetail.releaseDate => 'Release date',
    MissingDetail.language => 'Language',
    MissingDetail.isbn => 'ISBN',
  };

  static const seriesName = 'Series';
  static const seriesNumber = 'Number in the series';

  /// "The Long Road, book 2".
  static String series(BookSeries s) {
    final number = s.number?.trim();
    return number == null || number.isEmpty
        ? s.name
        : '${s.name}, book $number';
  }

  /// The source line for [names], grouped by where the values came from.
  /// With one source for everything it is just that source.
  static String sources(Map<String, List<MissingDetail>> byText) {
    if (byText.length == 1) return byText.keys.single;
    return byText.entries
        .map((e) => '${e.key}: ${e.value.map(label).join(', ')}')
        .join('. ');
  }

  /// Why a value of [field] was refused.
  static String refused(MissingDetail field, BookEditProblem problem) {
    final name = label(field).toLowerCase();
    return switch (problem) {
      BookEditProblem.detailTooLong =>
        field == MissingDetail.narrators
            ? 'Too many narrators, or a name that is too long. '
                  'Shorten the list or a name.'
            : 'The $name is too long. Shorten it.',
      _ => switch (field) {
        MissingDetail.releaseDate =>
          'Not a date. Use a year (1897), a year and month (1897-05) or '
              'a full date (1897-05-26).',
        MissingDetail.language =>
          'Not a language code. Use a code such as en or pt-BR.',
        MissingDetail.isbn =>
          'Not an ISBN. Check the digits: 10 or 13, with the right last digit.',
        _ => 'The $name cannot be saved. Check what you typed.',
      },
    };
  }
}
