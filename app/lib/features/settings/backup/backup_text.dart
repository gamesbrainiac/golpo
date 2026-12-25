// Every word the Backup section of Settings shows or announces, in one place
// (add-library task 1.13).

import 'package:golpo/flavour/flavour.dart';

/// The section heading.
const backupHeading = 'Backup';

/// What the section is for.
const backupExplanation =
    'A backup holds your library, your place in each book, your bookmarks and '
    'your settings. It does not hold audio files.';

/// The sentence that the two editions keep separate data, and that a backup
/// is how to move between them (add-open-distribution task 1.15). It names
/// the edition of this build and the other one, and no download channel.
String backupSeparateDataText(Flavour flavour) {
  final (own, other) = switch (flavour) {
    Flavour.store => ('store', 'open'),
    Flavour.open => ('open', 'store'),
  };
  return 'The $own edition keeps its own library, apart from the '
      "$other edition's; to move from one to the other, export a backup in "
      'one and import it in the other.';
}

/// The two actions. The export label is the spec's wording.
const backupExportAction = 'Export library data';
const backupImportAction = 'Import library data';

/// Screen reader labels of the two actions.
const backupExportLabel = 'Export library data as a backup file';
const backupImportLabel = 'Import library data from a backup file';

/// Progress lines (also announced).
const backupExportingText = 'Making the backup…';
const backupImportingText = 'Restoring the backup…';
const backupReadingText = 'Reading the backup…';

/// Shown and announced when an export ended.
const backupShared = 'Backup ready and offered to the share sheet.';
const backupShareDismissed = 'Sharing was cancelled. No backup was kept.';
const backupShareUnavailable = 'Sharing is not available on this device.';
const backupExportFailed = 'The backup could not be made.';
const backupNoSpace =
    'There is not enough free space for the backup. Free some space and try '
    'again. No file was kept.';

/// Shown when a restore failed (the library is as it was).
const backupImportFailed =
    'The backup could not be restored. Your library was not changed.';

/// The picker could not be opened, or the file could not be read.
const backupPickFailed = 'The file could not be opened.';

/// The confirmation of a restore into an empty library.
const backupRestoreTitle = 'Restore this backup?';

/// The confirmation of a restore into a library that holds items.
const backupChooseTitle = 'Restore this backup?';
const backupMergeBody =
    'Merge adds what the backup has and your library does not. When both '
    'have the same book, your library keeps its own version, position and '
    'bookmarks.';
const backupReplaceBody =
    'Replace removes everything in your library first, then restores the '
    'backup. That cannot be undone.';

/// Choices of the confirmation. Cancel is the default and the only choice
/// that does nothing.
const backupCancel = 'Cancel';
const backupMerge = 'Merge';
const backupReplace = 'Replace…';
const backupRestore = 'Restore';

/// The second confirmation, for replace.
const backupReplaceTitle = 'Replace your library?';
const backupReplaceConfirm = 'Replace my library';

/// What replace would remove.
String backupReplaceWarning(int items) =>
    'This removes $items ${items == 1 ? 'item' : 'items'} from your library '
    '(books and folders, with their positions and bookmarks) and restores '
    'the backup instead. Audio files on your device are not deleted. This '
    'cannot be undone.';

/// What the file holds, for the confirmation.
String backupPreviewText({
  required int books,
  required int folders,
  DateTime? createdAt,
}) {
  final b = '$books ${books == 1 ? 'book' : 'books'}';
  final f = '$folders ${folders == 1 ? 'folder' : 'folders'}';
  final made = createdAt == null ? '' : ' Made on ${_date(createdAt)}.';
  return 'This backup holds $b and $f.$made';
}

String _date(DateTime t) {
  final l = t.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${l.year}-${two(l.month)}-${two(l.day)}';
}
