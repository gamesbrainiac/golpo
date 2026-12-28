import 'dart:async';

import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/book_detail/library_book_route.dart';
import 'package:golpo/features/library/copies/copies_providers.dart';
import 'package:golpo/features/library/copies/copies_text.dart';
import 'package:golpo/features/library/copies/copy_choice.dart';
import 'package:golpo/features/library/delete_flow.dart';
import 'package:golpo/features/library/edit/edit_item_screen.dart';
import 'package:golpo/features/library/library_availability_providers.dart';
import 'package:golpo/features/library/library_data.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/open_book.dart';
import 'package:golpo/features/library/organize/move_sheet.dart';
import 'package:golpo/features/library/organize/organize_actions.dart';
import 'package:golpo/features/library/progress_actions.dart';
import 'package:golpo/features/library/relocate_flow.dart';
import 'package:golpo/features/library/selection/selection_bar.dart';
import 'package:golpo/features/library/selection/selection_state.dart';
import 'package:golpo/features/library/widgets/book_row.dart';
import 'package:golpo/features/library/widgets/folder_row.dart';
import 'package:golpo/features/library/widgets/row_actions.dart';
import 'package:golpo/features/player/queue_providers.dart';
import 'package:golpo/features/plugins/enrichment/candidate_sheet.dart';
import 'package:golpo/features/plugins/enrichment/details_lookup_port.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo/shell/shell_layout.dart';
import 'package:golpo/widgets/adaptive_columns.dart';
import 'package:golpo/widgets/empty_state.dart';
import 'package:golpo_core/golpo_core.dart' hide BookProgress;
import 'package:material_ui/material_ui.dart';

/// Pattern of the folder route inside the Library branch.
const libraryFolderRoutePattern = 'folder/:id';

/// The route location of the folder [id].
String libraryFolderLocation(String id) =>
    '${AppRoutes.library}/folder/${Uri.encodeComponent(id)}';

/// Height of one list row at the default text scale: the 52 point cover, the
/// row's vertical padding and its divider, with a little room to spare.
const libraryRowHeight = 76.0;

/// Key of the scrollable list of the Library root.
const libraryListKey = ValueKey('library-list');

/// Key of the scrollable list of a folder.
const libraryFolderListKey = ValueKey('library-folder-list');

/// Key of the loading indicator shown while the library opens.
const libraryLoadingKey = ValueKey('library-loading');

/// Key of the error state with the retry action.
const libraryErrorKey = ValueKey('library-error');

/// How long the library loads before its spinner shows. A library that opens
/// quickly never flashes a spinner, and the first frame has nothing animating
/// (`test/startup_test.dart`).
const libraryLoadingSpinnerDelay = Duration(milliseconds: 300);

/// The loading state of the library, announced to screen readers.
class LibraryLoading extends StatefulWidget {
  const LibraryLoading({super.key = libraryLoadingKey});

  @override
  State<LibraryLoading> createState() => _LibraryLoadingState();
}

class _LibraryLoadingState extends State<LibraryLoading> {
  Timer? _timer;
  bool _spinner = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(libraryLoadingSpinnerDelay, () {
      if (mounted) setState(() => _spinner = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Loading your library',
      child: Center(
        child: _spinner
            ? const CircularProgressIndicator()
            : const SizedBox.shrink(),
      ),
    );
  }
}

/// The error state when the library cannot be opened or read, with a retry.
///
/// A database that cannot be opened for a reason the core names (newer
/// schema, failed migration, corrupt file) shows the recovery screens instead
/// (`recovery/library_open_problem.dart`); this is the error for the rest.
class LibraryError extends ConsumerWidget {
  const LibraryError({super.key = libraryErrorKey, this.parentId});

