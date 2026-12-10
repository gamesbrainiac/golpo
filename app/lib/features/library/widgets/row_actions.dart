import 'package:material_ui/material_ui.dart';

/// Key of the actions menu button of a row (the same on every row; find it
/// inside the row, or by tooltip "Actions for <title>").
const rowActionsKey = ValueKey('row-actions');

/// Key of the Delete entry of the actions menu.
const rowDeleteKey = ValueKey('row-action-delete');

/// A library row with a trailing actions menu beside it.
///
/// The menu is a separate, labelled control of at least 44 points, outside
/// the row's own tap target (the row itself stays one semantic node), so a
/// screen reader reaches "Actions for Dune" next to the row. Today it holds
/// Delete; the other item actions join it as their tasks land.
class RowWithActions extends StatelessWidget {
  const RowWithActions({
    super.key,
    required this.title,
    required this.onDelete,
    required this.child,
  });

  /// The title of the book or folder, for the menu's label.
  final String title;

  /// Called when Delete is chosen from the menu.
  final VoidCallback onDelete;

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
            PopupMenuItem<void>(
              key: rowDeleteKey,
              onTap: onDelete,
              child: Semantics(
                label: 'Delete $title',
                excludeSemantics: true,
                child: const Text('Delete'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
