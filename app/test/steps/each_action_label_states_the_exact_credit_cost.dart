import 'package:flutter_test/flutter_test.dart';

import '../support/search_a11y_harness.dart';

/// Usage: each action label states the exact credit cost {'Use 1 credit'}
Future<void> eachActionLabelStatesTheExactCreditCost(
  WidgetTester tester,
  String param1,
) async {
  final nodes = searchA11y.actionNodes;
  expect(nodes, isNotEmpty);
  for (final node in nodes) {
    expect(node.label, param1);
  }
}
