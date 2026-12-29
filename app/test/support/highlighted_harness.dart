import 'package:flutter/foundation.dart' show Key;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/book_row.dart';
import 'package:golpo/features/library/widgets/compact_book_row.dart';
import 'package:golpo/features/library/widgets/compact_folder_row.dart';
import 'package:golpo/features/library/widgets/folder_row.dart';
import 'package:golpo/features/library/widgets/row_actions.dart';

import 'library_checks.dart';
import 'library_harness.dart';

/// The highlighted tile (or search result) of the library.
Finder get highlightedTile => find.byWidgetPredicate(
  (w) =>
      (w is BookRow && w.highlight != null) ||
      (w is CompactBookRow && w.highlight != null),
);

/// [matching] inside the highlighted tile.
Finder inHighlightedTile(Finder matching) =>
    find.descendant(of: highlightedTile, matching: matching);

/// The titles of the books and folders on screen, in reading order.
List<String> shownTitles(WidgetTester tester) {
  final tiles = [
    for (final e in anyLibraryRow.evaluate())
      (
        title: switch (e.widget) {
          BookRow(:final title) => title,
          FolderRow(:final title) => title,
          CompactBookRow(:final title) => title,
          CompactFolderRow(:final title) => title,
          _ => '',
        },
        at: tester.getTopLeft(find.byWidget(e.widget)),
      ),
  ];
  tiles.sort((a, b) {
    final line = a.at.dy.compareTo(b.at.dy);
    return line != 0 ? line : a.at.dx.compareTo(b.at.dx);
  });
  return [for (final t in tiles) t.title];
}

/// The titles of the highlighted books on screen.
List<String> highlightedTitles() => [
  for (final e in highlightedTile.evaluate())
    switch (e.widget) {
      BookRow(:final title) => title,
      CompactBookRow(:final title) => title,
      _ => '',
    },
];

/// Adds the comma-separated [names] (a folder ends in a slash) in this order
/// and marks the book [played] as played last.
Future<void> seedShelf(String names, String played, {String? parentId}) async {
  for (final name in names.split(', ')) {
    if (name.endsWith('/')) {
      await testLibrary.addFolder(name.substring(0, name.length - 1));
    } else {
      await testLibrary.addBook(name, parentId: parentId, percent: 20);
    }
  }
  await testLibrary.markPlayed(played);
}

/// The control with [title]'s tile found by [key], such as its drag handle.
Finder tileControl(String title, Key key) => find.descendant(
  of: find.ancestor(
    of: bookRowFinder(title),
    matching: find.byType(RowWithActions),
  ),
  matching: find.byKey(key),
);

/// Drags the tile [from] by its handle onto the tile [to].
Future<void> dragTileOnto(WidgetTester tester, String from, String to) async {
  final start = tester.getCenter(tileControl(from, rowDragHandleKey));
  final end = tester.getCenter(bookRowFinder(to));
  final gesture = await tester.startGesture(start);
  await tester.pump(const Duration(milliseconds: 100));
  for (var i = 1; i <= 8; i++) {
    await gesture.moveTo(Offset.lerp(start, end, i / 8)!);
    await tester.pump(const Duration(milliseconds: 50));
  }
  await gesture.up();
  await tester.pumpAndSettle();
}
