import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';

/// Usage: each is read with its action and interval
///
/// The five transport controls come in order, each a button that can be
/// tapped and whose label names its action and, for the skips, the interval
/// (15 seconds back and 30 forward are the defaults).
Future<void> eachIsReadWithItsActionAndInterval(WidgetTester tester) async {
  final walked = playerScenario.walked;
  final heard = [for (final node in walked) node.label];
  expect(heard, [
    'Previous chapter',
    'Skip back 15 seconds',
    'Pause',
    'Skip forward 30 seconds',
    'Next chapter',
  ]);
  for (final node in walked) {
    final data = node.getSemanticsData();
    expect(data.flagsCollection.isButton, isTrue, reason: node.label);
    expect(data.hasAction(SemanticsAction.tap), isTrue, reason: node.label);
  }
  releaseScreenReader();
}
