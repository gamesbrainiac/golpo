import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';
import '../support/search_a11y_harness.dart';

/// Usage: each action has a target of at least {44} points
Future<void> eachActionHasATargetOfAtLeastPoints(
  WidgetTester tester,
  num param1,
) async {
  final nodes = searchA11y.actionNodes;
  if (nodes.isEmpty) {
    throw UnimplementedError(
      'each action has a target of at least $param1 points',
    );
  }
  for (final node in nodes) {
    expect(node.rect.height, greaterThanOrEqualTo(param1), reason: node.label);
    expect(node.rect.width, greaterThanOrEqualTo(param1), reason: node.label);
  }
  releaseScreenReader();
}
