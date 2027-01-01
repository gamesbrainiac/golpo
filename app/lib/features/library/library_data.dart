import 'dart:async';

import 'package:flutter/foundation.dart' show immutable, listEquals, setEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/widgets/book_row.dart';
import 'package:golpo/features/plugins/providers/plugin_providers.dart';
import 'package:golpo_core/golpo_core.dart' hide BookProgress;

// What the Library list shows and where it comes from: the children of one
// folder (live), the window of them that is built (paged), and the data of
// each visible row (progress, cover, folder summary).

/// How many children are shown at first, and added each time the list is
/// scrolled near its end.
///
/// The repository returns a level's children as lightweight models in one
/// query that updates live; the window keeps the number of rows built, and of
/// per-row lookups (progress, cover, folder summary) made, proportional to
/// what was scrolled to rather than to the size of the library. Database-side
/// paging arrives with sort and filter (task 3.5).
const libraryPageSize = 50;

/// The children of one folder and, for a folder, where it sits.
@immutable
class LibraryLevel {
  const LibraryLevel({
    required this.items,
    this.path = const [],
    this.missing = false,
  });

  /// The children in display order.
  final List<LibraryItem> items;

  /// The folders from the top down to this one (empty at the root).
  final List<LibraryFolder> path;

  /// True when the folder id does not exist (any more) or is not a folder.
  final bool missing;

  // The queries run again for every saved position while a book plays; equal
  // levels let the provider drop those, so the shelf is not built again.
  @override
  bool operator ==(Object other) =>
      other is LibraryLevel &&
      missing == other.missing &&
      listEquals(items, other.items) &&
      listEquals(path, other.path);

  @override
  int get hashCode =>
      Object.hash(missing, Object.hashAll(items), Object.hashAll(path));

  /// The title bar text of a folder: its names joined with " / ".
  String get pathTitle => path.map((f) => f.title).join(' / ');
}

/// The children of [parentId] (the root when null) in the chosen sort, live.
///
/// For a folder it also resolves the path, and reports [LibraryLevel.missing]
/// when the folder was deleted, so the screen can leave a not-found state.
final libraryLevelProvider = StreamProvider.autoDispose
    .family<LibraryLevel, String?>((ref, parentId) async* {
      final repo = await ref.watch(libraryRepositoryProvider.future);
      final sort = await ref.watch(librarySortProvider.future);
      final filter = await ref.watch(libraryFilterProvider.future);
      await for (final items in repo.watchChildrenSorted(
        parentId,
        sort,
        filter: filter,
      )) {
        if (parentId == null) {
          yield LibraryLevel(items: items);
          continue;
        }
        final path = await _folderPath(repo, parentId);
        yield path == null
            ? const LibraryLevel(items: [], missing: true)
            : LibraryLevel(items: items, path: path);
      }
    });

/// The folders from the top down to [folderId], or null when [folderId] is
/// missing or is a book.
Future<List<LibraryFolder>?> _folderPath(
  LibraryRepository repo,
  String folderId,
) async {
  final path = <LibraryFolder>[];
  String? id = folderId;
  while (id != null) {
    final item = await repo.getItem(id);
    if (item is! LibraryFolder || path.length > 1000) return null;
    path.insert(0, item);
    id = item.parentId;
  }
  return path;
}

/// How many children of [parentId] are in the window; see [libraryPageSize].
final libraryWindowProvider = NotifierProvider.autoDispose
    .family<LibraryWindow, int, String?>(LibraryWindow.new);

class LibraryWindow extends Notifier<int> {
  LibraryWindow(this.parentId);

  final String? parentId;

  @override
  int build() => libraryPageSize;

  /// Adds one page.
  void loadMore() => state += libraryPageSize;
}

/// What a row shows for a book whose source is a plugin that is no longer
/// installed (its id is never shown).
const removedSourceLabel = 'plugin';

/// The one place that turns a book's stored source id into the label a row
/// shows. Books imported from the device have no source and show "local";
/// a plugin's book shows the plugin's display name ([pluginName]), or
/// [removedSourceLabel] when the plugin is gone; never the raw id.
String sourceLabelFor(String? sourceId, {String? pluginName}) {
  final id = sourceId?.trim();
  if (id == null || id.isEmpty || id == 'local') return 'local';
  final name = pluginName?.trim();
  return (name == null || name.isEmpty) ? removedSourceLabel : name;
}

/// The label of [sourceId]'s row, live: the plugin's display name from the
/// installed list. Nothing is watched for a local book.
final sourceLabelProvider = Provider.autoDispose.family<String, String?>((
  ref,
  sourceId,
) {
  final id = sourceId?.trim();
  if (id == null || id.isEmpty || id == 'local') return 'local';
  final installed = ref.watch(installedPluginsProvider).value;
  final name = installed?.where((p) => p.pluginId == id).firstOrNull?.name;
  // Until the list is known the label is the neutral word, not the id.
  return sourceLabelFor(id, pluginName: name);
});

