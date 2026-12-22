// Words and limits of the reader chrome (add-companion-texts task 2.14).
// Titles and contents entries come from the book: they are untrusted plain
// text and are cleaned here before they are shown or announced.

/// The most characters of a title shown or announced.
const int readerTitleMaxChars = 200;

/// Quiet time after a chapter change before it is announced, so that a fling
/// across several chapters is announced once, for the chapter it ends in.
const Duration readerChapterAnnounceDelay = Duration(milliseconds: 700);

/// The deepest nesting of a contents entry that is indented further.
const int readerContentsMaxDepth = 3;

/// The single entry of a text with one chapter or none.
const String readerWholeTextTitle = 'Whole text';

/// Label of the contents button.
const String readerContentsLabel = 'Contents';

/// Label of the appearance button.
const String readerAppearanceLabel = 'Appearance';

/// Heading of the contents sheet.
const String readerContentsHeading = 'Contents';

/// Shown when no text is linked to the book.
const String readerNoTextTitle = 'No text is linked to this audiobook';

/// Its second line.
const String readerNoTextDetail =
    'Add one from the Companion text card on the audiobook page.';

/// The label of the fix for a missing file when the card has not said.
const String readerFixMissingFallback = 'Add the file again';

/// [raw] as one line of plain text: control and bidirectional override
/// characters removed, runs of white space collapsed, cut to
/// [readerTitleMaxChars]. Empty when nothing readable is left.
String readerPlainTitle(String raw) {
  final out = StringBuffer();
  var space = false;
  for (final rune in raw.runes) {
    final blank =
        rune == 0x20 ||
        rune == 0x09 ||
        rune == 0x0A ||
        rune == 0x0D ||
        rune == 0xA0 ||
        rune == 0x2028 ||
        rune == 0x2029;
    final hidden =
        rune < 0x20 ||
        (rune >= 0x7F && rune <= 0x9F) ||
        (rune >= 0x200B && rune <= 0x200F) ||
        (rune >= 0x202A && rune <= 0x202E) ||
        (rune >= 0x2066 && rune <= 0x2069) ||
        rune == 0xFEFF;
    if (blank) {
      space = out.isNotEmpty;
      continue;
    }
    if (hidden) continue;
    if (space) out.write(' ');
    space = false;
    out.writeCharCode(rune);
  }
  final text = out.toString();
  if (text.runes.length <= readerTitleMaxChars) return text;
  return '${String.fromCharCodes(text.runes.take(readerTitleMaxChars))}…';
}
