import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/search_a11y_harness.dart';

/// Usage: it reads {'Recent search dracula'} with the actions {'Search again'} and {'Remove'}
Future<void> itReadsWithTheActionsAnd(
  WidgetTester tester,
  String param1,
  String param2,
  String param3,
) async {
  final nodes = searchA11y.actionNodes;
  if (nodes.length != 2) {
    throw UnimplementedError('it reads "$param1" with the actions');
  }
  final entry = nodes[0].getSemanticsData();
  expect(entry.label, param1);
  expect(entry.hasAction(SemanticsAction.tap), isTrue);
  expect(nodes[0].hintOverrides?.onTapHint, param2);
  final remove = nodes[1].getSemanticsData();
  // An icon button speaks its tooltip.
  expect(
    remove.label.isNotEmpty ? remove.label : remove.tooltip,
    startsWith(param3),
  );
  expect(remove.hasAction(SemanticsAction.tap), isTrue);
}
