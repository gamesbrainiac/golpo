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
import 'package:golpo/features/library/highlighted_book.dart';
import 'package:golpo/features/library/library_availability_providers.dart';
import 'package:golpo/features/library/library_data.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/open_book.dart';
import 'package:golpo/features/library/organize/move_sheet.dart';
import 'package:golpo/features/library/organize/organize_actions.dart';
import 'package:golpo/features/library/organize/shelf_drag.dart';
import 'package:golpo/features/library/progress_actions.dart';
import 'package:golpo/features/library/relocate_flow.dart';
import 'package:golpo/features/library/selection/selection_bar.dart';
import 'package:golpo/features/library/selection/selection_state.dart';
import 'package:golpo/features/library/widgets/book_cover.dart';
import 'package:golpo/features/library/widgets/book_highlight.dart';
import 'package:golpo/features/library/widgets/book_row.dart';
import 'package:golpo/features/library/widgets/compact_book_row.dart';
import 'package:golpo/features/library/widgets/compact_folder_row.dart';
import 'package:golpo/features/library/widgets/folder_covers.dart';
import 'package:golpo/features/library/widgets/folder_row.dart';
import 'package:golpo/features/library/widgets/library_tile.dart'
    show libraryTileRadius;
import 'package:golpo/features/library/widgets/row_actions.dart';
import 'package:golpo/features/player/queue_providers.dart';
import 'package:golpo/features/plugins/enrichment/candidate_sheet.dart';
import 'package:golpo/features/plugins/enrichment/details_lookup_port.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo/widgets/adaptive_columns.dart';
import 'package:golpo/widgets/empty_state.dart';
import 'package:golpo_core/golpo_core.dart' hide BookProgress;
import 'package:material_ui/material_ui.dart';

/// Pattern of the folder route inside the Library branch.
const libraryFolderRoutePattern = 'folder/:id';

/// The route location of the folder [id].
String libraryFolderLocation(String id) =>
    '${AppRoutes.library}/folder/${Uri.encodeComponent(id)}';

