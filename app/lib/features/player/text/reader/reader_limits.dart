// The reader widget's tunable numbers (add-companion-texts task 2.13). One
// place, so a change is a one-line edit.

/// Chapters whose blocks are in memory at once (design D7).
const int readerResidentChapters = 2;

/// Internal links the Back control remembers; the oldest is dropped.
const int readerMaxBackStack = 20;

/// Width of the strip at the start edge kept free for the "Audio is about
/// here" marker, in logical pixels. Not scaled with the text: the marker is a
/// painted mark, not text.
const double readerGutterWidth = 14;

/// The marker's width across the gutter. In the middle of the gutter it keeps
/// 5 pixels from the letters and from the line of a block quote, which starts
/// where the letters start.
const double readerMarkerWidth = 4;

/// The marker's smallest length: at the start of a paragraph.
const double readerMarkerMinLength = 12;

/// Space above the first and below the last block of the text.
const double readerTopPadding = 16;
const double readerBottomPadding = 48;

/// One step of a block's indent or margin, in logical pixels at 100 percent
/// text size (the model's `indentSteps` and margin steps).
const double readerInsetStep = 16;

/// One step of a block's vertical spacing, in logical pixels at 100 percent.
const double readerSpacingStep = 8;

/// The most of the column the start and end margins of one block may take
/// together; nested margins can never squeeze the text below the rest.
const double readerInsetCapFraction = 0.4;

/// Widest text column in ems of the body size (about 70 characters), for
/// tablets; narrower screens are unaffected.
const double readerMaxColumnEms = 38;

/// How long the scroll must rest before the position is reported.
const Duration readerPositionDebounce = Duration(milliseconds: 300);

/// A neighbour chapter is loaded once the top (or bottom) visible block is
/// within this many blocks of that edge of the current chapter.
const int readerPreloadBlocks = 10;

/// Lines of body text a block that is not loaded yet reserves.
const double readerPlaceholderLines = 3;

/// Aspect ratio (width / height) reserved for an image whose size the book
/// does not state.
const double readerUnknownImageAspect = 4 / 3;

/// An image never grows taller than this fraction of the column width times
/// the ratio's inverse; a tall scan is shown scaled down instead.
const double readerMaxImageHeightFactor = 1.6;

/// How long opening a text may go without an answer or a progress report
/// before the slot gives up and shows the failure state (Retry stays).
/// Every progress report restarts the wait.
const Duration readerOpenStallLimit = Duration(seconds: 90);

/// How long after a mouse wheel, trackpad or scroll key event a scroll still
/// counts as made by the user (follow mode, task 3.11).
const Duration readerUserInputWindow = Duration(milliseconds: 400);
