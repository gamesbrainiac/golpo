import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/organize/organize_text.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the snack bar that reports a refused or failed move or reorder.
const organizeFailureKey = ValueKey('organize-failure');

/// Key of the snack bar that confirms a move.
const organizeMovedKey = ValueKey('organize-moved');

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

/// What the row needs to offer move and reorder: set on every row.
class RowOrganize {
  const RowOrganize({
    required this.onMoveTo,
    this.index,
    this.count = 0,
    this.onStep,
    this.dragIndex,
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

  /// The index the row's drag handle drags, or null without a handle.
  final int? dragIndex;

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

void _fail(ScaffoldMessengerState? messenger, String message) {
  messenger?.showSnackBar(
    SnackBar(
      key: organizeFailureKey,
      content: Text(message),
      duration: const Duration(seconds: 6),
      showCloseIcon: true,
    ),
  );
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
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    final repo = await ref.read(libraryRepositoryProvider.future);
    await repo.move(item.id, newParentId: target?.id);
  } on Object catch (error) {
    _fail(messenger, organizeFailureMessage(error, item));
    return;
  }
  final text = movedToFolderText(item.title, target?.title);
  messenger?.showSnackBar(
    SnackBar(
      key: organizeMovedKey,
      content: Text(text),
      duration: const Duration(seconds: 4),
    ),
  );
}

/// Persists a new order of the children of [parentId]. [ids] lists every
/// child once. Returns whether it was stored.
Future<bool> storeOrder(
  BuildContext context,
  WidgetRef ref,
  String? parentId,
  List<String> ids,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    final repo = await ref.read(libraryRepositoryProvider.future);
    await repo.reorder(parentId, ids);
    return true;
  } on Object {
    _fail(messenger, reorderFailedText);
    return false;
  }
}

/// Applies an order [step] to the row [item] at [index] of [ids] and announces
/// the new position.
Future<void> stepItem(
  BuildContext context,
  WidgetRef ref,
  LibraryItem item,
  List<String> ids,
  ReorderStep step,
) async {
  final from = ids.indexOf(item.id);
  if (from < 0) return;
  final to = reorderTarget(step, from, ids.length);
  if (to == null) return;
  final stored = await storeOrder(
    context,
    ref,
    item.parentId,
    movedWithin(ids, from, to),
  );
  if (stored && context.mounted) {
    _say(context, movedToPositionText(item.title, to + 1, ids.length));
  }
}
