import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/organize/organize_text.dart';
import 'package:golpo/shell/placeholder_screen.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the snack bar that reports a refused or failed move or reorder.
const organizeFailureKey = ValueKey('organize-failure');

/// Key of the snack bar that confirms a move.
const organizeMovedKey = ValueKey('organize-moved');

/// Key of the snack bar that says a move was taken back.
const organizeUndoneKey = ValueKey('organize-undone');

/// How long the message with Undo stays (a screen reader keeps it longer).
const organizeUndoDuration = Duration(seconds: 8);

/// A step the order actions take.
enum ReorderStep { up, down, top, bottom }

/// Where [step] puts the item at [index] among [count], or null when it would
/// not change anything (the item is at that end already).
int? reorderTarget(ReorderStep step, int index, int count) {
  final target = switch (step) {
    ReorderStep.up => index - 1,
    ReorderStep.down => index + 1,
    ReorderStep.top => 0,
    ReorderStep.bottom => count - 1,
  };
  if (target < 0 || target >= count || target == index) return null;
  return target;
}

/// [ids] with the one at [from] moved to [to].
List<String> movedWithin(List<String> ids, int from, int to) {
  final next = [...ids];
  next.insert(to, next.removeAt(from));
  return next;
}

/// The order of a level as it is stored and as the shelf shows it.
///
/// The Library root shows the highlighted book ([first]) before everything
/// else, whatever its stored place is, and that tile cannot be moved. The
/// others are moved among themselves ([movable]); the stored order is changed
/// so that they end up as the shelf showed it, and the highlighted book keeps
/// its place between its neighbours for the time it is not highlighted.
class ShelfOrder {
  ShelfOrder(this.stored, {String? first})
    : movable = first == null
          ? stored
          : [
              for (final id in stored)
                if (id != first) id,
            ],
      _before = first == null ? 0 : 1;

  /// Every id of the level once, in the stored order.
  final List<String> stored;

  /// The ids that can be moved, as they stand on the shelf.
  final List<String> movable;

  /// How many tiles stand before the movable ones.
  final int _before;

  /// The order to store when the tile at [from] of [movable] goes to [to].
  List<String> moved(int from, int to) => movedWithin(
    stored,
    stored.indexOf(movable[from]),
    stored.indexOf(movable[to]),
  );

  /// The place on the shelf, from 1, of the tile at [index] of [movable].
  int placeOf(int index) => _before + index + 1;

  /// The number of tiles on the shelf.
  int get total => _before + movable.length;
}

/// What the row needs to offer move and reorder: set on every row.
class RowOrganize {
  const RowOrganize({
    required this.onMoveTo,
    this.index,
    this.count = 0,
    this.onStep,
    this.handle = false,
    this.hint = true,
  });

  /// Opens the folder picker.
  final VoidCallback onMoveTo;

  /// Position of the row in the list, or null when the list is not in manual
  /// order (then the order actions are replaced by a hint).
  final int? index;

  /// Number of rows in the list.
  final int count;

  /// Applies an order step; null when the list is not reorderable.
  final void Function(ReorderStep step)? onStep;

  /// Whether the row has a drag handle.
  final bool handle;

  /// Whether the menu says how to get the order actions when there are none
  /// (not for the first tile, which no sort order makes movable).
  final bool hint;

  bool get reorderable => index != null && onStep != null;

  bool canStep(ReorderStep step) =>
      reorderable && reorderTarget(step, index!, count) != null;
}

/// The screen reader actions of a row: move to a folder, and, in manual
/// order, the steps that apply at the row's position (an action that would do
/// nothing is left out).
Map<CustomSemanticsAction, VoidCallback> organizeSemanticsActions(
  String title,
  RowOrganize organize,
) {
  void step(ReorderStep s) => organize.onStep?.call(s);
  return {
    const CustomSemanticsAction(label: moveToText): organize.onMoveTo,
    if (organize.canStep(ReorderStep.up))
      const CustomSemanticsAction(label: moveUpText): () =>
          step(ReorderStep.up),
    if (organize.canStep(ReorderStep.down))
      const CustomSemanticsAction(label: moveDownText): () =>
          step(ReorderStep.down),
    if (organize.canStep(ReorderStep.top))
      const CustomSemanticsAction(label: moveToTopText): () =>
          step(ReorderStep.top),
    if (organize.canStep(ReorderStep.bottom))
      const CustomSemanticsAction(label: moveToBottomText): () =>
          step(ReorderStep.bottom),
  };
}

/// The message for a refused call, from its cause.
String organizeFailureMessage(Object error, LibraryItem item) {
  if (error is LibraryException) {
    return switch (error.kind) {
      LibraryErrorKind.cycle => moveCycleText,
      LibraryErrorKind.nameConflict => moveNameConflictText(item.title),
      LibraryErrorKind.notFound ||
      LibraryErrorKind.notAFolder => moveMissingText,
      _ => moveFailedText,
    };
  }
  return moveFailedText;
}

/// Tells a screen reader that [title] now sits at [position] of [total].
void announceMoved(
  BuildContext context,
  String title,
  int position,
  int total,
) => _say(context, movedToPositionText(title, position, total));

void _say(BuildContext context, String message) {
  final view = View.of(context);
  final direction = Directionality.maybeOf(context) ?? TextDirection.ltr;
  unawaited(SemanticsService.sendAnnouncement(view, message, direction));
}

/// The messages of the move actions. They float above the mini player and the
/// tab bar, so both stay in reach while Undo is offered. Made from a context of
/// the shelf before anything is awaited.
class ShelfMessages {
  ShelfMessages.of(BuildContext context)
    : _messenger = ScaffoldMessenger.maybeOf(context),
      _margin = _marginAt(context);

