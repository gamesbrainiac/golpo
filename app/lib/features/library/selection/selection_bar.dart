import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/selection/bulk_actions.dart';
import 'package:golpo/features/library/selection/selection_state.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the bar shown in selection mode.
const selectionBarKey = ValueKey('selection-bar');

/// Key of the count in the bar.
const selectionCountKey = ValueKey('selection-count');

/// Key of the header button that starts selection mode.
const librarySelectButtonKey = ValueKey('library-select-button');

/// Keys of the bar's buttons.
const selectionDoneKey = ValueKey('selection-done');
const selectionSelectAllKey = ValueKey('selection-select-all');
const selectionMoveKey = ValueKey('selection-move');
const selectionBindKey = ValueKey('selection-bind');
const selectionMarkFinishedKey = ValueKey('selection-mark-finished');
const selectionDeleteKey = ValueKey('selection-delete');

const _target = Size(48, 48);

/// The Library header's explicit way into selection mode (the alternatives
/// are a long press, the row menu's Select and the rows' screen reader
/// action).
class LibrarySelectButton extends ConsumerWidget {
  const LibrarySelectButton({super.key, this.parentId});

  final String? parentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = ref.watch(librarySelectionProvider(parentId)).active;
    return IconButton(
      key: librarySelectButtonKey,
      tooltip: active ? selectionDoneTooltip : selectItemsTooltip,
      constraints: BoxConstraints.tight(_target),
      icon: Icon(active ? Icons.close : Icons.checklist),
      onPressed: () {
        final notifier = ref.read(librarySelectionProvider(parentId).notifier);
        if (active) {
          notifier.exit();
          announceSelection(context, selectionModeOffText);
        } else {
          notifier.start();
          announceSelection(
            context,
            '$selectionModeOnText, ${selectionCountText(0)}',
          );
        }
      },
    );
  }
}

/// The count and the bulk actions of selection mode, above the list.
class SelectionBar extends ConsumerWidget {
  const SelectionBar({super.key, required this.parentId, required this.items});

  final String? parentId;

  /// Every item of the level.
  final List<LibraryItem> items;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
    ) => TextButton.icon(
      key: key,
      style: TextButton.styleFrom(
        minimumSize: _target,
        tapTargetSize: MaterialTapTargetSize.padded,
      ),
      onPressed: onPressed,
      icon: Icon(icon),
      label: Text(label),
    );

    // At large text the buttons wrap onto many lines: the bar then scrolls
    // inside a share of the window so the list keeps room.
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.4,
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
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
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
              ),
              Wrap(
                spacing: 4,
                children: [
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
                    hasBook
                        ? () => bulkMarkFinished(context, ref, notifier, chosen)
                        : null,
                  ),
                  action(
                    selectionDeleteKey,
                    Icons.delete_outline,
                    bulkDeleteText,
                    any
                        ? () => bulkDelete(context, ref, notifier, chosen)
                        : null,
                  ),
                  if (!all)
                    TextButton(
                      key: selectionSelectAllKey,
                      style: TextButton.styleFrom(minimumSize: _target),
                      onPressed: () {
                        notifier.selectAll([for (final i in items) i.id]);
                        announceSelection(
                          context,
                          selectionCountText(items.length),
                        );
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
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