/// Progress of [book] as the row shows it, live.
final bookRowProvider = StreamProvider.autoDispose
    .family<BookProgress, LibraryBook>((ref, book) async* {
      // A tile that scrolled away before this started is gone with its ref.
      if (!ref.mounted) return;
      final repo = await ref.watch(libraryRepositoryProvider.future);
      // A row scrolled away while this waits has disposed the provider.
      if (!ref.mounted) return;
      final store = await ref.watch(progressStoreProvider.future);
      final durationMs = (await repo.getBook(book.id))?.files
          .fold<int>(0, (sum, f) => sum + f.durationMs);
      await for (final stored in store.watchProgress(book.id)) {
        yield _progressOf(
          finished: stored?.finished ?? false,
          fraction: stored?.fraction(durationMs ?? 0) ?? 0,
        );
      }
    });

BookProgress _progressOf({required bool finished, required double fraction}) {
  if (finished) return const BookFinished();
  return fraction > 0 ? BookInProgress(fraction) : const BookNotStarted();
}

/// The ids of the books that have a linked companion text, in one live query
/// for the whole shelf. A text still being converted or downloaded has no row
/// yet, so its book is not in the set. Linking, unlinking and deleting a book
/// (which unlinks through the foreign key) change it. An error leaves the
/// shelf without symbols; the cards read `.value ?? {}`.
final booksWithTextProvider = StreamProvider.autoDispose<Set<String>>((
  ref,
) async* {
  if (!ref.mounted) return;
  final db = await ref.watch(libraryDatabaseProvider.future);
  if (!ref.mounted) return;
  final query = db.customSelect(
    'SELECT book_id FROM companion_texts WHERE book_id IS NOT NULL',
    readsFrom: {db.companionTexts, db.items},
  );
  Set<String>? shown;
  await for (final rows in query.watch()) {
    final ids = {for (final row in rows) row.read<String>('book_id')};
    // Every write of any text or item runs the query again.
    if (shown == null || !setEquals(shown, ids)) yield shown = ids;
  }
});

/// How many of its children a folder tile shows.
const folderCoverCount = 4;

/// The first children of the folder with an id, in the order the shelf inside
/// it has, live. One short query per folder tile on screen.
final folderCoversProvider = StreamProvider.autoDispose
    .family<List<LibraryItem>, String>((ref, folderId) async* {
      if (!ref.mounted) return;
      final repo = await ref.watch(libraryRepositoryProvider.future);
      // A tile that scrolled away while this loaded is gone with its ref.
      if (!ref.mounted) return;
      final sort = await ref.watch(librarySortProvider.future);
      if (!ref.mounted) return;
      List<LibraryItem>? shown;
      await for (final first in repo.watchChildrenSorted(
        folderId,
        sort,
        limit: folderCoverCount,
      )) {
        // Every saved position runs the query again.
        if (!listEquals(first, shown)) yield shown = first;
      }
    });

/// What a folder row shows: the books anywhere inside it and the share of
/// them that has been played.
class FolderSummary {
  const FolderSummary({required this.bookCount, required this.playedFraction});

  static const empty = FolderSummary(bookCount: 0, playedFraction: 0);

  final int bookCount;

  /// The mean progress of the books: a finished book counts as 1.
  final double playedFraction;
}

/// The summary of [folder], recomputed when its direct children change.
final folderSummaryProvider = StreamProvider.autoDispose
    .family<FolderSummary, LibraryFolder>((ref, folder) async* {
      if (!ref.mounted) return;
      final repo = await ref.watch(libraryRepositoryProvider.future);
      // A tile that scrolled away while this loaded is gone with its ref.
      if (!ref.mounted) return;
      final store = await ref.watch(progressStoreProvider.future);
      if (!ref.mounted) return;
      await for (final _ in repo.watchChildren(folder.id)) {
        yield await _summarise(repo, store, folder.id);
      }
    });

Future<FolderSummary> _summarise(
  LibraryRepository repo,
  ProgressStore store,
  String folderId,
) async {
  var books = 0;
  var played = 0.0;
  final pending = <String>[folderId];
  while (pending.isNotEmpty) {
    for (final child in await repo.listChildren(pending.removeLast())) {
      switch (child) {
        case LibraryFolder():
          pending.add(child.id);
        case LibraryBook():
          books++;
          final stored = await store.getProgress(child.id);
          if (stored == null) break;
          if (stored.finished) {
            played += 1;
          } else if (stored.positionMs > 0) {
            final details = await repo.getBook(child.id);
            final total =
                details?.files.fold<int>(0, (s, f) => s + f.durationMs) ?? 0;
            played += stored.fraction(total);
          }
      }
    }
  }
  return FolderSummary(
    bookCount: books,
    playedFraction: books == 0 ? 0 : played / books,
  );
}
