import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_text.dart';

/// Usage: the Search tab shows its normal explanation without {'Add a plugin'}
Future<void> theSearchTabShowsItsNormalExplanationWithout(
  WidgetTester tester,
  String param1,
) async {
  expect(tester.takeException(), isNull);
  expect(find.text(SearchScreenText.initialMessage), findsOneWidget);
  expect(find.text(param1), findsNothing);
}
