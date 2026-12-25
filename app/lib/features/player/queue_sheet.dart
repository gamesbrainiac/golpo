import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/organize/organize_actions.dart';
import 'package:golpo/features/library/organize/organize_text.dart';
import 'package:golpo/features/player/player_announcer.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/player/player_sheet.dart';
import 'package:golpo/features/player/queue_providers.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the queue list, for tests.
const queueListKey = ValueKey('queue-list');

/// Key of the empty-queue text.
const queueEmptyKey = ValueKey('queue-empty');

/// Key of the "Add this book to the queue" button.
const queueAddCurrentKey = ValueKey('queue-add-current');

/// Key of the Clear button.
const queueClearKey = ValueKey('queue-clear');

/// Key of the clear confirmation dialog.
const queueClearDialogKey = ValueKey('queue-clear-dialog');

/// Key of the confirmation's Cancel action (focused when it opens).
const queueClearCancelKey = ValueKey('queue-clear-cancel');

/// Key of the confirmation's destructive Clear action.
const queueClearConfirmKey = ValueKey('queue-clear-confirm');

/// Key of the row of the queued book [bookId].
ValueKey<String> queueRowKey(String bookId) => ValueKey('queue-row-$bookId');

/// Key of the item actions button of the row of [bookId].
ValueKey<String> queueRowActionsKey(String bookId) =>
    ValueKey('queue-actions-$bookId');

/// Key of the "Move up" entry of the item actions.
const queueMoveUpKey = ValueKey('queue-move-up');

/// Key of the "Move down" entry of the item actions.
const queueMoveDownKey = ValueKey('queue-move-down');

/// Key of the "Remove from queue" entry of the item actions.
const queueRemoveKey = ValueKey('queue-remove');

/// Text of the confirmation: how many books Clear removes.
String queueClearText(int count) =>
    'This removes ${count == 1 ? '1 book' : '$count books'} from the queue. '
    'The books stay in your library.';

/// Row label read by a screen reader.
String queueRowLabel(String title, int position, int total) =>
    '$title, position $position of $total';

/// Opens the queue as a modal bottom sheet: the queued books in play order
/// with item actions (Move up, Move down, Remove), "Add this book" for the
/// book in the player, and Clear (which asks first).
Future<void> showQueueSheet(BuildContext context) {
  return showPlayerSheet(context, builder: (_) => const QueueSheet());
}

/// The content of the queue sheet.
class QueueSheet extends ConsumerWidget {
  const QueueSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final ids = ref.watch(playQueueProvider).value ?? const <String>[];
    final engine = ref.watch(playbackEngineProvider).value;
    final current = ref.watch(playbackStateProvider).value?.book;
    final canAddCurrent =
        engine != null && current != null && !ids.contains(current.id);
    const minimum = Size(GolpoSizes.minTapTarget, GolpoSizes.minTapTarget);
    final announce = announcerFor(context);

    final short = playerSheetIsShort(context);
    final footer = Padding(
      padding: const EdgeInsets.all(GolpoSpacing.screenPadding),
      child: Wrap(
        alignment: WrapAlignment.start,
        spacing: GolpoSpacing.md,
        runSpacing: GolpoSpacing.md,
        children: [
          if (canAddCurrent)
            FilledButton.icon(
              key: queueAddCurrentKey,
              style: FilledButton.styleFrom(minimumSize: minimum),
              icon: const Icon(Icons.playlist_add),
              label: const Text('Add this book to the queue'),
              onPressed: () {
                engine.queue.add(current.id);
                announce(
                  queueAddedText(current.title, engine.queue.ids.length),
                );
              },
            ),
          if (ids.isNotEmpty)
            OutlinedButton.icon(
              key: queueClearKey,
              style: OutlinedButton.styleFrom(minimumSize: minimum),
              icon: const Icon(Icons.clear_all),
              label: const Text('Clear queue'),
              onPressed: () => unawaited(
                _confirmClear(context, engine?.queue, ids.length, announce),
              ),
            ),
        ],
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            GolpoSpacing.screenPadding,
            0,
            GolpoSpacing.screenPadding,
            GolpoSpacing.md,
          ),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Semantics(
              header: true,
              child: Text('Queue', style: theme.textTheme.titleLarge),
            ),
          ),
        ),
        Flexible(
          child: ids.isEmpty
              ? SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(
                          GolpoSpacing.screenPadding,
                        ),
                        child: Text(
                          'The queue is empty. Add a book from a library row '
                          'or from here.',
                          key: queueEmptyKey,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            color: palette.textSecondary,
                          ),
                        ),
                      ),
                      if (short) footer,
                    ],
                  ),
                )
              : ListView.builder(
                  key: queueListKey,
                  shrinkWrap: true,
                  itemCount: ids.length + (short ? 1 : 0),
                  itemBuilder: (context, index) => index == ids.length
                      ? footer
                      : _QueueRow(
                          bookId: ids[index],
                          index: index,
                          count: ids.length,
                          queue: engine?.queue,
                        ),
                ),
        ),
        if (!short) footer,
      ],
    );
  }
}

