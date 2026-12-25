import 'package:flutter_test/flutter_test.dart';

import '../support/about_harness.dart';

/// Usage: every About action is at least {44} points tall
Future<void> everyAboutActionIsAtLeastPointsTall(
  WidgetTester tester,
  num param1,
) async {
  for (final size in aboutActionSizes(tester)) {
    expect(size.height, greaterThanOrEqualTo(param1));
  }
}
