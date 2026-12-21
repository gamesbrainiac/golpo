import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_results.dart';

import '../support/search_harness.dart';

/// Usage: the section header shows {'Mock Store'}
Future<void> theSectionHeaderShows(WidgetTester tester, String param1) async {
  final header = find.byKey(searchSectionHeaderKey(sourceIdOf(param1)));
  expect(header, findsOneWidget);
  expect(
    find.descendant(of: header, matching: find.text(param1)),
    findsOneWidget,
  );
}
