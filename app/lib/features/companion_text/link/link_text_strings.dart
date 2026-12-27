/// The words of the Link a text screen (add-companion-texts task 1.17).
library;

import 'package:golpo_core/golpo_core.dart';

abstract final class LinkTextStrings {
  static const title = 'Link a text';
  static const back = 'Back';
  static const fieldLabel = 'Search for a text';
  static const clear = 'Clear search';
  static const chooseFile = 'Choose a file';
  static const filterLabel = 'Format filter';
  static const filterAll = 'All';
  static const onDeviceHeading = 'Already on this device';
  static const onDeviceEmpty = 'No texts on this device yet.';
  static const linkedHere = 'Linked to this audiobook';
  static const addedFromDevice = 'Added from this device';
  static const noTextSource = 'No text source is enabled';
  static const noTextSourceBody =
      'Choose an EPUB, MOBI or TXT file from this device. Golpo has no text '
      'source of its own, but a plugin you add can offer one.';
  static const openPlugins = 'Settings, Plugins';
  static const offlineNote =
      'You are offline. Texts already on this device can still be linked.';
  static const freeText = 'Free text';
  static const tooLarge = 'Larger than the 104.9 MB limit';
  static const retryDownload = 'That did not work. Try again.';
  static const sourceUnavailable =
      'The text source could not be reached. Try again.';
  static const otherBook =
      'This text is already downloading for another audiobook.';
  static const anotherDownloading =
      'Another text is already downloading for this audiobook. Cancel it in '
      'Downloads first.';
  static const noBook = 'This audiobook is no longer in your library.';

  static String filterValue(String name) => '$name selected';

  static String filterSpoken(String name, {required bool selected}) =>
      selected ? '$name, selected' : name;

  static String resultsFound(int n) =>
      n == 0 ? 'No texts found' : '$n ${n == 1 ? 'text' : 'texts'} found';

  static String downloading(String book) =>
      'Downloading the text for $book. It links when it is ready.';

  static String alreadyDownloading(String book) =>
      'The text for $book is already downloading.';

  static String linked(String book) => 'Text linked to $book';

  /// One sentence for a screen reader: title, author, format, size, source
  /// and where the text is.
  static String rowLabel({
    required String title,
    required String author,
    required String format,
    required int? sizeBytes,
    required String source,
    String? note,
  }) => [
    title,
    if (author.isNotEmpty) author,
    format,
    if (sizeBytes != null) formatStorageSize(sizeBytes),
    source,
    ?note,
  ].join(', ');
}