Future<void> _confirmClear(
  BuildContext context,
  PlayQueue? queue,
  int count,
  void Function(String) announce,
) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (_) => _ClearDialog(count: count),
  );
  if (confirmed != true || queue == null) return;
  queue.clear();
  announce('Queue cleared');
}

class _ClearDialog extends StatelessWidget {
  const _ClearDialog({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    const minimum = Size(GolpoSizes.minTapTarget, GolpoSizes.minTapTarget);
    return AlertDialog(
      key: queueClearDialogKey,
      scrollable: true,
      title: Semantics(header: true, child: const Text('Clear the queue?')),
      content: Text(queueClearText(count)),
      actions: [
        TextButton(
          key: queueClearCancelKey,
          autofocus: true,
          style: TextButton.styleFrom(minimumSize: minimum),
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: queueClearConfirmKey,
          style: FilledButton.styleFrom(
            minimumSize: minimum,
            backgroundColor: palette.danger,
            foregroundColor: theme.colorScheme.onError,
          ),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(
            'Clear',
            semanticsLabel: count == 1
                ? 'Clear 1 book from the queue'
                : 'Clear $count books from the queue',
          ),
        ),
      ],
    );
  }
}

class _QueueRow extends ConsumerWidget {
  const _QueueRow({
    required this.bookId,
    required this.index,
    required this.count,
    required this.queue,
  });

  final String bookId;
  final int index;
  final int count;
  final PlayQueue? queue;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final title =
        ref.watch(queuedBookTitleProvider(bookId)).value ??
        unknownQueuedBookText;
    final announce = announcerFor(context);

    void step(ReorderStep s) {
      final target = reorderTarget(s, index, count);
      if (target == null || queue == null) return;
      queue!.move(index, target);
      announce(movedToPositionText(title, target + 1, count));
    }

    void remove() {
      queue?.remove(bookId);
      announce('Removed $title from the queue');
    }

    final canUp = reorderTarget(ReorderStep.up, index, count) != null;
    final canDown = reorderTarget(ReorderStep.down, index, count) != null;
    return Semantics(
      key: queueRowKey(bookId),
      label: queueRowLabel(title, index + 1, count),
      container: true,
      customSemanticsActions: {
        if (canUp)
          const CustomSemanticsAction(label: moveUpText): () =>
              step(ReorderStep.up),
        if (canDown)
          const CustomSemanticsAction(label: moveDownText): () =>
              step(ReorderStep.down),
        const CustomSemanticsAction(label: 'Remove from queue'): remove,
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: GolpoSizes.minTapTarget),
        child: Padding(
          padding: const EdgeInsetsDirectional.only(
            start: GolpoSpacing.screenPadding,
            end: GolpoSpacing.sm,
          ),
          child: Row(
            children: [
              ExcludeSemantics(
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(
                    end: GolpoSpacing.md,
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: GolpoSpacing.xxl,
                    ),
                    child: Text(
                      '${index + 1}',
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: palette.textSecondary,
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: ExcludeSemantics(
                  child: Text(title, style: theme.textTheme.bodyLarge),
                ),
              ),
              PopupMenuButton<void>(
                key: queueRowActionsKey(bookId),
                tooltip: 'Actions for $title',
                icon: const Icon(Icons.more_vert),
                constraints: const BoxConstraints(minWidth: 160),
                itemBuilder: (context) => [
                  _item(
                    queueMoveUpKey,
                    moveUpText,
                    orderActionLabel(moveUpText, title),
                    canUp ? () => step(ReorderStep.up) : null,
                  ),
                  _item(
                    queueMoveDownKey,
                    moveDownText,
                    orderActionLabel(moveDownText, title),
                    canDown ? () => step(ReorderStep.down) : null,
                  ),
                  _item(
                    queueRemoveKey,
                    'Remove from queue',
                    'Remove $title from the queue',
                    remove,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  PopupMenuItem<void> _item(
    Key key,
    String text,
    String label,
    VoidCallback? onTap,
  ) {
    return PopupMenuItem<void>(
      key: key,
      enabled: onTap != null,
      onTap: onTap,
      height: GolpoSizes.minTapTarget,
      child: Semantics(label: label, excludeSemantics: true, child: Text(text)),
    );
  }
}
