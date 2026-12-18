import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/library_data.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo_core/golpo_core.dart' hide BookProgress;

// Search state of the Library screens. The query is separate from the level
// and the sort, so clearing it shows the level the user was on, in the sort
// they had chosen, untouched.

/// What the user typed into the search field of the level [parentId] (the
/// root when null). Empty means "not searching". Dropped with the screen.
final librarySearchQueryProvider = NotifierProvider.autoDispose
    .family<LibrarySearchQuery, String, String?>(LibrarySearchQuery.new);

class LibrarySearchQuery extends Notifier<String> {
  LibrarySearchQuery(this.parentId);

  final String? parentId;

  @override
  String build() => '';

  void set(String value) => state = value;

  void clear() => state = '';
}

/// Whether the search field of the level [parentId] is open. It is closed
/// until the user taps the search button in the header, so it takes no room
/// from the list (or from large text and landscape layouts) otherwise.
final librarySearchOpenProvider = NotifierProvider.autoDispose
    .family<LibrarySearchOpen, bool, String?>(LibrarySearchOpen.new);

class LibrarySearchOpen extends Notifier<bool> {
  LibrarySearchOpen(this.parentId);

  final String? parentId;

  @override
  bool build() => false;

  void open() => state = true;

  /// Closes the field and drops the query, so the level shows again.
  void close() {
    ref.read(librarySearchQueryProvider(parentId).notifier).clear();
    state = false;
  }
}

/// How many results are in the window; reset whenever the query changes.
final librarySearchWindowProvider = NotifierProvider.autoDispose
    .family<LibrarySearchWindow, int, String?>(LibrarySearchWindow.new);

class LibrarySearchWindow extends Notifier<int> {
  LibrarySearchWindow(this.parentId);

  final String? parentId;

  @override
  int build() {
    ref.watch(librarySearchQueryProvider(parentId));
    return libraryPageSize;
  }

  void loadMore() => state += libraryPageSize;
}

/// The search hits for the query of [parentId]'s screen: one window of a
/// paged database query that updates live. Asking for one more row than the
/// window shows tells the list whether another page exists.
final librarySearchResultsProvider = StreamProvider.autoDispose
    .family<List<LibrarySearchHit>, String?>((ref, parentId) async* {
      final repo = await ref.watch(libraryRepositoryProvider.future);
      final query = ref.watch(librarySearchQueryProvider(parentId));
      final window = ref.watch(librarySearchWindowProvider(parentId));
      yield* repo.watchSearch(query, limit: window + 1);
    });
