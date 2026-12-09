import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/library_data.dart';
import 'package:golpo/features/library/library_list.dart';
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
class LibraryScreen extends ConsumerWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final level = ref.watch(libraryLevelProvider(null));
    return PlaceholderScreen(
      title: 'Library',
      children: [
        Expanded(
          child: level.when(
            loading: () => const LibraryLoading(),
            error: (_, _) => const LibraryError(),
            data: (data) => data.items.isEmpty
                ? EmptyState(
                    key: libraryEmptyStateKey,
                    icon: Icons.library_books,
                    title: 'Your library is empty',
                    message:
                        'Add audiobooks from your device to start listening.',
                    actionLabel: 'Import audiobooks',
                    // Importing arrives with the import UI tasks; no action yet.
                    onAction: () {},
                  )
                : LibraryItemsList(parentId: null, items: data.items),
          ),
        ),
      ],
    );
  }
}
