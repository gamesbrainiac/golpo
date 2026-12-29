import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/library_list.dart';

/// The scrollable of the library shelf (root or folder), if one is on screen.
Finder get libraryScrollable => find
    .descendant(
      of: find.byWidgetPredicate(
        (w) => w.key == libraryListKey || w.key == libraryFolderListKey,
      ),
      matching: find.byType(Scrollable),
    )
    .first;

/// Scrolls the library shelf until [finder] is built and on screen. The
/// shelf builds only the lines near the screen, and a tile is as high as a
/// cover is wide, so in a short window a tile further down is not there until
/// the shelf is scrolled to it.
Future<void> revealInLibrary(WidgetTester tester, Finder finder) async {
  // Where no shelf is on screen (another tab, a search) there is nothing to
  // scroll.
  if (find
      .byWidgetPredicate(
        (w) => w.key == libraryListKey || w.key == libraryFolderListKey,
      )
      .evaluate()
      .isEmpty) {
    return;
  }
  if (finder.evaluate().isEmpty) {
    // From the top, so a tile above the screen is found as well.
    tester.state<ScrollableState>(libraryScrollable).position.jumpTo(0);
    await tester.pump();
  }
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      200,
      scrollable: libraryScrollable,
      maxScrolls: 400,
    );
  }
  await tester.ensureVisible(finder.first);
  await tester.pump();
}
