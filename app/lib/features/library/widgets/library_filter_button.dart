import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/widgets/library_search_results.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the control that opens the filter choices: the Library header's one
/// sort-and-filter menu (see `LibrarySortButton`).
const libraryFilterButtonKey = ValueKey('library-sort-button');

/// Key of the state shown when the filter matches no book.
const libraryFilterNoMatchesKey = ValueKey('library-filter-no-matches');

/// What each filter is called in the menu and in the announced label.
String libraryFilterLabel(LibraryStatusFilter filter) => switch (filter) {
  LibraryStatusFilter.all => 'All',
  LibraryStatusFilter.inProgress => 'In progress',
  LibraryStatusFilter.notStarted => 'Not started',
  LibraryStatusFilter.finished => 'Finished',
};

/// The message shown when an active status filter leaves nothing to list,
/// offering to clear the filter.
class LibraryFilterNoMatches extends ConsumerWidget {
  const LibraryFilterNoMatches({super.key = libraryFilterNoMatchesKey});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filter = ref.watch(libraryFilterProvider).value;
    final name = filter == null ? '' : ' "${libraryFilterLabel(filter)}"';
    return LibraryNoMatches(
      title: 'No books match',
      message: 'No books in this view match the filter$name.',
      actionLabel: 'Clear filter',
      onAction: () => ref
          .read(libraryFilterProvider.notifier)
          .choose(LibraryStatusFilter.all),
    );
  }
}

/// Whether a status filter other than "All" is chosen. Read only once the
/// library has data, so the screens do not open the database before the first
/// frame (`test/startup_test.dart`).
bool libraryFilterActive(WidgetRef ref) =>
    (ref.watch(libraryFilterProvider).value ?? defaultLibraryFilter) !=
    LibraryStatusFilter.all;