  final ScaffoldMessengerState? _messenger;
  final EdgeInsets _margin;

  /// The room around a message: the screen of [context] ends above the mini
  /// player, or says with its padding how much of it is covered.
  static EdgeInsets _marginAt(BuildContext context) {
    const side = GolpoSpacing.lg;
    var margin = const EdgeInsets.all(side);
    final window = MediaQuery.sizeOf(context);
    context.visitAncestorElements((element) {
      if (element.widget is! PlaceholderScreen) return true;
      final box = element.findRenderObject();
      if (box is RenderBox && box.hasSize) {
        final at = box.localToGlobal(Offset.zero);
        final bottom =
            at.dy + box.size.height - MediaQuery.paddingOf(element).bottom;
        margin = EdgeInsets.fromLTRB(
          at.dx.clamp(0, window.width / 2) + side,
          0,
          side,
          // Never so high that it leaves a short window.
          (window.height - bottom).clamp(0, window.height / 2) + side,
        );
      }
      return false;
    });
    return margin;
  }

  bool get _gone => !(_messenger?.mounted ?? false);

  void _show(Key key, String text, Duration duration, {VoidCallback? undo}) {
    if (_gone) return;
    _messenger!
      // At once, not after a message that still offers Undo.
      ..removeCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          key: key,
          content: Text(text, maxLines: 4, overflow: TextOverflow.ellipsis),
          duration: duration,
          persist: false,
          behavior: SnackBarBehavior.floating,
          margin: _margin,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(GolpoRadii.lg),
          ),
          showCloseIcon: undo == null,
          action: undo == null
              ? null
              : SnackBarAction(label: undoText, onPressed: undo),
        ),
      );
  }

  /// Says that nothing was changed, and why.
  void failed(String text) =>
      _show(organizeFailureKey, text, const Duration(seconds: 6));

  /// Shows and announces [text], what a move did, with Undo.
  void moved(LibraryRepository repo, String text, LibraryMoveUndo undo) {
    if (_gone) return;
    _say(_messenger!.context, text);
    _show(
      organizeMovedKey,
      text,
      organizeUndoDuration,
      undo: () => unawaited(_undo(repo, undo)),
    );
  }

  Future<void> _undo(LibraryRepository repo, LibraryMoveUndo undo) async {
    try {
      await repo.undoMove(undo);
    } on LibraryException {
      return failed(undoOutdatedText);
    } on Object {
      return failed(undoFailedText);
    }
    final messenger = _messenger;
    if (messenger == null || !messenger.mounted) return;
    _say(messenger.context, undoneText);
    _show(organizeUndoneKey, undoneText, const Duration(seconds: 4));
  }
}

/// Moves [item] into [target] (the top level when null) and says what
/// happened. The core move is one transaction, so a refusal leaves the list
/// as it was.
Future<void> moveItemInto(
  BuildContext context,
  WidgetRef ref,
  LibraryItem item,
  LibraryFolder? target,
) async {
  final messages = ShelfMessages.of(context);
  try {
    final repo = await ref.read(libraryRepositoryProvider.future);
    final undo = await repo.moveAll([item.id], newParentId: target?.id);
    messages.moved(repo, movedToFolderText(item.title, target?.title), undo);
  } on Object catch (error) {
    messages.failed(organizeFailureMessage(error, item));
  }
}

/// Puts [dragged] and [target] into a new folder on the level [parentId], at
/// the place of [target], and says so.
///
/// A target shown on the level but kept in another folder (the highlighted
/// book) has no place there: the folder takes the place of [dragged].
Future<void> groupItems(
  BuildContext context,
  WidgetRef ref, {
  required LibraryItem dragged,
  required LibraryItem target,
  required String? parentId,
}) async {
  final messages = ShelfMessages.of(context);
  try {
    final repo = await ref.read(libraryRepositoryProvider.future);
    final made = await repo.moveIntoNewFolder(
      [target.id, dragged.id],
      title: newFolderText,
      numberTitle: true,
      parentId: parentId,
      at: target.id,
    );
    messages.moved(repo, groupedText(dragged.title, target.title), made.undo);
  } on Object catch (error) {
    messages.failed(organizeFailureMessage(error, dragged));
  }
}

/// Persists a new order of the children of [parentId]. [ids] lists every
/// child once. Returns whether it was stored.
Future<bool> storeOrder(
  BuildContext context,
  WidgetRef ref,
  String? parentId,
  List<String> ids,
) async {
  final messages = ShelfMessages.of(context);
  try {
    final repo = await ref.read(libraryRepositoryProvider.future);
    await repo.reorder(parentId, ids);
    return true;
  } on Object {
    messages.failed(reorderFailedText);
    return false;
  }
}

/// Applies an order [step] to the row [item] of [order] and announces the new
/// position on the shelf.
Future<void> stepItem(
  BuildContext context,
  WidgetRef ref,
  LibraryItem item,
  ShelfOrder order,
  ReorderStep step,
) async {
  final from = order.movable.indexOf(item.id);
  if (from < 0) return;
  final to = reorderTarget(step, from, order.movable.length);
  if (to == null) return;
  await moveOnShelf(context, ref, item, order, from, to);
}

/// Stores the order after [item] went from [from] to [to] of the movable
/// tiles of [order], and announces its new position on the shelf.
Future<void> moveOnShelf(
  BuildContext context,
  WidgetRef ref,
  LibraryItem item,
  ShelfOrder order,
  int from,
  int to,
) async {
  if (from == to) return;
  final stored = await storeOrder(
    context,
    ref,
    item.parentId,
    order.moved(from, to),
  );
  if (stored && context.mounted) {
    announceMoved(context, item.title, order.placeOf(to), order.total);
  }
}
