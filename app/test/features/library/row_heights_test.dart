// Library rows are as high as their content needs, lines of columns share one
// height, and a long library builds only the rows near the screen (LIB-323).
// Drawn with the app's real fonts.
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/book_row.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/library_checks.dart';
import '../../support/library_harness.dart';
import '../../support/real_font_harness.dart';
import '../../support/shell_harness.dart';

const _long = 'Around the World in Eighty Days and Other Travel Stories';

Future<void> _open(WidgetTester tester, Size size, double scale) async {
  useRealFontWindow(tester, size, scale, Brightness.dark);
  await LibrarySortPreference(DriftSettingsStore(testLibrary.db))
      .write(LibrarySort.title);
  await pumpGolpoApp(tester, location: '/library');
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(useRealFonts);

  for (final (name, size) in realFontWindows) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('long titles are whole, no overflow: $name, $scale', (
        tester,
      ) async {
        await testLibrary.addBook(_long, author: 'Jules Verne', percent: 62);
        await testLibrary.addBook('Dune', author: 'Frank Herbert');
        await _open(tester, size, scale);
        expect(tester.takeException(), isNull);
        final finder = find.text(_long);
        expect(finder, findsOneWidget);
        expect(
          tester.renderObject<RenderParagraph>(finder).didExceedMaxLines,
          isFalse,
        );
        // At default size the cover is 80.
        if (scale == 1.0) {
          final cover = find.descendant(
            of: bookRowFinder(_long),
            matching: find.byKey(const ValueKey('book-cover-fallback')),
          );
          expect(tester.getSize(cover).width, libraryRowCoverSize);
        }
      });
    }
  }

  testWidgets('a line of short titles is lower than a line with a long one', (
    tester,
  ) async {
    await testLibrary.addBook('Aa', author: 'X');
    await testLibrary.addBook('Ab', author: 'X');
    await testLibrary.addBook('Ac', author: 'X');
    await testLibrary.addBook(_long, author: 'Jules Verne');
    await testLibrary.addBook('Zz', author: 'X');
    await testLibrary.addBook('Zy', author: 'X');
    await _open(tester, const Size(1280, 800), 1.0);
    final first = tester.getRect(bookRowFinder('Aa'));
    final second = tester.getRect(bookRowFinder(_long));
    // Same line, same height and top.
    expect(tester.getRect(bookRowFinder('Ab')).height, first.height);
    expect(tester.getRect(bookRowFinder('Ac')).top, first.top);
    // Books of the other line sit under it, as high as the long one needs.
    expect(second.top, first.bottom);
    expect(tester.getRect(bookRowFinder('Zz')).height, second.height);
    expect(second.height, greaterThanOrEqualTo(first.height));
  });

  testWidgets('2,000 books build only the rows near the screen', (
    tester,
  ) async {
    await testLibrary.addBooks(2000);
    await _open(tester, const Size(1280, 800), 1.0);
    expect(find.byType(BookRow).evaluate().length, lessThan(40));
    expect(tester.takeException(), isNull);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
