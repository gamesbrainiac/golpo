import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

// The paragraph action sheet (add-companion-texts task 3.22, spec
// "Correction points" and "Listen from about here"): what a tap on a
// paragraph offers. The reader decides nothing about audio: the screen above
// it answers [ParagraphOfferOf] for the tapped place, and the sheet only
// shows the answer.

/// Key of the "I'm hearing this" action.
const readerHearingThisKey = ValueKey('reader-action-hearing');

/// Key of the "Listen from about here" action.
const readerListenFromHereKey = ValueKey('reader-action-listen');

/// Key of the "Clear corrections for this chapter" action.
const readerClearChapterKey = ValueKey('reader-action-clear-chapter');

/// Key of the "Clear corrections for the whole book" action.
const readerClearBookKey = ValueKey('reader-action-clear-book');

/// Key of the sheet's excerpt of the tapped paragraph.
const paragraphExcerptKey = ValueKey('paragraph-excerpt');

/// Key of the reason under a disabled action.
ValueKey<String> paragraphReasonKey(String action) =>
    ValueKey('paragraph-reason-$action');

/// The name of the screen reader action that opens the paragraph sheet, for
/// users who cannot tap a paragraph (TalkBack and VoiceOver actions menu).
const String paragraphActionsSemanticLabel = 'Paragraph actions';

/// The visible name of the first action.
const String hearingThisLabel = "I'm hearing this";

/// The visible name of the second action.
const String listenFromHereLabel = 'Listen from about here';

/// The visible name of the clear action for the chapter of the paragraph.
const String clearChapterLabel = 'Clear corrections for this chapter';

/// The visible name of the clear action for the whole book.
const String clearBookLabel = 'Clear corrections for the whole book';

/// The sheet's title.
const String paragraphSheetTitle = 'This paragraph';

/// The longest excerpt shown, in characters.
const int paragraphExcerptLength = 140;

/// How one action is offered.
sealed class ParagraphActionState {
  const ParagraphActionState();

  /// Offered and usable.
  const factory ParagraphActionState.enabled() = ParagraphActionEnabled;

  /// Shown but not usable, with the [reason] in words.
  const factory ParagraphActionState.disabled(String reason) =
      ParagraphActionDisabled;

  /// Not shown at all.
  const factory ParagraphActionState.hidden() = ParagraphActionHidden;
}

/// See [ParagraphActionState.enabled].
final class ParagraphActionEnabled extends ParagraphActionState {
  /// An enabled action.
  const ParagraphActionEnabled();
}

/// See [ParagraphActionState.disabled].
final class ParagraphActionDisabled extends ParagraphActionState {
  /// A disabled action.
  const ParagraphActionDisabled(this.reason);

  /// Why it cannot be used.
  final String reason;
}

/// See [ParagraphActionState.hidden].
final class ParagraphActionHidden extends ParagraphActionState {
  /// A hidden action.
  const ParagraphActionHidden();
}

/// What the two actions are for one paragraph.
final class ParagraphOffer {
  /// An offer.
  const ParagraphOffer({
    this.hearingThis = const ParagraphActionState.enabled(),
    this.listenFromHere = const ParagraphActionState.enabled(),
    this.clearChapter = const ParagraphActionState.hidden(),
    this.clearBook = const ParagraphActionState.hidden(),
  });

  /// "I'm hearing this".
  final ParagraphActionState hearingThis;

  /// "Listen from about here".
  final ParagraphActionState listenFromHere;

  /// "Clear corrections for this chapter".
  final ParagraphActionState clearChapter;

  /// "Clear corrections for the whole book".
  final ParagraphActionState clearBook;
}

/// Answers what to offer for the tapped place.
typedef ParagraphOfferOf = ParagraphOffer Function(TextLocation place);

/// What the sheet closes with.
enum ParagraphChoice {
  /// "I'm hearing this".
  hearingThis,

  /// "Listen from about here".
  listenFromHere,

  /// "Clear corrections for this chapter" (after its confirmation).
  clearChapter,

  /// "Clear corrections for the whole book" (after its confirmation).
  clearBook,
}

/// [text] collapsed to one line and cut to [paragraphExcerptLength].
String paragraphExcerpt(String text) {
  final flat = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (flat.length <= paragraphExcerptLength) return flat;
  var end = paragraphExcerptLength;
  // Never cut a surrogate pair in half.
  if (flat.codeUnitAt(end - 1) >= 0xD800 && flat.codeUnitAt(end - 1) < 0xDC00) {
    end--;
  }
  return '${flat.substring(0, end).trimRight()}…';
}

