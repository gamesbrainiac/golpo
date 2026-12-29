import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/book_launcher_provider.dart';
import 'package:golpo/features/library/import/import_widgets.dart';
import 'package:golpo/features/library/selection/selection_bar.dart';
import 'package:golpo/features/library/widgets/book_row.dart';
import 'package:golpo/features/library/widgets/compact_book_row.dart';
import 'package:golpo/features/library/widgets/compact_folder_row.dart';
import 'package:golpo/features/library/widgets/folder_row.dart';
import 'package:golpo/features/library/widgets/library_search_field.dart';
import 'package:golpo/features/library/widgets/library_sort_button.dart';

import 'library_harness.dart';
import 'shell_harness.dart';

/// The row of the book titled [title].
Finder bookRowFinder(String title) => find.byWidgetPredicate(
  (w) =>
      (w is BookRow && w.title == title) ||
      (w is CompactBookRow && w.title == title),
);

/// The row of the folder named [name].
Finder folderRowFinder(String name) => find.byWidgetPredicate(
  (w) =>
      (w is FolderRow && w.title == name) ||
      (w is CompactFolderRow && w.title == name),
);

/// Every book and folder row on screen.
Finder get anyLibraryRow => find.byWidgetPredicate(
  (w) =>
      w is BookRow ||
      w is FolderRow ||
      w is CompactBookRow ||
      w is CompactFolderRow,
);

/// Expects the rows on screen to lie inside the window, not overlap one
/// another, and no layout overflow to have been reported.
void expectRowsLaidOutCleanly(WidgetTester tester) {
  expect(tester.takeException(), isNull, reason: 'layout overflow');
  final window = tester.view.physicalSize;
  final rects = [
    for (final e in anyLibraryRow.evaluate())
      tester.getRect(find.byWidget(e.widget)),
  ];
  expect(rects, isNotEmpty);
  for (var i = 0; i < rects.length; i++) {
    expect(rects[i].left, greaterThanOrEqualTo(0));
    expect(rects[i].right, lessThanOrEqualTo(window.width + 0.01));
    for (var j = i + 1; j < rects.length; j++) {
      final overlap = rects[i].intersect(rects[j]);
      expect(
        overlap.width > 0.5 && overlap.height > 0.5,
        isFalse,
        reason: 'rows $i and $j overlap',
      );
    }
  }
}

/// Opens the app on the Library tab with the fake launcher as the player,
/// unless a step did already, and lets it settle.
Future<void> ensureLibraryWithFakeLauncher(WidgetTester tester) async {
  if (!golpoAppPumped) {
    await pumpGolpoApp(
      tester,
      overrides: [bookLauncherProvider.overrideWithValue(testLauncher)],
    );
  }
  await tester.pumpAndSettle();
}

/// Expects none of the Library tab's controls that change the library: add,
/// import, sort and search (which would need the database), the selection bar
/// and the empty state's import action.
void expectNoLibraryMutations() {
  expect(find.byType(ImportAddButton), findsNothing);
  expect(find.byType(LibrarySortButton), findsNothing);
  expect(find.byType(LibrarySearchButton), findsNothing);
  expect(find.byType(SelectionBar), findsNothing);
  expect(find.byType(BookRow), findsNothing);
  expect(find.text('Import audiobooks'), findsNothing);
}