  /// The level that failed, so its stream is restarted with the database.
  final String? parentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return EmptyState(
      icon: Icons.error_outline,
      title: 'Could not open your library',
      message: 'Your books are safe. Try again.',
      actionLabel: 'Try again',
      onAction: () {
        ref.invalidate(storageRootProvider);
        ref.invalidate(libraryDatabaseProvider);
        ref.invalidate(libraryLevelProvider(parentId));
      },
    );
  }
}

/// The rows of one level: a windowed, multi-column list that loads another
/// page when scrolled near its end.
class LibraryItemsList extends ConsumerStatefulWidget {
  const LibraryItemsList({
    super.key,
    required this.parentId,
    required this.items,
  });

  final String? parentId;
  final List<LibraryItem> items;

  @override
  ConsumerState<LibraryItemsList> createState() => _LibraryItemsListState();
}

class _LibraryItemsListState extends ConsumerState<LibraryItemsList> {
  // One controller for both forms of the list (a draggable column in manual
  // order, a grid otherwise), so a rotation that swaps them keeps the scroll
  // position.
  final _controller = ScrollController();
  double _offset = 0;
  bool? _dragging;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() {
      if (_controller.hasClients) _offset = _controller.offset;
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Puts the scroll position back after the list changed form.
  void _restoreOffset() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients) return;
      final max = _controller.position.maxScrollExtent;
      _controller.jumpTo(_offset > max ? max : _offset);
    });
  }

  @override
  Widget build(BuildContext context) {
    final parentId = widget.parentId;
    final items = widget.items;
    final window = ref.watch(libraryWindowProvider(parentId));
    // Order can change only in manual order and with no status filter, when
    // the list is the folder's whole stored order.
    final manual =
        (ref.watch(librarySortProvider).value ?? defaultLibrarySort) ==
            LibrarySort.manual &&
        (ref.watch(libraryFilterProvider).value ?? defaultLibraryFilter) ==
            LibraryStatusFilter.all;
    final ids = [for (final i in items) i.id];
    final selection = ref.watch(librarySelectionProvider(parentId));
    // Items that moved or went are no longer selected.
    if (selection.ids.any((id) => !ids.contains(id))) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(librarySelectionProvider(parentId).notifier).retain(ids);
        }
      });
    }
    final count = window < items.length ? window : items.length;

    bool nearEnd(ScrollMetrics m) => m.extentAfter < 600;
    void loadMore() {
      if (count < items.length) {
        ref.read(libraryWindowProvider(parentId).notifier).loadMore();
      }
    }

    final list = NotificationListener<Notification>(
      onNotification: (n) {
        final metrics = switch (n) {
          ScrollNotification() => n.metrics,
          ScrollMetricsNotification() => n.metrics,
          _ => null,
        };
        if (metrics != null && metrics.axis == Axis.vertical) {
          if (nearEnd(metrics)) loadMore();
        }
        return false;
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Dragging needs one column: a grid has no reorderable form, so in
          // columns the rows keep the menu and screen reader actions only.
          final drag =
              manual &&
              ShellLayout.columnsFor(
                    constraints.maxWidth,
                    textGrowth: ShellLayout.textGrowthOf(
                      MediaQuery.textScalerOf(context),
                    ),
                  ) ==
                  1;
          if (_dragging != null && _dragging != drag) _restoreOffset();
          _dragging = drag;
          if (drag) {
            return ReorderableListView.builder(
              scrollController: _controller,
              key: parentId == null ? libraryListKey : libraryFolderListKey,
              buildDefaultDragHandles: false,
              itemCount: count,
              onReorderItem: (from, to) =>
                  unawaited(_dragged(context, ref, items, ids, from, to)),
              itemBuilder: (context, i) => LibraryRow(
                key: ValueKey(items[i].id),
                item: items[i],
                position: LibraryRowPosition(
                  i,
                  ids,
                  manual: true,
                  handle: true,
                ),
              ),
            );
          }
          return AdaptiveColumnList(
            controller: _controller,
            key: parentId == null ? libraryListKey : libraryFolderListKey,
            itemCount: count,
            rowHeight: libraryRowHeight,
            contentHeight: libraryRowContentHeight,
            itemBuilder: (context, i) => LibraryRow(
              key: ValueKey(items[i].id),
              item: items[i],
              position: LibraryRowPosition(
                i,
                ids,
                manual: manual,
                handle: false,
              ),
            ),
          );
        },
      ),
    );
    // System back leaves selection mode before it leaves the screen. The
    // list keeps its slot (a key) when the bar appears, so it keeps its scroll
    // position.
    return PopScope(
      canPop: !selection.active,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        ref.read(librarySelectionProvider(parentId).notifier).exit();
        announceSelection(context, selectionModeOffText);
      },
      child: LayoutBuilder(
        builder: (context, constraints) => Column(
          children: [
            if (selection.active)
              SelectionBar(
                parentId: parentId,
                items: items,
                // A share of the room this list has, not of the window.
                maxHeight: constraints.hasBoundedHeight
                    ? constraints.maxHeight * 0.4
                    : null,
              ),
            Expanded(key: const ValueKey('library-list-slot'), child: list),
          ],
        ),
      ),
    );
  }
}

