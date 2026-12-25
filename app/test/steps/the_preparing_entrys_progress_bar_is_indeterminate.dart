import 'package:flutter_test/flutter_test.dart';

import '../support/preparing_world.dart';

/// Usage: the preparing entry's progress bar is indeterminate
Future<void> thePreparingEntrysProgressBarIsIndeterminate(
  WidgetTester tester,
) async {
  expect(preparingBar(tester).value, isNull);
}
