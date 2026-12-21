import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: the {'In your library'} section shows {'Dracula'}
Future<void> theSectionShows(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  expect(
    sectionHolds(tester, sourceIdOf(param1), param2),
    isTrue,
    reason: 'the "$param1" section shows "$param2"',
  );
}
