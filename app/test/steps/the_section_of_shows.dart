import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: the section of {'Mock Store'} shows {'Sign in to search Mock Store'}
Future<void> theSectionOfShows(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  expect(
    sectionHolds(tester, sourceIdOf(param1), param2),
    isTrue,
    reason: 'the section of $param1 shows "$param2"',
  );
}
