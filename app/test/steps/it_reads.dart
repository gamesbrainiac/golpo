import 'dart:ui' show Tristate;

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/estimate_a11y_harness.dart';
import '../support/outcome_notification_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: it reads {'Auto-play next book, on'}
///
/// The label and state a screen reader says for the node it focused (a
/// switch reads "<label>, on" or "<label>, off"). The scenarios that read
/// other things (plugin pages) are deferred and have no focused node. In a
/// finished-notification scenario it is the notification's title.
Future<void> itReads(WidgetTester tester, String param1) async {
  if (estimateA11yOrNull != null) {
    // The paragraph the marker is beside (task TXT-324).
    expect(markedParagraph(tester).getSemanticsData().label, contains(param1));
    releaseEstimateA11y();
    return;
  }
  final node = playerScenario.focusedNode;
  if (node == null && outcomeWorldActive) {
    // A finished download notification (task 3.29): its title.
    expect(shownFinishedNotification?.title, param1);
    return;
  }
  if (node == null) throw UnimplementedError('it reads "$param1"');
  // A node with a value (a download row's progress) reads "label, value".
  final value = node.getSemanticsData().value;
  expect(
    value.isEmpty ? spokenText(node) : '${spokenText(node)}, $value',
    param1,
  );
  final data = node.getSemanticsData();
  // A control (switch, button) must be tappable; a plain sentence, such as an
  // acquisition record, is one node with no action.
  if (data.flagsCollection.isButton ||
      data.flagsCollection.isToggled != Tristate.none) {
    expect(data.hasAction(SemanticsAction.tap), isTrue);
  }
  releaseScreenReader();
}
