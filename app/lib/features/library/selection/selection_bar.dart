import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/selection/bulk_actions.dart';
import 'package:golpo/features/library/selection/selection_state.dart';
import 'package:golpo/features/plugins/enrichment/details_search.dart';
import 'package:golpo/features/plugins/enrichment/details_search_sheet.dart';
import 'package:golpo/features/plugins/enrichment/details_search_text.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the bar shown in selection mode.
const selectionBarKey = ValueKey('selection-bar');

/// Key of the count in the bar.
const selectionCountKey = ValueKey('selection-count');

/// Keys of the bar's buttons.
const selectionDoneKey = ValueKey('selection-done');
const selectionSelectAllKey = ValueKey('selection-select-all');
const selectionMoveKey = ValueKey('selection-move');
const selectionBindKey = ValueKey('selection-bind');
const selectionMarkFinishedKey = ValueKey('selection-mark-finished');
const selectionFindDetailsKey = ValueKey('selection-find-details');
const selectionDeleteKey = ValueKey('selection-delete');

const _target = Size(48, 48);

/// Windows shorter than this (logical points) are landscape phones.
const _shortWindowHeight = 500.0;

/// The count and the bulk actions of selection mode, above the list.
class SelectionBar extends ConsumerStatefulWidget {
  const SelectionBar({
    super.key,
    required this.parentId,
    required this.items,
    this.maxHeight,
  });

  final String? parentId;

  /// Every item of the level.
  final List<LibraryItem> items;

  /// The most height the bar takes; 40 percent of the window when null. The
  /// list passes a share of the room it has, which a keyboard or a short
  /// window makes smaller than the window.
  final double? maxHeight;

  @override
  ConsumerState<SelectionBar> createState() => _SelectionBarState();
}

class _SelectionBarState extends ConsumerState<SelectionBar> {
  /// One node per action that opens a dialog or sheet. The pressed button
  /// takes the focus first, so when the dialog closes the route gives it back
  /// (a touch alone never focuses a button).
  final _focus = <Key, FocusNode>{};

  FocusNode _nodeFor(Key key) =>
      _focus.putIfAbsent(key, () => FocusNode(debugLabel: 'selection $key'));

  @override
  void dispose() {
    for (final node in _focus.values) {
      node.dispose();
    }
    super.dispose();
  }

  Future<void> _findDetails(List<LibraryItem> chosen) {
    Future<List<String>> ids() async =>
        booksAmong(await ref.read(libraryRepositoryProvider.future), chosen);
    return findMissingDetails(
      context,
      ids(),
      onStart: ref
          .read(librarySelectionProvider(widget.parentId).notifier)
          .exit,
    );
  }

  @override
  Widget build(BuildContext context) {
    final parentId = widget.parentId;
    final items = widget.items;
    final selection = ref.watch(librarySelectionProvider(parentId));
    final notifier = ref.read(librarySelectionProvider(parentId).notifier);
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final byId = {for (final i in items) i.id: i};
    final chosen = [for (final id in selection.ids) ?byId[id]];
    final any = chosen.isNotEmpty;
    final hasBook = chosen.any((i) => i is LibraryBook);
    final all = chosen.length == items.length;

    Widget action(
      Key key,
      IconData icon,
      String label,
      VoidCallback? onPressed,
    ) {
      final node = _nodeFor(key);
      return TextButton.icon(
        key: key,
        focusNode: node,
        style: TextButton.styleFrom(
          minimumSize: _target,
          tapTargetSize: MaterialTapTargetSize.padded,
        ),
        onPressed: onPressed == null
            ? null
            : () {
                node.requestFocus();
                onPressed();
              },
        icon: Icon(icon),
        label: Text(label),
      );
    }

    final countText = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      child: Semantics(
        liveRegion: true,
        header: true,
        child: Text(
          selectionCountText(chosen.length),
          key: selectionCountKey,
          style: theme.textTheme.titleMedium,
        ),
      ),
    );
    // In a short window (a landscape phone) the count sits in the same
    // wrapping line as the actions, so the bar takes less of the height.
    final short = MediaQuery.sizeOf(context).height < _shortWindowHeight;

    final buttons = <Widget>[
      action(
        selectionMoveKey,
        Icons.drive_file_move_outlined,
        bulkMoveText,
        any ? () => bulkMove(context, ref, notifier, chosen) : null,
      ),
      action(
        selectionBindKey,
        Icons.merge_type,
        bulkBindText,
        chosen.length >= 2
            ? () => bulkBind(context, ref, notifier, chosen)
            : null,
      ),
      action(
        selectionMarkFinishedKey,
        Icons.done_all,
        bulkMarkFinishedText,
        hasBook ? () => bulkMarkFinished(context, ref, notifier, chosen) : null,
      ),
      action(
        selectionFindDetailsKey,
        Icons.manage_search,
        DetailsSearchText.action,
        any ? () => unawaited(_findDetails(chosen)) : null,
      ),
      action(
        selectionDeleteKey,
        Icons.delete_outline,
        bulkDeleteText,
        any ? () => bulkDelete(context, ref, notifier, chosen) : null,
      ),
      if (!all)
        TextButton(
          key: selectionSelectAllKey,
          style: TextButton.styleFrom(minimumSize: _target),
          onPressed: () {
            notifier.selectAll([for (final i in items) i.id]);
            announceSelection(context, selectionCountText(items.length));
          },
          child: const Text(selectAllText),
        ),
      TextButton(
        key: selectionDoneKey,
        style: TextButton.styleFrom(minimumSize: _target),
        onPressed: () {
          notifier.exit();
          announceSelection(context, selectionModeOffText);
        },
        child: const Text(selectionDoneText),
      ),
    ];

    // At large text the buttons wrap onto many lines: the bar then scrolls
    // inside a share of the window so the list keeps room.
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: widget.maxHeight ?? MediaQuery.sizeOf(context).height * 0.4,
      ),
      child: SingleChildScrollView(
        child: Container(
          key: selectionBarKey,
          width: double.infinity,
          margin: const EdgeInsets.only(top: 8, bottom: 4),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: BorderRadius.circular(GolpoRadii.sm),
            border: Border.all(color: palette.outline),
          ),
          child: short
              ? Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 4,
                  children: [countText, ...buttons],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    countText,
                    Wrap(spacing: 4, children: buttons),
                  ],
                ),
        ),
      ),
    );
  }
}
