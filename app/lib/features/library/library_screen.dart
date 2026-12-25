import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/continue_listening.dart';
import 'package:golpo/features/library/delete_book.dart';
import 'package:golpo/features/library/import/import_widgets.dart';
import 'package:golpo/features/library/import/library_importer.dart';
import 'package:golpo/features/library/library_availability_providers.dart';
import 'package:golpo/features/library/library_data.dart';
import 'package:golpo/features/library/library_list.dart';
import 'package:golpo/features/library/library_search.dart';
import 'package:golpo/features/library/recovery/library_open_problem.dart';
import 'package:golpo/features/library/widgets/library_filter_button.dart';
import 'package:golpo/features/library/widgets/library_search_field.dart';
import 'package:golpo/features/library/widgets/library_search_results.dart';
import 'package:golpo/features/library/widgets/library_sort_button.dart';
import 'package:golpo/shell/placeholder_screen.dart';
import 'package:golpo/widgets/empty_state.dart';
import 'package:material_ui/material_ui.dart';

export 'package:golpo/features/library/library_list.dart'
    show libraryFolderListKey, libraryListKey;

/// Key of the empty state shown when the library has no books.
const libraryEmptyStateKey = ValueKey('library-empty-state');

/// The Library tab: the books and folders at the root of the library.
///
/// The library database opens after the first frame, so the screen starts in
/// a loading state, then shows the rows, the empty state or an error with a
/// retry.
class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  final _addFocus = FocusNode(debugLabel: 'library add button');

  @override
  void initState() {
    super.initState();
    // Leftovers of a crashed import are removed once, after the first frame
    // (it must not add work before it).
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.listenManual(staleImportCleanupProvider, (_, _) {});
      ref.listenManual(deleteLeftoverSweepProvider, (_, _) {});
      // The missing-file scan runs in the background; the list never waits.
      ref.listenManual(libraryAvailabilityScanProvider, (_, _) {});
    });
  }

  @override
  void dispose() {
    _addFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final problem = ref.watch(libraryOpenProblemProvider);
    if (problem != null) {
      // A library that did not open: no add, search or sort controls.
      return PlaceholderScreen(
        title: 'Library',
        children: [Expanded(child: LibraryOpenProblemView(outcome: problem))],
      );
    }
    final level = ref.watch(libraryLevelProvider(null));
    final searchOpen = ref.watch(librarySearchOpenProvider(null));
    final searching =
        searchOpen && ref.watch(librarySearchQueryProvider(null)).isNotEmpty;
    return ImportFeedbackListener(
      child: PlaceholderScreen(
        title: 'Library',
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const LibrarySearchButton(),
            const LibrarySortButton(),
            ImportAddButton(focusNode: _addFocus),
          ],
        ),
        children: [
          const ImportProgressStrip(),
          const ContinueListening(),
          if (searchOpen) const LibrarySearchField(),
          Expanded(
            child: searching
                ? const LibrarySearchResults(parentId: null)
                : level.when(
                    skipLoadingOnReload: true,
                    loading: () => const LibraryLoading(),
                    error: (_, _) => const LibraryError(),
                    data: (data) =>
                        data.items.isEmpty && libraryFilterActive(ref)
                        ? const LibraryFilterNoMatches()
                        : data.items.isEmpty
                        ? EmptyState(
                            key: libraryEmptyStateKey,
                            icon: Icons.library_books,
                            title: 'Your library is empty',
                            message: 'Add audiobooks from your device to start listening.',
                            actionLabel: 'Import audiobooks',
                            onAction: () => startImport(
                              context,
                              ref,
                              returnFocusTo: _addFocus,
                            ),
                          )
                        : LibraryItemsList(parentId: null, items: data.items),
                  ),
          ),
        ],
      ),
    );
  }
}
