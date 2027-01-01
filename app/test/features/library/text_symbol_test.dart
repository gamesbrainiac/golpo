// The symbol on a book card that has a companion text (add-companion-texts
// task 3.33): its look in both themes and at 200 % text, its mirror in a right
// to left language, and the shelf that still shows when the query fails.
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/library_data.dart';
import 'package:golpo/features/library/widgets/book_row.dart';
import 'package:golpo/features/library/widgets/library_tile.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/library_checks.dart';
import '../../support/library_harness.dart';
import '../../support/shell_harness.dart';
import '../../support/text_symbol_harness.dart';
import '../../theme/font_loader.dart';
import 'rows_harness.dart';

Widget _pair() => Padding(
  key: const ValueKey('text-symbol-rows'),
  padding: const EdgeInsets.all(16),
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: BookRow(
          title: 'Dracula',
          author: 'Bram Stoker',
          sourceLabel: 'Imported file',
          progress: const BookInProgress(0.41),
          hasText: true,
          onTap: () {},
        ),
      ),
      const SizedBox(width: 16),
      Expanded(
        child: BookRow(
          title: 'Dune',
          author: 'Frank Herbert',
          sourceLabel: 'Imported file',
          progress: const BookNotStarted(),
          onTap: () {},
        ),
      ),
    ],
  ),
);

void main() {
  setUpAll(loadGolpoFonts);

  for (final (name, dark, scale) in [
    ('dark', true, 1.0),
    ('light', false, 1.0),
    ('dark_text200', true, 2.0),
    ('light_text200', false, 2.0),
  ]) {
    testWidgets('a card with a text in $name', tags: ['golden'], (
      tester,
    ) async {
      await pumpRow(tester, dark: dark, textScale: scale, child: _pair());
      expect(find.byKey(libraryTileTextSymbolKey), findsOneWidget);
      final size = tester.getSize(find.byKey(libraryTileTextSymbolKey));
      expect(size, const Size(32, 32));
      await expectLater(
        find.byKey(const ValueKey('text-symbol-rows')),
        matchesGoldenFile('goldens/text_symbol_$name.png'),
      );
    });
  }

  testWidgets('the symbol mirrors to the start side in a right to left '
      'language', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: GolpoTheme.dark(),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(body: SizedBox(width: 200, child: _pair())),
        ),
      ),
    );
    final tile = tester.getRect(find.byType(LibraryTile).first);
    final symbol = tester.getRect(find.byKey(libraryTileTextSymbolKey));
    expect(symbol.left - tile.left, moreOrLessEquals(8, epsilon: 0.01));
  });

  testWidgets('one query serves every card and a failing one shows no '
      'symbols but the shelf', (tester) async {
    await testLibrary.addBook('Dracula');
    await testLibrary.addBook('Dune');
    await pumpGolpoApp(
      tester,
      overrides: [
        booksWithTextProvider.overrideWith(
          (ref) => Stream<Set<String>>.error(StateError('no table')),
        ),
      ],
    );
    expect(bookRowFinder('Dracula'), findsOneWidget);
    expect(bookRowFinder('Dune'), findsOneWidget);
    expect(find.byKey(libraryTileTextSymbolKey), findsNothing);
  });

  testWidgets('a text not linked yet shows nothing', (tester) async {
    await testLibrary.addBook('Dracula');
    await pumpGolpoApp(tester);
    expect(textSymbolOf('Dracula'), findsNothing);
  });
}
