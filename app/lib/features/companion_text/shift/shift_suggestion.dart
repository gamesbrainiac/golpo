/// The correction the chapter lengths suggest (add-companion-texts task
/// 3.31): the port, the provider and the one quiet line the Companion text
/// card and the Review chapter matches screen share. Nothing here moves a
/// match by itself, and nothing is announced: the line waits to be read.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/companion_text/card_providers.dart';
import 'package:golpo/features/companion_text/companion_text_composition.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Keys for tests.
const shiftSuggestionKey = ValueKey('shift-suggestion');
const shiftApplyKey = ValueKey('shift-suggestion-apply');
const shiftDismissKey = ValueKey('shift-suggestion-dismiss');

/// The words of the suggestion.
abstract final class ShiftText {
  /// The line; [number] is the audio chapter's number on the review screen.
  static String line(int number) =>
      'From audio chapter $number on, the text seems to be one chapter off.';

  /// Applies the correction.
  static const apply = 'Move it by one chapter';

  /// Leaves the matches as they are, for good.
  static const dismiss = 'Leave it';

  /// The actions' spoken names: they start with what is shown.
  static String applySpoken(int number) =>
      '$apply, from audio chapter $number on';
  static const dismissSpoken = '$dismiss, the chapter matches are right';

  /// Announced after a refusal.
  static const dismissed = 'The chapter matches stay as they are';

  static const dismissFailed = 'That could not be saved. Try again.';

  /// The matches changed before the tap.
  static const expired =
      'The chapter matches have changed since, so nothing was moved.';

  /// Said after applying on the card.
  static const undoWhere = 'To take it back, use Undo on this card';
}

/// What the line needs of the chapter matcher.
abstract interface class ShiftSuggestionPort {
  /// The suggested correction of [bookId], or null.
  Future<ShiftSuggestion?> suggestion(String bookId);

  /// Applies it as an ordinary correction (throws [MatchEditException] when
  /// the matches changed since).
  Future<MatchEdit> apply(String bookId, ShiftSuggestion suggestion);

  /// Remembers the refusal for the linked text.
  Future<void> dismiss(String bookId);
}

/// The real port over the composition of this scope.
final class ServiceShiftSuggestionPort implements ShiftSuggestionPort {
  const ServiceShiftSuggestionPort(this._composition);

  final Future<CompanionTextComposition> _composition;

  @override
  Future<ShiftSuggestion?> suggestion(String bookId) async =>
      (await _composition).chapterMatcher.shiftSuggestion(bookId);

  @override
  Future<MatchEdit> apply(String bookId, ShiftSuggestion suggestion) async =>
      (await _composition).chapterMatcher.applyShift(bookId, suggestion);

  @override
  Future<void> dismiss(String bookId) async =>
      (await _composition).chapterMatcher.dismissShift(bookId);
}

/// The port. Tests override it.
final shiftSuggestionPortProvider = Provider<ShiftSuggestionPort>(
  (ref) => ServiceShiftSuggestionPort(
    ref.watch(companionTextCompositionProvider.future),
  ),
);

/// The suggested correction of a book, worked out after its match summary and
/// again whenever that is. Null while computing, without one and on any
/// failure (logged). Never throws.
final shiftSuggestionProvider = FutureProvider.autoDispose
    .family<ShiftSuggestion?, String>((ref, bookId) async {
      final summary = ref.watch(chapterMatchSummaryProvider(bookId)).value;
      if (summary == null || summary.noChapters) return null;
      try {
        return await ref.watch(shiftSuggestionPortProvider).suggestion(bookId);
      } on Object catch (e) {
        logCompanionTextProblem('The length check failed', e);
        return null;
      }
    });

/// The line and its two buttons.
class ShiftSuggestionLine extends StatelessWidget {
  const ShiftSuggestionLine({
    required this.suggestion,
    required this.busy,
    required this.onApply,
    required this.onDismiss,
    super.key = shiftSuggestionKey,
  });

  final ShiftSuggestion suggestion;

  /// An action is running.
  final bool busy;
  final VoidCallback onApply;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final number = suggestion.audio + 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(container: true, child: Text(ShiftText.line(number))),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            _button(
              shiftApplyKey,
              ShiftText.apply,
              ShiftText.applySpoken(number),
              onApply,
            ),
            _button(
              shiftDismissKey,
              ShiftText.dismiss,
              ShiftText.dismissSpoken,
              onDismiss,
            ),
          ],
        ),
      ],
    );
  }

  Widget _button(
    Key key,
    String label,
    String spoken,
    VoidCallback onPressed,
  ) => Semantics(
    container: true,
    button: true,
    enabled: !busy,
    label: spoken,
    excludeSemantics: true,
    onTap: busy ? null : onPressed,
    child: TextButton(
      key: key,
      onPressed: busy ? null : onPressed,
      style: const ButtonStyle(
        minimumSize: WidgetStatePropertyAll(Size(48, 48)),
      ),
      child: Text(label),
    ),
  );
}