/// Height of a compact row (a search result) at the default text scale: the
/// 52 point cover, the row's vertical padding and its divider, with a little
/// room to spare.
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
///
/// At the Library root the highlighted book comes first, whichever folder it
/// is in, and is not repeated in its usual place.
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
  // One controller for the shelf, so a rotation, a change of column count or
  // the start of selection keeps the scroll position.
  final _controller = ScrollController();
  Timer? _autoScroll;
  double _autoScrollSpeed = 0;
  late final _drag = ShelfDragController(
    visible: _visible,
    onFinger: _dragMoved,
    onStop: _dragEnded,
    onDrop: _dropped,
  );
  ShelfOrder _order = ShelfOrder(const []);

  @override
  void dispose() {
    _autoScroll?.cancel();
    _drag.dispose();
    _controller.dispose();
    super.dispose();
  }

  /// How near the top or bottom edge of the list a dragged tile scrolls it.
  static const _edge = 80.0;

  /// The shelf on screen, without what a bar covers at its foot.
  Rect? _visible() {
    final box = mounted ? context.findRenderObject() : null;
    if (box is! RenderBox || !box.hasSize) return null;
    final covered = MediaQuery.paddingOf(context).bottom;
    final at = box.localToGlobal(Offset.zero);
    return Rect.fromLTRB(
      at.dx - shelfTileBleed,
      at.dy,
      at.dx + box.size.width + shelfTileBleed,
      at.dy + box.size.height - covered,
    );
  }

  /// A lifted tile was let go over a gap or over another tile.
  void _dropped(LibraryItem item, ShelfHint hint) {
    if (!mounted) return;
    final target = hint.item;
    switch (hint.zone) {
      case ShelfZone.before || ShelfZone.after:
        final from = _order.movable.indexOf(item.id);
        if (from < 0) return;
        final to = _drag.targetOf(target, hint.zone, item);
        unawaited(moveOnShelf(context, ref, item, _order, from, to));
      case ShelfZone.group when target is LibraryFolder:
        unawaited(moveItemInto(context, ref, item, target));
      case ShelfZone.group:
        unawaited(
          groupItems(
            context,
            ref,
            dragged: item,
            target: target,
            parentId: widget.parentId,
          ),
        );
      case ShelfZone.refused:
        break;
    }
  }

  /// A tile is being dragged with the finger at [global]: near an edge the
  /// list scrolls that way, faster the nearer the edge.
  void _dragMoved(Offset global) {
    final view = _visible();
    if (view == null) return;
    final Rect(:top, :bottom) = view;
    if (global.dy < top + _edge) {
      _autoScrollSpeed = -(1 + (top + _edge - global.dy) / _edge * 12);
    } else if (global.dy > bottom - _edge) {
      _autoScrollSpeed = 1 + (global.dy - (bottom - _edge)) / _edge * 12;
    } else {
      _dragEnded();
      return;
    }
    _autoScroll ??= Timer.periodic(const Duration(milliseconds: 16), (_) {
      if (!_controller.hasClients || _autoScrollSpeed == 0) return;
      final p = _controller.position;
      final to = (p.pixels + _autoScrollSpeed).clamp(
        p.minScrollExtent,
        p.maxScrollExtent,
      );
      if (to != p.pixels) _controller.jumpTo(to);
      // Another tile is under the finger once the shelf has moved.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _drag.refresh();
      });
    });
  }

  void _dragEnded() {
    _autoScrollSpeed = 0;
    _autoScroll?.cancel();
    _autoScroll = null;
  }

  @override
  Widget build(BuildContext context) {
    final parentId = widget.parentId;
    final items = widget.items;
    final window = ref.watch(libraryWindowProvider(parentId));
    // Order can change only in manual order and with no status filter, when
    // the list is the folder's whole stored order.
    final unfiltered =
        (ref.watch(libraryFilterProvider).value ?? defaultLibraryFilter) ==
        LibraryStatusFilter.all;
    final manual =
        unfiltered &&
        (ref.watch(librarySortProvider).value ?? defaultLibrarySort) ==
            LibrarySort.manual;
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
    // In filter results and in selection mode it keeps its usual place.
    final first = parentId == null && unfiltered && !selection.active
        ? ref.watch(
            highlightedBookProvider.select(
              (h) => h == null
                  ? null
                  // The row of this level is the freshest; a book in a folder
                  // comes with the highlight.
                  : items.where((i) => i.id == h.id).firstOrNull ?? h.book,
            ),
          )
        : null;
    final order = ShelfOrder(ids, first: first?.id);
    final shown = first == null
        ? items
        : [
            first,
            for (final item in items)
              if (item.id != first.id) item,
          ];
    final before = first == null ? 0 : 1;
    final count = window < shown.length ? window : shown.length;
    // Not in filter results, which are not the whole level, and not in
    // selection mode, where a touch selects.
    final liftable = unfiltered && !selection.active;
    _order = order;
    _drag
      ..items = shown.sublist(0, count)
      ..complete = count == shown.length
      ..firstFixed = first != null
      ..reorderable = manual;

    bool nearEnd(ScrollMetrics m) => m.extentAfter < 600;
    void loadMore() {
      if (count < shown.length) {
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
          return ShelfDragScope(
            controller: _drag,
            child: AdaptiveColumnList(
              controller: _controller,
              key: parentId == null ? libraryListKey : libraryFolderListKey,
              itemCount: count,
              itemBuilder: (context, i) => LibraryRow(
                key: ValueKey(shown[i].id),
                item: shown[i],
                position: i < before
                    ? LibraryRowPosition.first(
                        order,
                        level: parentId,
                        liftable: liftable,
                        // Selecting it is for the folder it is in.
                        selectable: shown[i].parentId == parentId,
                      )
                    : LibraryRowPosition(
                        i - before,
                        order,
                        level: parentId,
                        liftable: liftable,
                        manual: manual,
                        handle: manual,
                      ),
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
                    ? (constraints.maxHeight -
                              MediaQuery.paddingOf(context).bottom) *
                          0.4
                    : null,
              ),
            Expanded(key: const ValueKey('library-list-slot'), child: list),
          ],
        ),
      ),
    );
  }
}

/// Where a row sits in its list, for the move and reorder actions.
class LibraryRowPosition {
  const LibraryRowPosition(
    this.index,
    this.order, {
    required this.level,
    required this.liftable,
    required this.manual,
    required this.handle,
  }) : isFirst = false,
       selectable = true;

  /// The highlighted book before all others: it has no place in the order to
  /// change, but it can be grouped.
  const LibraryRowPosition.first(
    this.order, {
    required this.level,
    required this.liftable,
    required this.selectable,
  }) : index = 0,
       manual = false,
       handle = false,
       isFirst = true;

  /// The place among the movable tiles of [order].
  final int index;

  /// The order of the level.
  final ShelfOrder order;

  /// The folder whose shelf this is; null is the root. The highlighted book may
  /// stand on it and be in another one.
  final String? level;

  /// Whether the tile can be lifted and dropped on another.
  final bool liftable;

  /// The list is in manual order, unfiltered, so its order can be changed.
  final bool manual;

  /// The row carries a drag handle.
  final bool handle;

  /// Whether this is the highlighted book standing first, out of its place.
  final bool isFirst;

