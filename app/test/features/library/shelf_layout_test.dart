// The library shelf (LIB-323): tiles as high as their content needs, one
// height per line of columns, a cover as wide as its tile, only the tiles
// near the screen built, the scroll position kept when the columns change,
// and the continue card scrolling away with the books. Drawn with the app's
// real fonts.
@Timeout(Duration(seconds: 60))
library;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/book_cover.dart';
import 'package:golpo/features/library/widgets/book_row.dart';
import 'package:golpo/features/library/widgets/continue_card.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/library_checks.dart';
import '../../support/library_harness.dart';
import '../../support/library_reveal.dart';
import '../../support/real_font_harness.dart';
import '../../support/shell_harness.dart';

const _long = 'Around the World in Eighty Days';

Future<void> _open(
  WidgetTester tester,
  Size size,
  double scale, {
  LibrarySort sort = LibrarySort.title,
}) async {
  useRealFontWindow(tester, size, scale, Brightness.dark);
  await LibrarySortPreference(DriftSettingsStore(testLibrary.db)).write(sort);
  await pumpGolpoApp(tester, location: '/library');
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(useRealFonts);

  for (final (name, size) in realFontWindows) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        'a long title is whole and nothing overflows: $name, $scale',
        (tester) async {
          await testLibrary.addBook(_long, author: 'Jules Verne', percent: 62);
          await testLibrary.addBook('Dune', author: 'Frank Herbert');
          await _open(tester, size, scale);
          expect(tester.takeException(), isNull);
          await revealInLibrary(tester, find.text(_long));
          expect(
            tester
                .renderObject<RenderParagraph>(find.text(_long))
                .didExceedMaxLines,
            isFalse,
          );
          // The cover is as wide as the tile (and square).
          final tile = tester.getSize(bookRowFinder(_long));
          final cover = tester.getSize(
            find.descendant(
              of: bookRowFinder(_long),
              matching: find.byType(BookCover),
            ),
          );
          expect(cover.width, tile.width);
          expect(cover.height, cover.width);
        },
      );
    }
  }

  testWidgets('a line of short titles is lower than a line with a long one', (
    tester,
  ) async {
    for (final t in ['Aa', 'Ab', 'Ac', 'Ad', 'Ae']) {
      await testLibrary.addBook(t, author: 'X');
    }
    await testLibrary.addBook(_long, author: 'Jules Verne');
    for (final t in ['Zy', 'Zz']) {
      await testLibrary.addBook(t, author: 'X');
    }
    await _open(tester, const Size(1280, 800), 1.0);
    // Five columns: the first line is the short titles.
    final first = tester.getRect(bookRowFinder('Aa'));
    for (final t in ['Ab', 'Ac', 'Ad', 'Ae']) {
      expect(tester.getRect(bookRowFinder(t)).top, first.top);
    }
    final second = tester.getRect(bookRowFinder(_long));
    expect(second.top, greaterThan(first.bottom));
    expect(tester.getRect(bookRowFinder('Zy')).top, second.top);
    // The tile with the long title has more text than a short one.
    final shortTitle = tester.getSize(find.text('Aa'));
    final longTitle = tester.getSize(find.text(_long));
    expect(longTitle.height, greaterThan(shortTitle.height));
  });

  testWidgets('2,000 books build only the tiles near the screen', (
    tester,
  ) async {
    await testLibrary.addBooks(2000);
    await _open(tester, const Size(1280, 800), 1.0);
    expect(find.byType(BookRow).evaluate().length, lessThan(40));
    expect(tester.takeException(), isNull);
  }, timeout: const Timeout(Duration(minutes: 3)));

  testWidgets('the scroll position stays when the columns change', (
    tester,
  ) async {
    await testLibrary.addBooks(60);
    await _open(tester, const Size(800, 1280), 1.0);
    final scrollable = tester.state<ScrollableState>(libraryScrollable);
    scrollable.position.jumpTo(900);
    await tester.pump();
    useRealFontWindow(tester, const Size(1280, 800), 1.0, Brightness.dark);
    await tester.pumpAndSettle();
    final after = tester.state<ScrollableState>(libraryScrollable);
    expect(after.position.pixels, 900);
  });

  testWidgets('the continue card is the first thing in the scroll view', (
    tester,
  ) async {
    useRealFontWindow(tester, const Size(390, 844), 1.0, Brightness.dark);
    await testLibrary.addBook('Treasure Island', percent: 54);
    await testLibrary.markPlayed('Treasure Island');
    await testLibrary.addBooks(30);
    await pumpGolpoApp(tester, location: '/library');
    expect(find.byKey(continueCardKey), findsOneWidget);
    // On a phone the cover is 104 points and a progress bar shows.
    expect(
      tester.getSize(
        find.descendant(
          of: find.byKey(continueCardKey),
          matching: find.byType(BookCover),
        ),
      ),
      const Size(104, 104),
    );
    // The first book tile is under the card, and both scroll away together.
    final tileTop = tester.getTopLeft(bookRowFinder('Book 1')).dy;
    expect(
      tileTop,
      greaterThan(tester.getRect(find.byKey(continueCardKey)).bottom),
    );
    await tester.drag(libraryScrollable, const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(find.byKey(continueCardKey), findsNothing);
  });
}
