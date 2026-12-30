import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/enrichment/details_search_text.dart';

import '../support/candidate_harness.dart';

/// Usage: no further book is looked up and the details found so far stay
Future<void> noFurtherBookIsLookedUpAndTheDetailsFoundSoFarStay(
  WidgetTester tester,
) async {
  await tester.pump(const Duration(minutes: 5));
  expect(fakeDetails.searched, hasLength(2));
  expect(find.text(DetailsSearchText.stoppedTitle), findsOneWidget);
  expect(find.text(DetailsSearchText.progress(2, 3)), findsOneWidget);
  expect(find.text(DetailsSearchText.filled(2)), findsOneWidget);
}
