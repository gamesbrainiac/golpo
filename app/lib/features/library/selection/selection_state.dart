import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// What the user has selected on one level of the library.
class LibrarySelection {
  const LibrarySelection({this.active = false, this.ids = const []});

  /// Selection mode is on (it can be on with nothing selected).
  final bool active;

  /// The selected ids in the order they were selected (the order a bind uses).
  final List<String> ids;

  bool contains(String id) => ids.contains(id);
  int get count => ids.length;
}

/// The selection of one level (null is the library root, else a folder id).
/// It lives while the level's screen is shown.
final librarySelectionProvider = NotifierProvider.autoDispose
    .family<LibrarySelectionNotifier, LibrarySelection, String?>(
      LibrarySelectionNotifier.new,
    );

class LibrarySelectionNotifier extends Notifier<LibrarySelection> {
  LibrarySelectionNotifier(this.parentId);

  final String? parentId;

  @override
  LibrarySelection build() => const LibrarySelection();

  /// Starts selection mode, with [id] selected when given.
  void start([String? id]) =>
      state = LibrarySelection(active: true, ids: [?id]);

  /// Leaves selection mode and forgets the selection.
  void exit() => state = const LibrarySelection();

  void toggle(String id) {
    final ids = [...state.ids];
    if (!ids.remove(id)) ids.add(id);
    state = LibrarySelection(active: true, ids: ids);
  }

  void selectAll(List<String> all) =>
      state = LibrarySelection(active: true, ids: [...all]);

  /// Keeps only the ids in [keep] (items that moved or went are dropped).
  void retain(Iterable<String> keep) {
    final set = keep.toSet();
    final ids = [
      for (final i in state.ids)
        if (set.contains(i)) i,
    ];
    if (ids.length != state.ids.length) {
      state = LibrarySelection(active: state.active, ids: ids);
    }
  }
}

// Every word selection mode shows or announces.
const selectText = 'Select';
const deselectText = 'Deselect';
const selectItemsTooltip = 'Select items';
const selectionDoneText = 'Done';
const selectionDoneTooltip = 'Leave selection mode';
const selectAllText = 'Select all';
const selectionModeOnText = 'Selection mode on';
const selectionModeOffText = 'Selection mode off';
const bulkMoveText = 'Move';
const bulkBindText = 'Bind';
const bulkMarkFinishedText = 'Mark finished';
const bulkDeleteText = 'Delete';

String selectionCountText(int n) => '$n selected';
String selectionRowState(bool selected) =>
    selected ? 'selected' : 'not selected';

/// Tells a screen reader [message].
void announceSelection(BuildContext context, String message) {
  final view = View.of(context);
  final direction = Directionality.maybeOf(context) ?? TextDirection.ltr;
  unawaited(SemanticsService.sendAnnouncement(view, message, direction));
}
