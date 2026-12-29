// Regenerate the golden from the `app/` directory with:
//   fvm flutter test --update-goldens test/features/library/library_search_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/compact_book_row.dart';
import 'package:golpo/features/library/widgets/library_search_field.dart';
import 'package:golpo/features/library/widgets/library_search_results.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/library_checks.dart';
import '../../support/library_harness.dart';
import '../../support/shell_harness.dart';
import '../../theme/font_loader.dart';

Future<void> _type(WidgetTester tester, String text) async {
  if (find.byKey(librarySearchFieldKey).evaluate().isEmpty) {
    await tester.tap(find.byKey(librarySearchButtonKey));
    await tester.pumpAndSettle();
  }
  await tester.enterText(find.byKey(librarySearchFieldKey), text);
  await tester.pumpAndSettle();
}

Future<void> _seed() async {
  final scifi = await testLibrary.addFolder('Sci-fi');
  final classics = await testLibrary.addFolder('Classics', parentId: scifi.id);
  await testLibrary.addBook(
    'Dune',
    author: 'Frank Herbert',
    parentId: classics.id,
  );
  await testLibrary.addBook('Emma', author: 'Jane Austen');
  await testLibrary.addBook('পথের পাঁচালী', author: 'বিভূতিভূষণ');
}

void main() {
  setUpAll(loadGolpoFonts);

  testWidgets('a title match shows the book with its folder path', (
    tester,
  ) async {
    await _seed();
    await pumpGolpoApp(tester);

    await _type(tester, 'DÜN');

    expect(bookRowFinder('Dune'), findsOneWidget);
    expect(bookRowFinder('Emma'), findsNothing);
    expect(find.text('Sci-fi / Classics'), findsOneWidget);
  });

  testWidgets('author and folder name match; Bangla matches itself', (
    tester,
  ) async {
    await _seed();
    await pumpGolpoApp(tester);

    await _type(tester, 'herbert');
    expect(bookRowFinder('Dune'), findsOneWidget);
    await _type(tester, 'classics');
    expect(folderRowFinder('Classics'), findsOneWidget);
    await _type(tester, 'পাঁচালী');
    expect(bookRowFinder('পথের পাঁচালী'), findsOneWidget);
    expect(find.text('Library'), findsWidgets);
  });

  testWidgets('no match shows the no-results state; clear restores the list', (
    tester,
  ) async {
    await _seed();
    await pumpGolpoApp(tester);

    await _type(tester, 'zzz');
    expect(find.byKey(librarySearchNoResultsKey), findsOneWidget);
    expect(find.text('No results'), findsOneWidget);

    await tester.tap(find.byKey(librarySearchClearKey));
    await tester.pumpAndSettle();

    expect(find.byKey(librarySearchNoResultsKey), findsNothing);
    expect(folderRowFinder('Sci-fi'), findsOneWidget);
    expect(find.byKey(librarySearchClearKey), findsNothing);
    expect(
      tester
          .widget<TextField>(find.byKey(librarySearchFieldKey))
          .controller!
          .text,
      isEmpty,
    );
  });

  testWidgets('the clear button of the no-results state clears too', (
    tester,
  ) async {
    await _seed();
    await pumpGolpoApp(tester);
    await _type(tester, 'zzz');

    await tester.tap(find.text('Clear search'));
    await tester.pumpAndSettle();

    expect(folderRowFinder('Sci-fi'), findsOneWidget);
  });

  testWidgets('the field and its clear button are labelled and 44 pt', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _seed();
    await pumpGolpoApp(tester);
    await _type(tester, 'dun');

    expect(find.bySemanticsLabel('Search library'), findsWidgets);
    expect(find.byTooltip('Clear search'), findsOneWidget);
    for (final key in [librarySearchButtonKey, librarySearchClearKey]) {
      final size = tester.getSize(find.byKey(key));
      expect(size.height, greaterThanOrEqualTo(44));
      expect(size.width, greaterThanOrEqualTo(44));
    }
    handle.dispose();
  });

  testWidgets('the field is closed until the search button opens it', (
    tester,
  ) async {
    await _seed();
    await pumpGolpoApp(tester);
    expect(find.byKey(librarySearchFieldKey), findsNothing);

    await tester.tap(find.byKey(librarySearchButtonKey));
    await tester.pumpAndSettle();
    expect(find.byKey(librarySearchFieldKey), findsOneWidget);
    await tester.enterText(find.byKey(librarySearchFieldKey), 'dun');
    await tester.pumpAndSettle();
    expect(bookRowFinder('Dune'), findsOneWidget);

    await tester.tap(find.byKey(librarySearchButtonKey));
    await tester.pumpAndSettle();
    expect(find.byKey(librarySearchFieldKey), findsNothing);
    expect(folderRowFinder('Sci-fi'), findsOneWidget);
  });

  testWidgets('results update live when a book is added', (tester) async {
    await _seed();
    await pumpGolpoApp(tester);
    await _type(tester, 'dune');
    expect(find.byType(CompactBookRow), findsOneWidget);

    await testLibrary.addBook('Dune Messiah');
    await tester.pumpAndSettle();

    expect(find.byType(CompactBookRow), findsNWidgets(2));
  });

  for (final (name, results) in [('results', 'dun'), ('no_results', 'zzz')]) {
    testWidgets('search $name golden', tags: ['golden'], (tester) async {
      await _seed();
      await pumpGolpoApp(tester);
      await _type(tester, results);
      await expectLater(
        find.byType(Scaffold).first,
        matchesGoldenFile('goldens/library_search_$name.png'),
      );
    });
  }
}
