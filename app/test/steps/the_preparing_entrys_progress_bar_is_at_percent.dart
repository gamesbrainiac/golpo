import 'package:flutter_test/flutter_test.dart';

import '../support/preparing_world.dart';

/// Usage: the preparing entry's progress bar is at {42} percent
Future<void> thePreparingEntrysProgressBarIsAtPercent(
  WidgetTester tester,
  num param1,
) async {
  expect(preparingBar(tester).value, closeTo(param1 / 100, 0.0001));
}
