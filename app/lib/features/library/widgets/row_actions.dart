import 'package:golpo/features/library/copies/copies_text.dart';
import 'package:golpo/features/library/organize/organize_actions.dart';
import 'package:golpo/features/library/organize/organize_text.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the actions menu button of a row (the same on every row; find it
/// inside the row, or by tooltip "Actions for <title>").
const rowActionsKey = ValueKey('row-actions');

/// Key of the "Details" entry of the actions menu.
const rowDetailsKey = ValueKey('row-action-details');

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

/// Key of the "Choose a copy to keep" entry of a book that holds the same
/// audiobook more than once.
const rowChooseCopyKey = ValueKey('row-action-choose-copy');

/// Key of the "Remove from library" entry of a missing or partly missing
/// book (it deletes through the same confirmation as Delete).
const rowRemoveKey = ValueKey('row-action-remove');

/// Key of the "Add to queue" entry of a book's actions menu.
const rowAddToQueueKey = ValueKey('row-action-add-to-queue');

/// Key of the "Select" entry of the actions menu (starts selection mode).
const rowSelectKey = ValueKey('row-action-select');

/// Key of the selection checkbox of a row in selection mode.
const rowSelectCheckboxKey = ValueKey('row-select-checkbox');

/// Key of the "Move to…" entry.
const rowMoveToKey = ValueKey('row-action-move-to');

/// Keys of the order entries of the actions menu.
const rowMoveUpKey = ValueKey('row-action-move-up');
const rowMoveDownKey = ValueKey('row-action-move-down');
const rowMoveTopKey = ValueKey('row-action-move-top');
const rowMoveBottomKey = ValueKey('row-action-move-bottom');

/// Key of the disabled hint shown instead of the order entries when the list
/// is not in manual order.
const rowReorderHintKey = ValueKey('row-action-reorder-hint');

/// Key of the drag handle of a row in manual order.
const rowDragHandleKey = ValueKey('row-drag-handle');

/// A library row with a trailing actions menu beside it.
///
/// The menu is a separate, labelled control of at least 44 points, outside
/// the row's own tap target (the row itself stays one semantic node), so a
/// screen reader reaches "Actions for Dune" next to the row. It holds Delete;
/// a book with missing files (see [onLocate]) gets "Find the file" and
/// "Remove from library" instead, and the other item actions join as their
/// tasks land.
class RowWithActions extends StatefulWidget {
  const RowWithActions({
    super.key,
    required this.title,
    required this.onDelete,
    this.onDetails,
    this.onEdit,
    this.onAddToQueue,
    this.onChooseCopy,
    this.onLocate,
    this.onReview,
    this.onFind,
    this.onMarkFinished,
    this.onMarkUnfinished,
    this.onReset,
    this.organize,
    this.onSelect,
    this.selected,
    this.onToggleSelected,
    this.compact = false,
    this.highlighted = false,
    required this.child,
  });

  /// The title of the book or folder, for the menu's label.
  final String title;

  /// Called when Delete is chosen from the menu.
  final VoidCallback onDelete;

  /// Called when "Details" (the book's detail screen) is chosen; hidden
  /// when null.
  final VoidCallback? onDetails;

  /// Called when "Edit details" is chosen; the entry is hidden when null.
  final VoidCallback? onEdit;

  /// Called when "Add to queue" is chosen; hidden when null (folders).
  final VoidCallback? onAddToQueue;

  /// Called when "Choose a copy to keep" is chosen; hidden when null.
  final VoidCallback? onChooseCopy;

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

  /// Move and reorder: the "Move to…" entry, the order entries or the hint,
  /// and the drag handle. Hidden when null.
  final RowOrganize? organize;

  /// Called when "Select" is chosen (starts selection mode); hidden when
  /// null.
  final VoidCallback? onSelect;

  /// In selection mode: whether the row is selected. The menu gives way to a
  /// checkbox before the row. Null outside selection mode.
  final bool? selected;

  /// Toggles the row in selection mode.
  final VoidCallback? onToggleSelected;

  /// A compact row (search results): the menu, handle and checkbox sit beside
  /// the row. Otherwise the row is a tile that places them itself, from its
  /// [RowActionsScope].
  final bool compact;

  /// Whether the row is the highlighted book: the menu and the handle take the
  /// colours that go with it, and a compact row gets its background here,
  /// under the menu too.
  final bool highlighted;