Future<void> _dragged(
  BuildContext context,
  WidgetRef ref,
  List<LibraryItem> items,
  List<String> ids,
  int from,
  int to,
) async {
  final target = to;
  if (target == from) return;
  final stored = await storeOrder(
    context,
    ref,
    items[from].parentId,
    movedWithin(ids, from, target),
  );
  if (stored && context.mounted) {
    announceMoved(context, items[from].title, target + 1, ids.length);
  }
}

/// Where a row sits in its list, for the move and reorder actions.
class LibraryRowPosition {
  const LibraryRowPosition(
    this.index,
    this.ids, {
    required this.manual,
    required this.handle,
  });

  final int index;

  /// Every id of the list in display order.
  final List<String> ids;

  /// The list is in manual order, unfiltered, so its order can be changed.
  final bool manual;

  /// The row carries a drag handle.
  final bool handle;
}

/// One row: a [BookRow] or a [FolderRow] filled from its providers.
class LibraryRow extends ConsumerWidget {
  const LibraryRow({super.key, required this.item, this.position});

  final LibraryItem item;

  /// Where the row sits; null leaves the move and reorder actions out.
  final LibraryRowPosition? position;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pos = position;
    // Selection belongs to the level's list; a search hit (no position) has
    // none.
    final selectable = pos != null;
    final selectionNotifier = ref.read(
      librarySelectionProvider(item.parentId).notifier,
    );
    final selection = selectable
        ? ref.watch(librarySelectionProvider(item.parentId))
        : const LibrarySelection();
    final selecting = selection.active;
    final isSelected = selection.contains(item.id);
    void start() {
      selectionNotifier.start(item.id);
      announceSelection(
        context,
        '$selectionModeOnText, ${selectionCountText(1)}',
      );
    }

    void toggle() {
      selectionNotifier.toggle(item.id);
      final count = selection.count + (isSelected ? -1 : 1);
      announceSelection(
        context,
        '${isSelected ? 'Deselected' : 'Selected'} ${item.title}, '
        '${selectionCountText(count)}',
      );
    }

