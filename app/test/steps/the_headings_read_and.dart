import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';
import '../support/search_a11y_harness.dart';

/// Usage: the headings read {'In your library, 2 results'} and {'Mock Store, 20 results'}
Future<void> theHeadingsReadAnd(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  // The tab's own title is a heading too; the sections follow it.
  expect(headingLabels(tester), ['Search', param1, param2]);
  releaseScreenReader();
}
