import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_screen.dart';

/// Usage: the search field and the clear button have targets of at least {44} points
Future<void> theSearchFieldAndTheClearButtonHaveTargetsOfAtLeastPoints(
  WidgetTester tester,
  num param1,
) async {
  // The clear control exists once the field holds text.
  if (find.byKey(searchClearKey).evaluate().isEmpty) {
    await tester.enterText(find.byKey(searchFieldKey), 'dracula');
    await tester.pump();
  }
  for (final key in [searchFieldKey, searchClearKey]) {
    final size = tester.getSize(find.byKey(key));
    expect(size.width, greaterThanOrEqualTo(param1), reason: '$key');
    expect(size.height, greaterThanOrEqualTo(param1), reason: '$key');
  }
}
