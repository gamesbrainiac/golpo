import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/selection/selection_bar.dart';
import 'package:golpo/features/plugins/enrichment/details_search_sheet.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart'
    show BookLookup, BookLookupOutcome;

import '../support/candidate_harness.dart';
import '../support/library_checks.dart';
import '../support/library_harness.dart';
import '../support/selection_checks.dart';

/// Usage: the user starts {'Find missing details'} for three books and one has no match
///
/// Dune is filled, Emma offers its matches and Ulysses is not found.
Future<void> theUserStartsForThreeBooksAndOneHasNoMatch(
  WidgetTester tester,
  String action,
) async {
  await testLibrary.addBook('Dune');
  final emma = await testLibrary.addBook('Emma');
  final ulysses = await testLibrary.addBook('Ulysses');
  fakeDetails.keptBy[emma.id] = threeKeptCandidates('Open Library');
  fakeDetails.missingBy.addAll({
    emma.id: [const BookLookup(BookLookupOutcome.needsChoice)],
    ulysses.id: [const BookLookup(BookLookupOutcome.nothingFound)],
  });
  await ensureCandidateApp(tester);
  await longPressRow(tester, 'Dune');
  for (final title in ['Emma', 'Ulysses']) {
    await tester.tap(bookRowFinder(title));
    await tester.pumpAndSettle();
  }
  expect(find.text(action), findsOneWidget);
  await tester.tap(find.byKey(selectionFindDetailsKey));
  await tester.pumpAndSettle();
  // It says what is sent to whom, and nothing was sent yet.
  expect(find.textContaining('title and author are sent'), findsOneWidget);
  expect(find.text('Open Library'), findsOneWidget);
  expect(fakeDetails.searched, isEmpty);
  await tester.tap(find.byKey(detailsSearchStartKey));
  await pumpDetailsSearch(tester);
}
