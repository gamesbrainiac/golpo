import 'package:golpo/features/player/player_scrubber.dart';
import 'package:golpo_core/golpo_core.dart';

// The words of the bookmark sheet, in one place.

/// Title of the sheet.
const String bookmarkSheetTitle = 'Bookmarks';

/// Heading of the group of bookmarks the user made.
const String manualGroupTitle = 'Your bookmarks';

/// Heading of the group of bookmarks the app made.
const String automaticGroupTitle = 'Automatic bookmarks';

/// Title of the empty state.
const String bookmarksEmptyTitle = 'No bookmarks yet';

/// How to add one, shown under [bookmarksEmptyTitle].
const String bookmarksEmptyBody =
    'A bookmark saves a place in this book. Add one with Add bookmark in the '
    'media notification while you listen. Golpo also saves your place by '
    'itself when you start playing or skip far.';

/// Said (and shown) when a jump was clamped to the end of the book.
const String bookmarkBeyondEndNotice =
    'That bookmark is past the end of the book now, so playback moved to '
    'the end.';

/// What a row shows as its title: the note, or what kind of bookmark it is.
String bookmarkTitle(Bookmark bookmark) =>
    bookmark.note ?? (bookmark.isManual ? 'Bookmark' : 'Automatic bookmark');

/// The line a screen reader says for one row: note, chapter and time. The
/// chapter is left out for a book without chapters.
String bookmarkRowLabel(Bookmark bookmark, {String? chapter}) {
  final time = spokenDuration(Duration(milliseconds: bookmark.positionMs));
  final where = chapter == null ? '' : ', $chapter';
  return '${bookmarkTitle(bookmark)}$where, at $time';
}

/// Title of the dialog that edits a note.
const String bookmarkEditTitle = 'Edit note';

/// Label of the note field.
const String bookmarkNoteLabel = 'Note';

/// Shown under the note field of an automatic bookmark: a note makes it one
/// of the user's own, so the cap on automatic bookmarks no longer drops it.
const String bookmarkNoteAutoHint =
    'Adding a note makes this one of your bookmarks, and Golpo keeps it.';

/// Saves the note.
const String bookmarkNoteSave = 'Save';

/// Closes the dialog without changing the note.
const String bookmarkNoteCancel = 'Cancel';

/// How long a deleted bookmark can be brought back.
const Duration bookmarkUndoWindow = Duration(seconds: 5);

/// Label of the undo control.
const String bookmarkUndoLabel = 'Undo';

/// Said and shown after a delete.
const String bookmarkDeletedNotice = 'Bookmark deleted';

/// Said after an undo.
const String bookmarkRestoredNotice = 'Bookmark restored';

/// Said when a note was saved.
const String bookmarkNoteSavedNotice = 'Note saved';

/// Said when a note could not be saved.
const String bookmarkNoteFailedNotice = 'The note could not be saved.';

/// Tooltip and spoken label of the edit action of a row.
String bookmarkEditLabel(Bookmark bookmark) =>
    'Edit note of ${bookmarkTitle(bookmark)}';

/// Tooltip and spoken label of the delete action of a row.
String bookmarkDeleteLabel(Bookmark bookmark) =>
    'Delete ${bookmarkTitle(bookmark)}';

/// Tooltip and spoken label of the options menu in the sheet header.
const String bookmarkMenuLabel = 'Bookmark options';

/// The export entry of the options menu: shares the bookmarks as text. It is
/// disabled when the book has no bookmarks.
const String bookmarkExportLabel = 'Export bookmarks';
