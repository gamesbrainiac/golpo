import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/library/delete_flow.dart';
import 'package:golpo/features/library/edit/edit_item_screen.dart';
import 'package:golpo/features/library/library_availability_providers.dart';
import 'package:golpo/features/library/library_data.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/open_book.dart';
import 'package:golpo/features/library/progress_actions.dart';
import 'package:golpo/features/library/relocate_flow.dart';
import 'package:golpo/features/library/widgets/book_row.dart';
import 'package:golpo/features/library/widgets/folder_row.dart';
import 'package:golpo/features/library/widgets/row_actions.dart';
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
/// Seam for task 1.8 (read-only recovery mode): that task replaces this view
/// for the failures it can recover from.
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
class LibraryItemsList extends ConsumerWidget {
  const LibraryItemsList({
    super.key,
    required this.parentId,
    required this.items,
  });

  final String? parentId;
  final List<LibraryItem> items;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final window = ref.watch(libraryWindowProvider(parentId));
    final count = window < items.length ? window : items.length;

    bool nearEnd(ScrollMetrics m) => m.extentAfter < 600;
    void loadMore() {
      if (count < items.length) {
        ref.read(libraryWindowProvider(parentId).notifier).loadMore();
      }
    }

    return NotificationListener<Notification>(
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
      child: AdaptiveColumnList(
        key: parentId == null ? libraryListKey : libraryFolderListKey,
        itemCount: count,
        rowHeight: libraryRowHeight,
        itemBuilder: (context, i) =>
            LibraryRow(key: ValueKey(items[i].id), item: items[i]),
      ),
    );
  }
}

/// One row: a [BookRow] or a [FolderRow] filled from its providers.
class LibraryRow extends ConsumerWidget {
  const LibraryRow({super.key, required this.item});

  final LibraryItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    switch (item) {
      case final LibraryFolder folder:
        final summary =
            ref.watch(folderSummaryProvider(folder)).value ??
            FolderSummary.empty;
        return RowWithActions(
          title: folder.title,
          onEdit: () => unawaited(showEditItemScreen(context, folder)),
          onDelete: () => unawaited(confirmAndDelete(context, ref, folder)),
          child: FolderRow(
            title: folder.title,
            bookCount: summary.bookCount,
            playedFraction: summary.playedFraction,
            onTap: () => context.push(libraryFolderLocation(folder.id)),
          ),
        );
      case final LibraryBook book:
        final coverPath = book.coverPath;
        final availability = ref.watch(bookAvailabilityProvider(book.id)).value;
        final details =
            ref.watch(detailsActionsProvider(book.id)).value ??
            DetailsActions.none;
        final isFinished =
            ref.watch(bookRowProvider(book)).value is BookFinished;
        return RowWithActions(
          title: book.title,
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
          child: BookRow(
            title: book.title,
            author: book.author,
            sourceLabel: sourceLabelFor(book.sourceId),
            imageBytes: coverPath == null
                ? null
                : ref.watch(coverBytesProvider(coverPath)).value,
            progress:
                ref.watch(bookRowProvider(book)).value ??
                const BookNotStarted(),
            availability: availability,
            onTap: () => unawaited(openBook(context, ref, book)),
          ),
        );
    }
  }
}
