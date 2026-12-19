/// Plain-text export of a book's bookmarks, for the share sheet.
library;

import 'bookmark.dart';
import 'book_timeline.dart';

/// The plain text of a book's bookmarks.
///
/// The first line is [bookTitle], then a blank line, then one line per
/// bookmark in the order given (the service lists them by position, manual and
/// automatic alike). Each line is the time (`m:ss`, or `h:mm:ss` from one hour
/// on, whole seconds rounded down), then the chapter at that time when the
/// book has chapters, then the note when there is one, joined by ` - `. An
/// automatic bookmark without a note has only its time and chapter. The text
/// ends with a newline.
String bookmarkExportText({
  required String bookTitle,
  required List<Bookmark> bookmarks,
  BookTimeline? timeline,
}) {
  final buffer = StringBuffer()
    ..write(bookTitle)
    ..write('\n\n');
  for (final b in bookmarks) {
    final position = Duration(milliseconds: b.positionMs);
    final chapter = timeline?.chapterAt(position)?.title;
    final note = b.note;
    buffer
      ..write(_exportClock(position))
      ..write(chapter == null || chapter.isEmpty ? '' : ' - $chapter')
      ..write(note == null ? '' : ' - $note')
      ..write('\n');
  }
  return buffer.toString();
}

/// `m:ss`, or `h:mm:ss` from one hour on; whole seconds, rounded down.
String _exportClock(Duration d) {
  final total = d.isNegative ? 0 : d.inSeconds;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final ss = (total % 60).toString().padLeft(2, '0');
  if (h > 0) return '$h:${m.toString().padLeft(2, '0')}:$ss';
  return '$m:$ss';
}