    final organize = pos == null
        ? null
        : RowOrganize(
            onMoveTo: () => unawaited(showMoveSheet(context, ref, item)),
            index: pos.manual ? pos.index : null,
            count: pos.ids.length,
            onStep: pos.manual
                ? (step) =>
                      unawaited(stepItem(context, ref, item, pos.ids, step))
                : null,
            dragIndex: pos.handle ? pos.index : null,
          );
    final customActions = {
      if (organize != null && !selecting)
        ...organizeSemanticsActions(item.title, organize),
      if (selectable)
        CustomSemanticsAction(
          label: selecting && isSelected ? deselectText : selectText,
        ): selecting
            ? toggle
            : start,
    };
    final rowSelected = selecting ? isSelected : null;
    final onSelect = selectable && !selecting ? start : null;
    final onToggle = selecting ? toggle : null;
    final onLongPress = selectable && !selecting ? start : null;
    switch (item) {
      case final LibraryFolder folder:
        final summary =
            ref.watch(folderSummaryProvider(folder)).value ??
            FolderSummary.empty;
        return RowWithActions(
          title: folder.title,
          onEdit: () => unawaited(showEditItemScreen(context, folder)),
          onDelete: () => unawaited(confirmAndDelete(context, ref, folder)),
          organize: organize,
          onSelect: onSelect,
          selected: rowSelected,
          onToggleSelected: onToggle,
          child: FolderRow(
            customActions: customActions,
            selected: rowSelected,
            onLongPress: onLongPress,
            title: folder.title,
            bookCount: summary.bookCount,
            playedFraction: summary.playedFraction,
            onTap:
                onToggle ??
                () => context.push(libraryFolderLocation(folder.id)),
          ),
        );
      case final LibraryBook book:
        final coverPath = book.coverPath;
        final availability = ref.watch(bookAvailabilityProvider(book.id)).value;
        final details =
            ref.watch(detailsActionsProvider(book.id)).value ??
            DetailsActions.none;
        final copies = ref.watch(
          undecidedCopiesProvider.select((v) => v.value?[book.id]),
        );
        final isFinished =
            ref.watch(bookRowProvider(book)).value is BookFinished;
        return RowWithActions(
          title: book.title,
          onDetails: () =>
              unawaited(context.push(libraryBookLocation(book.id))),
          onMarkFinished: isFinished
              ? null
              : () => unawaited(
                  changeProgress(
                    context,
                    ref,
                    book,
                    ProgressChange.markFinished,
                  ),
                ),
          onMarkUnfinished: isFinished
              ? () => unawaited(
                  changeProgress(
                    context,
                    ref,
                    book,
                    ProgressChange.markUnfinished,
                  ),
                )
              : null,
          onReset: () => unawaited(confirmAndResetProgress(context, ref, book)),
          onAddToQueue: () => unawaited(
            addToQueue(context, ref, bookId: book.id, title: book.title),
          ),
          onChooseCopy: copies == null
              ? null
              : () => unawaited(chooseCopy(context, ref, book, copies)),
          onEdit: () => unawaited(showEditItemScreen(context, book)),
          onReview: details.review
              ? () => unawaited(
                  showCandidateSheet(
                    context,
                    bookId: book.id,
                    mode: CandidateSheetMode.review,
                  ),
                )
              : null,
          onFind: details.find
              ? () => unawaited(
                  showCandidateSheet(
                    context,
                    bookId: book.id,
                    mode: CandidateSheetMode.find,
                  ),
                )
              : null,
          onDelete: () => unawaited(confirmAndDelete(context, ref, book)),
          onLocate: availability == null || availability.isAvailable
              ? null
              : () => unawaited(locateMissingFiles(context, ref, book)),
          organize: organize,
          onSelect: onSelect,
          selected: rowSelected,
          onToggleSelected: onToggle,
          child: BookRow(
            customActions: customActions,
            selected: rowSelected,
            onLongPress: onLongPress,
            title: book.title,
            author: book.author,
            notice: copies == null
                ? null
                : CopiesText.rowNotice(copies.copies.length),
            noticeSpoken: copies == null
                ? null
                : CopiesText.rowNoticeSpoken(copies.copies.length),
            sourceLabel: ref.watch(sourceLabelProvider(book.sourceId)),
            imageBytes: coverPath == null
                ? null
                : ref.watch(coverBytesProvider(coverPath)).value,
            progress:
                ref.watch(bookRowProvider(book)).value ??
                const BookNotStarted(),
            availability: availability,
            onTap: onToggle ?? () => unawaited(openBook(context, ref, book)),
          ),
        );
    }
  }
}
