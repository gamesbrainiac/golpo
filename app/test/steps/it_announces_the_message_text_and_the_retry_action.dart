import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/add/install_source_controls.dart';

import '../support/manifest_install_harness.dart';

/// Usage: it announces the message text and the Retry action
///
/// The message node is a live region that reads the message text, and the
/// Retry button inside it is announced as "Retry", a button, at least 44 by
/// 44 points. Releases the screen reader: it ends the scenario.
Future<void> itAnnouncesTheMessageTextAndTheRetryAction(
  WidgetTester tester,
) async {
  final message = manifestScenarioMessage!;
  final node = tester.getSemantics(find.byKey(installResultKey));
  expect(node.label, contains(message));
  expect(node.flagsCollection.isLiveRegion, isTrue);
  final retry = tester.getSemantics(find.byKey(installRetryKey));
  expect(retry.label, 'Retry');
  expect(retry.flagsCollection.isButton, isTrue);
  expect(retry.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
  final size = tester.getSize(find.byKey(installRetryKey));
  expect(size.width, greaterThanOrEqualTo(44));
  expect(size.height, greaterThanOrEqualTo(44));
  releaseManifestScreenReader();
}