  /// The row.
  final Widget child;

  @override
  State<RowWithActions> createState() => _RowWithActionsState();
}

class _RowWithActionsState extends State<RowWithActions> {
  /// Holds the focus while the menu and what it opens are on screen, so the
  /// route that closes gives it back (a touch alone never focuses the
  /// button) and a dialog from the menu returns to this row.
  final _menuFocus = FocusNode(
    debugLabel: 'row actions menu',
    skipTraversal: true,
  );

  @override
  void dispose() {
    _menuFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.title;
    final onDelete = widget.onDelete;
    final onDetails = widget.onDetails;
    final onEdit = widget.onEdit;
    final onAddToQueue = widget.onAddToQueue;
    final onChooseCopy = widget.onChooseCopy;
    final onLocate = widget.onLocate;
    final onReview = widget.onReview;
    final onFind = widget.onFind;
    final onMarkFinished = widget.onMarkFinished;
    final onMarkUnfinished = widget.onMarkUnfinished;
    final onReset = widget.onReset;
    final organize = widget.organize;
    final onSelect = widget.onSelect;
    final onToggleSelected = widget.onToggleSelected;
    final child = widget.child;
    final palette =
        Theme.of(context).extension<GolpoPalette>() ?? GolpoPalette.dark;
    final highlighted = widget.highlighted;
    if (widget.selected case final isSelected?) {
      // The row beside it is the one semantic node (it says selected or
      // not and toggles), so the box is for the eye and the finger.
      final checkbox = ExcludeSemantics(
        child: SizedBox(
          width: 48,
          height: 48,
          child: Checkbox(
            key: rowSelectCheckboxKey,
            value: isSelected,
            materialTapTargetSize: MaterialTapTargetSize.padded,
            onChanged: (_) => onToggleSelected?.call(),
          ),
        ),
      );
      if (!widget.compact) {
        return RowActionsScope(checkbox: checkbox, child: child);
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          checkbox,
          Expanded(child: child),
        ],
      );
    }
    final menu = Focus(
      focusNode: _menuFocus,
      child: PopupMenuButton<void>(
        key: rowActionsKey,
        onOpened: _menuFocus.requestFocus,
        tooltip: 'Actions for $title',
        icon: const Icon(Icons.more_vert),
        iconColor: highlighted ? palette.onPlaying : null,
        iconSize: 24,
        constraints: const BoxConstraints(minWidth: 160),
        itemBuilder: (context) => [
          if (onDetails != null)
            _item(
              key: rowDetailsKey,
              onTap: onDetails,
              label: 'Details of $title',
              text: 'Details',
            ),
          if (onChooseCopy != null)
            _item(
              key: rowChooseCopyKey,
              onTap: onChooseCopy,
              label: CopiesText.actionSpoken(title),
              text: CopiesText.action,
            ),
          if (onAddToQueue != null)
            _item(
              key: rowAddToQueueKey,
              onTap: onAddToQueue,
              label: 'Add $title to queue',
              text: 'Add to queue',
            ),
          if (onSelect != null)
            _item(
              key: rowSelectKey,
              onTap: onSelect,
              label: 'Select $title',
              text: 'Select',
            ),
          if (onEdit != null)
            _item(
              key: rowEditKey,
              onTap: onEdit,
              label: 'Edit details of $title',
              text: 'Edit details',
            ),
          if (onReview != null)
            _item(
              key: rowReviewKey,
              onTap: onReview,
              label: 'Review details of $title',
              text: 'Review details',
            ),
          if (onFind != null)
            _item(
              key: rowFindKey,
              onTap: onFind,
              label: 'Find details online for $title',
              text: 'Find details online',
            ),
          if (organize case final o?) ...[
            _item(
              key: rowMoveToKey,
              onTap: o.onMoveTo,
              label: moveToLabel(title),
              text: moveToText,
            ),
            if (o.reorderable) ...[
              _order(rowMoveUpKey, o, ReorderStep.up, moveUpText),
              _order(rowMoveDownKey, o, ReorderStep.down, moveDownText),
              _order(rowMoveTopKey, o, ReorderStep.top, moveToTopText),
              _order(rowMoveBottomKey, o, ReorderStep.bottom, moveToBottomText),
            ] else if (o.hint)
              const PopupMenuItem<void>(
                key: rowReorderHintKey,
                enabled: false,
                height: 48,
                child: Text(reorderHintText),
              ),
          ],
          if (onMarkFinished != null)
            _item(
              key: rowMarkFinishedKey,
              onTap: onMarkFinished,
              label: 'Mark $title finished',
              text: 'Mark finished',
            ),
          if (onMarkUnfinished != null)
            _item(
              key: rowMarkUnfinishedKey,
              onTap: onMarkUnfinished,
              label: 'Mark $title unfinished',
              text: 'Mark unfinished',
            ),
          if (onReset != null)
            _item(
              key: rowResetKey,
              onTap: onReset,
              label: 'Reset progress of $title',
              text: 'Reset progress',
            ),
          if (onLocate != null) ...[
            _item(
              key: rowLocateKey,
              onTap: onLocate,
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
    );
    final dragIndex = organize?.dragIndex;
    final handle = dragIndex == null
        ? null
        : RowDragHandle(
            index: dragIndex,
            title: title,
            color: highlighted ? palette.onPlayingSecondary : null,
          );
    if (!widget.compact) {
      return RowActionsScope(menu: menu, handle: handle, child: child);
    }
    return Material(
      color: highlighted ? palette.playing : null,
      type: highlighted ? MaterialType.canvas : MaterialType.transparency,
      borderRadius: highlighted ? BorderRadius.circular(GolpoRadii.card) : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(child: child),
          ?handle,
          menu,
        ],
      ),
    );
  }

  PopupMenuItem<void> _order(
    Key key,
    RowOrganize organize,
    ReorderStep step,
    String text,
  ) {
    final enabled = organize.canStep(step);
    return PopupMenuItem<void>(
      key: key,
      enabled: enabled,
      onTap: enabled ? () => organize.onStep!(step) : null,
      height: 48,
      child: Semantics(
        label: orderActionLabel(text, widget.title),
        excludeSemantics: true,
        child: Text(text),
      ),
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

/// What [RowWithActions] hands the tile it wraps to place: the selection
/// checkbox, the drag handle and the actions menu.
class RowActionsScope extends InheritedWidget {
  const RowActionsScope({
    super.key,
    this.checkbox,
    this.handle,
    this.menu,
    required super.child,
  });

  final Widget? checkbox;
  final Widget? handle;
  final Widget? menu;

  static RowActionsScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<RowActionsScope>();

  @override
  bool updateShouldNotify(RowActionsScope old) =>
      checkbox != old.checkbox || handle != old.handle || menu != old.menu;
}

/// Told by the list while a tile is dragged: where the finger is (to scroll
/// near the edges) and when it ends.
class RowDragScope extends InheritedWidget {
  const RowDragScope({
    super.key,
    required this.onUpdate,
    required this.onEnd,
    required super.child,
  });

  final void Function(Offset globalPosition) onUpdate;
  final VoidCallback onEnd;

  static RowDragScope? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<RowDragScope>();

  @override
  bool updateShouldNotify(RowDragScope old) => false;
}

/// The handle a tile in manual order is dragged by: a 44 point target that
/// carries the tile's index to the tile it is dropped on.
class RowDragHandle extends StatelessWidget {
  const RowDragHandle({
    super.key,
    required this.index,
    required this.title,
    this.color,
  });

  final int index;
  final String title;

  /// The colour of the icon; the muted one when null.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final scope = RowDragScope.maybeOf(context);
    return Draggable<int>(
      data: index,
      maxSimultaneousDrags: 1,
      onDragUpdate: (d) => scope?.onUpdate(d.globalPosition),
      onDragEnd: (_) => scope?.onEnd(),
      onDraggableCanceled: (_, _) => scope?.onEnd(),
      feedback: Material(
        color: palette.raised,
        elevation: 6,
        borderRadius: BorderRadius.circular(GolpoRadii.sm),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 200),
          child: Padding(
            padding: const EdgeInsets.all(GolpoSpacing.md),
            child: Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall,
            ),
          ),
        ),
      ),
      // A plain icon, no disc: the target is 48 wide (the menu's column)
      // and 44 high, and the icon sits at its foot, on the progress line.
      child: ExcludeSemantics(
        child: SizedBox(
          key: rowDragHandleKey,
          width: 48,
          height: 44,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Icon(
              Icons.drag_handle,
              size: 22,
              color: color ?? palette.muted,
            ),
          ),
        ),
      ),
    );
  }
}
