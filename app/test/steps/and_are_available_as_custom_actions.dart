import 'package:flutter_test/flutter_test.dart';

import '../support/estimate_a11y_harness.dart';

/// Usage: {'I\'m hearing this'} and {'Listen from about here'} are available as custom actions
Future<void> andAreAvailableAsCustomActions(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  final labels = customActionLabels(markedParagraph(tester));
  expect(labels, containsAll([param1, param2]));
  releaseEstimateA11y();
}
