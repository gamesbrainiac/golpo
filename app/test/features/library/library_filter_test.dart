// Regenerate the golden from the `app/` directory with:
//   fvm flutter test --update-goldens test/features/library/library_filter_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/book_row.dart';
import 'package:golpo/features/library/widgets/library_filter_button.dart';
import 'package:golpo/features/library/widgets/library_search_field.dart';
import 'package:golpo/features/library/widgets/library_sort_button.dart';
import 'package:golpo_core/golpo_core.dart' hide BookProgress;
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/library_checks.dart';
import '../../support/library_harness.dart';
import '../../support/shell_harness.dart';
import '../../theme/font_loader.dart';

Future<void> _seed() async {
  await testLibrary.addBook('Started', percent: 40);
  await testLibrary.addBook('Fresh');
  await testLibrary.addBook('Done', percent: 100, finished: true);
}

Future<void> _choose(WidgetTester tester, String label) async {
  await tester.tap(find.byKey(libraryFilterButtonKey));
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(CheckedPopupMenuItem<Object>, label));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadGolpoFonts);

  testWidgets('each filter lists only its books', (tester) async {
    await _seed();
    await pumpGolpoApp(tester);
    expect(find.byType(BookRow), findsNWidgets(3));

    await _choose(tester, 'In progress');
    expect(bookRowFinder('Started'), findsOneWidget);
    expect(find.byType(BookRow), findsOneWidget);

    await _choose(tester, 'Not started');
    expect(bookRowFinder('Fresh'), findsOneWidget);
    expect(find.byType(BookRow), findsOneWidget);

    await _choose(tester, 'Finished');
    expect(bookRowFinder('Done'), findsOneWidget);
    expect(find.byType(BookRow), findsOneWidget);

    await _choose(tester, 'All');
    expect(find.byType(BookRow), findsNWidgets(3));
  });

  testWidgets('folders stay listed and the filter follows into a folder', (
    tester,
  ) async {
    final folder = await testLibrary.addFolder('Sci-fi');
    await testLibrary.addBook('Dune', parentId: folder.id, percent: 10);
    await testLibrary.addBook('Emma', parentId: folder.id);
    await testLibrary.addBook('Fresh');
    await pumpGolpoApp(tester);

    await _choose(tester, 'In progress');
    expect(folderRowFinder('Sci-fi'), findsOneWidget);
    expect(bookRowFinder('Fresh'), findsNothing);

    await tester.tap(folderRowFinder('Sci-fi'));
    await tester.pumpAndSettle();
    expect(bookRowFinder('Dune'), findsOneWidget);
    expect(bookRowFinder('Emma'), findsNothing);
    expect(find.byKey(libraryFilterButtonKey), findsOneWidget);
  });

  testWidgets('a filter and a sort combine; the sort still orders', (
    tester,
  ) async {
    await testLibrary.addBook('Banana', percent: 10);
    await testLibrary.addBook('Apple', percent: 20);
    await testLibrary.addBook('Cherry');
    await LibrarySortPreference(DriftSettingsStore(testLibrary.db))
        .write(LibrarySort.title);
    await pumpGolpoApp(tester);

    await _choose(tester, 'In progress');

    final titles = [
      for (final e in find.byType(BookRow).evaluate())
        (e.widget as BookRow).title,
    ];
    expect(titles, ['Apple', 'Banana']);
    expect(find.byKey(librarySortButtonKey), findsOneWidget);
  });

  testWidgets('search ignores the filter', (tester) async {
    await _seed();
    await pumpGolpoApp(tester);
    await _choose(tester, 'Finished');

    await tester.tap(find.byKey(librarySearchButtonKey));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(librarySearchFieldKey), 'fresh');
    await tester.pumpAndSettle();

    expect(bookRowFinder('Fresh'), findsOneWidget);
  });

  testWidgets('the choice is remembered across a restart', (tester) async {
    await _seed();
    await LibraryFilterPreference(DriftSettingsStore(testLibrary.db))
        .write(LibraryStatusFilter.finished);
    await pumpGolpoApp(tester);

    expect(bookRowFinder('Done'), findsOneWidget);
    expect(find.byType(BookRow), findsOneWidget);

    await _choose(tester, 'Not started');
    expect(
      await LibraryFilterPreference(DriftSettingsStore(testLibrary.db)).read(),
      LibraryStatusFilter.notStarted,
    );
  });

  testWidgets('marking a book finished moves it under the Finished filter', (
    tester,
  ) async {
    final book = await testLibrary.addBook('Dune', percent: 10);
    await LibraryFilterPreference(DriftSettingsStore(testLibrary.db))
        .write(LibraryStatusFilter.finished);
    await pumpGolpoApp(tester);
    expect(find.byType(BookRow), findsNothing);
    expect(find.byKey(libraryFilterNoMatchesKey), findsOneWidget);

    await testLibrary.progress.markFinished(book.id);
    await tester.pumpAndSettle();

    expect(bookRowFinder('Dune'), findsOneWidget);
  });

  testWidgets('no match shows the message; clearing the filter lists again', (
    tester,
  ) async {
    await testLibrary.addBook('Fresh');
    await pumpGolpoApp(tester);

    await _choose(tester, 'Finished');
    expect(find.byKey(libraryFilterNoMatchesKey), findsOneWidget);
    expect(find.text('No books match'), findsOneWidget);

    await tester.tap(find.text('Clear filter'));
    await tester.pumpAndSettle();

    expect(find.byKey(libraryFilterNoMatchesKey), findsNothing);
    expect(bookRowFinder('Fresh'), findsOneWidget);
    expect(find.byTooltip('Sort: Manual order'), findsOneWidget);
  });

  testWidgets('the control announces the filter and the selected entry', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _seed();
    await pumpGolpoApp(tester);
    expect(find.bySemanticsLabel('Sort: Manual order'), findsOneWidget);

    await _choose(tester, 'In progress');
    expect(
      find.byTooltip('Sort: Manual order, filter In progress'),
      findsOneWidget,
    );

    final size = tester.getSize(find.byKey(libraryFilterButtonKey));
    expect(size.height, greaterThanOrEqualTo(44));
    expect(size.width, greaterThanOrEqualTo(44));

    await tester.tap(find.byKey(libraryFilterButtonKey));
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(
        find.widgetWithText(CheckedPopupMenuItem<Object>, 'In progress'),
      ),
      isSemantics(
        label: 'Filter: In progress',
        isChecked: true,
        hasCheckedState: true,
      ),
    );
    for (final label in ['All', 'In progress', 'Not started', 'Finished']) {
      final item = find.widgetWithText(CheckedPopupMenuItem<Object>, label);
      expect(tester.getSize(item).height, greaterThanOrEqualTo(44));
    }
    handle.dispose();
  });

  testWidgets('the header and the no-match state hold at 200% text', (
    tester,
  ) async {
    useDevice(tester, phone, textScale: 2);
    await testLibrary.addBook('Fresh');
    await LibraryFilterPreference(DriftSettingsStore(testLibrary.db))
        .write(LibraryStatusFilter.finished);
    await pumpGolpoApp(tester);

    expect(find.byKey(libraryFilterNoMatchesKey), findsOneWidget);
    expect(find.byKey(libraryFilterButtonKey).hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'layout overflow');
  });

  testWidgets('no-match golden', tags: ['golden'], (tester) async {
    await testLibrary.addBook('Fresh');
    await LibraryFilterPreference(DriftSettingsStore(testLibrary.db))
        .write(LibraryStatusFilter.finished);
    await pumpGolpoApp(tester);
    await expectLater(
      find.byType(Scaffold).first,
      matchesGoldenFile('goldens/library_filter_no_matches.png'),
    );
  });
}