  /// Whether the row can start selection mode.
  final bool selectable;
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
    final selectable = pos?.selectable ?? false;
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
            onMoveTo: () =>
                unawaited(showMoveSheet(context, ref, item, level: pos.level)),
            index: pos.manual ? pos.index : null,
            count: pos.order.movable.length,
            onStep: pos.manual
                ? (step) =>
                      unawaited(stepItem(context, ref, item, pos.order, step))
                : null,
            handle: pos.handle,
            hint: !pos.isFirst,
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
    final highlight = ref.watch(bookHighlightProvider(item.id));
    final liftable = pos?.liftable ?? false;
    // A tile of a shelf can be lifted and dropped on; a search hit cannot.
    Widget onShelf(Widget tile, Widget Function(double size) lifted) =>
        pos == null
        ? tile
        : ShelfTile(
            item: item,
            liftable: liftable,
            onHeld: onLongPress,
            lifted: lifted,
            highlighted: highlight != null,
            child: tile,
          );

    switch (item) {
      case final LibraryFolder folder:
        final summary =
            ref.watch(folderSummaryProvider(folder)).value ??
            FolderSummary.empty;
        final onTap =
            onToggle ?? () => context.push(libraryFolderLocation(folder.id));
        return onShelf(
          RowWithActions(
            compact: pos == null,
            liftable: liftable,
            title: folder.title,
            onEdit: () => unawaited(showEditItemScreen(context, folder)),
            onDelete: () => unawaited(confirmAndDelete(context, ref, folder)),
            organize: organize,
            onSelect: onSelect,
            selected: rowSelected,
            onToggleSelected: onToggle,
            child: pos == null
                ? CompactFolderRow(
                    customActions: customActions,
                    selected: rowSelected,
                    onLongPress: onLongPress,
                    title: folder.title,
                    bookCount: summary.bookCount,
                    playedFraction: summary.playedFraction,
                    onTap: onTap,
                  )
                : FolderRow(
                    customActions: customActions,
                    selected: rowSelected,
                    onLongPress: onLongPress,
                    title: folder.title,
                    bookCount: summary.bookCount,
                    playedFraction: summary.playedFraction,
                    coverBuilder: (size) =>
                        FolderCovers(folderId: folder.id, size: size),
                    onTap: onTap,
                  ),
          ),
          (size) => FolderCovers(folderId: folder.id, size: size),
        );
      case final LibraryBook book:
        final coverPath = book.coverPath;
        final imageBytes = coverPath == null
            ? null
            : ref.watch(coverBytesProvider(coverPath)).value;
        final availability = ref.watch(bookAvailabilityProvider(book.id)).value;
        final details =
            ref.watch(detailsActionsProvider(book.id)).value ??
            DetailsActions.none;
        final copies = ref.watch(
          undecidedCopiesProvider.select((v) => v.value?[book.id]),
        );
        final stored = ref.watch(bookRowProvider(book)).value;
        final isFinished = stored is BookFinished;
        // While it plays the player knows better than the last saved
        // position. Only this tile watches it.
        final live = highlight == BookHighlight.playing
            ? ref.watch(livePlaybackFractionProvider(book.id))
            : null;
        // One query for the whole shelf; a failed one shows no symbols.
        final hasText =
            ref.watch(
              booksWithTextProvider.select((v) => v.value?.contains(book.id)),
            ) ??
            false;
        final notice = copies == null
            ? null
            : CopiesText.rowNotice(copies.copies.length);
        final noticeSpoken = copies == null
            ? null
            : CopiesText.rowNoticeSpoken(copies.copies.length);
        final sourceLabel = ref.watch(sourceLabelProvider(book.sourceId));
        final progress = live != null && live > 0
            ? BookInProgress(live)
            : stored ?? const BookNotStarted();
        final onTap =
            onToggle ??
            () => unawaited(
              openBook(context, ref, book, resume: highlight != null),
            );
        return onShelf(
          RowWithActions(
            compact: pos == null,
            liftable: liftable,
            highlighted: highlight != null,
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
            onReset: () =>
                unawaited(confirmAndResetProgress(context, ref, book)),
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
            child: pos == null
                ? CompactBookRow(
                    customActions: customActions,
                    selected: rowSelected,
                    onLongPress: onLongPress,
                    title: book.title,
                    author: book.author,
                    notice: notice,
                    noticeSpoken: noticeSpoken,
                    sourceLabel: sourceLabel,
                    imageBytes: imageBytes,
                    progress: progress,
                    availability: availability,
                    highlight: highlight,
                    onTap: onTap,
                  )
                : BookRow(
                    customActions: customActions,
                    selected: rowSelected,
                    onLongPress: onLongPress,
                    title: book.title,
                    author: book.author,
                    notice: notice,
                    noticeSpoken: noticeSpoken,
                    sourceLabel: sourceLabel,
                    imageBytes: imageBytes,
                    progress: progress,
                    availability: availability,
                    highlight: highlight,
                    hasText: hasText,
                    onTap: onTap,
                  ),
          ),
          (size) => BookCover(
            title: book.title,
            imageBytes: imageBytes,
            size: size,
            radius: libraryTileRadius,
          ),
        );
    }
  }
}
