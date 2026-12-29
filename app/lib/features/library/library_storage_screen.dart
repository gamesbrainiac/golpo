import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/library/delete_book.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo/shell/placeholder_screen.dart';
import 'package:golpo/widgets/covered_scroll.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Route name and path (relative to the Library branch) of the storage view.
const libraryStorageRouteName = 'libraryStorage';
const libraryStorageRoutePath = 'storage';

/// Key of the storage view's screen.
const libraryStorageScreenKey = ValueKey('library-storage-screen');

/// What the storage view shows: the library totals and the copied books,
/// largest first.
final class LibraryStorageView {
  const LibraryStorageView({required this.summary, required this.books});

  final StorageSummary summary;
  final List<BookStorage> books;
}

/// The storage view's figures, read through the core's [LibraryStorageUsage]
/// (offline, from stored sizes). Overridden in tests.
final libraryStorageViewProvider =
    FutureProvider.autoDispose<LibraryStorageView>((ref) async {
      final usage = LibraryStorageUsage(
        database: await ref.watch(libraryDatabaseProvider.future),
        fileSystem: ref.watch(libraryFileSystemProvider),
        resolver: await ref.watch(storageResolverProvider.future),
      );
      return LibraryStorageView(
        summary: await usage.summary(),
        books: await usage.listBooks(),
      );
    });

/// The library storage view ("Manage downloaded books" on the Downloads tab,
/// "Manage storage" on a failed download). Read-only: books are deleted from
/// the library list.
class LibraryStorageScreen extends ConsumerWidget {
  const LibraryStorageScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(libraryStorageViewProvider);
    return PlaceholderScreen(
      key: libraryStorageScreenKey,
      title: 'Storage used',
      leading: IconButton(
        tooltip: 'Back',
        onPressed: () =>
            context.canPop() ? context.pop() : context.go(AppRoutes.library),
        icon: const Icon(Icons.arrow_back),
      ),
      children: [
        Expanded(
          child: view.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, _) =>
                const Center(child: Text('Storage could not be read.')),
            data: (v) => _StorageBody(view: v),
          ),
        ),
      ],
    );
  }
}

class _StorageBody extends StatelessWidget {
  const _StorageBody({required this.view});

  final LibraryStorageView view;

  @override
  Widget build(BuildContext context) {
    final s = view.summary;
    final theme = Theme.of(context);
    return CoveredListView(
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            '${formatDownloadBytes(s.golpoBytes)} of books in Golpo storage',
            style: theme.textTheme.titleMedium,
          ),
        ),
        if (s.companionTextBytes > 0)
          Text(
            '${formatDownloadBytes(s.companionTextBytes)} of companion text',
            style: theme.textTheme.bodyMedium,
          ),
        if (s.linkedBookCount > 0)
          Text(
            '${s.linkedBookCount} linked '
            '${s.linkedBookCount == 1 ? 'book is' : 'books are'} in your '
            'files and not counted here.',
            style: theme.textTheme.bodyMedium,
          ),
        if (view.books.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 16),
            child: Text('No books are stored in Golpo.'),
          ),
        for (final b in view.books)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    b.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 12),
                Text(formatDownloadBytes(b.ownedBytes)),
              ],
            ),
          ),
      ],
    );
  }
}