/// The sheet.
class ParagraphActionsSheet extends StatelessWidget {
  /// A sheet for the paragraph whose text starts with [excerpt].
  const ParagraphActionsSheet({
    super.key,
    required this.excerpt,
    required this.offer,
  });

  /// The shortened paragraph text (may be empty).
  final String excerpt;

  /// What is offered.
  final ParagraphOffer offer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Semantics(
                container: true,
                label: excerpt.isEmpty
                    ? paragraphSheetTitle
                    : '$paragraphSheetTitle: $excerpt',
                excludeSemantics: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      paragraphSheetTitle,
                      style: theme.textTheme.titleSmall,
                    ),
                    if (excerpt.isNotEmpty)
                      Text(
                        excerpt,
                        key: paragraphExcerptKey,
                        style: theme.textTheme.bodyMedium,
                      ),
                  ],
                ),
              ),
            ),
            _tile(
              context,
              key: readerHearingThisKey,
              name: 'hearing',
              icon: Icons.hearing,
              label: hearingThisLabel,
              state: offer.hearingThis,
              choice: ParagraphChoice.hearingThis,
            ),
            _tile(
              context,
              key: readerListenFromHereKey,
              name: 'listen',
              icon: Icons.play_arrow,
              label: listenFromHereLabel,
              state: offer.listenFromHere,
              choice: ParagraphChoice.listenFromHere,
            ),
            _tile(
              context,
              key: readerClearChapterKey,
              name: 'clear-chapter',
              icon: Icons.layers_clear,
              label: clearChapterLabel,
              state: offer.clearChapter,
              choice: ParagraphChoice.clearChapter,
            ),
            _tile(
              context,
              key: readerClearBookKey,
              name: 'clear-book',
              icon: Icons.layers_clear,
              label: clearBookLabel,
              state: offer.clearBook,
              choice: ParagraphChoice.clearBook,
            ),
          ],
        ),
      ),
    );
  }

  Widget _tile(
    BuildContext context, {
    required Key key,
    required String name,
    required IconData icon,
    required String label,
    required ParagraphActionState state,
    required ParagraphChoice choice,
  }) {
    if (state is ParagraphActionHidden) return const SizedBox.shrink();
    final reason = state is ParagraphActionDisabled ? state.reason : null;
    return ListTile(
      key: key,
      minTileHeight: 56,
      enabled: reason == null,
      leading: Icon(icon),
      title: Text(label),
      subtitle: reason == null
          ? null
          : Text(reason, key: paragraphReasonKey(name)),
      onTap: reason == null ? () => Navigator.of(context).pop(choice) : null,
    );
  }
}

/// Why "I'm hearing this" is off: nothing of this book is playing.
const String hearingNeedsPlayback =
    'Play this book to say what you are hearing';

/// Why it is off: the chapter matches are still being worked out.
const String hearingMatchesNotReady = 'The chapters are still being matched';

/// Why it is off: the paragraph is not in the chapter that is playing.
const String hearingOtherChapter =
    'This paragraph is not in the chapter that is playing';

/// Why it is off: the whole-book estimate is off.
const String hearingWholeBookOff =
    'Turn on the whole-book estimate to mark a position';

/// Why it is off: the chapter has no estimate yet.
const String hearingNoEstimate = 'There is no estimate for this chapter yet';

/// Why it is off: the chapter is too short to estimate inside.
const String hearingTooShort = 'This chapter is too short to correct';

/// Why it is off: the paragraph has no words to count.
const String hearingNoWords = 'This paragraph has no words to match';

/// Why "Listen from about here" is off: this book is not the one playing.
const String listenNeedsPlayback = 'Play this book to listen from here';

/// Why it is off: the text is still being prepared.
const String listenTextNotReady = 'The text is still being prepared';

/// Said and shown after a correction point was stored.
const String hearingMarked = 'Marked: the audio is about here';

/// Said when the correction point could not be stored.
const String hearingNotMarked = 'Could not mark this paragraph';

/// Said when "Listen from about here" has no time for the paragraph.
const String listenNoEstimate = 'No estimated time for this paragraph yet';

/// Said after the audio moved.
const String listenAnnouncement = 'Listening from about here';

/// Why "Clear corrections for this chapter" is off: it has none.
const String clearChapterNone = 'This chapter has no corrections';

/// Why "Clear corrections for the whole book" is off: it has none.
const String clearBookNone = 'This book has no corrections';

/// Said and shown after the corrections of a chapter were cleared.
const String clearedChapter = 'Corrections cleared for this chapter';

/// Said and shown after the corrections of the book were cleared.
const String clearedBook = 'Corrections cleared for the whole book';

/// Said when the corrections could not be cleared.
const String clearFailed = 'Could not clear the corrections';
