import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';

/// Usage: it reads {'Auto-play next book, on'}
///
/// The label and state a screen reader says for the node it focused (a
/// switch reads "<label>, on" or "<label>, off"). The scenarios that read
/// other things (plugin pages) are deferred and have no focused node.
Future<void> itReads(WidgetTester tester, String param1) async {
  final node = playerScenario.focusedNode;
  if (node == null) throw UnimplementedError('it reads "$param1"');
  expect(spokenText(node), param1);
  final data = node.getSemanticsData();
  expect(data.hasAction(SemanticsAction.tap), isTrue);
  releaseScreenReader();
}
