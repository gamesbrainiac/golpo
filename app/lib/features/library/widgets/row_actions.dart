import 'package:material_ui/material_ui.dart';

/// Key of the actions menu button of a row (the same on every row; find it
/// inside the row, or by tooltip "Actions for <title>").
const rowActionsKey = ValueKey('row-actions');

/// Key of the "Edit details" entry of the actions menu.
const rowEditKey = ValueKey('row-action-edit');

/// Key of the "Review details" entry (a book whose lookup kept candidates).
const rowReviewKey = ValueKey('row-action-review');

/// Key of the "Find details online" entry (an enabled metadata plugin exists).
const rowFindKey = ValueKey('row-action-find');

/// Key of the "Mark finished" entry of a book that is not finished.
const rowMarkFinishedKey = ValueKey('row-action-mark-finished');

/// Key of the "Mark unfinished" entry of a finished book.
const rowMarkUnfinishedKey = ValueKey('row-action-mark-unfinished');

/// Key of the "Reset progress" entry of a book.
const rowResetKey = ValueKey('row-action-reset');

/// Key of the Delete entry of the actions menu.
const rowDeleteKey = ValueKey('row-action-delete');

/// Key of the "Find the file" entry of a missing or partly missing book.
const rowLocateKey = ValueKey('row-action-locate');

/// Key of the "Remove from library" entry of a missing or partly missing
/// book (it deletes through the same confirmation as Delete).
const rowRemoveKey = ValueKey('row-action-remove');

/// A library row with a trailing actions menu beside it.
///
/// The menu is a separate, labelled control of at least 44 points, outside
/// the row's own tap target (the row itself stays one semantic node), so a
/// screen reader reaches "Actions for Dune" next to the row. It holds Delete;
/// a book with missing files (see [onLocate]) gets "Find the file" and
/// "Remove from library" instead, and the other item actions join as their
/// tasks land.
class RowWithActions extends StatelessWidget {
  const RowWithActions({
    super.key,
    required this.title,
    required this.onDelete,
    this.onEdit,
    this.onLocate,
    this.onReview,
    this.onFind,
    this.onMarkFinished,
    this.onMarkUnfinished,
    this.onReset,
    required this.child,
  });

  /// The title of the book or folder, for the menu's label.
  final String title;

  /// Called when Delete is chosen from the menu.
  final VoidCallback onDelete;

  /// Called when "Edit details" is chosen; the entry is hidden when null.
  final VoidCallback? onEdit;

  /// Called when "Find the file" is chosen. Set only for a book with missing
  /// files; it then replaces Delete with "Remove from library" (the same
  /// delete, worded for what the user sees).
  final VoidCallback? onLocate;

  /// Called when "Review details" is chosen; hidden when null.
  final VoidCallback? onReview;

  /// Called when "Find details online" is chosen; hidden when null.
  final VoidCallback? onFind;

  /// Called when "Mark finished" is chosen; hidden when null.
  final VoidCallback? onMarkFinished;

  /// Called when "Mark unfinished" is chosen; hidden when null.
  final VoidCallback? onMarkUnfinished;

  /// Called when "Reset progress" is chosen (it confirms first); hidden when
  /// null.
  final VoidCallback? onReset;

  /// The row.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(child: child),
        PopupMenuButton<void>(
          key: rowActionsKey,
          tooltip: 'Actions for $title',
          icon: const Icon(Icons.more_vert),
          iconSize: 24,
          constraints: const BoxConstraints(minWidth: 160),
          itemBuilder: (context) => [
            if (onEdit != null)
              _item(
                key: rowEditKey,
                onTap: onEdit!,
                label: 'Edit details of $title',
                text: 'Edit details',
              ),
            if (onReview != null)
              _item(
                key: rowReviewKey,
                onTap: onReview!,
                label: 'Review details of $title',
                text: 'Review details',
              ),
            if (onFind != null)
              _item(
                key: rowFindKey,
                onTap: onFind!,
                label: 'Find details online for $title',
                text: 'Find details online',
              ),
            if (onMarkFinished != null)
              _item(
                key: rowMarkFinishedKey,
                onTap: onMarkFinished!,
                label: 'Mark $title finished',
                text: 'Mark finished',
              ),
            if (onMarkUnfinished != null)
              _item(
                key: rowMarkUnfinishedKey,
                onTap: onMarkUnfinished!,
                label: 'Mark $title unfinished',
                text: 'Mark unfinished',
              ),
            if (onReset != null)
              _item(
                key: rowResetKey,
                onTap: onReset!,
                label: 'Reset progress of $title',
                text: 'Reset progress',
              ),
            if (onLocate != null) ...[
              _item(
                key: rowLocateKey,
                onTap: onLocate!,
                label: 'Find the file for $title',
                text: 'Find the file',
              ),
              _item(
                key: rowRemoveKey,
                onTap: onDelete,
                label: 'Remove $title from library',
                text: 'Remove from library',
              ),
            ] else
              _item(
                key: rowDeleteKey,
                onTap: onDelete,
                label: 'Delete $title',
                text: 'Delete',
              ),
          ],
        ),
      ],
    );
  }

  PopupMenuItem<void> _item({
    required Key key,
    required VoidCallback onTap,
    required String label,
    required String text,
  }) {
    return PopupMenuItem<void>(
      key: key,
      onTap: onTap,
      height: 48,
      child: Semantics(label: label, excludeSemantics: true, child: Text(text)),
    );
  }
}
