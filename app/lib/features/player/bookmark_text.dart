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
