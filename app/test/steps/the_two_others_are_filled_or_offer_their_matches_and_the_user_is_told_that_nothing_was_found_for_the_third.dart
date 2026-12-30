import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/enrichment/candidate_sheet.dart';
import 'package:golpo/features/plugins/enrichment/details_search_sheet.dart';
import 'package:golpo/features/plugins/enrichment/details_search_text.dart';

import '../support/candidate_harness.dart';
import '../support/library_harness.dart';

/// Usage: the two others are filled or offer their matches, and the user is told that nothing was found for the third
Future<void>
theTwoOthersAreFilledOrOfferTheirMatchesAndTheUserIsToldThatNothingWasFoundForTheThird(
  WidgetTester tester,
) async {
  final ids = testLibrary.bookIds;
  expect(fakeDetails.searched, hasLength(3));
  expect(find.text(DetailsSearchText.finishedTitle), findsOneWidget);
  expect(find.text(DetailsSearchText.filled(1)), findsOneWidget);
  expect(find.text(DetailsSearchText.nothingFound(1)), findsOneWidget);
  expect(
    find.descendant(
      of: find.byKey(detailsSearchBookKey(ids['Ulysses']!)),
      matching: find.text('Ulysses'),
    ),
    findsOneWidget,
  );
  expect(find.text(DetailsSearchText.choose(1)), findsOneWidget);
  await tester.tap(find.byKey(detailsSearchBookKey(ids['Emma']!)));
  await tester.pumpAndSettle();
  expect(find.byKey(candidateListKey), findsOneWidget);
}
