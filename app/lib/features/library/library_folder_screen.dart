import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/library/import/import_widgets.dart';
import 'package:golpo/features/library/library_data.dart';
import 'package:golpo/features/library/library_list.dart';
import 'package:golpo/features/library/library_search.dart';
import 'package:golpo/features/library/recovery/library_open_problem.dart';
import 'package:golpo/features/library/widgets/library_filter_button.dart';
import 'package:golpo/features/library/widgets/library_search_field.dart';
import 'package:golpo/features/library/widgets/library_search_results.dart';
import 'package:golpo/features/library/widgets/library_sort_button.dart';
import 'package:golpo/features/plugins/enrichment/details_search_sheet.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo/shell/placeholder_screen.dart';
import 'package:golpo/widgets/empty_state.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the empty state of a folder with no children.
const folderEmptyStateKey = ValueKey('folder-empty-state');

/// Key of the state shown when the folder does not exist (any more).
const folderNotFoundKey = ValueKey('folder-not-found');

/// Key of the back control of a folder screen.
const libraryBackKey = ValueKey('library-back');

/// A folder of the library, pushed inside the Library branch.
///
/// The title bar shows the path from the top ("Sci-fi / Classics"), the back
/// control returns one level and the parent list keeps its scroll position
/// because it stays in the branch's stack. A folder that does not exist (it
/// was deleted, or the id is wrong) shows a not-found state that returns to
/// the library.
class LibraryFolderScreen extends ConsumerStatefulWidget {
  const LibraryFolderScreen({super.key, required this.folderId});

  final String folderId;

  @override
  ConsumerState<LibraryFolderScreen> createState() =>
      _LibraryFolderScreenState();
}

class _LibraryFolderScreenState extends ConsumerState<LibraryFolderScreen> {
  final _addFocus = FocusNode(debugLabel: 'folder add button');

  @override
  void dispose() {
    _addFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final folderId = widget.folderId;
    final problem = libraryOpenProblemOf(
      ref.watch(libraryLevelProvider(folderId)).error,
    );
    if (problem != null) {
      return PlaceholderScreen(
        title: 'Folder',
        leading: IconButton(
          key: libraryBackKey,
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back),
          onPressed: () => _back(context),
        ),
        children: [Expanded(child: LibraryOpenProblemView(outcome: problem))],
      );
    }
    final level = ref.watch(libraryLevelProvider(folderId));
    final data = level.value;
    final searchOpen = ref.watch(librarySearchOpenProvider(folderId));
    final searching =
        searchOpen &&
        ref.watch(librarySearchQueryProvider(folderId)).isNotEmpty;
    final missing = data?.missing ?? false;
    return ImportFeedbackListener(
      child: PlaceholderScreen(
        titleGap: libraryAddButtonGap,
        titleMaxLines: 2,
        title: missing ? 'Folder' : (data?.pathTitle ?? 'Folder'),
        leading: IconButton(
          key: libraryBackKey,
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back),
          onPressed: () => _back(context),
        ),
        trailing: missing
            ? null
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  LibrarySearchButton(parentId: folderId),
                  LibrarySortButton(parentId: folderId),
                  ImportAddButton(parentId: folderId, focusNode: _addFocus),
                ],
              ),
        children: [
          const ImportProgressStrip(),
          const DetailsSearchStrip(),
          if (!missing && searchOpen) LibrarySearchField(parentId: folderId),
          Expanded(
            child: searching && !missing
                ? LibrarySearchResults(parentId: folderId)
                : level.when(
                    skipLoadingOnReload: true,
                    loading: () => const LibraryLoading(),
                    error: (_, _) => LibraryError(parentId: folderId),
                    data: (data) {
                      if (data.missing) {
                        return EmptyState(
                          key: folderNotFoundKey,
                          icon: Icons.folder_off_outlined,
                          title: 'Folder not found',
                          message: 'This folder no longer exists.',
                          actionLabel: 'Back to library',
                          onAction: () => context.go(AppRoutes.library),
                        );
                      }
                      if (data.items.isEmpty && libraryFilterActive(ref)) {
                        return const LibraryFilterNoMatches();
                      }
                      if (data.items.isEmpty) {
                        return EmptyState(
                          key: folderEmptyStateKey,
                          icon: Icons.folder_open,
                          title: 'This folder is empty',
                          message: 'Import books here or move them into this folder.',
                          actionLabel: 'Import audiobooks',
                          onAction: () => startImport(
                            context,
                            ref,
                            parentId: folderId,
                            returnFocusTo: _addFocus,
                          ),
                        );
                      }
                      return LibraryItemsList(
                        parentId: folderId,
                        items: data.items,
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  void _back(BuildContext context) {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.library);
    }
  }
}
