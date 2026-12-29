import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/library_search_field.dart';
import 'package:golpo/features/library/widgets/library_search_results.dart';
import 'package:golpo/features/library/widgets/library_sort_button.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/library_checks.dart';

/// Usage: the folder {'Sci-fi'} is shown again sorted by {'author'}
///
/// The search results are gone, the field is empty, the folder's own title
/// is the screen title and its books are in the order of the sort (the
/// "Dune" before "Contact" seeded by the browsing step, which only the
/// author sort produces).
Future<void> theFolderIsShownAgainSortedBy(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  expect(find.byKey(librarySearchResultsKey), findsNothing);
  expect(find.byKey(librarySearchNoResultsKey), findsNothing);
  expect(find.byKey(librarySearchClearKey), findsNothing);
  expect(find.text(param1), findsWidgets);
  final sort = LibrarySort.values.singleWhere((s) => s.name == param2);
  expect(find.byTooltip('Sort: ${librarySortLabel(sort)}'), findsOneWidget);
  final dune = tester.getTopLeft(bookRowFinder('Dune'));
  final contact = tester.getTopLeft(bookRowFinder('Contact'));
  // Before in reading order: a line above, or the same line to the left.
  expect(
    dune.dy < contact.dy || (dune.dy == contact.dy && dune.dx < contact.dx),
    isTrue,
  );
  expect(find.byKey(librarySearchFieldKey), findsOneWidget);
}
