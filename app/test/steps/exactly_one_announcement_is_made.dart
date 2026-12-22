import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';
import '../support/search_a11y_harness.dart';

/// Usage: exactly one announcement {'Dracula, 25 percent'} is made
///
/// One polite announcement was sent to the platform, with that text.
Future<void> exactlyOneAnnouncementIsMade(
  WidgetTester tester,
  String param1,
) async {
  expect(searchA11y.said, [(param1, true)]);
  releaseScreenReader();
}
