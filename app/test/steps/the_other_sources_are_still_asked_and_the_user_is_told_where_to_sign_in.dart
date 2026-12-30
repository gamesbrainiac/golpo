import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/enrichment/details_search_sheet.dart';
import 'package:golpo/features/plugins/enrichment/details_search_text.dart';

import '../support/candidate_harness.dart';

/// Usage: the other sources are still asked and the user is told where to sign in
Future<void> theOtherSourcesAreStillAskedAndTheUserIsToldWhereToSignIn(
  WidgetTester tester,
) async {
  expect(fakeDetails.searched.map((s) => s.$2), [
    {'open-library', 'example-club'},
    {'open-library'},
  ]);
  expect(find.text(DetailsSearchText.filled(2)), findsOneWidget);
  expect(find.text(DetailsSearchText.signIn('Example Club')), findsOneWidget);
  expect(find.byKey(detailsSearchSignInKey('example-club')), findsOneWidget);
}
