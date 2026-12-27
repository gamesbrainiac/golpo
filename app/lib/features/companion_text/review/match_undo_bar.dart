/// What the last change of the chapter matches did, and Undo: on the review
/// screen and, after a suggested correction, on the Companion text card. Not a
/// snack bar: it does not go away by itself.
library;

import 'package:golpo/features/companion_text/review/review_strings.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

const chapterMatchesUndoBarKey = ValueKey('chapter-matches-undo-bar');
const chapterMatchesUndoKey = ValueKey('chapter-matches-undo');

class MatchUndoBar extends StatelessWidget {
  const MatchUndoBar({
    required this.edit,
    required this.busy,
    required this.onUndo,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    super.key = chapterMatchesUndoBarKey,
  });

  final MatchEdit edit;
  final bool busy;
  final VoidCallback onUndo;
  final EdgeInsets padding;

  /// "Audio chapter 6 changed", "12 later chapters moved too" and so on.
  static List<String> sentences(MatchEdit edit) => [
    ChapterReviewText.changed(edit.audio + 1),
    if (edit.movedLater > 0) ChapterReviewText.movedLater(edit.movedLater),
    if (edit.lost.isNotEmpty) ChapterReviewText.lostCount(edit.lost.length),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: scheme.surfaceContainerHighest,
      child: Padding(
        padding: padding,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          children: [
            Semantics(
              container: true,
              child: Text(
                '${sentences(edit).join('. ')}.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurface,
                ),
              ),
            ),
            TextButton(
              key: chapterMatchesUndoKey,
              onPressed: busy ? null : onUndo,
              style: const ButtonStyle(
                minimumSize: WidgetStatePropertyAll(Size(48, 48)),
              ),
              child: const Text(ChapterReviewText.undo),
            ),
          ],
        ),
      ),
    );
  }
}
